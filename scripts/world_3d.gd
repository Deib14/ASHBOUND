extends Node2D
## HD-2D view: the 2D simulation remains authoritative; geometry, lights and billboards
## are rendered in a separate low-resolution Godot 3D viewport.
const SLOPE = 0.8660254038
const UNIT = 32.0
const SCREEN = Vector2(960,600)
const ATLAS = preload("res://art/actors.svg")
const NAMES = ["Vanguard","Nightblade","Arcanist","Warden","Templar","Hexbinder","Kael","Lysa","Mira","Orrin","wolf","bandit","wraith","sentinel","boss","shrine"]
var view: SubViewport
var screen: Sprite2D
var stage: Node3D
var camera: Camera3D
var geometry: SurfaceTool
var actor_nodes: Dictionary = {}
var lamps: Array[OmniLight3D] = []
var shadow_mesh: CylinderMesh
var shadow_material: StandardMaterial3D
var clock = 0.0

func _ready() -> void:
	z_index = -10
	view = SubViewport.new()
	view.size = Vector2i(480,300)
	view.own_world_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(view)
	screen = Sprite2D.new()
	screen.texture = view.get_texture()
	screen.centered = false
	screen.scale = Vector2(2,2)
	screen.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(screen)
	shadow_mesh = CylinderMesh.new()
	shadow_mesh.top_radius = 0.38
	shadow_mesh.bottom_radius = 0.38
	shadow_mesh.height = 0.012
	shadow_mesh.radial_segments = 12
	shadow_material = StandardMaterial3D.new()
	shadow_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shadow_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shadow_material.albedo_color = Color(0.06,0.08,0.09,0.40)

func world(p: Vector2) -> Vector3:
	return Vector3(p.x/UNIT,0,p.y/UNIT)

func project(p: Vector2,cam: Vector2) -> Vector2:
	return Vector2(p.x-cam.x,(p.y-cam.y)*SLOPE)

func unproject(p: Vector2,cam: Vector2) -> Vector2:
	return cam+Vector2(p.x,p.y/SLOPE)

func set_camera(cam: Vector2) -> void:
	if not is_instance_valid(camera):
		return
	var center = world(cam+Vector2(SCREEN.x/2,SCREEN.y/(2*SLOPE)))
	camera.position = center+Vector3(0,34.641016,20)
	camera.look_at(center,Vector3.UP)

func build(region: int,tilemap: TileMapLayer,sz: Vector2i,props: Array) -> void:
	if is_instance_valid(stage):
		view.remove_child(stage)
		stage.queue_free()
	actor_nodes.clear()
	lamps.clear()
	stage = Node3D.new()
	view.add_child(stage)
	var environment = WorldEnvironment.new()
	var env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#18232c") if region==2 else Color("#354a49")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#a3b2db") if region==2 else Color("#c3d5dc")
	env.ambient_light_energy = 0.60 if region==2 else 0.72
	environment.environment = env
	stage.add_child(environment)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = SCREEN.y/UNIT
	camera.near = 0.1
	camera.far = 100.0
	stage.add_child(camera)
	camera.make_current()
	set_camera(Vector2.ZERO)
	var sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52,-35,0)
	sun.light_color = Color("#c2c9ee") if region==2 else Color("#ffe2b0")
	sun.light_energy = 0.52 if region==2 else 1.12
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 55.0
	stage.add_child(sun)
	build_ground(tilemap,sz)
	geometry = SurfaceTool.new()
	geometry.begin(Mesh.PRIMITIVE_TRIANGLES)
	var local = RandomNumberGenerator.new()
	local.seed = 4730+region
	for entry in props:
		var p = world(entry[0])
		match entry[1]:
			"tree","tree_gold":
				tree(p,entry[1]=="tree_gold",local)
			"house","house_blue":
				house(p,entry[1]=="house_blue")
			"pillar":
				pillar(p)
			"rock":
				rock(p,local)
			"torch":
				torch(p,region)
			"crate":
				crate(p)
			"well":
				well(p)
			"flowers","grass":
				plants(p,entry[1]=="flowers",local)
			"bones":
				box_mesh(p+Vector3(0,0.045,0),Vector3(0.26,0.07,0.07),Color("#b8b3a5"))
				box_mesh(p+Vector3(0.13,0.05,0),Vector3(0.07,0.08,0.12),Color("#d2c6ac"))
	if not props.is_empty():
		var model = MeshInstance3D.new()
		model.mesh = geometry.commit()
		var material = StandardMaterial3D.new()
		material.vertex_color_use_as_albedo = true
		material.roughness = 1.0
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		model.material_override = material
		stage.add_child(model)
	# Dark surrounding ground prevents empty void at the map boundary.
	var outer = MeshInstance3D.new()
	var outer_plane = PlaneMesh.new()
	outer_plane.size = Vector2(110,110)
	outer.mesh = outer_plane
	outer.position = Vector3(sz.x*0.5,-0.08,sz.y*0.5)
	var outer_mat = StandardMaterial3D.new()
	outer_mat.albedo_color = Color("#222c36") if region==2 else Color("#34483e")
	outer_mat.roughness = 1.0
	outer.material_override = outer_mat
	stage.add_child(outer)

