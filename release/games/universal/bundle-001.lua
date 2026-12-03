--@aether-file base.lua
local vape = shared.vape
local loadstring = function(...)
	local res, err = loadstring(...)
	if err and vape then
		vape:CreateNotification('AetherV2', 'Failed to load : ' .. err, 30, 'alert')
	end
	return res
end
local isfile = isfile
	or function(file)
		local suc, res = pcall(function()
			return readfile(file)
		end)
		return suc and res ~= nil and res ~= ''
	end
local function downloadFile(path, func)
	if not isfile(path) then
		local suc, res = pcall(function()
			if type(shared.AetherV2FetchSource) == 'function' then
				return shared.AetherV2FetchSource(path)
			end
			return shared.MascotV4Source.Read(path)
		end)
		if not suc or res == '404: Not Found' then
			error(res)
		end
		if path:sub(-4) == '.lua' then
			res = '--This watermark is used to delete the file if its cached, remove it to make the file persist after vape updates.\n'.. res
		end
		writefile(path, res)
	end
	return (func or readfile)(path)
end
local run = function(func)
	local success, result = xpcall(func, debug and debug.traceback or tostring)
	if not success then
		warn('[AetherV2] Skipped a universal module during startup: '..tostring(result))
	end
	local yieldBuild = shared.vape and shared.vape.YieldBuild
	if yieldBuild then yieldBuild() end
	return success
end
local queue_on_teleport = queue_on_teleport or function() end
local cloneref = cloneref or function(obj)
	return obj
end

local playersService = cloneref(game:GetService('Players'))
local replicatedStorage = cloneref(game:GetService('ReplicatedStorage'))
local runService = cloneref(game:GetService('RunService'))
local pathfindingService = cloneref(game:GetService('PathfindingService'))
local inputService = cloneref(game:GetService('UserInputService'))
local textService = cloneref(game:GetService('TextService'))
local tweenService = cloneref(game:GetService('TweenService'))
local lightingService = cloneref(game:GetService('Lighting'))
local marketplaceService = cloneref(game:GetService('MarketplaceService'))
local teleportService = cloneref(game:GetService('TeleportService'))
local proximityPromptService = cloneref(game:GetService('ProximityPromptService'))
local httpService = cloneref(game:GetService('HttpService'))
local guiService = cloneref(game:GetService('GuiService'))
local groupService = cloneref(game:GetService('GroupService'))
local textChatService = cloneref(game:GetService('TextChatService'))
local contextService = cloneref(game:GetService('ContextActionService'))
local coreGui = game:GetService('CoreGui')

local isnetworkowner = isnetworkowner or function() return true end
local gameCamera = workspace.CurrentCamera or workspace:FindFirstChildWhichIsA('Camera')
local lplr = playersService.LocalPlayer
local assetfunction = getcustomasset

local tween = vape.Libraries.tween
local targetinfo = vape.Libraries.targetinfo
local getfontsize = vape.Libraries.getfontsize
local getcustomasset = vape.Libraries.getcustomasset

local TargetStrafeVector, SpiderShift, WaypointFolder
local Spider = { Enabled = false }
local Phase = { Enabled = false }

local function addBlur(parent)
	local blur = Instance.new('ImageLabel')
	blur.Name = 'Blur'
	blur.Size = UDim2.new(1, 89, 1, 52)
	blur.Position = UDim2.fromOffset(-48, -31)
	blur.BackgroundTransparency = 1
	blur.Image = getcustomasset('MeowClient/assets/new/blur.png')
	blur.ScaleType = Enum.ScaleType.Slice
	blur.SliceCenter = Rect.new(52, 31, 261, 502)
	blur.Parent = parent
	return blur
end

local function calculateMoveVector(vec)
	local c, s
	local _, _, _, R00, R01, R02, _, _, R12, _, _, R22 = gameCamera.CFrame:GetComponents()
	if R12 < 1 and R12 > -1 then
		c = R22
		s = R02
	else
		c = R00
		s = -R01 * math.sign(R12)
	end
	vec = Vector3.new((c * vec.X + s * vec.Z), 0, (c * vec.Z - s * vec.X)) / math.sqrt(c * c + s * s)
	return vec.Unit == vec.Unit and vec.Unit or Vector3.zero
end

local function isFriend(plr, recolor)
	if vape.Categories.Friends.Options['Use friends'].Enabled then
		local friend = table.find(vape.Categories.Friends.ListEnabled, plr.Name) and true
		if recolor then
			friend = friend and vape.Categories.Friends.Options['Recolor visuals'].Enabled
		end
		return friend
	end
	return nil
end

local function isTarget(plr)
	return table.find(vape.Categories.Targets.ListEnabled, plr.Name) and true
end

local function canClick()
	local mousepos = (inputService:GetMouseLocation() - guiService:GetGuiInset())
	for _, v in lplr.PlayerGui:GetGuiObjectsAtPosition(mousepos.X, mousepos.Y) do
		local obj = v:FindFirstAncestorOfClass('ScreenGui')
		if v.Active and v.Visible and obj and obj.Enabled then
			return false
		end
	end
	for _, v in coreGui:GetGuiObjectsAtPosition(mousepos.X, mousepos.Y) do
		local obj = v:FindFirstAncestorOfClass('ScreenGui')
		if v.Active and v.Visible and obj and obj.Enabled then
			return false
		end
	end
	return (not vape.gui.ScaledGui.ClickGui.Visible) and (not inputService:GetFocusedTextBox())
end

local function getTableSize(tab)
	local ind = 0
	for _ in tab do
		ind += 1
	end
	return ind
end

local function getTool()
	return lplr.Character and lplr.Character:FindFirstChildWhichIsA('Tool', true) or nil
end

local function notif(...)
	return vape:CreateNotification(...)
end

local function removeTags(str)
	str = str:gsub('<br%s*/>', '\n')
	return (str:gsub('<[^<>]->', ''))
end

local function rakNetCheck(module)
	if not (raknet and raknet.add_send_hook and pcall(raknet.add_send_hook, function() end)) then
		notif(module, 'This feature requires raknet! (risky feature, please do not use on mains.)', 10, 'warning')
		return false
	end

	return true
end

local visited, attempted, tpSwitch = {}, {}, false
local serverPages, searching = {}, false
local serverModes = { 'Least Players', 'Most Players', 'Lowest Ping', 'Highest FPS', 'Random' }
local serverAliases = { Ascending = 'Least Players', Descending = 'Most Players' }
local function serverPage(order, cursor)
	local key = order .. '/' .. (cursor or '')
	local entry = serverPages[key]
	if entry and entry.At + 30 > tick() then
		return entry.Data
	end
	local suc, data = pcall(function()
		return httpService:JSONDecode(game:HttpGet(
			'https://games.roblox.com/v1/games/'
				.. game.PlaceId
				.. '/servers/Public?sortOrder='
				.. order
				.. '&excludeFullGames=true&limit=100'
				.. (cursor and '&cursor=' .. cursor or '')
		))
	end)
	if suc and type(data) == 'table' and type(data.data) == 'table' then
		serverPages[key] = { At = tick(), Data = data }
		return data
	end
	local message = suc and type(data) == 'table' and data.errors and data.errors[1] and data.errors[1].message
	return nil, message or 'no data'
end
local function serverHop(_, mode, skipVisited)
	if searching then
		return
	end
	mode = serverAliases[mode] or mode
	if not table.find(serverModes, mode) then
		mode = 'Most Players'
	end
	local ranked = mode == 'Lowest Ping' or mode == 'Highest FPS' or mode == 'Random'
	local skip = skipVisited ~= false

	visited = shared.vapeserverhoplist and shared.vapeserverhoplist:split('/') or {}
	if not table.find(visited, game.JobId) then
		table.insert(visited, game.JobId)
	end
	searching = true
	notif('AetherV2', 'Searching for an available server.', 2)

	local order = mode == 'Least Players' and 1 or mode == 'Random' and math.random(1, 2) or 2
	local pages, cursor, pick, failure = 0, nil, nil, nil
	local sample = {}
	repeat
		local data, message = serverPage(order, cursor)
		if not data then
			failure = message
			break
		end
		for _, v in data.data do
			local maxPlayers = tonumber(v.maxPlayers) or playersService.MaxPlayers
			if
				type(v.id) == 'string'
				and v.id ~= game.JobId
				and (tonumber(v.playing) or 0) < maxPlayers
				and not table.find(attempted, v.id)
				and not (skip and table.find(visited, v.id))
			then
				if not ranked then
					pick = v
					break
				end
				table.insert(sample, v)
			end
		end
		cursor = data.nextPageCursor
		pages += 1
		if pick or not cursor or pages >= (ranked and 3 or 10) then
			break
		end
		task.wait(0.35)
	until false

	local detail
	if ranked and #sample > 0 then
		if mode == 'Random' then
			pick = sample[math.random(1, #sample)]
		elseif mode == 'Lowest Ping' then
			table.sort(sample, function(a, b)
				local pa, pb = tonumber(a.ping) or 0, tonumber(b.ping) or 0
				return (pa > 0 and pa or math.huge) < (pb > 0 and pb or math.huge)
			end)
			pick = sample[1]
			if (tonumber(pick.ping) or 0) > 0 then
				detail = math.floor(pick.ping) .. ' ms'
			end
		else
			table.sort(sample, function(a, b)
				return (tonumber(a.fps) or 0) > (tonumber(b.fps) or 0)
			end)
			pick = sample[1]
			if (tonumber(pick.fps) or 0) > 0 then
				detail = math.floor(pick.fps) .. ' fps'
			end
		end
	end

	searching = false
	if pick then
		table.insert(attempted, pick.id)
		notif('AetherV2', 'Found! Teleporting.' .. (detail and ' (' .. detail .. ')' or ''), 5)
		teleportService:TeleportToPlaceInstance(game.PlaceId, pick.id)
	elseif failure then
		notif('AetherV2', 'Failed to grab servers. (' .. tostring(failure) .. ')', 5, 'warning')
	else
		notif('AetherV2', 'Failed to find an available server.', 5, 'warning')
	end
end

vape:Clean(lplr.OnTeleport:Connect(function()
	if not tpSwitch then
		tpSwitch = true
		queue_on_teleport(
			"shared.vapeserverhoplist = '"
				.. table.concat(visited, '/')
				.. "'\nshared.vapeserverhopprevious = '"
				.. game.JobId
				.. "'"
		)
	end
end))

vape.Libraries.string = loadstring(downloadFile('MeowClient/libraries/string.lua'), 'string')()
local frictionTable, oldfrict, entitylib = {}, {}
local function updateVelocity()
	if getTableSize(frictionTable) > 0 then
		if entitylib.isAlive then
			for _, v in entitylib.character.Character:GetChildren() do
				if v:IsA('BasePart') and v.Name ~= 'HumanoidRootPart' and not oldfrict[v] then
					oldfrict[v] = v.CustomPhysicalProperties or 'none'
					v.CustomPhysicalProperties = PhysicalProperties.new(0.0001, 0.2, 0.5, 1, 1)
				end
			end
		end
	else
		for i, v in oldfrict do
			i.CustomPhysicalProperties = v ~= 'none' and v or nil
		end
		table.clear(oldfrict)
	end
end

local function motorMove(target, cf)
	local part = Instance.new('Part')
	part.Anchored = true
	part.Parent = workspace
	local motor = Instance.new('Motor6D')
	motor.Part0 = target
	motor.Part1 = part
	motor.C1 = cf
	motor.Parent = part
	task.delay(0, part.Destroy, part)
end

local hash = loadstring(downloadFile('MeowClient/libraries/hash.lua'), 'hash')()
getgenv().used_init = true
local prediction = loadstring(downloadFile('MeowClient/libraries/prediction.lua'), 'prediction')()
entitylib = loadstring(downloadFile('MeowClient/libraries/entity.lua'), 'entitylibrary')()
local whitelist = {
	customtags = {},
	data = {WhitelistedUsers = {}},
	loaded = true,
	localprio = 0,
}
do
	local ok, profiler = pcall(function()
		return shared.AetherProfiler or loadstring(downloadFile('MeowClient/libraries/profiler.lua'), 'profiler')()
	end)
	if ok and type(profiler) == 'table' then
		vape.Libraries.profiler = profiler
		runService = profiler.RunService
	end
end
local task = vape.Libraries.profiler and vape.Libraries.profiler.Task or task
vape.Libraries.fovcircle = loadstring(downloadFile('MeowClient/libraries/fovcircle.lua'), 'fovcircle')()
vape.Libraries.entity = entitylib
vape.Libraries.whitelist = whitelist
vape.Libraries.prediction = prediction
vape.Libraries.hash = hash
vape.Libraries.auraanims = {
	Normal = {
		{
			CFrame = CFrame.new(-0.17, -0.14, -0.12) * CFrame.Angles(math.rad(-53), math.rad(50), math.rad(-64)),
			Time = 0.1,
		},
		{
			CFrame = CFrame.new(-0.55, -0.59, -0.1) * CFrame.Angles(math.rad(-161), math.rad(54), math.rad(-6)),
			Time = 0.08,
		},
		{
			CFrame = CFrame.new(-0.62, -0.68, -0.07) * CFrame.Angles(math.rad(-167), math.rad(47), math.rad(-1)),
			Time = 0.03,
		},
		{
			CFrame = CFrame.new(-0.56, -0.86, 0.23) * CFrame.Angles(math.rad(-167), math.rad(49), math.rad(-1)),
			Time = 0.03,
		},
	},
	Random = {},
	['Horizontal Spin'] = {
		{ CFrame = CFrame.Angles(math.rad(-10), math.rad(-90), math.rad(-80)), Time = 0.12 },
		{ CFrame = CFrame.Angles(math.rad(-10), math.rad(180), math.rad(-80)), Time = 0.12 },
		{ CFrame = CFrame.Angles(math.rad(-10), math.rad(90), math.rad(-80)), Time = 0.12 },
		{ CFrame = CFrame.Angles(math.rad(-10), 0, math.rad(-80)), Time = 0.12 },
	},
	['Vertical Spin'] = {
		{ CFrame = CFrame.Angles(math.rad(-90), 0, math.rad(15)), Time = 0.12 },
		{ CFrame = CFrame.Angles(math.rad(180), 0, math.rad(15)), Time = 0.12 },
		{ CFrame = CFrame.Angles(math.rad(90), 0, math.rad(15)), Time = 0.12 },
		{ CFrame = CFrame.Angles(0, 0, math.rad(15)), Time = 0.12 },
	},
	Exhibition = {
		{
			CFrame = CFrame.new(0.69, -0.7, 0.6) * CFrame.Angles(math.rad(-30), math.rad(50), math.rad(-90)),
			Time = 0.1,
		},
		{
			CFrame = CFrame.new(0.7, -0.71, 0.59) * CFrame.Angles(math.rad(-84), math.rad(50), math.rad(-38)),
			Time = 0.2,
		},
	},
	['Exhibition Old'] = {
		{
			CFrame = CFrame.new(0.69, -0.7, 0.6) * CFrame.Angles(math.rad(-30), math.rad(50), math.rad(-90)),
			Time = 0.15,
		},
		{
			CFrame = CFrame.new(0.69, -0.7, 0.6) * CFrame.Angles(math.rad(-30), math.rad(50), math.rad(-90)),
			Time = 0.05,
		},
		{
			CFrame = CFrame.new(0.7, -0.71, 0.59) * CFrame.Angles(math.rad(-84), math.rad(50), math.rad(-38)),
			Time = 0.1,
		},
		{
			CFrame = CFrame.new(0.7, -0.71, 0.59) * CFrame.Angles(math.rad(-84), math.rad(50), math.rad(-38)),
			Time = 0.05,
		},
		{
			CFrame = CFrame.new(0.63, -0.1, 1.37) * CFrame.Angles(math.rad(-84), math.rad(50), math.rad(-38)),
			Time = 0.15,
		},
	},
}

local SpeedMethods
local SpeedMethodList = {'Velocity'}
SpeedMethods = {
	Velocity = function(options, moveDirection)
		local root = entitylib.character.RootPart
		root.AssemblyLinearVelocity = (moveDirection * options.Value.Value) + Vector3.new(0, root.AssemblyLinearVelocity.Y, 0)
	end,
	Impulse = function(options, moveDirection)
		local root = entitylib.character.RootPart
		local diff = ((moveDirection * options.Value.Value) - root.AssemblyLinearVelocity) * Vector3.new(1, 0, 1)
		if diff.Magnitude > (moveDirection == Vector3.zero and 10 or 2) then
			root:ApplyImpulse(diff * root.AssemblyMass)
		end
	end,
	CFrame = function(options, moveDirection, dt)
		local root = entitylib.character.RootPart
		local velocity = root.AssemblyLinearVelocity
		local dest = (moveDirection * math.max(options.Value.Value - Vector3.new(velocity.X, 0, velocity.Z).Magnitude, 0) * dt)
		if options.WallCheck.Enabled then
			options.rayCheck.FilterDescendantsInstances = { lplr.Character, gameCamera }
			options.rayCheck.CollisionGroup = root.CollisionGroup
			local ray = workspace:Raycast(root.Position, dest, options.rayCheck)
			if ray then
				local into = dest:Dot(ray.Normal)
				if into < 0 then
					dest -= ray.Normal * into
				end
			end
		end
		root.CFrame += dest
	end,
	TP = function(options, moveDirection)
		if options.TPTiming < tick() then
			options.TPTiming = tick() + options.TPFrequency.Value
			SpeedMethods.CFrame(options, moveDirection, 1)
		end
	end,
	WalkSpeed = function(options)
		if not options.WalkSpeed then
			options.WalkSpeed = entitylib.character.Humanoid.WalkSpeed
		end
		entitylib.character.Humanoid.WalkSpeed = options.Value.Value
	end,
	Pulse = function(options, moveDirection)
		local root = entitylib.character.RootPart
		local dt = math.max(options.Value.Value - entitylib.character.Humanoid.WalkSpeed, 0)
		dt = dt * (1 - math.min((tick() % (options.PulseLength.Value + options.PulseDelay.Value)) / options.PulseLength.Value, 1))
		root.AssemblyLinearVelocity = (moveDirection * (entitylib.character.Humanoid.WalkSpeed + dt)) + Vector3.new(0, root.AssemblyLinearVelocity.Y, 0)
	end,
}
for name in SpeedMethods do
	if not table.find(SpeedMethodList, name) then
		table.insert(SpeedMethodList, name)
	end
end

run(function()
	entitylib.getUpdateConnections = function(ent)
		local hum = ent.Humanoid
		return {
			hum:GetPropertyChangedSignal('Health'),
			hum:GetPropertyChangedSignal('MaxHealth'),
			{
				Connect = function()
					ent.Friend = ent.Player and isFriend(ent.Player) or nil
					ent.Target = ent.Player and isTarget(ent.Player) or nil
					return {Disconnect = function() end,}
				end,
			},
		}
	end

	entitylib.targetCheck = function(ent)
		if ent.TeamCheck then
			return ent:TeamCheck()
		end
		if ent.NPC then
			return true
		end
		if isFriend(ent.Player) then
			return false
		end
		if not select(2, whitelist:get(ent.Player)) then
			return false
		end
		if vape.Categories.Main.Options['Teams by server'].Enabled then
			if not lplr.Team then
				return true
			end
			if not ent.Player.Team then
				return true
			end
			if ent.Player.Team ~= lplr.Team then
				return true
			end
			return #ent.Player.Team:GetPlayers() == #playersService:GetPlayers()
		end
		return true
	end

	entitylib.getEntityColor = function(ent)
		ent = ent.Player
		if not (ent and vape.Categories.Main.Options['Use team color'].Enabled) then
			return
		end
		if isFriend(ent, true) then
			return Color3.fromHSV(vape.Categories.Friends.Options['Friends color'].Hue, vape.Categories.Friends.Options['Friends color'].Sat, vape.Categories.Friends.Options['Friends color'].Value)
		end
		return tostring(ent.TeamColor) ~= 'White' and ent.TeamColor.Color or nil
	end

	vape:Clean(function()
		entitylib.kill()
		entitylib = nil
	end)
	vape:Clean(vape.Categories.Friends.Update.Event:Connect(function()
		entitylib.refresh()
	end))
	vape:Clean(vape.Categories.Targets.Update.Event:Connect(function()
		entitylib.refresh()
	end))
	vape:Clean(entitylib.Events.LocalAdded:Connect(updateVelocity))
	vape:Clean(workspace:GetPropertyChangedSignal('CurrentCamera'):Connect(function()
		gameCamera = workspace.CurrentCamera or workspace:FindFirstChildWhichIsA('Camera')
	end))
end)

run(function()
	function whitelist:get()
		return 0, true
	end

	function whitelist:isingame()
		return false
	end

	function whitelist:tag()
		return ''
	end

	function whitelist:getplayer()
		return nil
	end

	function whitelist:playeradded() end
	function whitelist:process() end
	function whitelist:newchat() end
	function whitelist:oldchat() end
	function whitelist:hook() end
	function whitelist:announce() end
	function whitelist:update()
		return false
	end

	vape:Clean(function()
		table.clear(whitelist.data)
		table.clear(whitelist.customtags)
		table.clear(whitelist)
	end)
end)

run(function()
	local createTags = loadstring(downloadFile('MeowClient/libraries/chattags.lua'), 'chattags')()
	local tags = createTags({
		Decode = function(body) return httpService:JSONDecode(body) end,
		NewProperties = function() return Instance.new('TextChatMessageProperties') end
	})
	vape.Libraries.chattags = tags
	vape:Clean(function() tags:Destroy() end)
	local createNameplateTags = loadstring(downloadFile('MeowClient/libraries/nameplatetags.lua'), 'nameplatetags')()
	local nameplateTags = createNameplateTags(tags, playersService, lplr:FindFirstChildOfClass('PlayerGui'), workspace, runService)
	vape:Clean(function() nameplateTags:Destroy() end)
	-- This adapter supplies cosmetic name tags only; whitelist:get and all
	-- incoming command handlers remain disabled.
	function whitelist:tag(player, text, rich)
		return player and tags:Prefix(player.UserId, rich) or ''
	end
	if textChatService.ChatVersion == Enum.ChatVersion.TextChatService then
		tags:Install(textChatService, function(service, key)
			if type(getcallbackvalue) == 'function' then return getcallbackvalue(service, key) end
			return service[key]
		end)
	end
	local tagCache = 'MeowClient/profiles/chat-tags-cache.json'
	local cacheOk, cachedTags = pcall(readfile, tagCache)
	local hasCachedTags = cacheOk and tags:Load(cachedTags)
	if hasCachedTags and entitylib and entitylib.refresh then entitylib.refresh() end
	vape:Clean(task.spawn(function()
		for attempt = 1, 3 do
			if not tags.Active then return end
			local ok, body = pcall(game.HttpGet, game, 'https://codeberg.org/Mascot/MeowClientTags/raw/branch/main/chat-tags.json', true)
			if not tags.Active then return end
			if ok and tags:Load(body) then
				pcall(writefile, tagCache, body)
				if entitylib and entitylib.refresh then entitylib.refresh() end
				return
			end
			if attempt < 3 then task.wait(attempt * 10) end
		end
		if tags.Active then
			warn(hasCachedTags and '[MeowClient] Hosted chat tags unavailable; using the saved tag list.'
				or '[MeowClient] Hosted chat tags unavailable and no saved tag list exists. Try again after the host rate limit clears.')
		end
	end))
end)

entitylib.start()

local mouseClicked

local Fly
local LongJump

getgenv().used_init = true




--@aether-file Overlays/Radar.lua
run(function()
	local Radar
	local Targets
	local DotStyle
	local PlayerColor
	local Clamp
	local Range
	local Reference = {}
	local bkg

	local function Added(ent)
		if not Targets.Players.Enabled and ent.Player then
			return
		end
		if not Targets.NPCs.Enabled and ent.NPC then
			return
		end
		if (not ent.Targetable) and not ent.Friend then
			return
		end
		if vape.ThreadFix then
			setthreadidentity(8)
		end

		local dot = Instance.new('Frame')
		dot.Size = UDim2.fromOffset(4, 4)
		dot.AnchorPoint = Vector2.new(0.5, 0.5)
		dot.BackgroundColor3 = entitylib.getEntityColor(ent)
			or Color3.fromHSV(PlayerColor.Hue, PlayerColor.Sat, PlayerColor.Value)
		dot.Parent = bkg
		local corner = Instance.new('UICorner')
		corner.CornerRadius = UDim.new(DotStyle.Value == 'Circles' and 1 or 0, 0)
		corner.Parent = dot
		local stroke = Instance.new('UIStroke')
		stroke.Color = Color3.new()
		stroke.Thickness = 1
		stroke.Transparency = 0.8
		stroke.Parent = dot
		Reference[ent] = dot
	end

	local function Removed(ent)
		local v = Reference[ent]
		if v then
			if vape.ThreadFix then
				setthreadidentity(8)
			end
			Reference[ent] = nil
			v:Destroy()
		end
	end

	Radar = vape:CreateOverlay({
		Name = 'Radar',
		Icon = getcustomasset('MeowClient/assets/new/radaricon.png'),
		Size = UDim2.fromOffset(14, 14),
		Position = UDim2.fromOffset(12, 13),
		Function = function(callback)
			if callback then
				Radar:Clean(entitylib.Events.EntityRemoved:Connect(Removed))
				for _, v in entitylib.List do
					if Reference[v] then
						Removed(v)
					end
					Added(v)
				end
				Radar:Clean(entitylib.Events.EntityAdded:Connect(function(ent)
					if Reference[ent] then
						Removed(ent)
					end
					Added(ent)
				end))
				Radar:Clean(vape.Categories.Friends.ColorUpdate.Event:Connect(function()
					for ent, dot in Reference do
						dot.BackgroundColor3 = entitylib.getEntityColor(ent)
							or Color3.fromHSV(PlayerColor.Hue, PlayerColor.Sat, PlayerColor.Value)
					end
				end))
				Radar:Clean(runService.RenderStepped:Connect(function()
					if not entitylib.isAlive then return end
					local view = CFrame.lookAlong(
						entitylib.character.RootPart.Position,
						gameCamera.CFrame.LookVector * Vector3.new(1, 0, 1)
					)
					local scale = 108 / math.max(Range.Value, 1)
					local clamp = Clamp.Enabled
					for ent, dot in Reference do
						local dt = view:PointToObjectSpace(ent.RootPart.Position) * scale
						dot.Position = UDim2.fromOffset(
							clamp and math.clamp(108 + dt.X, 2, 214) or 108 + dt.X,
							clamp and math.clamp(108 + dt.Z, 8, 214) or 108 + dt.Z
						)
					end
				end))
			else
				for ent in Reference do
					Removed(ent)
				end
			end
		end,
	})
	Targets = Radar:CreateTargets({
		Players = true,
		Function = function()
			if Radar.Button.Enabled then
				Radar.Button:Toggle()
				Radar.Button:Toggle()
			end
		end,
	})
	DotStyle = Radar:CreateDropdown({
		Name = 'Dot Style',
		List = { 'Circles', 'Squares' },
		Function = function(val)
			for _, dot in Reference do
				dot.UICorner.CornerRadius = UDim.new(val == 'Circles' and 1 or 0, 0)
			end
		end,
	})
	PlayerColor = Radar:CreateColorSlider({
		Name = 'Player Colour',
		Function = function(hue, sat, val)
			for ent, dot in Reference do
				dot.BackgroundColor3 = entitylib.getEntityColor(ent) or Color3.fromHSV(hue, sat, val)
			end
		end,
	})
	bkg = Instance.new('Frame')
	bkg.Size = UDim2.fromOffset(216, 216)
	bkg.Position = UDim2.fromOffset(2, 2)
	bkg.BackgroundColor3 = Color3.new()
	bkg.BackgroundTransparency = 0.5
	bkg.ClipsDescendants = true
	bkg.Parent = Radar.Children
	local corner = Instance.new('UICorner')
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = bkg
	local stroke = Instance.new('UIStroke')
	stroke.Thickness = 2
	stroke.Color = Color3.new()
	stroke.Transparency = 0.4
	stroke.Parent = bkg
	local line1 = Instance.new('Frame')
	line1.Size = UDim2.new(0, 2, 1, 0)
	line1.Position = UDim2.fromScale(0.5, 0.5)
	line1.AnchorPoint = Vector2.new(0.5, 0.5)
	line1.ZIndex = 0
	line1.BackgroundColor3 = Color3.new(1, 1, 1)
	line1.BackgroundTransparency = 0.5
	line1.BorderSizePixel = 0
	line1.Parent = bkg
	local line2 = line1:Clone()
	line2.Size = UDim2.new(1, 0, 0, 2)
	line2.Parent = bkg
	local bar = Instance.new('Frame')
	bar.Size = UDim2.new(1, -6, 0, 4)
	bar.Position = UDim2.fromOffset(3, 0)
	bar.BackgroundColor3 = Color3.fromHSV(0.44, 1, 1)
	bar.Parent = bkg
	local barcorner = Instance.new('UICorner')
	barcorner.CornerRadius = UDim.new(0, 8)
	barcorner.Parent = bar
	Radar:CreateColorSlider({
		Name = 'Bar Colour',
		Function = function(hue, sat, val)
			bar.BackgroundColor3 = Color3.fromHSV(hue, sat, val)
		end,
	})
	Radar:CreateToggle({
		Name = 'Show Background',
		Default = true,
		Function = function(callback)
			bkg.BackgroundTransparency = callback and 0.5 or 1
			bar.BackgroundTransparency = callback and 0 or 1
			stroke.Transparency = callback and 0.4 or 1
		end,
	})
	Radar:CreateToggle({
		Name = 'Show Cross',
		Default = true,
		Function = function(callback)
			line1.BackgroundTransparency = callback and 0.5 or 1
			line2.BackgroundTransparency = callback and 0.5 or 1
		end,
	})
	Clamp = Radar:CreateToggle({
		Name = 'Clamp Radar',
		Default = true,
		Tooltip = 'Keeps out of range players on the radar\'s edge',
	})
	Range = Radar:CreateSlider({
		Name = 'Range',
		Min = 20,
		Max = 500,
		Default = 108,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end,
		Tooltip = 'How far from you the edge of the radar reaches',
	})
end)


--@aether-file Overlays/SessionInfo.lua
run(function()
	local SessionInfo
	local FontOption
	local Hide
	local TextSize
	local BorderColor
	local Title
	local TitleOffset = {}
	local Custom
	local CustomBox
	local infoholder
	local infolabel
	local infostroke

	SessionInfo = vape:CreateOverlay({
		Name = 'Session Info',
		Icon = getcustomasset('MeowClient/assets/new/textguiicon.png'),
		Size = UDim2.fromOffset(16, 12),
		Position = UDim2.fromOffset(12, 14),
		Function = function(callback)
			if callback then
				local teleportedServers
				SessionInfo:Clean(playersService.LocalPlayer.OnTeleport:Connect(function()
					if not teleportedServers then
						teleportedServers = true
						queue_on_teleport(
							"shared.vapesessioninfo = '"
								.. httpService:JSONEncode(vape.Libraries.sessioninfo.Objects)
								.. "'"
						)
					end
				end))

				if shared.vapesessioninfo then
					for i, v in httpService:JSONDecode(shared.vapesessioninfo) do
						if vape.Libraries.sessioninfo.Objects[i] and v.Saved then
							vape.Libraries.sessioninfo.Objects[i].Value = v.Value
						end
					end
				end

				repeat
					if vape.Libraries.sessioninfo then
						local stuff = { '' }
						if Title.Enabled then
							stuff[1] = TitleOffset.Enabled and '<b>Session Info</b>\n<font size="4"> </font>'
								or '<b>Session Info</b>'
						end

						for i, v in vape.Libraries.sessioninfo.Objects do
							stuff[v.Index] = not table.find(Hide.ListEnabled, i) and i .. ': ' .. v.Function(v.Value)
								or false
						end

						if #Hide.ListEnabled > 0 then
							local key, val
							repeat
								local oldkey = key
								key, val = next(stuff, key)
								if val == false then
									table.remove(stuff, key)
									key = oldkey
								end
							until not key
						end

						if Custom.Enabled then
							table.insert(stuff, CustomBox.Value)
						end

						if not Title.Enabled then
							table.remove(stuff, 1)
						end
						infolabel.Text = table.concat(stuff, '\n')
						infolabel.FontFace = FontOption.Value
						infolabel.TextSize = TextSize.Value
						local size = getfontsize(removeTags(infolabel.Text), infolabel.TextSize, infolabel.FontFace)
						infoholder.Size =
							UDim2.fromOffset(size.X + 16, size.Y + (Title.Enabled and TitleOffset.Enabled and 4 or 16))
					end
					task.wait(1)
				until not SessionInfo.Button or not SessionInfo.Button.Enabled
			end
		end,
	})
	FontOption = SessionInfo:CreateFont({
		Name = 'Font',
		Blacklist = 'Arial',
	})
	Hide = SessionInfo:CreateTextList({
		Name = 'Blacklist',
		Tooltip = 'Name of entry to hide',
		Icon = getcustomasset('MeowClient/assets/new/blockedicon.png'),
		Tab = getcustomasset('MeowClient/assets/new/blockedtab.png'),
		TabSize = UDim2.fromOffset(21, 16),
		Color = Color3.fromRGB(250, 50, 56),
	})
	SessionInfo:CreateColorSlider({
		Name = 'Background Colour',
		DefaultValue = 0,
		DefaultOpacity = 0.5,
		Function = function(hue, sat, val, opacity)
			infoholder.BackgroundColor3 = Color3.fromHSV(hue, sat, val)
			infoholder.BackgroundTransparency = 1 - opacity
		end,
	})
	BorderColor = SessionInfo:CreateColorSlider({
		Name = 'Border Colour',
		Function = function(hue, sat, val, opacity)
			infostroke.Color = Color3.fromHSV(hue, sat, val)
			infostroke.Transparency = 1 - opacity
		end,
		Darker = true,
		Visible = false,
	})
	TextSize = SessionInfo:CreateSlider({
		Name = 'Text Size',
		Min = 1,
		Max = 30,
		Default = 16,
	})
	Title = SessionInfo:CreateGroup({
		Name = 'Title',
		Function = function(callback)
			if TitleOffset and TitleOffset.Object then
			end
		end,
		Default = true,
	})
	TitleOffset = Title:CreateToggle({
		Name = 'Offset',
		Default = true,
		Darker = true,
	})
	SessionInfo:CreateToggle({
		Name = 'Border',
		Function = function(callback)
			infostroke.Enabled = callback
			BorderColor.Object.Visible = callback
		end,
	})
	Custom = SessionInfo:CreateGroup({
		Name = 'Add custom text',
	})
	CustomBox = Custom:CreateTextBox({
		Name = 'Custom text',
		Darker = true,
	})
	infoholder = Instance.new('Frame')
	infoholder.BackgroundColor3 = Color3.new()
	infoholder.BackgroundTransparency = 0.5
	infoholder.Parent = SessionInfo.Children
	vape:Clean(SessionInfo.Children:GetPropertyChangedSignal('AbsolutePosition'):Connect(function()
		if vape.ThreadFix then
			setthreadidentity(8)
		end
		local newside = SessionInfo.Children.AbsolutePosition.X > (vape.gui.AbsoluteSize.X / 2)
		infoholder.Position = UDim2.fromScale(newside and 1 or 0, 0)
		infoholder.AnchorPoint = Vector2.new(newside and 1 or 0, 0)
	end))
	local sessioninfocorner = Instance.new('UICorner')
	sessioninfocorner.CornerRadius = UDim.new(0, 5)
	sessioninfocorner.Parent = infoholder
	infolabel = Instance.new('TextLabel')
	infolabel.Size = UDim2.new(1, -16, 1, -16)
	infolabel.Position = UDim2.fromOffset(8, 8)
	infolabel.BackgroundTransparency = 1
	infolabel.TextXAlignment = Enum.TextXAlignment.Left
	infolabel.TextYAlignment = Enum.TextYAlignment.Top
	infolabel.TextSize = 16
	infolabel.TextColor3 = Color3.new(1, 1, 1)
	infolabel.TextStrokeColor3 = Color3.new()
	infolabel.TextStrokeTransparency = 0.8
	infolabel.Font = Enum.Font.Arial
	infolabel.RichText = true
	infolabel.Parent = infoholder
	infostroke = Instance.new('UIStroke')
	infostroke.Enabled = false
	infostroke.Color = Color3.fromHSV(0.44, 1, 1)
	infostroke.Parent = infoholder
	addBlur(infoholder)
	vape.Libraries.sessioninfo = {
		Objects = {},
		AddItem = function(self, name, startvalue, func, saved)
			func, saved = func or function(val)
				return val
			end, saved == nil or saved
			self.Objects[name] =
				{ Function = func, Saved = saved, Value = startvalue or 0, Index = getTableSize(self.Objects) + 2 }
			return {
				Increment = function(_, val)
					self.Objects[name].Value += (val or 1)
				end,
				Get = function()
					return self.Objects[name].Value
				end,
			}
		end,
	}
	vape.Libraries.sessioninfo:AddItem('Time Played', os.clock(), function(value)
		return os.date('!%X', math.floor(os.clock() - value))
	end)
end)


--@aether-file Overlays/Keybinds.lua
run(function()
	local Keybinds
	local FontOption
	local Hide
	local TextSize
	local BorderColor
	local Title
	local TitleOffset = {}
	local Sort
	local EnabledOnly
	local Dim
	local ShowMenu
	local ShowConfigs
	local Custom
	local CustomBox
	local holder
	local label
	local stroke
	local shown

	local function keys(bind)
		if type(bind) == 'table' and type(bind.Keys) == 'table' then bind = bind.Keys end
		if type(bind) ~= 'table' or bind.Button or #bind == 0 then return nil end
		return table.concat(bind, ' + '):upper()
	end

	local function escape(str)
		return (tostring(str):gsub('&', '&amp;'):gsub('<', '&lt;'):gsub('>', '&gt;'))
	end

	local function collect()
		local list = {}
		local function add(modules)
			if type(modules) ~= 'table' then return end
			for name, module in modules do
				local bound = keys(module.Bind)
				if bound and (module.Enabled or not EnabledOnly.Enabled) and not table.find(Hide.ListEnabled, name) then
					table.insert(list, {Name = module.DisplayName or name, Keys = bound, On = module.Enabled})
				end
			end
		end
		add(vape.Modules)
		add(vape.Legit and vape.Legit.Modules)
		add(vape.Kits and vape.Kits.Modules)

		local key = Sort.Value == 'Key' and 'Keys' or 'Name'
		table.sort(list, function(a, b)
			if a[key] == b[key] then
				return a.Name < b.Name
			end
			return a[key] < b[key]
		end)

		if ShowConfigs.Enabled then
			for _, profile in vape.Profiles or {} do
				local bound = keys(profile.Bind)
				if bound then
					table.insert(list, {Name = 'Config '..tostring(profile.Name), Keys = bound, On = profile.Name == vape.Profile})
				end
			end
		end
		if ShowMenu.Enabled then
			local bound = keys(vape.GUIBind or vape.Keybind)
			if bound then
				table.insert(list, 1, {Name = 'Menu', Keys = bound, On = true})
			end
		end
		return list
	end

	local function render()
		local lines = {}
		if Title.Enabled then
			table.insert(lines, TitleOffset.Enabled and '<b>Keybinds</b>\n<font size="4"> </font>' or '<b>Keybinds</b>')
		end
		local list = collect()
		for _, v in list do
			local line = escape(v.Name)..': '..escape(v.Keys)
			table.insert(lines, (Dim.Enabled and not v.On) and '<font transparency="0.45">'..line..'</font>' or line)
		end
		if #list == 0 then
			table.insert(lines, '<font transparency="0.45">No keybinds set</font>')
		end
		if Custom.Enabled and CustomBox.Value ~= '' then
			table.insert(lines, CustomBox.Value)
		end
		return table.concat(lines, '\n')
	end

	local function update(force)
		local text = render()
		if not force and text == shown then return end
		shown = text
		label.Text = text
		label.FontFace = FontOption.Value
		label.TextSize = TextSize.Value
		local size = getfontsize(removeTags(text), label.TextSize, label.FontFace)
		holder.Size = UDim2.fromOffset(size.X + 16, size.Y + (Title.Enabled and TitleOffset.Enabled and 4 or 16))
	end

	local function refresh()
		if Keybinds and Keybinds.Button and Keybinds.Button.Enabled and CustomBox then
			update(true)
		end
	end

	Keybinds = vape:CreateOverlay({
		Name = 'Keybinds',
		Icon = getcustomasset('MeowClient/assets/new/bind.png'),
		Size = UDim2.fromOffset(12, 12),
		Position = UDim2.fromOffset(13, 14),
		Function = function(callback)
			if callback then
				shown = nil
				repeat
					update()
					task.wait(0.25)
				until not Keybinds.Button or not Keybinds.Button.Enabled
			end
		end
	})

	holder = Instance.new('Frame')
	holder.BackgroundColor3 = Color3.new()
	holder.BackgroundTransparency = 0.5
	holder.Parent = Keybinds.Children
	vape:Clean(Keybinds.Children:GetPropertyChangedSignal('AbsolutePosition'):Connect(function()
		if vape.ThreadFix then
			setthreadidentity(8)
		end
		local newside = Keybinds.Children.AbsolutePosition.X > (vape.gui.AbsoluteSize.X / 2)
		holder.Position = UDim2.fromScale(newside and 1 or 0, 0)
		holder.AnchorPoint = Vector2.new(newside and 1 or 0, 0)
	end))
	local corner = Instance.new('UICorner')
	corner.CornerRadius = UDim.new(0, 5)
	corner.Parent = holder
	label = Instance.new('TextLabel')
	label.Size = UDim2.new(1, -16, 1, -16)
	label.Position = UDim2.fromOffset(8, 8)
	label.BackgroundTransparency = 1
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Top
	label.TextSize = 16
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextStrokeColor3 = Color3.new()
	label.TextStrokeTransparency = 0.8
	label.Font = Enum.Font.Arial
	label.RichText = true
	label.Text = ''
	label.Parent = holder
	stroke = Instance.new('UIStroke')
	stroke.Enabled = false
	stroke.Color = Color3.fromHSV(0.44, 1, 1)
	stroke.Parent = holder
	addBlur(holder)

	FontOption = Keybinds:CreateFont({
		Name = 'Font',
		Blacklist = 'Arial',
		Function = refresh
	})
	Hide = Keybinds:CreateTextList({
		Name = 'Blacklist',
		Tooltip = 'Name of a module to leave out',
		Icon = getcustomasset('MeowClient/assets/new/blockedicon.png'),
		Tab = getcustomasset('MeowClient/assets/new/blockedtab.png'),
		TabSize = UDim2.fromOffset(21, 16),
		Color = Color3.fromRGB(250, 50, 56)
	})
	Sort = Keybinds:CreateDropdown({
		Name = 'Sort',
		List = {'Name', 'Key'},
		Tooltip = 'How the list is ordered'
	})
	Keybinds:CreateColorSlider({
		Name = 'Background Colour',
		DefaultValue = 0,
		DefaultOpacity = 0.5,
		Function = function(hue, sat, val, opacity)
			holder.BackgroundColor3 = Color3.fromHSV(hue, sat, val)
			holder.BackgroundTransparency = 1 - opacity
		end
	})
	BorderColor = Keybinds:CreateColorSlider({
		Name = 'Border Colour',
		Function = function(hue, sat, val, opacity)
			stroke.Color = Color3.fromHSV(hue, sat, val)
			stroke.Transparency = 1 - opacity
		end,
		Darker = true,
		Visible = false
	})
	TextSize = Keybinds:CreateSlider({
		Name = 'Text Size',
		Min = 1,
		Max = 30,
		Default = 16,
		Function = refresh
	})
	Title = Keybinds:CreateGroup({
		Name = 'Title',
		Function = function(callback)
			if TitleOffset and TitleOffset.Object then
			end
			refresh()
		end,
		Default = true
	})
	TitleOffset = Title:CreateToggle({
		Name = 'Offset',
		Default = true,
		Darker = true,
		Function = refresh
	})
	Keybinds:CreateToggle({
		Name = 'Border',
		Function = function(callback)
			stroke.Enabled = callback
			BorderColor.Object.Visible = callback
		end
	})
	EnabledOnly = Keybinds:CreateToggle({
		Name = 'Only enabled',
		Tooltip = 'Lists a bound module only while it is switched on'
	})
	Dim = Keybinds:CreateToggle({
		Name = 'Dim disabled',
		Default = true,
		Tooltip = 'Modules that are switched off are shown fainter'
	})
	ShowMenu = Keybinds:CreateToggle({
		Name = 'Menu key',
		Default = true,
		Tooltip = 'Also shows the key that opens the menu'
	})
	ShowConfigs = Keybinds:CreateToggle({
		Name = 'Config keys',
		Default = true,
		Tooltip = 'Also shows the keys bound to configs'
	})
	Custom = Keybinds:CreateGroup({
		Name = 'Add custom text',
	})
	CustomBox = Custom:CreateTextBox({
		Name = 'Custom text',
		Darker = true
	})
end)


--@aether-file Combat/AimAssist.lua
run(function()
    local AimAssist
    local Targets
    local Part
    local FOV
    local Speed
    local CircleColor
    local CircleTransparency
    local CircleFilled
    local CircleThickness
    local CircleObject
    local RangeCircle
    local circleLibrary = vape.Libraries and vape.Libraries.fovcircle
    local RightClick
    local ShowTarget
    local moveConst = Vector2.new(1, 0.77) * math.rad(0.5)

    local function wrapAngle(num)
	num = num % math.pi
	num -= num >= (math.pi / 2) and math.pi or 0
	num += num < -(math.pi / 2) and math.pi or 0
	return num
    end

    AimAssist = vape.Categories.Combat:CreateModule({
	Name = 'AimAssist',    Function = function(callback)
		if callback then
			if type(mousemoverel) ~= 'function' then
				notif('AimAssist', 'Your executor has no mousemoverel, so AimAssist cannot move your aim here.', 6, 'warning')
				AimAssist:Toggle()
				return
			end
			local ent
			local rightClicked = not RightClick.Enabled or inputService:IsMouseButtonPressed(1)
			AimAssist:Clean(runService.RenderStepped:Connect(function(dt)
				if rightClicked and not vape.gui.ScaledGui.ClickGui.Visible then
					ent = entitylib.EntityMouse({
						Range = FOV.Value,
						Part = Part.Value,
						Players = Targets.Players.Enabled,
						Priority = Targets.Priority and Targets.Priority.Value,
						NPCs = Targets.NPCs.Enabled,
						Wallcheck = Targets.Walls.Enabled,
						Origin = gameCamera.CFrame.Position,
					})

					if ent then
						local facing = gameCamera.CFrame.LookVector
						local new = (ent[Part.Value].Position - gameCamera.CFrame.Position).Unit
						new = new == new and new or Vector3.zero

						if ShowTarget.Enabled then
							targetinfo.Targets[ent] = tick() + 1
						end

						if new ~= Vector3.zero then
							local diffYaw = wrapAngle(math.atan2(facing.X, facing.Z) - math.atan2(new.X, new.Z))
							local diffPitch = math.asin(facing.Y) - math.asin(new.Y)
							local angle = Vector2.new(diffYaw, diffPitch)
								// (moveConst * UserSettings():GetService('UserGameSettings').MouseSensitivity)

							angle *= math.min(Speed.Value * dt, 1)
							mousemoverel(angle.X, angle.Y)
						end
					end
				end
			end))

			if RightClick.Enabled then
				AimAssist:Clean(inputService.InputBegan:Connect(function(input)
					if input.UserInputType == Enum.UserInputType.MouseButton2 then
						ent = nil
						rightClicked = true
					end
				end))

				AimAssist:Clean(inputService.InputEnded:Connect(function(input)
					if input.UserInputType == Enum.UserInputType.MouseButton2 then
						rightClicked = false
					end
				end))
			end
		end
	end,
	Tooltip = 'Smoothly aims at the closest target',
    })
    Targets = AimAssist:CreateTargets({ Players = true })
    Part = AimAssist:CreateDropdown({
	Name = 'Part',
	List = { 'RootPart', 'Head' },
    })
    FOV = AimAssist:CreateSlider({
	Name = 'FOV',
	Min = 0,
	Max = 1000,
	Default = 100,
	Function = function(val)
		if CircleObject then
			CircleObject.Radius = val
		end
	end,
    })
    Speed = AimAssist:CreateSlider({
	Name = 'Speed',
	Min = 0,
	Max = 30,
	Default = 15,
    })    RangeCircle = AimAssist:CreateGroup({
		Name = 'Range Circle',
		Function = function(callback)
			if CircleObject then
				CircleObject:Destroy()
				CircleObject = nil
			end
			if callback and circleLibrary and circleLibrary.New then
				CircleObject = circleLibrary.New({
					Name = 'AimAssistFOV',
					Parent = vape.gui,
					Visible = function()
						return AimAssist.Enabled and RangeCircle.Enabled and not vape.gui.ScaledGui.ClickGui.Visible
					end,
					Radius = function()
						return FOV.Value
					end,
					Colour = function()
						return Color3.fromHSV(CircleColor.Hue, CircleColor.Sat, CircleColor.Value)
					end,
					Thickness = function()
						return CircleThickness.Value
					end,
					Transparency = function()
						return CircleTransparency.Value
					end,
					Filled = function()
						return CircleFilled.Enabled
					end
				})
			end
		end,
    })
    CircleColor = RangeCircle:CreateColorSlider({
		Name = 'Circle Colour',
		Function = function() end,
		Darker = true,
    })
    CircleTransparency = RangeCircle:CreateSlider({
		Name = 'Transparency',
		Min = 0,
		Max = 1,
		Decimal = 10,
		Default = 0.5,
		Darker = true,
    })
    CircleFilled = RangeCircle:CreateToggle({
		Name = 'Circle Filled',
		Darker = true,
    })
    CircleThickness = RangeCircle:CreateSlider({
		Name = 'Circle thickness',
		Min = 1,
		Max = 8,
		Default = 1,
		Darker = true,
		Tooltip = 'Width of the ring in pixels'
    })
    RightClick = AimAssist:CreateToggle({
	Name = 'Require right click',
	Function = function()
		if AimAssist.Enabled then
			AimAssist:Toggle()
			AimAssist:Toggle()
		end
	end,
    })
    ShowTarget = AimAssist:CreateToggle({
	Name = 'Show target info',
    })
end)


--@aether-file Combat/AutoClicker.lua
run(function()
    local AutoClicker
    local Mode
    local CPS
    local RequireHold

    local hold = {Held = false, Began = 0, Ended = 0, Expire = 0, Sent = 0, Seen = 0, Eventless = false}

    local function wantedButton()
	return Mode.Value == 'RightClick' and Enum.UserInputType.MouseButton2 or Enum.UserInputType.MouseButton1
    end

    local function buttonDown()
	return inputService:IsMouseButtonPressed(wantedButton())
    end

    local function resetHold()
	hold.Began, hold.Ended, hold.Expire, hold.Sent, hold.Seen = 0, 0, 0, 0, 0
	hold.Eventless = false
	hold.Held = buttonDown()
    end

    local function isHeld()
	if hold.Eventless then
		return buttonDown()
	end
	return hold.Held
    end

    local function sendClick(send)
	local now = os.clock()
	if now >= hold.Expire then
		hold.Began, hold.Ended = 0, 0
	end
	if not hold.Eventless and hold.Sent >= 3 and hold.Seen == 0 then
		hold.Eventless = true
	end
	hold.Began += 1
	hold.Ended += 1
	hold.Sent += 1
	hold.Expire = now + 0.25
	send()
    end

    AutoClicker = vape.Categories.Combat:CreateModule({
	Name = 'AutoClicker',
	ExtraText = function() return CPS.ValueMin..'-'..CPS.ValueMax end,
	Function = function(callback)
		if callback then
			resetHold()
			AutoClicker:Clean(inputService.InputBegan:Connect(function(input)
				if input.UserInputType ~= wantedButton() then return end
				if hold.Began > 0 and os.clock() < hold.Expire then
					hold.Began -= 1
					hold.Seen += 1
					return
				end
				hold.Held = true
			end))
			AutoClicker:Clean(inputService.InputEnded:Connect(function(input)
				if input.UserInputType ~= wantedButton() then return end
				if hold.Ended > 0 and os.clock() < hold.Expire then
					hold.Ended -= 1
					hold.Seen += 1
					return
				end
				hold.Held = false
			end))
			AutoClicker:Clean(inputService.WindowFocusReleased:Connect(function()
				hold.Held = false
			end))

			repeat
				if Mode.Value == 'Tool' then
					local tool = getTool()
					if tool and inputService:IsMouseButtonPressed(0) then
						tool:Activate()
					end
				else
					local send = Mode.Value == 'Click' and mouse1click or mouse2click
					if send and (isrbxactive or iswindowactive)() then
						if canClick() and (not RequireHold.Enabled or isHeld()) then
							sendClick(send)
						end
					end
				end

				task.wait(1 / CPS.GetRandomValue())
			until not AutoClicker.Enabled
		end
	end,
	Tooltip = 'Clicks for you while you hold the mouse button',
    })
    Mode = AutoClicker:CreateDropdown({
	Name = 'Mode',
	List = { 'Tool', 'Click', 'RightClick' },
	Function = function()
		if RequireHold then
			resetHold()
		end
	end,
	Tooltip = 'Tool - uses held tools\nClick - left click\nRightClick - right click',
    })
    CPS = AutoClicker:CreateTwoSlider({
	Name = 'CPS',
	Min = 1,
	Max = 20,
	DefaultMin = 8,
	DefaultMax = 12,
    })
    RequireHold = AutoClicker:CreateToggle({
	Name = 'Require mouse down',
	Default = true,
	Function = function()
		if Mode then
			resetHold()
		end
	end,
	Tooltip = 'Only clicks while you hold that mouse button',
    })
end)


--@aether-file Combat/Reach.lua
run(function()
    local Reach
    local Targets
    local Mode
    local Value
    local Chance
    local Overlay = OverlapParams.new()
    Overlay.FilterType = Enum.RaycastFilterType.Include
    local modified = {}
    local rand = Random.new()

    local function restore()
	for part, saved in modified do
		pcall(function()
			part.Size = saved.Size
			part.Massless = saved.Massless
		end)
	end
	table.clear(modified)
    end

    Reach = vape.Categories.Combat:CreateModule({
	Name = 'Reach',
	ExtraText = function() return tostring(Value.Value) end,
	Function = function(callback)
		if callback then
			repeat
				local tool = getTool()
				tool = tool and tool:FindFirstChildWhichIsA('TouchTransmitter', true)
				if tool then
					if Mode.Value == 'TouchInterest' then
						if type(firetouchinterest) ~= 'function' then
							notif('Reach', 'Your executor has no firetouchinterest. Use Resize mode instead.', 6, 'warning')
							Reach:Toggle()
							return
						end
						if next(modified) then
							restore()
						end
						local entites = {}
						for _, v in entitylib.List do
							if v.Targetable then
								if not Targets.Players.Enabled and v.Player then
									continue
								end
								if not Targets.NPCs.Enabled and v.NPC then
									continue
								end
								table.insert(entites, v.Character)
							end
						end

						Overlay.FilterDescendantsInstances = entites
						local parts = workspace:GetPartBoundsInBox(
							tool.Parent.CFrame * CFrame.new(0, 0, Value.Value / 2),
							tool.Parent.Size + Vector3.new(0, 0, Value.Value),
							Overlay
						)

						for _, v in parts do
							if rand:NextNumber(0, 100) > Chance.Value then
								task.wait(0.2)
								break
							end

							firetouchinterest(tool.Parent, v, 1)
							firetouchinterest(tool.Parent, v, 0)
						end
					else
						local part = tool.Parent
						if not modified[part] then
							modified[part] = {Size = part.Size, Massless = part.Massless}
						end
						local size = modified[part].Size + Vector3.new(0, 0, Value.Value)
						if part.Size ~= size then
							part.Size = size
						end
						if not part.Massless then
							part.Massless = true
						end
					end
				end

				task.wait()
			until not Reach.Enabled
		else
			restore()
		end
	end,
	Tooltip = 'Extends tool attack reach',
    })
    Targets = Reach:CreateTargets({ Players = true })
    Mode = Reach:CreateDropdown({
	Name = 'Mode',
	List = { 'TouchInterest', 'Resize' },
	Function = function(val)
		Chance.Object.Visible = val == 'TouchInterest'
	end,
	Tooltip = 'How your weapon\'s reach is extended',
    })
    Value = Reach:CreateSlider({
	Name = 'Range',
	Min = 0,
	Max = 2,
	Decimal = 10,
	Suffix = function(val)
		return val == 1 and 'stud' or 'studs'
	end,
    })
    Chance = Reach:CreateSlider({
	Name = 'Chance',
	Min = 0,
	Max = 100,
	Default = 100,
	Suffix = '%',
    })
end)


--@aether-file Combat/SilentAim.lua
run(function()
    local SilentAim
    local Target
    local Mode
    local Method
    local MethodRay
    local IgnoredScripts
    local Range
    local HitChance
    local HeadshotChance
    local AutoFire
    local AutoFireShootDelay
    local AutoFireMode
    local AutoFirePosition
    local Wallbang
    local CircleColor
    local CircleTransparency
    local CircleFilled
    local CircleObject
    local Projectile
    local ProjectileSpeed
    local ProjectileGravity
    local RaycastWhitelist = RaycastParams.new()
    RaycastWhitelist.FilterType = Enum.RaycastFilterType.Include
    local ProjectileRaycast = RaycastParams.new()
    ProjectileRaycast.RespectCanCollide = true
    local fireoffset, rand, delayCheck = CFrame.identity, Random.new(), tick()
    local oldnamecall, oldray

    local function getTarget(origin, obj)
	if rand.NextNumber(rand, 0, 100) > (AutoFire.Enabled and 100 or HitChance.Value) then
		return
	end
	local targetPart = (rand.NextNumber(rand, 0, 100) < (AutoFire.Enabled and 100 or HeadshotChance.Value)) and 'Head'
		or 'RootPart'
	local ent = entitylib['Entity' .. Mode.Value]({
		Range = Range.Value,
		Wallcheck = Target.Walls.Enabled and (obj or true) or nil,
		Part = targetPart,
		Origin = origin,
		Players = Target.Players.Enabled,
		NPCs = Target.NPCs.Enabled,
	})

	if ent then
		targetinfo.Targets[ent] = tick() + 1
		if Projectile.Enabled then
			ProjectileRaycast.FilterDescendantsInstances = { gameCamera, ent.Character }
			ProjectileRaycast.CollisionGroup = ent[targetPart].CollisionGroup
		end
	end

	return ent, ent and ent[targetPart], origin
    end

    local Hooks = {
	FindPartOnRayWithIgnoreList = function(args)
		local ent, targetPart, origin = getTarget(args[1].Origin, { args[2] })
		if not ent then
			return
		end
		if Wallbang.Enabled then
			return {
				targetPart,
				targetPart.Position,
				targetPart.GetClosestPointOnSurface(targetPart, origin),
				targetPart.Material,
			}
		end
		args[1] = Ray.new(origin, CFrame.lookAt(origin, targetPart.Position).LookVector * args[1].Direction.Magnitude)
	end,
	Raycast = function(args)
		if MethodRay.Value ~= 'All' and args[3] and args[3].FilterType ~= Enum.RaycastFilterType[MethodRay.Value] then
			return
		end
		local ent, targetPart, origin = getTarget(args[1])
		if not ent then
			return
		end
		args[2] = CFrame.lookAt(origin, targetPart.Position).LookVector * args[2].Magnitude
		if Wallbang.Enabled then
			RaycastWhitelist.FilterDescendantsInstances = { targetPart }
			args[3] = RaycastWhitelist
		end
	end,
	ScreenPointToRay = function(args)
		local ent, targetPart, origin = getTarget(gameCamera.CFrame.Position)
		if not ent then
			return
		end
		local direction = CFrame.lookAt(origin, targetPart.Position)
		if Projectile.Enabled then
			local calc = prediction.SolveTrajectory(
				origin,
				ProjectileSpeed.Value,
				ProjectileGravity.Value,
				targetPart.Position,
				targetPart.AssemblyLinearVelocity,
				workspace.Gravity,
				ent.HipHeight,
				nil,
				ProjectileRaycast,
				nil,
				targetPart.Position,
				targetPart,
				nil,
				true
			)
			if not calc then
				return
			end
			direction = CFrame.lookAt(origin, calc)
		end
		return { Ray.new(origin + (args[3] and direction.LookVector * args[3] or Vector3.zero), direction.LookVector) }
	end,
	Ray = function(args)
		local ent, targetPart, origin = getTarget(args[1])
		if not ent then
			return
		end
		if Projectile.Enabled then
			local calc = prediction.SolveTrajectory(
				origin,
				ProjectileSpeed.Value,
				ProjectileGravity.Value,
				targetPart.Position,
				targetPart.AssemblyLinearVelocity,
				workspace.Gravity,
				ent.HipHeight,
				nil,
				ProjectileRaycast,
				nil,
				targetPart.Position,
				targetPart,
				nil,
				true
			)
			if not calc then
				return
			end
			args[2] = CFrame.lookAt(origin, calc).LookVector * args[2].Magnitude
		else
			args[2] = CFrame.lookAt(origin, targetPart.Position).LookVector * args[2].Magnitude
		end
	end,
    }
    Hooks.FindPartOnRayWithWhitelist = Hooks.FindPartOnRayWithIgnoreList
    Hooks.FindPartOnRay = Hooks.FindPartOnRayWithIgnoreList
    Hooks.ViewportPointToRay = Hooks.ScreenPointToRay

    SilentAim = vape.Categories.Combat:CreateModule({
	Name = 'SilentAim',
	Function = function(callback)
		if CircleObject then
			CircleObject.Visible = callback and Mode.Value == 'Mouse'
		end
		if callback then
			if Method.Value == 'Ray' then
				oldray = hookfunction(Ray.new, function(origin, direction)
					if checkcaller() then
						return oldray(origin, direction)
					end
					local calling = getcallingscript()

					if calling then
						local list = #IgnoredScripts.ListEnabled > 0 and IgnoredScripts.ListEnabled
							or { 'ControlScript', 'ControlModule' }
						if table.find(list, tostring(calling)) then
							return oldray(origin, direction)
						end
					end

					local args = { origin, direction }
					Hooks.Ray(args)
					return oldray(unpack(args))
				end)
			else
				oldnamecall = hookmetamethod(game, '__namecall', function(...)
					if getnamecallmethod() ~= Method.Value then
						return oldnamecall(...)
					end
					if checkcaller() then
						return oldnamecall(...)
					end

					local calling = getcallingscript()
					if calling then
						local list = #IgnoredScripts.ListEnabled > 0 and IgnoredScripts.ListEnabled
							or { 'ControlScript', 'ControlModule' }
						if table.find(list, tostring(calling)) then
							return oldnamecall(...)
						end
					end

					local self, args = ..., { select(2, ...) }
					local res = Hooks[Method.Value](args)
					if res then
						return unpack(res)
					end
					return oldnamecall(self, unpack(args))
				end)
			end

			repeat
				if CircleObject then
					CircleObject.Position = inputService:GetMouseLocation()
				end
				if AutoFire.Enabled then
					local origin = AutoFireMode.Value == 'Camera' and gameCamera.CFrame
						or entitylib.isAlive and entitylib.character.RootPart.CFrame
						or CFrame.identity
					local ent = entitylib['Entity' .. Mode.Value]({
						Range = Range.Value,
						Wallcheck = Target.Walls.Enabled or nil,
						Part = 'Head',
						Origin = (origin * fireoffset).Position,
						Players = Target.Players.Enabled,
						NPCs = Target.NPCs.Enabled,
					})

					if mouse1click and (isrbxactive or iswindowactive)() then
						if ent and canClick() then
							if delayCheck < tick() then
								if mouseClicked then
									mouse1release()
									delayCheck = tick() + AutoFireShootDelay.Value
								else
									mouse1press()
								end
								mouseClicked = not mouseClicked
							end
						else
							if mouseClicked then
								mouse1release()
							end
							mouseClicked = false
						end
					end
				end
				task.wait()
			until not SilentAim.Enabled
		else
			if oldnamecall then
				hookmetamethod(game, '__namecall', oldnamecall)
			end
			if oldray then
				hookfunction(Ray.new, oldray)
			end
			oldnamecall, oldray = nil, nil
		end
	end,
	ExtraText = function()
		return Method.Value:gsub('FindPartOnRay', '')
	end,
	Tooltip = 'Silently aims your shots at enemies',
    })
    Target = SilentAim:CreateTargets({ Players = true })
    Mode = SilentAim:CreateDropdown({
	Name = 'Mode',
	List = { 'Mouse', 'Position' },
	Function = function(val)
		if CircleObject then
			CircleObject.Visible = SilentAim.Enabled and val == 'Mouse'
		end
	end,
	Tooltip = 'Mouse - targets near your cursor\nPosition - targets near your character',
    })
    Method = SilentAim:CreateDropdown({
	Name = 'Method',
	List = {
		'FindPartOnRay',
		'FindPartOnRayWithIgnoreList',
		'FindPartOnRayWithWhitelist',
		'ScreenPointToRay',
		'ViewportPointToRay',
		'Raycast',
		'Ray',
	},
	Function = function(val)
		if SilentAim.Enabled then
			SilentAim:Toggle()
			SilentAim:Toggle()
		end
		MethodRay.Object.Visible = val == 'Raycast'
	end,
	Tooltip = 'Which raycast method the game uses',
    })
    MethodRay = SilentAim:CreateDropdown({
	Name = 'Raycast Type',
	List = { 'All', 'Exclude', 'Include' },
	Darker = true,
	Visible = false,
    })
    IgnoredScripts = SilentAim:CreateTextList({ Name = 'Ignored Scripts' })
    Range = SilentAim:CreateSlider({
	Name = 'Range',
	Min = 1,
	Max = 1000,
	Default = 150,
	Function = function(val)
		if CircleObject then
			CircleObject.Radius = val
		end
	end,
	Suffix = function(val)
		return val == 1 and 'stud' or 'studs'
	end,
    })
    HitChance = SilentAim:CreateSlider({
	Name = 'Hit Chance',
	Min = 0,
	Max = 100,
	Default = 85,
	Suffix = '%',
    })
    HeadshotChance = SilentAim:CreateSlider({
	Name = 'Headshot Chance',
	Min = 0,
	Max = 100,
	Default = 65,
	Suffix = '%',
    })
    AutoFire = SilentAim:CreateGroup({
	Name = 'AutoFire',
    })
    AutoFireShootDelay = AutoFire:CreateSlider({
	Name = 'Next Shot Delay',
	Min = 0,
	Max = 1,
	Decimal = 100,
	Darker = true,
	Suffix = function(val)
		return val == 1 and 'second' or 'seconds'
	end,
    })
    AutoFireMode = AutoFire:CreateDropdown({
	Name = 'Origin',
	List = { 'RootPart', 'Camera' },
	Darker = true,
	Tooltip = 'Where to check from before shooting',
    })
    AutoFirePosition = AutoFire:CreateTextBox({
	Name = 'Offset',
	Function = function()
		local suc, res = pcall(function()
			return CFrame.new(unpack(AutoFirePosition.Value:split(',')))
		end)
		if suc then
			fireoffset = res
		end
	end,
	Default = '0, 0, 0',
	Darker = true,
    })
    Wallbang = SilentAim:CreateToggle({ Name = 'Wallbang' })
    local RangeCircleGroup = SilentAim:CreateGroup({
	Name = 'Range Circle',
	Function = function(callback)
		if callback then
			CircleObject = Drawing.new('Circle')
			CircleObject.Filled = CircleFilled.Enabled
			CircleObject.Color = Color3.fromHSV(CircleColor.Hue, CircleColor.Sat, CircleColor.Value)
			CircleObject.Position = vape.gui.AbsoluteSize / 2
			CircleObject.Radius = Range.Value
			CircleObject.NumSides = 100
			CircleObject.Transparency = 1 - CircleTransparency.Value
			CircleObject.Visible = SilentAim.Enabled and Mode.Value == 'Mouse'
		else
			pcall(function()
				CircleObject.Visible = false
				CircleObject:Remove()
			end)
		end
	end,
    })
    CircleColor = RangeCircleGroup:CreateColorSlider({
	Name = 'Circle Colour',
	Function = function(hue, sat, val)
		if CircleObject then
			CircleObject.Color = Color3.fromHSV(hue, sat, val)
		end
	end,
	Darker = true,
    })
    CircleTransparency = RangeCircleGroup:CreateSlider({
	Name = 'Transparency',
	Min = 0,
	Max = 1,
	Decimal = 10,
	Default = 0.5,
	Function = function(val)
		if CircleObject then
			CircleObject.Transparency = 1 - val
		end
	end,
	Darker = true,
    })
    CircleFilled = RangeCircleGroup:CreateToggle({
	Name = 'Circle Filled',
	Function = function(callback)
		if CircleObject then
			CircleObject.Filled = callback
		end
	end,
	Darker = true,
    })
    Projectile = SilentAim:CreateGroup({
	Name = 'Projectile',
    })
    ProjectileSpeed = Projectile:CreateSlider({
	Name = 'Speed',
	Min = 1,
	Max = 1000,
	Default = 1000,
	Darker = true,
	Suffix = function(val)
		return val == 1 and 'stud' or 'studs'
	end,
    })
    ProjectileGravity = Projectile:CreateSlider({
	Name = 'Gravity',
	Min = 0,
	Max = 192.6,
	Default = 192.6,
	Darker = true,
    })
end)


--@aether-file Combat/TriggerBot.lua
run(function()
    local TriggerBot
    local Targets
    local ShootDelay
    local Distance
    local rayCheck, delayCheck = RaycastParams.new(), tick()

    local function getTriggerBotTarget()
	rayCheck.FilterDescendantsInstances = { lplr.Character, gameCamera }

	local ray = workspace:Raycast(gameCamera.CFrame.Position, gameCamera.CFrame.LookVector * Distance.Value, rayCheck)
	if ray and ray.Instance then
		for _, v in entitylib.List do
			if
				v.Targetable
				and v.Character
				and (Targets.Players.Enabled and v.Player or Targets.NPCs.Enabled and v.NPC)
			then
				if ray.Instance:IsDescendantOf(v.Character) then
					return entitylib.isVulnerable(v) and v
				end
			end
		end
	end
    end

    TriggerBot = vape.Categories.Combat:CreateModule({
	Name = 'TriggerBot',
	Function = function(callback)
		if callback then
			repeat
				if mouse1click and (isrbxactive or iswindowactive)() then
					if getTriggerBotTarget() and canClick() then
						if delayCheck < tick() then
							if mouseClicked then
								mouse1release()
								delayCheck = tick() + ShootDelay.Value
							else
								mouse1press()
							end
							mouseClicked = not mouseClicked
						end
					else
						if mouseClicked then
							mouse1release()
						end
						mouseClicked = false
					end
				end
				task.wait()
			until not TriggerBot.Enabled
		else
			if mouse1click and (isrbxactive or iswindowactive)() then
				if mouseClicked then
					mouse1release()
				end
			end
			mouseClicked = false
		end
	end,
	Tooltip = 'Attacks or fires when your cursor is on an enemy',
    })
    Targets = TriggerBot:CreateTargets({
	Players = true,
	NPCs = true,
    })
    ShootDelay = TriggerBot:CreateSlider({
	Name = 'Next Shot Delay',
	Min = 0,
	Max = 1,
	Decimal = 100,
	Suffix = function(val)
		return val == 1 and 'second' or 'seconds'
	end,
	Tooltip = 'Delay after shooting a target',
    })
    Distance = TriggerBot:CreateSlider({
	Name = 'Distance',
	Min = 0,
	Max = 1000,
	Default = 1000,
	Suffix = function(val)
		return val == 1 and 'stud' or 'studs'
	end,
    })
end)



--@aether-file Blatant/AntiVoid.lua
run(function()
    local AntiFall
    local Method
    local Mode
    local Material
    local Color
    local rayCheck = RaycastParams.new()
    local rayCheckF1, rayCheckF2, rayCheckF3 = false, false, false
    rayCheck.RespectCanCollide = true
    local part

    AntiFall = vape.Categories.Blatant:CreateModule({
	Name = 'AntiVoid',
	ExtraText = function() return Method.Value end,
	Function = function(callback)
		if callback then
			if Method.Value == 'Part' then
				local debounce = tick()
				part = Instance.new('Part')
				part.Size = Vector3.new(10000, 1, 10000)
				part.Transparency = 1 - Color.Opacity
				part.Material = Enum.Material[Material.Value]
				part.Color = Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
				part.CanCollide = Mode.Value == 'Collide'
				part.Anchored = true
				part.CanQuery = false
				part.Parent = workspace
				AntiFall:Clean(part)
				AntiFall:Clean(part.Touched:Connect(function(touchedpart)
					if touchedpart.Parent == lplr.Character and entitylib.isAlive and debounce < tick() then
						local root = entitylib.character.RootPart
						debounce = tick() + 0.1
						if Mode.Value == 'Velocity' then
							root.AssemblyLinearVelocity =
								Vector3.new(root.AssemblyLinearVelocity.X, 100, root.AssemblyLinearVelocity.Z)
						elseif Mode.Value == 'Impulse' then
							root:ApplyImpulse(
								Vector3.new(0, (100 - root.AssemblyLinearVelocity.Y), 0) * root.AssemblyMass
							)
						end
					end
				end))

				repeat
					if entitylib.isAlive then
						local root = entitylib.character.RootPart
						if rayCheckF1 ~= gameCamera or rayCheckF2 ~= lplr.Character or rayCheckF3 ~= part then
							rayCheckF1, rayCheckF2, rayCheckF3 = gameCamera, lplr.Character, part
							rayCheck.FilterDescendantsInstances = {gameCamera, lplr.Character, part}
						end
						rayCheck.CollisionGroup = root.CollisionGroup
						local ray = workspace:Raycast(root.Position, Vector3.new(0, -1000, 0), rayCheck)
						if ray then
							part.Position = ray.Position - Vector3.new(0, 15, 0)
						end
					end
					task.wait(0.1)
				until not AntiFall.Enabled
			else
				local lastpos
				AntiFall:Clean(runService.PreSimulation:Connect(function()
					if entitylib.isAlive then
						local root = entitylib.character.RootPart
						lastpos = entitylib.character.Humanoid.FloorMaterial ~= Enum.Material.Air and root.Position
							or lastpos
						if
							(root.Position.Y + (root.AssemblyLinearVelocity.Y * 0.016)) <= (workspace.FallenPartsDestroyHeight + 10)
						then
							lastpos = lastpos
								or Vector3.new(
									root.Position.X,
									(workspace.FallenPartsDestroyHeight + 20),
									root.Position.Z
								)
							root.CFrame += (lastpos - root.Position)
							root.AssemblyLinearVelocity *= Vector3.new(1, 0, 1)
						end
					end
				end))
			end
		end
	end,
	Tooltip = 'Prevents you from falling into the void',
    })
    Method = AntiFall:CreateDropdown({
	Name = 'Method',
	List = { 'Part', 'Classic' },
	Function = function(val)
		if Mode.Object then
			Mode.Object.Visible = val == 'Part'
			Material.Object.Visible = val == 'Part'
			Color.Object.Visible = val == 'Part'
		end
		if AntiFall.Enabled then
			AntiFall:Toggle()
			AntiFall:Toggle()
		end
	end,
	Tooltip = 'Part - a part stops your fall\nClassic - teleports you out of the void',
    })
    Mode = AntiFall:CreateDropdown({
	Name = 'Move Mode',
	List = { 'Impulse', 'Velocity', 'Collide' },
	Darker = true,
	Function = function(val)
		if part then
			part.CanCollide = val == 'Collide'
		end
	end,
	Tooltip = 'Velocity - launches you upward\nCollide - lets you walk on it',
    })
    local materials = { 'ForceField' }
    for _, v in Enum.Material:GetEnumItems() do
	if v.Name ~= 'ForceField' then
		table.insert(materials, v.Name)
	end
    end
    Material = AntiFall:CreateDropdown({
	Name = 'Material',
	List = materials,
	Darker = true,
	Function = function(val)
		if part then
			part.Material = Enum.Material[val]
		end
	end,
    })
    Color = AntiFall:CreateColorSlider({
	Name = 'Colour',
	DefaultOpacity = 0.5,
	Darker = true,
	Function = function(h, s, v, o)
		if part then
			part.Color = Color3.fromHSV(h, s, v)
			part.Transparency = 1 - o
		end
	end,
    })
end)


--@aether-file Blatant/AirWalk.lua
run(function()
    local AirWalk
    local platform = Instance.new('Part')
    platform.Name = 'AetherAirWalkGround'
    platform.Anchored = true
    platform.CanCollide = true
    platform.CanQuery = false
    platform.CanTouch = false
    platform.Transparency = 1
    platform.Size = Vector3.new(7, 0.3, 7)
    platform.CFrame = CFrame.new(0, -10000, 0)

    local rayCheck = RaycastParams.new()
    rayCheck.FilterType = Enum.RaycastFilterType.Exclude
    rayCheck.RespectCanCollide = true
    local lastGroundY
    local trackedCharacter
    local filterCharacter, filterCamera
    local function refreshFilter(root)
	local character, camera = lplr.Character, gameCamera
	if filterCharacter ~= character or filterCamera ~= camera then
		filterCharacter, filterCamera = character, camera
		rayCheck.FilterDescendantsInstances = {character, camera, platform}
	end
	local group = root.CollisionGroup
	if rayCheck.CollisionGroup ~= group then
		pcall(function() rayCheck.CollisionGroup = group end)
	end
    end

    local function clearance(character)
	return character.HipHeight
		or ((character.Humanoid and character.Humanoid.HipHeight or 2) + (character.RootPart.Size.Y * 0.5))
    end

    local function groundBelow(root)
	return workspace:Raycast(
		root.Position + Vector3.new(0, 0.75, 0),
		Vector3.new(0, -10000, 0),
		rayCheck
	)
    end

    AirWalk = vape.Categories.Blatant:CreateModule({
	Name = 'AirWalk',
	Function = function(callback)
		if callback then
			platform.CFrame = CFrame.new(0, -10000, 0)
			platform.Parent = workspace
			AirWalk:Clean(runService.PreSimulation:Connect(function()
				if not entitylib.isAlive then
					platform.CFrame = CFrame.new(0, -10000, 0)
					lastGroundY = nil
					trackedCharacter = nil
					return
				end

				local character = entitylib.character
				if trackedCharacter ~= character.Character then
					trackedCharacter = character.Character
					lastGroundY = nil
				end
				local root = character.RootPart
				refreshFilter(root)
				local ground = groundBelow(root)

				if ground and ground.Normal.Y > 0.15 then
					lastGroundY = ground.Position.Y
					platform.CFrame = CFrame.new(0, -10000, 0)
					return
				end

				if lastGroundY then
					platform.CFrame = CFrame.new(root.Position.X, lastGroundY - (platform.Size.Y * 0.5), root.Position.Z)
				else
					platform.CFrame = CFrame.new(0, -10000, 0)
				end
			end))
		else
			platform.Parent = nil
		end
	end,
	Tooltip = 'Lets you walk over the void at your last ground height',
    })

    local nextTrack = 0
    vape:Clean(runService.PreSimulation:Connect(function()
	if AirWalk.Enabled or not entitylib.isAlive then
		if not entitylib.isAlive then
			lastGroundY = nil
			trackedCharacter = nil
		end
		return
	end
	local now = os.clock()
	if now < nextTrack then return end
	nextTrack = now + 0.1
	local character = entitylib.character
	if trackedCharacter ~= character.Character then
		trackedCharacter = character.Character
		lastGroundY = nil
	end
	local root = character.RootPart
	refreshFilter(root)
	local ground = groundBelow(root)
	if ground and ground.Normal.Y > 0.15 then lastGroundY = ground.Position.Y end
    end))

    vape:Clean(function()
	platform:Destroy()
    end)
end)


--@aether-file Blatant/HighJump.lua
run(function()
    local HighJump
    local Mode
    local Value
    local AutoDisable
    local busy = false
    local nextJump = 0

    local function jump(fromGround)
	if busy or not entitylib.isAlive then return end
	local humanoid, root = entitylib.character.Humanoid, entitylib.character.RootPart
	if fromGround then
		if humanoid.FloorMaterial == Enum.Material.Air or tick() < nextJump then return end
		nextJump = tick() + 0.25
	end

	if Mode.Value == 'Velocity' then
		humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
		root.AssemblyLinearVelocity =
			Vector3.new(root.AssemblyLinearVelocity.X, Value.Value, root.AssemblyLinearVelocity.Z)
	elseif Mode.Value == 'Impulse' then
		humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
		task.delay(0, function()
			root:ApplyImpulse(Vector3.new(0, Value.Value - root.AssemblyLinearVelocity.Y, 0) * root.AssemblyMass)
		end)
	else
		busy = true
		local start = math.max(Value.Value - humanoid.JumpHeight, 0)
		if workspace.Gravity <= 0 then
			root.CFrame += Vector3.new(0, start, 0)
			start = 0
		end
		repeat
			if not root.Parent then break end
			root.CFrame += Vector3.new(0, start * 0.016, 0)
			start = start - (workspace.Gravity * 0.016)
			if Mode.Value == 'CFrame' then
				task.wait()
			end
		until start <= 0
		busy = false
	end
    end

    HighJump = vape.Categories.Blatant:CreateModule({
	Name = 'HighJump',
	Function = function(callback)
		if callback then
			if AutoDisable.Enabled then
				jump(false)
				HighJump:Toggle()
			else
				HighJump:Clean(runService.RenderStepped:Connect(function()
					if inputService:GetFocusedTextBox() then return end
					local held = inputService:IsKeyDown(Enum.KeyCode.Space) or inputService:IsKeyDown(Enum.KeyCode.ButtonA)
					if not held and inputService.TouchEnabled and entitylib.isAlive then
						held = entitylib.character.Humanoid.Jump
					end
					if held then
						jump(true)
					end
				end))
			end
		end
	end,
	ExtraText = function()
		return Mode.Value
	end,
	Tooltip = 'Lets you jump higher',
    })
    Mode = HighJump:CreateDropdown({
	Name = 'Mode',
	List = { 'Impulse', 'Velocity', 'CFrame', 'Instant' },
	Tooltip = 'How you are moved up',
    })
    Value = HighJump:CreateSlider({
	Name = 'Velocity',
	Min = 1,
	Max = 150,
	Default = 50,
	Suffix = function(val)
		return val == 1 and 'stud' or 'studs'
	end,
    })
    AutoDisable = HighJump:CreateToggle({
	Name = 'Auto Disable',
	Default = true,
    })
end)


--@aether-file Blatant/HitBoxes.lua
run(function()
    local HitBoxes
    local Targets
    local TargetPart
    local Expand
    local modified = setmetatable({}, {__mode = 'k'})
    local wanted = {}

    local function restore(part)
	local saved = modified[part]
	if not saved then return end
	modified[part] = nil
	pcall(function()
		part.Size = saved[1]
		part.Massless = saved[2]
	end)
    end

    HitBoxes = vape.Categories.Blatant:CreateModule({
	Name = 'HitBoxes',
	ExtraText = function() return tostring(Expand.Value) end,
	Function = function(callback)
		if callback then
			repeat
				table.clear(wanted)
				local expand = Vector3.new(Expand.Value, Expand.Value, Expand.Value)
				for _, v in entitylib.List do
					if v.Targetable then
						if not Targets.Players.Enabled and v.Player then
							continue
						end
						if not Targets.NPCs.Enabled and v.NPC then
							continue
						end
						local part = v[TargetPart.Value]
						if part and part.Parent then
							if not modified[part] then
								modified[part] = {part.Size, part.Massless}
							end
							wanted[part] = true
							local size = modified[part][1] + expand
							if part.Size ~= size then
								part.Size = size
							end
							if not part.Massless then
								part.Massless = true
							end
						end
					end
				end
				for part in modified do
					if not wanted[part] then
						restore(part)
					end
				end
				task.wait()
			until not HitBoxes.Enabled
		else
			for part in modified do
				restore(part)
			end
			table.clear(modified)
			table.clear(wanted)
		end
	end,
	Tooltip = 'Expands entities hitboxes',
    })
    Targets = HitBoxes:CreateTargets({ Players = true })
    TargetPart = HitBoxes:CreateDropdown({
	Name = 'Part',
	List = { 'RootPart', 'Head' },
    })
    Expand = HitBoxes:CreateSlider({
	Name = 'Expand amount',
	Min = 0,
	Max = 2,
	Decimal = 10,
	Suffix = function(val)
		return val == 1 and 'stud' or 'studs'
	end,
    })
end)


--@aether-file Blatant/InfiniteJump.lua
run(function()
    local InfiniteJump
    local Mode
    local MaxJumps
    local TP
    local rayCheck = RaycastParams.new()
    local rayCheckF1, rayCheckF2 = false, false
    rayCheck.RespectCanCollide = true
    local jumps = 0
    local lastJump = 0
    local JUMP_DEBOUNCE = 0.09
    local groundTick, tpTick, tpToggle, oldy = tick(), tick(), true, nil

    local function isGrounded()
        local humanoid = entitylib.isAlive and entitylib.character and entitylib.character.Humanoid
        return humanoid ~= nil and humanoid.FloorMaterial ~= Enum.Material.Air
    end

    local function tpDownStep()
        local character = entitylib.character
        local root = character and character.RootPart
        if not root or not root.Parent then return end
        if isnetworkowner and not isnetworkowner(root) then return end

        if rayCheckF1 ~= lplr.Character or rayCheckF2 ~= gameCamera then
            rayCheckF1, rayCheckF2 = lplr.Character, gameCamera
            rayCheck.FilterDescendantsInstances = {lplr.Character, gameCamera}
        end
        rayCheck.CollisionGroup = root.CollisionGroup

        if tpToggle then
            if workspace:Raycast(root.Position, Vector3.new(0, -4.5, 0), rayCheck) then
                groundTick = tick()
            end
            if oldy or vape.FloatExempt or (tick() - groundTick) <= 2 then return end
            local ray = workspace:Raycast(root.Position, Vector3.new(0, -1000, 0), rayCheck)
            if not ray then return end
            tpToggle = false
            oldy = root.Position.Y
            tpTick = tick() + 0.11
            root.CFrame = CFrame.lookAlong(
                Vector3.new(root.Position.X, ray.Position.Y + (character.HipHeight or 3), root.Position.Z),
                root.CFrame.LookVector
            )
        elseif oldy then
            if tpTick < tick() then
                root.CFrame = CFrame.lookAlong(Vector3.new(root.Position.X, oldy, root.Position.Z), root.CFrame.LookVector)
                tpToggle = true
                oldy = nil
                groundTick = tick()
            else
                local velocity = root.AssemblyLinearVelocity
                root.AssemblyLinearVelocity = Vector3.new(velocity.X, 0, velocity.Z)
            end
        end
    end

    local requestAt, kickAt = 0, nil
    local touches = {}

    local function isJumpButton(input)
        local gui = lplr:FindFirstChildOfClass('PlayerGui')
        if not gui then return false end
        local ok, list = pcall(gui.GetGuiObjectsAtPosition, gui, input.Position.X, input.Position.Y)
        for _, obj in ok and list or {} do
            if vape.gui and obj:IsDescendantOf(vape.gui) then continue end
            local at = obj
            for _ = 1, 3 do
                if not at or at == gui then break end
                if at.Name:lower():find('jump') then return true end
                at = at.Parent
            end
        end
        return false
    end

    local function jumpHeld()
        if inputService:GetFocusedTextBox() then return false end
        if inputService:IsKeyDown(Enum.KeyCode.Space) or inputService:IsGamepadButtonDown(Enum.UserInputType.Gamepad1, Enum.KeyCode.ButtonA) then
            return true
        end
        if next(touches) or tick() - requestAt < 0.12 then return true end
        local humanoid = entitylib.character and entitylib.character.Humanoid
        return humanoid ~= nil and humanoid.Jump == true
    end

    local function jumpVelocity(humanoid)
        if humanoid.UseJumpPower then
            return humanoid.JumpPower
        end
        return math.sqrt(2 * workspace.Gravity * humanoid.JumpHeight)
    end

    InfiniteJump = vape.Categories.Blatant:CreateModule({
	Name = 'InfiniteJump',
	Tooltip = 'Lets you jump again in mid-air',
	Function = function(callback: boolean)
		if callback then
			jumps = 0
			lastJump = 0
			requestAt, kickAt = 0, nil
			table.clear(touches)
			groundTick, tpTick, tpToggle, oldy = tick(), tick(), true, nil

			InfiniteJump:Clean(runService.PreSimulation:Connect(function()
				if not entitylib.isAlive then return end
				if isGrounded() then jumps = 0 end
				if TP.Enabled then tpDownStep() end
				if Mode.Value == 'Hold' and not isGrounded() and jumpHeld() then
					local character = entitylib.character
					local humanoid, root = character.Humanoid, character.RootPart
					if humanoid and root then
						local speed = jumpVelocity(humanoid)
						local vy = root.AssemblyLinearVelocity.Y
						if kickAt and vy >= speed * 0.5 then
							kickAt = nil
						elseif kickAt and tick() - kickAt > 0.05 then
							local v = root.AssemblyLinearVelocity
							root.AssemblyLinearVelocity = Vector3.new(v.X, speed, v.Z)
							kickAt = nil
						elseif not kickAt and vy < speed * 0.95 and humanoid:GetState() ~= Enum.HumanoidStateType.Jumping then
							humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
							kickAt = tick()
						end
					end
				else
					kickAt = nil
				end
			end))

			InfiniteJump:Clean(inputService.InputBegan:Connect(function(input)
				if input.UserInputType == Enum.UserInputType.Touch and isJumpButton(input) then
					touches[input] = true
				end
			end))
			InfiniteJump:Clean(inputService.InputEnded:Connect(function(input)
				touches[input] = nil
			end))
			InfiniteJump:Clean(inputService.TouchEnded:Connect(function(input)
				touches[input] = nil
			end))

			InfiniteJump:Clean(inputService.JumpRequest:Connect(function()
				requestAt = tick()
				if not entitylib.isAlive then return end
				local character = entitylib.character
				local humanoid, root = character.Humanoid, character.RootPart
				if not humanoid or not root then return end

				if isGrounded() then
					jumps = 1
					lastJump = tick()
					return
				end

				if tick() - lastJump < JUMP_DEBOUNCE then return end
				if Mode.Value == 'Hold' then return end
				if jumps >= MaxJumps.Value then return end
				jumps += 1
				lastJump = tick()
				humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
			end))
		end
	end,
	ExtraText = function()
		if TP.Enabled then return 'TP Down' end
		if Mode.Value == 'Jump' then return jumps .. '/' .. tostring(MaxJumps.Value) end
		return Mode.Value
	end,
    })
    Mode = InfiniteJump:CreateDropdown({
	Name = 'Mode',
	List = { 'Jump', 'Hold' },
	Default = 'Hold',
	Function = function(value)
		if MaxJumps and MaxJumps.Object then
			MaxJumps.Object.Visible = value == 'Jump'
		end
	end,
	Tooltip = 'Jump - a set number of air jumps\nHold - rise while you hold jump',
    })
    MaxJumps = InfiniteJump:CreateSlider({
	Name = 'Max jumps',
	Min = 1,
	Max = 20,
	Default = 2,
	Tooltip = 'Air jumps you get before landing again',
	Visible = Mode.Value == 'Jump',
    })
    TP = InfiniteJump:CreateToggle({
	Name = 'TP Down',
	Tooltip = 'Touches the ground when you have been in the air too long',
    })
end)


--@aether-file Blatant/Killaura.lua
run(function()
    local Killaura
    local Targets
    local CPS
    local SwingRange
    local AttackRange
    local AngleSlider
    local Max
    local Mouse
    local Lunge
    local BoxSwingColor
    local BoxAttackColor
    local ParticleTexture
    local ParticleColor1
    local ParticleColor2
    local ParticleSize
    local Face
    local Overlay = OverlapParams.new()
    Overlay.FilterType = Enum.RaycastFilterType.Include
    local Particles, Boxes, AttackDelay = {}, {}, tick()
	local customSwing = game.PlaceId == 132768098780837
	local function getCustomSwingEvent()
		local events = customSwing and replicatedStorage:FindFirstChild('GameEvents')
		local combat = events and events:FindFirstChild('CombatRemotes')
		return combat and combat:FindFirstChild('Combat_SwingStarted')
	end
	local function customAttack(target, tool)
		local events = replicatedStorage:FindFirstChild('GameEvents')
		local combat = events and events:FindFirstChild('CombatRemotes')
		local remote = combat and (combat:FindFirstChild('Combat_AttemptHit') or combat:FindFirstChild('Combat_Hit'))
		if remote then
			remote:FireServer({
				target = target.Character,
				targetCharacter = target.Character,
				weapon = tool,
				hitPosition = target.RootPart.Position
			})
		end
	end

    local function getAttackData()
	if Mouse.Enabled then
		if not inputService:IsMouseButtonPressed(0) then
			return false
		end
	end

	if customSwing then
		local customSwingEvent = getCustomSwingEvent()
		local equipped = getTool()
		return customSwingEvent, {GripUp = Vector3.yAxis, Tool = equipped, Activate = function()
			if customSwingEvent and equipped then customSwingEvent:FireServer(equipped.Name) end
		end}
	end
	local tool = getTool()
	return tool and tool:FindFirstChildWhichIsA('TouchTransmitter', true) or nil, tool
    end

    Killaura = vape.Categories.Blatant:CreateModule({
	Name = 'Killaura',
	ExtraText = function() return tostring(AttackRange.Value) end,
	Function = function(callback)
		if callback then
			repeat
				local interest, tool = getAttackData()
				local attacked = {}
				if interest then
					local plrs = entitylib.AllPosition({
						Range = SwingRange.Value,
						Wallcheck = Targets.Walls.Enabled or nil,
						Part = 'RootPart',
						Players = Targets.Players.Enabled,
						Priority = Targets.Priority and Targets.Priority.Value,
						NPCs = Targets.NPCs.Enabled,
						Limit = Max.Value,
					})

					if #plrs > 0 then
						local selfpos = entitylib.character.RootPart.Position
						local localfacing = entitylib.character.RootPart.CFrame.LookVector * Vector3.new(1, 0, 1)

						for _, v in plrs do
							local delta = (v.RootPart.Position - selfpos)
							local angle = math.acos(localfacing:Dot((delta * Vector3.new(1, 0, 1)).Unit))
							if angle > (math.rad(AngleSlider.Value) / 2) then
								continue
							end

							table.insert(attacked, {
								Entity = v,
								Check = delta.Magnitude > AttackRange.Value and BoxSwingColor or BoxAttackColor,
							})
							targetinfo.Targets[v] = tick() + 1
							if #attacked == 1 and targetinfo.Focus then
								targetinfo.Focus[v] = tick() + 1
							end

							if AttackDelay < tick() then
								AttackDelay = tick() + (1 / CPS.GetRandomValue())
								tool:Activate()
							end

							if Lunge.Enabled and tool.GripUp.X == 0 then
								break
							end
							if delta.Magnitude > AttackRange.Value then
								continue
							end

							if customSwing then
								customAttack(v, tool.Tool)
								continue
							end
							Overlay.FilterDescendantsInstances = { v.Character }
							for _, part in
								workspace:GetPartBoundsInBox(v.RootPart.CFrame, Vector3.new(4, 4, 4), Overlay)
							do
								firetouchinterest(interest.Parent, part, 1)
								firetouchinterest(interest.Parent, part, 0)
							end
						end
					end
				end

				for i, v in Boxes do
					v.Adornee = attacked[i] and attacked[i].Entity.RootPart or nil
					if v.Adornee then
						v.Color3 = Color3.fromHSV(attacked[i].Check.Hue, attacked[i].Check.Sat, attacked[i].Check.Value)
						v.Transparency = 1 - attacked[i].Check.Opacity
					end
				end

				for i, v in Particles do
					v.Position = attacked[i] and attacked[i].Entity.RootPart.Position or Vector3.new(9e9, 9e9, 9e9)
					v.Parent = attacked[i] and gameCamera or nil
				end

				if Face.Enabled and attacked[1] then
					local vec = attacked[1].Entity.RootPart.Position * Vector3.new(1, 0, 1)
					entitylib.character.RootPart.CFrame = CFrame.lookAt(
						entitylib.character.RootPart.Position,
						Vector3.new(vec.X, entitylib.character.RootPart.Position.Y + 0.01, vec.Z)
					)
				end

				task.wait()
			until not Killaura.Enabled
		else
			for _, v in Boxes do
				v.Adornee = nil
			end
			for _, v in Particles do
				v.Parent = nil
			end
		end
	end,
	Tooltip = 'Attacks players around you without aiming',
    })
    Targets = Killaura:CreateTargets({ Players = true })
    CPS = Killaura:CreateTwoSlider({
	Name = 'Attacks per Second',
	Min = 1,
	Max = 20,
	DefaultMin = 12,
	DefaultMax = 12,
    })
    SwingRange = Killaura:CreateSlider({
	Name = 'Swing range',
	Min = 1,
	Max = 30,
	Default = 18,
	Suffix = function(val)
		return val == 1 and 'stud' or 'studs'
	end,
    })
    AttackRange = Killaura:CreateSlider({
	Name = 'Attack range',
	Min = 1,
	Max = 30,
	Default = 18,
	Suffix = function(val)
		return val == 1 and 'stud' or 'studs'
	end,
    })
    AngleSlider = Killaura:CreateSlider({
	Name = 'Max angle',
	Min = 1,
	Max = 360,
	Default = 90,
    })
    Max = Killaura:CreateSlider({
	Name = 'Max targets',
	Min = 1,
	Max = 10,
	Default = 10,
    })
    Mouse = Killaura:CreateToggle({ Name = 'Require mouse down' })
    Lunge = Killaura:CreateToggle({ Name = 'Sword lunge only' })
    local ShowTargetGroup = Killaura:CreateGroup({
	Name = 'Show target',
	Function = function(callback)
		if callback then
			for i = 1, 10 do
				local box = Instance.new('BoxHandleAdornment')
				box.Adornee = nil
				box.AlwaysOnTop = true
				box.Size = Vector3.new(3, 5, 3)
				box.CFrame = CFrame.new(0, -0.5, 0)
				box.ZIndex = 0
				box.Parent = vape.gui
				Boxes[i] = box
			end
		else
			for _, v in Boxes do
				v:Destroy()
			end
			table.clear(Boxes)
		end
	end,
    })
    BoxSwingColor = ShowTargetGroup:CreateColorSlider({
	Name = 'Target Colour',
	Darker = true,
	DefaultOpacity = 0.5,
    })
    BoxAttackColor = ShowTargetGroup:CreateColorSlider({
	Name = 'Attack Colour',
	Darker = true,
	DefaultOpacity = 0.5,
    })
    local TargetParticlesGroup = Killaura:CreateGroup({
	Name = 'Target particles',
	Function = function(callback)
		if callback then
			for i = 1, 10 do
				local part = Instance.new('Part')
				part.Size = Vector3.new(2, 4, 2)
				part.Anchored = true
				part.CanCollide = false
				part.Transparency = 1
				part.CanQuery = false
				part.Parent = Killaura.Enabled and gameCamera or nil
				local particles = Instance.new('ParticleEmitter')
				particles.Brightness = 1.5
				particles.Size = NumberSequence.new(ParticleSize.Value)
				particles.Shape = Enum.ParticleEmitterShape.Sphere
				particles.Texture = ParticleTexture.Value
				particles.Transparency = NumberSequence.new(0)
				particles.Lifetime = NumberRange.new(0.4)
				particles.Speed = NumberRange.new(16)
				particles.Rate = 128
				particles.Drag = 16
				particles.ShapePartial = 1
				particles.Color = ColorSequence.new({
					ColorSequenceKeypoint.new(
						0,
						Color3.fromHSV(ParticleColor1.Hue, ParticleColor1.Sat, ParticleColor1.Value)
					),
					ColorSequenceKeypoint.new(
						1,
						Color3.fromHSV(ParticleColor2.Hue, ParticleColor2.Sat, ParticleColor2.Value)
					),
				})
				particles.Parent = part
				Particles[i] = part
			end
		else
			for _, v in Particles do
				v:Destroy()
			end
			table.clear(Particles)
		end
	end,
    })
    ParticleTexture = TargetParticlesGroup:CreateTextBox({
	Name = 'Texture',
	Default = 'rbxassetid://14736249347',
	Function = function()
		for _, v in Particles do
			v.ParticleEmitter.Texture = ParticleTexture.Value
		end
	end,
	Darker = true,
    })
    ParticleColor1 = TargetParticlesGroup:CreateColorSlider({
	Name = 'Colour Begin',
	Function = function(hue, sat, val)
		for _, v in Particles do
			v.ParticleEmitter.Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromHSV(hue, sat, val)),
				ColorSequenceKeypoint.new(
					1,
					Color3.fromHSV(ParticleColor2.Hue, ParticleColor2.Sat, ParticleColor2.Value)
				),
			})
		end
	end,
	Darker = true,
    })
    ParticleColor2 = TargetParticlesGroup:CreateColorSlider({
	Name = 'Colour End',
	Function = function(hue, sat, val)
		for _, v in Particles do
			v.ParticleEmitter.Color = ColorSequence.new({
				ColorSequenceKeypoint.new(
					0,
					Color3.fromHSV(ParticleColor1.Hue, ParticleColor1.Sat, ParticleColor1.Value)
				),
				ColorSequenceKeypoint.new(1, Color3.fromHSV(hue, sat, val)),
			})
		end
	end,
	Darker = true,
    })
    ParticleSize = TargetParticlesGroup:CreateSlider({
	Name = 'Size',
	Min = 0,
	Max = 1,
	Default = 0.2,
	Decimal = 100,
	Function = function(val)
		for _, v in Particles do
			v.ParticleEmitter.Size = NumberSequence.new(val)
		end
	end,
	Darker = true,
    })
    Face = Killaura:CreateToggle({ Name = 'Face target' })
end)


--@aether-file Blatant/NoFallDamage.lua
run(function()
    local NoFallDamage
    local Mode
    local hook
    local spoofFalling = false
    local rayCheck = RaycastParams.new()
    rayCheck.FilterType = Enum.RaycastFilterType.Exclude
    rayCheck.RespectCanCollide = true

    local function removeHook()
	spoofFalling = false
	if hook then
		pcall(raknet.remove_send_hook, hook)
		hook = nil
	end
    end

    local function installHook()
	if hook then return true end
	if not rakNetCheck('NoFallDamage') then return false end
	hook = function(packet)
		if not spoofFalling then return end
		pcall(function()
			local data = packet.AsBuffer
			local packetId = packet.AsArray and packet.AsArray[1]
			if not packetId and data and buffer.len(data) > 0 then packetId = buffer.readu8(data, 0) end
			if packetId == 0x1b and data and buffer.len(data) >= 26 then
				buffer.writeu8(data, 25, Enum.HumanoidStateType.Landed.Value + 32)
				packet:SetData(data)
			end
		end)
	end
	raknet.add_send_hook(hook)
	return true
    end

    local function standClearance(character)
	return character.HipHeight
		or ((character.Humanoid and character.Humanoid.HipHeight or 2) + (character.RootPart.Size.Y * 0.5))
    end

    local function groundBelow(character, distance)
	local root = character.RootPart
	rayCheck.FilterDescendantsInstances = {character.Character, gameCamera}
	pcall(function() rayCheck.CollisionGroup = root.CollisionGroup end)
	local result = workspace:Raycast(root.Position, Vector3.new(0, -distance, 0), rayCheck)
	return result and result.Normal.Y > 0.15 and result or nil
    end

    NoFallDamage = vape.Categories.Blatant:CreateModule({
	Name = 'NoFallDamage',
	Function = function(callback)
		if callback then
			if Mode.Value == 'State' and not installHook() then
				NoFallDamage:Toggle()
				return
			end

			NoFallDamage:Clean(runService.PostSimulation:Connect(function()
				if not entitylib.isAlive then
					spoofFalling = false
					return
				end

				local character = entitylib.character
				local root, humanoid = character.RootPart, character.Humanoid
				local velocity = root.AssemblyLinearVelocity
				local falling = humanoid.FloorMaterial == Enum.Material.Air and velocity.Y < -1
				spoofFalling = Mode.Value == 'State' and falling
				if not falling or Mode.Value == 'State' or velocity.Y > -20 then return end

				local ground = groundBelow(character, 2000)
				if not ground then return end
				local floorY = ground.Position.Y + standClearance(character)
				local remaining = root.Position.Y - floorY
				if remaining <= 1 then return end

				if Mode.Value == 'TP' and velocity.Y <= -55 then
					character.Character:PivotTo(root.CFrame - Vector3.new(0, remaining, 0))
					root.AssemblyLinearVelocity = Vector3.new(velocity.X, 0, velocity.Z)
					humanoid:ChangeState(Enum.HumanoidStateType.Landed)
				elseif Mode.Value == 'Velocity' and velocity.Y <= -45 then
					local impactTime = remaining / math.max(math.abs(velocity.Y), 1)
					if remaining <= 8 or impactTime <= 0.2 then
						root.AssemblyLinearVelocity = Vector3.new(velocity.X, math.max(velocity.Y, -18), velocity.Z)
					end
				end
			end))
		else
			removeHook()
		end
	end,
	ExtraText = function() return Mode.Value end,
	Tooltip = 'Prevents fall damage',
    })
    Mode = NoFallDamage:CreateDropdown({
	Name = 'Mode',
	List = {'TP', 'Velocity', 'State'},
	Default = 'TP',
	Function = function()
		if NoFallDamage.Enabled then
			NoFallDamage:Toggle()
			NoFallDamage:Toggle()
		end
	end,
    })
    vape:Clean(removeHook)
end)


--@aether-file Blatant/Step.lua
run(function()
    local Step
    local Mode
    local StepHeight
	local ExtraHeight
    local activeTween
    local busy = false
    local nextStep = 0

    local rayCheck = RaycastParams.new()
    rayCheck.FilterType = Enum.RaycastFilterType.Exclude
    rayCheck.RespectCanCollide = true
    local overlapCheck = OverlapParams.new()
    overlapCheck.FilterType = Enum.RaycastFilterType.Exclude
    overlapCheck.RespectCanCollide = true

    local function clearance(character)
	return character.HipHeight
		or ((character.Humanoid and character.Humanoid.HipHeight or 2) + (character.RootPart.Size.Y * 0.5))
    end

    local function findStep(character)
	local root, humanoid = character.RootPart, character.Humanoid
	local direction = humanoid.MoveDirection * Vector3.new(1, 0, 1)
	if direction.Magnitude < 0.05 or humanoid.FloorMaterial == Enum.Material.Air then return nil end
	direction = direction.Unit

	rayCheck.FilterDescendantsInstances = {character.Character, gameCamera}
	pcall(function() rayCheck.CollisionGroup = root.CollisionGroup end)
	local standHeight = clearance(character)
	local ground = workspace:Raycast(
		root.Position + Vector3.new(0, 0.5, 0),
		Vector3.new(0, -(standHeight + 3), 0),
		rayCheck
	)
	if not ground or ground.Normal.Y <= 0.15 then return nil end

	local castHeight = math.max(root.Size.Y, 2)
	local wallOrigin = root.Position - Vector3.new(0, math.max(standHeight - (castHeight * 0.5), 0), 0)
	local wall = workspace:Blockcast(
		CFrame.new(wallOrigin),
		Vector3.new(math.max(root.Size.X * 0.8, 1.4), castHeight, math.max(root.Size.Z * 0.8, 1.4)),
		direction * 2.75,
		rayCheck
	)
	if not wall or math.abs(wall.Normal.Y) > 0.25 then return nil end

	local wallNormal = wall.Normal * Vector3.new(1, 0, 1)
	if wallNormal.Magnitude < 0.1 then return nil end
	wallNormal = wallNormal.Unit
	local sample = wall.Position - (wallNormal * 0.75)
	local top = workspace:Raycast(
		Vector3.new(sample.X, ground.Position.Y + StepHeight.Value + 3, sample.Z),
		Vector3.new(0, -(StepHeight.Value + 4), 0),
		rayCheck
	)
	if not top or top.Normal.Y <= 0.15 then return nil end

	local height = top.Position.Y - ground.Position.Y
	if height <= 0.1 or height > StepHeight.Value + 0.05 then return nil end
	local landing = wall.Position - (wallNormal * (math.max(root.Size.X, root.Size.Z) * 0.55 + 0.65))
	local target = Vector3.new(landing.X, top.Position.Y + standHeight, landing.Z)

	overlapCheck.FilterDescendantsInstances = {character.Character, top.Instance}
	pcall(function() overlapCheck.CollisionGroup = root.CollisionGroup end)
	local occupied = workspace:GetPartBoundsInBox(
		CFrame.new(target),
		Vector3.new(math.max(root.Size.X * 0.85, 1.5), math.max(root.Size.Y * 0.9, 1.8), math.max(root.Size.Z * 0.85, 1.5)),
		overlapCheck
	)
	for _, part in ipairs(occupied) do
		if part.CanCollide then return nil end
	end
	return target, height
    end

    local function clearMotion()
	busy = false
	if activeTween then
		activeTween:Cancel()
		activeTween = nil
	end
    end

	local function jumpVelocity(height)
		return math.sqrt(2 * workspace.Gravity * math.max(height, 0.1))
	end

    Step = vape.Categories.Blatant:CreateModule({
	Name = 'Step',
	Function = function(callback)
		if callback then
			nextStep = 0
			Step:Clean(clearMotion)
			Step:Clean(runService.PreSimulation:Connect(function()
				if busy or tick() < nextStep or not entitylib.isAlive then return end
				local character = entitylib.character
				local target, height = findStep(character)
				if not target then return end

				local root, humanoid = character.RootPart, character.Humanoid
				local rotation = root.CFrame.Rotation
				nextStep = tick() + 0.2
				if Mode.Value == 'TP' then
					character.Character:PivotTo(CFrame.new(target) * rotation)
					local velocity = root.AssemblyLinearVelocity
					root.AssemblyLinearVelocity = Vector3.new(velocity.X, math.max(velocity.Y, jumpVelocity(ExtraHeight.Value)), velocity.Z)
				elseif Mode.Value == 'Glide' then
					busy = true
					activeTween = tweenService:Create(
						root,
						TweenInfo.new(math.clamp(height / 18, 0.12, 0.45), Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
						{CFrame = CFrame.new(target) * rotation}
					)
					activeTween.Completed:Once(function()
						activeTween = nil
						busy = false
					end)
					activeTween:Play()
				else
					busy = true
					humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
					humanoid.Jump = true
					local velocity = root.AssemblyLinearVelocity
					root.AssemblyLinearVelocity = Vector3.new(velocity.X, jumpVelocity(height + ExtraHeight.Value), velocity.Z)
					task.delay(0.25, function() busy = false end)
				end
			end))
		else
			clearMotion()
		end
	end,
	ExtraText = function() return Mode.Value end,
	Tooltip = 'Steps up walls within the set height',
    })
    Mode = Step:CreateDropdown({
	Name = 'Mode',
	List = {'TP', 'Glide', 'Jump'},
	Default = 'TP',
	Function = function(value)
		if ExtraHeight and ExtraHeight.Object then ExtraHeight.Object.Visible = value ~= 'Glide' end
	end,
    })
    StepHeight = Step:CreateSlider({
	Name = 'Step height',
	Min = 1,
	Max = 50,
	Default = 20,
	Suffix = function(value) return value == 1 and 'stud' or 'studs' end,
    })
    ExtraHeight = Step:CreateSlider({
	Name = 'Extra height',
	Min = 0,
	Max = 15,
	Default = 5,
	Darker = true,
	Visible = function() return Mode and Mode.Value ~= 'Glide' end,
	Suffix = function(value) return value == 1 and 'stud' or 'studs' end,
	Tooltip = 'Extra height to clear above the wall',
    })
end)


--@aether-file Blatant/LongJump.lua
run(function()
    local Mode
    local Value
    local AutoDisable

    LongJump = vape.Categories.Blatant:CreateModule({
	Name = 'LongJump',
	Function = function(callback)
		if callback then
			local exempt = tick() + 0.1
			LongJump:Clean(runService.PreSimulation:Connect(function(dt)
				if entitylib.isAlive then
					if entitylib.character.Humanoid.FloorMaterial ~= Enum.Material.Air then
						if exempt < tick() and AutoDisable.Enabled then
							if LongJump.Enabled then
								LongJump:Toggle()
							end
						else
							entitylib.character.Humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
						end
					end

					local root = entitylib.character.RootPart
					local dir = entitylib.character.Humanoid.MoveDirection * Value.Value
					if Mode.Value == 'Velocity' then
						root.AssemblyLinearVelocity = dir + Vector3.new(0, root.AssemblyLinearVelocity.Y, 0)
					elseif Mode.Value == 'Impulse' then
						local diff = (dir - root.AssemblyLinearVelocity) * Vector3.new(1, 0, 1)
						if diff.Magnitude > (dir == Vector3.zero and 10 or 2) then
							root:ApplyImpulse(diff * root.AssemblyMass)
						end
					else
						root.CFrame += dir * dt
					end
				end
			end))
		end
	end,
	ExtraText = function()
		return Mode.Value
	end,
	Tooltip = 'Lets you jump farther',
    })
    Mode = LongJump:CreateDropdown({
	Name = 'Mode',
	List = { 'Velocity', 'Impulse', 'CFrame' },
	Tooltip = 'How you are moved',
    })
    Value = LongJump:CreateSlider({
	Name = 'Speed',
	Min = 1,
	Max = 150,
	Default = 50,
	Suffix = function(val)
		return val == 1 and 'stud' or 'studs'
	end,
    })
    AutoDisable = LongJump:CreateToggle({
	Name = 'Auto Disable',
	Default = true,
    })
end)


--@aether-file Blatant/Glide.lua
run(function()
	local Glide
	local FallSpeed
	local HoldSpace
	local rayCheck = RaycastParams.new()
	local rayCheckF1, rayCheckF2 = false, false
	rayCheck.RespectCanCollide = true
	local filterFor

	local function jumpHeight(humanoid)
		if humanoid.UseJumpPower then
			return humanoid.JumpPower ^ 2 / (2 * math.max(workspace.Gravity, 1))
		end
		return humanoid.JumpHeight
	end

	Glide = vape.Categories.Blatant:CreateModule({
		Name = 'Glide',
		Function = function(callback)
			if callback then
				Glide:Clean(runService.PreSimulation:Connect(function()
					if not entitylib.isAlive then return end
					local humanoid, root = entitylib.character.Humanoid, entitylib.character.RootPart
					if humanoid:GetState() ~= Enum.HumanoidStateType.Freefall then return end
					if HoldSpace.Enabled and not (inputService:IsKeyDown(Enum.KeyCode.Space) or inputService:IsGamepadButtonDown(Enum.UserInputType.Gamepad1, Enum.KeyCode.ButtonA) or humanoid.Jump) then return end
					local velocity = root.AssemblyLinearVelocity
					if velocity.Y >= -FallSpeed.Value then return end
					if filterFor ~= lplr.Character then
						filterFor = lplr.Character
						if rayCheckF1 ~= lplr.Character or rayCheckF2 ~= gameCamera then
							rayCheckF1, rayCheckF2 = lplr.Character, gameCamera
							rayCheck.FilterDescendantsInstances = {lplr.Character, gameCamera}
						end
					end
					rayCheck.CollisionGroup = root.CollisionGroup
					local clearance = humanoid.HipHeight + root.Size.Y / 2 + jumpHeight(humanoid) + 1
					if workspace:Raycast(root.Position, Vector3.new(0, -clearance, 0), rayCheck) then return end
					root.AssemblyLinearVelocity = Vector3.new(velocity.X, -FallSpeed.Value, velocity.Z)
				end))
			end
		end,
		Tooltip = 'Slows your fall when the ground is far below'
	})
	FallSpeed = Glide:CreateSlider({
		Name = 'Fall speed',
		Min = 0,
		Max = 50,
		Default = 8,
		Suffix = function(val)
			return val == 1 and 'stud/s' or 'studs/s'
		end
	})
	HoldSpace = Glide:CreateToggle({
		Name = 'Only when holding Space',
		Default = true
	})
end)


--@aether-file Blatant/NoClip.lua
run(function()
    local Mode
    local StudLimit = { Object = {} }
    local rayCheck = RaycastParams.new()
    rayCheck.RespectCanCollide = true
    local overlapCheck = OverlapParams.new()
    overlapCheck.MaxParts = 9e9
    local modified, fflag = {}
    local teleported
    local dirty, lastCharacter, lastCamera = true

    local function refreshFilter()
	if not (dirty or lastCharacter ~= lplr.Character or lastCamera ~= gameCamera) then return end
	dirty, lastCharacter, lastCamera = false, lplr.Character, gameCamera
	local chars = { gameCamera, lplr.Character }
	for _, v in entitylib.List do
		table.insert(chars, v.Character)
	end
	rayCheck.FilterDescendantsInstances = chars
	overlapCheck.FilterDescendantsInstances = chars
    end

    local function grabClosestNormal(ray)
	local partCF, mag, closest = ray.Instance.CFrame, 0, Enum.NormalId.Top
	for _, normal in Enum.NormalId:GetEnumItems() do
		local dot = partCF:VectorToWorldSpace(Vector3.fromNormalId(normal)):Dot(ray.Normal)
		if dot > mag then
			mag, closest = dot, normal
		end
	end
	return Vector3.fromNormalId(closest).X ~= 0 and 'X' or 'Z'
    end

    local characterParts = {List = {}}
    local Functions = {
	Part = function()
		refreshFilter()

		local parts = workspace:GetPartBoundsInBox(
			entitylib.character.RootPart.CFrame + Vector3.new(0, 1, 0),
			entitylib.character.RootPart.Size + Vector3.new(1, entitylib.character.HipHeight, 1),
			overlapCheck
		)
		for _, part in parts do
			if part.CanCollide and (not Spider.Enabled or SpiderShift) then
				modified[part] = true
				part.CanCollide = false
			end
		end

		for part in modified do
			if not table.find(parts, part) then
				modified[part] = nil
				part.CanCollide = true
			end
		end
	end,
	Character = function()
		local character = lplr.Character
		if characterParts.Owner ~= character or characterParts.Dirty then
			characterParts.Owner, characterParts.Dirty = character, false
			if characterParts.Added then characterParts.Added:Disconnect() end
			if characterParts.Removed then characterParts.Removed:Disconnect() end
			table.clear(characterParts.List)
			for _, part in character:GetDescendants() do
				if part:IsA('BasePart') then table.insert(characterParts.List, part) end
			end
			local function dirty() characterParts.Dirty = true end
			characterParts.Added = character.DescendantAdded:Connect(dirty)
			characterParts.Removed = character.DescendantRemoving:Connect(dirty)
		end
		for _, part in characterParts.List do
			if part.CanCollide and (not Spider.Enabled or SpiderShift) then
				modified[part] = true
				part.CanCollide = Spider.Enabled and not SpiderShift
			end
		end
	end,
	CFrame = function()
		refreshFilter()

		local ray = workspace:Raycast(
			entitylib.character.Head.CFrame.Position,
			entitylib.character.Humanoid.MoveDirection * 1.1,
			rayCheck
		)
		if ray and (not Spider.Enabled or SpiderShift) then
			local wallAxis = grabClosestNormal(ray)
			if ray.Instance.Size[wallAxis] <= StudLimit.Value then
				local root = entitylib.character.RootPart
				local dest = root.CFrame + (ray.Normal * (-ray.Instance.Size[wallAxis] - (root.Size.X / 1.5)))

				if #workspace:GetPartBoundsInBox(dest, Vector3.one, overlapCheck) <= 0 then
					if Mode.Value == 'Motor' then
						motorMove(root, dest)
					else
						root.CFrame = dest
					end
				end
			end
		end
	end,
	FFlag = function()
		if teleported or not setfflag then
			return
		end
		setfflag('AssemblyExtentsExpansionStudHundredth', '-10000')
		fflag = true
	end,
    }
    Functions.Motor = Functions.CFrame

    NoClip = vape.Categories.Blatant:CreateModule({
	Name = 'NoClip',
	Function = function(callback)
		if callback then
			dirty = true
			NoClip:Clean(entitylib.Events.EntityAdded:Connect(function() dirty = true end))
			NoClip:Clean(entitylib.Events.EntityRemoved:Connect(function() dirty = true end))
			NoClip:Clean(runService.Stepped:Connect(function()
				if entitylib.isAlive then
					Functions[Mode.Value]()
				end
			end))

			if Mode.Value == 'FFlag' then
				NoClip:Clean(lplr.OnTeleport:Connect(function()
					teleported = true
					if setfflag then setfflag('AssemblyExtentsExpansionStudHundredth', '30') end
				end))
			end
		else
			if fflag then
				setfflag('AssemblyExtentsExpansionStudHundredth', '30')
			end
			for part in modified do
				part.CanCollide = true
			end
			table.clear(modified)
			fflag = nil
			if characterParts.Added then characterParts.Added:Disconnect() end
			if characterParts.Removed then characterParts.Removed:Disconnect() end
			characterParts.Added, characterParts.Removed, characterParts.Owner = nil, nil, nil
			table.clear(characterParts.List)
		end
	end,
	Tooltip = 'Lets you walk through walls. Hold Shift to climb with Spider',
    })
    Mode = NoClip:CreateDropdown({
	Name = 'Mode',
	List = { 'Part', 'Character', 'CFrame', 'Motor', 'FFlag' },
	Function = function(val)
		StudLimit.Object.Visible = val == 'CFrame' or val == 'Motor'
		if fflag then
			setfflag('AssemblyExtentsExpansionStudHundredth', '30')
		end
		for part in modified do
			part.CanCollide = true
		end
		table.clear(modified)
		fflag = nil
	end,
	Tooltip = 'How it lets you through walls',
    })
    StudLimit = NoClip:CreateSlider({
	Name = 'Wall Size',
	Min = 1,
	Max = 20,
	Default = 5,
	Suffix = function(val)
		return val == 1 and 'stud' or 'studs'
	end,
	Darker = true,
	Visible = false,
    })
end)


--@aether-file Blatant/Speed.lua
run(function()
    local Speed
	local CustomProperties
    local Mode
    local Options
    local AutoJump
    local AutoJumpCustom
    local AutoJumpValue
    local w, s, a, d = 0, 0, 0, 0

    Speed = vape.Categories.Blatant:CreateModule({
	Name = 'Speed',
	Function = function(callback)
		frictionTable.Speed = callback and CustomProperties.Enabled or nil
		updateVelocity()
		if callback then
			Speed:Clean(runService.PreSimulation:Connect(function(dt)
				if entitylib.isAlive and not Fly.Enabled and not LongJump.Enabled then
					local state = entitylib.character.Humanoid:GetState()
					if state == Enum.HumanoidStateType.Climbing then
						return
					end

					local movevec = TargetStrafeVector
						or Options.MoveMethod.Value == 'Direct' and calculateMoveVector(Vector3.new(a + d, 0, w + s))
						or entitylib.character.Humanoid.MoveDirection
					SpeedMethods[Mode.Value](Options, movevec, dt)
					if
						AutoJump.Enabled
						and entitylib.character.Humanoid.FloorMaterial ~= Enum.Material.Air
						and movevec ~= Vector3.zero
					then
						if AutoJumpCustom.Enabled then
							local velocity = entitylib.character.RootPart.Velocity * Vector3.new(1, 0, 1)
							entitylib.character.RootPart.Velocity =
								Vector3.new(velocity.X, AutoJumpValue.Value, velocity.Z)
						else
							entitylib.character.Humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
						end
					end
				end
			end))

			w, s, a, d =
				inputService:IsKeyDown(Enum.KeyCode.W) and -1 or 0,
				inputService:IsKeyDown(Enum.KeyCode.S) and 1 or 0,
				inputService:IsKeyDown(Enum.KeyCode.A) and -1 or 0,
				inputService:IsKeyDown(Enum.KeyCode.D) and 1 or 0
			for _, v in { 'InputBegan', 'InputEnded' } do
				Speed:Clean(inputService[v]:Connect(function(input)
					if not inputService:GetFocusedTextBox() then
						if input.KeyCode == Enum.KeyCode.W then
							w = v == 'InputBegan' and -1 or 0
						elseif input.KeyCode == Enum.KeyCode.S then
							s = v == 'InputBegan' and 1 or 0
						elseif input.KeyCode == Enum.KeyCode.A then
							a = v == 'InputBegan' and -1 or 0
						elseif input.KeyCode == Enum.KeyCode.D then
							d = v == 'InputBegan' and 1 or 0
						end
					end
				end))
			end
		else
			if Options.WalkSpeed and entitylib.isAlive then
				entitylib.character.Humanoid.WalkSpeed = Options.WalkSpeed
			end
			Options.WalkSpeed = nil
		end
	end,
	ExtraText = function()
		return Mode.Value
	end,
	Tooltip = 'Increases your movement speed',
    })
    Mode = Speed:CreateDropdown({
	Name = 'Mode',
	List = SpeedMethodList,
	Function = function(val)
		Options.WallCheck.Object.Visible = val == 'CFrame' or val == 'TP'
		Options.TPFrequency.Object.Visible = val == 'TP'
		Options.PulseLength.Object.Visible = val == 'Pulse'
		Options.PulseDelay.Object.Visible = val == 'Pulse'
		if Speed.Enabled then
			Speed:Toggle()
			Speed:Toggle()
		end
	end,
	Tooltip = 'How your speed is raised',
    })
    Options = {
	MoveMethod = Speed:CreateDropdown({
		Name = 'Move Mode',
		List = { 'MoveDirection', 'Direct' },
		Tooltip = 'How your movement direction is read',
	}),
	Value = Speed:CreateSlider({
		Name = 'Speed',
		Min = 1,
		Max = 150,
		Default = 50,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end,
	}),
	TPFrequency = Speed:CreateSlider({
		Name = 'TP Frequency',
		Min = 0,
		Max = 1,
		Decimal = 100,
		Darker = true,
		Visible = false,
		Suffix = function(val)
			return val == 1 and 'second' or 'seconds'
		end,
	}),
	PulseLength = Speed:CreateSlider({
		Name = 'Pulse Length',
		Min = 0,
		Max = 1,
		Decimal = 100,
		Darker = true,
		Visible = false,
		Suffix = function(val)
			return val == 1 and 'second' or 'seconds'
		end,
	}),
	PulseDelay = Speed:CreateSlider({
		Name = 'Pulse Delay',
		Min = 0,
		Max = 1,
		Decimal = 100,
		Darker = true,
		Visible = false,
		Suffix = function(val)
			return val == 1 and 'second' or 'seconds'
		end,
	}),
	WallCheck = Speed:CreateToggle({
		Name = 'Wall Check',
		Default = true,
		Darker = true,
		Visible = false,
	}),
	TPTiming = tick(),
	rayCheck = RaycastParams.new(),
    }
    Options.rayCheck.RespectCanCollide = true
    CustomProperties = Speed:CreateToggle({
	Name = 'Custom Properties',
	Function = function()
		if Speed.Enabled then
			Speed:Toggle()
			Speed:Toggle()
		end
	end,
	Default = true,
    })
    AutoJump = Speed:CreateGroup({
	Name = 'AutoJump',
	Function = function(callback)
		if AutoJumpValue then AutoJumpValue.Object.Visible = callback and AutoJumpCustom.Enabled end
	end,
    })
    AutoJumpCustom = AutoJump:CreateToggle({
	Name = 'Custom Jump',
	Function = function(callback)
		AutoJumpValue.Object.Visible = callback and AutoJump.Enabled
	end,
	Tooltip = 'Allows you to adjust the jump power',
	Darker = true,
    })
    AutoJumpValue = Speed:CreateSlider({
	Name = 'Jump Power',
	Min = 1,
	Max = 50,
	Default = 30,
	Darker = true,
	Visible = false,
    })
    Speed:CreateButton({
	Name = 'Reset to default movement',
	Tooltip = 'Sets speed and jump power back to the game\'s default',
	Function = function()
		Options.Value:SetValue(20)
		AutoJumpValue:SetValue(50)
	end,
    })
end)


--@aether-file Blatant/Spider.lua
run(function()
    local Mode
    local Value
    local State
    local rayCheck = RaycastParams.new()
    rayCheck.RespectCanCollide = true
    local Active, Truss
    local dirty, lastCharacter, lastCamera, lastTruss = true

    Spider = vape.Categories.Blatant:CreateModule({
	Name = 'Spider',
	Function = function(callback)
		if callback then
			if Truss then
				Truss.Parent = gameCamera
			end
			dirty = true
			Spider:Clean(entitylib.Events.EntityAdded:Connect(function() dirty = true end))
			Spider:Clean(entitylib.Events.EntityRemoved:Connect(function() dirty = true end))
			Spider:Clean(runService.PreSimulation:Connect(function(dt)
				if entitylib.isAlive then
					local root = entitylib.character.RootPart
					if dirty or lastCharacter ~= lplr.Character or lastCamera ~= gameCamera or lastTruss ~= Truss then
						dirty, lastCharacter, lastCamera, lastTruss = false, lplr.Character, gameCamera, Truss
						local chars = { gameCamera, lplr.Character, Truss }
						for _, v in entitylib.List do
							table.insert(chars, v.Character)
						end
						rayCheck.FilterDescendantsInstances = chars
					end
					SpiderShift = inputService:IsKeyDown(Enum.KeyCode.LeftShift)
					rayCheck.CollisionGroup = root.CollisionGroup

					if Mode.Value ~= 'Part' then
						local vec = entitylib.character.Humanoid.MoveDirection * 2.5
						local ray = workspace:Raycast(
							root.Position - Vector3.new(0, entitylib.character.HipHeight - 0.5, 0),
							vec,
							rayCheck
						)
						if Active and not ray then
							root.Velocity = Vector3.new(root.Velocity.X, 0, root.Velocity.Z)
						end

						Active = ray
						if Active and ray.Normal.Y == 0 then
							if not (NoClip and NoClip.Enabled) or not SpiderShift then
								if State.Enabled then
									entitylib.character.Humanoid:ChangeState(Enum.HumanoidStateType.Climbing)
								end

								root.Velocity *= Vector3.new(1, 0, 1)
								if Mode.Value == 'CFrame' then
									root.CFrame += Vector3.new(0, Value.Value * dt, 0)
								elseif Mode.Value == 'Impulse' then
									root:ApplyImpulse(Vector3.new(0, Value.Value, 0) * root.AssemblyMass)
								else
									root.Velocity += Vector3.new(0, Value.Value, 0)
								end
							end
						end
					else
						local ray = workspace:Raycast(
							root.Position - Vector3.new(0, entitylib.character.HipHeight - 0.5, 0),
							entitylib.character.RootPart.CFrame.LookVector * 2,
							rayCheck
						)
						if ray and (not (NoClip and NoClip.Enabled) or not SpiderShift) then
							Truss.Position = ray.Position - ray.Normal * 0.9 or Vector3.zero
						else
							Truss.Position = Vector3.zero
						end
					end
				end
			end))
		else
			if Truss then
				Truss.Parent = nil
			end
			SpiderShift = false
		end
	end,
	Tooltip = 'Lets you climb walls. Hold Shift to pass through with NoClip',
    })
    Mode = Spider:CreateDropdown({
	Name = 'Mode',
	List = { 'Velocity', 'Impulse', 'CFrame', 'Part' },
	Function = function(val)
		Value.Object.Visible = val ~= 'Part'
		State.Object.Visible = val ~= 'Part'
		if Truss then
			Truss:Destroy()
			Truss = nil
		end
		if val == 'Part' then
			Truss = Instance.new('TrussPart')
			Truss.Size = Vector3.new(2, 2, 2)
			Truss.Transparency = 1
			Truss.Anchored = true
			Truss.Parent = Spider.Enabled and gameCamera or nil
		end
	end,
	Tooltip = 'How you are moved up',
    })
    Value = Spider:CreateSlider({
	Name = 'Speed',
	Min = 0,
	Max = 100,
	Default = 30,
	Darker = true,
	Suffix = function(val)
		return val == 1 and 'stud' or 'studs'
	end,
    })
    State = Spider:CreateToggle({
	Name = 'Climb State',
	Darker = true,
    })
end)


--@aether-file Blatant/SpinBot.lua
run(function()
    local SpinBot
    local Mode
    local XToggle
    local YToggle
    local ZToggle
    local Value
    local AngularVelocity
    local AntiRagdoll
    local ragdollGuarded = false

    local function guardRagdoll()
		local humanoid = entitylib.isAlive and entitylib.character.Humanoid
		if not humanoid then return end
		humanoid:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
		humanoid:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
		ragdollGuarded = true
		if humanoid:GetState() == Enum.HumanoidStateType.Ragdoll then
			humanoid:ChangeState(Enum.HumanoidStateType.Running)
		end
		if humanoid.PlatformStand then
			humanoid.PlatformStand = false
		end
    end

    local function releaseRagdoll()
		if not ragdollGuarded then return end
		ragdollGuarded = false
		local character = lplr.Character or entitylib.character
		local humanoid = character and character:FindFirstChildOfClass('Humanoid')
		if not humanoid then return end
		pcall(function()
			humanoid:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, true)
			humanoid:SetStateEnabled(Enum.HumanoidStateType.FallingDown, true)
		end)
    end

    SpinBot = vape.Categories.Blatant:CreateModule({
	Name = 'SpinBot',
	Function = function(callback)
		if callback then
			SpinBot:Clean(runService.PreSimulation:Connect(function()
				if AntiRagdoll.Enabled and (XToggle.Enabled or ZToggle.Enabled) then
					guardRagdoll()
				else
					releaseRagdoll()
				end
				if entitylib.isAlive then
					if Mode.Value == 'RotVelocity' then
						local originalRotVelocity = entitylib.character.RootPart.RotVelocity
						entitylib.character.Humanoid.AutoRotate = false
						entitylib.character.RootPart.RotVelocity = Vector3.new(
							XToggle.Enabled and Value.Value or originalRotVelocity.X,
							YToggle.Enabled and Value.Value or originalRotVelocity.Y,
							ZToggle.Enabled and Value.Value or originalRotVelocity.Z
						)
					elseif Mode.Value == 'CFrame' then
						local val = math.rad((tick() * (20 * Value.Value)) % 360)
						local x, y, z = entitylib.character.RootPart.CFrame:ToOrientation()
						entitylib.character.RootPart.CFrame = CFrame.new(entitylib.character.RootPart.Position)
							* CFrame.Angles(
								XToggle.Enabled and val or x,
								YToggle.Enabled and val or y,
								ZToggle.Enabled and val or z
							)
					elseif AngularVelocity then
						AngularVelocity.Parent = entitylib.isAlive and entitylib.character.RootPart
						AngularVelocity.MaxTorque = Vector3.new(
							XToggle.Enabled and math.huge or 0,
							YToggle.Enabled and math.huge or 0,
							ZToggle.Enabled and math.huge or 0
						)
						AngularVelocity.AngularVelocity = Vector3.new(Value.Value, Value.Value, Value.Value)
					end
				end
			end))
		else
			if entitylib.isAlive and Mode.Value == 'RotVelocity' then
				entitylib.character.Humanoid.AutoRotate = true
			end
			if AngularVelocity then
				AngularVelocity.Parent = nil
			end
			releaseRagdoll()
		end
	end,
	Tooltip = 'Spins your character around',
    })
    Mode = SpinBot:CreateDropdown({
	Name = 'Mode',
	List = { 'CFrame', 'RotVelocity', 'BodyMover' },
	Function = function(val)
		if AngularVelocity then
			AngularVelocity:Destroy()
			AngularVelocity = nil
		end
		AngularVelocity = val == 'BodyMover' and Instance.new('BodyAngularVelocity') or nil
	end,
    })
    Value = SpinBot:CreateSlider({
	Name = 'Speed',
	Min = 1,
	Max = 100,
	Default = 40,
    })
    local XToggleState
    local XToggleChanged = function()
			if not AntiRagdoll.Enabled then releaseRagdoll() end
		end
    local Axes
    Axes = SpinBot:CreateMultiDropdown({
    	Name = 'Axes',
    	List = {'X', 'Y', 'Z'},
    	Default = {'Y'},
    	Function = function()
    		local on = Axes:Has('X')
    		if XToggleState ~= on then
    			XToggleState = on
    			XToggleChanged(on)
    		end
    	end,
    	Tooltip = 'Which axes you spin around'
    })
    XToggleState = Axes:Has('X')
    XToggle = setmetatable({}, {__index = function(_, key) if key == 'Enabled' then return Axes:Has('X') end end})
    YToggle = setmetatable({}, {__index = function(_, key) if key == 'Enabled' then return Axes:Has('Y') end end})
    ZToggle = setmetatable({}, {__index = function(_, key) if key == 'Enabled' then return Axes:Has('Z') end end})
	AntiRagdoll = SpinBot:CreateToggle({
		Name = 'AntiRagdoll',
		Default = true,
		Tooltip = 'Stops you being ragdolled',
		Visible = function()
			return XToggle.Enabled or ZToggle.Enabled
		end,
		Function = function(enabled)
			if not enabled then releaseRagdoll() end
		end
	})
end)


--@aether-file Blatant/TargetStrafe.lua
run(function()
    local TargetStrafe
    local Targets
    local SearchRange
    local StrafeRange
    local YFactor
    local rayCheck = RaycastParams.new()
    local rayCheckF1, rayCheckF2, rayCheckF3 = false, false, false
    rayCheck.RespectCanCollide = true
    local module, old, hook

    TargetStrafe = vape.Categories.Blatant:CreateModule({
	Name = 'TargetStrafe',
	Function = function(callback)
		if callback then
			if not module then
				local suc = pcall(function()
					module = require(lplr.PlayerScripts.PlayerModule).controls
				end)
				if not suc then
					module = {}
				end
			end

			if hook then return end
			old = module.moveFunction
			local flymod, ang, oldent = vape.Modules.Fly or { Enabled = false }
			hook = function(self, vec, face)
				if not TargetStrafe.Enabled then
					return old(self, vec, face)
				end
				local wallcheck = Targets.Walls.Enabled
				local ent = not inputService:IsKeyDown(Enum.KeyCode.S)
					and entitylib.EntityPosition({
						Range = SearchRange.Value,
						Wallcheck = wallcheck,
						Part = 'RootPart',
						Players = Targets.Players.Enabled,
						Priority = Targets.Priority and Targets.Priority.Value,
						NPCs = Targets.NPCs.Enabled,
					})

				if ent then
					local root, targetPos = entitylib.character.RootPart, ent.RootPart.Position
					if rayCheckF1 ~= lplr.Character or rayCheckF2 ~= gameCamera or rayCheckF3 ~= ent.Character then
						rayCheckF1, rayCheckF2, rayCheckF3 = lplr.Character, gameCamera, ent.Character
						rayCheck.FilterDescendantsInstances = {lplr.Character, gameCamera, ent.Character}
					end
					rayCheck.CollisionGroup = root.CollisionGroup

					if flymod.Enabled or workspace:Raycast(targetPos, Vector3.new(0, -70, 0), rayCheck) then
						local factor, localPosition = 0, root.Position
						if ent ~= oldent then
							ang = math.deg(select(2, CFrame.lookAt(targetPos, localPosition):ToEulerAnglesYXZ()))
						end
						local yFactor = math.abs(localPosition.Y - targetPos.Y) * (YFactor.Value / 100)
						local entityPos = Vector3.new(targetPos.X, localPosition.Y, targetPos.Z)
						local newPos = entityPos
							+ (CFrame.Angles(0, math.rad(ang), 0).LookVector * (StrafeRange.Value - yFactor))
						local startRay, endRay = entityPos, newPos

						if not wallcheck and workspace:Raycast(targetPos, (localPosition - targetPos), rayCheck) then
							startRay, endRay =
								entityPos
									+ (
										CFrame.Angles(0, math.rad(ang), 0).LookVector
										* (entityPos - localPosition).Magnitude
									),
								entityPos
						end

						local ray = workspace:Blockcast(
							CFrame.new(startRay),
							Vector3.new(1, entitylib.character.HipHeight + (root.Size.Y / 2), 1),
							(endRay - startRay),
							rayCheck
						)
						if (localPosition - newPos).Magnitude < 3 or ray then
							factor = (8 - math.min((localPosition - newPos).Magnitude, 3))
							if ray then
								newPos = ray.Position + (ray.Normal * 1.5)
								factor = (localPosition - newPos).Magnitude > 3 and 0 or factor
							end
						end

						if not flymod.Enabled and not workspace:Raycast(newPos, Vector3.new(0, -70, 0), rayCheck) then
							newPos = entityPos
							factor = 40
						end

						ang += factor % 360
						vec = ((newPos - localPosition) * Vector3.new(1, 0, 1)).Unit
						vec = vec == vec and vec or Vector3.zero
						TargetStrafeVector = vec
					else
						ent = nil
					end
				end

				TargetStrafeVector = ent and vec or nil
				oldent = ent
				return old(self, vec, face)
			end
			module.moveFunction = hook
		else
			if module and hook and module.moveFunction == hook then
				module.moveFunction = old
				hook, old = nil, nil
			end
			TargetStrafeVector = nil
		end
	end,
	Tooltip = 'Strafes around your target',
    })
    Targets = TargetStrafe:CreateTargets({
	Players = true,
	Walls = true,
    })
    SearchRange = TargetStrafe:CreateSlider({
	Name = 'Search Range',
	Min = 1,
	Max = 30,
	Default = 24,
	Suffix = function(val)
		return val == 1 and 'stud' or 'studs'
	end,
    })
    StrafeRange = TargetStrafe:CreateSlider({
	Name = 'Strafe Range',
	Min = 1,
	Max = 30,
	Default = 18,
	Suffix = function(val)
		return val == 1 and 'stud' or 'studs'
	end,
    })
    YFactor = TargetStrafe:CreateSlider({
	Name = 'Y Factor',
	Min = 0,
	Max = 100,
	Default = 100,
	Suffix = '%',
    })
end)


--@aether-file Blatant/Timer.lua
run(function()
	local Timer
	local Value

	Timer = vape.Categories.Blatant:CreateModule({
		Name = 'Timer',
		Function = function(callback)
			if callback then
				Timer:Clean(runService.RenderStepped:Connect(function(dt)
					if Value.Value > 1 and entitylib.isAlive then
						local root = entitylib.character.RootPart
						if not root or not root.Parent then return end
						runService:Pause()
						pcall(workspace.StepPhysics, workspace, dt * (Value.Value - 1), {root})
						runService:Run()
					end
				end))
			end
		end,
		ExtraText = function()
			return Value.Value..'x'
		end,
		Tooltip = 'Changes the game speed'
	})
	Value = Timer:CreateSlider({
		Name = 'Value',
		Min = 1,
		Max = 3,
		Decimal = 10
	})
end)


--@aether-file World/Wallhop.lua
run(function()
	local Wallhop
	local Offset
	local Mode
	local CameraTime
	local AutoDisable
	local DisableAfter
	local Notify
	local hops = 0
	local finished = false
	local params = OverlapParams.new()
	params.RespectCanCollide = true
	local cameraRestore
	local cameraTurn
	local timeout = 0

	local function updateCamera()
		if cameraRestore then
			gameCamera.CFrame = CFrame.new(
				gameCamera.CFrame.Position.X,
				gameCamera.CFrame.Position.Y,
				gameCamera.CFrame.Position.Z,
				unpack(cameraRestore, 4, cameraRestore.n)
			)
			cameraRestore = nil
		end
		if not cameraTurn then return false end

		local alpha = math.clamp((os.clock() - cameraTurn.StartedAt) / cameraTurn.Duration, 0, 1)
		local progress = alpha * alpha * (3 - (2 * alpha))
		local delta = progress - cameraTurn.Progress
		if delta ~= 0 then
			gameCamera.CFrame *= CFrame.Angles(0, math.rad(cameraTurn.Offset * delta), 0)
			cameraTurn.Progress = progress
		end
		if alpha >= 1 then cameraTurn = nil end
		return cameraTurn ~= nil
	end

	local function doCheck()
		if updateCamera() then return end
		if finished then
			finished = false
			if Notify.Enabled then
				notif('Wallhop', 'Turned off after '..hops..(hops == 1 and ' wallhop.' or ' wallhops.'), 4)
			end
			task.defer(function()
				if Wallhop.Enabled then
					Wallhop:Toggle()
				end
			end)
			return
		end
		if not entitylib.isAlive then return end

		local hum = entitylib.character.Humanoid
		local root = entitylib.character.RootPart
		if hum.MoveDirection.Magnitude <= 0 then return end
		if root.AssemblyLinearVelocity.Y >= 0 or hum.FloorMaterial ~= Enum.Material.Air then return end

		params.CollisionGroup = root.CollisionGroup
		params.FilterDescendantsInstances = {lplr.Character}

		local parts = workspace:GetPartBoundsInBox(
			CFrame.new(root.Position - Vector3.new(0, entitylib.character.HipHeight / 2, 0)),
			Vector3.new(3, entitylib.character.HipHeight, 3),
			params
		)
		local wall = false

		for _, part in parts do
			if part:IsA('BasePart') and part.CanCollide then
				local pos = part:GetClosestPointOnSurface(root.Position)
				if root.Position.Y - pos.Y > root.Size.Y / 2 then
					wall = true
					break
				end
			end
		end

		if wall and os.clock() - timeout > 0.2 then
			hum.Jump = true
			hum:ChangeState(Enum.HumanoidStateType.Jumping)

			if Mode.Value == 'Legit' then
				cameraTurn = {
					StartedAt = os.clock(),
					Duration = math.max(CameraTime.Value, 0.01),
					Offset = Offset.Value,
					Progress = 0
				}
			else
				cameraRestore = table.pack(gameCamera.CFrame:GetComponents())
				gameCamera.CFrame *= CFrame.Angles(0, math.rad(Offset.Value), 0)
			end
			timeout = os.clock()

			if AutoDisable.Enabled then
				hops += 1
				finished = hops >= DisableAfter.Value
			end
		end
	end

	Wallhop = vape.Categories.World:CreateModule({
		Name = 'Wallhop',
		Function = function(callback)
			if callback then
				hops = 0
				finished = false
				if workspace.AuthorityMode == Enum.AuthorityMode.Server then
					Wallhop:Clean(runService:BindToSimulation(doCheck))
				else
					Wallhop:Clean(runService.RenderStepped:Connect(doCheck))
				end
			else
				cameraRestore = nil
				cameraTurn = nil
			end
		end,
		Tooltip = 'Jumps and turns the camera for wallhopping'
	})

	Offset = Wallhop:CreateSlider({
		Name = 'Offset',
		Min = -45,
		Max = 45,
		Default = 45,
		Suffix = 'degrees'
	})
	Mode = Wallhop:CreateDropdown({
		Name = 'Mode',
		List = {'Instant', 'Legit'},
		Default = 'Instant',
		Function = function(value)
			if CameraTime and CameraTime.Object then CameraTime.Object.Visible = value == 'Legit' end
			if value ~= 'Legit' then cameraTurn = nil end
		end,
		Tooltip = 'Instant - turns the camera at once\nLegit - turns it over the selected time'
	})
	CameraTime = Wallhop:CreateSlider({
		Name = 'Camera Time',
		Min = 0.05,
		Max = 2,
		Default = 0.25,
		Decimal = 100,
		Suffix = 's',
		Visible = false,
		Tooltip = 'How long Legit mode takes to turn the camera'
	})
	AutoDisable = Wallhop:CreateGroup({
		Name = 'Auto Disable',
		Function = function(callback)
			hops = 0
		end,
		Tooltip = 'Turns Wallhop off after a set number of hops'
	})
	DisableAfter = AutoDisable:CreateSlider({
		Name = 'Disable After',
		Min = 1,
		Max = 20,
		Default = 3,
		Suffix = function(val)
			return val == 1 and 'wallhop' or 'wallhops'
		end,
		Darker = true,
		Tooltip = 'How many wallhops it does before it turns off'
	})
	Notify = AutoDisable:CreateToggle({
		Name = 'Notify',
		Default = true,
		Darker = true,
		Tooltip = 'Tells you when Wallhop has turned itself off'
	})
end)


--@aether-file World/AntiKillParts.lua
run(function()
	local AntiKillParts
	local Whitelist
	local LearnDamage
	local changed = {}
	local generation = 0
	local KEYWORDS = {'kill', 'lava', 'acid', 'death', 'deadly', 'magma', 'toxic', 'poison'}

	local function whitelisted(part)
		local name = part.Name:lower()
		for _, v in Whitelist.ListEnabled do
			if name == v:lower() then
				return true
			end
		end
		return false
	end

	local function deadlyName(name)
		name = name:lower()
		for _, word in KEYWORDS do
			if name:find(word, 1, true) then
				return true
			end
		end
		return false
	end

	local function disarm(part)
		if changed[part] ~= nil or not part.CanTouch or whitelisted(part) then return end
		if lplr.Character and part:IsDescendantOf(lplr.Character) then return end
		changed[part] = part.CanTouch
		part.CanTouch = false
	end

	local function consider(obj)
		if obj:IsA('BasePart') and deadlyName(obj.Name) then
			disarm(obj)
		end
	end

	local function restore()
		for part, original in changed do
			if part.Parent then
				pcall(function()
					part.CanTouch = original
				end)
			end
		end
		table.clear(changed)
	end

	local function scan(gen)
		local list = workspace:GetDescendants()
		local started = os.clock()
		for i = 1, #list do
			if gen ~= generation then return end
			consider(list[i])
			if os.clock() - started > 0.002 then
				task.wait()
				started = os.clock()
			end
		end
	end

	local function learn(humanoid, character)
		local last = humanoid.Health
		return humanoid.HealthChanged:Connect(function(health)
			local hurt = health < last
			last = health
			if not hurt or not LearnDamage.Enabled then return end
			local params = OverlapParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			params.FilterDescendantsInstances = {character}
			for _, limb in character:GetChildren() do
				if limb:IsA('BasePart') then
					for _, part in workspace:GetPartsInPart(limb, params) do
						if part.CanTouch and part:FindFirstChildWhichIsA('TouchTransmitter') then
							disarm(part)
						end
					end
				end
			end
		end)
	end

	AntiKillParts = vape.Categories.World:CreateModule({
		Name = 'AntiKillParts',
		Function = function(callback)
			generation += 1
			if callback then
				local gen = generation
				task.spawn(scan, gen)
				AntiKillParts:Clean(workspace.DescendantAdded:Connect(function(obj)
					if deadlyName(obj.Name) then
						consider(obj)
					end
				end))
				local damage
				local function hook()
					if damage then
						damage:Disconnect()
						damage = nil
					end
					if entitylib.isAlive then
						damage = learn(entitylib.character.Humanoid, entitylib.character.Character)
					end
				end
				hook()
				AntiKillParts:Clean(entitylib.Events.LocalAdded:Connect(hook))
				AntiKillParts:Clean(function()
					if damage then
						damage:Disconnect()
						damage = nil
					end
				end)
			else
				restore()
			end
		end,
		Tooltip = 'Stops kill bricks and lava from touching you'
	})
	Whitelist = AntiKillParts:CreateTextList({
		Name = 'Whitelist',
		Placeholder = 'Part name to leave alone',
		Tooltip = 'Parts with these exact names are never changed'
	})
	LearnDamage = AntiKillParts:CreateToggle({
		Name = 'Learn from damage',
		Default = true,
		Tooltip = 'Also disables parts that hurt you'
	})
end)


--@aether-file World/MapCleaner.lua
run(function()
	local MapCleaner
	local Categories
	local KeepCollisions
	local changed = {}
	local generation = 0
	local WORDS = {
		Trees = {'tree', 'trunk', 'branch', 'palm', 'pine', 'birch'},
		Foliage = {'grass', 'bush', 'shrub', 'flower', 'leaf', 'leaves', 'plant', 'vine', 'fern', 'hedge', 'weed', 'foliage', 'ivy'},
		Props = {'prop', 'decor', 'barrel', 'crate', 'lamp', 'lantern', 'sign', 'bench', 'pot', 'vase', 'clutter', 'debris', 'pebble', 'mushroom'}
	}
	local PARTICLES = {ParticleEmitter = true, Trail = true, Beam = true, Fire = true, Smoke = true, Sparkles = true}
	local active = {}

	local function matches(name, words)
		name = name:lower()
		for _, word in words do
			if name:find(word, 1, true) then
				return true
			end
		end
		return false
	end

	local function remember(obj, prop, value)
		local saved = changed[obj]
		if not saved then
			saved = {}
			changed[obj] = saved
		end
		if saved[prop] == nil then
			saved[prop] = obj[prop]
		end
		obj[prop] = value
	end

	local function isCharacter(obj)
		local model = obj:FindFirstAncestorOfClass('Model')
		return model and model:FindFirstChildOfClass('Humanoid') ~= nil
	end

	local collection = cloneref(game:GetService('CollectionService'))

	local function partCategory(part)
		if collection:HasTag(part, 'block') then return end
		local parent = part.Parent
		local model = parent and parent:IsA('Model') and parent or nil
		for _, kind in {'Trees', 'Foliage', 'Props'} do
			if active[kind] and ((model and matches(model.Name, WORDS[kind])) or (kind == 'Foliage' and matches(part.Name, WORDS[kind]))) then
				return kind
			end
		end
	end

	local function consider(obj)
		if changed[obj] then return end
		if obj:IsA('BasePart') then
			if obj:IsA('Terrain') or not partCategory(obj) or isCharacter(obj) then return end
			remember(obj, 'LocalTransparencyModifier', 1)
			if not KeepCollisions.Enabled then
				remember(obj, 'CanCollide', false)
			end
		elseif active.Particles and PARTICLES[obj.ClassName] then
			remember(obj, 'Enabled', false)
		elseif active.Decals and (obj.ClassName == 'Decal' or obj.ClassName == 'Texture') then
			remember(obj, 'Transparency', 1)
		end
	end

	local function restore()
		for obj, saved in changed do
			if obj.Parent then
				for prop, value in saved do
					pcall(function()
						obj[prop] = value
					end)
				end
			end
		end
		table.clear(changed)
	end

	local function scan(gen)
		local list = workspace:GetDescendants()
		local started = os.clock()
		for i = 1, #list do
			if gen ~= generation then return end
			pcall(consider, list[i])
			if os.clock() - started > 0.002 then
				task.wait()
				started = os.clock()
			end
		end
	end

	MapCleaner = vape.Categories.World:CreateModule({
		Name = 'MapCleaner',
		Function = function(callback)
			generation += 1
			if callback then
				table.clear(active)
				for _, v in Categories.Value do
					active[v] = true
				end
				task.spawn(scan, generation)
				MapCleaner:Clean(workspace.DescendantAdded:Connect(function(obj)
					pcall(consider, obj)
				end))
			else
				restore()
			end
		end,
		Tooltip = 'Hides decorative clutter on your screen'
	})
	Categories = MapCleaner:CreateMultiDropdown({
		Name = 'Categories',
		List = {'Trees', 'Foliage', 'Props', 'Particles', 'Decals'},
		Default = {'Foliage', 'Particles'},
		Function = function()
			if MapCleaner.Enabled then
				MapCleaner:Toggle()
				MapCleaner:Toggle()
			end
		end
	})
	KeepCollisions = MapCleaner:CreateToggle({
		Name = 'Keep collisions',
		Default = true,
		Function = function()
			if MapCleaner.Enabled then
				MapCleaner:Toggle()
				MapCleaner:Toggle()
			end
		end,
		Tooltip = 'Hidden objects still block you'
	})
end)


--@aether-file Render/Arrows.lua
run(function()
    local Arrows
    local Targets
    local Color
    local Teammates
    local Distance
    local DistanceLimit
    local Reference = {}
    local Folder = Instance.new('Folder')
    Folder.Parent = vape.gui

    local function Added(ent)
	if not Targets.Players.Enabled and ent.Player then
		return
	end
	if not Targets.NPCs.Enabled and ent.NPC then
		return
	end
	if Teammates.Enabled and not ent.Targetable and not ent.Friend then
		return
	end
	if vape.ThreadFix then
		setthreadidentity(8)
	end

	local arrow = Instance.new('ImageLabel')
	arrow.Size = UDim2.fromOffset(256, 256)
	arrow.Position = UDim2.fromScale(0.5, 0.5)
	arrow.AnchorPoint = Vector2.new(0.5, 0.5)
	arrow.BackgroundTransparency = 1
	arrow.BorderSizePixel = 0
	arrow.Visible = false
	arrow.Image = getcustomasset('MeowClient/assets/new/arrowmodule.png')
	arrow.ImageColor3 = entitylib.getEntityColor(ent) or Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
	arrow.Parent = Folder
	Reference[ent] = arrow
    end

    local function Removed(ent)
	local v = Reference[ent]
	if v then
		if vape.ThreadFix then
			setthreadidentity(8)
		end
		Reference[ent] = nil
		v:Destroy()
	end
    end

    local function ColorFunc(hue, sat, val)
	local color = Color3.fromHSV(hue, sat, val)
	for ent, EntityArrow in Reference do
		EntityArrow.ImageColor3 = entitylib.getEntityColor(ent) or color
	end
    end

    local shownArrow = setmetatable({}, {__mode = 'k'})
    local turnedArrow = setmetatable({}, {__mode = 'k'})
    local function showArrow(arrow, visible)
	if shownArrow[arrow] ~= visible then
		shownArrow[arrow] = visible
		arrow.Visible = visible
	end
    end

    local function Loop()
	for ent, arrow in Reference do
		if Distance.Enabled then
			local distance = entitylib.isAlive
					and (entitylib.character.RootPart.Position - ent.RootPart.Position).Magnitude
				or math.huge
			if distance < DistanceLimit.ValueMin or distance > DistanceLimit.ValueMax then
				showArrow(arrow, false)
				continue
			end
		end

		local _, rootVis = gameCamera:WorldToScreenPoint(ent.RootPart.Position)
		showArrow(arrow, not rootVis)
		if rootVis then
			continue
		end

		local dir = CFrame.lookAlong(gameCamera.CFrame.Position, gameCamera.CFrame.LookVector * Vector3.new(1, 0, 1))
			:PointToObjectSpace(ent.RootPart.Position)
		local rotation = math.floor(math.deg(math.atan2(dir.Z, dir.X)) * 2 + 0.5) / 2
		if turnedArrow[arrow] ~= rotation then
			turnedArrow[arrow] = rotation
			arrow.Rotation = rotation
		end
	end
    end

    Arrows = vape.Categories.Render:CreateModule({
	Name = 'Arrows',
	Function = function(callback)
		if callback then
			Arrows:Clean(entitylib.Events.EntityRemoved:Connect(Removed))
			for _, v in entitylib.List do
				if Reference[v] then
					Removed(v)
				end
				Added(v)
			end
			Arrows:Clean(entitylib.Events.EntityAdded:Connect(function(ent)
				if Reference[ent] then
					Removed(ent)
				end
				Added(ent)
			end))
			Arrows:Clean(vape.Categories.Friends.ColorUpdate.Event:Connect(function()
				ColorFunc(Color.Hue, Color.Sat, Color.Value)
			end))
			Arrows:Clean(runService.RenderStepped:Connect(Loop))
		else
			for i in Reference do
				Removed(i)
			end
		end
	end,
	Tooltip = 'Points to players off your screen',
    })
    Targets = Arrows:CreateTargets({
	Players = true,
	Function = function()
		if Arrows.Enabled then
			Arrows:Toggle()
			Arrows:Toggle()
		end
	end,
    })
    Color = Arrows:CreateColorSlider({
	Name = 'Player Colour',
	Function = function(hue, sat, val)
		if Arrows.Enabled then
			ColorFunc(hue, sat, val)
		end
	end,
    })
    Teammates = Arrows:CreateToggle({
	Name = 'Priority Only',
	Function = function()
		if Arrows.Enabled then
			Arrows:Toggle()
			Arrows:Toggle()
		end
	end,
	Default = true,
	Tooltip = 'Hides teammates and anyone you cannot target',
    })
    Distance = Arrows:CreateGroup({
	Name = 'Distance Check',
    })
    DistanceLimit = Distance:CreateTwoSlider({
	Name = 'Player Distance',
	Min = 0,
	Max = 256,
	DefaultMin = 0,
	DefaultMax = 64,
	Darker = true,
    })
end)


--@aether-file Render/Chams.lua
run(function()
    local Chams
    local Targets
    local Mode
    local FillColor
    local OutlineColor
    local FillTransparency
    local OutlineTransparency
    local Teammates
    local Walls
    local Reference = {}
    local Folder = Instance.new('Folder')
    Folder.Parent = vape.gui

    local function Added(ent)
	if not Targets.Players.Enabled and ent.Player then
		return
	end
	if not Targets.NPCs.Enabled and ent.NPC then
		return
	end
	if Teammates.Enabled and not ent.Targetable and not ent.Friend then
		return
	end
	if vape.ThreadFix then
		setthreadidentity(8)
	end

	if Mode.Value == 'Highlight' then
		local cham = Instance.new('Highlight')
		cham.Adornee = ent.Character
		cham.DepthMode = Enum.HighlightDepthMode[Walls.Enabled and 'AlwaysOnTop' or 'Occluded']
		cham.FillColor = entitylib.getEntityColor(ent) or Color3.fromHSV(FillColor.Hue, FillColor.Sat, FillColor.Value)
		cham.OutlineColor = Color3.fromHSV(OutlineColor.Hue, OutlineColor.Sat, OutlineColor.Value)
		cham.FillTransparency = FillTransparency.Value
		cham.OutlineTransparency = OutlineTransparency.Value
		cham.Parent = Folder
		Reference[ent] = cham
	else
		local chams = {}
		for _, v in ent.Character:GetChildren() do
			if
				v:IsA('BasePart')
				and (
					ent.NPC
					or v.Name:find('Arm')
					or v.Name:find('Leg')
					or v.Name:find('Hand')
					or v.Name:find('Feet')
					or v.Name:find('Torso')
					or v.Name == 'Head'
				)
			then
				local box = Instance.new(v.Name == 'Head' and 'SphereHandleAdornment' or 'BoxHandleAdornment')
				if v.Name == 'Head' then
					box.Radius = 0.75
				else
					box.Size = v.Size
				end
				box.AlwaysOnTop = Walls.Enabled
				box.Adornee = v
				box.ZIndex = 0
				box.Transparency = FillTransparency.Value
				box.Color3 = entitylib.getEntityColor(ent)
					or Color3.fromHSV(FillColor.Hue, FillColor.Sat, FillColor.Value)
				box.Parent = Folder
				table.insert(chams, box)
			end
		end
		Reference[ent] = chams
	end
    end

    local function Removed(ent)
	if Reference[ent] then
		if vape.ThreadFix then
			setthreadidentity(8)
		end
		if type(Reference[ent]) == 'table' then
			for _, v in Reference[ent] do
				v:Destroy()
			end
			table.clear(Reference[ent])
		else
			Reference[ent]:Destroy()
		end
		Reference[ent] = nil
	end
    end

    Chams = vape.Categories.Render:CreateModule({
	Name = 'Chams',
	Function = function(callback)
		if callback then
			Chams:Clean(entitylib.Events.EntityRemoved:Connect(Removed))
			Chams:Clean(entitylib.Events.EntityAdded:Connect(function(ent)
				if Reference[ent] then
					Removed(ent)
				end
				Added(ent)
			end))
			Chams:Clean(vape.Categories.Friends.ColorUpdate.Event:Connect(function()
				for i, v in Reference do
					local color = entitylib.getEntityColor(i)
						or Color3.fromHSV(FillColor.Hue, FillColor.Sat, FillColor.Value)
					if type(v) == 'table' then
						for _, v2 in v do
							v2.Color3 = color
						end
					else
						v.FillColor = color
					end
				end
			end))
			for _, v in entitylib.List do
				if Reference[v] then
					Removed(v)
				end
				Added(v)
			end
		else
			for i in Reference do
				Removed(i)
			end
		end
	end,
	Tooltip = 'Shows players through walls',
    })
    Targets = Chams:CreateTargets({
	Players = true,
	Function = function()
		if Chams.Enabled then
			Chams:Toggle()
			Chams:Toggle()
		end
	end,
    })
    Mode = Chams:CreateDropdown({
	Name = 'Mode',
	List = { 'Highlight', 'BoxHandles' },
	Function = function(val)
		OutlineColor.Object.Visible = val == 'Highlight'
		OutlineTransparency.Object.Visible = val == 'Highlight'
		if Chams.Enabled then
			Chams:Toggle()
			Chams:Toggle()
		end
	end,
    })
    FillColor = Chams:CreateColorSlider({
	Name = 'Colour',
	Function = function(hue, sat, val)
		for i, v in Reference do
			local color = entitylib.getEntityColor(i) or Color3.fromHSV(hue, sat, val)
			if type(v) == 'table' then
				for _, v2 in v do
					v2.Color3 = color
				end
			else
				v.FillColor = color
			end
		end
	end,
    })
    OutlineColor = Chams:CreateColorSlider({
	Name = 'Outline Colour',
	DefaultSat = 0,
	Function = function(hue, sat, val)
		for i, v in Reference do
			if type(v) ~= 'table' then
				v.OutlineColor = Color3.fromHSV(hue, sat, val)
			end
		end
	end,
	Darker = true,
    })
    FillTransparency = Chams:CreateSlider({
	Name = 'Transparency',
	Min = 0,
	Max = 1,
	Default = 0.5,
	Function = function(val)
		for _, v in Reference do
			if type(v) == 'table' then
				for _, v2 in v do
					v2.Transparency = val
				end
			else
				v.FillTransparency = val
			end
		end
	end,
	Decimal = 10,
    })
    OutlineTransparency = Chams:CreateSlider({
	Name = 'Outline Transparency',
	Min = 0,
	Max = 1,
	Default = 0.5,
	Function = function(val)
		for _, v in Reference do
			if type(v) ~= 'table' then
				v.OutlineTransparency = val
			end
		end
	end,
	Decimal = 10,
	Darker = true,
    })
    Walls = Chams:CreateToggle({
	Name = 'Render Walls',
	Function = function(callback)
		for _, v in Reference do
			if type(v) == 'table' then
				for _, v2 in v do
					v2.AlwaysOnTop = callback
				end
			else
				v.DepthMode = Enum.HighlightDepthMode[callback and 'AlwaysOnTop' or 'Occluded']
			end
		end
	end,
	Default = true,
    })
    Teammates = Chams:CreateToggle({
	Name = 'Priority Only',
	Function = function()
		if Chams.Enabled then
			Chams:Toggle()
			Chams:Toggle()
		end
	end,
	Default = true,
	Tooltip = 'Hides teammates and anyone you cannot target',
    })
end)


--@aether-file Render/ESP.lua
run(function()
    local ESP
    local Targets
    local Color
    local Method
    local BoundingBox
    local Filled
    local HealthBar
    local Name
    local DisplayName
    local Background
    local Teammates
    local Distance
    local DistanceLimit
    local Reference = {}
    local methodused

    local function ESPWorldToViewport(pos)
	local newpos = gameCamera:WorldToViewportPoint(pos)
	return Vector2.new(newpos.X, newpos.Y)
    end

    local ESPAdded = {
	Drawing2D = function(ent)
		if not Targets.Players.Enabled and ent.Player then
			return
		end
		if not Targets.NPCs.Enabled and ent.NPC then
			return
		end
		if Teammates.Enabled and not ent.Targetable and not ent.Friend then
			return
		end
		if vape.ThreadFix then
			setthreadidentity(8)
		end
		local EntityESP = {}
		EntityESP.Main = Drawing.new('Square')
		EntityESP.Main.Transparency = BoundingBox.Enabled and 1 or 0
		EntityESP.Main.ZIndex = 2
		EntityESP.Main.Filled = false
		EntityESP.Main.Thickness = 1
		EntityESP.Main.Color = entitylib.getEntityColor(ent) or Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)

		if BoundingBox.Enabled then
			EntityESP.Border = Drawing.new('Square')
			EntityESP.Border.Transparency = 0.35
			EntityESP.Border.ZIndex = 1
			EntityESP.Border.Thickness = 1
			EntityESP.Border.Filled = false
			EntityESP.Border.Color = Color3.new()
			EntityESP.Border2 = Drawing.new('Square')
			EntityESP.Border2.Transparency = 0.35
			EntityESP.Border2.ZIndex = 1
			EntityESP.Border2.Thickness = 1
			EntityESP.Border2.Filled = Filled.Enabled
			EntityESP.Border2.Color = Color3.new()
		end

		if HealthBar.Enabled then
			EntityESP.HealthLine = Drawing.new('Line')
			EntityESP.HealthLine.Thickness = 1
			EntityESP.HealthLine.ZIndex = 2
			EntityESP.HealthLine.Color = Color3.fromHSV(math.clamp(ent.Health / ent.MaxHealth, 0, 1) / 2.5, 0.89, 0.75)
			EntityESP.HealthBorder = Drawing.new('Line')
			EntityESP.HealthBorder.Thickness = 3
			EntityESP.HealthBorder.Transparency = 0.35
			EntityESP.HealthBorder.ZIndex = 1
			EntityESP.HealthBorder.Color = Color3.new()
		end

		if Name.Enabled then
			if Background.Enabled then
				EntityESP.TextBKG = Drawing.new('Square')
				EntityESP.TextBKG.Transparency = 0.35
				EntityESP.TextBKG.ZIndex = 0
				EntityESP.TextBKG.Thickness = 1
				EntityESP.TextBKG.Filled = true
				EntityESP.TextBKG.Color = Color3.new()
			end
			EntityESP.Drop = Drawing.new('Text')
			EntityESP.Drop.Color = Color3.new()
			EntityESP.Drop.Text = ent.Player
					and whitelist:tag(ent.Player, true) .. (DisplayName.Enabled and ent.Player.DisplayName or ent.Player.Name)
				or ent.Character.Name
			EntityESP.Drop.ZIndex = 1
			EntityESP.Drop.Center = true
			EntityESP.Drop.Size = 20
			EntityESP.Text = Drawing.new('Text')
			EntityESP.Text.Text = EntityESP.Drop.Text
			EntityESP.Text.ZIndex = 2
			EntityESP.Text.Color = EntityESP.Main.Color
			EntityESP.Text.Center = true
			EntityESP.Text.Size = 20
		end
		Reference[ent] = EntityESP
	end,
	Drawing3D = function(ent)
		if not Targets.Players.Enabled and ent.Player then
			return
		end
		if not Targets.NPCs.Enabled and ent.NPC then
			return
		end
		if Teammates.Enabled and not ent.Targetable and not ent.Friend then
			return
		end
		if vape.ThreadFix then
			setthreadidentity(8)
		end
		local EntityESP = {}
		EntityESP.Line1 = Drawing.new('Line')
		EntityESP.Line2 = Drawing.new('Line')
		EntityESP.Line3 = Drawing.new('Line')
		EntityESP.Line4 = Drawing.new('Line')
		EntityESP.Line5 = Drawing.new('Line')
		EntityESP.Line6 = Drawing.new('Line')
		EntityESP.Line7 = Drawing.new('Line')
		EntityESP.Line8 = Drawing.new('Line')
		EntityESP.Line9 = Drawing.new('Line')
		EntityESP.Line10 = Drawing.new('Line')
		EntityESP.Line11 = Drawing.new('Line')
		EntityESP.Line12 = Drawing.new('Line')

		local color = entitylib.getEntityColor(ent) or Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
		for _, v in EntityESP do
			v.Thickness = 1
			v.Color = color
		end

		Reference[ent] = EntityESP
	end,
	DrawingSkeleton = function(ent)
		if not Targets.Players.Enabled and ent.Player then
			return
		end
		if not Targets.NPCs.Enabled and ent.NPC then
			return
		end
		if Teammates.Enabled and not ent.Targetable and not ent.Friend then
			return
		end
		if vape.ThreadFix then
			setthreadidentity(8)
		end
		local EntityESP = {}
		EntityESP.Head = Drawing.new('Line')
		EntityESP.HeadFacing = Drawing.new('Line')
		EntityESP.Torso = Drawing.new('Line')
		EntityESP.UpperTorso = Drawing.new('Line')
		EntityESP.LowerTorso = Drawing.new('Line')
		EntityESP.LeftArm = Drawing.new('Line')
		EntityESP.RightArm = Drawing.new('Line')
		EntityESP.LeftLeg = Drawing.new('Line')
		EntityESP.RightLeg = Drawing.new('Line')

		local color = entitylib.getEntityColor(ent) or Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
		for _, v in EntityESP do
			v.Thickness = 2
			v.Color = color
		end

		Reference[ent] = EntityESP
	end,
    }

    local ESPRemoved = {
	Drawing2D = function(ent)
		local EntityESP = Reference[ent]
		if EntityESP then
			if vape.ThreadFix then
				setthreadidentity(8)
			end
			Reference[ent] = nil
			for _, v in EntityESP do
				pcall(function()
					v.Visible = false
					v:Remove()
				end)
			end
		end
	end,
    }
    ESPRemoved.Drawing3D = ESPRemoved.Drawing2D
    ESPRemoved.DrawingSkeleton = ESPRemoved.Drawing2D

    local shownOf = setmetatable({}, {__mode = 'k'})
    local boxOf = setmetatable({}, {__mode = 'k'})
    local function setShown(EntityESP, visible)
	if shownOf[EntityESP] == visible then return end
	shownOf[EntityESP] = visible
	boxOf[EntityESP] = nil
	for _, obj in EntityESP do
		obj.Visible = visible
	end
    end

    local ESPUpdated = {
	Drawing2D = function(ent)
		local EntityESP = Reference[ent]
		if EntityESP then
			if vape.ThreadFix then
				setthreadidentity(8)
			end

			if EntityESP.HealthLine then
				EntityESP.HealthLine.Color =
					Color3.fromHSV(math.clamp(ent.Health / ent.MaxHealth, 0, 1) / 2.5, 0.89, 0.75)
			end

			if EntityESP.Text then
				EntityESP.Text.Text = ent.Player
						and whitelist:tag(ent.Player, true) .. (DisplayName.Enabled and ent.Player.DisplayName or ent.Player.Name)
					or ent.Character.Name
				EntityESP.Drop.Text = EntityESP.Text.Text
				boxOf[EntityESP] = nil
			end
		end
	end,
    }

    local ColorFunc = {
	Drawing2D = function(hue, sat, val)
		local color = Color3.fromHSV(hue, sat, val)
		for i, v in Reference do
			v.Main.Color = entitylib.getEntityColor(i) or color
			if v.Text then
				v.Text.Color = v.Main.Color
			end
		end
	end,
	Drawing3D = function(hue, sat, val)
		local color = Color3.fromHSV(hue, sat, val)
		for i, v in Reference do
			local playercolor = entitylib.getEntityColor(i) or color
			for _, v2 in v do
				v2.Color = playercolor
			end
		end
	end,
    }
    ColorFunc.DrawingSkeleton = ColorFunc.Drawing3D

    local ESPLoop = {
	Drawing2D = function()
		for ent, EntityESP in Reference do
			if Distance.Enabled then
				local distance = entitylib.isAlive
						and (entitylib.character.RootPart.Position - ent.RootPart.Position).Magnitude
					or math.huge
				if distance < DistanceLimit.ValueMin or distance > DistanceLimit.ValueMax then
					setShown(EntityESP, false)
					continue
				end
			end

			local rootPos, rootVis = gameCamera:WorldToViewportPoint(ent.RootPart.Position)
			setShown(EntityESP, rootVis)
			if not rootVis then
				continue
			end

			local halfHeight = math.max(ent.HipHeight + 1, 2.5)
			local topPos = gameCamera:WorldToViewportPoint(ent.RootPart.Position + Vector3.new(0, halfHeight, 0))
			local bottomPos = gameCamera:WorldToViewportPoint(ent.RootPart.Position - Vector3.new(0, halfHeight, 0))
			local sizey = math.max(math.abs(bottomPos.Y - topPos.Y), 2) // 1
			local sizex = math.max(sizey * 0.5, 2) // 1
			local posx, posy = (rootPos.X - (sizex / 2)) // 1, math.min(topPos.Y, bottomPos.Y) // 1
			local health = ent.MaxHealth > 0 and math.floor(math.clamp(ent.Health / ent.MaxHealth, 0, 1) * 100 + 0.5) or 0
			local box = boxOf[EntityESP]
			if box and box[1] == posx and box[2] == posy and box[3] == sizex and box[4] == sizey and box[5] == health then
				continue
			end
			boxOf[EntityESP] = {posx, posy, sizex, sizey, health}
			EntityESP.Main.Position = Vector2.new(posx, posy) // 1
			EntityESP.Main.Size = Vector2.new(sizex, sizey) // 1
			if EntityESP.Border then
				EntityESP.Border.Position = Vector2.new(posx - 1, posy + 1) // 1
				EntityESP.Border.Size = Vector2.new(sizex + 2, sizey - 2) // 1
				EntityESP.Border2.Position = Vector2.new(posx + 1, posy - 1) // 1
				EntityESP.Border2.Size = Vector2.new(sizex - 2, sizey + 2) // 1
			end

			if EntityESP.HealthLine then
				local healthposy = sizey * math.clamp(ent.Health / ent.MaxHealth, 0, 1)
				EntityESP.HealthLine.Visible = ent.Health > 0
				EntityESP.HealthLine.From = Vector2.new(posx - 6, posy + (sizey - (sizey - healthposy))) // 1
				EntityESP.HealthLine.To = Vector2.new(posx - 6, posy) // 1
				EntityESP.HealthBorder.From = Vector2.new(posx - 6, posy + 1) // 1
				EntityESP.HealthBorder.To = Vector2.new(posx - 6, (posy + sizey) - 1) // 1
			end

			if EntityESP.Text then
				EntityESP.Text.Position = Vector2.new(posx + (sizex / 2), posy + (sizey - 28)) // 1
				EntityESP.Drop.Position = EntityESP.Text.Position + Vector2.new(1, 1)
				if EntityESP.TextBKG then
					EntityESP.TextBKG.Size = EntityESP.Text.TextBounds + Vector2.new(8, 4)
					EntityESP.TextBKG.Position = EntityESP.Text.Position
						- Vector2.new(4 + (EntityESP.Text.TextBounds.X / 2), 0)
				end
			end
		end
	end,
	Drawing3D = function()
		for ent, EntityESP in Reference do
			if Distance.Enabled then
				local distance = entitylib.isAlive
						and (entitylib.character.RootPart.Position - ent.RootPart.Position).Magnitude
					or math.huge
				if distance < DistanceLimit.ValueMin or distance > DistanceLimit.ValueMax then
					setShown(EntityESP, false)
					continue
				end
			end

			local _, rootVis = gameCamera:WorldToViewportPoint(ent.RootPart.Position)
			setShown(EntityESP, rootVis)
			if not rootVis then
				continue
			end

			local point1 = ESPWorldToViewport(ent.RootPart.Position + Vector3.new(1.5, ent.HipHeight, 1.5))
			local point2 = ESPWorldToViewport(ent.RootPart.Position + Vector3.new(1.5, -ent.HipHeight, 1.5))
			local point3 = ESPWorldToViewport(ent.RootPart.Position + Vector3.new(-1.5, ent.HipHeight, 1.5))
			local point4 = ESPWorldToViewport(ent.RootPart.Position + Vector3.new(-1.5, -ent.HipHeight, 1.5))
			local point5 = ESPWorldToViewport(ent.RootPart.Position + Vector3.new(1.5, ent.HipHeight, -1.5))
			local point6 = ESPWorldToViewport(ent.RootPart.Position + Vector3.new(1.5, -ent.HipHeight, -1.5))
			local point7 = ESPWorldToViewport(ent.RootPart.Position + Vector3.new(-1.5, ent.HipHeight, -1.5))
			local point8 = ESPWorldToViewport(ent.RootPart.Position + Vector3.new(-1.5, -ent.HipHeight, -1.5))
			EntityESP.Line1.From = point1
			EntityESP.Line1.To = point2
			EntityESP.Line2.From = point3
			EntityESP.Line2.To = point4
			EntityESP.Line3.From = point5
			EntityESP.Line3.To = point6
			EntityESP.Line4.From = point7
			EntityESP.Line4.To = point8
			EntityESP.Line5.From = point1
			EntityESP.Line5.To = point3
			EntityESP.Line6.From = point1
			EntityESP.Line6.To = point5
			EntityESP.Line7.From = point5
			EntityESP.Line7.To = point7
			EntityESP.Line8.From = point7
			EntityESP.Line8.To = point3
			EntityESP.Line9.From = point2
			EntityESP.Line9.To = point4
			EntityESP.Line10.From = point2
			EntityESP.Line10.To = point6
			EntityESP.Line11.From = point6
			EntityESP.Line11.To = point8
			EntityESP.Line12.From = point8
			EntityESP.Line12.To = point4
		end
	end,
	DrawingSkeleton = function()
		for ent, EntityESP in Reference do
			if Distance.Enabled then
				local distance = entitylib.isAlive
						and (entitylib.character.RootPart.Position - ent.RootPart.Position).Magnitude
					or math.huge
				if distance < DistanceLimit.ValueMin or distance > DistanceLimit.ValueMax then
					setShown(EntityESP, false)
					continue
				end
			end

			local _, rootVis = gameCamera:WorldToViewportPoint(ent.RootPart.Position)
			setShown(EntityESP, rootVis)
			if not rootVis then
				continue
			end

			local rigcheck = ent.Humanoid.RigType == Enum.HumanoidRigType.R6
			pcall(function()
				local offset = rigcheck and CFrame.new(0, -0.8, 0) or CFrame.identity
				local head = ESPWorldToViewport((ent.Head.CFrame).p)
				local headfront = ESPWorldToViewport((ent.Head.CFrame * CFrame.new(0, 0, -0.5)).p)
				local toplefttorso = ESPWorldToViewport(
					(ent.Character[(rigcheck and 'Torso' or 'UpperTorso')].CFrame * CFrame.new(-1.5, 0.8, 0)).p
				)
				local toprighttorso = ESPWorldToViewport(
					(ent.Character[(rigcheck and 'Torso' or 'UpperTorso')].CFrame * CFrame.new(1.5, 0.8, 0)).p
				)
				local toptorso = ESPWorldToViewport(
					(ent.Character[(rigcheck and 'Torso' or 'UpperTorso')].CFrame * CFrame.new(0, 0.8, 0)).p
				)
				local bottomtorso = ESPWorldToViewport(
					(ent.Character[(rigcheck and 'Torso' or 'UpperTorso')].CFrame * CFrame.new(0, -0.8, 0)).p
				)
				local bottomlefttorso = ESPWorldToViewport(
					(ent.Character[(rigcheck and 'Torso' or 'UpperTorso')].CFrame * CFrame.new(-0.5, -0.8, 0)).p
				)
				local bottomrighttorso = ESPWorldToViewport(
					(ent.Character[(rigcheck and 'Torso' or 'UpperTorso')].CFrame * CFrame.new(0.5, -0.8, 0)).p
				)
				local leftarm =
					ESPWorldToViewport((ent.Character[(rigcheck and 'Left Arm' or 'LeftHand')].CFrame * offset).p)
				local rightarm =
					ESPWorldToViewport((ent.Character[(rigcheck and 'Right Arm' or 'RightHand')].CFrame * offset).p)
				local leftleg =
					ESPWorldToViewport((ent.Character[(rigcheck and 'Left Leg' or 'LeftFoot')].CFrame * offset).p)
				local rightleg =
					ESPWorldToViewport((ent.Character[(rigcheck and 'Right Leg' or 'RightFoot')].CFrame * offset).p)
				EntityESP.Head.From = toptorso
				EntityESP.Head.To = head
				EntityESP.HeadFacing.From = head
				EntityESP.HeadFacing.To = headfront
				EntityESP.UpperTorso.From = toplefttorso
				EntityESP.UpperTorso.To = toprighttorso
				EntityESP.Torso.From = toptorso
				EntityESP.Torso.To = bottomtorso
				EntityESP.LowerTorso.From = bottomlefttorso
				EntityESP.LowerTorso.To = bottomrighttorso
				EntityESP.LeftArm.From = toplefttorso
				EntityESP.LeftArm.To = leftarm
				EntityESP.RightArm.From = toprighttorso
				EntityESP.RightArm.To = rightarm
				EntityESP.LeftLeg.From = bottomlefttorso
				EntityESP.LeftLeg.To = leftleg
				EntityESP.RightLeg.From = bottomrighttorso
				EntityESP.RightLeg.To = rightleg
			end)
		end
	end,
    }

    ESP = vape.Categories.Render:CreateModule({
	Name = 'ESP',
	Function = function(callback)
		if callback then
			methodused = 'Drawing' .. Method.Value
			if ESPRemoved[methodused] then
				ESP:Clean(entitylib.Events.EntityRemoved:Connect(ESPRemoved[methodused]))
			end
			if ESPAdded[methodused] then
				for _, v in entitylib.List do
					if Reference[v] then
						ESPRemoved[methodused](v)
					end
					ESPAdded[methodused](v)
				end
				ESP:Clean(entitylib.Events.EntityAdded:Connect(function(ent)
					if Reference[ent] then
						ESPRemoved[methodused](ent)
					end
					ESPAdded[methodused](ent)
				end))
			end
			if ESPUpdated[methodused] then
				ESP:Clean(entitylib.Events.EntityUpdated:Connect(ESPUpdated[methodused]))
				for _, v in entitylib.List do
					ESPUpdated[methodused](v)
				end
			end
			if ColorFunc[methodused] then
				ESP:Clean(vape.Categories.Friends.ColorUpdate.Event:Connect(function()
					ColorFunc[methodused](Color.Hue, Color.Sat, Color.Value)
				end))
			end
			if ESPLoop[methodused] then
				ESP:Clean(runService.RenderStepped:Connect(ESPLoop[methodused]))
			end
		else
			if ESPRemoved[methodused] then
				for i in Reference do
					ESPRemoved[methodused](i)
				end
			end
		end
	end,
	Tooltip = 'Shows players through walls',
    })
    Targets = ESP:CreateTargets({
	Players = true,
	Function = function()
		if ESP.Enabled then
			ESP:Toggle()
			ESP:Toggle()
		end
	end,
    })
    Method = ESP:CreateDropdown({
	Name = 'Mode',
	List = { '2D', '3D', 'Skeleton' },
	Function = function(val)
		if ESP.Enabled then
			ESP:Toggle()
			ESP:Toggle()
		end
		BoundingBox.Object.Visible = (val == '2D')
		Filled.Object.Visible = (val == '2D')
		HealthBar.Object.Visible = (val == '2D')
		Name.Object.Visible = (val == '2D')
		DisplayName.Object.Visible = Name.Object.Visible and Name.Enabled
		Background.Object.Visible = Name.Object.Visible and Name.Enabled
	end,
    })
    Color = ESP:CreateColorSlider({
	Name = 'Player Colour',
	Function = function(hue, sat, val)
		if ESP.Enabled and ColorFunc[methodused] then
			ColorFunc[methodused](hue, sat, val)
		end
	end,
    })
    BoundingBox = ESP:CreateToggle({
	Name = 'Bounding Box',
	Function = function()
		if ESP.Enabled then
			ESP:Toggle()
			ESP:Toggle()
		end
	end,
	Default = true,
	Darker = true,
    })
    Filled = ESP:CreateToggle({
	Name = 'Filled',
	Function = function()
		if ESP.Enabled then
			ESP:Toggle()
			ESP:Toggle()
		end
	end,
	Darker = true,
    })
    HealthBar = ESP:CreateToggle({
	Name = 'Health Bar',
	Function = function()
		if ESP.Enabled then
			ESP:Toggle()
			ESP:Toggle()
		end
	end,
	Darker = true,
    })
    Name = ESP:CreateToggle({
	Name = 'Name',
	Function = function(callback)
		if ESP.Enabled then
			ESP:Toggle()
			ESP:Toggle()
		end
		local visible = callback and Method.Value == '2D'
		DisplayName.Object.Visible = visible
		Background.Object.Visible = visible
	end,
	Darker = true,
    })
    DisplayName = ESP:CreateToggle({
	Name = 'Use Displayname',
	Function = function()
		if ESP.Enabled then
			ESP:Toggle()
			ESP:Toggle()
		end
	end,
	Default = true,
	Darker = true,
	Visible = function() return Method and Method.Value == '2D' and Name and Name.Enabled end,
    })
    Background = ESP:CreateToggle({
	Name = 'Show Background',
	Function = function()
		if ESP.Enabled then
			ESP:Toggle()
			ESP:Toggle()
		end
	end,
	Darker = true,
	Visible = function() return Method and Method.Value == '2D' and Name and Name.Enabled end,
    })
    Teammates = ESP:CreateToggle({
	Name = 'Priority Only',
	Function = function()
		if ESP.Enabled then
			ESP:Toggle()
			ESP:Toggle()
		end
	end,
	Default = true,
	Tooltip = 'Hides teammates and anyone you cannot target',
    })
    Distance = ESP:CreateGroup({
	Name = 'Distance Check',
    })
    DistanceLimit = Distance:CreateTwoSlider({
	Name = 'Player Distance',
	Min = 0,
	Max = 256,
	DefaultMin = 0,
	DefaultMax = 64,
	Darker = true,
    })
end)


--@aether-file Render/SkeletonESP.lua
run(function()
	local SkeletonESP
	local Targets
	local Color
	local TeamColor
	local Thickness
	local Transparency
	local DistanceLimit
	local PriorityOnly
	local Reference = {}

	local R15 = {
		{'Head', 'UpperTorso'}, {'UpperTorso', 'LowerTorso'},
		{'UpperTorso', 'LeftUpperArm'}, {'LeftUpperArm', 'LeftLowerArm'}, {'LeftLowerArm', 'LeftHand'},
		{'UpperTorso', 'RightUpperArm'}, {'RightUpperArm', 'RightLowerArm'}, {'RightLowerArm', 'RightHand'},
		{'LowerTorso', 'LeftUpperLeg'}, {'LeftUpperLeg', 'LeftLowerLeg'}, {'LeftLowerLeg', 'LeftFoot'},
		{'LowerTorso', 'RightUpperLeg'}, {'RightUpperLeg', 'RightLowerLeg'}, {'RightLowerLeg', 'RightFoot'}
	}
	local R6 = {
		{'Head', Vector3.zero, 'Torso', Vector3.new(0, 1, 0)},
		{'Torso', Vector3.new(0, 1, 0), 'Torso', Vector3.new(0, -1, 0)},
		{'Torso', Vector3.new(-1, 1, 0), 'Left Arm', Vector3.new(0, -1, 0)},
		{'Torso', Vector3.new(1, 1, 0), 'Right Arm', Vector3.new(0, -1, 0)},
		{'Torso', Vector3.new(-0.5, -1, 0), 'Left Leg', Vector3.new(0, -1, 0)},
		{'Torso', Vector3.new(0.5, -1, 0), 'Right Leg', Vector3.new(0, -1, 0)}
	}

	local function lineColor(ent)
		if TeamColor.Enabled and ent.Player and ent.Player.Team then
			return ent.Player.TeamColor.Color
		end
		return entitylib.getEntityColor(ent) or Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
	end

	local function Removed(ent)
		local data = Reference[ent]
		if not data then return end
		Reference[ent] = nil
		if vape.ThreadFix then
			setthreadidentity(8)
		end
		for _, line in data.Lines do
			pcall(function()
				line.Visible = false
				line:Remove()
			end)
		end
	end

	local function Added(ent)
		if not Targets.Players.Enabled and ent.Player then return end
		if not Targets.NPCs.Enabled and ent.NPC then return end
		if PriorityOnly.Enabled and not ent.Targetable and not ent.Friend then return end
		if vape.ThreadFix then
			setthreadidentity(8)
		end
		local rig = ent.Humanoid and ent.Humanoid.RigType == Enum.HumanoidRigType.R6 and R6 or R15
		local data = {Rig = rig, Lines = {}, Parts = {}, Shown = false}
		local colour = lineColor(ent)
		for i = 1, #rig do
			local line = Drawing.new('Line')
			line.Thickness = Thickness.Value
			line.Transparency = 1 - Transparency.Value
			line.Color = colour
			line.Visible = false
			data.Lines[i] = line
		end
		Reference[ent] = data
	end

	local function part(ent, data, name)
		local cached = data.Parts[name]
		if cached and cached.Parent then
			return cached
		end
		cached = ent.Character and ent.Character:FindFirstChild(name)
		data.Parts[name] = cached
		return cached
	end

	local function hide(data)
		if data.Shown then
			data.Shown = false
			for _, line in data.Lines do
				line.Visible = false
			end
		end
	end

	local function Loop()
		local origin = entitylib.isAlive and entitylib.character.RootPart.Position
		local limit = DistanceLimit.Value
		for ent, data in Reference do
			local root = ent.RootPart
			if not root or not root.Parent or (limit > 0 and origin and (root.Position - origin).Magnitude > limit) then
				hide(data)
				continue
			end
			local _, onScreen = gameCamera:WorldToViewportPoint(root.Position)
			if not onScreen then
				hide(data)
				continue
			end
			data.Shown = true
			local rig = data.Rig
			for i, bone in rig do
				local line = data.Lines[i]
				local a, b, fromPos, toPos
				if rig == R6 then
					a, b = part(ent, data, bone[1]), part(ent, data, bone[3])
					fromPos = a and (a.CFrame * bone[2])
					toPos = b and (b.CFrame * bone[4])
				else
					a, b = part(ent, data, bone[1]), part(ent, data, bone[2])
					fromPos, toPos = a and a.Position, b and b.Position
				end
				if fromPos and toPos then
					local p1, v1 = gameCamera:WorldToViewportPoint(fromPos)
					local p2, v2 = gameCamera:WorldToViewportPoint(toPos)
					if v1 or v2 then
						line.From = Vector2.new(p1.X, p1.Y)
						line.To = Vector2.new(p2.X, p2.Y)
						if not line.Visible then line.Visible = true end
						continue
					end
				end
				if line.Visible then line.Visible = false end
			end
		end
	end

	local function restyle()
		for ent, data in Reference do
			local colour = lineColor(ent)
			for _, line in data.Lines do
				line.Color = colour
				line.Thickness = Thickness.Value
				line.Transparency = 1 - Transparency.Value
			end
		end
	end

	local function restart()
		if SkeletonESP.Enabled then
			SkeletonESP:Toggle()
			SkeletonESP:Toggle()
		end
	end

	SkeletonESP = vape.Categories.Render:CreateModule({
		Name = 'SkeletonESP',
		Function = function(callback)
			if callback then
				for _, v in entitylib.List do
					Added(v)
				end
				SkeletonESP:Clean(entitylib.Events.EntityAdded:Connect(function(ent)
					Removed(ent)
					Added(ent)
				end))
				SkeletonESP:Clean(entitylib.Events.EntityRemoved:Connect(Removed))
				SkeletonESP:Clean(vape.Categories.Friends.ColorUpdate.Event:Connect(restyle))
				SkeletonESP:Clean(runService.RenderStepped:Connect(Loop))
			else
				for ent in Reference do
					Removed(ent)
				end
			end
		end,
		Tooltip = 'Shows player skeletons through walls'
	})
	Targets = SkeletonESP:CreateTargets({
		Players = true,
		Function = restart
	})
	Color = SkeletonESP:CreateColorSlider({
		Name = 'Colour',
		Function = function()
			if SkeletonESP.Enabled then restyle() end
		end
	})
	TeamColor = SkeletonESP:CreateToggle({
		Name = 'Team colour',
		Tooltip = 'Uses each player\'s team colour instead of the colour above',
		Function = function()
			if SkeletonESP.Enabled then restyle() end
		end
	})
	Thickness = SkeletonESP:CreateSlider({
		Name = 'Thickness',
		Min = 1,
		Max = 5,
		Default = 1.5,
		Decimal = 10,
		Function = function()
			if SkeletonESP.Enabled then restyle() end
		end
	})
	Transparency = SkeletonESP:CreateSlider({
		Name = 'Transparency',
		Min = 0,
		Max = 1,
		Decimal = 100,
		Function = function()
			if SkeletonESP.Enabled then restyle() end
		end
	})
	DistanceLimit = SkeletonESP:CreateSlider({
		Name = 'Distance limit',
		Min = 0,
		Max = 1000,
		Default = 0,
		Suffix = function(val)
			return val == 0 and 'off' or 'studs'
		end,
		Tooltip = 'Hides skeletons further away than this'
	})
	PriorityOnly = SkeletonESP:CreateToggle({
		Name = 'Priority Only',
		Function = restart,
		Tooltip = 'Hides teammates and anyone you cannot target'
	})
end)


--@aether-file Render/Fullbright.lua
run(function()
    local Fullbright
    local Mode
    local oldsettings = {}
    local wanted = {
        Ambient = Color3.new(1, 1, 1),
        OutdoorAmbient = Color3.new(1, 1, 1),
        Brightness = 3
    }

    local function apply()
        for prop, value in wanted do
            if lightingService[prop] ~= value then
                lightingService[prop] = value
            end
        end
    end

    Fullbright = vape.Categories.Render:CreateModule({
        Name = 'Fullbright',
        Function = function(callback)
            if callback then
                if Mode.Value == 'Lighting' then
                    for prop in wanted do
                        oldsettings[prop] = lightingService[prop]
                        Fullbright:Clean(lightingService:GetPropertyChangedSignal(prop):Connect(function()
                            local current = lightingService[prop]
                            if current == wanted[prop] then return end
                            oldsettings[prop] = current
                            lightingService[prop] = wanted[prop]
                        end))
                    end
                    apply()
                else
                    local inst
                    repeat
                        local root = entitylib.isAlive and entitylib.character.RootPart or nil
                        if not inst or (inst.Parent ~= root and not pcall(function() inst.Parent = root end)) then
                            inst = Instance.new('PointLight')
                            inst.Range = 1000
                            Fullbright:Clean(inst)
                            pcall(function() inst.Parent = root end)
                        end
                        task.wait(0.1)
                    until not Fullbright.Enabled
                end
            else
                for i, v in oldsettings do
                    lightingService[i] = v
                end
                table.clear(oldsettings)
            end
        end,
        Tooltip = 'Brightens the world around you'
    })
    Mode = Fullbright:CreateDropdown({
        Name = 'Mode',
        List = {'Lighting', 'PointLight'},
        Function = function()
            if Fullbright.Enabled then
                Fullbright:Toggle()
                Fullbright:Toggle()
            end
        end,
        Tooltip = 'Lighting - brightens the whole world\nPointLight - a light that follows your character'
    })
end)


--@aether-file Render/BetterLighting.lua
run(function()
	local Lighting = lightingService
	local RunService = runService
	local BetterLighting
	local DayAmount
	local NightAmount
	local Balance
	local Grading
	local Haze
	local Bloom
	local SunRays
	local Cycle
	local CycleLength
	local NightSpeed
	local Created: {Instance} = {}
	local Drives: {any} = {}
	local Weights: {number} = {0, 0, 0, 0}
	local Targets: {number} = {0, 0, 0, 0}
	local Names: {string} = {"Day", "Dawn", "Dusk", "Night"}
	local Amount: number = 0
	local Fade: number = 0
	local Stamp: number = 0
	local Dirty: boolean = false
	local Clock: number?
	local OldClock: number?
	local Written: number?
	local Watched: {[string]: boolean} = {Atmosphere = true, BloomEffect = true, SunRaysEffect = true}
	local FullbrightOwned: {[string]: boolean} = {Brightness = true, Ambient = true, OutdoorAmbient = true}
	local Properties: {[string]: {string}} = {
		Lighting = {"Brightness", "ExposureCompensation", "Ambient", "OutdoorAmbient", "ShadowSoftness"},
		Atmosphere = {"Color", "Decay", "Glare", "Haze"},
		Grade = {"Brightness", "Contrast", "Saturation", "TintColor"},
		Bloom = {"Intensity", "Size", "Threshold"},
		Rays = {"Intensity", "Spread"}
	}
	local Neutral = {
		Grade = {Brightness = 0, Contrast = 0, Saturation = 0, TintColor = Color3.new(1, 1, 1)},
		Bloom = {Intensity = 0, Size = 24, Threshold = 2},
		Rays = {Intensity = 0, Spread = 0.8}
	}
	local Presets = {
		Day = {
			Lighting = {
				Brightness = {Scale = 1.05},
				ExposureCompensation = {Add = 0.05},
				Ambient = {Tone = Color3.fromRGB(150, 165, 195), Amount = 0.3, Scale = 0.92, Max = 0.6},
				OutdoorAmbient = {Tone = Color3.fromRGB(155, 175, 210), Amount = 0.3, Scale = 0.92, Max = 0.7}
			},
			Atmosphere = {
				Color = {Tone = Color3.fromRGB(178, 198, 226), Amount = 0.3, Scale = 1, Max = 1},
				Decay = {Tone = Color3.fromRGB(150, 135, 130), Amount = 0.3, Scale = 1, Max = 1},
				Glare = {Min = 0.2}
			},
			Grade = {Brightness = 0, Contrast = 0.07, Saturation = 0.08, TintColor = Color3.fromRGB(255, 249, 240)},
			Bloom = {Intensity = 0.25, Size = 24, Threshold = 1.6},
			Rays = {Intensity = 0.06, Spread = 0.8}
		},
		Dawn = {
			Lighting = {
				Brightness = {Scale = 0.98, Max = 3.5},
				ExposureCompensation = {Add = 0.06},
				Ambient = {Tone = Color3.fromRGB(170, 160, 205), Amount = 0.2, Scale = 0.95, Max = 0.52},
				OutdoorAmbient = {Tone = Color3.fromRGB(195, 175, 210), Amount = 0.2, Scale = 0.95, Max = 0.64},
				ShadowSoftness = {Add = 0.1, Max = 1}
			},
			Atmosphere = {
				Color = {Tone = Color3.fromRGB(218, 202, 228), Amount = 0.3, Scale = 1, Max = 1},
				Decay = {Tone = Color3.fromRGB(228, 165, 150), Amount = 0.35, Scale = 1, Max = 1},
				Glare = {Min = 0.35}
			},
			Grade = {Brightness = 0, Contrast = 0.05, Saturation = -0.02, TintColor = Color3.fromRGB(251, 244, 247)},
			Bloom = {Intensity = 0.28, Size = 26, Threshold = 1.5},
			Rays = {Intensity = 0.08, Spread = 0.85}
		},
		Dusk = {
			Lighting = {
				Brightness = {Scale = 0.97, Max = 3.5},
				ExposureCompensation = {Add = 0.08},
				Ambient = {Tone = Color3.fromRGB(190, 150, 130), Amount = 0.15, Scale = 0.97, Max = 0.5},
				OutdoorAmbient = {Tone = Color3.fromRGB(205, 160, 130), Amount = 0.15, Scale = 0.97, Max = 0.62},
				ShadowSoftness = {Add = 0.1, Max = 1}
			},
			Atmosphere = {
				Color = {Tone = Color3.fromRGB(232, 196, 170), Amount = 0.3, Scale = 1, Max = 1},
				Decay = {Tone = Color3.fromRGB(235, 150, 90), Amount = 0.4, Scale = 1, Max = 1},
				Glare = {Min = 0.5}
			},
			Grade = {Brightness = 0, Contrast = 0.06, Saturation = 0, TintColor = Color3.fromRGB(255, 243, 232)},
			Bloom = {Intensity = 0.3, Size = 28, Threshold = 1.4},
			Rays = {Intensity = 0.1, Spread = 0.9}
		},
		Night = {
			Lighting = {
				Brightness = {Scale = 0.85, Max = 1.7},
				ExposureCompensation = {Add = 0.3},
				Ambient = {Tone = Color3.fromRGB(45, 60, 110), Amount = 0.8, Scale = 0.9, Max = 0.33},
				OutdoorAmbient = {Tone = Color3.fromRGB(70, 90, 150), Amount = 0.8, Scale = 0.85, Max = 0.47},
				ShadowSoftness = {Add = 0.15, Max = 1}
			},
			Atmosphere = {
				Color = {Tone = Color3.fromRGB(50, 62, 100), Amount = 0.8, Scale = 0.3, Max = 0.2},
				Decay = {Tone = Color3.fromRGB(25, 32, 56), Amount = 0.6, Scale = 0.3, Max = 0.15},
				Glare = {Min = 0.1},
				Haze = {Min = 0.35}
			},
			Grade = {Brightness = 0, Contrast = 0.1, Saturation = -0.12, TintColor = Color3.fromRGB(205, 220, 255)},
			Bloom = {Intensity = 1.2, Size = 36, Threshold = 0.8},
			Rays = {Intensity = 0, Spread = 0.8}
		}
	}

	local function Luma(Color: Color3): number
		return Color.R * 0.2126 + Color.G * 0.7152 + Color.B * 0.0722
	end

	local function Smooth(Low: number, High: number, Value: number): number
		local Alpha: number = math.clamp((Value - Low) / (High - Low), 0, 1)
		return Alpha * Alpha * (3 - 2 * Alpha)
	end

	local function Lerp(From: any, To: any, Alpha: number): any
		if typeof(From) == "Color3" then
			return From:Lerp(To, Alpha)
		end

		return From + (To - From) * Alpha
	end

	local function Same(A: any, B: any): boolean
		if typeof(A) == "Color3" then
			return math.abs(A.R - B.R) < 0.008 and math.abs(A.G - B.G) < 0.008 and math.abs(A.B - B.B) < 0.008
		end

		return math.abs(A - B) < 0.002
	end

	local function Grade(Base: any, Spec: any): any
		if Spec == nil then
			return Base
		end

		if typeof(Spec) ~= "table" then
			return Spec
		end

		if typeof(Base) == "Color3" then
			local Toned: Color3 = Base:Lerp(Spec.Tone, Spec.Amount)
			local Current: number = Luma(Toned)
			if Current < 0.0001 then
				return Toned
			end

			local Factor: number = math.min(Luma(Base) * Spec.Scale, Spec.Max) / Current
			return Color3.new(math.min(Toned.R * Factor, 1), math.min(Toned.G * Factor, 1), math.min(Toned.B * Factor, 1))
		end

		return math.clamp(Base * (Spec.Scale or 1) + (Spec.Add or 0), Spec.Min or -math.huge, Spec.Max or math.huge)
	end

	local function SetWeights(Elevation: number, Morning: boolean, Blend: number): boolean
		local Light: number = Smooth(-0.1, 0.2, Elevation)
		local Warm: number = math.exp(-(((Elevation - 0.02) / 0.15) ^ 2))
		Targets[1] = (1 - Warm) * Light
		Targets[2] = Morning and Warm or 0
		Targets[3] = Morning and 0 or Warm
		Targets[4] = (1 - Warm) * (1 - Light)

		local Moved: boolean = false
		for i: number = 1, 4 do
			local Weight: number = Weights[i] + (Targets[i] - Weights[i]) * Blend
			if math.abs(Targets[i] - Weight) < 0.0005 then
				Weight = Targets[i]
			end

			if Weight ~= Weights[i] then
				Weights[i] = Weight
				Moved = true
			end
		end

		return Moved
	end

	local function GetAmount(): number
		local Day: number = DayAmount.Value / 100
		local Night: number = NightAmount.Value / 100
		local Twilight: number = Weights[2] + Weights[3]
		return (Weights[1] * Day + Twilight * (Day + Night) / 2 + Weights[4] * Night) * Smooth(0, 1, Fade)
	end

	local function Mix(Drive: any): any
		local Mixed: any
		local Total: number = 0
		for i: number, Name: string in Names do
			local Weight: number = Weights[i]
			if Weight > 0 then
				local Value: any = Grade(Drive.Base, Presets[Name][Drive.Group][Drive.Property])
				Total += Weight
				if Mixed == nil then
					Mixed = Value
				else
					Mixed = Lerp(Mixed, Value, Weight / Total)
				end
			end
		end

		if Mixed == nil then
			return Drive.Base
		end

		return Lerp(Drive.Base, Mixed, Amount)
	end

	local function Step(Drive: any)
		local Object: Instance = Drive.Object
		local Property: string = Drive.Property
		local Current: any = Object[Property]
		local Rebased: boolean = Drive.Neutral == nil and (Drive.Written == nil or not Same(Current, Drive.Written))
		if Rebased then
			Drive.Base = Current
		end

		if Rebased or Drive.Stamp ~= Stamp then
			Drive.Stamp = Stamp
			Drive.Goal = Mix(Drive)
			Drive.Written = Drive.Goal
		end

		if not Same(Current, Drive.Goal) then
			Object[Property] = Drive.Goal
		end
	end

	local function StopClock()
		if Written ~= nil and OldClock ~= nil and math.abs(Lighting.ClockTime - Written) < 0.05 then
			Lighting.ClockTime = OldClock
		end

		Clock, OldClock, Written = nil, nil, nil
	end

	local function StepClock(Delta: number, Elevation: number)
		local Timer: any = vape.Legit.Modules.TimeChanger
		if Timer and Timer.Enabled then
			Clock = nil
			return
		end

		local Current: number = Clock or Lighting.ClockTime
		OldClock = OldClock or Current

		local Speed: number = Lerp(NightSpeed.Value, 1, Smooth(-0.15, 0.05, Elevation))
		local Next: number = (Current + Delta * 24 / (CycleLength.Value * 60) * Speed) % 24
		Clock = Next
		if not Written or math.abs(Next - Written) > 0.003 then
			Written = Next
			Lighting.ClockTime = Next
		end
	end

	local function Restore()
		for _, Drive: any in Drives do
			if Drive.Neutral == nil and Drive.Written ~= nil and Drive.Object.Parent ~= nil and Same(Drive.Object[Drive.Property], Drive.Written) then
				Drive.Object[Drive.Property] = Drive.Base
			end
		end
		table.clear(Drives)

		for _, v: Instance in Created do
			v:Destroy()
		end
		table.clear(Created)
	end

	local function Make(Class: string, Values: {[string]: any}): Instance
		local Object: Instance = Instance.new(Class)
		for Property: string, Value: any in Values do
			Object[Property] = Value
		end
		table.insert(Created, Object)
		Object.Parent = Lighting
		return Object
	end

	local function Attach(Object: Instance, Group: string, Owned: boolean?)
		for _, Property: string in Properties[Group] do
			local Start: any = Owned and Neutral[Group][Property] or nil
			table.insert(Drives, {Object = Object, Group = Group, Property = Property, Neutral = Start, Base = Start})
		end
	end

	local function Foreign(Class: string): boolean
		for _, v: Instance in Lighting:GetChildren() do
			if v:IsA(Class) and not table.find(Created, v) then
				return true
			end
		end

		return false
	end

	local function Setup()
		Restore()

		if Balance.Enabled then
			Attach(Lighting, "Lighting")
		end

		if Haze.Enabled then
			local Fog: Instance? = Lighting:FindFirstChildOfClass("Atmosphere")
			if not Fog and Lighting.FogEnd > 50000 then
				Fog = Make("Atmosphere", {
					Density = 0.3,
					Offset = 0,
					Color = Color3.fromRGB(199, 199, 199),
					Decay = Color3.fromRGB(106, 112, 125),
					Glare = 0,
					Haze = 0
				})
			end

			if Fog then
				Attach(Fog, "Atmosphere")
			end
		end

		if Grading.Enabled then
			Attach(Make("ColorCorrectionEffect", Neutral.Grade), "Grade", true)
		end

		if Bloom.Enabled and not Foreign("BloomEffect") then
			Attach(Make("BloomEffect", Neutral.Bloom), "Bloom", true)
		end

		if SunRays.Enabled and not Foreign("SunRaysEffect") then
			Attach(Make("SunRaysEffect", Neutral.Rays), "Rays", true)
		end
	end

	local function Reload()
		if BetterLighting.Enabled then
			Setup()
		end
	end

	local function Changed(Child: Instance)
		if Watched[Child.ClassName] and not table.find(Created, Child) then
			Dirty = true
		end
	end

	local function Update(Delta: number)
		if Dirty then
			Dirty = false
			Setup()
		end

		local Blend: number = Fade == 0 and 1 or 1 - math.exp(-Delta * 4)
		Fade = math.min(Fade + Delta / 1.2, 1)

		local Elevation: number = Lighting:GetSunDirection().Y
		if Cycle.Enabled then
			StepClock(Delta, Elevation)
		end

		local Moved: boolean = SetWeights(Elevation, Lighting.ClockTime < 12, Blend)
		local Goal: number = GetAmount()
		if Moved or Goal ~= Amount then
			Amount = Goal
			Stamp += 1
		end

		local Bright: any = vape.Modules.Fullbright
		local Locked: boolean = Bright ~= nil and Bright.Enabled
		for _, Drive: any in Drives do
			if not (Locked and Drive.Object == Lighting and FullbrightOwned[Drive.Property]) then
				Step(Drive)
			end
		end
	end

	BetterLighting = vape.Categories.Render:CreateModule({
		Name = "BetterLighting",
		Function = function(Callback: boolean)
			if not Callback or not BetterLighting.Enabled then
				return
			end

			Fade = 0
			Dirty = false
			BetterLighting:Clean(Restore)
			BetterLighting:Clean(StopClock)
			Setup()
			BetterLighting:Clean(Lighting.ChildAdded:Connect(Changed))
			BetterLighting:Clean(Lighting.ChildRemoved:Connect(Changed))
			BetterLighting:Clean(RunService.RenderStepped:Connect(Update))
		end,
		Tooltip = "Cleaner, more realistic lighting that follows the time of day"
	})

	DayAmount = BetterLighting:CreateSlider({
		Name = "Day",
		Min = 0,
		Max = 100,
		Default = 100,
		Suffix = "%",
		Tooltip = "How strongly the daytime look is applied"
	})
	NightAmount = BetterLighting:CreateSlider({
		Name = "Night",
		Min = 0,
		Max = 100,
		Default = 100,
		Suffix = "%",
		Tooltip = "How strongly the nighttime look is applied"
	})
	local LightEffects
	LightEffects = BetterLighting:CreateMultiDropdown({
		Name = 'Effects',
		List = {'Light balance', 'Color grade', 'Haze', 'Bloom', 'Sun rays'},
		Default = {'Light balance', 'Color grade', 'Haze', 'Bloom', 'Sun rays'},
		Tooltip = 'Which lighting effects are added'
	})
	Balance = setmetatable({}, {__index = function(_, key) if key == 'Enabled' then return LightEffects:Has('Light balance') end end})
	Grading = setmetatable({}, {__index = function(_, key) if key == 'Enabled' then return LightEffects:Has('Color grade') end end})
	Haze = setmetatable({}, {__index = function(_, key) if key == 'Enabled' then return LightEffects:Has('Haze') end end})
	Bloom = setmetatable({}, {__index = function(_, key) if key == 'Enabled' then return LightEffects:Has('Bloom') end end})
	SunRays = setmetatable({}, {__index = function(_, key) if key == 'Enabled' then return LightEffects:Has('Sun rays') end end})
	Cycle = BetterLighting:CreateToggle({
		Name = "Day-night cycle",
		Function = function(Callback: boolean)
			CycleLength.Object.Visible = Callback
			NightSpeed.Object.Visible = Callback
			if not Callback then
				StopClock()
			end
		end,
		Tooltip = "Runs the day-night cycle. Takes over the game's clock, so it is off by default"
	})
	CycleLength = BetterLighting:CreateSlider({
		Name = "Day length",
		Min = 1,
		Max = 60,
		Default = 20,
		Visible = false,
		Darker = true,
		Suffix = function(Value: number)
			return Value > 1 and "minutes" or "minute"
		end,
		Tooltip = "Real minutes one full day takes"
	})
	NightSpeed = BetterLighting:CreateSlider({
		Name = "Night speed",
		Min = 1,
		Max = 4,
		Decimal = 10,
		Default = 1,
		Visible = false,
		Darker = true,
		Suffix = "x",
		Tooltip = "Makes the night pass faster than the day"
	})
end)


--@aether-file Render/GamingChair.lua
run(function()
    local GamingChair = { Enabled = false }
    local Color
    local wheelpositions = {
	Vector3.new(-0.8, -0.6, -0.18),
	Vector3.new(0.1, -0.6, -0.88),
	Vector3.new(0, -0.6, 0.7),
    }
    local chairhighlight
    local currenttween
    local movingsound
    local flyingsound
    local chairanim
    local chair

    GamingChair = vape.Categories.Render:CreateModule({
	Name = 'GamingChair',
	Function = function(callback)
		if callback then
			if vape.ThreadFix then
				setthreadidentity(8)
			end
			chair = Instance.new('MeshPart')
			chair.Color = Color3.fromRGB(21, 21, 21)
			chair.Size = Vector3.new(2.16, 3.6, 2.3) / Vector3.new(12.37, 20.636, 13.071)
			chair.CanCollide = false
			chair.Massless = true
			chair.MeshId = 'rbxassetid://12972961089'
			chair.Material = Enum.Material.SmoothPlastic
			chair.Parent = workspace
			movingsound = Instance.new('Sound')
			movingsound.Volume = 0.4
			movingsound.Looped = true
			movingsound.Parent = workspace
			flyingsound = Instance.new('Sound')
			flyingsound.Volume = 0.4
			flyingsound.Looped = true
			flyingsound.Parent = workspace
			local chairweld = Instance.new('WeldConstraint')
			chairweld.Part0 = chair
			chairweld.Parent = chair
			if entitylib.isAlive then
				chair.CFrame = entitylib.character.RootPart.CFrame * CFrame.Angles(0, math.rad(-90), 0)
				chairweld.Part1 = entitylib.character.RootPart
			end
			chairhighlight = Instance.new('Highlight')
			chairhighlight.FillTransparency = 1
			chairhighlight.OutlineColor = Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
			chairhighlight.DepthMode = Enum.HighlightDepthMode.Occluded
			chairhighlight.OutlineTransparency = 0.2
			chairhighlight.Parent = chair
			local chairarms = Instance.new('MeshPart')
			chairarms.Color = chair.Color
			chairarms.Size = Vector3.new(1.39, 1.345, 2.75) / Vector3.new(97.13, 136.216, 234.031)
			chairarms.CFrame = chair.CFrame * CFrame.new(-0.169, -1.129, -0.013)
			chairarms.MeshId = 'rbxassetid://12972673898'
			chairarms.CanCollide = false
			chairarms.Parent = chair
			local chairarmsweld = Instance.new('WeldConstraint')
			chairarmsweld.Part0 = chairarms
			chairarmsweld.Part1 = chair
			chairarmsweld.Parent = chair
			local chairlegs = Instance.new('MeshPart')
			chairlegs.Color = chair.Color
			chairlegs.Name = 'Legs'
			chairlegs.Size = Vector3.new(1.8, 1.2, 1.8) / Vector3.new(10.432, 8.105, 9.488)
			chairlegs.CFrame = chair.CFrame * CFrame.new(0.047, -2.324, 0)
			chairlegs.MeshId = 'rbxassetid://13003181606'
			chairlegs.CanCollide = false
			chairlegs.Parent = chair
			local chairfan = Instance.new('MeshPart')
			chairfan.Color = chair.Color
			chairfan.Name = 'Fan'
			chairfan.Size = Vector3.zero
			chairfan.CFrame = chair.CFrame * CFrame.new(0, -1.873, 0)
			chairfan.MeshId = 'rbxassetid://13004977292'
			chairfan.CanCollide = false
			chairfan.Parent = chair
			local trails = {}
			for _, v in wheelpositions do
				local attachment = Instance.new('Attachment')
				attachment.Position = v
				attachment.Parent = chairlegs
				local attachment2 = Instance.new('Attachment')
				attachment2.Position = v + Vector3.new(0, 0, 0.18)
				attachment2.Parent = chairlegs
				local trail = Instance.new('Trail')
				trail.Texture = 'http://www.roblox.com/asset/?id=13005168530'
				trail.TextureMode = Enum.TextureMode.Static
				trail.Transparency = NumberSequence.new(0.5)
				trail.Color = ColorSequence.new(Color3.new(0.5, 0.5, 0.5))
				trail.Attachment0 = attachment
				trail.Attachment1 = attachment2
				trail.Lifetime = 20
				trail.MaxLength = 60
				trail.MinLength = 0.1
				trail.Parent = chairlegs
				table.insert(trails, trail)
			end
			GamingChair:Clean(chair)
			GamingChair:Clean(movingsound)
			GamingChair:Clean(flyingsound)
			chairanim = { Stop = function() end }
			local oldmoving = false
			local oldflying = false
			local oldTrailEnabled = nil
			local oldFast = nil
			repeat
				if entitylib.isAlive and entitylib.character.Humanoid.Health > 0 then
					if not chairanim.IsPlaying then
						local temp2 = Instance.new('Animation')
						temp2.AnimationId = entitylib.character.Humanoid.RigType == Enum.HumanoidRigType.R15
								and 'http://www.roblox.com/asset/?id=2506281703'
							or 'http://www.roblox.com/asset/?id=178130996'
						chairanim = entitylib.character.Humanoid:LoadAnimation(temp2)
						chairanim.Priority = Enum.AnimationPriority.Movement
						chairanim.Looped = true
						chairanim:Play()
					end
					chair.CFrame = entitylib.character.RootPart.CFrame * CFrame.Angles(0, math.rad(-90), 0)
					chairweld.Part1 = entitylib.character.RootPart
					chairlegs.Velocity = Vector3.zero
					chairlegs.CFrame = chair.CFrame * CFrame.new(0.047, -2.324, 0)
					chairfan.Velocity = Vector3.zero
					chairfan.CFrame = chair.CFrame
						* CFrame.new(0.047, -1.873, 0)
						* CFrame.Angles(0, math.rad(tick() * 180 % 360), math.rad(180))
					local moving = entitylib.character.Humanoid:GetState() == Enum.HumanoidStateType.Running
						and entitylib.character.Humanoid.MoveDirection ~= Vector3.zero
					local flying = vape.Modules.Fly and vape.Modules.Fly.Enabled
						or vape.Modules.LongJump and vape.Modules.LongJump.Enabled
					if movingsound.TimePosition > 1.9 then
						movingsound.TimePosition = 0.2
					end
					movingsound.PlaybackSpeed = (entitylib.character.RootPart.Velocity * Vector3.new(1, 0, 1)).Magnitude
						/ 16
					local trailEnabled = not flying and moving
					local fast = movingsound.PlaybackSpeed > 1.5
					if trailEnabled ~= oldTrailEnabled or fast ~= oldFast then
						oldTrailEnabled, oldFast = trailEnabled, fast
						for _, v in trails do
							v.Enabled = trailEnabled
							v.Color = ColorSequence.new(fast and Color3.new(1, 0.5, 0) or Color3.new())
						end
					end
					if moving ~= oldmoving then
						if movingsound.IsPlaying then
							if not moving then
								movingsound:Stop()
							end
						else
							if not flying and moving then
								movingsound:Play()
							end
						end
						oldmoving = moving
					end
					if flying ~= oldflying then
						if flying then
							if movingsound.IsPlaying then
								movingsound:Stop()
							end
							if not flyingsound.IsPlaying then
								flyingsound:Play()
							end
							if currenttween then
								currenttween:Cancel()
							end
							currenttween = tweenService:Create(chairlegs, TweenInfo.new(0.15), {
								Size = Vector3.zero,
							})
							currenttween.Completed:Connect(function(state)
								if state == Enum.PlaybackState.Completed then
									chairfan.Transparency = 0
									chairlegs.Transparency = 1
									currenttween = tweenService:Create(chairfan, TweenInfo.new(0.15), {
										Size = Vector3.new(1.534, 0.328, 1.537)
											/ Vector3.new(791.138, 168.824, 792.027),
									})
									currenttween:Play()
								end
							end)
							currenttween:Play()
						else
							if flyingsound.IsPlaying then
								flyingsound:Stop()
							end
							if not movingsound.IsPlaying and moving then
								movingsound:Play()
							end
							if currenttween then
								currenttween:Cancel()
							end
							currenttween = tweenService:Create(chairfan, TweenInfo.new(0.15), {
								Size = Vector3.zero,
							})
							currenttween.Completed:Connect(function(state)
								if state == Enum.PlaybackState.Completed then
									chairfan.Transparency = 1
									chairlegs.Transparency = 0
									currenttween = tweenService:Create(chairlegs, TweenInfo.new(0.15), {
										Size = Vector3.new(1.8, 1.2, 1.8) / Vector3.new(10.432, 8.105, 9.488),
									})
									currenttween:Play()
								end
							end)
							currenttween:Play()
						end
						oldflying = flying
					end
				else
					chair.Anchored = true
					chairlegs.Anchored = true
					chairfan.Anchored = true
					repeat
						task.wait()
					until (entitylib.isAlive and entitylib.character.Humanoid.Health > 0) or not GamingChair.Enabled
					chair.Anchored = false
					chairlegs.Anchored = false
					chairfan.Anchored = false
					chairanim:Stop()
				end
				task.wait()
			until not GamingChair.Enabled
		else
			if chairanim then
				chairanim:Stop()
			end
		end
	end,
	Tooltip = 'Puts a gaming chair under your character',
    })
    Color = GamingChair:CreateColorSlider({
	Name = 'Colour',
	Function = function(h, s, v)
		if chairhighlight then
			chairhighlight.OutlineColor = Color3.fromHSV(h, s, v)
		end
	end,
    })
end)


--@aether-file Render/Health.lua
run(function()
    local Health

    Health = vape.Categories.Render:CreateModule({
	Name = 'Health',
	Function = function(callback)
		if callback then
			local label = Instance.new('TextLabel')
			label.Size = UDim2.fromOffset(100, 20)
			label.Position = UDim2.new(0.5, 6, 0.5, 30)
			label.AnchorPoint = Vector2.new(0.5, 0)
			label.BackgroundTransparency = 1
			label.Text = '100 ❤️'
			label.TextSize = 18
			label.Font = Enum.Font.Arial
			label.Parent = vape.gui
			Health:Clean(label)

			local connections = {}
			local function update()
				local humanoid = entitylib.isAlive and entitylib.character.Humanoid
				if humanoid then
					label.Text = math.round(humanoid.Health) .. ' ❤️'
					label.TextColor3 = Color3.fromHSV(math.clamp(humanoid.Health / math.max(humanoid.MaxHealth, 1), 0, 1) / 2.8, 0.86, 1)
				else
					label.Text = ''
				end
			end
			local function bind()
				for _, connection in connections do
					connection:Disconnect()
				end
				table.clear(connections)
				local humanoid = entitylib.isAlive and entitylib.character.Humanoid
				if humanoid then
					table.insert(connections, humanoid.HealthChanged:Connect(update))
					table.insert(connections, humanoid:GetPropertyChangedSignal('MaxHealth'):Connect(update))
				end
				update()
			end

			Health:Clean(entitylib.Events.LocalAdded:Connect(bind))
			Health:Clean(entitylib.Events.LocalRemoved:Connect(function()
				label.Text = ''
			end))
			Health:Clean(function()
				for _, connection in connections do
					connection:Disconnect()
				end
				table.clear(connections)
			end)
			bind()
		end
	end,
	Tooltip = 'Shows your health in the centre of your screen',
    })
end)


--@aether-file Render/NameTags.lua
run(function()
    local NameTags
    local Targets
    local Color
    local Background
    local DisplayName
    local Health
    local Distance
    local DrawingToggle
    local Scale
    local FontOption
    local Teammates
    local DistanceCheck
    local DistanceLimit
    local Strings, Sizes, Reference = {}, {}, {}
    local Folder = Instance.new('Folder')
    Folder.Parent = vape.gui
    local methodused

    local Added = {
	Normal = function(ent)
		if not Targets.Players.Enabled and ent.Player then
			return
		end
		if not Targets.NPCs.Enabled and ent.NPC then
			return
		end
		if Teammates.Enabled and not ent.Targetable and not ent.Friend then
			return
		end
		if vape.ThreadFix then
			setthreadidentity(8)
		end

		Strings[ent] = ent.Player
				and whitelist:tag(ent.Player, true, true) .. (DisplayName.Enabled and ent.Player.DisplayName or ent.Player.Name)
			or ent.Character.Name

		if Health.Enabled then
			local healthColor = Color3.fromHSV(math.clamp(ent.Health / ent.MaxHealth, 0, 1) / 2.5, 0.89, 0.75)
			Strings[ent] = Strings[ent]
				.. ' <font color="rgb('
				.. tostring(math.floor(healthColor.R * 255))
				.. ','
				.. tostring(math.floor(healthColor.G * 255))
				.. ','
				.. tostring(math.floor(healthColor.B * 255))
				.. ')">'
				.. math.round(ent.Health)
				.. '</font>'
		end

		if Distance.Enabled then
			Strings[ent] = '<font color="rgb(85, 255, 85)">[</font><font color="rgb(255, 255, 255)">%s</font><font color="rgb(85, 255, 85)">]</font> '
				.. Strings[ent]
		end

		local nametag = Instance.new('TextLabel')
		nametag.TextSize = 14 * Scale.Value
		nametag.FontFace = FontOption.Value
		local size =
			getfontsize(removeTags(Strings[ent]), nametag.TextSize, nametag.FontFace, Vector2.new(100000, 100000))
		nametag.Name = ent.Player and ent.Player.Name or ent.Character.Name
		nametag.Size = UDim2.fromOffset(size.X + 8, size.Y + 7)
		nametag.AnchorPoint = Vector2.new(0.5, 1)
		nametag.BackgroundColor3 = Color3.new()
		nametag.BackgroundTransparency = Background.Value
		nametag.BorderSizePixel = 0
		nametag.Visible = false
		nametag.Text = Strings[ent]
		nametag.TextColor3 = entitylib.getEntityColor(ent) or Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
		nametag.RichText = true
		nametag.Parent = Folder
		Reference[ent] = nametag
	end,
	Drawing = function(ent)
		if not Targets.Players.Enabled and ent.Player then
			return
		end
		if not Targets.NPCs.Enabled and ent.NPC then
			return
		end
		if Teammates.Enabled and not ent.Targetable and not ent.Friend then
			return
		end

		local nametag = {}
		nametag.BG = Drawing.new('Square')
		nametag.BG.Filled = true
		nametag.BG.Transparency = 1 - Background.Value
		nametag.BG.Color = Color3.new()
		nametag.BG.ZIndex = 1
		nametag.Text = Drawing.new('Text')
		nametag.Text.Size = 15 * Scale.Value
		nametag.Text.Font = 0
		nametag.Text.ZIndex = 2
		Strings[ent] = ent.Player
				and whitelist:tag(ent.Player, true) .. (DisplayName.Enabled and ent.Player.DisplayName or ent.Player.Name)
			or ent.Character.Name

		if Health.Enabled then
			Strings[ent] = Strings[ent] .. ' ' .. math.round(ent.Health)
		end

		if Distance.Enabled then
			Strings[ent] = '[%s] ' .. Strings[ent]
		end

		nametag.Text.Text = Strings[ent]
		nametag.Text.Color = entitylib.getEntityColor(ent) or Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
		nametag.BG.Size = Vector2.new(nametag.Text.TextBounds.X + 8, nametag.Text.TextBounds.Y + 7)
		Reference[ent] = nametag
	end,
    }

    local Removed = {
	Normal = function(ent)
		local v = Reference[ent]
		if v then
			if vape.ThreadFix then
				setthreadidentity(8)
			end
			Reference[ent] = nil
			Strings[ent] = nil
			Sizes[ent] = nil
			v:Destroy()
		end
	end,
	Drawing = function(ent)
		local v = Reference[ent]
		if v then
			if vape.ThreadFix then
				setthreadidentity(8)
			end
			Reference[ent] = nil
			Strings[ent] = nil
			Sizes[ent] = nil
			for _, obj in v do
				pcall(function()
					obj.Visible = false
					obj:Remove()
				end)
			end
		end
	end,
    }

    local shownTag = setmetatable({}, {__mode = 'k'})
    local placedTag = setmetatable({}, {__mode = 'k'})
    local bgSize = setmetatable({}, {__mode = 'k'})
    local function showTag(nametag, visible)
	if shownTag[nametag] == visible then return end
	shownTag[nametag] = visible
	placedTag[nametag] = nil
	if type(nametag) == 'table' then
		nametag.Text.Visible = visible
		nametag.BG.Visible = visible
	else
		nametag.Visible = visible
	end
    end

    local Updated = {
	Normal = function(ent)
		local nametag = Reference[ent]
		if nametag then
			if vape.ThreadFix then
				setthreadidentity(8)
			end
			Sizes[ent] = nil
			Strings[ent] = ent.Player
					and whitelist:tag(ent.Player, true, true) .. (DisplayName.Enabled and ent.Player.DisplayName or ent.Player.Name)
				or ent.Character.Name

			if Health.Enabled then
				local color = Color3.fromHSV(math.clamp(ent.Health / ent.MaxHealth, 0, 1) / 2.5, 0.89, 0.75)
				Strings[ent] = Strings[ent]
					.. ' <font color="rgb('
					.. tostring(math.floor(color.R * 255))
					.. ','
					.. tostring(math.floor(color.G * 255))
					.. ','
					.. tostring(math.floor(color.B * 255))
					.. ')">'
					.. math.round(ent.Health)
					.. '</font>'
			end

			if Distance.Enabled then
				Strings[ent] = '<font color="rgb(85, 255, 85)">[</font><font color="rgb(255, 255, 255)">%s</font><font color="rgb(85, 255, 85)">]</font> '
					.. Strings[ent]
			end

			local size =
				getfontsize(removeTags(Strings[ent]), nametag.TextSize, nametag.FontFace, Vector2.new(100000, 100000))
			nametag.Size = UDim2.fromOffset(size.X + 8, size.Y + 7)
			nametag.Text = Strings[ent]
		end
	end,
	Drawing = function(ent)
		local nametag = Reference[ent]
		if nametag then
			if vape.ThreadFix then
				setthreadidentity(8)
			end
			Sizes[ent] = nil
			Strings[ent] = ent.Player
					and whitelist:tag(ent.Player, true) .. (DisplayName.Enabled and ent.Player.DisplayName or ent.Player.Name)
				or ent.Character.Name

			if Health.Enabled then
				Strings[ent] = Strings[ent] .. ' ' .. math.round(ent.Health)
			end

			if Distance.Enabled then
				Strings[ent] = '[%s] ' .. Strings[ent]
				nametag.Text.Text = entitylib.isAlive
						and string.format(
							Strings[ent],
							math.floor((entitylib.character.RootPart.Position - ent.RootPart.Position).Magnitude)
						)
					or Strings[ent]
			else
				nametag.Text.Text = Strings[ent]
			end

			nametag.BG.Size = Vector2.new(nametag.Text.TextBounds.X + 8, nametag.Text.TextBounds.Y + 7)
			bgSize[nametag], placedTag[nametag] = nil, nil
			nametag.Text.Color = entitylib.getEntityColor(ent) or Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
		end
	end,
    }

    local ColorFunc = {
	Normal = function(hue, sat, val)
		local color = Color3.fromHSV(hue, sat, val)
		for i, v in Reference do
			v.TextColor3 = entitylib.getEntityColor(i) or color
		end
	end,
	Drawing = function(hue, sat, val)
		local color = Color3.fromHSV(hue, sat, val)
		for i, v in Reference do
			v.Text.Color = entitylib.getEntityColor(i) or color
		end
	end,
    }

    local Loop = {
	Normal = function()
		for ent, nametag in Reference do
			if DistanceCheck.Enabled then
				local distance = entitylib.isAlive
						and (entitylib.character.RootPart.Position - ent.RootPart.Position).Magnitude
					or math.huge
				if distance < DistanceLimit.ValueMin or distance > DistanceLimit.ValueMax then
					showTag(nametag, false)
					continue
				end
			end

			local headPos, headVis =
				gameCamera:WorldToViewportPoint(ent.RootPart.Position + Vector3.new(0, ent.HipHeight + 1, 0))
			showTag(nametag, headVis)
			if not headVis then
				continue
			end

			if Distance.Enabled then
				local mag = entitylib.isAlive
						and math.floor((entitylib.character.RootPart.Position - ent.RootPart.Position).Magnitude)
					or 0
				if Sizes[ent] ~= mag then
					nametag.Text = string.format(Strings[ent], mag)
					local ize = getfontsize(
						removeTags(nametag.Text),
						nametag.TextSize,
						nametag.FontFace,
						Vector2.new(100000, 100000)
					)
					nametag.Size = UDim2.fromOffset(ize.X + 8, ize.Y + 7)
					Sizes[ent] = mag
				end
			end
			local x, y = headPos.X // 1, headPos.Y // 1
			local placed = placedTag[nametag]
			if not placed or placed.X ~= x or placed.Y ~= y then
				placedTag[nametag] = Vector2.new(x, y)
				nametag.Position = UDim2.fromOffset(x, y)
			end
		end
	end,
	Drawing = function()
		for ent, nametag in Reference do
			if DistanceCheck.Enabled then
				local distance = entitylib.isAlive
						and (entitylib.character.RootPart.Position - ent.RootPart.Position).Magnitude
					or math.huge
				if distance < DistanceLimit.ValueMin or distance > DistanceLimit.ValueMax then
					showTag(nametag, false)
					continue
				end
			end

			local headPos, headVis =
				gameCamera:WorldToViewportPoint(ent.RootPart.Position + Vector3.new(0, ent.HipHeight + 1, 0))
			showTag(nametag, headVis)
			if not headVis then
				continue
			end

			if Distance.Enabled then
				local mag = entitylib.isAlive
						and math.floor((entitylib.character.RootPart.Position - ent.RootPart.Position).Magnitude)
					or 0
				if Sizes[ent] ~= mag then
					nametag.Text.Text = string.format(Strings[ent], mag)
					nametag.BG.Size = Vector2.new(nametag.Text.TextBounds.X + 8, nametag.Text.TextBounds.Y + 7)
					placedTag[nametag] = nil
					Sizes[ent] = mag
				end
			end
			local size = bgSize[nametag]
			if not size or placedTag[nametag] == nil then
				size = nametag.BG.Size
				bgSize[nametag] = size
			end
			local x, y = (headPos.X - size.X / 2) // 1, (headPos.Y - size.Y) // 1
			local placed = placedTag[nametag]
			if not placed or placed.X ~= x or placed.Y ~= y then
				local position = Vector2.new(x, y)
				placedTag[nametag] = position
				nametag.BG.Position = position
				nametag.Text.Position = position + Vector2.new(4, 3)
			end
		end
	end,
    }

    NameTags = vape.Categories.Render:CreateModule({
	Name = 'NameTags',
	Function = function(callback)
		if callback then
			methodused = DrawingToggle.Enabled and 'Drawing' or 'Normal'
			if Removed[methodused] then
				NameTags:Clean(entitylib.Events.EntityRemoved:Connect(Removed[methodused]))
			end
			if Added[methodused] then
				for _, v in entitylib.List do
					if Reference[v] then
						Removed[methodused](v)
					end
					Added[methodused](v)
				end
				NameTags:Clean(entitylib.Events.EntityAdded:Connect(function(ent)
					if Reference[ent] then
						Removed[methodused](ent)
					end
					Added[methodused](ent)
				end))
			end
			if Updated[methodused] then
				NameTags:Clean(entitylib.Events.EntityUpdated:Connect(Updated[methodused]))
				for _, v in entitylib.List do
					Updated[methodused](v)
				end
			end
			if ColorFunc[methodused] then
				NameTags:Clean(vape.Categories.Friends.ColorUpdate.Event:Connect(function()
					ColorFunc[methodused](Color.Hue, Color.Sat, Color.Value)
				end))
			end
			if Loop[methodused] then
				NameTags:Clean(runService.RenderStepped:Connect(Loop[methodused]))
			end
		else
			if Removed[methodused] then
				for i in Reference do
					Removed[methodused](i)
				end
			end
		end
	end,
	Tooltip = 'Shows nametags through walls',
    })
    Targets = NameTags:CreateTargets({
	Players = true,
	Function = function()
		if NameTags.Enabled then
			NameTags:Toggle()
			NameTags:Toggle()
		end
	end,
    })
    FontOption = NameTags:CreateFont({
	Name = 'Font',
	Blacklist = 'Arial',
	Function = function()
		if NameTags.Enabled then
			NameTags:Toggle()
			NameTags:Toggle()
		end
	end,
    })
    Color = NameTags:CreateColorSlider({
	Name = 'Player Colour',
	Function = function(hue, sat, val)
		if NameTags.Enabled and ColorFunc[methodused] then
			ColorFunc[methodused](hue, sat, val)
		end
	end,
    })
    Scale = NameTags:CreateSlider({
	Name = 'Scale',
	Function = function()
		if NameTags.Enabled then
			NameTags:Toggle()
			NameTags:Toggle()
		end
	end,
	Default = 1,
	Min = 0.1,
	Max = 1.5,
	Decimal = 10,
    })
    Background = NameTags:CreateSlider({
	Name = 'Transparency',
	Function = function()
		if NameTags.Enabled then
			NameTags:Toggle()
			NameTags:Toggle()
		end
	end,
	Default = 0.5,
	Min = 0,
	Max = 1,
	Decimal = 10,
    })
    Health = NameTags:CreateToggle({
	Name = 'Health',
	Function = function()
		if NameTags.Enabled then
			NameTags:Toggle()
			NameTags:Toggle()
		end
	end,
    })
    Distance = NameTags:CreateToggle({
	Name = 'Distance',
	Function = function()
		if NameTags.Enabled then
			NameTags:Toggle()
			NameTags:Toggle()
		end
	end,
    })
    DisplayName = NameTags:CreateToggle({
	Name = 'Use Displayname',
	Function = function()
		if NameTags.Enabled then
			NameTags:Toggle()
			NameTags:Toggle()
		end
	end,
	Default = true,
    })
    Teammates = NameTags:CreateToggle({
	Name = 'Priority Only',
	Function = function()
		if NameTags.Enabled then
			NameTags:Toggle()
			NameTags:Toggle()
		end
	end,
	Default = true,
	Tooltip = 'Hides teammates and anyone you cannot target',
    })
    DrawingToggle = NameTags:CreateToggle({
	Name = 'Drawing',
	Function = function()
		if NameTags.Enabled then
			NameTags:Toggle()
			NameTags:Toggle()
		end
	end,
    })
    DistanceCheck = NameTags:CreateGroup({
	Name = 'Distance Check',
    })
    DistanceLimit = DistanceCheck:CreateTwoSlider({
	Name = 'Player Distance',
	Min = 0,
	Max = 256,
	DefaultMin = 0,
	DefaultMax = 64,
	Darker = true,
    })
end)


--@aether-file Render/Tracers.lua
run(function()
    local Tracers
    local Targets
    local Color
    local Transparency
    local StartPosition
    local EndPosition
    local Teammates
    local DistanceColor
    local Distance
    local DistanceLimit
    local Behind
    local Reference = {}

    local function Added(ent)
	if not Targets.Players.Enabled and ent.Player then
		return
	end
	if not Targets.NPCs.Enabled and ent.NPC then
		return
	end
	if Teammates.Enabled and not ent.Targetable and not ent.Friend then
		return
	end
	if vape.ThreadFix then
		setthreadidentity(8)
	end

	local EntityTracer = Drawing.new('Line')
	EntityTracer.Thickness = 1
	EntityTracer.Transparency = 1 - Transparency.Value
	EntityTracer.Color = entitylib.getEntityColor(ent) or Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
	Reference[ent] = EntityTracer
    end

    local function Removed(ent)
	local v = Reference[ent]
	if v then
		if vape.ThreadFix then
			setthreadidentity(8)
		end
		Reference[ent] = nil
		pcall(function()
			v.Visible = false
			v:Remove()
		end)
	end
    end

    local function ColorFunc(hue, sat, val)
	if DistanceColor.Enabled then
		return
	end
	local tracerColor = Color3.fromHSV(hue, sat, val)
	for ent, EntityTracer in Reference do
		EntityTracer.Color = entitylib.getEntityColor(ent) or tracerColor
	end
    end

    local drawn = setmetatable({}, {__mode = 'k'})
    local function setVisible(tracer, visible)
	local state = drawn[tracer]
	if not state then
		state = {}
		drawn[tracer] = state
	end
	if state.Visible ~= visible then
		state.Visible = visible
		tracer.Visible = visible
	end
	return state
    end

    local function Loop()
	local screenSize = vape.gui.AbsoluteSize
	local startVector = StartPosition.Value == 'Mouse' and inputService:GetMouseLocation()
		or Vector2.new(screenSize.X / 2, (StartPosition.Value == 'Middle' and screenSize.Y / 2 or screenSize.Y))

	for ent, EntityTracer in Reference do
		local distance = entitylib.isAlive and (entitylib.character.RootPart.Position - ent.RootPart.Position).Magnitude
		if Distance.Enabled and distance then
			if distance < DistanceLimit.ValueMin or distance > DistanceLimit.ValueMax then
				setVisible(EntityTracer, false)
				continue
			end
		end

		local pos = ent[EndPosition.Value == 'Torso' and 'RootPart' or 'Head'].Position
		local rootPos, rootVis = gameCamera:WorldToViewportPoint(pos)
		if not rootVis and Behind.Enabled then
			local tempPos = gameCamera.CFrame:PointToObjectSpace(pos)
			tempPos = CFrame.Angles(0, 0, (math.atan2(tempPos.Y, tempPos.X) + math.pi)):VectorToWorldSpace(
				(CFrame.Angles(0, math.rad(89.9), 0):VectorToWorldSpace(Vector3.new(0, 0, -1)))
			)
			rootPos = gameCamera:WorldToViewportPoint(gameCamera.CFrame:pointToWorldSpace(tempPos))
			rootVis = true
		end

		local endVector = Vector2.new(rootPos.X // 1, rootPos.Y // 1)
		local state = setVisible(EntityTracer, rootVis)
		if state.From ~= startVector then
			state.From = startVector
			EntityTracer.From = startVector
		end
		if state.To ~= endVector then
			state.To = endVector
			EntityTracer.To = endVector
		end
		if DistanceColor.Enabled and distance then
			local shade = math.floor(distance)
			local state = drawn[EntityTracer]
			if state and state.Shade ~= shade then
				state.Shade = shade
				EntityTracer.Color = Color3.fromHSV(math.min((shade / 128) / 2.8, 0.4), 0.89, 0.75)
			end
		end
	end
    end

    Tracers = vape.Categories.Render:CreateModule({
	Name = 'Tracers',
	Function = function(callback)
		if callback then
			Tracers:Clean(entitylib.Events.EntityRemoved:Connect(Removed))
			for _, v in entitylib.List do
				if Reference[v] then
					Removed(v)
				end
				Added(v)
			end
			Tracers:Clean(entitylib.Events.EntityAdded:Connect(function(ent)
				if Reference[ent] then
					Removed(ent)
				end
				Added(ent)
			end))
			Tracers:Clean(vape.Categories.Friends.ColorUpdate.Event:Connect(function()
				ColorFunc(Color.Hue, Color.Sat, Color.Value)
			end))
			Tracers:Clean(runService.RenderStepped:Connect(Loop))
		else
			for i in Reference do
				Removed(i)
			end
		end
	end,
	Tooltip = 'Draws lines to players',
    })
    Targets = Tracers:CreateTargets({
	Players = true,
	Function = function()
		if Tracers.Enabled then
			Tracers:Toggle()
			Tracers:Toggle()
		end
	end,
    })
    StartPosition = Tracers:CreateDropdown({
	Name = 'Start Position',
	List = { 'Middle', 'Bottom', 'Mouse' },
	Function = function()
		if Tracers.Enabled then
			Tracers:Toggle()
			Tracers:Toggle()
		end
	end,
    })
    EndPosition = Tracers:CreateDropdown({
	Name = 'End Position',
	List = { 'Head', 'Torso' },
	Function = function()
		if Tracers.Enabled then
			Tracers:Toggle()
			Tracers:Toggle()
		end
	end,
    })
    Color = Tracers:CreateColorSlider({
	Name = 'Player Colour',
	Function = function(hue, sat, val)
		if Tracers.Enabled then
			ColorFunc(hue, sat, val)
		end
	end,
    })
    Transparency = Tracers:CreateSlider({
	Name = 'Transparency',
	Min = 0,
	Max = 1,
	Function = function(val)
		for _, tracer in Reference do
			tracer.Transparency = 1 - val
		end
	end,
	Decimal = 10,
    })
    DistanceColor = Tracers:CreateToggle({
	Name = 'Colour by distance',
	Function = function()
		if Tracers.Enabled then
			Tracers:Toggle()
			Tracers:Toggle()
		end
	end,
    })
    Distance = Tracers:CreateGroup({
	Name = 'Distance Check',
    })
    DistanceLimit = Distance:CreateTwoSlider({
	Name = 'Player Distance',
	Min = 0,
	Max = 256,
	DefaultMin = 0,
	DefaultMax = 64,
	Darker = true,
    })
    Behind = Tracers:CreateToggle({
	Name = 'Behind',
	Default = true,
    })
    Teammates = Tracers:CreateToggle({
	Name = 'Priority Only',
	Function = function()
		if Tracers.Enabled then
			Tracers:Toggle()
			Tracers:Toggle()
		end
	end,
	Default = true,
	Tooltip = 'Hides teammates and anyone you cannot target',
    })
end)


--@aether-file Render/ZoomUnlocker.lua
run(function()
	local LocalPlayer = lplr
	local ZoomUnlocker
	local Distance
	local FirstPerson

	local OldMax, OldMin

	ZoomUnlocker = vape.Categories.Render:CreateModule({
		Name = "ZoomUnlocker",
		Function = function(Callback: boolean)
			if Callback then
				OldMax, OldMin = LocalPlayer.CameraMaxZoomDistance, LocalPlayer.CameraMinZoomDistance

				repeat
					local MinZoom: number = FirstPerson.Enabled and 0.5 or math.min(OldMin, Distance.Value)

					if LocalPlayer.CameraMinZoomDistance ~= MinZoom or LocalPlayer.CameraMaxZoomDistance ~= Distance.Value then
						LocalPlayer.CameraMinZoomDistance = MinZoom
						LocalPlayer.CameraMaxZoomDistance = Distance.Value
					end
					task.wait()
				until not ZoomUnlocker.Enabled
			else
				LocalPlayer.CameraMinZoomDistance = OldMin
				LocalPlayer.CameraMaxZoomDistance = OldMax
			end
		end,
		Tooltip = "Removes the zoom limit the game puts on your camera"
	})

	Distance = ZoomUnlocker:CreateSlider({
		Name = "Distance",
		Min = 1,
		Max = 500,
		Default = 128,
		Suffix = function(Val: number)
			return Val > 1 and "studs" or "stud"
		end
	})
	FirstPerson = ZoomUnlocker:CreateToggle({
		Name = "Allow first person",
		Default = true,
		Tooltip = "Also unlocks zooming all the way in"
	})
end)


--@aether-file Utility/AnimationPlayer.lua
run(function()
    local AnimationPlayer
    local IDBox
    local Priority
    local Speed
    local anim, animobject

    local function playAnimation(char)
	local animcheck = anim
	if animcheck then
		anim = nil
		animcheck:Stop()
	end

	local suc, res = pcall(function()
		anim = char.Humanoid.Animator:LoadAnimation(animobject)
	end)

	if suc then
		local currentanim = anim
		anim.Priority = Enum.AnimationPriority[Priority.Value]
		anim:Play()
		anim:AdjustSpeed(Speed.Value)
		AnimationPlayer:Clean(anim.Stopped:Connect(function()
			if currentanim == anim then
				anim:Play()
			end
		end))
	else
		notif('AnimationPlayer', 'failed to load anim : ' .. (res or 'invalid animation id'), 5, 'warning')
	end
    end

    AnimationPlayer = vape.Categories.Utility:CreateModule({
	Name = 'AnimationPlayer',
	Function = function(callback)
		if callback then
			animobject = Instance.new('Animation')
			local suc, id = pcall(function()
				return string.match(game:GetObjects('rbxassetid://' .. IDBox.Value)[1].AnimationId, '%?id=(%d+)')
			end)
			animobject.AnimationId = 'rbxassetid://' .. (suc and id or IDBox.Value)

			if entitylib.isAlive then
				playAnimation(entitylib.character)
			end
			AnimationPlayer:Clean(entitylib.Events.LocalAdded:Connect(playAnimation))
			AnimationPlayer:Clean(animobject)
		else
			if anim then
				anim:Stop()
			end
		end
	end,
	Tooltip = 'Plays a chosen animation at a chosen speed',
    })
    IDBox = AnimationPlayer:CreateTextBox({
	Name = 'Animation',
	Placeholder = 'anim (num only)',
	Function = function(enter)
		if enter and AnimationPlayer.Enabled then
			AnimationPlayer:Toggle()
			AnimationPlayer:Toggle()
		end
	end,
    })
    local prio = { 'Action4' }
    for _, v in Enum.AnimationPriority:GetEnumItems() do
	if v.Name ~= 'Action4' then
		table.insert(prio, v.Name)
	end
    end
    Priority = AnimationPlayer:CreateDropdown({
	Name = 'Priority',
	List = prio,
	Function = function(val)
		if anim then
			anim.Priority = Enum.AnimationPriority[val]
		end
	end,
    })
    Speed = AnimationPlayer:CreateSlider({
	Name = 'Speed',
	Function = function(val)
		if anim then
			anim:AdjustSpeed(val)
		end
	end,
	Min = 0.1,
	Max = 2,
	Decimal = 10,
    })
end)


--@aether-file Utility/NoCameraCollision.lua
run(function()
    local NoCameraCollision
    local Mode
    local originalMode
    local changedMode = false
    local renderName = 'AetherNoCameraCollision'
    local distance = 12
    local cameraModule
    local nextCameraLookup = 0
    local firstPersonDistance = 1

    local function stopManual()
		runService:UnbindFromRenderStep(renderName)
		cameraModule = nil
		nextCameraLookup = 0
	end

    local function getCameraController()
		if cameraModule then return cameraModule.activeCameraController end
		if os.clock() < nextCameraLookup then return end
		nextCameraLookup = os.clock() + 2

		pcall(function()
			local playerScripts = lplr:FindFirstChild('PlayerScripts')
			local playerModuleScript = playerScripts and playerScripts:FindFirstChild('PlayerModule')
			if not playerModuleScript then return end
			local playerModule = require(playerModuleScript)
			if type(playerModule.GetCameras) == 'function' then
				cameraModule = playerModule:GetCameras()
			end
		end)
		return cameraModule and cameraModule.activeCameraController
    end

    local function getCameraDistance()
		local controller = getCameraController()
		local firstPerson = lplr.CameraMode == Enum.CameraMode.LockFirstPerson
		local controllerDistance
		if controller then
			if controller.inFirstPerson == true then firstPerson = true end
			local success, value = pcall(controller.GetCameraToSubjectDistance, controller)
			if success and type(value) == 'number' and value == value and value < math.huge then
				controllerDistance = value
			end
		end
		return controllerDistance or distance, firstPerson
    end

    local function startManual()
		stopManual()
		distance = math.clamp((gameCamera.CFrame.Position - gameCamera.Focus.Position).Magnitude, 0.5, lplr.CameraMaxZoomDistance)		runService:BindToRenderStep(renderName, Enum.RenderPriority.Camera.Value + 1, function(delta)
			local cameraDistance, firstPerson = getCameraDistance()
			if firstPerson or gameCamera.CameraType == Enum.CameraType.Scriptable then
				distance = math.clamp(cameraDistance, 0.5, lplr.CameraMaxZoomDistance)
				return
			end
			local alpha = 1 - math.exp(-math.clamp(delta or 0, 0, 0.1) * 12)
			distance += (math.clamp(cameraDistance, 0.5, lplr.CameraMaxZoomDistance) - distance) * alpha
			if distance <= firstPersonDistance then return end
			local focus, look = gameCamera.Focus, gameCamera.CFrame.LookVector
			gameCamera.CFrame = CFrame.lookAlong(focus.Position - look * distance, look)
		end)
	end

    local function applyMode()
		stopManual()
		if Mode.Value == 'Manual' then
			startManual()
			return true
		end
		local success = pcall(function()
			lplr.DevCameraOcclusionMode = Enum.DevCameraOcclusionMode.Invisicam
		end)
		if success then changedMode = true; startManual() end
		return success
    end

    NoCameraCollision = vape.Categories.Utility:CreateModule({
	Name = 'NoCameraCollision',
	Function = function(callback)
	    if callback then
		local success, currentMode = pcall(function() return lplr.DevCameraOcclusionMode end)
		if not success and Mode.Value ~= 'Manual' then
		    notif('NoCameraCollision', 'Camera occlusion mode is unavailable in this game.', 5, 'warning')
		    NoCameraCollision:Toggle()
		    return
		end
		if success then originalMode = originalMode or currentMode end
		NoCameraCollision:Clean(stopManual)
		if not applyMode() then
		    notif('NoCameraCollision', 'Camera occlusion mode is unavailable in this game.', 5, 'warning')
		    NoCameraCollision:Toggle()
		    return
		end
	    else
		stopManual()
		if changedMode and originalMode then
		pcall(function() lplr.DevCameraOcclusionMode = originalMode end)
		end
		originalMode = nil
		changedMode = false
	    end
	end,
	Tooltip = 'Stops walls zooming your camera in'
    })
    Mode = NoCameraCollision:CreateDropdown({
		Name = 'Mode',
		List = {'Manual', 'Invisicam'},
		Tooltip = 'Manual - the camera sees through walls\nInvisicam - also fades them out',
		Function = function()
		if NoCameraCollision.Enabled and not applyMode() then
			notif('NoCameraCollision', 'Camera occlusion mode is unavailable in this game.', 5, 'warning')
			NoCameraCollision:Toggle()
		end
	end
    })
end)


--@aether-file Utility/AutoRejoin.lua
run(function()
    local AutoRejoin
    local Mode

    AutoRejoin = vape.Categories.Utility:CreateModule({
	Name = 'AutoRejoin',
	Function = function(callback)
		if callback then
			local check
			AutoRejoin:Clean(guiService.ErrorMessageChanged:Connect(function(str)
				if
					(not check or guiService:GetErrorCode() ~= Enum.ConnectionError.DisconnectLuaKick)
					and guiService:GetErrorCode() ~= Enum.ConnectionError.DisconnectConnectionLost
					and not str:lower():find('ban')
				then
					check = true
					task.spawn(serverHop, nil, Mode.Value)
				end
			end))
		end
	end,
	Tooltip = 'Rejoins a new server if you get disconnected or kicked',
    })
    Mode = AutoRejoin:CreateDropdown({
	Name = 'Mode',
	List = { 'Least Players', 'Most Players', 'Lowest Ping', 'Highest FPS', 'Random' },
	Default = 'Most Players',
	Tooltip = 'Least Players - the emptiest server\nMost Players - the fullest server with room\nLowest Ping - lowest average ping of the players in it\nHighest FPS - the smoothest running server\nRandom - any open server',
    })
end)


--@aether-file Utility/BetterChat.lua
run(function()
	local BetterChat
	local Transparency
	local FontSize
	local Timestamps
	local HideDefault
	local MaxMessages
	local SavedPosition
	local starterGui = cloneref(game:GetService('StarterGui'))
	local coreGui = cloneref(game:GetService('CoreGui'))
	local window, scroller, input, layout
	local lines = {}
	local defaultState
	local lastNativeActive
	local chatButtons = {}
	local DEFAULT_POSITION = '16,220'

	local function escape(text)
		return (tostring(text):gsub('&', '&amp;'):gsub('<', '&lt;'):gsub('>', '&gt;'))
	end

	local function stripTags(text)
		return (tostring(text):gsub('<[^>]->', ''))
	end

	local function hex(c)
		return string.format('#%02x%02x%02x', math.floor(c.R * 255), math.floor(c.G * 255), math.floor(c.B * 255))
	end

	local function nameColor(plr)
		if plr and plr.Team then
			return plr.TeamColor.Color
		end
		return Color3.fromRGB(220, 220, 220)
	end

	local function legacy()
		return textChatService.ChatVersion == Enum.ChatVersion.LegacyChatService
	end

	local function nativeChatActive()
		local ok, active = pcall(starterGui.GetCore, starterGui, 'ChatActive')
		return ok and type(active) == 'boolean', active
	end

	local function setChatVisible(shown, syncNative)
		if not window then return end
		window.Visible = shown
		if not shown and input and input:IsFocused() then input:ReleaseFocus() end
		if syncNative then
			pcall(starterGui.SetCore, starterGui, 'ChatActive', shown)
			lastNativeActive = shown
		end
	end

	local function isChatButton(obj)
		if not obj:IsA('GuiButton') then return false end
		local chat, topbar = false, false
		local current = obj
		while current and current ~= coreGui do
			local name = current.Name:lower()
			if name:find('voice', 1, true) or name:find('microphone', 1, true) or name:find('unlock', 1, true) then return false end
			chat = chat or name:find('chat', 1, true) ~= nil
			topbar = topbar or name:find('topbar', 1, true) ~= nil or name:find('unibar', 1, true) ~= nil or name:find('experiencecontrols', 1, true) ~= nil
			current = current.Parent
		end
		return chat and topbar
	end

	local function bindChatButton(obj)
		if chatButtons[obj] or not isChatButton(obj) then return end
		chatButtons[obj] = true
		BetterChat:Clean(obj.Activated:Connect(function()
			if not BetterChat.Enabled or not HideDefault.Enabled or not window then return end
			local shown = not window.Visible
			-- Let Roblox finish its own topbar click before displaying our window.
			task.defer(function()
				if not BetterChat.Enabled or not HideDefault.Enabled or not window then return end
				setChatVisible(shown, false)
				local ok, active = nativeChatActive()
				lastNativeActive = ok and active
			end)
		end))
	end

	local function bindNativeChat()
		table.clear(chatButtons)
		for _, obj in coreGui:GetDescendants() do bindChatButton(obj) end
		BetterChat:Clean(coreGui.DescendantAdded:Connect(bindChatButton))
		local ok, active = nativeChatActive()
		lastNativeActive = ok and active
		if HideDefault.Enabled and ok then setChatVisible(active, false) end
		local elapsed = 0
		BetterChat:Clean(runService.Heartbeat:Connect(function(dt)
			if not HideDefault.Enabled then return end
			elapsed += dt
			if elapsed < 0.15 then return end
			elapsed = 0
			local supported, shown = nativeChatActive()
			if supported then
				if lastNativeActive ~= nil and shown ~= lastNativeActive then setChatVisible(shown, false) end
				lastNativeActive = shown
			end
		end))
	end

	local function applyPosition()
		if not window then return end
		local x, y = tostring(SavedPosition.Value):match('^(%-?%d+),(%-?%d+)$')
		window.Position = UDim2.fromOffset(tonumber(x) or 16, tonumber(y) or 220)
	end

	local function restyle()
		if not window then return end
		window.BackgroundTransparency = Transparency.Value
		for _, label in lines do
			label.TextSize = FontSize.Value
		end
		input.TextSize = FontSize.Value
	end

	local function atBottom()
		return scroller.CanvasPosition.Y >= scroller.AbsoluteCanvasSize.Y - scroller.AbsoluteSize.Y - 4
	end

	local function push(speaker, text, prefixColor, player)
		if not scroller then return end
		local follow = atBottom()
		local label = Instance.new('TextLabel')
		label.BackgroundTransparency = 1
		label.Size = UDim2.new(1, -6, 0, 0)
		label.AutomaticSize = Enum.AutomaticSize.Y
		label.TextWrapped = true
		label.RichText = true
		label.TextXAlignment = Enum.TextXAlignment.Left
		label.TextColor3 = Color3.new(1, 1, 1)
		label.TextStrokeTransparency = 0.6
		label.TextSize = FontSize.Value
		label.Font = Enum.Font.GothamMedium
		local stamp = Timestamps.Enabled and '<font color="#9a9a9a">['..os.date('%H:%M')..']</font> ' or ''
		local who = speaker and ('<font color="'..hex(prefixColor or Color3.new(1, 1, 1))..'"><b>'..escape(speaker)..'</b></font>: ') or ''
		local tags = vape.Libraries.chattags
		local tag = player and tags and tags:Prefix(player.UserId, true) or ''
		label.Text = stamp..tag..who..escape(stripTags(text))
		label.LayoutOrder = (lines[#lines] and lines[#lines].LayoutOrder or 0) + 1
		label.Parent = scroller
		table.insert(lines, label)
		while #lines > MaxMessages.Value do
			table.remove(lines, 1):Destroy()
		end
		if follow then
			task.defer(function()
				if scroller then
					scroller.CanvasPosition = Vector2.new(0, scroller.AbsoluteCanvasSize.Y)
				end
			end)
		end
	end

	local function send(text)
		if text:gsub('%s', '') == '' then return end
		if legacy() then
			local events = replicatedStorage:FindFirstChild('DefaultChatSystemChatEvents')
			local request = events and events:FindFirstChild('SayMessageRequest')
			if request then
				request:FireServer(text, 'All')
			end
		else
			local channels = textChatService:FindFirstChild('TextChannels')
			local config = textChatService:FindFirstChildOfClass('ChatInputBarConfiguration')
			local channel = config and config.TargetTextChannel or channels and channels:FindFirstChild('RBXGeneral')
			if channel then
				task.spawn(pcall, channel.SendAsync, channel, text)
			end
		end
	end

	local function setDefault(hidden)
		if hidden then
			if defaultState then return end
			defaultState = {}
			if legacy() then
				-- Keep the Roblox topbar button available while hiding only its window.
				local playerGui = lplr:FindFirstChildOfClass('PlayerGui')
				local legacyGui = playerGui and playerGui:FindFirstChild('Chat')
				if legacyGui and legacyGui:IsA('ScreenGui') then
					defaultState.LegacyGui, defaultState.LegacyEnabled = legacyGui, legacyGui.Enabled
					legacyGui.Enabled = false
				end
			else
				for _, class in {'ChatWindowConfiguration', 'ChatInputBarConfiguration', 'ChannelTabsConfiguration'} do
					local config = textChatService:FindFirstChildOfClass(class)
					if config then
						defaultState[class] = config.Enabled
						config.Enabled = false
						BetterChat:Clean(config:GetPropertyChangedSignal('Enabled'):Connect(function()
							if BetterChat.Enabled and HideDefault.Enabled and defaultState and config.Enabled then config.Enabled = false end
						end))
					end
				end
			end
		elseif defaultState then
			local previous = defaultState
			defaultState = nil
			if previous.LegacyGui and previous.LegacyGui.Parent then
				previous.LegacyGui.Enabled = previous.LegacyEnabled
			end
			for _, class in {'ChatWindowConfiguration', 'ChatInputBarConfiguration', 'ChannelTabsConfiguration'} do
				local config = textChatService:FindFirstChildOfClass(class)
				if config and previous[class] ~= nil then
					config.Enabled = previous[class]
				end
			end
			defaultState = nil
		end
	end

	local function build()
		window = Instance.new('Frame')
		window.Name = 'BetterChat'
		window.Size = UDim2.fromOffset(380, 230)
		window.BackgroundColor3 = Color3.fromRGB(18, 18, 22)
		window.BorderSizePixel = 0
		window.Active = true
		window.Parent = vape.gui
		local corner = Instance.new('UICorner')
		corner.CornerRadius = UDim.new(0, 6)
		corner.Parent = window
		local bar = Instance.new('TextLabel')
		bar.Name = 'Bar'
		bar.Size = UDim2.new(1, 0, 0, 20)
		bar.BackgroundTransparency = 1
		bar.Text = '  Chat'
		bar.TextXAlignment = Enum.TextXAlignment.Left
		bar.TextColor3 = Color3.fromRGB(180, 180, 180)
		bar.TextSize = 12
		bar.Font = Enum.Font.GothamBold
		bar.Active = true
		bar.Parent = window
		local close = Instance.new('TextButton')
		close.Name = 'Close'
		close.BackgroundTransparency = 1
		close.Size = UDim2.fromOffset(24, 20)
		close.Position = UDim2.new(1, -24, 0, 0)
		close.Text = '×'
		close.TextColor3 = Color3.fromRGB(180, 180, 180)
		close.TextSize = 18
		close.Font = Enum.Font.Gotham
		close.Parent = window
		BetterChat:Clean(close.Activated:Connect(function() setChatVisible(false, HideDefault.Enabled) end))
		scroller = Instance.new('ScrollingFrame')
		scroller.Size = UDim2.new(1, -10, 1, -54)
		scroller.Position = UDim2.fromOffset(5, 20)
		scroller.BackgroundTransparency = 1
		scroller.BorderSizePixel = 0
		scroller.ScrollBarThickness = 3
		scroller.AutomaticCanvasSize = Enum.AutomaticSize.Y
		scroller.CanvasSize = UDim2.new()
		scroller.Parent = window
		layout = Instance.new('UIListLayout')
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Padding = UDim.new(0, 2)
		layout.Parent = scroller
		input = Instance.new('TextBox')
		input.Size = UDim2.new(1, -10, 0, 26)
		input.Position = UDim2.new(0, 5, 1, -31)
		input.BackgroundColor3 = Color3.fromRGB(32, 32, 38)
		input.BackgroundTransparency = 0.2
		input.BorderSizePixel = 0
		input.ClearTextOnFocus = false
		input.PlaceholderText = 'Press / to chat'
		input.Text = ''
		input.TextXAlignment = Enum.TextXAlignment.Left
		input.TextColor3 = Color3.new(1, 1, 1)
		input.TextSize = FontSize.Value
		input.Font = Enum.Font.Gotham
		input.Parent = window
		local inputCorner = Instance.new('UICorner')
		inputCorner.CornerRadius = UDim.new(0, 4)
		inputCorner.Parent = input
		local padding = Instance.new('UIPadding')
		padding.PaddingLeft = UDim.new(0, 6)
		padding.Parent = input

		BetterChat:Clean(input.FocusLost:Connect(function(enter)
			if enter then
				send(input.Text)
				input.Text = ''
			end
		end))
		local dragging, dragStart, startPos
		BetterChat:Clean(bar.InputBegan:Connect(function(io)
			if io.UserInputType == Enum.UserInputType.MouseButton1 or io.UserInputType == Enum.UserInputType.Touch then
				dragging, dragStart, startPos = true, io.Position, window.Position
			end
		end))
		BetterChat:Clean(inputService.InputChanged:Connect(function(io)
			if dragging and (io.UserInputType == Enum.UserInputType.MouseMovement or io.UserInputType == Enum.UserInputType.Touch) then
				local delta = io.Position - dragStart
				window.Position = UDim2.fromOffset(startPos.X.Offset + delta.X, startPos.Y.Offset + delta.Y)
			end
		end))
		BetterChat:Clean(inputService.InputEnded:Connect(function(io)
			if dragging and (io.UserInputType == Enum.UserInputType.MouseButton1 or io.UserInputType == Enum.UserInputType.Touch) then
				dragging = false
				SavedPosition:SetValue(window.Position.X.Offset..','..window.Position.Y.Offset)
			end
		end))
		applyPosition()
		restyle()
	end

	local function listen()
		if legacy() then
			local events = replicatedStorage:FindFirstChild('DefaultChatSystemChatEvents')
			local done = events and events:FindFirstChild('OnMessageDoneFiltering')
			if done then
				BetterChat:Clean(done.OnClientEvent:Connect(function(data)
					if type(data) ~= 'table' then return end
					local plr = data.FromSpeaker and playersService:FindFirstChild(data.FromSpeaker)
					push(data.FromSpeaker, data.Message or '', nameColor(plr), plr)
				end))
			else
				local function hook(plr)
					BetterChat:Clean(plr.Chatted:Connect(function(message)
						push(plr.DisplayName, message, nameColor(plr), plr)
					end))
				end
				for _, plr in playersService:GetPlayers() do
					hook(plr)
				end
				BetterChat:Clean(playersService.PlayerAdded:Connect(hook))
			end
		else
			BetterChat:Clean(textChatService.MessageReceived:Connect(function(message)
				local source = message.TextSource
				local plr = source and playersService:GetPlayerByUserId(source.UserId)
				if plr then
					push(plr.DisplayName, message.Text, nameColor(plr), plr)
				else
					local prefix = stripTags(message.PrefixText or '')
					push(prefix ~= '' and prefix:gsub(':%s*$', '') or nil, message.Text, Color3.fromRGB(255, 210, 120))
				end
			end))
		end
	end

	BetterChat = vape.Categories.Utility:CreateModule({
		Name = 'BetterChat',
		Function = function(callback)
			if callback then
				build()
				listen()
				setDefault(HideDefault.Enabled)
				bindNativeChat()
				BetterChat:Clean(inputService.InputBegan:Connect(function(io, processed)
					if not HideDefault.Enabled then return end
					if io.KeyCode == Enum.KeyCode.Escape and window and window.Visible then
						setChatVisible(false, true)
						return
					end
					if io.KeyCode ~= Enum.KeyCode.Slash or inputService:GetFocusedTextBox() then return end
					setChatVisible(true, true)
					task.defer(function()
						if input then
							input:CaptureFocus()
							input.Text = ''
						end
					end)
				end))
			else
				setDefault(false)
				if window then
					window:Destroy()
				end
				window, scroller, input, layout = nil, nil, nil, nil
				table.clear(lines)
				table.clear(chatButtons)
				lastNativeActive = nil
			end
		end,
		Tooltip = 'Replaces the chat window with timestamps, team colours and Roblox chat-button visibility'
	})
	Transparency = BetterChat:CreateSlider({
		Name = 'Transparency',
		Min = 0,
		Max = 1,
		Default = 0.4,
		Decimal = 100,
		Function = restyle
	})
	FontSize = BetterChat:CreateSlider({
		Name = 'Font size',
		Min = 10,
		Max = 22,
		Default = 14,
		Function = restyle
	})
	Timestamps = BetterChat:CreateToggle({
		Name = 'Timestamps',
		Default = true
	})
	HideDefault = BetterChat:CreateToggle({
		Name = 'Hide default chat',
		Default = true,
		Function = function(callback)
			if BetterChat.Enabled then
				setDefault(callback)
			end
		end,
		Tooltip = 'Replaces the default window; the Roblox chat button shows or hides BetterChat'
	})
	MaxMessages = BetterChat:CreateSlider({
		Name = 'Max messages',
		Min = 20,
		Max = 300,
		Default = 100,
		Function = function(val)
			while #lines > val do
				table.remove(lines, 1):Destroy()
			end
		end
	})
	SavedPosition = BetterChat:CreateTextBox({
		Name = 'Window position',
		Default = DEFAULT_POSITION,
		Visible = false,
		Function = applyPosition
	})
end)


--@aether-file Utility/ChatSpammer.lua
run(function()
    local ChatSpammer
    local Lines
    local Mode
    local Delay
    local Hide

    local FLOOD_TEXT = 'You must wait before sending another message.'
    local legacySay
    local hookedLegacy
    local floodWatched = false

    local function watchFloodMessages()
        if floodWatched then return end
        local chat = coreGui:FindFirstChild('ExperienceChat')
        if not chat then return end
        floodWatched = true

        local function hide(message)
            if message and message.ContentText == FLOOD_TEXT then
                pcall(function() message.Visible = false end)
            end
        end

        local function hookList(list)
            if not list then return end
            ChatSpammer:Clean(list.ChildAdded:Connect(function(child)
                task.defer(hide, child)
            end))
            for _, child in list:GetChildren() do
                hide(child)
            end
        end

        hookList(chat:FindFirstChild('RCTScrollContentView', true))
        ChatSpammer:Clean(chat.DescendantAdded:Connect(function(object)
            if object.Name == 'RCTScrollContentView' then
                hookList(object)
            end
        end))
    end

    local function textChannel()
        local configuration = textChatService.ChatInputBarConfiguration
        local channel = configuration and configuration.TargetTextChannel
        if channel then return channel end
        local channels = textChatService:FindFirstChild('TextChannels')
        if not channels then return nil end
        return channels:FindFirstChild('RBXGeneral') or channels:FindFirstChildWhichIsA('TextChannel')
    end

    local function send(message)
        if textChatService.ChatVersion == Enum.ChatVersion.TextChatService then
            local channel = textChannel()
            if not channel then return false end
            return (pcall(function() channel:SendAsync(message) end))
        end
        local request = legacySay
        if not request then
            local events = replicatedStorage:FindFirstChild('DefaultChatSystemChatEvents')
            request = events and events:FindFirstChild('SayMessageRequest')
            legacySay = request
        end
        if not request then return false end
        return (pcall(function() request:FireServer(message, 'All') end))
    end

    local function installLegacyHide()
        local events = replicatedStorage:FindFirstChild('DefaultChatSystemChatEvents')
        if not events then return end
        local event = events:FindFirstChild('OnNewSystemMessage')
        if not event then return end
        local connections = getconnections and getconnections(event.OnClientEvent) or nil
        local connection = connections and connections[1]
        if not connection or type(connection.Function) ~= 'function' then return end

        hookedLegacy = connection.Function
        local original = hookedLegacy
        if hookfunction then
            hookfunction(hookedLegacy, function(data, ...)
                if type(data) == 'table' and tostring(data.Message):find('ChatFloodDetector') then
                    return
                end
                return original(data, ...)
            end)
        end
    end

    local function restoreLegacyHide()
        if not hookedLegacy then return end
        pcall(function()
            if restorefunction then
                restorefunction(hookedLegacy)
            end
        end)
        hookedLegacy = nil
    end

    ChatSpammer = vape.Categories.Utility:CreateModule({
	Name = 'ChatSpammer',
	Function = function(callback)
		if callback then
			if textChatService.ChatVersion == Enum.ChatVersion.TextChatService then
				if Hide.Enabled then watchFloodMessages() end
			elseif replicatedStorage:FindFirstChild('DefaultChatSystemChatEvents') then
				if Hide.Enabled then pcall(installLegacyHide) end
			else
				notif('ChatSpammer', 'unsupported chat', 5, 'warning')
				ChatSpammer:Toggle()
				return
			end

			local ind = 1
			repeat
				local lines = Lines.ListEnabled
				local message
				if Mode.Value == 'Order' and #lines > 0 then
					message = lines[ind] or lines[1]
					ind = (ind % #lines) + 1
				else
					message = #lines > 0 and lines[math.random(1, #lines)] or 'aether on top'
				end

				if type(message) == 'string' and message ~= '' then
					send(message)
				end

				task.wait(tonumber(Delay.Value) or 1)
			until not ChatSpammer.Enabled
		else
			restoreLegacyHide()
			floodWatched = false
			legacySay = nil
		end
	end,
	Tooltip = 'Sends chat messages for you',
    })
    Lines = ChatSpammer:CreateTextList({ Name = 'Lines' })
    Mode = ChatSpammer:CreateDropdown({
	Name = 'Mode',
	List = { 'Random', 'Order' },
    })
    Delay = ChatSpammer:CreateSlider({
	Name = 'Delay',
	Min = 0.1,
	Max = 10,
	Default = 1,
	Decimal = 10,
	Suffix = function(val)
		return val == 1 and 'second' or 'seconds'
	end,
    })
    Hide = ChatSpammer:CreateToggle({
	Name = 'Hide Flood Message',
	Default = true,
	Function = function()
		if ChatSpammer.Enabled then
			ChatSpammer:Toggle()
			ChatSpammer:Toggle()
		end
	end,
    })
end)


--@aether-file Utility/Disabler.lua
run(function()
    local Disabler

    local function silence(signal)
	local ok, connections = pcall(getconnections, signal)
	if not ok or type(connections) ~= 'table' then return end
	for _, v in connections do
		local func = v.Function
		if type(func) == 'function' then
			local ours = type(isexecutorclosure) == 'function' and isexecutorclosure(func)
			if not ours then
				pcall(hookfunction, func, function() end)
			end
		end
	end
    end

    local function characterAdded(char)
	silence(char.RootPart:GetPropertyChangedSignal('CFrame'))
	silence(char.RootPart:GetPropertyChangedSignal('Velocity'))
    end

    Disabler = vape.Categories.Utility:CreateModule({
	Name = 'Disabler',
	Function = function(callback)
		if callback then
			if type(getconnections) ~= 'function' or type(hookfunction) ~= 'function' then
				notif('Disabler', 'Your executor is missing getconnections or hookfunction, so Disabler cannot work here.', 6, 'warning')
				Disabler:Toggle()
				return
			end
			Disabler:Clean(entitylib.Events.LocalAdded:Connect(characterAdded))
			if entitylib.isAlive then
				characterAdded(entitylib.character)
			end
		end
	end,
	Tooltip = 'Hides your movement from the game\'s checks until you respawn',
    })
end)


--@aether-file Utility/Panic.lua
run(function()
	local Panic
	local armedUntil = 0

	local function everyModule()
		local lists = {vape.Modules}
		if vape.Legit and vape.Legit.Modules then
			table.insert(lists, vape.Legit.Modules)
		end
		if vape.Kits and vape.Kits.Modules then
			table.insert(lists, vape.Kits.Modules)
		end
		return lists
	end

	Panic = vape.Categories.Utility:CreateModule({
		Name = 'Panic',
		Function = function(callback)
			if callback then
				local now = tick()
				if now > armedUntil then
					armedUntil = now + 8
					notif('Panic', 'Panic is armed. Activate Panic again within 8 seconds to turn every module off.', 8, 'warning')
					Panic:Toggle()
					return
				end
				armedUntil = 0
				for _, list in everyModule() do
					local enabled = {}
					for _, v in list do
						if v ~= Panic and v.Enabled then
							table.insert(enabled, v)
						end
					end
					for _, v in enabled do
						if v.Enabled then
							pcall(v.Toggle, v)
						end
					end
				end
				if Panic.Enabled then
					Panic:Toggle()
				end
			end
		end,
		Tooltip = 'Press twice to turn off every enabled module',
	})
end)


--@aether-file Utility/Rejoin.lua
run(function()
    local Rejoin

    Rejoin = vape.Categories.Utility:CreateModule({
	Name = 'Rejoin',
	Function = function(callback)
		if callback then
			notif('Rejoin', 'Rejoining...', 5)
			Rejoin:Toggle()
			if playersService.NumPlayers > 1 then
				teleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId)
			else
				teleportService:Teleport(game.PlaceId)
			end
		end
	end,
	Tooltip = 'Rejoins the server',
    })
end)


--@aether-file Utility/ServerHop.lua
run(function()
    local ServerHop
    local Mode
    local SkipVisited

    ServerHop = vape.Categories.Utility:CreateModule({
	Name = 'ServerHop',
	Function = function(callback)
		if callback then
			ServerHop:Toggle()
			task.spawn(serverHop, nil, Mode.Value, SkipVisited.Enabled)
		end
	end,
	Tooltip = 'Teleports you to a different server',
    })
    Mode = ServerHop:CreateDropdown({
	Name = 'Mode',
	List = { 'Least Players', 'Most Players', 'Lowest Ping', 'Highest FPS', 'Random' },
	Default = 'Most Players',
	Tooltip = 'Least Players - the emptiest server\nMost Players - the fullest server with room\nLowest Ping - lowest average ping of the players in it\nHighest FPS - the smoothest running server\nRandom - any open server',
    })
    SkipVisited = ServerHop:CreateToggle({
	Name = 'Skip visited servers',
	Default = true,
	Tooltip = 'Never picks a server you already left this session',
    })
    ServerHop:CreateButton({
	Name = 'Rejoin Previous Server',
	Function = function()
		notif(
			'ServerHop',
			shared.vapeserverhopprevious and 'Rejoining previous server...' or 'Cannot find previous server',
			5
		)
		if shared.vapeserverhopprevious then
			teleportService:TeleportToPlaceInstance(game.PlaceId, shared.vapeserverhopprevious)
		end
	end,
    })
end)


--@aether-file Utility/StaffDetector.lua
run(function()
    local StaffDetector
    local Mode
    local Profile
    local Users
    local Group
    local Role
    local uninjecting = false

    local function getRole(plr, id)
	local suc, res
	for _ = 1, 3 do
		suc, res = pcall(function()
			return plr:GetRankInGroup(id)
		end)
		if suc then
			break
		end
	end
	return suc and res or 0
    end

    local function getLowestStaffRole(roles)
	local member = math.huge
	for _, v in roles do
		if v.Rank > 0 and v.Rank < member then
			member = v.Rank
		end
	end
	local highest = math.huge
	for _, v in roles do
		local low = v.Name:lower()
		local staff = low:find('%f[%a]admin') or low:find('%f[%a]dev') or (low:find('%f[%a]mod') and not low:find('%f[%a]model'))
		if staff and v.Rank > member and v.Rank < highest then
			highest = v.Rank
		end
	end
	return highest, member
    end

    local function playerAdded(plr)
	if not vape.Loaded then
		repeat
			task.wait()
		until vape.Loaded or vape.Loaded == nil
	end
	if not vape.Loaded or uninjecting or plr == lplr then
		return
	end

	local user = table.find(Users.ListEnabled, tostring(plr.UserId))
	if user or getRole(plr, tonumber(Group.Value) or 0) >= (tonumber(Role.Value) or math.huge) then
		notif(
			'StaffDetector',
			'Staff Detected (' .. (user and 'blacklisted_user' or 'staff_role') .. '): ' .. plr.Name,
			60,
			'alert'
		)
		whitelist.customtags[plr.Name] = { { text = 'GAME STAFF', color = Color3.new(1, 0, 0) } }

		if Mode.Value == 'Uninject' then
			if uninjecting then
				return
			end
			uninjecting = true
			task.spawn(function()
				vape:Uninject()
			end)
			game:GetService('StarterGui'):SetCore('SendNotification', {
				Title = 'StaffDetector',
				Text = 'Staff Detected\n' .. plr.Name,
				Duration = 60,
			})
		elseif Mode.Value == 'ServerHop' then
			serverHop()
		elseif Mode.Value == 'Profile' then
			if vape.Profile ~= Profile.Value then
				pcall(function()
					vape:Save()
				end)
				vape.Profile = Profile.Value
				vape:Load(true, Profile.Value)
			end
		elseif Mode.Value == 'AutoConfig' then
			for _, v in vape.Modules do
				if v.Enabled then
					v:Toggle()
				end
			end
		end
	end
    end

    StaffDetector = vape.Categories.Utility:CreateModule({
	Name = 'StaffDetector',
	Function = function(callback)
		if callback then
			if Group.Value == '' or Role.Value == '' then
				local placeinfo = { Creator = { CreatorTargetId = tonumber(Group.Value) } }
				if Group.Value == '' then
					local ok, info = pcall(marketplaceService.GetProductInfo, marketplaceService, game.PlaceId)
					placeinfo = ok and type(info) == 'table' and type(info.Creator) == 'table' and info or {Creator = {}, Description = ''}
					if placeinfo.Creator.CreatorType ~= 'Group' then
						local desc = tostring(placeinfo.Description or ''):split('\n')
						for _, str in desc do
							local _, begin = str:find('roblox.com/groups/')
							if begin then
								local endof = str:find('/', begin + 1)
								placeinfo = {
									Creator = {
										CreatorType = 'Group',
										CreatorTargetId = str:sub(begin + 1, endof - 1),
									},
								}
							end
						end
					end

					if placeinfo.Creator.CreatorType ~= 'Group' then
						notif('StaffDetector', 'Automatic Setup Failed (no group detected)', 60, 'warning')
						return
					end
				end

				local groupinfo = groupService:GetGroupInfoAsync(placeinfo.Creator.CreatorTargetId)
				Group:SetValue(placeinfo.Creator.CreatorTargetId)
				Role:SetValue(getLowestStaffRole(groupinfo.Roles))
			else
				local ok, groupinfo = pcall(groupService.GetGroupInfoAsync, groupService, tonumber(Group.Value))
				if ok and groupinfo and groupinfo.Roles then
					local staff, member = getLowestStaffRole(groupinfo.Roles)
					if (tonumber(Role.Value) or 0) <= member then
						Role:SetValue(staff)
					end
				end
			end

			if Group.Value == '' or Role.Value == '' then
				return
			end

			StaffDetector:Clean(playersService.PlayerAdded:Connect(playerAdded))
			for _, v in playersService:GetPlayers() do
				task.spawn(playerAdded, v)
			end
		end
	end,
	Tooltip = 'Detects staff in your server',
    })
    Mode = StaffDetector:CreateDropdown({
	Name = 'Mode',
	List = { 'Uninject', 'ServerHop', 'Profile', 'AutoConfig', 'Notify' },
	Function = function(val)
		if Profile.Object then
			Profile.Object.Visible = val == 'Profile'
		end
	end,
    })
    Profile = StaffDetector:CreateTextBox({
	Name = 'Profile',
	Default = 'default',
	Darker = true,
	Visible = false,
    })
    Users = StaffDetector:CreateTextList({
	Name = 'Users',
	Placeholder = 'player (userid)',
    })
    Group = StaffDetector:CreateTextBox({
	Name = 'Group',
	Placeholder = 'Group Id',
    })
    Role = StaffDetector:CreateTextBox({
	Name = 'Role',
	Placeholder = 'Role Rank',
    })
end)


--@aether-file Utility/StateSpoofer.lua
run(function()
	local StateSpoofer
	local State
	local Mode

	local hook
	local heartbeat

	local function rakNetAvailable()
		local ok, found = pcall(function()
			return raknet ~= nil and raknet.add_send_hook ~= nil and raknet.remove_send_hook ~= nil
		end)
		return ok and found == true
	end

	local function removeHook()
		if hook then
			pcall(raknet.remove_send_hook, hook)
			hook = nil
		end
		if heartbeat then
			heartbeat:Disconnect()
			heartbeat = nil
		end
	end

	local function restart()
		if StateSpoofer and StateSpoofer.Enabled then
			StateSpoofer:Toggle()
			StateSpoofer:Toggle()
		end
	end

	StateSpoofer = vape.Categories.Utility:CreateModule({
		Name = 'StateSpoofer',
		Function = function(callback)
			removeHook()
			if not callback then return end

			if Mode.Value == 'RakNet' then
				if not rakNetCheck('StateSpoofer') then
					StateSpoofer:Toggle()
					return
				end

				hook = function(packet)
					pcall(function()
						local data = packet.AsBuffer
						local packetId = packet.AsArray and packet.AsArray[1]
						if not packetId and data and buffer.len(data) > 0 then
							packetId = buffer.readu8(data, 0)
						end
						if packetId == 0x1b and data and buffer.len(data) >= 26 then
							local state = Enum.HumanoidStateType[State.Value]
							if state then
								buffer.writeu8(data, 25, state.Value + 32)
								packet:SetData(data)
							end
						end
					end)
				end

				raknet.add_send_hook(hook)
			else
				if type(sethiddenproperty) ~= 'function' then
					notif('StateSpoofer', 'Your executor has no sethiddenproperty, so Direct mode cannot work here.', 6, 'warning')
					StateSpoofer:Toggle()
					return
				end

				heartbeat = runService.Heartbeat:Connect(function()
					if entitylib.isAlive then
						local state = Enum.HumanoidStateType[State.Value]
						if state then
							pcall(sethiddenproperty, entitylib.character.Humanoid, 'NetworkHumanoidState', state.Value)
						end
					end
				end)
			end
		end,
		Tooltip = 'Changes the character state others see'
	})

	local states = {}
	for _, v in Enum.HumanoidStateType:GetEnumItems() do
		if v.Name ~= 'None' then
			table.insert(states, v.Name)
		end
	end

	State = StateSpoofer:CreateDropdown({
		Name = 'Humanoid State',
		List = states
	})

	Mode = StateSpoofer:CreateDropdown({
		Name = 'Mode',
		List = {'RakNet', 'Direct'},
		Default = rakNetAvailable() and 'RakNet' or 'Direct',
		Function = restart,
		Tooltip = 'How it changes the state others see'
	})

	vape:Clean(removeHook)
end)


--@aether-file World/Anti-AFK.lua
run(function()
    local connection

    vape.Categories.World:CreateModule({
        Name = 'Anti-AFK',
        Function = function(callback)
            if callback then
                connection = lplr.Idled:Connect(function()
                    local VirtualUser = game:GetService('VirtualUser')

                    VirtualUser:CaptureController()
                    VirtualUser:ClickButton2(Vector2.new())
                end)
            elseif connection then
                connection:Disconnect()
                connection = nil
            end
        end,
        Tooltip = 'Stops you being kicked for being idle'
    })
end)


--@aether-file World/PromptEditor.lua
run(function()
	local PromptEditor
	local Mode
	local Range
	local Hold
	local Instant
	local ThroughWalls
	local environment = (getgenv and getgenv()) or _G
	local api = environment.AetherInteractExtender or {}

	local originals = environment.__AetherPromptEditorOriginals
	if type(originals) ~= 'table' then
		originals = setmetatable({}, {__mode = 'k'})
		environment.__AetherPromptEditorOriginals = originals
	end
	local applying = setmetatable({}, {__mode = 'k'})
	local MAX_DISTANCE = 1000

	local ATTR_DISTANCE = 'AetherPromptDistance'
	local ATTR_DURATION = 'AetherPromptDuration'
	local ATTR_SIGHT = 'AetherPromptSight'

	local function remember(prompt)
		if originals[prompt] then return true end
		local ok, state = pcall(function()
			local distance = prompt:GetAttribute(ATTR_DISTANCE)
			if type(distance) == 'number' then
				return {
					Distance = distance,
					Duration = prompt:GetAttribute(ATTR_DURATION) or prompt.HoldDuration,
					Sight = prompt:GetAttribute(ATTR_SIGHT)
				}
			end
			local real = {
				Distance = prompt.MaxActivationDistance,
				Duration = prompt.HoldDuration,
				Sight = prompt.RequiresLineOfSight
			}
			prompt:SetAttribute(ATTR_DISTANCE, real.Distance)
			prompt:SetAttribute(ATTR_DURATION, real.Duration)
			prompt:SetAttribute(ATTR_SIGHT, real.Sight)
			return real
		end)
		if ok then
			if type(state.Sight) ~= 'boolean' then state.Sight = true end
			originals[prompt] = state
		end
		return ok
	end

	local function applyPrompt(prompt)
		if not PromptEditor or not PromptEditor.Enabled then return end
		if typeof(prompt) ~= 'Instance' or not prompt:IsA('ProximityPrompt') or not remember(prompt) then return end
		local original = originals[prompt]
		local range = tonumber(Range and Range.Value) or original.Distance or 10
		local distance = (Mode and Mode.Value == 'Expand') and (original.Distance + range) or range
		applying[prompt] = true
		pcall(function()
			prompt.MaxActivationDistance = math.clamp(distance, 0, MAX_DISTANCE)
			prompt.HoldDuration = Instant.Enabled and 0 or Hold.Value
			prompt.RequiresLineOfSight = not ThroughWalls.Enabled
		end)
		applying[prompt] = nil
	end

	local function restorePrompt(prompt, original)
		if not prompt or not prompt.Parent or not original then return end
		applying[prompt] = true
		pcall(function()
			prompt.MaxActivationDistance = original.Distance
			prompt.HoldDuration = original.Duration
			prompt.RequiresLineOfSight = original.Sight
		end)
		applying[prompt] = nil
	end

	local function refresh()
		if not PromptEditor or not PromptEditor.Enabled then return end
		for prompt in originals do
			if prompt.Parent then applyPrompt(prompt) end
		end
	end


	api.IsEnabled = function()
		return PromptEditor and PromptEditor.Enabled == true
	end
	api.Activate = function(prompt)
		if not api.IsEnabled() then return false, 'PromptEditor is disabled' end
		if typeof(prompt) ~= 'Instance' or not prompt:IsA('ProximityPrompt') then return false, 'invalid prompt' end
		applyPrompt(prompt)
		if type(fireproximityprompt) ~= 'function' then return false, 'fireproximityprompt unavailable' end
		local ok, result = pcall(fireproximityprompt, prompt)
		return ok and result ~= false, ok and nil or tostring(result)
	end
	environment.AetherInteractExtender = api
	vape:Clean(function()
		if environment.AetherInteractExtender == api then environment.AetherInteractExtender = nil end
	end)

	PromptEditor = vape.Categories.World:CreateModule({
		Name = 'PromptEditor',
		Tooltip = 'Changes prompt range, hold time and line of sight',
		Function = function(callback)
			if callback then
				PromptEditor:Clean(workspace.DescendantAdded:Connect(applyPrompt))
				PromptEditor:Clean(proximityPromptService.PromptShown:Connect(applyPrompt))
				for _, prompt in workspace:GetDescendants() do applyPrompt(prompt) end
			else
				for prompt, original in originals do restorePrompt(prompt, original) end
				table.clear(applying)
			end
		end
	})
	Mode = PromptEditor:CreateDropdown({Name = 'Mode', List = {'Set', 'Expand'}, Function = refresh})
	Range = PromptEditor:CreateSlider({Name = 'Range', Min = 1, Max = 100, Default = 32, Suffix = ' studs', Function = refresh})
	Hold = PromptEditor:CreateSlider({Name = 'Hold duration', Min = 0, Max = 10, Default = 1, Decimal = 100, Suffix = 's', Function = refresh})
	Instant = PromptEditor:CreateToggle({Name = 'Instant', Tooltip = 'Sets prompt hold duration to zero', Function = refresh})
	ThroughWalls = PromptEditor:CreateToggle({Name = 'Through walls', Tooltip = 'Lets prompts work through walls', Function = refresh})
end)





--@aether-file World/PromptAura.lua
run(function()
	local PromptAura
	local Range
	local RepeatPrompt
	local localPlayer = cloneref(game:GetService('Players')).LocalPlayer
	local proximPromptService = cloneref(game:GetService('ProximityPromptService'))
	local generation = 0
	local completed = setmetatable({}, {__mode = 'k'})
	local nextAttempt = setmetatable({}, {__mode = 'k'})
	local COOLDOWN = 0.2
	local REPEAT_COOLDOWN = 1

	local function rootPart()
		local character = localPlayer.Character
		return character and (character:FindFirstChild('HumanoidRootPart') or character:FindFirstChild('UpperTorso'))
	end

	local function promptPosition(prompt)
		local parent = prompt.Parent
		if typeof(parent) ~= 'Instance' then return nil end
		if parent:IsA('BasePart') then return parent.Position end
		if parent:IsA('Model') and parent.PrimaryPart then return parent.PrimaryPart.Position end
		if parent:IsA('Attachment') then
			local part = parent.Parent
			if part and part:IsA('BasePart') then return parent.WorldPosition end
		end
		local ok, position = pcall(function() return parent:GetPivot().Position end)
		return ok and position or nil
	end

	local function prompts()
		local ok, list = pcall(function() return proximPromptService:GetPrompts() end)
		if ok and type(list) == 'table' then return list end
		local found = {}
		for _, object in workspace:GetDescendants() do
			if object:IsA('ProximityPrompt') then table.insert(found, object) end
		end
		return found
	end

	local function fire(prompt)
		return pcall(function()
			if type(fireproximityprompt) == 'function' then
				fireproximityprompt(prompt)
			else
				prompt:InputHoldBegin()
				task.delay(math.max(prompt.HoldDuration, 0.05), function()
					pcall(function() prompt:InputHoldEnd() end)
				end)
			end
		end)
	end

	local function scan()
		local root = rootPart()
		if not root then return end
		local now = os.clock()
		local maxDistance = Range.Value
		for _, prompt in prompts() do
			if typeof(prompt) == 'Instance' and prompt:IsA('ProximityPrompt') and prompt.Enabled then
				local position = promptPosition(prompt)
				if position and (position - root.Position).Magnitude <= maxDistance then
					local repeatable = RepeatPrompt.Enabled
					if repeatable or not completed[prompt] then
						local last = nextAttempt[prompt] or 0
						if now - last >= (repeatable and REPEAT_COOLDOWN or COOLDOWN) then
							nextAttempt[prompt] = now
							if fire(prompt) then completed[prompt] = true end
						end
					end
				end
			end
		end
	end

	local function stop()
		generation += 1
		table.clear(nextAttempt)
	end

	PromptAura = vape.Categories.World:CreateModule({
		Name = 'PromptAura',
		Tooltip = 'Activates nearby prompts for you',
		Function = function(callback)
			stop()
			if not callback then return end
			local current = generation
			task.spawn(function()
				while generation == current and PromptAura.Enabled do
					pcall(scan)
					task.wait(0.5)
				end
			end)
		end
	})
	Range = PromptAura:CreateSlider({Name = 'Range', Min = 5, Max = 100, Default = 30, Suffix = ' studs', Tooltip = 'How far away a prompt can be and still activate'})
	RepeatPrompt = PromptAura:CreateToggle({Name = 'Repeat same prompt', Default = false, Tooltip = 'Keeps activating the same prompt'})
	PromptAura:Clean(stop)
end)


--@aether-file World/Freecam.lua
run(function()
    local Freecam
    local Speed, Sensitivity, TimeScale
    local Smoothing, SmoothAmount, Acceleration, Deceleration
    local Fov, FovSpeed, Zoom, ZoomFov, ZoomKey
    local Roll, RollSpeed, Tilt
    local Shake, ShakeAmount, ShakeSpeed
    local Dof, AutoFocus, FocusDistance, FocusRange, DofStrength
    local MotionBlur, MotionBlurAmount
    local Orbit, OrbitDirection, OrbitSpeed, OrbitDistance
    local Dolly, DollyDirection, DollySpeed
    local KeyframeTime, KeyframeEase, KeyframeLoop
    local PathName, PathTarget, PathAction, KeyframeIndex
    local HideHud
    local Collision

    local starterGui = cloneref(game:GetService('StarterGui'))
    local bindName = 'AetherV2Freecam'..httpService:GenerateGUID(false)

    local active = false
    local restore = {}
    local dofEffect, blurEffect
    local hiddenGuis, disabledEffects = {}, {}

    local pos, yaw, pitch = Vector3.zero, 0, 0
    local smoothPos, smoothYaw, smoothPitch = Vector3.zero, 0, 0
    local velocity = Vector3.zero
    local roll, manualRoll, fov, focus, blurSize = 0, 0, 70, 25, 0
    local orbitPivot, orbitAngle
    local shakeClock, firstFrame = 0, true
    local lastPos, lastYaw
    local keyframes, playback = {}, nil
    local pathFolder = 'MeowClient/profiles/camera-paths'

    local function safePathName()
        return tostring(PathName and PathName.Value or ''):gsub('[^%w%-%_ ]', ''):sub(1, 40)
    end

    local function encodeFrames()
        local out = {}
        for _, frame in keyframes do
            table.insert(out, {Position = {frame.Position.X, frame.Position.Y, frame.Position.Z}, Yaw = frame.Yaw, Pitch = frame.Pitch, Roll = frame.Roll, Fov = frame.Fov})
        end
        return out
    end

    local function decodeFrames(data)
        if type(data) ~= 'table' then return false end
        local out = {}
        for _, frame in data do
            if type(frame) ~= 'table' or type(frame.Position) ~= 'table' or #frame.Position ~= 3 then return false end
            table.insert(out, {Position = Vector3.new(tonumber(frame.Position[1]), tonumber(frame.Position[2]), tonumber(frame.Position[3])), Yaw = tonumber(frame.Yaw), Pitch = tonumber(frame.Pitch), Roll = tonumber(frame.Roll), Fov = tonumber(frame.Fov)})
            if not out[#out].Yaw or not out[#out].Pitch or not out[#out].Roll or not out[#out].Fov then return false end
        end
        keyframes = out
        return true
    end

    local function camera()
        gameCamera = workspace.CurrentCamera or gameCamera
        return gameCamera
    end

    local function approach(rate, dt)
        return 1 - math.exp(-math.max(rate, 0) * dt)
    end

    local function shortestAngle(from, to)
        return (to - from + math.pi) % (math.pi * 2) - math.pi
    end

    local function inputAllowed()
        local suc, menu = pcall(function()
            return vape.gui.ScaledGui.ClickGui.Visible
        end)
        return (not (suc and menu)) and (not inputService:GetFocusedTextBox())
    end

    local function keyDown(key)
        return inputService:IsKeyDown(key)
    end

    local function named(name)
        local suc, key = pcall(function()
            return Enum.KeyCode[name]
        end)
        return suc and key and inputService:IsKeyDown(key) or false
    end


    local function suspendEffects()
        for _, effect in lightingService:GetChildren() do
            if (effect:IsA('DepthOfFieldEffect') or effect:IsA('BlurEffect'))
                and effect ~= dofEffect and effect ~= blurEffect and effect.Enabled then
                table.insert(disabledEffects, effect)
                effect.Enabled = false
            end
        end
    end

    local function releaseEffects()
        for _, effect in disabledEffects do
            pcall(function()
                effect.Enabled = true
            end)
        end
        table.clear(disabledEffects)
    end

    local function updateDof(dt)
        if not Dof.Enabled then
            if dofEffect then
                dofEffect:Destroy()
                dofEffect = nil
                if not blurEffect then
                    releaseEffects()
                end
            end
            return
        end
        if not dofEffect then
            suspendEffects()
            dofEffect = Instance.new('DepthOfFieldEffect')
            dofEffect.Name = 'AetherV2FreecamDOF'
            dofEffect.FarIntensity = 0
            dofEffect.NearIntensity = 0
            dofEffect.FocusDistance = focus
            dofEffect.Parent = lightingService
        end

        local target = FocusDistance.Value
        if AutoFocus.Enabled then
            local cam = camera()
            local params = RaycastParams.new()
            params.FilterType = Enum.RaycastFilterType.Exclude
            params.FilterDescendantsInstances = {cam, lplr.Character}
            local hit = workspace:Raycast(cam.CFrame.Position, cam.CFrame.LookVector * 2000, params)
            target = hit and (hit.Position - cam.CFrame.Position).Magnitude or FocusDistance.Value
        end
        focus += (target - focus) * approach(AutoFocus.Enabled and 4 or 8, dt)

        dofEffect.FocusDistance = focus
        dofEffect.InFocusRadius = FocusRange.Value
        dofEffect.FarIntensity = DofStrength.Value / 100
        dofEffect.NearIntensity = (DofStrength.Value / 100) * 0.6
    end

    local bedfight = game.GameId == 7534782259
    local function blurAllowed()
        local bypass = vape.Modules.AntiBanwave
        return not bedfight or (bypass ~= nil and bypass.Enabled)
    end

    local function updateMotionBlur(dt, moveSpeed, turnSpeed)
        if not MotionBlur.Enabled or not blurAllowed() then
            if blurEffect then
                blurEffect:Destroy()
                blurEffect = nil
                if not dofEffect then
                    releaseEffects()
                end
            end
            return
        end
        if not blurEffect then
            suspendEffects()
            blurEffect = Instance.new('BlurEffect')
            blurEffect.Name = 'AetherV2FreecamBlur'
            blurEffect.Size = 0
            blurEffect.Parent = lightingService
        end
        local target = math.clamp((moveSpeed / 90) + (turnSpeed / 2.2), 0, 1) * 24 * (MotionBlurAmount.Value / 100)
        blurSize += (target - blurSize) * approach(9, dt)
        blurEffect.Size = blurSize
    end


    local function showInterface()
        if type(restore.CoreGui) == 'table' then
            for kind, enabled in restore.CoreGui do
                pcall(function()
                    starterGui:SetCoreGuiEnabled(kind, enabled)
                end)
            end
        end
        for _, screen in hiddenGuis do
            pcall(function()
                screen.Enabled = true
            end)
        end
        table.clear(hiddenGuis)
    end

    local function isOwnGui(screen)
        local suc, menu = pcall(function()
            return vape.gui
        end)
        if not suc or typeof(menu) ~= 'Instance' then return false end
        return screen == menu or screen:IsDescendantOf(menu) or menu:IsDescendantOf(screen)
    end

    local function hideInterface()
        if not HideHud.Enabled then return end
        pcall(function()
            starterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, false)
        end)
        local playerGui = lplr:FindFirstChildOfClass('PlayerGui')
        if playerGui then
            for _, screen in playerGui:GetChildren() do
                if screen:IsA('LayerCollector') and screen.Enabled and not isOwnGui(screen) then
                    table.insert(hiddenGuis, screen)
                    screen.Enabled = false
                end
            end
        end
    end

    local function refreshInterface()
        if not active then return end
        showInterface()
        hideInterface()
    end


    local function snapshot()
        return {Position = pos, Yaw = yaw, Pitch = pitch, Roll = roll, Fov = fov}
    end

    local function splinePoint(a, b, c, d, t)
        local t2, t3 = t * t, t * t * t
        return (b * 2 + (c - a) * t + (a * 2 - b * 5 + c * 4 - d) * t2 + (b * 3 - a - c * 3 + d) * t3) * 0.5
    end

    local function frameAt(index)
        local count = #keyframes
        if count == 0 then return nil end
        if KeyframeLoop.Enabled then
            return keyframes[((index - 1) % count) + 1]
        end
        return keyframes[math.clamp(index, 1, count)]
    end

    local function stopPlayback()
        if not playback then return end
        playback = nil
        pos, yaw, pitch = smoothPos, smoothYaw, smoothPitch
        manualRoll = roll
        velocity = Vector3.zero
    end

    local function startPlayback()
        if #keyframes < 2 then
            notif('Freecam', 'Save at least two keyframes first', 5, 'alert')
            return
        end
        playback = {Index = 1, Alpha = 0}
    end

    local function stepPlayback(dt)
        playback.Alpha += dt / math.max(KeyframeTime.Value, 0.05)

        while playback.Alpha >= 1 do
            playback.Alpha -= 1
            playback.Index += 1
            local lastSegment = KeyframeLoop.Enabled and #keyframes or (#keyframes - 1)
            if playback.Index > lastSegment then
                if KeyframeLoop.Enabled then
                    playback.Index = 1
                else
                    local last = keyframes[#keyframes]
                    pos, yaw, pitch, roll, fov = last.Position, last.Yaw, last.Pitch, last.Roll, last.Fov
                    smoothPos, smoothYaw, smoothPitch = pos, yaw, pitch
                    manualRoll = roll
                    playback = nil
                    return
                end
            end
        end

        local from, to = frameAt(playback.Index), frameAt(playback.Index + 1)
        if not (from and to) then
            playback = nil
            return
        end

        local t = playback.Alpha
        if KeyframeEase.Enabled then
            t = t * t * (3 - 2 * t)
        end

        if #keyframes > 2 then
            pos = splinePoint(frameAt(playback.Index - 1).Position, from.Position, to.Position, frameAt(playback.Index + 2).Position, t)
        else
            pos = from.Position:Lerp(to.Position, t)
        end
        yaw = from.Yaw + shortestAngle(from.Yaw, to.Yaw) * t
        pitch = from.Pitch + (to.Pitch - from.Pitch) * t
        roll = from.Roll + (to.Roll - from.Roll) * t
        fov = from.Fov + (to.Fov - from.Fov) * t
        smoothPos, smoothYaw, smoothPitch = pos, yaw, pitch
    end


    local function step(realDt)
        local cam = camera()
        if not cam then return end
        if cam.CameraType ~= Enum.CameraType.Scriptable then
            cam.CameraType = Enum.CameraType.Scriptable
        end

        local dt = math.min(realDt, 0.1) * (TimeScale.Value / 100)
        local allowed = inputAllowed()

        if allowed then
            inputService.MouseBehavior = Enum.MouseBehavior.LockCurrentPosition
            inputService.MouseIconEnabled = false
        else
            inputService.MouseBehavior = restore.MouseBehavior or Enum.MouseBehavior.Default
            inputService.MouseIconEnabled = true
            firstFrame = true
        end

        if playback then
            if allowed and (keyDown(Enum.KeyCode.W) or keyDown(Enum.KeyCode.A) or keyDown(Enum.KeyCode.S) or keyDown(Enum.KeyCode.D)) then
                stopPlayback()
            else
                stepPlayback(dt)
            end
        end

        local facing = CFrame.fromEulerAnglesYXZ(pitch, yaw, 0)

        if not playback then
            if allowed and not firstFrame then
                local delta = inputService:GetMouseDelta()
                yaw -= delta.X * (Sensitivity.Value / 360)
                pitch = math.clamp(pitch - delta.Y * (Sensitivity.Value / 360), -1.5, 1.5)
                facing = CFrame.fromEulerAnglesYXZ(pitch, yaw, 0)
            end
            firstFrame = false

            local forward = (allowed and keyDown(Enum.KeyCode.W) and 1 or 0) - (allowed and keyDown(Enum.KeyCode.S) and 1 or 0)
            local side = (allowed and keyDown(Enum.KeyCode.D) and 1 or 0) - (allowed and keyDown(Enum.KeyCode.A) and 1 or 0)
            local rise = (allowed and keyDown(Enum.KeyCode.E) and 1 or 0) - (allowed and keyDown(Enum.KeyCode.Q) and 1 or 0)

            local direction = (facing.RightVector * side) + (facing.UpVector * rise) + (facing.LookVector * forward)
            if direction.Magnitude > 0 then
                direction = direction.Unit
            end

            local target = direction * (Speed.Value * ((allowed and keyDown(Enum.KeyCode.LeftShift)) and 0.25 or 1))

            if Dolly.Enabled then
                target += facing.LookVector * (DollySpeed.Value * (DollyDirection.Value == 'Backward' and -1 or 1))
            end

            if Smoothing.Enabled then
                local speedingUp = target.Magnitude > velocity.Magnitude
                velocity = velocity:Lerp(target, approach(speedingUp and Acceleration.Value or Deceleration.Value, dt))
            else
                velocity = target
            end
            local nextPosition = pos + velocity * dt
            if Collision.Enabled then
                local params = RaycastParams.new()
                params.FilterType = Enum.RaycastFilterType.Exclude
                params.FilterDescendantsInstances = {cam, lplr.Character}
                local hit = workspace:Raycast(pos, nextPosition - pos, params)
                if hit then
                    nextPosition = hit.Position + hit.Normal * 0.35
                    velocity -= hit.Normal * velocity:Dot(hit.Normal)
                end
            end
            pos = nextPosition

            if Orbit.Enabled then
                if not orbitPivot then
                    local params = RaycastParams.new()
                    params.FilterType = Enum.RaycastFilterType.Exclude
                    params.FilterDescendantsInstances = {cam, lplr.Character}
                    local hit = workspace:Raycast(pos, facing.LookVector * (OrbitDistance.Value * 4), params)
                    orbitPivot = hit and hit.Position or (pos + facing.LookVector * OrbitDistance.Value)
                    local offset = pos - orbitPivot
                    orbitAngle = math.atan2(offset.X, offset.Z)
                end
                orbitAngle += math.rad(OrbitSpeed.Value) * (OrbitDirection.Value == 'Anticlockwise' and -1 or 1) * dt
                local height = pos.Y - orbitPivot.Y
                pos = orbitPivot + Vector3.new(math.sin(orbitAngle) * OrbitDistance.Value, height, math.cos(orbitAngle) * OrbitDistance.Value)
                local toPivot = orbitPivot - pos
                if toPivot.Magnitude > 0.001 then
                    yaw = math.atan2(-toPivot.X, -toPivot.Z)
                    pitch = math.clamp(math.asin(math.clamp(toPivot.Unit.Y, -1, 1)), -1.5, 1.5)
                end
            elseif orbitPivot then
                orbitPivot, orbitAngle = nil, nil
            end

            if Roll.Enabled then
                if allowed then
                    manualRoll += math.rad(RollSpeed.Value) * ((named('C') and 1 or 0) - (named('Z') and 1 or 0)) * dt
                end
            else
                manualRoll = 0
            end
            local bank = (Roll.Enabled and allowed) and ((keyDown(Enum.KeyCode.D) and 1 or 0) - (keyDown(Enum.KeyCode.A) and 1 or 0)) or 0
            local rollTarget = manualRoll + math.rad(Roll.Enabled and Tilt.Value or 0) * bank
            roll += (rollTarget - roll) * approach(8, dt)

            local wantedFov = (Zoom.Enabled and allowed and named(ZoomKey.Value)) and ZoomFov.Value or Fov.Value
            fov += (wantedFov - fov) * approach(FovSpeed.Value / 10, dt)

            if Smoothing.Enabled then
                local alpha = approach(SmoothAmount.Value / 10, dt)
                smoothPos = smoothPos:Lerp(pos, alpha)
                smoothYaw += shortestAngle(smoothYaw, yaw) * alpha
                smoothPitch += (pitch - smoothPitch) * alpha
            else
                smoothPos, smoothYaw, smoothPitch = pos, yaw, pitch
            end
        end

        local moveSpeed = (smoothPos - (lastPos or smoothPos)).Magnitude / math.max(realDt, 0.001)
        local turnSpeed = math.abs(shortestAngle(lastYaw or smoothYaw, smoothYaw)) / math.max(realDt, 0.001)
        lastPos, lastYaw = smoothPos, smoothYaw

        local frame = CFrame.new(smoothPos) * CFrame.fromEulerAnglesYXZ(smoothPitch, smoothYaw, roll)

        if Shake.Enabled then
            shakeClock += dt * ShakeSpeed.Value
            local amp = ShakeAmount.Value / 100
            frame = frame
                * CFrame.new(math.noise(shakeClock, 0, 0) * amp * 0.35, math.noise(0, shakeClock, 0) * amp * 0.35, 0)
                * CFrame.Angles(
                    math.noise(shakeClock, 3.7, 0) * amp * 0.05,
                    math.noise(1.3, shakeClock, 0) * amp * 0.05,
                    math.noise(0, 5.1, shakeClock) * amp * 0.09
                )
        end

        cam.CFrame = frame
        cam.FieldOfView = math.clamp(fov, 1, 120)

        updateDof(dt)
        updateMotionBlur(dt, moveSpeed, turnSpeed)
    end


    local function enter()
        local cam = camera()
        if not cam then return false end

        restore.CameraType = cam.CameraType
        restore.FieldOfView = cam.FieldOfView
        restore.CameraSubject = cam.CameraSubject
        restore.MouseBehavior = inputService.MouseBehavior
        restore.MouseIcon = inputService.MouseIconEnabled
        restore.CoreGui = {}
        for _, kind in Enum.CoreGuiType:GetEnumItems() do
            if kind ~= Enum.CoreGuiType.All then
                pcall(function()
                    restore.CoreGui[kind] = starterGui:GetCoreGuiEnabled(kind)
                end)
            end
        end

        pos = cam.CFrame.Position
        local look = cam.CFrame.LookVector
        yaw = math.atan2(-look.X, -look.Z)
        pitch = math.asin(math.clamp(look.Y, -1, 1))
        smoothPos, smoothYaw, smoothPitch = pos, yaw, pitch
        velocity = Vector3.zero
        roll, manualRoll = 0, 0
        fov = cam.FieldOfView
        focus = FocusDistance.Value
        blurSize = 0
        orbitPivot, orbitAngle, playback = nil, nil, nil
        firstFrame = true
        lastPos, lastYaw = nil, nil

        active = true
        cam.CameraType = Enum.CameraType.Scriptable
        hideInterface()
        pcall(function()
            runService:UnbindFromRenderStep(bindName)
        end)

        contextService:BindActionAtPriority(
            bindName,
            function()
                return Enum.ContextActionResult.Sink
            end,
            false,
            Enum.ContextActionPriority.High.Value,
            Enum.KeyCode.W,
            Enum.KeyCode.A,
            Enum.KeyCode.S,
            Enum.KeyCode.D,
            Enum.KeyCode.E,
            Enum.KeyCode.Q,
            Enum.KeyCode.Space,
            Enum.KeyCode.Up,
            Enum.KeyCode.Down,
            Enum.KeyCode.Left,
            Enum.KeyCode.Right
        )
        return true
    end

    local function leave()
        if not active then return end
        active = false

        pcall(function()
            contextService:UnbindAction(bindName)
        end)
        pcall(function()
            runService:UnbindFromRenderStep(bindName)
        end)

        if dofEffect then
            dofEffect:Destroy()
            dofEffect = nil
        end
        if blurEffect then
            blurEffect:Destroy()
            blurEffect = nil
        end
        releaseEffects()
        showInterface()

        local cam = camera()
        if cam then
            pcall(function()
                cam.FieldOfView = restore.FieldOfView or cam.FieldOfView
                if restore.CameraSubject then
                    cam.CameraSubject = restore.CameraSubject
                end
                cam.CameraType = restore.CameraType or Enum.CameraType.Custom
            end)
        end
        pcall(function()
            inputService.MouseBehavior = restore.MouseBehavior or Enum.MouseBehavior.Default
            inputService.MouseIconEnabled = restore.MouseIcon == nil and true or restore.MouseIcon
        end)
        playback = nil
        table.clear(restore)
    end

    Freecam = vape.Categories.World:CreateModule({
	Name = 'Freecam',
	Function = function(callback)
		if callback then
			if not enter() then
				return
			end
			runService:BindToRenderStep(bindName, Enum.RenderPriority.Camera.Value + 1, function(dt)
				if not Freecam.Enabled then return end
				local ok, err = pcall(step, dt)
				if not ok then
					warn('[AetherV2] Freecam: '..tostring(err))
				end
			end)
			Freecam:Clean(leave)
		else
			leave()
		end
	end,
	Tooltip = 'Flies the camera freely and records camera moves',
    })

    Speed = Freecam:CreateSlider({
	Name = 'Speed',
	Min = 1,
	Max = 400,
	Default = 50,
	Suffix = function(val)
		return val == 1 and 'stud' or 'studs'
	end,
	Tooltip = 'Hold Shift for a quarter of the speed'
    })
    Sensitivity = Freecam:CreateSlider({
	Name = 'Sensitivity',
	Min = 0.05,
	Max = 3,
	Default = 0.9,
	Decimal = 100
    })
    TimeScale = Freecam:CreateSlider({
	Name = 'Slow motion',
	Min = 5,
	Max = 100,
	Default = 100,
	Suffix = '%',
	Tooltip = 'Slows every camera move at once'
    })

    Smoothing = Freecam:CreateToggle({
	Name = 'Smoothing',
	Default = true,
	Function = function(call)
		for _, option in {SmoothAmount, Acceleration, Deceleration} do
			if option and option.Object then
				option.Object.Visible = call
			end
		end
	end,
	Tooltip = 'Eases the camera\'s movement'
    })
    SmoothAmount = Freecam:CreateSlider({
	Name = 'Smooth amount',
	Min = 1,
	Max = 100,
	Default = 70,
	Darker = true,
	Tooltip = 'How strongly it smooths'
    })
    Acceleration = Freecam:CreateSlider({
	Name = 'Acceleration',
	Min = 1,
	Max = 40,
	Default = 10,
	Darker = true
    })
    Deceleration = Freecam:CreateSlider({
	Name = 'Deceleration',
	Min = 1,
	Max = 40,
	Default = 6,
	Darker = true
    })

    Fov = Freecam:CreateSlider({
	Name = 'Field of view',
	Min = 15,
	Max = 120,
	Default = 70
    })
    FovSpeed = Freecam:CreateSlider({
	Name = 'FOV transition',
	Min = 1,
	Max = 100,
	Default = 35,
	Tooltip = 'How fast your field of view changes'
    })
    Zoom = Freecam:CreateToggle({
	Name = 'Zoom',
	Function = function(call)
		for _, option in {ZoomFov, ZoomKey} do
			if option and option.Object then
				option.Object.Visible = call
			end
		end
	end,
	Tooltip = 'Hold a key to zoom in'
    })
    ZoomFov = Freecam:CreateSlider({
	Name = 'Zoom FOV',
	Min = 3,
	Max = 90,
	Default = 25,
	Darker = true,
	Visible = false
    })
    ZoomKey = Freecam:CreateDropdown({
	Name = 'Zoom key',
	List = {'X', 'C', 'V', 'F', 'G', 'R', 'T', 'LeftControl', 'LeftAlt'},
	Default = 'X',
	Darker = true,
	Visible = false
    })

    Roll = Freecam:CreateToggle({
	Name = 'Roll and tilt',
	Function = function(call)
		for _, option in {RollSpeed, Tilt} do
			if option and option.Object then
				option.Object.Visible = call
			end
		end
	end,
	Tooltip = 'Z and C roll the camera'
    })
    RollSpeed = Freecam:CreateSlider({
	Name = 'Roll speed',
	Min = 5,
	Max = 180,
	Default = 45,
	Suffix = 'deg/s',
	Darker = true,
	Visible = false
    })
    Tilt = Freecam:CreateSlider({
	Name = 'Strafe tilt',
	Min = 0,
	Max = 30,
	Default = 6,
	Suffix = 'deg',
	Darker = true,
	Visible = false,
	Tooltip = 'Banks into sideways moves'
    })

    Shake = Freecam:CreateToggle({
	Name = 'Camera shake',
	Function = function(call)
		for _, option in {ShakeAmount, ShakeSpeed} do
			if option and option.Object then
				option.Object.Visible = call
			end
		end
	end,
	Tooltip = 'Handheld wobble'
    })
    ShakeAmount = Freecam:CreateSlider({
	Name = 'Shake amount',
	Min = 1,
	Max = 100,
	Default = 25,
	Darker = true,
	Visible = false
    })
    ShakeSpeed = Freecam:CreateSlider({
	Name = 'Shake speed',
	Min = 0.1,
	Max = 10,
	Default = 1.5,
	Decimal = 10,
	Darker = true,
	Visible = false
    })

    Dof = Freecam:CreateToggle({
	Name = 'Depth of field',
	Function = function(call)
		for _, option in {AutoFocus, FocusDistance, FocusRange, DofStrength} do
			if option and option.Object then
				option.Object.Visible = call
			end
		end
	end
    })
    AutoFocus = Freecam:CreateToggle({
	Name = 'Auto focus',
	Default = true,
	Darker = true,
	Visible = false,
	Tooltip = 'Focuses on the centre of the frame'
    })
    FocusDistance = Freecam:CreateSlider({
	Name = 'Focus distance',
	Min = 1,
	Max = 500,
	Default = 25,
	Suffix = 'studs',
	Darker = true,
	Visible = false
    })
    FocusRange = Freecam:CreateSlider({
	Name = 'In focus range',
	Min = 1,
	Max = 200,
	Default = 20,
	Suffix = 'studs',
	Darker = true,
	Visible = false
    })
    DofStrength = Freecam:CreateSlider({
	Name = 'Blur strength',
	Min = 1,
	Max = 100,
	Default = 70,
	Darker = true,
	Visible = false
    })

    MotionBlur = Freecam:CreateGroup({
	Name = 'Motion blur',
	Tooltip = 'Blurs with the speed of the move'
    })
    MotionBlurAmount = MotionBlur:CreateSlider({
	Name = 'Motion blur amount',
	Min = 1,
	Max = 100,
	Default = 35,
	Darker = true
    })

    Orbit = Freecam:CreateToggle({
	Name = 'Orbit',
	Function = function(call)
		for _, option in {OrbitDirection, OrbitSpeed, OrbitDistance} do
			if option and option.Object then
				option.Object.Visible = call
			end
		end
	end,
	Tooltip = 'Circles whatever you were pointed at'
    })
    OrbitDirection = Freecam:CreateDropdown({
	Name = 'Orbit direction',
	List = {'Clockwise', 'Anticlockwise'},
	Default = 'Clockwise',
	Darker = true,
	Visible = false
    })
    OrbitSpeed = Freecam:CreateSlider({
	Name = 'Orbit speed',
	Min = 1,
	Max = 120,
	Default = 15,
	Suffix = 'deg/s',
	Darker = true,
	Visible = false
    })
    OrbitDistance = Freecam:CreateSlider({
	Name = 'Orbit distance',
	Min = 3,
	Max = 200,
	Default = 25,
	Suffix = 'studs',
	Darker = true,
	Visible = false
    })

    Dolly = Freecam:CreateToggle({
	Name = 'Dolly',
	Function = function(call)
		for _, option in {DollyDirection, DollySpeed} do
			if option and option.Object then
				option.Object.Visible = call
			end
		end
	end,
	Tooltip = 'Creeps along the camera axis on its own'
    })
    DollyDirection = Freecam:CreateDropdown({
	Name = 'Dolly direction',
	List = {'Forward', 'Backward'},
	Default = 'Forward',
	Darker = true,
	Visible = false
    })
    DollySpeed = Freecam:CreateSlider({
	Name = 'Dolly speed',
	Min = 0.5,
	Max = 60,
	Default = 4,
	Decimal = 10,
	Darker = true,
	Visible = false
    })

    Freecam:CreateButton({
	Name = 'Save keyframe',
	Function = function()
		if not Freecam.Enabled then
			notif('Freecam', 'Turn Freecam on first', 5, 'alert')
			return
		end
		table.insert(keyframes, snapshot())
		notif('Freecam', 'Keyframe '..#keyframes..' saved', 3, 'info')
	end,
	Tooltip = 'Saves the camera\'s position and direction'
    })
    Freecam:CreateButton({
	Name = 'Play keyframes',
	Function = function()
		if not Freecam.Enabled then
			notif('Freecam', 'Turn Freecam on first', 5, 'alert')
			return
		end
		if playback then
			stopPlayback()
		else
			startPlayback()
		end
	end,
	Tooltip = 'Runs the path, or stops one already running'
    })
    Freecam:CreateButton({
	Name = 'Clear keyframes',
	Function = function()
		stopPlayback()
		table.clear(keyframes)
		notif('Freecam', 'Keyframes cleared', 3, 'info')
	end
    })
    PathName = Freecam:CreateTextBox({Name = 'Path name', Placeholder = 'Camera path'})
    PathTarget = Freecam:CreateTextBox({Name = 'Path copy name', Placeholder = 'New name for rename or duplicate'})
    PathAction = Freecam:CreateDropdown({Name = 'Path action', List = {'Save', 'Load', 'Duplicate', 'Rename', 'Delete', 'Update keyframe', 'Delete keyframe'}})
    KeyframeIndex = Freecam:CreateSlider({Name = 'Keyframe', Min = 1, Max = 100, Default = 1, Darker = true})
    Freecam:CreateButton({
        Name = 'Apply path action',
        Function = function()
            local name, action = safePathName(), PathAction.Value
            if name == '' then notif('Freecam', 'Enter a path name', 4, 'alert'); return end
            if not isfolder(pathFolder) then makefolder(pathFolder) end
            local path = pathFolder..'/'..name..'.json'
            if action == 'Save' or action == 'Duplicate' then
                if #keyframes == 0 then notif('Freecam', 'Add a keyframe first', 4, 'alert'); return end
                local target = action == 'Duplicate' and tostring(PathTarget.Value):gsub('[^%w%-%_ ]', ''):sub(1, 40) or name
                if target == '' then notif('Freecam', 'Enter a copy name', 4, 'alert'); return end
                writefile(pathFolder..'/'..target..'.json', httpService:JSONEncode(encodeFrames()))
            elseif action == 'Load' then
                local ok, data = pcall(function() return httpService:JSONDecode(readfile(path)) end)
                if not ok or not decodeFrames(data) then notif('Freecam', 'Camera path is missing or corrupt', 5, 'alert'); return end
            elseif action == 'Rename' then
                if not isfile(path) then notif('Freecam', 'Camera path not found', 4, 'alert'); return end
                local renamed = tostring(PathTarget.Value):gsub('[^%w%-%_ ]', ''):sub(1, 40)
                if renamed == '' then notif('Freecam', 'Enter a new name', 4, 'alert'); return end
                writefile(pathFolder..'/'..renamed..'.json', readfile(path)); delfile(path)
            elseif action == 'Delete' then
                if isfile(path) then delfile(path) end
            elseif action == 'Update keyframe' then
                local index = math.clamp(KeyframeIndex.Value, 1, #keyframes)
                if not keyframes[index] then notif('Freecam', 'Keyframe not found', 4, 'alert'); return end
                keyframes[index] = snapshot()
            elseif action == 'Delete keyframe' then
                local index = math.clamp(KeyframeIndex.Value, 1, #keyframes)
                if keyframes[index] then table.remove(keyframes, index) end
            end
            notif('Freecam', action..' complete', 3, 'info')
        end
    })
    KeyframeTime = Freecam:CreateSlider({
	Name = 'Keyframe time',
	Min = 0.2,
	Max = 30,
	Default = 4,
	Decimal = 10,
	Suffix = 'sec',
	Darker = true,
	Tooltip = 'Seconds between keyframes'
    })
    KeyframeEase = Freecam:CreateToggle({
	Name = 'Ease keyframes',
	Default = true,
	Darker = true,
	Tooltip = 'Slows into and out of each one'
    })
    KeyframeLoop = Freecam:CreateToggle({
	Name = 'Loop keyframes',
	Darker = true
    })

    HideHud = Freecam:CreateToggle({
	Name = 'Hide HUD',
	Function = refreshInterface,
	Tooltip = 'Hides the game interface while filming'
    })
    Collision = Freecam:CreateToggle({Name = 'Camera collision', Default = true, Tooltip = 'Slides along solid geometry'})
end)


--@aether-file World/ForcePlayerCollisions.lua
run(function()
	local ForcePlayerCollisions
	local Mode
	local ForceCollision
	local Targets

	local originals = setmetatable({}, {__mode = 'k'})
	local hitboxes = setmetatable({}, {__mode = 'k'})
	local sight = RaycastParams.new()
	sight.FilterType = Enum.RaycastFilterType.Exclude

	local bodyCache = setmetatable({}, {__mode = 'k'})
	local function getBodyParts(character)
		if not character then
			return {}
		end
		local cached = bodyCache[character]
		if cached and os.clock() - cached.At < 1 then
			return cached.Parts
		end
		local parts = {}
		bodyCache[character] = {Parts = parts, At = os.clock()}

		for _, part in ipairs(character:GetChildren()) do
			if part:IsA('BasePart')
				and part.Name ~= 'HumanoidRootPart'
				and part.Name ~= 'Humanoid' then
				table.insert(parts, part)
			end
		end

		return parts
	end

	local function applyReal(character, state)
		if not character then return end

		for _, part in ipairs(getBodyParts(character)) do
			if originals[part] == nil then
				originals[part] = part.CanCollide
			end

			if part.CanCollide ~= state then
				part.CanCollide = state
			end
		end
	end

	local function restoreReal()
		for part, state in pairs(originals) do
			if part and part.Parent then
				part.CanCollide = state
			end

			originals[part] = nil
		end
	end

	local function removeHitbox(character)
		local folder = hitboxes[character]

		if folder then
			folder:Destroy()
			hitboxes[character] = nil
		end
	end

	local function createHitbox(character)
		if not character or not character.Parent then
			return
		end

		removeHitbox(character)

		local folder = Instance.new('Folder')
		folder.Name = 'PlayerCollisionHitbox'
		folder.Parent = character

		hitboxes[character] = folder

		for _, original in ipairs(getBodyParts(character)) do
			local hitbox = Instance.new('Part')
			hitbox.Name = original.Name .. '_Collision'
			hitbox.Size = original.Size
			hitbox.CFrame = original.CFrame
			hitbox.Transparency = 1
			hitbox.CanCollide = true
			hitbox.CanTouch = false
			hitbox.CanQuery = false
			hitbox.CastShadow = false
			hitbox.Massless = true
			hitbox.Anchored = false
			hitbox.Parent = folder

			local weld = Instance.new('WeldConstraint')
			weld.Part0 = hitbox
			weld.Part1 = original
			weld.Parent = hitbox
		end
	end

	local function clearHitboxes()
		for character, folder in pairs(hitboxes) do
			if folder then
				folder:Destroy()
			end

			hitboxes[character] = nil
		end
	end

	local function invisible(character)
		local root = character:FindFirstChild('HumanoidRootPart')
		return root ~= nil and (root.Transparency >= 0.95 or root.LocalTransparencyModifier >= 0.95)
	end

	local function inSight(character, root)
		if not Targets.Walls.Enabled then return true end
		local camera = workspace.CurrentCamera
		if not camera then return true end
		sight.FilterDescendantsInstances = {lplr.Character, character}
		return workspace:Raycast(camera.CFrame.Position, root.Position - camera.CFrame.Position, sight) == nil
	end

	local function subjects()
		local candidates = {}

		if Targets.Players.Enabled then
			for _, player in ipairs(playersService:GetPlayers()) do
				if player ~= lplr and player.Character then
					table.insert(candidates, player.Character)
				end
			end
		end

		if Targets.NPCs.Enabled and entitylib and entitylib.List then
			for _, entity in ipairs(entitylib.List) do
				if not entity.Player and entity.Character then
					table.insert(candidates, entity.Character)
				end
			end
		end

		local wanted = {}
		for _, character in ipairs(candidates) do
			local root = character:FindFirstChild('HumanoidRootPart')
			if root and not (Targets.Invisible.Enabled and invisible(character)) and inSight(character, root) then
				table.insert(wanted, character)
			end
		end
		return wanted
	end

	local function update()
		restoreReal()
		clearHitboxes()

		if not ForcePlayerCollisions.Enabled then
			return
		end

		for _, character in ipairs(subjects()) do
			if Mode.Value == 'Real' then
				applyReal(character, true)
			elseif Mode.Value == 'Hitbox' then
				createHitbox(character)
			end
		end
	end

	ForcePlayerCollisions = vape.Categories.World:CreateModule({
		Name = 'ForcePlayerCollisions',

		Function = function(callback)
			if callback then
				ForcePlayerCollisions:Clean(
					playersService.PlayerAdded:Connect(function(player)
						ForcePlayerCollisions:Clean(
							player.CharacterAdded:Connect(function()
								task.wait()
								update()
							end)
						)
					end)
				)

				ForcePlayerCollisions:Clean(
					runService.PreSimulation:Connect(function()
						if Mode.Value == 'Real'
							and ForceCollision.Value == 'On' then

							for _, character in ipairs(subjects()) do
								applyReal(character, true)
							end
						end
					end)
				)

				update()
			else
				restoreReal()
				clearHitboxes()
			end
		end,

		ExtraText = function()
			return Mode.Value
		end,

		Tooltip = 'Makes other players physically collidable'
	})
	Targets = ForcePlayerCollisions:CreateTargets({
		Players = true,
		NPCs = false,
		Function = function()
			update()
		end,
		Tooltip = 'Who gets collisions'
	})

	Mode = ForcePlayerCollisions:CreateDropdown({
		Name = 'Mode',
		List = {'Real', 'Hitbox'},
		Default = 'Hitbox',
		Function = function(value)
			ForceCollision.Visible = value == 'Real'
			update()
		end
	})

	ForceCollision = ForcePlayerCollisions:CreateDropdown({
		Name = 'Force Collision',
		List = {'On', 'Off'},
		Default = 'On'
	})

	ForceCollision.Visible = Mode.Value == 'Real'

end)


--@aether-file World/Gravity.lua
run(function()
    local Gravity
    local Mode
    local Value
    local old

    Gravity = vape.Categories.World:CreateModule({
	Name = 'Gravity',
	Function = function(callback)
		if callback then
			if Mode.Value == 'Workspace' then
				old = workspace.Gravity
				workspace.Gravity = Value.Value
				Gravity:Clean(workspace:GetPropertyChangedSignal('Gravity'):Connect(function()
					local current = workspace.Gravity
					if math.abs(current - Value.Value) < 0.01 then return end
					old = current
					workspace.Gravity = Value.Value
				end))
			else
				Gravity:Clean(runService.PreSimulation:Connect(function(dt)
					if entitylib.isAlive and entitylib.character.Humanoid.FloorMaterial == Enum.Material.Air then
						local root = entitylib.character.RootPart
						if Mode.Value == 'Impulse' then
							root:ApplyImpulse(
								Vector3.new(0, dt * (workspace.Gravity - Value.Value), 0) * root.AssemblyMass
							)
						else
							root.AssemblyLinearVelocity += Vector3.new(0, dt * (workspace.Gravity - Value.Value), 0)
						end
					end
				end))
			end
		else
			if old then
				workspace.Gravity = old
				old = nil
			end
		end
	end,
	ExtraText = function()
		return Mode.Value
	end,
	Tooltip = 'Changes how fast you fall',
    })
    Mode = Gravity:CreateDropdown({
	Name = 'Mode',
	List = { 'Workspace', 'Velocity', 'Impulse' },
	Function = function()
		if Gravity.Enabled then
			Gravity:Toggle()
			Gravity:Toggle()
		end
	end,
	Tooltip = 'How your gravity is changed',
    })
    Value = Gravity:CreateSlider({
	Name = 'Gravity',
	Min = 0,
	Max = 200,
	Function = function(val)
		if Gravity.Enabled and Mode.Value == 'Workspace' then
			workspace.Gravity = val
		end
	end,
	Default = 192,
    })
    Gravity:CreateButton({
	Name = 'Reset to default gravity',
	Tooltip = 'Sets gravity back to the game\'s default',
	Function = function()
		Value:SetValue(old or 196.2)
	end,
    })
end)


--@aether-file World/Parkour.lua
run(function()
    local Parkour
    local AutoJump

    local probe = RaycastParams.new()
    probe.FilterType = Enum.RaycastFilterType.Exclude
    probe.RespectCanCollide = true

    local BLOCK_STUDS = 3
    local MAX_STEP = BLOCK_STUDS * 2

    local function hasStepAhead(root, direction)
        probe.FilterDescendantsInstances = {lplr.Character}

        local floor = workspace:Raycast(root.Position + Vector3.new(0, 0.6, 0), Vector3.new(0, -(MAX_STEP + 12), 0), probe)
        if not floor then return false end
        local floorY = floor.Position.Y

        local radius = math.max(root.Size.X, root.Size.Z) * 0.5
        local ahead = workspace:Raycast(Vector3.new(root.Position.X, floorY + 0.5, root.Position.Z), direction * (radius + 2.4), probe)
        if not ahead then return false end

        local ceiling = MAX_STEP + 4
        local top = workspace:Raycast(ahead.Position + Vector3.new(0, ceiling, 0), Vector3.new(0, -ceiling * 2, 0), probe)
        if not top then return false end

        local stepHeight = top.Position.Y - floorY
        return stepHeight > 0.35 and stepHeight <= MAX_STEP
    end

    Parkour = vape.Categories.World:CreateModule({
        Name = 'Parkour',
        Function = function(callback)
            if callback then
                local oldfloor
                Parkour:Clean(runService.RenderStepped:Connect(function()
                    if entitylib.isAlive then
                        local humanoid = entitylib.character.Humanoid
                        local material = humanoid.FloorMaterial
                        if material == Enum.Material.Air and oldfloor ~= Enum.Material.Air then
                            humanoid.Jump = true
                        end
                        oldfloor = material

                        if AutoJump.Enabled and material ~= Enum.Material.Air then
                            local root = entitylib.character.RootPart
                            local direction = humanoid.MoveDirection
                            local state = humanoid:GetState()
                            if root and direction.Magnitude > 0.1
                                and state ~= Enum.HumanoidStateType.Jumping and state ~= Enum.HumanoidStateType.Freefall
                                and hasStepAhead(root, direction.Unit) then
                                humanoid.Jump = true
                            end
                        end
                    end
                end))
            end
        end,
        Tooltip = 'Jumps when you reach an edge',
    })
    AutoJump = Parkour:CreateToggle({
        Name = 'Auto jump',
        Tooltip = 'Jumps onto low obstacles you run into'
    })
end)


--@aether-file World/SafeWalk.lua
run(function()
    local SafeWalk
    local rayCheck = RaycastParams.new()
    local rayCheckF1, rayCheckF2 = false, false
    rayCheck.RespectCanCollide = true
    local module, old, hook

    SafeWalk = vape.Categories.World:CreateModule({
	Name = 'SafeWalk',
	Function = function(callback)
		if callback then
			if not module then
				local suc = pcall(function()
					module = require(lplr.PlayerScripts.PlayerModule).controls
				end)
				if not suc then
					module = {}
				end
			end

			if hook then return end
			old = module.moveFunction
			hook = function(self, vec, face)
				if SafeWalk.Enabled and entitylib.isAlive then
					if rayCheckF1 ~= lplr.Character or rayCheckF2 ~= gameCamera then
						rayCheckF1, rayCheckF2 = lplr.Character, gameCamera
						rayCheck.FilterDescendantsInstances = {lplr.Character, gameCamera}
					end
					local root = entitylib.character.RootPart
					local movedir = root.Position + vec
					local ray = workspace:Raycast(movedir, Vector3.new(0, -15, 0), rayCheck)
					if not ray then
						local check = workspace:Blockcast(
							root.CFrame,
							Vector3.new(3, 1, 3),
							Vector3.new(0, -(entitylib.character.HipHeight + 1), 0),
							rayCheck
						)
						if check then
							vec = (check.Instance:GetClosestPointOnSurface(movedir) - root.Position)
								* Vector3.new(1, 0, 1)
						end
					end
				end

				return old(self, vec, face)
			end
			module.moveFunction = hook
		else
			if module and hook and module.moveFunction == hook then
				module.moveFunction = old
				hook, old = nil, nil
			end
		end
	end,
	Tooltip = 'Prevents you from walking off the edge of parts',
    })
end)


--@aether-file World/Xray.lua
run(function()
    local Xray
    local List
    local Transparency
    local modified = setmetatable({}, {__mode = 'k'})
    local kept = {}
    local generation = 0

    local function modifyPart(v)
	if not v:IsA('BasePart') or kept[v.Name] then return end
	local character = lplr.Character
	if character and v:IsDescendantOf(character) then return end
	modified[v] = true
	v.LocalTransparencyModifier = Transparency.Value
    end

    Xray = vape.Categories.World:CreateModule({
	Name = 'Xray',
	Function = function(callback)
		generation += 1
		if callback then
			local current = generation
			table.clear(kept)
			for _, name in List.ListEnabled do
				kept[name] = true
			end
			Xray:Clean(workspace.DescendantAdded:Connect(modifyPart))
			local started = os.clock()
			for _, v in workspace:GetDescendants() do
				if current ~= generation then return end
				modifyPart(v)
				if os.clock() - started > 0.002 then
					task.wait()
					started = os.clock()
				end
			end
		else
			for part in modified do
				pcall(function()
					part.LocalTransparencyModifier = 0
				end)
			end
			table.clear(modified)
		end
	end,
	Tooltip = 'Shows the listed parts through walls',
    })
    List = Xray:CreateTextList({
	Name = 'Part',
	Function = function()
		if Xray.Enabled then
			Xray:Toggle()
			Xray:Toggle()
		end
	end,
	Tooltip = 'Names of the parts to keep solid',
    })
    Transparency = Xray:CreateSlider({
	Name = 'Transparency',
	Min = 0.1,
	Max = 1,
	Default = 0.5,
	Decimal = 10,
	Function = function(value)
		for part in modified do
			part.LocalTransparencyModifier = value
		end
	end,
	Tooltip = 'How see-through everything else becomes',
    })
end)



--@aether-file Legit/Atmosphere.lua
run(function()
	local Lighting = lightingService
	local Atmosphere
	local Toggles = {}
	local NewObjects, OldObjects = {}, {}
	local ApiDump: {[string]: {[string]: string}} = {
		Sky = {
			SkyboxUp = "Text",
			SkyboxDn = "Text",
			SkyboxLf = "Text",
			SkyboxRt = "Text",
			SkyboxFt = "Text",
			SkyboxBk = "Text",
			SunTextureId = "Text",
			SunAngularSize = "Number",
			MoonTextureId = "Text",
			MoonAngularSize = "Number",
			StarCount = "Number"
		},
		Atmosphere = {
			Color = "Color",
			Decay = "Color",
			Density = "Number",
			Offset = "Number",
			Glare = "Number",
			Haze = "Number"
		},
		BloomEffect = {
			Intensity = "Number",
			Size = "Number",
			Threshold = "Number"
		},
		DepthOfFieldEffect = {
			FarIntensity = "Number",
			FocusDistance = "Number",
			InFocusRadius = "Number",
			NearIntensity = "Number"
		},
		SunRaysEffect = {
			Intensity = "Number",
			Spread = "Number"
		},
		ColorCorrectionEffect = {
			TintColor = "Color",
			Saturation = "Number",
			Contrast = "Number",
			Brightness = "Number"
		}
	}

	local function RemoveObject(Object: Instance)
		if not table.find(NewObjects, Object) then
			local ClassToggle = Toggles[Object.ClassName]
			if ClassToggle and ClassToggle.Toggle.Enabled then
				if Object.Parent then
					table.insert(OldObjects, Object)
					Object.Parent = game
				end
			end
		end
	end

	Atmosphere = vape.Categories.Legit:CreateModule({
		Name = "Atmosphere",
		Category = "Game",
		Function = function(Callback: boolean)
			if Callback then
				for _, v: Instance in Lighting:GetChildren() do
					RemoveObject(v)
				end

				Atmosphere:Clean(Lighting.ChildAdded:Connect(function(Child: Instance)
					task.defer(RemoveObject, Child)
				end))

				for ClassName: string, v: any in Toggles do
					if v.Toggle.Enabled then
						local Object: Instance = Instance.new(ClassName)
						for Property: string, Option: any in v.Objects do
							if Option.Type == "ColorSlider" then
								Object[Property] = Color3.fromHSV(Option.Hue, Option.Sat, Option.Value)
							else
								Object[Property] = ApiDump[ClassName][Property] ~= "Number" and Option.Value or tonumber(Option.Value) or 0
							end
						end
						Object.Parent = Lighting
						table.insert(NewObjects, Object)
					end
				end
			else
				for _, v: Instance in NewObjects do
					v:Destroy()
				end

				for _, v: Instance in OldObjects do
					v.Parent = Lighting
				end

				table.clear(NewObjects)
				table.clear(OldObjects)
			end
		end,
		Tooltip = 'Changes the sky and lighting'
	})

	for ClassName: string, Properties: {[string]: string} in ApiDump do
		Toggles[ClassName] = {Objects = {}}
		Toggles[ClassName].Toggle = Atmosphere:CreateToggle({
			Name = ClassName,
			Function = function(Callback: boolean)
				if Atmosphere.Enabled then
					Atmosphere:Toggle()
					Atmosphere:Toggle()
				end

				for _, v: any in Toggles[ClassName].Objects do
					v.Object.Visible = Callback
				end
			end
		})

		for Property: string, PropertyType: string in Properties do
			if PropertyType == "Text" or PropertyType == "Number" then
				Toggles[ClassName].Objects[Property] = Atmosphere:CreateTextBox({
					Name = Property,
					Function = function(Enter: boolean)
						if Atmosphere.Enabled and Enter then
							Atmosphere:Toggle()
							Atmosphere:Toggle()
						end
					end,
					Darker = true,
					Default = PropertyType == "Number" and "0" or nil,
					Visible = false
				})
			elseif PropertyType == "Color" then
				Toggles[ClassName].Objects[Property] = Atmosphere:CreateColorSlider({
					Name = Property,
					Function = function()
						if Atmosphere.Enabled then
							Atmosphere:Toggle()
							Atmosphere:Toggle()
						end
					end,
					Darker = true,
					Visible = false
				})
			end
		end
	end
end)


--@aether-file Legit/Breadcrumbs.lua
run(function()
    local Breadcrumbs
    local Texture
    local Lifetime
    local Thickness
    local FadeIn
    local FadeOut
    local trail, point, point2

    Breadcrumbs = vape.Categories.Legit:CreateModule({
	Name = 'Breadcrumbs',
	Function = function(callback)
		if callback then
			point = Instance.new('Attachment')
			point.Position = Vector3.new(0, Thickness.Value - 2.7, 0)
			point2 = Instance.new('Attachment')
			point2.Position = Vector3.new(0, -Thickness.Value - 2.7, 0)
			trail = Instance.new('Trail')
			trail.Texture = Texture.Value == '' and 'http://www.roblox.com/asset/?id=14166981368' or Texture.Value
			trail.TextureMode = Enum.TextureMode.Static
			trail.Color = ColorSequence.new(
				Color3.fromHSV(FadeIn.Hue, FadeIn.Sat, FadeIn.Value),
				Color3.fromHSV(FadeOut.Hue, FadeOut.Sat, FadeOut.Value)
			)
			trail.Lifetime = Lifetime.Value
			trail.Attachment0 = point
			trail.Attachment1 = point2
			trail.FaceCamera = true

			Breadcrumbs:Clean(trail)
			Breadcrumbs:Clean(point)
			Breadcrumbs:Clean(point2)
			local function attach(root)
				if not pcall(function()
					point.Parent = root
					point2.Parent = root
				end) then
					point = Instance.new('Attachment')
					point.Position = Vector3.new(0, Thickness.Value - 2.7, 0)
					point2 = Instance.new('Attachment')
					point2.Position = Vector3.new(0, -Thickness.Value - 2.7, 0)
					Breadcrumbs:Clean(point)
					Breadcrumbs:Clean(point2)
					trail.Attachment0 = point
					trail.Attachment1 = point2
					point.Parent = root
					point2.Parent = root
				end
				trail.Parent = gameCamera
			end
			Breadcrumbs:Clean(entitylib.Events.LocalAdded:Connect(function(ent)
				attach(ent.HumanoidRootPart)
			end))
			Breadcrumbs:Clean(entitylib.Events.LocalRemoved:Connect(function()
				pcall(function()
					point.Parent = nil
					point2.Parent = nil
				end)
			end))
			if entitylib.isAlive then
				attach(entitylib.character.RootPart)
			end
		else
			trail = nil
			point = nil
			point2 = nil
		end
	end,
	Tooltip = 'Shows a trail behind your character'
    })
    Texture = Breadcrumbs:CreateTextBox({
	Name = 'Texture',
	Placeholder = 'Texture Id',
	Function = function(enter)
		if enter and trail then
			trail.Texture = Texture.Value == '' and 'http://www.roblox.com/asset/?id=14166981368' or Texture.Value
		end
	end,
    })
    FadeIn = Breadcrumbs:CreateColorSlider({
	Name = 'Fade In',
	Function = function(hue, sat, val)
		if trail then
			trail.Color = ColorSequence.new(
				Color3.fromHSV(hue, sat, val),
				Color3.fromHSV(FadeOut.Hue, FadeOut.Sat, FadeOut.Value)
			)
		end
	end,
    })
    FadeOut = Breadcrumbs:CreateColorSlider({
	Name = 'Fade Out',
	Function = function(hue, sat, val)
		if trail then
			trail.Color =
				ColorSequence.new(Color3.fromHSV(FadeIn.Hue, FadeIn.Sat, FadeIn.Value), Color3.fromHSV(hue, sat, val))
		end
	end,
    })
    Lifetime = Breadcrumbs:CreateSlider({
	Name = 'Lifetime',
	Min = 1,
	Max = 5,
	Default = 3,
	Decimal = 10,
	Function = function(val)
		if trail then
			trail.Lifetime = val
		end
	end,
	Suffix = function(val)
		return val == 1 and 'second' or 'seconds'
	end,
    })
    Thickness = Breadcrumbs:CreateSlider({
	Name = 'Thickness',
	Min = 0,
	Max = 2,
	Default = 0.1,
	Decimal = 100,
	Function = function(val)
		if point then
			point.Position = Vector3.new(0, val - 2.7, 0)
		end
		if point2 then
			point2.Position = Vector3.new(0, -val - 2.7, 0)
		end
	end,
	Suffix = function(val)
		return val == 1 and 'stud' or 'studs'
	end,
    })
end)


--@aether-file Legit/Cape.lua
run(function()
	local Cape, Texture, Wavy
	local part, attachedTorso
	local boundCharacter, characterConnection
	local createGeometry
	local strips, images = {}, {}
	local speed, angle = 0, math.rad(6)
	local SEGMENTS, HEIGHT = 16, 4
	local OVERLAP = 0.024
	local createPhysics = loadstring(downloadFile('MeowClient/libraries/capephysics.lua'), 'capephysics')()
	local cloth = createPhysics(SEGMENTS, HEIGHT)
	local wasWavy = true
	local textures = {}
	local files = {Vape = 'vape', VapeOld = 'vapeold', MeowClient = 'meowclient', Rise = 'rise', LiquidBounce = 'liquidbounce', Moon = 'moon', Meteor = 'meteor'}

	local function applyTexture()
		if not part or not Texture then return end
		local style = files[Texture.Value] and Texture.Value or 'Vape'
		if not textures[style] then textures[style] = getcustomasset('MeowClient/assets/new/capes/'..files[style]..'.png') end
		for _, image in images do image.Image = textures[style] end
	end

	local function makePart(name, size, parent)
		local object = Instance.new('Part')
		object.Name = name
		object.Size = size
		object.CanCollide, object.CanQuery, object.CanTouch = false, false, false
		object.Massless, object.CastShadow = true, false
		object.Material = Enum.Material.SmoothPlastic
		object.Color = Color3.new()
		object.Parent = parent
		return object
	end

	local function attachTorso(torso)
		attachedTorso = torso
		speed, angle = 0, math.rad(6)
		cloth:Reset()
	end


	local function clearCharacter()
		if characterConnection then characterConnection:Disconnect(); characterConnection = nil end
		if part then part:Destroy() end
		part, attachedTorso, boundCharacter = nil, nil, nil
		table.clear(strips); table.clear(images)
	end

	local function bindCharacter(character)
		if boundCharacter == character then return end
		clearCharacter()
		boundCharacter = character
		if not character then return end
		local attaching = false
		local function attach()
			if attaching or not Cape.Enabled or boundCharacter ~= character or lplr.Character ~= character then return end
			local torso = character:FindFirstChild('UpperTorso') or character:FindFirstChild('Torso') or character:FindFirstChild('HumanoidRootPart')
			if not torso then return end
			if attachedTorso == torso and part and part.Parent then return end
			attaching = true
			if not part then createGeometry() end
			attachTorso(torso)
			attaching = false
		end
		characterConnection = character.DescendantAdded:Connect(attach)
		attach()
	end

	local function animate(dt)
		if lplr.Character ~= boundCharacter then bindCharacter(lplr.Character) end
		if not part or not part.Parent or not attachedTorso or not attachedTorso.Parent then return end
		local camera = workspace.CurrentCamera or gameCamera
		local frameTime = dt
		dt = math.clamp(dt, 0, 0.1)
		local alive = entitylib.isAlive and entitylib.character and entitylib.character.Character == boundCharacter and entitylib.character.RootPart
		local velocity = alive and entitylib.character.RootPart.AssemblyLinearVelocity or Vector3.zero
		local targetSpeed = math.min(Vector3.new(velocity.X, 0, velocity.Z).Magnitude, 50)
		local blend = 1 - math.exp(-dt * 9)
		local speedBlend = 1 - math.exp(-dt * (targetSpeed < speed and 1.8 or 9))
		speed += (targetSpeed - speed) * speedBlend
		angle += (math.rad(6 + math.min(speed, 40) * 0.9) - angle) * blend
		part.CFrame = attachedTorso.CFrame
			* CFrame.new(0, attachedTorso.Size.Y / 2, 0.45)
			* CFrame.Angles(Wavy.Enabled and 0 or -angle, 0, 0)
			* CFrame.Angles(0, math.rad(180), 0) * CFrame.new(0, -2, 0)
		local visible = alive and (camera.CFrame.Position - camera.Focus.Position).Magnitude > 0.6
		if Wavy.Enabled ~= wasWavy then cloth:Reset(); wasWavy = Wavy.Enabled end
		local localVelocity = alive and entitylib.character.RootPart.CFrame:VectorToObjectSpace(velocity) or Vector3.zero
		local turn = alive and entitylib.character.RootPart.AssemblyAngularVelocity or Vector3.zero
		local bends, roll = cloth:Update(frameTime, -localVelocity.Z, localVelocity.Y, localVelocity.X, turn.Y)
		local frame = CFrame.new(0, HEIGHT / 2, 0) * CFrame.Angles(0, 0, Wavy.Enabled and roll or 0)
		local length, previousBend = HEIGHT / SEGMENTS, 0
		for index, strip in strips do
			local bend = Wavy.Enabled and bends[index] or 0
			frame *= CFrame.Angles(bend - previousBend, 0, 0)
			previousBend = bend
			strip.Motor.C0 = frame * CFrame.new(0, -length / 2, 0)
			frame *= CFrame.new(0, -length, 0)
			strip.Part.Transparency = visible and 0 or 1
			strip.Surface.Enabled = visible and true or false
		end
	end

	createGeometry = function()
		part = makePart('MeowClientCapeRoot', Vector3.new(2, HEIGHT, 0.05), nil)
		part.Anchored = true
		part.Parent = workspace
		part.Transparency = 1
		for index = 1, SEGMENTS do
			local segment = makePart('CapeStrip'..index, Vector3.new(2, HEIGHT / SEGMENTS + OVERLAP, 0.12), part)
			segment.Transparency = 1
			local joint = Instance.new('Motor6D')
			joint.Part0, joint.Part1 = part, segment
			joint.C0 = CFrame.new(0, HEIGHT / 2 - (index - 0.5) * HEIGHT / SEGMENTS, 0)
			joint.Parent = part
			local surface = Instance.new('SurfaceGui')
			surface.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
			surface.CanvasSize = Vector2.new(256, 512 / SEGMENTS)
			surface.LightInfluence = 0
			surface.Adornee, surface.Parent = segment, segment
			surface.Enabled = false
			local clip = Instance.new('Frame')
			clip.BorderSizePixel = 0
			clip.Size = UDim2.fromScale(1, 1)
			clip.BackgroundTransparency, clip.ClipsDescendants = 1, true
			clip.Parent = surface
			local image = Instance.new('ImageLabel')
			image.BackgroundTransparency, image.BorderSizePixel = 1, 0
			local stripHeight = HEIGHT / SEGMENTS + OVERLAP
			image.Size = UDim2.fromScale(1, HEIGHT / stripHeight)
			image.Position = UDim2.fromScale(0, -((index - 1) * HEIGHT / SEGMENTS - OVERLAP / 2) / stripHeight)
			image.Parent = clip
			table.insert(images, image)
			table.insert(strips, {Part = segment, Motor = joint, Surface = surface})
		end
		applyTexture()
	end

	Cape = vape.Categories.Legit:CreateModule({
		Name = 'Cape',
		Tooltip = 'Adds a thicker cape with movement-driven cloth physics',
		Function = function(enabled)
			if not enabled then
				clearCharacter()
				return
			end

			Cape:Clean(clearCharacter)
			Cape:Clean(lplr.CharacterAdded:Connect(bindCharacter))
			Cape:Clean(lplr.CharacterRemoving:Connect(function(character)
				if boundCharacter == character then clearCharacter() end
			end))
			bindCharacter(lplr.Character)
			animate(0)
			Cape:Clean(runService.RenderStepped:Connect(animate))
		end
	})
	Texture = Cape:CreateDropdown({
		Name = 'Style',
		List = {'Vape', 'VapeOld', 'MeowClient', 'Rise', 'LiquidBounce', 'Moon', 'Meteor'},
		Default = 'Vape',
		Function = applyTexture
	})
	Wavy = Cape:CreateToggle({Name = 'Wavy', Default = true, Tooltip = 'Simulates trailing cloth, turn sway, wind and settling after movement'})
end)


--@aether-file Legit/ChinaHat.lua
run(function()
    local ChinaHat
    local Material
    local Color
    local hat

    ChinaHat = vape.Categories.Legit:CreateModule({
	Name = 'ChinaHat',
	Function = function(callback)
		if callback then
			if vape.ThreadFix then
				setthreadidentity(8)
			end
			hat = Instance.new('MeshPart')
			hat.Size = Vector3.new(3, 0.7, 3)
			hat.Name = 'ChinaHat'
			hat.Material = Enum.Material[Material.Value]
			hat.Color = Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
			hat.CanCollide = false
			hat.CanQuery = false
			hat.Massless = true
			hat.MeshId = 'http://www.roblox.com/asset/?id=1778999'
			hat.Transparency = 1 - Color.Opacity
			hat.Parent = gameCamera
			hat.CFrame = entitylib.isAlive and entitylib.character.Head.CFrame + Vector3.new(0, 1, 0) or CFrame.identity
			local weld = Instance.new('WeldConstraint')
			weld.Part0 = hat
			weld.Part1 = entitylib.isAlive and entitylib.character.Head or nil
			weld.Parent = hat
			ChinaHat:Clean(hat)
			ChinaHat:Clean(entitylib.Events.LocalAdded:Connect(function(char)
				if weld then
					weld:Destroy()
				end
				hat.Parent = gameCamera
				hat.CFrame = char.Head.CFrame + Vector3.new(0, 1, 0)
				hat.Velocity = Vector3.zero
				weld = Instance.new('WeldConstraint')
				weld.Part0 = hat
				weld.Part1 = char.Head
				weld.Parent = hat
			end))

			repeat
				local modifier = (gameCamera.CFrame.Position - gameCamera.Focus.Position).Magnitude <= 0.6 and 1 or 0
				if hat.LocalTransparencyModifier ~= modifier then
					hat.LocalTransparencyModifier = modifier
				end
				task.wait()
			until not ChinaHat.Enabled
		else
			hat = nil
		end
	end,
	Tooltip = 'Puts a china hat on your character',
    })
    local materials = { 'ForceField' }
    for _, v in Enum.Material:GetEnumItems() do
	if v.Name ~= 'ForceField' then
		table.insert(materials, v.Name)
	end
    end
    Material = ChinaHat:CreateDropdown({
	Name = 'Material',
	List = materials,
	Function = function(val)
		if hat then
			hat.Material = Enum.Material[val]
		end
	end,
    })
    Color = ChinaHat:CreateColorSlider({
	Name = 'Hat Colour',
	DefaultOpacity = 0.7,
	Function = function(hue, sat, val, opacity)
		if hat then
			hat.Color = Color3.fromHSV(hue, sat, val)
			hat.Transparency = 1 - opacity
		end
	end,
    })
end)


--@aether-file Legit/Clock.lua
run(function()
	local GetFontBounds = getfontsize
	local GetVapeAsset = getcustomasset
	local UIPallet = vape.Libraries.uipallet
	local Clock
	local ClockType
	local ShowDate
	local TwentyFourHour
	local Background
	local BackgroundColor
	local Shadows: {[TextLabel]: TextLabel} = {}
	local SkippedTicks: {[number]: boolean} = {[8] = true, [9] = true, [10] = true, [14] = true, [15] = true, [16] = true, [20] = true, [21] = true, [22] = true}
	local LocalTime, UtcTime = os.date("*t"), os.date("!*t")
	local TimeZone: number = ((LocalTime.yday - UtcTime.yday) * 24) + LocalTime.hour - UtcTime.hour
	TimeZone = TimeZone > 12 and TimeZone - 24 or (TimeZone < -12 and TimeZone + 24 or TimeZone)
	local AmericanDate: boolean = TimeZone <= -2 and TimeZone >= -11
	local Holder, Analog, Digital, Hand
	local AnalogHour, AnalogMinute, AnalogWeekday, AnalogDate, AnalogMeridiem
	local DigitalHour, DigitalMinute, DigitalMeridiem, DigitalDate, DigitalWeekday

	local function AddLabel(Parent: Instance, TextSize: number, Alignment: Enum.TextXAlignment): TextLabel
		local Label: TextLabel = Instance.new("TextLabel")
		Label.BackgroundTransparency = 1
		Label.FontFace = UIPallet.FontDisplay
		Label.Size = UDim2.fromOffset(200, TextSize + 6)
		Label.Text = ""
		Label.TextColor3 = Color3.new(1, 1, 1)
		Label.TextSize = TextSize
		Label.TextXAlignment = Alignment
		Label.Parent = Parent
		local Shadow: TextLabel = Label:Clone()
		Shadow.Name = "Shadow"
		Shadow.TextColor3 = Color3.new()
		Shadow.TextTransparency = 0.498
		Shadow.Visible = false
		Shadow.ZIndex = 0
		Shadow.Parent = Parent
		Shadows[Label] = Shadow

		return Label
	end

	local function PlaceLabel(Label: TextLabel, X: number, CenterY: number)
		Label.Position = UDim2.fromOffset(Label.TextXAlignment == Enum.TextXAlignment.Right and X - 200 or X, CenterY - (Label.Size.Y.Offset / 2))
		Shadows[Label].Position = Label.Position + UDim2.fromOffset(1, 1)
	end

	local function RefreshSize()
		if ClockType.Value == "Digital" then
			Holder.Size = UDim2.fromOffset(140 + (ShowDate.Enabled and 48 or 0) + (TwentyFourHour.Enabled and 0 or 24), 64)
			return
		end

		Holder.Size = UDim2.fromOffset(140, 130)
	end

	local function Update()
		if vape.ThreadFix then
			setthreadidentity(8)
		end

		local Now = os.date("*t")
		local Hour: number = TwentyFourHour.Enabled and Now.hour or (Now.hour > 12 and Now.hour - 12 or (Now.hour == 0 and 12 or Now.hour))
		local HourText: string = string.format("%02d", Hour)
		local MinuteText: string = string.format("%02d", Now.min)
		local Meridiem: string = Now.hour >= 12 and "pm" or "am"
		local Weekday: string = os.date("%a"):lower()
		local DateText: string = string.format(ClockType.Value == "Digital" and "%02d / %02d" or "%02d/%02d", AmericanDate and Now.month or Now.day, AmericanDate and Now.day or Now.month)

		if ClockType.Value == "Digital" then
			DigitalHour.Text = HourText
			DigitalMinute.Text = MinuteText
			DigitalMeridiem.Text = Meridiem
			DigitalDate.Text = DateText
			DigitalWeekday.Text = Weekday
			Shadows[DigitalHour].Text = HourText
			Shadows[DigitalMinute].Text = MinuteText
			Shadows[DigitalMeridiem].Text = Meridiem
			Shadows[DigitalDate].Text = DateText
			Shadows[DigitalWeekday].Text = Weekday
			PlaceLabel(DigitalMeridiem, 78 + GetFontBounds(MinuteText, 48 * UIPallet.DisplayScale, UIPallet.FontDisplay).X, 46)
			PlaceLabel(DigitalDate, Holder.Size.X.Offset - 12, 24)
			PlaceLabel(DigitalWeekday, Holder.Size.X.Offset - 12, 40)

			return
		end

		AnalogHour.Text = HourText
		AnalogMinute.Text = MinuteText
		AnalogWeekday.Text = Weekday
		AnalogDate.Text = DateText
		AnalogMeridiem.Text = Meridiem
		Shadows[AnalogHour].Text = HourText
		Shadows[AnalogMinute].Text = MinuteText
		Shadows[AnalogWeekday].Text = Weekday
		Shadows[AnalogDate].Text = DateText
		Shadows[AnalogMeridiem].Text = Meridiem
		Hand.Rotation = (Hour * 30) + (Now.min / 2)
	end

	Clock = vape.Categories.Legit:CreateModule({
		Name = "Clock",
		Category = "HUD",
		Function = function(Callback: boolean)
			if Callback then
				repeat
					Update()
					task.wait(1)
				until not Clock.Enabled
			end
		end,
		Size = UDim2.fromOffset(140, 130),
		Tooltip = "Draws a clock with the current real-world time"
	})

	ClockType = Clock:CreateDropdown({
		Name = "Clock Type",
		List = {"Analog", "Digital"},
		Function = function(Value: string)
			if Holder then
				Analog.Visible = Value == "Analog"
				Digital.Visible = Value == "Digital"
				ShowDate.Object.Visible = Value == "Digital"
				RefreshSize()
				Update()
			end
		end
	})
	ShowDate = Clock:CreateToggle({
		Name = "Show date",
		Function = function(Callback: boolean)
			if Holder then
				DigitalDate.Visible = Callback
				DigitalWeekday.Visible = Callback
				Shadows[DigitalDate].Visible = Callback and not Background.Enabled
				Shadows[DigitalWeekday].Visible = Callback and not Background.Enabled
				RefreshSize()
			end
		end,
		Default = true
	})
	TwentyFourHour = Clock:CreateToggle({
		Name = "24 Hour Time",
		Function = function(Callback: boolean)
			if Holder then
				AnalogMeridiem.Visible = not Callback
				DigitalMeridiem.Visible = not Callback
				Shadows[AnalogMeridiem].Visible = not Callback and not Background.Enabled
				Shadows[DigitalMeridiem].Visible = not Callback and not Background.Enabled
				RefreshSize()
				Update()
			end
		end
	})
	Background = Clock:CreateToggle({
		Name = "Render background",
		Function = function(Callback: boolean)
			if BackgroundColor then
				Holder.BackgroundTransparency = Callback and 1 - BackgroundColor.Opacity or 1
				BackgroundColor.Object.Visible = Callback

				for Label: TextLabel, v: TextLabel in Shadows do
					v.Visible = not Callback and Label.Visible
				end
			end
		end,
		Default = true
	})
	BackgroundColor = Clock:CreateColorSlider({
		Name = "Background Color",
		DefaultHue = 0.8333,
		DefaultSat = 0.0385,
		DefaultValue = 0.102,
		DefaultOpacity = 0.4,
		Function = function(Hue: number, Sat: number, Val: number, Opacity: number)
			if Holder then
				Holder.BackgroundColor3 = Color3.fromHSV(Hue, Sat, Val)
				Holder.BackgroundTransparency = Background.Enabled and 1 - Opacity or 1
			end
		end,
		Darker = true
	})
	Holder = Clock.Children
	Holder.BackgroundColor3 = Color3.fromRGB(26, 25, 26)
	Holder.BackgroundTransparency = 0.6
	local HolderCorner: UICorner = Instance.new("UICorner")
	HolderCorner.CornerRadius = UDim.new(0, 4)
	HolderCorner.Parent = Holder
	Analog = Instance.new("Frame")
	Analog.BackgroundTransparency = 1
	Analog.Name = "Analog"
	Analog.Size = UDim2.fromScale(1, 1)
	Analog.Parent = Holder
	Digital = Instance.new("Frame")
	Digital.BackgroundTransparency = 1
	Digital.Name = "Digital"
	Digital.Size = UDim2.fromScale(1, 1)
	Digital.Visible = false
	Digital.Parent = Holder
	for i: number = 0, 23 do
		if not SkippedTicks[i] then
			local Angle: number = math.rad(i * 15) - (math.pi / 2)
			local X: number = math.cos(Angle) * 50 + 68.5
			local Y: number = math.sin(Angle) * 50 + 65.5
			local Tick: Frame = Instance.new("Frame")
			Tick.AnchorPoint = Vector2.new(0.5, 0.5)
			Tick.BackgroundColor3 = Color3.new(1, 1, 1)
			Tick.BorderSizePixel = 0
			Tick.Position = UDim2.fromOffset(X, Y)
			Tick.Size = UDim2.fromOffset(3, 3)
			Tick.Parent = Analog
			local Corner: UICorner = Instance.new("UICorner")
			Corner.CornerRadius = UDim.new(1, 0)
			Corner.Parent = Tick
		end
	end
	Hand = Instance.new("Frame")
	Hand.AnchorPoint = Vector2.new(0.5, 1)
	Hand.BackgroundColor3 = Color3.fromRGB(6, 161, 126)
	Hand.BorderSizePixel = 0
	Hand.Name = "Hand"
	Hand.Position = UDim2.fromOffset(70, 65)
	Hand.Size = UDim2.fromOffset(4, 52)
	Hand.Parent = Analog
	AnalogHour = AddLabel(Analog, 44 * UIPallet.DisplayScale, Enum.TextXAlignment.Right)
	AnalogMinute = AddLabel(Analog, 44 * UIPallet.DisplayScale, Enum.TextXAlignment.Right)
	AnalogWeekday = AddLabel(Analog, 13 * UIPallet.DisplayScale, Enum.TextXAlignment.Left)
	AnalogDate = AddLabel(Analog, 13 * UIPallet.DisplayScale, Enum.TextXAlignment.Left)
	AnalogMeridiem = AddLabel(Analog, 13 * UIPallet.DisplayScale, Enum.TextXAlignment.Right)
	DigitalHour = AddLabel(Digital, 48 * UIPallet.DisplayScale, Enum.TextXAlignment.Right)
	DigitalMinute = AddLabel(Digital, 48 * UIPallet.DisplayScale, Enum.TextXAlignment.Left)
	DigitalMeridiem = AddLabel(Digital, 16 * UIPallet.DisplayScale, Enum.TextXAlignment.Left)
	DigitalDate = AddLabel(Digital, 16 * UIPallet.DisplayScale, Enum.TextXAlignment.Right)
	DigitalWeekday = AddLabel(Digital, 16 * UIPallet.DisplayScale, Enum.TextXAlignment.Right)
	local Colon: Frame = Instance.new("Frame")
	Colon.AnchorPoint = Vector2.new(0.5, 0.5)
	Colon.BackgroundColor3 = Color3.new(1, 1, 1)
	Colon.BorderSizePixel = 0
	Colon.Name = "Colon"
	Colon.Position = UDim2.fromOffset(70, 32)
	Colon.Size = UDim2.fromOffset(4, 4)
	Colon.Parent = Digital
	local ColonCorner: UICorner = Instance.new("UICorner")
	ColonCorner.CornerRadius = UDim.new(1, 0)
	ColonCorner.Parent = Colon
	PlaceLabel(AnalogHour, 56, 37.5)
	PlaceLabel(AnalogMinute, 130, 88.7)
	PlaceLabel(AnalogWeekday, 20, 90.5)
	PlaceLabel(AnalogDate, 20, 106.5)
	PlaceLabel(AnalogMeridiem, 130, 18.1)
	PlaceLabel(DigitalHour, 60, 34)
	PlaceLabel(DigitalMinute, 78, 34)
	ShowDate.Object.Visible = ClockType.Value == "Digital"
	Update()
end)


--@aether-file Legit/Compass.lua
run(function()
	local UIPallet = vape.Libraries.uipallet
	local Camera = gameCamera
	local GetVapeAsset = getcustomasset
	local RunService = runService
	local Compass
	local Background
	local BackgroundColor
	local Slots = {}
	local Last = {}
	local Cardinals: {[number]: string} = {[0] = "N", [45] = "NE", [90] = "E", [135] = "SE", [180] = "S", [225] = "SW", [270] = "W", [315] = "NW"}
	local TickStep: number = (616 + 8) / 1400
	local DegreeStep: number = TickStep * 10
	local StripCentre: number = TickStep + 70 * DegreeStep
	local MajorSize: UDim2 = UDim2.fromOffset(2, 12)
	local MajorPosition: UDim2 = UDim2.fromOffset(0, 32)
	local MinorSize: UDim2 = UDim2.fromOffset(2, 4)
	local MinorPosition: UDim2 = UDim2.fromOffset(0, 36)
	local PlateColor: Color3 = Color3.fromRGB(230, 230, 230)
	local MutedColor: Color3 = Color3.fromRGB(163, 163, 163)
	local WhiteColor: Color3 = Color3.new(1, 1, 1)
	local Holder, Strip, HeadingLabel

	local function Update()
		if vape.ThreadFix then
			setthreadidentity(8)
		end

		local Look: Vector3 = Camera.CFrame.LookVector
		local Heading: number = math.deg(math.atan2(Look.X, -Look.Z)) % 360
		local Plain: boolean = not Background.Enabled
		if Heading == Last.heading and Plain == Last.plain then return end
		Last.heading = Heading
		local Index: number = 0
		local Degrees: number = math.floor(Heading)
		if Degrees ~= Last.degrees then
			Last.degrees = Degrees
			HeadingLabel.Text = tostring(Degrees)
		end

		for Value: number = math.ceil((Heading - 70) / 5) * 5, Heading + 70, 5 do
			Index += 1
			local Slot = Slots[Index]
			local Normalized: number = Value % 360
			local Major: boolean = Normalized % 45 == 0
			local Offset: number = TickStep + (Value - Heading + 70) * DegreeStep
			if Slot.Offset ~= Offset then
				Slot.Offset = Offset
				Slot.Object.Position = UDim2.fromOffset(Offset, 0)
			end

			if not Slot.Shown then
				Slot.Shown = true
				Slot.Object.Visible = true
			end

			if Slot.Major ~= Major then
				Slot.Major = Major
				Slot.Bar.Position = Major and MajorPosition or MinorPosition
				Slot.Bar.Size = Major and MajorSize or MinorSize
				Slot.Bar.BackgroundTransparency = Major and 0.6 or 0.624
			end

			local LabelShown: boolean = Major or Normalized % 15 == 0
			if Slot.LabelShown ~= LabelShown then
				Slot.LabelShown = LabelShown
				Slot.Label.Visible = LabelShown
			end

			if LabelShown and (Slot.Value ~= Normalized or Plain ~= Last.plain) then
				Slot.Value = Normalized
				Slot.Label.Text = Major and Cardinals[Normalized] or tostring(math.floor(Normalized))
				Slot.Label.FontFace = (Major or Plain) and UIPallet.FontSemiBold or UIPallet.Font
				Slot.Label.TextColor3 = Plain and PlateColor or (Major and WhiteColor or MutedColor)
			end
		end

		Last.plain = Plain

		for SlotIndex: number, v: any in Slots do
			if SlotIndex > Index and v.Shown then
				v.Shown = false
				v.Object.Visible = false
			end
		end
	end

	Compass = vape.Categories.Legit:CreateModule({
		Name = "Compass",
		Category = "Hud",
		Function = function(Callback: boolean)
			if Callback then
				Compass:Clean(RunService.RenderStepped:Connect(Update))
			end
		end,
		Size = UDim2.fromOffset(616, 60),
		Tooltip = "Shows a compass indicating your direction"
	})

	Background = Compass:CreateGroup({
		Name = "Render background",
		Function = function(Callback: boolean)
			if BackgroundColor then
				Holder.BackgroundTransparency = Callback and 1 - BackgroundColor.Opacity or 1
			end
		end,
		Default = true
	})
	BackgroundColor = Background:CreateColorSlider({
		Name = "Background Color",
		DefaultHue = 0.8333,
		DefaultSat = 0.0385,
		DefaultValue = 0.102,
		DefaultOpacity = 0.4,
		Function = function(Hue: number, Sat: number, Val: number, Opacity: number)
			if Holder then
				Holder.BackgroundColor3 = Color3.fromHSV(Hue, Sat, Val)
				Holder.BackgroundTransparency = Background.Enabled and 1 - Opacity or 1
			end
		end,
		Darker = true
	})
	Holder = Compass.Children
	Holder.BackgroundColor3 = Color3.fromRGB(26, 25, 26)
	Holder.BackgroundTransparency = 0.6
	local HolderCorner: UICorner = Instance.new("UICorner")
	HolderCorner.CornerRadius = UDim.new(0, 4)
	HolderCorner.Parent = Holder
	Strip = Instance.new("Frame")
	Strip.BackgroundTransparency = 1
	Strip.ClipsDescendants = true
	Strip.Name = "Strip"
	Strip.Position = UDim2.fromOffset(0, -20)
	Strip.Size = UDim2.fromOffset(616, 80)
	Strip.Parent = Holder
	HeadingLabel = Instance.new("TextLabel")
	HeadingLabel.AnchorPoint = Vector2.new(0.5, 0)
	HeadingLabel.BackgroundTransparency = 1
	HeadingLabel.FontFace = UIPallet.FontSemiBold
	HeadingLabel.Position = UDim2.fromOffset(StripCentre, 0)
	HeadingLabel.Size = UDim2.fromOffset(200, 16)
	HeadingLabel.TextColor3 = PlateColor
	HeadingLabel.TextSize = 12
	HeadingLabel.Parent = Strip
	local Arrow: ImageLabel = Instance.new("ImageLabel")
	Arrow.AnchorPoint = Vector2.new(0.5, 0)
	Arrow.BackgroundTransparency = 1
	Arrow.Image = GetVapeAsset(`MeowClient/assets/new/compassarrow.png`)
	Arrow.Position = UDim2.fromOffset(StripCentre, 15)
	Arrow.Size = UDim2.fromOffset(19, 32)
	Arrow.Parent = Strip
	for i: number = 1, 29 do
		local Slot: Frame = Instance.new("Frame")
		Slot.BackgroundTransparency = 1
		Slot.Size = UDim2.new()
		Slot.Visible = false
		Slot.Parent = Strip
		local Bar: Frame = Instance.new("Frame")
		Bar.AnchorPoint = Vector2.new(0.5, 0)
		Bar.BackgroundColor3 = WhiteColor
		Bar.BorderSizePixel = 0
		Bar.Position = MajorPosition
		Bar.Size = MajorSize
		Bar.Parent = Slot
		local Label: TextLabel = Instance.new("TextLabel")
		Label.AnchorPoint = Vector2.new(0.5, 0)
		Label.BackgroundTransparency = 1
		Label.FontFace = UIPallet.FontSemiBold
		Label.Position = UDim2.fromOffset(0, 43)
		Label.Size = UDim2.fromOffset(60, 20)
		Label.TextColor3 = WhiteColor
		Label.TextSize = 11
		Label.Parent = Slot
		Slots[i] = {Object = Slot, Bar = Bar, Label = Label}
	end
end)


--@aether-file Legit/Coords.lua
run(function()
	local Entity = entitylib
	local GetFontBounds = getfontsize
	local GetVapeAsset = getcustomasset
	local UIPallet = vape.Libraries.uipallet
	local RunService = runService
	local Camera = gameCamera
	local Coords
	local DisplayType
	local Background
	local BackgroundColor
	local HorizontalAxes = {}
	local VerticalAxes = {}
	local CoordText: {string} = {}
	local Positives: {[number]: boolean} = {}
	local Last = {}
	local PositiveColor: Color3 = Color3.fromRGB(5, 134, 105)
	local NegativeColor: Color3 = Color3.fromRGB(250, 50, 56)
	local TriangleArrow: string = GetVapeAsset(`MeowClient/assets/new/triangle.png`)
	local DigitWidth: number = GetFontBounds("0", 19, UIPallet.Font).X
	local Holder, Horizontal, Vertical
	local HorizontalMaterial, VerticalMaterial

	local function AddLabel(Parent: Instance, TextSize: number, TextColor: Color3): TextLabel
		local Label: TextLabel = Instance.new("TextLabel")
		Label.BackgroundTransparency = 1
		Label.FontFace = UIPallet.Font
		Label.Size = UDim2.fromOffset(200, 20)
		Label.TextColor3 = TextColor
		Label.TextSize = TextSize
		Label.TextXAlignment = Enum.TextXAlignment.Left
		Label.Parent = Parent

		return Label
	end

	local function AddArrow(Parent: Instance)
		local Box: Frame = Instance.new("Frame")
		Box.BackgroundColor3 = Color3.fromRGB(26, 25, 26)
		Box.BackgroundTransparency = 0.431
		Box.Size = UDim2.fromOffset(16, 16)
		Box.Parent = Parent
		local Corner: UICorner = Instance.new("UICorner")
		Corner.CornerRadius = UDim.new(0, 3)
		Corner.Parent = Box
		local Triangle: ImageLabel = Instance.new("ImageLabel")
		Triangle.BackgroundTransparency = 1
		Triangle.Image = TriangleArrow
		Triangle.Size = UDim2.fromOffset(8, 4)
		Triangle.Parent = Box

		return Box, Triangle
	end

	local function AddDivider(Parent: Instance, Size: UDim2): Frame
		local Divider: Frame = Instance.new("Frame")
		Divider.BackgroundColor3 = Color3.new(1, 1, 1)
		Divider.BackgroundTransparency = 0.8
		Divider.BorderSizePixel = 0
		Divider.Size = Size
		Divider.Parent = Parent

		return Divider
	end

	local function Update()
		if vape.ThreadFix then
			setthreadidentity(8)
		end

		if not Entity.isAlive then
			return
		end

		local Position: Vector3 = Entity.character.RootPart.Position
		local Look: Vector3 = Camera.CFrame.LookVector
		local Material: string = Entity.character.Humanoid.FloorMaterial.Name
		local X, Y, Z = math.round(Position.X), math.round(Position.Y), math.round(Position.Z)
		local PositiveX, PositiveZ = Look.X > 0, Look.Z > 0
		if Last.x == X and Last.y == Y and Last.z == Z and Last.positivex == PositiveX and Last.positivez == PositiveZ and Last.material == Material and Last.display == DisplayType.Value then
			return
		end

		Last.x, Last.y, Last.z, Last.positivex, Last.positivez, Last.material, Last.display = X, Y, Z, PositiveX, PositiveZ, Material, DisplayType.Value
		CoordText[1] = tostring(X)
		CoordText[2] = tostring(Y)
		CoordText[3] = tostring(Z)
		Positives[1] = PositiveX
		Positives[3] = PositiveZ

		if DisplayType.Value == "Vertical" then
			for i: number, v: any in VerticalAxes do
				v.Value.Text = CoordText[i]

				if v.Triangle then
					v.Triangle.ImageColor3 = Positives[i] and PositiveColor or NegativeColor
					v.Triangle.Position = UDim2.fromOffset(4, Positives[i] and 5 or 6)
					v.Triangle.Rotation = Positives[i] and 180 or 0
				end
			end

			VerticalMaterial.Text = Material
			return
		end

		local Offset: number = 20

		for i: number, v: any in HorizontalAxes do
			v.Label.Position = UDim2.fromOffset(Offset, 16)
			Offset += v.Width + 5
			v.Value.Text = CoordText[i]
			v.Value.Position = UDim2.fromOffset(Offset, 13)
			Offset += math.max(44, 10 + DigitWidth * #CoordText[i])

			if v.Triangle then
				v.Arrow.Position = UDim2.fromOffset(Offset - 8, 18)
				v.Triangle.ImageColor3 = Positives[i] and PositiveColor or NegativeColor
				v.Triangle.Position = UDim2.fromOffset(4, Positives[i] and 5 or 6)
				v.Triangle.Rotation = Positives[i] and 180 or 0
			end

			if v.Divider then
				Offset += v.Triangle and 20 or 0
				v.Divider.Position = UDim2.fromOffset(Offset - 1, 18)
				Offset += 20
			end
		end

		HorizontalMaterial.Text = Material
		Holder.Size = UDim2.fromOffset(Offset + 24, 70)
	end

	Coords = vape.Categories.Legit:CreateModule({
		Name = "Coords",
		Category = "HUD",
		Function = function(Callback: boolean)
			if Callback then
				Coords:Clean(RunService.RenderStepped:Connect(Update))
			end
		end,
		Size = UDim2.fromOffset(280, 70),
		Tooltip = "Shows your current XYZ coordinates"
	})

	DisplayType = Coords:CreateDropdown({
		Name = "Display Type",
		List = {"Horizontal", "Vertical"},
		Function = function(Value: string)
			if Holder then
				Horizontal.Visible = Value == "Horizontal"
				Vertical.Visible = Value == "Vertical"
				Holder.Size = UDim2.fromOffset(Value == "Vertical" and 140 or 280, Value == "Vertical" and 180 or 70)
			end
		end
	})
	Background = Coords:CreateToggle({
		Name = "Render background",
		Function = function(Callback: boolean)
			if BackgroundColor then
				Holder.BackgroundTransparency = Callback and 1 - BackgroundColor.Opacity or 1
				BackgroundColor.Object.Visible = Callback
			end
		end,
		Default = true
	})
	BackgroundColor = Coords:CreateColorSlider({
		Name = "Background Color",
		DefaultHue = 0.8333,
		DefaultSat = 0.0385,
		DefaultValue = 0.102,
		DefaultOpacity = 0.4,
		Function = function(Hue: number, Sat: number, Val: number, Opacity: number)
			if Holder then
				Holder.BackgroundColor3 = Color3.fromHSV(Hue, Sat, Val)
				Holder.BackgroundTransparency = Background.Enabled and 1 - Opacity or 1
			end
		end,
		Darker = true
	})
	Holder = Coords.Children
	Holder.BackgroundColor3 = Color3.fromRGB(26, 25, 26)
	Holder.BackgroundTransparency = 0.6
	local HolderCorner: UICorner = Instance.new("UICorner")
	HolderCorner.CornerRadius = UDim.new(0, 4)
	HolderCorner.Parent = Holder
	Horizontal = Instance.new("Frame")
	Horizontal.BackgroundTransparency = 1
	Horizontal.Name = "Horizontal"
	Horizontal.Size = UDim2.fromScale(1, 1)
	Horizontal.Parent = Holder
	Vertical = Instance.new("Frame")
	Vertical.BackgroundTransparency = 1
	Vertical.Name = "Vertical"
	Vertical.Size = UDim2.fromScale(1, 1)
	Vertical.Visible = false
	Vertical.Parent = Holder
	for i: number, Axis: string in {"X", "Y", "Z"} do
		local Entry = {Width = GetFontBounds(Axis, 12, UIPallet.Font).X}
		Entry.Label = AddLabel(Horizontal, 12, Color3.new(1, 1, 1))
		Entry.Label.Text = Axis
		Entry.Value = AddLabel(Horizontal, 19, Color3.new(1, 1, 1))

		if Axis ~= "Y" then
			Entry.Arrow, Entry.Triangle = AddArrow(Horizontal)
		end

		if Axis ~= "Z" then
			Entry.Divider = AddDivider(Horizontal, UDim2.fromOffset(2, 16))
		end

		HorizontalAxes[i] = Entry
	end
	for i: number, Axis: string in {"X", "Y", "Z"} do
		local Entry = {}
		Entry.Label = AddLabel(Vertical, 11, Color3.new(1, 1, 1))
		Entry.Label.Text = Axis
		Entry.Label.Position = UDim2.fromOffset(16, 16 + (i - 1) * 45)
		Entry.Value = AddLabel(Vertical, 17, Color3.new(1, 1, 1))
		Entry.Value.Position = UDim2.fromOffset(21 + GetFontBounds(Axis, 11, UIPallet.Font).X, 13 + (i - 1) * 45)

		if Axis ~= "Y" then
			Entry.Arrow, Entry.Triangle = AddArrow(Vertical)
			Entry.Arrow.Position = UDim2.fromOffset(108, Axis == "X" and 18 or 105)
		end

		VerticalAxes[i] = Entry
	end
	for i: number = 1, 3 do
		local Divider: Frame = AddDivider(Vertical, UDim2.fromOffset(110, 2))
		Divider.Position = UDim2.fromOffset(16, 2 + i * 45)
	end
	local HorizontalLabel: TextLabel = AddLabel(Horizontal, 12, Color3.new(1, 1, 1))
	HorizontalLabel.Text = "MATERIAL:"
	HorizontalLabel.Position = UDim2.fromOffset(20, 41)
	HorizontalMaterial = AddLabel(Horizontal, 12, Color3.fromRGB(255, 160, 84))
	HorizontalMaterial.Position = UDim2.fromOffset(20 + GetFontBounds("MATERIAL: ", 12, UIPallet.Font).X, 41)
	local VerticalLabel: TextLabel = AddLabel(Vertical, 11, Color3.new(1, 1, 1))
	VerticalLabel.Text = "MATERIAL:"
	VerticalLabel.Position = UDim2.fromOffset(16, 146)
	VerticalMaterial = AddLabel(Vertical, 11, Color3.fromRGB(255, 160, 84))
	VerticalMaterial.Position = UDim2.fromOffset(24 + GetFontBounds("MATERIAL:", 11, UIPallet.Font).X, 146)
end)


--@aether-file Legit/Disguise.lua
run(function()
	local Disguise
	local Mode
	local IDBox
	local Generation: number = 0
	local Disguised: Model?
	local AppliedKey: string?
	local HeadMesh: {Head: MeshPart, Copy: MeshPart}?
	local EmoteRecord: {[string]: any}?
	local Connections: {RBXScriptConnection} = {}
	local Cloned: {[Instance]: boolean} = {}
	local Stashed: {[Instance]: Instance} = {}
	local Colors: {[BasePart]: Color3} = {}
	local Animations: {[Animation]: string} = {}
	local UserIds: {[string]: number} = {}
	local Descriptions: {[number]: HumanoidDescription} = {}
	local Appearance: {string} = {'Accoutrement', 'Clothing', 'ShirtGraphic', 'BodyColors'}
	local Inherited: {string} = {'HeightScale', 'WidthScale', 'DepthScale', 'HeadScale', 'BodyTypeScale', 'ProportionScale', 'Torso', 'LeftArm', 'RightArm', 'LeftLeg', 'RightLeg'}
	local ApplyMethods: {string} = {'ApplyDescriptionResetAsync', 'ApplyDescriptionReset', 'ApplyDescriptionAsync', 'ApplyDescription', 'ApplyDescriptionClientServer'}

	local function IsAppearance(Object: Instance): boolean
		if Object:GetAttribute('InvItem') ~= nil or Object:GetAttribute('ArmorSlot') ~= nil or Object:GetAttribute('IsBackpack') ~= nil then
			return false
		end

		for _, ClassName: string in Appearance do
			if Object:IsA(ClassName) then
				return true
			end
		end

		return false
	end

	local function Hide(Object: Instance)
		local Parent: Instance? = Object.Parent
		if Cloned[Object] or not Parent then
			return
		end

		Stashed[Object] = Parent
		task.defer(function()
			if Stashed[Object] ~= Parent then
				return
			end

			if Object.Parent == Parent then
				pcall(function()
					Object.Parent = nil
				end)
			else
				Stashed[Object] = nil
			end
		end)
	end

	local function CopyMesh(Target: MeshPart, Source: MeshPart): boolean
		return pcall(function()
			Target:ApplyMesh(Source)
		end) or pcall(function()
			Target.MeshId = Source.MeshId
		end)
	end

	local function Reset(Revert: boolean)
		Generation += 1
		Disguised = nil
		AppliedKey = nil

		for _, v: RBXScriptConnection in Connections do
			v:Disconnect()
		end
		table.clear(Connections)

		if Revert then
			for Object: Instance in Cloned do
				Object:Destroy()
			end

			for Object: Instance, Parent: Instance in Stashed do
				pcall(function()
					Object.Parent = Parent
				end)
			end

			for Part: BasePart, Color: Color3 in Colors do
				if Part.Parent then
					Part.Color = Color
				end
			end

			if HeadMesh and HeadMesh.Head.Parent then
				CopyMesh(HeadMesh.Head, HeadMesh.Copy)
			end

			if EmoteRecord then
				pcall(function()
					EmoteRecord.Description.JumpAnimation = EmoteRecord.JumpAnimation
					EmoteRecord.Description:SetEmotes(EmoteRecord.Emotes)
					EmoteRecord.Description:SetEquippedEmotes(EmoteRecord.Equipped)
				end)
			end

			for Target: Animation, AnimationId: string in Animations do
				Target.AnimationId = AnimationId
			end
		end

		if HeadMesh then
			HeadMesh.Copy:Destroy()
		end

		HeadMesh = nil
		EmoteRecord = nil
		table.clear(Cloned)
		table.clear(Stashed)
		table.clear(Colors)
		table.clear(Animations)
	end

	local function ResolveUserId(Text: string): number?
		local Name: string = (Text:gsub('[%s@]', ''))
		if Name == '' then
			return 239702688
		end

		if Name:match('^%d+$') then
			return tonumber(Name)
		end

		local Key: string = Name:lower()
		if not UserIds[Key] then
			local Success, UserId = pcall(function()
				return playersService:GetUserIdFromNameAsync(Name)
			end)

			if Success and UserId then
				UserIds[Key] = UserId
			end
		end

		return UserIds[Key]
	end

	local function GetDescription(UserId: number): HumanoidDescription?
		if not Descriptions[UserId] then
			for i: number = 1, 3 do
				local Success, Description = pcall(function()
					return playersService:GetHumanoidDescriptionFromUserId(UserId)
				end)

				if Success and Description then
					Descriptions[UserId] = Description
					break
				end

				if i < 3 then
					task.wait(1)
				end
			end
		end

		return Descriptions[UserId] and Descriptions[UserId]:Clone()
	end

	local function ApplyDescription(Target: Humanoid, Description: HumanoidDescription): boolean
		local Result: boolean?
		task.spawn(function()
			for _, Method: string in ApplyMethods do
				if pcall(function()
					Target[Method](Target, Description)
				end) then
					Result = true
					return
				end
			end

			Result = false
		end)

		local Deadline: number = tick() + 10
		while Result == nil and tick() < Deadline do
			task.wait(0.1)
		end

		return Result == true
	end

	local function DisguiseCharacter(Ent, Current: number)
		local UserId: number? = ResolveUserId(IDBox.Value)
		if Current ~= Generation then
			return
		end

		if not UserId then
			notif('Disguise', `Could not find the user {IDBox.Value}`, 5, 'warning')
			return
		end

		local Deadline: number = tick() + 5
		while not lplr:HasAppearanceLoaded() and tick() < Deadline do
			task.wait(0.1)
		end

		local Description: HumanoidDescription? = GetDescription(UserId)
		local Character: Model = Ent.Character
		if Current ~= Generation or not Character.Parent then
			if Description then
				Description:Destroy()
			end

			return
		end

		if not Description then
			notif('Disguise', `Could not load the avatar of user {UserId}`, 5, 'warning')
			return
		end

		local Original: HumanoidDescription? = Ent.Humanoid:FindFirstChildOfClass('HumanoidDescription')
		if Original then
			for _, Property: string in Inherited do
				Description[Property] = Original[Property]
			end
		end

		local Archivable: boolean = Character.Archivable
		Character.Archivable = true
		local Clone: Model? = Character:Clone()
		Character.Archivable = Archivable
		if not Clone then
			Description:Destroy()
			notif('Disguise', 'Could not copy your character', 5, 'warning')
			return
		end

		local Objects: {Instance} = Clone:GetDescendants()
		table.insert(Objects, Clone)
		for _, v: Instance in Objects do
			for _, Tag: string in v:GetTags() do
				v:RemoveTag(Tag)
			end

			if v:IsA('LuaSourceContainer') then
				v:Destroy()
			elseif v:IsA('BasePart') and v.Parent == Clone then
				v.CanCollide = false
				v.CanQuery = false
				v.CanTouch = false
				v.Anchored = v.Name == 'HumanoidRootPart'
			end
		end

		local CloneHumanoid: Humanoid? = Clone:FindFirstChildOfClass('Humanoid')
		if CloneHumanoid then
			CloneHumanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		end

		Clone.Name = 'DisguiseRig'
		Clone:PivotTo(Clone:GetPivot() + Vector3.new(0, 1000, 0))
		Clone.Parent = workspace

		local Applied: boolean = CloneHumanoid ~= nil and ApplyDescription(CloneHumanoid, Description)
		if not Applied and Current == Generation then
			notif('Disguise', `Could not apply the avatar of user {UserId}`, 5, 'warning')
		end

		local Head: BasePart? = Ent.Head
		if not Applied or Current ~= Generation or not Character.Parent or not (Head and Head.Parent) then
			Clone:Destroy()
			Description:Destroy()
			return
		end

		table.insert(Connections, Character.ChildAdded:Connect(function(Child: Instance)
			if IsAppearance(Child) then
				Hide(Child)
			end
		end))

		for _, Child: Instance in Character:GetChildren() do
			if IsAppearance(Child) then
				Hide(Child)
			elseif Child:IsA('BasePart') and Child.Name ~= 'HumanoidRootPart' then
				Colors[Child] = Child.Color
			end
		end

		for _, Child: Instance in Clone:GetChildren() do
			if not IsAppearance(Child) then
				continue
			end

			for _, v: Instance in Child:GetDescendants() do
				if v:IsA('Weld') and v.Part1 and v.Part1.Parent == Clone then
					v.Part1 = Character:FindFirstChild(v.Part1.Name)
				elseif v:IsA('RigidConstraint') and v.Attachment1 and v.Attachment1.Parent and v.Attachment1.Parent.Parent == Clone then
					local Part: Instance? = Character:FindFirstChild(v.Attachment1.Parent.Name)
					v.Attachment1 = Part and Part:FindFirstChild(v.Attachment1.Name)
				end
			end

			Cloned[Child] = true
			Child.Parent = Character
		end

		local CloneHead: Instance? = Clone:FindFirstChild('Head')
		local Face: Instance? = Head:FindFirstChild('face')
		local CloneFace: Instance? = CloneHead and CloneHead:FindFirstChild('face')

		table.insert(Connections, Head.ChildAdded:Connect(function(Child: Instance)
			if Child:IsA('Decal') and Child.Name == 'face' then
				Hide(Child)
			end
		end))

		if Face then
			Hide(Face)
		end

		if CloneFace then
			Cloned[CloneFace] = true
			CloneFace.Parent = Head
		end

		if CloneHead and CloneHead:IsA('MeshPart') and Head:IsA('MeshPart') and not Head:FindFirstChild('FaceControls') then
			local Copied, Copy = pcall(Head.Clone, Head)
			Copy = Copied and Copy or nil
			if Copy and CopyMesh(Head, CloneHead) then
				Copy:ClearAllChildren()
				HeadMesh = {Head = Head, Copy = Copy}

				for _, v: Instance in Head:GetChildren() do
					if v:IsA('SurfaceAppearance') then
						Hide(v)
					end
				end

				for _, v: Instance in CloneHead:GetChildren() do
					if v:IsA('SurfaceAppearance') then
						Cloned[v] = true
						v.Parent = Head
					end
				end
			elseif Copy then
				Copy:Destroy()
			end
		end

		if Original then
			pcall(function()
				local Record = {
					Description = Original,
					Emotes = Original:GetEmotes(),
					Equipped = Original:GetEquippedEmotes(),
					JumpAnimation = Original.JumpAnimation
				}

				EmoteRecord = Record
				Original.JumpAnimation = Description.JumpAnimation
				Original:SetEmotes(Description:GetEmotes())
				Original:SetEquippedEmotes(Description:GetEquippedEmotes())
			end)
		end

		Clone:Destroy()
		Description:Destroy()
	end

	local function DisguiseAnimation(Ent, Current: number)
		local BundleId: number? = IDBox.Value == '' and 43 or tonumber(IDBox.Value)
		if not BundleId then
			notif('Disguise', 'Animation mode takes an animation pack bundle ID', 5, 'warning')
			return
		end

		local Success, Data = pcall(function()
			return marketplaceService:GetProductInfo(BundleId, Enum.InfoType.Bundle)
		end)

		local Animate: Instance? = Ent.Character:FindFirstChild('Animate')
		if Current ~= Generation then
			return
		end

		if not Success or type(Data) ~= 'table' then
			notif('Disguise', `Could not load bundle {BundleId}`, 5, 'warning')
			return
		end

		if Data.BundleType ~= 'AvatarAnimations' then
			notif('Disguise', "that's not an animation pack", 5, 'warning')
			return
		end

		if not Animate then
			notif('Disguise', 'Your character has no Animate script to change', 5, 'warning')
			return
		end

		for _, Item: any in Data.Items or {} do
			if type(Item) ~= 'table' or type(Item.Name) ~= 'string' then
				continue
			end

			local Words: {string} = Item.Name:split(' ')
			local Folder: Instance? = Animate:FindFirstChild(Words[#Words]:lower())
			local Target: Animation? = Folder and Folder:FindFirstChildWhichIsA('Animation')
			if not Target then
				continue
			end

			local Loaded, Objects = pcall(function()
				return game:GetObjects(`rbxassetid://{Item.Id}`)
			end)

			local Source: Animation? = Loaded and type(Objects) == 'table' and Objects[1] and Objects[1]:FindFirstChildWhichIsA('Animation', true)
			if Current ~= Generation then
				return
			end

			if Source then
				Animations[Target] = Animations[Target] or Target.AnimationId
				Target.AnimationId = Source.AnimationId
			end
		end
	end

	local function LocalAdded(Ent)
		if vape.ThreadFix then
			setthreadidentity(8)
		end

		local Key: string = `{Mode.Value}:{IDBox.Value}`
		if Ent.Character == Disguised and Key == AppliedKey then
			return
		end

		Reset(Ent.Character == Disguised)
		Disguised = Ent.Character
		AppliedKey = Key

		if Mode.Value == 'Character' then
			DisguiseCharacter(Ent, Generation)
		else
			DisguiseAnimation(Ent, Generation)
		end
	end

	Disguise = vape.Categories.Legit:CreateModule({
		Name = 'Disguise',
		Category = 'Game',
		Function = function(Callback: boolean)
			if vape.ThreadFix then
				setthreadidentity(8)
			end

			if Callback then
				Disguise:Clean(entitylib.Events.LocalAdded:Connect(LocalAdded))
				if entitylib.isAlive then
					task.spawn(LocalAdded, entitylib.character)
				end
			else
				Reset(true)
			end
		end,
		Tooltip = 'Makes you look like another player or use other animations'
	})

	Mode = Disguise:CreateDropdown({
		Name = 'Mode',
		List = {'Character', 'Animation'},
		Function = function()
			if Disguise.Enabled then
				Disguise:Toggle()
				Disguise:Toggle()
			end
		end
	})
	IDBox = Disguise:CreateTextBox({
		Name = 'Disguise',
		Placeholder = 'User ID, username or bundle ID',
		Function = function(Enter: boolean)
			if Enter and Disguise.Enabled then
				Disguise:Toggle()
				Disguise:Toggle()
			end
		end
	})
end)


--@aether-file Legit/FFlagEditor.lua
run(function()
    local FFlag
    local Flags

    local function executorName()
	local ok, name = pcall(function()
		return identifyexecutor()
	end)
	return ok and type(name) == 'string' and name or 'this executor'
    end

    local function ChangeFFlag(suc)
	if not suc or not FFlag.Enabled then
		return
	end
	local success, json = pcall(function()
		return httpService:JSONDecode(Flags.Value)
	end)

	if not success or typeof(json) ~= 'table' then
		notif('AetherV2', 'Invalid json format for fflag', 12, 'warning')
		return
	end

	local applied, failed = 0, 0
	for i, v in json do
		i = tostring(i):gsub('DFInt', '')
			:gsub('DFFlag', '')
			:gsub('FFlag', '')
			:gsub('FInt', '')
			:gsub('DFString', '')
			:gsub('FString', '')

		if pcall(setfflag, i, tostring(v)) then
			applied += 1
		else
			failed += 1
		end
	end

	if applied > 0 then
		notif('AetherV2', applied..' FFlag'..(applied == 1 and '' or 's')..' applied'..(failed > 0 and ', '..failed..' refused' or '')..'. Go in a new game to take effect', 12, 'info')
	else
		notif('AetherV2', 'None of the FFlags could be applied', 12, 'warning')
	end
    end

    FFlag = vape.Categories.Legit:CreateModule({
	Name = 'FFlagEditor',
	Function = function(call)
		if call then
			if type(setfflag) ~= 'function' then
				notif('FFlagEditor', 'This module needs setfflag, which '..executorName()..' does not have.', 8, 'warning')
				FFlag:Toggle()
				return
			end
			ChangeFFlag(true)
		elseif type(setfflag) == 'function' then
			notif('AetherV2', 'Inorder to disable fflags you have applied, You need to restart roblox', 20, 'info')
		end
	end,
	Tooltip = 'Applies fast flags that you paste in as JSON',
    })

    Flags = FFlag:CreateTextBox({
	Name = 'FFlags',
	Placeholder = 'json format only',
	Function = ChangeFFlag,
    })
end)


--@aether-file Legit/FOV.lua
run(function()
    local FOV
    local Value
    local oldfov

    FOV = vape.Categories.Legit:CreateModule({
	Name = 'FOV',
	Function = function(callback)
		if callback then
			oldfov = gameCamera.FieldOfView
			repeat
				gameCamera.FieldOfView = Value.Value
				task.wait()
			until not FOV.Enabled
		else
			gameCamera.FieldOfView = oldfov
		end
	end,
	Tooltip = 'Changes your field of view',
    })
    Value = FOV:CreateSlider({
	Name = 'FOV',
	Min = 30,
	Max = 120,
    })
end)


--@aether-file Legit/FPS.lua
run(function()
    local FPS
    local label

    FPS = vape.Categories.Legit:CreateModule({
	Name = 'FPS',
	Category = 'Hud',
	Function = function(callback)
		if callback then
			local frames, head, startClock = {}, 1, os.clock()
			local nextUpdate = 0
			FPS:Clean(runService.RenderStepped:Connect(function()
				local now = os.clock()
				frames[#frames + 1] = now
				while head < #frames and frames[head] < now - 1 do
					head += 1
				end
				if head > 128 then
					local kept = table.create(#frames - head + 1)
					for index = head, #frames do kept[#kept + 1] = frames[index] end
					frames, head = kept, 1
				end
				if now >= nextUpdate then
					nextUpdate = now + 0.25
					local elapsed = now - startClock
					local count = #frames - head + 1
					local rate = elapsed < 1 and (elapsed > 0 and count / elapsed or 0) or count
					label.Text = math.floor(rate + 0.5) .. ' FPS'
				end
			end))
		end
	end,
	Size = UDim2.fromOffset(100, 41),
	Tooltip = 'Shows the current framerate',
    })
    FPS:CreateFont({
	Name = 'Font',
	Blacklist = 'Gotham',
	Function = function(val)
		label.FontFace = val
	end,
    })
    FPS:CreateColorSlider({
	Name = 'Colour',
	DefaultValue = 0,
	DefaultOpacity = 0.5,
	Function = function(hue, sat, val, opacity)
		label.BackgroundColor3 = Color3.fromHSV(hue, sat, val)
		label.BackgroundTransparency = 1 - opacity
	end,
    })
    label = Instance.new('TextLabel')
    label.Size = UDim2.fromScale(1, 1)
    label.BackgroundTransparency = 0.5
    label.TextSize = 15
    label.Font = Enum.Font.Gotham
    label.Text = 'inf FPS'
    label.TextColor3 = Color3.new(1, 1, 1)
    label.BackgroundColor3 = Color3.new()
    label.Parent = FPS.Children
    local corner = Instance.new('UICorner')
    corner.CornerRadius = UDim.new(0, 4)
    corner.Parent = label
end)


--@aether-file Legit/LowHealthVignette.lua
run(function()
    local LowHealthVignette, Threshold, WarningColor, Intensity, Pulse, Heartbeat
    local gui, heartbeatSound
    local edges = {}

    local function cleanup()
        if heartbeatSound then
            heartbeatSound:Stop()
            heartbeatSound:Destroy()
            heartbeatSound = nil
        end
        if gui then
            gui:Destroy()
            gui = nil
        end
        table.clear(edges)
    end

    local function effectiveHealth(character, humanoid)
        local shield = 0
        for _, attribute in {'Shield', 'HealthShield', 'Absorption', 'ExtraHealth'} do
            shield = math.max(shield, tonumber(character:GetAttribute(attribute)) or 0)
        end
        return humanoid.Health + shield, humanoid.MaxHealth + shield
    end

    local function createEdge(name, size, position, rotation)
        local edge = Instance.new('Frame')
        edge.Name = name
        edge.Size = size
        edge.Position = position
        edge.BorderSizePixel = 0
        edge.BackgroundTransparency = 1
		edge.ZIndex = 50
        edge.Parent = gui

        local gradient = Instance.new('UIGradient')
        gradient.Rotation = rotation
        gradient.Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0),
            NumberSequenceKeypoint.new(1, 1)
        })
        gradient.Parent = edge
        table.insert(edges, edge)
    end

    local function localHumanoid()
        local character = lplr.Character
        local humanoid = character and character:FindFirstChildOfClass('Humanoid')
        if not character or not humanoid or humanoid.Health <= 0 then return end
        local subject = gameCamera and gameCamera.CameraSubject
        if subject and subject:IsA('Humanoid') and subject ~= humanoid then return end
        return character, humanoid
    end

    LowHealthVignette = vape.Categories.Legit:CreateModule({
        Name = 'LowHealthVignette',
        Function = function(enabled)
            cleanup()
            if not enabled then return end

            gui = Instance.new('Frame')
            gui.Name = 'AetherLowHealthVignette'
			gui.Size = UDim2.fromScale(1, 1)
			gui.BackgroundTransparency = 1
			gui.ZIndex = 50
            gui.Parent = vape.gui

            createEdge('Top', UDim2.new(1, 0, 0.18, 0), UDim2.fromScale(0, 0), 90)
            createEdge('Bottom', UDim2.new(1, 0, 0.18, 0), UDim2.fromScale(0, 0.82), 270)
            createEdge('Left', UDim2.new(0.14, 0, 0.64, 0), UDim2.fromScale(0, 0.18), 0)
            createEdge('Right', UDim2.new(0.14, 0, 0.64, 0), UDim2.fromScale(0.86, 0.18), 180)

            heartbeatSound = Instance.new('Sound')
            heartbeatSound.Name = 'Heartbeat'
            heartbeatSound.SoundId = 'rbxassetid://9114221327'
            heartbeatSound.Looped = true
            heartbeatSound.Volume = 0
            heartbeatSound.Parent = gui

            local accumulator, strength, warningColor = 0, 0, Color3.fromHSV(WarningColor.Hue, WarningColor.Sat, WarningColor.Value)
            local lastStrength
            LowHealthVignette:Clean(runService.RenderStepped:Connect(function(delta)
                accumulator += delta
                if accumulator >= 1 / 30 then
                    accumulator = 0
                    warningColor = Color3.fromHSV(WarningColor.Hue, WarningColor.Sat, WarningColor.Value)
                    for _, edge in edges do edge.BackgroundColor3 = warningColor end
                    local character, humanoid = localHumanoid()
                    strength = 0
                    if character and humanoid then
                        local health, maximum = effectiveHealth(character, humanoid)
                        local threshold = Threshold.Value / 100
                        local ratio = maximum > 0 and health / maximum or 1
                        if ratio <= threshold then
                            strength = math.clamp((threshold - ratio) / math.max(threshold, 0.01), 0, 1)
                            strength *= Intensity.Value / 100
                        end
                    end
                end
                local visibleStrength = Pulse.Enabled and strength * (0.75 + math.sin(os.clock() * 6) * 0.25) or strength
                if visibleStrength ~= lastStrength then
                    lastStrength = visibleStrength
                    for _, edge in edges do
                        edge.BackgroundTransparency = 1 - visibleStrength
                    end
                end

                heartbeatSound.Volume = visibleStrength > 0 and Heartbeat.Enabled and visibleStrength / 3 or 0
                if heartbeatSound.Volume > 0 and not heartbeatSound.IsPlaying then
                    heartbeatSound:Play()
                elseif heartbeatSound.Volume == 0 and heartbeatSound.IsPlaying then
                    heartbeatSound:Stop()
                end
            end))
        end,
        Tooltip = 'Flashes the screen edge when your health is low'
    })
    Threshold = LowHealthVignette:CreateSlider({Name = 'Health percentage', Min = 1, Max = 100, Default = 30, Suffix = '%'})
    WarningColor = LowHealthVignette:CreateColorSlider({Name = 'Colour', DefaultValue = 0, DefaultOpacity = 1})
    Intensity = LowHealthVignette:CreateSlider({Name = 'Intensity', Min = 1, Max = 100, Default = 70, Suffix = '%'})
    Pulse = LowHealthVignette:CreateToggle({Name = 'Pulse', Default = true})
    Heartbeat = LowHealthVignette:CreateToggle({Name = 'Heartbeat'})
end)


--@aether-file Legit/Keystrokes.lua
run(function()
	local GetFontBounds = getfontsize
	local GetVapeAsset = getcustomasset
	local UIPallet = vape.Libraries.uipallet
	local RunService = runService
	local Tween = vape.Libraries.tween
	local UserInputService = inputService
	local Keystrokes
	local KeyStyle
	local MouseStyle
	local ShowSpacebar
	local ShowCpsOnly
	local ColourMode
	local PartColours = {}
	local Keys = {}
	local LeftClicks: {number} = {}
	local RightClicks: {number} = {}
	local ArrowIcons: {[string]: string} = {
		W = GetVapeAsset(`MeowClient/assets/new/key_up.png`),
		A = GetVapeAsset(`MeowClient/assets/new/key_left.png`),
		S = GetVapeAsset(`MeowClient/assets/new/key_down.png`),
		D = GetVapeAsset(`MeowClient/assets/new/key_right.png`)
	}
	local Keybinds: {[Enum.KeyCode]: string} = {
		[Enum.KeyCode.W] = "W",
		[Enum.KeyCode.A] = "A",
		[Enum.KeyCode.S] = "S",
		[Enum.KeyCode.D] = "D",
		[Enum.KeyCode.Space] = "Space"
	}
	local ReleasedBackground: Color3 = Color3.fromRGB(20, 20, 20)
	local PressedText: Color3 = Color3.fromRGB(20, 20, 20)
	local KeyTween: TweenInfo = TweenInfo.new(0.05, Enum.EasingStyle.Linear)
	local Holder, MouseIcons, CpsHolder, CpsBackground, CpsDivider, CpsLeft, CpsRight, CpsLabel
	local LeftMouseIcon, RightMouseIcon, MiddleMouseIcon
	local ShownLeft, ShownRight

	local function PickColour(Part: string, Default: Color3, DefaultTransparency: number): (Color3, number)
		local Slider = ColourMode and (ColourMode:Has(Part) and PartColours[Part] or ColourMode:Has("Everything") and PartColours.Everything)
		if Slider then
			return Color3.fromHSV(Slider.Hue, Slider.Sat, Slider.Value), DefaultTransparency
		end
		return Default, DefaultTransparency
	end

	local function KeyColours(Pressed: boolean): (Color3, number, Color3)
		local Text: Color3 = PickColour("Text", Color3.new(1, 1, 1), 0)
		if Pressed then
			local Fill: Color3, Transparency: number = PickColour("Pressed key", Color3.new(1, 1, 1), 0)
			return Fill, Transparency, PressedText
		end
		local Fill: Color3, Transparency: number = PickColour("Key background", ReleasedBackground, 0.294)
		return Fill, Transparency, Text
	end

	local function AddLabel(Parent: Instance, Name: string, Text: string): TextLabel
		local Label: TextLabel = Instance.new("TextLabel")
		Label.BackgroundTransparency = 1
		Label.FontFace = UIPallet.FontDisplay
		Label.Name = Name
		Label.Size = UDim2.fromOffset(200, 22)
		Label.Text = Text
		Label.TextColor3 = Color3.fromRGB(209, 209, 209)
		Label.TextSize = 16 * UIPallet.DisplayScale
		Label.Parent = Parent

		return Label
	end

	local function PlaceCps(Label: TextLabel, X: number, CenterY: number, Alignment: Enum.TextXAlignment)
		Label.Position = UDim2.fromOffset(Alignment == Enum.TextXAlignment.Right and X - 200 or X, CenterY - 11)
		Label.TextXAlignment = Alignment
	end

	local function PlaceKey(Entry, X: number, Y: number, Width: number, Height: number)
		Entry.Object.Position = UDim2.fromOffset(X, Y - 1)
		Entry.Object.Size = UDim2.fromOffset(Width, Height + 1)
		Entry.Label.Position = UDim2.fromOffset((Width / 2) - 100, 5.75)
		Entry.Icon.Position = UDim2.fromOffset((Width / 2) - 4.4, 6)
	end

	local function PressKey(Entry, Pressed: boolean)
		if Entry.Pressed == Pressed then
			return
		end

		Entry.Pressed = Pressed
		Entry.Shadow.Enabled = Pressed
		local Fill: Color3, Transparency: number, Text: Color3 = KeyColours(Pressed)

		Tween:Tween(Entry.Object, KeyTween, {
			BackgroundColor3 = Fill,
			BackgroundTransparency = Transparency
		})

		Tween:Tween(Entry.Bar, KeyTween, {
			BackgroundColor3 = Text
		})

		Tween:Tween(Entry.Icon, KeyTween, {
			ImageColor3 = Text
		})

		Tween:Tween(Entry.Label, KeyTween, {
			TextColor3 = Text
		})

		if Entry.Mouse then
			Tween:Tween(Entry.Mouse, KeyTween, {
				ImageColor3 = Fill,
				ImageTransparency = Transparency
			})
		end
	end

	local function ApplyColours()
		if not (Holder and CpsBackground) then
			return
		end

		for _, Entry: any in Keys do
			local Fill: Color3, Transparency: number, Text: Color3 = KeyColours(Entry.Pressed)
			Entry.Object.BackgroundColor3 = Fill
			Entry.Object.BackgroundTransparency = Transparency
			Entry.Bar.BackgroundColor3 = Text
			Entry.Icon.ImageColor3 = Text
			Entry.Label.TextColor3 = Text
			if Entry.Mouse then
				Entry.Mouse.ImageColor3 = Fill
				Entry.Mouse.ImageTransparency = Transparency
			end
		end

		local CpsFill: Color3, CpsTransparency: number = PickColour("CPS box", ReleasedBackground, 0.294)
		CpsBackground.BackgroundColor3 = CpsFill
		CpsBackground.BackgroundTransparency = CpsTransparency
		local CpsText: Color3 = PickColour("Text", Color3.fromRGB(209, 209, 209), 0)
		CpsDivider.BackgroundColor3 = CpsText
		CpsLeft.TextColor3 = CpsText
		CpsRight.TextColor3 = CpsText
		CpsLabel.TextColor3 = CpsText
	end

	local function CountClicks(Clicks: {number}): number
		local Now: number = tick()
		while Clicks[1] and Clicks[1] < Now do
			table.remove(Clicks, 1)
		end

		return #Clicks
	end

	local function RefreshLayout()
		if not Holder then
			return
		end

		local IconStyle: boolean = MouseStyle.Value == "Icon"
		local ArrowStyle: boolean = KeyStyle.Value == "Arrow"
		local Spacebar: boolean = ShowSpacebar.Enabled

		for KeyName: string, v: any in Keys do
			v.Object.Visible = not ShowCpsOnly.Enabled and (KeyName ~= "Space" or Spacebar) and not (IconStyle and (KeyName == "LMB" or KeyName == "RMB"))
			v.Label.Visible = not ArrowStyle or KeyName == "LMB" or KeyName == "RMB" or KeyName == "Space"
			v.Icon.Visible = ArrowStyle and ArrowIcons[KeyName] ~= nil
			v.Icon.Image = ArrowIcons[KeyName] or ""
		end

		MouseIcons.Visible = IconStyle and not ShowCpsOnly.Enabled
		CpsDivider.Visible = not ShowCpsOnly.Enabled
		CpsLabel.Visible = ShowCpsOnly.Enabled
		CpsRight.Visible = not ShowCpsOnly.Enabled

		if ShowCpsOnly.Enabled then
			Holder.Size = UDim2.fromOffset(150, 40)
			CpsHolder.Position = UDim2.fromOffset(0, 0)
			CpsHolder.Size = UDim2.fromOffset(110, 20)
			CpsBackground.Position = UDim2.fromOffset(0, 0)
			CpsBackground.Size = UDim2.fromOffset(39 + GetFontBounds("CPS", 16 * UIPallet.DisplayScale, UIPallet.FontDisplay).X, 24)
			PlaceCps(CpsLeft, 22, 14, Enum.TextXAlignment.Right)
			PlaceCps(CpsLabel, 25, 14, Enum.TextXAlignment.Left)

			return
		end

		local KeysY: number = IconStyle and 8 or 4
		local MouseX: number = IconStyle and 122 or 0
		local MouseY: number = (IconStyle and KeysY - 12 or KeysY + 80) + (Spacebar and 28 or 0)
		local CpsWidth: number = IconStyle and 80 or 110
		Holder.Size = UDim2.fromOffset(108 + (IconStyle and 96 or 0), (IconStyle and 80 or 144) + (Spacebar and 28 or 0))
		PlaceKey(Keys.W, 38, KeysY - 4, 34, 34)
		PlaceKey(Keys.A, 0, KeysY + 38, 34, 34)
		PlaceKey(Keys.S, 38, KeysY + 38, 34, 34)
		PlaceKey(Keys.D, 76, KeysY + 38, 34, 34)
		PlaceKey(Keys.Space, 0, KeysY + 79, 110.5, 22)
		PlaceKey(Keys.LMB, MouseX, MouseY, 52.7, 32)
		PlaceKey(Keys.RMB, MouseX + 56.7, MouseY, 52.7, 32)
		MouseIcons.Position = UDim2.fromOffset(MouseX - 4, MouseY)
		CpsHolder.Position = UDim2.fromOffset(MouseX, MouseY + (IconStyle and 44 or 34))
		CpsHolder.Size = UDim2.fromOffset(CpsWidth, 20)
		CpsBackground.Position = UDim2.fromOffset(0, 4)
		CpsBackground.Size = UDim2.fromOffset(CpsWidth, 24)
		CpsDivider.Position = UDim2.fromOffset(CpsWidth / 2, 8)
		PlaceCps(CpsLeft, 10, 16, Enum.TextXAlignment.Left)
		PlaceCps(CpsRight, CpsWidth - 10, 16, Enum.TextXAlignment.Right)
	end

	local function Update()
		if vape.ThreadFix then
			setthreadidentity(8)
		end

		local LeftCount: number = CountClicks(LeftClicks)
		if LeftCount ~= ShownLeft then
			ShownLeft = LeftCount
			CpsLeft.Text = tostring(LeftCount)
		end

		local RightCount: number = CountClicks(RightClicks)
		if RightCount ~= ShownRight then
			ShownRight = RightCount
			CpsRight.Text = tostring(RightCount)
		end
	end

	local function InputChanged(Input: InputObject, Pressed: boolean)
		if vape.ThreadFix then
			setthreadidentity(8)
		end

		local Name: string? = Keybinds[Input.KeyCode]
		if Input.UserInputType == Enum.UserInputType.MouseButton1 then
			Name = "LMB"

			if Pressed then
				table.insert(LeftClicks, tick() + 1)
			end
		elseif Input.UserInputType == Enum.UserInputType.MouseButton2 then
			Name = "RMB"

			if Pressed then
				table.insert(RightClicks, tick() + 1)
			end
		end

		if Name and Keys[Name] then
			PressKey(Keys[Name], Pressed)
		end
	end

	Keystrokes = vape.Categories.Legit:CreateModule({
		Name = "Keystrokes",
		Category = "HUD",
		Function = function(Callback: boolean)
			if Callback then
				Keystrokes:Clean(UserInputService.InputBegan:Connect(function(Input: InputObject)
					InputChanged(Input, true)
				end))

				Keystrokes:Clean(UserInputService.InputEnded:Connect(function(Input: InputObject)
					InputChanged(Input, false)
				end))

				Keystrokes:Clean(RunService.RenderStepped:Connect(Update))
			else
				for _, v: any in Keys do
					PressKey(v, false)
				end
			end
		end,
		Size = UDim2.fromOffset(108, 172),
		Tooltip = "Shows when your movement keys or mouse buttons are pressed, as well as mouse clicks per second"
	})

	KeyStyle = Keystrokes:CreateDropdown({
		Name = "Key Style",
		List = {"Keyboard", "Arrow"},
		Function = function()
			RefreshLayout()
		end
	})
	MouseStyle = Keystrokes:CreateDropdown({
		Name = "Mouse Style",
		List = {"Button", "Icon"},
		Function = function()
			RefreshLayout()
		end
	})
	ShowSpacebar = Keystrokes:CreateToggle({
		Name = "Show Spacebar",
		Function = function()
			RefreshLayout()
		end,
		Default = true
	})
	ShowCpsOnly = Keystrokes:CreateToggle({
		Name = "Show CPS Only",
		Function = function()
			RefreshLayout()
		end
	})
	ColourMode = Keystrokes:CreateMultiDropdown({
		Name = "Colour Mode",
		List = {"Everything", "Key background", "Pressed key", "Text", "CPS box"},
		Default = {},
		Function = function()
			ApplyColours()
		end,
		Tooltip = "Parts that use your own colour. Everything colours every part without its own pick"
	})
	for _, v: {string} in {
		{"Everything", "Colour"},
		{"Key background", "Key background colour"},
		{"Pressed key", "Pressed key colour"},
		{"Text", "Text colour"},
		{"CPS box", "CPS box colour"}
	} do
		local Part: string = v[1]
		PartColours[Part] = Keystrokes:CreateColorSlider({
			Name = v[2],
			Function = function()
				ApplyColours()
			end,
			Visible = function()
				return ColourMode:Has(Part)
			end
		})
	end
	Holder = Keystrokes.Children
	for _, v: string in {"W", "A", "S", "D", "Space", "LMB", "RMB"} do
		local Name: string = v
		local Key: Frame = Instance.new("Frame")
		Key.BackgroundColor3 = ReleasedBackground
		Key.BackgroundTransparency = 0.294
		Key.BorderSizePixel = 0
		Key.Name = Name
		Key.Parent = Holder
		local Corner: UICorner = Instance.new("UICorner")
		Corner.CornerRadius = UDim.new(0, 5)
		Corner.Parent = Key
		local Shadow: UIShadow = Instance.new("UIShadow")
		Shadow.BlurRadius = UDim.new(0, 6)
		Shadow.Color = Color3.new()
		Shadow.Enabled = false
		Shadow.Offset = UDim2.new()
		Shadow.Spread = UDim2.new()
		Shadow.Transparency = 0.404
		Shadow.Parent = Key
		local Label: TextLabel = Instance.new("TextLabel")
		Label.BackgroundTransparency = 1
		Label.FontFace = UIPallet.FontBold
		Label.Name = "Label"
		Label.Size = UDim2.fromOffset(200, 20)
		Label.Text = Name == "Space" and "" or Name
		Label.TextColor3 = Color3.new(1, 1, 1)
		Label.TextSize = 14
		Label.Parent = Key
		local Icon: ImageLabel = Instance.new("ImageLabel")
		Icon.BackgroundTransparency = 1
		Icon.Name = "Icon"
		Icon.Size = UDim2.fromOffset(8.8, 8.8)
		Icon.Visible = false
		Icon.Parent = Key
		local Bar: Frame = Instance.new("Frame")
		Bar.AnchorPoint = Vector2.new(0.5, 0)
		Bar.BackgroundColor3 = Color3.new(1, 1, 1)
		Bar.BorderSizePixel = 0
		Bar.Name = "Bar"
		Bar.Position = UDim2.new(0.5, 0, 0, 4)
		Bar.Size = UDim2.fromOffset(60, 3)
		Bar.Visible = Name == "Space"
		Bar.Parent = Key
		Keys[Name] = {Object = Key, Label = Label, Icon = Icon, Bar = Bar, Shadow = Shadow, Pressed = false}
	end
	MouseIcons = Instance.new("Frame")
	MouseIcons.BackgroundTransparency = 1
	MouseIcons.Name = "MouseIcons"
	MouseIcons.Size = UDim2.fromOffset(96, 48)
	MouseIcons.Visible = false
	MouseIcons.Parent = Holder
	LeftMouseIcon = Instance.new("ImageLabel")
	LeftMouseIcon.BackgroundTransparency = 1
	LeftMouseIcon.Image = GetVapeAsset(`MeowClient/assets/new/key_lmb.png`)
	LeftMouseIcon.ImageColor3 = ReleasedBackground
	LeftMouseIcon.Name = "LMB"
	LeftMouseIcon.Size = UDim2.fromOffset(50.2, 48)
	LeftMouseIcon.Parent = MouseIcons
	RightMouseIcon = LeftMouseIcon:Clone()
	RightMouseIcon.Image = GetVapeAsset(`MeowClient/assets/new/key_rmb.png`)
	RightMouseIcon.Name = "RMB"
	RightMouseIcon.Position = UDim2.fromOffset(40, 0)
	RightMouseIcon.Parent = MouseIcons
	MiddleMouseIcon = Instance.new("ImageLabel")
	MiddleMouseIcon.BackgroundTransparency = 1
	MiddleMouseIcon.Image = GetVapeAsset(`MeowClient/assets/new/key_mmb.png`)
	MiddleMouseIcon.ImageColor3 = Color3.fromRGB(225, 225, 225)
	MiddleMouseIcon.Name = "MMB"
	MiddleMouseIcon.Position = UDim2.fromOffset(43, 14)
	MiddleMouseIcon.Size = UDim2.fromOffset(3.9, 13.8)
	MiddleMouseIcon.Parent = MouseIcons
	CpsHolder = Instance.new("Frame")
	CpsHolder.BackgroundTransparency = 1
	CpsHolder.Name = "CPS"
	CpsHolder.Size = UDim2.fromOffset(110, 20)
	CpsHolder.Parent = Holder
	CpsBackground = Instance.new("Frame")
	CpsBackground.BackgroundColor3 = ReleasedBackground
	CpsBackground.BackgroundTransparency = 0.294
	CpsBackground.BorderSizePixel = 0
	CpsBackground.Name = "Background"
	CpsBackground.ZIndex = 0
	CpsBackground.Parent = CpsHolder
	local CpsCorner: UICorner = Instance.new("UICorner")
	CpsCorner.CornerRadius = UDim.new(0, 5)
	CpsCorner.Parent = CpsBackground
	CpsDivider = Instance.new("Frame")
	CpsDivider.BackgroundColor3 = Color3.fromRGB(209, 209, 209)
	CpsDivider.BorderSizePixel = 0
	CpsDivider.Name = "Divider"
	CpsDivider.Size = UDim2.fromOffset(2, 18)
	CpsDivider.Parent = CpsHolder
	CpsLeft = AddLabel(CpsHolder, "Left", "0")
	CpsRight = AddLabel(CpsHolder, "Right", "0")
	CpsLabel = AddLabel(CpsHolder, "Label", "CPS")
	CpsLabel.Visible = false
	Keys.LMB.Mouse = LeftMouseIcon
	Keys.RMB.Mouse = RightMouseIcon
	RefreshLayout()
	ApplyColours()
end)


--@aether-file Legit/Memory.lua
run(function()
    local Memory
    local label

    local stats = game:GetService('Stats')
    local memoryStat = stats:FindFirstChild('PerformanceStats') and stats.PerformanceStats:FindFirstChild('Memory')
    local function usedMemory()
		if not memoryStat then return nil end
		local ok, value = pcall(function() return memoryStat:GetValue() end)
		return ok and tonumber(value) or nil
    end

    Memory = vape.Categories.Legit:CreateModule({
	Name = 'Memory',
	Category = 'Hud',
	Function = function(callback)
		if callback then
			repeat
				local megabytes = usedMemory()
				if megabytes then label.Text = math.floor(megabytes + 0.5) .. ' MB' end
				task.wait(0.5)
			until not Memory.Enabled
		end
	end,
	Size = UDim2.fromOffset(100, 41),
	Tooltip = 'Shows how much memory Roblox is using',
    })
    Memory:CreateFont({
	Name = 'Font',
	Blacklist = 'Gotham',
	Function = function(val)
		label.FontFace = val
	end,
    })
    Memory:CreateColorSlider({
	Name = 'Colour',
	DefaultValue = 0,
	DefaultOpacity = 0.5,
	Function = function(hue, sat, val, opacity)
		label.BackgroundColor3 = Color3.fromHSV(hue, sat, val)
		label.BackgroundTransparency = 1 - opacity
	end,
    })
    label = Instance.new('TextLabel')
    label.Size = UDim2.new(0, 100, 0, 41)
    label.BackgroundTransparency = 0.5
    label.TextSize = 15
    label.Font = Enum.Font.Gotham
    label.Text = '0 MB'
    label.TextColor3 = Color3.new(1, 1, 1)
    label.BackgroundColor3 = Color3.new()
    label.Parent = Memory.Children
    local corner = Instance.new('UICorner')
    corner.CornerRadius = UDim.new(0, 4)
    corner.Parent = label
end)


--@aether-file Legit/Ping.lua
run(function()
    local Ping
    local label

    local stats = game:GetService('Stats')
    local function dataPing()
		local network = stats:FindFirstChild('Network')
		local server = network and network:FindFirstChild('ServerStatsItem')
		local value = server and server:FindFirstChild('Data Ping')
		if not value then return nil end
		local ok, ping = pcall(function() return value:GetValue() end)
		return ok and tonumber(ping) or nil
    end

    Ping = vape.Categories.Legit:CreateModule({
	Name = 'Ping',
	Category = 'Hud',
	Function = function(callback)
		if callback then
			local samples = {}
			repeat
				local ping = dataPing()
				if not ping then ping = lplr:GetNetworkPing() * 1000 end
				if ping then
					table.insert(samples, ping)
					if #samples > 5 then table.remove(samples, 1) end
					local sorted = table.clone(samples)
					table.sort(sorted)
					local text = math.round(sorted[math.ceil(#sorted / 2)]) .. ' ms'
					if label.Text ~= text then
						label.Text = text
					end
				end
				task.wait(0.25)
			until not Ping.Enabled
		end
	end,
	Size = UDim2.fromOffset(100, 41),
	Tooltip = 'Shows your ping',
    })
    Ping:CreateFont({
	Name = 'Font',
	Blacklist = 'Gotham',
	Function = function(val)
		label.FontFace = val
	end,
    })
    Ping:CreateColorSlider({
	Name = 'Colour',
	DefaultValue = 0,
	DefaultOpacity = 0.5,
	Function = function(hue, sat, val, opacity)
		label.BackgroundColor3 = Color3.fromHSV(hue, sat, val)
		label.BackgroundTransparency = 1 - opacity
	end,
    })
    label = Instance.new('TextLabel')
    label.Size = UDim2.new(0, 100, 0, 41)
    label.BackgroundTransparency = 0.5
    label.TextSize = 15
    label.Font = Enum.Font.Gotham
    label.Text = '0 ms'
    label.TextColor3 = Color3.new(1, 1, 1)
    label.BackgroundColor3 = Color3.new()
    label.Parent = Ping.Children
    local corner = Instance.new('UICorner')
    corner.CornerRadius = UDim.new(0, 4)
    corner.Parent = label
end)


--@aether-file Legit/Speedmeter.lua
run(function()
    local Speedmeter
    local label

    Speedmeter = vape.Categories.Legit:CreateModule({
	Name = 'Speedmeter',
	Category = 'Hud',
	Function = function(callback)
		if callback then
			local times, steps = {}, {}
			local head, tail = 1, 0
			local travelled, last, shown = 0, nil, 0
			Speedmeter:Clean(runService.Heartbeat:Connect(function(dt)
				local now = os.clock()
				local position = entitylib.isAlive and entitylib.character.RootPart.Position or nil
				local step = 0
				if position and last then
					step = Vector3.new(position.X - last.X, 0, position.Z - last.Z).Magnitude
					if step > math.max(dt, 1 / 240) * 400 then
						table.clear(times)
						table.clear(steps)
						head, tail, travelled, step = 1, 0, 0, 0
					end
				end
				last = position

				tail += 1
				times[tail], steps[tail] = now, step
				if tail > head then travelled += step end
				while head < tail and now - times[head] > 0.5 do
					times[head], steps[head] = nil, nil
					head += 1
					travelled -= steps[head]
				end

				if now - shown >= 0.1 then
					shown = now
					local span = now - times[head]
					local speed = (position and span > 0.05) and math.max(travelled, 0) / span or 0
					label.Text = (speed < 0.05 and '0' or string.format('%.1f', speed))..' sps'
				end
			end))
		end
	end,
	Size = UDim2.fromOffset(100, 41),
	Tooltip = 'Shows how fast you are moving',
    })
    Speedmeter:CreateFont({
	Name = 'Font',
	Blacklist = 'Gotham',
	Function = function(val)
		label.FontFace = val
	end,
    })
    Speedmeter:CreateColorSlider({
	Name = 'Colour',
	DefaultValue = 0,
	DefaultOpacity = 0.5,
	Function = function(hue, sat, val, opacity)
		label.BackgroundColor3 = Color3.fromHSV(hue, sat, val)
		label.BackgroundTransparency = 1 - opacity
	end,
    })
    label = Instance.new('TextLabel')
    label.Size = UDim2.fromScale(1, 1)
    label.BackgroundTransparency = 0.5
    label.TextSize = 15
    label.Font = Enum.Font.Gotham
    label.Text = '0 sps'
    label.TextColor3 = Color3.new(1, 1, 1)
    label.BackgroundColor3 = Color3.new()
    label.Parent = Speedmeter.Children
    local corner = Instance.new('UICorner')
    corner.CornerRadius = UDim.new(0, 4)
    corner.Parent = label
end)


--@aether-file Legit/FPSUnlocker.lua
run(function()
    local FPSUnlocker, Cap
    FPSUnlocker = vape.Categories.Legit:CreateModule({
        Name = 'FPSUnlocker',
        Function = function(enabled)
            if typeof(setfpscap) ~= 'function' then
                if enabled then
                    notif('FPSUnlocker', 'Your executor does not support setfpscap.', 5, 'warning')
                    task.defer(function() if FPSUnlocker.Enabled then FPSUnlocker:Toggle() end end)
                end
                return
            end
            local ok = pcall(setfpscap, enabled and Cap.Value or 60)
            if not ok and enabled then
                notif('FPSUnlocker', 'The executor rejected setfpscap.', 5, 'warning')
                task.defer(function() if FPSUnlocker.Enabled then FPSUnlocker:Toggle() end end)
            end
        end,
        Tooltip = 'Changes your framerate cap'
    })
    Cap = FPSUnlocker:CreateSlider({
        Name = 'FPS cap',
        Min = 60,
        Max = 1000,
        Default = 240,
        Function = function(value)
            if FPSUnlocker.Enabled and typeof(setfpscap) == 'function' then pcall(setfpscap, value) end
        end
    })
end)




--@aether-file Blatant/DeathSpawn.lua
run(function()
	local DeathSpawn
	local Delay
	local generation = 0
	local deathConnection
	local characterConnection
	local groundConnection

	local lastPosition
	local lastRotation

	local function disconnect(connection)
		if connection then
			connection:Disconnect()
		end
	end

	local function clearConnections()
		disconnect(deathConnection)
		disconnect(characterConnection)
		disconnect(groundConnection)

		deathConnection = nil
		characterConnection = nil
		groundConnection = nil
	end

	local function hookCharacter(character, myGeneration)
		if myGeneration ~= generation or not DeathSpawn.Enabled then return end

		local humanoid = character:FindFirstChildOfClass('Humanoid')
			or character:WaitForChild('Humanoid', 5)
		local root = character:FindFirstChild('HumanoidRootPart')
			or character:WaitForChild('HumanoidRootPart', 5)

		if not humanoid or not root then return end

		disconnect(deathConnection)
		disconnect(groundConnection)

		groundConnection = game:GetService('RunService').Heartbeat:Connect(function()
			if myGeneration ~= generation or not DeathSpawn.Enabled then return end

			if humanoid.FloorMaterial ~= Enum.Material.Air then
				lastPosition = root.Position
				lastRotation = root.CFrame.Rotation
			end
		end)

		DeathSpawn:Clean(groundConnection)

		deathConnection = humanoid.Died:Connect(function()
			if myGeneration ~= generation or not DeathSpawn.Enabled then return end
			if not lastPosition then return end
			local savedPosition, savedRotation = lastPosition, lastRotation

			disconnect(characterConnection)
			local function apply(newCharacter)
				if myGeneration ~= generation or not DeathSpawn.Enabled then return end
				if lplr.Character ~= newCharacter then return end

				task.delay(Delay.Value, function()
					if myGeneration ~= generation or not DeathSpawn.Enabled then return end
					if lplr.Character ~= newCharacter then return end
					local newRoot = newCharacter:WaitForChild('HumanoidRootPart', 8)
					local newHumanoid = newCharacter:WaitForChild('Humanoid', 8)
					if not newRoot or not newHumanoid or newHumanoid.Health <= 0 then return end

					local target = CFrame.new(savedPosition) * (savedRotation or CFrame.new())
					task.spawn(function()
						for _ = 1, 8 do
							if myGeneration ~= generation or not DeathSpawn.Enabled then return end
							if lplr.Character ~= newCharacter or not newRoot.Parent then return end
							newRoot.CFrame = target
							newRoot.AssemblyLinearVelocity = Vector3.zero
							newRoot.AssemblyAngularVelocity = Vector3.zero
							task.wait(0.1)
						end
					end)
				end)
			end

			if lplr.Character then apply(lplr.Character) end
			characterConnection = lplr.CharacterAdded:Connect(apply)
			DeathSpawn:Clean(characterConnection)
		end)

		DeathSpawn:Clean(deathConnection)
	end

	DeathSpawn = vape.Categories.Blatant:CreateModule({
		Name = 'DeathSpawn',
		Function = function(callback)
			generation += 1
			local myGeneration = generation

			clearConnections()

			if not callback then return end

			lastPosition = nil
			lastRotation = nil

			if lplr.Character then
				hookCharacter(lplr.Character, myGeneration)
			end

			local connection = lplr.CharacterAdded:Connect(function(character)
				hookCharacter(character, myGeneration)
			end)

			DeathSpawn:Clean(connection)
		end,
		Tooltip = 'Respawns you at your last spot on the ground'
	})

	Delay = DeathSpawn:CreateSlider({
		Name = 'Respawn Delay',
		Min = 0,
		Max = 5,
		Default = 0.5,
		Decimal = 10,
		Suffix = 'seconds',
		Tooltip = 'How long to wait after respawning before teleporting'
	})
end)

--@aether-file Blatant/FastClimb.lua
run(function()
	local FastClimb
	local restingWalkSpeed, written

	local CLIMB_TO_WALK = 0.7
	local climbingNow, stateConnection = false, nil

	local function watchState(character)
		if stateConnection then stateConnection:Disconnect() stateConnection = nil end
		climbingNow = false
		local humanoid = character and character:FindFirstChildOfClass('Humanoid')
		if not humanoid then return end
		climbingNow = humanoid:GetState() == Enum.HumanoidStateType.Climbing
		stateConnection = humanoid.StateChanged:Connect(function(_, new)
			climbingNow = new == Enum.HumanoidStateType.Climbing
		end)
	end

	local function apply()
		if not climbingNow and not restingWalkSpeed then return end
		local character = lplr.Character
		local humanoid = character and character:FindFirstChildOfClass('Humanoid')
		if not humanoid or humanoid.Health <= 0 then return end

		local climbing = FastClimb.Enabled and humanoid:GetState() == Enum.HumanoidStateType.Climbing
		if climbing then
			if not restingWalkSpeed or (written and math.abs(humanoid.WalkSpeed - written) > 0.05) then
				restingWalkSpeed = humanoid.WalkSpeed
			end
			local want = math.clamp(FastClimb.ClimbSpeed.Value, 1, 100)
			local target = math.clamp(want / CLIMB_TO_WALK, 1, 512)
			if math.abs(humanoid.WalkSpeed - target) > 0.05 then
				humanoid.WalkSpeed = target
			end
			written = target
		elseif restingWalkSpeed then
			local restore = restingWalkSpeed
			restingWalkSpeed, written = nil, nil
			pcall(function()
				humanoid.WalkSpeed = restore
			end)
		end
	end

	FastClimb = vape.Categories.Blatant:CreateModule({
		Name = 'FastClimb',
		Function = function(callback)
			if callback then
				watchState(lplr.Character)
				FastClimb:Clean(runService.PreSimulation:Connect(apply))
				FastClimb:Clean(lplr.CharacterAdded:Connect(function(character)
					restingWalkSpeed, written = nil, nil
					character:WaitForChild('Humanoid', 10)
					if FastClimb.Enabled then watchState(character) end
				end))
				FastClimb:Clean(function()
					if stateConnection then stateConnection:Disconnect() stateConnection = nil end
					climbingNow = false
				end)
				apply()
			else
				local character = lplr.Character
				local humanoid = character and character:FindFirstChildOfClass('Humanoid')
				if humanoid and restingWalkSpeed then
					local restore = restingWalkSpeed
					restingWalkSpeed, written = nil, nil
					pcall(function()
						humanoid.WalkSpeed = restore
					end)
				else
					restingWalkSpeed, written = nil, nil
				end
			end
		end,
		Tooltip = 'Climbs faster'
	})

	FastClimb.ClimbSpeed = FastClimb:CreateSlider({
		Name = 'Climb Speed',
		Min = 1,
		Max = 100,
		Default = 32,
		Suffix = 'studs/s',
		Tooltip = 'How fast you climb',
		Function = function()
			apply()
		end
	})
end)


--@aether-file Blatant/Fly.lua
run(function()
	local Entity = entitylib
	local LocalPlayer = lplr
	local Camera = gameCamera
	local RunService = runService
	local UserInputService = inputService
	local FrictionTable = frictionTable
	local UpdateVelocity = updateVelocity
	local CalculateMoveVector = calculateMoveVector
	local Options = {TPTiming = tick()}
	local Mode
	local FloatMode
	local State
	local MoveMethod
	local Keys
	local VerticalValue
	local BounceLength
	local BounceDelay
	local FloatTPGround
	local FloatTPAir
	local CustomProperties
	local WallCheck
	local PlatformStanding
	local Platform, YLevel, OldYLevel
	local W, S, A, D, Up, Down = 0, 0, 0, 0, 0, 0
	local RayCheck: RaycastParams = RaycastParams.new()
	RayCheck.RespectCanCollide = true
	Options.rayCheck = RayCheck

	local Functions
	Functions = {
		Velocity = function()
			Entity.character.RootPart.AssemblyLinearVelocity = (Entity.character.RootPart.AssemblyLinearVelocity * Vector3.new(1, 0, 1)) + Vector3.new(0, 2.25 + ((Up + Down) * VerticalValue.Value), 0)
		end,
		Impulse = function(MethodOptions, MoveDirection: Vector3)
			local Root: BasePart = Entity.character.RootPart
			local Difference: Vector3 = (Vector3.new(0, 2.25 + ((Up + Down) * VerticalValue.Value), 0) - Root.AssemblyLinearVelocity) * Vector3.new(0, 1, 0)
			if Difference.Magnitude > 2 then
				Root:ApplyImpulse(Difference * Root.AssemblyMass)
			end
		end,
		CFrame = function(Delta: number)
			local Root: BasePart = Entity.character.RootPart
			if not YLevel then
				YLevel = Root.Position.Y
			end
			YLevel = YLevel + ((Up + Down) * VerticalValue.Value * Delta)
			if WallCheck.Enabled then
				RayCheck.FilterDescendantsInstances = {LocalPlayer.Character, Camera}
				RayCheck.CollisionGroup = Root.CollisionGroup
				local Ray: RaycastResult? = workspace:Raycast(Root.Position, Vector3.new(0, YLevel - Root.Position.Y, 0), RayCheck)
				if Ray then
					YLevel = Ray.Position.Y + Entity.character.HipHeight
				end
			end
			Root.AssemblyLinearVelocity *= Vector3.new(1, 0, 1)
			Root.CFrame += Vector3.new(0, YLevel - Root.Position.Y, 0)
		end,
		Bounce = function()
			Functions.Velocity()
			Entity.character.RootPart.AssemblyLinearVelocity += Vector3.new(0, ((tick() % BounceDelay.Value) / BounceDelay.Value > 0.5 and 1 or -1) * BounceLength.Value, 0)
		end,
		Floor = function()
			Platform.CFrame = Down ~= 0 and CFrame.identity or Entity.character.RootPart.CFrame + Vector3.new(0, -(Entity.character.HipHeight + 0.5), 0)
		end,
		TP = function(Delta: number)
			Functions.CFrame(Delta)
			if tick() % (FloatTPAir.Value + FloatTPGround.Value) > FloatTPAir.Value then
				OldYLevel = OldYLevel or YLevel
				RayCheck.FilterDescendantsInstances = {LocalPlayer.Character, Camera}
				RayCheck.CollisionGroup = Entity.character.RootPart.CollisionGroup
				local Ray: RaycastResult? = workspace:Raycast(Entity.character.RootPart.Position, Vector3.new(0, -1000, 0), RayCheck)
				if Ray then
					YLevel = Ray.Position.Y + Entity.character.HipHeight
				end
			else
				if OldYLevel then
					YLevel = OldYLevel
					OldYLevel = nil
				end
			end
		end,
		Jump = function(Delta: number)
			local Root: BasePart = Entity.character.RootPart
			if not YLevel then
				YLevel = Root.Position.Y
			end
			YLevel = YLevel + ((Up + Down) * VerticalValue.Value * Delta)
			if Root.Position.Y < YLevel then
				Entity.character.Humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
			end
		end
	}

	Fly = vape.Categories.Blatant:CreateModule({
		Name = "Fly",
		Function = function(Callback: boolean)
			if Platform then
				Platform.Parent = Callback and Camera or nil
			end

			FrictionTable.Fly = Callback and CustomProperties.Enabled or nil
			UpdateVelocity()
			if Callback then
				Fly:Clean(RunService.PreSimulation:Connect(function(Delta: number)
					if Entity.isAlive then
						if PlatformStanding.Enabled then
							Entity.character.Humanoid.PlatformStand = true
							Entity.character.RootPart.RotVelocity = Vector3.zero
							Entity.character.RootPart.CFrame = CFrame.lookAlong(Entity.character.RootPart.CFrame.Position, Camera.CFrame.LookVector)
						end

						if State.Value ~= "None" then
							Entity.character.Humanoid:ChangeState(Enum.HumanoidStateType[State.Value])
						end

						SpeedMethods[Mode.Value](Options, TargetStrafeVector or MoveMethod.Value == "Direct" and CalculateMoveVector(Vector3.new(A + D, 0, W + S)) or Entity.character.Humanoid.MoveDirection, Delta)
						Functions[FloatMode.Value](Delta)
					else
						YLevel = nil
						OldYLevel = nil
					end
				end))

				W, S, A, D = UserInputService:IsKeyDown(Enum.KeyCode.W) and -1 or 0, UserInputService:IsKeyDown(Enum.KeyCode.S) and 1 or 0, UserInputService:IsKeyDown(Enum.KeyCode.A) and -1 or 0, UserInputService:IsKeyDown(Enum.KeyCode.D) and 1 or 0
				Up, Down = 0, 0
				for _, v: string in {"InputBegan", "InputEnded"} do
					Fly:Clean(UserInputService[v]:Connect(function(Input: InputObject)
						if not UserInputService:GetFocusedTextBox() then
							local Divided: {string} = Keys.Value:split("/")
							if Input.KeyCode == Enum.KeyCode.W then
								W = v == "InputBegan" and -1 or 0
							elseif Input.KeyCode == Enum.KeyCode.S then
								S = v == "InputBegan" and 1 or 0
							elseif Input.KeyCode == Enum.KeyCode.A then
								A = v == "InputBegan" and -1 or 0
							elseif Input.KeyCode == Enum.KeyCode.D then
								D = v == "InputBegan" and 1 or 0
							elseif Input.KeyCode == Enum.KeyCode[Divided[1]] then
								Up = v == "InputBegan" and 1 or 0
							elseif Input.KeyCode == Enum.KeyCode[Divided[2]] then
								Down = v == "InputBegan" and -1 or 0
							end
						end
					end))
				end

				if UserInputService.TouchEnabled then
					pcall(function()
						local JumpButton: ImageButton = LocalPlayer.PlayerGui.TouchGui.TouchControlFrame.JumpButton
						Fly:Clean(JumpButton:GetPropertyChangedSignal("ImageRectOffset"):Connect(function()
							Up = JumpButton.ImageRectOffset.X == 146 and 1 or 0
						end))
					end)
				end
			else
				YLevel, OldYLevel = nil, nil
				if Entity.isAlive then
					if PlatformStanding.Enabled then
						Entity.character.Humanoid.PlatformStand = false
					end

					if Options.WalkSpeed then
						Entity.character.Humanoid.WalkSpeed = Options.WalkSpeed
					end
				end

				Options.WalkSpeed = nil
			end
		end,
		ExtraText = function()
			return Mode.Value
		end,
		Tooltip = "Lets you fly"
	})

	Mode = Fly:CreateDropdown({
		Name = "Speed Mode",
		List = SpeedMethodList,
		Function = function(Val: string)
			WallCheck.Object.Visible = FloatMode.Value == "CFrame" or FloatMode.Value == "TP" or Val == "CFrame" or Val == "TP"
			Options.TPFrequency.Object.Visible = Val == "TP"
			Options.PulseLength.Object.Visible = Val == "Pulse"
			Options.PulseDelay.Object.Visible = Val == "Pulse"
			if Fly.Enabled then
				Fly:Toggle()
				Fly:Toggle()
			end
		end,
		Tooltip = "Velocity - smooth physics movement\nImpulse - like Velocity, using forces\nCFrame - moves your character directly\nTP - teleports in steps\nPulse - bursts of speed\nWalkSpeed - classic speed, detected in most games"
	})
	FloatMode = Fly:CreateDropdown({
		Name = "Float Mode",
		List = {"Velocity", "Impulse", "CFrame", "Bounce", "Floor", "Jump", "TP"},
		Function = function(Val: string)
			WallCheck.Object.Visible = Mode.Value == "CFrame" or Mode.Value == "TP" or Val == "CFrame" or Val == "TP"
			BounceLength.Object.Visible = Val == "Bounce"
			BounceDelay.Object.Visible = Val == "Bounce"
			VerticalValue.Object.Visible = Val ~= "Floor"
			FloatTPGround.Object.Visible = Val == "TP"
			FloatTPAir.Object.Visible = Val == "TP"

			if Platform then
				Platform:Destroy()
				Platform = nil
			end

			if Val == "Floor" then
				Platform = Instance.new("Part")
				Platform.CanQuery = false
				Platform.Anchored = true
				Platform.Size = Vector3.one
				Platform.Transparency = 1
				Platform.Parent = Fly.Enabled and Camera or nil
			end
		end,
		Tooltip = "Velocity - smooth physics movement\nImpulse - like Velocity, using forces\nCFrame - moves your character directly\nTP - teleports you down in steps\nFloor - puts a part under you\nJump - jumps when you drop below a height\nBounce - bounces you up and down"
	})
	local States: {string} = {"None"}
	for _, v: EnumItem in Enum.HumanoidStateType:GetEnumItems() do
		if v.Name ~= "Dead" and v.Name ~= "None" then
			table.insert(States, v.Name)
		end
	end
	State = Fly:CreateDropdown({
		Name = "Humanoid State",
		List = States
	})
	MoveMethod = Fly:CreateDropdown({
		Name = "Move Mode",
		List = {"MoveDirection", "Direct"},
		Tooltip = "MoveDirection - Uses the games input vector for movement\nDirect - Directly calculate our own input vector"
	})
	Keys = Fly:CreateDropdown({
		Name = "Keys",
		List = {"Space/LeftControl", "Space/LeftShift", "E/Q", "Space/Q", "ButtonA/ButtonL2"},
		Tooltip = "The key combination for going up & down"
	})
	Options.Value = Fly:CreateSlider({
		Name = "Speed",
		Min = 1,
		Max = 150,
		Default = 50,
		Suffix = function(Val: number)
			return Val == 1 and "stud" or "studs"
		end
	})
	VerticalValue = Fly:CreateSlider({
		Name = "Vertical Speed",
		Min = 1,
		Max = 150,
		Default = 50,
		Suffix = function(Val: number)
			return Val == 1 and "stud" or "studs"
		end
	})
	Options.TPFrequency = Fly:CreateSlider({
		Name = "TP Frequency",
		Min = 0,
		Max = 1,
		Decimal = 100,
		Darker = true,
		Visible = false,
		Suffix = function(Val: number)
			return Val == 1 and "second" or "seconds"
		end
	})
	Options.PulseLength = Fly:CreateSlider({
		Name = "Pulse Length",
		Min = 0,
		Max = 1,
		Decimal = 100,
		Darker = true,
		Visible = false,
		Suffix = function(Val: number)
			return Val == 1 and "second" or "seconds"
		end
	})
	Options.PulseDelay = Fly:CreateSlider({
		Name = "Pulse Delay",
		Min = 0,
		Max = 1,
		Decimal = 100,
		Darker = true,
		Visible = false,
		Suffix = function(Val: number)
			return Val == 1 and "second" or "seconds"
		end
	})
	BounceLength = Fly:CreateSlider({
		Name = "Bounce Length",
		Min = 0,
		Max = 30,
		Darker = true,
		Visible = false,
		Suffix = function(Val: number)
			return Val == 1 and "stud" or "studs"
		end
	})
	BounceDelay = Fly:CreateSlider({
		Name = "Bounce Delay",
		Min = 0,
		Max = 1,
		Decimal = 100,
		Darker = true,
		Visible = false,
		Suffix = function(Val: number)
			return Val == 1 and "second" or "seconds"
		end
	})
	FloatTPGround = Fly:CreateSlider({
		Name = "Ground",
		Min = 0,
		Max = 1,
		Decimal = 10,
		Default = 0.1,
		Darker = true,
		Visible = false,
		Suffix = function(Val: number)
			return Val == 1 and "second" or "seconds"
		end
	})
	FloatTPAir = Fly:CreateSlider({
		Name = "Air",
		Min = 0,
		Max = 5,
		Decimal = 10,
		Default = 2,
		Darker = true,
		Visible = false,
		Suffix = function(Val: number)
			return Val == 1 and "second" or "seconds"
		end
	})
	WallCheck = Fly:CreateToggle({
		Name = "Wall Check",
		Default = true,
		Darker = true,
		Visible = false
	})
	Options.WallCheck = WallCheck
	PlatformStanding = Fly:CreateToggle({
		Name = "PlatformStand",
		Function = function(Callback: boolean)
			if Fly.Enabled then
				Entity.character.Humanoid.PlatformStand = Callback
			end
		end,
		Tooltip = "Forces the character to look infront of the camera"
	})
	CustomProperties = Fly:CreateToggle({
		Name = "Custom Properties",
		Function = function()
			if Fly.Enabled then
				Fly:Toggle()
				Fly:Toggle()
			end
		end,
		Default = true
	})
end)


--@aether-file Render/HitboxESP.lua
run(function()
	local HitboxESP
	local Color
	local Transparency
	local Walls
	local Targets
	local Reference = {}
	local Folder = Instance.new('Folder')
	Folder.Name = 'AetherHitboxESP'
	Folder.Parent = vape.gui

	local function isValid(ent)
		if not (ent.Character and ent.Character.Parent) then return false end
		if ent.Player and ent.Player == lplr then return false end
		if Targets then
			if ent.Player and not Targets.Players.Enabled then return false end
			if ent.NPC and not Targets.NPCs.Enabled then return false end
		end
		return true
	end

	local function remove(ent)
		local refs = Reference[ent]
		if not refs then
			return
		end
		for _, adornment in refs do
			adornment:Destroy()
		end
		Reference[ent] = nil
	end

	local function add(ent)
		if not isValid(ent) then
			return
		end
		remove(ent)

		local refs = {}
		local color = entitylib.getEntityColor(ent) or Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
		for _, part in ent.Character:GetDescendants() do
			if part:IsA('BasePart') and part.Transparency < 1 and part.Name ~= 'HumanoidRootPart' then
				local box = Instance.new('BoxHandleAdornment')
				box.Name = 'Hitbox'
				box.Adornee = part
				box.Size = part.Size
				box.CFrame = CFrame.identity
				box.AlwaysOnTop = Walls.Enabled
				box.ZIndex = 0
				box.Color3 = color
				box.Transparency = Transparency.Value
				box.Parent = Folder
				table.insert(refs, box)
			end
		end
		Reference[ent] = refs
	end

	HitboxESP = vape.Categories.Render:CreateModule({
		Name = 'HitboxESP',
		Function = function(callback)
			if callback then
				HitboxESP:Clean(entitylib.Events.EntityAdded:Connect(function(ent)
					add(ent)
				end))
				HitboxESP:Clean(entitylib.Events.EntityRemoved:Connect(function(ent)
					remove(ent)
				end))
				HitboxESP:Clean(vape.Categories.Friends.ColorUpdate.Event:Connect(function()
					for ent, refs in Reference do
						local color = entitylib.getEntityColor(ent) or Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
						for _, box in refs do
							box.Color3 = color
						end
					end
				end))
				for _, ent in entitylib.List do
					add(ent)
				end
			else
				for ent in Reference do
					remove(ent)
				end
			end
		end,
		Tooltip = 'Shows player hitboxes'
	})

	Targets = HitboxESP:CreateTargets({
		Players = true,
		NPCs = true,
		Function = function()
			if not HitboxESP.Enabled then return end
			for ent in Reference do
				if not isValid(ent) then remove(ent) end
			end
			for _, ent in entitylib.List do
				add(ent)
			end
		end
	})

	Color = HitboxESP:CreateColorSlider({
		Name = 'Colour',
		Function = function(hue, sat, val)
			for ent, refs in Reference do
				local color = entitylib.getEntityColor(ent) or Color3.fromHSV(hue, sat, val)
				for _, box in refs do
					box.Color3 = color
				end
			end
		end
	})

	Transparency = HitboxESP:CreateSlider({
		Name = 'Transparency',
		Min = 0,
		Max = 1,
		Default = 0.65,
		Decimal = 10,
		Function = function(value)
			for _, refs in Reference do
				for _, box in refs do
					box.Transparency = value
				end
			end
		end
	})

	Walls = HitboxESP:CreateToggle({
		Name = 'Render Walls',
		Default = true,
		Function = function(callback)
			for _, refs in Reference do
				for _, box in refs do
					box.AlwaysOnTop = callback
				end
			end
		end
	})
end)


--@aether-file Overlays/Overlay.lua
run(function()
	local Overlay
	local O = {}
	local state = {
		frames = {},
		samples = {},
		history = {},
		status = 'GOOD',
		lowSince = nil,
		awaitRecovery = nil,
		cooldownUntil = 0,
		lastEvent = nil,
		events = {},
		transitions = {},
		enabled = {},
		lastScan = 0,
		auto = {Active = false, RecoverSince = nil, Disabled = {}, StartedAt = 0},
		performanceMode = false,
		errors = {},
		startedAt = os.clock(),
		lastNotifyAt = 0,
	}
	local hud, titleLabel, bodyLabel, graphFrame, graphBars = nil, nil, nil, nil, {}
	local ui = {}
	local rafConn, scanLoop = nil, nil
	local nextSampleAt = 0

	local ACCENT = Color3.fromRGB(190, 115, 255)
	local BAD = Color3.fromRGB(250, 80, 80)
	local WARN = Color3.fromRGB(236, 160, 43)
	local GOOD = Color3.fromRGB(99, 220, 130)

	local function toHex(color)
		return string.format('#%02x%02x%02x', math.floor(color.R * 255 + 0.5), math.floor(color.G * 255 + 0.5), math.floor(color.B * 255 + 0.5))
	end

	local function textList(option)
		if not option then return {} end
		return option.ListEnabled or option.Value or {}
	end

	local function modules()
		local list = {}
		for _, module in pairs(vape.Modules or {}) do table.insert(list, module) end
		for _, panel in ipairs({vape.Legit, vape.Kits}) do
			if panel and panel.Modules then
				for _, module in pairs(panel.Modules) do table.insert(list, module) end
			end
		end
		return list
	end

	local function moduleConnections(module)
		local count = 0
		for _, connection in ipairs(module.Connections or {}) do
			if typeof(connection) == 'RBXScriptConnection' then
				count += 1
			end
		end
		return count
	end

	local function entityCount()
		local library = vape.Libraries and vape.Libraries.entity
		return library and library.List and #library.List or 0
	end

	local function currentPing()
		local ok, value = pcall(function() return lplr:GetNetworkPing() end)
		local ping = ok and tonumber(value)
		if ping and ping > 0 then
			return math.floor(ping * 1000 + 0.5)
		end
		return nil
	end

	local function currentStore()
		local ok, store = pcall(function() return getgenv and getgenv().store end)
		return ok and type(store) == 'table' and store or nil
	end

	local function currentKit()
		local store = currentStore()
		local kit = store and (store.equippedKit or store.kit) or nil
		if not kit or kit == '' or kit == 'none' then
			kit = lplr:GetAttribute('PlayingAsKit') or lplr:GetAttribute('PlayingAsKits')
		end
		return kit and tostring(kit) ~= '' and tostring(kit) or nil
	end

	local function gameActivity()
		local character = lplr and lplr.Character
		local humanoid = character and character:FindFirstChildOfClass('Humanoid')
		local root = character and (character.PrimaryPart or character:FindFirstChild('HumanoidRootPart'))
		if not root then return 'no character' end
		local activity = humanoid and humanoid.MoveDirection.Magnitude > 0.05 and 'moving' or 'standing'
		if humanoid and humanoid.FloorMaterial == Enum.Material.Air then
			activity = activity..', airborne'
		end
		return activity
	end

	local profiler = vape.Libraries and vape.Libraries.profiler
	local statsService = cloneref(game:GetService('Stats'))
	local contentProvider = cloneref(game:GetService('ContentProvider'))
	local ENGINE_STATS = {
		{'Heartbeat', 'HeartbeatTimeMs'}, {'Physics', 'PhysicsStepTimeMs'},
		{'RenderCPU', 'RenderCPUFrameTime'}, {'RenderGPU', 'RenderGPUFrameTime'},
		{'Instances', 'InstanceCount'}, {'Primitives', 'PrimitivesCount'},
		{'Moving', 'MovingPrimitivesCount'}, {'Contacts', 'ContactsCount'},
		{'Recv', 'DataReceiveKbps'}, {'Send', 'DataSendKbps'},
	}
	local readableStats
	local function readStat(object, key)
		return object[key]
	end

	local function readEngine()
		local out = {}
		if not readableStats then
			readableStats = {}
			for _, entry in ENGINE_STATS do
				local ok, value = pcall(readStat, statsService, entry[2])
				if ok and tonumber(value) then table.insert(readableStats, entry) end
			end
		end
		for _, entry in readableStats do
			local ok, value = pcall(readStat, statsService, entry[2])
			value = ok and tonumber(value) or nil
			if value and (entry[1] == 'RenderCPU' or entry[1] == 'RenderGPU') and value < 1 then value *= 1000 end
			out[entry[1]] = value
		end
		local ok, memory = pcall(function() return statsService:GetTotalMemoryUsageMb() end)
		if ok then out.Memory = tonumber(memory) end
		local queueOk, queue = pcall(function() return contentProvider.RequestQueueSize end)
		if queueOk then out.Assets = tonumber(queue) end
		return out
	end

	local activity
	local activityConnections = {}
	local function freshActivity()
		return {Adds = 0, Removes = 0, GuiAdds = 0, Classes = {}, Dealt = 0, Taken = 0, Kills = 0, Deaths = 0,
			Placed = 0, Broken = 0, Beds = 0, Respawned = false}
	end
	activity = freshActivity()

	local function takeActivity()
		local out = activity
		activity = freshActivity()
		return out
	end

	local function track(signal, callback)
		local ok, connection = pcall(function() return signal:Connect(callback) end)
		if ok and connection then table.insert(activityConnections, connection) end
	end

	local function startActivity()
		activity = freshActivity()
		track(workspace.DescendantAdded, function(object)
			activity.Adds += 1
			local class = object.ClassName
			activity.Classes[class] = (activity.Classes[class] or 0) + 1
		end)
		track(workspace.DescendantRemoving, function() activity.Removes += 1 end)
		local playerGui = lplr:FindFirstChildOfClass('PlayerGui')
		if playerGui then
			track(playerGui.DescendantAdded, function() activity.GuiAdds += 1 end)
		end
		track(lplr.CharacterAdded, function() activity.Respawned = true end)
		local events = getgenv and getgenv().vapeEvents
		local function event(name)
			local value = type(events) == 'table' and rawget(events, name)
			return typeof(value) == 'Instance' and value:IsA('BindableEvent') and value.Event or nil
		end
		local damage = event('EntityDamageEvent')
		if damage then
			track(damage, function(data)
				local character = lplr.Character
				if type(data) ~= 'table' or not character then return end
				if data.fromEntity == character then activity.Dealt += 1 end
				if data.entityInstance == character then activity.Taken += 1 end
			end)
		end
		local death = event('EntityDeathEvent')
		if death then
			track(death, function(data)
				local character = lplr.Character
				if type(data) ~= 'table' or not character then return end
				if data.fromEntity == character and data.entityInstance ~= character then activity.Kills += 1 end
				if data.entityInstance == character then activity.Deaths += 1 end
			end)
		end
		local placed = event('PlaceBlockEvent')
		if placed then
			track(placed, function(data)
				if type(data) == 'table' and data.player == lplr then activity.Placed += 1 end
			end)
		end
		local broken = event('BreakBlockEvent')
		if broken then
			track(broken, function(data)
				if type(data) == 'table' and data.player == lplr then activity.Broken += 1 end
			end)
		end
		local beds = event('BedwarsBedBreak')
		if beds then track(beds, function() activity.Beds += 1 end) end
	end

	local function stopActivity()
		for _, connection in activityConnections do
			pcall(function() connection:Disconnect() end)
		end
		table.clear(activityConnections)
	end

	local function playerSnapshot()
		local snap = {Nearby = 0}
		local character = lplr.Character
		local humanoid = character and character:FindFirstChildOfClass('Humanoid')
		local root = character and (character.PrimaryPart or character:FindFirstChild('HumanoidRootPart'))
		if root then
			local velocity = root.AssemblyLinearVelocity
			snap.Speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
			snap.Vertical = velocity.Y
			for _, player in playersService:GetPlayers() do
				if player ~= lplr then
					local other = player.Character
					local otherRoot = other and other.PrimaryPart
					if otherRoot and (otherRoot.Position - root.Position).Magnitude <= 30 then
						snap.Nearby += 1
					end
				end
			end
		end
		if humanoid then
			snap.Health = humanoid.Health
			snap.Airborne = humanoid.FloorMaterial == Enum.Material.Air
			snap.Moving = humanoid.MoveDirection.Magnitude > 0.05
			snap.State = humanoid:GetState().Name
		end
		local store = currentStore()
		local held = store and store.hand and store.hand.tool
		if typeof(held) == 'Instance' then
			snap.Tool = held.Name
		else
			local tool = character and character:FindFirstChildOfClass('Tool')
			snap.Tool = tool and tool.Name or nil
		end
		snap.Mouse1 = inputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1)
		snap.Mouse2 = inputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2)
		local menuOk, menuVisible = pcall(function() return vape.gui.ScaledGui.ClickGui.Visible end)
		snap.Menu = menuOk and menuVisible == true
		return snap
	end

	local function describeKey(key)
		if profiler then return profiler.Describe(key) end
		return {File = tostring(key), Line = 0, Label = tostring(key), Pack = '?'}
	end

	local function topClasses(classes, limit)
		local list = {}
		for class, count in classes do list[#list + 1] = {class, count} end
		table.sort(list, function(a, b) return a[2] > b[2] end)
		local out = {}
		for index = 1, math.min(limit, #list) do out[index] = list[index][1]..' '..list[index][2] end
		return table.concat(out, ', ')
	end

	local function aggregate(from, to)
		local agg = {Samples = 0, Frames = 0, FrameMs = 0, Worst = 0, AeMs = 0, Code = {}, HeapDrop = 0,
			HeapFirst = nil, HeapLast = nil, Engine = {}, EngineMax = {}, EngineCount = {},
			Act = freshActivity(), Players = {}, Fps = {}}
		for _, entry in state.samples do
			if entry.At >= from and entry.At <= to then
				agg.Samples += 1
				agg.Fps[#agg.Fps + 1] = math.floor(entry.Fps + 0.5)
				agg.Frames += entry.FrameCount or 0
				agg.FrameMs += entry.IntervalMs or 0
				agg.Worst = math.max(agg.Worst, entry.WorstMs or 0)
				agg.AeMs += entry.AeMs or 0
				agg.HeapDrop = math.max(agg.HeapDrop, entry.HeapDrop or 0)
				agg.HeapFirst = agg.HeapFirst or entry.Heap
				agg.HeapLast = entry.Heap or agg.HeapLast
				for _, cost in entry.Prof or {} do
					local slot = agg.Code[cost.Key]
					if not slot then
						slot = {Key = cost.Key, Kind = cost.Kind, Time = 0, Calls = 0, Alloc = 0, Max = 0}
						agg.Code[cost.Key] = slot
					end
					slot.Time += cost.Time
					slot.Calls += cost.Calls
					slot.Alloc += cost.Alloc
					slot.Max = math.max(slot.Max, cost.Max)
				end
				for name, value in entry.Engine or {} do
					agg.Engine[name] = (agg.Engine[name] or 0) + value
					agg.EngineCount[name] = (agg.EngineCount[name] or 0) + 1
					agg.EngineMax[name] = math.max(agg.EngineMax[name] or value, value)
				end
				local act = entry.Act
				if act then
					for _, name in {'Adds', 'Removes', 'GuiAdds', 'Dealt', 'Taken', 'Kills', 'Deaths', 'Placed', 'Broken', 'Beds'} do
						agg.Act[name] += act[name] or 0
					end
					agg.Act.Respawned = agg.Act.Respawned or act.Respawned
					for class, count in act.Classes or {} do
						agg.Act.Classes[class] = (agg.Act.Classes[class] or 0) + count
					end
				end
				if entry.Player then agg.Players[#agg.Players + 1] = entry.Player end
			end
		end
		for name, total in agg.Engine do agg.Engine[name] = total / agg.EngineCount[name] end
		agg.AvgFrameMs = agg.Frames > 0 and agg.FrameMs / agg.Frames or 0
		agg.Seconds = math.max(to - from, 0.25)
		return agg
	end

	local function codeByFile(code, frames)
		local files = {}
		for _, slot in code do
			local described = describeKey(slot.Key)
			local file = files[described.File]
			if not file then
				file = {File = described.File, Time = 0, Calls = 0, Alloc = 0, Max = 0, Top = nil}
				files[described.File] = file
			end
			file.Time += slot.Time
			file.Calls += slot.Calls
			file.Alloc += slot.Alloc
			file.Max = math.max(file.Max, slot.Max)
			if not file.Top or slot.Time > file.Top.Time then
				file.Top = {Label = described.Label, Kind = slot.Kind, Time = slot.Time}
			end
		end
		local list = {}
		for _, file in files do
			file.PerFrame = frames > 0 and file.Time * 1000 / frames or 0
			list[#list + 1] = file
		end
		table.sort(list, function(a, b) return a.Time > b.Time end)
		return list
	end

	local function fmt(value, decimals)
		if tonumber(value) == nil then return '?' end
		return string.format('%.'..(decimals or 1)..'f', tonumber(value))
	end

	local function describeDoing(agg)
		local players = agg.Players
		if #players == 0 then return {'no character data'} end
		local lines = {}
		local maxSpeed, minVertical, airborne, moving, mouse1, mouse2, menu, nearby = 0, 0, 0, 0, 0, 0, false, 0
		local tools, states = {}, {}
		for _, snap in players do
			maxSpeed = math.max(maxSpeed, snap.Speed or 0)
			minVertical = math.min(minVertical, snap.Vertical or 0)
			if snap.Airborne then airborne += 1 end
			if snap.Moving then moving += 1 end
			if snap.Mouse1 then mouse1 += 1 end
			if snap.Mouse2 then mouse2 += 1 end
			if snap.Menu then menu = true end
			nearby = math.max(nearby, snap.Nearby or 0)
			if snap.Tool then tools[snap.Tool] = true end
			if snap.State then states[snap.State] = true end
		end
		local count = #players
		local movement = moving > count / 2 and string.format('moving (up to %s studs/s)', fmt(maxSpeed, 0)) or 'mostly standing still'
		if airborne > 0 then
			movement ..= airborne == count and ', in the air the whole time' or ', partly in the air'
			if minVertical < -40 then movement ..= string.format(', falling at up to %s studs/s', fmt(-minVertical, 0)) end
		end
		lines[#lines + 1] = 'Movement: '..movement
		local toolList = {}
		for tool in tools do toolList[#toolList + 1] = tool end
		lines[#lines + 1] = 'Holding: '..(#toolList > 0 and table.concat(toolList, ', ') or 'nothing')
		local input = {}
		if mouse1 > 0 then input[#input + 1] = 'left mouse held (attacking / mining)' end
		if mouse2 > 0 then input[#input + 1] = 'right mouse held (placing / aiming)' end
		if menu then input[#input + 1] = 'AetherV2 menu open' end
		lines[#lines + 1] = 'Input: '..(#input > 0 and table.concat(input, ', ') or 'no mouse buttons held')
		local act = agg.Act
		local fight = {}
		if act.Dealt > 0 then fight[#fight + 1] = act.Dealt..' hit(s) dealt' end
		if act.Taken > 0 then fight[#fight + 1] = act.Taken..' hit(s) taken' end
		if act.Kills > 0 then fight[#fight + 1] = act.Kills..' kill(s)' end
		if act.Deaths > 0 then fight[#fight + 1] = 'you died' end
		if act.Respawned then fight[#fight + 1] = 'you respawned' end
		lines[#lines + 1] = 'Combat: '..(#fight > 0 and table.concat(fight, ', ') or 'none')..string.format(' - %d player(s) within 30 studs', nearby)
		local world = {}
		if act.Placed > 0 then world[#world + 1] = act.Placed..' block(s) placed' end
		if act.Broken > 0 then world[#world + 1] = act.Broken..' block(s) broken' end
		if act.Beds > 0 then world[#world + 1] = act.Beds..' bed(s) destroyed' end
		if #world > 0 then lines[#lines + 1] = 'World: '..table.concat(world, ', ') end
		local stateList = {}
		for name in states do stateList[#stateList + 1] = name end
		if #stateList > 0 then lines[#lines + 1] = 'Humanoid state: '..table.concat(stateList, ', ') end
		return lines
	end

	local function diagnose(from, to)
		local window = aggregate(from, to)
		local base = aggregate(from - 10, from - 1)
		local causes = {}
		local function cause(score, confidence, title, detail, advice)
			causes[#causes + 1] = {Score = score, Confidence = confidence, Title = title, Detail = detail, Advice = advice}
		end
		local frameMs = math.max(window.AvgFrameMs, 1)
		local aePerFrame = window.Frames > 0 and window.AeMs / window.Frames or 0
		local aeShare = aePerFrame / frameMs
		local files = codeByFile(window.Code, window.Frames)
		local slowCalls = profiler and profiler.SlowCalls(from - 0.25) or {}
		local longest
		for _, call in slowCalls do
			if call.At <= to + 0.25 and (not longest or call.Ms > longest.Ms) then longest = call end
		end

		if profiler and (aeShare >= 0.2 or (longest and longest.Ms >= 25)) then
			local top = files[1]
			local name = top and top.File or 'AetherV2'
			local confidence = (aeShare >= 0.5 or (longest and longest.Ms >= window.Worst * 0.5)) and 'Confirmed' or 'Likely'
			local detail = string.format('AetherV2 code ran %sms per frame (%d%% of the %sms frame)', fmt(aePerFrame), math.floor(aeShare * 100), fmt(frameMs))
			if top then detail ..= string.format('; %s alone %sms per frame (busiest line %s)', top.File, fmt(top.PerFrame), top.Top and top.Top.Label or '?') end
			if longest then
				local described = describeKey(longest.Key)
				detail ..= string.format('; longest single run %s took %sms', described.Label, fmt(longest.Ms))
			end
			cause(aeShare * 100 + (longest and longest.Ms or 0), confidence, 'AetherV2: '..name, detail,
				'Turn '..name:gsub('%.lua$', ''):match('[^/]+$')..' off to confirm, and send this report so it can be optimised')
		end

		if window.HeapDrop >= 4096 then
			local allocRate = 0
			for _, slot in base.Code do allocRate += slot.Alloc end
			allocRate /= math.max(base.Seconds, 1)
			local spike = window.Worst >= 40
			local topAlloc = {}
			local allocFiles = codeByFile(base.Code, base.Frames)
			table.sort(allocFiles, function(a, b) return a.Alloc > b.Alloc end)
			for index = 1, math.min(3, #allocFiles) do
				if allocFiles[index].Alloc > 0 then
					topAlloc[#topAlloc + 1] = string.format('%s %sKB/s', allocFiles[index].File, fmt(allocFiles[index].Alloc / math.max(base.Seconds, 1), 0))
				end
			end
			cause(spike and 60 or 25, spike and 'Likely' or 'Possible', 'Lua garbage collection',
				string.format('the Lua heap dropped by %sMB in one frame (%sMB -> %sMB); AetherV2 code was allocating about %sKB/s before it%s',
					fmt(window.HeapDrop / 1024), fmt((window.HeapFirst or 0) / 1024), fmt((window.HeapLast or 0) / 1024), fmt(allocRate, 0),
					#topAlloc > 0 and (' (most: '..table.concat(topAlloc, ', ')..')') or ''),
				'A collection pause is caused by allocation over the previous seconds, not by the code running at that moment')
		end

		local adds = window.Act.Adds
		local baseAddsPerSecond = base.Act.Adds / math.max(base.Seconds, 1)
		local addsPerSecond = adds / window.Seconds
		if adds >= 300 or (addsPerSecond >= 150 and addsPerSecond >= baseAddsPerSecond * 4) then
			local listeners = profiler and profiler.Listeners(workspace.DescendantAdded) or {}
			cause(math.min(addsPerSecond / 20, 60), adds >= 1000 and 'Likely' or 'Possible', 'Burst of new objects in the world',
				string.format('%d instances were created in %ss (normally %d/s); most were %s', adds, fmt(window.Seconds), math.floor(baseAddsPerSecond),
					topClasses(window.Act.Classes, 4))
				..(#listeners > 0 and ('; AetherV2 handlers that run for every new object: '..table.concat(listeners, ', ')) or ''),
				'Effects, explosions, projectiles or map streaming. FPSBoost (Performance profile) removes most visual effects')
		end
		if window.Act.GuiAdds >= 200 then
			local playerGui = lplr:FindFirstChildOfClass('PlayerGui')
			local listeners = profiler and playerGui and profiler.Listeners(playerGui.DescendantAdded) or {}
			cause(20, 'Possible', 'Burst of new GUI elements',
				string.format('%d GUI objects were created in %ss', window.Act.GuiAdds, fmt(window.Seconds))
				..(#listeners > 0 and ('; AetherV2 handlers on each one: '..table.concat(listeners, ', ')) or ''),
				'Usually a menu, the shop or kill-feed/damage numbers being built')
		end

		local function engineRise(name, minimum, ratio)
			local now, before = window.EngineMax[name], base.Engine[name]
			if now and now >= minimum and (not before or now >= before * ratio) then return now, before end
		end
		local physics, physicsBefore = engineRise('Physics', 6, 2)
		if physics then
			cause(physics * 2, 'Likely', 'Physics',
				string.format('physics took up to %sms per step (normally %sms); moving parts %s, contacts %s', fmt(physics), fmt(physicsBefore),
					tostring(window.EngineMax.Moving or '?'), tostring(window.EngineMax.Contacts or '?')),
				'Many moving or colliding parts: explosions, falling blocks, lots of players or projectiles')
		end
		local heartbeat, heartbeatBefore = engineRise('Heartbeat', 12, 1.8)
		if heartbeat and not physics then
			cause(heartbeat, 'Possible', 'Game scripts and simulation',
				string.format('the heartbeat step took up to %sms (normally %sms) without AetherV2 code accounting for it', fmt(heartbeat), fmt(heartbeatBefore)),
				'The game itself was busy; AetherV2 handlers on game events are not timed, see the listeners above')
		end
		local renderCpu = engineRise('RenderCPU', 12, 1.5)
		local renderGpu = engineRise('RenderGPU', 12, 1.5)
		if renderCpu or renderGpu then
			cause(math.max(renderCpu or 0, renderGpu or 0), 'Likely', 'Rendering',
				string.format('render CPU %sms, GPU %sms per frame at peak', fmt(renderCpu or window.EngineMax.RenderCPU), fmt(renderGpu or window.EngineMax.RenderGPU)),
				'Too much to draw: effects, particles, many parts on screen. Try FPSBoost or lower graphics quality')
		end
		local recv, recvBefore = engineRise('Recv', 60, 2)
		if recv then
			cause(15, 'Possible', 'Network burst', string.format('receiving %skbps (normally %skbps)', fmt(recv, 0), fmt(recvBefore, 0)),
				'The server sent a lot at once (map changes, many players, item drops)')
		end
		if (window.EngineMax.Assets or 0) >= 10 then
			cause(20, 'Possible', 'Assets loading', string.format('%d assets were waiting to load', window.EngineMax.Assets),
				'Textures, sounds or meshes streaming in')
		end
		if window.Act.Respawned or window.Act.Deaths > 0 then
			cause(30, 'Possible', 'Death / respawn', 'your character died or respawned during the drop',
				'Respawning rebuilds your character and HUD, and character modules (Legless, Headless, TransparentCharacter, ArmourTrims, NameTagSpoofer) re-apply')
		end
		if window.Worst >= 500 then
			local culprits, nearest = {}, nil
			for _, call in slowCalls do
				if call.At >= from - 0.5 and call.At <= to + 0.5 then
					if call.Ms >= window.Worst * 0.25 then
						culprits[#culprits + 1] = describeKey(call.Key).Label..' '..fmt(call.Ms)..'ms'
					end
					if not nearest or call.Ms > nearest.Ms then nearest = call end
				end
			end
			cause(window.Worst / 10, #culprits > 0 and 'Likely' or 'Possible', 'Freeze',
				string.format('one frame took %sms', fmt(window.Worst, 0))
				..(#culprits > 0 and ('; AetherV2 code running then: '..table.concat(culprits, ', '))
					or ('; no timed AetherV2 code ran long enough to explain it'
						..(nearest and string.format(' (longest nearby: %s %sms)', describeKey(nearest.Key).Label, fmt(nearest.Ms)) or ''))),
				#culprits > 0 and 'That code is the freeze'
					or 'A freeze no timed code explains is the game, an untimed event handler, the executor or the system (memory pressure, asset loading, background programs)')
		end
		if #causes == 0 then
			cause(0, 'Unknown', 'Not explained by anything measured',
				string.format('AetherV2 code used %sms per frame (%d%%); no GC pause, object burst, physics, render or network spike was seen', fmt(aePerFrame), math.floor(aeShare * 100)),
				'Most likely outside the game: GPU, thermal throttling, background programs or the executor')
		end
		table.sort(causes, function(a, b) return a.Score > b.Score end)

		local engine = {}
		local function engineLine(label, name, unit, decimals)
			if window.EngineMax[name] then
				engine[#engine + 1] = string.format('%s: avg %s%s, peak %s%s (before: %s%s)', label, fmt(window.Engine[name], decimals), unit,
					fmt(window.EngineMax[name], decimals), unit, base.Engine[name] and fmt(base.Engine[name], decimals) or '?', unit)
			end
		end
		engineLine('Heartbeat', 'Heartbeat', 'ms', 1)
		engineLine('Physics step', 'Physics', 'ms', 1)
		engineLine('Render CPU', 'RenderCPU', 'ms', 1)
		engineLine('Render GPU', 'RenderGPU', 'ms', 1)
		engineLine('Instances', 'Instances', '', 0)
		engineLine('Moving parts', 'Moving', '', 0)
		engineLine('Contacts', 'Contacts', '', 0)
		engineLine('Receive', 'Recv', 'kbps', 0)
		engineLine('Send', 'Send', 'kbps', 0)
		engineLine('Memory', 'Memory', 'MB', 0)
		engineLine('Asset queue', 'Assets', '', 0)
		engine[#engine + 1] = string.format('Lua heap: %sMB -> %sMB, largest single-frame drop %sMB', fmt((window.HeapFirst or 0) / 1024),
			fmt((window.HeapLast or 0) / 1024), fmt(window.HeapDrop / 1024))
		engine[#engine + 1] = string.format('World objects: %d created, %d removed%s; GUI objects created: %d', window.Act.Adds, window.Act.Removes,
			window.Act.Adds > 0 and (' ('..topClasses(window.Act.Classes, 5)..')') or '', window.Act.GuiAdds)

		local slowList = {}
		for _, call in slowCalls do
			if call.At <= to + 0.25 then
				slowList[#slowList + 1] = string.format('%s %s (%s) %sms, %sKB', os.date('%H:%M:%S', os.time() - math.floor(os.clock() - call.At)),
					describeKey(call.Key).Label, tostring(call.Kind), fmt(call.Ms), fmt(call.AllocKb, 0))
			end
		end

		return {
			Causes = causes,
			Files = files,
			AePerFrame = aePerFrame,
			AeShare = aeShare,
			FrameMs = frameMs,
			Worst = window.Worst,
			Frames = window.Frames,
			Duration = to - from,
			Fps = window.Fps,
			BeforeFps = base.Fps,
			Engine = engine,
			Doing = describeDoing(window),
			Slow = slowList,
			Measured = profiler ~= nil,
		}
	end

	local function dropOldest(list, count)
		local size = #list
		count = math.min(count, size)
		table.move(list, count + 1, size, 1)
		for index = size - count + 1, size do list[index] = nil end
	end

	local percentileBuffer = {}
	local function framePercentile(percent)
		local frames = state.frames
		local count = #frames
		if count == 0 then return 0 end
		local times = percentileBuffer
		for index = 1, count do times[index] = frames[index].Dt end
		for index = count + 1, #times do times[index] = nil end
		table.sort(times)
		local slice = math.max(1, math.floor(count * percent / 100))
		local total = 0
		for index = count - slice + 1, count do total += times[index] end
		local average = total / slice
		return average > 0 and 1 / average or 0
	end

	local function averageFrames()
		local frames = state.frames
		local count = #frames
		if count == 0 then return 0, 0 end
		local total = 0
		for index = 1, count do total += frames[index].Dt end
		local average = total / count
		return average > 0 and 1 / average or 0, average
	end

	local function enabledModules()
		local list = {}
		for name, entry in pairs(state.enabled) do
			table.insert(list, {Name = name, Module = entry.Module, Connections = entry.Connections})
		end
		table.sort(list, function(a, b)
			if a.Connections == b.Connections then return a.Name < b.Name end
			return a.Connections > b.Connections
		end)
		return list
	end

	local function enabledCount()
		local count = 0
		for _ in pairs(state.enabled) do count += 1 end
		return count
	end

	local function scanModules(now)
		if now - state.lastScan < 0.75 then return end
		state.lastScan = now
		local snapshot = {}
		for _, module in ipairs(modules()) do
			if module.Name ~= Overlay.Name then
				if module.Enabled then
					if state.enabled[module.Name] == nil then
						table.insert(state.transitions, {At = now, Name = module.Name, Enabled = true})
					end
					snapshot[module.Name] = {Module = module, Connections = moduleConnections(module)}
				elseif state.enabled[module.Name] then
					table.insert(state.transitions, {At = now, Name = module.Name, Enabled = false})
				end
			end
		end
		while #state.transitions > 60 do table.remove(state.transitions, 1) end
		state.enabled = snapshot
	end

	local function baselineFps()
		local now = os.clock()
		local total, count = 0, 0
		for index = #state.samples, 1, -1 do
			local sample = state.samples[index]
			local age = now - sample.At
			if age < 3 then continue end
			if age > 15 then break end
			total += sample.Fps
			count += 1
		end
		if count >= 2 then return total / count end
		if state.baseline then return state.baseline end
		return state.lastFps or 0
	end

	local function attribute(now, event)
		local recent = {}
		for index = #state.transitions, 1, -1 do
			local transition = state.transitions[index]
			if now - transition.At > 15 then break end
			recent[#recent + 1] = string.format('%s %s %.1fs before', transition.Name, transition.Enabled and 'on' or 'off', now - transition.At)
		end
		local evidence = {}
		if #recent >= 10 then
			evidence[1] = string.format('%d modules changed state in the 15s before (a profile load or reinject), so none of them is singled out', #recent)
		elseif #recent > 0 then
			evidence[1] = 'Module switches in the 15s before: '..table.concat(recent, ', ')
		else
			evidence[1] = 'No module was switched on or off in the 15s before'
		end
		return nil, nil, evidence
	end

	local function notifyEvent(event)
		if not (O.Notify and O.Notify.Enabled) then return end
		local now = os.clock()
		local cooldown = tonumber(O.NotifyCooldown and O.NotifyCooldown.Value) or 15
		if now < state.lastNotifyAt + cooldown then return end
		state.lastNotifyAt = now
		local text = string.format('FPS dropped from %d to %d', math.floor(event.Before + 0.5), math.floor(event.During + 0.5))
		if O.ShowSuspect and O.ShowSuspect.Enabled and event.Suspect then
			text = string.format('%s - %s (%s). Copy the debug report for details', text, event.Suspect, event.Confidence)
		end
		local severity = (O.Severity and O.Severity.Value) or 'warning'
		pcall(function() vape:CreateNotification('Performance Monitor', text, 6, severity) end)
	end

	local function findModule(name)
		local helper = getgenv and getgenv().getAetherModule
		if type(helper) == 'function' then
			local module = helper(name)
			if module then return module end
		end
		for _, module in ipairs(modules()) do
			if module.Name == name then return module end
		end
	end

	local function restoreAuto()
		if not state.auto.Active then return end
		if O.Restore and O.Restore.Enabled then
			for _, name in ipairs(state.auto.Disabled) do
				local module = findModule(name)
				if module and not module.Enabled and type(module.Toggle) == 'function' then
					pcall(function() module:Toggle() end)
				end
			end
		end
		if state.lastEvent then
			state.lastEvent.Auto = state.lastEvent.Auto or {}
			state.lastEvent.Auto.RestoredAt = os.clock()
			state.lastEvent.Auto.Restored = (O.Restore and O.Restore.Enabled) == true
			state.lastEvent.Auto.Duration = os.clock() - state.auto.StartedAt
		end
		state.auto.Active = false
		state.auto.Disabled = {}
		state.auto.RecoverSince = nil
		state.performanceMode = false
	end

	local function runAuto(event)
		if not (O.AutoActions and O.AutoActions.Enabled) then return end
		local fps = event.During
		if fps > (tonumber(O.TriggerFps and O.TriggerFps.Value) or 60) then return end
		state.auto.Active = true
		state.auto.StartedAt = os.clock()
		state.auto.RecoverSince = nil
		state.auto.Disabled = {}
		state.auto.Before = event.Before
		event.Auto = {Action = {}, Affected = {}, Previous = {}, Restored = false}

		if O.PerformanceMode and O.PerformanceMode.Enabled then
			state.performanceMode = true
			table.insert(event.Auto.Action, 'performance mode')
		end
		if O.DisableModules and O.DisableModules.Enabled then
			for _, name in ipairs(textList(O.AllowedModules)) do
				local module = findModule(name)
				if module and module.Enabled then
					table.insert(state.auto.Disabled, module.Name)
					table.insert(event.Auto.Affected, module.Name)
					table.insert(event.Auto.Previous, {Module = module.Name, Enabled = true})
					pcall(function() module:Toggle() end)
				end
			end
			if #state.auto.Disabled > 0 then
				table.insert(event.Auto.Action, 'disabled '..#state.auto.Disabled..' module(s)')
			end
		end
		if #event.Auto.Action > 0 then
			pcall(function()
				vape:CreateNotification('Performance Monitor', 'Performance drop - '..table.concat(event.Auto.Action, ', '), 6, 'warning')
			end)
		end
	end

	local function fireEvent(now, baseline, current, info)
		local event = {
			At = now,
			Time = os.date('%H:%M:%S'),
			Before = baseline,
			During = current,
			BaselineEntities = info.BaselineEntities or 0,
			Entities = info.Entities or 0,
			BaselinePing = info.BaselinePing,
			Ping = info.Ping,
			Spikes = info.Spikes or 0,
			Game = {MatchState = info.MatchState, Activity = info.Activity, Kit = info.Kit},
			Samples = nil,
		}
		if O.Detailed and O.Detailed.Enabled then
			event.Samples = {}
			local first = math.max(1, #state.history - 60)
			for index = first, #state.history do event.Samples[#event.Samples + 1] = state.history[index] end
		end
		event.Started = info.Started or (now - 1)
		local ok, diagnosis = pcall(diagnose, event.Started - 0.5, now)
		if ok then
			event.Diagnosis = diagnosis
			local top = diagnosis.Causes[1]
			event.Suspect, event.Confidence = top and top.Title, top and top.Confidence or 'Unknown'
		else
			event.DiagnosisError = tostring(diagnosis)
			event.Confidence = 'Unknown'
		end
		local _, _, toggles = attribute(now, event)
		event.Evidence = toggles
		state.pendingEvent = event
		event.Severity = current < baseline * 0.5 and 'severe' or 'moderate'
		table.insert(state.events, event)
		while #state.events > 12 do table.remove(state.events, 1) end
		state.lastEvent = event
		notifyEvent(event)
		if vape.Telemetry and vape.Telemetry.Perf then pcall(vape.Telemetry.Perf, event) end
		runAuto(event)
	end

	local function sample(now)
		local frameCount, frameTotal = 0, 0
		for index = #state.frames, 1, -1 do
			local frame = state.frames[index]
			if now - frame.At > 1 then break end
			frameCount += 1
			frameTotal += frame.Dt
		end
		local averageDt = frameCount > 0 and frameTotal / frameCount or 0
		local fps = averageDt > 0 and 1 / averageDt or 0
		local _, meanDt = averageFrames()
		state.lastFps = fps
		state.baseline = state.baseline and (state.baseline * 0.95 + fps * 0.05) or fps
		local baseline = baselineFps()
		local target = tonumber(O.TargetFps and O.TargetFps.Value) or 60

		local spikeThreshold = (target > 0 and 1000 / target or 16) * 2
		local spikes = 0
		for index = #state.frames, 1, -1 do
			local frame = state.frames[index]
			if now - frame.At > 1 then break end
			if frame.Dt * 1000 > spikeThreshold then spikes += 1 end
		end

		local worst, best = fps, fps
		for index = #state.samples, 1, -1 do
			local entry = state.samples[index]
			if now - entry.At > 60 then break end
			worst = math.min(worst, entry.Fps)
			best = math.max(best, entry.Fps)
		end
		state.worst, state.best = worst, best

		local moduleList = enabledModules()
		local connectionTotal = 0
		for _, entry in ipairs(moduleList) do connectionTotal += entry.Connections end

		if target > 0 then
			if fps >= target * 0.9 then
				state.status = 'GOOD'
			elseif fps >= target * 0.6 then
				state.status = 'FAIR'
			else
				state.status = 'POOR'
			end
		end

		local info = {
			Fps = fps,
			Frame = meanDt * 1000,
			Low = framePercentile(1),
			Spikes = spikes,
			Entities = entityCount(),
			Ping = currentPing(),
			MatchState = currentStore() and currentStore().matchState or nil,
			Activity = gameActivity(),
			Kit = currentKit(),
			Connections = connectionTotal,
			Modules = #moduleList,
		}
		state.lastSample = info

		local since = state.lastSampleAt or (now - 0.25)
		state.lastSampleAt = now
		local intervalFrames, intervalMs, worstMs = 0, 0, 0
		for index = #state.frames, 1, -1 do
			local frame = state.frames[index]
			if frame.At <= since then break end
			intervalFrames += 1
			intervalMs += frame.Dt * 1000
			worstMs = math.max(worstMs, frame.Dt * 1000)
		end
		local prof = profiler and profiler.Collect() or {}
		local aeMs = 0
		for _, cost in prof do aeMs += cost.Time * 1000 end
		local heapDrop = state.heapDrop or 0
		state.heapDrop = 0
		info.AeMs = intervalFrames > 0 and aeMs / intervalFrames or 0
		state.samples[#state.samples + 1] = {
			At = now,
			Fps = fps,
			Frame = info.Frame,
			Low = info.Low,
			Spikes = spikes,
			Entities = info.Entities,
			Ping = info.Ping,
			FrameCount = intervalFrames,
			IntervalMs = intervalMs,
			WorstMs = worstMs,
			AeMs = aeMs,
			Prof = prof,
			Heap = gcinfo(),
			HeapDrop = heapDrop,
			Engine = readEngine(),
			Act = takeActivity(),
			Player = playerSnapshot(),
		}
		local sampleLimit = math.max(tonumber(O.History and O.History.Value) or 240, 60)
		if #state.samples > sampleLimit then
			dropOldest(state.samples, math.max(1, math.floor(sampleLimit / 4)))
		end
		state.history[#state.history + 1] = math.floor(fps + 0.5)
		if #state.history > sampleLimit then
			dropOldest(state.history, math.max(1, math.floor(sampleLimit / 4)))
		end

		if state.awaitRecovery then
			if fps >= target * 0.95 then
				state.awaitRecovery = nil
				local event = state.pendingEvent
				state.pendingEvent = nil
				if event and event.Started then
					local ok, diagnosis = pcall(diagnose, event.Started - 0.5, now)
					if ok then
						event.Diagnosis = diagnosis
						event.Recovered = true
						local top = diagnosis.Causes[1]
						event.Suspect, event.Confidence = top and top.Title, top and top.Confidence or 'Unknown'
					end
				end
			end
			return
		end
		if now < state.cooldownUntil then return end

		local sensitivity = tonumber(O.Sensitivity and O.Sensitivity.Value) or 1
		local minDrop = (tonumber(O.MinDrop and O.MinDrop.Value) or 20) * (2 - sensitivity)
		local minPercent = (tonumber(O.MinPercent and O.MinPercent.Value) or 25) * (2 - sensitivity)
		local drop = baseline - fps
		local percent = baseline > 0 and (drop / baseline) * 100 or 0
		if fps < target and drop >= minDrop and percent >= minPercent then
			state.lowSince = state.lowSince or now
			local minimum = tonumber(O.MinDuration and O.MinDuration.Value) or 0.75
			if now - state.lowSince >= minimum then
				local baselineEntities = info.Entities
				local baselinePing = info.Ping
				for index = #state.samples, 1, -1 do
					local entry = state.samples[index]
					if now - entry.At >= 3 then
						baselineEntities = entry.Entities or baselineEntities
						baselinePing = entry.Ping or baselinePing
						break
					end
				end
				fireEvent(now, baseline, fps, {
					Started = state.lowSince,
					Entities = info.Entities,
					BaselineEntities = baselineEntities,
					Ping = info.Ping,
					BaselinePing = baselinePing,
					Spikes = spikes,
					MatchState = info.MatchState,
					Activity = info.Activity,
					Kit = info.Kit,
				})
				state.lowSince = nil
				state.awaitRecovery = baseline
				state.cooldownUntil = now + (tonumber(O.Cooldown and O.Cooldown.Value) or 10)
			end
		else
			state.lowSince = nil
		end
	end

	local function autoUpdate(now, fps)
		if not state.auto.Active then return end
		local target = tonumber(O.TargetFps and O.TargetFps.Value) or 60
		local recovery = math.min(tonumber(O.RecoveryFps and O.RecoveryFps.Value) or 90, target * 0.9, (state.auto.Before or target) * 0.9)
		if fps >= recovery then
			state.auto.RecoverSince = state.auto.RecoverSince or now
			local duration = tonumber(O.RecoveryDuration and O.RecoveryDuration.Value) or 5
			if now - state.auto.RecoverSince >= duration then
				restoreAuto()
			end
		else
			state.auto.RecoverSince = nil
		end
	end

	local function statusColor()
		if state.status == 'GOOD' then return GOOD end
		if state.status == 'FAIR' then return WARN end
		return BAD
	end

	local function renderBody()
		if not bodyLabel then return end
		local info = state.lastSample
		if not info then
			bodyLabel.Text = 'Collecting samples...'
			return
		end
		local compact = O.Compact and O.Compact.Enabled
		local lines = {}
		local function add(label, value)
			lines[#lines + 1] = string.format('%-10s %s', label, value)
		end
		local average = state.baseline or info.Fps
		if compact then
			lines[#lines + 1] = string.format('FPS %d   AVG %d', math.floor(info.Fps + 0.5), math.floor(average + 0.5))
		else
			add('FPS', string.format('%d', math.floor(info.Fps + 0.5)))
			if O.ShowAverage and O.ShowAverage.Enabled then add('AVG', string.format('%d', math.floor(average + 0.5))) end
			if O.ShowLow and O.ShowLow.Enabled then add('1% LOW', string.format('%d', math.floor(info.Low + 0.5))) end
			if O.ShowFrame and O.ShowFrame.Enabled then add('FRAME', string.format('%.1fms', info.Frame)) end
		end
		if O.ShowStatus and O.ShowStatus.Enabled then
			lines[#lines + 1] = ''
			lines[#lines + 1] = '<font color="'..toHex(statusColor())..'">STATUS    '..state.status..'</font>'
		end
		if O.ShowModules and O.ShowModules.Enabled and not compact then
			lines[#lines + 1] = ''
			if profiler then
				lines[#lines + 1] = string.format('AETHER    %sms/frame', fmt(info.AeMs or 0, 2))
				local now = os.clock()
				local ok, recent = pcall(aggregate, now - 2, now)
				if ok then
					local shown = 0
					for _, file in codeByFile(recent.Code, recent.Frames) do
						if file.PerFrame < 0.01 then break end
						local name = file.File:match('([^/]+)%.lua$') or file.File
						lines[#lines + 1] = string.format('%-14s %sms', name:sub(1, 14), fmt(file.PerFrame, 2))
						shown += 1
						if shown >= 3 then break end
					end
				end
			else
				lines[#lines + 1] = 'profiler unavailable'
			end
		end
		local text = table.concat(lines, '\n')
		if bodyLabel.Text ~= text then
			bodyLabel.Text = text
		end
	end

	local barHeights, barColours = {}, {}
	local function updateGraph()
		if not graphFrame or #graphBars == 0 then return end
		local target = tonumber(O.TargetFps and O.TargetFps.Value) or 60
		local peak = math.max(target, 30)
		local count = #graphBars
		local history = state.history
		local first = #history - count
		for index = 1, count do
			local value = first + index > 0 and history[first + index] or 0
			if value > peak then peak = value end
		end
		for index, bar in ipairs(graphBars) do
			local value = first + index > 0 and history[first + index] or 0
			local height = math.floor(math.clamp(value / peak, 0.03, 1) * 100 + 0.5) / 100
			if barHeights[index] ~= height then
				barHeights[index] = height
				bar.Size = UDim2.new(bar.Size.X.Scale, 0, height, 0)
			end
			local colour = value >= peak * 0.75 and GOOD or (value >= peak * 0.5 and WARN or BAD)
			if barColours[index] ~= colour then
				barColours[index] = colour
				bar.BackgroundColor3 = colour
			end
		end
	end

	local function applyScale()
		if ui.scale then
			ui.scale.Scale = math.clamp(tonumber(O.Scale and O.Scale.Value) or 1, 0.5, 2)
		end
	end

	local function applyVisibility()
		if graphFrame then graphFrame.Visible = O.ShowGraph and O.ShowGraph.Enabled or false end
		if hud and state.performanceMode and bodyLabel then
			bodyLabel.Text = 'PERFORMANCE MODE'
			return
		end
		renderBody()
		updateGraph()
	end

	local function buildHud()
		hud = Instance.new('Frame')
		hud.Name = 'OverlayPerformance'
		hud.BackgroundColor3 = Color3.new()
		hud.BackgroundTransparency = 0.4
		hud.BorderSizePixel = 0
		hud.AutomaticSize = Enum.AutomaticSize.Y
		hud.Size = UDim2.fromOffset(200, 0)
		hud.Parent = Overlay.Children
		local corner = Instance.new('UICorner')
		corner.CornerRadius = UDim.new(0, 5)
		corner.Parent = hud
		local stroke = Instance.new('UIStroke')
		stroke.Color = ACCENT
		stroke.Transparency = 0.55
		stroke.Parent = hud
		local padding = Instance.new('UIPadding')
		padding.PaddingTop = UDim.new(0, 8)
		padding.PaddingBottom = UDim.new(0, 8)
		padding.PaddingLeft = UDim.new(0, 10)
		padding.PaddingRight = UDim.new(0, 10)
		padding.Parent = hud
		local layout = Instance.new('UIListLayout')
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Padding = UDim.new(0, 4)
		layout.Parent = hud
		ui.scale = Instance.new('UIScale')
		ui.scale.Parent = hud

		titleLabel = Instance.new('TextLabel')
		titleLabel.Size = UDim2.new(1, 0, 0, 14)
		titleLabel.BackgroundTransparency = 1
		titleLabel.Text = 'AETHER PERFORMANCE'
		titleLabel.TextColor3 = ACCENT
		titleLabel.TextSize = 11
		titleLabel.TextXAlignment = Enum.TextXAlignment.Left
		local paletteFont = vape.Libraries and vape.Libraries.uipallet and vape.Libraries.uipallet.Font
		if typeof(paletteFont) == 'Font' then titleLabel.FontFace = paletteFont end
		titleLabel.LayoutOrder = 1
		titleLabel.Parent = hud

		bodyLabel = Instance.new('TextLabel')
		bodyLabel.Size = UDim2.new(1, 0, 0, 0)
		bodyLabel.AutomaticSize = Enum.AutomaticSize.Y
		bodyLabel.BackgroundTransparency = 1
		bodyLabel.Text = 'Collecting samples...'
		bodyLabel.TextColor3 = Color3.new(1, 1, 1)
		bodyLabel.TextSize = 12
		bodyLabel.RichText = true
		bodyLabel.TextXAlignment = Enum.TextXAlignment.Left
		bodyLabel.TextYAlignment = Enum.TextYAlignment.Top
		bodyLabel.Font = Enum.Font.Code
		bodyLabel.LayoutOrder = 2
		bodyLabel.Parent = hud

		graphFrame = Instance.new('Frame')
		graphFrame.Size = UDim2.new(1, 0, 0, 28)
		graphFrame.BackgroundColor3 = Color3.fromRGB(12, 12, 12)
		graphFrame.BackgroundTransparency = 0.4
		graphFrame.BorderSizePixel = 0
		graphFrame.LayoutOrder = 3
		graphFrame.Parent = hud
		local graphCorner = Instance.new('UICorner')
		graphCorner.CornerRadius = UDim.new(0, 3)
		graphCorner.Parent = graphFrame
		for index = 1, 48 do
			local bar = Instance.new('Frame')
			bar.AnchorPoint = Vector2.new(0, 1)
			bar.Position = UDim2.fromScale((index - 1) / 48, 1)
			bar.Size = UDim2.new(1 / 48 - 0.004, 0, 0.03, 0)
			bar.BackgroundColor3 = GOOD
			bar.BorderSizePixel = 0
			bar.Parent = graphFrame
			graphBars[index] = bar
			barHeights[index], barColours[index] = nil, nil
		end
	end

	local function startSampling()
		state.frames = {}
		state.samples = {}
		state.history = {}
		state.lowSince = nil
		state.awaitRecovery = nil
		state.cooldownUntil = 0
		state.events = {}
		state.transitions = {}
		state.enabled = {}
		state.auto = {Active = false, RecoverSince = nil, Disabled = {}, StartedAt = 0}
		state.performanceMode = false
		state.lastSample = nil
		state.startedAt = os.clock()
		state.lastNotifyAt = 0
		nextSampleAt = 0
		state.lastSampleAt = nil
		state.pendingEvent = nil
		state.heapDrop, state.lastHeap = 0, nil
		if profiler then
			profiler.Reset()
			profiler.Enabled = true
			if profiler.Prepare then profiler.Prepare() end
		end
		startActivity()
		rafConn = runService.RenderStepped:Connect(function(dt)
			local now = os.clock()
			if not dt or dt ~= dt or dt <= 0 then dt = 1 / 60 end
			local limit = math.max(tonumber(O.History and O.History.Value) or 240, 60)
			local heapNow = gcinfo()
			if state.lastHeap and state.lastHeap - heapNow > (state.heapDrop or 0) then
				state.heapDrop = state.lastHeap - heapNow
			end
			state.lastHeap = heapNow
			state.frames[#state.frames + 1] = {At = now, Dt = dt, Ae = profiler and profiler.TakeFrame() * 1000 or 0}
			if #state.frames > limit then
				dropOldest(state.frames, math.max(1, math.floor(limit / 4)))
			end
			if now >= nextSampleAt then
				local refresh = math.clamp(tonumber(O.RefreshRate and O.RefreshRate.Value) or 4, 1, 30)
				local interval = 1 / refresh
				if state.performanceMode then interval = math.max(interval, 0.5) end
				nextSampleAt = now + interval
				sample(now)
				autoUpdate(now, state.lastFps or 0)
				if hud then
					if state.performanceMode then
						if bodyLabel then bodyLabel.Text = 'PERFORMANCE MODE' end
					else
						renderBody()
						updateGraph()
					end
				end
			end
		end)
		scanLoop = task.spawn(function()
			while Overlay.Button and Overlay.Button.Enabled do
				scanModules(os.clock())
				task.wait(0.75)
			end
		end)
	end

	local function stopSampling()
		if profiler then profiler.Enabled = false end
		stopActivity()
		if rafConn then
			pcall(function() rafConn:Disconnect() end)
			rafConn = nil
		end
		if scanLoop then
			pcall(task.cancel, scanLoop)
			scanLoop = nil
		end
		state.performanceMode = false
	end

	local function collectErrors()
		if not (O.CollectErrors and O.CollectErrors.Enabled) then return {'error collection is disabled'} end
		local errors = {}
		for _, entry in ipairs(vape.ErrorLogs or {}) do
			errors[#errors + 1] = string.format('[%s] %s: %s', tostring(entry.Time or '?'), tostring(entry.Module or '?'), tostring(entry.Message or ''))
		end
		local runtime = shared.AetherBedWarsRuntime
		if runtime and type(runtime.Errors) == 'table' then
			for label, entry in pairs(runtime.Errors) do
				errors[#errors + 1] = string.format('[runtime] %s: %s', tostring(label), tostring(entry.Error or entry))
			end
		end
		for _, entry in ipairs(state.errors) do errors[#errors + 1] = entry end
		return errors
	end

	local function copyDebug()
		local report = {}
		local function line(text) report[#report + 1] = text end
		local version = '3.2'
		pcall(function()
			local body = readfile('MeowClient/profiles/version.txt')
			local value = body and body:match('version%s*=%s*([^\r\n]+)')
			if value then version = value:gsub('%s+$', '') end
		end)
		local commit = 'unknown'
		pcall(function()
			local body = readfile('MeowClient/profiles/commit.txt')
			if type(body) == 'string' and body ~= '' then commit = body:gsub('%s+', '') end
		end)
		local executor = 'Unknown'
		pcall(function() executor = identifyexecutor and select(1, identifyexecutor()) or executor end)

		line('# AetherV2 Performance Report')
		line('Generated: '..os.date('%Y-%m-%d %H:%M:%S'))
		line('')
		line('## Environment')
		line('- AetherV2 version: '..version)
		line('- Loader identity: '..commit)
		line('- Game: '..tostring(game.Name)..' (PlaceId '..tostring(game.PlaceId)..', GameId '..tostring(game.GameId)..')')
		line('- Game pack: '..tostring(vape.Place or 'unknown'))
		line('- Session: '..string.format('%.0f', os.clock() - state.startedAt)..'s')
		line('- Executor: '..tostring(executor))
		line('- Platform: '..(inputService.TouchEnabled and 'mobile' or 'desktop')..'   Ping: '..tostring(currentPing() or 'unknown')..'ms')
		line('- Match state: '..tostring((currentStore() and currentStore().matchState or 'unknown'))..'   Kit: '..tostring(currentKit() or 'unknown'))
		line('')
		line('## Performance')
		local info = state.lastSample
		if info then
			line(string.format('- Current FPS: %d', math.floor(info.Fps + 0.5)))
			line(string.format('- Average FPS (15s baseline): %d', math.floor((state.baseline or info.Fps) + 0.5)))
			line(string.format('- 1%% low: %d', math.floor(info.Low + 0.5)))
			line(string.format('- Minimum / maximum FPS (60s): %d / %d', math.floor((state.worst or info.Fps) + 0.5), math.floor((state.best or info.Fps) + 0.5)))
			line(string.format('- Frame time: %.2fms', info.Frame))
			line(string.format('- Entities: %d   Active modules: %d   Update connections: %d', info.Entities, info.Modules, info.Connections))
			line(string.format('- Frame-time spikes in the last second: %d', info.Spikes))
			line('- Recent FPS history: '..table.concat(state.history, ', '))
		else
			line('- No samples collected yet.')
		end
		line(string.format('- Drops detected this session: %d', #state.events))
		line('')
		line('## Performance events')
		if #state.events == 0 then
			line('- No drops detected this session.')
		else
			for _, event in ipairs(state.events) do
				local d = event.Diagnosis
				line(string.format('### %s  FPS %d -> %d (%s)', event.Time, math.floor(event.Before + 0.5), math.floor(event.During + 0.5), tostring(event.Severity)))
				if not d then
					line('- Diagnosis failed: '..tostring(event.DiagnosisError or 'unknown error'))
				else
					line(string.format('- Lasted about %ss%s; %d frames, average %sms, slowest %sms', fmt(d.Duration), event.Recovered and '' or ' (still low when this report was made)',
						d.Frames, fmt(d.FrameMs), fmt(d.Worst, 0)))
					line('- FPS before: '..table.concat(d.BeforeFps, ', '))
					line('- FPS during: '..table.concat(d.Fps, ', '))
					line('')
					line('**Most likely cause'..(#d.Causes > 1 and 's (most to least likely)' or '')..'**')
					for index, cause in ipairs(d.Causes) do
						line(string.format('%d. %s [%s] - %s', index, cause.Title, cause.Confidence, cause.Detail))
						if cause.Advice then line('   What to do: '..cause.Advice) end
					end
					line('')
					line('**What you were doing**')
					for _, entry in ipairs(d.Doing) do line('- '..entry) end
					line('')
					if d.Measured then
						line(string.format('**AetherV2 code during the drop** (%sms per frame, %d%% of frame time)', fmt(d.AePerFrame, 2), math.floor(d.AeShare * 100)))
						local shown = 0
						for _, file in ipairs(d.Files) do
							if file.PerFrame < 0.01 then break end
							line(string.format('- %s: %sms/frame, %d run(s), longest %sms, %sKB allocated; busiest: %s (%s)', file.File, fmt(file.PerFrame, 2),
								file.Calls, fmt(file.Max * 1000, 2), fmt(file.Alloc, 0), file.Top and file.Top.Label or '?', file.Top and tostring(file.Top.Kind) or '?'))
							shown += 1
							if shown >= 8 then break end
						end
						if shown == 0 then line('- No measurable AetherV2 code ran.') end
						if #d.Slow > 0 then
							line('- Single runs over 4ms around the drop:')
							for _, entry in ipairs(d.Slow) do line('  - '..entry) end
						end
						line('- Not timed: handlers on game events (instance added, remotes, input), which show up under the causes above when they matter.')
					else
						line('**AetherV2 code**: the profiler is not loaded, so code cost was not measured.')
					end
					line('')
					line('**Engine**')
					for _, entry in ipairs(d.Engine) do line('- '..entry) end
				end
				if event.Evidence then
					for _, evidence in ipairs(event.Evidence) do line('- '..evidence) end
				end
				if event.Auto then
					line(string.format('- Automatic response: %s', #event.Auto.Action > 0 and table.concat(event.Auto.Action, ', ') or 'none'))
					if #event.Auto.Affected > 0 then line('- Modules affected: '..table.concat(event.Auto.Affected, ', ')) end
					if event.Auto.RestoredAt then
						line(string.format('- Restored after %.1fs: %s', event.Auto.Duration or 0, tostring(event.Auto.Restored)))
					end
				end
				line('')
			end
		end
		line('')
		line('## AetherV2 code cost this session')
		if profiler then
			local seconds = math.max(os.clock() - state.startedAt, 1)
			local files = codeByFile(profiler.Totals(), 1)
			if #files == 0 then
				line('- Nothing measured yet.')
			else
				line('Total time each file\'s code has run since the monitor was switched on, heaviest first.')
				for index = 1, math.min(15, #files) do
					local file = files[index]
					line(string.format('- %s: %sms per second, %d run(s), longest %sms, %sKB/s allocated; busiest: %s', file.File,
						fmt(file.Time * 1000 / seconds, 2), file.Calls, fmt(file.Max * 1000, 2), fmt(file.Alloc / seconds, 1), file.Top and file.Top.Label or '?'))
				end
			end
		else
			line('- The profiler is not loaded.')
		end
		line('')
		line('## Enabled modules')
		local names = {}
		for _, entry in ipairs(enabledModules()) do
			names[#names + 1] = entry.Connections > 0 and (entry.Name..' ('..entry.Connections..')') or entry.Name
		end
		line(#names > 0 and table.concat(names, ', ') or 'No AetherV2 modules are enabled.')
		line('(numbers are active frame connections)')
		line('')
		line('## Errors')
		local errors = collectErrors()
		if #errors == 0 then
			line('- No errors recorded.')
		else
			for _, entry in ipairs(errors) do line('- '..entry) end
		end
		line('')
		local body = table.concat(report, '\n')
		if type(setclipboard) == 'function' then
			pcall(setclipboard, body)
			pcall(function() vape:CreateNotification('Performance Monitor', 'Debug report copied to clipboard.', 4, 'info') end)
		else
			pcall(function() vape:CreateNotification('Performance Monitor', 'Clipboard is unavailable on this executor.', 4, 'warning') end)
		end
	end

	Overlay = vape:CreateOverlay({
		Name = 'Performance Monitor',
		Icon = getcustomasset('MeowClient/assets/new/info.png'),
		Size = UDim2.fromOffset(14, 14),
		Position = UDim2.fromOffset(12, 13),
		Function = function(callback)
			if callback then
				buildHud()
				applyScale()
				applyVisibility()
				startSampling()
			else
				stopSampling()
				if hud then hud:Destroy() end
				hud, titleLabel, bodyLabel, graphFrame = nil, nil, nil, nil
				graphBars = {}
			end
		end,
	})

	O.RefreshRate = {Value = 4}
	O.ShowAverage = {Enabled = true}
	O.ShowLow = {Enabled = true}
	O.ShowFrame = {Enabled = true}
	O.ShowStatus = {Enabled = true}
	O.ShowModules = {Enabled = true}
	O.TargetFps = {Value = 60}
	O.MinDrop = {Value = 20}
	O.MinPercent = {Value = 25}
	O.MinDuration = {Value = 0.75}
	O.History = {Value = 240}
	O.Sensitivity = {Value = 1}
	O.Attribution = {Enabled = true}
	O.Confidence = {Value = 'Possible'}
	O.Cooldown = {Value = 10}
	O.Severity = {Value = 'warning'}
	O.NotifyCooldown = {Value = 15}
	O.ShowSuspect = {Enabled = true}
	O.TriggerFps = {Value = 60}
	O.RecoveryFps = {Value = 90}
	O.RecoveryDuration = {Value = 5}
	O.PerformanceMode = {Enabled = true}
	O.DisableModules = {Enabled = true}
	O.Restore = {Enabled = true}
	O.AllowedModules = {
		ListEnabled = {'Killaura', 'SilentAura', 'ProjectileAura', 'ESP', 'NameTags', 'Chams', 'PlayerOutline', 'HitboxESP', 'Tracers', 'Arrows'}
	}
	O.Detailed = {Enabled = false}
	O.Profiling = {Enabled = true}
	O.CollectErrors = {Enabled = true}
	O.GameState = {Enabled = true}

	O.Scale = Overlay:CreateSlider({
		Name = 'Scale',
		Min = 0.5,
		Max = 2,
		Default = 1,
		Decimal = 100,
		Function = function() applyScale() end,
	})
	O.Compact = Overlay:CreateToggle({
		Name = 'Compact',
		Default = false,
		Function = function() applyVisibility() end,
	})
	O.ShowGraph = Overlay:CreateToggle({
		Name = 'Graph',
		Default = true,
		Function = function() applyVisibility() end,
	})
	O.Notify = Overlay:CreateToggle({
		Name = 'Notify',
		Default = true,
		Tooltip = 'Tells you about frame drops and their likely cause',
	})
	O.AutoActions = Overlay:CreateToggle({
		Name = 'Automatic Actions',
		Default = false,
		Function = function(enabled)
			if not enabled then restoreAuto() end
		end,
		Tooltip = 'Turns off heavy visuals during frame drops',
	})
	Overlay:CreateButton({
		Name = 'Copy Debug Information',
		Tooltip = 'Copies a report you can paste into a bug report',
		Function = copyDebug,
	})
end)


--@aether-file Utility/Zoom.lua
run(function()
	local Zoom
	local Hotkey
	local ZoomFOV
	local Smoothing
	local keyCode
	local lastValidKey = 'C'
	local held = false
	local amount = 0
	local baseFov
	local RENDER_NAME = 'AetherZoom'

	local function applyHotkey(silent)
		local text = tostring(Hotkey and Hotkey.Value or ''):gsub('%s', ''):upper()
		if #text == 1 and text:match('%a') and Enum.KeyCode[text] then
			keyCode = Enum.KeyCode[text]
			lastValidKey = text
			if Hotkey.Value ~= text then Hotkey:SetValue(text) end
			return
		end
		held = false
		if not silent then
			notif('Zoom', 'The hotkey must be a single letter', 3, 'warning')
		end
		Hotkey:SetValue(lastValidKey)
	end

	local function step(dt)
		local camera = workspace.CurrentCamera
		if not camera then return end
		local goal = held and 1 or 0
		if goal == 1 and amount == 0 then
			baseFov = camera.FieldOfView
		end
		if amount == goal and goal == 0 then return end

		if Smoothing.Value <= 0 then
			amount = goal
		else
			local alpha = 1 - math.exp(-(30 / Smoothing.Value) * dt)
			amount += (goal - amount) * alpha
			if math.abs(goal - amount) < 0.001 then amount = goal end
		end

		if baseFov then
			camera.FieldOfView = baseFov + (ZoomFOV.Value - baseFov) * amount
			if amount == 0 then
				camera.FieldOfView = baseFov
				baseFov = nil
			end
		end
	end

	local function unbind()
		pcall(runService.UnbindFromRenderStep, runService, RENDER_NAME)
	end

	Zoom = vape.Categories.Utility:CreateModule({
		Name = 'Zoom',
		Function = function(callback)
			unbind()
			held = false
			if callback then
				applyHotkey(true)
				runService:BindToRenderStep(RENDER_NAME, Enum.RenderPriority.Camera.Value + 1, step)
				Zoom:Clean(unbind)
				Zoom:Clean(inputService.InputBegan:Connect(function(input, processed)
					if processed or inputService:GetFocusedTextBox() then return end
					if keyCode and input.KeyCode == keyCode then held = true end
				end))
				Zoom:Clean(inputService.InputEnded:Connect(function(input)
					if keyCode and input.KeyCode == keyCode then held = false end
				end))
			else
				local camera = workspace.CurrentCamera
				if camera and baseFov then camera.FieldOfView = baseFov end
				baseFov, amount = nil, 0
			end
		end,
		Tooltip = 'Zooms in while you hold the hotkey'
	})
	Hotkey = Zoom:CreateTextBox({
		Name = 'Hotkey',
		Default = 'C',
		Placeholder = 'Letter...',
		Function = function()
			applyHotkey()
		end,
		Tooltip = 'A single letter'
	})
	ZoomFOV = Zoom:CreateSlider({
		Name = 'Zoom FOV',
		Min = 5,
		Max = 60,
		Default = 20,
		Tooltip = 'Field of view while zoomed. Lower zooms in further'
	})
	Smoothing = Zoom:CreateSlider({
		Name = 'Smoothing',
		Min = 0,
		Max = 10,
		Default = 3,
		Decimal = 10,
		Tooltip = 'How slowly it eases in and out'
	})
end)


--@aether-file Render/ViewLines.lua
run(function()
	local ViewLines
	local Targets
	local Color
	local Transparency
	local Length
	local Thickness
	local Walls
	local StopAtWalls
	local Priority
	local Reference = {}
	local Folder = Instance.new('Folder')
	Folder.Name = 'AetherViewLines'
	Folder.Parent = vape.gui

	local rayCheck = RaycastParams.new()
	rayCheck.FilterType = Enum.RaycastFilterType.Exclude
	rayCheck.RespectCanCollide = true

	local function isValid(ent)
		if not (ent.Character and ent.Character.Parent and ent.Head and ent.Head.Parent) then return false end
		if ent.Player and ent.Player == lplr then return false end
		if ent.Player and not Targets.Players.Enabled then return false end
		if ent.NPC and not Targets.NPCs.Enabled then return false end
		if Priority.Enabled and not ent.Targetable and not ent.Friend then return false end
		return true
	end

	local function lineColor(ent)
		return entitylib.getEntityColor(ent) or Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
	end

	local function remove(ent)
		local line = Reference[ent]
		if not line then return end
		Reference[ent] = nil
		if vape.ThreadFix then
			setthreadidentity(8)
		end
		line:Destroy()
	end

	local function add(ent)
		remove(ent)
		if not isValid(ent) then return end
		if vape.ThreadFix then
			setthreadidentity(8)
		end

		local line = Instance.new('LineHandleAdornment')
		line.Name = 'ViewLine'
		line.Adornee = ent.Head
		line.CFrame = CFrame.new(0, 0, -ent.Head.Size.Z / 2)
		line.Length = Length.Value
		line.Thickness = Thickness.Value
		line.Color3 = lineColor(ent)
		line.Transparency = Transparency.Value
		line.AlwaysOnTop = Walls.Enabled
		line.ZIndex = 1
		line.Parent = Folder
		Reference[ent] = line
	end

	local function refresh()
		if not ViewLines.Enabled then return end
		for ent in Reference do
			remove(ent)
		end
		for _, ent in entitylib.List do
			add(ent)
		end
	end

	local trimCursor = 0
	local function trim()
		local list = entitylib.List
		local count = #list
		if count == 0 then return end
		for _ = 1, math.min(count, 6) do
			trimCursor = trimCursor % count + 1
			local ent = list[trimCursor]
			local line = ent and Reference[ent]
			local head = ent and ent.Head
			if line and head and head.Parent then
				local length = Length.Value
				rayCheck.FilterDescendantsInstances = {ent.Character, gameCamera}
				local origin = head.Position
				local hit = workspace:Raycast(origin, head.CFrame.LookVector * (length + head.Size.Z / 2), rayCheck)
				if hit then
					length = math.max((hit.Position - origin).Magnitude - head.Size.Z / 2, 0)
				end
				if math.abs(line.Length - length) > 0.05 then
					line.Length = length
				end
			end
		end
	end

	ViewLines = vape.Categories.Render:CreateModule({
		Name = 'ViewLines',
		Function = function(callback)
			if callback then
				ViewLines:Clean(entitylib.Events.EntityAdded:Connect(add))
				ViewLines:Clean(entitylib.Events.EntityRemoved:Connect(remove))
				ViewLines:Clean(vape.Categories.Friends.ColorUpdate.Event:Connect(function()
					for ent, line in Reference do
						line.Color3 = lineColor(ent)
					end
				end))
				for _, ent in entitylib.List do
					add(ent)
				end
				ViewLines:Clean(runService.Heartbeat:Connect(function()
					if StopAtWalls.Enabled then
						trim()
					end
				end))
			else
				for ent in Reference do
					remove(ent)
				end
			end
		end,
		Tooltip = 'Shows which way each player is facing'
	})

	Targets = ViewLines:CreateTargets({
		Players = true,
		Function = refresh
	})
	Priority = ViewLines:CreateToggle({
		Name = 'Priority Only',
		Default = true,
		Function = refresh,
		Tooltip = 'Hides teammates and anyone you cannot target'
	})
	Color = ViewLines:CreateColorSlider({
		Name = 'Colour',
		Function = function()
			for ent, line in Reference do
				line.Color3 = lineColor(ent)
			end
		end,
		Tooltip = 'Colour for players without a team or friend colour'
	})
	Transparency = ViewLines:CreateSlider({
		Name = 'Transparency',
		Min = 0,
		Max = 1,
		Default = 0.2,
		Decimal = 10,
		Function = function(value)
			for _, line in Reference do
				line.Transparency = value
			end
		end
	})
	Length = ViewLines:CreateSlider({
		Name = 'Length',
		Min = 5,
		Max = 200,
		Default = 30,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end,
		Function = function(value)
			for _, line in Reference do
				line.Length = value
			end
		end
	})
	Thickness = ViewLines:CreateSlider({
		Name = 'Thickness',
		Min = 1,
		Max = 10,
		Default = 3,
		Function = function(value)
			for _, line in Reference do
				line.Thickness = value
			end
		end
	})
	StopAtWalls = ViewLines:CreateToggle({
		Name = 'Stop at walls',
		Default = true,
		Function = function(callback)
			if not callback then
				for _, line in Reference do
					line.Length = Length.Value
				end
			end
		end,
		Tooltip = 'Ends each line at the first wall or player it runs into'
	})
	Walls = ViewLines:CreateToggle({
		Name = 'Render Walls',
		Default = true,
		Function = function(callback)
			for _, line in Reference do
				line.AlwaysOnTop = callback
			end
		end,
		Tooltip = 'Shows the lines through walls'
	})
end)


--@aether-file Render/NoShake.lua
run(function()
	local NoShake
	local Offset
	local Movement
	local Strength
	local Libraries
	local renderId = httpService:GenerateGUID(false)
	local renderNames = {
		First = 'AetherV2NoShakeFirst'..renderId,
		Before = 'AetherV2NoShakeBefore'..renderId,
		Capture = 'AetherV2NoShakeCapture'..renderId,
		Last = 'AetherV2NoShakeLast'..renderId
	}

	local SETTLE = 0.2
	local POSITION_SNAP = 6
	local ROTATION_SNAP = 0.35

	local cam = {Clean = nil, Written = nil, Applying = false, Last = 0, Dt = 1 / 60}
	local function newTrack()
		return {
			Sum = Vector3.zero, Total = 0, Age = 0,
			BaseSum = Vector3.zero, BaseTotal = 0, BaseAge = 0
		}
	end
	local tracks = {Position = newTrack(), Rotation = newTrack()}
	local offset = {Humanoid = nil, Steady = Vector3.zero, Wanted = Vector3.zero, Since = 0, Applying = false}
	local patched = {}
	local offsetConnection, cameraConnection

	local function memory()
		return 0.02 + (Strength and Strength.Value or 5) * 0.01
	end

	local function decayTrack(track, dt)
		local keep = math.exp(-dt / memory())
		track.BaseSum = track.Sum * keep
		track.BaseTotal = track.Total * keep
		track.BaseAge = track.Age * keep
		track.Sum, track.Total, track.Age = track.BaseSum, track.BaseTotal, track.BaseAge
	end

	local function resetTrack(track)
		track.Sum, track.Total, track.Age = Vector3.zero, 0, 0
		track.BaseSum, track.BaseTotal, track.BaseAge = Vector3.zero, 0, 0
	end

	local function steadiness(track, movement, epsilon, dt)
		local size = movement.Magnitude
		if size <= epsilon then
			track.Sum, track.Total, track.Age = track.BaseSum, track.BaseTotal, track.BaseAge
			return 1
		end
		track.Sum = track.BaseSum + movement
		track.Total = track.BaseTotal + size
		track.Age = track.BaseAge + dt
		local span = memory()
		local needed = math.max(span * 0.5, dt * (1 + math.exp(-dt / span)) * 0.999)
		if track.Age < needed or track.Total <= 0 then return 0 end
		return math.clamp((track.Sum.Magnitude / track.Total - 0.55) / 0.3, 0, 1)
	end

	local function sameOffset(a, b)
		return (a - b).Magnitude < 0.0001
	end

	local function writeOffset(value)
		local humanoid = offset.Humanoid
		if not humanoid or not humanoid.Parent then return end
		if sameOffset(humanoid.CameraOffset, value) then return end
		offset.Applying = true
		humanoid.CameraOffset = value
		offset.Applying = false
	end

	local function offsetActive()
		return NoShake.Enabled and Offset.Enabled and offset.Humanoid ~= nil
	end

	local function releaseOffset()
		if offsetConnection then
			offsetConnection:Disconnect()
			offsetConnection = nil
		end
		if offset.Humanoid then
			writeOffset(offset.Wanted)
		end
		offset.Humanoid = nil
	end

	local function holdOffset(humanoid)
		releaseOffset()
		if not humanoid or not NoShake.Enabled or not Offset.Enabled then return end
		offset.Humanoid = humanoid
		offset.Steady = humanoid.CameraOffset
		offset.Wanted = offset.Steady
		offset.Since = os.clock()
		offsetConnection = humanoid:GetPropertyChangedSignal('CameraOffset'):Connect(function()
			if offset.Applying or not offsetActive() then return end
			local value = humanoid.CameraOffset
			if not sameOffset(value, offset.Wanted) then
				offset.Wanted = value
				offset.Since = os.clock()
			end
			writeOffset(offset.Steady)
		end)
	end

	local function settleOffset()
		if not offsetActive() then return end
		if not sameOffset(offset.Wanted, offset.Steady) and os.clock() - offset.Since >= SETTLE then
			offset.Steady = offset.Wanted
		end
		writeOffset(offset.Steady)
	end

	local function enforceOffset()
		if offsetActive() then
			writeOffset(offset.Steady)
		end
	end

	local function localHumanoid()
		return entitylib.isAlive and entitylib.character.Humanoid or nil
	end

	local function movementActive()
		return NoShake.Enabled and Movement.Enabled
	end

	local function first()
		cam.Clean = nil
		cam.Written = nil
		settleOffset()
	end

	local function capture()
		cam.Clean = nil
		cam.Written = nil
		if not movementActive() then return end
		local camera = gameCamera
		if not camera or camera.CameraType ~= Enum.CameraType.Custom then return end

		local now = os.clock()
		cam.Dt = math.clamp(now - cam.Last, 1 / 500, 0.1)
		cam.Last = now
		decayTrack(tracks.Position, cam.Dt)
		decayTrack(tracks.Rotation, cam.Dt)
		cam.Clean = camera.CFrame
	end

	local function correct()
		local clean = cam.Clean
		if cam.Applying or not clean or not movementActive() then return end
		local camera = gameCamera
		if not camera or camera.CameraType ~= Enum.CameraType.Custom then return end

		local current = camera.CFrame
		if cam.Written and current:FuzzyEq(cam.Written, 0.0002) then return end

		local moved = clean:ToObjectSpace(current)
		local position = moved.Position
		local rx, ry, rz = moved:ToEulerAnglesYXZ()
		local rotation = Vector3.new(rx, ry, rz)

		if position.Magnitude > POSITION_SNAP or rotation.Magnitude > ROTATION_SNAP then
			resetTrack(tracks.Position)
			resetTrack(tracks.Rotation)
			cam.Written = current
			return
		end

		local keepPosition = steadiness(tracks.Position, position, 0.001, cam.Dt)
		local keepRotation = steadiness(tracks.Rotation, rotation, 0.0001, cam.Dt)
		local collision = vape.Modules.NoCameraCollision
		if collision and collision.Enabled then
			keepPosition = 1
		end
		if keepPosition >= 1 and keepRotation >= 1 then
			cam.Written = current
			return
		end

		local wanted = clean
			* CFrame.new(position * keepPosition)
			* CFrame.fromEulerAnglesYXZ(rx * keepRotation, ry * keepRotation, rz * keepRotation)
		cam.Written = wanted
		if not wanted:FuzzyEq(current, 0.0002) then
			cam.Applying = true
			camera.CFrame = wanted
			cam.Applying = false
		end
	end

	local function bindCamera()
		if cameraConnection then
			cameraConnection:Disconnect()
			cameraConnection = nil
		end
		if gameCamera then
			cameraConnection = gameCamera:GetPropertyChangedSignal('CFrame'):Connect(correct)
		end
	end

	local function unbindSteps()
		for _, name in renderNames do
			pcall(runService.UnbindFromRenderStep, runService, name)
		end
	end

	local function forgetMovement()
		cam.Clean, cam.Written = nil, nil
		resetTrack(tracks.Position)
		resetTrack(tracks.Rotation)
	end

	local function quiet()
		return NoShake.Enabled and Libraries.Enabled
	end

	local function patchLibrary(lib)
		if patched[lib] then return end
		local saved = {}
		patched[lib] = saved

		for _, name in {'ShakeOnce', 'StartShake'} do
			local old = rawget(lib, name)
			if type(old) == 'function' then
				local wrapper = function(self, magnitude, ...)
					if not quiet() then return old(self, magnitude, ...) end
					return old(self, 0, ...)
				end
				saved[name] = {Old = old, New = wrapper}
				lib[name] = wrapper
			end
		end

		for _, name in {'Shake', 'ShakeSustain'} do
			local old = rawget(lib, name)
			if type(old) == 'function' then
				local wrapper = function(self, instance, ...)
					if quiet() and type(instance) == 'table' then
						pcall(function()
							instance.Magnitude = 0
						end)
					end
					return old(self, instance, ...)
				end
				saved[name] = {Old = old, New = wrapper}
				lib[name] = wrapper
			end
		end
	end

	local function patchLibraries()
		if not quiet() or type(getloadedmodules) ~= 'function' then return end
		local ok, modules = pcall(getloadedmodules)
		if not ok or type(modules) ~= 'table' then return end
		for _, module in modules do
			local named, name = pcall(function()
				return module.Name
			end)
			if named and name == 'CameraShaker' then
				local good, lib = pcall(require, module)
				if good and type(lib) == 'table' and type(rawget(lib, 'ShakeOnce')) == 'function' then
					pcall(patchLibrary, lib)
				end
			end
		end
	end

	local function unpatchLibraries()
		for lib, saved in patched do
			local clear = true
			for name, entry in saved do
				if rawget(lib, name) == entry.New then
					lib[name] = entry.Old
				else
					clear = false
				end
			end
			if clear then
				patched[lib] = nil
			end
		end
	end

	NoShake = vape.Categories.Render:CreateModule({
		Name = 'NoShake',
		Function = function(callback)
			if callback then
				forgetMovement()
				cam.Last = os.clock()
				bindCamera()
				NoShake:Clean(workspace:GetPropertyChangedSignal('CurrentCamera'):Connect(function()
					task.defer(bindCamera)
				end))
				NoShake:Clean(entitylib.Events.LocalAdded:Connect(function(ent)
					holdOffset(ent.Humanoid)
					task.delay(2, patchLibraries)
				end))
				NoShake:Clean(runService.RenderStepped:Connect(correct))
				runService:BindToRenderStep(renderNames.First, Enum.RenderPriority.First.Value, first)
				runService:BindToRenderStep(renderNames.Before, Enum.RenderPriority.Camera.Value - 1, enforceOffset)
				runService:BindToRenderStep(renderNames.Capture, Enum.RenderPriority.Camera.Value + 1, capture)
				runService:BindToRenderStep(renderNames.Last, Enum.RenderPriority.Last.Value, correct)
				NoShake:Clean(unbindSteps)
				holdOffset(localHumanoid())
				patchLibraries()
			else
				if cameraConnection then
					cameraConnection:Disconnect()
					cameraConnection = nil
				end
				releaseOffset()
				forgetMovement()
				unpatchLibraries()
			end
		end,
		Tooltip = 'Removes screen shake while keeping aim assist working'
	})

	Offset = NoShake:CreateToggle({
		Name = 'Camera offset',
		Default = true,
		Function = function()
			if NoShake.Enabled then
				holdOffset(localHumanoid())
			end
		end,
		Tooltip = 'Ignores camera bobbing'
	})
	Movement = NoShake:CreateGroup({
		Name = 'Camera movement',
		Default = true,
		Function = function(callback)
			forgetMovement()
		end,
		Tooltip = 'Removes camera jitter but keeps steady movement'
	})
	Strength = Movement:CreateSlider({
		Name = 'Strength',
		Min = 1,
		Max = 10,
		Default = 5,
		Darker = true,
		Tooltip = 'Higher removes slower shakes'
	})
	Libraries = NoShake:CreateToggle({
		Name = 'Shake libraries',
		Default = true,
		Function = function()
			if NoShake.Enabled then
				patchLibraries()
			end
		end,
		Tooltip = 'Mutes common camera shake scripts'
	})

	vape:Clean(function()
		if cameraConnection then cameraConnection:Disconnect() end
		unbindSteps()
		releaseOffset()
		unpatchLibraries()
	end)
end)


--@aether-file World/Spectate.lua
run(function()
	local Spectate
	local TargetBox
	local Keys
	local EnemiesOnly
	local current
	local oldSubject
	local targetConnection
	local state = {Active = false, Applying = false, Pending = false}

	local function humanoidOf(player)
		local character = player and player.Character
		return character and character:FindFirstChildOfClass('Humanoid') or nil
	end

	local function candidates()
		local list = {}
		for _, player in playersService:GetPlayers() do
			if player ~= lplr and humanoidOf(player) then
				local ent = EnemiesOnly.Enabled and entitylib.getEntity(player) or nil
				if not EnemiesOnly.Enabled or (ent and ent.Targetable) then
					table.insert(list, player)
				end
			end
		end
		return list
	end

	local function apply()
		if not Spectate.Enabled or not current then return end
		local humanoid = humanoidOf(current)
		local camera = gameCamera
		if humanoid and camera and camera.CameraSubject ~= humanoid then
			state.Applying = true
			camera.CameraSubject = humanoid
			state.Applying = false
		end
	end

	local function watch(player, quiet)
		if targetConnection then
			targetConnection:Disconnect()
			targetConnection = nil
		end
		current = player
		if not player then return end

		targetConnection = player.CharacterAdded:Connect(function(character)
			character:WaitForChild('Humanoid', 10)
			if current == player then
				apply()
			end
		end)
		apply()
		if not quiet then
			notif('Spectate', 'Watching '..player.DisplayName..(player.DisplayName ~= player.Name and ' (@'..player.Name..')' or ''), 3)
		end
	end

	local function step(direction)
		if not Spectate.Enabled then return end
		local list = candidates()
		if #list == 0 then
			notif('Spectate', 'There is nobody to watch right now.', 4, 'warning')
			return
		end
		local index = table.find(list, current)
		index = index and ((index - 1 + direction) % #list) + 1 or (direction > 0 and 1 or #list)
		watch(list[index])
	end

	local function find(text)
		text = tostring(text or ''):lower():gsub('^%s+', ''):gsub('%s+$', '')
		if text == '' then return nil end
		local partial
		for _, player in playersService:GetPlayers() do
			if player ~= lplr then
				local name, display = player.Name:lower(), player.DisplayName:lower()
				if name == text or display == text then
					return player
				end
				if not partial and (name:find(text, 1, true) or display:find(text, 1, true)) then
					partial = player
				end
			end
		end
		return partial
	end

	local function restore()
		if not state.Active then return end
		state.Active = false
		if targetConnection then
			targetConnection:Disconnect()
			targetConnection = nil
		end
		current = nil
		local camera = gameCamera
		if camera then
			state.Applying = true
			pcall(function()
				camera.CameraSubject = humanoidOf(lplr) or oldSubject
			end)
			state.Applying = false
		end
		oldSubject = nil
	end

	Spectate = vape.Categories.World:CreateModule({
		Name = 'Spectate',
		Function = function(callback)
			if callback then
				local wanted = find(TargetBox.Value)
				if not (wanted and humanoidOf(wanted)) then
					wanted = candidates()[1]
				end
				if not wanted then
					notif('Spectate', 'There is nobody to watch right now.', 4, 'warning')
					Spectate:Toggle()
					return
				end
				oldSubject = gameCamera and gameCamera.CameraSubject or nil
				state.Active = true
				watch(wanted)

				Spectate:Clean(playersService.PlayerRemoving:Connect(function(player)
					if player == current then
						step(1)
					end
				end))
				if gameCamera then
					Spectate:Clean(gameCamera:GetPropertyChangedSignal('CameraSubject'):Connect(function()
						if state.Applying or state.Pending or not current then return end
						state.Pending = true
						task.delay(0.2, function()
							state.Pending = false
							apply()
						end)
					end))
				end
				Spectate:Clean(inputService.InputBegan:Connect(function(input)
					if not Keys.Enabled or inputService:GetFocusedTextBox() then return end
					if input.KeyCode == Enum.KeyCode.RightBracket then
						step(1)
					elseif input.KeyCode == Enum.KeyCode.LeftBracket then
						step(-1)
					end
				end))
			else
				restore()
			end
		end,
		ExtraText = function()
			return current and current.DisplayName or ''
		end,
		Tooltip = 'Moves your camera onto another player'
	})

	TargetBox = Spectate:CreateTextBox({
		Name = 'Player',
		Placeholder = 'name, or empty for the first player',
		Function = function(enter)
			if not enter or not Spectate.Enabled then return end
			local wanted = find(TargetBox.Value)
			if wanted then
				watch(wanted)
			elseif TargetBox.Value ~= '' then
				notif('Spectate', 'No player matches "'..TargetBox.Value..'".', 4, 'warning')
			end
		end,
		Tooltip = 'Username or display name, part of it is enough'
	})
	Spectate:CreateButton({
		Name = 'Next player',
		Function = function()
			step(1)
		end
	})
	Spectate:CreateButton({
		Name = 'Previous player',
		Function = function()
			step(-1)
		end
	})
	Keys = Spectate:CreateToggle({
		Name = 'Bracket keys',
		Default = true,
		Tooltip = 'Use ] and [ to change player while spectating'
	})
	EnemiesOnly = Spectate:CreateToggle({
		Name = 'Enemies only',
		Tooltip = 'Next and Previous skip your teammates'
	})

	vape:Clean(restore)
end)


--@aether-file Blatant/ClickTP.lua
run(function()
	local ClickTP
	local Mode
	local Key
	local Range
	local Speed
	local rayCheck = RaycastParams.new()
	rayCheck.FilterType = Enum.RaycastFilterType.Exclude
	rayCheck.RespectCanCollide = true
	local overlapCheck = OverlapParams.new()
	overlapCheck.FilterType = Enum.RaycastFilterType.Exclude
	overlapCheck.RespectCanCollide = true
	local active

	local keys = {
		['Left Control'] = Enum.KeyCode.LeftControl,
		['Left Alt'] = Enum.KeyCode.LeftAlt,
		['Left Shift'] = Enum.KeyCode.LeftShift
	}

	local function stop()
		if active then
			active:Cancel()
			active = nil
		end
	end

	local function landing(hit, character)
		local root = character.RootPart
		local height = character.HipHeight or (root.Size.Y * 0.5 + 2)
		if hit.Normal.Y > 0.5 then
			return hit.Position + Vector3.new(0, height, 0)
		end
		local out = math.max(root.Size.X, root.Size.Z) * 0.5 + 0.5
		return hit.Position + hit.Normal * out + Vector3.new(0, hit.Normal.Y < -0.5 and -height or 0, 0)
	end

	local function fits(position, character)
		local root = character.RootPart
		overlapCheck.FilterDescendantsInstances = {character.Character, gameCamera}
		local size = Vector3.new(math.max(root.Size.X * 0.8, 1), math.max(root.Size.Y * 0.9, 1.5), math.max(root.Size.Z * 0.8, 1))
		for _, part in workspace:GetPartBoundsInBox(CFrame.new(position), size, overlapCheck) do
			if part.CanCollide then
				return false
			end
		end
		return true
	end

	local function teleport()
		if not entitylib.isAlive then return end
		local character = entitylib.character
		local root = character.RootPart
		if not isnetworkowner(root) then return end

		local mouse = inputService:GetMouseLocation()
		local ray = gameCamera:ViewportPointToRay(mouse.X, mouse.Y)
		rayCheck.FilterDescendantsInstances = {character.Character, gameCamera}
		local hit = workspace:Raycast(ray.Origin, ray.Direction * 5000, rayCheck)
		if not hit then
			notif('ClickTP', 'Nothing to land on there.', 3, 'warning')
			return
		end

		local target = landing(hit, character)
		local distance = (target - root.Position).Magnitude
		if distance > Range.Value then
			notif('ClickTP', 'That is '..math.floor(distance)..' studs away, further than the '..Range.Value..' stud range.', 3, 'warning')
			return
		end
		if not fits(target, character) then
			target += Vector3.new(0, 1.5, 0)
			if not fits(target, character) then
				notif('ClickTP', 'There is no room to stand there.', 3, 'warning')
				return
			end
		end

		stop()
		local goal = CFrame.new(target) * root.CFrame.Rotation
		if Mode.Value == 'Tween' then
			local played = tweenService:Create(root, TweenInfo.new(math.max(distance / Speed.Value, 0.05), Enum.EasingStyle.Linear), {
				CFrame = goal
			})
			active = played
			played.Completed:Once(function()
				if active == played then
					active = nil
				end
				if root.Parent then
					root.AssemblyLinearVelocity = Vector3.zero
				end
			end)
			played:Play()
		else
			root.CFrame = goal
			root.AssemblyLinearVelocity = Vector3.zero
		end
	end

	ClickTP = vape.Categories.Blatant:CreateModule({
		Name = 'ClickTP',
		Function = function(callback)
			if callback then
				ClickTP:Clean(inputService.InputBegan:Connect(function(input)
					if input.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
					local key = keys[Key.Value]
					if key and not inputService:IsKeyDown(key) then return end
					if not canClick() then return end
					teleport()
				end))
				ClickTP:Clean(stop)
			else
				stop()
			end
		end,
		ExtraText = function()
			return Mode.Value
		end,
		Tooltip = 'Teleports you to where you click'
	})
	Mode = ClickTP:CreateDropdown({
		Name = 'Mode',
		List = {'Instant', 'Tween'},
		Function = function(value)
			if Speed and Speed.Object then
				Speed.Object.Visible = value == 'Tween'
			end
		end,
		Tooltip = 'Instant - you are there on the same frame\nTween - glides you there at the chosen speed'
	})
	Speed = ClickTP:CreateSlider({
		Name = 'Tween speed',
		Min = 10,
		Max = 500,
		Default = 100,
		Darker = true,
		Visible = false,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end,
		Tooltip = 'How fast Tween mode moves you'
	})
	Key = ClickTP:CreateDropdown({
		Name = 'Hold key',
		List = {'Left Control', 'Left Alt', 'Left Shift', 'None'},
		Tooltip = 'Key to hold while you click'
	})
	Range = ClickTP:CreateSlider({
		Name = 'Range',
		Min = 10,
		Max = 1000,
		Default = 300,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end,
		Tooltip = 'Clicks further away than this are ignored'
	})
end)


--@aether-file Blatant/AutoObby.lua
run(function()
	local AutoObby
	local Delay
	local Skip
	local Notify
	local collection = cloneref(game:GetService('CollectionService'))
	local NUMBER_KEYS = {'Stage', 'Checkpoint', 'CheckpointNumber', 'StageNumber', 'Order', 'Index', 'Number', 'Level', 'Id', 'ID'}
	local STAT_NAMES = {'stage', 'stages', 'checkpoint', 'checkpoints', 'cp', 'level', 'levels'}
	local BAD = {'kill', 'lava', 'death', 'spawner', 'backstage', 'respawnbutton', 'skip'}
	local BUDGET = 0.006
	local run_id = 0

	local function say(text, kind)
		if Notify.Enabled then
			notif('AutoObby', text, 4, kind)
		end
	end

	local function bad(lower)
		for _, word in BAD do
			if lower:find(word, 1, true) then return true end
		end
		return false
	end

	local function groupWord(lower)
		if bad(lower) then return false end
		return lower:find('checkpoint', 1, true) or lower:find('check point', 1, true) or lower:find('stage', 1, true)
			or lower:find('spawn', 1, true) or lower:find('level', 1, true) or lower:find('^cps?$') ~= nil
	end

	local function itemWord(lower)
		if bad(lower) then return false end
		return lower:find('checkpoint', 1, true) or lower:find('check point', 1, true) or lower:find('spawnpoint', 1, true)
			or lower:find('^cp[%s_%-]*%d+$') ~= nil or lower:find('^stage[%s_%-]*%d+') ~= nil or lower:find('^level[%s_%-]*%d+') ~= nil
	end

	local function numberFromName(name)
		local digits = name:match('(%d+)%D*$')
		return digits and tonumber(digits) or nil
	end

	local function numberOf(inst)
		for _, key in NUMBER_KEYS do
			local value = tonumber(inst:GetAttribute(key))
			if value then return value end
			local child = inst:FindFirstChild(key)
			if child and child:IsA('ValueBase') then
				value = tonumber(child.Value)
				if value then return value end
			end
		end
		local value = numberFromName(inst.Name)
		if value then return value end
		local parent = inst.Parent
		for _ = 1, 2 do
			if not parent or parent == workspace then break end
			value = numberFromName(parent.Name)
			if value then return value end
			parent = parent.Parent
		end
		return nil
	end

	local function targetOf(inst)
		if inst:IsA('BasePart') then return inst end
		local spawnPad, named, touching, first
		for _, part in inst:GetDescendants() do
			if part:IsA('BasePart') then
				first = first or part
				if part:IsA('SpawnLocation') then
					spawnPad = spawnPad or part
				elseif itemWord(part.Name:lower()) or part.Name:lower():find('spawn', 1, true) or part.Name:lower():find('touch', 1, true) then
					named = named or part
				elseif part:FindFirstChildOfClass('TouchTransmitter') then
					touching = touching or part
				end
			end
		end
		return spawnPad or named or touching or (inst:IsA('Model') and inst.PrimaryPart) or first
	end

	local function groupOf(inst)
		local parent = inst.Parent
		for _ = 1, 3 do
			if not parent or parent == workspace then break end
			if groupWord(parent.Name:lower()) then return parent end
			parent = parent.Parent
		end
		return inst.Parent or workspace
	end

	local function playerOwned(inst)
		local model = inst:FindFirstAncestorOfClass('Model')
		while model do
			if model:FindFirstChildOfClass('Humanoid') then return true end
			model = model:FindFirstAncestorOfClass('Model')
		end
		return false
	end

	local function scan(mine, scope)
		local found, seen = {}, {}
		local function add(inst, weight, tagged)
			local part = targetOf(inst)
			if not part or seen[part] or playerOwned(part) then return end
			seen[part] = true
			table.insert(found, {
				Part = part,
				Number = numberOf(inst),
				Weight = weight,
				Tagged = tagged,
				Group = groupOf(inst)
			})
		end
		for _, tag in collection:GetAllTags() do
			local lower = tag:lower()
			if not bad(lower) and (lower:find('checkpoint', 1, true) or lower:find('stage', 1, true) or lower == 'cp') then
				for _, inst in collection:GetTagged(tag) do
					if inst:IsDescendantOf(workspace) then
						add(inst, 4, true)
					end
				end
			end
		end
		local started = os.clock()
		for _, inst in (scope or workspace):GetDescendants() do
			if os.clock() - started > BUDGET then
				task.wait()
				if mine ~= run_id then return nil end
				started = os.clock()
			end
			local parent = inst.Parent
			local isPart = inst:IsA('BasePart')
			if parent and (isPart or inst:IsA('Model')) then
				local lower = inst.Name:lower()
				if inst:IsA('SpawnLocation') then
					if not bad(lower) then
						add(inst, 3)
					end
				elseif itemWord(lower) then
					add(inst, isPart and 3 or 2)
				elseif parent ~= workspace and groupWord(parent.Name:lower()) then
					add(inst, 1)
				end
			end
		end
		return found
	end

	local function choose(found)
		local tagged = {}
		for _, entry in found do
			if entry.Tagged then
				table.insert(tagged, entry)
			end
		end
		if #tagged >= 2 then
			found = tagged
		end
		local groups = {}
		for _, entry in found do
			local group = groups[entry.Group]
			if not group then
				group = {Numbers = {}, Count = 0, Entries = {}}
				groups[entry.Group] = group
			end
			table.insert(group.Entries, entry)
			if entry.Number then
				local old = group.Numbers[entry.Number]
				if not old then
					group.Count += 1
				end
				if not old or entry.Weight > old.Weight then
					group.Numbers[entry.Number] = entry
				end
			end
		end
		local best
		for _, group in groups do
			if not best or group.Count > best.Count then
				best = group
			end
		end
		if best and best.Count >= 2 then
			local list = {}
			for _, entry in best.Numbers do
				table.insert(list, entry)
			end
			table.sort(list, function(a, b)
				return a.Number < b.Number
			end)
			return list, true
		end
		local strong = {}
		for _, entry in found do
			if entry.Weight >= 2 then
				table.insert(strong, entry)
			end
		end
		local pool = #strong >= 1 and strong or found
		table.clear(groups)
		return pool, false
	end

	local function nearestOrder(pool, from)
		local left, list = table.clone(pool), {}
		while #left > 0 do
			local best, dist = 1, math.huge
			for i, entry in left do
				local mag = (entry.Part.Position - from).Magnitude
				if mag < dist then
					best, dist = i, mag
				end
			end
			local entry = table.remove(left, best)
			table.insert(list, entry)
			from = entry.Part.Position
		end
		return list
	end

	local function stat()
		local holder = lplr:FindFirstChild('leaderstats')
		for _, name in STAT_NAMES do
			if holder then
				for _, value in holder:GetChildren() do
					if value:IsA('ValueBase') and value.Name:lower() == name then
						local number = tonumber(value.Value)
						if number then return number end
					end
				end
			end
			for key, value in lplr:GetAttributes() do
				if key:lower() == name and tonumber(value) then
					return tonumber(value)
				end
			end
		end
		return nil
	end

	local function signature()
		return tostring(stat())..'|'..tostring(lplr.RespawnLocation)..'|'..tostring(lplr.Team)
	end

	local function halfHeight(part)
		local cf, size = part.CFrame, part.Size
		return (math.abs(cf.RightVector.Y) * size.X + math.abs(cf.UpVector.Y) * size.Y + math.abs(cf.LookVector.Y) * size.Z) / 2
	end

	local function moveTo(part)
		if not (entitylib.isAlive and part.Parent) then return end
		local root = entitylib.character.RootPart
		local position = part.Position
		if part.CanCollide then
			position += Vector3.new(0, halfHeight(part) + entitylib.character.HipHeight - 0.25, 0)
		end
		root.CFrame = CFrame.new(position) * root.CFrame.Rotation
		root.AssemblyLinearVelocity = Vector3.zero
		if firetouchinterest then
			pcall(firetouchinterest, root, part, 0)
			task.defer(pcall, firetouchinterest, root, part, 1)
		end
	end

	local function moveToSpot(position)
		if not entitylib.isAlive then return end
		pcall(function()
			lplr:RequestStreamAroundAsync(position)
		end)
		if not entitylib.isAlive then return end
		local root = entitylib.character.RootPart
		root.CFrame = CFrame.new(position + Vector3.new(0, entitylib.character.HipHeight + 1, 0)) * root.CFrame.Rotation
		root.AssemblyLinearVelocity = Vector3.zero
	end

	local function visit(entry, mine)
		local part = entry.Part
		local before = signature()
		local known = stat() ~= nil or part:IsA('SpawnLocation')
		moveTo(part)
		local start = os.clock()
		local retried = false
		repeat
			task.wait(0.05)
			if mine ~= run_id then return end
			if not entitylib.isAlive then
				repeat
					task.wait(0.2)
					if mine ~= run_id then return end
				until entitylib.isAlive
				moveTo(part)
				start = os.clock()
			end
			local elapsed = os.clock() - start
			if not part.CanCollide then
				moveTo(part)
			elseif not retried and known and elapsed >= math.max(Delay.Value, 0.6) and signature() == before then
				retried = true
				moveTo(part)
			end
			local moved = signature() ~= before
		until elapsed >= Delay.Value and (moved or not known or elapsed >= Delay.Value + 1.5)
		return signature() ~= before
	end

	local function keyOf(entry)
		return entry.Number or entry.Part
	end

	AutoObby = vape.Categories.Blatant:CreateModule({
		Name = 'AutoObby',
		Function = function(callback)
			run_id += 1
			if not callback then return end
			local mine = run_id
			local function finish(text, kind)
				if mine ~= run_id then return end
				say(text, kind)
				task.defer(function()
					if mine == run_id and AutoObby.Enabled then
						AutoObby:Toggle()
					end
				end)
			end
			AutoObby:Clean(task.spawn(function()
				local visited, reached = {}, 0
				local ok, err = pcall(function()
				while not entitylib.isAlive do
					task.wait(0.2)
					if mine ~= run_id then return end
				end
				local announced, scope, missed = false, nil, 0
				while true do
					local found = scan(mine, scope)
					if not found then return end
					if #found == 0 and not announced then
						return finish('No checkpoints found here', 'warning')
					end
					local list, numbered = choose(found)
					if not numbered then
						list = nearestOrder(list, entitylib.character.RootPart.Position)
					end
					local done = numbered and Skip.Enabled and stat() or nil
					local pending = {}
					for _, entry in list do
						if not visited[keyOf(entry)] and not (done and entry.Number <= done) then
							entry.Position = entry.Part.Position
							table.insert(pending, entry)
						end
					end
					if #pending == 0 then
						if not scope then break end
						scope = nil
						if missed >= 3 then break end
						missed += 1
					else
						missed = 0
						if not announced then
							announced = true
							say(('Found %d checkpoints'):format(#pending))
						end
						if numbered and workspace.StreamingEnabled and pending[1].Group ~= workspace then
							scope = pending[1].Group
						end
						for _, entry in pending do
							if not entry.Part.Parent then
								moveToSpot(entry.Position)
								task.wait(0.3)
								if mine ~= run_id then return end
								break
							end
							visited[keyOf(entry)] = true
							visit(entry, mine)
							if mine ~= run_id then return end
							reached += 1
						end
					end
				end
				if reached == 0 then
					finish('Every checkpoint is already done')
				else
					finish(('Finished, visited %d checkpoints'):format(reached))
				end
				end)
				if not ok then
					warn('[AetherV2] AutoObby: '..tostring(err))
					finish('Stopped because of an error, see the console', 'warning')
				end
			end))
		end,
		Tooltip = 'Teleports you to every checkpoint in order until none are left'
	})
	Delay = AutoObby:CreateSlider({
		Name = 'Delay',
		Min = 0.1,
		Max = 3,
		Default = 0.5,
		Decimal = 10,
		Suffix = 's',
		Tooltip = 'How long to stay on each checkpoint'
	})
	Skip = AutoObby:CreateToggle({
		Name = 'Skip finished',
		Default = true,
		Tooltip = 'Skips checkpoints you have already reached'
	})
	Notify = AutoObby:CreateToggle({
		Name = 'Notify',
		Default = true,
		Tooltip = 'Tells you how many checkpoints it found and when it is done'
	})
end)


--@aether-file Blatant/NoSlide.lua
run(function()
	local NoSlide
	local Limit
	local rayCheck = RaycastParams.new()
	local rayCheckF1, rayCheckF2 = false, false
	rayCheck.FilterType = Enum.RaycastFilterType.Exclude
	rayCheck.RespectCanCollide = true
	local character

	local function gripOf(hit)
		local part = hit.Instance
		local custom = part:IsA('BasePart') and part.CustomPhysicalProperties
		if custom then return custom.Friction end
		return PhysicalProperties.new(hit.Material).Friction
	end

	NoSlide = vape.Categories.Blatant:CreateModule({
		Name = 'NoSlide',
		Function = function(callback)
			if callback then
				NoSlide:Clean(runService.PreSimulation:Connect(function()
					if not entitylib.isAlive then return end
					local humanoid = entitylib.character.Humanoid
					if humanoid.FloorMaterial == Enum.Material.Air or humanoid.Sit or humanoid.PlatformStand then return end
					local root = entitylib.character.RootPart
					if character ~= lplr.Character then
						character = lplr.Character
						if rayCheckF1 ~= character or rayCheckF2 ~= gameCamera then
							rayCheckF1, rayCheckF2 = character, gameCamera
							rayCheck.FilterDescendantsInstances = {character, gameCamera}
						end
					end
					local hit = workspace:Raycast(root.Position, Vector3.new(0, -(entitylib.character.HipHeight + root.Size.Y / 2 + 2), 0), rayCheck)
					if not (hit and gripOf(hit) < Limit.Value) then return end
					local floor = hit.Instance:IsA('BasePart') and hit.Instance:GetVelocityAtPosition(hit.Position) or Vector3.zero
					local want = humanoid.MoveDirection * humanoid.WalkSpeed + floor
					local now = root.AssemblyLinearVelocity
					if now.X ~= want.X or now.Z ~= want.Z then
						root.AssemblyLinearVelocity = Vector3.new(want.X, now.Y, want.Z)
					end
				end))
			end
		end,
		Tooltip = 'Stops you sliding on slippery floors like ice'
	})
	Limit = NoSlide:CreateSlider({
		Name = 'Slippery below',
		Min = 0.05,
		Max = 0.5,
		Default = 0.15,
		Decimal = 100,
		Tooltip = 'Floors with less grip than this count as slippery'
	})
end)


--@aether-file Utility/ForceShiftLock.lua
run(function()
	local ForceShiftLock
	local Mode
	local Key
	local OFFSET = Vector3.new(1.75, 0, 0)
	local KEYS = {
		Ctrl = {Enum.KeyCode.LeftControl, Enum.KeyCode.RightControl},
		['Left Shift'] = {Enum.KeyCode.LeftShift}
	}
	local BIND = 'AetherForceShiftLock'
	local locked = false
	local nativeLock, humanoidState, clickgui

	local function menuOpen()
		if not (clickgui and clickgui.Parent) then
			clickgui = vape.gui and vape.gui:FindFirstChild('ClickGui', true)
		end
		return clickgui and clickgui.Visible
	end

	local function releaseHumanoid()
		if humanoidState then
			local humanoid = humanoidState.Humanoid
			if humanoid and humanoid.Parent then
				humanoid.AutoRotate = humanoidState.AutoRotate
				if humanoid.CameraOffset == humanoidState.Applied then
					humanoid.CameraOffset = humanoidState.Offset
				end
			end
			humanoidState = nil
		end
	end

	local function release()
		releaseHumanoid()
		if inputService.MouseBehavior == Enum.MouseBehavior.LockCenter then
			inputService.MouseBehavior = Enum.MouseBehavior.Default
		end
	end

	local function step()
		if not locked or not entitylib.isAlive or menuOpen() then
			if humanoidState then
				release()
			end
			return
		end
		local humanoid = entitylib.character.Humanoid
		if humanoidState and humanoidState.Humanoid ~= humanoid then
			humanoidState = nil
		end
		if not humanoidState then
			local autoRotate = humanoid.AutoRotate
			local facing = vape.KillauraFacing
			if facing and facing.Humanoid == humanoid then autoRotate = facing.AutoRotate end
			humanoidState = {Humanoid = humanoid, AutoRotate = autoRotate, Offset = humanoid.CameraOffset}
		end
		inputService.MouseBehavior = Enum.MouseBehavior.LockCenter
		local firstPerson = (gameCamera.Focus.Position - gameCamera.CFrame.Position).Magnitude < 1
		local applied = firstPerson and humanoidState.Offset or OFFSET
		humanoidState.Applied = applied
		if humanoid.CameraOffset ~= applied then
			humanoid.CameraOffset = applied
		end
		if humanoid.Sit or humanoid.PlatformStand then
			if not humanoid.AutoRotate then
				humanoid.AutoRotate = true
			end
			return
		end
		-- Keep mouse lock and shoulder offset, but let active aura facing own rotation.
		local facing = vape.KillauraFacing
		if facing and facing.Humanoid == humanoid then return end
		if humanoid.AutoRotate then
			humanoid.AutoRotate = false
		end
		local look = gameCamera.CFrame.LookVector
		local flat = Vector3.new(look.X, 0, look.Z)
		if flat.Magnitude > 0.01 then
			local root = entitylib.character.RootPart
			root.CFrame = CFrame.lookAt(root.Position, root.Position + flat)
		end
	end

	ForceShiftLock = vape.Categories.Utility:CreateModule({
		Name = 'ForceShiftLock',
		Function = function(callback)
			if callback then
				nativeLock = lplr.DevEnableMouseLock
				lplr.DevEnableMouseLock = false
				ForceShiftLock:Clean(lplr:GetPropertyChangedSignal('DevEnableMouseLock'):Connect(function()
					if lplr.DevEnableMouseLock then
						lplr.DevEnableMouseLock = false
					end
				end))
				if Mode.Value == 'Force enable' then
					locked = true
					ForceShiftLock:Clean(inputService.InputBegan:Connect(function(input)
						if inputService:GetFocusedTextBox() then return end
						if table.find(KEYS[Key.Value], input.KeyCode) then
							locked = not locked
						end
					end))
					runService:BindToRenderStep(BIND, Enum.RenderPriority.Camera.Value + 1, step)
					ForceShiftLock:Clean(function()
						pcall(function()
							runService:UnbindFromRenderStep(BIND)
						end)
					end)
				end
			else
				locked = false
				release()
				if nativeLock ~= nil then
					lplr.DevEnableMouseLock = nativeLock
					nativeLock = nil
				end
			end
		end,
		Tooltip = 'Forces shift lock on or off, even where the game does not allow it'
	})
	Mode = ForceShiftLock:CreateDropdown({
		Name = 'Mode',
		List = {'Force enable', 'Force disable'},
		Function = function()
			if ForceShiftLock.Enabled then
				ForceShiftLock:Toggle()
				ForceShiftLock:Toggle()
			end
		end,
		Tooltip = 'Force enable - shift lock is available and starts on\nForce disable - shift lock stays off'
	})
	Key = ForceShiftLock:CreateDropdown({
		Name = 'Key',
		List = {'Ctrl', 'Left Shift'},
		Visible = function()
			return Mode.Value == 'Force enable'
		end,
		Tooltip = 'Key that turns shift lock on and off'
	})
end)


--@aether-file Utility/AntiFling.lua
run(function()
	local AntiFling
	local NoCollide
	local Range
	local Guard
	local Limit
	local NoRagdoll
	local IN_BEDWARS = game.GameId == 2619619496
	local RAGDOLL_STATES = {Enum.HumanoidStateType.FallingDown, Enum.HumanoidStateType.Ragdoll}
	local changed = setmetatable({}, {__mode = 'k'})
	local partCache = setmetatable({}, {__mode = 'k'})
	local safe, safeAt, lastNotice = nil, 0, 0

	local function partsOf(character)
		local entry = partCache[character]
		local now = os.clock()
		if entry and now - entry.At < 1 then
			return entry.Parts
		end
		local parts = {}
		for _, part in character:GetDescendants() do
			if part:IsA('BasePart') then
				table.insert(parts, part)
			end
		end
		partCache[character] = {Parts = parts, At = now}
		return parts
	end

	local function restoreCollisions()
		for part in changed do
			pcall(function()
				part.CanCollide = true
			end)
		end
		table.clear(changed)
	end

	local function dropCollisions()
		if not entitylib.isAlive then return end
		local origin = entitylib.character.RootPart.Position
		local range = Range.Value
		for _, ent in entitylib.List do
			local root = ent.Player and ent.RootPart
			if root and root.Parent and ent.Character and (root.Position - origin).Magnitude <= range then
				for _, part in partsOf(ent.Character) do
					if part.CanCollide then
						part.CanCollide = false
						changed[part] = true
					end
				end
			end
		end
	end

	local function guard()
		if not entitylib.isAlive then
			safe = nil
			return
		end
		local root = entitylib.character.RootPart
		if not isnetworkowner(root) then return end
		local now = os.clock()
		local speed = root.AssemblyLinearVelocity.Magnitude
		local spin = root.AssemblyAngularVelocity.Magnitude
		local spinbot = vape.Modules.SpinBot
		local spinning = spin > 60 and not (spinbot and spinbot.Enabled)

		if speed > Limit.Value or spinning then
			root.AssemblyLinearVelocity = Vector3.zero
			root.AssemblyAngularVelocity = Vector3.zero
			if safe and now - safeAt < 3 then
				root.CFrame = safe
			end
			if now - lastNotice > 3 then
				lastNotice = now
				notif('AntiFling', 'Stopped a fling.', 3, 'warning')
			end
		elseif speed < Limit.Value * 0.5 and now - safeAt > 0.2 then
			safe, safeAt = root.CFrame, now
		end
	end

	local function setRagdoll(humanoid, enabled)
		if not humanoid then return end
		for _, state in RAGDOLL_STATES do
			pcall(humanoid.SetStateEnabled, humanoid, state, enabled)
		end
		if not enabled and table.find(RAGDOLL_STATES, humanoid:GetState()) then
			humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
		end
	end

	local function applyRagdoll()
		if entitylib.isAlive then
			setRagdoll(entitylib.character.Humanoid, not (AntiFling.Enabled and NoRagdoll.Enabled and not IN_BEDWARS))
		end
	end

	AntiFling = vape.Categories.Utility:CreateModule({
		Name = 'AntiFling',
		Function = function(callback)
			applyRagdoll()
			if callback then
				AntiFling:Clean(entitylib.Events.LocalAdded:Connect(function(char)
					if NoRagdoll.Enabled and not IN_BEDWARS then
						setRagdoll(char.Humanoid, false)
					end
				end))
				safe, safeAt = nil, 0
				AntiFling:Clean(runService.Stepped:Connect(function()
					if NoCollide.Enabled then
						dropCollisions()
					end
				end))
				AntiFling:Clean(runService.Heartbeat:Connect(function()
					if Guard.Enabled then
						guard()
					end
				end))
			else
				restoreCollisions()
				safe = nil
			end
		end,
		Tooltip = 'Stops other players flinging you and stops you being ragdolled'
	})
	NoRagdoll = AntiFling:CreateToggle({
		Name = 'Stop ragdoll',
		Default = true,
		Visible = not IN_BEDWARS,
		Function = function()
			if AntiFling and AntiFling.Enabled and NoRagdoll then
				applyRagdoll()
			end
		end,
		Tooltip = 'Stops you being ragdolled'
	})
	NoCollide = AntiFling:CreateGroup({
		Name = 'No player collisions',
		Default = true,
		Function = function(callback)
			if not callback then
				restoreCollisions()
			end
		end,
		Tooltip = 'Stops nearby players touching you'
	})
	Range = NoCollide:CreateSlider({
		Name = 'Range',
		Min = 5,
		Max = 60,
		Default = 20,
		Darker = true,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end,
		Tooltip = 'How close a player has to be before their collisions are switched off'
	})
	Guard = AntiFling:CreateGroup({
		Name = 'Speed guard',
		Default = true,
		Tooltip = 'Stops you being thrown faster than normal'
	})
	Limit = Guard:CreateSlider({
		Name = 'Speed limit',
		Min = 100,
		Max = 1000,
		Default = 300,
		Darker = true,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end,
		Tooltip = 'Speed that counts as being flung'
	})

	vape:Clean(restoreCollisions)
end)


--@aether-file Legit/ServerInfo.lua
run(function()
    local ServerInfo
    local Uptime
    local label

    local function uptimeText()
	local seconds = math.max(math.floor(workspace.DistributedGameTime), 0)
	local hours, minutes = seconds // 3600, (seconds % 3600) // 60
	if hours > 0 then
		return string.format('%dh %02dm', hours, minutes)
	end
	return string.format('%dm %02ds', minutes, seconds % 60)
    end

    ServerInfo = vape.Categories.Legit:CreateModule({
	Name = 'ServerInfo',
	Category = 'Hud',
	Function = function(callback)
		if callback then
			local lastText
			repeat
				local text = #playersService:GetPlayers()..'/'..playersService.MaxPlayers..' players'
				if Uptime.Enabled then
					text ..= ' | '..uptimeText()
				end
				if text ~= lastText then
					lastText = text
					label.Text = text
				end
				task.wait(1)
			until not ServerInfo.Enabled
		end
	end,
	Size = UDim2.fromOffset(180, 41),
	Tooltip = 'Shows the player count and how long the server has run',
    })
    ServerInfo:CreateFont({
	Name = 'Font',
	Blacklist = 'Gotham',
	Function = function(val)
		label.FontFace = val
	end,
    })
    ServerInfo:CreateColorSlider({
	Name = 'Colour',
	DefaultValue = 0,
	DefaultOpacity = 0.5,
	Function = function(hue, sat, val, opacity)
		label.BackgroundColor3 = Color3.fromHSV(hue, sat, val)
		label.BackgroundTransparency = 1 - opacity
	end,
    })
    Uptime = ServerInfo:CreateToggle({
	Name = 'Server age',
	Default = true,
	Tooltip = 'Adds how long the server has been running',
    })
    ServerInfo:CreateButton({
	Name = 'Copy server ID',
	Tooltip = 'Copies this server\'s ID so a friend can join',
	Function = function()
		local copied = setclipboard and pcall(setclipboard, game.JobId)
		notif('ServerInfo', copied and 'Server ID copied.' or 'Your executor cannot copy to the clipboard.', 4, copied and 'info' or 'warning')
	end,
    })
    label = Instance.new('TextLabel')
    label.Size = UDim2.fromScale(1, 1)
    label.BackgroundTransparency = 0.5
    label.TextSize = 15
    label.Font = Enum.Font.Gotham
    label.Text = '0/0 players'
    label.TextColor3 = Color3.new(1, 1, 1)
    label.BackgroundColor3 = Color3.new()
    label.Parent = ServerInfo.Children
    local corner = Instance.new('UICorner')
    corner.CornerRadius = UDim.new(0, 4)
    corner.Parent = label
end)


--@aether-file Legit/MotionBlur.lua
run(function()
	local Camera = gameCamera
	local Lighting = lightingService
	local RunService = runService
	local MotionBlur
	local Turning
	local Movement
	local Maximum
	local Smoothing
	local BedFight: boolean = game.GameId == 7534782259

	local function BlurAllowed(): boolean
		local Bypass = vape.Modules.AntiBanwave
		return not BedFight or (Bypass ~= nil and Bypass.Enabled)
	end

	MotionBlur = vape.Categories.Legit:CreateModule({
		Name = "MotionBlur",
		Function = function(Callback: boolean)
			if Callback then
				local Blur: BlurEffect?
				local function DropBlur()
					if Blur then
						local Index: number? = vape.BlurEffects and table.find(vape.BlurEffects, Blur)
						if Index then
							table.remove(vape.BlurEffects, Index)
						end
						Blur:Destroy()
						Blur = nil
					end
				end
				MotionBlur:Clean(DropBlur)

				local LastLook, LastPosition, Size = Camera.CFrame.LookVector, Camera.CFrame.Position, 0
				MotionBlur:Clean(RunService.RenderStepped:Connect(function(Delta: number)
					local CameraCFrame: CFrame = Camera.CFrame
					local Step: number = math.max(Delta, 1 / 240)
					local Turn: number = math.deg(math.acos(math.clamp(CameraCFrame.LookVector:Dot(LastLook), -1, 1))) / Step
					local Travel: number = (CameraCFrame.Position - LastPosition).Magnitude / Step
					LastLook, LastPosition = CameraCFrame.LookVector, CameraCFrame.Position

					local Target: number = math.min((Turn * Turning.Value * 0.002) + (Travel * Movement.Value * 0.002), Maximum.Value)
					Size += (Target - Size) * math.clamp(Step * Smoothing.Value, 0, 1)
					if not BlurAllowed() then
						DropBlur()
						return
					end
					if not Blur then
						Blur = Instance.new("BlurEffect")
						Blur.Size = 0
						Blur.Parent = Lighting
						vape.BlurEffects = vape.BlurEffects or {}
						table.insert(vape.BlurEffects, Blur)
					end
					if Blur.Size ~= Size then
						Blur.Size = Size
					end
				end))
			end
		end,
		Tooltip = "Blurs the screen when you turn and move fast"
	})

	Turning = MotionBlur:CreateSlider({
		Name = "Turn amount",
		Min = 0,
		Max = 10,
		Default = 4,
		Decimal = 10,
		Tooltip = "How much your camera turning adds to the blur"
	})
	Movement = MotionBlur:CreateSlider({
		Name = "Movement amount",
		Min = 0,
		Max = 10,
		Default = 2,
		Decimal = 10,
		Tooltip = "How much your own speed adds to the blur"
	})
	Maximum = MotionBlur:CreateSlider({
		Name = "Max blur",
		Min = 1,
		Max = 56,
		Default = 14
	})
	Smoothing = MotionBlur:CreateSlider({
		Name = "Smoothing",
		Min = 1,
		Max = 30,
		Default = 12,
		Tooltip = "How fast the blur catches up, lower trails behind for longer"
	})
end)


--@aether-file Legit/TimeChanger.lua
run(function()
	local TimeChanger
	local Value
	local old
	
	TimeChanger = vape.Categories.Legit:CreateModule({
		Name = 'TimeChanger',
		Category = 'Game',
		Function = function(callback)
			if callback then
				old = lightingService.TimeOfDay
				repeat
					local wanted = Value.Value..':00:00'
					if lightingService.TimeOfDay ~= wanted then
						lightingService.TimeOfDay = wanted
					end
					task.wait()
				until not TimeChanger.Enabled
			else
				lightingService.TimeOfDay = old
				old = nil
			end
		end,
		Tooltip = 'Changes the time of day'
	})
	
	Value = TimeChanger:CreateSlider({
		Name = 'Time',
		Min = 0,
		Max = 24,
		Function = function(val)
			if TimeChanger.Enabled then
				lightingService.TimeOfDay = val..':00:00'
			end
		end,
		Default = 12
	})
end)


--@aether-file Legit/TransparentCharacter.lua
run(function()
	local TransparentCharacter
	local Amount
	local originals = setmetatable({}, {__mode = 'k'})
	local watchedCharacter
	local descendantConnection

	local function desiredTransparency()
		return Amount.Value / 100
	end

	local function fade(obj)
		if not obj:IsA('BasePart') or obj.Name == 'HumanoidRootPart' or obj.Name == 'Hitbox' then return end
		local base = originals[obj]
		if base == nil then
			base = obj.Transparency
			if base >= 1 then return end
			originals[obj] = base
		end
		local value = math.max(base, desiredTransparency())
		if obj.Transparency ~= value then obj.Transparency = value end
	end

	local function applyTransparency(char)
		if not char or char ~= watchedCharacter or not Amount then return end
		for _, obj in char:GetDescendants() do
			fade(obj)
		end
	end

	local function restoreTransparency()
		for obj, value in originals do
			if obj.Parent then obj.Transparency = value end
		end
		table.clear(originals)
	end
	local function watchCharacter(char)
		if descendantConnection then
			descendantConnection:Disconnect()
			descendantConnection = nil
		end
		restoreTransparency()
		watchedCharacter = char
		applyTransparency(char)
		if char then
			descendantConnection = char.DescendantAdded:Connect(function(obj)
				if obj:IsA('BasePart') and char == watchedCharacter and TransparentCharacter.Enabled then
					task.defer(function()
						if obj.Parent and char == watchedCharacter and TransparentCharacter.Enabled then
							fade(obj)
						end
					end)
				end
			end)
		end
	end

	TransparentCharacter = vape.Categories.Legit:CreateModule({
		Name = 'TransparentCharacter',
		Tooltip = 'Makes your character see-through on your screen',
		Function = function(callback)
			if callback then
				watchCharacter(lplr.Character)
				TransparentCharacter:Clean(lplr.CharacterAdded:Connect(watchCharacter))
				
				
				
			else
				if descendantConnection then descendantConnection:Disconnect(); descendantConnection = nil end
				restoreTransparency()
				watchedCharacter = nil
			end
		end
	})
	Amount = TransparentCharacter:CreateSlider({
		Name = 'Transparency',
		Min = 0,
		Max = 100,
		Default = 50,
		Suffix = '%',
		Function = function()
			if TransparentCharacter.Enabled then applyTransparency(lplr.Character) end
		end
	})
	TransparentCharacter:CreateButton({
		Name = 'Reset to default appearance',
		Tooltip = 'Makes your character fully visible again',
		Function = function()
			Amount:SetValue(0)
		end,
	})
end)


--@aether-file Render/PlayerOutline.lua
run(function()
    local outlines = {}
    local borrowed = {}
    local connections = {}

    local OutlineTargets
    local Colour

    local function currentColor(ent)
        return entitylib.getEntityColor(ent) or (Colour and Color3.fromHSV(Colour.Hue, Colour.Sat, Colour.Value)) or Color3.new(1, 1, 1)
    end

    local function shouldOutline(ent)
        if not OutlineTargets then return true end
        if ent.Player and not OutlineTargets.Players.Enabled then return false end
        if ent.NPC and not OutlineTargets.NPCs.Enabled then return false end
        return true
    end

    local function removeOutline(ent)
        local h = outlines[ent]
        if not h then return end
        outlines[ent] = nil
        if borrowed[ent] then
            borrowed[ent] = nil
            if h.Parent then h.OutlineTransparency = 1 end
            return
        end
        h:Destroy()
    end

    local function addOutline(ent)
        if not shouldOutline(ent) then removeOutline(ent) return end
        local char = ent.Character
        if not char then return end

        local existing = outlines[ent]
        local onBody = char:FindFirstChildOfClass('Highlight')
        if onBody and onBody ~= existing then
            if existing and not borrowed[ent] then existing:Destroy() end
            existing = onBody
            borrowed[ent] = onBody
        elseif not existing then
            existing = Instance.new('Highlight')
            existing.FillTransparency = 1
            existing.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
            existing.Adornee = char
            existing.Parent = coreGui
        end

        existing.OutlineColor = currentColor(ent)
        existing.OutlineTransparency = 0
        outlines[ent] = existing
    end

    local function refreshAll()
        for ent in outlines do
            if not shouldOutline(ent) then removeOutline(ent) end
        end
        for _, ent in entitylib.List do
            addOutline(ent)
        end
    end

    local PlayerOutline
    PlayerOutline = vape.Categories.Render:CreateModule({
        Name = 'PlayerOutline',
        Tooltip = 'Outlines every player',
        Function = function(enabled)
            if enabled then
                for _, ent in entitylib.List do
                    addOutline(ent)
                end

                connections[1] = entitylib.Events.EntityAdded:Connect(function(ent)
                    task.wait(0.5)
                    if not PlayerOutline.Enabled then return end
                    addOutline(ent)
                end)

                connections[2] = entitylib.Events.EntityRemoved:Connect(removeOutline)

                connections[3] = runService.Heartbeat:Connect(function()
                    for ent in outlines do
                        if not outlines[ent].Parent then removeOutline(ent) else addOutline(ent) end
                    end
                end)
            else
				for _, c in connections do pcall(c.Disconnect, c) end
				table.clear(connections)
				local tracked = {}
				for ent in outlines do table.insert(tracked, ent) end
				for _, ent in tracked do pcall(removeOutline, ent) end
                table.clear(outlines)
                table.clear(borrowed)
            end
        end
    })

    OutlineTargets = PlayerOutline:CreateTargets({
        Players = true,
        NPCs = true,
        Function = function()
            if PlayerOutline.Enabled then refreshAll() end
        end
    })

    Colour = PlayerOutline:CreateColorSlider({
        Name = 'Outline Colour',
        Function = function()
            for ent, outline in outlines do
                outline.OutlineColor = currentColor(ent)
            end
        end
    })
end)


--@aether-file Utility/Legless.lua
run(function()
	local Legless
	local Side
	local RemoveAccessories
	local originals = {}
	local legAttachments = {
		LeftAnkleAttachment = 'Left', LeftFootAttachment = 'Left', LeftKneeAttachment = 'Left',
		RightAnkleAttachment = 'Right', RightFootAttachment = 'Right', RightKneeAttachment = 'Right'
	}

	local function selected(name)
		return Side.Value == 'Both' or name:sub(1, #Side.Value) == Side.Value
	end

	local function hide(obj)
		if originals[obj] == nil then
			originals[obj] = obj.Transparency
			Legless:Clean(obj:GetPropertyChangedSignal('Transparency'):Connect(function()
				if Legless.Enabled and originals[obj] ~= nil and obj.Transparency ~= 1 then
					obj.Transparency = 1
				end
			end))
		end
		if obj.Transparency ~= 1 then obj.Transparency = 1 end
	end

	local function isLeg(obj)
		return obj:IsA('BasePart') and selected(obj.Name) and (obj.Name:find('Leg') or obj.Name:find('Foot')) ~= nil
	end

	local applyAccessories
	local function applyLegless(char)
		if not char then return end
		for _, obj in char:GetDescendants() do
			if isLeg(obj) then
				hide(obj)
			end
		end
		applyAccessories(char)
	end

	applyAccessories = function(char)
		if RemoveAccessories.Enabled then
			for _, acc in char:GetChildren() do
				if acc:IsA('Accessory') then
					local handle = acc:FindFirstChild('Handle')
					if handle then
						for _, attachment in handle:GetChildren() do
							if attachment:IsA('Attachment') and legAttachments[attachment.Name] and selected(legAttachments[attachment.Name]) then
								hide(handle)
								for _, texture in handle:GetChildren() do
									if texture:IsA('Decal') or texture:IsA('Texture') then hide(texture) end
								end
								break
							end
						end
					end
				end
			end
		end
	end

	local function restoreLegs()
		local saved = table.clone(originals)
		table.clear(originals)
		for obj, value in saved do
			if obj.Parent then obj.Transparency = value end
		end
	end
	local function watchCharacter(char)
		applyLegless(char)
		if char then
			local pending = false
			Legless:Clean(char.DescendantAdded:Connect(function(obj)
				if isLeg(obj) then
					hide(obj)
				elseif RemoveAccessories.Enabled and (obj:IsA('Accessory') or obj:IsA('Attachment') or obj.Name == 'Handle') and not pending then
					pending = true
					task.defer(function()
						pending = false
						applyAccessories(char)
					end)
				end
			end))
		end
	end

	Legless = vape.Categories.Utility:CreateModule({
		PerformanceModeBlacklisted = true,
		Name = 'Legless',
		Tooltip = 'Hides either or both legs',
		Function = function(callback)
			if callback then
				watchCharacter(lplr.Character)
				Legless:Clean(lplr.CharacterAdded:Connect(watchCharacter))
			else
				restoreLegs()
			end
		end
	})
	Side = Legless:CreateDropdown({
		Name = 'Legs',
		List = {'Both', 'Left', 'Right'},
		Function = function()
			if Legless.Enabled then restoreLegs(); applyLegless(lplr.Character) end
		end
	})
	RemoveAccessories = Legless:CreateToggle({
		Name = 'Remove Accessories',
		Function = function()
			if Legless.Enabled then restoreLegs(); applyLegless(lplr.Character) end
		end
	})
end)


--@aether-file Utility/Headless.lua
run(function()
	local Headless
	local headlessLoop = nil

	local headAttachments = {HatAttachment=true,HairAttachment=true,FaceFrontAttachment=true,FaceCenterAttachment=true,FaceBackAttachment=true}
	local removeAccs = false

	local function applyHeadless(char)
		if not char then return end
		local head = char:FindFirstChild("Head")
		if not head then return end
		if head.Transparency ~= 1 then head.Transparency = 1 end
		local face = head:FindFirstChild('face')
		if face and face:IsA("Decal") and face.Transparency ~= 1 then
			face.Transparency = 1
		end
		if removeAccs then
			for _, acc in ipairs(char:GetChildren()) do
				if acc:IsA("Accessory") then
					local handle = acc:FindFirstChild("Handle")
					if handle then
						for _, att in ipairs(handle:GetChildren()) do
							if att:IsA("Attachment") and headAttachments[att.Name] then
								if handle.Transparency ~= 1 then handle.Transparency = 1 end
								for _, d in ipairs(handle:GetChildren()) do
									if (d:IsA("Decal") or d:IsA("Texture")) and d.Transparency ~= 1 then d.Transparency = 1 end
								end
								break
							end
						end
					end
				end
			end
		end
	end

	Headless = vape.Categories.Utility:CreateModule({
		PerformanceModeBlacklisted = true,
		Name = 'Headless',
		Tooltip = 'Hides your head',
		Function = function(callback)
			if callback then
				if headlessLoop then task.cancel(headlessLoop) end
				headlessLoop = task.spawn(function()
					while Headless.Enabled do
						applyHeadless(lplr.Character)
						task.wait(0.25)
					end
				end)
				Headless:Clean(lplr.CharacterAdded:Connect(function(char)
					applyHeadless(char)
				end))
			else
				if headlessLoop then
					task.cancel(headlessLoop)
					headlessLoop = nil
				end
				local char = lplr.Character
				if char then
					local head = char:FindFirstChild("Head")
					if head then
						head.Transparency = 0
						local face = head:FindFirstChild('face')
						if face and face:IsA("Decal") then
							face.Transparency = 0
						end
					end
					for _, acc in ipairs(char:GetChildren()) do
						if acc:IsA("Accessory") then
							local handle = acc:FindFirstChild("Handle")
							if handle then
								handle.Transparency = 0
								for _, d in ipairs(handle:GetChildren()) do
									if d:IsA("Decal") or d:IsA("Texture") then d.Transparency = 0 end
								end
							end
						end
					end
				end
			end
		end,
		Default = false
	})

	Headless:CreateToggle({
		Name = "Remove Accessories",
		Default = false,
		Function = function(state)
			removeAccs = state
			if Headless.Enabled then
				applyHeadless(lplr.Character)
			end
		end
	})
end)


--@aether-file Render/AntiVision.lua
run(function()
	local AntiVision
	local Fog
	local FogRange
	local Atmosphere
	local Smoke
	local Boost
	local saved

	AntiVision = vape.Categories.Render:CreateModule({
		Name = 'AntiVision',
		Function = function(callback)
			if callback then
				local atmosphere = lightingService:FindFirstChildOfClass('Atmosphere')
				saved = {
					FogEnd = lightingService.FogEnd,
					FogStart = lightingService.FogStart,
					Brightness = lightingService.Brightness,
					Ambient = lightingService.Ambient,
					Density = atmosphere and atmosphere.Density,
					Haze = atmosphere and atmosphere.Haze
				}
				AntiVision:Clean(runService.Heartbeat:Connect(function()
					if Fog.Enabled then
						lightingService.FogEnd = FogRange.Value
						lightingService.FogStart = FogRange.Value - 10
					end
					if Atmosphere.Enabled then
						local current = lightingService:FindFirstChildOfClass('Atmosphere')
						if current then
							current.Density = 0
							current.Haze = 0
						end
					end
					if Smoke.Enabled then
						local effect = lightingService:FindFirstChild('SmokeColorCorrection')
						if effect and effect.Enabled then
							effect.Enabled = false
						end
					end
					if Boost.Enabled then
						lightingService.Brightness = 5
						lightingService.Ambient = Color3.fromRGB(150, 150, 150)
					end
				end))
			elseif saved then
				lightingService.FogEnd = saved.FogEnd
				lightingService.FogStart = saved.FogStart
				lightingService.Brightness = saved.Brightness
				lightingService.Ambient = saved.Ambient
				local atmosphere = lightingService:FindFirstChildOfClass('Atmosphere')
				if atmosphere and saved.Density then
					atmosphere.Density = saved.Density
					atmosphere.Haze = saved.Haze
				end
				saved = nil
			end
		end,
		Tooltip = 'Clears fog, haze and smoke so you can always see'
	})
	Fog = AntiVision:CreateGroup({
		Name = 'Remove fog',
		Default = true,
	})
	FogRange = Fog:CreateSlider({
		Name = 'Fog range',
		Min = 1000,
		Max = 200000,
		Default = 100000,
		Darker = true
	})
	Atmosphere = AntiVision:CreateToggle({
		Name = 'Clear atmosphere',
		Default = true
	})
	Smoke = AntiVision:CreateToggle({
		Name = 'No smoke',
		Default = true,
		Tooltip = 'Removes the smoke screen effect'
	})
	Boost = AntiVision:CreateToggle({Name = 'Boost lighting'})
end)


--@aether-file Render/GameThemes.lua
run(function()
	local GameThemes
	local Theme
	local saved, stash
	local made = {}
	local scene
	local rayCheck = RaycastParams.new()
	local themes = {
		Morning = {
			Lighting = {Ambient = Color3.new(0, 0, 0), Brightness = 3, ColorShift_Bottom = Color3.new(1, 1, 1), ColorShift_Top = Color3.new(0.972549, 0.537255, 0.152941), OutdoorAmbient = Color3.new(0, 0, 0), FogColor = Color3.new(0.752941, 0.752941, 0.752941), FogEnd = 100000, FogStart = 0, GlobalShadows = true, GeographicLatitude = 40, ExposureCompensation = 0.7, EnvironmentDiffuseScale = 1, EnvironmentSpecularScale = 1, ClockTime = 7, ShadowSoftness = 0.03},
			Children = {
				{'Sky', {CelestialBodiesShown = true, SunAngularSize = 5, MoonAngularSize = 1.5, SkyboxBk = 'rbxassetid://6973550206', SkyboxDn = 'rbxassetid://6973550815', SkyboxFt = 'rbxassetid://6973549125', SkyboxLf = 'rbxassetid://6973549670', SkyboxRt = 'rbxassetid://9089057892', SkyboxUp = 'rbxassetid://6973551204', StarCount = 5000, SunTextureId = 'rbxassetid://1084351190', MoonTextureId = 'rbxassetid://1075087760'}},
				{'Atmosphere', {Density = 0.325, Offset = 1, Color = Color3.new(0, 0, 0), Decay = Color3.new(0, 0, 0), Glare = 0, Haze = 0.05}},
				{'BloomEffect', {Enabled = true, Intensity = 1, Size = 56, Threshold = 2.9}},
				{'ColorCorrectionEffect', {Enabled = true, Brightness = 0, Contrast = 0.1, Saturation = 0.2, TintColor = Color3.new(1, 1, 1)}},
				{'SunRaysEffect', {Enabled = true, Intensity = 0.004, Spread = 0.04}},
			}
		},
		Sunset = {
			Lighting = {Ambient = Color3.new(0, 0, 0), Brightness = 1.5, ColorShift_Bottom = Color3.new(0, 0, 0), ColorShift_Top = Color3.new(0.666667, 0.533333, 0.321569), OutdoorAmbient = Color3.new(0, 0, 0), FogColor = Color3.new(0.752941, 0.752941, 0.752941), FogEnd = 100000, FogStart = 0, GlobalShadows = true, GeographicLatitude = 40, ExposureCompensation = 0.5, EnvironmentDiffuseScale = 1, EnvironmentSpecularScale = 1, ClockTime = 17.6, ShadowSoftness = 0.03},
			Children = {
				{'Sky', {CelestialBodiesShown = true, SunAngularSize = 5, MoonAngularSize = 1.5, SkyboxBk = 'rbxassetid://6973550206', SkyboxDn = 'rbxassetid://6973550815', SkyboxFt = 'rbxassetid://6973549125', SkyboxLf = 'rbxassetid://6973549670', SkyboxRt = 'rbxassetid://9089057892', SkyboxUp = 'rbxassetid://6973551204', StarCount = 5000, SunTextureId = 'rbxassetid://1084351190', MoonTextureId = 'rbxassetid://1075087760'}},
				{'Atmosphere', {Density = 0.35, Offset = 1, Color = Color3.new(0.490196, 0.247059, 0.45098), Decay = Color3.new(0.411765, 0.643137, 0.705882), Glare = 0, Haze = 0.05}},
				{'BloomEffect', {Enabled = true, Intensity = 1, Size = 56, Threshold = 2.9}},
				{'ColorCorrectionEffect', {Enabled = true, Brightness = 0, Contrast = 0.05, Saturation = 0.1, TintColor = Color3.new(1, 0.921569, 0.796078)}},
				{'SunRaysEffect', {Enabled = true, Intensity = 0.004, Spread = 0.04}},
			}
		},
		GoldenHour = {
			Lighting = {Ambient = Color3.new(0.133333, 0.137255, 0.145098), Brightness = 2.2, ColorShift_Bottom = Color3.new(0.713726, 0.713726, 0.713726), ColorShift_Top = Color3.new(0.956863, 0.952941, 0.886275), OutdoorAmbient = Color3.new(0.4, 0.34902, 0.321569), FogColor = Color3.new(0.752941, 0.752941, 0.752941), FogEnd = 100000, FogStart = 0, GlobalShadows = true, GeographicLatitude = 55, ExposureCompensation = 0.6, EnvironmentDiffuseScale = 0.5, EnvironmentSpecularScale = 0.75, ClockTime = 16.65, ShadowSoftness = 0.1},
			Children = {
				{'Atmosphere', {Density = 0.33, Offset = 0, Color = Color3.new(0.7843, 0.6667, 0.4235), Decay = Color3.new(0.3608, 0.2353, 0.0549), Glare = 0, Haze = 0}},
				{'BloomEffect', {Enabled = true, Intensity = 0.05, Size = 38, Threshold = 2}},
				{'ColorCorrectionEffect', {Enabled = true, Brightness = -0.04, Contrast = 0.4, Saturation = 0.1, TintColor = Color3.new(1, 0.941176, 0.878431)}},
				{'DepthOfFieldEffect', {Enabled = true, FarIntensity = 0.1, FocusDistance = 100, InFocusRadius = 50, NearIntensity = 0}},
				{'SunRaysEffect', {Enabled = true, Intensity = 0.022, Spread = 0.4}},
				{'Sky', {CelestialBodiesShown = false, SunAngularSize = 21, MoonAngularSize = 11, SkyboxBk = 'rbxassetid://600830446', SkyboxDn = 'rbxassetid://600831635', SkyboxFt = 'rbxassetid://600832720', SkyboxLf = 'rbxassetid://600886090', SkyboxRt = 'rbxassetid://600833862', SkyboxUp = 'rbxassetid://600835177', StarCount = 3000}},
			}
		},
		CherryBlossom = {
			Lighting = {Ambient = Color3.new(0.627451, 0.580392, 0.631373), Brightness = 8, ColorShift_Bottom = Color3.new(0.713726, 0.713726, 0.713726), ColorShift_Top = Color3.new(0.956863, 0.952941, 0.886275), OutdoorAmbient = Color3.new(0.552941, 0.529412, 0.576471), FogColor = Color3.new(0.752941, 0.752941, 0.752941), FogEnd = 100000, FogStart = 0, GlobalShadows = true, GeographicLatitude = 25, ExposureCompensation = 0.1, EnvironmentDiffuseScale = 0, EnvironmentSpecularScale = 0.75, ClockTime = 16.7, ShadowSoftness = 0.1},
			Children = {
				{'Atmosphere', {Density = 0.33, Offset = 0, Color = Color3.new(0.580392, 0.462745, 0.552941), Decay = Color3.new(0.866667, 0.768627, 0.909804), Glare = 0.2, Haze = 0}},
				{'BloomEffect', {Enabled = true, Intensity = 0.05, Size = 38, Threshold = 2}},
				{'ColorCorrectionEffect', {Enabled = true, Brightness = -0.04, Contrast = 0.3, Saturation = 0.1, TintColor = Color3.new(1, 0.937255, 1)}},
				{'DepthOfFieldEffect', {Enabled = true, FarIntensity = 0.1, FocusDistance = 100, InFocusRadius = 50, NearIntensity = 0}},
				{'SunRaysEffect', {Enabled = true, Intensity = 0.022, Spread = 0.4}},
				{'Sky', {CelestialBodiesShown = true, SunAngularSize = 21, MoonAngularSize = 11, SkyboxBk = 'rbxassetid://11555017034', SkyboxDn = 'rbxassetid://11555013415', SkyboxFt = 'rbxassetid://11555010145', SkyboxLf = 'rbxassetid://11555006545', SkyboxRt = 'rbxassetid://11555000712', SkyboxUp = 'rbxassetid://11554996247', StarCount = 3000}},
			}
		},
		Haze = {
			Lighting = {Ambient = Color3.new(0.211765, 0.219608, 0.231373), Brightness = 2.1, ColorShift_Bottom = Color3.new(0.713726, 0.713726, 0.713726), ColorShift_Top = Color3.new(0.956863, 0.952941, 0.886275), OutdoorAmbient = Color3.new(0.490196, 0.482353, 0.458824), FogColor = Color3.new(0.752941, 0.752941, 0.752941), FogEnd = 100000, FogStart = 0, GlobalShadows = true, GeographicLatitude = 55, ExposureCompensation = 0.6, EnvironmentDiffuseScale = 0.5, EnvironmentSpecularScale = 0.75, ClockTime = 7.6, ShadowSoftness = 0.1},
			Children = {
				{'Atmosphere', {Density = 0.3, Offset = 0, Color = Color3.new(1, 0.964706, 0.827451), Decay = Color3.new(0.654902, 0.627451, 0.576471), Glare = 0.25, Haze = 0.15}},
				{'BloomEffect', {Enabled = true, Intensity = 0.05, Size = 38, Threshold = 2}},
				{'ColorCorrectionEffect', {Enabled = true, Brightness = -0.06, Contrast = 0.33, Saturation = 0.1, TintColor = Color3.new(1, 0.941176, 0.878431)}},
				{'DepthOfFieldEffect', {Enabled = true, FarIntensity = 0.1, FocusDistance = 100, InFocusRadius = 50, NearIntensity = 0}},
				{'SunRaysEffect', {Enabled = true, Intensity = 0.022, Spread = 0.4}},
				{'Sky', {CelestialBodiesShown = true, SunAngularSize = 11, MoonAngularSize = 11, SkyboxBk = 'http://www.roblox.com/asset/?id=252760981', SkyboxDn = 'http://www.roblox.com/asset/?id=252763035', SkyboxFt = 'http://www.roblox.com/asset/?id=252761439', SkyboxLf = 'http://www.roblox.com/asset/?id=252760980', SkyboxRt = 'http://www.roblox.com/asset/?id=252760986', SkyboxUp = 'http://www.roblox.com/asset/?id=252762652', StarCount = 3000, SunTextureId = 'rbxassetid://1345009717', MoonTextureId = 'rbxasset://sky/moon.jpg'}},
			}
		},
		Foggy = {
			Lighting = {Ambient = Color3.new(0, 0, 0), Brightness = 1, ColorShift_Bottom = Color3.new(0, 0, 0), ColorShift_Top = Color3.new(0, 0, 0), OutdoorAmbient = Color3.new(0.431373, 0.431373, 0.431373), FogColor = Color3.new(0.521569, 0.521569, 0.521569), FogEnd = 300, FogStart = 15, GlobalShadows = true, GeographicLatitude = 23.5, ExposureCompensation = 0, EnvironmentDiffuseScale = 0.4, EnvironmentSpecularScale = 0.6, ClockTime = 12, ShadowSoftness = 0.07},
			Children = {
				{'BloomEffect', {Enabled = true, Intensity = 0.2, Size = 100, Threshold = 0.8}},
				{'ColorCorrectionEffect', {Enabled = true, Brightness = 0, Contrast = 0, Saturation = 0.4, TintColor = Color3.new(1, 1, 1)}},
				{'Sky', {CelestialBodiesShown = false, SkyboxBk = 'http://www.roblox.com/asset/?id=4514139911', SkyboxDn = 'http://www.roblox.com/asset/?id=4514139911', SkyboxFt = 'http://www.roblox.com/asset/?id=4514139911', SkyboxLf = 'http://www.roblox.com/asset/?id=4514139911', SkyboxRt = 'http://www.roblox.com/asset/?id=4514139911', SkyboxUp = 'http://www.roblox.com/asset/?id=4514139911', StarCount = 3000}},
				{'Atmosphere', {Density = 0.675, Offset = 0, Color = Color3.new(0.780392, 0.780392, 0.780392), Decay = Color3.new(0.454902, 0.454902, 0.454902), Glare = 4.95, Haze = 2.62}},
			}
		},
		LightSnow = {
			Lighting = {Ambient = Color3.new(0.15, 0.15, 0.15), Brightness = 1.7, ColorShift_Bottom = Color3.new(0, 0, 0), ColorShift_Top = Color3.new(0, 0, 0), OutdoorAmbient = Color3.new(0.68, 0.72, 0.78), FogColor = Color3.new(0.76, 0.8, 0.86), FogEnd = 850, FogStart = 35, GlobalShadows = true, GeographicLatitude = 23.5, ExposureCompensation = 0, EnvironmentDiffuseScale = 0.5, EnvironmentSpecularScale = 0.65, ClockTime = 12.3, ShadowSoftness = 0.05},
			Children = {
				{'Sky', {CelestialBodiesShown = false, SkyboxBk = 'http://www.roblox.com/asset/?id=4514139911', SkyboxDn = 'http://www.roblox.com/asset/?id=4514139911', SkyboxFt = 'http://www.roblox.com/asset/?id=4514139911', SkyboxLf = 'http://www.roblox.com/asset/?id=4514139911', SkyboxRt = 'http://www.roblox.com/asset/?id=4514139911', SkyboxUp = 'http://www.roblox.com/asset/?id=4514139911', StarCount = 3000}},
				{'Atmosphere', {Density = 0.4, Offset = 0.12, Color = Color3.new(0.8, 0.84, 0.89), Decay = Color3.new(0.7, 0.74, 0.81), Glare = 0.7, Haze = 2.4}},
				{'ColorCorrectionEffect', {Enabled = true, Brightness = -0.01, Contrast = 0.04, Saturation = -0.1, TintColor = Color3.new(0.96, 0.98, 1)}},
			},
			Snow = {Rate = 450, Lifetime = NumberRange.new(7, 10), Speed = NumberRange.new(6, 14), Size = {{0, 0.45}, {0.7, 0.32}, {1, 0.18}}, Transparency = {{0, 0.35}, {0.8, 0.5}, {1, 1}}, Acceleration = Vector3.new(0, -1.2, 0)}
		},
		ChillMorning = {
			Lighting = {Ambient = Color3.new(0, 0, 0), Brightness = 2.2, ColorShift_Bottom = Color3.new(0.9, 0.95, 1), ColorShift_Top = Color3.new(0.972549, 0.537255, 0.152941), OutdoorAmbient = Color3.new(0.62, 0.66, 0.74), FogColor = Color3.new(0.82, 0.87, 0.93), FogEnd = 680, FogStart = 30, GlobalShadows = true, GeographicLatitude = 40, ExposureCompensation = 0.55, EnvironmentDiffuseScale = 0.6, EnvironmentSpecularScale = 0.75, ClockTime = 7.2, ShadowSoftness = 0.04},
			Children = {
				{'Sky', {CelestialBodiesShown = true, SunAngularSize = 5, MoonAngularSize = 1.5, SkyboxBk = 'rbxassetid://6973550206', SkyboxDn = 'rbxassetid://6973550815', SkyboxFt = 'rbxassetid://6973549125', SkyboxLf = 'rbxassetid://6973549670', SkyboxRt = 'rbxassetid://9089057892', SkyboxUp = 'rbxassetid://6973551204', StarCount = 2000, SunTextureId = 'rbxassetid://1084351190', MoonTextureId = 'rbxassetid://1075087760'}},
				{'Atmosphere', {Density = 0.38, Offset = 0.18, Color = Color3.new(0.78, 0.82, 0.88), Decay = Color3.new(0.68, 0.72, 0.80), Glare = 0.9, Haze = 2.0}},
				{'BloomEffect', {Enabled = true, Intensity = 0.85, Size = 48, Threshold = 2.7}},
				{'ColorCorrectionEffect', {Enabled = true, Brightness = 0.02, Contrast = 0.08, Saturation = 0.05, TintColor = Color3.new(0.96, 0.98, 1)}},
				{'SunRaysEffect', {Enabled = true, Intensity = 0.003, Spread = 0.035}},
			},
			Snow = {Rate = 320, Lifetime = NumberRange.new(8, 12), Speed = NumberRange.new(4, 10), Size = {{0, 0.4}, {0.7, 0.28}, {1, 0.14}}, Transparency = {{0, 0.28}, {0.8, 0.48}, {1, 1}}, Acceleration = Vector3.new(0, -0.9, 0)}
		},
		Blizzard = {
			Lighting = {Ambient = Color3.new(0, 0, 0), Brightness = 1, ColorShift_Bottom = Color3.new(0, 0, 0), ColorShift_Top = Color3.new(0, 0, 0), OutdoorAmbient = Color3.new(0.576471, 0.6, 0.760784), FogColor = Color3.new(0.576471, 0.6, 0.760784), FogEnd = 300, FogStart = 15, GlobalShadows = true, GeographicLatitude = 23.5, ExposureCompensation = 0, EnvironmentDiffuseScale = 0.4, EnvironmentSpecularScale = 0.6, ClockTime = 12, ShadowSoftness = 0.07},
			Children = {
				{'Sky', {CelestialBodiesShown = false, SkyboxBk = 'http://www.roblox.com/asset/?id=4514139911', SkyboxDn = 'http://www.roblox.com/asset/?id=4514139911', SkyboxFt = 'http://www.roblox.com/asset/?id=4514139911', SkyboxLf = 'http://www.roblox.com/asset/?id=4514139911', SkyboxRt = 'http://www.roblox.com/asset/?id=4514139911', SkyboxUp = 'http://www.roblox.com/asset/?id=4514139911', StarCount = 3000}},
				{'Atmosphere', {Density = 0.531, Offset = 0.281, Color = Color3.new(0.686275, 0.733333, 0.780392), Decay = Color3.new(0.619608, 0.666667, 0.784314), Glare = 2.69, Haze = 10}},
			},
			Snow = {Rate = 5000, Lifetime = NumberRange.new(6, 8), Speed = NumberRange.new(20, 50), Size = {{0, 1.875}, {0.375, 1.25}, {1, 0}}, Transparency = {{0, 1}, {0.5, 0.4375}, {1, 0}}, Acceleration = Vector3.new(0, -0.4, 0), Wall = true}
		},
		LightRain = {
			Lighting = {Ambient = Color3.new(0, 0, 0), Brightness = 1.4, ColorShift_Bottom = Color3.new(0, 0, 0), ColorShift_Top = Color3.new(0.6, 0.6, 0.6), OutdoorAmbient = Color3.new(0.3, 0.32, 0.36), FogColor = Color3.new(0.72, 0.74, 0.78), FogEnd = 800, FogStart = 40, GlobalShadows = true, GeographicLatitude = 40, ExposureCompensation = 0, EnvironmentDiffuseScale = 0.8, EnvironmentSpecularScale = 0.6, ClockTime = 13, ShadowSoftness = 0.05},
			Children = {
				{'Sky', {CelestialBodiesShown = false, SkyboxBk = 'http://www.roblox.com/asset/?id=4514139911', SkyboxDn = 'http://www.roblox.com/asset/?id=4514139911', SkyboxFt = 'http://www.roblox.com/asset/?id=4514139911', SkyboxLf = 'http://www.roblox.com/asset/?id=4514139911', SkyboxRt = 'http://www.roblox.com/asset/?id=4514139911', SkyboxUp = 'http://www.roblox.com/asset/?id=4514139911', StarCount = 0}},
				{'Atmosphere', {Density = 0.38, Offset = 0.08, Color = Color3.new(0.74, 0.76, 0.80), Decay = Color3.new(0.60, 0.62, 0.66), Glare = 0.3, Haze = 1.8}},
				{'ColorCorrectionEffect', {Enabled = true, Brightness = -0.02, Contrast = 0.03, Saturation = -0.15, TintColor = Color3.new(0.94, 0.96, 1)}},
			},
			Rain = {Rate = 28, Mist = 6, MistMin = 0.94, MistMax = 0.97}
		},
		HeavyRain = {
			Lighting = {Ambient = Color3.new(0.168627, 0.168627, 0.168627), Brightness = 1, ColorShift_Bottom = Color3.new(0, 0, 0), ColorShift_Top = Color3.new(0, 0, 0), OutdoorAmbient = Color3.new(0.168627, 0.168627, 0.168627), FogColor = Color3.new(0.752941, 0.752941, 0.752941), FogEnd = 100000, FogStart = 0, GlobalShadows = true, GeographicLatitude = 0, ExposureCompensation = 0, EnvironmentDiffuseScale = 1, EnvironmentSpecularScale = 1, ClockTime = 0, ShadowSoftness = 0.2},
			Children = {
				{'Atmosphere', {Density = 0.6, Offset = 0, Color = Color3.new(0.780392, 0.780392, 0.780392), Decay = Color3.new(0.415686, 0.439216, 0.490196), Glare = 0, Haze = 0}},
				{'ColorCorrectionEffect', {Enabled = true, Brightness = 0, Contrast = 0, Saturation = 0.5, TintColor = Color3.new(1, 1, 1)}},
				{'Sky', {CelestialBodiesShown = true, SunAngularSize = 11, MoonAngularSize = 11, SkyboxBk = 'rbxassetid://6444884337', SkyboxDn = 'rbxassetid://6444884785', SkyboxFt = 'rbxassetid://6444884337', SkyboxLf = 'rbxassetid://6444884337', SkyboxRt = 'rbxassetid://6444884337', SkyboxUp = 'rbxassetid://6412503613', StarCount = 3000, SunTextureId = 'rbxassetid://6196665106', MoonTextureId = 'rbxassetid://5076043799'}},
				{'DepthOfFieldEffect', {Enabled = true, FarIntensity = 0.75, FocusDistance = 0.05, InFocusRadius = 75, NearIntensity = 0}},
			},
			Rain = {Rate = 82, Mist = 18, MistMin = 0.88, MistMax = 0.93}
		},
		Nighttime = {
			Lighting = {Ambient = Color3.new(0.168627, 0.168627, 0.168627), Brightness = 1, ColorShift_Bottom = Color3.new(0, 0, 0), ColorShift_Top = Color3.new(0, 0, 0), OutdoorAmbient = Color3.new(0.168627, 0.168627, 0.168627), FogColor = Color3.new(0.752941, 0.752941, 0.752941), FogEnd = 100000, FogStart = 0, GlobalShadows = true, GeographicLatitude = 0, ExposureCompensation = 0, EnvironmentDiffuseScale = 1, EnvironmentSpecularScale = 1, ClockTime = 0, ShadowSoftness = 0.2},
			Children = {
				{'Sky', {CelestialBodiesShown = true, SunAngularSize = 11, MoonAngularSize = 11, SkyboxBk = 'rbxassetid://6444884337', SkyboxDn = 'rbxassetid://6444884785', SkyboxFt = 'rbxassetid://6444884337', SkyboxLf = 'rbxassetid://6444884337', SkyboxRt = 'rbxassetid://6444884337', SkyboxUp = 'rbxassetid://6412503613', StarCount = 3000, SunTextureId = 'rbxassetid://6196665106', MoonTextureId = 'rbxassetid://5076043799'}},
				{'DepthOfFieldEffect', {Enabled = false, FarIntensity = 0, FocusDistance = 0.05, InFocusRadius = 30, NearIntensity = 0}},
				{'ColorCorrectionEffect', {Enabled = true, Brightness = 0, Contrast = 0, Saturation = 0, TintColor = Color3.new(1, 1, 1)}},
				{'Atmosphere', {Density = 0.6, Offset = 0, Color = Color3.new(0.780392, 0.780392, 0.780392), Decay = Color3.new(0.415686, 0.439216, 0.490196), Glare = 0, Haze = 0}},
			}
		},
		BloodMoon = {
			Lighting = {Ambient = Color3.new(0.0784314, 0.0784314, 0.0784314), Brightness = 0.5, ColorShift_Bottom = Color3.new(0, 0, 0), ColorShift_Top = Color3.new(0, 0, 0), OutdoorAmbient = Color3.new(0.423529, 0.160784, 0.164706), FogColor = Color3.new(0, 0, 0), FogEnd = 300, FogStart = 15, GlobalShadows = true, GeographicLatitude = 23.5, ExposureCompensation = 0, EnvironmentDiffuseScale = 0.4, EnvironmentSpecularScale = 0.6, ClockTime = 0, ShadowSoftness = 0.07},
			Children = {
				{'BloomEffect', {Enabled = true, Intensity = 0.2, Size = 100, Threshold = 0.8}},
				{'ColorCorrectionEffect', {Enabled = true, Brightness = 0, Contrast = 0, Saturation = 0.4, TintColor = Color3.new(1, 1, 1)}},
				{'Sky', {CelestialBodiesShown = false, SkyboxBk = 'http://www.roblox.com/asset/?id=4514139911', SkyboxDn = 'http://www.roblox.com/asset/?id=4514139911', SkyboxFt = 'http://www.roblox.com/asset/?id=4514139911', SkyboxLf = 'http://www.roblox.com/asset/?id=4514139911', SkyboxRt = 'http://www.roblox.com/asset/?id=4514139911', SkyboxUp = 'http://www.roblox.com/asset/?id=4514139911', StarCount = 3000}},
				{'Atmosphere', {Density = 0.58, Offset = 0, Color = Color3.new(0.254902, 0.14902, 0.152941), Decay = Color3.new(0.27451, 0.0431373, 0.0509804), Glare = 0, Haze = 4.47}},
			}
		},
		WasteLand = {
			Lighting = {Ambient = Color3.new(0, 0, 0), Brightness = 3.5, ColorShift_Bottom = Color3.new(0, 0, 0), ColorShift_Top = Color3.new(1, 0.752941, 0.572549), OutdoorAmbient = Color3.new(0.254902, 0.282353, 0.207843), FogColor = Color3.new(0.752941, 0.752941, 0.752941), FogEnd = 100000, FogStart = 0, GlobalShadows = true, GeographicLatitude = 53, ExposureCompensation = 0, EnvironmentDiffuseScale = 0.222, EnvironmentSpecularScale = 1, ClockTime = 7.8, ShadowSoftness = 0.15},
			Children = {
				{'BloomEffect', {Enabled = true, Intensity = 0.15, Size = 20, Threshold = 2}},
				{'ColorCorrectionEffect', {Enabled = true, Brightness = 0.1, Contrast = 0.2, Saturation = 0, TintColor = Color3.new(0.803922, 0.890196, 1)}},
				{'SunRaysEffect', {Enabled = true, Intensity = -0.01, Spread = 1}},
				{'Sky', {CelestialBodiesShown = true, SunAngularSize = 11, MoonAngularSize = 11, SkyboxBk = 'http://www.roblox.com/asset/?id=252760981', SkyboxDn = 'http://www.roblox.com/asset/?id=252763035', SkyboxFt = 'http://www.roblox.com/asset/?id=252761439', SkyboxLf = 'http://www.roblox.com/asset/?id=252760980', SkyboxRt = 'http://www.roblox.com/asset/?id=252760986', SkyboxUp = 'http://www.roblox.com/asset/?id=252762652', StarCount = 3000, SunTextureId = 'rbxassetid://1345009717', MoonTextureId = 'rbxasset://sky/moon.jpg'}},
				{'Atmosphere', {Density = 0.125, Offset = 0, Color = Color3.new(0.45098, 0.623529, 0.65098), Decay = Color3.new(0.160784, 0.239216, 0.247059), Glare = 0.5, Haze = 2.1}},
			}
		},
		Void = {
			Lighting = {Ambient = Color3.new(0.784314, 0.784314, 0.784314), Brightness = 1, ColorShift_Bottom = Color3.new(0, 0, 0), ColorShift_Top = Color3.new(0, 0, 0), OutdoorAmbient = Color3.new(0.588235, 0.588235, 0.588235), FogColor = Color3.new(0.431373, 0.258824, 0.666667), FogEnd = 2000, FogStart = 0, GlobalShadows = true, GeographicLatitude = 41.7333, ExposureCompensation = 0, EnvironmentDiffuseScale = 0, EnvironmentSpecularScale = 0, ClockTime = 14, ShadowSoftness = 0.5},
			Children = {
				{'SunRaysEffect', {Enabled = true, Intensity = 0, Spread = 1}},
				{'ColorCorrectionEffect', {Enabled = true, Brightness = 0, Contrast = 0.35, Saturation = 0, TintColor = Color3.new(1, 1, 1)}},
				{'BloomEffect', {Enabled = true, Intensity = 1, Size = 13, Threshold = 2}},
				{'Sky', {CelestialBodiesShown = false, SunAngularSize = 21, MoonAngularSize = 11, SkyboxBk = 'http://www.roblox.com/asset/?id=296908715', SkyboxDn = 'http://www.roblox.com/asset/?id=296908724', SkyboxFt = 'http://www.roblox.com/asset/?id=296908740', SkyboxLf = 'http://www.roblox.com/asset/?id=296908755', SkyboxRt = 'http://www.roblox.com/asset/?id=296908764', SkyboxUp = 'http://www.roblox.com/asset/?id=296908769', StarCount = 0}},
			}
		},
	}
	local cycle = {
		{Clock = 7, Brightness = 3, Exposure = 0.7, Top = Color3.new(0.97, 0.54, 0.15), Density = 0.325, Contrast = 0.1, Saturation = 0.2, Tint = Color3.new(1, 1, 1)},
		{Clock = 14, Brightness = 3, Exposure = 0.4, Top = Color3.new(1, 0.94, 0.8), Density = 0.3, Contrast = 0.05, Saturation = 0.1, Tint = Color3.new(1, 1, 1)},
		{Clock = 17.6, Brightness = 1.5, Exposure = 0.5, Top = Color3.new(0.67, 0.53, 0.32), Density = 0.35, Contrast = 0.05, Saturation = 0.1, Tint = Color3.new(1, 0.92, 0.8)},
		{Clock = 27, Brightness = 1, Exposure = 2.1, Top = Color3.new(1, 1, 1), Density = 0.35, Contrast = 0.05, Saturation = -0.1, Tint = Color3.new(1, 1, 1)}
	}

	local function sequence(points)
		local keys = {}
		for _, v in points do
			table.insert(keys, NumberSequenceKeypoint.new(v[1], v[2]))
		end
		return NumberSequence.new(keys)
	end

	local function emitter(part, props)
		local particles = Instance.new('ParticleEmitter')
		for prop, value in props do
			particles[prop] = value
		end
		particles.Parent = part
		return particles
	end

	local function weatherPart(size)
		local part = Instance.new('Part')
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.Transparency = 1
		part.Size = size
		part.Parent = scene
		return part
	end

	local function clear()
		for _, v in made do
			v:Destroy()
		end
		table.clear(made)
		if scene then
			scene:Destroy()
			scene = nil
		end
	end

	local function snapshot(theme)
		if saved then return end
		saved, stash = {}, {}
		for prop in theme.Lighting do
			saved[prop] = lightingService[prop]
		end
		for _, v in lightingService:GetChildren() do
			local keep = v.Name == 'DeathBarrierEffect' or v.Name == 'SmokeColorCorrection'
			if not keep and (v:IsA('Sky') or v:IsA('Atmosphere') or v:IsA('PostEffect')) then
				table.insert(stash, v)
				v.Parent = nil
			end
		end
	end

	local function restore()
		clear()
		if not saved then return end
		for prop, value in saved do
			pcall(function()
				lightingService[prop] = value
			end)
		end
		for _, v in stash do
			v.Parent = lightingService
		end
		saved, stash = nil, nil
	end

	local function snow(config)
		local part = weatherPart(config.Wall and Vector3.new(100, 80, 1) or Vector3.new(90, 55, 1))
		emitter(part, {
			Texture = 'rbxassetid://127302768524882',
			Rate = config.Rate,
			Lifetime = config.Lifetime,
			Speed = config.Speed,
			SpreadAngle = config.Wall and Vector2.new(5, 5) or Vector2.new(12, 12),
			LightInfluence = 1,
			Acceleration = config.Acceleration,
			EmissionDirection = Enum.NormalId.Front,
			Shape = Enum.ParticleEmitterShape.Box,
			ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume,
			Size = sequence(config.Size),
			Transparency = sequence(config.Transparency)
		})
		return function()
			local focus = gameCamera.Focus.Position
			if config.Wall then
				part.CFrame = CFrame.new(focus + Vector3.new(0, 0, 50))
			else
				part.CFrame = CFrame.lookAt(focus + Vector3.new(0, 5, 10), focus)
			end
		end
	end

	local function rain(config)
		local drops = {}
		for _, offset in {Vector3.new(0, 37, 0), Vector3.new(30, 25, -30), Vector3.new(-30, 25, 30)} do
			local part = weatherPart(Vector3.new(100, 1, 100))
			table.insert(drops, {Part = part, Offset = offset, Emitter = emitter(part, {
				Texture = 'rbxassetid://1822883048',
				Rate = config.Rate,
				Lifetime = NumberRange.new(3),
				Speed = NumberRange.new(100),
				SpreadAngle = Vector2.new(2, 2),
				LightInfluence = 0.38,
				LightEmission = 0.5,
				EmissionDirection = Enum.NormalId.Bottom,
				Orientation = Enum.ParticleOrientation.FacingCameraWorldUp,
				Shape = Enum.ParticleEmitterShape.Box,
				ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume,
				Color = ColorSequence.new(Color3.new(0.76, 0.82, 1)),
				Size = NumberSequence.new(11),
				Transparency = sequence({{0, 0.85}, {0.37, 0.89}, {0.4, 1}, {1, 1}})
			})})
		end
		local mistPart = weatherPart(Vector3.new(100, 1, 100))
		local mist = emitter(mistPart, {
			Texture = 'rbxassetid://135522315481814',
			Rate = config.Mist,
			Lifetime = NumberRange.new(6, 10),
			Speed = NumberRange.new(1, 4),
			Drag = 0.8,
			Rotation = NumberRange.new(0, 360),
			RotSpeed = NumberRange.new(-10, 10),
			SpreadAngle = Vector2.new(20, 20),
			LightInfluence = 1,
			EmissionDirection = Enum.NormalId.Top,
			Shape = Enum.ParticleEmitterShape.Box,
			ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume,
			Color = ColorSequence.new(Color3.new(0.78, 0.81, 0.85)),
			Size = sequence({{0, 4}, {0.4, 8}, {1, 3}}),
			Transparency = sequence({{0, 1}, {0.1, config.MistMin}, {0.9, config.MistMax}, {1, 1}})
		})
		return function()
			local focus = gameCamera.Focus.Position
			rayCheck.FilterDescendantsInstances = {lplr.Character, scene, gameCamera}
			local roof = workspace:Raycast(focus, Vector3.new(0, 80, 0), rayCheck)
			local floor = workspace:Raycast(focus + Vector3.new(0, 5, 0), Vector3.new(0, -60, 0), rayCheck)
			for _, v in drops do
				v.Emitter.Enabled = not roof
				v.Part.CFrame = CFrame.new(focus + v.Offset)
			end
			mist.Enabled = not roof and floor ~= nil
			if floor then
				mistPart.CFrame = CFrame.new(focus.X, floor.Position.Y + 1, focus.Z)
			end
		end
	end

	local function apply(name)
		clear()
		local theme = themes[name]
		if name == 'TimeCycle' then
			theme = themes.Morning
		end
		if not theme then return end
		snapshot(theme)
		for prop, value in theme.Lighting do
			pcall(function()
				lightingService[prop] = value
			end)
		end
		for _, child in theme.Children do
			local obj = Instance.new(child[1])
			for prop, value in child[2] do
				obj[prop] = value
			end
			obj.Parent = lightingService
			table.insert(made, obj)
		end

		local update
		theme = themes[name] or {}
		if theme.Snow or theme.Rain then
			scene = Instance.new('Folder')
			scene.Parent = gameCamera
			update = theme.Snow and snow(theme.Snow) or rain(theme.Rain)
		elseif name == 'TimeCycle' then
			local atmosphere = lightingService:FindFirstChildOfClass('Atmosphere')
			local correction
			for _, v in made do
				if v:IsA('ColorCorrectionEffect') then
					correction = v
				end
			end
			local widths, started = {7 / 24, 3.6 / 24, 9.4 / 24, 4 / 24}, tick()
			update = function()
				local t = (tick() - started) % 300 / 300
				local index, start = 1, 0
				while index < 4 and t >= start + widths[index] do
					start += widths[index]
					index += 1
				end
				local a, b = cycle[index], cycle[index % 4 + 1]
				local alpha = math.clamp((t - start) / widths[index], 0, 1)
				local clock = index == 4 and cycle[1].Clock + 24 or b.Clock
				lightingService.ClockTime = (a.Clock + (clock - a.Clock) * alpha) % 24
				lightingService.Brightness = a.Brightness + (b.Brightness - a.Brightness) * alpha
				lightingService.ExposureCompensation = a.Exposure + (b.Exposure - a.Exposure) * alpha
				lightingService.ColorShift_Top = a.Top:Lerp(b.Top, alpha)
				if atmosphere then
					atmosphere.Density = a.Density + (b.Density - a.Density) * alpha
				end
				if correction then
					correction.Contrast = a.Contrast + (b.Contrast - a.Contrast) * alpha
					correction.Saturation = a.Saturation + (b.Saturation - a.Saturation) * alpha
					correction.TintColor = a.Tint:Lerp(b.Tint, alpha)
				end
			end
		end
		return update
	end

	GameThemes = vape.Categories.Render:CreateModule({
		Name = 'GameThemes',
		Function = function(callback)
			if callback then
				local current, update
				repeat
					if current ~= Theme.Value then
						current = Theme.Value
						update = apply(current)
					end
					if update then
						update()
					end
					task.wait()
				until not GameThemes.Enabled
			else
				restore()
			end
		end,
		ExtraText = function()
			return Theme.Value
		end,
		Tooltip = 'Changes the sky, lighting and weather on your screen'
	})
	Theme = GameThemes:CreateDropdown({
		Name = 'Theme',
		List = {'Morning', 'Sunset', 'GoldenHour', 'CherryBlossom', 'Haze', 'Foggy', 'LightSnow', 'ChillMorning', 'Blizzard', 'LightRain', 'HeavyRain', 'Nighttime', 'BloodMoon', 'WasteLand', 'Void', 'TimeCycle'}
	})
end)


--@aether-file Utility/NearbyWarn.lua
run(function()
	local NearbyWarn
	local Distance
	local Flash
	local FlashColor
	local Pulse
	local Label
	local ShowDistance
	local frame, label

	NearbyWarn = vape.Categories.Utility:CreateModule({
		Name = 'NearbyWarn',
		Function = function(callback)
			if callback then
				local alpha = 0
				NearbyWarn:Clean(runService.Heartbeat:Connect(function(dt)
					local ent = entitylib.isAlive and entitylib.EntityPosition({
						Range = Distance.Value,
						Part = 'RootPart',
						Players = true
					})
					alpha = ent and math.min(alpha + dt * 6, FlashColor.Opacity) or math.max(alpha - dt * 4, 0)
					local shown = alpha
					if Pulse.Enabled then
						shown *= math.abs(math.sin(tick() * 8))
					end
					frame.BackgroundColor3 = Color3.fromHSV(FlashColor.Hue, FlashColor.Sat, FlashColor.Value)
					frame.BackgroundTransparency = Flash.Enabled and 1 - shown or 1
					label.Visible = ent ~= nil and Label.Enabled
					if ent and Label.Enabled then
						local name = ent.Player and ent.Player.DisplayName or ent.Character.Name
						local dist = (ent.RootPart.Position - entitylib.character.RootPart.Position).Magnitude
						label.Text = ShowDistance.Enabled and string.format('%s is %d studs away', name, dist) or name..' is close'
					end
				end))
			else
				frame.BackgroundTransparency = 1
				label.Visible = false
			end
		end,
		Tooltip = 'Warns you when an enemy comes close'
	})
	Distance = NearbyWarn:CreateSlider({
		Name = 'Distance',
		Min = 5,
		Max = 60,
		Default = 15,
		Suffix = 'studs'
	})
	Flash = NearbyWarn:CreateGroup({
		Name = 'Screen flash',
		Default = true,
		Function = function(callback)
			if FlashColor then
			end
		end
	})
	FlashColor = Flash:CreateColorSlider({
		Name = 'Flash color',
		DefaultValue = 0,
		DefaultOpacity = 0.22,
		Darker = true
	})
	Pulse = Flash:CreateToggle({
		Name = 'Pulse',
		Default = true,
		Darker = true
	})
	Label = NearbyWarn:CreateGroup({
		Name = 'Show label',
		Default = true,
	})
	ShowDistance = Label:CreateToggle({
		Name = 'Show distance',
		Default = true,
		Darker = true
	})

	frame = Instance.new('Frame')
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.Active = false
	frame.ZIndex = -5
	frame.Parent = vape.gui
	label = Instance.new('TextLabel')
	label.Size = UDim2.fromOffset(280, 30)
	label.AnchorPoint = Vector2.new(0.5, 0)
	label.Position = UDim2.new(0.5, 0, 0, 72)
	label.BackgroundColor3 = Color3.fromRGB(12, 12, 12)
	label.BackgroundTransparency = 0.2
	label.TextColor3 = Color3.fromRGB(255, 90, 90)
	label.Font = Enum.Font.GothamMedium
	label.TextSize = 14
	label.Visible = false
	label.Parent = vape.gui
	local corner = Instance.new('UICorner')
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = label
	vape:Clean(frame)
	vape:Clean(label)
end)


--@aether-file Utility/MemoryFixer.lua
run(function()
	local MemoryFixer
	local Interval
	local Notify
	local signals = {'Heartbeat', 'PostSimulation', 'PreAnimation', 'PreRender', 'PreSimulation', 'RenderStepped', 'Stepped'}

	local function clean()
		if not getconnections or not isexecutorclosure then
			return 0
		end
		local removed, seen = 0, {}
		local started = os.clock()
		for index, v in signals do
			table.clear(seen)
			if index > 1 then
				task.wait()
				started = os.clock()
			end
			local profiler = vape.Libraries.profiler
			local signal = profiler and profiler.RealSignal(v) or runService[v]
			for _, connection in getconnections(signal) do
				if os.clock() - started > 0.002 then
					task.wait()
					started = os.clock()
				end
				if connection.Function and not connection.ForeignState and isexecutorclosure(connection.Function) then
					local fn = profiler and profiler.Unwrap(connection.Function) or connection.Function
					-- Same bytecode can belong to different live closures/upvalues.
					local identity = fn
					if seen[identity] then
						connection:Disconnect()
						removed += 1
					else
						seen[identity] = true
					end
				end
			end
		end
		return removed
	end

	MemoryFixer = vape.Categories.Utility:CreateModule({
		Name = 'MemoryFixer',
		Function = function(callback)
			if callback then
				if not (getconnections and isexecutorclosure) then
					notif('MemoryFixer', 'Your executor cannot inspect connections.', 6, 'warning')
				end
				MemoryFixer:Clean(task.spawn(function()
					repeat
						local removed = clean()
						if Notify.Enabled and removed > 0 then
							notif('MemoryFixer', `Dropped {removed} duplicate connection{removed == 1 and '' or 's'}`, 5)
						end
						task.wait(Interval.Value)
					until not MemoryFixer.Enabled
				end))
			end
		end,
		Tooltip = 'Removes repeated registrations of the same callback'
	})
	Interval = MemoryFixer:CreateSlider({
		Name = 'Interval',
		Min = 5,
		Max = 300,
		Default = 30,
		Suffix = 'seconds'
	})
	Notify = MemoryFixer:CreateToggle({
		Name = 'Notify',
		Default = true,
		Tooltip = 'Tells you how many it dropped'
	})
	MemoryFixer:CreateButton({
		Name = 'Clean now',
		Function = function()
			local removed = clean()
			notif('MemoryFixer', `Dropped {removed} duplicate connection{removed == 1 and '' or 's'}`, 5)
		end
	})
end)


--@aether-file Legit/MP3Player.lua
run(function()
    local MP3Player
    local Volume
    local Shuffle
    local Loop
    local PlayField
    local Playlist
    local ShowHUD
    local PulseToBeat
    local PulseIntensity
    local PulseType
    local PulseColor
    local PulseRegions

    local SONGS = 'MeowClient/songs'

    local soundService = game:GetService('SoundService')
    local sound
    local tracks, index = {}, 0
    local hudName, hudTime, hudBarFill, hudBackground
    local pulseWhole, pulseEdges = nil, {}
    local lastScan = 0
    local scanKey = ''
    local lastPlay = 0
    local loadDeadline = 0
    local loadFailures = 0
    local beatCooldown = 0
    local loudnessAverage, lastLoudness = 0, 0
    local FOV_STEP_NAME = 'AetherMP3BeatPulse'
    local fovOffset, fovBase = 0, nil
    local fovBound, fovPreRender = false, nil
    local beatTimes, tempo, nextBeat, offBeat = {}, nil, 0, 0
    local LOCK_TOLERANCE = 0.22
    local LOCK_SAMPLES = 3

    local function fsList(path)
        local ok, res = pcall(function()
            if isfolder and not isfolder(path) then
                if makefolder then makefolder(path) end
                return {}
            end
            return listfiles and listfiles(path) or {}
        end)
        return ok and res or {}
    end

    local function isAudio(path)
        path = tostring(path):lower()
        return path:sub(-4) == '.mp3' or path:sub(-4) == '.wav' or path:sub(-4) == '.ogg'
    end

    local function fileName(path)
        local normalised = tostring(path):gsub('\\', '/')
        local name = normalised:match('([^/]+)$') or normalised
        return (name:gsub('%.[^%.]+$', ''))
    end

    local function scan(announce)
        local found = {}
        for _, file in fsList(SONGS) do
            if isAudio(file) then
                table.insert(found, {Name = fileName(file), Path = tostring(file):gsub('\\', '/')})
            end
        end
        table.sort(found, function(a, b)
            return a.Name:lower() < b.Name:lower()
        end)

        local wanted = Playlist and Playlist.ListEnabled or {}
        if #wanted > 0 then
            local ordered = {}
            for _, entry in wanted do
                local needle = entry:lower()
                for _, track in found do
                    if track.Name:lower():find(needle, 1, true) then
                        table.insert(ordered, track)
                        break
                    end
                end
            end
            if #ordered > 0 then
                found = ordered
            end
        end

        local key = ''
        for _, track in found do
            key = key .. track.Path .. ';'
        end
        local changed = key ~= scanKey
        scanKey = key
        tracks = found
        if changed and announce and MP3Player.Enabled then
            notif('MP3Player', #tracks > 0 and (#tracks .. ' song' .. (#tracks == 1 and '' or 's') .. ' loaded') or 'No songs in the songs folder yet', 3)
        end
        return changed
    end

    local function assetFor(path)
        local ok, asset = pcall(function()
            return getcustomasset(path)
        end)
        return ok and asset or nil
    end

    local function refreshHUD()
        if not hudName then return end
        local track = tracks[index]
        hudName.Text = track and track.Name or 'No song loaded'

        local length = sound and sound.TimeLength or 0
        local at = sound and sound.TimePosition or 0
        if hudTime then
            local function clock(t)
                t = math.max(math.floor(t), 0)
                return string.format('%d:%02d', t // 60, t % 60)
            end
            hudTime.Text = track and (clock(at) .. ' / ' .. clock(length)) or ''
        end
        if hudBarFill then
            hudBarFill.Size = UDim2.fromScale(length > 0 and math.clamp(at / length, 0, 1) or 0, 1)
        end
    end

    local function setPulseTransparency(transparency)
        local value = math.clamp(transparency, 0, 1)
        if pulseWhole then
            pulseWhole.BackgroundTransparency = value
        end
        for _, edge in ipairs(pulseEdges) do
            edge.BackgroundTransparency = value
        end
    end

    local stopFovPulse

    local FOV_ATTACK = 30
    local FOV_DECAY = 8
    local FOV_BUMP_MIN = 2
    local FOV_BUMP_MAX = 20
    local fovBump, fovBumpAt = 0, 0

    local function applyFovPulse(delta)
        local camera = workspace.CurrentCamera
        if not camera then return end
        local now = os.clock()
        local step = math.clamp(delta or 0, 0, 0.1)
        local target = fovBump > 0 and fovBump * math.exp(-FOV_DECAY * (now - fovBumpAt)) or 0
        local speed = target > fovOffset and FOV_ATTACK or FOV_DECAY
        fovOffset += (target - fovOffset) * (1 - math.exp(-step * speed))
        local gameFov = camera.FieldOfView - fovOffset
        if target <= 0.01 and fovOffset <= 0.05 then
            fovOffset, fovBump = 0, 0
            camera.FieldOfView = gameFov
            stopFovPulse()
            return
        end
        camera.FieldOfView = gameFov + fovOffset
    end

    local function startFovPulse(amount)
        local current = fovBump > 0 and fovBump * math.exp(-FOV_DECAY * (os.clock() - fovBumpAt)) or 0
        fovBump, fovBumpAt = math.max(amount, current), os.clock()
        if fovBound then return end
        fovBound = true
        runService:BindToRenderStep(FOV_STEP_NAME, Enum.RenderPriority.Last.Value, applyFovPulse)
        fovPreRender = runService.PreRender:Connect(function()
            applyFovPulse(0)
        end)
    end

    stopFovPulse = function()
        local camera = workspace.CurrentCamera
        if camera and fovOffset ~= 0 then
            camera.FieldOfView = camera.FieldOfView - fovOffset
        end
        fovBump, fovBumpAt, fovOffset, fovBase = 0, 0, 0, nil
        if fovBound then
            fovBound = false
            runService:UnbindFromRenderStep(FOV_STEP_NAME)
        end
        if fovPreRender then
            fovPreRender:Disconnect()
            fovPreRender = nil
        end
    end

    local function resetBeatLock()
        table.clear(beatTimes)
        tempo, nextBeat, offBeat = nil, 0, 0
    end

    local function resetPulse()
        setPulseTransparency(1)
        stopFovPulse()
        beatCooldown = 0
        loudnessAverage, lastLoudness = 0, 0
        resetBeatLock()
    end

    local function beatInterval()
        local gaps = {}
        for index = 2, #beatTimes do
            local gap = beatTimes[index] - beatTimes[index - 1]
            if gap >= 0.24 and gap <= 1.6 then
                table.insert(gaps, gap)
            end
        end
        if #gaps < LOCK_SAMPLES then return nil end
        table.sort(gaps)
        local median = gaps[math.floor((#gaps + 1) / 2)]
        local agreeing = 0
        for _, gap in gaps do
            if math.abs(gap - median) <= median * 0.18 then agreeing += 1 end
        end
        return agreeing >= LOCK_SAMPLES and median or nil
    end

    local function onOnset(now)
        table.insert(beatTimes, now)
        while #beatTimes > 10 do
            table.remove(beatTimes, 1)
        end

        if tempo then
            if math.abs(now - nextBeat) <= tempo * LOCK_TOLERANCE then
                nextBeat = now + tempo
                offBeat = 0
            else
                offBeat += 1
                if offBeat >= 3 then
                    local interval = beatInterval()
                    tempo, nextBeat, offBeat = interval, interval and now + interval or 0, 0
                end
            end
            return false
        end

        local interval = beatInterval()
        if interval then
            tempo, nextBeat, offBeat = interval, now + interval, 0
        end
        return true
    end

    local function firePulse(peak)
        local intensity = math.clamp((PulseIntensity and PulseIntensity.Value or 55) / 100, 0, 1)
        local strength = math.clamp(intensity * (0.55 + peak * 0.45), 0, 1)
        if (PulseType and PulseType.Value or 'FOV') == 'FOV' then
            startFovPulse(FOV_BUMP_MIN + intensity * (FOV_BUMP_MAX - FOV_BUMP_MIN))
            return
        end
        local colour = PulseColor and Color3.fromHSV(PulseColor.Hue or 0, PulseColor.Sat or 0, PulseColor.Value == nil and 1 or PulseColor.Value) or Color3.new(1, 1, 1)
        if pulseWhole then
            pulseWhole.BackgroundColor3 = colour
        end
        for _, edge in ipairs(pulseEdges) do
            edge.BackgroundColor3 = colour
        end
        setPulseTransparency(1 - strength)
    end

    local function pulseFromBeat(loudness)
        if not PulseToBeat.Enabled or not sound or not sound.IsPlaying then return end
        local now = os.clock()
        local onset = false

        if loudness <= 0 then
            lastLoudness = 0
        else
            if loudnessAverage <= 0 then
                loudnessAverage = loudness
            else
                loudnessAverage = loudnessAverage * 0.9 + loudness * 0.1
            end

            local rising = loudness >= lastLoudness
            lastLoudness = loudness
            local threshold = math.max(loudnessAverage * 1.3, 15)
            if rising and loudness >= threshold and now >= beatCooldown then
                beatCooldown = now + 0.18
                onset = true
            end
        end

        local peak = math.clamp(loudness / math.max(loudnessAverage, 1) - 1, 0, 1)
        if onset and onOnset(now) then
            firePulse(peak)
        end

        if tempo and now >= nextBeat then
            firePulse(math.max(peak, 0.5))
            nextBeat += tempo
            if nextBeat < now then nextBeat = now + tempo end
        end
    end

    local function stop()
        if sound then
            pcall(function()
                sound:Stop()
            end)
        end
        resetPulse()
    end

    local function applyLoop()
        if not (sound and Loop and Shuffle) then return end
        sound.Looped = Loop.Enabled and not Shuffle.Enabled
    end

    local function play(newIndex, attempt)
        attempt = attempt or 0
        if #tracks <= 0 or attempt >= #tracks then
            if #tracks > 0 then
                notif('MP3Player', 'None of the songs in the folder could be played', 5, 'warning')
            end
            index = 0
            loadFailures = 0
            refreshHUD()
            resetPulse()
            return
        end
        index = ((newIndex - 1) % #tracks) + 1
        local track = tracks[index]
        local asset = track and assetFor(track.Path)
        if not asset then
            notif('MP3Player', 'Skipping ' .. (track and track.Name or 'a song') .. ' - it could not be loaded', 4, 'warning')
            play(index + 1, attempt + 1)
            return
        end
        if not sound then return end

        lastPlay = tick()
        loadDeadline = tick() + 5
        sound.SoundId = asset
        sound.Volume = Volume.Value / 100
        sound.TimePosition = 0
        applyLoop()
        resetPulse()
        pcall(function()
            sound:Play()
        end)
        refreshHUD()
    end

    local function advance(step)
        if #tracks <= 0 then return end
        if Shuffle.Enabled and #tracks > 1 then
            local pick = index
            for _ = 1, 8 do
                pick = math.random(1, #tracks)
                if pick ~= index then break end
            end
            play(pick)
            return
        end
        play(index + step)
    end

    MP3Player = vape.Categories.Legit:CreateModule({
        Name = 'MP3Player',
        Function = function(callback)
            if callback then
                if not (listfiles and getcustomasset) then
                    notif('MP3Player', 'Your executor cannot read local files, so there is nothing to play', 6, 'warning')
                    return task.spawn(function()
                        if MP3Player.Enabled then MP3Player:Toggle() end
                    end)
                end
                if isfolder and makefolder then
                    if not isfolder(SONGS) then makefolder(SONGS) end
                end

                sound = Instance.new('Sound')
                sound.Name = 'AetherMP3'
                sound.Volume = Volume.Value / 100
                sound.Parent = soundService
                MP3Player:Clean(sound)
                MP3Player:Clean(sound.Ended:Connect(function()
                    if not MP3Player.Enabled then return end
                    advance(1)
                end))

                if MP3Player.Children then
                    MP3Player.Children.Visible = ShowHUD.Enabled
                end

                scan(true)
                if #tracks > 0 then
                    play(Shuffle.Enabled and math.random(1, #tracks) or 1)
                end

                MP3Player:Clean(runService.RenderStepped:Connect(function()
                    if PulseToBeat.Enabled and sound and sound.IsPlaying then
                        pulseFromBeat(sound.PlaybackLoudness)
                    else
                        resetPulse()
                    end

                    if pulseWhole and pulseWhole.BackgroundTransparency < 1 then
                        setPulseTransparency(math.min(1, pulseWhole.BackgroundTransparency + 0.08))
                    end
                end))

                MP3Player:Clean(task.spawn(function()
                    while MP3Player.Enabled do
                        if tick() - lastScan > 3 then
                            lastScan = tick()
                            local changed = scan(true)
                            if changed and sound and not sound.IsPlaying and #tracks > 0 then
                                play(index > 0 and index or 1)
                            end
                        end
                        local track = tracks[index]
                        if sound and track and sound.SoundId ~= '' then
                            if sound.IsPlaying or sound.IsPaused then
                                loadDeadline = 0
                                loadFailures = 0
                            elseif loadDeadline > 0 and tick() > loadDeadline then
                                loadDeadline = 0
                                loadFailures += 1
                                if loadFailures >= #tracks then
                                    notif('MP3Player', 'No song in the folder would play', 5, 'warning')
                                    index = 0
                                    sound.SoundId = ''
                                    refreshHUD()
                                    resetPulse()
                                else
                                    notif('MP3Player', 'Skipping ' .. track.Name .. ' - it would not play', 4, 'warning')
                                    advance(1)
                                end
                            elseif sound.IsLoaded and (tick() - lastPlay) > 1 then
                                advance(1)
                            end
                        end
                        refreshHUD()
                        task.wait(0.2)
                    end
                end))
            else
                stop()
                sound = nil
                index = 0
                scanKey = ''
                loadDeadline = 0
                loadFailures = 0
                refreshHUD()
            end
        end,
        Tooltip = 'Plays your mp3 files from the MeowClient/songs folder',
        Size = UDim2.fromOffset(236, 66),
        ExtraText = function()
            local track = tracks[index]
            return track and track.Name or nil
        end
    })

    if MP3Player.Children then
        local hud = MP3Player.Children
        if hud.Position == UDim2.new() then
            hud.Position = UDim2.fromOffset(16, 340)
        end
        hudBackground = Instance.new('Frame')
        hudBackground.Size = UDim2.fromScale(1, 1)
        hudBackground.BackgroundColor3 = Color3.new()
        hudBackground.BackgroundTransparency = 0.35
        hudBackground.BorderSizePixel = 0
        hudBackground.Parent = hud
        local corner = Instance.new('UICorner')
        corner.CornerRadius = UDim.new(0, 5)
        corner.Parent = hudBackground

        local title = Instance.new('TextLabel')
        title.Size = UDim2.new(1, -14, 0, 16)
        title.Position = UDim2.fromOffset(9, 5)
        title.BackgroundTransparency = 1
        title.Font = Enum.Font.GothamBold
        title.TextSize = 12
        title.TextXAlignment = Enum.TextXAlignment.Left
        title.TextColor3 = Color3.fromRGB(170, 170, 170)
        title.Text = 'MP3Player'
        title.Parent = hudBackground

        hudName = Instance.new('TextLabel')
        hudName.Size = UDim2.new(1, -18, 0, 18)
        hudName.Position = UDim2.fromOffset(9, 21)
        hudName.BackgroundTransparency = 1
        hudName.Font = Enum.Font.GothamMedium
        hudName.TextSize = 13
        hudName.TextXAlignment = Enum.TextXAlignment.Left
        hudName.TextTruncate = Enum.TextTruncate.AtEnd
        hudName.TextColor3 = Color3.new(1, 1, 1)
        hudName.Text = 'No song loaded'
        hudName.Parent = hudBackground

        hudTime = Instance.new('TextLabel')
        hudTime.Size = UDim2.new(1, -18, 0, 14)
        hudTime.Position = UDim2.fromOffset(-9, 5)
        hudTime.BackgroundTransparency = 1
        hudTime.Font = Enum.Font.Gotham
        hudTime.TextSize = 11
        hudTime.TextXAlignment = Enum.TextXAlignment.Right
        hudTime.TextColor3 = Color3.new(1, 1, 1)
        hudTime.Text = ''
        hudTime.Parent = hudBackground

        local bar = Instance.new('Frame')
        bar.Size = UDim2.new(1, -18, 0, 4)
        bar.Position = UDim2.fromOffset(9, 46)
        bar.BackgroundColor3 = Color3.fromRGB(70, 70, 70)
        bar.BorderSizePixel = 0
        bar.Parent = hudBackground
        local barCorner = Instance.new('UICorner')
        barCorner.CornerRadius = UDim.new(1, 0)
        barCorner.Parent = bar

        hudBarFill = Instance.new('Frame')
        hudBarFill.Size = UDim2.fromScale(0, 1)
        hudBarFill.BackgroundColor3 = Color3.new(1, 1, 1)
        hudBarFill.BorderSizePixel = 0
        hudBarFill.Parent = bar
        local fillCorner = Instance.new('UICorner')
        fillCorner.CornerRadius = UDim.new(1, 0)
        fillCorner.Parent = hudBarFill
    end

    
    pulseWhole = Instance.new('Frame')
    pulseWhole.Name = 'AetherMP3BeatPulse'
    pulseWhole.Size = UDim2.fromScale(1, 1)
    pulseWhole.Position = UDim2.fromScale(0, 0)
    pulseWhole.BackgroundColor3 = Color3.new(1, 1, 1)
    pulseWhole.BackgroundTransparency = 1
    pulseWhole.BorderSizePixel = 0
    pulseWhole.ZIndex = 40
    pulseWhole.Visible = false
    pulseWhole.Parent = vape.gui

    for _, spec in ipairs({
        {Name = 'Top', Size = UDim2.new(1, 0, 0.18, 0), Position = UDim2.fromScale(0, 0), Rotation = 90},
        {Name = 'Bottom', Size = UDim2.new(1, 0, 0.18, 0), Position = UDim2.fromScale(0, 0.82), Rotation = 270},
        {Name = 'Left', Size = UDim2.new(0.14, 0, 0.64, 0), Position = UDim2.fromScale(0, 0.18), Rotation = 0},
        {Name = 'Right', Size = UDim2.new(0.14, 0, 0.64, 0), Position = UDim2.fromScale(0.86, 0.18), Rotation = 180}
    }) do
        local edge = Instance.new('Frame')
        edge.Name = spec.Name
        edge.Size = spec.Size
        edge.Position = spec.Position
        edge.BackgroundColor3 = Color3.new(1, 1, 1)
        edge.BackgroundTransparency = 1
        edge.BorderSizePixel = 0
        edge.ZIndex = 40
        edge.Visible = false
        edge.Parent = pulseWhole
        local gradient = Instance.new('UIGradient')
        gradient.Rotation = spec.Rotation
        gradient.Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0),
            NumberSequenceKeypoint.new(1, 1)
        })
        gradient.Parent = edge
        table.insert(pulseEdges, edge)
    end

    MP3Player:CreateButton({
        Name = 'Play / Pause',
        Function = function()
            if not sound then return end
            if sound.IsPlaying then
                sound:Pause()
            elseif sound.SoundId ~= '' then
                sound:Resume()
            else
                play(index > 0 and index or 1)
            end
        end,
        Tooltip = 'Pause or resume the current song'
    })
    MP3Player:CreateButton({
        Name = 'Next song',
        Function = function()
            advance(1)
        end
    })
    MP3Player:CreateButton({
        Name = 'Previous song',
        Function = function()
            advance(-1)
        end
    })
    MP3Player:CreateButton({
        Name = 'Refresh songs',
        Function = function()
            lastScan = tick()
            scan(true)
            refreshHUD()
        end,
        Tooltip = 'Reloads the songs folder'
    })
    Volume = MP3Player:CreateSlider({
        Name = 'Volume',
        Min = 0,
        Max = 100,
        Default = 40,
        Suffix = '%',
        Function = function(val)
            if sound then
                sound.Volume = val / 100
            end
        end
    })
    Shuffle = MP3Player:CreateToggle({
        Name = 'Shuffle',
        Function = applyLoop,
        Tooltip = 'Pick the next song at random instead of in order'
    })
    Loop = MP3Player:CreateToggle({
        Name = 'Loop song',
        Function = applyLoop,
        Tooltip = 'Repeat the current song instead of moving on'
    })
    PlayField = MP3Player:CreateTextBox({
        Name = 'Play song',
        Placeholder = 'song name',
        Function = function(enter)
            if not enter then return end
            local val = PlayField and PlayField.Value or ''
            if val == '' then return end
            scan(false)
            local needle = val:lower()
            for i, track in tracks do
                if track.Name:lower():find(needle, 1, true) then
                    play(i)
                    return
                end
            end
            notif('MP3Player', 'No song matching "' .. val .. '"', 4, 'warning')
        end,
        Tooltip = 'Type part of a song name to jump straight to it'
    })
    Playlist = MP3Player:CreateTextList({
        Name = 'Playlist',
        Placeholder = 'song name',
        Function = function()
            scan(true)
        end,
        Tooltip = 'Songs to play in order, empty plays everything'
    })
    ShowHUD = MP3Player:CreateToggle({
        Name = 'Show HUD',
        Default = true,
        Tooltip = 'Shows the now-playing panel',
        Function = function(callback)
            if MP3Player.Children then
                MP3Player.Children.Visible = callback and MP3Player.Enabled
            end
        end
    })
    local function refreshPulseOptions()
        local on = PulseToBeat and PulseToBeat.Enabled
        local kind = PulseType and PulseType.Value or 'FOV'
        local regions = PulseRegions and PulseRegions.Value or 'Whole'
        if PulseType and PulseType.Object then PulseType.Object.Visible = on end
        if PulseIntensity and PulseIntensity.Object then PulseIntensity.Object.Visible = on end
        if PulseColor and PulseColor.Object then PulseColor.Object.Visible = on and kind == 'Colour' end
        if PulseRegions and PulseRegions.Object then PulseRegions.Object.Visible = on and kind == 'Colour' end
        if pulseWhole then
            pulseWhole.Visible = on and kind == 'Colour'
            pulseWhole.BackgroundTransparency = 1
        end
        for _, edge in ipairs(pulseEdges) do
            edge.Visible = on and kind == 'Colour' and regions == 'Border'
            edge.BackgroundTransparency = 1
        end
        if not on then resetPulse() end
    end

    PulseToBeat = MP3Player:CreateToggle({
        Name = 'Pulse to Beat',
        Function = function()
            refreshPulseOptions()
        end,
        Tooltip = 'Pulses the screen to the beat of the current song'
    })
    PulseType = MP3Player:CreateDropdown({
        Name = 'Type',
        List = { 'FOV', 'Colour' },
        Default = 'FOV',
        Darker = true,
        Function = refreshPulseOptions,
        Tooltip = 'FOV - bumps your field of view\nColour - pulses an overlay',
    })
    PulseIntensity = MP3Player:CreateSlider({
        Name = 'Intensity',
        Min = 1,
        Max = 100,
        Default = 55,
        Suffix = '%',
        Darker = true,
        Tooltip = 'How strong the pulse is',
    })
    PulseColor = MP3Player:CreateColorSlider({
        Name = 'Pulse Colour',
        Darker = true,
        DefaultSat = 0,
        DefaultValue = 1,
        Tooltip = 'Colour used by the Colour pulse type',
    })
    PulseRegions = MP3Player:CreateDropdown({
        Name = 'Regions',
        List = { 'Whole', 'Border' },
        Default = 'Whole',
        Darker = true,
        Function = refreshPulseOptions,
        Tooltip = 'Pulses the whole screen or only its edges',
    })
    refreshPulseOptions()
end)


--@aether-file Utility/AnimationDisabler.lua
run(function()
	local AnimationDisabler
	local scriptStates = {}

	local function stopTrack(track)
		pcall(track.Stop, track, 0)
	end

	local function suppress(character)
		if not AnimationDisabler.Enabled then return end
		local animators = {}

		local function inspect(obj)
			if obj:IsA('LocalScript') and obj.Name == 'Animate' and scriptStates[obj] == nil then
				scriptStates[obj] = obj.Disabled
				obj.Disabled = true
				AnimationDisabler:Clean(obj:GetPropertyChangedSignal('Disabled'):Connect(function()
					if AnimationDisabler.Enabled and not obj.Disabled then
						obj.Disabled = true
					end
				end))
			elseif obj:IsA('Animator') and not animators[obj] then
				animators[obj] = true
				for _, track in obj:GetPlayingAnimationTracks() do
					stopTrack(track)
				end
				AnimationDisabler:Clean(obj.AnimationPlayed:Connect(function(track)
					if AnimationDisabler.Enabled then
						stopTrack(track)
					end
				end))
			end
		end

		for _, obj in character:GetDescendants() do
			inspect(obj)
		end
		AnimationDisabler:Clean(character.DescendantAdded:Connect(inspect))
	end

	AnimationDisabler = vape.Categories.Utility:CreateModule({
		Name = 'AnimationDisabler',
		Function = function(callback)
			if callback then
				if lplr.Character then
					suppress(lplr.Character)
				end
				AnimationDisabler:Clean(lplr.CharacterAdded:Connect(suppress))
			else
				for obj, wasDisabled in scriptStates do
					pcall(function()
						obj.Disabled = wasDisabled
					end)
				end
				table.clear(scriptStates)
			end
		end,
		Tooltip = 'Stops every animation on your character'
	})
end)

