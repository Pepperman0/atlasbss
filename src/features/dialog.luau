const State = require("@s/state")
const Context = State.Context

const Services = require("@s/services")
const RunService = Services.RunService
const Player = Services.LocalPlayer

const Dialog = Player.PlayerGui.ScreenGui.NPC
const Options = Dialog.OptionFrame

const SecureCall = require("@s/remotes/secure_call")
const Mask = Player.PlayerGui.Camera.Controllers.NPC

const DIALOG_STALL_TIMEOUT = 10

--- Presses a button. An animation of the game can break when its dialog is shown twice, the next press goes on after it.
const function press(fn: (...any) -> ...any)
	const ok, err = pcall(SecureCall, fn, Mask)
	const console = State.Console
	if not ok and console then
		console.Log("The game had an error in this dialog, going on:", string.sub(tostring(err), 1, 150))
	end
end

--option that has to be picked in the open dialog, no matter which task goes on with it after an interruption
local wanted: string?

const function Want(text: string?)
	wanted = text
end

--- `text`: same as calling Want before it
const function DoDialog(text: string?): boolean
	wanted = text or wanted
	const rbc = false --todo rbc:  quests.rbc and os.clock() - quests.rbc < 0.1
	local cancel = not rbc
	local first = rbc

	local last_text = Dialog.TextBox.Text
	local last_options = Options.Visible
	local last_change = os.clock()

	--[[ if
		rbc
		and not string.find(Dialog.TextBox.Text, "BEEP", 1, true)
		and not string.find(Dialog.TextBox.Text, "Welcome User", 1, true)
	then
		window.ToggleSwitch(tabs.rbc.enabled, false)
		cancel = true
		first = nil
	end ]]

	while Dialog.Visible and RunService.Heartbeat:Wait() do
		if Context.Cancelled then
			return false
		end

		const shown = Dialog.TextBox.Text
		const options_visible = Options.Visible

		if shown ~= last_text or options_visible ~= last_options then
			last_text = shown
			last_options = options_visible
			last_change = os.clock()
		elseif os.clock() - last_change >= DIALOG_STALL_TIMEOUT then
			const console = assert(State.Console)
			console.Warn("NPC dialog stalled")
			wanted = nil
			return false
		end

		if Options.Visible then
			local option = Options.Option1
			local found_cancel = false

			if cancel then
				for _, v in Options:GetChildren() do
					if v:IsA("TextButton") and v.Visible and string.find(v.Text, "Cancel", 1, true) then
						found_cancel = true
						option = v
						break
					end
				end
			elseif first and string.find(option.Text, "Present", 1, true) and Options.Option2.Visible then
				option = Options.Option2
			end

			if not first and not found_cancel then
				const new_option = if Options.Option3.Visible
					then Options.Option3
					elseif Options.Option2.Visible then Options.Option2
					else nil

				if new_option then
					option = new_option
				end
			end

			if wanted then
				for _, v in Options:GetChildren() do
					if v:IsA("TextButton") and v.Visible and string.find(v.Text, wanted :: string, 1, true) then
						option = v
						break
					end
				end
			end

			const conns = getconnections(option.MouseButton1Click)
			for _, conn in conns do
				const fn = conn.Function
				if fn then
					press(fn)
				end
			end
		else
			const conns = getconnections(Dialog.ButtonOverlay.MouseButton1Click)
			for _, conn in conns do
				const fn = conn.Function
				if fn then
					press(fn)
				end
			end
		end
	end

	wanted = nil
	return true
end

return {
	Gui = Dialog,
	Run = DoDialog,
	Want = Want,
}
