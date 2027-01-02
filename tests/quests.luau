--!nocheck
-- Plays hours of picking fields with the real quests from the game files, once like v0.29 did and once like now:
--   lune run tests/quests.luau          checks that quests cost less honey, and that targets still get the quests they need
-- The honey of every field is the average of three real data reports from a level 9 Tad Alt. Mobs, boosts and converting
-- aren't in it, so it compares two ways to decide and doesn't predict what an account makes.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local Instances = require("./fake_game/instance")

local env = {
	require = function()
		return {}
	end,
}
local Plan = luau.load(fs.readFile("src/features/autopilot/plan.luau"), { debugName = "plan", environment = env })()

local Game = require("./fake_game")({ Files = {}, Bees = 39, Level = 9, Honey = 7e8 })
local storage = Instances.Game.ReplicatedStorage
Game.Require(storage.ClientStatCache):Update()
local data = Game.Require(storage.ClientStatCache):Get()
data.Totals.QuestPoolCounts = { ["Polar Bear"] = 104, ["Brown Bear 2"] = 50, ["Bucko Bee"] = 50, ["Riley Bee"] = 50 }
local quests_module = Game.Require(Instances.Game.ReplicatedStorage.Quests)

--honey an hour. Fields without a report get what the weak ones make, autopilot itself guesses more for them.
local RATES = {
	["Pine Tree Forest"] = 1.35e9,
	["Bamboo Field"] = 0.73e9,
	["Pineapple Patch"] = 0.41e9,
	["Pepper Patch"] = 0.37e9,
	["Spider Field"] = 0.26e9,
	["Rose Field"] = 0.21e9,
	["Sunflower Field"] = 0.21e9,
	["Clover Field"] = 0.19e9,
	["Mushroom Field"] = 0.17e9,
}
local OTHER_RATE = 0.2e9
local COLORS = {
	["Pine Tree Forest"] = "Blue",
	["Bamboo Field"] = "Blue",
	["Blue Flower Field"] = "Blue",
	["Stump Field"] = "Blue",
	["Pepper Patch"] = "Red",
	["Rose Field"] = "Red",
	["Mushroom Field"] = "Red",
	["Strawberry Field"] = "Red",
	["Spider Field"] = "White",
	["Pineapple Patch"] = "White",
	["Sunflower Field"] = "White",
	["Clover Field"] = "White",
	["Dandelion Field"] = "White",
	["Pumpkin Patch"] = "White",
	["Cactus Field"] = "White",
}
local FIELDS = {}
for field in COLORS do
	table.insert(FIELDS, field)
end
table.sort(FIELDS)
local BLUEBERRIES = { ["Pine Tree Forest"] = 160, ["Bamboo Field"] = 270 }
local GUESS = { Blue = 1, White = 0.6, Red = 0.5 }
--part of the honey that counts as pollen for a quest, from what Pepper Patch and Sunflower Field did in the last report
local POLLEN = 0.5
local INCOME, BASE = 529e6, 1.35e9
local STEP = 15 / 3600
local MIN_HOURS = 0.5
--the same numbers as in src/features/autopilot/init.luau
local CHAIN_HOURS = 0.3
local MAX_HOURS = 4
local NEEDED_WORTH = 0.35

--- v0.29: no trip, and a quest that is done in seconds is worth billions an hour
local function old_value(field, color, honey, quests, hours)
	local value = honey
	for _, quest in quests do
		local speed = if quest.Field
			then (if quest.Field == field then 1 else 0)
			elseif quest.Color == color then 1
			else 0.16
		if speed > 0 and quest.Hours > 0 then
			value += quest.Value * speed / math.max(hours[quest.Id], quest.Hours)
		end
	end
	return value
end

local pools = { ["Polar Bear"] = {}, ["Bucko Bee"] = {}, ["Riley Bee"] = {} }
for _, quest in quests_module:GetAllQuests() do
	if not pools[quest.Pool or ""] then
		continue
	end
	local tasks = if type(quest.Tasks) == "function" then quest.Tasks(data) else quest.Tasks

	local parts, mobs = {}, false
	for _, task in tasks do
		local amount = if type(task.Amount) == "function" then task.Amount(data) else task.Amount
		if task.Type == "Collect Pollen" and (COLORS[task.Zone] or not task.Zone and task.Color) then
			table.insert(parts, { Field = task.Zone, Color = task.Color, Amount = amount })
		else
			mobs = true
		end
	end
	local tickets = 0
	for _, reward in if type(quest.Rewards) == "table" then quest.Rewards else {} do
		tickets += if reward.Type == "Ticket" and type(reward.Amount) == "number" then reward.Amount else 0
	end
	table.insert(pools[quest.Pool], {
		Parts = parts,
		Mobs = mobs,
		--Polar Bear: honey, treats, the chance for other items and tickets. The others: honey and an extract.
		Value = if quest.Pool == "Polar Bear" then 2.6e6 + tickets * 5e6 else Plan.GetPoolHoney(50) + 12e6,
	})
