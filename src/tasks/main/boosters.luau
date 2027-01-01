const Manager = require("@s/core/manager")
const Config = require("@s/core/config")
const StateConfig = Config.State

const State = require("@s/state")
const Context = State.Context

const Remotes = require("@s/remotes")
const Toys = require("@s/features/toys")

const CHECK_INTERVAL = 15
const RETRY_COOLDOWN = 300

--dice and glitter aren't done yet
const BOOSTERS = { "Blue Field Booster", "Red Field Booster", "Field Booster" }

local next_check = 0
const retry_at: { [string]: number? } = {}

Manager.Add("boosters", function(): boolean
	if os.clock() < next_check then
		return true
	end

	next_check = os.clock() + CHECK_INTERVAL

	for _, name in BOOSTERS do
		const toy = if StateConfig.boosters_allowed[name] then workspace.Toys:FindFirstChild(name) else nil
		const platform = if toy then toy:FindFirstChild("Platform") else nil

		if
			not toy
			or not platform
			or not platform:IsA("BasePart")
			or os.clock() < (retry_at[name] or 0)
			or Toys.GetCooldown(name, toy, Remotes.Cache()) > 0
		then
			continue
		end

		retry_at[name] = os.clock() + RETRY_COOLDOWN
		Toys.DoToy(name, { Instance = toy, Position = platform.Position })
		return Context.Cancelled ~= true
	end

	return true
end, { "Passive" })

const function refresh()
	next_check = 0
	table.clear(retry_at)
	Manager.Cancel("boosters", StateConfig.boosters_enabled, State.Task1, "Cancelled", true)
end

refresh()
Config.OnChange("boosters_enabled", refresh)
Config.OnChange("boosters_allowed", refresh)

return nil
