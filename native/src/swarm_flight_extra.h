// Stable slots own the route, including the hold and take-off segments.
// Pointers into the live target snapshot are never retained between steps.
	struct FlightExtra {
		PackedVector3Array path;
		PackedInt32Array ticks;
		int step = 0, leg = 1, end = 0, drop_leg = -1;
		bool gate_reached = false, grouped = false, died_held = false;
		Vector2 sidestep;
		std::array<Vector3,3> delivery{};
		Vector3 drift, recovery, nest;
		Vector3 anchor, bypass;
		double sampled_at = -1, bypass_until = 0;
		int neighbors = 0, bank = 0;
		int64_t base = 0;
		int site = -1, joined = -1, queue = 0;
		double launch_wait = 0, scan = 0, pickup_scan = 0;
		real_t lane = 0, angle = 0, turn_side = 1, lag = 0;
	};
