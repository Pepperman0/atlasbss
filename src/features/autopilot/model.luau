-- How much honey a hive makes, from the stats in the game files. Nothing here touches the game.
-- Only ratios matter: the real honey per hour is measured, this tells how much better something would make it.

export type ModelGear = {
	read Name: string,
	--gear in the same line replaces each other
	read Line: string?,
	--bag space and bag multiplier
	read Capacity: number?,
	read Bag: number?,
	--added to the pollen bonus: everything, blue only, gathered by bees
	read Pollen: number?,
	read Blue: number?,
	read Gather: number?,
	--multiplies all pollen, blue pollen and bubble pollen
	read TimesPollen: number?,
	read TimesBlue: number?,
	read TimesBubble: number?,
	--part of the pollen that turns into honey right away
	read Instant: number?,
	--added to what every bee converts at once, before its level and gifted bonus
	read BaseConvert: number?,
	--added to the convert rate, multiplies what comes out of the hive
	read Convert: number?,
	read AtHive: number?,
	read Ability: number?,
	read Tokens: number?,
	--collected per second on a blue field
	read Tool: number?,
	--everything that isn't a plain stat, a guess
	read Extra: number?,
	--only bought by a target that has to own it. It's in the list so nothing worse is bought for an account that
	--already has one.
	read Special: boolean?,
	--more than one can be used at once, this is what one more is worth
	read Gain: number?,
}

export type ModelBee = {
	read Type: string,
	read Level: number,
	read Gifted: boolean,
}

--read only, so bees with more fields fit as well
export type ModelHive = { read [number]: ModelBee }

--- Bonuses that don't come from gear
export type ModelBonus = {
	Bag: number?,
	Pollen: number?,
	Blue: number?,
	Gather: number?,
	Instant: number?,
	Convert: number?,
	Ability: number?,
	TimesBlue: number?,
	Extra: number?,
}

const Model = {}

