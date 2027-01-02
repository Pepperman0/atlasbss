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

--What is bought, in order, and what is worn while supporting. Both come from the target.
export type PlanGear = {
	read Name: string,
	read Line: string?,
	read Special: boolean?,
}

local gear: { PlanGear } = {}
--gear the target has to own in the end
const must: { [string]: boolean? } = {}
Plan.Gear = gear
Plan.SupportGear = {} :: { string }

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

const BELT = "Petal Belt"

--- Accounts that have to own the belt use their first Spirit Petal for it, Tide Popper replaces their wand later. For
--- everyone else the wand pays for itself much sooner. Both need a petal and it can't be farmed.
function Plan.IsPetalSaved(owned: { [string]: boolean? }, petals: number): boolean
	return must[BELT] == true and petals < 2 and not owned[BELT] and not owned["Coconut Belt"]
end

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
		const wanted = not item.Special or must[item.Name]
		--gear that the target needs is bought even when something else of its kind counts as better
		const is_better = not rank or rank < i or must[item.Name]
		if wanted and is_better and not owned[item.Name] and not (skip and skip[item.Name]) then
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

--nothing is completely useless, the whole list gets bought in the end
const MIN_GAIN = 0.005

export type PlanIncome = {
	--honey in the bank and per hour
	Honey: number,
	Income: number,
	--levels of every bee
	Levels: { number },
	Owned: { [string]: boolean? },
}

--an item that nothing in the plan can get, a quest or an event has to give it
const UNKNOWN_HOURS = 240
const CRAFT_HOURS = 300 / 3600

--tickets finish these ten at a time, so they hardly block the blender
const QUICK_CRAFTS: { [string]: boolean? } = { Gumdrops = true, MoonCharm = true }

--- How long the blender is busy with everything an offer still misses
function Plan.GetCraftHours(offer: PlanOffer): number
	local hours = 0
	for _, craft in offer.Needs.Crafts do
		hours += craft.Amount * CRAFT_HOURS * (if QUICK_CRAFTS[craft.Type] then 0.1 else 1)
	end
	return hours
end

--- Hours of farming for everything an offer still misses, without what shops sell
function Plan.GetFarmHours(offer: PlanOffer, can_get: (string) -> boolean): number
	local hours = 0
	for name, amount in offer.Needs.Raw do
		if material_fields[name] and not can_get(name) then
			hours += amount / Plan.GetDefaultDrops(name)
		end
	end
	return hours
end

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

--gains are estimates, so something has to save a bit more time than it costs
const WORTH = 1.25

--- Takes out everything that would make the target later instead of sooner. `left` is the honey the target still
--- needs without it. Honey that is made faster saves `left * gain / (1 + gain)`, that has to be more than the price.
function Plan.KeepWorth(offers: { PlanOffer }, left: number, is_must: (PlanOffer) -> boolean): { PlanOffer }
	const order: { PlanOffer } = {}
	for _, offer in offers do
		const gain = math.max(offer.Gain or 0, MIN_GAIN)
		if is_must(offer) or left * gain / (1 + gain) > offer.Total * WORTH then
			table.insert(order, offer)
		end
	end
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
--three reports of a level 8 hive had 60 to 270, all fields together about 200
const DEFAULT_TREATS = 250

function Plan.GetDefaultDrops(name: string): number
	return DEFAULT_DROPS[name] or DEFAULT_TREATS
end

--- Field for the missing material that takes the longest.
--- `get_rate` is what a field really dropped per hour, nil when that isn't known yet. Between fields that drop the same
--- thing the honey from `get_honey` counts just as much, farming one never gives only the material.
function Plan.GetMaterialField(
	offer: PlanOffer,
	is_available: (string) -> boolean,
	get_rate: ((field: string, item: string) -> number?)?,
	get_honey: ((field: string) -> number?)?
): (string?, string?)
	local best: string?
	local best_field: string?
	local longest = 0

	for name, amount in offer.Needs.Raw do
		const default = DEFAULT_DROPS[name] or DEFAULT_TREATS
		local field: string?
		local rate, most = 0, 0

		--a field without a measurement counts as much as the best one
		local top = 0
		for _, candidate in material_fields[name] or {} do
			top = math.max(top, if get_honey then get_honey(candidate) or 0 else 0)
		end

		for _, candidate in material_fields[name] or {} do
			--unknown fields count as average, so every field gets tried before one is settled on
			const known = if get_rate then get_rate(candidate, name) else nil
			const made = if get_honey and top > 0 then (get_honey(candidate) or top) / top else 1
			const value = (known or default) * made
			if is_available(candidate) and value > most then
				field, rate, most = candidate, known or default, value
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

export type PlanQuest = {
	--the same number for every task of one quest
	Id: string,
	--honey the whole reward is worth
	Value: number,
	--one field, some fields, or every field of a color
	Field: string?,
	Fields: { string }?,
	Color: string?,
	--hours of farming this task still takes in the right field
	Hours: number,
}

