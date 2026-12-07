class_name SistemaSogas
extends Node3D
## Sogas de las tres plataformas (lavadora, tendedero y despacho), dos por plataforma.
## El desgaste se VE sobre la propia soga: pasa de su color original (madera) a rojo a medida que se gasta.
##   Cada prenda lanzada desgasta UNA soga elegida al AZAR entre las seis (no depende de dónde esté el pirata).
##   Desgaste total (resistencia 0) -> la soga queda CRÍTICA: parpadea en rojo y tiene T_ROTURA (10 s) para repararse.
##   Reparada a tiempo              -> no cuesta nada.
##   Pasan los 10 s sin repararla   -> la soga se ROMPE y la plataforma queda DESESTABILIZADA. Repararla ya cuesta
##                                     COSTO_REPARACION (15 monedas); sin monedas suficientes no se puede reparar.
##   El estado de las sogas pasa de un nivel a otro (datos()/cargar()): lo que no se repara sigue igual.
##   Las dos sogas rotas            -> la plataforma se suelta y se PIERDE el nivel.
##   Bajo 30 de resistencia         -> la franja de la resortera se angosta (0,3 s -> 0,15 s) y el sol se pone en alerta.
## Reparar: mantener una tecla 2 s con el personaje JUNTO A LA SOGA (a menos de ALCANCE_REPARACION en x). Cada soga
## se repara por separado. La tecla la lee quien controla al jugador (el controlador del nivel).
##
## DISTRIBUCIÓN (vista desde arriba, igual que el esquema del equipo; coordenadas del mapa de Isabella):
##   La plataforma CENTRAL (donde camina el pirata) queda en medio y cada plataforma cuelga de ella con 2 sogas:
##     LAVADORA (arriba)    -> 2 sogas en el hueco entre la lavadora y la central
##     TENDEDERO (abajo)    -> 2 sogas en el hueco entre la central y el tendedero
##     DESPACHO (izquierda) -> 2 sogas EN DIAGONAL entre el despacho y la central

signal soga_cambio(plataforma: String, indice: int, resistencia: float)
signal plataforma_desestabilizada(plataforma: String, desestabilizada: bool)
signal reparacion_progreso(plataforma: String, fraccion: float)
signal reparacion_cobrada(costo: int)
signal reparacion_sin_fondos(costo: int)                  # quiso reparar una soga rota sin tener las monedas
signal soga_en_peligro(plataforma: String, indice: int)   # el desgaste llegó al máximo: empiezan los 10 s
signal soga_rota(plataforma: String, indice: int)         # pasaron los 10 s sin repararla
signal nivel_perdido

const RES_MAX := 100.0
const UMBRAL_PELIGRO := 30.0
const T_REPARAR := 2.0
const RES_REPARADA := 50.0
## Segundos que tiene el jugador para reparar una soga con el desgaste al máximo antes de que se rompa.
const T_ROTURA := 10.0
## Lo que cuesta reparar una soga YA ROTA (si se repara antes de romperse, no cuesta nada).
const COSTO_REPARACION := 15
## Resistencia con la que llega al siguiente nivel una soga que al terminar estaba en cuenta regresiva (a 0 pero sin
## romperse todavía): no llega rota, llega buena pero con la vida mínima.
const RES_AL_PASAR_NIVEL := 10.0
const MADERA := Color("#8B5A2B")
const ROJO := Color("#D63A3A")
## Etapas de desgaste (0 = sana ... 3 = crítica): la resistencia por debajo de cada umbral sube de etapa.
const UMBRALES_ETAPA := [70.0, 45.0, 30.0]
const COLORES_ETAPA := [Color("#8B5A2B"), Color("#E3B52E"), Color("#F27A1D"), Color("#D63A3A")]
const BRILLO_ETAPA := [0.0, 0.8, 1.7, 2.6]            # fuerza del brillo de la soga en cada etapa
const GROSOR_ETAPA := [1.0, 1.0, 1.25, 1.5]           # la soga se engorda a medida que se desgasta, se nota de lejos
const NOMBRES_ETAPA := ["", "Gastada", "Dañada", "Crítica"]
## Cuántos segundos se muestra el cartel con el nombre de la etapa cuando la soga empeora.
const T_AVISO_ETAPA := 3.0
const ROJO_VIVO := Color("#FF2A2A")      # fase clara del parpadeo
const ROJO_OSCURO := Color("#4A0D0D")    # fase oscura del parpadeo
## A cuántos metros (en x) de la soga tiene que estar la mano del pirata para poder repararla.
const ALCANCE_REPARACION := 1.0
## Las sogas del despacho cuelgan del borde izquierdo de la plataforma central, así que con 1 m el pirata tenía que
## pararse casi en el vacío. Con este alcance mayor puede repararlas desde bien adentro de la plataforma.
const ALCANCE_DESPACHO := 2.0

