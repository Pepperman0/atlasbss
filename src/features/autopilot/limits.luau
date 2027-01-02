-- What autopilot may use and change. Everything that spends something or replaces a bee asks here first.
const Types = require("@s/types")
const Config = require("@s/core/config")
const StateConfig = Config.State
const Player = require("@s/services").LocalPlayer

const SLOTS_PATH = `atlas/_autopilot_slots_{Player.UserId}.txt`
const SAVE_ITEMS: { [string]: string } = {
	["Mythic Eggs"] = "Mythic",
	["Star Eggs"] = "Star",
	["Star Treats"] = "StarTreat",
	["Star Jelly"] = "StarJelly",
	["Atomic Treats"] = "AtomicTreat",
	["Diamond Eggs"] = "Diamond",
	["Gold Eggs"] = "Gold",
	["Silver Eggs"] = "Silver",
	["Royal Jelly"] = "RoyalJelly",
	["Slot-Swappers"] = "Slot-Swapper",
	["Turpentine"] = "Turpentine",
	["Super Smoothies"] = "SuperSmoothie",
	["Purple Potions"] = "PurplePotion",
	["Glitter"] = "Glitter",
	["Loaded Dice"] = "LoadedDice",
	["Magic Beans"] = "MagicBean",
	["Gumdrops"] = "Gumdrops",
	["Translators"] = "Translator",
}

--what a switch in "Leave These Alone" turns off, by the name that the rest of autopilot skips it with
const PARTS: { [string]: { string } } = {
	["Changing Bees"] = {
		"hatch",
		"roll",
		"roll_mythic",
		"roll_gifted",
		"Gifted Types",
		"gift",
		"mutate",
		"swap",
		"quest_bees",
		"Basic",
	},
	["Gifting And Mutating"] = { "gift", "roll_gifted", "mutate", "StarTreat" },
	["Beequips"] = { "beequip" },
	["Feeding Treats"] = { "Bee Levels" },
	["Hive Slots"] = { "Hive Slot" },
	["Star Amulets"] = { "star_reroll" },
	["Blender"] = { "blender" },
	["Boost Items"] = { "boosts", "Boosts" },
	["Wind Shrine"] = { "shrine" },
	["Gear"] = {},
	["Planters"] = {},
	["Stickers"] = {},
	["Presents"] = {},
	["Quests"] = {},
	["Mobs And Bosses"] = {},
}

const part_of: { [string]: { string } } = {}
for part, names in PARTS do
	for _, name in names do
		const list = part_of[name] or {}
		table.insert(list, part)
		part_of[name] = list
	end
end

export type BeeRule = "Only If Needed" | "Keep Gifted And Event Bees" | "Only Use New Slots" | "Replace Freely"

--- True when the player told autopilot to leave a whole part alone
const function IsPartOff(part: string): boolean
	const off = StateConfig.autopilot_leave
	return off ~= nil and off[part] == true
end

--- The same for one thing in the plan
const function IsOff(name: string): boolean
	for _, part in part_of[name] or {} do
		if IsPartOff(part) then
			return true
		end
	end
	return string.find(name, "Amulet Generator", 1, true) ~= nil and IsPartOff("Star Amulets")
end

const MULTIPLIERS: { [string]: number? } = {
	k = 1e3,
	thousand = 1e3,
	m = 1e6,
	mil = 1e6,
	million = 1e6,
	b = 1e9,
	bn = 1e9,
	bil = 1e9,
	billion = 1e9,
	t = 1e12,
	tn = 1e12,
	trillion = 1e12,
	qd = 1e15,
}

--- 500m, 1.5 billion or a plain number
const function ParseNumber(text: unknown): number
	if type(text) == "number" then
		return math.max(0, text)
	elseif type(text) ~= "string" then
		return 0
	end

	local clean = string.lower((string.gsub(text, "[%s_]", "")))
	--1,5b is one and a half, 1,500 is a thousand and a half
	clean = string.gsub(clean, "^(%d*),(%d%d?)(%a*)$", "%1.%2%3")
	clean = string.gsub(clean, ",", "")
	const plain = tonumber(clean)
	if plain and plain == plain then
		return math.max(0, plain)
	end
	const number, suffix = string.match(clean, "^(%d*%.?%d+)(%a*)$")
	const value = tonumber(number or "")
	const multiplier = if suffix == "" then 1 else MULTIPLIERS[suffix or "?"]
	return if value and multiplier then value * multiplier else 0
end

--- Honey that is never spent
const function GetKeptHoney(): number
	return ParseNumber(StateConfig.autopilot_keep_honey)
end

const function GetKeptTickets(): number
	return ParseNumber(StateConfig.autopilot_keep_tickets)
end

--- The inventory without everything that has to stay. Nothing is copied as long as there are no limits.
const function GetEggs(data: Types.ClientStatCache): { [string]: number? }
	const eggs = data.Eggs :: { [string]: number? }
	const tickets = GetKeptTickets()
	const kept = StateConfig.autopilot_keep_items
	if tickets <= 0 and (kept == nil or next(kept) == nil) then
		return eggs
	end

	const left = table.clone(eggs)
	for name, item in SAVE_ITEMS do
		if kept and kept[name] then
			left[item] = 0
			left[`Gifted{item}`] = 0
		end
	end
	left.Ticket = math.max(0, (left.Ticket or 0) - tickets)
	return left
