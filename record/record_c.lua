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

local shade, placedPose, landing
local options = {height = 0, forward = 0, turn = 0}

function isPlaying(player)
	return (getPedOccupiedVehicle(player) and true) or false
end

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
	if isPlaying(localPlayer) then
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
	if isPlaying(localPlayer) then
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
		if isPlaying(localPlayer) then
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

---------------------------------------------------------------------------------------------------- Window

local function setTime(milliseconds)
	if #frames == 0 or recording then return end
	setPlaying(false)
	time = math.max(0, math.min(getLength(), milliseconds))
	show()
end

function Recorder.create(window)
	Recorder.playButton = guiCreateButton(15, 50, 110, 24, "Play", false, window)
	addEventHandler("onClientGUIClick", Recorder.playButton, function() if not isPlaying(localPlayer) then recordPlayPauseUnpause() end end, false)
	local stop = guiCreateButton(130, 50, 110, 24, "To the start", false, window)
	addEventHandler("onClientGUIClick", stop, function() setTime(0) end, false)
	for i, step in ipairs({-1, -0.1, 0.1, 1}) do
		local button = guiCreateButton(255 + (i - 1) * 58, 50, 56, 24, (step > 0 and "+" or "") .. step .. " s", false, window)
		addEventHandler("onClientGUIClick", button, function() setTime(time + step * 1000) end, false)
	end
	Curve.createLabel(15, 88, 60, "Second", window)
	Curve.createField(80, 86, window, function() return time / 1000 end, function(value) setTime(value * 1000) end)
	Recorder.length = Curve.createLabel(150, 88, 335, "", window)

	Recorder.shadeButton = guiCreateButton(15, 114, 230, 24, "", false, window)
	addEventHandler("onClientGUIClick", Recorder.shadeButton, Curve.getPick("landing"), false)
	Curve.setPicker("landing", function(element) shade = element end)
	Recorder.startBox = guiCreateCheckBox(265, 116, 220, 20, "Use as start of the next curve", true, false, window)
	for i, name in ipairs({"height", "forward", "turn"}) do
		local x = 15 + (i - 1) * 160
		Curve.createLabel(x, 152, 60, ({"Lower", "Forward", "Turn"})[i], window)
		Curve.createField(x + 65, 150, window, function() return options[name] end, function(value) options[name] = value end)
	end
	Recorder.status = Curve.createLabel(15, 197, 470, "", window)
	Recorder.button = guiCreateButton(125, 236, 250, 25, "Place the shade", false, window)
	Theme.setPrimary(Recorder.button)
	addEventHandler("onClientGUIClick", Recorder.button, function()
		if not landing then return outputChatBox("#FF2525[AMT Extended+]: #FFFFFF" .. guiGetText(Recorder.status), 255, 25, 25, true) end
		local pose = table.concat(landing.pose, " ")
		if pose == placedPose then return outputChatBox("#FF2525[AMT Extended+]: #FFFFFFThe shade is already there.", 255, 25, 25, true) end
		Curve.send(shade, {landing.pose}, "landing", {pose = pose, forward = landing.forward})
	end, false)
	table.insert(Curve.onNames, function(picking)
		Theme.setActive(Recorder.shadeButton, picking == "landing")
		guiSetText(Recorder.shadeButton, picking == "landing" and "Click on a shade to copy..." or "Shade: " .. (isElement(shade) and getElementID(shade) or "select"))
	end)
end

local placed
Curve.onCreated.landing = function(elements, request)
	placedPose, placed = request.pose, elements[1]
	if guiCheckBoxGetSelected(Recorder.startBox) then Curve.setStart(elements[1], request.forward) end
end

addEvent("onClientElementDestroyed", true)
addEventHandler("onClientElementDestroyed", root, function()
	if source == placed then placedPose, placed = nil, nil end
end)

-- The shade touches the wheels, its long side points where the car points
local function getLanding()
	local half = Curve.getHalfSize(shade)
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
		if before and M.len(M.sub(point, before)) < 30 then Curve.drawLine(before, point, tocolor(255, 200, 40, 220), 0.6) end
		before = point
	end
end

addEventHandler("onClientRender", root, function()
	if not isAMTWindowOpen(5) then return end
	landing = nil
	guiSetText(Recorder.playButton, playing and "Pause" or "Play")
	guiSetText(Recorder.length, string.format("of %.1f seconds", getLength() / 1000))
	local problem
	if recording or isPlaying(localPlayer) then
		problem = recording and "Recording. Press M to stop." or "Press N to record your drive."
	elseif #frames == 0 then
		problem = "Nothing recorded. Press N while you drive in the test mode."
	else
		if not shown then show() end
		drawFlight()
		if not isElement(shade) or getElementDimension(shade) ~= getElementDimension(localPlayer) then
			problem = "Select a shade, a copy of it is placed under the car."
		elseif playing then
			problem = "Pause where the car should land."
		else
			landing = getLanding()
		end
	end
	guiSetText(Recorder.status, problem or "The shade is placed below the wheels, in the angle of the car.")
	if landing and table.concat(landing.pose, " ") ~= placedPose then
		Curve.showPreview(shade, {landing.pose})
	else
		Curve.clearPreview()
	end
end)
