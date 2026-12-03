extends Control
## Le menu du jeu, du premier écran jusqu'au lancement de la partie :
##   1. Écran titre : « Appuie sur une touche ». Le premier qui appuie devient le joueur 1.
##   2. Menu principal : JOUER, EN LIGNE, COMMANDES, OPTIONS, ÉDITEUR, TOURNOI. Tant qu'on est dans le menu, chaque
##      nouvelle manette ou côté de clavier qui appuie sur une touche devient le joueur suivant.
##   3. Choix du personnage : chaque joueur fait défiler les persos (gauche / droite) et les armes
##      (haut / bas), puis valide.
##   4. Choix de la map (celles du jeu, puis celles faites dans l'éditeur), puis la partie se lance.
## ÉDITEUR : l'éditeur de map (à la souris et au clavier, voir scripts/editor/map_editor.gd).
## TOURNOI : créer un tournoi et voir son arbre, derrière un code (voir scripts/tournament/).
## EN LIGNE : créer un salon (on reçoit un code de 4 lettres à donner aux copains) ou en
## rejoindre un avec son code. Dans le salon, chacun choisit son perso et se dit prêt, puis
## l'hôte choisit la map et lance la partie (voir Online). Seul le joueur 1 joue en ligne.
##
## Commandes du menu, pour chaque joueur :
##   manette : stick ou croix pour choisir, A (ou Start) pour valider, B pour revenir
##   clavier gauche : Z Q S D, Espace / F / Entrée pour valider, Échap / C pour revenir
##   clavier droit : flèches, L / K pour valider, U / Retour arrière pour revenir
## Dans le choix du perso, chaque joueur peut se retirer de la partie : Y (manette), R (clavier
## gauche) ou I (clavier droit).
## (voir MenuInput pour la lecture des touches et UiKit pour les morceaux d'affichage communs)

enum Screen { TITLE, MAIN, CONTROLS, OPTIONS, CHARACTERS, MAPS, ONLINE, ONLINE_CODE, ONLINE_LOBBY, ONLINE_MAP, TOURNAMENT }

const MIN_PLAYERS := 2
const MAX_PLAYERS := 4
const GAME_SCENE := "res://scenes/main.tscn"
const EDITOR_SCENE := "res://scenes/editor.tscn"
const MAIN_BUTTONS := ["JOUER", "EN LIGNE", "COMMANDES", "OPTIONS", "ÉDITEUR", "TOURNOI"]
const ONLINE_BUTTONS := ["CRÉER UN SALON", "REJOINDRE UN SALON"]
const MIN_LIVES := 1
const MAX_LIVES := 5
const SLOT_SIZE := Vector2(230, 540)    ## taille fixe des cases du choix de perso (rien ne bouge)
const PREVIEW_SIZE := Vector2(120, 130) ## la zone où le perso est dessiné

var screen := Screen.TITLE
var change_scene_on_start := true        ## false dans les tests : on ne quitte pas la scène
var players: Array[Dictionary] = []      ## l'appareil de chaque joueur, dans l'ordre J1, J2...
var _choice := 0                         ## bouton sélectionné (menu principal, options)
var _character_choice: Array[int] = []   ## perso sélectionné par chaque joueur
var _weapon_choice: Array[int] = []      ## arme sélectionnée par chaque joueur
var _locked: Array[bool] = []            ## le joueur a validé son perso
var _map_choice := 0
var _maps: Array[String] = []            ## les maps qu'on peut choisir (voir GameSetup.all_maps())
var _input_reader := MenuInput.new()
var _blink_label: Label
var _blink_time := 0.0
var _content: VBoxContainer
var _pad_test_cells: Array = []          ## COMMANDES : [case "Manette", bouton/axe] allumée quand on appuie
var _pad_test_info: Label                ## COMMANDES : les manettes branchées (reconnues ou non)
var _code_letters: Array[String] = []    ## le code tapé pour rejoindre un salon
var _code_cursor := 0
var _tournament: TournamentMenu          ## les écrans du bouton TOURNOI
var _tournament_game := {}               ## le match de tournoi dont on choisit les persos (vide = partie normale)


