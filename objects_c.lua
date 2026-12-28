-- Objects of the map: reading them, showing a preview, letting the server create new ones
Objects = {}
local M = CurveMath
local preview = {}
local looks = {}   -- [number in preview] = what was set for it besides model and place
local history = {} -- lists of created elements for /des
local waiting      -- {since, done}: the server is creating something

addEvent("onClientElementDestroyed", true) -- from the editor, also when something is undone

-- In the test mode or after deleting, objects are in another dimension
function Objects.isUsable(element)
	return isElement(element) and getElementDimension(element) == getElementDimension(localPlayer)
end

function Objects.getName(element) return isElement(element) and getElementID(element) or "select" end

-- nil while the model is loading
function Objects.getHalfSize(element)
	if Smooth.isSmooth(element) then return Smooth.getHalf(element) end
	local x1, y1, z1, x2, y2, z2 = getElementBoundingBox(element)
	if not x1 then return end
	local sx, sy, sz = getObjectScale(element)
	sx = sx or 1
	return {(x2 - x1) / 2 * sx, (y2 - y1) / 2 * (sy or sx), (z2 - z1) / 2 * (sz or sx)}
end

-- Position and matrix
function Objects.getPose(element)
	return {getElementPosition(element)}, M.toMatrix(getElementRotation(element))
end

-- A text that changes when the element is moved, turned or gets another model
function Objects.getKey(element)
	local x, y, z = getElementPosition(element)
	return table.concat({getElementModel(element), getElementDimension(element), x, y, z, getElementRotation(element)}, " ")
end

-- The two ends of the smooth curve to which this object belongs: {[1] = start, [2] = end}. An end is the place of a straight
-- shade that would be the last one of the curve: {pos, m, out = direction out of the curve, place = where the curve ends,
-- rows}. The position of the object itself says nothing, it is only somewhere in the middle. nil for all other objects
local smoothEnds, smoothEndCount = {}, 0
local function getSmoothEnds(element)
	local data = tostring(getElementData(element, "amtSmooth") or "")
	if smoothEnds[data] then return smoothEnds[data] end
	local index, text = data:match("^(%d+)|(.+)$")
	local shape = text and Smooth.getShape(text)
	if not shape or shape.color then return end -- color: an object on the edge of the track
	local info, ends = shape.info, {origin = Bend.getPiece(shape, tonumber(index)), info = shape.info}
	for i, at in ipairs({0, info.length}) do
		local place, m = info.track(at)
		local out = M.mul(m[info.axis], i == 1 and -info.sign or info.sign)
		m = M.combine(M.toMatrix(unpack(info.rotation)), m)
		ends[i] = {pos = M.sub(place, M.mul(out, info.half[info.axis])), place = place, m = m, out = out, side = info.side, rows = info.rows}
	end
	if smoothEndCount > 50 then smoothEnds, smoothEndCount = {}, 0 end
	smoothEnds[data], smoothEndCount = ends, smoothEndCount + 1
	return ends
end

-- An anchor is a place in the map that belongs to an element: {element, pos, m}. It follows the element, and stays
-- where it is when the element is gone. For a smooth curve it is one of its ends: number = 1 or 2, out and rows as above
function Objects.newAnchor(element, near)
	local anchor = {element = element}
	local ends = getSmoothEnds(element)
	if ends then
		-- near: the place that was clicked. The object can be moved or turned by hand
		local position, matrix = Objects.getPose(element)
		local own = M.add(M.toLocal(matrix, M.sub(near or position, position)), ends.origin)
		anchor.number = M.len(M.sub(own, ends[1].place)) < M.len(M.sub(own, ends[2].place)) and 1 or 2
		anchor.rows = ends[anchor.number].rows
	end
	Objects.getAnchor(anchor)
	return anchor
end

-- The whole track of a smooth curve as it stands in the map, like the result of M.solve. For objects that were copied or
-- moved by hand, or have lost the settings of their curve
function Objects.getSmoothTrack(element)
	local ends = getSmoothEnds(element)
	if not ends then return end
	local pos, m = Objects.getPose(element)
	local function toMap(place) return M.add(pos, M.toWorld(m, M.sub(place, ends.origin))) end
	local info = {}
	for name, value in pairs(ends.info) do info[name] = value end
	info.rest, info.samples = 0, {}
	for i, sample in ipairs(ends.info.samples) do info.samples[i] = {pos = toMap(sample.pos)} end
	function info.track(at)
		local place, own = ends.info.track(at)
		return toMap(place), M.combine(own, m)
	end
	return info
end

function Objects.getAnchor(anchor)
	if Objects.isUsable(anchor.element) then
		local pos, m = Objects.getPose(anchor.element)
		local ends = anchor.number and getSmoothEnds(anchor.element)
		if ends then
			local last = ends[anchor.number]
			anchor.pos = M.add(pos, M.toWorld(m, M.sub(last.pos, ends.origin)))
			anchor.m, anchor.out = M.combine(last.m, m), M.toWorld(m, last.out)
			anchor.across = anchor.m[last.side]
		else
			anchor.pos, anchor.m = pos, m
		end
	end
	return anchor.pos, anchor.m
end

