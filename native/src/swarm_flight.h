// Shared by the four airborne species. Physics queries run synchronously in
// route_step against the same target snapshot as the ground front.
	struct AirSpec {
		real_t altitude = 0, launch_rate = 0, height = 0, descent = 0, dive_range = 0, dive_reach = 0;
		real_t meeting_z = 0, core_face = 0, wall_center = 0, melee = 0;
		real_t needle_range = 0, pickup = 0, drop_height = 0, egg_penetration = 0;
		double dive_time = 0, recovery = 0, needle_aim = 0, egg_delay = 0;
		int eggs = 0;
		Vector3 passage;
		PackedVector3Array sites;

		void load(const Dictionary &d) {
			altitude = d.get("altitude", 0.);
			launch_rate = d.get("launch_rate", 0.);
			height = d.get("flight_height", 0.);
			descent = d.get("descent", 0.);
			dive_range = d.get("dive_range", 0.);
			dive_reach = d.get("dive_reach", 0.);
			dive_time = d.get("dive_time", 0.);
			recovery = d.get("recovery", 0.);
			meeting_z = d.get("meeting_z", 0.);
			core_face = d.get("core_face", 0.);
			wall_center = d.get("wall_center", 0.);
			melee = d.get("melee_penetration", 0.);
			needle_range = d.get("needle_range", 0.);
			needle_aim = d.get("needle_aim", 0.);
			pickup = d.get("pickup", 0.);
			passage = d.get("passage", Vector3());
			sites = d.get("sites", PackedVector3Array());
			drop_height = d.get("drop_height", 0.);
			eggs = d.get("egg_count", 0);
			egg_delay = d.get("egg_delay", 0.);
			egg_penetration = d.get("egg_penetration", 0.);
		}
	};
	AirSpec air_specs[KIND_COUNT];
	int dive_limit = 0, player_dives = 0;
	real_t air_spacing = 0;
	struct FlightTotals {
		int64_t launches = 0, pickups = 0, deliveries = 0, falls = 0, needles = 0, eggs = 0;
		int64_t steps = 0, neighbors = 0, probes = 0, sweeps = 0;
	} flight_counts;

	static void bind_flight() {
		ClassDB::bind_method(D_METHOD("formation", "id", "path", "ticks", "end", "lane", "passenger"), &AsterSwarmMarch::formation);
		ClassDB::bind_method(D_METHOD("embark", "id", "passenger"), &AsterSwarmMarch::embark);
		ClassDB::bind_method(D_METHOD("launch_air", "id", "depth"), &AsterSwarmMarch::launch_air, DEFVAL(0.));
		ClassDB::bind_method(D_METHOD("flight_info", "id"), &AsterSwarmMarch::flight_info);
		ClassDB::bind_method(D_METHOD("flight_density"), &AsterSwarmMarch::flight_density);
		ClassDB::bind_method(D_METHOD("flight_totals"), &AsterSwarmMarch::flight_totals);
	}

	void reset_flight() {
		flight_counts = FlightTotals{};
		player_dives = dive_limit = 0;
		air_spacing = 0;
		const AirSpec empty;
		for (auto &s : air_specs) s = empty;
		clear_air_queries();
	}

	void setup_flight() {
		reset_flight();
		flights.resize(walkers.size());
		for (int k = 0; k < KIND_COUNT; ++k) {
			if (!air_kind(k) || !species_counts[k]) continue;
			const Dictionary &d = species_data[k];
			air_specs[k].load(d);
			dive_limit = d.get("dive_limit", 0);
			air_spacing = d.get("air_spacing", 0.);
		}
		for (int i = 0; i < int(walkers.size()); ++i) spawn_flight(i);
	}

	void spawn_flight(int i) {
		if (flights.size() < walkers.size()) flights.resize(walkers.size());
		const Flight empty;
		Flight &f = flights[i];
		f = empty;
		Walker &w = walkers[i];
		if (!air_kind(w.kind)) return;
		// Flights joining the column downstream of the shafts already have
		// a lateral approach. Use the same offset as an ordinary formation.
		if (bool(species_data[w.kind].get("approach_lanes", false))) f.lane = goals[i].x;
		w.airborne = true;
		w.up = Vector3(0,1,0);
		w.tilt = Vector2();
		f.turn_side = i % 2 ? -1 : 1;
		f.angle = real_t(std::fmod((i + 1) * 2.399963229728653, Math_TAU));
	}

	bool flight_start(int i) const {
		if (!mixed || air_storm || i < 0 || size_t(i) >= flights.size() || !air_kind(walkers[i].kind)) return false;
		const Flight &f = flights[i];
		return f.mode == FLY && !f.end && !f.passenger && !f.victim;
	}

	bool launch_air(int64_t id, double depth) {
		const int i = resolve(id);
		if (!flight_start(i) || !std::isfinite(depth) || depth < 0) return false;
		Flight &f = flights[i];
		f.mode = LAUNCH;
		f.nest = points[i] + Vector3(0, real_t(4.1 + depth), -2.45f);
		f.launch_wait = UtilityFunctions::randf_range(.18, .52);
		++flight_counts.launches;
		return true;
	}

	bool formation(int64_t id, const PackedVector3Array &path, const PackedInt32Array &times,
			int end, real_t lane, int64_t passenger) {
		const int i = resolve(id);
		if (!flight_start(i) || !std::isfinite(lane) || end < 2 || end >= path.size() ||
				path.size() != times.size() || times[0] || path[0] != path[1]) return false;
		for (int j = 0; j <= end; ++j)
			if (!path[j].is_finite() || (j && times[j] <= times[j-1])) return false;
		if (passenger && !embark(id, passenger)) return false;

		Flight &f = flights[i];
		f.mode = LAUNCH;
		f.lane = lane;
		f.path = path;
		f.ticks = times;
		f.end = end;
		f.step = 0;
		f.leg = 1;
		f.sidestep = Vector2();
		f.lag = 0;
		f.gate_reached = false;
		f.nest = path[2];
		f.launch_wait = times[1] / 60.;
		points[i] = path[0];
		walkers[i].velocity = Vector3();
		if (passenger) seat_passenger(i, resolve(passenger));
		++flight_counts.launches;
		indexed = false;
		return true;
	}

