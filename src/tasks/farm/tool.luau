const Manager = require("@s/core/manager")
const Equipment = require("@s/features/equipment")
const StateConfig = require("@s/core/config").State
const Cache = require("@s/remotes").Cache

--worst first, a quest can leave one of the first ones behind when the game restarts in the middle of it
const TOOLS = {
	"Scooper",
	"Rake",
	"Clippers",
	"Magnet",
	"Vacuum",
	"Super-Scooper",
	"Pulsar",
	"Electro-Magnet",
	"Scissors",
	"Honey Dipper",
	"Scythe",
	"Bubble Wand",
	"Golden Rake",
	"Porcelain Dipper",
	"Petal Wand",
	"Tide Popper",
}
--none of these are worth wearing once there is something better
const LAST_BASIC = 9

local previous_tool: string?

--- The best tool there is, when only a basic one is worn
const function get_better(equipped: string): string?
	const rank = table.find(TOOLS, equipped)
	if not StateConfig.autopilot or not rank or rank > LAST_BASIC then
		return nil
	end

	for i = #TOOLS, rank + 1, -1 do
		if Equipment.CanEquip(TOOLS[i]) then
			return TOOLS[i]
		end
	end
	return nil
end

Manager.Add("tool", function(context)
	const equipped = Cache().EquippedCollector
	const tool = context.Tool or previous_tool or get_better(equipped)

	if not tool then
		return true
	end

	if tool ~= equipped then
		if not Equipment.CanEquip(tool) then
			return true
		end

		if not Equipment.Equip(tool) or Cache().EquippedCollector ~= tool then
			return false
		end

		if context.Tool then
			previous_tool = previous_tool or equipped
		end
	end

	if not context.Tool then
		previous_tool = nil
	end

	return true
end, { "ComboField", "SkipMask", "NoFarm" })

Manager.EnabledTasks.tool = true

return nil
