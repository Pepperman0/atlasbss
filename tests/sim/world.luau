--!nocheck
-- The game for tests/sim/run.luau. The real autopilot files make every decision. Prices, requirements, egg odds, recipes,
-- bee stats and gear stats come from the game's own code in bss/. Everything that only exists on the server is in
-- numbers.luau with its source.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local Instances = require("../fake_game/instance")
local Scheduler = require("../fake_game/scheduler")
local NewGame = require("../fake_game")
local Numbers = require("./numbers")

local sources = {}
local function read(name)
	if not sources[name] then
		local path = `src/{name}`
		sources[name] = fs.readFile(if fs.isFile(`{path}.luau`) then `{path}.luau` else `{path}/init.luau`)
	end
	return sources[name]
end

return function(options)
	math.randomseed(options.Seed)
	local world = { Log = {}, Problems = {}, Count = {}, Spent = {}, Errors = {} }
	local server = {}
	local files = options.Files or {}
	local Game = NewGame({
		Files = files,
		Bees = options.Bees or 0,
		Level = options.Level or 1,
		Honey = options.Honey or 0,
		Server = server,
	})
	local account, env = Game.Account, Game.Env
	local game = Instances.Game
	local workspace, storage = game.Workspace, game.ReplicatedStorage
	local player = game.Players.LocalPlayer
	world.Account, world.Files = account, files

	local function problem(text)
		world.Problems[text] = (world.Problems[text] or 0) + 1
	end
	local function count(name, amount)
		world.Count[name] = (world.Count[name] or 0) + (amount or 1)
	end
	world.AddCount = count

	-- values that the sourcemap doesn't have

	local function set_value(parent, class, name, value)
		local child = parent:FindFirstChild(name)
		if not child then
			child = Instances.New(class)
			child.Name = name
			child.Parent = parent
		end
		child.Value = value
	end
	local BeeTypes = Game.Require(storage.BeeTypes)
	local EggTypes = Game.Require(storage.EggTypes)
	local Accessories = Game.Require(storage.Accessories)
	local Collectors = Game.Require(storage.Collectors)
	local Backpacks = Game.Require(storage.Backpacks)
	local ItemPackages = Game.Require(storage.ItemPackages)
	local BeeStats = Game.Require(storage.BeeStats)
	local Recipes = Game.Require(storage.BlenderRecipes)
	local BuffTile = Game.Require(storage.Gui.TileDisplay.BuffTile)
	local tiles = {}
	BuffTile.RegisterListeners({ TilesByTag = tiles }, { TilesByTag = {} })
	Game.Require(storage.ClientStatCache):Update()

	--- Gear by its name, the three modules want different calls
	local function get_info(module, name)
		if module.GetStat and not module.Get then
			local ok, capacity = pcall(module.GetStat, name, "Capacity")
			return if ok and capacity then { Capacity = capacity } else nil
		end
		for _, call in { "Get", "GetType", "GetStats" } do
			if module[call] then
				local ok, info = pcall(module[call], module, name)
				if ok and type(info) == "table" and info ~= module then
					return info
				end
				ok, info = pcall(module[call], name)
				if ok and type(info) == "table" then
					return info
				end
			end
		end
		return nil
	end
	world.GetInfo = get_info

	for _, shop in workspace.Shops:GetChildren() do
		local items = shop:FindFirstChild("Items")
		local pointer = shop:FindFirstChild("Floor")
		if not pointer or pointer:IsA("ObjectValue") and not pointer.Value then
			local floor = Instances.New("Part")
			floor.Position = roblox.Vector3.new(1, 1, 1)
			floor.Name = "Floor"
			if pointer then
				pointer.Value = floor
			end
			floor.Parent = shop
		end
		for _, item in if items and not shop:FindFirstChild("PlaceType") then items:GetChildren() else {} do
			local name = string.gsub(item.Name, " x%d+$", "")
			local egg = Numbers.ShopItems[name] or (string.gsub(name, " ", ""))
			local category, kind = nil, name
			if name == "Hive Slot" then
				category, kind = "HiveSlot", "HiveSlot"
			elseif get_info(Accessories, name) then
				category = "Accessory"
			elseif get_info(Collectors, name) then
				category = "Collector"
			elseif get_info(Backpacks, name) then
				category = "Backpack"
			elseif EggTypes.Get(egg) then
				category, kind = "Eggs", egg
			end
			if category then
				set_value(item, "StringValue", "ItemCategory", category)
				set_value(item, "StringValue", "ItemType", kind)
				if category == "Eggs" or category == "HiveSlot" then
					set_value(item, "IntValue", "ItemAmount", 1)
				end
			end
		end
	end
	for name, star in Numbers.StarAmulets do
		local toy = workspace.Toys[`{name} Star Amulet Generator`]
		set_value(toy, "NumberValue", "CostAmount", star.Honey)
		set_value(toy, "IntValue", "GiftedReq", star.Types)
		set_value(toy, "StringValue", "CostCategory", "Honey")
	end
	for name, field in Numbers.Fields do
		local zone = workspace.FlowerZones:FindFirstChild(name)
		if zone then
			set_value(zone, "StringValue", "ColorGroup", if field.Color == "White" then "" else field.Color)
			zone.ColorGroup.Value = field.Color
		end
	end
	set_value(game.ReplicatedFirst, "BoolValue", "IsBeesmas", options.Beesmas == true)

	-- the server

	local honey_value = player.CoreStats.Honey
	local function sync()
		honey_value.Value = account.Honey
	end
	world.Sync = sync
	local function kept_honey()
		return world.KeptHoney or 0
	end

	server.ItemPackageEvent = function(action, pack)
		if action == "Equip" then
			return true
		end
		pack = table.clone(pack)
		if pack.Category == "Backpack" or pack.Category == "Collector" or pack.Category == "Accessory" then
			if ItemPackages.PlayerHas(pack, account) then
				problem(`bought {pack.Type} twice`)
			end
			pack.Amount = nil
		end
		local reqs = ItemPackages.PurchaseRequirements and ItemPackages.PurchaseRequirements(pack, account)
		if type(reqs) == "table" and not Game.Require(storage.StatTools).CheckReqs(account, reqs) then
			problem(`tried to buy {pack.Type} without its requirements`)
			return false
		end
		pack.Mute = true
		local before = account.Honey
		local ok = ItemPackages.Purchase(pack, account)
		if ok then
			local name = pack.Type or "Hive Slot"
			count(`bought {name}`, pack.Amount or 1)
			world.Spent[name] = (world.Spent[name] or 0) + before - account.Honey
			if before > account.Honey then
				world.LowestHoney = math.min(world.LowestHoney or math.huge, account.Honey)
			end
			if account.Honey < 0 then
				problem("honey went below zero")
			elseif account.Honey < kept_honey() - 1 then
				problem(`{name} used honey that has to stay`)
			end
			if pack.Category ~= "Eggs" then
				world.Event(`{name}`)
			end
		end
		sync()
		return ok == true
	end

	local pools = {}
	for name, bee in BeeTypes:GetTypes() do
		if not bee.Hidden then
			pools[bee.Rarity] = pools[bee.Rarity] or {}
			table.insert(pools[bee.Rarity], name)
		end
	end
	for _, pool in pools do
		table.sort(pool)
	end
	local function has_gifted(name)
		return account.DiscoveredBees[name] and account.DiscoveredBees[name].Gifted
	end
	local function discover(bee)
		local gifted = table.find(bee.Traits, "Gifted") ~= nil
		if gifted and not world.Gifted[bee.Type] then
			world.Gifted[bee.Type] = true
			world.GiftedTypes += 1
		end
		if not world.Types[bee.Type] then
			world.Types[bee.Type] = true
			if BeeTypes:Get(bee.Type).Rarity == "Mythic" then
				world.Event("first mythic bee")
			end
		end
		world.Discover(bee.Type, gifted)
	end
	world.Gifted, world.Types, world.GiftedTypes = {}, {}, 0
	local function roll_bee(info)
		local pick, rarity = math.random(), "Rare"
		local sum = 0
		for _, name in { "Mythic", "Legendary", "Epic", "Rare", "Common" } do
			sum += info.RarityRates and info.RarityRates[name] or 0
			if pick <= sum then
				rarity = name
				break
			end
		end
		local pool = pools[rarity]
		local gifted = info.TraitRates and math.random() < (info.TraitRates.Gifted or 0)
		return pool[math.random(#pool)], gifted == true, rarity
	end
	local function set_bee(x, y, name, gifted)
		local column = account.Honeycomb[`x{x}`] or {}
		account.Honeycomb[`x{x}`] = column
		local old = column[`y{y}`]
		if old and old.Type then
			--the same checks as the run's: protected bees must never be replaced
			if world.IsProtected and world.IsProtected(x, y, old) then
				problem(`replaced the protected {old.Type} Bee`)
			elseif BeeTypes:Get(old.Type).Rarity == "Mythic" and not world.MythicsAllowed then
				problem(`replaced a mythic {old.Type} Bee`)
			end
		end
		local bee = BeeStats.New(name)
		bee.Lvl, bee.Bond = if old then old.Lvl else 1, if old then old.Bond else 0
		bee.Traits = if gifted then { "Gifted" } else {}
		column[`y{y}`] = bee
		discover(bee)
		return bee
	end

	local settings = {}
	server.PlayerSettingsEvent = function(name, value)
		settings[name] = value
		account.Settings[name] = value
	end
	server.AutoJellyCancel = function() end
	server.GetBondToLevel = function()
		return 0, 1, { Radioactive = true }
	end

	local function cells()
		local n = 0
		for _, column in account.Honeycomb do
			for _, bee in column do
				n += if bee.Type then 1 else 0
			end
		end
		return n
	end
	server.ConstructHiveCellFromEgg = function(x, y, item, amount, until_found)
		local owned = account.Eggs[item] or 0
		local info = EggTypes.Get(item)
		if not info or owned < 1 or amount < 1 or amount > owned then
			return owned, false, nil
		end
		local column = account.Honeycomb[`x{x}`]
		local bee = column and column[`y{y}`]
		if (y - 1) * 5 + x > account.UnlockedCells then
			problem("used an egg on a locked slot")
			return owned, false, nil
		end

		local used = 1
		if item == "RoyalJelly" then
			if not bee or not bee.Type then
				return owned, false, nil
			end
			--Auto-Jelly stops at the wanted type, thousands of rolls are drawn at once
			local wanted = {}
			for name in string.gmatch(tostring(settings.RollToBeeType or ""), "[^,]+") do
				wanted[name] = true
			end
			local only_gifted = settings.RollToGifted == true
			local auto = next(wanted) ~= nil and settings.RollToBeeType ~= false and settings.RollToBeeType ~= true
			local odds = 0
			if auto then
				for name in wanted do
					local rarity = BeeTypes:Get(name).Rarity
					odds += (info.RarityRates[rarity] or 0) / #pools[rarity]
				end
				odds *= if only_gifted then info.TraitRates.Gifted else 1
				local tries = if odds > 0
					then math.max(1, math.ceil(math.log(1 - math.random()) / math.log(1 - odds)))
					else math.huge
				used = math.min(tries, amount)
				if tries <= amount then
					local pick, sum = math.random(), 0
					local names, total = {}, 0
					for name in wanted do
						table.insert(names, name)
					end
					table.sort(names)
					for _, name in names do
						local rarity = BeeTypes:Get(name).Rarity
						total += info.RarityRates[rarity] / #pools[rarity]
					end
					for _, name in names do
						local rarity = BeeTypes:Get(name).Rarity
						sum += info.RarityRates[rarity] / #pools[rarity] / total
						if pick <= sum or name == names[#names] then
							set_bee(x, y, name, only_gifted or math.random() < info.TraitRates.Gifted)
							break
						end
					end
				else
					set_bee(x, y, (roll_bee(info)))
				end
			else
				local name, gifted = roll_bee(info)
				set_bee(x, y, name, gifted)
			end
			count("jelly rolled", used)
		elseif
			info.BeeType
			or info.RestrictedBeeTypes and item ~= "Basic"
			or string.find(item, "Bee$")
			or string.find(item, "BeeJelly$")
		then
			local name = info.BeeType
				or info.RestrictedBeeTypes and info.RestrictedBeeTypes[1]
				or (string.gsub(string.gsub(item, "BeeJelly$", ""), "Bee$", ""))
			name = string.gsub(name, "^Gifted", "")
			if not BeeTypes:Get(name) then
				problem(`{item} has no bee`)
				return owned, false, nil
			end
			set_bee(x, y, name, string.find(item, "^Gifted") ~= nil)
		elseif info.RarityRates and not info.TreatValue then
			local name, gifted = roll_bee(info)
			if item == "Star" then
				--a gifted type that isn't in the hive yet, a mythic once all others are
				local left = {}
				for _, rarity in { "Common", "Rare", "Epic", "Legendary" } do
					for _, other in pools[rarity] or {} do
						local have = false
						for _, cs in account.Honeycomb do
							for _, b in cs do
								have = have or b.Type == other and table.find(b.Traits, "Gifted") ~= nil
							end
						end
						if not have then
							table.insert(left, other)
						end
					end
				end
				name = if #left > 0 then left[math.random(#left)] else pools.Mythic[math.random(#pools.Mythic)]
				gifted = true
			end
			set_bee(x, y, name, gifted or string.find(item, "^Gifted") ~= nil)
		elseif bee and bee.Type then
			--treats
			used = amount
			local bond = info.TreatValue or 0
			bee.Bond += bond * amount
			while bee.Lvl < 25 and bee.Bond >= BeeStats.LevelBondReqs[bee.Lvl + 1] do
				bee.Lvl += 1
			end
			local likes = BeeTypes:Get(bee.Type).Tastes.Treats.Likes
			local chance = if item == "StarTreat"
				then 1
				elseif table.find(likes or {}, item) then Numbers.FavoriteGiftChance
				else 0
			if chance > 0 and not table.find(bee.Traits, "Gifted") then
				local tries = if chance == 1
					then 1
					else math.max(1, math.ceil(math.log(1 - math.random()) / math.log(1 - chance)))
				if tries <= amount then
					used = if until_found then tries else amount
					bee.Traits = { "Gifted" }
					discover(bee)
					count("gifted with treats")
				end
			end
		else
			return owned, false, nil
		end
		account.Eggs[item] = owned - used
		world.Cells = cells()
		return account.Eggs[item], true, account.Honeycomb
	end

	server.BlenderCommand = function(command, order)
		local state = account.BlenderState
		if command == "PlaceOrder" then
			local recipe = Recipes.Get(order.Recipe)
			if state or not recipe then
				return nil
			end
			for _, part in recipe.Ingredients do
				if (account.Eggs[part.Type] or 0) < part.Amount * order.Count then
					return nil
				end
			end
			for _, part in recipe.Ingredients do
				account.Eggs[part.Type] -= part.Amount * order.Count
			end
			account.BlenderState =
				{ Recipe = order.Recipe, Count = order.Count, StartTime = world.Playtime(), PlayedStart = 0 }
			return account.BlenderState
		elseif command == "SpeedUpOrder" and state then
			local tickets = math.ceil(state.Count / (Recipes.Get(state.Recipe).AutoCompletePerTicket or 1))
			if (account.Eggs.Ticket or 0) >= tickets then
				account.Eggs.Ticket -= tickets
				world.LowestTickets = math.min(world.LowestTickets or math.huge, account.Eggs.Ticket)
				state.StartTime = -1e9
			end
		elseif command == "StopOrder" and state then
			local done = math.floor((world.Playtime() - state.StartTime) / Recipes.Get(state.Recipe).Time)
			done = math.min(done, state.Count)
			account.Eggs[state.Recipe] = (account.Eggs[state.Recipe] or 0) + done
			for _, part in Recipes.Get(state.Recipe).Ingredients do
				account.Eggs[part.Type] += part.Amount * (state.Count - done)
			end
			account.BlenderState = nil
			count(`crafted {state.Recipe}`, done)
		end
		return nil
	end
	server.SwapHiveSlots = function(ax, ay, bx, by)
		if (account.Eggs["Slot-Swapper"] or 0) < 1 then
			return false
		end
		account.Eggs["Slot-Swapper"] -= 1
		local a, b = account.Honeycomb[`x{ax}`], account.Honeycomb[`x{bx}`]
		a[`y{ay}`], b[`y{by}`] = b[`y{by}`], a[`y{ay}`]
		count("bees swapped")
		return true, nil, account.Honeycomb
	end
	server.NectarCondenser = function(nectar)
		local tile = tiles[`{nectar} Nectar`]
		if tile and tile.TimerDur >= 12 * 3600 then
			tile.TimerDur -= 12 * 3600
			account.Eggs[`{nectar}Vial`] = (account.Eggs[`{nectar}Vial`] or 0) + 1
		end
	end
	world.Tiles = tiles

	-- autopilot

	local config = { Values = {}, Defaults = {}, Changed = {} }
	local State = {
		Context = {},
		Active = true,
		Bees = 0,
		Root = player.Character.HumanoidRootPart,
		Humanoid = { Health = 100, WalkSpeed = 30, UseJumpPower = true, JumpPower = 77 },
		Character = player.Character,
		Console = {},
		Notify = function() end,
		Task1 = { Name = "set_field", Priority = 1 },
	}
	for _, name in { "Status", "Log", "Warn", "Error" } do
		State.Console[name] = function(...)
			if name == "Error" then
				local parts = {}
				for _, part in { ... } do
					table.insert(parts, tostring(part))
				end
				local text = table.concat(parts, " ")
				world.Errors[text] = (world.Errors[text] or 0) + 1
			end
		end
	end
	world.State, world.Config = State, config

	local loops, tasks = {}, {}
	local stubs
	local task = setmetatable({
		wait = function(seconds)
			if coroutine.running() == world.Loop then
				coroutine.yield()
			else
				Scheduler.Skip(math.max(seconds or 0, 0.05))
			end
			return seconds or 0.05
		end,
		spawn = function(fn, ...)
			local thread = coroutine.create(fn)
			local ok, err = coroutine.resume(thread, ...)
			if not ok then
				error(err)
			end
			return thread
		end,
	}, { __index = Scheduler.Task })

	--the game only uses threads for its menus and effects here, nothing waits for those
	local function nothing()
		return coroutine.create(function() end)
	end
	local quiet = setmetatable(
		{ wait = task.wait, spawn = nothing, defer = nothing, delay = nothing },
		{ __index = task }
	)
	env.task, env.wait, env.spawn, env.delay = quiet, task.wait, nothing, nothing
	--anything that still waits for a frame would end the run without a word
	local yield = coroutine.yield
	Scheduler.Task.wait = task.wait
	local run_service = game:GetService("RunService")
	for _, name in { "Heartbeat", "RenderStepped", "Stepped", "PreRender" } do
		local signal = run_service[name]
		getmetatable(signal).__index.Wait = function()
			return task.wait(0.05)
		end
	end
	env.coroutine = setmetatable({
		yield = function(...)
			if coroutine.running() == world.Loop then
				return yield(...)
			end
			error("something waited: " .. debug.traceback(), 0)
		end,
	}, { __index = coroutine })
	local script_env = setmetatable({ task = task }, { __index = env })
	local loaded = {}
	local function load_source(name)
		if stubs[name] ~= nil then
			return stubs[name]
		elseif loaded[name] then
			return loaded[name].Result
		end
		local entry = {}
		loaded[name] = entry
		local file = string.gsub(name, "^@s/", "")
		local fn = luau.load(read(file), { debugName = file, environment = script_env, injectGlobals = false })
		entry.Result = fn()
		return entry.Result
	end
	script_env.require = function(path)
		return if type(path) == "string" then load_source(path) else env.require(path)
	end

	local function item_lists()
		return setmetatable({}, {
			__index = function(self, key)
				local list = setmetatable({}, {
					__index = function(inner, inner_key)
						if key ~= "Field" then
							return nil
						end
						local bucket = { Sticker = {}, ItemToken = {} }
						rawset(inner, inner_key, bucket)
						return bucket
					end,
				})
				rawset(self, key, if key == "Mondo" or key == "CorruptedField" then nil else list)
				return if key == "Mondo" or key == "CorruptedField" then nil else list
			end,
		})
	end
	stubs = {
		["@s/types"] = {},
		["@s/state"] = State,
		["@s/build_title"] = "Simulator",
		["@s/remotes/secure_call"] = function(fn, _, ...)
			return fn(...)
		end,
		["@s/core/config"] = {
			State = config.Values,
			Values = config.Values,
			Defaults = config.Defaults,
			Set = function(id, value)
				config.Values[id] = value
			end,
			GetUpdateEvent = function() end,
			OnChange = function(id, fn)
				config.Changed[id] = fn
			end,
			Subscribe = function() end,
		},
		["@s/core/tasks"] = {
			Add = function(name, fn)
				loops[name] = coroutine.create(fn)
			end,
			Cancel = function(name)
				loops[name] = nil
			end,
		},
		["@s/core/manager"] = {
			EnabledTasks = {},
			Add = function(name, fn)
				tasks[name] = fn
			end,
			Cancel = function() end,
		},
		["@s/listeners/state"] = { Items = item_lists() },
		["@s/movement"] = {
			Move = function(pos)
				State.Root.Position = pos
				Scheduler.Skip(Numbers.WalkSeconds)
				world.Walked = (world.Walked or 0) + Numbers.WalkSeconds
				return true
			end,
		},
		["@s/features/follow"] = {},
		["@s/integrations/webhook"] = {
			CanSend = function()
				return false
			end,
			Post = function() end,
			SendEmbed = function() end,
		},
		["@s/features/planters"] = {
			GetNectarHours = function(nectar)
				local tile = tiles[`{nectar} Nectar`]
				return if tile then tile.TimerDur / 3600 else 0
			end,
		},
		["@s/features/dialog"] = { Gui = { Visible = false }, Run = function() end },
		["@s/features/autopilot/telemetry"] = {
			Start = function() end,
			Stop = function() end,
			SendNow = function() end,
		},
		["@s/features/autopilot/watchdog"] = function() end,
		["@s/movement/shops"] = setmetatable({}, {
			__index = function()
				return roblox.Vector3.new(1, 1, 1)
			end,
		}),
		["@s/features/stickers"] = {
			Place = function()
				return false
			end,
		},
	}
	--waiting jumps to when the condition is over
	local services = load_source("@s/services")
	services.WaitWhile = function(predicate, timeout)
		local stop = Scheduler.Clock() + (timeout or 2)
		while predicate() do
			if Scheduler.Clock() >= stop then
				return false
			end
			Scheduler.Skip(0.25)
		end
		return true
	end

	for id, value in Numbers.Defaults do
		config.Values[id] = value
		config.Defaults[id] = value
	end
	for id, value in options.Settings or {} do
		config.Values[id] = value
	end

	local Shop = load_source("@s/features/autopilot/shop")

	local Remotes = load_source("@s/remotes")
	Remotes.GetShop = function() end

	world.Load = load_source
	world.Tasks, world.Loops = tasks, loops
	world.Scheduler, world.Game, world.Player = Scheduler, Game, player
	world.BeeTypes, world.Accessories, world.Collectors, world.Backpacks = BeeTypes, Accessories, Collectors, Backpacks
	world.Shop = Shop
	return world
end
