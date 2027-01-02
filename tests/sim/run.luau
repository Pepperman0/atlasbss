--!nocheck
-- Plays whole accounts with the real autopilot code:  lune run tests/sim/run.luau "Tad Alt" [seeds] [days]
-- Honey, drops and quests are averages per step, so it shows order, blockades and mistakes. It doesn't predict real days.
local process = require("@lune/process")
local serde = require("@lune/serde")
local Numbers = require("./numbers")
local NewWorld = require("./world")

local Run = {}
local DAY = 86400

local function play(options)
	local world = NewWorld(options)
	local account, config = world.Account, world.Config.Values
	local Scheduler = world.Scheduler
	local clock = Scheduler.Clock
	local start = clock()
	local target_name = config.autopilot_target
	world.Files["atlas/_autopilot_started_1234567.txt"] = target_name

	local result = { Times = {}, Problems = world.Problems, Errors = world.Errors, Count = world.Count, Rates = {} }
	local function days()
		return (clock() - start) / DAY
	end
	function world.Event(name)
		result.Times[name] = result.Times[name] or days()
	end

	local storage = world.Game.Env.game.ReplicatedStorage
	local StatTools = world.Game.Require(storage.StatTools)
	local OsTime = world.Game.Require(storage.OsTime)
	account.PlaytimeAtLoad, account.LoadTime = 0, OsTime()
	account.DiscGiftTypes = {}
	account.Totals.EggsBySource = {}
	account.Totals.SharedJellyBeans = 0
	function world.Playtime()
		return StatTools.GetTotalPlaytime(account, true)
	end
	function world.Discover(name, gifted)
		if not table.find(account.DiscoveredBees, name) then
			table.insert(account.DiscoveredBees, name)
		end
		if gifted then
			StatTools.AddDiscoveredGiftedType(account, name)
		end
	end
	if options.Setup then
		options.Setup(world)
	end

	-- honey

	local BeeTypes = world.BeeTypes
	local function read_gear(names, color)
		local add, times, capacity, space, convert = 0, 1, 0, 1, 0
		for _, name in names do
			local info = world.GetInfo(world.Accessories, name)
			for _, buff in if info then info.Buff or {} else {} do
				local params = buff.Params or {}
				local value = if type(buff.Value) == "table" then buff.Value[1] else buff.Value
				if params.Color and params.Color ~= color or params.Tag or type(value) ~= "number" then
					continue
				end
				if buff.Type == "PollenBonus" then
					if buff.Op == "Mul" then
						times *= value
					else
						add += value
					end
				elseif buff.Type == "ContainerSpace" then
					capacity += value
				elseif buff.Type == "ContainerSpaceMultiplier" then
					space *= value
				elseif buff.Type == "HoneyConversionRate" or buff.Type == "BaseProductionRate" then
					convert += if buff.Op == "Mul" then value - 1 else 0
				end
			end
			local bag = world.GetInfo(world.Backpacks, name)
			capacity += if bag then bag.Capacity or 0 else 0
		end
		return add, times, capacity, space, convert
	end
	local function read_tool(name)
		local info = world.GetInfo(world.Collectors, name)
		if not info then
			return 1
		end
		local amount, patches, seconds =
			string.match(info.Description or "", "(%d+) pollen from (%d+) patch%a* in ([%d%.]+)s")
		return if amount then tonumber(amount) * tonumber(patches) / tonumber(seconds) else 2
	end
	--- Honey an hour without abilities and buffs
	local function raw_rate(bees, gear, tool, color)
		local gather, convert = 0, 0
		for _, bee in bees do
			local stats = BeeTypes.GetLvlSummary(bee.Type, bee.Level, bee.Gifted)
			local own = BeeTypes:Get(bee.Type).ColorType
			gather += stats.GatherPerSecond * (if own == color then 1.5 else 1)
			convert += stats.ConversionPerSecond
		end
		local add, times, capacity, space, faster = read_gear(gear, color)
		gather = (gather + tool) * (1 + add) * times
		capacity = math.max(200, capacity) * space
		convert = math.max(convert * (1 + faster), 1)
		return gather, capacity, convert
	end
	local function honey_rate(gather, capacity, convert, boost)
		gather, convert = gather * boost, convert * boost
		return capacity / (capacity / gather + 25 + capacity / convert) * 3600
	end
	--- What abilities and buffs add, so that the real alt makes what it really makes
	local function find_boost(gather, capacity, convert, rate)
		local low, high = 0, 30
		for _ = 1, 60 do
			local middle = (low + high) / 2
			if honey_rate(gather, capacity * 1.5, convert, math.exp(middle)) < rate then
				low = middle
			else
				high = middle
			end
		end
		return low
	end
	local alt = Numbers.Alt
	local alt_bees = {}
	for name, amount in alt.Bees do
		for _ = 1, amount do
			table.insert(alt_bees, { Type = name, Level = alt.Level, Gifted = false })
		end
	end
	local gather, capacity, convert = raw_rate(alt_bees, alt.Gear, read_tool("Porcelain Dipper"), "Blue")
	local alt_boost = find_boost(gather, capacity, convert, alt.Rate)
	--the bag of a late account grows with the same things
	local main_factor = math.log(Numbers.Main.Rate / alt.Rate)

	local function get_bees()
		local bees, total, mythics = {}, 0, 0
		for _, column in account.Honeycomb do
			for _, bee in column do
				if bee.Type then
					table.insert(bees, { Type = bee.Type, Level = bee.Lvl, Gifted = #bee.Traits > 0 })
					total += bee.Lvl
					mythics += if BeeTypes:Get(bee.Type).Rarity == "Mythic" then 1 else 0
				end
			end
		end
		return bees, if #bees > 0 then total / #bees else 0, mythics
	end
	local function get_gear()
		local names = {}
		local worn = {}
		for _, name in account.Accessories do
			local info = world.GetInfo(world.Accessories, name)
			local slot = if info then info.Slot else "Bag"
			--what costs more counts as the better one
			local cost = if info then tonumber(info.Cost) or 0 else 0
			if slot and (not worn[slot] or cost > worn[slot].Cost) then
				worn[slot] = { Name = name, Cost = cost }
			end
		end
		for _, item in worn do
			table.insert(names, item.Name)
		end
		local tool, best = "Scooper", 0
		for _, name in account.Collectors do
			local power = read_tool(name)
			if power > best then
				tool, best = name, power
			end
		end
		return names, best, tool
	end
	local function get_color(bees)
		local counts = { Blue = 0, Red = 0, White = 0 }
		for _, bee in bees do
			local color = BeeTypes:Get(bee.Type).ColorType
			counts[if counts[color] then color else "White"] += 1
		end
		return if counts.Red > counts.Blue
			then "Red"
			elseif counts.White > counts.Blue * 2 and #bees > 30 then "White"
			else "Blue"
	end
	local function get_rate(field)
		local bees, level, mythics = get_bees()
		if #bees == 0 then
			return 2000, level, mythics, #bees
		end
		local gear, tool = get_gear()
		local color = get_color(bees)
		local g, c, v = raw_rate(bees, gear, tool, color)
		local early = math.min(1, 0.5 * #bees / 39 + 0.5 * level / alt.Level)
		local late = 0.5 * math.clamp((level - alt.Level) / (Numbers.Main.Level - alt.Level), 0, 1.3)
			+ 0.5 * math.clamp(mythics / Numbers.Main.Mythics, 0, 1.2)
		local star = ({ [0] = 1, 1.25, 1.5, 1.75, 2, 2.5 })[world.Star or 0] / 1.5
		local boost = math.exp(alt_boost * early)
		local rate = honey_rate(g, c * 1.5 * star, v, boost) * math.exp(main_factor * 0.8 * late)
		local share = if color == "Blue"
			then (Numbers.Fields[field] or {}).Share or 0.2
			else Numbers.OwnColor[color][field] or 0.2
		return rate * share, level, mythics, #bees
	end
	result.GetRate = get_rate
	if options.OnlyRate then
		return result, world, get_rate("Pine Tree Forest")
	end

	-- amulets

	local Remotes = world.Load("@s/remotes")
	Remotes.IsMobReady = function()
		return false
	end
	local popup = world.Player.PlayerGui.ScreenGui.RewardsPopUp
	popup.Visible = false
	local Targets = world.Load("@s/features/autopilot/targets")
	local PASSIVES = { "Guiding Star", "Pop Star", "Star Shower", "Gummy Star", "Scorching Star", "Star Saw" }
	Remotes.Button = function(_, text, _, toy)
		if text then
			return "Use", nil
		end
		if toy.Name == "Moon Amulet Generator" then
			if (account.Eggs.MoonCharm or 0) >= 100 then
				account.Eggs.MoonCharm -= 100
				account.Totals.ToyUses[toy.Name] = (account.Totals.ToyUses[toy.Name] or 0) + 1
				if not world.Moon then
					world.Moon = true
					table.insert(account.Amulets, { Type = "Moon Amulet" })
				end
				popup.Visible = true
			end
			return
		end
		local tier_name = string.match(toy.Name, "^(%a+) Star Amulet Generator")
		local info = Numbers.StarAmulets[tier_name or ""]
		if not info or account.Honey < info.Honey or #account.DiscGiftTypes < info.Types then
			return
		end
		account.Honey -= info.Honey
		world.Spent["Star Amulets"] = (world.Spent["Star Amulets"] or 0) + info.Honey
		world.Sync()
		account.Totals.ToyUses[toy.Name] = (account.Totals.ToyUses[toy.Name] or 0) + 1
		world.AddCount(`{tier_name} star amulets`)
		local tier = table.find({ "Bronze", "Silver", "Gold", "Diamond", "Supreme" }, tier_name)
		local passive = if tier == 5
			then PASSIVES[math.random(#PASSIVES)]
			elseif tier == 4 and math.random() < 0.01 then PASSIVES[if math.random() < 0.5 then 1 else 3]
			else nil
		local wanted = Targets.GetActive(config.autopilot_target).Passives[1]
		if tier > (world.Star or 0) and world.Passive ~= wanted or passive == wanted then
			world.Star, world.Passive = tier, passive
			for i = #account.Amulets, 1, -1 do
				if string.find(account.Amulets[i].Type, "Star Amulet") then
					table.remove(account.Amulets, i)
				end
			end
			table.insert(account.Amulets, { Type = `{tier_name} Star Amulet`, Passives = { passive } })
			world.Event(`{tier_name} Star Amulet`)
			if passive == wanted then
				world.Event(`passive {passive}`)
			end
		end
		popup.Visible = true
	end

	-- autopilot

	local Autopilot = world.Load("@s/features/autopilot")
	local Plan = world.Load("@s/features/autopilot/plan")
	local Limits = world.Load("@s/features/autopilot/limits")
	world.KeptHoney = Limits.GetKeptHoney()
	world.Load("@s/movement/field").Load()
	world.Load("@s/tasks/main/progression")
	world.Load("@s/tasks/main/autopilot_hive")
	world.Load("@s/tasks/main/hive")
	world.IsProtected = function(x, y, bee)
		local types = config.autopilot_lock_types
		return types and types[bee.Type]
			or string.find(` {config.autopilot_lock_slots} `, ` {x},{y} `, 1, true) ~= nil
			or config.autopilot_leave["Changing Bees"]
	end
	local function resume_loops()
		local thread = world.Loops.autopilot_rates
		if thread and coroutine.status(thread) == "suspended" then
			world.Loop = thread
			local ok, err = coroutine.resume(thread)
			world.Loop = nil
			if not ok then
				world.Problems[`error: {err}`] = 1
			end
		end
	end

	local base_step = options.Step or 1200
	local limit = options.Days or 120
	local last_change, last_state = 0, ""
	local hours_bag = {}
	local milestones = { 10, 20, 25, 35, 40, 45, 47, 50 }
	local levels = { 5, 8, 10, 12, 15, 18, 20 }
	local spirit = 0
	local next_rejoin = options.Rejoin or math.huge

	while days() < limit do
		--- what the player's character would do in between
		for _ = 1, 25 do
			local busy = false
			for _, name in { "hive", "autopilot_hive", "progression" } do
				local ok, done = pcall(world.Tasks[name], {})
				if not ok then
					world.Problems[`error in {name}: {done}`] = (world.Problems[`error in {name}: {done}`] or 0) + 1
				elseif done == false then
					busy = true
				end
				popup.Visible = false
			end
			if not busy then
				break
			end
		end

		local field = Autopilot.State.Field or "Sunflower Field"
		local rate, level, mythics, bees = get_rate(field)
		world.State.FarmingFieldName = field
		--the first days are full of purchases
		local step = if days() < 3 then 300 else base_step
		local hours = step / 3600
		account.Honey += rate * hours
		account.Totals.Honey += rate * hours
		world.Sync()
		Scheduler.Skip(step)
		result.Fields = result.Fields or {}
		if options.Debug and math.random() < 0.01 then
			local Rates = world.Load("@s/features/autopilot/rates")
			local known = {}
			for _, name in
				{ "Pine Tree Forest", "Bamboo Field", "Strawberry Field", "Sunflower Field", "Pineapple Patch" }
			do
				table.insert(known, string.format("%s %.3g", name, Rates.GetHoney(name) or -1))
			end
			print(
				string.format(
					"  day %.1f %s for %s, income %.3g, real %.3g | %s",
					days(),
					field,
					tostring(Autopilot.State.FieldFor),
					Rates.GetIncome() or 0,
					rate,
					table.concat(known, ", ")
				)
			)
		end
		result.Fields[field] = (result.Fields[field] or 0) + hours
		local part = math.min(1, bees / 35)
		local function give(name, amount)
			hours_bag[name] = (hours_bag[name] or 0) + amount
			local whole = math.floor(hours_bag[name])
			if whole > 0 then
				hours_bag[name] -= whole
				account.Eggs[name] = (account.Eggs[name] or 0) + whole
			end
		end
		for name, amount in (Numbers.Fields[field] or { Drops = {} }).Drops do
			give(name, amount * hours)
		end
		for name, amount in Numbers.Side do
			give(name, amount * hours * part)
		end
		if Autopilot.State.PlanterItem and bees >= 10 then
			give(Autopilot.State.PlanterItem, Numbers.PlanterItems * hours / 24)
		end
		for _, nectar in { "Comforting", "Motivating", "Satisfying", "Refreshing", "Invigorating" } do
			local tile = world.Tiles[`{nectar} Nectar`] or { TimerDur = 0, TimerStart = 0, Combo = 1 }
			world.Tiles[`{nectar} Nectar`] = tile
			tile.TimerDur = math.min(24 * 3600, tile.TimerDur + Numbers.NectarHours * hours / 24 * 3600)
		end
		if Numbers.Petals[spirit + 1] and days() > Numbers.Petals[spirit + 1] and bees >= 35 then
			spirit += 1
			account.Eggs.SpiritPetal = (account.Eggs.SpiritPetal or 0) + 1
		end
		for i, day in Numbers.BadgeDays do
			if days() >= day and (world.Badge or 0) < i then
				world.Badge = i
				for _, name in Numbers.Badges do
					account.Badges[name] = i
				end
			end
		end
		local target = Autopilot.GetTarget()
		for pool, amount in Numbers.OtherQuests do
			amount = if target.QuestPool == pool then Numbers.NeededQuests[pool] else amount
			hours_bag[pool] = (hours_bag[pool] or 0) + (if bees >= 15 then amount * hours else 0)
			account.Totals.QuestPoolCounts[pool] = math.floor(hours_bag[pool])
		end
		resume_loops()

		--- milestones and mistakes
		if account.Honey < 0 then
			world.Problems["honey went below zero"] = 1
		end
		for _, amount in milestones do
			if bees >= amount then
				world.Event(`{amount} bees`)
			end
		end
		for _, amount in levels do
			if bees >= 25 and level >= amount then
				world.Event(`level {amount}`)
			end
		end
		if Autopilot.State.CanSwitch then
			world.Event("could switch")
		end
		if target.Via == nil and Targets.Get(config.autopilot_target).Via == nil then
			-- nothing to switch
		elseif target.Via then
			world.Event("the switch")
			world.MythicsAllowed = true
		end
		local day = math.floor(days())
		if not result.Rates[day] then
			result.Rates[day] = {
				Rate = rate,
				Bees = bees,
				Level = level,
				Mythics = mythics,
				Goal = Autopilot.State.Goal and Autopilot.State.Goal.Name or (if Autopilot.State.Rolling
					then "rolling"
					elseif Autopilot.State.Discovering then "gifted types"
					else "none"),
				Honey = account.Honey,
				Field = field,
				Phase = Plan.GetPhase(),
			}
		end
		local state =
			`{bees} {math.floor(level * bees)} {mythics} {#account.Accessories} {#account.Collectors} {#account.DiscGiftTypes} {world.Star}`
		if state ~= last_state then
			last_state, last_change = state, days()
		end
		if bees >= 25 then
			--honey that lies around for more than a day of income
			result.Idle = (result.Idle or 0) + (if account.Honey > rate * 24 then hours else 0)
		end
		result.LongestPause = math.max(result.LongestPause or 0, days() - last_change)
		if result.LongestPause == days() - last_change and days() - last_change > 1 then
			local queue = {}
			for i = 1, math.min(6, #Autopilot.State.Queue) do
				local offer = Autopilot.State.Queue[i]
				table.insert(
					queue,
					string.format(
						"%s %.3g%s",
						offer.Name,
						offer.Total,
						if Plan.HasMaterials(offer) then "" else " (materials)"
					)
				)
			end
			result.PauseQueue = string.format("bank %.3g, %s", account.Honey, table.concat(queue, ", "))
			result.PausedAt = `day {math.floor(last_change)}, {result.Rates[day].Goal}`
		end
		if Autopilot.State.Ready then
			world.Event("finished")
			break
		end
		if days() >= next_rejoin then
			break
		end
	end
	local _, level, mythics, bees = get_rate("Pine Tree Forest")
	result.End = {
		Days = days(),
		Bees = bees,
		Level = level,
		Mythics = mythics,
		Left = Autopilot.State.Left,
		Quests = account.Totals.QuestPoolCounts,
	}
	result.Spent = world.Spent
	result.Walked = (world.Walked or 0) / 3600
	local goal = Autopilot.State.Goal
	result.Goal = if goal then goal.Name else "none"
	result.Missing = {}
	if goal then
		for name, amount in goal.Needs.Raw do
			table.insert(result.Missing, `{name} {amount}`)
		end
		for _, craft in goal.Needs.Crafts do
			table.insert(result.Missing, `{craft.Type} (craft) {craft.Amount}`)
		end
	end
	return result, world
end
Run.Play = play

local name = process.args[1]
if
	name
	and table.find(
		{ "Blue Main", "Tad Alt", "Fuzzy Alt", "Guiding Alt", "Tide Account", "Red Main", "White Main" },
		name
	)
then
	local seeds, limit = tonumber(process.args[2]) or 1, tonumber(process.args[3]) or 60
	if process.args[4] == "json" then
		--one line for one seed, tests/sim/batch.py runs many of them
		local settings = { autopilot_target = name, autopilot_convert = true }
		for i = 5, #process.args do
			local key, value = string.match(process.args[i], "^([%w_]+)=(.*)$")
			settings[key] = value
		end
		local ok, result = pcall(play, { Seed = seeds, Days = limit, Settings = settings })
		if not ok then
			print(serde.encode("json", { Target = name, Seed = seeds, Crash = tostring(result) }))
			process.exit(0)
		end
		local rates = {}
		for day, info in result.Rates do
			rates[tostring(day)] = { info.Rate, info.Honey, info.Level, info.Mythics }
		end
		print(serde.encode("json", {
			Target = name,
			Seed = seeds,
			Times = result.Times,
			Problems = result.Problems,
			Errors = result.Errors,
			End = result.End,
			Goals = result.Goals,
			Fields = result.Fields,
			Spent = result.Spent,
			Count = result.Count,
			Pause = result.LongestPause,
			PausedAt = result.PausedAt,
			Idle = result.Idle,
			Rates = rates,
			Goal = result.Goal,
			Missing = result.Missing,
		}))
		process.exit(0)
	end
	for seed = 1, seeds do
		local began = os.clock()
		local result = play({
			Seed = seed,
			Days = limit,
			Settings = { autopilot_target = name, autopilot_convert = true },
			Debug = process.args[4] == "debug",
		})
		print(
			string.format(
				"%s seed %i: day %.1f, %i bees, level %.1f, %i mythic, %.3g honey left, %.0fs real",
				name,
				seed,
				result.End.Days,
				result.End.Bees,
				result.End.Level,
				result.End.Mythics,
				result.End.Left or 0,
				os.clock() - began
			)
		)
		local times = {}
		for event, day in result.Times do
			table.insert(times, { event, day })
		end
		table.sort(times, function(a, b)
			return a[2] < b[2]
		end)
		local parts = {}
		for _, item in times do
			table.insert(parts, string.format("%s %.1f", item[1], item[2]))
		end
		print("  " .. table.concat(parts, ", "))
		for _, kind in { "Problems", "Errors" } do
			for text, amount in result[kind] do
				print(`  {kind}: {text} x{amount}`)
			end
		end
		print(
			string.format(
				"  longest pause %.1f days (%s), now: %s, missing %s",
				result.LongestPause or 0,
				result.PausedAt or "-",
				result.Goal,
				table.concat(result.Missing, ", ")
			)
		)
		local farmed = {}
		for field, hours in result.Fields do
			if hours > result.End.Days * 0.5 then
				table.insert(farmed, string.format("%s %.0f%%", field, hours / result.End.Days / 24 * 100))
			end
		end
		print(
			string.format(
				"  more than a day of honey unused: %.0f%% of the time, fields: %s",
				(result.Idle or 0) / 24 / result.End.Days * 100,
				table.concat(farmed, ", ")
			)
		)
		print("  queue at the end of that pause: " .. (result.PauseQueue or "-"))
		if process.args[4] == "days" then
			for day = 0, limit, math.max(1, limit // 20) do
				local r = result.Rates[day]
				if r then
					print(
						string.format(
							"  day %3i %.3g/h bank %.3g, %i bees L%.1f %i mythic, %s, %s, %s",
							day,
							r.Rate,
							r.Honey,
							r.Bees,
							r.Level,
							r.Mythics,
							r.Phase,
							r.Goal,
							r.Field
						)
					)
				end
			end
			local spent = {}
			for item, honey in result.Spent do
				table.insert(spent, string.format("%s %.3g", item, honey))
			end
			table.sort(spent)
			print("  spent: " .. table.concat(spent, ", "))
		end
	end
end
return Run
