-- Points in the map that are pulled with the mouse, freely or along the arrows of the world axes.
-- points: list of {name, pos, set = function(newPos), base = other end of the line to it (optional)}
Handles = {COLORS = {{230, 60, 60}, {70, 210, 70}, {80, 140, 255}}, AXIS_NAMES = {"X", "Y", "Z"}}
local M = CurveMath
Handles.GRAB = 11 -- how close (pixels) the mouse has to be to grab something

-- Position on the screen, camera, and the direction in which the mouse points
function Handles.getMouse()
	if not isCursorShowing() then return end
	local x, y, wx, wy, wz = getCursorPosition()
	local width, height = guiGetScreenSize()
	local cx, cy, cz = getCameraMatrix()
	local camera = {cx, cy, cz}
	return x * width, y * height, camera, M.unit(M.sub({wx, wy, wz}, camera))
end

function Handles.toScreen(point) return getScreenFromWorldPosition(point[1], point[2], point[3], 1000) end

-- Distance (pixels) from the mouse to the line between two points in the map
function Handles.getDistance(x, y, a, b)
	local ax, ay = Handles.toScreen(a)
	return Handles.getScreenDistance(x, y, ax, ay, Handles.toScreen(b))
end

-- The same between two points on the screen, nil = not visible
function Handles.getScreenDistance(x, y, ax, ay, bx, by)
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
function Handles.getArmLength(point)
	local x, y, z = getCameraMatrix()
	return math.max(1, M.len(M.sub(point, {x, y, z})) * 0.12)
end

---------------------------------------------------------------------------------------------------- Mouse

-- What the mouse is on: {kind = "free"/"axis", index, axis}
function Handles.find(points, x, y)
	if UI.isOver(x, y) then return end
	local best, distance = nil, Handles.GRAB
	for index, point in ipairs(points) do
		local pos = point.pos
		if Handles.getDistance(x, y, pos, pos) < Handles.GRAB then return {kind = "free", index = index} end
		local size = Handles.getArmLength(pos)
		for axis = 1, 3 do
			local d = Handles.getDistance(x, y, pos, M.add(pos, M.mul(getArm(axis), size)))
			if d < distance then best, distance = {kind = "axis", index = index, axis = axis}, d end
		end
	end
	return best
end

-- Begin to pull what was found. Returns the drag for Handles.pull, nil if it is seen from a bad angle
function Handles.grab(points, found, camera, ray)
	local drag = {kind = found.kind, index = found.index, axis = found.axis, pos = points[found.index].pos, normal = ray}
	if drag.kind == "axis" then
		drag.from = getOnAxis(drag.pos, getArm(drag.axis), camera, ray)
	else
		drag.from = getOnPlane(drag.pos, drag.normal, camera, ray)
	end
	return drag.from and drag
end

function Handles.pull(points, drag, camera, ray)
	local point = points[drag.index]
	if not point then return end
	if drag.kind == "axis" then
		local arm = getArm(drag.axis)
		local now = getOnAxis(drag.pos, arm, camera, ray)
		if now and math.abs(now - drag.from) < 3000 then point.set(M.add(drag.pos, M.mul(arm, now - drag.from))) end
	else
		local now = getOnPlane(drag.pos, drag.normal, camera, ray)
		if now then point.set(M.add(drag.pos, M.sub(now, drag.from))) end
	end
end

-- How far the keys move something in this frame, with the keys and speeds of the editor: arrows and page up/down,
-- Alt = slow, Shift = fast. nil = no key is pressed
function Handles.getKeyMove()
	if isMTAWindowActive() or UI.isTyping() then return end
	local function get(plus, minus) return (getKeyState(plus) and 1 or 0) - (getKeyState(minus) and 1 or 0) end
	local right, forward, up = get("arrow_r", "arrow_l"), get("arrow_u", "arrow_d"), get("pgup", "pgdn")
	if right == 0 and forward == 0 and up == 0 then return end
	local slow, medium, fast = exports.move_keyboard:getMoveSpeeds()
	local speed = getKeyState("lalt") and slow or getKeyState("lshift") and fast or medium
	local x, y, _, lookX, lookY = getCameraMatrix()
	local look = M.unit({lookX - x, lookY - y, 0}) or {0, 1, 0}
	return M.mul({look[1] * forward + look[2] * right, look[2] * forward - look[1] * right, up}, speed)
end

---------------------------------------------------------------------------------------------------- Drawing

function Handles.drawLine(a, b, color, width)
	-- Lines are drawn above everything, so leave them out where the window is
	for _, point in ipairs({a, b}) do
		local x, y = getScreenFromWorldPosition(unpack(point))
		if x and UI.isOver(x, y) then return end
	end
	-- The width grows with the distance, otherwise far lines disappear
	dxDrawLine3D(a[1], a[2], a[3], b[1], b[2], b[3], color, Handles.getArmLength(a) * width, true)
end

function Handles.drawKnob(point, color, marked, text)
	local x, y = getScreenFromWorldPosition(unpack(point))
	if not x then return end
	local size = marked and 16 or 12
	dxDrawRectangle(x - size / 2 - 2, y - size / 2 - 2, size + 4, size + 4, tocolor(0, 0, 0, 200))
	dxDrawRectangle(x - size / 2, y - size / 2, size, size, color)
	dxDrawText(text, x + 15, y - 8, x + 15, y - 8, tocolor(255, 255, 255, 230), 1, "default-bold")
end

-- current: what is pulled, or what the mouse is on
function Handles.draw(points, current)
	for index, point in ipairs(points) do
		local pos, marked = point.pos, current.index == index and current.kind
		local size = Handles.getArmLength(pos)
		if point.base then Handles.drawLine(point.base, pos, tocolor(255, 255, 255, 130), 0.5) end
		for axis, color in ipairs(Handles.COLORS) do
			local active = marked == "axis" and current.axis == axis
			local tip = M.add(pos, M.mul(getArm(axis), size))
			Handles.drawLine(pos, tip, active and tocolor(255, 255, 0) or tocolor(unpack(color)), active and 1.6 or 1)
			local x, y = getScreenFromWorldPosition(unpack(tip))
			if x then dxDrawText(Handles.AXIS_NAMES[axis], x - 4, y - 8, x, y, tocolor(unpack(color)), 1.2, "default-bold") end
		end
		Handles.drawKnob(pos, tocolor(255, 255, 255), marked == "free", point.name)
	end
end
