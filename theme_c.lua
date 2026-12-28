-- The dark look, and the switch back to the old one. In the dark look the real GUI elements are invisible and only take the input, this file draws them.
-- It is drawn below the GUI, so windows of the editor and the console still cover it
Theme = {}
local COLOR = {
	window = tocolor(18, 18, 20, 242),
	header = tocolor(12, 12, 14, 250),
	border = tocolor(48, 48, 53),
	button = tocolor(32, 32, 36),
	buttonHover = tocolor(44, 44, 49),
	buttonPressed = tocolor(26, 26, 29),
	field = tocolor(10, 10, 12),
	fieldDisabled = tocolor(24, 24, 27),
	light = tocolor(228, 228, 232),
	lightHover = tocolor(255, 255, 255),
	text = tocolor(222, 222, 226),
	dim = tocolor(200, 200, 206),
	faint = tocolor(130, 130, 138),
	dark = tocolor(18, 18, 20),
	selection = tocolor(38, 100, 190),
}
local SCALE = 1 -- size of the window, 1 = 500 x 341 pixels. See UI.setScale
function Theme.scale(value) return math.floor(value * SCALE + 0.5) end
local px = Theme.scale
local REGULAR, BOLD = "font/Roboto-Regular.ttf", "font/Roboto-Bold.ttf"
local font, boldFont
local guiFonts -- {normal, bold} for the old design, nil = the ones of MTA
local HEADER = 22
local function createFonts()
	for _, old in ipairs({font, boldFont, unpack(guiFonts or {})}) do
		if isElement(old) then destroyElement(old) end
	end
	font = dxCreateFont(REGULAR, px(9), false, "cleartype_natural") or "default"
	boldFont = dxCreateFont(BOLD, px(9), false, "cleartype_natural") or "default-bold"
	guiFonts = SCALE ~= 1 and {guiCreateFont(REGULAR, px(9)) or "default-normal", guiCreateFont(BOLD, px(9)) or "default-bold-small"} or nil
end
createFonts()
local FILE = "@old_design.txt" -- exists if the player wants the old design
local dark = true
local windows, switches = {}, {}
local alphas = {}   -- the normal alpha of all elements
local arrows = {}   -- button = rotation of its picture in the old design
local paints = {}   -- button = function that draws it, in both designs
local selecting     -- the text field in which the mouse marks something: {element, from}
local active, primary, titles = {}, {}, {}
local focused

function Theme.isDark() return dark end

local function setDark(value)
	dark = value
	for element, alpha in pairs(alphas) do guiSetAlpha(element, (dark or arrows[element] or paints[element]) and 0 or alpha) end
	for _, button in ipairs(switches) do guiSetText(button, dark and "Old design" or "Dark design") end
end

-- Use the design from the last time
function Theme.start() setDark(not fileExists(FILE)) end

function Theme.toggle()
	setDark(not dark)
	if dark then fileDelete(FILE) else fileClose(fileCreate(FILE)) end
end

-- The picture of the old design, call this before the other elements of the window are created. Returns its elements
function Theme.createBackground(window, width, height)
	local image = guiCreateStaticImage(0, 0, width, height, "img/generator_background.png", false, window)
	local panel = guiCreateTabPanel(0, 0, width, height, false, window)
	guiSetEnabled(image, false)
	guiSetEnabled(panel, false)
	return image, panel
end

