--!nocheck
-- Starts the built script in a fake game and checks that it gets going and stays up. Run it from the repository folder:
--   lune run .vscode/build.luau
--   lune run tests/startup.luau                 every account
--   lune run tests/startup.luau "already on"    only one of them
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")
local task = require("@lune/task")

--what ships. Another file can be tested with ATLAS_SCRIPT.
local SCRIPT = process.env.ATLAS_SCRIPT or "dist/script.luau"
--the script calls a start good after 120 seconds
local SECONDS = 150
local BOOT_PATH = "atlas/_autopilot_boot.txt"
--shown by the script when something of its own broke
local BROKEN =
	{ "^Task Failed", "^Task Error", "^Action Failed", "^Failed to", "^Config action failed", "^Autofarm not started" }
--what can't work without the internet
local EXPECTED = { "HTTP 404", "no internet" }

local TARGETS = { "Blue Main", "Tad Alt", "Fuzzy Alt", "Guiding Alt", "Tide Account", "Red Main", "White Main" }

type Account = {
	Name: string,
	Settings: any,
	--a settings file that can't be read
	Broken: string?,
	--Start was pressed for this target, so it's allowed to buy and hatch
	Started: string?,
	--more files from an earlier run
	Files: { [string]: string }?,
	--nobody pressed Start, so the plan must still be waiting at the end
	Waiting: boolean?,
	--what a new account has for its first bee, and if it should be used or left until Start was pressed
	Starter: string?,
	Hatches: boolean?,
	Bees: number,
	Level: number,
	Honey: number,
}

local ON = { autopilot = true, autofarm = true }
local ACCOUNTS: { Account } = {
	{ Name = "first start", Bees = 25, Level = 8, Honey = 1e7 },
	{
		Name = "rejoin without start",
		Settings = ON,
		Files = { ["atlas/_autopilot_version_1234567.txt"] = "1" },
		Waiting = true,
		Bees = 25,
		Level = 8,
		Honey = 1e9,
	},
	{
		Name = "started by an old release",
		Settings = {
			autopilot = true,
			autofarm = true,
			autopilot_rule = "Only If Needed",
			autopilot_data = true,
			autopilot_data_name = true,
		},
		Started = "Tad Alt",
		Waiting = true,
		Bees = 25,
		Level = 8,
		Honey = 1e9,
	},
	{ Name = "already on", Settings = ON, Bees = 25, Level = 8, Honey = 1e7 },
	{
		Name = "no bees, jelly",
		Settings = ON,
		Started = "Tad Alt",
		Starter = "BasicBeeJelly",
		Hatches = true,
		Bees = 0,
		Level = 1,
		Honey = 0,
	},
	{
		Name = "no bees, egg",
		Settings = ON,
		Started = "Tad Alt",
		Starter = "BasicBee",
		Hatches = true,
		Bees = 0,
		Level = 1,
		Honey = 0,
	},
	{
		Name = "no bees without start",
		Settings = ON,
		Starter = "BasicBeeJelly",
		Hatches = false,
		Bees = 0,
		Level = 1,
		Honey = 0,
	},
	{ Name = "new account", Settings = ON, Started = "Tad Alt", Bees = 1, Level = 1, Honey = 0 },
	{ Name = "late account", Settings = ON, Started = "Tad Alt", Bees = 50, Level = 16, Honey = 1e12 },
	{
		Name = "old settings",
		--settings that were removed or had another type in an older release
		Settings = {
			autopilot = true,
			autofarm = true,
			removed_setting = true,
			autopilot_target = "Gone",
			autopilot_speed = 5,
		},
		Bees = 25,
		Level = 8,
		Honey = 1e7,
	},
	{
		Name = "guiding alt with one old field",
		Settings = {
			autopilot = true,
			autofarm = true,
			autopilot_target = "Guiding Alt",
			autopilot_star_field = "Spider Field",
		},
		Started = "Guiding Alt",
		Bees = 30,
		Level = 9,
		Honey = 1e9,
	},
	{
		Name = "guiding alt with locked fields",
		Settings = {
			autopilot = true,
			autofarm = true,
			autopilot_target = "Guiding Alt",
			autopilot_star_field = { ["Pepper Patch"] = true, ["Bamboo Field"] = true },
		},
		Started = "Guiding Alt",
		Bees = 20,
		Level = 7,
		Honey = 1e8,
	},
	{ Name = "broken settings file", Broken = "{ not json", Bees = 25, Level = 8, Honey = 1e7 },
}
for _, target in TARGETS do
	table.insert(ACCOUNTS, {
		Name = target,
		Settings = { autopilot = true, autofarm = true, autopilot_target = target },
		Started = target,
		Bees = 30,
		Level = 9,
		Honey = 1e9,
	})
