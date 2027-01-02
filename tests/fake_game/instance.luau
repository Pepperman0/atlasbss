--!nocheck
-- Instances that behave like the real ones where it matters for starting: the real class list decides which properties
-- exist and what type they have, and a missing child is an error
local roblox = require("@lune/roblox")
local Scheduler = require("./scheduler")

local Database = roblox.getReflectionDatabase()
local Enum = roblox.Enum

local Fake = {}

--what every instance hides, the script only ever sees the empty table
local hidden = setmetatable({}, { __mode = "k" })
local methods: { [string]: { [string]: (...any) -> ...any } } = {}
--classes that are missing in the class list, with the one they're most like
local ALIASES = { UnionOperation = "PartOperation" }

local EVENTS: { [string]: boolean } = {}
for name in
	string.gmatch(
		[[Activated AncestryChanged Changed CharacterAdded CharacterRemoving CharacterAppearanceLoaded ChildAdded
		ChildRemoved Chatted Completed DescendantAdded DescendantRemoving Destroying DidLoop Died DragContinue DragEnd
		DragStart Ended ErrorMessageChanged Event FocusLost Focused Heartbeat Idled InputBegan InputChanged InputEnded
		JumpRequest LastInputTypeChanged Loaded MouseButton1Click MouseButton1Down MouseButton1Up MouseButton2Click
		MouseClick MouseEnter MouseHoverEnter MouseHoverLeave MouseLeave MouseMoved MoveToFinished OnClientEvent
		PlayerAdded PlayerRemoving PreRender PreAnimation PreSimulation PostSimulation RenderStepped SelectionGained
		SelectionLost StateChanged Stepped Stopped TeleportInitFailed TouchMoved TouchStarted TouchEnded TouchTap
		TouchTapInWorld TouchLongPress Touched TouchEnded WindowFocusReleased WindowFocused AttributeChanged
		Triggered Button1Down Button1Up Move KeyDown LocalPlayerArrivedFromTeleport Equipped Unequipped
		HealthChanged Running Jumping KeyframeReached OnTeleport CurrentCameraChanged MessageOut]],
		"%S+"
	)
do
	EVENTS[name] = true
end

-- signals

local Signal = {}
Signal.__index = Signal
Signal.__type = "RBXScriptSignal"
local Connection = {}
Connection.__index = Connection
Connection.__type = "RBXScriptConnection"

function Fake.NewSignal()
	return setmetatable({ List = {} }, Signal)
end

function Signal:Connect(fn)
	assert(type(fn) == "function", "Attempt to connect failed: Passed value is not a function")
	local connection = setmetatable({ Connected = true, Signal = self, Function = fn }, Connection)
	table.insert(self.List, connection)
	return connection
end
Signal.ConnectParallel = Signal.Connect
Signal.connect = Signal.Connect

function Signal:Once(fn)
	local connection
	connection = self:Connect(function(...)
		connection:Disconnect()
		fn(...)
	end)
	return connection
end

function Signal:Wait()
	local thread = coroutine.running()
	self:Once(function(...)
		Scheduler.Resume(thread, ...)
	end)
	return coroutine.yield()
end
Signal.wait = Signal.Wait

function Signal:Fire(...)
	for _, connection in table.clone(self.List) do
		if connection.Connected and not connection.Disabled then
			Scheduler.Task.spawn(connection.Function, ...)
		end
	end
end

function Connection:Disconnect()
	self.Connected = false
	local index = table.find(self.Signal.List, self)
	if index then
		table.remove(self.Signal.List, index)
	end
end
Connection.disconnect = Connection.Disconnect

function Connection:Disable()
	self.Disabled = true
end

function Connection:Enable()
	self.Disabled = false
end

function Connection:Fire(...)
	Scheduler.Task.spawn(self.Function, ...)
end

-- classes

type Property = { Type: string, Kind: string, ReadOnly: boolean, Default: any }
local class_cache = {}

