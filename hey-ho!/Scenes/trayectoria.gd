# 'extends' indica que el script hereda de 'Node' (nodo lógico base sin transformada 3D propia).
extends Node
# 'class_name' registra esta clase globalmente para poder referenciarla por su nombre en otros scripts.
class_name TrayectoriaResortera

# '@export' expone estas variables en el Inspector para ajustar el aspecto de la curva sin tocar código.
@export var cantidad_puntos: int = 45
@export var paso_tiempo: float = 0.05
@export var radio_punto: float = 0.07
@export var radio_marcador_caida: float = 0.18
@export var color_puntos: Color = Color(1.0, 1.0, 1.0, 0.95)
@export var color_marcador_caida: Color = Color(0.35, 0.95, 0.65, 1.0)
@export var altura_extra_arco: float = 1.45

# Variables privadas ('_' inicial) que almacenan las esferas visuales y su nodo contenedor en el mundo 3D.
var _contenedor_visual: Node3D = null
# 'Array[MeshInstance3D]' declara un arreglo tipado que solo acepta nodos de malla 3D.
var _puntos: Array[MeshInstance3D] = []
var _marcador_caida: MeshInstance3D = null
# Referencias a los materiales de la curva y del disco final para cambiar su color según la plataforma apuntada.
var _mat_punto: StandardMaterial3D = null
var _mat_caida: StandardMaterial3D = null

# Variables privadas que guardan el estado de prenda requerido por la plataforma apuntada y la velocidad enganchada.
var _estado_objetivo_actual: int = -1
var _velocidad_enganche_actual: Vector3 = Vector3.ZERO
var _referencias_cacheadas: bool = false
var _pos_central: Vector3 = Vector3.ZERO
var _tiene_central: bool = false
var _nodos_lavadoras: Array[Node3D] = []
var _nodos_tendedero: Array[Node3D] = []
var _nodo_despacho: Node3D = null


# Callback que ejecuta Godot una sola vez cuando el nodo entra en el árbol de escena.
# '-> void' indica que la función no devuelve ningún valor.
func _ready() -> void:
	# Crea un nodo 3D independiente ('top_level = true') para ubicar los puntos en coordenadas globales puras
	# sin que hereden la rotación o escala del personaje cuando gira.
	_contenedor_visual = Node3D.new()
	_contenedor_visual.top_level = true
	add_child(_contenedor_visual)
	_contenedor_visual.global_position = Vector3.ZERO
	_contenedor_visual.global_rotation = Vector3.ZERO

	_crear_puntos_visuales()
	ocultar_trayectoria()


# Construye en memoria las esferas de la parábola y el círculo azul plano donde caerá la prenda.
# No recibe parámetros y no devuelve valor (void).
func _crear_puntos_visuales() -> void:
	# Garantiza un tamaño visible en cámara aunque el Inspector tenga valores pequeños guardados.
	var radio_esfera: float = maxf(radio_punto, 0.11)
	var radio_circulo: float = maxf(radio_marcador_caida, 0.42)

	# 'SphereMesh' crea una geometría esférica procedural compartida por todos los puntos.
	var malla_punto := SphereMesh.new()
	malla_punto.radius = radio_esfera
	malla_punto.height = radio_esfera * 2.0

	# 'SHADING_MODE_UNSHADED' hace que los puntos brillen con su color puro sin sombras.
	_mat_punto = StandardMaterial3D.new()
	_mat_punto.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat_punto.albedo_color = Color(0.35, 0.78, 1.0, 0.95)

	for i in range(cantidad_puntos):
		var punto := MeshInstance3D.new()
		punto.mesh = malla_punto
		punto.material_override = _mat_punto
		punto.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_contenedor_visual.add_child(punto)
		_puntos.append(punto)

	# 'CylinderMesh' plano crea el círculo azul guía en el punto exacto de aterrizaje.
	var malla_caida := CylinderMesh.new()
	malla_caida.top_radius = radio_circulo
	malla_caida.bottom_radius = radio_circulo
	malla_caida.height = 0.05
	malla_caida.radial_segments = 24

	_mat_caida = StandardMaterial3D.new()
	_mat_caida.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat_caida.albedo_color = Color(0.15, 0.65, 1.0, 1.0)

	_marcador_caida = MeshInstance3D.new()
	_marcador_caida.mesh = malla_caida
	_marcador_caida.material_override = _mat_caida
	_marcador_caida.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_contenedor_visual.add_child(_marcador_caida)


