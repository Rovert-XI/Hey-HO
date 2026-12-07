# 'extends' indica que este script hereda de 'Node' (nodo lógico encargado de gestionar las herramientas del jugador).
extends Node
# 'class_name' registra esta clase globalmente para poder referenciarla por su nombre desde otros scripts.
class_name EquipmentManager

# 'signal' declara eventos propios que otros nodos (como LanzadorPrenda o el HUD) pueden escuchar sin acoplamiento directo.
signal disparo_soltado(velocidad: Vector3, tipo_item: TipoItem)
signal tension_cambiada(fraccion: float)
signal piedras_cambiadas(cantidad: int)
signal item_cambiado(item: int)

# 'enum' define un conjunto cerrado de constantes numéricas para identificar cada herramienta o proyectil.
enum TipoItem {
	NINGUNO,
	RESORTERA,
	ROCA,
	CANA_PESCAR,
	PRENDA # Solo se usa como tipo de proyectil al disparar la resortera
}

# '@export_group' organiza las variables en secciones desplegables dentro del Inspector de Godot.
@export_group("Referencias de Escena")
# 'PackedScene' almacena escenas (.tscn) listas para instanciarse en la mano del personaje o en el mundo 3D.
@export var escena_resortera_3d: PackedScene = preload("res://Scenes/resortera_item.tscn")
@export var escena_roca_3d: PackedScene = preload("res://Scenes/piedra_pirata.tscn")
@export var escena_cana_pescar_3d: PackedScene = preload("res://Scenes/caña_pescar.tscn")
# 'NodePath' guarda la ruta hacia otros nodos de la escena (PuntoMano, Trayectoria y MunicionManager).
@export var punto_mano_path: NodePath 
@export var trayectoria_path: NodePath 
@export var municion_manager_path: NodePath 

@export_group("Dinamica Resortera")
@export var distancia_max_arrastre := 240.0
@export var velocidad_horizontal_min := 2.5
@export var velocidad_horizontal_max := 13.5
@export var impulso_vertical_min := 3.5
@export var impulso_vertical_max := 6.8
@export var modo_resortera_inverso := true

@export_group("Dinamica Piedra")
@export var alcance_maximo_roca := 18.0
@export var cooldown_roca := 0.35
@export var radio_asistencia_loro := 1.4

@export_group("Dinamica Cana de Pescar")
@export var alcance_maximo_cana := 14.0
@export var piedras_iniciales := 3

# Variables públicas que mantienen el estado actual del equipamiento y las instancias 3D activas en la mano.
var item_actual: TipoItem = TipoItem.NINGUNO
var instancia_resortera: Node3D = null
var instancia_roca: Node3D = null
var instancia_cana: CanaPescar = null
var esta_tensando: bool = false
var piedras_disponibles: int = 0

# Variables privadas ('_' inicial) para controlar el arrastre del mouse, la mira y la plataforma apuntada.
var _inicio_arrastre: Vector2 = Vector2.ZERO
var _velocidad_tiro: Vector3 = Vector3.ZERO
var _tiempo_ultimo_tiro_roca: float = -10.0
var _textura_mira_roja: Texture2D = null

# Almacena el estado de prenda requerido por la plataforma apuntada (-1 si no hay plataforma válida).
var _estado_objetivo_actual: int = -1
# Guarda el estado validado al soltar el clic para que LanzadorPrenda descuente exactamente ese tipo de ropa.
var _ultimo_estado_objetivo_disparo: int = -1
var _tiempo_ultimo_aviso: float = -10.0

# '@onready' asigna cada nodo justo antes de '_ready()', cuando la jerarquía del jugador ya está cargada.
@onready var _punto_mano: Node3D = get_node_or_null(punto_mano_path)
@onready var _trayectoria: Node = get_node_or_null(trayectoria_path)
@onready var _municion: MunicionManager = get_node_or_null(municion_manager_path) as MunicionManager


# Callback que ejecuta Godot una sola vez cuando el nodo entra en la escena.
# No recibe parámetros y '-> void' indica que no devuelve ningún valor.
func _ready() -> void:
	add_to_group("equipment_manager")
	_resolver_dependencias_faltantes()
	piedras_disponibles = maxi(piedras_iniciales, 0)
	piedras_cambiadas.emit(piedras_disponibles)

	# Si no se asignó la escena de la piedra en el Inspector, la carga automáticamente desde res://Scenes/.
	if escena_roca_3d == null and ResourceLoader.exists("res://Scenes/piedra_pirata.tscn"):
		escena_roca_3d = load("res://Scenes/piedra_pirata.tscn") as PackedScene

	_crear_textura_mira_roja()
	# Equipa la resortera (Slot 1) por defecto al iniciar el nivel.
	seleccionar_item(1)


