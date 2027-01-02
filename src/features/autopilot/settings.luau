const Types = require("@s/types")
const Services = require("@s/services")
const StateConfig = require("@s/core/config").Values
const Plan = require("@s/features/autopilot/plan")
const Limits = require("@s/features/autopilot/limits")

const IsBeesmas = require("@s/remotes").IsBeesmas
const PlanterNames = require("@s/utils/constants/planters/planter_names")
const QuestPlanters = require("@s/utils/constants/planters/quest_planters")

const function set_of(list: { string }): { [string]: boolean? }
	const set: { [string]: boolean? } = {}
	for _, name in list do
		set[name] = true
	end
	return set
end

const ALL_NPCS = set_of({
	"Bee Bear",
	"Black Bear",
	"Brown Bear",
	"Bucko Bee",
	"Dapper Bear",
	"Honey Bee",
	"Mother Bear",
	"Onett",
	"Panda Bear",
	"Polar Bear",
	"Riley Bee",
	"Science Bear",
	"Spirit Bear",
})

--on in every stage
const always_on = {
	--farming
	"convert_honey",
	"convert_balloon",
	"pop_star",
	"bubbles",
	"balloons",
	"honey_tokens",
	"blooms",
	"leaves",
	"sparkles",
	"fireflies",
	"badges_claim",
	"auto_rejoin",
	"webhook_disconnect",
	"avoid_mobs",
	"lobs",

	--stickers, the stack only gets ones that are there twice
	"hidden_stickers",
	"stacker",

	--quests
	"quest_enabled",
	"quest_pollen",
	"quest_goo",
	"quest_mobs",
	"quest_ants",
	"quest_rage_tokens",
	"quest_puffs",
	"quest_petals",
	"quest_memory_match",
	"quest_craft",
	"quest_items",
	"quest_toys",
	"quest_planters",
	"quest_feed_bees",
	"quest_rj",
	"quest_windshrine",
	"quest_share_beans",
	"quest_tools",
	"quest_blackbear",
	"quest_motherbear",
	"quest_pandabear",
	"quest_sciencebear",
	"quest_dapperbear",
	"quest_onett",
	"quest_spiritbear",
	"quest_brownbear",
	"quest_buckobee",
	"quest_honeybee",
	"quest_polarbear",
	--only work on the side, the field is picked by what everything in it is worth
	"quest_blackbear2",
	"quest_rileybee",

	--planters
	"planters_enabled",
	"planters_nectar_harvest_at_percentage",
	"planters_nectar_comforting",
	"planters_nectar_motivating",
	"planters_nectar_satisfying",
	"planters_nectar_refreshing",
	"planters_nectar_invigorating",

	--toys
	"toys_enabled",
	"wealth_clock",
	"windshrine",
	"honeystorm",
	"sprout_summoner",
	--free once a day after three mythic bee types
	"meteor",
	"dispenser_blueberry",
	"dispenser_honey",
	"dispenser_strawberry",
	"dispenser_treat",
	"dispenser_coconut",
	"dispenser_antpass",
	"dispenser_royaljelly",
	"dispenser_glue",
	"memorymatch_basic",
	"memorymatch_mega",
	"memorymatch_night",
	"memorymatch_extreme",
	--the royal jelly dispenser can only be reached with it
	"cannon",

	"sprouts_enabled",
	"puffs_enabled",
	"puffs_high_lvl_priority",
	"boosters_enabled",
}

const beesmas = {
	"quest_xmas",
	"quest_xmas_prio",
	"quest_beebear",
	"quest_gummybear",
	"beesmas_feast",
	"candles",
	"gingerbread_house",
	"onett_lid_art",
	"gift_boxes",
	"samovar",
	"stockings",
	"snow_machine",
	"memorymatch_winter",
	"convert_festive_gift",
}

--spends items that the plan needs, or works against it
const always_off = {
	"materials",
	"stingers",
	"starsaw",
	"crab_oil",
	"vials_donate",
	"stacker_tickets",
	"ant_buy_pass",
	"planters_nectar_harvest_after_time",
	"planters_nectar_farm_field",
	"snail",
	"badges",
	"rbc_enabled",
}

