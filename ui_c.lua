-- The windows and everything they share: buttons, number fields, picking objects in the map
UI = {}
local NAME = "AMT Extended+"
local px = Theme.scale -- for the size of the window, see theme_c.lua. All UI functions take the normal numbers
local WIDTH, HEIGHT = px(500), px(341)
local screenWidth, screenHeight = guiGetScreenSize()
local LEFT, TOP = screenWidth - WIDTH, screenHeight - HEIGHT

local pages = {}  -- all windows in the order of the arrows: {title, create, hide, window}
local current = 1
local parent      -- the window that is being filled right now
local fields, pickers = {}, {}
local picking     -- the picker that waits for a click in the map
local endTyping     -- see UI.isTyping
local blocked = false -- the editor must not react to clicks right now
UI.PAUSE = 30         -- while something is pulled, a preview is calculated again after that many milliseconds
UI.grabbed = false    -- a tool sets this in every frame in which the mouse is on one of its handles

function UI.error(text) outputChatBox("#FF2525[" .. NAME .. "]: #FFFFFF" .. text, 255, 25, 25, true) end
function UI.info(text) outputChatBox(NAME .. ": " .. text, 255, 255, 255) end

-- For texts that are set in every frame: the GUI draws itself again for each guiSetText, even if nothing is new
local texts = {}
function UI.setText(element, text)
	if texts[element] == text then return end
	texts[element] = text
	guiSetText(element, text)
end

---------------------------------------------------------------------------------------------------- Windows

