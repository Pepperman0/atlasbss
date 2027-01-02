-- Nothing is bought, hatched or fed on an account until the player has seen the plan for a target and started it.
const State = require("@s/state")
const StateConfig = require("@s/core/config").State
const Player = require("@s/services").LocalPlayer

const PATH = `atlas/_autopilot_started_{Player.UserId}.txt`
--exists once this account was checked for a start that nobody pressed, see below
const CHECKED_PATH = `atlas/_autopilot_start_checked_{Player.UserId}.txt`

local started: string?
local loaded = false

const function read(path: string): string?
	const ok, text = pcall(function(): string?
		return if isfile(path) then readfile(path) else nil
	end)
	return if ok then text else nil
end

const function Start()
	started = StateConfig.autopilot_target
	pcall(writefile, PATH, started)
end

--- #20 to #22 started the plan by themselves after a rejoin, and changed these three settings while doing it. An account
--- that looks like that has to press Start once more, nobody can tell if it was ever pressed.
const function was_started_alone(): boolean
	return started ~= nil
		and read(CHECKED_PATH) == nil
		and StateConfig.autopilot_rule == "Only If Needed"
		and StateConfig.autopilot_data == true
		and StateConfig.autopilot_data_name == true
end

const function Load()
	if loaded then
		return
	end
	loaded = true

	started = read(PATH)
	if was_started_alone() then
		started = nil
		pcall(delfile, PATH)
		const notify = State.Notify
		if notify then
			notify(
				"Autopilot is waiting for you",
				"An older release could start the plan without asking. Check the plan and Bees You Already Have in Setup, then press Start.",
				{ Type = "warning", Persistent = true }
			)
		end
	end
	pcall(writefile, CHECKED_PATH, "1")
end

--- False until the plan for this target was started on this account
const function IsStarted(): boolean
	Load()
	return started ~= nil and started == StateConfig.autopilot_target
end

--- The target Start was last pressed for on this account
const function GetStartedTarget(): string?
	Load()
	return started
end

return {
	GetStartedTarget = GetStartedTarget,
	Load = Load,
	Start = Start,
	IsStarted = IsStarted,
}
