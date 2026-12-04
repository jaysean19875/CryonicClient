local options = ...
if type(options) ~= 'table' then options = {} end
shared.MeowClientCloset = options.Closet == true
shared.VapeDeveloper = false
shared.MascotV4SourceUrl = 'https://codeberg.org/Mascot/Meow/raw/branch/main/release/'
return assert(loadstring(game:HttpGet(shared.MascotV4SourceUrl..'init.lua', true), 'MeowClient loader'))(options)
