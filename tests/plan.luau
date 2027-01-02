--!nocheck
-- What autopilot saves a Spirit Petal for:  lune run tests/plan.luau
local fs = require("@lune/fs")
local luau = require("@lune/luau")

local function load_module(name: string, stubs)
	local env = {
		require = function(path)
			return stubs[path] or error(`{path} isn't there`)
		end,
	}
	return luau.load(fs.readFile(`src/features/autopilot/{name}.luau`), { debugName = name, environment = env })()
end

local Model = load_module("model", {})
local Plan = load_module(
	"plan",
	setmetatable({}, {
		__index = function()
			return {}
		end,
	})
)
local target = {
	Name = "Test",
	Final = {},
	Growth = {},
	Combos = {},
	GrowthCombos = {},
	Fillers = 0,
	Slots = 45,
	SlotsMax = 50,
	Level = 12,
	SupportGear = {},
	Must = { "Petal Belt" },
	Skip = {},
}
Plan.SetTarget(target, Model.Gear)

assert(Plan.IsPetalSaved({}, 0), "the wand must wait without a petal")
assert(Plan.IsPetalSaved({}, 1), "the first petal is for the belt")
assert(not Plan.IsPetalSaved({}, 2), "two petals are enough for both")
assert(not Plan.IsPetalSaved({ ["Petal Belt"] = true }, 1), "the next petal is for the wand")
assert(not Plan.IsPetalSaved({ ["Coconut Belt"] = true }, 1), "a better belt needs no petal")
target.Must = {}
Plan.SetTarget(target, Model.Gear)
assert(not Plan.IsPetalSaved({}, 1), "an account that doesn't need the belt buys the wand first")
print("ok   the first Spirit Petal goes to the right item")
