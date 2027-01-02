--!nocheck
-- Single files with everything around them faked. Every test here failed before its fix or feature was written:
--   lune run tests/fixes.luau
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local New = require("./fake_game/module")
local Vector3 = roblox.Vector3

local failed = 0
local function test(name: string, fn)
	local ok, err = pcall(fn, New())
	if not ok then
		failed += 1
	end
	print(if ok then `ok   {name}` else `FAIL {name}: {err}`)
end
local function same(got, wanted, what: string?)
	if got ~= wanted then
		error(`{what or "value"} is {got}, not {wanted}`, 2)
	end
end
--- Collects the tasks a file adds
local function new_manager()
	local tasks = {}
	return {
		Tasks = tasks,
		EnabledTasks = {},
		Priorities = {},
		Fallback = {},
		Cancel = function() end,
		CancelTask1 = function() end,
		Add = function(name, fn)
			tasks[name] = fn
		end,
	}
end
local function new_config(values)
	return {
		State = values,
		Values = values,
		Defaults = {},
		Set = function(id, value)
			values[id] = value
		end,
		OnChange = function() end,
		Subscribe = function() end,
	}
end
local console = {}
for _, name in { "Status", "Log", "Warn", "Error" } do
	console[name] = function() end
end

test("amounts can be written out", function(world)
	local Limits = world.Load("features/autopilot/limits", { ["@s/core/config"] = new_config({}) })
	same(Limits.ParseNumber("500m"), 5e8)
	same(Limits.ParseNumber("500 million"), 5e8)
	same(Limits.ParseNumber("2 billion"), 2e9)
	same(Limits.ParseNumber("1.5bn"), 1.5e9)
	same(Limits.ParseNumber("1e9"), 1e9)
	same(Limits.ParseNumber("abc"), 0)
	same(Limits.ParseNumber("1,5b"), 1.5e9, "a decimal comma")
	same(Limits.ParseNumber("1,500"), 1500, "a thousands comma")
	same(Limits.ParseNumber("1,500,000"), 1.5e6, "two thousands commas")
end)

test("an item that has to stay isn't bought", function(world)
	local config = new_config({ autopilot_keep_items = { ["Royal Jelly"] = true } })
	local Limits = world.Load("features/autopilot/limits", { ["@s/core/config"] = config })
	local Autopilot = world.Load("features/autopilot", {
		["@s/core/config"] = config,
		["@s/features/autopilot/limits"] = Limits,
	})
	same(Autopilot.IsSkipped("RoyalJelly"), true, "royal jelly")
	same(Autopilot.IsSkipped("Mythic"), false, "mythic eggs")
end)

test("a webhook that discord refuses wasn't sent", function(world)
	local code
	local Webhook = world.Load("integrations/webhook", {
		["@s/core/config"] = new_config({ webhook_url = "url" }),
		["@s/integrations"] = {
			GetUrl = function() end,
			Req = function()
				return nil, code
			end,
		},
	})
	for answer, sent in { [200] = true, [204] = true, [404] = false, [429] = false } do
		code = answer
		same(Webhook.Post(nil, nil, "text"), sent, `sent with {answer}`)
	end
	code = nil
	same(Webhook.Post(nil, nil, "text"), false, "sent without an answer")
end)

test("Spirit Bear's memory match is played", function(world)
	local clicks = 0
	local slots = {}
	for i = 1, 4 do
		slots[i] = {
			Index = i,
			Tile = {
				Flipped = true,
				Button = {
					IsA = function()
						return true
					end,
					Activated = {},
				},
			},
		}
	end
	local game_now = {
		GameType = { Name = "SpiritBear" },
		WaitingForResponse = false,
		Chances = 1,
		NumTiles = 4,
		MatchedTiles = {},
		RevealedTiles = {},
		Grid = { SlotArray = slots, Alive = true, InputActive = true },
	}
	local Play = world.Load("features/memory_match", {
		["@s/core/config"] = new_config({}),
		["@s/state"] = { Context = {}, Console = console },
		["@s/utils/constants/memory_match"] = { Titles = {} },
		["@s/remotes/secure_call"] = function() end,
	}, {
		game = {
			GetService = function()
				return { Gui = { MemoryMatchGui = {} } }
			end,
		},
		task = { wait = world.Wait, spawn = function() end },
		debug = {
			getupvalue = function()
				return game_now
			end,
		},
		getconnections = function()
			clicks += 1
			game_now.Chances = 0
			return {}
		end,
	})
	Play()
	same(clicks, 1, "clicks")
end)

test("discord updates go on after an error", function(world)
	local sent, loop = 0, nil
	world.Load("startup/8.webhook", {
		["@s/state"] = { Console = console },
		["@s/core/config"] = new_config({ webhook = true, webhook_interval = 1 }),
		["@s/core/tasks"] = {
			Cancel = function() end,
			Get = function() end,
			Add = function(name, fn)
				loop = if name == "webhook" then fn else loop
			end,
		},
		["@s/listeners/events/item_packs"] = function() end,
		["@s/features/webhook"] = function()
			sent += 1
			if sent == 1 then
				error("no stats")
			elseif sent == 3 then
				coroutine.yield()
			end
		end,
	})
	coroutine.wrap(pcall)(loop)
	same(sent, 3, "updates")
end)

test("the menu is only searched once for a label", function(world)
	local searches = 0
	local label = { Text = "Toys", Parent = true }
	function label.IsA()
		return true
	end
	local item = { ID = "toys", Title = "Toys", Target = {} }
	function item.Target.GetDescendants()
		searches += 1
		return { label }
	end
	function item.Target.IsAncestorOf()
		return true
	end
	label.IsDescendantOf = function()
		return true
	end
	local Mark = world.Load("library/managed", {})
	for _ = 1, 5 do
		Mark({ item }, { toys = true }, true)
	end
	same(label.Text, "Toys (autopilot)")
	same(searches, 1, "searches")
	Mark({ item }, {}, true)
	same(label.Text, "Toys")
end)

test("a token behind a fence is left alone for a while", function(world)
	local Loot = world.Load("features/loot_token", {})
	local honey = { Bucket1 = { [1] = true }, End = 100 }
	Loot.Stuck(honey, 1, 10)
	same(Loot.CanReach(honey, 10.1, 1, 50), false, "reachable right after it")
	same(Loot.CanReach(honey, 20, 1, 50), true, "reachable later")
	local item = { Bucket1 = { [1] = true }, End = 100, Item = true }
	Loot.Stuck(item, 1, 10)
	same(item.Tries, 1, "tries of an item")
end)

test("the sprinklers are searched once after a walk", function(world)
	local searches = 0
	local gadgets = {
		GetChildren = function()
			searches += 1
			return {
				{
					Name = "Basic Sprinkler",
					IsA = function()
						return true
					end,
					GetPivot = function()
						return { Position = Vector3.zero }
					end,
				},
			}
		end,
	}
	local Check = world.Load("features/sprinkler_check", { ["@s/state"] = {} }, {
		workspace = {
			FindFirstChild = function()
				return gadgets
			end,
		},
	})
	Check.Arrived()
	for _ = 1, 20 do
		same(Check.Missing("Basic Sprinkler", { Vector3.zero }), false, "missing")
	end
	same(searches, 1, "searches")
end)

test("a sprinkler spot that can't be reached doesn't stop the farming", function(world)
	local Manager = new_manager()
	local walks = 0
	world.Load("tasks/farm/sprinklers", {
		["@s/core/manager"] = Manager,
		["@s/core/config"] = new_config({ follow = "None" }),
		["@s/state"] = { FieldName = "Clover Field", FieldPosition = Vector3.zero, Root = {}, Humanoid = {} },
		["@s/remotes"] = {
			Event = { PlayerActivesCommand = function() end },
			Cache = function()
				return { EquippedSprinkler = "Silver Soakers" }
			end,
		},
		["@s/movement/walk"] = {
			Jump = function() end,
			WaitUntilLanded = function()
				return true
			end,
		},
		["@s/movement"] = {
			FarmParticle = function(pos)
				walks += 1
				return pos.X < 0
			end,
		},
		["@s/features/sprinkler_check"] = {
			Missing = function()
				return true
			end,
			Find = function()
				return false
			end,
			Placed = function() end,
		},
	})
	local farmed = 0
	for _ = 1, 20 do
		farmed += if Manager.Tasks.sprinklers({}) then 1 else 0
		world.Wait()
	end
	assert(farmed >= 10, `only {farmed} of 20 passes got to farm after {walks} walks`)
end)

