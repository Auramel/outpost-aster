extends SceneTree

# The small contour image is an exact derivative of the terrain height survey.
# Run this script with -- --bake after changing relief or tactical map bounds.
const BOUNDS := AsterTacticalMap.BOUNDS
const PATH := "res://assets/art/models/red_canyon/tactical_contours.res"

func _initialize() -> void:
	var start := Time.get_ticks_usec()
	var image := _terrain_image()
	var elapsed := Time.get_ticks_usec()-start
	if "--bake" in OS.get_cmdline_user_args():
		var result := ResourceSaver.save(ImageTexture.create_from_image(image), PATH, ResourceSaver.FLAG_COMPRESS)
		quit(result)
		return
	var reference := load(PATH) as ImageTexture
	var same := reference != null and reference.get_size() == Vector2(image.get_size()) \
		and reference.get_image().get_data() == image.get_data()
	print("ASTER tactical contours match=",same," generation_us=",elapsed)
	quit(0 if same else 1)

func _terrain_image() -> Image:
	var image := Image.create_empty(320, 204, false, Image.FORMAT_RGB8)
	var shade := Color("#1c1d1d")
	var ridge := Color("#565653")
	for y in range(image.get_height()):
		var local_x := BOUNDS.position.x + y * BOUNDS.size.x / (image.get_height() - 1)
		for x in range(image.get_width()):
			var z := BOUNDS.position.y + x * BOUNDS.size.y / (image.get_width() - 1)
			var height := AsterTerrain.surface_height(local_x, z)
			var neighbor := AsterTerrain.surface_height(local_x + 1.0, z + 1.0)
			var color := shade.lerp(ridge, smoothstep(-3.0, 24.0, height) * 0.88)
			if floori(height / 2.25) != floori(neighbor / 2.25):
				color = color.lightened(0.12)
			image.set_pixel(x, y, color)
	return image
