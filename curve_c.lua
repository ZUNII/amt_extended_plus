-- The window "Curve": fills the way between a start shade and an end shade along a curve that is pulled with the mouse
Curve = {}
local M = CurveMath
local COLORS, AXIS_NAMES = Handles.COLORS, Handles.AXIS_NAMES
local RING_STEPS = 36
local MAX_ROWS = 10
local SOFT = 100 -- percent, see M.solve

-- What is pulled with the mouse: the curve, or the rings that turn the shades
local mode = "curve"
local MODES = {{"curve", "Curve"}, {"rotation", "Rotate shades"}, {"continuous", "Twist shades"}}
local modeParts, modeButtons = {}, {} -- [mode] = elements that are only shown in this mode / its button

-- start/finish = anchors of the end shades (see Objects.newAnchor), they stay when the shades are deleted.
-- handles = {a, b} relative to the shades (in their own rotation), so the curve follows when a shade is moved or
-- turned. left, right = more rows beside the curve, soft = how gently its ends begin, fixed = the ends of a smooth curve always fit to the end shades. leave = direction in which the track arrives at the start shade, if it is continued. half = half size of the shades
local state = {multiplier = 1, axis = 1, swing = 0, bank = 0, left = 0, right = 0, soft = SOFT, fixed = true, rotation = {0, 0, 0}, continuous = {0, 0, 0}}
local group = Group.new("amtCurve") -- the shades of this curve that are in the map
local shades, info     -- the current result of M.solve
local lastKey          -- what the preview shows
local drag, hover
local found = {}       -- the last result of findHover: {key, hover}
local smooth           -- the curve as one bent object: {poses, previews (with the bent models), data}, see getSmooth
local smoothAt         -- when it is built. Not while something is pulled, that would be slow
local building         -- the work of getSmooth, see Smooth.begin
local solvedAt = 0     -- when the curve was calculated last
local grip             -- the place (0 to 1) where the curve was clicked. It can be pulled there like at the handles
local previous         -- the curve before "Continue": {state, versions, last}

-- What is copied for this curve
local function getSource()
	return group:getSource(state.start and state.start.element) or state.finish and group:getSource(state.finish.element)
end

local function isReady() return state.start and state.finish and getSource() and true or false end

-- Half size of the shades, nil while the model is loading
local function getHalf(s)
	local source = s == state and getSource() or s.start.element
	s.half = Objects.isUsable(source) and Objects.getHalfSize(source) or s.half
	return s.half
end

-- Position of the shade that belongs to handle 1 or 2, and the handle in world directions
local function getHandle(index)
	local position, matrix = Objects.getAnchor(index == 1 and state.start or state.finish)
	return position, M.toWorld(matrix, state.handles[index])
end

local function setHandle(index, offset)
	local _, matrix = Objects.getAnchor(index == 1 and state.start or state.finish)
	state.handles[index] = M.toLocal(matrix, offset)
	state.touched = true
end

-- Handles for a round curve
local function reset(keepAxis)
	state.handles, state.touched, state.swing = nil, false, 0
	local half = isReady() and getHalf(state)
	if not half then return end -- the model is still loading, tried again in the next frame
	local from, startM = Objects.getAnchor(state.start)
	local to, endM = Objects.getAnchor(state.finish)
	local chord = M.sub(to, from)
	local leave = state.leave and M.toWorld(startM, state.leave)
	if not keepAxis then state.axis = M.findAxis(startM, endM, chord, half, leave) end
	local a, b = M.defaultHandles(startM, endM, chord, state.axis, leave)
	-- Out of the smooth curve and not back over it
	if state.finish.out and M.dot(b, state.finish.out) < 0 then b = M.mul(b, -1) end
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

