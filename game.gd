extends Node2D
# Compact native Godot playtest. World, combat, input and rendering share one director.
const W = 960.0
const H = 600.0
const CELL = 32
const GOLD = Color("#e5c68a")
const INK = Color("#111b25")
const SAVE = "user://ashbound_playtest.json"
var data: Dictionary = {}
var state: Dictionary = {}
var zone: Dictionary = {}
var mode = "title"
var hero = Vector2.ZERO
var goal = Vector2.ZERO
var walking = false
var cam = Vector2.ZERO
var elapsed = 0.0
var attack_cd = 0.0
var guard = 0.0
var portal_cd = 0.0
var auto_save = 0.0
var cooldown = [0.0,0.0,0.0]
var foes: Array = []
var allies: Array = []
var npcs: Array = []
var blocks: Dictionary = {}
var decor: Array = []
var tiles: TileMapLayer
var grid = AStarGrid2D.new()
var buttons: Array = []
var target = -1
var notice = ""
var notice_time = 0.0
var dialog = ""
var stance = 0
var effects: Array = []
var rng = RandomNumberGenerator.new()
const ACTOR_NAMES = ["Vanguard","Nightblade","Arcanist","Warden","Templar","Hexbinder","Kael","Lysa","Mira","Orrin","wolf","bandit","wraith","sentinel","boss","shrine"]
const ACTOR_ATLAS = preload("res://art/actors.svg")
const ICON_ATLAS = preload("res://art/icons.svg")
const ICON_NAMES = ["attack","area","guard","burst","dash","heal","hp","mp","inventory","skills","stance","pause","interact"]
const PROPS = {
	"tree": preload("res://art/tree.svg"),
	"tree_gold": preload("res://art/tree_gold.svg"),
	"house": preload("res://art/house.svg"),
	"house_blue": preload("res://art/house_blue.svg"),
	"pillar": preload("res://art/pillar.svg"),
	"rock": preload("res://art/rock.svg"),
	"torch": preload("res://art/torch.svg"),
	"crate": preload("res://art/crate.svg"),
	"well": preload("res://art/well.svg"),
	"flowers": preload("res://art/flowers.svg")
}
const TERRAIN = [preload("res://art/terrain_village.svg"),preload("res://art/terrain_forest.svg"),preload("res://art/terrain_crypt.svg")]
var last_positions: Dictionary = {}
var directions: Dictionary = {}
var moving_actors: Dictionary = {}
var hero_strike = 0.0
var damage_texts: Array = []
const World3DView = preload("res://scripts/world_3d.gd")
var scene_view: World3DView
var pad_dir = Vector2.ZERO
var hud_areas: Array = []
var minimap: ImageTexture
var minimap_size = Vector2i.ZERO

func _ready() -> void:
	data = JSON.parse_string(FileAccess.get_file_as_string("res://data/content.json"))
	rng.randomize()
	tiles = TileMapLayer.new()
	tiles.z_index = -1
	tiles.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(tiles)
	tiles.hide()
	for a in [["left",KEY_A,KEY_LEFT],["right",KEY_D,KEY_RIGHT],["up",KEY_W,KEY_UP],["down",KEY_S,KEY_DOWN],["hit",KEY_SPACE]]:
		InputMap.add_action(a[0])
		for k in range(1,a.size()):
			var e = InputEventKey.new()
			e.physical_keycode = a[k]
			InputMap.action_add_event(a[0],e)
	scene_view = World3DView.new()
	add_child(scene_view)
	title_preview()
	queue_redraw()

func title_preview() -> void:
	make_tiles(0)
	var sz = Vector2i(36,23)
	var props: Array = []
	for y in range(sz.y):
		for x in range(sz.x):
			var road = absi(y-11)<=1 or absi(x-18)<=1
			tiles.set_cell(Vector2i(x,y),0,Vector2i((4 if road else 0)+(x+y)%4,0))
	for h in [[18,7,"house"],[24,8,"house_blue"],[29,13,"house"],[15,16,"house_blue"]]:
		props.append([pos(h[0],h[1]),h[2]])
	for x in range(2,35,2):
		props.append([pos(x,2),"tree_gold" if x%4==0 else "tree"])
		props.append([pos(x,21),"tree"])
	for t in [[19,13,"well"],[22,10,"torch"],[27,11,"crate"],[15,9,"tree_gold"],[32,9,"tree"],[31,17,"tree_gold"],[14,5,"tree"]]:
		props.append([pos(t[0],t[1]),t[2]])
	tiles.hide()
	scene_view.build(0,tiles,sz,props)
	scene_view.sync([["preview1","Vanguard",pos(21,11),0,0,false],["preview2","Warden",pos(22,12),0,0,false],["preview3","Arcanist",pos(20,12),0,0,false]],Vector2(135,0),0.0)

func cls() -> Dictionary:
	return data.classes[int(state.klass)]

func bonus(k: String) -> float:
	var v = 0.0
	for n in state.equipment.values():
		v += float(data.items[n][k])
	return v

func max_hp() -> float:
	return float(cls().hp) + (state.level-1)*18 + bonus("hp")

func max_mp() -> float:
	return float(cls().mp) + (state.level-1)*10

func power() -> float:
	return float(cls().atk) + (state.level-1)*4 + bonus("attack")

func tell(s: String) -> void:
	notice = s
	notice_time = 4.0

func new_game(i: int) -> void:
	state = {"version":1,"klass":i,"level":1,"xp":0,"gold":30,"hp":data.classes[i].hp,"mp":data.classes[i].mp,"potions":5,"mana":3,"quest":0,"kills":0,"region":0,"party":[],"dead":[],"items":["Travel blade","Travel coat"],"equipment":{"weapon":"Travel blade","armor":"Travel coat"},"ranks":[1,1,1],"points":0,"pos":[336,368]}
	start()

