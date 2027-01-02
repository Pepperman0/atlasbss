-- Combos that quests ask for, by the id the quest has. Shapes are from combo lists that players made, the game keeps
-- them on the server. Offsets are the same as in targets.luau: columns to the right and half rows up.
const Targets = require("@s/features/autopilot/targets")

const COMBOS: { [string]: Targets.TargetCombo? } = {
	HC332 = {
		Name = "Explosively Cool",
		Slots = {
			{ Type = "Cool", DX = 0, DH = 0 },
			{ Type = "Bomber", DX = 1, DH = -1 },
			{ Type = "Cool", DX = 2, DH = 0 },
		},
	},
	HC376 = {
		Name = "Blue Team Go!",
		Slots = {
			{ Type = "Bucko", DX = 0, DH = 0 },
			{ Type = "Bumble", DX = 1, DH = 1 },
			{ Type = "Cool", DX = 2, DH = 0 },
		},
	},
	HC378 = {
		Name = "The Handsome",
		Slots = {
			{ Type = "Honey", DX = 0, DH = 0 },
			{ Type = "Honey", DX = 1, DH = -1 },
			{ Type = "Honey", DX = 2, DH = -2 },
		},
	},
	HC467 = {
		Name = "Leafy Landmines",
		Slots = {
			{ Type = "Bomber", DX = 0, DH = 0 },
			{ Type = "Looker", DX = 0, DH = 2 },
			{ Type = "Rascal", DX = 1, DH = 1 },
		},
	},
	HC343 = {
		Name = "Mischief Maker",
		Slots = {
			{ Type = "Rascal", DX = 0, DH = 0 },
			{ Type = "Rascal", DX = 0, DH = 2 },
			{ Type = "Rascal", DX = 1, DH = 1 },
		},
	},
	HC375 = {
		Name = "Red Team Go!",
		Slots = {
			{ Type = "Rad", DX = 0, DH = 0 },
			{ Type = "Rascal", DX = 1, DH = -1 },
			{ Type = "Riley", DX = 2, DH = 0 },
		},
	},
	--needs a gummy bee, which is never bought for it
	HC431 = {
		Name = "Goo Unit",
		Slots = {
			{ Type = "Honey", DX = 0, DH = 0 },
			{ Type = "Brave", DX = 1, DH = 1 },
			{ Type = "Gummy", DX = 2, DH = 2 },
		},
	},
}

--- The same shape the other way around, in case a list had it wrong
const function Mirror(combo: Targets.TargetCombo): Targets.TargetCombo
	const slots = {}
	for i, slot in combo.Slots do
		slots[i] = { Type = slot.Type, DX = -slot.DX, DH = slot.DH }
	end
	return { Name = combo.Name, Slots = slots }
end

return {
	List = COMBOS,
	Mirror = Mirror,
}
