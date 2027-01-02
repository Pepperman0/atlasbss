const Types = require("@s/types")
const State = require("@s/state")
const Context = State.Context

const Remotes = require("@s/remotes")
const Move = require("@s/movement").Move
const Plan = require("@s/features/autopilot/plan")
const Report = require("@s/features/autopilot/report")
const Stats = require("@s/features/autopilot/stats")
const Limits = require("@s/features/autopilot/limits")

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
const BEE_TYPE_SETTING = "RollToBeeType"
--feeding or rolling thousands at once takes the server a while
const LONG_USE_TIMEOUT = 900
const CANCEL_TIMEOUT = 15

const REPLACING_EGGS: { [string]: boolean? } =
	{ Basic = true, Silver = true, Gold = true, Diamond = true, Mythic = true, Star = true, ["Choose-A-Mythic"] = true }

--the character stands still while the server feeds or rolls
const Busy = { Active = false }

--type of the bee that a roll without luck left in a slot
const leftovers: { [string]: string? } = {}

const rarities: { [string]: string? } = {}
--empty for bees without one
const favorites: { [string]: string? } = {}

const function GetRarity(name: string): string
	local rarity = rarities[name]
	if not rarity then
		rarity = Remotes.GetBeeRarity(name) or "Event"
		rarities[name] = rarity
	end
	return rarity :: string
end

const function GetFavorite(name: string): string?
	local favorite = favorites[name]
	if not favorite then
		favorite = Remotes.GetFavoriteTreat(name) or ""
		favorites[name] = favorite
	end
	return if favorite ~= "" then favorite else nil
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
	Limits.UpdateOwnSlots(data.Honeycomb, function(bee)
		return bee.Traits ~= nil and table.find(bee.Traits, "Gifted") ~= nil
			or next(bee.Mutas or {}) ~= nil
			or GetRarity(bee.Type or "") == "Event"
	end)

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

			const rarity = GetRarity(bee_type)
			const gifted = bee.Traits ~= nil and table.find(bee.Traits, "Gifted") ~= nil
			const leftover = leftovers[`{x},{y}`] == bee_type
			--a bee that only came out of a roll without luck was never the player's
			const special = not leftover and (gifted or rarity == "Event" or next(mutations) ~= nil)

			table.insert(bees, {
				X = x,
				Y = y,
				Type = bee_type,
				Level = bee.Lvl or 1,
				Rarity = rarity,
				Gifted = gifted,
				Locked = Limits.IsLocked(x, y, bee_type, special),
				Mutations = mutations,
				Beequip = bee.Equips ~= nil and next(bee.Equips) ~= nil,
				Favorite = GetFavorite(bee_type),
				Leftover = leftover,
			})
		end
	end

	return bees
end

--- Everything that changes the hive goes through here, so nothing can slip through in a dry run
const function GoToHive(): boolean
	if Report.IsDry() then
		return false
	end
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

const function apply(item: string, left: number?, honeycomb: Types.Honeycomb?)
	const data = Remotes.Cache()
	if left then
		data.Eggs[item :: Types.EggTypeName] = left
	end
	if honeycomb then
		data.Honeycomb = honeycomb
	end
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

--- The last check before something is used on a slot. Treats never replace a bee, everything else does.
const function is_allowed(x: number, y: number, item: string): boolean
	if not Limits.CanUse(item) then
		return false
	end

	const replaces = string.find(item, "Jelly", 1, true) ~= nil
		or string.find(item, "Bee$") ~= nil
		or REPLACING_EGGS[string.gsub(item, "^Gifted", "")] == true
	const bee = if replaces then get_bee(Remotes.Cache(), x, y) else nil
	if bee and (bee.Locked or bee.Rarity == "Mythic" and not Plan.CanReplaceMythics()) then
		Report.Write("WARN", `Left the {bee.Type} Bee on {x},{y} alone, it's protected`)
		return false
	end
	return true
end

