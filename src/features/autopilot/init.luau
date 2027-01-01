const Types = require("@s/types")
const State = require("@s/state")
const Config = require("@s/core/config")
const StateConfig = Config.State

const Remotes = require("@s/remotes")
const Field = require("@s/movement/field")
const FieldAvailable = require("@s/features/field_available")
const Quests = require("@s/features/quests")
const WindShrine = require("@s/features/wind_shrine")

const Plan = require("@s/features/autopilot/plan")
const Bees = require("@s/features/autopilot/bees")
const Shop = require("@s/features/autopilot/shop")
const Blender = require("@s/features/autopilot/blender")
const GetSettings = require("@s/features/autopilot/settings")
const Report = require("@s/features/autopilot/report")
const Health = require("@s/features/autopilot/health")
const Rates = require("@s/features/autopilot/rates")
const Fights = require("@s/features/autopilot/fights")
const Amulets = require("@s/features/autopilot/amulets")
const PlanterItems = require("@s/utils/constants/planters/planter_items")

const CoreStats = require("@s/services").LocalPlayer.CoreStats

const Format = require("@s/utils/format")
const FormatNum = Format.FormatNum
const FormatTime = Format.FormatTime

const REFRESH_INTERVAL = 15
const LOG_INTERVAL = 1800
const SUMMARY_INTERVAL = 6 * 3600
const SLOT = "Hive Slot"
const EGG = "Basic"
const LEVELS = "Bee Levels"
--hatched by the hive task, so no basic egg has to be bought
const FREE_EGGS = { "Mythic", "GiftedDiamond", "GiftedGold", "GiftedSilver", "Gold", "Silver", "Basic" }
const MAX_OFFERS = 5
const MAX_IDLE_RESERVE = 50e9
const TREAT_BOND = 10
const TREAT_PRICE = 10000
const JELLY = "RoyalJelly"
const MASK = "Diamond Mask"
--quests ask for treats all the time
const KEEP_ITEMS: { [string]: number? } = {
	Blueberry = 300,
	Strawberry = 300,
	Pineapple = 300,
	SunflowerSeed = 300,
	GingerbreadBear = 25,
}
--part of the time goes to treats that helpers need to become gifted
const TREAT_CYCLE = 4 * 3600
const TREAT_TIME = 3600
--quests can ask for these, but they're worth more than any reward
const NEVER_DONATE: { [string]: boolean? } = {
	Mythic = true,
	GiftedMythic = true,
	["Choose-A-Mythic"] = true,
	MythicJelly = true,
	StarTreat = true,
	AtomicTreat = true,
}
const HONEY_FIELDS = { "Pine Tree Forest", "Bamboo Field", "Blue Flower Field", "Dandelion Field" }

export type AutopilotState = {
	Stage: Types.PlanStage?,
	Goal: Types.PlanOffer?,
	Side: Types.PlanOffer?,
	--the hive comes first once the mask is owned
	Focus: "Gear" | "Hive",
	--event bee that tickets are saved for
	EventBee: string?,
	--honey that materials of an offer may cost
	Funds: { [string]: number? },
	--honey that nothing in the plan needs
	Spare: number,
	--next gear in order, the first one is usually the goal
	Offers: { Types.PlanOffer },
	Field: string?,
	FieldFor: string?,
	--spare honey goes into royal jelly for mythic bees
	Rolling: boolean,
	--royal jelly for gear that is being paid for
	Jelly: number,
	--items the goal needs, owned or not
	Reserved: { [string]: number },
	--ids of mobs that drop something the goal needs
	Mobs: { [string]: boolean? },
	--item one planter should grow for
	PlanterItem: string?,
}

const Autopilot: AutopilotState =
	{ Focus = "Gear", Funds = {}, Jelly = 0, Spare = 0, Offers = {}, Rolling = false, Reserved = {}, Mobs = {} }
--purchases that failed, so they don't block the rest
const skipped: { [string]: number? } = {}

local last_refresh = 0
local applied: string?
local last_honey_field: string?
local last_logged = 0
local last_summary = 0

const function get_level(bees: { Plan.PlanBee }): number
	local total = 0
	for _, bee in bees do
		total += bee.Level
	end
	return if #bees > 0 then total / #bees else 0
end