# Por plataforma y para cada una de sus 2 sogas:
#   ext   = los dos extremos de cada soga EN COORDENADAS DEL MUNDO [desde, hasta]: del borde de la plataforma al
#           borde de la central. La soga se dibuja como una barra entre esos dos puntos (recta o en diagonal).
#   x     = en qué x del mundo hay que estar parado para repararla
#   ancla = valor (x del tiro; z en el despacho) con el que se elige qué soga se desgasta
# Lavadora y tendedero: sogas rectas. Despacho: dos sogas en diagonal (en "V" abierta hacia el despacho) que
# convergen en el borde izquierdo de la plataforma central, como en el esquema del equipo.
const SOGAS := {
	"lavadora": {
		"ext": [[Vector3(2.0, 0.07, -2.0), Vector3(2.0, 0.07, 0.13)],
				[Vector3(5.6, 0.07, -2.0), Vector3(5.6, 0.07, 0.13)]],
		"x": [2.0, 5.6], "ancla": [2.0, 3.2]},
	"tendedero": {
		"ext": [[Vector3(3.2, 0.07, 1.63), Vector3(3.2, 0.07, 3.70)],
				[Vector3(6.7, 0.07, 1.63), Vector3(6.7, 0.07, 3.70)]],
		"x": [3.2, 6.7], "ancla": [5.0, 7.0]},
	"despacho": {
		"ext": [[Vector3(-0.02, 0.07, -0.6), Vector3(1.46, 0.07, 0.48)],
				[Vector3(-0.02, 0.07, 3.17), Vector3(1.46, 0.07, 1.39)]],
		"x": [0.72, 0.72], "ancla": [0.4, 1.35]},
}

## Dónde va el cartel de cada soga, SOBRE la propia soga (medido con tools/t_verifica.gd para que no tape ninguna plataforma):
## [t, dy, escala] = punto de la soga (0 = un extremo, 1 = el otro), desplazamiento vertical y tamaño relativo del texto.
const CARTELES := {
	"lavadora0": [0.5, -0.3, 1.0], "lavadora1": [0.5, -0.3, 1.0],
	"tendedero0": [0.5, -0.3, 1.0], "tendedero1": [0.35, -0.3, 0.8],
	"despacho0": [0.55, -0.35, 0.8], "despacho1": [0.75, -0.7, 1.0],
}

@export var sistema_sol: SistemaSol
## Desgaste que sufre la soga elegida al azar por cada prenda lanzada (de 100 de resistencia: con 2 golpes sobre la
## misma soga llega a 0, empieza a parpadear y comienza la cuenta atrás de 10 s). Con seis sogas al azar, ya en el
## nivel 1 alguna llega a 0 y hay que repararla.
@export var desgaste_por_lanzamiento := 50.0
## Desgaste de las sogas del despacho por cada pedido entregado (3 entregas sobre la misma soga la dejan en 0).
@export var desgaste_por_pedido := 34.0
## Multiplica todo el desgaste. Útil para DEMOSTRAR la mecánica sin jugar el nivel entero (por ejemplo 10).
@export var multiplicador_desgaste := 1.0
@export var modo_prueba := false
## Generador del azar del desgaste (las pruebas le ponen una semilla fija).
var rng := RandomNumberGenerator.new()
## Pregunta si hay monedas para pagar una reparación (el nivel la pone: recibe el costo y devuelve true/false).
## Sin validador, siempre se puede pagar.
var puede_pagar: Callable = Callable()