# Simula el tiro parabólico, detecta la plataforma destino y engancha la parábola a esa estación.
# Recibe: 'origen' (Vector3 inicial en PuntoMano) y 'velocidad_inicial' (Vector3 del lanzamiento). Devuelve: void.
func mostrar_trayectoria(origen: Vector3, velocidad_inicial: Vector3) -> void:
	if velocidad_inicial.length_squared() < 0.01:
		ocultar_trayectoria()
		return

	_cachear_plataformas_si_falta()

	# 1. Simula el tiro libre inicial para saber hacia qué estación está apuntando el jugador.
	var impacto_libre: Dictionary = _simular_impacto_libre(origen, velocidad_inicial)
	var punto_referencia: Vector3 = impacto_libre.get(
		"position",
		origen + Vector3(velocidad_inicial.x, 0.0, velocidad_inicial.z) * 0.65
	)
	var collider_libre: Object = impacto_libre.get("collider", null)

	var objetivo: Dictionary = _resolver_objetivo_y_anclaje(collider_libre, punto_referencia, velocidad_inicial)
	_estado_objetivo_actual = objetivo["estado"]

	# 2. Si el tiro apunta a una plataforma válida, calcula la velocidad exacta para caer en su centro.
	if _estado_objetivo_actual >= 0 and objetivo["tiene_anclaje"]:
		var destino_exacto: Vector3 = objetivo["anclaje"]
		_velocidad_enganche_actual = _calcular_velocidad_balistica(origen, destino_exacto)
	else:
		_velocidad_enganche_actual = velocidad_inicial

	# 3. Dibuja los puntos visuales de la parábola usando la trayectoria final (ya enganchada si aplica).
	_dibujar_curva_visual(origen, _velocidad_enganche_actual)


# Traza la curva visual paso a paso usando la gravedad real del proyecto y posiciona el círculo azul de caída.
# Recibe: 'origen' (Vector3 inicial) y 'velocidad' (Vector3 de lanzamiento). Devuelve: void.
func _dibujar_curva_visual(origen: Vector3, velocidad: Vector3) -> void:
	var gravedad: float = ProjectSettings.get_setting("physics/3d/default_gravity") as float
	var vector_gravedad := Vector3(0.0, -gravedad, 0.0)
	var espacio_fisico: PhysicsDirectSpaceState3D = _contenedor_visual.get_world_3d().direct_space_state
	var exclusiones: Array[RID] = _obtener_rids_excluidos()

	var punto_anterior: Vector3 = origen
	var ultimo_punto_valido: Vector3 = origen
	var impacto_encontrado: bool = false

	for i in range(_puntos.size()):
		# Calcula el instante de tiempo 't' y aplica la ecuación cinemática: pos = p0 + v0*t + 0.5*g*t².
		var t: float = float(i + 1) * paso_tiempo
		var posicion_actual: Vector3 = origen + velocidad * t + 0.5 * vector_gravedad * t * t

		var query := PhysicsRayQueryParameters3D.create(punto_anterior, posicion_actual)
		query.exclude = exclusiones
		query.collide_with_areas = false
		query.collide_with_bodies = true

		var resultado: Dictionary = espacio_fisico.intersect_ray(query)
		if not resultado.is_empty():
			_puntos[i].visible = false
			if _marcador_caida != null:
				_marcador_caida.global_position = resultado.position + Vector3.UP * 0.05
				_marcador_caida.visible = true
			impacto_encontrado = true

			# Oculta los puntos restantes de la curva que quedarían por debajo de la superficie.
			for j in range(i + 1, _puntos.size()):
				_puntos[j].visible = false
			break

		_puntos[i].global_position = posicion_actual
		_puntos[i].visible = true
		punto_anterior = posicion_actual
		ultimo_punto_valido = posicion_actual

	# Si el arco termina sobre el agua (sin suelo sólido), mantiene el círculo guía al final de la curva.
	if not impacto_encontrado and _marcador_caida != null:
		_marcador_caida.global_position = ultimo_punto_valido
		_marcador_caida.visible = true