local function new_bee_fight(world, where)
	local Manager = new_manager()
	local bee = {}
	local root = {
		Position = Vector3.zero,
		IsA = function()
			return true
		end,
	}
	bee.Parent = true
	bee.Name = "Vicious Bee (Lvl 5)"
	bee.FindFirstChild = function(_, name)
		return if name == "HumanoidRootPart" then root else nil
	end
	local wake
	local Combat = world.Load("features/combat", {
		["@s/core/manager"] = Manager,
		["@s/core/config"] = new_config({ autofarm = true, vicious = true }),
		["@s/state"] = {
			Active = true,
			Humanoid = { Health = 100 },
			Root = root,
			Context = {},
			Console = console,
			Task1 = { Priority = 50 },
		},
		["@s/core/listeners"] = { Add = function() end },
		["@s/movement/field"] = {
			FieldNames = { ["Clover Field"] = true },
			Set = function() end,
			Find = function()
				return where.Field
			end,
		},
		["@s/remotes"] = {
			Events = {
				ReceiveAlert = { OnClientEvent = { Connect = function() end } },
				ServerMonsterEvent = { OnClientEvent = { Connect = function() end } },
			},
		},
	}, { workspace = { Monsters = true } })
	Manager.EnabledTasks.vicious = true
	Manager.Priorities.vicious = 1
	Combat.FieldTask("vicious", "vicious", {
		Name = "Vicious Bee",
		Select = function()
			return bee
		end,
		Wake = function()
			wake = true
			return true
		end,
	})
	return Manager, function()
		return wake
	end
end

test("farming goes on while a Vicious Bee is between two fields", function(world)
	local Manager = new_bee_fight(world, { Field = nil })
	same(Manager.Tasks.vicious({}), true, "goes on to the next task")
end)

local function new_progression(world, account)
	local Manager = new_manager()
	local bought = {}
	local state = {
		Printer = account.Printer,
		Claimer = account.Claimer,
		Jelly = account.Jelly or 0,
		Rolling = account.Rolling,
		Offers = {},
		Funds = {},
		Goal = account.Goal,
		Discovering = account.Discovering,
	}
	local function falsy()
		return false
	end
	local prices = account.Tickets or {}
	local used = {}
	local claimer = { Name = "Vicious Bee Claimer" }
	function claimer.FindFirstChild()
		return {
			Position = Vector3.zero,
			IsA = function()
				return true
			end,
		}
	end
	world.Load("tasks/main/progression", {
		["@s/core/manager"] = Manager,
		["@s/core/config"] = new_config({ autopilot = true }),
		["@s/state"] = { Context = {}, Console = console },
		["@s/remotes"] = {
			Cache = function()
				return {
					Honeycomb = {},
					Eggs = account.Eggs,
					Totals = {},
					UnlockedCells = 25,
					SystemTimes = account.Times or {},
				}
			end,
			RefreshCache = function()
				return { Eggs = account.Eggs, Totals = {} }
			end,
			Button = function(_, look)
				if look then
					return "text", if account.Owned then "Red" else nil
				end
				table.insert(used, "claimer")
				account.Eggs.ViciousBee = 1
				return nil
			end,
		},
		["@s/features/quests"] = { State = { List = {} } },
		["@s/features/autopilot"] = {
			State = state,
			Refresh = falsy,
			Reset = falsy,
			UseBoost = falsy,
			IsSkipped = falsy,
			NeedsTypes = falsy,
			GetFutures = function()
				return account.Futures or {}
			end,
			GetBoostCrafts = function() end,
			GetSpareItems = function()
				return account.Eggs
			end,
			Fail = falsy,
			Skip = falsy,
		},
		["@s/movement"] = {
			Move = function()
				return true
			end,
		},
		["@s/features/autopilot/plan"] = {
			SupportGear = {},
			HasMaterials = falsy,
		},
		["@s/features/autopilot/limits"] = {
			GetEggs = function(data)
				return data.Eggs
			end,
		},
		["@s/features/autopilot/report"] = { Dry = falsy, Start = falsy, Event = falsy },
		["@s/features/autopilot/rates"] = {
			Start = falsy,
			GetIncome = function()
				return account.Income or 0
			end,
		},
		["@s/features/autopilot/amulets"] = {
			IsGenerator = falsy,
			GetReroll = function() end,
			HasMoon = falsy,
		},
		["@s/features/autopilot/blender"] = {
			Run = function()
				return true
			end,
		},
		["@s/features/autopilot/watchdog"] = falsy,
		["@s/features/autopilot/shop"] = {
			Find = function(name)
				return if name == "RoyalJelly" or name == "Basic" or prices[name] then name else nil
			end,
			CanReach = function()
				return true
			end,
			CanBuy = function()
				return true
			end,
			GetHoney = function()
				return account.Honey
			end,
			GetCost = function(item, _, amount)
				if prices[item] then
					return 0, { { Type = "Ticket", Amount = prices[item] * amount } }
				end
				return amount * (if item == "Basic" then 1e7 else 1e6), {}
			end,
			Buy = function(item, amount)
				bought[item] = (bought[item] or 0) + amount
				return true
			end,
		},
	}, {
		workspace = {
			Toys = {
				FindFirstChild = function(_, name)
					return if name == claimer.Name then claimer else nil
				end,
			},
			GetServerTimeNow = function()
				return 1e6
			end,
		},
	})
	Manager.Tasks.progression({})
	return bought, used
end

test("jelly for new gifted types leaves the goal its honey", function(world)
	local goal = { Name = "Belt", Honey = 3e9, Total = 3e9, Needs = { Raw = {}, Crafts = {} } }
	local bought = new_progression(world, { Honey = 3.5e9, Eggs = {}, Goal = goal, Discovering = true })
	assert((bought.RoyalJelly or 0) > 0, "nothing was bought")
	assert(bought.RoyalJelly * 1e6 <= 0.5e9, `{bought.RoyalJelly} jelly was bought, 500 can be paid`)
end)

test("tickets that the goal saves for aren't spent on later gear", function(world)
	local function offer(raw)
		return { Name = "x", Honey = 1e12, Total = 1e12, Needs = { Raw = raw, Crafts = {} } }
	end
	local bought = new_progression(world, {
		Honey = 0,
		Eggs = { Ticket = 20 },
		Tickets = { MagicBean = 5, Gumdrops = 0.1 },
		Goal = offer({ MagicBean = 5 }),
		Futures = { offer({ Gumdrops = 150 }) },
	})
	same(bought.Gumdrops, nil, "gumdrops")
end)

test("jelly for gear doesn't keep the next rolls from being bought", function(world)
	local account = { Honey = 1e10, Eggs = { RoyalJelly = 1500 }, Rolling = true }
	same(new_progression(world, account).RoyalJelly, nil, "jelly with enough to roll")
	account.Jelly = 1000
	assert((new_progression(world, account).RoyalJelly or 0) > 0, "nothing was bought")
end)

local function new_hive(world, account)
	local Manager = new_manager()
	local rolled
	local fails = 0
	local bee = { Type = "Rad", Rarity = "Rare", Level = 1, X = 1, Y = 1, Mutations = {} }
	local function nothing() end
	world.Load("tasks/main/autopilot_hive", {
		["@s/core/manager"] = Manager,
		["@s/core/config"] = new_config({ autopilot_gift = true, autopilot_jelly = true }),
		["@s/state"] = { Context = {}, Console = console },
		["@s/remotes"] = {
			Cache = function()
				return { Eggs = { RoyalJelly = account.Jelly }, UnlockedCells = 1 }
			end,
			RefreshCache = nothing,
			StatTools = { GetDiscoveredGiftedTypesCount = nothing },
			GetBeeRarities = function()
				return {}
			end,
		},
		["@s/features/autopilot"] = {
			State = { Jelly = account.Bought, Rolling = account.Rolling, Discover = {} },
			IsSkipped = nothing,
			NeedsTypes = nothing,
			NeedsPassive = nothing,
			HasMask = nothing,
			GetSpareMode = nothing,
			Refresh = nothing,
			Fail = function()
				fails += 1
			end,
			GetSpareItems = function()
				return { RoyalJelly = account.Jelly }
			end,
		},
		["@s/features/autopilot/limits"] = {
			GetEggs = function(data)
				return data.Eggs
			end,
		},
		["@s/features/autopilot/plan"] = {
			SetPhase = nothing,
			WantsStingerBee = nothing,
			GetPhase = nothing,
			GetEmptySlot = nothing,
			GetFiller = nothing,
			GetSpareBees = function()
				return if account.Gift then {} else { bee }
			end,
			GetMissingGifted = nothing,
			GetGiftOrder = function()
				return {}
			end,
			GetJellyTargets = function()
				return {}, 0
			end,
			GetGiftedTargets = function()
				return if account.Gift then { "Cool" } else {}, 100
			end,
			GetGiftedSlot = function()
				return bee
			end,
			GetMythicTargets = function()
				return { "Tadpole" }
			end,
			GetDiscoverySlot = nothing,
			GetMutationTarget = nothing,
			GetComboSwap = nothing,
			GetJelly = function()
				return 100
			end,
		},
		["@s/features/autopilot/bees"] = {
			Get = function()
				return { bee }
			end,
			GetPlannedRarities = nothing,
			RollToTypes = function(_, _, amount)
				rolled = amount
				account.Jelly -= amount
			end,
		},
		["@s/features/autopilot/shop"] = {
			Find = nothing,
			GetHoney = function()
				return 0
			end,
		},
		["@s/features/autopilot/report"] = { Dry = nothing, Event = nothing },
		["@s/features/autopilot/quest_hive"] = {
			Next = function()
				return if account.Quest
					then { Step = { Bee = bee, Type = "Cool" }, Name = "Cool Bee", Title = "Q" }
					else nil
			end,
		},
	})
	Manager.Tasks.autopilot_hive({})
	return rolled, fails
