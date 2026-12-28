-- The "Curve" window: fills the way between a start shade and an end shade along a curve that is pulled with the mouse.
Curve = {}
local M = CurveMath
local HANDLE_COLORS = {{230, 60, 60}, {70, 210, 70}, {80, 140, 255}}
local AXIS_NAMES = {"X", "Y", "Z"}
local MODES = {"curve", "rotation", "continuous"}
local RING_STEPS = 36
local GRAB = 11 -- how close (pixels) the mouse has to be to grab something

-- start/finish = shades, handles = {a, b} relative to the shades (in their own rotation), so the curve follows
-- when a shade is moved or turned
local mode = "curve" -- what is pulled with the mouse: the curve, or the rings that turn the shades
local state = {multiplier = 1, axis = 1, swing = 0, bank = 0, rotation = {0, 0, 0}, continuous = {0, 0, 0}}
local preview = {}
local fields = {}
local picking, drag, hover = nil, nil, nil
local pickers = {}     -- name = function(element): what happens with a picked object
local versions = {}    -- the shades of this curve that are in the map, the newest list last. The older ones were replaced
local dimmed           -- shades that are transparent while a new version of them is shown: {[element] = alpha}
local loaded           -- this curve was just taken from the map: a shade of it
local previous         -- the curve before "Continue": {state, versions, last}
local request          -- what the caller of send wants to know when the server answers
local blocked = false  -- the editor must not react to clicks right now
local shades, info     -- the current result
local lastKey, generatedKey, generatedLast
local waiting = false  -- the server is generating
local waitingSince = 0

local function isActive()
	return isAMTWindowOpen(3)
end

-- In the test mode or after deleting, the shades are in another dimension
local function isUsable(element)
	return isElement(element) and getElementDimension(element) == getElementDimension(localPlayer)
end

local function isToolOpen()
	return isAMTWindowOpen(3) or isAMTWindowOpen(4) or isAMTWindowOpen(5)
end

local function isReady()
	return isUsable(state.start) and isUsable(state.finish)
end

local function getHalfSize(element)
	local x1, y1, z1, x2, y2, z2 = getElementBoundingBox(element)
	if not x1 then return end
	local sx, sy, sz = getObjectScale(element)
	sx = sx or 1
	return {(x2 - x1) / 2 * sx, (y2 - y1) / 2 * (sy or sx), (z2 - z1) / 2 * (sz or sx)}
end

local function getPose(element)
	return {getElementPosition(element)}, M.toMatrix(getElementRotation(element))
end

-- Position of the shade that belongs to handle 1 or 2, and the handle in world directions
local function getHandle(index)
	local position, matrix = getPose(index == 1 and state.start or state.finish)
	return position, M.toWorld(matrix, state.handles[index])
end

local function setHandle(index, offset)
	local _, matrix = getPose(index == 1 and state.start or state.finish)
	state.handles[index] = M.toLocal(matrix, offset)
	state.touched = true
end

local function reset(keepAxis)
	state.handles, state.touched, state.swing = nil, false, 0
	if not isReady() then return end
	local half = getHalfSize(state.start)
	if not half then return end -- the model is still loading, tried again in the next frame
	local from, startM = getPose(state.start)
	local to, endM = getPose(state.finish)
	local chord = M.sub(to, from)
	local leave = state.leave and M.toWorld(startM, state.leave)
	if not keepAxis then state.axis = M.findAxis(startM, endM, chord, half, leave) end
	local a, b = M.defaultHandles(startM, endM, chord, state.axis, leave)
	state.handles = {M.toLocal(startM, a), M.toLocal(endM, b)}
end

-- Turn the whole curve around the line from start to end
local function setSwing(value)
	value = (value + 180) % 360 - 180
	if state.handles and isReady() then
		local from, a = getHandle(1)
		local to, b = getHandle(2)
		local line = M.unit(M.sub(to, from))
		if line then
			local angle = math.rad(value - state.swing)
			setHandle(1, M.rotateAround(a, line, angle))
			setHandle(2, M.rotateAround(b, line, angle))
		end
	end
	state.swing = value
end

---------------------------------------------------------------------------------------------------- Preview

local function undim()
	for element, alpha in pairs(dimmed or {}) do
		if isElement(element) then setElementAlpha(element, alpha) end
	end
	dimmed = nil
end

