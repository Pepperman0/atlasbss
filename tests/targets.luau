--!nocheck
-- What every target wants, against what guides and the game files say:  lune run tests/targets.luau
local fs = require("@lune/fs")
local luau = require("@lune/luau")

local function load_module(name: string)
	local env = {
		require = function()
			return {}
		end,
	}
	return luau.load(fs.readFile(`src/features/autopilot/{name}.luau`), { debugName = name, environment = env })()
end

local Model = load_module("model")
local Plan = load_module("plan")
local Targets = load_module("targets")

local function use(name: string, switched: boolean?)
	local target = Targets.SetActive(name, switched == true)
	Plan.SetTarget(target, Model.Gear)
	return target
end
local function check(name: string, ok: boolean)
	assert(ok, name)
	print(`ok   {name}`)
end
local function new_bees(types: { [string]: number })
	local bees = {}
	for name, amount in types do
		for i = 1, amount do
			table.insert(
				bees,
				{ Type = name, Level = 10, Gifted = false, Rarity = "Rare", Mutations = {}, X = i, Y = 1 }
			)
		end
	end
	return bees
end
local function has_gear(name: string): boolean
	for _, item in Plan.Gear do
		if item.Name == name then
			return true
		end
	end
	return false
end

for _, name in Targets.List do
	local target = Targets.Get(name)
	local count = 0
	for _, amount in target.Final do
		count += amount
	end
	check(`{name} fits into its slots`, count <= target.SlotsMax and target.Slots <= target.SlotsMax)
end

-- 1. the scythe needs 250 quests, they count from the start
local red = use("Red Main")
check("a growing red main does Riley Bee's quests", red.QuestPool == "Riley Bee" and red.Quests == 250)
check("and a blue main doesn't", use("Blue Main").QuestPool == nil)
check("a tide account still does Bucko Bee's", use("Tide Account").QuestPool == "Bucko Bee")

-- 3. the belt
local white = use("White Main")
check("a growing white main wants the belt", table.find(white.Must, "Coconut Belt") ~= nil and has_gear("Coconut Belt"))
use("Tad Alt")
check("an alt never does", not has_gear("Coconut Belt"))

-- 4. amulets
local function score(line: string, color: string?): number
	return Plan.ScoreAmulet(line, {}, color)
end
check("red pollen counts for red", score("+10% Red Pollen", "Red") > score("+10% Blue Pollen", "Red"))
check("white pollen counts for white", score("+10% White Pollen", "White") > score("+10% Blue Pollen", "White"))
check("blue stays the way it was", score("+10% Blue Pollen") == 10 and score("+10% Red Pollen") == 0)
check("other stats don't depend on it", score("+5% Bee Ability Rate", "Red") == score("+5% Bee Ability Rate"))

-- 5. and 6. the fuzzy alt
local rarities = { Fuzzy = "Mythic", Tadpole = "Mythic", Buoyant = "Mythic" }
use("Fuzzy Alt")
local useful, all = Plan.GetMissingMythics(new_bees({ Tadpole = 20 }), rarities)
check("tadpoles don't make a fuzzy alt", useful == 10 and all == 14)
useful = Plan.GetMissingMythics(new_bees({ Fuzzy = 10 }), rarities)
check("10 fuzzy bees do", useful == 0)
check("their fuzzy bees go on to 15", Plan.GetTopLevel({ Fuzzy = 10, Music = 10 }) == "Fuzzy")
check("and then it's done", Plan.GetTopLevel({ Fuzzy = 15, Music = 10 }) == nil)
use("Tad Alt")
useful = Plan.GetMissingMythics(new_bees({ Tadpole = 5 }), rarities)
check("a tad alt still counts tadpoles", useful == 2 and Plan.GetTopLevel({ Fuzzy = 10 }) == nil)

-- 7. and 8. what a blue hive has to buy
for _, name in { "Blue Main", "Tide Account" } do
	local target = use(name)
	check(
		`{name} doesn't need the last slots or the boots`,
		target.Slots == 47 and not table.find(target.Must, "Gummy Boots")
	)
end