func build_ground(tilemap: TileMapLayer,sz: Vector2i) -> void:
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for y in range(sz.y):
		for x in range(sz.x):
			var c = tilemap.get_cell_atlas_coords(Vector2i(x,y))
			var u = (c.x*32.0+0.25)/512.0
			var u2 = (c.x*32.0+31.75)/512.0
			var v = 0.25/32.0
			var v2 = 31.75/32.0
			var points = [Vector3(x,0,y),Vector3(x+1,0,y),Vector3(x+1,0,y+1),Vector3(x,0,y+1)]
			var uv = [Vector2(u,v),Vector2(u2,v),Vector2(u2,v2),Vector2(u,v2)]
			for i in [0,1,2,0,2,3]:
				st.set_normal(Vector3.UP)
				st.set_uv(uv[i])
				st.add_vertex(points[i])
	var mesh = MeshInstance3D.new()
	mesh.mesh = st.commit()
	var mat = StandardMaterial3D.new()
	var atlas = tilemap.tile_set.get_source(0) as TileSetAtlasSource
	mat.albedo_texture = atlas.texture
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mat.roughness = 1.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.material_override = mat
	stage.add_child(mesh)

func triangle(a: Vector3,b: Vector3,c: Vector3,n: Vector3,color: Color) -> void:
	for v in [a,b,c]:
		geometry.set_normal(n)
		geometry.set_color(color)
		geometry.add_vertex(v)

func quad(a: Vector3,b: Vector3,c: Vector3,d: Vector3,n: Vector3,color: Color) -> void:
	triangle(a,b,c,n,color)
	triangle(a,c,d,n,color)

func box_mesh(p: Vector3,s: Vector3,color: Color) -> void:
	var h = s*0.5
	var a = p+Vector3(-h.x,-h.y,-h.z)
	var b = p+Vector3(h.x,-h.y,-h.z)
	var c = p+Vector3(h.x,-h.y,h.z)
	var d = p+Vector3(-h.x,-h.y,h.z)
	var e = a+Vector3(0,s.y,0)
	var f = b+Vector3(0,s.y,0)
	var g = c+Vector3(0,s.y,0)
	var j = d+Vector3(0,s.y,0)
	quad(a,e,f,b,Vector3.FORWARD,color.darkened(0.08))
	quad(d,c,g,j,Vector3.BACK,color)
	quad(a,d,j,e,Vector3.LEFT,color.darkened(0.06))
	quad(b,f,g,c,Vector3.RIGHT,color)
	quad(e,j,g,f,Vector3.UP,color.lightened(0.07))
	quad(a,b,c,d,Vector3.DOWN,color.darkened(0.20))

func crown(p: Vector3,r: float,h: float,c: Color) -> void:
	# Faceted tiered canopy, not flat foliage planes.
	for i in range(8):
		var a = i*TAU/8.0
		var b = (i+1)*TAU/8.0
		var ra = Vector3(cos(a),0,sin(a))
		var rb = Vector3(cos(b),0,sin(b))
		var low = p+Vector3(0,-h*0.45,0)
		var mid = p+Vector3(0,h*0.08,0)
		var high = p+Vector3(0,h*0.49,0)
		var n = (ra+rb).normalized()
		quad(low+ra*r*0.55,low+rb*r*0.55,mid+rb*r,mid+ra*r,n,c.darkened(0.19))
		quad(mid+ra*r,mid+rb*r,high+rb*r*0.58,high+ra*r*0.58,(n+Vector3.UP*0.75).normalized(),c)
		triangle(high,high+ra*r*0.58,high+rb*r*0.58,Vector3.UP,c.lightened(0.12))

