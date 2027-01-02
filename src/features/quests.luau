const Types = require("@s/types")
const FieldNames = require("@s/movement/field").FieldNames
const Items = require("@s/listeners/state").Items

const Config = require("@s/core/config")
const StateConfig = Config.State
const ConfigValues = Config.Values

const SecureCall = require("@s/remotes/secure_call")
const ReplicatedStorage = require("@s/services").ReplicatedStorage

const ReadExtra = require("@s/features/quest_extras")
const Remotes = require("@s/remotes")
const Cache = Remotes.Cache

export type QuestData = {
	Title: string,
	--name in the game files, titles can be the same for two quests
	Name: string?,
	Description: string,
	Theme: string?,

	Type: string,
	Progress: { number }?,
	Amount: number?,
	NPC: string?,
	Repeatable: boolean?,
	Field: string?,
	Color: string?,
	Type2: string?,
	Tool: string?,
	MonsterType: string?,
	Toy: string?,
	Planter: string?,
	Item: string?,
	NectarType: string?,
	--set for tasks that take more than farming
	Extra: Types.QuestExtra?,
}

export type StateQuests = {
	List: { QuestData },
	Priority: { QuestData },
	Planters: { QuestData },
	Puffshrooms: { QuestData },
	--hive combos, bees, stickers and anomalies, only read for autopilot
	Extras: { QuestData },
	--what every open quest still needs that nothing works on
	Stuck: { QuestData },

	Current: QuestData?,
	Tasks: {
		DupedTokens: boolean?,
		Petals: boolean?,
		Blooms: boolean?,
	},
}

const REFRESH_INTERVAL = 0.25
local last_refresh = 0

const StateQuests: StateQuests = {
	List = {},
	Priority = {},
	Planters = {},
	Puffshrooms = {},
	Extras = {},
	Stuck = {},
	Tasks = {},
}

const NPC_CONFIG_KEYS: { [string]: string } = {
	["Mother Bear"] = "quest_motherbear",
	["Panda Bear"] = "quest_pandabear",
	["Science Bear"] = "quest_sciencebear",
	["Dapper Bear"] = "quest_dapperbear",
	Onett = "quest_onett",
	["Spirit Bear"] = "quest_spiritbear",
	["Brown Bear"] = "quest_brownbear",
	["Bucko Bee"] = "quest_buckobee",
	["Riley Bee"] = "quest_rileybee",
	["Honey Bee"] = "quest_honeybee",
	["Polar Bear"] = "quest_polarbear",
	--["Stick Bug"] = "quest_stickbug",
}

const function npc_enabled(npc: string, repeatable: boolean): boolean
	if npc == "Black Bear" then
		return if repeatable then StateConfig.quest_blackbear2 else StateConfig.quest_blackbear
	end

	const key = NPC_CONFIG_KEYS[npc]
	if key then
		return ConfigValues[key] == true
	end

	return string.find(npc, "Gummy Bear", 1, true) ~= nil and StateConfig.quest_gummybear
		or string.find(npc, "Bee Bear", 1, true) ~= nil and StateConfig.quest_beebear
end