func _ready() -> void:
	if MechaShowroom.requested():  # ?vitrine dans l'adresse : la vitrine des mechas (Ville, étape 4)
		get_tree().change_scene_to_file.call_deferred(MechaShowroom.SCENE)
		return
	InputBindings.fix_web_triggers()
	_tournament = TournamentMenu.new(_show)
	GameSetup.return_scene = ""  # une partie lancée d'ici revient ici
	var background := ColorRect.new()
	background.color = UiKit.BG_COLOR
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	_content = VBoxContainer.new()
	_content.alignment = BoxContainer.ALIGNMENT_CENTER
	_content.add_theme_constant_override("separation", 22)
	center.add_child(_content)
	add_child(BuildVersion.make_label())
	Input.joy_connection_changed.connect(_on_joy_connection_changed)
	Online.changed.connect(_on_online_changed)
	Online.closed.connect(_on_online_closed)

	# En revenant d'une partie, on garde les joueurs (et leur perso) et on va directement au menu principal.
	for i in GameSetup.player_devices.size():
		if GameSetup.player_devices[i].is_empty():
			continue  # un copain en ligne (il jouait sur un autre ordinateur)
		var device: Dictionary = GameSetup.player_devices[i][0]
		if device in players or not (device.type == "keyboard" or device.id in Input.get_connected_joypads()):
			continue
		_add_player(device)
		if i < GameSetup.player_characters.size():
			_character_choice[-1] = maxi(GameSetup.CHARACTERS.find(GameSetup.player_characters[i]), 0)
		if i < GameSetup.player_weapons.size():
			_weapon_choice[-1] = maxi(GameSetup.WEAPONS.find(GameSetup.player_weapons[i]), 0)
	screen = Screen.MAIN if not players.is_empty() else Screen.TITLE
	# Retour d'un match de tournoi : on revient sur l'arbre (le vainqueur y est déjà noté).
	if not GameSetup.tournament_match.is_empty():
		GameSetup.lives = GameSetup.tournament_match.previous_lives
		GameSetup.tournament_match = {}
		if not players.is_empty():
			_tournament.open_board()
			screen = Screen.TOURNAMENT
	# Retour d'une partie en ligne : dans le salon, ou sur l'écran EN LIGNE si la session est finie.
	if Online.is_online() and not Online.local_device.is_empty():
		_restore_online_player()
		screen = Screen.ONLINE_LOBBY
	elif Online.message != "" and not Online.local_device.is_empty():
		_restore_online_player()
		screen = Screen.ONLINE
	_show()


func _restore_online_player() -> void:
	if not Online.local_device in players:
		players.clear()
		_character_choice.clear()
		_weapon_choice.clear()
		_locked.clear()
		_add_player(Online.local_device)


func _process(delta: float) -> void:
	if _blink_label != null and is_instance_valid(_blink_label):
		_blink_time += delta
		_blink_label.modulate.a = 0.45 + 0.55 * absf(sin(_blink_time * 2.5))
	if screen == Screen.CONTROLS:
		_update_pad_test()


# --- Lecture des manettes et du clavier ---

func _input(event: InputEvent) -> void:
	if screen == Screen.ONLINE_CODE and _type_code_key(event):
		return
	if screen == Screen.TOURNAMENT and _tournament.type_key(event):
		_show()
		get_viewport().set_input_as_handled()
		return
	var press := _input_reader.read(event)
	if press.is_empty():
		if event is InputEventMouseButton and event.pressed and screen == Screen.TITLE:
			handle({"type": "keyboard", "layout": 0}, "confirm")
		return
	if press.stick and not (press.device in players):
		return  # un stick ne fait pas rejoindre (il peut bouger tout seul)
	handle(press.device, "confirm" if press.action == "start" else press.action)


## Un appareil vient d'appuyer sur une touche. action = "up", "down", "left", "right",
## "confirm", "back", ou "" pour une autre touche.
func handle(device: Dictionary, action: String) -> void:
	if screen == Screen.TITLE:
		_add_player(device)  # le premier qui appuie devient le joueur 1
		_go(Screen.MAIN)
		return
	if _is_online_screen():
		if not players.is_empty() and device == players[0]:  # en ligne, seul le joueur 1 joue
			_handle_online(action)
		return
	var player := players.find(device)
	if player == -1 and screen == Screen.CHARACTERS and not _tournament_game.is_empty():
		# Match de tournoi : une manette qui appuie se lie au prochain nom appelé (B = retour à l'arbre).
		if action == "back":
			_back_to_tournament_board()
		elif players.size() < _match_players().size():
			_add_player(device)
			_show()
		return
	if player == -1:
		# Un nouvel appareil appuie : il devient le joueur suivant (pas pendant le choix de la map).
		if screen != Screen.MAPS and players.size() < MAX_PLAYERS:
			_add_player(device)
			_show()
		return
	match screen:
		Screen.MAIN:
			_handle_main(action)
		Screen.CONTROLS:
			if action == "back":  # A ne fait pas revenir : on peut tester ses boutons sur cet écran
				_go(Screen.MAIN, 2)
		Screen.OPTIONS:
			_handle_options(action)
		Screen.CHARACTERS:
			_handle_characters(player, action)
		Screen.MAPS:
			_handle_maps(action)
		Screen.TOURNAMENT:
			_tournament.handle(action)
			if not _tournament.launch.is_empty():
				_prepare_tournament_match(_tournament.launch)
				_tournament.launch = {}
			elif _tournament.exited:
				_go(Screen.MAIN, 5)
			else:
				_show()


func _on_joy_connection_changed(id: int, connected: bool) -> void:
	if not connected:
		var player := players.find({"type": "joypad", "id": id})
		if player != -1:
			_remove_player(player)


# --- Ce que fait chaque écran ---

func _is_online_screen() -> bool:
	return screen in [Screen.ONLINE, Screen.ONLINE_CODE, Screen.ONLINE_LOBBY, Screen.ONLINE_MAP]


func _handle_main(action: String) -> void:
	match action:
		"up":
			_choice = posmod(_choice - 1, MAIN_BUTTONS.size())
			_show()
		"down":
			_choice = posmod(_choice + 1, MAIN_BUTTONS.size())
			_show()
		"confirm":
			_open_main_button(_choice)


