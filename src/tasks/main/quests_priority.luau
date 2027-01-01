const Types = require("@s/types")
const Manager = require("@s/core/manager")
const Config = require("@s/core/config")
const StateConfig = Config.State

const State = require("@s/state")
const Context = State.Context

const Quests = require("@s/features/quests")
const Remotes = require("@s/remotes")
const Toys = require("@s/features/toys")
const Bees = require("@s/features/autopilot/bees")
const Blender = require("@s/features/autopilot/blender")
const Plan = require("@s/features/autopilot/plan")

const CHECK_INTERVAL = 10
const RETRY_COOLDOWN = 300

local next_check = 0
const retry_at: { [string]: number? } = {}

const function get_remaining(quest: Types.QuestData): number
	const amount, progress = quest.Amount, quest.Progress
	if not amount or not progress then
		return 0
	end
	return math.max(0, math.ceil(amount * (1 - math.clamp(progress[1] or 0, 0, 1))))
end

const function get_owned(item: string): number
	return Remotes.Cache().Eggs[item :: Types.EggTypeName] or 0
end

--- Lowest level bee, treats help it the most
const function get_hungry_bee(): Plan.PlanBee?
	local best: Plan.PlanBee?
	for _, bee in Bees.Get(Remotes.Cache()) do
		if not best or bee.Level < best.Level then
			best = bee
		end
	end
	return best
end

const function feed(quest: Types.QuestData): boolean
	const item = quest.Item
	const amount = get_remaining(quest)
	const bee = get_hungry_bee()

	if not item or amount <= 0 or not bee or get_owned(item) < amount then
		return false
	end

	assert(State.Console).Status(nil, "Feeding", amount, item, `({quest.Title})`)
	return Bees.Feed(bee, item, amount)
end

const function use_jelly(quest: Types.QuestData): boolean
	const amount = get_remaining(quest)
	const spare = Plan.GetSpareBees(Bees.Get(Remotes.Cache()))[1]

	if amount <= 0 or not spare or get_owned("RoyalJelly") < amount then
		return false
	end

	assert(State.Console).Status(nil, "Using", amount, "royal jelly", `({quest.Title})`)
	local bee: Plan.PlanBee? = spare

	for _ = 1, amount do
		--never rolls over something worth keeping
		if not bee or Context.Cancelled or bee.Gifted or bee.Rarity == "Mythic" then
			break
		end
		bee = Bees.Use(bee.X, bee.Y, "RoyalJelly")
	end

	return bee ~= nil
end

const function use_toy(quest: Types.QuestData): boolean
	const name = quest.Toy
	const toy = if name then workspace.Toys:FindFirstChild(name) else nil
	const platform = if toy then toy:FindFirstChild("Platform") else nil

	if
		not name
		or not toy
		or not platform
		or not platform:IsA("BasePart")
		or Toys.GetCooldown(name, toy, Remotes.Cache()) > 0
	then
		return false
	end

	return Toys.DoToy(name, { Instance = toy, Position = platform.Position })
end

const function craft(quest: Types.QuestData): boolean
	--anything counts and these are the cheapest
	Blender.Request("Gumdrops", get_remaining(quest))
	return Blender.GetTimeLeft() == nil and not Blender.Run({}, 0)
end

const handlers: { [string]: ((Types.QuestData) -> boolean)? } = {
	Feed = feed,
	RJ = use_jelly,
	Toy = use_toy,
	Craft = craft,
}

Manager.Add("quests_priority", function(): boolean
	if os.clock() < next_check then
		return true
	end

	next_check = os.clock() + CHECK_INTERVAL
	Quests.Refresh()

	for _, quest in table.clone(Quests.State.Priority) do
		const handler = handlers[quest.Type]
		const key = `{quest.Title}_{quest.Description}`

		if not handler or os.clock() < (retry_at[key] or 0) then
			continue
		end

		const done = handler(quest)
		if Context.Cancelled then
			return false
		end

		retry_at[key] = os.clock() + (if done then CHECK_INTERVAL else RETRY_COOLDOWN)
		if done then
			Remotes.RefreshCache()
			Quests.Reset()
			return false
		end
	end

	return true
end, { "Passive" })

const function refresh()
	next_check = 0
	table.clear(retry_at)
	Manager.Cancel("quests_priority", StateConfig.quest_enabled, State.Task1, "Cancelled", true)
end

refresh()
for _, id in { "quest_craft", "quest_items", "quest_toys", "quest_rj" } do
	Config.OnChange(id, refresh)
end
--quest_enabled already has an action in the quests task
Config.Subscribe("quest_enabled", refresh)

return nil
