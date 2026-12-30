// HQ-14 turns the horizontal flight body upright on death. A carried or
// released passenger already has the correct vertical capsule. Neither
// participates in targeting after death, but both still hit live geometry.
	bool falling_passenger(int i) const {
		return air_enabled && walkers[i].kind == K_RIPPER && size_t(i) < flights.size() &&
				(flights[i].died_held || flights[i].dropping);
	}

	void fall_air_body(PhysicsDirectSpaceState3D *space, int i, double delta) {
		Walker &w = walkers[i];
		const bool flyer = air_kind(w.kind);
		auto &q = fallen_hulls[w.kind];
		if (flyer && q.is_null()) q = flight_query(MIN(role_capsule(i).x, .48f), 1.12f, 9);
		Vector3 motion = w.velocity * real_t(delta);
		for (int slide = 0; slide < 6 && !motion.is_zero_approx(); ++slide) {
			AirContact contact;
			if (flyer) {
				q->set_transform(Transform3D(Basis(), w.corpse + Vector3(0,.585f,0)));
				sweep_air_shape(space, q, motion, contact, false);
			} else {
				prepare_air_hull(i, w.corpse);
				sweep_air_shape(space, air_hulls[w.kind], motion, contact, false);
			}
			w.corpse += motion * contact.fraction;
			if (contact.fraction >= 1) break;
			// A side impact is not a landing. Continue down the wall.
			if (contact.normal.y >= .707107f) {
				w.airborne = false;
				w.velocity = Vector3();
				break;
			}
			w.velocity = w.velocity.slide(contact.normal);
			motion = motion.slide(contact.normal) * (1 - contact.fraction);
		}
	}
