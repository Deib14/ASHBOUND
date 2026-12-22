extends SceneTree
func _initialize() -> void:
	call_deferred("run")
func run() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.new_game(0)
	await process_frame
	for region in range(3):
		var z = game.data.regions[region]
		game.load_zone(region,game.pos(z.spawn[0],z.spawn[1]))
		await process_frame
		await process_frame
		var p = game.screen_point(game.hero)
		var recovered = game.scene_view.unproject(p,game.cam)
		assert(recovered.distance_to(game.hero)<0.1)
		assert(game.scene_view.actor_nodes.has("hero"))
		assert(game.scene_view.view.size==Vector2i(480,300))
		game.queue_redraw()
		await process_frame
	game.mode = "inventory"
	game.queue_redraw()
	await process_frame
	game.mode = "journal"
	game.queue_redraw()
	await process_frame
	print("VISUAL_SMOKE_OK")
	quit()