--What quest rewards are worth in honey: the jelly or tickets they would cost otherwise. Only the jelly and ticket
--prices are from the game files, the rest is worked out from recipes or a guess.
const ITEM_VALUES: { [string]: number? } = {
	RoyalJelly = 1e6,
	Ticket = 5e6,
	StarJelly = 175e6,
	Glitter = 25e6,
	MoonCharm = 1e6,
	MagicBean = 5e6,
	BlueExtract = 12e6,
	RedExtract = 12e6,
	Enzymes = 12e6,
	Oil = 12e6,
	Glue = 30e6,
	Gumdrops = 50e3,
	TropicalDrink = 60e6,
	SoftWax = 40e6,
	HardWax = 200e6,
	CausticWax = 5e9,
	SwirledWax = 4e9,
	PurplePotion = 200e6,
	SuperSmoothie = 1.5e9,
	Mythic = 25e9,
	Star = 25e9,
	StarTreat = 5e9,
	AtomicTreat = 500e6,
	GiftedDiamond = 2e9,
	Diamond = 2e9,
	GiftedGold = 300e6,
	GiftedSilver = 200e6,
	Gold = 40e6,
	Silver = 15e6,
	SpiritPetal = 10e9,
	Translator = 500e6,
	FieldDice = 25e6,
	SmoothDice = 100e6,
	LoadedDice = 500e6,
	Treat = 1e4,
	Blueberry = 2e4,
	Strawberry = 2e4,
	Pineapple = 2e4,
	SunflowerSeed = 2e4,
	Stinger = 3e6,
	JellyBeans = 2e6,
	CloudVial = 5e6,
	AntPass = 10e6,
	Neonberry = 1e6,
	Bitterberry = 0.5e6,
	ComfortingVial = 500e6,
	MotivatingVial = 500e6,
	SatisfyingVial = 500e6,
	RefreshingVial = 500e6,
	InvigoratingVial = 500e6,
}
--a small account can't use a mythic egg for the honey it's worth later, so no reward counts for more than this
const MAX_REWARD_HOURS = 24

--- Honey that one reward is worth to an account with this income
function Plan.GetRewardValue(name: string, amount: number, income: number): number
	if name == "Honey" then
		return amount
	end
	return math.min((ITEM_VALUES[name] or 0) * amount, income * MAX_REWARD_HOURS)
end

export type PlanBoost = {
	--in the inventory, and the name that the server knows it by
	read Item: string,
	read Name: string,
	read Seconds: number,
	--how much more honey it makes while it lasts
	read Gain: number,
	--always kept, quests ask for these
	read Keep: number,
	--only adds pollen of this color
	read Color: string?,
	--picks fields by itself, useless while a good field is boosted already
	read Random: boolean?,
}

--Seconds and the bonuses are from the game files. What they add up to in honey is worked out from those, dice count
--for the chance that one of the blue fields gets it.
const BOOSTS: { PlanBoost } = {
	{ Item = "SuperSmoothie", Name = "Super Smoothie", Seconds = 1200, Gain = 1.2, Keep = 0 },
	{ Item = "PurplePotion", Name = "Purple Potion", Seconds = 900, Gain = 0.7, Keep = 0 },
	{ Item = "Glitter", Name = "Glitter", Seconds = 905, Gain = 0.45, Keep = 3 },
	{ Item = "LoadedDice", Name = "Loaded Dice", Seconds = 900, Gain = 0.5, Keep = 1, Random = true },
	{ Item = "BlueExtract", Name = "Blue Extract", Seconds = 600, Gain = 0.2, Keep = 5, Color = "Blue" },
	{ Item = "RedExtract", Name = "Red Extract", Seconds = 600, Gain = 0.2, Keep = 5, Color = "Red" },
	--also +10% instant conversion and +5% critical chance
	{ Item = "TropicalDrink", Name = "Tropical Drink", Seconds = 600, Gain = 0.25, Keep = 5, Color = "White" },
	{ Item = "SmoothDice", Name = "Smooth Dice", Seconds = 900, Gain = 0.3, Keep = 10, Random = true },
	{ Item = "Enzymes", Name = "Enzymes", Seconds = 600, Gain = 0.1, Keep = 5 },
	{ Item = "Glue", Name = "Glue", Seconds = 600, Gain = 0.1, Keep = 5 },
	{ Item = "FieldDice", Name = "Field Dice", Seconds = 900, Gain = 0.08, Keep = 30, Random = true },
}
Plan.Boosts = BOOSTS
--the gains are estimates
const BOOST_MARGIN = 1.5

