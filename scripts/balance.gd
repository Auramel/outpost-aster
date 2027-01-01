class_name AsterBalance
extends Resource

const GARRISON_MAX := AsterGarrison.GARRISON_CAPACITY
# Relative value of the next rank, in each tuning's path order.
# Live damage, prices, population and availability are evaluated separately.
const COMMAND_DEFENSE := [
	[125,94,67,60,67], # T-1
	[104,89,61,0,66], # T-2 has no stabilization
	[105,95,72,61,72], # T-3
	[86,75,64,76,60,74,89], # T-4
	[75,57,65,58,51], # T-5
]
const COMMAND_DURABILITY := [85,78,88,83,60,55,72,69]
const COMMAND_ECONOMY := [145,132]
const COMMAND_DRONE := [86,91,77,43,41]
const COMMAND_ENGINEER := [74,88,51,46]
const COMMAND_FACTORY := [41,58,61,69]
const COMMAND_DELIVERY := [65,71,55]
const COMMAND_DEPOT := [48,78]
const COMMAND_REPLENISH := 420
const COMMAND_PRODUCE := 112

const COMMAND_PRICE_CAP := 5000
const MAX_GROUND_CAP := 140
const MAX_HORDE_CAP := 1500
const MARCH_SLOW := 1.80
const MARCH_FAST := 2.06
const MARCH_COMBAT_RADIUS := 65.0

@export_group("Игрок")
@export var player_hp: float = 100.0
@export var player_speed: float = 6.3
@export var sprint_speed_factor: float = 1.54
@export var crouch_speed_factor: float = 0.56
@export var jump_speed: float = 5.5
@export var rifle_magazine: int = 150
@export var rifle_reserve: int = 750
@export var rifle_damage: float = 24.0
@export var rifle_rate: float = 11.5
@export var rifle_range: float = 120.0
@export var rifle_reload: float = 2.10
@export var rifle_accuracy_gain: float = 0.35
@export var rifle_recoil_reduction: float = 0.325
@export_range(40.0, 105.0, 1.0) var hip_fov: float = 79.0
@export_range(30.0, 79.0, 1.0) var aim_fov: float = 55.0
@export_range(0.3, 1.0, 0.01) var aim_speed_factor: float = 0.78
@export_range(0.3, 1.0, 0.01) var aim_sensitivity_factor: float = 0.71
@export var repair_range: float = 4.1
@export var repair_rate: float = 29.0
@export var use_range: float = 3.25
@export var gate_access_time: float = 0.11
@export var gate_auto_close_delay := 15.0
@export var terminal_access_time: float = 0.065
@export var hospital_heal_rate: float = 15.0
@export_range(15, GARRISON_MAX, 1) var garrison_size := GARRISON_MAX
@export_range(0., 1.) var garrison_resupply := .25
@export_range(0., 1.) var garrison_wound := .35
@export var garrison_medic_bonus := .5
@export var garrison_replacement_delay := 120.
@export var garrison_flight := 9.
@export var garrison_landing := 3.
@export_range(0, 100) var command_income_percent := 60
@export var command_reserve := 300
# Additional spending beyond the income share leaves one orbital strike.
@export var command_surplus_reserve := 10000
@export var command_parallel_funds := 2500
@export var command_rapid_funds := 10000
@export_range(.5, 60., .5) var command_interval := 4.
@export_range(.05, .75, .05) var command_stock_trigger := .25

@export_group("База")
@export var wall_hp: float = 300.0
@export var wall_collision_fraction: float = 0.36
@export_range(0.1, 1.0, 0.01) var turret_foundation_fraction := 0.60
@export var core_hp: float = 680.0
@export var turret_hp: float = 185.0
@export var specialized_turret_hp := PackedFloat32Array([270.0, 225.0, 290.0, 400.0])
@export var turret_capacity: int = 1000
@export var turret_rate: float = 7.2
@export var turret_damage: float = 16.0
@export var turret_range: float = 38.0
@export var turret_turn_speed: float = 5.2

