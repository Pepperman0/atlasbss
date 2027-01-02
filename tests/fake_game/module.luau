--!nocheck
-- Loads one file of the script by itself. What a test doesn't give it is filled in with something that does nothing.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")

--- Can be called, indexed and compared, and never does anything
local function nothing()
	local value = newproxy(true)
	local meta = getmetatable(value)
	local parts = {}
	meta.__index = function(_, key)
		parts[key] = parts[key] or nothing()
		return parts[key]
	end
	meta.__newindex = function(_, key, new)
		parts[key] = new
	end
	meta.__call = function()
		return nil
	end
	return value
end

return function()
	local world = { Now = 1000 }

	function world.Wait(seconds: number?)
		world.Now += math.max(seconds or 0, 1 / 60)
		return seconds or 1 / 60
	end

	--- The same as in src/services: true once the condition is over, false when it took too long
	function world.WaitWhile(condition, timeout: number?)
		local stop = world.Now + (timeout or 60)
		while condition() do
			if world.Now >= stop then
				return false
			end
			world.Wait(0.05)
		end
		return true
	end

	world.Services = setmetatable({
		WaitWhile = world.WaitWhile,
		LocalPlayer = nothing(),
		RunService = {
			Heartbeat = { Wait = world.Wait, Connect = nothing() },
			PreRender = { Wait = world.Wait },
		},
	}, {
		__index = function()
			return nothing()
		end,
	})

	function world.Load(path: string, stubs: { [string]: any }, globals: { [string]: any }?)
		local env = {
			require = function(name)
				if stubs[name] ~= nil then
					return stubs[name]
				elseif name == "@s/services" then
					return world.Services
				end
				return nothing()
			end,
			os = setmetatable({
				clock = function()
					return world.Now
				end,
			}, { __index = os }),
			task = {
				wait = world.Wait,
				spawn = function(fn, ...)
					coroutine.wrap(fn)(...)
				end,
			},
			workspace = nothing(),
			game = nothing(),
			debug = debug,
			Vector3 = roblox.Vector3,
			CFrame = roblox.CFrame,
			RaycastParams = { new = nothing },
			isfile = function()
				return false
			end,
			writefile = function() end,
			getconnections = function()
				return {}
			end,
		}
		for name, value in globals or {} do
			env[name] = value
		end
		local file = if fs.isFile(`src/{path}.luau`) then `src/{path}.luau` else `src/{path}/init.luau`
		return luau.load(fs.readFile(file), { debugName = path, environment = env })()
	end

	world.Nothing = nothing
	return world
end
