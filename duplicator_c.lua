-- The window "Duplicator": repeats the step from one element to another
local M = CurveMath
local MAX_COPIES = 1000
local first, second
local values = {copies = 5}
local arcBox
local shownKey, doneKey, doneLast -- what the preview shows, and what was already duplicated

-- The short way from one angle to the other: 359 -> 1 is 2 degrees, not -358
local function getAngleDifference(from, to) return (to - from + 180) % 360 - 180 end

-- Where the copies stand, or nil and the reason why it is not possible
local function getCopies()
	if not isElement(first) or not isElement(second) then return nil, "You need to select two elements first." end
	if values.copies < 1 or values.copies > MAX_COPIES then return nil, "Copies has to be between 1 and " .. MAX_COPIES .. "." end
	local pos1, matrix1 = Objects.getPose(first)
	local pos, matrix = Objects.getPose(second)
	local difference = M.sub(pos, pos1)
	local rot1, rot2 = {getElementRotation(first)}, {getElementRotation(second)}
	-- Follow the arc: the step is repeated from the point of view of each copy
	local arc = guiCheckBoxGetSelected(arcBox)
	local step, turn = M.toLocal(matrix1, difference), M.combine(matrix, M.inverse(matrix1))
	local list = {}
	for i = 1, math.floor(values.copies) do
		if arc then
			pos, matrix = M.add(pos, M.toWorld(matrix, step)), M.combine(turn, matrix)
			list[i] = {pos[1], pos[2], pos[3], M.toRotation(matrix)}
		else
			pos = M.add(pos, difference)
			list[i] = {pos[1], pos[2], pos[3]}
			for n = 1, 3 do list[i][n + 3] = rot2[n] + getAngleDifference(rot1[n], rot2[n]) * i end
		end
		list[i][7] = Smooth.getBaseModel(i % 2 == 0 and second or first)
	end
	return list
end

local function getKey()
	return table.concat({Objects.getKey(first), Objects.getKey(second), values.copies, tostring(guiCheckBoxGetSelected(arcBox))}, " ")
end

UI.addPage("Duplicator", function()
	local function picker(y, name, get, pick)
		UI.picker(125, y, 250, 25, "Press on element to select...", function()
			return isElement(get()) and getElementID(get()) or "Select " .. name .. " element"
		end, pick, true)
	end
	picker(94, "1st", function() return first end, function(element) first = element end)
	picker(156, "2nd", function() return second end, function(element) second = element end)
	UI.label(165, 226, 45, "Copies:")
	UI.valueField(212, 226, 75, values, "copies")
	arcBox = UI.box(320, 226, 150, "Follow the arc", true)
	UI.mainButton("Duplicate", function()
		local list, reason = getCopies()
		if not list then return UI.error(reason) end
		local key = getKey()
		Objects.create(first, list, function(elements) doneKey, doneLast, shownKey = key, elements[#elements], nil end)
	end)
end, function() shownKey = nil end)

addEventHandler("onClientElementDestroyed", root, function()
	if source == doneLast then doneKey, doneLast, shownKey = nil, nil, nil end
end)

addEventHandler("onClientRender", root, function()
	if not UI.isOpen("Duplicator") or not isElement(first) or not isElement(second) then return end
	local key = getKey()
	if key == shownKey then return end
	shownKey = key
	local list = key ~= doneKey and getElementType(first) == "object" and getElementType(second) == "object" and getCopies()
	if list then Objects.showPreview(first, list) else Objects.clearPreview() end
end)