--what the engine works out by itself, good enough for a menu to lay itself out
local COMPUTED = {
	AbsoluteSize = roblox.Vector2.new(1280, 720),
	AbsoluteContentSize = roblox.Vector2.new(200, 100),
	AbsoluteCanvasSize = roblox.Vector2.new(200, 100),
	AbsolutePosition = roblox.Vector2.new(0, 0),
	AbsoluteWindowSize = roblox.Vector2.new(200, 100),
	TextBounds = roblox.Vector2.new(60, 14),
	TextFits = true,
	ContentText = "",
	ViewportSize = roblox.Vector2.new(1280, 720),
	AssemblyLinearVelocity = roblox.Vector3.new(),
	IsLoaded = true,
}
local EMPTY = {
	String = "",
	ContentId = "",
	Content = "",
	BinaryString = "",
	Bool = false,
	Int32 = 0,
	Int64 = 0,
	Float32 = 0,
	Float64 = 0,
	Vector2 = roblox.Vector2.new(),
	Vector3 = roblox.Vector3.new(),
	CFrame = roblox.CFrame.new(),
	UDim = roblox.UDim.new(),
	UDim2 = roblox.UDim2.new(),
	Color3 = roblox.Color3.new(),
}
local NUMBERS = { Int32 = true, Int64 = true, Float32 = true, Float64 = true }

local function get_class(name: string)
	local cached = class_cache[name]
	if cached then
		return cached
	end

	local class = { Name = name, Bases = {}, Properties = {} :: { [string]: Property } }
	local current: string? = ALIASES[name] or name
	class.Bases[name] = true
	while current do
		local info = Database:FindClass(current) or Database:GetClass(current)
		if not info then
			error(`Unable to create an Instance of type "{name}"`, 0)
		end
		class.Bases[current] = true
		for property_name, property in info.Properties do
			--scripts can't use the ones that are only for saving
			if not class.Properties[property_name] and property.Scriptability ~= "None" then
				local kind = tostring(property.Datatype)
				class.Properties[property_name] = {
					Kind = kind,
					ReadOnly = property.Scriptability == "Read",
					Default = info.DefaultProperties[property_name],
				}
			end
		end
		for property_name, value in info.DefaultProperties do
			local property = class.Properties[property_name]
			if property and property.Default == nil then
				property.Default = value
			end
		end
		current = info.Superclass
	end
	class.Bases.Instance = true
	class_cache[name] = class
	return class
end

local function get_default(property: Property, name: string)
	if COMPUTED[name] ~= nil then
		return COMPUTED[name]
	elseif property.Default ~= nil then
		return property.Default
	end
	local enum = string.match(property.Kind, "^Enum%.?(.*)")
	if enum and enum ~= "" then
		local ok, items = pcall(function()
			return Enum[enum]:GetEnumItems()
		end)
		return if ok then items[1] else nil
	end
	return EMPTY[property.Kind]
end

--- Same errors as the game gives for a wrong value
local function convert(property: Property, name: string, value: any)
	local kind = property.Kind
	local given = typeof(value)
	local function fail()
		error(`Unable to assign property {name}. {kind} expected, got {given}`, 0)
	end

	local enum = string.match(kind, "^Enum%.?(.*)")
	if enum then
		if given == "EnumItem" then
			if enum ~= "" and tostring(value.EnumType) ~= enum and not string.find(tostring(value), enum, 1, true) then
				fail()
			end
			return value
		elseif given == "string" and enum ~= "" then
			--the file list has no values, so the game reads an empty one in some places
			return if value == "" then Enum[enum]:GetEnumItems()[1] else Enum[enum][value]
		end
		fail()
	elseif kind == "String" then
		if given ~= "string" and given ~= "number" then
			fail()
		end
		return tostring(value)
	elseif kind == "Bool" then
		if given ~= "boolean" then
			fail()
		end
	elseif NUMBERS[kind] then
		local number = tonumber(value)
		if not number then
			fail()
		end
		return number
	elseif EMPTY[kind] ~= nil and type(EMPTY[kind]) ~= "string" and given ~= kind then
		fail()
	end
	return value
end

-- instances

local wrap

--- Children from the game's file list are only made once something looks at them, there are far too many
local function get_children(data)
	local pending = data.Pending
	if pending then
		data.Pending = nil
		for _, child in pending do
			local instance = wrap(child.className, child.name, child.children)
			hidden[instance].Source = child
			hidden[instance].Parent = data.Self
			table.insert(data.Children, instance)
		end
	end
	return data.Children
end

local function get_signal(data, name: string)
	local signal = data.Signals[name]
	if not signal then
		signal = Fake.NewSignal()
		data.Signals[name] = signal
	end
	return signal
end

local function fire(data, name: string, ...)
	local signal = data.Signals[name]
	if signal then
		signal:Fire(...)
	end
end

local function find_child(data, name: string)
	for _, child in get_children(data) do
		if hidden[child].Values.Name == name then
			return child
		end
	end
	return nil
end