var sogas := {
	"lavadora": [RES_MAX, RES_MAX],
	"tendedero": [RES_MAX, RES_MAX],
	"despacho": [RES_MAX, RES_MAX],
}
var progreso := {"lavadora": 0.0, "tendedero": 0.0, "despacho": 0.0}
var desestab := {"lavadora": false, "tendedero": false, "despacho": false}
var visuales := {}
## Segundos que le quedan a cada soga CRÍTICA antes de romperse (-1 = no está crítica).
var tiempo_rotura := {
	"lavadora": [-1.0, -1.0],
	"tendedero": [-1.0, -1.0],
	"despacho": [-1.0, -1.0],
}
## Sogas ya rotas (repararlas cuesta COSTO_REPARACION).
var rotas := {
	"lavadora": [false, false],
	"tendedero": [false, false],
	"despacho": [false, false],
}
var avisos := {}                           # "plataforma+indice" -> cartel 3D "R" sobre la soga en peligro o rota
var _etapa_previa := {}                    # "plataforma+indice" -> última etapa pintada (para detectar cuándo empeora)
var _aviso_hasta := {}                     # "plataforma+indice" -> segundo hasta el que se muestra el cartel de etapa
var barras_reparacion := {}                # plataforma -> barrita 3D que se llena mientras se repara
var _indice_reparando := {"lavadora": -1, "tendedero": -1, "despacho": -1}   # soga que se está reparando
var perdido := false
var plataforma_cercana := ""
var reparacion_bloqueada := false


func _ready() -> void:
	rng.randomize()
	_crear_visuales()
	_montar_controlador.call_deferred()
	if modo_prueba:
		soga_cambio.connect(func(p, i, r): print("soga ", p, " ", i, ": ", snappedf(r, 0.1)))
		plataforma_desestabilizada.connect(func(p, d): print("plataforma ", p, " desestabilizada: ", d))
		nivel_perdido.connect(func(): print("nivel perdido"))
		reparacion_cobrada.connect(func(c): print("cobro de reparación: ", c))


## Si el nivel lo dirige GestorNivel1 (borrador_nivel_1.tscn), crea el ControladorSogas que conecta las sogas y el
## loro con ese nivel. En juego/nivel.tscn lo hace NivelControlador, y en escenas de prueba no se crea nada.
func _montar_controlador() -> void:
	if modo_prueba or get_node_or_null("ControladorSogas") != null:
		return
	if get_tree().get_first_node_in_group("gestor_nivel") == null:
		return
	var c := ControladorSogas.new()
	c.name = "ControladorSogas"
	add_child(c)


# ------------------------------------------------------------------ Consultas
static func ancho_franja(resistencia: float) -> float:
	return 0.15 if resistencia < UMBRAL_PELIGRO else 0.3


func resistencia_minima_de(p: String) -> float:
	return minf(sogas[p][0], sogas[p][1])


func resistencia_minima() -> float:
	var m := RES_MAX
	for p: String in sogas.keys():
		for r: float in sogas[p]:
			m = minf(m, r)
	return m


## La plataforma con la soga más dañada (la que se repara si no se indica otra).
func plataforma_mas_danada() -> String:
	var peor := "lavadora"
	var menor := RES_MAX + 1.0
	for p: String in sogas.keys():
		for r: float in sogas[p]:
			if r < menor:
				menor = r
				peor = p
	return peor


## La soga DAÑADA más urgente que está al alcance de esa x (la de menor resistencia): {"p": plataforma, "i": índice}.
## Devuelve {} si no hay ninguna dañada cerca.
func soga_cercana(x: float, alcance := ALCANCE_REPARACION) -> Dictionary:
	var mejor := {}
	var peor := RES_MAX
	for p: String in SOGAS.keys():
		var xs: Array = SOGAS[p]["x"]
		for i in 2:
			if absf(x - float(xs[i])) > _alcance_de(p, alcance):
				continue
			var r: float = sogas[p][i]
			if r < peor:
				peor = r
				mejor = {"p": p, "i": i}
	return mejor


## Alcance de reparación de una plataforma: el del despacho es mayor (ver ALCANCE_DESPACHO).
func _alcance_de(p: String, alcance: float) -> float:
	return maxf(alcance, ALCANCE_DESPACHO) if p == "despacho" else alcance


## ¿Hay alguna soga (sana o dañada) al alcance de esa x?
func hay_soga_cerca(x: float, alcance := ALCANCE_REPARACION) -> bool:
	for p: String in SOGAS.keys():
		for xs: float in SOGAS[p]["x"]:
			if absf(x - xs) <= _alcance_de(p, alcance):
				return true
	return false


