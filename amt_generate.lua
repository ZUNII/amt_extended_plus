-- Generated, but not saved yet, for each player
local pending = {}

addEvent("onRequestGenerate", true)
addEventHandler("onRequestGenerate", getRootElement(),
function(element, rotX, rotY, rotZ, loops, radius, objects, offset, center, dir, tilt)
	if not client or not isElement(element) or not (objects >= 1) or not (loops > 0) or not (objects*loops <= MAX_OBJECTS) then
		if client then triggerClientEvent(client, "sendBackRequestedElements", client, {}) end
		return
	end
	local elements, created = {}, {}
	local tiltX, tiltY, tiltZ = addRotation(rotX, rotY, rotZ, tilt[1], tilt[2], tilt[3])
	for i = 1, getLoopCount(objects, loops) do
		local newElement = cloneForMap(element)
		if not newElement then break end
		local nx, ny, nz, rx, ry, rz = getLoopOffset(i, objects, radius, offset, center, dir)
		local nrx, nry, nrz = getLoopRotation(rotX, rotY, rotZ, rx, ry, rz, tilt)
		created[i] = newElement
		elements[i] = {
			source = element, element = newElement,
			posX = nx, posY = ny, posZ = nz,
			rotX = nrx, rotY = nry, rotZ = nrz,
			sourceX = tiltX, sourceY = tiltY, sourceZ = tiltZ, -- the positions are relative to this
			baseX = rotX, baseY = rotY, baseZ = rotZ,
		}
	end
	registerCreated(created)
	pending[client] = created
	outputDebugString("AMT: objects generated: "..#elements)
	-- Send back the generated elements to the creator client.
	triggerClientEvent(client, "sendBackRequestedElements", client, elements)
end)

-- Take over position and rotation so it is synced with the editor. list: {element, x, y, z, rx, ry, rz}
addEvent("onRequestUpdateElements", true)
addEventHandler("onRequestUpdateElements", getRootElement(),
function(list, saved)
	for i = 1, #list do
		local data = list[i]
		if isElement(data[1]) then
			exports.edf:edfSetElementPosition(data[1], data[2], data[3], data[4])
			exports.edf:edfSetElementRotation(data[1], data[5], data[6], data[7])
		end
	end
	if saved and client then pending[client] = nil end
end)

-- /des
addEvent("requestDestroyElements", true)
addEventHandler("requestDestroyElements", getRootElement(),
function(elements)
	if client then pending[client] = nil end
	deleteFromMap(elements)
end)

addEventHandler("onPlayerQuit", getRootElement(), function() pending[source] = nil end)

-- Not saved: do not leave the objects in the map
addEventHandler("onResourceStop", getResourceRootElement(getThisResource()),
function()
	for _, elements in pairs(pending) do deleteFromMap(elements) end
end)
