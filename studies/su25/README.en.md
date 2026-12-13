# Su-25SM3 model viewer

[Русский](README.md) · [In-game Mi-35M console comparison](../panel/README.md)

Open **`studies/su25/project.godot`** in Godot 4.7, wait for import, then press **F5**. Press **L** for English. This standalone art study has no flight simulation or interactive instruments.

## Before and after

The previous model from `a18062a` is on the left and the new model on the right. Each pair uses the same field of view and resolution. Exterior shots use the same camera in world space. Interior shots use the same camera relative to the cockpit to account for the new parking angle.

![Exterior comparison](images/exterior-compare.jpg)

[Side comparison](images/profile-compare.jpg) · [Rear comparison](images/rear-compare.jpg) · [New exterior](images/exterior.jpg) · [New rear view](images/rear.jpg)

![Cockpit comparison](images/cockpit-compare.jpg)

[Panel comparison](images/panel-compare.jpg) · [Seat comparison](images/seat-compare.jpg) · [New cockpit](images/cockpit.jpg) · [Instrument detail](images/panel.jpg) · [Seat and side panels](images/seat.jpg)

## Controls

- Press **1** for exterior, **2** for cockpit, **3** for instruments or **4** for seat. The buttons at the top select the same views.
- Drag with the left mouse button or use the arrow keys to look around. Scroll or press **+** and **−** to zoom.
- **R** resets the current view. **H** toggles the interface. **L** changes languages. **Esc** closes the viewer.

## Artwork

The rebuilt exterior includes the fuselage, wings, tail, landing gear and canopy. Through the canopy you can see the same cockpit as in the interior views, including three-dimensional gauges, side consoles, seat cushions and harness. The shape, instruments and livery are approximate. The number 37 is fictional.

The meshes and textures are original to this study. Drawings and photographs guided the proportions. No meshes or textures from other games were used. Lettering was baked with DejaVu Sans Condensed and DejaVu Sans Mono. The sky and apron textures were generated procedurally.

| File | Triangles | Surfaces |
| --- | ---: | ---: |
| `exterior.glb` | 61,333 | 4 |
| `cabin.glb` | 72,835 | 2 |

Both GLBs include their textures and share a common origin for editing in Blender. The parent `Aircraft` node supplies the parking angle. Godot excludes `studies` from the main game import and export. The viewer also excludes the review images from import.

## Verification

Run the following in this folder. The checks cover both models, wheel contact, cameras, controls and both interface languages. Expect `STUDY_OK`.

```sh
godot --headless --import
godot --headless -s res://check.gd
```

### Software rendering benchmark

Median frame time on Linux with Godot 4.7.2, OpenGL, four llvmpipe threads and a 1280×720 window. Each view ran with the interface visible for seven warm-up frames and 36 measured intervals. The benchmark forced continuous redraw and disabled VSync.

| View | Before, ms | After, ms |
| --- | ---: | ---: |
| Exterior | 490.8 | 235.2 |
| Cockpit | 1,015.4 | 431.7 |
| Instruments | 1,424.9 | 430.5 |
| Seat | 1,244.4 | 484.0 |

Software rendering now unpacks textures once at startup. With the new artwork and this change, texture memory rose from 50 to 248 MiB and peak process memory from 361 to 623 MiB. Redrawing stops when the viewer is idle. Hardware rendering keeps compressed textures. GPU performance was untested.
