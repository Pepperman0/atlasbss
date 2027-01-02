const Types = require("@s/types")
const UI = require("@s/ui_schema/builder")
const Choices = require("@s/utils/constants/autopilot_choices")
const EveryField = require("@s/movement/field").EveryField

const WRAP: Types.LabelOptions = { Wrap = true }
const TARGETS = { Choices.NoTarget, table.unpack(Choices.Targets) }

return UI.Tab("Autopilot", "rbxassetid://10723407389", {
	UI.NavBar("Home", {
		UI.Folder("Autopilot", {
			UI.Switch("Autopilot", "autopilot", false, {
				Tooltip = "Runs the whole account. After turning it on, open Setup and do steps 1 to 3. Until then it only farms.",
			}),
			UI.Switch("Pause", "autopilot_pause", false, {
				Tooltip = "Stops everything, the character stands still until this is turned off.",
				ShowIf = { Id = "autopilot" },
			}),
			UI.Label("Turn on Autopilot to begin", "autopilot_headline", WRAP),
			UI.Label("", "autopilot_progress", WRAP),
			UI.Label("", "autopilot_time", WRAP),
			UI.Label(
				"Other tabs are hidden while it's on. Show All Atlas Tabs in Advanced brings them back.",
				nil,
				WRAP
			),
		}, { Enabled = true }),

		UI.Folder("Right Now", {
			UI.Label("Doing: ?", "autopilot_field", WRAP),
			UI.Label("Honey: ?", "autopilot_rate", WRAP),
			UI.Label("Saving for: ?", "autopilot_goal", WRAP),
			UI.Label("Waiting for: ?", "autopilot_needs", WRAP),
			UI.Label("After that: ?", "autopilot_next", WRAP),
		}, { Right = true, Enabled = true }),

		UI.Folder("Why Did It Do That", {
			UI.Label("Nothing yet", "autopilot_why", WRAP),
		}, { Enabled = true }),

		UI.Folder("Something Wrong?", {
			UI.Label("Press this and paste it to whoever is helping you. It has no usernames in it.", nil, WRAP),
			UI.Button("Copy Info For Help", "autopilot_help"),
		}, { Right = true, Enabled = true }),
	}),

	UI.NavBar("Setup", {
		UI.Folder("1. Pick What It Should Become", {
			UI.Dropdown("Target", "autopilot_target", TARGETS, Choices.NoTarget, { Width = 200 }),
			UI.Label("", "autopilot_target_info", WRAP),
			UI.Dropdown("Fields For The Guiding Star", "autopilot_star_field", EveryField, {
				["Pine Tree Forest"] = true,
			}, {
				Multiple = true,
				Max = 5,
				Width = 200,
				ShowIf = { Id = "autopilot_target", Value = "Guiding Alt" },
				Tooltip = "Where your main farms, up to five fields. A star lands in one of the five fields this account collected the least in, so it never farms in these. You can pick fields this account hasn't unlocked yet.",
			}),
			UI.Dropdown("Speed", "autopilot_speed", Choices.Speeds, "Fast", { Width = 200 }),
			UI.Label("", "autopilot_speed_info", WRAP),
			UI.Dropdown("Bees You Already Have", "autopilot_rule", Choices.Rules, "Keep Gifted And Event Bees", {
				Width = 250,
			}),
			UI.Label("", "autopilot_rule_info", WRAP),
			UI.TextBox("Main Account (username)", "autopilot_main", "", { Width = 200 }),
			UI.Label(
				"Only for alts: once it's ready, the alt supports this account when it's in the server.",
				nil,
				WRAP
			),
		}, { Enabled = true }),

		UI.Folder("2. Read The Plan", {
			UI.Label("Turn on the Autopilot switch in Home to see the plan", "autopilot_plan", WRAP),
			UI.Button("Refresh", "autopilot_plan_refresh"),
		}, { Right = true, Enabled = true }),

		UI.Folder("3. Press Start Twice", {
			UI.Label(
				"Until you press Start it only farms. Nothing is bought, hatched, fed or given away.",
				"autopilot_started",
				WRAP
			),
			UI.Button("Start", "autopilot_start", {
				Confirm = "This spends honey, tickets and items by the plan, and replaces the bees it lists. Press again to confirm.",
			}),
		}, { Right = true, Enabled = true }),
	}),

	UI.NavBar("Limits", {
		UI.Folder("Never Spend Below", {
			UI.TextBox("Keep Honey (like 500m or 2b)", "autopilot_keep_honey", "", { Width = 220 }),
			UI.TextBox("Keep Tickets", "autopilot_keep_tickets", "", { Width = 220 }),
			UI.Dropdown(
				"Never Use These",
				"autopilot_keep_items",
				Choices.Items,
				nil,
				{ Multiple = true, Width = 250 }
			),
			UI.Label("", "autopilot_limits_info", WRAP),
		}, { Enabled = true }),

		UI.Folder("Protected Bees", {
			UI.Dropdown("Never Replace These Types", "autopilot_lock_types", Choices.Bees, nil, {
				Multiple = true,
				Width = 250,
			}),
			UI.TextBox("Never Replace These Slots (like 1,1 3,4)", "autopilot_lock_slots", "", { Width = 250 }),
			UI.Label("Column and row, counted from the bottom left of the hive.", nil, WRAP),
			UI.Label("", "autopilot_lock_info", WRAP),
			UI.Switch("Replace Blue Mythic Bees When Turning Red Or White", "autopilot_convert", false, {
				Confirm = "Red and white mains start as a blue hive. With this on, blue mythic bees without a gift, mutation or beequip are rolled over for good once it's ready to switch. Press again to confirm.",
				ConfirmOn = "Enable",
			}),
		}, { Enabled = true }),

		UI.Folder("Leave These Alone", {
			UI.Dropdown(
				"Autopilot Doesn't Touch",
				"autopilot_leave",
				Choices.Parts,
				nil,
				{ Multiple = true, Width = 250 }
			),
			UI.Dropdown(
				"Bosses To Fight",
				"autopilot_bosses",
				Choices.Bosses,
				Choices.AllBosses,
				{ Multiple = true, Width = 250 }
			),
			UI.Dropdown("Longest Quest", "autopilot_quest_hours", Choices.QuestHours, "12 hours", {
				Width = 200,
				Tooltip = "Collect quests that would take longer than this at your speed wait until the account is faster.",
			}),
			UI.Switch("Roll Spare Bees With Royal Jelly", "autopilot_jelly", true, {
				Tooltip = "Turns spare bees into ones the hive needs, and into mythic bees once that's worth it.",
			}),
			UI.Switch("Gift Bees", "autopilot_gift", true, {
				Tooltip = "Feeds spare favorite treats until a bee is gifted and uses star treats.",
			}),
			UI.Switch("Mutate Bees", "autopilot_mutate", true, {
				Tooltip = "Uses spare neonberries, bitterberries and atomic treats. Good mutations are kept.",
			}),
			UI.Switch("Equip Beequips", "autopilot_beequips", true),
			UI.Switch("Use Boosts", "autopilot_boost", true, {
				Tooltip = "Uses spare glitter, dice, extracts and potions when they make more honey than they're worth.",
			}),
			UI.Switch("Use Ticket Converters", "autopilot_converters", true, {
				Tooltip = "Empties a full bag with spare tickets, once the time it saves makes more honey than a ticket is worth.",
			}),
			UI.Switch("Print Stickers", "autopilot_printer", true, {
				Tooltip = "Buys a basic egg for the Sticker Printer every hour, once it costs less than 5% of an hour of honey.",
			}),
			UI.Switch("Play Runes", "autopilot_runes", true, {
				Tooltip = "Activates runes that fit your hive combos and plays what they start. Stops once farming makes more than 150m an hour, quests still get them.",
			}),
			UI.Switch("Learn The Best Fields", "autopilot_learn", true, {
				Tooltip = "Tries every honey and material field for half an hour, then uses what really gave the most.",
			}),
		}, { Right = true, Enabled = true }),
	}),

	UI.NavBar("Needs You", {
		UI.Folder("Only You Can Do These", {
			UI.Label("Nothing right now", "autopilot_stuck", WRAP),
		}, { Enabled = true }),

		UI.Folder("Quests For Later", {
			UI.Label("None", "autopilot_later", WRAP),
			UI.Label(
				"Quests that would take too long at your speed. Change it with Longest Quest in Limits.",
				nil,
				WRAP
			),
		}, { Enabled = true }),

		UI.Folder("Turned Off By Itself", {
			UI.Label("Nothing, everything works", "autopilot_health", WRAP),
		}, { Right = true, Enabled = true }),
	}),

	UI.NavBar("Advanced", {
		UI.Folder("Atlas", {
			UI.Switch("Show All Atlas Tabs", "autopilot_all_tabs", false, {
				Tooltip = "While autopilot is on, the tabs it manages are hidden. Settings marked with (autopilot) can be changed back by it.",
			}),
			UI.Switch("Only Show What It Would Do", "autopilot_dry", false, {
				Tooltip = "Keeps farming, but only writes down what it would buy, craft, hatch, feed, roll or donate.",
			}),
			UI.Dropdown("Mode", "autopilot_mode", { "Auto", "Grow", "Support" }, "Auto", {
				Width = 200,
				Tooltip = "Auto supports the main account once the alt is ready. Grow never does, Support starts right away.",
			}),
		}, { Enabled = true }),

		UI.Folder("Discord And Logs", {
			UI.Switch("Discord Alerts", "autopilot_alerts", true, {
				Tooltip = "New mythic and gifted bees, gear, slots, errors and a status every hour. Needs the webhook in the Webhook tab.",
			}),
			UI.Switch("Data Reports", "autopilot_data", false, {
				Tooltip = "Sends a text file to your own webhook every 2 hours: honey, drops, crafts, time and problems. Nothing is sent anywhere else.",
			}),
			UI.Switch("Put My Username In Reports", "autopilot_data_name", false, {
				Indent = true,
				ShowIf = { Id = "autopilot_data" },
			}),
			UI.Button("Send Report Now", "autopilot_send_data"),
			UI.Switch("Save A Log File", "autopilot_log", true, {
				Tooltip = "workspace/atlas/autopilot_log_<user id>.txt",
			}),
		}, { Enabled = true }),

		UI.Folder("Details", {
			UI.Label("Stage: ?", "autopilot_stage", WRAP),
			UI.Label("Hive: ?", "autopilot_hive", WRAP),
			UI.Label("Gifted: ?", "autopilot_gifts", WRAP),
			UI.Label("Blender: ?", "autopilot_blender", WRAP),
			UI.Label("Wind Shrine: ?", "autopilot_shrine", WRAP),
		}, { Right = true, Enabled = true }),
	}),
})