--prices aren't here, the shops know them. Guides agree on what to skip: clippers, spark staff and the red gear.
const gear: { ModelGear } = {
	{ Name = "Jar", Line = "Bag", Capacity = 750 },
	{ Name = "Backpack", Line = "Bag", Capacity = 3500 },
	{ Name = "Canister", Line = "Bag", Capacity = 10000, Convert = 0.3 },
	{ Name = "Mega-Jug", Line = "Bag", Capacity = 25000, Convert = 0.4 },
	{ Name = "Compressor", Line = "Bag", Capacity = 50000, Convert = 0.55 },
	{ Name = "Elite Barrel", Line = "Bag", Capacity = 125000, Convert = 0.7 },
	{ Name = "Port-O-Hive", Line = "Bag", Capacity = 250000, Convert = 1, Instant = 0.05 },
	{ Name = "Blue Port-O-Hive", Line = "Bag", Capacity = 400000, Convert = 1.6, Instant = 0.1, Blue = 0.1 },
	{ Name = "Red Port-O-Hive", Line = "Bag", Capacity = 400000, Convert = 1.6, Instant = 0.1, Special = true },
	{ Name = "Porcelain Port-O-Hive", Line = "Bag", Capacity = 600000, Convert = 2.5, Instant = 0.1, AtHive = 1.25 },
	{
		Name = "Coconut Canister",
		Line = "Bag",
		Capacity = 1000000,
		Bag = 1.25,
		Convert = 4,
		Instant = 0.1,
		AtHive = 1.5,
		Extra = 1.05,
	},

	{ Name = "Rake", Line = "Tool", Tool = 12 },
	{ Name = "Clippers", Line = "Tool", Tool = 16, Special = true },
	{ Name = "Magnet", Line = "Tool", Tool = 22 },
	{ Name = "Vacuum", Line = "Tool", Tool = 32 },
	{ Name = "Super-Scooper", Line = "Tool", Tool = 40 },
	{ Name = "Pulsar", Line = "Tool", Tool = 55 },
	{ Name = "Electro-Magnet", Line = "Tool", Tool = 72 },
	--what the red and white ones collect on a blue field is a guess
	{ Name = "Scissors", Line = "Tool", Tool = 80, Special = true },
	{ Name = "Honey Dipper", Line = "Tool", Tool = 109 },
	{ Name = "Scythe", Line = "Tool", Tool = 120, Special = true },
	{ Name = "Golden Rake", Line = "Tool", Tool = 200, Special = true },
	{ Name = "Bubble Wand", Line = "Tool", Tool = 256 },
	{ Name = "Spark Staff", Line = "Tool", Tool = 270, Special = true },
	--less blue pollen than the wand, the light pillar makes up for it
	{ Name = "Porcelain Dipper", Line = "Tool", Tool = 300 },
	{ Name = "Petal Wand", Line = "Tool", Tool = 634 },
	{ Name = "Gummyballer", Line = "Tool", Tool = 640, Special = true },
	{ Name = "Dark Scythe", Line = "Tool", Tool = 650, Special = true },
	--waves and a blessing of x1.2 on nearly everything after four hours
	{ Name = "Tide Popper", Line = "Tool", Tool = 700, Extra = 1.5 },

	{ Name = "Helmet", Line = "Hat", Pollen = 0.1 },
	{ Name = "Propeller Hat", Line = "Hat", Pollen = 0.15, Ability = 0.05 },
	{ Name = "Beekeeper's Mask", Line = "Hat", Pollen = 0.2, Gather = 0.2, Ability = 0.1 },
	{ Name = "Honey Mask", Line = "Hat", BaseConvert = 80, Pollen = 0.2, Gather = 0.2, Ability = 0.1, Special = true },
	{ Name = "Fire Mask", Line = "Hat", Pollen = 0.2, Gather = 0.2, Ability = 0.15, Special = true },
	{
		Name = "Bubble Mask",
		Line = "Hat",
		TimesBlue = 1.5,
		TimesBubble = 1.25,
		Bag = 1.875,
		Ability = 0.15,
		Extra = 1.05,
	},
	{ Name = "Demon Mask", Line = "Hat", TimesBlue = 1.5, Bag = 2, Ability = 0.2, Special = true },
	{
		Name = "Diamond Mask",
		Line = "Hat",
		TimesBlue = 1.5,
		TimesBubble = 1.5,
		Bag = 3,
		Pollen = 0.25,
		Instant = 0.15,
		Ability = 0.2,
		Extra = 1.1,
	},

	{ Name = "Belt Pocket", Line = "Belt", BaseConvert = 10, Capacity = 5000 },
	{ Name = "Belt Bag", Line = "Belt", BaseConvert = 20, Capacity = 25000 },
	{ Name = "Mondo Belt Bag", Line = "Belt", BaseConvert = 50, Capacity = 100000 },
	{ Name = "Honeycomb Belt", Line = "Belt", BaseConvert = 75, Capacity = 150000, Bag = 1.25, Tokens = 0.5 },
	{
		Name = "Petal Belt",
		Line = "Belt",
		BaseConvert = 100,
		Capacity = 250000,
		Bag = 1.5,
		Tokens = 0.75,
		Extra = 1.03,
	},
	{
		Name = "Coconut Belt",
		Line = "Belt",
		BaseConvert = 120,
		Capacity = 350000,
		Bag = 1.75,
		Tokens = 1,
		TimesPollen = 1.1,
		Extra = 1.1,
	},

	--faster walking collects more tokens
	{ Name = "Basic Boots", Line = "Boots", Extra = 1.03 },
	{ Name = "Hiking Boots", Line = "Boots", Extra = 1.06 },
	{ Name = "Beekeeper's Boots", Line = "Boots", Gather = 0.25, Extra = 1.08 },
	{ Name = "Coconut Clogs", Line = "Boots", Pollen = 0.15, TimesPollen = 1.15, Tokens = 0.25, Extra = 1.1 },
	{ Name = "Gummy Boots", Line = "Boots", Pollen = 0.2, Tokens = 0.5, Extra = 1.12 },

	{ Name = "Hasty Guard", Line = "Right", Capacity = 15000, Extra = 1.02 },
	{ Name = "Blue Guard", Line = "Right", Capacity = 25000, Blue = 0.15 },
	{ Name = "Elite Blue Guard", Line = "Right", Capacity = 75000, Blue = 0.25 },
	{ Name = "Bucko Guard", Line = "Right", Capacity = 150000, Blue = 0.35 },
	{ Name = "Cobalt Guard", Line = "Right", Capacity = 250000, Blue = 0.5, Extra = 1.03 },

	{ Name = "Bomber Guard", Line = "Left", Capacity = 15000 },
	{ Name = "Looker Guard", Line = "Left", Capacity = 15000, Extra = 1.01 },
	{ Name = "Brave Guard", Line = "Left", Capacity = 15000, Special = true },
	{ Name = "Red Guard", Line = "Left", Capacity = 25000, Special = true },
	{ Name = "Elite Red Guard", Line = "Left", Capacity = 75000, Special = true },
	{ Name = "Riley Guard", Line = "Left", Capacity = 150000, Special = true },
	{ Name = "Crimson Guard", Line = "Left", Capacity = 250000, Extra = 1.04 },

	--flowers grow back faster
	{ Name = "Basic Sprinkler", Line = "Sprinkler", Extra = 1.08 },
	{ Name = "Silver Soakers", Line = "Sprinkler", Extra = 1.14 },
	{ Name = "Golden Gushers", Line = "Sprinkler", Extra = 1.2 },
	{ Name = "Diamond Drenchers", Line = "Sprinkler", Extra = 1.28 },
	{ Name = "The Supreme Saturator", Line = "Sprinkler", Extra = 1.4 },

	--only worn while supporting a white or red hive, it makes no honey for a blue one
	{ Name = "Gummy Mask", Gain = 0 },

	--nectar and materials
	{ Name = "PlasticPlanter", Gain = 0.05 },
	{ Name = "CandyPlanter", Gain = 0.03 },
	{ Name = "Blue ClayPlanter", Gain = 0.04 },
	{ Name = "Red ClayPlanter", Gain = 0.03 },
	{ Name = "TackyPlanter", Gain = 0.04 },
	{ Name = "PesticidePlanter", Gain = 0.04 },
}
Model.Gear = gear

