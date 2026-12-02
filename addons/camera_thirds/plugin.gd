@tool
extends EditorPlugin

const SAFE_AREAS := {
	"Off": 0.0,
	"16:9": 16.0 / 9.0,
	"3:2": 1.5,
	"4:3": 4.0 / 3.0,
	"2.35:1": 2.35,
	"2.39:1": 2.39,
}
const THIRDS_ID := 1
const CENTER_ID := 2
const SQUARE_ID := 3
const DIAGONAL_ID := 4
const MASK_COLOR := Color(0.0, 0.0, 0.0, 0.55)
const DEFAULT_GRID_COLOR := Color(1.0, 1.0, 1.0, 0.75)
const GRID_COLOR_ID := 5
const RESET_GRID_COLOR_ID := 6
const PER_SCENE_ID := 7
const RESET_ALL_ID := 8
const SAFE_AREA_OPACITY_ID := 9
const SETTINGS_SECTION := "camera_thirds"
const SAFE_AREA_ID := 10
const CAMERA_INFO_ID := 20
const VIEWPORT_TO_CAMERA_ID := 21
const CAMERA_TO_VIEWPORT_ID := 22
const COPY_CAMERA_LOCATION_ID := 23
const CAMERA_PREVIEW_ID := 24
const THICKNESS_ID := 25
const MIN_GUIDE_THICKNESS := 1.0
const MAX_GUIDE_THICKNESS := 5.0
const INFO_REFRESH_INTERVAL := 0.1

var preview_buttons: Dictionary[Node, CheckBox] = {}
var preview_cameras: Dictionary[Node, Camera3D] = {}
var grid_menus: Dictionary[Node, MenuButton] = {}
var thirds_icon: Texture2D
var grid_color := DEFAULT_GRID_COLOR
var color_popup: PopupPanel
var color_picker: ColorPicker
var opacity_popup: PopupPanel
var opacity_input: HSlider
var opacity_label: Label
var thickness_popup: PopupPanel
var thickness_input: HSlider
var thickness_label: Label
var guide_thickness := MIN_GUIDE_THICKNESS
var viewport_cameras: Dictionary[Node, Camera3D] = {}
var show_thirds := true
var show_center := false
var show_square := false
var show_diagonal := false
var show_camera_info := false
var safe_area := 0
var per_scene := false
var settings_generation := 0
var safe_area_opacity := MASK_COLOR.a
var info_refresh_elapsed := 0.0
var settings_key := "shared"
var settings_dirty := false


