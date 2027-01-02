-- What an account can become. Everything that differs between targets is in here, the planner only reads it.

export type TargetCombo = {
	read Name: string,
	read Mutation: string?,
	read Slots: { { read Type: string, read Gifted: boolean?, read DX: number, read DH: number } },
}

export type Target = {
	read Name: string,
	--shown in the tab
	read Info: string,
	--bees of the finished hive, `Filler` takes every slot that's left
	read Final: { [string]: number? },
	read Filler: string?,
	--how many fillers it takes before the account is useful
	read Fillers: number,
	--hive that earns the honey until then
	read Growth: { [string]: number? },
	read Combos: { TargetCombo },
	read GrowthCombos: { TargetCombo },
	read Slots: number,
	read SlotsMax: number,
	read Level: number,
	--worn while supporting, nothing for an account that doesn't support anyone
	read SupportGear: { string },
	--has to be owned in the end, no matter if it pays for itself
	read Must: { string },
	--never bought
	read Skip: { [string]: boolean? },
	--star amulet passives, best first
	read Passives: { string },
	read NeedsPassive: boolean?,
	--follows another account when it's ready
	read Supports: boolean,
	--counts quests of this NPC, gear needs them
	read QuestPool: string?,
	read Quests: number?,
	--who gets beesmas presents, the ornament that helps the hive most first
	read Presents: { string },
}

--Offsets are in columns and half rows, the same way the game measures combos. Shapes are from the 204 combo lists
--that came out with Beesmas 2026, none of these were built in game by autopilot yet.
const COMBOS = {
	HyperPop = {
		Name = "Hyper Pop",
		Mutation = "Energy",
		Slots = {
			{ Type = "Tadpole", Gifted = true, DX = 0, DH = 0 },
			{ Type = "Stubborn", Gifted = true, DX = 0, DH = 2 },
			{ Type = "Music", Gifted = true, DX = 1, DH = -1 },
		},
	} :: TargetCombo,
	EmboldeningSong = {
		Name = "Emboldening Song",
		Slots = {
			{ Type = "Buoyant", DX = 0, DH = 0 },
			{ Type = "Bumble", DX = 0, DH = 2 },
			{ Type = "Music", DX = 1, DH = -1 },
		},
	} :: TargetCombo,
	--20% capacity, every bee is a rare or epic one
	BloatBuddies = {
		Name = "Bloat Buddies",
		Slots = {
			{ Type = "Shocked", DX = 0, DH = 0 },
			{ Type = "Bumble", DX = 1, DH = 1 },
			{ Type = "Bubble", DX = 2, DH = 2 },
		},
	} :: TargetCombo,
	--15% blue pollen
	BlueTeamGo = {
		Name = "Blue Team Go!",
		Slots = {
			{ Type = "Bucko", DX = 0, DH = 0 },
			{ Type = "Bumble", DX = 1, DH = 1 },
			{ Type = "Cool", DX = 2, DH = 0 },
		},
	} :: TargetCombo,
	--every stack of blue boost turns 5% of the pollen into honey right away
	EvaporHate = {
		Name = "Evapor-Hate",
		Slots = {
			{ Type = "Cool", DX = 0, DH = 0 },
			{ Type = "Demon", DX = 1, DH = 1 },
			{ Type = "Bucko", DX = 2, DH = 2 },
		},
	} :: TargetCombo,
	--20% capacity on blue fields
	BigSnowman = {
		Name = "Big Snowman",
		Slots = {
			{ Type = "Looker", DX = 0, DH = 0 },
			{ Type = "Frosty", DX = 1, DH = -1 },
			{ Type = "Frosty", DX = 1, DH = 1 },
		},
	} :: TargetCombo,
	--10% capacity and event bee pollen
	FurryFriends = {
		Name = "Furry Friends",
		Slots = {
			{ Type = "Tabby", DX = 0, DH = 0 },
			{ Type = "Bear", DX = 1, DH = -1 },
			{ Type = "Puppy", DX = 2, DH = 0 },
		},
	} :: TargetCombo,
}

--What guides agree on before there are mythic bees: music and baby for tokens, bubble and frosty for blue pollen, and
--one of everything that makes a cheap combo. Gifted types count for the star amulet, so most types have a place.
const GROWTH: { [string]: number? } = {
	Music = 5,
	Baby = 4,
	Bubble = 7,
	Frosty = 5,
	Diamond = 4,
	Shocked = 3,
	Cool = 2,
	Bucko = 2,
	Bumble = 2,
	Demon = 1,
	Ninja = 2,
	Looker = 1,
	Hasty = 1,
	Stubborn = 1,
	Commander = 1,
	Festive = 1,
}
const GROWTH_COMBOS =
	{ COMBOS.EvaporHate, COMBOS.BlueTeamGo, COMBOS.BloatBuddies, COMBOS.BigSnowman, COMBOS.FurryFriends }

--red gear and planters that only pay off for other hives
const NEVER: { [string]: boolean? } = { ["Coconut Belt"] = true, ["Tide Popper"] = true, ["Gummy Mask"] = true }
const NEVER_FUZZY: { [string]: boolean? } = { ["Coconut Belt"] = true, ["Tide Popper"] = true }