--- Item that is worth more in the field right now than it costs
function Plan.GetBoost(
	spare: { [string]: number? },
	income: number,
	is_boosted: boolean,
	is_ready: (PlanBoost) -> boolean,
	color: string?
): PlanBoost?
	for _, boost in BOOSTS do
		const price = ITEM_VALUES[boost.Item] or math.huge
		if
			(spare[boost.Item] or 0) > boost.Keep
			and not (boost.Random and is_boosted)
			and (not boost.Color or boost.Color == color)
			and boost.Gain * income * boost.Seconds / 3600 > price * BOOST_MARGIN
			and is_ready(boost)
		then
			return boost
		end
	end
	return nil
end

--what the blender makes when nothing else needs it
const BOOST_STOCK: { [string]: number } = { Glitter = 6, BlueExtract = 12, RedExtract = 12, Enzymes = 9 }

--- Boosts to craft while the blender would be empty, nil when they aren't worth their jelly yet
function Plan.GetBoostCrafts(income: number, color: string?): { PlanItem }?
	const items: { PlanItem } = {}
	for _, boost in BOOSTS do
		const stock = BOOST_STOCK[boost.Item]
		const price = ITEM_VALUES[boost.Item] or math.huge
		const fits = not boost.Color or boost.Color == color
		if stock and fits and boost.Gain * income * boost.Seconds / 3600 > price * BOOST_MARGIN then
			table.insert(items, { Type = boost.Item, Amount = stock + boost.Keep })
		end
	end
	return if #items > 0 then items else nil
end

--a full bag takes about this long at the hive, with the way there and back. The walk to the machine is taken off.
const CONVERTER_SECONDS = 40

--- True when the time a ticket converter saves makes more honey than its tickets are worth. In the end every ticket goes
--- into mythic eggs, `egg_price` is what one costs.
function Plan.IsConverterWorth(tickets: number, income: number, egg_price: number?): boolean
	const egg = if egg_price and egg_price > 0 then (ITEM_VALUES.Mythic or 0) / egg_price else 0
	const ticket = math.max(ITEM_VALUES.Ticket or 0, egg)
	return income * CONVERTER_SECONDS / 3600 > tickets * ticket * BOOST_MARGIN
end

--- Honey for the next quest of Bucko Bee or Riley Bee, from the game files. It grows with every quest.
function Plan.GetPoolHoney(done: number): number
	if done % 100 == 0 then
		return 25e6 * done
	elseif done % 5 == 0 then
		return math.floor(done ^ 0.95) * 2.5e6
	end
	return math.floor(done ^ 0.9) * 1e6
end

--part of the pollen in a field that has its color
const OWN_COLOR, OTHER_COLOR = 0.75, 0.12

--going to another field and back again, with the time until everything is going there
Plan.TRIP_HOURS = 50 / 3600
--nothing is planned further ahead than this, boosts and quests change all the time
const MAX_VISIT = 0.5

--- Honey an hour that going to a field is worth, with the quests it finishes on the side and the trip. `honey` is what it
--- makes by itself. `hours` are all hours a quest still takes, a reward only counts for the part that is done here.
--- `trip` is 0 for the field the bees are already in. Without the trip a quest for a few seconds looks better than
--- everything else. `speed` is how much faster a boost makes it.
function Plan.GetFieldValue(
	field: string,
	color: string,
	honey: number,
	quests: { PlanQuest },
	hours: { [string]: number? },
	trip: number,
	speed: number
): number
	const parts: { { Rate: number, Hours: number } } = {}
	for _, quest in quests do
		local share = 0
		if quest.Field then
			share = if quest.Field == field then 1 else 0
		elseif quest.Fields then
			share = if table.find(quest.Fields, field) then 1 else 0
		elseif quest.Color == "Any" then
			share = 1
		elseif quest.Color then
			share = if quest.Color == color then 1 else OTHER_COLOR / OWN_COLOR
		end

		if share > 0 and quest.Hours > 0 then
			--work on two tasks of the same quest at once counts twice, both have to be done anyway
			const total = math.max(hours[quest.Id] or quest.Hours, quest.Hours)
			table.insert(parts, { Rate = quest.Value * share * speed / total, Hours = quest.Hours / (share * speed) })
		end
	end

	--leaving is best right after a task is done, or at the end
	const function get_value(stay: number): number
		local made = honey * speed * stay
		for _, part in parts do
			made += part.Rate * math.min(stay, part.Hours)
		end
		return made / (stay + trip)
	end
	local best = get_value(MAX_VISIT)
	for _, part in parts do
		if part.Hours < MAX_VISIT then
			best = math.max(best, get_value(part.Hours))
		end
	end
	return best
end

--- True when the goal's materials have to be farmed: its honey is half there, or will be there long before them
function Plan.IsFarmingNeeded(offer: PlanOffer, honey: number, income: number, farm_hours: number): boolean
	return honey >= offer.Honey * 0.5 or farm_hours > math.max(0, offer.Total - honey) / math.max(income, 1)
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
const PLANTER_ITEMS: { [string]: number } = {
	--roughly what a planter gives in a day, a guess. What takes longest to get is grown first.
	Glue = 8,
	Enzymes = 12,
	Oil = 12,
	BlueExtract = 12,
	RedExtract = 12,
	Neonberry = 10,
	Bitterberry = 60,
	SoftWax = 10,
	Gumdrops = 200,
	Stinger = 15,
}

