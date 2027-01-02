const Types = require("@s/types")
const Plan = require("@s/features/autopilot/plan")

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

const MOBS = { "ladybug", "beetle", "spider", "mantis", "scorpion", "werewolf" }

--- Every setting autopilot controls in a stage, `level` is the average bee level
return function(
	stage: Plan.PlanStage,
	level: number,
	bees: number,
	main: string,
	bosses: { [string]: boolean? },
	learned: { [string]: number? }
): { [string]: Types.ConfigValue }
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
	settings.planters_nectar_preset = "Blue"
	settings.planters_nectar_harvest_at = 100
	settings.planters_nectar_allowed_planters = set_of(PlanterNames)

	settings.boosters_allowed = { ["Blue Field Booster"] = true }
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

	return settings
end
