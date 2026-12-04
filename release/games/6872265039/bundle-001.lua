--@aether-file base.lua
local run = function(func)
	local success, result = xpcall(func, debug and debug.traceback or tostring)
	if not success then
		warn('[AetherV2] Skipped a module during startup: '..tostring(result))
	end
	local yieldBuild = shared.vape and shared.vape.YieldBuild
	if yieldBuild then yieldBuild() end
	return success
end
local cloneref = cloneref or function(obj) return obj end

local playersService = cloneref(game:GetService('Players'))
local replicatedStorage = cloneref(game:GetService('ReplicatedStorage'))
local inputService = cloneref(game:GetService('UserInputService'))
local tweenService = cloneref(game:GetService('TweenService'))
local runService = cloneref(game:GetService('RunService')) 
local httpService = cloneref(game:GetService('HttpService'))

local lplr = playersService.LocalPlayer
local vape = shared.vape
local entitylib = vape.Libraries.entity
local sessioninfo = vape.Libraries.sessioninfo
local bedwars = {}

local function notif(...)
	return vape:CreateNotification(...)
end

run(function()
	local function dumpRemote(tab)
		local ind = table.find(tab, 'Client')
		return ind and tab[ind + 1] or ''
	end
	local KnitInit, Knit
	local knitDeadline = tick() + 45
	repeat
		KnitInit, Knit = pcall(function()
			return debug.getupvalue(require(lplr.PlayerScripts.TS.knit).setup, 9)
		end)
		if KnitInit and Knit then break end
		task.wait(0.1)
	until tick() > knitDeadline
	if not (KnitInit and Knit) then
		error('Knit never became available - the game has not finished loading')
	end

	if not debug.getupvalue(Knit.Start, 1) then
		local upvalueDeadline = tick() + 15
		repeat task.wait(0.1) until debug.getupvalue(Knit.Start, 1) or tick() > upvalueDeadline
		if not debug.getupvalue(Knit.Start, 1) then
			error('debug.getupvalue is unavailable on this executor')
		end
	end

	local Flamework = require(replicatedStorage['rbxts_include']['node_modules']['@flamework'].core.out).Flamework
	local igniteDeadline = tick() + 45
	repeat
		local ok, ignited = pcall(debug.getupvalue, Flamework.ignite, 1)
		if not ok or type(ignited) ~= 'boolean' or ignited then break end
		task.wait(0.1)
	until tick() > igniteDeadline
	local controllers = {Built = {}, Ids = {
		'@easy-games/game-core:client/controllers/ability/ability-controller@AbilityController',
		'@easy-games/game-core:client/controllers/notification-controller@NotificationController',
		'@easy-games/lobby:client/controllers/party-controller@PartyController'
	}}
	local function findController(id, again)
		if again or not controllers.Scanned then
			controllers.Scanned = true
			local delta = false
			if identifyexecutor then
				local named, executor = pcall(identifyexecutor)
				delta = named and tostring(executor):lower():find('delta', 1, true) ~= nil
			end
			local ok, core = pcall(function()
				return require(replicatedStorage['rbxts_include']['node_modules']['@flamework'].core.out)
			end)
			local known = ok and type(core) == 'table' and type(core.Reflect) == 'table' and core.Reflect.idToObj or nil
			local singletons
			if delta and ok and type(core) == 'table' and type(core.Modding) == 'table' and type(core.Modding.getSingletons) == 'function' then
				local got, map = pcall(core.Modding.getSingletons)
				singletons = got and type(map) == 'table' and map or nil
			end
			local classes, left = {}, 0
			if type(known) == 'table' and (delta or getgc) then
				for _, wanted in again or controllers.Ids do
					local class = known[wanted]
					if type(class) == 'table' and not classes[class] then
						local built = singletons and rawget(singletons, class)
						if type(built) == 'table' and getmetatable(built) == class then
							controllers.Built[wanted] = built
						else
							classes[class] = wanted
							left += 1
						end
					end
				end
			end
			if left > 0 and not delta and getgc then
				for _, v in getgc(true) do
					if type(v) == 'table' then
						local meta = getmetatable(v)
						local wanted = meta ~= nil and classes[meta]
						if wanted then
							controllers.Built[wanted] = v
							classes[meta] = nil
							left -= 1
							if left == 0 then break end
						end
					end
				end
			end
		end
		return id and controllers.Built[id] or nil
	end
	local missingControllers = {}
	local function resolveController(id)
		local found = findController(id)
		if found then return found end
		local ok, result = pcall(Flamework.resolveDependency, id)
		if ok and result ~= nil then return result end
		local name = id:match('@(%w+)$') or id
		warn('[AetherV2] '..name..' is not available in this place: '..tostring(result))
		local stub = setmetatable({}, {
			__index = function()
				return function() end
			end
		})
		missingControllers[name] = {Id = id, Stub = stub, Tries = 0}
		return stub
	end
	local InventoryUtil = require(replicatedStorage.TS.inventory['inventory-util']).InventoryUtil
	local Client = require(replicatedStorage.TS.remotes).default.Client
	local OldGet, OldBreak = Client.Get
	local function safeGetProto(func, index)
		if not func or not debug or type(debug.getproto) ~= 'function' then return nil end
		local success, proto = pcall(debug.getproto, func, index)
		if success then
			return proto
		else
			warn("function:", func, "index:", index) 
			return nil
		end
	end

	bedwars = setmetatable({
	 	MatchHistroyApp = require(lplr.PlayerScripts.TS.controllers.global["match-history"].ui["match-history-moderation-app"]).MatchHistoryModerationApp,
	 	MatchHistroyController = Knit.Controllers.MatchHistoryController,
		AbilityController = resolveController('@easy-games/game-core:client/controllers/ability/ability-controller@AbilityController'),
		AnimationType = require(replicatedStorage.TS.animation['animation-type']).AnimationType,
		AnimationUtil = require(replicatedStorage['rbxts_include']['node_modules']['@easy-games']['game-core'].out['shared'].util['animation-util']).AnimationUtil,
		AppController = require(replicatedStorage['rbxts_include']['node_modules']['@easy-games']['game-core'].out.client.controllers['app-controller']).AppController,
		BedBreakEffectMeta = require(replicatedStorage.TS.locker['bed-break-effect']['bed-break-effect-meta']).BedBreakEffectMeta,
		BedwarsKitMeta = require(replicatedStorage.TS.games.bedwars.kit['bedwars-kit-meta']).BedwarsKitMeta,
		ClickHold = require(replicatedStorage['rbxts_include']['node_modules']['@easy-games']['game-core'].out.client.ui.lib.util['click-hold']).ClickHold,
		Client = Client,
		ClientConstructor = require(replicatedStorage['rbxts_include']['node_modules']['@rbxts'].net.out.client),
		MatchHistoryController = require(lplr.PlayerScripts.TS.controllers.global['match-history']['match-history-controller']),
		PlayerProfileUIController = require(lplr.PlayerScripts.TS.controllers.global['player-profile']['player-profile-ui-controller']),
		TitleTypes = require(game.ReplicatedStorage.TS.locker.title['title-type']).TitleType,
		TitleTypesMeta =  require(game.ReplicatedStorage.TS.locker.title['title-meta']).TitleMeta,
		EmoteType = require(replicatedStorage.TS.locker.emote['emote-type']).EmoteType,
		GameAnimationUtil = require(replicatedStorage.TS.animation['animation-util']).GameAnimationUtil,
		NotificationController = resolveController('@easy-games/game-core:client/controllers/notification-controller@NotificationController'),
		getIcon = function(item, showinv)
			local itemmeta = bedwars.ItemMeta[item.itemType]
			return itemmeta and showinv and itemmeta.image or ''
		end,
		getInventory = function(plr)
			local suc, res = pcall(function()
				return InventoryUtil.getInventory(plr)
			end)
			return suc and res or {
				items = {},
				armor = {}
			}
		end,
		HudAliveCount = require(lplr.PlayerScripts.TS.controllers.global['top-bar'].ui.game['hud-alive-player-counts']).HudAlivePlayerCounts,
		ItemMeta = debug.getupvalue(require(replicatedStorage.TS.item['item-meta']).getItemMeta, 1),
		Knit = Knit,
		KnockbackUtil = require(replicatedStorage.TS.damage['knockback-util']).KnockbackUtil,
		MageKitUtil = require(replicatedStorage.TS.games.bedwars.kit.kits.mage['mage-kit-util']).MageKitUtil,
		MilestoneRewards = require(replicatedStorage.TS.milestones.milestones).MilestoneRewards,
		NametagController = Knit.Controllers.NametagController,
		PartyController = resolveController('@easy-games/lobby:client/controllers/party-controller@PartyController'),
		ProjectileMeta = require(replicatedStorage.TS.projectile['projectile-meta']).ProjectileMeta,
		QueryUtil = require(replicatedStorage['rbxts_include']['node_modules']['@easy-games']['game-core'].out).GameQueryUtil,
		QueueCard = require(lplr.PlayerScripts.TS.controllers.global.queue.ui['queue-card']).QueueCard,
		QueueMeta = require(replicatedStorage.TS.game['queue-meta']).QueueMeta,
		Roact = require(replicatedStorage['rbxts_include']['node_modules']['@rbxts']['roact'].src),
		RuntimeLib = require(replicatedStorage['rbxts_include'].RuntimeLib),
		SoundList = require(replicatedStorage.TS.sound['game-sound']).GameSound,
		Store = require(lplr.PlayerScripts.TS.ui.store).ClientStore,
		TeamUpgradeMeta = debug.getupvalue(require(replicatedStorage.TS.games.bedwars['team-upgrade']['team-upgrade-meta']).getTeamUpgradeMetaForQueue, 6),
		UILayers = require(replicatedStorage['rbxts_include']['node_modules']['@easy-games']['game-core'].out).UILayers,
		VisualizerUtils = require(lplr.PlayerScripts.TS.lib.visualizer['visualizer-utils']).VisualizerUtils,
		WeldTable = require(replicatedStorage.TS.util['weld-util']).WeldUtil,
		WinEffectMeta = require(replicatedStorage.TS.locker['win-effect']['win-effect-meta']).WinEffectMeta,
		ZapNetworking = require(lplr.PlayerScripts.TS.lib.network),
	}, {
		__index = function(self, ind)
			rawset(self, ind, Knit.Controllers[ind])
			return rawget(self, ind)
		end
	})
	for name, get in {
		GamePlayerUtil = function() return require(replicatedStorage.TS.player['player-util']).GamePlayerUtil end,
		EmoteDisplayMeta = function() return require(replicatedStorage.TS.locker.emote['emote-display-meta']).EmoteDisplayMeta end,
		EmoteMeta = function() return require(replicatedStorage.TS.locker.emote['emote-meta']).EmoteMeta end
	} do
		if rawget(bedwars, name) == nil then
			local ok, value = pcall(get)
			if ok then rawset(bedwars, name, value) end
		end
	end

	local kills = sessioninfo:AddItem('Kills')
	local beds = sessioninfo:AddItem('Beds')
	local wins = sessioninfo:AddItem('Wins')
	local games = sessioninfo:AddItem('Games')

	vape:Clean(function()
		table.clear(bedwars)
	end)
end)

local function activeLobbyKit()
	local values = {
		lplr:GetAttribute('PlayingAsKit'),
		lplr:GetAttribute('PlayingAsKits'),
		lplr:GetAttribute('SelectedKit'),
		lplr:GetAttribute('Kit'),
		lplr:GetAttribute('kit')
	}
	local ready = bedwars.Store ~= nil
	if bedwars.Store then
		local ok, state = pcall(bedwars.Store.getState, bedwars.Store)
		ready = ok and type(state) == 'table'
		if ready then
			local kit = state.Kit or state.kit or {}
			local locker = state.Locker or state.locker or {}
			local bedwarsState = state.Bedwars or state.BedWars or {}
			table.insert(values, 1, kit.kit or kit.equippedKit or kit.selectedKit
				or locker.equippedKit or locker.selectedKit
				or bedwarsState.kit or bedwarsState.equippedKit)
		end
	end
	for _, value in values do
		if value ~= nil and value ~= '' and value ~= 'none' then return tostring(value), true end
	end
	return nil, ready
end

if type(vape.SetGameInfo) == 'function' then
	vape:SetGameInfo({Name = 'BedWars', GetKit = activeLobbyKit})
end


getgenv()._aeroTierReady = true
local function getAccountTier(player)
    return 0
end

getgenv().getAeroTier = function(player)
    return getAccountTier(player)
end  
do
	local remove = {}
	for i, v in vape.Modules do
		if v.Category == 'Combat' then
			table.insert(remove, i)
		end
	end
	for _, i in remove do
		vape:Remove(i)
	end
	for _, v in {'AirWalk', 'AnimationPlayer', 'AntiFling', 'AntiKillParts', 'AutoObby', 'ClickTP', 'DeathSpawn', 'Disabler', 'FastClimb', 'ForceShiftLock', 'Glide',
		'HitBoxes', 'Killaura', 'LongJump', 'NoFallDamage', 'NoSlide', 'Parkour', 'PromptAura', 'StateSpoofer', 'Step', 'TargetStrafe', 'Timer', 'Wallhop'} do
		vape:Remove(v)
	end
end

