-- Every decision autopilot makes. Nothing here touches the game, so it can be tested outside Roblox.

export type PlanItem = {
	Type: string,
	Amount: number,
}

export type PlanRecipe = {
	Ingredients: { PlanItem },
	Locked: boolean?,
}

export type PlanCraft = {
	Type: string,
	Amount: number,
}

export type PlanNeeds = {
	--deepest ingredients first
	Crafts: { PlanCraft },
	Raw: { [string]: number },
}

export type PlanOffer = {
	Name: string,
	Honey: number,
	Needs: PlanNeeds,
	--honey including royal jelly that has to be bought
	Total: number,
}

const Plan = {}

Plan.SLOTS_BEFORE_GEAR = 45
Plan.SLOTS_MAX = 50

--gear in the order it should be bought, later gear replaces earlier gear in the same line
const gear: { { read Name: string, read Line: string? } } = {
	{ Name = "Backpack", Line = "Bag" },
	{ Name = "Magnet", Line = "Tool" },
	{ Name = "Canister", Line = "Bag" },
	{ Name = "Vacuum", Line = "Tool" },
	{ Name = "Belt Pocket", Line = "Belt" },
	{ Name = "Basic Boots", Line = "Boots" },
	{ Name = "Helmet", Line = "Hat" },
	{ Name = "Super-Scooper", Line = "Tool" },
	{ Name = "Compressor", Line = "Bag" },
	{ Name = "Electro-Magnet", Line = "Tool" },
	{ Name = "Port-O-Hive", Line = "Bag" },
	{ Name = "Honey Dipper", Line = "Tool" },
	{ Name = "Basic Sprinkler", Line = "Sprinkler" },
	{ Name = "Belt Bag", Line = "Belt" },
	{ Name = "Hiking Boots", Line = "Boots" },
	{ Name = "Propeller Hat", Line = "Hat" },
	{ Name = "PlasticPlanter" },
	{ Name = "Bubble Wand", Line = "Tool" },
	{ Name = "Mondo Belt Bag", Line = "Belt" },
	{ Name = "Blue Port-O-Hive", Line = "Bag" },
	{ Name = "Beekeeper's Boots", Line = "Boots" },
	{ Name = "Beekeeper's Mask", Line = "Hat" },
	{ Name = "Silver Soakers", Line = "Sprinkler" },
	{ Name = "CandyPlanter" },
	{ Name = "Porcelain Dipper", Line = "Tool" },
	{ Name = "Porcelain Port-O-Hive", Line = "Bag" },
	{ Name = "Blue ClayPlanter" },
	{ Name = "Bubble Mask", Line = "Hat" },
	{ Name = "Cobalt Guard" },
	{ Name = "Golden Gushers", Line = "Sprinkler" },
	{ Name = "Red ClayPlanter" },
	{ Name = "TackyPlanter" },
	{ Name = "Crimson Guard" },
	{ Name = "Diamond Mask", Line = "Hat" },
	{ Name = "Diamond Drenchers", Line = "Sprinkler" },
	{ Name = "PesticidePlanter" },
	{ Name = "Petal Belt", Line = "Belt" },
	{ Name = "Coconut Canister", Line = "Bag" },
	{ Name = "Gummy Boots", Line = "Boots" },
}
Plan.Gear = gear

--worn while supporting a main
Plan.SupportGear = { "Bubble Wand", "Diamond Mask", "Gummy Boots", "Hasty Guard", "Crimson Guard" }

const material_fields: { [string]: { string }? } = {
	Blueberry = { "Pine Tree Forest", "Bamboo Field", "Blue Flower Field" },
	Strawberry = { "Strawberry Field", "Rose Field", "Mushroom Field" },
	Pineapple = { "Pineapple Patch" },
	SunflowerSeed = { "Sunflower Field" },
	Coconut = { "Coconut Field" },
	Honeysuckle = { "Sunflower Field", "Blue Flower Field" },
	Stinger = { "Cactus Field", "Rose Field" },
}
Plan.MaterialFields = material_fields