const function get_quest_type(task_info: Types.QuestTask): string?
	if task_info.Type == "Collect Pollen" then
		if task_info.Zone == "Ant Field" then
			return StateConfig.quest_ants and "Ant" or nil
		else
			return if StateConfig.quest_pollen then "Farm" else nil
		end
	elseif task_info.Type == "Collect Goo" then
		if task_info.Zone == "Ant Field" then
			return StateConfig.quest_ants and "Ant" or nil
		else
			return if StateConfig.quest_goo then "Goo" else nil
		end
	elseif task_info.Type == "Defeat Monsters" then
		if string.find(task_info.MonsterType, "Ant", 1, true) then
			return StateConfig.quest_ants and "Ant" or nil
		else
			return if StateConfig.quest_mobs then "Mob" else nil
		end
	elseif task_info.Type == "Collect Tokens" then
		if StateConfig.quest_duped_tokens and task_info.Tag == "Duped Ability" then
			return "Duped"
		elseif StateConfig.quest_rage_tokens and task_info.Tag == "Rage" then
			return "Rage"
		elseif StateConfig.quest_planters and task_info.Tag and string.find(task_info.Tag, "Planter", 1, true) then
			return "Planter Tokens"
		end
	elseif task_info.Type == "Use Toy" then
		return if StateConfig.quest_toys then "Toy" else nil
	elseif task_info.Type == "Match Pairs" then
		return if StateConfig.quest_memory_match then "Match" else nil
	elseif task_info.Type == "Donate To Wind Shrine" then
		return if StateConfig.quest_windshrine then "Donate" else nil
	elseif task_info.Type == "Craft Ingredients" then
		return if StateConfig.quest_craft then "Craft" else nil
	elseif task_info.Type == "Share Jelly Beans" then
		return if StateConfig.quest_share_beans then "Share" else nil
	elseif task_info.Type == "Defeat Puffshrooms" then
		return if StateConfig.quest_puffs then "Puffshrooms" else nil
	elseif task_info.Type == "Have Total" then
		const tag = task_info.Tag
		if StateConfig.quest_petals and type(tag) == "table" and tag[1] == "Petals" then
			return "Petals"
		end
	elseif task_info.Type == "Feed Treats" then
		return if StateConfig.quest_items then "Items" else nil
	elseif task_info.Type == "Use Items" then
		if task_info.Item == "RoyalJelly" then
			return if StateConfig.quest_rj then "RJ" else nil
		else
			return if StateConfig.quest_items then "Items" else nil
		end
	elseif task_info.Type == "Have Bees" then
		return if StateConfig.quest_level_bees and task_info.Level then "Level" else nil
	elseif task_info.Type == "Collect Items" then
		return if StateConfig.quest_planters and task_info.Source == "Planter" then "Planter Items" else nil
	elseif task_info.Type == "Collect Nectar" then
		return if StateConfig.quest_planters and task_info.NectarType then "Planter Nectar" else nil
	end

	return nil
end

const function is_current(quest: QuestData): boolean
	const current = StateQuests.Current
	return current ~= nil and quest.Title == current.Title and quest.Description == current.Description
end

--quests that only come once give eggs, jelly and translators, the repeatable ones mostly honey
const CHAINS: { [string]: number? } = {
	["Black Bear"] = 8,
	["Mother Bear"] = 8,
	["Panda Bear"] = 8,
	["Science Bear"] = 8,
	["Dapper Bear"] = 6,
	Onett = 6,
	["Spirit Bear"] = 6,
}

const function get_score(quest: QuestData): number
	local score = 0

	if StateConfig.autopilot and quest.NPC and not quest.Repeatable then
		score += CHAINS[quest.NPC] or 0
	end

	if quest.Type == "Duped" then
		score += 20
	elseif quest.Type2 == "Field" then
		score += 2
	elseif quest.Type2 == "Color" then
		score += 1
	end

	if quest.Type == "Goo" then
		score += 5
	end

	if quest.Tool then
		score += 3
	end

	if StateConfig.quest_xmas_prio and quest.Theme == "Xmas" then
		score += 10
	end

	return score
end

const function compare(a: QuestData, b: QuestData): boolean
	--finish the current quest first
	const current_a, current_b = is_current(a), is_current(b)
	if current_a ~= current_b then
		return current_a
	end

	--todo quest_bear_priority
	const score_a, score_b = get_score(a), get_score(b)
	if score_a ~= score_b then
		return score_a > score_b
	end

	return (a.Amount or math.huge) < (b.Amount or math.huge)
end

const function get_amount(task_info: Types.QuestTask, data: Types.ClientStatCache): number?
	local amount: unknown = (task_info :: any).Amount
	if type(amount) == "function" then
		amount = SecureCall(amount :: any, ReplicatedStorage.Quests, data)
	end
	return if type(amount) == "number" then amount else nil
