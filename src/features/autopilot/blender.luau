const State = require("@s/state")
const Context = State.Context

const Remotes = require("@s/remotes")
const WaitWhile = require("@s/services").WaitWhile
const Move = require("@s/movement").Move
const Plan = require("@s/features/autopilot/plan")
const Shop = require("@s/features/autopilot/shop")
const Health = require("@s/features/autopilot/health")
const Limits = require("@s/features/autopilot/limits")
const Report = require("@s/features/autopilot/report")
const Stats = require("@s/features/autopilot/stats")

const CRAFT_SECONDS = 300
--an hour per order, so a changed plan never waits long
const MAX_BATCH = 12
const RETRY_COOLDOWN = 120
--crafts where one ticket finishes ten at once
const TICKET_CRAFTS = { Gumdrops = true, MoonCharm = true }
const MAX_TICKET_BATCH = 300
const CRAFTS_PER_TICKET = 10
const MIN_TICKETS = 5
--a running order is only finished early when that saves a lot
const MIN_SKIP_TIME = 600

--the server counts a bit slower than the client
const COLLECT_DELAY = 5
const SETTLE_TIME = 1.5
const PLACE_ATTEMPTS = 2
--a refused recipe doesn't keep the blender from making something else
const REFUSED_COOLDOWN = 1800

local next_try = 0
const TREATS = { "Blueberry", "Strawberry", "Pineapple" }
const KEEP_TREATS = 600

local done_at: number?
const refused_until: { [string]: number? } = {}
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

const function is_refused(name: string): boolean
	return os.clock() < (refused_until[name] or 0)
end

const function settle()
	WaitWhile(function()
		return not Context.Cancelled
	end, SETTLE_TIME)
end

--- Collects the order and waits until the server has emptied the blender
const function collect(): boolean
	for _ = 1, PLACE_ATTEMPTS do
		Remotes.Event.BlenderCommand("StopOrder")
		settle()
		if not Remotes.RefreshCache().BlenderState then
			return true
		elseif Context.Cancelled then
			return false
		end
	end
	return false
end

--- Places an order and checks that the blender really has it
const function place(craft: Plan.PlanCraft): boolean
	const order = Remotes.Event.BlenderCommand("PlaceOrder", { Recipe = craft.Type, Count = craft.Amount })
	const state = Remotes.RefreshCache().BlenderState
	return if order then true else state ~= nil and state.Recipe == craft.Type
end

--- What the blender should have accepted, to find out why it didn't
const function describe(craft: Plan.PlanCraft): string
	const data = Remotes.Cache()
	const recipe = Remotes.BlenderRecipes[craft.Type]
	const parts: { string } = { `{craft.Amount}x {craft.Type}` }

	for _, ingredient in if recipe then recipe.Ingredients else {} do
		const owned = (data.Eggs :: { [string]: number? })[ingredient.Type] or 0
		table.insert(parts, `{ingredient.Type} {owned}/{ingredient.Amount * craft.Amount}`)
	end

	const allowed = recipe and Remotes.StatTools.CheckReqs(data, recipe.Requirements)
	const state = data.BlenderState
	table.insert(parts, `unlocked {allowed == true}`)
	table.insert(parts, if state then `still has {state.Count} {state.Recipe}` else "blender empty")
	return table.concat(parts, ", ")
end

const function Request(name: string, amount: number)
	requests[name] = amount
end

const function is_ticket_craft(name: string): boolean
	return TICKET_CRAFTS[name] == true and Limits.CanUse(name) and not is_refused(name)
end

const function is_slow_craft(name: string): boolean
	return not TICKET_CRAFTS[name] and Limits.CanUse(name) and not is_refused(name)
end