func _open_main_button(index: int) -> void:
	_choice = index
	match index:
		0:
			for i in players.size():
				_locked[i] = false
			_go(Screen.CHARACTERS)
		1:
			Online.message = ""
			_go(Screen.ONLINE)
		2:
			_go(Screen.CONTROLS)
		3:
			_go(Screen.OPTIONS)
		4:
			if change_scene_on_start:
				get_tree().change_scene_to_file(EDITOR_SCENE)
		5:
			_tournament.open()
			_go(Screen.TOURNAMENT, 5)


func _handle_options(action: String) -> void:
	match action:
		"left":
			GameSetup.lives = maxi(GameSetup.lives - 1, MIN_LIVES)
			_show()
		"right":
			GameSetup.lives = mini(GameSetup.lives + 1, MAX_LIVES)
			_show()
		"back", "confirm":
			_go(Screen.MAIN, 3)


func _handle_characters(player: int, action: String) -> void:
	var count := GameSetup.CHARACTERS.size()
	match action:
		"left", "right":
			if not _locked[player]:
				_character_choice[player] = posmod(_character_choice[player] + (1 if action == "right" else -1), count)
				_show()
		"up", "down":
			if not _locked[player]:
				_weapon_choice[player] = posmod(_weapon_choice[player] + (1 if action == "down" else -1), GameSetup.WEAPONS.size())
				_show()
		"confirm":
			_locked[player] = true
			if _all_locked() and not _tournament_game.is_empty():
				_start_tournament_match()
			elif _all_locked():
				_go(Screen.MAPS)
			else:
				_show()
		"back":
			if _locked[player]:
				_locked[player] = false
				_show()
			elif not _tournament_game.is_empty():
				_back_to_tournament_board()
			elif player == 0:
				_go(Screen.MAIN, 0)
		"quit":
			if _tournament_game.is_empty():
				_remove_player(player)  # le joueur se retire (les suivants remontent d'une place)
			else:
				_unbind(player)  # match de tournoi : la manette se détache du nom
				_show()


func _all_locked() -> bool:
	return players.size() >= MIN_PLAYERS and not (false in _locked)


func _handle_maps(action: String) -> void:
	var count := _maps.size()
	match action:
		"left", "right":
			_map_choice = posmod(_map_choice + (1 if action == "right" else -1), count)
			_show()
		"confirm":
			_start_game()
		"back":
			for i in players.size():
				_locked[i] = false
			_go(Screen.CHARACTERS)


func _start_game() -> void:
	GameSetup.player_devices = []
	GameSetup.player_characters = []
	GameSetup.player_weapons = []
	for i in players.size():
		GameSetup.player_devices.append([players[i]])
		GameSetup.player_characters.append(GameSetup.CHARACTERS[_character_choice[i]])
		GameSetup.player_weapons.append(GameSetup.WEAPONS[_weapon_choice[i]])
	GameSetup.map_path = _maps[_map_choice]
	if change_scene_on_start:
		get_tree().change_scene_to_file(GAME_SCENE)


## START dans l'arbre du tournoi : la page d'appel du match. Les 2 noms sont appelés, chacun
## lie une manette (ou un côté du clavier) à son nom en appuyant dessus, choisit son perso et
## son arme ; la partie se lance sur la map et avec les vies réglées dans le tournoi.
func _prepare_tournament_match(game: Dictionary) -> void:
	while not players.is_empty():
		_unbind(players.size() - 1)
	_tournament_game = game
	_go(Screen.CHARACTERS)


## Détache une manette de la page d'appel (sans quitter l'écran).
func _unbind(index: int) -> void:
	players.remove_at(index)
	_character_choice.remove_at(index)
	_weapon_choice.remove_at(index)
	_locked.remove_at(index)


func _back_to_tournament_board() -> void:
	_tournament_game = {}
	for i in players.size():
		_locked[i] = false
	_tournament.open_board()
	_go(Screen.TOURNAMENT, 5)


## Les joueurs du match de tournoi en cours (sans les cases « exempt »), dans l'ordre de l'arbre.
func _match_players() -> Array:
	return _tournament_game.slots.filter(func(p: int) -> bool: return p >= 0)


func _start_tournament_match() -> void:
	var tournament := _tournament.tournament
	GameSetup.tournament_match = {
		"number": _tournament_game.number,
		"players": _match_players(),
		"names": _match_players().map(func(p: int) -> String: return tournament.players[p].name),
		"colors": _match_players().map(func(p: int) -> Color: return TournamentData.COLORS[tournament.players[p].color]),
		"qualified": TournamentData.qualified_count(_tournament_game),
		"previous_lives": GameSetup.lives,
	}
	GameSetup.lives = tournament.lives
	_maps.assign([tournament.map])
	_map_choice = 0
	_tournament_game = {}
	_start_game()


func _add_player(device: Dictionary) -> void:
	if device in players or players.size() >= MAX_PLAYERS:
		return
	players.append(device)
	_character_choice.append(0)
	_weapon_choice.append(0)
	_locked.append(false)


