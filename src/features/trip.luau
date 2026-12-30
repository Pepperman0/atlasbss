-- Planters, quest bears and toys are often ready at the same time.
-- This plans one trip around all of them, instead of one for every task.

const State = require("@s/state")
const EnabledTasks = require("@s/core/manager").EnabledTasks
const Travel = require("@s/movement/pathfinding/travel")

export type Stop = {
	Task: string,
	Position: Vector3,
	Item: any,
	--- Goes before everything else
	Urgent: boolean?,
}

--the plan stays the same while the player follows it
const CLOSE = 60
const SKIP_TIME = 300

const providers: { [string]: (() -> { Stop })? } = {}
const skip_until: { [string]: number? } = {}
const waiting_for: { [string]: string? } = {}

type Planned = { Key: string, Position: Vector3 }
local order: { Planned } = {}
local planned_at = Vector3.zero

const function get_key(stop: Stop): string
	return `{stop.Task} {stop.Position}`
end

--- `get_stops` returns what the task would do now, so it has to be awake when that is not empty
const function Register(name: string, get_stops: () -> { Stop })
	providers[name] = get_stops
end

const function follow_plan(stops: { [string]: Stop }, count: number): { Stop }?
	const left: { Planned } = {}
	local at = planned_at

	for _, planned in order do
		if stops[planned.Key] then
			table.insert(left, planned)
		elseif #left == 0 then
			--this one is done, so the player should be there now
			at = planned.Position
		end
	end

	if #left ~= count or (State.Root.Position - at).Magnitude > CLOSE then
		return nil
	end

	order, planned_at = left, at
	const sorted: { Stop } = {}
	for _, planned in left do
		table.insert(sorted, assert(stops[planned.Key]))
	end
	return sorted
end

--- Returns the stops of this task in the best order, or nil if a stop of another task comes first
const function Plan(name: string, own: { Stop }): { Stop }?
	const now = os.clock()
	const all: { Stop } = table.clone(own)

	for task_name, get_stops in providers do
		if task_name == name or not EnabledTasks[task_name] then
			continue
		end

		for _, stop in get_stops() do
			if now >= (skip_until[get_key(stop)] or 0) then
				table.insert(all, stop)
			end
		end
	end

	const by_key: { [string]: Stop } = {}
	local count = 0
	for _, stop in all do
		const key = get_key(stop)
		if not by_key[key] then
			count += 1
		end
		by_key[key] = stop
	end

	local sorted = follow_plan(by_key, count)
	if not sorted then
		sorted = Travel.Sort(all, function(stop: Stop): Vector3
			return stop.Position
		end)

		for i, stop in sorted do
			if stop.Urgent then
				table.remove(sorted, i)
				table.insert(sorted, 1, stop)
				break
			end
		end

		order = {}
		planned_at = State.Root.Position
		for i, stop in sorted do
			order[i] = { Key = get_key(stop), Position = stop.Position }
		end
	end

	const first = sorted[1]
	if first and first.Task ~= name then
		const key = get_key(first)
		if waiting_for[name] ~= key then
			waiting_for[name] = key
			return nil
		end

		--the other task did not do it, so stop waiting for it
		skip_until[key] = now + SKIP_TIME
		order = {}
	end

	waiting_for[name] = nil
	const mine: { Stop } = {}
	for _, stop in sorted do
		if stop.Task == name then
			table.insert(mine, stop)
		end
	end
	return mine
end

return {
	Register = Register,
	Plan = Plan,
}