--- Item one planter should grow for
function Plan.GetPlanterItem(
	missing: { [string]: number? },
	spare: { [string]: number? },
	wants_mutation: boolean
): string?
	local best: string?
	local most = 0
	for item, daily in PLANTER_ITEMS do
		const days = (missing[item] or 0) / daily
		if days > most or days == most and best and item < best then
			best, most = item, days
		end
	end
	if best then
		return best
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
	--the player wants to keep it
	Locked: boolean?,
	--treat with a chance to gift it, event bees don't have one
	Favorite: string?,
	--came out of a roll that ran out of jelly, so it was never meant to stay
	Leftover: boolean?,
}

const RARITY_RANK: { [string]: number? } = { Common = 1, Rare = 2, Epic = 3, Legendary = 4, Mythic = 5, Event = 6 }

export type PlanPhase = "Growth" | "Final"

export type PlanTarget = {
	read GiftLimits: { [string]: number? }?,
	read Final: { [string]: number? },
	read Filler: string?,
	read Fillers: number,
	read Growth: { [string]: number? },
	read Combos: { PlanCombo },
	read GrowthCombos: { PlanCombo },
	read Slots: number,
	read SlotsMax: number,
	read Level: number,
	read TopLevels: { [string]: number? }?,
	read Core: string?,
	read SupportGear: { string },
	read Skip: { [string]: boolean? },
	read Must: { string },
	read Supports: boolean,
}

local target: PlanTarget?
--the bee that fills every slot nothing else needs
local filler: string? = nil
--the bee that makes the account useful, the filler for most targets
local core: string? = nil
--the growth hive had nothing left to replace, a new helper must not turn the final one back
local out_of_spares = false
--the hive of the current phase, other files keep a reference to this table
const quotas: { [string]: number? } = {}
local phase: PlanPhase = "Growth"

const function load_phase(wanted: PlanPhase)
	phase = wanted
	table.clear(quotas)
	if not target then
		return
	end

	for name, amount in if wanted == "Growth" then target.Growth else target.Final do
		quotas[name] = amount
	end
	Plan.Combos = if wanted == "Growth" then target.GrowthCombos else target.Combos
end

--- Everything after this plans for another account. Bees that are already there stay as long as they're useful.
--gifted bees can't be replaced, so a hive that changes its color later only gifts what it keeps
local gift_limits: { [string]: number? }?

function Plan.SetTarget(new: PlanTarget, all_gear: { read [number]: PlanGear })
	target = new
	filler = new.Filler
	core = new.Core or new.Filler
	gift_limits = new.GiftLimits
	out_of_spares = false
	Plan.SLOTS_BEFORE_GEAR = new.Slots
	Plan.SLOTS_MAX = new.SlotsMax
	Plan.SUPPORT_LEVEL = new.Level
	Plan.FILLERS = new.Fillers
	Plan.SupportGear = new.SupportGear

	table.clear(must)
	for _, name in new.Must do
		must[name] = true
	end

	table.clear(gear)
	for _, item in all_gear do
		if not new.Skip[item.Name] then
			table.insert(gear, item)
		end
	end
	load_phase("Growth")
end

function Plan.GetFiller(): string?
	return filler
end

--- Level that one type should still get while the others already have enough, nil when there is none
function Plan.GetTopLevel(levels: { [string]: number }): (string?, number?)
	const top: { [string]: number? } = (if target then target.TopLevels else nil) or {}
	for name, level in top do
		if (levels[name] or math.huge) < (level or 0) then
			return name, level
		end
	end
	return nil, nil
end

function Plan.GetPhase(): PlanPhase
	return phase
end

Plan.Quotas = quotas
--bees that an open quest needs right now, they're only borrowed
Plan.QuestBees = {} :: { [string]: number? }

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
const PLANNED_EVENTS: { [string]: boolean? } = { Festive = true, Bear = true, Digital = true, Puppy = true }
--tabby gets stronger the longer it's in the hive, so it's always the first
const FIRST_EVENTS = { "Tabby", "Photon", "Cobalt", "Crimson", "Festive" }
--free for stingers, better than the plain bees of a young hive
const STINGER_BEE = "Vicious"

const function is_planned(name: string): boolean
	return name == filler
		or quotas[name] ~= nil
		or target ~= nil and target.Final[name] ~= nil
		or PLANNED_EVENTS[name] == true
		or phase == "Growth" and (table.find(FIRST_EVENTS, name) ~= nil or name == STINGER_BEE)
end

Plan.IsPlanned = is_planned

