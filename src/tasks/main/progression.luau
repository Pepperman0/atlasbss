const Types = require("@s/types")
const Manager = require("@s/core/manager")
const Config = require("@s/core/config")
const StateConfig = Config.State

const State = require("@s/state")
const Context = State.Context

const Services = require("@s/services")
const Player = Services.LocalPlayer
const WaitWhile = Services.WaitWhile
const FormatNum = require("@s/utils/format").FormatNum

const Remotes = require("@s/remotes")
const Move = require("@s/movement").Move
const Dialog = require("@s/features/dialog")
const Quests = require("@s/features/quests")

const Planters = require("@s/features/planters")
const Nectars = require("@s/utils/constants/planters/nectars")

const Autopilot = require("@s/features/autopilot")
const Blender = require("@s/features/autopilot/blender")
const Model = require("@s/features/autopilot/model")
const Plan = require("@s/features/autopilot/plan")
const Shop = require("@s/features/autopilot/shop")
const Health = require("@s/features/autopilot/health")
const Consent = require("@s/features/autopilot/consent")
const Limits = require("@s/features/autopilot/limits")
const Rates = require("@s/features/autopilot/rates")
const Telemetry = require("@s/features/autopilot/telemetry")
const Report = require("@s/features/autopilot/report")
const Watchdog = require("@s/features/autopilot/watchdog")
const Amulets = require("@s/features/autopilot/amulets")
const Codes = require("@s/features/autopilot/codes")
const Fights = require("@s/features/autopilot/fights")

const CHECK_INTERVAL = 10
const FAIL_COOLDOWN = 600

const JELLY = "RoyalJelly"
const DIAMOND_EGG = "Diamond"
const DIAMOND_MASK = "Diamond Mask"
const DIAMOND_EGGS_NEEDED = 5
--before that, slots and cheap gear need the materials more
const MASK_SLOTS = 40
--a walk to the shop and the hive is only worth it for a good amount
const ROLL_BATCH = 1000
const ROLL_MAX = 50000
const DISCOVERY_MIN = 200
const DISCOVERY_MAX = 3200

--most crafts take 10 jelly, but one swirled wax takes over 3000
const FUTURE_SHARE = 0.15
const FUTURE_INTERVAL = 2 * 3600
const FUTURE_JELLY = 50000
const FUTURE_MIN = 20
const TICKET_INCOME = 10e9
--sold for tickets and slow to get any other way, the slowest first
const TICKET_MATERIALS = { "MagicBean", "Gumdrops" }
--most that the blender gets for something that isn't the must-have gear
const GOAL_TICKETS = 60
const TICKET_BATCH = { MagicBean = 5, Gumdrops = 150 }

const PRINTER_EGG = "Basic"
const PRINTER_SECONDS = 3600
--most of an hour of honey that one sticker may cost
const PRINTER_SHARE = 0.05

const CLAIMER = "Vicious Bee Claimer"
--when the game doesn't say what it costs
const STINGERS = 250

const CONDENSER = "Nectar Condenser"
--a bit over what it costs
const VIAL_HOURS = 12.1

--rerolls of the same star amulet only get a small part of what nothing else needs
const REROLL_SHARE = 0.1
const REROLL_COOLDOWN = 3600
--more barely changes anything, a better tier is worth more
const MAX_ROLLS = 20
const STAR_REROLL = "star_reroll"
const TRANSLATED = {
	{ Name = "Bucko Bee", Flag = "BuckoBeeTranslated", Gate = "Blue HQ" },
	{ Name = "Riley Bee", Flag = "RileyBeeTranslated", Gate = "Red HQ" },
}
--part of the honey that a tool for one quest may cost
const TOOL_SHARE = 0.02

const MOON_CHARM = "MoonCharm"
const MOON_COST = 100
--the moon amulet gets better up to this many uses, after that only a lot of spare charms are worth it
const MOON_USES = 40
const MOON_SPARE = 1000

