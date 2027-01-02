const Types = require("@s/types")
const State = require("@s/state")
const Config = require("@s/core/config")
const StateConfig = Config.State

const Remotes = require("@s/remotes")
const Field = require("@s/movement/field")
const IsFieldOpen = require("@s/features/field_available")
const Quests = require("@s/features/quests")
const WindShrine = require("@s/features/wind_shrine")

const Plan = require("@s/features/autopilot/plan")
const Model = require("@s/features/autopilot/model")
const Targets = require("@s/features/autopilot/targets")
const Bees = require("@s/features/autopilot/bees")
const Shop = require("@s/features/autopilot/shop")
const Blender = require("@s/features/autopilot/blender")
const GetSettings = require("@s/features/autopilot/settings")
const Report = require("@s/features/autopilot/report")
const QuestHive = require("@s/features/autopilot/quest_hive")
const Health = require("@s/features/autopilot/health")
const Limits = require("@s/features/autopilot/limits")
const Rates = require("@s/features/autopilot/rates")
const Fights = require("@s/features/autopilot/fights")
const Amulets = require("@s/features/autopilot/amulets")
const Boosts = require("@s/features/autopilot/boosts")
const Wax = require("@s/features/autopilot/wax")
const PlanterItems = require("@s/utils/constants/planters/planter_items")

const Services = require("@s/services")
const Format = require("@s/utils/format")
const FormatNum = Format.FormatNum
const FormatTime = Format.FormatTime

const REFRESH_INTERVAL: { [string]: number } = { Fast = 15, Balanced = 30, Light = 60 }
const LOG_INTERVAL = 1800
--a bit less, it's only checked every half hour
const SUMMARY_INTERVAL = 3500
--seconds until a main that left isn't waited for anymore
const MAIN_GONE = 600
const SLOT = "Hive Slot"
const EGG = "Basic"
const BOOSTS = "Boosts"
const LEVELS = "Bee Levels"
--hatched by the hive task, so no basic egg has to be bought
const FREE_EGGS = { "Mythic", "GiftedDiamond", "GiftedGold", "GiftedSilver", "Gold", "Silver", "Basic", "BasicBee" }
const MAX_OFFERS = 5
const MAX_IDLE_RESERVE = 50e9
const TREAT_BOND = 10
const TREAT_PRICE = 10000
const JELLY = "RoyalJelly"
const MASK = "Diamond Mask"
--rolling jelly for one more mythic bee, ranked like everything else that can be bought
const MYTHIC = "Mythic Bee"
--enough for a round of rolling with honey that nothing else can use
const ROLL_IDLE_HONEY = 5e9
--every supreme star amulet has one of six passives
const PASSIVE_ROLLS = 6
--an account that only exists for a passive goes for it first, a doubled honey rate also finds it sooner though
const PASSIVE_GAIN = 0.5
--saving longer than this for one more slot isn't worth it, then a gifted bee outside the plan goes instead
const MAX_SLOT_HOURS = 24
const IDLE_SHARE = 0.5
const FUTURE_SLOTS = 30
--what the slowest material adds to its field once honey isn't what the target waits for, as a share of the income
const MATERIALS_WORTH = 1
--the same for the gear after the goal, while the goal only waits for the blender. Only in fields that make good honey.
const NEXT_WORTH, NEXT_HONEY = 0.5, 0.5
--how many gifted types the best star amulet needs
const SUPREME_TYPES = 40
--hours of blending that other gear may take away from it
const MAX_OTHER_CRAFTS = 30
const MANY_BEANS, SMALL_GAIN = 20, 0.1
--side activities don't grow with the hive as fast as farming does, from this income on they get less time
const BUSY_INCOME = 150e6
--a trip for treats should be worth it
const LEVEL_BATCH_HOURS = 0.5
const BUG_INTERVAL, MAX_BUG_INTERVAL = 1500, 6000
--one in a hundred diamond ones has a passive, and half of those are guiding stars
const DIAMOND_ROLLS = 200
--rolling gifted bees of new types over a spare one, the star amulet needs them
const DISCOVER = "Gifted Types"
--before that jelly finds new ones faster than tickets
const TREAT_TYPES = 20
const SUPREME_COST = 10e9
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
const HONEY_FIELDS: { [string]: { string } } = {
	Blue = { "Pine Tree Forest", "Bamboo Field", "Blue Flower Field", "Dandelion Field" },
	Red = { "Rose Field", "Pepper Patch", "Strawberry Field", "Mushroom Field" },
	White = { "Pineapple Patch", "Pumpkin Patch", "Spider Field", "Sunflower Field", "Dandelion Field" },
}
--a hive farms its own color once it has this many times more bees of it than blue ones
const COLOR_LEAD = 1.5

export type AutopilotState = {
	Stage: Types.PlanStage?,
	Goal: Types.PlanOffer?,
	Side: Types.PlanOffer?,
	--what most of the honey goes to
	Focus: "Gear" | "Hive",
	--gifted types to look for, and if that's what jelly is for right now
	Discover: { string },
	Discovering: boolean,
	--honey the target still takes, as far as it can be planned
	Left: number,
	Ready: boolean,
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
	--items that any planned gear needs, and if all of it has its materials
	Needed: { [string]: number },
	Supplied: boolean,
	--honey that may go into treats right now
	LevelBudget: number,
	--only this type gets treats right now, the others already have enough
	LevelOnly: string?,
	--everything worth buying, best first
	Queue: { Types.PlanOffer },
	--ids of mobs that drop something the goal needs
	Mobs: { [string]: boolean? },
	--item one planter should grow for
	PlanterItem: string?,
	--a red or white target could start now, but isn't allowed to replace blue mythic bees
	CanSwitch: boolean,
	--settings in the other tabs that it controls
	Managed: { [string]: boolean? },
	--the sticker printer runs, and the hive still wants its Vicious Bee
	Printer: boolean,
	Claimer: boolean,
}

const Autopilot: AutopilotState = {
	Focus = "Gear",
	Needed = {},
	Supplied = false,
	Discover = {},
	Discovering = false,
	Left = 0,
	Ready = false,
	Funds = {},
	Jelly = 0,
	LevelBudget = 0,
	Queue = {},
	Spare = 0,
	Offers = {},
	Rolling = false,
	Reserved = {},
	Mobs = {},
	CanSwitch = false,
	Managed = {},
	Printer = false,
	Claimer = false,
}
--purchases that failed, so they don't block the rest
const skipped: { [string]: number? } = {}

local last_refresh = 0
local applied: string?
local last_honey_field: string?
local last_logged = 0
local last_summary = 0
local main_seen: number?
local main_name = ""
const warned_bosses: { [string]: boolean? } = {}

const function get_level(bees: { Plan.PlanBee }): number
	local total = 0
	for _, bee in bees do
		total += bee.Level
	end
	return if #bees > 0 then total / #bees else 0
end

