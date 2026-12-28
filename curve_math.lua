-- Pure math of the curve tool (no MTA functions), so it can be tested outside the game.
-- Matrices are 3 rows: the X (right), Y (forward) and Z (up) axis of an object in the world.
CurveMath = {}
local M = CurveMath
local SAMPLES = 200
M.MAX_OBJECTS = 500

local function add(a, b) return {a[1] + b[1], a[2] + b[2], a[3] + b[3]} end
local function sub(a, b) return {a[1] - b[1], a[2] - b[2], a[3] - b[3]} end
local function mul(a, s) return {a[1] * s, a[2] * s, a[3] * s} end
local function dot(a, b) return a[1] * b[1] + a[2] * b[2] + a[3] * b[3] end
local function cross(a, b) return {a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1]} end
local function len(a) return math.sqrt(dot(a, a)) end
local function unit(a)
	local l = len(a)
	return l > 1e-9 and mul(a, 1 / l) or nil
end
local function clamp(v, low, high) return math.max(low, math.min(high, v)) end
M.add, M.sub, M.mul, M.dot, M.cross, M.len, M.unit = add, sub, mul, dot, cross, len, unit

-- Rotate v around the unit vector axis
local function rotateAround(v, axis, angle)
	local c, s = math.cos(angle), math.sin(angle)
	return add(add(mul(v, c), mul(cross(axis, v), s)), mul(axis, dot(axis, v) * (1 - c)))
end
M.rotateAround = rotateAround

-- MTA object rotation (ZXY, degrees) <-> matrix
function M.toMatrix(rx, ry, rz)
	rx, ry, rz = math.rad(rx), math.rad(ry), math.rad(rz)
	local sx, cx, sy, cy, sz, cz = math.sin(rx), math.cos(rx), math.sin(ry), math.cos(ry), math.sin(rz), math.cos(rz)
	return {
		{cz * cy - sz * sx * sy, cy * sz + cz * sx * sy, -cx * sy},
		{-cx * sz, cz * cx, sx},
		{cz * sy + cy * sz * sx, sz * sy - cz * cy * sx, cx * cy},
	}
end

function M.toRotation(m)
	local rx = math.asin(clamp(m[2][3], -1, 1))
	if math.abs(m[2][3]) > 0.999999 then
		-- Straight up or down: Y and Z turn around the same axis, so put everything into Z
		return math.deg(rx), 0, math.deg(math.atan2(m[1][2], m[1][1])) % 360
	end
	return math.deg(rx), math.deg(math.atan2(-m[1][3], m[3][3])), math.deg(math.atan2(-m[2][1], m[2][2])) % 360
end

-- World vector <-> vector relative to an object
function M.toLocal(m, v) return {dot(m[1], v), dot(m[2], v), dot(m[3], v)} end
function M.toWorld(m, v) return add(add(mul(m[1], v[1]), mul(m[2], v[2])), mul(m[3], v[3])) end

-- first = rotation inside the object, second = the object
local function combine(first, second)
	return {M.toWorld(second, first[1]), M.toWorld(second, first[2]), M.toWorld(second, first[3])}
end
M.combine = combine

-- Which side of the shades points along the track: 1 = X, 2 = Y, 3 = Z
-- leave = direction in which the track arrives at the start shade, if there is one already
function M.findAxis(startM, endM, chord, half, leave)
	local direction = unit(chord) or {1, 0, 0}
	local longest = math.max(half[1], half[2], half[3])
	local best, bestScore = 1, -1
	for axis = 1, 3 do
		-- In a 90 degree turn both sides fit equally well, then the long side wins
		local score = (leave and 2 * math.abs(dot(startM[axis], leave)) or math.abs(dot(startM[axis], direction))) + math.abs(dot(endM[axis], direction)) + 0.15 * half[axis] / longest
		if score > bestScore then best, bestScore = axis, score end
	end
	return best
end

