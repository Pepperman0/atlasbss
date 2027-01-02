--!nocheck
-- Save data of the fake account, in the shape the server sends it
local function new_hive(count: number, level: number)
	local types = { "Bubble", "Frosty", "Cool", "Bumble", "Rad", "Looker", "Hasty", "Stubborn" }
	local hive = {}
	for i = 1, count do
		local x, y = `x{(i - 1) % 5 + 1}`, `y{(i - 1) // 5 + 1}`
		hive[x] = hive[x] or {}
		hive[x][y] = {
			Type = types[(i - 1) % #types + 1],
			Lvl = level,
			Bond = 0,
			Mood = 0.5,
			Energy = 20,
			Birth = 1.7e9,
			Traits = {},
		}
	end
	return hive
end

return function(bees: number, level: number, honey: number, starter: string?)
	return {
		Honey = honey,
		Pollen = 0,
		Capacity = 100000,
		Abilities = {},
		Accessories = { "Pouch" },
		Badges = {},
		Beequips = { Case = {}, Storage = {}, Inbox = {} },
		Collectors = { "Scooper" },
		--a new account only has something for its first bee
		Eggs = if bees == 0
			then { [starter or "BasicBeeJelly"] = 1 }
			else { Basic = 1, Treat = 50, RoyalJelly = 5, Ticket = 20, Gumdrops = 3 },
		EquippedCollector = "Scooper",
		EquippedParachute = "None",
		EquippedSprinkler = "Basic Sprinkler",
		EquippedBackpack = "Pouch",
		Groups = {},
		HiveCombos = { Discovered = {} },
		MiscInfo = {},
		MonsterHPs = {},
		Honeycomb = new_hive(bees, level),
		UnlockedCells = math.max(25, bees),
		DiscoveredBees = {},
		Flags = {},
		NPCs = {},
		Amulets = {},
		MonsterTimes = {},
		PlayerActiveTimes = {},
		Quests = { Active = {}, Completed = {}, PoolTimers = {}, PoolLastQuests = {} },
		Settings = {},
		Stickers = {
			BookSize = 50,
			Book = {},
			Inbox = {},
			SpreadID = 0,
			SpreadEpoch = 0,
			Stack = { IDs = {}, LastAddTime = 0, LastActivateTime = 0 },
		},
		Totals = {
			Kills = {},
			QuestPoolCounts = {},
			Purchases = { Eggs = {} },
			ToyUses = {},
			Honey = honey,
			Pollen = { Total = 0, Zones = {}, Colors = {}, ZoneColors = {}, ByTag = {} },
			Goo = { All = 0, Zones = {}, Colors = {} },
			EggUses = {},
			EggsReceived = {},
			Stickers = {},
			Happenings = {},
			RBC = {},
		},
		Transient = { CollectorSpeed = 1 },
		SystemTimes = {},
		ToyTimes = {},
		ToyPlaytimes = {},
		ModifierCaches = { Value = {}, Superlinear = {} },
		Modifiers = {},
		PlaytimeTotal = 3600,
		WindShrine = { WindyFavor = 0 },
	}
end