## Copia de las resistencias, para guardarlas entre niveles (por ejemplo en EstadoJuego.sogas).
## Una soga que se rompió sigue en 0 (llega rota). Pero una que al terminar el nivel solo estaba en cuenta regresiva
## (en 0 sin romperse) se guarda con RES_AL_PASAR_NIVEL: llega buena, con la vida mínima.
func datos() -> Dictionary:
	var copia := sogas.duplicate(true)
	for p: String in copia.keys():
		for i in 2:
			if copia[p][i] <= 0.0 and not rotas[p][i]:
				copia[p][i] = RES_AL_PASAR_NIVEL
	return copia


# ------------------------------------------------------------------ Desgaste
## Cada prenda lanzada desgasta UNA soga al azar entre las seis que aún trabajan (ni rotas ni ya en 0).
## Los parámetros se conservan solo por compatibilidad con quien llama: el desgaste ya no depende del lado ni de la x.
func registrar_lanzamiento(_lado := "", _x := NAN) -> void:
	if perdido:
		return
	var candidatas: Array = []
	for p: String in sogas.keys():
		for i in 2:
			if sogas[p][i] > 0.0 and not rotas[p][i]:
				candidatas.append([p, i])
	if candidatas.is_empty():
		return
	var c: Array = candidatas[rng.randi_range(0, candidatas.size() - 1)]
	_poner(c[0], c[1], sogas[c[0]][c[1]] - desgaste_por_lanzamiento * multiplicador_desgaste)


func registrar_pedido(z := NAN) -> void:
	_desgastar("despacho", z, desgaste_por_pedido)


# ------------------------------------------------------------------ Reparación
## Un paso de reparación. Devuelve true cuando se completa.
## Repara la soga `indice` de la plataforma (sin indicarlo, la más urgente: la de menor resistencia).
## Si estaba ROTA, cobra COSTO_REPARACION (y si no hay monedas suficientes no se repara); si todavía no se había roto (aunque estuviera parpadeando), no cobra nada.
func reparar(p: String, delta: float, indice := -1) -> bool:
	if perdido:
		return false
	var i := indice if indice >= 0 else (0 if sogas[p][0] <= sogas[p][1] else 1)
	var actual: float = sogas[p][i]
	if actual >= RES_MAX:
		return false
	if rotas[p][i] and puede_pagar.is_valid() and not puede_pagar.call(COSTO_REPARACION):
		reparacion_sin_fondos.emit(COSTO_REPARACION)      # soga rota y sin monedas: no se puede reparar
		return false
	if _indice_reparando[p] != i:         # cambió de soga a mitad de la reparación: se empieza de cero
		progreso[p] = 0.0
		_indice_reparando[p] = i
	progreso[p] += delta
	reparacion_progreso.emit(p, clampf(progreso[p] / T_REPARAR, 0.0, 1.0))
	if progreso[p] >= T_REPARAR:
		progreso[p] = 0.0
		reparacion_progreso.emit(p, 0.0)     # reparación terminada: se apaga el indicador de la soga
		var estaba_rota: bool = rotas[p][i]
		rotas[p][i] = false
		tiempo_rotura[p][i] = -1.0           # deja de estar crítica: se reinicia la cuenta de los 10 s
		_poner(p, i, RES_REPARADA if actual <= 0.0 else actual + RES_REPARADA)
		if estaba_rota:
			reparacion_cobrada.emit(COSTO_REPARACION)
		return true
	return false


func soltar_reparar(p: String) -> void:
	_indice_reparando[p] = -1
	if progreso[p] > 0.0:
		progreso[p] = 0.0
		reparacion_progreso.emit(p, 0.0)


## Llamar cada fotograma MIENTRAS la tecla de reparar está presionada.
## Una reparación completa no se repite sola: hay que soltar la tecla y volver a mantenerla.
func mantener_reparacion(p: String, delta: float, indice := -1) -> void:
	if reparacion_bloqueada:
		return
	if reparar(p, delta, indice):
		reparacion_bloqueada = true


## Llamar cuando se suelta la tecla de reparar.
func soltar_reparacion() -> void:
	reparacion_bloqueada = false
	for p: String in sogas.keys():
		soltar_reparar(p)