--- Average of the `count` strongest bees
const function get_top_level(bees: { Plan.PlanBee }, count: number): number
	const levels: { number } = {}
	for _, bee in bees do
		table.insert(levels, bee.Level)
	end
	table.sort(levels, function(a: number, b: number)
		return a > b
	end)

	count = math.min(count, #levels)
	local total = 0
	for i = 1, count do
		total += levels[i]
	end
	return if count > 0 then total / count else 0
end

--- The target that is worked on right now, red and white ones start out as a blue hive
const function GetTarget(): Targets.Target
	return Targets.GetActive(StateConfig.autopilot_target)
end

--- True when a red or white target has everything to leave the blue part behind
const function CanSwitch(data: Types.ClientStatCache, bees: { Plan.PlanBee }): boolean
	const via = Targets.Get(StateConfig.autopilot_target).Via
	if not via then
		return false
	end

	local count = 0
	for _, bee in bees do
		count += if via.Bees[bee.Type] then 1 else 0
	end
	if count >= via.Count then
		return true
	end

	const names = table.clone(via.Also or {})
	table.insert(names, via.Gear)
	for _, name in names do
		const item = Shop.Find(name)
		if not item or not Shop.Owns(item, data) then
			return false
		end
	end
	--only as many bees as the blue hive has. The new hive has more slots, and the level 1 bee in the first new one would
	--turn everything back to blue until it's leveled.
	return get_top_level(bees, Targets.Get(via.Name).Slots) >= via.Level
end

--- Fields where the guiding star should land, nil for every other target. It only lands in one of the five fields this
--- account collected the least pollen in, so it stays out of these.
const function GetStarFields(): { [string]: boolean? }?
	const fields = StateConfig.autopilot_star_field
	return if GetTarget().Passives[1] == "Guiding Star" and next(fields) ~= nil then fields else nil
end

const function get_star_list(): { string }
	const list: { string } = {}
	for field, on in GetStarFields() or {} do
		if on then
			table.insert(list, field)
		end
	end
	table.sort(list)
	return list
end

const function FieldAvailable(field: string): boolean
	const star_fields = GetStarFields()
	return not (star_fields and star_fields[field]) and IsFieldOpen(field)
end

--- How many fields have less pollen than each one for the star. Below 5 it can land there.
const function GetStarRanks(): { { Field: string, Less: number } }
	const ranks: { { Field: string, Less: number } } = {}
	const totals = (Remotes.Cache().Totals :: any).Pollen
	const zones: { [string]: number? }? = if type(totals) == "table" then totals.Zones else nil
	if type(zones) ~= "table" then
		return ranks
	end

	for _, star_field in get_star_list() do
		const own = zones[star_field] or 0
		local less = 0
		for field in Field.FieldNames do
			less += if field ~= star_field and (zones[field] or 0) < own then 1 else 0
		end
		table.insert(ranks, { Field = star_field, Less = less })
	end
	return ranks
end

local planned_target: Targets.Target?
--fields and boosters follow this
local main_color = "Blue"

const function update_target()
	const data = Remotes.Cache()
	const bees = Bees.Get(data)
	const ready = CanSwitch(data, bees)
	const switched = ready and StateConfig.autopilot_convert
	const target = Targets.SetActive(StateConfig.autopilot_target, switched)
	Autopilot.CanSwitch = ready and not switched
	Plan.SetReplaceMythics(switched)
	if target ~= planned_target then
		if switched and planned_target and planned_target.Name == target.Name then
			Rates.ForgetFields()
		end
		planned_target = target
		Plan.SetTarget(target, Model.Gear)
	end
end

--- What the star amulet adds, as far as it's known
const function get_bonus(data: Types.ClientStatCache): Model.ModelBonus
	return Model.GetStarBonus(Amulets.GetStarTier(data), Amulets.GetPassive(data))
end

--- Honey for the treats that bring every bee to `target`
--- Treats for the next bees on the way to a level, the closest ones first, as far as the honey goes. Returns what they
--- cost and how many of all bees below that level they are.
const function get_level_batch(
	data: Types.ClientStatCache,
	target: number,
	honey: number,
	only: string?
): (number, number)
	const goal = Remotes.LevelBonds[target]
	const missing: { number } = {}
	for _, slots in data.Honeycomb do
		for _, bee in slots do
			if bee.Type and bee.Lvl < target and (not only or bee.Type == only) then
				table.insert(missing, math.max(0, goal - (bee.Bond or 0)))
			end
		end
	end
	if #missing == 0 then
		return 0, 0
	end
	table.sort(missing)

	local cost, count = missing[1] / TREAT_BOND * TREAT_PRICE, 1
	for i = 2, #missing do
		const price = missing[i] / TREAT_BOND * TREAT_PRICE
		if cost + price > honey then
			break
		end
		cost += price
		count = i
	end
	return cost, count / #missing
end

const function get_level_cost(data: Types.ClientStatCache, target: number, only: string?): number
	const goal = Remotes.LevelBonds[target]
	local bond = 0

	for _, slots in data.Honeycomb do
		for _, bee in slots do
			if bee.Type and bee.Lvl < target and (not only or bee.Type == only) then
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
	const needs = Plan.GetNeeds(items, Limits.GetEggs(data), recipes)
	return {
		Name = name,
		Honey = honey,
		Needs = needs,
		Items = items,
		Total = honey + (needs.Raw.RoyalJelly or 0) * get_jelly_price(),
	}
end

const function is_skipped(name: string): boolean
	--an item that has to stay counts as not owned, so without this it would be bought again and again
	return Health.IsDisabled(name) or not Limits.CanUse(name) or os.clock() < (skipped[name] or 0)
end

const function Skip(name: string, seconds: number)
	skipped[name] = os.clock() + seconds
	last_refresh = 0
end

--- Skips something that failed, longer every time it happens again
const function Fail(name: string)
	Skip(name, Health.Fail(name))
end

type HiveState = Plan.PlanIncome & {
	Bees: { Plan.PlanBee },
	Bonus: Model.ModelBonus,
	--what the model makes of the hive right now
	Rate: number,
}

--the first bee in a new zone also unlocks fields, shops and quests
const ZONES = { 5, 10, 15, 20, 25, 30, 35 }
const ZONE_GAIN = 0.25

--the same until a bee or gear changes, and working it out for 40 items every 15 seconds would cost a phone something
const gear_gains: { [string]: number? } = {}
local gains_rate = 0

const function get_gear_gain(name: string, state: HiveState): number
	if gains_rate ~= state.Rate then
		gains_rate = state.Rate
		table.clear(gear_gains)
	end

	const known = gear_gains[name]
	if known then
		return known
	end
	const gain = Model.GetGearGain(name, state.Bees, state.Owned, state.Bonus, state.Rate)
	gear_gains[name] = gain
	return gain
end

--- Every gear that can be worked towards right now
const function find_gear(recipes: { [string]: Plan.PlanRecipe? }, state: HiveState): { Plan.PlanOffer }
	const data = Remotes.Cache()
	const skip: { [string]: boolean? } = {}
	const offers: { Plan.PlanOffer } = {}

	if Limits.IsPartOff("Gear") then
		return offers
	end

	for _, gear in Plan.Gear do
		const item = Shop.Find(gear.Name)
		if not item or is_skipped(gear.Name) or not Shop.CanBuy(item, data) or not Shop.CanReach(item, data) then
			skip[gear.Name] = true
		end
	end

	if Plan.IsPetalSaved(state.Owned, data.Eggs.SpiritPetal or 0) then
		skip["Petal Wand"] = true
	end

	for _, gear in Plan.GetGearCandidates(state.Owned, skip) do
		const offer = get_offer(gear.Name, recipes)
		if offer then
			offer.Gain = Rates.Correct(Model.GetGearKind(gear.Name), get_gear_gain(gear.Name, state))
			table.insert(offers, offer)
		end
	end

	return offers
end

--- The last types for the best star amulets are event and mythic bees, jelly can't gift those
const function NeedsTypes(data: Types.ClientStatCache): boolean
	const types = Remotes.StatTools.GetDiscoveredGiftedTypesCount(data) or 0
	return types >= TREAT_TYPES and types < SUPREME_TYPES
end

--- The target is useless without its star amulet passive and doesn't have it yet
const function NeedsPassive(data: Types.ClientStatCache): boolean
	const target = GetTarget()
	return target.NeedsPassive == true and target.Supports and Amulets.GetPassive(data) ~= target.Passives[1]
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

--- All gear the target needs in the end that still misses materials, even when it can't be bought yet. Crafting for it
--- takes longer than the honey, so it starts early and runs next to everything else.
const function GetFutures(): { Plan.PlanOffer }
	const data = Remotes.Cache()
	const futures: { Plan.PlanOffer } = {}
	if (data.UnlockedCells or 25) < FUTURE_SLOTS then
		return futures
	end

	for _, name in GetTarget().Must do
		const item = if is_skipped(name) then nil else Shop.Find(name)
		const offer = if item and not Shop.Owns(item, data) then get_offer(name, Blender.GetRecipes()) else nil
		if offer and not Plan.HasMaterials(offer) then
			table.insert(futures, offer)
		end
	end
	return futures
end

const function get_egg_price(): number
	const item = Shop.Find(EGG)
	const price = if item then Shop.GetCost(item, Remotes.Cache(), 1) else nil
	return price or 0
end

const function has_free_egg(data: Types.ClientStatCache): boolean
	for _, egg in FREE_EGGS do
		if (Limits.GetEggs(data)[egg] or 0) > 0 then
			return true
		end
	end
	return false
end

--- An egg for an empty slot, or the next slot when there is none. An empty slot doesn't make any honey.
const function find_bee(recipes: { [string]: Plan.PlanRecipe? }, state: HiveState): Plan.PlanOffer?
	const data = Remotes.Cache()
	const slots = data.UnlockedCells or 25
	const count = #state.Levels

	local offer: Plan.PlanOffer?
	if count < slots then
		--no bees and no purchases also means that the stats haven't loaded yet
		if not is_skipped(EGG) and not has_free_egg(data) and count > 0 then
			offer = get_offer(EGG, recipes)
		end
	elseif slots < Plan.SLOTS_MAX and not is_skipped(SLOT) and not is_skipped(EGG) then
		--without an egg the new slot would only stay empty
		const item = Shop.Find(SLOT)
		offer = if item and Shop.CanBuy(item, data) then get_offer(SLOT, recipes) else nil
		if offer and not has_free_egg(data) then
			offer.Total += get_egg_price()
		end
	end

	if offer then
		offer.Gain = Model.GetBeeGain("Bubble", state.Bees, state.Owned, state.Bonus, state.Rate)
			+ (if table.find(ZONES, count + 1) then ZONE_GAIN else 0)
	end
	return offer
end

--- Every slot that the target still needs
const function get_slot_cost(data: Types.ClientStatCache): number
	const missing = Plan.SLOTS_BEFORE_GEAR - (data.UnlockedCells or 25)
	const item = if missing > 0 then Shop.Find(SLOT) else nil
	return if item then Shop.GetCost(item, data, missing) or 0 else 0
end

--- Treats for the next level that every bee should have. A few bees at a time, so the first ones already earn more
--- while the rest is saved for.
const function find_levels(state: HiveState): (Plan.PlanOffer?, number)
	local lowest = math.huge
	const by_type: { [string]: number } = {}
	for _, bee in state.Bees do
		lowest = math.min(lowest, bee.Level)
		by_type[bee.Type] = math.min(by_type[bee.Type] or math.huge, bee.Level)
	end

	--some bees need more than the rest, all others can wait until they have it
	local only: string?
	if lowest >= Plan.SUPPORT_LEVEL then
		only = Plan.GetTopLevel(by_type)
		lowest = if only then by_type[only] else lowest
	end
	Autopilot.LevelOnly = only

	const target = lowest + 1
	if target > 25 or Report.IsDry() or is_skipped(LEVELS) then
		return nil, target
	end

	const cost, share =
		get_level_batch(Remotes.Cache(), target, math.max(state.Honey, state.Income * LEVEL_BATCH_HOURS), only)
	return {
		Name = LEVELS,
		Honey = cost,
		Total = cost,
		Needs = { Crafts = {}, Raw = {} },
		Gain = Model.GetLevelGain(target, state.Bees, state.Owned, state.Bonus, state.Rate, only) * share,
	},
		target
end

const function get_state(bees: { Plan.PlanBee }): HiveState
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

	const bonus = get_bonus(data)
	const rate = Model.GetRate(bees, owned, bonus)
	Rates.SetStrength(rate)
	return {
		Honey = Shop.GetHoney(),
		Income = Rates.GetIncome() or Model.GuessIncome(rate),
		Levels = levels,
		Owned = owned,
		Bees = bees,
		Bonus = bonus,
		Rate = rate,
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

--- Mythic bees are missing and every slot has a bee that should stay
const function is_full(data: Types.ClientStatCache, bees: { Plan.PlanBee }): boolean
	return Plan.GetPhase() == "Final"
		and #bees >= (data.UnlockedCells or 25)
		and Plan.GetMissingMythics(bees, Bees.GetPlannedRarities()) > 0
		and #Plan.GetSpareBees(bees, "Mythic") == 0
end

--- Another slot is better than giving up a gifted bee, unless it takes more than a day
const function can_add_slot(data: Types.ClientStatCache): boolean
	const item = if (data.UnlockedCells or 25) < Plan.SLOTS_MAX then Shop.Find(SLOT) else nil
	const price = if item then Shop.GetCost(item, data) else nil
	return price ~= nil and price < math.max(Rates.GetIncome() or 0, 1) * MAX_SLOT_HOURS + Shop.GetHoney()
end

--- Which bees may be replaced by a mythic, the ones that the player keeps never are. Gifted and event bees only go when
--- there is nothing else left and the target can't be finished without their slot.
const function GetSpareMode(): Plan.PlanSpareMode
	if StateConfig.autopilot_rule == "Replace Freely" then
		return "Everything"
	end

	const data = Remotes.Cache()
	const bees = Bees.Get(data)
	return if is_full(data, bees) and not can_add_slot(data) then "Everything" else "Mythic"
end

--- One more mythic bee over the worst spare one, at the price of the jelly it takes on average
const function find_mythic(state: HiveState, slots: number): Plan.PlanOffer?
	const bees = state.Bees
	const rarities = Bees.GetPlannedRarities()
	const useful, all = Plan.GetMissingMythics(bees, rarities)
	if
		not StateConfig.autopilot_jelly
		or is_skipped(JELLY)
		or is_skipped("roll_mythic")
		or all <= 0
		or #bees < math.min(slots, Plan.SLOTS_BEFORE_GEAR)
	then
		return nil
	end

	const spare = Plan.GetSpareBees(bees, GetSpareMode())[1]
	const filler = Plan.GetFiller()
	if not spare or not filler then
		return nil
	end

	const with: { Model.ModelBee } = {}
	for _, bee in bees do
		table.insert(with, if bee == spare then { Type = filler, Level = bee.Level, Gifted = false } else bee)
	end

	const jelly = Plan.GetMythicJelly(#Plan.GetMythicTargets(bees, rarities))
	const cost = jelly * get_jelly_price()
	return {
		Name = MYTHIC,
		Honey = cost,
		Total = cost,
		Needs = { Crafts = {}, Raw = {} },
		Gain = math.max(0, Model.GetRate(with, state.Owned, state.Bonus) / state.Rate - 1)
			--the account isn't useful without them
			+ (if useful > 0 then 0.02 else 0),
	}
end

--- Star amulets that can be made, a better passive, and the gifted types that unlock the next one.
--- Returns the offer for those types.
const function find_amulets(state: HiveState, offers: { Plan.PlanOffer }): Plan.PlanOffer?
	const data = Remotes.Cache()
	const target = GetTarget()
	const tier, passive = Amulets.GetStarTier(data), Amulets.GetPassive(data)

	const function get_gain(to: number, new: string?): number
		return Model.GetRate(state.Bees, state.Owned, Model.GetStarBonus(to, new)) / state.Rate - 1
	end

	for _, offer in Amulets.GetOffers(data, state.Honey) do
		if not is_skipped(offer.Name) then
			offer.Gain =
				math.max(get_gain(Amulets.GetTier(offer.Name), nil), if NeedsPassive(data) then PASSIVE_GAIN else 0)
			table.insert(offers, offer)
		end
	end

	--only the supreme one always has a passive, for the others it's one in a hundred
	const wanted = target.Passives[1]
	const reroll = if tier >= 4 and passive ~= wanted then Amulets.GetReroll(data, state.Honey) else nil
	if reroll and not is_skipped(reroll.Name) then
		const rolls = if tier == 5 then PASSIVE_ROLLS else DIAMOND_ROLLS
		if tier == 5 or target.NeedsPassive and wanted == "Guiding Star" then
			reroll.Total = reroll.Honey * rolls
			reroll.Gain = math.max(get_gain(tier, wanted), if NeedsPassive(data) then PASSIVE_GAIN else 0.01)
			table.insert(offers, reroll)
		end
	end

	const next_tier, cost, types = Amulets.GetNextTier(data)
	const count = Remotes.StatTools.GetDiscoveredGiftedTypesCount(data) or 0
	Autopilot.Discover = {}
	if
		not next_tier
		or count >= types
		or not StateConfig.autopilot_jelly
		or is_skipped(DISCOVER)
		or not Plan.GetDiscoverySlot(state.Bees)
	then
		Plan.SetTreatTypes({})
		return nil
	end

	const known = Remotes.StatTools.GetDiscoveredGiftedTypesMap(data) or {}
	const treats: { [string]: boolean? } = {}
	for _, bee in state.Bees do
		if not known[bee.Type] and (bee.Rarity == "Mythic" or bee.Rarity == "Event") and count >= TREAT_TYPES then
			treats[bee.Type] = true
		end
	end
	Plan.SetTreatTypes(treats)
	const found, jelly = Plan.GetDiscovery(known, count, types, Remotes.GetBeeRarities())
	--without jelly to roll it would be a goal that never moves
	if #found == 0 or not Limits.CanUse(JELLY) then
		return nil
	end

	const offer: Plan.PlanOffer = {
		Name = DISCOVER,
		Honey = jelly * get_jelly_price(),
		Total = jelly * get_jelly_price() + cost,
		Needs = { Crafts = {}, Raw = {} },
		--the types also count for every tier after this one
		Gain = math.max(get_gain(next_tier, nil) * 2, if NeedsPassive(data) then PASSIVE_GAIN else 0),
	}
	Autopilot.Discover = found
	table.insert(offers, offer)
	return offer
end

--- Honey until the target is useful, or until everything is done once it is
const function get_left(target: Targets.Target, state: HiveState, offers: { Plan.PlanOffer }): (number, boolean)
	const data = Remotes.Cache()
	const bees = state.Bees
	const useful, all = Plan.GetMissingMythics(bees, Bees.GetPlannedRarities())
	--while several kinds are missing a roll is a lot cheaper, so this is a bit too high early on
	const mythic = Plan.GetMythicJelly(2) * get_jelly_price()

	local left = useful * mythic + get_slot_cost(data) + get_level_cost(data, target.Level)
	for _, offer in offers do
		if table.find(target.Must, offer.Name) then
			left += offer.Total
		end
	end
	if target.NeedsPassive and Amulets.GetPassive(data) ~= target.Passives[1] then
		left += PASSIVE_ROLLS * SUPREME_COST
	end

	if left <= 0 then
		return all * mythic, true
	end
	return left, false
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
	for name, amount in Limits.GetEggs(Remotes.Cache()) do
		const left = (amount or 0) - math.max(Autopilot.Reserved[name] or 0, KEEP_ITEMS[name] or 0)
		if left > 0 then
			spare[name] = left
		end
	end
	return spare
end

--how much a field makes for a blue hive until it was measured
const COLOR_SHARE: { [string]: { [string]: number } } = {
	Blue = { Blue = 1, White = 0.6, Red = 0.5 },
	Red = { Red = 1, White = 0.6, Blue = 0.5 },
	White = { White = 1, Blue = 0.7, Red = 0.7 },
}
--one stack of a field boost adds 100% to a bonus that is already about 200%
const BOOST_GAIN, WIND_GAIN = 0.45, 0.3
--a boost has to last long enough to walk there and use it
const MIN_BOOST_TIME = 90
--quests that only come once lead to the next one, and the last ones of a chain have the best rewards. Hours of the best
--field that one of them may cost, and how many at least for the quests that a target needs hundreds of.
const CHAIN_HOURS, NEEDED_HOURS = 0.34, 0.5
--goo only comes from the few tokens that make it
const GOO_SHARE = 0.03
--one is thrown every three seconds, so this lasts for a while
const GOO_GUMDROPS = 300
const MAX_STUCK = 6
--a new field has to be this much better than the one the bees are already in
const STAY = 1.1

--- The color a hive earns the most with
const function get_main_color(bees: { Plan.PlanBee }): string
	const color = GetTarget().Color
	if color then
		return color
	end

	const counts = Model.CountColors(bees)
	return if counts.Red >= 5
			and counts.Red > counts.Blue * COLOR_LEAD
			and counts.Red > counts.White
		then "Red"
		else "Blue"
end

const function get_color(field: string): string
	return if table.find(Field.ListBlue(), field)
		then "Blue"
		elseif table.find(Field.ListRed(), field) then "Red"
		else "White"
end

--- Boosts and winds that are on a field right now
const function get_boost(field: string): number
	local boost = 1
	for _, suffix in { "Boost", "Winds" } do
		const tile = Remotes.GetBuffTile(`{field} {suffix}`)
		const left = if tile then tile.TimerDur - (workspace:GetServerTimeNow() - tile.TimerStart) else 0
		if tile and left > MIN_BOOST_TIME then
			boost += if suffix == "Boost" then BOOST_GAIN * tile.Combo else WIND_GAIN
		end
	end
	return boost
end

--- Glitter and extracts for boosting, made when nothing else needs the blender
const function GetBoostCrafts(): Plan.PlanOffer?
	const wanted = Plan.GetBoostCrafts(Rates.GetIncome() or 0, main_color)
	if not wanted or not Autopilot.Supplied then
		return nil
	end

	const needs = Plan.GetNeeds(wanted, Limits.GetEggs(Remotes.Cache()), Blender.GetRecipes())
	return { Name = BOOSTS, Honey = 0, Needs = needs, Items = wanted, Total = 0 }
end

--- Uses a boost when the field that was picked is being farmed
const function UseBoost(): boolean
	if not StateConfig.autopilot_boost or Autopilot.Stage == "Support" or is_skipped(BOOSTS) then
		return false
	end

	--gear is worth a lot more than a few boosted minutes, so nothing that any of it needs is used up
	const spare = GetSpareItems()
	for name, amount in Autopilot.Needed do
		spare[name] = math.max(0, (spare[name] or 0) - amount)
	end
	const field = Autopilot.Field
	const is_boosted = field ~= nil and get_boost(field) >= 1 + BOOST_GAIN
	return Boosts.Use(field, is_boosted, spare, Rates.GetIncome() or 0, main_color)
end

--- Until the mask is made, everything for the next gear is saved and not only for the goal.
--- The mask needs over 100k treats, so those are only kept once it's one of the next things to get.
const function update_reserved(
	goal: Plan.PlanOffer?,
	side: Plan.PlanOffer?,
	futures: { Plan.PlanOffer },
	recipes: { [string]: Plan.PlanRecipe? }
)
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
	--boosts and gifting must not use up what the target needs later
	for _, future in futures do
		add(future)
	end

	if not HasMask(data) then
		for _, offer in Autopilot.Offers do
			if offer.Total <= MAX_IDLE_RESERVE then
				add(offer)
			end
		end
	end

	Autopilot.Reserved = Plan.GetReserved(list, Limits.GetEggs(data), recipes)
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

	const eggs = Limits.GetEggs(Remotes.Cache())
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

type QuestReward = { Category: string?, Type: string?, Amount: unknown, Chance: unknown }

const function get_quest_value(quest: Types.QuestData, income: number, base: number): number
	const name = quest.Name
	const info = if name then Remotes.QuestData[name] else nil
	const counts = Remotes.Cache().Totals.QuestPoolCounts or {}
	const pool = if quest.Repeatable and quest.NPC then counts[quest.NPC] else nil
	local value = 0

	if quest.NPC == "Bucko Bee" or quest.NPC == "Riley Bee" then
		value = Plan.GetPoolHoney(pool or 0) + Plan.GetRewardValue("BlueExtract", 1, income)
	elseif info and type(info.Rewards) == "table" then
		for _, reward in (info.Rewards :: any) :: { QuestReward } do
			const amount = if type(reward.Amount) == "number" then reward.Amount else 1
			const chance = if type(reward.Chance) == "number" then math.min(reward.Chance, 1) else 1
			const item = if reward.Category == "Honey" then "Honey" else reward.Type
			if item then
				value += Plan.GetRewardValue(item, amount, income) * chance
			end
		end
	else
		value = income * 0.25
	end

	if not quest.Repeatable then
		value += math.max(base, income) * CHAIN_HOURS
	end

	const target = GetTarget()
	if quest.NPC and quest.NPC == target.QuestPool then
		--has to be done by the time everything else for the gear is there
		const left = math.max(0, (target.Quests or 0) - (pool or 0))
		const hours = math.max(Autopilot.Left / math.max(income, 1), 1)
		value += income * (if left > 0 then math.clamp(left * 1.5 / hours, NEEDED_HOURS, 3) else 0)
	end
	return value
end

--quests that would take too long right now, and what to tell the player about them
const long_quests: { [string]: string? } = {}
--a quest that was started isn't dropped because of a slow hour
const KEEP_QUEST = 1.3
local long_seen: { [string]: boolean? } = {}

--- The longest a collect quest may take, nil without a limit
const function get_quest_limit(): number?
	return tonumber(string.match(tostring(StateConfig.autopilot_quest_hours or ""), "^%d+"))
end

--progress of every collect quest at the last look, so its real speed can be measured
type QuestMark = { Pollen: number, Time: number, Field: string }
const quest_marks: { [string]: QuestMark? } = {}
--longer than any pause between two looks, something else happened in between
const MAX_MARK_SECONDS = 180

const function measure_quest(quest: Types.QuestData, done: number)
	const field, key = quest.Field, `{quest.Name or quest.Title}/{quest.Description}`
	if quest.Type ~= "Farm" or not field or quest.Color or quest.Tool then
		return
	end

	const task1 = State.Task1
	const is_farming = State.Active
		and task1 ~= nil
		and (task1.Name == "quests" or task1.Name == "set_field")
		and State.FarmingFieldName == field
	const pollen, now = (quest.Amount or 0) * done, os.clock()
	const mark = quest_marks[key]

	if is_farming and mark and mark.Field == field and now - mark.Time < MAX_MARK_SECONDS then
		if now - mark.Time < 10 then
			return
		end
		Rates.AddPollen(field, (now - mark.Time) / 3600, math.max(0, pollen - mark.Pollen))
	end
	quest_marks[key] = if is_farming then { Pollen = pollen, Time = now, Field = field } else nil
end

const function get_quests(income: number, base: number): ({ Plan.PlanQuest }, { [string]: number? })
	const list: { Plan.PlanQuest } = {}
	const hours: { [string]: number? } = {}
	table.clear(long_quests)
	if not StateConfig.quest_enabled then
		return list, hours
	end

	Quests.Refresh()
	--nothing is handed in until someone does these, so a trip for the rest of the quest would be for nothing
	const blocked: { [string]: boolean? } = {}
	for _, quest in Quests.State.Stuck do
		blocked[quest.Name or quest.Title] = true
	end
	for _, quest in Quests.State.Priority do
		if quest.Type == "Share" and (if quest.Progress then quest.Progress[1] or 0 else 0) <= 0 then
			--nobody picked up a single bean yet
			blocked[quest.Name or quest.Title] = true
		end
	end

	const titles: { [string]: string } = {}
	for _, quest in Quests.State.List do
		const amount, progress = quest.Amount, quest.Progress
		const id = quest.Name or quest.Title
		const done = if progress then math.clamp(progress[1] or 0, 0, 1) else 0
		local left = 0.25
		const item = if quest.Type == "Item" then quest.Item else nil
		if quest.Type == "Farm" or quest.Type == "Goo" then
			measure_quest(quest, done)
			const field = quest.Field
			const color = if field then get_color(field) else quest.Color or main_color
			const honey = if field then Rates.GetHoney(field) else nil
			const pollen = Rates.GetPollen(field, honey or base * (COLOR_SHARE[main_color][color] or 1))
			left = (amount or 0) * (1 - done) / math.max(pollen, 1)
			left /= if quest.Type == "Goo" then GOO_SHARE else 1
		elseif item then
			left = (amount or 0) * (1 - done) / Plan.GetDefaultDrops(item)
		end

		table.insert(list, {
			Id = id,
			Value = if blocked[id] then 0 else get_quest_value(quest, income, base),
			Field = quest.Field,
			Fields = if item then Plan.MaterialFields[item] else nil,
			Color = quest.Color,
			Hours = left,
		})
		hours[id] = (hours[id] or 0) + left
		titles[id] = quest.Title
	end

	const limit = get_quest_limit()
	const seen: { [string]: boolean? } = {}
	if not limit then
		return list, hours
	end

	for id, total in hours do
		const was_short = long_seen[id] == false
		const too_long = (total or 0) > limit * (if was_short then KEEP_QUEST else 1)
		seen[id] = too_long
		if too_long then
			long_quests[id] =
				`{titles[id]}: about {math.round(total or 0)} hours of farming at your speed, skipped until it's under {limit}`
			if not long_seen[id] then
				Report.Why(
					`quest {id}`,
					`Skipping {titles[id]} for now, it would take about {math.round(total or 0)} hours`
				)
			end
		end
	end
	long_seen = seen

	--it still gets done on the side whenever something else is farmed there
	const short: { Plan.PlanQuest } = {}
	for _, quest in list do
		if not long_quests[quest.Id] then
			table.insert(short, quest)
		end
	end
	return short, hours
end

--a quest may cost this many hours of honey
const QUEST_COST_HOURS = 2

--- False when a quest needs more royal jelly than it's worth at this income
const function CanSpendJelly(amount: number): boolean
	const income = Rates.GetIncome()
	return income == nil or amount * get_jelly_price() <= income * QUEST_COST_HOURS
end

--- Goo needs a source, gumdrops that nothing else waits for are the cheapest one
const function HasGooGumdrops(): boolean
	return not Report.IsDry() and (GetSpareItems().Gumdrops or 0) >= GOO_GUMDROPS
end

--- If farming here helps a quest
const function IsQuestField(quest: Types.QuestData, field: string): boolean
	if long_quests[quest.Name or quest.Title] then
		return false
	elseif quest.Field then
		return quest.Field == field
	elseif quest.Type == "Item" then
		const fields = Plan.MaterialFields[quest.Item or ""]
		return fields ~= nil and table.find(fields, field) ~= nil
	elseif quest.Tool and not quest.Color then
		return true
	end
	return quest.Color ~= nil and (quest.Color == "Any" or quest.Color == get_color(field))
end

--- The field that makes the most with its boosts and with every quest it helps
--field of the material that the target will wait for the longest
local wanted_field: string?, wanted_item: string?
local wanted_worth = 0

--- What the best field for honey makes
const function get_honey_base(income: number): number
	local base = 0
	for _, field in HONEY_FIELDS[main_color] do
		base = math.max(base, Rates.GetHoney(field) or 0)
	end
	return if base > 0 then base else income
end

const function has_quests_left(data: Types.ClientStatCache, target: Targets.Target): boolean
	const pool = target.QuestPool
	const counts = data.Totals.QuestPoolCounts or {}
	return pool ~= nil and ((counts :: any)[pool] or 0) < (target.Quests or 0)
end

const function get_best_field(income: number): (string?, string?)
	const base = get_honey_base(income)
	const quests, hours = get_quests(income, base)

	local best: string?, reason: string?
	local most = 0
	for field in Field.FieldNames do
		if not FieldAvailable(field) then
			continue
		end

		const color = get_color(field)
		const honey = Rates.GetHoney(field) or base * (COLOR_SHARE[main_color][color] or 0.5)
		const boost = get_boost(field)
		const extra = if field == wanted_field then base * wanted_worth / boost else 0
		const trip = if field == Autopilot.Field then 0 else Plan.TRIP_HOURS
		const with_quests = Plan.GetFieldValue(field, color, honey + extra, quests, hours, trip, boost)
		const value = with_quests * (if field == Autopilot.Field then STAY else 1)
		if value > most then
			best, most = field, value
			reason = if field == wanted_field
				then wanted_item
				elseif with_quests > honey * boost * 1.05 then "quests"
				elseif boost > 1 then "a boost"
				else nil
		end
	end
	return best, reason
end

const function get_honey_field(): string?
	if StateConfig.autopilot_learn then
		return Plan.GetHoneyField(HONEY_FIELDS[main_color], last_honey_field, FieldAvailable, Rates.GetHoney)
	end

	for _, field in HONEY_FIELDS[main_color] do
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

--- MoonCharm is Moon Charm for everyone who reads it
const function spaced(name: string): string
	return (string.gsub(name, "(%l)(%u)", "%1 %2"))
end

--- What has to be crafted and farmed for an offer, with the time the blender takes
const function describe_needs(offer: Plan.PlanOffer, most: number?): string
	const crafts: { string } = {}
	for _, craft in offer.Needs.Crafts do
		table.insert(crafts, `{FormatNum(craft.Amount)} {spaced(craft.Type)}`)
	end

	const names: { string } = {}
	for name in offer.Needs.Raw do
		table.insert(names, name)
	end
	table.sort(names, function(a: string, b: string): boolean
		const x, y = offer.Needs.Raw[a] or 0, offer.Needs.Raw[b] or 0
		return if x == y then a < b else x > y
	end)
	const raw: { string } = {}
	for _, name in names do
		table.insert(raw, `{FormatNum(offer.Needs.Raw[name] or 0)} {spaced(name)}`)
	end

	const function shorten(list: { string }): string
		const shown = most or 3
		if #list <= shown then
			return table.concat(list, ", ")
		end
		return `{table.concat(list, ", ", 1, shown)} +{#list - shown} more`
	end

	const parts: { string } = {}
	if #crafts > 0 then
		table.insert(parts, `craft {shorten(crafts)} (about {FormatTime(Plan.GetCraftHours(offer) * 3600)})`)
	end
	if #raw > 0 then
		table.insert(parts, `get {shorten(raw)}`)
	end
	return if #parts > 0 then table.concat(parts, ", ") else "nothing"
end

--- Why the goal isn't bought yet, in one line
const function describe_wait(goal: Plan.PlanOffer): string
	const short = goal.Total - Shop.GetHoney()
	const needs = describe_needs(goal)
	const recent = Rates.GetRecent() or Rates.GetIncome() or 0
	const time = if short > 0 and recent > 0 then `, {FormatTime(short / recent * 3600)}` else ""
	const honey = if short > 0 then `{FormatNum(short)} more honey{time}` else nil

	if needs ~= "nothing" then
		return if honey then `{needs}, and {honey}` else `{needs} (honey is ready)`
	end
	return honey or "nothing, buying it now"
end

const function get_name(offer: Plan.PlanOffer): string
	return if offer.Name == EGG then "Basic Egg" else spaced(offer.Name)
end

const function describe_next(): string
	const parts: { string } = {}
	for _, offer in Autopilot.Queue do
		if offer ~= Autopilot.Goal and #parts < 3 then
			table.insert(parts, `{get_name(offer)} ({FormatNum(offer.Total)})`)
		end
	end
	return if #parts > 0 then table.concat(parts, ", ") else "nothing yet"
end

const function describe_blender(): string
	const left = Blender.GetTimeLeft()
	const order = Remotes.Cache().BlenderState
	if not order or not left then
		return "empty"
	end
	return `{order.Count} {spaced(order.Recipe)}, {if left > 0 then `{FormatTime(left)} left` else "done"}`
end

--- Quest tasks that nothing works on, and what they wait for
const function GetStuck(): { string }
	const lines: { string } = {}
	for _, quest in Quests.State.Stuck do
		const why = if quest.Extra then quest.Extra.Why else nil
		if Autopilot.Printer and why and string.find(why, "Sticker Printer", 1, true) then
			continue
		end
		table.insert(lines, `{quest.Title}: {quest.Description}{if why then ` ({why})` else ""}`)
	end
	for _, entry in QuestHive.Stuck do
		table.insert(lines, `{entry.Title}: {entry.Why}`)
	end
	for _, quest in Quests.State.Extras do
		const extra = quest.Extra
		if extra and extra.Kind == "Mutation" and not StateConfig.autopilot_mutate then
			table.insert(lines, `{quest.Title}: {quest.Description} (Mutate Bees is off)`)
		end
	end
	return lines
end

--- Quests that wait until the account is faster
const function GetLongQuests(): { string }
	const lines: { string } = {}
	for _, line in long_quests do
		table.insert(lines, line or "")
	end
	table.sort(lines)
	return lines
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
		`Stage: {Autopilot.Stage or "?"}, {Plan.GetPhase()} hive{if Autopilot.Ready then ", target reached" else ""}`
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
	set_label("autopilot_needs", `Waiting for: {if goal then describe_wait(goal) else "nothing"}`)
	set_label(
		"autopilot_hive",
		`Hive: {#bees} bees, level {math.floor(get_level(bees))}, {counts[Plan.GetFiller() or ""] or 0} {Plan.GetFiller() or "mythic"}s, {filled}/{total} helpers`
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

	set_label("autopilot_blender", `Blender: {describe_blender()}`)
	set_label("autopilot_next", `After that: {describe_next()}`)
	set_label(
		"autopilot_field",
		`Farming: {Autopilot.Field or "?"}{if Autopilot.FieldFor then ` for {Autopilot.FieldFor}` else ""}`
	)
end

--- Whole quest chains wait for one boss sometimes. When that boss is turned off only the player can fix it.
const function warn_about_bosses()
	const bosses = Config.Defaults.autopilot_bosses :: { [string]: boolean? }
	for _, list in { Quests.State.List, Quests.State.Priority } do
		for _, quest in list do
			const boss = if quest.Type == "Ant" then "Ant Challenge" else quest.MonsterType
			if boss and bosses[boss] and not StateConfig.autopilot_bosses[boss] and not warned_bosses[boss] then
				warned_bosses[boss] = true
				Report.Event(
					`{quest.NPC or "A quest"} needs {boss}, but it's turned off in Bosses To Fight. The quests after it can't start until then.`
				)
			end
		end
	end
end

--- What it's doing and why, for discord
const function get_summary(bees: { Plan.PlanBee }): string
	const data = Remotes.Cache()
	const target = GetTarget()
	const goal = Autopilot.Goal
	const recent = Rates.GetRecent() or 0

	const progress = {
		`{#bees}/{target.Slots} bees`,
		`level {string.format("%.1f", get_level(bees))}/{target.Level}`,
	}
	if target.Filler then
		local fillers = 0
		const core = target.Core or target.Filler
		for _, bee in bees do
			fillers += if bee.Type == core then 1 else 0
		end
		table.insert(progress, `{fillers}/{target.Fillers} {core}`)
	end
	for _, name in target.Must do
		const item = Shop.Find(name)
		table.insert(progress, `{name} {if item and Shop.Owns(item, data) then "owned" else "missing"}`)
	end

	const lines = {
		`{target.Name}{if Autopilot.Ready then " (target reached)" else ""}: {table.concat(progress, ", ")}`,
		`Honey: {FormatNum(Shop.GetHoney())}, {FormatNum(recent)}/h in the last hour`,
	}
	if goal then
		table.insert(lines, `Saving for: {get_name(goal)} ({FormatNum(goal.Total)})`)
		table.insert(lines, `Waiting for: {describe_wait(goal)}`)
	elseif Autopilot.Rolling then
		table.insert(lines, "Saving for: royal jelly to roll mythic bees")
	elseif Autopilot.Discovering then
		table.insert(lines, "Saving for: royal jelly to find a new gifted type")
	end
	table.insert(lines, `After that: {describe_next()}`)
	for _, future in GetFutures() do
		if future ~= goal then
			table.insert(lines, `For {get_name(future)} later: {describe_needs(future, 4)}`)
		end
	end
	table.insert(lines, `Blender: {describe_blender()}`)
	table.insert(
		lines,
		`Field: {Autopilot.Field or "?"}{if Autopilot.FieldFor then ` for {Autopilot.FieldFor}` else ""}`
	)
	table.insert(
		lines,
		`Tickets: {FormatNum(data.Eggs.Ticket or 0)}, Royal Jelly: {FormatNum(data.Eggs.RoyalJelly or 0)}`
	)

	const stuck = GetStuck()
	if #stuck > 0 then
		table.insert(lines, "Quests that wait for something:")
		for i = 1, math.min(#stuck, MAX_STUCK) do
			table.insert(lines, `- {stuck[i]}`)
		end
		if #stuck > MAX_STUCK then
			table.insert(lines, `- and {#stuck - MAX_STUCK} more, the 2 hour report has all of them`)
		end
	end
	return table.concat(lines, "\n")
end

--- A line every half hour, so the log shows what happened over a day
const function log_status(bees: { Plan.PlanBee })
	if os.clock() - last_logged < LOG_INTERVAL then
		return
	end
	last_logged = os.clock()
	warn_about_bosses()

	const goal = Autopilot.Goal
	const recent = Rates.GetRecent() or 0
	const left = math.max(0, Autopilot.Left - Shop.GetHoney())
	const parts = {
		`target {GetTarget().Name}{if Autopilot.Ready
			then " reached"
			else `, about {FormatNum(left)} honey left{if recent > 0
				then ` ({FormatTime(left / recent * 3600)} at this rate)`
				else ""}`}`,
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

	for _, field in HONEY_FIELDS[main_color] do
		const honey = Rates.GetHoney(field)
		if honey then
			table.insert(parts, `{field} {FormatNum(honey)}/h`)
		end
	end
	const status = table.concat(parts, " | ")
	Report.Write("STATUS", status)

	--the log can't always be opened, so discord gets it every hour
	if os.clock() - last_summary >= SUMMARY_INTERVAL then
		last_summary = os.clock()
		Report.Alert(get_summary(bees))
	end
end

--- Without the main there's nobody to support, so the alt keeps working on itself. A rejoin doesn't count as leaving.
const function is_main_here(): boolean
	const name = StateConfig.autopilot_main
	if name ~= main_name then
		main_name, main_seen = name, nil
	end
	if name == "" then
		return false
	elseif Services.Players:FindFirstChild(name) then
		main_seen = os.clock()
	end
	return main_seen ~= nil and os.clock() - main_seen < MAIN_GONE
end

--- Fireflies drop them at night, so they're only chased when something needs a lot of moon charms
const function WantsMoonCharms(): boolean
	if not StateConfig.autopilot then
		return true
	elseif Autopilot.Stage == "Support" then
		return false
	end

	const offers = GetFutures()
	if Autopilot.Goal then
		table.insert(offers, Autopilot.Goal)
	end
	for _, offer in offers do
		for _, craft in offer.Needs.Crafts do
			if craft.Type == "MoonCharm" then
				return true
			end
		end
	end
	return false
end

--- Applies the settings of a stage. Only runs when the stage or level changes,
--- so a setting changed by hand stays that way until then.
const function apply_settings(stage: Plan.PlanStage, level: number, bees: number)
	const main = StateConfig.autopilot_main
	const learned = Fights.GetLearned()
	const speed = StateConfig.autopilot_speed
	const star_fields = table.concat(get_star_list(), ",")
	const moon_charms = WantsMoonCharms()
	local key =
		`{stage}_{math.floor(level)}_{bees}_{moon_charms}_{main}_{Report.IsDry()}_{speed}_{main_color}_{star_fields}`
	const off: { string } = {}
	for part, is_off in StateConfig.autopilot_leave do
		if is_off then
			table.insert(off, part)
		end
	end
	table.sort(off)
	key ..= table.concat(off)
	for id, needed in learned do
		key ..= `_{id}{needed}`
	end
	if applied == key then
		return
	end

	applied = key
	for id, value in GetSettings({
		Stage = stage,
		Level = level,
		Bees = bees,
		Main = main,
		Bosses = StateConfig.autopilot_bosses,
		Learned = learned,
		Color = main_color,
		Speed = speed,
		Dry = Report.IsDry(),
		WantsMoonCharms = moon_charms,
		StarFields = GetStarFields(),
	}) do
		Autopilot.Managed[id] = true
		if Config.Defaults[id] ~= nil or id == "follow" then
			Config.Set(id, value)
		end
	end
end

--anomalies stop the farming for a few minutes, so they're only played when a quest asks for them
const ANOMALIES = { "bamboo_shoots", "brambles", "sunflower_beams" }

const function update_anomalies()
	const wanted: { [string]: boolean? } = {}
	const allowed = StateConfig.autopilot_speed == "Fast" and not Report.IsDry()
	--between quests they only cost a few minutes, which a big hive makes more from in a field. One could also be in the
	--fields that an alt with a guiding star stays out of.
	if
		allowed
		and StateConfig.autopilot_runes
		and Autopilot.Stage ~= "Support"
		and not GetStarFields()
		and (Rates.GetIncome() or 0) < BUSY_INCOME
	then
		wanted.runes = true
	end
	for _, quest in if allowed then Quests.State.Extras else {} do
		for _, name in if quest.Extra then quest.Extra.Tasks or {} else {} do
			wanted[name] = true
		end
	end

	--activating one counts for a quest by itself, and every other task needs a running one
	Config.Set("runes", next(wanted) ~= nil)
	for _, name in ANOMALIES do
		Config.Set(name, (wanted[name] or wanted.runes) == true)
	end
end

const PRINTER_EGG = "Basic Egg"
const PRINTER_BEES = 25

--- A sticker every hour for a basic egg. An egg for an empty slot is always more important.
const function update_printer(bees: number, slots: number)
	const on = StateConfig.autopilot_printer
		and StateConfig.autopilot_speed ~= "Light"
		and Autopilot.Stage ~= "Support"
		and bees >= math.max(slots, PRINTER_BEES)
		and not Report.IsDry()
		and not Limits.IsPartOff("Stickers")
	Autopilot.Printer = on
	if StateConfig.autopilot_printer then
		Autopilot.Managed.printer, Autopilot.Managed.printer_eggs = true, true
		if on then
			Config.Set("printer_eggs", { [PRINTER_EGG] = true })
		end
		Config.Set("printer", on)
	elseif Autopilot.Managed.printer then
		--only turns off what it turned on itself, after that it's up to the player
		Autopilot.Managed.printer, Autopilot.Managed.printer_eggs = nil, nil
		Config.Set("printer", false)
	end
end

const CONVERTERS = "Ticket Converters"
--never the last ones, and a few stay while nobody looks
const CONVERTER_TICKETS = 50

const function update_converters(data: Types.ClientStatCache)
	if not StateConfig.autopilot_converters then
		if Autopilot.Managed.convert_allowed_instants then
			Autopilot.Managed.convert_allowed_instants = nil
			const left = table.clone(StateConfig.convert_allowed_instants or {})
			left[CONVERTERS] = nil
			Config.Set("convert_allowed_instants", left)
		end
		return
	end

	const toy = workspace.Toys:FindFirstChild("Instant Converter")
	const cost = if toy then toy:FindFirstChild("CostAmount") else nil
	const tickets = if cost and cost:IsA("IntValue") then cost.Value else 1
	const egg = Shop.Find("Mythic")
	const wanted = not Report.IsDry()
		and not Autopilot.EventBee
		and (GetSpareItems().Ticket or 0) >= CONVERTER_TICKETS
		and Plan.IsConverterWorth(tickets, Rates.GetIncome() or 0, if egg then Shop.GetTicketPrice(egg, data) else nil)

	Autopilot.Managed.convert_allowed_instants = true
	const allowed = table.clone(StateConfig.convert_allowed_instants or {})
	if (allowed[CONVERTERS] == true) == wanted then
		return
	end
	allowed[CONVERTERS] = if wanted then true else nil
	Config.Set("convert_allowed_instants", allowed)
	if wanted then
		Config.Set("convert_instant", true)
	end
end

--- Why something is the best thing to save for
const function explain_goal(goal: Plan.PlanOffer, target: Targets.Target): string
	const gain = (goal.Gain or 0) * 100
	const more = if gain >= 0.5 then `about {math.round(gain)}% more honey` else nil
	if goal.Name == MYTHIC then
		return "royal jelly for one more mythic bee"
	elseif table.find(target.Must, goal.Name) then
		return `{target.Name} needs it{if more then `, and it makes {more}` else ""}`
	end
	return if more then `{more}, the most for its price right now` else "nothing else is worth more right now"
end

--- Looks at the account and decides what to do next
const function Refresh(force: boolean?)
	if not force and os.clock() - last_refresh < REFRESH_INTERVAL[StateConfig.autopilot_speed] then
		return
	end

	const data = Remotes.Cache()
	const bees = Bees.Get(data)
	const level = get_level(bees)
	update_target()
	Plan.SetPhase(bees)
	Fights.SetLevel(level)
	const can_support = is_main_here() and (StateConfig.autopilot_mode == "Support" or not NeedsPassive(data))
	const stage = Plan.GetStage(bees, StateConfig.autopilot_mode, can_support)

	if State.Bees ~= #bees then
		--unlocks fields and gates
		Field.Load()
	end

	main_color = get_main_color(bees)
	Autopilot.Stage = stage
	apply_settings(stage, level, #bees)

	const recipes = Blender.GetRecipes()
	const income = get_state(bees)
	const target = GetTarget()
	const honey = income.Honey
	const slots = data.UnlockedCells or 25

	local ranked = find_gear(recipes, income)
	const discover = find_amulets(income, ranked)
	const bee = find_bee(recipes, income)
	if bee then
		table.insert(ranked, bee)
	end
	const levels_offer, next_level = find_levels(income)
	if levels_offer then
		table.insert(ranked, levels_offer)
	end

	const mythic = find_mythic(income, slots)
	if mythic then
		table.insert(ranked, mythic)
	end

	const last_goal = Autopilot.Goal
	const left, ready = get_left(target, income, ranked)
	Autopilot.Left, Autopilot.Ready = left, ready
	--gear that would be nice to have can't use up what the target still has to craft for weeks
	const needed_later = GetFutures()
	if #needed_later > 0 then
		for i = #ranked, 1, -1 do
			const offer = ranked[i]
			const beans = offer.Needs.Raw.MagicBean or 0
			if
				not table.find(target.Must, offer.Name)
				and not Plan.HasMaterials(offer)
				and (
					Plan.GetCraftHours(offer) > MAX_OTHER_CRAFTS
					--glitter is the last thing the must-have gear waits for, small gains can come after it
					or beans >= MANY_BEANS
						and (offer.Gain or 0) < SMALL_GAIN
						and needed_later[1].Needs.Raw.MagicBean ~= nil
				)
			then
				table.remove(ranked, i)
			end
		end
	end

	ranked = Plan.KeepWorth(ranked, left, function(offer)
		return offer.Name == EGG
			or offer.Name == MYTHIC
			or offer.Name == SLOT and (slots < Plan.SLOTS_BEFORE_GEAR or is_full(data, bees))
			or offer.Name == LEVELS and level < target.Level
			or table.find(target.Must, offer.Name) ~= nil
			--a small share of the work that is still left, not worth thinking about
			or offer.Total < income.Income * 0.25
			--honey isn't what's missing anymore, and a better hive also finishes quests and materials sooner
			or offer.Total < (honey - left) * IDLE_SHARE
			or target.NeedsPassive and (offer == discover or Amulets.IsGenerator(offer.Name)) and Amulets.GetPassive(
				data
			) ~= target.Passives[1]
			or ready and table.find(target.SupportGear, offer.Name) ~= nil
	end)
	ranked = Plan.RankOffers(ranked, income, if last_goal then last_goal.Name else nil, can_get, FieldAvailable)
	local goal: Plan.PlanOffer?, side: Plan.PlanOffer?, funds = Plan.ChoosePurchase(ranked, honey)
	Autopilot.Queue = ranked
	Autopilot.Focus = if goal and (goal == mythic or goal == levels_offer or goal == bee) then "Hive" else "Gear"

	--gear is the only thing that needs materials
	const offers: { Plan.PlanOffer } = {}
	for _, offer in ranked do
		if
			offer ~= mythic
			and costs[offer.Name]
			and offer.Name ~= EGG
			and offer.Name ~= SLOT
			and #offers < MAX_OFFERS
		then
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

	local rolling: ("Focus" | "Idle")?
	if mythic and goal == mythic then
		rolling = "Focus"
		goal, side = nil, nil
	elseif
		(mythic or slots >= Plan.SLOTS_BEFORE_GEAR and can_roll_gifted(bees))
		and StateConfig.autopilot_jelly
		and not is_skipped(JELLY)
		and honey - soon >= ROLL_IDLE_HONEY
	then
		rolling = "Idle"
	end
	if side == mythic or side == discover then
		side = nil
	end

	--jelly for new gifted types is bought and used in small batches, so there's nothing to save for
	Autopilot.Discovering = goal ~= nil and goal == discover
	if Autopilot.Discovering then
		goal, side = nil, nil
	elseif discover and rolling ~= "Focus" and honey - soon >= discover.Total then
		--also on the side once there's enough for the amulet as well
		Autopilot.Discovering = true
		rolling = nil
	end

	Autopilot.Rolling = rolling ~= nil
	Autopilot.Goal, Autopilot.Side, Autopilot.Offers = goal, side, offers
	if goal and (not last_goal or last_goal.Name ~= goal.Name) then
		Report.Why(`goal {goal.Name}`, `Saving for {goal.Name} ({FormatNum(goal.Total)}): {explain_goal(goal, target)}`)
	end
	Autopilot.Funds = funds
	--the mask needs its diamond eggs when it's next
	Autopilot.EventBee = if goal and goal.Name == MASK
		then nil
		else Plan.GetFirstEvent(bees, function(name)
			const item = if is_skipped(`{name}Bee`) then nil else Shop.Find(`{name}Bee`)
			return item ~= nil and Shop.CanBuy(item, data) and Shop.GetTicketPrice(item, data) ~= nil
		end)
	--materials for gear that is locked behind quests are farmed once its honey is there
	const futures = GetFutures()
	const future = if slots >= Plan.SLOTS_BEFORE_GEAR then futures[1] else nil
	update_reserved(goal, side, futures, recipes)

	const needed: { [string]: number } = {}
	local supplied = #futures == 0
	for _, offer in offers do
		supplied = supplied and Plan.HasMaterials(offer)
		for _, item in offer.Items or {} do
			needed[item.Type] = (needed[item.Type] or 0) + item.Amount
		end
		for _, craft in offer.Needs.Crafts do
			const recipe = recipes[craft.Type]
			for _, ingredient in if recipe then recipe.Ingredients else {} do
				needed[ingredient.Type] = (needed[ingredient.Type] or 0) + ingredient.Amount * craft.Amount
			end
		end
	end
	Autopilot.Needed, Autopilot.Supplied = needed, supplied

	--jelly is bought for these, so it must not end up in a roll
	const buying: { { Plan.PlanItem } } = {}
	for _, offer in offers do
		const cost = if funds[offer.Name] then costs[offer.Name] else nil
		if cost then
			table.insert(buying, cost)
		end
	end
	Autopilot.Jelly = Plan.GetReserved(buying, Limits.GetEggs(data), recipes).RoyalJelly or 0

	const quest_treat = update_donation(bees, recipes)

	const donation = WindShrine.Planned.Donation
	WindShrine.Planned.Dry = Report.IsDry()
	if donation then
		Report.Dry(`donate {donation.Item}`, "donate", donation.Amount, donation.Item, "to the Wind Shrine")
	end

	--once the materials take longer than all the honey that's left, their field counts for more
	local farm_hours = 0
	for _, later in futures do
		farm_hours += Plan.GetFarmHours(later, can_get)
	end
	const honey_hours = math.max(0, left - honey) / math.max(income.Income, 1)
	const get_drops = if StateConfig.autopilot_learn then Rates.GetItem else nil
	wanted_field, wanted_item, wanted_worth = nil, nil, MATERIALS_WORTH
	if future and farm_hours > honey_hours then
		wanted_field, wanted_item = Plan.GetMaterialField(future, FieldAvailable, get_drops, Rates.GetHoney)
	elseif not goal or next(goal.Needs.Raw) == nil then
		--the goal only waits for the blender or honey, so the gear after it can already be farmed for
		for _, offer in offers do
			const next_field, next_item = Plan.GetMaterialField(offer, FieldAvailable, get_drops, Rates.GetHoney)
			if next_field then
				if (Rates.GetHoney(next_field) or 0) >= get_honey_base(income.Income) * NEXT_HONEY then
					wanted_field, wanted_item, wanted_worth = next_field, next_item, NEXT_WORTH
				end
				break
			end
		end
	end

	const waiting = if goal and next(goal.Needs.Raw) ~= nil
		then goal
		elseif future and honey >= future.Total then future
		else goal

	local field, reason
	if waiting then
		--a target that needs hundreds of quests does those until the honey is there as well
		const farm = if has_quests_left(data, target) then 0 else Plan.GetFarmHours(waiting, can_get)
		if Plan.IsFarmingNeeded(waiting, honey, income.Income, farm) then
			field, reason = Plan.GetMaterialField(waiting, FieldAvailable, get_drops, Rates.GetHoney)
		end
	end
	if not field then
		field, reason = get_treat_field(bees, quest_treat)
	end
	if not field then
		--fields that were never measured get half an hour each, quests and boosts come after that
		last_honey_field = get_honey_field()
		field = last_honey_field
		if not field or Rates.GetHoney(field) or not StateConfig.autopilot_learn then
			const best, why = get_best_field(income.Income)
			if best then
				field, reason = best, why
			end
		end
	end
	if field and field ~= Autopilot.Field then
		Report.Why(
			`field {field}`,
			`Farming {field}: {if reason then `it's for {reason}` else "it makes the most honey here"}`
		)
	end
	Autopilot.Field, Autopilot.FieldFor = field, reason

	local missing: { [string]: number? } = {}
	if goal then
		missing = Plan.GetMissing(goal)
	end
	Autopilot.Mobs = Plan.GetWantedMobs(missing)
	--planters grow for everything at once, what takes the longest comes first
	for _, later in futures do
		for name, amount in Plan.GetMissing(later) do
			missing[name] = (missing[name] or 0) + (amount or 0)
		end
	end
	Autopilot.PlanterItem = Wax.GetItem(missing, FieldAvailable)
		or Plan.GetPlanterItem(
			missing,
			GetSpareItems(),
			StateConfig.autopilot_mutate and Plan.GetMutationTarget(bees) ~= nil
		)

	--cheap levels are bought like everything else, higher ones only get what the plan doesn't need
	const only = Autopilot.LevelOnly
	local wanted_level = if only then next_level else math.clamp(math.floor(level) + 1, 2, 25)
	local levels = stage ~= "Early" and not rolling and honey - planned >= get_level_cost(data, wanted_level, only)
	if levels_offer and (levels_offer == goal or levels_offer == side) then
		wanted_level, levels = next_level, honey >= levels_offer.Honey
		Autopilot.LevelBudget = levels_offer.Honey
	else
		Autopilot.LevelBudget = math.max(0, honey - planned)
	end
	Config.Set("hive_lvl_up", not Report.IsDry() and not is_skipped(LEVELS))
	Config.Set("hive_buy_treats", levels and not Report.IsDry())
	Config.Set("hive_target_lvl", wanted_level)

	Autopilot.Claimer = stage ~= "Support" and Plan.WantsStingerBee(bees)
	update_printer(#bees, slots)
	update_converters(data)
	update_anomalies()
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
	return not StateConfig.autopilot or next(Autopilot.Mobs) ~= nil
end

--- True when farming makes a lot more than chasing small things around the map
const function IsBusy(): boolean
	return StateConfig.autopilot and (Rates.GetIncome() or 0) >= BUSY_INCOME
end

--- Seconds between two rounds of killing everything. Quest mobs don't wait for it.
const function GetBugInterval(): number
	const times = (Rates.GetIncome() or 0) / BUSY_INCOME
	return math.clamp(BUG_INTERVAL * times, BUG_INTERVAL, MAX_BUG_INTERVAL)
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
	update_target()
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
	DISCOVER = DISCOVER,
	GetFutures = GetFutures,
	GetBoostCrafts = GetBoostCrafts,
	UseBoost = UseBoost,

	Refresh = Refresh,
	GetField = GetField,
	IsQuestField = IsQuestField,
	CanSpendJelly = CanSpendJelly,
	GetTarget = GetTarget,
	GetStarFields = GetStarFields,
	GetStarRanks = GetStarRanks,
	Skip = Skip,
	Fail = Fail,
	GetPlanterQuest = GetPlanterQuest,
	NeedsTypes = NeedsTypes,
	NeedsPassive = NeedsPassive,
	GetOffer = GetOffer,
	CanDoAnts = CanDoAnts,
	CanFightMob = CanFightMob,
	NeedsBugRuns = NeedsBugRuns,
	GetBugInterval = GetBugInterval,
	IsBusy = IsBusy,
	WantsMoonCharms = WantsMoonCharms,
	IsSkipped = is_skipped,
	HasMask = HasMask,
	HasGooGumdrops = HasGooGumdrops,
	GetStuck = GetStuck,
	GetLongQuests = GetLongQuests,
	GetSpareMode = GetSpareMode,
	GetSpareItems = GetSpareItems,
	Reset = Reset,
}
