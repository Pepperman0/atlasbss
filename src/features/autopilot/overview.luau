-- Everything the Autopilot tab tells the player: the plan before it starts, how far it is, and what only they can do
const Config = require("@s/core/config")
const StateConfig = Config.State
const Remotes = require("@s/remotes")
const Player = require("@s/services").LocalPlayer
const FormatNum = require("@s/utils/format").FormatNum
const Choices = require("@s/utils/constants/autopilot_choices")
const Webhook = require("@s/integrations/webhook")

const Autopilot = require("@s/features/autopilot")
const Plan = require("@s/features/autopilot/plan")
const Model = require("@s/features/autopilot/model")
const Targets = require("@s/features/autopilot/targets")
const Bees = require("@s/features/autopilot/bees")
const Shop = require("@s/features/autopilot/shop")
const Amulets = require("@s/features/autopilot/amulets")
const Limits = require("@s/features/autopilot/limits")
const Consent = require("@s/features/autopilot/consent")
const Health = require("@s/features/autopilot/health")
const Rates = require("@s/features/autopilot/rates")
const Report = require("@s/features/autopilot/report")
const BuildTitle = require("@s/build_title")

const BAR_LENGTH = 12
const MAX_DECISIONS = 8
--a guiding star lands in one of this many fields
const STAR_FIELDS = 5
const MAX_PURCHASES = 5
const MAX_REPLACED = 8
--a few numbers that come from simulated accounts, see GetTime
const GROWTH_HOURS, GROWTH_DAYS = 20, 2.9
const SPREAD_LOW, SPREAD_HIGH = 0.65, 1.5

const function set(id: string, text: string)
	const update = Config.GetUpdateEvent(id)
	if update then
		update(text)
	end
end

const function plural(amount: number, name: string): string
	return `{amount} {name}{if amount == 1 then "" else "s"}`
end

