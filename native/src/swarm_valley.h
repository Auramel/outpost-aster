// Between surveyed cave routes the useful width varies with depth.
// Certify each strip once on the physics thread, then give each
// marcher an individual progression through its open cross sections.
	struct ValleyPin {
		Vector3 at;
		Vector2 extent; // available metres to the left and right
	};
	struct ValleyGuide {
		Vector3 mouth;
		std::vector<ValleyPin> pins;
		int issued = 0;
	};
	std::vector<ValleyGuide> valley;
	size_t valley_guide = 0, valley_pin = 1;

	static ValleyPin valley_at(const ValleyGuide &g, real_t z) {
		const auto &pins = g.pins;
		if (z >= pins.front().at.z) return pins.front();
		if (z <= pins.back().at.z) return pins.back();
		size_t lo = 0, hi = pins.size() - 1;
		while (hi - lo > 1) {
			const size_t mid = (lo + hi) / 2;
			if (pins[mid].at.z > z) lo = mid;
			else hi = mid;
		}
		const auto &a = pins[lo], &b = pins[hi];
		const real_t t = (a.at.z - z) / (a.at.z - b.at.z);
		return {a.at.lerp(b.at,t), a.extent.lerp(b.extent,t)};
	}

	void route_valley(const TypedArray<PackedVector3Array> &guides, double throat) {
		valley.clear();
		valley_guide = 0;
		valley_pin = 1;
		if (guides.size() < 2 || !(throat > 0)) return;
		for (int k = 0; k < guides.size(); ++k) {
			const PackedVector3Array path = guides[k];
			if (path.size() < 3 || !path[0].is_finite()) continue;
			ValleyGuide g;
			g.mouth = path[0];
			for (int j = 1; j < path.size(); ++j) {
				const Vector3 point = path[j];
				if (!point.is_finite() || point.z > g.mouth.z - throat) continue;
				if (g.pins.empty() || point.z < g.pins.back().at.z - .01f)
					g.pins.push_back({point,Vector2()});
			}
			if (g.pins.size() > 2) valley.push_back(std::move(g));
		}
		std::sort(valley.begin(),valley.end(),[](const ValleyGuide &a, const ValleyGuide &b) {
			return a.mouth.x < b.mouth.x;
		});
		// Divide the whole width into as many bands as exits. The two
		// outside guides are the limits, not the centres of half bands.
		const int count = int(valley.size());
		for (int k = 0; k < count; ++k) {
			for (auto &pin : valley[k].pins) {
				const auto &p = pin.at;
				if (k > 0) {
					const real_t gap = p.x - valley_at(valley[k-1],p.z).at.x;
					pin.extent.x = CLAMP(gap * k / count,0.f,20.f);
				}
				if (k+1 < count) {
					const real_t gap = valley_at(valley[k+1],p.z).at.x - p.x;
					pin.extent.y = CLAMP(gap * (count-1-k) / count,0.f,20.f);
				}
			}
		}
	}

	// The broad probe already excludes the indexed sand. Check its
	// grade separately, including the shoulders. The 4.2 m sphere
	// covers between samples and leaves clearance for wide bodies.
	bool valley_clear(PhysicsDirectSpaceState3D *space, Vector3 p, real_t lift = .68f) {
		Vector3 normal;
		if (!floor.march_floor(p,normal) || normal.y < .84f) return false;
		broad->set_transform(Transform3D(Basis(),p + Vector3(0,lift,0)));
		return space->intersect_shape(broad,1).is_empty();
	}

	void valley_strip(PhysicsDirectSpaceState3D *space, ValleyPin &a, ValleyPin &b) {
		const real_t length = flat(b.at - a.at).length();
		const int steps = int(std::ceil(length / 2.5f));
		if (steps < 1 || steps > 12) {
			a.extent = b.extent = Vector2();
			return;
		}
		Vector2 limit(MAX(a.extent.x,b.extent.x),MAX(a.extent.y,b.extent.y));
		for (int j = 0; j <= steps; ++j) {
			const Vector3 p = a.at.lerp(b.at,real_t(j)/steps);
			if (!valley_clear(space,p)) { limit = Vector2(); break; }
			for (int side = 0; side < 2; ++side) {
				const int n = int(std::ceil(limit[side] / 2.5f));
				for (int k = 1; k <= n; ++k) {
					const real_t dx = (side ? 1 : -1) * limit[side] * k / n;
					if (!valley_clear(space,p + Vector3(dx,0,0))) {
						limit[side] *= real_t(k-1)/n;
						break;
					}
				}
			}
		}
		a.extent = a.extent.min(limit);
		b.extent = b.extent.min(limit);
	}

	void valley_survey(PhysicsDirectSpaceState3D *space) {
		// Amortise the survey over the walk through the cave. Never
		// rescan the terrain for each member of the incoming wave.
		for (int k = 0; k < 5 && valley_guide < valley.size(); ++k) {
			auto &pins = valley[valley_guide].pins;
			valley_strip(space,pins[valley_pin-1],pins[valley_pin]);
			if (++valley_pin != pins.size()) continue;
			// Turn in before a restriction and fan back out after it.
			auto taper = [](ValleyPin &p, const ValleyPin &near) {
				const real_t change = .32f * std::abs(p.at.z - near.at.z);
				p.extent = p.extent.min(near.extent + Vector2(change,change));
			};
			for (size_t j = 1; j < pins.size(); ++j) taper(pins[j],pins[j-1]);
			for (size_t j = pins.size()-1; j > 0; --j) taper(pins[j-1],pins[j]);
			++valley_guide;
			valley_pin = 1;
		}
	}


	// An anchored battery can close a whole bend before the next
	// rank gets there. Check the two upcoming open pins only when
	// advancing the guide, and retain its original return point.
	int valley_probes = 0;
	void valley_bypass(PhysicsDirectSpaceState3D *space, int i, Vector3 at) {
		Role &a = roles[i];
		const Route &r = routes[i];
		const int k = a.entry;
		if (valley.empty() || a.cave || k <= a.confined || k + 2 >= a.path.size() ||
				r.current < r.count || valley_probes) return;
		const auto &t = role_types[walkers[i].kind];
		if (at.z > t.pass_z + 2.4f*t.pass_x) return;
		const Vector3 first = goals[i], second = a.path[k+1], back = a.path[k+2];
		if (at.z - first.z < 5.f || first.z - second.z < 5.f || second.z - back.z < 5.f ||
				at.z - back.z > 46.f) return;
		const Vector3 middle = (first+second)*.5f;
		auto traffic = [&](Vector3 point, int &guns) {
			int cost = 0;
			const BodyAxis row{point,Vector3(),0};
			density_near(i,row,4.2f,[&](int j, const BodyAxis &b) {
				const real_t d = flat(point-b.center).length_squared();
				if (d > 4.2f*4.2f) return false;
				const Walker &w = walkers[j];
				if (w.kind == K_CATAPULT && roles[j].state != WALK) {
					++guns;
					cost += d < 2.f*2.f ? 15 : 5;
				} else cost += flat(w.velocity).length_squared() < .25f ? 3 : 1;
				return false;
			});
			return cost;
		};
		int guns = 0;
		int best = traffic(middle,guns);
		if (guns < 3) return;
		Vector3 shift;
		const int outside = at.x < 0 ? -1 : 1;
		for (real_t reach : {2.8f,5.6f,8.4f}) {
			for (int side : {outside,-outside}) {
				const Vector3 move(side*reach,0,0);
				if (std::abs(first.x + move.x - at.x) > 1.25f*(at.z-first.z) ||
						std::abs(second.x + move.x - back.x) > 1.25f*(second.z-back.z)) continue;
				int blockers = 0;
				const int load = traffic(middle+move,blockers) + int(reach*2);
				if (blockers < guns && load < best) { best = load; shift = move; }
			}
		}
		if (shift.is_zero_approx()) return;
		Vector3 p = first + shift, q = second + shift;
		if (!density_clear(i,at + flat(p-at).limit_length(.16f))) return;
		++valley_probes;
		// At most one full corridor per tick. The same 4.2 m probe
		// as valley_strip covers the shoulders between samples.
		// Near flat sand the 4.2 m sphere at 0.68 m touches the
		// buried catch floor. Centre it higher for the local bypass
		// of a deployed battery. At sole height this still leaves
		// over 3.8 m of radius. The live step sweep remains unchanged.
		const real_t lift = role_capsule(i) == STANDARD && walkers[i].kind != K_CATAPULT ? 1.68f : .68f;
		auto clear = [&](Vector3 from, Vector3 to) {
			const int steps = int(std::ceil(flat(to-from).length() / 2.5f));
			if (!steps || steps > 12) return false;
			for (int j = 0; j <= steps; ++j)
				if (!valley_clear(space,from.lerp(to,real_t(j)/steps),lift)) return false;
			return true;
		};
		Vector3 up;
		if (!floor.march_floor(p,up) || !floor.march_floor(q,up) ||
				!clear(at,p) || !clear(p,q) || !clear(q,back)) return;
		a.path[k] = goals[i] = p;
		a.path[k+1] = q;
	}

	void valley_spread(int i) {
		Role &a = roles[i];
		if (a.confined < 1 || a.entry != a.confined || a.entry + 3 >= a.path.size() ||
				walkers[i].kind == K_CRUSHER) return;
		// A member can have used a shifted starting lane. Match the
		// first step back to its actual mouth, never a distant guide.
		const Vector3 first = a.path[0];
		real_t best = 25.f;
		ValleyGuide *guide = nullptr;
		for (size_t k = 0; k < valley_guide; ++k) {
			auto &g = valley[k];
			const real_t d = flat(first-g.mouth).length_squared();
			if (d < best) { best = d; guide = &g; }
		}
		if (!guide) return;
		const int last = int(a.path.size()) - 1;
		const real_t finish = a.path[last].z, exit = a.path[a.entry].z;
		if (std::abs(finish - guide->pins.back().at.z) > 5.f || exit - finish < 50.f) return;
		// Successive releases fill the largest gaps without random
		// clumps. Vary the bearing gradually within that band, not
		// independently at each bend. Keep both authored endpoints.
		const real_t fraction = real_t(std::fmod(.5 + (++guide->issued) * .618033988749895,1.));
		const real_t rank = guide == &valley.back() ? 1.f-fraction : fraction;
		const real_t phase = rank * Math_TAU + guide->mouth.x * .21f;
		// During the open approach give successive walkers independent
		// lateral phases. Correlating phase with rank bunches them inside
		// each band. Ease back to the authored approach before the Wadi.
		const real_t cycle = real_t(std::fmod(guide->issued * .414213562373095,1.));
		const real_t sweep = cycle * Math_TAU + guide->mouth.x * .21f;
		Vector3 *route = a.path.ptrw();
		for (int j = a.entry + 1; j < last; ++j) {
			const real_t z = route[j].z;
			const real_t weight = Math::smoothstep(0.f,46.f,exit-z) * Math::smoothstep(0.f,22.f,z-finish);
			if (weight <= 0) continue;
			const ValleyPin pin = valley_at(*guide,z);
			real_t bend = Math::sin(phase + .035f*z);
			if (z > 130.f)
				bend = Math::lerp(bend, Math::sin(sweep + .035f*z), Math::smoothstep(130.f,195.f,z));
			const real_t lane = rank + .38f * rank * (1.f-rank) * bend;
			const real_t x = pin.at.x + Math::lerp(-pin.extent.x,pin.extent.y,lane);
			Vector3 p(Math::lerp(route[j].x,x,weight),route[j].y,z), normal;
			if (floor.march_floor(p,normal) && normal.y >= .74f) route[j] = p;
		}
	}
