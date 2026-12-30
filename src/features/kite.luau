const State = require("@s/state")

const ANGLES = 16
const TURNS = { -1.2, 0, 1.2 }
const DODGE_STEPS = 12
const DODGE_DT = 0.16
const PLAN_TIME = 0.1
const LUNGE_WEIGHT = 0.5
--tokens are collected from 5 studs away
const TOKEN_RANGE = 4
const TOKEN_BONUS = 8
--faster players can get away from any lunge, so they stay closer, are always ready for one and need no tokens
const FAST_SPEED = 40

export type KiteArea = {
	Min: Vector3,
	Max: Vector3,
}

export type DodgeBoss = {
	read Speed: number,
	read LungeSpeed: number,
	read LungeTime: number,
	--from the start of one lunge until it can start the next one
	read LungeDelay: number,
	--closer than this it hits the player
	read Avoid: number,
	--bees still attack from here
	read Wanted: number,
	read MaxWanted: number,
}

export type KiteToken = {
	read Pos: Vector3,
	read End: number,
}

local last_angle = 0
local next_plan = 0
local last_lunge = -math.huge

local side = 1
local passing: number?

const function Reset()
	next_plan = 0
	last_lunge = -math.huge
	passing = nil
end

const function step_towards(from: number, to: number, distance: number, length: number): number
	return from + (to - from) / math.max(length, 0.1) * math.min(distance, length)
end

--- A slower player needs more distance to get out of the way of a lunge
const function get_wanted(boss: DodgeBoss): number
	const speed = State.Humanoid.WalkSpeed
	return if speed >= FAST_SPEED
		then boss.Wanted
		else math.clamp(boss.Avoid * boss.LungeSpeed / speed, boss.Wanted, boss.MaxWanted)
end

--- How bad it is to walk in this direction. Imagines what the boss would do meanwhile
const function get_cost(
	boss_pos: Vector3,
	boss_vel: Vector3,
	area: KiteArea,
	boss: DodgeBoss,
	wanted: number,
	angle: number,
	turn: number,
	lunge: boolean
): number
	const pos, speed = State.Root.Position, State.Humanoid.WalkSpeed
	const min, max = area.Min, area.Max
	local x, z = pos.X, pos.Z
	local boss_x, boss_z = boss_pos.X, boss_pos.Z
	local vel_x, vel_z = boss_vel.X, boss_vel.Z
	local cost = 0

	for i = 1, DODGE_STEPS do
		const heading = angle + turn * i * DODGE_DT
		const next_x = x + math.cos(heading) * speed * DODGE_DT
		const next_z = z + math.sin(heading) * speed * DODGE_DT
		x = math.clamp(next_x, min.X, max.X)
		z = math.clamp(next_z, min.Z, max.Z)

		--running into a wall
		cost += math.abs(next_x - x) + math.abs(next_z - z)

		const dx, dz = x - boss_x, z - boss_z
		const length = math.sqrt(dx * dx + dz * dz)

		if lunge and i * DODGE_DT <= boss.LungeTime then
			boss_x = math.clamp(boss_x + vel_x * DODGE_DT, min.X, max.X)
			boss_z = math.clamp(boss_z + vel_z * DODGE_DT, min.Z, max.Z)
		else
			boss_x = step_towards(boss_x, x, boss.Speed * DODGE_DT, length)
			boss_z = step_towards(boss_z, z, boss.Speed * DODGE_DT, length)
		end

		const new_x, new_z = x - boss_x, z - boss_z
		const distance = math.sqrt(new_x * new_x + new_z * new_z)

		cost += math.abs(distance - wanted) * 0.1
		if distance < boss.Avoid then
			--sooner is worse because there is less time to change the plan
			cost += (boss.Avoid - distance + 3) * (1.5 - i / DODGE_STEPS)
		end
	end

	return cost
end

--- How many tokens the player would get by walking in this direction, before they are gone
const function count_tokens(tokens: { [number]: KiteToken? }, area: KiteArea, angle: number, turn: number): number
	const pos, speed, now = State.Root.Position, State.Humanoid.WalkSpeed, os.clock()
	const min, max = area.Min, area.Max
	local count = 0

	for _, token in tokens do
		const token_pos = token.Pos
		local x, z = pos.X, pos.Z

		for i = 1, DODGE_STEPS do
			if now + i * DODGE_DT > token.End then
				break
			end

			const heading = angle + turn * i * DODGE_DT
			x = math.clamp(x + math.cos(heading) * speed * DODGE_DT, min.X, max.X)
			z = math.clamp(z + math.sin(heading) * speed * DODGE_DT, min.Z, max.Z)

			const dx, dz = token_pos.X - x, token_pos.Z - z
			if dx * dx + dz * dz < TOKEN_RANGE * TOKEN_RANGE then
				count += 1
				break
			end
		end
	end

	return count
