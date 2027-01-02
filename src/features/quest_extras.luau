-- Quest tasks that need more than farming: hive combos, bees, stickers and anomalies, and the ones only a player can do

export type QuestExtra = {
	read Kind: "Combo" | "Lobs" | "Bee" | "Tokens" | "Item" | "Sticker" | "Anomaly" | "Mutation" | "Manual",
	--id of a combo, nothing when any of them counts
	read Combo: string?,
	read Bee: string?,
	read Tag: string?,
	read Item: string?,
	--tasks that play the anomaly
	read Tasks: { string }?,
	--what only the player can do about it
	read Why: string?,
}

--makes blue boost lob bombs, so there is something to catch
const LOB_COMBO = "HC332"
--makes honey gifts lob
const GIFT_COMBO = "HC378"

const ANOMALIES: { [string]: { string }? } = {
	BambooShootsGrown = { "bamboo_shoots" },
	RosebudReachedLevel = { "brambles" },
	BramblesDefeated = { "brambles" },
	SunflowerBeamsLevelUps = { "sunflower_beams" },
	SunflowerBeamsReachedLevel = { "sunflower_beams" },
	Activated = { "runes" },
}

--first part of a stat that nothing here can raise
const MANUAL_STATS: { [string]: string? } = {
	ClassicEvent = "the Retro Swarm Challenge has to be played",
	BoostBalls = "boost balls have to be played",
	StickerPrinterUses = "the Sticker Printer is off",
}

const MANUAL_TYPES: { [string]: string? } = {
	["Obtain To Give"] = "the sticker isn't there yet",
	["Earn Badges"] = "a badge has to be earned",
	["Complete RBC Quests"] = "a Robo Bear Challenge has to be played",
	["Complete RBC Round"] = "a Robo Bear Challenge has to be played",
	["Pick Bees In RBC"] = "a Robo Bear Challenge has to be played",
	["Complete Robo Party Rank"] = "a robo party has to be played",
	["Complete Cog Game"] = "the cog game has to be played",
	["Discard Beequips"] = "beequips have to be discarded",
	["Earn Battle Points"] = "battle points have to be earned",
}

--tokens that a field drops, they have the name of the item
const FIELD_ITEMS: { [string]: boolean? } = {
	Blueberry = true,
	Strawberry = true,
	Pineapple = true,
	SunflowerSeed = true,
	Honeysuckle = true,
	Coconut = true,
	Stinger = true,
}

const function manual(why: string): QuestExtra
	return { Kind = "Manual", Why = why }
end

const function read_total(tag: unknown): QuestExtra?
	if type(tag) == "string" then
		if tag == "LobBounces" then
			return { Kind = "Lobs", Combo = LOB_COMBO }
		elseif tag == "StickersPlaced" then
			return { Kind = "Sticker" }
		elseif tag == "NumBeeMutations" then
			return { Kind = "Mutation" }
		elseif string.sub(tag, 1, 3) == "RBC" then
			return manual("a Robo Bear Challenge has to be played")
		end
		const why = MANUAL_STATS[tag]
		return if why then manual(why) else nil
	elseif type(tag) ~= "table" then
		return nil
	end

	const list = tag :: { unknown }
	const first, second = list[1], list[2]
	if first == "RuneAnomalies" and type(second) == "string" then
		const tasks = ANOMALIES[second]
		return if tasks then { Kind = "Anomaly", Tasks = tasks } else nil
	end
	const why = if type(first) == "string" then MANUAL_STATS[first] else nil
	return if why then manual(why) else nil
end

const function is_bamboo(task_info: any): boolean
	const source = task_info.Source
	return source == "Bamboo Shoot" or type(source) == "table" and table.find(source, "Bamboo Shoot") ~= nil
end

const function read_tokens(task_info: any): QuestExtra?
	for _, tag in if type(task_info.Tags) == "table" then task_info.Tags else {} do
		if type(tag) == "string" and string.find(tag, "Honey Gift", 1, true) and string.find(tag, "Lob", 1, true) then
			return { Kind = "Lobs", Combo = GIFT_COMBO }
		end
	end

	const tag = task_info.Tag
	if type(tag) ~= "string" then
		return nil
	elseif tag == "Lob" then
		return { Kind = "Lobs", Combo = LOB_COMBO }
	end

	const item = string.gsub(tag, " ", "")
	return if FIELD_ITEMS[item] then { Kind = "Item", Item = item } else { Kind = "Tokens", Tag = tag }
end

--- What a task needs when it isn't farmed like the others, nil when there is nothing to do for it
return function(task_info: any): QuestExtra?
	const task_type = task_info.Type

	if task_type == "Discover Hive Combos" then
		return { Kind = "Combo", Combo = if type(task_info.Combo) == "string" then task_info.Combo else nil }
	elseif task_type == "Have Total" then
		return read_total(task_info.Tag)
	elseif task_type == "Collect Tokens" then
		return read_tokens(task_info)
	elseif task_type == "Collect Items" then
		const item = task_info.Item
		if is_bamboo(task_info) then
			return { Kind = "Anomaly", Tasks = { "bamboo_shoots" } }
		elseif not task_info.Source and type(item) == "string" and FIELD_ITEMS[item] then
			return { Kind = "Item", Item = item }
		end
		return nil
	elseif task_type == "Have Bees" and type(task_info.BeeType) == "string" then
		return { Kind = "Bee", Bee = task_info.BeeType }
	end

	const why = if type(task_type) == "string" then MANUAL_TYPES[task_type] else nil
	return if why then manual(why) else nil
end
