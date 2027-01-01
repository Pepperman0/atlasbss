-- Every decision autopilot makes. Nothing here touches the game, so it can be tested outside Roblox.

export type PlanItem = {
	Type: string,
	Amount: number,
}

export type PlanRecipe = {
	Ingredients: { PlanItem },
	Locked: boolean?,
}

export type PlanCraft = {
	Type: string,
	Amount: number,
}

export type PlanNeeds = {
	--deepest ingredients first
	Crafts: { PlanCraft },
	Raw: { [string]: number },
}

export type PlanOffer = {
	Name: string,
	Honey: number,
	Needs: PlanNeeds,
	--everything the shop wants, owned or not
	Items: { PlanItem }?,
	--honey including royal jelly that has to be bought
	Total: number,
	--how much more honey an hour it makes, 0.1 is 10% more
	Gain: number?,
	--hours until it's paid off, lower is better
	Score: number?,
}

const Plan = {}

--a full tadpole hive, rolling for mythics doesn't make sense before it
Plan.SLOTS_BEFORE_GEAR = 45
Plan.SLOTS_MAX = 50

--Later gear replaces earlier gear in the same line. What is bought next depends on how fast it pays for itself.
--Pollen and capacity are from the game files, `Value` is a guess of how much more honey it makes than nothing in that
--line and `Gain` is the same for gear that doesn't replace anything.
export type PlanGear = {
	read Name: string,
	read Line: string?,
	--collected per second on a blue field
	read Pollen: number?,
	read Capacity: number?,
	read Value: number?,
	read Gain: number?,
}

const gear: { PlanGear } = {
	{ Name = "Backpack", Line = "Bag", Capacity = 3500 },
	{ Name = "Magnet", Line = "Tool", Pollen = 22 },
	{ Name = "Canister", Line = "Bag", Capacity = 10000 },
	{ Name = "Vacuum", Line = "Tool", Pollen = 32 },
	{ Name = "Belt Pocket", Line = "Belt", Value = 1.02 },
	{ Name = "Basic Boots", Line = "Boots", Value = 1.05 },
	{ Name = "Helmet", Line = "Hat", Value = 1.03 },
	{ Name = "Super-Scooper", Line = "Tool", Pollen = 40 },
	{ Name = "Compressor", Line = "Bag", Capacity = 50000 },
	{ Name = "Electro-Magnet", Line = "Tool", Pollen = 72 },
	{ Name = "Port-O-Hive", Line = "Bag", Capacity = 150000 },
	{ Name = "Honey Dipper", Line = "Tool", Pollen = 109 },
	{ Name = "Basic Sprinkler", Line = "Sprinkler", Value = 1.08 },
	{ Name = "Belt Bag", Line = "Belt", Value = 1.04 },
	{ Name = "Hiking Boots", Line = "Boots", Value = 1.1 },
	{ Name = "Propeller Hat", Line = "Hat", Value = 1.06 },
	{ Name = "PlasticPlanter", Gain = 0.05 },
	{ Name = "Bubble Wand", Line = "Tool", Pollen = 256 },
	{ Name = "Mondo Belt Bag", Line = "Belt", Value = 1.08 },
	{ Name = "Blue Port-O-Hive", Line = "Bag", Capacity = 200000, Value = 1.05 },
	{ Name = "Beekeeper's Boots", Line = "Boots", Value = 1.15 },
	{ Name = "Beekeeper's Mask", Line = "Hat", Value = 1.15 },
	{ Name = "Silver Soakers", Line = "Sprinkler", Value = 1.14 },
	{ Name = "CandyPlanter", Gain = 0.03 },
	--less blue pollen than the wand, the light pillar makes up for it
	{ Name = "Porcelain Dipper", Line = "Tool", Pollen = 300 },
	{ Name = "Porcelain Port-O-Hive", Line = "Bag", Capacity = 500000, Value = 1.05 },
	{ Name = "Blue ClayPlanter", Gain = 0.04 },
	{ Name = "Bubble Mask", Line = "Hat", Value = 1.35 },
	{ Name = "Cobalt Guard", Gain = 0.06 },
	{ Name = "Golden Gushers", Line = "Sprinkler", Value = 1.2 },
	{ Name = "Red ClayPlanter", Gain = 0.03 },
	{ Name = "TackyPlanter", Gain = 0.04 },
	{ Name = "Crimson Guard", Gain = 0.04 },
	{ Name = "Diamond Mask", Line = "Hat", Value = 1.9 },
	{ Name = "Diamond Drenchers", Line = "Sprinkler", Value = 1.28 },
	{ Name = "PesticidePlanter", Gain = 0.04 },
	{ Name = "Petal Belt", Line = "Belt", Value = 1.3 },
	{ Name = "Coconut Canister", Line = "Bag", Capacity = 1000000, Value = 1.15 },
	{ Name = "Gummy Boots", Line = "Boots", Value = 1.4 },
}
Plan.Gear = gear

--worn while supporting a main
Plan.SupportGear = { "Bubble Wand", "Diamond Mask", "Gummy Boots", "Hasty Guard", "Crimson Guard" }

const material_fields: { [string]: { string }? } = {
	Blueberry = { "Pine Tree Forest", "Bamboo Field", "Blue Flower Field" },
	Strawberry = { "Strawberry Field", "Rose Field", "Mushroom Field" },
	Pineapple = { "Pineapple Patch" },
	SunflowerSeed = { "Sunflower Field" },
	Coconut = { "Coconut Field" },
	Honeysuckle = { "Sunflower Field", "Blue Flower Field" },
	Stinger = { "Cactus Field", "Rose Field" },
}
Plan.MaterialFields = material_fields

--- Gear that isn't owned or already replaced by something better
function Plan.GetGearCandidates(owned: { [string]: boolean? }, skip: { [string]: boolean? }?): { PlanGear }
	const best_rank: { [string]: number } = {}
	for i, item in gear do
		if item.Line and owned[item.Name] then
			best_rank[item.Line] = i
		end
	end

	const candidates: { PlanGear } = {}
	for i, item in gear do
		const rank = if item.Line then best_rank[item.Line] else nil
		if not owned[item.Name] and not (skip and skip[item.Name]) and (not rank or rank < i) then
			table.insert(candidates, item)
		end
	end
	return candidates
end

