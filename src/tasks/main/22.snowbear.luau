const Types = require("@s/types")
const Manager = require("@s/core/manager")

const State = require("@s/state")
const Context = State.Context

const Config = require("@s/core/config")
const StateConfig = Config.State

const Items = require("@s/listeners/state").Items
const Snowballs = Items.Snowball
const Snowbears = Items.Snowbear

const Field = require("@s/movement/field")
const FarmParticle = require("@s/movement").FarmParticle
const Farm = require("@s/tasks").Farm

const Cache = require("@s/remotes").Cache
const ItemLoot = require("@s/features/item_loot")
const Toys = require("@s/features/toys")
const Materials = require("@s/features/materials").Run
const AvoidContext = require("@s/tasks/farm/avoid/settings")
const CheckRange = require("@s/tasks/farm/check_range")
const Hit = require("@s/utils/hit")

const Services = require("@s/services")
const Player = Services.LocalPlayer
const Heartbeat = Services.RunService.Heartbeat
const WaitWhile = Services.WaitWhile

const NAME = "Snowbear"
const FIELD = "Spider Field"

const FIGHT_TIME = 60
const MAX_LOSSES = 2

--bees need the player to be about 24 studs away or closer, but further away leaves more time to dodge
const AVOID_RADIUS = 20
const FIGHT_RANGE = 26
const DODGE_DISTANCE = 40
const DODGE_ANGLES = 24

const LOOT_RANGE = 90

local next_check = 0
local losses = 0

const function find_toy(): Toys.Toy?
	const toy = workspace.Toys:FindFirstChild(NAME)
	const platform = if toy then toy:FindFirstChild("Platform") else nil

	if toy and platform and platform:IsA("BasePart") then
		return { Instance = toy, Position = platform.Position }
	end
	return nil
end

--- Other tasks can wait, the fight is short and leaving it wastes the cooldown
const function is_stopped(): boolean
	if not State.Active or not StateConfig.autofarm or not StateConfig.snowbear then
		return true
	end

	Context.Cancelled = nil
	return false
end

const function find_new(before: { [Instance]: boolean? }): Instance?
	for bear in Snowbears do
		if not before[bear] then
			return bear
		end
	end
	return nil
end

const function is_dead(bear: Instance): boolean
	const humanoid = bear:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.Health <= 0
end

--- Walks to the closest safe spot that is still in range of Snowbear if a snowball is about to land on the player
const function dodge(body: BasePart): boolean
	const start_pos = State.Root.Position
	const field_pos, field_size = State.FieldPosition, State.FieldSize
	const avoid: Types.AvoidMap = { [body] = AVOID_RADIUS }
	local danger = false

	for pos, ball in Snowballs do
		avoid[pos] = ball.Radius
		const dx, dz = pos.X - start_pos.X, pos.Z - start_pos.Z

		if dx * dx + dz * dz < ball.Radius * ball.Radius then
			danger = true
		end
	end

	if not danger or not field_pos or not field_size then
		return false
	end

	const half_x, half_z = field_size.X / 2, field_size.Z / 2

	for distance = 2, DODGE_DISTANCE, 2 do
		local best: Vector3?
		local best_offset = math.huge

		for i = 1, DODGE_ANGLES do
			const angle = i / DODGE_ANGLES * math.pi * 2
			const pos = start_pos + Vector3.new(math.cos(angle) * distance, 0, math.sin(angle) * distance)

			if
				math.abs(pos.X - field_pos.X) <= half_x
				and math.abs(pos.Z - field_pos.Z) <= half_z
				and not Hit(avoid, start_pos, pos)
			then
				const offset = math.abs((pos - body.Position).Magnitude - FIGHT_RANGE)

				if offset < best_offset then
					best = pos
					best_offset = offset
				end
			end
		end

		if best then
			Context.Cancelled2 = nil
			FarmParticle(best, 2)
			return true
		end
	end

	return false
