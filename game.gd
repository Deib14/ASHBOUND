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
	queue_redraw()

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
	var img = Image.create(128,32,false,Image.FORMAT_RGBA8)
	var local = RandomNumberGenerator.new()
	local.seed = 905+region
	var colors = [Color("#3e5844"),Color("#87734f"),Color("#414b5b"),Color("#24333a")]
	if region == 2:
		colors[0] = Color("#303746")
		colors[1] = Color("#50505b")
	for t in range(4):
		for y in range(32):
			for x in range(32):
				var c = colors[t].lightened(local.randf_range(-0.08,0.10))
				if t == 2 or region == 2:
					if y%16 == 0 or (x+(y/16)*8)%16 == 0:
						c = c.darkened(0.22)
				img.set_pixel(t*32+x,y,c)
	var atlas = TileSetAtlasSource.new()
	atlas.texture = ImageTexture.create_from_image(img)
	atlas.texture_region_size = Vector2i(32,32)
	for i in range(4):
		atlas.create_tile(Vector2i(i,0))
	var ts = TileSet.new()
	ts.tile_size = Vector2i(32,32)
	ts.add_source(atlas,0)
	tiles.clear()
	tiles.tile_set = ts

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
				decor.append([p, "pillar" if region==2 else "tree"])
			elif not road and local.randf()<0.18:
				decor.append([p,"grass" if region!=2 else "bones"])
			tiles.set_cell(c,0,Vector2i(t,0))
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
	tiles.show()
	tell(zone.name)
	camera_update()

func camera_update() -> void:
	var sz = Vector2(zone["size"][0],zone["size"][1])*CELL
	cam = Vector2(clampf(hero.x-W/2,0,maxf(0,sz.x-W)),clampf(hero.y-240,0,maxf(0,sz.y-480)))
	tiles.position = -cam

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
	if state.hp<=0:
		mode = "death"

func _physics_process(dt: float) -> void:
	elapsed += dt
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
		var d = Input.get_vector("left","right","up","down")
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
	if e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_LEFT and e.pressed:
		for b in buttons:
			if b[0].has_point(e.position):
				act(b[1])
				return
		if mode=="play" and e.position.y<480:
			var p = e.position+cam
			var foe = nearest(p,30)
			if foe>=0:
				target = foe
				goal = foes[foe].p
			else:
				goal = p
			walking = open_cell(goal)
	elif e is InputEventKey and e.pressed and not e.echo:
		if e.keycode==KEY_ESCAPE:
			if mode=="play":
				mode = "pause"
			elif not mode in ["title","class","death"]:
				mode = "play"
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
			KEY_T: stance = (stance+1)%3
			KEY_F5: save_game()

func act(action: String) -> void:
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
				save_game()
				mode = "title"
				tiles.hide()
			"attack": hit()
			"heal": potion(false)
			"mana": potion(true)
			"interact": interact()
			"inventory": mode = "inventory"
			"skills": mode = "skills"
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
	draw_rect(r,Color("#263e4b"))
	draw_rect(r,GOLD,false,1)
	text_at(Vector2(x+9,y+h/2+5),label,14,GOLD)
	buttons.append([r,action])

func bar(p: Vector2,w: float,h: float,v: float,m: float,c: Color) -> void:
	box(p.x,p.y,w,h,Color("#18212b"))
	box(p.x,p.y,w*clampf(v/maxf(1,m),0,1),h,c)

func tree(p: Vector2) -> void:
	draw_rect(Rect2(p.x-14,p.y-5,28,9),Color("#25372c"))
	box(p.x-4,p.y-25,8,25,Color("#77573c"))
	for i in range(4):
		var y = p.y-38-i*5
		box(p.x-20+i*3,y,40-i*6,15,Color("#254435").lightened(i*0.04))
		box(p.x-15+i*3,y+2,27-i*5,7,Color("#54754a").lightened(i*0.045))

func sprite(p: Vector2,c: Color,is_boss: bool=false) -> void:
	var s = 1.5 if is_boss else 1.0
	var x = p.x
	var y = p.y
	box(x-13*s,y-3,26*s,6,Color("#20252b"))
	box(x-9*s,y-10*s,7*s,10*s,Color("#33343c"))
	box(x+2*s,y-10*s,7*s,10*s,Color("#33343c"))
	box(x-14*s,y-30*s,28*s,22*s,Color("#1e2530"))
	box(x-10*s,y-28*s,20*s,17*s,c)
	box(x-6*s,y-27*s,12*s,6*s,c.lightened(0.35))
	box(x-9*s,y-43*s,18*s,15*s,Color("#222633"))
	box(x-7*s,y-41*s,14*s,12*s,Color("#d7b18e"))
	box(x-9*s,y-44*s,18*s,6*s,c.darkened(0.35))
	box(x-5*s,y-35*s,3*s,2*s,Color("#20232c"))
	box(x+3*s,y-35*s,3*s,2*s,Color("#20232c"))
	box(x+13*s,y-32*s,3*s,24*s,Color("#cbd1d3"))
	box(x+9*s,y-15*s,11*s,3*s,GOLD)

