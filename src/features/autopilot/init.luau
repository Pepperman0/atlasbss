const Types = require("@s/types")
const State = require("@s/state")
const Config = require("@s/core/config")
const StateConfig = Config.State

const Remotes = require("@s/remotes")
const Field = require("@s/movement/field")
const FieldAvailable = require("@s/features/field_available")

const Plan = require("@s/features/autopilot/plan")
const Bees = require("@s/features/autopilot/bees")
const Shop = require("@s/features/autopilot/shop")
const Blender = require("@s/features/autopilot/blender")
const GetSettings = require("@s/features/autopilot/settings")

const Format = require("@s/utils/format")
const FormatNum = Format.FormatNum
const FormatTime = Format.FormatTime

const REFRESH_INTERVAL = 15
const SLOT = "Hive Slot"
const MAX_OFFERS = 5
const TREAT_BOND = 10
const TREAT_PRICE = 10000
const HONEY_FIELDS = { "Pine Tree Forest", "Bamboo Field", "Blue Flower Field", "Dandelion Field" }

export type AutopilotState = {
	Stage: Types.PlanStage?,
	Goal: Types.PlanOffer?,
	Side: Types.PlanOffer?,
	--next gear in order, the first one is usually the goal
	Offers: { Types.PlanOffer },
	Field: string?,
	FieldFor: string?,
}

const Autopilot: AutopilotState = { Offers = {} }
--purchases that failed, so they don't block the rest
const skipped: { [string]: number? } = {}

local last_refresh = 0
local applied: string?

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

	const needs = Plan.GetNeeds(items, data.Eggs :: { [string]: number? }, recipes)
	return {
		Name = name,
		Honey = honey,
		Needs = needs,
		Total = honey + (needs.Raw.RoyalJelly or 0) * get_jelly_price(),
	}
end

const function is_skipped(name: string): boolean
	return os.clock() < (skipped[name] or 0)
end

const function Skip(name: string, seconds: number)
	skipped[name] = os.clock() + seconds
	last_refresh = 0
end

--- Every gear that can be worked towards right now, in the order it should be bought
const function find_gear(recipes: { [string]: Plan.PlanRecipe? }): { Plan.PlanOffer }
	const data = Remotes.Cache()
	const owned: { [string]: boolean? } = {}
	const skip: { [string]: boolean? } = {}
	const offers: { Plan.PlanOffer } = {}

	for _, gear in Plan.Gear do
		const item = Shop.Find(gear.Name)
		if item and Shop.Owns(item, data) then
			owned[gear.Name] = true
		elseif not item or is_skipped(gear.Name) or not Shop.CanBuy(item, data) then
			skip[gear.Name] = true
		end
	end

	while #offers < MAX_OFFERS do
		const name = Plan.NextGear(owned, skip)
		if not name then
			break
		end

		const offer = get_offer(name, recipes)
		if offer then
			table.insert(offers, offer)
		end
		skip[name] = true
	end

	return offers
end

const function find_slot(recipes: { [string]: Plan.PlanRecipe? }): Plan.PlanOffer?
	if is_skipped(SLOT) or (Remotes.Cache().UnlockedCells or 25) >= Plan.SLOTS_MAX then
		return nil
	end

	const item = Shop.Find(SLOT)
	return if item and Shop.CanBuy(item, Remotes.Cache()) then get_offer(SLOT, recipes) else nil
end

const function get_honey_field(): string?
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
	for _, bee in bees do
		counts[bee.Type] = (counts[bee.Type] or 0) + 1
	end

	local filled, total = 0, 0
	for name, amount in Plan.Quotas do
		filled += math.min(counts[name] or 0, amount or 0)
		total += amount or 0
	end

	set_label("autopilot_stage", `Stage: {Autopilot.Stage or "?"}`)
	set_label(
		"autopilot_goal",
		if goal then `Saving for: {goal.Name} ({FormatNum(goal.Honey)})` else "Saving for: nothing left to buy"
	)
	set_label("autopilot_needs", `Missing: {if goal then describe_needs(goal) else "nothing"}`)
	set_label(
		"autopilot_hive",
		`Hive: {#bees} bees, level {math.floor(get_level(bees))}, {counts.Tadpole or 0} tadpoles, {filled}/{total} helpers`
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

--- Applies the settings of a stage. Only runs when the stage or level changes,
--- so a setting changed by hand stays that way until then.
const function apply_settings(stage: Plan.PlanStage, level: number)
	const main = StateConfig.autopilot_main
	const key = `{stage}_{math.floor(level)}_{main}`
	if applied == key then
		return
	end

	applied = key
	for id, value in GetSettings(stage, level, main) do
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
	const stage = Plan.GetStage(bees, StateConfig.autopilot_mode, StateConfig.autopilot_main ~= "")

	if State.Bees ~= #bees then
		--unlocks fields and gates
		Field.Load()
	end

	Autopilot.Stage = stage
	apply_settings(stage, level)

	const recipes = Blender.GetRecipes()
	const offers = find_gear(recipes)
	const honey = Shop.GetHoney()
	const goal, side = Plan.ChoosePurchase(offers, find_slot(recipes), data.UnlockedCells or 25, honey)
	Autopilot.Goal, Autopilot.Side, Autopilot.Offers = goal, side, offers

	local field, reason
	if goal then
		field, reason = Plan.GetMaterialField(goal, honey, FieldAvailable)
	end
	Autopilot.Field, Autopilot.FieldFor = field or get_honey_field(), reason

	--treats are bought with honey, so levels only get what the plan doesn't need
	local planned = if goal then goal.Total else 0
	for _, offer in offers do
		if offer ~= goal then
			planned += offer.Total
		end
	end

	const target = math.clamp(math.floor(level) + 1, 2, 25)
	const levels = stage ~= "Early" and honey - planned >= get_level_cost(data, target)
	Config.Set("hive_lvl_up", stage ~= "Early")
	Config.Set("hive_buy_treats", levels)
	Config.Set("hive_target_lvl", target)

	update_labels(bees)
	last_refresh = os.clock()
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
end

return {
	State = Autopilot,
	SLOT = SLOT,

	Refresh = Refresh,
	GetField = GetField,
	Skip = Skip,
	IsSkipped = is_skipped,
	Reset = Reset,
}
