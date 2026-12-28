-- The windows and everything they share: buttons, number fields, picking objects in the map
UI = {}
local NAME = "AMT Extended+"
local px = Theme.scale -- for the size of the window, see theme_c.lua. All UI functions take the normal numbers
local WIDTH, HEIGHT = 500, 341
local screenWidth, screenHeight = guiGetScreenSize()
local LEFT, TOP = screenWidth - WIDTH, screenHeight - HEIGHT

local pages = {}  -- all windows in the order of the arrows: {title, create, hide, window}
local current = 1
local parent      -- the window that is being filled right now
local fields, pickers = {}, {}
local popups = {} -- small windows on the left side of the others: {width, height, create, window}
local placed = {}  -- all elements: {element, x, y, width, height} in normal numbers, see UI.setScale
local scale = 1
local resizing    -- the corner of the window is pulled
local SCALE_FILE = "@gui_size.txt"
local CORNER = 20   -- so close to the corner the window can be pulled
local picking     -- the picker that waits for a click in the map
local held          -- the mouse button that picked something with the crosshair, until it is released
local endTyping     -- see UI.isTyping
local blocked = false -- the editor must not react to clicks right now
local PICK_RANGE = 300 -- meters, for the crosshair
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

function UI.isOver(x, y)
	for _, popup in ipairs(popups) do
		local left, top = guiGetPosition(popup.window, false)
		if guiGetVisible(popup.window) and x >= left and x < left + popup.width and y >= top then return true end
	end
	return x >= LEFT and y >= TOP and guiGetVisible(pages[current].window)
end

-- Left, top and width on the screen
function UI.getPlace() return LEFT, TOP, WIDTH end

-- With the crosshair the editor ignores setWorldClickEnabled, but it asks with this event before it selects something
local function refuseSelection()
	if not isCursorShowing() then cancelEvent() end
end

local function setBlocked(value)
	if value == blocked then return end
	blocked = value
	exports.editor_main:setWorldClickEnabled(not value)
	-- Only added while it is needed: the event belongs to the editor, which is surely running then
	local change = value and addEventHandler or removeEventHandler
	change("onClientElementSelect", root, refuseSelection)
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
	for _, popup in ipairs(popups) do guiSetVisible(popup.window, false) end
end

