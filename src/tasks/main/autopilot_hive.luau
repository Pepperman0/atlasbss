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
const Health = require("@s/features/autopilot/health")
const Consent = require("@s/features/autopilot/consent")
const Limits = require("@s/features/autopilot/limits")
const Report = require("@s/features/autopilot/report")
const QuestHive = require("@s/features/autopilot/quest_hive")
const Rates = require("@s/features/autopilot/rates")

const CHECK_INTERVAL = 60
--without bees nothing else works
const NEW_ACCOUNT_INTERVAL = 5
const ROLL_COOLDOWN = 1800
const SWAP_COOLDOWN = 300

--for empty slots, diamond eggs are needed for the mask and star eggs are better on a full hive
const EMPTY_SLOT_EGGS =
	{ "Mythic", "GiftedDiamond", "GiftedGold", "GiftedSilver", "Gold", "Silver", "Basic", "BasicBee" }
--what a new account gets for its first bee. It was an egg before the game changed it to a jelly.
const FIRST_ITEMS = { "BasicBeeJelly", "BasicBee", "Basic" }
--a gifted bee is worth more than any spare one, and every new type counts for the star amulet
const GIFTED_EGGS = { "GiftedDiamond", "GiftedGold", "GiftedSilver" }
const STAR_EGG = "Star"
const STAR_JELLY = "StarJelly"
--types to collect with star jelly, the gold star amulet needs as many
const STAR_JELLY_TYPES = 20
--always a mythic bee, so worth replacing a spare bee for
const MYTHIC_ITEMS = { "GiftedMythic", "Mythic", "MythicJelly" }
const EVENT_BEES = { "Festive", "Bear", "Digital" }
const ROLL_BATCH = 1000
const DISCOVERY_BATCH = 200
--one in a hundred causes a mutation on a radioactive bee
const BITTERBERRY_BATCH = 100

--honey of this many hours is the most that bees for one quest may cost
const QUEST_HOURS = 0.5
const QUEST_BEES = "quest_bees"

local next_check = 0
local told_to_start = false

const function get_amount(data: Types.ClientStatCache, item: string): number
	return Limits.GetEggs(data)[item] or 0
end

const function use(x: number, y: number, item: string, old: Plan.PlanBee?): boolean
	const over = if old then `a level {old.Level} {old.Type} Bee on {x},{y}` else `empty slot {x},{y}`
	if Report.Dry(`hatch {item}`, "use", item, "on", over) then
		return false
	end

	const console = assert(State.Console)
	console.Status(nil, "Hatching", item)

	const bee = Bees.Use(x, y, item)
	if bee then
		Health.Succeed("hatch")
		const text = `{if bee.Gifted then "gifted " else ""}{bee.Type} Bee ({bee.Rarity})`
		if bee.Rarity == "Mythic" or bee.Gifted or bee.Rarity == "Event" then
			Report.Event("Got a", text, "from", item, "over", over)
		else
			console.Log("Got a", text, "from", item, "over", over)
		end
	elseif not Context.Cancelled then
		console.Error("Couldn't use", item, "on slot", `{x},{y}`)
		Autopilot.Fail("hatch")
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
	--basic eggs are bought by the plan, together with everything else
	return false
end

const function get_first_item(data: Types.ClientStatCache): string?
	for _, item in FIRST_ITEMS do
		if get_amount(data, item) > 0 then
			return item
		end
	end
	return nil
end

--- Buys an egg or treat that only costs tickets
const function buy_with_tickets(name: string, data: Types.ClientStatCache): boolean
	const item = if Autopilot.IsSkipped(name) then nil else Shop.Find(name)
	const price = if item then Shop.GetTicketPrice(item, data) else nil
	if not item or not price or get_amount(data, "Ticket") < price then
		return false
	end

	if Report.Dry(`buy {name}`, "buy", name, "for", price, "tickets") then
		return false
	end

	if not Shop.Buy(item, 1) and not Context.Cancelled then
		Autopilot.Fail(name)
	end
	return true
end

