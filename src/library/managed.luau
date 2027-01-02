const Types = require("@s/types")
const MARK = " (autopilot)"

--searching every row takes long with a few hundred settings, so the label is kept
const labels: { [Types.SearchItem]: TextLabel? } = {}

const function find_label(item: Types.SearchItem): TextLabel?
	const known = labels[item]
	if known and known:IsDescendantOf(item.Target) then
		return known
	end
	for _, child in item.Target:GetDescendants() do
		if child:IsA("TextLabel") and (child.Text == item.Title or child.Text == item.Title .. MARK) then
			labels[item] = child
			return child
		end
	end
	return nil
end

--- Shows which settings something else controls right now
return function(items: { Types.SearchItem }, managed: { [string]: boolean? }, enabled: boolean)
	for _, item in items do
		const id = item.ID
		if not id then
			continue
		end

		const text = if enabled and managed[id] then item.Title .. MARK else item.Title
		const label = find_label(item)
		if label and label.Text ~= text then
			label.Text = text
		end
	end
end
