# Mi-35M cockpit simulator

[Русский](README.md)

Download the [Windows build](https://github.com/ya-ebu-sobak/Mi-24/releases/tag/windows) or open `project.godot` in Godot 4.7 and press **F5**.

## Training flights

`godot -- --training-flights` shows two civilian pilots on scheduled routes between fictional airfields in the planning menu. Hover over the row to see flight time and landings. The schedule follows the campaign clock across reloads. It creates no aircraft in the world.

## Returning to planning

Returning from a flight adds one entry to the log and pauses the campaign clock. Choose **Save and pause** to write progress to disk. **Back** opens the campaign list without saving. A helicopter crash still triggers an automatic save.

## First session

On builds with a language selector, choose **English** at the bottom of the main menu. The game remembers your choice. Russian is the default, and some campaign log entries and in-flight messages are still in Russian.

- **Случайная битва** (Random battle) starts a standalone session.
- **Кампания…** (Campaign) opens your saves. Choose **Новая кампания** (New campaign) to start one. Return here to continue a save or read its map and log. Campaign files are in `user://campaigns`.
- **Присоединиться к кооп игре…** (Co-op) opens both hosting and joining options. The host chooses a seat and port. The other player enters the host’s address and the same port, then selects **Подключиться** (Connect). The host supplies the world and records campaign results.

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

## Repeated “Index p_gutter = -1” errors

Godot 4.7 can print this [editor error](https://github.com/godotengine/godot/issues/124489)
when it reformats a script in a background tab. Save your work, close extra script
tabs and press F5 again. After importing the project, you can also run
`godot --path .` from the project directory. If the game fails to start,
check the first distinct error in the output.