const gear_by_name: { [string]: ModelGear? } = {}
const gear_rank: { [string]: number } = {}
for i, item in gear do
	gear_by_name[item.Name] = item
	gear_rank[item.Name] = i
end
Model.GearByName = gear_by_name

type BeeStats = {
	read Color: string,
	read Gather: number,
	read GatherTime: number?,
	read Convert: number,
	read ConvertTime: number?,
	--chance to spawn a bubble while gathering
	read Bubble: number?,
	--tokens, a guess of how much more honey one of them makes and how many of them still add something
	read Help: number?,
	read Most: number?,
}

--gather and convert are from the game files, `Help` isn't
const bees: { [string]: BeeStats? } = {
	Basic = { Color = "White", Gather = 10, Convert = 80 },
	Bomber = { Color = "White", Gather = 10, Convert = 120 },
	Brave = { Color = "White", Gather = 10, Convert = 200 },
	Bumble = { Color = "Blue", Gather = 18, Convert = 80 },
	Cool = { Color = "Blue", Gather = 10, GatherTime = 0.75, Convert = 120, Help = 0.05, Most = 3 },
	Hasty = { Color = "White", Gather = 10, GatherTime = 0.75, Convert = 80, ConvertTime = 0.75, Help = 0.04, Most = 2 },
	Looker = { Color = "White", Gather = 13, Convert = 160, Help = 0.03, Most = 2 },
	Rad = { Color = "Red", Gather = 13, Convert = 80, ConvertTime = 0.75 },
	Rascal = { Color = "Red", Gather = 10, Convert = 80 },
	Stubborn = { Color = "White", Gather = 10, Convert = 80, ConvertTime = 0.75, Help = 0.02, Most = 1 },

	Bubble = { Color = "Blue", Gather = 10, Convert = 160, Bubble = 0.35 },
	Bucko = { Color = "Blue", Gather = 17, Convert = 80, ConvertTime = 0.75, Help = 0.05, Most = 2 },
	Commander = { Color = "White", Gather = 15, Convert = 80, Help = 0.03, Most = 2 },
	Demo = { Color = "White", Gather = 10, Convert = 330 },
	Exhausted = { Color = "White", Gather = 10, GatherTime = 1.15, Convert = 240, Help = 0.03, Most = 2 },
	Fire = { Color = "Red", Gather = 10, Convert = 80 },
	Frosty = { Color = "Blue", Gather = 10, Convert = 80, Help = 0.05, Most = 5 },
	Honey = { Color = "White", Gather = 10, Convert = 360, ConvertTime = 0.5, Help = 0.02, Most = 1 },
	Rage = { Color = "Red", Gather = 10, Convert = 80, Help = 0.02, Most = 1 },
	Riley = { Color = "Red", Gather = 10, GatherTime = 0.5, Convert = 140 },
	Shocked = { Color = "White", Gather = 10, Convert = 80, ConvertTime = 0.5, Help = 0.05, Most = 3 },

	Baby = { Color = "White", Gather = 10, GatherTime = 1.25, Convert = 80, ConvertTime = 1.25, Help = 0.07, Most = 4 },
	Carpenter = { Color = "White", Gather = 10, GatherTime = 0.75, Convert = 120, Help = 0.02, Most = 2 },
	Demon = { Color = "Red", Gather = 35, Convert = 60 },
	Diamond = { Color = "Blue", Gather = 10, Convert = 1000, Help = 0.05, Most = 10 },
	Lion = { Color = "White", Gather = 20, Convert = 180, ConvertTime = 0.5 },
	Music = { Color = "White", Gather = 16, Convert = 240, Help = 0.1, Most = 5 },
	Ninja = { Color = "Blue", Gather = 10, GatherTime = 0.5, Convert = 80, ConvertTime = 0.75, Help = 0.04, Most = 2 },
	Shy = { Color = "Red", Gather = 10, GatherTime = 0.5, Convert = 320 },

	Buoyant = {
		Color = "Blue",
		Gather = 15,
		GatherTime = 1.25,
		Convert = 150,
		ConvertTime = 0.75,
		Help = 0.07,
		Most = 16,
	},
	Fuzzy = { Color = "White", Gather = 100, GatherTime = 1.5, Convert = 40, ConvertTime = 1.5, Help = 0.05, Most = 3 },
	Precise = { Color = "Red", Gather = 20, Convert = 130, Help = 0.05, Most = 1 },
	Spicy = { Color = "Red", Gather = 14, Convert = 200, Help = 0.02, Most = 1 },
	Tadpole = { Color = "Blue", Gather = 10, GatherTime = 1.5, Convert = 120, Bubble = 0.65, Help = 0.07, Most = 10 },
	Vector = { Color = "White", Gather = 18, Convert = 144, ConvertTime = 0.68, Help = 0.04, Most = 2 },

	Bear = { Color = "White", Gather = 15, GatherTime = 0.5, Convert = 200, ConvertTime = 0.5, Help = 0.08, Most = 1 },
	Cobalt = {
		Color = "Blue",
		Gather = 10,
		GatherTime = 0.75,
		Convert = 140,
		ConvertTime = 0.75,
		Help = 0.06,
		Most = 1,
	},
	Crimson = {
		Color = "Red",
		Gather = 10,
		GatherTime = 0.75,
		Convert = 140,
		ConvertTime = 0.75,
		Help = 0.03,
		Most = 1,
	},
	Digital = { Color = "White", Gather = 10, Convert = 80, Help = 0.08, Most = 1 },
	Festive = { Color = "Red", Gather = 40, Convert = 150, ConvertTime = 0.25, Help = 0.05, Most = 1 },
	Gummy = { Color = "White", Gather = 10, Convert = 700, Help = 0.04, Most = 1 },
	Photon = { Color = "White", Gather = 20, GatherTime = 0.5, Convert = 240, ConvertTime = 0.5, Help = 0.07, Most = 1 },
	Puppy = { Color = "White", Gather = 40, GatherTime = 1, Convert = 280, Help = 0.05, Most = 1 },
	Tabby = { Color = "White", Gather = 14, Convert = 160, ConvertTime = 0.75, Help = 0.1, Most = 1 },
	Vicious = { Color = "Blue", Gather = 10, Convert = 80, Help = 0.02, Most = 1 },
	Windy = { Color = "White", Gather = 10, GatherTime = 0.75, Convert = 180, ConvertTime = 0.5, Help = 0.03, Most = 1 },
}
Model.Bees = bees
const UNKNOWN_BEE: BeeStats = { Color = "White", Gather = 10, Convert = 80 }

