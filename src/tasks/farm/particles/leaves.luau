const Manager = require("@s/core/manager")
const Items = require("@s/listeners/state").Items
const FarmEffect = require("@s/tasks/farm/utils/farm_effect")

--some leaves never clear, the field shouldn't wait for them
const LEAF_TIMEOUT = 4

Manager.Add("leaves", function(context)
	return FarmEffect(context, "leaves", Items.Leaves, LEAF_TIMEOUT)
end, { "NoFarm" })

return nil