# ------------------------------------------------------------------ Niveles
## Carga resistencias guardadas (formato de datos()) y deja TODO coherente: repinta las sogas 3D,
## avisa al HUD con soga_cambio, recalcula plataformas inestables y el peligro del sol.
func cargar(guardado: Dictionary) -> void:
	perdido = false
	reparacion_bloqueada = false
	for p: String in sogas.keys():
		progreso[p] = 0.0
		_indice_reparando[p] = -1
		desestab[p] = false
		var v: Array = guardado.get(p, [RES_MAX, RES_MAX])
		for i in 2:
			sogas[p][i] = clampf(float(v[i]), 0.0, RES_MAX)
			rotas[p][i] = sogas[p][i] <= 0.0      # una soga que terminó el día en 0 amanece rota
			tiempo_rotura[p][i] = -1.0
			soga_cambio.emit(p, i, sogas[p][i])
			if visuales.has(p + str(i)):
				_pintar(p, i)
		_revisar(p)


func reiniciar() -> void:
	cargar({})
	if sistema_sol:
		sistema_sol.reiniciar_luz()


# ------------------------------------------------------------------ Interno
func _desgastar(p: String, coord: float, cantidad: float) -> void:
	if perdido:
		return
	var i := _soga_a_desgastar(p, coord)
	if rotas[p][i]:
		i = 1 - i                    # la soga rota ya no trabaja: toda la carga la lleva la otra
		if rotas[p][i]:
			return
	_poner(p, i, sogas[p][i] - cantidad * multiplicador_desgaste)


func _soga_a_desgastar(p: String, coord: float) -> int:
	if is_nan(coord):
		return 0 if sogas[p][0] >= sogas[p][1] else 1
	var anclas: Array = SOGAS[p]["ancla"]
	return 0 if absf(coord - float(anclas[0])) <= absf(coord - float(anclas[1])) else 1


func _poner(p: String, i: int, valor: float) -> void:
	sogas[p][i] = clampf(valor, 0.0, RES_MAX)
	if sogas[p][i] > 0.0:
		tiempo_rotura[p][i] = -1.0
	elif not rotas[p][i] and tiempo_rotura[p][i] < 0.0:
		tiempo_rotura[p][i] = T_ROTURA       # desgaste al máximo: empieza la cuenta de 10 s
		soga_en_peligro.emit(p, i)
	soga_cambio.emit(p, i, sogas[p][i])
	_pintar(p, i)
	_revisar(p)


func _romper(p: String, i: int) -> void:
	tiempo_rotura[p][i] = -1.0
	rotas[p][i] = true
	soga_rota.emit(p, i)
	_pintar(p, i)
	_revisar(p)


func _revisar(p: String) -> void:
	var inestable: bool = rotas[p][0] or rotas[p][1]
	if inestable != desestab[p]:
		desestab[p] = inestable
		plataforma_desestabilizada.emit(p, inestable)
	if rotas[p][0] and rotas[p][1] and not perdido:
		perdido = true
		nivel_perdido.emit()
		if sistema_sol:
			sistema_sol.anunciar_derrota()
	elif sistema_sol and not perdido:
		sistema_sol.poner_peligro(resistencia_minima())


func _crear_visuales() -> void:
	# Las posiciones de SOGAS están en coordenadas del mundo: se pasan a locales de este nodo.
	var origen := global_position if is_inside_tree() else position
	for p: String in SOGAS.keys():
		var extremos: Array = SOGAS[p]["ext"]
		for i in 2:
			var desde: Vector3 = extremos[i][0]
			var hasta: Vector3 = extremos[i][1]
			var m := MeshInstance3D.new()
			var caja := BoxMesh.new()
			caja.size = Vector3(desde.distance_to(hasta), 0.14, 0.14)   # barra a lo largo de la soga
			m.mesh = caja
			var mat := StandardMaterial3D.new()
			mat.emission_energy_multiplier = 0.9
			m.material_override = mat
			m.position = (desde + hasta) * 0.5 - origen
			m.rotation.y = -atan2(hasta.z - desde.z, hasta.x - desde.x)   # la gira hacia la dirección de la soga
			add_child(m)
			visuales[p + str(i)] = m
			# Cartel flotante que siempre mira a la cámara y se ve a través de los objetos.
			var cartel := Label3D.new()
			cartel.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			cartel.no_depth_test = true
			cartel.fixed_size = true
			cartel.font_size = 56
			cartel.outline_size = 22
			cartel.outline_modulate = Color.BLACK
			# El cartel va sobre su propia soga (no sobre las plataformas); posición y tamaño: ver CARTELES.
			var cfg: Array = CARTELES[p + str(i)]
			cartel.position = m.position + (hasta - desde) * (float(cfg[0]) - 0.5) + Vector3(0.0, float(cfg[1]), 0.0)
			cartel.pixel_size = 0.0014 * float(cfg[2])
			cartel.visible = false
			add_child(cartel)
			avisos[p + str(i)] = cartel
			_pintar(p, i)
		# Barrita que se llena mientras se repara; se coloca sobre la soga que se está reparando.
		var barra := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(1.0, 0.06, 0.12)
		barra.mesh = bm
		var bmat := StandardMaterial3D.new()
		bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		bmat.albedo_color = Color("#6FCF6F")
		barra.material_override = bmat
		barra.visible = false
		add_child(barra)
		barras_reparacion[p] = barra
	reparacion_progreso.connect(_mostrar_barra_reparacion)


