local previous = shared.AetherTelemetry
if type(previous) == 'table' and type(previous.Stop) == 'function' then pcall(previous.Stop) end
shared.AetherTelemetry = nil
return nil