func _remove_player(index: int) -> void:
	players.remove_at(index)
	_character_choice.remove_at(index)
	_weapon_choice.remove_at(index)
	_locked.remove_at(index)
	if players.is_empty():
		_go(Screen.TITLE)
	elif screen == Screen.MAPS and players.size() < MIN_PLAYERS:
		_go(Screen.CHARACTERS)
	elif screen == Screen.CHARACTERS and _all_locked():
		_go(Screen.MAPS)
	else:
		_show()


func _go(to: Screen, choice := 0) -> void:
	screen = to
	_choice = choice
	_show()


# --- Affichage ---

## Redessine l'écran en cours.
func _show() -> void:
	for child in _content.get_children():
		_content.remove_child(child)
		child.queue_free()
	_blink_label = null
	_pad_test_cells = []
	_pad_test_info = null
	match screen:
		Screen.TITLE:
			_add_title(72)
			_content.add_child(UiKit.spacer(40))
			_blink_label = UiKit.label("Appuie sur une touche", 34)
			_content.add_child(_blink_label)
			_content.add_child(UiKit.label("manette ou clavier", 18, UiKit.TEXT_DIM))
		Screen.MAIN:
			_add_title(56)
			var buttons := VBoxContainer.new()  # plus serrés que le reste : 6 boutons doivent tenir
			buttons.add_theme_constant_override("separation", 10)
			for i in MAIN_BUTTONS.size():
				buttons.add_child(UiKit.menu_button(MAIN_BUTTONS[i], i == _choice, _open_main_button.bind(i), 60))
			_content.add_child(buttons)
			_content.add_child(UiKit.spacer(10))
			_content.add_child(_player_chips())
			_content.add_child(_join_hint())
		Screen.CONTROLS:
			_content.add_child(UiKit.label("COMMANDES", 44))
			_content.add_child(_controls_table())
			_pad_test_info = UiKit.label("", 18, UiKit.TEXT_DIM)
			_content.add_child(_pad_test_info)
			_content.add_child(UiKit.label("Appuie sur un bouton de ta manette : sa ligne s'allume.   B / Échap : retour", 18, UiKit.TEXT_DIM))
		Screen.OPTIONS:
			_content.add_child(UiKit.label("OPTIONS", 44))
			_content.add_child(UiKit.label("Vies par joueur :   <   %d   >" % GameSetup.lives, 30, UiKit.HIGHLIGHT))
			_content.add_child(UiKit.label("gauche / droite pour changer, B / Échap : retour", 18, UiKit.TEXT_DIM))
		Screen.CHARACTERS:
			if _tournament_game.is_empty():
				_content.add_child(UiKit.label("CHOISIS TON PERSONNAGE", 40))
			else:
				var tournament := _tournament.tournament
				var names: Array = _match_players().map(func(p: int) -> String: return tournament.players[p].name)
				_content.add_child(UiKit.label(" contre ".join(names), 40 if names.size() == 2 else 32))
				_content.add_child(UiKit.label("%s   ·   map : %s   ·   %d vies" % [TournamentData.round_name(_tournament_game.get("round_players", 2)),
					_tournament._map_name(tournament.map), tournament.lives], 20, UiKit.HIGHLIGHT))
			var slots := HBoxContainer.new()
			slots.alignment = BoxContainer.ALIGNMENT_CENTER
			slots.add_theme_constant_override("separation", 18)
			for i in (MAX_PLAYERS if _tournament_game.is_empty() else _match_players().size()):
				slots.add_child(_character_slot(i))
			_content.add_child(slots)
			var hint := "gauche / droite : perso, haut / bas : arme, A pour valider, B pour revenir"
			if not _tournament_game.is_empty():
				hint = "B : retour à l'arbre" if players.is_empty() else hint
			elif players.size() < MIN_PLAYERS:
				hint = "Il faut au moins 2 joueurs : appuie sur une touche d'une autre manette ou de l'autre côté du clavier"
			_content.add_child(UiKit.label(hint, 18, UiKit.TEXT_DIM))
		Screen.MAPS:
			_maps = GameSetup.all_maps()
			_map_choice = clampi(_map_choice, 0, _maps.size() - 1)
			_content.add_child(UiKit.label("CHOISIS LA MAP", 40))
			_content.add_child(_map_card())
			_content.add_child(UiKit.label("gauche / droite pour choisir, A pour lancer la partie, B pour revenir", 18, UiKit.TEXT_DIM))
		Screen.TOURNAMENT:
			_tournament.build(_content)
		_:
			_show_online()


func _add_title(size: int) -> void:
	_content.add_child(UiKit.label("BRAWLER DU SWAG", size))


## Les joueurs déjà connectés, en petites pastilles de leur couleur.
func _player_chips() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 14)
	for i in players.size():
		var chip := PanelContainer.new()
		chip.add_theme_stylebox_override("panel", UiKit.slot_style(Game.PLAYER_COLORS[i], true))
		var box := HBoxContainer.new()
		box.add_theme_constant_override("separation", 8)
		box.add_child(UiKit.device_icon(players[i], Game.PLAYER_COLORS[i], Vector2(44, 28)))
		box.add_child(UiKit.label("J%d" % (i + 1), 20, Game.PLAYER_COLORS[i]))
		chip.add_child(box)
		row.add_child(chip)
	return row


