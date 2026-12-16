--@aether-file base.lua
local run = function(func)
	local success, result = xpcall(func, debug and debug.traceback or tostring)
	if not success then
		warn('[AetherV2] Skipped a SkyWars module during startup: '..tostring(result))
	end
	local yieldBuild = shared.vape and shared.vape.YieldBuild
	if yieldBuild then yieldBuild() end
	return success
end
local cloneref = cloneref or function(obj)
	return obj
end
local vapeEvents = setmetatable({}, {
	__index = function(self, index)
		self[index] = Instance.new('BindableEvent')
		return self[index]
	end
})

local playersService = cloneref(game:GetService('Players'))
local inputService = cloneref(game:GetService('UserInputService'))
local replicatedStorage = cloneref(game:GetService('ReplicatedStorage'))
local collectionService = cloneref(game:GetService('CollectionService'))
local httpService = cloneref(game:GetService('HttpService'))
local coreGui = cloneref(game:GetService('CoreGui'))
local tweenService = cloneref(game:GetService('TweenService'))
local runService = shared.vape.Libraries.profiler and shared.vape.Libraries.profiler.RunService or cloneref(game:GetService('RunService'))
local task = shared.vape.Libraries.profiler and shared.vape.Libraries.profiler.Task or task

local isnetworkowner = isnetworkowner or function()
	return true
end
local gameCamera = workspace.CurrentCamera
local lplr = playersService.LocalPlayer

local vape = shared.vape
local entitylib = vape.Libraries.entity
local targetinfo = vape.Libraries.targetinfo
local sessioninfo = vape.Libraries.sessioninfo
local uipallet = vape.Libraries.uipallet
local tween = vape.Libraries.tween
local color = vape.Libraries.color
local whitelist = vape.Libraries.whitelist
local prediction = vape.Libraries.prediction
local getcustomasset = vape.Libraries.getcustomasset

local skywars, remotes = {}, {}
local store = {
	blocks = {},
	hand = {},
	inventory = {},
	tools = {},
	noShoot = tick()
}
local ViewmodelTool
local ViewmodelMotor
local split

local function collection(tags, module, customadd, customremove)
	tags = typeof(tags) ~= 'table' and {tags} or tags
	local objs, connections = {}, {}

	for _, tag in tags do
		table.insert(connections, collectionService:GetInstanceAddedSignal(tag):Connect(function(v)
			if customadd then
				customadd(objs, v, tag)
				return
			end
			table.insert(objs, v)
		end))
		table.insert(connections, collectionService:GetInstanceRemovedSignal(tag):Connect(function(v)
			if customremove then
				customremove(objs, v, tag)
				return
			end
			v = table.find(objs, v)
			if v then
				table.remove(objs, v)
			end
		end))

		for _, v in collectionService:GetTagged(tag) do
			if customadd then
				customadd(objs, v, tag)
				continue
			end
			table.insert(objs, v)
		end
	end

	local cleanFunc = function(self)
		for _, v in connections do
			v:Disconnect()
		end
		table.clear(connections)
		table.clear(objs)
		table.clear(self)
	end
	if module then
		module:Clean(cleanFunc)
	end
	return objs, cleanFunc
end

local function getItem(check)
	for _, item in store.inventory do
		if item.Type == check then
			return item
		end
	end
end

local function getSword()
	local bestSword, bestSwordSlot, bestSwordDamage = nil, nil, 0
	for slot, item in store.inventory do
		item = skywars.ItemMeta[item.Type]
		local swordDamage = item and item.Melee and item.Melee.Damage or 0
		if swordDamage > bestSwordDamage then
			bestSword, bestSwordSlot, bestSwordDamage = item, slot, swordDamage
		end
	end
	return bestSword, bestSwordSlot
end

local function getPickaxe()
	local bestPick, bestPickSlot, bestPickDamage = nil, nil, math.huge
	for slot, item in store.inventory do
		item = skywars.ItemMeta[item.Type]
		local pickDamage = item and item.Pickaxe and item.Pickaxe.TimeMultiplier or math.huge
		if pickDamage < bestPickDamage then
			bestPick, bestPickSlot, bestPickDamage = item, slot, pickDamage
		end
	end
	return bestPick, bestPickSlot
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

local function notif(...)
	return vape:CreateNotification(...)
end

local function parsePositions(v, func)
	if v:IsA('Part') and v.Size // 1 == v.Size then
		local start = (v.Position - (v.Size / 2)) + Vector3.new(1.5, 1.5, 1.5)
		for x = 0, v.Size.X - 1, 3 do
			for y = 0, v.Size.Y - 1, 3 do
				for z = 0, v.Size.Z - 1, 3 do
					func(start + Vector3.new(x, y, z))
				end
			end
		end
	end
end

local function waitForChildOfType(obj, name, timeout, prop)
	local checktick = tick() + timeout
	local returned
	repeat
		returned = prop and obj[name] or obj:FindFirstChildOfClass(name)
		if returned or checktick < tick() then break end
		task.wait()
	until false
	return returned
end

local struck, struckFrame = {}, nil
local function fireRemote(name, ...)
	local id = remotes[name]
	local event = id and skywars.Remotes and skywars.Remotes[id]
	if not event then return false end
	if name == 'updateActiveItem' then
		store.serverItem, store.serverItemAt = (...), tick()
	elseif name == 'strike' or name == 'strikeEntity' then
		local target, frame = (...), store.frame
		if struckFrame ~= frame then
			struckFrame = frame
			table.clear(struck)
		end
		if frame and target ~= nil then
			if struck[target] then return true end
			struck[target] = true
		end
	end
	event:fire(...)
	return true
end
local function heldName()
	return store.hand and store.hand.Name or nil
end
local function equip(item)
	if not item then
		if store.handBack then return end
		store.handBack = true
		task.defer(function()
			store.handBack = nil
			local name = heldName()
			if store.serverItem ~= name or (store.serverItemAt or 0) < tick() - 1 then
				fireRemote('updateActiveItem', name)
			end
		end)
		return
	end
	local name = item.Name
	if store.serverItem ~= name or (store.serverItemAt or 0) < tick() - 1 then
		fireRemote('updateActiveItem', name)
	end
end
--@meow-powerup-consume-start
-- Serialize manual and automatic power-up use without changing the selected hotbar slot.
do
    local api = {History = {}}
    local cooldowns = {}
    local function available(name)
        local item = getItem(name)
        local meta = item and skywars.ItemMeta[item.Type]
        if not item or (tonumber(item.Quantity) or 1) <= 0 or not (meta and meta.PowerUp) then
            return nil, 'unavailable'
        end
        local active = skywars.Store:getState().PowerUps
        local kind = meta.PowerUp.Type
        if active and active[kind] then return nil, 'effect active' end
        if tostring(kind):lower():find('shield', 1, true) and (tonumber(lplr:GetAttribute('Shield')) or 0) > 0 then
            return nil, 'shield active'
        end
        local controller = skywars.CooldownController
        if controller and controller:isOnCooldown(name) then return nil, 'cooldown' end
        if (cooldowns[name] or 0) > tick() then return nil, 'retry cooldown' end
        return item, meta
    end
    api.Ready = function(name)
        local ok, item, meta = pcall(available, name)
        return ok and item ~= nil, ok and meta or tostring(item)
    end
    api.Use = function(name, source, owner)
        if not entitylib.isAlive or not lplr.Character then return false, 'not alive' end
        if store.consumeSession and (store.consumeSession.Phase == 'consuming' or store.consumeSession.Until > tick()) then return false, 'busy' end
        local ok, item, meta = pcall(available, name)
        if not ok or not item then return false, ok and meta or tostring(item) end
        local session = {
            Item = name, Source = source, Before = tonumber(item.Quantity),
            Character = lplr.Character, Began = tick(), Until = tick() + 2,
            Phase = 'consuming', Outcome = 'pending'
        }
        store.consumeSession = session
        cooldowns[name] = tick() + 0.5
        table.insert(api.History, session)
        if #api.History > 12 then table.remove(api.History, 1) end
        task.spawn(function()
            local selected = false
            local succeeded, failure = pcall(function()
                if lplr.Character ~= session.Character or not entitylib.isAlive or (owner and not owner.Enabled) then
                    session.Outcome = 'cancelled'
                    return
                end
                if not fireRemote('updateActiveItem', name) then error('Equip remote unavailable') end
                selected = true
                if not fireRemote('usePowerUp') then error('Power-up remote unavailable') end
                -- Restore the current client selection after dispatch; never move the hotbar.
                equip(nil)
                selected = false
                local deadline = tick() + 1.25
                repeat
                    local current = getItem(name)
                    local after = current and tonumber(current.Quantity)
                    local active = skywars.Store:getState().PowerUps
                    if not current or (session.Before and after and after < session.Before)
                        or (active and active[meta.PowerUp.Type]) then
                        session.After, session.Outcome = after or 0, 'confirmed'
                        return
                    end
                    if lplr.Character ~= session.Character then session.Outcome = 'character changed'; return end
                    task.wait(0.05)
                until tick() >= deadline
                session.Outcome = 'unconfirmed'
                cooldowns[name] = tick() + 3
            end)
            if selected then pcall(equip, nil) end
            if not succeeded then
                session.Outcome, session.Error = 'error', tostring(failure)
                cooldowns[name] = tick() + 3
            end
            session.Phase, session.Finished, session.Until = 'finished', tick(), tick() + 0.25
            if store.consumeSession == session then store.consumeSession = nil end
        end)
        return true, session
    end
    store.powerUpConsume = api
end

--@meow-powerup-consume-end

local function voidFloor()
	if (store.floorAt or 0) > tick() then return store.floor end
	if store.lowDirty then
		store.lowDirty = nil
		local low = math.huge
		for pos in store.blocks do
			if pos.Y < low then
				low = pos.Y
			end
		end
		store.lowBlock = low
	end
	local low = store.lowBlock or math.huge
	store.floor, store.floorAt = low == math.huge and -1000 or low - 12, tick() + 10
	return store.floor
end
local function framePing()
	if store.pingFrame ~= store.frame or not store.frame then
		store.pingFrame, store.ping = store.frame, lplr:GetNetworkPing()
	end
	return store.ping
end
local function attachPosition(ent, height)
	local root = ent.RootPart
	local lead = math.clamp(framePing() + 0.05, 0.15, 0.35)
	local offset = root.AssemblyLinearVelocity * lead
	if ent.Humanoid and ent.Humanoid.FloorMaterial == Enum.Material.Air then
		offset += Vector3.new(0, -0.5 * workspace.Gravity * lead * lead, 0)
	else
		offset = Vector3.new(offset.X, 0, offset.Z)
	end
	if offset.Magnitude > 45 then
		offset = offset.Unit * 45
	end
	local position = root.Position + offset + Vector3.new(0, height, 0)
	return Vector3.new(position.X, math.max(position.Y, voidFloor()), position.Z)
end
local function fallen(ent)
	return ent.RootPart.Position.Y < voidFloor() - 25
end
local function bodyRoot()
	return entitylib.character.RootPart
end
local function realRoot()
	return split and split.Real or entitylib.character.RootPart
end
local function mergeRoot(owner, force)
	if not split then return end
	if owner then
		split.Owners[owner] = nil
	end
	if not force and next(split.Owners) then return end
	local state = split
	split = nil
	store.split = nil
	local real, clone, character = state.Real, state.Clone, state.Character
	if entitylib.character.RootPart == clone then
		entitylib.character.RootPart = real
		entitylib.character.HumanoidRootPart = real
	end
	if real.Parent and clone.Parent and character.Parent then
		local velocity = clone.AssemblyLinearVelocity
		character.Parent = replicatedStorage
		real.Parent = character
		real.CFrame = clone.CFrame
		clone:Destroy()
		character.PrimaryPart = real
		character.Parent = workspace
		real.CanCollide = true
		real.AssemblyLinearVelocity = velocity
	else
		clone:Destroy()
	end
end
local function splitRoot(owner)
	if split then
		split.Owners[owner] = true
		return split.Real
	end
	if not entitylib.isAlive then return nil end
	local character = lplr.Character
	local real = entitylib.character.RootPart
	if not (character and character.Parent == workspace and real and real.Parent == character and isnetworkowner(real)) then return nil end
	local velocity = real.AssemblyLinearVelocity
	character.Parent = replicatedStorage
	local clone = real:Clone()
	clone.Parent = character
	real.Parent = workspace
	clone.AssemblyLinearVelocity = velocity
	character.PrimaryPart = clone
	character.Parent = workspace
	real.CanCollide = false
	entitylib.character.RootPart = clone
	entitylib.character.HumanoidRootPart = clone
	split = {Real = real, Clone = clone, Character = character, Owners = {[owner] = true}, GoalAt = 0}
	store.split = split
	return real
end
local function sendRoot(position)
	if not entitylib.isAlive then return end
	if split then
		split.Goal, split.GoalAt, split.GoalFrame = position, tick(), store.frame
		split.Real.CFrame = CFrame.new(position) * (split.Clone.CFrame - split.Clone.CFrame.Position)
		split.Real.AssemblyLinearVelocity = Vector3.zero
		return
	end
	local root = entitylib.character.RootPart
	root.CFrame = CFrame.new(position) * (root.CFrame - root.CFrame.Position)
	root.AssemblyLinearVelocity = Vector3.zero
end
local OWNERS = {'staller', 'antiDeath', 'autoClutch', 'autoWin', 'breakerTrip', 'voidPush', 'spawnTrap', 'boxAura', 'infiniteAura', 'playerAttach', 'reach', 'eggProtector', 'godMode'}
local function outranked(name)
	for _, flag in OWNERS do
		if flag == name then return false end
		if store[flag] then return true end
	end
	return false
end
local function strikeReady(ent)
	local last = ent.LastHit
	if not last then return true end
	return tick() - last >= math.clamp(0.4 - framePing() * 2 - 0.08, 0.05, 0.3)
end
local function blockMeta(item)
	if not item then return nil end
	if item.Rewrite then
		local team = skywars.TeamController and skywars.TeamController:getPlayerTeamId(lplr)
		item = skywars.ItemMeta[(item.Rewrite.Type:gsub('{TeamId}', team or 'White'))]
	end
	return item and item.Block and item or nil
end
function store.cell(position)
	return Vector3.new(math.round(position.X / 3) * 3, math.round(position.Y / 3) * 3, math.round(position.Z / 3) * 3)
end
function store.blockItem(count)
	local best, bestTime, amount
	for _, item in store.inventory do
		local meta = skywars.ItemMeta[item.Type]
		local block = (item.Quantity or 1) >= (count or 1) and blockMeta(meta)
		if block and not block.Block.CollectionTag and block.Block.BreakTime ~= math.huge and (not bestTime or block.Block.BreakTime > bestTime) then
			best, bestTime, amount = meta, block.Block.BreakTime, item.Quantity or 1
		end
	end
	return best, amount or 0
end
store.neighbours = {Vector3.new(0, 3, 0), Vector3.new(0, -3, 0)}
for x = -1, 1 do
	for z = -1, 1 do
		if x ~= 0 or z ~= 0 then
			table.insert(store.neighbours, Vector3.new(x * 3, 0, z * 3))
		end
	end
end
store.pendingCells = {}

function store.filled(cell)
	return store.blocks[cell] ~= nil or (store.pendingCells[cell] or 0) > tick()
end

function store.anchored(cell)
	for _, offset in store.neighbours do
		if store.filled(cell + offset) then return true end
	end
	return false
end
function store.orderCells(cells, extras)
	local order, done = {}, {}
	local function sendable(cell)
		if done[cell] then return false end
		for _, offset in store.neighbours do
			local n = cell + offset
			if done[n] or store.filled(n) then return true end
		end
		return false
	end
	local wanted = {}
	for _, cell in cells do
		if not store.filled(cell) then
			table.insert(wanted, cell)
		end
	end
	repeat
		local progress = false
		for _, cell in wanted do
			if sendable(cell) then
				done[cell] = true
				table.insert(order, cell)
				progress = true
			end
		end
		if not progress and extras then
			for _, extra in extras do
				if not store.filled(extra) and sendable(extra) then
					local useful = false
					for _, cell in wanted do
						if not done[cell] and (cell - extra).Magnitude < 5 then
							useful = true
							break
						end
					end
					if useful then
						done[extra] = true
						table.insert(order, extra)
						progress = true
						break
					end
				end
			end
		end
	until not progress
	return order
end
function store.cellFree(cell)
	local util = skywars.BlockUtil
	if not util then return true end
	local ok, result = pcall(util.canPlace, cell, lplr)
	return not ok or result
end
function store.placeCells(cells, item)
	if #cells == 0 or not item or not skywars.InventoryController then return 0 end
	local now = tick()
	for cell, untilAt in store.pendingCells do
		if untilAt < now then
			store.pendingCells[cell] = nil
		end
	end
	equip(item)
	local sent = 0
	for _, cell in cells do
		local id = skywars.InventoryController:registerItemPrediction(item.Name, -1)
		if id and id ~= '' then
			fireRemote('placeBlock', cell, 0, id)
			store.pendingCells[cell] = tick() + math.clamp(lplr:GetNetworkPing() * 2 + 0.3, 0.4, 1.2)
			sent += 1
		end
	end
	equip(nil)
	return sent
end

run(function()
	entitylib.addPlayer = function(plr)
		if plr.Character then
			entitylib.refreshEntity(plr.Character, plr)
		end
		entitylib.PlayerConnections[plr] = {
			plr.CharacterAdded:Connect(function(char)
				entitylib.refreshEntity(char, plr)
			end),
			plr.CharacterRemoving:Connect(function(char)
				entitylib.removeEntity(char, plr == lplr)
			end),
			plr:GetAttributeChangedSignal('TeamId'):Connect(function()
				for _, v in entitylib.List do
					if v.Targetable ~= entitylib.targetCheck(v) then
						entitylib.refreshEntity(v.Character, v.Player)
					end
				end

				if plr == lplr then
					entitylib.start()
				else
					entitylib.refreshEntity(plr.Character, plr)
				end
			end)
		}
	end

	entitylib.addEntity = function(char, plr, teamfunc)
		if not char then return end
		entitylib.EntityThreads[char] = task.spawn(function()
			local hum = waitForChildOfType(char, 'Humanoid', 10)
			local humrootpart = hum and waitForChildOfType(hum, 'RootPart', workspace.StreamingEnabled and 9e9 or 10, true)
			local head = char:WaitForChild('Head', 10) or humrootpart

			if hum and humrootpart then
				local entity = {
					Connections = {},
					Character = char,
					Health = plr and plr:GetAttribute('Health') or 100,
					Head = head,
					Humanoid = hum,
					HumanoidRootPart = humrootpart,
					HipHeight = hum.HipHeight + (humrootpart.Size.Y / 2) + (hum.RigType == Enum.HumanoidRigType.R6 and 2 or 0),
					MaxHealth = 100,
					NPC = plr == nil,
					Player = plr,
					RootPart = humrootpart,
					TeamCheck = teamfunc
				}

				if plr == lplr then
					entity.GroundPosition = Vector3.zero
					entitylib.character = entity
					entitylib.isAlive = true
					entitylib.Events.LocalAdded:Fire(entity)
				else
					entity.Targetable = (teamfunc or entitylib.targetCheck)(entity)
					table.insert(entity.Connections, hum.AnimationPlayed:Connect(function(track)
						entitylib.Events.AnimationPlayed:Fire(plr, track)
					end))

					for _, v in entitylib.getUpdateConnections(entity) do
						table.insert(entity.Connections, v:Connect(function()
							local health = plr and plr:GetAttribute('Health') or 100
							if health < entity.Health then
								entity.LastHit = tick()
							end
							entity.Health = health
							entitylib.Events.EntityUpdated:Fire(entity)
						end))
					end

					table.insert(entitylib.List, entity)
					entitylib.Events.EntityAdded:Fire(entity)
				end
			end
			entitylib.EntityThreads[char] = nil
		end)
	end

	entitylib.getUpdateConnections = function(ent)
		local connections = {
			{
				Connect = function()
					ent.Friend = ent.Player and isFriend(ent.Player) or nil
					ent.Target = ent.Player and isTarget(ent.Player) or nil
					return {Disconnect = function() end}
				end
			}
		}
		if ent.Player then
			table.insert(connections, 1, ent.Player:GetAttributeChangedSignal('Health'))
		end
		return connections
	end

	entitylib.targetCheck = function(ent)
		if ent.TeamCheck then
			return ent:TeamCheck()
		end
		if ent.NPC then return true end
		if isFriend(ent.Player) then return false end
		if not select(2, whitelist:get(ent.Player)) then return false end
		local mine, theirs = lplr:GetAttribute('TeamId'), ent.Player:GetAttribute('TeamId')
		if mine == nil or theirs == nil then return true end
		return mine ~= theirs
	end

	entitylib.getEntityColor = function(ent)
		ent = ent.Player
		if not (ent and vape.Categories.Main.Options['Use team color'].Enabled) then return end
		if isFriend(ent, true) then
			return Color3.fromHSV(vape.Categories.Friends.Options['Friends color'].Hue, vape.Categories.Friends.Options['Friends color'].Sat, vape.Categories.Friends.Options['Friends color'].Value)
		end
		local team = ent:GetAttribute('TeamId')
		if not (team and skywars.TeamController) then return end
		local ok, teamColor = pcall(skywars.TeamController.getTeamColour, skywars.TeamController, team)
		return ok and typeof(teamColor) == 'Color3' and teamColor or nil
	end
end)
entitylib.start()

