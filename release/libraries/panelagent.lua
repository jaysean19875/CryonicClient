local previous = shared.AetherPanel
if type(previous) == 'table' and type(previous.Stop) == 'function' then pcall(previous.Stop) end
shared.AetherPanel = nil
return nil