--Every ornament has 25% convert rate and 25% capacity in the field of the NPC, the rest is from the game files. The
--order is a judgement, nobody measured them against each other.
--Bucko: blue flower, pine tree and 15% bubble pollen. Black: 5% honey from all pollen. Spirit: 5% ability pollen.
--Mother: 10% gathered pollen. Science: 25% convert rate at the hive. Panda: bamboo and 5% attack. Brown: 20% bomb pollen.
--Dapper: 5% nectar. Onett: 20% tool pollen. Polar: 3% colorless bee pollen. Riley: red fields and 15% flame pollen.
const BLUE_PRESENTS = {
	"Bucko Bee",
	"Black Bear",
	"Spirit Bear",
	"Mother Bear",
	"Science Bear",
	"Panda Bear",
	"Brown Bear",
	"Dapper Bear",
	"Onett",
	"Polar Bear",
	"Riley Bee",
}
--fuzzy bees pollinate with bombs and the hive has no bubbles in the end
const FUZZY_PRESENTS = {
	"Brown Bear",
	"Black Bear",
	"Spirit Bear",
	"Polar Bear",
	"Mother Bear",
	"Science Bear",
	"Bucko Bee",
	"Dapper Bear",
	"Panda Bear",
	"Onett",
	"Riley Bee",
}

const Targets: { [string]: Target } = {
	["Tad Alt"] = {
		Name = "Tad Alt",
		Info = "Supports a blue main with frogs, bubbles and pollination.",
		--a tadpole alt from a 2026 guide, two of them for the combos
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
			Music = 2,
			Bumble = 1,
		},
		Filler = "Tadpole",
		Fillers = 7,
		Growth = GROWTH,
		Combos = { COMBOS.HyperPop, COMBOS.EmboldeningSong },
		GrowthCombos = GROWTH_COMBOS,
		Slots = 45,
		SlotsMax = 50,
		Level = 12,
		SupportGear = { "Bubble Wand", "Diamond Mask", "Gummy Boots", "Hasty Guard", "Crimson Guard" },
		Must = { "Diamond Mask" },
		Skip = NEVER,
		Passives = { "Pop Star", "Scorching Star" },
		Supports = true,
		Presents = BLUE_PRESENTS,
	},
	["Fuzzy Alt"] = {
		Name = "Fuzzy Alt",
		Info = "Pollinates fields for another account, mostly for red and white hives.",
		Final = {
			Shocked = 4,
			Music = 3,
			Baby = 2,
			Hasty = 1,
			Looker = 1,
			Commander = 1,
			Ninja = 1,
			Stubborn = 1,
			Demo = 2,
			Bomber = 1,
			Festive = 1,
			Buoyant = 2,
		},
		Filler = "Fuzzy",
		Fillers = 10,
		Growth = GROWTH,
		Combos = {},
		GrowthCombos = GROWTH_COMBOS,
		Slots = 45,
		SlotsMax = 50,
		Level = 12,
		--more goo with the gummy mask, guides give a fuzzy alt the same two guards
		SupportGear = { "Bubble Wand", "Gummy Mask", "Hasty Guard", "Looker Guard" },
		Must = { "Gummy Mask" },
		Skip = NEVER_FUZZY,
		Passives = { "Scorching Star", "Pop Star" },
		Supports = true,
		Presents = FUZZY_PRESENTS,
	},
	["Guiding Alt"] = {
		Name = "Guiding Alt",
		Info = "Gets a star amulet with Guiding Star and boosts fields for another account.",
		--no mythic bees needed, the passive does everything
		Final = GROWTH,
		Filler = nil,
		Fillers = 0,
		Growth = GROWTH,
		Combos = GROWTH_COMBOS,
		GrowthCombos = GROWTH_COMBOS,
		Slots = 40,
		SlotsMax = 45,
		Level = 9,
		SupportGear = { "Bubble Wand", "Diamond Mask", "Hasty Guard", "Bomber Guard" },
		--the passive is the whole point, gear is only bought when it pays for itself
		Must = {},
		Skip = NEVER,
		Passives = { "Guiding Star", "Scorching Star" },
		NeedsPassive = true,
		Supports = true,
		Presents = BLUE_PRESENTS,
	},
	["Tide Account"] = {
		Name = "Tide Account",
		Info = "Its own blue hive that earns for itself and gets Tide Popper.",
		--level 15 to 17 from the blue hive guides, one of every gifted bonus that helps blue
		Final = {
			Tadpole = 10,
			Music = 4,
			Baby = 2,
			Diamond = 4,
			Shocked = 1,
			Bucko = 1,
			Cool = 1,
			Bumble = 2,
			Commander = 1,
			Looker = 1,
			Stubborn = 1,
			Ninja = 1,
			Basic = 1,
			Festive = 1,
		},
		Filler = "Buoyant",
		Fillers = 15,
		Growth = GROWTH,
		Combos = { COMBOS.HyperPop, COMBOS.EmboldeningSong, COMBOS.FurryFriends },
		GrowthCombos = GROWTH_COMBOS,
		Slots = 50,
		SlotsMax = 50,
		Level = 15,
		SupportGear = {},
		Must = { "Diamond Mask", "Petal Belt", "Coconut Canister", "Gummy Boots", "Tide Popper" },
		Skip = { ["Gummy Mask"] = true },
		Passives = { "Pop Star", "Star Shower", "Guiding Star" },
		NeedsPassive = true,
		Supports = false,
		Presents = BLUE_PRESENTS,
		QuestPool = "Bucko Bee",
		Quests = 250,
	},
}

const DEFAULT = "Tad Alt"

return {
	DEFAULT = DEFAULT,
	List = { "Tad Alt", "Fuzzy Alt", "Guiding Alt", "Tide Account" },
	Get = function(name: string?): Target
		return Targets[name or DEFAULT] or Targets[DEFAULT]
	end,
}
