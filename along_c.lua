-- The window "Along the curve": repeats an object that stands beside the start shade up to the end shade,
-- for walls, lamps, arrows or more rows of shades
Along = {}
local M = CurveMath
local distance = 0       -- 0 = close together
local object             -- anchor of the object (see Objects.newAnchor), it stays when the object is deleted
local fixed              -- see M.along: the distances and count that stay the same when the group is moved
local track              -- the curve of a group that was loaded from the map. nil = the one of the window "Curve"
local chain              -- single objects instead of a curve (see chain_c.lua), like loops and wallrides
local ignored            -- the curve of the window "Curve" is not used after "Reset": its end
local finish             -- end of the curve for which the group was made
local group = Group.new("amtAlong")
local curves = Group.new("amtCurve") -- only to find the objects of a curve
local list, used         -- the current result of M.along
local copied             -- the object that is copied
local smooth, buildAt    -- see Edge.getSmooth, and when it is made
local building           -- the work of Edge.getSmooth, see Smooth.begin
local built              -- {key, move}: the settings of smooth without its place, and its place (see Edge.getMove)
local center             -- the middle of the track
local solvedAt = 0       -- when M.along was used last
local lastInput, lastKey -- the settings and the result that the preview shows
local drag, hover
local chosen = false     -- the group was clicked, so the keys move it (see Handles.getKeyMove)

local function getMade()
	local made = Curve.getState()
	return made and made.finish ~= ignored and made or nil
end

local function getSource() return group:getSource(object and object.element) end

local function fail(text)
	list, used, lastInput, smooth, buildAt, building = nil, nil, nil, nil, nil, nil
	group:undim()
	Objects.clearPreview()
	UI.setText(Along.status, text)
	UI.setText(Along.button, "Generate!")
end

local function getKey(model, list)
	local key = {model}
	for i, pose in ipairs(list) do key[i + 1] = string.format("%.2f %.2f %.2f %.1f %.1f %.1f", unpack(pose, 1, 6)) end
	return table.concat(key, " ")
end

