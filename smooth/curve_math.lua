-- Pure math of the curve tool (no MTA functions), so it can be tested outside the game.
-- Matrices are 3 rows: the X (right), Y (forward) and Z (up) axis of an object in the world.
CurveMath = {}
local M = CurveMath
local SAMPLES = 200
M.MAX_OBJECTS = 500
M.STRAIGHT = 0.7 -- cosine between a handle and the shade, up to this a soft end goes straight out of the shade

-- Long calculations call this again and again, so that they can be spread over several frames (see Smooth.continue)
function M.rest() end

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

function M.inverse(m)
	return {{m[1][1], m[2][1], m[3][1]}, {m[1][2], m[2][2], m[3][2]}, {m[1][3], m[2][3], m[3][3]}}
end

-- Turn an object around its own X axis, then around its own Y axis, then around its own Z axis (degrees)
function M.addRotation(m, x, y, z)
	if x ~= 0 then m = combine(M.toMatrix(x, 0, 0), m) end
	if y ~= 0 then m = combine(M.toMatrix(0, y, 0), m) end
	if z ~= 0 then m = combine(M.toMatrix(0, 0, z), m) end
	return m
end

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

local function bezier(p, t)
	local u = 1 - t
	local a, b, c, d = u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t
	return {
		a * p[1][1] + b * p[2][1] + c * p[3][1] + d * p[4][1],
		a * p[1][2] + b * p[2][2] + c * p[3][2] + d * p[4][2],
		a * p[1][3] + b * p[2][3] + c * p[3][3] + d * p[4][3],
	}
end

local function bezierVelocity(p, t)
	local u = 1 - t
	return add(add(mul(sub(p[2], p[1]), 3 * u * u), mul(sub(p[3], p[2]), 6 * u * t)), mul(sub(p[4], p[3]), 3 * t * t))
end

local function bezierAcceleration(p, t)
	return add(mul(add(sub(p[3], mul(p[2], 2)), p[1]), 6 * (1 - t)), mul(add(sub(p[4], mul(p[3], 2)), p[2]), 6 * t))
end

-- Soft ends: the curve leaves the end shades exactly in their direction, and the bend grows from nothing. The usual curve
-- has its full bend at once, and a corner if a handle does not point along the shade. axisA, axisB: directions of the
-- lines at both ends, strength: 0 to 1. The middle of the curve stays where it is.
-- Returns the factors of a polynomial: place = c[1] + c[2] * t + c[3] * t^2 ...
local BINOMIAL = {{1}, {1, 1}, {1, 2, 1}, {1, 3, 3, 1}, {1, 4, 6, 4, 1}, {1, 5, 10, 10, 5, 1}, {1, 6, 15, 20, 15, 6, 1}}
local function getSoft(p, axisA, axisB, strength)
	local function mix(a, b, f) return add(mul(a, 1 - f), mul(b, f)) end
	local sizeA, sizeB = len(sub(p[2], p[1])), len(sub(p[3], p[4]))
	-- As a curve with 6 points. The bend at an end is 0 if its first 3 points are on a line
	local q = {
		p[1], add(p[1], mul(axisA, 0.6 * sizeA)),
		mix(add(add(mul(p[1], 0.1), mul(p[2], 0.6)), mul(p[3], 0.3)), add(p[1], mul(axisA, 0.9 * sizeA)), strength),
		mix(add(add(mul(p[4], 0.1), mul(p[3], 0.6)), mul(p[2], 0.3)), add(p[4], mul(axisB, 0.9 * sizeB)), strength),
		add(p[4], mul(axisB, 0.6 * sizeB)), p[4],
	}
	-- The same with 7 points, the one in the middle moves the middle of the curve back to its place
	local points, middle = {q[1]}, {0, 0, 0}
	for i = 2, 6 do points[i] = mix(q[i], q[i - 1], (i - 1) / 6) end
	points[7] = q[6]
	for i = 1, 6 do middle = add(middle, mul(q[i], BINOMIAL[6][i] / 32)) end
	points[4] = add(points[4], mul(sub(bezier(p, 0.5), middle), 3.2))
	local factors = {}
	for k = 1, 7 do
		local sum = {0, 0, 0}
		for i = 1, k do sum = add(sum, mul(points[i], BINOMIAL[k][i] * ((k - i) % 2 == 0 and 1 or -1))) end
		factors[k] = mul(sum, BINOMIAL[7][k])
	end
	return factors
end

