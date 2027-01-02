const Types = require("@s/types")
const State = require("@s/state")
const Context = State.Context

const Remotes = require("@s/remotes")
const Shops = require("@s/movement/shops")
const Move = require("@s/movement").Move
const Plan = require("@s/features/autopilot/plan")
const Report = require("@s/features/autopilot/report")
const Stats = require("@s/features/autopilot/stats")
const Limits = require("@s/features/autopilot/limits")

const Services = require("@s/services")
const Player = Services.LocalPlayer
const WaitWhile = Services.WaitWhile
const FormatNum = require("@s/utils/format").FormatNum

const SHOP_RANGE = 9

--walkable spots, other shops use the middle of their floor
const shop_spots: { [string]: Vector3? } = {
	BasicShop = Shops.BasicShop,
	ProShop = Shops.ProShop,
	EggDispenser = Shops.BasicEggShop,
	JellyDispenser = Shops.RoyalJellyShop,
	TreatShop = Shops.TreatShop,
	RedHQ = Shops.RedHQ,
	BlueHQ = Shops.BlueHQ,
	Mountaintop = Shops.Mountaintop,
	BadgeBearersGuild = Shops.BadgeBearersGuild,
	DiamondMaskShop = Shops.DiamondMaskShop,
	LavaShop = Shops.LavaShop,
	MasterRoomShop = Shops.MasterRoomShop,
	GummyBearShop = Shops.GummyBearShop,
	CoconutShop = Shops.CoconutShop,
	DapperPlanterShop = Shops.DapperPlanterShop,
	["Petal Shop"] = Shops["Petal Shop"],
}

--bees for the zone a shop is in, a shop that isn't here is tried without a check
const SHOP_BEES: { [string]: number? } = {
	ProShop = 10,
	MagicBeanDispenser = 10,
	GumdropDispenser = 10,
	BlueHQ = 15,
	RedHQ = 15,
	Mountaintop = 25,
	CoconutShop = 35,
	["Petal Shop"] = 35,
}
const SHOP_GATES: { [string]: string? } = {
	BlueHQ = "Blue HQ Gate",
	DapperPlanterShop = "Dapper Shop",
	BadgeBearersGuild = "Badge Build Gate",
	MasterRoomShop = "Master Room Gate",
}
--Two gates are called "Red HQ Gate" and the other one wants 250 quests, so this one is read from its button
const SHOP_BUTTONS: { [string]: string? } = { RedHQ = "Red HQ" }
const gate_reqs: { [string]: { Types.StatReq }? } = {}

export type ShopItem = {
	Name: string,
	Shop: Instance,
	Pack: Types.ItemPack,
}

const found_items: { [string]: ShopItem? } = {}

const function get_value(parent: Instance, name: string): string | number | nil
	const value = parent:FindFirstChild(name)
	return if value and value:IsA("ValueBase") then (value :: any).Value else nil
end

--most lookups are for things no shop sells, going through every shop for each of them was most of the planner's time
const INDEX_INTERVAL = 300
type ShopEntry = { Shop: Instance, Pack: Types.ItemPack }
const index: { [string]: ShopEntry? } = {}
local next_index = 0

const function build_index()
	table.clear(index)

	for _, shop in workspace.Shops:GetChildren() do
		--shops of other places
		const items = if shop:FindFirstChild("PlaceType") then nil else shop:FindFirstChild("Items")
		if not items then
			continue
		end

		for _, item in items:GetChildren() do
			const category, item_type = get_value(item, "ItemCategory"), get_value(item, "ItemType")
			if type(category) ~= "string" or type(item_type) ~= "string" then
				continue
			end

			const amount = get_value(item, "ItemAmount")
			const entry: ShopEntry = {
				Shop = shop,
				Pack = {
					Category = category,
					Type = item_type,
					Amount = if type(amount) == "number" then amount else nil,
				},
			}

			--the first shop wins
			index[item.Name] = index[item.Name] or entry
			index[item_type] = index[item_type] or entry
		end
	end
end

--- Finds an item in any shop by its name or type
const function Find(name: string): ShopItem?
	const cached = found_items[name]
	if cached then
		return cached
	end

	if os.clock() >= next_index then
		next_index = os.clock() + INDEX_INTERVAL
		build_index()
	end

	const entry = index[name]
	if not entry then
		return nil
	end

	const found: ShopItem = { Name = name, Shop = entry.Shop, Pack = entry.Pack }
	found_items[name] = found
	return found
end

const function Owns(item: ShopItem, data: Types.ClientStatCache): boolean
	if Remotes.CallPackage("PlayerHas", item.Pack, data) == true then
		return true
	end

	--a planted planter isn't in the inventory
	const item_type = item.Pack.Type
	return item.Pack.Category == "Eggs"
		and item_type ~= nil
		and string.find(item_type, "Planter", 1, true) ~= nil
		and (data.Totals.Purchases.Eggs[item_type] or 0) > 0
end

const function CanBuy(item: ShopItem, data: Types.ClientStatCache): boolean
	if Remotes.CallPackage("CanPurchase", item.Pack, data) == false then
		return false
	end

	const reqs = Remotes.CallPackage("PurchaseRequirements", item.Pack, data)
	return type(reqs) ~= "table" or Remotes.StatTools.CheckReqs(data, reqs)
end