func tree(p: Vector3,gold: bool,local: RandomNumberGenerator) -> void:
	var base = Color("#657345") if gold else Color("#3b654b")
	var trunk = Color("#73513c")
	var h = local.randf_range(2.75,3.40)
	box_mesh(p+Vector3(0,h*0.33,0),Vector3(0.28,h*0.66,0.30),trunk)
	box_mesh(p+Vector3(-0.2,0.14,0),Vector3(0.55,0.24,0.25),trunk.darkened(0.12))
	box_mesh(p+Vector3(0.10,0.5,0.12),Vector3(0.08,0.85,0.06),trunk.lightened(0.15))
	crown(p+Vector3(-0.43,h*0.67,0.13),0.67,0.94,base.darkened(0.07))
	crown(p+Vector3(0.45,h*0.72,-0.14),0.72,0.98,base)
	crown(p+Vector3(0,h*0.88,0.03),0.82,1.03,base.lightened(0.07))
	crown(p+Vector3(-0.13,h*1.03,-0.18),0.50,0.72,base.lightened(0.16))
	for i in range(8):
		var q = p+Vector3(local.randf_range(-0.55,0.55),h*0.83+local.randf_range(-0.25,0.25),local.randf_range(0.25,0.55))
		box_mesh(q,Vector3(0.19,0.12,0.18),base.lightened(local.randf_range(0.1,0.24)))

func house(p: Vector3,blue: bool) -> void:
	var plaster = Color("#bfae8f") if not blue else Color("#b2b6a8")
	var wood = Color("#614437")
	var roof = Color("#9c5c4e") if not blue else Color("#526c82")
	var depth = 2.0
	box_mesh(p+Vector3(0,0.14,-0.42),Vector3(3.0,0.28,depth),Color("#8d8c7e"))
	box_mesh(p+Vector3(0,0.97,-0.42),Vector3(2.84,1.45,depth-0.08),plaster)
	for x in [-1.32,-0.49,0.49,1.32]:
		box_mesh(p+Vector3(x,0.96,0.57),Vector3(0.11,1.52,0.10),wood)
	for y in [0.35,1.05,1.68]:
		box_mesh(p+Vector3(0,y,0.58),Vector3(2.85,0.10,0.11),wood)
	for x in [-1.30,1.30]:
		for z in [-1.29,-0.42,0.48]:
			box_mesh(p+Vector3(x,0.96,z),Vector3(0.12,1.53,0.12),wood)
	for x in [-0.87,0.87]:
		box_mesh(p+Vector3(x,1.04,0.64),Vector3(0.57,0.65,0.12),wood.darkened(0.20))
		box_mesh(p+Vector3(x,1.04,0.715),Vector3(0.43,0.48,0.05),Color("#dfb871"))
		box_mesh(p+Vector3(x,1.04,0.76),Vector3(0.055,0.51,0.06),wood)
		box_mesh(p+Vector3(x,1.04,0.76),Vector3(0.46,0.055,0.06),wood)
		box_mesh(p+Vector3(x,0.73,0.74),Vector3(0.66,0.09,0.22),Color("#a58b68"))
		for dx in [-0.34,0.34]:
			box_mesh(p+Vector3(x+dx,1.04,0.67),Vector3(0.12,0.60,0.09),roof.darkened(0.2))
	box_mesh(p+Vector3(0,0.66,0.64),Vector3(0.69,1.18,0.14),wood.darkened(0.25))
	box_mesh(p+Vector3(0,0.65,0.73),Vector3(0.53,1.07,0.08),Color("#8f653f"))
	for x in [-0.16,0,0.16]:
		box_mesh(p+Vector3(x,0.65,0.785),Vector3(0.025,1.00,0.025),wood)
	box_mesh(p+Vector3(0.17,0.65,0.81),Vector3(0.075,0.065,0.045),Color("#d6b26e"))
	box_mesh(p+Vector3(0,0.10,0.92),Vector3(0.94,0.20,0.64),Color("#a6a28c"))
	var z0 = -1.63
	var z1 = 0.82
	var half = 1.58
	var base_y = 1.70
	var peak_y = 2.63
	var left0 = p+Vector3(-half,base_y,z0)
	var left1 = p+Vector3(-half,base_y,z1)
	var right0 = p+Vector3(half,base_y,z0)
	var right1 = p+Vector3(half,base_y,z1)
	var top0 = p+Vector3(0,peak_y,z0)
	var top1 = p+Vector3(0,peak_y,z1)
	triangle(left1,right1,top1,Vector3.BACK,plaster.darkened(0.06))
	triangle(right0,left0,top0,Vector3.FORWARD,plaster)
	var nl = Vector3(-0.51,0.86,0)
	var nr = Vector3(0.51,0.86,0)
	quad(left0,top0,top1,left1,nl,roof)
	quad(top0,right0,right1,top1,nr,roof)
	# Raised, staggered shingle rows read clearly at low resolution.
	for side in [-1,1]:
		var normal = nl if side==-1 else nr
		for row in range(7):
			var x0 = side*(row/7.0)*half
			var x1 = side*((row+0.86)/7.0)*half
			var y0 = peak_y-absf(x0)/half*(peak_y-base_y)+0.035
			var y1 = peak_y-absf(x1)/half*(peak_y-base_y)+0.035
			for col in range(9):
				var za = z0+(col+0.10*(row%2))*(z1-z0)/9.0
				var zb = minf(z1,za+(z1-z0)/9.0*0.93)
				var tint = roof.lightened(0.035+0.06*((row+col)%3))
				quad(p+Vector3(x0,y0,za),p+Vector3(x1,y1,za),p+Vector3(x1,y1,zb),p+Vector3(x0,y0,zb),normal,tint)
	box_mesh(p+Vector3(0,peak_y, -0.4),Vector3(0.13,0.13,z1-z0+0.07),roof.darkened(0.18))
	box_mesh(p+Vector3(0.81,2.33,-0.95),Vector3(0.34,0.86,0.38),Color("#8a776b"))
	box_mesh(p+Vector3(0.81,2.81,-0.95),Vector3(0.43,0.14,0.46),Color("#574f4e"))

