const Types = require("@s/types")
const Manager = require("@s/core/manager")
const Config = require("@s/core/config")
const StateConfig = Config.State

const State = require("@s/state")
const Context = State.Context

const Quests = require("@s/features/quests")
const Remotes = require("@s/remotes")
const Toys = require("@s/features/toys")
const Move = require("@s/movement").Move
const Field = require("@s/movement/field")
const FieldAvailable = require("@s/features/field_available")

const Services = require("@s/services")
const Player = Services.LocalPlayer
const Players = Services.Players
const WaitWhile = Services.WaitWhile

const Autopilot = require("@s/features/autopilot")
const Stickers = require("@s/features/stickers")
const Limits = require("@s/features/autopilot/limits")
const Bees = require("@s/features/autopilot/bees")
const Blender = require("@s/features/autopilot/blender")
const Plan = require("@s/features/autopilot/plan")
const Report = require("@s/features/autopilot/report")

const CHECK_INTERVAL = 10
const RETRY_COOLDOWN = 300

const BEANS_COOLDOWN = 31
const BEANS_WAIT = 25
const MAX_FAILED_SHARES = 3

local next_check = 0
local failed_shares = 0
const retry_at: { [string]: number? } = {}

const function get_remaining(quest: Types.QuestData): number
	const amount, progress = quest.Amount, quest.Progress
	if not amount or not progress then
		return 0
	end
	--the progress is a fraction, rounding errors shouldn't add one more
	return math.max(0, math.ceil(amount * (1 - math.clamp(progress[1] or 0, 0, 1)) - 1e-6))
end

const function get_shared(): number
	return Remotes.Cache().Totals.SharedJellyBeans or 0
end

const function get_owned(item: string): number
	const data = Remotes.Cache()
	return (if StateConfig.autopilot then Limits.GetEggs(data) else data.Eggs :: any)[item] or 0
end

--- Treats can gift a planned bee that likes them, otherwise they help the lowest level bee the most
const function get_hungry_bee(item: string): Plan.PlanBee?
	const bees = Bees.Get(Remotes.Cache())
	for _, bee in Plan.GetGiftOrder(bees) do
		if bee.Favorite == item then
			return bee
		end
	end

	local best: Plan.PlanBee?
	for _, bee in bees do
		if not best or bee.Level < best.Level then
			best = bee
		end
	end
	return best
end

const function feed(quest: Types.QuestData): boolean
	const item = quest.Item
	const amount = get_remaining(quest)
	const bee = if item then get_hungry_bee(item) else nil

	if not item or amount <= 0 or not bee or get_owned(item) < amount then
		return false
	end

	assert(State.Console).Status(nil, "Feeding", amount, item, `({quest.Title})`)
	return Bees.Feed(bee, item, amount)
end

--- The bee that was rolled last as long as it's still a spare one, so that only one slot changes
const function get_spare_bee(last: Plan.PlanBee?): Plan.PlanBee?
	const spare = Plan.GetSpareBees(Bees.Get(Remotes.Cache()))
	for _, bee in if last then spare else {} do
		if last and bee.X == last.X and bee.Y == last.Y then
			return bee
		end
	end
	return spare[1]
end

const function use_jelly(quest: Types.QuestData): boolean
	const amount = get_remaining(quest)
	const spare = get_spare_bee(nil)

	if amount <= 0 or not spare or get_owned("RoyalJelly") < amount or not Autopilot.CanSpendJelly(amount) then
		return false
	end

	assert(State.Console).Status(nil, "Using", amount, "royal jelly", `({quest.Title})`)
	local bee: Plan.PlanBee? = spare

	for _ = 1, amount do
		--never rolls over something worth keeping
		const target = if bee then get_spare_bee(bee) else nil
		if not target or Context.Cancelled or target.Gifted or target.Rarity == "Mythic" then
			break
		end
		bee = Bees.Use(target.X, target.Y, "RoyalJelly")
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
	--autopilot goes to the blender by itself, and knows which ingredients the next gear needs
	return not StateConfig.autopilot and Blender.GetTimeLeft() == nil and not Blender.Run({}, 0)