func start() -> void:
	cooldown = [0.0,0.0,0.0]
	guard = 0
	stance = 0
	mode = "play"
	load_zone(int(state.region),Vector2(state.pos[0],state.pos[1]))
	save_game()

func save_game() -> void:
	if state.is_empty() or state.hp <= 0:
		return
	state.pos = [hero.x,hero.y]
	var f = FileAccess.open(SAVE,FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(state))
		f.close()
	auto_save = 0

func resume_game() -> void:
	var value = JSON.parse_string(FileAccess.get_file_as_string(SAVE))
	if value is Dictionary and value.get("version") == 1 and value.has("klass") and value.has("pos"):
		state = value
		start()
	else:
		tell("Save unavailable.")

func pos(x: int,y: int) -> Vector2:
	return Vector2(x*CELL+16,y*CELL+16)

func cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x/CELL),floori(p.y/CELL))

func open_cell(p: Vector2) -> bool:
	var c = cell(p)
	return grid.is_in_boundsv(c) and not blocks.has(c)

func make_tiles(region: int) -> void:
	var atlas = TileSetAtlasSource.new()
	atlas.texture = TERRAIN[region]
	atlas.texture_region_size = Vector2i(32,32)
	for i in range(16):
		atlas.create_tile(Vector2i(i,0))
	var ts = TileSet.new()
	ts.tile_size = Vector2i(32,32)
	ts.add_source(atlas,0)
	tiles.clear()
	tiles.tile_set = ts

func add_prop(p: Vector2, kind: String, solid: bool = false) -> void:
	decor.append([p,kind])
	if solid:
		var c = cell(p)
		if grid.is_in_boundsv(c):
			blocks[c] = true
			grid.set_point_solid(c)

func house_at(x: int,y: int,blue: bool) -> void:
	var p = pos(x,y)
	decor.append([p,"house_blue" if blue else "house"])
	for yy in range(y-1,y+1):
		for xx in range(x-1,x+2):
			var c = Vector2i(xx,yy)
			if grid.is_in_boundsv(c):
				blocks[c] = true
				grid.set_point_solid(c)

func place_landmarks(region: int) -> void:
	if region==0:
		for h in [[6,6,false],[17,5,true],[25,7,false],[29,17,true],[5,18,true],[16,20,false]]:
			house_at(h[0],h[1],h[2])
		add_prop(pos(20,10),"well",true)
		for c in [[5,7],[18,6],[24,8],[28,18],[6,19]]:
			add_prop(pos(c[0],c[1]),"crate")
		for c in [[8,10],[15,12],[23,10],[30,12]]:
			add_prop(pos(c[0],c[1]),"torch")
	elif region==1:
		for c in [[6,12],[15,10],[23,12],[32,10],[39,12]]:
			add_prop(pos(c[0],c[1]),"rock")
		for c in [[5,10],[18,12],[28,10],[40,12]]:
			add_prop(pos(c[0],c[1]),"flowers")
	else:
		for x in [5,12,19,26,33]:
			for y in [9,13]:
				add_prop(pos(x,y),"torch")
		for c in [[8,8],[15,15],[24,7],[29,16]]:
			add_prop(pos(c[0],c[1]),"pillar",true)

func load_zone(region: int, spawn: Vector2) -> void:
	state.region = region
	zone = data.regions[region]
	hero = spawn
	walking = false
	target = -1
	portal_cd = 1.2
	foes.clear()
	allies.clear()
	npcs.clear()
	blocks.clear()
	decor.clear()
	effects.clear()
	damage_texts.clear()
	last_positions.clear()
	directions.clear()
	moving_actors.clear()
	make_tiles(region)
	var sz = Vector2i(int(zone["size"][0]),int(zone["size"][1]))
	grid.region = Rect2i(Vector2i.ZERO,sz)
	grid.cell_size = Vector2(32,32)
	grid.offset = Vector2(16,16)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	var local = RandomNumberGenerator.new()
	local.seed = 1000+region
	var protected: Array = []
	for e in zone.enemies:
		protected.append(pos(e[1],e[2]))
	for n in zone.npcs:
		protected.append(pos(n[2],n[3]))
	for p in zone.portals:
		protected.append(pos(p[0],p[1]))
	for y in range(sz.y):
		for x in range(sz.x):
			var c = Vector2i(x,y)
			var p = pos(x,y)
			var road = absi(y-11)<=1 or (region==0 and absi(x-13)<=1)
			var border = x==0 or y==0 or x==sz.x-1 or y==sz.y-1
			var safe = p.distance_to(spawn)<90
			for n in protected:
				if p.distance_to(n)<75:
					safe = true
			var wall = border or (not road and not safe and local.randf()<(0.13 if region!=0 else 0.075))
			var t = 1 if road else 0
			if wall:
				blocks[c] = true
				grid.set_point_solid(c)
				t = 2 if region==2 else 0
				decor.append([p, "pillar" if region==2 else ("tree_gold" if local.randf()<0.24 else "tree")])
			elif not road and local.randf()<0.18:
				decor.append([p,("flowers" if local.randf()<0.35 else "grass") if region!=2 else "bones"])
			tiles.set_cell(c,0,Vector2i(t*4+local.randi_range(0,3),0))
	place_landmarks(region)
	for i in range(zone.enemies.size()):
		var e = zone.enemies[i]
		var id = "%d:%d" % [region,i]
		if id in state.dead:
			continue
		var d = data.enemies[e[0]]
		foes.append({"kind":e[0],"id":id,"p":pos(e[1],e[2]),"hp":float(d.hp),"max":float(d.hp),"cd":0.0,"warn":0.0})
	for n in zone.npcs:
		if not n[0] in state.party:
			npcs.append({"name":n[0],"role":n[1],"p":pos(n[2],n[3])})
	for i in range(state.party.size()):
		allies.append({"name":state.party[i],"p":hero+Vector2(-32,32*i-16),"hp":115.0,"max":115.0,"cd":0.0})
	tiles.hide()
	scene_view.build(region,tiles,sz,decor)
	make_minimap(sz)
	tell(zone.name)
	camera_update()
	sync_world(0.0)

