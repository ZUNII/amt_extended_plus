-- The list for the window "Along the curve": one key puts a fence, cones or lights on the edges of the track.
-- They are bent like a smooth curve (see smooth/smooth_c.lua), only the own object consists of straight pieces
Edge = {}
local M = CurveMath
-- key: normally the number in the list. color, size (scale) and gap (meters between two of them): the settings at first, normally white, 1 and 0
local MODELS = {
	{name = "Wooden fence", model = 3276},
	{name = "Railing", model = 970, color = {50, 50, 55}},
	{name = "Guard rail made of pipes", model = 997},
	{name = "Low wire fence", model = 983},
	{name = "High wire fence", model = 974},
	{name = "Traffic cones", model = 1238, color = {255, 70, 0}, gap = 4.5},
	{name = "Ballys", model = 3437, color = {0, 200, 255}, size = 0.35},
	{name = "Wooden pillar, thin", model = 3498},
	{name = "Wooden pillar, thick", model = 3499},
	{name = "Metal pillar", model = 3440, key = "p"},
	{name = "Own object (select it in the window)", model = 0, key = "o"},
}
local OWN = #MODELS
local SIDES = {q = {-1}, e = {1}, b = {1, -1}}
local ROW = 22
local menuOpen = false
local side = "b"
local index -- the chosen object, nil = none
local settings = {height = 0, inwards = 0, size = 1, gap = 0, red = 255, green = 255, blue = 255, x = 0, y = 0, z = 0}
local ORDER = {"height", "inwards", "size", "gap", "red", "green", "blue", "x", "y", "z"}
local generate

Edge.settings = settings
function Edge.isActive() return index ~= nil end
function Edge.reset()
	index, side = nil, "b"
	settings.height, settings.inwards, settings.size, settings.gap = 0, 0, 1, 0
	settings.red, settings.green, settings.blue = 255, 255, 255
	Edge.setMove({0, 0, 0})
end

function Edge.isOwn() return index == OWN end
function Edge.getName() return index and MODELS[index].name end

-- How far the whole group was pulled away from the track
function Edge.getMove() return {settings.x, settings.y, settings.z} end
function Edge.setMove(move) settings.x, settings.y, settings.z = unpack(move) end

local function choose(number)
	if number == index then return end
	index = number
	local entry = MODELS[number]
	local color = entry.color or {255, 255, 255}
	settings.red, settings.green, settings.blue = unpack(color)
	settings.size, settings.gap = entry.size or 1, entry.gap or 0
end

-- A smooth curve begins at the edge of the end shades. The objects belong on these shades as well
local function getRest(info, anchor, at)
	if info.rest then return info.rest end -- single objects, see M.chain
	if anchor.number then return 0 end -- a smooth curve goes on there, with its own objects on the edge
	return Objects.isMissing(anchor) and 0 or M.len(M.sub(Objects.getAnchor(anchor), (info.track(at))))
end

-- The own object. Returns the list for Group:show and Group:create, or nil and a reason
function Edge.getPieces(info, curve, source, turn)
	local x1, y1, z1, x2, y2, z2 = getElementBoundingBox(source)
	if not x1 then return nil, "The model is still loading." end
	local scale = getObjectScale(source) or 1
	local list, reason = M.fence(info, {
		low = M.mul({x1, y1, z1}, scale), high = M.mul({x2, y2, z2}, scale), sides = SIDES[side], turn = turn,
		height = settings.height, inwards = settings.inwards, gap = settings.gap,
		before = getRest(info, curve.start, 0), after = getRest(info, curve.finish, info.length),
	})
	for _, pose in ipairs(list or {}) do pose[1], pose[2], pose[3] = pose[1] + settings.x, pose[2] + settings.y, pose[3] + settings.z end
	return list, reason
end