--- Honey for the treats that bring every bee to `target`
const function get_level_cost(data: Types.ClientStatCache, target: number): number
	const goal = Remotes.LevelBonds[target]
	local bond = 0

	for _, slots in data.Honeycomb do
		for _, bee in slots do
			if bee.Type and bee.Lvl < target then
				bond += math.max(0, goal - (bee.Bond or 0))
			end
		end
	end

	return bond / TREAT_BOND * TREAT_PRICE
end

const function get_jelly_price(): number
	const item = Shop.Find("RoyalJelly")
	const price = if item then Shop.GetCost(item, Remotes.Cache(), 1) else nil
	return price or 1000000
end

const costs: { [string]: { Plan.PlanItem }? } = {}

const function get_offer(name: string, recipes: { [string]: Plan.PlanRecipe? }): Plan.PlanOffer?
	const item = Shop.Find(name)
	if not item then
		return nil
	end

	const data = Remotes.Cache()
	const honey, items = Shop.GetCost(item, data)
	if not honey then
		return nil
	end

	costs[name] = items
	const needs = Plan.GetNeeds(items, data.Eggs :: { [string]: number? }, recipes)
	return {
		Name = name,
		Honey = honey,
		Needs = needs,
		Items = items,
		Total = honey + (needs.Raw.RoyalJelly or 0) * get_jelly_price(),
	}
end

const function is_skipped(name: string): boolean
	return Health.IsDisabled(name) or os.clock() < (skipped[name] or 0)
end

const function Skip(name: string, seconds: number)
	skipped[name] = os.clock() + seconds
	last_refresh = 0
end

--- Skips something that failed, longer every time it happens again
const function Fail(name: string)
	Skip(name, Health.Fail(name))
end

--- Every gear that can be worked towards right now
const function find_gear(recipes: { [string]: Plan.PlanRecipe? }, state: Plan.PlanIncome): { Plan.PlanOffer }
	const data = Remotes.Cache()
	const skip: { [string]: boolean? } = {}
	const offers: { Plan.PlanOffer } = {}

	for _, gear in Plan.Gear do
		const item = Shop.Find(gear.Name)
		if not item or is_skipped(gear.Name) or not Shop.CanBuy(item, data) then
			skip[gear.Name] = true
		end
	end

	for _, gear in Plan.GetGearCandidates(state.Owned, skip) do
		const offer = get_offer(gear.Name, recipes)
		if offer then
			offer.Gain = Plan.GetGearGain(gear, state)
			table.insert(offers, offer)
		end
	end

	return offers
end

--- Something that isn't owned yet, even when it's far down the list
const function GetOffer(name: string): Plan.PlanOffer?
	const data = Remotes.Cache()
	const item = if is_skipped(name) then nil else Shop.Find(name)
	if not item or Shop.Owns(item, data) or not Shop.CanBuy(item, data) then
		return nil
	end
	return get_offer(name, Blender.GetRecipes())
end

const function get_egg_price(): number
	const item = Shop.Find(EGG)
	const price = if item then Shop.GetCost(item, Remotes.Cache(), 1) else nil
	return price or 0
end

const function has_free_egg(data: Types.ClientStatCache): boolean
	for _, egg in FREE_EGGS do
		if (data.Eggs[egg :: Types.EggTypeName] or 0) > 0 then
			return true
		end
	end
	return false
end

--- An egg for an empty slot, or the next slot when there is none. An empty slot doesn't make any honey.
const function find_bee(recipes: { [string]: Plan.PlanRecipe? }, state: Plan.PlanIncome): Plan.PlanOffer?
	const data = Remotes.Cache()
	const slots = data.UnlockedCells or 25
	const count = #state.Levels

	local offer: Plan.PlanOffer?
	if count < slots then
		--no bees and no purchases also means that the stats haven't loaded yet
		if not is_skipped(EGG) and not has_free_egg(data) and count > 0 then
			offer = get_offer(EGG, recipes)
		end
	elseif slots < Plan.SLOTS_MAX and not is_skipped(SLOT) then
		const item = Shop.Find(SLOT)
		offer = if item and Shop.CanBuy(item, data) then get_offer(SLOT, recipes) else nil
		if offer and not has_free_egg(data) then
			offer.Total += get_egg_price()
		end
	end

	if offer then
		offer.Gain = Plan.GetBeeGain(state)
	end
	return offer