func camera_update() -> void:
	var sz = Vector2(zone["size"][0],zone["size"][1])*CELL
	cam = Vector2(clampf(hero.x-W/2,-64,maxf(-64,sz.x-W+64)),clampf(hero.y-300/World3DView.SLOPE,-80,maxf(-80,sz.y-H/World3DView.SLOPE+100)))
	scene_view.set_camera(cam)

func screen_point(p: Vector2) -> Vector2:
	return scene_view.project(p,cam)

func actor_frame(id: String) -> int:
	if id=="hero" and hero_strike>0:
		return 3
	if moving_actors.get(id,false):
		return 1+int(elapsed*8)%2
	return 0

func sync_world(dt: float) -> void:
	var entries = [["hero",cls().name,hero,int(directions.get("hero",0)),actor_frame("hero"),false]]
	for a in foes:
		if a.hp>0:
			entries.append([a.id,a.kind,a.p,int(directions.get(a.id,0)),actor_frame(a.id),a.kind=="boss"])
	for a in allies:
		if a.hp>0:
			entries.append([a.name,a.name,a.p,int(directions.get(a.name,0)),actor_frame(a.name),false])
	for n in npcs:
		entries.append([n.name,n.name if n.role!="shrine" else "shrine",n.p,0,0,false])
	scene_view.sync(entries,cam,dt)

func make_minimap(sz: Vector2i) -> void:
	minimap_size = sz
	var img = Image.create(sz.x,sz.y,false,Image.FORMAT_RGBA8)
	for y in range(sz.y):
		for x in range(sz.x):
			var c = Vector2i(x,y)
			var color = Color("#586e66") if state.region!=2 else Color("#606879")
			if blocks.has(c):
				color = Color("#283b3b") if state.region!=2 else Color("#303844")
			elif tiles.get_cell_atlas_coords(c).x/4>=1:
				color = Color("#9b885d") if state.region!=2 else Color("#8a8390")
			img.set_pixel(x,y,color)
	minimap = ImageTexture.create_from_image(img)

func step(p: Vector2,direction: Vector2,speed: float,dt: float) -> Vector2:
	var d = direction.normalized()*speed*dt
	var n = p+Vector2(d.x,0)
	if open_cell(n+Vector2(signf(d.x)*7,0)):
		p.x = n.x
	n = p+Vector2(0,d.y)
	if open_cell(n+Vector2(0,signf(d.y)*7)):
		p.y = n.y
	return p

func follow(p: Vector2,destination: Vector2,speed: float,dt: float) -> Vector2:
	if p.distance_to(destination)<8:
		return p
	var a = cell(p)
	var b = cell(destination)
	if not grid.is_in_boundsv(a) or not grid.is_in_boundsv(b) or blocks.has(b):
		return p
	var path = grid.get_point_path(a,b)
	var to = destination
	if path.size()>1:
		to = path[1]
	return step(p,to-p,speed,dt)

func nearest(p: Vector2,limit: float) -> int:
	var result = -1
	for i in range(foes.size()):
		var a = foes[i]
		if a.hp>0 and p.distance_to(a.p)<limit:
			result = i
			limit = p.distance_to(a.p)
	return result

func pick(reach: float) -> int:
	if target>=0 and target<foes.size() and foes[target].hp>0 and hero.distance_to(foes[target].p)<=reach:
		return target
	target = nearest(hero,reach)
	return target

func hit() -> void:
	if mode!="play" or attack_cd>0:
		return
	var i = pick(float(cls().reach)+15)
	if i<0:
		return
	attack_cd = 0.5
	hero_strike = 0.24
	damage(i,power()+rng.randi_range(-2,4))
	effects.append([foes[i].p,35.0,0.35,Color.WHEAT])

func reward(xp: int,gold: int) -> void:
	state.xp += xp
	state.gold += gold
	while state.xp>=70+(state.level-1)*50:
		state.xp -= 70+(state.level-1)*50
		state.level += 1
		state.points += 1
		state.hp = max_hp()
		state.mp = max_mp()
		tell("Level %d! Upgrade a skill [K]." % state.level)

func loot(n: String) -> void:
	if not n in state.items:
		state.items.append(n)
		tell("Loot acquired: "+n)

func damage(i: int,amount: float) -> void:
	var a = foes[i]
	if a.hp<=0:
		return
	a.hp = maxf(0,a.hp-int(amount))
	damage_texts.append([a.p, str(int(amount)), 0.8, Color.WHEAT])
	effects.append([a.p,20.0,0.3,Color.SALMON])
	if a.hp>0:
		return
	state.dead.append(a.id)
	var d = data.enemies[a.kind]
	tell(d.name+" defeated")
	if state.region==1:
		state.kills += 1
		if state.kills==2:
			loot("Embersteel blade")
		if state.kills==5:
			loot("Moonweave armor")
	if a.kind=="boss":
		loot("Warden blade")
		loot("Ashen sigil")
		state.quest = 3
		tell("The Warden falls. Return to Mira!")
	elif rng.randf()<0.3:
		state.potions += 1
	reward(int(d.xp),int(d.gold))
	save_game()

