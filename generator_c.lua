-- The window "Generator": loops and wallrides around the selected object
local M = CurveMath
local MAX_OBJECTS = 1000
local MIN_RADIUS = 1
local THIN = 0.25 -- half the thickness (m) below which a side does not count for the number of objects
local PICTURE = 100 -- size of the direction pictures

-- The numbers 1 to 6 for the center and the direction of a loop
local DIRECTIONS = {{0, 0, 1}, {0, 0, -1}, {-1, 0, 0}, {1, 0, 0}, {0, 1, 0}, {0, -1, 0}}
local NAMES = {"Up", "Down", "Left", "Right", "Forward", "Backward"}
local function getAxis(direction) return direction <= 2 and 3 or direction <= 4 and 1 or 2 end
-- Objects that stand upright in the normal directions: {center, direction} (from AMT Extended)
local SPECIAL_DIRECTIONS = {[7657] = {6, 1}, [982] = {6, 1}}

-- While generated objects are not saved, these keys turn them: {field, sign}
local ROTATE_KEYS = {
	arrow_u = {2, 1}, arrow_d = {2, -1}, pgup = {1, 1}, pgdn = {1, -1}, arrow_r = {3, 1}, arrow_l = {3, -1},
}

local values = {loops = 1, objects = 50, times = 1, offset = 100, additional = {0, 0, 0}, continuous = {0, 0, 0}, tilt = {0, 0, 0}}
local settings = {} -- [object] = {radius, center, direction}
local selected      -- the object that was selected last, AMT keeps it when the editor drops it
local pictures = {} -- where the direction pictures are on the screen: {x, y, radius}
local shownKey, shownAt = nil, 0
local unsaved       -- {source, base, loop, elements, key}: generated, but not saved yet
local autoBox, objectsField, problem, button

---------------------------------------------------------------------------------------------------- Calculation

-- The settings of the window as a loop, or nil and the reason why it is not possible
local function getLoop()
	if not isElement(selected) then return nil, "No element has been selected!" end
	local own = settings[selected]
	local objects = math.floor(values.objects * values.times)
	if own.radius < MIN_RADIUS then return nil, "The radius has to be at least " .. MIN_RADIUS .. "." end
	if values.loops <= 0 or objects < 1 then return nil, "Loops and objects have to be more than 0." end
	local count = math.max(1, math.floor(objects * values.loops + 0.5))
	if count > MAX_OBJECTS then return nil, "Too many objects: " .. count .. " (limit " .. MAX_OBJECTS .. ")" end
	return {
		objects = objects, count = count, radius = own.radius, offset = values.offset, center = own.center, direction = own.direction,
		matrix = M.toMatrix(getElementRotation(selected)), tilt = {unpack(values.tilt)},
	}
end

-- Additional and continuous rotation of the user. part: 0 = selected object, 1 = last one of the loop
local function addUserRotation(matrix, part)
	local a, c = values.additional, values.continuous
	return M.addRotation(matrix, a[1] + c[1] * part, a[2] + c[2] * part, a[3] + c[3] * part)
end

-- All objects of the loop: {x, y, z, rx, ry, rz}
local function getPoses(loop, position)
	local center, direction = DIRECTIONS[loop.center], DIRECTIONS[loop.direction]
	local axis = M.cross(direction, center)
	-- Upwards and downwards the offset goes to the same side
	local side = loop.center >= 5 and loop.direction == 2 and M.mul(axis, -1) or axis
	-- The whole loop is tilted, but the objects still begin and end like the selected one
	local tilt = M.addRotation(M.toMatrix(0, 0, 0), unpack(loop.tilt))
	local tilted, back = M.combine(tilt, loop.matrix), M.inverse(tilt)
	local list = {}
	for i = 1, loop.count do
		local angle = 360 / loop.objects * i
		local x, y = math.sin(math.rad(angle)) * loop.radius, (1 - math.cos(math.rad(angle))) * loop.radius
		local place = M.add(M.add(M.mul(direction, x), M.mul(center, y)), M.mul(side, loop.offset / loop.objects * i))
		local turned = M.combine(M.toMatrix(unpack(M.mul(axis, angle))), tilted)
		local pos = M.add(position, M.toWorld(tilted, place))
		list[i] = {pos[1], pos[2], pos[3], M.toRotation(addUserRotation(M.combine(back, turned), i / loop.count))}
	end
	return list
end

-- As many objects as it takes to close the circle
local function updateAutocount()
	local half = Objects.getHalfSize(selected)
	if not half then return end
	local size = half[getAxis(settings[selected].direction)]
	if size < THIN then
		-- A gate or a wall that stands across the way: thousands would fit one behind the other.
		-- Take the next bigger side for the distance instead
		size = math.huge
		for i = 1, 3 do
			if half[i] >= THIN then size = math.min(size, half[i]) end
		end
		if size == math.huge then size = math.max(half[1], half[2], half[3], 0.05) end
	end
	values.objects = math.max(1, math.ceil(math.pi / size * settings[selected].radius))
