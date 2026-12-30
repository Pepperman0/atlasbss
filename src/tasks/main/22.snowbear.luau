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
const Pathfind = require("@s/movement/pathfinding").Pathfind
const Jump = require("@s/movement/walk").Jump
const Farm = require("@s/tasks").Farm

const Cache = require("@s/remotes").Cache
const Dodge = require("@s/features/snowbear_dodge")
const ItemLoot = require("@s/features/item_loot")
const Listeners = require("@s/core/listeners")
const Toys = require("@s/features/toys")
const Materials = require("@s/features/materials").Run
const AvoidContext = require("@s/tasks/farm/avoid/settings")
const CheckRange = require("@s/tasks/farm/check_range")

const Services = require("@s/services")
const Player = Services.LocalPlayer
const Heartbeat = Services.RunService.Heartbeat
const PreRender = Services.RunService.PreRender
const WaitWhile = Services.WaitWhile

const NAME = "Snowbear"
const FIELD = "Spider Field"
const LISTENER = "snowbear_danger"

const FIGHT_TIME = 60
const MAX_LOSSES = 2
--after dying it is worth going back if there is more time left than this
const RETURN_TIME = 20

--both grow with its level, these are for level 1
const ATTACK_RADIUS = 13
const AGGRO_RANGE = 24
--how much further away than its attack radius the player stays
const AVOID_EXTRA = 7
const WANTED_EXTRA = 6
const RANGE_EXTRA = 3
--other mobs that chase the player
const MOB_RADIUS = 14
--only start to back off when something is this much closer than its radius
const BODY_MARGIN = 3
--bees keep fighting while the player quickly gets a token
const TOKEN_EXTRA = 13

const PLAN_TIME = 0.1
const MAX_PING = 0.3
const STUCK_TIME = 0.3

const LOOT_RANGE = 90

type Result = "won" | "lost" | "cancelled"
type Ranges = { read Avoid: number, read Wanted: number }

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

const function get_kills(): number
	const kills = Cache().Totals.Kills
	return if kills then kills[NAME] or 0 else 0
end

const function get_number(parent: Instance?, name: string, default: number): number
	const value = if parent then parent:FindFirstChild(name) else nil
	return if value and value:IsA("NumberValue") and value.Value > 0 then value.Value else default
end

const function get_ranges(bear: Model): Ranges
	const attack = get_number(bear:FindFirstChild("Config"), "AttackRadius", ATTACK_RADIUS)
	const aggro = get_number(bear, "AggroDist", AGGRO_RANGE)
	const avoid = attack + AVOID_EXTRA

	--bees attack from up to the aggro range, but being further away leaves more time to dodge
	return { Avoid = avoid, Wanted = math.max(math.min(avoid + WANTED_EXTRA, aggro - 1), avoid) }
end

const function is_target(mob: Instance): boolean
	const target = mob:FindFirstChild("Target")
	const value = if target and target:IsA("ObjectValue") then target.Value else nil
	return value ~= nil and value.Name == Player.Name
end

--- Someone else can summon theirs at the same time, but the player's own one targets them or appears next to them
const function find_new(before: { [Instance]: boolean? }): Model?
	const pos = State.Root.Position
	local nearest: Model?
	local nearestd = math.huge

	for bear in Snowbears do
		if before[bear] or not bear:IsA("Model") then
			continue
		end

		const distance = if is_target(bear) then -1 else (bear:GetPivot().Position - pos).Magnitude
		if distance < nearestd then
			nearest = bear
			nearestd = distance
		end
	end

	return nearest
end

const function is_dead(bear: Instance): boolean
	const humanoid = bear:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.Health <= 0
end

const function get_health(bear: Instance): number
	const humanoid = bear:FindFirstChildOfClass("Humanoid")
	return if humanoid then humanoid.Health / math.max(humanoid.MaxHealth, 1) else 0
end

