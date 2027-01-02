-- Uses items that boost pollen while the bees are in the field, when that makes more honey than the item costs.

const State = require("@s/state")
const Remotes = require("@s/remotes")
const Field = require("@s/movement/field")
const Plan = require("@s/features/autopilot/plan")
const Health = require("@s/features/autopilot/health")
const Report = require("@s/features/autopilot/report")
const Stats = require("@s/features/autopilot/stats")

--the server needs a moment to take the item
const CONFIRM_SECONDS = 2
const RETRY_COOLDOWN = 120
const MAX_FAILS = 3

--os.clock of the last use, the game saves these as well but not for every item
const last_used: { [string]: number? } = {}
const fails: { [string]: number? } = {}

const function is_ready(boost: Plan.PlanBoost): boolean
	const last = last_used[boost.Item]
	if last and os.clock() - last < boost.Seconds then
		return false
	end

	--used before a rejoin
	const times = Remotes.Cache().PlayerActiveTimes
	const time = if times then times[boost.Name] else nil
	return not time or workspace:GetServerTimeNow() - time >= boost.Seconds
end

--- Uses one item. `spare` is what no goal needs, `income` the honey per hour. Returns true when something was used.
const function Use(
	field: string?,
	is_boosted: boolean,
	spare: { [string]: number? },
	income: number,
	color: string?
): boolean
	if Health.IsDisabled("boosts") then
		return false
	end

	const root = State.Root
	if not field or State.FarmingFieldName ~= field or not root or Field.Find(root.Position) ~= field then
		return false
	end

	const boost = Plan.GetBoost(spare, income, is_boosted, function(boost)
		return (fails[boost.Item] or 0) < MAX_FAILS and is_ready(boost)
	end, color)
	if not boost or Report.Dry(`use {boost.Name}`, "use", boost.Name, "in", field) then
		return false
	end

	const before = (Remotes.Cache().Eggs :: { [string]: number? })[boost.Item] or 0
	last_used[boost.Item] = os.clock()
	Remotes.Event.PlayerActivesCommand({ Name = boost.Name :: any })
	task.wait(CONFIRM_SECONDS)

	const after = (Remotes.RefreshCache().Eggs :: { [string]: number? })[boost.Item] or 0
	if after < before then
		fails[boost.Item] = nil
		assert(State.Console).Log("Used", boost.Name, "in", field)
		Stats.Count("Boosts", boost.Name)
		return true
	end

	--tries again soon, and stops when it never works
	Stats.Count("Fails", `use {boost.Name}`)
	const count = (fails[boost.Item] or 0) + 1
	fails[boost.Item] = count
	last_used[boost.Item] = os.clock() - boost.Seconds + RETRY_COOLDOWN
	if count >= MAX_FAILS then
		Report.Event(`{boost.Name} can't be used, leaving it alone until the next start`)
	end
	return false
end

return { Use = Use }