func _mostrar_barra_reparacion(p: String, fraccion: float) -> void:
	var barra := barras_reparacion.get(p) as MeshInstance3D
	if barra == null:
		return
	var i: int = _indice_reparando[p]
	if i >= 0:
		barra.position = (visuales[p + str(i)] as MeshInstance3D).position + Vector3(0.0, 0.5, 0.0)
	barra.visible = fraccion > 0.0
	barra.scale.x = maxf(fraccion, 0.001) * 1.2


## Etapa de desgaste de una soga según su resistencia: 0 sana, 1 gastada, 2 dañada, 3 crítica.
static func etapa_de(resistencia: float) -> int:
	var e := 0
	for u: float in UMBRALES_ETAPA:
		if resistencia < u:
			e += 1
	return e


## Color de la soga según su etapa de desgaste (madera → ámbar → naranja → rojo).
static func color_por_desgaste(resistencia: float) -> Color:
	return COLORES_ETAPA[etapa_de(resistencia)]


func _pintar(p: String, i: int) -> void:
	var r: float = sogas[p][i]
	var m: MeshInstance3D = visuales[p + str(i)]
	var mat := m.material_override as StandardMaterial3D
	var e := etapa_de(r)
	m.visible = not rotas[p][i]            # la soga rota desaparece
	m.scale = Vector3(1.0, GROSOR_ETAPA[e], GROSOR_ETAPA[e])
	mat.albedo_color = COLORES_ETAPA[e]
	mat.emission_enabled = e > 0
	mat.emission = COLORES_ETAPA[e]
	mat.emission_energy_multiplier = BRILLO_ETAPA[e]
	var anterior: int = _etapa_previa.get(p + str(i), 0)
	_etapa_previa[p + str(i)] = e
	if e > anterior and not rotas[p][i] and is_inside_tree():
		_destellar(p, i, e)                 # la soga acaba de empeorar: destello + cartel con el nombre de la etapa
	_actualizar_aviso(p, i)


## Destello corto cuando una soga sube de etapa, y cartel con el nombre de la nueva etapa unos segundos.
func _destellar(p: String, i: int, e: int) -> void:
	var m: MeshInstance3D = visuales[p + str(i)]
	var mat := m.material_override as StandardMaterial3D
	var t := create_tween()
	mat.emission_enabled = true
	mat.emission_energy_multiplier = 6.0
	m.scale = Vector3(1.0, 2.2, 2.2)
	t.set_parallel(true)
	t.tween_property(mat, "emission_energy_multiplier", BRILLO_ETAPA[e], 0.5)
	t.tween_property(m, "scale", Vector3(1.0, GROSOR_ETAPA[e], GROSOR_ETAPA[e]), 0.5)
	_aviso_hasta[p + str(i)] = Time.get_ticks_msec() / 1000.0 + T_AVISO_ETAPA


