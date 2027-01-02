const State = require("@s/state")
const Tasks = require("@s/core/tasks")
const Remotes = require("@s/remotes")
const Stats = require("@s/features/autopilot/stats")

const FormatNum = require("@s/utils/format").FormatNum

const Services = require("@s/services")
const Player = Services.LocalPlayer
const HttpService = Services.HttpService

const SAVE_PATH = `atlas/_autopilot_rates_{Player.UserId}.json`
const SAMPLE_INTERVAL = 10
const SAVE_INTERVAL = 300
--old results count less, so better gear and bees show up
const MAX_HOURS = 4
const MIN_HOURS = 0.5
const RECENT_HOURS = 1
--saved next to the fields, a rejoin would start from nothing otherwise
const INCOME = "@Income"
const INCOME_SECONDS = 1800
--bought but not measured yet. Saved like a field, so a rejoin doesn't lose it: `Hours` played since the last purchase,
--`Honey` per hour before the first one and the gain that every kind promised.
const WAITING = "@Waiting"

--only these stay in one field, quests and bosses give honey and items that have nothing to do with it
const FARM_TASKS: { [string]: boolean? } = { set_field = true, quests = true }

export type FieldRate = {
	Hours: number,
	Honey: number,
	Items: { [string]: number },
	--how strong the hive was back then, added up like the honey. A field that was last farmed by a much weaker hive would
	--look bad next to the others without it, and stay unused. Nil in records of v0.29 and before.
	Strength: number?,
}

const fields: { [string]: FieldRate? } = {}
--honey from everything, newest last
const recent: { { Time: number, Honey: number } } = {}
local recent_honey = 0
local loaded = false
--seconds spent on every task since the last report
const times: { [string]: number } = {}

const function load()
	if loaded then
		return
	end
	loaded = true

	const ok, content = pcall(function()
		return if isfile(SAVE_PATH) then HttpService:JSONDecode(readfile(SAVE_PATH)) else nil
	end)
	if not ok or type(content) ~= "table" then
		return
	end

	for name, rate in content do
		if
			type(name) == "string"
			and type(rate) == "table"
			and type(rate.Hours) == "number"
			and type(rate.Honey) == "number"
		then
			const items: { [string]: number } = {}
			for item, amount in if type(rate.Items) == "table" then rate.Items else {} do
				if type(item) == "string" and type(amount) == "number" then
					items[item] = amount
				end
			end
			const record: FieldRate = {
				Hours = rate.Hours,
				Honey = rate.Honey,
				Items = items,
				Strength = if type(rate.Strength) == "number" then rate.Strength else nil,
			}
			const is_field = string.sub(name, 1, 1) ~= "@" or string.sub(name, 1, 8) == "@Pollen "
			if is_field and not record.Strength and record.Hours > MIN_HOURS then
				--nobody knows how strong the hive was, so new results should soon count more
				const share = MIN_HOURS / record.Hours
				record.Hours, record.Honey = MIN_HOURS, record.Honey * share
				for item, amount in items do
					items[item] = amount * share
				end
			end
			fields[name] = record
		end
	end
end

const function save()
	pcall(function()
		writefile(SAVE_PATH, HttpService:JSONEncode(fields))
	end)
end

--- Honey per hour over the last hour, with everything included
const function GetRecent(): number?
	const first = recent[1]
	const elapsed = if first then os.clock() - first.Time else 0
	return if elapsed >= 300 then recent_honey / elapsed * 3600 else nil
end

--- Honey per hour to plan with, from the last session until this one is long enough
const function GetIncome(): number?
	const first = recent[1]
	const saved = fields[INCOME]
	if saved and (not first or os.clock() - first.Time < INCOME_SECONDS) then
		return saved.Honey
	end
	return GetRecent()
end

--What the model makes of the hive right now. The income can't be used for this: it comes from the field that is farmed, so
--after a few hours in one field every field would look equally good.
local strength = 0

const function SetStrength(value: number)
	strength = value
end

--- Adds a sample of farming one field
const function Add(field: string, hours: number, honey: number, items: { [string]: number })
	const rate: FieldRate = fields[field] or { Hours = 0, Honey = 0, Items = {} }
	fields[field] = rate

	if strength > 0 then
		--a record without it counts as made by today's hive
		rate.Strength = (rate.Strength or strength * rate.Hours) + strength * hours
	end
	rate.Hours += hours
	rate.Honey += honey
	for name, amount in items do
		rate.Items[name] = (rate.Items[name] or 0) + amount
	end

	if rate.Hours > MAX_HOURS then
		rate.Hours /= 2
		rate.Honey /= 2
		rate.Strength = if rate.Strength then rate.Strength / 2 else nil
		for name, amount in rate.Items do
			rate.Items[name] = amount / 2
		end
	end