--- How many bees of a hive have each color
function Model.CountColors(hive: ModelHive): { [string]: number }
	const counts: { [string]: number } = { Blue = 0, Red = 0, White = 0 }
	for _, bee in hive do
		const stats = Model.Bees[bee.Type]
		const color = if stats then stats.Color else "White"
		counts[color] += 1
	end
	return counts
end

--the hive bonus of a gifted type only counts once
const gifted: { [string]: ModelBonus? } = {
	Basic = { Extra = 1.15 },
	Bear = { Pollen = 0.1 },
	Bubble = { Extra = 1.05 },
	Bucko = { Bag = 1.2 },
	Bumble = { Bag = 1.1 },
	Buoyant = { Bag = 1.2 },
	Cobalt = { Instant = 0.1 },
	Cool = { TimesBlue = 1.1 },
	Diamond = { Convert = 1 },
	Festive = { Convert = 1 },
	Gummy = { Extra = 1.05 },
	Lion = { Extra = 1.02 },
	Music = { Gather = 0.25 },
	Photon = { Instant = 0.05 },
	Shy = { Extra = 1.03 },
	Tadpole = { Extra = 1.05 },
}

const GATHER_SECONDS = 4
const CONVERT_SECONDS = 4
const FIRST_TOOL = 5
const FIRST_BAG = 200
const WALK_SECONDS = 45
--pollen from 29 flowers, but most bubbles pop on flowers that were just emptied
const BUBBLE_POLLEN = 232 * 0.2
--marks, bombs and boosts come back faster
const ABILITY_WEIGHT = 1
--part of the honey that comes from tokens
const TOKEN_SHARE = 0.1