end

--- Every slot that is missing for a tadpole hive
const function get_slot_cost(data: Types.ClientStatCache): number
	const missing = Plan.SLOTS_BEFORE_GEAR - (data.UnlockedCells or 25)
	const item = if missing > 0 then Shop.Find(SLOT) else nil
	return if item then Shop.GetCost(item, data, missing) or 0 else 0
end

--- Treats for the next level that every bee should have
const function find_levels(state: Plan.PlanIncome): Plan.PlanOffer?
	local lowest = math.huge
	for _, level in state.Levels do
		lowest = math.min(lowest, level)
	end

	const target = lowest + 1
	if target > Plan.CHEAP_LEVEL or Report.IsDry() then
		return nil
	end

	const cost = get_level_cost(Remotes.Cache(), target)
	return {
		Name = LEVELS,
		Honey = cost,
		Total = cost,
		Needs = { Crafts = {}, Raw = {} },
		Gain = Plan.GetLevelGain(state, target),
	}
end

const function get_income(bees: { Plan.PlanBee }): Plan.PlanIncome
	const levels: { number } = {}
	for _, bee in bees do
		table.insert(levels, bee.Level)
	end

	const data = Remotes.Cache()
	const owned: { [string]: boolean? } = {}
	for _, gear in Plan.Gear do
		const item = Shop.Find(gear.Name)
		if item and Shop.Owns(item, data) then
			owned[gear.Name] = true
		end
	end
	return {
		Honey = Shop.GetHoney(),
		Income = Rates.GetIncome() or Plan.GuessIncome(levels, owned),
		Capacity = CoreStats.Capacity.Value,
		Levels = levels,
		Owned = owned,
	}
end

const sold: { [string]: boolean? } = {}

--- Shops sell some materials, those only cost honey
const function can_get(name: string): boolean
	local is_sold = sold[name]
	if is_sold == nil then
		const item = Shop.Find(name)
		if item then
			const honey, items = Shop.GetCost(item, Remotes.Cache(), 1)
			is_sold = honey ~= nil and honey > 0 and #items == 0
		else
			is_sold = false
		end
		sold[name] = is_sold
	end
	return is_sold == true
end

--- Which bees may be replaced by a mythic
const function GetSpareMode(): Plan.PlanSpareMode
	return if StateConfig.autopilot_replace_all then "Everything" else "Mythic"
end

const function HasMask(data: Types.ClientStatCache): boolean
	const mask = Shop.Find(MASK)
	return mask ~= nil and Shop.Owns(mask, data)
end

const function can_roll_gifted(bees: { Plan.PlanBee }): boolean
	if not StateConfig.autopilot_gift then
		return false
	end
	const targets = Plan.GetGiftedTargets(bees, Bees.GetPlannedRarities())
	return #targets > 0 and Plan.GetGiftedSlot(bees, targets, GetSpareMode()) ~= nil
end

--- Everything in the inventory the current goal doesn't need
const function GetSpareItems(): { [string]: number? }
	const spare: { [string]: number? } = {}
	for name, amount in Remotes.Cache().Eggs :: { [string]: number? } do
		const left = (amount or 0) - math.max(Autopilot.Reserved[name] or 0, KEEP_ITEMS[name] or 0)
		if left > 0 then
			spare[name] = left
		end
	end
	return spare
end

--- Until the mask is made, everything for the next gear is saved and not only for the goal.
--- The mask needs over 100k treats, so those are only kept once it's one of the next things to get.
const function update_reserved(goal: Plan.PlanOffer?, side: Plan.PlanOffer?, recipes: { [string]: Plan.PlanRecipe? })
	const data = Remotes.Cache()
	const list: { { Plan.PlanItem } } = {}
	const added: { [string]: boolean? } = {}

	const function add(offer: Plan.PlanOffer?)
		const cost = if offer then costs[offer.Name] else nil
		if offer and cost and not added[offer.Name] then
			added[offer.Name] = true
			table.insert(list, cost)
		end
	end

	add(goal)
	add(side)

	if not HasMask(data) then
		for _, offer in Autopilot.Offers do
			if offer.Total <= MAX_IDLE_RESERVE then
				add(offer)
			end
		end
	end

	Autopilot.Reserved = Plan.GetReserved(list, data.Eggs :: { [string]: number? }, recipes)