local spoof = {Fns = {}, Order = {}, Holds = {}}
do
	local function copy(tab)
		local new = {}
		for k, v in tab do
			new[k] = v
		end
		return new
	end
	spoof.copy = copy

	function spoof.edit(tab, keys, fn, index)
		index = index or 1
		if type(tab) ~= 'table' then return tab end
		local key = keys[index]
		local new = copy(tab)
		if index == #keys then
			new[key] = fn(tab[key])
		else
			if type(tab[key]) ~= 'table' then return tab end
			new[key] = spoof.edit(tab[key], keys, fn, index + 1)
		end
		return new
	end

	function spoof.profiles(state, fn)
		state = spoof.edit(state, {'Lobby', 'profileData'}, function(data)
			return type(data) == 'table' and fn(data) or data
		end)
		local viewing = state.Lobby and state.Lobby.currentlyViewingProfileData
		if type(viewing) == 'table' and viewing.userId == lplr.UserId then
			state = spoof.edit(state, {'Lobby', 'currentlyViewingProfileData'}, fn)
		end
		return state
	end

	local function apply(state)
		for _, name in spoof.Order do
			local fn = spoof.Fns[name]
			if fn then
				local ok, result = pcall(fn, state)
				if ok and type(result) == 'table' then
					state = result
				elseif not ok and not spoof.Warned then
					spoof.Warned = true
					warn('[AetherV2] '..name..' could not apply: '..tostring(result))
				end
			end
		end
		return state
	end

	local wrapper
	local function install()
		local store = bedwars.Store
		if spoof.Store then return true end
		if type(store) ~= 'table' or type(rawget(store, '_reducer')) ~= 'function' then return false end
		spoof.Store, spoof.Reducer, spoof.Real = store, store._reducer, store._state
		wrapper = function(_, action)
			spoof.Real = spoof.Reducer(spoof.Real, action)
			if spoof.Watch then
				for _, watcher in spoof.Watch do
					pcall(watcher, action, spoof.Real)
				end
			end
			return apply(spoof.Real)
		end
		store._reducer = wrapper
		return true
	end

	local function uninstall()
		local store = spoof.Store
		if not store then return end
		if store._reducer == wrapper then
			store._reducer = spoof.Reducer
			store._state = spoof.Real
		end
		spoof.Store, spoof.Reducer, spoof.Real, wrapper = nil, nil, nil, nil
		pcall(store.dispatch, store, {type = 'AetherSpoofRefresh'})
	end

	function spoof.Refresh()
		if not spoof.Store or spoof.Queued then return end
		spoof.Queued = true
		task.defer(function()
			spoof.Queued = nil
			if spoof.Store then
				pcall(spoof.Store.dispatch, spoof.Store, {type = 'AetherSpoofRefresh'})
			end
		end)
	end

	function spoof.State()
		if spoof.Store then return spoof.Real end
		local ok, state = pcall(function() return bedwars.Store:getState() end)
		return ok and state or {}
	end

	function spoof.Set(name, fn)
		if not table.find(spoof.Order, name) then
			table.insert(spoof.Order, name)
		end
		spoof.Fns[name] = fn
		if install() then
			spoof.Refresh()
		end
	end

	function spoof.Remove(name)
		local index = table.find(spoof.Order, name)
		if index then
			table.remove(spoof.Order, index)
		end
		spoof.Fns[name] = nil
		if #spoof.Order == 0 and not (spoof.Watch and next(spoof.Watch)) then
			uninstall()
		else
			spoof.Refresh()
		end
	end

	function spoof.OnAction(name, fn)
		spoof.Watch = spoof.Watch or {}
		spoof.Watch[name] = fn
		install()
	end

	function spoof.Hold(name, inst, attribute, value)
		local key = attribute
		local hold = spoof.Holds[key]
		if value == nil then
			if not hold then return end
			local index = table.find(hold.Order, name)
			if index then
				table.remove(hold.Order, index)
			end
			hold.Owners[name] = nil
			local top = hold.Order[#hold.Order]
			if top then
				hold.Value = hold.Owners[top]
			else
				spoof.Holds[key] = nil
				hold.Connection:Disconnect()
				hold.Value = hold.Original
			end
			if inst.Parent and inst:GetAttribute(attribute) ~= hold.Value then
				inst:SetAttribute(attribute, hold.Value)
			end
			return
		end
		if not hold then
			hold = {Original = inst:GetAttribute(attribute), Owners = {}, Order = {}}
			hold.Connection = inst:GetAttributeChangedSignal(attribute):Connect(function()
				local current = inst:GetAttribute(attribute)
				if current ~= hold.Value then
					hold.Original = current
					inst:SetAttribute(attribute, hold.Value)
				end
			end)
			spoof.Holds[key] = hold
		end
		local index = table.find(hold.Order, name)
		if index then
			table.remove(hold.Order, index)
		end
		table.insert(hold.Order, name)
		hold.Owners[name] = value
		hold.Value = value
		if inst:GetAttribute(attribute) ~= value then
			inst:SetAttribute(attribute, value)
		end
	end

	function spoof.HoldValue(name, inst, value)
		local key = name..':'..inst:GetFullName()
		local hold = spoof.Holds[key]
		if value == nil then
			if hold then
				spoof.Holds[key] = nil
				hold.Connection:Disconnect()
				if inst.Parent then
					inst.Value = hold.Original
				end
			end
			return
		end
		if not hold then
			hold = {Original = inst.Value}
			hold.Connection = inst.Changed:Connect(function(current)
				if current ~= hold.Value then
					hold.Original = current
					inst.Value = hold.Value
				end
			end)
			spoof.Holds[key] = hold
		end
		hold.Value = value
		if inst.Value ~= value then
			inst.Value = value
		end
	end

	function spoof.Enum(folder, module, field)
		local values = {}
		local ok, enum = pcall(function()
			local inst = folder and replicatedStorage.TS.locker:FindFirstChild(folder)
			inst = inst and inst:FindFirstChild(module) or replicatedStorage.TS:FindFirstChild(module, true)
			return require(inst)[field]
		end)
		if ok and type(enum) == 'table' then
			for _, v in enum do
				if v ~= 'none' and v ~= 'None' and v ~= '' then
					table.insert(values, v)
				end
			end
		end
		table.sort(values, function(a, b) return tostring(a) < tostring(b) end)
		return values
	end

	vape:Clean(function()
		for key, hold in spoof.Holds do
			pcall(function() hold.Connection:Disconnect() end)
		end
		table.clear(spoof.Holds)
		table.clear(spoof.Order)
		table.clear(spoof.Fns)
		spoof.Watch = nil
		uninstall()
	end)
end


--@aether-file Combat/Sprint.lua
run(function()
	local Sprint
	local old
	
	Sprint = vape.Categories.Combat:CreateModule({
		Name = 'Sprint',
		Function = function(callback)
			if callback then
				if inputService.TouchEnabled then pcall(function() lplr.PlayerGui.MobileUI['2'].Visible = false end) end
				old = bedwars.SprintController.stopSprinting
				bedwars.SprintController.stopSprinting = function(...)
					local call = old(...)
					bedwars.SprintController:startSprinting()
					return call
				end
				Sprint:Clean(entitylib.Events.LocalAdded:Connect(function() bedwars.SprintController:stopSprinting() end))
				bedwars.SprintController:stopSprinting()
			else
				if inputService.TouchEnabled then pcall(function() lplr.PlayerGui.MobileUI['2'].Visible = true end) end
				bedwars.SprintController.stopSprinting = old
				bedwars.SprintController:stopSprinting()
			end
		end,
		Tooltip = 'Keeps you sprinting while you move'
	})
end)


--@aether-file Utility/AutoGamble.lua
run(function()
	local AutoGamble
	local crateKinds, rewardMeta = {}, {}
	pcall(function()
		for kind in require(replicatedStorage.TS['reward-crate']['crate-meta']).CrateMeta do
			crateKinds[kind] = true
		end
	end)
	pcall(function()
		rewardMeta = require(replicatedStorage.TS['reward-crate']['crate-item']['crate-item-meta']).CrateItemMeta
	end)

	local function nextCrate(skip)
		local state = spoof.State()
		local counts = {}
		for _, entry in (state.Consumable and state.Consumable.inventory) or {} do
			if type(entry) == 'table' and crateKinds[entry.consumable] and entry.status == 'inventory' and not tostring(entry.id):find('^aether%-spoof') then
				counts[entry.consumable] = (counts[entry.consumable] or 0) + (entry.amount or 1)
			end
		end
		for kind, count in skip do
			if counts[kind] then
				counts[kind] -= count
			end
		end
		for kind, count in counts do
			if count > 0 then
				return kind
			end
		end
	end

	AutoGamble = vape.Categories.Utility:CreateModule({
		Name = 'AutoGamble',
		Function = function(callback)
			if callback then
				local controller = bedwars.CrateAltarController
				if type(controller) ~= 'table' or type(controller.altars) ~= 'table' then
					notif('AutoGamble', 'The crate stands are not loaded yet', 5, 'warning')
					AutoGamble:Toggle()
					return
				end
				local spawned, opened, placed = {}, setmetatable({}, {__mode = 'k'}), {}
				AutoGamble:Clean(bedwars.Client:GetNamespace('RewardCrate'):Get('CrateOpened'):Connect(function(data)
					if data.openingPlayer == lplr then
						local reward = data.reward and data.reward.itemType
						local meta = rewardMeta[reward]
						notif('AutoGamble', 'Won '..tostring(meta and meta.displayName or reward or 'something'), 5)
					end
				end))
				AutoGamble:Clean(bedwars.Client:GetNamespace('RewardCrate'):Get('CrateAltarDeactivated'):Connect(function(data)
					local id = data and data.altarId
					if id ~= nil then
						spawned[id] = nil
						placed[id] = nil
					end
				end))
				repeat
					local pending = {}
					for id, kind in placed do
						pending[kind] = (pending[kind] or 0) + 1
					end
					for id in controller.altars do
						local crates = controller.activeCrates[id]
						if crates and #crates > 0 then
							for _, crate in crates do
								local crateId = crate.attributes and crate.attributes.crateId
								if crateId and not opened[crate] then
									opened[crate] = true
									pcall(controller.requestOpenCrate, controller, crateId, id)
								end
							end
						elseif not spawned[id] or tick() > spawned[id] then
							local kind = nextCrate(pending)
							if kind then
								spawned[id] = tick() + 3
								placed[id] = kind
								pending[kind] = (pending[kind] or 0) + 1
								pcall(controller.pickCrate, controller, kind, id, false)
							end
						end
					end
					task.wait(0.2)
				until not AutoGamble.Enabled
			end
		end,
		Tooltip = 'Opens your lucky crates on both crate stands'
	})
end)


--@aether-file Render/ClanTagSpoof.lua
run(function()
	local ClanTagSpoof
	local Tags
	local Equipped
	local Colour

	local function apply()
		if not ClanTagSpoof.Enabled then return end
		local tag = Equipped and Equipped.Value
		if not tag or tag == '' or tag == 'None' then
			spoof.Hold('ClanTagSpoof', lplr, 'ClanTag', nil)
			return
		end
		local colour = Color3.fromHSV(Colour.Hue, Colour.Sat, Colour.Value)
		local hex = string.format('#%02X%02X%02X', colour.R * 255, colour.G * 255, colour.B * 255)
		spoof.Hold('ClanTagSpoof', lplr, 'ClanTag', '<font color="'..hex..'">'..tag..'</font>')
	end

	ClanTagSpoof = vape.Categories.Render:CreateModule({
		Name = 'ClanTagSpoof',
		Function = function(callback)
			if callback then
				apply()
			else
				spoof.Hold('ClanTagSpoof', lplr, 'ClanTag', nil)
			end
		end,
		Tooltip = 'Shows a clan tag of your choice next to your name, only on your screen'
	})
	Tags = ClanTagSpoof:CreateTextList({
		Name = 'Clan tags',
		Placeholder = 'Add a tag',
		Function = function(list)
			local options = {}
			for _, tag in list do
				if tag ~= '' and not table.find(options, tag) then
					table.insert(options, tag)
				end
			end
			if Equipped then
				Equipped:Change(#options > 0 and options or {'None'})
				apply()
			end
		end
	})
	Equipped = ClanTagSpoof:CreateDropdown({
		Name = 'Tag',
		List = {'None'},
		Function = apply,
		Tooltip = 'The tag to show'
	})
	Colour = ClanTagSpoof:CreateColorSlider({
		Name = 'Tag colour',
		Function = apply
	})
	if Tags.ListEnabled and #Tags.ListEnabled > 0 then
		Equipped:Change(Tags.ListEnabled)
	end
end)


--@aether-file Utility/LevelBypass.lua
run(function()
	local OriginalLevels: {[any]: number} = {}

	vape.Categories.Utility:CreateModule({
		Name = "LevelBypass",
		Function = function(Callback: boolean)
			if Callback then
				for _, Metadata: any in bedwars.QueueMeta do
					if type(Metadata.playerLevelReq) == "number" and Metadata.playerLevelReq > 0 then
						OriginalLevels[Metadata] = Metadata.playerLevelReq
						Metadata.playerLevelReq = 0
					end
				end
			else
				for Metadata: any, Level: number in OriginalLevels do
					if Metadata.playerLevelReq == 0 then
						Metadata.playerLevelReq = Level
					end
				end
				table.clear(OriginalLevels)
			end
		end,
		Tooltip = 'Removes level locks on lobby queues'
	})
end)


--@aether-file Utility/NameHider.lua
run(function()
	local CoreGui = cloneref(game:GetService('CoreGui'))
	local LocalPlayer = lplr
	local Players = playersService
	local NameHider
	local Replacement
	local ChatTags
	local Level
	local HideOthers
	local Swapped: {[Instance]: string} = setmetatable({}, {__mode = "k"})
	local Watched: {[Instance]: RBXScriptConnection} = setmetatable({}, {__mode = "k"})
	local Patterns: {string} = {}
	local Plain: {string} = {}
	local Shortest: number = math.huge
	local TextClasses: {[string]: boolean} = {TextLabel = true, TextButton = true, TextBox = true}
	local FakeName: string = "hidden"
	local Writing: Instance?
	local OldUsername, OldDisplayName, OldClanTag, OldLevel
	local ChatName
	local SwappedImage = setmetatable({}, {__mode = "k"})
	local WatchedImage = setmetatable({}, {__mode = "k"})
	local Ids: {string} = {}
	local ImageClasses: {[string]: boolean} = {ImageLabel = true, ImageButton = true}
	local TextChat = cloneref(game:GetService("TextChatService"))
	local ChatOld, ChatHook, ChatWarned

	local Refreshing: boolean = false

	local function QueueRefresh()
		if Refreshing or not NameHider or not NameHider.Enabled then
			return
		end
		Refreshing = true

		task.delay(0.35, function()
			Refreshing = false
			if NameHider.Enabled then
				NameHider:Toggle()
				NameHider:Toggle()
			end
		end)
	end

	local function ShouldHidePlayer(Player: Player?)
		return Player and (Player.UserId == LocalPlayer.UserId or HideOthers.Enabled)
	end

	local function AddPlayerNames(Player: Player)
		local Id: string = tostring(Player.UserId)
		if Player.UserId > 0 and not table.find(Ids, Id) then
			table.insert(Ids, Id)
		end
		for _, v: string in {Player.Name, Player.DisplayName, #Id >= 7 and Id or ""} do
			if v ~= "" then
				local LowerName: string = v:lower()
				if not table.find(Plain, LowerName) then
					table.insert(Plain, LowerName)
					Shortest = math.min(Shortest, #LowerName)
				end
			end
			for _, Variant: string in {v, v:lower(), v:upper()} do
				local Pattern: string = (Variant:gsub("%W", "%%%0"))
				if Variant ~= "" and not table.find(Patterns, Pattern) then
					table.insert(Patterns, Pattern)
				end
			end
		end
	end

	local function IsLocal(GamePlayer): boolean
		local Player: Player? = GamePlayer:getPlayer()
		return Player ~= nil and Player.UserId == LocalPlayer.UserId
	end

	local function GetGamePlayerClass()
		local GamePlayer = bedwars.GamePlayerUtil and bedwars.GamePlayerUtil.getGamePlayer(LocalPlayer)
		local Meta = GamePlayer and getmetatable(GamePlayer)
		return Meta and Meta.__index
	end

	local function HasPlayerName(Object: Instance)
		local Ancestor: Instance? = Object.Parent
		for _ = 1, 3 do
			if not Ancestor then
				return nil
			end
			local Label = Ancestor:FindFirstChild("PlayerName", true)
			if Label then
				return Label
			end
			Ancestor = Ancestor.Parent
		end
		return nil
	end

	local function HideLevelObject(Object: Instance)
		if not (Level.Enabled or HideOthers.Enabled) or not TextClasses[Object.ClassName] then
			return
		end
		if not Object.Name:lower():find("level", 1, true) then
			return
		end
		local PlayerName = HasPlayerName(Object)
		if not PlayerName or (not HideOthers.Enabled and not PlayerName.Text:find(FakeName, 1, true)) then
			return
		end

		local function Apply()
			if Writing == Object or not Object.Parent then
				return
			end
			local Text = Object.Text
			if type(Text) ~= "string" or Text == "" then
				return
			end

			Swapped[Object] = Swapped[Object] or Text
			Writing = Object
			Object.Text = ""
			Writing = nil
		end

		Apply()
		if not Watched[Object] then
			Watched[Object] = Object:GetPropertyChangedSignal("Text"):Connect(Apply)
		end
	end

	local function HideLevelSiblings(Object: Instance?)
		if not Object then
			return
		end
		for _, v: Instance in Object:GetDescendants() do
			HideLevelObject(v)
		end
	end

	local function ReplaceText(Object: Instance)
		if Writing == Object then
			return
		end

		local Text = Object.Text
		if type(Text) ~= "string" or #Text < Shortest then
			return
		end

		local Hit: boolean = false
		for _, v: string in Plain do
			if Text:find(v, 1, true) then
				Hit = true
				break
			end
		end
		if not Hit then
			local LowerText: string = Text:lower()
			for _, v: string in Plain do
				if LowerText:find(v, 1, true) then
					Hit = true
					break
				end
			end
		end
		if not Hit then
			return
		end

		local NewText: string = Text
		local Escaped: string = FakeName:gsub("%%", "%%%%")
		for _, v: string in Patterns do
			if NewText:find(v) then
				NewText = NewText:gsub(v, Escaped)
			end
		end
		if NewText == Text then
			return
		end

		Swapped[Object] = Text
		Object:SetAttribute("NickHiderOriginalText", Text)
		Writing = Object
		Object.Text = NewText
		Writing = nil
		HideLevelSiblings(Object.Parent)

		if not Watched[Object] then
			Watched[Object] = Object:GetPropertyChangedSignal("Text"):Connect(function()
				ReplaceText(Object)
			end)
		end
	end

	local function ReplaceImage(Object: Instance)
		if Writing == Object then
			return
		end
		local Image: string = Object.Image
		if type(Image) ~= "string" or Image == "" then
			return
		end
		local Hit: boolean = false
		for _, Id: string in Ids do
			if Image:find(Id, 1, true) then
				Hit = true
				break
			end
		end
		if not Hit then
			return
		end
		SwappedImage[Object] = Image
		Writing = Object
		Object.Image = ""
		Writing = nil
		if not WatchedImage[Object] then
			WatchedImage[Object] = Object:GetPropertyChangedSignal("Image"):Connect(function()
				ReplaceImage(Object)
			end)
		end
	end

	local function HideObject(Object: Instance)
		local Class: string = Object.ClassName
		if TextClasses[Class] then
			ReplaceText(Object)
		elseif ImageClasses[Class] then
			ReplaceImage(Object)
		end
	end

	local function ScrubChat(Text: string?): (string?, boolean)
		if type(Text) ~= "string" or Text == "" then
			return Text, false
		end
		local NewText: string = Text
		local Escaped: string = FakeName:gsub("%%", "%%%%")
		for _, v: string in Patterns do
			if NewText:find(v) then
				NewText = NewText:gsub(v, Escaped)
			end
		end
		return NewText, NewText ~= Text
	end

	local function UnhookChat()
		if not ChatHook then
			return
		end
		local Current = getcallbackvalue and select(2, pcall(getcallbackvalue, TextChat, "OnIncomingMessage"))
		if Current == ChatHook or not getcallbackvalue then
			TextChat.OnIncomingMessage = ChatOld
		end
		ChatHook, ChatOld = nil, nil
	end

	local function HookChat()
		if ChatHook or not (NameHider.Enabled and ChatName.Enabled) then
			return
		end
		if not getcallbackvalue then
			if not ChatWarned then
				ChatWarned = true
				vape:CreateNotification("NameHider", "Your executor cannot read the chat callback, so your name stays in chat", 6, "warning")
			end
			return
		end
		local Ok, Old = pcall(getcallbackvalue, TextChat, "OnIncomingMessage")
		ChatOld = Ok and type(Old) == "function" and Old or nil
		local Original = ChatOld
		ChatHook = function(Message)
			local Props
			if Original then
				local OkCall, Result = pcall(Original, Message)
				Props = OkCall and Result or nil
			end
			if not (NameHider.Enabled and ChatName.Enabled) then
				return Props
			end
			local Prefix, HidPrefix = ScrubChat(Props and Props.PrefixText ~= "" and Props.PrefixText or Message.PrefixText)
			local Text, HidText = ScrubChat(Props and Props.Text ~= "" and Props.Text or Message.Text)
			if HidPrefix or HidText then
				Props = Props or Instance.new("TextChatMessageProperties")
				if HidPrefix then
					Props.PrefixText = Prefix
				end
				if HidText then
					Props.Text = Text
				end
			end
			return Props
		end
		TextChat.OnIncomingMessage = ChatHook
	end

	local function HiddenGui()
		if type(gethui) ~= "function" then return nil end
		local ok, root = pcall(gethui)
		return ok and typeof(root) == "Instance" and root or nil
	end

	local function Watch(Root: Instance?)
		if not Root then
			return
		end

		if vape.ThreadFix then
			setthreadidentity(8)
		end
		NameHider:Clean(Root.DescendantAdded:Connect(function(Object: Instance)
			if NameHider.Enabled then
				HideObject(Object)
				HideLevelObject(Object)
			end
		end))

		local Clock: number = os.clock()
		for _, v: Instance in Root:GetDescendants() do
			HideObject(v)
			HideLevelObject(v)

			if os.clock() - Clock > 0.002 then
				task.wait()
				if not NameHider.Enabled then
					return
				end
				Clock = os.clock()

				if vape.ThreadFix then
					setthreadidentity(8)
				end
			end
		end
	end

	NameHider = vape.Categories.Utility:CreateModule({
		Name = "NameHider",
		ConfigName = "NameHider",
		Function = function(Callback: boolean)
			if Callback then
				table.clear(Patterns)
				table.clear(Plain)
				table.clear(Ids)
				Shortest = math.huge
				for _, v: Player in Players:GetPlayers() do
					if v == LocalPlayer or HideOthers.Enabled then
						AddPlayerNames(v)
					end
				end

				FakeName = Replacement.Value ~= "" and Replacement.Value or "hidden"
				for _, v: string in Patterns do
					if FakeName:find(v) then
						FakeName = "hidden"
						break
					end
				end

				local GamePlayer = GetGamePlayerClass()
				if GamePlayer and not OldUsername then
					OldUsername, OldDisplayName = GamePlayer.getUsername, GamePlayer.getDisplayName
					OldClanTag, OldLevel = GamePlayer.getClanTag, GamePlayer.getLevel
					GamePlayer.getUsername = function(self, ...)
						local Player: Player? = self:getPlayer()
						return ShouldHidePlayer(Player) and FakeName or OldUsername(self, ...)
					end
					GamePlayer.getDisplayName = function(self, ...)
						local Player: Player? = self:getPlayer()
						return ShouldHidePlayer(Player) and FakeName or OldDisplayName(self, ...)
					end
					GamePlayer.getClanTag = function(self, ...)
						return IsLocal(self) and ChatTags.Enabled and "" or OldClanTag(self, ...)
					end
					GamePlayer.getLevel = function(self, ...)
						local Player: Player? = self:getPlayer()
						if Player and (HideOthers.Enabled or (Player.UserId == LocalPlayer.UserId and Level.Enabled)) then
							return -1
						end
						return OldLevel(self, ...)
					end
				end

				HookChat()
				for _, v: Instance? in {LocalPlayer:FindFirstChildOfClass("PlayerGui"), CoreGui, HiddenGui(), workspace} do
					Watch(v)
				end

				NameHider:Clean(LocalPlayer.CharacterAdded:Connect(function(Character: Model)
					if NameHider.Enabled then
						Watch(Character)
					end
				end))
				NameHider:Clean(Players.PlayerAdded:Connect(function()
					if HideOthers.Enabled then
						QueueRefresh()
					end
				end))
				NameHider:Clean(Players.PlayerRemoving:Connect(function()
					if HideOthers.Enabled then
						QueueRefresh()
					end
				end))
			else
				local GamePlayer = GetGamePlayerClass()
				if OldUsername and GamePlayer then
					GamePlayer.getUsername, GamePlayer.getDisplayName = OldUsername, OldDisplayName
					GamePlayer.getClanTag, GamePlayer.getLevel = OldClanTag, OldLevel
					OldUsername, OldDisplayName, OldClanTag, OldLevel = nil, nil, nil, nil
				end
				if vape.ThreadFix then
					setthreadidentity(8)
				end

				for _, v: RBXScriptConnection in Watched do
					v:Disconnect()
				end
				table.clear(Watched)

				for Object: Instance, v: string in Swapped do
					if Object.Parent then
						Writing = Object
						Object.Text = v
						Object:SetAttribute("NickHiderOriginalText", nil)
					end
				end
				Writing = nil
				table.clear(Swapped)

				UnhookChat()
				for _, v: RBXScriptConnection in WatchedImage do
					v:Disconnect()
				end
				table.clear(WatchedImage)
				for Object: Instance, OriginalImage: string in SwappedImage do
					if Object.Parent then
						Writing = Object
						Object.Image = OriginalImage
					end
				end
				Writing = nil
				table.clear(SwappedImage)
			end
		end,
		Tooltip = 'Replaces your name, user id and avatar picture everywhere on your screen, chat included',
		ExtraText = function()
			return Replacement.Value ~= "" and Replacement.Value or "hidden"
		end
	})

	Replacement = NameHider:CreateTextBox({
		Name = "Name",
		Function = QueueRefresh,
		Default = "hidden"
	})
	ChatName = NameHider:CreateToggle({
		Name = "Change chat name",
		Default = true,
		Function = function(Callback: boolean)
			if not NameHider.Enabled then
				return
			end
			if Callback then
				HookChat()
			else
				UnhookChat()
			end
		end,
		Tooltip = 'Shows the name above instead of yours in new chat messages'
	})
	local Hide = NameHider:CreateMultiDropdown({
		Name = "Hide",
		List = {"Others", "Chat tags", "Level"},
		Default = {"Chat tags", "Level"},
		Function = QueueRefresh,
		Tooltip = 'What to hide on your screen'
	})
	local function flag(name)
		return setmetatable({}, {__index = function(_, key)
			if key == "Enabled" then
				return Hide:Has(name)
			end
		end})
	end
	HideOthers, ChatTags, Level = flag("Others"), flag("Chat tags"), flag("Level")
end)


--@aether-file Utility/RegionLock.lua
run(function()
	local HttpService = httpService
	local RegionLock
	local Regions

	RegionLock = vape.Categories.Utility:CreateModule({
		Name = "RegionLock",
		Function = function(Callback: boolean)
			writefile(`MeowClient/profiles/regionlock.txt`, tostring(Callback))
			getgenv().regionLockActive = Callback
		end,
		Tooltip = 'Skips matches hosted outside your chosen regions'
	})

	Regions = RegionLock:CreateTextList({
		Name = "Regions",
		Placeholder = "NA / EU / SEA",
		Default = {"NA", "EU", "SEA"},
		Function = function()
			if not Regions then
				return
			end
			for i: number, v: string in Regions.List do
				Regions.List[i] = v:gsub("%s+", ""):upper()
			end
			for i: number, v: string in Regions.ListEnabled do
				Regions.ListEnabled[i] = v:gsub("%s+", ""):upper()
			end
		end,
		Tooltip = 'Regions to accept'
	})
end)


--@aether-file Utility/SetEmote.lua
run(function()
	local Entity = entitylib
	local LocalPlayer = lplr
	local TweenService = tweenService
	local SetEmote
	local Emote
	local Track: AnimationTrack?
	local Billboard: BillboardGui?
	local Moved: RBXScriptConnection?

	local List, EmoteTypes = {}, {}
	for EmoteType: any, v: any in bedwars.EmoteMeta do
		if EmoteType ~= bedwars.EmoteType.NONE and v.name and not EmoteTypes[v.name] then
			EmoteTypes[v.name] = EmoteType
			table.insert(List, v.name)
		end
	end
	table.sort(List)

	local function CancelEmote()
		if Moved then
			Moved:Disconnect()
			Moved = nil
		end
		if Track then
			Track:Stop()
			Track:Destroy()
			Track = nil
		end
		if Billboard then
			Billboard:Destroy()
			Billboard = nil
		end

		local Maid = bedwars.EmoteController and bedwars.EmoteController.emoteAudioMaids and bedwars.EmoteController.emoteAudioMaids[LocalPlayer.UserId]
		if Maid then
			Maid:DoCleaning()
		end

		if Entity.isAlive and LocalPlayer.Character:GetAttribute("PlayingEmote") then
			LocalPlayer.Character:SetAttribute("PlayingEmote", nil)
		end
	end

	SetEmote = vape.Categories.Utility:CreateModule({
		Name = "SetEmote",
		Function = function(Callback: boolean)
			if Callback then
				SetEmote:Toggle()
				if Entity.isAlive then
					local EmoteType = EmoteTypes[Emote.Value]
					local Meta = bedwars.EmoteMeta[EmoteType]
					if Meta then
						LocalPlayer.Character:SetAttribute("PlayingEmote", EmoteType)
						local PlayBeginSounds = bedwars.EmoteController and (bedwars.EmoteController.createEmoteBeginAudioPlayers or bedwars.EmoteController.playEmoteBeginSounds)
						if PlayBeginSounds then
							PlayBeginSounds(bedwars.EmoteController, EmoteType, LocalPlayer)
						end
						local Animation = Meta.animation
						if not Animation and Meta.emoteDisplayType then
							local Display = bedwars.EmoteDisplayMeta[Meta.emoteDisplayType]
							Animation = Display and Display.animation
						end
						if Animation then
							Track = LocalPlayer.Character.Humanoid:LoadAnimation(bedwars.GameAnimationUtil:getAnimation(Animation.type))
							Track.Looped = Animation.looped or false
							Track:Play(nil, nil, Animation.speed or 1)
						end
						if not Meta.animation then
							local Gui: BillboardGui = Instance.new("BillboardGui")
							Billboard = Gui
							Gui.Size = UDim2.fromScale(6, 2.5)
							Gui.StudsOffset = Vector3.new(0, 2, 0)
							Gui.AlwaysOnTop = true
							Gui.Adornee = LocalPlayer.Character.Head

							local Image: ImageLabel = Instance.new("ImageLabel")
							Image.AnchorPoint = Vector2.new(0.5, 1)
							Image.Position = UDim2.fromScale(0.5, 1)
							Image.Size = UDim2.fromScale(0, 0)
							Image.Image = Meta.image
							Image.BackgroundTransparency = 1
							Image.ImageTransparency = 1
							Image.ScaleType = Enum.ScaleType.Fit
							Image.Parent = Gui

							Gui.Parent = LocalPlayer.Character.Head
							TweenService:Create(Image, TweenInfo.new(0.4, Enum.EasingStyle.Exponential, Enum.EasingDirection.Out), {
								Position = UDim2.fromScale(0.5, 0.5),
								Size = UDim2.fromScale(1, 1),
								ImageTransparency = 0
							}):Play()
						end
						if Meta.allowMovement then
							task.delay(6, CancelEmote)
						else
							Moved = LocalPlayer.Character.Humanoid:GetPropertyChangedSignal("MoveDirection"):Connect(CancelEmote)
						end
					end
				end
			end
		end,
		Tooltip = 'Plays the selected emote on your character'
	})

	Emote = SetEmote:CreateDropdown({
		Name = "Emote",
		List = List,
		Default = "nightmare"
	})
end)


--@aether-file Utility/ViewMatchHistory.lua
run(function()
	local ViewMatchHistory
	ViewMatchHistory = vape.Categories.Utility:CreateModule({
		Name = "ViewMatchHistory",
		Function = function(callback)
			if callback then
				ViewMatchHistory:Toggle(false)
				local d = nil
				bedwars.MatchHistroyController:requestMatchHistory(lplr.Name):andThen(function(Data)
					if Data then
						bedwars.AppController:openApp({app = bedwars.MatchHistroyApp,appId = "MatchHistoryApp",},Data)
					end
				end)
			else
				return
			end
		end,
		Tooltip = "Opens your match history"
	})																								
end)


--@aether-file Render/OGNameTags.lua
run(function()
	local OGNameTags
	local Players = game:GetService("Players")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local CollectionService = game:GetService("CollectionService")
	local LP = Players.LocalPlayer
	local FLAME_IMAGE = "rbxassetid://7101948108"
	local BedwarsImageId = require(ReplicatedStorage.TS.image["image-id"]).BedwarsImageId
	local TITLE_STROKE_TRANSP = nil
	local WIN_TEXT_PULL_LEFT = 14
	local ORIGINAL_NAMETAG_SCALE = 1.17
	local TITLE_TEXT_SIZE = 14
	local FLAME_ASPECT_RATIO = 0.8
	
	local KnitClient
	do
		local ok, knitMod = pcall(function()
			return require(ReplicatedStorage.rbxts_include.node_modules["@easy-games"].knit.src).KnitClient
		end)
		if ok then KnitClient = knitMod end
	end
	
	local function divisionToRankKey(division)
		if division >= 0 and division <= 3 then return "BRONZE_RANK"
		elseif division >= 4 and division <= 7 then return "SILVER_RANK"
		elseif division >= 8 and division <= 11 then return "GOLD_RANK"
		elseif division >= 12 and division <= 15 then return "PLATINUM_RANK"
		elseif division >= 16 and division <= 19 then return "DIAMOND_RANK"
		elseif division >= 20 and division <= 23 then return "EMERALD_RANK"
		elseif division == 24 then return "NIGHTMARE_RANK"
		end
		return "RANDOM_KIT_RENDER"
	end
	
	local function requestNametagData(callback)
		if not KnitClient or not KnitClient.Controllers or not KnitClient.Controllers.NametagController then return end
		local ctrl = KnitClient.Controllers.NametagController
		local ok, promise = pcall(function()
			return ctrl:requestNametagData(LP)
		end)
		if not ok or not promise then return end
		if typeof(promise) == "table" and promise.andThen then
			promise:andThen(function(data) callback(data) end)
		end
	end
	
	local function findLocalOriginalNametag(char)
		local head = char:FindFirstChild("Head")
		if not head then return nil end
		
		local direct = head:FindFirstChild("Nametag")
		if direct and direct:IsA("BillboardGui") then
			return direct
		end
		
		for _, gui in ipairs(CollectionService:GetTagged("EntityNameTag")) do
			if gui:IsA("BillboardGui") and (gui.Adornee == head or gui:IsDescendantOf(char)) then
				return gui
			end
		end
		
		return nil
	end
	
	local function scaleOriginalNametagSlightly(originalGui)
		if not originalGui then return end
		
		local attrW = originalGui:GetAttribute("BaseSizeW")
		local attrH = originalGui:GetAttribute("BaseSizeH")
		
		if type(attrW) ~= "number" or type(attrH) ~= "number" then
			originalGui:SetAttribute("BaseSizeW", originalGui.Size.X.Scale)
			originalGui:SetAttribute("BaseSizeH", originalGui.Size.Y.Scale)
			attrW = originalGui.Size.X.Scale
			attrH = originalGui.Size.Y.Scale
		end
		
		local w = (attrW or originalGui.Size.X.Scale) * ORIGINAL_NAMETAG_SCALE
		local h = (attrH or originalGui.Size.Y.Scale) * ORIGINAL_NAMETAG_SCALE
		
		originalGui.Size = UDim2.fromScale(w, h)
	end
	
	local function hideMiddleNameAndLevel(originalGui)
		if not originalGui then return end
		
		local container = originalGui:FindFirstChild("DisplayNameContainer", true)
		if container and container:IsA("GuiObject") then container.Visible = false end
		
		local nameLabel = originalGui:FindFirstChild("DisplayName", true)
		if nameLabel and nameLabel:IsA("TextLabel") then nameLabel.Visible = false end
		
		for _, d in ipairs(originalGui:GetDescendants()) do
			if d:IsA("TextLabel") then
				local t = tostring(d.Text or "")
				if t:match("^%(%d+%)") then d.Visible = false end
			end
		end
	end
	
	local function hideOldWinStreakOnly(originalGui)
		if not originalGui then return end
		
		for _, d in ipairs(originalGui:GetDescendants()) do
			if d:IsA("TextLabel") then
				local name = string.lower(d.Name or "")
				local txt = tostring(d.Text or "")
				if name:find("winstreak") or name:find("streak") or txt:find("🔥") then
					d.Visible = false
				end
			elseif d:IsA("ImageLabel") then
				local name = string.lower(d.Name or "")
				local img = tostring(d.Image or "")
				if name:find("winstreak") or name:find("streak") or img == FLAME_IMAGE then
					d.Visible = false
				end
			end
		end
	end
	
	local RANK_ICON_IMAGES = {}
	do
		local keys = {
			"BRONZE_RANK","SILVER_RANK","GOLD_RANK","PLATINUM_RANK",
			"DIAMOND_RANK","EMERALD_RANK","NIGHTMARE_RANK",
		}
		for _, k in ipairs(keys) do
			local img = BedwarsImageId[k]
			if type(img) == "string" and img ~= "" then
				RANK_ICON_IMAGES[img] = true
			end
		end
	end
	
	local function hideOldRankIconOnly(originalGui)
		if not originalGui then return end
		
		for _, d in ipairs(originalGui:GetDescendants()) do
			if d:IsA("ImageLabel") then
				local name = string.lower(d.Name or "")
				local img = tostring(d.Image or "")
				
				if RANK_ICON_IMAGES[img] then
					d.Visible = false
				elseif name:find("rank") or name:find("division") or name:find("elo") then
					d.Visible = false
				end
			end
		end
	end
	
	local function fixRoleTextScaling(originalGui)
		if not originalGui then return end
		
		for _, d in ipairs(originalGui:GetDescendants()) do
			if d:IsA("TextLabel") then
				local name = string.lower(d.Name or "")
				
				if name:find("title") or name:find("playertitle") or name:find("role") then
					d.TextScaled = true
					
					if TITLE_STROKE_TRANSP ~= nil then
						d.TextStrokeTransparency = TITLE_STROKE_TRANSP
					end
				end
			end
		end
	end
	
	local function hideOtherLocalBillboards(char)
		for _, inst in ipairs(char:GetDescendants()) do
			if inst:IsA("BillboardGui") and not CollectionService:HasTag(inst, "EntityNameTag") then
				if inst.Name ~= "LocalRankStreakGui" then
					inst.Enabled = false
				end
			end
		end
	end
	
	local function createHeadLockedGui(head)
		local existing = head:FindFirstChild("LocalRankStreakGui")
		if existing and existing:IsA("BillboardGui") then
			return existing
		end
		
		local bb = Instance.new("BillboardGui")
		bb.Name = "LocalRankStreakGui"
		bb.Parent = head
		bb.Adornee = head
		bb.AlwaysOnTop = true
		bb.ResetOnSpawn = false
		bb.MaxDistance = 1000
		
		bb.Size = UDim2.fromScale(7.2, 0.9)
		bb.StudsOffset = Vector3.new(0.44, 1.45, 0)
		
		local main = Instance.new("Frame")
		main.BackgroundTransparency = 1
		main.Size = UDim2.fromScale(1, 1)
		main.Parent = bb
		
		local row = Instance.new("Frame")
		row.Name = "Row"
		row.BackgroundTransparency = 1
		row.AnchorPoint = Vector2.new(0.5, 0.5)
		row.Position = UDim2.fromScale(0.525, 0.5)
		row.Size = UDim2.fromScale(1, 1)
		row.Parent = main
		
		local layout = Instance.new("UIListLayout")
		layout.FillDirection = Enum.FillDirection.Horizontal
		layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
		layout.VerticalAlignment = Enum.VerticalAlignment.Center
		layout.Padding = UDim.new(0, 10)  
		layout.Parent = row
		
		local rank = Instance.new("ImageLabel")
		rank.Name = "RankIcon"
		rank.BackgroundTransparency = 1
		rank.Size = UDim2.fromScale(0.16, 0.95)
		rank.Parent = row
		local rAspect = Instance.new("UIAspectRatioConstraint")
		rAspect.AspectRatio = 1
		rAspect.Parent = rank
		
		local winGroup = Instance.new("Frame")
		winGroup.Name = "WinGroup"
		winGroup.BackgroundTransparency = 1
		winGroup.Size = UDim2.fromScale(0.28, 1.05)  
		winGroup.Parent = row
		
		local flame = Instance.new("ImageLabel")
		flame.Name = "WinFlame"
		flame.BackgroundTransparency = 1
		flame.Image = FLAME_IMAGE
		flame.AnchorPoint = Vector2.new(0, 0.5)
		flame.Position = UDim2.fromScale(0, 0.5)
		flame.Size = UDim2.fromScale(0.24, 1.05)
		flame.Parent = winGroup
		
		local fAspect = Instance.new("UIAspectRatioConstraint")
		fAspect.AspectRatio = FLAME_ASPECT_RATIO  
		fAspect.Parent = flame
		
		local num = Instance.new("TextLabel")
		num.Name = "WinStreak"
		num.BackgroundTransparency = 1
		num.Font = Enum.Font.Gotham
		num.TextColor3 = Color3.fromRGB(255, 255, 255)
		num.TextStrokeTransparency = 1
		num.TextXAlignment = Enum.TextXAlignment.Left
		num.TextYAlignment = Enum.TextYAlignment.Center
		
		num.TextScaled = true
		
		num.AnchorPoint = Vector2.new(0, 0.5)
		num.Position = UDim2.fromScale(0.28, 0.5) 
		num.Size = UDim2.new(0.72, 0, 0.94, 0)   
		num.Parent = winGroup
		
		local winLayout = Instance.new("UIListLayout")
		winLayout.FillDirection = Enum.FillDirection.Horizontal
		winLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
		winLayout.VerticalAlignment = Enum.VerticalAlignment.Center
		winLayout.Padding = UDim.new(0, 2)
		winLayout.Parent = winGroup
		
		return bb
	end
	
	local function forceWinTextStyle(gui) end
	
	local function updateGui(gui, data)
		if not gui then return end
		
		local streak = 0
		local division = -1
		if data then
			if data.winstreak ~= nil then streak = tonumber(data.winstreak) or 0 end
			if data.rankDivision ~= nil then division = tonumber(data.rankDivision) or -1 end
		end
		
		local rank = gui:FindFirstChild("RankIcon", true)
		if rank and rank:IsA("ImageLabel") then
			local key = divisionToRankKey(division)
			rank.Image = BedwarsImageId[key] or ""
		end
		
		local flame = gui:FindFirstChild("WinFlame", true)
		if flame and flame:IsA("ImageLabel") then
			flame.Image = FLAME_IMAGE
		end
		
		local num = gui:FindFirstChild("WinStreak", true)
		if num and num:IsA("TextLabel") then
			num.Text = tostring(streak)
		end
		
		forceWinTextStyle(gui)
	end
	
	local activeLoop = nil
	
	local function setup(char)
		local head = char:WaitForChild("Head", 5)
		if not head then return end
		
		local headGui = createHeadLockedGui(head)
		
		activeLoop = task.spawn(function()
			while char.Parent and OGNameTags.Enabled do
				task.wait(0.25)
				
				hideOtherLocalBillboards(char)
				
				local original = findLocalOriginalNametag(char)
				if original then
					hideMiddleNameAndLevel(original)
					hideOldWinStreakOnly(original)
					hideOldRankIconOnly(original)
				end
				
				requestNametagData(function(data)
					updateGui(headGui, data)
				end)
				
				forceWinTextStyle(headGui)
			end
		end)
	end
	
	local function cleanup()
		if activeLoop then
			task.cancel(activeLoop)
			activeLoop = nil
		end
		
		if LP.Character then
			local head = LP.Character:FindFirstChild("Head")
			if head then
				local customGui = head:FindFirstChild("LocalRankStreakGui")
				if customGui then
					customGui:Destroy()
				end
			end
		end
		
		if LP.Character then
			local original = findLocalOriginalNametag(LP.Character)
			if original then
				local attrW = original:GetAttribute("BaseSizeW")
				local attrH = original:GetAttribute("BaseSizeH")
				if attrW and attrH then
					original.Size = UDim2.fromScale(attrW, attrH)
				end
				
				for _, d in ipairs(original:GetDescendants()) do
					if d:IsA("GuiObject") then
						d.Visible = true
					end
				end
			end
		end
	end
	
	OGNameTags = vape.Categories.Render:CreateModule({
		Name = 'OGNameTags',
		Function = function(callback)
			if callback then
				if LP.Character then
					setup(LP.Character)
				end
				
				OGNameTags:Clean(LP.CharacterAdded:Connect(function(char)
					setup(char)
				end))
			else
				cleanup()
			end
		end,
		Tooltip = 'Shows a custom nametag in the lobby'
	})
	
	local TitleSizeSlider = OGNameTags:CreateSlider({
		Name = 'Title Scale',
		Min = 1.0,
		Max = 1.5,
		Default = 1.17,
		Decimal = 100,
		Function = function(val)
			ORIGINAL_NAMETAG_SCALE = val
			if LP.Character and OGNameTags.Enabled then
				local original = findLocalOriginalNametag(LP.Character)
				if original then
					scaleOriginalNametagSlightly(original)
					fixRoleTextScaling(original)
				end
			end
		end,
		Tooltip = 'Makes your title on the nametag bigger'
	})
end)


--@aether-file Render/TitleSpoof.lua
run(function()
	local TitleSpoof
	local Title
	local titles = spoof.Enum('title', 'title-type', 'TitleType')

	local function apply()
		if not TitleSpoof.Enabled or not Title.Value or Title.Value == 'None' then return end
		local title = Title.Value
		spoof.Hold('TitleSpoof', lplr, 'TitleType', title)
		spoof.Set('TitleSpoof', function(state)
			state = spoof.edit(state, {'Locker', 'selectedTitle'}, function() return title end)
			return spoof.edit(state, {'Locker', 'titles'}, function(owned)
				owned = table.clone(type(owned) == 'table' and owned or {})
				if not table.find(owned, title) then
					table.insert(owned, title)
				end
				return owned
			end)
		end)
	end

	TitleSpoof = vape.Categories.Render:CreateModule({
		Name = 'TitleSpoof',
		Function = function(callback)
			if callback then
				apply()
			else
				spoof.Hold('TitleSpoof', lplr, 'TitleType', nil)
				spoof.Remove('TitleSpoof')
			end
		end,
		Tooltip = 'Shows any title above your head and in your locker, only on your screen'
	})
	Title = TitleSpoof:CreateDropdown({
		Name = 'Title',
		Searchable = true,
		List = titles,
		Function = apply
	})
end)


--@aether-file Render/LeaderboardSpoof.lua
run(function()
	local LeaderboardSpoof
	local RS = game.ReplicatedStorage

	local CURRENT_BOARD = "Ranked"
	local CUSTOM_POSITION = 1
	local CUSTOM_STAT = 5000
	local SHOW_IN_LIST = true
	local savedFullLeaderboards = nil

	local ClientStore
	pcall(function() ClientStore = bedwars.Store end)

	local function getBoardKey()
		if CURRENT_BOARD == "Ranked" then
			local key = "RankPoints_S15"
			pcall(function()
				key = require(RS.TS.rank["rank-util"]).RankUtil.activeRankMeta.leaderboard
			end)
			return key, true
		elseif CURRENT_BOARD == "Overall Wins" then
			return "OverallWins", false
		elseif CURRENT_BOARD == "Monthly Wins" then
			return "Wins", false
		elseif CURRENT_BOARD == "Top Gifters" then
			return "gift_leaderboard", false
		end
		return nil, false
	end

	local function computeRankDisplay(totalRP)
		local result = nil
		pcall(function()
			local RankMeta = require(RS.TS.rank["rank-meta"]).RankMeta
			local divisionIndex = math.min(math.floor(totalRP / 100), 24) 
			local remainder = totalRP - divisionIndex * 100            
			local rankInfo = RankMeta[divisionIndex]
			if rankInfo then
				result = {
					image = rankInfo.image,
					rankName = rankInfo.name,
					rankStatValue = remainder,   
				}
			end
		end)
		return result
	end

	local function buildBoard(currentBoardData, boardKey, isRanked)
		local lp = game.Players.LocalPlayer
		local rankDisplay = isRanked and computeRankDisplay(CUSTOM_STAT) or nil
		local localUser = {
			username = lp.Name,
			avatarImage = "rbxthumb://type=AvatarHeadShot&id=" .. lp.UserId .. "&w=60&h=60",
			statValue = rankDisplay and rankDisplay.rankStatValue or CUSTOM_STAT,
			userId = lp.UserId,
		}
		if rankDisplay then
			localUser.statRank = rankDisplay
		end
		local users = {}
		if currentBoardData and currentBoardData.users then
			for _, u in ipairs(currentBoardData.users) do
				if u.userId ~= lp.UserId then
					table.insert(users, u)
				end
			end
		end
		if SHOW_IN_LIST then
			local pos = math.max(1, math.min(CUSTOM_POSITION, #users + 1))
			table.insert(users, pos, localUser)
		end
		local newData = {}
		if currentBoardData then
			for k, v in currentBoardData do
				newData[k] = v
			end
		end
		newData.lastRefresh = newData.lastRefresh or os.time()
		newData.users = users
		newData.leaderboardPosition = CUSTOM_POSITION
		newData.localStatValue = rankDisplay and rankDisplay.rankStatValue or CUSTOM_STAT
		if rankDisplay then
			newData.localStatRank = rankDisplay
		end
		return newData
	end

	local function doDispatch()
		if not LeaderboardSpoof.Enabled then return end
		local boardKey, isRanked = getBoardKey()
		if not boardKey then return end
		spoof.Set('LeaderboardSpoof', function(state)
			return spoof.edit(state, {'Leaderboard', 'leaderboards'}, function(boards)
				local new = spoof.copy(type(boards) == 'table' and boards or {})
				new[boardKey] = buildBoard(new[boardKey], boardKey, isRanked)
				return new
			end)
		end)
	end

	local function doRevert()
		spoof.Remove('LeaderboardSpoof')
	end

	LeaderboardSpoof = vape.Categories.Render:CreateModule({
		Name = "LeaderboardSpoof",
		Function = function(enabled)
			if enabled then doDispatch() else doRevert() end
		end,
		Tooltip = 'Puts you on a leaderboard at the place and value you pick, only on your screen'
	})

	LeaderboardSpoof:CreateDropdown({
		Name = "Board",
		List = {"Ranked", "Overall Wins", "Monthly Wins", "Top Gifters"},
		Default = "Ranked",
		Function = function(val)
			CURRENT_BOARD = val
			if LeaderboardSpoof.Enabled then doDispatch() end
		end
	})

	LeaderboardSpoof:CreateSlider({
		Name = "Position",
		Min = 1,
		Max = 200,
		Default = 1,
		Decimal = 1,
		Function = function(val)
			CUSTOM_POSITION = math.floor(val)
			if LeaderboardSpoof.Enabled then doDispatch() end
		end
	})

	LeaderboardSpoof:CreateSlider({
		Name = "Stat Value",
		Min = 1,
		Max = 4000,
		Default = 2400,
		Decimal = 1,
		Function = function(val)
			CUSTOM_STAT = math.floor(val)
			if LeaderboardSpoof.Enabled then doDispatch() end
		end
	})

	LeaderboardSpoof:CreateToggle({
		Name = "Show In List",
		Default = true,
		Function = function(state)
			SHOW_IN_LIST = state
			if LeaderboardSpoof.Enabled then doDispatch() end
		end
	})
end)


--@aether-file Render/RankSpoof.lua
run(function()
	local RankSpoof
	local Rank
	local tiers, images = {}, {}
	local icon, hidden

	pcall(function()
		local meta = require(replicatedStorage.TS.rank['rank-meta']).RankMeta
		for i = 0, 40 do
			local entry = meta[i]
			if entry and entry.tier and entry.image then
				local name = (tostring(entry.tier):lower():gsub('^%l', string.upper))
				if not images[name] then
					images[name] = entry.image
					table.insert(tiers, name)
				end
			end
		end
	end)

	local function restore()
		if icon then
			icon:Destroy()
			icon = nil
		end
		if hidden then
			hidden.Visible = true
			hidden = nil
		end
	end

	local function apply()
		if not RankSpoof.Enabled then return end
		local head = lplr.Character and lplr.Character:FindFirstChild('Head')
		local tag = head and head:FindFirstChild('Nametag')
		if not tag then return end
		local real = tag:FindFirstChild('RankDisplay')
		if real and real.Visible then
			real.Visible = false
			hidden = real
		end
		if not icon then
			icon = Instance.new('ImageLabel')
			icon.Name = 'AetherRankDisplay'
			icon.BackgroundTransparency = 1
			icon.LayoutOrder = 5
			icon.Size = UDim2.fromScale(1, 1)
			icon.AnchorPoint = Vector2.new(1, 0.5)
			icon.Position = UDim2.fromScale(1, 0.3)
			icon.SizeConstraint = Enum.SizeConstraint.RelativeYY
		end
		local image = images[Rank.Value] or ''
		if icon.Image ~= image then icon.Image = image end
		if icon.Parent ~= tag then icon.Parent = tag end
	end

	local function watch(character)
		task.spawn(function()
			local head = character:WaitForChild('Head', 10)
			if not head or not RankSpoof.Enabled then return end
			RankSpoof:Clean(head.ChildAdded:Connect(function(child)
				if child.Name == 'Nametag' then
					RankSpoof:Clean(child.ChildAdded:Connect(function(sub)
						if sub.Name == 'RankDisplay' then task.defer(apply) end
					end))
					task.defer(apply)
				end
			end))
			local tag = head:WaitForChild('Nametag', 10)
			if tag and RankSpoof.Enabled then
				RankSpoof:Clean(tag.ChildAdded:Connect(function(sub)
					if sub.Name == 'RankDisplay' then task.defer(apply) end
				end))
				apply()
			end
		end)
	end

	RankSpoof = vape.Categories.Render:CreateModule({
		Name = 'RankSpoof',
		Function = function(callback)
			if callback then
				if lplr.Character then watch(lplr.Character) end
				RankSpoof:Clean(lplr.CharacterAdded:Connect(function(character)
					if icon then
						icon:Destroy()
						icon = nil
					end
					hidden = nil
					watch(character)
				end))
			else
				restore()
			end
		end,
		Tooltip = 'Shows the rank icon of your choice on your lobby nametag, only on your screen'
	})
	Rank = RankSpoof:CreateDropdown({
		Name = 'Rank',
		List = #tiers > 0 and tiers or {'Bronze', 'Silver', 'Gold', 'Platinum', 'Diamond', 'Emerald', 'Nightmare'},
		Default = 'Nightmare',
		Function = apply
	})
end)


--@aether-file World/NightmareEmote.lua
run(function()
    local anim
    local asset
    local trackingConnection
    local lastPosition
    local NightmareEmote
    local cachedRootPart
    local cachedHumanoid
    local lastValidationCheck = 0
    
    NightmareEmote = vape.Categories.World:CreateModule({
        Name = "NightmareEmote",
        Function = function(call)
            if call then
                local l__GameQueryUtil__8
                if (not shared.CheatEngineMode) then 
                    l__GameQueryUtil__8 = require(game:GetService("ReplicatedStorage")['rbxts_include']['node_modules']['@easy-games']['game-core'].out).GameQueryUtil 
                else
                    local backup = {}; function backup:setQueryIgnored() end; l__GameQueryUtil__8 = backup;
                end
                local l__TweenService__9 = tweenService
                local player = playersService.LocalPlayer
                local character = player.Character
                
                if not character then 
                    NightmareEmote:Toggle() 
                    return 
                end
                
                local humanoid = character:WaitForChild("Humanoid")
                local rootPart = character.PrimaryPart or character:FindFirstChild("HumanoidRootPart")
                
                if not rootPart then 
                    NightmareEmote:Toggle() 
                    return 
                end
                
                cachedRootPart = rootPart
                cachedHumanoid = humanoid
                lastPosition = rootPart.Position
                lastValidationCheck = 0
                
                local v10 = game:GetService("ReplicatedStorage"):WaitForChild("Assets"):WaitForChild("Effects"):WaitForChild("NightmareEmote"):Clone()
                asset = v10
                v10.Parent = game.Workspace
                
                local descendants = v10:GetDescendants()
                for _, part in ipairs(descendants) do
                    if part:IsA("BasePart") then
                        l__GameQueryUtil__8:setQueryIgnored(part, true)
                        part.CanCollide = false
                        part.Anchored = true
                    end
                end
                
                local l__Outer__15 = v10:FindFirstChild("Outer")
                if l__Outer__15 then
                    l__TweenService__9:Create(l__Outer__15, TweenInfo.new(1.5, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, -1), {
                        Orientation = l__Outer__15.Orientation + Vector3.new(0, 360, 0)
                    }):Play()
                end
                
                local l__Middle__16 = v10:FindFirstChild("Middle")
                if l__Middle__16 then
                    l__TweenService__9:Create(l__Middle__16, TweenInfo.new(12.5, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, -1), {
                        Orientation = l__Middle__16.Orientation + Vector3.new(0, -360, 0)
                    }):Play()
                end
                
                anim = Instance.new("Animation")
                anim.AnimationId = "rbxassetid://9191822700"
                anim = humanoid:LoadAnimation(anim)
                anim:Play()
                
                local movementThresholdSq = 0.1 * 0.1
                
                trackingConnection = runService.RenderStepped:Connect(function()
                    if not asset or not asset.Parent then 
                        if trackingConnection then
                            trackingConnection:Disconnect()
                        end
                        return 
                    end
                    
                    local currentTime = tick()
                    
                    if (currentTime - lastValidationCheck) > 0.5 then
                        if not character or not character.Parent then
                            asset:Destroy()
                            asset = nil
                            if trackingConnection then
                                trackingConnection:Disconnect()
                            end
                            NightmareEmote:Toggle()
                            return
                        end
                        
                        if not cachedRootPart or not cachedRootPart.Parent then
                            cachedRootPart = character.PrimaryPart or character:FindFirstChild("HumanoidRootPart")
                        end
                        
                        if not cachedHumanoid or not cachedHumanoid.Parent then
                            cachedHumanoid = character:FindFirstChildOfClass("Humanoid")
                        end
                        
                        if not cachedRootPart or not cachedHumanoid or cachedHumanoid.Health <= 0 then
                            asset:Destroy()
                            asset = nil
                            if trackingConnection then
                                trackingConnection:Disconnect()
                            end
                            NightmareEmote:Toggle()
                            return
                        end
                        
                        lastValidationCheck = currentTime
                    end
                    
                    if lastPosition and cachedRootPart then
                        local currentPosition = cachedRootPart.Position
                        local dx = currentPosition.X - lastPosition.X
                        local dy = currentPosition.Y - lastPosition.Y
                        local dz = currentPosition.Z - lastPosition.Z
                        local distanceMovedSq = dx * dx + dy * dy + dz * dz
                        
                        if distanceMovedSq > movementThresholdSq then
                            asset:Destroy()
                            asset = nil
                            if trackingConnection then
                                trackingConnection:Disconnect()
                            end
                            NightmareEmote:Toggle()
                            return
                        end
                        
                        lastPosition = currentPosition
                    end
                    
                    if cachedRootPart then
                        v10:SetPrimaryPartCFrame(cachedRootPart.CFrame * CFrame.new(0, -3, 0))
                    end
                end)
                
                NightmareEmote:Clean(trackingConnection)
                
            else 
                if trackingConnection then
                    trackingConnection:Disconnect()
                    trackingConnection = nil
                end
                
                if anim then 
                    anim:Stop()
                    anim = nil
                end
                
                if asset then
                    asset:Destroy() 
                    asset = nil
                end
                
                lastPosition = nil
                cachedRootPart = nil
                cachedHumanoid = nil
                lastValidationCheck = 0
            end
        end
    })
end)


--@aether-file Render/ProfileSpoof.lua
run(function()
	local ProfileSpoof
	local Rank
	local Points
	local Place
	local Matches
	local ranks, divisions = {}, {}
	pcall(function()
		local meta = require(replicatedStorage.TS.rank['rank-meta']).RankMeta
		for i = 0, 40 do
			local entry = meta[i]
			if entry and entry.name then
				local name = tostring(entry.name):lower():gsub('^%l', string.upper)
				table.insert(ranks, name)
				divisions[name] = i
			end
		end
	end)

	local function apply()
		if not ProfileSpoof.Enabled then return end
		local division = divisions[Rank.Value] or 0
		local points = division * 100 + math.floor(Points.Value)
		local place = math.floor(Place.Value)
		local matches = math.floor(Matches.Value)
		local function set(stats)
			local new = spoof.copy(type(stats) == 'table' and stats or {})
			new.rankPoints = points
			new.leaderboardPosition = place == 0 and -1 or place
			new.matchesPlayed = matches
			return new
		end
		spoof.Set('ProfileSpoof', function(state)
			state = spoof.edit(state, {'Leaderboard', 'rankStats'}, set)
			return spoof.profiles(state, function(data)
				return spoof.edit(data, {'rankStats'}, set)
			end)
		end)
	end

	ProfileSpoof = vape.Categories.Render:CreateModule({
		Name = 'ProfileSpoof',
		Function = function(callback)
			if callback then
				apply()
			else
				spoof.Remove('ProfileSpoof')
			end
		end,
		Tooltip = 'Changes your ranked rank, RP and leaderboard place on your profile and stats board, only on your screen'
	})
	Rank = ProfileSpoof:CreateDropdown({
		Name = 'Rank',
		List = ranks,
		Default = ranks[#ranks],
		Function = apply
	})
	Points = ProfileSpoof:CreateSlider({
		Name = 'RP',
		Min = 0,
		Max = 99,
		Default = 50,
		Function = apply,
		Tooltip = 'Points inside the rank'
	})
	Place = ProfileSpoof:CreateSlider({
		Name = 'Leaderboard place',
		Min = 0,
		Max = 10000,
		Default = 1,
		Function = apply,
		Tooltip = '0 hides your leaderboard place'
	})
	Matches = ProfileSpoof:CreateSlider({
		Name = 'Ranked matches',
		Min = 0,
		Max = 5000,
		Default = 100,
		Function = apply
	})
end)


--@aether-file Render/LevelSpoof.lua
run(function()
	local LevelSpoof
	local Level
	local levels
	pcall(function()
		levels = require(replicatedStorage.TS['player-level']['player-level-util']).PlayerLevelUtil.levelSystem
	end)

	local function apply()
		if not LevelSpoof.Enabled then return end
		local level = math.floor(Level.Value)
		spoof.Hold('LevelSpoof', lplr, 'PlayerLevel', level)
		local total
		if levels then
			local ok, value = pcall(levels.getTotalExperienceForLevel, levels, level)
			if ok and type(value) == 'number' then total = value end
		end
		spoof.Set('LevelSpoof', function(state)
			state = spoof.edit(state, {'Bedwars', 'playerLevel'}, function() return level end)
			if total then
				state = spoof.edit(state, {'Bedwars', 'playerLevelTotalExperience'}, function() return total end)
			end
			return spoof.profiles(state, function(data)
				return spoof.edit(data, {'level'}, function() return level end)
			end)
		end)
	end

	LevelSpoof = vape.Categories.Render:CreateModule({
		Name = 'LevelSpoof',
		Function = function(callback)
			if callback then
				apply()
			else
				spoof.Hold('LevelSpoof', lplr, 'PlayerLevel', nil)
				spoof.Remove('LevelSpoof')
			end
		end,
		Tooltip = 'Changes your player level on your nametag, profile and stats board, only on your screen'
	})
	Level = LevelSpoof:CreateSlider({
		Name = 'Level',
		Min = 1,
		Max = 1000,
		Default = 100,
		Function = apply
	})
end)


--@aether-file Render/WinsSpoof.lua
run(function()
	local WinsSpoof
	local Wins

	local function holdStats(value)
		local stats = lplr:FindFirstChild('leaderstats')
		if not stats then return end
		for _, name in {'Wins', 'OverallWins'} do
			local stat = stats:FindFirstChild(name)
			if stat and stat:IsA('ValueBase') then
				spoof.HoldValue('WinsSpoof', stat, value)
			end
		end
	end

	local function apply()
		if not WinsSpoof.Enabled then return end
		local wins = math.floor(Wins.Value)
		holdStats(wins)
		local function set(stats)
			return spoof.edit(stats, {'wins'}, function() return wins end)
		end
		spoof.Set('WinsSpoof', function(state)
			state = spoof.edit(state, {'Leaderboard', 'globalStats'}, set)
			return spoof.profiles(state, function(data)
				return spoof.edit(data, {'globalStats'}, set)
			end)
		end)
	end

	WinsSpoof = vape.Categories.Render:CreateModule({
		Name = 'WinsSpoof',
		Function = function(callback)
			if callback then
				apply()
				WinsSpoof:Clean(lplr.ChildAdded:Connect(function(child)
					if child.Name == 'leaderstats' then
						task.defer(apply)
						WinsSpoof:Clean(child.ChildAdded:Connect(function()
							task.defer(apply)
						end))
					end
				end))
				local stats = lplr:FindFirstChild('leaderstats')
				if stats then
					WinsSpoof:Clean(stats.ChildAdded:Connect(function()
						task.defer(apply)
					end))
				end
			else
				holdStats(nil)
				spoof.Remove('WinsSpoof')
			end
		end,
		Tooltip = 'Changes your wins on the leaderboard list, profile and stats board, only on your screen'
	})
	Wins = WinsSpoof:CreateSlider({
		Name = 'Wins',
		Min = 0,
		Max = 10000,
		Default = 1000,
		Function = apply
	})
end)


--@aether-file Render/WinstreakSpoof.lua
run(function()
	local WinstreakSpoof
	local Streak
	local Highest
	local made = setmetatable({}, {__mode = 'k'})
	local original = setmetatable({}, {__mode = 'k'})
	local watched = setmetatable({}, {__mode = 'k'})

	local function counter(create)
		local head = lplr.Character and lplr.Character:FindFirstChild('Head')
		local tag = head and head:FindFirstChild('Nametag')
		if not tag then return end
		local main = tag:FindFirstChild('WinStreakCounter')
		if main or not create then return main end
		main = Instance.new('Frame')
		main.Name = 'WinStreakCounter'
		main.AnchorPoint = Vector2.new(1, 0.5)
		main.Size = UDim2.new(0.1, 0, 0.75, 0)
		main.Position = UDim2.new(1.05, 0, 0.6, 0)
		main.BackgroundTransparency = 1
		main.BorderSizePixel = 0
		main.LayoutOrder = 3
		local icon = Instance.new('ImageLabel')
		icon.Name = 'WinStreakFire'
		icon.BackgroundTransparency = 1
		icon.Size = UDim2.fromScale(1, 1)
		icon.Image = 'rbxassetid://87569903790724'
		icon.ScaleType = Enum.ScaleType.Fit
		icon.SizeConstraint = Enum.SizeConstraint.RelativeYY
		icon.Parent = main
		local value = Instance.new('TextLabel')
		value.Name = 'WinStreakValue'
		value.BackgroundTransparency = 1
		value.AnchorPoint = Vector2.new(0.5, 0)
		value.Position = UDim2.fromScale(0.5, 0.375)
		value.Size = UDim2.fromScale(0.8, 0.9)
		value.FontFace = Font.new('rbxasset://fonts/families/Roboto.json', Enum.FontWeight.Bold)
		value.TextScaled = true
		value.TextColor3 = Color3.new(1, 1, 1)
		value.TextStrokeTransparency = 0.5
		value.AutoLocalize = false
		value.Parent = main
		main.Parent = tag
		made[main] = true
		return main
	end

	local function showTag()
		local main = counter(true)
		local value = main and main:FindFirstChild('WinStreakValue')
		if not value then return end
		if not made[main] and original[value] == nil then
			original[value] = value.Text
		end
		local text = tostring(math.floor(Streak.Value))
		if value.Text ~= text then
			value.Text = text
		end
		if not watched[value] then
			watched[value] = true
			WinstreakSpoof:Clean(value:GetPropertyChangedSignal('Text'):Connect(function()
				if WinstreakSpoof.Enabled and value.Text ~= tostring(math.floor(Streak.Value)) then
					value.Text = tostring(math.floor(Streak.Value))
				end
			end))
		end
	end

	local function apply()
		if not WinstreakSpoof.Enabled then return end
		showTag()
		local streak, highest = math.floor(Streak.Value), math.floor(Highest.Value)
		local function set(stats)
			stats = spoof.edit(stats, {'currentWinStreak'}, function() return streak end)
			return spoof.edit(stats, {'highestWinStreak'}, function(real) return math.max(highest, streak) end)
		end
		spoof.Set('WinstreakSpoof', function(state)
			state = spoof.edit(state, {'Leaderboard', 'globalStats'}, set)
			return spoof.profiles(state, function(data)
				return spoof.edit(data, {'globalStats'}, set)
			end)
		end)
	end

	WinstreakSpoof = vape.Categories.Render:CreateModule({
		Name = 'WinstreakSpoof',
		Function = function(callback)
			if callback then
				apply()
				WinstreakSpoof:Clean(lplr.CharacterAdded:Connect(function(char)
					local head = char:WaitForChild('Head', 10)
					if head and head:WaitForChild('Nametag', 10) and WinstreakSpoof.Enabled then
						showTag()
					end
				end))
			else
				local main = counter(false)
				if main then
					if made[main] then
						main:Destroy()
					else
						local value = main:FindFirstChild('WinStreakValue')
						if value and original[value] then
							value.Text = original[value]
						end
					end
				end
				table.clear(watched)
				spoof.Remove('WinstreakSpoof')
			end
		end,
		Tooltip = 'Changes your winstreak on your nametag and stats, only on your screen'
	})
	Streak = WinstreakSpoof:CreateSlider({
		Name = 'Winstreak',
		Min = 0,
		Max = 1000,
		Default = 50,
		Function = apply
	})
	Highest = WinstreakSpoof:CreateSlider({
		Name = 'Highest winstreak',
		Min = 0,
		Max = 1000,
		Default = 50,
		Function = apply
	})
end)


--@aether-file Render/StatsSpoof.lua
run(function()
	local StatsSpoof
	local Change
	local Sliders = {}
	local STATS = {
		{'Bed breaks', 'queue', 'bedBreaks', 500},
		{'Final kills', 'queue', 'finalKills', 1000},
		{'Kills', 'queue', 'kills', 5000},
		{'Deaths', 'global', 'deaths', 500},
		{'Losses', 'global', 'losses', 100},
		{'Matches', 'global', 'matches', 1000},
		{'Honor', 'honor', 'honorPointsReceived', 100}
	}
	local names = {}
	for _, stat in STATS do
		table.insert(names, stat[1])
	end

	local function patchQueues(queues, field, target)
		if type(queues) ~= 'table' then return queues end
		local total, first = 0, nil
		for key, data in queues do
			if type(data) == 'table' and type(data[field]) == 'number' then
				total += data[field]
				if not first or key == 'bedwars_to4' then
					first = key
				end
			end
		end
		if not first then return queues end
		local new = spoof.copy(queues)
		new[first] = spoof.copy(queues[first])
		new[first][field] += target - total
		return new
	end

	local function apply()
		if not StatsSpoof.Enabled then return end
		local values = {}
		for _, stat in STATS do
			if Change:Has(stat[1]) then
				values[stat] = math.floor(Sliders[stat[1]].Value)
			end
		end
		spoof.Set('StatsSpoof', function(state)
			for stat, value in values do
				local kind, field = stat[2], stat[3]
				if kind == 'queue' then
					state = spoof.edit(state, {'Leaderboard', 'queues'}, function(queues)
						return patchQueues(queues, field, value)
					end)
					state = spoof.profiles(state, function(data)
						return spoof.edit(data, {'queues'}, function(queues)
							return patchQueues(queues, field, value)
						end)
					end)
				elseif kind == 'global' then
					state = spoof.edit(state, {'Leaderboard', 'globalStats', field}, function() return value end)
					state = spoof.profiles(state, function(data)
						return spoof.edit(data, {'globalStats', field}, function() return value end)
					end)
				else
					state = spoof.profiles(state, function(data)
						return spoof.edit(data, {'honor', field}, function() return value end)
					end)
				end
			end
			return state
		end)
	end

	StatsSpoof = vape.Categories.Render:CreateModule({
		Name = 'StatsSpoof',
		Function = function(callback)
			if callback then
				apply()
			else
				spoof.Remove('StatsSpoof')
			end
		end,
		Tooltip = 'Changes your stats on the stats board and your profile, only on your screen'
	})
	Change = StatsSpoof:CreateMultiDropdown({
		Name = 'Change',
		List = names,
		Default = {'Bed breaks', 'Final kills', 'Honor'},
		Function = apply,
		Tooltip = 'Stats to change'
	})
	for _, stat in STATS do
		local name = stat[1]
		Sliders[name] = StatsSpoof:CreateSlider({
			Name = name,
			Min = 0,
			Max = stat[4] * 20,
			Default = stat[4],
			Function = apply,
			Visible = function()
				return Change:Has(name)
			end
		})
	end
end)


--@aether-file Render/KitSpoof.lua
run(function()
	local KitSpoof
	local Kits
	local names, ids = {}, {}
	for id, meta in bedwars.BedwarsKitMeta or {} do
		if id ~= 'none' and type(meta) == 'table' and meta.name and not ids[meta.name] then
			ids[meta.name] = id
			table.insert(names, meta.name)
		end
	end
	table.sort(names)

	local function wanted()
		local list = {}
		for _, name in Kits.Value do
			if ids[name] then
				table.insert(list, ids[name])
			end
		end
		return list
	end

	local function merge(owned, extra)
		local new = table.clone(type(owned) == 'table' and owned or {})
		for _, kit in extra do
			if not table.find(new, kit) then
				table.insert(new, kit)
			end
		end
		return new
	end

	local function apply()
		if not KitSpoof.Enabled then return end
		local extra = wanted()
		spoof.Set('KitSpoof', function(state)
			state = spoof.edit(state, {'Bedwars', 'ownedKits'}, function(owned)
				return merge(owned, extra)
			end)
			return spoof.profiles(state, function(data)
				return spoof.edit(data, {'kits'}, function(owned)
					return merge(owned, extra)
				end)
			end)
		end)
	end

	KitSpoof = vape.Categories.Render:CreateModule({
		Name = 'KitSpoof',
		Function = function(callback)
			if callback then
				apply()
			else
				spoof.Remove('KitSpoof')
			end
		end,
		Tooltip = 'Shows the kits you pick as owned in the kit shop, only on your screen'
	})
	Kits = KitSpoof:CreateMultiDropdown({
		Name = 'Kits',
		List = names,
		Default = names,
		Function = apply,
		Tooltip = 'Kits to show as owned'
	})
end)


--@aether-file Render/CurrencySpoof.lua
run(function()
	local CurrencySpoof
	local Change
	local Coins
	local Afk
	local Event
	local EventType
	local eventTypes = {}
	pcall(function()
		local enum = require(replicatedStorage.TS.event['event-metadata']).EventCurrencyType
		for _, value in enum do
			table.insert(eventTypes, value)
		end
		table.sort(eventTypes)
	end)

	local function apply()
		if not CurrencySpoof.Enabled then return end
		local coins, afk, event, kind = math.floor(Coins.Value), math.floor(Afk.Value), math.floor(Event.Value), EventType.Value
		local useCoins, useAfk, useEvent = Change:Has('Bed coins'), Change:Has('AFK tokens'), Change:Has('Event currency')
		spoof.Set('CurrencySpoof', function(state)
			if useCoins then
				state = spoof.edit(state, {'Bedwars', 'bedCoins'}, function() return coins end)
			end
			if useAfk then
				state = spoof.edit(state, {'Afk', 'profileData', 'afkCurrency', 'currAmount'}, function() return afk end)
			end
			if useEvent and kind and kind ~= '' then
				state = spoof.edit(state, {'Event', 'profileData', 'currencies'}, function(currencies)
					local new = spoof.copy(type(currencies) == 'table' and currencies or {})
					local data = type(new[kind]) == 'table' and spoof.copy(new[kind]) or {}
					data.amount = event
					data.currAmount = event
					new[kind] = data
					return new
				end)
			end
			return state
		end)
	end

	CurrencySpoof = vape.Categories.Render:CreateModule({
		Name = 'CurrencySpoof',
		Function = function(callback)
			if callback then
				apply()
			else
				spoof.Remove('CurrencySpoof')
			end
		end,
		Tooltip = 'Changes how much currency you are shown to have, only on your screen'
	})
	Change = CurrencySpoof:CreateMultiDropdown({
		Name = 'Change',
		List = {'Bed coins', 'AFK tokens', 'Event currency'},
		Default = {'Bed coins'},
		Function = apply
	})
	Coins = CurrencySpoof:CreateSlider({
		Name = 'Bed coins',
		Min = 0,
		Max = 1000000,
		Default = 100000,
		Function = apply,
		Visible = function() return Change:Has('Bed coins') end
	})
	Afk = CurrencySpoof:CreateSlider({
		Name = 'AFK tokens',
		Min = 0,
		Max = 100000,
		Default = 10000,
		Function = apply,
		Visible = function() return Change:Has('AFK tokens') end
	})
	EventType = CurrencySpoof:CreateDropdown({
		Name = 'Event currency',
		List = #eventTypes > 0 and eventTypes or {'None'},
		Function = apply,
		Visible = function() return Change:Has('Event currency') end
	})
	Event = CurrencySpoof:CreateSlider({
		Name = 'Event amount',
		Min = 0,
		Max = 100000,
		Default = 10000,
		Function = apply,
		Visible = function() return Change:Has('Event currency') end
	})
end)


--@aether-file Render/BattlePassSpoof.lua
run(function()
	local BattlePassSpoof
	local Level
	local Premium
	local Utils
	pcall(function()
		Utils = require(replicatedStorage.TS['battle-pass']['battle-pass-utils']).BattlePassUtils
	end)
	local maxLevel = Utils and tonumber(Utils.MAX_LEVEL) or 100

	local function apply()
		if not BattlePassSpoof.Enabled then return end
		local level = math.floor(Level.Value)
		local paid = Premium.Enabled
		local experience
		if Utils and Utils.getExperienceForLevel then
			local ok, value = pcall(function()
				local sum = 0
				for i = 1, level do
					sum += Utils.getExperienceForLevel(i)
				end
				return sum
			end)
			if ok and type(value) == 'number' then experience = value end
		end
		spoof.Hold('BattlePassSpoof', lplr, 'BattlePassPaid', paid)
		if experience then
			spoof.Hold('BattlePassSpoof', lplr, 'BattlePassXP', experience)
		end
		spoof.Set('BattlePassSpoof', function(state)
			return spoof.edit(state, {'BattlePass'}, function(pass)
				pass = spoof.copy(type(pass) == 'table' and pass or {})
				pass.level = level
				pass.paid = paid
				if experience then
					pass.experience = experience
				end
				return pass
			end)
		end)
	end

	BattlePassSpoof = vape.Categories.Render:CreateModule({
		Name = 'BattlePassSpoof',
		Function = function(callback)
			if callback then
				apply()
			else
				spoof.Hold('BattlePassSpoof', lplr, 'BattlePassPaid', nil)
				spoof.Hold('BattlePassSpoof', lplr, 'BattlePassXP', nil)
				spoof.Remove('BattlePassSpoof')
			end
		end,
		Tooltip = 'Changes your battle pass level and premium status, only on your screen'
	})
	Level = BattlePassSpoof:CreateSlider({
		Name = 'Level',
		Min = 0,
		Max = maxLevel,
		Default = maxLevel,
		Function = apply
	})
	Premium = BattlePassSpoof:CreateToggle({
		Name = 'Premium pass',
		Default = true,
		Function = apply,
		Tooltip = 'Shows the paid pass as owned'
	})
end)


--@aether-file Render/ArmorTrimSpoof.lua
run(function()
	local ArmorTrimSpoof
	local Kits
	local Tier
	local Progress, trims = nil, {}
	pcall(function()
		local folder = replicatedStorage.TS['armor-trim']
		Progress = require(folder.progress['armor-trim-progress-util']).ArmorTrimProgressUtil
		for _, value in require(folder['armor-trim-type']).ArmorTrimType do
			table.insert(trims, value)
		end
		table.sort(trims, function(a, b)
			return (tonumber(tostring(a):match('%d+')) or 0) < (tonumber(tostring(b):match('%d+')) or 0)
		end)
	end)
	local maxTier = Progress and Progress.getMaxTier and Progress.getMaxTier() or 6
	local names, ids = {}, {}
	for id, meta in bedwars.BedwarsKitMeta or {} do
		if id ~= 'none' and type(meta) == 'table' and meta.name and not ids[meta.name] then
			ids[meta.name] = id
			table.insert(names, meta.name)
		end
	end
	table.sort(names)

	local function apply()
		if not ArmorTrimSpoof.Enabled or not Progress then return end
		local tier = math.floor(Tier.Value)
		local xp = Progress.getXpAtTier(tier)
		local kits = {}
		for _, name in Kits.Value do
			if ids[name] then
				table.insert(kits, ids[name])
			end
		end
		spoof.Set('ArmorTrimSpoof', function(state)
			state = spoof.edit(state, {'ArmorTrim', 'allKitProgress'}, function(all)
				local new = spoof.copy(type(all) == 'table' and all or {})
				for _, kit in kits do
					local list = {}
					for _, trim in trims do
						table.insert(list, {trim = trim, xpEarned = xp})
					end
					new[kit] = list
				end
				return new
			end)
			return spoof.edit(state, {'ArmorTrim', 'selectedArmorTrimConfigs'}, function(configs)
				local new = spoof.copy(type(configs) == 'table' and configs or {})
				for _, kit in kits do
					if not new[kit] and trims[1] then
						new[kit] = {type = trims[1]}
					end
				end
				return new
			end)
		end)
	end

	ArmorTrimSpoof = vape.Categories.Render:CreateModule({
		Name = 'ArmorTrimSpoof',
		Function = function(callback)
			if callback then
				apply()
			else
				spoof.Remove('ArmorTrimSpoof')
			end
		end,
		Tooltip = 'Changes the armour trim tier shown on your kits, only on your screen'
	})
	Kits = ArmorTrimSpoof:CreateMultiDropdown({
		Name = 'Kits',
		List = names,
		Default = names,
		Function = apply
	})
	Tier = ArmorTrimSpoof:CreateSlider({
		Name = 'Tier',
		Min = 0,
		Max = maxTier,
		Default = maxTier,
		Function = apply,
		Tooltip = 'Armour trim tier to show on the chosen kits'
	})
end)


--@aether-file Render/BadgeSpoof.lua
run(function()
	local BadgeSpoof
	local Badges
	local Featured
	local Unlock
	local names, ids = {}, {}
	pcall(function()
		local meta = require(replicatedStorage.TS.achievement['achievement-meta']).AchievementsMeta
		for id, data in meta do
			if type(data) == 'table' and data.title and not ids[data.title] then
				ids[data.title] = id
				table.insert(names, data.title)
			end
		end
	end)
	table.sort(names)

	local function apply()
		if not BadgeSpoof.Enabled then return end
		local picked = {}
		for _, name in Badges.Value do
			if ids[name] then
				table.insert(picked, ids[name])
			end
		end
		local featured = ids[Featured.Value]
		local unlock = Unlock.Enabled
		spoof.Set('BadgeSpoof', function(state)
			state = spoof.edit(state, {'Locker', 'badges'}, function(owned)
				owned = table.clone(type(owned) == 'table' and owned or {})
				for _, id in picked do
					if not table.find(owned, id) then
						table.insert(owned, id)
					end
				end
				return owned
			end)
			if featured then
				state = spoof.edit(state, {'Locker', 'featuredBadges'}, function() return {featured} end)
			end
			if unlock then
				state = spoof.profiles(state, function(data)
					return spoof.edit(data, {'achievements'}, function(list)
						local new = spoof.copy(type(list) == 'table' and list or {})
						for _, id in picked do
							local entry = spoof.copy(type(new[id]) == 'table' and new[id] or {})
							if not entry.achieved then
								entry.achieved = true
								entry.dateAchieved = entry.dateAchieved or os.date('%m/%d/%y')
								entry.rewardsClaimed = true
							end
							new[id] = entry
						end
						return new
					end)
				end)
			end
			return state
		end)
	end

	BadgeSpoof = vape.Categories.Render:CreateModule({
		Name = 'BadgeSpoof',
		Function = function(callback)
			if callback then
				apply()
			else
				spoof.Remove('BadgeSpoof')
			end
		end,
		Tooltip = 'Shows achievement badges you pick as earned, only on your screen'
	})
	Badges = BadgeSpoof:CreateMultiDropdown({
		Name = 'Badges',
		List = names,
		Default = names,
		Function = function()
			if Featured then
				Featured:Change(#Badges.Value > 0 and Badges.Value or {'None'})
			end
			apply()
		end,
		Tooltip = 'Achievement badges to show as earned'
	})
	Featured = BadgeSpoof:CreateDropdown({
		Name = 'Featured badge',
		List = #names > 0 and names or {'None'},
		Function = apply,
		Tooltip = 'The badge shown on your profile'
	})
	Unlock = BadgeSpoof:CreateToggle({
		Name = 'Show achievements as done',
		Default = true,
		Function = apply,
		Tooltip = 'Also marks the matching achievements as completed'
	})
end)


--@aether-file Render/QuestSpoof.lua
run(function()
	local QuestSpoof
	local Quests
	local KINDS = {
		{'Daily bed coin', function(id) return id:find('BEDCOIN_DAILY') end},
		{'Weekly bed coin', function(id) return id:find('BEDCOIN_WEEKLY') end},
		{'Battle pass daily', function(id) return id:find('BATTLE_PASS') and id:find('DAILY') end},
		{'Battle pass weekly', function(id) return id:find('BATTLE_PASS') and id:find('WEEKLY') end},
		{'Lucky crate', function(id) return id:find('LUCKY_CRATE') end},
		{'New player', function(id) return id:find('NEW_PLAYER') end}
	}
	local names = {}
	for _, kind in KINDS do
		table.insert(names, kind[1])
	end

	local function apply()
		if not QuestSpoof.Enabled then return end
		local checks = {}
		for _, kind in KINDS do
			if Quests:Has(kind[1]) then
				table.insert(checks, kind[2])
			end
		end
		local function done(id)
			id = tostring(id)
			for _, check in checks do
				if check(id) then return true end
			end
			return false
		end
		spoof.Set('QuestSpoof', function(state)
			return spoof.edit(state, {'Lobby', 'missionsData'}, function(data)
				data = spoof.copy(type(data) == 'table' and data or {})
				local stages = spoof.copy(type(data.stages) == 'table' and data.stages or {})
				data.stages = setmetatable(stages, {
					__index = function(_, id)
						return done(id) and 999 or nil
					end
				})
				for id in stages do
					if done(id) then
						stages[id] = 999
					end
				end
				return data
			end)
		end)
	end

	QuestSpoof = vape.Categories.Render:CreateModule({
		Name = 'QuestSpoof',
		Function = function(callback)
			if callback then
				apply()
			else
				spoof.Remove('QuestSpoof')
			end
		end,
		Tooltip = 'Shows the quest types you pick as completed, only on your screen'
	})
	Quests = QuestSpoof:CreateMultiDropdown({
		Name = 'Quests',
		List = names,
		Default = names,
		Function = apply,
		Tooltip = 'Quest types to show as completed'
	})
end)


--@aether-file Render/MatchHistorySpoof.lua
run(function()
	local MatchHistorySpoof
	local Change
	local Kills
	local FinalKills
	local BedBreaks
	local Damage

	local function patchPlayer(player, opts)
		player = spoof.copy(player)
		local generic = spoof.copy(type(player.generic) == 'table' and player.generic or {})
		local stats = spoof.copy(type(player.bedwars) == 'table' and player.bedwars or {})
		if opts.Win then
			generic.matchOutcome = 'win'
			generic.placement = 1
		end
		if opts.Kills then
			generic.kills = {playerKills = opts.Kills, total = opts.Kills}
		end
		if opts.Damage then
			generic.damageDealt = opts.Damage
		end
		if opts.FinalKills then
			stats.finalKills = opts.FinalKills
		end
		if opts.BedBreaks then
			stats.bedBreaks = opts.BedBreaks
		end
		player.generic = generic
		player.bedwars = stats
		return player
	end

	local function patchHistory(history, opts)
		if type(history) ~= 'table' then return history end
		local new = {}
		for i, match in history do
			if type(match) == 'table' and type(match.players) == 'table' then
				local players = {}
				for j, player in match.players do
					local info = type(player) == 'table' and player.playerInfo
					players[j] = info and info.userId == lplr.UserId and patchPlayer(player, opts) or player
				end
				match = spoof.copy(match)
				match.players = players
			end
			new[i] = match
		end
		return new
	end

	local function apply()
		if not MatchHistorySpoof.Enabled then return end
		local opts = {
			Win = Change:Has('Every match a win'),
			Kills = Change:Has('Kills') and math.floor(Kills.Value) or nil,
			FinalKills = Change:Has('Final kills') and math.floor(FinalKills.Value) or nil,
			BedBreaks = Change:Has('Bed breaks') and math.floor(BedBreaks.Value) or nil,
			Damage = Change:Has('Damage dealt') and math.floor(Damage.Value) or nil
		}
		spoof.Set('MatchHistorySpoof', function(state)
			return spoof.profiles(state, function(data)
				return spoof.edit(data, {'matchHistory'}, function(history)
					return patchHistory(history, opts)
				end)
			end)
		end)
	end

	MatchHistorySpoof = vape.Categories.Render:CreateModule({
		Name = 'MatchHistorySpoof',
		Function = function(callback)
			if callback then
				apply()
			else
				spoof.Remove('MatchHistorySpoof')
			end
		end,
		Tooltip = 'Changes your results in your match history, only on your screen'
	})
	Change = MatchHistorySpoof:CreateMultiDropdown({
		Name = 'Change',
		List = {'Every match a win', 'Kills', 'Final kills', 'Bed breaks', 'Damage dealt'},
		Default = {'Every match a win', 'Kills', 'Final kills', 'Bed breaks'},
		Function = apply
	})
	Kills = MatchHistorySpoof:CreateSlider({
		Name = 'Kills',
		Min = 0,
		Max = 100,
		Default = 15,
		Function = apply,
		Visible = function() return Change:Has('Kills') end
	})
	FinalKills = MatchHistorySpoof:CreateSlider({
		Name = 'Final kills',
		Min = 0,
		Max = 100,
		Default = 8,
		Function = apply,
		Visible = function() return Change:Has('Final kills') end
	})
	BedBreaks = MatchHistorySpoof:CreateSlider({
		Name = 'Bed breaks',
		Min = 0,
		Max = 20,
		Default = 3,
		Function = apply,
		Visible = function() return Change:Has('Bed breaks') end
	})
	Damage = MatchHistorySpoof:CreateSlider({
		Name = 'Damage dealt',
		Min = 0,
		Max = 20000,
		Default = 3000,
		Function = apply,
		Visible = function() return Change:Has('Damage dealt') end
	})
end)


--@aether-file Render/LockerSpoof.lua
run(function()
	local LockerSpoof
	local Categories
	local Crates
	local CrateTypes
	local CrateAmount
	local CATEGORIES = {
		{'Emotes', 'emotes', {'emote', 'emote-type', 'EmoteType'}},
		{'Titles', 'titles', {'title', 'title-type', 'TitleType'}},
		{'Kill effects', 'killEffects', {'kill-effect', 'kill-effect-type', 'KillEffectType'}},
		{'Win effects', 'winEffects', {'win-effect', 'win-effect-type', 'WinEffectType'}},
		{'Bed break effects', 'breakBedEffects', {'bed-break-effect', 'bed-break-effect-type', 'BedBreakEffectType'}},
		{'Lobby gadgets and pets', 'lobbyGadgets', {'lobby-gadget', 'lobby-gadget-type', 'LobbyGadgetType'}},
		{'Item skins', 'itemSkins', {nil, 'item-skin-types', 'ItemSkinType'}}
	}
	local SETTERS = {
		setTitle = {Field = 'selectedTitle', List = 'titles', Action = 'LockerSetTitle', Key = 'title', Attribute = 'TitleType'},
		setKillEffect = {Field = 'selectedKillEffect', List = 'killEffects', Action = 'LockerSetKillEffect', Key = 'killEffect', Attribute = 'KillEffectType'},
		setWinEffect = {Field = 'selectedWinEffect', List = 'winEffects', Action = 'LockerSetWinEffect', Key = 'winEffect', Attribute = 'WinEffectType'},
		setBreakBedEffect = {Field = 'selectedBreakBedEffect', List = 'breakBedEffects', Action = 'LockerSetBreakBedEffect', Key = 'breakBedEffect', Attribute = 'BreakBedEffectType'},
		setLobbyGadget = {Field = 'selectedLobbyGadget', List = 'lobbyGadgets', Action = 'LockerSetLobbyGadget', Key = 'lobbyGadget', Attribute = 'LobbyGadgetType'},
		setPet = {Field = 'selectedPet', List = 'lobbyGadgets', Action = 'LockerSetPet', Key = 'pet', Attribute = 'SelectedPet'},
		setBedSkin = {Field = 'bedSkin', List = 'bedSkins', Action = 'LockerSetBedSkin', Key = 'bedSkin'}
	}
	local items, names = {}, {}
	for _, category in CATEGORIES do
		items[category[1]] = spoof.Enum(category[3][1], category[3][2], category[3][3])
		table.insert(names, category[1])
	end
	local crateTypes = {}
	pcall(function()
		for kind in require(replicatedStorage.TS['reward-crate']['crate-meta']).CrateMeta do
			table.insert(crateTypes, kind)
		end
		table.sort(crateTypes)
	end)
	local chosen, emotes, skins = {}, {}, {}
	local hooked, own = {}, {}

	local function owned(list, value)
		local locker = spoof.State().Locker or {}
		return type(locker[list]) == 'table' and table.find(locker[list], value) ~= nil
	end

	local function apply()
		if not LockerSpoof.Enabled then return end
		local add = {}
		for _, category in CATEGORIES do
			if Categories:Has(category[1]) then
				add[category[2]] = items[category[1]]
			end
		end
		local crates = Crates.Enabled and CrateTypes.Value or {}
		local amount = math.floor(CrateAmount.Value)
		local cache = {}
		spoof.Set('LockerSpoof', function(state)
			state = spoof.edit(state, {'Locker'}, function(locker)
				locker = spoof.copy(type(locker) == 'table' and locker or {})
				for field, list in add do
					local real = type(locker[field]) == 'table' and locker[field] or {}
					local cached = cache[field]
					if not cached or cached.Source ~= real then
						local new = table.clone(real)
						local seen = {}
						for _, v in new do
							seen[v] = true
						end
						for _, v in list do
							if not seen[v] then
								table.insert(new, v)
							end
						end
						cached = {Source = real, Result = new}
						cache[field] = cached
					end
					locker[field] = cached.Result
				end
				for field, value in chosen do
					locker[field] = value
				end
				if next(emotes) then
					local wheel = spoof.copy(type(locker.selectedEmotes) == 'table' and locker.selectedEmotes or {})
					for slot, emote in emotes do
						wheel[slot] = emote
					end
					locker.selectedEmotes = wheel
				end
				if next(skins) then
					local selected = spoof.copy(type(locker.selectedItemSkins) == 'table' and locker.selectedItemSkins or {})
					for item, skin in skins do
						selected[item] = skin
					end
					locker.selectedItemSkins = selected
				end
				return locker
			end)
			if #crates > 0 and amount > 0 then
				state = spoof.edit(state, {'Consumable', 'inventory'}, function(inventory)
					local new = spoof.copy(type(inventory) == 'table' and inventory or {})
					for _, kind in crates do
						local id = 'aether-spoof-'..kind
						new[id] = {id = id, consumable = kind, amount = amount, status = 'inventory', time = os.time()}
					end
					return new
				end)
			end
			return state
		end)
	end

	local function hook()
		local controller = bedwars.LockerController
		if type(controller) ~= 'table' then return end
		for method, info in SETTERS do
			local old = controller[method]
			if type(old) == 'function' and not hooked[method] then
				hooked[method] = old
				own[method] = rawget(controller, method) ~= nil
				controller[method] = function(self, value, ...)
					if not LockerSpoof.Enabled or owned(info.List, value) then
						chosen[info.Field] = nil
						if info.Attribute then
							spoof.Hold('LockerSpoof', lplr, info.Attribute, nil)
						end
						apply()
						return old(self, value, ...)
					end
					chosen[info.Field] = value
					if info.Attribute then
						spoof.Hold('LockerSpoof', lplr, info.Attribute, value)
					end
					apply()
					return true
				end
			end
		end
		if not hooked.setEmote and type(controller.setEmote) == 'function' then
			local old = controller.setEmote
			hooked.setEmote = old
			own['setEmote'] = rawget(controller, 'setEmote') ~= nil
			controller.setEmote = function(self, emote, slot, ...)
				if not LockerSpoof.Enabled or owned('emotes', emote) then
					emotes[slot] = nil
					spoof.Hold('LockerSpoof', lplr, 'EmoteTypeSlot'..tostring(slot), nil)
					apply()
					return old(self, emote, slot, ...)
				end
				emotes[slot] = emote
				spoof.Hold('LockerSpoof', lplr, 'EmoteTypeSlot'..tostring(slot), emote)
				apply()
				return true
			end
		end
		if not hooked.setItemSkin and type(controller.setItemSkin) == 'function' then
			local old = controller.setItemSkin
			hooked.setItemSkin = old
			own['setItemSkin'] = rawget(controller, 'setItemSkin') ~= nil
			controller.setItemSkin = function(self, item, skin, ...)
				if not LockerSpoof.Enabled or skin == nil or owned('itemSkins', skin) then
					skins[item] = nil
					apply()
					return old(self, item, skin, ...)
				end
				skins[item] = skin
				apply()
				return true
			end
		end
	end

	local function unhook()
		local controller = bedwars.LockerController
		for method, old in hooked do
			if type(controller) == 'table' then
				controller[method] = own[method] and old or nil
			end
		end
		table.clear(hooked)
		table.clear(own)
	end

	LockerSpoof = vape.Categories.Render:CreateModule({
		Name = 'LockerSpoof',
		Function = function(callback)
			if callback then
				hook()
				apply()
			else
				unhook()
				for _, info in SETTERS do
					if info.Attribute then
						spoof.Hold('LockerSpoof', lplr, info.Attribute, nil)
					end
				end
				for slot in emotes do
					spoof.Hold('LockerSpoof', lplr, 'EmoteTypeSlot'..tostring(slot), nil)
				end
				table.clear(chosen)
				table.clear(emotes)
				table.clear(skins)
				spoof.Remove('LockerSpoof')
			end
		end,
		Tooltip = 'Shows locker items as owned and lets you equip them, only on your screen'
	})
	Categories = LockerSpoof:CreateMultiDropdown({
		Name = 'Show as owned',
		List = names,
		Default = names,
		Function = apply,
		Tooltip = 'Locker categories to show every item of as owned'
	})
	Crates = LockerSpoof:CreateGroup({
		Name = 'Crates',
		Function = apply,
		Tooltip = 'Adds crates to your consumables'
	})
	CrateTypes = Crates:CreateMultiDropdown({
		Name = 'Crate types',
		List = crateTypes,
		Default = crateTypes,
		Function = apply
	})
	CrateAmount = Crates:CreateSlider({
		Name = 'Amount',
		Min = 1,
		Max = 999,
		Default = 25,
		Function = apply,
		Tooltip = 'How many of each crate to show'
	})
end)


--@aether-file Utility/AchievementClaimer.lua
run(function()
	local AchievementClaimer
	local Milestones
	local Delay

	local function claim()
		local Client = bedwars.Client
		local util, milestoneList
		pcall(function()
			util = require(replicatedStorage.TS.achievement['achievement-util']).AchievementUtil
		end)
		pcall(function()
			milestoneList = require(replicatedStorage.TS.milestones.milestones).MilestoneRewards
		end)
		local state = spoof.State()
		local profile = state.Lobby and state.Lobby.profileData
		local achievements, milestones = 0, 0
		if util and profile and type(profile.achievements) == 'table' then
			for id, data in profile.achievements do
				if not AchievementClaimer.Enabled then return achievements, milestones end
				local ok, ready = pcall(util.hasUnclaimedRewards, id, data)
				if ok and ready then
					pcall(function()
						Client:Get('ClaimAchievementRewards'):SendToServer({id = id})
					end)
					pcall(function()
						bedwars.Store:dispatch({type = 'LobbyClaimAchievementRewards', id = id})
					end)
					achievements += 1
					task.wait(Delay.Value)
				end
			end
		end
		if Milestones.Enabled and milestoneList then
			local level = state.Bedwars and state.Bedwars.playerLevel or 0
			local claimed = state.Bedwars and state.Bedwars.milestoneRewardsClaimed or {}
			for _, reward in milestoneList do
				if not AchievementClaimer.Enabled then break end
				if level >= (reward.levelRequirement or math.huge) and not table.find(claimed, reward.id) then
					local ok, result = pcall(function()
						return Client:Get('ClaimMilestoneReward'):CallServer(reward.id)
					end)
					if ok and result then
						milestones += 1
					end
					task.wait(Delay.Value)
				end
			end
		end
		return achievements, milestones
	end

	AchievementClaimer = vape.Categories.Utility:CreateModule({
		Name = 'AchievementClaimer',
		Function = function(callback)
			if callback then
				task.spawn(function()
					local achievements, milestones = claim()
					if not AchievementClaimer.Enabled then return end
					local parts = {}
					table.insert(parts, achievements..' achievement reward'..(achievements == 1 and '' or 's'))
					if Milestones.Enabled then
						table.insert(parts, milestones..' milestone reward'..(milestones == 1 and '' or 's'))
					end
					notif('AchievementClaimer', 'Claimed '..table.concat(parts, ' and '), 6)
					AchievementClaimer:Toggle()
				end)
			end
		end,
		Tooltip = 'Claims every reward you have earned but not collected yet, then switches off'
	})
	Milestones = AchievementClaimer:CreateToggle({
		Name = 'Milestone rewards',
		Default = true,
		Tooltip = 'Also claims the rewards for reaching player levels'
	})
	Delay = AchievementClaimer:CreateSlider({
		Name = 'Delay',
		Min = 0.1,
		Max = 2,
		Default = 0.3,
		Decimal = 10,
		Suffix = 's',
		Tooltip = 'Time between claims'
	})
end)


--@aether-file Utility/EmoteWheelEditor.lua
run(function()
	local EmoteWheelEditor
	local SLOTS = 8
	local Slots, Ids = {}, {}
	local list, types = {'Empty'}, {}
	for kind, meta in bedwars.EmoteMeta or {} do
		if kind ~= 'none' and type(meta) == 'table' and meta.name and not types[meta.name] then
			types[meta.name] = kind
			table.insert(list, meta.name)
		end
	end
	table.sort(list, function(a, b)
		if a == 'Empty' then return true end
		if b == 'Empty' then return false end
		return a < b
	end)
	local holds = {}
	local Track, Moved
	local oldEmote, ownEmote

	local function hold(slot, value)
		local attribute = 'EmoteTypeSlot'..slot
		local entry = holds[slot]
		if value == nil then
			if entry then
				holds[slot] = nil
				entry.Connection:Disconnect()
				lplr:SetAttribute(attribute, entry.Original)
			end
			return
		end
		if not entry then
			entry = {Original = lplr:GetAttribute(attribute)}
			entry.Connection = lplr:GetAttributeChangedSignal(attribute):Connect(function()
				local current = lplr:GetAttribute(attribute)
				if current ~= entry.Value then
					entry.Original = current
					lplr:SetAttribute(attribute, entry.Value)
				end
			end)
			holds[slot] = entry
		end
		entry.Value = value
		if lplr:GetAttribute(attribute) ~= value then
			lplr:SetAttribute(attribute, value)
		end
	end

	local function stopTrack()
		if Moved then
			Moved:Disconnect()
			Moved = nil
		end
		if Track then
			Track:Stop()
			Track:Destroy()
			Track = nil
		end
	end

	local function customFor(kind)
		for slot = 1, SLOTS do
			if types[Slots[slot].Value] == kind then
				local id = tostring(Ids[slot].Value or ''):match('%d+')
				if id then return id end
			end
		end
	end

	local function playCustom(id)
		stopTrack()
		local humanoid = lplr.Character and lplr.Character:FindFirstChildWhichIsA('Humanoid')
		local animator = humanoid and humanoid:FindFirstChildWhichIsA('Animator')
		if not animator then return end
		local animation = Instance.new('Animation')
		animation.AnimationId = 'rbxassetid://'..id
		local ok, track = pcall(animator.LoadAnimation, animator, animation)
		animation:Destroy()
		if not ok or not track then
			notif('EmoteWheelEditor', 'That animation could not be loaded', 4, 'warning')
			return
		end
		Track = track
		track:Play()
		Moved = humanoid:GetPropertyChangedSignal('MoveDirection'):Connect(function()
			if humanoid.MoveDirection.Magnitude > 0 then
				stopTrack()
			end
		end)
	end

	local function apply()
		if not EmoteWheelEditor.Enabled then return end
		for slot = 1, SLOTS do
			local kind = types[Slots[slot].Value]
			hold(slot, kind)
		end
	end

	local function hook()
		local controller = bedwars.EmoteController
		if type(controller) ~= 'table' or type(controller.emote) ~= 'function' or oldEmote then return end
		ownEmote = rawget(controller, 'emote') ~= nil
		oldEmote = controller.emote
		local old = oldEmote
		controller.emote = function(self, kind, ...)
			if not EmoteWheelEditor.Enabled then
				return old(self, kind, ...)
			end
			local custom = customFor(kind)
			if custom then
				playCustom(custom)
				return
			end
			local client = bedwars.Client
			if type(client) ~= 'table' or type(client.Get) ~= 'function' then
				return old(self, kind, ...)
			end
			local hadGet = rawget(client, 'Get')
			local realGet = client.Get
			client.Get = function(this, name, ...)
				local remote = realGet(this, name, ...)
				if name ~= 'Emote' or type(remote) ~= 'table' then
					return remote
				end
				local proxy = setmetatable({}, {__index = remote})
				function proxy:CallServer(...)
					local args = table.pack(...)
					task.spawn(function()
						pcall(remote.CallServer, remote, table.unpack(args, 1, args.n))
					end)
					return true
				end
				return proxy
			end
			local result = table.pack(pcall(old, self, kind, ...))
			if hadGet then
				client.Get = hadGet
			else
				client.Get = nil
			end
			if result[1] then
				local char = lplr.Character
				local maid = type(self.emoteMaids) == 'table' and self.emoteMaids[lplr.UserId]
				if char and type(maid) == 'table' and maid.GiveTask and char:GetAttribute('PlayingEmote') ~= kind then
					char:SetAttribute('PlayingEmote', kind)
					maid:GiveTask(function()
						if char:GetAttribute('PlayingEmote') == kind then
							char:SetAttribute('PlayingEmote', nil)
						end
					end)
				end
				return table.unpack(result, 2, result.n)
			end
		end
	end

	local function unhook()
		local controller = bedwars.EmoteController
		if oldEmote and type(controller) == 'table' then
			controller.emote = ownEmote and oldEmote or nil
		end
		oldEmote = nil
	end

	EmoteWheelEditor = vape.Categories.Utility:CreateModule({
		Name = 'EmoteWheelEditor',
		Function = function(callback)
			if callback then
				hook()
				apply()
			else
				unhook()
				stopTrack()
				for slot = 1, SLOTS do
					hold(slot, nil)
				end
			end
		end,
		Tooltip = 'Puts any emote or animation in your emote wheel. Ones you do not own only show on your screen'
	})
	for slot = 1, SLOTS do
		Slots[slot] = EmoteWheelEditor:CreateDropdown({
			Name = 'Slot '..slot,
			List = list,
			Default = 'Empty',
			Function = apply,
			Tooltip = 'Emote in this wheel slot, Empty keeps your own'
		})
		Ids[slot] = EmoteWheelEditor:CreateTextBox({
			Name = 'Slot '..slot..' animation',
			Placeholder = 'animation id (optional)',
			Darker = true,
			Visible = function()
				return Slots[slot].Value ~= 'Empty'
			end,
			Tooltip = 'Plays this Roblox animation instead of the emote when you pick the slot'
		})
	end
end)


--@aether-file Utility/AutoQueue.lua
run(function()
    local AutoQueue
    local Mode
    local Resume
    local Delay
    local Notify

    local STATE_FILE = 'MeowClient/profiles/autowin.json'

    local function readState()
        if not isfile or not isfile(STATE_FILE) then return nil end
        local ok, data = pcall(function()
            return httpService:JSONDecode(readfile(STATE_FILE))
        end)
        if ok and type(data) == 'table' then return data end
        return nil
    end

    local function queueList()
        local list = {'From AutoWin', 'Random'}
        pcall(function()
            local ids = {}
            for id, meta in bedwars.QueueMeta do
                if not meta.disabled and not meta.voiceChatOnly then
                    table.insert(ids, id)
                end
            end
            table.sort(ids)
            for _, id in ipairs(ids) do
                table.insert(list, id)
            end
        end)
        return list
    end

    local function randomMode()
        local modes = {}
        pcall(function()
            for id, meta in bedwars.QueueMeta do
                if not meta.disabled and not meta.voiceChatOnly and not meta.rankCategory then
                    table.insert(modes, id)
                end
            end
        end)
        if #modes == 0 then return nil end
        return modes[math.random(1, #modes)]
    end

    local function resolveMode()
        local wanted = Mode.Value
        if wanted == 'From AutoWin' then
            local state = readState()
            wanted = state and state.queue or 'Random'
            if wanted == 'Current' then
                wanted = (state and state.fallback) or 'Random'
            end
        end
        if wanted == 'Random' or wanted == nil then
            return randomMode()
        end
        return wanted
    end

    local function canQueue()
        local ok, allowed = pcall(function()
            local state = bedwars.Store:getState()
            if state.Game and state.Game.customMatch then return false end
            if not state.Party or not state.Party.leader then return false end
            if state.Party.leader.userId ~= lplr.UserId then return false end
            return state.Party.queueState == 0
        end)
        return ok and allowed
    end

    AutoQueue = vape.Categories.Utility:CreateModule({
        Name = 'AutoQueue',
        Function = function(callback)
            if callback then
                AutoQueue:Clean(task.spawn(function()
                    task.wait(Delay.Value)
                    while AutoQueue.Enabled do
                        if canQueue() then
                            local mode = resolveMode()
                            if mode then
                                if Notify.Enabled then
                                    notif('AutoQueue', 'Queueing for '..tostring(mode), 4)
                                end
                                pcall(function()
                                    bedwars.QueueController:joinQueue(mode)
                                end)
                                task.wait(8)
                            else
                                task.wait(2)
                            end
                        else
                            task.wait(2)
                        end
                    end
                end))
            end
        end,
        Tooltip = 'Queues for a match from the lobby'
    })
    Mode = AutoQueue:CreateDropdown({
        Name = 'Gamemode',
        List = queueList(),
        Tooltip = 'Which queue to join'
    })
    Delay = AutoQueue:CreateSlider({
        Name = 'Queue delay',
        Min = 1,
        Max = 30,
        Default = 5,
        Suffix = ' seconds',
        Tooltip = 'How long to wait in the lobby before queueing'
    })
    Resume = AutoQueue:CreateToggle({
        Name = 'Resume from AutoWin',
        Default = true,
        Tooltip = 'Keeps queueing if AutoWin was on when you left the match'
    })
    Notify = AutoQueue:CreateToggle({
        Name = 'Notifications',
        Default = true,
        Tooltip = 'Tells you which mode is being queued'
    })

    task.delay(6, function()
        if not Resume.Enabled or AutoQueue.Enabled then return end
        local state = readState()
        if state and state.enabled and state.resume then
            if Notify.Enabled then
                notif('AutoQueue', 'AutoWin was running - queueing the next match', 6)
            end
            AutoQueue:Toggle()
        end
    end)
end)

