// The next socket, the organ mask and the projectile use the same egg
	// index. A dropped round is independent of the slot from this point on.
	bool fly_bomber(PhysicsDirectSpaceState3D *space, int i, double delta) {
		Flight &f = flights[i];
		const auto &s = air_specs[K_THUNDERWING];
		if (f.egg >= s.eggs) return false;
		const auto *victim = role_target(f.base);
		if (!victim) {
			victim = flight_target(space, i);
			f.base = f.victim = victim ? victim->id : 0;
			if (!victim) {
				f.mode = FLY;
				walkers[i].velocity = Vector3();
				return true;
			}
		}
		Vector3 overhead = flight_aim(i, *victim);
		overhead.y = s.altitude;
		add_air_lane(i, overhead);
		cruise_air(space, i, overhead, delta);
		// A nearby replacement under the same rack keeps the warning and
		// the current egg interval. Leaving the drop radius resets them.
		if (points[i].distance_squared_to(overhead) > 3.24f) {
			f.mode = FLY;
			return true;
		}
		if (f.mode != BOMBING) {
			f.mode = BOMBING;
			f.left = 2.;
		}
		f.left -= delta;
		if (f.left > 0) return true;
		Walker &w = walkers[i];
		while (f.egg < s.eggs) {
			const int egg = f.egg++;
			const uint64_t bit = egg_mask(i, egg);
			if (!bit || (w.missing & bit)) continue;
			const Vector3 origin = egg_socket(i, egg);
			if (!origin.is_finite()) continue;
			role_event(i, "egg", origin, flight_aim(i, *victim), victim->id, role_power(i), s.egg_penetration);
			Dictionary event = events[events.size()-1];
			event["egg"] = egg;
			w.missing |= bit;
			++f.released;
			++flight_counts.eggs;
			f.left = s.egg_delay;
			break;
		}
		if (f.egg >= s.eggs) f.mode = FLY;
		return true;
	}
