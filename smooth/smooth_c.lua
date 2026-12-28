-- Gives the objects of a smooth curve their bent model. This file is used by AMT Extended+ in the editor and is
-- copied into the map as well. The objects have the settings of their curve as element data "amtSmooth", so every
-- player builds the models on their own: number of the piece | model | the curve (see Smooth.pack)
Smooth = {MODELS = {3458, 8558, 8838}} -- to add one: put its .dff and .col here, and into meta.xml and smooth_s.lua
-- The objects for the edge of the track (edge<model>.dff, edge.txd). loose = no collision,
-- parent = model whose settings are used. It must be a simple object of the game: 997 can be damaged, that is another
-- kind of model for MTA. 3276 breaks and 1238 falls over
local PLAIN = 3437
Smooth.EDGES = {
	[3276] = {parent = PLAIN}, [970] = {}, [997] = {parent = PLAIN}, [983] = {}, [974] = {}, [1238] = {loose = true, parent = PLAIN},
	[3437] = {}, [3498] = {parent = PLAIN}, [3499] = {parent = PLAIN}, [3440] = {parent = PLAIN},
}
local M = CurveMath
local DATA = "amtSmooth"
local LOD_DISTANCE = 300
local sources = {}      -- [model] = result of Bend.read
local shapes = {}       -- [curve] = result of Bend.new
local models = {}       -- [data] = {id, col, dff}
local textures = {}

function Smooth.isSupported(model)
	for _, supported in ipairs(Smooth.MODELS) do
		if supported == model then return true end
	end
	return false
end

local function readFile(path)
	local file = fileOpen(path, true)
	if not file then return end
	local content = fileRead(file, fileGetSize(file))
	fileClose(file)
	return content
end

local function getSource(model, edge)
	local key = edge and -model or model
	if edge and not sources[key] then
		local dff = readFile("smooth/edge" .. model .. ".dff")
		if not dff then return end
		sources[key] = Bend.readEdge(dff, not Smooth.EDGES[model].loose)
	elseif not sources[key] then
		local dff, col = readFile("smooth/" .. model .. ".dff"), readFile("smooth/" .. model .. ".col")
		if not dff or not col then return end
		sources[model] = Bend.read(dff, col)
	end
	return sources[key]
end

-- Half size of the straight object of which this bent one is made
function Smooth.getHalf(element)
	local data = tostring(getElementData(element, DATA))
	local model, scale = data:match("^%d+|(%d+)|%S+ (%S+)")
	local edge = data:match("|E ([^|]+)$")
	if edge then scale = select(6, edge:match("(%S+) (%S+) (%S+) (%S+) (%S+) (%S+)")) end
	return M.mul(getSource(tonumber(model), edge and true).half, tonumber(scale))
end

function Smooth.getScale(element)
	return tonumber(tostring(getElementData(element, DATA)):match("^%d+|%d+|%S+ (%S+)")) or 1
end

-- Length and thickness of an object for the edge
function Smooth.getEdgeSize(model)
	local source = getSource(model, true)
	if not source then return 1, 0 end
	return source.size[1], source.size[2] * 2
end

---------------------------------------------------------------------------------------------------- Working in small steps

-- Bending takes 50 ms and more. The windows do it with Smooth.begin and Smooth.continue: a bit in every frame, so the
-- game does not stop for that long
local STEP = 3 -- milliseconds in one frame
local deadline -- nil = without a break

function M.rest()
	if deadline and getTickCount() >= deadline then coroutine.yield() end
end

function Smooth.begin(work) return coroutine.create(work) end

-- Goes on with the work. Returns whether it is done, and its results. now: do all the rest at once
function Smooth.continue(job, now)
	deadline = not now and getTickCount() + STEP or nil
	local fine, result, reason = coroutine.resume(job)
	deadline = nil
	if not fine then
		outputDebugString("AMT Extended+: " .. tostring(result), 1)
		return true, nil, "The object could not be bent."
	end
	return coroutine.status(job) == "dead", result, reason