# Busca automáticamente PuntoMano, TrayectoriaResortera y MunicionManager en toda la escena actual
# incluso si PlayerPirata se instanció después de ejecutarse el '_ready()' de EquipmentManager.
# No recibe parámetros y no devuelve valor (void).
func _resolver_dependencias_faltantes() -> void:
	var escena := get_tree().current_scene
	var padre := get_parent()

	if not is_instance_valid(_punto_mano):
		if padre != null:
			_punto_mano = padre.find_child("PuntoMano", true, false) as Node3D
		if _punto_mano == null and escena != null:
			_punto_mano = escena.find_child("PuntoMano", true, false) as Node3D

	if not is_instance_valid(_trayectoria):
		if padre != null:
			_trayectoria = padre.find_child("TrayectoriaResortera", true, false)
		if _trayectoria == null and escena != null:
			_trayectoria = escena.find_child("TrayectoriaResortera", true, false)

	if not is_instance_valid(_municion):
		if padre != null:
			_municion = padre.find_child("MunicionManager", true, false) as MunicionManager
		if _municion == null and escena != null:
			_municion = escena.find_child("MunicionManager", true, false) as MunicionManager

# Restaura el cursor normal del sistema operativo cuando este nodo sale de la escena.
# No recibe parámetros y no devuelve valor (void).
func _exit_tree() -> void:
	Input.set_custom_mouse_cursor(null)


# Se ejecuta en cada fotograma visual para actualizar la parábola mientras el jugador mantiene tensada la resortera.
# Recibe: '_delta' (float con el tiempo transcurrido desde el frame anterior). Devuelve: void.
func _process(_delta: float) -> void:
	if not esta_tensando:
		return

	if item_actual != TipoItem.RESORTERA or not _puede_usar_resortera():
		_cancelar_tension()
		return

	_actualizar_arco_desde_cursor(get_viewport().get_mouse_position())


# Captura eventos globales de entrada mientras la resortera está tensada (soltar clic izquierdo o cancelar con derecho).
# Recibe: 'event' (InputEvent del mouse o teclado). Devuelve: void.
func _input(event: InputEvent) -> void:
	if not esta_tensando:
		return

	if item_actual != TipoItem.RESORTERA or not _puede_usar_resortera():
		_cancelar_tension()
		return

	_procesar_entrada_apuntado(event)


# Procesa teclas numéricas (1, 2, 3) y clics iniciales cuando el jugador aún no está tensando la resortera.
# Recibe: 'event' (InputEvent). Devuelve: void.
func _unhandled_input(event: InputEvent) -> void:
	if _procesar_cambio_slot_por_teclado(event):
		return

	if esta_tensando:
		return

	if event is InputEventMouseButton and event.pressed:
		# Disparo directo con un clic para la piedra (Slot 2).
		if item_actual == TipoItem.ROCA and event.button_index == MOUSE_BUTTON_LEFT:
			_intentar_lanzar_roca_al_cursor(event.position)
			return

		# Lógica directa por clic para la caña de pescar (Slot 3).
		if item_actual == TipoItem.CANA_PESCAR and instancia_cana != null:
			if instancia_cana.linea_lanzada:
				if event.button_index == MOUSE_BUTTON_LEFT or event.button_index == MOUSE_BUTTON_RIGHT:
					instancia_cana.stop_fishing()
			elif event.button_index == MOUSE_BUTTON_LEFT:
				_intentar_lanzar_cana_al_cursor(event.position)
			return

		# Lógica de tensado para la resortera (Slot 1).
		if event.button_index == MOUSE_BUTTON_LEFT and item_actual == TipoItem.RESORTERA:
			if _puede_usar_resortera():
				_iniciar_tension(get_viewport().get_mouse_position())
			else:
				_mostrar_aviso_hud("No tienes prendas en el inventario.")


