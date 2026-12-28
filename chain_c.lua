-- Rows of generated objects that are no curve: loops, wallrides, copies of the duplicator, also from the old AMT.
-- They are found by their IDs "AMT model (number)" and their places, so the window "Along the curve" can use them as a track
Chain = {}
local M = CurveMath
local MAX_MISSING = 3   -- so many deleted objects in a row are skipped
local MAX_TURN = 0.25   -- cosine of the angle between two steps, a sharper turn belongs to other objects
local CHECK = 500       -- milliseconds, how often it is checked whether the objects were moved

local function getNumber(object)
	local model, number = getElementID(object):match("^AMT (%d+) %((%d+)%)$")
	return tonumber(number), tonumber(model)
end

local function getPosition(object) return {getElementPosition(object)} end

-- Whether to comes after from. step: the way before that (or nil), size: how long it can be
local function isNext(from, to, step, size)
	local move = M.sub(to, from)
	local length = M.len(move)
	if length < 0.05 or length > size then return false end
	return not step or M.dot(move, step) > MAX_TURN * length * M.len(step)
end

-- The objects of the row in their order
function Chain.find(element)
	local model = getElementModel(element)
	local numbered, others = {}, {}
	for _, object in ipairs(getElementsByType("object")) do
		if getElementModel(object) == model and not isElementLocal(object) and Objects.isUsable(object) then
			local number, kind = getNumber(object)
			if number and kind == model then
				-- Parts of several maps can be in one map, then a number is there more than once
				numbered[number] = numbered[number] or {}
				table.insert(numbered[number], object)
			end
			others[#others + 1] = object
		end
	end
	local start = getNumber(element)
	local place = getPosition(element)
	local function getDistance(object) return M.len(M.sub(getPosition(object), place)) end
	-- The closest object with this number, and its distance
	local function getClosest(number)
		local best, distance = nil, math.huge
		for _, object in ipairs(numbered[number] or {}) do
			local own = getDistance(object)
			if own < distance then best, distance = object, own end
		end
		return best, distance
	end
	local first = element
	if not start or not numbered[start] or select(2, getNumber(element)) ~= model then
		-- The object that was repeated has a normal ID. The row begins with the closest one
		local best = math.huge
		start = nil
		for number in pairs(numbered) do
			local object, distance = getClosest(number)
			if distance < best or distance == best and number < start then first, start, best = object, number, distance end
		end
		if not start then return {} end
	end
	place = getPosition(first)
	local nearest = math.huge
	for skip = 1, MAX_MISSING + 1 do
		for _, number in ipairs({start - skip, start + skip}) do
			local distance = select(2, getClosest(number)) / skip
			if distance > 0.05 then nearest = math.min(nearest, distance) end
		end
		if nearest < math.huge then break end
	end
	if nearest == math.huge then return {} end

	local list = {first}
	local function walk(direction)
		local number, last, step, length = start, first, nil, nearest
		if direction < 0 and list[2] then step = M.sub(place, getPosition(list[2])) end
		repeat
			local found = false
			for skip = 1, MAX_MISSING + 1 do
				local from, object, to = getPosition(last), nil, nil
				local size = length * 1.6 * skip + 0.1
				for _, candidate in ipairs(numbered[number + direction * skip] or {}) do
					local position = getPosition(candidate)
					if isNext(from, position, step, size) then object, to, size = candidate, position, M.len(M.sub(position, from)) end
				end
				if object then
					step = M.sub(to, from)
					number, last, length, found = number + direction * skip, object, M.len(step) / skip, true
					if direction > 0 then list[#list + 1] = object else table.insert(list, 1, object) end
					break
				end
			end
		until not found
	end
	walk(1)
	walk(-1)
	if #list < 2 then return list end

	-- The repeated object itself stands before the first one
	local used = {}
	for _, object in ipairs(list) do used[object] = true end
	local from = getPosition(list[1])
	local step = M.sub(from, getPosition(list[2]))
	local best, distance = nil, M.len(step) * 1.3 + 0.1
	for _, object in ipairs(others) do
		local to = getPosition(object)
		if not used[object] and isNext(from, to, step, distance) and M.len(M.sub(to, from)) > M.len(step) * 0.6 then
			best, distance = object, M.len(M.sub(to, from))
		end
	end
	if best then table.insert(list, 1, best) end
	return list
end

local function getKey(chain)
	local keys = {}
	for i, member in ipairs(chain.members) do keys[i] = isElement(member) and Objects.getKey(member) or "gone" end
	return table.concat(keys, " ")
end

-- The row to which this object belongs, or nil and a reason. finish: a chain is used like the state of a curve in along_c.lua
function Chain.new(element)
	if Smooth.isSmooth(element) then
		if not Objects.isTrack(element) then return nil, "Click on the track and not on an object at its edge." end
		return {members = {element}, smooth = true, id = getElementID(element), finish = {}}
	end
	local members = Chain.find(element)
	if #members < 2 then return nil, "That is no curve and no row of generated objects." end
	return {members = members, id = getElementID(getNumber(element) and element or members[2]), finish = {}}
end

-- Like Curve.getTrack: the track and a key that changes with it
function Chain.getTrack(chain)
	local now = getTickCount()
	if chain.info and now - chain.checked < CHECK then return chain.info, chain.key end
	chain.checked = now
	local key = getKey(chain)
	if key == chain.key then return chain.info, key end
	if chain.smooth then
		if not Objects.isUsable(chain.members[1]) then return end
		chain.key, chain.info = key, Objects.getSmoothTrack(chain.members[1])
		return chain.info, key
	end
	local poses, half = {}, nil
	for _, member in ipairs(chain.members) do
		if Objects.isUsable(member) then
			local pos, m = Objects.getPose(member)
			poses[#poses + 1] = {pos = pos, m = m}
			half = half or Objects.getHalfSize(member)
		end
	end
	if #poses < 2 or not half then return end -- deleted, or the model is still loading
	chain.key, chain.info = key, M.chain(poses, half)
	return chain.info, key
end
