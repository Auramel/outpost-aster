class_name AsterCanyonGuardrails
extends RefCounted

# Ramps, edge barriers, clinic and control-room furniture come from the map.
# Wall sockets and the lift shell are installed by their gameplay owners.
const CONCRETE := [
	"CentralCourt", "BridgeConsoles", "TowersWest", "TowersEast",
	"Medical", "CargoPad", "FreightStructures", "TerraceDecks", "CanyonJoint_East",
	"CanyonJoint_West", "Junction_EastPlenum", "Junction_StoneSpur", "EastApron_CliffAnnex",
	"Spire_Rear", "Spire_West", "CrestBays",
]
const METAL := [
	"GateApproach", "WestGallery", "FlightDeck",
	"WestMarch", "EastMarch", "RedCanyonMarchTreads", "RedCanyonMarchTreads2",
	"BridgeAccessStairs", "CourtEastTransfer", "DeckSockets",
	"Clinic_Interior", "Clinic_Shell", "OpsRoom_Communications", "OpsRoom_CommunicationsSeats",
	"OpsRoom_DataBays", "OpsRoom_Plotter", "OpsRoom_PowerBays", "OpsRoom_Telemetry",
	"OpsRoom_TelemetrySeats",
]
const RAILS := [
	"SolidGuardrails", "ClinicRoofScreen", "CommandRoofScreen", "FlightDeckRim",
	"WestTowerBulkhead", "SpireTerraceRail", "R2Guard_GalleryRails", "R2Guard_GateRails",
	"R2Guard_RearWalk",
]
const BRIDGE_WINDOWS := ["BridgeWindowCollision_Shape01", "R5BridgeGlazingCollision_Shape01"]
const R5_CONCRETE := ["RearWallCollision_Shape01", "StairServicePlinths_Shape01"]
const R5_METAL := [
	"BridgeStructureCollision_Shape01", "WestGalleryReturnCollision_Shape01",
	"GateTwinStairsCollision_Shape01", "R5WestPass_Shape01",
]


static func build(world: Node3D) -> void:
	for key in CONCRETE:
		AsterCanyonFortress.add_collision(world, key, &"concrete")
	for key in METAL:
		AsterCanyonFortress.add_collision(world, key, &"metal")
	for key in R5_CONCRETE:
		AsterCanyonFortress.add_r5_collision(world, key, &"concrete")
	for key in R5_METAL:
		AsterCanyonFortress.add_r5_collision(world, key, &"metal")
	for key in BRIDGE_WINDOWS:
		AsterCanyonFortress.add_r5_collision(world, key, &"metal")
	var guards := Node3D.new()
	guards.name = "RedCanyonGuardrails"
	world.add_child(guards)
	for key in RAILS:
		AsterCanyonFortress.add_collision(guards, key, &"metal")
	var barrier := AsterCanyonFortress.add_collision(guards, "OperatorOnlyGuardrails", &"metal")
	barrier.collision_layer = AsterArt.OPERATOR_BARRIER