func _join_hint() -> Label:
	if players.size() >= MAX_PLAYERS:
		return UiKit.label("4 joueurs connectés", 18, UiKit.TEXT_DIM)
	return UiKit.label("Autres joueurs : appuie sur une touche de ta manette ou de l'autre côté du clavier pour rejoindre", 18, UiKit.TEXT_DIM)


## Une case du choix de perso : le joueur, son appareil, et le perso qu'il fait défiler.
## La case et chacune de ses lignes ont une taille fixe : changer de perso (plus grand, plus
## petit, description plus longue...) ne fait rien bouger à l'écran.
func _character_slot(index: int) -> PanelContainer:
	var color: Color = Game.PLAYER_COLORS[index]
	var title := "Joueur %d" % (index + 1)
	if not _tournament_game.is_empty() and index < _match_players().size():  # match de tournoi : le nom et la couleur du joueur
		var player: Dictionary = _tournament.tournament.players[_match_players()[index]]
		color = TournamentData.COLORS[player.color]
		title = player.name
	var joined := index < players.size()
	var panel := PanelContainer.new()
	panel.custom_minimum_size = SLOT_SIZE
	panel.add_theme_stylebox_override("panel", UiKit.slot_style(color, joined))
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	box.add_child(UiKit.label(title, 26, color if joined else Color(1, 1, 1, 0.3)))
	if not joined and not _tournament_game.is_empty():
		# Page d'appel : le nom appelé attend sa manette (le prochain à se lier clignote).
		panel.add_theme_stylebox_override("panel", UiKit.slot_style(color, index == players.size()))
		box.get_child(0).add_theme_color_override("font_color", color)
		box.add_child(UiKit.label("Appuie sur A" if index == players.size() else "en attente…", 22,
			Color.WHITE if index == players.size() else Color(1, 1, 1, 0.35)))
		return panel
	if not joined:
		box.add_child(UiKit.label("Appuie sur\nune touche\npour rejoindre", 18, Color(1, 1, 1, 0.35)))
		return panel
	var icon := UiKit.device_icon(players[index], color, Vector2(64, 40))
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(icon)
	var stats := load(GameSetup.CHARACTERS[_character_choice[index]]) as CharacterStats
	box.add_child(_character_preview(stats, color))
	var arrows := "%s" if _locked[index] else "<   %s   >"
	box.add_child(_fixed_row(UiKit.label(arrows % stats.display_name, 22), 32))
	# La description a toujours 3 lignes de place : une description plus longue ou plus courte
	# ne change pas la hauteur de la case.
	var description_box := Control.new()
	description_box.custom_minimum_size = Vector2(200, 60)
	description_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var description := UiKit.label(stats.description, 14, UiKit.TEXT_DIM)
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	description.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	description_box.add_child(description)
	box.add_child(description_box)
	box.add_child(_weapon_rows(load(GameSetup.WEAPONS[_weapon_choice[index]]) as WeaponStats, not _locked[index]))
	if _locked[index]:
		box.add_child(_fixed_row(UiKit.label("PRÊT !", 24, UiKit.HIGHLIGHT), 34))
	else:
		box.add_child(_fixed_row(UiKit.label("%s pour valider" % _confirm_key(players[index]), 16, UiKit.TEXT_DIM), 34))
	box.add_child(_fixed_row(UiKit.label("%s : se retirer" % _quit_key(players[index]), 14, UiKit.TEXT_DIM), 22))
	return panel


## L'arme choisie : son nom (avec des flèches haut / bas tant qu'on peut en changer) et ce qu'elle fait.
## Hauteur fixe, comme le reste de la case.
func _weapon_rows(weapon: WeaponStats, can_change: bool) -> VBoxContainer:
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 2)
	var name_text := ("^  %s  v" if can_change else "%s") % weapon.display_name
	rows.add_child(_fixed_row(UiKit.label(name_text, 18, weapon.color), 26))
	var description_box := Control.new()
	description_box.custom_minimum_size = Vector2(200, 36)
	description_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var description := UiKit.label(weapon.description, 12, UiKit.TEXT_DIM)
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	description.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	description_box.add_child(description)
	rows.add_child(description_box)
	return rows


## Donne une hauteur fixe à une ligne de texte (centrée dedans), pour que rien ne bouge :
## le texte est posé dans une boîte de taille fixe, la taille de la police n'y change rien.
func _fixed_row(label: Label, height: float) -> Control:
	var row := Control.new()
	row.custom_minimum_size = Vector2(200, height)
	row.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.add_child(label)
	return row


## La touche pour se retirer de la partie, selon l'appareil du joueur.
func _quit_key(device: Dictionary) -> String:
	if device.type == "joypad":
		return "Y"
	return "R" if device.layout == 0 else "I"


## La touche pour valider, selon l'appareil du joueur.
func _confirm_key(device: Dictionary) -> String:
	if device.type == "joypad":
		return "A"
	return "Espace" if device.layout == 0 else "L"


