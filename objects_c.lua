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

-- An anchor is a place in the map that belongs to an element: {element, pos, m}. It follows the element, and stays
-- where it is when the element is gone
function Objects.newAnchor(element)
	local pos, m = Objects.getPose(element)
	return {element = element, pos = pos, m = m}
end

function Objects.getAnchor(anchor)
	if Objects.isUsable(anchor.element) then anchor.pos, anchor.m = Objects.getPose(anchor.element) end
	return anchor.pos, anchor.m
end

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
		local anchor = Objects.newAnchor(element)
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
