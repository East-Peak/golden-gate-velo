from PIL import Image

import facade_sheets


def test_side_by_side_scales_every_image_to_one_height_and_lays_them_left_to_right():
    a = Image.new("RGB", (400, 300), (255, 0, 0))
    b = Image.new("RGB", (100, 100), (0, 0, 255))
    sheet = facade_sheets.side_by_side([a, b], ["photo", "game"], height=150)
    assert sheet.height == 150 + facade_sheets.LABEL_H
    assert sheet.width == 200 + 150
    assert sheet.getpixel((100, 100)) == (255, 0, 0)
    assert sheet.getpixel((275, 100)) == (0, 0, 255)


def test_numbers_md_reports_data_against_inferred(tmp_path):
    n = {"block": "Test block", "focus": 4, "buildings": 9, "focus_year_data": 3, "focus_stories_data": 1,
         "focus_near_tris": 800, "focus_far_tris": 160, "near_tris": 2000, "far_tris": 400, "meshes": 2,
         "draw_calls": {"oblique": {"after": 40, "before": 38}}, "build_ms": 12, "focus_detail": []}
    (tmp_path / "x_numbers.json").write_text(__import__("json").dumps(n))
    md = facade_sheets.numbers_md(tmp_path, ["x"])
    assert "year built from data: 3, inferred: 1" in md
    assert "stories from data: 1, inferred from height: 3" in md
    assert "near 200, far 40" in md