end

local function matches(text: string, patterns: { string }): boolean
	for _, pattern in patterns do
		if string.find(text, pattern) then
			return true
		end
	end
	return false
end

local function test(account: Account): { string }
	local files = {}
	if account.Settings then
		files["atlas/default.json"] = serde.encode("json", account.Settings)
	elseif account.Broken then
		files["atlas/default.json"] = account.Broken
	end

	if account.Started then
		files["atlas/_autopilot_started_1234567.txt"] = account.Started
	end

	for path, text in account.Files or {} do
		files[path] = text
	end

	local Game = require("./fake_game")({
		Files = files,
		Bees = account.Bees,
		Level = account.Level,
		Honey = account.Honey,
		Starter = account.Starter,
	})
	Game.Start(fs.readFile(SCRIPT), "script")
	Game.Run(SECONDS)

	local problems = {}
	local function add(text: string)
		if not table.find(problems, text) then
			table.insert(problems, text)
		end
	end
	if not Game.Globals.atlas then
		add("The menu never opened")
	end
	if files[BOOT_PATH] ~= "0" then
		add(`The start was never finished, {BOOT_PATH} is {files[BOOT_PATH]}`)
	end
	local started = files["atlas/_autopilot_started_1234567.txt"]
	if account.Waiting and started then
		add(`The plan for {started} started without anyone pressing Start`)
	elseif account.Started and not account.Waiting and started ~= account.Started then
		add("The plan isn't started anymore")
	end
	if account.Hatches ~= nil then
		local hatched = false
		for _, text in Game.Texts do
			hatched = hatched or string.find(text, `Hatching {account.Starter}`, 1, true) ~= nil
		end
		if hatched ~= account.Hatches then
			add(if hatched then "It used the first bee without Start" else "It never got the first bee")
		end
	end
	for _, err in Game.Errors do
		add(err)
	end
	for _, list in { Game.Texts, Game.Output } do
		for i, text in list do
			if matches(text, BROKEN) and not matches(text, EXPECTED) and not (account.Broken and i) then
				add(`{text} {list[i - 1] or ""}`)
			end
		end
	end
	if process.env.ATLAS_VERBOSE then
		print(table.concat(Game.Output, "\n"))
	end
	return problems
end

local wanted = process.args[1]
if wanted then
	for _, account in ACCOUNTS do
		if account.Name == wanted then
			local problems = test(account)
			for _, problem in problems do
				print(`  {problem}`)
			end
			process.exit(if #problems > 0 then 1 else 0)
		end
	end
	error(`There is no account "{wanted}"`)
end

--every account gets its own process, nothing can be left over from the one before. A few run at once, GitHub has 4 cores.
local WORKERS = 4
local results = {}
local started, running, failed = 0, 0, 0
while started < #ACCOUNTS or running > 0 do
	if started < #ACCOUNTS and running < WORKERS then
		started += 1
		running += 1
		local index = started
		task.spawn(function()
			local ok, result = pcall(process.exec, "lune", { "run", "tests/startup.luau", ACCOUNTS[index].Name })
			results[index] = if ok then result else { ok = false, stdout = "", stderr = tostring(result) }
			running -= 1
		end)
	else
		task.wait(0.02)
	end
end

for i, account in ACCOUNTS do
	local result = results[i]
	print(`{if result.ok then "ok  " else "FAIL"} {account.Name}`)
	if not result.ok then
		failed += 1
		print(result.stdout .. result.stderr)
	end
end
process.exit(if failed > 0 then 1 else 0)
