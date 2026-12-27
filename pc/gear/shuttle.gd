extends Node3D
## The origin is 12.1 mm behind the tip of the cork. +Y points out of the nose.
## All sixteen feathers, the two ties, skin and green winding share one draw call.

const KIT = preload("res://gear/kit.res")
const Finish = preload("res://gear/finish.gdshader")
const Halo = preload("res://gear/halo.gdshader")
const TIP = .0121
const SKIRT = .07406
const SPAN = .06319
var feather := MeshInstance3D.new()
var contour := MeshInstance3D.new()

func _init() -> void:
	name = "Shuttle"
	feather.name = "FeathersAndCork"
	feather.mesh = KIT.get_item_mesh(KIT.find_item_by_name("quill"))
	var gloss := ShaderMaterial.new()
	gloss.shader = Finish
	gloss.set_shader_parameter("finish",6)
	feather.material_override = gloss
	feather.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(feather)
	contour.name = "DistanceContrast"
	contour.mesh = KIT.get_item_mesh(KIT.find_item_by_name("contour"))
	var film := ShaderMaterial.new()
	film.shader = Halo
	film.render_priority = 3
	contour.material_override = film
	contour.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	contour.extra_cull_margin = .06
	add_child(contour)

func set_contrast(enabled: bool) -> void:
	contour.visible = enabled
