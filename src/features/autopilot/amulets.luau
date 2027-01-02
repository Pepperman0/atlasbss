const Types = require("@s/types")
const State = require("@s/state")
const Context = State.Context

const Remotes = require("@s/remotes")
const Move = require("@s/movement").Move
const StateConfig = require("@s/core/config").State
const Plan = require("@s/features/autopilot/plan")
const Targets = require("@s/features/autopilot/targets")
const Report = require("@s/features/autopilot/report")
const Stats = require("@s/features/autopilot/stats")

const Services = require("@s/services")
const Player = Services.LocalPlayer
const WaitWhile = Services.WaitWhile
const PopUp = Player.PlayerGui.ScreenGui.RewardsPopUp

const MOON = "Moon Amulet Generator"
const POPUP_TIME = 12
--above this the supreme generator asks whether it should spend 500b on two passives
const MAX_SUPREME_HONEY = 480e9

const function get_value(toy: Instance, name: string): number?
	const value = toy:FindFirstChild(name)
	const number = if value and value:IsA("ValueBase") then (value :: any).Value else nil
	return if type(number) == "number" then number else nil
end

const function get_toy(name: string): (Instance?, Vector3?)
	const toy = workspace.Toys:FindFirstChild(name)
	const platform = if toy then toy:FindFirstChild("Platform") else nil
	if toy and platform and platform:IsA("BasePart") then
		return toy, platform.Position
	end
	return nil, nil
end

--- 0 when there's no star amulet yet
const function GetStarTier(data: Types.ClientStatCache): number
	local best = 0
	for _, amulet in data.Amulets or {} do
		const name = if amulet then amulet.Type else nil
		for i, tier in Plan.StarTiers do
			if name == `{tier.Name} Star Amulet` then
				best = math.max(best, i)
			end
		end
	end
	return best
end

const PASSIVES = { "Guiding Star", "Pop Star", "Star Shower", "Gummy Star", "Scorching Star", "Star Saw" }

const function find_passives(value: unknown, found: { [string]: boolean? }, depth: number)
	if type(value) == "string" and table.find(PASSIVES, value) then
		found[value] = true
	elseif type(value) == "table" and depth > 0 then
		for _, child in value :: { [unknown]: unknown } do
			find_passives(child, found, depth - 1)
		end
	end
end

--- Passive of the star amulet, the one the target wants most when there are two
const function GetPassive(data: Types.ClientStatCache): string?
	const found: { [string]: boolean? } = {}
	for _, amulet in data.Amulets or {} do
		if amulet and amulet.Type and string.find(amulet.Type, "Star Amulet", 1, true) then
			find_passives(amulet, found, 6)
		end
	end

	for _, name in Targets.GetActive(StateConfig.autopilot_target).Passives do
		if found[name] then
			return name
		end
	end
	return (next(found))
end

const function HasMoon(data: Types.ClientStatCache): boolean
	for _, amulet in data.Amulets or {} do
		if amulet and amulet.Type == "Moon Amulet" then
			return true
		end
	end
	return false
end

const function get_offer(tier: number, data: Types.ClientStatCache, honey: number): Plan.PlanOffer?
	const name = `{Plan.StarTiers[tier].Name} Star Amulet Generator`
	const toy = get_toy(name)
	const cost = if toy then get_value(toy, "CostAmount") else nil
	const types = if toy then get_value(toy, "GiftedReq") else nil

	if not cost or not types or (Remotes.StatTools.GetDiscoveredGiftedTypesCount(data) or 0) < types then
		return nil
	elseif tier == #Plan.StarTiers and honey > MAX_SUPREME_HONEY then
		return nil
	end
	return { Name = name, Honey = cost, Total = cost, Needs = { Crafts = {}, Raw = {} } }
end

--- Better star amulets that enough gifted types were discovered for
const function GetOffers(data: Types.ClientStatCache, honey: number): { Plan.PlanOffer }
	const current = GetStarTier(data)
	const offers: { Plan.PlanOffer } = {}

	for tier = current + 1, #Plan.StarTiers do
		const offer = get_offer(tier, data, honey)
		if offer then
			table.insert(offers, offer)
		end
	end
	return offers
end

--- Cost and gifted types of the next tier, enough types or not
const function GetNextTier(data: Types.ClientStatCache): (number?, number, number)
	const tier = GetStarTier(data) + 1
	const info = Plan.StarTiers[tier]
	const toy = if info then get_toy(`{info.Name} Star Amulet Generator`) else nil
	const cost = if toy then get_value(toy, "CostAmount") else nil
	const types = if toy then get_value(toy, "GiftedReq") else nil
	if not cost or not types then
		return nil, 0, 0
	end
	return tier, cost, types
end

const function GetTier(name: string): number
	for i, tier in Plan.StarTiers do
		if name == `{tier.Name} Star Amulet Generator` then
			return i
		end
	end
	return 0
end

--- The same tier again, for better stats
const function GetReroll(data: Types.ClientStatCache, honey: number): Plan.PlanOffer?
	const current = GetStarTier(data)
	return if current > 0 then get_offer(current, data, honey) else nil
end

const function IsGenerator(name: string): boolean
	return string.find(name, "Amulet Generator", 1, true) ~= nil
end

--- Makes one amulet. The amulet task picks the better one when the window opens.
const function Use(name: string): boolean
	const toy, pos = get_toy(name)
	if not toy or not pos or Report.IsDry() or PopUp.Visible then
		return false
	end

	const console = assert(State.Console)
	console.Status(nil, "Making an amulet at the", name)
	if not Move(pos, name) then
		if not Context.Cancelled then
			console.Error("Couldn't reach the", name)
		end
		return false
	end

	Remotes.RefreshCache()
	const text, color = Remotes.Button("Toys", true, Player, toy)
	if not text or color == "Red" then
		return false
	end

	Remotes.Button("Toys", false, Player, toy)
	WaitWhile(function()
		return not Context.Cancelled and not PopUp.Visible
	end, POPUP_TIME)

	const opened = PopUp.Visible
	if opened then
		console.Log("Made an amulet at the", name)
		Stats.Count("Bought", name)
	end
	Remotes.RefreshCache()
	return opened
end

return {
	MOON = MOON,
	GetStarTier = GetStarTier,
	GetPassive = GetPassive,
	GetNextTier = GetNextTier,
	GetTier = GetTier,
	HasMoon = HasMoon,
	GetOffers = GetOffers,
	GetReroll = GetReroll,
	IsGenerator = IsGenerator,
	Use = Use,
}