-- The edge of single objects (see M.chain), cut into parts. Every part knows its own way, so the data stays short
local function getParts(info, model, own, sideways, upwards, flip, turn)
	local path = M.edge(info, sideways, upwards, flip, info.rest, info.rest)
	local size = Smooth.getEdgeSize(model) * settings.size + settings.gap
	local repeats = math.max(1, math.floor(path.length / size + 0.5))
	local each = path.length / repeats
	local perPart = math.max(1, math.floor(Bend.PIECE / each))
	local texts = {}
	for first = 0, repeats - 1, perPart do
		local last = math.min(repeats, first + perPart)
		local from, length = first * each, (last - first) * each
		local angle, before = 0, nil
		for n = 0, math.ceil(length) do
			local _, m = path.track(from + length * n / math.ceil(length))
			if before then angle = angle + M.len(M.sub(m[1], before[1])) + M.len(M.sub(m[3], before[3])) end
			before = m
		end
		local steps = math.min(24, math.max(1, math.ceil(length / 5), math.ceil(angle / 0.5)))
		local knots = {}
		for n = 0, steps do
			local pos, m = path.track(from + length * n / steps)
			knots[n + 1] = {pos = M.add(pos, Edge.getMove()), dir = m[1], up = m[3]}
		end
		texts[#texts + 1] = Smooth.packPath(model, knots, {
			last - first, first > 0 and 1 or 0, last < repeats and 1 or 0, 0, 0,
			settings.size, settings.gap, own < 0 and turn and 1 or 0, settings.red, settings.green, settings.blue,
		})
	end
	return texts
end

-- The bent objects. job: see Curve.getTrack, nil for single objects. Returns {poses, previews, data (for Group:create), length}, or nil and a reason
function Edge.getSmooth(info, job, curve, turn)
	local model = MODELS[index].model
	local result = {poses = {}, previews = {}, data = {}, length = 0}
	local thick = select(2, Smooth.getEdgeSize(model)) * settings.size
	local moved = {}
	if job then
		for name, value in pairs(job) do moved[name] = value end
		moved.rows = nil -- they are in sideways already
		moved.startPos, moved.endPos = M.add(job.startPos, Edge.getMove()), M.add(job.endPos, Edge.getMove())
	end
	for _, own in ipairs(SIDES[side]) do
		local sideways, upwards, flip = M.getEdge(info, own, settings.inwards + thick / 2, settings.height)
		local texts = job and {Smooth.packEdge(model, moved, info.half, {
			sideways, upwards, flip, getRest(info, curve.start, 0), getRest(info, curve.finish, info.length),
			settings.size, settings.gap, own < 0 and turn and 1 or 0, settings.red, settings.green, settings.blue,
		})} or getParts(info, model, own, sideways, upwards, flip, turn)
		for _, text in ipairs(texts) do
			local shape, reason = Smooth.getShape(text)
			if not shape then return nil, reason end
			result.length = result.length + shape.length
			for i = 1, shape.pieces do
				local n = #result.data + 1
				local x, y, z = unpack((Bend.getPiece(shape, i)))
				result.data[n] = i .. "|" .. text
				local id = Smooth.getModel(result.data[n])
				if not id then return nil, "MTA could not load the bent model." end
				result.poses[n] = {x, y, z, 0, 0, 0, model, plain = true}
				result.previews[n] = {x, y, z, 0, 0, 0, id, smooth = true}
			end
		end
	end
	return result
end

