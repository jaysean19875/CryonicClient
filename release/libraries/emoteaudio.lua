-- Share native emote audio with local emotes and follow server audio replacements.
return function(controller)
 local api, sessions = {}, {}
 local original, own, wrapped
 local function stop(player, state)
  if sessions[player] ~= state then return end
  sessions[player] = nil
  for _,connection in state.connections or {} do connection:Disconnect() end
  if state.maid then pcall(state.maid.DoCleaning, state.maid) end
  if controller.emoteAudioMaids and controller.emoteAudioMaids[player.UserId] == state.maid then
   controller.emoteAudioMaids[player.UserId] = nil
  end
  if controller.emoteAudioPlayerMap and table.find(state.players or {}, controller.emoteAudioPlayerMap[player]) then
   controller.emoteAudioPlayerMap[player] = nil
  end
 end
 function api:Start(player, kind)
  if type(controller) ~= 'table' or type(controller.createEmoteBeginAudioPlayers) ~= 'function' then return function() end end
  if sessions[player] then stop(player, sessions[player]) end
  if not original then
   original, own = controller.createEmoteBeginAudioPlayers, rawget(controller, 'createEmoteBeginAudioPlayers') ~= nil
   wrapped = function(self, emote, owner, ...)
    local state = owner and sessions[owner]
    if state and state.kind ~= emote then stop(owner, state) state = nil end
    local result = original(self, emote, owner, ...)
    if state and sessions[owner] == state then
     state.players = result
     state.maid = self.emoteAudioMaids and self.emoteAudioMaids[owner.UserId]
    end
    return result
   end
   controller.createEmoteBeginAudioPlayers = wrapped
  end
  local state = {kind = kind, connections = {}}
  sessions[player] = state
  local humanoid = player.Character and player.Character:FindFirstChildOfClass('Humanoid')
  if humanoid and humanoid.Died then table.insert(state.connections, humanoid.Died:Connect(function() stop(player, state) end)) end
  if player.CharacterRemoving then table.insert(state.connections, player.CharacterRemoving:Connect(function() stop(player, state) end)) end
  local ok = pcall(controller.createEmoteBeginAudioPlayers, controller, kind, player)
  if not ok then stop(player, state) end
  return function() stop(player, state) end
 end
 function api:Destroy()
  for player, state in sessions do stop(player, state) end
  if original and controller.createEmoteBeginAudioPlayers == wrapped then
   controller.createEmoteBeginAudioPlayers = own and original or nil
  end
  original = nil
 end
 return api
end
