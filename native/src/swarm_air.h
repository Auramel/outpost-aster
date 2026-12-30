// Shared generation and damage model. Flight never changes the slot owner.
	enum AirKind { K_FLYER = 1, K_KAMIKAZE = 4, K_TRANSPORTER = 5, K_THUNDERWING = 11 };
	enum AirMode { FLY, FORMATION, LAUNCH, NEEDLE, DIVE, RECOVER, PICKUP, DELIVERY, BOMBING };
#include "swarm_flight_extra.h"
	struct Flight : FlightExtra {
		AirMode mode = FLY;
		double clock = 0, left = 0;
		real_t wing_factor = 1;
		int egg = 0, released = 0;
		int64_t passenger = 0, carrier = 0, victim = 0;
		bool held = false, grip_lost = false, spent = false, dropping = false;
		double stun = 0;
	};
	std::vector<Flight> flights;
	bool air_storm = false, air_enabled = false;
	int64_t air_revision = 0;
	real_t air_sight = 0;
	PackedVector3Array air_boundary;
	Vector4 air_limits;
	static void bind_air() {
		bind_flight();
		ClassDB::bind_method(D_METHOD("air_weather", "storm", "range"), &AsterSwarmMarch::air_weather);
		ClassDB::bind_method(D_METHOD("air_layout", "lines", "bounds"), &AsterSwarmMarch::air_layout);
		ClassDB::bind_method(D_METHOD("passenger_revision"), &AsterSwarmMarch::passenger_revision);
		ClassDB::bind_method(D_METHOD("air_sounds", "ear", "assigned", "limit"), &AsterSwarmMarch::air_sounds);
	}

	bool air_kind(int k) const { return k == K_FLYER || k == K_KAMIKAZE || k == K_TRANSPORTER || k == K_THUNDERWING; }
	bool carried(int i) const { return air_enabled && size_t(i) < flights.size() && flights[i].held; }
	bool off_ground(int i) const {
		return air_enabled && (air_kind(walkers[i].kind) || (size_t(i) < flights.size() && (flights[i].held || flights[i].dropping)));
	}
	bool ground_paused(int i) const {
		return air_enabled && (off_ground(i) || flights[i].stun > 0);
	}
	int64_t passenger_revision() const { return air_revision; }
	Vector3 hit_center(int i) const {
		const auto &w = walkers[i];
		Vector3 at = points[i] + Vector3(0,w.aim_y,0);
		if (w.kind == K_THUNDERWING) at += Basis(Vector3(0,1,0), w.yaw).get_column(2) * .2f;
		return at;
	}

	void air_layout(const PackedVector3Array &lines, Vector4 bounds) {
		air_boundary = lines;
		air_limits = bounds;
	}
	bool air_inside(int i) const {
		const Vector3 at = points[i];
		if (at.z < air_limits.z || at.x < air_limits.x || at.x > air_limits.y ||
				(at.y >= air_limits.w && flights[i].mode != DIVE)) return false;
		for (const Vector3 &line : air_boundary)
			if (at.x <= line.x) return at.z < line.y + line.z * at.x;
		return false;
	}

	// Only autonomous losses are delivered here. Bullets, burn, area and
	// orbital kills already have an attributed damage result for the scene.
	void air_kill(int i, bool award) {
		if (!ids[i]) return;
		role_event(i, "air_loss", points[i], hit_center(i), 0, award ? 1 : 0);
		kill(i);
	}
	void air_weather(bool storm, real_t range) {
		air_sight = range;
		if (storm == air_storm) return;
		air_storm = storm;
		if (storm && air_enabled)
			for (int i = 0; i < ids.size(); ++i)
				if (ids[i] && air_kind(walkers[i].kind)) air_kill(i, false);
	}

	void air_motion(PhysicsDirectSpaceState3D *space, double dt) {
		for (int i = 0; i < ids.size(); ++i)
			if (ids[i] && air_kind(walkers[i].kind)) flights[i].clock += dt;
		fly_step(space, dt);
		costs_by_role.add(costs_by_role.flight);
		for (int i = 0; i < ids.size(); ++i) {
			if (!ids[i] || !air_kind(walkers[i].kind)) continue;
			walkers[i].inside = air_inside(i);
			wing_step(i, dt);
		}
		costs_by_role.add(costs_by_role.wings);
	}

	// Keep the distance hysteresis of playing loops. The scene only
	// receives generation handles for the limited bank of audible voices.
	PackedInt64Array air_sounds(Vector3 ear, const PackedInt64Array &assigned, int limit) const {
		PackedInt64Array chosen;
		if (!air_enabled || limit <= 0) return chosen;
		std::vector<std::pair<real_t, int>> audible;
		for (int i = 0; i < ids.size(); ++i) {
			const int k = walkers[i].kind;
			if (!ids[i] || !air_kind(k) || (flights[i].mode == LAUNCH && flights[i].launch_wait > 0)) continue;
			bool playing = assigned.has(ids[i]);
			real_t radius = profiles[k].audible * (playing ? .99f : .86f);
			real_t d = points[i].distance_squared_to(ear);
			if (d >= radius * radius) continue;
			if (playing) d *= .72f;
			if (k == K_KAMIKAZE && flights[i].mode == DIVE) d *= .72f;
			audible.emplace_back(d,i);
		}
		int n = MIN(limit,int(audible.size()));
		std::partial_sort(audible.begin(), audible.begin() + n, audible.end());
		for (int j = 0; j < n; ++j) chosen.push_back(ids[audible[j].second]);
		return chosen;
	}
