--!nocheck
-- What autopilot learns from buying gear:  lune run tests/rates.luau
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local serde = require("@lune/serde")

local SAVE_PATH = "atlas/_autopilot_rates_1.json"
local files = {}
local now = 0
local source = fs.readFile("src/features/autopilot/rates.luau")

--- One session. `play` farms for some hours with this much honey per hour.
local state = { Active = true, Task1 = { Name = "set_field" }, FarmingFieldName = "Pine Tree Forest" }
local function start()
	local honey = { Value = 0 }
	local per_hour = 0
	local notes = {}
	local loop: thread
	local stubs = {
		["@s/state"] = state,
		["@s/core/tasks"] = {
			Add = function(_, fn)
				loop = coroutine.create(fn)
				assert(coroutine.resume(loop))
			end,
			Cancel = function() end,
		},
		["@s/remotes"] = {
			Cache = function()
				return { Eggs = {} }
			end,
		},
		["@s/features/autopilot/stats"] = {
			Compare = function()
				return {}, {}
			end,
			Sample = function() end,
			TakeBought = function() end,
			Count = function() end,
			Note = function(text)
				table.insert(notes, text)
			end,
		},
		["@s/utils/format"] = { FormatNum = tostring },
		["@s/services"] = {
			LocalPlayer = { UserId = 1, CoreStats = { Honey = honey } },
			HttpService = {
				JSONEncode = function(_, value)
					return serde.encode("json", value)
				end,
				JSONDecode = function(_, text)
					return serde.decode("json", text)
				end,
			},
		},
	}
	local env = setmetatable({
		require = function(path)
			return assert(stubs[path], path)
		end,
		os = {
			clock = function()
				return now
			end,
		},
		task = {
			wait = function(seconds)
				now += seconds
				honey.Value += per_hour * seconds / 3600
				coroutine.yield()
			end,
		},
		isfile = function(path)
			return files[path] ~= nil
		end,
		readfile = function(path)
			return files[path]
		end,
		writefile = function(path, text)
			files[path] = text
		end,
	}, { __index = getfenv and getfenv() or _G })
	for name, value in { math = math, string = string, table = table, type = type, pcall = pcall, tostring = tostring } do
		env[name] = value
	end

	local Rates = luau.load(source, { debugName = "rates", environment = env, injectGlobals = true })()
	Rates.Start()
	return Rates,
		function(hours: number, rate: number)
			per_hour = rate
			for _ = 1, hours * 360 do
				assert(coroutine.resume(loop))
			end
		end,
		notes
end

local function near(name: string, value: number, expected: number)
	assert(math.abs(value - expected) < 0.02, `{name}: expected {expected}, got {value}`)
	print(`ok   {name}`)
end

-- a tool that gave a quarter of what was promised
local Rates, play, notes = start()
near("nothing is known at first", Rates.Correct("Tool", 0.4), 0.4)
play(1, 100e6)
Rates.AddPurchase("Tool", 0.4)
play(0.5, 110e6)
assert(#notes == 0, "measured too early")

-- it rejoins before that was measured
Rates, play, notes = start()
play(0.4, 110e6)
assert(#notes == 0, "measured right after a rejoin")
play(0.4, 110e6)
assert(#notes == 1, "the purchase was lost in the rejoin")
print("ok   a rejoin doesn't lose a purchase")
near("the same kind is worth less now", Rates.Correct("Tool", 0.4), 0.4 * 0.75)
near("other kinds barely change", Rates.Correct("Hat", 0.4), 0.4 * (1 - 0.25 * 0.25))

-- a hat that was better than promised
play(1, 110e6)
Rates.AddPurchase("Hat", 0.1)
play(1.2, 150e6)
near("a good hat counts for hats", Rates.Correct("Hat", 0.4), 0.4 * 1.25)
near("and not for tools", Rates.Correct("Tool", 0.4), 0.4 * 0.75)

-- what older releases saved
files[SAVE_PATH] = serde.encode("json", { ["@Gains"] = { Hours = 3, Honey = 2, Items = {} } })
Rates, play = start()
near("old save files still load", Rates.Correct("Tool", 0.4), 0.4 * (1 - 0.25 / 3))

-- a hive that changes its color
play(1, 100e6)
Rates.AddPurchase("Boots", 0.4)
Rates.ForgetFields()
play(2, 50e6)
near("a color change isn't blamed on gear", Rates.Correct("Boots", 0.4), 0.4 * (1 - 0.25 / 3))

--a field that was farmed by a much weaker hive
files, now = {}, 0
Rates, play, notes = start()
Rates.SetStrength(1)
play(3, 50e6)
near("a field makes what was measured", Rates.GetHoney("Pine Tree Forest") / 50e6, 1)
Rates.SetStrength(10)
play(1.5, 500e6)
assert(
	Rates.GetHoney("Pine Tree Forest") > 400e6,
	`a hive that grew is still judged by its old honey: {Rates.GetHoney("Pine Tree Forest")}`
)
print("ok   a hive that grew isn't judged by its old honey")

--Farming one field for hours makes the whole income. What one field makes next to another must not depend on that.
files, now = {}, 0
Rates, play, notes = start()
Rates.SetStrength(1)
play(3, 1000e6)
state.FarmingFieldName = "Sunflower Field"
play(3, 150e6)
near("a weak field stays a weak one", Rates.GetHoney("Sunflower Field") / Rates.GetHoney("Pine Tree Forest"), 0.15)
state.FarmingFieldName = "Pine Tree Forest"
