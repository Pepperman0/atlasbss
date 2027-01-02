const State = require("@s/state")
const Tasks = require("@s/core/tasks")
const StateConfig = require("@s/core/config").State
const Player = require("@s/services").LocalPlayer
const Busy = require("@s/features/autopilot/bees").Busy

const Stats = require("@s/features/autopilot/stats")
const Alert = require("@s/features/autopilot/report").Alert

const CHECK_INTERVAL = 10
const STUCK_TIME = 240
const MOVE_DISTANCE = 6

--- Respawns when nothing happened for a few minutes, a trap or a broken path would stop everything otherwise
return function(enabled: boolean)
	if not enabled then
		Tasks.Cancel("watchdog")
		return
	end

	Tasks.Add("watchdog", function()
		const stats = Player.CoreStats
		local last_pos = State.Root.Position
		local last_pollen, last_honey = stats.Pollen.Value, stats.Honey.Value
		local last_change = os.clock()

		while true do
			task.wait(CHECK_INTERVAL)

			const pos = State.Root.Position
			const pollen, honey = stats.Pollen.Value, stats.Honey.Value

			if
				not State.Active
				or not StateConfig.autofarm
				or Busy.Active
				or State.Humanoid.Health <= 0
				or pollen ~= last_pollen
				or honey ~= last_honey
				or (pos - last_pos).Magnitude > MOVE_DISTANCE
			then
				last_pos, last_pollen, last_honey = pos, pollen, honey
				last_change = os.clock()
			elseif os.clock() - last_change > STUCK_TIME then
				assert(State.Console).Warn("Nothing happened for a while, respawning")
				Alert("Nothing happened for 4 minutes, respawning")
				const current = State.Task1
				Stats.Count("Fails", `stuck in {if current then current.Name else "nothing"}`)
				last_change = os.clock()
				State.Humanoid.Health = 0
			end
		end
	end)
end
