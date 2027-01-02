const Types = require("@s/types")
const Remotes = require("@s/remotes")
const SecureCall = Remotes.SecureCall

const ReplicatedStorage = require("@s/services").ReplicatedStorage

local placer: any

--- Stickers that quests ask to be handed over, by name. Quests that are done or over don't count.
const function get_quest_stickers(data: Types.ClientStatCache): { [string]: boolean? }
	const names: { [string]: boolean? } = {}
	const completed: { [string]: boolean? } = {}
	for _, name in data.Quests.Completed do
		completed[name] = true
	end

	const now = workspace:GetServerTimeNow()
	for name, quest in Remotes.QuestData do
		const over = type(quest.Expiration) == "number" and quest.Expiration < now
		if over or completed[name] or type(quest.Tasks) ~= "table" then
			continue
		end

		for _, task_info in quest.Tasks :: { any } do
			const pack = if task_info.Type == "Obtain To Give" then task_info.Pack or task_info.Item else nil
			if type(pack) ~= "table" or pack.Category ~= "Sticker" then
				continue
			end
			for _, sticker in if type(pack.Type) == "table" then pack.Type else { pack.Type } do
				names[sticker] = true
			end
		end
	end
	return names
end

const function get_loose(data: Types.ClientStatCache): { [number]: number }
	const counts: { [number]: number } = {}
	for _, file in if data.Stickers then data.Stickers.Book else {} do
		if not file:IsPlaced() then
			counts[file.TypeID] = (counts[file.TypeID] or 0) + 1
		end
	end
	return counts
end

--- A sticker for the Sticker Stack that nobody will miss: there's a second one, and no quest wants it
const function GetSpare(data: Types.ClientStatCache): (Types.StickerFile?, string?)
	const counts = get_loose(data)
	local wanted: { [string]: boolean? }?

	for _, file in Remotes.GetStackStickers(data) do
		if (counts[file.TypeID] or 0) < 2 or file:IsPlaced() then
			continue
		end

		const sticker = Remotes.GetStickerType(file)
		if not sticker or sticker.CosmeticType ~= "Sticker" or string.find(sticker.Name, "Star Sign", 1, true) then
			continue
		end

		const quests = wanted or get_quest_stickers(data)
		wanted = quests
		if not quests[sticker.Name] then
			return file, sticker.Name
		end
	end
	return nil, nil
end

--- Puts any sticker on the hive, it can be peeled off again. Has to be called next to the hive.
const function Place(data: Types.ClientStatCache): boolean
	const script = ReplicatedStorage.Stickers.StickerPlacer
	placer = placer or require(script) :: any

	local chosen: Types.StickerFile?
	for _, file in if data.Stickers then data.Stickers.Book else {} do
		const sticker = if file:IsPlaced() then nil else Remotes.GetStickerType(file)
		if sticker and sticker.CosmeticType == "Sticker" then
			chosen = file
			break
		end
	end
	if not chosen then
		return false
	end

	for _, surface in SecureCall(placer.GetPlaceableCanvases, script) :: { Instance } do
		const negation, link = surface:FindFirstChild("Negation"), surface:FindFirstChild("TrueCanvas")
		const blocked = negation ~= nil and (negation :: any).Value
		const canvas = if link then (link :: any).Value else nil
		if blocked or not canvas or not surface:IsA("BasePart") then
			continue
		end

		const pos = canvas.CFrame:PointToObjectSpace(surface.Position)
		const _, placed = SecureCall(placer.PlaceSticker, script, chosen, canvas, pos.X, pos.Y)
		return placed == true
	end
	return false
end

return {
	GetSpare = GetSpare,
	Place = Place,
}
