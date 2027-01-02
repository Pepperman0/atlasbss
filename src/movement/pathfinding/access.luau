-- What an account can't use yet: cannons, the slingshot and portals want discovered bee types, gates want bees or badges
const Types = require("@s/types")
const Remotes = require("@s/remotes")

const Waypoints: Types.Waypoints = require("@s/movement/pathfinding/mesh_data/waypoints")
const Connections = require("@s/movement/pathfinding/mesh_data/connections") :: Types.Connections
const CannonLinks = require("@s/movement/pathfinding/mesh_data/cannonlinks") :: Types.Connections
const JumpLinks = require("@s/movement/pathfinding/mesh_data/jumplinks") :: Types.Connections

--every other shortcut is a place that the red cannon shoots to
const RED_CANNON = "Red Cannon"
const TOYS: { [string]: string? } = {
	BluePortal = "Blue Portal",
	RedPortal = "Red Portal",
	BlueCannon = "Blue Cannon",
	YellowCannon = "Yellow Cannon",
	Slingshot = "Slingshot",
}
--closed while the crab is alive, the tasks for the crab and its field look at that themselves
const IGNORED_GATES: { [string]: boolean? } = { ["Coconut Gate"] = true }

const CHECK_SECONDS = 5
--points are near the floor, and the character is wider than the line between two of them
const DOOR_MARGIN = Vector3.new(1, 4, 1)

type Link = { read From: number, read To: number }
type Gate = { read Requirements: Instance, read Links: { Link } }

const reqs_of: { [Instance]: { Types.StatReq }? } = {}

--- Anything that can't be read counts as open, the way it was before there were checks
const function is_open(module: Instance?): boolean
	if not module then
		return true
	end
	const ok, met = pcall(function(): boolean
		const reqs = reqs_of[module] or require(module :: any) :: { Types.StatReq }
		reqs_of[module] = reqs
		return Remotes.StatTools.CheckReqs(Remotes.Cache(), reqs)
	end)
	return not ok or met ~= false
end

const function is_toy_open(name: string): boolean
	const toy = workspace.Toys:FindFirstChild(name)
	return is_open(if toy then toy:FindFirstChild("Requirements") else nil)
end

--- True when the line from `a` to `b` goes through a box around the origin
const function crosses(a: Vector3, b: Vector3, half: Vector3): boolean
	const delta = b - a
	local first, last = 0, 1
	for _, axis in { "X", "Y", "Z" } do
		const start: number, move: number = (a :: any)[axis], (delta :: any)[axis]
		const size: number = (half :: any)[axis]
		if math.abs(move) < 1e-6 then
			if math.abs(start) > size then
				return false
			end
		else
			const one, two = (-size - start) / move, (size - start) / move
			first = math.max(first, math.min(one, two))
			last = math.min(last, math.max(one, two))
			if first > last then
				return false
			end
		end
	end
	return true
end

local gates: { Gate }?

--- Every gate with the connections that go through its door. The map never changes, so one search is enough.
const function get_gates(): { Gate }
	if gates then
		return gates
	end

	--jumps are only in the mesh while they're turned on, which can change later
	const links: { Link } = {}
	for _, mesh in { Connections, JumpLinks } do
		for from, edges in mesh do
			const shortcuts = CannonLinks[from]
			for to in edges do
				--cannons fly over gates
				if not (shortcuts and shortcuts[to]) and Waypoints[from] and Waypoints[to] then
					table.insert(links, { From = from, To = to })
				end
			end
		end
	end

	--the longest one of every point, so that most of them can be skipped
	const reach: { [number]: number } = {}
	for _, link in links do
		const length = (Waypoints[link.To] - Waypoints[link.From]).Magnitude
		reach[link.From] = math.max(reach[link.From] or 0, length)
	end

	const list: { Gate } = {}
	const folder = workspace:FindFirstChild("Gates")
	for _, model in if folder then folder:GetChildren() else {} do
		const door, requirements = model:FindFirstChild("Door"), model:FindFirstChild("Requirements")
		if IGNORED_GATES[model.Name] or not requirements or not door or not door:IsA("BasePart") then
			continue
		end

		const half = door.Size * 0.5 + DOOR_MARGIN
		const radius = half.Magnitude
		const frame, center = door.CFrame, door.Position
		const through: { Link } = {}
		for _, link in links do
			const start = Waypoints[link.From]
			if (start - center).Magnitude > radius + reach[link.From] then
				continue
			end
			if crosses(frame:PointToObjectSpace(start), frame:PointToObjectSpace(Waypoints[link.To]), half) then
				table.insert(through, link)
			end
		end
		if #through > 0 then
			table.insert(list, { Requirements = requirements, Links = through })
		end
	end
	gates = list
	return list
end

local checked_at = -math.huge
local locked: { Link } = {}

--- Connections that this account can't use right now
return function(): { Link }
	const now = os.clock()
	if now - checked_at < CHECK_SECONDS then
		return locked
	end
	checked_at = now

	const list: { Link } = {}
	const open: { [string]: boolean? } = {}
	for from, edges in CannonLinks do
		for to, label in edges do
			const toy = TOYS[label or ""] or RED_CANNON
			if open[toy] == nil then
				open[toy] = is_toy_open(toy)
			end
			if not open[toy] then
				table.insert(list, { From = from, To = to })
			end
		end
	end
	for _, gate in get_gates() do
		if not is_open(gate.Requirements) then
			table.move(gate.Links, 1, #gate.Links, #list + 1, list)
		end
	end
	locked = list
	return list
end
