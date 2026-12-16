local source = {Root = 'CryonicClient/'}
local base = shared.CryonicSourceUrl or shared.MascotV4SourceUrl
if base == nil and not shared.VapeDeveloper then base = 'https://raw.githubusercontent.com/jaysean19875/CryonicClient/main/release/' end
source.Base = type(base) == 'string' and base:match('^https://') and base:gsub('/+$', '')..'/' or nil

local function relative(path)
	path = path:gsub('\\', '/'):gsub('^CryonicClient/', '')
	path = path:gsub('^MascotV4/', '')
	assert(not path:find('..', 1, true) and path:sub(1, 1) ~= '/' and not path:find(':', 1, true), 'Invalid Cryonic source path')
	return path
end

function source.Ensure(path)
	local current = ''
	for part in path:gmatch('[^/]+') do
		current = current == '' and part or current..'/'..part
		if not isfolder(current) then makefolder(current) end
	end
end

local requests = shared.MeowClientHttpState or {Next = 0, Failures = 0}
shared.MeowClientHttpState = requests
function source.Fetch(path)
	assert(source.Base, 'Missing Cryonic file: '..path..'. Install the complete client or set shared.MascotV4SourceUrl to your hosted build URL.')
	local encoded = relative(path):gsub('[^%w%-%._~/]', function(char) return string.format('%%%02X', char:byte()) end)
	local loading = shared.MeowClientLoading
	if loading and loading.Active and loading.Status then loading:Status('Downloading', path) end
    -- Share pacing across loader instances so retries and optional groups do not burst.
    local now = os.clock()
    if requests.Next > now then task.wait(requests.Next - now) end
    requests.Next = os.clock() + 0.35
    local ok, body = pcall(game.HttpGet, game, source.Base..encoded, true)
    if not ok then
        local message = tostring(body):lower()
        if message:find('429', 1, true) or message:find('too many requests', 1, true) then
            requests.Failures = math.min(requests.Failures + 1, 3)
            requests.Next = os.clock() + 15 * 2 ^ (requests.Failures - 1)
        end
        error(body, 0)
    end
    requests.Failures = 0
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

local entries, bundles, loadedBundles, pendingBundles, checked, index = {}, {}, {}, {}, {}, {}
local bundleUse = {}
local http
local function service()
	http = http or game:GetService('HttpService')
	return http
end
function source.FlushIndex()
	if not source.Base then return end
	source.Ensure(source.Root..'profiles')
	writefile(source.Root..'profiles/source-index.json', service():JSONEncode(index))
end
function source.Configure(manifest)
	source.Manifest = manifest
	bundleUse = {}
	entries, bundles, loadedBundles, pendingBundles, checked = {}, {}, {}, {}, {}
	for _, entry in manifest.files or {} do entries[entry[1]] = entry end
	for _, bundle in manifest.downloadBundles or {} do
		for _, rel in bundle.files do bundles[rel] = bundle end
	end
	local ok, saved = pcall(function() return service():JSONDecode(readfile(source.Root..'profiles/source-index.json')) end)
	index = ok and type(saved) == 'table' and saved or {}
	-- The index records hashes of files written under a previous manifest. When the
	-- manifest rev changes those records describe files that are no longer current,
	-- so drop the whole index and let each file be re-verified against the new
	-- manifest instead of being served from the old local copy. A manifest with no
	-- rev cannot be trusted to match either, so it invalidates unconditionally.
	local rev = type(manifest.rev) == 'string' and manifest.rev or false
	if index.__rev ~= rev then
		for key in pairs(index) do
			if key ~= '__rev' then index[key] = nil end
		end
		index.__rev = rev
		source.FlushIndex()
	end
end
function source.GameFolder(place, universe)
	local aliases = source.Manifest and source.Manifest.startup and source.Manifest.startup.aliases or {}
	if aliases[tostring(place)] then return tostring(aliases[tostring(place)]) end
	if universe == 2619619496 then return (place == 6872265039 or place == 16008862571) and '6872265039' or '6872274481' end
	if universe == 7534782259 then return '71480482338212' end
	if universe == 3258873704 then return '8768229691' end
	return tostring(place)
end
function source.StartupFiles(place, universe)
	local plan = source.Manifest.startup
	local files = table.clone(plan.common)
	if not shared.VapeIndependent then
		for _, rel in plan.games[source.GameFolder(place, universe)] or {} do table.insert(files, rel) end
	end
	return files
