-- list: from getDuplicates. The player sends it, because only he knows where an element is that he is moving right now
addEvent("onClientRequestDuplicate", true)
addEventHandler("onClientRequestDuplicate", getRootElement(),
function(element1, element2, list)
	if not client or not isElement(element1) or not isElement(element2) or type(list) ~= "table" or #list > MAX_OBJECTS then return end
	local model1 = getElementModel(element1)
	local model2 = getElementModel(element2)
	local elementList = {}
	for i, pose in ipairs(list) do
		-- Alternate: 1st, 2nd, 1st, 2nd...
		local newElement = cloneForMap(element1, i%2 == 0 and model2 or model1)
		if not newElement then break end
		exports.edf:edfSetElementPosition(newElement, pose[1], pose[2], pose[3])
		exports.edf:edfSetElementRotation(newElement, pose[4], pose[5], pose[6])
		elementList[#elementList+1] = newElement
	end
	registerCreated(elementList)
	triggerClientEvent(client, "sendBackDuplicatedElements", client, elementList)
end)