@export_group("Тюнинг")
@export var rate_gain: float = 10.8
@export var range_gain: float = 30.0
@export var capacity_gain: int = 4000
@export_range(0.0, 1.0) var thresher_stability_gain: float = 0.48
@export_range(0.0, 1.0) var stability_gain: float = 0.81
@export var tuning_prices: Array[int] = [100, 200, 425, 900, 1850]
@export var tuning_effects: Array[float] = [0.10, 0.25, 0.45, 0.70, 1.0]
@export var tuning_times: Array[float] = [2.0, 3.0, 4.0, 6.0, 9.0]
@export var turret_price_factors: Array[float] = [1.0, 1.4, 1.25, 1.75, 2.5]

@export_group("Экипировка игрока")
@export var repair_rate_gain: float = 1.0
@export var repair_range_gain: float = 0.40
@export var area_repair_price: int = 10000
@export var area_repair_time: float = 15.0
@export var area_repair_radius: float = 4.4
@export var area_repair_secondary_limit: int = 2
@export_range(0.0, 1.0) var area_repair_fraction: float = 0.45

@export_group("Специализированные турели")
## Для каждого параметра указаны базовое значение и максимальная прибавка.
@export var stinger_rate := 0.52
@export var stinger_damage: float = 83.0
@export var stinger_damage_gain := 36.0
@export var stinger_stats: Array[Vector2] = [Vector2(0, 32), Vector2(72, 43), Vector2(64, 96)]
@export var stinger_spread := 0.00076
@export var dragonfly_damage: float = 6.5
@export var dragonfly_round_range := 324.0
@export var dragonfly_stats: Array[Vector2] = [Vector2(12, 36), Vector2(64, 107), Vector2(1350, 8650)]
@export var bulba_damage: float = 79.0
@export var bulba_stats: Array[Vector2] = [Vector2(13.75, -4.25), Vector2(83, 64), Vector2(12, 24), Vector2(4.2, 1.2)]
@export var bulba_stock_salvo := 3
@export var bulba_dual_intervals := PackedFloat32Array([.27, .21, .15])
@export var bulba_air_damage := 128.
@export var bulba_air_speed := 82.
@export var bulba_air_turn := 5.5
@export var bulba_air_lifetime := 3.
@export var bulba_air_fuse := .8
@export var bulba_air_retarget := 60.
@export var bulba_air_expected_fraction := .85
@export_range(1, 10) var bulba_group_minimum := 1
@export var bulba_overlap_penalty := 2.0
@export var bulba_salvo_prices := PackedInt32Array([1000, 2500])
@export var dreadnought_damage: float = 460.0
@export var dreadnought_capacity := Vector2(6, 10)
@export var dreadnought_range := Vector2(138, 60)
@export var dreadnought_radius := Vector2(5.6, 3.4)
@export var dreadnought_reload := PackedFloat32Array([30, 28, 26, 24, 22, 20])

@export_group("Особые боеприпасы")
@export var special_ammo_price: int = 10000
@export var special_ammo_time: float = 15.0
@export var incendiary_duration: float = 4.0
@export var incendiary_tick_period: float = 0.5
@export var incendiary_tick_damage: float = 7.0
@export var incendiary_penetration_bonus := 4.0
@export var piercing_penetration_bonus: float = 40.0
@export var fragmentation_radius: float = 4.0
@export var fragmentation_penetration_bonus := 3.0
@export_range(0.0, 1.0) var fragmentation_damage_fraction: float = 0.72
@export var cluster_radius_factor: float = 1.55
@export var high_explosive_radius_factor := 1.5
@export var high_explosive_damage_factor := 1.5

@export_group("Жуки и осада")
@export var ground_hp: float = 156.0
@export var ground_speed: float = 4.0
@export var ground_damage: float = 14.0
@export var flyer_hp: float = 94.0
@export var flyer_speed: float = 8.1
## World Y at the centre of a cruising flyer, level with DRAGONFLY_03.
@export var flyer_cruise_height := 21.67
@export var flyer_damage: float = 18.0
@export var bug_attack_period: float = 0.88
## Regular departures per second in a live match, from opening to peak pressure.
@export var siege_ground_rate := Vector2(4.25, 9.)
@export var siege_air_rate := Vector2(1.25, 2.5)
## Population quotas only apply to the historical individual-actor simulations.
@export_range(1, MAX_GROUND_CAP) var active_limit: int = 125
@export_range(1, MAX_GROUND_CAP) var assault_opening_population: int = 104
@export_range(1, 40) var assault_opening_flyer_population: int = 25
@export var assault_ramp_time: float = 3600.0
@export var assault_ground_growth := 1.05
## Independent clocks for caves and nests. Blocked exits do not accumulate a backlog.
@export var assault_first_departure := Vector2(.65, 1.15)
@export var assault_retry_interval := .23
@export var assault_ground_interval := 1.15
@export var assault_ground_peak := .90
@export var assault_opening_interval := 3.40
@export var assault_peak_interval := 2.05
@export_range(0., .5) var assault_interval_variation := .16
@export var assault_clear_delay: float = 2.0

