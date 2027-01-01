"""C++ clocks for the temporary G15 Release probe. No changes to the game library."""
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
CPP = ROOT / ".tools/tmp/hq8/godot-cpp"
LIB = CPP / "bin/libgodot-cpp.macos.template_release.universal.a"
TIMES = (
    "brain", "plan", "task_distance", "path_build", "steer", "transport", "disembark",
    "targets", "gather", "choose", "sight", "melee_search",
)
COUNTS = (
    "assigned", "pending", "visited", "candidate", "heap_entries", "rays_blocked",
    "melee_tests", "melee_rays", "melee_matched", "air_crew_tests", "air_post_tests",
)
FILES = ("ground_spacing.cpp", "target_order.cpp", "garrison.h", "garrison_routes.h",
         "garrison_combat.h", "swarm_routes.h", "swarm_flight_attack.h")

# Both translation units share the same inline variables. Only synchronous calls
# on the scene thread enter these scopes. No logging or allocation on the hot path.
CLOCK = """
#pragma once
#include <chrono>
#include <godot_cpp/variant/packed_int64_array.hpp>
namespace Crew81 {
    enum Key { @KEYS@, total };
    inline int64_t calls[total]{}, ns[total]{};
    struct Clock {
        using Source = std::chrono::steady_clock;
        Key key;
        Source::time_point start;
        explicit Clock(Key id): key(id), start(Source::now()) {}
        ~Clock() {
            ns[key] += std::chrono::duration_cast<std::chrono::nanoseconds>(Source::now()-start).count();
            ++calls[key];
        }
    };
    inline godot::PackedInt64Array pull() {
        godot::PackedInt64Array result;
        result.resize(2*total);
        int64_t *p = result.ptrw();
        for (int i = 0; i < total; ++i) {
            *p++ = calls[i];
            *p++ = ns[i];
            ns[i] = calls[i] = 0;
        }
        return result;
    }
}
"""


def inject(path, edits):
    data = path.read_text()
    for before, after in edits:
        if data.count(before) != 1:
            raise ValueError(f"{path}: expected one {before!r}")
        data = data.replace(before, after)
    path.write_text(data)


def scope(anchor, name):
    return anchor, anchor + "\n\t\tCrew81::Clock measured(Crew81::" + name + ");"


