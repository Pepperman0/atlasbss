const Types = require("@s/types")
const State = require("@s/state")
const Modals = require("@s/ui_modals")

const Config = require("@s/core/config")
const StateConfig = Config.State
const OnChange = Config.OnChange

--autopilot sets everything in the other ones by itself
const AUTOPILOT_TABS: { [string]: boolean? } = {
	Search = true,
	Home = true,
	Autopilot = true,
	Webhook = true,
	Settings = true,
	Config = true,
	Configs = true,
	Dev = true,
}

return function(library: Types.UI)
	const function update_tabs()
		const hide = StateConfig.autopilot and not StateConfig.autopilot_all_tabs
		for _, tab in library.Tabs do
			--Search is a tab without a button in the list, its label is already destroyed
			const label = if tab then tab.Button:FindFirstChild("TextLabel") else nil
			if tab and label and label:IsA("TextLabel") then
				tab.Button.Visible = not hide or AUTOPILOT_TABS[label.Text] == true
			end
		end
	end

	State.UI = library
	Config.Subscribe("autopilot", update_tabs)
	Config.Subscribe("autopilot_all_tabs", update_tabs)
	--how the menu looks must never keep the script from starting
	const ok, err = pcall(update_tabs)
	if not ok then
		warn("Failed to hide tabs:", err)
	end

	const function update_title(value: Config.ConfigValue?)
		library.SetTitle(if type(value) == "string" then value else nil)
	end

	OnChange("window_title", update_title)
	update_title(StateConfig.window_title)

	const function update_mobile_toggle(value: Config.ConfigValue?)
		library.SetMobileToggle(value == true)
	end

	OnChange("mobile_toggle", update_mobile_toggle)
	update_mobile_toggle(StateConfig.mobile_toggle)

	if StateConfig.mobile_toggle and StateConfig.start_minimized then
		library.Main.Visible = false
	end

	OnChange("duped_tokens_open", function()
		Modals.DupedTokens(library)
	end)

	OnChange("smiley_open", function()
		Modals.Smiley(library)
	end)

	OnChange("priority_tokens_open", function()
		Modals.PriorityTokens(library)
	end)

	OnChange("farm_priorities_open", function()
		Modals.FarmPriorities(library)
	end)

	OnChange("blooms_open", function()
		Modals.Blooms(library)
	end)

	OnChange("petals_open", function()
		Modals.Petals(library)
	end)

	OnChange("lobs_open", function()
		Modals.Lobs(library)
	end)

	OnChange("memorymatch_bl_open", function()
		Modals.MemoryMatch(library)
	end)

	OnChange("materials_open", function()
		Modals.Materials(library)
	end)

	OnChange("sticker_stacker_open", function()
		Modals.Stickers(library, "stacker")
	end)

	OnChange("sticker_discard_open", function()
		Modals.Stickers(library, "discard")
	end)

	OnChange("changelogs_open", function()
		Modals.Changelogs(library)
	end)
end