--- Event bees cost event items, tickets are only spent on them once the mask has its diamond eggs
const function buy_event(name: string, data: Types.ClientStatCache): boolean
	const item = if Autopilot.IsSkipped(name) then nil else Shop.Find(name)
	if not item or not Shop.CanBuy(item, data) then
		return false
	end

	const honey, items = Shop.GetCost(item, data, 1)
	if not honey or honey > Shop.GetHoney() * 0.1 then
		return false
	end

	for _, part in items do
		if part.Amount > get_amount(data, part.Type) or part.Type == "Ticket" and not Autopilot.HasMask(data) then
			return false
		end
	end

	if Report.Dry(`buy {name}`, "buy", name) then
		return false
	end

	if not Shop.Buy(item, 1) and not Context.Cancelled then
		Autopilot.Fail(name)
	end
	return true
end

--- Event bees of the plan, there can only be one of each. The first ones go into an empty slot when there is one.
const function hatch_events(bees: { Plan.PlanBee }, spare: { Plan.PlanBee }, data: Types.ClientStatCache): boolean
	const empty_x, empty_y = Plan.GetEmptySlot(bees, data.UnlockedCells or 25)
	const target = if empty_x then nil else spare[1]
	const x, y = if target then target.X else empty_x, if target then target.Y else empty_y
	if not x or not y then
		return false
	end

	const first = Autopilot.State.EventBee
	const names = table.clone(EVENT_BEES)
	--claimed with stingers
	if Plan.WantsStingerBee(bees) and get_amount(data, "ViciousBee") > 0 then
		table.insert(names, "Vicious")
	end
	if first then
		const index = table.find(names, first)
		if index then
			table.remove(names, index)
		end
		table.insert(names, 1, first)
	end

	for _, name in names do
		local owned = false
		for _, bee in bees do
			owned = owned or bee.Type == name
		end
		if owned then
			continue
		end

		for _, item in { `Gifted{name}Bee`, `{name}Bee` } do
			if get_amount(data, item) > 0 then
				return use(x, y, item, target)
			end
		end

		if name == first and buy_with_tickets(`{name}Bee`, data) or buy_event(`{name}Bee`, data) then
			return true
		end
	end
	return false
end

const function hatch_gifted(
	bees: { Plan.PlanBee },
	spare: { Plan.PlanBee },
	replaceable: { Plan.PlanBee },
	data: Types.ClientStatCache
): boolean
	const target = spare[1]
	if target then
		for _, egg in GIFTED_EGGS do
			if get_amount(data, egg) > 0 then
				return use(target.X, target.Y, egg, target)
			end
		end

		--gear and quests keep what they need, GetSpareItems leaves that out
		const types = Remotes.StatTools.GetDiscoveredGiftedTypesCount(data) or 0
		if types < STAR_JELLY_TYPES and (Autopilot.GetSpareItems()[STAR_JELLY] or 0) >= 1 then
			return use(target.X, target.Y, STAR_JELLY, target)
		end
	end

	--every star egg gives a gifted type the hive doesn't have, so they have to be mythic once the others are there
	const last = replaceable[1]
	if last and get_amount(data, STAR_EGG) > 0 and Plan.GetMissingGifted(bees, Remotes.GetBeeRarities()) == 0 then
		return use(last.X, last.Y, STAR_EGG, last)
	end
	return false
end

const function hatch_mythics(
	bees: { Plan.PlanBee },
	spare: { Plan.PlanBee },
	replaceable: { Plan.PlanBee },
	data: Types.ClientStatCache
): boolean
	const target = replaceable[1]
	if target then
		for _, item in MYTHIC_ITEMS do
			if get_amount(data, item) > 0 then
				return use(target.X, target.Y, item, target)
			end
		end
	end

	--only a better star amulet can have the passive this account is made for, so nothing else gets tickets until then
	const needs_types = Autopilot.NeedsTypes(data)
	const can_gift = Config.autopilot_gift
		and get_amount(data, "StarTreat") == 0
		and Plan.GetGiftOrder(bees)[1] ~= nil
		and Limits.CanUse("StarTreat")
	if needs_types and can_gift and Autopilot.NeedsPassive(data) then
		return buy_with_tickets("StarTreat", data)
	end

	--the mask needs five diamond eggs
	const has_mask = Autopilot.HasMask(data)
	if has_mask and spare[1] and get_amount(data, "Diamond") > 0 then
		return use(spare[1].X, spare[1].Y, "Diamond", spare[1])
	elseif not has_mask and get_amount(data, "Diamond") < 5 then
		return false
	end

	--tickets go to the event bee first
	if Autopilot.State.EventBee then
		return false
	end

	--baby love and hyper pop need one gifted tadpole, after that new mythics are worth more than gifted ones
	local tadpoles, gifted = 0, 0
	for _, bee in bees do
		if bee.Type == Plan.GetFiller() then
			tadpoles += 1
			gifted += if bee.Gifted then 1 else 0
		end
	end

	if can_gift and (tadpoles > 0 and gifted == 0 or needs_types or not target) then
		return buy_with_tickets("StarTreat", data)
	end

	return target ~= nil and buy_with_tickets("Mythic", data)
