-- Picks up what an anomaly left in its field
const Manager = require("@s/core/manager")
const State = require("@s/state")
const Items = require("@s/listeners/state").Items
const Field = require("@s/movement/field")
const Move = require("@s/movement").Move
const Loot = require("@s/features/loot")
const CanPlay = require("@s/features/anomalies/can_play")

--the drops can take a moment to appear
const WAIT_SECONDS = 6
const MAX_SECONDS = 30
--after this they're gone
const EXPIRES = 60

const function finish(): boolean
	Items.AnomalyLoot = nil
	Manager.EnabledTasks.anomaly_loot = nil
	return true
end

Manager.Add("anomaly_loot", function(context)
	const loot = Items.AnomalyLoot
	if not loot or os.clock() - loot.At > EXPIRES or not CanPlay(loot.Field) then
		return finish()
	end

	const console = assert(State.Console)
	console.Status(nil, "Collecting the anomaly loot in", loot.Field)
	Field.Set(loot.Field)

	const center = assert(State.FieldPosition)
	if Field.Find(State.Root.Position) ~= loot.Field and not Move(center, loot.Field) then
		return if context.Cancelled then false else finish()
	end

	Loot(loot.Field, WAIT_SECONDS, MAX_SECONDS, { center })
	--something more important came in between, the rest is picked up after it
	if context.Cancelled then
		return false
	end
	finish()
	return false
end)

return nil