func pillar(p: Vector3) -> void:
	var c = Color("#888c95")
	box_mesh(p+Vector3(0,0.14,0),Vector3(0.94,0.28,0.94),c.darkened(0.18))
	box_mesh(p+Vector3(0,0.32,0),Vector3(0.77,0.15,0.77),c)
	for i in range(5):
		box_mesh(p+Vector3(0,0.49+i*0.36,0),Vector3(0.59,0.34,0.59),c.lightened(float(i%2)*0.04))
		box_mesh(p+Vector3(-0.18,0.49+i*0.36,0.30),Vector3(0.05,0.32,0.04),c.lightened(0.19))
	box_mesh(p+Vector3(0,2.19,0),Vector3(0.79,0.18,0.79),c)
	box_mesh(p+Vector3(0,2.34,0),Vector3(0.93,0.16,0.93),c.darkened(0.08))

func rock(p: Vector3,local: RandomNumberGenerator) -> void:
	var c = Color("#838980")
	crown(p+Vector3(0,0.30,0),0.52,0.55,c)
	crown(p+Vector3(0.29,0.18,0.17),0.23,0.28,c.darkened(0.12))
	box_mesh(p+Vector3(-0.16,0.28,0.34),Vector3(0.21,0.07,0.12),Color("#688152"))

func torch(p: Vector3,region: int) -> void:
	box_mesh(p+Vector3(0,0.08,0),Vector3(0.26,0.16,0.26),Color("#504239"))
	box_mesh(p+Vector3(0,0.62,0),Vector3(0.09,1.15,0.09),Color("#785a43"))
	box_mesh(p+Vector3(0,1.18,0),Vector3(0.25,0.13,0.25),Color("#5f5650"))
	var flame = MeshInstance3D.new()
	var shape = BoxMesh.new()
	shape.size = Vector3(0.16,0.29,0.16)
	flame.mesh = shape
	flame.position = p+Vector3(0,1.39,0)
	var mat = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color("#ffcf72")
	flame.material_override = mat
	stage.add_child(flame)
	if region==2:
		var lamp = OmniLight3D.new()
		lamp.position = p+Vector3(0,1.47,0)
		lamp.light_color = Color("#ffac54")
		lamp.light_energy = 1.5
		lamp.omni_range = 4.0
		stage.add_child(lamp)
		lamps.append(lamp)

