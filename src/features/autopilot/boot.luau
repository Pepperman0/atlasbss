-- Counts starts that never got going, so a broken release is replaced by the last one that worked after a rejoin
const Title = require("@s/build_title")

const BOOT_PATH = "atlas/_autopilot_boot.txt"
const NEW_PATH = "atlas/autopilot_new.luau"
const GOOD_PATH = "atlas/autopilot.luau"
const MAX_BROKEN = 3
--long enough for every task to run at least once
const GOOD_AFTER = 120

const function get_count(): number
	const ok, count = pcall(function(): number?
		return if isfile(BOOT_PATH) then tonumber(readfile(BOOT_PATH)) else 0
	end)
	return if ok and count then count else 0
end

const function Begin()
	pcall(function()
		if not isfolder("atlas") then
			makefolder("atlas")
		end
		writefile(BOOT_PATH, tostring(get_count() + 1))
	end)
end

--- v0.3.1 is also the start of v0.3.10, so the whole version has to match
const function is_this_version(source: string): boolean
	const _, last = string.find(source, Title, 1, true)
	return last ~= nil and string.match(source, "^[%d%.]", last + 1) == nil
end

--- Everything works, so this version is the one to go back to
const function Finish()
	pcall(writefile, BOOT_PATH, "0")
	pcall(function()
		const source = if isfile(NEW_PATH) then readfile(NEW_PATH) else nil
		--the old version can be running while a broken new one is still saved
		if source and is_this_version(source) then
			writefile(GOOD_PATH, source)
		end
	end)
end

--- What a rejoin runs: the newest release, or the last good one when that doesn't load or keeps breaking
const function GetLoader(url: string): string
	return table.concat({
		`local boot, new, good = "{BOOT_PATH}", "{NEW_PATH}", "{GOOD_PATH}"`,
		`local ok, source = pcall(game.HttpGet, game, "{url}")`,
		"local read, count = pcall(function() return tonumber(readfile(boot)) end)",
		`local broken = read and count and count >= {MAX_BROKEN}`,
		`if ok and not broken and loadstring(source) then pcall(writefile, new, source)`,
		"elseif isfile(good) then source = readfile(good) end",
		"loadstring(source)()",
	}, " ")
end

return {
	GOOD_AFTER = GOOD_AFTER,
	Begin = Begin,
	Finish = Finish,
	GetLoader = GetLoader,
}