end

--- Players to share jelly beans with, the main first
const function find_player(): (Player?, string?)
	local found: Player?
	local found_field: string?

	for _, player in Players:GetPlayers() do
		const character = if player ~= Player then player.Character else nil
		const root = if character then character:FindFirstChild("HumanoidRootPart") else nil
		const field = if root and root:IsA("BasePart") then Field.Find(root.Position) else nil

		if field and FieldAvailable(field) then
			if player.Name == StateConfig.autopilot_main then
				return player, field
			elseif not found then
				found, found_field = player, field
			end
		end
	end

	return found, found_field
end

--- Only beans picked up by someone else count, so they're used next to a player who is farming
const function share_beans(quest: Types.QuestData): boolean
	if get_remaining(quest) <= 0 or get_owned("JellyBeans") <= 0 then
		return false
	end

	const last = Remotes.Cache().PlayerActiveTimes["Jelly Beans"]
	if last and workspace:GetServerTimeNow() - last < BEANS_COOLDOWN then
		return false
	end

	const player, field = find_player()
	const character = if player then player.Character else nil
	const target = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not player or not field or not target or not target:IsA("BasePart") then
		return false
	end

	const console = assert(State.Console)
	console.Status(nil, "Sharing jelly beans with", player.Name, "in", field)

	if not Move(target.Position, field) then
		return false
	end

	const before = get_shared()
	Remotes.Event.PlayerActivesCommand({ Name = "Jelly Beans" })

	--standing still leaves the beans to the other player
	WaitWhile(function()
		return not Context.Cancelled
	end, BEANS_WAIT)

	Remotes.RefreshCache()
	if get_shared() > before then
		failed_shares = 0
	else
		failed_shares += 1
	end

	--nobody is picking them up
	if failed_shares >= MAX_FAILED_SHARES then
		failed_shares = 0
		return false
	end
	return true
end

--- Some quests want a sticker on the hive, any of them will do and it can be taken off again
const function place_sticker(quest: Types.QuestData): boolean
	assert(State.Console).Status(nil, "Putting a sticker on the hive", `({quest.Title})`)
	if not Bees.GoToHive() or not Stickers.Place(Remotes.Cache()) then
		return false
	end

	WaitWhile(function()
		return not Context.Cancelled
	end, 3)
	return true
end

const function get_sticker_quests(): { Types.QuestData }
	const list: { Types.QuestData } = {}
	for _, quest in Quests.State.Extras do
		if quest.Extra and quest.Extra.Kind == "Sticker" then
			const placing = table.clone(quest)
			placing.Type = "Sticker"
			table.insert(list, placing)
		end
	end
	return list
end

const handlers: { [string]: ((Types.QuestData) -> boolean)? } = {
	Feed = feed,
	RJ = use_jelly,
	Toy = use_toy,
	Craft = craft,
	Share = share_beans,
	Sticker = place_sticker,
}

Manager.Add("quests_priority", function(): boolean
	if os.clock() < next_check then
		return true
	end

	next_check = os.clock() + CHECK_INTERVAL
	Quests.Refresh()

	const quests = get_sticker_quests()
	for _, quest in Quests.State.Priority do
		table.insert(quests, quest)
	end

	for _, quest in quests do
		const handler = handlers[quest.Type]
		const key = `{quest.Title}_{quest.Description}`

		if not handler or os.clock() < (retry_at[key] or 0) then
			continue
		end

		--toys don't cost anything
		if quest.Type ~= "Toy" and Report.Dry(`quest {key}`, "do the quest", quest.Title, `({quest.Description})`) then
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
for _, id in { "quest_craft", "quest_items", "quest_toys", "quest_rj", "quest_share_beans" } do
	Config.OnChange(id, refresh)
end
--quest_enabled already has an action in the quests task
Config.Subscribe("quest_enabled", refresh)

return nil
