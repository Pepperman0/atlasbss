-- Nothing is bought, hatched or fed on an account until the player has seen the plan for a target and started it.
const Config = require("@s/core/config")
const StateConfig = Config.State
const Player = require("@s/services").LocalPlayer

const PATH = `atlas/_autopilot_started_{Player.UserId}.txt`
--accounts that used autopilot before there was a setup
const OLD_PATH = `atlas/_autopilot_version_{Player.UserId}.txt`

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

--- Has to run before the first self-check, that writes the file which shows that this is an old account
const function Load()
	if loaded then
		return
	end
	loaded = true

	started = read(PATH)
	if started == nil and read(OLD_PATH) ~= nil and StateConfig.autopilot then
		--it already works on this account the way it always did, so it keeps going the same way
		Start()
		Config.Set("autopilot_rule", "Only If Needed")
		Config.Set("autopilot_data", true)
		Config.Set("autopilot_data_name", true)
	end
end

--- False until the plan for this target was started on this account
const function IsStarted(): boolean
	Load()
	return started ~= nil and started == StateConfig.autopilot_target
end

return {
	Load = Load,
	Start = Start,
	IsStarted = IsStarted,
}