end

--- Rolls with all royal jelly at once, only when the plan has nothing better to do with it
const function roll_mythics(bees: { Plan.PlanBee }, replaceable: { Plan.PlanBee }, data: Types.ClientStatCache): boolean
	const target = replaceable[1]
	const owned = get_amount(data, "RoyalJelly")
	--the rest was bought for gear
	const jelly = owned - Autopilot.State.Jelly
	if not target or not Autopilot.State.Rolling or jelly < ROLL_BATCH or Autopilot.IsSkipped("roll_mythic") then
		return false
	end

	const targets = Plan.GetMythicTargets(bees, Bees.GetPlannedRarities())
	const names = table.concat(targets, ", ")
	if Report.Dry("roll mythic", "roll", jelly, "royal jelly over a", target.Type, "Bee for", names) then
		return false
	end

	const console = assert(State.Console)
	console.Status(nil, "Rolling", jelly, "royal jelly for", names)

	--a mythic of another type would take a slot for good, and one more slot costs more than finding the right bee
	const result = Bees.RollToTypes(target, targets, jelly, false, false, true)
	if result and table.find(targets, result.Type) then
		Health.Succeed("roll_mythic")
		Report.Event(target.Type, "Bee became a", `{if result.Gifted then "gifted " else ""}{result.Type} Bee`)
	elseif not Context.Cancelled and get_amount(Remotes.Cache(), "RoyalJelly") >= owned then
		console.Error("Auto-Jelly didn't start")
		Autopilot.Fail("roll_mythic")
	end
	return true
end

--- Rolls gifted helpers, one run goes for all of them at once
const function roll_gifted(bees: { Plan.PlanBee }, data: Types.ClientStatCache): boolean
	if not Config.autopilot_gift or not Config.autopilot_jelly or Autopilot.IsSkipped("roll_gifted") then
		return false
	end

	const targets, average = Plan.GetGiftedTargets(bees, Bees.GetPlannedRarities())
	const target = if #targets > 0 then Plan.GetGiftedSlot(bees, targets, Autopilot.GetSpareMode()) else nil
	const owned = get_amount(data, "RoyalJelly")
	--the rest was bought for gear
	const jelly = owned - Autopilot.State.Jelly
	--outside of rolling the jelly has to be spare, twice the average is enough most of the time
	const enough = if Autopilot.State.Rolling
		then jelly >= ROLL_BATCH
		else math.min(jelly, Autopilot.GetSpareItems().RoyalJelly or 0) >= average * 2
	if not target or not enough then
		return false
	end

	const names = table.concat(targets, ", ")
	if Report.Dry("roll gifted", "roll", jelly, "royal jelly over a", target.Type, "Bee for a gifted", names) then
		return false
	end

	const console = assert(State.Console)
	console.Status(nil, "Rolling", jelly, "royal jelly for a gifted", names)

	const result = Bees.RollToTypes(target, targets, jelly, true)
	if result and result.Gifted and table.find(targets, result.Type) then
		Health.Succeed("roll_gifted")
		Report.Event(target.Type, "Bee became a gifted", result.Type, "Bee")
	elseif not Context.Cancelled and get_amount(Remotes.Cache(), "RoyalJelly") >= owned then
		console.Error("Auto-Jelly didn't start")
		Autopilot.Fail("roll_gifted")
	end
	return true