end

---------------------------------------------------------------------------------------------------- Generate and save

local function setUnsaved(value)
	unsaved = value
	UI.setText(button, value and "Save" or "Generate!")
	if not value then exports.move_keyboard:enable() end
end

-- Everything is undone, so turn the selected object back as well
local function cancel()
	if isElement(unsaved.source) then setElementRotation(unsaved.source, M.toRotation(unsaved.loop.matrix)) end
	setUnsaved(nil)
end

local function getUserKey() return table.concat(values.additional, " ") .. " " .. table.concat(values.continuous, " ") end

-- Generated objects follow the selected one and the rotation fields until they are saved
local function updateUnsaved()
	local source = unsaved.source
	if not isElement(source) then return cancel() end
	if not isElementStreamedIn(source) then return end
	local rotating = getKeyState("lctrl") and exports.editor_main:getSelectedElement() == source
	if rotating ~= unsaved.rotating then
		unsaved.rotating = rotating
		exports.move_keyboard[rotating and "disable" or "enable"](exports.move_keyboard)
	end
	if rotating then
		local slow, medium, fast = exports.move_keyboard:getRotateSpeeds()
		local speed = getKeyState("lshift") and fast or getKeyState("lalt") and slow or medium
		for key, turn in pairs(ROTATE_KEYS) do
			if getKeyState(key) then values.additional[turn[1]] = values.additional[turn[1]] + turn[2] * speed end
		end
	end
	local position, userKey = {getElementPosition(source)}, getUserKey()
	local key = table.concat(position, " ") .. userKey
	if key == unsaved.key then return end
	unsaved.key = key
	if userKey ~= unsaved.userKey then
		unsaved.userKey = userKey
		setElementRotation(source, M.toRotation(addUserRotation(unsaved.loop.matrix, 0)))
	end
	unsaved.poses = getPoses(unsaved.loop, position)
	for i, pose in ipairs(unsaved.poses) do
		local element = unsaved.elements[i]
		if isElement(element) then
			setElementPosition(element, pose[1], pose[2], pose[3])
			setElementRotation(element, pose[4], pose[5], pose[6])
		end
	end
end

local function save()
	updateUnsaved()
	if not unsaved then return end
	local elements, poses = {unsaved.source, unpack(unsaved.elements)}, {}
	local x, y, z = getElementPosition(unsaved.source)
	poses[1] = {x, y, z, getElementRotation(unsaved.source)}
	for i, pose in ipairs(unsaved.poses or {}) do poses[i + 1] = pose end
	triggerServerEvent("onAMTSave", localPlayer, elements, poses)
	setUnsaved(nil)
	for i = 1, 3 do values.additional[i], values.continuous[i] = 0, 0 end
end

local function generate()
	if unsaved then return save() end
	local loop, reason = getLoop()
	if not loop then return UI.error(reason) end
	local source = selected
	Objects.create(source, getPoses(loop, {getElementPosition(source)}), function(elements)
		setUnsaved({source = source, loop = loop, elements = elements})
		exports.editor_main:selectElement(source)
	end, {unsaved = true})
end