local next_check = 0
--os.time of the next batch, kept on disk so that loading the script again doesn't buy another one
const FUTURE_PATH = `atlas/_autopilot_jelly_{Player.UserId}.txt`
local next_future = 0
pcall(function()
	next_future = if isfile(FUTURE_PATH) then tonumber(readfile(FUTURE_PATH)) or 0 else 0
end)

const function can_afford(offer: Plan.PlanOffer): boolean
	return Shop.GetHoney() >= offer.Honey and Plan.HasMaterials(offer)
end

--- Returns true when something was tried
const function buy(offer: Plan.PlanOffer?): boolean
	if not offer or Autopilot.IsSkipped(offer.Name) or not can_afford(offer) then
		return false
	end

	--the hive task buys the treats
	if offer.Name == Autopilot.LEVELS then
		return false
	end

	const is_amulet = Amulets.IsGenerator(offer.Name)
	const item = if is_amulet then nil else Shop.Find(offer.Name)
	if not item and not is_amulet then
		return false
	end

	if Report.Dry(`buy {offer.Name}`, "buy", offer.Name, "for", FormatNum(offer.Honey), "honey") then
		return false
	end

	const done = if item then Shop.Buy(item) else Amulets.Use(offer.Name)
	if done then
		Health.Succeed(offer.Name)
		Rates.AddPurchase(Model.GetGearKind(offer.Name), offer.Gain or 0)
	elseif not Context.Cancelled then
		Autopilot.Fail(offer.Name)
	end
	return true
end

