# Mi-35M cockpit

[Русский](README.md)

The sloping left console fills the frame from the upper grille down to the lower trim. The clock, dial, two knobs and eight buttons are decorative. Highlights on the mirrors follow the camera. The mirrors do not show live reflections.

![Left console in the game](slope.jpg)

[Close-up](trim.jpg) · [Previous version](left-console.jpg)

[Left window](left-window.jpg) · [Right door](door.jpg) · [Both consoles](both.jpg) · [Knee map](knee-now.jpg)

## How to look around

Enable **New cockpit finish** in Graphics and restart the game. In the pilot seat, press **left Alt** and look down to the left. **F4** hides the overlay. Scroll to zoom in. Press **left Alt** again to face forward.

With **Flight display and map** enabled, **F6** opens the map and moves the flight readings to the right. **F7** cycles the scale. **F8** shows the knee map. Use `-- --original-panel` to compare with the original for one session without changing your settings.

## Checks

After importing, run `godot --headless -s tests/bezels.gd`. It checks the button mounts, clearances and visibility of the dial markings from five head positions. Add `-- --original-panel` to check that the extra parts stay off.