--- Adds mobs that chase the player, there are spiders in this field
const function update_bodies(bodies: { [BasePart]: number? }, body: BasePart, radius: number)
	table.clear(bodies)
	bodies[body] = radius

	for mob in Items.Mob do
		const root = mob:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") and is_target(mob) and not is_dead(mob) then
			bodies[root] = MOB_RADIUS
		end
	end
end

--- Whether the player gets hit by staying here
const function in_danger(bodies: { [BasePart]: number? }): boolean
	const pos, now = State.Root.Position, os.clock()

	for ball_pos, ball in Snowballs do
		--they are removed a bit later than they land
		if ball.End > now and CheckRange(ball_pos, pos, ball.Radius) then
			return true
		end
	end

	for body, radius in bodies do
		if CheckRange(body.Position, pos, radius - BODY_MARGIN) then
			return true
		end
	end

	return false
end

const function get_fight(body: BasePart, bodies: { [BasePart]: number? }, wanted: number): Dodge.Fight?
	const field_pos, field_size = State.FieldPosition, State.FieldSize
	if not field_pos or not field_size then
		return nil
	end

	--the server sees the player where they were a moment ago
	const now = os.clock() + math.clamp(Player:GetNetworkPing(), 0, MAX_PING)
	const balls, body_list = {}, {}

	for pos, ball in Snowballs do
		if ball.End > now then
			table.insert(balls, { X = pos.X, Z = pos.Z, Radius = ball.Radius, Land = ball.Land - now })
		end
	end

	for part, radius in bodies do
		const pos = part.Position
		table.insert(body_list, { X = pos.X, Z = pos.Z, Radius = radius })
	end

	const boss_pos = body.Position
	return {
		Balls = balls,
		Bodies = body_list,
		Speed = State.Humanoid.WalkSpeed,

		X = boss_pos.X,
		Z = boss_pos.Z,
		Wanted = wanted,

		MinX = field_pos.X - field_size.X / 2,
		MaxX = field_pos.X + field_size.X / 2,
		MinZ = field_pos.Z - field_size.Z / 2,
		MaxZ = field_pos.Z + field_size.Z / 2,
	}
end

--- Walks back to the field without running into Snowbear
const function walk_back(body: BasePart, wanted: number)
	const field_pos, field_size = State.FieldPosition, State.FieldSize
	if not field_pos or not field_size then
		return
	end

	const pos, boss_pos = State.Root.Position, body.Position
	const offset = Vector3.new(pos.X - boss_pos.X, 0, pos.Z - boss_pos.Z)
	const spot = boss_pos + (if offset.Magnitude > 1 then offset.Unit else Vector3.xAxis) * wanted
	const half_x, half_z = field_size.X / 2, field_size.Z / 2

	Pathfind(
		Vector3.new(
			math.clamp(spot.X, field_pos.X - half_x, field_pos.X + half_x),
			field_pos.Y,
			math.clamp(spot.Z, field_pos.Z - half_z, field_pos.Z + half_z)
		),
		FIELD
	)
end

