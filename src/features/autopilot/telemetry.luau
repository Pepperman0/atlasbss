-- Sends a data report to discord as a text file every two hours, made to be passed on. It only reads what stats.luau
-- counted, nothing in here changes what autopilot does.

const Types = require("@s/types")
const State = require("@s/state")
const Config = require("@s/core/config")
const StateConfig = Config.State
const Tasks = require("@s/core/tasks")
const Remotes = require("@s/remotes")
const SecureCall = require("@s/remotes/secure_call")
const Field = require("@s/movement/field")
const Planters = require("@s/features/planters")
const Nectars = require("@s/utils/constants/planters/nectars")
const Webhook = require("@s/integrations/webhook")
const FormatNum = require("@s/utils/format").FormatNum
const Title = require("@s/build_title")

const Autopilot = require("@s/features/autopilot")
const Amulets = require("@s/features/autopilot/amulets")
const Bees = require("@s/features/autopilot/bees")
const Blender = require("@s/features/autopilot/blender")
const Health = require("@s/features/autopilot/health")
const Model = require("@s/features/autopilot/model")
const Plan = require("@s/features/autopilot/plan")
const Rates = require("@s/features/autopilot/rates")
const Report = require("@s/features/autopilot/report")
const Shop = require("@s/features/autopilot/shop")
const Stats = require("@s/features/autopilot/stats")

const Services = require("@s/services")
const Player = Services.LocalPlayer
const HttpService = Services.HttpService
const RunService = Services.RunService
const ReplicatedStorage = Services.ReplicatedStorage

const REPORT_DECISIONS = 20
const SAVE_PATH = `atlas/_autopilot_report_{Player.UserId}.json`
const REPORT_SECONDS = 2 * 3600
--too little to learn anything from
const MIN_ACTIVE = 600
const CHECK_INTERVAL = 30
const SAVE_INTERVAL = 300
const RETRY_SECONDS = 600
--discord allows 2000 characters in one message
const MAX_LENGTH = 1900
const MAX_MESSAGES = 6
--how often buffs were looked at, counted with them
const CHECKS = "All checks"
const FRAMES = 10
const SLOW_FPS = 20
const SWITCHES = {
	"autopilot_jelly",
	"autopilot_gift",
	"autopilot_mutate",
	"autopilot_beequips",
	"autopilot_boost",
	"autopilot_converters",
	"autopilot_printer",
	"autopilot_runes",
	"autopilot_learn",
}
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

--- Reports are made to be passed on, so they only have a name when the player wants that
const function get_name(): string
	return if StateConfig.autopilot_data_name then Player.Name else "no name"
end