end
if process.args[1] == "pools" then
	for pool, list in pools do
		for _, quest in list do
			local parts = {}
			for _, part in quest.Parts do
				table.insert(parts, `{part.Field or part.Color} {part.Amount}`)
			end
			print(pool, quest.Value, quest.Mobs, table.concat(parts, ", "))
		end
	end
end
table.sort(pools["Polar Bear"], function(a, b)
	return #a.Parts < #b.Parts
end)
--the sizes that three Brown Bear quests had on the real account, with 20 jelly, a ticket, a gold egg and 10M honey
pools["Brown Bear 2"] = {
	{ Parts = { { Field = "Clover Field", Amount = 63e6 } }, Value = 75e6 },
	{
		Parts = {
			{ Color = "Blue", Amount = 38e6 },
			{ Field = "Clover Field", Amount = 19e6 },
			{ Field = "Spider Field", Amount = 13e6 },
		},
		Value = 75e6,
	},
	{
		Parts = {
			{ Color = "Red", Amount = 50e6 },
			{ Field = "Pumpkin Patch", Amount = 38e6 },
			{ Field = "Dandelion Field", Amount = 25e6 },
		},
		Value = 75e6,
	},
}
--Spirit Bear's Pleasant Pastimes, which can't be handed in without sharing jelly beans
local PASTIMES = {
	Parts = { { Field = "Pepper Patch", Amount = 54e6 }, { Field = "Sunflower Field", Amount = 23e6 } },
	Value = 250e6 + INCOME * 0.5,
	Blocked = true,
}
--story quests that only come once. The same kind of quest, without anything that holds it up.
local STORY = {
	{ Parts = PASTIMES.Parts, Value = PASTIMES.Value },
	{ Parts = { { Color = "White", Amount = 60e6 } }, Value = 50e6 + INCOME * 0.5 },
	{ Parts = { { Field = "Rose Field", Amount = 40e6 } }, Value = 50e6 + INCOME * 0.5 },
	{ Parts = { { Field = "Bamboo Field", Amount = 80e6 } }, Value = 50e6 + INCOME * 0.5 },
}

