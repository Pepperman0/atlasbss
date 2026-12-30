const Types = require("@s/types")
const Manager = require("@s/core/manager")
const State = require("@s/state")

const Config = require("@s/core/config")
const StateConfig = Config.State

const Movement = require("@s/movement")
const GetPath = require("@s/movement/pathfinding").GetPath
const Trip = require("@s/features/trip")
const Shops = require("@s/movement/shops")

const Remotes = require("@s/remotes")
const Toys = require("@s/features/toys")
const WindShrine = require("@s/features/wind_shrine")

local next_wake, next_wealth_wake = 0, 0
local gummy_platform: BasePart?

const failures: { [string]: number } = {}
const retry_at: { [string]: number } = {}

const function toy_failed(name: string)
	const times = (failures[name] or 0) + 1
	failures[name] = times
	retry_at[name] = os.clock() + math.min(60 * 2 ^ (times - 1), 1800)
end

type Route = {
	Name: string,
	Waypoints: Types.Path?,
}

const toy_configs: { [string]: string } = {
	["Wealth Clock"] = "wealth_clock",
	Honeystorm = "honeystorm",
	["Sprout Summoner"] = "sprout_summoner",
	["Mythic Meteor Shower"] = "meteor",

	["Beesmas Feast"] = "beesmas_feast",
	["Honeyday Candles"] = "candles",
	["Gingerbread House"] = "gingerbread_house",
	["Onett's Lid Art"] = "onett_lid_art",
	Samovar = "samovar",
	Stockings = "stockings",
	["Snow Machine"] = "snow_machine",

	["Blueberry Dispenser"] = "dispenser_blueberry",
	["Honey Dispenser"] = "dispenser_honey",
	["Strawberry Dispenser"] = "dispenser_strawberry",
	["Treat Dispenser"] = "dispenser_treat",
	["Coconut Dispenser"] = "dispenser_coconut",
	["Free Ant Pass Dispenser"] = "dispenser_antpass",
	["Free Robo Pass Dispenser"] = "dispenser_robopass",
	["Free Royal Jelly Dispenser"] = "dispenser_royaljelly",
	["Glue Dispenser"] = "dispenser_glue",

	["Memory Match"] = "memorymatch_basic",
	["Mega Memory Match"] = "memorymatch_mega",
	["Night Memory Match"] = "memorymatch_night",
	["Extreme Memory Match"] = "memorymatch_extreme",
	["Winter Memory Match"] = "memorymatch_winter",
	["Sticker Printer"] = "printer",
	["Wind Shrine"] = "windshrine",

	--["Gummy Beacon"] = "gummy_beacon_activate",
	--["Sticker Stack"] = "stacker",
	--["Dapper Shop"] = "dapper",
}

const wealth_config = {
	["Wealth Clock"] = toy_configs["Wealth Clock"],
}

const function get_ready(data: Types.ClientStatCache, wealth_only: boolean?): ({ [string]: Types.Toy }, number)
	const ready = {}
	local cooldown = 300
	const configs = if wealth_only then wealth_config else toy_configs

	for name, config_key in configs do
		if not Config.Values[config_key] then
			continue
		end

		const toy = if name == "Wind Shrine"
			then workspace.NPCs:FindFirstChild(name)
			else workspace.Toys:FindFirstChild(name)
		const p = if toy then toy:FindFirstChild("Platform") else nil
		const platform = if p and p:IsA("BasePart") then p else nil

		if toy and platform then
			const retry_cooldown = (retry_at[name] or 0) - os.clock()
			const remaining = math.max(Toys.GetCooldown(name, toy, data), retry_cooldown)

			if remaining > 0 then
				cooldown = math.min(cooldown, remaining)
			else
				ready[name] = {
					Instance = toy,
					Position = platform.Position,
				}
			end
		end
	end

	return ready, cooldown
end

const function get_target(name: string, toy: Types.Toy): Vector3?
	if name ~= "Glue Dispenser" or (State.Root.Position - toy.Position).Magnitude <= 500 then
		return toy.Position
	end

	--the way to it starts with the gummy bee
	if not gummy_platform then
		const claimer = workspace.Toys:FindFirstChild("Gummy Bee Claimer")
		const platform = if claimer then claimer:FindFirstChild("Platform") else nil
		gummy_platform = if platform and platform:IsA("BasePart") then platform else nil
	end

	return if gummy_platform then gummy_platform.Position else nil
