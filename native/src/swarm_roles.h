// Shared by the route solver, damage, target ranking and the R2 rig.
// No Node or collider reference survives the current query.
	enum GroundKind { K_RIPPER = 0, K_TANK = 2, K_CATAPULT = 3, K_RAM = 6, K_SHOOTER = 7,
		K_CRUSHER = 8, K_REAPER = 9, K_STAR = 10, K_STORM = 12 };
	enum RoleClip { NORMAL, AIM_NEEDLE, DIG_RAM, BRACE_RAM, CHARGE_RAM, DIG_ROCK, THROW_ROCK,
		LIFT_ROCK, JAMMER, SICKLE, FANS, SHIELD, RAGE };
	enum Activity { WALK, BURST, DIGGING, UNDERGROUND, LINE_UP, BRACING, CHARGING, RETREAT,
		SEEK_COVER, WITHDRAW, ADVANCE, SCOOP, SLING, CRUSHER_THROW, WATCH, LOAD, JAM };

	struct RoleType {
		Vector4 shape = STANDARD, cave;
		Vector3 flight;
		uint64_t disable_mask = 0, left_mask = 0, right_mask = 0;
		real_t power = 0, reach = 0, stand = 0, pass_x = 0, pass_z = 0, landing = 0;
		real_t wall_depth = 0, gate_depth = 0, face = 0;
		real_t radius = 0, core = 0, notice = 0, range = 0, duel = 0, sight = 0;
		real_t charge = 0, penetration = 0, backup = 0, factor = 0, length = 0;
		real_t guard = 0, offset = 0, throat = 0, quill_speed = 0, min_throw = 0;
		real_t push_radius = 0, push_speed = 0, rage_hp = 0, rage_speed = 0, rage_power = 0;
		double windup = 0, dig = 0, period = 0, push_period = 0, duration = 0, pause = 0, gap = 0;
		int burst = 0;

		void load(const Dictionary &d) {
			shape = d.get("capsule", STANDARD);
			cave = d.get("cave", shape);
			power = d.get("power", 0.);
			reach = d.get("reach", 1.25);
			stand = d.get("stand", 1.02);
			disable_mask = d.get("disable_mask", 0);
			left_mask = d.get("left_mask", 0);
			right_mask = d.get("right_mask", 0);
			pass_x = d.get("pass_x", 0.);
			pass_z = d.get("pass_z", 0.);
			wall_depth = d.get("wall_depth", 0.);
			gate_depth = d.get("gate_depth", 0.);
			landing = d.get("landing", 0.);
			face = d.get("face", 0.);
			sight = d.get("sight", 0.);
			range = d.get("range", 0.);
			burst = d.get("burst", 0);
			gap = d.get("gap", 0.);
			period = d.get("period", 0.);
			windup = d.get("windup", 0.);
			quill_speed = d.get("quill_speed", 0.);
			flight = d.get("flight", Vector3());
			length = d.get("length", 0.);
			factor = d.get("factor", 0.);
			dig = d.get("dig", 0.);
			charge = d.get("charge", 0.);
			penetration = d.get("penetration", 0.);
			backup = d.get("backup", 0.);
			guard = d.get("guard", 0.);
			offset = d.get("offset", 0.);
			throat = d.get("throat", 0.);
			min_throw = d.get("min_throw", 0.);
			push_radius = d.get("push_radius", 0.);
			push_speed = d.get("push_speed", 0.);
			push_period = d.get("push_period", 0.);
			rage_hp = d.get("rage_hp", 0.);
			rage_speed = d.get("rage_speed", 0.);
			rage_power = d.get("rage_power", 0.);
			duel = d.get("duel", 0.);
			notice = d.get("notice", 0.);
			duration = d.get("duration", 0.);
			pause = d.get("pause", 0.);
			radius = d.get("radius", 0.);
			core = d.get("core", 0.);
		}
	};
	RoleType role_types[KIND_COUNT];

	struct Role {
		Activity state = WALK;
		int64_t victim = 0, guard = 0, gun = 0;
		double left = 0, cooldown = 0, scan = 0, clock = 0, veil_delay = .9, fan_time = 0;
		int quills = 0, fans = 0, entry = 0, confined = 0;
		bool spent = false, enraged = false, cave = false, post = false, right = true;
		real_t charge_speed = 0, radius = 0, cave_exit = 0;
		Vector3 direction, aim;
		Vector3 cover{INFINITY, INFINITY, INFINITY}, firing = cover, plume = cover;
		PackedVector3Array path;
	};
	std::vector<Role> roles;
	std::vector<int> shields, storms, stars;

	// Index sparse role sources, never the 1,500 recipients. Fill cells in
	// reverse roster order, so overlapping shields resolve in slot order.
	// These are candidates only. Exact tests always use live positions.
	struct SourceCells {
		struct Link { uint64_t key; int slot, next; };
		std::array<int, 1024> heads{};
		std::vector<Link> links;
		static int cell(real_t p) { return int(std::floor(p * .125f)); }
		static int bucket(int x, int z) { return (unsigned(x)*73856093u ^ unsigned(z)*83492791u) & 1023; }
		void clear() {
			heads.fill(0);
			links.clear();
		}
		void cover(int slot, Vector3 at, real_t radius) {
			for (int z = cell(at.z - radius); z <= cell(at.z + radius); ++z)
				for (int x = cell(at.x - radius); x <= cell(at.x + radius); ++x) {
					int &head = heads[bucket(x,z)];
					links.push_back({key_at(x,z), slot, head});
					head = int(links.size());
				}
		}
		template<class Check>
		bool test(Vector3 p, Check check) const {
			if (links.empty()) return false;
			const int x = cell(p.x), z = cell(p.z);
			const uint64_t key = key_at(x,z);
			for (int link = heads[bucket(x,z)]; link; ) {
				const Link &item = links[link-1];
				if (item.key == key && check(item.slot)) return true;
				link = item.next;
			}
			return false;
		}
	};
	SourceCells shield_cells, veil_cells;
	Array events;
	bool spacing_dirty = false;
	struct Order {
		Vector3 goal, facing, start;
		Stage previous = INCOMING;
		int target = -1;
		bool engaged = false, pursue = true, direct = false, confined = false, fixed_heading = false;
		real_t charge = 0;
	};

	static void bind_roles() {
		ClassDB::bind_method(D_METHOD("role_profile", "enable"), &AsterSwarmMarch::role_profile);
		ClassDB::bind_method(D_METHOD("role_costs"), &AsterSwarmMarch::role_costs);
		ClassDB::bind_method(D_METHOD("role_entry", "id", "path", "confined"), &AsterSwarmMarch::role_entry);
		ClassDB::bind_method(D_METHOD("role_bounds", "layout"), &AsterSwarmMarch::role_bounds);
		ClassDB::bind_method(D_METHOD("role_world", "ids", "snapshot"), &AsterSwarmMarch::role_world);
		ClassDB::bind_method(D_METHOD("role_events"), &AsterSwarmMarch::role_events);
		ClassDB::bind_method(D_METHOD("role_effects", "lamp"), &AsterSwarmMarch::role_effects);
		ClassDB::bind_method(D_METHOD("role_jammed"), &AsterSwarmMarch::role_jammed);
		ClassDB::bind_method(D_METHOD("role_visible", "id"), &AsterSwarmMarch::role_visible);
		ClassDB::bind_method(D_METHOD("role_info", "id"), &AsterSwarmMarch::role_info);
	}

	void reset_roles() {
		roles.clear();
		costs_by_role = Cost{};
		shields.clear();
		shield_cells.clear();
		veil_cells.clear();
		storms.clear();
		stars.clear();
		role_scene.clear();
		role_boxes.clear();
		events = Array();
		spacing_dirty = false;
		for (RoleType &t : role_types) t = RoleType{};
		for (BodyProbe &b : probes) b = BodyProbe{};
	}

	void setup_roles() {
		reset_roles();
		for (int k = 0; k < KIND_COUNT; ++k)
			if (species_counts[k]) role_types[k].load(species_data[k]);
		roles.resize(walkers.size());
		for (int i = 0; i < int(walkers.size()); ++i) spawn_role(i);
	}

	void spawn_role(int i) {
		if (!mixed) return;
		if (roles.size() < walkers.size()) roles.resize(walkers.size());
		Role &a = roles[i];
		a = Role{};
		if (walkers[i].kind == K_REAPER) walkers[i].action = SICKLE;
		if (tanks[i] || walkers[i].kind == K_STORM || walkers[i].kind == K_STAR) {
			auto &group = tanks[i] ? shields : walkers[i].kind == K_STORM ? storms : stars;
			if (std::find(group.begin(), group.end(), i) == group.end()) group.push_back(i);
		}
	}

	bool role_entry(int64_t id, const PackedVector3Array &path, int confined) {
		const int i = resolve(id);
		if (!mixed || i < 0 || path.is_empty() || confined < 0 || confined > path.size()) return false;
		for (int j = 0; j < path.size(); ++j)
			if (!path[j].is_finite()) return false;
		Walker &w = walkers[i];
		Role &a = roles[i];
		if (w.buried || a.state != WALK) return false;
		a.path = path;
		a.confined = confined;
		a.entry = 0;
		goals[i] = path[0];
		if (tanks[i]) {
			Vector3 d = path[0] - points[i];
			w.yaw = Math::atan2(-d.x, -d.z);
			a.cave = w.kind == K_TANK;
			a.cave_exit = points[i].z - role_types[w.kind].throat;
		}
		return true;
	}

	void rebuild_spacing() {
		PackedInt64Array visible = ids;
		if (mixed && (species_counts[K_RAM] || air_enabled))
			for (int i = 0; i < ids.size(); ++i)
				if (walkers[i].buried || off_ground(i)) visible[i] = 0;
		epoch = grid->rebuild(points, visible, tanks, distances.x, distances.y, distances.z);
		spacing_dirty = false;
	}

	void role_event(int i, const char *type, Vector3 from, Vector3 to = Vector3(), int64_t target = 0,
			double value = 0, double penetration = 0) {
		Dictionary e;
		e["type"] = String(type);
		e["id"] = ids[i];
		e["kind"] = walkers[i].kind;
		e["target"] = target;
		e["from"] = from;
		e["to"] = to;
		e["value"] = value;
		e["penetration"] = penetration;
		events.push_back(e);
	}

	Array role_events() {
		if (events.is_empty()) return Array();
		Array batch = events;
		events = Array();
		return batch;
	}

	bool role_disabled(int i) const {
		const Walker &w = walkers[i];
		return (w.missing & role_types[w.kind].disable_mask) != 0;
	}

	bool role_catapult_active(int i) const {
		return walkers[i].kind == K_CATAPULT && (walkers[i].action == DIG_ROCK || walkers[i].action == THROW_ROCK);
	}

	real_t role_speed(int i) const {
		const Walker &w = walkers[i];
		return w.base_speed * (mixed && roles[i].enraged ? role_types[w.kind].rage_speed : 1);
	}

	real_t role_power(int i) const {
		const Walker &w = walkers[i];
		const RoleType &t = role_types[w.kind];
		real_t value = t.power;
		if (roles[i].enraged) value *= t.rage_power;
		if (w.missing & t.left_mask) value *= .62f;
		if (w.missing & t.right_mask) value *= .62f;
		return value;
	}

	// Called synchronously by damage_hit after the organ mask changes.
	void role_lost(int i) {
		Walker &w = walkers[i];
		Role &a = roles[i];
		const RoleType &t = role_types[w.kind];
		if (w.kind == K_REAPER) {
			reaper_pose(i);
			return;
		}
		if (!role_disabled(i)) return;
		if (w.kind == K_STORM) {
			int broken = 0;
			for (uint64_t bits = w.missing & t.disable_mask; bits; bits &= bits - 1) ++broken;
			while (a.fans < broken) {
				a.radius *= .74f;
				++a.fans;
			}
			if (a.fans >= 3) a.radius = 0;
			return;
		}
		if (w.kind == K_CATAPULT && a.state != WALK && size_t(i) < routes.size()) {
			routes[i].stage = FRONT;
			routes[i].update = 0;
		}
		a.victim = 0;
		a.left = 0;
		a.quills = 0;
		a.state = w.kind == K_STAR ? WATCH : WALK;
		w.action = a.enraged ? RAGE : NORMAL;
		w.action_phase = 0;
		w.next = tick;
	}