end

--- Finds gifted types that were never seen before. The bee isn't worth keeping, only the type counts.
const function roll_discovery(bees: { Plan.PlanBee }, data: Types.ClientStatCache): boolean
	const targets = Autopilot.State.Discover
	const target = Plan.GetDiscoverySlot(bees)
	const owned = get_amount(data, "RoyalJelly")
	--the rest was bought for gear
	const jelly = owned - Autopilot.State.Jelly
	if
		not Autopilot.State.Discovering
		or not target
		or #targets == 0
		or jelly < DISCOVERY_BATCH
		or Autopilot.IsSkipped(Autopilot.DISCOVER)
	then
		return false
	end

	if Report.Dry("roll discovery", "roll", jelly, "royal jelly over a", target.Type, "Bee for a new gifted type") then
		return false
	end

	const console = assert(State.Console)
	console.Status(nil, "Rolling", jelly, "royal jelly for a new gifted type")

	const result = Bees.RollToTypes(target, targets, jelly, true, true)
	if result and result.Gifted and table.find(targets, result.Type) then
		Health.Succeed(Autopilot.DISCOVER)
		Report.Event("Discovered a gifted", result.Type, "Bee for the star amulet")
	elseif not Context.Cancelled and get_amount(Remotes.Cache(), "RoyalJelly") >= owned then
		console.Error("Auto-Jelly didn't start")
		Autopilot.Fail(Autopilot.DISCOVER)
	end
	return true
end

const function gift(bees: { Plan.PlanBee }): boolean
	const feed = if Config.autopilot_gift and not Autopilot.IsSkipped("gift")
		then Plan.GetGift(bees, Autopilot.GetSpareItems())
		else nil
	if not feed then
		return false
	end

	const bee, item, amount = feed.Bee, feed.Item, feed.Amount
	if Report.Dry(`gift {item}`, "feed up to", amount, item, "to gift a", bee.Type, "Bee") then
		return false
	end

	const console = assert(State.Console)
	console.Status(nil, "Feeding up to", amount, item, "to gift a", bee.Type, "Bee")

	const result = Bees.UseUntil(bee.X, bee.Y, item, amount, item ~= "StarTreat")
	if result and result.Gifted then
		Health.Succeed("gift")
		Report.Event(bee.Type, "Bee is gifted now")
	elseif not result and not Context.Cancelled then
		console.Error("Couldn't feed", item, "to", bee.Type, "Bee")
		Autopilot.Fail("gift")
	end
	return true
end

const function mutate(bees: { Plan.PlanBee }): boolean
	if not Config.autopilot_mutate or Autopilot.IsSkipped("mutate") then
		return false
	end

	const spare = Autopilot.GetSpareItems()
	const berries = spare.Bitterberry or 0
	const atomic = (spare.AtomicTreat or 0) >= 1
	if not atomic and (berries < BITTERBERRY_BATCH or (spare.Neonberry or 0) < 1) then
		return false
	end

	const bee, wanted = Plan.GetMutationTarget(bees)
	if not bee then
		return false
	end

	if Report.Dry("mutate", "mutate a", bee.Type, "Bee", if wanted then `for {wanted}` else "") then
		return false
	end

	const console = assert(State.Console)
	console.Status(nil, "Mutating a", bee.Type, "Bee", if wanted then `for {wanted}` else "")

	local result: Plan.PlanBee?
	if atomic then
		result = Bees.Use(bee.X, bee.Y, "AtomicTreat")
	elseif Bees.MakeRadioactive(bee) then
		result = Bees.UseUntil(bee.X, bee.Y, "Bitterberry", berries, "Mutation")
	end

	if result then
		Health.Succeed("mutate")
		const mutation = next(result.Mutations)
		console.Log(bee.Type, "Bee mutation:", if type(mutation) == "string" then mutation else "none yet")
	elseif not Context.Cancelled then
		console.Error("Couldn't mutate", bee.Type, "Bee")
		Autopilot.Fail("mutate")
	end
	return true
end