@export_group("Орда")
## 1500 new participants. Smaller fixtures retain the historical 500-unit controller.
@export var horde_limit := MAX_HORDE_CAP
@export var assault_member_interval := 0.10
@export var front_per_tick := 3
@export var front_lull_lead := 138.
# Ground walkers fill remaining slots. Passengers are deducted before distribution.
var front_weights := {
	AsterBug.Kind.SHOOTER: .175, AsterBug.Kind.RAM: .08, AsterBug.Kind.TANK: .021,
	AsterBug.Kind.CATAPULT: .023,
}
@export var horde_composition := Vector3i(308, 92, 100)
@export var horde_interval := Vector2(600.0, 900.0)
@export var first_front := Vector2(1140., 1320.)
@export var late_front := Vector2(540., 690.)
@export var horde_warning := 30.0
@export var horde_alert_delay := 2.0
@export var kill_income_scale := Vector2i(3, 2)
@export var horde_lull := 16.0
@export var horde_duration := 12.0
## Expire blocked departures instead of saving up a backlog.
@export var horde_ground_window := 32.0
@export var horde_air_window := 22.0
## Travel time beyond the open-route estimate (cave bends, slopes and steering).
@export var horde_march_delay := 6.25
@export var horde_wall_distance := 40.0
@export var horde_exit_interval := Vector2(0.56, 0.68)
@export var horde_launch_interval := 0.10
@export var horde_flight_spread := 18.0

@export_group("Спецжуки")
@export var special_start: float = 45.0
@export var special_ramp_time: float = 2800.0
@export_range(0.0, 1.0) var special_peak_chance: float = 0.32
@export_range(0.0, 1.0) var shooter_share: float = 0.40
@export var air_special_ramp_time := 2400.0
@export_range(0.0, 1.0) var air_special_chance := 0.46
@export_range(0.0, 1.0) var kamikaze_share := 0.65
@export var tank_start: float = 285.0
@export var tank_hp: float = 650.0
@export var tank_speed: float = 2.1
@export var tank_damage: float = 9.0
@export var super_tank_scale := 2.0
@export var super_tank_hp := 13500.0
@export var super_tank_speed := 1.45
@export var super_tank_damage := 40.0
@export var super_tank_first := Vector2(960.0, 1380.0)
@export var super_tank_interval := Vector2(840.0, 1080.0)
@export var super_tank_leg_hp := 400.0
@export var catapult_hp: float = 185.0
@export var catapult_speed: float = 3.4
@export var catapult_damage: float = 29.0
@export var catapult_range: float = 46.0
@export var catapult_radius: float = 4.0
@export var catapult_period: float = 7.5
@export var kamikaze_hp: float = 48.0
@export var kamikaze_speed: float = 13.2
@export var kamikaze_damage: float = 54.0
@export var kamikaze_radius: float = 3.5
@export var transporter_hp: float = 250.0
@export var transporter_speed: float = 8.5
@export var ram_hp: float = 315.0
@export var ram_speed: float = 3.2
@export var ram_burrow_length := 64.
@export var ram_dig_time := 1.4
@export var ram_burrow_factor := 1.75
@export var ram_charge_speed: float = 10.2
@export var ram_damage: float = 54.0
@export var shooter_hp: float = 162.0
@export var shooter_range: float = 29.0
@export var shooter_sight := 31.0
@export var shooter_burst := 3
@export var shooter_burst_gap := 0.13
@export var transporter_pickup_range := 48.0
@export var shooter_damage: float = 9.0
@export var shooter_period: float = 2.75

