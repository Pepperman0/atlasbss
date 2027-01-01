const Types = require("@s/types")
const StateConfig = require("@s/core/config").State

const State = require("@s/state")
const Context = State.Context

const Remotes = require("@s/remotes")
const WaitWhile = require("@s/services").WaitWhile
const FormatNum = require("@s/utils/format").FormatNum

export type Donation = {
	Item: string,
	Amount: number,
}

--replaces the item in the settings
const Planned: { Donation: Donation?, Active: boolean, Dry: boolean } = { Active = false, Dry = false }

const function normalize(name: string): string
	return (string.gsub(string.lower(name), "%s", ""))
end

const function FindItem(): (Types.EggTypeName?, string?)
	const wanted = normalize(StateConfig.windshrine_item)

	for name, item in Remotes.EggTypes do
		if
			item.DonatableToWindShrine
			and (
				normalize(name) == wanted
				or normalize(item.DisplayName) == wanted
				or normalize(item.PluralDisplayName) == wanted
			)
		then
			return name, item.DisplayName
		end
	end

	return nil, nil
end

const function get_donation(): (Types.EggTypeName?, string?, number)
	if Planned.Active then
		const donation = Planned.Donation
		const item = if donation then Remotes.EggTypes[donation.Item :: Types.EggTypeName] else nil
		if Planned.Dry or not donation or not item or not item.DonatableToWindShrine then
			return nil, nil, 0
		end
		return donation.Item :: Types.EggTypeName, item.DisplayName, math.floor(donation.Amount)
	end

	const name, display_name = FindItem()
	return name, display_name, math.floor(StateConfig.windshrine_amount)
end

const function time_left(data: Types.ClientStatCache): number
	const last = data.SystemTimes.WindShrine
	return if last then math.max(3600 - (workspace:GetServerTimeNow() - last), 0) else 0
end

const function GetCooldown(data: Types.ClientStatCache): number
	const remaining = time_left(data)
	if remaining > 0 then
		return remaining
	end

	const item, _, amount = get_donation()
	const can_donate = item and amount >= 1 and (data.Eggs[item] or 0) >= amount
	return if can_donate then 0 else 30
end

const function Donate(): boolean
	const item, display_name, amount = get_donation()
	if not item or amount < 1 or (Remotes.Cache().Eggs[item] or 0) < amount then
		return false
	end

	const console = assert(State.Console)
	console.Status(nil, `Donating {amount}x {display_name} to Wind Shrine`)

	Remotes.Event.WindShrineDonation(item, amount)
	Remotes.Event.WindShrineTrigger()
	Remotes.RefreshCache()

	return WaitWhile(function()
		return not Context.Cancelled and time_left(Remotes.Cache()) <= 0
	end, 4) and not Context.Cancelled
end

const function CheckFavour()
	const shrine = Remotes.Cache().WindShrine
	const notify = assert(State.Notify)
	notify("Wind Shrine", `Favour: {FormatNum(if shrine then shrine.WindyFavor or 0 else 0)}`)
end

return {
	Planned = Planned,
	FindItem = FindItem,
	GetCooldown = GetCooldown,
	Donate = Donate,
	CheckFavour = CheckFavour,
}