-- Handles that leave the start shade and reach the end shade in line with them, close to a circular arc.
function M.defaultHandles(startM, endM, chord, axis, leave)
	local distance = len(chord)
	local a, b = startM[axis], endM[axis]
	if leave then a = leave elseif dot(a, chord) < 0 then a = mul(a, -1) end
	local d = dot(b, chord)
	if math.abs(d) < 0.01 * distance then
		if dot(b, a) > 0 then b = mul(b, -1) end -- U-turn
	elseif d < 0 then
		b = mul(b, -1)
	end
	local angle = math.acos(clamp(dot(a, b), -1, 1))
	local size = distance / 3
	if angle > 0.01 then size = distance * (4 / 3) * math.tan(angle / 4) / (2 * math.sin(angle / 2)) end
	return mul(a, size), mul(b, -size)
end

function M.point(p, t)
	local u = 1 - t
	local a, b, c, d = u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t
	return {
		a * p[1][1] + b * p[2][1] + c * p[3][1] + d * p[4][1],
		a * p[1][2] + b * p[2][2] + c * p[3][2] + d * p[4][2],
		a * p[1][3] + b * p[2][3] + c * p[3][3] + d * p[4][3],
	}
end

local function velocity(p, t)
	local u = 1 - t
	return add(add(mul(sub(p[2], p[1]), 3 * u * u), mul(sub(p[3], p[2]), 6 * u * t)), mul(sub(p[4], p[3]), 3 * t * t))
end

local function acceleration(p, t)
	return add(mul(add(sub(p[3], mul(p[2], 2)), p[1]), 6 * (1 - t)), mul(add(sub(p[4], mul(p[3], 2)), p[2]), 6 * t))
end

local function tangent(p, t)
	local v = velocity(p, t)
	if len(v) > 1e-4 then return unit(v) end
	-- A handle of length 0: look a little to both sides
	return unit(sub(M.point(p, math.min(1, t + 0.01)), M.point(p, math.max(0, t - 0.01))))
end

-- The part of v that is at a right angle to direction
local function flatten(v, direction) return unit(sub(v, mul(direction, dot(v, direction)))) end

-- The axes around which the X, Y and Z value of a rotation turn the shade. As in MTA: first Z, then X, then Y
function M.getTurnAxes(frame)
	return {
		M.toWorld(frame.base, M.toMatrix(0, 0, frame.z)[1]),
		M.toWorld(frame.base, M.toMatrix(frame.x, 0, frame.z)[2]),
		frame.base[3],
	}
end

