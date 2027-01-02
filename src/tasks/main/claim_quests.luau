const Types = require("@s/types")
const Manager = require("@s/core/manager")

const State = require("@s/state")
const Context = State.Context

const Config = require("@s/core/config")
const StateConfig = Config.State

const Services = require("@s/services")
const Player = Services.LocalPlayer
const WaitWhile = Services.WaitWhile

const Dialogs = require("@s/features/dialog")
const Dialog = Dialogs.Gui
const Limits = require("@s/features/autopilot/limits")
const Report = require("@s/features/autopilot/report")
const Stats = require("@s/features/autopilot/stats")
const Targets = require("@s/features/autopilot/targets")
const Question = Player.PlayerGui.ScreenGui.QuestionBox

const Move = require("@s/movement").Move
const Remotes = require("@s/remotes")

const SecureCall = require("@s/remotes/secure_call")
const Mask = Player.PlayerGui.Camera.Controllers.NPC

const CHECK_INTERVAL = 1
const RETRY_COOLDOWN = 60
const LONG_COOLDOWN = 1800
const MAX_TRIES = 3
--the server needs a moment to take the present
const PRESENT_WAIT = 4

local next_check = 0
const retry_at: { [string]: number? } = {}

const PRESENT = "Present"
const TALK = "Talk"
const GIVE_TEXT = "Give Present"
--present that is being given, it's checked later when something interrupts the dialog
local giving: { Name: string, Before: number }?
local present_at = 0
--npcs that didn't take one even after a few tries
const refused: { [string]: number? } = {}
--how often the same quest or present was tried in a row
local last_try, tries = "", 0

const npc_reqs: { [string]: { Bees: number?, Gate: string? }? } = {
	["Panda Bear"] = { Bees = 5 },
	["Science Bear"] = { Bees = 10 },
	["Dapper Bear"] = { Bees = 10, Gate = "Dapper Shop" },
	["Polar Bear"] = { Bees = 15 },
	["Honey Bee"] = { Bees = 15 },
	["Riley Bee"] = { Bees = 15, Gate = "Red HQ" },
	["Bucko Bee"] = { Gate = "Blue HQ" },
	Onett = { Bees = 30 },
	["Spirit Bear"] = { Bees = 35 },
}

const function is_unlocked(name: string, data: Types.ClientStatCache): boolean
	const reqs = npc_reqs[name]
	if not reqs then
		return true
	end

	if reqs.Bees and State.Bees < reqs.Bees then
		return false
	end

	return not reqs.Gate or Remotes.IsGateOpen(reqs.Gate, data)
end

--- Bee Bear is another npc every year, and the quests of an old one can't be handed in anymore
const function find_npc(name: string): Types.Npc?
	if name ~= "Bee Bear" then
		return Remotes.NPCData[name :: Types.NpcName]
	end

	local found: Types.Npc?
	for _, npc in Remotes.NPCData do
		if npc.DisplayName ~= "Bee Bear" or not npc.Model then
			continue
		end
		if (npc.Expiration or math.huge) > workspace:GetServerTimeNow() then
			return npc
		end
		found = npc
	end

	return if found and not found.Expiration then found else nil
end

const function get_quest_title(name: string): string
	const quest = Remotes.QuestData[name]
	const display_name = if quest then quest.DisplayName else nil
	return if type(display_name) == "string" then display_name else name
end

const function get_active_quest(pool: string, data: Types.ClientStatCache): string?
	for _, active in data.Quests.Active do
		const quest = Remotes.QuestData[active.Name]
		if quest and quest.Pool == pool then
			return active.Name
		end
	end

	return nil
end

const function is_present_offer(event: Types.NpcOverrideEvent?): boolean
	const option = if event and event.Type == "Options" then event.Options[1] else nil
	const text = if option then option.Text else nil
	return type(text) == "string" and string.find(text, GIVE_TEXT, 1, true) ~= nil
end

const function get_ready_quest(npc: Types.Npc, data: Types.ClientStatCache): (string?, string?)
	const index, phase = Remotes.GetNextEventPhase(npc.Name, data)
	const event = if index then npc.Events[index] else nil

	if event and (phase == "Start" or phase == "Finish") then
		if event.Type == "Single Quest" then
			return phase, event.Quest
		elseif event.Type == "Repeat Quest" then
			return phase, get_active_quest(event.QuestPool, data)
		end
	end

	local override, override_phase = Remotes.ResolveOverrideEvent(npc.Name)
	if is_present_offer(override) then
		--quests behind it work too, by talking instead of giving the present
		override, override_phase = Remotes.ResolveOverrideEvent(npc.Name, override)
	end
	if override and override.Type == "Single Quest" and (override_phase == "Start" or override_phase == "Finish") then
		return override_phase, override.Quest
	end

	--some only chat at first, like Brown Bear, and have their quests after that
	if event and event.Type == "Dialogue" and phase == "Ongoing" and npc.Events[assert(index) + 1] then
		return TALK, nil
	end

	return nil, nil
end

const function is_asking_for_stickers(): boolean
	return Question.Visible and Question.Box:FindFirstChild("StickerRow") ~= nil
end

type StickerTaken = {
	Type: string,
	Amount: number,
}

const function get_stickers(quest: string?): string
	const data = Remotes.Cache()
	const stickers = SecureCall(Remotes.StickersTaken, Mask, { CompleteQuest = quest }, data) :: { StickerTaken }?

	if not stickers then
		return "stickers"
	end

	const names: { string } = {}
	for _, sticker in stickers do
		table.insert(names, `{sticker.Amount}x {sticker.Type}`)
	end

	return table.concat(names, ", ")
end