run(function()
	local include = replicatedStorage:WaitForChild('rbxts_include', 30)
	local started = tick()

	local function gameRequire(module, timeout)
		local deadline = tick() + timeout
		repeat
			local known = false
			if getloadedmodules then
				local ok, list = pcall(getloadedmodules)
				if ok and type(list) == 'table' then
					known = true
					if table.find(list, module) then
						return require(module)
					end
				end
			end
			if not known and tick() - started > 8 then
				return require(module)
			end
			task.wait(0.1)
		until tick() > deadline
		error('the game has not loaded '..module.Name..' yet')
	end

	local core = gameRequire(include['node_modules']['@flamework'].core.out, 45)
	local Flamework, Reflect = core.Flamework, core.Reflect
	local ids, found = {}, {}

	local deadline = tick() + 45
	local ignited = false
	repeat
		local ok, value = pcall(debug.getupvalue, Flamework.ignite, 1)
		if ok and value then
			ignited = true
			break
		end
		task.wait(0.1)
	until tick() > deadline
	if not ignited then
		error('the game did not finish starting')
	end

	local function searchFunction(list, func, depth)
		local ok, constants = pcall(debug.getconstants, func)
		if ok and type(constants) == 'table' then
			for _, v in constants do
				if type(v) == 'string' and v:find('^%x%x%x%x%x%x%x%x%-%x%x%x%x%-') and not table.find(list, v) then
					table.insert(list, v)
				end
			end
		end
		if depth > 0 then
			local protoOk, protos = pcall(debug.getprotos, func)
			if protoOk and type(protos) == 'table' then
				for _, proto in protos do
					searchFunction(list, proto, depth - 1)
				end
			end
		end
	end

	for id, class in Reflect.idToObj do
		local name = tostring(class)
		if type(class) == 'table' and not ids[name] then
			ids[name] = id
			local methods = {}
			for method, func in class do
				if type(func) == 'function' then
					local list = {}
					searchFunction(list, func, 2)
					if #list > 0 then
						methods[method] = list
					end
				end
			end
			found[name] = methods
		end
	end

	local function event(controller, method, index)
		local list = found[controller] and found[controller][method]
		return list and list[index or 1] or nil
	end

	remotes.strike = event('MeleeController', 'strikeDesktop')
	for _, id in (found.MeleeController and found.MeleeController.attemptStrikeDesktop or {}) do
		if id ~= remotes.strike then
			remotes.strikeEntity = id
		end
	end
	remotes.updateActiveItem = event('HotbarController', 'updateActiveItem')
	remotes.chargeBow = event('ProjectileController', 'chargeBow')
	remotes.placeBlock = event('BlockController', 'placeBlock')
	remotes.hitBlock = event('BlockController', 'hitBlock')
	remotes.openChest = event('ChestController', 'openChest')
	remotes.updateChest = event('ChestController', 'updateChest')
	remotes.closeChest = event('ChestController', 'closeChest')
	remotes.chestContents = event('ChestController', 'onStart')
	remotes.purchaseItem = event('GameShopController', 'purchaseItem')
	remotes.purchaseItemUpgrade = event('GameShopController', 'purchaseItemUpgrade')
	remotes.purchaseTeamUpgrade = event('GameShopController', 'purchaseTeamUpgrade')
	remotes.usePowerUp = event('PowerUpController', 'usePowerUp')
	remotes.knockback = event('PlayerVelocityController', 'onStart')
	remotes.itemPrediction = event('InventoryController', 'registerItemPrediction')
	remotes.damage = event('HealthController', 'onStart')
	remotes.projectileEvents = found.ProjectileController and found.ProjectileController.onStart or {}

	local scripts = lplr:WaitForChild('PlayerScripts', 30):WaitForChild('TS', 30)
	skywars = setmetatable({
		CameraUtil = gameRequire(scripts.util['camera-util'], 15).CameraUtil,
		FireOrigin = gameRequire(replicatedStorage.TS.projectile['projectile-constants'], 15).ProjectileConstants.ORIGIN_OFFSET,
		Gravity = gameRequire(replicatedStorage.TS.world['world-constants'], 15).WorldConstants.WORLD_ACCELERATION.Y,
		ItemMeta = gameRequire(replicatedStorage.TS.item.item, 15).Items,
		Remotes = gameRequire(scripts.events, 15).Events,
		Store = gameRequire(scripts.ui.rodux['global-store'], 15).GlobalStore,
		Shop = gameRequire(replicatedStorage.TS.game.shop['game-shop'], 15).Shops,
		MeleeConstants = gameRequire(replicatedStorage.TS.melee['melee-constants'], 15).MeleeConstants,
		BlockConstants = gameRequire(replicatedStorage.TS.block['block-constants'], 15).BlockConstants,
		BlockUtil = gameRequire(replicatedStorage.TS.util['block-util'], 15).BlockUtil
	}, {
		__index = function(self, ind)
			local id = ids[ind]
			if not id then return nil end
			local ok, dependency = pcall(Flamework.resolveDependency, id)
			if ok and dependency ~= nil then
				rawset(self, ind, dependency)
				return dependency
			end
			return nil
		end
	})

	local kills = sessioninfo:AddItem('Kills')
	local eggs = sessioninfo:AddItem('Eggs')
	local wins = sessioninfo:AddItem('Wins')
	local games = sessioninfo:AddItem('Games')

	task.delay(1, function()
		games:Increment()
	end)

	local function updateStore(newStore, oldStore)
		if newStore.GameCurrency ~= oldStore.GameCurrency and newStore.GameCurrency then
			vapeEvents.CurrencyChange:Fire(table.clone(newStore.GameCurrency.Quantities))
		end

		if newStore.ActiveSlot ~= oldStore.ActiveSlot and newStore.Inventory then
			store.hand = newStore.Inventory.Contents[newStore.ActiveSlot]
			store.hand = store.hand and skywars.ItemMeta[store.hand.Type] or {}
			store.serverItem, store.serverItemAt = heldName(), tick()
		end

		if newStore.Inventory ~= oldStore.Inventory and newStore.Inventory then
			local before = heldName()
			store.inventory = newStore.Inventory.Contents
			store.hand = newStore.Inventory.Contents[newStore.ActiveSlot]
			store.hand = store.hand and skywars.ItemMeta[store.hand.Type] or {}
			store.tools.sword, store.tools.swordSlot = getSword()
			store.tools.pickaxe, store.tools.pickaxeSlot = getPickaxe()
			if heldName() ~= before then
				store.serverItemAt = 0
			end
			vapeEvents.InventoryAmountChanged:Fire()
		end

		if oldStore.Profile and oldStore.Profile.WasTeleporting and newStore.Profile and newStore.Profile.Stats ~= oldStore.Profile.Stats and newStore.Profile.Stats and oldStore.Profile.Stats then
			if newStore.Profile.Stats.Kills ~= oldStore.Profile.Stats.Kills and oldStore.Profile.Stats.Kills then
				kills:Increment()
			end

			if newStore.Profile.Stats.Wins ~= oldStore.Profile.Stats.Wins and oldStore.Profile.Stats.Wins then
				wins:Increment()
			end
		end
	end

	local storeChanged = skywars.Store.changed:connect(updateStore)
	updateStore(skywars.Store:getState(), {})

	vape:Clean(entitylib.Events.LocalAdded:Connect(function()
		store.serverItemAt = 0
	end))
	vape:Clean(entitylib.Events.LocalRemoved:Connect(function()
		if split then
			local clone = split.Clone
			split = nil
			store.split = nil
			pcall(clone.Destroy, clone)
		end
	end))
	vape:Clean(runService.PreSimulation:Connect(function()
		store.frame = (store.frame or 0) + 1
	end))
	vape:Clean(runService.Heartbeat:Connect(function()
		if not split then return end
		local real, clone = split.Real, split.Clone
		if not (entitylib.isAlive and real.Parent and clone.Parent) then
			mergeRoot(nil, true)
			return
		end
		if split.GoalAt > tick() - 0.1 then
			if split.GoalFrame ~= store.frame or not store.frame then
				real.CFrame = CFrame.new(split.Goal) * (clone.CFrame - clone.CFrame.Position)
				real.AssemblyLinearVelocity = Vector3.zero
			end
		else
			real.CFrame = clone.CFrame
			real.AssemblyLinearVelocity = clone.AssemblyLinearVelocity
		end
	end))
	vape:Clean(function()
		mergeRoot(nil, true)
	end)

	task.spawn(function()
		repeat
			if entitylib.isAlive then
				entitylib.character.GroundPosition = entitylib.character.Humanoid.FloorMaterial ~= Enum.Material.Air and bodyRoot().Position or entitylib.character.GroundPosition
			end
			task.wait()
		until vape.Loaded == nil
	end)

	local function addBlock(pos, v)
		store.blocks[pos] = v
		if pos.Y < (store.lowBlock or math.huge) then
			store.lowBlock = pos.Y
		end
	end
	local function trackContainer(container)
		vape:Clean(container.DescendantAdded:Connect(function(v)
			parsePositions(v, function(pos)
				addBlock(pos, v)
			end)
		end))
		vape:Clean(container.DescendantRemoving:Connect(function(v)
			parsePositions(v, function(pos)
				if store.blocks[pos] == v then
					store.blocks[pos] = nil
					if pos.Y == store.lowBlock then
						store.lowDirty = true
					end
				end
			end)
		end))
		for _, v in container:GetDescendants() do
			parsePositions(v, function(pos)
				addBlock(pos, v)
			end)
		end
	end

	if workspace:FindFirstChild('BlockContainer') then
		trackContainer(workspace.BlockContainer)
	end
	vape:Clean(workspace.ChildAdded:Connect(function(v)
		if v.Name == 'BlockContainer' then
			table.clear(store.blocks)
			store.lowBlock, store.lowDirty = nil, nil
			trackContainer(v)
		end
	end))

	if type(vape.SetGameInfo) == 'function' then
		vape:SetGameInfo({Name = 'SkyWars'})
	end

	vape:Clean(function()
		for _, v in vapeEvents do
			v:Destroy()
		end
		table.clear(ids)
		table.clear(found)
		table.clear(remotes)
		table.clear(vapeEvents)
		table.clear(skywars)
		table.clear(store.blocks)
		table.clear(store)
		storeChanged:disconnect()
		storeChanged = nil
	end)
end)

if not skywars.Store then
	notif('AetherV2', 'SkyWars did not start because the game was still loading. Reinject once you are in the match.', 15, 'alert')
end

for _, v in {
	'Reach', 'Disabler', 'MurderMystery', 'Killaura', 'AutoClicker', 'NoFallDamage', 'AutoObby',
	'AntiKillParts', 'FastClimb', 'ForceShiftLock', 'Glide', 'NoCameraCollision', 'NoSlide', 'Parkour', 'PromptAura', 'Spider', 'Step', 'Wallhop'
} do
	vape:Remove(v)
end


