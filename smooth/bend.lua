-- Pure Lua (no MTA functions): bends the model of an object along a curve, so that the track is one smooth piece.
-- Reads the DFF and COL file of the object and writes new ones.
Bend = {}
local M = CurveMath
local VERSION = 0x1803FFFF -- RenderWare version of GTA:SA
local MAX_ANGLE = 2        -- degrees between two cuts, smaller = smoother
local PIECE = 60           -- length (m) of the pieces. GTA cannot handle collisions that are bigger than 255 m
local GRID = 128           -- GTA stores collisions in steps of 1/128 m
local CAP = 0.03
local SAG = 0.005          -- so far (m) the straight parts of the model may be away from the curve
local ROAD_STEP = 0.5      -- length (m) of the triangles on which the wheels roll, in a straight part they are longer
local TRIES = 14           -- places that are compared for each of its ends
local ROAD_ERROR = 0.0015  -- so uneven (m) this surface may be

---------------------------------------------------------------------------------------------------- Binary data

local byte, char, floor = string.byte, string.char, math.floor

local function readInt(s, at)
	local a, b, c, d = byte(s, at + 1, at + 4)
	return a + b * 256 + c * 65536 + d * 16777216
end

local function readShort(s, at)
	local a, b = byte(s, at + 1, at + 2)
	return a + b * 256
end

local function readFloat(s, at)
	local a, b, c, d = byte(s, at + 1, at + 4)
	local exponent = d % 128 * 2 + floor(c / 128)
	if exponent == 0 then return 0 end
	return (d >= 128 and -1 or 1) * math.ldexp(1 + (a + b * 256 + c % 128 * 65536) / 8388608, exponent - 127)
end

local function int(v) return char(v % 256, floor(v / 256) % 256, floor(v / 65536) % 256, floor(v / 16777216) % 256) end
local function short(v) return char(v % 256, floor(v / 256) % 256) end

local function float(v)
	local mantissa, exponent = math.frexp(math.abs(v))
	if v == 0 or exponent < -125 then return "\0\0\0\0" end
	mantissa = floor((mantissa * 2 - 1) * 8388608 + 0.5)
	if mantissa == 8388608 then mantissa, exponent = 0, exponent + 1 end
	exponent = exponent + 126
	return char(mantissa % 256, floor(mantissa / 256) % 256, exponent % 2 * 128 + floor(mantissa / 65536), (v < 0 and 128 or 0) + floor(exponent / 2))
end

