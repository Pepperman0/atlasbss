const UI = require("@s/ui_schema/builder")

return UI.Tab("Autopilot", "rbxassetid://10723407389", {
	UI.Folder("Autopilot", {
		UI.Switch("Autopilot", "autopilot", false, {
			Confirm = "This changes most settings in this config and spends honey, tickets and materials. Press again to confirm.",
			ConfirmOn = "Enable",
		}),
		UI.Dropdown("Mode", "autopilot_mode", { "Auto", "Grow", "Support" }, "Auto", { Width = 200 }),
		UI.TextBox("Main Account (username)", "autopilot_main", "", { Width = 200 }),
		UI.Switch("Roll Spare Bees With Royal Jelly", "autopilot_jelly", true, {
			Tooltip = "Turns duplicate bees into missing helpers. Gifted, mythic, event, mutated and equipped bees are never touched.",
		}),
	}, { Enabled = true }),

	UI.Folder("Status", {
		UI.Label("Stage: ?", "autopilot_stage"),
		UI.Label("Saving for: ?", "autopilot_goal"),
		UI.Label("Missing: ?", "autopilot_needs"),
		UI.Label("Field: ?", "autopilot_field"),
		UI.Label("Blender: ?", "autopilot_blender"),
		UI.Label("Hive: ?", "autopilot_hive"),
	}, { Right = true, Enabled = true }),
})
