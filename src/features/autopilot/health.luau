const Types = require("@s/types")
const Remotes = require("@s/remotes")
const Services = require("@s/services")
const Player = Services.LocalPlayer
const ReplicatedStorage = Services.ReplicatedStorage

const Plan = require("@s/features/autopilot/plan")
const Bees = require("@s/features/autopilot/bees")
const Shop = require("@s/features/autopilot/shop")
const Report = require("@s/features/autopilot/report")
const Stats = require("@s/features/autopilot/stats")
const Limits = require("@s/features/autopilot/limits")

const VERSION_PATH = `atlas/_autopilot_version_{Player.UserId}.txt`

const FAIL_COOLDOWN = 600
const MAX_COOLDOWN = 6 * 3600
const ALERT_FAILS = 3
--then it's off until the next start, something in the game has probably changed
const MAX_FAILS = 6

type Check = {
	--the name that skips this part of autopilot
	read Key: string,
	read Name: string,
	read Events: { string }?,
	read Toy: string?,
	read Items: { string }?,
}

const checks: { Check } = {
	{ Key = "shop", Name = "Buying", Events = { "ItemPackageEvent" } },
	{ Key = "hatch", Name = "Hatching and feeding", Events = { "ConstructHiveCellFromEgg" }, Items = { "RoyalJelly" } },
	{ Key = "roll_mythic", Name = "Mythic rolls", Events = { "PlayerSettingsEvent", "AutoJellyCancel" } },
	{ Key = "roll_gifted", Name = "Gifted rolls", Events = { "PlayerSettingsEvent", "AutoJellyCancel" } },
	{ Key = "gift", Name = "Gifting", Events = { "AutoJellyCancel" }, Items = { "StarTreat", "Blueberry" } },
	{
		Key = "mutate",
		Name = "Mutating",
		Events = { "GetBondToLevel", "AutoJellyCancel" },
		Items = { "Neonberry", "Bitterberry" },
	},
	{ Key = "beequip", Name = "Beequips", Events = { "BeequipEvent" } },
	{ Key = "swap", Name = "Combos", Events = { "SwapHiveSlots" }, Items = { "Slot-Swapper" } },
	{ Key = "boosts", Name = "Boost items", Events = { "PlayerActivesCommand" } },
	{ Key = "blender", Name = "Blender", Events = { "BlenderCommand" }, Toy = "Blender" },
	{ Key = "Nectar Condenser", Name = "Vials", Events = { "NectarCondenser" }, Toy = "Nectar Condenser" },
	{
		Key = "shrine",
		Name = "Wind Shrine",
		Events = { "WindShrineDonation", "WindShrineTrigger" },
		Toy = "Wind Shrine",
	},
}

--parts that don't work in this version of the game
const disabled: { [string]: string? } = {}
const given_up: { [string]: boolean? } = {}
const fails: { [string]: { Count: number, Last: number }? } = {}

const function get_problem(check: Check): string?
	for _, name in check.Events or {} do
		if not Remotes.Events:FindFirstChild(name) then
			return `{name} is missing`
		end
	end

	for _, name in check.Items or {} do
		if not Remotes.EggTypes[name :: Types.EggTypeName] then
			return `{name} doesn't exist anymore`
		end
	end

	--the wind shrine is an npc
	const toy = if check.Toy
		then workspace.Toys:FindFirstChild(check.Toy) or workspace.NPCs:FindFirstChild(check.Toy)
		else nil
	if check.Toy and not (toy and toy:FindFirstChild("Platform")) then
		return `the {check.Toy} is missing`
	end
	return nil
end

const function get_old_version(): string?
	const ok, version = pcall(function()
		return if isfile(VERSION_PATH) then readfile(VERSION_PATH) else nil
	end)
	return if ok then version else nil
end

--- Checks that everything autopilot needs still exists in the game and turns off the parts that don't work.
--- Returns how many parts are off.
const function Check(): number
	table.clear(disabled)
	table.clear(fails)
	table.clear(given_up)

	const version = tostring(game.PlaceVersion)
	const old_version = get_old_version()
	if old_version and old_version ~= version then
		Report.Alert(`The game updated ({old_version} to {version}), checking everything`)
	end
	pcall(writefile, VERSION_PATH, version)
	Report.Write("INFO", `Game version {version}`)

	local count = 0
	const function disable(key: string, name: string, problem: string)
		count += 1
		disabled[key] = problem
		Report.Write("ERROR", `{name} turned off: {problem}`)
		Report.Alert(`{name} turned off: {problem}`)
	end

	for _, check in checks do
		const ok, problem = pcall(get_problem, check)
		if not ok or problem then
			disable(check.Key, check.Name, tostring(problem))
		end
	end

	--a renamed setting would make a roll use up all the jelly
	const ok, tools = pcall(function(): any
		return require(ReplicatedStorage.AutoJellyTools) :: any
	end)
	if
		not ok
		or tools.BEE_TYPE_SETTING ~= "RollToBeeType"
		or tools.STOP_RARITY_SETTING ~= "RollToBeeTypeStopRarity"
		or tools.IGNORE_HIGHER_SETTING ~= "RollToBeeTypeIgnoreHigher"
	then
		for _, key in { "roll_mythic", "roll_gifted" } do
			if not disabled[key] then
				disable(key, key, "Auto-Jelly works differently now")
			end
		end
	end

	--the plan would chase bees or gear that don't exist
	const rarities = Bees.GetPlannedRarities()
	for name in Plan.Quotas do
		if rarities[name] == "Event" and name ~= "Festive" then
			Report.Write("WARN", `{name} Bee wasn't found`)
		end
	end

	const missing: { string } = {}
	for _, gear in Plan.Gear do
		if not Shop.Find(gear.Name) then
			table.insert(missing, gear.Name)
		end
	end
	if #missing > 0 then
		--skipped while buying
		Report.Write("WARN", `Not in any shop: {table.concat(missing, ", ")}`)
	end

	Report.Write("INFO", `Self-check done, {count} of {#checks} parts are off`)
	return count
end

const function IsDisabled(key: string): boolean
	return disabled[key] ~= nil or Limits.IsOff(key)
end

const function GetDisabled(): { string }
	const names: { string } = {}
	for _, check in checks do
		if disabled[check.Key] then
			table.insert(names, check.Name)
		end
	end
	for name in given_up do
		if not table.find(names, name) then
			table.insert(names, name)
		end
	end
	return names
end

--- Seconds to wait after something failed, doubles every time it fails again
const function Fail(key: string): number
	Stats.Count("Fails", key)
	const now = os.clock()
	const old = fails[key]
	const entry = if old and now - old.Last <= MAX_COOLDOWN * 2 then old else { Count = 0, Last = now }
	fails[key] = entry

	entry.Count += 1
	entry.Last = now
	const cooldown = math.min(FAIL_COOLDOWN * 2 ^ (entry.Count - 1), MAX_COOLDOWN)
	Report.Write("WARN", `{key} failed {entry.Count} times, trying again in {math.round(cooldown / 60)} minutes`)

	if entry.Count == ALERT_FAILS then
		Report.Alert(`{key} failed {ALERT_FAILS} times in a row`)
	elseif entry.Count == MAX_FAILS then
		disabled[key] = `failed {MAX_FAILS} times in a row`
		given_up[key] = true
		Report.Alert(`{key} failed {MAX_FAILS} times in a row, leaving it alone until the next start`)
	end
	return cooldown
end

const function Succeed(key: string)
	fails[key] = nil
end

return {
	Check = Check,
	IsDisabled = IsDisabled,
	GetDisabled = GetDisabled,
	Fail = Fail,
	Succeed = Succeed,
}
