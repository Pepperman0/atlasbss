const UI = require("@s/ui_schema/builder")

return UI.Tab("Autopilot", "rbxassetid://10723407389", {
	UI.Folder("Autopilot", {
		UI.Switch("Autopilot", "autopilot", false, {
			Confirm = "This changes most settings in this config and spends honey, tickets and materials. Press again to confirm.",
			ConfirmOn = "Enable",
		}),
		UI.Switch("Dry Run", "autopilot_dry", false, {
			Tooltip = "Farms, fights and plants like normal, but only logs what it would buy, craft, hatch, feed, roll or donate.",
		}),
		UI.Dropdown(
			"Target",
			"autopilot_target",
			{ "Tad Alt", "Fuzzy Alt", "Guiding Alt", "Tide Account" },
			"Tad Alt",
			{
				Width = 200,
				Tooltip = "What this account becomes. Changing it later keeps every bee and item the new target can use.",
			}
		),
		UI.Dropdown("Mode", "autopilot_mode", { "Auto", "Grow", "Support" }, "Auto", { Width = 200 }),
		UI.TextBox("Main Account (username)", "autopilot_main", "", { Width = 200 }),
		UI.Dropdown("Bosses To Fight", "autopilot_bosses", {
			"King Beetle",
			"Tunnel Bear",
			"Ant Challenge",
			"Vicious Bee",
			"Mondo Chick",
			"Coconut Crab",
			"Windy Bee",
			"Snowbear",
		}, {
			["King Beetle"] = true,
			["Tunnel Bear"] = true,
			["Ant Challenge"] = true,
			["Vicious Bee"] = true,
			["Mondo Chick"] = true,
			["Coconut Crab"] = true,
			["Windy Bee"] = true,
			Snowbear = true,
		}, {
			Multiple = true,
			Width = 250,
		}),
		UI.Switch("Roll Spare Bees With Royal Jelly", "autopilot_jelly", true, {
			Tooltip = "Turns spare bees into ones the hive needs, and into mythic bees once that's worth it. Never replaces a mythic.",
		}),
		UI.Switch("Gift Bees", "autopilot_gift", true, {
			Tooltip = "Feeds spare favorite treats until a bee is gifted and uses star treats.",
		}),
		UI.Switch("Mutate Bees", "autopilot_mutate", true, {
			Tooltip = "Uses spare neonberries, bitterberries and atomic treats. Good mutations are kept.",
		}),
		UI.Switch("Equip Beequips", "autopilot_beequips", true),
		UI.Switch("Replace Gifted And Event Bees Outside The Plan", "autopilot_replace_all", false, {
			Confirm = "Gifted, mutated and event bees that the target doesn't use will be replaced for good, even when other bees are left. Press again to confirm.",
			ConfirmOn = "Enable",
		}),
		UI.Switch("Use Boosts", "autopilot_boost", true, {
			Tooltip = "Uses spare glitter, dice, extracts and potions when they make more honey than they're worth.",
		}),
		UI.Switch("Learn The Best Fields", "autopilot_learn", true, {
			Tooltip = "Tries every honey and material field for half an hour, then uses what really gave the most.",
		}),
		UI.Switch(
			"Save A Log File",
			"autopilot_log",
			true,
			{ Tooltip = "workspace/atlas/autopilot_log_<user id>.txt" }
		),
		UI.Switch("Discord Alerts", "autopilot_alerts", true, {
			Tooltip = "New mythic and gifted bees, gear, slots, errors and respawns. Needs the webhook in the Webhook tab.",
		}),
		UI.Switch("Data Reports", "autopilot_data", true, {
			Tooltip = "Sends a text file every 2 hours: honey, drops, crafts, time and problems. Made to be passed on.",
		}),
		UI.Button("Send Report Now", "autopilot_send_data"),
	}, { Enabled = true }),

	UI.Folder("Status", {
		UI.Label("Stage: ?", "autopilot_stage"),
		UI.Label("Saving for: ?", "autopilot_goal"),
		UI.Label("Waiting for: ?", "autopilot_needs"),
		UI.Label("After that: ?", "autopilot_next"),
		UI.Label("Field: ?", "autopilot_field"),
		UI.Label("Honey: ?", "autopilot_rate"),
		UI.Label("Blender: ?", "autopilot_blender"),
		UI.Label("Hive: ?", "autopilot_hive"),
		UI.Label("Gifted: ?", "autopilot_gifts"),
		UI.Label("Wind Shrine: ?", "autopilot_shrine"),
		UI.Label("Self-check: ?", "autopilot_health"),
		UI.Label("Stuck quests: ?", "autopilot_stuck"),
	}, { Right = true, Enabled = true }),
})