end

const function get_stops(ready: { [string]: Types.Toy }): { Trip.Stop }
	const stops: { Trip.Stop } = {}

	for name, toy in ready do
		const target = get_target(name, toy)
		if target then
			table.insert(stops, {
				Task = "toys",
				Position = target,
				Item = name,
				--the night is short
				Urgent = name == "Night Memory Match",
			})
		end
	end
	return stops
end

const function get_route(planned: { Trip.Stop }, ready: { [string]: Types.Toy }): Route?
	for _, stop in planned do
		const name: string = stop.Item
		const start_pos, target = State.Root.Position, stop.Position

		if name == "Glue Dispenser" or (start_pos - target).Magnitude <= 9 then
			return { Name = name }
		end

		const path = GetPath(start_pos, target, StateConfig.cannon, StateConfig.jump_shortcuts)
		if path then
			return { Name = name, Waypoints = path }
		end

		toy_failed(name)
		ready[name] = nil
	end

	return nil
end

Trip.Register("toys", function()
	const stops = get_stops((get_ready(Remotes.Cache())))
	if #stops > 0 then
		next_wake = 0
	end
	return stops
end)

Manager.Add("toys", function(context, rbc)
	const wealth_only = rbc == true
	const wake = if wealth_only then next_wealth_wake else next_wake

	if os.clock() < wake then
		return true
	end

	local ready, cooldown = get_ready(Remotes.Cache(), wealth_only)

	while next(ready) and not context.Cancelled do
		const in_cave = (State.Root.Position - Shops.GummyBearShop).Magnitude < 500
		if in_cave and not ready["Glue Dispenser"] and not Movement.GummyLeave() then
			return false
		end

		local route: Route?
		if in_cave and ready["Glue Dispenser"] then
			route = { Name = "Glue Dispenser" }
		else
			const stops = get_stops(ready)
			const planned = if wealth_only or #stops == 0 then stops else Trip.Plan("toys", stops)

			if not planned then
				return false
			end
			route = get_route(planned, ready)
		end

		if not route then
			break
		end

		const toy = ready[route.Name]
		const name = route.Name
		ready[name] = nil

		if not Toys.DoToy(name, toy, route.Waypoints) then
			if not context.Cancelled then
				toy_failed(name)
			end
			return false
		end
		failures[name] = nil
		--some toys take a moment until their cooldown starts, or did not activate
		retry_at[name] = os.clock() + 30

		--more can be ready since the trip started
		if not next(ready) then
			ready, cooldown = get_ready(Remotes.Cache(), wealth_only)
		end
	end

	if context.Cancelled then
		return false
	end

	if wealth_only then
		next_wealth_wake = os.clock() + cooldown
	else
		next_wake = os.clock() + cooldown
	end

	return true
end, nil, { "Passive" })

const function refresh(value: Types.ConfigValue?, _old: Types.ConfigValue?, loaded: boolean?)
	if value == true and not loaded then
		Config.Set("toys_enabled", true, true)
	end

	table.clear(failures)
	table.clear(retry_at)

	next_wake, next_wealth_wake = 0, 0
	Manager.Cancel("toys", StateConfig.toys_enabled, State.Task1, "Cancelled", true)
end

refresh()
Config.OnChange("toys_enabled", refresh)

for _, key in toy_configs do
	Config.OnChange(key, refresh)
end

const function recheck()
	next_wake, next_wealth_wake = 0, 0
	Manager.Cancel("toys", StateConfig.toys_enabled, State.Task1, "Cancelled", true)
end

Config.OnChange("printer_eggs", recheck)
Config.OnChange("windshrine_amount", recheck)

Config.OnChange("windshrine_item", function(value, _, loaded)
	const notify = State.Notify
	if not loaded and notify and not WindShrine.FindItem() then
		notify("Wind Shrine", `"{value}" can't be donated`, { Type = "error" })
	end
	recheck()
end)

Config.OnChange("check_gingerbread_house", require("@s/features/gingerbread_house"))

return nil
