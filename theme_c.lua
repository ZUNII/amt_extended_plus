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
	dim = tocolor(146, 146, 154),
	faint = tocolor(96, 96, 103),
	dark = tocolor(18, 18, 20),
}
local HEADER = 22
local FILE = "@old_design.txt" -- exists if the player wants the old design
local windows = {}
local alphas = {}   -- the normal alpha of all elements
local arrows = {}   -- button = rotation of its picture in the old design
local switches = {}
local dark = true
local active, primary, titles = {}, {}, {}
local focused

function Theme.isDark() return dark end

local function setDark(value)
	dark = value
	for element, alpha in pairs(alphas) do guiSetAlpha(element, (dark or arrows[element]) and 0 or alpha) end
	for _, button in ipairs(switches) do guiSetText(button, dark and "Old design" or "Dark design") end
end

-- Call this when all elements of the window exist
function Theme.add(window)
	windows[#windows + 1] = window
	alphas[window] = guiGetAlpha(window)
	for _, element in ipairs(getElementChildren(window)) do alphas[element] = guiGetAlpha(element) end
end

-- Use the design from the last time
function Theme.start() setDark(not fileExists(FILE)) end

function Theme.setArrow(button, rotation) arrows[button] = rotation end

function Theme.addSwitch(button)
	switches[#switches + 1] = button
	addEventHandler("onClientGUIClick", button, function()
		setDark(not dark)
		if not dark then
			local file = fileCreate(FILE)
			if file then fileClose(file) end
		elseif fileExists(FILE) then
			fileDelete(FILE)
		end
	end, false)
end

-- Active = the chosen one of several buttons, primary = the button that does the work
function Theme.setActive(button, value)
	active[button] = value or nil
	guiSetProperty(button, "NormalTextColour", value and "FFFFC828" or "FFAAAAAA") -- for the old design
end
function Theme.setPrimary(button) primary[button] = true end
function Theme.setTitle(label) titles[label] = true end

addEventHandler("onClientGUIFocus", root, function() focused = source end)
addEventHandler("onClientGUIBlur", root, function() if focused == source then focused = nil end end)

local function drawBorder(x, y, w, h, color)
	dxDrawRectangle(x, y, w, 1, color)
	dxDrawRectangle(x, y + h - 1, w, 1, color)
	dxDrawRectangle(x, y + 1, 1, h - 2, color)
	dxDrawRectangle(x + w - 1, y + 1, 1, h - 2, color)
end

local function drawText(text, x, y, w, h, color, font, align)
	dxDrawText(text, x, y, x + w, y + h, color, 1, font or "default", align or "left", "center", true)
end

local draw = {}

draw["gui-label"] = function(element, x, y, w, h)
	local r, g, b = guiLabelGetColor(element)
	local color = titles[element] and COLOR.text or r == 255 and g == 255 and b == 255 and COLOR.dim or tocolor(r, g, b)
	-- At the top of its area, like the labels of the GUI
	dxDrawText(guiGetText(element), x, y, x + w, y + h, color, 1, titles[element] and "default-bold" or "default", "left", "top", true)
end

draw["gui-button"] = function(element, x, y, w, h, hovered, pressed)
	local text = guiGetText(element)
	if primary[element] then
		dxDrawRectangle(x, y, w, h, hovered and not pressed and COLOR.lightHover or COLOR.light)
		drawText(text, x, y, w, h, COLOR.dark, "default-bold", "center")
	else
		dxDrawRectangle(x, y, w, h, pressed and COLOR.buttonPressed or hovered and COLOR.buttonHover or COLOR.button)
		drawBorder(x, y, w, h, active[element] and COLOR.light or COLOR.border)
		drawText(text, x + 2, y, w - 4, h, active[element] and COLOR.text or COLOR.dim, "default", "center")
	end
end

draw["gui-edit"] = function(element, x, y, w, h, hovered)
	local enabled = guiGetEnabled(element)
	local text = guiGetText(element)
	local typing = focused == element and enabled
	dxDrawRectangle(x, y, w, h, enabled and COLOR.field or COLOR.fieldDisabled)
	drawBorder(x, y, w, h, typing and COLOR.light or hovered and enabled and COLOR.faint or COLOR.border)
	drawText(text, x + 7, y, w - 9, h, enabled and COLOR.text or COLOR.faint)
	if typing and getTickCount() % 1000 < 500 then
		local before = dxGetTextWidth(text:sub(1, guiEditGetCaretIndex(element) or #text), 1, "default")
		dxDrawRectangle(x + 7 + math.min(before, w - 10), y + 4, 1, h - 8, COLOR.text)
	end
end

draw["gui-checkbox"] = function(element, x, y, w, h, hovered)
	local top = y + math.floor((h - 13) / 2)
	dxDrawRectangle(x, top, 13, 13, COLOR.field)
	drawBorder(x, top, 13, 13, hovered and COLOR.light or COLOR.faint)
	if guiCheckBoxGetSelected(element) then dxDrawRectangle(x + 3, top + 3, 7, 7, COLOR.light) end
	drawText(guiGetText(element), x + 20, y, w - 20, h, COLOR.dim)
end

-- After everything else, so that lines and knobs of the tools do not cover the window
addEventHandler("onClientRender", root, function()
	local mouseX, mouseY
	if isCursorShowing() then
		local width, height = guiGetScreenSize()
		mouseX, mouseY = getCursorPosition()
		if mouseX then mouseX, mouseY = mouseX * width, mouseY * height end
	end
	if not dark then
		for button, rotation in pairs(arrows) do
			local window = getElementParent(button)
			if guiGetVisible(window) then
				local left, top = guiGetPosition(window, false)
				local x, y = guiGetPosition(button, false)
				local w, h = guiGetSize(button, false)
				x, y = left + x, top + y
				local hovered = mouseX and mouseX >= x and mouseX < x + w and mouseY >= y and mouseY < y + h
				local color = not hovered and tocolor(255, 255, 255) or getKeyState("mouse1") and tocolor(255, 0, 0) or tocolor(255, 75, 75)
				dxDrawImage(x, y, w, h, "img/cimg.png", rotation, 0, 0, color, true)
			end
		end
		return
	end
	for _, window in ipairs(windows) do
		if guiGetVisible(window) then
			local left, top = guiGetPosition(window, false)
			local width, height = guiGetSize(window, false)
			dxDrawRectangle(left, top, width, height, COLOR.window)
			dxDrawRectangle(left, top, width, HEADER, COLOR.header)
			drawText(guiGetText(window), left, top, width, HEADER, COLOR.faint, "default", "center")
			for _, element in ipairs(getElementChildren(window)) do
				local paint = draw[getElementType(element)]
				if paint and guiGetVisible(element) then
					local x, y = guiGetPosition(element, false)
					local w, h = guiGetSize(element, false)
					x, y = left + x, top + y
					local hovered = mouseX and mouseX >= x and mouseX < x + w and mouseY >= y and mouseY < y + h
					paint(element, x, y, w, h, hovered, hovered and getKeyState("mouse1"))
				end
			end
			drawBorder(left, top, width, height, COLOR.border)
		end
	end
end, true, "low-10")
