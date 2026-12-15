# Mi-35M cockpit simulator

[Русский](README.md) · [Design archive](docs/reviews/README.md)

Download the [Windows build](https://github.com/ya-ebu-sobak/Mi-24/releases/tag/windows) or open `project.godot` in Godot 4.7 and press **F5**.

## Menu navigation

Switch languages next to the title. The backdrop is a still from a flight over the river, so the game can stop drawing frames while the menu is idle.

Use **Tab** and **Shift+Tab** to move between controls. **Enter** selects an item and **Esc** goes back. If a deletion is pending, **Esc** cancels it first. Closing the map or journal returns you to the [same save](docs/menus/slot-en.jpg). Scroll the journal with **Page Up** and **Page Down**, or jump to the top or bottom with **Home** and **End**.

In the [main menu](docs/menus/valley-en.jpg) and its submenus, use the D-pad to move, **A** to select and **B** to go back. Existing gamepad bindings take precedence. In the **F1** menu, **Esc** closes the map or journal first and returns focus to the button that opened it.

The [campaign list](docs/menus/slot-en.jpg) shows creation times in UTC, newest campaigns first. Manual copies keep their names. Hover over a save to see its filename. If a file is in use during deletion, close it and try again.

To join a co-op game, enter the host address and a port from **1** to **65535**. The game [highlights an invalid entry](docs/menus/port-en.jpg) and waits for a correction.

The Windows build includes the height grid and campaign map background. When running from source, the game generates both as needed. To prepare them in advance, run `godot --headless -s res://tools/bake_heights.gd` after import.

## Air arena

Choose [Air arena](docs/arena/helicopter-en.jpg) in the main menu. Each team has one to four pilots. Blue includes your seat. Choose an aircraft style for each team, the AI pace, and whether players are invulnerable. All four styles, including the [helicopter](docs/arena/water.jpg), fly the same way.

- **Fly for Blue**. A [pulse](docs/arena/bank-en.jpg) affects nearby rivals. The third hit on the same aircraft earns a point for your team. Pilots rejoin after 2.5 seconds. Your aircraft turns back automatically at the edge of the lake. There are no capture zones, time limits or score limits.
- **Spectate**. Both teams fly under AI control. Press **Tab** to cycle between the [overview](docs/arena/overview-en.jpg) and each pilot. **R** changes the speed from ×1 to ×8. **I** toggles the roster. On a controller use **A**, **X** and **Y**, respectively.
- **Esc** or **B** opens the pause menu. Choose **Leave and see results** to see your [flight statistics](docs/arena/results-en.jpg). Play again or change the settings. The arena leaves campaign time and saves untouched.

The [island ferry](docs/arena/shore.jpg) and road traffic follow the arena clock. They stop while paused.

| Action | Keyboard or mouse | Controller |
| --- | --- | --- |
| Turn and climb or descend | WASD, arrow keys or drag with the left button | Left stick or D-pad |
| Pulse | Space or right button | A |
| Boost | Shift | X |
| Brake | Ctrl | Y |
| Look back | C | RB |
| Hide HUD | H | Back |

### Two players on a local network

Use the same game version on both computers. Each room takes one guest and has no password. Only play on a trusted network.

1. The host chooses teams and rules. Select [Network](docs/arena/host-en.jpg) and **Host a game**. Pick your local network address, then **Host as Blue**. You can check the address and port (default 26724) on the pause screen. Use `127.0.0.1` only for two windows on one computer.
2. The guest selects [Connect](docs/arena/join-en.jpg), enters the host’s address and port, then selects **Join as Amber**. An AI pilot flies as Amber 01 until the guest joins and takes over when they leave. Guests can rejoin. The seat keeps its score, including time flown by the AI.

[Invulnerability](docs/arena/shared-en.jpg) applies to both players, including late arrivals. **Esc** pauses the game for both players when the host presses it. Guests can open their own menu while play continues. When the host ends the flight, both players see the same results.

## Explore the Balkans

Choose **Balkans · 3D view** in the main menu to start above the [Bay of Kotor](docs/balkans/kotor-en.jpg). Press **M** and click a spot on the [map](docs/balkans/atlas-en.jpg). Keys **1–8** take you to eight views, including [Split](docs/balkans/split.jpg) and the [Alps](docs/balkans/alps.jpg).

From the planning screen, choose **Balkans 3D**. Select a town or click a point on the map to [explore the surrounding terrain](docs/balkans/coast-en.jpg). Press **M** or **Esc** to return to your pin and **Esc** again to return to planning. The campaign clock pauses while you explore. Your campaign map and save stay unchanged.

- Press **Ctrl+F** to [search 243 places](docs/balkans/search-en.jpg) in English or Russian. Type part of a name. Use **↑ ↓** to select a result and **PgUp** or **PgDn** to change pages. **Enter** opens the terrain in 3D. **Esc** cancels the search and restores the previous pin. On a controller, choose **Find city** and press left or right on the D-pad to change pages.
- On the [map](docs/balkans/pin-en.jpg), use the arrow keys to move the pin. Hold **Shift** for large steps or **Ctrl** for small ones. **Enter** opens the view, **Home** clears the pin, and **Esc** returns without moving. Press **Tab** to reach the presets and the terrain detail setting.
- Drag with the left mouse button or use the arrows to look around. Move with **WASD** and hold **Shift** to move faster. Adjust height with the wheel or **Q** and **E**.
- Press **Space** to start or pause a flyover. **H** hides the controls. **Esc** closes the map, then returns to the main menu.
- For slower computers, open the map and click **Terrain detail**. Low detail shortens the view distance while keeping text sharp.

The build includes [NOAA terrain](tools/relief/SOURCES.md) and loads it only when you open the viewer. Local distances and heights use a 1∶1 scale. Grid points are roughly 300–460 m apart. Shorelines are approximate, fields and forests are illustrative, and some small islands, lakes and rivers are missing. The camera stops 37.5 km from the grid boundary. This separate landscape has no cities or traffic. Campaigns and saves stay unchanged.

## Inspect the aircraft

In the main menu, select **Inspect Su-25SM3** or **Inspect Su-30**. The Godot project loads the [original models from `assets`](docs/gallery/README.md). Press **V** to compare the original panels with the new trim and paint finish from the same camera position.

- The **Su-25SM3** opens with a [view of the horizon](docs/gallery/su25-horizon.jpg). Press **1** for the [exterior on display stands](docs/gallery/su25-stand.jpg), **2** for the cockpit, **3** for a [panel close-up](docs/gallery/su25.jpg), **4** for the seat and **5** for the canopy.
- On the **Su-30**, press **1–5** for overview, side, top, rear and canopy views. Press **6** for the [front seat](docs/gallery/su30.jpg), **7** for the [front panel](docs/gallery/su30-front.jpg) and **8** for the [rear seat](docs/gallery/su30-rear.jpg).

Drag or use the arrow keys to look around. Scroll to zoom. **H** hides the controls, **R** resets the view and **Esc** returns to the menu. Both aircraft are for inspection only. Opening the viewer preserves your aircraft selection for flight.

On **Windows**, use either or both of the following files from the project. Keep these paths relative to the folder containing `Mi24.exe`. Leave the ZIP intact.

- `assets/su-25/source/Su-25SM3.zip`
- `assets/su-30/source/what.glb`

If a file is missing, the viewer labels the built-in [Su-25SM3](studies/su25/README.en.md) or [Su-30](studies/su30/overview-en.jpg) as a **Study**. The Su-30 study offers exterior views only.

## In-flight maps

Press **M** to open or close the [terrain map](docs/menus/region-en.jpg). The [F1 menu](docs/menus/session-en.jpg) hides it until you resume. You can still see the attitude indicator below the map.

The [planning screen](docs/menus/relief-en.jpg), saved game preview and [F1 campaign map](docs/menus/campaign-en.jpg) show the central part of the same landscape. The **M** map uses the opposite vertical orientation.

## Training flights

Press **T** in planning to show Anna and Boris on the [map and schedule](docs/planning/en.jpg). Choose **Speed up** to run the campaign clock and **Reset** to pause it.

Choose **Watch in 3D** on either pilot’s card. If the plane is parked, you’ll see the next flight. The campaign clock stays paused while you [watch](docs/planning/wind-en.jpg). Cycle through the four views or drag to orbit. Scroll to zoom. Press **Space** to pause, **← / →** to skip 10 seconds, **H** to hide the controls and **Esc** to return to planning. Playback runs at ×1, ×4 or ×12.

With the layer enabled, you can see the planes within 2.6 km during a campaign flight. They follow the campaign clock. Each player can opt in separately. To enable the layer at startup, including as a co-op guest, run `Mi24.exe -- --training-flights`.

### Road trip

Press **T** in planning and choose **Road trip** below the schedule. The [shuttle](docs/countryside/shuttle-en.jpg) starts in view just before a bridge. The playback controls are the same as for training flights.

- Press **M** or choose **Route**. Pick the shuttle, [parcel van](docs/countryside/parcel.jpg) or [service truck](docs/countryside/service.jpg). Choose two of the 27 stops in the lists, or click a start and a finish on the map. Dashed roads are too steep for the selected vehicle.
- Click a road to close it. The [map](docs/countryside/bypass-en.jpg) shows the detour, distance and travel time. Click again to reopen the road. **Add detour** closes the middle section of the current route.
- **Watch in 3D** starts the new trip from zero. **Esc** cancels edits or returns from playback to planning. Closures only affect the preview. Campaign time, supplies and saves stay unchanged.

## Terrain detail

The main map now shares the arena sky. Look out from the [cockpit](docs/valley/approach.jpg) across [sunlit water](docs/valley/channel.jpg) to the [distant ridges](docs/valley/shore.jpg). Fly closer to see the [bridge](docs/valley/bridge.jpg) and the hangar beside the [landing pad](docs/valley/landing.jpg). Clouds and water ripples have separate switches.

**Terrain detail** adds [fields and rocky slopes](docs/planning/fields.jpg) and softens the [waterline](docs/planning/shore.jpg). On the regular map it also adds [house façades](docs/countryside/house.jpg), [evergreens](docs/countryside/pine.jpg) and [road markings](docs/countryside/road.jpg). [Hillside homes](docs/countryside/hill.jpg) place windows and doors according to the slope. Lane markings continue over [bridges](docs/countryside/bridge.jpg) and break at [junctions](docs/countryside/junction.jpg).

Restart the game after changing this setting. Run `Mi24.exe -- --simple-ground` to use the [simpler terrain](docs/planning/plain.jpg) for one session. This mode skips the new building and tree textures.

**Smoke and flames**. On the regular map, [flames](docs/countryside/flame.jpg) fade over 18 seconds. [Smoke](docs/countryside/smoke.jpg) rises, [drifts with the wind](docs/countryside/plume.jpg) and clears within 90 seconds. Low quality keeps the original particles. You can also choose the effect separately in graphics settings. Restart the game to apply the change. Use `Mi24.exe -- --simple-smoke` for the simpler effect for one session.

## Campaign factions

In **New campaign**, [choose Coast or Highlands](docs/planning/factions-en.jpg). Your side stays blue. The choice sets the name and emblem in [planning](docs/planning/sides-en.jpg), on the map and in the journal.

Choose your [starting conditions](docs/planning/profiles-en.jpg). **Even start** sets all three sliders to zero. **Stronger economy** and **More territory** each change a single slider. **Compact territory** gives you more factories and depots on less land. **Large reserves** trades economic strength for a larger reserve. **Difficult start** lowers all three sliders. Adjust any slider to switch to **Custom**.

In co-op, guests see the host’s choice. Older hosts show generic labels. Older saves default to Coast.

## Returning to planning

Returning from a flight adds one entry to the log and pauses the campaign clock. Choose **Save and pause** to write progress to disk. **Back** opens the campaign list without saving. Returning also resets double speed. The game saves automatically after a crash and when a campaign ends. You can retry a failed write without logging another flight. A completed campaign allows no further departures.

If you have unsaved changes, you can save before switching campaigns, starting a standalone game or [quitting](docs/menus/quit-en.jpg). **Esc** cancels the switch. To revert to your last save in the same slot, choose **Load Saved Version**. This discards changes since that save.

Loading a renamed copy gives it a separate save slot and journal. Saving keeps both the original and the manual copy intact.

If the game closes during the first save, a complete temporary file will appear in the campaign list. Load it and save the game to keep the recovered file as a backup. If another program has the save open, close it and try again.

## Joining a co-op game

When both players update, the host automatically compresses state updates and splits large ones into smaller packets. A missing packet does not hold up the next update. Older builds still use the previous format.

To invite a friend into your current flight, open [**F1**](docs/menus/session-en.jpg) and choose **Host in current seat**. Share the port shown in that panel. To change connections, choose **Leave co-op** first. Hosting a separate game from the main menu prompts you to save any campaign changes.

When you join from the co-op menu or **F1** with unsaved campaign progress, choose **Save and Join** or **Cancel**. A failed save leaves you in the local game. Wait in the lobby for the host to send the world and assign your seat. If the connection fails or the host leaves, you return to the lobby. You can stay connected for consecutive flights.

## First session

Choose **English** at the bottom of the main menu. The game remembers your choice. Russian is the default, and some campaign log entries and in-flight messages are still in Russian.

- **Случайная битва** (Random battle) starts a standalone session.
- **Кампания…** (Campaign) opens your saves. Choose **Новая кампания** (New campaign) to start one. Return here to continue a save or read its map and log. Campaign files are in `user://campaigns`.
- **Совместная игра…** (Co-op) opens both hosting and joining options. The host chooses a seat and port. The other player enters the host’s address and the same port, then selects **Подключиться** (Connect). The host supplies the world and records campaign results.

## Default controls

| Key | Action |
| --- | --- |
| F1 or Esc | Toggle the in-game menu, including joystick settings and return to main menu |
| R | Switch between normal and double speed in solo play or as host |
| C | Recenter view |
| M | Toggle the map |
| Tab | Change seats in solo play |

To restart after a crash in solo play or as host, use **F1 → Респавн (взлететь снова)** (Respawn).

Open **Настройки управления…** (Controls) in the main menu to rebind the listed keys. Press **Esc** to cancel a pending assignment. For a joystick, open **F1**, select the device, click **Назначить** (Assign) and move the desired axis. Adjust inversion and dead zone there. Godot stores keyboard and joystick preferences separately in `user://controls.cfg` and `user://joystick.cfg`.

## Experimental cockpit map

To inspect the [left console and door trim](studies/panel/README.en.md), press **left Alt** and look down to the left. **F4** hides the overlay.

In **Graphics…**, enable **New cockpit finish** and **Flight display and map**, then restart the game. The display is off by default. With the new finish enabled, `Mi24.exe -- --flight-display` turns the display on for one session. The `--original-panel` flag disables both without changing your saved settings.

In the pilot seat, **F6** switches the left display between flight data and the map. While the map is open on the left, flight readings appear on the right. **F7** cycles the map zoom. **F8** shows or hides a map by your left knee while keeping flight data on the panel. Press left Alt and look down and left. Press C to recenter.

North is up. The arrow shows your position and heading over terrain and roads. Other units are omitted. Custom key assignments take priority. The standard M map remains available.

## Repeated “Index p_gutter = -1” errors

Godot 4.7 can print this [editor error](https://github.com/godotengine/godot/issues/124489)
when it reformats a script in a background tab. Save your work, close extra script
tabs and press F5 again. After importing the project, you can also run
`godot --path .` from the project directory. If the game fails to start,
check the first distinct error in the output.

Elevation and slope shape the fields and snow line. The cloud, water ripple and terrain detail settings apply here too.

## Split coast preview

[Setup and elevation data](split/README.md). Explore a [48 × 48 km region](docs/balkans/hgt.jpg) separately from the campaign. Normal startup is unchanged.

## Simple scenery

Run `godot -- --simple-buildings --simple-trees` to use plain buildings and simple trees on the regular map. Each option also works separately.
