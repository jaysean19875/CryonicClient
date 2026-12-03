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
local screenOk, screen = pcall(function()
	return assert(loadstring(source.Read('libraries/loading.lua'), 'MeowClient loading'))()(source)
end)
if screenOk then loading = screen; shared.MeowClientLoading = screen
else warn('[MeowClient] Loading screen unavailable: '..tostring(screen)) end
local http = game:GetService('HttpService')
if source.Base and not shared.VapeDeveloper then
	local manifestBody = source.Fetch('contents.json')
	local manifest = http:JSONDecode(manifestBody)
	local previous = {}
	pcall(function() previous = http:JSONDecode(readfile('MeowClient/profiles/source-index.json')) end)
	if type(previous) ~= 'table' then previous = {} end
	local index = {}
	for position, entry in manifest.files do
		local rel, hash = entry[1], entry[3]
		local path = 'MeowClient/'..rel
		if not rel:match('^profiles/') or not isfile(path) then
			if previous[rel] ~= hash or not isfile(path) then
				local body = source.Fetch(rel)
				assert(source.Hash(body) == hash, 'MeowClient download failed verification: '..rel)
				source.Ensure(path:match('^(.*)/[^/]+$'))
				writefile(path, body)
			end
		end
		index[rel] = hash
		if loading then loading:Set('files', position, #manifest.files) end
	end
	writefile('MeowClient/profiles/source-index.json', http:JSONEncode(index))
	writefile('MeowClient/contents.json', manifestBody)
end
if loading then loading:Set('files', 1, 1) end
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
