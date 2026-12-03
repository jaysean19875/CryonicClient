local source = {Root = 'MeowClient/'}
local base = shared.MascotV4SourceUrl
if base == nil and not shared.VapeDeveloper then base = 'https://codeberg.org/Mascot/Meow/raw/branch/main/release/' end
source.Base = type(base) == 'string' and base:match('^https://') and base:gsub('/+$', '')..'/' or nil

local function relative(path)
	path = path:gsub('\\', '/'):gsub('^MeowClient/', '')
	path = path:gsub('^MascotV4/', '')
	assert(not path:find('..', 1, true) and path:sub(1, 1) ~= '/' and not path:find(':', 1, true), 'Invalid MeowClient source path')
	return path
end

function source.Ensure(path)
	local current = ''
	for part in path:gmatch('[^/]+') do
		current = current == '' and part or current..'/'..part
		if not isfolder(current) then makefolder(current) end
	end
end

function source.Fetch(path)
	assert(source.Base, 'Missing MeowClient file: '..path..'. Install the complete client or set shared.MascotV4SourceUrl to your hosted build URL.')
	local encoded = relative(path):gsub('[^%w%-%._~/]', function(char) return string.format('%%%02X', char:byte()) end)
	local loading = shared.MeowClientLoading
	if loading and loading.Active and loading.Status then loading:Status('Downloading', path) end
	local body = game:HttpGet(source.Base..encoded, true)
	assert(type(body) == 'string' and body ~= '' and not body:lower():match('^%s*<!doctype') and not body:match('^%s*404'), 'Could not fetch MeowClient file: '..path)
	return body
end

function source.Hash(body)
	local hash = 2166136261
	for i = 1, #body do
		local byte = body:byte(i)
		if byte ~= 13 or body:byte(i + 1) ~= 10 then
			hash = bit32.bxor(hash, byte)
			local low = hash % 65536
			local high = (hash - low) / 65536
			hash = (low * 16777619 + (high * 16777619 % 65536) * 65536) % 4294967296
		end
	end
	return string.format('%08x', hash)
end

function source.Read(path)
	local rel = relative(path)
	local target = source.Root..rel
	if not isfile(target) then
		local body
		local id, file = rel:match('^games/(%d+)/(.*)$')
		if id and listfiles and isfolder(source.Root..'games') then
			for _, folder in listfiles(source.Root..'games') do
				folder = folder:gsub('\\', '/')
				if folder:match('/'..id..' [^/]+$') and isfile(folder..'/'..file) then body = readfile(folder..'/'..file); break end
			end
		end
		body = body or source.Fetch(rel)
		source.Ensure(target:match('^(.*)/[^/]+$') or source.Root)
		writefile(target, body)
	end
	return readfile(target)
end

function source.Migrate()
	for _, folder in {'profiles', 'configs', 'assets', 'games', 'libraries', 'guis'} do source.Ensure(source.Root..folder) end
	local marker = source.Root..'profiles/legacy-migrated.txt'
	if isfile(marker) or not listfiles then return end
	local function copy(old, target)
		if not isfolder(old) then return end
		source.Ensure(target)
		for _, path in listfiles(old) do
			path = path:gsub('\\', '/')
			local name = path:match('([^/]+)$')
			if name then
				local dest = target..'/'..name
				if isfolder(path) then copy(path, dest)
				elseif isfile(path) and not isfile(dest) then writefile(dest, readfile(path)) end
			end
		end
	end
	copy('MascotV4/profiles', source.Root..'profiles')
	copy('MascotV4/configs', source.Root..'configs')
	copy('MascotV4/assets/minecraft', source.Root..'assets/minecraft')
	copy('aetherv2/profiles', source.Root..'profiles')
	copy('aetherv2/configs', source.Root..'configs')
	copy('aetherv2/assets/minecraft', source.Root..'assets/minecraft')
	writefile(marker, '1')
end

shared.MascotV4Source = source
shared.AetherV2FetchSource = source.Read
return source