## Cartel sobre la soga: cuenta atrás de 10 s mientras se puede reparar gratis, y el costo cuando ya se rompió.
func _actualizar_aviso(p: String, i: int) -> void:
	var cartel := avisos.get(p + str(i)) as Label3D
	if cartel == null:
		return
	var restante: float = tiempo_rotura[p][i]
	var base := 0.0014 * float((CARTELES[p + str(i)] as Array)[2])
	cartel.pixel_size = base                       # tamaño normal (el cartel de etapa es más pequeño, ver abajo)
	if rotas[p][i]:
		cartel.visible = true
		cartel.text = "¡ROTA! %d" % COSTO_REPARACION       # corto, para que quepa en el hueco de la soga sin pisar a los vecinos
		cartel.modulate = Color("#FFB020")
	elif restante >= 0.0:
		cartel.visible = true
		cartel.text = "¡R! %d s" % ceili(restante)
		cartel.modulate = ROJO_VIVO if fmod(Time.get_ticks_msec() / 1000.0 * 4.0, 1.0) < 0.5 else Color.WHITE
	elif _aviso_hasta.get(p + str(i), 0.0) > Time.get_ticks_msec() / 1000.0:
		var e := etapa_de(sogas[p][i])
		cartel.visible = e > 0
		cartel.pixel_size = base * 0.65            # más chico que el de cuenta atrás: no pisa las plataformas vecinas
		cartel.text = NOMBRES_ETAPA[e]
		cartel.modulate = COLORES_ETAPA[e].lightened(0.25)
	else:
		cartel.visible = false


## Parpadeo de las sogas críticas: cada vez más rápido a medida que se acaba el tiempo.
func _parpadear(p: String, i: int) -> void:
	var m: MeshInstance3D = visuales[p + str(i)]
	var mat := m.material_override as StandardMaterial3D
	var restante: float = tiempo_rotura[p][i]
	var urgencia := 1.0 - clampf(restante / T_ROTURA, 0.0, 1.0)
	var frecuencia := lerpf(2.0, 8.0, urgencia)                 # parpadeos por segundo
	var encendida := fmod(Time.get_ticks_msec() / 1000.0 * frecuencia, 1.0) < 0.5
	mat.albedo_color = ROJO_VIVO if encendida else ROJO_OSCURO
	mat.emission_enabled = encendida
	mat.emission = ROJO_VIVO
	mat.emission_energy_multiplier = 3.0
	# La barra late: engorda cuando está encendida para que se note de lejos.
	m.scale = Vector3(1.0, 2.2, 2.2) if encendida else Vector3.ONE
	_actualizar_aviso(p, i)


func _process(delta: float) -> void:
	_animar_etapas()
	if not perdido:
		for p: String in tiempo_rotura.keys():
			for i in 2:
				if tiempo_rotura[p][i] < 0.0:
					continue
				tiempo_rotura[p][i] -= delta
				if tiempo_rotura[p][i] <= 0.0:
					_romper(p, i)
				else:
					_parpadear(p, i)
	if not modo_prueba:
		return
	if Input.is_key_pressed(KEY_R):
		mantener_reparacion(plataforma_cercana if plataforma_cercana != "" else plataforma_mas_danada(), delta)
	else:
		soltar_reparacion()


## Latido lento de las sogas dañadas (etapa 2) y retirada del cartel de etapa cuando se acaba su tiempo.
func _animar_etapas() -> void:
	var ahora := Time.get_ticks_msec() / 1000.0
	for p: String in SOGAS.keys():
		for i in 2:
			var k: String = p + str(i)
			if _aviso_hasta.has(k) and _aviso_hasta[k] <= ahora:
				_aviso_hasta.erase(k)
				_actualizar_aviso(p, i)
			if tiempo_rotura[p][i] >= 0.0 or rotas[p][i] or etapa_de(sogas[p][i]) != 2:
				continue
			var mat := (visuales[k] as MeshInstance3D).material_override as StandardMaterial3D
			if mat != null and _aviso_hasta.get(k, 0.0) <= ahora:
				mat.emission_energy_multiplier = BRILLO_ETAPA[2] * (0.75 + 0.25 * sin(ahora * 3.0))


# ------------------------------------------------------------------ Teclas de prueba (solo con modo_prueba)
func _unhandled_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if not modo_prueba or k == null or not k.pressed or k.echo:
		return
	match k.keycode:
		KEY_1: registrar_lanzamiento()
		KEY_2: registrar_lanzamiento()
		KEY_3: _poner("lavadora", 0, 25.0)
		KEY_4: _poner("lavadora", 0, 0.0)
		KEY_5: _poner("lavadora", 1, 0.0)
		KEY_9: registrar_pedido(-0.4)
		KEY_U: _poner("despacho", 0, 0.0)
		KEY_I: _poner("despacho", 1, 0.0)
		KEY_H: print("sogas: ", sogas, " | perdido: ", perdido, " | bloqueada: ", reparacion_bloqueada)
		KEY_0: reiniciar()