func _enter_tree() -> void:
	per_scene = EditorInterface.get_editor_settings().get_project_metadata(SETTINGS_SECTION, "per_scene", false)
	settings_generation = EditorInterface.get_editor_settings().get_project_metadata(SETTINGS_SECTION, "generation", 0)
	scene_changed.connect(_load_grid_settings)
	_load_grid_settings(EditorInterface.get_edited_scene_root())
	var icon_image := Image.new()
	icon_image.load_svg_from_string(
		"""<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 16 16">
		<path d="M1.5 2.5h13v11h-13z M5.83 2.5v11 M10.17 2.5v11 M1.5 6.17h13 M1.5 9.83h13"
			fill="none" stroke="#fff" stroke-width="1.1"/>
		</svg>""",
		EditorInterface.get_editor_scale()
	)
	thirds_icon = ImageTexture.create_from_image(icon_image)
	color_popup = PopupPanel.new()
	color_popup.name = "GridColorPopup"
	color_popup.wrap_controls = true
	add_child(color_popup)
	color_picker = ColorPicker.new()
	color_popup.add_child(color_picker)
	color_picker.color_changed.connect(_set_grid_color)
	color_popup.popup_hide.connect(_flush_grid_settings)
	opacity_popup = PopupPanel.new()
	opacity_popup.name = "SafeAreaOpacityPopup"
	opacity_popup.wrap_controls = true
	add_child(opacity_popup)
	var opacity_controls := VBoxContainer.new()
	opacity_controls.custom_minimum_size.x = 220.0 * EditorInterface.get_editor_scale()
	opacity_popup.add_child(opacity_controls)
	opacity_label = Label.new()
	opacity_controls.add_child(opacity_label)
	opacity_input = HSlider.new()
	opacity_input.accessibility_name = "Safe Area Opacity"
	opacity_input.max_value = 100
	opacity_input.step = 1
	opacity_controls.add_child(opacity_input)
	opacity_input.value_changed.connect(func(value: float) -> void:
		safe_area_opacity = value / 100.0
		_sync_opacity_input()
		settings_dirty = true
		update_overlays()
	)
	opacity_popup.popup_hide.connect(_flush_grid_settings)
	thickness_popup = PopupPanel.new()
	thickness_popup.name = "GuideThicknessPopup"
	thickness_popup.wrap_controls = true
	add_child(thickness_popup)
	var thickness_controls := VBoxContainer.new()
	thickness_controls.custom_minimum_size.x = 220.0 * EditorInterface.get_editor_scale()
	thickness_popup.add_child(thickness_controls)
	thickness_label = Label.new()
	thickness_controls.add_child(thickness_label)
	thickness_input = HSlider.new()
	thickness_input.accessibility_name = "Guide Thickness"
	thickness_input.min_value = MIN_GUIDE_THICKNESS
	thickness_input.max_value = MAX_GUIDE_THICKNESS
	thickness_input.step = 1
	thickness_controls.add_child(thickness_input)
	thickness_input.value_changed.connect(func(value: float) -> void:
		guide_thickness = value
		_sync_thickness_input()
		settings_dirty = true
		update_overlays()
	)
	thickness_popup.popup_hide.connect(_flush_grid_settings)
	for index in range(4):
		var viewport := EditorInterface.get_editor_viewport_3d(index)
		var viewport_panel := viewport.get_parent().get_parent()
		viewport_cameras[viewport_panel] = viewport.get_camera_3d()
		for node in viewport_panel.find_children("*", "CheckBox", true, false):
			var button := node as CheckBox
			# Identify Godot's Preview checkbox by its handler, independent of editor language.
			for connection in button.toggled.get_connections():
				var handler: Callable = connection.callable
				if String(handler.get_method()).ends_with("::_toggle_camera_preview"):
					preview_buttons[viewport_panel] = button
					button.toggled.connect(_preview_toggled.bind(viewport_panel))
					_add_grid_menu(viewport_panel, button)
	set_force_draw_over_forwarding_enabled()
	update_overlays()


func _exit_tree() -> void:
	_flush_grid_settings()
	for panel in preview_buttons:
		preview_buttons[panel].toggled.disconnect(_preview_toggled.bind(panel))
	for menu in grid_menus.values():
		menu.get_parent().remove_child(menu)
		menu.queue_free()
	update_overlays()