--- The goal first, then later gear so the blender never waits
const function get_craft_offers(): { Plan.PlanOffer }
	const state = Autopilot.State
	const offers = table.clone(state.Offers)
	if state.Goal and offers[1] ~= state.Goal then
		table.insert(offers, 1, state.Goal)
	end

	--the mask takes the longest to craft by far, so everything for it starts early
	const ready = (Remotes.Cache().UnlockedCells or 25) >= MASK_SLOTS
	for _, offer in offers do
		if offer.Name == DIAMOND_MASK then
			return offers
		end
	end

	const mask = if ready then Autopilot.GetOffer(DIAMOND_MASK) else nil
	if mask then
		table.insert(offers, math.min(2, #offers + 1), mask)
	end
	return offers
end

--- Crafts for gear that is still locked only get what everything else leaves over. It takes months of blending, so
--- the blender works on it whenever it would be empty.
const function get_all_crafts(): { Plan.PlanOffer }
	const offers = get_craft_offers()
	const futures = Autopilot.GetFutures()
	table.move(futures, 1, #futures, #offers + 1, offers)
	const boosts = Autopilot.GetBoostCrafts()
	if boosts then
		table.insert(offers, boosts)
	end
	return offers
end

--- Jelly for those crafts, only for a part of the income. Enough for a blender that never stops once that is cheap.
const function buy_future_jelly(): boolean
	const item = if Autopilot.IsSkipped(JELLY) then nil else Shop.Find(JELLY)
	const data = Remotes.Cache()
	const state = Autopilot.State
	if not item or state.Rolling or state.Discovering or os.time() < next_future then
		return false
	end

	const wanted = Autopilot.GetFutures()
	const boosts = if #wanted == 0 then Autopilot.GetBoostCrafts() else nil
	if boosts then
		table.insert(wanted, boosts)
	end

	local needed = 0
	for _, offer in wanted do
		needed += offer.Needs.Raw[JELLY] or 0
	end
	const price = Shop.GetCost(item, data, 1) or 1e6
	const amount = math.floor(
		math.min(needed, FUTURE_JELLY, (Rates.GetIncome() or 0) * FUTURE_SHARE * FUTURE_INTERVAL / 3600 / price)
	)
	const cost = if amount >= FUTURE_MIN then Shop.GetCost(item, data, amount) else nil
	--the goal stays affordable
	const planned = if state.Goal then state.Goal.Total else 0
	if not cost or cost > Shop.GetHoney() - planned then
		return false
	elseif Report.Dry("buy future jelly", "buy", amount, "royal jelly for later crafts") then
		return false
	end

	next_future = os.time() + FUTURE_INTERVAL
	pcall(writefile, FUTURE_PATH, tostring(next_future))
	if not Shop.Buy(item, amount) and not Context.Cancelled then
		Autopilot.Fail(JELLY)
	end
	return true
end

--- Buys one missing material that a shop sells for honey, `spendable` is what's left after the plan
const function buy_material(offer: Plan.PlanOffer, name: string, missing: number, spendable: number): boolean
	const item = if Autopilot.IsSkipped(name) then nil else Shop.Find(name)
	if not item then
		return false
	end

	const data = Remotes.Cache()
	const price, items = Shop.GetCost(item, data, 1)
	local budget = spendable

	--anything but jelly can also be farmed, so it shouldn't cost more than the gear
	if name ~= JELLY then
		budget = math.min(budget, offer.Honey)
	end

	if not price or price <= 0 or #items > 0 or budget < price then
		return false
	end

	local amount = math.min(missing, budget // price)
	--not worth the walk for a few
	if amount < math.min(missing, 50) then
		return false
	end

	--the price goes up while buying
	while amount > 0 do
		const cost = Shop.GetCost(item, data, amount)
		if cost and cost <= budget then
			break
		end
		amount = amount * 9 // 10
	end

	if amount <= 0 then
		return false
	end

	if Report.Dry(`buy {name}`, "buy", amount, name, "for", offer.Name) then
		return false
	end

	if not Shop.Buy(item, amount) and not Context.Cancelled then
		Autopilot.Fail(name)
	end
	return true
end

const function buy_materials(): boolean
	for _, offer in get_craft_offers() do
		const spendable = Autopilot.State.Funds[offer.Name] or 0
		for name, missing in offer.Needs.Raw do
			if buy_material(offer, name, missing, spendable) then
				return true
			end
		end
	end
	return false
end

--- Royal jelly for the next round of rolling, the hive task uses it
const function buy_rolling_jelly(): boolean
	const item = if Autopilot.IsSkipped(JELLY) then nil else Shop.Find(JELLY)
	const data = Remotes.Cache()
	--the jelly for gear isn't rolled
	if not item or (Limits.GetEggs(data).RoyalJelly or 0) - Autopilot.State.Jelly >= ROLL_BATCH then
		return false
	end

	--the goal stays affordable while rolling on the side
	const goal = Autopilot.State.Goal
	const planned = if goal then goal.Total else 0
	local amount = ROLL_MAX
	while amount >= ROLL_BATCH do
		const cost = Shop.GetCost(item, data, amount)
		if cost and cost <= Shop.GetHoney() - planned then
			break
		end
		amount -= ROLL_BATCH
	end

	if amount < ROLL_BATCH then
		return false
	end

	if Report.Dry("buy rolling jelly", "buy", amount, "royal jelly to roll bees") then
		return false
	end

	if not Shop.Buy(item, amount) and not Context.Cancelled then
		Autopilot.Fail(JELLY)
	end
	return true
end

--- Smaller batches than for mythic bees, a new gifted type often only takes a few hundred
const function buy_discovery_jelly(): boolean
	const item = if Autopilot.IsSkipped(JELLY) then nil else Shop.Find(JELLY)
	const data = Remotes.Cache()
	if not item or (Limits.GetEggs(data).RoyalJelly or 0) - Autopilot.State.Jelly >= DISCOVERY_MIN then
		return false
	end

	--the goal stays affordable while this happens on the side
	const goal = Autopilot.State.Goal
	const planned = if goal then goal.Total else 0
	local amount = DISCOVERY_MAX
	while amount >= DISCOVERY_MIN do
		const cost = Shop.GetCost(item, data, amount)
		if cost and cost <= Shop.GetHoney() - planned then
			break
		end
		amount //= 2
	end

	if amount < DISCOVERY_MIN then
		return false
	elseif Report.Dry("buy discovery jelly", "buy", amount, "royal jelly for new gifted types") then
		return false
	end

	if not Shop.Buy(item, amount) and not Context.Cancelled then
		Autopilot.Fail(JELLY)
	end
	return true
end

--- Tickets that are still needed for the diamond eggs in the mask
const function get_reserved_tickets(data: Types.ClientStatCache): number
	const mask, egg = Shop.Find(DIAMOND_MASK), Shop.Find(DIAMOND_EGG)
	if not mask or not egg or Shop.Owns(mask, data) or not Limits.CanUse(DIAMOND_EGG) then
		return 0
	end

	const missing = math.max(0, DIAMOND_EGGS_NEEDED - (Limits.GetEggs(data).Diamond or 0))
	return missing * (Shop.GetTicketPrice(egg, data) or 0)
end

--- Magic beans and gumdrops for the slowest thing in `offers`. Stops at the first one that has to be saved for.
const function buy_with_tickets(offers: { Plan.PlanOffer }, data: Types.ClientStatCache): boolean | "saving"
	const tickets = (Limits.GetEggs(data).Ticket or 0) - get_reserved_tickets(data)
	for _, name in TICKET_MATERIALS do
		const item = if Autopilot.IsSkipped(name) then nil else Shop.Find(name)
		if not item or not Shop.CanReach(item, data) or not Shop.CanBuy(item, data) then
			continue
		end

		local missing = 0
		for _, offer in offers do
			missing = math.max(missing, math.ceil(offer.Needs.Raw[name] or 0))
			for _, craft in offer.Needs.Crafts do
				if craft.Type == name then
					missing = math.max(missing, craft.Amount)
				end
			end
		end
		if missing <= 0 then
			continue
		end

		--not worth the walk for a few
		const batch = math.min(missing, TICKET_BATCH[name])
		const honey, price = Shop.GetCost(item, data, batch)
		const cost = price[1]
		if honey ~= 0 or #price ~= 1 or cost.Type ~= "Ticket" then
			continue
		elseif cost.Amount > tickets then
			--something less urgent must not take the tickets
			return "saving"
		end

		const amount = math.min(missing, batch * (tickets // cost.Amount))
		if Report.Dry(`buy {name}`, "buy", amount, name, "with tickets") then
			return false
		end
		if not Shop.Buy(item, amount) and not Context.Cancelled then
			Autopilot.Fail(name)
		end
		return true
	end
	return false
end

--- Magic beans and gumdrops for the next thing that waits for them, the must-have gear included
const function buy_ticket_material(): boolean
	const data = Remotes.Cache()
	const goal = Autopilot.State.Goal
	const result = if goal then buy_with_tickets({ goal }, data) else false
	if result then
		return result == true
	end
	return buy_with_tickets(Autopilot.GetFutures(), data) == true
end

--- An old tool that a quest asks for, only when it's next to nothing
const function buy_quest_tool(): boolean
	const data = Remotes.Cache()
	for _, quest in Quests.State.List do
		const name = quest.Tool
		const item = if name and not Autopilot.IsSkipped(name) then Shop.Find(name) else nil
		if not name or not item or Shop.Owns(item, data) or not Shop.CanBuy(item, data) then
			continue
		end

		const honey, items = Shop.GetCost(item, data, 1)
		if not honey or #items > 0 or honey > Shop.GetHoney() * TOOL_SHARE or not Shop.CanReach(item, data) then
			continue
		end
		if Report.Dry(`buy {name}`, "buy", name, "for", quest.Title) then
			continue
		end

		if not Shop.Buy(item) and not Context.Cancelled then
			Autopilot.Fail(name)
		end
		return true
	end
	return false
end

--- One for the Sticker Printer, when it's ready for the next
const function buy_printer_egg(): boolean
	const data = Remotes.Cache()
	const item = if Autopilot.State.Printer and not Autopilot.IsSkipped(PRINTER_EGG)
		then Shop.Find(PRINTER_EGG)
		else nil
	const last = data.SystemTimes.StickerPrinter
	if
		not item
		or (Limits.GetEggs(data)[PRINTER_EGG] or 0) > 0
		or last and workspace:GetServerTimeNow() - last < PRINTER_SECONDS
	then
		return false
	end

	const cost = Shop.GetCost(item, data, 1)
	if not cost or cost > Shop.GetHoney() or cost > (Rates.GetIncome() or 0) * PRINTER_SHARE then
		return false
	elseif Report.Dry("buy printer egg", "buy a basic egg for the Sticker Printer") then
		return false
	end

	if not Shop.Buy(item, 1) and not Context.Cancelled then
		Autopilot.Fail(PRINTER_EGG)
	end
	return true
end

--- The Vicious Bee only costs stingers, and a growing hive has nothing better for most of its slots
const function claim_vicious(): boolean
	if not Autopilot.State.Claimer or Autopilot.IsSkipped(CLAIMER) or Autopilot.IsSkipped("hatch") then
		return false
	end
	if (Limits.GetEggs(Remotes.Cache()).ViciousBee or 0) > 0 then
		return false
	end

	const toy = workspace.Toys:FindFirstChild(CLAIMER)
	const platform = if toy then toy:FindFirstChild("Platform") else nil
	const cost = if toy then toy:FindFirstChild("CostAmount") else nil
	const needed = (if cost then (cost :: any).Value else nil) or STINGERS
	if not toy or not platform or not platform:IsA("BasePart") or (Autopilot.GetSpareItems().Stinger or 0) < needed then
		return false
	end

	--red when there is one already
	const text, color = Remotes.Button("Toys", true, Player, toy)
	if not text or color == "Red" or Report.Dry("claim vicious", "trade", needed, "stingers for a Vicious Bee") then
		return false
	end

	assert(State.Console).Status(nil, "Claiming a Vicious Bee")
	Autopilot.Skip(CLAIMER, FAIL_COOLDOWN)
	if Move(platform.Position, CLAIMER) then
		Remotes.Button("Toys", nil, Player, toy)
		WaitWhile(function()
			return not Context.Cancelled and (Remotes.RefreshCache().Eggs.ViciousBee or 0) <= 0
		end, 4)
		if (Remotes.Cache().Eggs.ViciousBee or 0) > 0 then
			Report.Event("Traded", needed, "stingers for a Vicious Bee")
		end
	end
	return true
end

const function buy_diamond_egg(): boolean
	const egg = if Autopilot.IsSkipped(DIAMOND_EGG) then nil else Shop.Find(DIAMOND_EGG)
	const data = Remotes.Cache()
	const tickets = if egg then Shop.GetTicketPrice(egg, data) else nil

	if
		Autopilot.State.EventBee
		or Autopilot.NeedsTypes(data) and Autopilot.NeedsPassive(data)
		or not egg
		or not tickets
		or get_reserved_tickets(data) == 0
		or (Limits.GetEggs(data).Ticket or 0) < tickets
	then
		return false
	end

	if Report.Dry("buy Diamond", "buy a Diamond Egg for", tickets, "tickets") then
		return false
	end

	if not Shop.Buy(egg, 1) and not Context.Cancelled then
		Autopilot.Fail(DIAMOND_EGG)
	end
	return true
end

--- Some gear needs a vial, which takes 12 hours of a nectar that planters build up
const function make_vial(goal: Plan.PlanOffer): boolean
	for _, nectar in Nectars do
		if
			(goal.Needs.Raw[nectar .. "Vial"] or 0) <= 0
			or Autopilot.IsSkipped(CONDENSER)
			or Planters.GetNectarHours(nectar) < VIAL_HOURS
		then
			continue
		end

		const toy = workspace.Toys:FindFirstChild(CONDENSER)
		const platform = if toy then toy:FindFirstChild("Platform") else nil
		if not platform or not platform:IsA("BasePart") then
			return false
		end

		if Report.Dry(`vial {nectar}`, "make a", nectar, "vial") then
			return false
		end

		assert(State.Console).Status(nil, "Making a", nectar, "vial")
		Autopilot.Skip(CONDENSER, FAIL_COOLDOWN)

		if Move(platform.Position, CONDENSER) then
			Remotes.Event.NectarCondenser(nectar)
			task.wait(1)
			Remotes.RefreshCache()
		end
		return true
	end
	return false
end

--- Nectar fills up to a day at most, so vials for later are made whenever one is ready
const function make_future_vial(): boolean
	for _, future in Autopilot.GetFutures() do
		if make_vial(future) then
			return true
		end
	end
	return false
end

--- The first translator goes to Bucko Bee, his quests give blue extracts and a lot of honey later. Riley Bee is next.
const function give_translator(): boolean
	const data = Remotes.Cache()
	if (Limits.GetEggs(data).Translator or 0) <= 0 or Autopilot.IsSkipped("Translator") then
		return false
	end

	local name: string?
	for _, bee in TRANSLATED do
		const done = data.Flags ~= nil and table.find(data.Flags, bee.Flag) ~= nil
		if not done and Remotes.IsGateOpen(bee.Gate, data) then
			name = bee.Name
			break
		end
	end
	if not name then
		return false
	end

	const npc = workspace.NPCs:FindFirstChild(name)
	const platform = if npc then npc:FindFirstChild("Platform") else nil
	if not npc or not platform or not platform:IsA("BasePart") then
		return false
	end

	if Report.Dry("translator", "give the translator to", name) then
		return false
	end

	Autopilot.Skip("Translator", FAIL_COOLDOWN)
	if not Move(platform.Position, name) then
		return true
	end

	Remotes.Button("NPCs", nil, Player, npc)
	if
		WaitWhile(function()
			return not Context.Cancelled and not Dialog.Gui.Visible
		end, 4) and Dialog.Gui.Visible
	then
		Dialog.Run("Give Translator")
		Remotes.RefreshCache()
	end
	return true
end

--- Crafts only get tickets until the mask is made, after that every ticket goes to mythic eggs
const function get_spare_tickets(): number
	const data = Remotes.Cache()
	--a mythic egg is worth a few hours of jelly at most then, but nothing else makes the blender faster
	if (Rates.GetIncome() or 0) >= TICKET_INCOME and #Autopilot.GetFutures() > 0 then
		return math.max(0, math.floor((Limits.GetEggs(data).Ticket or 0) - get_reserved_tickets(data)))
	end

	--the goal is only minutes of blending away with a few of them, instead of hours
	const goal = Autopilot.State.Goal
	local quick = 0
	for _, craft in if goal then goal.Needs.Crafts else {} do
		if craft.Type == "Gumdrops" or craft.Type == "MoonCharm" then
			quick += math.ceil(craft.Amount / 10)
		end
	end
	if quick > 0 and quick <= GOAL_TICKETS then
		return math.min(Limits.GetEggs(data).Ticket or 0, GOAL_TICKETS)
	end

	const mask = Shop.Find(DIAMOND_MASK)
	if Autopilot.State.EventBee or mask and Shop.Owns(mask, data) then
		return 0
	end
	return math.max(0, math.floor((Limits.GetEggs(data).Ticket or 0) - get_reserved_tickets(data)))
end

--- Tries for better stats on the star amulet once there's a lot of honey that nothing needs
const function reroll_star(): boolean
	if Autopilot.IsSkipped(STAR_REROLL) then
		return false
	end

	const data = Remotes.Cache()
	const offer = Amulets.GetReroll(data, Shop.GetHoney())
	if not offer or offer.Honey > Autopilot.State.Spare * REROLL_SHARE then
		return false
	elseif ((data.Totals.ToyUses or {})[offer.Name] or 0) >= MAX_ROLLS then
		return false
	end

	if Report.Dry("reroll star", "reroll the star amulet for", FormatNum(offer.Honey), "honey") then
		return false
	end

	Autopilot.Skip(STAR_REROLL, REROLL_COOLDOWN)
	return Amulets.Use(offer.Name)
end

const function make_moon(): boolean
	const data = Remotes.Cache()
	const spare = Autopilot.GetSpareItems()[MOON_CHARM] or 0
	const uses = (data.Totals.ToyUses or {})[Amulets.MOON] or 0
	const needed = if not Amulets.HasMoon(data) or uses < MOON_USES then MOON_COST else MOON_SPARE

	if spare < needed or Autopilot.IsSkipped(Amulets.MOON) then
		return false
	end

	if Report.Dry("moon amulet", "make a moon amulet with", MOON_COST, "moon charms") then
		return false
	end

	if Amulets.Use(Amulets.MOON) then
		Health.Succeed(Amulets.MOON)
	elseif not Context.Cancelled then
		Autopilot.Fail(Amulets.MOON)
	end
	return true
end

const function equip_support_gear(): boolean
	if Report.Dry("support gear", "put on the support gear") then
		return false
	end

	for _, name in Plan.SupportGear do
		const item = if Autopilot.IsSkipped(name) then nil else Shop.Find(name)
		if not item then
			continue
		end

		const data = Remotes.Cache()
		const owned = Shop.Owns(item, data)
		const cost, items = Shop.GetCost(item, data)
		const buyable = not owned and cost ~= nil and #items == 0 and cost <= Shop.GetHoney() * 0.05

		if owned and not Shop.Equip(name) or buyable and not Shop.Buy(item) then
			if not Context.Cancelled then
				Autopilot.Fail(name)
			end
			return true
		elseif buyable then
			return true
		end
	end
	return false
end

Manager.Add("progression", function(): boolean
	Autopilot.Refresh()
	if os.clock() < next_check then
		return true
	end

	next_check = os.clock() + CHECK_INTERVAL
	const state = Autopilot.State

	if state.Stage == "Support" and equip_support_gear() then
		return false
	end

	Codes.RedeemNext()
	Autopilot.UseBoost()

	const goal = state.Goal
	if
		buy(goal)
		or buy(state.Side)
		or give_translator()
		or buy_ticket_material()
		or buy_diamond_egg()
		or buy_quest_tool()
		or claim_vicious()
		or buy_printer_egg()
		or state.Rolling and buy_rolling_jelly()
		or state.Discovering and buy_discovery_jelly()
		or goal and (make_vial(goal) or buy_materials())
		or make_future_vial()
		or buy_future_jelly()
		or reroll_star()
		or make_moon()
		or not Blender.Run(get_all_crafts(), get_spare_tickets())
	then
		--something may have become possible
		next_check = 0
		Autopilot.Refresh(true)
		return false
	end

	return not Context.Cancelled
end, { "Passive" })

const function refresh()
	next_check = 0
	Autopilot.Reset()

	const enabled = StateConfig.autopilot
	if enabled then
		--before the self-check, it looks for files of older versions
		Consent.Load()
		Report.Start()
		Rates.Start()
		Telemetry.Start()
		Health.Check()
		Fights.Start()

		--has to run first, it enables the other tasks
		Autopilot.Refresh(true)
		Config.Set("autofarm", not StateConfig.autopilot_pause)
	else
		Report.Stop()
		Rates.Stop()
		Telemetry.Stop()
		Fights.Stop()
	end

	Watchdog(enabled)
	Manager.Cancel("progression", enabled, State.Task1, "Cancelled", true)
	Manager.Cancel("autopilot_hive", enabled, State.Task1, "Cancelled", true)
	Manager.Cancel("amulet", enabled, State.Task1, "Cancelled", true)
end

refresh()
Config.OnChange("autopilot_send_data", Telemetry.SendNow)
Config.OnChange("autopilot", refresh)
Config.OnChange("autopilot_mode", refresh)
Config.OnChange("autopilot_main", refresh)
Config.OnChange("autopilot_target", refresh)
Config.OnChange("autopilot_dry", refresh)
Config.OnChange("autopilot_bosses", function()
	--applies the settings again
	Autopilot.Reset()
end)

return nil