end

--- Quests decide what the wind shrine gets, spare treats are used when there's no quest
--- Returns a treat that a quest is missing
const function update_donation(bees: { Plan.PlanBee }, recipes: { [string]: Plan.PlanRecipe? }): string?
	local wanted: string?
	const planned = WindShrine.Planned
	planned.Active = true
	planned.Donation = nil
	if Health.IsDisabled("shrine") then
		return nil
	end

	const eggs = Remotes.Cache().Eggs :: { [string]: number? }
	Quests.Refresh()

	for _, quest in Quests.State.Priority do
		const item, amount, progress = quest.Item, quest.Amount, quest.Progress
		if quest.Type ~= "Donate" or not item or not amount or NEVER_DONATE[item] then
			continue
		end

		const done = if progress then math.clamp(progress[1] or 0, 0, 1) else 0
		const left = math.ceil(amount * (1 - done) - 1e-6)
		const missing = left - (eggs[item] or 0)
		if left <= 0 then
			continue
		elseif missing <= 0 then
			planned.Donation = { Item = item, Amount = left }
			return nil
		end

		const recipe = recipes[item]
		const order = Remotes.Cache().BlenderState
		if Plan.MaterialFields[item] then
			wanted = wanted or item
		elseif recipe and not recipe.Locked and not (order and order.Recipe == item) then
			Blender.Request(item, missing)
		end
	end

	const item, amount = Plan.GetDonation(bees, GetSpareItems())
	if item and amount > 0 then
		planned.Donation = { Item = item, Amount = amount }
	end
	return wanted
end

--- Field for a treat that a helper needs to become gifted
const function get_treat_field(bees: { Plan.PlanBee }, quest_treat: string?): (string?, string?)
	if os.time() % TREAT_CYCLE >= TREAT_TIME then
		return nil, nil
	end

	const treat = quest_treat or Plan.GetWantedTreat(bees)
	for _, field in if treat then Plan.MaterialFields[treat] or {} else {} do
		if FieldAvailable(field) then
			return field, treat
		end
	end
	return nil, nil
end

const function get_honey_field(): string?
	if StateConfig.autopilot_learn then
		return Plan.GetHoneyField(HONEY_FIELDS, last_honey_field, FieldAvailable, Rates.GetHoney)
	end

	for _, field in HONEY_FIELDS do
		if FieldAvailable(field) then
			return field
		end
	end
	return nil
end

const function set_label(id: string, text: string)
	const update = Config.GetUpdateEvent(id)
	if update then
		update(text)
	end
end

const function describe_needs(offer: Plan.PlanOffer): string
	const parts: { string } = {}
	for name, amount in offer.Needs.Raw do
		table.insert(parts, `{FormatNum(amount)} {name}`)
	end
	table.sort(parts)

	if #parts > 3 then
		const extra = #parts - 3
		return `{table.concat(parts, ", ", 1, 3)} +{extra} more`
	end
	return if #parts > 0 then table.concat(parts, ", ") else "nothing"
end