--- Looks if the last present was taken
const function check_present()
	const last = giving
	if not last then
		return
	end
	giving = nil
	Dialogs.Want(nil)

	const start = os.clock()
	while true do
		const data = Remotes.RefreshCache()
		if (data.Eggs.Present or 0) < last.Before then
			--only tries that didn't work count
			last_try, tries = "", 0
			Stats.Count("Presents", last.Name)
			Stats.Present = `{last.Name} took one`
			Report.Event("Gave a present to", last.Name)
			return
		elseif Context.Cancelled or os.clock() - start >= PRESENT_WAIT then
			break
		end
		task.wait(0.5)
	end
	Stats.Present = `{last.Name} didn't take it, the dialog ended with "{string.sub(Dialog.TextBox.Text, 1, 80)}"`
	const console = State.Console
	if console then
		console.Warn("Present:", Stats.Present)
	end
end

const function claim(name: string, npc: Types.Npc, phase: string, quest: string?): boolean
	const model = npc.Model
	const platform = if model then model:FindFirstChild("Platform") else nil

	if not model or not platform or not platform:IsA("BasePart") then
		return false
	end

	const console = assert(State.Console)
	const title = if phase == PRESENT then "a present" elseif quest then get_quest_title(quest) else "quest"
	console.Status(
		nil,
		if phase == PRESENT
			then "Giving"
			elseif phase == TALK then "Talking"
			elseif phase == "Start" then "Starting"
			else "Claiming",
		if phase == TALK then "" else title,
		if phase == PRESENT or phase == TALK then "to" else "from",
		name
	)

	if not Move(platform.Position, name) then
		return false
	end

	if phase == PRESENT then
		giving = { Name = name, Before = Remotes.Cache().Eggs.Present or 0 }
	end
	Dialogs.Want(if phase == PRESENT then GIVE_TEXT else nil)
	Remotes.Button("NPCs", nil, Player, model)
	WaitWhile(function()
		return not Context.Cancelled and not Dialog.Visible and not is_asking_for_stickers()
	end, 4)

	if is_asking_for_stickers() then
		console.Log("Giving", name, get_stickers(quest), "for", title)
		const option = Question.Box.YesButton

		WaitWhile(function()
			const conns = getconnections(option.MouseButton1Click)
			for _, conn in conns do
				const fn = conn.Function
				if fn then
					SecureCall(fn, Mask)
				end
			end

			return is_asking_for_stickers()
		end)

		WaitWhile(function()
			return not Context.Cancelled and not Dialog.Visible
		end)
	end

	if Context.Cancelled then
		return false
	end

	if not Dialog.Visible then
		Dialogs.Want(nil)
		if giving then
			giving = nil
			Stats.Present = `{name} didn't open a dialog`
		end
		console.Error("Failed to open", name, "dialog")
		return false
	end

	task.wait(0.2)
	if phase == PRESENT then
		Dialogs.Run()
		if not Context.Cancelled then
			check_present()
		end
	end
	return true
end

--- Counts tries of the same thing in a row, true when it's time to leave it alone
const function tried_too_often(what: string): boolean
	tries = if what == last_try then tries + 1 else 1
	last_try = what
	if tries <= MAX_TRIES then
		return false
	end
	last_try = ""
	return true
end

--- Best npc for the target that still takes a present
const function get_present_npc(data: Types.ClientStatCache): (string?, Types.Npc?)
	if not StateConfig.autopilot or (data.Eggs.Present or 0) <= 0 or Report.IsDry() or Limits.IsPartOff("Presents") then
		return nil, nil
	end

	for _, name in Targets.GetActive(StateConfig.autopilot_target).Presents do
		const npc = Remotes.NPCData[name :: Types.NpcName]
		if
			npc
			and npc.Model
			and os.clock() >= (refused[name] or 0)
			and is_unlocked(name, data)
			and is_present_offer((Remotes.ResolveOverrideEvent(name)))
		then
			return name, npc
		end
	end
	return nil, nil
end

Manager.Add("claim_quests", function(context)
	if os.clock() < next_check then
		return true
	end

	if giving and not Dialog.Visible then
		check_present()
	end

	const data = Remotes.Cache()

	for name in StateConfig.quest_claim do
		if os.clock() < (retry_at[name] or 0) or not is_unlocked(name, data) then
			continue
		end

		const npc = find_npc(name)
		if not npc then
			continue
		end

		const phase, quest = get_ready_quest(npc, data)
		if phase then
			if tried_too_often(`{name} {phase} {quest}`) then
				Stats.Count("Fails", `quest {quest or name} isn't taken`)
				retry_at[name] = os.clock() + LONG_COOLDOWN
				continue
			end
			const done = claim(name, npc, phase, quest)
			if Context.Cancelled then
				tries -= 1
			elseif not done then
				retry_at[name] = os.clock() + RETRY_COOLDOWN
			end

			-- menus task will handle it
			return false
		end
	end

	const present_name, present_npc = get_present_npc(data)
	if present_name and present_npc and os.clock() >= present_at then
		if tried_too_often(`present {present_name}`) then
			refused[present_name] = os.clock() + LONG_COOLDOWN
		else
			claim(present_name, present_npc, PRESENT, nil)
			if Context.Cancelled then
				tries -= 1
			else
				present_at = os.clock() + RETRY_COOLDOWN
			end
			return false
		end
	end

	next_check = os.clock() + CHECK_INTERVAL
	return true
end, { "Passive" })

const function refresh()
	table.clear(retry_at)
	next_check = 0
	Manager.Cancel("claim_quests", next(StateConfig.quest_claim) ~= nil, State.Task1, "Cancelled", true)
end

refresh()
Config.OnChange("quest_claim", refresh)

return nil
