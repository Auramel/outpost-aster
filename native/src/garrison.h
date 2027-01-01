#pragma once
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <array>
#include <algorithm>
#include <cmath>
#include "garrison_routes.h"

// Only the director changes a billet's occupant or grants a workplace.
// Physical health and ammunition live in the scene, once per person.
class AsterGarrison : public godot::RefCounted {
	GDCLASS(AsterGarrison, godot::RefCounted);
	using Vec = godot::Vector3;
	using Ints = godot::PackedInt32Array;
	using Points = godot::PackedVector3Array;
	static constexpr int N = GARRISON_CAPACITY, INPUT = 5, OUTPUT = 8;
	static constexpr int FIX = N, ISSUE = FIX + 2, COVER = ISSUE + 1, LAND = 100;
	static constexpr int LANES_PER_GROUP = 3, OUTWORK = 19;
	static constexpr int AT_GRIPS = 1 << 4, PASSAGE_OPEN = 1 << 5;
	static constexpr int BED = 60, AID = 80, WAIT = 206, CRATE = 119;
	static_assert(COVER + N <= BED && AID + 5 <= LAND && LAND + 19 <= CRATE);
	enum Job { POST, REPAIR, REFILL, REST, ASSIST, SHELTER, QUEUE, HAUL, STAND_BY, WALK_OUT };
	enum Flight { DOCKED, INBOUND, UNLOADING, OUTBOUND };
	enum Recovery { ON_DECK, CLEAR_BREACH, APPROACH_GATE, CLIMB };
	struct Seat {
		Recovery recovery = ON_DECK;
		Vec refuge;
		int generation = 0, id = 0, person = 0;
		int goal = -1, version = 0, failed = -1;
		Job job = POST;
		bool at = false, wounded = false, delivered = false;
		double age = 0, retry = 0, cool = 0, wait = 0;
	};
	std::array<Seat,N> seats{};
	GarrisonRoutes routes;
	int count = 0, serial = 0, beds = 0, quarter = 0, critical = 0;
	double delay = 0, eta = -1, air_time = 0, ground_time = 0, transit = 0;
	int on_ramp = 0, manifest = 0, ticket = 0, backlog = 0;
	Flight flight = DOCKED;
	Ints result;
	Points waypoints;
	Vec apron, yard;

