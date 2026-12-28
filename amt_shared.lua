-- Used by the preview (client) and the generator (server), so both always give the same result
MAX_OBJECTS = 1000

-- How many objects a loop has
function getLoopCount(objects, loops)
	return math.max(1, math.floor(objects*loops + 0.5))
end

-- Position of object number i relative to the selected object, and how far it is rotated
function getLoopOffset(i, objects, radius, offset, center, dir)
	local rot = 360/objects
	local off = offset/objects*i
	local nx, ny, nz, rx, ry, rz = 0, 0, 0, 0, 0, 0
	-- if center == top
	if(center == 1)then
		-- if dir == forward
		if(dir == 5)then
			nx = off
			ny = cos(rot*i - 90)*radius
			nz = sin(rot*i - 90)*radius + radius
			rx, ry, rz = rot*i, 0, 0
		end
		-- if dir == backward
		if(dir == 6)then
			nx = -off
			ny = -cos(rot*i - 90)*radius
			nz = sin(rot*i - 90)*radius + radius
			rx, ry, rz = -rot*i, 0, 0
		end
		-- if dir == left
		if(dir == 3)then
			nx = -cos(rot*i - 90)*radius
			ny = off
			nz = sin(rot*i - 90)*radius + radius
			rx, ry, rz = 0, rot*i, 0
		end
		-- if dir == right
		if(dir == 4)then
			nx = cos(rot*i - 90)*radius
			ny = -off
			nz = sin(rot*i - 90)*radius + radius
			rx, ry, rz = 0, -rot*i, 0
		end
	end
	-- if center == down
	if(center == 2)then
		-- if dir == forward
		if(dir == 5)then
			nx = -off
			ny = cos(rot*i - 90)*radius
			nz = -sin(rot*i - 90)*radius - radius
			rx, ry, rz = -rot*i, 0, 0
		end
		-- if dir == backward
		if(dir == 6)then
			nx = off
			ny = -cos(rot*i - 90)*radius
			nz = -sin(rot*i - 90)*radius - radius
			rx, ry, rz = rot*i, 0, 0
		end
		-- if dir == left
		if(dir == 3)then
			nx = -cos(rot*i - 90)*radius
			ny = -off
			nz = -sin(rot*i - 90)*radius - radius
			rx, ry, rz = 0, -rot*i, 0
		end
		-- if dir == right
		if(dir == 4)then
			nx = cos(rot*i - 90)*radius
			ny = off
			nz = -sin(rot*i - 90)*radius - radius
			rx, ry, rz = 0, rot*i, 0
		end
	end
	-- if center == left
	if(center == 3)then
		-- if dir == forward
		if(dir == 5)then
			nx = -sin(rot*i - 90)*radius - radius
			ny = cos(rot*i - 90)*radius
			nz = off
			rx, ry, rz = 0, 0, rot*i
		end
		-- if dir == backward
		if(dir == 6)then
			nx = -sin(rot*i - 90)*radius - radius
			ny = -cos(rot*i - 90)*radius
			nz = -off
			rx, ry, rz = 0, 0, -rot*i
		end
		-- if dir == top
		if(dir == 1)then
			nx = -sin(rot*i - 90)*radius - radius
			ny = -off
			nz = cos(rot*i - 90)*radius
			rx, ry, rz = 0, -rot*i, 0
		end
		-- if dir == bottom
		if(dir == 2)then
			nx = -sin(rot*i - 90)*radius - radius
			ny = off
			nz = -cos(rot*i - 90)*radius
			rx, ry, rz = 0, rot*i, 0
		end
	end
	-- if center == right
	if(center == 4)then
		-- if dir == forward
		if(dir == 5)then
			nx = sin(rot*i - 90)*radius + radius
			ny = cos(rot*i - 90)*radius
			nz = -off
			rx, ry, rz = 0, 0, -rot*i
		end
		-- if dir == backward
		if(dir == 6)then
			nx = sin(rot*i - 90)*radius + radius
			ny = -cos(rot*i - 90)*radius
			nz = off
			rx, ry, rz = 0, 0, rot*i
		end
		-- if dir == top
		if(dir == 1)then
			nx = sin(rot*i - 90)*radius + radius
			ny = off
			nz = cos(rot*i - 90)*radius
			rx, ry, rz = 0, rot*i, 0
		end
		-- if dir == bottom
		if(dir == 2)then
			nx = sin(rot*i - 90)*radius + radius
			ny = -off
			nz = -cos(rot*i - 90)*radius
			rx, ry, rz = 0, -rot*i, 0
		end
	end
	-- if center == forward
	if(center == 5)then
		-- if dir == up
		if(dir == 1)then
			nx = -off
			ny = sin(rot*i - 90)*radius + radius
			nz = cos(rot*i - 90)*radius
			rx, ry, rz = -rot*i, 0, 0
		end
		-- if dir == down
		if(dir == 2)then
			nx = -off
			ny = sin(rot*i - 90)*radius + radius
			nz = -cos(rot*i - 90)*radius
			rx, ry, rz = rot*i, 0, 0
		end
		-- if dir == left
		if(dir == 3)then
			nx = -cos(rot*i - 90)*radius
			ny = sin(rot*i - 90)*radius + radius
			nz = -off
			rx, ry, rz = 0, 0, -rot*i
		end
		-- if dir == right
		if(dir == 4)then
			nx = cos(rot*i - 90)*radius
			ny = sin(rot*i - 90)*radius + radius
			nz = off
			rx, ry, rz = 0, 0, rot*i
		end
	end
	-- if center == backward
	if(center == 6)then
		-- if dir == up
		if(dir == 1)then
			nx = off
			ny = -sin(rot*i - 90)*radius - radius
			nz = cos(rot*i - 90)*radius
			rx, ry, rz = rot*i, 0, 0
		end
		-- if dir == down
		if(dir == 2)then
			nx = off
			ny = -sin(rot*i - 90)*radius - radius
			nz = -cos(rot*i - 90)*radius
			rx, ry, rz = -rot*i, 0, 0
		end
		-- if dir == left
		if(dir == 3)then
			nx = -cos(rot*i - 90)*radius
			ny = -sin(rot*i - 90)*radius - radius
			nz = off
			rx, ry, rz = 0, 0, rot*i
		end
		-- if dir == right
		if(dir == 4)then
			nx = cos(rot*i - 90)*radius
			ny = -sin(rot*i - 90)*radius - radius
			nz = -off
			rx, ry, rz = 0, 0, -rot*i
		end
	end
	return nx, ny, nz, rx, ry, rz