addEventHandler("onClientElementDestroyed", root, function()
	-- Undone before it was saved
	if unsaved and (source == unsaved.source or source == unsaved.elements[#unsaved.elements]) then cancel() end
	if source == selected then selected = nil end
end)

addEventHandler("onClientResourceStop", resourceRoot, function()
	if unsaved then exports.move_keyboard:enable() end
end)

---------------------------------------------------------------------------------------------------- Window

local function rotationFields(y, list)
	for i = 1, 3 do UI.valueField(200 + i * 70, y, 50, list, i) end
end

UI.addPage("Generator", function()
	UI.label(25, 54, 40, "Loops:")
	UI.valueField(65, 54, 50, values, "loops")
	UI.label(130, 54, 40, "Radius:")
	UI.field(170, 54, 60, function() return selected and settings[selected].radius or 50 end, function(value)
		if selected then settings[selected].radius = value end
	end)
	UI.label(25, 92, 50, "Objects:")
	objectsField = UI.valueField(75, 92, 60, values, "objects")
	UI.label(140, 92, 10, "x")
	UI.valueField(150, 92, 60, values, "times")
	autoBox = UI.box(25, 124, 130, "Autocount objects", true)
	UI.label(25, 156, 50, "Offset:")
	UI.valueField(75, 156, 60, values, "offset")
	problem = UI.label(25, 190, 235, "")
	guiLabelSetColor(problem, 255, 80, 80)

	for y, text in pairs({[54] = "Additional rotation:", [142] = "Continuous rotation:"}) do
		UI.label(300, y, 125, text)
		for i, name in ipairs({"rotX:", "rotY:", "rotZ:"}) do UI.label(200 + i * 70, y + 20, 50, name) end
	end
	UI.label(300, 230, 170, "Loop tilt X, Y, Z:") -- idea: AMT Extended by farlezz
	rotationFields(94, values.additional)
	rotationFields(182, values.continuous)
	rotationFields(250, values.tilt)
	button = UI.mainButton("Generate!", generate)
end, function() shownKey = nil end)

local function select(element)
	selected = element
	if not settings[element] then
		local special = SPECIAL_DIRECTIONS[getElementModel(element)] or {1, 5}
		settings[element] = {radius = 50, center = special[1], direction = special[2]}
	end
	values.times = 1
end

local function updatePreview()
	local own = settings[selected]
	local key = table.concat({Objects.getKey(selected), values.loops, values.objects, values.times, values.offset, own.radius,
		own.center, own.direction, table.concat(values.tilt, " "), getUserKey()}, " ")
	-- A big preview is built less often
	if key == shownKey or Objects.getPreviewCount() > 150 and getTickCount() - shownAt < 200 then return end
	shownKey, shownAt = key, getTickCount()
	local loop, reason = getLoop()
	UI.setText(problem, reason or "")
	if not loop then return Objects.clearPreview() end
	Objects.showPreview(selected, getPoses(loop, {getElementPosition(selected)}))
end

---------------------------------------------------------------------------------------------------- Direction pictures

local function drawPictureName(picture, name)
	if not isCursorShowing() then return end
	local x, y = getCursorPosition()
	local width, height = guiGetScreenSize()
	if getDistanceBetweenPoints2D(x * width, y * height, picture.x, picture.y) > picture.radius then return end
	local text = name .. " - left click: center, middle click: direction"
	local half, top = dxGetTextWidth(text, 1, "default-bold") / 2, picture.y - picture.radius - 22
	dxDrawRectangle(picture.x - half - 6, top, half * 2 + 12, 18, tocolor(0, 0, 0, 190))
	dxDrawText(text, picture.x - half, top, picture.x + half, top + 18, tocolor(255, 255, 255), 1, "default-bold", "center", "center")
end

local function drawPictures()
	local own = settings[selected]
	local position, matrix = Objects.getPose(selected)
	local camera = {getCameraMatrix()}
	local ropeColor, ropeWidth = tocolor(46, 173, 232), 20
	if Theme.isDark() then ropeColor, ropeWidth = tocolor(205, 205, 212, 170), 8 end
	pictures = {}
	for i, direction in ipairs(DIRECTIONS) do
		local arm = M.toWorld(matrix, M.mul(direction, own.radius))
		local point, behind = M.add(position, arm), M.add(position, M.mul(arm, 1.001))
		dxDrawLine3D(position[1], position[2], position[3], point[1], point[2], point[3], ropeColor, ropeWidth, false, 10)
		local x, y = getScreenFromWorldPosition(unpack(point))
		local x2, y2 = getScreenFromWorldPosition(unpack(behind))
		if x and x2 then
			local size = PICTURE * 100 / M.len(M.sub(point, camera))
			local color = i == own.direction and tocolor(0, 255, 0) or i == own.center and tocolor(255, 0, 0) or tocolor(255, 255, 255)
			dxDrawImage(x - size / 2, y - size / 2, size, size, "img/cimg.png", -math.deg(math.atan2(x - x2, y - y2)) - 90, 0, 0, color, false)
			pictures[i] = {x = x, y = y, radius = size / 2}
			drawPictureName(pictures[i], NAMES[i])
		end
	end
end

-- Left click: center of the loop, middle click: direction. They cannot be on the same axis
local function clickPicture(button, index)
	local own = settings[selected]
	if button == "left" then
		own.center = index
		if getAxis(own.direction) == getAxis(index) then own.direction = index <= 2 and 5 or 1 end
	elseif button == "middle" and getAxis(own.center) ~= getAxis(index) then
		own.direction = index
	end
end

addEventHandler("onClientClick", root, function(button, press, x, y)
	if press ~= "up" or not UI.isOpen("Generator") or UI.isOver(x, y) or not isElement(selected) then return end
	for i = 1, 6 do
		local picture = pictures[i]
		if picture and getDistanceBetweenPoints2D(x, y, picture.x, picture.y) <= picture.radius then return clickPicture(button, i) end
	end
end)

addEventHandler("onClientRender", root, function()
	if unsaved then updateUnsaved() end
	if not UI.isOpen("Generator") then return end
	local element = exports.editor_main:getSelectedElement()
	if element and element ~= selected and getElementType(element) == "object" then select(element) end
	local auto = guiCheckBoxGetSelected(autoBox)
	guiSetEnabled(objectsField, not auto)
	if not isElement(selected) then
		selected = nil
		return
	end
	-- Change the radius with the arrow keys while the editor does not need them
	if not element then
		local change = (getKeyState("arrow_u") and 1 or 0) - (getKeyState("arrow_d") and 1 or 0)
		if change ~= 0 then settings[selected].radius = math.max(MIN_RADIUS, settings[selected].radius + change) end
	end
	if auto then updateAutocount() end
	if not unsaved then updatePreview() end
	drawPictures()
end)