const function add_head(lines: { string })
	const period = Stats.Period
	const data = Remotes.Cache()
	const bees = Bees.Get(data)
	const level = get_level(bees)
	const hours = math.max(period.Active / 3600, 1 / 3600)
	const state = Autopilot.State

	local gifted = 0
	for _, bee in bees do
		gifted += if bee.Gifted then 1 else 0
	end
	for _, line in
		{
			`AUTOPILOT DATA {Title}, {get_name()}`,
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
	do
		table.insert(lines, line)
	end
end

const function add_fields(lines: { string })
	const period = Stats.Period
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
end

const function add_tasks(lines: { string })
	const period = Stats.Period
	const shares: { string } = {}
	for i, name in sorted(period.Tasks) do
		if i > 14 then
			break
		end
		table.insert(shares, `{name} {percent(period.Tasks[name], period.Active)}`)
	end
	table.insert(lines, `Tasks: {table.concat(shares, ", ")}`)

	const steps: { [string]: number } = period.Counts.Steps or {}
	local total = 0
	for _, amount in steps do
		total += amount
	end
	const parts: { string } = {}
	for i, name in sorted(steps) do
		if i > 12 then
			break
		end
		table.insert(parts, `{name} {percent(steps[name], total)}`)
	end
	table.insert(lines, `Switched to: {list(period.Counts.Switches, 12)}`)
	table.insert(lines, `While farming: {if #parts > 0 then table.concat(parts, ", ") else "none"}`)
	table.insert(lines, `Honey from: {list(period.Counts.Sources, 12)}`)
	table.insert(lines, `Got: {list(period.Got)}`)
	table.insert(lines, `Used: {list(period.Used)}`)
end

const function add_quests(lines: { string })
	const period = Stats.Period
	const quests: { string } = {}
	const now = get_quests()
	for _, pool in sorted(now) do
		const before = period.First[`Quest {pool}`] or 0
		table.insert(quests, `{pool} +{now[pool] - before} ({now[pool]})`)
	end
	table.insert(lines, `Quests: {table.concat(quests, ", ")}`)
end

const function add_blender(lines: { string })
	const period = Stats.Period
	const counts = period.Counts
	const state = Autopilot.State
	const blender = counts.Blender
	const busy = if blender then blender.Busy or 0 else 0
	const checked = busy + (if blender then blender.Empty or 0 else 0)
	table.insert(lines, `Blender: busy {percent(busy, checked)}, started {list(counts.Crafts)}`)
	table.insert(lines, `Farming for: {state.FieldFor or "honey"} in {state.Field or "?"}`)
	const offers: { string } = {}
	for i, offer in state.Offers do
		if i > 8 then
			break
		end
		table.insert(offers, `{offer.Name} {FormatNum(offer.Total)} (+{math.round((offer.Gain or 0) * 1000) / 10}%)`)
	end
	table.insert(lines, `Wants: {if #offers > 0 then table.concat(offers, ", ") else "nothing"}`)
	if state.Goal then
		table.insert(lines, `Goal needs {describe_needs(state.Goal)}`)
	end
	for _, future in Autopilot.GetFutures() do
		if future ~= state.Goal then
			table.insert(lines, `Later needs {describe_needs(future)}`)
		end
	end
end

const function add_events(lines: { string })
	const period = Stats.Period
	const counts = period.Counts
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
	table.insert(lines, `Killed: {list(counts.Kills)}`)
	table.insert(lines, `Machines: {list(counts.Machines)}`)
	table.insert(lines, `Deaths: {list(counts.Deaths)}`)
	table.insert(lines, `Failed: {list(counts.Fails)}`)
	table.insert(lines, `Errors: {list(counts.Errors, 8)}`)
end

const function add_hive(lines: { string })
	const data = Remotes.Cache()
	const bees = Bees.Get(data)
	const hive, levels = describe_hive(bees)
	const mutations: { [string]: number } = {}
	local beequips = 0
	for _, bee in bees do
		beequips += if bee.Beequip then 1 else 0
		for mutation in bee.Mutations do
			const key = `{bee.Type} {mutation}`
			mutations[key] = (mutations[key] or 0) + 1
		end
	end
	table.insert(lines, `Hive, + is gifted: {hive}`)
	table.insert(lines, `Levels: {list(levels)}, mutated: {list(mutations)}, with beequips: {beequips}`)
	table.insert(lines, `Gear: {describe_gear()}`)

	const amulets: { string } = {}
	for _, amulet in data.Amulets or {} do
		if amulet and amulet.Type then
			table.insert(amulets, amulet.Type)
		end
	end
	table.sort(amulets)
	table.insert(lines, `Amulets: {if #amulets > 0 then table.concat(amulets, ", ") else "none"}`)

	const badges: { [string]: number } = {}
	for name, tier in data.Badges or {} do
		if type(tier) == "number" then
			badges[name] = tier
		end
	end
	table.insert(lines, `Badge tiers: {list(badges)}`)
end

--- Tasks of open quests that aren't done. The same one in every report means that it's stuck.
const function add_open_quests(lines: { string })
	const data = Remotes.Cache()
	table.insert(
		lines,
		`Presents: {data.Eggs.Present or 0} in the bag, given to {list(Stats.Period.Counts.Presents)}, last try: {Stats.Present}`
	)
	for _, active in data.Quests.Active do
		const info = Remotes.QuestData[active.Name]
		const npc = if info and info.NPC then Remotes.NPCData[info.NPC :: Types.NpcName] else nil
		--quests of an old event stay in the list, but can't be handed in anymore
		const is_over = npc ~= nil and (npc.Expiration or math.huge) < workspace:GetServerTimeNow()
		if not info or info.Hidden or is_over then
			continue
		end

		const progress = Remotes.QuestProgress(info.Tasks, data, active.StartValues, info.Name)
		local tasks: any = info.Tasks
		if type(tasks) == "function" then
			tasks = SecureCall(tasks, ReplicatedStorage.Quests, data)
		end

		const parts: { string } = {}
		for i, done in progress do
			const part = if type(tasks) == "table" then tasks[i] else nil
			if part and done[1] < 1 and #parts < 8 then
				local about = ""
				for _, key in { "MonsterType", "Zone", "Color", "Item", "Toy", "Tag", "NectarType" } do
					if type(part[key]) == "string" then
						about ..= ` {part[key]}`
					end
				end
				table.insert(parts, `{part.Type}{about} {math.floor(done[1] * 100)}%`)
			end
		end
		table.insert(
			lines,
			`Open quest {info.NPC or "?"}, {active.Name}: {if #parts > 0
				then table.concat(parts, ", ")
				else "ready to hand in"}`
		)
	end
	for _, line in Autopilot.GetStuck() do
		table.insert(lines, `Stuck: {line}`)
	end
	for _, line in Autopilot.GetLongQuests() do
		table.insert(lines, `Later: {line}`)
	end
end

--- How much of the time a buff was on, and how many stacks it had
const function add_buffs(lines: { string })
	const counts = Stats.Period.Counts
	const on: { [string]: number } = counts.Buffs or {}
	const stacks: { [string]: number } = counts.Stacks or {}
	const parts: { string } = {}
	for i, name in sorted(on) do
		if name == CHECKS then
			continue
		elseif i > 30 then
			break
		end
		const average = (stacks[name] or 0) / on[name]
		table.insert(
			parts,
			`{name} {percent(on[name], on[CHECKS] or 0)}{if average > 1.05 then string.format(" x%.1f", average) else ""}`
		)
	end
	table.insert(lines, `Buffs, time on and stacks: {table.concat(parts, ", ")}`)

	const nectars: { [string]: number } = {}
	for _, nectar in Nectars do
		nectars[nectar] = math.round(Planters.GetNectarHours(nectar) * 10) / 10
	end
	const names: { string } = {}
	for _, name in sorted(nectars) do
		table.insert(names, `{name} {nectars[name]}h`)
	end
	table.insert(lines, `Nectar: {if #names > 0 then table.concat(names, ", ") else "none"}`)

	const growing: { string } = {}
	for _, planter in Remotes.GetPlanters() do
		table.insert(
			growing,
			`{planter.Type} in {Field.Find(planter.Pos) or "?"} {math.floor(planter.GrowthPercent * 100)}%`
		)
	end
	table.insert(lines, `Growing: {if #growing > 0 then table.concat(growing, ", ") else "none"}`)
end

const function add_phone(lines: { string })
	const counts = Stats.Period.Counts
	const phone: { [string]: number } = counts.Phone or {}
	const checks = math.max(phone.Checks or 0, 1)
	table.insert(
		lines,
		string.format(
			"Phone: %.0f fps, slow %s of the time, ping %.0f ms, %.0f MB lua, %i players",
			(phone.Fps or 0) / checks,
			percent(phone.Slow or 0, checks),
			(phone.Ping or 0) / checks,
			gcinfo() / 1024,
			#Services.Players:GetPlayers()
		)
	)

	const off: { string } = {}
	for boss in Config.Defaults.autopilot_bosses :: { [string]: boolean? } do
		if not StateConfig.autopilot_bosses[boss] then
			table.insert(off, boss)
		end
	end
	for _, id in SWITCHES do
		if not Config.Values[id] then
			table.insert(off, id)
		end
	end
	table.sort(off)
	const broken = Health.GetDisabled()
	table.insert(
		lines,
		`Settings: mode {StateConfig.autopilot_mode}, main {if StateConfig.autopilot_main ~= ""
			then "set"
			else "not set"}, beesmas {Remotes.IsBeesmas}, switched off: {if #off > 0
			then table.concat(off, ", ")
			else "nothing"}, broken parts: {if #broken > 0 then table.concat(broken, ", ") else "none"}`
	)
end

--- Everything the player changed in the Autopilot tab, without names
const function add_settings(lines: { string })
	const parts: { string } = {}
	for id, default in Config.Defaults do
		if string.sub(id, 1, 10) ~= "autopilot_" or id == "autopilot_main" then
			continue
		end

		const value = (StateConfig :: any)[id]
		if type(value) == "table" then
			const on: { string } = {}
			for name, is_on in value do
				if is_on then
					table.insert(on, name)
				end
			end
			table.sort(on)
			if #on > 0 and id ~= "autopilot_bosses" then
				table.insert(parts, `{string.sub(id, 11)} {table.concat(on, "+")}`)
			end
		elseif value ~= default then
			table.insert(parts, `{string.sub(id, 11)} {tostring(value)}`)
		end
	end
	table.sort(parts)
	table.insert(lines, `Changed settings: {if #parts > 0 then table.concat(parts, ", ") else "none"}`)
end

const function add_decisions(lines: { string })
	for _, text in Report.GetDecisions(REPORT_DECISIONS) do
		table.insert(lines, `Decision: {text}`)
	end
end

const sections: { { read Name: string, read Add: ({ string }) -> () } } = {
	{ Name = "Overview", Add = add_head },
	{ Name = "Fields", Add = add_fields },
	{ Name = "Tasks", Add = add_tasks },
	{ Name = "Quests", Add = add_quests },
	{ Name = "Open quests", Add = add_open_quests },
	{ Name = "Settings", Add = add_settings },
	{ Name = "Decisions", Add = add_decisions },
	{ Name = "Blender", Add = add_blender },
	{ Name = "Events", Add = add_events },
	{ Name = "Buffs", Add = add_buffs },
	{ Name = "Hive", Add = add_hive },
	{ Name = "Phone", Add = add_phone },
}

const function get_lines(): { string }
	const lines: { string } = {}
	for _, section in sections do
		--one part that breaks after a game update shouldn't cost the whole report
		const ok, err = pcall(section.Add, lines)
		if not ok then
			table.insert(lines, `{section.Name} failed: {string.sub(tostring(err), 1, 200)}`)
		end
	end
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
		const text = clean(table.concat(get_lines(), "\n"))
		const name = string.gsub(`report {get_name()} {os.date("%m-%d %H%M")}`, "[^%w%-]", "_")
		if Webhook.PostText(`{name}.txt`, text, "Autopilot data report") then
			return true
		end

		--not every executor can send files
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

const last_times: { [string]: { [string]: number? } } = {}

--- Counts every timer that was set again since the last check
const function count_changes(group: string, times: { [string]: number? })
	const old = last_times[group]
	last_times[group] = table.clone(times)
	if not old then
		return
	end
	for name, time in times do
		if time ~= old[name] then
			Stats.Count(group, name)
		end
	end
end

const function check_buffs()
	const now = workspace:GetServerTimeNow()
	Stats.Count("Buffs", CHECKS)
	for name, tile in Remotes.GetAllBuffs() do
		const duration = tile.TimerDur
		const start = tile.TimerStart
		if type(duration) ~= "number" or type(start) ~= "number" or now - start < duration then
			Stats.Count("Buffs", name)
			Stats.Count("Stacks", name, if type(tile.Combo) == "number" then tile.Combo else 1)
		end
	end
end

const function check_phone()
	local time = 0
	for _ = 1, FRAMES do
		time += RunService.Heartbeat:Wait()
	end
	const fps = FRAMES / math.max(time, 1e-3)
	Stats.Count("Phone", "Checks")
	Stats.Count("Phone", "Fps", fps)
	Stats.Count("Phone", "Ping", Player:GetNetworkPing() * 1000)
	if fps < SLOW_FPS then
		Stats.Count("Phone", "Slow")
	end
end

const function watch()
	const data = Remotes.Cache()
	count_changes("Kills", data.MonsterTimes)
	count_changes("Machines", data.ToyTimes)
end

const function check()
	mark_start()
	for _, part in { watch, check_buffs, check_phone } do
		pcall(part)
	end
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