# Cambia la herramienta equipada según el número de casilla (1 = Resortera, 2 = Roca, 3 = Caña) y actualiza su modelo 3D.
# Recibe: 'indice_slot' (int). Devuelve: void.
func seleccionar_item(indice_slot: int) -> void:
	_cancelar_tension()
	item_actual = _convertir_slot_a_item(indice_slot)
	item_cambiado.emit(item_actual)
	_actualizar_cursor()
	_actualizar_modelo_en_mano()


# Devuelve el estado de prenda (0 = SUCIA, 1 = LAVADA, 2 = SECA) que exige la plataforma del último tiro válido.
# No recibe parámetros. Devuelve: 'int'.
func obtener_ultimo_estado_objetivo() -> int:
	return _ultimo_estado_objetivo_disparo


# Verifica si el inventario tiene al menos una prenda disponible para permitir tensar la resortera.
# No recibe parámetros. Devuelve: 'bool'.
func _puede_usar_resortera() -> bool:
	if _municion != null and _municion.has_method("tiene_prendas"):
		return _municion.tiene_prendas()
	return true


# Proyecta un rayo desde la cámara hacia el cursor para lanzar una piedra en línea directa hacia el punto elegido.
# Recibe: 'posicion_pantalla' (Vector2 con las coordenadas del clic). Devuelve: void.
func _intentar_lanzar_roca_al_cursor(posicion_pantalla: Vector2) -> void:
	var ahora := Time.get_ticks_msec() * 0.001
	if ahora - _tiempo_ultimo_tiro_roca < cooldown_roca:
		return

	var camara: Camera3D = get_viewport().get_camera_3d()
	if camara == null or _punto_mano == null:
		return

	_tiempo_ultimo_tiro_roca = ahora

	var origen_rayo: Vector3 = camara.project_ray_origin(posicion_pantalla)
	var direccion_rayo: Vector3 = camara.project_ray_normal(posicion_pantalla)
	var destino_rayo: Vector3 = origen_rayo + direccion_rayo * 1000.0

	var query := PhysicsRayQueryParameters3D.create(origen_rayo, destino_rayo)
	query.collide_with_bodies = true
	query.collide_with_areas = true
	query.exclude = _obtener_rids_ignorados()

	var resultado: Dictionary = camara.get_world_3d().direct_space_state.intersect_ray(query)
	var punto_impacto: Vector3

	if not resultado.is_empty():
		punto_impacto = resultado["position"]
	else:
		var plano_nivel := Plane(Vector3.UP, _punto_mano.global_position.y + 0.6)
		var interseccion: Variant = plano_nivel.intersects_ray(origen_rayo, direccion_rayo)
		if interseccion == null:
			return
		punto_impacto = interseccion as Vector3

	# Si el cursor apunta cerca de un loro, ajusta el impacto hacia su centro.
	punto_impacto = _aplicar_asistencia_loro(origen_rayo, direccion_rayo, punto_impacto)

	var origen_disparo := _obtener_origen_disparo()
	var vector_hacia_objetivo: Vector3 = punto_impacto - origen_disparo
	if vector_hacia_objetivo.length() > alcance_maximo_roca:
		vector_hacia_objetivo = vector_hacia_objetivo.limit_length(alcance_maximo_roca)
		punto_impacto = origen_disparo + vector_hacia_objetivo

	var direccion_plana := Vector3(vector_hacia_objetivo.x, 0.0, vector_hacia_objetivo.z)
	if direccion_plana.length_squared() > 0.0001:
		_rotar_mano_hacia(direccion_plana.normalized())

	var proyectil := RocaProyectil.new()
	var colision := CollisionShape3D.new()
	var esfera := SphereShape3D.new()
	esfera.radius = 0.22
	colision.shape = esfera
	proyectil.add_child(colision)

	if escena_roca_3d != null:
		var visual_roca := escena_roca_3d.instantiate()
		proyectil.add_child(visual_roca)

	var jugador := _obtener_cuerpo_jugador()
	if jugador != null:
		proyectil.add_collision_exception_with(jugador)

	var padre_mundo := get_tree().current_scene if get_tree().current_scene != null else get_parent()
	padre_mundo.add_child(proyectil)
	proyectil.lanzar_hacia_punto(origen_disparo, punto_impacto)

	_animar_lanzamiento_mano()
	disparo_soltado.emit(proyectil.linear_velocity, TipoItem.ROCA)