# Esconde todas las esferas blancas y el marcador verde cuando el jugador suelta o cancela el apuntado.
# No recibe parámetros y no devuelve valor (void).
func ocultar_trayectoria() -> void:
	_estado_objetivo_actual = -1
	_velocidad_enganche_actual = Vector3.ZERO
	for punto in _puntos:
		punto.visible = false
	if _marcador_caida != null:
		_marcador_caida.visible = false


# Devuelve el código numérico del estado de prenda requerido por la plataforma apuntada (-1 si no hay objetivo).
# No recibe parámetros. Devuelve: 'int' (0 = SUCIA, 1 = LAVADA, 2 = SECA, -1 = inválida).
func obtener_estado_objetivo() -> int:
	return _estado_objetivo_actual


# Devuelve la velocidad inicial calculada (enganchada a la estación si se apuntó hacia una plataforma válida).
# No recibe parámetros. Devuelve: 'Vector3'.
func obtener_velocidad_final() -> Vector3:
	return _velocidad_enganche_actual


# Tiñe los puntos de la parábola según el tipo de ropa de la plataforma o en rojo si el tiro no es válido.
# Recibe: 'estado_objetivo' (int) y 'tiene_disponible' (bool indicando si hay prendas de ese tipo). Devuelve: void.
func actualizar_color_objetivo(estado_objetivo: int, tiene_disponible: bool) -> void:
	if _mat_punto == null or _mat_caida == null:
		return

	if estado_objetivo < 0 or not tiene_disponible:
		_mat_punto.albedo_color = Color(0.95, 0.25, 0.25, 0.95)
		_mat_caida.albedo_color = Color(1.0, 0.2, 0.2, 1.0)
		return

	match estado_objetivo:
		PrendaProyectil.EstadoPrenda.SUCIA:
			_mat_punto.albedo_color = Color(0.76, 0.54, 0.26, 0.95)
			_mat_caida.albedo_color = Color(0.92, 0.68, 0.34, 1.0)
		PrendaProyectil.EstadoPrenda.LAVADA:
			_mat_punto.albedo_color = Color(0.35, 0.72, 0.95, 0.95)
			_mat_caida.albedo_color = Color(0.45, 0.85, 1.0, 1.0)
		PrendaProyectil.EstadoPrenda.SECA:
			_mat_punto.albedo_color = Color(0.98, 0.98, 0.95, 0.95)
			_mat_caida.albedo_color = Color(0.35, 0.95, 0.65, 1.0)


# Ejecuta una simulación rápida sin mover nodos visuales para detectar qué superficie toca el tiro libre.
# Recibe: 'origen' (Vector3) y 'velocidad' (Vector3). Devuelve: 'Dictionary' con los datos del impacto.
func _simular_impacto_libre(origen: Vector3, velocidad: Vector3) -> Dictionary:
	var gravedad: float = ProjectSettings.get_setting("physics/3d/default_gravity") as float
	var vector_gravedad := Vector3(0.0, -gravedad, 0.0)
	var espacio_fisico: PhysicsDirectSpaceState3D = _contenedor_visual.get_world_3d().direct_space_state
	var exclusiones: Array[RID] = _obtener_rids_excluidos()
	var punto_anterior: Vector3 = origen

	for i in range(_puntos.size()):
		var t: float = float(i + 1) * paso_tiempo
		var posicion_actual: Vector3 = origen + velocidad * t + 0.5 * vector_gravedad * t * t

		var query := PhysicsRayQueryParameters3D.create(punto_anterior, posicion_actual)
		query.exclude = exclusiones
		query.collide_with_areas = false
		query.collide_with_bodies = true

		var resultado: Dictionary = espacio_fisico.intersect_ray(query)
		if not resultado.is_empty():
			return resultado
		punto_anterior = posicion_actual

	return {}