-- The value of the polynomial or of its first or second derivative
local function getValue(c, t, derivative)
	local x, y, z = 0, 0, 0
	for k = 7, derivative + 1, -1 do
		local f = derivative == 0 and 1 or derivative == 1 and k - 1 or (k - 1) * (k - 2)
		x, y, z = x * t + c[k][1] * f, y * t + c[k][2] * f, z * t + c[k][3] * f
	end
	return {x, y, z}
end

function M.point(p, t) return p.soft and getValue(p.soft, t, 0) or bezier(p, t) end

local function velocity(p, t) return p.soft and getValue(p.soft, t, 1) or bezierVelocity(p, t) end

M.velocity = velocity

local function acceleration(p, t) return p.soft and getValue(p.soft, t, 2) or bezierAcceleration(p, t) end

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
-- shade), soft (optional, percent: how gently the ends begin), fixed (optional: the ends always fit to the end shades), axis, multiplier, bank (degrees to the inside in the sharpest part of the bend), rotation {x,y,z} (all shades), continuous {x,y,z} (grows up to the end shade)
-- Returns the shades between start and end, and info; nil and a reason if that is not possible.
function M.solve(data)
	local axis = data.axis
	local up = axis == 3 and 1 or 3
	local side = 6 - axis - up
	local p = {data.startPos, add(data.startPos, data.handleA), add(data.endPos, data.handleB), data.endPos}
	if len(sub(p[4], p[1])) < 0.1 then return nil, "Start and end are in the same place." end
	if (data.soft or 0) > 0 or data.fixed then
		-- A handle that points far to the side is meant like that, then the curve leaves the shade in this direction
		local function getDirection(m, handle)
			local direction = unit(handle)
			local cosine = direction and dot(m[axis], direction) or 1
			return not data.fixed and math.abs(cosine) < M.STRAIGHT and direction or mul(m[axis], cosine >= 0 and 1 or -1)
		end
		p.soft = getSoft(p, getDirection(data.startM, data.handleA), getDirection(data.endM, data.handleB), math.min(data.soft or 0, 100) / 100)
	end

	-- Walk along the curve and carry the up direction with it, without any twist of its own
	local samples = {}
	local length = 0
	local direction
	for n = 0, SAMPLES do
		M.rest()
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
	-- More rows of single shades: the outer one needs the most. The rows of a smooth object are made in Bend.new
	local rows = data.single and data.rows or {0, 0}
	local outer = 1 + 2 * math.max(rows[1], rows[2])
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
				for i = 1, 3 do out = out + math.abs(dot(m[i], bend)) / k * half[i] * (i == side and outer or 1) end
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
		M.rest()
		local now = density(samples[n], samples[n - 1])
		need = need + (before + now) / 2 * (samples[n].at - samples[n - 1].at)
		samples[n].need = need
		before = now
	end

	local automatic = math.max(1, math.ceil(need - 0.01))
	local steps = math.max(1, math.floor(automatic * data.multiplier + 0.5))
	local info = {length = length, automatic = automatic - 1, count = steps - 1, points = p, samples = samples, frames = {}}
	local total = info.count * (1 + rows[1] + rows[2])
	if total > M.MAX_OBJECTS then return nil, "Too many shades: " .. total .. " (limit " .. M.MAX_OBJECTS .. ").", info end

	-- The place between sample n - 1 and sample n
	local function locate(n, f)
		local a, b = samples[n - 1], samples[n]
		local t = a.t + (b.t - a.t) * f
		local dir = tangent(p, t) or a.dir
		local upwards = flatten(add(mul(a.up, 1 - f), mul(b.up, f)), dir) or a.up
		return M.point(p, t), frame(dir, upwards, a.at + (b.at - a.at) * f, a.bank + (b.bank - a.bank) * f), dir, (a.need + (b.need - a.need) * f) / need
	end

	-- For M.along: position and axes of the track after that many meters
	info.axis, info.up, info.side, info.sign, info.half, info.rotation = axis, up, side, sign, data.half, data.rotation
	info.rows = data.rows -- see Bend.new
	-- With data.fixed the rotation of the user is 0 at both ends, so that the track fits to the end shades. Only full turns stay
	local turned = M.toMatrix(unpack(data.rotation))
	local back = M.inverse(turned)
	local function getTurn(at, progress)
		local r, c = data.rotation, data.continuous
		if not data.fixed then return M.toMatrix(c[1] * progress, c[2] * progress, c[3] * progress) end
		local x = clamp(at / length, 0, 1)
		local first, last = clamp(x / 0.3, 0, 1), clamp((1 - x) / 0.3, 0, 1)
		first, last = first * first * (3 - 2 * first), last * last * (3 - 2 * last)
		local angles = {}
		for i = 1, 3 do
			local rest = c[i] - 360 * math.floor(c[i] / 360 + 0.5)
			angles[i] = c[i] * progress - rest * (1 - last)
		end
		local now = M.toMatrix(r[1] * first * last, r[2] * first * last, r[3] * first * last)
		return combine(back, combine(now, M.toMatrix(unpack(angles)))) -- the rotation itself is in the objects already
	end
	function info.track(at)
		local inside = clamp(at, 0, length)
		local n = clamp(math.floor(inside / length * SAMPLES) + 2, 2, #samples)
		while n > 2 and samples[n - 1].at > inside do n = n - 1 end
		while n < #samples and samples[n].at < inside do n = n + 1 end
		local a, b = samples[n - 1], samples[n]
		local pos, base, dir, progress = locate(n, b.at > a.at and (inside - a.at) / (b.at - a.at) or 0)
		return add(pos, mul(dir, at - inside)), combine(getTurn(inside, progress), base)
	end

	local reason = data.single and M.checkRows(info, rows)
	if reason then return nil, reason, info end
	local shades = {}
	local n = 2
	for k = 1, steps - 1 do
		local target = need * k / steps
		while n < #samples and samples[n].need < target do n = n + 1 end
		local a, b = samples[n - 1], samples[n]
		local pos, base = locate(n, b.need > a.need and (target - a.need) / (b.need - a.need) or 0)
		local r, c, progress = data.rotation, data.continuous, k / steps
		local x, y, z = r[1] + c[1] * progress, r[2] + c[2] * progress, r[3] + c[3] * progress
		local m = combine(M.toMatrix(x, y, z), base)
		local rx, ry, rz = M.toRotation(m)
		info.frames[k] = {pos = pos, base = base, x = x, y = y, z = z, progress = progress}
		shades[k] = {pos[1], pos[2], pos[3], rx, ry, rz}
		-- The other rows come after the first one
		local place = k
		for row = -rows[1], rows[2] do
			if row ~= 0 then
				place = place + steps - 1
				local other = add(pos, mul(m[side], row * 2 * half[side]))
				shades[place] = {other[1], other[2], other[3], rx, ry, rz}
			end
		end
	end
	return shades, nil, info
end

-- Repeat an object that stands beside the start shade up to the end of the curve.
-- info: from M.solve. data: pos, m (the object), half, distance (0 = close together), both (sides), turn (the ones
-- on the other side look to the middle as well), first (0 = one in the place of the object itself, 1 = not),
-- fixed (optional): do not fill the way up to the end, but keep this distance and count.
-- Returns the objects, nil, and what is needed for fixed: {close, {distance, count}, {the same for the other side},
-- across = from this side to the other one}
function M.along(info, data)
	local axis, up, side = info.axis, info.up, info.side
	local startPos, startM = info.track(0)
	local offset = M.toLocal(startM, sub(data.pos, startPos))
	local shift = offset[axis] * info.sign -- how far along the track the first one is
	local fixed = data.fixed
	if not fixed and shift >= info.length then return nil, "The object is behind the end shade." end
	offset[axis] = 0
	local turned = {}
	for i = 1, 3 do turned[i] = M.toLocal(startM, data.m[i]) end
	local close = data.distance <= 0
	if fixed then close = fixed.close end

	local list, used = {}, {close = close}
	local places -- how far along the track the objects of the first side are
	local function place(offset, turned, first)
		local own = fixed and (fixed[#used + 1] or fixed[1])
		local size, across = 0, 0
		for i = 1, 3 do
			size = size + math.abs(turned[i][axis]) * data.half[i] * 2
			across = across + math.abs(turned[i][side]) * data.half[i]
		end
		-- Measure the way at the side of the track, not in its middle. Close together means that there must
		-- be no gap at either edge of the objects
		local edges = close and {0, -across, across} or {0}
		-- A fixed group can reach beyond the end shade, the track goes on straight there
		local reach = info.length - shift
		local steps = 400
		local step = reach / steps
		if own then
			if #list + own.count > M.MAX_OBJECTS then return false end
			steps = math.huge
			if step <= 0 then step = own.distance / 4 end
		end
		local ways, before = {[0] = 0}, nil
		local n = 0
		while n <= steps do
			local pos, m = info.track(shift + step * n)
			local points, way = {}, 0
			for i, edge in ipairs(edges) do
				local o = {offset[1], offset[2], offset[3]}
				o[side] = o[side] + edge
				points[i] = add(pos, M.toWorld(m, o))
				if before then way = math.max(way, len(sub(points[i], before[i]))) end
			end
			if before then ways[n] = ways[n - 1] + way end
			before = points
			if own and (ways[n] > own.distance * own.count or n > 20000) then steps = n end
			n = n + 1
		end
		local total = ways[steps]
		local count = close and math.max(1, math.ceil(total / math.max(size, 0.5) - 0.01)) or math.floor(total / math.max(data.distance, 0.1) + 1e-6)
		local distance = close and total / count or data.distance
		if own then count, distance = own.count, own.distance end
		if #list + count > M.MAX_OBJECTS then return false end
		used[#used + 1] = {distance = distance, count = count}
		n = 1
		-- With a distance the objects of both sides stand opposite each other
		local opposite = not close and places
		if not opposite then places = {} end
		for k = opposite and first or 0, opposite and #opposite or count do
			local target = k * distance
			while n < steps and ways[n] < target do n = n + 1 end
			local f = ways[n] > ways[n - 1] and clamp((target - ways[n - 1]) / (ways[n] - ways[n - 1]), 0, 1) or 0
			local at = opposite and opposite[k] or shift + step * (n - 1 + f)
			places[k] = at
			local pos, m = info.track(at)
			pos = add(pos, M.toWorld(m, offset))
			if k >= first then list[#list + 1] = {pos[1], pos[2], pos[3], M.toRotation(combine(turned, m))} end
		end
		return true
	end

	local fits = place(offset, turned, data.first or 1)
	local across = fixed and fixed.across or -2 * offset[side]
	if fits and data.both and math.abs(across) > 0.2 then
		used.across = across
		offset[side] = offset[side] + across
		if data.turn then
			for i = 1, 3 do turned[i][axis], turned[i][side] = -turned[i][axis], -turned[i][side] end
		end
		fits = place(offset, turned, 0)
	end
	if not fits then return nil, "Too many objects (limit " .. M.MAX_OBJECTS .. ")." end
	return list, nil, used
end

-- 1 if the right side of the track (seen in driving direction) is in the direction +side of the shades, -1 for -side
-- job: see M.solve
function M.getRight(job)
	local up = job.axis == 3 and 1 or 3
	local side = 6 - job.axis - up
	local dir = unit(job.handleA) or job.startM[job.axis]
	if job.fixed then dir = mul(job.startM[job.axis], dot(dir, job.startM[job.axis]) >= 0 and 1 or -1) end
	local upwards = job.startM[up]
	local across = M.toWorld(job.startM, M.toMatrix(unpack(job.rotation))[side])
	return dot(cross(dir, mul(upwards, upwards[3] < 0 and -1 or 1)), across) > 0 and 1 or -1
end

-- Whether more rows (see Bend.new) are possible beside the track. Returns the reason if not
function M.checkRows(info, rows)
	if not rows or rows[1] == 0 and rows[2] == 0 then return end
	local across = M.toMatrix(unpack(info.rotation))[info.side]
	if math.abs(across[info.axis]) > 0.2 then return "More rows are not possible while the shades are turned this far." end
	-- In a tight bend the inner edge would go backwards
	for i, sign in ipairs({-1, 1}) do
		local offset = mul(across, sign * info.half[info.side] * (1 + 2 * rows[i]))
		local before
		for n = 0, 100 do
			local pos, m = info.track(info.length * n / 100)
			local point = add(pos, M.toWorld(m, offset))
			if rows[i] > 0 and before and dot(sub(point, before), m[info.axis]) * info.sign <= 0 then
				return "The bend is too tight for so many rows on this side."
			end
			before = point
		end
	end
end

-- Where the edge of the track is. side: 1 = right, -1 = left (seen in driving direction).
-- Returns how far it is from the middle of the track (sideways, up), and 1 or -1 for the direction that is up
function M.getEdge(info, side, inwards, height)
	local _, m = info.track(0)
	local flip = info.flip or m[info.up][3] < 0 and -1 or 1
	local right = dot(cross(mul(m[info.axis], info.sign), mul(m[info.up], flip)), m[info.side]) > 0 and 1 or -1
	local offset = {0, 0, 0}
	local rows = info.rows and info.rows[side * right < 0 and 1 or 2] or 0
	offset[info.side] = (info.half[info.side] * (1 + 2 * rows) - inwards) * side * right
	offset[info.up] = (info.half[info.up] + height) * flip
	offset = M.toWorld(M.toMatrix(unpack(info.rotation)), offset)
	return offset[info.side], offset[info.up], flip
end

-- A path through points {pos, up, dir, across (optional, given back as it is)}, it can be used like the result of M.solve. The way is measured on this path
local function follow(points)
	local ways = {0}
	for n = 2, #points do ways[n] = ways[n - 1] + len(sub(points[n].pos, points[n - 1].pos)) end
	local path = {length = ways[#ways], axis = 1, side = 2, up = 3, sign = 1}
	function path.track(at)
		local low, high = 2, #points
		while low < high do
			local middle = math.floor((low + high) / 2)
			if ways[middle] < at then low = middle + 1 else high = middle end
		end
		local a, b = points[low - 1], points[low]
		local f = ways[low] > ways[low - 1] and clamp((at - ways[low - 1]) / (ways[low] - ways[low - 1]), 0, 1) or 0
		local dir = unit(add(mul(a.dir, 1 - f), mul(b.dir, f))) or a.dir
		local up = flatten(add(mul(a.up, 1 - f), mul(b.up, f)), dir) or a.up
		local across = a.across and unit(add(mul(a.across, 1 - f), mul(b.across, f)))
		return add(mul(a.pos, 1 - f), mul(b.pos, f)), {dir, cross(up, dir), up}, across
	end
	return path
end

-- A smooth path through a few places {pos, up, dir, across (optional)}
function M.path(knots)
	local points = {knots[1]}
	for i = 2, #knots do
		local a, b = knots[i - 1], knots[i]
		local size = len(sub(b.pos, a.pos))
		local p = {a.pos, add(a.pos, mul(a.dir, size / 3)), sub(b.pos, mul(b.dir, size / 3)), b.pos}
		local steps = clamp(math.ceil(size / 0.5), 2, 40)
		for n = 1, steps do
			M.rest()
			local t = n / steps
			local dir = tangent(p, t) or b.dir
			local across = a.across and add(mul(a.across, 1 - t), mul(b.across, t))
			points[#points + 1] = {pos = M.point(p, t), dir = dir, across = across, up = flatten(add(mul(a.up, 1 - t), mul(b.up, t)), dir) or b.up}
		end
	end
	return follow(points)
end

-- The track that is made of single objects one after the other. poses: list of {pos, m}, half: half size of the objects.
-- The result is like the one of M.solve, but track also returns where the side of the objects really points: a loop with an
-- offset goes sideways while its objects stay straight. rest = how far the first and last object reach behind their middle
function M.chain(poses, half)
	local count = #poses
	local dirs = {}
	for i = 2, count - 1 do dirs[i] = unit(sub(poses[i + 1].pos, poses[i - 1].pos)) or unit(sub(poses[i + 1].pos, poses[i].pos)) end
	local first, last = unit(sub(poses[2].pos, poses[1].pos)), unit(sub(poses[count].pos, poses[count - 1].pos))
	-- On a circle the way between two objects has the direction in the middle of both
	dirs[1] = dirs[2] and unit(sub(mul(first, 2 * dot(first, dirs[2])), dirs[2])) or first
	dirs[count] = count > 2 and unit(sub(mul(last, 2 * dot(last, dirs[count - 1])), dirs[count - 1])) or last

	local axis, bestScore = 1, -1
	for a = 1, 3 do
		local score = 0.1 * half[a] / math.max(half[1], half[2], half[3])
		for i, pose in ipairs(poses) do score = score + math.abs(dot(pose.m[a], dirs[i])) / count end
		if score > bestScore then axis, bestScore = a, score end
	end
	-- The surface is where the object is thin
	local up, side = axis % 3 + 1, (axis + 1) % 3 + 1
	if half[side] < half[up] then up, side = side, up end

	local knots, inwards, turned = {}, 0, 0
	for i, pose in ipairs(poses) do
		local upwards = flatten(pose.m[up], dirs[i]) or knots[i - 1] and knots[i - 1].up or pose.m[up]
		if knots[i - 1] and dot(upwards, knots[i - 1].up) < 0 then upwards = mul(upwards, -1) end
		knots[i] = {pos = pose.pos, dir = dirs[i], up = upwards, across = pose.m[side]}
		if i > 1 then
			local turn = sub(dirs[i], dirs[i - 1])
			inwards, turned = inwards + dot(turn, upwards), turned + len(turn)
		end
	end
	local path = M.path(knots)
	local sign = dot(poses[1].m[axis], dirs[1]) < 0 and -1 or 1
	local across = dot(poses[1].m[side], cross(knots[1].up, dirs[1])) < 0 and -1 or 1
	local info = {length = path.length, axis = axis, up = up, side = side, sign = sign, half = half, rotation = {0, 0, 0}, samples = {}}
	-- One drives on the inner side of a loop, otherwise on the upper side
	if math.abs(inwards) > 0.3 * turned and turned > 0.1 then info.flip = inwards < 0 and -1 or 1 end
	local step = len(sub(poses[2].pos, poses[1].pos))
	info.rest = len(sub(poses[count].pos, poses[1].pos)) < step / 2 and 0 or half[axis] -- 0 = a full circle
	function info.track(at)
		local inside = clamp(at, 0, path.length)
		local pos, m, sideways = path.track(inside)
		-- Behind the ends it goes on straight like the last object
		local pose = at < 0 and poses[1] or poses[count]
		return add(pos, mul(pose.m[axis], (at - inside) * (dot(pose.m[axis], m[1]) < 0 and -1 or 1))), {[axis] = mul(m[1], sign), [side] = mul(m[2], across), [up] = m[3]}, sideways
	end
	for n = 0, 200 do info.samples[n + 1] = {pos = (info.track(path.length * n / 200))} end
	return info
end

-- A path beside the track, it can be used like the result of M.solve. The way is measured on this path.
-- sideways, upwards, flip: from M.getEdge. before, after: how far it goes on behind the ends of the curve
function M.edge(info, sideways, upwards, flip, before, after)
	local range = info.length + before + after
	local steps = math.max(2, math.ceil(range / 0.5))
	local points = {}
	for n = 0, steps do
		M.rest()
		local pos, m, across = info.track(range * n / steps - before)
		local up = mul(m[info.up], flip)
		points[n + 1] = {pos = add(pos, add(mul(across or m[info.side], sideways), mul(m[info.up], upwards))), up = up, dir = mul(m[info.axis], info.sign)}
	end
	for n = 1, #points do
		points[n].dir = unit(sub(points[math.min(#points, n + 1)].pos, points[math.max(1, n - 1)].pos)) or points[n].dir
	end
	return follow(points)
end

-- Straight objects on the edges of the track. Both ends of every piece stand exactly on the edge.
-- info: from M.solve. data: low, high (corners of the model), sides (list of 1 and -1), turn (both sides face the
-- track the same way), height, inwards, gap (between the pieces), before, after (see M.edge)
function M.fence(info, data)
	local along = data.high[1] - data.low[1] >= data.high[2] - data.low[2] and 1 or 2
	local thin = 3 - along
	local size = math.max(0.1, data.high[along] - data.low[along])
	local list = {}
	for _, side in ipairs(data.sides) do
		local sideways, upwards, flip = M.getEdge(info, side, data.inwards, data.height)
		local edge = M.edge(info, sideways, upwards, flip, data.before, data.after)
		local count = math.max(1, data.gap > 0 and math.floor(edge.length / (size + data.gap) + 0.5) or math.ceil(edge.length / size - 0.01))
		if #list + count > M.MAX_OBJECTS then return nil, "Too many objects (limit " .. M.MAX_OBJECTS .. ")." end
		local unitLength = edge.length / count
		local reach = math.min(size, unitLength) / 2
		for k = 1, count do
			local middle = (k - 0.5) * unitLength
			local from, a = edge.track(middle - reach)
			local to, b = edge.track(middle + reach)
			local direction = unit(sub(to, from))
			local up = direction and flatten(add(a[3], b[3]), direction)
			if up then
				local m = {[along] = mul(direction, side < 0 and data.turn and -1 or 1), [3] = up}
				m[thin] = along == 1 and cross(up, m[1]) or cross(m[2], up)
				-- The outer face is flush with the edge
				local corner = {[along] = (data.low[along] + data.high[along]) / 2, [3] = data.low[3]}
				corner[thin] = dot(m[thin], cross(direction, up)) * side > 0 and data.high[thin] or data.low[thin]
				local pos = sub(mul(add(from, to), 0.5), M.toWorld(m, corner))
				list[#list + 1] = {pos[1], pos[2], pos[3], M.toRotation(m)}
			end
		end
	end
	return list
end
