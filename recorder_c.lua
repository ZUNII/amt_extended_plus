-- This script records player vehicle when playing, and shows it when stopped playing
-- A vehicle recorder - Good for making maps when you dont know where to put next object after a jump
-- The window "Recorder" goes through the recording and puts a shade under the car
Recorder = {}
local M = CurveMath
local ALPHA = 200
local vehicle = createVehicle(411, 0, 0, 0) -- the vehicle to show when playing
setElementAlpha(vehicle, ALPHA)
local blip = createBlipAttachedTo(vehicle, 55)

local frames = {}  -- {at = milliseconds since the start, pos, rot (same order as objects), model}
local recording, playing = false, false
local started = 0  -- when the recording has started
local time = 0     -- which moment of the recording is shown (milliseconds)
local lastTick = 0
local shown = false -- the vehicle stands somewhere in the map

local shade, landing          -- the shade to copy, and where it goes: {pose, forward}
local placed, placedPose      -- the last placed shade
local options = {height = 0, forward = 0, turn = 0}

local function isDriving() return getPedOccupiedVehicle(localPlayer) and true or false end

local function getLength() return #frames > 0 and frames[#frames].at or 0 end

-- Between two frames the car is moved smoothly, so the speed does not depend on the FPS
local function getPoseAt(at)
	local low, high = 1, #frames
	while high - low > 1 do
		local middle = math.floor((low + high) / 2)
		if frames[middle].at <= at then low = middle else high = middle end
	end
	local a, b = frames[low], frames[high]
	local f = b.at > a.at and math.max(0, math.min(1, (at - a.at) / (b.at - a.at))) or 0
	local ma, mb = M.toMatrix(unpack(a.rot)), M.toMatrix(unpack(b.rot))
	-- Respawned or warped: jump instead of flying through the map
	if M.len(M.sub(b.pos, a.pos)) > 30 or M.dot(ma[2], mb[2]) < 0 or M.dot(ma[3], mb[3]) < 0 then return a.pos, ma, a.model end
	local function mix(v, w) return M.add(M.mul(v, 1 - f), M.mul(w, f)) end
	local forward = M.unit(mix(ma[2], mb[2]))
	local up = mix(ma[3], mb[3])
	up = M.unit(M.sub(up, M.mul(forward, M.dot(up, forward))))
	return mix(a.pos, b.pos), {M.cross(forward, up), forward, up}, a.model
end

local function show()
	if #frames == 0 then return end
	local pos, matrix, model = getPoseAt(time)
	local rx, ry, rz = M.toRotation(matrix)
	-- set vehicle in same dimension as player, so player can see the vehicle
	setElementDimension(vehicle, getElementDimension(localPlayer))
	if getElementModel(vehicle) ~= model then setElementModel(vehicle, model) end
	setElementPosition(vehicle, pos[1], pos[2], pos[3])
	setElementRotation(vehicle, rx, ry, rz, "ZXY")
	shown = true
end

local function setPlaying(value)
	playing = value
	lastTick = getTickCount()
	setElementFrozen(vehicle, not value)
end

-- if the player is playing, then this records and restarts recording, if not; then pause and unpause playing
local function recordPlayPauseUnpause()
	if isDriving() then
		if recording then
			outputChatBox("You override frames. Restarting to record from the beginning.", 75, 200, 75)
		else
			outputChatBox("You started recording.", 25, 255, 25)
		end
		recording, frames, time, started = true, {}, 0, getTickCount()
		setPlaying(false)
	elseif playing then
		setPlaying(false)
		outputChatBox("You paused.", 200, 100, 100)
	elseif #frames > 0 then
		if time >= getLength() then time = 0 end
		setPlaying(true)
		outputChatBox("You started playing.", 25, 255, 25)
	end
end

-- This stoppes recording when playing
local function stopRecording()
	if isDriving() then
		if recording then
			recording = false
			outputChatBox("You stopped recording.", 255, 25, 25)
		end
	else
		setPlaying(false)
		time = 0
		show()
		outputChatBox("You stopped playing.", 255, 25, 25)
	end
end

bindKey("n", "up", recordPlayPauseUnpause)
bindKey("m", "up", stopRecording)

addEventHandler("onClientRender", root, function()
	setElementDimension(blip, playing and getElementDimension(localPlayer) or 150)
	if recording then
		-- if player died, then stop recording
		local car = getPedOccupiedVehicle(localPlayer)
		if not car then
			recording = false
			return outputChatBox("You stopped recording.", 255, 25, 25)
		end
		frames[#frames + 1] = {
			at = getTickCount() - started, pos = {getElementPosition(car)}, rot = {getElementRotation(car, "ZXY")}, model = getElementModel(car),
		}
	elseif playing then
		-- if player didn't press stop and started playing... then stop automatically
		if isDriving() then
			setPlaying(false)
			return outputChatBox("You stopped playing.", 255, 25, 25)
		end
		local now = getTickCount()
		time = time + now - lastTick
		lastTick = now
		if time >= getLength() then
			time = getLength()
			setPlaying(false)
			outputChatBox("Recording ended.", 255, 25, 25)
		end
		show()
	end
end)

