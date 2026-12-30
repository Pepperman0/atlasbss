const Types = require("@s/types")
const Manager = require("@s/core/manager")
const Listeners = require("@s/core/listeners")

const State = require("@s/state")
const Context = State.Context

const Config = require("@s/core/config")
const StateConfig = Config.State

const Remotes = require("@s/remotes")
const Kite = require("@s/features/kite")
const ItemLoot = require("@s/features/item_loot")
const Materials = require("@s/features/materials").Run

const Field = require("@s/movement/field")
const Move = require("@s/movement").Move
const WalkTo = require("@s/movement/walk").WalkTo
const ShiftLock = require("@s/movement/face").ShiftLock
const ToggleGlider = require("@s/movement/pathfinding/glide").ToggleGlider
const Jump = require("@s/movement/walk").Jump

const Services = require("@s/services")
const Player = Services.LocalPlayer
const PreRender = Services.RunService.PreRender
const WaitWhile = Services.WaitWhile

type Boss = {
	read Name: string,
	read Config: string,
	read Spawner: string,

	--next to the boss, used to farm Baby Love
	read Field: string,
	read Entrance: Vector3,
	--where to wait for the boss
	read Start: Vector3,

	read Area: Kite.KiteArea,
	read Time: number,
	read LootRange: number,
	--kills with one hit but is slow
	read Slow: boolean?,
	--hole next to the entrance. Walking in from the bottom is too slow to get past the boss
	read Hole: Vector3?,
	read Exit: string?,
}

const BOSSES: { Boss } = {
	{
		Name = "King Beetle",
		Config = "king_beetle",
		Spawner = "King Beetle Cave",

		Field = "Blue Flower Field",
		Entrance = Vector3.new(219, 2, 150),
		Start = Vector3.new(212, 2, 162),

		Area = { Min = Vector3.new(124, 0, 152), Max = Vector3.new(235, 0, 237) },
		Time = 300,
		LootRange = 150,
	},
	{
		Name = "Tunnel Bear",
		Config = "tunnel_bear",
		Spawner = "TunnelBear",

		Field = "Pineapple Patch",
		Entrance = Vector3.new(271, 82, -46),
		Hole = Vector3.new(284, 82, -46),
		--it falls down at the start of the tunnel, so this is behind that
		Start = Vector3.new(390, 6, -48),

		Area = { Min = Vector3.new(284, 0, -60), Max = Vector3.new(1008, 0, -36) },
		Time = 150,
		LootRange = 300,
		Slow = true,
		Exit = "Tunnel Portal",
	},
}

const MAX_LOSSES = 2
const RETRY_TIME = 120
const SPAWN_TIME = 20

const KING_BEETLE: Kite.DodgeBoss = {
	Speed = 20,
	LungeSpeed = 60,
	LungeTime = 1.2,
	LungeDelay = 3.2,
	--hits everything closer than 17
	Avoid = 21,
	Wanted = 28,
}

const HASTE = "65867881"
const HASTE_LISTENER = "boss_haste"

const LEAD_DISTANCE = 28
--still inside the hole, so it is open before the tunnel starts
const DROP_TIME = 8
const OPEN_HEIGHT = 55
const TUNNEL_HEIGHT = 40

--enough time to walk there from the field next to it
const LOVE_TIME = 18
const LOVE_MAX_WAIT = 600

const losses: { [string]: number } = {}
const retry_at: { [string]: number } = {}
const waiting_since: { [string]: number? } = {}
const haste_tokens: { [number]: Kite.KiteToken? } = {}

const function on_token(name: string, t: unknown)
	if name == "Spawn" then
		const data = t :: Types.TokenSpawnData

		if data.Icon and data.Dur and data.Pos and string.find(data.Icon, HASTE, 1, true) then
			haste_tokens[data.ID] = { Pos = data.Pos, End = os.clock() + data.Dur }
		end
	elseif name == "Collect" then
		haste_tokens[(t :: Types.TokenCollectData).ID] = nil
	elseif name == "Destroy" then
		haste_tokens[t :: number] = nil
	end
end

const function get_target(model: Instance): Instance?
	const target = model:FindFirstChild("Target")
	return if target and target:IsA("ObjectValue") then target.Value else nil
end

