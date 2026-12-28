local screen_width, screen_height = guiGetScreenSize()
local PI = math.pi
local FOV = 0.01 -- Size of image relative to 3d distance
local THIN = 0.25 -- half the thickness (m) below which a side does not count for the number of objects
local MIN_RADIUS = 1 -- Minimal allowed radius to generate with
local generate = true -- handle generate/save button
local hElements = {}
local oldX, oldY, oldZ = 0, 0, 0 -- get difference between rotation when rotating
local currentWindow = 1
local elementList = {}
local duplicateElement = {}
local selectingElement = nil
local shownKey, duplicatedKey, duplicatedLast -- what the preview of the duplicator shows, and what was already duplicated
local IMAGE_NAMES = {"Up", "Down", "Left", "Right", "Forward", "Backward"}
-- Objects that stand upright in the normal directions: {center, direction} (from AMT Extended)
local SPECIAL_DIRECTIONS = {[7657] = {6, 1}, [982] = {6, 1}}
local previewElements = {}
local rotationDisabled = false
local selectedElement = nil

local gui = {}
local img = {}
local KEY = {}

addEventHandler("onClientResourceStart", getResourceRootElement(getThisResource()),
function()
	outputChatBox("#3c00ffAMT Extended+ #FFFFFF- Press F7 to toggle (based on AMT by Arezu and Rextox)", 255, 25, 25, true)
	outputChatBox("Type /des to undo, n to start recording/playing, and m to stop.", 255, 255, 255, true)
	
	gui[1] = {}
	gui[1].window_width = 500
	gui[1].window_height = gui[1].window_width * 0.5625
	gui[1].window_x = screen_width - gui[1].window_width
	gui[1].window_y = screen_height - gui[1].window_height
	gui[1].window_title = "AMT Extended+"
	gui[1].window = guiCreateWindow(gui[1].window_x, gui[1].window_y, gui[1].window_width, gui[1].window_height, gui[1].window_title, false)
	guiWindowSetMovable(gui[1].window, false)
	guiWindowSetSizable(gui[1].window, false)
	
	gui[2] = {}
	gui[2].window_width = 500
	gui[2].window_height = gui[2].window_width * 0.5625
	gui[2].window_x = screen_width - gui[2].window_width
	gui[2].window_y = screen_height - gui[2].window_height
	gui[2].window_title = "AMT Extended+"
	gui[2].window = guiCreateWindow(gui[2].window_x, gui[2].window_y, gui[2].window_width, gui[2].window_height, gui[2].window_title, false)
	guiWindowSetMovable(gui[2].window, false)
	guiWindowSetSizable(gui[2].window, false)
	
	gui[3] = {}
	gui[3].window_width = 500
	gui[3].window_height = gui[3].window_width * 0.5625
	gui[3].window_x = screen_width - gui[3].window_width
	gui[3].window_y = screen_height - gui[3].window_height
	gui[3].window_title = "AMT Extended+"
	gui[3].window = guiCreateWindow(gui[3].window_x, gui[3].window_y, gui[3].window_width, gui[3].window_height, gui[3].window_title, false)
	guiWindowSetMovable(gui[3].window, false)
	guiWindowSetSizable(gui[3].window, false)
	
	for i = 4, 5 do
		gui[i] = {window = guiCreateWindow(gui[1].window_x, gui[1].window_y, gui[1].window_width, gui[1].window_height, gui[1].window_title, false)}
		guiWindowSetMovable(gui[i].window, false)
		guiWindowSetSizable(gui[i].window, false)
	end
	
	-- Only visible in the old design
	gui.generate_background = guiCreateStaticImage(0, 0, gui[1].window_width, gui[1].window_height, "img/generator_background.png", false, gui[1].window)
	gui.tab_panel = guiCreateTabPanel(0, 0, gui[1].window_width, gui[1].window_height, false, gui[1].window)
	guiSetEnabled(gui.generate_background, false)
	guiSetEnabled(gui.tab_panel, false)
	
	
	gui[1].title = guiCreateLabel(0, 0, 100, 50, "Generator", false, gui[1].window)
	local textExtent = guiLabelGetTextExtent(gui[1].title)
	guiSetPosition(gui[1].title, gui[1].window_width/2 - textExtent/2, 25, false)
	guiSetEnabled(gui[1].title, false)
	guiBringToFront(gui[1].title)
	guiSetFont(gui[1].title, "default-bold-small")
	
	gui[2].title = guiCreateLabel(0, 0, 100, 50, "Duplicator", false, gui[2].window)
	local textExtent = guiLabelGetTextExtent(gui[2].title)
	guiSetPosition(gui[2].title, gui[2].window_width/2 - textExtent/2, 25, false)
	guiSetEnabled(gui[2].title, false)
	guiBringToFront(gui[2].title)
	guiSetFont(gui[2].title, "default-bold-small")
	
	gui[3].title = guiCreateLabel(0, 0, 100, 50, "Curve", false, gui[3].window)
	local textExtent = guiLabelGetTextExtent(gui[3].title)
	guiSetPosition(gui[3].title, gui[3].window_width/2 - textExtent/2, 25, false)
	guiSetEnabled(gui[3].title, false)
	guiBringToFront(gui[3].title)
	guiSetFont(gui[3].title, "default-bold-small")
	
	
	for i, title in pairs({[4] = "Along the curve", [5] = "Recorder"}) do
		gui[i].title = guiCreateLabel(0, 0, 100, 50, title, false, gui[i].window)
		local textExtent = guiLabelGetTextExtent(gui[i].title)
		guiSetPosition(gui[i].title, gui[1].window_width/2 - textExtent/2, 25, false)
		guiSetEnabled(gui[i].title, false)
		guiSetFont(gui[i].title, "default-bold-small")
	end
	
	gui.loops_label_title = "Loops:"
	gui.loops_label_width = 40
	gui.loops_label_height = 20
	gui.loops_label_x = 25
	gui.loops_label_y = 50
	gui.loops_label = guiCreateLabel(gui.loops_label_x, gui.loops_label_y, gui.loops_label_width, gui.loops_label_height, gui.loops_label_title, false, gui[1].window)
	guiSetEnabled(gui.loops_label, false)
	gui.loops_field_width = 50
	gui.loops_field_height = 20
	gui.loops_field_x = gui.loops_label_x + gui.loops_label_width
	gui.loops_field_y = gui.loops_label_y
	gui.loops_field = guiCreateEdit(gui.loops_field_x, gui.loops_field_y, gui.loops_field_width, gui.loops_field_height, "1", false, gui[1].window)
	guiSetProperty(gui.loops_field, "ValidationString", "^[0-9%.%-]*$")
	
	gui.radius_label_title = "Radius:"
	gui.radius_label_width = 40
	gui.radius_label_height = 20
	gui.radius_label_x = gui.loops_field_x + gui.loops_field_width + 15
	gui.radius_label_y = gui.loops_label_y
	gui.radius_label = guiCreateLabel(gui.radius_label_x, gui.radius_label_y, gui.radius_label_width, gui.radius_label_height, gui.radius_label_title, false, gui[1].window)
	guiSetEnabled(gui.radius_label, false)
	gui.radius_field_width = 60
	gui.radius_field_height = 20
	gui.radius_field_x = gui.radius_label_x + gui.radius_label_width
	gui.radius_field_y = gui.radius_label_y
	gui.radius_field = guiCreateEdit(gui.radius_field_x, gui.radius_field_y, gui.radius_field_width, gui.radius_field_height, "50", false, gui[1].window)
	guiSetProperty(gui.radius_field, "ValidationString", "^[0-9%.%-]*$")
	
	gui.objects_label_title = "Objects:"
	gui.objects_label_width = 50
	gui.objects_label_height = 20
	gui.objects_label_x = gui.loops_label_x
	gui.objects_label_y = gui.loops_label_y + gui.loops_label_height + 15
	gui.objects_label = guiCreateLabel(gui.objects_label_x, gui.objects_label_y, gui.objects_label_width, gui.objects_label_height, gui.objects_label_title, false, gui[1].window)
	guiSetEnabled(gui.objects_label, false)
	gui.objects_field_width = 60
	gui.objects_field_height = 20
	gui.objects_field_x = gui.objects_label_x + gui.objects_label_width
	gui.objects_field_y = gui.objects_label_y
	gui.objects_field = guiCreateEdit(gui.objects_field_x, gui.objects_field_y, gui.objects_field_width, gui.objects_field_height, "50", false, gui[1].window)
	guiSetProperty(gui.objects_field, "ValidationString", "^[0-9%.%-]*$")
	guiSetEnabled(gui.objects_field, false)
	gui.objects_times_label = guiCreateLabel(gui.objects_field_x + gui.objects_field_width + 5, gui.objects_field_y, 50, 25, "x", false, gui[1].window)
	guiSetEnabled(gui.objects_times_label, false)
	gui.objects_times_field = guiCreateEdit(gui.objects_field_x + gui.objects_field_width + 15, gui.objects_field_y, gui.objects_field_width, gui.objects_field_height, "1", false, gui[1].window)
	guiSetProperty(gui.objects_times_field, "ValidationString", "^[0-9%.%-]*$")
	
	gui.objects_auto_title = "Autocount objects"
	gui.objects_auto_width = 130
	gui.objects_auto_height = 20
	gui.objects_auto_x = gui.loops_label_x
	gui.objects_auto_y = gui.objects_label_y + gui.objects_label_height + 5
	gui.objects_auto_box = guiCreateCheckBox(gui.objects_auto_x, gui.objects_auto_y, gui.objects_auto_width, gui.objects_auto_height, gui.objects_auto_title, true, false, gui[1].window)
	
	gui.offset_label_title = "Offset:"
	gui.offset_label_width = 50
	gui.offset_label_height = 20
	gui.offset_label_x = gui.loops_label_x
	gui.offset_label_y = gui.objects_auto_y + gui.objects_auto_height + 5
	gui.offset_label = guiCreateLabel(gui.offset_label_x, gui.offset_label_y, gui.offset_label_width, gui.offset_label_height, gui.offset_label_title, false, gui[1].window)
	guiSetEnabled(gui.offset_label, false)
	gui.offset_field_width = 60
	gui.offset_field_height = 20
	gui.offset_field_x = gui.offset_label_x + gui.offset_label_width
	gui.offset_field_y = gui.offset_label_y
	gui.offset_field = guiCreateEdit(gui.offset_field_x, gui.offset_field_y, gui.offset_field_width, gui.offset_field_height, "100", false, gui[1].window)
	guiSetProperty(gui.offset_field, "ValidationString", "^[0-9%.%-]*$")
	--addEventHandler("onClientGUIChanged", gui.offset_field, alterGeneration, false)
	
	gui.limit_label = guiCreateLabel(25, 165, 235, 20, "", false, gui[1].window)
	guiLabelSetColor(gui.limit_label, 255, 80, 80)
	guiSetEnabled(gui.limit_label, false)
	
	gui.additional_label = guiCreateLabel(300, 50, 125, 20, "Additional rotation:", false, gui[1].window)
	guiSetEnabled(gui.additional_label, false)
	
	gui.additional_rotX_label = guiCreateLabel(270, 65, 50, 20, "rotX:", false, gui[1].window)
	guiSetEnabled(gui.additional_rotX_label, false)
	gui.additional_rotX_field = guiCreateEdit(270, 80, 50, 20, "0", false, gui[1].window)
	guiSetProperty(gui.additional_rotX_field, "ValidationString", "^[0-9%.%-]*$")
	addEventHandler("onClientGUIChanged", gui.additional_rotX_field, alterGeneration, false)
	
	gui.additional_rotY_label = guiCreateLabel(340, 65, 50, 20, "rotY:", false, gui[1].window)
	guiSetEnabled(gui.additional_rotY_label, false)
	gui.additional_rotY_field = guiCreateEdit(340, 80, 50, 20, "0", false, gui[1].window)
	guiSetProperty(gui.additional_rotY_field, "ValidationString", "^[0-9%.%-]*$")
	addEventHandler("onClientGUIChanged", gui.additional_rotY_field, alterGeneration, false)
	
	gui.additional_rotZ_label = guiCreateLabel(410, 65, 50, 20, "rotZ:", false, gui[1].window)
	guiSetEnabled(gui.additional_rotZ_label, false)
	gui.additional_rotZ_field = guiCreateEdit(410, 80, 50, 20, "0", false, gui[1].window)
	guiSetProperty(gui.additional_rotZ_field, "ValidationString", "^[0-9%.%-]*$")
	addEventHandler("onClientGUIChanged", gui.additional_rotZ_field, alterGeneration, false)
	
	--gui.additional_auto = guiCreateCheckBox(270, 110, 150, 20, "auto calculate rotation", false, false, gui[1].window)
	
	gui.conrot_label = guiCreateLabel(300, 140, 125, 20, "Continuous rotation:", false, gui[1].window)
	guiSetEnabled(gui.conrot_label, false)
	
	gui.conrot_rotX_label = guiCreateLabel(270, 155, 50, 20, "rotX:", false, gui[1].window)
	guiSetEnabled(gui.conrot_rotX_label, false)
	gui.conrot_rotX_field = guiCreateEdit(270, 170, 50, 20, "0", false, gui[1].window)
	guiSetProperty(gui.conrot_rotX_field, "ValidationString", "^[0-9%.%-]*$")
	addEventHandler("onClientGUIChanged", gui.conrot_rotX_field, alterGeneration, false)
	
	gui.conrot_rotY_label = guiCreateLabel(340, 155, 50, 20, "rotY:", false, gui[1].window)
	guiSetEnabled(gui.conrot_rotY_label, false)
	gui.conrot_rotY_field = guiCreateEdit(340, 170, 50, 20, "0", false, gui[1].window)
	guiSetProperty(gui.conrot_rotY_field, "ValidationString", "^[0-9%.%-]*$")
	addEventHandler("onClientGUIChanged", gui.conrot_rotY_field, alterGeneration, false)
	
	gui.conrot_rotZ_label = guiCreateLabel(410, 155, 50, 20, "rotZ:", false, gui[1].window)
	guiSetEnabled(gui.conrot_rotZ_label, false)
	gui.conrot_rotZ_field = guiCreateEdit(410, 170, 50, 20, "0", false, gui[1].window)
	guiSetProperty(gui.conrot_rotZ_field, "ValidationString", "^[0-9%.%-]*$")
	addEventHandler("onClientGUIChanged", gui.conrot_rotZ_field, alterGeneration, false)

	-- Turns the whole loop to the side (idea: AMT Extended by farlezz)
	gui.tilt_label = guiCreateLabel(300, 193, 170, 20, "Loop tilt X, Y, Z:", false, gui[1].window)
	guiSetEnabled(gui.tilt_label, false)
	gui.tilt_fields = {}
	for i = 1, 3 do
		gui.tilt_fields[i] = guiCreateEdit(200 + i*70, 210, 50, 20, "0", false, gui[1].window)
		guiSetProperty(gui.tilt_fields[i], "ValidationString", "^[0-9%.%-]*$")
		addEventHandler("onClientGUIChanged", gui.tilt_fields[i], function() previewUpdate() end, false)
	end

	gui.gen_width = gui[1].window_width * 0.5
	gui.gen_height = 25
	gui.gen_x = gui[1].window_width/2 - gui.gen_width/2
	gui.gen_y = gui[1].window_height - gui.gen_height - 20
	gui.gen_title_generate = "Generate!"
	gui.gen_title_save = "Save"
	gui.gen_button = guiCreateButton(gui.gen_x, gui.gen_y, gui.gen_width, gui.gen_height, gui.gen_title_generate, false, gui[1].window)
	Theme.setPrimary(gui.gen_button)
	addEventHandler("onClientGUIClick", gui.gen_button, startGenerating, false)
	
	-- Arrows to change the window
	for i = 1, #gui do
		for x, step in pairs({[140] = -1, [340] = 1}) do
			local arrow = guiCreateButton(x, 25, 20, 20, step < 0 and "<" or ">", false, gui[i].window)
			addEventHandler("onClientGUIClick", arrow, function() setWindow((i - 1 + step) % #gui + 1) end, false)
			Theme.setArrow(arrow, step < 0 and 180 or 0)
		end
		Theme.addSwitch(guiCreateButton(400, 25, 85, 20, "", false, gui[i].window))
		Theme.setTitle(gui[i].title)
	end
	
	addEventHandler("onClientGUIClick", getRootElement(), editFieldHandle)
	for _, field in ipairs({gui.radius_field, gui.offset_field, gui.loops_field, gui.objects_field, gui.objects_times_field}) do
		addEventHandler("onClientGUIChanged", field, updateAMTFields, false)
	end
	bindKey("F7", "up", 
	function()
		local visible = not guiGetVisible(gui[currentWindow].window)
		guiSetVisible(gui[currentWindow].window, visible)
		if visible and currentWindow == 1 then
			previewUpdate()
		elseif not visible then
			closeTools()
		end
	end)
	
	local element1_width = gui[2].window_width*0.5
	local element1_height = 25
	gui.element1 = guiCreateButton(gui[2].window_width/2 - element1_width/2, 100 - element1_height/2, element1_width, element1_height, "Select 1st element", false, gui[2].window)
	addEventHandler("onClientGUIClick", gui.element1, 
		function()
			guiSetText(source, "Press on element to select...")
			selectingElement = source
		end, false)
	
	local element2_width = gui[2].window_width*0.5
	local element2_height = 25
	gui.element2 = guiCreateButton(gui[2].window_width/2 - element2_width/2, 150 - element2_height/2, element2_width, element2_height, "Select 2nd element", false, gui[2].window)
	addEventHandler("onClientGUIClick", gui.element2, 
		function()
			guiSetText(source, "Press on element to select...")
			selectingElement = source
		end, false)
		
	local amount_width = 75
	local amount_height = 20
	gui.dup_amount = guiCreateEdit(gui[2].window_width/2 - amount_width/2, 190, amount_width, amount_height, "5", false, gui[2].window)
	gui.dup_amount_title = guiCreateLabel(gui[2].window_width/2 - amount_width - 10, 190, 100, 25, "Copies: ", false, gui[2].window)
	guiSetEnabled(gui.dup_amount_title, false)
	
	gui.dup_arc = guiCreateCheckBox(320, 190, 150, 20, "Follow the arc", true, false, gui[2].window)
	
	gui.dup_button = guiCreateButton(gui.gen_x, gui.gen_y, gui.gen_width, gui.gen_height, "Duplicate", false, gui[2].window)
	Theme.setPrimary(gui.dup_button)
	addEventHandler("onClientGUIClick", gui.dup_button, 
		function()
			local list, reason = getDuplicatorList()
			if not list then return outputChatBox("#FF2525[AMT Extended+]: #FFFFFF"..reason, 255, 25, 25, true) end
			duplicatedKey = getDuplicatorKey()
			triggerServerEvent("onClientRequestDuplicate", getLocalPlayer(), duplicateElement[1], duplicateElement[2], list)
		end, false)
		

	Curve.create(gui[3].window)
	Along.create(gui[4].window)
	Recorder.create(gui[5].window)
	for i = 1, #gui do Theme.add(gui[i].window) end
	Theme.start()
	setWindow(1)
	
	--guiSetInputMode("no_binds")
	
	-- Direction images for choosing direction
	img.src = "img/cimg.png"
	img.nonSelectedColor = tocolor(255, 255, 255, 255)
	img.selectedCenterColor = tocolor(255, 0, 0, 255)
	img.selectedDirColor = tocolor(0, 255, 0, 255)
	img.selectedCenter = 1 -- Select top as default
	img.selectedDir = 5 -- Select forward as default
	img.dist = 50 -- default distance from object to draw
	img.diameter = 100 -- original width and height of the image
	
	
	-- Key settings, also settings for radius and images distance
	KEY.LARGER_RADIUS = "arrow_u"
	KEY.SMALLER_RADIUS = "arrow_d"
	KEY.RADIUS_CHANGE_SPEED = 1
end)

function setWindow(window)
	for i = 1, #gui do
		if(gui[i].window ~= nil)then
			if(i == window)then
				guiSetVisible(gui[i].window, true)
			else
				guiSetVisible(gui[i].window, false)
			end
		end
	end
	currentWindow = window
	closeTools()
	if window == 1 then previewUpdate() end
end

function isAMTWindowOpen(window)
	return currentWindow == window and gui[window] ~= nil and guiGetVisible(gui[window].window)
end

function getAMTWindow(window)
	return gui[window].window
end

-- Remove everything that must not stay when a window is closed or changed
function closeTools()
	removePreview()
	Curve.hide()
	shownKey = nil
	if selectingElement then
		guiSetText(selectingElement, selectingElement == gui.element1 and "Select 1st element" or "Select 2nd element")
		selectingElement = nil
	end
end

function removePreview()
	for i = 1, #previewElements do
		if(isElement(previewElements[i]))then
			if(exports.editor_main:getSelectedElement() == previewElements[i])then
				exports.editor_main:dropElement()
			end
			destroyElement(previewElements[i])
		end
	end
	previewElements = {}
end


-- Get selected element from editor_main and only save when new element has been selected.
addEventHandler("onClientRender", getRootElement(),
function()
	if(not guiGetVisible(gui[currentWindow].window) or currentWindow ~= 1)then return end
	if(getKeyState(KEY.LARGER_RADIUS))then
		triggerEvent("onAMTKeyPress", getLocalPlayer(), KEY.LARGER_RADIUS)
	end
	if(getKeyState(KEY.SMALLER_RADIUS))then
		triggerEvent("onAMTKeyPress", getLocalPlayer(), KEY.SMALLER_RADIUS)
	end
	local element = exports.editor_main:getSelectedElement()
	if(element ~= false and element ~= selectedElement and getElementType(element) == "object")then
		selectedElement = element
		if(not img[selectedElement])then
			img[selectedElement] = {}
			img[selectedElement].dist = 50 -- distance from object to image
			local special = SPECIAL_DIRECTIONS[getElementModel(selectedElement)]
			img[selectedElement].selectedCenter = special and special[1] or img.selectedCenter
			img[selectedElement].selectedDir = special and special[2] or img.selectedDir
			
			-- 1: UP
			-- 2: DOWN
			-- 3: LEFT
			-- 4: RIGHT
			-- 5: FORWARD
			-- 6: BACKWARD
			for i = 1, 6 do
				img[selectedElement][i] = {}
				img[selectedElement][i].diameter = img.diameter -- width and height of the image
				img[selectedElement][i].x = 0
				img[selectedElement][i].y = 0
			end
			
			-- Direction data
			img[selectedElement][1].dirX = 0
			img[selectedElement][1].dirY = 0
			img[selectedElement][1].dirZ = 1
			
			img[selectedElement][2].dirX = 0
			img[selectedElement][2].dirY = 0
			img[selectedElement][2].dirZ = -1
			
			img[selectedElement][3].dirX = -1
			img[selectedElement][3].dirY = 0
			img[selectedElement][3].dirZ = 0
			
			img[selectedElement][4].dirX = 1
			img[selectedElement][4].dirY = 0
			img[selectedElement][4].dirZ = 0
			
			img[selectedElement][5].dirX = 0
			img[selectedElement][5].dirY = 1
			img[selectedElement][5].dirZ = 0
			
			img[selectedElement][6].dirX = 0
			img[selectedElement][6].dirY = -1
			img[selectedElement][6].dirZ = 0
		end
		outputDebugString("AMT: New element selected.")
		local dist = tonumber(guiGetText(gui.radius_field)) or 50
		if(img[selectedElement] ~= nil)then
			dist = img[selectedElement].dist
		end
		--img[selectedElement].dist = tonumber(dist)
		guiSetText(gui.radius_field, tostring(dist))
		updateAutocount()
		guiSetText(gui.objects_times_field, "1")
		previewUpdate()
	end
	if(selectedElement ~= nil and guiGetVisible(gui[currentWindow].window))then
		-- if the selected element gets deleted by a resource(editor is stopped, etc)
		if(not isElement(selectedElement))then
			selectedElement = nil
			return false
		end
		local camX, camY, camZ, tarX, tarY, tarZ = getCameraMatrix()
		local s = selectedElement
		for i = 1, 6 do
			local distX, distY, distZ = img[s][i].dirX, img[s][i].dirY, img[s][i].dirZ
			local x, y, z = getTransformedElementPosition(selectedElement, distX, distY, distZ)
			local dx = camX - x
			local dy = camY - y
			local dz = camZ - z
			local dist = math.sqrt(dx*dx + dy*dy + dz*dz)
			img[s][i].dist = dist
		end
		local posX, posY, posZ = getElementPosition(selectedElement)
		for i = 1, 6 do
			local index = i
			local distX, distY, distZ = img[s][index].dirX*img[s].dist, img[s][index].dirY*img[s].dist, img[s][index].dirZ*img[s].dist
			local x, y, z = getTransformedElementPosition(selectedElement, distX, distY, distZ)
			local x2, y2, z2 = getTransformedElementPosition(selectedElement, distX*1.001, distY*1.001, distZ*1.001)
			if(x ~= false and x2 ~= false)then
				dxDrawLine3D(posX, posY, posZ, x, y, z, Theme.isDark() and tocolor(205, 205, 212, 170) or tocolor(46, 173, 232, 255), Theme.isDark() and 8 or 20, false, 10.0)
				sx, sy, sz = getScreenFromWorldPosition(x, y, z)
				sx2, sy2, sz2 = getScreenFromWorldPosition(x2, y2, z2)
				if(sx ~= false and sx2 ~= false)then
					local rot = -math.deg(math.atan2(sx - sx2, sy - sy2)) - 90
					local color = img.nonSelectedColor
					if(i == img[s].selectedCenter)then
						color = img.selectedCenterColor
					end
					if(i == img[s].selectedDir)then
						color = img.selectedDirColor
					end
					img[s][index].x, img[s][index].y, img[s][index].diameter, img[s][index].diameter = dxDrawImage3D(x, y, z, img.diameter, img.diameter, img.src, rot, 0, 0, color, false)
					drawImageName(img[s][index], IMAGE_NAMES[index])
				end
			end
		end
	end
end)

function tableMax(tab)
	local max = tab[1]
	local maxIndex = 1
	for i = 1, #tab do
		if(tab[i] > max)then
			max = tab[i]
			maxIndex = i
		end
	end
	return maxIndex
end

-- Say what the picture is for when the mouse is over it
function drawImageName(image, name)
	if not isCursorShowing() or not image.x then return end
	local mouseX, mouseY = getCursorPosition()
	local radius = image.diameter/2
	local x, y = image.x + radius, image.y + radius
	if math.sqrt((mouseX*screen_width - x)^2 + (mouseY*screen_height - y)^2) > radius then return end
	local text = name.." - left click: center, middle click: direction"
	local width = dxGetTextWidth(text, 1, "default-bold")
	dxDrawRectangle(x - width/2 - 6, y - radius - 22, width + 12, 18, tocolor(0, 0, 0, 190))
	dxDrawText(text, x - width/2, y - radius - 21, x + width/2, y - radius - 5, tocolor(255, 255, 255), 1, "default-bold", "center", "center")
end

function dxDrawImage3D(x, y, z, width, height, src, rot, px, py, color, postGUI)
	local camX, camY, camZ, tarX, tarY, tarZ = getCameraMatrix()
	local dx, dy, dz, dist = 0
	dx = camX - x
	dy = camY - y
	dz = camZ - z
	dist = math.sqrt(dx*dx + dy*dy + dz*dz)
	x, y, z = getScreenFromWorldPosition(x, y, z)
	if(x == false)then return end
	width = width / (dist * FOV)
	height = height / (dist * FOV)
	x = x - width/2
	y = y - height/2
	dxDrawImage(x, y, width, height, src, rot, px, py, color, postGUI)
	return x, y, width, height
end

addEventHandler("onClientClick", getRootElement(),
function(button, state, absX, absY, worldX, worldY, worldZ, element)
	-- The images are only there while the window is open
	if(not guiGetVisible(gui[currentWindow].window))then return end
	if(state == "down" and button == "left" and selectingElement)then
		if(element)then
			if(selectingElement == gui.element1)then
				duplicateElement[1] = element
			elseif(selectingElement == gui.element2)then
				duplicateElement[2] = element
			end
			guiSetText(selectingElement, getElementID(element))
			selectingElement = nil
		else
			if(selectingElement == gui.element1)then
				guiSetText(selectingElement, "Select 1st element")
			elseif(selectingElement == gui.element2)then
				guiSetText(selectingElement, "Select 2nd element")
			end
			selectingElement = nil
		end
	end
	-- If element is not streamed, then dont care if player presses on image or not.
	if(state ~= "up" or currentWindow ~= 1 or not isElement(selectedElement) or not img[selectedElement])then return end
	for i = 1, 6 do
		local dx = absX - (img[selectedElement][i].x + img[selectedElement][i].diameter/2)
		local dy = absY - (img[selectedElement][i].y + img[selectedElement][i].diameter/2)
		local dist = math.sqrt(dx*dx + dy*dy)
		if(dist <= img[selectedElement][i].diameter/2)then
			triggerEvent("onClientAMTImageClick", getLocalPlayer(), i, button)
			return false
		end
	end
end)

addEvent("onAMTKeyPress", true)
addEventHandler("onAMTKeyPress", getRootElement(),
function(button)
	-- AMT has selected element, but not the editor (when object has once been marked, but then deselected)
	if(exports.editor_main:getSelectedElement() == false and selectedElement ~= nil)then
		local s = selectedElement
		if(button == KEY.LARGER_RADIUS)then
			img[s].dist = img[s].dist + KEY.RADIUS_CHANGE_SPEED
		end
		if(button == KEY.SMALLER_RADIUS)then
			img[s].dist = img[s].dist - KEY.RADIUS_CHANGE_SPEED
		end
		if(img[s].dist < MIN_RADIUS)then
			img[s].dist = MIN_RADIUS
		end
		guiSetText(gui.radius_field, tostring(img[s].dist))
		updateAutocount()
	end
end)

addEvent("onClientAMTImageClick", true)
addEventHandler("onClientAMTImageClick", getRootElement(),
function(imgIndex, button)
	-- source is the player that clicked on AMTImage (always local player)
	local s = selectedElement
	if(button == "left")then
		-- When player selectes center and selected dir is not in allowed direction, then set
		-- selected direction to another
		if(imgIndex == 1 or imgIndex == 2)then
			if(img[s].selectedDir == 1 or img[s].selectedDir == 2)then
				img[s].selectedDir = 5
			end
		end
		if(imgIndex == 3 or imgIndex == 4)then
			if(img[s].selectedDir == 3 or img[s].selectedDir == 4)then
				img[s].selectedDir = 1
			end
		end
		if(imgIndex == 5 or imgIndex == 6)then
			if(img[s].selectedDir == 5 or img[s].selectedDir == 6)then
				img[s].selectedDir = 1
			end
		end
		img[s].selectedCenter = imgIndex
		outputDebugString("AMT: center point set to "..imgIndex)
	end
	if(button == "middle")then
		if(img[s].selectedCenter == 1 or img[s].selectedCenter == 2)then
			if(imgIndex == 1 or imgIndex == 2)then return end
		end
		if(img[s].selectedCenter == 3 or img[s].selectedCenter == 4)then
			if(imgIndex == 3 or imgIndex == 4)then return end
		end
		if(img[s].selectedCenter == 5 or img[s].selectedCenter == 6)then
			if(imgIndex == 5 or imgIndex == 6)then return end
		end
		img[s].selectedDir = imgIndex
		outputDebugString("AMT: direction point set to "..imgIndex)
	end
	updateAutocount()
	previewUpdate()
end)

function updateAMTFields()
	if(not isAMTWindowOpen(1) or not isElement(selectedElement) or not img[selectedElement])then return end
	local auto = guiCheckBoxGetSelected(gui.objects_auto_box)
	if(source == gui.radius_field)then
		local number = tonumber(guiGetText(source))
		if(number ~= nil)then
			img[selectedElement].dist = math.max(number, MIN_RADIUS)
		end
	end
	if(auto and source == gui.objects_field)then return end -- set by updateAutocount
	if(auto)then
		updateAutocount()
	else
		previewUpdate()
	end
end

-- Update autocount object edit field if its enabled
function updateAutocount()
	if(not isElement(selectedElement) or not img[selectedElement] or not guiCheckBoxGetSelected(gui.objects_auto_box))then return end
	local radius = tonumber(guiGetText(gui.radius_field))
	if not radius then return end
	local dir = img[selectedElement].selectedDir
	local length = getElementLength(selectedElement, dir <= 2 and "z" or dir <= 4 and "x" or "y")
	if not length then return end
	local objects = tostring(math.max(1, math.ceil(length*radius)))
	if(guiGetText(gui.objects_field) ~= objects)then
		guiSetText(gui.objects_field, objects)
	end
	previewUpdate()
end

-- Objects per meter of radius that are needed to close a circle
function getElementLength(element, side)
	local minX, minY, minZ, maxX, maxY, maxZ = getElementBoundingBox(element)
	if not minX then return false end -- the model is not loaded yet
	local half = {x = (maxX - minX)/2, y = (maxY - minY)/2, z = (maxZ - minZ)/2}
	local size = half[side]
	if(size < THIN)then
		-- A gate or a wall that stands across the way: thousands would fit one behind the other.
		-- Take the next bigger side for the distance instead
		local other = math.huge
		for _, value in pairs(half) do
			if(value >= THIN)then other = math.min(other, value) end
		end
		size = other < math.huge and other or math.max(half.x, half.y, half.z, 0.05)
	end
	return PI/size
end

function editFieldHandle()
	-- source is the gui element
	if(source == gui.objects_auto_box)then
		local selected = guiCheckBoxGetSelected(gui.objects_auto_box)
		guiSetEnabled(gui.objects_field, (not selected))
		if(selected)then updateAutocount() end
	end
end

-- Start generating loop/wallride etc...
function startGenerating()
	if(generate)then
		if(not isElement(selectedElement) or not img[selectedElement])then
			outputChatBox("[AMT Extended+]: No element has been selected!", 255, 25, 25)
			return false
		end
		local loops = tonumber(guiGetText(gui.loops_field))
		local radius = tonumber(guiGetText(gui.radius_field))
		local objects = getObjectCount()
		local offset = tonumber(guiGetText(gui.offset_field))
		if not loops or not radius or not objects or not offset then
			outputChatBox("[AMT Extended+]: error in number value in edit fields!", 255, 25, 25)
			return false
		end
		--radius = math.floor(radius)
		if(radius < MIN_RADIUS)then
			outputChatBox("[AMT Extended+]: Radius is less than minimal allowed radius ("..MIN_RADIUS..")", 255, 25, 25)
			return false
		end
		--objects = math.floor(objects*times)
		if(loops > 0 and getLoopCount(objects, loops) > MAX_OBJECTS)then
			outputChatBox("[AMT Extended+]: More than "..MAX_OBJECTS.." objects are not possible at once.", 255, 25, 25)
			return false
		end
		if(loops <= 0 or objects <= 0)then
			outputChatBox("[AMT Extended+]: loops and/or objects cant be less or equal to 0", 255, 25, 25)
			return false
		end
		outputDebugString("AMT: Generating...")
		local rotX, rotY, rotZ = getElementRotation(selectedElement)
		triggerServerEvent("onRequestGenerate", getLocalPlayer(), selectedElement, rotX, rotY, rotZ, loops, radius, objects, offset, img[selectedElement].selectedCenter, img[selectedElement].selectedDir, getTilt())
		guiSetText(gui.gen_button, gui.gen_title_save)
		generate = false
	else
		outputDebugString("AMT: saving...")
		local list = {}
		for i = 0, #hElements do
			-- 0 is the object the loop was made of, it was rotated as well
			local element = i == 0 and hElements[1] and hElements[1].source or i > 0 and hElements[i].element
			if(isElement(element))then
				local x, y, z = getElementPosition(element)
				list[#list+1] = {element, x, y, z, getElementRotation(element)}
			end
		end
		triggerServerEvent("onRequestUpdateElements", getLocalPlayer(), list, true)
		hElements = {}
		guiSetText(gui.gen_button, gui.gen_title_generate)
		generate = true
		guiSetText(gui.additional_rotX_field, "0")
		guiSetText(gui.additional_rotY_field, "0")
		guiSetText(gui.additional_rotZ_field, "0")
		
		guiSetText(gui.conrot_rotX_field, "0")
		guiSetText(gui.conrot_rotY_field, "0")
		guiSetText(gui.conrot_rotZ_field, "0")
	end
end

-- Recieve new elements from server to handle
addEvent("sendBackRequestedElements", true)
addEventHandler("sendBackRequestedElements", getRootElement(),
function(elements)
	outputDebugString("AMT: client handle elements changed.")
	if(#elements == 0)then
		resetGenerator()
		return
	end
	hElements = elements
	local index = #elementList + 1
	elementList[index] = {}
	local list = {}
	for i = 1, #hElements do
		local element = hElements[i]
		elementList[index][i] = element.element
		local x, y, z = getElementPosition(element.source)
		local posX, posY, posZ = getTransformedPosition(x, y, z, element.sourceX, element.sourceY, element.sourceZ, element.posX, element.posY, element.posZ)
		list[i] = {element.element, posX, posY, posZ, addUserRotation(element.rotX, element.rotY, element.rotZ, i, #hElements)}
	end
	alterGeneration()
	triggerServerEvent("onRequestUpdateElements", getLocalPlayer(), list)
	exports.editor_main:selectElement(hElements[1].source)
	removePreview()
end)

-- Back to "Generate!"
function resetGenerator()
	-- The selected object was turned together with the others, but that was not saved
	local first = hElements[1]
	if first and isElement(first.source) then setElementRotation(first.source, first.baseX, first.baseY, first.baseZ) end
	hElements = {}
	generate = true
	guiSetText(gui.gen_button, gui.gen_title_generate)
	if(rotationDisabled)then
		exports.move_keyboard:enable()
		rotationDisabled = false
	end
end

-- Handle generation rotation and position change when rotating element
addEventHandler("onClientRender", getRootElement(),
function()
	if #hElements == 0 or generate then return end
	if not isElement(hElements[1].source) then return resetGenerator() end
	
	if not isElementStreamedIn(hElements[1].source) then return end
	local nx, ny, nz = getElementPosition(hElements[1].source)
	local rotate = {}
	rotate.slow = "lalt"
	rotate.fast = "lshift"
	rotate.key = "lctrl"
	rotate.left = "arrow_l"
	rotate.right = "arrow_r"
	rotate.forward = "arrow_u"
	rotate.backward = "arrow_d"
	rotate.upwards = "pgup"
	rotate.downwards = "pgdn"
	--[[
	for i, control in pairs(exports.editor_main:getControls()) do
		--outputChatBox(tostring(control.key))
		if(control.name == "mod_slow_speed")then
			rotate.slow = control.key
		end
		if(control.name == "mod_fast_speed")then
			rotate.fast = control.key
		end
		if(control.name == "mod_rotate")then
			rotate["key"] = control.key
		end
		
		if(control.name == "element_move_right")then
			rotate.right = control.key
		end
		if(control.name == "element_move_left")then
			rotate.left = control.key
		end
		
		if(control.name == "element_move_forward")then
			rotate.forward = control.key
		end
		if(control.name == "element_move_backward")then
			rotate.backward = control.key
		end
		
		if(control.name == "element_move_upwards")then
			rotate.upwards = control.key
		end
		if(control.name == "element_move_downwards")then
			rotate.downwards = control.key
		end
	end
	--]]
	local doRotate = false
	if(getKeyState(rotate.key) and exports.editor_main:getSelectedElement() == hElements[1].source)then
		doRotate = true
		exports.move_keyboard:disable()
		rotationDisabled = true
	elseif(rotationDisabled)then
		exports.move_keyboard:enable()
		rotationDisabled = false
	end
	local rotSlow, rotMedium, rotFast = exports.move_keyboard:getRotateSpeeds()
	local speed = rotMedium
	if(getKeyState(rotate.slow))then
		speed = rotSlow
	end
	if(getKeyState(rotate.fast))then
		speed = rotFast
	end
	-- only check key state once, because it may change under the loop (wont rotate for all object)
	local left, right, forward, backward, upwards, downwards = false, false, false, false, false, false
	
	local diffRotX = tonumber(guiGetText(gui.additional_rotX_field)) or 0
	local diffRotY = tonumber(guiGetText(gui.additional_rotY_field)) or 0
	local diffRotZ = tonumber(guiGetText(gui.additional_rotZ_field)) or 0
	local rotX, rotY, rotZ = getElementRotation(hElements[1].source)
	if(doRotate)then
		if(getKeyState(rotate.forward))then
			forward = true
			rotX, rotY, rotZ = rotateY(rotX, rotY, rotZ, speed)
			diffRotY = diffRotY + speed
		end
		if(getKeyState(rotate.backward))then
			backward = true
			rotX, rotY, rotZ = rotateY(rotX, rotY, rotZ, -speed)
			diffRotY = diffRotY - speed
		end
			
		if(getKeyState(rotate.upwards))then
			upwards = true
			rotX, rotY, rotZ = rotateX(rotX, rotY, rotZ, speed)
			diffRotX = diffRotX + speed
		end
		if(getKeyState(rotate.downwards))then
			downwards = true
			rotX, rotY, rotZ = rotateX(rotX, rotY, rotZ, -speed)
			diffRotX = diffRotX - speed
		end
			
		if(getKeyState(rotate.right))then
			right = true
			rotX, rotY, rotZ = rotateZ(rotX, rotY, rotZ, speed)
			diffRotZ = diffRotZ + speed
		end
		if(getKeyState(rotate.left))then
			left = true
			rotX, rotY, rotZ = rotateZ(rotX, rotY, rotZ, -speed)
			diffRotZ = diffRotZ - speed
		end
		setElementRotation(hElements[1].source, rotX, rotY, rotZ)
	end
	-- Only while rotating with the keys, otherwise nobody could type something like 1.5
	if(doRotate and diffRotX)then
		guiSetText(gui.additional_rotX_field, diffRotX)
	end
	if(doRotate and diffRotY)then
		guiSetText(gui.additional_rotY_field, diffRotY)
	end
	if(doRotate and diffRotZ)then
		guiSetText(gui.additional_rotZ_field, diffRotZ)
	end
	
	for i = 1, #hElements do
		local rotX, rotY, rotZ = getElementRotation(hElements[i].element)
		local posX, posY, posZ = getTransformedPosition(nx, ny, nz, hElements[1].sourceX, hElements[1].sourceY, hElements[1].sourceZ, hElements[i].posX, hElements[i].posY, hElements[i].posZ)
		-- posX, posY, posZ = getTransformedElementPosition(hElements[i].source, hElements[i].posX, hElements[i].posY, hElements[i].posZ)
		setElementPosition(hElements[i].element, posX, posY, posZ)
		if(doRotate)then
			if(forward)then
				rotX, rotY, rotZ = rotateY(rotX, rotY, rotZ, speed)
			end
			if(backward)then
				rotX, rotY, rotZ = rotateY(rotX, rotY, rotZ, -speed)
			end
			
			if(upwards)then
				rotX, rotY, rotZ = rotateX(rotX, rotY, rotZ, speed)
			end
			if(downwards)then
				rotX, rotY, rotZ = rotateX(rotX, rotY, rotZ, -speed)
			end
			
			if(right)then
				rotX, rotY, rotZ = rotateZ(rotX, rotY, rotZ, speed)
			end
			if(left)then
				rotX, rotY, rotZ = rotateZ(rotX, rotY, rotZ, -speed)
			end
			setElementRotation(hElements[i].element, rotX, rotY, rotZ)
		end
	end
end)


-- remove save option if element that was removed is the parent element for the generation
addEvent("onClientElementDestroyed", true)
addEventHandler("onClientElementDestroyed", getRootElement(),
function()
	-- Undone with Ctrl+Z before it was saved
	if(hElements[1] ~= nil and (source == hElements[1].source or source == hElements[#hElements].element))then
		resetGenerator()
	end
	if(source == selectedElement)then
		selectedElement = nil
	end
	if(source == duplicatedLast)then
		duplicatedKey, duplicatedLast, shownKey = nil, nil, nil
	end
end)

addEventHandler("onClientResourceStop", getResourceRootElement(getThisResource()),
function()
	if(rotationDisabled)then exports.move_keyboard:enable() end
end)

function getTransformedElementPosition(element, dx, dy, dz)
	local m = getElementMatrix(element)
	if not m then return false end
	local offX = dx * m[1][1] + dy * m[2][1] + dz * m[3][1] + 1 * m[4][1]
	local offY = dx * m[1][2] + dy * m[2][2] + dz * m[3][2] + 1 * m[4][2]
	local offZ = dx * m[1][3] + dy * m[2][3] + dz * m[3][3] + 1 * m[4][3]
	return offX, offY, offZ
end

function getTransformedPosition(posX, posY, posZ, rotX, rotY, rotZ, dx, dy, dz)
	local m = getMatrix(posX, posY, posZ, rotX, rotY, rotZ)
	if not m then return false end
	local offX = dx * m[1][1] + dy * m[2][1] + dz * m[3][1] + 1 * m[4][1]
	local offY = dx * m[1][2] + dy * m[2][2] + dz * m[3][2] + 1 * m[4][2]
	local offZ = dx * m[1][3] + dy * m[2][3] + dz * m[3][3] + 1 * m[4][3]
	return offX, offY, offZ
end

function getTransformedRotation(element)
	local matrix = getElementMatrix(element)
	if not matrix then return false end
	local rotX = math.deg(math.asin(matrix[2][3]))
	local rotY = math.deg(math.atan2(-matrix[1][3], matrix[3][3]))
	local rotZ = math.deg(math.atan2(-matrix[2][1], matrix[2][2]))
	return rotX, rotY, rotZ
end

function getElementMatrix(element)
	local rx, ry, rz = getElementRotation(element)
	rx = math.rad(rx)
	ry = math.rad(ry)
	rz = math.rad(rz)
	local matrix = {}
	matrix[1] = {}
	matrix[1][1] = math.cos(rz)*math.cos(ry) - math.sin(rz)*math.sin(rx)*math.sin(ry)
	matrix[1][2] = math.cos(ry)*math.sin(rz) + math.cos(rz)*math.sin(rx)*math.sin(ry)
	matrix[1][3] = -math.cos(rx)*math.sin(ry)
	
	matrix[2] = {}
	matrix[2][1] = -math.cos(rx)*math.sin(rz)
	matrix[2][2] = math.cos(rz)*math.cos(rx)
	matrix[2][3] = math.sin(rx)
	
	matrix[3] = {}
	matrix[3][1] = math.cos(rz)*math.sin(ry) + math.cos(ry)*math.sin(rz)*math.sin(rx)
	matrix[3][2] = math.sin(rz)*math.sin(ry) - math.cos(rz)*math.cos(ry)*math.sin(rx)
	matrix[3][3] = math.cos(rx)*math.cos(ry)
	
	matrix[4] = {}
	matrix[4][1], matrix[4][2], matrix[4][3] = getElementPosition(element)
	
	return matrix
end

function getMatrix(posX, posY, posZ, rotX, rotY, rotZ)
	local rx, ry, rz = rotX, rotY, rotZ
	rx = math.rad(rx)
	ry = math.rad(ry)
	rz = math.rad(rz)
	local matrix = {}
	matrix[1] = {}
	matrix[1][1] = math.cos(rz)*math.cos(ry) - math.sin(rz)*math.sin(rx)*math.sin(ry)
	matrix[1][2] = math.cos(ry)*math.sin(rz) + math.cos(rz)*math.sin(rx)*math.sin(ry)
	matrix[1][3] = -math.cos(rx)*math.sin(ry)
	
	matrix[2] = {}
	matrix[2][1] = -math.cos(rx)*math.sin(rz)
	matrix[2][2] = math.cos(rz)*math.cos(rx)
	matrix[2][3] = math.sin(rx)
	
	matrix[3] = {}
	matrix[3][1] = math.cos(rz)*math.sin(ry) + math.cos(ry)*math.sin(rz)*math.sin(rx)
	matrix[3][2] = math.sin(rz)*math.sin(ry) - math.cos(rz)*math.cos(ry)*math.sin(rx)
	matrix[3][3] = math.cos(rx)*math.cos(ry)
	
	matrix[4] = {}
	matrix[4][1], matrix[4][2], matrix[4][3] = posX, posY, posZ
	
	return matrix
end

-- The numbers of three fields. A field that is empty or half typed counts as 0
local function getNumbers(...)
	local numbers = {}
	for i, field in ipairs({...}) do numbers[i] = tonumber(guiGetText(field)) or 0 end
	return numbers
end

function getTilt()
	return getNumbers(unpack(gui.tilt_fields))
end

-- Additional and continuous rotation for object number i of count. 0 is the selected object
function addUserRotation(rotX, rotY, rotZ, i, count)
	local add = getNumbers(gui.additional_rotX_field, gui.additional_rotY_field, gui.additional_rotZ_field)
	local con = getNumbers(gui.conrot_rotX_field, gui.conrot_rotY_field, gui.conrot_rotZ_field)
	return addRotation(rotX, rotY, rotZ, add[1] + con[1]*i/count, add[2] + con[2]*i/count, add[3] + con[3]*i/count)
end

function alterGeneration()
	if generate then return previewUpdate() end
	if #hElements == 0 then return end
	local first = hElements[1]
	setElementRotation(first.source, addUserRotation(first.baseX, first.baseY, first.baseZ, 0, #hElements))
	for i = 1, #hElements do
		setElementRotation(hElements[i].element, addUserRotation(hElements[i].rotX, hElements[i].rotY, hElements[i].rotZ, i, #hElements))
	end
end

-- The copies that the duplicator would make now, or nil and the reason why it cannot
function getDuplicatorList()
	local copies = tonumber(guiGetText(gui.dup_amount))
	if not isElement(duplicateElement[1]) or not isElement(duplicateElement[2]) then return nil, "You need to select two elements first." end
	if not copies or copies < 1 then return nil, "Copies value is not a valid number." end
	if copies > MAX_OBJECTS then return nil, "More than "..MAX_OBJECTS.." copies are not possible at once." end
	local pos1, rot1 = {getElementPosition(duplicateElement[1])}, {getElementRotation(duplicateElement[1])}
	local pos2, rot2 = {getElementPosition(duplicateElement[2])}, {getElementRotation(duplicateElement[2])}
	return getDuplicates(pos1, rot1, pos2, rot2, math.floor(copies), guiCheckBoxGetSelected(gui.dup_arc))
end

function getDuplicatorKey()
	return table.concat({getPoseText(duplicateElement[1]), getPoseText(duplicateElement[2]), guiGetText(gui.dup_amount),
		tostring(guiCheckBoxGetSelected(gui.dup_arc)), getElementModel(duplicateElement[1]), getElementModel(duplicateElement[2])}, " ")
end

-- Preview of the duplicator
addEventHandler("onClientRender", getRootElement(),
function()
	if not isAMTWindowOpen(2) then return end
	local list
	if isElement(duplicateElement[1]) and isElement(duplicateElement[2]) then
		local key = getDuplicatorKey()
		if key == shownKey then return end
		shownKey = key
		if key ~= duplicatedKey and getElementType(duplicateElement[1]) == "object" and getElementType(duplicateElement[2]) == "object" then
			list = getDuplicatorList()
		end
	end
	if not list then return Curve.clearPreview() end
	for i, pose in ipairs(list) do pose[7] = getElementModel(duplicateElement[i%2 == 0 and 2 or 1]) end
	Curve.showPreview(duplicateElement[1], list)
end)

addCommandHandler("des",
function()
	local index = #elementList
	if(index == 0)then
		outputChatBox("#FF2525[AMT Extended+]: #FFFFFFNothing to undo.", 255, 25, 25, true)
		return false
	end
	if not generate then resetGenerator() end
	for i = 1, #elementList[index] do
		if(elementList[index][i] == selectedElement)then
			selectedElement = nil
			break
		end
	end
	triggerServerEvent("requestDestroyElements", getLocalPlayer(), elementList[index])
	table.remove(elementList, index)
end)

addEvent("sendBackDuplicatedElements", true)
addEventHandler("sendBackDuplicatedElements", getRootElement(),
function(elements)
	outputDebugString("Saving duplicated files to element list")
	if isAMTWindowOpen(2) then duplicatedLast, shownKey = elements[#elements], nil end
	local index = #elementList+1
	elementList[index] = {}
	for i = 1, #elements do
		elementList[index][#elementList[index]+1] = elements[i]
	end
end)

-- Objects of one round, with the multiplier
function getObjectCount()
	local objects, times = tonumber(guiGetText(gui.objects_field)), tonumber(guiGetText(gui.objects_times_field))
	return objects and times and math.floor(objects*times)
end

-- One click changes several things at once, so the preview is only built once per frame, and a big one less often
local previewWanted, previewTime = false, 0
local previewPose -- where the selected object was, if the preview is not attached to it

function previewUpdate()
	previewWanted = true
end

addEventHandler("onClientRender", getRootElement(),
function()
	if previewPose and #previewElements > 0 and isElement(selectedElement) and previewPose ~= getPoseText(selectedElement) then previewWanted = true end
	if not previewWanted or (#previewElements > 150 and getTickCount() - previewTime < 200) then return end
	previewWanted = false
	previewTime = getTickCount()
	buildPreview()
end)

function getPoseText(element)
	local x, y, z = getElementPosition(element)
	return table.concat({x, y, z, getElementRotation(element)}, " ")
end

function buildPreview()
	if not generate or not isAMTWindowOpen(1) then return end
	local radius = tonumber(guiGetText(gui.radius_field))
	local offset = tonumber(guiGetText(gui.offset_field))
	local objects = getObjectCount()
	local loops = tonumber(guiGetText(gui.loops_field))
	local selected = selectedElement
	if not offset or not objects or not radius or not loops or loops <= 0 or radius <= 0 or objects <= 0 then return end
	if not isElement(selected) or not img[selected] then return end
	local count = getLoopCount(objects, loops)
	guiSetText(gui.limit_label, count > MAX_OBJECTS and "Too many objects: "..count.." (limit "..MAX_OBJECTS..")" or "")
	if count > MAX_OBJECTS then return removePreview() end
	local rotX, rotY, rotZ = getElementRotation(selected)
	local model = getElementModel(selected)
	local scale = getObjectScale(selected)
	local dimension = getElementDimension(getLocalPlayer())
	local center, dir = img[selected].selectedCenter, img[selected].selectedDir
	-- A plain loop is attached to the selected object. With rotations of the user it is placed one by one
	local tilt = getTilt()
	local tiltX, tiltY, tiltZ = addRotation(rotX, rotY, rotZ, tilt[1], tilt[2], tilt[3])
	local numbers = getNumbers(gui.additional_rotX_field, gui.additional_rotY_field, gui.additional_rotZ_field, gui.conrot_rotX_field, gui.conrot_rotY_field, gui.conrot_rotZ_field, unpack(gui.tilt_fields))
	local plain = true
	for i = 1, #numbers do plain = plain and numbers[i] == 0 end
	local x, y, z = getElementPosition(selected)
	previewPose = not plain and getPoseText(selected) or nil
	-- Use the objects again, creating hundreds of them for every change makes the game lag
	for i = #previewElements, count + 1, -1 do
		if isElement(previewElements[i]) then destroyElement(previewElements[i]) end
		previewElements[i] = nil
	end
	for i = 1, count do
		local nx, ny, nz, rx, ry, rz = getLoopOffset(i, objects, radius, offset, center, dir)
		local object = previewElements[i]
		if not isElement(object) then
			local px, py, pz = getTransformedElementPosition(selected, nx, ny, nz)
			object = createObject(model, px, py, pz, getLoopRotation(rotX, rotY, rotZ, rx, ry, rz))
			if not object then return end
			previewElements[i] = object
			setElementCollisionsEnabled(object, false) -- so that clicks go through to the real objects
			setElementAlpha(object, 150)
		elseif getElementModel(object) ~= model then
			setElementModel(object, model)
		end
		setObjectScale(object, scale)
		setElementDimension(object, dimension)
		if plain then
			attachElements(object, selected, nx, ny, nz, rx, ry, rz)
		else
			detachElements(object)
			local rotX2, rotY2, rotZ2 = getLoopRotation(rotX, rotY, rotZ, rx, ry, rz, tilt)
			setElementPosition(object, getTransformedPosition(x, y, z, tiltX, tiltY, tiltZ, nx, ny, nz))
			setElementRotation(object, addUserRotation(rotX2, rotY2, rotZ2, i, count))
		end
	end
end