@export_group("Виды Анубиса")
@export var anubis_enabled := true
@export var reaper_attack_period := .54
@export var anubis_start := 180.
@export var anubis_ground_share := .115
@export var thunderwing_share := .08
# Health, travel speed, contact / egg damage. Ordered by Kind.REAPER onward.
@export var anubis_stats := PackedVector3Array([
	Vector3(1800, 10.6, 62), Vector3(540, 2.2, 14),
	Vector3(390, 8.3, 21)
])
@export var anubis_rewards: Array[Vector2i] = [
	Vector2i(68, 14), Vector2i(94, 21), Vector2i(78, 13)
]
@export var hive_notice := 130.
@export var guard_restore := 65.
@export var jammer_charge := 5.
@export var jammer_duration := 7.
@export var jammer_pause := 24.
@export var thunderwing_altitude := 32.
@export var egg_delay := .56
@export var egg_radius := 3.3
@export var anubis_leg_fraction := .12
@export var anubis_organ_fraction := .24

@export_group("Партия")
@export var respawn_points: int = 5
@export var respawn_delay: float = 5.0

@export_group("Экономика")
## Two BO components per kill. X is base pay, Y the additional bounty.
@export var ground_reward := Vector2i(15, 4)
@export var flyer_reward := Vector2i(15, 5)
@export var kamikaze_reward := Vector2i(20, 4)
@export var shooter_reward := Vector2i(25, 6)
@export var ram_reward := Vector2i(40, 8)
@export var catapult_reward := Vector2i(50, 10)
@export var transporter_reward := Vector2i(60, 12)
@export var tank_reward := Vector2i(100, 20)
@export var super_tank_reward := Vector2i(2000, 450)
@export var kill_bonus_interval := 10
@export var kill_bonus_combat_points := 200
@export var combat_upgrade_rebate := 1
@export var economy_prices: Array[int] = [65, 145, 300, 640, 1250]
@export var economy_income_percents: Array[int] = [5, 12, 22, 35, 50]
@export var bounty_income_percents: Array[int] = [25, 45, 65, 85, 100]

@export_group("Броня и бронепробитие")
@export var player_armor := 6.0
@export var turret_armor := 3.0
@export var wall_armor := 2.0
@export var gate_armor := 3.0
@export var core_armor := 4.0
@export var rifle_penetration := 7.5
## Порядок Т-1, Т-2, Т-3, Т-4, Т-5.
@export var turret_penetration := PackedFloat32Array([4, 48, 6, 10, 30])
@export var melee_penetration := 2.0
@export var ram_penetration := 8.0
@export var rock_penetration := 5.0
@export var quill_penetration := 4.0
@export var kamikaze_penetration := 6.0

@export_group("Зоны противников")
## Корпус, голова, спина, бок, брюхо, нога, сустав, хвост, крыло, иглы, захват, мешок.
@export var ground_zone_armor := PackedFloat32Array([4, 8, 10, 4, 1, 3, 1, 6, 0, 0, 0, 0])
@export var flyer_zone_armor := PackedFloat32Array([3, 5, 8, 3, 1, 0, 0, 4, 1, 0, 0, 0])
@export var super_tank_zone_armor := PackedFloat32Array([115, 125, 135, 90, 28, 47, 48, 0, 0, 0, 0, 0])
@export var tank_zone_armor := PackedFloat32Array([46, 48, 55, 31, 7, 17, 8, 0, 0, 0, 0, 0])
@export var catapult_zone_armor := PackedFloat32Array([10, 12, 14, 10, 2, 4, 2, 8, 0, 0, 0, 0])
@export var kamikaze_zone_armor := PackedFloat32Array([2, 3, 4, 2, 0, 0, 0, 0, 1, 0, 0, 1])
@export var transporter_zone_armor := PackedFloat32Array([12, 11, 23, 11, 3, 0, 0, 8, 2, 0, 4, 0])
@export var ram_zone_armor := PackedFloat32Array([22, 38, 28, 14, 4, 12, 5, 0, 0, 0, 0, 0])
@export var shooter_zone_armor := PackedFloat32Array([7, 9, 12, 6, 1, 4, 2, 6, 0, 5, 0, 0])
@export var leg_hp := 28.0
@export var tank_leg_hp := 62.0
@export var ram_leg_hp := 44.0
@export var tail_hp := 35.0
@export var catapult_tail_hp := 52.0
@export var wing_hp := 32.0
@export var kamikaze_wing_hp := 18.0
@export var transporter_wing_hp := 56.0
@export var quill_organ_hp := 32.0
@export var grip_hp := 34.0
@export var sac_hp := 16.0
@export_range(0.0, 1.0) var leg_speed_loss := 0.65
@export_range(0.0, 1.0) var wing_speed_loss := 0.40
@export_range(0.0, 1.0) var claw_damage_factor := 0.48

