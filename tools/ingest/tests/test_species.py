import pytest

from ingest import species


@pytest.mark.parametrize("name,kind", [
    ("Pinus radiata :: Monterey Pine", "pine"),
    ("Hesperocyparis macrocarpa :: Monterey Cypress", "cypress"),
    ("Cupressus macrocarpa", "cypress"),
    ("Eucalyptus globulus :: Blue Gum", "eucalyptus"),
    ("Corymbia ficifolia :: Red Flowering Gum", "eucalyptus"),
    ("Quercus agrifolia :: Coast Live Oak", "oak"),
    ("Platanus x hispanica :: Sycamore: London Plane", "street"),
    ("Phoenix canariensis", "street"),
    ("Sequoia sempervirens :: Coast Redwood", "pine"),
    ("Planting site (plant) :: Planting Site (plant)", None),
    ("Tree(s) ::", None),
    ("Stump", None), ("Stump :: Stump", None), ("Paved Over", None), ("Paved over :: ", None),
    ("Empty Site", None), ("Vacant Site :: Vacant", None),
    ("", None), (None, None),
])
def test_kind_of_species(name, kind):
    assert species.kind_of_species(name) == kind


@pytest.mark.parametrize("stand,kind", [
    ("Hesperocyparis macrocarpa Ruderal Provisional Semi-Natural Association", "cypress"),
    ("Eucalyptus (globulus, camaldulensis) Provisional Semi-Natural Assocation", "eucalyptus"),
    ("Pinus radiata Plantation Provisional Semi-Natural Association", "pine"),
    ("Quercus agrifolia Alliance", "oak"),
    ("Non-native Forest", None), ("Forest Fragment", None), ("Developed", None), (None, None),
])
def test_kind_of_stand(stand, kind):
    assert species.kind_of_stand(stand) == kind


def test_shape_kind_reads_measured_form():
    assert species.shape_kind(30.0, 10.0) == "eucalyptus"   # tall and narrow
    assert species.shape_kind(18.0, 17.0) == "cypress"      # broad, spreading
    assert species.shape_kind(22.0, 12.0) == "pine"
    assert species.shape_kind(7.0, 6.0) == "street"