func _add_grid_menu(viewport_panel: Node, button: CheckBox) -> void:
	var menu := MenuButton.new()
	menu.name = "CameraGrids"
	menu.text = "Grids"
	menu.flat = false
	menu.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	for node in viewport_panel.find_children("*", "MenuButton", true, false):
		if node.has_theme_stylebox_override("normal"):
			for style in ["normal", "hover", "pressed", "focus"]:
				menu.add_theme_stylebox_override(style, node.get_theme_stylebox(style))
			break
	button.get_parent().add_child(menu)
	menu.icon = thirds_icon
	grid_menus[viewport_panel] = menu

	var guides := menu.get_popup()
	guides.add_separator("Camera")
	guides.add_icon_check_item(button.icon, "Camera Preview", CAMERA_PREVIEW_ID)
	guides.add_check_item("Camera Info", CAMERA_INFO_ID)
	guides.add_item("Viewport → Camera", VIEWPORT_TO_CAMERA_ID)
	guides.set_item_tooltip(guides.get_item_index(VIEWPORT_TO_CAMERA_ID), "Move the viewport to the selected camera’s position and rotation.")
	guides.add_item("Camera → Viewport", CAMERA_TO_VIEWPORT_ID)
	guides.set_item_tooltip(guides.get_item_index(CAMERA_TO_VIEWPORT_ID), "Move the selected camera to the current viewport’s position and rotation.")
	guides.add_item("Copy Camera Location", COPY_CAMERA_LOCATION_ID)
	guides.add_separator("Guides")
	guides.add_check_item("3x3", THIRDS_ID)
	guides.add_check_item("Center", CENTER_ID)
	guides.add_check_item("Square", SQUARE_ID)
	guides.add_check_item("Diagonal", DIAGONAL_ID)
	guides.add_item("Thickness…", THICKNESS_ID)
	guides.hide_on_checkable_item_selection = false
	guides.add_separator("Safe Area")
	var ratio_id := SAFE_AREA_ID
	for label in SAFE_AREAS:
		guides.add_radio_check_item(label, ratio_id)
		ratio_id += 1
	guides.add_item("Opacity…", SAFE_AREA_OPACITY_ID)
	guides.add_separator("Settings")
	guides.add_item("Grid Color…", GRID_COLOR_ID)
	guides.add_item("Reset Color", RESET_GRID_COLOR_ID)
	guides.add_check_item("Per Scene", PER_SCENE_ID)
	guides.add_item("Reset All", RESET_ALL_ID)
	guides.set_item_tooltip(guides.get_item_index(RESET_ALL_ID), "Restore defaults for shared settings and all scenes.")
	guides.set_item_tooltip(guides.get_item_index(PER_SCENE_ID), "When checked, each saved scene remembers its own grid settings. When unchecked, all scenes use shared settings.")
	guides.id_pressed.connect(_select_grid_item.bind(viewport_panel))
	guides.about_to_popup.connect(func() -> void:
		_sync_grid_menu(guides)
		var unavailable := _selected_camera() == null
		guides.set_item_disabled(guides.get_item_index(VIEWPORT_TO_CAMERA_ID), unavailable)
		guides.set_item_disabled(guides.get_item_index(COPY_CAMERA_LOCATION_ID), unavailable)
		guides.set_item_disabled(guides.get_item_index(CAMERA_PREVIEW_ID), not button.button_pressed and _first_scene_camera() == null)
		guides.set_item_disabled(guides.get_item_index(CAMERA_TO_VIEWPORT_ID), unavailable or preview_buttons[viewport_panel].button_pressed)
	)


func _select_grid_item(id: int, viewport_panel: Node) -> void:
	match id:
		THIRDS_ID: show_thirds = not show_thirds
		CENTER_ID: show_center = not show_center
		SQUARE_ID: show_square = not show_square
		DIAGONAL_ID: show_diagonal = not show_diagonal
		GRID_COLOR_ID:
			color_picker.color = grid_color
			color_popup.popup_centered.call_deferred()
		RESET_GRID_COLOR_ID:
			_set_grid_color(DEFAULT_GRID_COLOR)
			_flush_grid_settings()
		RESET_ALL_ID: _reset_all_grid_settings()
		THICKNESS_ID:
			_sync_thickness_input()
			thickness_popup.popup_centered.call_deferred()
		SAFE_AREA_OPACITY_ID:
			_sync_opacity_input()
			opacity_popup.popup_centered.call_deferred()
		PER_SCENE_ID:
			per_scene = not per_scene
			EditorInterface.get_editor_settings().set_project_metadata(SETTINGS_SECTION, "per_scene", per_scene)
			_load_grid_settings(EditorInterface.get_edited_scene_root())
		CAMERA_INFO_ID:
			show_camera_info = not show_camera_info
			set_process(show_camera_info)
		VIEWPORT_TO_CAMERA_ID, CAMERA_TO_VIEWPORT_ID: _align_camera(id, viewport_panel)
		CAMERA_PREVIEW_ID:
			if preview_buttons[viewport_panel].button_pressed:
				preview_buttons[viewport_panel].button_pressed = false
			else:
				_preview_first_camera(viewport_panel)
		COPY_CAMERA_LOCATION_ID:
			var camera := _selected_camera()
			if camera != null:
				DisplayServer.clipboard_set("Vector3%s" % str(camera.global_position))
		_:
			if id < SAFE_AREA_ID or id >= SAFE_AREA_ID + SAFE_AREAS.size():
				return
			safe_area = id - SAFE_AREA_ID
	var changed_toggle := id in [THIRDS_ID, CENTER_ID, SQUARE_ID, DIAGONAL_ID, CAMERA_INFO_ID]
	if changed_toggle or (id >= SAFE_AREA_ID and id < SAFE_AREA_ID + SAFE_AREAS.size()):
		_save_grid_settings()
	for menu in grid_menus.values():
		_sync_grid_menu(menu.get_popup())
	update_overlays()


