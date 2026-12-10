extends RefCounted
## Turns the pack's matte atlas materials into glossy car paint: a lower roughness under a
## clear coat on the body (glass and trim come along, which reads as polished), satin rims,
## plain rubber on the tyres. Each surface gets its own copy so damage and lights stay per car.

const BODY_ROUGH := 0.42      # times the atlas roughness (0.4) -> ~0.17
const COAT := 0.7
const COAT_ROUGH := 0.06
const WHEEL_ROUGH := 0.85


## Walk a car model, replace each surface's material. Returns the lights materials.
static func apply(n: Node, lights: Array = []) -> Array:
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		var wheel := String(mi.name).begins_with("Wheel")
		for i in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(i)
			if not (m is StandardMaterial3D):
				continue
			var sm := (m as StandardMaterial3D).duplicate() as StandardMaterial3D
			var nm := String(m.resource_name).to_lower()
			sm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			if nm.contains("vinyl"):
				sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
				sm.alpha_scissor_threshold = 0.5
			if nm.contains("light"):
				sm.emission_enabled = true
				sm.emission_energy_multiplier = 0.6
				sm.roughness = 0.2
				lights.append(sm)
			elif wheel:
				sm.roughness = WHEEL_ROUGH
				sm.metallic = minf(sm.metallic, 0.8)
			else:
				sm.roughness = BODY_ROUGH if sm.roughness_texture else 0.2
				if sm.metallic_texture == null:
					sm.metallic = 0.15
				sm.metallic_specular = 0.6
				sm.clearcoat_enabled = true
				sm.clearcoat = COAT
				sm.clearcoat_roughness = COAT_ROUGH
			mi.set_surface_override_material(i, sm)
	for c in n.get_children():
		apply(c, lights)
	return lights