func _draw() -> void:
	buttons.clear()
	if mode in ["title","class"]:
		box(0,0,W,H,INK)
		text_at(Vector2(65,95),"ASHBOUND",58,GOLD)
		text_at(Vector2(69,135),"THE HOLLOW OATH   /   GODOT PLAYTEST",20,Color("#aabfc9"))
		if mode=="title":
			text_at(Vector2(69,208),"The last light burns at Briarwatch.",22)
			text_at(Vector2(69,240),"Beyond its walls, the forest remembers a broken oath.",18)
			button(70,300,260,52,"NEW ADVENTURE","new")
			if FileAccess.file_exists(SAVE):
				button(70,370,260,52,"CONTINUE","continue")
			for i in range(3):
				sprite(Vector2(635+i*70,320),Color(data.classes[i].color),true)
			text_at(Vector2(69,555),"v0.3.0-test  •  Original procedural pixel art",14,GOLD)
		else:
			for i in range(6):
				var d = data.classes[i]
				var x = 70+(i%3)*275
				var y = 175+int(i/3)*150
				button(x,y,250,125,d.name+"   HP "+str(d.hp),"class:"+str(i))
				sprite(Vector2(x+30,y+105),Color(d.color))
				text_at(Vector2(x+65,y+94),"MP "+str(d.mp)+"   ATK "+str(d.atk),14)
			button(70,505,150,42,"BACK","title")
		return
	if state.is_empty():
		return
	for item in decor:
		var p = item[0]-cam
		if p.x < -45 or p.x > W+45 or p.y < -45 or p.y > 525:
			continue
		match item[1]:
			"tree": tree(p)
			"pillar":
				box(p.x-12,p.y-28,24,29,Color("#272e3a"))
				box(p.x-8,p.y-28,16,25,Color("#72737d"))
				box(p.x-6,p.y-27,3,24,Color("#a3a0a1"))
			"grass":
				box(p.x-4,p.y-5,2,5,Color("#76916a"))
				box(p.x,p.y-8,2,8,Color("#607f51"))
			"bones":
				box(p.x-4,p.y,10,3,Color("#aaa89a"))
	for p in zone.portals:
		var v = pos(p[0],p[1])-cam
		draw_arc(v,15,0,TAU,20,GOLD,2)
		text_at(v+Vector2(-55,-24),data.regions[p[2]].name,12,GOLD)
	var drawables: Array = []
	for a in foes:
		if a.hp>0:
			if a.warn>0:
				draw_circle(a.p-cam,112,Color(1,0.2,0.2,0.22))
				draw_arc(a.p-cam,112,0,TAU,40,Color.SALMON,3)
			drawables.append([a.p,Color(data.enemies[a.kind].color),data.enemies[a.kind].name,a.hp,a.max,a.kind=="boss"])
	for a in allies:
		if a.hp>0:
			drawables.append([a.p,Color("#80b9aa") if a.name=="Lysa" else Color("#a88d66"),a.name,a.hp,a.max,false])
	for n in npcs:
		drawables.append([n.p,Color("#bfb1d6"),n.name,1,1,false])
	drawables.append([hero,Color(cls().color),"",state.hp,max_hp(),false])
	drawables.sort_custom(func(a,b): return a[0].y<b[0].y)
	draw_arc(hero-cam,16,0,TAU,24,Color.SPRING_GREEN,2)
	for a in drawables:
		var p = a[0]-cam
		sprite(p,a[1],a[5])
		if a[2]!="":
			var off = 66 if a[5] else 48
			text_at(p+Vector2(-36,-off-8),a[2],12,GOLD)
			bar(p+Vector2(-20,-off),40,4,a[3],a[4],Color("#cc6d65"))
	for f in effects:
		draw_arc(f[0]-cam,f[1]*(1.0-f[2]*1.2),0,TAU,40,f[3],2)
	box(0,0,W,64,Color(0.05,0.09,0.13,0.94))
	text_at(Vector2(14,24),zone.name,20,GOLD)
	text_at(Vector2(14,48),data.quests[int(state.quest)],15)
	if state.quest==1:
		text_at(Vector2(785,48),"%d / 5" % state.kills,16,GOLD)
	box(0,480,W,120,INK)
	text_at(Vector2(12,501),"%s LV %d • %d gold" % [cls().name,state.level,state.gold],15,GOLD)
	bar(Vector2(12,510),210,12,state.hp,max_hp(),Color("#b75351"))
	bar(Vector2(12,528),210,12,state.mp,max_mp(),Color("#4f92bd"))
	text_at(Vector2(12,557),"HP %d/%d   MP %d/%d" % [state.hp,max_hp(),state.mp,max_mp()],12)
	text_at(Vector2(12,582),"Party: "+", ".join(state.party),12,GOLD)
	button(234,492,110,42,"Attack [Space]","attack")
	for i in range(3):
		var s = cls().skills[i]
		var label = s[0] if cooldown[i]<=0 else "%.1fs" % cooldown[i]
		button(350+i*123,492,117,42,label,"skill:"+str(i))
	button(722,492,110,42,"HP x%d [Q]" % state.potions,"heal")
	button(838,492,110,42,"MP x%d [R]" % state.mana,"mana")
	button(234,542,110,42,"Interact [E]","interact")
	button(350,542,117,42,"Inventory [I]","inventory")
	button(473,542,117,42,"Skills [K]","skills")
	button(596,542,117,42,["Assist","Aggressive","Follow"][stance],"stance")
	button(722,542,110,42,"Pause","pause")
	if notice_time>0:
		box(245,442,470,32,INK)
		text_at(Vector2(255,464),notice,15,GOLD)
	if mode!="play":
		draw_overlay()

func draw_overlay() -> void:
	buttons.clear()
	box(0,0,W,H,Color(0.02,0.04,0.07,0.82))
	box(150,70,660,460,INK)
	draw_rect(Rect2(150,70,660,460),GOLD,false,2)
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
