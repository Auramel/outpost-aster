#pragma once
#include "garrison_limits.h"

#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <algorithm>
#include <array>
#include <cmath>
#include <functional>
#include <limits>
#include <queue>
#include <utility>
#include <vector>

// The static map is shared by all agents. Cache reverse shortest paths only
// for destinations actually requested. No scene pointers or per-tick searches.
class GarrisonRoutes {
	using Vec = godot::Vector3;
	struct Link { int to; float metres; };
	struct Step { int next = -1; float cost = std::numeric_limits<float>::max(); };
	struct Walker {
		int goal = -1, next = -1;
		float remaining = std::numeric_limits<float>::max(), stalled = 0;
		Vec bypass;
		bool failed = false, in_lift = false;
	};
	std::vector<Vec> nodes;
	std::vector<std::vector<Link>> links;
	std::vector<std::vector<Step>> paths;
	std::array<Walker,GARRISON_CAPACITY> walkers{};
	struct Anchor {
		Vec origin;
		int start = -1, end = -1;
	};
	std::array<Anchor,64> anchors{};

	bool valid(int i) const {
		return i >= 0 && i < int(nodes.size()) && !links[i].empty();
	}

	// A task can be interrupted on a ramp or halfway through a doorway.
	// Rejoin that segment from the cheaper end instead of choosing a point
	// behind the wall on the next floor.
	int anchor(Vec p, const std::vector<Step> &table) {
		// The nearest segment depends only on the exact position and
		// the fixed graph. Destination costs and failed jobs remain live.
		const std::hash<decltype(p.x)> hash;
		auto &[origin,start,end] = anchors[(hash(p.x) ^ (hash(p.z) << 1)) % anchors.size()];
		if (start < 0 || p != origin) {
			start = end = -1;
			origin = p;
			float closest = std::numeric_limits<float>::max();
			for (int i = 0; i < int(nodes.size()); ++i) {
				for (auto edge : links[i]) {
					if (edge.to < i) continue;
					Vec span = nodes[edge.to] - nodes[i];
					Vec offset = p - nodes[i];
					float fraction = std::clamp(float(offset.dot(span) / span.length_squared()),0.f,1.f);
					Vec d = offset - span * fraction;
					float cost = d.length_squared() + 2.f * d.y*d.y;
					if (cost < closest) {
						closest = cost;
						start = i;
						end = edge.to;
					}
				}
			}
		}
		if (start < 0) return -1;
		float via_start = p.distance_to(nodes[start]) + table[start].cost;
		float via_end = p.distance_to(nodes[end]) + table[end].cost;
		return via_start <= via_end ? start : end;
	}

	const std::vector<Step> &toward(int goal) {
		auto &table = paths[goal];
		if (!table.empty()) return table;
		table.resize(nodes.size());
		table[goal] = {goal,0};
		using Entry = std::pair<float,int>;
		std::priority_queue<Entry,std::vector<Entry>,std::greater<Entry>> pending;
		pending.emplace(0,goal);
		while (!pending.empty()) {
			auto [cost, node] = pending.top();
			pending.pop();
			if (cost > table[node].cost) continue;
			for (auto edge : links[node]) {
				float next = cost + edge.metres;
				if (next >= table[edge.to].cost) continue;
				table[edge.to] = {node,next};
				pending.emplace(next,edge.to);
			}
		}
		return table;
	}

public:
	void setup(const godot::Dictionary &map) {
		godot::PackedVector3Array points = map.get("points",godot::PackedVector3Array());
		godot::PackedInt32Array pairs = map.get("edges",godot::PackedInt32Array());
		anchors = {};
		walkers = {};
		nodes.clear();
		if (points.size()) nodes.assign(points.ptr(),points.ptr()+points.size());
		links.assign(nodes.size(),{});
		paths.assign(nodes.size(),{});
		for (int i = 1; i < pairs.size(); i += 2) {
			int a = pairs[i-1], b = pairs[i];
			if (a < 0 || b < 0 || a >= int(nodes.size()) || b >= int(nodes.size()) || a == b) continue;
			float metres = nodes[a].distance_to(nodes[b]);
			if (!std::isfinite(metres) || metres < .001f) continue;
			links[a].push_back({b,metres});
			links[b].push_back({a,metres});
		}
	}

	Vec point(int id) const { return valid(id) ? nodes[id] : Vec(); }
	void reset(int slot) { if (unsigned(slot) < walkers.size()) walkers[slot] = Walker{}; }
	bool blocked(int slot) const { return unsigned(slot) >= walkers.size() || walkers[slot].failed; }

	float distance(Vec p, int goal) {
		if (!valid(goal)) return -1;
		const auto &table = toward(goal);
		int from = anchor(p,table);
		if (from < 0) return -1;
		const auto &step = table[from];
		return step.next < 0 ? -1.f : float(p.distance_to(nodes[from])) + step.cost;
	}

	Vec steer(int slot, Vec p, int goal, float dt) {
		if (unsigned(slot) >= walkers.size()) return p;
		auto &w = walkers[slot];
		if (!valid(goal)) { w.failed = true; return p; }
		if (w.goal != goal) {
			reset(slot);
			w.goal = goal;
			w.next = anchor(p,toward(goal));
		}
		const auto &table = toward(goal);
		if (w.next < 0 || table[w.next].next < 0) { w.failed = true; return p; }
		Vec d = nodes[w.next] - p;
		float radius = w.in_lift ? .88f : .14f;
		// If another person holds a waypoint, pass beside it on a flat
		// through aisle. Never skip a destination, stair, turn or lift.
		if (w.stalled > .75f && w.next != goal && !w.in_lift && std::abs(d.y) < .16f) {
			Vec onward = nodes[table[w.next].next] - nodes[w.next];
			if (std::abs(onward.y) < .16f && d.dot(onward) <= .74f * onward.length()) {
				for (auto edge : links[w.next]) {
					Vec back = nodes[edge.to] - nodes[w.next];
					if (back.dot(onward) < -.95f * back.length() * onward.length()) {
						radius = 1.18f;
						break;
					}
				}
			}
		}
		if (w.next != goal && std::abs(d.y) < .35f && d.x*d.x+d.z*d.z < radius*radius) {
			w.next = table[w.next].next;
			w.remaining = std::numeric_limits<float>::max();
			d = nodes[w.next] - p;
		}
		w.in_lift = std::abs(d.y) > 4.f;
		// Track best remaining distance, not speed. Sliding against a wall
		// or circling another person must not keep an invalid task alive.
		float length = d.length();
		if (length + .075f < w.remaining) {
			w.remaining = length;
			w.stalled = 0;
		} else {
			w.stalled += dt;
		}
		if (w.stalled > 3.8f) { w.failed = true; return p; }
		// A lift has no horizontal avoidance. For other obstructions try
		// passing on our right first, then the left. Cache each offset so
		// we cannot keep walking sideways off the corridor.
		if (!w.in_lift && d.x*d.x+d.z*d.z > .01f) {
			for (float t : {.28f,1.31f,2.52f}) {
				float elapsed = w.stalled - t - .014f*(slot % 7);
				if (elapsed < 0 || elapsed > .45f) continue;
				if (elapsed < dt) {
					Vec side(-d.z,0,d.x);
					w.bypass = p + side.normalized() * (t == 1.31f ? -.82f : .82f);
				}
				return w.bypass;
			}
		}
		return nodes[w.next];
	}
};
