const Types = require("@s/types")
const State = require("@s/state")
const Context = State.Context

const Remotes = require("@s/remotes")
const Move = require("@s/movement").Move
const Plan = require("@s/features/autopilot/plan")

const Services = require("@s/services")
const Player = Services.LocalPlayer
const WaitWhile = Services.WaitWhile

const ACTION_DELAY = 0.4
const SWAPPER = "Slot-Swapper"

--jellies roll until they find something by themselves when one of these is on, which ignores the jelly budget
const AUTO_JELLY_SETTINGS = {
	"RollToGifted",
	"RollToLegendary",
	"RollToMythic",
	"RollToMutation",
	"RollToBeeType",
	"RollToRarity",
}

const rarities: { [string]: string? } = {}

const function GetRarity(name: string): string
	local rarity = rarities[name]
	if not rarity then
		rarity = Remotes.GetBeeRarity(name) or "Event"
		rarities[name] = rarity
	end
	return rarity :: string
end

--- Rarity of every bee in the plan
const function GetPlannedRarities(): { [string]: string? }
	for name in Plan.Quotas do
		GetRarity(name)
	end
	return rarities
end

const function Get(data: Types.ClientStatCache): { Plan.PlanBee }
	const bees: { Plan.PlanBee } = {}

	for column, slots in data.Honeycomb do
		for row, bee in slots do
			const x, y = tonumber(string.sub(column, 2)), tonumber(string.sub(row, 2))
			const bee_type = bee.Type
			if not x or not y or not bee_type or bee_type == "Empty" then
				continue
			end

			const mutations: { [string]: boolean? } = {}
			for name in bee.Mutas or {} do
				mutations[Remotes.GetMutationGroup(name) or name] = true
			end

			table.insert(bees, {
				X = x,
				Y = y,
				Type = bee_type,
				Level = bee.Lvl or 1,
				Rarity = GetRarity(bee_type),
				Gifted = bee.Traits ~= nil and table.find(bee.Traits, "Gifted") ~= nil,
				Mutations = mutations,
				Beequip = bee.Equips ~= nil and next(bee.Equips) ~= nil,
			})
		end
	end

	return bees
end

const function GoToHive(): boolean
	return Move(Player.SpawnPos.Value.Position, "Hive")
end

const function wait()
	WaitWhile(function()
		return not Context.Cancelled
	end, ACTION_DELAY)
end

const function get_bee(data: Types.ClientStatCache, x: number, y: number): Plan.PlanBee?
	for _, bee in Get(data) do
		if bee.X == x and bee.Y == y then
			return bee
		end
	end
	return nil
end

--- Uses one egg or jelly on a slot and returns the bee that came out
const function Use(x: number, y: number, item: string): Plan.PlanBee?
	if not GoToHive() then
		return nil
	end

	const left, ok, honeycomb = Remotes.Event.ConstructHiveCellFromEgg(x, y, item, 1, false)
	if not ok then
		return nil
	end

	const data = Remotes.Cache()
	if left then
		data.Eggs[item :: Types.EggTypeName] = left
	end
	if honeycomb then
		data.Honeycomb = honeycomb
	end

	wait()
	return get_bee(data, x, y)
end

--- Feeds `amount` treats of any kind to one bee
const function Feed(bee: Plan.PlanBee, item: string, amount: number): boolean
	if not GoToHive() then
		return false
	end

	const left, ok, honeycomb = Remotes.Event.ConstructHiveCellFromEgg(bee.X, bee.Y, item, amount, false)
	if not ok then
		return false
	end

	const data = Remotes.Cache()
	if left then
		data.Eggs[item :: Types.EggTypeName] = left
	end
	if honeycomb then
		data.Honeycomb = honeycomb
	end

	wait()
	return true
end

const function disable_auto_jelly(data: Types.ClientStatCache)
	const settings = data.Settings :: { [string]: unknown }
	for _, name in AUTO_JELLY_SETTINGS do
		if settings[name] then
			Remotes.Event.PlayerSettingsEvent(name, false)
			settings[name] = false
		end
	end
end

--- Rolls one bee with at most `budget` royal jelly until it becomes one of `targets`.
--- Anything gifted or mythic is kept as well.
const function Roll(bee: Plan.PlanBee, targets: { [string]: boolean? }, budget: number): (Plan.PlanBee?, number)
	disable_auto_jelly(Remotes.Cache())
	local current: Plan.PlanBee? = nil
	local used = 0

	while used < budget and not Context.Cancelled do
		const result = Use(bee.X, bee.Y, "RoyalJelly")
		if not result then
			break
		end

		used += 1
		current = result
		if targets[result.Type] or result.Gifted or result.Rarity == "Mythic" then
			break
		end
	end

	return current, used
end

const function Swap(swap: Plan.PlanSwap): boolean
	if not GoToHive() then
		return false
	end

	const ok, _, honeycomb = Remotes.Event.SwapHiveSlots(swap.FromX, swap.FromY, swap.ToX, swap.ToY)
	if ok ~= true then
		return false
	end

	if honeycomb then
		Remotes.Cache().Honeycomb = honeycomb
	end

	Remotes.RefreshCache()
	wait()
	return true
end

return {
	SWAPPER = SWAPPER,

	Get = Get,
	GetPlannedRarities = GetPlannedRarities,
	GoToHive = GoToHive,
	Use = Use,
	Feed = Feed,
	Roll = Roll,
	Swap = Swap,
}