--methods a class has, looked up once. All of them are there before the script starts.
local method_cache = {}
local function find_method(class, name: string)
	local known = method_cache[class]
	if not known then
		known = {}
		method_cache[class] = known
	end
	local method = known[name]
	if method == nil then
		method = methods.Instance[name] or false
		for class_name, list in methods do
			if class_name ~= "Instance" and class.Bases[class_name] and list[name] then
				method = list[name]
				break
			end
		end
		known[name] = method
	end
	return method
end

local function get_name(instance): string
	local data = hidden[instance]
	local parent = data.Parent
	return if parent and parent ~= Fake.Game then `{get_name(parent)}.{data.Values.Name}` else data.Values.Name
end

local function set_parent(data, parent)
	local old = data.Parent
	if data.Destroyed and parent ~= nil then
		error(`The Parent property of {data.Values.Name} is locked`, 0)
	elseif old == parent then
		return
	end
	if parent ~= nil and not hidden[parent] then
		error(`Unable to assign property Parent. Instance expected, got {typeof(parent)}`, 0)
	end

	if old then
		local siblings = get_children(hidden[old])
		table.remove(siblings, table.find(siblings, data.Self) :: number)
		fire(hidden[old], "ChildRemoved", data.Self)
	end
	data.Parent = parent
	if parent then
		table.insert(get_children(hidden[parent]), data.Self)
		fire(hidden[parent], "ChildAdded", data.Self)
		local above = parent
		while above do
			fire(hidden[above], "DescendantAdded", data.Self)
			above = hidden[above].Parent
		end
	end
	fire(data, "AncestryChanged", data.Self, parent)
end

local Meta = { __type = "Instance" }

function Meta.__index(self, name)
	local data = hidden[self]
	if name == "Parent" then
		return data.Parent
	elseif name == "ClassName" then
		return data.Class.Name
	end
	local value = data.Values[name]
	if value ~= nil then
		return value
	end
	local method = find_method(data.Class, name)
	if method then
		return method
	end
	local property = data.Class.Properties[name]
	if property then
		local default = get_default(property, name)
		--like game.Workspace, which is a property and a child
		return if default == nil then find_child(data, name) else default
	elseif EVENTS[name] then
		return get_signal(data, name)
	end
	local child = find_child(data, name)
	if child then
		return child
	end
	error(`{tostring(name)} is not a valid member of {data.Class.Name} "{get_name(self)}"`, 2)
end

function Meta.__newindex(self, name, value)
	local data = hidden[self]
	if name == "Parent" then
		local ok, err = pcall(set_parent, data, value)
		if not ok then
			error(err, 2)
		end
		return
	end

	local property = data.Class.Properties[name]
	if not property then
		if string.sub(name, 1, 2) == "On" or name == "AgentCanJump" then
			data.Values[name] = value
			return
		end
		error(`{tostring(name)} is not a valid member of {data.Class.Name} "{get_name(self)}"`, 2)
	elseif property.ReadOnly then
		error(`Unable to assign property {name}. Property is read only`, 2)
	end

	if value ~= nil then
		local ok, converted = pcall(convert, property, name, value)
		if not ok then
			error(converted, 2)
		end
		value = converted
	end
	if data.Values[name] == value then
		return
	end
	data.Values[name] = value
	if name == "Text" and Fake.OnText then
		Fake.OnText(self, value)
	end
	fire(data, `.{name}`)
	--a value object tells what it's now, everything else which property it was
	fire(data, "Changed", if name == "Value" and string.find(data.Class.Name, "Value$") then value else name)
end

function Meta.__tostring(self)
	return hidden[self].Values.Name
end

function wrap(class_name: string, name: string?, pending)
	local self = setmetatable({}, Meta)
	hidden[self] = {
		Self = self,
		Class = get_class(class_name),
		Values = { Name = name or class_name },
		Children = {},
		Pending = pending,
		Signals = {},
		Attributes = {},
	}
	return self
end

Fake.New = function(class_name: string, parent)
	local instance = wrap(class_name)
	if parent then
		instance.Parent = parent
	end
	return instance
end
Fake.FromSource = function(node)
	local instance = wrap(node.className, node.name, node.children)
	hidden[instance].Source = node
	return instance
end
Fake.GetSource = function(instance)
	return hidden[instance].Source
end
Fake.IsInstance = function(value)
	return hidden[value] ~= nil
end
--- Changes things that are read only for scripts
Fake.Force = function(instance, name: string, value)
	hidden[instance].Values[name] = value
end
Fake.Fire = function(instance, name: string, ...)
	fire(hidden[instance], name, ...)
