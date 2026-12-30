const Types = require("@s/types")
const State = require("@s/state")
const Context = State.Context
const StateConfig = require("@s/core/config").State

const Listeners = require("@s/core/listeners")
const Events = require("@s/remotes").Events
const FarmParticle = require("@s/movement").FarmParticle
const Jump = require("@s/movement/walk").Jump
const CheckRange = require("@s/tasks/farm/check_range")
const AbilityTokens = require("@s/utils/constants/priority/duped")

const Services = require("@s/services")
const Heartbeat = Services.RunService.Heartbeat

const LISTENER = "item_loot"
const MAX_TIME = 20
--it takes a moment until the server notices that the player is there
const RETRY_TIME = 0.6
const MAX_TRIES = 5
--it can take a moment until all of the loot drops
const WAIT_TIME = 2
const BOSS_WAIT_TIME = 3
--later than this it is from bees and not from the boss
const OTHER_TIME = 3
const OTHER_TRIES = 2
--collected tokens stay visible for a moment
const FADE_TIME = 1.3
--the loot drops in a circle around the boss
const CENTER_RANGE = 18

type Loot = { Pos: Vector3, Start: number, End: number, Item: boolean, Tries: number, NextTry: number }

const item_icons: { [string]: boolean? } = {}
for _, decal in Services.ReplicatedStorage.EggTypes:GetChildren() do
	if decal:IsA("Decal") then
		item_icons[string.match(decal.Texture, "%d+") or ""] = true
	end
end

const abilities: { [string]: boolean? } = {}
for _, token in AbilityTokens do
	abilities[token.Icon] = true
end

item_icons["6087969886"] = true --snowflake

const Items: { [number]: Loot? } = {}

const function on_token(name: string, t: unknown)
	if name == "Spawn" then
		const data = t :: Types.TokenSpawnData

		if not data.Icon or not data.Dur or not data.Pos then
			return
		end

		const icon, now = string.match(data.Icon, "%d+") or "", os.clock()
		if not abilities[icon] then
			Items[data.ID] = {
				Pos = data.Pos,
				Start = now,
				End = now + data.Dur,
				Item = item_icons[icon] == true,
				Tries = 0,
				NextTry = 0,
			}
		end
	elseif name == "Collect" then
		const data = t :: Types.TokenCollectData
		Items[data.ID] = nil
	elseif name == "Destroy" then
		Items[t :: number] = nil
	end
end

--- Remembers the tokens that drop from now on
const function Track()
	table.clear(Items)
	Listeners.Add(LISTENER, Events.CollectibleEvent.OnClientEvent:Connect(on_token))
end

const function Stop()
	Listeners.Disconnect(LISTENER)
	table.clear(Items)
end

--- Finds items that are still on the ground, in case the list missed some
const function find_visible(origin: Vector3, range: number, tries: { [Instance]: number? }): BasePart?
	const start_pos = State.Root.Position
	local nearest: BasePart?
	local nearestd = math.huge

	for _, part in workspace.Collectibles:GetChildren() do
		const decal = part:FindFirstChild("FrontDecal")
		if
			not part:IsA("BasePart")
			or not decal
			or not decal:IsA("Decal")
			or not item_icons[string.match(decal.Texture, "%d+") or ""]
			or (tries[part] or 0) >= MAX_TRIES
			or not CheckRange(part.Position, origin, range)
		then
			continue
		end

		const distance = (part.Position - start_pos).Magnitude
		if distance < nearestd then
			nearest = part
			nearestd = distance
		end
	end

	return nearest
end

--- Only collects items, because tokens from bees never stop dropping.
--- With `since` it also collects everything else that dropped right after that, like honey or stickers from a boss.
--- Other tasks have to wait, the loot would be gone after them
const function Collect(origin: Vector3, range: number, since: number?)
	const start = os.clock()
	const visible_tries: { [Instance]: number? } = {}
	local last_busy = start
	local found = false
	const wait_time = if since then BOSS_WAIT_TIME else WAIT_TIME

	while Heartbeat:Wait() and os.clock() - start < MAX_TIME do
		if not State.Active or not StateConfig.autofarm or State.Humanoid.Health == 0 then
			return
		end

		Context.Cancelled = nil
		const start_pos = State.Root.Position
		local id, nearest, nearestd
		local waiting = false

		for i, item in Items do
			const pos = item.Pos

			if
				item.End <= os.clock()
				or item.Tries >= (if item.Item then MAX_TRIES else OTHER_TRIES) and item.NextTry <= os.clock()
				or not CheckRange(pos, origin, range)
			then
				Items[i] = nil
				continue
			elseif not item.Item and (not since or item.Start < since or item.Start > since + OTHER_TIME) then
				continue
			elseif item.NextTry > os.clock() then
				waiting = true
				continue
			end

			const dx, dz = pos.X - start_pos.X, pos.Z - start_pos.Z
			const distance = dx * dx + dz * dz

			if not nearestd or distance < nearestd then
				id = i
				nearest = pos
				nearestd = distance
			end
		end

		if waiting or id then
			last_busy = os.clock()
			found = true
		end

		if id and nearest then
			Context.Cancelled2 = nil
			const reached = FarmParticle(nearest, 2, Items, id)
			const item = Items[id]

			if item and not Context.Cancelled then
				item.Tries += 1
				item.NextTry = os.clock() + RETRY_TIME

				--something is in the way
				if not reached then
					Jump()
				end
			end
		elseif os.clock() - last_busy > FADE_TIME then
			const part = find_visible(origin, range, visible_tries)

			if part then
				Context.Cancelled2 = nil
				visible_tries[part] = (visible_tries[part] or 0) + 1
				if not FarmParticle(part.Position, 2) then
					Jump()
				end
				task.wait(0.3)
			elseif os.clock() - start > wait_time then
				return
			end
		elseif since and not found then
			--already go there while the loot is still dropping
			const offset = Vector3.new(origin.X - start_pos.X, 0, origin.Z - start_pos.Z)
			const far = offset.Magnitude > CENTER_RANGE
			State.Humanoid:Move(if far then offset.Unit else Vector3.zero, false)
		end
	end
end

return {
	Track = Track,
	Stop = Stop,
	Collect = Collect,
}
