class_name Balance
extends Resource
## Every tunable gameplay number lives here. Edit data/balance.tres in the inspector.

@export_group("Health and combat")
@export var max_hp := 100
@export var punch_damage := 10
@export var kick_damage := 15
@export var throw_player_damage_min := 15
@export var throw_player_damage_max := 20
@export var punch_windup := 0.10
@export var punch_time := 0.28
@export var punch_cooldown := 0.38
@export var punch_range := 1.35
@export var punch_knockback := 3.0
@export var kick_windup := 0.20
@export var kick_time := 0.48
@export var kick_cooldown := 0.85
@export var kick_range := 1.5
@export var kick_knockback := 7.5
@export var melee_item_windup := 0.22
@export var melee_item_time := 0.5
@export var melee_item_cooldown := 0.75
@export var melee_item_range := 1.7
@export var grab_range := 1.5
@export var grab_cooldown := 0.6
@export var hold_player_min := 3.0       ## Nobody gets free earlier by wriggling, and light hits on the carrier do not help either.
@export var hold_player_max := 4.5       ## Without any wriggling.
@export var struggle_per_press := 0.12
@export var regrab_immunity := 3.0
@export var flinch_time := 0.16
@export var combo_window := 1.5
@export var combo_hits_to_launch := 3
@export var cc_immunity := 1.6
@export var getup_time := 0.5
@export var ko_credit_window := 4.0
@export_group("Movement")
@export var walk_speed := 4.8
@export var walk_accel := 200.0     ## Starting, stopping and turning on the ground: at once, as in Llama Town.
@export var ground_accel := 55.0    ## Slowing down from anything faster than a walk, such as a dodge.
@export var ice_accel := 7.0
@export var air_accel := 18.0
@export var gravity := 20.0
@export var jump_velocity := 7.6
@export var trampoline_velocity := 12.2
@export var dodge_speed := 12.0
@export var dodge_time := 0.28
@export var dodge_cooldown := 1.2
@export var carry_speed_mul := 0.9
@export var heavy_speed_mul := 0.68
@export var hold_player_speed_mul := 0.6
@export var boost_speed_mul := 1.45
@export var slow_speed_mul := 0.5
@export_group("Energy: 1.0 is a full bar")
@export var run_speed_mul := 1.75
@export var run_time := 1.0               ## Seconds of running that empty a full bar.
@export var energy_regen_time := 10.0     ## Seconds that fill an empty bar while not running.
@export var throw_player_energy := 0.6    ## Paid at the throw, and needed to lift someone.
@export var jump_energy := 0.2             ## Every jump costs this much, and needs it.
@export var dodge_energy := 0.3            ## The same for a dodge.
@export var run_again_energy := 0.15      ## Whoever ran until the bar was empty can run again from here.
@export_group("Throwing")
@export var max_throw_distance := 5.0
@export var heavy_throw_distance := 4.0
@export var player_throw_distance := 4.0
@export var rocket_range := 8.0
@export var max_launch_distance := 6.0
@export var throw_up_velocity := 5.5
@export var projectile_life := 6.0
@export var trap_life := 14.0
@export var disarm_chance := 1.0        ## How often an enemy's hit knocks the weapon out of the hands: 1 always, 0.5 every other time.
@export var disarm_distance := 1.7      ## How far it flies.
@export var disarm_wait := 0.45         ## Seconds until somebody can pick it up again.
@export var max_projectiles := 28
@export_group("Match")
@export var countdown := 4.0
@export var round_time := 180.0
@export var overtime := 60.0
@export var round_end_time := 5.0
@export var respawn_time := 3.0
@export var spawn_protection := 2.0
@export var spawn_enemy_distance := 7.0
@export_group("Pickups")
@export var weight_common := 60.0
@export var weight_rare := 30.0
@export var weight_legendary := 10.0
@export var pickups_at_20_players := 14
@export var pickups_minimum := 5
@export var spawn_points := 30
@export var respawn_delay_min := 5.0
@export var respawn_delay_max := 10.0
@export var spawn_rate_limit := 0.5
@export var overtime_rate := 2.0
@export var dropped_life := 15.0
@export_group("Hazards")
@export var hazard_medium := 10
@export var hazard_big := 25              ## Boulder, press, swinging log, falling ice. Thrown rocks, tires and the like have the same number in data/items.
@export var cold_water := 10              ## For every fall into the hole in the ice.
@export var hazard_cooldown := 1.0
@export var sand_pull_edge := 0.4        ## Metres a second the quicksand drags towards its middle. Walking in it does 2.4.
@export var sand_pull_middle := 1.1
@export var sand_middle := 0.6           ## Swallows whoever is this deep in: 0 is the edge, 1 the very middle.
@export var sand_sink_time := 2.4        ## Seconds from there until the sand closes over the head.
@export var sand_jump_mul := 0.62
@export var swim_time := 1.5             ## Seconds in the icy water until one freezes.
@export var swim_speed := 3.1            ## Gets one 4.3 metres far before one freezes; the hole is 6.8 from its middle to its edge.
@export var swim_accel := 14.0
@export var swim_hop := 4.6              ## Out of the water, onto the ice.
@export_group("Bots: easy, normal, hard")
@export var bot_think_time := PackedFloat32Array([0.55, 0.32, 0.18])
@export var bot_attack_chance := PackedFloat32Array([0.35, 0.65, 0.9])
@export var bot_dodge_chance := PackedFloat32Array([0.05, 0.25, 0.55])
@export var bot_aim_error := PackedFloat32Array([0.5, 0.22, 0.06])