end
function source.PlanDownloads(files)
	local needs = {}
	for _, rel in files do
		local entry, bundle = entries[rel], bundles[rel]
		if not entry or not bundle then continue end
		local current = isfile(source.Root..rel) and index[rel] == entry[3]
		if not current then
			local ok, body = pcall(readfile, source.Root..rel)
			current = ok and type(body) == 'string' and source.Hash(body) == entry[3]
		end
		if current then checked[rel], index[rel] = entry[3], entry[3]
		else
			local need = needs[bundle.path] or {Count = 0, Bytes = 0, Bundle = bundle}
			need.Count += 1
			need.Bytes += entry[2]
			needs[bundle.path] = need
		end
	end
	for path, need in needs do
        local ok, cached = pcall(readfile, source.Root..relative(path))
        local reusable = ok and type(cached) == 'string' and source.Hash(cached) == need.Bundle.hash
        bundleUse[path] = reusable or need.Count >= 2 or #need.Bundle.files == 1
	end
end
function source.Download(rel, hash)
	local failure
	for attempt = 1, 3 do
		local ok, body = pcall(function()
			local value = source.Fetch(rel)
			assert(not hash or source.Hash(value) == hash, 'Cryonic download failed verification: '..rel)
			return value
		end)
		if ok then return body end
		failure = body
		if attempt < 3 then task.wait(attempt * 5) end
	end
	error('Cryonic download failed after 3 attempts: '..rel..'\n'..tostring(failure), 0)
end
local function unpackBundle(bundle)
	if loadedBundles[bundle.path] then return loadedBundles[bundle.path] end
	if pendingBundles[bundle.path] then
		repeat task.wait() until not pendingBundles[bundle.path]
		if loadedBundles[bundle.path] then return loadedBundles[bundle.path] end
	end
	pendingBundles[bundle.path] = true
	local ok, result = pcall(function()
		local path = source.Root..relative(bundle.path)
		local present, body = pcall(readfile, path)
		-- Some executors return nil for a missing file without raising an error.
		if not present or type(body) ~= 'string' or body == '' or source.Hash(body) ~= bundle.hash then
			body = source.Download(bundle.path, bundle.hash)
			source.Ensure(path:match('^(.*)/[^/]+$'))
			writefile(path, body)
		end
		local data = assert(loadstring(body, 'Cryonic download bundle'))()
		assert(type(data) == 'table', 'Invalid Cryonic download bundle')
		return data
	end)
	pendingBundles[bundle.path] = nil
	if not ok then error(result, 0) end
	loadedBundles[bundle.path] = result
	return result
end
function source.EnsureGroup(name)
	local group = source.Manifest and source.Manifest.downloadBundles and source.Manifest.downloadBundles[name]
	if not source.Base or not group then return end
	source.PlanDownloads(group.files)
	for i, rel in group.files do
		source.Read(rel)
		if i % 20 == 0 then task.wait() end
	end
	source.FlushIndex()
end
function source.Read(path)
	local rel = relative(path)
	local target = source.Root..rel
	local ok, body = pcall(readfile, target)
	local present = ok and type(body) == 'string' and body ~= ''
	local entry = source.Base and entries[rel]
	local preserve = rel:match('^profiles/') and rel ~= 'profiles/packages.json' and rel ~= 'profiles/features.json' and rel ~= 'profiles/remotes.json'
	if present and (not entry or preserve or checked[rel] == entry[3] or source.Hash(body) == entry[3]) then
		-- index[rel] is only a record of what was written last time; it is not proof
		-- that the bytes on disk still match the current manifest. Trusting it let a
		-- file whose manifest hash had changed keep being served from the old local
		-- copy, so updated modules never reached the client.
		if entry then checked[rel], index[rel] = entry[3], entry[3] end
		return body
	end
	if not entry then
		local id, file = rel:match('^games/(%d+)/(.*)$')
		if id and listfiles and isfolder(source.Root..'games') then
			for _, folder in listfiles(source.Root..'games') do
				folder = folder:gsub('\\', '/')
				if folder:match('/'..id..' [^/]+$') and isfile(folder..'/'..file) then body = readfile(folder..'/'..file); present = true; break end
			end
		end
	else present = false end
	if not present then
		local bundle = bundles[rel]
        if bundle and bundleUse[bundle.path] == nil then source.PlanDownloads({rel}) end
		if bundle and bundleUse[bundle.path] ~= false then
			body = unpackBundle(bundle)[rel]
			assert(type(body) == 'string' and source.Hash(body) == entry[3], 'Cryonic bundled file failed verification: '..rel)
			local loading = shared.MeowClientLoading
			if loading and loading.Active and loading.Status then loading:Status('Installing', rel) end
		else body = source.Download(rel, entry and entry[3]) end
	end
	source.Ensure(target:match('^(.*)/[^/]+$') or source.Root)
	writefile(target, body)
	if entry then checked[rel], index[rel] = entry[3], entry[3] end
	return body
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

if source.Base then
	pcall(function() source.Configure(service():JSONDecode(readfile(source.Root..'contents.json'))) end)
end

shared.MascotV4Source = source
shared.AetherV2FetchSource = source.Read
return source
