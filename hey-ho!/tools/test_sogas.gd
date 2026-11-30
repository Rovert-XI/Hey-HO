extends SceneTree
var fallos := 0
var pruebas := 0
func check(c: bool, m: String) -> void:
	pruebas += 1
	if c:
		print("  ok   ", m)
	else:
		fallos += 1
		print("  FALLA ", m)
func _init() -> void:
	_correr()
func _correr() -> void:
	var esc := Node3D.new()
	var s := SistemaSol.new()
	s.name = "SistemaSol"
	var ciclo := CicloDia.new()
	ciclo.name = "CicloDia"
	s.add_child(ciclo)
	var luz := DirectionalLight3D.new()
	var we := WorldEnvironment.new()
	we.environment = Environment.new()
	s.sol = luz
	s.entorno = we
	var sg := SistemaSogas.new()
	sg.modo_prueba = false
	sg.sistema_sol = s
	esc.add_child(luz); esc.add_child(we); esc.add_child(s); esc.add_child(sg)
	root.add_child(esc)
	for i in 3:
		await process_frame
	var cambios := []
	var inestables := []
	var perdidos := [0]
	sg.soga_cambio.connect(func(p, i, r): cambios.append([p, i, r]))
	sg.plataforma_desestabilizada.connect(func(p, d): inestables.append([p, d]))
	sg.nivel_perdido.connect(func(): perdidos[0] += 1)

	print("[1] cargar(datos)")
	sg.cargar({"lavadora": [20.0, 0.0], "tendedero": [100.0, 80.0], "despacho": [100.0, 100.0]})
	check(cambios.size() == 6, "avisa las 6 sogas al HUD (soga_cambio x6): %d" % cambios.size())
	check(sg.sogas["lavadora"][0] == 20.0 and sg.sogas["lavadora"][1] == 0.0, "números cargados")
	check(sg.visuales["lavadora1"].visible == false and sg.visuales["lavadora0"].visible == true, "repinta: la soga en 0 desaparece, la de 20 se ve")
	var col: Color = (sg.visuales["lavadora0"].material_override as StandardMaterial3D).albedo_color
	check(col.r > SistemaSogas.MADERA.r + 0.05 and col.g < SistemaSogas.MADERA.g - 0.02, "la soga de 20 se ve rojiza")
	check(inestables.has(["lavadora", true]), "la lavadora queda inestable")
	check(is_equal_approx(s.peligro, SistemaSol.peligro_soga(0.0)), "el sol recibe el peligro máximo (soga en 0)")
	check(perdidos[0] == 0, "con una soga en 0 NO se pierde el nivel")

	print("[2] datos() es una copia")
	var copia := sg.datos()
	copia["lavadora"][0] = 99.0
	check(sg.sogas["lavadora"][0] == 20.0, "cambiar la copia no toca las sogas")

	print("[3] desgaste al azar y multiplicador")
	sg.cargar({})
	sg.rng.seed = 7
	sg.registrar_lanzamiento()
	var tocadas := 0
	for p: String in sg.sogas.keys():
		for r: float in sg.sogas[p]:
			if r == 50.0:
				tocadas += 1
	check(tocadas == 1, "un tiro desgasta UNA sola soga (-50): %d" % tocadas)
	sg.cargar({})
	var visto := {}
	for i in 60:
		sg.cargar({})
		sg.registrar_lanzamiento("izquierda", -1.0)      # el lado y la x ya no importan
		for p: String in sg.sogas.keys():
			for k in 2:
				if sg.sogas[p][k] < 100.0:
					visto[p + str(k)] = true
	check(visto.size() == 6, "con muchos tiros se desgastan las seis sogas (azar): %d de 6" % visto.size())
	sg.cargar({})
	sg.multiplicador_desgaste = 2.0
	sg.registrar_pedido(-0.4)
	check(sg.sogas["despacho"][0] == 32.0, "×2 en el despacho: -68")
	sg.multiplicador_desgaste = 1.0
	sg.cargar({"lavadora": [0.0, 100.0], "tendedero": [0.0, 100.0], "despacho": [100.0, 100.0]})
	for i in 40:
		sg.registrar_lanzamiento()
	check(sg.sogas["lavadora"][0] == 0.0 and sg.sogas["tendedero"][0] == 0.0, "las sogas en 0 no se siguen desgastando")
	check(SistemaSogas.T_ROTURA == 10.0 and SistemaSogas.COSTO_REPARACION == 15, "10 s para repararla y 15 monedas si se rompió")

	print("[3b] sin monedas no se repara una soga rota")
	sg.cargar({"lavadora": [0.0, 100.0], "tendedero": [100.0, 100.0], "despacho": [100.0, 100.0]})
	var sin_fondos := [0]
	var cobros := [0]
	sg.reparacion_sin_fondos.connect(func(_c): sin_fondos[0] += 1)
	sg.reparacion_cobrada.connect(func(_c): cobros[0] += 1)
	var oro := [10]
	sg.puede_pagar = func(c: int) -> bool: return oro[0] >= c
	for i in 150:
		sg.mantener_reparacion("lavadora", 1.0 / 60.0, 0)
	check(sg.sogas["lavadora"][0] == 0.0 and sin_fondos[0] > 0 and cobros[0] == 0, "con 10 monedas (cuesta 15) no se repara ni se cobra")
	oro[0] = 15
	for i in 150:
		sg.mantener_reparacion("lavadora", 1.0 / 60.0, 0)
	check(sg.sogas["lavadora"][0] == 50.0 and cobros[0] == 1, "con 15 monedas sí se repara y se cobra una vez")
	sg.soltar_reparacion()
	sg.cargar({"lavadora": [20.0, 100.0], "tendedero": [100.0, 100.0], "despacho": [100.0, 100.0]})
	oro[0] = 0
	for i in 150:
		sg.mantener_reparacion("lavadora", 1.0 / 60.0, 0)
	check(sg.sogas["lavadora"][0] == 70.0, "reparar una soga SIN romper es gratis aunque no haya monedas")
	sg.puede_pagar = Callable()

	print("[4] reparación pública")
	sg.cargar({"lavadora": [0.0, 100.0], "tendedero": [100.0, 100.0], "despacho": [100.0, 100.0]})
	check(sg.plataforma_mas_danada() == "lavadora", "plataforma_mas_danada = lavadora")
	for i in 150:                       # 2,5 s manteniendo
		sg.mantener_reparacion("lavadora", 1.0 / 60.0)
	check(sg.sogas["lavadora"][0] == 50.0, "tras 2 s sube a 50 (cuesta 20)")
	for i in 240:                       # sigue manteniendo 4 s más
		sg.mantener_reparacion("lavadora", 1.0 / 60.0)
	check(sg.sogas["lavadora"][0] == 50.0, "si no suelta, no se repite sola")
	sg.soltar_reparacion()
	for i in 130:
		sg.mantener_reparacion("lavadora", 1.0 / 60.0)
	check(sg.sogas["lavadora"][0] == 100.0, "al soltar y volver a mantener, sube a 100")
	check(inestables.has(["lavadora", false]), "la plataforma deja de ser inestable")

	print("[5] derrota y reiniciar")
	sg.cargar({})
	sg._poner("tendedero", 0, 0.0)
	sg._poner("tendedero", 1, 0.0)
	check(perdidos[0] == 0, "las dos en 0 todavía no pierden: tienen 10 s para repararse")
	sg._process(SistemaSogas.T_ROTURA + 0.1)   # pasan los 10 s sin repararlas: se rompen las dos
	check(perdidos[0] == 1 and sg.perdido, "las dos sogas de una plataforma rotas: nivel_perdido (una sola vez)")
	sg.registrar_lanzamiento()
	check(perdidos[0] == 1, "ya perdido: no se desgasta mas ni se avisa dos veces")
	sg.reiniciar()
	check(not sg.perdido and sg.sogas["tendedero"][0] == 100.0 and s.apagado == 1.0 and s.peligro == 0.0, "reiniciar deja sogas, luz y peligro como nuevos")
	print("== %d pruebas, %d fallos ==" % [pruebas, fallos])
	quit(1 if fallos > 0 else 0)