--Real hives grow much faster than their plain stats, because boosts, crits and nectar multiply each other. That comes
--from the bees and their levels, not from the gear. Set by three real points: 46M an hour for the alt with 39 bees at
--level 8, community numbers for level 15 blue hives and 2T an hour for a finished level 18 hive.
Model.LEVEL_GROWTH = 1.3
Model.HELP_GROWTH = 3

const function add(into: { [string]: number }, name: string, value: number?)
	if value then
		into[name] = (into[name] or 0) + value
	end
end

const function times(into: { [string]: number }, name: string, value: number?)
	if value then
		into[name] = (into[name] or 1) * value
	end
end

const function apply(into: { [string]: number }, from: { [string]: any })
	for _, name in { "Capacity", "Pollen", "Blue", "Gather", "Instant", "BaseConvert", "Convert", "Ability", "Tokens" } do
		add(into, name, from[name])
	end
	for _, name in { "Bag", "TimesPollen", "TimesBlue", "TimesBubble", "AtHive", "Extra" } do
		times(into, name, from[name])
	end
end

--- Best owned gear of every line, later in the list is better
function Model.GetWorn(owned: { [string]: boolean? }): { [string]: ModelGear }
	const worn: { [string]: ModelGear } = {}
	for _, item in gear do
		const line = item.Line
		if line and owned[item.Name] then
			worn[line] = item
		end
	end
	return worn
end

--- Pollen of one bee per second at a level
const function get_gather(stats: BeeStats, level: number): number
	return stats.Gather * (1 + 0.05 * (level - 1)) / (GATHER_SECONDS * (stats.GatherTime or 1))
end