end
Fake.Methods = function(class_name: string, list)
	methods[class_name] = methods[class_name] or {}
	table.clear(method_cache)
	for name, method in list do
		methods[class_name][name] = method
	end
end

local function descendants(instance, list)
	for _, child in get_children(hidden[instance]) do
		table.insert(list, child)
		descendants(child, list)
	end
	return list
end

local function destroy(instance)
	local data = hidden[instance]
	if data.Destroyed then
		return
	end
	fire(data, "Destroying")
	set_parent(data, nil)
	data.Destroyed = true
	for _, child in table.clone(get_children(data)) do
		destroy(child)
	end
	for _, signal in data.Signals do
		for _, connection in table.clone(signal.List) do
			connection:Disconnect()
		end
	end
end

local function clone(instance)
	local data = hidden[instance]
	local copy = wrap(data.Class.Name, nil, data.Pending)
	local copied = hidden[copy]
	copied.Values = table.clone(data.Values)
	copied.Attributes = table.clone(data.Attributes)
	copied.Source = data.Source
	for _, child in data.Children do
		clone(child).Parent = copy
	end
	return copy
end

local function first(instance, check)
	for _, child in get_children(hidden[instance]) do
		if check(child) then
			return child
		end
	end
	return nil
end

local function is_a(instance, class_name)
	return hidden[instance].Class.Bases[class_name] == true
end

Fake.Methods("Instance", {
	IsA = is_a,
	FindFirstChild = function(self, name, recursive)
		assert(type(name) == "string", "Argument 1 missing or nil")
		local child = find_child(hidden[self], name)
		if not child and recursive then
			for _, other in descendants(self, {}) do
				if other.Name == name then
					return other
				end
			end
		end
		return child
	end,
	FindFirstChildOfClass = function(self, class_name)
		return first(self, function(child)
			return child.ClassName == class_name
		end)
	end,
	FindFirstChildWhichIsA = function(self, class_name)
		return first(self, function(child)
			return is_a(child, class_name)
		end)
	end,
	FindFirstAncestor = function(self, name)
		local parent = self.Parent
		while parent and parent.Name ~= name do
			parent = parent.Parent
		end
		return parent
	end,
	FindFirstAncestorWhichIsA = function(self, class_name)
		local parent = self.Parent
		while parent and not is_a(parent, class_name) do
			parent = parent.Parent
		end
		return parent
	end,
	WaitForChild = function(self, name, timeout)
		local limit = Scheduler.Clock() + (timeout or 20)
		local child = find_child(hidden[self], name)
		while not child do
			if Scheduler.Clock() > limit then
				if timeout then
					return nil
				end
				error(`Infinite yield possible on '{get_name(self)}:WaitForChild("{name}")'`, 2)
			end
			Scheduler.Task.wait()
			child = find_child(hidden[self], name)
		end
		return child
	end,
	GetChildren = function(self)
		return table.clone(get_children(hidden[self]))
	end,
	GetDescendants = function(self)
		return descendants(self, {})
	end,
	QueryDescendants = function(self, class_name)
		local found = {}
		for _, child in descendants(self, {}) do
			if is_a(child, class_name) then
				table.insert(found, child)
			end
		end
		return found
	end,
	IsDescendantOf = function(self, ancestor)
		local parent = self.Parent
		while parent and parent ~= ancestor do
			parent = parent.Parent
		end
		return parent ~= nil
	end,
	IsAncestorOf = function(self, other)
		return other:IsDescendantOf(self)
	end,
	GetFullName = get_name,
	Destroy = destroy,
	Remove = function(self)
		self.Parent = nil
	end,
	ClearAllChildren = function(self)
		for _, child in table.clone(get_children(hidden[self])) do
			destroy(child)
		end
	end,
	Clone = clone,
	GetAttribute = function(self, name)
		return hidden[self].Attributes[name]
	end,
	GetAttributes = function(self)
		return table.clone(hidden[self].Attributes)
	end,
	SetAttribute = function(self, name, value)
		hidden[self].Attributes[name] = value
		fire(hidden[self], "AttributeChanged", name)
		fire(hidden[self], `@{name}`)
	end,
	GetPropertyChangedSignal = function(self, name)
		assert(hidden[self].Class.Properties[name] or COMPUTED[name], `{name} is not a valid property name.`)
		return get_signal(hidden[self], `.{name}`)
	end,
	GetAttributeChangedSignal = function(self, name)
		return get_signal(hidden[self], `@{name}`)
	end,
	AddTag = function() end,
	HasTag = function()
		return false
	end,
	GetTags = function()
		return {}
	end,
})

return Fake
