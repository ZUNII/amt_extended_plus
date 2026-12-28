-- Objects that were generated together. They can be loaded from the map again and replaced by a new version.
-- mark: name of the element data that is saved with them, "<mark>Data" holds the settings
Group = {}
Group.__index = Group

-- versions: lists of the objects in the map, the newest one last. The older ones were replaced
-- key: the settings with which the objects stand in the map, last: the last one of them
-- dimmed: objects that are transparent while a new version of them is shown: {[element] = alpha}
function Group.new(mark) return setmetatable({mark = mark, versions = {}}, Group) end

-- Other objects begin. members: those that are in the map already
function Group:reset(members)
	self:undim()
	self.versions, self.loaded = {members}, members and members[#members]
	self.key, self.last, self.source = nil, nil, nil
end

-- Show the replaced objects normally again
function Group:undim()
	for element, alpha in pairs(self.dimmed or {}) do
		if isElement(element) then setElementAlpha(element, alpha) end
	end
	self.dimmed = nil
end

-- The objects that would be replaced by the next "Generate"
function Group:getMembers()
	for i = #self.versions, 1, -1 do
		local list = {}
		for _, element in ipairs(self.versions[i]) do
			if Objects.isUsable(element) then list[#list + 1] = element end
		end
		if #list > 0 then return list end
	end
	return {}
end

-- What is copied: the element that the player has selected, or one of the group if that is gone
function Group:getSource(element)
	return Objects.isUsable(element) and element or self:getMembers()[1] or Objects.isUsable(self.source) and self.source or nil
end

-- Show the new version, unless the objects stand in the map like this already
function Group:show(source, list, key)
	if self.loaded then self.key, self.last, self.loaded = key, self.loaded, nil end
	if key ~= self.key then self.key, self.last = nil, nil end
	Objects.showPreview(source, not self.key and list or {})
	if self.key then return self:undim() end
	if self.dimmed then return end
	self.dimmed = {}
	for _, element in ipairs(self:getMembers()) do
		self.dimmed[element] = getElementAlpha(element)
		setElementAlpha(element, 50)
	end
end

-- Generate and replace the version before. smooth: see Objects.create. done is called if nothing else was started in the meantime
function Group:create(source, list, key, data, done, smooth)
	local versions = self.versions
	Objects.create(source, list, function(elements)
		if versions == self.versions then
			self:undim()
			versions[#versions + 1] = elements
			self.key, self.last = key, elements[#elements]
		end
		done(versions == self.versions)
	end, {mark = self.mark, data = data, replaced = self:getMembers(), smooth = smooth})
end

-- For onClientElementDestroyed: true if the objects were undone
function Group:isUndone(element)
	if element ~= self.last then return false end
	self:undim()
	self.key, self.last = nil, nil
	return true
end

-- All objects that were generated together with this one. Returns those that stand where they were generated, in
-- their order, how many were moved or copied by hand, and the settings. nil if it was not generated like this
function Group:find(element)
	local id = tostring(getElementData(element, self.mark) or ""):match("^([^;]+);")
	if not id then return end
	local members, moved, data = {}, 0, nil
	for _, object in ipairs(getElementsByType("object")) do
		local own = not isElementLocal(object) and Objects.isUsable(object) and getElementData(object, self.mark)
		local other, x, y, z = tostring(own or ""):match("^([^;]+);([^;]+);([^;]+);([^;]+)$")
		if other == id then
			data = data or getElementData(object, self.mark .. "Data") or nil
			local px, py, pz = getElementPosition(object)
			if getDistanceBetweenPoints3D(px, py, pz, tonumber(x) or 0, tonumber(y) or 0, tonumber(z) or 0) < 0.2 then
				members[#members + 1] = object
			else
				moved = moved + 1
			end
		end
	end
	local function getNumber(object) return tonumber(getElementID(object):match("(%d+)%D*$")) or 0 end
	table.sort(members, function(a, b) return getNumber(a) < getNumber(b) end)
	return members, moved, data
end
