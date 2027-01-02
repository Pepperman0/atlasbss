--!nocheck
-- A game to start the script in: everything from bss/sourcemap.json exists and the game's own modules really run. There
-- is no server and nothing can be walked on, so it only shows if the script starts and keeps going, not if it plays well.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local Instances = require("@self/instance")
local NewAccount = require("@self/account")
local Scheduler = require("@self/scheduler")

local USER_ID = 1234567
local USERNAME = "StartupTest"

local sourcemap = serde.decode("json", fs.readFile("bss/sourcemap.json"))

--read before the clock starts, reading a file waits in a way that the fake clock doesn't know
local sources: { [string]: string } = {}
local function read_sources(node)
	local path = if node.className == "ModuleScript" and node.filePaths then node.filePaths[1] else nil
	if path then
		--the old names of methods still work in Roblox
		sources[path] = string.gsub(string.gsub(fs.readFile(path), ":inverse%(", ":Inverse("), ":lerp%(", ":Lerp(")
	end
	for _, child in node.children or {} do
		read_sources(child)
	end
end
read_sources(sourcemap)

export type Options = {
	Files: { [string]: string }?,
	Bees: number,
	--what an account without bees starts with
	Starter: string?,
	Level: number,
	Honey: number,
	--answers for the game's remotes, by name. Without one only the account data can be read.
	Server: { [string]: (...any) -> ...any }?,
}

