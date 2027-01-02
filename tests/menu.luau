--!nocheck
-- Clicks in the real menu of the built script, in a fake game. Run it from the repository folder after a build:
--   lune run tests/menu.luau
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")

local Game = require("./fake_game")({
	Files = {
		["atlas/default.json"] = serde.encode("json", {
			autopilot = true,
			autofarm = true,
			autopilot_target = "Guiding Alt",
			autopilot_star_field = { ["Bamboo Field"] = true },
		}),
		["atlas/_autopilot_started_1234567.txt"] = "Guiding Alt",
	},
	Bees = 20,
	Level = 7,
	Honey = 1e8,
})
Game.Start(fs.readFile("dist/script.luau"), "script")
Game.Run(30)

assert(Game.Globals.atlas, "The menu never opened")

local TITLE = "Fields For The Guiding Star"

local function find(root, matches)
	for _, item in root:GetDescendants() do
		if matches(item) then
			return item
		end
	end
	return nil
end
local failed = false
local function same(got, wanted, what: string)
	failed = failed or got ~= wanted
	print(if got == wanted then `ok   {what}` else `FAIL {what}: {got}, not {wanted}`)
end
local function click(item)
	item.Activated:Fire()
	Game.Run(1)
end

--a page is only there while it's open
local tab = find(Game.Globals.atlas, function(item)
	return item.ClassName == "TextLabel" and item.Text == "Autopilot" and item.Parent.ClassName == "TextButton"
end)
assert(tab, "There is no Autopilot tab")
click(tab.Parent)
local setup = find(Game.Globals.atlas, function(item)
	return item.ClassName == "TextButton" and item.Text == "Setup"
end)
assert(setup, "There is no Setup page")
click(setup)
local caption = find(Game.Globals.atlas, function(item)
	return item.Name == "Caption" and item.Text == TITLE
end)
assert(caption, `{TITLE} isn't in the menu`)
local button = caption.Parent
local badge = find(button, function(item)
	return item.ClassName == "TextLabel" and string.find(item.Text, "^%d+/%d+$") ~= nil
end)

local function pick(field: string)
	click(find(button.Parent, function(item)
		return item.ClassName == "TextButton" and item.Name == field
	end))
end

same(badge.Text, "1/5", "the saved field is picked")
click(button)
for _, field in { "Pepper Patch", "Spider Field", "Rose Field", "Clover Field" } do
	pick(field)
end
same(badge.Text, "5/5", "five fields can be picked, locked ones too")
pick("Stump Field")
same(badge.Text, "5/5", "a sixth one can't")
pick("Rose Field")
same(badge.Text, "4/5", "one can be taken out again")
pick("Stump Field")
same(badge.Text, "5/5", "and replaced")

if failed then
	process.exit(1)
end