const function update_labels(bees: { Plan.PlanBee })
	const goal = Autopilot.Goal
	const counts: { [string]: number } = {}
	local gifted, mutated = 0, 0
	for _, bee in bees do
		counts[bee.Type] = (counts[bee.Type] or 0) + 1
		gifted += if bee.Gifted then 1 else 0
		mutated += if next(bee.Mutations) then 1 else 0
	end

	local filled, total = 0, 0
	for name, amount in Plan.Quotas do
		filled += math.min(counts[name] or 0, amount or 0)
		total += amount or 0
	end

	set_label(
		"autopilot_stage",
		`Stage: {Autopilot.Stage or "?"}, {if Autopilot.Focus == "Hive" then "hive first" else "gear first"}`
	)
	set_label(
		"autopilot_goal",
		if Autopilot.Rolling and not goal
			then `Saving for: royal jelly to roll {table.concat(
				Plan.GetMythicTargets(bees, Bees.GetPlannedRarities()),
				", "
			)}`
			elseif goal then `Saving for: {if goal.Name == EGG then "Basic Egg" else goal.Name} ({FormatNum(
				goal.Honey
			)})`
			else "Saving for: nothing left to buy"
	)
	set_label("autopilot_needs", `Missing: {if goal then describe_needs(goal) else "nothing"}`)
	set_label(
		"autopilot_hive",
		`Hive: {#bees} bees, level {math.floor(get_level(bees))}, {counts.Tadpole or 0} tadpoles, {filled}/{total} helpers`
	)

	const recent = Rates.GetRecent()
	const left_honey = if goal then goal.Total - Shop.GetHoney() else 0
	set_label(
		"autopilot_rate",
		if recent and recent > 0
			then `Honey: {FormatNum(recent)}/h{if left_honey > 0
				then `, enough in {FormatTime(left_honey / recent * 3600)}`
				else ""}`
			else "Honey: measuring"
	)

	const off = Health.GetDisabled()
	set_label(
		"autopilot_health",
		if #off > 0 then `Self-check: {table.concat(off, ", ")} turned off` else "Self-check: everything works"
	)

	const gift = Plan.GetGiftOrder(bees)[1]
	set_label(
		"autopilot_gifts",
		`Gifted: {gifted}, mutated: {mutated}, next gift: {if gift then `{gift.Type} Bee` else "none"}`
	)

	const donation = WindShrine.Planned.Donation
	set_label(
		"autopilot_shrine",
		`Wind Shrine: {if donation then `{FormatNum(donation.Amount)} {donation.Item}` else "nothing to donate"}`
	)

	const left = Blender.GetTimeLeft()
	const order = Remotes.Cache().BlenderState
	set_label(
		"autopilot_blender",
		if order and left then `Blender: {order.Count} {order.Recipe}, {FormatTime(left)}` else "Blender: empty"
	)
	set_label(
		"autopilot_field",
		`Field: {Autopilot.Field or "?"}{if Autopilot.FieldFor then ` for {Autopilot.FieldFor}` else ""}`
	)
end

--- A line every half hour, so the log shows what happened over a day
const function log_status(bees: { Plan.PlanBee })
	if os.clock() - last_logged < LOG_INTERVAL then
		return
	end
	last_logged = os.clock()

	const goal = Autopilot.Goal
	const parts = {
		`stage {Autopilot.Stage or "?"}`,
		`honey {FormatNum(Shop.GetHoney())}`,
		`{FormatNum(Rates.GetRecent() or 0)}/h`,
		`goal {if goal then `{goal.Name}, missing {describe_needs(goal)}` else "none"}`,
		`field {Autopilot.Field or "?"}{if Autopilot.FieldFor then ` for {Autopilot.FieldFor}` else ""}`,
		`{#bees} bees, level {string.format("%.1f", get_level(bees))}, {Plan.GetPhase()} hive`,
		`planter {Autopilot.PlanterItem or "nectar"}`,
	}

	const times = Rates.GetTimes()
	if times ~= "" then
		table.insert(parts, `time {times}`)
	end

	for _, field in HONEY_FIELDS do
		const honey = Rates.GetHoney(field)
		if honey then
			table.insert(parts, `{field} {FormatNum(honey)}/h`)
		end
	end
	const status = table.concat(parts, " | ")
	Report.Write("STATUS", status)

	--the log can't always be opened, so discord gets it a few times a day
	if os.clock() - last_summary >= SUMMARY_INTERVAL then
		last_summary = os.clock()
		Report.Alert((string.gsub(status, " | ", "\n")))
	end
end

--- Applies the settings of a stage. Only runs when the stage or level changes,
--- so a setting changed by hand stays that way until then.
const function apply_settings(stage: Plan.PlanStage, level: number, bees: number)
	const main = StateConfig.autopilot_main
	const learned = Fights.GetLearned()
	local key = `{stage}_{math.floor(level)}_{main}_{Report.IsDry()}`
	for id, needed in learned do
		key ..= `_{id}{needed}`
	end
	if applied == key then
		return
	end

	applied = key
	for id, value in GetSettings(stage, level, bees, main, StateConfig.autopilot_bosses, learned) do
		if Config.Defaults[id] ~= nil or id == "follow" then
			Config.Set(id, value)
		end
	end
end