func _set_grid_color(color: Color) -> void:
	grid_color = color
	settings_dirty = true
	update_overlays()


func _get_settings_key(scene: Node) -> String:
	if per_scene and scene != null and not scene.scene_file_path.is_empty():
		return scene.scene_file_path if settings_generation == 0 else "%d:%s" % [settings_generation, scene.scene_file_path]
	return "shared"


func _reset_all_grid_settings() -> void:
	settings_dirty = false
	var settings := EditorInterface.get_editor_settings()
	per_scene = false
	settings_generation += 1
	# Editor metadata has no scene-key enumeration. A new generation retires every old scene entry.
	settings.set_project_metadata(SETTINGS_SECTION, "generation", settings_generation)
	settings.set_project_metadata(SETTINGS_SECTION, "per_scene", false)
	settings.set_project_metadata(SETTINGS_SECTION, "shared", {})
	_load_grid_settings(EditorInterface.get_edited_scene_root())


func _load_grid_settings(scene: Node) -> void:
	_flush_grid_settings()
	settings_key = _get_settings_key(scene)
	var settings := EditorInterface.get_editor_settings()
	var shared: Dictionary = settings.get_project_metadata(SETTINGS_SECTION, "shared", {})
	var options: Dictionary = settings.get_project_metadata(SETTINGS_SECTION, settings_key, shared)
	show_thirds = options.get("thirds", true)
	show_center = options.get("center", false)
	show_square = options.get("square", false)
	show_diagonal = options.get("diagonal", false)
	show_camera_info = options.get("camera_info", false)
	set_process(show_camera_info)
	safe_area = options.get("safe_area", 0)
	safe_area_opacity = options.get("safe_area_opacity", MASK_COLOR.a)
	guide_thickness = clampf(options.get("guide_thickness", MIN_GUIDE_THICKNESS), MIN_GUIDE_THICKNESS, MAX_GUIDE_THICKNESS)
	if is_instance_valid(thickness_input):
		_sync_thickness_input()
	if is_instance_valid(opacity_input):
		_sync_opacity_input()
	grid_color = options.get("color", DEFAULT_GRID_COLOR)
	if is_instance_valid(color_picker):
		color_picker.color = grid_color
	update_overlays()


func _sync_thickness_input() -> void:
	thickness_input.set_value_no_signal(guide_thickness)
	thickness_label.text = "Guide Thickness  %d px" % roundi(guide_thickness)


func _sync_opacity_input() -> void:
	var percent := roundi(safe_area_opacity * 100.0)
	opacity_input.set_value_no_signal(percent)
	opacity_label.text = "Safe Area Opacity  %d%%" % percent


func _flush_grid_settings() -> void:
	if settings_dirty:
		_save_grid_settings()


func _save_grid_settings() -> void:
	settings_dirty = false
	EditorInterface.get_editor_settings().set_project_metadata(SETTINGS_SECTION, settings_key, {
		"thirds": show_thirds,
		"center": show_center,
		"square": show_square,
		"diagonal": show_diagonal,
		"camera_info": show_camera_info,
		"safe_area": safe_area,
		"safe_area_opacity": safe_area_opacity,
		"guide_thickness": guide_thickness,
		"color": grid_color,
	})