--- Works out everything missing for `cost`, going through blender recipes
function Plan.GetNeeds(cost: { PlanItem }, owned: { [string]: number? }, recipes: { [string]: PlanRecipe? }): PlanNeeds
	const left: { [string]: number } = {}
	for name, amount in owned do
		left[name] = amount or 0
	end

	const crafts: { PlanCraft } = {}
	const craft_index: { [string]: PlanCraft? } = {}
	const raw: { [string]: number } = {}

	const function need(name: string, amount: number, depth: number)
		const have = left[name] or 0
		const used = math.min(have, amount)
		left[name] = have - used

		const missing = math.ceil(amount - used)
		if missing <= 0 then
			return
		end

		const recipe = recipes[name]
		if not recipe or recipe.Locked or depth > 8 then
			raw[name] = (raw[name] or 0) + missing
			return
		end

		for _, ingredient in recipe.Ingredients do
			need(ingredient.Type, ingredient.Amount * missing, depth + 1)
		end

		const existing = craft_index[name]
		if existing then
			existing.Amount += missing
		else
			const craft: PlanCraft = { Type = name, Amount = missing }
			craft_index[name] = craft
			table.insert(crafts, craft)
		end
	end

	for _, item in cost do
		need(item.Type, item.Amount, 0)
	end

	return { Crafts = crafts, Raw = raw }
end

