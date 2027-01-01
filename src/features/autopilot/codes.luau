const Remotes = require("@s/remotes")
const State = require("@s/state")
const Report = require("@s/features/autopilot/report")

const Services = require("@s/services")
const Player = Services.LocalPlayer
const HttpService = Services.HttpService

const SAVE_PATH = `atlas/_autopilot_codes_{Player.UserId}.json`
const CODE_INTERVAL = 20
--bee swarm simulator club
const CLUB = 3982592

--code lists don't agree on what still works, an old one only shows a message
const codes: { { read Name: string, read Club: boolean? } } = {
	{ Name = "Wax" },
	{ Name = "Nectar" },
	{ Name = "Roof" },
	{ Name = "38217" },
	{ Name = "BopMaster" },
	{ Name = "Connoisseur" },
	{ Name = "Crawlers" },
	{ Name = "BeesBuzz123" },
	{ Name = "FOURtunate" },
	{ Name = "ThreeBeeVee" },
	{ Name = "GumdropsForScience" },
	{ Name = "15MMembers", Club = true },
	{ Name = "ClubBean", Club = true },
}

const tried: { [string]: boolean? } = {}
local loaded = false
local next_code = 0

const function load()
	if loaded then
		return
	end
	loaded = true

	const ok, content = pcall(function()
		return if isfile(SAVE_PATH) then HttpService:JSONDecode(readfile(SAVE_PATH)) else nil
	end)
	for _, name in if ok and type(content) == "table" then content else {} do
		if type(name) == "string" then
			tried[name] = true
		end
	end
end

const function save()
	const names: { string } = {}
	for name in tried do
		table.insert(names, name)
	end
	pcall(function()
		writefile(SAVE_PATH, HttpService:JSONEncode(names))
	end)
end

--- Tries one code that this account hasn't used yet, every code only gets one attempt
const function RedeemNext()
	if os.clock() < next_code then
		return
	end
	next_code = os.clock() + CODE_INTERVAL
	load()

	const in_club = table.find(Remotes.Cache().Groups or {}, CLUB) ~= nil
	for _, code in codes do
		if tried[code.Name] or code.Club and not in_club then
			continue
		end

		if Report.Dry(`code {code.Name}`, "redeem the code", code.Name) then
			continue
		end

		tried[code.Name] = true
		save()
		assert(State.Console).Log("Redeeming the code", code.Name)
		Remotes.Event.PromoCodeEvent(code.Name)
		return
	end

	--nothing left for now, the club can still be joined later
	next_code = os.clock() + 3600
end

return {
	RedeemNext = RedeemNext,
}