# Corrige ligeramente el punto de impacto hacia un loro visible si el rayo del cursor pasa dentro de 'radio_asistencia_loro'.
# Recibe: 'origen_rayo' (Vector3), 'direccion_rayo' (Vector3) y 'punto_fallback' (Vector3). Devuelve: 'Vector3'.
func _aplicar_asistencia_loro(origen_rayo: Vector3, direccion_rayo: Vector3, punto_fallback: Vector3) -> Vector3:
	var mejor_punto := punto_fallback
	var menor_distancia := radio_asistencia_loro

	var candidatos: Array[Node] = []
	candidatos.append_array(get_tree().get_nodes_in_group("loro"))
	candidatos.append_array(get_tree().get_nodes_in_group("enemigo_loro"))

	if candidatos.is_empty() and get_tree().current_scene != null:
		for nodo in get_tree().current_scene.find_children("*Loro*", "Node3D", true, false):
			candidatos.append(nodo)

	for nodo in candidatos:
		var loro_3d := nodo as Node3D
		if loro_3d == null or not loro_3d.is_visible_in_tree():
			continue
		var pos_loro := loro_3d.global_position + Vector3(0.0, 0.25, 0.0)
		var proyeccion := (pos_loro - origen_rayo).dot(direccion_rayo)
		if proyeccion <= 0.0:
			continue
		var punto_cercano_rayo := origen_rayo + direccion_rayo * proyeccion
		var dist := punto_cercano_rayo.distance_to(pos_loro)
		if dist < menor_distancia:
			menor_distancia = dist
			mejor_punto = pos_loro

	return mejor_punto