@export_group("Logistics")
## AsterSupply.Ammo order: T-1–T-5, rifle, sniper, launcher, LMG, shotgun.
## Each personal caliber starts with twenty standard reserves in the depot.
@export var supply_capacity := PackedInt32Array([100000, 5000, 100000, 1000, 360, 10000, 720, 160, 6000, 960])
## Milli-combat-points per round. The price of an order rounds up once.
@export var ammo_unit_milli := PackedInt32Array([15, 140, 19, 950, 4000, 45, 600, 3000, 70, 450])
@export var ammo_lots: Array[Vector4i] = [
	Vector4i(1000, 5000, 10000, 50000), Vector4i(50, 250, 500, 2500),
	Vector4i(1000, 5000, 10000, 50000), Vector4i(10, 50, 100, 500),
	Vector4i(36, 72, 144, 360), Vector4i(100, 500, 1000, 5000),
	Vector4i(6, 30, 60, 300), Vector4i(4, 8, 16, 80),
	Vector4i(100, 500, 1000, 5000), Vector4i(8, 40, 80, 400),
]
@export_range(0.0, 1.0) var low_supply_fraction := 0.10
@export var supply_tuning_prices := PackedInt32Array([100, 250, 500, 1000, 2000])
@export var supply_capacity_gain := 1.0
@export_range(0.0, 0.95) var ammo_discount := 0.40
@export var supply_delivery_time := 10.0
@export var supply_delivery_min := 5.0
@export var orbital_unload_time := 1.15
@export var orbital_unload_min := 0.45
@export var orbital_return_time := 4.25
@export var orbital_load_units := 500
@export var orbital_load_gain := 500
## Rounds per unit of orbital cargo in AsterSupply.Ammo order.
@export var orbital_rounds_per_unit := PackedInt32Array([100, 5, 100, 1, 1, 10, 1, 1, 10, 1])
@export var drone_loading_time := 0.65
@export var drone_loading_min := 0.22
@export var auto_supply_price := 2000
@export var auto_supply_upgrade_time := 15.0
## Initial payload and maximum increase, by automatic turret type.
@export var drone_payloads: Array[Vector2i] = [Vector2i(100, 1200), Vector2i(18, 68), Vector2i(220, 1390), Vector2i(5, 24), Vector2i(1, 5)]
@export var drone_initial_count := 2
@export var drone_limit := 10
@export var drone_price := 120
@export var drone_hp := 90.0
@export var drone_hp_gain := 90.0
@export var drone_armor := 3.0
@export var drone_armor_gain := 9.0
@export var drone_base_speed := 8.5
@export var drone_speed_gain := 37.5
@export var turret_reload_min := 0.5
@export var turret_reload_max := 4.0
@export_range(0.0, 1.0) var turret_reload_reduction := 0.5

@export_group("Engineering")
## Empty installs every mount. Partial scenarios override family counts in map order.
## Partial T-1 to T-4 fixtures predate the battery. They need explicit T-5 counts.
@export var initial_turrets := PackedInt32Array()
@export var construction_work := PackedFloat32Array([200.0, 325.0, 260.0, 450.0, 900.0])
@export var construction_initial_hp := 0.10
@export_range(0.05, 1.0) var restoration_factor := 0.48
@export var engineer_initial_count := 1
@export var engineer_limit := 6
@export var engineer_price := 90
@export var engineer_speed := 3.25
@export var engineer_repair := 13.0
@export var engineer_work := 20.0
@export var engineer_hp := 145.0
@export var engineer_armor := 6.0
## Flight speed, repair, HP, armor.
@export var engineer_gains := PackedFloat32Array([2.0, 15.0, 110.0, 12.0])
@export var service_healing := 18.0
@export var service_healing_gain := 24.0
@export var service_production_times := PackedFloat32Array([15.0, 14.0, 12.5, 10.5, 8.0, 5.0])
@export_range(0.0, 0.95) var service_cost_reduction := 0.40
@export var fleet_auto_price := 2000
@export var fleet_auto_time := 15.0
@export var repair_hp_per_point := 150.0
## Perimeter walls, perimeter gate, bunker door.
@export var fortification_hp_gain := PackedFloat32Array([1.35, 1.35, 1.25])
@export var fortification_armor_gain := PackedFloat32Array([12.0, 14.0, 20.0])
@export var turret_fortification_hp_gain := 0.50
@export var turret_fortification_armor_gain := 6.0
@export var fortification_price_share := 0.25

