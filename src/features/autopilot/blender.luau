const State = require("@s/state")
const Context = State.Context

const Remotes = require("@s/remotes")
const Move = require("@s/movement").Move
const Plan = require("@s/features/autopilot/plan")
const Shop = require("@s/features/autopilot/shop")
const Health = require("@s/features/autopilot/health")
const Report = require("@s/features/autopilot/report")

const CRAFT_SECONDS = 300
--an hour per order, so a changed plan never waits long
const MAX_BATCH = 12
const RETRY_COOLDOWN = 120
--crafts where one ticket finishes ten at once
const TICKET_CRAFTS = { Gumdrops = true, MoonCharm = true }
const MAX_TICKET_BATCH = 300
const CRAFTS_PER_TICKET = 10
const MIN_TICKETS = 5

local next_try = 0
--crafts asked for by quests
const requests: { [string]: number? } = {}

--- Buying is a lot faster than blending when a shop only wants honey for it
const function is_sold(name: string): boolean
	const item = Shop.Find(name)
	if not item then
		return false
	end

	const honey, items = Shop.GetCost(item, Remotes.Cache(), 1)
	return honey ~= nil and honey > 0 and #items == 0
end

--- Blender recipes, ones with missing badges or that shops sell are marked as locked
const function GetRecipes(): { [string]: Plan.PlanRecipe? }
	const data = Remotes.Cache()
	const recipes: { [string]: Plan.PlanRecipe? } = {}

	for name, recipe in Remotes.BlenderRecipes do
		const ingredients: { Plan.PlanItem } = {}
		for _, ingredient in recipe.Ingredients do
			table.insert(ingredients, { Type = ingredient.Type, Amount = ingredient.Amount })
		end

		recipes[name] = {
			Ingredients = ingredients,
			Locked = is_sold(name)
				or #recipe.Requirements > 0 and not Remotes.StatTools.CheckReqs(data, recipe.Requirements),
		}
	end

	return recipes
end

--- Seconds until the order is done, nil when nothing is being made
const function GetTimeLeft(): number?
	const data = Remotes.Cache()
	const order = data.BlenderState
	const playtime = if order then Remotes.StatTools.GetTotalPlaytime(data, true) else nil

	if not order or not playtime then
		return nil
	end

	const recipe = Remotes.BlenderRecipes[order.Recipe]
	const seconds = order.Count * (if recipe then recipe.Time else CRAFT_SECONDS)
	return math.max(0, seconds - (playtime - order.StartTime))
end

const function Request(name: string, amount: number)
	requests[name] = amount
end

const function is_ticket_craft(name: string): boolean
	return TICKET_CRAFTS[name] == true
end

const function is_slow_craft(name: string): boolean
	return not TICKET_CRAFTS[name]
end

--- `tickets` is how many can be spent on finishing crafts
const function get_next(offers: { Plan.PlanOffer }, tickets: number): Plan.PlanCraft?
	const owned = Remotes.Cache().Eggs :: { [string]: number? }
	const recipes = GetRecipes()

	for name, amount in requests do
		if amount and amount > 0 then
			const needs: Plan.PlanNeeds = { Crafts = { { Type = name, Amount = amount } }, Raw = {} }
			const craft = Plan.NextCraft(needs, owned, recipes, 50)
			if craft then
				return craft
			end
		end
	end

	--tickets finish these right away, so the blender stays free for everything else
	if tickets >= MIN_TICKETS then
		const craft = Plan.NextCraftFor(offers, owned, recipes, MAX_TICKET_BATCH, is_ticket_craft)
		--a ticket that isn't used fully is wasted
		const used = if craft then math.min(craft.Amount // CRAFTS_PER_TICKET, tickets) else 0
		if craft and used > 0 then
			return { Type = craft.Type, Amount = used * CRAFTS_PER_TICKET }
		end
	end

	return Plan.NextCraftFor(offers, owned, recipes, MAX_BATCH, is_slow_craft)
		--better than an empty blender
		or Plan.NextCraftFor(offers, owned, recipes, MAX_BATCH, is_ticket_craft)
end

const function go_to(): boolean
	const blender = workspace.Toys:FindFirstChild("Blender")
	const platform = if blender then blender:FindFirstChild("Platform") else nil
	return platform ~= nil and platform:IsA("BasePart") and Move(platform.Position, "Blender")
end

--- Collects a finished order and starts the next one. Returns false when it used this turn.
const function Run(offers: { Plan.PlanOffer }, tickets: number): boolean
	if os.clock() < next_try or Health.IsDisabled("blender") then
		return true
	end

	const left = GetTimeLeft()
	if left and left > 0 then
		return true
	end

	const planned = if left then nil else get_next(offers, tickets)
	if not left and not planned then
		return true
	end

	if planned and Report.Dry(`blend {planned.Type}`, "blend", planned.Amount, planned.Type) then
		return true
	elseif Report.Dry("collect", "collect the finished blender order") then
		return true
	end

	const console = assert(State.Console)
	console.Status(nil, "Going to the blender")

	if not go_to() then
		next_try = os.clock() + RETRY_COOLDOWN
		return Context.Cancelled ~= true
	end

	if left then
		Remotes.Event.BlenderCommand("StopOrder")
		Remotes.RefreshCache()
	end

	const craft = get_next(offers, tickets)
	if not craft then
		return false
	end

	const order = Remotes.Event.BlenderCommand("PlaceOrder", { Recipe = craft.Type, Count = craft.Amount })
	Remotes.RefreshCache()

	if order then
		requests[craft.Type] = nil
		console.Log("Blending", craft.Amount, craft.Type)

		if TICKET_CRAFTS[craft.Type] and math.ceil(craft.Amount / CRAFTS_PER_TICKET) <= tickets then
			Remotes.Event.BlenderCommand("SpeedUpOrder")
			Remotes.RefreshCache()

			if GetTimeLeft() == 0 then
				Remotes.Event.BlenderCommand("StopOrder")
				Remotes.RefreshCache()
			end
		end
	else
		console.Error("The blender didn't accept", craft.Type)
		next_try = os.clock() + RETRY_COOLDOWN
	end

	return false
end

return {
	GetRecipes = GetRecipes,
	GetTimeLeft = GetTimeLeft,
	Request = Request,
	Run = Run,
}