func cast(i: int) -> void:
	if mode!="play" or cooldown[i]>0:
		return
	var s = cls().skills[i]
	if state.mp<s[1]:
		tell("Not enough mana")
		return
	var foe = -1
	if s[3] in ["burst","dash"]:
		foe = pick(maxf(float(cls().reach)+45,140))
		if foe<0:
			tell("No enemy in range")
			return
	state.mp -= s[1]
	hero_strike = 0.28
	cooldown[i] = s[2]
	var rank = float(state.ranks[i])
	match s[3]:
		"heal":
			state.hp = minf(max_hp(),state.hp+40+rank*15)
			for a in allies:
				a.hp = minf(a.max,a.hp+40+rank*15)
		"guard":
			guard = 4+rank
		"area":
			var radius = 130.0 if cls().reach<100 else 180.0
			for j in range(foes.size()):
				if hero.distance_to(foes[j].p)<=radius:
					damage(j,power()*(1.5+rank*0.25))
			effects.append([hero,radius,0.4,Color(cls().color)])
		"burst","dash":
			if s[3]=="dash":
				var p = foes[foe].p+(hero-foes[foe].p).normalized()*30
				if open_cell(p):
					hero = p
			damage(foe,power()*(1.7+rank*0.35))
	tell(s[0])
	effects.append([hero,55.0,0.4,Color(cls().color)])

func potion(mana: bool) -> void:
	if mana and state.mana>0 and state.mp<max_mp():
		state.mana -= 1
		state.mp = minf(max_mp(),state.mp+65)
	elif not mana and state.potions>0 and state.hp<max_hp():
		state.potions -= 1
		state.hp = minf(max_hp(),state.hp+85)

func hurt(amount: float) -> void:
	var d = maxf(1,amount-float(cls()["def"])-(state.level-1)*2-bonus("defense"))
	if guard>0:
		d *= 0.35
	state.hp = maxf(0,state.hp-maxi(1,int(d)))
	damage_texts.append([hero,"-"+str(maxi(1,int(d))),0.8,Color.SALMON])
	if state.hp<=0:
		mode = "death"

func _physics_process(dt: float) -> void:
	elapsed += dt
	hero_strike = maxf(0,hero_strike-dt)
	for i in range(damage_texts.size()-1,-1,-1):
		damage_texts[i][2] -= dt
		if damage_texts[i][2]<=0:
			damage_texts.remove_at(i)
	notice_time -= dt
	for i in range(effects.size()-1,-1,-1):
		effects[i][2] -= dt
		if effects[i][2]<=0:
			effects.remove_at(i)
	if mode=="play":
		attack_cd = maxf(0,attack_cd-dt)
		guard = maxf(0,guard-dt)
		portal_cd = maxf(0,portal_cd-dt)
		for i in range(3):
			cooldown[i] = maxf(0,cooldown[i]-dt)
		state.mp = minf(max_mp(),state.mp+dt*3.8)
		var d = Input.get_vector("left","right","up","down")+pad_dir
		if d.length()>0.1:
			walking = false
			hero = step(hero,d,cls().speed,dt)
		elif walking:
			hero = follow(hero,goal,cls().speed,dt)
			if hero.distance_to(goal)<10:
				walking = false
		if Input.is_action_pressed("hit"):
			hit()
		for i in range(allies.size()):
			var a = allies[i]
			a.cd = maxf(0,a.cd-dt)
			if a.hp<=0:
				continue
			if a.p.distance_to(hero)>310:
				a.p = hero
			var foe = nearest(hero,250 if stance==1 else 160) if stance!=2 else -1
			if a.name=="Lysa" and state.hp<max_hp()*0.75 and a.cd<=0:
				state.hp = minf(max_hp(),state.hp+26+state.level*4)
				a.cd = 5.0
			elif foe>=0:
				var reach = 125 if a.name=="Lysa" else 46
				if a.p.distance_to(foes[foe].p)<reach:
					if a.cd<=0:
						damage(foe,11+state.level*3)
						a.cd = 1.2
				else:
					a.p = follow(a.p,foes[foe].p,135,dt)
			else:
				a.p = follow(a.p,hero+Vector2(-32,32*i-16),155,dt)
		for a in foes:
			if a.hp<=0:
				continue
			var e = data.enemies[a.kind]
			a.cd = maxf(0,a.cd-dt)
			if a.warn>0:
				a.warn -= dt
				if a.warn<=0:
					if hero.distance_to(a.p)<112:
						hurt(42)
					a.cd = 2.6
				continue
			var dist = a.p.distance_to(hero)
			if dist<250:
				if dist>e.reach:
					a.p = follow(a.p,hero,e.speed,dt)
				elif a.cd<=0:
					if a.kind=="boss" and rng.randf()<0.55:
						a.warn = 1.0
					else:
						hurt(e.atk)
						a.cd = 1.3
			if mode=="death":
				break
		if mode=="play":
			for p in zone.portals:
				if portal_cd<=0 and hero.distance_to(pos(p[0],p[1]))<24:
					if state.quest<p[5]:
						tell("The crypt is sealed. Speak to Mira.")
						portal_cd = 2
					else:
						load_zone(p[2],pos(p[3],p[4]))
						save_game()
						break
			auto_save += dt
			if auto_save>25:
				save_game()
		camera_update()
		track_actor("hero",hero)
		for a in foes:
			track_actor(a.id,a.p)
		for a in allies:
			track_actor(a.name,a.p)
		sync_world(dt)
	queue_redraw()

