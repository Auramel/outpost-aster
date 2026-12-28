// Outpost Aster. One instance for the lifetime of a canyon, only used on the
// scene thread. Keep Jolt queries on the actual body and current live world.
#include <godot_cpp/classes/character_body3d.hpp>
#include <godot_cpp/classes/kinematic_collision3d.hpp>
#include <godot_cpp/classes/physics_direct_space_state3d.hpp>
#include <godot_cpp/classes/physics_shape_query_parameters3d.hpp>
#include <godot_cpp/classes/world3d.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/basis.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/typed_array.hpp>
#include <cmath>

using namespace godot;

class AsterSandSupport : public RefCounted {
	GDCLASS(AsterSandSupport, RefCounted);

	Ref<PhysicsShapeQueryParameters3D> clearance;
	Ref<KinematicCollision3D> contact;
	Dictionary terrain;
	Vector3 down;
	double lift = 0, min_up = 0, march_start = 0, march_sq = 0;

	enum Status {
		UNAVAILABLE, INITIAL_SLOPE, LONG_STEP, OBSTACLE, MISSING,
		FOREIGN, STEEP, NORMAL_CHANGE, LATERAL, HEIGHT, PLANE, SUPPORTED
	};

	// Columns carry a candidate foot position, surface normal and horizontal
	// probe position with the integral status in y. Never use as a rotation.
	static Basis reply(Status status, const Vector3 &origin = Vector3(),
			const Vector3 &normal = Vector3(), const Vector3 &point = Vector3()) {
		return Basis(point, normal, Vector3(origin.x, real_t(status), origin.z));
	}

protected:
	static void _bind_methods() {
		ClassDB::bind_method(D_METHOD("configure_sand", "clearance", "contact", "terrain", "down",
				"lift", "min_up", "march_start", "march_sq"), &AsterSandSupport::configure);
		ClassDB::bind_method(D_METHOD("query_sand", "body", "at", "motion", "up"), &AsterSandSupport::support);
	}

public:
	void configure(const Ref<PhysicsShapeQueryParameters3D> &box, const Ref<KinematicCollision3D> &hit,
			const Dictionary &ground, const Vector3 &sweep, double height, double slope,
			double boundary, double limit_sq) {
		clearance = box;
		contact = hit;
		terrain = ground;
		down = sweep;
		lift = height;
		min_up = slope;
		march_start = boundary;
		march_sq = limit_sq;
	}

	Basis support(CharacterBody3D *body, const Vector3 &at, Vector3 motion, const Vector3 &up) {
		if (!body || clearance.is_null() || contact.is_null()) {
			return reply(UNAVAILABLE);
		}
		const bool marching = double(at.z) > march_start;
		if (double(up.y) < min_up) {
			return reply(INITIAL_SLOPE);
		}
		if (double(motion.length_squared()) > (marching ? march_sq : .01)) {
			return reply(LONG_STEP);
		}
		const Vector3 vertical(0, 1, 0);
		if (motion.dot(up) < 0) {
			motion = vertical.cross(motion).cross(up).normalized() * motion.slide(up).length();
			motion.y = 0;
		}
		Vector3 center = at + vertical * real_t(.58);
		if (marching) {
			center += motion * real_t(.5);
		}
		clearance->set_transform(Transform3D(Basis(), center));
		const Ref<World3D> world = body->get_world_3d();
		PhysicsDirectSpaceState3D *space = world.is_valid() ? world->get_direct_space_state() : nullptr;
		if (!space) {
			return reply(UNAVAILABLE);
		}
		if (!space->intersect_shape(clearance, 1).is_empty()) {
			return reply(OBSTACLE);
		}
		Transform3D from = body->get_global_transform();
		from.origin = at + motion + vertical * real_t(lift);
		if (!body->test_move(from, down, contact, body->get_safe_margin(), false, 1)) {
			return reply(MISSING, from.origin);
		}
		const Vector3 normal = contact->get_normal();
		if (!terrain.has(contact->get_collider_rid())) {
			return reply(FOREIGN, from.origin, normal);
		}
		if (double(normal.y) < min_up) {
			return reply(STEEP, from.origin, normal);
		}
		if (double(normal.dot(up)) < .995) {
			return reply(NORMAL_CHANGE, from.origin, normal);
		}
		const Vector3 travel = contact->get_travel();
		const Vector3 point = from.origin + travel;
		// In the script, component subtraction is scalar Float (double),
		// whereas vector subtraction and dot round at engine real_t precision.
		Status status = SUPPORTED;
		if (!(std::abs(double(travel.x)) < .00001 && std::abs(double(travel.z)) < .00001)) {
			status = LATERAL;
		} else if (!(std::abs(double(point.y) - double(at.y)) < .075)) {
			status = HEIGHT;
		} else if (!(std::abs(double((point - at).dot(up))) < .005)) {
			status = PLANE;
		}
		return reply(status, from.origin, normal, point);
	}
};

void register_aster_sand() { GDREGISTER_CLASS(AsterSandSupport); }