-- data: startPos, endPos, startM, endM, handleA, handleB (world, relative to start/end), half (half size of the
-- shade), axis, multiplier, bank (degrees to the inside in the sharpest part of the bend), rotation {x,y,z} (all shades), continuous {x,y,z} (grows up to the end shade)
-- Returns the shades between start and end, and info; nil and a reason if that is not possible.
function M.solve(data)
	local axis = data.axis
	local up = axis == 3 and 1 or 3
	local side = 6 - axis - up
	local p = {data.startPos, add(data.startPos, data.handleA), add(data.endPos, data.handleB), data.endPos}
	if len(sub(p[4], p[1])) < 0.1 then return nil, "Start and end are in the same place." end

	-- Walk along the curve and carry the up direction with it, without any twist of its own
	local samples = {}
	local length = 0
	local direction
	for n = 0, SAMPLES do
		local t = n / SAMPLES
		local sample = {t = t, pos = M.point(p, t)}
		sample.dir = tangent(p, t) or direction or unit(sub(p[4], p[1]))
		if n == 0 then
			sample.up = flatten(data.startM[up], sample.dir) or flatten(data.startM[side], sample.dir)
		else
			local last = samples[n]
			length = length + len(sub(sample.pos, last.pos))
			local around = cross(last.dir, sample.dir)
			local sine = len(around)
			local carried = last.up
			if sine > 1e-9 then
				carried = rotateAround(last.up, mul(around, 1 / sine), math.atan2(sine, dot(last.dir, sample.dir)))
			end
			sample.up = flatten(carried, sample.dir) or last.up
		end
		sample.at = length
		direction = sample.dir
		samples[n + 1] = sample
	end

	-- What is missing to the tilt of the end shade is spread over the whole curve
	local last = samples[#samples]
	local wanted = flatten(data.endM[up], last.dir) or flatten(data.endM[side], last.dir)
	local twist = math.atan2(dot(cross(last.up, wanted), last.dir), dot(last.up, wanted))
	local sign = dot(data.startM[axis], samples[1].dir) < 0 and -1 or 1

	local function getUp(dir, upwards, at)
		local x = at / length
		return rotateAround(upwards, dir, twist * x * x * (3 - 2 * x))
	end

	-- Lean into the bend. Slowly in and out, because the start and end shade keep their own tilt
	local sharpest = 0
	for _, sample in ipairs(samples) do
		local v, a = velocity(p, sample.t), acceleration(p, sample.t)
		local right = cross(sample.dir, getUp(sample.dir, sample.up, sample.at))
		sample.bank = dot(a, right) / math.max(dot(v, v), 1e-3)
		sharpest = math.max(sharpest, math.abs(sample.bank))
	end
	for _, sample in ipairs(samples) do
		local x = sample.at / length
		local fade = clamp(math.min(x, 1 - x) / 0.3, 0, 1)
		sample.bank = sharpest > 1e-4 and math.rad(data.bank or 0) * sample.bank / sharpest * fade * fade * (3 - 2 * fade) or 0
	end

	-- The shade without the rotation of the user
	local function frame(dir, upwards, at, bank)
		upwards = rotateAround(getUp(dir, upwards, at), dir, bank)
		local m = {}
		m[axis] = mul(dir, sign)
		m[up] = upwards
		m[side] = axis == 1 and cross(m[up], m[axis]) or cross(m[axis], m[up])
		return m
	end

	-- How many shades per meter are needed so that there is no gap, not even on the outside of a bend.
	-- The rotation of the user does not count, otherwise the number would jump while turning the shades
	local half = data.half
	local function density(sample, before)
		local x = sample.at / length
		local m = frame(sample.dir, sample.up, sample.at, sample.bank)
		local reach = half[axis] -- from the middle of the shade to its edge along the track
		local v, a = velocity(p, sample.t), acceleration(p, sample.t)
		local speed = len(v)
		local result = 1 / (2 * reach)
		if speed > 1e-3 then
			local bend = mul(sub(a, mul(sample.dir, dot(a, sample.dir))), 1 / (speed * speed))
			local k = len(bend)
			if k > 1e-6 then
				local out = 0 -- from the middle of the shade to its outer edge
				for i = 1, 3 do out = out + math.abs(dot(m[i], bend)) / k * half[i] end
				result = k / (2 * math.atan(reach * k / (1 + out * k)))
			end
		end
		local roll = math.abs(twist) * 6 * x * (1 - x) / length
		if before and sample.at > before.at then roll = roll + math.abs(sample.bank - before.bank) / (sample.at - before.at) end
		local width = math.max(half[side], half[up])
		return result * math.sqrt(1 + (roll * width) ^ 2)
	end

	local need, before = 0, density(samples[1])
	samples[1].need = 0
	for n = 2, #samples do
		local now = density(samples[n], samples[n - 1])
		need = need + (before + now) / 2 * (samples[n].at - samples[n - 1].at)
		samples[n].need = need
		before = now
	end

	local automatic = math.max(1, math.ceil(need - 0.01))
	local steps = math.max(1, math.floor(automatic * data.multiplier + 0.5))
	local info = {length = length, automatic = automatic - 1, count = steps - 1, points = p, samples = samples, frames = {}}
	if info.count > M.MAX_OBJECTS then return nil, "Too many shades: " .. info.count .. " (limit " .. M.MAX_OBJECTS .. ").", info end

	-- The place between sample n - 1 and sample n
	local function locate(n, f)
		local a, b = samples[n - 1], samples[n]
		local t = a.t + (b.t - a.t) * f
		local dir = tangent(p, t) or a.dir
		local upwards = flatten(add(mul(a.up, 1 - f), mul(b.up, f)), dir) or a.up
		return M.point(p, t), frame(dir, upwards, a.at + (b.at - a.at) * f, a.bank + (b.bank - a.bank) * f), dir, (a.need + (b.need - a.need) * f) / need
	end

	-- For M.along: position and axes of the track after that many meters
	info.axis, info.up, info.side, info.sign = axis, up, side, sign
	function info.track(at)
		local inside = clamp(at, 0, length)
		local n = clamp(math.floor(inside / length * SAMPLES) + 2, 2, #samples)
		while n > 2 and samples[n - 1].at > inside do n = n - 1 end
		while n < #samples and samples[n].at < inside do n = n + 1 end
		local a, b = samples[n - 1], samples[n]
		local pos, base, dir, progress = locate(n, b.at > a.at and (inside - a.at) / (b.at - a.at) or 0)
		local c = data.continuous
		return add(pos, mul(dir, at - inside)), combine(M.toMatrix(c[1] * progress, c[2] * progress, c[3] * progress), base)
	end

	local shades = {}
	local n = 2
	for k = 1, steps - 1 do
		local target = need * k / steps
		while n < #samples and samples[n].need < target do n = n + 1 end
		local a, b = samples[n - 1], samples[n]
		local pos, base = locate(n, b.need > a.need and (target - a.need) / (b.need - a.need) or 0)
		local r, c, progress = data.rotation, data.continuous, k / steps
		local x, y, z = r[1] + c[1] * progress, r[2] + c[2] * progress, r[3] + c[3] * progress
		local rx, ry, rz = M.toRotation(combine(M.toMatrix(x, y, z), base))
		info.frames[k] = {pos = pos, base = base, x = x, y = y, z = z, progress = progress}
		shades[k] = {pos[1], pos[2], pos[3], rx, ry, rz}
	end
	return shades, nil, info
end

-- Repeat an object that stands beside the start shade up to the end of the curve.
-- info: from M.solve. data: pos, m (the object), half, distance (0 = close together), both (sides), turn (the ones
-- on the other side look to the middle as well)
function M.along(info, data)
	local axis, up, side = info.axis, info.up, info.side
	local startPos, startM = info.track(0)
	local offset = M.toLocal(startM, sub(data.pos, startPos))
	local shift = offset[axis] * info.sign -- how far along the track the first one is
	if shift >= info.length then return nil, "The object is behind the end shade." end
	offset[axis] = 0
	local turned = {}
	for i = 1, 3 do turned[i] = M.toLocal(startM, data.m[i]) end

	local list = {}
	local function place(offset, turned, first)
		local size, across = 0, 0
		for i = 1, 3 do
			size = size + math.abs(turned[i][axis]) * data.half[i] * 2
			across = across + math.abs(turned[i][side]) * data.half[i]
		end
		-- Measure the way at the side of the track, not in its middle. Close together means that there must
		-- be no gap at either edge of the objects
		local close = data.distance <= 0
		local edges = close and {0, -across, across} or {0}
		local ways, before = {[0] = 0}, nil
		local steps = 400
		for n = 0, steps do
			local pos, m = info.track(shift + (info.length - shift) * n / steps)
			local points, way = {}, 0
			for i, edge in ipairs(edges) do
				local o = {offset[1], offset[2], offset[3]}
				o[side] = o[side] + edge
				points[i] = add(pos, M.toWorld(m, o))
				if before then way = math.max(way, len(sub(points[i], before[i]))) end
			end
			if before then ways[n] = ways[n - 1] + way end
			before = points
		end
		local total = ways[steps]
		local count = close and math.max(1, math.ceil(total / math.max(size, 0.5) - 0.01)) or math.floor(total / data.distance + 1e-6)
		if #list + count > M.MAX_OBJECTS then return false end
		local distance = close and total / count or data.distance
		local n = 1
		for k = first, count do
			local target = k * distance
			while n < steps and ways[n] < target do n = n + 1 end
			local f = ways[n] > ways[n - 1] and clamp((target - ways[n - 1]) / (ways[n] - ways[n - 1]), 0, 1) or 0
			local pos, m = info.track(shift + (info.length - shift) * (n - 1 + f) / steps)
			pos = add(pos, M.toWorld(m, offset))
			list[#list + 1] = {pos[1], pos[2], pos[3], M.toRotation(combine(turned, m))}
		end
		return true
	end

	local fits = place(offset, turned, 1)
	if fits and data.both and math.abs(offset[side]) > 0.1 then
		offset[side] = -offset[side]
		if data.turn then
			for i = 1, 3 do turned[i][axis], turned[i][side] = -turned[i][axis], -turned[i][side] end
		end
		fits = place(offset, turned, 0)
	end
	if not fits then return nil, "Too many objects (limit " .. M.MAX_OBJECTS .. ")." end
	return list
end