func interact() -> void:
	var closest = {}
	var dist = 95.0
	for n in npcs:
		if hero.distance_to(n.p)<dist:
			closest = n
			dist = hero.distance_to(n.p)
	if closest.is_empty():
		tell("Approach a character or shrine.")
		return
	match closest.role:
		"quest":
			match int(state.quest):
				0:
					state.quest = 1
					dialog = "Mira: Clear five creatures from Mourningwood. Recruit Kael and Lysa before leaving."
				1:
					if state.kills>=5:
						state.quest = 2
						state.potions += 3
						state.gold += 35
						dialog = "Mira: The crypt is unsealed. Find the Hollow Warden."
					else:
						dialog = "Mira: The road is still unsafe. Defeated %d / 5." % state.kills
				2:
					dialog = "Mira: Follow the eastern road to the crypt."
				3:
					state.quest = 4
					reward(120,75)
					dialog = "Mira: The oath is restored. Briarwatch has its dawn!"
				_:
					dialog = "Mira: Thank you, Ashbound."
			mode = "dialog"
		"recruit":
			state.party.append(closest.name)
			allies.append({"name":closest.name,"p":closest.p,"hp":115.0,"max":115.0,"cd":0.0})
			npcs.erase(closest)
			dialog = closest.name+": I will stand with you."
			mode = "dialog"
		"shrine":
			state.hp = max_hp()
			state.mp = max_mp()
			for a in allies:
				a.hp = a.max
			tell("The shrine restores your party.")
		"shop":
			mode = "shop"
	save_game()

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_LEFT:
		if not e.pressed:
			pad_dir = Vector2.ZERO
			return
		for b in buttons:
			if b[0].has_point(e.position):
				act(b[1])
				return
		for r in hud_areas:
			if r.has_point(e.position):
				return
		if mode=="play":
			var p = scene_view.unproject(e.position,cam)
			var foe = -1
			var best = 35.0
			for i in range(foes.size()):
				if foes[i].hp>0:
					var d = e.position.distance_to(screen_point(foes[i].p)-Vector2(0,24))
					if d<best:
						best = d
						foe = i
			if foe>=0:
				target = foe
				goal = foes[foe].p
			else:
				goal = p
				for n in npcs:
					if e.position.distance_to(screen_point(n.p)-Vector2(0,20))<26:
						if hero.distance_to(n.p)<95:
							interact()
							return
						goal = n.p
						break
			walking = open_cell(goal)
	elif e is InputEventKey and e.pressed and not e.echo:
		if e.keycode==KEY_ESCAPE:
			pad_dir = Vector2.ZERO
			if mode=="play":
				mode = "pause"
			elif not mode in ["title","class","death"]:
				mode = "play"
			elif mode=="class":
				mode = "title"
			return
		if mode!="play":
			return
		match e.keycode:
			KEY_E: interact()
			KEY_1: cast(0)
			KEY_2: cast(1)
			KEY_3: cast(2)
			KEY_Q: potion(false)
			KEY_R: potion(true)
			KEY_I: mode = "inventory"
			KEY_K: mode = "skills"
			KEY_J: mode = "journal"
			KEY_T: stance = (stance+1)%3
			KEY_F5: save_game()

func act(action: String) -> void:
	if action.begins_with("move:"):
		pad_dir = [Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN][int(action.get_slice(":",1))]
		walking = false
		return
	pad_dir = Vector2.ZERO
	if action.begins_with("class:"):
		new_game(int(action.get_slice(":",1)))
	elif action.begins_with("skill:"):
		cast(int(action.get_slice(":",1)))
	elif action.begins_with("equip:"):
		var n = action.substr(6)
		state.equipment[data.items[n].slot] = n
		state.hp = minf(state.hp,max_hp())
		save_game()
	elif action.begins_with("rank:"):
		var i = int(action.get_slice(":",1))
		if state.points>0 and state.ranks[i]<5:
			state.points -= 1
			state.ranks[i] += 1
			save_game()
	else:
		match action:
			"new": mode = "class"
			"continue": resume_game()
			"play": mode = "play"
			"title":
				if mode=="pause":
					save_game()
				mode = "title"
				title_preview()
			"attack": hit()
			"heal": potion(false)
			"mana": potion(true)
			"interact": interact()
			"inventory": mode = "inventory"
			"skills": mode = "skills"
			"journal": mode = "journal"
			"stance": stance = (stance+1)%3
			"pause": mode = "pause"
			"buy":
				if state.gold>=12:
					state.gold -= 12
					state.potions += 1
					save_game()
			"recover":
				state.hp = max_hp()
				state.mp = max_mp()
				state.gold = maxf(0,state.gold-10)
				mode = "play"
				load_zone(0,pos(10,11))
				save_game()

func box(x: float,y: float,w: float,h: float,c: Color) -> void:
	draw_rect(Rect2(x,y,w,h),c)

func text_at(p: Vector2,s: String,size: int=15,c: Color=Color.WHITE) -> void:
	draw_string(ThemeDB.fallback_font,p,s,HORIZONTAL_ALIGNMENT_LEFT,-1,size,c)

func button(x: float,y: float,w: float,h: float,label: String,action: String) -> void:
	var r = Rect2(x,y,w,h)
	draw_rect(r,Color("#302c2a"))
	draw_rect(Rect2(x+2,y+2,w-4,h-4),Color("#25343a"))
	draw_rect(Rect2(x+3,y+3,w-6,3),Color("#53605c"))
	draw_rect(r,Color("#977e53"),false,1)
	draw_rect(Rect2(x+3,y+3,w-6,h-6),Color("#665941"),false,1)
	var icon_name = action
	if action.begins_with("skill:") and not state.is_empty():
		icon_name = cls().skills[int(action.get_slice(":",1))][3]
	elif action=="heal":
		icon_name = "hp"
	elif action=="mana":
		icon_name = "mp"
	var idx = ICON_NAMES.find(icon_name)
	var left = x+9
	if idx>=0 and h>=36:
		draw_texture_rect_region(ICON_ATLAS,Rect2(x+5,y+9,24,24),Rect2(idx*32,0,32,32))
		left = x+33
	var font_size = 13 if idx>=0 else 14
	var font = ThemeDB.fallback_font
	while font_size>9 and font.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size).x>w-(left-x)-5:
		font_size -= 1
	text_at(Vector2(left,y+h/2+5),label,font_size,GOLD)
	buttons.append([r,action])

func bar(p: Vector2,w: float,h: float,v: float,m: float,c: Color) -> void:
	box(p.x-1,p.y-1,w+2,h+2,Color("#a58b58"))
	box(p.x,p.y,w,h,Color("#171d25"))
	var fill = w*clampf(v/maxf(1,m),0,1)
	box(p.x,p.y,fill,h,c.darkened(0.23))
	box(p.x,p.y+1,fill,h*0.44,c.lightened(0.15))