--@aether-file Blatant/AntiDeath.lua
run(function()
	local AntiDeath
	local Threshold
	local Height
	local MaxTime
	local PowerUps
	local BuyAdrenaline
	local VoidSave
	local Notify
	local platform
	local escape
	local lastGround
	local cooldown = 0
	local rayCheck = RaycastParams.new()
	rayCheck.FilterType = Enum.RaycastFilterType.Include

	local function health()
		return lplr:GetAttribute('Health') or 100
	end

	local function blockRay(origin, distance)
		local container = workspace:FindFirstChild('BlockContainer')
		if not container then return nil end
		rayCheck.FilterDescendantsInstances = {container}
		return workspace:Raycast(origin, Vector3.new(0, -distance, 0), rayCheck)
	end

	local function lowestBlock()
		return voidFloor() + 12
	end

	local function moveTo(position)
		local root = bodyRoot()
		root.CFrame = CFrame.new(position) * (root.CFrame - root.CFrame.Position)
		root.AssemblyLinearVelocity = Vector3.zero
	end

	local function usePowerUp(name)
		local meta = skywars.ItemMeta[name]
		local active = skywars.Store:getState().PowerUps
		if getItem(name) and meta and meta.PowerUp and not (active and active[meta.PowerUp.Type]) and not skywars.CooldownController:isOnCooldown(name) then
			fireRemote('updateActiveItem', name)
			fireRemote('usePowerUp')
			equip(nil)
			return true
		end
		return false
	end

	local function buyAdrenaline()
		local active = skywars.Store:getState().PowerUps
		if getItem('Adrenaline') or (active and active.Adrenaline) or skywars.CooldownController:isOnCooldown('Adrenaline') then return end
		local currency = skywars.Store:getState().GameCurrency
		for _, shopItem in skywars.Shop.Blacksmith.Items do
			if shopItem.ItemType == 'Adrenaline' then
				if currency and (currency.Quantities[shopItem.CurrencyType] or 0) >= shopItem.Price then
					fireRemote('purchaseItem', 'Blacksmith', shopItem.ItemIndex)
					local started = tick()
					repeat task.wait() until getItem('Adrenaline') or tick() - started > 1.5 or not AntiDeath.Enabled
					usePowerUp('Adrenaline')
				end
				break
			end
		end
	end

	local function usePowerUps()
		usePowerUp('Shield')
		if not usePowerUp('Adrenaline') and BuyAdrenaline.Enabled then
			task.spawn(buyAdrenaline)
		end
	end

	local function land()
		local state = escape
		escape = nil
		store.antiDeath = nil
		if platform then
			platform:Destroy()
			platform = nil
		end
		if not (state and entitylib.isAlive) then return end
		local root = bodyRoot()
		local hit = blockRay(root.Position, 500)
		if hit then
			moveTo(hit.Position + Vector3.new(0, entitylib.character.HipHeight + 0.2, 0))
		else
			moveTo(state.Origin)
		end
	end

	local function takeOff()
		local root = bodyRoot()
		local top = root.Position.Y + Height.Value
		escape = {
			Origin = lastGround or root.Position,
			Started = tick(),
			Y = top
		}
		store.antiDeath = true
		platform = Instance.new('Part')
		platform.Name = 'AetherAntiDeath'
		platform.Size = Vector3.new(16, 1, 16)
		platform.Anchored = true
		platform.CanQuery = false
		platform.Transparency = 0.7
		platform.Material = Enum.Material.ForceField
		platform.Color = Color3.fromRGB(99, 220, 130)
		platform.CFrame = CFrame.new(root.Position.X, top - entitylib.character.HipHeight - 0.5, root.Position.Z)
		platform.Parent = workspace
		moveTo(Vector3.new(root.Position.X, top, root.Position.Z))
		if PowerUps.Enabled then
			usePowerUps()
		end
		if Notify.Enabled then
			notif('AntiDeath', 'Low health, moved you '..Height.Value..' studs up.', 4, 'warning')
		end
	end

	AntiDeath = vape.Categories.Blatant:CreateModule({
		Name = 'AntiDeath',
		Function = function(callback)
			if callback then
				AntiDeath:Clean(entitylib.Events.LocalRemoved:Connect(function()
					escape = nil
					store.antiDeath = nil
					lastGround = nil
					if platform then
						platform:Destroy()
						platform = nil
					end
				end))
				AntiDeath:Clean(runService.Heartbeat:Connect(function()
					if not entitylib.isAlive or outranked('antiDeath') then return end
					local root = bodyRoot()
					local hum = entitylib.character.Humanoid

					if escape then
						if platform then
							platform.CFrame = CFrame.new(root.Position.X, platform.Position.Y, root.Position.Z)
						end
						if root.Position.Y < escape.Y - 12 then
							moveTo(Vector3.new(root.Position.X, escape.Y, root.Position.Z))
						end
						if tick() - escape.Started > MaxTime.Value or health() > math.min(Threshold.Value + 25, 99) then
							cooldown = tick() + 3
							land()
						end
						return
					end

					if hum.FloorMaterial ~= Enum.Material.Air and blockRay(root.Position, entitylib.character.HipHeight + 3) then
						lastGround = root.Position
					end

					if VoidSave.Enabled and lastGround and root.AssemblyLinearVelocity.Y < -10 then
						local low = lowestBlock()
						if low ~= math.huge and root.Position.Y < low - 12 and not blockRay(root.Position, 500) then
							moveTo(lastGround + Vector3.new(0, 1, 0))
							if Notify.Enabled then
								notif('AntiDeath', 'Saved you from the void.', 3, 'warning')
							end
							return
						end
					end

					if health() <= Threshold.Value and health() > 0 and cooldown < tick() then
						takeOff()
					end
				end))
			else
				land()
			end
		end,
		Tooltip = 'Moves you out of reach when low and saves you from the void'
	})
	Threshold = AntiDeath:CreateSlider({
		Name = 'HP Threshold',
		Min = 1,
		Max = 90,
		Default = 30,
		Suffix = 'hp'
	})
	Height = AntiDeath:CreateSlider({
		Name = 'Height',
		Min = 20,
		Max = 150,
		Default = 60,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	MaxTime = AntiDeath:CreateSlider({
		Name = 'Max time',
		Min = 2,
		Max = 30,
		Default = 10,
		Suffix = 's',
		Tooltip = 'How long you stay up before it brings you down'
	})
	PowerUps = AntiDeath:CreateGroup({
		Name = 'Use power-ups',
		Default = true,
		Tooltip = 'Uses shields and adrenaline right away'
	})
	BuyAdrenaline = PowerUps:CreateToggle({
		Name = 'Buy adrenaline',
		Default = true,
		Darker = true,
		Tooltip = 'Buys and uses an Adrenaline when you have none'
	})
	VoidSave = AntiDeath:CreateToggle({
		Name = 'Void save',
		Default = true,
		Tooltip = 'Teleports you back when you fall under the map'
	})
	Notify = AntiDeath:CreateToggle({
		Name = 'Notify',
		Default = true
	})
end)


--@aether-file Blatant/AntiFall.lua
run(function()
	local AntiFall
	local Mode
	local Material
	local Color
	local part

	local function getLowGround()
		local mag = math.huge
		for pos in store.blocks do
			if pos.Y < mag and not store.blocks[pos + Vector3.new(0, 3, 0)] then
				mag = pos.Y
			end
		end
		return mag
	end

	AntiFall = vape.Categories.Blatant:CreateModule({
		Name = 'AntiFall',
		Function = function(callback)
			if callback then
				local pos, debounce = getLowGround(), tick()
				if pos ~= math.huge then
					local middle = next(store.blocks)
					part = Instance.new('Part')
					part.Size = Vector3.new(10000, 1, 10000)
					part.Transparency = 1 - Color.Opacity
					part.Material = Enum.Material[Material.Value]
					part.Color = Color3.fromHSV(Color.Hue, Color.Sat, Color.Value)
					part.Position = Vector3.new(middle.X, pos - 2, middle.Z)
					part.CanCollide = Mode.Value == 'Collide'
					part.Anchored = true
					part.CanQuery = false
					part.Parent = workspace
					AntiFall:Clean(part)
					AntiFall:Clean(part.Touched:Connect(function(touchedpart)
						if touchedpart.Parent == lplr.Character and entitylib.isAlive and debounce < tick() then
							local root = bodyRoot()
							debounce = tick() + 0.1
							if Mode.Value == 'Velocity' then
								root.Velocity = Vector3.new(root.Velocity.X, 100, root.Velocity.Z)
							end
						end
					end))
				end
			else
				part = nil
			end
		end,
		Tooltip = 'Prevents you from falling into the void'
	})
	Mode = AntiFall:CreateDropdown({
		Name = 'Move Mode',
		List = {'Velocity', 'Collide'},
		Function = function(val)
			if part then
				part.CanCollide = val == 'Collide'
			end
		end,
		Tooltip = 'Velocity - launches you upward\nCollide - lets you walk on it'
	})
	local materials = {'ForceField'}
	for _, v in Enum.Material:GetEnumItems() do
		if v.Name ~= 'ForceField' then
			table.insert(materials, v.Name)
		end
	end
	Material = AntiFall:CreateDropdown({
		Name = 'Material',
		List = materials,
		Function = function(val)
			if part then
				part.Material = Enum.Material[val]
			end
		end
	})
	Color = AntiFall:CreateColorSlider({
		Name = 'Color',
		DefaultOpacity = 0.5,
		Function = function(h, s, v, o)
			if part then
				part.Color = Color3.fromHSV(h, s, v)
				part.Transparency = 1 - o
			end
		end
	})
end)


--@aether-file Blatant/AutoChargeProj.lua
run(function()
	local AutoChargeProj
	local Charge
	local class, original, wrapper

	local function hook()
		local controller = skywars.ProjectileController
		local meta = controller and getmetatable(controller)
		class = type(meta) == 'table' and type(rawget(meta, 'getStrength')) == 'function' and meta or nil
		if not class then return false end
		if class.getStrength == wrapper then return true end
		original = class.getStrength
		wrapper = function(self, ...)
			if AutoChargeProj.Enabled then
				return Charge.Value / 100
			end
			return original(self, ...)
		end
		class.getStrength = wrapper
		return true
	end

	AutoChargeProj = vape.Categories.Blatant:CreateModule({
		Name = 'AutoChargeProj',
		Function = function(callback)
			if callback then
				if not hook() then
					notif('AutoChargeProj', 'The bow charge could not be found.', 6, 'warning')
				end
			elseif class and class.getStrength == wrapper then
				class.getStrength = original
				wrapper = nil
			end
		end,
		Tooltip = 'Fires at the set charge however long you draw'
	})
	Charge = AutoChargeProj:CreateSlider({
		Name = 'Charge',
		Min = 1,
		Max = 100,
		Default = 100,
		Suffix = '%',
		Tooltip = 'How far to charge before firing'
	})
end)


--@aether-file Blatant/AutoClutch.lua
run(function()
	local AutoClutch
	local MaxBlocks
	local FallSpeed
	local nextTry = 0
	local SERVER = 20
	local FACES = {Vector3.new(3, 0, 0), Vector3.new(-3, 0, 0), Vector3.new(0, 0, 3), Vector3.new(0, 0, -3), Vector3.new(0, 3, 0), Vector3.new(0, -3, 0)}
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Include

	local function release()
		if store.autoClutch then
			store.autoClutch = nil
			mergeRoot('AutoClutch')
		end
	end

	local function route(goal, limit, origin)
		if store.anchored(goal) then return {goal} end
		local from, depth = {[goal] = false}, {[goal] = 0}
		local queue, head = {goal}, 1
		while head <= #queue and head < 1500 do
			local cell = queue[head]
			head += 1
			if depth[cell] < limit then
				for _, face in FACES do
					local n = cell + face
					if from[n] == nil and not store.filled(n) and (n - origin).Magnitude <= SERVER then
						from[n] = cell
						depth[n] = depth[cell] + 1
						if store.anchored(n) then
							local path = {}
							local walk = n
							while walk do
								table.insert(path, walk)
								walk = from[walk]
							end
							return path
						end
						table.insert(queue, n)
					end
				end
			end
		end
		return nil
	end

	local function voidBelow(position)
		local map = workspace:FindFirstChild('BlockContainer')
		if not map then return false end
		rayParams.FilterDescendantsInstances = {map}
		return workspace:Raycast(position, Vector3.new(0, -200, 0), rayParams) == nil
	end

	local function step()
		if not entitylib.isAlive then
			release()
			return
		end
		local root = bodyRoot()
		local velocity = root.AssemblyLinearVelocity
		if velocity.Y > -FallSpeed.Value or tick() < nextTry or outranked('autoClutch') or not voidBelow(root.Position) then
			if store.autoClutch and tick() > nextTry + 0.5 then
				release()
			end
			return
		end

		local lead = math.clamp(lplr:GetNetworkPing() + 0.05, 0.1, 0.4)
		local ahead = root.Position + velocity * Vector3.new(1, 0, 1) * lead
		local fall = math.min(-velocity.Y * lead + 0.5 * workspace.Gravity * lead * lead, 30)
		local goal = store.cell(ahead - Vector3.new(0, entitylib.character.HipHeight + 1.5 + fall, 0))

		local origin = realRoot().Position
		if store.split and (origin - root.Position).Magnitude > 4 then
			if outranked('autoClutch') then return end
			store.autoClutch = true
			sendRoot(root.Position)
			origin = root.Position
		end
		local path = route(goal, MaxBlocks.Value, origin)
		if not path then
			nextTry = tick() + 0.1
			return
		end
		local item = store.blockItem(#path)
		if not item then
			nextTry = tick() + 1
			return
		end
		store.placeCells(path, item)
		nextTry = tick() + 0.2
	end

	AutoClutch = vape.Categories.Blatant:CreateModule({
		Name = 'AutoClutch',
		Function = function(callback)
			if callback then
				AutoClutch:Clean(runService.Heartbeat:Connect(step))
			else
				release()
			end
		end,
		Tooltip = 'Places blocks under you when falling toward the void'
	})
	MaxBlocks = AutoClutch:CreateSlider({
		Name = 'Max blocks',
		Min = 1,
		Max = 8,
		Default = 6,
		Tooltip = 'Longest bridge it builds to reach you'
	})
	FallSpeed = AutoClutch:CreateSlider({
		Name = 'Fall speed',
		Min = 5,
		Max = 80,
		Default = 25,
		Suffix = 'studs/s',
		Tooltip = 'How fast you must be falling before it acts'
	})
end)


--@aether-file Blatant/BoxAura.lua
run(function()
	local BoxAura
	local Targets
	local Sort
	local Range
	local Prediction
	local Grounded
	local Notify
	local Suffocate
	local hop
	local tries = {}
	local SERVER = 20
	local SIDES = {Vector3.new(3, 0, 0), Vector3.new(-3, 0, 0), Vector3.new(0, 0, 3), Vector3.new(0, 0, -3)}
	local sorts = {
		Distance = function(a, b)
			return a.Magnitude < b.Magnitude
		end,
		['Lowest health'] = function(a, b)
			return a.Entity.Health < b.Entity.Health
		end,
		['Highest health'] = function(a, b)
			return a.Entity.Health > b.Entity.Health
		end,
		Cursor = function(a, b)
			local function off(ent)
				local pos, vis = gameCamera:WorldToViewportPoint(ent.RootPart.Position)
				return vis and (Vector2.new(pos.X, pos.Y) - gameCamera.ViewportSize / 2).Magnitude or math.huge
			end
			return off(a.Entity) < off(b.Entity)
		end
	}

	local function release()
		hop = nil
		if store.boxAura then
			store.boxAura = nil
		end
		mergeRoot('BoxAura')
	end

	local function standCells(ent)
		local root = ent.RootPart
		local position = root.Position
		if Prediction.Enabled then
			local lead = math.clamp(lplr:GetNetworkPing() * 1.5 + 0.05, 0.1, 0.5)
			local velocity = root.AssemblyLinearVelocity * Vector3.new(1, 0, 1)
			if velocity.Magnitude > 30 then
				velocity = velocity.Unit * 30
			end
			position += velocity * lead
		end
		local legs = store.cell(position - Vector3.new(0, 1.5, 0))
		return legs, legs + Vector3.new(0, 3, 0)
	end

	local function boxCells(legs, head)
		local cells, extras = {}, {}
		local floor = legs - Vector3.new(0, 3, 0)
		table.insert(cells, floor)
		for _, side in SIDES do
			table.insert(cells, legs + side)
		end
		for _, side in SIDES do
			table.insert(cells, head + side)
		end
		local support
		for _, side in SIDES do
			if store.filled(head + side + Vector3.new(0, 3, 0)) then
				support = head + side + Vector3.new(0, 3, 0)
				break
			end
		end
		table.insert(cells, support or (head + SIDES[1] + Vector3.new(0, 3, 0)))
		table.insert(cells, head + Vector3.new(0, 3, 0))
		for x = -1, 1 do
			for z = -1, 1 do
				if x ~= 0 or z ~= 0 then
					table.insert(extras, floor + Vector3.new(x * 3, 0, z * 3))
				end
			end
		end
		return cells, extras
	end

	local function boxed(legs, head)
		if not store.filled(head + Vector3.new(0, 3, 0)) then return false end
		for _, side in SIDES do
			if not (store.filled(legs + side) and store.filled(head + side)) then return false end
		end
		return true
	end

	local function pickTarget()
		local origin = bodyRoot().Position
		local list = {}
		for _, ent in entitylib.List do
			if ent.Targetable and ent.RootPart and ent.RootPart.Parent and (ent.Health or 100) > 0 and ((ent.Player and Targets.Players.Enabled) or (ent.NPC and Targets.NPCs.Enabled)) and not fallen(ent) then
				local mag = (ent.RootPart.Position - origin).Magnitude
				if mag <= Range.Value and (tries[ent] or 0) < tick() then
					local legs, head = standCells(ent)
					local closed = boxed(legs, head)
					local inside = closed and Suffocate.Enabled and not (store.filled(legs) and store.filled(head))
					if (not closed or inside) and (not Grounded.Enabled or store.blocks[legs - Vector3.new(0, 3, 0)]) then
						table.insert(list, {Entity = ent, Magnitude = mag, Legs = legs, Head = head, Inside = inside})
					end
				end
			end
		end
		if #list > 1 then
			table.sort(list, sorts[Sort.Value] or sorts.Distance)
		end
		return list[1]
	end

	local function step()
		if not entitylib.isAlive or outranked('boxAura') then
			release()
			return
		end
		local pick = pickTarget()
		if not pick then
			if hop and tick() - hop.Since > 0.6 then
				release()
			end
			return
		end

		local cells, extras = boxCells(pick.Legs, pick.Head)
		local usable = {}
		if pick.Inside then
			usable, extras = {pick.Legs, pick.Head}, nil
		else
			for _, cell in cells do
				if store.filled(cell) or store.cellFree(cell) then
					table.insert(usable, cell)
				end
			end
		end
		local order = store.orderCells(usable, extras)
		if #order == 0 then
			tries[pick.Entity] = tick() + 0.3
			return
		end
		local item, amount = store.blockItem(#order)
		if not item then
			if Notify.Enabled and (tries.warned or 0) < tick() then
				tries.warned = tick() + 10
				notif('BoxAura', string.format('You need %d blocks to box %s.', #order, pick.Entity.Player and pick.Entity.Player.Name or 'them'), 4, 'warning')
			end
			tries[pick.Entity] = tick() + 1
			return
		end

		local far = false
		local origin = realRoot().Position
		for _, cell in order do
			if (cell - origin).Magnitude > SERVER then
				far = true
				break
			end
		end
		if far or hop then
			if not splitRoot('BoxAura') then return end
			store.boxAura = true
			local spot = pick.Head + Vector3.new(0, 14, 0)
			if not hop or hop.Entity ~= pick.Entity then
				hop = {Entity = pick.Entity, Since = tick()}
			end
			sendRoot(spot)
			if tick() - hop.Since < 0.35 then return end
		end

		store.placeCells(order, item)
		tries[pick.Entity] = tick() + (pick.Inside and 1 or 0.25)
	end

	BoxAura = vape.Categories.Blatant:CreateModule({
		Name = 'BoxAura',
		Function = function(callback)
			if callback then
				BoxAura:Clean(entitylib.Events.LocalRemoved:Connect(function()
					hop = nil
					store.boxAura = nil
				end))
				repeat
					step()
					task.wait(0.05)
				until not BoxAura.Enabled
			else
				release()
				table.clear(tries)
			end
		end,
		Tooltip = 'Traps nearby enemies in a box of blocks'
	})
	Targets = BoxAura:CreateTargets({Players = true})
	Sort = BoxAura:CreateDropdown({
		Name = 'Target Mode',
		List = {'Distance', 'Lowest health', 'Highest health', 'Cursor'},
		Tooltip = 'Which enemy is boxed first'
	})
	Range = BoxAura:CreateSlider({
		Name = 'Range',
		Min = 1,
		Max = 200,
		Default = 18,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end,
		Tooltip = 'How far away a target can be'
	})
	Prediction = BoxAura:CreateToggle({
		Name = 'Prediction',
		Default = true,
		Tooltip = 'Builds where the enemy is heading'
	})
	Grounded = BoxAura:CreateToggle({
		Name = 'Only on blocks',
		Default = true,
		Tooltip = 'Only boxes enemies standing on a block'
	})
	Suffocate = BoxAura:CreateToggle({
		Name = 'Suffocate',
		Tooltip = 'Also fills the space the player is standing in'
	})
	Notify = BoxAura:CreateToggle({
		Name = 'Notify',
		Default = true,
		Tooltip = 'Tells you when you carry too few blocks'
	})
end)


--@aether-file Blatant/GodMode.lua
run(function()
	local GodMode
	local Range
	local Safe
	local Dodge
	local idleSince = 0
	local dodgeUntil = 0

	local function threats(origin)
		local list = {}
		for _, ent in entitylib.List do
			if ent.Targetable and ent.RootPart and ent.RootPart.Parent and ent.Health > 0 and not fallen(ent) then
				local distance = (ent.RootPart.Position - origin).Magnitude
				if distance <= Range.Value then
					table.insert(list, {Entity = ent, Distance = distance})
				end
			end
		end
		table.sort(list, function(a, b)
			return a.Distance < b.Distance
		end)
		return list
	end

	local function safeSpot(list)
		local goal = attachPosition(list[1].Entity, Safe.Value)
		for _ = 1, 4 do
			local lift = 0
			for _, threat in list do
				local position = threat.Entity.RootPart.Position
				local delta = goal - position
				if delta.Magnitude < Safe.Value - 0.25 then
					local flat = Vector3.new(delta.X, 0, delta.Z).Magnitude
					local need = math.sqrt(math.max(Safe.Value ^ 2 - flat ^ 2, 0))
					lift = math.max(lift, position.Y + need - goal.Y)
				end
			end
			if lift <= 0 then break end
			goal += Vector3.new(0, lift, 0)
		end
		return goal
	end

	local function release()
		if store.godMode then
			store.attached = nil
		end
		store.godMode = nil
		mergeRoot('GodMode')
	end

	local function projectile(shooter, kind, origin, direction, speed)
		if not (Dodge.Enabled and entitylib.isAlive) then return end
		if not (typeof(shooter) == 'Instance' and shooter:IsA('Player') and shooter ~= lplr) then return end
		if not (type(kind) == 'string' and typeof(origin) == 'Vector3' and typeof(direction) == 'Vector3' and type(speed) == 'number') then return end
		if shooter:GetAttribute('TeamId') ~= nil and shooter:GetAttribute('TeamId') == lplr:GetAttribute('TeamId') then return end
		local meta = skywars.ItemMeta[kind]
		local acceleration = meta and meta.Projectile and meta.Projectile.Acceleration or Vector3.new(0, skywars.Gravity, 0)
		local velocity = direction.Unit * speed
		local mine = realRoot().Position
		for step = 1, 50 do
			local t = step * 0.05
			if (origin + velocity * t + acceleration * (t * t / 2) - mine).Magnitude < 10 then
				dodgeUntil = math.max(dodgeUntil, tick() + t + 0.5)
				return
			end
		end
	end

	GodMode = vape.Categories.Blatant:CreateModule({
		Name = 'GodMode',
		Function = function(callback)
			if callback then
				for _, id in (remotes.projectileEvents or {}) do
					local event = skywars.Remotes[id]
					if event then
						GodMode:Clean(event:connect(projectile))
					end
				end
				GodMode:Clean(runService.Heartbeat:Connect(function()
					if not entitylib.isAlive or outranked('godMode') then
						release()
						return
					end
					local body = bodyRoot().Position
					local list = threats(body)
					local dodging = dodgeUntil > tick()
					if #list == 0 and not dodging then
						if store.godMode then
							store.attached = nil
						end
						store.godMode = nil
						if tick() - idleSince > 1 then
							mergeRoot('GodMode')
						end
						return
					end

					if not splitRoot('GodMode') then return end
					store.godMode = true
					store.attached = list[1] and list[1].Entity or nil
					idleSince = tick()
					local goal = #list > 0 and safeSpot(list) or body
					if dodging then
						goal += Vector3.new(0, 40, 0)
					end
					sendRoot(goal)
				end))
			else
				release()
			end
		end,
		Tooltip = 'Keeps your hitbox out of enemy reach'
	})
	Range = GodMode:CreateSlider({
		Name = 'Range',
		Min = 10,
		Max = 60,
		Default = 22,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end,
		Tooltip = 'How close an enemy must be before your hitbox lifts'
	})
	Safe = GodMode:CreateSlider({
		Name = 'Distance',
		Min = 14,
		Max = 25,
		Default = 15,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end,
		Tooltip = 'How far your hitbox stays from enemies'
	})
	Dodge = GodMode:CreateToggle({
		Name = 'Dodge projectiles',
		Default = true,
		Tooltip = 'Moves your hitbox out of the way of incoming shots'
	})
end)


--@aether-file Blatant/InfiniteAura.lua
run(function()
	local InfiniteAura
	local Range
	local Height
	local target
	local idleSince = 0
	local list = {}

	local function release()
		target = nil
		store.infiniteAura = nil
		mergeRoot('InfiniteAura')
	end

	local function candidates(origin)
		table.clear(list)
		for _, ent in entitylib.List do
			if ent.Targetable and ent.Player and ent.RootPart and ent.RootPart.Parent and ent.Health > 0 and not fallen(ent) and (ent.RootPart.Position - origin).Magnitude <= Range.Value then
				table.insert(list, ent)
			end
		end
		return list
	end

	local function choose()
		local best
		for _, ent in list do
			if not best or ent.Health < best.Health then
				best = ent
			end
		end
		return best
	end

	InfiniteAura = vape.Categories.Blatant:CreateModule({
		Name = 'InfiniteAura',
		Function = function(callback)
			if callback then
				InfiniteAura:Clean(runService.Heartbeat:Connect(function()
					local sword = store.tools.sword
					if not entitylib.isAlive or not sword or outranked('infiniteAura') then
						release()
						return
					end
					candidates(bodyRoot().Position)
					if #list == 0 then
						target = nil
						store.infiniteAura = nil
						if tick() - idleSince > 1 then
							mergeRoot('InfiniteAura')
						end
						return
					end

					if not splitRoot('InfiniteAura') then return end
					store.infiniteAura = true
					idleSince = tick()
					store.noShoot = tick() + 1

					if not (target and table.find(list, target)) then
						target = choose()
					end

					sendRoot(attachPosition(target, Height.Value))
					targetinfo.Targets[target] = tick() + 1
					local struck = false
					local origin = realRoot().Position
					for _, ent in list do
						if (ent == target or (ent.RootPart.Position - origin).Magnitude <= 17) and strikeReady(ent) then
							if not struck then
								struck = true
								equip(sword)
							end
							fireRemote('strike', ent.Player)
						end
					end
					if struck then
						equip(nil)
					end
				end))
			else
				release()
			end
		end,
		Tooltip = 'Hits every enemy in range, however far away'
	})
	Range = InfiniteAura:CreateSlider({
		Name = 'Range',
		Min = 20,
		Max = 1000,
		Default = 150,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	Height = InfiniteAura:CreateSlider({
		Name = 'Height',
		Min = 0,
		Max = 17,
		Default = 15,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end,
		Tooltip = 'How far above enemies your hitbox stays'
	})
end)


--@aether-file Blatant/InvMove.lua
run(function()
	local InvMove
	local old

	InvMove = vape.Categories.Blatant:CreateModule({
		Name = 'InvMove',
		Function = function(callback)
			if callback then
				old = skywars.FocusedController.enableFocus
				skywars.FocusedController.enableFocus = function(self, screen, ...)
					return old(self, true, ...)
				end
			elseif old then
				skywars.FocusedController.enableFocus = old
				old = nil
			end
		end,
		Tooltip = 'Lets you move while menus are open'
	})
end)


--@aether-file Blatant/Killaura.lua
run(function()
	local Killaura
	local Targets
	local AttackRange
	local AngleCheck
	local Max
	local Mouse
	local Limit
	local Swing
	local SwingOnly
	local BoxAttackColor
	local ParticleTexture
	local ParticleColor1
	local ParticleColor2
	local ParticleSize
	local Animation
	local AnimationMode
	local AnimationSpeed
	local AnimationTween
	local AnimTween
	local Attacking
	local Particles, Boxes = {}, {}
	local anims, armC0 = vape.Libraries.auraanims
	local AutoTool
	local AutoToolRange
	local swapAt = 0

	local function swapToSword()
		if tick() < swapAt or not entitylib.isAlive then return end
		swapAt = tick() + 0.1
		local best, slot = store.tools.sword, store.tools.swordSlot
		if not (best and slot) or slot > 7 or store.hand == best or store.autoWin then return end
		if Mouse.Enabled and not inputService:IsMouseButtonPressed(0) then return end
		if #entitylib.AllPosition({
			Origin = realRoot().Position,
			Range = AutoToolRange.Value,
			Wallcheck = Targets.Walls.Enabled or nil,
			Part = 'RootPart',
			Players = Targets.Players.Enabled,
			NPCs = Targets.NPCs.Enabled,
			Limit = 1
		}) == 0 then return end
		if skywars.HotbarController and pcall(skywars.HotbarController.setActiveSlot, skywars.HotbarController, slot) then
			swapAt = tick() + 0.3
		end
	end

	local function getAttackData()
		if Mouse.Enabled then
			if not inputService:IsMouseButtonPressed(0) then return false end
		end
		if SwingOnly.Enabled then
			local melee = skywars.MeleeController
			local data = melee and melee.characterAnimationData and melee.characterAnimationData[lplr.Character]
			if not (data and os.clock() - data.AnimationTime < 0.45) then return false end
		end

		return (not Limit.Enabled) and store.tools.sword or store.hand
	end

	Killaura = vape.Categories.Blatant:CreateModule({
		Name = 'Killaura',
		Function = function(callback)
			if callback then
				if Animation.Enabled then
					task.spawn(function()
						local started = false
						local asked = false
						repeat
							if not ViewmodelMotor and not asked and vape.Loaded then
								asked = true
								local viewmodel = vape.Legit and vape.Legit.Modules.Viewmodel
								if viewmodel and not viewmodel.Enabled then
									viewmodel:Toggle()
								end
							end
							if ViewmodelMotor then
								if Attacking then
									armC0 = CFrame.identity
									local first = not started
									started = true
									store.auraSwing = true

									if AnimationMode.Value == 'Random' then
										anims.Random = {{CFrame = CFrame.Angles(math.rad(math.random(1, 360)), math.rad(math.random(1, 360)), math.rad(math.random(1, 360))), Time = 0.12}}
									end

									for _, v in anims[AnimationMode.Value] do
										AnimTween = tweenService:Create(ViewmodelMotor, TweenInfo.new(first and (AnimationTween.Enabled and 0.001 or 0.1) or v.Time / AnimationSpeed.Value, Enum.EasingStyle.Linear), {
											C0 = armC0 * v.CFrame
										})
										AnimTween:Play()
										AnimTween.Completed:Wait()
										first = false
										if (not Killaura.Enabled) or (not Attacking) then break end
									end
								elseif started then
									started = false
									store.auraSwing = nil
									AnimTween = tweenService:Create(ViewmodelMotor, TweenInfo.new(AnimationTween.Enabled and 0.001 or 0.3, Enum.EasingStyle.Exponential), {
										C0 = armC0
									})
									AnimTween:Play()
								end
							end

							if not started then
								task.wait(1 / 60)
							end
						until (not Killaura.Enabled) or (not Animation.Enabled)
						store.auraSwing = nil
					end)
				end

				repeat
					local attacked = {}
					if AutoTool.Enabled then
						swapToSword()
					end
					local tool = getAttackData()
					if tool and tool.Melee and entitylib.isAlive then
						local plrs = entitylib.AllPosition({
							Origin = realRoot().Position,
							Range = AttackRange.Value,
							Wallcheck = Targets.Walls.Enabled or nil,
							Part = 'RootPart',
							Players = Targets.Players.Enabled,
							NPCs = Targets.NPCs.Enabled,
							Limit = Max.Value
						})
						local struck = false
						local swung = false
						local held = store.attached
						if held and held.Targetable and held.RootPart and held.RootPart.Parent and not table.find(plrs, held) then
							table.insert(plrs, 1, held)
						end

						if #plrs > 0 then
							local localfacing = entitylib.character.RootPart.CFrame.LookVector * Vector3.new(1, 0, 1)
							store.noShoot = tick() + 1

							for _, v in plrs do
								local delta = (v.RootPart.Position - entitylib.character.RootPart.Position)
								local angle = math.acos(localfacing:Dot((delta * Vector3.new(1, 0, 1)).Unit))
								if angle > (math.rad(AngleCheck.Value) / 2) then continue end
								table.insert(attacked, v)
								targetinfo.Targets[v] = tick() + 1
								if #attacked == 1 and targetinfo.Focus then
									targetinfo.Focus[v] = tick() + 1
								end

								if strikeReady(v) then
									if not struck then
										struck = true
										equip(tool)
									end

									if not swung and not Swing.Enabled and not SwingOnly.Enabled then
										swung = true
										skywars.MeleeController:playAnimation(lplr.Character, tool)
									end

									if v.Player then
										fireRemote('strike', v.Player)
									else
										fireRemote('strikeEntity', v.Character)
									end
								end
							end
						end

						if struck and not store.autoWin then
							equip(nil)
						end
					end

					Attacking = #attacked > 0
					if Attacking and vape.ThreadFix then
						setthreadidentity(8)
					end

					for i, v in Boxes do
						local adornee = attacked[i] and attacked[i].RootPart or nil
						if v.Adornee ~= adornee then
							v.Adornee = adornee
						end
						if adornee then
							local boxColour = Color3.fromHSV(BoxAttackColor.Hue, BoxAttackColor.Sat, BoxAttackColor.Value)
							if v.Color3 ~= boxColour then
								v.Color3 = boxColour
							end
							if v.Transparency ~= 1 - BoxAttackColor.Opacity then
								v.Transparency = 1 - BoxAttackColor.Opacity
							end
						end
					end

					for i, v in Particles do
						if attacked[i] then
							v.Position = attacked[i].RootPart.Position
							if v.Parent ~= gameCamera then
								v.Parent = gameCamera
							end
						elseif v.Parent then
							v.Position = Vector3.new(9e9, 9e9, 9e9)
							v.Parent = nil
						end
					end

					runService.Heartbeat:Wait()
				until not Killaura.Enabled
			else
				Attacking = false
				for _, v in Boxes do
					v.Adornee = nil
				end
				for _, v in Particles do
					v.Parent = nil
				end
				if armC0 and ViewmodelMotor then
					AnimTween = tweenService:Create(ViewmodelMotor, TweenInfo.new(AnimationTween.Enabled and 0.001 or 0.3, Enum.EasingStyle.Exponential), {
						C0 = armC0
					})
					AnimTween:Play()
				end
			end
		end,
		Tooltip = 'Attacks players around you without aiming'
	})
	Targets = Killaura:CreateTargets({Players = true})
	AttackRange = Killaura:CreateSlider({
		Name = 'Attack range',
		Min = 1,
		Max = 18,
		Default = 18,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	AutoTool = Killaura:CreateGroup({
		Name = 'Auto tool',
		Tooltip = 'Switches to your best sword when an enemy comes close'
	})
	AutoToolRange = AutoTool:CreateSlider({
		Name = 'Auto tool range',
		Min = 1,
		Max = 30,
		Default = 18,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end,
		Tooltip = 'How close an enemy must be before your sword is taken out'
	})
	AngleCheck = Killaura:CreateSlider({
		Name = 'Max angle',
		Min = 1,
		Max = 360,
		Default = 360
	})
	Max = Killaura:CreateSlider({
		Name = 'Max targets',
		Min = 1,
		Max = 10,
		Default = 10
	})
	Mouse = Killaura:CreateToggle({Name = 'Require mouse down'})
	Swing = Killaura:CreateToggle({Name = 'No Swing'})
	SwingOnly = Killaura:CreateToggle({
		Name = 'Swing only',
		Tooltip = 'Only attacks while swinging manually'
	})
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
		end
	})
	BoxAttackColor = ShowTargetGroup:CreateColorSlider({
		Name = 'Attack Color',
		Darker = true,
		DefaultOpacity = 0.5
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
						ColorSequenceKeypoint.new(0, Color3.fromHSV(ParticleColor1.Hue, ParticleColor1.Sat, ParticleColor1.Value)),
						ColorSequenceKeypoint.new(1, Color3.fromHSV(ParticleColor2.Hue, ParticleColor2.Sat, ParticleColor2.Value))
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
		end
	})
	ParticleTexture = TargetParticlesGroup:CreateTextBox({
		Name = 'Texture',
		Default = 'rbxassetid://14736249347',
		Function = function()
			for _, v in Particles do
				v.ParticleEmitter.Texture = ParticleTexture.Value
			end
		end,
		Darker = true
	})
	ParticleColor1 = TargetParticlesGroup:CreateColorSlider({
		Name = 'Color Begin',
		Function = function(hue, sat, val)
			for _, v in Particles do
				v.ParticleEmitter.Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, Color3.fromHSV(hue, sat, val)),
					ColorSequenceKeypoint.new(1, Color3.fromHSV(ParticleColor2.Hue, ParticleColor2.Sat, ParticleColor2.Value))
				})
			end
		end,
		Darker = true
	})
	ParticleColor2 = TargetParticlesGroup:CreateColorSlider({
		Name = 'Color End',
		Function = function(hue, sat, val)
			for _, v in Particles do
				v.ParticleEmitter.Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, Color3.fromHSV(ParticleColor1.Hue, ParticleColor1.Sat, ParticleColor1.Value)),
					ColorSequenceKeypoint.new(1, Color3.fromHSV(hue, sat, val))
				})
			end
		end,
		Darker = true
	})
	ParticleSize = TargetParticlesGroup:CreateSlider({
		Name = 'Size',
		Min = 0,
		Max = 1,
		Default = 0.14,
		Decimal = 100,
		Function = function(val)
			for _, v in Particles do
				v.ParticleEmitter.Size = NumberSequence.new(val)
			end
		end,
		Darker = true
	})
	Animation = Killaura:CreateGroup({
		Name = 'Custom Animation',
		Function = function(callback)
			if Killaura.Enabled then
				Killaura:Toggle()
				Killaura:Toggle()
			end
		end,
		Tooltip = 'Animates your first person arms while attacking'
	})
	local animnames = {}
	for i in anims do
		table.insert(animnames, i)
	end
	AnimationMode = Animation:CreateDropdown({
		Name = 'Animation Mode',
		List = animnames,
		Darker = true
	})
	AnimationSpeed = Animation:CreateSlider({
		Name = 'Animation Speed',
		Min = 0,
		Max = 2,
		Default = 1,
		Decimal = 10,
		Darker = true
	})
	AnimationTween = Animation:CreateToggle({
		Name = 'No Tween',
		Darker = true
	})
	Limit = Killaura:CreateToggle({
		Name = 'Limit to items',
		Tooltip = 'Only works while holding the item it uses'
	})
end)


