-- Sends a data report to discord as plain text every two hours, made to be copied. It only reads what stats.luau
-- counted, nothing in here changes what autopilot does.

const State = require("@s/state")
const StateConfig = require("@s/core/config").State
const Tasks = require("@s/core/tasks")
const Remotes = require("@s/remotes")
const Webhook = require("@s/integrations/webhook")
const FormatNum = require("@s/utils/format").FormatNum
const Title = require("@s/build_title")

const Autopilot = require("@s/features/autopilot")
const Amulets = require("@s/features/autopilot/amulets")
const Bees = require("@s/features/autopilot/bees")
const Blender = require("@s/features/autopilot/blender")
const Model = require("@s/features/autopilot/model")
const Plan = require("@s/features/autopilot/plan")
const Rates = require("@s/features/autopilot/rates")
const Report = require("@s/features/autopilot/report")
const Shop = require("@s/features/autopilot/shop")
const Stats = require("@s/features/autopilot/stats")

const Services = require("@s/services")
const Player = Services.LocalPlayer
const HttpService = Services.HttpService

const SAVE_PATH = `atlas/_autopilot_report_{Player.UserId}.json`
const REPORT_SECONDS = 2 * 3600
--too little to learn anything from
const MIN_ACTIVE = 600
const CHECK_INTERVAL = 30
const SAVE_INTERVAL = 300
const RETRY_SECONDS = 600
--discord allows 2000 characters in one message
const MAX_LENGTH = 1900
const MAX_MESSAGES = 4
const MESSAGE_DELAY = 2

local started = false
local sending = false
local retry_at = 0
local last_save = 0

--- Discord would turn some of these into formatting or a ping
const function clean(text: string): string
	return (string.gsub(string.gsub(string.gsub(text, "[*~`|@]", ""), "_", " "), "https?://%S+", "link"))
end

const function percent(part: number, total: number): string
	return `{math.round(part / math.max(total, 1) * 100)}%`
end

--- Biggest first, names decide when two are the same
const function sorted(counts: { [string]: number }): { string }
	const names: { string } = {}
	for name, amount in counts do
		if amount ~= 0 then
			table.insert(names, name)
		end
	end
	table.sort(names, function(a: string, b: string)
		if counts[a] ~= counts[b] then
			return counts[a] > counts[b]
		end
		return a < b
	end)
	return names
end

const function list(counts: { [string]: number }?, limit: number?): string
	const parts: { string } = {}
	const values = counts or {}
	for i, name in sorted(values) do
		if limit and i > limit then
			break
		end
		table.insert(parts, `{name} {FormatNum(values[name])}`)
	end
	return if #parts > 0 then table.concat(parts, ", ") else "none"
end