func track_actor(id: String,p: Vector2) -> void:
	var previous: Vector2 = last_positions.get(id,p)
	var d = p-previous
	moving_actors[id] = d.length()>0.2
	if d.length()>0.2:
		if absf(d.x)>absf(d.y):
			directions[id] = 1 if d.x<0 else 2
		else:
			directions[id] = 3 if d.y<0 else 0
	last_positions[id] = p

func sprite(p: Vector2,name_text: String,is_boss: bool=false,id: String="") -> void:
	var idx = ACTOR_NAMES.find(name_text)
	if idx<0:
		idx = ACTOR_NAMES.find("shrine")
	var direction = int(directions.get(id,0))
	var frame = 0
	if moving_actors.get(id,false):
		frame = 1+int(elapsed*8)%2
	if id=="hero" and hero_strike>0:
		frame = 3
	var s = 1.65 if is_boss else 1.15
	var dst = Rect2(p.x-20*s,p.y-43*s,40*s,48*s)
	draw_texture_rect_region(ACTOR_ATLAS,dst,Rect2(frame*40,(idx*4+direction)*48,40,48))

func prop(p: Vector2,kind: String) -> void:
	if PROPS.has(kind):
		var tex: Texture2D = PROPS[kind]
		var sz = tex.get_size()
		draw_texture(tex,p-Vector2(sz.x/2,sz.y-5))
	elif kind=="grass":
		for i in range(4):
			box(p.x-6+i*4,p.y-4-i%2*3,2,5,Color("#71925b"))
	elif kind=="bones":
		box(p.x-5,p.y-1,12,3,Color("#b4b09e"))
		box(p.x-7,p.y-3,4,7,Color("#a29f90"))
		box(p.x+6,p.y-3,4,7,Color("#a29f90"))

func panel_frame(r: Rect2) -> void:
	draw_rect(r,Color("#151e25"))
	draw_rect(r,Color("#aa8b59"),false,2)
	draw_rect(r.grow(-4),Color("#67583e"),false,1)
	for x in [r.position.x+4,r.end.x-9]:
		for y in [r.position.y+4,r.end.y-9]:
			box(x,y,5,5,Color("#c6a36a"))

func torch_glow(p: Vector2) -> void:
	for i in range(5,0,-1):
		draw_circle(p-Vector2(0,33),float(i)*10,Color(1.0,0.60,0.20,0.035))

func centered(p: Vector2,s: String,size: int=15,c: Color=Color.WHITE) -> void:
	var width = ThemeDB.fallback_font.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x
	text_at(p-Vector2(width/2,0),s,size,c)

func small_panel(r: Rect2) -> void:
	draw_rect(r,Color(0.045,0.068,0.087,0.91))
	draw_rect(r,Color("#927d59"),false,1)
	draw_rect(r.grow(-3),Color("#38474a"),false,1)
	hud_areas.append(r)

func portrait(name_text: String,r: Rect2) -> void:
	draw_rect(r,Color("#1b2932"))
	draw_rect(r,Color("#997f54"),false,1)
	var idx = ACTOR_NAMES.find(name_text)
	if idx<0:
		idx = 0
	draw_texture_rect_region(ACTOR_ATLAS,r.grow(-3),Rect2(8,idx*4*48,24,26))

func icon_at(name_text: String,r: Rect2) -> void:
	var idx = ICON_NAMES.find(name_text)
	if idx>=0:
		draw_texture_rect_region(ICON_ATLAS,r,Rect2(idx*32,0,32,32))

func action_tile(r: Rect2,label: String,key: String,icon_name: String,action: String,cd: float=0.0,total: float=1.0,usable: bool=true) -> void:
	draw_rect(r,Color("#171e24"))
	draw_rect(r.grow(-3),Color("#2d3e42"))
	draw_rect(r,Color("#a78c5d"),false,2)
	var s = minf(33,r.size.y-24)
	icon_at(icon_name,Rect2(r.position.x+(r.size.x-s)/2,r.position.y+6,s,s))
	if cd>0:
		var cover = r.grow(-4)
		cover.size.y *= clampf(cd/maxf(total,0.1),0,1)
		draw_rect(cover,Color(0.02,0.03,0.04,0.78))
		centered(r.get_center()+Vector2(0,5),"%.1f" % cd,17,Color.WHITE)
	elif not usable:
		draw_rect(r.grow(-3),Color(0.03,0.04,0.07,0.56))
	text_at(r.position+Vector2(5,12),key,10,GOLD)
	var size = 11
	while size>8 and ThemeDB.fallback_font.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x>r.size.x-6:
		size -= 1
	centered(Vector2(r.get_center().x,r.end.y-7),label,size,GOLD)
	buttons.append([r,action])

func draw_minimap() -> void:
	var r = Rect2(775,12,173,120)
	small_panel(r)
	text_at(Vector2(787,29),"REGION MAP",11,GOLD)
	var inner = Rect2(785,35,153,87)
	if minimap!=null:
		draw_texture_rect(minimap,inner,false)
	var area = Vector2(minimap_size)*CELL
	if area.x<=0 or area.y<=0:
		return
	for p in zone.portals:
		var dot = inner.position+(pos(p[0],p[1])/area)*inner.size
		draw_rect(Rect2(dot-Vector2(2,2),Vector2(5,5)),GOLD)
	for n in npcs:
		var dot = inner.position+(n.p/area)*inner.size
		draw_rect(Rect2(dot-Vector2(1,1),Vector2(3,3)),Color("#b9c8e1"))
	for a in foes:
		if a.hp>0 and a.p.distance_to(hero)<240:
			var dot = inner.position+(a.p/area)*inner.size
			draw_rect(Rect2(dot-Vector2(1,1),Vector2(3,3)),Color.SALMON)
	var player_dot = inner.position+(hero/area)*inner.size
	draw_circle(player_dot,3,Color("#bce6a4"))
	draw_arc(player_dot,5,0,TAU,12,Color.WHITE,1)