# Determina qué tipo de prenda exige la zona apuntada y calcula el punto exacto donde debe aterrizar.
# Solo activa la asistencia automática cuando la parábola libre realmente alcanza la plataforma o queda muy cerca.
# Recibe: 'collider' (Object), 'punto_ref' (Vector3) y 'velocidad_libre' (Vector3). Devuelve: 'Dictionary'.
func _resolver_objetivo_y_anclaje(collider: Object, punto_ref: Vector3, _velocidad_libre: Vector3) -> Dictionary:
	# Si el tiro libre cae al agua (sin tocar ninguna superficie sólida), no aplica imán.
	if collider == null:
		return {"estado": -1, "tiene_anclaje": false, "anclaje": Vector3.ZERO}

	var estado_detectado := -1

	# 1. Revisa si el círculo azul tocó directamente una máquina o su plataforma correspondiente.
	var actual := collider as Node
	var raiz := get_tree().current_scene
	while actual != null and actual != raiz:
		var nombre := actual.name.to_lower()
		if actual.is_in_group("estacion_lavadora") or nombre.contains("lavadora"):
			estado_detectado = int(PrendaProyectil.EstadoPrenda.SUCIA)
			break
		if actual.is_in_group("estacion_tendedero") or nombre.contains("tendedero") or nombre.contains("gancho") or nombre.contains("soga"):
			estado_detectado = int(PrendaProyectil.EstadoPrenda.LAVADA)
			break
		if actual.is_in_group("despacho") or nombre.contains("despacho") or nombre.contains("barco"):
			estado_detectado = int(PrendaProyectil.EstadoPrenda.SECA)
			break
		actual = actual.get_parent()

	# 2. Asistencia suave por cercanía: si tocó un borde a menos de 2.0 m de una estación, ajusta el centro.
	var radio_asistencia := 2.0
	if estado_detectado < 0:
		var lavadora_cercana := _obtener_nodo_mas_cercano(_nodos_lavadoras, punto_ref)
		if lavadora_cercana != null and Vector2(punto_ref.x, punto_ref.z).distance_to(Vector2(lavadora_cercana.global_position.x, lavadora_cercana.global_position.z)) <= radio_asistencia:
			estado_detectado = int(PrendaProyectil.EstadoPrenda.SUCIA)

	if estado_detectado < 0:
		var tendedero_cercano := _obtener_nodo_mas_cercano(_nodos_tendedero, punto_ref)
		if tendedero_cercano != null and Vector2(punto_ref.x, punto_ref.z).distance_to(Vector2(tendedero_cercano.global_position.x, tendedero_cercano.global_position.z)) <= radio_asistencia:
			estado_detectado = int(PrendaProyectil.EstadoPrenda.LAVADA)

	if estado_detectado < 0 and is_instance_valid(_nodo_despacho):
		if Vector2(punto_ref.x, punto_ref.z).distance_to(Vector2(_nodo_despacho.global_position.x, _nodo_despacho.global_position.z)) <= radio_asistencia + 0.6:
			estado_detectado = int(PrendaProyectil.EstadoPrenda.SECA)

	if estado_detectado < 0:
		return {"estado": -1, "tiene_anclaje": false, "anclaje": Vector3.ZERO}

	# 3. Centra el punto final de aterrizaje sobre la estación detectada para asegurar un lanzamiento limpio.
	match estado_detectado:
		PrendaProyectil.EstadoPrenda.SUCIA:
			var lavadora := _obtener_nodo_mas_cercano(_nodos_lavadoras, punto_ref)
			if lavadora != null:
				return {
					"estado": estado_detectado,
					"tiene_anclaje": true,
					"anclaje": lavadora.global_position + Vector3(0.0, 0.45, 0.0)
				}
		PrendaProyectil.EstadoPrenda.LAVADA:
			var tendedero := _obtener_nodo_mas_cercano(_nodos_tendedero, punto_ref)
			if tendedero != null:
				return {
					"estado": estado_detectado,
					"tiene_anclaje": true,
					"anclaje": tendedero.global_position + Vector3(0.0, 0.55, 0.0)
				}
		PrendaProyectil.EstadoPrenda.SECA:
			if is_instance_valid(_nodo_despacho):
				return {
					"estado": estado_detectado,
					"tiene_anclaje": true,
					"anclaje": _nodo_despacho.global_position + Vector3(0.0, 0.25, 0.0)
				}

	return {"estado": estado_detectado, "tiene_anclaje": false, "anclaje": Vector3.ZERO}