## Le perso dessiné en grand (une barre de sa taille, à sa couleur), posé en bas d'une zone
## de taille fixe. Tous les persos sont dessinés à la même échelle : on voit qui est plus grand.
func _character_preview(stats: CharacterStats, color: Color) -> Control:
	var preview := Control.new()
	preview.custom_minimum_size = PREVIEW_SIZE
	preview.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var zoom := _preview_zoom()
	preview.draw.connect(func() -> void:
		var body := stats.body_size * zoom
		var origin := Vector2(preview.size.x / 2.0 - body.x / 2.0, preview.size.y - body.y)
		preview.draw_rect(Rect2(origin, body), color)
		preview.draw_rect(Rect2(origin + Vector2(body.x / 2.0 + 2.0, 12.0), Vector2(7, 7)), UiKit.BG_COLOR)
	)
	return preview


## L'échelle commune des aperçus : le plus grand perso remplit la zone (sans dépasser 1,7 fois).
func _preview_zoom() -> float:
	var biggest := Vector2.ONE
	for path in GameSetup.CHARACTERS:
		var size := (load(path) as CharacterStats).body_size
		biggest = Vector2(maxf(biggest.x, size.x), maxf(biggest.y, size.y))
	return minf(1.7, minf(PREVIEW_SIZE.x / biggest.x, PREVIEW_SIZE.y / biggest.y))


## La carte de la map choisie : son nom et un petit plan de son décor.
func _map_card() -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	var map := GameSetup.make_map(_maps[_map_choice])
	var rects: Array[Rect2] = []
	_collect_map_rects(map, Vector2.ZERO, rects)
	var map_name := map.map_name
	var area := map.blast_zone
	map.free()
	var preview := Control.new()
	preview.custom_minimum_size = Vector2(640, 300)
	preview.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	preview.draw.connect(func() -> void:
		preview.draw_rect(Rect2(Vector2.ZERO, preview.size), Color(1, 1, 1, 0.04))
		var bounds := rects[0] if not rects.is_empty() else Rect2(area)
		for r in rects:
			bounds = bounds.merge(r)
		bounds = bounds.grow(60)
		var k := minf(preview.size.x / bounds.size.x, preview.size.y / bounds.size.y)
		var offset := (preview.size - bounds.size * k) / 2.0
		for r in rects:
			preview.draw_rect(Rect2(offset + (r.position - bounds.position) * k, r.size * k), Color(0.62, 0.66, 0.8))
		preview.draw_rect(Rect2(Vector2.ZERO, preview.size), UiKit.HIGHLIGHT, false, 3.0)
	)
	box.add_child(preview)
	var arrows := "<   %s   >" if _maps.size() > 1 else "%s"
	box.add_child(UiKit.label(arrows % map_name, 30, UiKit.HIGHLIGHT))
	return box


## Trouve toutes les plateformes et murs d'une map (pour le petit plan).
func _collect_map_rects(node: Node, offset: Vector2, rects: Array[Rect2]) -> void:
	for child in node.get_children():
		var pos := offset
		if child is Node2D:
			pos += (child as Node2D).position
		if child is CollisionShape2D and (child as CollisionShape2D).shape is RectangleShape2D:
			var shape_size: Vector2 = ((child as CollisionShape2D).shape as RectangleShape2D).size
			rects.append(Rect2(pos - shape_size / 2.0, shape_size))
		elif child is MovingPlatform:
			var platform := child as MovingPlatform
			rects.append(Rect2(pos - platform.size / 2.0, platform.size))
		_collect_map_rects(child, pos, rects)


## Le tableau des commandes (le même que dans le README).
func _controls_table() -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 36)
	grid.add_theme_constant_override("v_separation", 8)
	var rows := [
		["", "Manette", "Clavier J1", "Clavier J2"],
		["Se déplacer", "Stick / croix", "Z Q S D", "Flèches"],
		["Sauter", "A", "Espace", "L"],
		["Attaque légère", "X", "F", "K"],
		["Attaque visée", "Stick droit", "-", "-"],
		["Attaque lourde (garder)", "Y", "R", "I"],
		["Dash", "LB", "G", "J"],
		["Courir / objet de déplacement", "LT", "Shift gauche", "Shift droit"],
		["Bloquer (garder)", "B", "C", "U"],
		["Objet", "RT", "E", "O"],
		["Lancer son arme", "RB", "A", "H"],
		["Pause", "Start", "Échap ou P", "Échap ou P"],
	]
	# Ce qui allume la case "Manette" de chaque ligne (test des boutons) : [boutons, axes]
	var pad_inputs := [
		[], [[JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT], [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y]],
		[[JOY_BUTTON_A], []], [[JOY_BUTTON_X], []], [[], [JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y]], [[JOY_BUTTON_Y], []],
		[[JOY_BUTTON_LEFT_SHOULDER], []], [[], [JOY_AXIS_TRIGGER_LEFT]], [[JOY_BUTTON_B], []],
		[[], [JOY_AXIS_TRIGGER_RIGHT]], [[JOY_BUTTON_RIGHT_SHOULDER], []], [[JOY_BUTTON_START], []],
	]
	for r in rows.size():
		for c in rows[r].size():
			var label := UiKit.label(rows[r][c], 20, UiKit.HIGHLIGHT if r == 0 else Color.WHITE)
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			grid.add_child(label)
			if c == 1 and r > 0:
				_pad_test_cells.append([label, pad_inputs[r]])
	return grid


