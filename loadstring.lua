local options = ...
if type(options) ~= 'table' then options = {} end
shared.MeowClientCloset = options.Closet == true
shared.VapeDeveloper = false
shared.MascotV4SourceUrl = 'https://raw.githubusercontent.com/jaysean19875/CryonicClient/main/release/'
local base = shared.MascotV4SourceUrl

-- Force the active profile to Zoe on every launch. The installer-side seeding only
-- runs on a genuinely fresh folder, so a launch that reused an existing install
-- went straight to the GUI with whatever profile gui.txt named - usually 'default',
-- which looks like every setting was lost. Doing it here runs every single time and
-- costs nothing when gui.txt already points at a profile that exists.
do
    local ok, err = pcall(function()
        -- The GUI resolves the profile name through main.lua's resolvePlace(), which
        -- maps every Bedwars sub-place onto one canonical ID. Mirror that mapping here
        -- so the file this block writes is the exact file the GUI will look for.
        local raw = tostring(game.PlaceId)
        local place = raw
        local ALIASES = {
            ['16008862571'] = '6872265039',
            ['8444591321'] = '6872274481', ['8560631822'] = '6872274481',
            ['132768098780837'] = '6872274481',
            ['8542275097'] = '8768229691', ['8592115909'] = '8768229691',
            ['8951451142'] = '8768229691', ['13246639586'] = '8768229691',
            ['8542259458'] = '8768229691',
            ['71657866091528'] = '71480482338212',
            ['74441430126650'] = '71480482338212',
        }
        if ALIASES[raw] then place = ALIASES[raw] end
        if not isfolder('CryonicClient') then makefolder('CryonicClient') end
        if not isfolder('CryonicClient/profiles') then makefolder('CryonicClient/profiles') end
        if not isfolder('CryonicClient/profiles/v4') then makefolder('CryonicClient/profiles/v4') end
        local guiPath = 'CryonicClient/profiles/v4/'..place..'.gui.txt'
        local zoePath = 'CryonicClient/profiles/v4/Zoe'..place..'.txt'
        -- Make sure the Zoe profile itself exists. If it is missing the GUI has
        -- nothing to load and silently lands on 'default', which is the failure this
        -- whole block exists to prevent. Fetch the seed from the release and write it.
        local hasZoe = isfile(zoePath) and readfile(zoePath) ~= ''
        if not hasZoe then
            -- Bedwars runs on several place IDs, but the seed is published under the
            -- canonical one. Try this place first, then fall back to the canonical.
            for _, id in {place, '6872274481'} do
                local okSeed, seedBody = pcall(game.HttpGet, game, base..'profiles/seed-'..id..'.txt', true)
                if okSeed and type(seedBody) == 'string' and seedBody ~= ''
                    and not seedBody:lower():match('^%s*<!doctype') then
                    writefile(zoePath, seedBody)
                    pcall(writefile, 'CryonicClient/profiles/v4/Zoe'..place..'.backup.txt', seedBody)
                    hasZoe = true
                    break
                end
            end
        end
        if not hasZoe then return end
        local gui
        local okRead, guiBody = pcall(readfile, guiPath)
        if okRead and type(guiBody) == 'string' and guiBody ~= '' then
            local okDecode, decoded = pcall(function() return game:GetService('HttpService'):JSONDecode(guiBody) end)
            if okDecode and type(decoded) == 'table' then gui = decoded end
        end
        local active = gui and gui.Profile
        if active == 'Zoe' then return end
        gui = gui or {Categories = {}, v = 1}
        gui.Profile = 'Zoe'
        gui.Categories = gui.Categories or {}
        local profiles = gui.Categories.Profiles
        if type(profiles) ~= 'table' then
            profiles = {Enabled = true, List = {}}
            gui.Categories.Profiles = profiles
        end
        if type(profiles.List) ~= 'table' then profiles.List = {} end
        local listed = false
        for _, entry in profiles.List do
            if type(entry) == 'table' and entry.Name == 'Zoe' then listed = true break end
        end
        if not listed then
            table.insert(profiles.List, {Name = 'Zoe', Bind = {Keys = {}}})
        end
        writefile(guiPath, game:GetService('HttpService'):JSONEncode(gui))
    end)
    if not ok and not shared.MeowClientCloset then
        warn('[Cryonic] could not pin the Zoe profile: '..tostring(err))
    end
end

local cache = shared.MeowClientBootstrapCache
local body = cache and cache.Base == base and os.clock() - cache.At < 60 and cache.Body
if not body then
    local failure
    local state = shared.MeowClientHttpState or {Next = 0, Failures = 0}
    shared.MeowClientHttpState = state
    for attempt = 1, 3 do
        if state.Next > os.clock() then task.wait(state.Next - os.clock()) end
        state.Next = os.clock() + 0.35
        local ok, value = pcall(game.HttpGet, game, base..'init.lua', true)
        if ok and type(value) == 'string' and value ~= '' and not value:lower():match('^%s*<!doctype') and loadstring(value, 'MeowClient loader') then
            body = value
            shared.MeowClientBootstrapCache = {Base = base, At = os.clock(), Body = body}
            state.Failures = 0
            pcall(function()
                if not isfolder('CryonicClient') then makefolder('CryonicClient') end
                writefile('CryonicClient/cached-loader.lua', body)
                writefile('CryonicClient/cached-loader-source.txt', base)
            end)
            break
        end
        failure = value
        local rateLimited = tostring(value):find('429', 1, true) or tostring(value):lower():find('too many requests', 1, true)
        state.Failures = math.min(state.Failures + 1, 3)
        state.Next = os.clock() + (rateLimited and 15 * 2 ^ (state.Failures - 1) or attempt * 5)
        -- A complete installed cache can still launch while the host is unavailable.
        local cached, saved = pcall(function()
            if readfile('CryonicClient/cached-loader-source.txt') == base then return readfile('CryonicClient/cached-loader.lua') end
        end)
        if cached and type(saved) == 'string' and saved ~= '' and loadstring(saved, 'MeowClient cached loader') then
            body = saved
            if not options.Closet then warn('[MeowClient] Host unavailable; starting the cached client.') end
            break
        end
    end
    assert(body, 'MeowClient host is unavailable. Please retry shortly. '..tostring(failure))
end
return assert(loadstring(body, 'MeowClient loader'))(options)