func _sync_grid_menu(popup: PopupMenu) -> void:
	popup.set_item_checked(popup.get_item_index(PER_SCENE_ID), per_scene)
	popup.set_item_checked(popup.get_item_index(THIRDS_ID), show_thirds)
	popup.set_item_checked(popup.get_item_index(CENTER_ID), show_center)
	popup.set_item_checked(popup.get_item_index(SQUARE_ID), show_square)
	popup.set_item_checked(popup.get_item_index(DIAGONAL_ID), show_diagonal)
	popup.set_item_checked(popup.get_item_index(CAMERA_INFO_ID), show_camera_info)
	for index in SAFE_AREAS.size():
		popup.set_item_checked(popup.get_item_index(SAFE_AREA_ID + index), index == safe_area)


func _selected_camera() -> Camera3D:
	var selection := EditorInterface.get_selection().get_selected_nodes()
	return selection[0] as Camera3D if selection.size() == 1 else null


func _first_scene_camera() -> Camera3D:
	var root := EditorInterface.get_edited_scene_root()
	if root == null or root is Camera3D:
		return root as Camera3D
	var cameras := root.find_children("*", "Camera3D")
	return cameras.front() as Camera3D if not cameras.is_empty() else null


func _preview_first_camera(viewport_panel: Node) -> void:
	var camera := _first_scene_camera()
	if camera == null:
		return
	var preview := preview_buttons[viewport_panel]
	preview.button_pressed = false
	var selection := EditorInterface.get_selection()
	selection.clear()
	selection.add_node(camera)
	EditorInterface.edit_node(camera)
	# Let the 3D editor update its preview target from the selection.
	await get_tree().process_frame
	if is_instance_valid(camera) and _selected_camera() == camera and preview.visible:
		preview.button_pressed = true


func _align_camera(id: int, viewport_panel: Node) -> void:
	var camera := _selected_camera()
	if camera == null:
		return
	var viewport_camera := viewport_cameras[viewport_panel]
	var preview := preview_buttons[viewport_panel]
	if id == VIEWPORT_TO_CAMERA_ID:
		if preview.button_pressed:
			preview.button_pressed = false
		viewport_camera.global_transform = camera.global_transform
	elif not preview.button_pressed:
		var undo := get_undo_redo()
		undo.create_action("Align Camera to Viewport")
		undo.add_do_property(camera, "global_transform", viewport_camera.global_transform)
		undo.add_undo_property(camera, "global_transform", camera.global_transform)
		undo.commit_action()


func _process(delta: float) -> void:
	info_refresh_elapsed += delta
	if info_refresh_elapsed >= INFO_REFRESH_INTERVAL:
		info_refresh_elapsed = 0.0
		update_overlays()


func _preview_toggled(active: bool, viewport_panel: Node) -> void:
	var popup := grid_menus[viewport_panel].get_popup()
	popup.set_item_checked(popup.get_item_index(CAMERA_PREVIEW_ID), active)
	preview_cameras.erase(viewport_panel)
	if active:
		_capture_preview_camera(viewport_panel)


func _capture_preview_camera(viewport_panel: Node) -> void:
	for node in EditorInterface.get_selection().get_selected_nodes():
		if node is Camera3D:
			preview_cameras[viewport_panel] = node
			return