-- Call this when all elements of the window exist
function Theme.addWindow(window, title)
	windows[#windows + 1] = window
	if title then
		titles[title] = true
		guiSetFont(title, "default-bold-small")
	end
	alphas[window] = guiGetAlpha(window)
	for _, element in ipairs(getElementChildren(window)) do
		alphas[element] = guiGetAlpha(element)
	end
end

function Theme.setArrow(button, rotation) arrows[button] = rotation end
-- paint(x, y, width, height, hovered, over): with over = true it has to be drawn over the GUI
function Theme.setPaint(button, paint) paints[button] = paint end
function Theme.setSwitch(button) switches[#switches + 1] = button end
function Theme.setPrimary(button) primary[button] = true end -- the button that does the work

-- The chosen one of several buttons
function Theme.setActive(button, value)
	if active[button] == value then return end
	active[button] = value
	guiSetProperty(button, "NormalTextColour", value and "FFFFC828" or "FFAAAAAA") -- for the old design
end

addEventHandler("onClientGUIFocus", root, function() focused = source end)
addEventHandler("onClientGUIBlur", root, function() if focused == source then focused = nil end end)

local function drawBorder(x, y, w, h, color)
	dxDrawRectangle(x, y, w, 1, color)
	dxDrawRectangle(x, y + h - 1, w, 1, color)
	dxDrawRectangle(x, y + 1, 1, h - 2, color)
	dxDrawRectangle(x + w - 1, y + 1, 1, h - 2, color)
end

-- Measuring texts and asking for places is slow, and both stay the same
local widths, widthCount = {}, 0
local function getTextWidth(text, own)
	local key = own == boldFont and "b" .. text or text
	if not widths[key] then
		if widthCount > 500 then widths, widthCount = {}, 0 end
		widths[key], widthCount = math.max(1, dxGetTextWidth(text, 1, own)), widthCount + 1
	end
	return widths[key]
end

local places = {} -- {x, y, width, height}, the windows cannot be moved by hand
local function getPlace(element)
	if not places[element] then -- see Theme.setScale
		local x, y = guiGetPosition(element, false)
		places[element] = {x, y, guiGetSize(element, false)}
	end
	return unpack(places[element])
end

-- Everything of the windows gets its new place from UI.setScale, this is for the rest
function Theme.setScale(value)
	SCALE = value
	createFonts()
	HEADER = px(22)
	widths, widthCount, places = {}, 0, {}
end

function Theme.updateFont(element)
	if guiFonts then
		guiSetFont(element, guiFonts[titles[element] and 2 or 1])
	else
		guiSetFont(element, titles[element] and "default-bold-small" or "default-normal")
	end
end

-- A text that is too big for its place gets smaller, so that nothing is cut off
local function drawText(text, x, y, w, h, color, bold, align, vertical)
	local own = bold and boldFont or font
	local size = math.min(1, w / getTextWidth(text, own), h / math.max(1, dxGetFontHeight(1, own)))
	dxDrawText(text, x, y, x + w, y + h, color, size, own, align or "left", vertical or "center")
end

-- A list of keys. rows: {key, text, chosen, color = shown as a small field}
function Theme.drawList(x, y, w, row, title, rows)
	dxDrawRectangle(x, y, w, row * (#rows + 1) + 8, COLOR.window)
	drawBorder(x, y, w, row * (#rows + 1) + 8, COLOR.border)
	drawText(title, x + px(14), y + 4, w - px(28), row, COLOR.lightHover, true)
	for i, item in ipairs(rows) do
		local top = y + 4 + i * row
		if item[3] then dxDrawRectangle(x + 4, top + 1, w - 8, row - 2, COLOR.buttonHover) end
		drawText(item[1], x + px(14), top, px(46), row, tocolor(255, 200, 40), true)
		drawText(item[2], x + px(66), top, w - px(76), row, item[3] and COLOR.lightHover or COLOR.dim, item[3])
		if item.color then
			dxDrawRectangle(x + w - px(54), top + 4, px(40), row - 8, item.color)
			drawBorder(x + w - px(54), top + 4, px(40), row - 8, COLOR.faint)
		end
	end
end

local draw = {}

draw["gui-label"] = function(element, x, y, w, h)
	local r, g, b = guiLabelGetColor(element)
	local color = titles[element] and COLOR.text or r == 255 and g == 255 and b == 255 and COLOR.dim or tocolor(r, g, b)
	-- At the top of its area, like the labels of the GUI
	drawText(guiGetText(element), x, y, w, h, color, titles[element], titles[element] and "center", "top")
end

draw["gui-button"] = function(element, x, y, w, h, hovered, pressed)
	local text = guiGetText(element)
	if primary[element] then
		dxDrawRectangle(x, y, w, h, hovered and not pressed and COLOR.lightHover or COLOR.light)
		drawText(text, x, y, w, h, COLOR.dark, true, "center")
	else
		dxDrawRectangle(x, y, w, h, pressed and COLOR.buttonPressed or hovered and COLOR.buttonHover or COLOR.button)
		drawBorder(x, y, w, h, active[element] and COLOR.light or COLOR.border)
		drawText(text, x + px(5), y, w - px(10), h, active[element] and COLOR.text or COLOR.dim, false, "center")
	end
end

-- Marking text with the mouse. The invisible field does it as well, but with the letters of its own font, so it would mark
-- something else than what is seen here. Deleting, copying and typing over it is done by the field
local function getSelection(element)
	return tonumber(guiGetProperty(element, "SelectionStart")) or 0, tonumber(guiGetProperty(element, "SelectionLength")) or 0
end

-- MTA has no function for it. Without a selection its start is wherever the cursor is, so the cursor has to be there first
local function mark(element, from, to)
	guiSetProperty(element, "SelectionLength", "0")
	guiEditSetCaretIndex(element, math.min(from, to))
	guiSetProperty(element, "SelectionLength", tostring(math.abs(to - from)))
	guiEditSetCaretIndex(element, to)
end

-- The editor triggers onClientGUIMouseDown once more by itself, also when the button is RELEASED (guiworldclick.lua of
-- editor_gui). Then "down" or "up" is there instead of the place of the mouse. Every handler of this event has to check it
function Theme.isPressed(button, x) return button == "left" and tonumber(x) ~= nil end

addEventHandler("onClientGUIMouseDown", root, function(button, x)
	if not tonumber(x) then return end
	selecting = dark and Theme.isPressed(button, x) and getElementType(source) == "gui-edit" and {element = source} or nil
end)

-- A double click marks everything
addEventHandler("onClientGUIDoubleClick", root, function(button)
	if dark and button == "left" and getElementType(source) == "gui-edit" then selecting = {element = source, all = true} end
end)

draw["gui-edit"] = function(element, x, y, w, h, hovered, _, mouseX)
	local enabled = guiGetEnabled(element)
	local text = guiGetText(element)
	local typing = focused == element and enabled
	dxDrawRectangle(x, y, w, h, enabled and COLOR.field or COLOR.fieldDisabled)
	drawBorder(x, y, w, h, typing and COLOR.light or hovered and enabled and COLOR.faint or COLOR.border)
	-- Where the text begins after that many characters
	local left, size = x + px(6), math.min(1, (w - px(8)) / getTextWidth(text, font))
	local function getX(count) return left + (count > 0 and getTextWidth(text:sub(1, count), font) * size or 0) end
	if typing then
		if selecting and selecting.element == element then
			local at = 0
			while at < #text and mouseX > (getX(at) + getX(at + 1)) / 2 do at = at + 1 end
			selecting.from = selecting.from or at
			if selecting.all then mark(element, 0, #text) else mark(element, selecting.from, at) end
			if not getKeyState("mouse1") then selecting = nil end
		end
		local from, length = getSelection(element)
		if length > 0 then dxDrawRectangle(getX(from), y + px(3), getX(from + length) - getX(from), h - px(6), COLOR.selection) end
	end
	drawText(text, left, y, w - px(8), h, enabled and COLOR.text or COLOR.faint)
	if typing and getTickCount() % 1000 < 500 then
		dxDrawRectangle(getX(guiEditGetCaretIndex(element) or #text), y + px(4), 1, h - px(8), COLOR.text)
	end
end

draw["gui-checkbox"] = function(element, x, y, w, h, hovered)
	local size, gap = px(13), px(3)
	local top = y + math.floor((h - size) / 2)
	dxDrawRectangle(x, top, size, size, COLOR.field)
	drawBorder(x, top, size, size, hovered and COLOR.light or COLOR.faint)
	if guiCheckBoxGetSelected(element) then dxDrawRectangle(x + gap, top + gap, size - 2 * gap, size - 2 * gap, COLOR.light) end
	drawText(guiGetText(element), x + px(20), y, w - px(20), h, COLOR.dim)
end

local function drawArrow(element, x, y, w, h, hovered, pressed)
	local color = pressed and tocolor(255, 0, 0) or hovered and tocolor(255, 75, 75) or tocolor(255, 255, 255)
	dxDrawImage(x, y, w, h, "img/cimg.png", arrows[element], 0, 0, color, true)
end

-- The window of the old design is drawn over everything else, so postGUI is needed there
function Theme.drawTimeline(length, time, own, x, y, w, h, hovered, over)
	dxDrawRectangle(x, y, w, h, hovered and COLOR.buttonHover or COLOR.field, over)
	if length > 0 then
		-- A line for every second, or for more of them in a long recording
		local step = 1
		while length / step > 60 do step = step * 5 end
		for second = step, length, step do
			local big = second / step % 5 == 0
			dxDrawRectangle(math.floor(x + second / length * w), y + h - (big and 9 or 5), 1, big and 9 or 5, COLOR.faint, over)
		end
		dxDrawRectangle(x, y + 2, time / length * w, 4, COLOR.dim, over)
		if own then
			local place = math.floor(x + own / length * w)
			dxDrawRectangle(place - 1, y, 3, h, tocolor(0, 200, 255), over)
			local left = place < x + px(34) -- no room on the left side
			dxDrawText("You", left and place + 5 or place - px(30), y, left and place + px(34) or place - 4, y + h, tocolor(0, 200, 255), 1, font,
				left and "left" or "right", "center", false, false, over)
		end
		dxDrawRectangle(math.floor(x + time / length * w) - 2, y - 2, 5, h + 4, tocolor(255, 200, 40), over)
	end
	dxDrawRectangle(x, y, w, 1, COLOR.border, over)
	dxDrawRectangle(x, y + h - 1, w, 1, COLOR.border, over)
end

-- The corner with which the window is made bigger and smaller
function Theme.drawCorner(x, y, w, h, hovered, over)
	local color = hovered and COLOR.lightHover or COLOR.faint
	dxDrawRectangle(x + 3, y + 3, w - 3, 2, color, over)
	dxDrawRectangle(x + 3, y + 3, 2, h - 3, color, over)
end

local function drawWindow(window, mouseX, mouseY)
	local left, top, width, height = getPlace(window)
	if dark then
		dxDrawRectangle(left, top, width, height, COLOR.window)
		dxDrawRectangle(left, top, width, HEADER, COLOR.header)
		drawText(guiGetText(window), left, top, width, HEADER, COLOR.faint, false, "center")
		drawBorder(left, top, width, height, COLOR.border)
	end
	for _, element in ipairs(getElementChildren(window)) do
		-- In the old design only the arrows and what has its own function are drawn
		local own = paints[element]
		local paint = dark and draw[getElementType(element)] or not dark and arrows[element] and drawArrow
		if (own or paint) and guiGetVisible(element) then
			local x, y, w, h = getPlace(element)
			x, y = left + x, top + y
			local hovered = mouseX >= x and mouseX < x + w and mouseY >= y and mouseY < y + h
			if own then
				own(x, y, w, h, hovered, not dark)
			else
				paint(element, x, y, w, h, hovered, hovered and getKeyState("mouse1"), mouseX)
			end
		end
	end
end

-- After everything else, so that lines and knobs of the tools do not cover the window
addEventHandler("onClientRender", root, function()
	local mouseX, mouseY = -1, -1
	if isCursorShowing() then
		local width, height = guiGetScreenSize()
		mouseX, mouseY = getCursorPosition()
		mouseX, mouseY = mouseX * width, mouseY * height
	end
	for _, window in ipairs(windows) do
		if guiGetVisible(window) then drawWindow(window, mouseX, mouseY) end
	end
end, true, "low-10")
