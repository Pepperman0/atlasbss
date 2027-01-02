-- Jumps in the mesh that this character can't make right now. New accounts have 55 jump power, boots add up to 22.
const Types = require("@s/types")
const State = require("@s/state")

const Waypoints: Types.Waypoints = require("@s/movement/pathfinding/mesh_data/waypoints")
const Connections = require("@s/movement/pathfinding/mesh_data/connections") :: Types.Connections
const JumpLinks = require("@s/movement/pathfinding/mesh_data/jumplinks") :: Types.Connections

--a point counts as reached from this far away, the same as in walk.luau
const REACHED = 4
--a jump that failed twice is left alone for a while, or until the jump power goes up
const MAX_FAILS = 2
const FAILED_SECONDS = 1800

type Jump = { read From: number, read To: number, read Rise: number, read Distance: number, read Optional: boolean }
type Failure = { Count: number, Power: number, Until: number }

local jumps: { Jump }?
const failures: { [Vector3]: Failure? } = {}

const function get_jumps(): { Jump }
	if jumps then
		return jumps
	end

	const list: { Jump } = {}
	for _, mesh in { Connections, JumpLinks } do
		for from, edges in mesh do
			for to, label in edges do
				const start, target = Waypoints[from], Waypoints[to]
				if start and target and (label == "Jump" or label == "Jump1") then
					const flat = Vector3.new(target.X - start.X, 0, target.Z - start.Z)
					const optional = JumpLinks[from] ~= nil and JumpLinks[from][to] ~= nil
					--the shortcuts can be in both, depending on the setting
					if mesh == JumpLinks or not optional then
						table.insert(list, {
							From = from,
							To = to,
							Rise = target.Y - start.Y,
							Distance = flat.Magnitude,
							Optional = optional,
						})
					end
				end
			end
		end
	end
	jumps = list
	return list
end

--- Jump speed of the character, nil when it isn't known
const function get_power(): number?
	const humanoid = State.Humanoid
	if not humanoid then
		return nil
	end
	const power = if humanoid.UseJumpPower == false
		then math.sqrt(2 * workspace.Gravity * humanoid.JumpHeight)
		else humanoid.JumpPower
	return if type(power) == "number" then power else nil
end

--- If a jump gets high enough, and lands far enough on the way down
const function can_reach(rise: number, distance: number, power: number, gravity: number, speed: number): boolean
	const left = power * power - 2 * gravity * rise
	return left >= 0 and (power + math.sqrt(left)) / gravity * speed + REACHED >= distance
end

--- Jumps to leave out of a search. Without `all` only the shortcuts, for when there's no way around another one.
const function GetBlocked(all: boolean): { { read From: number, read To: number } }
	const list: { { read From: number, read To: number } } = {}
	const power, gravity = get_power(), workspace.Gravity
	if not power or type(gravity) ~= "number" or gravity <= 0 then
		return list
	end

	const speed, now = State.Humanoid.WalkSpeed, os.clock()
	for _, jump in get_jumps() do
		if not jump.Optional and not all then
			continue
		end
		const failure = failures[Waypoints[jump.To]]
		const failed = failure ~= nil and failure.Count >= MAX_FAILS and now < failure.Until and power <= failure.Power
		if failed or not can_reach(jump.Rise, jump.Distance, power, gravity, speed) then
			table.insert(list, jump)
		end
	end
	return list
end

--- Remembers a jump that should have worked. Something can be in the way, or it's slower than it looks at a low frame rate.
const function Fail(target: Vector3)
	const power = get_power()
	if not power then
		return
	end
	const now = os.clock()
	const old = failures[target]
	const count = if old and now < old.Until and power <= old.Power then old.Count else 0
	failures[target] = { Count = count + 1, Power = power, Until = now + FAILED_SECONDS }
end

const function Succeed(target: Vector3)
	failures[target] = nil
end

return { GetBlocked = GetBlocked, Fail = Fail, Succeed = Succeed }
