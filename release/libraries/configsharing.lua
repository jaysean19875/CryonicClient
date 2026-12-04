return function(options)
	local api = {MaxSize = 2 * 1024 * 1024}
	local function fail(message) error(message, 0) end
	local function object(value, name)
		if type(value) ~= 'table' then fail(name..' must be a JSON object.') end
	end
	local function bounded(value, depth, budget)
		if depth > 24 then fail('Config is nested too deeply.') end
		local kind = type(value)
		if kind == 'string' then
			if #value > 65536 then fail('A config value is too long.') end
		elseif kind == 'number' then
			if value ~= value or math.abs(value) == math.huge then fail('Config contains an invalid number.') end
		elseif kind == 'table' then
			for key, child in value do
				budget[1] += 1
				if budget[1] > 30000 then fail('Config contains too many values.') end
				if type(key) ~= 'string' and type(key) ~= 'number' then fail('Invalid config key.') end
				bounded(child, depth + 1, budget)
			end
		elseif kind ~= 'boolean' and kind ~= 'nil' then fail('Unsupported config value.') end
	end
	function api.Validate(data)
		object(data, 'Config')
		bounded(data, 0, {0})
		if data.v ~= nil and data.v ~= 1 then fail('Unsupported profile version.') end
		if data.Modules == nil and data.Legit == nil then fail('JSON does not contain module settings.') end
		for _, group in {'Modules', 'Legit'} do
			if data[group] ~= nil then
				object(data[group], group)
				for name, module in data[group] do
					if type(name) ~= 'string' or #name > 128 then fail('Invalid module name.') end
					object(module, 'Module '..name)
					if module.Enabled ~= nil and type(module.Enabled) ~= 'boolean' then fail('Module Enabled must be true or false.') end
					if module.Options ~= nil then object(module.Options, 'Module options') end
					if module.Bind ~= nil then object(module.Bind, 'Module bind') end
				end
			end
		end
		if data.Categories ~= nil then object(data.Categories, 'Overlay settings') end
		data.v, data.Modules, data.Legit, data.Categories = 1, data.Modules or {}, data.Legit or {}, data.Categories or {}
		return data
	end
	function api.Decode(text, place)
		if type(text) ~= 'string' or #text == 0 then fail('Paste config JSON first.') end
		if #text > api.MaxSize then fail('Config is larger than 2 MB.') end
		local ok, value = pcall(options.Decode, text)
		if not ok or type(value) ~= 'table' then fail('Invalid JSON. Paste the complete exported config.') end
		local name
		if value.format ~= nil then
			if value.format ~= 'MeowClientConfig' or value.version ~= 1 then fail('Unsupported config format.') end
			if tostring(value.placeId) ~= tostring(place) then fail('This config belongs to a different game or mode.') end
			name, value = value.name, value.data
		end
		return api.Validate(value), type(name) == 'string' and name or nil
	end
	function api.Encode(data, name, place, universe)
		local value = {format = 'MeowClientConfig', version = 1, name = name, placeId = tostring(place), gameId = tostring(universe), data = api.Validate(data)}
		local text = options.Encode(value)
		if #text > api.MaxSize then fail('Export is larger than 2 MB.') end
		return text
	end
	function api.ProfileName(name)
		if type(name) ~= 'string' then name = '' end
		name = name:gsub('^%s+', ''):gsub('%s+$', ''):gsub('[^%w _%-]', '_'):sub(1, 48)
		if name == '' then name = 'Imported config' end
		return name
	end
	function api.Catalog(text, place)
		if type(text) ~= 'string' or #text > 256 * 1024 then fail('Public config list is too large.') end
		local ok, value = pcall(options.Decode, text)
		if not ok or type(value) ~= 'table' or value.version ~= 1 or type(value.configs) ~= 'table' then fail('Public config list is unavailable or invalid.') end
		local rows, seen = {}, {}
		for _, row in value.configs do
			if #rows >= 250 then break end
			if type(row) ~= 'table' or type(row.id) ~= 'string' or not row.id:match('^[%w_%-]+$') or seen[row.id] then continue end
			if type(row.name) ~= 'string' or #row.name == 0 or #row.name > 80 then continue end
			if type(row.file) ~= 'string' or #row.file > 256 or not row.file:match('^[%w_/%-]+%.json$') or row.file:sub(1, 1) == '/' or row.file:find('..', 1, true) then continue end
			if tostring(row.placeId) ~= tostring(place) then continue end
			seen[row.id] = true
			table.insert(rows, {id = row.id, name = row.name, placeId = tostring(row.placeId), file = row.file, author = type(row.author) == 'string' and row.author:sub(1, 80) or 'Community', description = type(row.description) == 'string' and row.description:sub(1, 400) or ''})
		end
		table.sort(rows, function(a, b) return a.name:lower() < b.name:lower() end)
		return rows
	end
	return api
end