--- Honey per hour, only good for comparing with another result of this function
function Model.GetRate(hive: ModelHive, owned: { [string]: boolean? }, bonus: ModelBonus?): number
	const total: { [string]: number } = {}
	local tool = FIRST_TOOL
	local extra_gain = 1

	for _, item in Model.GetWorn(owned) do
		apply(total, item :: any)
		tool = item.Tool or tool
	end
	for _, item in gear do
		if item.Gain and owned[item.Name] then
			extra_gain += item.Gain
		end
	end
	if bonus then
		apply(total, bonus :: any)
	end

	local gather, convert, bubbles, help, blue_types, levels = 0, 0, 0, 1, 0, 0
	const counts: { [string]: number } = {}
	const seen: { [string]: boolean? } = {}

	for _, bee in hive do
		const stats = bees[bee.Type] or UNKNOWN_BEE
		if bee.Gifted and not seen[bee.Type] then
			seen[bee.Type] = true
			blue_types += if stats.Color == "Blue" then 1 else 0
			const perk = gifted[bee.Type]
			if perk then
				apply(total, perk :: any)
			end
		end
	end

	for _, bee in hive do
		const stats = bees[bee.Type] or UNKNOWN_BEE
		const count = (counts[bee.Type] or 0) + 1
		counts[bee.Type] = count
		levels += Model.LEVEL_GROWTH ^ bee.Level

		const strength = if bee.Gifted then 1.5 else 1
		const pollen = get_gather(stats, bee.Level)
		gather += pollen * strength
		convert += (stats.Convert + (total.BaseConvert or 0)) * strength * (1 + 0.1 * (bee.Level - 1)) / (CONVERT_SECONDS * (stats.ConvertTime or 1))

		if stats.Bubble then
			bubbles += stats.Bubble * (if bee.Gifted then 1.35 else 1) / (GATHER_SECONDS * (stats.GatherTime or 1)) * (1 + 0.05 * (bee.Level - 1))
		end

		--one more of the same helps less, above `Most` it doesn't help at all
		const most = stats.Most or 0
		if stats.Help and count <= most then
			help += stats.Help * (if bee.Gifted then 1.2 else 1) * (1 - 0.6 * (count - 1) / most)
		end
	end

	const pool = 1 + (total.Pollen or 0) + (total.Blue or 0)
	const bubble_pollen = bubbles * BUBBLE_POLLEN * (1 + 0.15 * blue_types) * (total.TimesBubble or 1)
	const pollen = (gather * (pool + (total.Gather or 0)) + (bubble_pollen + tool) * pool)
		* (total.TimesPollen or 1)
		* (total.TimesBlue or 1)
		* (1 + (total.Ability or 0) * ABILITY_WEIGHT)

	const capacity = (FIRST_BAG + (total.Capacity or 0)) * (total.Bag or 1)
	const convert_rate = math.max(convert, 20) * (1 + (total.Convert or 0))
	const instant = math.min(total.Instant or 0, 0.9)

	--the bag fills slower with instant conversion, then everything left has to be converted at the hive
	const field_time = capacity / math.max(pollen * (1 - instant), 1e-6)
	const hive_time = WALK_SECONDS + capacity / (convert_rate * 20)
	const share = field_time / (field_time + hive_time)

	const honey = pollen
		* share
		* (1 + 0.35 * ((total.AtHive or 1) - 1))
		* (1 + TOKEN_SHARE * (total.Tokens or 0))
		* (total.Extra or 1)
		* extra_gain

	return honey * help ^ Model.HELP_GROWTH * (1 + levels)
end

--the bag bonus is from the game files, the rest is the average of what the machine can roll
const star_bonus: { ModelBonus } = {
	{ Bag = 1.25, Pollen = 0.02, Blue = 0.05 },
	{ Bag = 1.5, Pollen = 0.03, Blue = 0.08 },
	{ Bag = 1.75, Pollen = 0.04, Blue = 0.12 },
	{ Bag = 2, Pollen = 0.05, Blue = 0.16 },
	{ Bag = 2.5, Pollen = 0.07, Blue = 0.24, Gather = 0.24, Ability = 0.02, Instant = 0.04 },
}
--bubbles all over the field for 45 seconds, how much that adds is a guess
const PASSIVE_EXTRA: { [string]: number? } = { ["Pop Star"] = 1.25, ["Star Shower"] = 1.08, ["Guiding Star"] = 1.1 }