end

---------------------------------------------------------------------------------------------------- The curve as text

local function join(list, format)
	local texts = {}
	for i, value in ipairs(list) do texts[i] = string.format(format, value) end
	return table.concat(texts, " ")
end

-- job: see Bend.new
function Smooth.pack(model, job)
	local rows, soft = job.rows or {}, job.soft or 0
	if job.exact then
		rows = {rows[1] or 0, rows[2] or 0, soft, job.fixed and 1 or 0, 1}
	elseif soft > 0 or job.fixed then
		rows = {rows[1] or 0, rows[2] or 0, soft, job.fixed and 1 or nil}
	end
	return table.concat({
		tostring(model), join({job.axis, job.scale or 1, job.bank, rows[1], rows[2], rows[3], rows[4], rows[5]}, "%.4f"), join(job.startPos, "%.4f"), join({M.toRotation(job.startM)}, "%.4f"),
		join(job.endPos, "%.4f"), join({M.toRotation(job.endM)}, "%.4f"), join(job.handleA, "%.4f"), join(job.handleB, "%.4f"),
		join(job.rotation, "%.3f"), join(job.continuous, "%.3f"),
	}, "|")
end

-- An object on the edge. half: of the shades, edge: see Bend.newEdge
function Smooth.packEdge(model, job, half, edge)
	return Smooth.pack(model, job) .. "|" .. join(half, "%.4f") .. "|E " .. join(edge, "%.4f")
end

-- A part of the edge of single objects. knots and edge: see Bend.newEdge
function Smooth.packPath(model, knots, edge)
	local texts = {}
	for i, knot in ipairs(knots) do
		texts[i] = join(knot.pos, "%.3f") .. " " .. join({M.toRotation({knot.dir, M.cross(knot.up, knot.dir), knot.up})}, "%.3f")
	end
	return model .. "|P " .. table.concat(texts, " ") .. "|E " .. join(edge, "%.4f")
end