type Options = { New: boolean, Hours: number, Seed: number, Trip: number, Needed: string?, Berries: boolean? }
--all three reports had about one finished story quest in two hours
local STORY_PAUSE = 2
local function play(options)
	local random = options.Seed
	local function roll()
		random = (random * 1103515245 + 12345) % 2147483648
		return random / 2147483648
	end

	--an early account makes less, and its quests are smaller by the same amount. The rewards aren't.
	local scale = options.Scale or 1
	local open = {}
	local function start(pool, source, time)
		local parts = {}
		for _, part in source.Parts do
			table.insert(parts, {
				Field = part.Field,
				Color = part.Color,
				Left = part.Amount * (if pool == "Polar Bear" then 1 else scale),
			})
		end
		--mobs are killed on the way. This gives about as many Polar Bear quests as the real account did.
		local mobs = if source.Mobs then 0.2 + roll() * 0.6 else 0
		open[pool] = {
			Parts = parts,
			Value = source.Value,
			Blocked = source.Blocked,
			Chain = pool == "Story",
			Start = if pool == "Story" then time else 0,
			Ready = time + mobs,
		}
	end
	local function start_next(pool, time)
		start(pool, pools[pool][math.floor(roll() * #pools[pool]) + 1], time)
	end
	start_next("Polar Bear", 0)
	start_next("Brown Bear 2", 0)
	start("Pastimes", PASTIMES, 0)
	start("Story", STORY[1], 0)
	if options.Needed then
		start_next(options.Needed, 0)
	end

	local result = { Honey = 0, Rewards = 0, Trips = 0, Berries = 0, Away = 0, Done = {} }
	--what autopilot knows about the fields, averaged like in rates.luau
	local known = {}
	for field, rate in RATES do
		--one that grew fast farmed Pine Tree for hours when it made a tenth of that, and visited the others
		known[field] = if options.Grown
			then { Hours = if field == "Pine Tree Forest" then 8 else 1, Share = 0.1 }
			else { Hours = 1, Share = 1 }
		known[field].Honey = rate * known[field].Share * known[field].Hours
		if options.New and options.Grown == "Update" then
			--records of an older release don't say what the account made back then
			known[field].Honey *= MIN_HOURS / known[field].Hours
			known[field].Hours = MIN_HOURS
		end
		known[field].Income = INCOME * (if options.Grown == "Again" then 0.1 else 1) * known[field].Hours
	end
	local recent, income = {}, INCOME
	local most_hours = if options.New then MAX_HOURS else 24
	for _, rate in known do
		while rate.Hours > most_hours do
			rate.Hours /= 2
			rate.Honey /= 2
			rate.Income /= 2
		end
	end
	local function get_known(field)
		local rate = known[field]
		if not rate or rate.Hours < MIN_HOURS then
			return nil
		end
		return rate.Honey / rate.Hours * (if options.New then income / (rate.Income / rate.Hours) else 1)
	end
	local base = BASE
	local function get_rate(field)
		return get_known(field) or base * GUESS[COLORS[field]]
	end
	local current = "Pine Tree Forest"
	local time = 0
	while time < options.Hours do
		base = 0
		for _, field in { "Pine Tree Forest", "Bamboo Field", "Blue Flower Field", "Dandelion Field" } do
			base = math.max(base, get_known(field) or 0)
		end
		local list, hours = {}, {}
		for id, quest in open do
			for _, part in quest.Parts do
				if part.Left > 0 and time >= quest.Start then
					local rate = if part.Field then get_rate(part.Field) else base
					rate *= scale
					local left = part.Left / (rate * POLLEN)
					local value = quest.Value
					if options.New and quest.Chain then
						value += (CHAIN_HOURS * math.max(base, INCOME) - 0.5 * INCOME) * scale
					end
					if id == options.Needed then
						--what autopilot adds while its target still needs hundreds of these
						value += INCOME * scale * (if options.New then NEEDED_WORTH else 0.25)
					end
					if options.New and quest.Blocked then
						value = 0
					end
					table.insert(list, { Id = id, Value = value, Field = part.Field, Color = part.Color, Hours = left })
					hours[id] = (hours[id] or 0) + left
				end
			end
		end

		local best, most = nil, 0
		for _, field in FIELDS do
			local color = COLORS[field]
			local honey = get_rate(field) * scale
			local value
			if options.New then
				local extra = if options.Berries and field == "Pine Tree Forest" then base * scale * 0.5 else 0
				local trip = if field == current then 0 else Plan.TRIP_HOURS
				value = Plan.GetFieldValue(field, color, honey + extra, list, hours, trip, 1)
			else
				value = old_value(field, color, honey, list, hours)
			end
			value *= if field == current then 1.1 else 1
			if value > most then
				best, most = field, value
			end
		end

		if best ~= current then
			current = best
			result.Trips += 1
			time += options.Trip / 3600
		end
		local honey = (RATES[current] or OTHER_RATE) * scale * STEP
		result.Honey += honey
		local rate = known[current] or { Hours = 0, Honey = 0, Income = 0 }
		known[current] = rate
		rate.Hours += STEP
		rate.Honey += honey / scale
		rate.Income += income * STEP
		if rate.Hours > most_hours then
			rate.Hours /= 2
			rate.Honey /= 2
			rate.Income /= 2
		end
		--the last hour, like in the real one
		table.insert(recent, { Time = time, Honey = honey / scale })
		while recent[1].Time < time - 1 do
			table.remove(recent, 1)
		end
		if time >= 0.5 then
			local sum = 0
			for _, sample in recent do
				sum += sample.Honey
			end
			income = sum / math.min(time + STEP, 1)
		end
		result.Berries += (BLUEBERRIES[current] or 20) * STEP
		result.Away += if current == "Pine Tree Forest" then 0 else STEP
		time += STEP
		for id, quest in open do
			local left = 0
			for _, part in quest.Parts do
				if time >= quest.Start and (part.Field == current or part.Color and part.Color == COLORS[current]) then
					part.Left -= honey * POLLEN
				end
				left += math.max(0, part.Left)
			end
			if left <= 0 and time >= quest.Ready and not quest.Blocked then
				result.Rewards += quest.Value
				result.Done[id] = (result.Done[id] or 0) + 1
				if id == "Story" then
					--the next one of a chain, or of another bear
					start(id, STORY[result.Done[id] % #STORY + 1], time + STORY_PAUSE)
				else
					start_next(id, time)
				end
			end
		end
	end
	return result
end

--- Averages of many runs, every run has the same luck in both versions
local function compare(settings)
	local averages = {}
	for _, new in { false, true } do
		local sum =
			{ Honey = 0, Rewards = 0, Trips = 0, Berries = 0, Away = 0, Polar = 0, Brown = 0, Story = 0, Needed = 0 }
		local runs, hours = settings.Runs or 40, settings.Hours or 24
		for seed = 1, runs do
			local result = play({
				New = new,
				Hours = hours,
				Seed = seed * 7919,
				Trip = settings.Trip or 25,
				Needed = settings.Needed,
				Berries = settings.Berries,
				Scale = settings.Scale,
				Grown = settings.Grown,
			})
			for _, key in { "Honey", "Rewards", "Trips", "Berries", "Away" } do
				sum[key] += result[key] / hours / runs
			end
			sum.Polar += (result.Done["Polar Bear"] or 0) / hours / runs
			sum.Brown += (result.Done["Brown Bear 2"] or 0) / hours / runs
			sum.Story += (result.Done.Story or 0) / hours / runs
			sum.Needed += (result.Done[settings.Needed or ""] or 0) / hours / runs
		end
		averages[if new then "New" else "Old"] = sum
	end
	return averages.Old, averages.New
end

local function show(name, old, new)
	print(name)
	for _, row in
		{
			{ "honey an hour", "Honey", 1e6, "M" },
			{ "quest rewards an hour", "Rewards", 1e6, "M" },
			{ "trips an hour", "Trips", 1, "" },
			{ "time in weaker fields", "Away", 0.01, "%" },
			{ "blueberries an hour", "Berries", 1, "" },
			{ "Polar Bear quests an hour", "Polar", 1, "" },
			{ "Brown Bear quests an hour", "Brown", 1, "" },
			{ "story quests an hour", "Story", 1, "" },
			{ "needed quests an hour", "Needed", 1, "" },
		}
	do
		local a, b = old[row[2]] / row[3], new[row[2]] / row[3]
		if a > 0 or b > 0 then
			print(string.format("     %-27s %8.2f%s -> %8.2f%s", row[1], a, row[4], b, row[4]))
		end
	end
end

local failed = false
local function check(name, ok)
	failed = failed or not ok
	print(`{if ok then "ok  " else "FAIL"} {name}`)
end

local old, new = compare({})
show("     Tad Alt", old, new)
check("honey and quest rewards together are worth more", new.Honey + new.Rewards > old.Honey + old.Rewards)
check("story quests still get done", new.Story >= old.Story)
check("it walks around less", new.Trips < old.Trips)

for _, trip in { 10, 50 } do
	local a, b = compare({ Trip = trip, Runs = 15 })
	show(`     with trips of {trip} seconds`, a, b)
	check(
		`also with trips of {trip} seconds`,
		b.Honey + b.Rewards > (a.Honey + a.Rewards) * 0.99 and b.Story >= a.Story
	)
end

local a, b = compare({ Berries = true, Grown = "Again", Runs = 20, Hours = 12 })
show("     while the next gear needs blueberries", a, b)
check("blueberries for the next gear come in faster", b.Berries > a.Berries)

a, b = compare({ Grown = "Update", Runs = 20, Hours = 12 })
show("     an account that grew ten times as strong before the update", a, b)
check("old numbers of a field don't keep it away from the best one", b.Honey > a.Honey)

a, b = compare({ Grown = "Again", Runs = 20, Hours = 12 })
show("     an account that grows ten times as strong after it", a, b)
check("the same after growing again", b.Honey > a.Honey)

a, b = compare({ Scale = 0.01, Runs = 20 })
show("     an early account that makes a hundredth", a, b)
check("an early account still does its small quests", b.Polar >= a.Polar * 0.8 and b.Story >= a.Story)

for target, pool in { ["Tide Account"] = "Bucko Bee", ["Red Main"] = "Riley Bee" } do
	a, b = compare({ Needed = pool, Runs = 20 })
	show(`     {target}`, a, b)
	check(`{target} gets its {pool} quests at least as fast`, b.Needed >= a.Needed)
end

if failed then
	process.exit(1)
end