local function show(text)
	group:show(copied, list, lastKey)
	UI.setText(Along.status, text)
	UI.setText(Along.button, #group:getMembers() > 0 and "Replace the group" or "Generate!")
end

-- The objects of edge_c.lua. now: do not wait
local function updateEdge(info, curveKey, job, curve, now)
	local turn = guiCheckBoxGetSelected(Along.turnBox)
	local move = Edge.getMove()
	local key = table.concat({curveKey, Edge.pack(true), tostring(turn), tostring(copied), getObjectScale(copied),
		tostring(Objects.isMissing(curve.start)), tostring(Objects.isMissing(curve.finish))}, " ")
	local input = key .. " " .. table.concat(move, " ")
	center = info.track(info.length / 2)
	if input ~= lastInput then
		-- Bending takes a moment, so wait until nothing changes any more
		lastInput, buildAt = input, getTickCount() + (Edge.isOwn() and 0 or 300)
		building = nil
	end
	if not buildAt then return end
	if not now and getTickCount() < buildAt then
		-- The group is only pulled to another place: show it there at once
		if smooth and built and built.key == key and M.len(M.sub(move, built.move)) > 0 then
			local shown = {}
			for i, pose in ipairs(list) do
				local x, y, z = unpack(M.add(pose, M.sub(move, built.move)))
				shown[i] = {x, y, z, 0, 0, 0, pose[7], smooth = true}
			end
			group:show(copied, shown, "moved")
		end
		return
	end
	local result, reason
	if not Edge.isOwn() then
		building = building or Smooth.begin(function() return Edge.getSmooth(info, job, curve, turn) end)
		local done
		done, result, reason = Smooth.continue(building, now)
		if not done then return end
	end
	buildAt, building, used, smooth, built = nil, nil, nil, result, {key = key, move = move}
	if Edge.isOwn() then
		list, reason = Edge.getPieces(info, curve, copied, turn)
	else
		list = smooth and smooth.previews
	end
	if not list then
		fail(reason)
		lastInput = input -- do not try it again in every frame
		return
	end
	lastKey = smooth and table.concat(smooth.data, " ") or getKey(Smooth.getBaseModel(copied), list)
	show(smooth and string.format("%s: %.0f m in %d objects", Edge.getName(), smooth.length, #list) or string.format("Objects: %d, exactly on the edge", #list))
	if smooth then Smooth.clean() end
end

local function update(now)
	local made = getMade()
	if chain and chain.made ~= (made and made.finish) then chain = nil end -- a new curve in the window before
	local curve = chain or track or made
	local info, curveKey, job
	if chain then
		info, curveKey = Chain.getTrack(chain)
	elseif curve then
		info, curveKey, job = Curve.getTrack(curve)
	end
	if not info then return fail("Make a curve in the window before, or select generated objects.") end
	-- Another curve: the objects that were generated for the last one stay
	if curve.finish ~= finish then
		finish = curve.finish
		group:reset()
		Edge.setMove({0, 0, 0})
	end
	Curve.drawPath(info)
	copied = getSource()
	-- The objects of the list need any object of the map that is copied, they get their own model
	if not object or Objects.isMissing(object) and copied and Smooth.isSmooth(copied) then copied = nil end
	if Edge.isActive() and not Edge.isOwn() then
		copied = group:getSource() or chain and chain.members[1] or Curve.getShade()
		for _, anchor in ipairs({curve.start, curve.finish}) do copied = copied or not Objects.isMissing(anchor) and anchor.element or nil end
	end
	if not copied then return fail("Select an object.") end
	if Edge.isActive() then return updateEdge(info, curveKey, job, curve, now) end
	if not chain and (copied == curve.start.element or copied == curve.finish.element) then return fail("Take an object beside the track, not the start or end shade.") end
	local half = Objects.getHalfSize(copied)
	if not half then return end -- the model is still loading

	local both, turn = guiCheckBoxGetSelected(Along.bothBox), guiCheckBoxGetSelected(Along.turnBox)
	local position, matrix = Objects.getAnchor(object)
	local input = {curveKey, Smooth.getBaseModel(copied), Objects.packAnchor(object), distance, tostring(both), tostring(turn), unpack(half)}
	for _, side in ipairs(fixed or {}) do input[#input + 1] = side.distance .. " " .. side.count end
	input = table.concat(input, " ")
	if input == lastInput or not now and getTickCount() - solvedAt < UI.PAUSE then return end
	solvedAt = getTickCount()
	local reason
	smooth, buildAt, building = nil, nil, nil
	list, reason, used = M.along(info, {
		pos = position, m = matrix, half = half, distance = distance, both = both, turn = turn, fixed = fixed,
		first = Objects.isMissing(object) and 0 or 1,
	})
	if not list then return fail(reason) end
	lastInput = input
	if fixed then fixed.across = fixed.across or used.across end
	-- Different settings can have the same result, for example when the distance was just fixed
	lastKey = getKey(Smooth.getBaseModel(copied), list)
	show(string.format("Objects: %d, distance: %.2f m", #list, used[1].distance))
end

---------------------------------------------------------------------------------------------------- Save and load

-- distance, both, turn, close, distance and count of both sides, across | ID of the object | place of the object | see Edge.pack | the curve, or C and the ID of one of the single objects
local function pack()
	local function toNumber(value) return value and 1 or 0 end
	local first, second = fixed and fixed[1] or {}, fixed and fixed[2] or {}
	local numbers = {distance, toNumber(guiCheckBoxGetSelected(Along.bothBox)), toNumber(guiCheckBoxGetSelected(Along.turnBox)),
		toNumber(fixed and fixed.close), first.distance or 0, first.count or 0, second.distance or 0, second.count or 0, fixed and fixed.across or 0}
	local id = (not object or Objects.isMissing(object)) and "" or getElementID(object.element):gsub("|", "")
	return table.concat({table.concat(numbers, " "), id, object and Objects.packAnchor(object) or "", Edge.pack(), chain and "C " .. chain.id or Curve.pack(track or getMade())}, "|")
end

-- The parts of such a text
local function split(data)
	local numbers, id, place, curve = tostring(data or ""):match("^([^|]*)|([^|]*)|([^|]*)|(.+)$")
	local edge, rest = tostring(curve):match("^(%-?%d+ %a [^|]*)|(.+)$") -- not in groups from before version 1.4
	return numbers, id, place, edge, rest or curve
end

local function setChain(new)
	ignored = nil
	local made = getMade()
	chain, track, new.made = new, nil, made and made.finish
end

local function load(element)
	local members, moved, data = group:find(element)
	local numbers, id, place, edge, curve = split(data)
	local v = Objects.getNumbers(numbers)
	if #v < 8 then return UI.error("That was not generated in this window, or with a version before 1.2.") end
	local curveMoved, objectMoved
	local single = curve:match("^C (.+)$")
	if single then
		single = getElementByID(single)
		local new, reason
		if single and Objects.isUsable(single) then new, reason = Chain.new(single) end
		if not new then return UI.error(reason or "The objects of the track are gone.") end
		setChain(new)
	else
		track, curveMoved = Curve.unpack(curve, {})
		chain = nil
	end
	object, objectMoved = Objects.unpackAnchor(place, id)
	finish = (chain or track).finish
	Edge.unpack(edge)
	built = nil
	distance = v[1]
	guiCheckBoxSetSelected(Along.bothBox, v[2] == 1)
	guiCheckBoxSetSelected(Along.turnBox, v[3] == 1)
	fixed = v[6] > 0 and {close = v[4] == 1, across = v[9] and v[9] ~= 0 and v[9] or nil, {distance = v[5], count = v[6]}, v[8] > 0 and {distance = v[7], count = v[8]} or nil} or nil
	guiCheckBoxSetSelected(Along.fixedBox, fixed ~= nil)
	group:reset(members)
	group.source = element
	if curveMoved or objectMoved then group.loaded = nil end -- show the new version at once
	lastInput = nil
	if moved > 0 then UI.info(moved .. " objects of this group were moved or copied by hand. They stay when you replace the group.") end
end

---------------------------------------------------------------------------------------------------- Follow a changed curve

-- Whether two texts of Curve.pack are the same curve, maybe with another bend: the same end shades, or the same places
local function isSameCurve(a, b)
	local lists = {{}, {}}
	for i, text in ipairs({a, b}) do
		for part in (text .. "|"):gmatch("([^|]*)|") do table.insert(lists[i], part) end
	end
	a, b = unpack(lists)
	if a[2] and a[3] and a[2] ~= "" and a[3] ~= "" and a[2] == b[2] and a[3] == b[3] then return true end
	for i = 4, 5 do
		local p, q = Objects.getNumbers(a[i]), Objects.getNumbers(b[i])
		if #p ~= 6 or #q ~= 6 or M.len(M.sub(p, q)) > 0.05 then return false end
	end
	return true
end

-- The new version of a group of the edge for the curve text: what Objects.create needs, or nil and a reason
local function getFollower(members, data, text)
	local numbers, id, place, edge = split(data)
	local curve = Curve.unpack(text, {})
	local info, _, job = Curve.getTrack(curve)
	if not info then return nil, "The curve is not possible." end
	local turn = Objects.getNumbers(numbers)[3] == 1
	local settings = Edge.pack() -- of the window
	local bent, list, reason
	Edge.unpack(edge)
	if not Edge.isActive() then
		reason = "This object does not exist here any more."
	elseif Edge.isOwn() then
		list, reason = Edge.getPieces(info, curve, members[1], turn)
	else
		bent, reason = Edge.getSmooth(info, job, curve, turn)
		list = bent and bent.poses
	end
	Edge.unpack(settings)
	if not list or #list == 0 then return nil, reason or "No place for the objects." end
	return {source = members[1], list = list, options = {
		mark = "amtAlong", data = table.concat({numbers, id, place, edge, text}, "|"), replaced = members, smooth = bent and bent.data,
	}}
end

-- The curve before was replaced by the curve after (texts of Curve.pack): the objects on its edges move along
function Along.follow(before, after)
	local done, queue = {}, {}
	for _, object in ipairs(getElementsByType("object")) do
		local id = not isElementLocal(object) and Objects.isUsable(object) and tostring(getElementData(object, "amtAlong") or ""):match("^([^;]+);")
		if id and not done[id] then
			done[id] = true
			local _, _, _, edge, curve = split(getElementData(object, "amtAlongData"))
			local members, _, data = group:find(object)
			if edge and not edge:find("^%-1 ") and #members > 0 and isSameCurve(curve, before) then
				local follower, reason = getFollower(members, data, after)
				if follower then queue[#queue + 1] = follower else UI.error("The objects on the edge stay as they are: " .. reason) end
			end
		end
	end
	-- One after the other, the server answers each of them
	local function createNext()
		local follower = table.remove(queue, 1)
		if not follower then return end
		local shown = group:getMembers()[1] == follower.source -- this group is open in the window
		Objects.create(follower.source, follower.list, function(elements)
			if shown then load(elements[1]) end
			createNext()
		end, follower.options)
	end
	createNext()
end

---------------------------------------------------------------------------------------------------- Window

local function setCurve(element)
	-- Objects that were copied or moved by hand still have the settings of a curve, but it is somewhere else
	local own = false
	for _, member in ipairs(curves:find(element) or {}) do own = own or member == element end
	if not own then
		local new, reason = Chain.new(element)
		if new then
			setChain(new)
			return UI.info(new.smooth and "The smooth curve is used as the track." or #new.members .. " objects are used as the track.")
		end
		if not getElementData(element, "amtCurve") then return UI.error(reason) end
	end
	if not Curve.load(element) then return end
	ignored = nil
	-- A group that was loaded for changing moves over to this curve
	if track or chain then track, chain, finish = nil, nil, Curve.getState().finish end
end

local function setObject(element)
	-- The objects of the list only need a track, and a smooth curve cannot be repeated: then the track was meant
	local isList = Edge.isActive() and not Edge.isOwn()
	if isList and (getElementData(element, "amtCurve") or Chain.new(element)) or Smooth.isSmooth(element) and Objects.isTrack(element) then
		return setCurve(element)
	end
	if Objects.isMissing(object) and #group:getMembers() > 0 then
		object.element = element -- the group stays, it gets a new object
	else
		group:reset()
		object = Objects.newAnchor(element)
	end
	lastInput = nil
end

-- Begin from the start. The objects in the map stay
local function clear()
	local made = Curve.getState()
	ignored = made and made.finish
	object, track, chain, finish, fixed, chosen = nil, nil, nil, nil, nil, false
	distance = 0
	Edge.reset()
	Edge.close()
	guiCheckBoxSetSelected(Along.bothBox, false)
	guiCheckBoxSetSelected(Along.turnBox, true)
	guiCheckBoxSetSelected(Along.fixedBox, false)
	group:reset()
	built = nil
end

local function generate()
	update(true)
	if not list or #list == 0 then return UI.error(guiGetText(Along.status)) end
	if group.key then return UI.error("These objects are already generated.") end
	group:create(copied, smooth and smooth.poses or list, lastKey, pack(), function() lastInput = nil end, smooth and smooth.data)
end

-- Change the distance or the count of a fixed group
local function setFixed(name, value)
	for _, side in ipairs(fixed) do side[name] = value end
end

UI.addPage("Along the curve", function()
	UI.picker(15, 54, 230, 24, "Click on the object...", function() return "Object: " .. Objects.getAnchorName(object) end, setObject)
	UI.picker(255, 54, 230, 24, "Click on a curve, loop, wallride...", function()
		if chain and chain.smooth then return "Track: " .. Objects.getName(chain.members[1]) end
		if chain then return "Track: " .. #chain.members .. " objects" end
		local curve = track or getMade()
		if not curve then return "Curve: select" end
		return "Curve from " .. (Objects.isMissing(curve.start) and "a deleted shade" or Objects.getName(curve.start.element))
	end, setCurve)
	UI.label(15, 96, 60, "Distance")
	-- For the objects of the edge it is the gap between them
	UI.field(80, 94, 55, function() return Edge.isActive() and Edge.settings.gap or fixed and fixed[1].distance or distance end, function(value)
		if Edge.isActive() then
			Edge.settings.gap = math.max(0, value)
			return
		end
		if value < 0.1 and (fixed or value ~= 0) then return end
		if fixed then
			fixed.close = false
			setFixed("distance", value)
		else
			distance = value
		end
	end)
	UI.label(150, 96, 330, "meters. 0 = close together, without gaps")
	Along.bothBox = UI.box(15, 126, 120, "Both sides", false)
	Along.turnBox = UI.box(150, 126, 330, "Turn the other side around, so both face the track", true)
	Edge.addControls(generate)
	Along.status = UI.label(15, 222, 470, "")
	Along.fixedBox = UI.box(15, 252, 310, "Fixed distance: move the object, the group follows", false)
	UI.label(375, 254, 45, "Count")
	Along.countField = UI.field(430, 252, 55, function() return (fixed or used or {{}})[1].count end, function(value)
		if fixed and value >= 1 then setFixed("count", math.floor(value)) end
	end)
	UI.picker(385, 296, 100, 25, "Click on it...", function() return "Edit group" end, load)
	UI.button(15, 296, 100, 25, "Reset", clear)
	Along.button = UI.mainButton("Generate!", generate)
end, function()
	ignored = nil
	list, lastInput, drag, hover, chosen = nil, nil, nil, nil, false
	Edge.close()
	group:undim()
end)

---------------------------------------------------------------------------------------------------- Mouse and events

-- If the object is gone, the group is pulled at the place where it stood. The objects of the edge in the middle of the track
local function getPoints()
	if Edge.isActive() then
		return list and center and {{name = "Group", pos = M.add(center, Edge.getMove()), set = function(pos) Edge.setMove(M.sub(pos, center)) end}} or {}
	end
	if not list or not Objects.isMissing(object) then return {} end
	return {{name = "Group", pos = object.pos, set = function(pos) object.element, object.pos = nil, pos end}}
end

addEventHandler("onClientClick", root, function(button, press)
	if button ~= "left" or press ~= "down" or not UI.isOpen("Along the curve") or UI.isPicking() or drag then return end
	local x, y, camera, ray = Handles.getMouse()
	if x and not UI.isOver(x, y) and not Edge.isHovered then chosen = hover ~= nil end
	if ray and hover then drag = Handles.grab(getPoints(), hover, camera, ray) end
end)

addEventHandler("onClientElementDestroyed", root, function()
	if group:isUndone(source) then lastInput = nil end
end)

addEventHandler("onClientRender", root, function()
	if not UI.isOpen("Along the curve") then return end
	local x, y, camera, ray = Handles.getMouse()
	local points = getPoints()
	hover = nil
	if not points[1] then chosen = false end
	local move = chosen and not drag and Handles.getKeyMove()
	if move then
		points[1].set(M.add(points[1].pos, move))
		points = getPoints()
	end
	if not getKeyState("mouse1") or not points[1] then drag = nil end
	if x and not UI.isPicking() then
		if drag then Handles.pull(points, drag, camera, ray) else hover = Handles.find(points, x, y) end
	end
	if Edge.isHovered then hover = nil end
	UI.grabbed = (drag or (hover or Edge.isHovered) and not getKeyState("mouse1")) and true or false
	-- The box was changed: keep the distance and count that are shown right now, or fill the curve again
	local box, edge = guiCheckBoxGetSelected(Along.fixedBox), Edge.isActive()
	-- The list has its own keys for the sides, and its objects have a fixed place
	for _, element in ipairs({Along.bothBox, Along.fixedBox}) do guiSetEnabled(element, not edge) end
	if box and not fixed and used then
		fixed = {close = used.close, across = used.across, used[1], used[2]}
	elseif not box and fixed then
		fixed = nil
	end
	guiSetEnabled(Along.countField, fixed ~= nil and not edge)
	update()
	points = getPoints()
	if chosen and points[1] then points[1].name = "Group: arrow keys, page up/down. Alt = slow" end
	Handles.draw(points, drag or hover or {})
end)