-- A smooth curve begins at the edge of the end shade and not in its middle, there it would not lie on the shade.
-- Returns the place and the handle
local function moveToEdge(anchor, axis, pos, matrix, handle, s)
	local direction, length = M.unit(handle), M.len(handle)
	local half = anchor.half
	local cosine = direction and M.dot(matrix[axis], direction) or 0
	if not half or not s.fixed and math.abs(cosine) < (s.soft > 0 and M.STRAIGHT or 0.85) then return pos, handle end -- the curve leaves the shade sideways
	local move = M.mul(matrix[axis], cosine >= 0 and half[axis] or -half[axis])
	return M.add(pos, move), M.mul(direction, math.max(length - half[axis], length * 0.3))
end

-- Everything that M.solve needs, and a key that changes when the result changes
local function getJob(s)
	local half = getHalf(s)
	if not s.handles or not half then return end
	local from, startM = Objects.getAnchor(s.start)
	local to, endM = Objects.getAnchor(s.finish)
	local key = {Objects.packAnchor(s.start), Objects.packAnchor(s.finish), s.axis, s.multiplier, s.bank, tostring(s.smooth), s.left, s.right, s.soft, tostring(s.fixed), string.format("%.3f %.3f %.3f", unpack(half))}
	for _, list in ipairs({s.handles[1], s.handles[2], s.rotation, s.continuous}) do key[#key + 1] = table.concat(list, " ") end
	local job = {
		startPos = from, endPos = to, startM = startM, endM = endM, half = half, axis = s.axis,
		handleA = M.toWorld(startM, s.handles[1]), handleB = M.toWorld(endM, s.handles[2]),
		multiplier = s.multiplier, rotation = s.rotation, continuous = s.continuous, bank = s.bank,
	}
	-- Remember the size of the end shades, the smooth curve must stay the same when they are deleted
	for _, anchor in ipairs({s.start, s.finish}) do
		anchor.half = Objects.isUsable(anchor.element) and Objects.getHalfSize(anchor.element) or anchor.half or half
	end
	if s.smooth then
		job.startPos, job.handleA = moveToEdge(s.start, s.axis, from, startM, job.handleA, s)
		job.soft, job.fixed = s.soft, s.fixed
		job.endPos, job.handleB = moveToEdge(s.finish, s.axis, to, endM, job.handleB, s)
	end
	job.single = not s.smooth
	if s.left > 0 or s.right > 0 then job.rows = M.getRight(job) > 0 and {s.left, s.right} or {s.right, s.left} end
	return job, table.concat(key, " ")
end

-- The curve as one object, in pieces of about 60 m that fit together without a gap. nil and a reason if not possible
local function getSmooth()
	local source, job = getSource(), getJob(state)
	local model = Smooth.getBaseModel(source)
	if not Smooth.isSupported(model) then
		return nil, "One smooth object is only possible with " .. table.concat(Smooth.MODELS, ", ") .. "."
	end
	job.scale = Smooth.isSmooth(source) and Smooth.getScale(source) or getObjectScale(source)
	state.scale, job.exact = job.scale, true
	local text = Smooth.pack(model, job)
	local shape, reason = Smooth.getShape(text)
	if not shape then return nil, reason end
	local result = {poses = {}, previews = {}, data = {}, length = shape.length}
	for i = 1, shape.pieces do
		local origin = Bend.getPiece(shape, i)
		result.data[i] = i .. "|" .. text
		result.poses[i] = {origin[1], origin[2], origin[3], 0, 0, 0, model}
		local id = Smooth.getModel(result.data[i])
		if not id then return nil, "MTA could not load the bent model." end
		result.previews[i] = {origin[1], origin[2], origin[3], 0, 0, 0, id, smooth = true}
	end
	return result
end

-- now: do not spread it over several frames
local function buildSmooth(now)
	building = building or Smooth.begin(getSmooth)
	local done, result, reason = Smooth.continue(building, now)
	if not done then return end
	smooth, smoothAt, building = result, nil, nil
	if not smooth then return UI.setText(Curve.status, reason) end
	Objects.showPreview(getSource(), smooth.previews)
	Smooth.clean()
end

-- now: do not wait
local function update(now)
	if not isReady() then
		shades, info, lastKey = nil, nil, nil
		group:undim()
		Objects.clearPreview()
		UI.setText(Curve.button, "Generate!")
		return UI.setText(Curve.status, state.start and not state.finish and "Select the next end shade." or "Select a start shade and an end shade.")
	end
	if not state.handles then reset() end
	local job, key = getJob(state)
	if not job then return end
	if key == lastKey then
		if smoothAt and not drag and getTickCount() >= smoothAt then buildSmooth() end
		return
	end
	if not now and getTickCount() - solvedAt < UI.PAUSE then return end
	lastKey, solvedAt, building = key, getTickCount(), nil

	local reason
	shades, reason, info = M.solve(job)
	-- The normal shades are shown until the curve stays like this for a moment
	smooth, smoothAt = nil, state.smooth and shades and getTickCount() + 300 or nil
	group:show(getSource(), shades, key)
	if group.key then smoothAt = nil end
	UI.setText(Curve.button, #group:getMembers() > 0 and "Replace the curve" or "Generate!")
	local rows = 1 + state.left + state.right
	UI.setText(Curve.status, shades and string.format("Shades: %d (automatic: %d), length: %.0f m, rows: %d", #shades, info.automatic, info.length, rows) or reason)
	if state.smooth and shades then UI.setText(Curve.status, string.format("One smooth object, length: %.0f m, rows: %d", info.length, rows)) end
end

---------------------------------------------------------------------------------------------------- Continue and change

-- The ends stay the same tables: they are the same places in the map
local function copyState()
	local copy = {}
	for name, value in pairs(state) do
		copy[name] = type(value) == "table" and not value.pos and {unpack(value)} or value
	end
	return copy
end

-- Another curve begins. members: its shades that are in the map already
local function begin(members)
	group:reset(members)
	previous, lastKey, grip = nil, nil, nil
end

-- A new start or end shade
-- place: where it was clicked, this decides about the end of a smooth curve
local function setEnd(name, element, place)
	local own, other = state[name], state[name == "start" and "finish" or "start"]
	if not Objects.isTrack(element) then return UI.error("Click on the track and not on an object at its edge.") end
	local anchor = Objects.newAnchor(element, place)
	-- Both ends of one smooth curve are fine
	if other and other.element == element and other.number == anchor.number then return UI.error("Start and end have to be two different objects.") end
	if Objects.isMissing(own) and state.handles and #group:getMembers() > 0 then
		-- Only the end shade of a generated curve is gone: put this one in its place, the bend stays
		local index = name == "start" and 1 or 2
		local _, offset = getHandle(index)
		own.element, own.number, own.half = element, anchor.number, nil
		return setHandle(index, offset)
	end
	begin()
	state[name] = anchor
	if Objects.isMissing(other) then state[name == "start" and "finish" or "start"] = nil end
	if name == "start" then
		state.leave = anchor.out and M.toLocal(anchor.m, anchor.out)
		if anchor.out then
			-- Go on with as many rows as it has
			local up = anchor.m[3][3] < 0 and M.mul(anchor.m[3], -1) or anchor.m[3]
			local rows = anchor.rows or {0, 0}
			local right = M.dot(M.cross(anchor.out, up), anchor.across) > 0
			state.left, state.right = rows[right and 1 or 2], rows[right and 2 or 1]
		end
	end
	reset()
end

-- The end shade becomes the start shade. leave: the direction in which the track arrives there
local function continueCurve(leave)
	local _, matrix = Objects.getAnchor(state.finish)
	local before = {state = copyState(), versions = group.versions, last = group.last}
	local source = getSource()
	begin()
	previous, group.source = before, source
	state.start, state.finish = state.finish, nil
	state.leave = M.toLocal(matrix, leave)
	state.continuous = {0, 0, 0}
	reset()
end

-- The settings as text, this is saved with the shades in the map:
-- 20 numbers | ID of the start shade | ID of the end shade | place of the start shade | place of the end shade | half size | scale of a smooth curve |
-- half size of the start shade | half size of the end shade
function Curve.pack(s)
	local values = {s.axis, s.multiplier, s.swing, s.bank}
	for _, list in ipairs({s.handles[1], s.handles[2], s.rotation, s.continuous}) do
		for i = 1, 3 do values[#values + 1] = list[i] end
	end
	values[17], values[18], values[19], values[20] = s.left, s.right, s.soft, s.fixed and 1 or 0
	for i, value in ipairs(values) do values[i] = string.format("%.5f", value) end
	local function getID(anchor) return Objects.isMissing(anchor) and "" or (getElementID(anchor.element):gsub("|", "")) end
	local function getHalf(anchor) return string.format("%.4f %.4f %.4f", unpack(anchor.half or s.half)) end
	return table.concat({table.concat(values, " "), getID(s.start), getID(s.finish), Objects.packAnchor(s.start),
		Objects.packAnchor(s.finish), string.format("%.4f %.4f %.4f", unpack(s.half)), s.smooth and string.format("%.4f", s.scale or 1) or "",
		getHalf(s.start), getHalf(s.finish)}, "|")
end

-- Returns the state and whether an end shade was moved since then. members: the shades that are still in the map,
-- for curves that were saved without the places of the end shades (before version 1.2)
function Curve.unpack(text, members)
	local parts = {}
	for part in ((text or "") .. "|"):gmatch("([^|]*)|") do parts[#parts + 1] = part end
	local v = Objects.getNumbers(parts[1])
	local start, startMoved = Objects.unpackAnchor(parts[4], parts[2] or "")
	local finish, finishMoved = Objects.unpackAnchor(parts[5], parts[3] or "")
	local s = {start = start, finish = finish, multiplier = 1, swing = 0, bank = 0, left = v[17] or 0, right = v[18] or 0, soft = v[19] or 0, fixed = v[20] == 1, touched = true}
	if #v >= 16 then
		s.axis, s.multiplier, s.swing, s.bank = v[1], v[2], v[3], v[4]
		s.handles = {{v[5], v[6], v[7]}, {v[8], v[9], v[10]}}
		s.rotation, s.continuous = {v[11], v[12], v[13]}, {v[14], v[15], v[16]}
	end
	s.scale = tonumber(parts[7])
	s.smooth = s.scale ~= nil
	local half = Objects.getNumbers(parts[6])
	s.half = #half == 3 and half or members[1] and Objects.getHalfSize(members[1])
	-- The size of the end shades. Version 1.3 did not save it, but the smooth objects know where their curve begins and ends
	local bent = {}
	for part in tostring(members[1] and getElementData(members[1], "amtSmooth") or ""):gmatch("[^|]+") do bent[#bent + 1] = Objects.getNumbers(part) end
	for i, anchor in pairs({start, finish}) do
		local size, place = Objects.getNumbers(parts[7 + i]), bent[i * 2 + 2]
		if #size == 3 then
			anchor.half = size
		elseif place then
			local distance = M.len(M.sub(place, anchor.pos))
			anchor.half = {distance, distance, distance}
		end
	end
	if start and finish and s.handles then return s, startMoved or finishMoved end

	-- Something is missing: find the curve again from its shades
	local poses = {}
	for i, member in ipairs(members) do poses[i] = Objects.newAnchor(member) end
	local ends, settings = M.rebuild(poses, start, finish, s.handles and s, s.half or {1, 1, 1})
	if not ends then return end
	s.handles = {
		start and s.handles and s.handles[1] or M.toLocal(ends.start.m, ends.handleA),
		finish and s.handles and s.handles[2] or M.toLocal(ends.finish.m, ends.handleB),
	}
	s.start, s.finish = ends.start, ends.finish
	s.axis, s.multiplier, s.rotation, s.continuous = settings.axis, settings.multiplier, settings.rotation, settings.continuous
	return s
end

-- Take the settings back from a shade that was generated before. Returns true if that was possible
function Curve.load(element)
	local members, moved, data = group:find(element)
	if not members then return UI.error("That is not a shade between start and end of a generated curve.") end
	local loaded, endMoved = Curve.unpack(data, members)
	if not loaded then return UI.error("There are not enough shades left to find this curve again.") end
	begin(members)
	group.source = element
	-- Curves from older versions have no soft ends (before 1.5.1) and no fixed ends (before 1.5.2), they get them when they are changed
	local count = #Objects.getNumbers((data or ""):match("^[^|]*"))
	local old = loaded.smooth and count < 20
	if count < 20 then loaded.fixed = true end
	if count < 19 then loaded.soft = SOFT end
	if endMoved or old then group.loaded = nil end -- show the new version at once
	state = loaded
	guiCheckBoxSetSelected(Curve.smoothBox, state.smooth)
	guiCheckBoxSetSelected(Curve.fixedBox, state.fixed)
	if moved > 0 then UI.info(moved .. " shades of this curve were moved or copied by hand. They stay when you replace the curve.") end
	return true
end

---------------------------------------------------------------------------------------------------- Mouse

-- The 4 points of the curve as it is right now
local function getCurvePoints()
	local from, a = getHandle(1)
	local to, b = getHandle(2)
	return {from, M.add(from, a), M.add(to, b), to}
end

-- Bend the curve so that its place t is at pos. The nearer handle moves more
local function bend(t, pos)
	local a, b = 3 * (1 - t) ^ 2 * t, 3 * (1 - t) * t ^ 2
	local move = M.mul(M.sub(pos, M.point(getCurvePoints(), t)), 1 / (a * a + b * b))
	for index, weight in ipairs({a, b}) do
		local _, offset = getHandle(index)
		setHandle(index, M.add(offset, M.mul(move, weight)))
	end
end

-- Everything that can be pulled: the handles, the clicked place, and the ends if their shades are gone
local function getPoints()
	local points = {}
	for index, name in ipairs({"Start handle", "End handle"}) do
		local base, offset = getHandle(index)
		points[index] = {name = name, base = base, pos = M.add(base, offset), set = function(pos) setHandle(index, M.sub(pos, base)) end}
	end
	if grip then
		points[3] = {name = "Curve", pos = M.point(getCurvePoints(), grip), set = function(pos) bend(grip, pos) end}
	end
	for _, name in ipairs({"start", "finish"}) do
		local anchor = state[name]
		if Objects.isMissing(anchor) then
			points[#points + 1] = {name = name == "start" and "Start" or "End", pos = anchor.pos, set = function(pos) anchor.element, anchor.pos = nil, pos end}
		end
	end
	return points
end

-- The place of the curve under the mouse. Not close to the ends, a small pull would move the handles very far there
local function findGrip(x, y)
	local points = getCurvePoints()
	local best, distance = nil, Handles.GRAB
	local ax, ay = Handles.toScreen(M.point(points, 0.1))
	for t = 0.11, 0.901, 0.01 do
		local bx, by = Handles.toScreen(M.point(points, t))
		local d = Handles.getScreenDistance(x, y, ax, ay, bx, by)
		if d < distance then best, distance = t - 0.005, d end
		ax, ay = bx, by
	end
	return best and {kind = "grip", at = best}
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
	local size = Handles.getArmLength(rings.pos)
	local best, distance = nil, Handles.GRAB
	for axis = 1, 3 do
		local before = getRingPoint(rings.pos, rings.axes[axis], size, 0)
		for n = 1, RING_STEPS do
			local angle = n / RING_STEPS * 2 * math.pi
			local point = getRingPoint(rings.pos, rings.axes[axis], size, angle)
			local d = Handles.getDistance(x, y, before, point)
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
	local size = Handles.getArmLength(rings.pos)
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
	if UI.isOver(x, y) then return end
	if mode ~= "curve" then return findRing(x, y) end
	local found = Handles.find(getPoints(), x, y)
	if info and info.points and not (found and found.kind == "free") then
		local knob = M.point(info.points, 0.5)
		if Handles.getDistance(x, y, knob, knob) < Handles.GRAB + 3 then return {kind = "swing"} end
	end
	return found or findGrip(x, y)
end

local function startDrag(x, y, camera, ray)
	drag = hover
	if drag.kind == "ring" then return startRing(x, y, camera, ray) end
	if drag.kind == "swing" then
		drag.x, drag.swing = x, state.swing
	else
		if drag.kind == "grip" then
			grip = drag.at
			drag = {kind = "free", index = 3}
		end
		drag = Handles.grab(getPoints(), drag, camera, ray)
	end
end

local function updateDrag(x, y, camera, ray)
	if drag.kind == "ring" then return updateRing(x, y, camera, ray) end
	if drag.kind == "swing" then return setSwing(drag.swing + (x - drag.x) * 0.5) end
	Handles.pull(getPoints(), drag, camera, ray)
end

addEventHandler("onClientClick", root, function(button, press, x, y)
	if button ~= "left" or press ~= "down" or not UI.isOpen("Curve") or UI.isPicking() or not hover or drag then return end
	local _, _, camera, ray = Handles.getMouse()
	if ray then startDrag(x, y, camera, ray) end
end)

---------------------------------------------------------------------------------------------------- Drawing

local function drawRings()
	local rings = drag and drag.rings or getRings()
	if not rings then return end
	local current = drag or hover or {}
	local size = Handles.getArmLength(rings.pos)
	for axis = 1, 3 do
		local marked = current.axis == axis
		local color = COLORS[axis]
		local shown = marked and tocolor(255, 255, 0) or tocolor(color[1], color[2], color[3])
		local before = getRingPoint(rings.pos, rings.axes[axis], size, 0)
		for n = 1, RING_STEPS do
			local point = getRingPoint(rings.pos, rings.axes[axis], size, n / RING_STEPS * 2 * math.pi)
			Handles.drawLine(before, point, shown, marked and 1.2 or 0.7)
			before = point
		end
		if marked then
			local x, y = getScreenFromWorldPosition(unpack(rings.pos))
			if x then
				local text = AXIS_NAMES[axis] .. ": " .. state[mode][axis]
				dxDrawText(text, x + 1, y + 1, x + 1, y + 1, tocolor(0, 0, 0), 1.6, "default-bold", "center", "center")
				dxDrawText(text, x, y, x, y, tocolor(255, 255, 0), 1.6, "default-bold", "center", "center")
			end
		end
	end
end

function Curve.drawPath(info)
	local color, samples = tocolor(255, 200, 40, 220), info.samples
	local cx, cy, cz = getCameraMatrix()
	local a, covered
	for n = 1, #samples, 4 do
		local b = samples[n].pos
		local x, y = getScreenFromWorldPosition(b[1], b[2], b[3])
		local below = x and UI.isOver(x, y) -- see Handles.drawLine
		if a and not covered and not below then
			local width = math.max(1, getDistanceBetweenPoints3D(a[1], a[2], a[3], cx, cy, cz) * 0.12) * 0.8
			dxDrawLine3D(a[1], a[2], a[3], b[1], b[2], b[3], color, width, true)
		end
		a, covered = b, below
	end
end

local function drawTools()
	if info and info.samples then Curve.drawPath(info) end
	if mode ~= "curve" then return drawRings() end
	if info and info.points then
		local text = "Rotate curve"
		if drag and drag.kind == "swing" then text = string.format("Rotate curve: %.1f", state.swing) end
		Handles.drawKnob(M.point(info.points, 0.5), tocolor(255, 200, 40), (drag or hover or {}).kind == "swing", text)
	end
	local current = drag or hover or {}
	Handles.draw(getPoints(), current)
	if current.kind == "grip" then Handles.drawKnob(M.point(getCurvePoints(), current.at), tocolor(255, 255, 0), true, "Pull the curve") end
end

---------------------------------------------------------------------------------------------------- Window

local function setMode(new)
	mode, drag, hover = new, nil, nil
	for name, parts in pairs(modeParts) do
		for _, element in ipairs(parts) do guiSetVisible(element, name == new) end
		Theme.setActive(modeButtons[name], name == new)
	end
end

local function generate()
	update(true)
	if not shades then return UI.error(guiGetText(Curve.status)) end
	if group.key then return UI.error("This curve is already generated.") end
	if state.smooth and not smooth then buildSmooth(true) end
	if state.smooth and not smooth then return UI.error(guiGetText(Curve.status)) end
	if #shades == 0 and not smooth then return UI.error("Start and end already touch. Raise the multiplier for shades in between.") end
	local leave = info.samples[#info.samples].dir
	local member, text = group:getMembers()[1], Curve.pack(state)
	local before = member and getElementData(member, "amtCurveData")
	group:create(getSource(), smooth and smooth.poses or shades, lastKey, text, function(current)
		lastKey = nil -- hide the preview
		if before then Along.follow(before, text) end
		if current and guiCheckBoxGetSelected(Curve.continueBox) then continueCurve(leave) end
	end, smooth and smooth.data)
end

-- Three number fields for X, Y and Z
local function createRow(name, y, text, get, set)
	local parts = modeParts[name]
	parts[#parts + 1] = UI.label(15, y + 2, 85, text)
	for axis = 1, 3 do
		local x = 25 + axis * 75
		local label = UI.label(x, y + 2, 12, AXIS_NAMES[axis])
		guiLabelSetColor(label, unpack(COLORS[axis])) -- like the arrows and rings in the map
		parts[#parts + 1] = label
		parts[#parts + 1] = UI.field(x + 13, y, 55, function() return get(axis) end, function(value) set(axis, value) end)
	end
end

UI.addPage("Curve", function()
	UI.picker(15, 54, 230, 24, "Click on the start shade...", function() return "Start: " .. Objects.getAnchorName(state.start) end,
		function(element, place) setEnd("start", element, place) end)
	UI.picker(255, 54, 230, 24, "Click on the end shade...", function() return "End: " .. Objects.getAnchorName(state.finish) end,
		function(element, place) setEnd("finish", element, place) end)
	for i, data in ipairs(MODES) do
		local name = data[1]
		modeParts[name] = {}
		modeButtons[name] = UI.button(i * 160 - 145, 94, 150, 22, data[2], function() setMode(name) end)
	end

	table.insert(modeParts.curve, UI.label(15, 196, 70, "Soft ends"))
	table.insert(modeParts.curve, UI.field(113, 194, 55, function() return state.soft end, function(value)
		if value >= 0 and value <= 100 then state.soft = value end
	end))
	table.insert(modeParts.curve, UI.label(173, 196, 15, "%"))
	Curve.fixedBox = UI.box(195, 194, 140, "Fixed start and end", true)
	table.insert(modeParts.curve, Curve.fixedBox)

	for index, text in ipairs({"Start handle", "End handle"}) do
		createRow("curve", 104 + index * 30, text, function(axis)
			if not state.handles or not isReady() then return end
			local _, offset = getHandle(index)
			return offset[axis]
		end, function(axis, value)
			local _, offset = getHandle(index)
			offset[axis] = value
			setHandle(index, offset)
		end)
	end
	for name, text in pairs({rotation = "All shades alike. Pull the rings in the map.", continuous = "More and more up to the end. Pull the rings."}) do
		createRow(name, 134, "Degrees", function(axis) return state[name][axis] end, function(axis, value) state[name][axis] = value end)
		table.insert(modeParts[name], UI.label(15, 166, 310, text))
	end
	local axisButton = UI.button(340, 133, 145, 22, "", function()
		state.axis = state.axis % 3 + 1
		if not state.touched then reset(true) end
	end)
	table.insert(modeParts.rotation, axisButton)
	Curve.axisButton = axisButton
	for _, element in ipairs({
		UI.label(340, 136, 80, "Rotate curve"),
		UI.field(430, 134, 55, function() return state.swing end, setSwing),
		UI.label(340, 196, 80, "Banking"), -- how far the track leans into the bend
		UI.field(430, 194, 55, function() return state.bank end, function(value)
			if math.abs(value) <= 90 then state.bank = value end
		end),
	}) do table.insert(modeParts.curve, element) end
	UI.button(340, 163, 145, 22, "Reset", function()
		if mode == "curve" then reset() else state[mode] = {0, 0, 0} end
	end)

	UI.label(15, 226, 60, "Multiplier")
	UI.field(80, 224, 55, function() return state.multiplier end, function(value)
		if value > 0 then state.multiplier = value end
	end)
	Curve.status = UI.label(150, 226, 335, "")
	Curve.smoothBox = UI.box(15, 256, 135, "One smooth object", false)
	-- The same curve once more beside this one
	guiLabelSetColor(UI.label(166, 258, 65, "More rows"), 255, 200, 40)
	for i, side in ipairs({"left", "right"}) do
		local x = i * 128 + 110
		local function set(value)
			if value >= 0 and value <= MAX_ROWS then state[side] = math.floor(value) end
		end
		UI.label(x, 258, 30, side)
		UI.button(x + 32, 256, 22, 20, "-", function() set(state[side] - 1) end)
		UI.field(x + 56, 256, 28, function() return state[side] end, set)
		UI.button(x + 86, 256, 22, 20, "+", function() set(state[side] + 1) end)
	end
	Curve.continueBox = UI.box(15, 298, 105, "Continue", true)
	UI.picker(385, 296, 100, 25, "Click on it...", function() return "Edit curve" end, Curve.load)
	Curve.button = UI.mainButton("Generate!", generate)
	setMode(mode)
end, function()
	drag, hover, lastKey, smoothAt = nil, nil, nil, nil
	group:undim()
end)

-- The curve for the window "Along the curve": the current one, or the last one if it was just continued
-- A shade of the curve that is still in the map
function Curve.getShade() return getSource() end

function Curve.getState() return isReady() and state or previous and previous.state end

-- The result of M.solve for a state, a key that changes with it, and what was given to M.solve
local track = {}
function Curve.getTrack(s)
	if s == state and not s.handles then reset() end
	local job, key = getJob(s)
	if not job then return end
	if key ~= track.key then track = {key = key, info = select(3, M.solve(job))} end
	if track.info and track.info.track then return track.info, key, job end
end

-- For the recorder: a new shade where the track begins. forward: direction of the car
function Curve.setStart(element, forward)
	begin()
	local _, matrix = Objects.getPose(element)
	state.start, state.finish, state.leave = Objects.newAnchor(element), nil, M.toLocal(matrix, forward)
	reset()
end

---------------------------------------------------------------------------------------------------- Events

addEventHandler("onClientElementDestroyed", root, function()
	if group:isUndone(source) then
		lastKey = nil -- the preview comes back
	elseif previous and source == previous.last and not state.finish and state.start == previous.state.finish then
		-- Already continued: go back to the curve that was undone
		local before = previous
		begin()
		group.versions, state = before.versions, before.state
	end
end)

addEventHandler("onClientRender", root, function()
	if not UI.isOpen("Curve") then return end
	hover = nil
	state.smooth, state.fixed = guiCheckBoxGetSelected(Curve.smoothBox), guiCheckBoxGetSelected(Curve.fixedBox)
	local x, y, camera, ray = Handles.getMouse()
	local ready = isReady() and state.handles
	if not getKeyState("mouse1") or not ready then drag = nil end
	if x and ready and not UI.isPicking() then
		if drag then
			updateDrag(x, y, camera, ray)
		else
			-- Only look again if the mouse, the camera or the curve has moved
			local key = table.concat({x, y, camera[1], camera[2], camera[3], ray[1], ray[2], ray[3], tostring(lastKey), mode, tostring(grip),
				tostring(Objects.isMissing(state.start)), tostring(Objects.isMissing(state.finish))}, " ")
			if key ~= found.key then found = {key = key, hover = findHover(x, y)} end
			hover = found.hover
		end
	end
	UI.grabbed = (drag or hover and not getKeyState("mouse1")) and true or false
	UI.setText(Curve.axisButton, "Direction: " .. AXIS_NAMES[state.axis])
	update()
	if isReady() and state.handles then drawTools() end
end)
