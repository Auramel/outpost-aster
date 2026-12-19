"""Linear RGB desert coatings, shared by the optic, stock, rangefinder and all ranks."""
from desert import SAND, DUNE, SHELL, STEEL, IRON

COATS = {
    'Parker': DUNE,
    'Tempest': SAND,
    'Desert ceramic': SAND,
    'Sand ceramic': SAND,
    'Machined': STEEL,
    'Midnight': IRON,
    'Vulcan': (.013, .011, .009, .45, .40),
    'Brown metal': (.89, .245, .058, .40, .37),
    'Pale Bronze': (.93, .292, .064, .35, .39),
    'Bronze black': (.074, .055, .044, .7, .40),
    'Fabric': (*SHELL[:3], .18, .52),
    'Cloth': (*IRON[:3], .16, .55),
    'Carbon fiber': (.041, .037, .033, .34, .43),
    'Silkprint': (.89, .376, .052, .08, .55),
    'Gold paint': (.84, .178, .027, .28, .418),
}


def apply(mats):
    for name in mats:
        if name in COATS:
            mats[name] = [*COATS[name], mats[name][-1]]