end

test("mythic rolls leave the jelly for gear", function(world)
	same(new_hive(world, { Jelly = 5000, Bought = 3000, Rolling = true }), 2000, "rolled jelly")
end)
test("gifted rolls leave the jelly for gear", function(world)
	same(new_hive(world, { Jelly = 5000, Bought = 3000, Gift = true }), 2000, "rolled jelly")
end)

test("a quest roll that missed isn't a failed one", function(world)
	local rolled, fails = new_hive(world, { Jelly = 5000, Bought = 3000, Quest = true })
	same(rolled, 400, "rolled jelly")
	same(fails, 0, "fails")
end)

test("jelly for a quest stops at a bee the plan wants", function(world)
	local Manager = new_manager()
	local used = {}
	local bee = { Type = "Rad", Rarity = "Rare", X = 1, Y = 1 }
	local other = { Type = "Rad", Rarity = "Rare", X = 2, Y = 1 }
	local function nothing() end
	world.Load("tasks/main/quests_priority", {
		["@s/core/manager"] = Manager,
		["@s/core/config"] = new_config({ autopilot = true }),
		["@s/state"] = { Context = {}, Console = console },
		["@s/remotes"] = {
			Cache = function()
				return { Eggs = { RoyalJelly = 50 } }
			end,
			RefreshCache = nothing,
		},
		["@s/features/quests"] = {
			Refresh = nothing,
			Reset = nothing,
			State = {
				Extras = {},
				Priority = { { Type = "RJ", Title = "Q", Description = "D", Amount = 4, Progress = { 0 } } },
			},
		},
		["@s/features/autopilot/report"] = { Dry = nothing },
		["@s/features/autopilot/limits"] = {
			GetEggs = function(data)
				return data.Eggs
			end,
		},
		["@s/features/autopilot"] = {
			CanSpendJelly = function()
				return true
			end,
		},
		["@s/features/autopilot/plan"] = {
			--Cool is the only one the plan is missing
			GetSpareBees = function(bees)
				local spare = {}
				for _, one in bees do
					if one.Type ~= "Cool" then
						table.insert(spare, one)
					end
				end
				return spare
			end,
		},
		["@s/features/autopilot/bees"] = {
			Get = function()
				return { bee, other }
			end,
			Use = function(x)
				table.insert(used, x)
				local slot = if x == 1 then bee else other
				slot.Type = if x == 1 and #used == 2 then "Cool" else "Rad"
				return slot
			end,
		},
	})
	Manager.Tasks.quests_priority({})
	same(bee.Type, "Cool", "the bee on the first slot")
	same(#used, 4, "used jelly")
end)

test("a protected bee keeps its mutation", function(world)
	local Model = world.Load("features/autopilot/model", {})
	local Plan = world.Load("features/autopilot/plan", {})
	Plan.SetTarget({
		Name = "Test",
		Final = { Bucko = 1 },
		Growth = { Bucko = 1 },
		Combos = {},
		GrowthCombos = {},
		Fillers = 0,
		Slots = 45,
		SlotsMax = 50,
		Level = 12,
		SupportGear = {},
		Must = {},
		Skip = {},
	}, Model.Gear)
	local bee = { Type = "Bucko", Level = 9, Rarity = "Event", X = 1, Y = 1, Gifted = false, Mutations = {} }
	bee.Mutations["Gather Amount"] = true
	Plan.SetPhase({ bee })
	same(Plan.GetMutationTarget({ bee }), bee, "a bee that isn't protected")
	bee.Locked = true
	same(Plan.GetMutationTarget({ bee }), nil, "a protected bee")
	bee.Mutations = {}
	same(Plan.GetMutationTarget({ bee }), bee, "a protected bee without one")
end)

test("presents that were taken don't count as failed tries", function(world)
	local Manager = new_manager()
	local eggs = { Present = 6 }
	local given = 0
	local offer = { Type = "Options", Options = { { Text = "Give Present to Onett." } } }
	local platform = {
		Position = Vector3.zero,
		IsA = function()
			return true
		end,
	}
	local npc = { Name = "Onett", Events = {}, Model = {
		FindFirstChild = function()
			return platform
		end,
	} }
	local dialog = { Visible = false, TextBox = { Text = "" } }
	local function nothing() end
	local question = { Visible = false }
	world.Services.LocalPlayer =
		{ PlayerGui = { ScreenGui = { QuestionBox = question }, Camera = { Controllers = {} } } }
	world.Load("tasks/main/claim_quests", {
		["@s/core/manager"] = Manager,
		["@s/core/config"] = new_config({ autopilot = true, quest_claim = {} }),
		["@s/state"] = { Context = {}, Console = console, Bees = 50 },
		["@s/movement"] = {
			Move = function()
				return true
			end,
		},
		["@s/features/dialog"] = {
			Gui = dialog,
			Want = nothing,
			Run = function()
				dialog.Visible = false
				eggs.Present -= 1
				given += 1
			end,
		},
		["@s/remotes"] = {
			Cache = function()
				return { Eggs = eggs }
			end,
			RefreshCache = function()
				return { Eggs = eggs }
			end,
			Button = function()
				dialog.Visible = true
			end,
			NPCData = { Onett = npc },
			ResolveOverrideEvent = function()
				return offer
			end,
		},
		["@s/features/autopilot/limits"] = { IsPartOff = nothing },
		["@s/features/autopilot/report"] = { IsDry = nothing, Event = nothing },
		["@s/features/autopilot/stats"] = { Count = nothing },
		["@s/features/autopilot/targets"] = {
			GetActive = function()
				return { Presents = { "Onett" } }
			end,
		},
	})
	local stop = world.Now + 900
	while world.Now < stop do
		Manager.Tasks.claim_quests({})
		world.Wait(1)
	end
	same(given, 6, "presents")
end)

test("the printer gets a basic egg every hour", function(world)
	local rich = { Honey = 1e9, Income = 1e9, Eggs = {}, Printer = true }
	same(new_progression(world, rich).Basic, 1, "eggs")
	rich.Times = { StickerPrinter = 1e6 - 600 }
	same(new_progression(world, rich).Basic, nil, "eggs while it waits")
	same(
		new_progression(world, { Honey = 1e9, Income = 1e9, Eggs = { Basic = 2 }, Printer = true }).Basic,
		nil,
		"extra eggs"
	)
	same(
		new_progression(world, { Honey = 1e9, Income = 1e8, Eggs = {}, Printer = true }).Basic,
		nil,
		"eggs of a slow account"
	)
	same(new_progression(world, { Honey = 1e9, Income = 1e9, Eggs = {} }).Basic, nil, "eggs without the printer")
end)

test("a growing hive claims its Vicious Bee", function(world)
	local _, used = new_progression(world, { Honey = 0, Eggs = { Stinger = 300 }, Claimer = true })
	same(#used, 1, "claims")
	_, used = new_progression(world, { Honey = 0, Eggs = { Stinger = 300 }, Claimer = true, Owned = true })
	same(#used, 0, "claims with one already")
	_, used = new_progression(world, { Honey = 0, Eggs = { Stinger = 300 } })
	same(#used, 0, "claims of a full hive")
end)

test("a boost fits the color of the hive", function(world)
	local Plan = world.Load("features/autopilot/plan", {})
	local function best(items, color)
		local boost = Plan.GetBoost(items, 1e12, false, function()
			return true
		end, color)
		return boost and boost.Item
	end
	same(best({ BlueExtract = 20 }, "Blue"), "BlueExtract")
	same(best({ BlueExtract = 20 }, "Red"), nil, "blue extract on red")
	same(best({ RedExtract = 20 }, "Red"), "RedExtract")
	same(best({ TropicalDrink = 20 }, "White"), "TropicalDrink")
	same(best({ TropicalDrink = 20 }, "Blue"), nil, "tropical drink on blue")
	same(best({ TropicalDrink = 2 }, "White"), nil, "a drink that quests need")
	for _, item in Plan.GetBoostCrafts(1e12, "Red") do
		assert(item.Type ~= "BlueExtract", "a red hive crafts blue extract")
	end
end)

test("a ticket converter has to earn more than its ticket", function(world)
	local Plan = world.Load("features/autopilot/plan", {})
	same(Plan.IsConverterWorth(1, 1e9, 500), false, "one billion an hour")
	same(Plan.IsConverterWorth(1, 20e9, 500), true, "twenty billion an hour")
	same(Plan.IsConverterWorth(5, 20e9, 500), false, "five tickets")
end)

local function new_toys(world, button)
	return world.Load("features/toys", {
		["@s/state"] = { Bees = 50, Context = {}, Console = console },
		["@s/remotes"] = { Button = button },
	})
end
test("a gift box is opened once it's ready", function(world)
	local data = { Eggs = {}, ToyTimes = {}, Totals = {} }
	local color = "Red"
	local Toys = new_toys(world, function()
		return "text", color
	end)
	local box = { FindFirstChild = function() end }
	assert(Toys.IsGiftBox("Pectin Gift Box") and not Toys.IsGiftBox("Stockings"), "wrong toys are gift boxes")
	assert(Toys.GetCooldown("Pectin Gift Box", box, data) >= 300, "it isn't ready yet")
	color = nil
	same(Toys.GetCooldown("Pectin Gift Box", box, data), 0, "cooldown")
end)

local function read_quest(world, task_info, npc, done)
	local config = setmetatable({ autopilot = true }, {
		__index = function()
			return true
		end,
	})
	local Quests = world.Load("features/quests", {
		["@s/core/config"] = { State = config, Values = config },
		["@s/movement/field"] = { FieldNames = {} },
		["@s/features/quest_extras"] = function() end,
		["@s/remotes"] = {
			Cache = function()
				return { Quests = { Active = { { Name = "Q" } } } }
			end,
			QuestData = { Q = { Name = "Q", NPC = npc or "Black Bear", Tasks = { task_info } } },
			QuestProgress = function()
				return { { if done then 1 else 0 } }
			end,
		},
	})
	Quests.Refresh()
	return Quests.State
end
test("quest tasks that nothing does are shown", function(world)
	local quests =
		read_quest(world, { Type = "Use Items", Item = "Gumdrops", Amount = 9, Description = "Use 9 Gumdrops." })
	same(#quests.Stuck, 1, "gumdrops")
	quests = read_quest(world, { Type = "Use Items", Item = "Treat", Amount = 9, Description = "Feed 9 Treats." })
	same(#quests.Stuck, 0, "treats")
	same(#quests.Priority, 1, "treats to feed")
	quests = read_quest(world, { Type = "Feed Treats", Amount = 1, Description = "Feed any Treat." })
	same(quests.Priority[1] and quests.Priority[1].Item, "Treat", "any treat")
	local goo = { Type = "Collect Pollen", Amount = 9, Description = "x" }
	same(#read_quest(world, goo, "Gummy Bear", true).Stuck, 1, "a finished quest of Gummy Bear")
	same(#read_quest(world, goo, "Black Bear", true).Stuck, 0, "a finished quest of Black Bear")
end)

test("the loot of an anomaly is picked up when it ends", function(world)
	local Manager = new_manager()
	local Items = { Anomaly = {}, AnomalyPlayed = {}, BrambleWave = {}, BramblePulse = {} }
	local removed
	local looted = {}
	local state = { Context = {}, Console = console, Root = { Position = Vector3.zero }, FieldPosition = Vector3.zero }
	local stubs = {
		["@s/core/manager"] = Manager,
		["@s/core/config"] = new_config({ brambles = true }),
		["@s/core/listeners"] = { Add = function() end, Disconnect = function() end },
		["@s/listeners/state"] = { Items = Items },
		["@s/state"] = state,
		["@s/features/anomalies/can_play"] = function()
			return true
		end,
		["@s/movement/field"] = {
			Set = function() end,
			Find = function()
				return "Rose Field"
			end,
		},
		["@s/features/loot"] = function(field)
			table.insert(looted, field)
		end,
	}
	local function connect(list)
		return {
			Connect = function(_, fn)
				removed = if list == "ChildRemoved" then fn else removed
			end,
		}
	end
	world.Load("listeners/events/anomalies", stubs, {
		workspace = {
			FindFirstChild = function()
				return {
					ChildAdded = connect("ChildAdded"),
					ChildRemoved = connect("ChildRemoved"),
					GetChildren = function()
						return {}
					end,
				}
			end,
		},
	})
	world.Load("tasks/main/anomaly_loot", stubs)

	local folder = { Name = "BrambleAnomaly" }
	Items.Anomaly.BrambleAnomaly = folder
	removed(folder)
	same(Manager.EnabledTasks.anomaly_loot, nil, "looting one that someone else played")

	Items.Anomaly.BrambleAnomaly = folder
	Items.AnomalyPlayed.brambles = world.Now
	removed(folder)
	same(Manager.EnabledTasks.anomaly_loot, true, "looting the one that was played")
	Manager.Tasks.anomaly_loot(state.Context)
	same(looted[1], "Rose Field", "field")
	same(Manager.EnabledTasks.anomaly_loot, nil, "looting after it's done")
end)

--- The real map, with an account that discovered this many bee types and has this many bees
local function new_map(world, account)
	local humanoid = { WalkSpeed = 30, UseJumpPower = true, JumpPower = account.JumpPower or 1000 }
	local State = { Bees = account.Bees, Humanoid = humanoid }
	local toys, gates = {}, {}
	local function module(req)
		return { Req = req }
	end
	for name, req in { ["Red Cannon"] = 25, ["Blue Cannon"] = 16, ["Yellow Cannon"] = 12, Slingshot = 8 } do
		toys[name] = {
			FindFirstChild = function(_, child)
				return if child == "Requirements" then module({ Types = req }) else nil
			end,
		}
	end
	if account.Door then
		local door = {
			Size = Vector3.new(20, 20, 2),
			CFrame = roblox.CFrame.new(account.Door),
			Position = account.Door,
			IsA = function()
				return true
			end,
		}
		table.insert(gates, {
			Name = "10 Bee Gate",
			FindFirstChild = function(_, child)
				return if child == "Door" then door elseif child == "Requirements" then module({ Bees = 10 }) else nil
			end,
		})
	end
	local stubs
	local globals = {
		_G = {},
		--a requirement in the game is a module
		require = function(path)
			return if type(path) == "table" then path.Req else stubs[path] or world.Services
		end,
		workspace = {
			Gravity = 196.2,
			Toys = {
				FindFirstChild = function(_, name)
					return toys[name]
				end,
			},
			FindFirstChild = function(_, name)
				return if name == "Gates"
					then {
						GetChildren = function()
							return gates
						end,
					}
					else nil
			end,
		},
	}
	stubs = {
		["@s/state"] = State,
		["@s/core/config"] = new_config({ hide_decorations = true }),
		["@s/remotes"] = {
			Cache = function()
				return {}
			end,
			StatTools = {
				CheckReqs = function(_, req)
					return (req.Types or 0) <= account.Types and (req.Bees or 0) <= account.Bees
				end,
			},
		},
		["@s/movement/pathfinding/find_nodes"] = {
			Find = function(from, to)
				return from, to
			end,
			HasObstacle = function()
				return false
			end,
		},
	}
	local data = "movement/pathfinding/mesh_data/"
	for _, name in { "waypoints", "connections", "edge_rules", "node_rules", "cannonlinks", "jumplinks" } do
		stubs[`@s/{data}{name}`] = world.Load(data .. name, {})
	end
	for _, name in { "shortcut_cost", "access", "route_rules", "search", "jump_limits" } do
		stubs[`@s/movement/pathfinding/{name}`] = world.Load(`movement/pathfinding/{name}`, stubs, globals)
	end
	return world.Load("movement/pathfinding", stubs, globals),
		stubs["@s/movement/pathfinding/mesh_data/waypoints"],
		stubs["@s/movement/pathfinding/jump_limits"],
		humanoid
end
local function labels(path)
	local list = {}
	for _, point in path or {} do
		list[point.Label] = true
	end
	return list
end

--next to the red cannon, and the mountain top that it shoots to
local CANNON, MOUNTAIN = 2798, 973
test("a new account doesn't use the red cannon", function(world)
	local Map = new_map(world, { Types = 24, Bees = 40 })
	same(labels(Map.GetPath(CANNON, MOUNTAIN, true, false))["Mountain Top Field"], nil, "the cannon")
	Map = new_map(world, { Types = 25, Bees = 25 })
	same(labels(Map.GetPath(CANNON, MOUNTAIN, true, false))["Mountain Top Field"], true, "the cannon with 25 types")
end)

test("nobody walks through a closed bee gate", function(world)
	local _, points = new_map(world, { Types = 0, Bees = 0 })
	local Map = new_map(world, { Types = 0, Bees = 0 })
	local path = Map.GetPath(CANNON, 685, false, false)
	assert(path and #path > 6, "there is no way to the Clover Field")
	local middle = path[#path // 2].Position:Lerp(path[#path // 2 + 1].Position, 0.5)
	local function crosses(account)
		account.Types, account.Door = 0, middle
		for _, point in new_map(world, account).GetPath(CANNON, 685, false, false) or {} do
			if point.Position ~= 685 and (point.Position - path[#path // 2].Position).Magnitude < 0.01 then
				return true
			end
		end
		return false
	end
	assert(points)
	same(crosses({ Bees = 9 }), false, "walking through it with 9 bees")
	same(crosses({ Bees = 10 }), true, "walking through it with 10 bees")
end)

test("jump shortcuts don't go through a closed gate", function(world)
	local Map, points = new_map(world, { Types = 0, Bees = 40 })
	local from, to = 334, 166
	local middle = points[from]:Lerp(points[to], 0.5)
	local Closed = new_map(world, { Types = 0, Bees = 9, Door = middle })
	--jumps are off at the first search, and turned on later
	Closed.GetPath(from, to, false, false)
	local path = Closed.GetPath(from, to, false, true)
	local jumped = false
	for _, point in path or {} do
		jumped = jumped or point.Label == "Jump1" and point.Position == points[to]
	end
	same(jumped, false, "jumping through it")
end)

--- If a path uses the jump onto `target`
local function jumps_to(path, target)
	for _, point in path or {} do
		if string.find(point.Label, "^Jump1?$") and point.Position == target then
			return true
		end
	end
	return false
end

test("a new account walks around a jump that's too high for it", function(world)
	--up to Clover Field, 16 studs. 55 is what every account has without boots, which gets it 7.7 studs up.
	local from, to = 334, 166
	local New, points = new_map(world, { Types = 0, Bees = 5, JumpPower = 55 })
	local path = New.GetPath(from, to, false, true)
	same(path ~= nil, true, "there's another way")
	same(jumps_to(path, points[to]), false, "jumping with 55")
	same(points[to].Y - points[from].Y, 16, "height of the jump")

	--Gummy Boots have the most, so nobody who has them walks further than before
	local Strong = new_map(world, { Types = 0, Bees = 5, JumpPower = 77 })
	same(jumps_to(Strong.GetPath(from, to, false, true), points[to]), true, "jumping with 77")
end)

test("a jump that keeps failing is left alone until the jump power goes up", function(world)
	local from, to = 334, 166
	local Map, points, Limits, humanoid = new_map(world, { Types = 0, Bees = 5, JumpPower = 90 })
	local function jumps()
		return jumps_to(Map.GetPath(from, to, false, true), points[to])
	end
	Limits.Fail(points[to])
	same(jumps(), true, "after one try")
	Limits.Fail(points[to])
	same(jumps(), false, "after two tries")
	humanoid.JumpPower = 100
	same(jumps(), true, "with better boots")
	humanoid.JumpPower = 90
	world.Wait(3600)
	same(jumps(), true, "an hour later")
end)

test("a jump without a way around it is still tried", function(world)
	local Map = new_map(world, { Types = 0, Bees = 50, JumpPower = 90 })
	local Weak = new_map(world, { Types = 0, Bees = 50, JumpPower = 55 })
	--every place that could be reached before has to stay reachable
	local checked, lost = 0, 0
	for to = 1, 3600, 45 do
		local ok, path = pcall(Map.GetPath, 1, to, false, true)
		if ok and path then
			checked += 1
			lost += if Weak.GetPath(1, to, false, true) then 0 else 1
		end
	end
	same(checked > 20, true, `{checked} places checked`)
	same(lost, 0, "places without a path")
end)

test("hidden stickers in locked places are left alone", function(world)
	local function sticker(id, x)
		return {
			ID = id,
			Type = `Sticker {id}`,
			Part = {
				Position = Vector3.new(x, 0, 0),
				Parent = true,
				ClickDetector = { MaxActivationDistance = 50, MouseClick = {} },
				IsDescendantOf = function()
					return true
				end,
			},
		}
	end
	--the nearer one is behind a gate
	local locked, open = sticker(1, 100), sticker(2, 300)
	local State = { Root = { Position = Vector3.new(0, 0, 0) }, Context = {}, Console = console }
	local manager = new_manager()
	local went = {}
	local looking_for
	world.Load("tasks/main/hidden_stickers", {
		["@s/core/manager"] = manager,
		["@s/state"] = State,
		["@s/core/config"] = new_config({ hidden_stickers = true }),
		["@s/remotes"] = { HiddenStickers = { locked, open }, SecureCall = function() end },
		["@s/movement"] = {
			Move = function(pos)
				table.insert(went, pos.X)
				State.Root.Position = pos
				return true
			end,
		},
		["@s/movement/pathfinding"] = {
			GetPath = function(_, goal)
				return if goal.X == 100 then nil else {}
			end,
			IsLocked = function(_, goal)
				return goal.X == 100
			end,
		},
		["@s/movement/pathfinding/find_nodes"] = {
			--the point next to a sticker is right at it
			Find = function(_, pos)
				looking_for = pos
				return 1, 2
			end,
		},
		["@s/movement/pathfinding/mesh_data/waypoints"] = setmetatable({}, {
			__index = function()
				return looking_for
			end,
		}),
	}, {
		getconnections = function()
			return {}
		end,
	})
	manager.Tasks.hidden_stickers({ Cancelled = false })
	same(went[1], 300, "the place that was walked to")
end)

test("a giver that only chats at first is talked to", function(world)
	local talked = 0
	local dialog = { Visible = false, TextBox = { Text = "" } }
	local platform = {
		Position = Vector3.zero,
		IsA = function()
			return true
		end,
	}
	local bear = {
		Name = "Brown Bear",
		Model = {
			FindFirstChild = function()
				return platform
			end,
		},
		Events = { { Type = "Dialogue" }, { Type = "Repeat Quest", QuestPool = "Brown Bear 2" } },
	}
	local Manager = new_manager()
	world.Load("tasks/main/claim_quests", {
		["@s/core/manager"] = Manager,
		["@s/state"] = { Bees = 1, Context = {}, Console = console },
		["@s/core/config"] = new_config({ quest_claim = { ["Brown Bear"] = true } }),
		["@s/features/dialog"] = { Gui = dialog, Want = function() end, Run = function() end },
		["@s/movement"] = {
			Move = function()
				return true
			end,
		},
		["@s/remotes"] = {
			Cache = function()
				return { Eggs = {}, Quests = { Active = {}, Completed = {} } }
			end,
			NPCData = { ["Brown Bear"] = bear },
			QuestData = {},
			--what the game says until somebody talks to him
			GetNextEventPhase = function()
				return 1, "Ongoing"
			end,
			ResolveOverrideEvent = function() end,
			Button = function()
				talked += 1
				dialog.Visible = true
			end,
		},
	})
	Manager.Tasks.claim_quests({})
	same(talked, 1, "talks")
end)

test("a place behind the 35 bee gate doesn't reset a smaller account", function(world)
	world.Services.LocalPlayer = { SpawnPos = { Value = { Position = 2798 } } }
	local rules = world.Load("movement/pathfinding/mesh_data/edge_rules", {})
	local Big = new_map(world, { Types = 50, Bees = 35 })
	local Small = new_map(world, { Types = 50, Bees = 34 })
	local found
	for _, edge in rules.Requires35Bees do
		if Big.GetPath(2798, edge.To) and not Small.GetPath(2798, edge.To) then
			found = edge.To
			break
		end
	end
	assert(found, "nothing is only behind that gate")
	same(Small.IsLocked(2798, found), true, "locked")
end)

test("the stand-in for Stump Field is one the account has", function(world)
	local Manager = new_manager()
	local chosen
	local FieldNames = { ["Stump Field"] = true, ["Bamboo Field"] = true }
	world.Load("tasks/main/set_field", {
		["@s/core/manager"] = Manager,
		["@s/state"] = { Console = console, Notify = function() end },
		["@s/core/config"] = new_config({ field = "Stump Field" }),
		["@s/features/autopilot"] = { GetField = function() end },
		["@s/movement/field"] = {
			FieldNames = FieldNames,
			Set = function(name)
				chosen = name
			end,
		},
		["@s/remotes"] = {
			IsMobReady = function()
				return true
			end,
		},
	})
	Manager.Tasks.set_field({})
	same(chosen, "Bamboo Field", "the field with 10 bees")
end)

test("an account with one bee walks everywhere", function(world)
	--where the cannon lands for the fields without a gate, and Brown Bear
	local places = { ["Blue Flower Field"] = 326, ["Clover Field"] = 685, ["Brown Bear"] = 777 }
	local Map = new_map(world, { Types = 1, Bees = 1 })
	for name, place in places do
		local path = Map.GetPath(CANNON, place, true, false)
		assert(path, `there is no way to {name}`)
		for label in labels(path) do
			assert(label == "" or string.find(label, "Jump") or label == "DropWait", `{label} is used to {name}`)
		end
	end
end)

test("the log says to press Start before it was pressed", function(world)
	local said = {}
	local started = false
	local values = { autopilot = true }
	local Report = world.Load("features/autopilot/report", {
		["@s/state"] = {
			Console = {
				Log = function(...)
					table.insert(said, table.concat({ ... }, " "))
				end,
			},
		},
		["@s/core/config"] = new_config(values),
		["@s/core/tasks"] = {},
		["@s/features/autopilot/stats"] = {},
		["@s/features/autopilot/consent"] = {
			IsStarted = function()
				return started
			end,
		},
		["@s/integrations/webhook"] = {},
		["@s/services"] = { LocalPlayer = { UserId = 1 } },
	})
	Report.Dry("feed", "feed a treat")
	same(said[1], "Press Start in Autopilot > Setup. Until then it only farms, it would feed a treat")
	started, values.autopilot_dry = true, true
	Report.Dry("buy", "buy a rake")
	same(said[2], "Dry run: would buy a rake")
end)

--- The autopilot startup file with everything around it faked
local function load_autopilot_start(world, values, stored: string?)
	local got = { Said = {}, Started = 0, Subscribed = {}, Actions = {} }
	local config = new_config(values)
	config.Subscribe = function(id, fn)
		got.Subscribed[id] = fn
	end
	config.OnChange = function(id, fn)
		got.Actions[id] = fn
	end
	local nothing = function() end
	world.Load("startup/12.autopilot", {
		["@s/core/config"] = config,
		["@s/state"] = {
			Notify = function(_, text)
				table.insert(got.Said, text)
			end,
		},
		["@s/core/tasks"] = { Add = nothing, Cancel = nothing },
		["@s/features/autopilot"] = { State = { Managed = {} }, Reset = nothing },
		["@s/features/autopilot/consent"] = {
			IsStarted = function()
				return false
			end,
			Start = function()
				got.Started += 1
			end,
			GetStartedTarget = function()
				return stored
			end,
		},
		["@s/library/managed"] = nothing,
		["@s/features/autopilot/limits"] = { ResetOwnSlots = nothing },
		["@s/features/autopilot/overview"] = { UpdateInfo = nothing, UpdatePlan = nothing, Update = nothing },
		["@s/features/autopilot/report"] = { Event = nothing },
		["@s/utils/constants/autopilot_choices"] = { NoTarget = "Pick One" },
	}, {
		getgenv = function()
			return {}
		end,
		task = { defer = nothing, wait = nothing },
	})
	return got
end
local TO_START =
	"It only farms for now. Open Autopilot > Setup, pick what this account should become, read the plan and press Start."

test("turning autopilot on before Start says what to do next", function(world)
	local values = { autopilot = false, autopilot_target = "Pick One" }
	local got = load_autopilot_start(world, values)
	same(#got.Said, 0, "messages while autopilot is off")
	values.autopilot = true
	got.Subscribed.autopilot(true)
	got.Subscribed.autopilot(true)
	same(#got.Said, 1, "messages before Start")
	same(got.Said[1], TO_START)
end)

test("Start does nothing until a target was picked", function(world)
	local values = { autopilot = true, autopilot_target = "Pick One" }
	local got = load_autopilot_start(world, values)
	got.Actions.autopilot_start()
	same(got.Started, 0, "starts")
	same(got.Said[#got.Said], "First pick what this account should become, in step 1.")
	values.autopilot_target = "Blue Main"
	got.Actions.autopilot_start()
	same(got.Started, 1, "starts with a target")
end)

test("an account that already pressed Start keeps its target", function(world)
	--settings only save what isn't the default, and Tad Alt used to be it
	local values = { autopilot = true, autopilot_target = "Pick One" }
	load_autopilot_start(world, values, "Tad Alt")
	same(values.autopilot_target, "Tad Alt")
end)

test("the target Start was pressed for is read back from disk", function(world)
	local Consent = world.Load("features/autopilot/consent", {
		["@s/state"] = {},
		["@s/core/config"] = new_config({}),
		["@s/services"] = { LocalPlayer = { UserId = 1 } },
	}, {
		isfile = function(path)
			return path == "atlas/_autopilot_started_1.txt"
		end,
		readfile = function()
			return "Tad Alt"
		end,
		writefile = function() end,
	})
	same(Consent.GetStartedTarget(), "Tad Alt")
end)

test("a target that was switched away from doesn't come back", function(world)
	--pressed Start for Blue Main, then went back to Tad Alt without pressing it: nothing was being spent
	local values = { autopilot = true, autopilot_target = "Pick One" }
	load_autopilot_start(world, values, "Blue Main")
	same(values.autopilot_target, "Pick One")
end)

--- The autopilot texts for a started account that has things waiting for the player
local function load_overview(world, values, stuck)
	local labels = {}
	local nothing = function() end
	local config = new_config(values)
	config.GetUpdateEvent = function(id)
		return function(text)
			labels[id] = text
		end
	end
	local Overview = world.Load("features/autopilot/overview", {
		["@s/core/config"] = config,
		["@s/features/autopilot"] = {
			State = { CanSwitch = false, Ready = false },
			GetStuck = function()
				return table.clone(stuck)
			end,
			GetStarRanks = function()
				return {}
			end,
		},
		["@s/features/autopilot/consent"] = {
			IsStarted = function()
				return true
			end,
		},
		["@s/features/autopilot/limits"] = {
			GetKeptHoney = function()
				return 0
			end,
			GetKeptTickets = function()
				return 0
			end,
		},
		["@s/features/autopilot/targets"] = {
			Get = function()
				return { Name = "Blue Main", Info = "" }
			end,
		},
		["@s/features/autopilot/bees"] = {
			Get = function()
				return { {}, {}, {} }
			end,
		},
		["@s/features/autopilot/health"] = {
			GetDisabled = function()
				return { "Blender" }
			end,
		},
		["@s/features/autopilot/report"] = {
			GetDecisions = function()
				return { "Farming Clover Field for SecretMain and PlayerName" }
			end,
		},
		["@s/utils/constants/autopilot_choices"] = { NoTarget = "Pick One", SpeedInfo = {}, RuleInfo = {} },
		["@s/build_title"] = "Atlas Autopilot v0.28.0",
		["@s/services"] = { LocalPlayer = { Name = "PlayerName" } },
	})
	return Overview, labels
end

test("Home says when something needs the player", function(world)
	local values = { autopilot = true, autopilot_target = "Blue Main" }
	local stuck = {}
	local Overview, labels = load_overview(world, values, stuck)
	Overview.UpdateInfo()
	same(labels.autopilot_headline, "Working towards: Blue Main")
	table.insert(stuck, "a quest")
	Overview.UpdateInfo()
	same(labels.autopilot_headline, "Working towards: Blue Main. 1 thing needs you, see Needs You.")
end)

test("the help text has what's needed and no usernames", function(world)
	local values = { autopilot = true, autopilot_target = "Blue Main", autopilot_main = "SecretMain" }
	local Overview = load_overview(world, values, { "a quest" })
	local text = Overview.GetHelp()
	for _, wanted in
		{
			"Atlas Autopilot v0.28.0",
			"Target: Blue Main",
			"Started: yes",
			"Bees: 3",
			"a quest",
			"Blender",
			"Clover Field",
		}
	do
		assert(string.find(text, wanted, 1, true), `{wanted} is missing:\n{text}`)
	end
	for _, private in { "SecretMain", "PlayerName" } do
		assert(not string.find(text, private, 1, true), `{private} is in it:\n{text}`)
	end
end)

test("a guiding field from an older release stays picked", function(world)
	local values = { autopilot_star_field = { ["Pine Tree Forest"] = true } }
	local config = new_config(values)
	config.Defaults = { autopilot_star_field = { ["Pine Tree Forest"] = true } }
	config.Sliders = {}
	local Files = world.Load("features/config/files", {
		["@s/core/config"] = config,
		["@s/state"] = {},
		["@s/movement/field"] = { FieldNames = {} },
	})
	Files.Import({ autopilot_star_field = "Spider Field" }, "default")
	same(values.autopilot_star_field["Spider Field"], true)
	same(values.autopilot_star_field["Pine Tree Forest"], nil)
end)

test("locked fields can be picked for the guiding star", function(world)
	local Field = world.Load("movement/field", {})
	assert(table.find(Field.EveryField, "Pepper Patch"), "Pepper Patch is missing")
	assert(table.find(Field.EveryField, "Coconut Field"), "Coconut Field is missing")
	same(#Field.EveryField, 17)
end)

test("every guiding field is blocked and only those are opened again", function(world)
	local lists = { "follow_fields_bl", "sprouts_fields_bl", "puffs_fields_bl", "guidingfieldsbl" }
	local values = {}
	for _, id in lists do
		values[id] = { ["Rose Field"] = true }
	end
	local GetSettings = world.Load("features/autopilot/settings", {
		["@s/core/config"] = new_config(values),
		["@s/features/autopilot/plan"] = {
			CanFight = function()
				return false
			end,
		},
		["@s/utils/constants/planters/quest_planters"] = {},
		["@s/utils/constants/planters/planter_names"] = {},
	}, {
		isfile = function(path)
			return string.find(path, "_autopilot_star_", 1, true) ~= nil
		end,
		readfile = function()
			return "{}"
		end,
	})
	local function apply(star_fields)
		local new = GetSettings({
			Stage = "Mid",
			Level = 8,
			Bees = 25,
			Main = "",
			Bosses = {},
			Learned = {},
			Color = "Blue",
			Speed = "Fast",
			Dry = false,
			WantsMoonCharms = false,
			StarFields = star_fields,
		})
		for _, id in lists do
			values[id] = new[id]
		end
	end
	apply({ ["Pepper Patch"] = true, ["Spider Field"] = true, ["Rose Field"] = true })
	for _, id in lists do
		for _, field in { "Pepper Patch", "Spider Field", "Rose Field" } do
			same(values[id][field], true, `{field} in {id}`)
		end
	end
	apply({ ["Spider Field"] = true })
	same(values.sprouts_fields_bl["Pepper Patch"], nil, "Pepper Patch after unpicking it")
	same(values.sprouts_fields_bl["Spider Field"], true, "Spider Field")
	apply(nil)
	same(values.sprouts_fields_bl["Spider Field"], nil, "Spider Field for another target")
	same(values.sprouts_fields_bl["Rose Field"], true, "the player's own field")
end)

test("only the same version is saved as the last good one", function(world)
	local function saved(running, downloaded)
		local files = { ["atlas/autopilot_new.luau"] = `return "{downloaded}"` }
		local Boot = world.Load("features/autopilot/boot", { ["@s/build_title"] = running }, {
			isfile = function(path)
				return files[path] ~= nil
			end,
			readfile = function(path)
				return files[path]
			end,
			writefile = function(path, text)
				files[path] = text
			end,
		})
		Boot.Finish()
		return files["atlas/autopilot.luau"] ~= nil
	end
	same(saved("Atlas Autopilot v0.3.1", "Atlas Autopilot v0.3.1"), true, "the same version")
	same(saved("Atlas Autopilot v0.3.1", "Atlas Autopilot v0.3.10"), false, "a newer version")
end)

test("an account without bees doesn't stand at the hive converting", function(world)
	local function converted(bees)
		local Manager = new_manager()
		local presses = 0
		local phase = { Value = "Idle" }
		local bag = 100
		world.Services.RunService = {
			Heartbeat = {
				Wait = function()
					return world.Wait()
				end,
			},
		}
		local config = new_config({
			convert_honey = true,
			convert_honey_at = 95,
			convert_allowed_instants = {},
		})
		world.Services.LocalPlayer = {
			FindFirstChild = function()
				return true
			end,
			Honeycomb = { Value = { Phase = phase, Platform = { Value = {} } } },
			SpawnPos = { Value = { Position = Vector3.new() } },
		}
		world.Load("tasks/farm/convert", {
			["@s/core/manager"] = Manager,
			["@s/core/config"] = config,
			["@s/state"] = { Context = {}, Console = console, Character = {}, Root = { Position = Vector3.new() } },
			["@s/movement"] = {
				Move = function()
					return true
				end,
			},
			["@s/features/instant_convert"] = {
				GetBagPercentage = function()
					return bag
				end,
			},
			["@s/remotes"] = {
				Cache = function()
					return { PlayerActiveTimes = {}, Eggs = {} }
				end,
				GetBuffInfo = function() end,
				StatTools = {
					CountBees = function()
						return bees
					end,
				},
				Button = function()
					presses += 1
					--only bees turn pollen into honey
					bag = if bees > 0 then 0 else bag
					assert(presses < 5, "it never stops converting")
				end,
			},
		}, {
			workspace = {
				GetServerTimeNow = function()
					return world.Now
				end,
			},
		})
		return Manager.Tasks.convert({}), presses
	end
	local result, presses = converted(0)
	same(result, true, "goes on without bees")
	same(presses, 0, "presses without bees")
	result, presses = converted(1)
	same(presses, 1, "presses with a bee")
end)

test("jelly for later leaves the honey for the goal", function(world)
	local futures = { { Needs = { Raw = { RoyalJelly = 5000 }, Crafts = {} } } }
	local goal =
		{ Name = "Cobalt Guard", Total = 200e6, Honey = 200e6, Needs = { Raw = { Blueberry = 1 }, Crafts = {} } }
	local function bought(honey)
		local account = { Honey = honey, Income = 670e6, Eggs = {}, Futures = futures, Goal = goal }
		return new_progression(world, account).RoyalJelly
	end
	same(bought(215e6), nil, "jelly when it would take the honey for the goal")
	assert((bought(1e9) or 0) > 0, "no jelly with enough honey for both")
end)

test("what was bought isn't a drop of the field", function(world)
	local Stats = world.Load("features/autopilot/stats", {})
	Stats.AddBought("RoyalJelly", 200, 200e6, "RoyalJelly")
	local got = { RoyalJelly = 203, Blueberry = 5 }
	Stats.TakeBought(got)
	same(got.RoyalJelly, 3, "jelly")
	same(got.Blueberry, 5, "blueberries")
	same(Stats.Period.Counts.Spent.RoyalJelly, 200e6, "honey spent")
	got = { RoyalJelly = 4 }
	Stats.TakeBought(got)
	same(got.RoyalJelly, 4, "jelly of the next sample")
end)

test("a dialog goes on after an error of the game", function(world)
	local clicks, logged = 0, 0
	local dialog = { Visible = true, TextBox = { Text = "hi" }, OptionFrame = { Visible = false } }
	dialog.ButtonOverlay = { MouseButton1Click = "click" }
	world.Services.LocalPlayer =
		{ PlayerGui = { ScreenGui = { NPC = dialog }, Camera = { Controllers = { NPC = {} } } } }
	world.Services.RunService = {
		Heartbeat = {
			Wait = function()
				return world.Wait()
			end,
		},
	}
	local Dialog = world.Load("features/dialog", {
		["@s/state"] = {
			Context = {},
			Console = {
				Log = function()
					logged += 1
				end,
				Warn = function() end,
			},
		},
		["@s/remotes/secure_call"] = function()
			clicks += 1
			if clicks == 1 then
				error("SparkleBox is not a valid member of Model")
			end
			dialog.Visible = false
		end,
	}, {
		getconnections = function()
			return { { Function = function() end } }
		end,
	})
	same(Dialog.Run(), true, "finished")
	same(clicks, 2, "clicks")
	same(logged, 1, "lines in the log")
end)

--- A hive for the planner, `types` says how many of each
local function plan_bees(types: { [string]: number }, level: number, rarities: { [string]: string })
	local bees = {}
	for name, amount in types do
		for _ = 1, amount do
			local i = #bees
			table.insert(bees, {
				X = i % 5 + 1,
				Y = i // 5 + 1,
				Type = name,
				Level = level,
				Rarity = rarities[name] or "Rare",
				Gifted = false,
				Mutations = {},
				Beequip = false,
			})
		end
	end
	return bees
end

test("a red hive stays red when it gets a new slot", function(world)
	local bees = plan_bees({ Bubble = 47 }, 18, {})
	local config = new_config({
		autopilot_target = "Red Main",
		autopilot_convert = true,
		autopilot_star_field = {},
	})
	local Plan = world.Load("features/autopilot/plan", {})
	local Targets = world.Load("features/autopilot/targets", {})
	local Autopilot = world.Load("features/autopilot", {
		["@s/core/config"] = config,
		["@s/features/autopilot/plan"] = Plan,
		["@s/features/autopilot/targets"] = Targets,
		["@s/features/autopilot/model"] = { Gear = {} },
		["@s/features/autopilot/bees"] = {
			Get = function()
				return bees
			end,
		},
		["@s/features/autopilot/shop"] = {
			Find = function(name)
				return { Name = name }
			end,
			Owns = function()
				return true
			end,
		},
		["@s/features/wind_shrine"] = { Planned = {} },
	})
	Autopilot.Reset()
	same(Autopilot.GetTarget().Color, "Red", "color with 47 bees at level 18")

	--a new slot always starts with a level 1 bee, and a red hive has three more slots than a blue one
	table.insert(bees, plan_bees({ Bubble = 1 }, 1, {})[1])
	Autopilot.Reset()
	same(Autopilot.GetTarget().Color, "Red", "color after the first egg in a new slot")
end)

test("treats for levels leave the honey that has to stay", function(world)
	local bought = 0
	local manager = new_manager()
	local config = new_config({
		autopilot = true,
		hive_buy_treats = true,
		hive_lvl_up = true,
		hive_target_lvl = 10,
	})
	local services = setmetatable({
		LocalPlayer = {
			CoreStats = { Honey = { Value = 101e9 } },
			SpawnPos = { Value = { Position = 0 } },
		},
		WaitWhile = world.WaitWhile,
	}, { __index = world.Services })
	world.Load("tasks/main/hive", {
		["@s/services"] = services,
		["@s/core/manager"] = manager,
		["@s/core/config"] = config,
		["@s/state"] = { Context = {}, Console = console },
		["@s/movement"] = {
			Move = function()
				return true
			end,
		},
		--1b has to stay, and nothing else is planned
		["@s/features/autopilot"] = { State = { LevelBudget = 100e9 } },
		["@s/features/autopilot/shop"] = {
			GetHoney = function()
				return 100e9
			end,
		},
		["@s/features/hive"] = {
			TREAT_PRICE = 10000,
			Refresh = function()
				return { Eggs = { Treat = bought } }
			end,
			GetBees = function()
				return if bought > 0 then {} else { { X = 1, Y = 1, Level = 9, Bond = 0 } }
			end,
			GetTreats = function()
				return 1000
			end,
			GetTotalTreats = function()
				return 1e9
			end,
			UpdateMultiplier = function() end,
			UpdateLabel = function() end,
		},
		["@s/remotes"] = {
			Event = {
				ItemPackageEvent = function(_, pack)
					bought = pack.Amount
					return true
				end,
			},
		},
	})
	manager.Tasks.hive({})
	same(bought > 0, true, "bought any")
	same(bought * 10000 <= 100e9, true, `{bought * 10000 / 1e9}b spent of 100b`)
end)

test("a rejoin doesn't turn the helpers back into the growing hive", function(world)
	local Plan = world.Load("features/autopilot/plan", {})
	local Targets = world.Load("features/autopilot/targets", {})
	local target = Targets.Get("Tad Alt")
	local types = table.clone(target.Growth)
	local rarities = { Tadpole = "Mythic", Festive = "Event" }
	--a full hive with two mythic bees and nothing that the growing hive could give up
	types.Tadpole = 2
	types.Bubble += 1
	Plan.SetTarget(target, {})
	local count = 0
	for _, amount in types do
		count += amount
	end
	types.Tadpole += 45 - count
	types.Bubble -= 1
	local bees = plan_bees(types, 12, rarities)
	while #bees < 45 do
		table.insert(bees, plan_bees({ Tadpole = 1 }, 12, rarities)[1])
	end
	Plan.SetPhase(bees)
	same(Plan.GetPhase(), "Final", "phase of the full hive")

	--the final one wants a Rage Bee and no Baby Bees
	for _, bee in bees do
		if bee.Type == "Baby" then
			bee.Type = "Rage"
			break
		end
	end
	Plan.SetPhase(bees)
	same(Plan.GetPhase(), "Final", "phase after the first helper")

	Plan.SetTarget(target, {})
	Plan.SetPhase(bees)
	same(Plan.GetPhase(), "Final", "phase after a rejoin")
end)

test("the Tabby Bee of a planned combo isn't a spare one", function(world)
	local Plan = world.Load("features/autopilot/plan", {})
	local Targets = world.Load("features/autopilot/targets", {})
	local rarities = { Tabby = "Event", Bear = "Event", Puppy = "Event", Buoyant = "Mythic", Cobalt = "Event" }
	for name, kept in { ["Blue Main"] = true, ["Tide Account"] = true, ["Tad Alt"] = false } do
		Plan.SetTarget(Targets.Get(name), {})
		local bees = plan_bees({ Tabby = 1, Bear = 1, Puppy = 1, Cobalt = 1, Buoyant = 43 }, 15, rarities)
		Plan.SetPhase(bees)
		if name ~= "Tad Alt" then
			same(Plan.GetPhase(), "Final", "phase")
		end
		local spare = {}
		for _, bee in Plan.GetSpareBees(bees, "Everything") do
			spare[bee.Type] = true
		end
		if kept then
			same(spare.Tabby, nil, `{name} gives up Tabby Bee`)
			same(spare.Cobalt, true, `{name} gives up Cobalt Bee`)
		end
	end
end)

test("red gear isn't saved for behind the closed Red HQ gate", function(world)
	--both gates have the same name in the game, and the first one wants 250 quests of Riley Bee
	local function gate(reqs)
		return {
			Name = "Red HQ Gate",
			FindFirstChild = function(_, name)
				return if name == "Requirements" then { Reqs = reqs } else nil
			end,
		}
	end
	local gates = { gate("250 quests"), gate("4 red bees") }
	local open = false
	local stubs = {
		["@s/remotes"] = {
			StatTools = {
				CountBees = function()
					return 20
				end,
				CheckReqs = function(_, reqs)
					return reqs == "4 red bees" and open
				end,
			},
			IsGateOpen = function(name)
				return name == "Red HQ" and open
			end,
		},
	}
	local Shop = world.Load("features/autopilot/shop", stubs, {
		workspace = {
			FindFirstChild = function()
				return {
					FindFirstChild = function(_, name)
						for _, child in gates do
							if child.Name == name then
								return child
							end
						end
						return nil
					end,
				}
			end,
			Shops = {
				GetChildren = function()
					return {}
				end,
			},
		},
	})
	local item = { Name = "Elite Red Guard", Shop = { Name = "RedHQ" }, Pack = {} }
	same(Shop.CanReach(item, {}), false, "with three red types")
	open = true
	same(Shop.CanReach(item, {}), true, "with four")
end)

test("a memory match leaves the honey that has to stay", function(world)
	local honey, kept = 1.02e9, 1e9
	local config = new_config({ autopilot = true })
	local function toy(category, amount)
		local values = {
			Cooldown = 3600,
			CostCategory = category,
			CostAmount = amount,
		}
		return {
			FindFirstChild = function(_, name)
				return if values[name]
					then {
						Value = values[name],
						IsA = function()
							return true
						end,
					}
					else nil
			end,
		}
	end
	local Toys = world.Load("features/toys", {
		["@s/services"] = setmetatable({
			LocalPlayer = { CoreStats = { Honey = { Value = honey } } },
			Lighting = { ClockTime = 12 },
			WaitWhile = world.WaitWhile,
			RunService = world.Services.RunService,
		}, { __index = world.Services }),
		["@s/core/config"] = config,
		["@s/state"] = { Context = {}, Bees = 50, Humanoid = { WalkSpeed = 40 } },
		["@s/features/autopilot/limits"] = {
			GetKeptHoney = function()
				return kept
			end,
		},
		["@s/remotes"] = {
			IsMobReady = function()
				return false
			end,
			IsGateOpen = function()
				return true
			end,
			--the button only looks at all honey
			Button = function()
				return "Spend honey", nil, false
			end,
		},
	}, {
		workspace = {
			GetServerTimeNow = function()
				return 1e9
			end,
		},
	})
	local data = { Eggs = {}, ToyTimes = {} }
	same(Toys.GetCooldown("Extreme Memory Match", toy("Honey", 25e6), data) > 0, true, "25m of 20m left alone")
	same(Toys.GetCooldown("Mega Memory Match", toy("Honey", 5e5), data), 0, "500k of 20m")
	same(Toys.GetCooldown("Winter Memory Match", toy("Eggs", 1e8), data), 0, "one that costs something else")
	config.State.autopilot = false
	same(Toys.GetCooldown("Extreme Memory Match", toy("Honey", 25e6), data), 0, "without autopilot")
end)

test("no hive slot is bought while the bees are left alone", function()
	const SimWorld = require("./sim/world")
	local function get_queue(leave)
		const sim = SimWorld({ Seed = 1 })
		const account = sim.Account
		for i = 0, 29 do
			local x, y = `x{i % 5 + 1}`, `y{i // 5 + 1}`
			account.Honeycomb[x] = account.Honeycomb[x] or {}
			account.Honeycomb[x][y] =
				{ Type = "Bubble", Lvl = 8, Bond = 100000, Mood = 0.5, Energy = 20, Birth = 1.7e9, Traits = {} }
		end
		account.UnlockedCells = 30
		account.Honey = 5e9
		sim.Sync()
		const State = sim.Load("@s/core/config").State
		State.autopilot, State.autopilot_target, State.autopilot_leave = true, "Blue Main", leave
		const Autopilot = sim.Load("@s/features/autopilot")
		Autopilot.Refresh()
		local found = false
		for _, offer in Autopilot.State.Queue do
			found = found or offer.Name == "Hive Slot"
		end
		return found
	end
	same(get_queue({}), true, "normally it wants the next slot")
	--nothing would ever hatch in it
	same(get_queue({ ["Changing Bees"] = true }), false, "with the bees left alone")
end)

if failed > 0 then
	print(`{failed} failed`)
	process.exit(1)
end
