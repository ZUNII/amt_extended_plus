-- The window "Along the curve": repeats an object that stands beside the start shade up to the end shade,
-- for walls, lamps, arrows or more rows of shades
Along = {}
local M = CurveMath
local object, distance = nil, 0
local list, lastKey, generatedKey, generatedLast

local function isUsable(element)
	return isElement(element) and getElementDimension(element) == getElementDimension(localPlayer)
end

local function getName(element) return isElement(element) and getElementID(element) or "select" end

function Along.create(window)
	Along.objectButton = guiCreateButton(15, 50, 230, 24, "", false, window)
	Along.curveButton = guiCreateButton(255, 50, 230, 24, "", false, window)
	addEventHandler("onClientGUIClick", Along.objectButton, Curve.getPick("object"), false)
	addEventHandler("onClientGUIClick", Along.curveButton, Curve.getPick("curve"), false)
	Curve.setPicker("object", function(element) object = element end)

	Curve.createLabel(15, 90, 60, "Distance", window)
	Curve.createField(80, 88, window, function() return distance end, function(value)
		if value == 0 or value >= 0.1 then distance = value end
	end)
	Curve.createLabel(150, 90, 330, "meters. 0 = close together, without gaps", window)
	Along.bothBox = guiCreateCheckBox(15, 118, 120, 20, "Both sides", false, false, window)
	Along.turnBox = guiCreateCheckBox(150, 118, 330, 20, "Turn the other side around, so both face the track", true, false, window)
	Curve.createLabel(15, 148, 470, "Put the object next to the start shade, the way you want to have it.", window)
	Curve.createLabel(15, 165, 470, "It is repeated in the same place beside the track up to the end shade.", window)
	Along.status = Curve.createLabel(15, 197, 470, "", window)
	Along.button = guiCreateButton(125, 236, 250, 25, "Generate!", false, window)
	Theme.setPrimary(Along.button)
	addEventHandler("onClientGUIClick", Along.button, function()
		Along.update()
		if not list or #list == 0 then
			return outputChatBox("#FF2525[AMT Extended+]: #FFFFFF" .. guiGetText(Along.status), 255, 25, 25, true)
		elseif lastKey == generatedKey then
			return outputChatBox("#FF2525[AMT Extended+]: #FFFFFFThese objects are already generated.", 255, 25, 25, true)
		end
		Curve.send(object, list, "along", lastKey)
	end, false)

	table.insert(Curve.onNames, function(picking)
		Theme.setActive(Along.objectButton, picking == "object")
		Theme.setActive(Along.curveButton, picking == "curve")
		guiSetText(Along.objectButton, picking == "object" and "Click on the object..." or "Object: " .. getName(object))
		if picking == "curve" then guiSetText(Along.curveButton, "Click on a shade of the curve...") end
	end)
end

Curve.onCreated.along = function(elements, key)
	generatedKey, generatedLast, lastKey = key, elements[#elements], nil
end

addEvent("onClientElementDestroyed", true)
addEventHandler("onClientElementDestroyed", root, function()
	if source == generatedLast then generatedKey, generatedLast, lastKey = nil, nil, nil end
end)

local function fail(text)
	list, lastKey = nil, nil
	Curve.clearPreview()
	guiSetText(Along.status, text)
end

function Along.update()
	local info, key, start, finish = Curve.getTrack()
	if not info then return fail("Make a curve in the window before, or select a generated one.") end
	if not isUsable(object) then return fail("Select an object.") end
	if object == start or object == finish then return fail("Take an object beside the track, not the start or end shade.") end
	local half = Curve.getHalfSize(object)
	if not half then return end -- the model is still loading
	local both, turn = guiCheckBoxGetSelected(Along.bothBox), guiCheckBoxGetSelected(Along.turnBox)
	local x, y, z = getElementPosition(object)
	key = table.concat({key, getElementModel(object), distance, tostring(both), tostring(turn), half[1], half[2], half[3], x, y, z, getElementRotation(object)}, " ")
	if key == lastKey then return end
	local position, matrix = Curve.getPose(object)
	local reason
	list, reason = M.along(info, {pos = position, m = matrix, half = half, distance = distance, both = both, turn = turn})
	if not list then return fail(reason) end
	lastKey = key
	Curve.showPreview(object, key ~= generatedKey and list or {})
	guiSetText(Along.status, "Objects: " .. #list)
end

addEventHandler("onClientRender", root, function()
	if not isAMTWindowOpen(4) then return end
	local info, _, start = Curve.getTrack()
	if not Curve.isPicking("curve") then
		guiSetText(Along.curveButton, info and "Curve from " .. getName(start) or "Curve: select")
	end
	Along.update()
	if info then Curve.drawPath(info) end
end)

function Along.hide() list, lastKey = nil, nil end
