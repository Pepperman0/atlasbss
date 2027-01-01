const Manager = require("@s/core/manager")
const State = require("@s/state")
const Badges = require("@s/features/badges")
const Autopilot = require("@s/features/autopilot")

const Field = require("@s/movement/field")
const IsMobReady = require("@s/remotes").IsMobReady

const Config = require("@s/core/config")
const StateConfig = Config.State

Manager.Add("set_field", function()
	const console = assert(State.Console)
	const badge_field = if StateConfig.badges then Badges.GetField() else nil
	--both already leave out fields with a boss in them
	const picked = badge_field or Autopilot.GetField()
	local field = picked or StateConfig.field

	local reason: string?
	if not picked and field == "Coconut Field" and IsMobReady("CoconutCrab") then
		field = "Spider Field"
		reason = "Coconut Crab is alive"
	elseif not picked and field == "Stump Field" and not StateConfig.snail and IsMobReady("StumpSnail") then
		field = "Pine Tree Forest"
		reason = "Stump Snail is alive"
	end

	if reason then
		const previous = StateConfig.field
		Config.Set("field", field, true)

		const notify = assert(State.Notify)
		notify("Field switched", `Switched from {previous} to {field} because {reason}.`, { Persistent = true })
		console.Log(`Switched from {previous} to {field} ({reason})`)
	end

	if field ~= State.FieldName then
		Field.Set(field, true, true)
	end

	console.Status(true, if badge_field then `Farming {field} for its badge` else `Farming {field}`)
	return "farm"
end)

Manager.EnabledTasks.set_field = true

const function refresh()
	Badges.Reset()
	Manager.Cancel("set_field", true, State.Task1, "Cancelled")
end

for _, name in { "badges", "badges_bl", "badges_prio" } do
	Config.OnChange(name, refresh)
end

return nil
