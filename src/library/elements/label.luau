const Types = require("@s/types")
const Config = require("@s/core/config")
const ShowIf = require("@s/library/show_if")
const TextService = require("@s/services").TextService
const Utils = require("@s/library/utils")

local label_instance: TextLabel

const LINE_HEIGHT = 17

return function(
	parent: Instance,
	text: string,
	id: string?,
	options: Types.LabelOptions?,
	on_height: ((label: TextLabel, height: number) -> ())?
)
	if not label_instance then
		const label = Instance.new("TextLabel")
		label_instance = label

		label.BackgroundTransparency = 1
		label.Font = Enum.Font.GothamMedium
		label.TextColor3 = Color3.new(1, 1, 1)
		label.TextSize = 13
		label.TextXAlignment = Enum.TextXAlignment.Left
		label.Size = UDim2.new(1, 0, 0, 17)
	end

	const label = label_instance:Clone()
	label.Text = text

	local fit: (() -> ())?
	if options and options.Wrap then
		label.TextWrapped = true
		label.TextYAlignment = Enum.TextYAlignment.Top

		local last_height = LINE_HEIGHT
		const function update()
			const width = label.AbsoluteSize.X
			if width <= 0 then
				return
			end

			const bounds = TextService:GetTextSize(label.Text, label.TextSize, label.Font, Vector2.new(width, 10000))
			--an empty line still takes its place, otherwise everything below would jump around
			const height = math.max(LINE_HEIGHT, math.ceil(bounds.Y) + 2)
			if height ~= last_height then
				last_height = height
				label.Size = UDim2.new(1, 0, 0, height)
				if on_height then
					on_height(label, height)
				end
			end
		end
		fit = update
		label:GetPropertyChangedSignal("AbsoluteSize"):Connect(update)
	end

	if id then
		const events = Config.GetEvents(id)

		events.Update = function(new_text)
			if type(new_text) == "string" then
				if label.Text ~= new_text then
					label.Text = new_text
					if fit then
						fit()
					end
				end
			end
		end

		events.GetText = function()
			return label.Text
		end
	end

	local frame = label
	if options and options.Indent then
		frame = Instance.new("Frame")
		frame.BackgroundTransparency = 1
		frame.Size = label.Size

		const icon = Instance.new("ImageLabel")
		icon.BackgroundTransparency = 1
		icon.Image = Utils.IndentIcon
		icon.Position = UDim2.fromOffset(5, 2.5)
		icon.Size = UDim2.fromOffset(12, 12)
		icon.Parent = frame

		label.Position = UDim2.fromOffset(22, 0)
		label.Size = UDim2.new(1, -22, 1, 0)
		label.Parent = frame
	end

	ShowIf.Bind(frame, options and options.ShowIf)
	frame.Parent = parent
	return label
end
