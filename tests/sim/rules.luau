--!nocheck
-- Lists what the game's own files say about gates, shops, toys, mobs and hive slots:  lune run tests/sim/rules.luau
local Instances = require("../fake_game/instance")
local Game = require("../fake_game")({ Files = {}, Bees = 50, Level = 20, Honey = 1e15 })
local game = Instances.Game
local storage = game.ReplicatedStorage
local workspace = game.Workspace
Game.Require(storage.ClientStatCache):Update()
local data = Game.Require(storage.ClientStatCache):Get()
local ItemPackages = Game.Require(storage.ItemPackages)

local function show(value, depth: number?): string
	if type(value) == "function" then
		return "fn"
	elseif type(value) ~= "table" then
		return tostring(value)
	end
	local parts = {}
	for key, child in value do
		table.insert(parts, if type(key) == "number" then show(child) else `{key}={show(child)}`)
	end
	table.sort(parts)
	return `\{{table.concat(parts, " ")}\}`
end
local function value_of(parent, name)
	local child = parent:FindFirstChild(name)
	local ok, value = pcall(function()
		return child.Value
	end)
	return if child and ok then value else nil
end

print("# gates")
for _, gate in workspace.Gates:GetChildren() do
	local module = gate:FindFirstChild("Requirements")
	local ok, reqs = pcall(Game.Require, module)
	print(gate.Name, if ok then show(reqs) else "?")
end
for _, child in workspace:GetDescendants() do
	if child.Name == "HideRequirements" then
		local ok, reqs = pcall(Game.Require, child)
		print("toy gate", child.Parent.Name, if ok then show(reqs) else "?")
	end
end

print("# shops")
for _, shop in workspace.Shops:GetChildren() do
	local items = shop:FindFirstChild("Items")
	for _, item in if items and not shop:FindFirstChild("PlaceType") then items:GetChildren() else {} do
		local pack = {
			Category = value_of(item, "ItemCategory"),
			Type = value_of(item, "ItemType"),
			Amount = value_of(item, "ItemAmount") or 1,
		}
		local ok, cost = pcall(ItemPackages.GetCost, pack, data)
		local has, reqs = pcall(ItemPackages.PurchaseRequirements, pack, data)
		print(shop.Name, item.Name, if ok then show(cost) else "?", if has and reqs then `needs {show(reqs)}` else "")
	end
end

print("# toys")
for _, toy in workspace.Toys:GetChildren() do
	local parts = {}
	for _, child in toy:GetChildren() do
		if string.find(child.ClassName, "Value") then
			table.insert(parts, `{child.Name}={child.Value}`)
		elseif child.ClassName == "ModuleScript" then
			local ok, result = pcall(Game.Require, child)
			table.insert(parts, `{child.Name}={if ok then string.sub(show(result), 1, 160) else "?"}`)
		end
	end
	print(toy.Name, table.concat(parts, " "))
end

print("# mobs")
for _, spawner in workspace.MonsterSpawners:GetChildren() do
	print(
		spawner.Name,
		value_of(spawner, "MonsterType"),
		value_of(spawner, "Cooldown"),
		value_of(spawner, "TimerLabel")
	)
end

print("# hive slots")
local total = 0
for slot = 26, 50 do
	data.UnlockedCells = slot - 1
	data.Totals.Purchases.HiveSlots = slot - 26
	local cost = ItemPackages.GetCost({ Category = "HiveSlot", Amount = 1 }, data)
	total += if cost then cost.Amount else 0
	print(slot, if cost then string.format("%.4g", cost.Amount) else "?", string.format("%.4g", total))
end
