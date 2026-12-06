-- Each Meow client renders VFX for the replicated Nightmare animation.
return function(players, storage, runService, tweenService, emoteAudio)
 local api = {}
 local active, watchers = {}, {}
 local frameConnection
 local destroyed = false
 local animationId = '9191822700'
 local function disconnect(connection) if connection then connection:Disconnect() end end
 local function remove(character, notify)
  local state = active[character]
  if not state then return end
  active[character] = nil
  disconnect(state.stopped)
  if state.stopAudio then state.stopAudio() end
  for _, tween in state.tweens do tween:Cancel() end
  state.asset:Destroy()
  if not next(active) then disconnect(frameConnection) frameConnection = nil end
  if notify and state.onStop then state.onStop() end
 end
 local function update()
  for character, state in active do
   local root, humanoid = state.root, state.humanoid
   if not character.Parent or not root.Parent or humanoid.Health <= 0 or not state.track.IsPlaying
    or (root.Position - state.position).Magnitude > 0.1 then
    remove(character, true)
   else
    state.asset:SetPrimaryPartCFrame(root.CFrame * CFrame.new(0, -3, 0))
    state.position = root.Position
   end
  end
 end
 local function show(character, track, onStop)
  if destroyed then return false end
  if active[character] and active[character].track == track then return true end
  local root = character.PrimaryPart or character:FindFirstChild('HumanoidRootPart')
  local humanoid = character:FindFirstChildOfClass('Humanoid')
  local assets = storage:FindFirstChild('Assets')
  local effects = assets and assets:FindFirstChild('Effects')
  local template = effects and effects:FindFirstChild('NightmareEmote')
  if not root or not humanoid or humanoid.Health <= 0 or not template or not track.IsPlaying then return false end
  remove(character, false)
  local asset = template:Clone()
  if not asset.PrimaryPart then asset:Destroy() return false end
  local state = {asset = asset, root = root, humanoid = humanoid, track = track, position = root.Position, tweens = {}, onStop = onStop}
  for _, part in asset:GetDescendants() do
   if part:IsA('BasePart') then
    part.CanCollide, part.CanTouch, part.CanQuery, part.Anchored = false, false, false, true
   end
  end
  asset:SetPrimaryPartCFrame(root.CFrame * CFrame.new(0, -3, 0))
  asset.Parent = workspace
  for name, duration in {Outer = 1.5, Middle = 12.5} do
   local part = asset:FindFirstChild(name)
   if part then
    local tween = tweenService:Create(part, TweenInfo.new(duration, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, -1), {
     Orientation = part.Orientation + Vector3.new(0, name == 'Outer' and 360 or -360, 0)
    })
    table.insert(state.tweens, tween)
    tween:Play()
   end
  end
  active[character] = state
  local player = character == players.LocalPlayer.Character and players.LocalPlayer
   or (players.GetPlayerFromCharacter and players:GetPlayerFromCharacter(character))
  if emoteAudio and player then state.stopAudio = emoteAudio:Start(player, 'nightmare_1') end
  state.stopped = track.Stopped:Connect(function()
   if active[character] == state then remove(character, true) end
  end)
  if not frameConnection then frameConnection = runService.RenderStepped:Connect(update) end
  return true
 end
 local function clearCharacter(watcher)
  disconnect(watcher.descendant)
  disconnect(watcher.played)
  if watcher.character then remove(watcher.character, false) end
  watcher.character, watcher.animator = nil, nil
 end
 local function watchCharacter(watcher, character)
  clearCharacter(watcher)
  watcher.character = character
  local function attach()
   local humanoid = character:FindFirstChildOfClass('Humanoid')
   local animator = humanoid and humanoid:FindFirstChildOfClass('Animator')
   if not animator or watcher.animator == animator then return end
   disconnect(watcher.played)
   watcher.animator = animator
   local function played(track)
    local animation = track.Animation
    if animation and tostring(animation.AnimationId):match('%d+$') == animationId then show(character, track) end
   end
   watcher.played = animator.AnimationPlayed:Connect(played)
   for _, track in animator:GetPlayingAnimationTracks() do played(track) end
  end
  watcher.descendant = character.DescendantAdded:Connect(attach)
  attach()
 end
 local function watch(player)
  if player == players.LocalPlayer or watchers[player] then return end
  local watcher = {}
  watchers[player] = watcher
  watcher.added = player.CharacterAdded:Connect(function(character) watchCharacter(watcher, character) end)
  watcher.removing = player.CharacterRemoving:Connect(function(character)
   if watcher.character == character then clearCharacter(watcher) end
  end)
  if player.Character then watchCharacter(watcher, player.Character) end
 end
 local function unwatch(player)
  local watcher = watchers[player]
  if not watcher then return end
  watchers[player] = nil
  disconnect(watcher.added) disconnect(watcher.removing)
  clearCharacter(watcher)
 end
 local joined = players.PlayerAdded:Connect(watch)
 local left = players.PlayerRemoving:Connect(unwatch)
 for _, player in players:GetPlayers() do watch(player) end
 local localTrack, localAnimation, localCharacter
 function api:Stop()
  if localCharacter then remove(localCharacter, false) localCharacter = nil end
  if localTrack then localTrack:Stop() localTrack:Destroy() localTrack = nil end
  if localAnimation then localAnimation:Destroy() localAnimation = nil end
 end
 function api:Start(onStop)
  if destroyed then return false end
  self:Stop()
  local character = players.LocalPlayer.Character
  local humanoid = character and character:FindFirstChildOfClass('Humanoid')
  -- Use the game's existing Animator so Roblox can replicate this animation.
  local animator = humanoid and humanoid:FindFirstChildOfClass('Animator')
  if not animator then return false end
  localAnimation = Instance.new('Animation')
  localAnimation.AnimationId = 'rbxassetid://'..animationId
  local ok, track = pcall(function() return animator:LoadAnimation(localAnimation) end)
  if not ok or not track then self:Stop() return false end
  localTrack, localCharacter = track, character
  track.Looped = true
  local played = pcall(function() track:Play() end)
  if not played then self:Stop() return false end
  if not show(character, track, function() self:Stop() if onStop then onStop() end end) then self:Stop() return false end
  return true
 end
 function api:Destroy()
  if destroyed then return end
  destroyed = true
  disconnect(joined) disconnect(left)
  self:Stop()
  for player in watchers do unwatch(player) end
  for character in active do remove(character, false) end
 end
 return api
end
