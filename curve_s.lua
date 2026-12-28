-- Creating and removing elements so that the editor saves them and Ctrl+Z works
local MAX_OBJECTS = 1000
local batches = {} -- {kind = "create"/"delete", first, last, count}: one step for Ctrl+Z

local function setBatch(kind, elements)
	if #elements > 0 then
		batches[#batches + 1] = {kind = kind, first = elements[1], last = elements[#elements], count = #elements}
	end
end

-- Clone an object of the map, with an ID that is not used yet
local lastNumber = {}
function cloneForMap(element, model)
	local clone = exports.edf:edfCloneElement(element)
	if not clone then return false end
	if model and getElementModel(clone) ~= model then setElementModel(clone, model) end
	model = getElementModel(clone) or getElementType(clone)
	local number, id = lastNumber[model] or 0
	repeat
		number = number + 1
		id = "AMT " .. model .. " (" .. number .. ")"
	until not getElementByID(id)
	lastNumber[model] = number
	-- A copy of a shade does not belong to the curve of that shade
	removeElementData(clone, "amtCurve")
	removeElementData(clone, "amtCurveData")
	exports.edf:edfSetElementProperty(clone, "id", id)
	setElementID(clone, id)
	return clone
end

-- Tell the editor about new elements. It remembers every element as a step of its own, see below
function registerCreated(elements)
	for _, element in ipairs(elements) do triggerEvent("onElementCreate_undoredo", element) end
	setBatch("create", elements)
end

-- Delete like the editor does it: the elements are only hidden and can be brought back with Ctrl+Z
function deleteFromMap(elements)
	local working = exports.editor_main:getWorkingDimension()
	local deleted = {}
	for _, element in ipairs(elements) do
		if isElement(element) and getElementDimension(element) == working then
			triggerEvent("onElementDestroy", element)
			triggerClientEvent(root, "onClientElementDestroyed", element)
			triggerEvent("onElementDestroy_undoredo", element)
			deleted[#deleted + 1] = element
		end
	end
	setBatch("delete", deleted)
end

-- Ctrl+Z / Ctrl+Y: when the editor has undone the last element of a batch (or redone the first one),
-- do the same with the rest of it. The first handler runs before the editor's own one, the second one after it
local mode, hit

local function watch(kind)
	return function()
		if not mode or hit then return end
		-- Undoing "create" destroys, undoing "delete" creates. Redo is the other way round
		local wanted = (kind == "destroyed") == (mode == "undo") and "create" or "delete"
		for _, batch in ipairs(batches) do
			if batch.kind == wanted and source == (mode == "undo" and batch.last or batch.first) then
				hit = batch
				return
			end
		end
	end
end
local handlers = {
	{"onElementDestroy", watch("destroyed")},
	{"onElementCreate", watch("created")},
}
for event, name in pairs({doUndo = "undo", doRedo = "redo"}) do
	handlers[#handlers + 1] = {event, function() mode, hit = name, nil end, "high+10"}
	handlers[#handlers + 1] = {event, function()
		local batch = hit
		mode, hit = nil, nil
		if not batch then return end
		for _ = 2, batch.count do exports.editor_main[name](exports.editor_main) end
	end, "low-10"}
end

-- The events belong to the editor, so they only exist while it is running
local function attach()
	for _, handler in ipairs(handlers) do
		removeEventHandler(handler[1], root, handler[2])
		addEventHandler(handler[1], root, handler[2], true, handler[3] or "normal")
	end
end

addEventHandler("onResourceStart", root, function(resource)
	local editor = getResourceFromName("editor_main")
	if resource == editor or (resource == getThisResource() and editor and getResourceState(editor) == "running") then
		batches = {}
		attach()
	end
end)

local function isNumber(value) return type(value) == "number" and value == value and math.abs(value) < 100000 end

-- Remember which shades belong together and how the curve was made, so it can be changed later. It is saved in the
-- map file. The position shows whether a shade is still where the curve has put it (not moved, not a copy)
local curveNumber = 0

local function markCurve(created, shades, data)
	curveNumber = curveNumber + 1
	local id = getRealTime().timestamp .. "-" .. curveNumber
	for i, element in ipairs(created) do
		setElementData(element, "amtCurve", string.format("%s;%.3f;%.3f;%.3f", id, shades[i][1], shades[i][2], shades[i][3]))
	end
	setElementData(created[1], "amtCurveData", data)
	setElementData(created[#created], "amtCurveData", data)
end

-- purpose: goes back to the client. data: how the curve was made. replaced: shades of the old version of this curve
addEvent("onRequestCurve", true)
addEventHandler("onRequestCurve", root, function(element, shades, purpose, data, replaced)
	if not client then return end
	local created = {}
	if isElement(element) and getElementType(element) == "object" and type(shades) == "table" and #shades <= MAX_OBJECTS then
		for _, shade in ipairs(shades) do
			for i = 1, 6 do
				if not isNumber(shade[i]) then return triggerClientEvent(client, "onCurveGenerated", client, {}, purpose) end
			end
		end
		for _, shade in ipairs(shades) do
			local clone = cloneForMap(element)
			if not clone then break end
			exports.edf:edfSetElementPosition(clone, shade[1], shade[2], shade[3])
			exports.edf:edfSetElementRotation(clone, shade[4], shade[5], shade[6])
			created[#created + 1] = clone
		end
		if #created > 0 and type(data) == "string" and #data < 1000 then markCurve(created, shades, data) end
		if #created > 0 and type(replaced) == "table" and #replaced > 0 then
			local before = #batches
			deleteFromMap(replaced)
			registerCreated(created)
			-- Both together are one step for Ctrl+Z
			local old, new = batches[before + 1], batches[before + 2]
			if new then
				local count = old.count + new.count
				old.count, new.count = count, count
			end
		else
			registerCreated(created)
		end
	end
	if #created > 0 then triggerClientEvent(client, "sendBackDuplicatedElements", client, created) end
	triggerClientEvent(client, "onCurveGenerated", client, created, purpose)
end)