const function equip_beequips(bees: { Plan.PlanBee }, data: Types.ClientStatCache): boolean
	if not Config.autopilot_beequips or Autopilot.IsSkipped("beequip") then
		return false
	end

	const case, equipped = Bees.GetBeequips(data)
	if #case == 0 then
		return false
	end

	const limits: { [string]: number? } = {}
	for _, wanted in Plan.BeequipBees do
		const info = Remotes.BeequipTypes[wanted.Name :: Types.BeequipTypeName]
		limits[wanted.Name] = if info then info.EquipLimit else 0
	end

	const beequip, bee = Plan.GetBeequip(bees, case, equipped, limits, function(beequip, bee)
		return Bees.CanEquip(data, beequip, bee)
	end)
	if not beequip or not bee then
		return false
	end

	if Report.Dry(`equip {beequip.Name}`, "put", beequip.Name, "on a", bee.Type, "Bee") then
		return false
	end

	const console = assert(State.Console)
	console.Status(nil, "Putting", beequip.Name, "on a", bee.Type, "Bee")

	if Bees.Equip(data, beequip, bee) then
		console.Log("Put", beequip.Name, "on", bee.Type, "Bee")
	elseif not Context.Cancelled then
		console.Error("Couldn't equip", beequip.Name)
		Autopilot.Fail("beequip")
	end
	return true
end

--- Helpers can also replace the last bee of a type that isn't in the plan, but never a mythic or gifted one
const function get_last_resort(replaceable: { Plan.PlanBee }): Plan.PlanBee?
	const bee = replaceable[1]
	return if bee
			and bee.Rarity ~= "Mythic"
			and bee.Rarity ~= "Event"
			and not bee.Gifted
			and not bee.Beequip
			and not next(bee.Mutations)
		then bee
		else nil
end

const function roll_helpers(bees: { Plan.PlanBee }, target: Plan.PlanBee?, data: Types.ClientStatCache): boolean
	if not target or not Config.autopilot_jelly or Autopilot.IsSkipped("roll") then
		return false
	end

	const targets, budget = Plan.GetJellyTargets(bees, Bees.GetPlannedRarities())
	--jelly that was bought for gear would have to be bought again
	if not next(targets) or get_amount(data, "RoyalJelly") - Autopilot.State.Jelly < budget then
		return false
	end

	if Report.Dry("roll helper", "roll up to", budget, "royal jelly over a", target.Type, "Bee for a helper") then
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

--- Royal jelly for a bee that a quest needs, twice what it takes on average
const function get_quest_jelly(amount: number, data: Types.ClientStatCache): boolean
	const item = if Autopilot.IsSkipped("RoyalJelly") then nil else Shop.Find("RoyalJelly")
	const cost = if item then Shop.GetCost(item, data, amount) else nil
	if not item or not cost or cost > Shop.GetHoney() * 0.25 then
		return false
	end

	if not Shop.Buy(item, amount) and not Context.Cancelled then
		Autopilot.Fail("RoyalJelly")
	end
	return true
end