end

--- False when an item has to stay, even when something that isn't planned wants it
const function CanUse(item: string): boolean
	const kept = StateConfig.autopilot_keep_items
	for name, other in SAVE_ITEMS do
		if kept and kept[name] and (item == other or item == `Gifted{other}`) then
			return false
		end
	end
	return true
end

--a slot with a star had a gifted, mutated or event bee at the start
local own_slots: { [string]: ("Plain" | "Special")? }?

const function save_slots(slots: { [string]: ("Plain" | "Special")? })
	const list: { string } = {}
	for slot, kind in slots do
		table.insert(list, if kind == "Special" then slot .. "*" else slot)
	end
	pcall(writefile, SLOTS_PATH, table.concat(list, " "))
end

const function load_slots(): { [string]: ("Plain" | "Special")? }?
	const ok, text = pcall(function(): string?
		return if isfile(SLOTS_PATH) then readfile(SLOTS_PATH) else nil
	end)
	if not ok or not text or text == "" then
		return nil
	end

	const slots: { [string]: ("Plain" | "Special")? } = {}
	for slot, star in string.gmatch(text, "(%d+,%d+)(%*?)") do
		slots[slot] = if star == "*" then "Special" else "Plain"
	end
	return slots
end

--these protect the bees that were there at the start. What autopilot gifts later is its own, otherwise the hive would
--fill up with bees that can't be replaced and the target could never be finished.
const OWN_RULES: { [string]: boolean? } = { ["Only Use New Slots"] = true, ["Keep Gifted And Event Bees"] = true }

type HiveBee = { Type: string?, Traits: { string }?, Mutas: { [string]: unknown }? }

--- Remembers which slots have a bee right now
const function UpdateOwnSlots(honeycomb: Types.Honeycomb, is_special: (HiveBee) -> boolean)
	if not OWN_RULES[StateConfig.autopilot_rule] then
		if own_slots then
			own_slots = nil
			pcall(writefile, SLOTS_PATH, "")
		end
		return
	end

	own_slots = own_slots or load_slots()
	if own_slots then
		return
	end

	const slots: { [string]: ("Plain" | "Special")? } = {}
	for column, bees in honeycomb do
		for row, bee in bees do
			if bee.Type and bee.Type ~= "Empty" then
				const slot = `{string.sub(column, 2)},{string.sub(row, 2)}`
				slots[slot] = if is_special(bee) then "Special" else "Plain"
			end
		end
	end
	--stats that haven't loaded yet would leave every bee unprotected
	if next(slots) then
		own_slots = slots
		save_slots(slots)
	end
end

local locked_text = ""
const locked_slots: { [string]: boolean? } = {}

const function is_locked_slot(slot: string): boolean
	const text = tostring(StateConfig.autopilot_lock_slots or "")
	if text ~= locked_text then
		locked_text = text
		table.clear(locked_slots)
		for column, row in string.gmatch(text, "(%d+)%s*,%s*(%d+)") do
			locked_slots[`{tonumber(column)},{tonumber(row)}`] = true
		end
	end
	return locked_slots[slot] == true
end

--- Everything that is in the hive now counts as the player's again
const function ResetOwnSlots()
	own_slots = nil
	pcall(writefile, SLOTS_PATH, "")
end

--- Two bees traded places, so what protects them has to move as well
const function OnSwap(from_x: number, from_y: number, to_x: number, to_y: number)
	const from, to = `{from_x},{from_y}`, `{to_x},{to_y}`

	const own = own_slots
	if own and own[from] ~= own[to] then
		own[from], own[to] = own[to], own[from]
		save_slots(own)
	end

	if is_locked_slot(from) ~= is_locked_slot(to) then
		locked_slots[from], locked_slots[to] = locked_slots[to], locked_slots[from]
		const list: { string } = {}
		for slot, is_locked in locked_slots do
			if is_locked then
				table.insert(list, slot)
			end
		end
		table.sort(list)
		locked_text = table.concat(list, " ")
		Config.Set("autopilot_lock_slots", locked_text)
	end
end

--- True when a bee must never be replaced. `special` means gifted, mutated or an event bee.
const function IsLocked(x: number, y: number, bee_type: string, special: boolean): boolean
	const slot = `{x},{y}`
	const types = StateConfig.autopilot_lock_types
	if types and types[bee_type] or is_locked_slot(slot) or IsPartOff("Changing Bees") then
		return true
	end

	const rule = StateConfig.autopilot_rule
	if not OWN_RULES[rule] then
		return false
	end
	--without the list nothing is known, so everything stays
	const own = own_slots
	if rule == "Only Use New Slots" then
		return own == nil or own[slot] ~= nil
	end
	return special and (own == nil or own[slot] == "Special")
end

const items: { string } = {}
for name in SAVE_ITEMS do
	table.insert(items, name)
end
table.sort(items)

return {
	IsPartOff = IsPartOff,
	IsOff = IsOff,
	ParseNumber = ParseNumber,
	GetKeptHoney = GetKeptHoney,
	GetKeptTickets = GetKeptTickets,
	GetEggs = GetEggs,
	CanUse = CanUse,
	UpdateOwnSlots = UpdateOwnSlots,
	IsLocked = IsLocked,
	OnSwap = OnSwap,
	ResetOwnSlots = ResetOwnSlots,
}
