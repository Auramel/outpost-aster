class_name AsterCanyonGuardrails
extends RefCounted

# Ramps, rails, clinic and control-room furniture come from the map.
# Wall sockets and the lift shell are installed by their gameplay owners.
const CONCRETE := [
	"CentralCourt", "BridgeConsoles", "TowersWest", "TowersEast",
	"Medical", "FreightStructures", "TerraceDecks", "CanyonJoint_East",
	"CanyonJoint_West", "Junction_EastPlenum", "EastApron_CliffAnnex",
	"Spire_Rear", "Spire_West", "CrestBays",
]
const METAL := [
	"GateApproach", "WestGallery", "FlightDeck",
	"WestMarch", "EastMarch", "RedCanyonMarchTreads", "RedCanyonMarchTreads2",
	"CommandLanding", "CourtEastTransfer", "DeckSockets",
	"Clinic_Interior", "Clinic_Shell", "OpsRoom_Communications", "OpsRoom_CommunicationsSeats",
	"OpsRoom_DataBays", "OpsRoom_Plotter", "OpsRoom_PowerBays",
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
	# OperatorOnlyGuardrails was a 1.82 m safety screen even at the low
	# parapets. Keep the actual plates and rails, including the thin bars.
	var fortress := world.get_node("RedCanyonFortress")
	# The exposed west court must stop projectiles as well as support the operator.
	AsterTerrain._rock_collision(fortress.get_node("Junction_StoneSpur"), AsterArt.SOLID, &"concrete")
	# New machine-specific berths and the rooftop receiving deck replace these baked pads.
	fortress.get_node("FlightPads").hide()
	fortress.get_node("CargoPad").hide()
	for key in ["FreightStructures", "GateDetails", "R2Guard_TerraceRails",
			"Junction_EastPlenum", "CanyonJoint_East_DrainDeck",
			"CanyonJoint_West_DrainDeck", "OpsRoom_PlotterSkirting", "OpsRoom_CanyonRelief",
			"R5/R2Guard_FlightRails", "R5/R5WestGuard", "R5/R5WestWayfinding"]:
		AsterOperatorSurface.stationary(fortress.get_node(key) as MeshInstance3D)