--- Uses one egg or jelly on a slot and returns the bee that came out
const function Use(x: number, y: number, item: string): Plan.PlanBee?
	if not is_allowed(x, y, item) or not GoToHive() then
		return nil
	end

	if item == "RoyalJelly" or item == "StarJelly" then
		disable_auto_jelly(Remotes.Cache())
	else
		leftovers[`{x},{y}`] = nil
	end

	const left, ok, honeycomb = Remotes.Event.ConstructHiveCellFromEgg(x, y, item, 1, false)
	if not ok then
		return nil
	end

	apply(item, left, honeycomb)
	wait()
	return get_bee(Remotes.Cache(), x, y)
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

	apply(item, left, honeycomb)
	wait()
	return true
end

--- Lets the server use up to `amount` until it finds something. Stops it when the task gets cancelled.
--- Returns the bee afterwards, or nil when nothing was used.
const function UseUntil(
	x: number,
	y: number,
	item: string,
	amount: number,
	until_found: boolean | "Mutation"
): Plan.PlanBee?
	if not is_allowed(x, y, item) or not GoToHive() then
		return nil
	end

	Busy.Active = true
	local finished, success = false, false
	task.spawn(function()
		--a failed call shouldn't leave the loop below waiting
		const called, left, ok, honeycomb =
			pcall(Remotes.Event.ConstructHiveCellFromEgg, x, y, item, amount, until_found)
		if called and ok then
			success = true
			apply(item, left, honeycomb)
		end
		finished = true
	end)

	WaitWhile(function()
		return not finished and not Context.Cancelled
	end, LONG_USE_TIMEOUT)

	if not finished then
		Remotes.Event.AutoJellyCancel()
		WaitWhile(function()
			return not finished
		end, CANCEL_TIMEOUT)
	end

	Busy.Active = false
	Remotes.RefreshCache()
	return if success then get_bee(Remotes.Cache(), x, y) else nil
end

--- Turns on radioactivity when it's missing. Returns false when the bee can't be mutated right now.
const function MakeRadioactive(bee: Plan.PlanBee): boolean
	if not GoToHive() then
		return false
	end

	const _, _, info = Remotes.Event.GetBondToLevel(bee.X, bee.Y, "Bitterberry")
	if type(info) == "table" and info.Radioactive then
		return true
	end
	return Feed(bee, "Neonberry", 1)
end

--- Rolls one bee with at most `budget` royal jelly until it becomes one of `targets`.
--- Mythic bees and gifted ones that fit the plan are kept as well.
const function Roll(bee: Plan.PlanBee, targets: { [string]: boolean? }, budget: number): (Plan.PlanBee?, number)
	local current: Plan.PlanBee? = nil
	local used = 0

	while used < budget and not Context.Cancelled do
		const result = Use(bee.X, bee.Y, "RoyalJelly")
		if not result then
			break
		end

		used += 1
		current = result
		if targets[result.Type] or result.Gifted and Plan.IsPlanned(result.Type) or result.Rarity == "Mythic" then
			break
		end
	end

	if current then
		const missed = not targets[current.Type] and current.Rarity ~= "Mythic" and not Plan.IsPlanned(current.Type)
		leftovers[`{bee.X},{bee.Y}`] = if missed then current.Type else nil
	end

	return current, used
end