end

const function Refresh()
	if os.clock() - last_refresh < REFRESH_INTERVAL then
		return
	end

	const data = Cache()
	const list, priority = StateQuests.List, StateQuests.Priority
	const planters, puffshrooms = StateQuests.Planters, StateQuests.Puffshrooms
	const extras, stuck = StateQuests.Extras, StateQuests.Stuck

	table.clear(list)
	table.clear(priority)
	table.clear(planters)
	table.clear(puffshrooms)
	table.clear(extras)
	table.clear(stuck)

	for _, v in data.Quests.Active do
		const quest_data = Remotes.QuestData[v.Name]

		if
			quest_data
			and quest_data.NPC
			and not quest_data.Hidden
			and (StateConfig.quest_xmas and quest_data.Theme == "Xmas" or quest_data.Theme ~= "Xmas")
			and npc_enabled(quest_data.NPC, quest_data.Repeatable)
		then
			local tasks = quest_data.Tasks
			const progress = Remotes.QuestProgress(tasks, data, v.StartValues, quest_data.Name)

			if type(tasks) == "function" then
				tasks = SecureCall(tasks, ReplicatedStorage.Quests, data)
			end

			if type(tasks) == "table" then
				local open = false
				for i, task_prog in progress do
					if task_prog[1] >= 1 then
						continue
					end
					open = true

					const task_info = tasks[i]
					const quest_type = get_quest_type(task_info)

					const extra = if StateConfig.autopilot and not quest_type then ReadExtra(task_info) else nil

					if not quest_type and not extra then
						continue
					end

					local description = task_info.Description
					if type(description) == "function" then
						description = SecureCall(description, ReplicatedStorage.Gui.QuestMenu.QuestMenuData, data)
					end
					if type(description) ~= "string" then
						continue
					end

					local display_name = quest_data.DisplayName
					if display_name then
						if type(display_name) == "function" then
							display_name = SecureCall(display_name, ReplicatedStorage.Gui.QuestMenu.QuestMenuData, data)
						end
						if type(display_name) ~= "string" then
							continue
						end
					end

					const quest: QuestData = {
						Type = quest_type or "Extra",
						Title = display_name or quest_data.Name,
						Name = v.Name,
						Description = description,
						Theme = quest_data.Theme,
						NPC = quest_data.NPC,
						Repeatable = quest_data.Repeatable,
					}

					if extra then
						quest.Extra = extra
						quest.Amount = get_amount(task_info, data)
						quest.Progress = task_prog

						if extra.Kind == "Manual" then
							table.insert(stuck, quest)
						elseif extra.Kind == "Item" then
							quest.Type = "Item"
							quest.Item = extra.Item
							table.insert(list, quest)
						else
							table.insert(extras, quest)
						end
					elseif quest_type == "Farm" or quest_type == "Goo" then
						if StateConfig.quest_tools and task_info.Tag then
							const collector = Remotes.Collectors[task_info.Tag]
							if not collector or collector.Restricted then
								const bee = string.match(tostring(task_info.Tag), "^(%a+) Bee$")
								if StateConfig.autopilot and bee then
									quest.Extra = { Kind = "Bee", Bee = bee }
									table.insert(extras, quest)
								end
								continue
							end

							quest.Tool = task_info.Tag
						end

						const is_zone = task_info.Zone and FieldNames[task_info.Zone] ~= nil
						--goo from anywhere has no color either
						const color = task_info.Color
							or (if StateConfig.autopilot and quest_type == "Goo" and not is_zone then "Any" else nil)

						if not is_zone and not color and not quest.Tool then
							continue
						end

						const amount = get_amount(task_info, data)
						if not amount then
							continue
						end

						quest.Amount = amount
						quest.Progress = task_prog

						if is_zone then
							quest.Type2 = "Field"
							quest.Field = task_info.Zone
						elseif color then
							quest.Type2 = "Color"
							quest.Color = color
						end

						table.insert(list, quest)
					elseif quest_type == "Duped" then
						const field = Items.CorruptedField
						if not field then
							continue
						end

						quest.Field = field
						table.insert(list, quest)
					elseif quest_type == "Petals" then
						const field = if (task_info.Tag[3] == "InByColor" or task_info.Tag[3] == "In")
							then task_info.Tag[4]
							else nil

						const color = if field then task_info.Tag[5] else task_info.Tag[3]

						if field and FieldNames[field] then
							quest.Field = field
							table.insert(list, quest)
						elseif not field and color then
							quest.Color = color
							table.insert(list, quest)
						end
					elseif
						quest_type == "Items"
						and (task_info.Type == "Feed Treats" or string.find(quest.Description, "Feed", 1, true))
					then
						quest.Type = "Feed"
						--any of them counts without one
						quest.Item = task_info.Item or "Treat"
						quest.Amount = get_amount(task_info, data)
						quest.Progress = task_prog
						table.insert(priority, quest)
					elseif quest_type == "Items" then
						if StateConfig.autopilot then
							quest.Extra = { Kind = "Manual", Why = "these have to be used by you" }
							table.insert(stuck, quest)
						end
					elseif
						quest_type == "Craft"
						or quest_type == "Share"
						or quest_type == "RJ"
						or quest_type == "Donate"
					then
						if quest_type == "Donate" then
							quest.Item = task_info.Item
						end
						quest.Amount = get_amount(task_info, data)
						quest.Progress = task_prog
						table.insert(priority, quest)
					elseif quest_type == "Puffshrooms" then
						quest.Field = task_info.Zone
						table.insert(puffshrooms, quest)
					elseif quest_type == "Ant" or quest_type == "Rage" or quest_type == "Match" then
						table.insert(priority, quest)
					elseif quest_type == "Mob" then
						quest.MonsterType = task_info.MonsterType
						table.insert(priority, quest)
					elseif quest_type == "Toy" then
						quest.Toy = task_info.Toy
						table.insert(priority, quest)
					elseif quest_type == "Planter Tokens" then
						const field, count = string.gsub(task_info.Tag, "Planter In ", "")
						if FieldNames[field] then
							quest.Field = field
						elseif count == 0 then
							quest.Planter = task_info.Tag
						end

						if quest.Field or quest.Planter then
							table.insert(planters, quest)
						end
					elseif quest_type == "Planter Items" then
						quest.Item = task_info.Item
						table.insert(planters, quest)
					elseif quest_type == "Planter Nectar" then
						quest.NectarType = task_info.NectarType
						quest.Progress = task_prog
						table.insert(planters, quest)
					end
				end

				--nobody else walks there, his cave is only reached with gumdrops
				if not open and StateConfig.autopilot and string.find(quest_data.NPC, "Gummy Bear", 1, true) then
					const title = quest_data.DisplayName
					const finished: QuestData = {
						Type = "Extra",
						Title = if type(title) == "string" then title else quest_data.Name,
						Name = v.Name,
						Description = "finished",
						NPC = quest_data.NPC,
						Extra = { Kind = "Manual", Why = "hand it in to Gummy Bear" },
					}
					table.insert(stuck, finished)
				end
			end
		end
	end

	last_refresh = os.clock()
	table.sort(list, compare)

	if StateConfig.autopilot then
		const order: { [QuestData]: number } = {}
		for i, quest in priority do
			order[quest] = i - get_score(quest) * 1000
		end
		table.sort(priority, function(a, b)
			return order[a] < order[b]
		end)
	end

	--nectar last
	table.sort(planters, function(a, b)
		return a.Type ~= "Planter Nectar" and b.Type == "Planter Nectar"
	end)
end

const function Reset()
	last_refresh = 0
	StateQuests.Current = nil
	table.clear(StateQuests.Tasks)
end

return {
	State = StateQuests,
	Refresh = Refresh,
	Reset = Reset,
}