const function get_quests(): { [string]: number }
	const data = Remotes.Cache()
	const counts: { [string]: number } = { Single = if data.Quests.Completed then #data.Quests.Completed else 0 }
	for pool, amount in data.Totals.QuestPoolCounts or {} do
		counts[pool] = amount or 0
	end
	return counts
end

const function get_level(bees: { Plan.PlanBee }): number
	local total = 0
	for _, bee in bees do
		total += bee.Level
	end
	return total / math.max(#bees, 1)
end

--- Remembers where a new period started from
const function mark_start()
	const first = Stats.Period.First
	if first.Level then
		return
	end
	first.Level = get_level(Bees.Get(Remotes.Cache()))
	for pool, amount in get_quests() do
		first[`Quest {pool}`] = amount
	end
end

const function describe_hive(bees: { Plan.PlanBee }): (string, { [string]: number })
	const counts: { [string]: number } = {}
	const levels: { [string]: number } = {}
	for _, bee in bees do
		const name = if bee.Gifted then `{bee.Type}+` else bee.Type
		counts[name] = (counts[name] or 0) + 1
		const level = `L{bee.Level}`
		levels[level] = (levels[level] or 0) + 1
	end
	return list(counts), levels
end

const function describe_gear(): string
	const data = Remotes.Cache()
	const owned: { [string]: boolean? } = {}
	for _, gear in Model.Gear do
		const item = Shop.Find(gear.Name)
		if item and Shop.Owns(item, data) then
			owned[gear.Name] = true
		end
	end

	const names: { string } = {}
	for _, gear in Model.GetWorn(owned) do
		table.insert(names, gear.Name)
	end
	table.sort(names)
	return if #names > 0 then table.concat(names, ", ") else "none"
end

const function describe_needs(offer: Plan.PlanOffer): string
	const needs: { [string]: number } = {}
	for _, craft in offer.Needs.Crafts do
		needs[`{craft.Type} (craft)`] = craft.Amount
	end
	for name, amount in offer.Needs.Raw do
		needs[name] = amount or 0
	end
	return `{offer.Name}: {list(needs, 12)}`
end

const function get_lines(): { string }
	const period = Stats.Period
	const counts = period.Counts
	const data = Remotes.Cache()
	const bees = Bees.Get(data)
	const level = get_level(bees)
	const hours = math.max(period.Active / 3600, 1 / 3600)
	const state = Autopilot.State

	local gifted = 0
	for _, bee in bees do
		gifted += if bee.Gifted then 1 else 0
	end
	const hive, levels = describe_hive(bees)

	const lines = {
		`AUTOPILOT DATA {Title}, {Player.Name}`,
		string.format(
			"Time: %.2fh running of %.2fh, %i starts%s",
			hours,
			(os.time() - period.Started) / 3600,
			period.Sessions,
			if Report.IsDry() then ", DRY RUN" else ""
		),
		`Plan: {StateConfig.autopilot_target}, stage {state.Stage or "?"}, {Plan.GetPhase()} hive, {FormatNum(
			math.max(0, state.Left - Shop.GetHoney())
		)} honey left{if state.Ready then ", reached" else ""}`,
		`Honey: {FormatNum(period.Honey / hours)}/h, last hour {FormatNum(Rates.GetRecent() or 0)}/h, bank {FormatNum(
			Shop.GetHoney()
		)}, bag {FormatNum(Player.CoreStats.Capacity.Value)}`,
		string.format(
			"Bees: %i of %i slots, level %.2f to %.2f, %i gifted, %i gifted types, star amulet tier %i %s",
			#bees,
			data.UnlockedCells or 25,
			period.First.Level or level,
			level,
			gifted,
			Remotes.StatTools.GetDiscoveredGiftedTypesCount(data) or 0,
			Amulets.GetStarTier(data),
			Amulets.GetPassive(data) or "without passive"
		),
	}

	--one line per field, with what it dropped per hour
	const seconds: { [string]: number } = {}
	for name, field in period.Fields do
		seconds[name] = field.Seconds
	end
	for _, name in sorted(seconds) do
		const field = period.Fields[name]
		const field_hours = field.Seconds / 3600
		if field_hours < 0.05 then
			break
		end
		const items: { [string]: number } = {}
		for item, amount in field.Items do
			items[item] = amount / field_hours
		end
		table.insert(
			lines,
			string.format(
				"Field %s: %.1fh, %s/h, drops/h %s",
				name,
				field_hours,
				FormatNum(field.Honey / field_hours),
				list(items, 5)
			)
		)
	end

	const shares: { string } = {}
	for i, name in sorted(period.Tasks) do
		if i > 14 then
			break
		end
		table.insert(shares, `{name} {percent(period.Tasks[name], period.Active)}`)
	end
	table.insert(lines, `Tasks: {table.concat(shares, ", ")}`)
	table.insert(lines, `Got: {list(period.Got)}`)
	table.insert(lines, `Used: {list(period.Used)}`)

	const quests: { string } = {}
	const now = get_quests()
	for _, pool in sorted(now) do
		const before = period.First[`Quest {pool}`] or 0
		table.insert(quests, `{pool} +{now[pool] - before} ({now[pool]})`)
	end
	table.insert(lines, `Quests: {table.concat(quests, ", ")}`)

	const blender = counts.Blender
	const busy = if blender then blender.Busy or 0 else 0
	const checked = busy + (if blender then blender.Empty or 0 else 0)
	table.insert(lines, `Blender: busy {percent(busy, checked)}, started {list(counts.Crafts)}`)
	if state.Goal then
		table.insert(lines, `Goal needs {describe_needs(state.Goal)}`)
	end
	for _, future in Autopilot.GetFutures() do
		if future ~= state.Goal then
			table.insert(lines, `Later needs {describe_needs(future)}`)
		end
	end

	for _, name in sorted(counts.Harvests or {}) do
		table.insert(lines, `Planter {name} x{counts.Harvests[name]}: {list(counts[`Planter {name}`], 8)}`)
	end
	table.insert(lines, `Bought: {list(counts.Bought)}`)
	table.insert(lines, `Honey spent: {list(counts.Spent)}`)
	for _, note in period.Notes do
		table.insert(lines, `Result: {note}`)
	end
	table.insert(lines, `Jelly used: {list(counts.Jelly)}, rolled {list(counts.Rolls)}`)
	table.insert(lines, `Boosts: {list(counts.Boosts)}`)
	table.insert(lines, `Deaths: {list(counts.Deaths)}`)
	table.insert(lines, `Failed: {list(counts.Fails)}`)
	table.insert(lines, `Errors: {list(counts.Errors, 8)}`)
	table.insert(lines, `Hive, + is gifted: {hive}`)
	table.insert(lines, `Levels: {list(levels)}`)
	table.insert(lines, `Gear: {describe_gear()}`)
	return lines
end

--- Puts the lines into as few messages as possible
const function Split(lines: { string }): { string }
	const messages: { string } = {}
	local current = ""
	for _, line in lines do
		local left = clean(line)
		while left ~= "" do
			const room = MAX_LENGTH - #current - 1
			if #left <= room then
				current ..= (if current == "" then "" else "\n") .. left
				break
			elseif current ~= "" then
				table.insert(messages, current)
				current = ""
			else
				table.insert(messages, string.sub(left, 1, MAX_LENGTH))
				left = string.sub(left, MAX_LENGTH + 1)
			end
		end
	end
	if current ~= "" then
		table.insert(messages, current)
	end
	return messages
end

const function Build(): { string }
	const messages = Split(get_lines())
	const count = math.min(#messages, MAX_MESSAGES)
	const parts: { string } = {}
	for i = 1, count do
		table.insert(parts, if count > 1 then `{messages[i]}\n({i} of {count})` else messages[i])
	end
	return parts
end

--- Returns true when discord took everything
const function send(): boolean
	if sending then
		return false
	end
	sending = true
	const ok, done = pcall(function(): boolean
		for i, message in Build() do
			if i > 1 then
				task.wait(MESSAGE_DELAY)
			end
			if not Webhook.Post(nil, nil, message) then
				return false
			end
		end
		return true
	end)
	sending = false

	if not ok then
		Report.Write("WARN", `Data report failed: {done}`)
	end
	return ok and done == true
end

const function save()
	last_save = os.clock()
	pcall(function()
		writefile(SAVE_PATH, HttpService:JSONEncode(Stats.Period))
	end)
end

--- For the button, what was counted so far stays
const function SendNow()
	const notify = assert(State.Notify)
	if not started then
		notify("Data Report", "Turn on Autopilot first", { Type = "error" })
	elseif not Webhook.CanSend() then
		notify("Data Report", "Set up the webhook in the Webhook tab first", { Type = "error" })
	elseif send() then
		notify("Data Report", "Sent to Discord")
	else
		notify("Data Report", "Discord didn't take it, try again in a minute", { Type = "error" })
	end
end

const function check()
	mark_start()
	Stats.Count("Blender", if (Blender.GetTimeLeft() or 0) > 0 then "Busy" else "Empty")

	const period = Stats.Period
	if
		StateConfig.autopilot_data
		and os.time() - period.Started >= REPORT_SECONDS
		and period.Active >= MIN_ACTIVE
		and os.clock() >= retry_at
		and Webhook.CanSend()
	then
		if send() then
			Stats.Reset()
			--a report is about everything since the last one, so it's the same session
			Stats.Period.Sessions = 1
			mark_start()
			save()
		else
			retry_at = os.clock() + RETRY_SECONDS
		end
	elseif os.clock() - last_save >= SAVE_INTERVAL then
		save()
	end
end

const function Start()
	if not started then
		started = true
		const ok, saved = pcall(function()
			return if isfile(SAVE_PATH) then HttpService:JSONDecode(readfile(SAVE_PATH)) else nil
		end)
		if ok and saved then
			Stats.Restore(saved)
		end
		Stats.Period.Sessions += 1
	end

	Tasks.Add("autopilot_data", function()
		while true do
			task.wait(CHECK_INTERVAL)
			--a report is never worth stopping the alt for
			const ok, err = pcall(check)
			if not ok then
				Report.Write("WARN", `Data report failed: {err}`)
			end
		end
	end)
end

const function Stop()
	if started then
		save()
	end
	Tasks.Cancel("autopilot_data")
end

return {
	Split = Split,
	Build = Build,
	SendNow = SendNow,
	Start = Start,
	Stop = Stop,
}
