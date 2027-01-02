const State = require("@s/state")
const Tasks = require("@s/core/tasks")
const Remotes = require("@s/remotes")
const Report = require("@s/features/autopilot/report")
const Stats = require("@s/features/autopilot/stats")

const Services = require("@s/services")
const Player = Services.LocalPlayer
const HttpService = Services.HttpService

const SAVE_PATH = `atlas/_autopilot_fights_{Player.UserId}.json`
const CHECK_INTERVAL = 0.25
--a lost fight needs this many more levels
const EXTRA_LEVELS = 2

type Limit = {
	--deaths within so many hours until it's left alone
	read Deaths: number,
	read Hours: number,
	--resets the deaths when this one was killed
	read Spawner: string?,
}

--names of the tasks, for bosses they're the same as the setting
const limits: { [string]: Limit? } = {
	king_beetle = { Deaths = 2, Hours = 48, Spawner = "King Beetle Cave" },
	tunnel_bear = { Deaths = 2, Hours = 72, Spawner = "TunnelBear" },
	crab = { Deaths = 2, Hours = 72, Spawner = "CoconutCrab" },
	snowbear = { Deaths = 3, Hours = 12 },
	mondo = { Deaths = 3, Hours = 6 },
	vicious = { Deaths = 3, Hours = 3 },
	windy = { Deaths = 3, Hours = 6 },
}

export type Fight = {
	--os.time of every recent death
	Deaths: { number },
	--average bee level to try it again
	Level: number?,
}

const fights: { [string]: Fight? } = {}
const learned: { [string]: number? } = {}
local loaded = false
local average = 0

const function load()
	if loaded then
		return
	end
	loaded = true

	const ok, content = pcall(function()
		return if isfile(SAVE_PATH) then HttpService:JSONDecode(readfile(SAVE_PATH)) else nil
	end)
	if not ok or type(content) ~= "table" then
		return
	end

	for id, fight in content do
		if type(id) ~= "string" or type(fight) ~= "table" or type(fight.Deaths) ~= "table" then
			continue
		end

		const deaths: { number } = {}
		for _, time in fight.Deaths do
			if type(time) == "number" then
				table.insert(deaths, time)
			end
		end

		const level = if type(fight.Level) == "number" then fight.Level else nil
		fights[id] = { Deaths = deaths, Level = level }
		learned[id] = level
	end
end

const function save()
	pcall(function()
		writefile(SAVE_PATH, HttpService:JSONEncode(fights))
	end)
end

--- Counts a death and stops the fight until the bees are stronger when it happens too often
const function AddDeath(id: string)
	const limit = limits[id]
	if not limit then
		return
	end

	const now = os.time()
	const fight: Fight = fights[id] or { Deaths = {} }
	fights[id] = fight

	const spawner = limit.Spawner
	const killed = if spawner then Remotes.Cache().MonsterTimes[spawner] or 0 else 0

	const deaths = { now }
	for _, time in fight.Deaths do
		if now - time < limit.Hours * 3600 and time > killed then
			table.insert(deaths, time)
		end
	end
	fight.Deaths = deaths

	if #deaths >= limit.Deaths then
		const level = math.floor(average) + EXTRA_LEVELS
		fight.Deaths = {}
		fight.Level = level
		learned[id] = level
		Report.Event(`Died {#deaths} times to {id}, leaving it alone until the bees are level {level}`)
	end
	save()
end

--- Levels from fights that were lost
const function GetLearned(): { [string]: number? }
	load()
	return learned
end

const function SetLevel(level: number)
	average = level
end

const function Start()
	load()

	Tasks.Add("autopilot_fights", function()
		local last_task: string?
		local was_alive = true

		while true do
			task.wait(CHECK_INTERVAL)

			const alive = State.Humanoid.Health > 0
			if alive then
				const current = State.Task1
				last_task = if current then current.Name else nil
			elseif was_alive and last_task then
				Stats.Count("Deaths", last_task)
				AddDeath(last_task)
			end
			was_alive = alive
		end
	end)
end

const function Stop()
	Tasks.Cancel("autopilot_fights")
end

return {
	AddDeath = AddDeath,
	GetLearned = GetLearned,
	SetLevel = SetLevel,
	Start = Start,
	Stop = Stop,
}
