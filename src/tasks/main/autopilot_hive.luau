const Types = require("@s/types")
const Manager = require("@s/core/manager")
const Config = require("@s/core/config").State

const State = require("@s/state")
const Context = State.Context

const Remotes = require("@s/remotes")
const Autopilot = require("@s/features/autopilot")
const Bees = require("@s/features/autopilot/bees")
const Plan = require("@s/features/autopilot/plan")
const Shop = require("@s/features/autopilot/shop")

const CHECK_INTERVAL = 60
const FAIL_COOLDOWN = 600
const ROLL_COOLDOWN = 1800
const SWAP_COOLDOWN = 300

--for empty slots, diamond eggs are needed for the mask and star eggs are better on a full hive
const EMPTY_SLOT_EGGS = { "Mythic", "Gold", "Silver", "Basic" }
--always a mythic bee, so worth replacing a spare bee for
const MYTHIC_ITEMS = { "Mythic", "MythicJelly" }

local next_check = 0

const function get_amount(data: Types.ClientStatCache, item: string): number
	return data.Eggs[item :: Types.EggTypeName] or 0
end

const function use(x: number, y: number, item: string): boolean
	const console = assert(State.Console)
	console.Status(nil, "Hatching", item)

	const bee = Bees.Use(x, y, item)
	if bee then
		console.Log("Got a", `{if bee.Gifted then "gifted " else ""}{bee.Type} Bee`, `({bee.Rarity})`, "from", item)
	elseif not Context.Cancelled then
		console.Error("Couldn't use", item, "on slot", `{x},{y}`)
		Autopilot.Skip("hatch", FAIL_COOLDOWN)
	end

	Remotes.RefreshCache()
	return true
end

const function fill_slot(bees: { Plan.PlanBee }, data: Types.ClientStatCache): boolean
	const x, y = Plan.GetEmptySlot(bees, data.UnlockedCells or 25)
	if not x or not y then
		return false
	end

	for _, egg in EMPTY_SLOT_EGGS do
		if get_amount(data, egg) > 0 then
			return use(x, y, egg)
		end
	end

	const item = if Autopilot.IsSkipped("Basic") then nil else Shop.Find("Basic")
	const price = if item then Shop.GetCost(item, data, 1) else nil
	if not item or not price or price > Shop.GetHoney() then
		return false
	end

	if not Shop.Buy(item, 1) and not Context.Cancelled then
		Autopilot.Skip("Basic", FAIL_COOLDOWN)
	end
	return true
end

const function hatch_mythics(spare: { Plan.PlanBee }, data: Types.ClientStatCache): boolean
	const target = spare[1]
	if not target then
		return false
	end

	for _, item in MYTHIC_ITEMS do
		if get_amount(data, item) > 0 then
			return use(target.X, target.Y, item)
		end
	end

	--the mask needs five of them
	const mask = Shop.Find("Diamond Mask")
	const has_mask = mask ~= nil and Shop.Owns(mask, data)
	if has_mask and get_amount(data, "Diamond") > 0 then
		return use(target.X, target.Y, "Diamond")
	elseif not has_mask and get_amount(data, "Diamond") < 5 then
		return false
	end

	const egg = if Autopilot.IsSkipped("Mythic") then nil else Shop.Find("Mythic")
	const tickets = if egg then Shop.GetTicketPrice(egg, data) else nil
	if not egg or not tickets or get_amount(data, "Ticket") < tickets then
		return false
	end

	if not Shop.Buy(egg, 1) and not Context.Cancelled then
		Autopilot.Skip("Mythic", FAIL_COOLDOWN)
	end
	return true
end

const function roll_helpers(bees: { Plan.PlanBee }, spare: { Plan.PlanBee }, data: Types.ClientStatCache): boolean
	const target = spare[1]
	if not target or not Config.autopilot_jelly or Autopilot.IsSkipped("roll") then
		return false
	end

	const targets, budget = Plan.GetJellyTargets(bees, Bees.GetPlannedRarities())
	if not next(targets) or get_amount(data, "RoyalJelly") < budget then
		return false
	end

	const console = assert(State.Console)
	console.Status(nil, "Rolling a spare", target.Type, "Bee into a helper")

	const result, used = Bees.Roll(target, targets, budget)
	if result then
		console.Log(target.Type, "Bee became", result.Type, "Bee after", used, "royal jelly")
	end

	if not result or not targets[result.Type] then
		Autopilot.Skip("roll", ROLL_COOLDOWN)
	end

	Remotes.RefreshCache()
	return true
end

const function is_cheap(item: Shop.ShopItem, data: Types.ClientStatCache): boolean
	const honey, items = Shop.GetCost(item, data, 1)
	if not honey or honey > Shop.GetHoney() * 0.05 then
		return false
	end

	for _, part in items do
		if part.Amount > get_amount(data, part.Type) * 0.1 then
			return false
		end
	end
	return true
end

const function build_combo(bees: { Plan.PlanBee }, data: Types.ClientStatCache): boolean
	const swap = if Autopilot.IsSkipped("swap") then nil else Plan.GetComboSwap(bees)
	if not swap then
		return false
	end

	if get_amount(data, Bees.SWAPPER) <= 0 then
		const item = Shop.Find(Bees.SWAPPER)

		--never delays the plan for a combo
		const affordable = if item then is_cheap(item, data) else false
		if not item or not affordable or not Shop.Buy(item, 1) then
			if not Context.Cancelled then
				Autopilot.Skip("swap", FAIL_COOLDOWN)
			end
			return false
		end
		return true
	end

	const console = assert(State.Console)
	console.Status(nil, "Moving a bee for the", swap.Combo, "combo")

	if not Bees.Swap(swap) then
		if not Context.Cancelled then
			console.Error("Couldn't swap bees for", swap.Combo)
			Autopilot.Skip("swap", SWAP_COOLDOWN)
		end
	elseif not Plan.GetComboSwap(Bees.Get(Remotes.Cache())) then
		console.Log("Finished the", swap.Combo, "combo")
	end

	return true
end

Manager.Add("autopilot_hive", function(): boolean
	if os.clock() < next_check or Autopilot.IsSkipped("hatch") then
		return true
	end

	next_check = os.clock() + CHECK_INTERVAL
	const data = Remotes.Cache()
	const bees = Bees.Get(data)
	if #bees == 0 then
		--stats haven't loaded, or it's a new account that still has to hatch its first egg
		if get_amount(data, "Basic") == 0 then
			return true
		end
	end

	const spare = Plan.GetSpareBees(bees)
	if
		fill_slot(bees, data)
		or hatch_mythics(spare, data)
		or roll_helpers(bees, spare, data)
		or build_combo(bees, data)
	then
		next_check = 0
		Autopilot.Refresh(true)
		return false
	end

	return true
end, { "Passive" })

return nil