--- Bees of a combo that the finished hive should have
const function is_in_combo(name: string): boolean
	const current = target
	for _, combo in if current then current.Combos else {} do
		for _, slot in combo.Slots do
			if slot.Type == name then
				return true
			end
		end
	end
	return false
end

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

--- True while the hive is still better with a Vicious Bee than without one
function Plan.WantsStingerBee(bees: { PlanBee }): boolean
	for _, bee in bees do
		if bee.Type == STINGER_BEE then
			return false
		end
	end
	return phase == "Growth"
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

--a blue hive that turns red has to give up its blue mythic bees, only when the player allowed it
local replace_mythics = false

function Plan.SetReplaceMythics(allowed: boolean)
	replace_mythics = allowed
end

function Plan.CanReplaceMythics(): boolean
	return replace_mythics
end

const function is_special(bee: PlanBee): boolean
	return bee.Gifted or bee.Beequip or next(bee.Mutations) ~= nil
end

const function is_changed(bee: PlanBee): boolean
	return not bee.Leftover and is_special(bee)
end

const function is_protected(bee: PlanBee): boolean
	return bee.Locked == true or is_changed(bee) or (RARITY_RANK[bee.Rarity] or 6) >= 5
end

--"Duplicates" keeps one bee of every type, "Mythic" only keeps bees of the plan,
--"Everything" also gives up gifted, mutated and event bees outside of the plan
export type PlanSpareMode = "Duplicates" | "Mythic" | "Everything"

--- Bees that can be replaced, worst first. Mythic bees never are, every one of them costs billions.
--- Bees that are borrowed for a quest count as spare only with `borrowed`.
function Plan.GetSpareBees(bees: { PlanBee }, mode: PlanSpareMode?, borrowed: boolean?): { PlanBee }
	const quest_bees: { [string]: number? } = if borrowed then {} else Plan.QuestBees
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
			const keep = math.max(quotas[bee.Type] or 0, quest_bees[bee.Type] or 0, least)
			if not taken[bee] and not bee.Locked and counts[bee.Type] > keep and allowed(bee) then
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
				and bee.Rarity ~= "Mythic"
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
			return bee.Rarity ~= "Mythic" and not is_planned(bee.Type) and not is_in_combo(bee.Type)
		end)
		--more than the hive has a place for, even when they're gifted
		take(0, function(bee)
			return bee.Rarity ~= "Mythic" and quotas[bee.Type] ~= nil
		end)
	end

	--always the last ones, so a slot that already gave one up is rolled until it's done
	if replace_mythics and (mode == "Mythic" or mode == "Everything") then
		take(0, function(bee)
			return bee.Rarity == "Mythic" and bee.Type ~= filler and not is_special(bee)
		end)
	end

	return spare
end

--- Mythic bees the hive still wants
function Plan.GetMythicTargets(bees: { PlanBee }, rarities: { [string]: string? }): { string }
	const counts = count_types(bees)
	const targets: { string } = if filler then { filler } else {}

	const current = target
	for name, amount in if current then current.Final else quotas do
		if name ~= filler and rarities[name] == "Mythic" and (counts[name] or 0) < (amount or 0) then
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