--- Every player has their own boss, so the ones that target someone else are skipped
const function find_boss(name: string): Model?
	local untargeted: Model?

	for _, model in workspace.Monsters:GetChildren() do
		if not model:IsA("Model") or string.sub(model.Name, 1, #name) ~= name then
			continue
		end

		const target = get_target(model)
		if target == Player or target and target == State.Character then
			return model
		elseif not target and (model:GetPivot().Position - State.Root.Position).Magnitude < 150 then
			untargeted = model
		end
	end

	return untargeted
end

const function is_inside(area: Kite.KiteArea): boolean
	const pos = State.Root.Position
	return pos.Y < TUNNEL_HEIGHT
		and pos.X > area.Min.X - 20
		and pos.X < area.Max.X + 20
		and pos.Z > area.Min.Z - 20
		and pos.Z < area.Max.Z + 20
end

--- Some bosses drop their loot at a fixed place instead of where they died
const function get_loot_pos(boss: Boss): Vector3?
	const spawner = workspace.MonsterSpawners:FindFirstChild(boss.Spawner)
	const loot_pos = if spawner then spawner:FindFirstChild("LootPos") else nil
	return if loot_pos and loot_pos:IsA("Attachment") then loot_pos.WorldPosition else nil
end

--- Other tasks can wait, it takes a day or more until the boss is back
const function is_stopped(boss: Boss): boolean
	if not State.Active or not StateConfig.autofarm or not Config.Values[boss.Config] then
		return true
	end

	Context.Cancelled = nil
	return false
end

const function is_dead(model: Model): boolean
	const humanoid = model:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.Health <= 0
end

--- Also returns where the boss was last
const function fight(boss: Boss, model: Model): ("won" | "lost" | "cancelled", Vector3)
	const name = boss.Name
	const body = model:WaitForChild("HumanoidRootPart", 5)
	if not body or not body:IsA("BasePart") then
		return "lost", State.Root.Position
	end

	const stingers = StateConfig.stingers and StateConfig.stingers_wl[name]
	const area = boss.Area
	const end_time = os.clock() + boss.Time
	local last_pos = body.Position
	--the speed on the part itself is not reliable because the server moves it
	local velocity = Vector3.zero
	local measured_pos, measured_at = last_pos, os.clock()
	Kite.Reset()

	while PreRender:Wait() do
		if State.Humanoid.Health == 0 then
			Player.CharacterAdded:Wait()
			task.wait(1)
			return "lost", last_pos
		elseif is_stopped(boss) then
			return "cancelled", last_pos
		elseif is_dead(model) or not model.Parent then
			--it also disappears when the time runs out
			const won = is_dead(model) or not Remotes.IsMobReady(boss.Spawner) or os.clock() < end_time - 3
			return if won then "won" else "lost", last_pos
		elseif os.clock() > end_time + 5 then
			return "lost", last_pos
		end

		last_pos = body.Position

		if stingers then
			Materials(nil, { Skip = true, Stingers = true })
		end

		if boss.Slow then
			Kite.Lead(last_pos, area, LEAD_DISTANCE)
		else
			const now = os.clock()
			if now - measured_at >= 0.1 then
				velocity = (last_pos - measured_pos) / (now - measured_at)
				measured_pos, measured_at = last_pos, now
			end

			for id, token in haste_tokens do
				if token.End <= now then
					haste_tokens[id] = nil
				end
			end
			Kite.Dodge(last_pos, velocity, area, KING_BEETLE, haste_tokens)
		end
	end

	return "cancelled", last_pos
end

--- Stopping halfway can leave the player below the boss
const function walk(boss: Boss, pos: Vector3): boolean
	for _ = 1, 10 do
		if State.Humanoid.Health == 0 or is_stopped(boss) then
			return false
		elseif WalkTo(State.Humanoid, State.Root, pos, 4) then
			return true
		end
	end
	return false
end

--- Walks from the ledge into the hole
const function drop_in(boss: Boss, hole: Vector3): boolean
	const humanoid, root = State.Humanoid, State.Root
	const end_time = os.clock() + DROP_TIME
	local last_pos, last_moved = root.Position, os.clock()

	while os.clock() < end_time and humanoid.Health > 0 and not is_stopped(boss) do
		const pos = root.Position
		if pos.Y < hole.Y - 6 then
			return true
		end

		if (pos - last_pos).Magnitude > 0.5 then
			last_pos = pos
			last_moved = os.clock()
		elseif os.clock() - last_moved > 0.6 then
			Jump()
			last_moved = os.clock()
		end

		const offset = Vector3.new(hole.X - pos.X, 0, hole.Z - pos.Z)
		humanoid:Move(if offset.Magnitude > 0.5 then offset.Unit else Vector3.zero, false)
		PreRender:Wait()
	end

	return false
end

--- Falls into the hole and opens the parachute, so the player flies past the boss before it can attack
const function glide_in(boss: Boss, hole: Vector3): boolean
	if not ShiftLock(false) or not drop_in(boss, hole) then
		return false
	end

	const humanoid, root = State.Humanoid, State.Root
	const end_time = os.clock() + 8
	local opened = false

	while os.clock() < end_time and humanoid.Health > 0 and not is_stopped(boss) do
		const pos = root.Position
		if pos.Y < TUNNEL_HEIGHT and humanoid.FloorMaterial ~= Enum.Material.Air then
			break
		end

		--it flies where the player looks
		humanoid:Move(Vector3.new(boss.Start.X - pos.X, 0, boss.Start.Z - pos.Z).Unit, false)
		if not opened and pos.Y < OPEN_HEIGHT then
			opened = ToggleGlider(humanoid, root, true)
		end

		PreRender:Wait()
	end

	humanoid.Jump = false
	return root.Position.Y < TUNNEL_HEIGHT
end

--- There is no path out of some places
const function leave(boss: Boss, name: string)
	const toy: Instance? = workspace.Toys:FindFirstChild(name)
	const platform = if toy then toy:FindFirstChild("Platform") else nil

	if not toy or not platform or not platform:IsA("BasePart") then
		return
	end

	const root = State.Root
	const start_pos = platform.Position

	if walk(boss, start_pos) then
		Remotes.Button("Toys", false, Player, toy)
		WaitWhile(function()
			return (root.Position - start_pos).Magnitude < 40
		end, 5)
	end
end

const function has_love(): boolean
	const tile = Remotes.GetBuffTile("Baby Love")
	return tile ~= nil and tile.TimerDur - (workspace:GetServerTimeNow() - tile.TimerStart) >= LOVE_TIME
end

const function do_boss(boss: Boss)
	const name = boss.Name
	const console = assert(State.Console)
	const hole = boss.Hole
	const parachute = Remotes.Cache().EquippedParachute

	if hole and (not parachute or parachute == "None") then
		losses[name] = MAX_LOSSES
		const notify = assert(State.Notify)
		notify(name, "Equip a Parachute or Glider, then turn it off and on")
		return
	end

	console.Status(nil, "Going to", name)

	ItemLoot.Track()

	if not Move(boss.Entrance, name) or (hole and not glide_in(boss, hole)) then
		ItemLoot.Stop()
		if not Context.Cancelled then
			retry_at[name] = os.clock() + RETRY_TIME
			console.Warn("Failed to reach", name)
		end
		return
	end

	console.Status(nil, "Fighting", name)
	walk(boss, boss.Start)

	local model: Model?
	WaitWhile(function()
		model = find_boss(name)
		return not is_stopped(boss) and not model
	end, SPAWN_TIME)

	local result, last_pos = "cancelled", State.Root.Position

	if model then
		table.clear(haste_tokens)
		if not boss.Slow then
			Listeners.Add(HASTE_LISTENER, Remotes.Events.CollectibleEvent.OnClientEvent:Connect(on_token))
		end

		result, last_pos = fight(boss, model)
		Listeners.Disconnect(HASTE_LISTENER)
	elseif not Context.Cancelled then
		retry_at[name] = os.clock() + RETRY_TIME
		console.Warn(name, "did not appear")
	end

	State.Humanoid:Move(Vector3.zero, false)

	if result == "won" then
		losses[name] = nil
		console.Log("Defeated", name)
		if not is_stopped(boss) then
			ItemLoot.Collect(get_loot_pos(boss) or last_pos, boss.LootRange, os.clock() - 1)
		end
	elseif result == "lost" then
		losses[name] = (losses[name] or 0) + 1
		retry_at[name] = os.clock() + RETRY_TIME
		console.Warn("Lost to", name)

		if losses[name] >= MAX_LOSSES then
			const notify = assert(State.Notify)
			notify(name, `Lost {MAX_LOSSES} times in a row. Turn it off and on to try again`)
		end
	end

	ItemLoot.Stop()

	const exit = boss.Exit
	if exit and is_inside(boss.Area) and not is_stopped(boss) then
		leave(boss, exit)
	end
end

Manager.Add("bosses", function()
	for _, boss in BOSSES do
		const name = boss.Name

		if
			not Config.Values[boss.Config]
			or (losses[name] or 0) >= MAX_LOSSES
			or os.clock() < (retry_at[name] or 0)
			or not Field.FieldNames[boss.Field]
			or not Remotes.IsMobReady(boss.Spawner)
		then
			waiting_since[name] = nil
			continue
		end

		if StateConfig.baby_love and not has_love() then
			const since = waiting_since[name] or os.clock()
			waiting_since[name] = since

			--there might not be a Baby Bee in the hive
			if os.clock() - since < LOVE_MAX_WAIT then
				if State.FieldName ~= boss.Field then
					Field.Set(boss.Field, true, true)
				end

				const console = assert(State.Console)
				console.Status(true, `Farming Baby Love in {boss.Field} for {name}`)
				return "farm"
			end
		end

		waiting_since[name] = nil
		do_boss(boss)
		return false
	end

	return true
end, nil, { "Passive" })

const function refresh()
	table.clear(losses)
	table.clear(retry_at)
	table.clear(waiting_since)

	const enabled = StateConfig.tunnel_bear or StateConfig.king_beetle
	Manager.Cancel("bosses", enabled, State.Task1, "Cancelled", true)
end

refresh()
for _, boss in BOSSES do
	Config.OnChange(boss.Config, refresh)
end
return nil
