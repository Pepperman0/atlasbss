--!strict
-- Picks where to walk in the Snowbear fight, with no Roblox access.

export type Ball = {
	X: number,
	Z: number,
	Radius: number,
	--- Seconds until it lands.
	Land: number,
}

--- Something that hurts when the player gets too close.
export type Body = { X: number, Z: number, Radius: number }

export type Fight = {
	Balls: { Ball },
	Bodies: { Body },
	Speed: number,

	--- The boss, and how far from it the bees still attack.
	X: number,
	Z: number,
	Wanted: number,

	MinX: number,
	MaxX: number,
	MinZ: number,
	MaxZ: number,
}

const RING_STEP = 3
const RINGS = 16
const ANGLES = 24

--the exact moment of the hit is not known, so better be out a bit earlier and stay out a bit longer
const MARGIN = 0.15
const REACT = 0.05

const HIT_COST = 100
const DEPTH_COST = 5
const CLOSE_COST = 30
const BODY_COST = 10
const TRAVEL_COST = 0.3
--otherwise it switches between two spots that are equally good
const KEEP_BONUS = 6

const function length(x: number, z: number): number
	return math.sqrt(x * x + z * z)
end

--- How far inside of the ball the player is after `time` seconds on the way from (x, z) to (to_x, to_z)
const function get_depth(
	ball: Ball,
	x: number,
	z: number,
	to_x: number,
	to_z: number,
	travel: number,
	time: number
): number
	const share = if time <= 0 then 0 elseif time >= travel then 1 else time / travel
	return ball.Radius - length(x + (to_x - x) * share - ball.X, z + (to_z - z) * share - ball.Z)
end

const function get_cost(fight: Fight, x: number, z: number, to_x: number, to_z: number): number
	const dx, dz = to_x - x, to_z - z
	const distance = length(dx, dz)
	const travel = distance / math.max(fight.Speed, 1)
	local cost = distance * TRAVEL_COST + math.abs(length(to_x - fight.X, to_z - fight.Z) - fight.Wanted)

	for _, ball in fight.Balls do
		const land = ball.Land - REACT
		const depth = get_depth(ball, x, z, to_x, to_z, travel, land)

		if depth > 0 then
			cost += HIT_COST + depth * DEPTH_COST
		elseif
			get_depth(ball, x, z, to_x, to_z, travel, land - MARGIN) > 0
			or get_depth(ball, x, z, to_x, to_z, travel, land + MARGIN) > 0
		then
			cost += CLOSE_COST
		end
	end

	for _, body in fight.Bodies do
		const share = if distance > 0
			then math.clamp(((body.X - x) * dx + (body.Z - z) * dz) / (distance * distance), 0, 1)
			else 0
		const closest = length(x + dx * share - body.X, z + dz * share - body.Z)
		const last = length(to_x - body.X, to_z - body.Z)
		cost += (math.max(body.Radius - closest, 0) + math.max(body.Radius - last, 0)) * BODY_COST
	end

	return cost
end

--- The best spot to walk to. If every spot gets hit it takes the one with the fewest hits.
--- Zones of snowballs that land later can be crossed. `last_x` and `last_z` are from the plan before this one.
const function Plan(fight: Fight, x: number, z: number, last_x: number?, last_z: number?): (number, number)
	--the player can be outside, for example after getting thrown back
	local best_x, best_z = math.clamp(x, fight.MinX, fight.MaxX), math.clamp(z, fight.MinZ, fight.MaxZ)
	local best = get_cost(fight, x, z, best_x, best_z)

	if last_x and last_z then
		const cost = get_cost(fight, x, z, last_x, last_z) - KEEP_BONUS
		if cost < best then
			best, best_x, best_z = cost, last_x, last_z
		end
	end

	for i = 1, ANGLES do
		const angle = i / ANGLES * math.pi * 2
		const cos, sin = math.cos(angle), math.sin(angle)

		for ring = 1, RINGS do
			const to_x, to_z = x + cos * ring * RING_STEP, z + sin * ring * RING_STEP
			if to_x < fight.MinX or to_x > fight.MaxX or to_z < fight.MinZ or to_z > fight.MaxZ then
				continue
			end

			const cost = get_cost(fight, x, z, to_x, to_z)
			if cost < best then
				best, best_x, best_z = cost, to_x, to_z
			end
		end
	end

	return best_x, best_z
end

return { Plan = Plan }
