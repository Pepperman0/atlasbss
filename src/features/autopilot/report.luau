const Types = require("@s/types")
const State = require("@s/state")
const StateConfig = require("@s/core/config").State
const Tasks = require("@s/core/tasks")
const Stats = require("@s/features/autopilot/stats")
const Consent = require("@s/features/autopilot/consent")
const Webhook = require("@s/integrations/webhook")
const Player = require("@s/services").LocalPlayer

const LOG_PATH = `atlas/autopilot_log_{Player.UserId}.txt`
const OLD_LOG_PATH = `atlas/autopilot_log_{Player.UserId}_old.txt`
const MAX_LOG_SIZE = 500000
const MAX_PENDING = 500
const FLUSH_INTERVAL = 5

const ALERT_INTERVAL = 10
const MAX_ALERTS = 15
--the same error is only sent the first and the tenth time in an hour
const ERROR_WINDOW = 3600
const ERROR_REPEAT = 10

const DRY_REPEAT = 1800
const LEVELS: { [string]: string } = { Log = "INFO", Warn = "WARN", Error = "ERROR" }

const lines: { string } = {}
const alerts: { string } = {}
const errors: { [string]: { Count: number, Since: number }? } = {}
const dry_seen: { [string]: number? } = {}

const WHY_REPEAT = 900
const MAX_DECISIONS = 40
const why_seen: { [string]: number? } = {}
const decisions: { string } = {}

local started = false
local log_size = 0
local file_failed = false
local last_alert = 0

const function strip(text: string): string
	return (string.gsub(text, "<[^>]+>", ""))
end

const function join(...: unknown): string
	const parts: { string } = {}
	for i = 1, select("#", ...) do
		table.insert(parts, strip(tostring((select(i, ...)))))
	end
	return table.concat(parts, " ")
end

--- Adds a line to the log file
const function Write(level: string, text: string)
	if not StateConfig.autopilot or not StateConfig.autopilot_log or #lines >= MAX_PENDING then
		return
	end
	--anyone with a webhook link can post to it
	const safe = string.gsub(text, "https?://%S*webhooks%S*", "<webhook>")
	table.insert(lines, `{os.date("%Y-%m-%d %H:%M:%S")} [{level}] {safe}`)
end

--- Sends a message to the discord webhook, messages that are close together are sent as one
const function Alert(text: string)
	if StateConfig.autopilot and StateConfig.autopilot_alerts and #alerts < MAX_ALERTS then
		table.insert(alerts, text)
	end
end

--- Something worth knowing, goes to the console, the log and discord
const function Event(...: unknown)
	const console = State.Console
	if console then
		console.Log(...)
	end
	Alert(join(...))
end

const function report_error(text: string)
	Stats.Count("Errors", text)
	const key = string.sub(text, 1, 120)
	const now = os.clock()
	const old = errors[key]
	const entry = if old and now - old.Since <= ERROR_WINDOW then old else { Count = 0, Since = now }
	errors[key] = entry

	entry.Count += 1
	if entry.Count == 1 then
		Alert(`Error: {string.sub(text, 1, 300)}`)
	elseif entry.Count == ERROR_REPEAT then
		Alert(`Error happened {ERROR_REPEAT} times: {string.sub(text, 1, 300)}`)
	end
end

--- Also true until the player started the plan, and while it's paused
const function IsDry(): boolean
	return StateConfig.autopilot
		and (StateConfig.autopilot_dry or StateConfig.autopilot_pause or not Consent.IsStarted())
end

--- Remembers a decision and the reason for it. The same one isn't added again for a while.
const function Why(key: string, text: string)
	const now = os.clock()
	if now < (why_seen[key] or 0) then
		return
	end
	why_seen[key] = now + WHY_REPEAT

	table.insert(decisions, `{os.date("%H:%M")} {strip(text)}`)
	if #decisions > MAX_DECISIONS then
		table.remove(decisions, 1)
	end
	Write("WHY", text)
end

--- The latest decisions, newest first
const function GetDecisions(count: number): { string }
	const latest: { string } = {}
	for i = #decisions, math.max(1, #decisions - count + 1), -1 do
		table.insert(latest, decisions[i])
	end
	return latest
end

--- Returns true in a dry run and logs what would have happened. `key` is the decision, so changing amounts
--- don't log it again all the time.
const function Dry(key: string, ...: unknown): boolean
	if not IsDry() then
		--everything that changes the account asks here first, so this is also where decisions are written down
		Why(key, join(...))
		return false
	end

	const now = os.clock()
	if now >= (dry_seen[key] or 0) then
		dry_seen[key] = now + DRY_REPEAT
		const console = State.Console
		if console then
			console.Log(
				if Consent.IsStarted()
					then "Dry run: would"
					else "Press Start in Autopilot > Setup. Until then it only farms, it would",
				...
			)
		end
	end
	return true
end

const function flush_log()
	if #lines == 0 or file_failed then
		return
	end

	const text = table.concat(lines, "\n") .. "\n"
	table.clear(lines)

	const ok, err = pcall(function()
		if log_size + #text > MAX_LOG_SIZE and isfile(LOG_PATH) then
			writefile(OLD_LOG_PATH, readfile(LOG_PATH))
			writefile(LOG_PATH, "")
			log_size = 0
		end

		if isfile(LOG_PATH) then
			appendfile(LOG_PATH, text)
		else
			writefile(LOG_PATH, text)
		end
		log_size += #text
	end)

	if not ok then
		--no reason to try again every few seconds
		file_failed = true
		warn("Autopilot log failed:", err)
	end
end

const function flush_alerts()
	if #alerts == 0 or os.clock() - last_alert < ALERT_INTERVAL or not Webhook.CanSend() then
		return
	end

	const text = table.concat(alerts, "\n")
	table.clear(alerts)
	last_alert = os.clock()

	const ok, err = pcall(Webhook.SendEmbed, `Autopilot - {Player.Name}`, string.sub(text, 1, 4000))
	if not ok then
		Write("WARN", `Discord alert failed: {err}`)
	end
end

--- Everything in the console and every error notification also ends up in the log
const function wrap_output()
	const console = assert(State.Console)
	const notify = assert(State.Notify)
	const wrapped = table.clone(console) :: any

	for name, level in LEVELS do
		const original = (console :: any)[name]
		wrapped[name] = function(...: unknown)
			original(...)
			const text = join(...)
			Write(level, text)
			if level == "ERROR" then
				report_error(text)
			end
		end
	end

	State.Console = wrapped
	State.Notify = function(title: string, description: string, options: Types.NotificationOptions?)
		if options and options.Type == "error" then
			const text = `{title}: {strip(description)}`
			Write("ERROR", text)
			report_error(text)
		end
		return notify(title, description, options)
	end
end

const function Start()
	table.clear(dry_seen)

	if not started then
		started = true
		wrap_output()
		pcall(function()
			log_size = if isfile(LOG_PATH) then #readfile(LOG_PATH) else 0
		end)
	end

	Tasks.Add("autopilot_report", function()
		while true do
			task.wait(FLUSH_INTERVAL)
			flush_log()
			flush_alerts()
		end
	end)
end

const function Stop()
	flush_log()
	Tasks.Cancel("autopilot_report")
end

return {
	Write = Write,
	Alert = Alert,
	Event = Event,
	IsDry = IsDry,
	Dry = Dry,
	Why = Why,
	GetDecisions = GetDecisions,
	Start = Start,
	Stop = Stop,
}
