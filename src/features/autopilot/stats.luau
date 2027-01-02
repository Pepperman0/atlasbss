-- Counts what happened since the last data report. Requires nothing, so everything else can use it.

export type FieldStats = { Seconds: number, Honey: number, Items: { [string]: number } }

export type Period = {
	--os.time of the start and seconds it really ran since then
	Started: number,
	Active: number,
	Sessions: number,
	Honey: number,
	Got: { [string]: number },
	Used: { [string]: number },
	Tasks: { [string]: number },
	Fields: { [string]: FieldStats },
	--counters by group, for example Crafts or Deaths
	Counts: { [string]: { [string]: number } },
	Notes: { string },
	--values at the start, to show what changed
	First: { [string]: number },
}

--the same error with a number in it could make a new entry every time
const MAX_KEYS = 60
const MAX_NOTES = 12
const MAX_KEY_LENGTH = 90

const Stats = {}

const function new(): Period
	return {
		Started = os.time(),
		Active = 0,
		Sessions = 0,
		Honey = 0,
		Got = {},
		Used = {},
		Tasks = {},
		Fields = {},
		Counts = {},
		Notes = {},
		First = {},
	}
end

Stats.Period = new()
--how the last try to give a present went
Stats.Present = "not tried yet"

function Stats.Reset()
	Stats.Period = new()
end

const function is_numbers(value: unknown): boolean
	if type(value) ~= "table" then
		return false
	end
	for name, number in value :: { [unknown]: unknown } do
		if type(name) ~= "string" or type(number) ~= "number" then
			return false
		end
	end
	return true
end

--- Goes on with a saved period after a rejoin. Returns false when it can't be used.
function Stats.Restore(saved: any): boolean
	if type(saved) ~= "table" or type(saved.Started) ~= "number" or type(saved.Active) ~= "number" then
		return false
	end

	const period = new()
	period.Started, period.Active = saved.Started, saved.Active
	period.Sessions = if type(saved.Sessions) == "number" then saved.Sessions else 0
	period.Honey = if type(saved.Honey) == "number" then saved.Honey else 0
	for _, key in { "Got", "Used", "Tasks", "First" } do
		if is_numbers(saved[key]) then
			(period :: any)[key] = saved[key]
		end
	end
	for name, field in if type(saved.Fields) == "table" then saved.Fields else {} do
		if
			type(name) == "string"
			and type(field) == "table"
			and type(field.Seconds) == "number"
			and type(field.Honey) == "number"
			and is_numbers(field.Items)
		then
			period.Fields[name] = field
		end
	end
	for group, counts in if type(saved.Counts) == "table" then saved.Counts else {} do
		if type(group) == "string" and is_numbers(counts) then
			period.Counts[group] = counts
		end
	end
	for _, note in if type(saved.Notes) == "table" then saved.Notes else {} do
		if type(note) == "string" then
			table.insert(period.Notes, note)
		end
	end
	Stats.Period = period
	return true
end

function Stats.Count(group: string, key: string, amount: number?)
	const counts = Stats.Period.Counts[group] or {}
	Stats.Period.Counts[group] = counts

	local name = string.sub(key, 1, MAX_KEY_LENGTH)
	if not counts[name] then
		local size = 0
		for _ in counts do
			size += 1
		end
		if size >= MAX_KEYS then
			name = "other"
		end
	end
	counts[name] = (counts[name] or 0) + (amount or 1)
end

--bought since the last sample, a field didn't drop these
const bought: { [string]: number? } = {}

--- Something that was bought for honey. `item` is the name in the inventory, nil for gear.
function Stats.AddBought(name: string, amount: number, honey: number, item: string?)
	Stats.Count("Bought", name, amount)
	Stats.Count("Spent", name, honey)
	if item then
		bought[item] = (bought[item] or 0) + amount
	end
end

--- Takes what was bought out of what came in since the last sample
function Stats.TakeBought(got: { [string]: number })
	for item, amount in bought do
		const left = (got[item] or 0) - (amount or 0)
		got[item] = if left > 0 then left else nil :: any
	end
	table.clear(bought)
end

function Stats.Note(text: string)
	if #Stats.Period.Notes < MAX_NOTES then
		table.insert(Stats.Period.Notes, text)
	end
end

const function add_all(into: { [string]: number }, items: { [string]: number })
	for name, amount in items do
		into[name] = (into[name] or 0) + amount
	end
end

--- Splits what changed in the inventory into items that were gained and used
function Stats.Compare(
	old: { [string]: number? },
	new_items: { [string]: number? }
): ({ [string]: number }, { [string]: number })
	const got: { [string]: number }, used: { [string]: number } = {}, {}
	for name, amount in new_items do
		const diff = (amount or 0) - (old[name] or 0)
		if diff > 0 then
			got[name] = diff
		elseif diff < 0 then
			used[name] = -diff
		end
	end
	for name, amount in old do
		--an item that ran out can also be gone from the table
		if new_items[name] == nil and amount and amount > 0 then
			used[name] = amount
		end
	end
	return got, used
end

--- `field` is only there when nothing but farming happened
function Stats.Sample(
	seconds: number,
	task_name: string,
	field: string?,
	honey: number,
	got: { [string]: number },
	used: { [string]: number }
)
	const period = Stats.Period
	period.Active += seconds
	period.Honey += honey
	if honey > 0 then
		Stats.Count("Sources", task_name, honey)
	end
	period.Tasks[task_name] = (period.Tasks[task_name] or 0) + seconds
	add_all(period.Got, got)
	add_all(period.Used, used)

	if field then
		const stats: FieldStats = period.Fields[field] or { Seconds = 0, Honey = 0, Items = {} }
		period.Fields[field] = stats
		stats.Seconds += seconds
		stats.Honey += honey
		add_all(stats.Items, got)
	end
end

--- What one harvest gave, `items` is everything that came in while looting it
function Stats.Harvest(planter: string, field: string, items: { [string]: number })
	const key = `{planter} in {field}`
	Stats.Count("Harvests", key)
	for name, amount in items do
		Stats.Count(`Planter {key}`, name, amount)
	end
end

return Stats