func draw_party() -> void:
	small_panel(Rect2(12,12,230,96))
	portrait(cls().name,Rect2(20,20,54,54))
	text_at(Vector2(84,29),"%s  •  LV %d" % [cls().name,state.level],14,GOLD)
	bar(Vector2(84,39),145,13,state.hp,max_hp(),Color("#b75351"))
	centered(Vector2(156,49),"%d / %d" % [state.hp,max_hp()],10)
	bar(Vector2(84,59),145,11,state.mp,max_mp(),Color("#4f92bd"))
	centered(Vector2(156,68),"%d / %d" % [state.mp,max_mp()],10)
	text_at(Vector2(21,90),"XP",10,GOLD)
	bar(Vector2(44,81),185,8,state.xp,70+(state.level-1)*50,Color("#c6a05a"))
	text_at(Vector2(20,103),"Gold %d" % state.gold,10,GOLD)
	for i in range(allies.size()):
		var a = allies[i]
		var y = 116+i*44
		small_panel(Rect2(12,y,154,40))
		portrait(a.name,Rect2(16,y+4,32,32))
		text_at(Vector2(55,y+15),a.name,12,GOLD)
		bar(Vector2(55,y+22),102,8,a.hp,a.max,Color("#6dba85"))

func draw_hud() -> void:
	draw_party()
	draw_minimap()
	small_panel(Rect2(325,12,310,36))
	centered(Vector2(480,36),zone.name,20,GOLD)
	var quest = data.quests[int(state.quest)]
	small_panel(Rect2(705,141,243,78))
	text_at(Vector2(717,160),"CURRENT OBJECTIVE",10,GOLD)
	var line = ""
	var y = 179
	for word in quest.split(" "):
		if (line+word).length()>30:
			text_at(Vector2(717,y),line,12)
			line = ""
			y += 16
		line += word+" "
	text_at(Vector2(717,y),line,12)
	if state.quest==1:
		text_at(Vector2(717,210),"%d / 5" % state.kills,11,GOLD)
	# Selection panel and compact target health.
	if target>=0 and target<foes.size() and foes[target].hp>0:
		var foe = foes[target]
		small_panel(Rect2(341,56,278,42))
		centered(Vector2(480,72),data.enemies[foe.kind].name,13,Color.WHEAT)
		bar(Vector2(354,80),252,9,foe.hp,foe.max,Color("#cc625f"))
	# Thumb-friendly directional controls and quick-access menus.
	var keys = [[Vector2(58,459),"▲","move:2"],[Vector2(10,507),"◀","move:0"],[Vector2(106,507),"▶","move:1"],[Vector2(58,555),"▼","move:3"]]
	for k in keys:
		var r = Rect2(k[0],Vector2(46,42))
		draw_rect(r,Color(0.055,0.09,0.12,0.75))
		draw_rect(r,Color("#8c7958"),false,1)
		centered(r.get_center()+Vector2(0,7),k[1],21,GOLD)
		buttons.append([r,k[2]])
	small_panel(Rect2(180,540,245,52))
	button(186,546,76,38,"Bag [I]","inventory")
	button(267,546,76,38,"Skills","skills")
	button(348,546,71,38,"Quest","journal")
	action_tile(Rect2(438,531,52,61),"HP %d" % state.potions,"Q","hp","heal")
	action_tile(Rect2(495,531,52,61),"MP %d" % state.mana,"R","mp","mana")
	for i in range(3):
		var sk = cls().skills[i]
		action_tile(Rect2(554+i*76,523,71,69),sk[0],str(i+1),sk[3],"skill:"+str(i),cooldown[i],sk[2],state.mp>=sk[1])
	action_tile(Rect2(790,510,77,82),"ATTACK","SPACE","attack","attack",attack_cd,0.5)
	action_tile(Rect2(873,510,75,82),"INTERACT","E","interact","interact")
	button(787,459,80,42,["Assist","Aggro","Follow"][stance],"stance")
	button(872,459,76,42,"Pause","pause")
	if notice_time>0:
		small_panel(Rect2(285,455,390,30))
		centered(Vector2(480,476),notice,13,GOLD)

func draw_title() -> void:
	box(0,0,W,H,Color(0.02,0.035,0.055,0.35))
	if mode=="title":
		panel_frame(Rect2(45,48,443,504))
		text_at(Vector2(72,84),"CHAPTER I  /  THE HOLLOW OATH",12,GOLD)
		text_at(Vector2(68,151),"ASHBOUND",54,GOLD)
		box(73,171,364,1,Color("#ad935d"))
		text_at(Vector2(73,211),"The last light of Briarwatch",20,Color.WHEAT)
		text_at(Vector2(73,244),"An oath broken. A frontier in darkness.",15,Color("#aebec4"))
		button(73,300,340,52,"Begin a new adventure","new")
		if FileAccess.file_exists(SAVE):
			button(73,366,340,52,"Continue adventure","continue")
		text_at(Vector2(73,471),"REAL-TIME PARTY RPG",12,GOLD)
		text_at(Vector2(73,495),"Godot 4  •  v0.5.0  /  HD-2D",13,Color("#9eaeb7"))
		small_panel(Rect2(710,522,236,60))
		centered(Vector2(828,547),"BRIARWATCH",17,GOLD)
		centered(Vector2(828,566),"The frontier at dusk",12)
	else:
		box(0,0,W,H,Color(0.025,0.045,0.06,0.52))
		centered(Vector2(480,49),"Choose your calling",31,GOLD)
		centered(Vector2(480,76),"Six combat roles. One oath.",14)
		for i in range(6):
			var d = data.classes[i]
			var x = 37+(i%3)*300
			var y = 105+int(i/3)*206
			var r = Rect2(x,y,286,192)
			panel_frame(r)
			text_at(Vector2(x+16,y+26),"%02d  %s" % [i+1,d.name],19,Color(d.color))
			sprite(Vector2(x+45,y+122),d.name,true)
			text_at(Vector2(x+82,y+55),"HP %d    MP %d" % [d.hp,d.mp],13)
			text_at(Vector2(x+82,y+76),"ATK %d   DEF %d" % [d.atk,d["def"]],13)
			for j in range(3):
				text_at(Vector2(x+82,y+97+j*17),d.skills[j][0],12,GOLD)
			button(x+15,y+144,256,35,"Choose "+d.name,"class:"+str(i))
		button(37,530,170,43,"Back","title")

