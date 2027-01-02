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
const MAX_HOURS = 24
const MIN_HOURS = 0.5
const RECENT_HOURS = 1
--saved next to the fields, a rejoin would start from nothing otherwise
const INCOME = "@Income"
const INCOME_SECONDS = 1800

--only these stay in one field, quests and bosses give honey and items that have nothing to do with it
const FARM_TASKS: { [string]: boolean? } = { set_field = true, quests = true }

export type FieldRate = {
	Hours: number,
	Honey: number,
	Items: { [string]: number },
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
			fields[name] = { Hours = rate.Hours, Honey = rate.Honey, Items = items }
		end
	end
end

const function save()
	pcall(function()
		writefile(SAVE_PATH, HttpService:JSONEncode(fields))
	end)
end

--- Adds a sample of farming one field
const function Add(field: string, hours: number, honey: number, items: { [string]: number })
	const rate: FieldRate = fields[field] or { Hours = 0, Honey = 0, Items = {} }
	fields[field] = rate

	rate.Hours += hours
	rate.Honey += honey
	for name, amount in items do
		rate.Items[name] = (rate.Items[name] or 0) + amount
	end

	if rate.Hours > MAX_HOURS then
		rate.Hours /= 2
		rate.Honey /= 2
		for name, amount in rate.Items do
			rate.Items[name] = amount / 2
		end
	end
end

--- Honey per hour in a field, nil until it was farmed long enough to know
const function GetHoney(field: string): number?
	const rate = fields[field]
	return if rate and rate.Hours >= MIN_HOURS then rate.Honey / rate.Hours else nil
end

--- Items per hour in a field, nil until it was farmed long enough to know
const function GetItem(field: string, item: string): number?
	const rate = fields[field]
	return if rate and rate.Hours >= MIN_HOURS then (rate.Items[item] or 0) / rate.Hours else nil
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
	for name in fields do
		if string.sub(name, 1, 1) ~= "@" or string.sub(name, 1, #POLLEN) == POLLEN then
			fields[name] = nil
		end
	end
end

--how much of the promised gain earlier purchases really brought, saved with the rest
const GAINS = "@Gains"
const MIN_SHARE, MAX_SHARE = 0.5, 1.5

--- Corrects a gain from the model with what similar gear did on this account
const function Correct(name: string, gain: number): number
	const learned = fields[GAINS]
	const share = if learned then learned.Items[name] or learned.Honey / math.max(learned.Hours, 1) else 1
	return gain * math.clamp(if share > 0 then share else 1, MIN_SHARE, MAX_SHARE)
end

type Purchase = { Name: string, Gain: number, Before: number, Time: number }
const waiting: { Purchase } = {}
--one before it has to be over before the next one can be measured
const MEASURE_SECONDS = 2 * 3600

--- Remembers the income before something was bought, so the real gain can be checked later
const function AddPurchase(name: string, gain: number)
	const before = GetIncome()
	if before and gain >= 0.05 then
		table.insert(waiting, { Name = name, Gain = gain, Before = before, Time = os.clock() })
	end
end

const function check_purchases()
	const first = waiting[1]
	if not first or os.clock() - first.Time < MEASURE_SECONDS then
		return
	end

	--more than one at once can only be judged together
	const now = GetRecent()
	local promised = 1
	for _, purchase in waiting do
		promised *= 1 + purchase.Gain
	end
	const names: { string } = {}
	for _, purchase in waiting do
		table.insert(names, purchase.Name)
	end
	table.clear(waiting)
	if not now or promised <= 1 then
		return
	end

	const real = now / math.max(first.Before, 1) - 1
	Stats.Note(
		`{table.concat(names, " and ")} {FormatNum(first.Before)}/h to {FormatNum(now)}/h, expected {math.round(
			(promised - 1) * 100
		)}% more, got {math.round(real * 100)}%`
	)
	const share = math.clamp(real / (promised - 1), MIN_SHARE, MAX_SHARE)
	const learned = fields[GAINS] or { Hours = 1, Honey = 1, Items = {} }
	fields[GAINS] = learned
	--`Hours` counts the purchases and `Honey` adds up their shares, half of the old ones are forgotten after a while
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

			const items, used = Stats.Compare(last_items, eggs)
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
	GetRecent = GetRecent,
	GetIncome = GetIncome,
	GetTimes = GetTimes,
	Correct = Correct,
	AddPurchase = AddPurchase,
	Start = Start,
	Stop = Stop,
}