-- create fills the window, hide (optional) is called when it is closed or changed
function UI.addPage(title, create, hide) pages[#pages + 1] = {title = title, create = create, hide = hide} end

function UI.isOpen(title) return pages[current].title == title and guiGetVisible(pages[current].window) end

function UI.isOver(x, y) return x >= LEFT and y >= TOP and guiGetVisible(pages[current].window) end

-- Left, top and width on the screen
function UI.getPlace() return LEFT, TOP, WIDTH end

local function setBlocked(value)
	if value == blocked then return end
	blocked = value
	exports.editor_main:setWorldClickEnabled(not value)
end

-- Remove everything that must not stay when a window is closed or changed
local function close()
	picking = nil
	endTyping()
	setBlocked(false)
	Objects.clearPreview()
	for _, page in ipairs(pages) do
		guiSetVisible(page.window, false)
		if page.hide then page.hide() end
	end
end

local function open(index)
	close()
	current = index
	guiSetVisible(pages[index].window, true)
end

addEventHandler("onClientResourceStart", resourceRoot, function()
	outputChatBox("#3c00ff" .. NAME .. " #FFFFFF- Press F7 to toggle (based on AMT by Arezu and Rextox)", 255, 25, 25, true)
	outputChatBox("Type /des to undo, n to start recording/playing, and m to stop.", 255, 255, 255, true)
	for index, page in ipairs(pages) do
		parent = guiCreateWindow(LEFT, TOP, WIDTH, HEIGHT, NAME, false)
		page.window = parent
		guiWindowSetMovable(parent, false)
		guiWindowSetSizable(parent, false)
		if index == 1 then Theme.createBackground(parent, WIDTH, HEIGHT) end
		local title = UI.label(165, 25, 170, page.title) -- between the arrows
		guiLabelSetHorizontalAlign(title, "center")
		page.create()
		Theme.setArrow(UI.button(140, 25, 20, 20, "<", function() open((index - 2) % #pages + 1) end), 180)
		Theme.setArrow(UI.button(340, 25, 20, 20, ">", function() open(index % #pages + 1) end), 0)
		Theme.setSwitch(UI.button(400, 25, 85, 20, "", Theme.toggle))
		Theme.addWindow(parent, title)
	end
	Theme.start()
	open(1)
	bindKey("F7", "up", function()
		if guiGetVisible(pages[current].window) then close() else open(current) end
	end)
end)

addEventHandler("onClientResourceStop", resourceRoot, function() setBlocked(false) end)

---------------------------------------------------------------------------------------------------- Elements (only inside of create)

function UI.label(x, y, width, text)
	local label = guiCreateLabel(px(x), px(y), px(width), px(20), text, false, parent)
	guiSetEnabled(label, false)
	return label
end

function UI.button(x, y, width, height, text, click)
	local button = guiCreateButton(px(x), px(y), px(width), px(height), text, false, parent)
	addEventHandler("onClientGUIClick", button, click, false)
	return button
end

-- A bar with a time in seconds. get: returns the length, the time and the place of the player (or nil).
-- set: is called with the time while somebody pulls on it, and by the mouse wheel
local pulled
function UI.timeline(x, y, width, height, get, set)
	local bar = UI.button(x, y, width, height, "", function() end)
	Theme.setTimeline(bar, get)
	addEventHandler("onClientGUIMouseDown", bar, function(button)
		if button == "left" then pulled = {bar = bar, get = get, set = set} end
	end, false)
	addEventHandler("onClientMouseWheel", bar, function(direction)
		local step = (getKeyState("lshift") or getKeyState("rshift")) and 1 or 0.1
		set(select(2, get()) + direction * step)
	end, false)
	return bar
end

addEventHandler("onClientRender", root, function()
	if not pulled then return end
	if not getKeyState("mouse1") or not isCursorShowing() or not guiGetVisible(pages[current].window) then
		pulled = nil
		return
	end
	UI.grabbed = true
	local left = LEFT + guiGetPosition(pulled.bar, false)
	local width = guiGetSize(pulled.bar, false)
	local at = math.max(0, math.min(1, (getCursorPosition() * guiGetScreenSize() - left) / width))
	if at ~= pulled.at then
		pulled.at = at
		pulled.set(at * pulled.get())
	end
end)

-- The button at the bottom that does the work
function UI.mainButton(text, click)
	local button = UI.button(125, 296, 250, 25, text, click)
	Theme.setPrimary(button)
	return button
end

function UI.box(x, y, width, text, checked) return guiCreateCheckBox(px(x), px(y), px(width), px(20), text, checked, false, parent) end

-- A field for a number. It shows the value of get, and calls set when somebody types a number
function UI.field(x, y, width, get, set)
	local field = {edit = guiCreateEdit(px(x), px(y), px(width), px(20), tostring(get() or 0), false, parent), window = parent, get = get}
	guiSetProperty(field.edit, "ValidationString", "^[0-9%.%-]*$")
	addEventHandler("onClientGUIFocus", field.edit, function() field.focused = true end, false)
	addEventHandler("onClientGUIBlur", field.edit, function() field.focused = false end, false)
	addEventHandler("onClientGUIAccepted", field.edit, function() endTyping() end, false)
	addEventHandler("onClientGUIChanged", field.edit, function()
		local value, now = tonumber(guiGetText(field.edit)), get()
		-- Our own guiSetText comes here as well, that is not an input
		if value and now and math.abs(value - now) > 0.006 then set(value) end
	end, false)
	fields[#fields + 1] = field
	return field.edit
end

-- A field for values[key]
function UI.valueField(x, y, width, values, key)
	return UI.field(x, y, width, function() return values[key] end, function(value) values[key] = value end)
end

-- A button to pick something in the map. getText: its normal text, prompt: while it waits for the click.
-- any: not only objects. click: do this instead of picking something
function UI.picker(x, y, width, height, prompt, getText, pick, any, click)
	local picker = {window = parent, prompt = prompt, getText = getText, pick = pick, any = any}
	picker.button = UI.button(x, y, width, height, "", click or function() picking = picking ~= picker and picker or nil end)
	pickers[#pickers + 1] = picker
end

function UI.isTyping()
	for _, field in ipairs(fields) do
		if field.focused and guiGetVisible(field.window) then return true end
	end
	return false
end

-- Typing ends with Enter, and with a click on anything else. The GUI does not notice a click into the map or on the
-- list of edge_c.lua, and then the keys would still go into the field
function endTyping(x, y)
	for _, field in ipairs(fields) do
		if field.focused then
			local left, top = guiGetPosition(field.edit, false)
			local width, height = guiGetSize(field.edit, false)
			left, top = LEFT + left, TOP + top
			if not x or x < left or x > left + width or y < top or y > top + height then
				field.focused = false
				guiBlur(field.edit)
			end
		end
	end
end

addEventHandler("onClientClick", root, function(_, press, x, y)
	if press == "down" then endTyping(x, y) end
end)

function UI.isPicking() return picking ~= nil end

addEventHandler("onClientClick", root, function(button, press, x, y, _, _, _, element)
	if not picking or button ~= "left" or press ~= "down" or UI.isOver(x, y) or Edge.isHovered then return end
	if not element or isElementLocal(element) or not picking.any and getElementType(element) ~= "object" then
		return UI.error("That is not an object of the map.")
	end
	local pick = picking.pick
	picking = nil
	pick(element)
end)

---------------------------------------------------------------------------------------------------- Every frame, after the tools

addEventHandler("onClientRender", root, function()
	local window = pages[current].window
	if not guiGetVisible(window) then return end
	for _, picker in ipairs(pickers) do
		if picker.window == window then
			UI.setText(picker.button, picker == picking and picker.prompt or picker.getText())
			Theme.setActive(picker.button, picker == picking)
		end
	end
	-- Show changed values, but do not disturb somebody who is typing
	for _, field in ipairs(fields) do
		local value = field.window == window and not field.focused and field.get()
		if value then
			local shown = tonumber(guiGetText(field.edit))
			if not shown or math.abs(shown - value) > 0.006 then guiSetText(field.edit, tostring(math.floor(value * 100 + 0.5) / 100)) end
		end
	end
	-- Stay blocked until the button is released, otherwise the editor grabs the object behind it
	setBlocked((picking or UI.grabbed or blocked and getKeyState("mouse1")) and true or false)
	UI.grabbed = false
end, true, "low-5")
