# 1980s box truck

[Русский](README.md)

Open **this folder’s** `project.godot` in Godot 4.7, let it finish importing and press **F5**. Press **L** for English. This standalone viewer compares two original models of the same truck. Neither is active in the game.

- Drag with the left mouse button to orbit. Scroll to zoom. **R** resets the camera.
- **1** shows the near model (8,682 triangles). **2** shows the far model (244). Switch between them without moving the camera to compare the simplified wheels and body. The far model omits the mirrors.
- **3** restores automatic switching, the startup mode. Zoom out to 36 m for the far model and back to 30 m for the near model. Between these distances the current model stays visible to prevent flicker.
- **H** toggles the overlay. **L** toggles Russian and English.

Both models face −Z with the tires at Y = 0. The GLBs include their textures. Import settings preserve the authored geometry and disable automatic generation of additional detail levels.

[Compare both models](images/compare.jpg) from the same angle. You can also click the tabs. Press **Esc** to exit.

## Verification

Run from this folder

```sh
godot --headless --import
godot --headless -s res://check.gd
```

The check covers geometry, the startup scene, controls and model switching. Success prints `STUDY_OK`.

## Frame time

Run with the window visible. The test compares two groups of 32 trucks from a fixed camera, with shadows off and 75 measured frames per group. On llvmpipe in Godot 4.7.2 the detailed group took 152.56 ms per frame at the median and the simplified group took 20.73 ms. Both used 65 draw calls. These figures describe this software-rendered scene only.

```sh
godot --resolution 960x540 --disable-vsync -s res://benchmark.gd
```