end

--- Also returns where Snowbear was last
const function fight(bear: Instance): ("won" | "lost" | "cancelled", Vector3)
	const body = bear:WaitForChild("HumanoidRootPart", 5)
	if not body or not body:IsA("BasePart") then
		return "lost", State.Root.Position
	end

	const stingers = StateConfig.stingers and StateConfig.stingers_wl[NAME]
	const star_saw = StateConfig.starsaw and StateConfig.starsaw_wl[NAME]
	const end_time = os.clock() + FIGHT_TIME
	local last_pos = body.Position

	while Heartbeat:Wait() do
		if State.Humanoid.Health == 0 then
			Player.CharacterAdded:Wait()
			task.wait(1)
			return "lost", last_pos
		elseif is_dead(bear) then
			return "won", last_pos
		elseif not Snowbears[bear] then
			--it also disappears when the time runs out
			return if os.clock() < end_time - 2 then "won" else "lost", last_pos
		elseif is_stopped() then
			return "cancelled", last_pos
		elseif os.clock() > end_time + 10 then
			return "lost", last_pos
		end

		last_pos = body.Position

		if stingers or star_saw then
			Materials(nil, { Skip = true, Stingers = stingers, StarSaw = star_saw })
		end

		const options: Types.Context = { Origin = last_pos, Range = FIGHT_RANGE }
		const avoid = AvoidContext(options)
		avoid[body] = AVOID_RADIUS

		for pos, ball in Snowballs do
			avoid[pos] = ball.Radius
		end

		if not dodge(body) then
			Farm(options)
		end
	end

	return "cancelled", last_pos
end

Manager.Add("snowbear", function(context)
	if os.clock() < next_check or losses >= MAX_LOSSES or not Field.FieldNames[FIELD] then
		return true
	end

	const toy = find_toy()
	const cooldown = if toy then Toys.GetCooldown(NAME, toy.Instance, Cache()) else 300

	if not toy or cooldown > 0 then
		next_check = os.clock() + math.min(cooldown, 300)
		return true
	end

	const before = table.clone(Snowbears)
	--it also drops snowflakes during the fight, every time it loses some of its health
	ItemLoot.Track()

	--it can get cancelled right after it was summoned
	if not Toys.DoToy(NAME, toy) and Toys.GetCooldown(NAME, toy.Instance, Cache()) <= 0 then
		ItemLoot.Stop()
		if not context.Cancelled then
			next_check = os.clock() + 60
		end
		return false
	end

	local bear: Instance?
	WaitWhile(function()
		bear = find_new(before)
		return not is_stopped() and not bear
	end, 10)

	if not bear then
		ItemLoot.Stop()
		if not context.Cancelled then
			next_check = os.clock() + 60
		end
		return false
	end

	const console = assert(State.Console)
	console.Status(nil, "Fighting", NAME)
	Field.Set(FIELD)

	table.clear(Snowballs)
	const result, last_pos = fight(bear)

	if result == "won" then
		losses = 0
		console.Log("Defeated", NAME)
	elseif result == "lost" then
		losses += 1
		console.Warn("Lost to", NAME)

		if losses >= MAX_LOSSES then
			const notify = assert(State.Notify)
			notify("Auto Snowbear", `Lost {losses} times in a row. Turn it off and on to try again`)
		end
	end

	--after dying the player is back at the hive
	if result ~= "cancelled" and CheckRange(State.Root.Position, last_pos, LOOT_RANGE) then
		ItemLoot.Collect(last_pos, LOOT_RANGE, if result == "won" then os.clock() - 1 else nil)
	end

	ItemLoot.Stop()
	return false
end, nil, { "Passive" })

const function refresh()
	next_check = 0
	losses = 0
	Manager.Cancel("snowbear", StateConfig.snowbear, State.Task1, "Cancelled", true)
end

refresh()
Config.OnChange("snowbear", refresh)
return nil
