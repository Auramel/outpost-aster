// Both the proximity fuse and a swept contact enter the same death path.
	// Only the common death handler owns blast dispatch and accounting.
	void dive_kamikaze(PhysicsDirectSpaceState3D *space, int i, const RoleTarget &t, Vector3 point, double delta) {
		const Vector3 head = hit_center(i);
		const real_t reach = t.type == ROLE_PLAYER ? .67f : .78f;
		if (head.distance_squared_to(point) >= reach * reach) {
			if (flights[i].left <= 0 || !reachable(space, head, point, t)) {
				recover_air(i, point);
				return;
			}
			const int64_t contact = fly_towards(space, i, point - Vector3(0,.64f,0), walkers[i].base_speed * 1.25f, delta);
			if (contact != t.id) return;
		}
		air_kill(i, false);
	}