-- The shape of a curve (see Bend.new and Bend.newEdge), or nil and a reason
function Smooth.getShape(text)
	if shapes[text] then return shapes[text] end
	local parts = {}
	for part in text:gmatch("[^|]+") do
		local numbers = {}
		for value in part:gmatch("%S+") do numbers[#numbers + 1] = tonumber(value) end
		parts[#parts + 1] = numbers
	end
	local model = parts[1] and parts[1][1]
	if #parts == 3 then
		local values, edge, knots = parts[2], parts[3], {}
		if not Smooth.EDGES[model] or #edge ~= 11 or #values < 12 then return nil, "This object cannot be bent." end
		local source = getSource(model, true)
		if not source then return nil, "The model file is missing." end
		for i = 1, #values - 5, 6 do
			local m = M.toMatrix(values[i + 3], values[i + 4], values[i + 5])
			knots[#knots + 1] = {pos = {values[i], values[i + 1], values[i + 2]}, dir = m[1], up = m[3]}
		end
		shapes[text] = Bend.newEdge({knots = knots, edge = edge}, source)
		return shapes[text]
	end
	local edge = parts[12]
	if edge and (not Smooth.EDGES[model] or #edge ~= 11) or not edge and (#parts ~= 10 or not Smooth.isSupported(model)) then return nil, "This object cannot be bent." end
	local source = getSource(model, edge and true)
	if not source then return nil, "The model file is missing." end
	local job = {
		axis = parts[2][1], scale = parts[2][2], bank = parts[2][3], rows = parts[2][5] and {parts[2][4], parts[2][5]}, soft = parts[2][6], fixed = parts[2][7] == 1, exact = parts[2][8] == 1, startPos = parts[3], startM = M.toMatrix(unpack(parts[4])),
		endPos = parts[5], endM = M.toMatrix(unpack(parts[6])), handleA = parts[7], handleB = parts[8], rotation = parts[9], continuous = parts[10],
	}
	local shape, reason
	if edge then
		job.multiplier, job.half, job.edge = 1, parts[11], edge
		shape, reason = Bend.newEdge(job, source)
	else
		shape, reason = Bend.new(job, source)
	end
	shapes[text] = shape
	return shape, reason
end

---------------------------------------------------------------------------------------------------- Models

-- The model of a piece. Builds it if it does not exist yet
function Smooth.getModel(data)
	if models[data] then return models[data].id end
	local index, text = data:match("^(%d+)|(.+)$")
	local shape = text and Smooth.getShape(text)
	index = tonumber(index)
	if not shape or index < 1 or index > shape.pieces then return end
	local base = tonumber(text:match("^%d+"))
	local edge = shape.color ~= nil
	local _, build = Bend.getPiece(shape, index)
	local dffData, colData = build()
	local file = edge and "smooth/edge.txd" or "smooth/shade.txd"
	textures[file] = textures[file] or engineLoadTXD(file)
	local texture = textures[file]
	M.rest()
	if models[data] then return models[data].id end -- somebody else needed it during the break
	local id = engineRequestModel("object", edge and Smooth.EDGES[base].parent or base)
	if not id then return end
	local col, dff = engineLoadCOL(colData), engineLoadDFF(dffData)
	if not col or not dff then
		engineFreeModel(id)
		return
	end
	engineReplaceCOL(col, id)
	if texture then engineImportTXD(texture, id) end
	if not engineReplaceModel(dff, id) then
		engineFreeModel(id)
		destroyElement(col)
		destroyElement(dff)
		return
	end
	engineSetModelLODDistance(id, LOD_DISTANCE)
	models[data] = {id = id, col = col, dff = dff}
	return id
end

-- The model that the server knows, also for a bent object
function Smooth.getBaseModel(element)
	local data = getElementData(element, DATA)
	return data and tonumber(tostring(data):match("^%d+|(%d+)|")) or getElementModel(element)
end

function Smooth.isSmooth(element) return getElementData(element, DATA) and true or false end

-- Free the models that no object uses any more
function Smooth.clean()
	local used = {}
	for _, object in ipairs(getElementsByType("object")) do used[getElementModel(object)] = true end
	for data, model in pairs(models) do
		if not used[model.id] then
			engineFreeModel(model.id)
			destroyElement(model.col)
			destroyElement(model.dff)
			models[data] = nil
		end
	end
	shapes = {}
end

---------------------------------------------------------------------------------------------------- Objects of the map

local function apply(object)
	local data = getElementType(object) == "object" and getElementData(object, DATA)
	if not data then return end
	-- An object with a new model was done already, maybe by the same script of the map or the editor. It can have another
	-- one of our normal models, version 1.4 saved the objects of the edge with the model of the shades
	local model = getElementModel(object)
	if model ~= Smooth.getBaseModel(object) and not Smooth.isSupported(model) and not Smooth.EDGES[model] then return end
	-- This can happen in the middle of a step, but an event cannot take a break
	local before = deadline
	deadline = nil
	local id = Smooth.getModel(tostring(data))
	if id then setElementModel(object, id) end
	deadline = before
end

addEventHandler("onClientResourceStart", root, function(resource)
	-- Objects of other maps that start later belong to this script as well
	for _, object in ipairs(getElementsByType("object", resource == getThisResource() and root or source)) do apply(object) end
end)
addEventHandler("onClientElementStreamIn", root, function() apply(source) end)
addEventHandler("onClientElementDataChange", root, function(name)
	if name == DATA then apply(source) end
end)

-- The models end with this script, so give the objects their normal one back
addEventHandler("onClientResourceStop", resourceRoot, function()
	local own = {}
	for _, model in pairs(models) do own[model.id] = true end
	for _, object in ipairs(getElementsByType("object")) do
		if own[getElementModel(object)] and Smooth.isSmooth(object) then setElementModel(object, Smooth.getBaseModel(object)) end
	end
	for _, model in pairs(models) do engineFreeModel(model.id) end
end)