-- The moment (milliseconds) in which the recorded car was closest to the player: to his car, or to the camera in the
-- editor. nil if he is too far away from the way of the car
local OWN_DISTANCE = 100
local ownTime, ownChecked = nil, 0
local function getOwnTime()
	local now = getTickCount()
	if now - ownChecked < 100 then return ownTime end
	ownChecked, ownTime = now, nil
	local x, y, z = getCameraMatrix()
	local car = getPedOccupiedVehicle(localPlayer)
	if car then x, y, z = getElementPosition(car) end
	local best = OWN_DISTANCE ^ 2
	for i = 1, recording and 0 or #frames do
		local pos = frames[i].pos
		local distance = (pos[1] - x) ^ 2 + (pos[2] - y) ^ 2 + (pos[3] - z) ^ 2
		if distance < best then best, ownTime = distance, frames[i].at end
	end
	return ownTime
end

---------------------------------------------------------------------------------------------------- Window

local function setTime(milliseconds)
	if #frames == 0 or recording then return end
	setPlaying(false)
	time = math.max(0, math.min(getLength(), milliseconds))
	show()
end

local function place()
	if not landing then return UI.error(guiGetText(Recorder.status)) end
	local pose, forward = table.concat(landing.pose, " "), landing.forward
	if pose == placedPose then return UI.error("The shade is already there.") end
	Objects.create(shade, {landing.pose}, function(elements)
		placedPose, placed = pose, elements[1]
		if guiCheckBoxGetSelected(Recorder.startBox) then Curve.setStart(placed, forward) end
	end)
end

UI.addPage("Recorder", function()
	Recorder.playButton = UI.button(15, 54, 110, 24, "Play", function() if not isDriving() then recordPlayPauseUnpause() end end)
	UI.button(130, 54, 110, 24, "To the start", function() setTime(0) end)
	for i, step in ipairs({-1, -0.1, 0.1, 1}) do
		UI.button(197 + i * 58, 54, 56, 24, (step > 0 and "+" or "") .. step .. " s", function() setTime(time + step * 1000) end)
	end
	UI.label(15, 98, 60, "Second")
	UI.field(80, 96, 55, function() return time / 1000 end, function(value) setTime(value * 1000) end)
	Recorder.length = UI.label(150, 98, 335, "")
	UI.picker(15, 132, 230, 24, "Click on a shade to copy...", function() return "Shade: " .. Objects.getName(shade) end,
		function(element) shade = element end)
	Recorder.startBox = UI.box(265, 134, 220, "Use as start of the next curve", true)
	for i, option in ipairs({{"height", "Lower"}, {"forward", "Forward"}, {"turn", "Turn"}}) do
		UI.label(i * 160 - 145, 174, 60, option[2])
		UI.valueField(i * 160 - 80, 172, 55, options, option[1])
	end
	UI.timeline(15, 206, 470, 18, function()
		local own = getOwnTime()
		return getLength() / 1000, time / 1000, own and own / 1000
	end, function(seconds) setTime(seconds * 1000) end)
	Recorder.status = UI.label(15, 238, 470, "")
	UI.mainButton("Place the shade", place)
end)

addEventHandler("onClientElementDestroyed", root, function()
	if source == placed then placedPose, placed = nil, nil end
end)

-- The shade touches the wheels, its long side points where the car points
local function getLanding()
	local half = Objects.getHalfSize(shade)
	local _, _, _, _, _, top = getElementBoundingBox(shade)
	if not half or not top then return end
	local _, _, scale = getObjectScale(shade)
	local pos, matrix = getPoseAt(time)
	local up = matrix[3]
	local forward = M.rotateAround(matrix[2], up, math.rad(options.turn))
	local wheels = getElementDistanceFromCentreOfMassToBaseOfModel(vehicle) or 0.7
	local center = M.add(M.sub(pos, M.mul(up, wheels + options.height + top * (scale or 1))), M.mul(matrix[2], options.forward))
	local right = M.cross(forward, up)
	local rows = half[1] > half[2] and {forward, M.mul(right, -1), up} or {right, forward, up}
	return {pose = {center[1], center[2], center[3], M.toRotation(rows)}, forward = matrix[2]}
end

local function drawFlight()
	local before
	for at = math.max(0, time - 10000), math.min(getLength(), time + 10000), 100 do
		local point = getPoseAt(at)
		if before and M.len(M.sub(point, before)) < 30 then Handles.drawLine(before, point, tocolor(255, 200, 40, 220), 0.6) end
		before = point
	end
end

-- Shows the flight and finds out where the shade goes. Returns the reason if it cannot be placed now
local function updateLanding()
	landing = nil
	if recording then return "Recording. Press M to stop." end
	if isDriving() then return "Press N to record your drive." end
	if #frames == 0 then return "Nothing recorded. Press N while you drive in the test mode." end
	if not shown then show() end
	drawFlight()
	if not Objects.isUsable(shade) then return "Select a shade, a copy of it is placed under the car." end
	if playing then return "Pause where the car should land." end
	landing = getLanding()
end

addEventHandler("onClientRender", root, function()
	if not UI.isOpen("Recorder") then return end
	UI.setText(Recorder.playButton, playing and "Pause" or "Play")
	local own = getOwnTime()
	UI.setText(Recorder.length, string.format("of %.1f seconds", getLength() / 1000) .. (own and string.format(". You are at %.1f", own / 1000) or ""))
	UI.setText(Recorder.status, updateLanding() or "The shade is placed below the wheels, in the angle of the car.")
	local visible = landing and table.concat(landing.pose, " ") ~= placedPose
	if visible then Objects.showPreview(shade, {landing.pose}) else Objects.clearPreview() end
end)