--names in the bosses dropdown and the setting of each
const BOSSES: { [string]: string } = {
	["King Beetle"] = "king_beetle",
	["Tunnel Bear"] = "tunnel_bear",
	["Ant Challenge"] = "ant",
	["Vicious Bee"] = "vicious",
	["Mondo Chick"] = "mondo",
	["Coconut Crab"] = "crab",
	["Windy Bee"] = "windy",
	Snowbear = "snowbear",
}

const BOOSTERS: { [string]: string } =
	{ Blue = "Blue Field Booster", Red = "Red Field Booster", White = "Field Booster" }

const MOBS = { "ladybug", "beetle", "spider", "mantis", "scorpion", "werewolf" }

--less to load, draw and run around for. Everything in here only adds a few percent.
const LIGHT_OFF = {
	"hidden_stickers",
	"stacker",
	"sparkles",
	"lobs",
	"meteor",
	"honeystorm",
	"sprout_summoner",
	"sprouts_enabled",
	"memorymatch_basic",
	"memorymatch_mega",
	"memorymatch_night",
	"memorymatch_extreme",
	"memorymatch_winter",
}
--all of these can be turned off again without a rejoin
const LIGHT_HIDDEN = {
	"hide_particles",
	"hide_duped_tokens",
	"hide_marks",
	"hide_blooms",
	"hide_other_players",
	"hide_main",
}

--what "Leave These Alone" turns off besides the things that are bought or used
const PART_SETTINGS: { [string]: { string } } = {
	Planters = { "planters_enabled", "quest_planters" },
	Stickers = { "hidden_stickers", "stacker" },
	Quests = { "quest_enabled" },
	["Mobs And Bosses"] = {
		"ladybug",
		"beetle",
		"spider",
		"mantis",
		"scorpion",
		"werewolf",
		"king_beetle",
		"tunnel_bear",
		"ant",
		"vicious",
		"mondo",
		"crab",
		"windy",
		"snowbear",
		"quest_mobs",
		"quest_ants",
	},
	["Feeding Treats"] = { "hive_lvl_up", "hive_buy_treats", "quest_feed_bees" },
	["Wind Shrine"] = { "windshrine", "quest_windshrine" },
	["Changing Bees"] = { "quest_rj" },
}
--gives something away or uses something up, so it waits until the plan was started
const SPENDS = { "stacker", "ant", "dispenser_glue", "quest_windshrine", "windshrine" }

--fields that were blocked in a setting, so only those are opened again
const star_blocked: { [string]: { [string]: boolean? }? } = {}
const STAR_PATH = `atlas/_autopilot_star_{Services.LocalPlayer.UserId}.json`
pcall(function()
	const saved = if isfile(STAR_PATH) then Services.HttpService:JSONDecode(readfile(STAR_PATH)) else nil
	for id, fields in if type(saved) == "table" then saved else {} do
		--it was a single field until v28
		star_blocked[id] = if type(fields) == "string" then { [fields] = true } else fields
	end
end)

--hidden by the light mode, and shown again after it
local light_was_on = false

export type SettingsInput = {
	read Stage: Types.PlanStage,
	--average bee level
	read Level: number,
	read Bees: number,
	read Main: string,
	read Bosses: { [string]: boolean? },
	read Learned: { [string]: number? },
	read Color: string,
	read Speed: string,
	read Dry: boolean,
	read WantsMoonCharms: boolean,
	--a guiding star alt keeps its pollen low in these
	read StarFields: { [string]: boolean? }?,
}