--- Returns the first craft that can be started with what is owned right now
function Plan.NextCraft(
	needs: PlanNeeds,
	owned: { [string]: number? },
	recipes: { [string]: PlanRecipe? },
	max_batch: number,
	is_allowed: ((string) -> boolean)?
): PlanCraft?
	for _, craft in needs.Crafts do
		const recipe = recipes[craft.Type]
		if not recipe or is_allowed and not is_allowed(craft.Type) then
			continue
		end

		local amount = math.min(craft.Amount, max_batch)
		for _, ingredient in recipe.Ingredients do
			amount = math.min(amount, (owned[ingredient.Type] or 0) // ingredient.Amount)
		end

		if amount >= 1 then
			return { Type = craft.Type, Amount = amount }
		end
	end

	return nil
end

--- First craft for any of the offers. Later offers only get what earlier ones don't need, owned or not.
function Plan.NextCraftFor(
	offers: { PlanOffer },
	owned: { [string]: number? },
	recipes: { [string]: PlanRecipe? },
	max_batch: number,
	is_allowed: (string) -> boolean
): PlanCraft?
	const left: { [string]: number? } = table.clone(owned)

	const function take(name: string, amount: number)
		left[name] = math.max(0, (left[name] or 0) - amount)
	end

	for _, offer in offers do
		const craft = Plan.NextCraft(offer.Needs, left, recipes, max_batch, is_allowed)
		if craft then
			return craft
		end

		for _, item in offer.Items or {} do
			take(item.Type, item.Amount)
		end
		for _, needed in offer.Needs.Crafts do
			const recipe = recipes[needed.Type]
			for _, ingredient in if recipe then recipe.Ingredients else {} do
				take(ingredient.Type, ingredient.Amount * needed.Amount)
			end
		end
	end

	return nil
end

const function can_buy_now(offer: PlanOffer): boolean
	return #offer.Needs.Crafts == 0 and next(offer.Needs.Raw) == nil
end
Plan.HasMaterials = can_buy_now

--per second and bee, about 3 from gathering and the rest is a guess for tokens, bombs and converting
const BEE_POLLEN = 10
const BEE_LEVEL_GAIN = 0.05
--they also boost each other, every guide puts bees before gear
const BEE_SYNERGY = 2
const FIRST_TOOL_POLLEN = 5
const FIRST_BAG = 200
--walking to the hive and converting
const TRIP_SECONDS = 60
--the first bee in a new zone also unlocks fields, shops and quests
const ZONES = { 5, 10, 15, 20, 25, 30, 35 }
const ZONE_GAIN = 0.08
--nothing is completely useless, the whole list gets bought in the end
const MIN_GAIN = 0.005

export type PlanIncome = {
	--honey in the bank and per hour
	Honey: number,
	Income: number,
	--bag size right now, with every bonus
	Capacity: number,
	--levels of every bee
	Levels: { number },
	Owned: { [string]: boolean? },
}

const function get_bee_pollen(levels: { number }, least: number?): number
	local total = 0
	for _, level in levels do
		total += BEE_POLLEN * (1 + BEE_LEVEL_GAIN * (math.max(level, least or 1) - 1))
	end
	return total
end

const function get_owned_gear(owned: { [string]: boolean? }, line: string): PlanGear?
	local best: PlanGear?
	for _, item in gear do
		if item.Line == line and owned[item.Name] then
			best = item
		end
	end
	return best
end

const function get_tool_pollen(owned: { [string]: boolean? }): number
	const tool = get_owned_gear(owned, "Tool")
	return if tool and tool.Pollen then tool.Pollen else FIRST_TOOL_POLLEN
end

--- Honey per hour before anything was measured, without any bonuses
function Plan.GuessIncome(levels: { number }, owned: { [string]: boolean? }): number
	return (get_bee_pollen(levels) + get_tool_pollen(owned)) * 3600 * 0.5
end

--- Part of the time that is spent in the field, a bigger bag only helps when it fills up fast
const function get_field_time(capacity: number, income: number): number
	const seconds = capacity / math.max(income, 1) * 3600
	return seconds / (seconds + TRIP_SECONDS)
end

function Plan.GetGearGain(item: PlanGear, state: PlanIncome): number
	const old = if item.Line then get_owned_gear(state.Owned, item.Line) else nil
	local factor = (item.Value or 1) / (if old then old.Value or 1 else 1) + (item.Gain or 0)

	if item.Pollen then
		const bees, tool = get_bee_pollen(state.Levels), get_tool_pollen(state.Owned)
		factor *= (bees + item.Pollen) / (bees + tool)
	elseif item.Capacity then
		const bag = if old and old.Capacity then old.Capacity else FIRST_BAG
		const capacity = math.max(state.Capacity, bag)
		factor *= get_field_time(capacity * item.Capacity / bag, state.Income) / get_field_time(capacity, state.Income)
	end

	return factor - 1
end

--- One more bee, slots and eggs both end up as one
function Plan.GetBeeGain(state: PlanIncome): number
	const count = #state.Levels
	const bees, tool = get_bee_pollen(state.Levels), get_tool_pollen(state.Owned)
	const gain = (if count > 0 then bees / count else BEE_POLLEN) / (bees + tool)
	return gain * BEE_SYNERGY + (if table.find(ZONES, count + 1) then ZONE_GAIN else 0)
end

--- Every bee on at least `target`
function Plan.GetLevelGain(state: PlanIncome, target: number): number
	const bees, tool = get_bee_pollen(state.Levels), get_tool_pollen(state.Owned)
	return (get_bee_pollen(state.Levels, target) - bees) / (bees + tool)
end

--an item that nothing in the plan can get, a quest or an event has to give it
const UNKNOWN_HOURS = 240
const CRAFT_HOURS = 300 / 3600

--- Hours until every material is there, farming and blending happen next to each other
const function get_material_hours(
	offer: PlanOffer,
	can_get: (string) -> boolean,
	is_available: (string) -> boolean,
	get_drops: (string) -> number
): number
	local crafting, farming = 0, 0
	for _, craft in offer.Needs.Crafts do
		crafting += craft.Amount * CRAFT_HOURS
	end

	for name, amount in offer.Needs.Raw do
		if can_get(name) then
			continue
		end

		local hours = UNKNOWN_HOURS
		for _, field in material_fields[name] or {} do
			if is_available(field) then
				hours = amount / get_drops(name)
				break
			end
		end
		farming += hours
	end

	return math.max(crafting, farming)
end

--a new goal has to be this much better, otherwise it would jump around with every measurement
const KEEP_GOAL = 1.25

--- Sorts offers by the time until they have paid for themselves, waiting for them included
function Plan.RankOffers(
	offers: { PlanOffer },
	state: PlanIncome,
	current: string?,
	can_get: (string) -> boolean,
	is_available: (string) -> boolean
): { PlanOffer }
	const income = math.max(state.Income, 1)

	const scores: { [PlanOffer]: number } = {}
	for _, offer in offers do
		const gain = math.max(offer.Gain or 0, MIN_GAIN)
		const waiting = math.max(
			(offer.Total - state.Honey) / income,
			get_material_hours(offer, can_get, is_available, Plan.GetDefaultDrops),
			0
		)
		const score = waiting + offer.Total / (income * gain)
		offer.Score = score
		scores[offer] = if offer.Name == current then score / KEEP_GOAL else score
	end

	const sorted = table.clone(offers)
	table.sort(sorted, function(a: PlanOffer, b: PlanOffer)
		if scores[a] ~= scores[b] then
			return scores[a] < scores[b]
		end
		return a.Name < b.Name
	end)
	return sorted
end

--gains are estimates and materials take time, so gear has to pay for itself long before the hive is done
const PAYOFF_SHARE = 0.25
--a tadpole alt gets nearly nothing out of gear like the petal belt, and its materials can block honey for weeks
const MAX_HIVE_GEAR = 5e9

--- What is left to buy once the mask is owned, still in order. The hive is the goal then, so other gear only stays
--- when it makes the hive ready sooner. `hive_cost` is the honey the next part of the hive still takes.
function Plan.FocusHive(
	offers: { PlanOffer },
	income: number,
	hive_cost: number,
	is_bee: (PlanOffer) -> boolean
): { PlanOffer }
	const hours = hive_cost / math.max(income, 1)
	const order: { PlanOffer } = {}
	const last: { PlanOffer } = {}

	for _, offer in offers do
		const payoff = offer.Total / (math.max(income, 1) * math.max(offer.Gain or 0, MIN_GAIN))
		if is_bee(offer) then
			--more slots than the plan needs are for tadpoles that don't fit anymore, the support gear is worth more
			table.insert(if hive_cost > 0 then order else last, offer)
		elseif
			offer.Total <= MAX_HIVE_GEAR and payoff <= hours * PAYOFF_SHARE
			or hive_cost <= 0 and table.find(Plan.SupportGear, offer.Name)
		then
			table.insert(order, offer)
		end
	end

	table.move(last, 1, #last, #order + 1, order)
	return order
end

--- `offers` are sorted, best first, and honey is handed out in that order.
--- Returns what to save for and what can be bought without delaying anything before it, when that's something else.
--- The last value is the honey that materials of an offer may cost, nothing for offers that have to wait their turn.
function Plan.ChoosePurchase(offers: { PlanOffer }, honey: number): (PlanOffer?, PlanOffer?, { [string]: number? })
	const funds: { [string]: number? } = {}
	local side: PlanOffer?
	local left = honey

	for i, offer in offers do
		funds[offer.Name] = math.max(0, left - offer.Honey)
		if left < offer.Total then
			break
		end

		left -= offer.Total
		if i > 1 and not side and can_buy_now(offer) then
			side = offer
		end
	end

	return offers[1], side, funds
end

--rough drops per hour, used until a field was measured
const DEFAULT_DROPS: { [string]: number? } = { Coconut = 40, Stinger = 20, Honeysuckle = 40 }
const DEFAULT_TREATS = 400

function Plan.GetDefaultDrops(name: string): number
	return DEFAULT_DROPS[name] or DEFAULT_TREATS
end

--- Field for the missing material that takes the longest, or nil when honey is what's missing.
--- `get_rate` is what a field really dropped per hour, nil when that isn't known yet.
function Plan.GetMaterialField(
	offer: PlanOffer,
	honey: number,
	is_available: (string) -> boolean,
	get_rate: ((field: string, item: string) -> number?)?
): (string?, string?)
	if honey < offer.Honey * 0.5 then
		return nil, nil
	end

	local best: string?
	local best_field: string?
	local longest = 0

	for name, amount in offer.Needs.Raw do
		const default = DEFAULT_DROPS[name] or DEFAULT_TREATS
		local field: string?
		local rate = 0

		for _, candidate in material_fields[name] or {} do
			--unknown fields count as average, so every field gets tried before one is settled on
			const known = if get_rate then get_rate(candidate, name) else nil
			if is_available(candidate) and (known or default) > rate then
				field, rate = candidate, known or default
			end
		end

		const hours = if field then amount / rate else 0
		if hours > longest then
			best, best_field, longest = name, field, hours
		end
	end

	return best_field, best
end

--a field has to be this much better before switching to it
const SWITCH_GAIN = 1.1

--- Best field for honey from what was measured. Fields that weren't farmed long enough are tried first.
function Plan.GetHoneyField(
	fields: { string },
	current: string?,
	is_available: (string) -> boolean,
	get_honey: (string) -> number?
): string?
	local best: string?
	local best_honey = 0
	local first_unknown: string?

	for _, field in fields do
		if not is_available(field) then
			continue
		end

		const honey = get_honey(field)
		if not honey then
			if field == current then
				return field
			end
			first_unknown = first_unknown or field
			continue
		end

		const value = if field == current then honey * SWITCH_GAIN else honey
		if not best or value > best_honey then
			best, best_honey = field, value
		end
	end

	return first_unknown or best
end

--what mobs drop often enough to matter, by the id of their setting
const mob_drops: { [string]: { string }? } = {
	ladybug = { "Strawberry", "Gumdrops", "RedExtract", "Bitterberry", "MagicBean" },
	beetle = { "Blueberry", "Gumdrops", "BlueExtract", "MagicBean" },
	spider = { "Pineapple", "Glue", "Enzymes", "Bitterberry", "MagicBean" },
	mantis = { "Pineapple", "Blueberry", "Oil", "Glitter", "Neonberry" },
	scorpion = { "Strawberry", "Pineapple", "Stinger", "RedExtract", "Glitter", "Enzymes", "Bitterberry" },
	werewolf = { "SunflowerSeed", "Glue", "Oil" },
}

--- Everything an offer still misses, crafted or not
function Plan.GetMissing(offer: PlanOffer): { [string]: number? }
	const missing: { [string]: number? } = {}
	for name, amount in offer.Needs.Raw do
		missing[name] = amount
	end
	for _, craft in offer.Needs.Crafts do
		missing[craft.Type] = (missing[craft.Type] or 0) + craft.Amount
	end
	return missing
end

--- Mobs that should be killed first because of what they drop
function Plan.GetWantedMobs(missing: { [string]: number? }): { [string]: boolean? }
	const wanted: { [string]: boolean? } = {}
	for id, drops in mob_drops do
		for _, item in drops or {} do
			if missing[item] then
				wanted[id] = true
				break
			end
		end
	end
	return wanted
end

--slow to craft or farm, so the best use of a planter
const PLANTER_ITEMS =
	{ "Glue", "Enzymes", "Oil", "BlueExtract", "RedExtract", "Neonberry", "SoftWax", "Gumdrops", "Stinger" }

--- Item one planter should grow for
function Plan.GetPlanterItem(
	missing: { [string]: number? },
	spare: { [string]: number? },
	wants_mutation: boolean
): string?
	for _, item in PLANTER_ITEMS do
		if missing[item] then
			return item
		end
	end

	if wants_mutation then
		return if (spare.Neonberry or 0) < 3 then "Neonberry" else "Bitterberry"
	end
	return nil
end

export type PlanBee = {
	X: number,
	Y: number,
	Type: string,
	Level: number,
	Rarity: string,
	Gifted: boolean,
	--mutation groups
	Mutations: { [string]: boolean? },
	Beequip: boolean,
	--treat with a chance to gift it, event bees don't have one
	Favorite: string?,
	--came out of a roll that ran out of jelly, so it was never meant to stay
	Leftover: boolean?,
}

const RARITY_RANK: { [string]: number? } = { Common = 1, Rare = 2, Epic = 3, Legendary = 4, Mythic = 5, Event = 6 }

export type PlanPhase = "Growth" | "Final"

const phases: { [string]: { [string]: number? } } = {
	--a tadpole alt, every other slot becomes a tadpole
	Final = {
		Fuzzy = 6,
		Buoyant = 4,
		Shocked = 4,
		Bucko = 2,
		Hasty = 1,
		Stubborn = 1,
		Rage = 1,
		Ninja = 1,
		Festive = 1,
		--for the emboldening song and hyper pop combos, a bee only counts for one of them
		Music = 2,
		Bumble = 1,
	},
	--honey first: blue bees that jelly and eggs give a lot, and everything the tadpole hive can use later
	Growth = {
		Fuzzy = 6,
		Buoyant = 4,
		Bubble = 6,
		Frosty = 4,
		Shocked = 4,
		Bucko = 2,
		Diamond = 2,
		Cool = 2,
		Bumble = 2,
		Music = 2,
		Hasty = 1,
		Stubborn = 1,
		Rage = 1,
		Ninja = 1,
		Commander = 1,
		Festive = 1,
	},
}

--the hive of the current phase, other files keep a reference to this table
const quotas: { [string]: number? } = table.clone(phases.Final)
local phase: PlanPhase = "Final"

--- The honey hive turns into the tadpole hive once there are enough bees for it
function Plan.SetPhase(count: number)
	const wanted: PlanPhase = if count < Plan.SLOTS_BEFORE_GEAR then "Growth" else "Final"
	if wanted == phase then
		return
	end

	phase = wanted
	table.clear(quotas)
	for name, amount in phases[wanted] do
		quotas[name] = amount
	end
end

function Plan.GetPhase(): PlanPhase
	return phase
end

Plan.Quotas = quotas

--royal jelly needed on average for one exact bee, from the rates and pool sizes in the game files
const JELLY_ODDS: { [string]: number? } = {
	Rare = 0.7 / 9,
	Epic = 0.27 / 11,
	Legendary = 0.03 / 8,
}

const function count_types(bees: { PlanBee }): { [string]: number }
	const counts: { [string]: number } = {}
	for _, bee in bees do
		counts[bee.Type] = (counts[bee.Type] or 0) + 1
	end
	return counts
end

--event bees that help a tadpole hive
const PLANNED_EVENTS: { [string]: boolean? } = { Festive = true, Bear = true, Digital = true }
--tabby gets stronger the longer it's in the hive, so it's always the first
const FIRST_EVENTS = { "Tabby", "Photon", "Cobalt", "Crimson", "Festive" }
const HIVE_MYTHIC = "Tadpole"

const function is_planned(name: string): boolean
	return name == HIVE_MYTHIC
		or quotas[name] ~= nil
		or PLANNED_EVENTS[name] == true
		or phase == "Growth" and table.find(FIRST_EVENTS, name) ~= nil
end

Plan.IsPlanned = is_planned

--- Event bee to save tickets for while the hive still has to grow
function Plan.GetFirstEvent(bees: { PlanBee }, can_buy: (string) -> boolean): string?
	if phase ~= "Growth" then
		return nil
	end

	const owned: { [string]: boolean? } = {}
	for _, bee in bees do
		owned[bee.Type] = true
	end
	for _, name in FIRST_EVENTS do
		if not owned[name] and can_buy(name) then
			return name
		end
	end
	return nil
end

--- Types a star egg can still give before it has to be a mythic. `types` are all of them with their rarity.
function Plan.GetMissingGifted(bees: { PlanBee }, types: { [string]: string? }): number
	const gifted: { [string]: boolean? } = {}
	for _, bee in bees do
		if bee.Gifted then
			gifted[bee.Type] = true
		end
	end

	local missing = 0
	for name, rarity in types do
		if rarity ~= "Mythic" and rarity ~= "Event" and not gifted[name] then
			missing += 1
		end
	end
	return missing
end

const function is_special(bee: PlanBee): boolean
	return bee.Gifted or bee.Beequip or next(bee.Mutations) ~= nil
end

const function is_changed(bee: PlanBee): boolean
	return not bee.Leftover and is_special(bee)
end

const function is_protected(bee: PlanBee): boolean
	return is_changed(bee) or (RARITY_RANK[bee.Rarity] or 6) >= 5
end

--"Duplicates" keeps one bee of every type, "Mythic" only keeps bees of the plan,
--"Everything" also gives up gifted, mutated and event bees outside of the plan
export type PlanSpareMode = "Duplicates" | "Mythic" | "Everything"

--- Bees that can be replaced, worst first
function Plan.GetSpareBees(bees: { PlanBee }, mode: PlanSpareMode?): { PlanBee }
	const counts = count_types(bees)
	const sorted = table.clone(bees)

	table.sort(sorted, function(a: PlanBee, b: PlanBee)
		const rank_a, rank_b = RARITY_RANK[a.Rarity] or 6, RARITY_RANK[b.Rarity] or 6
		if rank_a ~= rank_b then
			return rank_a < rank_b
		elseif a.Level ~= b.Level then
			return a.Level < b.Level
		elseif a.Y ~= b.Y then
			return a.Y < b.Y
		end
		return a.X < b.X
	end)

	const spare: { PlanBee } = {}
	const taken: { [PlanBee]: boolean? } = {}

	const function take(least: number, allowed: (PlanBee) -> boolean)
		for _, bee in sorted do
			const keep = math.max(quotas[bee.Type] or 0, least)
			if not taken[bee] and counts[bee.Type] > keep and allowed(bee) then
				counts[bee.Type] -= 1
				taken[bee] = true
				table.insert(spare, bee)
			end
		end
	end

	const function unprotected(bee: PlanBee): boolean
		return not is_protected(bee)
	end

	take(1, unprotected)
	if mode == "Mythic" or mode == "Everything" then
		take(0, unprotected)
		take(0, function(bee)
			return bee.Rarity == "Mythic" and bee.Type ~= HIVE_MYTHIC and not is_changed(bee)
		end)
	end
	if mode == "Mythic" then
		--the hive bonus of a gifted type only counts once
		const gifted: { [string]: number } = {}
		for _, bee in sorted do
			gifted[bee.Type] = (gifted[bee.Type] or 0) + (if bee.Gifted and not taken[bee] then 1 else 0)
		end

		take(0, function(bee)
			const extra = not is_planned(bee.Type)
				and bee.Gifted
				and gifted[bee.Type] > 1
				and not bee.Beequip
				and next(bee.Mutations) == nil
				and bee.Rarity ~= "Event"
			if extra then
				gifted[bee.Type] -= 1
			end
			return extra
		end)
	elseif mode == "Everything" then
		take(0, function(bee)
			return not is_planned(bee.Type)
		end)
	end

	return spare
end

--- Mythic bees the hive still wants
function Plan.GetMythicTargets(bees: { PlanBee }, rarities: { [string]: string? }): { string }
	const counts = count_types(bees)
	const targets = { HIVE_MYTHIC }

	for name, amount in quotas do
		if rarities[name] == "Mythic" and (counts[name] or 0) < (amount or 0) then
			table.insert(targets, name)
		end
	end

	table.sort(targets)
	return targets
end

--chance of a jelly to be gifted
const GIFTED_ODDS = 0.004
--above this, favorite treats and star treats are the better way
const MAX_GIFTED_JELLY = 11000

--- Helpers that still need a gifted version and the jelly one of them takes on average.
--- Returns nothing when only bees are left that are too rare to roll gifted.
function Plan.GetGiftedTargets(bees: { PlanBee }, rarities: { [string]: string? }): ({ string }, number)
	const gifted: { [string]: number } = {}
	for _, bee in bees do
		if bee.Gifted then
			gifted[bee.Type] = (gifted[bee.Type] or 0) + 1
		end
	end

	const targets: { string } = {}
	local odds = 0
	for name, amount in quotas do
		const chance = JELLY_ODDS[rarities[name] or ""]
		if chance and (gifted[name] or 0) < (amount or 0) then
			table.insert(targets, name)
			odds += chance * GIFTED_ODDS
		end
	end

	const jelly = if odds > 0 then math.ceil(1 / odds) else math.huge
	if jelly > MAX_GIFTED_JELLY then
		return {}, math.huge
	end

	table.sort(targets)
	return targets, jelly
end

--- Bee to roll over for a gifted helper, a spare one or the ungifted helper itself
function Plan.GetGiftedSlot(bees: { PlanBee }, targets: { string }, mode: PlanSpareMode): PlanBee?
	const spare = Plan.GetSpareBees(bees, mode)[1]
	if spare and spare.Rarity ~= "Mythic" then
		return spare
	end

	for _, bee in bees do
		if table.find(targets, bee.Type) and not is_protected(bee) then
			return bee
		end
	end
	return nil
end

Plan.TADPOLES_FOR_SUPPORT = 7
Plan.SUPPORT_LEVEL = 15
--a wanted mythic costs about 50b in royal jelly while fuzzy and buoyant bees are missing, 150b after that
const ROLL_BEFORE_COST = 50e9
const ROLL_FULL_COST = 150e9

--enough for a round of rolling
const ROLL_IDLE_HONEY = 5e9

--- "Focus" when honey is better spent on rolling tadpoles than on the next purchase,
--- "Idle" when there's honey left that nothing in the plan can use yet
function Plan.ShouldRollMythics(
	bees: { PlanBee },
	slots: number,
	has_mask: boolean,
	goal: PlanOffer?,
	idle_honey: number,
	mode: PlanSpareMode,
	gifted_left: boolean?
): ("Focus" | "Idle")?
	if slots < Plan.SLOTS_BEFORE_GEAR or #Plan.GetSpareBees(bees, mode) == 0 and not gifted_left then
		return nil
	end

	const idle: "Idle"? = if idle_honey >= ROLL_IDLE_HONEY then "Idle" else nil
	if not has_mask then
		return idle
	elseif not goal then
		return "Focus"
	end

	const tadpoles = count_types(bees)[HIVE_MYTHIC] or 0
	const worth_it = if tadpoles < Plan.TADPOLES_FOR_SUPPORT then ROLL_BEFORE_COST else ROLL_FULL_COST
	return if goal.Total > worth_it then "Focus" else idle
end

--- Honey for the next part of the hive, slots first and jelly for the missing tadpoles after that
function Plan.GetHiveCost(bees: { PlanBee }, slot_cost: number): number
	if slot_cost > 0 then
		return slot_cost
	end
	const tadpoles = count_types(bees)[HIVE_MYTHIC] or 0
	return math.max(0, Plan.TADPOLES_FOR_SUPPORT - tadpoles) * ROLL_BEFORE_COST
end

const GIFT_RANK: { [string]: number? } = { Event = 1, Rare = 2, Epic = 3, Legendary = 4, Mythic = 5 }

--- Planned bees that aren't gifted yet, most useful first.
--- One of every type comes first because the hive bonus only counts once, tadpoles need it for baby love.
function Plan.GetGiftOrder(bees: { PlanBee }): { PlanBee }
	const has_gifted: { [string]: boolean? } = {}
	const counts: { [string]: number } = {}
	const left: { PlanBee } = {}

	for _, bee in bees do
		if bee.Gifted then
			has_gifted[bee.Type] = true
			counts[bee.Type] = (counts[bee.Type] or 0) + 1
		elseif is_planned(bee.Type) then
			table.insert(left, bee)
		end
	end

	table.sort(left, function(a: PlanBee, b: PlanBee)
		if a.Level ~= b.Level then
			return a.Level > b.Level
		elseif a.Y ~= b.Y then
			return a.Y < b.Y
		end
		return a.X < b.X
	end)

	const ranks: { [PlanBee]: number } = {}
	const order: { PlanBee } = {}

	for _, bee in left do
		const count = (counts[bee.Type] or 0) + 1
		const quota = quotas[bee.Type]
		--more of a helper than planned gets replaced later
		if quota and count > quota then
			continue
		end
		counts[bee.Type] = count

		local rank = (GIFT_RANK[bee.Rarity] or 5) * 10
		if bee.Type == HIVE_MYTHIC then
			rank += 5
		end

		if has_gifted[bee.Type] then
			rank += 100
		elseif bee.Type == HIVE_MYTHIC or bee.Type == "Stubborn" or bee.Type == "Music" then
			rank = 0
		end

		has_gifted[bee.Type] = true
		ranks[bee] = rank
		table.insert(order, bee)
	end

	const index: { [PlanBee]: number } = {}
	for i, bee in order do
		index[bee] = i
	end

	table.sort(order, function(a: PlanBee, b: PlanBee)
		if ranks[a] ~= ranks[b] then
			return ranks[a] < ranks[b]
		end
		return index[a] < index[b]
	end)

	return order
end

export type PlanFeed = {
	Bee: PlanBee,
	Item: string,
	Amount: number,
}

Plan.GIFT_BATCH = 500
const GINGERBREAD = { "AgedGingerbreadBear", "GingerbreadBear" }
const GINGERBREAD_BATCH = 10

--- Next treats to feed until a bee is gifted. `spare` is what the plan doesn't need.
function Plan.GetGift(bees: { PlanBee }, spare: { [string]: number? }): PlanFeed?
	const order = Plan.GetGiftOrder(bees)

	--star treats always work, so they go to the bees that are hard to gift
	if (spare.StarTreat or 0) >= 1 then
		for _, bee in order do
			if bee.Rarity == "Mythic" or not bee.Favorite then
				return { Bee = bee, Item = "StarTreat", Amount = 1 }
			end
		end
		if order[1] then
			return { Bee = order[1], Item = "StarTreat", Amount = 1 }
		end
	end

	for _, bee in order do
		--event bees have no favorite treat, gingerbread works on everything
		if not bee.Favorite or bee.Rarity == "Mythic" then
			for _, item in GINGERBREAD do
				const amount = spare[item] or 0
				if amount >= GINGERBREAD_BATCH then
					return { Bee = bee, Item = item, Amount = amount }
				end
			end
		end

		const favorite = bee.Favorite
		const amount = if favorite then spare[favorite] or 0 else 0
		if favorite and amount >= Plan.GIFT_BATCH then
			return { Bee = bee, Item = favorite, Amount = amount }
		end
	end

	return nil
end

--- Treat that the most important ungifted helper is waiting for, blueberries come from the normal fields
function Plan.GetWantedTreat(bees: { PlanBee }): string?
	for _, bee in Plan.GetGiftOrder(bees) do
		if bee.Favorite and bee.Favorite ~= "Blueberry" and bee.Rarity ~= "Mythic" then
			return bee.Favorite
		end
	end
	return nil
end

const ANY_EVENT = { "Ability Rate", "Energy" }

--mutations worth keeping, from a 2026 tadpole alt guide
const wanted_mutations: { [string]: { string }? } = {
	Tadpole = { "Movespeed", "Ability Rate", "Energy" },
	Fuzzy = { "Movespeed", "Ability Rate", "Energy" },
	Hasty = { "Movespeed", "Ability Rate" },
	Rage = { "Movespeed", "Ability Rate" },
	Ninja = { "Movespeed", "Ability Rate" },
	Shocked = { "Movespeed", "Ability Rate" },
	--needed for hyper pop
	Stubborn = { "Energy" },
	Bucko = { "Ability Rate", "Energy" },
	Buoyant = { "Ability Rate", "Energy" },
	Bumble = { "Ability Rate", "Energy" },
	Music = { "Energy", "Ability Rate" },
}

const function has_wanted_mutation(bee: PlanBee): boolean
	for _, name in wanted_mutations[bee.Type] or ANY_EVENT do
		if bee.Mutations[name] then
			return true
		end
	end
	return false
end

--- Next bee to mutate. Combos come first, then bees without a mutation, then bad mutations.
--- Mutating replaces the old mutation, so a bee with a good one is never returned.
function Plan.GetMutationTarget(bees: { PlanBee }): (PlanBee?, string?)
	const reserved: { [PlanBee]: boolean? } = {}

	for _, combo in Plan.Combos do
		const mutation = combo.Mutation
		if not mutation then
			continue
		end

		for _, slot in combo.Slots do
			local done: PlanBee?
			local best: PlanBee?

			for _, bee in bees do
				if bee.Type ~= slot.Type or slot.Gifted and not bee.Gifted or reserved[bee] then
					continue
				end

				if bee.Mutations[mutation] then
					done = bee
					break
				elseif
					not best
					--keep a good mutation when another bee can do it
					or has_wanted_mutation(best) and not has_wanted_mutation(bee)
					or has_wanted_mutation(best) == has_wanted_mutation(bee) and bee.Level > best.Level
				then
					best = bee
				end
			end

			if done then
				reserved[done] = true
			elseif best and not has_wanted_mutation(best) then
				return best, mutation
			end
		end
	end

	const function find(allowed: (PlanBee) -> boolean): PlanBee?
		local best: PlanBee?
		for _, bee in bees do
			if
				is_planned(bee.Type)
				and not reserved[bee]
				and allowed(bee)
				and (not best or bee.Gifted and not best.Gifted or bee.Gifted == best.Gifted and bee.Level > best.Level)
			then
				best = bee
			end
		end
		return best
	end

	const empty = find(function(bee)
		return next(bee.Mutations) == nil
	end)
	if empty then
		return empty, nil
	end

	return find(function(bee)
		return not has_wanted_mutation(bee)
	end), nil
end

--names as the game stores them, best bee first
const beequip_bees: { { read Name: string, read Bees: { string } } } = {
	{ Name = "Festive Wreath", Bees = { "Festive" } },
	{ Name = "Snowglobe", Bees = { "Bucko", "Bumble" } },
	{ Name = "Peppermint Antennas", Bees = { "Shocked" } },
	{ Name = "Paperclip", Bees = { "Hasty", "Shocked" } },
	{ Name = "Bead Lizard", Bees = { "Stubborn" } },
	{ Name = "Poinsettia", Bees = { "Tadpole" } },
	{ Name = "Smiley Sticker", Bees = { "Tadpole" } },
	{ Name = "Bubble Light", Bees = { "Tadpole" } },
}
Plan.BeequipBees = beequip_bees

export type PlanBeequip = {
	Name: string,
	Quality: number,
	--index in the beequip case
	Index: number,
}

--- Beequip to put on and the bee for it. `equipped` counts what is already worn.
function Plan.GetBeequip(
	bees: { PlanBee },
	case: { PlanBeequip },
	equipped: { [string]: number? },
	limits: { [string]: number? },
	can_equip: (PlanBeequip, PlanBee) -> boolean
): (PlanBeequip?, PlanBee?)
	for _, wanted in beequip_bees do
		if (equipped[wanted.Name] or 0) >= (limits[wanted.Name] or 1) then
			continue
		end

		local best: PlanBeequip?
		for _, beequip in case do
			if beequip.Name == wanted.Name and (not best or beequip.Quality > best.Quality) then
				best = beequip
			end
		end

		if not best then
			continue
		end

		for _, name in wanted.Bees do
			for _, bee in bees do
				if bee.Type == name and not bee.Beequip and can_equip(best, bee) then
					return best, bee
				end
			end
		end
	end

	return nil, nil
end

--- What the offers still use up of items that can't be crafted, including what is already owned
function Plan.GetReserved(
	costs: { { PlanItem } },
	owned: { [string]: number? },
	recipes: { [string]: PlanRecipe? }
): { [string]: number }
	const crafted: { [string]: number? } = {}
	for name, amount in owned do
		const recipe = recipes[name]
		if recipe and not recipe.Locked then
			crafted[name] = amount
		end
	end

	const items: { PlanItem } = {}
	for _, cost in costs do
		table.move(cost, 1, #cost, #items + 1, items)
	end
	return Plan.GetNeeds(items, crafted, recipes).Raw
end

--donated every hour when nothing else needs them
const DONATION_ITEMS = { "SunflowerSeed", "Pineapple", "Strawberry", "Blueberry", "Treat" }
const DONATION_MIN = 2000
const DONATION_MAX = 500

--- Treats that no ungifted bee is waiting for, `spare` is what the plan doesn't need
function Plan.GetDonation(bees: { PlanBee }, spare: { [string]: number? }): (string?, number)
	const liked: { [string]: boolean? } = {}
	for _, bee in Plan.GetGiftOrder(bees) do
		if bee.Favorite then
			liked[bee.Favorite] = true
		end
	end

	local best: string?
	local most = 0
	for _, item in DONATION_ITEMS do
		const amount = spare[item] or 0
		if not liked[item] and amount >= DONATION_MIN and amount > most then
			best, most = item, amount
		end
	end

	return best, if best then math.min(DONATION_MAX, most // 10) else 0
end

--- Missing bees that royal jelly can realistically give and the jelly to have ready before rolling
function Plan.GetJellyTargets(bees: { PlanBee }, rarities: { [string]: string? }): ({ [string]: boolean? }, number)
	const counts = count_types(bees)
	const targets: { [string]: boolean? } = {}
	local odds = 0

	for name, amount in quotas do
		const chance = JELLY_ODDS[rarities[name] or ""]
		if chance and (counts[name] or 0) < (amount or 0) then
			targets[name] = true
			odds += chance
		end
	end

	return targets, if odds > 0 then math.ceil(1.5 / odds) else math.huge
end

--- First empty unlocked slot that touches a bee, slots unlock left to right and bottom to top
function Plan.GetEmptySlot(bees: { PlanBee }, unlocked: number): (number?, number?)
	const taken: { [number]: boolean? } = {}
	for _, bee in bees do
		taken[(bee.Y - 1) * 5 + bee.X] = true
	end

	for i = 1, math.min(unlocked, Plan.SLOTS_MAX) do
		const x, y = (i - 1) % 5 + 1, (i - 1) // 5 + 1
		if taken[i] then
			continue
		end

		if y == 1 or taken[i - 5] or taken[i + 5] then
			return x, y
		end
	end

	return nil, nil
end

export type PlanCombo = {
	read Name: string,
	read Mutation: string?,
	read Slots: { { read Type: string, read Gifted: boolean?, read DX: number, read DH: number } },
}

--offsets are in half rows, the same way the game measures combos
const combos: { PlanCombo } = {
	{
		Name = "Hyper Pop",
		Mutation = "Energy",
		Slots = {
			{ Type = "Tadpole", Gifted = true, DX = 0, DH = 0 },
			{ Type = "Stubborn", Gifted = true, DX = 0, DH = 2 },
			{ Type = "Music", Gifted = true, DX = 1, DH = -1 },
		},
	},
	{
		Name = "Emboldening Song",
		Slots = {
			{ Type = "Buoyant", DX = 0, DH = 0 },
			{ Type = "Bumble", DX = 0, DH = 2 },
			{ Type = "Music", DX = 1, DH = -1 },
		},
	},
}
Plan.Combos = combos

const function get_height(x: number, y: number): number
	return if x % 2 == 0 then y * 2 + 1 else y * 2
end

const function get_row(x: number, height: number): number?
	const row = (if x % 2 == 0 then height - 1 else height) / 2
	return if row % 1 == 0 then row else nil
end

export type PlanSwap = {
	Combo: string,
	FromX: number,
	FromY: number,
	ToX: number,
	ToY: number,
}

--- Next swap that brings a combo closer, combos earlier in the list keep their bees
function Plan.GetComboSwap(bees: { PlanBee }): PlanSwap?
	const grid: { [number]: PlanBee? } = {}
	for _, bee in bees do
		grid[bee.X * 100 + bee.Y] = bee
	end

	const used: { [PlanBee]: boolean? } = {}

	for _, combo in combos do
		const function fits(bee: PlanBee, slot: { read Type: string, read Gifted: boolean? }): boolean
			return bee.Type == slot.Type
				and not used[bee]
				and (not slot.Gifted or bee.Gifted)
				and (not combo.Mutation or bee.Mutations[combo.Mutation] == true)
		end

		--one bee per slot has to exist before anything is moved
		local possible = true
		for _, slot in combo.Slots do
			local found = false
			for _, bee in bees do
				if fits(bee, slot) then
					found = true
					break
				end
			end
			possible = possible and found
		end

		if not possible then
			continue
		end

		local best: { PlanBee }?
		local best_correct = -1

		for x = 1, 5 do
			for y = 1, 10 do
				const cells: { PlanBee } = {}
				local correct = 0

				for i, slot in combo.Slots do
					const cell_x = x + slot.DX
					const cell_y = get_row(cell_x, get_height(x, y) + slot.DH)
					const bee = if cell_y and cell_x <= 5 then grid[cell_x * 100 + cell_y] else nil

					if not bee or used[bee] then
						break
					end

					cells[i] = bee
					if fits(bee, slot) then
						correct += 1
					end
				end

				if #cells == #combo.Slots and correct > best_correct then
					best, best_correct = cells, correct
				end
			end
		end

		if not best then
			continue
		end

		for i, slot in combo.Slots do
			const cell = best[i]
			if fits(cell, slot) then
				used[cell] = true
				continue
			end

			for _, bee in bees do
				if fits(bee, slot) and table.find(best, bee) == nil then
					return { Combo = combo.Name, FromX = bee.X, FromY = bee.Y, ToX = cell.X, ToY = cell.Y }
				end
			end

			--the bee is already in the shape but in the wrong place
			for _, bee in best do
				if fits(bee, slot) then
					return { Combo = combo.Name, FromX = bee.X, FromY = bee.Y, ToX = cell.X, ToY = cell.Y }
				end
			end
		end
	end

	return nil
end

--average bee level to start with, deaths raise it for this account
const BOSS_LEVELS: { [string]: number? } = {
	vicious = 4,
	king_beetle = 10,
	mondo = 10,
	snowbear = 10,
	tunnel_bear = 12,
	windy = 13,
	crab = 15,
}
--a level below the mob only hits half of the time, two below a quarter
const MOB_LEVELS: { [string]: number? } = {
	ladybug = 1,
	beetle = 1,
	spider = 3,
	mantis = 4,
	scorpion = 5,
	werewolf = 6,
}
const BOSS_BEES = 25

--- `learned` are levels from fights that were lost
function Plan.CanFight(id: string, level: number, bees: number, learned: { [string]: number? }): boolean
	const boss = BOSS_LEVELS[id]
	if boss and bees < BOSS_BEES then
		return false
	end
	return level >= math.max(boss or MOB_LEVELS[id] or 1, learned[id] or 0)
end

const ANT_LEVEL = 10
const MAX_ANT_PASSES = 10

--- The amulet gets better with the score, so passes are kept until the hive can get a good one.
--- A full stack is used anyway, otherwise the free ones are lost.
function Plan.ShouldDoAnts(level: number, passes: number, has_quest: boolean): boolean
	return has_quest or level >= ANT_LEVEL or passes >= MAX_ANT_PASSES
end

const STAR_TIERS: { { read Name: string, read Value: number } } = {
	{ Name = "Bronze", Value = 1.15 },
	{ Name = "Silver", Value = 1.25 },
	{ Name = "Gold", Value = 1.35 },
	{ Name = "Diamond", Value = 1.5 },
	{ Name = "Supreme", Value = 1.9 },
}
Plan.StarTiers = STAR_TIERS

--- How much better a star amulet of one tier is, 0 is no amulet
function Plan.GetStarGain(from: number, to: number): number
	const old = if from > 0 then STAR_TIERS[from].Value else 1
	return STAR_TIERS[to].Value / old - 1
end

--- Level worth buying with treats. Up to 6 it costs next to nothing, after that bees level by themselves.
Plan.CHEAP_LEVEL = 6

export type PlanStage = "Early" | "Mid" | "Late" | "Support"

--- `mode` is the setting, Auto starts supporting when the hive can do it
function Plan.GetStage(bees: { PlanBee }, mode: string, has_main: boolean): PlanStage
	const counts = count_types(bees)
	const count = #bees
	local levels = 0

	for _, bee in bees do
		levels += bee.Level
	end

	const average = if count > 0 then levels / count else 0
	const ready = count >= 45 and average >= Plan.SUPPORT_LEVEL and (counts.Tadpole or 0) >= Plan.TADPOLES_FOR_SUPPORT

	if has_main and (mode == "Support" or mode == "Auto" and ready) then
		return "Support"
	elseif count < 25 then
		return "Early"
	elseif count < 45 or average < 12 then
		return "Mid"
	end

	return "Late"
end

return Plan