func crate(p: Vector3) -> void:
	var wood = Color("#9a7249")
	box_mesh(p+Vector3(0,0.33,0),Vector3(0.68,0.66,0.65),wood)
	for x in [-0.27,0.27]:
		box_mesh(p+Vector3(x,0.33,0.34),Vector3(0.09,0.65,0.05),wood.darkened(0.27))
	for y in [0.08,0.57]:
		box_mesh(p+Vector3(0,y,0.34),Vector3(0.69,0.10,0.06),wood.darkened(0.21))
	for x in [-0.18,0,0.18]:
		box_mesh(p+Vector3(x,0.67,0),Vector3(0.025,0.015,0.64),wood.darkened(0.30))

func well(p: Vector3) -> void:
	var stone = Color("#8a928a")
	for i in range(12):
		var a = i*TAU/12
		var q = p+Vector3(cos(a)*0.45,0.32,sin(a)*0.45)
		box_mesh(q,Vector3(0.26,0.62,0.26),stone.lightened(float(i%3)*0.04))
		box_mesh(q+Vector3(0,0.36,0),Vector3(0.29,0.12,0.29),stone.lightened(0.18))
	box_mesh(p+Vector3(0,0.30,0),Vector3(0.66,0.03,0.66),Color("#426e78"))
	for x in [-0.51,0.51]:
		box_mesh(p+Vector3(x,0.94,0),Vector3(0.10,1.60,0.10),Color("#78523c"))
	box_mesh(p+Vector3(0,1.76,0),Vector3(1.28,0.13,0.52),Color("#7b5842"))
	box_mesh(p+Vector3(0,1.21,0),Vector3(0.035,0.82,0.035),Color("#c0aa7d"))

func plants(p: Vector3,flowers: bool,local: RandomNumberGenerator) -> void:
	for i in range(3 if not flowers else 5):
		var q = p+Vector3(local.randf_range(-0.30,0.30),0.1,local.randf_range(-0.26,0.26))
		var h = local.randf_range(0.10,0.24)
		box_mesh(q+Vector3(0,h*0.5-0.08,0),Vector3(0.045,h,0.045),Color("#75935b"))
		if flowers:
			box_mesh(q+Vector3(0,h-0.07,0),Vector3(0.12,0.075,0.12),Color("#d0b979") if i%2==0 else Color("#b89ccb"))

func sync(entries: Array,cam: Vector2,dt: float) -> void:
	if not is_instance_valid(stage):
		return
	clock += dt
	set_camera(cam)
	var seen = {}
	for entry in entries:
		var id: String = entry[0]
		var name_text: String = entry[1]
		var p: Vector2 = entry[2]
		var direction: int = entry[3]
		var frame: int = entry[4]
		var big: bool = entry[5]
		seen[id] = true
		var pair: Array
		if actor_nodes.has(id):
			pair = actor_nodes[id]
		else:
			var sprite = Sprite3D.new()
			sprite.texture = ATLAS
			sprite.region_enabled = true
			sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
			sprite.alpha_scissor_threshold = 0.45
			sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
			sprite.shaded = false
			sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			stage.add_child(sprite)
			var shadow = MeshInstance3D.new()
			shadow.mesh = shadow_mesh
			shadow.material_override = shadow_material
			shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			stage.add_child(shadow)
			pair = [sprite,shadow]
			actor_nodes[id] = pair
		var sp: Sprite3D = pair[0]
		var sh: MeshInstance3D = pair[1]
		var idx = NAMES.find(name_text)
		if idx<0:
			idx = NAMES.find("shrine")
		var scale_px = 1.65 if big else 1.15
		sp.pixel_size = scale_px/UNIT
		sp.region_rect = Rect2(frame*40,(idx*4+direction)*48,40,48)
		# Camera elevation is 60 degrees, so half the world height is visible.
		sp.position = world(p)+Vector3(0,19.0*scale_px/(UNIT*0.5),0)
		sh.position = world(p)+Vector3(0,0.025,0)
		sh.scale = Vector3(1.5,1,1.5) if big else Vector3.ONE
	for id in actor_nodes.keys():
		if not seen.has(id):
			for node in actor_nodes[id]:
				node.queue_free()
			actor_nodes.erase(id)
	for i in range(lamps.size()):
		lamps[i].light_energy = 1.35+sin(clock*5.0+i*1.7)*0.16