# Reproduce una animación rápida de escala en la piedra de la mano para simular que aparece una nueva tras lanzar.
# No recibe parámetros y no devuelve valor (void).
func _animar_lanzamiento_mano() -> void:
	if not is_instance_valid(instancia_roca):
		return
	instancia_roca.scale = Vector3.ONE * 0.2
	var tween := create_tween()
	tween.tween_property(instancia_roca, "scale", Vector3.ONE * 0.85, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


# Calcula el punto donde caerá el anzuelo al hacer clic y ordena a la caña lanzar el sedal.
# Recibe: 'posicion_pantalla' (Vector2). Devuelve: void.
func _intentar_lanzar_cana_al_cursor(posicion_pantalla: Vector2) -> void:
	var camara: Camera3D = get_viewport().get_camera_3d()
	if camara == null or _punto_mano == null or instancia_cana == null:
		return

	var origen_rayo: Vector3 = camara.project_ray_origin(posicion_pantalla)
	var direccion_rayo: Vector3 = camara.project_ray_normal(posicion_pantalla)
	var destino_rayo: Vector3 = origen_rayo + direccion_rayo * 1000.0

	var query := PhysicsRayQueryParameters3D.create(origen_rayo, destino_rayo)
	query.collide_with_bodies = true
	query.collide_with_areas = true
	query.exclude = _obtener_rids_ignorados()

	var resultado: Dictionary = camara.get_world_3d().direct_space_state.intersect_ray(query)
	var punto_impacto: Vector3
	var objeto_tocado: Object = null

	if not resultado.is_empty():
		punto_impacto = resultado["position"]
		objeto_tocado = resultado["collider"]
	else:
		# Si se hace clic sobre el agua o una zona sin colisión, proyecta sobre el plano del jugador.
		var plano_nivel := Plane(Vector3.UP, _punto_mano.global_position.y)
		var interseccion: Variant = plano_nivel.intersects_ray(origen_rayo, direccion_rayo)
		if interseccion == null:
			return
		punto_impacto = interseccion as Vector3

	# Limita el alcance máximo del lanzamiento de la caña de pescar.
	var vector_hacia_objetivo: Vector3 = punto_impacto - _punto_mano.global_position
	if vector_hacia_objetivo.length() > alcance_maximo_cana:
		vector_hacia_objetivo = vector_hacia_objetivo.limit_length(alcance_maximo_cana)
		punto_impacto = _punto_mano.global_position + vector_hacia_objetivo

	var direccion_plana := Vector3(vector_hacia_objetivo.x, 0.0, vector_hacia_objetivo.z)
	if direccion_plana.length_squared() > 0.0001:
		_rotar_mano_hacia(direccion_plana.normalized())

	instancia_cana.lanzar_hacia_punto(punto_impacto, objeto_tocado)


# Recorre los nodos padres desde PuntoMano hasta hallar el cuerpo físico del jugador (CharacterBody3D).
# No recibe parámetros. Devuelve: 'PhysicsBody3D' (o null si no existe).
func _obtener_cuerpo_jugador() -> PhysicsBody3D:
	if _punto_mano == null:
		return null
	var nodo_actual: Node = _punto_mano.get_parent()
	while nodo_actual != null:
		if nodo_actual is PhysicsBody3D:
			return nodo_actual as PhysicsBody3D
		nodo_actual = nodo_actual.get_parent()
	return null


# Reúne los RID de colisión del jugador y de sus herramientas en mano para que los raycasts los ignoren.
# No recibe parámetros. Devuelve: 'Array[RID]'.
func _obtener_rids_ignorados() -> Array[RID]:
	var rids: Array[RID] = []
	for nodo in get_tree().get_nodes_in_group("ignorar_trayectoria"):
		if nodo is CollisionObject3D:
			rids.append((nodo as CollisionObject3D).get_rid())

	var jugador := _obtener_cuerpo_jugador()
	if jugador != null:
		rids.append(jugador.get_rid())
		for hijo in jugador.find_children("*", "CollisionObject3D", true, false):
			rids.append((hijo as CollisionObject3D).get_rid())

	return rids


# Detecta si el jugador presionó las teclas 1, 2 o 3 para cambiar de ítem rápido.
# Recibe: 'event' (InputEvent). Devuelve: 'bool' (true si consumió la tecla).
func _procesar_cambio_slot_por_teclado(event: InputEvent) -> bool:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return false

	match event.keycode:
		KEY_1:
			seleccionar_item(1)
			return true
		KEY_2:
			seleccionar_item(2)
			return true
		KEY_3:
			seleccionar_item(3)
			return true
		_:
			return false


# Gestiona el movimiento del mouse y el soltado del botón mientras la resortera está tensada.
# Recibe: 'event' (InputEvent). Devuelve: void.
func _procesar_entrada_apuntado(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
			# Actualiza el punto de caída con la posición exacta al soltar el clic antes de validar.
			_actualizar_arco_desde_cursor(event.position)
			_soltar_y_disparar()
			return
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			_cancelar_tension()
			return

	if event is InputEventMouseMotion:
		_actualizar_arco_desde_cursor(event.position)


# Activa el modo de tensado de la resortera y guarda el punto inicial donde se presionó el mouse.
# Recibe: 'posicion_pantalla' (Vector2). Devuelve: void.
func _iniciar_tension(posicion_pantalla: Vector2) -> void:
	esta_tensando = true
	_inicio_arrastre = posicion_pantalla
	_velocidad_tiro = Vector3.ZERO
	_estado_objetivo_actual = -1


# Calcula la parábola, consulta si enganchó una plataforma válida y actualiza el color y el HUD.
# Recibe: 'posicion_actual' (Vector2 con la posición actual del cursor). Devuelve: void.
func _actualizar_arco_desde_cursor(posicion_actual: Vector2) -> void:
	# Asegura que PuntoMano y TrayectoriaResortera estén enlazados antes de trazar la curva.
	_resolver_dependencias_faltantes()

	var limite: float = maxf(distancia_max_arrastre, 1.0)
	var jalon: Vector2 = (posicion_actual - _inicio_arrastre).limit_length(limite)

	var velocidad_libre: Vector3 = _calcular_velocidad_360(jalon, limite)
	_velocidad_tiro = velocidad_libre
	tension_cambiada.emit(clampf(jalon.length() / limite, 0.0, 1.0))

	if _trayectoria != null and _trayectoria.has_method("mostrar_trayectoria"):
		_trayectoria.mostrar_trayectoria(_obtener_origen_disparo(), velocidad_libre)

	# Consulta qué plataforma detectó la trayectoria y si enganchó la parábola a esa estación.
	if _trayectoria != null and _trayectoria.has_method("obtener_estado_objetivo"):
		_estado_objetivo_actual = _trayectoria.obtener_estado_objetivo()
	else:
		_estado_objetivo_actual = -1

	if _trayectoria != null and _trayectoria.has_method("obtener_velocidad_final"):
		var vel_enganche: Vector3 = _trayectoria.obtener_velocidad_final()
		if vel_enganche.length_squared() > 0.01:
			_velocidad_tiro = vel_enganche
			var dir_enganche := Vector3(vel_enganche.x, 0.0, vel_enganche.z)
			if dir_enganche.length_squared() > 0.0001:
				_rotar_mano_hacia(dir_enganche.normalized())

	# Verifica si el jugador tiene al menos 1 prenda del tipo que exige esa plataforma.
	var tiene_disponible: bool = false
	if _municion != null and _municion.has_method("obtener_cantidad_por_estado") and _estado_objetivo_actual >= 0:
		tiene_disponible = _municion.obtener_cantidad_por_estado(_estado_objetivo_actual as PrendaProyectil.EstadoPrenda) > 0

	if _trayectoria != null and _trayectoria.has_method("actualizar_color_objetivo"):
		_trayectoria.actualizar_color_objetivo(_estado_objetivo_actual, tiene_disponible)

	# Ilumina en el HUD inferior el cuadro de la prenda que saldrá disparada.
	if _municion != null and _municion.has_method("establecer_estado_objetivo"):
		_municion.establecer_estado_objetivo(_estado_objetivo_actual)

# Valida que el tiro apunte a una estación correcta y que haya prendas de ese estado antes de emitir el disparo.
# No recibe parámetros y no devuelve valor (void).
func _soltar_y_disparar() -> void:
	var velocidad_final: Vector3 = _velocidad_tiro
	var estado_objetivo: int = _estado_objetivo_actual
	_cancelar_tension()

	if velocidad_final.length_squared() <= 0.01:
		return

	if item_actual != TipoItem.RESORTERA or not _puede_usar_resortera():
		return

	# Impide disparar si el tiro no apunta hacia una plataforma válida (lavadoras, tendedero o despacho).
	if estado_objetivo < 0:
		_mostrar_aviso_hud("Apunta hacia las lavadoras, el tendedero o el muelle de entrega.")
		return

	# Impide disparar si el jugador no tiene prendas del tipo exacto que requiere esa plataforma.
	if _municion != null and _municion.has_method("obtener_cantidad_por_estado"):
		var cantidad_disponible: int = _municion.obtener_cantidad_por_estado(estado_objetivo as PrendaProyectil.EstadoPrenda)
		if cantidad_disponible <= 0:
			_mostrar_aviso_faltante_estado(estado_objetivo)
			return

	_ultimo_estado_objetivo_disparo = estado_objetivo
	disparo_soltado.emit(velocidad_final, TipoItem.PRENDA)


# Cancela el tensado, limpia la curva visual y apaga el resaltado del HUD.
# No recibe parámetros y no devuelve valor (void).
func _cancelar_tension() -> void:
	esta_tensando = false
	_velocidad_tiro = Vector3.ZERO
	_estado_objetivo_actual = -1
	tension_cambiada.emit(0.0)
	if _municion != null and _municion.has_method("establecer_estado_objetivo"):
		_municion.establecer_estado_objetivo(-1)
	if _trayectoria != null and _trayectoria.has_method("ocultar_trayectoria"):
		_trayectoria.ocultar_trayectoria()


# Muestra un mensaje específico en pantalla indicando qué tipo de ropa hace falta según la plataforma apuntada.
# Recibe: 'estado' (int del enum EstadoPrenda). Devuelve: void.
func _mostrar_aviso_faltante_estado(estado: int) -> void:
	match estado:
		PrendaProyectil.EstadoPrenda.SUCIA:
			_mostrar_aviso_hud("No tienes ropa sucia para llevar a las lavadoras.")
		PrendaProyectil.EstadoPrenda.LAVADA:
			_mostrar_aviso_hud("No tienes ropa lavada para colgar en el tendedero.")
		PrendaProyectil.EstadoPrenda.SECA:
			_mostrar_aviso_hud("No tienes ropa limpia para entregar.")


# Envía un aviso temporal al nodo HUD principal evitando que se repita varias veces por segundo.
# Recibe: 'mensaje' (String). Devuelve: void.
func _mostrar_aviso_hud(mensaje: String) -> void:
	var ahora := Time.get_ticks_msec() * 0.001
	if ahora - _tiempo_ultimo_aviso < 1.2:
		return
	_tiempo_ultimo_aviso = ahora

	var escena := get_tree().current_scene
	if escena == null:
		return
	var hud := escena.find_child("HUD", true, false)
	if hud == null:
		hud = escena.find_child("Hud", true, false)
	if hud != null and hud.has_method("mostrar_aviso"):
		hud.mostrar_aviso(mensaje)


# Método heredado de compatibilidad para lanzar una piedra directa con Tween hacia el loro.
# Recibe: 'posicion_pantalla' (Vector2). Devuelve: void.
func _intentar_lanzar_piedra(posicion_pantalla: Vector2) -> void:
	if piedras_disponibles <= 0 or _punto_mano == null:
		return

	var loro := get_tree().get_first_node_in_group("loro") as Loro
	var camara := get_viewport().get_camera_3d()
	if loro == null or camara == null or not loro.ave.visible:
		return

	var destino := loro.ave.global_position
	if camara.is_position_behind(destino):
		return
	if camara.unproject_position(destino).distance_to(posicion_pantalla) > 64.0:
		return

	piedras_disponibles -= 1
	piedras_cambiadas.emit(piedras_disponibles)

	var roca := MeshInstance3D.new()
	var malla := SphereMesh.new()
	malla.radius = 0.12
	malla.height = 0.24
	roca.mesh = malla
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("#79736b")
	roca.material_override = material
	var mundo: Node = get_tree().current_scene if get_tree().current_scene != null else self
	mundo.add_child(roca)
	roca.global_position = _punto_mano.global_position

	var tween := create_tween()
	tween.tween_property(roca, "global_position", destino, 0.25).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_callback(func() -> void:
		if is_instance_valid(loro):
			loro.piedra_acerto()
		roca.queue_free()
	)


# Convierte el vector de arrastre 2D en pantalla en un vector de velocidad 3D alineado con la cámara.
# Recibe: 'jalon' (Vector2) y 'limite' (float). Devuelve: 'Vector3'.
func _calcular_velocidad_360(jalon: Vector2, limite: float) -> Vector3:
	if jalon.length() < 6.0:
		return Vector3.ZERO

	var vector_apuntado: Vector2 = -jalon if modo_resortera_inverso else jalon
	var potencia: float = clampf(jalon.length() / limite, 0.0, 1.0)

	var ejes_camara: Array[Vector3] = _obtener_ejes_horizontales_camara()
	var adelante_camara: Vector3 = ejes_camara[0]
	var derecha_camara: Vector3 = ejes_camara[1]

	var direccion_horizontal: Vector3 = (
		derecha_camara * vector_apuntado.x
		+ adelante_camara * (-vector_apuntado.y)
	)

	if direccion_horizontal.length_squared() < 0.0001:
		return Vector3.ZERO

	direccion_horizontal = direccion_horizontal.normalized()
	_rotar_mano_hacia(direccion_horizontal)

	var rapidez_horizontal: float = lerpf(velocidad_horizontal_min, velocidad_horizontal_max, potencia)
	var rapidez_vertical: float = lerpf(impulso_vertical_min, impulso_vertical_max, potencia)

	return direccion_horizontal * rapidez_horizontal + Vector3.UP * rapidez_vertical


# Obtiene los vectores 'adelante' y 'derecha' de la cámara proyectados sobre el plano horizontal (Y = 0).
# No recibe parámetros. Devuelve: 'Array[Vector3]'.
func _obtener_ejes_horizontales_camara() -> Array[Vector3]:
	var camara: Camera3D = get_viewport().get_camera_3d()
	if camara == null:
		return [Vector3.FORWARD, Vector3.RIGHT]

	var forward: Vector3 = -camara.global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized() if forward.length_squared() > 0.0001 else Vector3.FORWARD

	var right: Vector3 = camara.global_transform.basis.x
	right.y = 0.0
	right = right.normalized() if right.length_squared() > 0.0001 else Vector3.RIGHT

	return [forward, right]


# Orienta el nodo PuntoMano hacia la dirección del lanzamiento y lo cambia de lado izquierdo/derecho según el tiro.
# Recibe: 'direccion_horizontal' (Vector3). Devuelve: void.
func _rotar_mano_hacia(direccion_horizontal: Vector3) -> void:
	if _punto_mano == null:
		return

	if absf(direccion_horizontal.x) > 0.05:
		var distancia_mano: float = absf(_punto_mano.position.x)
		if distancia_mano < 0.01:
			distancia_mano = 0.35
		_punto_mano.position.x = distancia_mano * signf(direccion_horizontal.x)

	var objetivo: Vector3 = _punto_mano.global_position + direccion_horizontal
	if not _punto_mano.global_position.is_equal_approx(objetivo):
		_punto_mano.look_at(objetivo, Vector3.UP)


# Devuelve la posición global desde donde nacen los proyectiles y la parábola de apuntado.
# No recibe parámetros. Devuelve: 'Vector3'.
func _obtener_origen_disparo() -> Vector3:
	if _punto_mano != null:
		return _punto_mano.global_position
	if _trayectoria is Node3D:
		return (_trayectoria as Node3D).global_position
	return Vector3.ZERO


# Traduce el índice numérico de la barra rápida (1, 2, 3) al valor correspondiente del enum TipoItem.
# Recibe: 'indice_slot' (int). Devuelve: 'TipoItem'.
func _convertir_slot_a_item(indice_slot: int) -> TipoItem:
	match indice_slot:
		1:
			return TipoItem.RESORTERA
		2:
			return TipoItem.ROCA
		3:
			return TipoItem.CANA_PESCAR
		_:
			return TipoItem.NINGUNO


# Cambia el puntero del ratón a una mira roja cuando la piedra está equipada y lo restaura para los demás ítems.
# No recibe parámetros y no devuelve valor (void).
func _actualizar_cursor() -> void:
	if item_actual == TipoItem.ROCA and _textura_mira_roja != null:
		Input.set_custom_mouse_cursor(_textura_mira_roja, Input.CURSOR_ARROW, Vector2(12, 12))
	else:
		Input.set_custom_mouse_cursor(null)


# Dibuja proceduralmente en memoria una imagen de 24x24 píxeles con forma de mira roja para lanzar piedras.
# No recibe parámetros y no devuelve valor (void).
func _crear_textura_mira_roja() -> void:
	var tam := 24
	var centro := Vector2(11.5, 11.5)
	var img := Image.create(tam, tam, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))

	var rojo := Color(0.95, 0.16, 0.16, 1.0)
	var borde := Color(0.12, 0.02, 0.02, 0.85)

	for y in tam:
		for x in tam:
			var d := Vector2(x, y).distance_to(centro)
			var en_aro := d >= 7.2 and d <= 9.5
			var en_cruz := (absf(x - centro.x) <= 1.0 and absf(y - centro.y) >= 3.0 and absf(y - centro.y) <= 10.5) \
				or (absf(y - centro.y) <= 1.0 and absf(x - centro.x) >= 3.0 and absf(x - centro.x) <= 10.5)
			var en_punto := d <= 1.6
			if en_aro or en_cruz or en_punto:
				img.set_pixel(x, y, rojo)
			elif (d >= 6.4 and d <= 10.3):
				img.set_pixel(x, y, borde)

	_textura_mira_roja = ImageTexture.create_from_image(img)


# Elimina el modelo 3D anterior en PuntoMano e instancia el correspondiente a la herramienta recién equipada.
# No recibe parámetros y no devuelve valor (void).
func _actualizar_modelo_en_mano() -> void:
	if is_instance_valid(instancia_resortera):
		instancia_resortera.queue_free()
		instancia_resortera = null

	if is_instance_valid(instancia_roca):
		instancia_roca.queue_free()
		instancia_roca = null

	if is_instance_valid(instancia_cana):
		instancia_cana.queue_free()
		instancia_cana = null

	if _punto_mano == null:
		return

	if item_actual == TipoItem.RESORTERA and escena_resortera_3d != null:
		instancia_resortera = escena_resortera_3d.instantiate()
		_punto_mano.add_child(instancia_resortera)
		_registrar_en_grupo_ignorar(instancia_resortera)

	elif item_actual == TipoItem.ROCA and escena_roca_3d != null:
		instancia_roca = escena_roca_3d.instantiate() as Node3D
		if instancia_roca != null:
			instancia_roca.scale = Vector3.ONE * 0.85
			_punto_mano.add_child(instancia_roca)
			_registrar_en_grupo_ignorar(instancia_roca)

	elif item_actual == TipoItem.CANA_PESCAR and escena_cana_pescar_3d != null:
		instancia_cana = escena_cana_pescar_3d.instantiate() as CanaPescar
		_punto_mano.add_child(instancia_cana)
		_registrar_en_grupo_ignorar(instancia_cana)


# Añade el nodo equipado y todas sus colisiones hijas al grupo 'ignorar_trayectoria' para no bloquear los rayos.
# Recibe: 'raiz' (Node). Devuelve: void.
func _registrar_en_grupo_ignorar(raiz: Node) -> void:
	raiz.add_to_group("ignorar_trayectoria")
	for hijo in raiz.find_children("*", "CollisionObject3D", true, false):
		hijo.add_to_group("ignorar_trayectoria")
