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

if failed > 0 then
	process.exit(1)
end