func _forward_3d_force_draw_over_viewport(overlay: Control) -> void:
	var viewport_panel := overlay.get_parent()
	while viewport_panel != null and not preview_buttons.has(viewport_panel):
		viewport_panel = viewport_panel.get_parent()
	if viewport_panel == null:
		return
	var active := preview_buttons[viewport_panel].button_pressed
	var popup := grid_menus[viewport_panel].get_popup()
	var preview_index := popup.get_item_index(CAMERA_PREVIEW_ID)
	if popup.is_item_checked(preview_index) != active:
		popup.set_item_checked(preview_index, active)
	var camera: Camera3D = preview_cameras.get(viewport_panel) if active else viewport_cameras[viewport_panel]
	if active and not is_instance_valid(camera):
		_capture_preview_camera(viewport_panel)
		camera = preview_cameras.get(viewport_panel)

	var frame := Rect2(Vector2.ZERO, overlay.size)
	if active:
		var width: float = ProjectSettings.get_setting("display/window/size/viewport_width")
		var height: float = ProjectSettings.get_setting("display/window/size/viewport_height")
		var aspect := maxf(width, 1.0) / maxf(height, 1.0)
		# Match Godot's preview boundary for the camera's aspect mode.
		var frame_size := Vector2(overlay.size.y * aspect, overlay.size.y)
		if is_instance_valid(camera) and camera.keep_aspect == Camera3D.KEEP_WIDTH:
			frame_size = Vector2(overlay.size.x, overlay.size.x / aspect)
		frame = frame.intersection(Rect2((overlay.size - frame_size) * 0.5, frame_size))

	var bottom_bar := Rect2()
	if safe_area > 0:
		bottom_bar = _draw_safe_area(overlay, frame, SAFE_AREAS.values()[safe_area])
	if show_thirds:
		_draw_cross(overlay, frame, 1.0 / 3.0)
		_draw_cross(overlay, frame, 2.0 / 3.0)
	if show_center:
		var center := frame.get_center()
		var radius := 7.0 * EditorInterface.get_editor_scale()
		for axis in [Vector2.RIGHT, Vector2.DOWN]:
			var offset: Vector2 = axis * radius
			overlay.draw_line(center - offset, center + offset, Color(0, 0, 0, 0.65), guide_thickness + 2.0)
			overlay.draw_line(center - offset, center + offset, grid_color, guide_thickness)
	if show_square and frame.has_area():
		_draw_square_grid(overlay, frame)
	if show_diagonal:
		_draw_guide(overlay, frame.position, frame.end)
		_draw_guide(overlay, Vector2(frame.end.x, frame.position.y), Vector2(frame.position.x, frame.end.y))
	if show_camera_info and is_instance_valid(camera):
		_draw_camera_info(overlay, camera, active, bottom_bar)


func _draw_square_grid(overlay: Control, frame: Rect2) -> void:
	var step := maxf(minf(frame.size.x, frame.size.y) / 3.0, 12.0)
	var center := frame.get_center()
	for column in range(ceili(-frame.size.x / (2.0 * step)), ceili(frame.size.x / (2.0 * step))):
		var x := center.x + column * step
		_draw_guide(overlay, Vector2(x, frame.position.y), Vector2(x, frame.end.y))
	for row in range(ceili(-frame.size.y / (2.0 * step)), ceili(frame.size.y / (2.0 * step))):
		var y := center.y + row * step
		_draw_guide(overlay, Vector2(frame.position.x, y), Vector2(frame.end.x, y))


