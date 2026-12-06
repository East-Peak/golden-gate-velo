"""Which tree model a tree gets. Kinds are the game's tree models: cypress (Monterey cypress), pine
(Monterey pine), eucalyptus (blue gum), oak (coast live oak), street (a generic broadleaf street tree).

Species come from data in this order: a San Francisco street tree or an OSM tree within a few
meters, then the fine-scale vegetation map stand the tree stands in. Where no source names a species,
the kind is inferred from the lidar's measured shape (`shape_kind`) and the tree's source says so."""
from __future__ import annotations

KINDS = ["cypress", "pine", "eucalyptus", "oak", "street"]

# genus (or the leading word of a stand name) -> kind. Anything else that is a tree is a broadleaf "street".
GENUS_KIND = {
    "hesperocyparis": "cypress", "cupressus": "cypress", "callitropsis": "cypress",
    "pinus": "pine", "sequoia": "pine", "araucaria": "pine", "cedrus": "pine", "picea": "pine",
    "eucalyptus": "eucalyptus", "corymbia": "eucalyptus",
    "quercus": "oak",
}
# fine-scale vegetation map classes that name a tree species; other forest classes ("Non-native
# Forest", "Forest Fragment") name none
STAND_KIND = {
    "Hesperocyparis macrocarpa": "cypress", "Pinus radiata": "pine", "Eucalyptus": "eucalyptus",
    "Quercus agrifolia": "oak", "Sequoia sempervirens": "pine", "Salix lasiolepis": "street",
}


def kind_of_species(name: str | None) -> str | None:
    """Kind for a scientific name ('Pinus radiata', 'Eucalyptus globulus :: Blue Gum'); None if it is
    not a tree name (empty, 'Planting site', 'Tree(s)', unknown)."""
    if not name:
        return None
    sci = name.split("::")[0].strip()
    low = sci.lower()
    if not low or low.startswith(("planting site", "tree(s)", "tree ", "potential site", "stump", "paved over", "empty", "vacant")) or low in ("tree", "-"):
        return None
    if " x " in low and low.split()[0] not in GENUS_KIND:
        return "street"
    return GENUS_KIND.get(low.split()[0], "street")


def kind_of_stand(map_class: str | None) -> str | None:
    if not map_class:
        return None
    for prefix, kind in STAND_KIND.items():
        if map_class.startswith(prefix):
            return kind
    return None


def shape_kind(height_m: float, crown_m: float) -> str:
    """The one allowed inference: a kind from measured height and crown width alone. Tall and narrow
    reads as blue gum, broad and spreading as Monterey cypress, small as a broadleaf, the rest as pine."""
    ratio = crown_m / max(height_m, 0.1)
    if height_m < 10.0:
        return "street"
    if height_m >= 24.0 and ratio < 0.45:
        return "eucalyptus"
    if ratio >= 0.75:
        return "cypress"
    return "pine"
