extends SceneTree
func _initialize() -> void:
	call_deferred("run")
func run() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.new_game(0)
	await process_frame
	game.queue_redraw()
	await process_frame
	for region in range(3):
		var z = game.data.regions[region]
		game.load_zone(region,game.pos(z.spawn[0],z.spawn[1]))
		game.queue_redraw()
		await process_frame
		await process_frame
	game.mode = "inventory"
	game.queue_redraw()
	await process_frame
	print("VISUAL_SMOKE_OK")
	quit()