--- 12 Bubble, 3 Frosty +2 more
const function describe_counts(counts: { [string]: number }, most: number): string
	const names: { string } = {}
	for name in counts do
		table.insert(names, name)
	end
	table.sort(names, function(a: string, b: string): boolean
		return if counts[a] == counts[b] then a < b else counts[a] > counts[b]
	end)

	const parts: { string } = {}
	for i = 1, math.min(#names, most) do
		table.insert(parts, `{counts[names[i]]} {names[i]}`)
	end
	const more = #names - most
	return table.concat(parts, ", ") .. (if more > 0 then ` and {more} more types` else "")
end

const function get_level(bees: { Plan.PlanBee }): number
	local total = 0
	for _, bee in bees do
		total += bee.Level
	end
	return if #bees > 0 then total / #bees else 0
end

--- What kind of account this is, in a few words
const function GetKind(bees: { Plan.PlanBee }): string
	const count = #bees
	const stage = if count < 15
		then "new"
		elseif count < 30 then "early"
		elseif count < 45 or get_level(bees) < 12 then "mid-game"
		else "late-game"

	const colors = Model.CountColors(bees)
	const most = math.max(colors.Blue, colors.Red, colors.White)
	const color = if count < 10 or most < count * 0.5
		then "mixed"
		elseif most == colors.Blue then "blue"
		elseif most == colors.Red then "red"
		else "white"
	return `{stage} account with a {color} hive`
end

const function bar(label: string, now: number, goal: number, text: string?): string
	const share = if goal > 0 then math.clamp(now / goal, 0, 1) else 1
	const filled = math.floor(share * BAR_LENGTH + 0.5)
	return `{string.rep("■", filled)}{string.rep("□", BAR_LENGTH - filled)}  {label} {text or `{now}/{goal}`}`
end

--- A bar for everything the target needs
const function GetProgress(bees: { Plan.PlanBee }): { string }
	const data = Remotes.Cache()
	const target = Autopilot.GetTarget()
	const level = get_level(bees)
	const lines = {
		bar("Bees", #bees, target.Slots),
		bar("Level", level, target.Level, `{string.format("%.1f", level)}/{target.Level}`),
	}

	const filler = target.Core or target.Filler
	if filler and target.Fillers > 0 then
		local count = 0
		for _, bee in bees do
			count += if bee.Type == filler then 1 else 0
		end
		table.insert(lines, bar(`{filler} Bees`, count, target.Fillers))
	end

	if #target.Must > 0 then
		local owned = 0
		const missing: { string } = {}
		for _, name in target.Must do
			const item = Shop.Find(name)
			if item and Shop.Owns(item, data) then
				owned += 1
			else
				table.insert(missing, name)
			end
		end
		table.insert(
			lines,
			bar(
				"Gear",
				owned,
				#target.Must,
				`{owned}/{#target.Must}{if #missing > 0 then `, missing {table.concat(missing, ", ")}` else ""}`
			)
		)
	end

	if target.NeedsPassive then
		const has = Amulets.GetPassive(data) == target.Passives[1]
		table.insert(lines, bar(target.Passives[1], if has then 1 else 0, 1))
	end
	return lines
end

--- Days until the target is done, from the honey that's left. An account gets faster on the way, so the time at
--- today's rate is far too long. How much faster was fitted to simulated accounts, which is why it's a wide range.
const function GetTime(): string
	const state = Autopilot.State
	if state.Ready then
		return "The target is finished, everything from here on makes it better."
	end

	const rate = Rates.GetRecent() or Rates.GetIncome() or 0
	const left = math.max(0, state.Left - Shop.GetHoney())
	if rate <= 0 or left <= 0 then
		return "Time left: it has to farm for a while first"
	end

	const hours = left / rate
	const days = GROWTH_DAYS * math.log(1 + hours / GROWTH_HOURS)
	const low, high = days * SPREAD_LOW, days * SPREAD_HIGH
	const text = if high < 1
		then "less than a day"
		elseif high < 3 then `{math.max(1, math.floor(low))} to {math.ceil(high)} days`
		else `about {math.max(1, math.floor(low))} to {math.ceil(high)} days`
	return `Time left: {text} of running (an estimate from simulations, luck with mythic bees changes it a lot)`
end

--- What would happen on this account with the settings that are picked right now
const function GetPlan(): string
	if StateConfig.autopilot_target == Choices.NoTarget then
		return "Pick a target in step 1, then the plan shows here"
	end

	const data = Remotes.Cache()
	const bees = Bees.Get(data)
	if #bees == 0 and (data.Eggs.Basic or 0) == 0 then
		return "The stats of this account haven't loaded yet, press Refresh in a moment"
	end

	const chosen = Targets.Get(StateConfig.autopilot_target)
	const target = Autopilot.GetTarget()
	const lines: { string } = {}

	local gifted, mythics, events = 0, 0, 0
	const types: { [string]: number } = {}
	for _, bee in bees do
		gifted += if bee.Gifted then 1 else 0
		mythics += if bee.Rarity == "Mythic" then 1 else 0
		events += if bee.Rarity == "Event" then 1 else 0
		types[bee.Type] = (types[bee.Type] or 0) + 1
	end
	table.insert(lines, `YOU HAVE: a {GetKind(bees)}`)
	table.insert(
		lines,
		`{plural(#bees, "bee")} at level {string.format("%.1f", get_level(bees))}, {gifted} gifted, {mythics} mythic, {events} event, {FormatNum(
			Player.CoreStats.Honey.Value
		)} honey`
	)

	table.insert(lines, "")
	table.insert(lines, `IT BECOMES: {chosen.Name}`)
	table.insert(
		lines,
		`{target.Slots} bees at level {target.Level}{if target.Filler
			then `, at least {target.Fillers} {target.Core or target.Filler} Bees`
			else ""}{if #target.Must > 0 then `, {table.concat(target.Must, ", ")}` else ""}`
	)
	if chosen.Via then
		table.insert(
			lines,
			`It grows as a blue hive first and switches with the {table.concat(
				{ chosen.Via.Gear, table.unpack(chosen.Via.Also or {}) },
				" and "
			)} at level {chosen.Via.Level}.`
		)
	end

	const replaced: { [string]: number } = {}
	local count = 0
	for _, bee in Plan.GetSpareBees(bees, Autopilot.GetSpareMode(), true) do
		replaced[bee.Type] = (replaced[bee.Type] or 0) + 1
		count += 1
	end
	table.insert(lines, "")
	table.insert(
		lines,
		if count > 0
			then `BEES IT MAY REPLACE ({count}): {describe_counts(replaced, MAX_REPLACED)}`
			else "BEES IT MAY REPLACE: none right now"
	)
	table.insert(
		lines,
		if Plan.CanReplaceMythics()
			then "Blue mythic bees without a gift, mutation or beequip are replaced as well."
			else "Mythic bees are never replaced."
	)
	if StateConfig.autopilot_rule == "Only If Needed" then
		table.insert(lines, "Gifted and event bees outside the plan only go when nothing else is left.")
	end

	const purchases: { string } = {}
	for _, offer in Autopilot.State.Queue do
		if #purchases < MAX_PURCHASES then
			table.insert(purchases, `{#purchases + 1}. {offer.Name} ({FormatNum(offer.Total)})`)
		end
	end
	table.insert(lines, "")
	table.insert(lines, if #purchases > 0 then "FIRST PURCHASES:" else "FIRST PURCHASES: nothing yet")
	for _, text in purchases do
		table.insert(lines, text)
	end

	const notes: { string } = {}
	if chosen.Experimental then
		table.insert(notes, "Turning red or white hasn't been tested on a real account yet, only the blue part.")
		table.insert(
			notes,
			"Guides say that these hives earn little when nobody plays, and take months to get. Pick Blue Main if it should run by itself."
		)
	end
	const star_ranks = Autopilot.GetStarRanks()
	const can_land: { string } = {}
	for _, rank in star_ranks do
		if rank.Less >= STAR_FIELDS then
			table.insert(
				notes,
				`The star can't land in {rank.Field} yet: {rank.Less} fields have less pollen, it has to be one of the lowest {STAR_FIELDS}.`
			)
		else
			table.insert(can_land, rank.Field)
		end
	end
	if #can_land > 0 then
		table.insert(
			notes,
			`The star can land in {table.concat(can_land, ", ")}, or in one of the other fields with the least pollen.`
		)
	end
	if #star_ranks > STAR_FIELDS then
		table.insert(
			notes,
			`You picked {#star_ranks} fields for the star. Only {STAR_FIELDS} can get one at a time, so pick {STAR_FIELDS} or fewer.`
		)
	end
	if chosen.Supports and StateConfig.autopilot_main == "" then
		table.insert(notes, "No main account is set, so it only works on itself. Type your main's username in step 1.")
	end
	const colors = Model.CountColors(bees)
	local outside = 0
	for name, amount in types do
		if Bees.GetRarity(name) == "Mythic" and name ~= target.Filler and not target.Final[name] then
			outside += amount
		end
	end
	if outside > 0 then
		table.insert(
			notes,
			`This target has no use for {plural(outside, "mythic bee")} you have. They stay, but take up slots.`
		)
	end
	if
		not chosen.Color
		and #bees >= 30
		and math.max(colors.Red, colors.White) > colors.Blue * 2
		and get_level(bees) >= 12
	then
		table.insert(notes, "This hive is already far on another color, and this target turns it blue.")
	end
	if not Webhook.CanSend() then
		table.insert(notes, "Without a webhook you only see what it does in here.")
	end
	if #notes > 0 then
		table.insert(lines, "")
		table.insert(lines, "GOOD TO KNOW:")
		for _, note in notes do
			table.insert(lines, `- {note}`)
		end
	end
	return table.concat(lines, "\n")
end

--- Things autopilot can't do or isn't allowed to do
const function GetNeeds(): { string }
	const needs: { string } = {}
	if not Consent.IsStarted() then
		table.insert(needs, "Open Setup and do steps 1 to 3")
	end
	if Autopilot.State.CanSwitch then
		table.insert(
			needs,
			`Ready to turn into a {StateConfig.autopilot_target}. Turn on "Replace Blue Mythic Bees" in Limits to begin`
		)
	end
	for _, line in Autopilot.GetStuck() do
		table.insert(needs, line)
	end
	return needs
end

const function get_headline(): string
	if not StateConfig.autopilot then
		return "Turn on Autopilot to begin"
	elseif StateConfig.autopilot_pause then
		return "Paused"
	elseif not Consent.IsStarted() then
		return if StateConfig.autopilot_target == Choices.NoTarget
			then "Only farming for now. Next: open Setup and pick what this account should become."
			else "Only farming for now. Next: open Setup, read the plan and press Start."
	elseif StateConfig.autopilot_dry then
		return "Farming, and only writing down what it would do"
	elseif Autopilot.State.Ready then
		return `{StateConfig.autopilot_target} is finished`
	elseif Autopilot.State.Stage == "Support" then
		return `Supporting {StateConfig.autopilot_main}`
	end
	const working = `Working towards: {StateConfig.autopilot_target}`
	const waiting = #GetNeeds()
	if waiting == 0 then
		return working
	end
	return `{working}. {waiting} {if waiting == 1 then "thing needs" else "things need"} you, see Needs You.`
end

const function hide(text: string, name: string?): string
	if not name or name == "" then
		return text
	end
	return (string.gsub(text, (string.gsub(name, "%p", "%%%0")), "<name>"))
end

--- What someone helping needs to know, to paste into a chat. Without usernames.
const function GetHelp(): string
	const function yes(value: unknown): string
		return if value then "yes" else "no"
	end
	const off = Health.GetDisabled()
	const lines = {
		BuildTitle,
		`Autopilot: {yes(StateConfig.autopilot)}, paused: {yes(StateConfig.autopilot_pause)}, only showing: {yes(
			StateConfig.autopilot_dry
		)}`,
		`Target: {StateConfig.autopilot_target}`,
		`Started: {yes(Consent.IsStarted())}`,
		`Bees: {#Bees.Get(Remotes.Cache())}`,
		`Turned off by itself: {if #off > 0 then table.concat(off, ", ") else "nothing"}`,
		"Needs you:",
	}
	for _, need in GetNeeds() do
		table.insert(lines, `- {need}`)
	end
	table.insert(lines, "Last decisions:")
	for _, decision in Report.GetDecisions(15) do
		table.insert(lines, `- {decision}`)
	end
	return hide(hide(table.concat(lines, "\n"), StateConfig.autopilot_main), Player.Name)
end

const function describe_limits(): string
	const parts: { string } = {}
	const honey, tickets = Limits.GetKeptHoney(), Limits.GetKeptTickets()
	const typed = tostring(StateConfig.autopilot_keep_honey or "")
	if honey > 0 then
		table.insert(parts, `Always keeps {FormatNum(honey)} honey.`)
	elseif typed ~= "" and typed ~= "0" then
		table.insert(parts, `"{typed}" isn't a number, so no honey is kept. Write it like 500m or 2b.`)
	end
	const typed_tickets = tostring(StateConfig.autopilot_keep_tickets or "")
	if tickets > 0 then
		table.insert(parts, `Always keeps {FormatNum(tickets)} tickets.`)
	elseif typed_tickets ~= "" and typed_tickets ~= "0" then
		table.insert(parts, `"{typed_tickets}" isn't a number, so no tickets are kept. Write it like 500.`)
	end
	return if #parts > 0 then table.concat(parts, " ") else "No honey or tickets are kept back."
end

const function describe_locked(bees: { Plan.PlanBee }): string
	local locked, mythics = 0, 0
	for _, bee in bees do
		if bee.Locked then
			locked += 1
		elseif bee.Rarity == "Mythic" and not Plan.CanReplaceMythics() then
			mythics += 1
		end
	end
	return `{locked + mythics} of {plural(#bees, "bee")} protected right now{if mythics > 0
		then `, {mythics} of them because they're mythic`
		else ""}.`
end

--- Only the texts that don't need a running autopilot
const function UpdateInfo()
	const target = Targets.Get(StateConfig.autopilot_target)
	set(
		"autopilot_target_info",
		if StateConfig.autopilot_target == Choices.NoTarget
			then "Your main account: Blue Main, Red Main, White Main or Tide Account. An extra account that helps your main: Tad, Fuzzy or Guiding Alt."
			else target.Info .. (if target.Experimental then " Experimental." else "")
	)
	set("autopilot_speed_info", Choices.SpeedInfo[StateConfig.autopilot_speed] or "")
	set("autopilot_rule_info", Choices.RuleInfo[StateConfig.autopilot_rule] or "")
	set("autopilot_limits_info", describe_limits())
	set("autopilot_headline", get_headline())
	set(
		"autopilot_started",
		if Consent.IsStarted()
			then `Started. {if StateConfig.autopilot
				then "You can change everything here at any time."
				else "Turn on Autopilot to continue."}`
			else "Until you press Start twice it only farms. Nothing is bought, hatched, fed or given away."
	)
end

const function Update()
	UpdateInfo()
	if not StateConfig.autopilot then
		return
	end

	const bees = Bees.Get(Remotes.Cache())
	set("autopilot_progress", table.concat(GetProgress(bees), "\n"))
	set("autopilot_time", GetTime())
	set("autopilot_lock_info", describe_locked(bees))

	const needs = GetNeeds()
	for i, need in needs do
		needs[i] = `- {need}`
	end
	set("autopilot_stuck", if #needs > 0 then table.concat(needs, "\n") else "Nothing right now")

	const later = Autopilot.GetLongQuests()
	set("autopilot_later", if #later > 0 then table.concat(later, "\n") else "None")

	const off = Health.GetDisabled()
	set(
		"autopilot_health",
		if #off > 0
			then `These stopped working: {table.concat(off, ", ")}. Everything else goes on. To try them again, rejoin and run the script again. A game update is the usual reason.`
			else "Nothing, everything works"
	)

	const decisions = Report.GetDecisions(MAX_DECISIONS)
	set("autopilot_why", if #decisions > 0 then table.concat(decisions, "\n") else "Nothing yet")
end

const function UpdatePlan()
	if not StateConfig.autopilot then
		set("autopilot_plan", "Turn on the Autopilot switch in Home to see the plan")
		return
	end
	Autopilot.Refresh(true)
	set("autopilot_plan", GetPlan())
end

return {
	GetHelp = GetHelp,
	GetKind = GetKind,
	GetPlan = GetPlan,
	GetTime = GetTime,
	GetNeeds = GetNeeds,
	GetProgress = GetProgress,
	Update = Update,
	UpdateInfo = UpdateInfo,
	UpdatePlan = UpdatePlan,
}
