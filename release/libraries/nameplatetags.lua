return function(tags, players, playerGui, world, runService)
	local controller = {Active = true}
	local watched, billboards, containers, connections = {}, {}, {}, {}
	local retiredCharacters = setmetatable({}, {__mode = 'k'})
	local function connect(signal, callback, list)
		if not signal then return end
		local connection = signal:Connect(callback)
		table.insert(list or connections, connection)
	end
	local function disconnect(list)
		for _, connection in list do connection:Disconnect() end
		table.clear(list)
	end
	local function escape(text)
		return (text:gsub('&', '&amp;'):gsub('<', '&lt;'):gsub('>', '&gt;'))
	end
	local function playerNames(player)
		local names = {player.Name, player.DisplayName}
		if type(player.GetAttribute) == 'function' then
			for _, key in {'DisguiseDisplayName', 'DisguiseUsername'} do
				local name = player:GetAttribute(key)
				if type(name) == 'string' and name ~= '' then table.insert(names, name) end
			end
		end
		return names
	end
	local function ownerOf(billboard, label, original)
		local adornee = billboard.Adornee
		for player, state in watched do
			local character = state.Character
			if character and (billboard:IsDescendantOf(character)
				or adornee and (adornee == character or adornee:IsDescendantOf(character))) then return player, true end
		end
		for character in retiredCharacters do
			if billboard:IsDescendantOf(character) or adornee and (adornee == character or adornee:IsDescendantOf(character)) then return end
		end
		-- Match-only plates can target a cloned rig instead of Player.Character.
		-- Use an exact, unique display-name match only for nameplate labels.
		if not label or not (label.Name:lower():find('name', 1, true)
			or billboard.Name:lower():find('name', 1, true)) then return end
		local plain = original:gsub('<[^>]->', ''):match('^%s*(.-)%s*$')
		repeat
			local rest, count = plain:gsub('^%[[^%]]+%]%s*', '', 1)
			plain = rest
			if count == 0 then break end
		until false
		local match
		for player in watched do
			for _, name in playerNames(player) do
				if plain == name then
					if match and match ~= player then return end
					match = player
				end
			end
		end
		return match
	end
	local function restore(label, entry)
		if label.Parent and label.Text == entry.Rendered then
			entry.Applying = true
			label.Text = entry.Original
			label.RichText = entry.RichText
			entry.Applying = false
		end
		entry.Rendered = nil
	end
	local function watchLabel(billboard, state, label)
		if not label:IsA('TextLabel') or state.Labels[label] then return end
		if label:FindFirstAncestorWhichIsA('BillboardGui') ~= billboard then return end
		local entry = {Original = label.Text, RichText = label.RichText, Connections = {}}
		state.Labels[label] = entry
		local function apply()
			if not controller.Active or not label.Parent or entry.Applying then return end
			if label.Text ~= entry.Rendered then entry.Original = label.Text end
			local original = entry.Original
			local player, characterOwned = ownerOf(billboard, label, original)
			local plain = original:gsub('<[^>]->', '')
			-- Native DisplayName text may be rewritten by a name/streamer spoofer.
			-- The owning character and label role are stronger identity evidence.
			local nameRole = ({DisplayName = true, PlayerName = true, Username = true, NameLabel = true, NameText = true, Name = true})[label.Name]
			local isName = characterOwned and nameRole or false
			if player and not isName then
				for _, name in playerNames(player) do
					if name ~= '' and plain:find(name, 1, true) then isName = true; break end
				end
			end
			local tag = player and tags:Prefix(player.UserId, true):gsub('%s+$', '') or ''
			if not isName or tag == '' then restore(label, entry); return end
			local plainTag = tags:Prefix(player.UserId, false):gsub('%s+$', '')
			if plain:find(plainTag, 1, true) then return end
			entry.Applying = true
			entry.Rendered = tag..' '..(entry.RichText and original or escape(original))
			label.RichText = true
			label.Text = entry.Rendered
			entry.Applying = false
		end
		entry.Apply = apply
		connect(label:GetPropertyChangedSignal('Text'), apply, entry.Connections)
		connect(label:GetPropertyChangedSignal('RichText'), apply, entry.Connections)
		connect(label.AncestryChanged, apply, entry.Connections)
		connect(label.Destroying, function()
			disconnect(entry.Connections)
			state.Labels[label] = nil
		end, entry.Connections)
		apply()
	end
	local function refresh()
		for _, state in billboards do
			for _, entry in state.Labels do entry.Apply() end
		end
	end
	local function watchBillboard(billboard)
		if billboards[billboard] or not billboard:IsA('BillboardGui')
			or billboard.Name:lower():find('chat', 1, true) then return end
		local state = {Labels = {}, Connections = {}}
		billboards[billboard] = state
		local function update()
			for _, entry in state.Labels do entry.Apply() end
		end
		connect(billboard:GetPropertyChangedSignal('Adornee'), update, state.Connections)
		connect(billboard.AncestryChanged, update, state.Connections)
		connect(billboard.DescendantAdded, function(label) watchLabel(billboard, state, label) end, state.Connections)
		connect(billboard.Destroying, function()
			disconnect(state.Connections)
			for label, entry in state.Labels do restore(label, entry); disconnect(entry.Connections) end
			billboards[billboard] = nil
		end, state.Connections)
		for _, label in billboard:GetDescendants() do watchLabel(billboard, state, label) end
	end
	local function inspect(obj)
		if obj:IsA('BillboardGui') then watchBillboard(obj)
		elseif obj:IsA('TextLabel') then
			local billboard = obj:FindFirstAncestorWhichIsA('BillboardGui')
			if billboard then watchBillboard(billboard); local state = billboards[billboard]
				if state then watchLabel(billboard, state, obj) end
			end
		end
	end
	local function watchContainer(container)
		if not container or containers[container] then return end
		containers[container] = true
		connect(container.DescendantAdded, inspect)
		for _, obj in container:GetDescendants() do inspect(obj) end
	end
	local function bindCharacter(player, state, character)
		if state.Character == character then return end
		disconnect(state.CharacterConnections)
		if state.Character then retiredCharacters[state.Character] = true end
		if character then retiredCharacters[character] = nil end
		state.Character = character
		if character then
			connect(character.DescendantAdded, inspect, state.CharacterConnections)
			for _, obj in character:GetDescendants() do inspect(obj) end
		end
		refresh()
	end
	local function addPlayer(player)
		if watched[player] then return end
		local state = {Connections = {}, CharacterConnections = {}}
		watched[player] = state
		connect(player.CharacterAdded, function(character) bindCharacter(player, state, character) end, state.Connections)
		connect(player.CharacterRemoving, function(character)
			if state.Character == character then bindCharacter(player, state, nil) end
		end, state.Connections)
		bindCharacter(player, state, player.Character)
	end
	local function removePlayer(player)
		local state = watched[player]
		if not state then return end
		disconnect(state.Connections); disconnect(state.CharacterConnections)
		watched[player] = nil
		refresh()
	end
	connect(players.PlayerAdded, addPlayer)
	connect(players.PlayerRemoving, removePlayer)
	for _, player in players:GetPlayers() do addPlayer(player) end
	watchContainer(playerGui)
	watchContainer(world)
	local localPlayer = players.LocalPlayer
	if localPlayer then
		connect(localPlayer.ChildAdded, function(child)
			if child:IsA('PlayerGui') then watchContainer(child) end
		end)
	end
	-- Reconcile only already discovered plates; never scan Workspace per frame.
	if runService then
		local elapsed = 0
		connect(runService.Heartbeat, function(dt)
			elapsed += dt
			if elapsed < 0.25 then return end
			elapsed = 0
			if not controller.Active then return end
			for player, state in watched do
				if player.Character ~= state.Character then bindCharacter(player, state, player.Character) end
			end
			refresh()
		end)
	end
	table.insert(connections, tags:OnChanged(refresh))
	function controller:Destroy()
		if not self.Active then return end
		self.Active = false
		disconnect(connections)
		for _, state in watched do disconnect(state.Connections); disconnect(state.CharacterConnections) end
		for _, state in billboards do
			disconnect(state.Connections)
			for label, entry in state.Labels do restore(label, entry); disconnect(entry.Connections) end
		end
		table.clear(watched); table.clear(billboards); table.clear(containers)
	end
	return controller
end
