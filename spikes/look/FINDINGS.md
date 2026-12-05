# Look spike: stylized-realistic recipe in Compatibility (desktop + web)

Test project: `spikes/look/` (own `project.godot`, gl_compatibility). Run: `godot --path spikes/look -- cam=near|mid|far outline=none|hull|post|both grade=none|env|post bands=0..8 ostr=0..1 owidth=px soft=0..0.5 fogd=0.0007 sat=1.12 con=1.04 orbit=0 hud=0`
(same keys as `?query` on the web build). Keys: 1/2/3 camera, O outline, G grade, F fog, B bands, Space orbit.

## Verdict
Everything below works on desktop (Metal GL 4.1) and in Chrome WebGL2 (no-threads template) with no shader warnings in the console and
visually identical output (`desktop_mid_both.jpg` vs `web_chrome_mid_both.jpg`, `desktop_far_both.jpg` vs `web_chrome_far_both_hud_fps.jpg`, `desktop_near_both.jpg` vs `web_chrome_near_both.jpg`; compared by eye, not pixel-diffed).
Not verified: Safari (a `screencapture` only caught other windows; no Safari result is claimed), mobile GPUs, Firefox.

## Recommended recipe (defaults in the shaders)
1. Light: `toon.gdshader`, `band_count 5`, `band_softness 0.3`, `shadow_tint (0.58,0.60,0.76)`, `rim_strength 0.12`. 0 = smooth lambert, 2..8 banded. Sun energy 0.7 (light_color 1,0.95,0.85, pitch -55), Environment ambient color (0.62,0.68,0.85) energy 0.28. Materials multiply `albedo * COLOR`, so one shader serves vertex colors, uniform albedo and MultiMesh instance colors (`desktop_*`, trees are MultiMesh).
2. Outline: hull (`outline_hull.gdshader`) as `next_pass` on closed meshes only (buildings, trees, bike, rider): `width_px 1.25`, `outline_strength 0.75`, fade 60 to 450 m. Add the post edges only for terrain ridges and creases: `edge_strength` follows strength, `depth_threshold 0.15`, `line_px 1`, fade 50 to 400 m.
3. Fog: exponential `density 0.0007`, height fog `fog_height 18, fog_height_density 0.004`, `fog_light_color (0.78,0.88,0.95)` equal to the sky horizon color. Works on web.
4. Grade: do it in `post_outline_grade.gdshader` (sat 1.12, contrast 1.04, exposure 1.05, cool shadows/warm highlights 0.5). Environment adjustments (`grade=env`, BCS) are wired but I did not compare them on web; do not rely on the color-correction LUT, untested.
5. Sky: `sky_stylized.gdshader` (banded gradient, flat clouds, sun disc from the first light), static (no TIME), radiance 64. Works on web.
Honest bar check: the recipe is stylized light and color over real-proportion shapes, not yet "pumped": this test content is placeholder (flat boxes, blob trees), so the buildings read as toy blocks. Bands only show on curved surfaces (trees, rider, hills); flat walls get one band (`desktop_bands_and_outline_strength_sheet.jpg`). Outline 2.5 px plus post is cartoony (sheet, bottom right); stay at 1 to 1.5 px. Strength 0 and bands 0..6 all hold up (sheet).

## Pitfalls found
- Render order: the post quad copies the screen, so a transparent hull drawn before it is erased (hull + post looked like post alone until fixed). Post quad `render_priority -100`, hull `render_priority 100`: hull is drawn after, ungraded, and `outline_strength` alpha works.
- Hull on open surfaces (terrain, road, sea) draws every back-facing slope as a dark slab. Closed meshes only.
- Never collapse single hull vertices (e.g. `POSITION=(2,2,2,1)` below a min width): triangles stretch across the screen. Zero the growth instead. Also skip growth when `clip.w < 0.5` (behind camera).
- Hull needs smoothed normals on hard-edged boxes: store them in CUSTOM0 (SurfaceTool `set_custom_format`), `use_smooth_normal=true`. Radial normals worked cleanly on buildings.
- `outline_strength` is alpha, so the hull is in the transparent pass (`blend_mix, depth_draw_never`): it sorts with other transparents.
- Compat fog is per vertex: a 4-vertex ocean skirt fogs wrongly (visible seam, `n_far` fix = geometric tessellation). Keep big planes subdivided.
- Compat depth: `hint_depth_texture` is 0..1 window depth; rebuild NDC as `vec3(uv, depth)*2.0-1.0` (Forward+ recipe maps only xy). Verified on desktop and web.
- Vertex/MultiMesh COLOR is treated as linear: convert sRGB-authored colors in the shader (`color_is_srgb`).
- Post quad reads `hint_screen_texture`, so it renders in the transparent pass; transparent objects (incl. the hull) are not in its depth/color and UI is not graded. Depth-only edges miss same-depth creases and add wobbly strokes on terrain crests (raised threshold to 0.15); luminance edges help on building faces.
- Depth precision: near 0.5, far 3500 kept the 0.3 m road lift stable at 500 m+. With near 0.1 expect z-fighting.
- Banding thresholds sit at k/n of N.L: keep flat ground away from a threshold (sun pitch -55 or `band_bias`), else hills show contour moire.
- Shadows: PSSM 2 splits, max distance 300, bias 0.1, normal bias 1.5; no acne on walls. Shadow edges quantize with the bands.
- Light scale: `LIGHT_COLOR/PI` plus ambient 0.28 clips lit pastel walls at energy >= 0.9. Use 0.7.
- MSAA not tested.

## Numbers
- Web release no-threads: `index.wasm` 39.5 MB raw (10.1 MB gzip), `index.pck` 41.8 KB, `index.js` 280 KB.
- Chrome 158 (M-series, 1778x1000 CSS px at DPR 2): 117 to 120 FPS (mid camera, hull + grade, vsync-capped at 120 Hz) and about 83 FPS (12 ms) in the far view with hull + post edges + grade (HUD shot), 300 trees, 40 buildings, 2 shadow cascades, so per-effect cost is not isolated; the far view is the heaviest (full-screen post at 4 depth + 4 color taps). Time from engine start to first frame about 1.4 s locally (`lookStats.ttff`); network time not measured. Desktop FPS not measured.

## Applying in the game
- `toon.gdshader` on every world material (terrain, road, sea, buildings, trees, rider). `outline_hull.gdshader` as `next_pass` on closed meshes only; share two material instances (plain, smooth-normal).
- One `QuadMesh(2x2)` with `post_outline_grade.gdshader` as a child of the Camera3D (`extra_cull_margin` large, shadows off). It renders last; keep UI in a CanvasLayer.
- Environment from `look_environment.tres` (`LookEnv.make()`); sliders drive uniforms: `band_count`, `band_softness`, `outline_strength`, `width_px`, `saturation`, `contrast`, `fog_density`.
- Evidence: shots are in `shots/` (desktop_* from windowed runs at 1280x720, web_chrome_* from Chrome via MCP; `web_chrome_far_both_hud_fps.jpg` shows the on-screen FPS label).
