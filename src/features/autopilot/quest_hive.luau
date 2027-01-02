-- Bees and combos that open quests need. Bees are borrowed: something cheap to get back makes room for them, and once
-- the quest is done they're spare, so the plan rolls the old ones again.
const Types = require("@s/types")
const Remotes = require("@s/remotes")
const Quests = require("@s/features/quests")
const Plan = require("@s/features/autopilot/plan")
const Combos = require("@s/features/autopilot/quest_combos")
const Limits = require("@s/features/autopilot/limits")
const Report = require("@s/features/autopilot/report")

--the server needs a moment to notice a combo
const DISCOVER_TIME = 90
--a started combo is finished, even when the rest got a bit more expensive
const STARTED = 2
--a bee that is already part of another combo doesn't count, so another place can still work
const MAX_PLACES = 3
--more would start to cost honey
const MAX_BORROWED = 2

export type QuestStep = {
	Step: Types.PlanHiveStep,
	--all royal jelly until the quest has what it needs
	Cost: number,
	Name: string,
	Title: string,
}

type Attempt = { Built: number?, Place: string?, Mirrored: boolean?, Banned: { [string]: boolean? }, Tries: number }

const attempts: { [string]: Attempt? } = {}
const failed: { [string]: boolean? } = {}
const abilities: { [string]: { [string]: boolean? }? } = {}
local started: string?

const QuestHive = {
	--a combo for a quest is being built or has to stay
	Active = false,
	--quest and what it still lacks
	Stuck = {} :: { { Title: string, Why: string } },
}

const function has_ability(name: string, tag: string): boolean
	local known = abilities[name]
	if not known then
		known = Remotes.GetBeeAbilities(name)
		abilities[name] = known
	end
	return known ~= nil and known[tag] == true
end

const function is_discovered(data: Types.ClientStatCache, id: string): boolean
	const list = if data.HiveCombos then data.HiveCombos.Discovered else nil
	return list ~= nil and table.find(list, id) ~= nil
end

const function hold(combo: Plan.PlanCombo)
	const counts: { [string]: number } = {}
	for _, slot in combo.Slots do
		counts[slot.Type] = (counts[slot.Type] or 0) + 1
	end
	for name, amount in counts do
		Plan.QuestBees[name] = math.max(Plan.QuestBees[name] or 0, amount)
	end
end

const function get_shape(id: string): Plan.PlanCombo?
	const combo = Combos.List[id]
	const attempt = attempts[id]
	return if combo and attempt and attempt.Mirrored then Combos.Mirror(combo) else combo
end

--- It's built, so the quest should count it any moment
const function wait_for(id: string, name: string, place: string)
	const attempt: Attempt = attempts[id] or { Banned = {}, Tries = 0 }
	attempts[id] = attempt

	if not attempt.Built or attempt.Place ~= place then
		attempt.Built, attempt.Place = os.clock(), place
	elseif os.clock() - attempt.Built > DISCOVER_TIME then
		attempt.Built = nil
		attempt.Banned[place] = true
		attempt.Tries += 1
		if attempt.Tries < MAX_PLACES then
			return
		elseif not attempt.Mirrored then
			attempt.Mirrored, attempt.Tries = true, 0
			table.clear(attempt.Banned)
		else
			failed[id] = true
			Report.Event("Built", name, "in a few places, but the game didn't count it")
		end
	end
end