## COMMANDES : allume la case "Manette" de ce qu'on appuie, et dit si chaque manette est reconnue.
## Une manette pas reconnue par le navigateur peut avoir ses boutons mélangés.
func _update_pad_test() -> void:
	var pads := Input.get_connected_joypads()
	for cell in _pad_test_cells:
		var on := false
		for pad in pads:
			for button in cell[1][0]:
				on = on or Input.is_joy_button_pressed(pad, button)
			for axis in cell[1][1]:
				on = on or absf(Input.get_joy_axis(pad, axis)) > 0.5
		(cell[0] as Label).add_theme_color_override("font_color", UiKit.HIGHLIGHT if on else Color.WHITE)
	if _pad_test_info != null:
		var lines := []
		for pad in pads:
			if Input.is_joy_known(pad):
				lines.append("Manette %d : reconnue" % (pad + 1))
			else:
				lines.append("Manette %d (%s) : pas reconnue, ses boutons peuvent être mélangés" % [pad + 1, Input.get_joy_name(pad)])
		_pad_test_info.text = "\n".join(lines) if not lines.is_empty() else "Aucune manette détectée (appuie sur un bouton)"


# --- Jeu en ligne ---

func _handle_online(action: String) -> void:
	match screen:
		Screen.ONLINE:
			match action:
				"up", "down":
					_choice = 1 - _choice
					_show()
				"confirm":
					_open_online_button(_choice)
				"back":
					Online.message = ""
					_go(Screen.MAIN, 1)
		Screen.ONLINE_CODE:
			_handle_code(action)
		Screen.ONLINE_LOBBY:
			_handle_lobby(action)
		Screen.ONLINE_MAP:
			match action:
				"left", "right":
					Online.choose_map(Online.map_index + (1 if action == "right" else -1))
				"confirm":
					Online.start_game()
				"back":
					_go(Screen.ONLINE_LOBBY)


func _open_online_button(index: int) -> void:
	_choice = index
	Online.local_device = players[0]
	if index == 0:
		Online.host()
		_go(Screen.ONLINE_LOBBY)
	else:
		_code_letters = []
		_code_cursor = 0
		_go(Screen.ONLINE_CODE)


## Taper le code du salon : au clavier on tape les lettres ; à la manette, haut / bas change
## la lettre, gauche / droite change de case.
func _handle_code(action: String) -> void:
	var letters := Online.CODE_LETTERS
	match action:
		"up", "down":
			while _code_letters.size() <= _code_cursor:
				_code_letters.append("A" if action == "up" else letters[-1])
				action = ""
			if action != "":
				var i := letters.find(_code_letters[_code_cursor])
				_code_letters[_code_cursor] = letters[posmod(i + (-1 if action == "up" else 1), letters.length())]
			_show()
		"left":
			_code_cursor = maxi(_code_cursor - 1, 0)
			_show()
		"right":
			_code_cursor = mini(_code_cursor + 1, mini(_code_letters.size(), 3))
			_show()
		"confirm":
			if _code_letters.size() == 4:
				Online.join("".join(_code_letters))
				_go(Screen.ONLINE_LOBBY)
		"back":
			_go(Screen.ONLINE, 1)


## Une touche du clavier pendant qu'on tape le code : une lettre, ou Retour arrière pour effacer.
func _type_code_key(event: InputEvent) -> bool:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return false
	var key := event as InputEventKey
	var letter := char(key.unicode).to_upper() if key.unicode > 0 else ""
	if letter.length() == 1 and Online.CODE_LETTERS.contains(letter):
		if _code_cursor < _code_letters.size():
			_code_letters[_code_cursor] = letter
		else:
			_code_letters.append(letter)
		_code_cursor = mini(_code_cursor + 1, 3)
		_show()
		return true
	if key.keycode == KEY_BACKSPACE:
		if not _code_letters.is_empty():
			_code_letters.pop_back()
		_code_cursor = mini(_code_letters.size(), 3)
		_show()
		return true
	return false


func _handle_lobby(action: String) -> void:
	var me := Online.my_index()
	if Online.status != Online.Status.LOBBY or me == -1:
		if action == "back":
			Online.leave()
			_go(Screen.ONLINE, 0)
		return
	var mine: Dictionary = Online.players[me]
	match action:
		"left", "right":
			if not mine.ready:
				var count := GameSetup.CHARACTERS.size()
				Online.choose(posmod(mine.character + (1 if action == "right" else -1), count), false)
		"up", "down":
			if not mine.ready:
				var weapons := GameSetup.WEAPONS.size()
				Online.choose(mine.character, false, posmod(mine.get("weapon", 0) + (1 if action == "down" else -1), weapons))
		"confirm":
			if not mine.ready:
				Online.choose(mine.character, true)
			elif Online.is_host and Online.all_ready():
				_go(Screen.ONLINE_MAP)
		"back":
			if mine.ready:
				Online.choose(mine.character, false)
			else:
				Online.leave()
				_go(Screen.ONLINE, 0)


func _on_online_changed() -> void:
	if screen == Screen.ONLINE_MAP and not Online.all_ready():
		screen = Screen.ONLINE_LOBBY
	if _is_online_screen():
		_show()


func _on_online_closed(_reason: String) -> void:
	if _is_online_screen():
		_go(Screen.ONLINE, 0)