--- Gifted types that are worth looking for until `needed` are known, and the jelly that takes on average.
--- A type counts for the star amulet forever, so the bee can be rolled over again right after.
--- Returns nothing when jelly can't find enough of them.
function Plan.GetDiscovery(
	known: { [string]: boolean? },
	count: number,
	needed: number,
	rarities: { [string]: string? }
): ({ string }, number)
	const targets: { string } = {}
	const chances: { number } = {}
	for name, rarity in rarities do
		const chance = JELLY_ODDS[rarity or ""]
		if chance and not known[name] then
			table.insert(targets, name)
			table.insert(chances, chance * GIFTED_ODDS)
		end
	end

	--star treats have to find the ones that jelly can't
	local missing = math.min(needed - count, #targets)
	if missing <= 0 then
		return {}, math.huge
	end

	--the common ones are found first, every one that's found makes the next one rarer
	table.sort(chances, function(a: number, b: number)
		return a > b
	end)
	local jelly = 0
	local left = 0
	for _, chance in chances do
		left += chance
	end
	for _, chance in chances do
		if missing <= 0 then
			break
		end
		jelly += 1 / left
		left -= chance
		missing -= 1
	end

	table.sort(targets)
	return targets, math.ceil(jelly)
end

--what one percent of a stat is worth next to one percent of pollen in the color of the hive
const STAT_WEIGHTS: { { read Text: string, read Weight: number } } = {
	{ Text = "Ability Rate", Weight = 4 },
	{ Text = "Critical Chance", Weight = 2 },
	{ Text = "Critical Power", Weight = 0.3 },
	{ Text = "Bee Gather", Weight = 0.5 },
	{ Text = "Pollen From Bee", Weight = 0.5 },
	{ Text = "Conver", Weight = 1.2 },
	{ Text = "Capacity", Weight = 0.5 },
	{ Text = "Attack", Weight = 0.2 },
	{ Text = "Loot Luck", Weight = 0.3 },
}
--white bees are in every hive, red and blue ones don't help each other
const COLOR_WEIGHTS: { [string]: { [string]: number } } = {
	Blue = { Blue = 1, Red = 0, White = 0.15 },
	Red = { Red = 1, Blue = 0, White = 0.15 },
	White = { White = 1, Blue = 0.1, Red = 0.1 },
}
const ANY_POLLEN = 1.3
const OTHER_STAT = 0.25
--a wanted passive is worth more than any set of stats, the second one a lot less
const PASSIVE_SCORES = { 1000, 120, 60 }
const OTHER_PASSIVE = 15

--- How good an amulet is for the target. `info` is the text the game shows for it.
function Plan.ScoreAmulet(info: string, passives: { string }, main_color: string?): number
	const colors = COLOR_WEIGHTS[main_color or "Blue"]
	local score = 0
	for line in string.gmatch(info, "[^\n]+") do
		const passive = string.match(line, "Passive: ([^%(]+)")
		if passive then
			const name = string.gsub(passive, "%s+$", "")
			const rank = table.find(passives, name)
			score += if rank then PASSIVE_SCORES[rank] or OTHER_PASSIVE else OTHER_PASSIVE
			continue
		end

		const multiplier = tonumber(string.match(line, "x(%d+%.?%d*)") or "")
		const bonus = tonumber(string.match(line, "%+(%d+%.?%d*)") or "")
		const value = if multiplier then (multiplier - 1) * 100 else bonus or 0

		local weight = if string.find(line, "Field", 1, true) or string.find(line, "Patch", 1, true)
			then OTHER_STAT
			elseif string.find(line, "Pollen", 1, true) then ANY_POLLEN
			else OTHER_STAT
		if weight ~= OTHER_STAT or not string.find(line, "Pollen", 1, true) then
			local color: number?
			for name, color_weight in colors do
				if string.find(line, `{name} Pollen`, 1, true) then
					color = color_weight
				end
			end
			for _, stat in if color then {} else STAT_WEIGHTS do
				if string.find(line, stat.Text, 1, true) then
					weight = stat.Weight
					break
				end
			end
			weight = color or weight
		end
		score += value * weight
	end
	return score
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

Plan.FILLERS = 7
Plan.SUPPORT_LEVEL = 12

--a jelly gives one of the six mythic bees this often
const MYTHIC_ODDS = 0.00004 / 6

--- Royal jelly for one wanted mythic bee on average
function Plan.GetMythicJelly(targets: number): number
	return 1 / (MYTHIC_ODDS * math.max(targets, 1))
end

--- Mythic bees that are still missing for a useful account, and for the whole hive
function Plan.GetMissingMythics(bees: { PlanBee }, rarities: { [string]: string? }): (number, number)
	const current, main = target, filler
	if not current or not main then
		return 0, 0
	end

	const counts = count_types(bees)
	local all, others = 0, 0
	for name, amount in current.Final do
		others += amount or 0
		if rarities[name] == "Mythic" then
			all += math.max(0, (amount or 0) - (counts[name] or 0))
		end
	end

	const least = if core == main then current.Fillers else 0
	const wanted = math.max(least, current.Slots - others)
	return math.max(0, current.Fillers - (counts[core or main] or 0)), all + math.max(0, wanted - (counts[main] or 0))
end

--a few of them are enough to start with the helpers
const MYTHICS_FOR_FINAL = 5
--- The growth hive becomes the final one when it has some mythic bees or nothing left to replace.
--- It earns more until then, and the mythic bees are good for both.
function Plan.SetPhase(bees: { PlanBee })
	const current = target
	if not current then
		return
	end

	const final = current.Final
	local mythics = 0
	for _, bee in bees do
		if bee.Rarity == "Mythic" and (bee.Type == filler or final[bee.Type]) then
			mythics += 1
		end
	end

	const full = #bees >= current.Slots and final ~= current.Growth
	if full and phase == "Growth" then
		--Helpers that only the final hive wants don't count. They're already part of it after a rejoin, and would be rolled
		--back into bees of the growing hive.
		const counts = count_types(bees)
		local spares = 0
		for _, bee in Plan.GetSpareBees(bees, "Mythic", true) do
			spares += if counts[bee.Type] <= (final[bee.Type] or 0) then 0 else 1
		end
		out_of_spares = spares == 0
	end

	const wanted: PlanPhase = if full and (mythics >= MYTHICS_FOR_FINAL or out_of_spares) then "Final" else "Growth"
	if wanted ~= phase then
		load_phase(wanted)
	end
end

--- Bee to roll over while looking for new gifted types. Without a spare one it's a common bee there are many of,
--- jelly brings the type back afterwards.
function Plan.GetDiscoverySlot(bees: { PlanBee }): PlanBee?
	const spare = Plan.GetSpareBees(bees, "Mythic")[1]
	if spare then
		return spare
	end

	const counts = count_types(bees)
	const gifted: { [string]: number } = {}
	for _, bee in bees do
		if bee.Gifted then
			gifted[bee.Type] = (gifted[bee.Type] or 0) + 1
		end
	end

	local best: PlanBee?
	local most = 0
	for _, bee in bees do
		--a second gifted one of the same type is still better than the last bee of a type
		const score = if not is_protected(bee)
			then counts[bee.Type] * 100 - bee.Level
			elseif
				bee.Gifted
				and not bee.Locked
				and gifted[bee.Type] > 1
				and not bee.Beequip
				and next(bee.Mutations) == nil
				and (RARITY_RANK[bee.Rarity] or 6) < 5
			then 50 + gifted[bee.Type]
			else 0
		if score > most then
			best, most = bee, score
		end
	end
	return best
end

--types that only a star treat can turn into a new gifted type, empty when that isn't needed
local treat_types: { [string]: boolean? } = {}

function Plan.SetTreatTypes(types: { [string]: boolean? })
	treat_types = types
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
		elseif is_planned(bee.Type) or treat_types[bee.Type] then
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
		const limits = gift_limits
		const limit = if limits then limits[bee.Type] else nil
		if quota and count > quota or limit and count > limit then
			continue
		end
		counts[bee.Type] = count

		local rank = (GIFT_RANK[bee.Rarity] or 5) * 10
		if bee.Type == filler then
			rank += 5
		end

		if treat_types[bee.Type] and not has_gifted[bee.Type] then
			rank = -1
		elseif has_gifted[bee.Type] then
			rank += 100
		elseif bee.Type == filler or bee.Type == "Tadpole" or bee.Type == "Stubborn" or bee.Type == "Music" then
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
	--red and white guides want them to reach their marks faster
	Vector = { "Movespeed", "Ability Rate" },
	Precise = { "Movespeed", "Ability Rate" },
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

--- A new mutation replaces the old one, and a protected bee keeps what it has
const function can_mutate(bee: PlanBee): boolean
	return not bee.Locked or next(bee.Mutations) == nil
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
				elseif not can_mutate(bee) then
					continue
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
				and can_mutate(bee)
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

Plan.Combos = {} :: { PlanCombo }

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

	for _, combo in Plan.Combos do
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

--- Slots of combos that are already built
const function get_built_slots(grid: { [number]: PlanBee? }): { [PlanBee]: boolean? }
	const built: { [PlanBee]: boolean? } = {}

	for _, combo in Plan.Combos do
		for x = 1, 5 do
			for y = 1, 10 do
				const cells: { PlanBee } = {}
				for _, slot in combo.Slots do
					const cell_x = x + slot.DX
					const cell_y = get_row(cell_x, get_height(x, y) + slot.DH)
					const bee = if cell_y then grid[cell_x * 100 + cell_y] else nil

					if
						bee
						and bee.Type == slot.Type
						and (not slot.Gifted or bee.Gifted)
						and (not combo.Mutation or bee.Mutations[combo.Mutation])
					then
						table.insert(cells, bee)
					end
				end

				if #cells == #combo.Slots then
					for _, bee in cells do
						built[bee] = true
					end
				end
			end
		end
	end
	return built
end

--everything is counted in royal jelly. A Slot-Swapper costs 25 tickets, which also buy more than one magic bean.
const SWAP_JELLY = 60
const OWNED_SWAP_JELLY = 15
--taking a bee out of a finished combo means building that again
const BUILT_JELLY = 60

--- Royal jelly for one bee of a type on average, nothing when jelly can't give it
function Plan.GetJelly(rarity: string?): number?
	const odds = JELLY_ODDS[rarity or ""]
	return if odds then 1 / odds else nil
end

--- What it takes to get a bee back after something else was rolled over it. Nothing for the ones that are never
--- touched: gifted, mutated, mythic and event bees and everything with a beequip.
const function get_borrow_cost(bee: PlanBee, counts: { [string]: number }): number?
	if is_protected(bee) then
		return nil
	elseif counts[bee.Type] > (quotas[bee.Type] or 0) then
		return 0
	end
	return Plan.GetJelly(bee.Rarity)
end

export type PlanHiveStep = {
	--moves a bee, or rolls this one until it's `Type`
	Swap: PlanSwap?,
	Bee: PlanBee?,
	Type: string?,
}

--- Cheapest way to build a combo anywhere in the hive: the next step and the jelly for all of them.
--- No step and no jelly when it's built, no jelly at all when it can't be. The last value is where.
function Plan.GetComboStep(
	bees: { PlanBee },
	combo: PlanCombo,
	rarities: { [string]: string? },
	swappers: number,
	banned: { [string]: boolean? }?
): (PlanHiveStep?, number?, string?)
	const counts = count_types(bees)
	const grid: { [number]: PlanBee? } = {}
	for _, bee in bees do
		grid[bee.X * 100 + bee.Y] = bee
	end
	const built = get_built_slots(grid)

	local best: PlanHiveStep?
	local best_cost: number?
	local best_place: string?

	for x = 1, 5 do
		for y = 1, 10 do
			const place = `{x},{y}`
			if banned and banned[place] then
				continue
			end

			const cells: { PlanBee } = {}
			for i, slot in combo.Slots do
				const cell_x = x + slot.DX
				const cell_y = get_row(cell_x, get_height(x, y) + slot.DH)
				const bee = if cell_y then grid[cell_x * 100 + cell_y] else nil
				if not bee then
					break
				end
				cells[i] = bee
			end
			if #cells < #combo.Slots then
				continue
			end

			const used: { [PlanBee]: boolean? } = {}
			for i, slot in combo.Slots do
				if cells[i].Type == slot.Type then
					used[cells[i]] = true
				end
			end

			local cost = 0
			local left = swappers
			local first: PlanHiveStep?

			for i, slot in combo.Slots do
				const cell = cells[i]
				if used[cell] then
					continue
				end

				const back = get_borrow_cost(cell, counts)
				const roll = Plan.GetJelly(rarities[slot.Type])
				const extra = if built[cell] then BUILT_JELLY else 0
				local price = if back and roll then back + roll + extra else nil
				local step: PlanHiveStep = { Bee = cell, Type = slot.Type }

				const moving = (if left > 0 then OWNED_SWAP_JELLY else SWAP_JELLY) + extra
				for _, bee in bees do
					const moved = moving + if built[bee] then BUILT_JELLY else 0
					if bee.Type == slot.Type and not used[bee] and (not price or moved < price) then
						price = moved
						const swap: PlanSwap =
							{ Combo = combo.Name, FromX = bee.X, FromY = bee.Y, ToX = cell.X, ToY = cell.Y }
						step = { Swap = swap, Bee = bee } :: PlanHiveStep
					end
				end

				if not price and roll then
					--this one can't be rolled over, so the new bee comes from somewhere else and trades places
					for _, bee in bees do
						const other = if used[bee] or table.find(cells, bee) then nil else get_borrow_cost(bee, counts)
						const total = if other then other + roll + moving else nil
						if total and (not price or total < price) then
							price = total
							step = { Bee = bee, Type = slot.Type } :: PlanHiveStep
						end
					end
				end

				if not price then
					cost = math.huge
					break
				end
				if step.Swap and step.Bee then
					used[step.Bee] = true
					left -= 1
				end
				used[cell] = true
				cost += price
				first = first or step
			end

			if cost < (best_cost or math.huge) then
				best, best_cost, best_place = first, cost, place
			end
		end
	end

	return best, best_cost, best_place
end

--- The cheapest bee to roll over for one of `types`, and the jelly for that and for getting the old one back
function Plan.GetBorrowStep(
	bees: { PlanBee },
	types: { string },
	rarities: { [string]: string? },
	wanted: { [string]: number? }
): (PlanHiveStep?, number?)
	local name: string?
	local roll = math.huge
	for _, other in types do
		const jelly = Plan.GetJelly(rarities[other]) or math.huge
		if jelly < roll then
			name, roll = other, jelly
		end
	end
	if not name then
		return nil, nil
	end

	const counts = count_types(bees)
	const grid: { [number]: PlanBee? } = {}
	for _, bee in bees do
		grid[bee.X * 100 + bee.Y] = bee
	end
	const built = get_built_slots(grid)

	local best: PlanBee?
	local best_cost = math.huge
	for _, bee in bees do
		const back = if (wanted[bee.Type] or 0) >= counts[bee.Type] then nil else get_borrow_cost(bee, counts)
		const cost = if back then back + (if built[bee] then BUILT_JELLY else 0) else math.huge
		if cost < best_cost or cost == best_cost and best and bee.Level < best.Level then
			best, best_cost = bee, cost
		end
	end

	return if best then { Bee = best, Type = name } else nil, if best then best_cost + roll else nil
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

const STAR_TIERS: { { read Name: string } } = {
	{ Name = "Bronze" },
	{ Name = "Silver" },
	{ Name = "Gold" },
	{ Name = "Diamond" },
	{ Name = "Supreme" },
}
Plan.StarTiers = STAR_TIERS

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
	const supports = target ~= nil and target.Supports
	const fillers = counts[core or ""] or 0
	const ready = count >= Plan.SLOTS_BEFORE_GEAR and average >= Plan.SUPPORT_LEVEL and fillers >= Plan.FILLERS

	if supports and has_main and (mode == "Support" or mode == "Auto" and ready) then
		return "Support"
	elseif count < 25 then
		return "Early"
	elseif count < 45 or average < 12 then
		return "Mid"
	end

	return "Late"
end

return Plan