#include "swarm_role_world.h"
#include "swarm_ranged.h"
#include "swarm_burrow.h"
#include "swarm_heavy.h"
#include "swarm_hive.h"

	// Special actions either consume the step or leave the common route and
	// player pursuit intact. All paths share the movement and strike commit.
	void prepare_role(PhysicsDirectSpaceState3D *space, int i, Order &order, bool alive, double delta) {
		Walker &w = walkers[i];
		Role &a = roles[i];
		Route &r = routes[i];
		a.clock += delta;
		a.left = MAX(0., a.left - delta);
		a.cooldown = MAX(0., a.cooldown - delta);
		a.scan -= delta;
		w.kick = MAX(0., w.kick - delta);
		order.confined = r.stage == INCOMING && a.entry < a.confined;
		switch (w.kind) {
			case K_SHOOTER:
				if (!role_disabled(i) && (r.visible || a.state == BURST || r.stage != INCOMING || points[i].z <= 119.f)) quill_action(space, i, order, delta);
				break;
			case K_RAM:
				if (!a.spent) burrow(space, i, order, delta);
				break;
			case K_CATAPULT:
				if (!role_disabled(i)) prepare_catapult(i, order);
				break;
			case K_TANK:
				if (a.cave && (r.stage != INCOMING || points[i].z < a.cave_exit)) a.cave = false;
				if (a.scan <= 0) assign_screen(i);
				break;
			case K_CRUSHER: crusher(space, i, order, delta); break;
			case K_STORM: veil(i, delta); break;
			case K_REAPER: case K_STAR: guard_hive(i, order, alive); break;
		}
	}

	void finish_role(PhysicsDirectSpaceState3D *space, int i, Order &order, double delta, real_t lane) {
		Walker &w = walkers[i];
		Route &r = routes[i];
		Role &a = roles[i];
		if (r.stage == INCOMING || w.buried) return;
		if (w.kind == K_RAM) {
			if (!order.engaged) ram_action(space, i, order, delta);
			else if (a.spent && a.state != WALK) {
				a.victim = 0;
				a.state = WALK;
				w.action = NORMAL;
			}
		} else if (w.kind == K_CATAPULT && !order.engaged && !role_disabled(i)) {
			catapult_action(space, i, order, lane, delta);
		} else if ((w.kind == K_REAPER || w.kind == K_STAR) && !order.engaged) {
			order.engaged = true;
			if (flat(points[i] - w.home).length_squared() > .4f) order.goal = w.home;
			else order.facing = order.pursue ? flat(player - points[i]) : Vector3(0,0,-1);
		}
	}

	real_t entry_tolerance(int i) const {
		if (!mixed) return .25f;
		const Role &a = roles[i];
		if (a.entry < a.confined) return .13f;
		if (!tanks[i] || a.entry + 1 >= a.path.size()) return .25f;
		const real_t reach = MIN(1.48f, role_capsule(i).x + .57f);
		return reach * reach;
	}

	void next_entry(int i) {
		if (mixed) {
			Role &a = roles[i];
			if (++a.entry < a.path.size()) {
				goals[i] = a.path[a.entry];
				walkers[i].next = tick;
				return;
			}
			a.cave = false;
		}
		routes[i].stage = FRONT;
	}

	const char *role_label(int i) const {
		const Role &a = roles[i];
		const Route r = size_t(i) < routes.size() ? routes[i] : Route{};
		static const char *stages[] = {"incoming", "front", "approach", "cross", "inside", "return_to_transit", "ramp", "ledge", "drop"};
		static const char *actions[] = {"walk", "shooter_aim", "dig", "burrowing", "ram_approach",
			"ram_windup", "ram_charge", "ram_retreat", "catapult_search", "catapult_retreat",
			"catapult_advance", "catapult_dig", "catapult_throw", "crusher_throw", "watch", "charging", "interference"};
		return a.state == WALK ? stages[r.stage] : actions[a.state];
	}

	Dictionary role_info(int64_t id) const {
		const int i = resolve(id);
		Dictionary info;
		if (!mixed || i < 0) return info;
		const Role &a = roles[i];
		const Walker &w = walkers[i];
		const Route r = size_t(i) < routes.size() ? routes[i] : Route{};
		info["state"] = String(role_label(i));
		info["action"] = w.action;
		info["phase"] = w.action_phase;
		info["cooldown"] = a.cooldown;
		info["remaining"] = a.left;
		info["target"] = a.victim ? a.victim : r.target;
		info["guard"] = a.guard;
		info["gun"] = a.gun;
		info["quills_left"] = a.quills;
		info["quills_disabled"] = w.kind == K_SHOOTER && role_disabled(i);
		info["throw_disabled"] = (w.kind == K_CATAPULT || w.kind == K_CRUSHER) && role_disabled(i);
		info["speed"] = role_speed(i);
		info["power"] = role_power(i);
		info["leg_factor"] = w.leg_factor;
		info["charge_speed"] = a.charge_speed;
		info["buried"] = w.buried;
		info["burrow_spent"] = a.spent;
		info["enraged"] = a.enraged;
		info["blocked"] = w.kind == K_STORM ? a.fans >= 3 : role_disabled(i);
		info["missing_fans"] = a.fans;
		info["veil_radius"] = a.radius;
		info["fan_time"] = a.fan_time;
		info["jamming"] = a.state == JAM;
		info["slash_right"] = a.right;
		info["home"] = w.home;
		info["cover"] = a.cover;
		info["firing_position"] = a.firing;
		info["windup"] = w.windup;
		info["strike_left"] = w.strike_left;
		info["capsule"] = role_capsule(i);
		info["entry_index"] = a.entry;
		info["release"] = role_socket(i, a.quills);
		return info;
	}
