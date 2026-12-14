# Su-25SM3 model viewer

[Русский](README.md) · [In-game Mi-35M console comparison](../panel/README.md)

Choose **Inspect Su-25SM3** from the [main menu](images/menu-en.jpg) or the aircraft list. The model opens on the apron with a view of the horizon. This is a static preview. It has no flight model or interactive instruments. Your aircraft selection stays the same.

![Looking forward from the cockpit](images/frame-en.jpg)

[Canopy from above](images/canopy.jpg) · [Three-quarter view](images/quarter.jpg) · [Window frame](images/window.jpg) · [Upper trim](images/arch.jpg) · [Previous view](images/forward-en.jpg)

[Outside](images/apron.jpg) · [Instruments](images/gauges.jpg) · [Seat](images/seat-now.jpg)

## Earlier comparisons

The cockpit and panel pairs compare 35bd93d on the left with the previous standalone viewer on the right. Both were captured at 1280×720 with the default views for **2** and **3** in each version. A lower viewpoint and a new brow hide the shelf above the instruments. A second decorative screen sits above the central dials. The new mesh in center.glb shares the cabin material. At that stage, cabin.glb and exterior.glb were unchanged.

[4∶3 instrument view](images/narrow.jpg) · [Ultrawide cockpit](images/wide.jpg)

The exterior and seat comparisons show the earlier rebuild from a18062a.

![Exterior comparison](images/exterior-compare.jpg)

[Side comparison](images/profile-compare.jpg) · [Rear comparison](images/rear-compare.jpg) · [New exterior](images/exterior.jpg) · [New rear view](images/rear.jpg)

![Cockpit comparison](images/cockpit-compare.jpg)

[Panel comparison](images/panel-compare.jpg) · [Seat comparison](images/seat-compare.jpg) · [New cockpit](images/cockpit.jpg) · [Instrument detail](images/panel.jpg) · [Seat and side panels](images/seat.jpg)

## Controls

- Press **1** for exterior, **2** for cockpit, **3** for instruments, **4** for the seat or **5** for the canopy from above. The buttons at the top select the same views.
- Drag with the left mouse button or use the arrow keys to look around. Scroll or press **+** and **−** to zoom.
- **R** resets the current view. **H** toggles the interface. **Esc** returns to the main menu, even during loading. The viewer follows the game language.

## Artwork

The rebuilt exterior includes the fuselage, wings, tail, landing gear and canopy. Through the canopy you can see the same cockpit as in the interior views, including three-dimensional gauges, side consoles, seat cushions and harness. The shape, instruments and livery are approximate. The number 37 is fictional.

The meshes and textures are original to this study. Drawings and photographs guided the proportions. No meshes or textures from other games were used. Lettering was baked with DejaVu Sans Condensed and DejaVu Sans Mono. The sky and apron textures were generated procedurally.

| File | Triangles | Surfaces |
| --- | ---: | ---: |
| `exterior.glb` | 61,333 | 4 |
| `cabin.glb` | 72,835 | 2 |
| `center.glb` | 1,778 | 1 |

The [models](../../showroom/) share a common origin. The center panel uses the cockpit material. Godot loads the model on demand and redraws it when the view or window changes. Screenshots in the studies folder stay out of the Windows build.

## Verification

Run these commands in the game root with a fresh profile. The test checks the geometry, cameras, controls, both languages, early cancellation and starting a flight after returning. Expect `SHOWROOM_OK`.

```sh
godot --headless --import
godot --headless -s res://tests/showroom.gd
```

### Earlier software rendering benchmark (35bd93d)

Median frame time on Linux with Godot 4.7.2, OpenGL, four llvmpipe threads and a 1280×720 window. Each view ran with the interface visible for seven warm-up frames and 36 measured intervals. The benchmark forced continuous redraw and disabled VSync.

| View | Before, ms | After, ms |
| --- | ---: | ---: |
| Exterior | 490.8 | 235.2 |
| Cockpit | 1,015.4 | 431.7 |
| Instruments | 1,424.9 | 430.5 |
| Seat | 1,244.4 | 484.0 |

Software rendering now unpacks textures once at startup. With the new artwork and this change, texture memory rose from 50 to 248 MiB and peak process memory from 361 to 623 MiB. Redrawing stops when the viewer is idle. Hardware rendering keeps compressed textures. GPU performance was untested.
