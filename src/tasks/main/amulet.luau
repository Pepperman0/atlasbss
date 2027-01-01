const Manager = require("@s/core/manager")
const State = require("@s/state")
const Context = State.Context

const Services = require("@s/services")
const Player = Services.LocalPlayer
const WaitWhile = Services.WaitWhile

const Remotes = require("@s/remotes")
const SecureCall = require("@s/remotes/secure_call")

const ScreenGui = Player.PlayerGui.ScreenGui
const PopUp = ScreenGui.RewardsPopUp
const Question = ScreenGui.QuestionBox
const Mask = Player.PlayerGui.Camera.Controllers.NPC

const TIERS: { [string]: number? } = { Bronze = 1, Silver = 2, Gold = 3, Diamond = 4, Supreme = 5 }

const function click(button: GuiButton)
	for _, conn in getconnections(button.MouseButton1Click) do
		const fn = conn.Function
		if fn then
			--waits for the answer to a question
			task.spawn(SecureCall, fn, Mask)
		end
	end
end

const function get_tier(name: string): number
	return TIERS[string.match(name, "^(%a+)") or ""] or 0
end

const function get_group(name: string): string
	return (string.gsub(name, "^%a+%s", ""))
end

--- Adds up every number in an amulet's stats, multipliers count as their bonus
const function get_score(info: string): number
	local score = 0
	for line in string.gmatch(info, "[^\n]+") do
		const multiplier = string.match(line, "x(%d+%.?%d*)")
		const bonus = string.match(line, "%+(%d+%.?%d*)")

		if multiplier then
			score += ((tonumber(multiplier) or 1) - 1) * 100
		elseif bonus then
			score += tonumber(bonus) or 0
		else
			--passives
			score += 25
		end
	end
	return score
end

const function is_better(name: string, old_info: string, new_info: string): boolean
	if old_info == "None" or old_info == "" then
		return true
	end

	for _, amulet in Remotes.Cache().Amulets or {} do
		const old = if amulet then amulet.Type else nil
		if old and get_group(old) == get_group(name) and get_tier(old) ~= get_tier(name) then
			return get_tier(name) > get_tier(old)
		end
	end

	return get_score(new_info) > get_score(old_info)
end

Manager.Add("amulet", function(): boolean
	const frame = PopUp.AmuletFrame
	const name, new_info = frame.Title.Text, frame.InfoNew.Text

	if not PopUp.Visible or new_info == "" then
		return true
	end

	--buttons are ignored right after it opens
	WaitWhile(function()
		return not Context.Cancelled
	end, 0.8)

	const console = assert(State.Console)
	if is_better(name, frame.InfoOld.Text, new_info) then
		console.Log("Equipping", name)
		click(PopUp.YesButton)

		if WaitWhile(function()
			return not Question.Visible
		end, 3) then
			task.wait(0.3)
			click(Question.Box.YesButton)
		end
	else
		console.Log("Keeping the old amulet instead of", name)
		click(PopUp.NoButton)
	end

	WaitWhile(function()
		return PopUp.Visible
	end, 3)
	return false
end)

return nil
