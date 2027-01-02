const Manager = require("@s/core/manager")
const State = require("@s/state")
const StateConfig = require("@s/core/config").State
const Badges = require("@s/features/badges")
const Autopilot = require("@s/features/autopilot")

const Field = require("@s/movement/field")
const IsMobReady = require("@s/remotes").IsMobReady

local last_reason: string?
local dismiss: (() -> ())?

const function avoid_boss(field: string): (string, string?)
	if field == "Coconut Field" and IsMobReady("CoconutCrab") then
		return "Spider Field", "Coconut Crab is alive"
	elseif field == "Stump Field" and not StateConfig.snail and IsMobReady("StumpSnail") then
		--that one wants 15 bees, Stump Field only 10
		const other = if Field.FieldNames["Pine Tree Forest"] then "Pine Tree Forest" else "Bamboo Field"
		return other, "Stump Snail is alive"
	end

	return field, nil
end

Manager.Add("set_field", function()
	--both already leave out fields with a boss in them
	const picked = (if StateConfig.badges then Badges.GetField() else nil) or Autopilot.GetField()
	const wanted = picked or StateConfig.field
	local field: string, reason: string? = wanted, nil
	if not picked then
		field, reason = avoid_boss(wanted)
	end
	const console = assert(State.Console)

	if reason ~= last_reason then
		last_reason = reason

		if dismiss then
			dismiss()
			dismiss = nil
		end

		if reason then
			const message = `Farming {field} instead of {wanted}: {reason}`
			const notify = assert(State.Notify)

			dismiss = notify("Field switched", message, { Persistent = true })
			console.Log(message)
		end
	end

	if field ~= State.FieldName then
		Field.Set(field, true, true)
	end

	console.Status(true, `Farming {field}`)
	return "farm"
end)

Manager.EnabledTasks.set_field = true
return nil