# Calcula la velocidad inicial 3D exacta para que el proyectil describa un arco y caiga en 'destino'.
# Recibe: 'origen' (Vector3) y 'destino' (Vector3). Devuelve: 'Vector3'.
func _calcular_velocidad_balistica(origen: Vector3, destino: Vector3) -> Vector3:
	var gravedad: float = maxf(ProjectSettings.get_setting("physics/3d/default_gravity") as float, 0.1)
	var altura_cima: float = maxf(origen.y, destino.y) + altura_extra_arco

	var t_subida: float = sqrt(maxf(2.0 * (altura_cima - origen.y) / gravedad, 0.02))
	var t_bajada: float = sqrt(maxf(2.0 * (altura_cima - destino.y) / gravedad, 0.02))
	var t_total: float = maxf(t_subida + t_bajada, 0.1)

	var desplazamiento_xz := Vector3(destino.x - origen.x, 0.0, destino.z - origen.z)
	var vel_xz: Vector3 = desplazamiento_xz / t_total
	var vel_y: float = gravedad * t_subida

	return Vector3(vel_xz.x, vel_y, vel_xz.z)


# Busca cuál nodo de una lista (por ejemplo, Lavadora 1 o Lavadora 2) está más cerca de donde apunta el jugador.
# Recibe: 'lista' (Array[Node3D]) y 'referencia' (Vector3). Devuelve: 'Node3D'.
func _obtener_nodo_mas_cercano(lista: Array[Node3D], referencia: Vector3) -> Node3D:
	var mejor: Node3D = null
	var mejor_dist := INF
	var ref_xz := Vector2(referencia.x, referencia.z)

	for nodo in lista:
		if not is_instance_valid(nodo):
			continue
		var d := ref_xz.distance_to(Vector2(nodo.global_position.x, nodo.global_position.z))
		if d < mejor_dist:
			mejor_dist = d
			mejor = nodo
	return mejor


# Guarda en memoria las referencias a PlataformaCentral, lavadoras, tendedero y PlataformaDespacho una sola vez.
# No recibe parámetros y no devuelve valor (void).
func _cachear_plataformas_si_falta() -> void:
	if _referencias_cacheadas:
		return
	_referencias_cacheadas = true

	var escena := get_tree().current_scene
	if escena == null:
		return

	var central := escena.find_child("PlataformaCentral", true, false) as Node3D
	if central != null:
		_pos_central = central.global_position
		_tiene_central = true

	for nodo in get_tree().get_nodes_in_group("estacion_lavadora"):
		if nodo is Node3D:
			_nodos_lavadoras.append(nodo as Node3D)

	for nodo in get_tree().get_nodes_in_group("estacion_tendedero"):
		if nodo is Node3D:
			_nodos_tendedero.append(nodo as Node3D)

	_nodo_despacho = escena.find_child("PlataformaDespacho", true, false) as Node3D


# Recopila los identificadores físicos ('RID') del jugador, herramientas en mano y prendas en vuelo para que el raycast los ignore.
# No recibe parámetros. Devuelve: 'Array[RID]' (lista de identificadores de colisión a excluir).
func _obtener_rids_excluidos() -> Array[RID]:
	var rids: Array[RID] = []
	for grupo in ["prendas_proyectil", "ignorar_trayectoria"]:
		for nodo in get_tree().get_nodes_in_group(grupo):
			if nodo is CollisionObject3D:
				rids.append((nodo as CollisionObject3D).get_rid())

	# Sube por la jerarquía de nodos padres hasta el CharacterBody3D del jugador para excluir su cápsula de colisión.
	var padre: Node = get_parent()
	while padre != null:
		if padre is CollisionObject3D:
			rids.append((padre as CollisionObject3D).get_rid())
		padre = padre.get_parent()
	return rids