--- Looks at the account and decides what to do next
const function Refresh(force: boolean?)
	if not force and os.clock() - last_refresh < REFRESH_INTERVAL then
		return
	end

	const data = Remotes.Cache()
	const bees = Bees.Get(data)
	const level = get_level(bees)
	Plan.SetPhase(#bees)
	Fights.SetLevel(level)
	const stage = Plan.GetStage(bees, StateConfig.autopilot_mode, StateConfig.autopilot_main ~= "")

	if State.Bees ~= #bees then
		--unlocks fields and gates
		Field.Load()
	end

	Autopilot.Stage = stage
	apply_settings(stage, level, #bees)

	const recipes = Blender.GetRecipes()
	const income = get_income(bees)
	const honey = income.Honey
	const slots = data.UnlockedCells or 25

	local ranked = find_gear(recipes, income)
	for _, offer in Amulets.GetOffers(data, honey) do
		if not is_skipped(offer.Name) then
			table.insert(ranked, offer)
		end
	end
	const bee = find_bee(recipes, income)
	if bee then
		table.insert(ranked, bee)
	end
	const levels_offer = find_levels(income)
	if levels_offer then
		table.insert(ranked, levels_offer)
	end

	const last_goal = Autopilot.Goal
	ranked = Plan.RankOffers(ranked, income, if last_goal then last_goal.Name else nil, can_get, FieldAvailable)
	Autopilot.Focus = if HasMask(data) then "Hive" else "Gear"
	if Autopilot.Focus == "Hive" then
		const cost = Plan.GetHiveCost(bees, get_slot_cost(data))
		--past 45 slots jelly comes first, as long as there are bees to roll
		const rolls = slots >= Plan.SLOTS_BEFORE_GEAR and cost > 0 and #Plan.GetSpareBees(bees, GetSpareMode()) > 0
		if rolls and bee and bee.Name == SLOT then
			table.remove(ranked, table.find(ranked, bee))
		end
		ranked = Plan.FocusHive(ranked, income.Income, cost, function(offer)
			return offer.Name == EGG or offer.Name == SLOT or offer.Name == LEVELS
		end)
	end
	local goal: Plan.PlanOffer?, side: Plan.PlanOffer?, funds = Plan.ChoosePurchase(ranked, honey)

	--gear is the only thing that needs materials
	const offers: { Plan.PlanOffer } = {}
	for _, offer in ranked do
		if costs[offer.Name] and offer.Name ~= EGG and offer.Name ~= SLOT and #offers < MAX_OFFERS then
			table.insert(offers, offer)
		end
	end

	local planned = 0
	for _, offer in offers do
		planned += offer.Total
	end
	if goal and goal ~= bee and not table.find(offers, goal) then
		planned += goal.Total
	end
	--the next slot is always saved for, otherwise treats and rerolls would spend it while something small is the goal
	if bee and (bee == goal or slots < Plan.SLOTS_BEFORE_GEAR) then
		planned += bee.Total
	end
	Autopilot.Spare = math.max(0, honey - planned)

	--expensive gear further down the list can wait for bees
	local soon = 0
	for _, offer in offers do
		soon += if offer.Total <= MAX_IDLE_RESERVE then offer.Total else 0
	end
	if goal and (not table.find(offers, goal) or goal.Total > MAX_IDLE_RESERVE) then
		soon += goal.Total
	end

	const rolling = if StateConfig.autopilot_jelly and not is_skipped(JELLY)
		then Plan.ShouldRollMythics(
			bees,
			slots,
			HasMask(data),
			goal,
			honey - soon,
			GetSpareMode(),
			can_roll_gifted(bees)
		)
		else nil
	if rolling == "Focus" then
		goal, side = nil, nil
	end

	Autopilot.Rolling = rolling ~= nil
	Autopilot.Goal, Autopilot.Side, Autopilot.Offers = goal, side, offers
	Autopilot.Funds = funds
	--the mask needs its diamond eggs when it's next
	Autopilot.EventBee = if goal and goal.Name == MASK
		then nil
		else Plan.GetFirstEvent(bees, function(name)
			const item = if is_skipped(`{name}Bee`) then nil else Shop.Find(`{name}Bee`)
			return item ~= nil and Shop.CanBuy(item, data) and Shop.GetTicketPrice(item, data) ~= nil
		end)
	update_reserved(goal, side, recipes)

	--jelly is bought for these, so it must not end up in a roll
	const buying: { { Plan.PlanItem } } = {}
	for _, offer in offers do
		const cost = if funds[offer.Name] then costs[offer.Name] else nil
		if cost then
			table.insert(buying, cost)
		end
	end
	Autopilot.Jelly = Plan.GetReserved(buying, data.Eggs :: { [string]: number? }, recipes).RoyalJelly or 0

	const quest_treat = update_donation(bees, recipes)

	const donation = WindShrine.Planned.Donation
	WindShrine.Planned.Dry = Report.IsDry()
	if donation then
		Report.Dry(`donate {donation.Item}`, "donate", donation.Amount, donation.Item, "to the Wind Shrine")
	end

	local field, reason
	if goal then
		field, reason = Plan.GetMaterialField(
			goal,
			honey,
			FieldAvailable,
			if StateConfig.autopilot_learn then Rates.GetItem else nil
		)
	end
	if not field then
		field, reason = get_treat_field(bees, quest_treat)
	end
	if not field then
		last_honey_field = get_honey_field()
		field = last_honey_field
	end
	Autopilot.Field, Autopilot.FieldFor = field, reason

	local missing: { [string]: number? } = {}
	if goal then
		missing = Plan.GetMissing(goal)
	end
	Autopilot.Mobs = Plan.GetWantedMobs(missing)
	Autopilot.PlanterItem = Plan.GetPlanterItem(
		missing,
		GetSpareItems(),
		StateConfig.autopilot_mutate and Plan.GetMutationTarget(bees) ~= nil
	)

	--cheap levels are bought like everything else, higher ones only get what the plan doesn't need
	local target = math.clamp(math.floor(level) + 1, 2, 25)
	local levels = stage ~= "Early" and not rolling and honey - planned >= get_level_cost(data, target)
	if levels_offer and (levels_offer == goal or levels_offer == side) then
		target, levels = math.min(table.unpack(income.Levels)) + 1, honey >= levels_offer.Honey
	end
	Config.Set("hive_lvl_up", not Report.IsDry())
	Config.Set("hive_buy_treats", levels and not Report.IsDry())
	Config.Set("hive_target_lvl", target)

	update_labels(bees)
	log_status(bees)
	last_refresh = os.clock()
end

--- Passes are kept until the hive can get a good amulet
const function CanDoAnts(passes: number): boolean
	if not StateConfig.autopilot then
		return true
	end

	Quests.Refresh()
	local has_quest = false
	for _, quest in Quests.State.Priority do
		has_quest = has_quest or quest.Type == "Ant"
	end
	return Plan.ShouldDoAnts(get_level(Bees.Get(Remotes.Cache())), passes, has_quest)
end

--- Bug runs are for materials, without gear that needs any the time is better spent on honey
const function NeedsBugRuns(): boolean
	return not StateConfig.autopilot or Autopilot.Focus == "Gear" or next(Autopilot.Mobs) ~= nil
end

--- Mobs that are too strong for the bees are left alone, even when a quest wants them
const function CanFightMob(id: string): boolean
	if not StateConfig.autopilot then
		return true
	end
	const bees = Bees.Get(Remotes.Cache())
	return Plan.CanFight(id, get_level(bees), #bees, Fights.GetLearned())
end

--- A quest for the planters task, so a planter grows what the plan is missing
const function GetPlanterQuest(): Types.QuestData?
	const item = Autopilot.PlanterItem
	if not StateConfig.autopilot or not item or not PlanterItems[item] then
		return nil
	end
	return { Title = "Autopilot", Description = `Grow {item}`, Type = "Planter Items", Item = item }
end

const function GetField(): string?
	if not StateConfig.autopilot then
		return nil
	end
	return Autopilot.Field
end

const function Reset()
	last_refresh = 0
	applied = nil
	table.clear(skipped)

	const planned = WindShrine.Planned
	planned.Active, planned.Donation = StateConfig.autopilot, nil
end

return {
	State = Autopilot,
	SLOT = SLOT,
	LEVELS = LEVELS,

	Refresh = Refresh,
	GetField = GetField,
	Skip = Skip,
	Fail = Fail,
	GetPlanterQuest = GetPlanterQuest,
	GetOffer = GetOffer,
	CanDoAnts = CanDoAnts,
	CanFightMob = CanFightMob,
	NeedsBugRuns = NeedsBugRuns,
	IsSkipped = is_skipped,
	HasMask = HasMask,
	GetSpareMode = GetSpareMode,
	GetSpareItems = GetSpareItems,
	Reset = Reset,
}