--- Every setting autopilot controls right now
return function(input: SettingsInput): { [string]: Types.ConfigValue }
	const stage, level, bees = input.Stage, input.Level, input.Bees
	const main, bosses, learned = input.Main, input.Bosses, input.Learned
	const settings: { [string]: Types.ConfigValue } = {}

	for _, id in always_on do
		settings[id] = true
	end
	for _, id in beesmas do
		settings[id] = IsBeesmas
	end
	for _, id in always_off do
		settings[id] = false
	end

	settings.quest_claim = table.clone(ALL_NPCS)
	settings.quest_allowed_planters = set_of(QuestPlanters)
	settings.quest_goo_method = "Passive"

	settings.planters_method = "Nectar"
	settings.planters_nectar_preset = input.Color
	settings.planters_nectar_harvest_at = 100
	settings.planters_nectar_allowed_planters = set_of(PlanterNames)

	settings.boosters_allowed = { [BOOSTERS[input.Color] or "Blue Field Booster"] = true }
	settings.convert_balloon_at = 45
	settings.sprouts_plant = false

	for _, id in MOBS do
		settings[id] = Plan.CanFight(id, level, bees, learned)
	end
	for _, id in BOSSES do
		settings[id] = Plan.CanFight(id, level, bees, learned)
	end

	--passes are checked before every challenge
	settings.ant = stage ~= "Early"
	settings.vicious_max = math.clamp(math.floor(level), 1, 12)
	settings.mondo_loot = stage ~= "Early"
	settings.snowbear = settings.snowbear and IsBeesmas

	for name, id in BOSSES do
		if not bosses[name] then
			settings[id] = false
		end
	end

	settings.follow = "None"

	--empty for every other target, otherwise the fields would stay blocked after a change
	const star_fields = input.StarFields
	for _, id in { "follow_fields_bl", "sprouts_fields_bl", "puffs_fields_bl", "guidingfieldsbl" } do
		const blocked: { [string]: boolean? } = table.clone((StateConfig[id] :: any) or {})
		const own: { [string]: boolean? } = star_blocked[id] or {}
		for field in table.clone(own) do
			if not (star_fields and star_fields[field]) then
				blocked[field] = nil
				own[field] = nil
			end
		end
		for field in star_fields or {} do
			if not blocked[field] then
				blocked[field] = true
				own[field] = true
			end
		end
		star_blocked[id] = if next(own) ~= nil then own else nil
		settings[id] = blocked
	end
	if star_fields or isfile(STAR_PATH) then
		pcall(writefile, STAR_PATH, Services.HttpService:JSONEncode(star_blocked))
	end

	if stage == "Support" then
		--stay with the main, quests and trips would leave it without frogs
		settings.follow = main
		for _, id in
			{
				"quest_enabled",
				"ladybug",
				"beetle",
				"spider",
				"mantis",
				"scorpion",
				"werewolf",
				"king_beetle",
				"tunnel_bear",
				"ant",
				"vicious",
				"mondo",
				"crab",
				"windy",
				"snowbear",
				"sprouts_enabled",
				"puffs_enabled",
				"boosters_enabled",
				"windshrine",
				"honeystorm",
				"sprout_summoner",
				"meteor",
				"memorymatch_basic",
				"memorymatch_mega",
				"memorymatch_night",
				"memorymatch_extreme",
				"memorymatch_winter",
			}
		do
			settings[id] = false
		end
	end

	if input.Speed ~= "Fast" then
		settings.hidden_stickers = false
		settings.fireflies = input.WantsMoonCharms
	end

	if input.Speed == "Light" then
		for _, id in LIGHT_OFF do
			settings[id] = false
		end
		settings.fireflies = false
	end
	if input.Speed == "Light" or light_was_on then
		for _, id in LIGHT_HIDDEN do
			settings[id] = input.Speed == "Light"
		end
		light_was_on = input.Speed == "Light"
	end

	if input.Dry then
		for _, id in SPENDS do
			settings[id] = false
		end
	end
	if input.Dry or Limits.IsPartOff("Quests") then
		--handing one in can also give a sticker away
		settings.quest_claim = {}
	end
	for part, ids in PART_SETTINGS do
		if Limits.IsPartOff(part) then
			for _, id in ids do
				settings[id] = false
			end
		end
	end

	return settings
end
