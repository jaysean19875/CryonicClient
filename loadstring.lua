local options = ...
if type(options) ~= 'table' then options = {} end
shared.MeowClientCloset = options.Closet == true
shared.VapeDeveloper = false
shared.MascotV4SourceUrl = 'https://raw.githubusercontent.com/jaysean19875/CryonicClient/main/release/'
local base = shared.MascotV4SourceUrl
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
                if not isfolder('MeowClient') then makefolder('MeowClient') end
                writefile('MeowClient/cached-loader.lua', body)
                writefile('MeowClient/cached-loader-source.txt', base)
            end)
            break
        end
        failure = value
        local rateLimited = tostring(value):find('429', 1, true) or tostring(value):lower():find('too many requests', 1, true)
        state.Failures = math.min(state.Failures + 1, 3)
        state.Next = os.clock() + (rateLimited and 15 * 2 ^ (state.Failures - 1) or attempt * 5)
        -- A complete installed cache can still launch while the host is unavailable.
        local cached, saved = pcall(function()
            if readfile('MeowClient/cached-loader-source.txt') == base then return readfile('MeowClient/cached-loader.lua') end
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