func _show_online() -> void:
	match screen:
		Screen.ONLINE:
			_content.add_child(UiKit.label("EN LIGNE", 44))
			for i in ONLINE_BUTTONS.size():
				_content.add_child(UiKit.menu_button(ONLINE_BUTTONS[i], i == _choice, _open_online_button.bind(i)))
			if Online.message != "":
				_content.add_child(_online_message(20))
			_content.add_child(UiKit.label("Un seul joueur par ordinateur. Celui qui crée le salon donne le code aux copains.", 18, UiKit.TEXT_DIM))
			_content.add_child(UiKit.label("B / Échap : retour", 18, UiKit.TEXT_DIM))
		Screen.ONLINE_CODE:
			_content.add_child(UiKit.label("CODE DU SALON", 44))
			_content.add_child(UiKit.code_boxes(_code_letters, _code_cursor))
			_content.add_child(UiKit.label("Clavier : tape les lettres (Retour arrière pour effacer)", 18, UiKit.TEXT_DIM))
			_content.add_child(UiKit.label("Manette : haut / bas change la lettre, gauche / droite change de case", 18, UiKit.TEXT_DIM))
			_content.add_child(UiKit.label("A / Entrée : rejoindre      B / Échap : retour", 18, UiKit.TEXT_DIM))
		Screen.ONLINE_LOBBY:
			_content.add_child(UiKit.label("SALON  %s" % Online.code, 44))
			if Online.status != Online.Status.LOBBY:
				_content.add_child(_online_message(24))
				_content.add_child(UiKit.label("B / Échap : annuler", 18, UiKit.TEXT_DIM))
				return
			if Online.is_host:
				_content.add_child(UiKit.label("Donne ce code à tes copains pour qu'ils rejoignent", 18, UiKit.TEXT_DIM))
			var slots := HBoxContainer.new()
			slots.alignment = BoxContainer.ALIGNMENT_CENTER
			slots.add_theme_constant_override("separation", 18)
			for i in Online.MAX_PLAYERS:
				slots.add_child(_online_slot(i))
			_content.add_child(slots)
			var hint := "gauche / droite : perso      haut / bas : arme      A : prêt      B : quitter le salon"
			var me := Online.my_index()
			if me != -1 and Online.players[me].ready:
				hint = "B : je ne suis plus prêt"
				if Online.all_ready():
					hint = "A : choisir la map" if Online.is_host else "L'hôte choisit la map…"
			if Online.players.size() < 2:
				hint = "En attente des copains…      " + hint
			_content.add_child(UiKit.label(hint, 18, UiKit.TEXT_DIM))
		Screen.ONLINE_MAP:
			_content.add_child(UiKit.label("CHOISIS LA MAP", 40))
			_maps.assign(GameSetup.online_maps())  # en ligne : les maps du jeu et la Ville
			_map_choice = Online.map_index
			_content.add_child(_map_card())
			_content.add_child(UiKit.label("gauche / droite pour choisir, A pour lancer la partie, B pour revenir", 18, UiKit.TEXT_DIM))


## Le message du jeu en ligne (erreur ou attente), qui passe à la ligne s'il est long.
func _online_message(size: int) -> Label:
	var label := UiKit.label(Online.message, size, UiKit.HIGHLIGHT)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(900, 0)
	label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	return label


## Une case du salon en ligne : le joueur, son perso et s'il est prêt.
func _online_slot(index: int) -> PanelContainer:
	var color: Color = Game.PLAYER_COLORS[index]
	var joined := index < Online.players.size()
	var panel := PanelContainer.new()
	panel.custom_minimum_size = SLOT_SIZE
	panel.add_theme_stylebox_override("panel", UiKit.slot_style(color, joined))
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	if not joined:
		box.add_child(UiKit.label("Joueur %d" % (index + 1), 26, Color(1, 1, 1, 0.3)))
		box.add_child(UiKit.label("En attente…", 18, Color(1, 1, 1, 0.35)))
		return panel
	var player: Dictionary = Online.players[index]
	var mine: bool = player.id == Online.my_id
	var title := "Joueur %d" % (index + 1)
	if mine:
		title += " (toi)"
	elif player.id == 1:
		title += " (hôte)"
	box.add_child(_fixed_row(UiKit.label(title, 24, color), 34))
	var stats := load(GameSetup.CHARACTERS[player.character]) as CharacterStats
	box.add_child(_character_preview(stats, color))
	var arrows := "<   %s   >" if mine and not player.ready else "%s"
	box.add_child(_fixed_row(UiKit.label(arrows % stats.display_name, 22), 32))
	var description_box := Control.new()
	description_box.custom_minimum_size = Vector2(200, 60)
	description_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var description := UiKit.label(stats.description, 14, UiKit.TEXT_DIM)
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	description.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	description_box.add_child(description)
	box.add_child(description_box)
	box.add_child(_weapon_rows(load(GameSetup.WEAPONS[player.get("weapon", 0)]) as WeaponStats, mine and not player.ready))
	if player.ready:
		box.add_child(_fixed_row(UiKit.label("PRÊT !", 24, UiKit.HIGHLIGHT), 34))
	else:
		box.add_child(_fixed_row(UiKit.label("choisit son perso…", 16, UiKit.TEXT_DIM), 34))
	return panel