-- false for the bent objects on the edge of a track, a curve cannot begin there
function Objects.isTrack(element) return not Smooth.isSmooth(element) or getSmoothEnds(element) ~= nil end

function Objects.isMissing(anchor) return anchor ~= nil and not Objects.isUsable(anchor.element) end

function Objects.getAnchorName(anchor)
	return Objects.isMissing(anchor) and "gone, click for a new one" or Objects.getName(anchor and anchor.element)
end

-- "x y z rx ry rz" and back
function Objects.packAnchor(anchor)
	local pos, m = Objects.getAnchor(anchor)
	return string.format("%.4f %.4f %.4f %.4f %.4f %.4f", pos[1], pos[2], pos[3], M.toRotation(m))
end

-- moved: the element is not where it was when the text was made
function Objects.unpackAnchor(text, id)
	local v = Objects.getNumbers(text)
	local element = id ~= "" and getElementByID(id) or nil -- without an ID it would find any element that has none
	if element and getElementType(element) ~= "object" then element = nil end
	if element and (Objects.isUsable(element) or #v ~= 6) then
		local anchor = Objects.newAnchor(element, #v == 6 and {v[1], v[2], v[3]} or nil)
		return anchor, #v == 6 and Objects.packAnchor(anchor) ~= text
	end
	if #v == 6 then return {pos = {v[1], v[2], v[3]}, m = M.toMatrix(v[4], v[5], v[6])} end
end

function Objects.getNumbers(text)
	local list = {}
	for value in (text or ""):gmatch("%S+") do list[#list + 1] = tonumber(value) end
	return list
end

---------------------------------------------------------------------------------------------------- Preview

function Objects.clearPreview(from)
	for i = #preview, from or 1, -1 do
		if isElement(preview[i]) then destroyElement(preview[i]) end
		preview[i], looks[i] = nil, nil
	end
end

function Objects.getPreviewCount() return #preview end

-- list: {x, y, z, rx, ry, rz, model}, without a model it is the one of source. smooth, plain = without the scale of source
-- The objects are used again, creating them in every frame while dragging would be slow
function Objects.showPreview(source, list)
	local model, scale, double = Smooth.getBaseModel(source), getObjectScale(source), isElementDoubleSided(source)
	local dimension, interior = getElementDimension(localPlayer), getElementInterior(source)
	local look = table.concat({scale, tostring(double), dimension, interior}, " ")
	Objects.clearPreview(#list + 1)
	for i, pose in ipairs(list) do
		local wanted, object = pose[7] or model, preview[i]
		if not isElement(object) then
			object = createObject(wanted, pose[1], pose[2], pose[3], pose[4], pose[5], pose[6])
			if not object then return end
			preview[i], looks[i] = object, nil
			setElementCollisionsEnabled(object, false) -- so that clicks go through to the real objects
			setElementAlpha(object, 150)
		else
			if getElementModel(object) ~= wanted then setElementModel(object, wanted) end
			setElementPosition(object, pose[1], pose[2], pose[3])
			setElementRotation(object, pose[4], pose[5], pose[6])
		end
		local wantedLook = (pose.smooth or pose.plain) and "plain " .. look or look
		if looks[i] ~= wantedLook then
			looks[i] = wantedLook
			setObjectScale(object, (pose.smooth or pose.plain) and 1 or scale)
			setElementDoubleSided(object, double)
			setElementDimension(object, dimension)
			setElementInterior(object, interior)
		end
	end
end

---------------------------------------------------------------------------------------------------- Moving with the editor

-- The key V of the editor switches "Local Move Space" on, then the keys move an object along its own axes and not in the
-- direction of the camera. Our objects begin with the normal way, V still works while one of them is held
addEvent("onClientElementSelect")
addEventHandler("onClientElementSelect", root, function()
	local own = tostring(getElementID(source)):find("^AMT ") or getElementData(source, "amtCurve") or getElementData(source, "amtAlong")
	if own and exports.move_keyboard:isLocalMoveSpace() then exports.move_keyboard:toggleLocalMoveSpace() end
end)

---------------------------------------------------------------------------------------------------- Create

-- Copies of source for the map, list as above. done(elements) is called when they exist.
-- options (all optional): unsaved = remove them if the tool is stopped before they are saved,
-- mark, data = see Group, replaced = list of elements that are deleted in the same step,
-- smooth = data of each object for smooth_c.lua
function Objects.create(source, list, done, options)
	if waiting and getTickCount() - waiting.since < 10000 then return end
	waiting = {since = getTickCount(), done = done}
	triggerServerEvent("onAMTCreate", localPlayer, source, list, options or {})
end

addEvent("onAMTCreated", true)
addEventHandler("onAMTCreated", root, function(elements)
	local done = waiting and waiting.done
	waiting = nil
	if #elements == 0 then return UI.error("The server has created nothing.") end
	history[#history + 1] = elements
	UI.info(#elements .. " objects generated. Ctrl+Z or /des to undo.")
	if done then done(elements) end
end)

addCommandHandler("des", function()
	if #history == 0 then return UI.error("Nothing to undo.") end
	triggerServerEvent("onAMTDestroy", localPlayer, table.remove(history))
end)