#include "swarm_flight_motion.h"
#include "swarm_flight_cargo.h"
#include "swarm_flight_attack.h"

	void fly_step(PhysicsDirectSpaceState3D *space, double delta) {
		if (!mixed || air_spacing <= 0 || flights.size() != walkers.size()) return;
		++flight_counts.steps;
		prepare_air_grid();
		for (int i : aircraft) {
			if (!ids[i]) continue;
			Walker &w = walkers[i];
			Flight &f = flights[i];
			Route &r = routes[i];
			const bool diving = player_dive(f);
			w.contact = false;
			if (!fly_formation(space, i, delta)) {
				if (f.mode == LAUNCH) fly_launch(space, i, delta);
				else if (w.kind == K_TRANSPORTER && fly_transport(space, i, delta)) {}
				else if (w.kind == K_THUNDERWING && fly_bomber(space, i, delta)) {}
				else fly_attack(space, i, delta);
			}
			player_dives += int(ids[i] && player_dive(f)) - int(diving);
			if (!ids[i]) continue;
			if (!w.contact) {
				r.target = 0;
				w.windup = 0;
			}
			if (has_load(i)) seat_passenger(i, resolve(f.passenger));
			w.moving = w.velocity.length_squared() > .3f;
		}
		for (int i = 0; i < ids.size(); ++i)
			if (ids[i] && (flights[i].dropping || flights[i].stun > 0)) land_passenger(space, i, delta);
	}

	Dictionary flight_totals() const {
		int active = 0, dives = 0;
		for (int i = 0; i < ids.size() && size_t(i) < flights.size(); ++i) {
			if (!ids[i]) continue;
			active += flights[i].held;
			dives += player_dive(flights[i]);
		}
		Dictionary d;
		d["launches"] = flight_counts.launches;
		d["pickups"] = flight_counts.pickups;
		d["deliveries"] = flight_counts.deliveries;
		d["falls"] = flight_counts.falls;
		d["active_passengers"] = active;
		d["player_dives"] = dives;
		d["needles"] = flight_counts.needles;
		d["eggs"] = flight_counts.eggs;
		d["air_steps"] = flight_counts.steps;
		d["neighbor_pairs"] = flight_counts.neighbors;
		d["overlap_checks"] = flight_counts.probes;
		d["world_sweeps"] = flight_counts.sweeps;
		return d;
	}

	const char *flight_label(int i) const {
		const Flight &f = flights[i];
		static const char *names[] = {"cruise", "formation", "launch", "needle_aim", "dive", "recover",
				"transport_pickup", "transport_delivery", "bombing"};
		return f.held ? "carried" : f.dropping ? "transport_fall" : f.stun > 0 ?
				"transport_stun" : !air_kind(walkers[i].kind) ? "ground" : names[f.mode];
	}

	Dictionary flight_info(int64_t id) const {
		Dictionary d;
		const int i = resolve(id);
		if (i < 0 || size_t(i) >= flights.size()) return d;
		const Flight &f = flights[i];
		d["mode"] = String(flight_label(i));
		d["left"] = f.left;
		d["victim"] = f.victim;
		d["passenger"] = f.passenger;
		d["carrier"] = f.carrier;
		d["held"] = f.held;
		d["loaded"] = has_load(i);
		d["dropping"] = f.dropping;
		d["stun"] = f.stun;
		d["egg"] = f.egg;
		d["released"] = f.released;
		d["wing_factor"] = f.wing_factor;
		d["grip_lost"] = f.grip_lost;
		d["spent"] = f.spent;
		d["gate_reached"] = f.gate_reached;
		d["step"] = f.step;
		d["path"] = f.path;
		d["leg"] = f.leg;
		d["end"] = f.end;
		d["lane"] = f.lane;
		d["site"] = f.site;
		d["queue"] = f.queue;
		d["destination"] = walkers[i].destination;
		d["drift"] = f.drift;
		d["drop_leg"] = f.drop_leg;
		PackedVector3Array delivery;
		if (f.drop_leg >= 0)
			for (const auto &point : f.delivery) delivery.push_back(point);
		d["delivery"] = delivery;
		return d;
	}
