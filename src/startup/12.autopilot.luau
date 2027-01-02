const Config = require("@s/core/config")
const StateConfig = Config.State
const State = require("@s/state")
const Tasks = require("@s/core/tasks")

const Autopilot = require("@s/features/autopilot")
const Consent = require("@s/features/autopilot/consent")
const MarkManaged = require("@s/library/managed")
const Limits = require("@s/features/autopilot/limits")
const Overview = require("@s/features/autopilot/overview")
const Report = require("@s/features/autopilot/report")
const Choices = require("@s/utils/constants/autopilot_choices")

const UPDATE_INTERVAL = 5
--changing one of these gives another plan
const PLAN_SETTINGS = {
	"autopilot_target",
	"autopilot_star_field",
	"autopilot_rule",
	"autopilot_lock_types",
	"autopilot_lock_slots",
	"autopilot_convert",
	"autopilot_keep_honey",
	"autopilot_keep_tickets",
	"autopilot_keep_items",
	"autopilot_leave",
	"autopilot_speed",
}
--below this a phone draws more than it plays
const LIGHT_FPS = 30
const NORMAL_FPS = 60

const function update_marks()
	const ui = State.UI
	if ui then
		pcall(MarkManaged, ui.Items, Autopilot.State.Managed, StateConfig.autopilot)
	end
end

local told_to_start = false

--- Turning it on looks like enough, so say once that it isn't
const function tell_to_start()
	const notify = State.Notify
	if told_to_start or not notify or not StateConfig.autopilot or Consent.IsStarted() then
		return
	end
	told_to_start = true
	notify(
		"Autopilot",
		"It only farms for now. Open Autopilot > Setup, pick what this account should become, read the plan and press Start.",
		{ Type = "warning", Persistent = true }
	)
end

const function update_loop()
	tell_to_start()
	Tasks.Cancel("autopilot_overview")
	update_marks()
	Overview.UpdateInfo()
	if not StateConfig.autopilot then
		return
	end

	Tasks.Add("autopilot_overview", function()
		while true do
			--one broken text shouldn't keep the others from showing
			pcall(Overview.Update)
			update_marks()
			task.wait(UPDATE_INTERVAL)
		end
	end)
	task.defer(Overview.UpdatePlan)
end

const function update_fps(speed: Config.ConfigValue?)
	const set_cap = getgenv().setfpscap
	if type(set_cap) == "function" and (speed == "Light" or State.LightMode) then
		State.LightMode = speed == "Light"
		pcall(set_cap, if speed == "Light" then LIGHT_FPS else NORMAL_FPS)
	end
end

--- Tad Alt used to be the default, and defaults aren't saved. Who started it would be asked to pick again.
--- Only for that one: another target was saved, so not finding it means the player has since moved off it.
const function restore_target()
	const stored = Consent.GetStartedTarget()
	if stored == "Tad Alt" and StateConfig.autopilot_target == Choices.NoTarget then
		Config.Set("autopilot_target", stored)
	end
end

restore_target()
Config.Subscribe("autopilot_target", restore_target)
Config.Subscribe("autopilot", update_loop)
for _, id in PLAN_SETTINGS do
	Config.Subscribe(id, function()
		Autopilot.Reset()
		Overview.UpdateInfo()
		if StateConfig.autopilot then
			task.defer(Overview.UpdatePlan)
		end
	end)
end
Config.Subscribe("autopilot_speed", update_fps)
Config.OnChange("autopilot_plan_refresh", Overview.UpdatePlan)

Config.OnChange("autopilot_start", function()
	const notify = assert(State.Notify)
	if not StateConfig.autopilot then
		notify("Autopilot", "First turn on the Autopilot switch in Home.", { Type = "error" })
		return
	end
	if StateConfig.autopilot_target == Choices.NoTarget then
		notify("Autopilot", "First pick what this account should become, in step 1.", { Type = "error" })
		return
	end

	Limits.ResetOwnSlots()
	Consent.Start()
	Config.Set("autopilot_dry", false)
	Autopilot.Reset()
	Overview.Update()
	Report.Event("Started the plan for", StateConfig.autopilot_target)
	notify("Autopilot", `Started: {StateConfig.autopilot_target}. It does the rest, check Needs You now and then.`)
end)

Config.OnChange("autopilot_help", function()
	const notify = assert(State.Notify)
	setclipboard(Overview.GetHelp())
	notify("Autopilot", "Copied. Paste it to whoever is helping you.")
end)

Config.OnChange("autopilot_pause", function(paused)
	if StateConfig.autopilot then
		Config.Set("autofarm", paused ~= true)
		Overview.UpdateInfo()
	end
end)

update_fps(StateConfig.autopilot_speed)
update_loop()
return nil
