"""Aster-Sand add-on armour. Dimensions in the source suit's millimetres.
The ceramic leaves follow the rib cage. The central locks and service pack
sit on the metal backplane, clear of the shoulder and collar joints.
"""
from math import cos, sin, tau

import bpy
import bmesh


def breast(x, z):
    return 156.5 - .00217*x*x - .00172*max(0, z-1410)**2 - .00055*max(0, 1410-z)**2


def scapula(x, z):
    return -(156 - .0023*x*x - .0014*(z-1433)**2 + 35 - .0018*(x-49)**2)


def fit_torso(parts, physique):
    lamp = bpy.data.materials.new('Recessed telemetry')
    lamp.use_nodes = True
    bs = lamp.node_tree.nodes.get('Principled BSDF')
    bs.inputs['Base Color'].default_value = (.085, .34, .41, 1)
    bs.inputs['Emission Color'].default_value = (.22, .82, 1., 1.)
    bs.inputs['Emission Strength'].default_value = 1.65

    def leaf(rows, finish, reach, depth, bevel=1.5):
        # Each station sets both edges and optionally the crown of the plate.
        # Sweep from the sternum outwards, including the shared return flange.
        verts, faces = [], []
        for x, bottom, top, *rise in rows:
            for z, inset in ((bottom, 0), (top, 0), (top, depth), (bottom, depth)):
                dy = reach - inset + (rise[0] if rise else 0)
                verts.append((side*x*.001, (profile(x,z) + sign*dy)*.001, z*.001))
            n = len(verts)-4
            if n:
                for i in range(4):
                    j = (i+1) % 4
                    faces.append((n-4+i, n-4+j, n+j, n+i))
        faces.extend([(3,2,1,0), (n,n+1,n+2,n+3)])
        bm = bmesh.new()
        points = [bm.verts.new(v) for v in verts]
        for face in faces:
            bm.faces.new([points[i] for i in face])
        bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
        bm.normal_update()
        if bevel:
            edges = [e for e in bm.edges if e.calc_face_angle() > .53]
            bmesh.ops.bevel(bm, geom=edges, offset=bevel*.001, segments=2,
                            affect='EDGES', clamp_overlap=True)
        bm.normal_update()
        uv = bm.loops.layers.uv.new('Surface')
        for face in bm.faces:
            axis = max(range(3), key=lambda k: abs(face.normal[k]))
            u,v = [(1,2), (0,2), (0,1)][axis]
            for loop in face.loops:
                p = loop.vert.co
                loop[uv].uv = p[u]/.32, p[v]/.32
        mesh = bpy.data.meshes.new('Aster insert')
        bm.to_mesh(mesh)
        bm.free()
        mesh.materials.append(bpy.data.materials[finish])
        panel = bpy.data.objects.new('Aster insert', mesh)
        bpy.context.collection.objects.link(panel)
        panel.vertex_groups.new(name='Spine').add(list(range(len(mesh.vertices))), 1., 'REPLACE')
        physique(panel, 'Cuirass', side)
        parts[group].append(panel)

    def lock(x, z, reach, r=5):
        # Dark captured socket, sanded hex head.
        for scale, off, finish in [(1., 0, 'rubber'), (.60, 1.2, 'steel')]:
            span = r*scale
            leaf([(x+span*cos(t), z-span*sin(t), z+span*sin(t))
                  for t in (tau*5/12, tau*3/12, tau/12)], finish, reach+off, 2.5, .42)

    # Seat each buckle on the actual curved side plate. Width and depth
    # change independently at each level of the rib cage.
    from arm_kit import Guard
    for shell in tuple(parts['Rank2']):
        clip = Guard(shell)
        clip.face = 1
        bounds = [v.co for v in shell.data.vertices]
        x = (min(abs(v.x) for v in bounds) + max(abs(v.x) for v in bounds)) * 500
        z = (min(v.z for v in bounds) + max(v.z for v in bounds)) * 500
        clip.panel(x,z,16,29,4,-3,4,'rubber',1)
        clip.panel(x,z,11,15,2,2,7,'steel',.8)
        parts['Rank2'].append(clip.finish())

    for side in (-1, 1):
        sign, group = 1, 'Rank1'
        for i, (z, w, base) in enumerate([(1131,136,149), (1191,122,151), (1257,129,154)]):
            def profile(x, h):
                return base - .00212*x*x - .026*(z+65-h)

            # Recessed tension strip with a ceramic scuff guard on each scale.
            leaf([(5,z+14,z+43), (16,z+9,z+46), (w-34,z+6,z+35),
                  (w-14,z+17,z+31)], 'rubber', 19, 9)
            leaf([(10,z+18,z+39), (19,z+14,z+41), (w-41,z+11,z+31),
                  (w-22,z+20,z+27)], 'sand', 22, 6, 1.15)
            lock(20, z+26, 23, 4)
        group = 'Rank5'
        # Three staggered strike faces on each side, separated by the
        # flexible backing. Keep the two original quick-release latches free.
        profile = breast
        leaf([(8,1347,1413), (35,1338,1404), (83,1331,1413),
              (114,1331,1429), (145,1364,1441), (156,1384,1421)], 'rubber', 10, 12)
        leaf([(12,1354,1405), (37,1342,1396,3), (80,1336,1405,3),
              (112,1338,1420), (147,1373,1434), (151,1388,1411)], 'sand_dark', 16, 11)
        leaf([(18,1364,1394), (40,1352,1386), (83,1347,1395),
              (108,1346,1409), (126,1366,1416)], 'sand', 21, 8)
        leaf([(5,1444,1487), (29,1398,1510), (64,1398,1521),
              (117,1414,1513), (144,1425,1466)], 'rubber', 13, 16)
        leaf([(9,1441,1477), (32,1405,1495,4), (63,1404,1503,6),
              (106,1416,1499,4), (134,1433,1481), (143,1449,1462)], 'sand_light', 22, 15, 2.6)
        # Oblique gasket under the collar, slotted latch and lower vent.
        leaf([(9,1490,1527), (33,1499,1537), (74,1508,1546),
              (112,1505,1532), (123,1502,1516)], 'sand', 18, 19, 2.2)
        leaf([(32,1434,1458), (45,1420,1460), (83,1427,1463),
              (118,1442,1468), (124,1455,1466)], 'rubber', 29, 11)
        for j in range(4):
            x = 43+16*j
            z = 1431+j*3
            leaf([(x,z,z+7), (x+9,z,z+24-j), (x+17,z+16-j,z+24-j)], 'steel', 31, 5, .9)
        lock(24,1512,19)
        lock(93,1365,22)
        lock(117,1476,26,4)
        # A continuous protective rail behind the two transverse clasps.
        sign, profile = -1, scapula
        leaf([(14,1354,1518), (37,1342,1532), (76,1354,1523),
              (116,1379,1507), (134,1401,1474)], 'rubber', 10, 42, 3)
        leaf([(21,1360,1408), (38,1349,1418), (77,1362,1431,4),
              (119,1386,1449), (129,1405,1443)], 'sand_dark', 20, 15, 2.5)
        leaf([(22,1415,1467), (59,1430,1494,6), (94,1444,1498,3),
              (128,1456,1480)], 'sand', 22, 18, 2.5)
        leaf([(18,1475,1515), (40,1488,1529,3), (79,1500,1520,4),
              (111,1488,1506), (123,1479,1490)], 'sand_light', 24, 21, 2)
        # The louvres face down beneath a raised shoulder-blade lip.
        leaf([(31,1387,1448), (48,1375,1460), (83,1395,1476),
              (101,1410,1466), (104,1427,1450)], 'rubber', 36, 31, 2.1)
        for i in range(4):
            z = 1387+16*i
            leaf([(38,z+2,z+10), (49,z,z+8), (75,z+12,z+21),
                  (93,z+25,z+32)], 'steel', 40, 8, 1.1)
        lock(34,1504,28)
        lock(81,1509,29,4)
        lock(64,1369,24,4)
        # A low rear gorget bridges the shoulder yoke without blocking yaw.
        def profile(x, z):
            return -107 + .006*x*x + .18*(z-1550)

        leaf([(0,1536,1606), (46,1530,1600), (76,1536,1592),
              (95,1540,1572)], 'rubber', 9, 18, 2.)
        leaf([(4,1544,1598), (43,1540,1593), (68,1543,1586),
              (92,1548,1567)], 'sand_dark', 16, 16, 2.)
        leaf([(8,1574,1584), (37,1571,1580), (66,1565,1570)], 'rubber', 19, 6, 1.)
        lock(48,1555,17,5)
        profile = scapula
        # Tapered rails anchor the spine module to the lower socket.
        leaf([(9,1324,1430), (17,1317,1428), (28,1339,1413)], 'steel', 30, 46, 2.2)
        leaf([(13,1440,1543), (24,1440,1541), (32,1469,1536)], 'sand_dark', 38, 51, 2.4)

    # Recessed telemetry on the rear service cassette and a flush front clasp.
    side = 1
    def profile(x, z):
        return -189 + .0007*(z-1443)**2

    leaf([(-21,1350,1527), (-14,1339,1539), (14,1339,1539), (21,1350,1527)], 'rubber', 41, 58, 2.4)
    for z in range(1361,1423,13):
        leaf([(-16,z+4,z+11), (0,z,z+7), (16,z+4,z+11)], 'steel', 46, 10, 1.2)
    leaf([(-31,1450,1486), (-16,1431,1503), (16,1431,1503), (31,1450,1486)], 'sand_light', 49, 18, 2.8)
    leaf([(-23,1454,1480), (-13,1440,1494), (13,1440,1494), (23,1454,1480)], 'rubber', 52, 9)
    for z in (1452,1465,1478):
        leaf([(-13,z,z+6), (13,z,z+6)], lamp.name, 53, 3, 1)
    sign, profile = 1, breast
    leaf([(-24,1418,1469), (-13,1395,1484), (13,1395,1484), (24,1418,1469)], 'rubber', 29, 22, 2)
    leaf([(-18,1421,1466), (-10,1404,1478), (10,1404,1478), (18,1421,1466)], 'steel', 34, 9)
    leaf([(-14,1445,1467), (14,1445,1467)], 'rubber', 36, 6)
    leaf([(-10,1453,1460), (10,1453,1460)], lamp.name, 37, 3, 1)
    lock(0,1423,35,8)