--- Rolls one bee with all royal jelly until it becomes one of `targets`, any mythic stops it too
--- `throwaway` means that only finding the type matters and the slot can be used again.
--- `ignore_others` keeps rolling when a mythic shows up that the target has no use for.
const function RollToTypes(
	bee: Plan.PlanBee,
	targets: { string },
	amount: number,
	gifted: boolean,
	throwaway: boolean?,
	ignore_others: boolean?,
	purpose: string?
): Plan.PlanBee?
	if Report.IsDry() then
		return nil
	end

	disable_auto_jelly(Remotes.Cache())

	const wanted: { [string]: boolean | string } = {
		[BEE_TYPE_SETTING] = table.concat(targets, ","),
		RollToGifted = gifted,
		--a rarer bee would stop the roll otherwise
		RollToBeeTypeStopRarity = "Mythic",
		RollToBeeTypeIgnoreHigher = ignore_others == true,
	}
	for name, value in wanted do
		Remotes.Event.PlayerSettingsEvent(name, value)
	end

	--the jelly would be gone after one roll, or stop at the wrong bee, without them
	const settings = Remotes.RefreshCache().Settings :: { [string]: unknown }
	const applied = settings[BEE_TYPE_SETTING] == wanted[BEE_TYPE_SETTING]
		and (settings.RollToGifted == true) == gifted
		and (not gifted or settings.RollToBeeTypeStopRarity == "Mythic")

	local result: Plan.PlanBee? = nil
	if applied then
		const jelly = Remotes.Cache().Eggs.RoyalJelly or 0
		result = UseUntil(bee.X, bee.Y, "RoyalJelly", amount, false)
		const kind = if purpose then purpose elseif throwaway then "new types" elseif gifted then "gifted" else "mythic"
		Stats.Count("Jelly", kind, math.max(0, jelly - (Remotes.Cache().Eggs.RoyalJelly or 0)))
		if result then
			const hit = table.find(targets, result.Type) ~= nil and (result.Gifted or not gifted)
			const found = if result.Gifted then `gifted {result.Type}` else result.Type
			Stats.Count("Rolls", if hit then found else `{kind} miss`)
			const keep = hit and not (throwaway and not Plan.IsPlanned(result.Type))
			leftovers[`{bee.X},{bee.Y}`] = if keep or result.Rarity == "Mythic" then nil else result.Type
		end
	end

	--always sent, the cache might not know that they were turned on
	const current = Remotes.Cache().Settings :: { [string]: unknown }
	current[BEE_TYPE_SETTING] = true
	current.RollToGifted = true
	disable_auto_jelly(Remotes.Cache())
	Remotes.RefreshCache()
	return result
end

--- Beequips in the case that nobody wears
const function GetBeequips(data: Types.ClientStatCache): ({ Plan.PlanBeequip }, { [string]: number? })
	const case: { Plan.PlanBeequip } = {}
	const equipped: { [string]: number? } = {}

	for i, entry in if data.Beequips then data.Beequips.Case else {} do
		const file = entry.File
		if file then
			table.insert(case, { Name = file.T, Quality = file.Q or 0, Index = i })
		end
	end

	for _, slots in data.Honeycomb do
		for _, bee in slots do
			for _, file in (bee.Equips or {}) :: { Types.BeequipFile } do
				equipped[file.T] = (equipped[file.T] or 0) + 1
			end
		end
	end

	return case, equipped
end

const function CanEquip(data: Types.ClientStatCache, beequip: Plan.PlanBeequip, bee: Plan.PlanBee): boolean
	const entry = data.Beequips.Case[beequip.Index]
	const column = data.Honeycomb[`x{bee.X}`]
	const file = if column then column[`y{bee.Y}`] else nil
	return entry ~= nil and entry.File ~= nil and file ~= nil and Remotes.CanEquipBeequip(entry.File, file)
end

const function Equip(data: Types.ClientStatCache, beequip: Plan.PlanBeequip, bee: Plan.PlanBee): boolean
	const entry = data.Beequips.Case[beequip.Index]
	if not entry or not entry.IDs or not GoToHive() then
		return false
	end

	const ok = Remotes.Event.BeequipEvent("Equip", { BeequipIDs = entry.IDs, X = bee.X, Y = bee.Y })
	Remotes.RefreshCache()
	return ok == true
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

	Limits.OnSwap(swap.FromX, swap.FromY, swap.ToX, swap.ToY)

	--the bees in both slots are different now
	leftovers[`{swap.FromX},{swap.FromY}`] = nil
	leftovers[`{swap.ToX},{swap.ToY}`] = nil

	Remotes.RefreshCache()
	wait()
	return true
end

return {
	SWAPPER = SWAPPER,
	Busy = Busy,

	Get = Get,
	GetRarity = GetRarity,
	GetPlannedRarities = GetPlannedRarities,
	GoToHive = GoToHive,
	Use = Use,
	Feed = Feed,
	UseUntil = UseUntil,
	MakeRadioactive = MakeRadioactive,
	RollToTypes = RollToTypes,
	GetBeequips = GetBeequips,
	CanEquip = CanEquip,
	Equip = Equip,
	Roll = Roll,
	Swap = Swap,
}
