# Su-25SM3 model viewer

[Русский](README.md)

Open **`studies/su25/project.godot`** in Godot 4.7, let the import finish and press **F5**. Press **L** for English. This standalone scene lets you inspect the artwork. It adds no playable aircraft to the main game.

[Rear view](images/rear.jpg) · [Cockpit](images/cockpit.jpg) · [Panel](images/panel.jpg) · [Seat and side panels](images/seat.jpg)

![Exterior](images/exterior.jpg)

- Use **1** for the exterior, **2** for the cockpit, **3** for the panel and **4** for the seat. The buttons at the top do the same.
- Drag with the left mouse button or use the arrow keys to look around. Scroll or press **+** and **−** to zoom.
- **R** resets the current view. **H** toggles the interface. **L** changes languages. **Esc** closes the viewer.

## Artwork

The exterior and cockpit were modeled from scratch using the project’s references as visual guides. No geometry, textures or materials were imported from the original archive. The proportions are approximate. The illustrated instruments and map are static, with baked DejaVu Sans and DejaVu Sans Mono lettering. There is no flight simulation or instrument interaction.

| File | Triangles | Surfaces |
| --- | ---: | ---: |
| `exterior.glb` | 33,678 | 3 |
| `cabin.glb` | 29,212 | 2 |

Both GLBs contain their textures and can be opened in Blender independently of the game. The parent `.gdignore` excludes the studies from the main game.

## Verification

From this folder, run these commands to check the geometry, cameras, controls and interface. Expect `STUDY_OK`.

```sh
godot --headless --import
godot --headless -s res://check.gd
```