--- The next thing to do in the hive for a quest. `limit` is how much royal jelly one quest may cost.
function QuestHive.Next(
	bees: { Plan.PlanBee },
	data: Types.ClientStatCache,
	rarities: { [string]: string? },
	limit: number
): QuestStep?
	table.clear(Plan.QuestBees)
	table.clear(QuestHive.Stuck)
	QuestHive.Active = false
	Quests.Refresh()

	const counts: { [string]: number } = {}
	for _, bee in bees do
		counts[bee.Type] = (counts[bee.Type] or 0) + 1
	end
	const swappers = Limits.GetEggs(data)["Slot-Swapper"] or 0

	const function stuck(quest: Types.QuestData, why: string)
		table.insert(QuestHive.Stuck, { Title = quest.Title, Why = why })
	end

	local best: QuestStep?
	local best_id: string?
	local waiting: Plan.PlanCombo?

	const function try(quest: Types.QuestData, id: string, keep: boolean): (boolean, number?)
		const combo = if failed[id] then nil else get_shape(id)
		if not combo then
			return false, nil
		end

		const attempt = attempts[id]
		const banned = if attempt and not keep then attempt.Banned else nil
		const step, cost, place = Plan.GetComboStep(bees, combo, rarities, swappers, banned)
		if not cost then
			return false, nil
		elseif not step then
			waiting = waiting or combo
			if not keep then
				wait_for(id, combo.Name, place or "")
			end
			return true, 0
		elseif cost > limit * (if started == id then STARTED else 1) then
			return false, cost
		end

		if not best or cost < best.Cost then
			best, best_id = { Step = step, Cost = cost, Name = combo.Name, Title = quest.Title }, id
		end
		return true, cost
	end

	const function try_all(kind: string)
		for _, quest in Quests.State.Extras do
			const extra = quest.Extra
			if not extra or extra.Kind ~= kind then
				continue
			end

			const id = extra.Combo
			local ok, cost = false, nil :: number?
			if id then
				ok, cost = try(quest, id, kind == "Lobs")
			else
				for other in Combos.List do
					if not is_discovered(data, other) then
						const fits, price = try(quest, other, false)
						ok = ok or fits
						cost = math.min(cost or math.huge, price or math.huge)
					end
				end
			end

			if not ok and kind == "Combo" then
				const known = if id then Combos.List[id] else nil
				const name = if known then known.Name else "a hive combo"
				stuck(
					quest,
					if cost and cost < math.huge
						then `{name} costs about {math.ceil(cost)} royal jelly, that's too much for now`
						else `{name} can't be built with this hive`
				)
			end
		end
	end

	try_all("Combo")
	if not best and not waiting then
		try_all("Lobs")
	end

	if waiting then
		--nothing else is moved until the game counted this one
		QuestHive.Active = true
		hold(waiting)
		best, best_id = nil, nil
	elseif best and best_id then
		QuestHive.Active = true
		const combo = get_shape(best_id)
		if combo then
			hold(combo)
		end
		started = best_id
	else
		started = nil
	end

	local borrowed = 0
	for _, quest in Quests.State.Extras do
		const extra = quest.Extra
		const names: { string } = {}
		if extra and extra.Kind == "Bee" and extra.Bee then
			table.insert(names, extra.Bee)
		elseif extra and extra.Kind == "Tokens" and extra.Tag then
			for name in rarities do
				if has_ability(name, extra.Tag) then
					table.insert(names, name)
				end
			end
			table.sort(names)
		end
		if #names == 0 or borrowed >= MAX_BORROWED then
			continue
		end

		const needed = if extra and extra.Kind == "Bee" and quest.Amount and quest.Amount <= 5 then quest.Amount else 1
		local owned = 0
		local last: string?
		for _, name in names do
			owned += counts[name] or 0
			last = if counts[name] then name else last
		end

		if owned >= needed then
			if last and owned == needed then
				Plan.QuestBees[last] = math.max(Plan.QuestBees[last] or 0, needed)
			end
			continue
		end

		borrowed += 1
		const step, cost = Plan.GetBorrowStep(bees, names, rarities, Plan.QuestBees)
		if step and cost and step.Type and cost <= limit then
			Plan.QuestBees[step.Type] = math.max(Plan.QuestBees[step.Type] or 0, needed)
			const borrow: QuestStep = { Step = step, Cost = cost, Name = `a {step.Type} Bee`, Title = quest.Title }
			best = best or borrow
		elseif extra and extra.Kind == "Bee" then
			stuck(quest, `a {names[1]} Bee costs too much royal jelly for now`)
		end
	end

	return best
end

function QuestHive.Reset()
	table.clear(attempts)
	table.clear(failed)
	started = nil
end

return QuestHive