--- False when a gate is still in the way. Saving for something behind it would only waste time.
const function CanReach(item: ShopItem, data: Types.ClientStatCache): boolean
	const shop = item.Shop.Name
	if (Remotes.StatTools.CountBees() or 0) < (SHOP_BEES[shop] or 0) then
		return false
	end

	const button = SHOP_BUTTONS[shop]
	if button then
		return Remotes.IsGateOpen(button, data)
	end

	const name = SHOP_GATES[shop]
	if not name then
		return true
	end

	const gates = workspace:FindFirstChild("Gates")
	const gate = if gates then gates:FindFirstChild(name) else nil
	const module = if gate then gate:FindFirstChild("Requirements") else nil
	if not module then
		return true
	end

	const reqs = gate_reqs[name] or require(module) :: { Types.StatReq }
	gate_reqs[name] = reqs

	--the character may wear something else than what the gate checks, so an error counts as open
	const ok, open = pcall(Remotes.StatTools.CheckReqs, data, reqs)
	return not ok or open ~= false
end

--- Honey and ingredients for `amount` of an item, nil when it isn't for sale
const function GetCost(item: ShopItem, data: Types.ClientStatCache, amount: number?): (number?, { Plan.PlanItem })
	const pack = table.clone(item.Pack)
	pack.Amount = amount or pack.Amount

	const cost = Remotes.CallPackage("GetCost", pack, data)
	if type(cost) ~= "table" then
		return nil, {}
	end

	local honey = 0
	const items: { Plan.PlanItem } = {}

	for _, part in if cost[1] then cost else { cost } do
		if part.Category == "Honey" then
			honey += part.Amount
		elseif part.Category == "Eggs" then
			table.insert(items, { Type = part.Type, Amount = part.Amount })
		else
			--nothing else can be planned for
			return nil, {}
		end
	end

	return honey, items
end

--- Tickets for one of an item, nil when it costs anything else
const function GetTicketPrice(item: ShopItem, data: Types.ClientStatCache): number?
	const honey, items = GetCost(item, data, 1)
	const price = items[1]
	return if honey == 0 and #items == 1 and price.Type == "Ticket" then price.Amount else nil
end

--- Honey that may be spent
const function GetHoney(): number
	return math.max(0, Player.CoreStats.Honey.Value - Limits.GetKeptHoney())
end

const function get_floor(shop: Instance): Vector3?
	local floor = shop:FindFirstChild("Floor") or shop:FindFirstChild("Terrain")
	if floor and floor:IsA("ObjectValue") then
		floor = floor.Value
	end
	return if floor and floor:IsA("BasePart") then floor.Position else nil
end

const function go_to(item: ShopItem): boolean
	const shop = item.Shop
	if Remotes.GetShop() == shop then
		return true
	end

	--the gummy lair has its own way in
	const name = if shop.Name == "GummyBearShop" then "Gummy Mask" else shop.Name

	const spots: { Vector3 } = {}
	for _, pos in { shop_spots[shop.Name] or Vector3.zero, get_floor(shop) or Vector3.zero } do
		if pos ~= Vector3.zero then
			table.insert(spots, pos)
		end
	end

	for _, pos in spots do
		if Context.Cancelled then
			return false
		end

		if Move(pos, name) then
			--give the character a moment to settle on the floor
			WaitWhile(function()
				return not Context.Cancelled and Remotes.GetShop() ~= shop
			end, 2)

			if Remotes.GetShop() == shop or (State.Root.Position - pos).Magnitude <= SHOP_RANGE then
				return true
			end
		end
	end

	return false
end

--- Walks to the shop and buys it. Checks the price again right before paying.
const function Buy(item: ShopItem, amount: number?): boolean
	--the callers already stop in a dry run, this is only to be sure
	if Report.IsDry() or not Remotes.Events:FindFirstChild("ItemPackageEvent") then
		return false
	end

	const console = assert(State.Console)
	const label = if amount and amount > 1 then `{FormatNum(amount)}x {item.Name}` else item.Name
	console.Status(nil, "Buying", label)

	if not go_to(item) then
		if not Context.Cancelled then
			console.Error("Couldn't reach the shop for", item.Name)
		end
		return false
	end

	const data = Remotes.RefreshCache()
	const honey, items = GetCost(item, data, amount)

	if not honey or honey > GetHoney() or not CanBuy(item, data) then
		return false
	end

	const eggs = Limits.GetEggs(data)
	for _, part in items do
		if (eggs[part.Type] or 0) < part.Amount then
			return false
		end
	end

	const ok = Remotes.Event.ItemPackageEvent("Purchase", {
		Category = item.Pack.Category,
		Type = item.Pack.Type or item.Name,
		Amount = amount or item.Pack.Amount,
	})

	Remotes.RefreshCache()

	if ok then
		const count = amount or item.Pack.Amount or 1
		Stats.AddBought(
			item.Name,
			count,
			honey,
			if item.Pack.Category == "Eggs" then tostring(item.Pack.Type or item.Name) else nil
		)
		if item.Pack.Category == "Eggs" then
			console.Log("Bought", label, "for", FormatNum(honey), "honey")
		else
			Report.Event("Bought", label, "for", FormatNum(honey), "honey")
		end
	else
		console.Error("Failed to buy", label)
	end

	return ok == true
end

--- Puts on something that is already owned
const function Equip(name: string): boolean
	const item = Find(name)
	const data = Remotes.Cache()

	if not item or not Owns(item, data) or Remotes.CallPackage("PlayerHasEquipped", item.Pack, data) ~= false then
		return true
	end

	if Report.IsDry() then
		return true
	end

	assert(State.Console).Status(nil, "Equipping", name)
	if not go_to(item) then
		return false
	end

	const ok = Remotes.Event.ItemPackageEvent("Equip", {
		Category = item.Pack.Category,
		Type = item.Pack.Type or name,
	})
	Remotes.RefreshCache()
	return ok == true
end

return {
	Find = Find,
	Owns = Owns,
	CanBuy = CanBuy,
	CanReach = CanReach,
	GetCost = GetCost,
	GetTicketPrice = GetTicketPrice,
	GetHoney = GetHoney,
	Buy = Buy,
	Equip = Equip,
}