--@aether-file Blatant/NoFall.lua
run(function()
	local NoFall
	local rayCheck = RaycastParams.new()

	NoFall = vape.Categories.Blatant:CreateModule({
		Name = 'NoFall',
		Function = function(callback)
			if callback then
				repeat
					local waitdelay = 0
					if entitylib.isAlive then
						local hum = entitylib.character.Humanoid
						if (entitylib.character.GroundPosition.Y - bodyRoot().Position.Y) > 10 then
							rayCheck.FilterDescendantsInstances = {lplr.Character, gameCamera}
							local ray = workspace:Raycast(bodyRoot().Position, Vector3.new(0, -(entitylib.character.HipHeight + 10), 0), rayCheck)
							if not ray then
								hum:ChangeState(Enum.HumanoidStateType.Ragdoll)
								task.wait(0.1)
								hum:ChangeState(Enum.HumanoidStateType.Running)
								waitdelay = 0.05
							end
						end
					end
					task.wait(waitdelay)
				until not NoFall.Enabled
			end
		end,
		Tooltip = 'Prevents fall damage'
	})
end)


--@aether-file Blatant/NoSlowdown.lua
run(function()
	local old, oldcheck

	vape.Categories.Blatant:CreateModule({
		Name = 'NoSlowdown',
		Function = function(callback)
			if callback then
				old = skywars.HumanoidController.addSpeedModifier
				oldcheck = skywars.SprintingController.setCanSprint

				skywars.HumanoidController.addSpeedModifier = function(self, index, speed)
					speed = math.max(speed, 1)
					return old(self, index, speed)
				end

				skywars.SprintingController.setCanSprint = function(self, canSprint)
					return oldcheck(self, true)
				end

				for i, v in skywars.HumanoidController.speedModifiers do
					if v < 1 then
						skywars.HumanoidController:removeSpeedModifier(i)
					end
				end

				skywars.SprintingController:setCanSprint(true)
				skywars.SprintingController:enableSprinting()
			elseif old then
				skywars.HumanoidController.addSpeedModifier = old
				skywars.SprintingController.setCanSprint = oldcheck
				old = nil
				oldcheck = nil
			end
		end,
		Tooltip = 'Stops items and weapons slowing you down'
	})
end)


--@aether-file Blatant/PlayerAttach.lua
run(function()
	local PlayerAttach
	local Targets
	local Range
	local Height
	local lastGround
	local attached = false
	local rayCheck = RaycastParams.new()
	rayCheck.FilterType = Enum.RaycastFilterType.Exclude
	local blockCheck = RaycastParams.new()
	blockCheck.FilterType = Enum.RaycastFilterType.Include

	local blockFilter
	local function onBlock(position, distance)
		local container = workspace:FindFirstChild('BlockContainer')
		if not container then return nil end
		if blockFilter ~= container then
			blockFilter = container
			blockCheck.FilterDescendantsInstances = {container}
		end
		return workspace:Raycast(position, Vector3.new(0, -distance, 0), blockCheck)
	end

	local function release()
		if not attached then return end
		attached = false
		store.playerAttach = nil
		store.attached = nil
		if not entitylib.isAlive or store.split or outranked('playerAttach') then return end
		local hit = onBlock(realRoot().Position, 80)
		local position = hit and hit.Position + Vector3.new(0, entitylib.character.HipHeight + 0.2, 0) or lastGround
		if position then
			sendRoot(position)
		end
	end

	PlayerAttach = vape.Categories.Blatant:CreateModule({
		Name = 'PlayerAttach',
		Tooltip = 'Sticks you to the nearest target',
		Function = function(call)
			if call then
				PlayerAttach:Clean(entitylib.Events.LocalRemoved:Connect(function()
					attached = false
					store.playerAttach = nil
					lastGround = nil
				end))
				local plr, nextScan = nil, 0
				local function sortHealth(a, b)
					return a.Entity.Health < b.Entity.Health
				end
				repeat
					if entitylib.isAlive and not outranked('playerAttach') then
						local root = bodyRoot()
						if not attached and entitylib.character.Humanoid.FloorMaterial ~= Enum.Material.Air and onBlock(root.Position, entitylib.character.HipHeight + 3) then
							lastGround = root.Position
						end
						if tick() >= nextScan then
							nextScan = tick() + 0.1
							plr = entitylib.AllPosition({
								Range = attached and Range.Value + Height.Value or Range.Value,
								Wallcheck = Targets.Walls.Enabled or nil,
								Part = 'RootPart',
								Players = Targets.Players.Enabled,
								Priority = Targets.Priority and Targets.Priority.Value,
								NPCs = Targets.NPCs.Enabled,
								Limit = 1,
								Sort = sortHealth
							})[1]
						end
						if plr and plr.RootPart and plr.RootPart.Parent and isnetworkowner(realRoot()) then
							attached = true
							store.playerAttach = true
							store.attached = plr
							if Height.Value > 0 then
								sendRoot(attachPosition(plr, Height.Value))
							else
								rayCheck.FilterDescendantsInstances = {plr.RootPart.Parent, lplr.Character}
								sendRoot(attachPosition(plr, 0) + (not workspace:Raycast(plr.RootPart.Position, plr.RootPart.CFrame.LookVector, rayCheck) and (plr.RootPart.CFrame.LookVector * 1.4) or Vector3.zero))
							end
						else
							release()
						end
					else
						plr = nil
						if attached then
							store.attached = nil
						end
						attached = false
						store.playerAttach = nil
					end
					task.wait()
				until not PlayerAttach.Enabled
			else
				release()
			end
		end
	})

	Targets = PlayerAttach:CreateTargets({
		Players = true,
		NPCs = true
	})

	Range = PlayerAttach:CreateSlider({
		Name = 'Range',
		Min = 1,
		Max = 100,
		Default = 23,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})

	Height = PlayerAttach:CreateSlider({
		Name = 'Height',
		Min = 0,
		Max = 17,
		Default = 0,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end,
		Tooltip = 'How far above the target you stay'
	})
end)


--@aether-file Blatant/ProjectileAimbot.lua
run(function()
	local ProjectileAimbot
	local TargetPart
	local FOV
	local old, oldMobile
	local rayCheck = RaycastParams.new()
	rayCheck.FilterType = Enum.RaycastFilterType.Exclude

	local function aimFunction(original, ...)
		if store.hand and store.hand.Ranged and entitylib.isAlive then
			local plr = entitylib.EntityMouse({
				Range = FOV.Value,
				Part = 'RootPart',
				Players = true
			})

			if plr then
				local projectile = skywars.ItemMeta[store.hand.Ranged.ProjectileType]
				projectile = projectile and projectile.Projectile or {}
				rayCheck.FilterDescendantsInstances = {plr.Character, gameCamera}
				rayCheck.CollisionGroup = plr[TargetPart.Value].CollisionGroup
				local offsetpos = realRoot().CFrame * skywars.FireOrigin
				local calc = prediction.SolveTrajectory(offsetpos.Position, projectile.Velocity or 200, math.abs(projectile.Acceleration and projectile.Acceleration.Y or skywars.Gravity), plr[TargetPart.Value].Position, plr[TargetPart.Value].Velocity, workspace.Gravity, plr.HipHeight, nil, rayCheck)

				if calc then
					targetinfo.Targets[plr] = tick() + 1
					return CFrame.new(offsetpos.Position, calc).LookVector
				end
			end
		end

		return original(...)
	end

	ProjectileAimbot = vape.Categories.Blatant:CreateModule({
		Name = 'ProjectileAimbot',
		Function = function(callback)
			if callback then
				if not hookfunction then
					notif('ProjectileAimbot', 'Your executor has no hookfunction.', 8, 'warning')
					return
				end
				old = hookfunction(skywars.CameraUtil.getCursorDirection, function(...)
					return aimFunction(old, ...)
				end)

				oldMobile = hookfunction(skywars.CameraUtil.getDirection, function(...)
					return aimFunction(oldMobile, ...)
				end)
			elseif old then
				hookfunction(skywars.CameraUtil.getCursorDirection, old)
				hookfunction(skywars.CameraUtil.getDirection, oldMobile)
				old = nil
				oldMobile = nil
			end
		end,
		Tooltip = 'Silently aims your shots at enemies'
	})
	TargetPart = ProjectileAimbot:CreateDropdown({
		Name = 'Part',
		List = {'RootPart', 'Head'}
	})
	FOV = ProjectileAimbot:CreateSlider({
		Name = 'FOV',
		Min = 1,
		Max = 1000,
		Default = 1000
	})
end)