end

--- Runs around a boss that lunges at the player. Slow players also go for the tokens. Call it every frame
const function Dodge(
	boss_pos: Vector3,
	boss_vel: Vector3,
	area: KiteArea,
	boss: DodgeBoss,
	tokens: { [number]: KiteToken? }
)
	const now = os.clock()

	if now >= next_plan then
		next_plan = now + PLAN_TIME

		const pos = State.Root.Position
		const flat = Vector3.new(boss_vel.X, 0, boss_vel.Z)
		const lunging = flat.Magnitude > boss.Speed * 1.6

		if lunging and now - last_lunge > boss.LungeTime + 0.3 then
			last_lunge = now
		end

		const fast = State.Humanoid.WalkSpeed >= FAST_SPEED
		const can_lunge = fast or now - last_lunge > boss.LungeDelay - DODGE_STEPS * DODGE_DT * 0.5
		const wanted = get_wanted(boss)
		const to_player = Vector3.new(pos.X - boss_pos.X, 0, pos.Z - boss_pos.Z)
		--it can start any moment
		const next_lunge = if to_player.Magnitude > 0.1 then to_player.Unit * boss.LungeSpeed else Vector3.zero

		local best_cost = math.huge
		local best_angle = last_angle

		for i = 1, ANGLES do
			const angle = i / ANGLES * math.pi * 2
			--turning around costs time
			const change = (1 - math.cos(angle - last_angle)) * 1.5

			for _, turn in TURNS do
				local cost = change
				if not fast and next(tokens) then
					cost -= count_tokens(tokens, area, angle, turn) * TOKEN_BONUS
				end

				if lunging then
					cost += get_cost(boss_pos, flat, area, boss, wanted, angle, turn, true)
				else
					cost += get_cost(boss_pos, flat, area, boss, wanted, angle, turn, false)
					if can_lunge and cost < best_cost then
						cost += get_cost(boss_pos, next_lunge, area, boss, wanted, angle, turn, true) * LUNGE_WEIGHT
					end
				end

				if cost < best_cost then
					best_cost = cost
					best_angle = angle
				end
			end
		end

		last_angle = best_angle
	end

	State.Humanoid:Move(Vector3.new(math.cos(last_angle), 0, math.sin(last_angle)), false)
end

--- Walks in front of a slow boss in a long room. Call it every frame.
--- Stays at one wall so the boss does too, then runs past it at the other wall when the room ends
const function Lead(boss_pos: Vector3, area: KiteArea, wanted: number)
	const pos = State.Root.Position
	const min, max = area.Min, area.Max
	const along_x = max.X - min.X >= max.Z - min.Z

	const from, to = if along_x then min.X else min.Z, if along_x then max.X else max.Z
	const wall_min, wall_max = if along_x then min.Z else min.X, if along_x then max.Z else max.X
	const player, boss = if along_x then pos.X else pos.Z, if along_x then boss_pos.X else boss_pos.Z
	const across = if along_x then pos.Z else pos.X

	const away = if player >= boss then 1 else -1
	const room = if away > 0 then to - boss else boss - from

	if passing then
		if (player - boss) * passing < -wanted + 4 then
			passing = nil
		end
	elseif room < wanted then
		passing = away
		side = -side
	end

	const wall = if side > 0 then wall_max else wall_min
	local target = math.clamp(boss + away * wanted, from, to)

	if passing then
		--get to the other wall before going past
		target = if math.abs(across - wall) > 3 then player else boss - passing * wanted
	end

	const move_along, move_across = target - player, wall - across
	const move = if along_x then Vector3.new(move_along, 0, move_across) else Vector3.new(move_across, 0, move_along)

	State.Humanoid:Move(if move.Magnitude > 1.5 then move.Unit else Vector3.zero, false)
end

return {
	Reset = Reset,
	Dodge = Dodge,
	Lead = Lead,
}