-- create fills it like the windows above. Returns what the two functions below need
function UI.addPopup(title, width, height, create)
	popups[#popups + 1] = {title = title, width = width, height = height, baseWidth = width, baseHeight = height, create = create}
	return popups[#popups]
end

function UI.isShown(popup) return guiGetVisible(popup.window) end

function UI.show(popup, value)
	if not value then endTyping() end
	guiSetVisible(popup.window, value)
end

local function open(index)
	close()
	current = index
	guiSetVisible(pages[index].window, true)
end

---------------------------------------------------------------------------------------------------- Size of the windows

local function place(element, x, y, width, height)
	placed[#placed + 1] = {element, x, y, width, height}
	return element
end

-- 1 = normal size. The windows stay in the corner of the screen, and there must be room for the color wheel beside them
-- and the list of edge_c.lua above them
function UI.setScale(value)
	value = math.min(2, value, (screenWidth - 8) / 710, screenHeight * 0.7 / 341)
	value = math.max(0.7, math.floor(value * 20 + 1e-6) / 20)
	if value == scale then return end
	scale = value
	Theme.setScale(scale)
	WIDTH, HEIGHT = px(500), px(341)
	LEFT, TOP = screenWidth - WIDTH, screenHeight - HEIGHT
	for _, page in ipairs(pages) do
		guiSetPosition(page.window, LEFT, TOP, false)
		guiSetSize(page.window, WIDTH, HEIGHT, false)
	end
	for _, popup in ipairs(popups) do
		popup.width, popup.height = px(popup.baseWidth), px(popup.baseHeight)
		guiSetPosition(popup.window, LEFT - popup.width - 8, screenHeight - popup.height, false)
		guiSetSize(popup.window, popup.width, popup.height, false)
	end
	for _, item in ipairs(placed) do
		guiSetPosition(item[1], px(item[2]), px(item[3]), false)
		guiSetSize(item[1], px(item[4]), px(item[5]), false)
		Theme.updateFont(item[1])
	end
	for _, page in ipairs(pages) do UI.setText(page.sizeButton, math.floor(scale * 100 + 0.5) .. "%") end
	if fileExists(SCALE_FILE) then fileDelete(SCALE_FILE) end
	local file = fileCreate(SCALE_FILE)
	if file then
		fileWrite(file, tostring(scale))
		fileClose(file)
	end
end

local function loadScale()
	local file = fileExists(SCALE_FILE) and fileOpen(SCALE_FILE, true)
	if not file then return end
	local value = tonumber(fileRead(file, 20))
	fileClose(file)
	if value and value == value then UI.setScale(value) end
end

-- Two small buttons, the size between them (a click makes it normal again), and the corner to pull
local function createSizeButtons(page)
	UI.button(15, 25, 22, 20, "-", function() UI.setScale(scale - 0.1) end)
	page.sizeButton = UI.button(39, 25, 46, 20, "100%", function() UI.setScale(1) end)
	UI.button(87, 25, 22, 20, "+", function() UI.setScale(scale + 0.1) end)
	UI.pad(0, 0, 14, 14, Theme.drawCorner, function() end)
	-- The title bar of the window is always above the corner and takes the click, so it arrives at the window
	addEventHandler("onClientGUIMouseDown", page.window, function(button, x, y)
		if Theme.isPressed(button, x) and x < LEFT + px(CORNER) and y < TOP + px(CORNER) then resizing = true end
	end)
end

addEventHandler("onClientRender", root, function()
	if not resizing then return end
	resizing = getKeyState("mouse1") and isCursorShowing() and guiGetVisible(pages[current].window)
	if not resizing then return end
	UI.grabbed = true
	local x, y = getCursorPosition()
	UI.setScale(math.max((1 - x) * screenWidth / 500, (1 - y) * screenHeight / 341))
end)

addEventHandler("onClientResourceStart", resourceRoot, function()
	outputChatBox("#3c00ff" .. NAME .. " #FFFFFF- Press F7 to toggle (based on AMT by Arezu and Rextox)", 255, 25, 25, true)
	outputChatBox("Type /des to undo, n to start recording/playing, and m to stop.", 255, 255, 255, true)
	for index, page in ipairs(pages) do
		parent = guiCreateWindow(LEFT, TOP, WIDTH, HEIGHT, NAME, false)
		page.window = parent
		guiWindowSetMovable(parent, false)
		guiWindowSetSizable(parent, false)
		if index == 1 then
			for _, element in ipairs({Theme.createBackground(parent, WIDTH, HEIGHT)}) do place(element, 0, 0, WIDTH, HEIGHT) end
		end
		local title = UI.label(165, 25, 170, page.title) -- between the arrows
		guiLabelSetHorizontalAlign(title, "center")
		page.create()
		Theme.setArrow(UI.button(140, 25, 20, 20, "<", function() open((index - 2) % #pages + 1) end), 180)
		Theme.setArrow(UI.button(340, 25, 20, 20, ">", function() open(index % #pages + 1) end), 0)
		Theme.setSwitch(UI.button(400, 25, 85, 20, "", Theme.toggle))
		createSizeButtons(page)
		Theme.addWindow(parent, title)
	end
	for _, popup in ipairs(popups) do
		parent = guiCreateWindow(LEFT - popup.width - 8, screenHeight - popup.height, popup.width, popup.height, popup.title, false)
		popup.window = parent
		guiWindowSetMovable(parent, false)
		guiWindowSetSizable(parent, false)
		popup.create()
		Theme.addWindow(parent)
	end
	Theme.start()
	loadScale()
	open(1)
	bindKey("F7", "up", function()
		if guiGetVisible(pages[current].window) then close() else open(current) end
	end)
end)

addEventHandler("onClientResourceStop", resourceRoot, function()
	endTyping()
	setBlocked(false)
end)

---------------------------------------------------------------------------------------------------- Elements (only inside of create)

function UI.label(x, y, width, text)
	local label = guiCreateLabel(px(x), px(y), px(width), px(20), text, false, parent)
	guiSetEnabled(label, false)
	return place(label, x, y, width, 20)
end

function UI.button(x, y, width, height, text, click)
	local button = guiCreateButton(px(x), px(y), px(width), px(height), text, false, parent)
	addEventHandler("onClientGUIClick", button, click, false)
	return place(button, x, y, width, height)
end

-- An area that draws itself. paint: see Theme.setPaint. pull(x, y): is called while somebody pulls on it, with the place
-- of the mouse in the area (0 to 1)
local pulled
function UI.pad(x, y, width, height, paint, pull)
	local pad = UI.button(x, y, width, height, "", function() end)
	Theme.setPaint(pad, paint)
	addEventHandler("onClientGUIMouseDown", pad, function(button, x)
		if Theme.isPressed(button, x) then pulled = {pad = pad, pull = pull} end
	end, false)
	return pad
end

addEventHandler("onClientRender", root, function()
	if not pulled then return end
	local window = getElementParent(pulled.pad)
	if not isCursorShowing() or not guiGetVisible(window) then
		pulled = nil
		return
	end
	UI.grabbed = true
	local pad, pull, oldX, oldY = pulled.pad, pulled.pull, pulled.x, pulled.y
	local left, top = guiGetPosition(window, false)
	local x, y = guiGetPosition(pad, false)
	local width, height = guiGetSize(pad, false)
	local mouseX, mouseY = getCursorPosition()
	x = math.max(0, math.min(1, (mouseX * screenWidth - left - x) / width))
	y = math.max(0, math.min(1, (mouseY * screenHeight - top - y) / height))
	-- A short click can be over already, it counts as well
	pulled = getKeyState("mouse1") and {pad = pad, pull = pull, x = x, y = y} or nil
	if x ~= oldX or y ~= oldY then pull(x, y) end
end)

-- A bar with a time in seconds. get: returns the length, the time and the place of the player (or nil).
-- set: is called with the time while somebody pulls on it, and by the mouse wheel
function UI.timeline(x, y, width, height, get, set)
	local bar = UI.pad(x, y, width, height, function(...)
		local length, time, own = get()
		Theme.drawTimeline(length, time, own, ...)
	end, function(at) set(at * get()) end)
	addEventHandler("onClientMouseWheel", bar, function(direction)
		local step = (getKeyState("lshift") or getKeyState("rshift")) and 1 or 0.1
		set(select(2, get()) + direction * step)
	end, false)
	return bar
end

-- The button at the bottom that does the work
function UI.mainButton(text, click)
	local button = UI.button(125, 296, 250, 25, text, click)
	Theme.setPrimary(button)
	return button
end

function UI.box(x, y, width, text, checked)
	return place(guiCreateCheckBox(px(x), px(y), px(width), px(20), text, checked, false, parent), x, y, width, 20)
end

-- What can be typed into a field: valid = the letters that are possible, read = text to value (nil = not finished),
-- letters = other things than numbers can be typed, same = whether two values are shown alike, write = value to text
local NUMBER = {
	valid = "^[0-9%.%-]*$", read = tonumber,
	same = function(a, b) return math.abs(a - b) <= 0.006 end,
	write = function(value) return tostring(math.floor(value * 100 + 0.5) / 100) end,
}

-- The keys of the editor must not react to letters that are typed
local function setFocused(field, value)
	field.focused = value
	if field.kind.letters then guiSetInputEnabled(value) end
end

-- A field for a number, or for something else with kind. It shows the value of get, and calls set when somebody types
function UI.field(x, y, width, get, set, kind)
	kind = kind or NUMBER
	local field = {edit = guiCreateEdit(px(x), px(y), px(width), px(20), tostring(get() or 0), false, parent), window = parent, get = get, kind = kind}
	place(field.edit, x, y, width, 20)
	guiSetProperty(field.edit, "ValidationString", kind.valid)
	addEventHandler("onClientGUIFocus", field.edit, function() setFocused(field, true) end, false)
	addEventHandler("onClientGUIBlur", field.edit, function() setFocused(field, false) end, false)
	addEventHandler("onClientGUIAccepted", field.edit, function() endTyping() end, false)
	addEventHandler("onClientGUIChanged", field.edit, function()
		local value, now = kind.read(guiGetText(field.edit)), get()
		-- Our own guiSetText comes here as well, that is not an input
		if value and now and not kind.same(value, now) then set(value) end
	end, false)
	fields[#fields + 1] = field
	return field.edit
end

-- A field for values[key]
function UI.valueField(x, y, width, values, key)
	return UI.field(x, y, width, function() return values[key] end, function(value) values[key] = value end)
end

-- A button to pick something in the map. getText: its normal text, prompt: while it waits for the click. pick(element, place) is called then.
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
			local windowLeft, windowTop = guiGetPosition(field.window, false)
			left, top = windowLeft + left, windowTop + top
			if not x or x < left or x > left + width or y < top or y > top + height then
				setFocused(field, false)
				guiBlur(field.edit)
			end
		end
	end
end

addEventHandler("onClientClick", root, function(_, press, x, y)
	if press == "down" then endTyping(x, y) end
end)

function UI.isPicking() return picking ~= nil end

local function pickElement(element, place)
	if not element or isElementLocal(element) or not picking.any and getElementType(element) ~= "object" then
		return UI.error("That is not an object of the map.")
	end
	local pick = picking.pick
	picking = nil
	pick(element, place)
end

addEventHandler("onClientClick", root, function(button, press, x, y, worldX, worldY, worldZ, element)
	if not picking or button ~= "left" or press ~= "down" or UI.isOver(x, y) or Edge.isHovered then return end
	pickElement(element, {worldX, worldY, worldZ})
end)

-- Without the cursor there is no onClientClick: pick what is behind the crosshair in the middle of the screen
addEventHandler("onClientKey", root, function(key, press)
	if key == held and not press then held = nil end
	if not picking or not press or key ~= "mouse1" and key ~= "mouse2" or isCursorShowing() or isMTAWindowActive() then return end
	cancelEvent() -- the editor would begin to drag the object
	held = key
	local x, y, z, lookX, lookY, lookZ = getCameraMatrix()
	local from = {x, y, z}
	local to = CurveMath.add(from, CurveMath.mul(CurveMath.unit(CurveMath.sub({lookX, lookY, lookZ}, from)), PICK_RANGE))
	local _, hitX, hitY, hitZ, element = processLineOfSight(x, y, z, to[1], to[2], to[3], true, true, true, true, true, false, false, false, localPlayer)
	pickElement(element, {hitX, hitY, hitZ})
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
		local value = guiGetVisible(field.window) and not field.focused and field.get()
		if value then
			local text, wanted = guiGetText(field.edit), field.kind.write(value)
			local shown = field.kind.read(text)
			if not shown or not field.kind.same(shown, value) or field.kind.letters and text ~= wanted then guiSetText(field.edit, wanted) end
		end
	end
	-- Stay blocked until the button is released, otherwise the editor grabs the object behind it
	setBlocked((picking or UI.grabbed or blocked and (held or getKeyState("mouse1"))) and true or false)
	UI.grabbed = false
end, true, "low-5")