--@aether-file Blatant/ProjectileAura.lua
run(function()
	local ProjectileAura
	local Targets
	local Range
	local List
	local Delay
	local rayCheck = RaycastParams.new()
	rayCheck.FilterType = Enum.RaycastFilterType.Exclude
	local FireDelays = {}

	local function getProjectiles()
		local items = {}
		for _, item in store.inventory do
			item = skywars.ItemMeta[item.Type]
			local ranged = item and item.Ranged
			if ranged and table.find(List.ListEnabled, ranged.ProjectileType) and (ranged.RequiresAmmo == false or getItem(ranged.ProjectileType)) then
				table.insert(items, item)
			end
		end
		return items
	end

	ProjectileAura = vape.Categories.Blatant:CreateModule({
		Name = 'ProjectileAura',
		Function = function(callback)
			if callback then
				repeat
					local projectiles = entitylib.isAlive and getProjectiles()
					local ent = projectiles and #projectiles > 0 and entitylib.EntityPosition({
						Origin = realRoot().Position,
						Part = 'RootPart',
						Range = Range.Value,
						Players = Targets.Players.Enabled,
						NPCs = Targets.NPCs.Enabled,
						Wallcheck = Targets.Walls.Enabled
					})

					if ent then
						local offsetpos = realRoot().CFrame * skywars.FireOrigin
						for _, item in projectiles do
							if (FireDelays[item] or 0) < tick() then
								local projectile = skywars.ItemMeta[item.Ranged.ProjectileType]
								projectile = projectile and projectile.Projectile or {}
								rayCheck.FilterDescendantsInstances = {ent.Character, gameCamera}
								rayCheck.CollisionGroup = ent.RootPart.CollisionGroup
								local calc = prediction.SolveTrajectory(offsetpos.Position, projectile.Velocity or 200, math.abs(projectile.Acceleration and projectile.Acceleration.Y or skywars.Gravity), ent.RootPart.Position, ent.RootPart.Velocity, workspace.Gravity, ent.HipHeight, nil, rayCheck)

								if calc then
									targetinfo.Targets[ent] = tick() + 1
									FireDelays[item] = tick() + math.max(item.Ranged.Cooldown or 0, Delay.Value)
									equip(item)
									fireRemote('chargeBow', CFrame.new(offsetpos.Position, calc).LookVector, 1)
									equip(nil)
									break
								end
							end
						end
					end

					task.wait(0.03)
				until not ProjectileAura.Enabled
			end
		end,
		Tooltip = 'Shoots enemies around you'
	})
	Targets = ProjectileAura:CreateTargets({
		Players = true,
		Walls = true
	})
	List = ProjectileAura:CreateTextList({
		Name = 'Projectiles',
		Default = {'Arrow', 'Snowball', 'Capybara'}
	})
	Delay = ProjectileAura:CreateSlider({
		Name = 'Fire delay',
		Min = 0.05,
		Max = 1,
		Default = 0.25,
		Decimal = 100,
		Suffix = 's',
		Tooltip = 'Time between shots'
	})
	Range = ProjectileAura:CreateSlider({
		Name = 'Range',
		Min = 1,
		Max = 50,
		Default = 50,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
end)


--@aether-file Blatant/SpawnTrap.lua
run(function()
	local SpawnTrap
	local Range
	local Width
	local Notify
	local funnels = {}
	local active
	local REACH = 18
	local RETRY = 3
	local CHECK = 5
	local SIDES = {Vector3.new(3, 0, 0), Vector3.new(-3, 0, 0), Vector3.new(0, 0, 3), Vector3.new(0, 0, -3)}
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Include

	local function release()
		if active then
			active.Arrived, active.Spot = nil, nil
		end
		active = nil
		store.spawnTrap = nil
		mergeRoot('SpawnTrap')
	end

	local function ring(cells, centre, radius)
		if radius == 0 then
			table.insert(cells, centre)
			return
		end
		for x = -radius, radius do
			for z = -radius, radius do
				if math.max(math.abs(x), math.abs(z)) == radius then
					table.insert(cells, centre + Vector3.new(x * 3, 0, z * 3))
				end
			end
		end
	end

	local function funnelCells(spawn, floor, width)
		local cells = {}
		local column = Vector3.new(spawn.X, 0, spawn.Z)
		local top = spawn.Y + 6
		local mouth = spawn.Y - 3 * width
		for y = floor.Y + 3, spawn.Y + 3, 3 do
			local centre = column + Vector3.new(0, y, 0)
			if width > 0 and y >= mouth then
				ring(cells, centre, math.min(math.round((y - mouth) / 3), width) + 1)
			else
				for _, side in SIDES do
					table.insert(cells, centre + side)
				end
			end
		end
		local roof = column + Vector3.new(0, top, 0)
		for radius = 0, width do
			ring(cells, roof, radius)
		end
		table.insert(cells, roof + Vector3.new((width + 1) * 3, 0, 0))
		return cells, top
	end

	local function spawnFor(team, eggs, spawns)
		local egg
		for _, v in eggs do
			if v:GetAttribute('TeamId') == team and v.PrimaryPart then
				egg = v
				break
			end
		end
		if not (egg and (egg:GetAttribute('Health') or 0) > 0) then return nil end
		local best, bestDist
		for _, spawn in spawns:GetChildren() do
			if spawn:IsA('BasePart') then
				local dist = (spawn.Position - egg.PrimaryPart.Position).Magnitude
				if not bestDist or dist < bestDist then
					best, bestDist = spawn, dist
				end
			end
		end
		return best
	end

	local function build(spawnPart, map)
		local spawn = store.cell(spawnPart.Position)
		rayParams.FilterDescendantsInstances = {map}
		local hit = workspace:Raycast(spawnPart.Position, Vector3.new(0, -150, 0), rayParams)
		if not hit then return nil end
		local floor = store.cell(hit.Position - Vector3.new(0, 1.5, 0))
		local cells, top = funnelCells(spawn, floor, Width.Value)
		return {Part = spawnPart, Cells = cells, Top = top, Column = Vector3.new(spawn.X, 0, spawn.Z), Width = Width.Value, Next = 0}
	end

	local function missing(funnel)
		local list = {}
		for _, cell in funnel.Cells do
			if not store.filled(cell) and store.cellFree(cell) then
				table.insert(list, cell)
			end
		end
		return list
	end

	local function holdBeside(funnel, cell)
		local spot = funnel.Column + Vector3.new(0, math.min(cell.Y + 6, funnel.Top - 3), 0)
		if (realRoot().Position - spot).Magnitude <= 2 and funnel.Spot == spot then
			sendRoot(spot)
			return spot, tick() - (funnel.Arrived or tick()) > 0.35
		end
		if not splitRoot('SpawnTrap') then return nil end
		store.spawnTrap = true
		funnel.Spot, funnel.Arrived = spot, tick()
		sendRoot(spot)
		return spot, false
	end

	local function step(eggs)
		if not entitylib.isAlive or outranked('spawnTrap') then
			if active or store.spawnTrap then release() end
			return
		end
		local container = workspace:FindFirstChild('BlockContainer')
		local map = container and container:FindFirstChild('Map')
		local spawns = map and map:FindFirstChild('SpawnLocations')
		if not spawns then return end

		if not active then
			local mine = lplr:GetAttribute('TeamId')
			local origin = bodyRoot().Position
			local wanted = {}
			for _, plr in playersService:GetPlayers() do
				local team = plr:GetAttribute('TeamId')
				if plr ~= lplr and team and team ~= mine then
					wanted[team] = true
				end
			end
			local best, bestDist
			for team in wanted do
				local part = spawnFor(team, eggs, spawns)
				local dist = part and (part.Position - origin).Magnitude
				if dist and dist <= Range.Value then
					local funnel = funnels[part]
					if not funnel or funnel.Width ~= Width.Value then
						funnel = build(part, map)
						funnels[part] = funnel
					end
					if funnel and tick() >= funnel.Next and (not bestDist or dist < bestDist) then
						best, bestDist = funnel, dist
					end
				end
			end
			if not best then return end
			active = best
		end

		local funnel = active
		local open = missing(funnel)
		if #open == 0 then
			if not funnel.Done and Notify.Enabled then
				notif('SpawnTrap', 'Funnel over a spawn is up.', 3)
			end
			funnel.Done, funnel.Next = true, tick() + CHECK
			release()
			return
		end
		local order = store.orderCells(open)
		if #order == 0 then
			funnel.Next = tick() + RETRY
			release()
			return
		end
		local item, amount = store.blockItem(1)
		if not item then
			if Notify.Enabled and not funnel.Warned then
				notif('SpawnTrap', 'You carry no blocks to build a funnel.', 4, 'warning')
			end
			funnel.Warned, funnel.Next = true, tick() + RETRY
			release()
			return
		end

		local origin = realRoot().Position
		local first = order[1]
		local reach = not store.spawnTrap and (first - origin).Magnitude <= REACH
		if not reach then
			local spot, ready = holdBeside(funnel, first)
			if not (spot and ready) then return end
			origin = spot
		end
		local batch = {}
		for _, cell in order do
			if #batch >= amount then break end
			if (cell - origin).Magnitude <= REACH then
				table.insert(batch, cell)
			end
		end
		store.placeCells(batch, item)
		funnel.Done = false
	end

	SpawnTrap = vape.Categories.Blatant:CreateModule({
		Name = 'SpawnTrap',
		Function = function(callback)
			if callback then
				local eggs = collection('egg', SpawnTrap)
				SpawnTrap:Clean(entitylib.Events.LocalRemoved:Connect(function()
					active = nil
					store.spawnTrap = nil
				end))
				repeat
					step(eggs)
					task.wait(active and 0.05 or 0.25)
				until not SpawnTrap.Enabled
			else
				release()
				table.clear(funnels)
			end
		end,
		Tooltip = 'Traps enemy spawns so players respawn inside a funnel'
	})
	Range = SpawnTrap:CreateSlider({
		Name = 'Range',
		Min = 20,
		Max = 1000,
		Default = 1000,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end,
		Tooltip = 'How far away a spawn can be'
	})
	Width = SpawnTrap:CreateSlider({
		Name = 'Mouth width',
		Min = 0,
		Max = 2,
		Default = 1,
		Tooltip = 'How wide the top of the trap is'
	})
	Notify = SpawnTrap:CreateToggle({
		Name = 'Notify',
		Default = true
	})
end)


--@aether-file Blatant/VoidPush.lua
run(function()
	local VoidPush
	local Range
	local Edge
	local Height
	local target
	local edges = setmetatable({}, {__mode = 'k'})
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Include
	local DIRECTIONS = {}
	for i = 0, 7 do
		local angle = i * math.pi / 4
		table.insert(DIRECTIONS, Vector3.new(math.cos(angle), 0, math.sin(angle)))
	end

	local function release()
		target = nil
		store.voidPush = nil
		mergeRoot('VoidPush')
	end

	local function voidDirection(ent)
		local cached = edges[ent]
		if cached and cached.At > tick() then return cached.Direction end
		local map = workspace:FindFirstChild('BlockContainer')
		local best, bestDist
		if map then
			rayParams.FilterDescendantsInstances = {map}
			local origin = ent.RootPart.Position
			for _, direction in DIRECTIONS do
				for dist = 3, Edge.Value, 3 do
					local point = origin + direction * dist
					if not workspace:Raycast(point, Vector3.new(0, -150, 0), rayParams) then
						if not bestDist or dist < bestDist then
							best, bestDist = direction, dist
						end
						break
					end
				end
			end
		end
		edges[ent] = {Direction = best, At = tick() + 0.2}
		return best
	end

	local function candidates(origin)
		local list = {}
		for _, ent in entitylib.List do
			if ent.Targetable and ent.Player and ent.RootPart and ent.RootPart.Parent and ent.Health > 0 and not fallen(ent) and (ent.RootPart.Position - origin).Magnitude <= Range.Value then
				local direction = voidDirection(ent)
				if direction then
					table.insert(list, {Entity = ent, Direction = direction})
				end
			end
		end
		return list
	end

	VoidPush = vape.Categories.Blatant:CreateModule({
		Name = 'VoidPush',
		Function = function(callback)
			if callback then
				VoidPush:Clean(runService.Heartbeat:Connect(function()
					local sword = store.tools.sword
					if not entitylib.isAlive or not sword or outranked('voidPush') then
						release()
						return
					end
					local list = candidates(bodyRoot().Position)
					if #list == 0 then
						if target then release() end
						return
					end
					local pick
					for _, v in list do
						if target and v.Entity == target then
							pick = v
							break
						end
					end
					if not pick then
						for _, v in list do
							if not pick or v.Entity.Health < pick.Entity.Health then
								pick = v
							end
						end
					end
					if not splitRoot('VoidPush') then return end
					store.voidPush = true
					target = pick.Entity
					store.noShoot = tick() + 1

					local side = math.sqrt(math.max(16.5 ^ 2 - Height.Value ^ 2, 1))
					local base = attachPosition(target, 0)
					sendRoot(base - pick.Direction * math.min(side, 8) + Vector3.new(0, Height.Value, 0))
					targetinfo.Targets[target] = tick() + 1
					if strikeReady(target) then
						equip(sword)
						fireRemote('strike', target.Player)
						equip(nil)
					end
				end))
			else
				release()
			end
		end,
		Tooltip = 'Knocks enemies near an edge into the void'
	})
	Range = VoidPush:CreateSlider({
		Name = 'Range',
		Min = 18,
		Max = 1000,
		Default = 150,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	Edge = VoidPush:CreateSlider({
		Name = 'Edge distance',
		Min = 3,
		Max = 30,
		Default = 12,
		Suffix = 'studs',
		Tooltip = 'Only enemies this close to a drop into the void are pushed'
	})
	Height = VoidPush:CreateSlider({
		Name = 'Height',
		Min = 0,
		Max = 15,
		Default = 12,
		Suffix = 'studs',
		Tooltip = 'How far above enemies your hitbox stays'
	})
end)


--@aether-file Combat/AutoClicker.lua
run(function()
	local AutoClicker
	local CPS
	local Blocks
	local BlocksCPS = {Object = {}}
	local Thread
	local click = {UserInputType = Enum.UserInputType.MouseButton1, KeyCode = Enum.KeyCode.Unknown}

	local function AutoClick()
		if Thread then
			task.cancel(Thread)
		end
		Thread = task.delay(1 / 8, function()
			repeat
				local held = store.hand
				if held then
					if held.Rewrite and Blocks.Enabled then
						local block = blockMeta(held)
						local ray = block and skywars.BlockRaycastController:executeRaycast(inputService:GetMouseLocation(), 1, 0, block)
						if ray and ray.BlockPosition then
							skywars.BlockController:placeBlock(ray.BlockPosition, held.Name, block, ray.Rotation)
						end
					elseif held.Melee then
						skywars.MeleeController:strike(click)
					end
				end

				task.wait(1 / (held and held.Rewrite and BlocksCPS or CPS).GetRandomValue())
			until not AutoClicker.Enabled
		end)
	end

	AutoClicker = vape.Categories.Combat:CreateModule({
		Name = 'AutoClicker',
		Function = function(callback)
			if callback then
				AutoClicker:Clean(inputService.InputBegan:Connect(function(input, gameProcessed)
					if not gameProcessed and input.UserInputType == Enum.UserInputType.MouseButton1 then
						AutoClick()
					end
				end))

				AutoClicker:Clean(inputService.InputEnded:Connect(function(input)
					if input.UserInputType == Enum.UserInputType.MouseButton1 and Thread then
						task.cancel(Thread)
						Thread = nil
					end
				end))
			elseif Thread then
				task.cancel(Thread)
				Thread = nil
			end
		end,
		Tooltip = 'Clicks for you while you hold the attack button'
	})
	CPS = AutoClicker:CreateTwoSlider({
		Name = 'CPS',
		Min = 1,
		Max = 9,
		DefaultMin = 9,
		DefaultMax = 9
	})
	Blocks = AutoClicker:CreateGroup({
		Name = 'Place Blocks',
		Default = true,
	})
	BlocksCPS = Blocks:CreateTwoSlider({
		Name = 'Block CPS',
		Min = 1,
		Max = 20,
		DefaultMin = 9,
		DefaultMax = 9,
		Darker = true
	})
end)


--@aether-file Combat/Reach.lua
run(function()
	local Reach
	local Attack
	local AttackRange
	local Place
	local PlaceRange
	local Break
	local BreakRange
	local strikeHook, oldStrike
	local rayHook, oldRay
	local placeHook, oldPlace
	local hitHook, oldHit
	local patches = {}
	local hop
	local idleSince = 0

	local LEGIT = {Attack = 13.5, Place = 18, Break = 18}
	local SERVER = {Attack = 17, Place = 20, Break = 20}
	local hitBlocks = skywars.MeleeConstants.MAXIMUM_HIT_RANGE_BLOCKS

	local function setRay(name, func, length)
		local patch = patches[name]
		if not patch then
			local ok, constants = pcall(debug.getconstants, func)
			if not ok or type(constants) ~= 'table' then return end
			for index, value in constants do
				if value == 35 then
					patch = {Function = func, Index = index}
					patches[name] = patch
					break
				end
			end
		end
		if patch then
			pcall(debug.setconstant, patch.Function, patch.Index, length)
		end
	end

	local function applyAttack()
		local on = Reach.Enabled and Attack.Enabled
		skywars.MeleeConstants.MAXIMUM_HIT_RANGE_BLOCKS = on and AttackRange.Value / 3 or hitBlocks
		setRay('Attack', skywars.MeleeController.strikeDesktop, on and math.max(35, AttackRange.Value + 60) or 35)
	end

	local function applyBlocks()
		if not oldRay then return end
		local range = 0
		if Reach.Enabled then
			range = math.max(Place.Enabled and PlaceRange.Value or 0, Break.Enabled and BreakRange.Value or 0)
		end
		setRay('Blocks', oldRay, math.max(35, range + 60))
	end

	local function startHop(goal, seconds, target)
		local same = hop and hop.Target == target and target ~= nil
		hop = {
			Goal = goal,
			Until = tick() + seconds,
			Since = same and hop.Since or tick(),
			Target = target,
			Hit = target and target.LastHit or nil
		}
	end

	local function nearBlock(position)
		return position + Vector3.new(0, 9, 0)
	end

	local function stopHop()
		hop = nil
		if store.reach then
			store.reach = nil
			equip(nil)
		end
	end

	Reach = vape.Categories.Combat:CreateModule({
		Name = 'Reach',
		ExtraText = function()
			return tostring(AttackRange.Value)
		end,
		Tooltip = 'Lets you hit, place and mine from further away',
		Function = function(callback)
			applyAttack()
			if callback then
				local melee, raycast, blocks = skywars.MeleeController, skywars.BlockRaycastController, skywars.BlockController

				if not strikeHook then
					oldStrike = melee.attemptStrikeDesktop
					strikeHook = function(self, part, ...)
						if Reach.Enabled and Attack.Enabled and typeof(part) == 'Instance' then
							local model = part:FindFirstAncestorOfClass('Model')
							local player = model and playersService:GetPlayerFromCharacter(model)
							local ent = player and entitylib.getEntity(player)
							if ent and ent.Targetable and ent.RootPart and (ent.RootPart.Position - bodyRoot().Position).Magnitude <= AttackRange.Value and (ent.RootPart.Position - realRoot().Position).Magnitude > SERVER.Attack then
								startHop(function()
									return attachPosition(ent, 15)
								end, 0.8, ent)
							end
						end
						return oldStrike(self, part, ...)
					end
					melee.attemptStrikeDesktop = strikeHook
				end

				if not rayHook then
					oldRay = raycast.raycastBlockLocation
					rayHook = function(self, mouse, mode, ...)
						local range
						if Reach.Enabled then
							if mode == 1 and Place.Enabled then
								range = PlaceRange.Value
							elseif mode == 0 and Break.Enabled then
								range = BreakRange.Value
							end
						end
						if not range then
							return oldRay(self, mouse, mode, ...)
						end
						local constants = skywars.BlockConstants
						local saved = constants.MAXIMUM_PLACE_RANGE
						constants.MAXIMUM_PLACE_RANGE = range / 3
						local results = table.pack(pcall(oldRay, self, mouse, mode, ...))
						constants.MAXIMUM_PLACE_RANGE = saved
						if not results[1] then
							error(results[2], 0)
						end
						return table.unpack(results, 2, results.n)
					end
					raycast.raycastBlockLocation = rayHook
				end

				if not placeHook then
					oldPlace = blocks.placeBlock
					placeHook = function(self, position, ...)
						if Reach.Enabled and Place.Enabled and typeof(position) == 'Vector3' and entitylib.isAlive and (position - realRoot().Position).Magnitude > SERVER.Place then
							local arrived = hop and not hop.Target and (hop.Spot - position).Magnitude <= 12 and tick() - hop.Since or 0
							if arrived <= 0 then
								startHop(nearBlock(position), 0.8)
								hop.Spot = position
							else
								hop.Until = tick() + 0.5
							end
							local wait = math.max(0.3 - arrived, 0)
							if wait > 0 then
								local args = table.pack(...)
								task.delay(wait, function()
									if Reach.Enabled and entitylib.isAlive then
										oldPlace(self, position, table.unpack(args, 1, args.n))
									end
								end)
								return nil
							end
						end
						return oldPlace(self, position, ...)
					end
					blocks.placeBlock = placeHook
				end

				if not hitHook then
					oldHit = blocks.hitBlock
					hitHook = function(self, position, ...)
						if Reach.Enabled and Break.Enabled and typeof(position) == 'Vector3' and entitylib.isAlive and (position - realRoot().Position).Magnitude > SERVER.Break then
							if hop and not hop.Target and (hop.Spot - position).Magnitude <= 12 then
								hop.Until = tick() + 0.4
							else
								startHop(nearBlock(position), 0.4)
								hop.Spot = position
							end
						end
						return oldHit(self, position, ...)
					end
					blocks.hitBlock = hitHook
				end
				applyBlocks()

				Reach:Clean(runService.Heartbeat:Connect(function()
					if not (hop and hop.Until > tick() and entitylib.isAlive) or outranked('reach') then
						stopHop()
						if tick() - idleSince > 1 then
							mergeRoot('Reach')
						end
						return
					end
					local target = hop.Target
					if target and not (target.RootPart and target.RootPart.Parent and table.find(entitylib.List, target)) then
						stopHop()
						return
					end
					if not splitRoot('Reach') then return end
					store.reach = true
					idleSince = tick()
					sendRoot(type(hop.Goal) == 'function' and hop.Goal() or hop.Goal)
					if target then
						if target.LastHit ~= hop.Hit then
							stopHop()
							return
						end
						local sword = store.tools.sword
						if sword and strikeReady(target) then
							equip(sword)
							fireRemote('strike', target.Player)
						end
					end
				end))
			else
				stopHop()
				mergeRoot('Reach')
				local melee, raycast, blocks = skywars.MeleeController, skywars.BlockRaycastController, skywars.BlockController
				setRay('Blocks', oldRay, 35)
				if melee.attemptStrikeDesktop == strikeHook then
					melee.attemptStrikeDesktop = oldStrike
					strikeHook, oldStrike = nil, nil
				end
				if raycast.raycastBlockLocation == rayHook then
					raycast.raycastBlockLocation = oldRay
					rayHook, oldRay = nil, nil
				end
				if blocks.placeBlock == placeHook then
					blocks.placeBlock = oldPlace
					placeHook, oldPlace = nil, nil
				end
				if blocks.hitBlock == hitHook then
					blocks.hitBlock = oldHit
					hitHook, oldHit = nil, nil
				end
			end
		end
	})
	Attack = Reach:CreateGroup({
		Name = 'Attack',
		Default = true,
		Function = function(callback)
			if AttackRange then
				applyAttack()
			end
		end,
		Tooltip = 'How far away a target can be'
	})
	AttackRange = Attack:CreateSlider({
		Name = 'Attack range',
		Min = 1,
		Max = 1000,
		Default = LEGIT.Attack,
		Decimal = 2,
		Darker = true,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end,
		Function = function()
			applyAttack()
		end,
		Tooltip = 'How far away a target can be'
	})
	Place = Reach:CreateGroup({
		Name = 'Place',
		Function = function(callback)
			if PlaceRange then
				applyBlocks()
			end
		end,
		Tooltip = 'Lets you place blocks from further away'
	})
	PlaceRange = Place:CreateSlider({
		Name = 'Place range',
		Min = 1,
		Max = 1000,
		Default = LEGIT.Place,
		Darker = true,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end,
		Function = function()
			applyBlocks()
		end,
		Tooltip = 'How far away a block can be placed'
	})
	Break = Reach:CreateGroup({
		Name = 'Break',
		Function = function(callback)
			if BreakRange then
				applyBlocks()
			end
		end,
		Tooltip = 'Lets you mine from further away'
	})
	BreakRange = Break:CreateSlider({
		Name = 'Break range',
		Min = 1,
		Max = 1000,
		Default = LEGIT.Break,
		Darker = true,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end,
		Function = function()
			applyBlocks()
		end,
		Tooltip = 'How far away a block can be mined'
	})
	Reach:CreateButton({
		Name = 'Reset to default reach',
		Tooltip = 'Sets every range back to the game\'s default',
		Function = function()
			AttackRange:SetValue(LEGIT.Attack)
			PlaceRange:SetValue(LEGIT.Place)
			BreakRange:SetValue(LEGIT.Break)
		end
	})
end)


--@aether-file Combat/Sprint.lua
run(function()
	local Sprint
	local old

	Sprint = vape.Categories.Combat:CreateModule({
		Name = 'Sprint',
		Function = function(callback)
			if callback then
				old = skywars.SprintingController.disableSprinting
				skywars.SprintingController.disableSprinting = function(tab, ...)
					local data = old(tab, ...)

					if not tab.canSprint then
						task.spawn(function()
							repeat task.wait(0.1) until tab.canSprint or not Sprint.Enabled

							if Sprint.Enabled then
								skywars.SprintingController:enableSprinting(tab)
							end
						end)
					else
						skywars.SprintingController:enableSprinting(tab)
					end

					return data
				end

				Sprint:Clean(entitylib.Events.LocalAdded:Connect(function()
					skywars.SprintingController:disableSprinting()
				end))

				skywars.SprintingController:disableSprinting()
			elseif old then
				skywars.SprintingController.disableSprinting = old
				old = nil
				skywars.SprintingController:disableSprinting()
			end
		end,
		Tooltip = 'Keeps you sprinting while you move'
	})
end)


--@aether-file Combat/Velocity.lua
run(function()
	local Velocity
	local Horizontal
	local Vertical
	local Chance
	local Targeting
	local connection
	local rand, old = Random.new()

	local function velocityFunction(...)
		if rand:NextNumber(0, 100) > Chance.Value then return old(...) end

		local args = table.pack(...)
		local check = (not Targeting.Enabled) or entitylib.EntityPosition({
			Range = 50,
			Part = 'RootPart',
			Players = true
		})

		if check and typeof(args[1]) == 'Vector3' then
			local hort, vert = (Horizontal.Value / 100), (Vertical.Value / 100)
			if hort == 0 and vert == 0 then return end
			args[1] = Vector3.new(args[1].X * hort, args[1].Y * vert, args[1].Z * hort)
		end

		return old(unpack(args, 1, args.n))
	end

	local function knockbackRemote()
		local event = remotes.knockback and skywars.Remotes[remotes.knockback]
		if not event then return nil end
		local ok, remote = pcall(function()
			return debug.getupvalue(debug.getupvalue(event.connect, 1).fireClient, 1)
		end)
		if ok and typeof(remote) == 'Instance' and remote:IsA('RemoteEvent') then
			return remote
		end
		remote = replicatedStorage:FindFirstChild(remotes.knockback, true)
		return remote and remote:IsA('RemoteEvent') and remote or nil
	end

	Velocity = vape.Categories.Combat:CreateModule({
		Name = 'Velocity',
		Function = function(callback)
			if callback then
				if not (hookfunction and getconnections) then
					notif('Velocity', 'Your executor has no hookfunction or getconnections.', 8, 'warning')
					return
				end
				local remote = knockbackRemote()
				connection = remote and getconnections(remote.OnClientEvent)[1]
				if not (connection and connection.Function) then
					connection = nil
					notif('Velocity', 'The knockback event was not found.', 8, 'warning')
					return
				end

				old = hookfunction(connection.Function, function(...)
					return velocityFunction(...)
				end)
			else
				if old and connection then
					hookfunction(connection.Function, old)
				end
				old = nil
				connection = nil
			end
		end,
		Tooltip = 'Reduces knockback taken'
	})
	Horizontal = Velocity:CreateSlider({
		Name = 'Horizontal',
		Min = 0,
		Max = 100,
		Default = 0,
		Suffix = '%'
	})
	Vertical = Velocity:CreateSlider({
		Name = 'Vertical',
		Min = 0,
		Max = 100,
		Default = 0,
		Suffix = '%'
	})
	Chance = Velocity:CreateSlider({
		Name = 'Chance',
		Min = 0,
		Max = 100,
		Default = 100,
		Suffix = '%'
	})
	Targeting = Velocity:CreateToggle({Name = 'Only when targeting'})
end)


--@aether-file Inventory/AutoBuy.lua
run(function()
	local AutoBuy
	local Buy
	local Upgrades
	local BlockAmount = {Object = {}, Value = 16}
	local Functions = {}

	local function buyCheck(currencytable)
		for _, v in Functions do
			v(currencytable)
		end
	end

	local function buyUpgrade(name, upgrade, currencytable)
		if not (name and upgrade) then return end
		local currentitem
		for shopIndex, shopItem in upgrade.Items do
			if shopItem.ItemType == name then
				currentitem = shopIndex
			end
		end

		if not currentitem then return end

		for i = currentitem + 1, #upgrade.Items do
			local nextitem = upgrade.Items[i]
			if nextitem and (currencytable[nextitem.CurrencyType] or 0) >= nextitem.Price then
				fireRemote('purchaseItemUpgrade', 'Blacksmith', upgrade.ItemIndex)
				currencytable[nextitem.CurrencyType] -= nextitem.Price
			else
				break
			end
		end
	end

	local function buyTeamUpgrade(upgrade, currencytable)
		local owned = skywars.Store:getState().TeamUpgrades
		local currentitem = owned and owned[upgrade.Id] or 0
		for i = currentitem + 1, #upgrade.Tiers do
			local nextitem = upgrade.Tiers[i]
			if nextitem and (currencytable[nextitem.CurrencyType] or 0) >= nextitem.Price then
				fireRemote('purchaseTeamUpgrade', 'Merchant', upgrade.ItemIndex)
				currencytable[nextitem.CurrencyType] -= nextitem.Price
			else
				break
			end
		end
	end

	local function buyBlocks(currencytable)
		local owned = getItem('TeamConcrete')
		if owned and owned.Quantity >= BlockAmount.Value then return end
		for _, shopItem in skywars.Shop.Blacksmith.Items do
			if shopItem.ItemType == 'TeamConcrete' then
				if (currencytable[shopItem.CurrencyType] or 0) >= shopItem.Price then
					fireRemote('purchaseItem', 'Blacksmith', shopItem.ItemIndex)
					currencytable[shopItem.CurrencyType] -= shopItem.Price
				end
				break
			end
		end
	end

	local function chestplate()
		local worn = lplr:GetAttribute('Chestplate')
		if worn then return worn end
		if lplr.Character then
			for _, v in lplr.Character:GetChildren() do
				if v:GetAttribute('Armour') and v.Name:find('Chestplate') then
					return v.Name
				end
			end
		end
	end

	AutoBuy = vape.Categories.Inventory:CreateModule({
		Name = 'AutoBuy',
		Function = function(callback)
			if callback then
				AutoBuy:Clean(vapeEvents.CurrencyChange.Event:Connect(buyCheck))
				AutoBuy:Clean(vapeEvents.InventoryAmountChanged.Event:Connect(function()
					local state = skywars.Store:getState().GameCurrency
					if Buy and Buy:Has('Blocks') and state then
						buyBlocks(table.clone(state.Quantities))
					end
				end))
				local currency = skywars.Store:getState().GameCurrency
				if currency then
					buyCheck(table.clone(currency.Quantities))
				end
			end
		end,
		Tooltip = 'Buys gear and upgrades as soon as you can afford them'
	})
	local upgradeNames = {}
	for _, v in skywars.Shop.Merchant.TeamUpgrades do
		table.insert(upgradeNames, v.Name)
	end

	local function apply()
		local blacksmith = skywars.Shop.Blacksmith.ItemUpgrades
		Functions[1] = Buy:Has('Armor') and function(currencytable)
			buyUpgrade(chestplate(), blacksmith[1], currencytable)
		end or nil
		Functions[2] = Buy:Has('Sword') and function(currencytable)
			buyUpgrade(store.tools.sword and store.tools.sword.Name, blacksmith[2], currencytable)
		end or nil
		Functions[3] = Buy:Has('Pickaxe') and function(currencytable)
			buyUpgrade(store.tools.pickaxe and store.tools.pickaxe.Name, blacksmith[3], currencytable)
		end or nil
		Functions[4] = Buy:Has('Blocks') and buyBlocks or nil
		for i, v in skywars.Shop.Merchant.TeamUpgrades do
			Functions[4 + i] = Upgrades and Upgrades:Has(v.Name) and function(currencytable)
				buyTeamUpgrade(v, currencytable)
			end or nil
		end
	end

	Buy = AutoBuy:CreateMultiDropdown({
		Name = 'Buy',
		List = {'Sword', 'Armor', 'Pickaxe', 'Blocks'},
		Default = {'Sword', 'Armor', 'Pickaxe'},
		Function = apply,
		Tooltip = 'What it buys'
	})
	BlockAmount = AutoBuy:CreateSlider({
		Name = 'Keep blocks',
		Min = 1,
		Max = 64,
		Default = 16,
		Darker = true,
		Visible = function() return Buy:Has('Blocks') end
	})
	Upgrades = AutoBuy:CreateMultiDropdown({
		Name = 'Team upgrades',
		List = upgradeNames,
		Default = {'Generator', 'Vampyrism'},
		Function = apply,
		Tooltip = 'Team upgrades to buy'
	})
	apply()
end)


--@aether-file Inventory/AutoConsume.lua
run(function()
    local AutoConsume, Consume, Health, Items, Delay
    local function classOf(name, meta)
        local kind = (tostring(name)..' '..tostring(meta.PowerUp.Type)):lower()
        if kind:find('shield', 1, true) then return 'Shield potions' end
        if kind:find('heal', 1, true) or kind:find('regen', 1, true) then return 'Health items' end
        if kind:find('speed', 1, true) or kind:find('adrenaline', 1, true) then return 'Speed boosts' end
        return 'Other power-ups'
    end
    local function healthPercent()
        local health = tonumber(lplr:GetAttribute('Health')) or 100
        local max = tonumber(lplr:GetAttribute('MaxHealth')) or 100
        return max > 0 and health / max * 100 or 100
    end
    local function consumeCheck()
        if not AutoConsume.Enabled or not entitylib.isAlive or not lplr.Character then return end
        if store.consumeSession and (store.consumeSession.Phase == 'consuming' or store.consumeSession.Until > tick()) then return end
        local choices = {}
        for _, item in store.inventory do
            local meta = skywars.ItemMeta[item.Type]
            if not (meta and meta.PowerUp) then continue end
            local class = classOf(item.Type, meta)
            local selected = Consume:Has(class) or table.find(Items.ListEnabled, item.Type)
            if not selected or (class == 'Health items' and healthPercent() > Health.Value) then continue end
            if store.powerUpConsume.Ready(item.Type) then
                table.insert(choices, {Name = item.Type, Priority = class == 'Health items' and 1 or class == 'Shield potions' and 2 or 3})
            end
        end
        table.sort(choices, function(a, b) return a.Priority < b.Priority end)
        if choices[1] then store.powerUpConsume.Use(choices[1].Name, 'AutoConsume', AutoConsume) end
    end
    AutoConsume = vape.Categories.Inventory:CreateModule({
        Name = 'AutoConsume',
        Function = function(enabled)
            if enabled then
                AutoConsume:Clean(vapeEvents.InventoryAmountChanged.Event:Connect(consumeCheck))
                for _, attribute in {'Shield', 'Health', 'MaxHealth'} do
                    AutoConsume:Clean(lplr:GetAttributeChangedSignal(attribute):Connect(consumeCheck))
                end
                AutoConsume:Clean(task.spawn(function()
                    repeat consumeCheck(); task.wait(Delay.Value) until not AutoConsume.Enabled
                end))
            end
        end,
        Tooltip = 'Automatically uses owned SkyWars power-ups without changing the selected hotbar slot. Respects active effects and server cooldowns.'
    })
    AutoConsume.ConsumeHistory = store.powerUpConsume.History
    AutoConsume.CheckConsume = consumeCheck
    Consume = AutoConsume:CreateMultiDropdown({
        Name = 'Consume', List = {'Health items', 'Shield potions', 'Speed boosts', 'Other power-ups'},
        Default = {'Health items', 'Shield potions', 'Speed boosts'}
    })
    Health = AutoConsume:CreateSlider({Name = 'Health', Min = 1, Max = 100, Default = 80, Suffix = '%'})
    Items = AutoConsume:CreateTextList({Name = 'Items', Default = {}, Tooltip = 'Additional SkyWars power-up item IDs to use automatically'})
    Delay = AutoConsume:CreateSlider({Name = 'Delay', Min = 0.1, Max = 5, Default = 0.25, Decimal = 100, Suffix = ' seconds'})
end)

--@aether-file Legit/ComboCounter.lua
run(function()
    local ComboCounter
    local Timeout
    local Melee
    local ResetOnHit
    local ShowBest
    local label

    ComboCounter = vape.Categories.Legit:CreateModule({
        Name = 'ComboCounter',
        Function = function(callback)
            if callback then
                local combo, best, last = 0, 0, 0
                local lastText
                local function show()
                    local text = combo..(combo == 1 and ' hit' or ' hits')
                    if ShowBest.Enabled and best > 0 then
                        text ..= ' | best '..best
                    end
                    if text ~= lastText then
                        lastText = text
                        label.Text = text
                    end
                end

                local event = remotes.damage and skywars.Remotes and skywars.Remotes[remotes.damage]
                if event then
                    ComboCounter:Clean(event:connect(function(victim, _, _, _, _, attacker)
                        local character = lplr.Character
                        if not character then return end
                        if victim == character then
                            if ResetOnHit.Enabled and attacker and attacker ~= lplr and combo > 0 then
                                combo = 0
                                show()
                            end
                        elseif attacker == lplr and (not Melee.Enabled or (typeof(victim) == 'Instance' and playersService:GetPlayerFromCharacter(victim) ~= nil)) then
                            combo += 1
                            best = math.max(best, combo)
                            last = tick()
                            show()
                        end
                    end))
                end

                show()
                repeat
                    if combo > 0 and tick() - last > Timeout.Value then
                        combo = 0
                        show()
                    end
                    task.wait(0.1)
                until not ComboCounter.Enabled
            end
        end,
        Size = UDim2.fromOffset(130, 41),
        Category = 'Hud',
        Tooltip = 'Counts the hits you land in a row'
    })
    ComboCounter:CreateFont({
        Name = 'Font',
        Blacklist = 'Gotham',
        Function = function(val)
            label.FontFace = val
        end
    })
    ComboCounter:CreateColorSlider({
        Name = 'Colour',
        DefaultValue = 0,
        DefaultOpacity = 0.5,
        Function = function(hue, sat, val, opacity)
            label.BackgroundColor3 = Color3.fromHSV(hue, sat, val)
            label.BackgroundTransparency = 1 - opacity
        end
    })
    Timeout = ComboCounter:CreateSlider({
        Name = 'Reset after',
        Min = 1,
        Max = 10,
        Default = 3,
        Decimal = 10,
        Suffix = function(val)
            return val == 1 and 'second' or 'seconds'
        end,
        Tooltip = 'The combo ends when this long passes without landing a hit'
    })
    Melee = ComboCounter:CreateToggle({
        Name = 'Players only',
        Default = true,
        Tooltip = 'Hits on eggs do not count'
    })
    ResetOnHit = ComboCounter:CreateToggle({
        Name = 'Reset when hit',
        Default = true,
        Tooltip = 'Taking damage from someone else ends the combo'
    })
    ShowBest = ComboCounter:CreateToggle({
        Name = 'Show best',
        Tooltip = 'Also shows the longest combo since the module was turned on'
    })
    label = Instance.new('TextLabel')
    label.Size = UDim2.fromScale(1, 1)
    label.BackgroundTransparency = 0.5
    label.TextSize = 15
    label.Font = Enum.Font.Gotham
    label.Text = '0 hits'
    label.TextColor3 = Color3.new(1, 1, 1)
    label.BackgroundColor3 = Color3.new()
    label.Parent = ComboCounter.Children
    local corner = Instance.new('UICorner')
    corner.CornerRadius = UDim.new(0, 4)
    corner.Parent = label
end)


--@aether-file Legit/Viewmodel.lua
run(function()
	local Viewmodel
	local oldtool
	local swinging = false
	local stamp
	local lastTool, lastFirst
	local anims = vape.Libraries.auraanims

	local function clearTool()
		if oldtool and oldtool:FindFirstChild('Handle') then
			oldtool.Handle.LocalTransparencyModifier = 0
		end
		if ViewmodelTool then
			ViewmodelTool:Destroy()
		end
		ViewmodelTool = nil
		oldtool = nil
	end

	local function setTool(obj)
		local handle = obj:FindFirstChild('Handle') or obj:WaitForChild('Handle', 2)
		if not (handle and Viewmodel.Enabled) then return end
		clearTool()
		oldtool = obj
		ViewmodelTool = handle:Clone()
		ViewmodelTool.CanCollide = false
		ViewmodelTool.Massless = true
		ViewmodelTool.Anchored = true
		ViewmodelTool:ClearAllChildren()
		ViewmodelTool.Parent = gameCamera
		ViewmodelTool.LocalTransparencyModifier = 0
		handle.LocalTransparencyModifier = 1
	end

	local function swing()
		if swinging or store.auraSwing or not ViewmodelMotor then return end
		swinging = true
		local motor = ViewmodelMotor
		task.spawn(function()
			for _, v in anims.Normal do
				if ViewmodelMotor ~= motor or store.auraSwing then break end
				local tween = tweenService:Create(motor, TweenInfo.new(v.Time, Enum.EasingStyle.Linear), {
					C0 = v.CFrame
				})
				tween:Play()
				tween.Completed:Wait()
			end
			if ViewmodelMotor == motor and not store.auraSwing then
				tweenService:Create(motor, TweenInfo.new(0.2, Enum.EasingStyle.Exponential), {
					C0 = CFrame.identity
				}):Play()
			end
			swinging = false
		end)
	end

	local function newCharacter(char)
		Viewmodel:Clean(char.Character.ChildAdded:Connect(function(obj)
			if obj:IsA('Tool') then
				setTool(obj)
			end
		end))

		Viewmodel:Clean(char.Character.ChildRemoved:Connect(function(obj)
			if obj == oldtool then
				clearTool()
			end
		end))

		local tool = char.Character:FindFirstChildOfClass('Tool')
		if tool then
			setTool(tool)
		end
	end

	Viewmodel = vape.Legit:CreateModule({
		Name = 'Viewmodel',
		Function = function(callback)
			if callback then
				ViewmodelMotor = Instance.new('Motor6D')
				Viewmodel:Clean(ViewmodelMotor)
				Viewmodel:Clean(runService.RenderStepped:Connect(function()
					local melee = skywars.MeleeController
					local data = melee and melee.characterAnimationData and melee.characterAnimationData[lplr.Character]
					local swung = data and data.AnimationTime
					if swung ~= stamp then
						if stamp and swung then
							swing()
						end
						stamp = swung
					end
					if ViewmodelTool and ViewmodelMotor then
						local first = (gameCamera.CFrame.Position - gameCamera.Focus.Position).Magnitude < 1
						if ViewmodelTool ~= lastTool or first ~= lastFirst then
							lastTool, lastFirst = ViewmodelTool, first
							ViewmodelTool.LocalTransparencyModifier = first and 0 or 1
						end
						local handle = oldtool and oldtool:FindFirstChild('Handle')
						if handle then
							local hidden = first and 1 or 0
							if handle.LocalTransparencyModifier ~= hidden then
								handle.LocalTransparencyModifier = hidden
							end
						end
						if not first then return end
						local dcf = ((CFrame.new(2.06, -2.44, -2.24) * CFrame.new(0.6, -0.2, -0.6)) * CFrame.Angles(math.rad(99), math.rad(2), math.rad(-4))) * ViewmodelMotor.C0
						local offsetcf = (CFrame.new(0, -0.15, -1.56) * CFrame.Angles(math.rad(-90), math.rad(-90), 0))
						ViewmodelTool.CFrame = ((gameCamera.CFrame * dcf) * offsetcf)
					end
				end))
				Viewmodel:Clean(entitylib.Events.LocalAdded:Connect(newCharacter))
				if entitylib.isAlive then
					newCharacter(entitylib.character)
				end
			else
				clearTool()
				ViewmodelMotor = nil
			end
		end,
		Tooltip = 'Changes how the item you hold looks and moves'
	})
end)


--@aether-file Render/ChestESP.lua
run(function()
	local ChestESP
	local Colour
	local MaxDistance
	local ShowDistance
	local Reference = {}
	local folder = Instance.new('Folder')
	folder.Parent = vape.gui
	vape:Clean(folder)

	local function added(chest)
		if Reference[chest] then return end
		local part = chest:IsA('BasePart') and chest or chest:IsA('Model') and (chest.PrimaryPart or chest:FindFirstChildWhichIsA('BasePart'))
		if not part then return end
		local colour = Color3.fromHSV(Colour.Hue, Colour.Sat, Colour.Value)
		local box = Instance.new('BoxHandleAdornment')
		box.Adornee = part
		box.AlwaysOnTop = true
		box.ZIndex = 0
		box.Size = (chest:IsA('Model') and chest:GetExtentsSize() or part.Size) + Vector3.new(0.1, 0.1, 0.1)
		box.Color3 = colour
		box.Transparency = 1 - Colour.Opacity
		box.Parent = folder
		local billboard = Instance.new('BillboardGui')
		billboard.Adornee = part
		billboard.AlwaysOnTop = true
		billboard.Size = UDim2.fromOffset(120, 16)
		billboard.StudsOffset = Vector3.new(0, 2.5, 0)
		billboard.Parent = folder
		local label = Instance.new('TextLabel')
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 1
		label.Font = Enum.Font.GothamMedium
		label.TextSize = 12
		label.TextColor3 = colour
		label.TextStrokeTransparency = 0.4
		label.Text = 'Chest'
		label.Parent = billboard
		Reference[chest] = {Box = box, Billboard = billboard, Label = label, Part = part}
	end

	local function removed(chest)
		local ref = Reference[chest]
		if ref then
			Reference[chest] = nil
			ref.Box:Destroy()
			ref.Billboard:Destroy()
		end
	end

	ChestESP = vape.Categories.Render:CreateModule({
		Name = 'ChestESP',
		Function = function(callback)
			if callback then
				collection('block:chest', ChestESP, function(objs, chest)
					table.insert(objs, chest)
					added(chest)
				end, function(objs, chest)
					local index = table.find(objs, chest)
					if index then
						table.remove(objs, index)
					end
					removed(chest)
				end)

				repeat
					local origin = entitylib.isAlive and bodyRoot().Position or gameCamera.CFrame.Position
					for _, ref in Reference do
						local dist = (ref.Part.Position - origin).Magnitude
						local shown = dist <= MaxDistance.Value
						if ref.Shown ~= shown then
							ref.Shown = shown
							ref.Box.Visible = shown
							ref.Billboard.Enabled = shown
						end
						if shown then
							local text = ShowDistance.Enabled and string.format('Chest [%d]', dist) or 'Chest'
							if ref.Text ~= text then
								ref.Text = text
								ref.Label.Text = text
							end
						end
					end
					task.wait(0.25)
				until not ChestESP.Enabled
			else
				for chest in table.clone(Reference) do
					removed(chest)
				end
			end
		end,
		Tooltip = 'Shows chests through walls'
	})
	Colour = ChestESP:CreateColorSlider({
		Name = 'Colour',
		DefaultHue = 0.1,
		DefaultOpacity = 0.5,
		Function = function(hue, sat, val, opacity)
			local colour = Color3.fromHSV(hue, sat, val)
			for _, ref in Reference do
				ref.Box.Color3 = colour
				ref.Box.Transparency = 1 - (opacity or 0.5)
				ref.Label.TextColor3 = colour
			end
		end
	})
	MaxDistance = ChestESP:CreateSlider({
		Name = 'Max distance',
		Min = 20,
		Max = 1000,
		Default = 400,
		Suffix = 'studs'
	})
	ShowDistance = ChestESP:CreateToggle({
		Name = 'Distance',
		Default = true
	})
end)


--@aether-file Render/DropESP.lua
run(function()
	local DropESP
	local MaxDistance
	local ShowDistance
	local Toggles = {}
	local drops = {}
	local labels = {}
	local folder = Instance.new('Folder')
	folder.Parent = vape.gui
	vape:Clean(folder)
	local KINDS = {
		{Name = 'BronzeCoin', Label = 'Bronze', Colour = Color3.fromRGB(205, 127, 50)},
		{Name = 'IronCoin', Label = 'Iron', Colour = Color3.fromRGB(215, 215, 225)},
		{Name = 'GoldCoin', Label = 'Gold', Colour = Color3.fromRGB(255, 210, 40)},
		{Name = 'Shard', Label = 'Shard', Colour = Color3.fromRGB(180, 100, 255)}
	}
	local byName = {}
	for i, kind in KINDS do
		kind.Order = i
		byName[kind.Name] = kind
	end

	local function getLabel(key)
		local ref = labels[key]
		if ref then return ref end
		local anchor = Instance.new('Part')
		anchor.Anchored = true
		anchor.CanCollide = false
		anchor.CanQuery = false
		anchor.CanTouch = false
		anchor.Transparency = 1
		anchor.Size = Vector3.one
		local billboard = Instance.new('BillboardGui')
		billboard.Adornee = anchor
		billboard.AlwaysOnTop = true
		billboard.Size = UDim2.fromOffset(200, 16)
		billboard.StudsOffset = Vector3.new(0, 2, 0)
		billboard.Parent = folder
		local label = Instance.new('TextLabel')
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 1
		label.Font = Enum.Font.GothamBold
		label.TextSize = 12
		label.TextStrokeTransparency = 0.4
		label.RichText = true
		label.Parent = billboard
		anchor.Parent = gameCamera
		ref = {Anchor = anchor, Billboard = billboard, Label = label}
		labels[key] = ref
		return ref
	end

	local function clearLabels()
		for _, ref in labels do
			ref.Anchor:Destroy()
			ref.Billboard:Destroy()
		end
		table.clear(labels)
	end

	local function update()
		local origin = entitylib.isAlive and bodyRoot().Position or gameCamera.CFrame.Position
		local piles = {}
		for _, drop in drops do
			local kind = byName[drop.Name]
			local part = kind and Toggles[kind.Name].Enabled and (drop.PrimaryPart or drop:FindFirstChild('Hitbox'))
			if part then
				local position = part.Position
				if (position - origin).Magnitude <= MaxDistance.Value then
					local key = Vector3.new(position.X // 8, position.Y // 8, position.Z // 8)
					local pile = piles[key]
					if not pile then
						pile = {Sum = Vector3.zero, Count = 0, Kinds = {}}
						piles[key] = pile
					end
					pile.Sum += position
					pile.Count += 1
					pile.Kinds[kind] = (pile.Kinds[kind] or 0) + 1
				end
			end
		end

		for key, ref in labels do
			if not piles[key] then
				ref.Anchor:Destroy()
				ref.Billboard:Destroy()
				labels[key] = nil
			end
		end

		for key, pile in piles do
			local ref = getLabel(key)
			local centre = pile.Sum / pile.Count
			if not ref.Position or (ref.Position - centre).Magnitude > 0.5 then
				ref.Position = centre
				ref.Anchor.CFrame = CFrame.new(centre)
			end
			local parts = {}
			for _, kind in KINDS do
				local count = pile.Kinds[kind]
				if count then
					table.insert(parts, string.format('<font color="#%s">%s x%d</font>', kind.Colour:ToHex(), kind.Label, count))
				end
			end
			local text = table.concat(parts, ' ')
			if ShowDistance.Enabled then
				text ..= string.format(' [%d]', (centre - origin).Magnitude)
			end
			if ref.Text ~= text then
				ref.Text = text
				ref.Label.Text = text
			end
		end
	end

	DropESP = vape.Categories.Render:CreateModule({
		Name = 'DropESP',
		Function = function(callback)
			if callback then
				drops = collection('item', DropESP)
				repeat
					update()
					task.wait(0.3)
				until not DropESP.Enabled
			else
				clearLabels()
			end
		end,
		Tooltip = 'Shows coins and shards through walls'
	})
	for _, kind in KINDS do
		Toggles[kind.Name] = DropESP:CreateToggle({
			Name = kind.Label,
			Default = true
		})
	end
	MaxDistance = DropESP:CreateSlider({
		Name = 'Max distance',
		Min = 20,
		Max = 1000,
		Default = 400,
		Suffix = 'studs'
	})
	ShowDistance = DropESP:CreateToggle({
		Name = 'Distance',
		Default = true
	})
end)


--@aether-file Render/EggESP.lua
run(function()
	local EggESP
	local Own
	local Dead
	local ShowHealth
	local ShowDistance
	local Fill
	local Reference = {}
	local folder = Instance.new('Folder')
	folder.Parent = vape.gui
	vape:Clean(folder)

	local function teamColour(team)
		local controller = skywars.TeamController
		if controller and team then
			local ok, result = pcall(controller.getTeamColour, controller, team)
			if ok and typeof(result) == 'Color3' then return result end
		end
		return Color3.new(1, 1, 1)
	end

	local function refresh(egg)
		local ref = Reference[egg]
		if not ref then return end
		local team = egg:GetAttribute('TeamId')
		local health = egg:GetAttribute('Health') or 0
		local shown = (Own.Enabled or team ~= lplr:GetAttribute('TeamId')) and (Dead.Enabled or health > 0)
		ref.Box.Visible = shown
		ref.Billboard.Enabled = shown
		ref.Shown = shown
		local colour = teamColour(team)
		if ref.Colour ~= colour then
			ref.Colour = colour
			ref.Box.Color3 = colour
			ref.Label.TextColor3 = colour
		end
		ref.Team = team
		ref.Health = health
		ref.Text = nil
	end

	local function added(egg)
		if Reference[egg] or not egg:IsA('Model') then return end
		local part = egg.PrimaryPart or egg:FindFirstChildWhichIsA('BasePart')
		if not part then return end
		local box = Instance.new('BoxHandleAdornment')
		box.Adornee = part
		box.AlwaysOnTop = true
		box.ZIndex = 0
		local centre, size = egg:GetBoundingBox()
		box.Size = size + Vector3.new(0.2, 0.2, 0.2)
		box.CFrame = part.CFrame:ToObjectSpace(centre)
		box.Transparency = Fill.Value
		box.Parent = folder
		local billboard = Instance.new('BillboardGui')
		billboard.Adornee = part
		billboard.AlwaysOnTop = true
		billboard.Size = UDim2.fromOffset(180, 18)
		billboard.StudsOffset = Vector3.new(0, 3, 0)
		billboard.Parent = folder
		local label = Instance.new('TextLabel')
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 1
		label.Font = Enum.Font.GothamBold
		label.TextSize = 13
		label.TextStrokeTransparency = 0.4
		label.Parent = billboard
		local ref = {Box = box, Billboard = billboard, Label = label, Part = part, Connections = {}}
		Reference[egg] = ref
		for _, name in {'Health', 'TeamId'} do
			table.insert(ref.Connections, egg:GetAttributeChangedSignal(name):Connect(function()
				refresh(egg)
			end))
		end
		refresh(egg)
	end

	local function removed(egg)
		local ref = Reference[egg]
		if ref then
			Reference[egg] = nil
			for _, connection in ref.Connections do
				connection:Disconnect()
			end
			ref.Box:Destroy()
			ref.Billboard:Destroy()
		end
	end

	EggESP = vape.Categories.Render:CreateModule({
		Name = 'EggESP',
		Function = function(callback)
			if callback then
				collection('egg', EggESP, function(objs, egg)
					table.insert(objs, egg)
					added(egg)
				end, function(objs, egg)
					local index = table.find(objs, egg)
					if index then
						table.remove(objs, index)
					end
					removed(egg)
				end)
				EggESP:Clean(lplr:GetAttributeChangedSignal('TeamId'):Connect(function()
					for egg in Reference do
						refresh(egg)
					end
				end))

				repeat
					local origin = entitylib.isAlive and bodyRoot().Position or gameCamera.CFrame.Position
					for egg, ref in Reference do
						if ref.Shown then
							local text = (ref.Team or '?')..' egg'
							if ShowHealth.Enabled then
								text ..= ' '..math.floor(ref.Health)..' HP'
							end
							if ShowDistance.Enabled then
								text ..= string.format(' [%d]', (ref.Part.Position - origin).Magnitude)
							end
							if ref.Text ~= text then
								ref.Text = text
								ref.Label.Text = text
							end
						end
					end
					task.wait(0.25)
				until not EggESP.Enabled
			else
				for egg in table.clone(Reference) do
					removed(egg)
				end
			end
		end,
		Tooltip = 'Shows eggs through walls with their team and health'
	})
	Fill = EggESP:CreateSlider({
		Name = 'Transparency',
		Min = 0,
		Max = 1,
		Default = 0.55,
		Decimal = 100,
		Function = function(val)
			for _, ref in Reference do
				ref.Box.Transparency = val
			end
		end
	})
	Own = EggESP:CreateToggle({
		Name = 'Own egg',
		Function = function()
			for egg in Reference do
				refresh(egg)
			end
		end
	})
	Dead = EggESP:CreateToggle({
		Name = 'Broken eggs',
		Function = function()
			for egg in Reference do
				refresh(egg)
			end
		end,
		Tooltip = 'Keeps showing eggs that have already been broken'
	})
	ShowHealth = EggESP:CreateToggle({
		Name = 'Health',
		Default = true
	})
	ShowDistance = EggESP:CreateToggle({
		Name = 'Distance',
		Default = true
	})
end)


--@aether-file Utility/AutoToxic.lua
run(function()
	local AutoToxic
	local GG, GGDelay
	local TrollTriggers
	local trollCooldown = 0
	local dead = false
	local Toggles, Actions, Lists, Emotes, Delays, said = {}, {}, {}, {}, {}, {}
	local textChatService = cloneref(game:GetService('TextChatService'))
	local oldOpen, openHook, screens

	local function doSend(text, delay)
		if not text or text == '' then return end
		local wait = delay and delay.Value or 0
		local function push()
			if textChatService.ChatVersion == Enum.ChatVersion.TextChatService then
				textChatService.ChatInputBarConfiguration.TargetTextChannel:SendAsync(text)
			else
				replicatedStorage.DefaultChatSystemChatEvents.SayMessageRequest:FireServer(text, 'All')
			end
		end
		if wait > 0 then
			task.delay(wait, function() pcall(push) end)
		else
			pcall(push)
		end
	end

	local DEFAULT_EMOTES = {'wave', 'point', 'dance', 'dance2', 'dance3', 'laugh', 'cheer'}
	local function emoteList()
		local list = {'None'}
		pcall(function()
			local hum = lplr.Character and lplr.Character:FindFirstChildOfClass('Humanoid')
			local description = hum and hum:FindFirstChildOfClass('HumanoidDescription')
			for name in description and description:GetEmotes() or {} do
				table.insert(list, name)
			end
		end)
		for _, name in DEFAULT_EMOTES do
			if not table.find(list, name) then
				table.insert(list, name)
			end
		end
		return list
	end
	local function playEmote(name)
		local character = lplr.Character
		local hum = character and character:FindFirstChildOfClass('Humanoid')
		if not hum or hum.Health <= 0 then return end
		local ok, played = pcall(hum.PlayEmote, hum, name)
		if ok and played then return end
		local animate = character:FindFirstChild('Animate')
		local bindable = animate and animate:FindFirstChild('PlayEmote')
		if bindable then
			pcall(bindable.Invoke, bindable, name)
		end
	end

	local function emote(name)
		local choice = Emotes[name] and Emotes[name].Value
		if not choice or choice == 'None' then return end
		task.delay(Delays[name].Value, function()
			local deadline = tick() + 10
			while not entitylib.isAlive and tick() < deadline do
				task.wait(0.25)
			end
			pcall(playEmote, choice)
		end)
	end

	local function message(name, obj, default)
		local tab = Lists[name].ListEnabled
		local custommsg = #tab > 0 and tab[math.random(1, #tab)] or default
		if not custommsg then return end
		for _ = 1, #tab > 1 and 8 or 0 do
			if custommsg ~= said[name] then break end
			custommsg = tab[math.random(1, #tab)]
		end
		said[name] = custommsg
		doSend((custommsg:gsub('<obj>', obj or '')), Delays[name])
	end

	local function trigger(name, obj, default)
		if not Toggles[name].Enabled then return end
		local action = Actions[name].Value
		if action ~= 'Emote' then
			message(name, obj, default)
		end
		if action ~= 'Message' then
			emote(name)
		end
	end

	local function nameOf(entry)
		local plr = type(entry) == 'table' and entry.Player
		return type(plr) == 'table' and (plr.DisplayName or plr.UserName) or nil, type(plr) == 'table' and plr.UserId or nil
	end

	local function eggAlive(team)
		if team == nil then return true end
		for _, egg in collectionService:GetTagged('egg') do
			if egg:GetAttribute('TeamId') == team and (egg:GetAttribute('Health') or 0) > 0 then
				return true
			end
		end
		return false
	end

	local function onFeed(data)
		local killerName, killerId = nameOf(data.Killer)
		local killedName, killedId = nameOf(data.Killed)
		if killedId then
			if killedId == lplr.UserId then
				if not dead and killerId and killerId ~= lplr.UserId then
					dead = true
					trigger('Death', killerName, 'my gaming chair subscription expired :( | <obj>')
				end
			elseif killerId == lplr.UserId then
				local victim = playersService:GetPlayerByUserId(killedId)
				if victim and not eggAlive(victim:GetAttribute('TeamId')) and Toggles.FinalKill.Enabled then
					trigger('FinalKill', killedName, 'sit down | <obj>')
				else
					trigger('Kill', killedName, 'vxp on top | <obj>')
				end
			end
			return
		end
		local egg = type(data.Killed) == 'table' and type(data.Killed.Name) == 'string' and data.Killed.Name:match('^(.-) Egg$')
		if not egg then return end
		if egg == tostring(lplr:GetAttribute('TeamId')) then
			if killerId ~= lplr.UserId then
				trigger('BedDestroyed', killerName, 'how dare you >:( | <obj>')
			end
		elseif killerId == lplr.UserId then
			trigger('BedBreak', egg:lower(), 'nice egg lul | <obj>')
		end
	end

	AutoToxic = vape.Categories.Utility:CreateModule({
		Name = 'AutoToxic',
		Function = function(callback)
			if callback then
				dead = false
				AutoToxic:Clean(entitylib.Events.LocalAdded:Connect(function()
					dead = false
				end))

				local controller = skywars.GameController
				screens = controller and controller.screenController
				if screens and type(screens.open) == 'function' and not openHook then
					oldOpen = screens.open
					openHook = function(self, screen, data, ...)
						if AutoToxic.Enabled and type(data) == 'table' and type(data.Killed) == 'table' then
							task.spawn(onFeed, data)
						end
						return oldOpen(self, screen, data, ...)
					end
					screens.open = openHook
				end

				local ended = controller and controller.GameEnded
				if ended and type(ended.bind) == 'function' then
					local ok, bound = pcall(ended.bind, ended, function(info)
						if not AutoToxic.Enabled then return end
						if GG.Enabled then
							doSend('gg', GGDelay)
						end
						local winners = type(info) == 'table' and type(info.GameResult) == 'table' and info.GameResult.winners
						if type(winners) == 'table' and table.find(winners, lplr) then
							trigger('Win', nil, 'yall garbage')
						end
					end)
					if ok and bound then
						AutoToxic:Clean(function()
							pcall(function()
								if type(bound) == 'function' then
									bound()
								elseif type(bound.disconnect) == 'function' then
									bound:disconnect()
								elseif type(bound.Disconnect) == 'function' then
									bound:Disconnect()
								end
							end)
						end)
					end
				end

				local function handleIncoming(speakerName, text, speakerUserId)
					if not Toggles.Troll.Enabled or not text or text == '' then return end
					if speakerUserId and speakerUserId == lplr.UserId then return end
					if speakerName and speakerName == lplr.Name then return end
					if tick() < trollCooldown then return end
					local lower = text:lower()
					for _, phrase in TrollTriggers.ListEnabled do
						if phrase ~= '' and lower:find(phrase:lower(), 1, true) then
							trollCooldown = tick() + 6
							task.spawn(trigger, 'Troll', speakerName, 'mad cause bad | <obj>')
							break
						end
					end
				end

				if textChatService.ChatVersion == Enum.ChatVersion.TextChatService then
					AutoToxic:Clean(textChatService.MessageReceived:Connect(function(msg)
						local src = msg.TextSource
						handleIncoming(src and src.Name, msg.Text, src and src.UserId)
					end))
				else
					pcall(function()
						AutoToxic:Clean(replicatedStorage.DefaultChatSystemChatEvents.OnMessageDoneFiltering.OnClientEvent:Connect(function(data)
							if type(data) == 'table' then
								handleIncoming(data.FromSpeaker, data.Message, nil)
							end
						end))
					end)
				end
			elseif openHook and screens and screens.open == openHook then
				screens.open = oldOpen
				openHook, oldOpen = nil, nil
			end
		end,
		Tooltip = 'Sends a message or plays an emote after a certain action'
	})

	local function refresh(key)
		local toggle, action = Toggles[key], Actions[key]
		local on = toggle and toggle.Enabled
		local value = action and action.Value or 'Message'
		if action then action.Object.Visible = on end
		if Lists[key] then Lists[key].Object.Visible = on and value ~= 'Emote' end
		if Emotes[key] then Emotes[key].Object.Visible = on and value ~= 'Message' end
		if Delays[key] then Delays[key].Object.Visible = on end
		if key == 'Troll' and TrollTriggers then TrollTriggers.Object.Visible = on end
	end

	local function event(key, label, tooltip, extra)
		Toggles[key] = AutoToxic:CreateToggle({
			Name = label..' ',
			Tooltip = tooltip,
			Function = function()
				refresh(key)
			end
		})
		if extra then extra() end
		Actions[key] = AutoToxic:CreateDropdown({
			Name = label..' Action',
			List = {'Message', 'Emote', 'Both'},
			Default = 'Message',
			Darker = true,
			Visible = false,
			Tooltip = 'Message - sends a random line from the list\nEmote - plays the chosen emote\nBoth - does both',
			Function = function()
				refresh(key)
			end
		})
		Emotes[key] = AutoToxic:CreateDropdown({
			Name = label..' Emote',
			List = emoteList(),
			Default = 'None',
			Darker = true,
			Visible = false,
			Tooltip = 'Emote to play when this happens'
		})
		Lists[key] = AutoToxic:CreateTextList({
			Name = key == 'Troll' and 'Troll Replies' or label,
			Tooltip = key == 'Troll' and 'Replies to send, <obj> is the accuser\'s name' or 'One of these is picked at random, <obj> is the other player or team',
			Default = key == 'Troll' and {'mad cause bad | <obj>', 'skill issue <obj>', 'cry about it <obj>', 'not my fault youre bad', 'imagine losing to a "hacker" lol'} or nil,
			Darker = true,
			Visible = false
		})
		Delays[key] = AutoToxic:CreateSlider({
			Name = label..' Delay',
			Min = key == 'Troll' and 0.5 or 0,
			Max = 10,
			Default = key == 'Troll' and 1.5 or 0,
			Decimal = 10,
			Suffix = 's',
			Darker = true,
			Visible = false,
			Tooltip = 'How long to wait before acting, 0 for instant'
		})
		refresh(key)
	end

	GG = AutoToxic:CreateToggle({
		Name = 'AutoGG',
		Default = true,
		Tooltip = 'Says gg when the match ends, won or lost',
		Function = function(callback)
			if GGDelay then GGDelay.Object.Visible = callback end
		end
	})
	GGDelay = AutoToxic:CreateSlider({
		Name = 'AutoGG Delay',
		Min = 0,
		Max = 10,
		Default = 0,
		Decimal = 10,
		Suffix = 's',
		Darker = true,
		Tooltip = 'How long to wait before saying gg, 0 for instant'
	})
	GGDelay.Object.Visible = GG.Enabled
	event('Kill', 'Kill', 'When you kill someone')
	event('FinalKill', 'Final Kill', 'When you kill someone whose egg is gone')
	event('BedBreak', 'Egg Break', 'When you break an egg')
	event('BedDestroyed', 'Egg Destroyed', 'When your own egg is destroyed')
	event('Win', 'Win', 'When your team wins the match')
	event('Death', 'Death', 'When someone kills you')
	event('Troll', 'Troll', 'Replies when someone calls you a hacker or cheater in chat', function()
		TrollTriggers = AutoToxic:CreateTextList({
			Name = 'Troll Triggers',
			Tooltip = 'Phrases that trigger a reply, matched anywhere in their message',
			Default = {'hacker', 'hacks', 'hacking', 'hax', 'cheater', 'cheating', 'cheat', 'exploiter', 'exploiting', 'aimbot'},
			Darker = true,
			Visible = false
		})
	end)
end)


--@aether-file Utility/AutoWin.lua
run(function()
	local AutoWin
	local Eggs
	local EggHeight = {Object = {}, Value = 20}
	local Height
	local Notify
	local home
	local lastGround
	local target
	local egg
	local eggStarted = 0
	local oldSlot
	local lastStrike = 0
	local announced = false
	local view
	local skipped = setmetatable({}, {__mode = 'k'})
	local rayCheck = RaycastParams.new()
	rayCheck.FilterType = Enum.RaycastFilterType.Include

	local function onBlock(position, distance)
		local container = workspace:FindFirstChild('BlockContainer')
		if not container then return false end
		rayCheck.FilterDescendantsInstances = {container}
		return workspace:Raycast(position, Vector3.new(0, -distance, 0), rayCheck) ~= nil
	end

	local function moveTo(position)
		sendRoot(position)
	end

	local function hold(tool, slot)
		if store.hand ~= tool and slot and slot <= 7 then
			local current = skywars.Store:getState().ActiveSlot
			if current ~= slot then
				oldSlot = oldSlot or current
				skywars.HotbarController:setActiveSlot(slot)
			end
		end
		equip(tool)
	end

	local function stop(goHome)
		target = nil
		egg = nil
		view = nil
		store.autoWin = nil
		mergeRoot('AutoWin')
		if oldSlot then
			local slot = oldSlot
			oldSlot = nil
			if entitylib.isAlive and skywars.Store:getState().ActiveSlot ~= slot then
				skywars.HotbarController:setActiveSlot(slot)
			end
		end
		equip(nil)
		if goHome and home and entitylib.isAlive and not store.split and not outranked('autoWin') then
			moveTo(home)
		end
		home = nil
	end

	local function nextEgg(eggs, origin)
		local best, bestDistance
		for _, v in eggs do
			if v.PrimaryPart and (v:GetAttribute('Health') or 0) > 0 and v:GetAttribute('TeamId') ~= lplr:GetAttribute('TeamId') and (skipped[v] or 0) < tick() then
				local distance = (v.PrimaryPart.Position - origin).Magnitude
				if not bestDistance or distance < bestDistance then
					best, bestDistance = v, distance
				end
			end
		end
		return best
	end

	local function validTarget(ent)
		if not (ent and ent.Targetable and ent.RootPart and ent.RootPart.Parent and ent.Health > 0) or fallen(ent) then return false end
		return table.find(entitylib.List, ent) ~= nil
	end

	local function step(eggs, dt)
		if not entitylib.isAlive or outranked('autoWin') then
			target = nil
			egg = nil
			view = nil
			store.autoWin = nil
			mergeRoot('AutoWin')
			return
		end
		if skywars.Store:getState().GameState ~= 'InGame' then
			stop(true)
			announced = false
			return
		end

		local root = realRoot()
		if not home and entitylib.character.Humanoid.FloorMaterial ~= Enum.Material.Air and onBlock(bodyRoot().Position, entitylib.character.HipHeight + 3) then
			lastGround = bodyRoot().Position
		end

		if Eggs.Enabled then
			if egg and (not (egg.Parent and egg.PrimaryPart) or (egg:GetAttribute('Health') or 0) <= 0) then
				egg = nil
			end
			if egg and tick() - eggStarted > 8 then
				skipped[egg] = tick() + 15
				egg = nil
			end
			if not egg then
				egg = nextEgg(eggs, root.Position)
				eggStarted = tick()
			end
		else
			egg = nil
		end

		if not egg and not validTarget(target) then
			target = nil
			local nearest
			for _, ent in entitylib.List do
				if ent.Player and validTarget(ent) then
					local distance = (ent.RootPart.Position - root.Position).Magnitude
					if not nearest or distance < nearest then
						target, nearest = ent, distance
					end
				end
			end
		end

		if not egg and not target then
			if home then
				stop(true)
				if Notify.Enabled and not announced then
					announced = true
					notif('AutoWin', 'Nobody is left to fight.', 5)
				end
			end
			return
		end

		if not home then
			home = lastGround or bodyRoot().Position
			store.autoWin = true
			announced = false
		end
		store.noShoot = tick() + 1

		if egg then
			view = nil
			mergeRoot('AutoWin')
			local pick, sword = store.tools.pickaxe, store.tools.sword
			local position = egg.PrimaryPart.Position
			if pick then
				moveTo(position + Vector3.new(0, EggHeight.Value, 0))
				hold(pick, store.tools.pickaxeSlot)
				fireRemote('hitBlock', (position + Vector3.new(0, 1.5, 0)) // 1)
			elseif sword then
				moveTo(position + Vector3.new(0, math.min(EggHeight.Value, 14), 0))
				hold(sword, store.tools.swordSlot)
				if lastStrike < tick() then
					lastStrike = tick() + 0.05
					fireRemote('strikeEntity', egg)
				end
			end
			return
		end

		local sword = store.tools.sword
		if not sword then return end
		local goal = attachPosition(target, Height.Value)
		if splitRoot('AutoWin') then
			sendRoot(goal)
			local body = bodyRoot()
			local want = target.RootPart.Position + Vector3.new(0, Height.Value, 0)
			want = Vector3.new(want.X, math.max(want.Y, voidFloor()), want.Z)
			view = (view or body.Position):Lerp(want, 1 - math.exp(-(dt or 1 / 60) * 6))
			body.CFrame = CFrame.new(view) * (body.CFrame - body.CFrame.Position)
			body.AssemblyLinearVelocity = Vector3.zero
		else
			view = nil
			moveTo(goal)
		end
		hold(sword, store.tools.swordSlot)
		targetinfo.Targets[target] = tick() + 1
		if targetinfo.Focus then
			targetinfo.Focus[target] = tick() + 1
		end
		if strikeReady(target) then
			fireRemote('strike', target.Player)
		end
		for _, ent in entitylib.List do
			if ent ~= target and ent.Targetable and ent.Player and ent.RootPart and ent.Health > 0 and (ent.RootPart.Position - root.Position).Magnitude <= 17 and strikeReady(ent) then
				fireRemote('strike', ent.Player)
			end
		end
	end

	AutoWin = vape.Categories.Utility:CreateModule({
		Name = 'AutoWin',
		Function = function(callback)
			if callback then
				local eggs = collection('egg', AutoWin)
				AutoWin:Clean(entitylib.Events.LocalRemoved:Connect(function()
					target = nil
					egg = nil
					home = nil
					lastGround = nil
					oldSlot = nil
					view = nil
					store.autoWin = nil
				end))
				AutoWin:Clean(runService.Heartbeat:Connect(function(dt)
					step(eggs, dt)
				end))
			else
				stop(true)
			end
		end,
		Tooltip = 'Plays the match for you'
	})
	Eggs = AutoWin:CreateGroup({
		Name = 'Break eggs first',
		Default = true,
	})
	EggHeight = Eggs:CreateSlider({
		Name = 'Egg height',
		Min = 8,
		Max = 22,
		Default = 20,
		Darker = true,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end,
		Tooltip = 'How far above an egg you stay'
	})
	Height = AutoWin:CreateSlider({
		Name = 'Player height',
		Min = 0,
		Max = 17,
		Default = 15,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end,
		Tooltip = 'How far above the target you stay'
	})
	Notify = AutoWin:CreateToggle({
		Name = 'Notify',
		Default = true
	})
end)


--@aether-file Utility/GameStaller.lua
run(function()
	local GameStaller
	local Height
	local Hidden
	local Notify
	local home
	local announced = false

	local function stop()
		local position = home
		home = nil
		store.staller = nil
		if store.split then
			mergeRoot('GameStaller')
		elseif position and entitylib.isAlive then
			sendRoot(position)
		end
	end

	GameStaller = vape.Categories.Utility:CreateModule({
		Name = 'GameStaller',
		Function = function(callback)
			if callback then
				GameStaller:Clean(entitylib.Events.LocalRemoved:Connect(function()
					home = nil
					store.staller = nil
				end))
				GameStaller:Clean(runService.Heartbeat:Connect(function()
					if not entitylib.isAlive or skywars.Store:getState().GameState ~= 'InGame' then
						if home then
							stop()
						end
						announced = false
						return
					end
					if not home then
						home = bodyRoot().Position
					end
					if Hidden.Enabled then
						splitRoot('GameStaller')
					elseif store.split then
						mergeRoot('GameStaller')
					end
					store.staller = true
					sendRoot(Vector3.new(home.X, home.Y + Height.Value, home.Z))
					if Notify.Enabled and not announced then
						announced = true
						notif('GameStaller', 'Your hitbox is '..Height.Value..' studs above the map until the game ends.', 6)
					end
				end))
			else
				stop()
			end
		end,
		Tooltip = 'Keeps your hitbox far above the map'
	})
	Height = GameStaller:CreateSlider({
		Name = 'Height',
		Min = 200,
		Max = 5000,
		Default = 1500,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	Hidden = GameStaller:CreateToggle({
		Name = 'Keep my view',
		Default = true,
		Tooltip = 'Keeps your character and camera on the map'
	})
	Notify = GameStaller:CreateToggle({
		Name = 'Notify',
		Default = true
	})
end)


--@aether-file Utility/OpenShop.lua
run(function()
	local OpenShop
	local Shop
	local SCREENS = {
		Blacksmith = {'blacksmith-shop', 'blacksmith-shop-screen', 'BlacksmithShopScreen'},
		Wizard = {'wizard-shop', 'wizard-shop-screen', 'WizardShopScreen'}
	}

	local function getScreen(name)
		local path = SCREENS[name]
		local ok, screen = pcall(function()
			local module = lplr.PlayerScripts.TS.ui[path[1]][path[2]]
			if getloadedmodules and not table.find(getloadedmodules(), module) then return nil end
			return require(module)[path[3]]
		end)
		return ok and screen or nil
	end

	OpenShop = vape.Categories.Utility:CreateModule({
		Name = 'OpenShop',
		Function = function(callback)
			if callback then
				local controller = skywars.ScreenController
				local screen = getScreen(Shop.Value)
				if controller and screen then
					local ok, err = pcall(controller.open, controller, screen, {})
					if not ok then
						notif('OpenShop', 'The shop could not be opened: '..tostring(err), 6, 'warning')
					end
				else
					notif('OpenShop', 'The shop is only available during a match.', 5, 'warning')
				end
				task.defer(function()
					if OpenShop.Enabled then
						OpenShop:Toggle()
					end
				end)
			end
		end,
		Tooltip = 'Opens a shop from anywhere on the map'
	})
	Shop = OpenShop:CreateDropdown({
		Name = 'Shop',
		List = {'Blacksmith', 'Wizard'},
		Tooltip = 'Blacksmith - Blocks, gear and upgrades\nWizard - Team upgrades'
	})
end)


--@aether-file Utility/Scaffold.lua
run(function()
	local Scaffold
	local Expand
	local Tower
	local Downwards
	local Diagonal
	local LimitItem
	local adjacent, lastpos = {}, Vector3.zero

	for x = -3, 3, 3 do
		for y = -3, 3, 3 do
			for z = -3, 3, 3 do
				local vec = Vector3.new(x, y, z)
				if vec.Y ~= 0 and (vec.X ~= 0 or vec.Z ~= 0) then
					continue
				end

				if vec ~= Vector3.zero then
					table.insert(adjacent, vec)
				end
			end
		end
	end

	local function getBlocksInPoints(s, e)
		local list = {}
		for x = s.X, e.X, 3 do
			for y = s.Y, e.Y, 3 do
				for z = s.Z, e.Z, 3 do
					local vec = Vector3.new(x, y, z)
					if store.blocks[vec] then
						table.insert(list, vec)
					end
				end
			end
		end
		return list
	end

	local function roundPos(vec)
		return Vector3.new(math.round(vec.X / 3) * 3, math.round(vec.Y / 3) * 3, math.round(vec.Z / 3) * 3)
	end

	local function nearCorner(poscheck, pos)
		local startpos = poscheck - Vector3.new(3, 3, 3)
		local endpos = poscheck + Vector3.new(3, 3, 3)
		local check = poscheck + (pos - poscheck).Unit * 100
		if math.abs(check.Y - startpos.Y) > 3 then
			return Vector3.new(poscheck.X, math.clamp(check.Y, startpos.Y, endpos.Y), poscheck.Z)
		end

		return Vector3.new(math.clamp(check.X, startpos.X, endpos.X), math.clamp(check.Y, startpos.Y, endpos.Y), math.clamp(check.Z, startpos.Z, endpos.Z))
	end

	local function blockProximity(pos)
		local mag, returned = 60
		local tab = getBlocksInPoints(pos - Vector3.new(21, 21, 21), pos + Vector3.new(21, 21, 21))

		for _, v in tab do
			local blockpos = nearCorner(v, pos)
			local newmag = (pos - blockpos).Magnitude
			if newmag < mag then
				mag, returned = newmag, blockpos
			end
		end

		table.clear(tab)
		return returned
	end

	local function checkAdjacent(pos)
		for _, v in adjacent do
			if store.blocks[pos + v] then return true end
		end
		return false
	end

	local function getBlock()
		for slot, item in store.inventory do
			item = skywars.ItemMeta[item.Type]
			if item and item.Rewrite then return item, slot end
		end
	end

	Scaffold = vape.Categories.Utility:CreateModule({
		Name = 'Scaffold',
		Function = function(callback)
			if callback then
				repeat
					if entitylib.isAlive then
						local wool = (not LimitItem.Enabled) and getBlock() or store.hand.Rewrite and store.hand
						if wool then
							local root = bodyRoot()
							if Tower.Enabled and inputService:IsKeyDown(Enum.KeyCode.Space) and (not inputService:GetFocusedTextBox()) then
								root.Velocity = Vector3.new(root.Velocity.X, 38, root.Velocity.Z)
							end

							local switched = false
							for i = Expand.Value, 1, -1 do
								local currentpos = roundPos(root.Position - Vector3.new(0, entitylib.character.HipHeight + (Downwards.Enabled and inputService:IsKeyDown(Enum.KeyCode.LeftShift) and 4.5 or 1.5), 0) + entitylib.character.Humanoid.MoveDirection * (i * 3))
								if Diagonal.Enabled then
									if math.abs(math.round(math.deg(math.atan2(-entitylib.character.Humanoid.MoveDirection.X, -entitylib.character.Humanoid.MoveDirection.Z)) / 45) * 45) % 90 == 45 then
										local dt = (lastpos - currentpos)
										if ((dt.X == 0 and dt.Z ~= 0) or (dt.X ~= 0 and dt.Z == 0)) and ((lastpos - root.Position) * Vector3.new(1, 0, 1)).Magnitude < 2.5 then
											currentpos = lastpos
										end
									end
								end

								if not store.blocks[currentpos] then
									local blockpos = checkAdjacent(currentpos) and currentpos or blockProximity(currentpos)
									local block = blockpos and blockMeta(wool)
									if block then
										switched = true
										equip(wool)
										skywars.BlockController:placeBlock(blockpos, wool.Name, block, 0)
									end
								end
								lastpos = currentpos
							end
							if switched then
								equip(nil)
							end
						end
					end

					task.wait(0.03)
				until not Scaffold.Enabled
			end
		end,
		Tooltip = 'Places blocks under you as you walk'
	})
	Expand = Scaffold:CreateSlider({
		Name = 'Expand',
		Min = 1,
		Max = 6
	})
	Tower = Scaffold:CreateToggle({
		Name = 'Tower',
		Default = true
	})
	Downwards = Scaffold:CreateToggle({
		Name = 'Downwards',
		Default = true
	})
	Diagonal = Scaffold:CreateToggle({
		Name = 'Diagonal',
		Default = true
	})
	LimitItem = Scaffold:CreateToggle({Name = 'Limit to items'})
end)


--@aether-file Utility/ShopClicker.lua
run(function()
	local ShopClicker
	local HoldDelay
	local CPS
	local guiService = cloneref(game:GetService('GuiService'))
	local holding = false
	local clickThread
	local catalog

	local function items()
		if catalog then return catalog end
		local shop = skywars.Shop and skywars.Shop.Blacksmith
		if type(shop) ~= 'table' then return {} end
		catalog = {}
		for _, upgrade in shop.ItemUpgrades or {} do
			for _, item in upgrade.Items or {} do
				if item.ItemType then
					catalog[item.ItemType] = {Remote = 'purchaseItemUpgrade', Index = upgrade.ItemIndex, Item = item}
				end
			end
		end
		for _, item in shop.Items or {} do
			if item.ItemType then
				catalog[item.ItemType] = {Remote = 'purchaseItem', Index = item.ItemIndex, Item = item}
			end
		end
		return catalog
	end

	local function getHoveredItem()
		local list = items()
		local mouse = inputService:GetMouseLocation() - guiService:GetGuiInset()
		for _, v in lplr.PlayerGui:GetGuiObjectsAtPosition(mouse.X, mouse.Y) do
			local obj = v
			while obj and obj ~= lplr.PlayerGui do
				if list[obj.Name] and obj:FindFirstChild('ButtonClipping', true) then
					return obj.Name
				end
				obj = obj.Parent
			end
		end
		return nil
	end

	local function purchase(name)
		local entry = items()[name]
		if not (entry and entry.Index) then return end
		local currency = skywars.Store:getState().GameCurrency
		local have = currency and currency.Quantities and currency.Quantities[entry.Item.CurrencyType] or 0
		if entry.Item.Price and have < entry.Item.Price then return end
		fireRemote(entry.Remote, 'Blacksmith', entry.Index)
	end

	local function startClicking(name)
		if clickThread then
			task.cancel(clickThread)
		end
		clickThread = task.spawn(function()
			repeat
				if getHoveredItem() == name then
					purchase(name)
				end
				task.wait(1 / CPS.Value)
			until not holding
			clickThread = nil
		end)
	end

	ShopClicker = vape.Categories.Utility:CreateModule({
		Name = 'ShopClicker',
		Function = function(callback)
			if callback then
				ShopClicker:Clean(inputService.InputBegan:Connect(function(input)
					if input.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
					local name = getHoveredItem()
					if not name then return end

					holding = true
					task.delay(HoldDelay.Value, function()
						if holding and getHoveredItem() == name then
							startClicking(name)
						end
					end)
				end))

				ShopClicker:Clean(inputService.InputEnded:Connect(function(input)
					if input.UserInputType == Enum.UserInputType.MouseButton1 then
						holding = false
					end
				end))
			else
				holding = false
				if clickThread then
					task.cancel(clickThread)
					clickThread = nil
				end
			end
		end,
		Tooltip = 'Hold on a shop item to rapidly buy it'
	})
	HoldDelay = ShopClicker:CreateSlider({
		Name = 'Hold Delay',
		Min = 0,
		Max = 1,
		Default = 0.15,
		Decimal = 20,
		Suffix = 'seconds'
	})
	CPS = ShopClicker:CreateSlider({
		Name = 'CPS',
		Min = 1,
		Max = 20,
		Default = 20,
		Darker = true
	})
end)


--@aether-file World/Breaker.lua
run(function()
	local Breaker
	local Range
	local BreakerPart
	local BreakerBar
	local Teleport
	local Hover = {Object = {}, Value = 20}
	local trip, hop
	local skipped = setmetatable({}, {__mode = 'k'})
	local SERVER = 21

	local function endHop()
		if not hop then return end
		hop = nil
		if not trip then
			store.breakerTrip = nil
		end
		mergeRoot('Breaker')
	end

	local function hopTo(egg)
		if Teleport.Enabled or outranked('breakerTrip') or not splitRoot('Breaker') then
			endHop()
			return
		end
		hop = egg
		store.breakerTrip = true
		local height = store.hand.Pickaxe and Hover.Value or math.min(Hover.Value, 14)
		sendRoot(egg.PrimaryPart.Position + Vector3.new(0, height, 0))
	end

	local function endTrip(stay)
		local state = trip
		trip = nil
		store.breakerTrip = hop and true or nil
		if not state then return end
		if state.Switched then
			equip(nil)
		end
		if not stay and entitylib.isAlive and not store.split and not outranked('breakerTrip') then
			sendRoot(state.Home)
		end
	end

	local function nextEgg(eggs, origin)
		local best, bestDistance
		for _, v in eggs do
			if v.PrimaryPart and (v:GetAttribute('Health') or 0) > 0 and v:GetAttribute('TeamId') ~= lplr:GetAttribute('TeamId') and (skipped[v] or 0) < tick() then
				local distance = (v.PrimaryPart.Position - origin).Magnitude
				if not bestDistance or distance < bestDistance then
					best, bestDistance = v, distance
				end
			end
		end
		return best
	end

	local function teleportStep(eggs)
		if not Teleport.Enabled then
			endTrip()
			return
		end
		if not entitylib.isAlive or outranked('breakerTrip') then
			endTrip(true)
			return
		end
		local pick, sword = store.tools.pickaxe, store.tools.sword
		local tool = pick or sword
		if not tool then
			endTrip()
			return
		end
		local root = realRoot()
		if not trip then
			local egg = nextEgg(eggs, root.Position)
			if not egg then return end
			trip = {Home = bodyRoot().Position, Egg = egg, Started = tick(), Strike = 0}
			store.breakerTrip = true
		end

		local egg = trip.Egg
		if not (egg.Parent and egg.PrimaryPart) or (egg:GetAttribute('Health') or 0) <= 0 or tick() - trip.Started > 8 then
			if egg.Parent and (egg:GetAttribute('Health') or 0) > 0 then
				skipped[egg] = tick() + 20
			end
			egg = nextEgg(eggs, trip.Home)
			if not egg then
				endTrip()
				return
			end
			trip.Egg, trip.Started = egg, tick()
		end

		local position = egg.PrimaryPart.Position
		local height = pick and Hover.Value or math.min(Hover.Value, 14)
		sendRoot(position + Vector3.new(0, height, 0))
		store.noShoot = tick() + 1
		trip.Switched = true
		equip(tool)
		if pick then
			fireRemote('hitBlock', (position + Vector3.new(0, 1.5, 0)) // 1)
		elseif trip.Strike < tick() then
			trip.Strike = tick() + 0.1
			fireRemote('strikeEntity', egg)
		end
	end

	local function clean()
		if BreakerPart then
			BreakerPart:Destroy()
		end
		BreakerPart = nil
		BreakerBar = nil
	end

	local function customHealthbar(block, health, maxHealth, changeHealth)
		if not BreakerPart then
			local percent = math.clamp(health / maxHealth, 0, 1)
			local part = Instance.new('Part')
			part.Size = Vector3.one
			part.CFrame = block.PrimaryPart.CFrame
			part.Transparency = 1
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.Parent = workspace
			BreakerPart = part

			local billboard = Instance.new('BillboardGui')
			billboard.Size = UDim2.fromOffset(249, 102)
			billboard.StudsOffset = Vector3.new(0, 2.5, 0)
			billboard.Adornee = part
			billboard.MaxDistance = 40
			billboard.AlwaysOnTop = true
			billboard.Parent = part
			local frame = Instance.new('Frame')
			frame.Size = UDim2.fromOffset(160, 50)
			frame.Position = UDim2.fromOffset(44, 32)
			frame.BackgroundColor3 = Color3.new()
			frame.BackgroundTransparency = 0.5
			frame.Parent = billboard
			local corner = Instance.new('UICorner')
			corner.CornerRadius = UDim.new(0, 5)
			corner.Parent = frame
			local blur = Instance.new('ImageLabel')
			blur.Size = UDim2.new(1, 89, 1, 52)
			blur.Position = UDim2.fromOffset(-48, -31)
			blur.BackgroundTransparency = 1
			blur.Image = getcustomasset('CryonicClient/assets/new/blur.png')
			blur.ScaleType = Enum.ScaleType.Slice
			blur.SliceCenter = Rect.new(52, 31, 261, 502)
			blur.Parent = frame
			for i, textColor in {Color3.new(), color.Dark(uipallet.Text, 0.16)} do
				local label = Instance.new('TextLabel')
				label.Size = UDim2.fromOffset(145, 14)
				label.Position = UDim2.fromOffset(14 - i, 13 - i)
				label.BackgroundTransparency = 1
				label.Text = (block:GetAttribute('TeamId') or '')..' '..block.Name
				label.TextXAlignment = Enum.TextXAlignment.Left
				label.TextYAlignment = Enum.TextYAlignment.Top
				label.TextColor3 = textColor
				label.TextScaled = true
				label.Font = Enum.Font.Arial
				label.Parent = frame
			end
			local back = Instance.new('Frame')
			back.Size = UDim2.fromOffset(138, 4)
			back.Position = UDim2.fromOffset(12, 32)
			back.BackgroundColor3 = uipallet.Main
			back.BorderSizePixel = 0
			back.Parent = frame
			local backCorner = Instance.new('UICorner')
			backCorner.CornerRadius = UDim.new(1, 0)
			backCorner.Parent = back
			local bar = Instance.new('Frame')
			bar.Size = UDim2.fromScale(percent, 1)
			bar.BackgroundColor3 = Color3.fromHSV(math.clamp(percent / 2.5, 0, 1), 0.89, 0.75)
			bar.BorderSizePixel = 0
			bar.Parent = back
			local barCorner = Instance.new('UICorner')
			barCorner.CornerRadius = UDim.new(1, 0)
			barCorner.Parent = bar
			BreakerBar = bar

			task.delay(5, function()
				if BreakerPart == part then
					clean()
				end
			end)
		end

		local progress = math.clamp((health - changeHealth) / maxHealth, 0, 1)
		if progress == 0 then
			clean()
			return
		end

		if BreakerBar then
			tweenService:Create(BreakerBar, TweenInfo.new(0.3), {
				Size = UDim2.fromScale(progress, 1),
				BackgroundColor3 = Color3.fromHSV(math.clamp(progress / 2.5, 0, 1), 0.89, 0.75)
			}):Play()
		end
	end

	Breaker = vape.Categories.World:CreateModule({
		Name = 'Breaker',
		Function = function(callback)
			if callback then
				local eggs = collection('egg', Breaker)
				local currentblock
				local oldblockhealth = 0
				Breaker:Clean(entitylib.Events.LocalRemoved:Connect(function()
					trip = nil
					hop = nil
					store.breakerTrip = nil
				end))
				Breaker:Clean(runService.Heartbeat:Connect(function()
					teleportStep(eggs)
				end))

				repeat
					if entitylib.isAlive and store.hand then
						local localPosition = realRoot().Position
						local bodyPosition = bodyRoot().Position
						local far, farDistance
						for _, v in eggs do
							if v.PrimaryPart and (bodyPosition - v.PrimaryPart.Position).Magnitude < Range.Value then
								local hp = v:GetAttribute('Health') or 0
								if v:GetAttribute('TeamId') == lplr:GetAttribute('TeamId') then continue end
								if (localPosition - v.PrimaryPart.Position).Magnitude > SERVER then
									local distance = (bodyPosition - v.PrimaryPart.Position).Magnitude
									if hp > 0 and (v == hop or not farDistance or distance < farDistance) then
										far, farDistance = v, v == hop and 0 or distance
									end
									continue
								end
								if currentblock ~= v then
									oldblockhealth = hp
									currentblock = v
								end

								if hp ~= oldblockhealth then
									customHealthbar(v, oldblockhealth, 100, oldblockhealth - hp)
									oldblockhealth = hp
								end

								store.noShoot = tick() + 1
								if hp <= 0 then continue end

								if store.hand.Melee then
									fireRemote('strikeEntity', v)
								elseif store.hand.Pickaxe then
									fireRemote('hitBlock', (v.PrimaryPart.Position + Vector3.new(0, 1.5, 0)) // 1)
								end
							end
						end

						local target = hop and hop.PrimaryPart and (hop:GetAttribute('Health') or 0) > 0 and (bodyPosition - hop.PrimaryPart.Position).Magnitude < Range.Value and hop or far
						if target and (store.hand.Melee or store.hand.Pickaxe) then
							hopTo(target)
						else
							endHop()
						end
					else
						endHop()
					end

					task.wait(0.016)
				until not Breaker.Enabled
			else
				endHop()
				endTrip()
				clean()
			end
		end,
		Tooltip = 'Breaks eggs around you'
	})
	Range = Breaker:CreateSlider({
		Name = 'Break range',
		Min = 1,
		Max = 1000,
		Default = SERVER,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end,
		Tooltip = 'How far away a block can be mined'
	})
	Breaker:CreateButton({
		Name = 'Reset to default range',
		Tooltip = 'Sets the range back to the game\'s default',
		Function = function()
			Range:SetValue(SERVER)
		end
	})
	Teleport = Breaker:CreateGroup({
		Name = 'Teleport',
		Tooltip = 'Goes to enemy eggs across the map to mine them'
	})
	Hover = Teleport:CreateSlider({
		Name = 'Hover height',
		Min = 8,
		Max = 22,
		Default = 20,
		Darker = true,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end,
		Tooltip = 'How far above an egg you stay'
	})
end)


--@aether-file World/ChestSteal.lua
run(function()
	local ChestSteal
	local Range
	local Open
	local Delay = {}

	ChestSteal = vape.Categories.World:CreateModule({
		Name = 'ChestSteal',
		Function = function(callback)
			if callback then
				local chests = collection('block:chest', ChestSteal)
				local contents = remotes.chestContents and skywars.Remotes[remotes.chestContents]
				if not contents then
					notif('ChestSteal', 'The chest event was not found.', 8, 'warning')
					return
				end
				ChestSteal:Clean(contents:connect(function(chest, items)
					if Delay[chest] then return end

					for _, item in items do
						fireRemote('updateChest', chest, item.Type, -item.Quantity)
					end

					fireRemote('closeChest', chest)
					Delay[chest] = true
				end))

				repeat
					if entitylib.isAlive and not Open.Enabled then
						local localPosition = entitylib.character.RootPart.Position
						for _, v in chests do
							if v.PrimaryPart and (localPosition - v.PrimaryPart.Position).Magnitude <= Range.Value and not Delay[v] then
								fireRemote('openChest', v)
							end
						end
					end

					task.wait(0.1)
				until not ChestSteal.Enabled
			else
				table.clear(Delay)
			end
		end,
		Tooltip = 'Takes items from nearby chests'
	})
	Range = ChestSteal:CreateSlider({
		Name = 'Range',
		Min = 0,
		Max = 10,
		Default = 10,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	Open = ChestSteal:CreateToggle({Name = 'GUI Check'})
end)


--@aether-file World/EggProtector.lua
run(function()
	local EggProtector
	local Range
	local hop
	local pending, fails = {}, {}
	local LEGIT = 18
	local SERVER = 20
	local faces = {
		Vector3.new(3, 0, 0),
		Vector3.new(-3, 0, 0),
		Vector3.new(0, 0, 3),
		Vector3.new(0, 0, -3),
		Vector3.new(0, 3, 0)
	}

	local function release()
		hop = nil
		if store.eggProtector then
			store.eggProtector = nil
			equip(nil)
		end
		mergeRoot('EggProtector')
	end

	local function ownEgg(eggs)
		local team = lplr:GetAttribute('TeamId')
		for _, v in eggs do
			if v.PrimaryPart and v:GetAttribute('TeamId') == team and (v:GetAttribute('Health') or 0) > 0 then
				return v
			end
		end
	end

	local function eggCell(egg)
		local position = egg.PrimaryPart.Position + Vector3.new(0, 1.5, 0)
		return Vector3.new(math.round(position.X / 3) * 3, math.round(position.Y / 3) * 3, math.round(position.Z / 3) * 3)
	end

	local function getBlock()
		local best, bestTime
		for _, item in store.inventory do
			local meta = skywars.ItemMeta[item.Type]
			local block = (item.Quantity or 1) > 0 and blockMeta(meta)
			if block and not block.Block.CollectionTag and block.Block.BreakTime ~= math.huge and (not bestTime or block.Block.BreakTime > bestTime) then
				best, bestTime = meta, block.Block.BreakTime
			end
		end
		return best
	end

	local function exposed(cell)
		local open, waiting = nil, false
		for _, face in faces do
			local spot = cell + face
			if not store.blocks[spot] then
				if (pending[spot] or 0) > tick() then
					waiting = true
				elseif not open then
					open = spot
				end
			end
		end
		return open, waiting
	end

	local function canPlace(spot)
		local util = skywars.BlockUtil
		if not util then return true end
		local ok, result = pcall(function()
			return util.canPlace(spot) and util.hasAdjacentBlock(spot)
		end)
		return not ok or result
	end

	local function step(eggs)
		if not entitylib.isAlive or outranked('eggProtector') then
			release()
			return
		end
		local egg = ownEgg(eggs)
		if not egg then
			release()
			return
		end
		local cell = eggCell(egg)
		if (cell - bodyRoot().Position).Magnitude > Range.Value then
			release()
			return
		end
		local spot, waiting = exposed(cell)
		local item = spot and getBlock()
		if not item then
			if not waiting then
				release()
			elseif hop then
				sendRoot(hop.Spot)
			end
			return
		end

		if hop or (spot - realRoot().Position).Magnitude > SERVER then
			if not splitRoot('EggProtector') then return end
			store.eggProtector = true
			if not hop or hop.Cell ~= cell then
				hop = {Cell = cell, Spot = cell + Vector3.new(0, 9, 0), Since = tick()}
			end
			sendRoot(hop.Spot)
			if tick() - hop.Since < 0.4 then return end
		end
		if not canPlace(spot) then
			pending[spot] = tick() + 1
			return
		end

		equip(item)
		local id = skywars.InventoryController:registerItemPrediction(item.Name, -1)
		if id and id ~= '' then
			fireRemote('placeBlock', spot, 0, id)
		end
		equip(nil)
		fails[spot] = (fails[spot] or 0) + 1
		pending[spot] = tick() + (fails[spot] > 3 and 5 or 0.5)
		if fails[spot] > 3 then
			fails[spot] = nil
		end
	end

	EggProtector = vape.Categories.World:CreateModule({
		Name = 'EggProtector',
		Function = function(callback)
			if callback then
				local eggs = collection('egg', EggProtector)
				EggProtector:Clean(entitylib.Events.LocalRemoved:Connect(function()
					hop = nil
					store.eggProtector = nil
				end))
				repeat
					step(eggs)
					task.wait(0.05)
				until not EggProtector.Enabled
			else
				release()
				table.clear(pending)
				table.clear(fails)
			end
		end,
		Tooltip = 'Covers your egg with blocks whenever a side is open'
	})
	Range = EggProtector:CreateSlider({
		Name = 'Place range',
		Min = 1,
		Max = 1000,
		Default = LEGIT,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end,
		Tooltip = 'How far from your egg you can be'
	})
	EggProtector:CreateButton({
		Name = 'Reset to default range',
		Tooltip = 'Sets the range back to the game\'s default',
		Function = function()
			Range:SetValue(LEGIT)
		end
	})
end)


--@aether-file World/ItemCollector.lua
run(function()
	local ItemCollector
	local Range
	local Avoid
	local Dwell
	local Items
	local MinHealth
	local skipped = setmetatable({}, {__mode = 'k'})
	local visits = setmetatable({}, {__mode = 'k'})
	local allowed = {}

	local function enemyNear(position, distance)
		if distance <= 0 then return false end
		for _, ent in entitylib.List do
			if ent.Targetable and ent.RootPart and (ent.RootPart.Position - position).Magnitude < distance then
				return true
			end
		end
		return false
	end

	local function wanted(item)
		if not (item:IsA('Model') and item.PrimaryPart and item:IsDescendantOf(workspace)) then return false end
		if (skipped[item] or 0) > tick() then return false end
		return allowed[item.Name:lower()] == true
	end

	local function route(items, origin)
		local stops = {}
		table.clear(allowed)
		for _, name in Items.ListEnabled do
			allowed[name:lower()] = true
		end
		for _, item in items do
			if wanted(item) then
				local position = item.PrimaryPart.Position
				if (position - origin).Magnitude <= Range.Value and not enemyNear(position, Avoid.Value) then
					local pile
					for _, stop in stops do
						if (stop.Position - position).Magnitude < 6 then
							pile = stop
							break
						end
					end
					if pile then
						table.insert(pile.Items, item)
					else
						table.insert(stops, {Position = position, Items = {item}})
					end
				end
			end
		end

		local ordered, from = {}, origin
		while #stops > 0 do
			local best, bestDistance
			for index, stop in stops do
				local distance = (stop.Position - from).Magnitude
				if not bestDistance or distance < bestDistance then
					best, bestDistance = index, distance
				end
			end
			local stop = table.remove(stops, best)
			table.insert(ordered, stop)
			from = stop.Position
		end
		return ordered
	end

	local function ready()
		return ItemCollector.Enabled and entitylib.isAlive and not outranked('itemCollector') and (lplr:GetAttribute('Health') or 100) >= MinHealth.Value
	end

	ItemCollector = vape.Categories.World:CreateModule({
		Name = 'ItemCollector',
		Function = function(callback)
			if callback then
				local items = collection('item', ItemCollector)
				local idleSince = tick()
				repeat
					local stops = ready() and store.noShoot < tick() and route(items, bodyRoot().Position) or {}
					if #stops > 0 and splitRoot('ItemCollector') then
						idleSince = tick()
						for _, stop in stops do
							if not ready() then break end
							local started = tick()
							repeat
								sendRoot(stop.Position + Vector3.new(0, 2.5, 0))
								runService.Heartbeat:Wait()
							until tick() - started >= Dwell.Value or not ready()
							for _, item in stop.Items do
								visits[item] = (visits[item] or 0) + 1
								if visits[item] >= 4 then
									visits[item] = nil
									skipped[item] = tick() + 10
								end
							end
						end
					elseif tick() - idleSince > 1 then
						mergeRoot('ItemCollector')
					end
					task.wait(#stops > 0 and 0.05 or 0.25)
				until not ItemCollector.Enabled
			else
				mergeRoot('ItemCollector')
			end
		end,
		Tooltip = 'Picks up coins and items from anywhere on the map'
	})
	Range = ItemCollector:CreateSlider({
		Name = 'Range',
		Min = 10,
		Max = 1500,
		Default = 1500,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end
	})
	Avoid = ItemCollector:CreateSlider({
		Name = 'Avoid enemies',
		Min = 0,
		Max = 100,
		Default = 20,
		Suffix = function(val)
			return val == 1 and 'stud' or 'studs'
		end,
		Tooltip = 'Skips items with an enemy this close'
	})
	Dwell = ItemCollector:CreateSlider({
		Name = 'Time per pile',
		Min = 0.1,
		Max = 0.6,
		Default = 0.2,
		Decimal = 100,
		Suffix = 's',
		Tooltip = 'How long your hitbox waits on each pile'
	})
	MinHealth = ItemCollector:CreateSlider({
		Name = 'Min health',
		Min = 0,
		Max = 100,
		Default = 0,
		Suffix = 'hp'
	})
	Items = ItemCollector:CreateMultiDropdown({
		Name = 'Items',
		List = {'BronzeCoin', 'IronCoin', 'GoldCoin', 'Shard'},
		Default = {'BronzeCoin', 'IronCoin', 'GoldCoin', 'Shard'},
		Tooltip = 'The drops to pick up'
	})
end)

--@aether-file Inventory/FastConsume.lua
run(function()
    local FastConsume, HoldTime
    local current, controller, originalUse, useHook
    local function heldPowerUp()
        local name = heldName()
        local meta = name and skywars.ItemMeta[name]
        return meta and meta.PowerUp and name or nil
    end
    local function cancel()
        if current then current.Cancelled = true; current = nil end
    end
    local function commit(session)
        if current ~= session or session.Cancelled or not FastConsume.Enabled then return end
        if lplr.Character ~= session.Character or heldPowerUp() ~= session.Item then cancel(); return end
        current = nil
        store.powerUpConsume.Use(session.Item, 'FastConsume', FastConsume)
    end
    local function begin(name)
        name = name or heldPowerUp()
        if not FastConsume.Enabled or not name or current then return false end
        if not store.powerUpConsume.Ready(name) then return false end
        if store.consumeSession and (store.consumeSession.Phase == 'consuming' or store.consumeSession.Until > tick()) then return false end
        local session = {Item = name, Character = lplr.Character, Began = tick(), Hold = HoldTime.Value}
        current = session
        if session.Hold == 0 then commit(session)
        else FastConsume:Clean(task.delay(session.Hold, function() commit(session) end)) end
        return true
    end
    local function release()
        if not current then return end
        if tick() - current.Began >= current.Hold then commit(current) else cancel() end
    end
    local function trigger(input)
        return input.UserInputType == Enum.UserInputType.MouseButton1 or input.KeyCode == Enum.KeyCode.ButtonR2
    end
    FastConsume = vape.Categories.Inventory:CreateModule({
        Name = 'FastConsume',
        Function = function(enabled)
            if enabled then
                controller = skywars.PowerUpController
                if not controller or type(controller.usePowerUp) ~= 'function' then
                    notif('FastConsume', 'The SkyWars power-up controller is unavailable.', 5, 'warning')
                    FastConsume:Toggle()
                    return
                end
                originalUse = controller.usePowerUp
                local previousUse = originalUse
                useHook = function(self, ...)
                    if FastConsume.Enabled and heldPowerUp() then
                        if not inputService:GetFocusedTextBox() then begin() end
                        return
                    end
                    return previousUse(self, ...)
                end
                controller.usePowerUp = useHook
                FastConsume:Clean(inputService.InputBegan:Connect(function(input, processed)
                    if not processed and trigger(input) and not inputService:GetFocusedTextBox() then begin() end
                end))
                FastConsume:Clean(inputService.InputEnded:Connect(function(input)
                    if trigger(input) or input.UserInputType == Enum.UserInputType.Touch then release() end
                end))
                FastConsume:Clean(vapeEvents.InventoryAmountChanged.Event:Connect(function()
                    if current and heldPowerUp() ~= current.Item then cancel() end
                end))
                FastConsume:Clean(lplr.CharacterAdded:Connect(cancel))
            else
                cancel()
                if controller and controller.usePowerUp == useHook then controller.usePowerUp = originalUse end
                useHook, originalUse, controller = nil, nil, nil
            end
        end,
        Tooltip = 'Click once to use a SkyWars power-up without changing the selected slot. Hold time controls the activation press; server cooldowns still apply.'
    })
    FastConsume.BeginConsume, FastConsume.ReleaseConsume = begin, release
    HoldTime = FastConsume:CreateSlider({
        Name = 'Hold time', Min = 0, Max = 5, Default = 0, Decimal = 10, Suffix = ' seconds',
        Tooltip = '0 uses one click. Release before a longer hold finishes to cancel.'
    })
end)
