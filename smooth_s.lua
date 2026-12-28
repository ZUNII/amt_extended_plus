-- Puts the script and models of the smooth curves into the map, otherwise they are only bent in the editor.
-- This happens after saving. /amtsmooth does it by hand: for the open map, or for the one with the given name
local FOLDER = "smooth/"
local SCRIPTS = {"curve_math.lua", "bend.lua", "smooth_c.lua"} -- in this order
local FILES = {"shade.txd", "3458.dff", "3458.col", "8558.dff", "8558.col", "8838.dff", "8838.col",
	"edge.txd", "edge3276.dff", "edge970.dff", "edge997.dff", "edge983.dff", "edge974.dff", "edge1238.dff", "edge3437.dff",
	"edge3498.dff", "edge3499.dff", "edge3440.dff"}

local function hasSmoothObjects()
	for _, object in ipairs(getElementsByType("object")) do
		if getElementData(object, "amtSmooth") then return true end
	end
	return false
end

local function readFile(path)
	local file = fileExists(path) and fileOpen(path, true)
	if not file then return end
	local content = fileRead(file, fileGetSize(file))
	fileClose(file)
	return content
end

-- Returns true if something was added or updated, false if the map has everything, nil and a reason if it is not possible
local function addToMap(name)
	local resource = name and getResourceFromName(name)
	if not resource then return nil, "Save the map first." end
	if resource == getThisResource() then return nil, name .. " is not a map." end
	if not hasObjectPermissionTo(getThisResource(), "general.ModifyOtherObjects", false) then
		return nil, "No permission for the map folder. Type once: aclrequest allow " .. getResourceName(getThisResource()) .. " all"
	end
	local meta = xmlLoadFile(":" .. name .. "/meta.xml")
	if not meta then return nil, "The meta.xml of " .. name .. " cannot be changed. Is the map a .zip file?" end
	local info = xmlFindChild(meta, "info", 0)
	if not info or xmlNodeGetAttribute(info, "type") ~= "map" then
		xmlUnloadFile(meta)
		return nil, name .. " is not a map."
	end
	local listed = {}
	for _, node in ipairs(xmlNodeGetChildren(meta)) do listed[xmlNodeGetAttribute(node, "src") or ""] = true end
	local added = false
	for _, list in ipairs({SCRIPTS, FILES}) do
		for _, file in ipairs(list) do
			local path = FOLDER .. file
			if not listed[path] or readFile(":" .. name .. "/" .. path) ~= readFile(path) then -- missing, or from an older version
				if not fileCopy(path, ":" .. name .. "/" .. path, true) then
					xmlUnloadFile(meta)
					return nil, "Cannot write into the folder of " .. name .. "."
				end
				added = true
			end
			if not listed[path] then
				local node = xmlCreateChild(meta, list == SCRIPTS and "script" or "file")
				xmlNodeSetAttribute(node, "src", path)
				if list == SCRIPTS then xmlNodeSetAttribute(node, "type", "client") end
			end
		end
	end
	if added then xmlSaveFile(meta) end
	xmlUnloadFile(meta)
	if added and hasObjectPermissionTo(getThisResource(), "function.refreshResources", false) then refreshResources(false, resource) end
	return added
end

local function report(player, name, manual)
	local added, reason = addToMap(name)
	if added == nil then
		outputChatBox("#FF2525[AMT Extended+]: #FFFFFFThe smooth curve is missing in the map: " .. reason, player, 255, 25, 25, true)
	elseif added or manual then
		outputChatBox("AMT Extended+: " .. name .. " has the script and models of the smooth curves.", player, 255, 255, 255)
	end
	return added ~= nil
end

addCommandHandler("amtsmooth", function(player, _, name)
	if getElementType(player) ~= "player" then player = root end
	if player ~= root and not hasObjectPermissionTo(player, "command.start", false) then
		return outputChatBox("AMT Extended+: only for admins.", player, 255, 255, 255)
	end
	report(player, name or exports.editor_main:getCurrentMapName() or nil, true)
end)

-- The editor saves in small steps and does not tell when it is ready, so look several times. A full save writes a
-- new meta.xml, but it leaves everything alone that was added after it
local function onSave()
	local player, failed = client, false
	if not player or not hasSmoothObjects() then return end
	for _, seconds in ipairs({3, 10, 30}) do
		setTimer(function()
			local name = exports.editor_main:getCurrentMapName()
			if name and name ~= "editor_dump" and isElement(player) and not failed then failed = not report(player, name) end
		end, seconds * 1000, 1)
	end
end

local function attach()
	for _, event in ipairs({"saveResource", "quickSaveResource"}) do
		removeEventHandler(event, root, onSave)
		addEventHandler(event, root, onSave)
	end
end

addEventHandler("onResourceStart", root, function(resource)
	local editor = getResourceFromName("editor_main")
	if resource == editor or resource == getThisResource() and editor and getResourceState(editor) == "running" then attach() end
end)
