return function(options)
	local tags = {Entries = {}, Active = true}
	local changed = {}
	local function escape(text)
		return (text:gsub('&', '&amp;'):gsub('<', '&lt;'):gsub('>', '&gt;'):gsub('"', '&quot;'):gsub("'", '&apos;'))
	end

	function tags:Load(body)
		if not self.Active or type(body) ~= 'string' or #body > 65536 then return false end
		local ok, data = pcall(options.Decode, body)
		if not ok or type(data) ~= 'table' then return false end
		local entries, count = {}, 0
		for id, entry in data do
			local number = type(id) == 'string' and id:match('^%d+$') and tonumber(id)
			if number and number > 0 and number <= 9007199254740991 and type(entry) == 'table'
				and type(entry.text) == 'string' and #entry.text > 0 and #entry.text <= 64
				and not entry.text:find('%c') and type(entry.color) == 'string'
				and entry.color:match('^#%x%x%x%x%x%x$') then
				entries[string.format('%.0f', number)] = {Text = entry.text, Color = entry.color:upper()}
				count += 1
				if count >= 512 then break end
			end
		end
		-- Keep the previous good list if a nonempty response contains no valid tags.
		if next(data) and count == 0 then return false end
		self.Entries = entries
		for callback in changed do pcall(callback) end
		return true
	end

	function tags:OnChanged(callback)
		changed[callback] = true
		return {Disconnect = function() changed[callback] = nil end}
	end

	function tags:Prefix(userId, rich)
		if not self.Active then return '' end
		local entry = self.Entries[tostring(userId)]
		if not entry then return '' end
		if rich then return '<font color="'..entry.Color..'">['..escape(entry.Text)..']</font> ' end
		return '['..entry.Text..'] '
	end

	function tags:Install(service, readCallback)
		local ok, previous = pcall(readCallback, service, 'OnIncomingMessage')
		-- Do not overwrite a game's unreadable chat formatter.
		if not ok or (previous ~= nil and type(previous) ~= 'function') then return false end
		local wrapper = function(message)
			local properties = previous and previous(message) or nil
			local source = message.TextSource
			local prefix = source and self:Prefix(source.UserId, true) or ''
			if prefix == '' then return properties end
			local original = properties and properties.PrefixText
			if not original or original == '' then original = message.PrefixText or '' end
			if original:find(prefix, 1, true) then return properties end
			properties = properties or options.NewProperties()
			properties.PrefixText = prefix..original
			return properties
		end
		local installed = pcall(function() service.OnIncomingMessage = wrapper end)
		if not installed then return false end
		self.Restore = function()
			local readable, current = pcall(readCallback, service, 'OnIncomingMessage')
			if readable and current == wrapper then service.OnIncomingMessage = previous end
		end
		return true
	end

	function tags:Destroy()
		self.Active = false
		if self.Restore then pcall(self.Restore); self.Restore = nil end
		table.clear(changed)
		table.clear(self.Entries)
	end
	return tags
end
