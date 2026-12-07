class_name ControladorSogas
extends Node
## CONTROLADOR DE SOGAS Y LORO para la escena del nivel (borrador_nivel_1.tscn).
##
## El director de ese nivel es GestorNivel1 (Isabella): lleva el reloj, los barcos y el oro. Este nodo NO
## lo reemplaza ni toca su archivo: solo conecta MIS piezas (sogas, loro, sol) con el resto del mapa:
##   - Cada prenda lanzada con la resortera desgasta UNA soga al azar entre las seis.
##   - Cada entrega en el despacho desgasta las sogas del despacho.
##   - R (mantener) repara la soga que el pirata tiene al lado. Reparar ANTES de romperse es gratis (hay 10 s);
##     una soga ya rota cuesta 15 monedas (se descuentan del oro del día) y, si no alcanzan, no se puede reparar.
##   - Si una plataforma se queda sin sus dos sogas, se pierde el nivel.
##   - El loro solo va por ganchos que de verdad tienen una prenda colgada.
##   - Si el pirata cae al agua (sale de las plataformas y baja de la superficie del agua), se pierde el nivel
##     con una animación hecha por código: salpicadura, onda, el pirata se hunde y la pantalla se tiñe de rojo.
##   - Las sogas pasan de un nivel a otro (EstadoJuego.sogas): lo que no se repara sigue igual.
##     Si el nivel se pierde por sogas, se renuevan para que el siguiente intento no empiece perdido.
##
## No hace falta ponerlo en la escena: SistemaSogas lo crea solo cuando encuentra a GestorNivel1.
## (El otro director, NivelControlador de juego/nivel.tscn, ya hace todo esto por su cuenta.)
const TECLA_REPARAR: Key = KEY_R
## Segundos que dura la animación de caída antes de pasar a la pantalla de Resultado.
const DURACION_CAIDA := 2.0
const SONIDO_MUERTE: AudioStream = preload("res://Assets/musica/muerte_original.wav")
var sogas: SistemaSogas
var loro: Loro
var estaciones: EstacionesRopa
var gestor: Node                    # GestorNivel1 (Isabella); solo se lee y se le descuenta el oro de reparaciones
var hud: Node
var _municion: Node
var _punto_mano: Node3D
var _pirata: Node3D                 # el cuerpo del pirata (tiene gravedad: si sale de las plataformas, cae)
var _agua: Node3D                   # la superficie del agua del mapa
var _cayo := false                  # ya se perdió el nivel por caer al agua (solo una vez)
var _prendas_antes := -1
var _secas_antes := 0
var _r_antes := false
var _guardado := false
var _ultimo_aviso := ""
var _t_aviso := 0.0
## Arranque: busca las piezas en la escena activa y las conecta. Si falta alguna, ese tramo se omite.
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	var raiz := get_tree().current_scene
	if raiz == null:
		return
	sogas = get_parent() as SistemaSogas
	loro = raiz.find_child("Loro", true, false) as Loro
	estaciones = raiz.find_child("EstacionesRopa", true, false) as EstacionesRopa
	gestor = raiz.find_child("GestorNivel1", true, false)
	hud = raiz.find_child("Hud", true, false)
	_municion = raiz.find_child("MunicionManager", true, false)
	var pirata := raiz.find_child("CharacterBody3D2", true, false)
	if pirata == null:
		pirata = raiz.find_child("PlayerPirata", true, false)
	_pirata = pirata as Node3D
	_agua = raiz.find_child("Agua", true, false) as Node3D
	if pirata != null:
		_punto_mano = pirata.find_child("PuntoMano", true, false) as Node3D
	if sogas == null:
		return
	add_child(ControladorTutorial.new())            # botón "? Cómo jugar" (y tecla F1) con el video tutorial
	EstadoJuego.asegurar_carga()
	sogas.modo_prueba = false                       # sin teclas de prueba: solo los controles reales
	_conectar_sol(raiz)
	_conectar_estaciones_y_loro()
	_conectar_resortera()
	sogas.soga_en_peligro.connect(_on_soga_en_peligro)
	sogas.soga_rota.connect(_on_soga_rota)
	sogas.reparacion_cobrada.connect(_on_reparacion_cobrada)
	sogas.reparacion_sin_fondos.connect(_on_reparacion_sin_fondos)
	sogas.puede_pagar = func(costo: int) -> bool: return _oro() >= costo
	sogas.nivel_perdido.connect(_on_nivel_perdido)
	sogas.cargar(EstadoJuego.sogas)                 # las sogas vienen del día anterior
	if sogas.sistema_sol:
		sogas.sistema_sol.poner_nivel(EstadoJuego.nivel_actual, false)
