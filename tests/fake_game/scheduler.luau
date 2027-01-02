--!nocheck
-- Roblox's task library on a clock that only moves when the test says so, so minutes of the game take seconds
local Scheduler = {}

local FRAME = 1 / 60
local now = 1000
local next_id = 0
local waiting: { { Time: number, ID: number, Thread: thread, Args: any } } = {}
local cancelled = setmetatable({}, { __mode = "k" })
local on_error: (thread: thread, err: string) -> () = error
local frame_listeners: { (delta: number) -> () } = {}

local function resume(thread: thread, ...)
	if cancelled[thread] or coroutine.status(thread) ~= "suspended" then
		return
	end
	local ok, err = coroutine.resume(thread, ...)
	if not ok then
		on_error(thread, tostring(err))
	end
end

local function queue(seconds: number, thread: thread, ...)
	next_id += 1
	table.insert(waiting, { Time = now + seconds, ID = next_id, Thread = thread, Args = table.pack(...) })
end

local function to_thread(target: any): thread
	return if type(target) == "thread" then target else coroutine.create(target)
end

Scheduler.Task = {
	spawn = function(target, ...)
		local thread = to_thread(target)
		resume(thread, ...)
		return thread
	end,
	defer = function(target, ...)
		local thread = to_thread(target)
		queue(0, thread, ...)
		return thread
	end,
	delay = function(seconds, target, ...)
		local thread = to_thread(target)
		queue(math.max(seconds or 0, 0), thread, ...)
		return thread
	end,
	wait = function(seconds)
		local start = now
		queue(math.max(seconds or 0, FRAME), coroutine.running())
		coroutine.yield()
		return now - start
	end,
	cancel = function(thread)
		if coroutine.status(thread) == "suspended" then
			cancelled[thread] = true
			coroutine.close(thread)
		elseif coroutine.status(thread) ~= "dead" then
			error("cannot cancel thread", 2)
		end
	end,
	synchronize = function() end,
	desynchronize = function() end,
}

Scheduler.Resume = resume

function Scheduler.Clock(): number
	--loops that stop after some time have to end, even if they never wait
	now += 1e-6
	return now
end

--- Jumps ahead without playing what happens in between
function Scheduler.Skip(seconds: number)
	now += seconds
end

function Scheduler.OnError(handler)
	on_error = handler
end

function Scheduler.OnFrame(listener)
	table.insert(frame_listeners, listener)
end

--- Plays this many seconds
function Scheduler.Run(seconds: number, stop: (() -> boolean)?)
	local finish = now + seconds
	while now < finish and not (stop and stop()) do
		now += FRAME
		local due = {}
		local kept = 0
		for i = 1, #waiting do
			local entry = waiting[i]
			waiting[i] = nil
			if entry.Time <= now then
				table.insert(due, entry)
			else
				kept += 1
				waiting[kept] = entry
			end
		end
		table.sort(due, function(a, b)
			return if a.Time == b.Time then a.ID < b.ID else a.Time < b.Time
		end)
		for _, entry in due do
			resume(entry.Thread, table.unpack(entry.Args, 1, entry.Args.n))
		end
		for _, listener in frame_listeners do
			listener(FRAME)
		end
	end
end

return Scheduler