local function chunk(kind, body) return int(kind) .. int(#body) .. int(VERSION) .. body end

-- The chunks inside of a part of a DFF: {kind, body, raw (with its header)}
local function getChunks(s)
	local list, at = {}, 0
	while at + 12 <= #s do
		local size = readInt(s, at + 4)
		list[#list + 1] = {kind = readInt(s, at), body = s:sub(at + 13, at + 12 + size), raw = s:sub(at + 1, at + 12 + size)}
		at = at + 12 + size
	end
	return list
end

---------------------------------------------------------------------------------------------------- Reading

-- A mesh is {vertices, triangles}: vertex = {x, y, z, more values that are blended}, triangle = {a, b, c, material}
local function readModel(dff)
	local clump = getChunks(getChunks(dff)[1].body) -- struct, frames, geometries, atomic, extension
	local geometry = getChunks(getChunks(clump[3].body)[2].body) -- struct, materials, extension
	local s = geometry[1].body
	local triangleCount, count = readInt(s, 4), readInt(s, 8)
	local colors = 16
	local uvs = colors + count * 4
	local faces = uvs + count * 8
	local positions = faces + triangleCount * 8 + 24
	local night, rest = nil, {}
	for _, extension in ipairs(getChunks(geometry[3].body)) do
		if extension.kind == 0x253F2F9 then
			night = extension.body
		elseif extension.kind ~= 0x50E then
			rest[#rest + 1] = extension.raw
		end
	end
	local mesh = {vertices = {}, triangles = {}}
	for i = 0, count - 1 do
		local p = positions + i * 12
		local vertex = {readFloat(s, p), readFloat(s, p + 4), readFloat(s, p + 8), readFloat(s, uvs + i * 8), readFloat(s, uvs + i * 8 + 4)}
		for k = 1, 4 do vertex[5 + k] = byte(s, colors + i * 4 + k) end
		for k = 1, 4 do vertex[9 + k] = night and byte(night, 4 + i * 4 + k) or vertex[5 + k] end
		mesh.vertices[i + 1] = vertex
	end
	for i = 0, triangleCount - 1 do
		local p = faces + i * 8
		mesh.triangles[i + 1] = {readShort(s, p + 2) + 1, readShort(s, p) + 1, readShort(s, p + 6) + 1, readShort(s, p + 4)}
	end
	return mesh, {clump = clump, materials = geometry[2].raw, materialCount = readInt(getChunks(geometry[2].body)[1].body, 0), extensions = table.concat(rest)}
end

-- The boxes and faces of a collision (version 2 and 3), all as triangles
local BOX = {{1, 3, 4, 2}, {5, 6, 8, 7}, {1, 2, 6, 5}, {3, 7, 8, 4}, {1, 5, 7, 3}, {2, 4, 8, 6}} -- corners of the 6 sides, counterclockwise from outside
local function readCollision(col)
	local mesh = {vertices = {}, triangles = {}}
	local vertices, triangles = mesh.vertices, mesh.triangles
	local boxCount, faceCount = readShort(col, 74), readShort(col, 76)
	local boxes, corners, faces = readInt(col, 88) + 4, readInt(col, 96) + 4, readInt(col, 100) + 4
	for i = 0, boxCount - 1 do
		local p, first = boxes + i * 28, #vertices
		for corner = 0, 7 do
			vertices[first + corner + 1] = {
				readFloat(col, p + (corner % 2) * 12), readFloat(col, p + 4 + (floor(corner / 2) % 2) * 12), readFloat(col, p + 8 + floor(corner / 4) * 12),
			}
		end
		for _, side in ipairs(BOX) do -- the faces of a collision are clockwise, those of a model are not
			local surface = byte(col, p + 25)
			triangles[#triangles + 1] = {first + side[1], first + side[3], first + side[2], surface}
			triangles[#triangles + 1] = {first + side[1], first + side[4], first + side[3], surface}
		end
	end
	local first = #vertices
	local function signed(at)
		local value = readShort(col, at)
		return (value >= 32768 and value - 65536 or value) / GRID
	end
	for i = 0, faceCount - 1 do
		local p, triangle = faces + i * 8, {}
		for k = 1, 3 do
			local index = readShort(col, p + k * 2 - 2)
			triangle[k] = first + index + 1
			local at = corners + index * 6
			vertices[triangle[k]] = {signed(at), signed(at + 2), signed(at + 4)}
		end
		triangle[4] = byte(col, p + 7)
		triangles[#triangles + 1] = triangle
	end
	return mesh
end

-- What is needed of an object to bend it
function Bend.read(dff, col)
	local model, parts = readModel(dff)
	local half = {0, 0, 0}
	for _, vertex in ipairs(model.vertices) do
		for i = 1, 3 do half[i] = math.max(half[i], math.abs(vertex[i])) end
	end
	-- The surface on which the cars drive is made separately, see getRoad
	local collision, road, top = readCollision(col), {}, -math.huge
	for _, vertex in pairs(collision.vertices) do top = math.max(top, vertex[3]) end
	for i, t in ipairs(collision.triangles) do
		local lowest = math.min(collision.vertices[t[1]][3], collision.vertices[t[2]][3], collision.vertices[t[3]][3])
		if lowest > top - 0.01 then road[#road + 1] = t end
	end
	return {model = model, parts = parts, collision = collision, half = half, road = road}
end

-- The same for the objects of the edge. Their files are made for this: x = along the track, y = outwards, z = up.
-- The collision is one box, so that no car gets stuck on a post
function Bend.readEdge(dff, solid)
	local model, parts = readModel(dff)
	local low, high = {math.huge, math.huge, math.huge}, {-math.huge, -math.huge, -math.huge}
	for _, vertex in ipairs(model.vertices) do
		for i = 1, 3 do low[i], high[i] = math.min(low[i], vertex[i]), math.max(high[i], vertex[i]) end
	end
	local collision = {vertices = {}, triangles = {}}
	if solid then
		local thick = math.max(high[2], 0.1)
		for corner = 0, 7 do
			collision.vertices[corner + 1] = {corner % 2 * high[1], (floor(corner / 2) % 2 * 2 - 1) * thick, floor(corner / 4) * high[3]}
		end
		for _, side in ipairs(BOX) do
			collision.triangles[#collision.triangles + 1] = {side[1], side[3], side[2], 0}
			collision.triangles[#collision.triangles + 1] = {side[1], side[4], side[3], 0}
		end
	end
	return {model = model, parts = parts, collision = collision, half = {high[1] / 2, high[2], high[3] / 2}, size = high}
end

---------------------------------------------------------------------------------------------------- Cutting

-- Cut all triangles at the places (ascending) of one axis. The new points blend everything of the vertices next to them
local function cut(mesh, axis, places)
	local vertices, result, made = mesh.vertices, {}, {}
	local function getMiddle(a, b, at)
		if a > b then a, b = b, a end
		local key = a * 1048576 + b -- an edge that is cut again has a new end, so the key is not used twice
		if not made[key] then
			local from, to, vertex = vertices[a], vertices[b], {}
			local f = (at - from[axis]) / (to[axis] - from[axis])
			for i = 1, #from do vertex[i] = from[i] + (to[i] - from[i]) * f end
			vertex[axis] = at
			vertices[#vertices + 1] = vertex
			made[key] = #vertices
		end
		return made[key]
	end
	local function store(polygon, material)
		for i = 3, #polygon do result[#result + 1] = {polygon[1], polygon[i - 1], polygon[i], material} end
	end
	for _, triangle in ipairs(mesh.triangles) do
		M.rest()
		-- Cut off slice after slice, the rest goes on to the next place
		local rest = {triangle[1], triangle[2], triangle[3]}
		for _, at in ipairs(places) do
			local sides, low, high = {}, false, false
			for i, vertex in ipairs(rest) do
				local d = vertices[vertex][axis] - at
				sides[i] = d < -1e-4 and -1 or d > 1e-4 and 1 or 0
				low, high = low or sides[i] < 0, high or sides[i] > 0
			end
			if not high then break end
			if low then
				local slice, new = {}, {}
				for i, vertex in ipairs(rest) do
					local n = i % #rest + 1
					if sides[i] <= 0 then slice[#slice + 1] = vertex end
					if sides[i] >= 0 then new[#new + 1] = vertex end
					if sides[i] * sides[n] < 0 then
						local middle = getMiddle(vertex, rest[n], at)
						slice[#slice + 1], new[#new + 1] = middle, middle
					end
				end
				store(slice, triangle[4])
				rest = new
			end
		end
		store(rest, triangle[4])
	end
	mesh.triangles = result
end

---------------------------------------------------------------------------------------------------- Bending

-- The surface for the wheels as a band: its left and right end (sideways, up), its normal and whether the triangles are turned.
-- nil if the user has turned the object so that the surface is no band along the track
local function getRoad(source, turn, info, scale, before, after, low, high)
	local axis, side, up = info.axis, info.side, info.up
	local across = turn[side]
	local ends, material, direction = {}, nil, nil
	for _, t in ipairs(source.road) do
		local corners = {}
		for i = 1, 3 do
			local vertex = source.collision.vertices[t[i]]
			local v = M.toWorld(turn, M.mul(vertex, scale))
			if math.min(math.abs(v[axis] - low), math.abs(v[axis] - high)) > 0.05 then return end
			corners[i] = v
			local place = M.dot(v, across)
			if not ends[1] or place < ends[1].place then ends[1] = {v[side], v[up], place = place} end
			if not ends[2] or place > ends[2].place then ends[2] = {v[side], v[up], place = place} end
		end
		material, direction = t[4], M.cross(M.sub(corners[2], corners[1]), M.sub(corners[3], corners[1]))
	end
	if not material then return end
	local width = ends[2].place - ends[1].place
	local sideways, upwards = (ends[2][1] - ends[1][1]) / width, (ends[2][2] - ends[1][2]) / width
	-- The other rows lie beside it, see job.rows
	local left, right = math.huge, -math.huge
	for _, vertex in ipairs(source.model.vertices) do left, right = math.min(left, vertex[side]), math.max(right, vertex[side]) end
	local row = (right - left) * scale
	local from, to = -before * row, width + after * row
	local a = {ends[1][1] + sideways * from, ends[1][2] + upwards * from}
	local b = {ends[1][1] + sideways * to, ends[1][2] + upwards * to}
	local forward, other = {0, 0, 0}, {0, 0, 0}
	forward[axis], other[side], other[up] = info.sign, sideways, upwards
	return {a, b, normal = {-upwards, sideways}, width = to - from, material = material, turned = M.dot(M.cross(other, forward), direction) < 0}
end

local makeShape, getRest
Bend.PIECE = PIECE

-- job: startPos, endPos, startM, endM, handleA, handleB, axis, bank, rotation, continuous (see M.solve), scale, exact = the height fits exactly to the end shades (since version 1.6), and
-- rows = {before, after} (optional): how many more of the object lie beside it, in the directions -side and +side
-- source: from Bend.read. Returns the shape for Bend.getPiece: {pieces, length}, or nil and a reason
function Bend.new(job, source)
	local axis, scale = job.axis, job.scale or 1
	local data = {multiplier = 1, half = {}}
	for name, value in pairs(job) do data[name] = value end
	for i = 1, 3 do data.half[i] = source.half[i] * scale end
	local _, reason, info = M.solve(data)
	if not info or not info.track then return nil, reason end

	-- The object as it lies on the track: scaled and turned by the user
	local turn = M.toMatrix(unpack(job.rotation))
	local low, high = math.huge, -math.huge
	local meshes = {}
	local side = info.side
	local before, after = unpack(job.rows or {0, 0})
	local left, right = math.huge, -math.huge -- the sides of the object
	for _, vertex in ipairs(source.model.vertices) do left, right = math.min(left, vertex[side]), math.max(right, vertex[side]) end
	reason = M.checkRows(info, job.rows)
	if reason then return nil, reason end
	local road, withoutRoad
	for i, mesh in ipairs({source.model, source.collision}) do
		local copy = {vertices = {}, triangles = {}}
		if i == 2 then
			road = getRoad(source, turn, info, scale, before, after, low, high)
			withoutRoad = road and {} or mesh.triangles
			local isRoad = {}
			for _, t in ipairs(source.road) do isRoad[t] = true end
			for _, t in ipairs(road and mesh.triangles or {}) do
				if not isRoad[t] then withoutRoad[#withoutRoad + 1] = t end
			end
		end
		for row = -before, after do
			local numbers = {}
			for n, vertex in pairs(mesh.vertices) do
				M.rest()
				local v, place = {unpack(vertex)}, {vertex[1], vertex[2], vertex[3]}
				place[side] = place[side] + row * (right - left)
				v[1], v[2], v[3] = unpack(M.toWorld(turn, M.mul(place, scale)))
				if i == 1 then low, high = math.min(low, v[axis]), math.max(high, v[axis]) end
				numbers[n] = #copy.vertices + 1
				copy.vertices[numbers[n]] = v
			end
			for _, t in ipairs(i == 2 and withoutRoad or mesh.triangles) do
				-- Without the sides where two rows touch, wheels could get stuck there
				local a, b, c = mesh.vertices[t[1]][side], mesh.vertices[t[2]][side], mesh.vertices[t[3]][side]
				local inside = row > -before and math.max(a, b, c) < left + CAP or row < after and math.min(a, b, c) > right - CAP
				if not inside then copy.triangles[#copy.triangles + 1] = {numbers[t[1]], numbers[t[2]], numbers[t[3]], t[4]} end
			end
		end
		meshes[i] = copy
	end

	local shape = makeShape(info, source, axis, meshes, low, high - low)
	shape.road = road
	shape.exact = job.exact and road and true or false
	if shape.exact and shape.pieces == 1 and shape.repeats > 1 and math.abs(getRest(shape, 0) - getRest(shape, shape.length)) > 1e-4 then
		-- One piece can only fit exactly to one of the end shades
		shape.pieces, shape.perPiece = 2, math.ceil(shape.repeats / 2)
	end
	return shape
end

-- Repeat the meshes as often as they fit, and stretch them a little so that they end exactly at the end.
-- repeats: how often, if it is known already. low, size: where they begin and how long they are. The size can be longer than the mesh, then there are gaps
function makeShape(info, source, axis, meshes, low, size, repeats)
	repeats = repeats or math.max(1, floor(info.length / size + 0.5))
	local unitLength = info.length / repeats
	local perPiece = math.max(1, floor(PIECE / unitLength))

	-- Cut it where the curve bends. The sharpest place decides
	local sharpest, before = 0, nil
	for n = 0, 200 do
		local _, m = info.track(info.length * n / 200)
		if before then
			local cosine = (M.dot(m[1], before[1]) + M.dot(m[2], before[2]) + M.dot(m[3], before[3]) - 1) / 2
			sharpest = math.max(sharpest, math.deg(math.acos(math.max(-1, math.min(1, cosine)))) / (info.length / 200))
		end
		before = m
	end
	sharpest = math.max(sharpest, 1e-6)
	local step = math.max(1, math.min(8, MAX_ANGLE / sharpest, math.sqrt(8 * SAG / math.rad(sharpest))))
	local cuts = math.ceil(unitLength / step)
	local places = {}
	for k = 1, cuts - 1 do places[k] = low + size * k / cuts end
	for _, mesh in ipairs(meshes) do cut(mesh, axis, places) end
	return {
		info = info, source = source, axis = axis, low = low, size = size, model = meshes[1], collision = meshes[2],
		repeats = repeats, perPiece = perPiece, unitLength = unitLength, pieces = math.ceil(repeats / perPiece), length = info.length,
	}
end

-- An object on the edge of the track. job: as above, with half (of the shades), and
-- edge = {sideways, upwards, flip, before, after (see M.edge), size, gap, turned (1 = other side to the track), red, green, blue}
-- Or a part of the edge of single objects: knots (see M.path), and
-- edge = {repeats, 1 = something comes before it, 1 = something comes after it, 0, 0, size and so on as above}
function Bend.newEdge(job, source)
	local sideways, upwards, flip, before, after, scale, gap, turned, red, green, blue = unpack(job.edge)
	local path
	if job.knots then
		path = M.path(job.knots)
	else
		local _, reason, info = M.solve(job)
		if not info or not info.track then return nil, reason end
		path = M.edge(info, sideways, upwards, flip, before, after)
	end
	local length = source.size[1]
	local function place(v)
		local x, y = v[1], v[2]
		if turned == 1 then x, y = length - x, -y end
		return x * scale + gap / 2, y * scale, v[3] * scale
	end
	local meshes = {}
	for i, mesh in ipairs({source.model, source.collision}) do
		local copy = {vertices = {}, triangles = mesh.triangles}
		for n, vertex in ipairs(mesh.vertices) do
			local v = {unpack(vertex)}
			v[1], v[2], v[3] = place(vertex)
			-- 254 = a part that keeps its own color. Day and night color of the vertex
			for first = 6, i == 1 and 10 or 0, 4 do
				if v[first + 3] ~= 254 then v[first], v[first + 1], v[first + 2] = v[first] * red / 255, v[first + 1] * green / 255, v[first + 2] * blue / 255 end
				v[first + 3] = 255
			end
			copy.vertices[n] = v
		end
		meshes[i] = copy
	end
	local shape = makeShape(path, source, 1, meshes, 0, length * scale + gap, job.knots and sideways)
	if job.knots then shape.pieces, shape.perPiece, shape.joinLow, shape.joinHigh = 1, sideways, upwards == 1, flip == 1 end
	shape.color = {red, green, blue}
	return shape
end

-- The part of a mesh for the repeats first to last, relative to origin. grid: round the positions to 1/grid m
local function bendMesh(shape, mesh, first, last, origin, grid)
	local info, axis = shape.info, shape.axis
	local up, side = info.up, info.side
	local result = {vertices = {}, triangles = {}}
	for n = first, last do
		local places, used = {}, {}
		local function getVertex(index)
			if used[index] then return used[index] end
			local vertex = mesh.vertices[index]
			local along = (vertex[axis] - shape.low) / shape.size
			if info.sign < 0 then along = 1 - along end
			-- Vertices with the same place on the track share its position and direction
			local key = floor(along * 1e6 + 0.5)
			local place = places[key]
			if not place then
				local pos, m = info.track((n - 1 + key / 1e6) * shape.unitLength)
				place = {M.sub(pos, origin), m[side], m[up]}
				places[key] = place
			end
			local new = {unpack(vertex)}
			for i = 1, 3 do
				new[i] = place[1][i] + place[2][i] * vertex[side] + place[3][i] * vertex[up]
				if grid then new[i] = floor(new[i] * grid + 0.5) / grid end
			end
			result.vertices[#result.vertices + 1] = new
			used[index] = #result.vertices
			return used[index]
		end
		-- The front and back side of the object are only needed at the ends of the track. Inside they would be edges
		-- on which the wheels can get stuck
		local function isInside(triangle)
			local atLow, atHigh = true, true
			for i = 1, 3 do
				local a = mesh.vertices[triangle[i]][axis] - shape.low
				atLow, atHigh = atLow and a < CAP, atHigh and a > shape.size - CAP
			end
			if info.sign < 0 then atLow, atHigh = atHigh, atLow end
			return atLow and (n > 1 or shape.joinLow) or atHigh and (n < shape.repeats or shape.joinHigh)
		end
		for _, triangle in ipairs(mesh.triangles) do
			M.rest()
			if not isInside(triangle) then
				result.triangles[#result.triangles + 1] = {getVertex(triangle[1]), getVertex(triangle[2]), getVertex(triangle[3]), triangle[4]}
			end
		end
	end
	return result
end

local function getNormal(shape, m) return M.add(M.mul(m[shape.info.side], shape.road.normal[1]), M.mul(m[shape.info.up], shape.road.normal[2])) end

-- The point of the grid next to the surface. To the side it may be a bit further away, that is not noticed
local function snapToGrid(shape, origin, pos, m, normal, f)
	local road, side, up = shape.road, shape.info.side, shape.info.up
	local a, b = road[1], road[2]
	local sideways, upwards = a[1] + (b[1] - a[1]) * f, a[2] + (b[2] - a[2]) * f
	local low, rest = {}, {}
	for i = 1, 3 do
		local value = (pos[i] - origin[i] + m[side][i] * sideways + m[up][i] * upwards) * GRID
		low[i] = floor(value)
		rest[i] = value - low[i]
	end
	local best, error, x, y, z = math.huge, nil, nil, nil, nil
	for i = 0, 1 do
		for j = 0, 1 do
			for k = 0, 1 do
				local dx, dy, dz = i - rest[1], j - rest[2], k - rest[3]
				local away = math.abs(dx * normal[1] + dy * normal[2] + dz * normal[3])
				local value = away + 0.02 * (dx * dx + dy * dy + dz * dz)
				if value < best then best, error, x, y, z = value, away, low[1] + i, low[2] + j, low[3] + k end
			end
		end
	end
	return {x / GRID, y / GRID, z / GRID}, error / GRID
end

-- The surface for the wheels between two places of the track. A collision only knows steps of 1/128 m, that alone would
-- be bumps of 4 mm. So the triangles end where the curve goes through points of this grid as exactly as possible
-- Returns a list of rows: {at = place on the track, points from the left to the right side (relative to origin)}
local function getRoadRows(shape, origin, from, to)
	local info, road = shape.info, shape.road
	local side, up = info.side, info.up
	local function snap(...) return snapToGrid(shape, origin, ...) end
	local at, pos, m = from, info.track(from)
	local normal = getNormal(shape, m)
	local rows = {}
	local function addRow(count)
		local row = {at = at}
		for i = 0, count do row[i + 1] = snap(pos, m, normal, i / count) end
		rows[#rows + 1] = row
	end
	while at < to - 1e-6 do
		M.rest()
		-- How much it bends here decides about the length, how much it twists about the triangles side by side
		local _, ahead = info.track(math.min(to, at + 1))
		local aheadNormal = getNormal(shape, ahead)
		local distance = math.min(1, to - at)
		local bend = M.len(M.sub(aheadNormal, normal)) / distance
		local step = math.max(ROAD_STEP, math.min(8, math.sqrt(8 * ROAD_ERROR / 2 / math.max(bend, 1e-6))))
		local across = M.add(M.mul(m[side], road.normal[2]), M.mul(m[up], -road.normal[1]))
		local twist = math.abs(M.dot(aheadNormal, across)) / distance
		local count = math.max(1, math.min(6, math.ceil(twist * step * road.width / 4 / ROAD_ERROR)))
		if not rows[1] then addRow(count) end
		local best, bestAt, bestPos, bestM, bestNormal = math.huge, nil, nil, nil, nil
		if at + step * 1.5 >= to then
			bestAt = to
			bestPos, bestM = info.track(to)
			bestNormal = getNormal(shape, bestM)
		else
			for try = 0, TRIES do
				local place = at + step * (1 - try * 0.7 / TRIES)
				local p, frame = info.track(place)
				local n = getNormal(shape, frame)
				local value = 0
				for i = 0, count do
					local _, error = snap(p, frame, n, i / count)
					value = math.max(value, error)
					if value >= best then break end
				end
				if value < best then best, bestAt, bestPos, bestM, bestNormal = value, place, p, frame, n end
				if value < 0.0003 then break end
			end
		end
		at, pos, m, normal = bestAt, bestPos, bestM, bestNormal
		addRow(count)
	end
	return rows
end

-- Triangles between the rows first to last. move: is added to the points
local function addRoad(shape, mesh, rows, first, last, move)
	local before, old
	for n = first, last do
		M.rest()
		local start, count = #mesh.vertices, #rows[n] - 1
		for _, point in ipairs(rows[n]) do mesh.vertices[#mesh.vertices + 1] = M.add(point, move) end
		-- The two rows can have different numbers of points
		local i, j = before and 0 or count, before and 0 or count
		old = old or count
		while i < old or j < count do
			local a, b, c = before + i + 1, start + j + 1, nil
			if j >= count or i < old and (i + 1) / old <= (j + 1) / count then
				i = i + 1
				c = before + i + 1
			else
				j = j + 1
				c = start + j + 1
			end
			if not shape.road.turned then b, c = c, b end
			mesh.triangles[#mesh.triangles + 1] = {a, b, c, shape.road.material}
		end
		before, old = start, count
	end
end

---------------------------------------------------------------------------------------------------- Writing

local function getBounds(vertices)
	local low, high = {math.huge, math.huge, math.huge}, {-math.huge, -math.huge, -math.huge}
	for _, vertex in ipairs(vertices) do
		for i = 1, 3 do low[i], high[i] = math.min(low[i], vertex[i]), math.max(high[i], vertex[i]) end
	end
	local center = M.mul(M.add(low, high), 0.5)
	return low, high, center, M.len(M.sub(high, center))
end

local function vector(v) return float(v[1]) .. float(v[2]) .. float(v[3]) end

local function writeModel(mesh, parts)
	local vertices, triangles = mesh.vertices, mesh.triangles
	local _, _, center, radius = getBounds(vertices)
	local day, night, uvs, positions, faces, groups = {}, {}, {}, {}, {}, {}
	local function color(v, first) return char(floor(v[first] + 0.5), floor(v[first + 1] + 0.5), floor(v[first + 2] + 0.5), floor(v[first + 3] + 0.5)) end
	for i, v in ipairs(vertices) do
		M.rest()
		day[i], night[i] = color(v, 6), color(v, 10)
		uvs[i], positions[i] = float(v[4]) .. float(v[5]), vector(v)
	end
	for i = 1, parts.materialCount do groups[i] = {} end
	for i, t in ipairs(triangles) do
		M.rest()
		faces[i] = short(t[2] - 1) .. short(t[1] - 1) .. short(t[4]) .. short(t[3] - 1)
		local group = groups[t[4] + 1]
		group[#group + 1] = int(t[1] - 1) .. int(t[2] - 1) .. int(t[3] - 1)
	end
	-- 0x1002E: positions, texture, colors of the vertices, light, 1 set of texture coordinates. Not a triangle strip
	local struct = table.concat({
		int(0x1002E), int(#triangles), int(#vertices), int(1), table.concat(day), table.concat(uvs), table.concat(faces),
		vector(center), float(radius), int(1), int(0), table.concat(positions),
	})
	local split, count = {}, 0
	for i, group in ipairs(groups) do
		if #group > 0 then
			count = count + 1
			split[count] = int(#group * 3) .. int(i - 1) .. table.concat(group)
		end
	end
	local extension = chunk(0x50E, int(0) .. int(count) .. int(#triangles * 3) .. table.concat(split))
		.. chunk(0x253F2F9, int(1) .. table.concat(night)) .. parts.extensions
	local geometry = chunk(0xF, chunk(1, struct) .. parts.materials .. chunk(3, extension))
	local clump = parts.clump
	return chunk(0x10, clump[1].raw .. clump[2].raw .. chunk(0x1A, chunk(1, int(1)) .. geometry) .. clump[4].raw .. chunk(3, ""))
end

-- model: gives the bounds if there is nothing solid
local function writeCollision(mesh, model)
	local low, high, center, radius = getBounds(#mesh.vertices > 0 and mesh.vertices or model.vertices)
	local vertices, faces = {}, {}
	for i, vertex in ipairs(mesh.vertices) do vertices[i] = vector(vertex) end
	for _, t in ipairs(mesh.triangles) do
		M.rest()
		local a, b, c = mesh.vertices[t[1]], mesh.vertices[t[2]], mesh.vertices[t[3]]
		if M.len(M.cross(M.sub(b, a), M.sub(c, a))) > 1e-5 then
			faces[#faces + 1] = int(t[1] - 1) .. int(t[2] - 1) .. int(t[3] - 1) .. char(t[4], 0, 187, 0)
		end
	end
	-- Version 1: name and model, bounds, then the counts and lists of spheres, lines, boxes, vertices and faces
	local body = "amt_smooth" .. ("\0"):rep(12) .. short(0) .. float(radius) .. vector(center) .. vector(low) .. vector(high)
		.. int(0) .. int(0) .. int(0) .. int(#vertices) .. table.concat(vertices) .. int(#faces) .. table.concat(faces)
	return "COLL" .. int(#body) .. body
end

-- How far the surface for the wheels is above a step of the collision at this place
function getRest(shape, at)
	local info, a, b = shape.info, shape.road[1], shape.road[2]
	local pos, m = info.track(at)
	local height = (pos[3] + m[info.side][3] * (a[1] + b[1]) / 2 + m[info.up][3] * (a[2] + b[2]) / 2) * GRID
	return (height - floor(height + 1e-6)) / GRID
end

-- The position of a piece in the map, its rotation is 0
local function getOrigin(shape, index)
	local info = shape.info
	local first = (index - 1) * shape.perPiece
	local middle = info.track((first + math.min(shape.repeats, first + shape.perPiece)) / 2 * shape.unitLength)
	-- Whole meters: then both pieces round the collision in the same way where they meet, and there is no step
	local origin = {floor(middle[1] + 0.5), floor(middle[2] + 0.5), floor(middle[3] + 0.5)}
	if shape.exact then
		-- The height fits to the shade at the start, or for the last piece to the one at the end. Older objects stand in
		-- the maps without this, their place must stay the same
		origin[3] = origin[3] + getRest(shape, index == shape.pieces and index > 1 and info.length or 0)
	end
	return origin
end

-- The surface for the wheels of one piece, from and to = its places on the track
local function addPieceRoad(shape, mesh, index, from, to, origin)
	-- All pieces share one list of rows, so they fit together exactly
	local base = getOrigin(shape, 1)
	shape.rows = shape.rows or getRoadRows(shape, base, 0, shape.length)
	local rows, move = shape.rows, M.sub(base, origin)
	local rest = (move[3] + 0.5) % 1 - 0.5
	if math.abs(rest) < 1e-6 then
		local first, last = 1, #rows
		while rows[first].at < from - 1e-6 do first = first + 1 end
		for n = #rows, first, -1 do
			if rows[n].at >= to - 1e-6 then last = n end
		end
		if index == 1 then first = 1 end
		return addRoad(shape, mesh, rows, first, last, move)
	end
	-- The last piece has other steps in its height. It begins a bit earlier, at a place where it is exact
	local best, bestAt = math.huge, from
	for try = 0, 40 do
		local place = from - 0.03 - try * 0.07
		if place <= 0 then break end
		local pos, m = shape.info.track(place)
		local normal = getNormal(shape, m)
		local value = 0
		for side = 0, 1 do value = math.max(value, (select(2, snapToGrid(shape, origin, pos, m, normal, side)))) end
		if value < best then best, bestAt = value, place end
		if value < 0.0002 then break end
	end
	rows = getRoadRows(shape, origin, bestAt, to)
	addRoad(shape, mesh, rows, 1, #rows, {0, 0, 0})
end

-- Piece number index of the track. Returns its position in the map (its rotation is 0), the DFF and the COL
function Bend.getPiece(shape, index)
	local first = (index - 1) * shape.perPiece + 1
	local last = math.min(shape.repeats, first + shape.perPiece - 1)
	local origin = getOrigin(shape, index)
	return origin, function()
		local model = bendMesh(shape, shape.model, first, last, origin)
		local collision = bendMesh(shape, shape.collision, first, last, origin, GRID)
		if shape.road then addPieceRoad(shape, collision, index, (first - 1) * shape.unitLength, last * shape.unitLength, origin) end
		return writeModel(model, shape.source.parts), writeCollision(collision, model)
	end
end