--- Returns the first gear that isn't owned or already replaced by something better
function Plan.NextGear(owned: { [string]: boolean? }, skip: { [string]: boolean? }?): string?
	const best_rank: { [string]: number } = {}
	for i, item in gear do
		if item.Line and owned[item.Name] then
			best_rank[item.Line] = i
		end
	end

	for i, item in gear do
		const rank = if item.Line then best_rank[item.Line] else nil
		if not owned[item.Name] and not (skip and skip[item.Name]) and (not rank or rank < i) then
			return item.Name
		end
	end

	return nil
end

--- Works out everything missing for `cost`, going through blender recipes
function Plan.GetNeeds(cost: { PlanItem }, owned: { [string]: number? }, recipes: { [string]: PlanRecipe? }): PlanNeeds
	const left: { [string]: number } = {}
	for name, amount in owned do
		left[name] = amount or 0
	end

	const crafts: { PlanCraft } = {}
	const craft_index: { [string]: PlanCraft? } = {}
	const raw: { [string]: number } = {}

	const function need(name: string, amount: number, depth: number)
		const have = left[name] or 0
		const used = math.min(have, amount)
		left[name] = have - used

		const missing = math.ceil(amount - used)
		if missing <= 0 then
			return
		end

		const recipe = recipes[name]
		if not recipe or recipe.Locked or depth > 8 then
			raw[name] = (raw[name] or 0) + missing
			return
		end

		for _, ingredient in recipe.Ingredients do
			need(ingredient.Type, ingredient.Amount * missing, depth + 1)
		end

		const existing = craft_index[name]
		if existing then
			existing.Amount += missing
		else
			const craft: PlanCraft = { Type = name, Amount = missing }
			craft_index[name] = craft
			table.insert(crafts, craft)
		end
	end

	for _, item in cost do
		need(item.Type, item.Amount, 0)
	end

	return { Crafts = crafts, Raw = raw }
end