end

-- Turn the rotation of the selected object by the result of getLoopOffset.
-- tilt {x, y, z}: the whole loop is turned by that much, but the objects still begin and end like the selected one
function getLoopRotation(rotX, rotY, rotZ, rx, ry, rz, tilt)
	if tilt then rotX, rotY, rotZ = addRotation(rotX, rotY, rotZ, tilt[1], tilt[2], tilt[3]) end
	rotX, rotY, rotZ = addRotation(rotX, rotY, rotZ, rx, ry, rz)
	if tilt then
		rotX, rotY, rotZ = rotateZ(rotX, rotY, rotZ, -tilt[3])
		rotX, rotY, rotZ = rotateY(rotX, rotY, rotZ, -tilt[2])
		rotX, rotY, rotZ = rotateX(rotX, rotY, rotZ, -tilt[1])
	end
	return rotX, rotY, rotZ
end

function addRotation(rotX, rotY, rotZ, rx, ry, rz)
	rotX, rotY, rotZ = rotateX(rotX, rotY, rotZ, rx)
	rotX, rotY, rotZ = rotateY(rotX, rotY, rotZ, ry)
	return rotateZ(rotX, rotY, rotZ, rz)
end

function rotateX(rx, ry, rz, add)
	rx, ry, rz = convertRotationFromMTA(rx, ry, rz)
	rx = rx + add
	rx, ry, rz = convertRotationToMTA(rx, ry, rz)
	return rx, ry, rz
end

function rotateY(rx, ry, rz, add)
	return rx, ry + add, rz
end

function rotateZ(rx, ry, rz, add)
	ry = ry + 90
	rx, ry, rz = convertRotationFromMTA(rx, ry, rz)
	rx = rx - add
	rx, ry, rz = convertRotationToMTA(rx, ry, rz)
	ry = ry - 90
	return rx, ry, rz
end

function cos(deg)
	return math.cos(math.rad(deg))
end

function sin(deg)
	return math.sin(math.rad(deg))
end

-- XYZ euler rotation to YXZ euler rotation
function convertRotationToMTA(rx, ry, rz)
	rx, ry, rz = math.rad(rx), math.rad(ry), math.rad(rz)
	local sinX = math.sin(rx)
	local cosX = math.cos(rx)
	local sinY = math.sin(ry)
	local cosY = math.cos(ry)
	local sinZ = math.sin(rz)
	local cosZ = math.cos(rz)
	
	local newRx = math.asin(cosY * sinX)
	
	local newRy = math.atan2(sinY, cosX * cosY)
	
	local newRz = math.atan2(cosX * sinZ - cosZ * sinX * sinY,
		cosX * cosZ + sinX * sinY * sinZ)
	
	return math.deg(newRx), math.deg(newRy), math.deg(newRz)
end

-- YXZ rotation to XYZ rotation
function convertRotationFromMTA(rx, ry, rz)
	rx = math.rad(rx)
	ry = math.rad(ry)
	rz = math.rad(rz)
	
	local sinX = math.sin(rx)
	local cosX = math.cos(rx)
	local sinY = math.sin(ry)
	local cosY = math.cos(ry)
	local sinZ = math.sin(rz)
	local cosZ = math.cos(rz)
	
	return math.deg(math.atan2(sinX, cosX * cosY)), math.deg(math.asin(cosX * sinY)), math.deg(math.atan2(cosZ * sinX * sinY + cosY * sinZ,
		cosY * cosZ - sinX * sinY * sinZ))
end


-- The short way from one angle to the other: 359 -> 1 is 2 degrees, not -358
local function getAngleDifference(from, to)
	return (to - from + 180) % 360 - 180
end

-- Where the copies of the duplicator stand: a list of {x, y, z, rx, ry, rz}. The arguments are {x, y, z} of both elements
-- arc: the step from the 1st to the 2nd is repeated from the point of view of each copy, so it follows bends
function getDuplicates(pos1, rot1, pos2, rot2, copies, arc)
	local M = CurveMath
	local list = {}
	local matrix1, matrix = M.toMatrix(rot1[1], rot1[2], rot1[3]), M.toMatrix(rot2[1], rot2[2], rot2[3])
	local difference = M.sub(pos2, pos1)
	local step, turn = M.toLocal(matrix1, difference), {}
	for i = 1, 3 do turn[i] = M.toLocal(matrix1, matrix[i]) end
	local pos = pos2
	for i = 1, copies do
		if arc then
			pos = M.add(pos, M.toWorld(matrix, step))
			matrix = M.combine(turn, matrix)
			list[i] = {pos[1], pos[2], pos[3], M.toRotation(matrix)}
		else
			list[i] = {}
			for n = 1, 3 do
				list[i][n] = pos2[n] + difference[n]*i
				list[i][n + 3] = rot2[n] + getAngleDifference(rot1[n], rot2[n])*i
			end
		end
	end
	return list
end
