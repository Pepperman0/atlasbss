--!nocheck
-- Every number of the simulator that isn't in bss/, with where it came from. REPORTS are the three data reports of the
-- real Tad Alt (39 bees, level 8.6 to 8.8). WIKI is bee-swarm-simulator.fandom.com. ESTIMATE means nobody measured it.
local function field(color, share, drops)
	return { Color = color, Share = share, Drops = drops or {} }
end

return {
	--WIKI, Star Amulet page
	StarAmulets = {
		Bronze = { Honey = 25e6, Types = 5 },
		Silver = { Honey = 50e6, Types = 10 },
		Gold = { Honey = 250e6, Types = 20 },
		Diamond = { Honey = 1e9, Types = 30 },
		Supreme = { Honey = 10e9, Types = 40 },
	},
	--names of shop items that differ from the item they sell
	ShopItems = {
		BasicEgg = "Basic",
		["Mythic Egg"] = "Mythic",
		["Gold Egg"] = "Gold",
		["Silver Egg"] = "Silver",
		["Diamond Egg"] = "Diamond",
		["Slot Swapper"] = "Slot-Swapper",
	},
	--Share: honey of a field next to Pine Tree Forest, REPORTS. Drops an hour: REPORTS. Fields without one: ESTIMATE.
	Fields = {
		["Pine Tree Forest"] = field("Blue", 1, { Blueberry = 139, Strawberry = 50, Pineapple = 30, Treat = 65 }),
		["Bamboo Field"] = field("Blue", 0.49, { Blueberry = 270, Strawberry = 133, Pineapple = 84, Treat = 48 }),
		["Blue Flower Field"] = field("Blue", 0.3, { Blueberry = 200, Treat = 60 }),
		["Stump Field"] = field("Blue", 0.5, { Blueberry = 100 }),
		["Pineapple Patch"] = field("White", 0.29, { Pineapple = 289, Treat = 47, Blueberry = 42, SunflowerSeed = 25 }),
		["Spider Field"] = field("White", 0.15, { Treat = 195, Pineapple = 98 }),
		["Sunflower Field"] = field("White", 0.14, { SunflowerSeed = 200, Strawberry = 128, Treat = 78 }),
		["Clover Field"] = field("White", 0.13, { Treat = 83, Blueberry = 13, Strawberry = 13 }),
		["Dandelion Field"] = field("White", 0.13, { Treat = 80 }),
		["Pumpkin Patch"] = field("White", 0.2, { Treat = 80 }),
		["Cactus Field"] = field("White", 0.2, { Treat = 80, Stinger = 20 }),
		["Coconut Field"] = field("White", 0.3, { Coconut = 40 }),
		["Rose Field"] = field("Red", 0.14, { Strawberry = 144, SunflowerSeed = 108, Treat = 126, Stinger = 5 }),
		["Mushroom Field"] = field("Red", 0.12, { Strawberry = 89, Blueberry = 94, Treat = 158 }),
		["Strawberry Field"] = field("Red", 0.15, { Strawberry = 200, Treat = 80 }),
		["Pepper Patch"] = field("Red", 0.28, { Strawberry = 19 }),
		["Mountain Top Field"] = field("White", 0.2, {}),
	},
	--How much of the best field a hive gets from fields of its own color once it isn't blue. ESTIMATE, mirrored from blue.
	OwnColor = {
		Red = { ["Pepper Patch"] = 1, ["Rose Field"] = 0.49 },
		White = { ["Pineapple Patch"] = 1, ["Coconut Field"] = 0.9 },
	},

	--Everything that quests, mobs, toys and planters give an hour. REPORTS: what came in without what was bought.
	--It's less for an account with fewer bees.
	Side = {
		Ticket = 18,
		RoyalJelly = 25,
		Gumdrops = 65,
		MoonCharm = 16,
		MagicBean = 2.5,
		Glitter = 0.7,
		Enzymes = 2,
		Oil = 2.5,
		BlueExtract = 2.5,
		RedExtract = 2,
		Glue = 1.5,
		Stinger = 1.3,
		Bitterberry = 15,
		Neonberry = 3,
		Honeysuckle = 10,
		SoftWax = 0.7,
		FieldDice = 3,
		JellyBeans = 3,
		--none in six hours of reports, so this is an ESTIMATE: one in two days
		StarJelly = 0.02,
		Coconut = 1,
	},
	--one planter item a day, ESTIMATE
	PlanterItems = 12,
	--hours of every nectar that planters add in a day, ESTIMATE. 24 is the most that can be stored.
	NectarHours = 8,
	--quests an hour for a target that needs hundreds of them: tests/quests.luau says 0.62 for Bucko Bee. Riley Bee gets
	--0.06 there on a blue hive, which would take half a year.
	NeededQuests = { ["Bucko Bee"] = 0.62, ["Riley Bee"] = 0.06 },
	OtherQuests = { ["Polar Bear"] = 1.5, ["Brown Bear 2"] = 0.65, ["Bucko Bee"] = 0.3, ["Riley Bee"] = 0.05 },
	--Spirit Petals only come from Spirit Bear. Days until the first and the second one, ESTIMATE
	Petals = { 12, 40 },
	--days until most badges reach tier 1 to 4, ESTIMATE. The real alt has tier 3 and 4.
	BadgeDays = { 0.3, 1, 3, 8 },
	Badges = {
		"Bamboo",
		"Blue Flower",
		"Honey",
		"Pine Tree",
		"Rose",
		"Sunflower",
		"Ability",
		"Battle",
		"Cactus",
		"Clover",
		"Dandelion",
		"Goo",
		"Mushroom",
		"Pineapple",
		"Pumpkin",
		"Quest",
		"Spider",
		"Strawberry",
		"Playtime",
	},

	--Real accounts that the honey is measured against. REPORTS, average of 250M, 529M and 640M an hour.
	Alt = {
		Rate = 473e6,
		Level = 8.7,
		Bees = {
			Bubble = 5,
			Frosty = 4,
			Honey = 3,
			Music = 3,
			Shocked = 3,
			Bucko = 2,
			Hasty = 2,
			Baby = 1,
			Bomber = 1,
			Bumble = 2,
			Cobalt = 1,
			Cool = 2,
			Crimson = 1,
			Diamond = 1,
			Looker = 1,
			Ninja = 1,
			Photon = 1,
			Rad = 1,
			Rage = 1,
			Riley = 1,
			Stubborn = 1,
			Tabby = 1,
		},
		Gear = {
			"Beekeeper's Boots",
			"Bubble Mask",
			"Bucko Guard",
			"Elite Red Guard",
			"Honeycomb Belt",
			"Porcelain Dipper",
			"Porcelain Port-O-Hive",
		},
	},
	--The player's blue main: about 1.67T an hour with a full hive of mythic bees. Its level isn't known, 18 is an ESTIMATE.
	Main = { Rate = 1.67e12, Level = 18, Mythics = 35 },

	--WIKI. Star treats always work, a favorite treat has about this chance. ESTIMATE
	FavoriteGiftChance = 1 / 12000,
	--one trip to a shop, the hive or the blender. ESTIMATE
	WalkSeconds = 20,

	Defaults = {
		autopilot = true,
		autopilot_target = "Tad Alt",
		autopilot_star_field = { ["Pine Tree Forest"] = true },
		autopilot_speed = "Fast",
		autopilot_rule = "Keep Gifted And Event Bees",
		autopilot_main = "",
		autopilot_mode = "Auto",
		autopilot_keep_honey = "",
		autopilot_keep_tickets = "",
		autopilot_keep_items = {},
		autopilot_lock_types = {},
		autopilot_lock_slots = "",
		autopilot_convert = false,
		autopilot_leave = {},
		autopilot_bosses = {},
		autopilot_quest_hours = "12 hours",
		autopilot_jelly = true,
		autopilot_gift = true,
		autopilot_mutate = false,
		autopilot_beequips = false,
		autopilot_boost = false,
		autopilot_converters = false,
		autopilot_printer = false,
		autopilot_runes = false,
		autopilot_learn = true,
		autopilot_dry = false,
		autopilot_pause = false,
		autopilot_log = false,
		autopilot_alerts = false,
		quest_enabled = true,
		quest_xmas = true,
		convert_allowed_instants = {},
		printer_eggs = {},
		follow_fields_bl = {},
		sprouts_fields_bl = {},
		puffs_fields_bl = {},
		guidingfieldsbl = {},
		cannon = true,
		jump_shortcuts = false,
		hive_target_lvl = 2,
	},
}
