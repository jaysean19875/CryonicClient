local launchOptions = ...
if type(launchOptions) ~= 'table' then launchOptions = {} end
shared.MeowClientCloset = launchOptions.Closet == true
local rawCompile = loadstring
local quietPrefix = 'local print, warn = function() end, function() end\nlocal loadstring = shared.MeowClientCompile or loadstring\n'
shared.MeowClientCompile = function(body, name)
 if shared.MeowClientCloset and type(body) == 'string' then return rawCompile(quietPrefix..body, name) end
 return rawCompile(body, name)
end
local loadstring = shared.MeowClientCompile
local outputWarning = warn
local warn = function(...) if not shared.MeowClientCloset then outputWarning(...) end end
local loading
local function runLoader(...)
local function exists(path)
	local ok, value = pcall(readfile, path)
	return ok and type(value) == 'string' and value ~= ''
end
local isfile = isfile or exists
local libraryPath = 'MeowClient/libraries/source.lua'
local base = shared.MascotV4SourceUrl or 'https://codeberg.org/Mascot/Meow/raw/branch/main/release/'
if not isfile(libraryPath) then
	assert(type(base) == 'string' and base:match('^https://'), 'Set shared.MascotV4SourceUrl to your hosted build URL, or install MeowClient in your workspace.')
	for _, folder in {'MeowClient', 'MeowClient/libraries'} do if not isfolder(folder) then makefolder(folder) end end
	writefile(libraryPath, game:HttpGet(base:gsub('/+$', '')..'/libraries/source.lua', true))
end
local source = assert(loadstring(readfile(libraryPath), 'MeowClient source'))()
source.Migrate()
if shared.MeowClientLoading then shared.MeowClientLoading:Destroy() end
if not shared.MeowClientCloset then
local screenOk, screen = pcall(function()
	return assert(loadstring(source.Read('libraries/loading.lua'), 'MeowClient loading'))()(source)
end)
if screenOk then loading = screen; shared.MeowClientLoading = screen
else warn('[MeowClient] Loading screen unavailable: '..tostring(screen)) end
end
local function fetchVerified(rel, hash)
	local failure
	for attempt = 1, 3 do
		if loading and loading.Status then loading:Status('Downloading', rel) end
		local ok, body = pcall(function()
			local value = source.Fetch(rel)
			assert(not hash or source.Hash(value) == hash, 'MeowClient download failed verification: '..rel)
			return value
		end)
		if ok then return body end
		failure = body
		if attempt < 3 then task.wait(attempt * 5) end
	end
	error('MeowClient download failed after 3 attempts: '..rel..'\n'..tostring(failure), 0)
end
local http = game:GetService('HttpService')
if source.Base and not shared.VapeDeveloper then
	local manifestBody = fetchVerified('contents.json')
	local manifest = http:JSONDecode(manifestBody)
	if manifest.startup and manifest.downloadBundles then
		-- Upgrade the cached bootstrap before using the new installer protocol.
		local sourceEntry
		for _, entry in manifest.files do if entry[1] == 'libraries/source.lua' then sourceEntry = entry break end end
		if sourceEntry and (not source.Configure or source.Hash(readfile(libraryPath)) ~= sourceEntry[3]) then
			writefile(libraryPath, fetchVerified('libraries/source.lua', sourceEntry[3]))
			source = assert(loadstring(readfile(libraryPath), 'MeowClient source'))()
		end
		source.Configure(manifest)
		writefile('MeowClient/contents.json', manifestBody)
		local files = source.StartupFiles(game.PlaceId, game.GameId)
		source.PlanDownloads(files)
		for position, rel in files do
			if loading and loading.Status then loading:Status('Checking', rel) end
			local ok, err = pcall(source.Read, rel)
			if not ok then source.FlushIndex(); error(err, 0) end
			if position % 20 == 0 then source.FlushIndex(); task.wait() end
			if loading then loading:Set('files', position, #files) end
		end
		source.FlushIndex()
	else
	local previous = {}
	pcall(function() previous = http:JSONDecode(readfile('MeowClient/profiles/source-index.json')) end)
	if type(previous) ~= 'table' then previous = {} end
	local bundle = manifest.assetBundle
	local bundledFiles, bundledAssets = {}, nil
	if type(bundle) == 'table' and type(bundle.files) == 'table' then
		for _, rel in bundle.files do bundledFiles[rel] = true end
	end
	local function bundledAsset(rel, hash)
		if not bundledFiles[rel] then return nil end
		if not bundledAssets then
			local path = 'MeowClient/'..bundle.path
			local ok, body = pcall(readfile, path)
			if not ok or source.Hash(body) ~= bundle.hash then
				body = fetchVerified(bundle.path, bundle.hash)
				source.Ensure(path:match('^(.*)/[^/]+$'))
				writefile(path, body)
			end
			local chunk = assert(loadstring(body, 'MeowClient startup assets'))
			bundledAssets = chunk()
			assert(type(bundledAssets) == 'table', 'Invalid MeowClient asset bundle')
		end
		local body = bundledAssets[rel]
		assert(type(body) == 'string' and source.Hash(body) == hash, 'MeowClient bundled asset failed verification: '..rel)
		if loading and loading.Status then loading:Status('Installing', rel) end
		return body
	end
	local index = {}
	local function saveIndex()
		source.Ensure('MeowClient/profiles')
		writefile('MeowClient/profiles/source-index.json', http:JSONEncode(index))
	end
	for position, entry in manifest.files do
		local rel, hash = entry[1], entry[3]
		local path = 'MeowClient/'..rel
		if loading and loading.Status then loading:Status('Checking', rel) end
		local present = isfile(path)
		if not rel:match('^profiles/') or not present then
			local current = present and previous[rel] == hash
			if present and not current then
				local ok, body = pcall(readfile, path)
				current = ok and source.Hash(body) == hash
			end
			if not current then
				local ok, body = pcall(function()
					return bundledAsset(rel, hash) or fetchVerified(rel, hash)
				end)
				if not ok then
					saveIndex()
					error(body, 0)
				end
				source.Ensure(path:match('^(.*)/[^/]+$'))
				writefile(path, body)
			end
		end
		index[rel] = hash
		if position % 20 == 0 then saveIndex() end
		if loading then loading:Set('files', position, #manifest.files) end
	end
	saveIndex()
	end
	writefile('MeowClient/contents.json', manifestBody)
end
if loading then
	loading:Set('files', 1, 1)
	if loading.Status then loading:Status('Starting MeowClient...') end
end
local args = table.pack(...)
local ok, result = xpcall(function()
	return assert(loadstring(source.Read('main.lua'), 'MeowClient main'))(table.unpack(args, 1, args.n))
end, debug.traceback)
if not ok then
	if loading then loading:Destroy() end
	error(result, 0)
end
return result

end

if shared.MascotV4LoaderLaunching then warn('[MeowClient] A launch is already running.'); return end
shared.MascotV4LoaderLaunching = true
local arguments = table.pack(...)
local ok, result = xpcall(function() return runLoader(table.unpack(arguments, 1, arguments.n)) end, debug.traceback)
shared.MascotV4LoaderLaunching = nil
if not ok then
	if loading then loading:Destroy() end
	error(result, 0)
end
return result
