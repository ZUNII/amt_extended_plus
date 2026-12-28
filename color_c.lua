-- The small window with the color wheel, for the objects on the edge of the track
Color = {}
local PRESETS = {{255, 255, 255}, {255, 0, 0}, {255, 110, 0}, {255, 230, 0}, {0, 255, 60}, {0, 200, 255}, {30, 60, 255}, {160, 40, 255}, {255, 40, 160}, {20, 20, 20}}
local WHITE, BLACK = tocolor(255, 255, 255), tocolor(0, 0, 0)
-- The place on the wheel and on the bar below it, all 0 to 1. A dark color does not say much about it, so it is remembered
local hue, saturation, brightness = 0, 0, 1

local function toColor(value)
	local list = {}
	for i, shift in ipairs({0, 4, 2}) do
		local part = math.max(0, math.min(1, math.abs((hue * 6 + shift) % 6 - 3) - 1))
		list[i] = math.floor((1 - saturation * (1 - part)) * value * 255 + 0.5)
	end
	return unpack(list)
end

-- The color can be changed with the number fields too
local function update()
	local red, green, blue = Edge.getColor()
	red, green, blue = math.floor(red + 0.5), math.floor(green + 0.5), math.floor(blue + 0.5)
	local r, g, b = toColor(brightness)
	if r == red and g == green and b == blue then return end
	local high, low = math.max(red, green, blue), math.min(red, green, blue)
	local range = high - low
	brightness = high / 255
	if high > 0 then saturation = range / high end
	if range > 0 then
		hue = (high == red and (green - blue) / range or high == green and 2 + (blue - red) / range or 4 + (red - green) / range) / 6 % 1
	end
end

local function apply() Edge.setColor(toColor(brightness)) end

local function drawKnob(x, y, w, h, over)
	dxDrawRectangle(x - w / 2 - 2, y - h / 2 - 2, w + 4, h + 4, BLACK, over)
	dxDrawRectangle(x - w / 2 - 1, y - h / 2 - 1, w + 2, h + 2, WHITE, over)
	dxDrawRectangle(x - w / 2, y - h / 2, w, h, tocolor(Edge.getColor()), over)
end

local function drawWheel(x, y, w, h, _, over)
	update()
	dxDrawImage(x, y, w, h, "img/color_wheel.png", 0, 0, 0, WHITE, over)
	local angle = hue * 2 * math.pi
	drawKnob(x + w / 2 * (1 + math.cos(angle) * saturation), y + h / 2 * (1 + math.sin(angle) * saturation), 8, 8, over)
end

local function drawBar(x, y, w, h, _, over)
	dxDrawImage(x, y, w, h, "img/color_bar.png", 0, 0, 0, tocolor(toColor(1)), over)
	drawKnob(x + w * brightness, y + h / 2, 4, h, over)
end

local HEX = {
	letters = true,
	valid = "^#?[0-9A-Fa-f]*$",
	read = function(text)
		local digits = text:match("^#?(%x%x%x%x%x%x)$")
		return digits and "#" .. digits:upper()
	end,
	same = function(a, b) return a == b end,
	write = function(value) return value end,
}

local popup = UI.addPopup("Color", 210, 341, function()
	UI.pad(20, 32, 170, 170, drawWheel, function(x, y)
		x, y = x * 2 - 1, y * 2 - 1
		hue, saturation = math.atan2(y, x) / (2 * math.pi) % 1, math.min(1, math.sqrt(x * x + y * y))
		if brightness == 0 then brightness = 1 end -- everything would stay black
		apply()
	end)
	UI.pad(20, 214, 170, 14, drawBar, function(x)
		brightness = x
		apply()
	end)
	UI.label(20, 244, 30, "Hex")
	local edit = UI.field(50, 242, 75, function() return ("#%02X%02X%02X"):format(Edge.getColor()) end, function(text)
		Edge.setColor(tonumber(text:sub(2, 3), 16), tonumber(text:sub(4, 5), 16), tonumber(text:sub(6, 7), 16))
	end, HEX)
	guiEditSetMaxLength(edit, 7)
	UI.pad(135, 242, 55, 20, function(x, y, w, h, _, over) dxDrawRectangle(x, y, w, h, tocolor(Edge.getColor()), over) end, function() end)
	for i, color in ipairs(PRESETS) do
		UI.pad(20 + (i - 1) * 17, 274, 15, 15, function(x, y, w, h, hovered, over)
			if hovered then dxDrawRectangle(x - 1, y - 1, w + 2, h + 2, WHITE, over) end
			dxDrawRectangle(x, y, w, h, tocolor(unpack(color)), over)
		end, function() Edge.setColor(unpack(color)) end)
	end
	UI.button(20, 300, 170, 25, "Close", function() Color.close() end)
end)

function Color.close() if popup.window and UI.isShown(popup) then UI.show(popup, false) end end
function Color.toggle() UI.show(popup, not UI.isShown(popup)) end