	void assign(int i, Job job, int goal) {
		Seat &s = seats[i];
		if (s.job == job && s.goal == goal) return;
		routes.reset(i);
		s.job = job;
		s.goal = goal;
		s.age = 0;
		s.at = s.delivered = false;
		++s.version;
	}
	void admit(int i) {
		int generation = seats[i].generation + 1;
		Seat &s = seats[i] = Seat{};
		s.generation = generation;
		s.id = (generation << 5) | i;
		s.person = ++serial;
		assign(i, POST, i);
	}
	static bool near(Vec p, Vec q, bool bed = false) {
		Vec d = p - q;
		// An ordinary stop up to 22 cm short on both sides closes the
		// 1.32 m aisle between beds to the second medic (0.58 m diameter).
		const float radius = bed ? .052f : .22f;
		return std::abs(d.y) < .44f && d.x*d.x + d.z*d.z < radius*radius;
	}
	static bool available(const Seat &s, int goal) {
		return s.retry <= 0 || s.failed != goal;
	}
	int closest(int i, Vec p, int start, int size, int busy) {
		const Seat &s = seats[i];
		int best = -1;
		float distance = 1e6f;
		for (int k = 0; k < size; k++) {
			int g = start + k;
			if ((busy & (1 << k)) || !available(s,g)) continue;
			float d = routes.distance(p,g);
			if (d >= 0 && d < distance) {
				distance = d;
				best = g;
			}
		}
		return best;
	}
	static int flank(int i) {
		if (i >= OUTWORK) return 1 + (i - OUTWORK) % 2;
		return (i == 3 || i == 4 || i == 15) ? 1 :
				(i == 5 || i == 6 || i == 16) ? 2 : 0;
	}
	bool needs_repair(int i, const int32_t *a) const {
		return i < 2 && (a[4] & 7) == 3 && available(seats[i],FIX+i);
	}
	// The masonry is gone under this soldier. Leave the repair volume on
	// foot, face the swarm on the sand and never open a gate for the enemy.
	void recover(int i, Vec p, int flags) {
		auto &s = seats[i];
		const bool open = flags & PASSAGE_OPEN;
		if (s.recovery == ON_DECK) {
			if (p.y > apron.y + .6f || p.z < 12.f) return;
			s.recovery = CLEAR_BREACH;
			s.refuge = Vec(p.x,apron.y,apron.z);
			assign(i,POST,-1);
		}
		if (s.recovery == CLEAR_BREACH && near(p,s.refuge) && open) {
			s.recovery = APPROACH_GATE;
			s.refuge.x = apron.x + (flank(i) == 1 ? -.56f : .56f);
		}
		if (s.recovery == APPROACH_GATE && near(p,s.refuge) && open) {
			s.recovery = CLIMB;
			s.refuge = Vec(s.refuge.x,yard.y,yard.z);
		}
		if (s.recovery == CLIMB && near(p,s.refuge)) {
			s.recovery = ON_DECK;
			assign(i,POST,i);
		}
	}
	// Clinical state is latched until recovery. Releasing a bed temporarily
	// (a higher priority repair, the player, or a closed ward) cannot heal it.
	void plan(double dt, const Vec *pos, const int32_t *input, bool storm, int occupied, bool depot) {
		int occupied_beds = occupied, covered = 0, nurses = 0, patients = 0;
		int fetching = -1, candidate = -1;
		double urgency = -1e9;
		// The issue window opens before the previous soldier gets back.
		// Stagger planned trips on the same flank through the return leg.
		int returning = 0;
		for (int i = 0; i < count; ++i) {
			const auto &s = seats[i];
			if (s.id && s.recovery == ON_DECK && flank(i) && ((s.job == REFILL && s.delivered) ||
					(s.job == POST && !s.at && s.age < 25. && s.version > 1)))
				returning |= flank(i);
		}
		for (int i = 0; i < count; ++i) {
			Seat &s = seats[i];
			if (!s.id || s.job == WALK_OUT) continue;
			const auto *a = input + i*INPUT;
			s.retry -= dt;
			s.cool -= dt;
			if (a[1] <= critical) s.wounded = true;
			if (a[1] >= 10000) s.wounded = false;
			if (i >= OUTWORK) {
				recover(i,pos[i],a[4]);
				if (s.recovery != ON_DECK) continue;
			}
			if (needs_repair(i,a)) {
				assign(i, REPAIR, FIX+i);
				continue;
			}
			if (s.job == REST && s.wounded && !(occupied_beds & (1 << (s.goal-BED)))) {
				occupied_beds |= 1 << (s.goal-BED);
				if (s.at && near(pos[i],routes.point(s.goal),true)) patients |= 1 << (s.goal-BED);
			} else if (storm && s.job == SHELTER && s.goal >= COVER && s.goal < COVER+N) {
				covered |= 1 << (s.goal-COVER);
			} else if (s.job == REFILL && !s.wounded && !storm && depot && a[3] && !s.delivered) {
				fetching = i;
			}
			// A single issue window. Empty weapons go first, then time waiting
			// and journey cost. A partial fill goes back to duty before requeue.
			bool wants = a[2] >= 0 && a[2] <= quarter;
			s.wait = wants ? s.wait + dt : 0.;
			if (wants && !(returning & flank(i)) && !s.wounded && !storm && depot && a[3] && s.cool <= 0 && available(s,ISSUE)) {
				double d = routes.distance(pos[i],ISSUE);
				double score = (a[2] == 0 ? 100. : 0.) + s.wait - a[2]*.001 - d*.03;
				if (d >= 0 && d < 1e6 && score > urgency) {
					candidate = i;
					urgency = score;
				}
			}
		}
		if (fetching == -1) fetching = candidate;
		// Choose reachable beds before dispatching attendants. Existing
		// reservations are kept even when another person comes closer.
		for (int i = 0; i < count; ++i) {
			Seat &s = seats[i];
			if (!s.id || s.job == WALK_OUT) continue;
			const auto *a = input + i*INPUT;
			if (s.recovery != ON_DECK || needs_repair(i,a)) continue;
			if (s.job == STAND_BY && s.goal < 0 && s.retry > 0. && !s.wounded && !storm) continue;
			if (s.wounded) {
				if (s.job == REST && !(occupied & (1 << (s.goal-BED)))) continue;
				int goal = occupied < 0 ? -1 : closest(i,pos[i],BED,beds,occupied_beds);
				if (goal >= 0) {
					occupied_beds |= 1 << (goal-BED);
					assign(i, REST, goal);
					continue;
				}
				if (!storm && occupied >= 0 && available(s, WAIT+i)) {
					assign(i, QUEUE, WAIT+i);
					continue;
				}
			}
			if ((i == 9 || i == 18) && !s.wounded && patients) {
				int g = s.job == ASSIST && (patients & ~nurses & (1 << (s.goal-AID))) ?
						s.goal : closest(i,pos[i],AID,beds,~patients | nurses);
				if (g >= 0) {
					nurses |= 1 << (g-AID);
					assign(i, ASSIST, g);
					continue;
				}
			}
			if (storm) {
				if (s.job == SHELTER && s.goal >= COVER && s.goal < COVER+N) {
					if (!s.at || a[4] & 8 || s.age < .6) continue;
					s.failed = s.goal;
					s.retry = 4;
				}
				if (a[4] & 8) {
					assign(i, SHELTER, -1);
					continue;
				}
				int g = closest(i,pos[i],COVER,N,covered);
				if (g >= 0) covered |= 1 << (g-COVER);
				assign(i, SHELTER, g);
				continue;
			}
			if (i == fetching && (s.job != STAND_BY || s.goal != -1 || s.retry <= 0.)) {
				assign(i, REFILL, ISSUE);
			} else if (i < 2 && (a[4] & 7) == 2) {
				// The player has priority at the grips. Stand to one side.
				assign(i, STAND_BY, FIX+i);
			} else if (i == 8) {
				int dest = s.job == HAUL ? s.goal : i;
				if (s.at && s.age >= 4.) dest = dest == i ? CRATE : i;
				assign(i, HAUL, dest);
			} else {
				assign(i, POST, i);
			}
		}
	}
protected:
	static void _bind_methods() {
		using namespace godot;
		ClassDB::bind_method(D_METHOD("command_order","offers","funds","ground","air"), &AsterGarrison::command_order);
		ClassDB::bind_method(D_METHOD("command_batch","offers","funds","ground","air","slots"), &AsterGarrison::command_batch);
		BIND_CONSTANT(COMMAND_GROUND)
		BIND_CONSTANT(COMMAND_AIR)
		BIND_CONSTANT(COMMAND_WEAR)
		BIND_CONSTANT(COMMAND_FLEET)
		BIND_CONSTANT(COMMAND_STOCK)
		BIND_CONSTANT(GARRISON_CAPACITY)
		BIND_CONSTANT(FIX)
		BIND_CONSTANT(ISSUE)
		BIND_CONSTANT(COVER)
		BIND_CONSTANT(WAIT)
		BIND_CONSTANT(LAND)
		BIND_CONSTANT(OUTWORK)
		BIND_CONSTANT(PASSAGE_OPEN)
		BIND_CONSTANT(LANES_PER_GROUP)
		ClassDB::bind_method(D_METHOD("setup","map","size","settings"), &AsterGarrison::setup);
		ClassDB::bind_method(D_METHOD("step","delta","positions","actors","storm","occupied","depot"), &AsterGarrison::step);
		ClassDB::bind_method(D_METHOD("orders"), &AsterGarrison::orders);
		ClassDB::bind_method(D_METHOD("identity","slot"), &AsterGarrison::identity);
		ClassDB::bind_method(D_METHOD("retire","id"), &AsterGarrison::retire);
		ClassDB::bind_method(D_METHOD("issue","id","revision"), &AsterGarrison::issue);
		ClassDB::bind_method(D_METHOD("transport","delta","clear"), &AsterGarrison::transport);
		ClassDB::bind_method(D_METHOD("disembark","ticket","max_count"), &AsterGarrison::disembark, DEFVAL(LANES_PER_GROUP));
		ClassDB::bind_method(D_METHOD("manifest_pending"), &AsterGarrison::manifest_pending);
		ClassDB::bind_method(D_METHOD("ramp_busy"), &AsterGarrison::ramp_busy);
	}
public:
	// Each row is [seat, full price, rank, utility, demand kind, observation %].
	enum Demand { COMMAND_GROUND = 1, COMMAND_AIR, COMMAND_WEAR, COMMAND_FLEET, COMMAND_STOCK };
	int command_order(const Ints &offers, int funds, int ground, int air) const {
		return best_offer(offers,funds,ground,air,0);
	}

