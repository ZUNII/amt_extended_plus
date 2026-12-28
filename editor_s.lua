-- Creating and removing elements so that the editor saves them and Ctrl+Z works
local MAX_OBJECTS = 1000
local unsaved = {} -- [player] = objects of the generator that are not saved yet
local batches = {} -- {kind = "create"/"delete", first, last, count}: one step for Ctrl+Z

local function setBatch(kind, elements)
	if #elements > 0 then
		batches[#batches + 1] = {kind = kind, first = elements[1], last = elements[#elements], count = #elements}
	end
end

-- Clone an object of the map, with an ID that is not used yet
local lastNumber = {}
local MARKS = {"amtCurve", "amtAlong"} -- see Group
local reserved = {} -- IDs that saved curves refer to. Their shades can be gone, but another object must not take the ID

local function updateReserved()
	reserved = {}
	for _, element in ipairs(getElementsByType("object")) do
		for _, mark in ipairs(MARKS) do
			for id in tostring(getElementData(element, mark .. "Data") or ""):gmatch("[^|]+") do reserved[id] = true end
		end
	end
end

local function cloneForMap(element, model)
	local clone = exports.edf:edfCloneElement(element)
	if not clone then return false end
	if model and getElementModel(clone) ~= model then
		setElementModel(clone, model)
		setElementData(clone, "model", model) -- this is what the editor saves, not the real model
	end
	model = getElementModel(clone) or getElementType(clone)
	local number, id = lastNumber[model] or 0
	repeat
		number = number + 1
		id = "AMT " .. model .. " (" .. number .. ")"
	until not getElementByID(id) and not reserved[id]
	lastNumber[model] = number
	-- A copy of a shade does not belong to the curve of that shade
	for _, mark in ipairs(MARKS) do
		removeElementData(clone, mark)
		removeElementData(clone, mark .. "Data")
	end
	removeElementData(clone, "amtSmooth")
	exports.edf:edfSetElementProperty(clone, "id", id)
	setElementID(clone, id)
	return clone
end

-- Tell the editor about new elements. It remembers every element as a step of its own, see below
local function registerCreated(elements)
	for _, element in ipairs(elements) do triggerEvent("onElementCreate_undoredo", element) end
	setBatch("create", elements)
end

-- Delete like the editor does it: the elements are only hidden and can be brought back with Ctrl+Z
local function deleteFromMap(elements)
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

-- Remember which objects belong together and how they were made, so they can be changed later. It is saved in the
-- map file, with every object because any of them can be deleted. The position shows whether an object is still where
-- it was generated (not moved, not a copy)
local groupNumber = 0

local function markGroup(created, list, mark, data)
	groupNumber = groupNumber + 1
	local id = getRealTime().timestamp .. "-" .. groupNumber
	for i, element in ipairs(created) do
		setElementData(element, mark, string.format("%s;%.3f;%.3f;%.3f", id, list[i][1], list[i][2], list[i][3]))
		setElementData(element, mark .. "Data", data)
	end
end

-- Copies of source. list: {x, y, z, rx, ry, rz, model}. options: see Objects.create
addEvent("onAMTCreate", true)
addEventHandler("onAMTCreate", root, function(source, list, options)
	if not client then return end
	local created = {}
	local valid = isElement(source) and type(list) == "table" and #list <= MAX_OBJECTS and type(options) == "table"
	for _, pose in ipairs(valid and list or {}) do
		for i = 1, 6 do valid = valid and isNumber(pose[i]) end
	end
	updateReserved()
	for _, pose in ipairs(valid and list or {}) do
		local clone = cloneForMap(source, pose[7])
		if not clone then break end
		exports.edf:edfSetElementPosition(clone, pose[1], pose[2], pose[3])
		exports.edf:edfSetElementRotation(clone, pose[4], pose[5], pose[6])
		created[#created + 1] = clone
		if pose.plain then -- another object than source, it does not get the size of source
			setObjectScale(clone, 1)
			exports.edf:edfSetElementProperty(clone, "scale", 1)
		end
		local smooth = type(options.smooth) == "table" and options.smooth[#created]
		if type(smooth) == "string" and #smooth < 3000 then
			setObjectScale(clone, 1) -- the scale is part of the bent model
			exports.edf:edfSetElementProperty(clone, "scale", 1)
			setElementData(clone, "amtSmooth", smooth)
		end
	end
	if #created > 0 then
		if (options.mark == MARKS[1] or options.mark == MARKS[2]) and type(options.data) == "string" and #options.data < 2000 then
			markGroup(created, list, options.mark, options.data)
		end
		local before = #batches
		deleteFromMap(type(options.replaced) == "table" and options.replaced or {})
		registerCreated(created)
		-- Deleting and creating together are one step for Ctrl+Z
		local old, new = batches[before + 1], batches[before + 2]
		if new then old.count, new.count = old.count + new.count, old.count + new.count end
		if options.unsaved then unsaved[client] = created end
	end
	triggerClientEvent(client, "onAMTCreated", client, created)
end)

-- Take over the position and rotation of elements that were only moved for the player
addEvent("onAMTSave", true)
addEventHandler("onAMTSave", root, function(elements, poses)
	if not client then return end
	for i, pose in ipairs(poses) do
		if isElement(elements[i]) then
			exports.edf:edfSetElementPosition(elements[i], pose[1], pose[2], pose[3])
			exports.edf:edfSetElementRotation(elements[i], pose[4], pose[5], pose[6])
		end
	end
	unsaved[client] = nil
end)

-- /des
addEvent("onAMTDestroy", true)
addEventHandler("onAMTDestroy", root, function(elements)
	if not client then return end
	unsaved[client] = nil
	deleteFromMap(elements)
end)

addEventHandler("onPlayerQuit", root, function() unsaved[source] = nil end)

-- Not saved: do not leave the objects in the map
addEventHandler("onResourceStop", resourceRoot, function()
	for _, elements in pairs(unsaved) do deleteFromMap(elements) end
end)