end

--- Honey per hour that this account would make in a field now, nil until it was farmed long enough to know
const function GetHoney(field: string): number?
	const rate = fields[field]
	if not rate or rate.Hours < MIN_HOURS then
		return nil
	end
	const old = rate.Strength or 0
	const grown = if strength > 0 and old > 0 then strength / (old / rate.Hours) else 1
	return rate.Honey / rate.Hours * grown
end

--- Items per hour in a field, nil until it was farmed long enough to know
const function GetItem(field: string, item: string): number?
	const rate = fields[field]
	return if rate and rate.Hours >= MIN_HOURS then (rate.Items[item] or 0) / rate.Hours else nil
end

--pollen that quests counted in a field. It isn't the same as honey, bonuses and abilities only raise one of them.
const POLLEN = "@Pollen "

--- Adds the progress that a quest made while one field was farmed
const function AddPollen(field: string, hours: number, pollen: number)
	Add(POLLEN .. field, hours, pollen, {})
end

--- Pollen per hour that counts for quests. `honey` is what the field makes, for fields without a measurement.
const function GetPollen(field: string?, honey: number): number
	const measured = if field then GetHoney(POLLEN .. field) else nil
	if measured and measured > 0 then
		return measured
	end

	--other fields show how much pollen this account gets for its honey
	local pollen, made = 0, 0
	for name, rate in fields do
		const other = if string.sub(name, 1, #POLLEN) == POLLEN then string.sub(name, #POLLEN + 1) else nil
		const other_pollen = if other then GetHoney(name) else nil
		const other_honey = if other then GetHoney(other) else nil
		if rate and other_pollen and other_honey and other_pollen > 0 and other_honey > 0 then
			pollen += other_pollen
			made += other_honey
		end
	end
	return if made > 0 then honey * pollen / made else honey
end

--- A hive that changed its color makes something else everywhere
const function ForgetFields()
	--the income would change because of the color and not because of what was bought
	fields[WAITING] = nil
	for name in fields do
		if string.sub(name, 1, 1) ~= "@" or string.sub(name, 1, #POLLEN) == POLLEN then
			fields[name] = nil
		end
	end
end

--how much of the promised gain earlier purchases really brought, saved with the rest. `Items` has every kind of gear,
--`Hours` counts all purchases and `Honey` adds up their shares.
const GAINS = "@Gains"
const MIN_SHARE, MAX_SHARE = 0.5, 1.5
--the same item is rarely bought twice, so what a purchase teaches counts for its kind. Other kinds only follow a bit.
const OTHER_KINDS = 0.25

--- Corrects a gain from the model with what gear of the same kind did on this account
const function Correct(kind: string, gain: number): number
	const learned = fields[GAINS]
	if not learned then
		return gain
	end
	const average = learned.Honey / math.max(learned.Hours, 1)
	const share = learned.Items[kind] or 1 + (average - 1) * OTHER_KINDS
	return gain * math.clamp(share, MIN_SHARE, MAX_SHARE)
end

--the last hour has to be completely after the purchase
const MEASURE_HOURS = RECENT_HOURS

--- Remembers the income before something was bought, so the real gain can be checked later
const function AddPurchase(kind: string, gain: number)
	const waiting = fields[WAITING]
	const before = if waiting then waiting.Honey else GetIncome()
	if not before or before <= 0 or gain < 0.05 then
		return
	end

	const items = if waiting then waiting.Items else {}
	items[kind] = (1 + (items[kind] or 0)) * (1 + gain) - 1
	fields[WAITING] = { Hours = 0, Honey = before, Items = items }
	save()
end

const function check_purchases()
	const waiting = fields[WAITING]
	const first = recent[1]
	--after a rejoin the income has to settle again first
	if not waiting or waiting.Hours < MEASURE_HOURS or not first or os.clock() - first.Time < INCOME_SECONDS then
		return
	end
	const now = GetRecent()
	if not now then
		return
	end

	--more than one at once can only be judged together
	fields[WAITING] = nil
	local promised = 1
	const kinds: { string } = {}
	for kind, gain in waiting.Items do
		promised *= 1 + gain
		table.insert(kinds, kind)
	end
	if promised <= 1 then
		return
	end

	const real = now / math.max(waiting.Honey, 1) - 1
	Stats.Note(
		`{table.concat(kinds, " and ")} {FormatNum(waiting.Honey)}/h to {FormatNum(now)}/h, expected {math.round(
			(promised - 1) * 100
		)}% more, got {math.round(real * 100)}%`
	)
	const share = math.clamp(real / (promised - 1), MIN_SHARE, MAX_SHARE)
	const learned: FieldRate = fields[GAINS] or { Hours = 1, Honey = 1, Items = {} }
	fields[GAINS] = learned
	for _, kind in kinds do
		--one result can be luck, so it only moves halfway
		learned.Items[kind] = ((learned.Items[kind] or 1) + share) / 2
	end
	--half of the old ones are forgotten after a while
	if learned.Hours >= 12 then
		learned.Hours /= 2
		learned.Honey /= 2
	end
	learned.Hours += 1
	learned.Honey += share
end

--- Where the time went since the last call, biggest first
const function GetTimes(): string
	const names: { string } = {}
	local total = 0
	for name, seconds in times do
		table.insert(names, name)
		total += seconds
	end
	table.sort(names, function(a: string, b: string)
		return times[a] > times[b]
	end)

	const parts: { string } = {}
	for i = 1, math.min(#names, 6) do
		table.insert(parts, `{names[i]} {math.round(times[names[i]] / total * 100)}%`)
	end
	table.clear(times)
	return table.concat(parts, ", ")
end

const function add_recent(honey: number)
	const now = os.clock()
	table.insert(recent, { Time = now, Honey = honey })
	recent_honey += honey

	while recent[1] and now - recent[1].Time > RECENT_HOURS * 3600 do
		recent_honey -= recent[1].Honey
		table.remove(recent, 1)
	end
end

const function get_farmed_field(): string?
	const current = State.Task1
	return if State.Active and current and FARM_TASKS[current.Name] then State.FarmingFieldName else nil
end

const function Start()
	load()

	Tasks.Add("autopilot_rates", function()
		const honey_value = Player.CoreStats.Honey
		local last_task: string?
		local last_field = get_farmed_field()
		local last_honey = honey_value.Value
		local last_items = table.clone(Remotes.Cache().Eggs :: { [string]: number? })
		local last_time = os.clock()
		local last_save = last_time

		while true do
			task.wait(SAMPLE_INTERVAL)

			const now = os.clock()
			const field = get_farmed_field()
			const honey = honey_value.Value
			const current = State.Task1
			const task_name: string = if current then current.Name else "none"
			times[task_name] = (times[task_name] or 0) + now - last_time
			const eggs = Remotes.Cache().Eggs :: { [string]: number? }

			--buying things isn't a loss
			const gained = math.max(0, honey - last_honey)
			add_recent(gained)
			const waiting = fields[WAITING]
			if waiting then
				waiting.Hours += (now - last_time) / 3600
			end

			const items, used = Stats.Compare(last_items, eggs)
			Stats.TakeBought(items)
			const farmed = if field == last_field then field else nil
			if farmed then
				Add(farmed, (now - last_time) / 3600, gained, items)
			end
			Stats.Sample(now - last_time, task_name, farmed, gained, items, used)
			if last_task and task_name ~= last_task then
				Stats.Count("Switches", task_name)
			end
			last_task = task_name
			const step = State.Task2
			if step then
				--converting is a step of farming, so the task alone doesn't show it
				Stats.Count("Steps", step.Name)
			end

			last_field, last_honey, last_time = field, honey, now
			last_items = table.clone(eggs)

			if now - last_save >= SAVE_INTERVAL then
				last_save = now
				const first = recent[1]
				const income = GetRecent()
				if first and income and now - first.Time >= INCOME_SECONDS then
					fields[INCOME] = { Hours = 1, Honey = income, Items = {} }
				end
				check_purchases()
				save()
			end
		end
	end)
end

const function Stop()
	if loaded then
		save()
	end
	Tasks.Cancel("autopilot_rates")
end

return {
	Add = Add,
	GetHoney = GetHoney,
	GetItem = GetItem,
	AddPollen = AddPollen,
	ForgetFields = ForgetFields,
	GetPollen = GetPollen,
	SetStrength = SetStrength,
	GetRecent = GetRecent,
	GetIncome = GetIncome,
	GetTimes = GetTimes,
	Correct = Correct,
	AddPurchase = AddPurchase,
	Start = Start,
	Stop = Stop,
}
