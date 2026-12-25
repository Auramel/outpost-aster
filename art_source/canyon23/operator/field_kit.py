"""Tailoring and fittings for Aster-Sand. Same Surface UV and materials as arm_kit."""
from math import cos, sin, tau

import bpy
from mathutils import Vector

from arm_kit import Guard

# In the glove drafting plane of Operator/arms.py. The leather, dorsal
# insert and both contrast welts of a finger share its joint chain.
DIGITS = (('Index', -14.55, 445, 43), ('Middle', -4.75, 445, 47),
          ('Ring', 5.15, 446, 42), ('Little', 14.6, 445, 35))


def articulate(bone, side, sign, offset):
    def glove(x, y, t):
        return (sign * (offset + (151.5 + .665*x + .7468*y)/440),
                (13.6 - .7468*x + .665*y)/440, (848-t)/440)
    for i, (name, dx, start, length) in enumerate(DIGITS):
        def axis(f):
            return glove(dx+f*(i-1.6)*1.6, -.6-f*1.25**i-(.33+.13*i)*f*f*19., start+f*length)
        joint = name + side
        bone(joint, 'Hand'+side, axis(0), axis(.405))
        bone('Pip'+joint, joint, axis(.405), axis(.709))
        bone('Tip'+joint, 'Pip'+joint, axis(.709), axis(1))
    base, pip = glove(-12, -3, 421), glove(-20, -11, 439)
    bone('Thumb'+side, 'Hand'+side, base, pip)
    bone('TipThumb'+side, 'Thumb'+side, pip, glove(-22, -18, 458))


def joints(label, center, side):
    if 'Glove | thumb' in label or 'Glove | seam' in label:
        return [('', 'TipThumb'+side), (409/440, 'Thumb'+side), (427/440, 'Hand'+side)]
    if not any(k in label for k in ('Glove | finger', 'Glove | joint', 'Glove | knuckle')):
        return []
    # Inverse drafting transform before adding the shoulder offset. This
    # works independently of Blender's numeric suffixes for mirrored parts.
    across = (abs(center.x)*440 - 151.5)*.665 + (13.6-center.y*440)*.7468
    name, _, start, length = min(DIGITS, key=lambda data: abs(data[1]-across))
    key = name+side
    return [('', 'Tip'+key), ((848-start-.709*length)/440, 'Pip'+key),
            ((848-start-.405*length)/440, key), ((848-start)/440, 'Hand'+side)]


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

    def optic(self, x, z, radius):
        for r, count, lo, hi, material in [(1, 16, 11, 24, 'dark'), (.88, 24, 21, 27, 'bronze'),
                                          (.79, 24, 24, 28, 'rubber'), (.65, 24, 25, 28.8, 'visor')]:
            ring = [(x+radius*r*cos(tau*i/count),z+radius*r*sin(tau*i/count)) for i in range(count)]
            self.tile(ring, lo, hi, material, .55)


def fit_field_kit(parts):
    head = next(mesh for mesh in parts['Helmet'] if mesh.name == 'Cranial shell')
    mount = Facing(head, (0, 0, 1810), (0, 1, 0), (1, 0, 0))
    mount.panel(0, 0, 78, 42, 9, -4, 9, 'rubber')
    mount.panel(0, 1, 75, 37, 7, 6, 17, 'sand', 2)
    mount.optic(-13, 1, 17)
    mount.optic(16, 2, 11)
    for u in (-31,31):
        mount.stud(u, -9, 17)
    parts['Thermal'].append(mount.finish())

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
        elif label == 'Greave':
            shin = Facing(shell, (sign*181, 0, 293), (0, 1, 0), (sign, 0, 0))
            shin.panel(0, 0, 44, 99, 9, -2, 5, 'sand_dark', 1.8, -.05)
            shin.panel(0, 1, 36, 76, 7, 4, 8, 'dark', 1.2, -.05)
            for i in range(-2,3):
                shin.panel(-i*.5, i*13, 30, 9, 2, 7, 12, 'sand_light', 1.2, -.21)
            for i in (-1,1):
                shin.stud(-i*2, i*43, 5)
            parts['Lowerbody'].append(shin.finish())
        elif label == 'Side plate' and sign < 0:
            # One injector pack with five separately installed ceramic ampoule guards.
            for i in range(5):
                pack = Facing(shell, (0, 20, 800), (-1, 0, 0), (0, 1, 0))
                if i == 0:
                    pack.panel(0, 0, 65, 155, 9, -5, 6, 'leather', 2)
                    pack.panel(0, 0, 57, 148, 8, 3, 9, 'rubber')
                    for z in (-68,68):
                        pack.stud(0, z, 9)
                z = 50-i*25
                pack.panel(0, z, 51, 22, 6, 7, 19, 'sand_light', 2)
                pack.panel(-9, z, 21, 14, 3, 17, 22, 'sand_dark')
                pack.panel(13, z, 11, 15, 2, 17, 23, 'bronze')
                parts[f'Medical{i+1}'].append(pack.finish())