func _draw() -> void:
	buttons.clear()
	hud_areas.clear()
	if mode in ["title","class"]:
		draw_title()
		return
	if state.is_empty():
		return
	# All world surfaces and actors come from the 3D SubViewport. Draw only
	# screen-space markers, combat telegraphs, labels, and UI here.
	for p in zone.portals:
		var v = screen_point(pos(p[0],p[1]))
		draw_arc(v,15,0,TAU,24,GOLD,2)
		centered(v+Vector2(0,-20),data.regions[p[2]].name+(" (sealed)" if state.quest<p[5] else ""),12,GOLD)
	var hp = screen_point(hero)
	draw_arc(hp,15,0,TAU,24,Color("#9ed3a0"),2)
	if walking:
		var gp = screen_point(goal)
		draw_arc(gp,7,0,TAU,16,Color(0.9,0.8,0.5,0.75),1)
	for i in range(foes.size()):
		var a = foes[i]
		if a.hp<=0:
			continue
		var p = screen_point(a.p)
		if p.x<0 or p.x>W or p.y<0 or p.y>H:
			continue
		if a.warn>0:
			var pts = PackedVector2Array()
			for j in range(49):
				var angle = j*TAU/48.0
				pts.append(p+Vector2(cos(angle)*112,sin(angle)*112*World3DView.SLOPE))
			draw_polyline(pts,Color.SALMON,3,true)
		if target==i:
			draw_arc(p,19,0,TAU,28,GOLD,2)
		var y = -76 if a.kind=="boss" else -53
		if a.p.distance_to(hero)<250 or target==i:
			centered(p+Vector2(0,y),data.enemies[a.kind].name,12,Color.WHEAT)
			bar(p+Vector2(-22,y+5),44,4,a.hp,a.max,Color("#c96361"))
	for n in npcs:
		var p = screen_point(n.p)
		centered(p+Vector2(0,-55),n.name,12,GOLD)
		if n.p.distance_to(hero)<95:
			centered(p+Vector2(0,21),"[E] Interact",11,Color.WHEAT)
	for a in allies:
		centered(screen_point(a.p)+Vector2(0,-53),a.name,11,Color("#afe1b3"))
	for f in effects:
		var p = screen_point(f[0])
		var r = f[1]*(1.0-f[2]*1.2)
		draw_arc(p,r,elapsed*4,elapsed*4+TAU*0.8,32,f[3],3)
		draw_arc(p,r*0.78,0,TAU,32,Color(f[3],0.38),1)
		for i in range(8):
			var q = p+Vector2.from_angle(i*TAU/8+elapsed*2)*r
			box(q.x-1,q.y-1,3,3,f[3])
	for d in damage_texts:
		var p = screen_point(d[0])-Vector2(0,45+(0.8-d[2])*45)
		centered(p+Vector2(1,1),d[1],17,Color.BLACK)
		centered(p,d[1],17,d[3])
	draw_hud()
	if mode!="play":
		draw_overlay()

func draw_overlay() -> void:
	buttons.clear()
	hud_areas.clear()
	pad_dir = Vector2.ZERO
	box(0,0,W,H,Color(0.02,0.04,0.07,0.82))
	panel_frame(Rect2(150,70,660,460))
	text_at(Vector2(175,109),mode.capitalize(),28,GOLD)
	match mode:
		"dialog":
			# Split dialogue into short lines within the panel.
			var words = dialog.split(" ")
			var line = ""
			var y = 160
			for word in words:
				if (line+word).length()>64:
					text_at(Vector2(175,y),line,17)
					y += 27
					line = ""
				line += word+" "
			text_at(Vector2(175,y),line,17)
		"inventory":
			var y = 130
			for n in state.items:
				var i = data.items[n]
				var equipped = state.equipment.get(i.slot,"")==n
				button(175,y,610,43,("%s  • ATK +%d  DEF +%d" % [n,i.attack,i.defense])+("  [Equipped]" if equipped else "  [Equip]"),"equip:"+n)
				y += 48
		"skills":
			text_at(Vector2(175,143),"Available points: "+str(state.points),18)
			for i in range(3):
				button(175,160+i*65,610,52,"%s   Rank %d/5 — upgrade" % [cls().skills[i][0],state.ranks[i]],"rank:"+str(i))
		"journal":
			text_at(Vector2(175,150),"CHAPTER I — The Hollow Oath",18,GOLD)
			for i in range(int(state.quest)+1):
				var label = ("DONE  " if i<state.quest else "NOW   ")+data.quests[i]
				text_at(Vector2(175,190+i*45),label,14,Color("#a5c9a4") if i<state.quest else Color.WHEAT)
		"shop":
			text_at(Vector2(175,150),"Orrin's provisions   •   Gold: %d" % state.gold,18)
			button(175,180,400,52,"Buy health potion — 12 gold","buy")
		"pause":
			text_at(Vector2(175,156),"Your progress is saved automatically.",18)
			button(175,200,350,52,"Save and return to title","title")
		"death":
			text_at(Vector2(175,160),"Your party has fallen. Recover in Briarwatch.",18)
			button(175,220,400,52,"Reawaken (lose up to 10 gold)","recover")
			return
	button(175,475,200,40,"Continue / Close","play")
