"""Tailoring and fittings for Aster-Sand. Same Surface UV and materials as arm_kit."""
from mathutils import Vector

from arm_kit import Guard


class Facing(Guard):
    """Fit perimeter bevels and recesses onto the actual curved garment."""
    def __init__(self, shell, origin, normal, tangent):
        super().__init__(shell)
        self.at = Vector(origin)
        self.axis = Vector(normal)
        self.right = Vector(tangent)
        self.up = self.right.cross(self.axis)
        if self.up.z < 0:
            self.up.negate()

    def point(self, x, y, depth):
        ray = (self.at + x*self.right + y*self.up)*.001 + self.axis*.5
        hit = self.surface.ray_cast(ray, -self.axis)[0]
        if hit is None:
            raise ValueError(f'{self.shell.name}: relief misses fabric at {x},{y}')
        return self.bm.verts.new(hit + self.axis*(depth*.001))


def fit_field_kit(parts):
    for shell in tuple(parts['Lowerbody']):
        label = shell.name.split('.')[0]
        sign = 1 if shell.data.vertices[0].co.x > 0 else -1
        if label == 'Toe cap':
            boot = Facing(shell, (sign*218, 151, 0), (0, 0, 1), (sign, 0, 0))
            # Three chevron-shaped rubber flex ribs follow the curved toe box.
            for y in (-10, 2, 14):
                boot.tile([(-33,y-6), (0,y), (32,y-12), (31,y-5), (0,y+7), (-32,y+1)],
                          -2, 3.8, 'strap', .9)
            parts['Lowerbody'].append(boot.finish())