@export_group("Индекс угрозы")
@export var threat_period := 0.8
@export var threat_approach_distance := 135.0
@export var threat_armor_reference := 55.0
@export var threat_attack_gain := 0.55
@export var threat_turret_dps_unit := 28.0
@export var threat_barrier_weight := 0.95
@export var threat_breach_gain := 0.42
@export var threat_support_weight := 2.5
@export var threat_warning := 0.70
@export var threat_critical := 0.86

@export_group("Emergency abilities")
@export var salvo_price := 2100
@export var salvo_cooldown := 45.0
@export var mine_damage := 195.0
@export var mine_penetration := 22.0
@export var mine_radius := 3.8
@export var orbital_price := 10000
@export var orbital_cooldown := 60.0
@export var orbital_radius := 200.0
@export var dreadnought_aim_ahead := 1.6
@export_range(3, 10) var barrage_group_minimum := 3
@export_range(2, 10) var barrage_heavy_minimum := 2
@export var barrage_overlap_penalty := 5.0
@export var recovery_price := 5000
@export var recovery_cooldown := 95.0
@export_range(0.0, 1.0) var recovery_fraction := 0.5

@export_group("Обнаружение игрока")
@export var ground_sight_range := 15.0
@export var air_sight_range := 27.0
@export var sight_tracking_multiplier := 1.4
@export var player_search_time := 1.35

@export_group("Погода")
@export var first_storm_delay := Vector2(40.0, 220.0)
@export var storm_clear_time := Vector2(110.0, 360.0)
@export var storm_duration := Vector2(25.0, 55.0)
@export var storm_visibility := 44.0
@export var storm_turret_visibility_bonus := 6.0

func starts_installed(mount: Dictionary, index: int) -> bool:
	if initial_turrets.is_empty():
		return true
	var kind := int(mount.tier) - 1
	if kind < initial_turrets.size():
		return index < initial_turrets[kind]
	return kind != AsterTurretTuning.Type.DREADNOUGHT and mount.installed

# Use the same speed envelope for travel estimates and actual movement.
static func march_weight(z: float, exit_z: float) -> float:
	return smoothstep(220.0, 248.0, z) * smoothstep(0.0, 14.0, exit_z - z)

func bug_armor(kind: AsterBug.Kind) -> PackedFloat32Array:
	match kind:
		AsterBug.Kind.REAPER, AsterBug.Kind.STARBREAKER: return ram_zone_armor
		AsterBug.Kind.THUNDERWING: return transporter_zone_armor
		AsterBug.Kind.FLYER: return flyer_zone_armor
		AsterBug.Kind.TANK: return tank_zone_armor
		AsterBug.Kind.SUPER_TANK: return super_tank_zone_armor
		AsterBug.Kind.CATAPULT: return catapult_zone_armor
		AsterBug.Kind.KAMIKAZE: return kamikaze_zone_armor
		AsterBug.Kind.TRANSPORTER: return transporter_zone_armor
		AsterBug.Kind.RAM: return ram_zone_armor
		AsterBug.Kind.SHOOTER: return shooter_zone_armor
		_: return ground_zone_armor

func tuning_gain(level: int) -> float:
	return tuning_effects[mini(level, tuning_effects.size()) - 1] if level > 0 else 0.0

func kill_reward(kind: AsterBug.Kind) -> Vector2i:
	if kind >= AsterBug.Kind.REAPER:
		return anubis_rewards[kind - AsterBug.Kind.REAPER]
	match kind:
		AsterBug.Kind.FLYER: return flyer_reward
		AsterBug.Kind.KAMIKAZE: return kamikaze_reward
		AsterBug.Kind.SHOOTER: return shooter_reward
		AsterBug.Kind.RAM: return ram_reward
		AsterBug.Kind.CATAPULT: return catapult_reward
		AsterBug.Kind.TRANSPORTER: return transporter_reward
		AsterBug.Kind.TANK: return tank_reward
		AsterBug.Kind.SUPER_TANK: return super_tank_reward
		_: return ground_reward