--- `tickets` is how many can be spent on finishing crafts
const function get_next(offers: { Plan.PlanOffer }, tickets: number): Plan.PlanCraft?
	const owned = Limits.GetEggs(Remotes.Cache())
	const recipes = GetRecipes()

	--everything that is crafted counts for the quest, so what the goal needs comes first and keeps its ingredients
	const goal = offers[1]
	const first = if goal then Plan.NextCraftFor({ goal }, owned, recipes, MAX_BATCH, is_slow_craft) else nil
	if first then
		return first
	end

	for name, amount in requests do
		if amount and amount > 0 and not is_refused(name) then
			const quest: Plan.PlanOffer = {
				Name = "Quest",
				Honey = 0,
				Total = 0,
				Needs = { Crafts = { { Type = name, Amount = amount } }, Raw = {} },
			}
			const craft = Plan.NextCraftFor(
				if goal then { goal, quest } else { quest },
				owned,
				recipes,
				MAX_BATCH,
				function(craft_name)
					return craft_name == name
				end
			)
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

	const craft = Plan.NextCraftFor(offers, owned, recipes, MAX_BATCH, is_slow_craft)
	if craft then
		return craft
	end

	--better than an empty blender, but fifty gumdrops for one glue would eat every treat that the next extracts need
	const left = table.clone(owned)
	for _, treat in TREATS do
		left[treat] = math.max(0, (left[treat] or 0) - KEEP_TREATS)
	end
	return Plan.NextCraftFor(offers, left, recipes, MAX_BATCH, is_ticket_craft)
end

const function go_to(): boolean
	const blender = workspace.Toys:FindFirstChild("Blender")
	const platform = if blender then blender:FindFirstChild("Platform") else nil
	return platform ~= nil and platform:IsA("BasePart") and Move(platform.Position, "Blender")
end

--- Finishes a running order with tickets when one ticket does ten of them at once
const function can_skip(left: number, tickets: number): boolean
	const order = Remotes.Cache().BlenderState
	return order ~= nil
		and left >= MIN_SKIP_TIME
		and TICKET_CRAFTS[order.Recipe] == true
		and math.ceil(order.Count / CRAFTS_PER_TICKET) <= tickets
end

--- Collects a finished order and starts the next one. Returns false when it used this turn.
const function Run(offers: { Plan.PlanOffer }, tickets: number): boolean
	if os.clock() < next_try or Health.IsDisabled("blender") then
		return true
	end

	const left = GetTimeLeft()
	if left and can_skip(left, tickets) then
		if Report.Dry("skip blending", "finish the blender order with tickets") then
			return true
		elseif not go_to() then
			next_try = os.clock() + RETRY_COOLDOWN
			return Context.Cancelled ~= true
		end
		Remotes.Event.BlenderCommand("SpeedUpOrder")
		Remotes.RefreshCache()
		if (GetTimeLeft() or 0) > 0 then
			next_try = os.clock() + RETRY_COOLDOWN
		end
		return false
	elseif left and left > 0 then
		done_at = nil
		return true
	elseif left then
		const since = done_at or os.clock()
		done_at = since
		if os.clock() - since < COLLECT_DELAY then
			return true
		end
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
		done_at = nil
		if not collect() then
			if not Context.Cancelled then
				Report.Write("WARN", "The blender order couldn't be collected")
				next_try = os.clock() + RETRY_COOLDOWN
			end
			return false
		end
	else
		Remotes.RefreshCache()
	end

	const first = get_next(offers, tickets)
	if not first then
		return false
	end

	local craft: Plan.PlanCraft = first
	local placed = place(craft)
	if not placed and not Context.Cancelled then
		--the amounts could have been old
		settle()
		const second = get_next(offers, tickets)
		if not second then
			return false
		end
		craft = second
		placed = place(craft)
	end

	if placed then
		requests[craft.Type] = nil
		console.Log("Blending", craft.Amount, craft.Type)
		Stats.Count("Crafts", craft.Type, craft.Amount)

		if TICKET_CRAFTS[craft.Type] and math.ceil(craft.Amount / CRAFTS_PER_TICKET) <= tickets then
			Remotes.Event.BlenderCommand("SpeedUpOrder")
			Remotes.RefreshCache()

			if GetTimeLeft() == 0 then
				Remotes.Event.BlenderCommand("StopOrder")
				Remotes.RefreshCache()
			end
		end
	elseif Remotes.Cache().BlenderState then
		--someone else already ordered something
		next_try = os.clock() + RETRY_COOLDOWN
	elseif not Context.Cancelled then
		console.Error("The blender didn't accept", describe(craft))
		Stats.Count("Fails", `blend {craft.Type}`)
		refused_until[craft.Type] = os.clock() + REFUSED_COOLDOWN
	end

	return false
end

return {
	GetRecipes = GetRecipes,
	GetTimeLeft = GetTimeLeft,
	Request = Request,
	Run = Run,
}