-- The shades that would be replaced by the next "Generate"
local function getReplaced()
	for i = #versions, 1, -1 do
		local list = {}
		for _, element in ipairs(versions[i]) do
			if isUsable(element) then list[#list + 1] = element end
		end
		if #list > 0 then return list end
	end
	return {}
end

local function clearPreview()
	undim()
	for _, object in ipairs(preview) do
		if isElement(object) then destroyElement(object) end
	end
	preview = {}
	lastKey = nil
end

-- Objects are reused, creating them again in every frame while dragging would be slow
-- list: {x, y, z, rx, ry, rz, model}, without a model it is the one of source
local function showPreview(source, list)
	local model, scale = getElementModel(source), getObjectScale(source)
	local dimension, interior = getElementDimension(localPlayer), getElementInterior(source)
	local double = isElementDoubleSided(source)
	for i = #preview, #list + 1, -1 do
		if isElement(preview[i]) then destroyElement(preview[i]) end
		preview[i] = nil
	end
	local normal = model
	for i, shade in ipairs(list) do
		model = shade[7] or normal
		if not isElement(preview[i]) then
			preview[i] = createObject(model, shade[1], shade[2], shade[3], shade[4], shade[5], shade[6])
			if not preview[i] then return end
			setElementCollisionsEnabled(preview[i], false)
			setElementAlpha(preview[i], 150)
		else
			if getElementModel(preview[i]) ~= model then setElementModel(preview[i], model) end
			setElementPosition(preview[i], shade[1], shade[2], shade[3])
			setElementRotation(preview[i], shade[4], shade[5], shade[6])
		end
		setObjectScale(preview[i], scale)
		setElementDoubleSided(preview[i], double)
		setElementDimension(preview[i], dimension)
		setElementInterior(preview[i], interior)
	end
end

local function getKey(s, from, to, half)
	local key = {getElementModel(s.start), s.axis, s.multiplier, s.bank, getElementDimension(localPlayer)}
	local function put(list) for i = 1, 3 do key[#key + 1] = string.format("%.4f", list[i]) end end
	put(from) put(to) put(half)
	put({getElementRotation(s.start)}) put({getElementRotation(s.finish)})
	put(s.handles[1]) put(s.handles[2]) put(s.rotation) put(s.continuous)
	return table.concat(key, " ")
end

-- Everything that M.solve needs, and a key that changes when the result changes
local function getJob(s)
	local half = getHalfSize(s.start)
	if not s.handles or not half then return end
	local from, startM = getPose(s.start)
	local to, endM = getPose(s.finish)
	return {
		startPos = from, endPos = to, startM = startM, endM = endM, half = half, axis = s.axis,
		handleA = M.toWorld(startM, s.handles[1]), handleB = M.toWorld(endM, s.handles[2]),
		multiplier = s.multiplier, rotation = s.rotation, continuous = s.continuous, bank = s.bank,
	}, getKey(s, from, to, half)
end

local function update()
	if not isReady() then
		shades, info = nil, nil
		clearPreview()
		guiSetText(Curve.button, "Generate!")
		return guiSetText(Curve.status, isUsable(state.start) and "Select the next end shade." or "Select a start shade and an end shade.")
	end
	if not state.handles then reset() end
	local job, key = getJob(state)
	if not job or key == lastKey then return end

	local reason
	shades, reason, info = M.solve(job)
	if loaded then generatedKey, generatedLast, loaded = key, loaded, nil end
	if key ~= generatedKey then generatedKey, generatedLast = nil, nil end
	-- Already generated like this: the real shades are standing there
	showPreview(state.start, shades and not generatedKey and shades or {})
	lastKey = key
	local replaced = getReplaced()
	guiSetText(Curve.button, #replaced > 0 and "Replace the curve" or "Generate!")
	if generatedKey then
		undim()
	elseif not dimmed and #replaced > 0 then
		dimmed = {}
		for _, element in ipairs(replaced) do
			dimmed[element] = getElementAlpha(element)
			setElementAlpha(element, 50)
		end
	end
	guiSetText(Curve.status, shades and string.format("Shades: %d (automatic: %d), length: %.0f m", info.count, info.automatic, info.length) or reason)
end

---------------------------------------------------------------------------------------------------- Continue and change

local function copyState()
	local copy = {}
	for name, value in pairs(state) do
		copy[name] = type(value) == "table" and {unpack(value)} or value
	end
	return copy
end

local function setVersions(list)
	undim()
	versions = list
	generatedKey, generatedLast, lastKey, loaded = nil, nil, nil, nil
end

-- The end shade becomes the start shade. leave: the direction in which the track arrives there
local function continueCurve(leave)
	local _, matrix = getPose(state.finish)
	previous = {state = copyState(), versions = versions, last = generatedLast}
	setVersions({})
	state.start, state.finish = state.finish, nil
	state.leave = M.toLocal(matrix, leave)
	state.continuous = {0, 0, 0}
	reset()
end

-- What is saved with the shades in the map
local function pack()
	local values = {state.axis, state.multiplier, state.swing, state.bank}
	for _, list in ipairs({state.handles[1], state.handles[2], state.rotation, state.continuous}) do
		for i = 1, 3 do values[#values + 1] = list[i] end
	end
	for i, value in ipairs(values) do values[i] = string.format("%.5f", value) end
	return table.concat(values, " ") .. "|" .. getElementID(state.start) .. "|" .. getElementID(state.finish)
end

-- Take the settings back from a shade that was generated before
local function loadCurve(element)
	local function fail(text) outputChatBox("#FF2525[AMT Extended+]: #FFFFFF" .. text, 255, 25, 25, true) end
	local mark = getElementData(element, "amtCurve")
	local id = mark and tostring(mark):match("^([^;]+);")
	if not id then return fail("That is not a shade between start and end of a generated curve. Curves from before this function cannot be changed.") end
	local members, moved, data = {}, 0, nil
	for _, object in ipairs(getElementsByType("object")) do
		local own = not isElementLocal(object) and isUsable(object) and getElementData(object, "amtCurve")
		local other, x, y, z = tostring(own or ""):match("^([^;]+);([^;]+);([^;]+);([^;]+)$")
		if other == id then
			data = data or getElementData(object, "amtCurveData") or nil
			local place = {tonumber(x) or 0, tonumber(y) or 0, tonumber(z) or 0}
			if M.len(M.sub(place, {getElementPosition(object)})) < 0.2 then members[#members + 1] = object else moved = moved + 1 end
		end
	end
	local numbers, startID, finishID = tostring(data or ""):match("^([^|]+)|([^|]*)|([^|]*)$")
	local v = {}
	for value in (numbers or ""):gmatch("%S+") do v[#v + 1] = tonumber(value) end
	if #v ~= 16 then return fail("The first and the last shade of this curve are gone, so it cannot be changed any more.") end
	local start, finish = getElementByID(startID), getElementByID(finishID)
	if not start or not finish or not isUsable(start) or not isUsable(finish) then return fail("The start or end shade of this curve is gone.") end
	setVersions({members})
	previous = nil
	state = {
		start = start, finish = finish, axis = v[1], multiplier = v[2], swing = v[3], bank = v[4], touched = true,
		handles = {{v[5], v[6], v[7]}, {v[8], v[9], v[10]}}, rotation = {v[11], v[12], v[13]}, continuous = {v[14], v[15], v[16]},
	}
	loaded = members[#members]
	if moved > 0 then outputChatBox("AMT Extended+: " .. moved .. " shades of this curve were moved or copied by hand. They stay when you replace the curve.", 255, 255, 255) end
end

---------------------------------------------------------------------------------------------------- Mouse

local function getMouse()
	if not isCursorShowing() then return end
	local x, y, wx, wy, wz = getCursorPosition()
	if not x then return end
	local width, height = guiGetScreenSize()
	local cx, cy, cz = getCameraMatrix()
	local camera = {cx, cy, cz}
	return x * width, y * height, camera, M.unit(M.sub({wx, wy, wz}, camera))
end

local function isOverWindow(x, y)
	local window = getAMTWindow(3) -- all windows are in the same place
	local left, top = guiGetPosition(window, false)
	local width, height = guiGetSize(window, false)
	return x >= left and x <= left + width and y >= top and y <= top + height
end

local function getScreenDistance(x, y, a, b)
	local ax, ay = getScreenFromWorldPosition(a[1], a[2], a[3], 1000)
	local bx, by = getScreenFromWorldPosition(b[1], b[2], b[3], 1000)
	if not ax or not bx then return math.huge end
	local dx, dy = bx - ax, by - ay
	local size = dx * dx + dy * dy
	local f = size > 0 and math.max(0, math.min(1, ((x - ax) * dx + (y - ay) * dy) / size)) or 0
	return math.sqrt((x - ax - dx * f) ^ 2 + (y - ay - dy * f) ^ 2)
end

-- Where on the line point + n * axis the mouse is. nil if one looks along the line
local function getOnAxis(point, axis, camera, ray)
	local b = M.dot(axis, ray)
	local size = 1 - b * b
	if size < 0.002 then return end
	local w = M.sub(point, camera)
	return (b * M.dot(ray, w) - M.dot(axis, w)) / size
end

local function getOnPlane(point, normal, camera, ray)
	local d = M.dot(normal, ray)
	if d < 0.01 then return end
	return M.add(camera, M.mul(ray, M.dot(normal, M.sub(point, camera)) / d))
end

local function getArm(index)
	local arm = {0, 0, 0}
	arm[index] = 1
	return arm
end

-- The handles have the same size on the screen, no matter how far away they are
local function getArmLength(point)
	local x, y, z = getCameraMatrix()
	return math.max(1, M.len(M.sub(point, {x, y, z})) * 0.12)
end

-- The rings sit on one shade: the middle one, or for the continuous rotation the last one, that turns the most
local function getRings()
	local frames = info and info.frames
	if mode == "curve" or not frames or #frames == 0 then return end
	local frame = frames[mode == "rotation" and math.ceil(#frames / 2) or #frames]
	return {pos = frame.pos, axes = M.getTurnAxes(frame), progress = mode == "rotation" and 1 or frame.progress}
end

local function getRingPoint(center, axis, size, angle)
	-- Any direction at a right angle to the axis is fine as the beginning
	local a = M.unit(M.cross(axis, math.abs(axis[3]) < 0.9 and {0, 0, 1} or {1, 0, 0}))
	local b = M.cross(axis, a)
	return M.add(center, M.add(M.mul(a, math.cos(angle) * size), M.mul(b, math.sin(angle) * size)))
end

local function findRing(x, y)
	local rings = getRings()
	if not rings then return end
	local size = getArmLength(rings.pos)
	local best, distance = nil, GRAB
	for axis = 1, 3 do
		local before = getRingPoint(rings.pos, rings.axes[axis], size, 0)
		for n = 1, RING_STEPS do
			local angle = n / RING_STEPS * 2 * math.pi
			local point = getRingPoint(rings.pos, rings.axes[axis], size, angle)
			local d = getScreenDistance(x, y, before, point)
			if d < distance then best, distance = {kind = "ring", axis = axis, angle = angle}, d end
			before = point
		end
	end
	return best
end

local function getAngleOnRing(rings, axis, camera, ray)
	local normal = rings.axes[axis]
	local d = M.dot(normal, ray)
	local point = M.add(camera, M.mul(ray, M.dot(normal, M.sub(rings.pos, camera)) / d))
	local zero = getRingPoint({0, 0, 0}, normal, 1, 0)
	local offset = M.sub(point, rings.pos)
	return math.atan2(M.dot(offset, M.cross(normal, zero)), M.dot(offset, zero))
end

local function startRing(x, y, camera, ray)
	local rings = getRings()
	if not rings then drag = nil return end
	-- The number of the drag stays the same until the button is released
	drag.rings, drag.mode, drag.total = rings, mode, 0
	drag.value = state[mode][drag.axis]
	if math.abs(M.dot(rings.axes[drag.axis], ray)) > 0.25 then
		drag.last = getAngleOnRing(rings, drag.axis, camera, ray)
		return
	end
	-- The ring is seen from the side: pull along it instead of around it
	local size = getArmLength(rings.pos)
	local ax, ay = getScreenFromWorldPosition(unpack(getRingPoint(rings.pos, rings.axes[drag.axis], size, drag.angle - 0.05)))
	local bx, by = getScreenFromWorldPosition(unpack(getRingPoint(rings.pos, rings.axes[drag.axis], size, drag.angle + 0.05)))
	if not ax or not bx then drag = nil return end
	local dx, dy = (bx - ax) * 10, (by - ay) * 10 -- pixels per radian
	local square = math.max(dx * dx + dy * dy, 400)
	drag.x, drag.y, drag.dx, drag.dy = x, y, dx / square, dy / square
end

local function updateRing(x, y, camera, ray)
	if drag.last then
		if math.abs(M.dot(drag.rings.axes[drag.axis], ray)) < 0.02 then return end
		local now = getAngleOnRing(drag.rings, drag.axis, camera, ray)
		-- Several turns are possible
		drag.total = drag.total + (now - drag.last + math.pi) % (2 * math.pi) - math.pi
		drag.last = now
	else
		drag.total = (x - drag.x) * drag.dx + (y - drag.y) * drag.dy
	end
	local value = drag.value + math.deg(drag.total) / drag.rings.progress
	if drag.mode == "rotation" then value = (value + 180) % 360 - 180 end
	state[drag.mode][drag.axis] = math.floor(value * 10 + 0.5) / 10
end

local function findHover(x, y)
	if isOverWindow(x, y) then return end
	if mode ~= "curve" then return findRing(x, y) end
	local best, distance = nil, GRAB
	for index = 1, 2 do
		local base, offset = getHandle(index)
		local point = M.add(base, offset)
		local size = getArmLength(point)
		local middle = getScreenDistance(x, y, point, point)
		if middle < GRAB then return {kind = "free", index = index} end
		for axis = 1, 3 do
			local d = getScreenDistance(x, y, point, M.add(point, M.mul(getArm(axis), size)))
			if d < distance then best, distance = {kind = "axis", index = index, axis = axis}, d end
		end
	end
	if info and info.points then
		local knob = M.point(info.points, 0.5)
		if getScreenDistance(x, y, knob, knob) < GRAB + 3 then return {kind = "swing"} end
	end
	return best
end

local function startDrag(x, y, camera, ray)
	drag = hover
	if drag.kind == "ring" then return startRing(x, y, camera, ray) end
	if drag.kind == "swing" then
		drag.x, drag.swing = x, state.swing
		return
	end
	local base, offset = getHandle(drag.index)
	drag.offset, drag.point = offset, M.add(base, offset)
	if drag.kind == "axis" then
		drag.from = getOnAxis(drag.point, getArm(drag.axis), camera, ray)
	else
		drag.normal = ray
		drag.from = getOnPlane(drag.point, drag.normal, camera, ray)
	end
	if not drag.from then drag = nil end
end

local function updateDrag(x, y, camera, ray)
	if drag.kind == "ring" then return updateRing(x, y, camera, ray) end
	if drag.kind == "swing" then
		setSwing(drag.swing + (x - drag.x) * 0.5)
	elseif drag.kind == "axis" then
		local arm = getArm(drag.axis)
		local now = getOnAxis(drag.point, arm, camera, ray)
		if now and math.abs(now - drag.from) < 3000 then setHandle(drag.index, M.add(drag.offset, M.mul(arm, now - drag.from))) end
	else
		local now = getOnPlane(drag.point, drag.normal, camera, ray)
		if now then setHandle(drag.index, M.add(drag.offset, M.sub(now, drag.from))) end
	end
end

local function setBlocked(value)
	if value == blocked then return end
	blocked = value
	exports.editor_main:setWorldClickEnabled(not value)
end

local function getName(element)
	return element and isElement(element) and getElementID(element) or nil
end

-- The other windows pick objects as well
Curve.onNames = {}
function Curve.setPicker(name, pick) pickers[name] = pick end
function Curve.isPicking(name) return picking == name end

local function showNames()
	Theme.setActive(Curve.startButton, picking == "start")
	Theme.setActive(Curve.endButton, picking == "finish")
	guiSetText(Curve.startButton, picking == "start" and "Click on the start shade..." or "Start: " .. (getName(state.start) or "select"))
	guiSetText(Curve.endButton, picking == "finish" and "Click on the end shade..." or "End: " .. (getName(state.finish) or "select"))
	guiSetText(Curve.axisButton, "Direction: " .. AXIS_NAMES[state.axis])
	Theme.setActive(Curve.editButton, picking == "curve")
	guiSetText(Curve.editButton, picking == "curve" and "Click on it..." or "Edit curve")
	for _, show in ipairs(Curve.onNames) do show(picking) end
end

addEventHandler("onClientClick", root, function(button, press, x, y, _, _, _, element)
	if button ~= "left" or press ~= "down" or not isToolOpen() then return end
	if not picking then
		if isActive() and hover and not drag then
			local _, _, camera, ray = getMouse()
			if ray then startDrag(x, y, camera, ray) end
		end
		return
	end
	if isOverWindow(x, y) then return end
	if not element or getElementType(element) ~= "object" or isElementLocal(element) then
		outputChatBox("#FF2525[AMT Extended+]: #FFFFFFThat is not an object of the map. Click on a shade.", 255, 25, 25, true)
	elseif pickers[picking] then
		local pick = pickers[picking]
		picking = nil
		pick(element)
		showNames()
	elseif element == state[picking == "start" and "finish" or "start"] then
		outputChatBox("#FF2525[AMT Extended+]: #FFFFFFStart and end have to be two different objects.", 255, 25, 25, true)
	else
		setVersions({})
		previous = nil
		state[picking] = element
		if picking == "start" then state.leave = nil end
		picking = nil
		reset()
		showNames()
	end
end)

---------------------------------------------------------------------------------------------------- Drawing

-- Lines are drawn above everything, so leave them out where the window is
local function isBehindWindow(point)
	local x, y = getScreenFromWorldPosition(point[1], point[2], point[3])
	return x and isOverWindow(x, y)
end

local function drawLine(a, b, color, width)
	if isBehindWindow(a) or isBehindWindow(b) then return end
	-- The width grows with the distance, otherwise far lines disappear
	dxDrawLine3D(a[1], a[2], a[3], b[1], b[2], b[3], color, getArmLength(a) * width, true)
end

local function drawKnob(point, color, marked, text)
	local x, y = getScreenFromWorldPosition(point[1], point[2], point[3])
	if not x then return end
	local size = marked and 16 or 12
	dxDrawRectangle(x - size / 2 - 2, y - size / 2 - 2, size + 4, size + 4, tocolor(0, 0, 0, 200))
	dxDrawRectangle(x - size / 2, y - size / 2, size, size, color)
	dxDrawText(text, x + 15, y - 8, x + 15, y - 8, tocolor(255, 255, 255, 230), 1, "default-bold")
end

local function drawRings()
	local rings = drag and drag.rings or getRings()
	if not rings then return end
	local current = drag or hover or {}
	local size = getArmLength(rings.pos)
	for axis = 1, 3 do
		local marked = current.axis == axis
		local color = HANDLE_COLORS[axis]
		local shown = marked and tocolor(255, 255, 0) or tocolor(color[1], color[2], color[3])
		local before = getRingPoint(rings.pos, rings.axes[axis], size, 0)
		for n = 1, RING_STEPS do
			local point = getRingPoint(rings.pos, rings.axes[axis], size, n / RING_STEPS * 2 * math.pi)
			drawLine(before, point, shown, marked and 1.2 or 0.7)
			before = point
		end
		if marked then
			local x, y = getScreenFromWorldPosition(rings.pos[1], rings.pos[2], rings.pos[3])
			if x then
				local text = AXIS_NAMES[axis] .. ": " .. state[mode][axis]
				dxDrawText(text, x + 1, y + 1, x + 1, y + 1, tocolor(0, 0, 0), 1.6, "default-bold", "center", "center")
				dxDrawText(text, x, y, x, y, tocolor(255, 255, 0), 1.6, "default-bold", "center", "center")
			end
		end
	end
end

function Curve.drawPath(info)
	for n = 5, #info.samples, 4 do
		drawLine(info.samples[n - 4].pos, info.samples[n].pos, tocolor(255, 200, 40, 220), 0.8)
	end
end

local function drawTools()
	if info and info.samples then Curve.drawPath(info) end
	if mode ~= "curve" then return drawRings() end
	if info and info.points then
		local text = "Rotate curve"
		if drag and drag.kind == "swing" then text = string.format("Rotate curve: %.1f", state.swing) end
		drawKnob(M.point(info.points, 0.5), tocolor(255, 200, 40), (drag or hover or {}).kind == "swing", text)
	end
	local current = drag or hover or {}
	for index = 1, 2 do
		local base, offset = getHandle(index)
		local point = M.add(base, offset)
		local size = getArmLength(point)
		drawLine(base, point, tocolor(255, 255, 255, 130), 0.5)
		for axis = 1, 3 do
			local marked = current.kind == "axis" and current.index == index and current.axis == axis
			local color = HANDLE_COLORS[axis]
			local tip = M.add(point, M.mul(getArm(axis), size))
			drawLine(point, tip, marked and tocolor(255, 255, 0) or tocolor(color[1], color[2], color[3]), marked and 1.6 or 1)
			local x, y = getScreenFromWorldPosition(tip[1], tip[2], tip[3])
			if x then dxDrawText(AXIS_NAMES[axis], x - 4, y - 8, x, y, tocolor(color[1], color[2], color[3]), 1.2, "default-bold") end
		end
		drawKnob(point, tocolor(255, 255, 255), current.kind == "free" and current.index == index, index == 1 and "Start handle" or "End handle")
	end
end

---------------------------------------------------------------------------------------------------- Fields

local function round(value) return math.floor(value * 100 + 0.5) / 100 end

-- Show changed values, but do not disturb somebody who is typing
local function refreshFields()
	for _, field in ipairs(fields) do
		local value = field.get()
		if value and not field.focused then
			local shown = tonumber(guiGetText(field.edit))
			if not shown or math.abs(shown - value) > 0.006 then guiSetText(field.edit, tostring(round(value))) end
		end
	end
end

local function createField(x, y, window, get, set)
	local field = {edit = guiCreateEdit(x, y, 55, 20, "0", false, window), get = get}
	guiSetProperty(field.edit, "ValidationString", "^[0-9%.%-]*$")
	addEventHandler("onClientGUIFocus", field.edit, function() field.focused = true end, false)
	addEventHandler("onClientGUIBlur", field.edit, function() field.focused = false end, false)
	addEventHandler("onClientGUIChanged", field.edit, function()
		local value, now = tonumber(guiGetText(field.edit)), get()
		-- Our own guiSetText comes here as well, that is not an input
		if value and now and math.abs(value - now) > 0.006 then set(value) end
	end, false)
	fields[#fields + 1] = field
	return field
end

local function createLabel(x, y, width, text, window)
	local label = guiCreateLabel(x, y, width, 20, text, false, window)
	guiSetEnabled(label, false)
	return label
end

-- Only what belongs to the current mode is shown in the window
local modeParts = {}
local modeButtons = {}

local function setMode(new)
	mode, drag, hover = new, nil, nil
	for name, parts in pairs(modeParts) do
		for _, element in ipairs(parts) do guiSetVisible(element, name == new) end
	end
	for name, button in pairs(modeButtons) do
		Theme.setActive(button, name == new)
	end
	for _, field in ipairs(fields) do field.focused = false end
end

-- A click function for buttons that pick an object in the map
function Curve.getPick(which)
	return function()
		picking = picking ~= which and which or nil
		drag = nil
		showNames()
	end
end

Curve.createField, Curve.createLabel, Curve.drawLine = createField, createLabel, drawLine
Curve.showPreview, Curve.clearPreview, Curve.getHalfSize, Curve.getPose = showPreview, clearPreview, getHalfSize, getPose

-- The track for the window "Along the curve": the current curve, or the last one if it was just continued.
-- Returns the result of M.solve, a key that changes with it, and its start and end shade
local track = {}
function Curve.getTrack()
	local s = isReady() and state or previous and previous.state
	if not s or not isUsable(s.start) or not isUsable(s.finish) then return end
	if s == state and not state.handles then reset() end
	local job, key = getJob(s)
	if not job then return end
	if key ~= track.key then
		local _, _, info = M.solve(job)
		track = {key = key, info = info}
	end
	if not track.info or not track.info.track then return end
	return track.info, key, s.start, s.finish
end

-- For the recorder: a new shade where the track begins. forward: direction of the car
function Curve.setStart(element, forward)
	local _, matrix = getPose(element)
	setVersions({})
	previous = nil
	state.start, state.finish, state.leave = element, nil, M.toLocal(matrix, forward)
	reset()
	showNames()
end

-- context: is given to Curve.onCreated[purpose] when the objects exist
local function send(source, list, purpose, context, data, replaced)
	if waiting and getTickCount() - waitingSince < 10000 then return end
	waiting, waitingSince, request = true, getTickCount(), context
	triggerServerEvent("onRequestCurve", localPlayer, source, list, purpose, data, replaced)
end
Curve.send = send

function Curve.create(window)
	local pick = Curve.getPick
	Curve.startButton = guiCreateButton(15, 50, 230, 24, "", false, window)
	Curve.endButton = guiCreateButton(255, 50, 230, 24, "", false, window)
	addEventHandler("onClientGUIClick", Curve.startButton, pick("start"), false)
	addEventHandler("onClientGUIClick", Curve.endButton, pick("finish"), false)

	local titles = {curve = "Curve", rotation = "Rotate shades", continuous = "Twist shades"}
	for i, name in ipairs(MODES) do
		modeButtons[name] = guiCreateButton(15 + (i - 1) * 160, 86, 150, 22, titles[name], false, window)
		addEventHandler("onClientGUIClick", modeButtons[name], function() setMode(name) end, false)
		modeParts[name] = {}
	end

	local function part(name, element)
		table.insert(modeParts[name], element)
		return element
	end
	local function row(name, y, text, get, set)
		part(name, createLabel(15, y + 2, 85, text, window))
		for axis = 1, 3 do
			local x = 100 + (axis - 1) * 75
			-- Same colors as the arrows and rings in the map
			local color = HANDLE_COLORS[axis]
			guiLabelSetColor(part(name, createLabel(x, y + 2, 12, AXIS_NAMES[axis], window)), color[1], color[2], color[3])
			part(name, createField(x + 13, y, window, function() return get(axis) end, function(value) set(axis, value) end).edit)
		end
	end
	for index = 1, 2 do
		row("curve", 95 + index * 27, index == 1 and "Start handle" or "End handle", function(axis)
			if not state.handles or not isReady() then return end
			local _, offset = getHandle(index)
			return offset[axis]
		end, function(axis, value)
			local _, offset = getHandle(index)
			offset[axis] = value
			setHandle(index, offset)
		end)
	end
	for _, name in ipairs({"rotation", "continuous"}) do
		row(name, 122, "Degrees", function(axis) return state[name][axis] end, function(axis, value) state[name][axis] = value end)
		part(name, createLabel(15, 151, 310, name == "rotation" and "All shades alike. Pull the rings in the map."
			or "More and more up to the end. Pull the rings.", window))
	end
	part("curve", createLabel(340, 124, 80, "Rotate curve", window))
	part("curve", createField(430, 122, window, function() return state.swing end, setSwing).edit)

	-- How far the track leans into the bend
	part("curve", createLabel(340, 176, 80, "Banking", window))
	part("curve", createField(430, 174, window, function() return state.bank end, function(value)
		if math.abs(value) <= 90 then state.bank = value end
	end).edit)

	Curve.axisButton = part("rotation", guiCreateButton(340, 121, 145, 22, "", false, window))
	addEventHandler("onClientGUIClick", Curve.axisButton, function()
		state.axis = state.axis % 3 + 1
		if not state.touched then reset(true) end
		showNames()
	end, false)
	Curve.resetButton = guiCreateButton(340, 149, 145, 22, "Reset", false, window)
	addEventHandler("onClientGUIClick", Curve.resetButton, function()
		if mode == "curve" then reset() else state[mode] = {0, 0, 0} end
		showNames()
	end, false)

	createLabel(15, 197, 60, "Multiplier", window)
	createField(80, 195, window, function() return state.multiplier end, function(value)
		if value > 0 then state.multiplier = value end
	end)
	Curve.continueBox = guiCreateCheckBox(15, 238, 105, 20, "Continue", true, false, window)
	Curve.editButton = guiCreateButton(385, 236, 100, 25, "", false, window)
	addEventHandler("onClientGUIClick", Curve.editButton, pick("curve"), false)
	Curve.setPicker("curve", loadCurve)
	Curve.status = createLabel(150, 197, 335, "", window)
	Curve.button = guiCreateButton(125, 236, 250, 25, "Generate!", false, window)
	Theme.setPrimary(Curve.button)
	addEventHandler("onClientGUIClick", Curve.button, function()
		update()
		if not isReady() or not shades then
			return outputChatBox("#FF2525[AMT Extended+]: #FFFFFF" .. guiGetText(Curve.status), 255, 25, 25, true)
		elseif generatedKey then
			return outputChatBox("#FF2525[AMT Extended+]: #FFFFFFThis curve is already generated.", 255, 25, 25, true)
		elseif #shades == 0 then
			return outputChatBox("#FF2525[AMT Extended+]: #FFFFFFStart and end already touch. Raise the multiplier for shades in between.", 255, 25, 25, true)
		end
		send(state.start, shades, "curve", {key = lastKey, start = state.start, finish = state.finish, leave = info.samples[#info.samples].dir}, pack(), getReplaced())
	end, false)
	showNames()
	setMode(mode)
end

-- The server has created the shades (or not: empty list). purpose: what the shades are for
Curve.onCreated = {}
addEvent("onCurveGenerated", true)
addEventHandler("onCurveGenerated", root, function(elements, purpose)
	waiting = false
	lastKey = nil -- show or hide the preview again
	if #elements == 0 then return outputChatBox("#FF2525[AMT Extended+]: #FFFFFFThe server has created nothing.", 255, 25, 25, true) end
	outputChatBox("AMT Extended+: " .. #elements .. " objects generated. Ctrl+Z or /des to undo.", 255, 255, 255)
	if purpose ~= "curve" then return Curve.onCreated[purpose](elements, request) end
	-- Something else was selected in the meantime
	if request.start ~= state.start or request.finish ~= state.finish then return end
	undim()
	versions[#versions + 1] = elements
	generatedKey, generatedLast = request.key, elements[#elements]
	if guiCheckBoxGetSelected(Curve.continueBox) then
		continueCurve(request.leave)
		showNames()
	end
end)

-- Undone: the preview comes back
addEvent("onClientElementDestroyed", true)
addEventHandler("onClientElementDestroyed", root, function()
	if source == generatedLast then
		undim()
		generatedKey, generatedLast, lastKey = nil, nil, nil
	elseif previous and source == previous.last and not state.finish and state.start == previous.state.finish then
		-- Already continued: go back to the curve that was undone
		local before = previous
		previous = nil
		setVersions(before.versions)
		state = before.state
		showNames()
	end
end)

addEventHandler("onClientRender", root, function()
	if not isToolOpen() then return end
	refreshFields()
	if not isActive() then
		return setBlocked((picking or (blocked and getKeyState("mouse1"))) and true or false)
	end
	hover = nil
	local x, y, camera, ray = getMouse()
	local held = getKeyState("mouse1")
	local ready = isReady() and state.handles
	if not held or not ready then drag = nil end
	if x and ready and not picking then
		if drag then
			updateDrag(x, y, camera, ray)
		elseif not held then
			hover = findHover(x, y)
		elseif blocked then
			hover = findHover(x, y) -- pressed right now, onClientClick needs it
		end
	end
	-- Stay blocked until the button is released, otherwise the editor grabs the shade behind it
	setBlocked((picking or drag or hover or (blocked and held)) and true or false)
	update()
	if isReady() and state.handles then drawTools() end
end)

function Curve.hide()
	picking, drag, hover = nil, nil, nil
	setBlocked(false)
	clearPreview()
	Along.hide()
	showNames()
end

addEventHandler("onClientResourceStop", resourceRoot, function() setBlocked(false) end)