def patch(project):
    project = Path(project).absolute()
    src = project / "native/src"
    if (not project.is_relative_to(ROOT / ".tools/tmp") or project.resolve() != project
            or any((src / f).resolve() != src / f for f in FILES)):
        raise ValueError("Expected an isolated release fixture")
    with (src / "crew81.h").open("x") as stream:
        stream.write(CLOCK.replace("@KEYS@", ", ".join(TIMES + COUNTS)))
    for f in ("ground_spacing.cpp", "target_order.cpp"):
        path = src / f
        path.write_text('#include "crew81.h"\n' + path.read_text())
    inject(src / "garrison.h", [
        ("s.job = job;", "++Crew81::calls[Crew81::assigned];\n\t\ts.job = job;"),
        scope("const int32_t *input, bool storm, int occupied, bool depot) {", "plan"),
        scope("Points &positions, const Ints &actors, bool storm, int occupied, bool depot) {", "brain"),
        scope("Vec transport(double dt, bool clear) {", "transport"),
        scope("int disembark(int number, int max_count = LANES_PER_GROUP) {", "disembark"),
        ("using namespace godot;", """using namespace godot;
        ClassDB::bind_method(D_METHOD("crew81_pull"), &AsterGarrison::crew81_pull);"""),
        ("public:\n\tbool setup(", "public:\n\tgodot::PackedInt64Array crew81_pull() { return Crew81::pull(); }\n\tbool setup("),
    ])
    inject(src / "garrison_routes.h", [
        scope("if (!table.empty()) return table;", "path_build"),
        scope("float distance(Vec p, int goal) {", "task_distance"),
        scope("Vec steer(int slot, Vec p, int goal, float dt) {", "steer"),
    ])
    inject(src / "garrison_combat.h", [
        scope("const PackedInt64Array &rejected, int phase, int mask) {", "targets"),
        ("if (mask && !space) return {};", """if (mask && !space) return {};
        auto sight81 = [&](Vector3 from, Vector3 to) {
            Crew81::Clock ray(Crew81::sight);
            const bool pass = clear_line(space,from,to,mask);
            if (!pass) ++Crew81::calls[Crew81::rays_blocked];
            return pass;
        };"""),
        ("!mask || clear_line(space,s.eye,center,mask)", "!mask || sight81(s.eye,center)"),
        ("mask && !clear_line(space,s.eye,center,mask)", "mask && !sight81(s.eye,center)"),
        ("if (count) visit(low, high, 0, [&](int i) {", """if (count) {
        Crew81::calls[Crew81::pending] += count;
        Crew81::Clock collect(Crew81::gather);
        visit(low, high, 0, [&](int i) {
            ++Crew81::calls[Crew81::visited];"""),
        ("int neighbors = -1;", "++Crew81::calls[Crew81::candidate];\n\t\t\tint neighbors = -1;"),
        ("\n\t\t});\n\t\tfor (int j = 0; j < count; ++j) {", """
        });
        }
        for (int j = 0; j < count; ++j) {
            Crew81::Clock choose81(Crew81::choose);"""),
        ("auto &heap = s.heap;", "auto &heap = s.heap;\n\t\t\tCrew81::calls[Crew81::heap_entries] += heap.size();"),
    ])
    # Time searches only after the personnel AABB test. Avoid a clock read
    # per enemy when the swarm is distant. Retain the original short circuit.
    inject(src / "swarm_routes.h", [
        ("at.x >= low.x - radius && at.x <= high.x + radius) {",
         "at.x >= low.x - radius && at.x <= high.x + radius) {\n\t\t\t\t\tCrew81::Clock local(Crew81::melee_search);"),
        ("j < personnel + crew; ++j) {", "j < personnel + crew; ++j) {\n\t\t\t\t\t\t++Crew81::calls[Crew81::melee_tests];"),
        ("!clear_line(space,head,aim)) continue;\n\t\t\t\t\t\tnearest = d;",
         "!(++Crew81::calls[Crew81::melee_rays], clear_line(space,head,aim))) continue;\n\t\t\t\t\t\tnearest = d;"),
        ("const Vector3 p = state[2*best - fixed];",
         "++Crew81::calls[Crew81::melee_matched];\n\t\t\t\t\t\tconst Vector3 p = state[2*best - fixed];"),
    ])
    inject(src / "swarm_flight_attack.h", [
        ("if (t.type == ROLE_ROBOT || t.type == ROLE_CREW) {", """if (t.type == ROLE_ROBOT || t.type == ROLE_CREW) {
                if (t.type == ROLE_CREW) ++Crew81::calls[Crew81::air_crew_tests];"""),
        ("t.type == ROLE_SITE || t.type == ROLE_POST) {", """t.type == ROLE_SITE || t.type == ROLE_POST) {
                if (t.type == ROLE_POST) ++Crew81::calls[Crew81::air_post_tests];"""),
    ])


def compiler(project):
    return ["clang++", "-std=c++17", "-fvisibility=hidden", "-fno-exceptions", "-ffp-contract=off",
            "-O3", "-mmacosx-version-min=12.0", "-DMACOS_ENABLED", "-DUNIX_ENABLED", "-DTHREADS_ENABLED",
            "-DNDEBUG", "-DGDEXTENSION", "-I" + str(CPP / "include"), "-I" + str(CPP / "gen/include"),
            "-I" + str(CPP / "gdextension"), "-I" + str(project / "native/src"),
            *sorted(str(path) for path in (project / "native/src").glob("*.cpp"))]


def compile_release(project):
    """Reuse the local universal archive read-only. Write only to the fixture."""
    patch(project)
    native = project / "native"
    lib = native / "bin/libaster.template_release.dylib"
    if lib.resolve() != lib or not LIB.is_file():
        raise ValueError("A local godot-cpp Release archive is required")
    # Keep the shipping debug library used by the importer. The sole extra
    # binding is dynamically called only by the Release benchmark.
    command = compiler(project) + ["-dynamiclib", "-arch", "x86_64", "-arch", "arm64",
               "-Wl,-S", "-Wl,-x", "-Wl,-dead_strip", "-Wl,-install_name,@rpath/" + lib.name,
               str(LIB), "-o", str(lib)]
    subprocess.run(command, cwd=native, check=True)
    subprocess.run(["codesign", "--force", "--sign", "-", lib], check=True)
    # This macOS lipo parses a second architecture as another input file.
    for arch in ("arm64", "x86_64"):
        subprocess.run(["lipo", lib, "-verify_arch", arch], check=True)
