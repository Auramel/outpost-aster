"""Adapt the paired R5 meshes for a through route under the gate deck."""
from math import copysign, hypot

from canyon_mesh_edits import replace_components
from canyon_segments import Transform

# Keep the wall faces at 3.25 and the crown at 9.633. Make room for a
# 5.79 m shell between the existing rails and under the inspection deck.
WIDEN = 1.48


class Soffit:
    @staticmethod
    def point(x, y, z):
        return x, y + max(0, 15.75-z) * max(0, 9.37-y) * .087, z

    @staticmethod
    def normal(x, y, z):
        if y >= 0:
            return x, y, z
        z += .40*y
        d = hypot(x, y, z)
        return x/d, y/d, z/d


class Court:
    @staticmethod
    def point(x, y, z):
        if abs(abs(x)-1.664) < .01 and z > 0:
            x += copysign(WIDEN, x)
        return x, y, z

    @staticmethod
    def normal(x, y, z):
        return x, y, z


class Stair:
    @staticmethod
    def point(x, y, z):
        # The two rails across the landing share vertices with both
        # flights. Keep the centre and the far end of the east rail.
        a = abs(x)
        if a < 1.79:
            a *= 3.2/1.79
        elif a < 3.63:
            a = 3.2 + (a-1.79) * (1.04/1.84)
        elif a < 5.2:
            a = 4.24 + (a-3.63) * (.96/1.57)
        return copysign(a, x), y, z

    normal = staticmethod(Court.normal)


class Return:
    @staticmethod
    def point(x, y, z):
        # Narrow the adjacent return only along the west stair. Retain
        # the outer parapet and the attachment to the upper gallery.
        if x > -4.27:
            x -= .61 * min(1., (x+4.27)/.54)
        return x, y, z

    normal = staticmethod(Court.normal)


def gate_frame(p):
    # Recess liners, jambs and crossbeams on each side of the buffer
    # belong to their gate. Keep the sill, forecourt and main abutments.
    if p.low[2] > 11.57 and .08 < p.high[1] < 4.34 and p.low[0] < 3.02 and p.high[0] > -3.02:
        return "InnerGateFrame" if p.center[2] < 13.8 else "OuterGateFrame"


def gate_piece(p):
    if gate_frame(p):
        return None
    if 4.6 < p.low[1] < 4.8 and p.low[2] < 7.5 and p.high[2] > 15.6:
        return Soffit
    if p.high[2] < 11.63 and p.low[2] > -1.2:
        if p.low[0] > -1.78 and p.high[0] < 1.78:
            if p.low[0] * p.high[0] > 0:
                return shift(p)
            return Transform((1 + WIDEN/1.664, 1, 1), (0, 0, 0))
        if abs(abs(p.center[0])-2.48) < .02 and p.low[1] < 0 and p.high[1] > 6.9:
            low = list(p.low)
            high = list(p.high)
            if p.center[0] < 0:
                high[0] -= WIDEN
            else:
                low[0] += WIDEN
            return Transform.from_bounds(p.low, p.high, low, high)
    return True


def shift(p):
    return Transform((1, 1, 1), (copysign(WIDEN, p.center[0]), 0, 0))


def widen_gate(assets):
    for key in ("static", "collision"):
        source = assets[key]
        if "InnerGateFrame" in source.nodes:
            raise ValueError("Gallery already widened")
        for frame in ("InnerGateFrame", "OuterGateFrame"):
            source.add_primitives(frame, replace_components(source, "GateApproach",
                                  lambda p: True if gate_frame(p) == frame else None))
        source.set_primitives("GateApproach", replace_components(source, "GateApproach", gate_piece))
        source.set_primitives("R2Guard_GateRails", replace_components(source, "R2Guard_GateRails",
                              lambda p: shift(p) if abs(p.center[0]) < 1.8 else True))
        source.set_primitives("CentralCourt", replace_components(source, "CentralCourt", lambda p: Court))
        if key == "static":
            source.set_primitives("CourtMarkings", replace_components(source, "CourtMarkings",
                lambda p: shift(p) if 2.4 < abs(p.center[0]) < 2.7 and p.high[2] > 0 else True))

    for key in ("r5", "r5_collision"):
        source = assets[key]
        if key == "r5":
            source.set_primitives("R2Guard_FlightRails", replace_components(source, "R2Guard_FlightRails",
                lambda p: Stair if p.low[2] > 2 and p.high[2] < 6.7 and abs(p.center[0]) < 5.2 else True))
        stairs = ("GateTwinStairs", "StairServicePlinths")
        walk = ("R5WestPass", "R5WestGuard", "R5WestWayfinding") if key == "r5" else ("R5WestPass",)
        for name in stairs + walk:
            node = name
            if key == "r5_collision":
                node += "Collision_Shape01" if name == "GateTwinStairs" else "_Shape01"
            transform = Stair if name in stairs else Return
            source.set_primitives(node, replace_components(source, node, lambda p: transform))