	// One shared budget, at most one action per staffed console. Reserve
	// full prices here. The scene settles rebates on successful payments.
	Ints command_batch(const Ints &offers, int funds, int ground, int air, int slots) const {
		Ints picks;
		int busy = 0;
		while (picks.size() < slots && funds > 0) {
			const int index = best_offer(offers,funds,ground,air,busy);
			if (index < 0) break;
			const auto *row = offers.ptr() + index * OFFER_WIDTH;
			busy |= 1 << row[0];
			funds -= row[1];
			picks.push_back(index);
		}
		return picks;
	}

private:
	static constexpr int OFFER_WIDTH = 6;
	int best_offer(const Ints &offers, int funds, int ground, int air, int busy) const {
		if (funds <= 0 || offers.size() % OFFER_WIDTH || ground < 0 || air < 0) return -1;
		const double total = std::max(1., double(ground) + air);
		// Damp fluctuations caused by a single incidental contact.
		const double pressure = std::min(1., total / 24.);
		double best = 0.;
		int order = -1;
		for (int i = 0; i < offers.size(); i += OFFER_WIDTH) {
			const auto *row = offers.ptr() + i;
			const int officer = row[0], price = row[1], rank = row[2], value = row[3];
			if (officer < 12 || officer > 14 || officer >= count || price <= 0 ||
					price > funds || rank < 0 || value <= 0 || (busy & (1 << officer))) continue;
			const Seat &s = seats[officer];
			if (!s.id || !s.at || s.wounded || s.job != POST || s.goal != officer || s.age < 1.) continue;
			const double fraction = std::clamp(row[5], 0, 100) * .01;
			double demand = 1.;
			switch (row[4]) {
				case 0: break;
				case COMMAND_GROUND: demand += pressure * ground / total; break;
				case COMMAND_AIR: demand += 2. * pressure * air / total; break;
				case COMMAND_WEAR: demand += 4. * (1.-fraction) * (1.-fraction); break;
				case COMMAND_FLEET: demand = fraction == 0. ? 16. : 1.-fraction; break;
				case COMMAND_STOCK: demand = 1.-fraction; break;
				default: continue;
			}
			// Compare marginal utility. Saturating price penalty prevents
			// cheap late ranks from starving the artillery and support lines.
			const double score = value * demand / ((1. + .53 * rank) * (1. + price / (price + 350.)));
			if (score > best) {
				order = i / OFFER_WIDTH;
				best = score;
			}
		}
		return order;
	}

public:
	bool setup(const godot::Dictionary &map, int size, const godot::Dictionary &settings) {
		if (count || size < 1 || size > N || !map.has("bed_count") || !map.has("points") ||
				!map.has("apron") || !map.has("yard")) return false;
		beds = int(map["bed_count"]);
		Points points = map["points"];
		if (beds < 0 || beds > 5 || points.size() < WAIT + N) return false;
		apron = map["apron"];
		yard = map["yard"];
		if (!apron.is_finite() || !yard.is_finite()) return false;
		count = size;
		quarter = std::round(double(settings["ammo"]) * 10000.);
		critical = std::round(double(settings["wound"]) * 10000.);
		delay = settings["delay"];
		air_time = settings["flight"];
		ground_time = settings["landing"];
		result.resize(N*OUTPUT);
		waypoints.resize(N);
		routes.setup(map);
		bool single = settings.get("one",false);
		for (int i = 0; i < count; ++i) if (!single || i == 3) admit(i);
		return true;
	}
	int identity(int i) const {
		return i >= 0 && i < count ? seats[i].id : 0;
	}
	bool retire(int id) {
		int i = id & 31;
		if (!id || identity(i) != id) return false;
		seats[i].id = 0;
		on_ramp &= ~(1 << i);
		routes.reset(i);
		if (!backlog) eta = delay;
		backlog |= 1 << i;
		return true;
	}
	bool issue(int id, int revision) {
		int i = id & 31;
		if (!id || identity(i) != id) return false;
		Seat &s = seats[i];
		if (s.job != REFILL || !s.at || s.age < .5 || s.delivered || s.version != revision) return false;
		s.delivered = true;
		s.cool = 3.;
		s.wait = 0.;
		return true;
	}
	// x phase, y normalized approach, z ticket. The frozen manifest and
	// following queue are disjoint, even if another loss occurs in transit.
	Vec transport(double dt, bool clear) {
		if (backlog) eta = std::max(0.,eta-dt);
		if (flight == DOCKED && backlog && eta <= 0. && clear) {
			manifest = backlog;
			backlog = 0;
			flight = INBOUND;
			transit = 0;
			++ticket;
		}
		if (flight == INBOUND && !clear) {
			backlog |= manifest;
			manifest = 0;
			eta = 0.;
			flight = OUTBOUND;
		}
		if (flight == INBOUND) {
			transit = std::min(air_time,transit+dt);
			if (transit >= air_time) flight = UNLOADING;
		} else if (flight == UNLOADING && !manifest && !on_ramp) {
			transit += dt;
			if (transit >= air_time+ground_time) {
				transit = air_time;
				flight = OUTBOUND;
			}
		} else if (flight == OUTBOUND) {
			transit = std::max(0.,transit-dt);
			if (!transit) flight = DOCKED;
		}
		return Vec(flight, std::min(1.,transit/air_time), ticket);
	}
	bool manifest_pending() const { return manifest != 0; }
	bool ramp_busy() const { return on_ramp != 0; }
	int disembark(int number, int max_count = LANES_PER_GROUP) {
		max_count = std::min(max_count, LANES_PER_GROUP);
		if (number != ticket || flight != UNLOADING || !manifest || on_ramp || max_count <= 0) return 0;
		int group = 0, size = 0;
		for (int i = 0; i < count && size < max_count; ++i) {
			if (!(manifest & (1 << i))) continue;
			if (seats[i].id) return 0;
			group |= 1 << i;
			++size;
		}
		manifest &= ~group;
		on_ramp = group;
		int lane = 0;
		for (int i = 0; i < count; ++i) if (group & (1 << i)) {
			admit(i);
			assign(i,WALK_OUT,LAND + lane++);
		}
		return group;
	}
	Points step(double dt, const Points &positions, const Ints &actors, bool storm, int occupied, bool depot) {
		if (dt <= 0 || positions.size() != N || actors.size() != N*INPUT) return {};
		const auto *a = actors.ptr();
		const auto *p = positions.ptr();
		for (int i = 0; i < count; ++i) {
			if (a[i*INPUT] != seats[i].id || !p[i].is_finite()) return {};
		}
		// Commit exits only from an accepted snapshot. No reassignment,
		// including repairs or storms, until the passenger is on the apron.
		if (on_ramp) for (int i = 0; i < count; ++i) {
			if (!(on_ramp & (1 << i))) continue;
			Vec landing = routes.point(seats[i].goal);
			if (!near(p[i],landing) || std::abs(p[i].y - landing.y) > .09f) continue;
			on_ramp &= ~(1 << i);
			assign(i,POST,i);
		}
		plan(dt,p,a,storm,occupied,depot);
		auto *out = result.ptrw();
		auto *next = waypoints.ptrw();
		int assisted = 0;
		for (int i = 0; i < count; ++i) {
			Seat &s = seats[i];
			int *row = out + i*OUTPUT;
			row[0] = s.id;
			if (!s.id) continue;
			// A borrowed gun rotates around its pedestal. Only extend a live
			// lease at the actual handles. Arrivals still use the fixed waypoint.
			const int station = a[i*INPUT+4];
			bool manning = i < 2 && s.job == POST && s.at && (station & 7) == 1 && (station & AT_GRIPS);
			const bool outside = s.recovery != ON_DECK;
			// A gate can close during the approach. Hold position until the
			// path ahead reopens, even if a gate behind has already closed.
			const bool hold = outside && s.recovery != CLEAR_BREACH && !(station & PASSAGE_OPEN);
			bool at = outside ? (hold || near(p[i],s.refuge)) :
				s.job != WALK_OUT && (manning || s.goal == -1 || near(p[i],routes.point(s.goal),s.job == REST));
			if (s.at != at) s.age = 0;
			s.at = at;
			s.age += dt;
			if (outside) next[i] = at ? p[i] : s.refuge;
			else next[i] = s.job == WALK_OUT ? routes.point(s.goal) : (at ? p[i] : routes.steer(i,p[i],s.goal,dt));
			if (!outside && !at && routes.blocked(i)) {
				s.retry = 4.;
				s.failed = s.goal;
				assign(i, STAND_BY,-1);
				next[i] = p[i];
			}
			if (s.job == ASSIST && s.at && s.age >= .45) assisted |= 1 << (s.goal-AID);
			row[1] = s.person;
			row[2] = s.job;
			row[3] = s.goal;
			row[4] = s.at;
			row[5] = s.version;
			row[6] = std::round(s.age*1000.);
			row[7] = 0;
		}
		for (int i = 0; i < count; ++i) {
			const auto &s = seats[i];
			if (s.id && s.job == REST && s.at && s.age >= 1.1)
				out[i*OUTPUT+7] = (assisted & (1 << (s.goal-BED))) ? 2 : 1;
		}
		return waypoints;
	}
	Ints orders() const { return result; }
};