## Cada fotograma: lee R, vigila si el pirata cae y, cuando el gestor termina el nivel, guarda las sogas.
func _process(delta: float) -> void:
	if sogas == null:
		return
	_leer_reparacion(delta)
	_vigilar_caida()
	if not _guardado and gestor != null and bool(gestor.get("_nivel_terminado")):
		_guardado = true
		EstadoJuego.sogas = sogas.datos()           # lo que queda de las sogas viaja al taller
		EstadoJuego.guardar()
# ---------------------------------------------------------------- Caída al agua
## Pierde el nivel si el pirata cae al agua: su altura baja de la superficie del agua del mapa.
## (El pirata de Isabella tiene gravedad y choca con las plataformas: al salirse del borde cae.)
func _vigilar_caida() -> void:
	if _cayo or _pirata == null or gestor == null or bool(gestor.get("_nivel_terminado")):
		return
	var y_agua := _agua.global_position.y if _agua != null else -1.0
	if _pirata.global_position.y < y_agua:
		_on_pirata_cae()
## El pirata cayó al agua: se cierra el nivel del gestor (se detienen el reloj y los barcos), se avisa, se
## reproduce la animación de la caída y, cuando termina, se manda el resultado como nivel perdido.
## Las sogas conservan su estado (pasan al siguiente intento).
func _on_pirata_cae() -> void:
	_cayo = true
	gestor.set("_nivel_terminado", true)
	_guardado = true
	sogas.soltar_reparacion()
	_avisar("¡El pirata cayó al agua! Fin del día", "peligro")
	_pausar_musica_y_reproducir_muerte()
	_animar_caida()
	await get_tree().create_timer(DURACION_CAIDA).timeout     # deja ver la animación
	var numero_nivel := EstadoJuego.nivel_actual
	var datos_nivel := EstadoJuego.datos_nivel(numero_nivel)
	EstadoJuego.terminar_nivel(
		numero_nivel,
		int(gestor.get("_oro_actual")),
		int(gestor.get("_clientes_atendidos")),
		int(datos_nivel.clientes),
		true
	)
	EstadoJuego.ultimo["motivo"] = "agua"          # para que la pantalla de resultado pueda explicar por qué
	EstadoJuego.sogas = sogas.datos()
	EstadoJuego.guardar()
	Navegador.ir_a(self, Navegador.RESULTADO)
func _pausar_musica_y_reproducir_muerte() -> void:
	var raiz := get_tree().current_scene
	if raiz != null:
		var musica := raiz.find_child("MusicaNivel", true, false) as AudioStreamPlayer
		if musica != null:
			musica.stream_paused = true
	var reproductor := AudioStreamPlayer.new()
	reproductor.name = "SonidoMuerte"
	reproductor.process_mode = Node.PROCESS_MODE_ALWAYS
	reproductor.stream = SONIDO_MUERTE
	reproductor.bus = "Master"
	add_child(reproductor)
	reproductor.finished.connect(reproductor.queue_free)
	reproductor.play()


## Animación de la caída, toda por código: salpicadura, onda en el agua, el pirata se hunde y gira, y la pantalla
## se tiñe de rojo con un texto. No toca el script del pirata: solo detiene su física y mueve su modelo.
func _animar_caida() -> void:
	var raiz := get_tree().current_scene
	var y_agua := _agua.global_position.y if _agua != null else -1.0
	var punto := Vector3(_pirata.global_position.x, y_agua, _pirata.global_position.z)
	_crear_salpicadura(raiz, punto)
	_crear_onda(raiz, punto)
	# El pirata deja de caer por física y se hunde girando mientras se encoge.
	_pirata.set_physics_process(false)
	var modelo := _pirata.find_child("ModeloPirataCuchito", true, false) as Node3D
	var cuerpo: Node3D = modelo if modelo != null else _pirata
	var t := create_tween().set_parallel(true)
	t.tween_property(_pirata, "global_position:y", y_agua - 1.2, 1.2).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_SINE)
	t.tween_property(cuerpo, "rotation:z", cuerpo.rotation.z + 2.2, 1.2)
	t.tween_property(cuerpo, "scale", cuerpo.scale * 0.15, 1.2).set_delay(0.3)
	_destello_rojo()
