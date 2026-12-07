class_name PantallaTutorial
extends CanvasLayer
## Pantalla "Cómo jugar": reproduce el video tutorial (res://videos/como_jugar.ogv) sobre el juego.
## Pausa el juego mientras está abierta y lo deja como estaba al cerrarla. Se cierra con Esc, con el botón Cerrar o al
## terminar el video. Uso desde cualquier script:  PantallaTutorial.abrir(self)

signal cerrado

const RUTA_VIDEO := "res://videos/como_jugar.ogv"
const AZUL := Color("#0F2A55")
const CREMA := Color("#F6E7B0")

var _video: VideoStreamPlayer
var _barra: ProgressBar
var _boton_pausa: Button
var _estaba_en_pausa := false
var _largo := 0.0


## Crea la pantalla sobre la escena actual (si ya hay una abierta, no abre otra).
static func abrir(desde: Node) -> PantallaTutorial:
	var arbol := desde.get_tree()
	for hijo in arbol.root.get_children():
		if hijo is PantallaTutorial:
			return hijo as PantallaTutorial
	var p := PantallaTutorial.new()
	arbol.root.add_child(p)
	return p


func _ready() -> void:
	layer = 40
	process_mode = Node.PROCESS_MODE_ALWAYS
	_estaba_en_pausa = get_tree().paused
	get_tree().paused = true
	_construir()


func _construir() -> void:
	var fondo := ColorRect.new()
	fondo.color = Color(0.02, 0.04, 0.1, 0.94)
	fondo.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(fondo)

	var centro := CenterContainer.new()
	centro.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(centro)

	var panel := PanelContainer.new()
	var estilo := StyleBoxFlat.new()
	estilo.bg_color = AZUL
	estilo.set_corner_radius_all(16)
	estilo.set_border_width_all(2)
	estilo.border_color = CREMA
	estilo.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel", estilo)
	centro.add_child(panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)

	var titulo := Label.new()
	titulo.text = "Cómo jugar"
	titulo.add_theme_font_size_override("font_size", 26)
	titulo.add_theme_color_override("font_color", CREMA)
	titulo.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(titulo)

	_video = VideoStreamPlayer.new()
	_video.custom_minimum_size = Vector2(800, 450)         # 16:9
	_video.expand = true
	_video.finished.connect(_al_terminar)
	col.add_child(_video)

	var stream := load(RUTA_VIDEO) as VideoStream if ResourceLoader.exists(RUTA_VIDEO) else null
	if stream != null:
		_video.stream = stream
		_video.play()
		_largo = _video.get_stream_length()
	else:
		var aviso := Label.new()
		aviso.text = "No se encontró el video (%s)" % RUTA_VIDEO
		aviso.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(aviso)

	_barra = ProgressBar.new()
	_barra.show_percentage = false
	_barra.custom_minimum_size = Vector2(0, 10)
	_barra.max_value = 1.0
	col.add_child(_barra)

	var fila := HBoxContainer.new()
	fila.alignment = BoxContainer.ALIGNMENT_CENTER
	fila.add_theme_constant_override("separation", 12)
	col.add_child(fila)

	_boton_pausa = Button.new()
	_boton_pausa.text = "Pausar"
	_boton_pausa.custom_minimum_size = Vector2(130, 36)
	_boton_pausa.pressed.connect(_alternar)
	fila.add_child(_boton_pausa)

	var repetir := Button.new()
	repetir.text = "Repetir"
	repetir.custom_minimum_size = Vector2(130, 36)
	repetir.pressed.connect(_repetir)
	fila.add_child(repetir)

	var cerrar := Button.new()
	cerrar.text = "Cerrar (Esc)"
	cerrar.custom_minimum_size = Vector2(150, 36)
	cerrar.pressed.connect(cerrar_pantalla)
	fila.add_child(cerrar)
	cerrar.grab_focus()


func _process(_delta: float) -> void:
	if _video != null and _video.stream != null and _largo > 0.0:
		_barra.value = clampf(_video.stream_position / _largo, 0.0, 1.0)


func _input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	if k.keycode == KEY_ESCAPE:
		cerrar_pantalla()
		get_viewport().set_input_as_handled()
	elif k.keycode == KEY_SPACE:
		_alternar()
		get_viewport().set_input_as_handled()


func _alternar() -> void:
	if _video == null or _video.stream == null:
		return
	_video.paused = not _video.paused
	_boton_pausa.text = "Reanudar" if _video.paused else "Pausar"


func _repetir() -> void:
	if _video == null or _video.stream == null:
		return
	_video.stop()
	_video.play()
	_video.paused = false
	_boton_pausa.text = "Pausar"


func _al_terminar() -> void:
	_boton_pausa.text = "Pausar"


func cerrar_pantalla() -> void:
	get_tree().paused = _estaba_en_pausa
	cerrado.emit()
	queue_free()
