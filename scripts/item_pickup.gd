class_name ItemPickup
extends Node2D
## Un objet qui tombe du ciel sur la map (voir game.gd) : on le ramasse en passant dessus,
## s'il n'a pas déjà un objet. On l'utilise ensuite avec RT (voir Fighter._tick_item).
##   pistolet : 5 balles, une par appui
##   grenade  : RT gardé = dégoupillée, plus on garde plus elle part loin, explose au bout de 3 s
##   bouclier : levé pendant 5 s, qui frappe dedans est projeté très loin
##   vie      : RT donne une vie en plus (jusqu'à Fighter.MAX_LIVES)
##   grappin  : 3 lancers vers l'adversaire le plus proche (voir Fighter._tick_grapple)
##   fusil, lance_roquette : Ville seulement (VILLE_KINDS), à 2 mains (voir Fighter.TWO_HANDED_ITEMS)
##   missiles : Ville seulement : RT en MECHA tire 4 missiles qui suivent l'ennemi. On peut le ramasser
##              à pied et le garder pour son mecha (un autre objet ramassé à pied le remplace).
##   balise   : Ville seulement (pas dans KINDS) : RT appelle un mecha, qui tombe du ciel (voir Game.call_mecha)
## Objets de déplacement (MOVE_KINDS, LT, à part de l'objet de RT ; voir Fighter.take_move_item) :
##   bottes   : bottes fusées, LT gardé = on fonce vers le stick gauche (Fighter.BOOTS_FUEL)
##   warp     : warp pack, appui sur LT = téléportation vers le stick gauche, compte comme une esquive (Fighter.WARP_CHARGES)
## Dessin très simple (une caisse de couleur avec une lettre) : à remplacer par un graphiste.

const KINDS := ["pistolet", "grenade", "bouclier", "vie", "grappin"]
const VILLE_KINDS := ["fusil", "lance_roquette"]  ## en plus dans la Ville (l'objet M "missiles" n'apparaît plus, Stain 2026-10-31)
const MOVE_KINDS := ["bottes", "warp"]  ## objets de déplacement : ils tombent à part (voir Game.MOVE_ITEM_SPAWN_TIME)
const SIZE := 26.0
const MAX_FALL := 600.0                 ## il tombe du ciel doucement (plus vite s'il est frappé)

var kind := "pistolet"
var ammo := -1                          ## arme à 2 mains jetée : ce qu'il reste dedans (-1 = neuve)
var thrown_by := -1                     ## jetée par ce joueur : il ne la reprend pas tout de suite...
var thrown_lock := 0.0                  ## ... pendant ce temps
var velocity := Vector2.ZERO
var body := LooseBody.new()             ## tombe, se pose, suit les plateformes, valdingue quand on le frappe
var hit_lock := 0.0                     ## vient d'être frappé : le même coup ne le refrappe pas
var _launched := false                  ## frappé, pas encore reposé
var simulate := true                    ## false chez un copain en ligne : il ne fait qu'afficher
var landed: bool:                       ## posé quelque part
	get:
		return body.resting


static func color_of(item_kind: String) -> Color:
	match item_kind:
		"pistolet":
			return Color(0.6, 0.62, 0.7)
		"grenade":
			return Color(0.45, 0.75, 0.35)
		"bouclier":
			return Color(0.45, 0.7, 1.0)
		"vie":
			return Color(1.0, 0.45, 0.6)
		"grappin":
			return Color(0.85, 0.6, 0.3)
		"balise":
			return Color(1.0, 0.2, 0.2)
		"fusil":
			return Color(0.35, 0.4, 0.3)
		"lance_roquette":
			return Color(0.55, 0.45, 0.3)
		"missiles":
			return Color(0.9, 0.35, 0.55)
		"bottes":
			return Color(1.0, 0.55, 0.15)
		"warp":
			return Color(0.65, 0.4, 1.0)
	return Color.WHITE


func _physics_process(delta: float) -> void:
	if kind == "balise" or kind in MOVE_KINDS:
		queue_redraw()  # elle clignote (objets de déplacement : leur halo pulse), aussi chez un copain en ligne
	if not simulate:
		return
	hit_lock -= delta
	thrown_lock -= delta
	if not _launched:
		velocity.y = minf(velocity.y, MAX_FALL)  # chute tranquille quand personne ne l'a frappé
	velocity = body.step(self, velocity, SIZE / 2.0, delta)
	if body.resting:
		_launched = false



## Un coup (ou une explosion) l'envoie valdinguer.
func launch(new_velocity: Vector2) -> void:
	velocity = new_velocity
	body.launch()
	_launched = true
	hit_lock = Game.LOOSE_HIT_LOCK


func rect() -> Rect2:
	return Rect2(position - Vector2.ONE * SIZE / 2.0, Vector2.ONE * SIZE)


func net_state() -> Array:
	return [kind, position]


func apply_net_state(data: Array) -> void:
	if kind != data[0]:
		kind = data[0]
		queue_redraw()
	position = data[1]


func _ready() -> void:
	queue_redraw()


func _draw() -> void:
	if kind == "balise":
		# Un petit losange rouge qui clignote
		var on := int(Time.get_ticks_msec() / 250) % 2 == 0
		var h := SIZE * 0.75
		draw_colored_polygon(PackedVector2Array([Vector2(0, -h), Vector2(h * 0.7, 0), Vector2(0, h), Vector2(-h * 0.7, 0)]),
			color_of(kind) if on else Color(1.0, 0.75, 0.75))
		draw_polyline(PackedVector2Array([Vector2(0, -h), Vector2(h * 0.7, 0), Vector2(0, h), Vector2(-h * 0.7, 0), Vector2(0, -h)]),
			Color(1, 1, 1, 0.9), 2.0)
		return
	if kind in MOVE_KINDS:
		# Objet de déplacement : un rond (les autres objets sont des caisses), pour qu'on les reconnaisse.
		# Un halo qui pulse autour, pour qu'on les repère de loin au milieu des autres objets.
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 160.0)
		draw_circle(Vector2.ZERO, SIZE * (0.95 + 0.25 * pulse), Color(color_of(kind), 0.18 + 0.12 * pulse))
		draw_arc(Vector2.ZERO, SIZE * (0.95 + 0.25 * pulse), 0.0, TAU, 32, Color(color_of(kind), 0.7), 2.0)
		draw_circle(Vector2.ZERO, SIZE * 0.6, Color(color_of(kind), 0.9))
		draw_arc(Vector2.ZERO, SIZE * 0.6, 0.0, TAU, 24, Color(1, 1, 1, 0.8), 2.0)
		draw_string(ThemeDB.fallback_font, Vector2(-SIZE / 2.0, 6.0), kind.left(1).to_upper(), HORIZONTAL_ALIGNMENT_CENTER,
			SIZE, 16, Color(0.08, 0.09, 0.13))
		return
	var box := Rect2(-Vector2.ONE * SIZE / 2.0, Vector2.ONE * SIZE)
	draw_rect(box, Color(color_of(kind), 0.9))
	draw_rect(box, Color(1, 1, 1, 0.8), false, 2.0)
	var font := ThemeDB.fallback_font
	var letter := "Gr" if kind == "grappin" else kind.left(1).to_upper()  # grenade = G
	if kind == "lance_roquette":
		letter = "R"
	draw_string(font, Vector2(-SIZE / 2.0, 6.0), letter, HORIZONTAL_ALIGNMENT_CENTER, SIZE, 16, Color(0.08, 0.09, 0.13))