--- What a star amulet adds, `tier` 0 is none
function Model.GetStarBonus(tier: number, passive: string?): ModelBonus
	const base = star_bonus[tier]
	const bonus: ModelBonus = if base then table.clone(base) else {}
	bonus.Extra = if passive then PASSIVE_EXTRA[passive] else nil
	return bonus
end

--honey per hour of the real alt, and what this model makes of it
const REAL_RATE = 45.6e6
const REAL_HIVE: { [string]: number } = {
	Bubble = 12,
	Frosty = 8,
	Tabby = 1,
	Cobalt = 1,
	Photon = 1,
	Demon = 1,
	Ninja = 1,
	Music = 1,
	Diamond = 1,
	Shocked = 1,
	Exhausted = 1,
	Rage = 1,
	Commander = 1,
	Bucko = 1,
	Honey = 1,
	Cool = 1,
	Stubborn = 1,
	Rad = 2,
	Looker = 1,
	Bumble = 1,
}
local real_rate: number?

--- Honey per hour before anything was measured
function Model.GuessIncome(rate: number): number
	local known = real_rate
	if not known then
		const hive: { ModelBee } = {}
		for name, count in REAL_HIVE do
			for _ = 1, count do
				table.insert(hive, { Type = name, Level = 8, Gifted = name == "Looker" or name == "Bumble" })
			end
		end
		known = Model.GetRate(hive, {
			["Port-O-Hive"] = true,
			["Honey Dipper"] = true,
			["Belt Bag"] = true,
			["Hiking Boots"] = true,
			["Propeller Hat"] = true,
			["Basic Sprinkler"] = true,
		})
		real_rate = known
	end
	--even one bee and the first tool make a little
	return 15000 + rate / (known :: number) * REAL_RATE
end

--- Gear that replaces each other is one kind, everything else is its own
function Model.GetGearKind(name: string): string
	const item = gear_by_name[name]
	return if item and item.Line then item.Line else name
end

--- How much more honey gear makes, 0.1 is 10% more
function Model.GetGearGain(
	name: string,
	hive: ModelHive,
	owned: { [string]: boolean? },
	bonus: ModelBonus?,
	now: number?
): number
	const item = gear_by_name[name]
	if not item then
		return 0
	end

	--something better is already worn
	const line = item.Line
	const worn = if line then Model.GetWorn(owned)[line] else nil
	if worn and gear_rank[worn.Name] >= gear_rank[name] then
		return 0
	end

	const with = table.clone(owned)
	with[name] = true
	return Model.GetRate(hive, with, bonus) / math.max(now or Model.GetRate(hive, owned, bonus), 1e-9) - 1
end

--- How much more honey one more bee makes
function Model.GetBeeGain(
	name: string,
	hive: ModelHive,
	owned: { [string]: boolean? },
	bonus: ModelBonus?,
	now: number?
): number
	local levels = 0
	for _, bee in hive do
		levels += bee.Level
	end
	--a new bee starts at level 1, but catches up with the cheap levels soon
	const level = math.min(if #hive > 0 then levels / #hive else 1, 7)
	const with: { ModelBee } = {}
	for _, bee in hive do
		table.insert(with, bee)
	end
	table.insert(with, { Type = name, Level = level, Gifted = false })
	return Model.GetRate(with, owned, bonus) / math.max(now or Model.GetRate(hive, owned, bonus), 1e-9) - 1
end

--- How much more honey it makes when every bee has at least `target`, or every bee of one type
function Model.GetLevelGain(
	target: number,
	hive: ModelHive,
	owned: { [string]: boolean? },
	bonus: ModelBonus?,
	now: number?,
	only: string?
): number
	const with: { ModelBee } = {}
	for _, bee in hive do
		const level = if only and bee.Type ~= only then bee.Level else math.max(bee.Level, target)
		table.insert(with, { Type = bee.Type, Level = level, Gifted = bee.Gifted })
	end
	return Model.GetRate(with, owned, bonus) / math.max(now or Model.GetRate(hive, owned, bonus), 1e-9) - 1
end

return Model
