-- One shared-vertex torus mesh avoids overlapping segment/end-cap seams.
return function(meshAsset, thickness)
 thickness = thickness or 1
 local ring = game:GetService('AssetService'):CreateMeshPartAsync(Content.fromUri(meshAsset), {
  CollisionFidelity = Enum.CollisionFidelity.Box,
  RenderFidelity = Enum.RenderFidelity.Precise
 })
 ring.Name = 'MeowClientAuraRange'
 ring.Anchored, ring.CanCollide, ring.CanTouch, ring.CanQuery = true, false, false, false
 ring.CastShadow = false
 local displayRadius
 local circle = {}
 function circle:Hide()
  ring.Parent = nil
 end
 function circle:Update(position, radius, glow, transparency, color, dt)
  if not displayRadius then displayRadius = radius end
  displayRadius += (radius - displayRadius) * (1 - math.exp(-math.clamp(dt or 1 / 60, 0, 0.1) * 18))
  if math.abs(radius - displayRadius) < 0.001 then displayRadius = radius end
  -- Each thickness mesh has center-line radius one; size preserves the selected range.
  local diameter = displayRadius * (2 + 2 * thickness / 300)
  ring.Size = Vector3.new(diameter, 0.12 * thickness, diameter)
  ring.CFrame = CFrame.new(position)
  ring.Material = glow and Enum.Material.Neon or Enum.Material.SmoothPlastic
  -- Full-value Neon can clip toward white under the game's exposure/bloom.
  -- Scale RGB equally to keep the chosen hue and saturation intact.
  local brightness = glow and 0.55 or 1
  ring.Color = Color3.new(color.R * brightness, color.G * brightness, color.B * brightness)
  ring.Transparency = transparency
  ring.Parent = workspace.CurrentCamera or workspace
 end
 function circle:Destroy()
  ring:Destroy()
 end
 return circle
end