## Chorro de gotitas que salta del agua en el punto de la caída.
func _crear_salpicadura(raiz: Node, punto: Vector3) -> void:
	var gotas := CPUParticles3D.new()
	gotas.one_shot = true
	gotas.amount = 60
	gotas.lifetime = 1.0
	gotas.explosiveness = 1.0
	gotas.direction = Vector3.UP
	gotas.spread = 35.0
	gotas.initial_velocity_min = 2.0
	gotas.initial_velocity_max = 4.0
	gotas.gravity = Vector3(0.0, -9.8, 0.0)
	var esfera := SphereMesh.new()
	esfera.radius = 0.06
	esfera.height = 0.12
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color("#BFE8FF")
	esfera.material = mat
	gotas.mesh = esfera
	raiz.add_child(gotas)
	gotas.global_position = punto
	gotas.emitting = true
	get_tree().create_timer(2.0).timeout.connect(gotas.queue_free)
## Anillo blanco que se expande y se desvanece sobre el agua.
func _crear_onda(raiz: Node, punto: Vector3) -> void:
	var anillo := MeshInstance3D.new()
	var toro := TorusMesh.new()
	toro.inner_radius = 0.35
	toro.outer_radius = 0.42
	anillo.mesh = toro
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1.0, 1.0, 1.0, 0.9)
	anillo.material_override = mat
	raiz.add_child(anillo)
	anillo.global_position = punto + Vector3(0.0, 0.03, 0.0)
	var t := create_tween().set_parallel(true)
	t.tween_property(anillo, "scale", Vector3(7.0, 1.0, 7.0), 1.4).set_ease(Tween.EASE_OUT)
	t.tween_property(mat, "albedo_color:a", 0.0, 1.4)
	t.chain().tween_callback(anillo.queue_free)
## La pantalla se tiñe de rojo y aparece "¡AYYY NOO!" en el centro.
func _destello_rojo() -> void:
	var capa := CanvasLayer.new()
	capa.layer = 30
	capa.process_mode = Node.PROCESS_MODE_ALWAYS
	var velo := ColorRect.new()
	velo.color = Color(0.7, 0.05, 0.05, 0.0)
	velo.set_anchors_preset(Control.PRESET_FULL_RECT)
	velo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	capa.add_child(velo)
	var texto := Label.new()
	texto.text = "¡AYYY NOO!"
	texto.set_anchors_preset(Control.PRESET_FULL_RECT)
	texto.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	texto.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	texto.add_theme_font_size_override("font_size", 72)
	texto.add_theme_color_override("font_color", Color("#F6F1E7"))
	texto.add_theme_constant_override("outline_size", 12)
	texto.add_theme_color_override("font_outline_color", Color(0.1, 0.02, 0.02))
	texto.modulate.a = 0.0
	capa.add_child(texto)
	add_child(capa)
	var t := create_tween().set_parallel(true)
	t.tween_property(velo, "color:a", 0.55, 1.2)
	t.tween_property(texto, "modulate:a", 1.0, 0.5).set_delay(0.4)
# ---------------------------------------------------------------- Conexiones
## Las sogas avisan al sol (peligro/derrota) y el sol mueve el cielo del fondo.
func _conectar_sol(raiz: Node) -> void:
	var sol := raiz.find_child("SistemaSol", true, false) as SistemaSol
	if sol == null:
		return
	if sogas.sistema_sol == null:
		sogas.sistema_sol = sol
	var cielo := raiz.find_child("Cielo", true, false) as CieloAtardecer
	if sol.cielo == null and cielo != null:
		sol.cielo = cielo
## El loro solo roba ganchos con prenda colgada; entregar en el despacho desgasta sus sogas.
## (Isabella ya conecta tender/retirar/robar entre EstacionesRopa y el loro: aquí no se repite.)
func _conectar_estaciones_y_loro() -> void:
	if estaciones == null:
		return
	if loro != null:
		loro.modo_prueba = false
		loro.hay_prenda = func(g: int) -> bool:
			return g >= 0 and g < EstacionesRopa.GANCHOS and estaciones.tendedero[g] != null
	_secas_antes = estaciones.secas
	estaciones.mano_cambio.connect(_on_mano_cambio)
## Si las secas en la mano bajaron, se entregó un pedido: desgasta las sogas del despacho (una vez por entrega).
func _on_mano_cambio(secas: int) -> void:
	if secas < _secas_antes:
		sogas.registrar_pedido()
	_secas_antes = secas
