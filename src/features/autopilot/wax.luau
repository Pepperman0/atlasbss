-- Some planters give a guaranteed swirled or caustic wax once a month in one field. Crafting one costs thousands of jelly.
-- The fields are from the wiki (Plastic Planter, Candy Planter and Tacky Planter pages, and the planter drops list).

const Types = require("@s/types")
const Remotes = require("@s/remotes")
const Field = require("@s/movement/field")
const PlanterItems = require("@s/utils/constants/planters/planter_items")

const Services = require("@s/services")
const Player = Services.LocalPlayer
const HttpService = Services.HttpService

const SAVE_PATH = `atlas/_autopilot_wax_{Player.UserId}.json`
--one of them takes 36 days, all the others a month
const COOLDOWN = 36.5 * 24 * 3600
const CHECK_INTERVAL = 30

type Reward = { read Item: string, read Planter: Types.PlanterTypeName, read Field: string, read Shop: string }

const rewards: { Reward } = {
	{ Item = "SwirledWax", Planter = "Plastic", Field = "Coconut Field", Shop = "PlasticPlanter" },
	{ Item = "SwirledWax", Planter = "Candy", Field = "Cactus Field", Shop = "CandyPlanter" },
	{ Item = "SwirledWax", Planter = "Red Clay", Field = "Sunflower Field", Shop = "Red ClayPlanter" },
	{ Item = "SwirledWax", Planter = "Blue Clay", Field = "Spider Field", Shop = "Blue ClayPlanter" },
	{ Item = "SwirledWax", Planter = "Tacky", Field = "Pumpkin Patch", Shop = "TackyPlanter" },
	{ Item = "SwirledWax", Planter = "Pesticide", Field = "Strawberry Field", Shop = "PesticidePlanter" },
	{ Item = "CausticWax", Planter = "Plastic", Field = "Rose Field", Shop = "PlasticPlanter" },
	{ Item = "CausticWax", Planter = "Candy", Field = "Mountain Top Field", Shop = "CandyPlanter" },
	{ Item = "CausticWax", Planter = "Red Clay", Field = "Clover Field", Shop = "Red ClayPlanter" },
	{ Item = "CausticWax", Planter = "Blue Clay", Field = "Clover Field", Shop = "Blue ClayPlanter" },
	{ Item = "CausticWax", Planter = "Tacky", Field = "Bamboo Field", Shop = "TackyPlanter" },
}

--os.time of the last harvest by planter and field
const harvested: { [string]: number? } = {}
--planters that were out at the last check, and if they were done growing
const planted: { [string]: { Field: string, Done: boolean }? } = {}
local loaded = false
local next_check = 0

const function load()
	if loaded then
		return
	end
	loaded = true

	const ok, content = pcall(function()
		return if isfile(SAVE_PATH) then HttpService:JSONDecode(readfile(SAVE_PATH)) else nil
	end)
	for name, time in if ok and type(content) == "table" then content else {} do
		if type(name) == "string" and type(time) == "number" then
			harvested[name] = time
		end
	end
end

--- A planter that was done and is gone now was harvested
const function update()
	if os.clock() < next_check then
		return
	end
	next_check = os.clock() + CHECK_INTERVAL

	const now: { [string]: { Field: string, Done: boolean }? } = {}
	for _, planter in Remotes.GetPlanters() do
		const field = Field.Find(planter.Pos)
		if field then
			now[planter.Type] = { Field = field, Done = planter.GrowthPercent >= 0.99 }
		end
	end

	local changed = false
	for name, old in planted do
		if old and old.Done and not now[name] then
			harvested[`{name} {old.Field}`] = os.time()
			changed = true
		end
	end
	table.clear(planted)
	for name, planter in now do
		planted[name] = planter
	end

	if changed then
		pcall(function()
			writefile(SAVE_PATH, HttpService:JSONEncode(harvested))
		end)
	end
end

--- Wax that a planter can give for sure right now. Also tells the planter task which planter goes where.
const function GetItem(missing: { [string]: number? }, is_available: (string) -> boolean): string?
	load()
	update()

	const bought = Remotes.Cache().Totals.Purchases.Eggs :: { [string]: number? }
	for _, item in { "SwirledWax", "CausticWax" } do
		if (missing[item] or 0) <= 0 then
			continue
		end

		const sources: { { Planter: Types.PlanterTypeName?, Fields: { string }? } } = {}
		for _, reward in rewards do
			const out = planted[reward.Planter]
			if
				reward.Item == item
				and (bought[reward.Shop] or 0) > 0
				and is_available(reward.Field)
				and os.time() - (harvested[`{reward.Planter} {reward.Field}`] or 0) > COOLDOWN
				--busy somewhere else, it gets its turn after that
				and (not out or out.Field == reward.Field)
			then
				table.insert(sources, { Planter = reward.Planter, Fields = { reward.Field } })
			end
		end

		if #sources > 0 then
			(PlanterItems :: any)[item] = sources
			return item
		end
	end
	return nil
end

return { GetItem = GetItem }