--- Also returns where Snowbear was last, when the fight ended and how much health Snowbear had left
const function fight(bear: Model, end_time: number, kills: number): (Result, Vector3, number, number)
	const body = bear:WaitForChild("HumanoidRootPart", 5)
	if not body or not body:IsA("BasePart") then
		return "lost", State.Root.Position, os.clock(), 1
	end

	const stingers = StateConfig.stingers and StateConfig.stingers_wl[NAME]
	const star_saw = StateConfig.starsaw and StateConfig.starsaw_wl[NAME]
	const bodies: { [BasePart]: number? } = {}

	local last_pos, health = body.Position, 1
	local ranges = get_ranges(bear)
	local died = false
	local next_plan, next_path = 0, 0
	local goal_x: number?, goal_z: number?
	local moved_pos, moved_at = State.Root.Position, os.clock()

	--stops walking to a token when something comes too close
	Listeners.Add(
		LISTENER,
		Heartbeat:Connect(function()
			const t1 = State.Task1
			if t1 and t1.Name == "snowbear" and in_danger(bodies) then
				Context.Cancelled2 = true
			end
		end)
	)

	while PreRender:Wait() do
		const now = os.clock()

		if is_dead(bear) then
			return "won", last_pos, now, 0
		elseif not Snowbears[bear] then
			--it also disappears when the time runs out
			const won = not died and now < end_time - 3
				or WaitWhile(function()
					return get_kills() <= kills
				end, 3)
			return if won then "won" else "lost", last_pos, now, health
		elseif State.Humanoid.Health == 0 then
			Player.CharacterAdded:Wait()
			task.wait(1)

			if died or end_time - os.clock() < RETURN_TIME then
				--the bees can still finish it
				return if get_kills() > kills then "won" else "lost", last_pos, now, health
			end

			died = true
			goal_x, goal_z = nil, nil
			continue
		elseif is_stopped() then
			return "cancelled", last_pos, now, health
		elseif now > end_time + 10 then
			return "lost", last_pos, now, health
		end

		last_pos = body.Position
		health = get_health(bear)

		if Field.Find(State.Root.Position) ~= FIELD then
			if now >= next_path then
				walk_back(body, ranges.Wanted)
				next_path = os.clock() + 1
			end
			continue
		end

		if stingers or star_saw then
			Materials(nil, { Skip = true, Stingers = stingers, StarSaw = star_saw })
		end

		if now >= next_plan then
			ranges = get_ranges(bear)
			update_bodies(bodies, body, ranges.Avoid)
		end

		if not in_danger(bodies) then
			const options: Types.Context = { Origin = last_pos, Range = ranges.Wanted + TOKEN_EXTRA, SkipFlower = true }
			const avoid = AvoidContext(options)

			for part, radius in bodies do
				avoid[part] = radius
			end
			for pos, ball in Snowballs do
				if ball.End > now then
					avoid[pos] = ball.Radius
				end
			end

			--false means that it was stopped, so check for danger again
			if not Farm(options) or CheckRange(State.Root.Position, last_pos, ranges.Wanted + RANGE_EXTRA) then
				goal_x, goal_z = nil, nil
				moved_at = os.clock()
				continue
			end
		end

		const root_pos = State.Root.Position
		if now >= next_plan then
			const data = get_fight(body, bodies, ranges.Wanted)
			if data then
				goal_x, goal_z = Dodge.Plan(data, root_pos.X, root_pos.Z, goal_x, goal_z)
			end
			next_plan = now + PLAN_TIME
		end

		if not goal_x or not goal_z then
			continue
		end

		const offset = Vector3.new(goal_x - root_pos.X, 0, goal_z - root_pos.Z)
		const walking = offset.Magnitude > 1
		State.Humanoid:Move(if walking then offset.Unit else Vector3.zero, false)

		if not walking or (root_pos - moved_pos).Magnitude > 0.5 then
			moved_pos = root_pos
			moved_at = now
		elseif now - moved_at > STUCK_TIME then
			Jump()
			moved_at = now
		end
	end

	return "cancelled", last_pos, os.clock(), health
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
	const kills = get_kills()
	const level = kills + 1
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

	local bear: Model?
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
	console.Status(nil, "Fighting", `Lvl {level} {NAME}`)
	Field.Set(FIELD)

	const result, last_pos, ended, health = fight(bear, os.clock() + FIGHT_TIME, kills)
	Listeners.Disconnect(LISTENER)

	if result == "won" then
		losses = 0
		console.Log("Defeated", `Lvl {level} {NAME}`)
	elseif result == "lost" then
		losses += 1
		console.Warn("Lost to", `Lvl {level} {NAME}`, `with {math.ceil(health * 100)}% health left`)

		if losses >= MAX_LOSSES then
			const notify = assert(State.Notify)
			notify("Auto Snowbear", `Lost {losses} times in a row. Turn it off and on to try again`)
		end
	end

	--after dying the player is back at the hive
	if result ~= "cancelled" and CheckRange(State.Root.Position, last_pos, LOOT_RANGE) then
		ItemLoot.Collect(last_pos, LOOT_RANGE, if result == "won" then ended - 1 else nil)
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