## Cada prenda que sale de la munición de Isabella cuenta como un tiro: solo importa que se gastó una prenda.
## (La prenda entra sola a la lavadora/tendedero al chocar; aquí solo se desgasta una soga al azar.)
func _conectar_resortera() -> void:
	if _municion != null and _municion.has_signal("cantidad_prendas_cambiada"):
		_prendas_antes = int(_municion.get("cantidad_prendas"))
		_municion.cantidad_prendas_cambiada.connect(_on_prendas_cambiaron)
func _on_prendas_cambiaron(cantidad: int) -> void:
	var gasto := cantidad < _prendas_antes
	_prendas_antes = cantidad
	if gasto:
		sogas.registrar_lanzamiento()
# ---------------------------------------------------------------- Reparación (R)
## R mantenida: repara la soga que el pirata tiene al lado (a menos de ALCANCE_REPARACION en x).
func _leer_reparacion(delta: float) -> void:
	if get_tree().paused:
		return
	var r := Input.is_key_pressed(TECLA_REPARAR)
	if r:
		var x := _punto_mano.global_position.x if _punto_mano else NAN
		var soga := sogas.soga_cercana(x) if _punto_mano else {}
		if not soga.is_empty():
			sogas.mantener_reparacion(soga["p"], delta, soga["i"])
		else:
			sogas.soltar_reparacion()
			if not _r_antes and _punto_mano:
				if sogas.hay_soga_cerca(x):
					_avisar("Esa soga está en perfecto estado")
				else:
					_avisar("Párate junto a una soga y mantén R para repararla")
	else:
		sogas.soltar_reparacion()
	_r_antes = r
# ---------------------------------------------------------------- Avisos y consecuencias
func _avisar(texto: String, tipo := "info") -> void:
	var ahora := Time.get_ticks_msec() / 1000.0
	if texto == _ultimo_aviso and ahora - _t_aviso < 2.0:
		return
	_ultimo_aviso = texto
	_t_aviso = ahora
	if is_instance_valid(hud) and hud.has_method("mostrar_aviso"):
		hud.mostrar_aviso(texto, tipo)
func _nombre(p: String) -> String:
	return p.capitalize()
func _on_soga_en_peligro(p: String, _i: int) -> void:
	_avisar("¡Soga de %s a punto de romperse! Repárala con R (%d s)" % [_nombre(p), int(SistemaSogas.T_ROTURA)], "peligro")
func _on_soga_rota(p: String, _i: int) -> void:
	_avisar("¡Se rompió una soga de %s! Repararla cuesta %d monedas" % [_nombre(p), SistemaSogas.COSTO_REPARACION], "peligro")
## Oro del día que lleva el gestor (si no hay gestor, no se limita la reparación).
func _oro() -> int:
	if gestor == null:
		return 999999
	return maxi(0, EstadoJuego.oro_total) + maxi(0, int(gestor.get("_oro_actual")))


func _on_reparacion_sin_fondos(costo: int) -> void:
	_avisar("No tienes monedas para reparar la soga rota (cuesta %d, tienes %d)" % [costo, _oro()], "peligro")


func _on_reparacion_cobrada(costo: int) -> void:
	if gestor == null:
		return
	var ahorro := maxi(0, EstadoJuego.oro_total)
	var gasto_ahorrado := mini(ahorro, costo)
	EstadoJuego.oro_total = ahorro - gasto_ahorrado
	var gasto_actual := costo - gasto_ahorrado
	if gasto_actual > 0:
		gestor.set("_oro_actual", maxi(0, int(gestor.get("_oro_actual")) - gasto_actual))
	EstadoJuego.guardar()
	if gestor.has_method("_actualizar_hud"):
		gestor.call("_actualizar_hud")
	_avisar("Reparacion: -%d monedas" % costo)


func _on_nivel_perdido() -> void:
	if gestor == null or bool(gestor.get("_nivel_terminado")):
		return
	gestor.set("_nivel_terminado", true)
	_guardado = true
	_avisar("Fin del día: se soltó una plataforma", "peligro")
	await get_tree().create_timer(2.0).timeout      # deja ver el sol apagarse
	var numero_nivel := EstadoJuego.nivel_actual
	var datos_nivel := EstadoJuego.datos_nivel(numero_nivel)
	EstadoJuego.terminar_nivel(
		numero_nivel,
		int(gestor.get("_oro_actual")),
		int(gestor.get("_clientes_atendidos")),
		int(datos_nivel.clientes),
		true
	)
	EstadoJuego.reiniciar_sogas()                   # nivel perdido por sogas: se renuevan para volver a intentar
	EstadoJuego.guardar()
	Navegador.ir_a(self, Navegador.RESULTADO)