--- Returns the first craft that can be started with what is owned right now
function Plan.NextCraft(
	needs: PlanNeeds,
	owned: { [string]: number? },
	recipes: { [string]: PlanRecipe? },
	max_batch: number
): PlanCraft?
	for _, craft in needs.Crafts do
		const recipe = recipes[craft.Type]
		if not recipe then
			continue
		end

		local amount = math.min(craft.Amount, max_batch)
		for _, ingredient in recipe.Ingredients do
			amount = math.min(amount, (owned[ingredient.Type] or 0) // ingredient.Amount)
		end

		if amount >= 1 then
			return { Type = craft.Type, Amount = amount }
		end
	end

	return nil
end

const function can_buy_now(offer: PlanOffer): boolean
	return #offer.Needs.Crafts == 0 and next(offer.Needs.Raw) == nil
end
Plan.HasMaterials = can_buy_now

--- `gear` is every gear that can be worked towards, in order.
--- Returns what to save for and, when it differs, what can be bought without delaying it.
function Plan.ChoosePurchase(
	gear_offers: { PlanOffer },
	slot_offer: PlanOffer?,
	slots: number,
	honey: number
): (PlanOffer?, PlanOffer?)
	const first = gear_offers[1]
	if not first then
		return slot_offer, nil
	end

	--a slot helps everything, so it can cost a bit more than the gear it delays
	if slot_offer and slots < Plan.SLOTS_BEFORE_GEAR and slot_offer.Total <= first.Total * 1.5 then
		return slot_offer, nil
	end

	--honey that isn't needed shouldn't wait for a rare material
	const extra = honey - first.Total
	if slot_offer and slots < Plan.SLOTS_BEFORE_GEAR and extra >= slot_offer.Honey then
		return first, slot_offer
	end

	local all_gear = first.Total
	for i = 2, #gear_offers do
		const offer = gear_offers[i]
		all_gear += offer.Total

		if extra >= offer.Honey and can_buy_now(offer) then
			return first, offer
		end
	end

	--the last slots cost more than all the gear before them
	if slot_offer and honey - all_gear >= slot_offer.Honey then
		return first, slot_offer
	end

	return first, nil
end

--- Field that drops the biggest missing material, or nil when honey is what's missing
function Plan.GetMaterialField(offer: PlanOffer, honey: number, is_available: (string) -> boolean): (string?, string?)
	if honey < offer.Honey * 0.5 then
		return nil, nil
	end

	local best: string?
	local best_field: string?
	local best_amount = 0

	for name, amount in offer.Needs.Raw do
		const fields = material_fields[name]
		if not fields or amount <= best_amount then
			continue
		end

		for _, field in fields do
			if is_available(field) then
				best, best_field, best_amount = name, field, amount
				break
			end
		end
	end

	return best_field, best
end

export type PlanBee = {
	X: number,
	Y: number,
	Type: string,
	Level: number,
	Rarity: string,
	Gifted: boolean,
	--mutation groups
	Mutations: { [string]: boolean? },
	Beequip: boolean,
}

const RARITY_RANK: { [string]: number? } = { Common = 1, Rare = 2, Epic = 3, Legendary = 4, Mythic = 5, Event = 6 }

--a tadpole alt, every other slot becomes a tadpole
const quotas: { [string]: number? } = {
	Fuzzy = 6,
	Buoyant = 4,
	Shocked = 4,
	Bucko = 2,
	Hasty = 1,
	Stubborn = 1,
	Rage = 1,
	Ninja = 1,
	Festive = 1,
	--for the emboldening song and hyper pop combos
	Music = 1,
	Bumble = 1,
}
Plan.Quotas = quotas

--royal jelly needed on average for one exact bee, from the rates and pool sizes in the game files
const JELLY_ODDS: { [string]: number? } = {
	Rare = 0.7 / 9,
	Epic = 0.27 / 11,
	Legendary = 0.03 / 8,
}

const function count_types(bees: { PlanBee }): { [string]: number }
	const counts: { [string]: number } = {}
	for _, bee in bees do
		counts[bee.Type] = (counts[bee.Type] or 0) + 1
	end
	return counts
end

const function is_protected(bee: PlanBee): boolean
	return bee.Gifted or bee.Beequip or next(bee.Mutations) ~= nil or (RARITY_RANK[bee.Rarity] or 6) >= 5
end

--- Bees that can be replaced, worst first. Gifted, mythic, event, mutated and equipped bees are never returned,
--- and neither is the last bee of a type.
function Plan.GetSpareBees(bees: { PlanBee }): { PlanBee }
	const counts = count_types(bees)
	const sorted = table.clone(bees)

	table.sort(sorted, function(a: PlanBee, b: PlanBee)
		const rank_a, rank_b = RARITY_RANK[a.Rarity] or 6, RARITY_RANK[b.Rarity] or 6
		if rank_a ~= rank_b then
			return rank_a < rank_b
		elseif a.Level ~= b.Level then
			return a.Level < b.Level
		elseif a.Y ~= b.Y then
			return a.Y < b.Y
		end
		return a.X < b.X
	end)

	const spare: { PlanBee } = {}
	for _, bee in sorted do
		const keep = math.max(quotas[bee.Type] or 1, 1)
		if counts[bee.Type] > keep and not is_protected(bee) then
			counts[bee.Type] -= 1
			table.insert(spare, bee)
		end
	end

	return spare
end

--- Missing bees that royal jelly can realistically give and the jelly to have ready before rolling
function Plan.GetJellyTargets(bees: { PlanBee }, rarities: { [string]: string? }): ({ [string]: boolean? }, number)
	const counts = count_types(bees)
	const targets: { [string]: boolean? } = {}
	local odds = 0

	for name, amount in quotas do
		const chance = JELLY_ODDS[rarities[name] or ""]
		if chance and (counts[name] or 0) < (amount or 0) then
			targets[name] = true
			odds += chance
		end
	end

	return targets, if odds > 0 then math.ceil(1.5 / odds) else math.huge
end

--- First empty unlocked slot that touches a bee, slots unlock left to right and bottom to top
function Plan.GetEmptySlot(bees: { PlanBee }, unlocked: number): (number?, number?)
	const taken: { [number]: boolean? } = {}
	for _, bee in bees do
		taken[(bee.Y - 1) * 5 + bee.X] = true
	end

	for i = 1, math.min(unlocked, Plan.SLOTS_MAX) do
		const x, y = (i - 1) % 5 + 1, (i - 1) // 5 + 1
		if taken[i] then
			continue
		end

		if y == 1 or taken[i - 5] or taken[i + 5] then
			return x, y
		end
	end

	return nil, nil
end

export type PlanCombo = {
	read Name: string,
	read Mutation: string?,
	read Slots: { { read Type: string, read Gifted: boolean?, read DX: number, read DH: number } },
}

--offsets are in half rows, the same way the game measures combos
const combos: { PlanCombo } = {
	{
		Name = "Hyper Pop",
		Mutation = "Energy",
		Slots = {
			{ Type = "Tadpole", Gifted = true, DX = 0, DH = 0 },
			{ Type = "Stubborn", Gifted = true, DX = 0, DH = 2 },
			{ Type = "Music", Gifted = true, DX = 1, DH = -1 },
		},
	},
	{
		Name = "Emboldening Song",
		Slots = {
			{ Type = "Buoyant", DX = 0, DH = 0 },
			{ Type = "Bumble", DX = 0, DH = 2 },
			{ Type = "Music", DX = 1, DH = -1 },
		},
	},
}
Plan.Combos = combos

const function get_height(x: number, y: number): number
	return if x % 2 == 0 then y * 2 + 1 else y * 2
end

const function get_row(x: number, height: number): number?
	const row = (if x % 2 == 0 then height - 1 else height) / 2
	return if row % 1 == 0 then row else nil
end

export type PlanSwap = {
	Combo: string,
	FromX: number,
	FromY: number,
	ToX: number,
	ToY: number,
}

--- Next swap that brings a combo closer, combos earlier in the list keep their bees
function Plan.GetComboSwap(bees: { PlanBee }): PlanSwap?
	const grid: { [number]: PlanBee? } = {}
	for _, bee in bees do
		grid[bee.X * 100 + bee.Y] = bee
	end

	const used: { [PlanBee]: boolean? } = {}

	for _, combo in combos do
		const function fits(bee: PlanBee, slot: { read Type: string, read Gifted: boolean? }): boolean
			return bee.Type == slot.Type
				and not used[bee]
				and (not slot.Gifted or bee.Gifted)
				and (not combo.Mutation or bee.Mutations[combo.Mutation] == true)
		end

		--one bee per slot has to exist before anything is moved
		local possible = true
		for _, slot in combo.Slots do
			local found = false
			for _, bee in bees do
				if fits(bee, slot) then
					found = true
					break
				end
			end
			possible = possible and found
		end

		if not possible then
			continue
		end

		local best: { PlanBee }?
		local best_correct = -1

		for x = 1, 5 do
			for y = 1, 10 do
				const cells: { PlanBee } = {}
				local correct = 0

				for i, slot in combo.Slots do
					const cell_x = x + slot.DX
					const cell_y = get_row(cell_x, get_height(x, y) + slot.DH)
					const bee = if cell_y and cell_x <= 5 then grid[cell_x * 100 + cell_y] else nil

					if not bee or used[bee] then
						break
					end

					cells[i] = bee
					if fits(bee, slot) then
						correct += 1
					end
				end

				if #cells == #combo.Slots and correct > best_correct then
					best, best_correct = cells, correct
				end
			end
		end

		if not best then
			continue
		end

		for i, slot in combo.Slots do
			const cell = best[i]
			if fits(cell, slot) then
				used[cell] = true
				continue
			end

			for _, bee in bees do
				if fits(bee, slot) and table.find(best, bee) == nil then
					return { Combo = combo.Name, FromX = bee.X, FromY = bee.Y, ToX = cell.X, ToY = cell.Y }
				end
			end

			--the bee is already in the shape but in the wrong place
			for _, bee in best do
				if fits(bee, slot) then
					return { Combo = combo.Name, FromX = bee.X, FromY = bee.Y, ToX = cell.X, ToY = cell.Y }
				end
			end
		end
	end

	return nil
end

export type PlanStage = "Early" | "Mid" | "Late" | "Support"

--- `mode` is the setting, Auto starts supporting when the hive can do it
function Plan.GetStage(bees: { PlanBee }, mode: string, has_main: boolean): PlanStage
	const counts = count_types(bees)
	const count = #bees
	local levels = 0

	for _, bee in bees do
		levels += bee.Level
	end

	const average = if count > 0 then levels / count else 0
	const ready = count >= 45 and average >= 12 and (counts.Tadpole or 0) >= 7

	if has_main and (mode == "Support" or mode == "Auto" and ready) then
		return "Support"
	elseif count < 25 then
		return "Early"
	elseif count < 45 or average < 12 then
		return "Mid"
	end

	return "Late"
end

return Plan
