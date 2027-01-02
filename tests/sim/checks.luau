--!nocheck
-- Small situations with the real autopilot in the simulated game:  lune run tests/sim/checks.luau
local process = require("@lune/process")
local Play = require("./run").Play
local Numbers = require("./numbers")

local failed = 0
local function check(name, ok, info)
	failed += if ok then 0 else 1
	print(`{if ok then "ok  " else "FAIL"} {name}{if info then ` ({info})` else ""}`)
end

--- The real Tad Alt: 39 bees at level 8 and 9
local function alt(world, honey)
	local account = world.Account
	local i = 0
	local names = {}
	for name in Numbers.Alt.Bees do
		table.insert(names, name)
	end
	table.sort(names)
	for _, name in names do
		for _ = 1, Numbers.Alt.Bees[name] do
			local x, y = `x{i % 5 + 1}`, `y{i // 5 + 1}`
			account.Honeycomb[x] = account.Honeycomb[x] or {}
			account.Honeycomb[x][y] = {
				Type = name,
				Lvl = if i < 31 then 9 else 8,
				Bond = if i < 31 then 400000 else 100000,
				Mood = 0.5,
				Energy = 20,
				Birth = 1.7e9,
				Traits = {},
			}
			if not table.find(account.DiscoveredBees, name) then
				table.insert(account.DiscoveredBees, name)
			end
			i += 1
		end
	end
	account.UnlockedCells = 39
	account.Totals.Purchases.HiveSlots = 14
	account.Honey = honey
	for _, name in Numbers.Alt.Gear do
		if name == "Porcelain Dipper" then
			table.insert(account.Collectors, name)
		else
			table.insert(account.Accessories, name)
		end
	end
	for _, name in Numbers.Badges do
		account.Badges[name] = 3
	end
	world.Sync()
end

local function start(honey, settings, days)
	local options = {
		Seed = 1,
		Days = days or 0.01,
		Settings = settings,
		Setup = function(world)
			alt(world, honey)
		end,
	}
	return Play(options)
end

do
	--a Petal Wand that waits for its petal is the goal, and there's honey for many levels next to it
	local result, world = start(8e9, { autopilot_target = "Tad Alt" }, 0.5)
	local Autopilot = world.Load("@s/features/autopilot").State
	local place
	for i, offer in Autopilot.Queue do
		if offer.Name == "Bee Levels" then
			place = i
		end
	end
	check(
		"levels are bought while the goal waits for something",
		(result.Spent.Treat or 0) > 1e9,
		string.format(
			"goal %s, %.3g honey in the bank, %.3g for treats, levels are number %s in the queue",
			result.Goal,
			world.Account.Honey,
			result.Spent.Treat or 0,
			tostring(place)
		)
	)
end

--- Bees of a list that are gone afterwards, by type
local function count_types(account)
	local counts, gifted = {}, {}
	for _, column in account.Honeycomb do
		for _, bee in column do
			if bee.Type then
				counts[bee.Type] = (counts[bee.Type] or 0) + 1
				gifted[bee.Type] = gifted[bee.Type] or bee.Gifted
			end
		end
	end
	return counts, gifted
end

do
	--limits: nothing is ever bought with honey or tickets that have to stay
	for _, target in { "Tad Alt", "Red Main" } do
		local result, world =
			start(2e9, { autopilot_target = target, autopilot_keep_honey = "1b", autopilot_keep_tickets = "150" }, 3)
		check(
			`{target} keeps 1b honey and 150 tickets`,
			(world.LowestHoney or math.huge) >= 1e9 and (world.LowestTickets or math.huge) >= 150,
			string.format("lowest %.4g honey, %s tickets", world.LowestHoney or 0, tostring(world.LowestTickets))
		)
		check(`{target} had no mistakes`, next(result.Problems) == nil, tostring((next(result.Problems))))
	end

	--just under the limit nothing at all is bought
	local _, world = start(1e9 - 1, { autopilot_target = "Tad Alt", autopilot_keep_honey = "1000b" }, 0.5)
	check("nothing is bought under the limit", world.LowestHoney == nil, tostring(world.LowestHoney))
end

do
	--parts that are left alone stay alone
	local parts = {
		["Feeding Treats"] = { "Treat" },
		["Hive Slots"] = { "HiveSlot" },
		["Changing Bees"] = { "Basic", "HiveSlot" },
		["Star Amulets"] = { "Star Amulets" },
	}
	for name, items in parts do
		local result = start(5e10, { autopilot_target = "Blue Main", autopilot_leave = { [name] = true } }, 1)
		for _, item in items do
			check(`"{name}" left alone spends nothing on {item}`, (result.Spent[item] or 0) == 0, result.Spent[item])
		end
	end
end

do
	--what every rule for the bees you already have lets go
	local function play(rule, settings)
		local config = { autopilot_target = "Tad Alt", autopilot_rule = rule }
		for key, value in settings or {} do
			config[key] = value
		end
		local before
		local result, world = Play({
			Seed = 2,
			Days = 6,
			Settings = config,
			Setup = function(w)
				alt(w, 3e11)
				before = count_types(w.Account)
				w.Before = before
			end,
		})
		return before, count_types(world.Account), result, world
	end

	local Kept = { "Tabby", "Photon", "Cobalt", "Crimson", "Festive", "Puppy", "Vicious", "Windy", "Gummy", "Digital" }
	for _, rule in { "Keep Gifted And Event Bees", "Only Use New Slots" } do
		local before, after = play(rule)
		local gone
		for _, name in Kept do
			if (after[name] or 0) < (before[name] or 0) then
				gone = name
			end
		end
		check(`"{rule}" keeps every event bee`, gone == nil, gone)
	end

	local before, after = play("Only Use New Slots")
	local gone
	for name, count in before do
		if (after[name] or 0) < count then
			gone = `{name} {count} to {after[name] or 0}`
		end
	end
	check('"Only Use New Slots" keeps every bee that was there', gone == nil, gone)
end

do
	--the hive never gets more slots than the game has, and gear is never bought twice
	local result, world = start(1e15, { autopilot_target = "Blue Main" }, 2)
	local twice
	local Plan = world.Load("@s/features/autopilot/plan")
	for name, count in result.Count do
		local gear = string.match(name, "^bought (.+)$")
		if gear and count > 1 then
			for _, info in Plan.Gear do
				if info.Name == gear then
					twice = gear
				end
			end
		end
	end
	check("never more than 50 slots", world.Account.UnlockedCells <= 50, world.Account.UnlockedCells)
	check("no gear is bought twice", twice == nil, twice)
end

do
	--0, 1, 4, 5 ... bees: what is farmed is never behind a gate
	local Zones = {
		["Blue Flower Field"] = 0,
		["Spider Field"] = 5,
		["Bamboo Field"] = 5,
		["Strawberry Field"] = 5,
		["Pineapple Patch"] = 10,
		["Stump Field"] = 10,
		["Cactus Field"] = 15,
		["Pumpkin Patch"] = 15,
		["Pine Tree Forest"] = 15,
		["Rose Field"] = 15,
		["Mountain Top Field"] = 25,
		["Coconut Field"] = 35,
		["Pepper Patch"] = 35,
	}
	local wrong
	local result = Play({ Seed = 3, Days = 12, Settings = { autopilot_target = "Tad Alt" } })
	for _, sample in result.Rates do
		if sample.Bees < (Zones[sample.Field] or 0) then
			wrong = `{sample.Field} at {sample.Bees}`
		end
	end
	check("no field behind a closed gate", wrong == nil, wrong)
end

if failed > 0 then
	process.exit(1)
end