func _draw_camera_info(overlay: Control, camera: Camera3D, preview_active: bool, bottom_bar: Rect2) -> void:
	var position := camera.global_position
	var rotation := camera.global_rotation_degrees
	var lines := [
		"Position  %.2f, %.2f, %.2f" % [position.x, position.y, position.z],
		"Rotation  %.1f°, %.1f°, %.1f°" % [rotation.x, rotation.y, rotation.z],
		"FOV  %.1f°" % camera.fov if camera.projection == Camera3D.PROJECTION_PERSPECTIVE else "Size  %.2f" % camera.size,
	]
	var attributes := camera.attributes
	if attributes == null and preview_active:
		var scene := EditorInterface.get_edited_scene_root()
		if scene != null:
			var environments := scene.find_children("*", "WorldEnvironment", true, false)
			if not environments.is_empty():
				attributes = (environments.front() as WorldEnvironment).camera_attributes

	var optics: Array[String] = []
	if attributes is CameraAttributesPhysical:
		optics.append("Lens  %.1f mm  ·  f/%.1f" % [attributes.frustum_focal_length, attributes.exposure_aperture])
		optics.append("Focus  %.2f m  ·  Shutter  1/%.0f s" % [attributes.frustum_focus_distance, attributes.exposure_shutter_speed])
	elif attributes is CameraAttributesPractical:
		var near := "%.2f m" % attributes.dof_blur_near_distance if attributes.dof_blur_near_enabled else "Off"
		var far := "%.2f m" % attributes.dof_blur_far_distance if attributes.dof_blur_far_enabled else "Off"
		optics.append("DOF  Near %s  ·  Far %s" % [near, far])
	if attributes != null:
		optics.append("ISO  %.0f  ·  Exposure  ×%.2f%s" % [
			attributes.exposure_sensitivity, attributes.exposure_multiplier,
			"  ·  Auto" if attributes.auto_exposure_enabled else "",
		])

	var font := overlay.get_theme_default_font()
	var size := maxi(1, overlay.get_theme_default_font_size() - 2)
	var margin := 10.0 * EditorInterface.get_editor_scale()
	var line_height := font.get_height(size)
	var columns := [lines, optics] if not optics.is_empty() else [lines]
	var gap := 2.0 * margin
	var column_widths: Array[float] = []
	var content_width := gap * (columns.size() - 1)
	for column in columns:
		var column_width := 0.0
		for line in column:
			column_width = maxf(column_width, font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size).x)
		column_widths.append(column_width)
		content_width += column_width

	var padding := margin * 0.5
	var first_baseline := overlay.size.y - margin - (lines.size() - 1) * line_height
	var background := Rect2(
		Vector2(margin - padding, first_baseline - font.get_ascent(size) - padding),
		Vector2(content_width + 2.0 * padding, lines.size() * line_height + 2.0 * padding)
	)
	if not bottom_bar.has_area() or not bottom_bar.intersects(background):
		overlay.draw_rect(background, MASK_COLOR)

	var x := margin
	for column_index in columns.size():
		var column: Array = columns[column_index]
		for i in column.size():
			var line: String = column[i]
			var point := Vector2(x, first_baseline + i * line_height)
			overlay.draw_string_outline(font, point, line, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size, 4, Color.BLACK)
			overlay.draw_string(font, point, line, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size, Color(0.82, 0.82, 0.82))
		x += column_widths[column_index] + gap


func _draw_safe_area(overlay: Control, frame: Rect2, aspect: float) -> Rect2:
	if safe_area_opacity <= 0.0:
		return Rect2()
	var mask := Color(MASK_COLOR, safe_area_opacity)
	var inset := Vector2(
		maxf(0.0, frame.size.x - frame.size.y * aspect),
		maxf(0.0, frame.size.y - frame.size.x / aspect)
	) * 0.5
	if inset.y > 0.0:
		var bar_size := Vector2(frame.size.x, inset.y)
		overlay.draw_rect(Rect2(frame.position, bar_size), mask)
		var bottom_bar := Rect2(Vector2(frame.position.x, frame.end.y - inset.y), bar_size)
		overlay.draw_rect(bottom_bar, mask)
		return bottom_bar
	elif inset.x > 0.0:
		var bar_size := Vector2(inset.x, frame.size.y)
		overlay.draw_rect(Rect2(frame.position, bar_size), mask)
		overlay.draw_rect(Rect2(Vector2(frame.end.x - inset.x, frame.position.y), bar_size), mask)
	return Rect2()


func _draw_cross(overlay: Control, frame: Rect2, fraction: float) -> void:
	var point := frame.position + frame.size * fraction
	_draw_guide(overlay, Vector2(point.x, frame.position.y), Vector2(point.x, frame.end.y))
	_draw_guide(overlay, Vector2(frame.position.x, point.y), Vector2(frame.end.x, point.y))


func _draw_guide(overlay: Control, start: Vector2, end: Vector2) -> void:
	overlay.draw_dashed_line(start, end, Color(0.0, 0.0, 0.0, 0.65), guide_thickness + 2.0, 8.0)
	overlay.draw_dashed_line(start, end, grid_color, guide_thickness, 8.0)
