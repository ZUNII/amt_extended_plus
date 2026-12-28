-- Pure math like curve_math.lua: finds a curve again from its shades when the start or end shade is gone
local M = CurveMath

-- Solve the linear equations a * x = b (Gauss)
local function solveEquations(a, b)
	local count = #b
	for i = 1, count do
		local best = i
		for k = i + 1, count do
			if math.abs(a[k][i]) > math.abs(a[best][i]) then best = k end
		end
		a[i], a[best], b[i], b[best] = a[best], a[i], b[best], b[i]
		if math.abs(a[i][i]) < 1e-12 then return end
		for k = i + 1, count do
			local f = a[k][i] / a[i][i]
			for n = i, count do a[k][n] = a[k][n] - f * a[i][n] end
			b[k] = b[k] - f * b[i]
		end
	end
	local x = {}
	for i = count, 1, -1 do
		x[i] = b[i]
		for n = i + 1, count do x[i] = x[i] - a[i][n] * x[n] end
		x[i] = x[i] / a[i][i]
	end
	return x
end

-- The Bezier curve through the points, the first and the last one are its ends (Gauss-Newton). Returns its 4 points
local function fit(points)
	local count, length = #points, 0
	local ts = {0}
	for i = 2, count do
		length = length + M.len(M.sub(points[i], points[i - 1]))
		ts[i] = length
	end
	local first, last = points[1], points[count]
	local p = {first, M.add(first, M.mul(M.sub(last, first), 1 / 3)), M.add(first, M.mul(M.sub(last, first), 2 / 3)), last}
	for i = 2, count do ts[i] = ts[i] / length end
	for round = 1, 60 do
		local a, b = {}, {0, 0, 0, 0, 0, 0}
		for i = 1, 6 do a[i] = {0, 0, 0, 0, 0, 0} end
		for i = 2, count - 1 do
			local t, u = ts[i], 1 - ts[i]
			local weights = {3 * u * u * t, 3 * u * t * t}
			local rest = M.sub(points[i], M.point(p, t))
			-- Later only the distance to the curve counts, not where along the curve the point is
			local along = round > 10 and M.unit(M.velocity(p, t)) or {0, 0, 0}
			for n = 0, 5 do
				local row, w = n % 3 + 1, weights[n < 3 and 1 or 2]
				for k = 0, 5 do
					local column = k % 3 + 1
					a[n + 1][k + 1] = a[n + 1][k + 1] + w * weights[k < 3 and 1 or 2] * ((row == column and 1 or 0) - along[row] * along[column])
				end
				b[n + 1] = b[n + 1] + w * (rest[row] - along[row] * M.dot(rest, along))
			end
		end
		for i = 1, 6 do a[i][i] = a[i][i] + 1e-7 end -- a straight line has many solutions
		local x = solveEquations(a, b)
		if not x then return end
		p = {first, M.add(p[2], {x[1], x[2], x[3]}), M.add(p[3], {x[4], x[5], x[6]}), last}
		-- Move every point to the nearest place on the new curve
		for i = 2, count - 1 do
			for _ = 1, 3 do
				local v = M.velocity(p, ts[i])
				local step = M.dot(M.sub(points[i], M.point(p, ts[i])), v) / math.max(M.dot(v, v), 1e-9)
				ts[i] = math.max(0, math.min(1, ts[i] + step))
			end
		end
	end
	return p
end

-- Go on beyond the end t of the curve, for that many meters
local function extend(p, t, meters)
	local step = (t > 0.5 and 1 or -1) * meters / math.max(M.len(M.velocity(p, t)), 0.1)
	for _ = 1, 8 do
		step = step * meters / math.max(M.len(M.sub(M.point(p, t + step), M.point(p, t))), 1e-3)
	end
	return t + step
end

-- poses: the shades between start and end in their order, each {pos, m}. start, finish: the same for the end shades,
-- nil for a missing one. settings: axis, rotation, continuous, multiplier, or nil if they are lost as well.
-- Returns {start, finish, handleA, handleB} (handles in world directions) and the settings, or nil
function M.rebuild(poses, start, finish, settings, half)
	local count = #poses
	if count + (start and 1 or 0) + (finish and 1 or 0) < 4 then return end
	local points = {}
	if start then points[1] = start.pos end
	for _, pose in ipairs(poses) do points[#points + 1] = pose.pos end
	if finish then points[#points + 1] = finish.pos end
	local p = fit(points)
	if not p then return end

	-- The missing shades stood one step before the first and after the last one
	local function gap(i) return M.len(M.sub(points[i + 1], points[i])) end
	local from = start and 0 or extend(p, 0, math.min(gap(1), gap(2)))
	local to = finish and 1 or extend(p, 1, math.min(gap(#points - 1), gap(#points - 2)))
	local size = (to - from) / 3
	local handleA, handleB = M.mul(M.velocity(p, from), size), M.mul(M.velocity(p, to), -size)
	local startPos, endPos = M.point(p, from), M.point(p, to)

	local function getEnds(axis, rotation, continuous)
		-- The shade next to the end without the rotation of the user
		local function straighten(pose, progress)
			local turn = M.toMatrix(rotation[1] + continuous[1] * progress, rotation[2] + continuous[2] * progress, rotation[3] + continuous[3] * progress)
			return M.combine(M.inverse(turn), pose.m)
		end
		return {
			start = start or {pos = startPos, m = straighten(poses[1], 1 / (count + 1))},
			finish = finish or {pos = endPos, m = straighten(poses[count], count / (count + 1))},
			handleA = handleA, handleB = handleB,
		}
	end
	if settings then return getEnds(settings.axis, settings.rotation, settings.continuous), settings end

	-- Guess the settings: the side that points along the track, and the number of shades
	local none, direction = {0, 0, 0}, M.unit(handleA)
	settings = {axis = 1, rotation = none, continuous = none, multiplier = 1}
	for axis = 2, 3 do
		if math.abs(M.dot(poses[1].m[axis], direction)) > math.abs(M.dot(poses[1].m[settings.axis], direction)) then settings.axis = axis end
	end
	local ends = getEnds(settings.axis, none, none)
	local _, _, info = M.solve({
		startPos = ends.start.pos, endPos = ends.finish.pos, startM = ends.start.m, endM = ends.finish.m, half = half,
		handleA = handleA, handleB = handleB, axis = settings.axis, multiplier = 1, rotation = none, continuous = none,
	})
	if info then settings.multiplier = (count + 1) / (info.automatic + 1) end
	return ends, settings
end