-- "model side height inwards size gap red green blue x y z", model -1 = nothing
-- withoutPlace: leave out x y z
function Edge.pack(withoutPlace)
	local texts = {index and MODELS[index].model or -1, side}
	for i = 1, #ORDER - (withoutPlace and 3 or 0) do
		local name = ORDER[i]
		texts[#texts + 1] = string.format("%.3f", settings[name])
	end
	return table.concat(texts, " ")
end

function Edge.unpack(text)
	local model, key, rest = tostring(text or ""):match("^(%S+) (%S+) (.+)$")
	index = nil
	if not model or not SIDES[key] then return end
	for i, entry in ipairs(MODELS) do
		if entry.model == tonumber(model) then index = i end
	end
	side = key
	Edge.setMove({0, 0, 0}) -- not in groups from version 1.4
	for i, value in ipairs(Objects.getNumbers(rest)) do settings[ORDER[i]] = value end
end

---------------------------------------------------------------------------------------------------- The list

function Edge.close()
	menuOpen, Edge.isHovered = false, false
	Color.close()
end

function Edge.getColor() return settings.red, settings.green, settings.blue end
function Edge.setColor(red, green, blue) settings.red, settings.green, settings.blue = red, green, blue end

local function addField(x, y, width, name, low, high)
	UI.field(x, y, width, function() return settings[name] end, function(value) settings[name] = math.max(low, math.min(high, value)) end)
end

-- Only inside of UI.addPage. create: is called for the key Enter
function Edge.addControls(create)
	generate = create
	UI.picker(15, 159, 185, 22, "", function() return "Edge: " .. (Edge.getName() or "nothing") end, nil, nil, function() menuOpen = not menuOpen end)
	UI.label(210, 162, 28, "Size")
	addField(240, 160, 45, "size", 0.1, 10)
	UI.label(295, 162, 42, "Height")
	addField(340, 160, 45, "height", -50, 50)
	UI.label(393, 162, 48, "Inwards")
	addField(440, 160, 45, "inwards", -50, 50)
	UI.label(15, 192, 105, "Color: red")
	addField(80, 190, 45, "red", 0, 255)
	UI.label(135, 192, 38, "green")
	addField(175, 190, 45, "green", 0, 255)
	UI.label(230, 192, 30, "blue")
	addField(262, 190, 45, "blue", 0, 255)
	UI.button(320, 189, 165, 22, "Color wheel", function() Color.toggle() end)
end

local function getKey(i) return MODELS[i].key or tostring(i) end

-- Returns false if the key does nothing here
local function pressKey(key)
	for i in ipairs(MODELS) do
		if key == getKey(i) then
			choose(i)
			return true
		end
	end
	if key == "0" then
		index = nil
	elseif SIDES[key] then
		side = key
	elseif key == "c" then
		if index and index ~= OWN then Color.toggle() end
	elseif key == "enter" and index then
		generate()
		Edge.close()
	elseif key == "backspace" then
		Edge.close()
	else
		return false
	end
	return true
end

addEventHandler("onClientKey", root, function(key, press)
	if not menuOpen or not press or isMTAWindowActive() or UI.isTyping() then return end
	if pressKey((key:gsub("^num_", ""))) then cancelEvent() end -- the editor has its own use for some of these keys
end)

-- {text of the key, text, chosen, color, key = ...}
local function getRows()
	local rows = {}
	for i, entry in ipairs(MODELS) do rows[i] = {getKey(i):upper(), entry.name, i == index, key = getKey(i)} end
	rows[#rows + 1] = {"0", "Nothing", not index, key = "0"}
	rows[#rows + 1] = {"Q", "Only left", side == "q", key = "q"}
	rows[#rows + 1] = {"E", "Only right", side == "e", key = "e"}
	rows[#rows + 1] = {"B", "Both sides", side == "b", key = "b"}
	rows[#rows + 1] = {"C", "Choose the color", key = "c", color = index and index ~= OWN and tocolor(settings.red, settings.green, settings.blue)}
	rows[#rows + 1] = {"Enter", "Generate and close", key = "enter"}
	rows[#rows + 1] = {"Back", "Close", key = "backspace"}
	return rows
end

-- The list stands on the window. On small screens its rows are lower
local function getPlace(rows)
	local left, top, width = UI.getPlace()
	local row = math.min(Theme.scale(ROW), math.floor((top - 12) / (#rows + 1)))
	return left, top - row * (#rows + 1) - 12, width, row
end

-- The row at this place, 0 = the title or border. nil = not on the list
local function getRow(x, y)
	local rows = getRows()
	local left, top, width, height = getPlace(rows)
	if x < left or x >= left + width or y < top or y >= top + height * (#rows + 1) + 8 then return end
	return rows[math.floor((y - top - 4) / height)] or 0
end

addEventHandler("onClientClick", root, function(button, press, x, y)
	local row = menuOpen and button == "left" and press == "down" and getRow(x, y)
	if row and row ~= 0 then pressKey(row.key) end
end)

addEventHandler("onClientRender", root, function()
	if not menuOpen then return end
	local rows = getRows()
	local x, y, width, height = getPlace(rows)
	Theme.drawList(x, y, width, height, "On the edge of the track", rows)
	local mouseX, mouseY = getCursorPosition()
	local screenWidth, screenHeight = guiGetScreenSize()
	-- The editor must not grab the objects behind the list
	Edge.isHovered = mouseX and getRow(mouseX * screenWidth, mouseY * screenHeight) and true or false
end)