--- Borrows a slot for a bee a quest needs, or builds the combo it asks for
const function serve_quests(bees: { Plan.PlanBee }, data: Types.ClientStatCache): boolean
	const jelly_item = Shop.Find("RoyalJelly")
	const price = (if jelly_item then Shop.GetCost(jelly_item, data, 1) else nil) or 1e6
	const limit = if Config.autopilot_jelly and not Autopilot.IsSkipped(QUEST_BEES)
		then (Rates.GetIncome() or 0) * QUEST_HOURS / price
		else 0
	const rarities = Remotes.GetBeeRarities()

	const wanted = QuestHive.Next(bees, data, rarities, limit)
	if not wanted then
		return false
	end

	const step, name = wanted.Step, wanted.Name
	if Report.Dry(`quest bees {name}`, "change a bee for", name, `({wanted.Title})`) then
		return false
	end

	const console = assert(State.Console)
	const swap = step.Swap
	if swap then
		if get_amount(data, Bees.SWAPPER) <= 0 then
			if buy_with_tickets(Bees.SWAPPER, data) then
				return true
			end
			Autopilot.Skip(QUEST_BEES, SWAP_COOLDOWN)
			return false
		end

		console.Status(nil, "Moving a bee for", name, `({wanted.Title})`)
		if not Bees.Swap(swap) and not Context.Cancelled then
			console.Error("Couldn't swap bees for", name)
			Autopilot.Fail(QUEST_BEES)
		end
		return true
	end

	const bee, bee_type = step.Bee, step.Type
	if not bee or not bee_type then
		return false
	end

	const average = math.ceil(Plan.GetJelly(rarities[bee_type]) or 0)
	--the rest was bought for gear
	const owned = get_amount(data, "RoyalJelly")
	const jelly = owned - Autopilot.State.Jelly
	if average <= 0 then
		return false
	elseif jelly < average then
		if get_quest_jelly(average * 2 - math.max(0, jelly), data) then
			return true
		end
		Autopilot.Skip(QUEST_BEES, SWAP_COOLDOWN)
		return false
	end

	console.Status(nil, "Rolling a", bee.Type, "Bee for", name, `({wanted.Title})`)
	const result = Bees.RollToTypes(bee, { bee_type }, math.min(jelly, average * 4), false, false, false, "quests")
	if result and result.Type == bee_type then
		Health.Succeed(QUEST_BEES)
		console.Log("Got a", bee_type, "Bee for", name)
	elseif not Context.Cancelled and get_amount(Remotes.Cache(), "RoyalJelly") >= owned then
		console.Error("Auto-Jelly didn't start")
		Autopilot.Fail(QUEST_BEES)
	end
	return true
end

const function build_combo(bees: { Plan.PlanBee }, data: Types.ClientStatCache): boolean
	--a combo for a quest has to stay where it is
	const swap = if QuestHive.Active or Autopilot.IsSkipped("swap") then nil else Plan.GetComboSwap(bees)
	if
		not swap
		or Report.Dry(`swap {swap.Combo}`, "buy a Slot-Swapper if needed and move a bee for the", swap.Combo, "combo")
	then
		return false
	end

	if get_amount(data, Bees.SWAPPER) <= 0 then
		const item = if Autopilot.IsSkipped(Bees.SWAPPER) then nil else Shop.Find(Bees.SWAPPER)

		--never delays the plan for a combo
		const affordable = if item then is_cheap(item, data) else false
		if not item or not affordable or not Shop.Buy(item, 1) then
			if not Context.Cancelled then
				--nothing went wrong, one is just too expensive right now
				Autopilot.Skip("swap", SWAP_COOLDOWN)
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
		Report.Event("Finished the", swap.Combo, "combo")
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
		const item = get_first_item(data)
		if not item then
			--it can come in any moment
			next_check = os.clock() + NEW_ACCOUNT_INTERVAL
			return true
		end

		const notify = State.Notify
		if notify and not told_to_start and not Consent.IsStarted() then
			told_to_start = true
			notify(
				"Autopilot",
				"This account has no bees yet. Press Start in Autopilot > Setup and it gets your first bee, or do it yourself.",
				{ Type = "warning", Persistent = true }
			)
		end

		if use(1, 1, item) then
			next_check = 0
			Autopilot.Refresh(true)
			return false
		end
		next_check = os.clock() + NEW_ACCOUNT_INTERVAL
		return true
	end

	Plan.SetPhase(bees)
	--keeps bees of open quests out of the spare ones below
	const spare = Plan.GetSpareBees(bees)
	const replaceable = Plan.GetSpareBees(bees, Autopilot.GetSpareMode())
	if
		fill_slot(bees, data)
		or hatch_events(bees, replaceable, data)
		or hatch_gifted(bees, spare, replaceable, data)
		or hatch_mythics(bees, spare, replaceable, data)
		or serve_quests(bees, data)
		or roll_helpers(bees, spare[1] or get_last_resort(replaceable), data)
		or roll_gifted(bees, data)
		or roll_discovery(bees, data)
		or roll_mythics(bees, replaceable, data)
		or gift(bees)
		or mutate(bees)
		or equip_beequips(bees, data)
		or build_combo(bees, data)
	then
		next_check = 0
		Autopilot.Refresh(true)
		return false
	end

	return true
end, { "Passive" })

return nil
