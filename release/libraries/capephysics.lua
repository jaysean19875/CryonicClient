-- Independent Luau cloth-spine simulation, informed by WaveyCapes' movement and
-- constraint approach: https://github.com/tr7zw/WaveyCapes (not a Java port).
return function(count, height)
	local sim = {Count = count, Length = height / count, RenderAngles = {}, Roll = 0}
	local y, z, oldY, oldZ, angles, previousAngles = {}, {}, {}, {}, {}, {}
	local accumulator, time, roll, rollVelocity, previousRoll = 0, 0, 0, 0, 0
	local lastForward, lastVertical, acceleration, liftAcceleration = 0, 0, 0, 0
	local filteredForward, filteredSide, filteredTurn = 0, 0, 0
	local STEP, ITERATIONS = 1 / 60, 7
	local function finite(value)
		return type(value) == 'number' and value == value and math.abs(value) < math.huge and value or 0
	end
	function sim:Reset()
		accumulator, time, roll, rollVelocity, previousRoll = 0, 0, 0, 0, 0
		lastForward, lastVertical, acceleration, liftAcceleration = 0, 0, 0, 0
		filteredForward, filteredSide, filteredTurn = 0, 0, 0
		y[0], z[0], oldY[0], oldZ[0] = 0, 0, 0, 0
		for index = 1, count do
			local angle = 0.025
			y[index] = y[index - 1] + math.cos(angle) * self.Length
			z[index] = z[index - 1] + math.sin(angle) * self.Length
			oldY[index], oldZ[index] = y[index], z[index]
			angles[index], previousAngles[index], self.RenderAngles[index] = angle, angle, angle
		end
		self.Roll = 0
	end
	local function simulate(forward, vertical, side, turn)
		time += STEP
		previousRoll = roll
		local motion = math.min(math.abs(forward) / 28, 1)
		local targetRoll = math.clamp(-side * 0.006 - turn * 0.04, -0.18, 0.18)
			+ math.sin(time * 1.6) * (0.007 + motion * 0.01)
		rollVelocity = (rollVelocity + (targetRoll - roll) * 65 * STEP) * math.exp(-7 * STEP)
		roll = math.clamp(roll + rollVelocity * STEP, -0.22, 0.22)
		local drag = math.exp(-1.9 * STEP)
		local gravity = 18 + math.clamp(vertical * 0.12 + liftAcceleration * 0.08, -6, 10)
		local air = 1.5 + math.max(forward, 0) * 0.28 + math.clamp(acceleration * 0.065, -7, 12)
			+ math.clamp(-vertical * 0.12, 0, 5)
		for index = 1, count do
			previousAngles[index] = angles[index]
			local depth = index / count
			local wind = math.sin(time * (2.5 + motion) - depth * 5) * (1.2 + motion * 8) * (0.3 + depth * 0.7)
			local nextY = y[index] + (y[index] - oldY[index]) * drag + gravity * STEP * STEP
			local nextZ = z[index] + (z[index] - oldZ[index]) * drag + (air + wind) * STEP * STEP
			oldY[index], oldZ[index] = y[index], z[index]
			y[index], z[index] = nextY, math.max(0, nextZ)
		end
		-- Relax neighboring distances with a fixed iteration budget.
		for pass = 1, ITERATIONS do
			for offset = 1, count do
				local index = pass % 2 == 1 and offset or count - offset + 1
				local parent = index - 1
				local dy, dz = y[index] - y[parent], z[index] - z[parent]
				local distance = math.sqrt(dy * dy + dz * dz)
				if distance > 0.000001 then
					local correction = (distance - sim.Length) / distance
					local share = parent == 0 and 1 or 0.5
					y[index] -= dy * correction * share
					z[index] -= dz * correction * share
					if parent > 0 then
						y[parent] += dy * correction * 0.5
						z[parent] += dz * correction * 0.5
					end
				end
			end
		end
		-- Exact final lengths, a body plane and bounded bends prevent stretching,
		-- self-folding and sharp joints without Roblox physics/network ownership.
		-- The attachment stays fixed, but its first link flexes like a soft collar.
		local shoulder = 0.035 + motion * 0.07 + math.sin(time * (2.6 + motion)) * (0.018 + motion * 0.055)
		local prior = 0
		for index = 1, count do
			local angle = math.atan2(z[index] - z[index - 1], y[index] - y[index - 1])
			if index == 1 then angle = angles[1] + (shoulder - angles[1]) * (1 - math.exp(-6 * STEP)) end
			-- Projection can release stored motion abruptly after a target-facing snap.
			-- Bound angular travel per fixed step as well as neighboring curvature.
			angle = math.clamp(angle, angles[index] - STEP * 3.5, angles[index] + STEP * 3.5)
			angle = math.clamp(angle, math.max(0, prior - 0.18), math.min(1.18, prior + 0.18))
			y[index] = y[index - 1] + math.cos(angle) * sim.Length
			z[index] = z[index - 1] + math.sin(angle) * sim.Length
			angles[index], prior = angle, angle
		end
	end
	function sim:Update(dt, forward, vertical, side, turn)
		dt = finite(dt)
		forward, vertical, side, turn = finite(forward), finite(vertical), finite(side), finite(turn)
		forward, vertical, side, turn = math.clamp(forward, -50, 50), math.clamp(vertical, -70, 70), math.clamp(side, -50, 50), math.clamp(turn, -8, 8)
		if dt > 0.2 then
			self:Reset()
			lastForward, lastVertical = forward, vertical
			filteredForward, filteredSide, filteredTurn = forward, side, turn
			return self.RenderAngles, self.Roll
		end
		if dt <= 0 then return self.RenderAngles, self.Roll end
		-- Direct CFrame facing can flip local motion and angular velocity each frame.
		-- Filter the driving inputs before deriving acceleration or applying forces.
		local smooth = 1 - math.exp(-dt * 12)
		filteredForward += (forward - filteredForward) * smooth
		filteredSide += (side - filteredSide) * smooth
		filteredTurn += (turn - filteredTurn) * smooth
		forward, side, turn = filteredForward, filteredSide, filteredTurn
		acceleration += (math.clamp((forward - lastForward) / dt, -180, 180) - acceleration) * smooth
		liftAcceleration += (math.clamp((vertical - lastVertical) / dt, -180, 180) - liftAcceleration) * smooth
		lastForward, lastVertical = forward, vertical
		accumulator = math.min(accumulator + dt, STEP * 6)
		while accumulator >= STEP do
			simulate(forward, vertical, side, turn)
			accumulator -= STEP
		end
		local alpha = accumulator / STEP
		for index = 1, count do self.RenderAngles[index] = previousAngles[index] + (angles[index] - previousAngles[index]) * alpha end
		self.Roll = previousRoll + (roll - previousRoll) * alpha
		return self.RenderAngles, self.Roll
	end
	sim:Reset()
	return sim
end
