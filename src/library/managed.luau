const Types = require("@s/types")
const MARK = " (autopilot)"

--- Shows which settings something else controls right now
return function(items: { Types.SearchItem }, managed: { [string]: boolean? }, enabled: boolean)
	for _, item in items do
		const id = item.ID
		if not id then
			continue
		end

		const text = if enabled and managed[id] then item.Title .. MARK else item.Title
		for _, child in item.Target:GetDescendants() do
			if child:IsA("TextLabel") and (child.Text == item.Title or child.Text == item.Title .. MARK) then
				if child.Text ~= text then
					child.Text = text
				end
				break
			end
		end
	end
end
