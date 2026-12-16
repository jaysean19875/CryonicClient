return function(source)
 if shared.MeowClientCloset then return nil end
	local loading = {Active = true, Progress = 0, Shown = 0, Stages = {}, Packs = {}, Sources = {}}
	local weights = {files = 0.15, sources = 0.2, gui = 0.1, modules = 0.5, config = 0.05}
	local gui, fill, logo, background, connection, center, limit, status, fallbackLogo
	local introBackdrop, introCorner, introFill
	local started = os.clock()
	local services = game:GetService('RunService')

	function loading:Status(action, path)
		if not self.Active then return end
		local name = path and path:gsub('\\', '/'):match('([^/]+)$')
		self.CurrentStatus = action..(name and (' '..name) or '')
		if status then status.Text = self.CurrentStatus end
	end

	function loading:Set(stage, done, total)
		if not self.Active or not weights[stage] then return end
		self.Stages[stage] = math.clamp(total > 0 and done / total or 1, 0, 1)
		local progress = 0
		for key, weight in weights do progress += (self.Stages[key] or 0) * weight end
		self.Progress = math.max(self.Progress, math.min(progress, 0.99))
	end

	function loading:Source(folder, done, total)
		self.Sources[folder] = {Done = done, Total = total}
		local completed, count = 0, 0
		for _, entry in self.Sources do completed += entry.Done; count += entry.Total end
		self:Set('sources', completed, count)
	end

	function loading:PlanPack(folder, names)
		local pack = self.Packs[folder] or {Names = {}, Done = {}}
		self.Packs[folder] = pack
		for _, name in names do pack.Names[name] = true end
	end

	function loading:UpdatePacks()
		local completed, count = 0, 0
		for _, pack in self.Packs do
			for name in pack.Names do
				count += 1
				if pack.Done[name] then completed += 1 end
			end
		end
		self:Set('modules', completed, count)
	end

	function loading:EnterFile(folder, name)
		local pack = self.Packs[folder]
		if not pack or not self.Active then return end
		if pack.Current then pack.Done[pack.Current] = true end
		pack.Current = name
		self:Status('Loading', name)
		self:UpdatePacks()
		local now = os.clock()
		if not self.LastYield or now - self.LastYield >= 1 / 60 then
			self.LastYield = now
			task.wait()
		end
	end

	function loading:EndPack(folder)
		local pack = self.Packs[folder]
		if not pack then return end
		for name in pack.Names do pack.Done[name] = true end
		pack.Current = nil
		self:UpdatePacks()
	end

	function loading:Destroy()
		if not self.Active then return end
		self.Active = false
		if connection then connection:Disconnect(); connection = nil end
		if gui then gui:Destroy(); gui = nil end
		if shared.MeowClientLoading == self then shared.MeowClientLoading = nil end
	end

	function loading:Finish()
		if not self.Active or self.Finishing then return end
		self.Finishing = true
		self:Status('Ready')
		self.Progress = 1
		task.delay(0.3, function()
			if not self.Active then return end
			self.Shown = 1
			if fill then fill.Size = UDim2.fromScale(1, 1) end
			self.FadeFrom = self.Opacity or 0
			self.FadeAt = os.clock()
			task.delay(0.25, function() self:Destroy() end)
		end)
	end

	function loading:Step(dt)
		if not self.Active then return end
		self.Shown += (self.Progress - self.Shown) * (1 - math.exp(-math.min(dt, 0.1) * 18))
		if fill then fill.Size = UDim2.fromScale(self.Shown, 1) end
		local now = os.clock()
		local opacity = self.FadeAt and (self.FadeFrom or 1) * math.clamp(1 - (now - self.FadeAt) / 0.25, 0, 1) or math.clamp((now - started) / 0.35, 0, 1)
		self.Opacity = opacity
		if background then background.BackgroundTransparency = 1 - opacity * 0.7 end
		if introBackdrop then introBackdrop.ImageTransparency = 1 - opacity * 0.85 end
		if introFill then introFill.ImageTransparency = 1 - opacity * 0.45 end
		if introCorner then introCorner.ImageTransparency = 1 - opacity end
		if logo then logo.ImageTransparency = 1 - opacity end
		if fallbackLogo then fallbackLogo.TextTransparency = 1 - opacity end
		if status then status.TextTransparency = 1 - opacity end
		if self.Track then self.Track.BackgroundTransparency = 1 - opacity * 0.8 end
		if fill then fill.BackgroundTransparency = 1 - opacity end
	end

	local ok, err = pcall(function()
		local player = game:GetService('Players').LocalPlayer
		assert(player, 'Local player is not ready')
		local parent = player:FindFirstChildOfClass('PlayerGui') or player:WaitForChild('PlayerGui', 30)
		assert(parent, 'PlayerGui is not ready')
		local body = source.Read('assets/new/CryonicClient logo.png')
		local assetPath = 'CryonicClient/assets/registered/loading-'..source.Hash(body)..'.png'
		local stagedOk = pcall(function()
			source.Ensure('CryonicClient/assets/registered')
			local ok, saved = pcall(readfile, assetPath)
			if not ok or saved ~= body then writefile(assetPath, body) end
		end)
		local asset = ''
		local loaders = {}
		if type(getcustomasset) == 'function' then table.insert(loaders, getcustomasset) end
		if type(getsynasset) == 'function' and getsynasset ~= getcustomasset then table.insert(loaders, getsynasset) end
		for _, loader in loaders do
			for _, path in stagedOk and {assetPath, 'CryonicClient/assets/new/CryonicClient logo.png'} or {'CryonicClient/assets/new/CryonicClient logo.png'} do
				local success, id = pcall(loader, path)
				if success and type(id) == 'string' and id ~= '' then asset = id; break end
			end
			if asset ~= '' then break end
		end

		-- Helper: stage an image from the source and register it with the executor,
		-- mirroring what the logo path above does. Returns '' if unavailable.
		local function resolveImage(rel)
			local okBody, imgBody = pcall(source.Read, rel)
			if not okBody or type(imgBody) ~= 'string' then return '' end
			local staged = 'CryonicClient/assets/registered/loading-'..source.Hash(imgBody)..'.png'
			local stageOk = pcall(function()
				source.Ensure('CryonicClient/assets/registered')
				local ok, saved = pcall(readfile, staged)
				if not ok or saved ~= imgBody then writefile(staged, imgBody) end
			end)
			local id = ''
			for _, loader in loaders do
				for _, path in stageOk and {staged, 'CryonicClient/'..rel} or {'CryonicClient/'..rel} do
					local success, result = pcall(loader, path)
					if success and type(result) == 'string' and result ~= '' then id = result; break end
				end
				if id ~= '' then break end
			end
			return id
		end
		local introImage = resolveImage('assets/new/cryonic-intro.png')
		local cornerImage = resolveImage('assets/new/cryonic-corner.png')

		gui = Instance.new('ScreenGui')
		gui.Name = 'MeowClientLoading'
		gui.IgnoreGuiInset = true
		gui.ResetOnSpawn = false
		gui.DisplayOrder = 10000
		gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
		background = Instance.new('Frame')
		background.Name = 'LoadingBackdrop'
		background.Size = UDim2.fromScale(1, 1)
		background.BorderSizePixel = 0
		background.BackgroundColor3 = Color3.new(0, 0, 0)
		background.BackgroundTransparency = 1
		background.Parent = gui

		-- Blurred backdrop: the intro art kept whole and centred behind the logo.
		-- ScaleType.Fit with a matching aspect keeps the whole character visible
		-- instead of cropping her to a screen-filling zoom. A soft blurred copy of
		-- the same art fills the remaining edges so the screen has no hard border.
		if introImage ~= '' then
			local fill = Instance.new('ImageLabel')
			fill.Name = 'IntroBackdropFill'
			fill.BackgroundTransparency = 1
			fill.Image = introImage
			fill.ScaleType = Enum.ScaleType.Crop
			fill.Size = UDim2.fromScale(1, 1)
			fill.ImageTransparency = 0.55
			fill.Parent = background
			fill.ZIndex = 0

			local backdrop = Instance.new('ImageLabel')
			backdrop.Name = 'IntroBackdrop'
			backdrop.BackgroundTransparency = 1
			backdrop.Image = introImage
			backdrop.ScaleType = Enum.ScaleType.Fit
			backdrop.AnchorPoint = Vector2.new(0.5, 0.5)
			backdrop.Position = UDim2.fromScale(0.5, 0.5)
			backdrop.Size = UDim2.fromScale(0.78, 0.78)
			backdrop.ImageTransparency = 0.15
			backdrop.Parent = background
			backdrop.ZIndex = 1

			local aspect = Instance.new('UIAspectRatioConstraint')
			aspect.AspectRatio = 1
			aspect.Parent = backdrop

			local blur = Instance.new('BlurEffect')
			blur.Size = 42
			blur.Parent = fill
			introBackdrop = backdrop
			introFill = fill
		end

		-- Top-right corner art, soft-edged mask baked into the PNG.
		if cornerImage ~= '' then
			local corner = Instance.new('ImageLabel')
			corner.Name = 'IntroCorner'
			corner.BackgroundTransparency = 1
			corner.Image = cornerImage
			corner.ScaleType = Enum.ScaleType.Fit
			corner.AnchorPoint = Vector2.new(1, 0)
			corner.Position = UDim2.new(1, -24, 0, 24)
			corner.Size = UDim2.new(0.2, 0, 0.3, 0)
			corner.ImageTransparency = 0
			corner.Parent = background
			introCorner = corner
		end

		center = Instance.new('Frame')
		center.AnchorPoint = Vector2.new(0.5, 0.5)
		center.Position = UDim2.fromScale(0.5, 0.5)
		center.Size = UDim2.new(0.55, 0, 0, 185)
		center.BackgroundTransparency = 1
		center.Parent = background
		limit = Instance.new('UISizeConstraint')
		limit.MaxSize = Vector2.new(660, 185)
		limit.Parent = center
		local aspect = Instance.new('UIAspectRatioConstraint')
		aspect.AspectRatio = 1142 / 321
		aspect.Parent = center
		logo = Instance.new('ImageLabel')
		logo.BackgroundTransparency = 1
		logo.Image = asset
		logo.ImageColor3 = Color3.new(1, 1, 1)
		logo.ImageTransparency = 1
		logo.ScaleType = Enum.ScaleType.Fit
		logo.Size = UDim2.fromScale(1, 266 / 321)
		logo.Parent = center
		if asset == '' then
			fallbackLogo = Instance.new('TextLabel')
			fallbackLogo.Name = 'FallbackLogo'
			fallbackLogo.BackgroundTransparency = 1
			fallbackLogo.Font = Enum.Font.GothamBold
			fallbackLogo.Text = 'Cryonic'
			fallbackLogo.TextColor3 = Color3.new(1, 1, 1)
			fallbackLogo.TextScaled = true
			fallbackLogo.TextTransparency = 1
			fallbackLogo.Size = UDim2.fromScale(1, 1)
			fallbackLogo.Parent = logo
		end
		local track = Instance.new('Frame')
		track.Position = UDim2.fromScale(0.1, 0.95)
		track.Size = UDim2.new(0.8, 0, 0, 5)
		track.BorderSizePixel = 0
		track.BackgroundColor3 = Color3.fromRGB(42, 48, 55)
		track.BackgroundTransparency = 1
		track.ClipsDescendants = true
		track.Parent = center
		loading.Track = track
		fill = Instance.new('Frame')
		fill.Size = UDim2.fromScale(0, 1)
		fill.BorderSizePixel = 0
		fill.BackgroundColor3 = Color3.fromRGB(115, 205, 255)
		fill.BackgroundTransparency = 1
		fill.Parent = track
		status = Instance.new('TextLabel')
		status.Name = 'DownloadStatus'
		status.BackgroundTransparency = 1
		status.Position = UDim2.new(0.1, 0, 0.95, 13)
		status.Size = UDim2.new(0.8, 0, 0, 22)
		status.Font = Enum.Font.Gotham
		status.TextSize = 14
		status.TextColor3 = Color3.fromRGB(215, 221, 230)
		status.TextTransparency = 1
		status.TextXAlignment = Enum.TextXAlignment.Center
		status.TextTruncate = Enum.TextTruncate.AtEnd
		status.RichText = false
		status.Text = 'Preparing Cryonic...'
		status.Parent = center
		gui.Parent = parent
		connection = services.RenderStepped:Connect(function(dt) loading:Step(dt) end)
	end)
	if not ok then
		warn('[Cryonic] Loading screen unavailable: '..tostring(err))
		loading:Destroy()
	end
	return loading
end