return function(options: Options)
	local Game = Instances.FromSource(sourcemap)
	Instances.Game = Game
	local files: { [string]: string } = options.Files or {}
	local texts: { string } = {}
	local output: { string } = {}
	local errors: { string } = {}
	local account = NewAccount(options.Bees, options.Level, options.Honey, options.Starter)
	local env = {}
	local shared_env = {}

	Scheduler.OnError(function(thread, err)
		table.insert(errors, debug.traceback(thread, err))
	end)
	Instances.OnText = function(_, text)
		table.insert(texts, text)
	end

	-- services

	local services = {}
	for _, child in Game:GetChildren() do
		services[child.ClassName] = child
	end
	local function get_service(name: string)
		local service = services[name]
		if not service then
			service = Instances.New(name, Game)
			services[name] = service
		end
		return service
	end

	local workspace = services.Workspace
	local camera = workspace:FindFirstChildOfClass("Camera")
	workspace.CurrentCamera = camera
	Instances.Force(workspace, "Terrain", workspace:FindFirstChildOfClass("Terrain"))

	Instances.Methods("DataModel", {
		GetService = function(_, name)
			return get_service(name)
		end,
		FindService = function(_, name)
			return get_service(name)
		end,
		IsLoaded = function()
			return true
		end,
		HttpGet = function()
			error("HTTP 404 (the test has no internet)", 0)
		end,
	})
	Instances.Force(Game, "PlaceId", 1537690962)
	Instances.Force(Game, "JobId", "startup-test")
	for _, name in { "Players", "Lighting", "RunService", "HttpService", "CoreGui", "UserInputService" } do
		Instances.Force(Game, name, get_service(name))
	end

	Instances.Methods("WorldRoot", {
		Raycast = function() end,
		Blockcast = function() end,
		Spherecast = function() end,
		GetPartBoundsInBox = function()
			return {}
		end,
		GetPartBoundsInRadius = function()
			return {}
		end,
		GetServerTimeNow = function()
			return 1.8e9 + Scheduler.Clock()
		end,
	})
	Instances.Methods("RunService", {
		IsClient = function()
			return true
		end,
		IsServer = function()
			return false
		end,
		IsStudio = function()
			return false
		end,
		IsRunning = function()
			return true
		end,
		BindToRenderStep = function() end,
		UnbindFromRenderStep = function() end,
	})
	Instances.Methods("HttpService", {
		JSONEncode = function(_, value)
			return serde.encode("json", value)
		end,
		JSONDecode = function(_, text)
			return serde.decode("json", text)
		end,
		UrlEncode = function(_, text)
			return text
		end,
		GenerateGUID = function()
			return "00000000-0000-0000-0000-000000000000"
		end,
	})
	Instances.Methods("TweenService", {
		Create = function(_, target, info, goal)
			local tween = Instances.New("Tween")
			Instances.Force(tween, "Goal", { Target = target, Info = info, Values = goal })
			return tween
		end,
		GetValue = function(_, alpha)
			return alpha
		end,
	})
	Instances.Methods("TweenBase", {
		--the end of a tween is what matters, so it jumps there
		Play = function(self)
			local goal = self.Goal
			Scheduler.Task.delay(goal.Info.Time, function()
				for name, value in goal.Values do
					goal.Target[name] = value
				end
				Instances.Fire(self, "Completed", roblox.Enum.PlaybackState.Completed)
			end)
		end,
		Cancel = function() end,
		Pause = function() end,
	})
	Instances.Methods("TextService", {
		GetTextSize = function(_, text, size)
			return roblox.Vector2.new(#text * size / 2, size)
		end,
	})
	Instances.Methods("UserInputService", {
		IsKeyDown = function()
			return false
		end,
		GetFocusedTextBox = function() end,
		GetMouseLocation = function()
			return roblox.Vector2.new()
		end,
		GetPlatform = function()
			return roblox.Enum.Platform.Windows
		end,
		GetLastInputType = function()
			return roblox.Enum.UserInputType.Keyboard
		end,
	})
	Instances.Methods("GuiService", {
		GetGuiInset = function()
			return roblox.Vector2.new(0, 36), roblox.Vector2.new()
		end,
		GetErrorCode = function()
			return roblox.Enum.ConnectionError.OK
		end,
		IsTenFootInterface = function()
			return false
		end,
	})
	Instances.Methods("StarterGui", {
		SetCore = function() end,
		GetCore = function() end,
		SetCoreGuiEnabled = function() end,
	})
	Instances.Methods("ContentProvider", { PreloadAsync = function() end })
	Instances.Methods("Camera", {
		WorldToViewportPoint = function()
			return roblox.Vector3.new(), false
		end,
	})
	Instances.Methods("TextBox", {
		IsFocused = function()
			return false
		end,
		CaptureFocus = function() end,
		ReleaseFocus = function() end,
	})
	for _, class_name in { "Sound", "Animation", "ParticleEmitter", "AnimationTrack" } do
		Instances.Methods(class_name, {
			Play = function() end,
			Stop = function() end,
			Emit = function() end,
			Clear = function() end,
		})
	end
	Instances.Methods("PVInstance", {
		GetPivot = function(self)
			return if self:IsA("BasePart") then self.CFrame else roblox.CFrame.new()
		end,
		PivotTo = function(self, target)
			if self:IsA("BasePart") then
				self.CFrame = target
			end
		end,
	})
	Instances.Methods("BasePart", {
		GetMass = function()
			return 1
		end,
		SetNetworkOwner = function() end,
	})
	Instances.Methods("Model", {
		MoveTo = function() end,
		GetExtentsSize = function()
			return roblox.Vector3.new(4, 4, 4)
		end,
		GetBoundingBox = function()
			return roblox.CFrame.new(), roblox.Vector3.new(4, 4, 4)
		end,
		SetPrimaryPartCFrame = function() end,
	})
	Instances.Methods("Humanoid", {
		Move = function() end,
		MoveTo = function() end,
		ChangeState = function() end,
		GetState = function()
			return roblox.Enum.HumanoidStateType.Running
		end,
		LoadAnimation = function()
			return Instances.New("AnimationTrack")
		end,
	})
	Instances.Methods("RemoteEvent", {
		FireServer = function(self, ...)
			local handler = if options.Server then options.Server[self.Name] else nil
			if handler then
				handler(...)
			end
		end,
	})
	Instances.Methods("RemoteFunction", {
		InvokeServer = function(self, path, ...)
			local handler = if options.Server then options.Server[self.Name] else nil
			if handler then
				return handler(path, ...)
			end
			if self.Name == "RetrievePlayerStats" then
				return account
			elseif self.Name == "RetrievePlayerStat" then
				local value: any = account
				for _, key in if type(path) == "table" then path else { path } do
					value = if type(value) == "table" then value[key] else nil
				end
				return value
			end
			return nil
		end,
	})
	Instances.Methods("BindableEvent", {
		Fire = function(self, ...)
			Instances.Fire(self, "Event", ...)
		end,
	})
	Instances.Methods("Players", {
		GetPlayers = function(self)
			return { self.LocalPlayer }
		end,
		GetPlayerFromCharacter = function(self, character)
			return if character == self.LocalPlayer.Character then self.LocalPlayer else nil
		end,
	})
	Instances.Methods("Player", {
		GetNetworkPing = function()
			return 0.05
		end,
		GetMouse = function()
			return Instances.New("PlayerMouse")
		end,
		IsInGroup = function()
			return false
		end,
		GetRankInGroup = function()
			return 0
		end,
		RequestStreamAroundAsync = function() end,
	})

	local run_service = get_service("RunService")
	Scheduler.OnFrame(function(delta)
		for _, name in { "PreRender", "RenderStepped", "Stepped", "PreSimulation", "PostSimulation", "Heartbeat" } do
			if name == "Stepped" then
				Instances.Fire(run_service, name, Scheduler.Clock(), delta)
			else
				Instances.Fire(run_service, name, delta)
			end
		end
	end)

	-- the player

	local players = get_service("Players")
	local player = Instances.New("Player")
	player.Name = USERNAME
	Instances.Force(player, "UserId", USER_ID)
	Instances.Force(players, "LocalPlayer", player)

	local function add_value(parent, class_name: string, name: string, value)
		local object = Instances.New(class_name)
		object.Name = name
		object.Value = value
		object.Parent = parent
		return object
	end

	local character = Instances.New("Model")
	character.Name = USERNAME
	local root = Instances.New("Part", character)
	root.Name = "HumanoidRootPart"
	root.Position = roblox.Vector3.new(0, 10, 0)
	Instances.New("Attachment", root).Name = "RootAttachment"
	local head = Instances.New("Part", character)
	head.Name = "Head"
	local humanoid = Instances.New("Humanoid", character)
	humanoid.Health = 100
	Instances.Force(humanoid, "RootPart", root)
	character.PrimaryPart = root
	character.Parent = workspace
	player.Character = character

	local gui = Instances.New("PlayerGui", player)
	for _, child in services.StarterGui:GetChildren() do
		child:Clone().Parent = gui
	end
	local scripts = Instances.New("PlayerScripts", player)
	scripts.Name = "PlayerScripts"
	for _, child in Game.StarterPlayer.StarterPlayerScripts:GetChildren() do
		child:Clone().Parent = scripts
	end

	local stats = Instances.New("Folder", player)
	stats.Name = "CoreStats"
	add_value(stats, "NumberValue", "Honey", options.Honey)
	add_value(stats, "NumberValue", "Pollen", 0)
	add_value(stats, "NumberValue", "Capacity", 100000)
	add_value(player, "CFrameValue", "SpawnPos", roblox.CFrame.new(0, 10, 0))
	local hive = workspace.Honeycombs:GetChildren()[1]
	add_value(player, "ObjectValue", "Honeycomb", hive)
	player.Parent = players

	-- the executor

	local upvalues = setmetatable({}, { __mode = "k" })
	local modules = {}
	local identity = 8

	local function load_source(source: string, name: string, environment)
		return luau.load(source, { debugName = name, environment = environment, injectGlobals = false })
	end

	--- The decompiled files say which values a function keeps, in the order `debug.getupvalue` has them
	local function remember_upvalues(source: string): string
		local list = {}
		for name, names in string.gmatch(source, "\nfunction ([%w_%.]+)%([^\n]*\n    %-%- upvalues: ([^\n]+)") do
			names = string.gsub(names, " %(%a+%)", "")
			table.insert(list, `__remember({name}, function() return {names} end)`)
		end
		if #list == 0 then
			return source
		end
		local head_end
		local from = 1
		while true do
			local start = string.find(source, "\nreturn ", from, true)
			if not start then
				break
			end
			head_end = start
			from = start + 1
		end
		if not head_end then
			return source
		end
		return `{string.sub(source, 1, head_end)}{table.concat(list, "; ")}; {string.sub(source, head_end + 1)}`
	end

	local function require_module(module)
		if type(module) == "number" then
			error("can't load modules by ID", 2)
		end
		local loaded = modules[module]
		if loaded then
			if loaded.Loading then
				error(`{module:GetFullName()} requires itself`, 2)
			end
			return loaded.Result
		end

		local source_node = Instances.GetSource(module)
		local path = if source_node and source_node.filePaths then source_node.filePaths[1] else nil
		if not path then
			error(`{module:GetFullName()} has no source`, 2)
		end

		loaded = { Loading = true }
		modules[module] = loaded
		local module_env = setmetatable({
			script = module,
			__remember = function(fn, get)
				upvalues[fn] = get
			end,
		}, { __index = env })
		local ok, result = pcall(load_source(remember_upvalues(sources[path]), path, module_env))
		if not ok then
			modules[module] = nil
			error(result, 0)
		end
		loaded.Result = result
		loaded.Loading = nil
		return loaded.Result
	end

	local function get_values(fn)
		local get = upvalues[fn]
		return if get then table.pack(get()) else { n = 0 }
	end

	local function read_file(path: string): string
		return files[path] or error(`{path} doesn't exist`, 0)
	end

	local function log(...)
		local parts = {}
		for _, value in { ... } do
			table.insert(parts, tostring(value))
		end
		table.insert(output, table.concat(parts, " "))
	end

	for name, value in
		{
			assert = assert,
			error = error,
			setmetatable = setmetatable,
			ipairs = ipairs,
			pairs = pairs,
			next = next,
			pcall = pcall,
			xpcall = xpcall,
			rawequal = rawequal,
			rawget = rawget,
			rawset = rawset,
			rawlen = rawlen,
			select = select,
			tonumber = tonumber,
			tostring = tostring,
			unpack = table.unpack,
			newproxy = newproxy,
			string = string,
			table = table,
			math = math,
			bit32 = bit32,
			utf8 = utf8,
			buffer = buffer,
			vector = vector,
			coroutine = coroutine,
			Enum = roblox.Enum,
			_VERSION = _VERSION,
		}
	do
		env[name] = value
	end
	for _, name in
		string.split(
			"Axes BrickColor CFrame Color3 ColorSequence ColorSequenceKeypoint Faces Font NumberRange NumberSequence "
				.. "NumberSequenceKeypoint PhysicalProperties Ray Rect Region3 UDim UDim2 Vector2 Vector3",
			" "
		)
	do
		env[name] = roblox[name]
	end

	env._G = shared_env
	env.shared = {}
	env.game = Game
	env.workspace = workspace
	env.Game = Game
	env.Workspace = workspace
	env.task = Scheduler.Task
	env.wait = Scheduler.Task.wait
	env.spawn = Scheduler.Task.defer
	env.delay = Scheduler.Task.delay
	env.print = log
	env.warn = log
	env.require = require_module
	env.Instance = { new = Instances.New }
	env.typeof = function(value)
		if type(value) == "table" then
			local meta = getmetatable(value)
			if type(meta) == "table" and type(meta.__type) == "string" then
				return meta.__type
			end
		end
		return typeof(value)
	end
	env.getmetatable = function(value)
		return if env.typeof(value) ~= typeof(value) then "The metatable is locked" else getmetatable(value)
	end
	env.type = function(value)
		return if env.typeof(value) ~= typeof(value) then "userdata" else type(value)
	end
	env.tick = Scheduler.Clock
	env.time = Scheduler.Clock
	env.elapsedTime = Scheduler.Clock
	env.os = setmetatable({
		clock = Scheduler.Clock,
		time = function(date)
			return if date then os.time(date) else 1800000000 + math.floor(Scheduler.Clock())
		end,
	}, { __index = os })
	env.Random = {
		new = function()
			return {
				NextNumber = function(_, min, max)
					return (min or 0) + math.random() * ((max or 1) - (min or 0))
				end,
				NextInteger = function(_, min, max)
					return math.random(min, max)
				end,
			}
		end,
	}
	env.TweenInfo = {
		new = function(seconds, ...)
			return { Time = seconds or 1, ... }
		end,
	}
	env.RaycastParams = {
		new = function()
			return {}
		end,
	}
	env.OverlapParams = env.RaycastParams
	env.DateTime = {
		now = function()
			return { UnixTimestamp = env.os.time(), UnixTimestampMillis = env.os.time() * 1000 }
		end,
	}
	env.settings = function()
		return { Rendering = {}, Network = {}, Physics = {} }
	end
	env.UserSettings = function()
		return { GameSettings = {} }
	end
	env.debug = {
		traceback = debug.traceback,
		info = debug.info,
		profilebegin = function() end,
		profileend = function() end,
		getupvalue = function(fn, index)
			return (get_values(fn))[index]
		end,
		getupvalues = function(fn)
			return get_values(fn)
		end,
		setupvalue = function() end,
		getinfo = function()
			return {}
		end,
	}

	env.getgenv = function()
		return env
	end
	env.getrenv = env.getgenv
	env.getsenv = env.getgenv
	env.getfenv = env.getgenv
	env.setfenv = function(fn)
		return fn
	end
	env.getthreadidentity = function()
		return identity
	end
	env.setthreadidentity = function(level)
		identity = level
	end
	env.loadstring = function(source, name)
		local ok, result = pcall(load_source, source, name or "loadstring", env)
		if ok then
			return result
		end
		return nil, result
	end
	local hooked = setmetatable({}, { __mode = "k" })
	env.hookfunction = function(fn, hook)
		assert(type(fn) == "function" and type(hook) == "function", "hookfunction needs two functions")
		hooked[fn] = true
		return fn
	end
	env.restorefunction = function(fn)
		hooked[fn] = nil
	end
	env.isfunctionhooked = function(fn)
		return hooked[fn] == true
	end
	env.newcclosure = function(fn)
		return fn
	end
	env.clonefunction = function(fn)
		return fn
	end
	env.gcinfo = gcinfo or function()
		return 100000
	end
	env.cloneref = function(instance)
		return instance
	end
	env.checkcaller = function()
		return true
	end
	env.identifyexecutor = function()
		return "StartupTest", "1"
	end
	env.getconnections = function(signal)
		--the game's own scripts don't run, so what they would have connected is missing
		if #signal.List == 0 then
			signal:Connect(function() end)
		end
		return table.clone(signal.List)
	end
	env.firesignal = function(signal, ...)
		signal:Fire(...)
	end
	env.setclipboard = function() end
	env.setfpscap = function() end
	env.queue_on_teleport = function() end
	env.request = function()
		return { Success = false, StatusCode = 404, StatusMessage = "No internet", Headers = {}, Body = "" }
	end
	env.WebSocket = {
		connect = function()
			error("the test has no internet", 0)
		end,
	}

	env.isfile = function(path)
		return files[path] ~= nil
	end
	env.readfile = read_file
	env.writefile = function(path, text)
		assert(type(text) == "string", "writefile needs a string")
		files[path] = text
	end
	env.appendfile = function(path, text)
		files[path] = read_file(path) .. text
	end
	env.delfile = function(path)
		read_file(path)
		files[path] = nil
	end
	env.isfolder = function(path)
		return path == "atlas"
	end
	env.makefolder = function() end
	env.delfolder = function() end
	env.listfiles = function(folder)
		local list = {}
		for path in files do
			if string.sub(path, 1, #folder + 1) == `{folder}/` then
				table.insert(list, path)
			end
		end
		table.sort(list)
		return list
	end

	return {
		Files = files,
		Account = account,
		--what every script in the game can see
		Env = env,
		Load = load_source,
		--everything the script showed somewhere, and everything it printed
		Texts = texts,
		Output = output,
		--threads that stopped with an error
		Errors = errors,
		Globals = shared_env,
		Require = require_module,
		Start = function(source: string, name: string)
			Scheduler.Task.spawn(function()
				--what the game's own scripts set up before anyone can start something
				local storage = Game.ReplicatedStorage
				local buffs = require_module(storage.Gui.TileDisplay.BuffTile)
				buffs.RegisterListeners({ TilesByTag = {} }, { TilesByTag = {} })
				require_module(storage.ClientStatCache):Update()

				load_source(source, name, env)()
			end)
		end,
		Run = Scheduler.Run,
	}
end
