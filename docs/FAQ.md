# AI Showdown — Player FAQ

Short answers to the questions players ask most. For the full guide, see the
[player's manual](../dist/manual.html) or the controls table in the
[README](../README.md#controls).

## Having issues?

See the [Troubleshooting guide](../TROUBLESHOOTING.md).

## How do I play?

Pick a mode from the main menu and start fighting: lower your opponent's health bar
before theirs reaches zero, or hold more health when the round timer ends. Standard
matches are best of 3 rounds; **1v1 Quick Match** is a single round.

### Attacks

| Action | Player 1 keyboard | Gamepad |
|---|---|---|
| Move / jump / crouch | `W` `A` `S` `D` | Left stick / D-pad |
| Light / Heavy Punch | `U` / `I` | `X` / `Y` |
| Light / Heavy Kick | `J` / `K` | `A` / `B` |
| Power special | `O` | `LB` |
| Super | `P` | `RT` |
| Sidestep | `L` | `RB` |
| Pause & move list | `Esc` | `Start` |

### Power and Super moves

- **Power (`O` / `LB`)** fires your fighter's signature special. Hold a direction
  (forward, back or down) while pressing it for their other specials.
- **Super (`P` / `RT`)** fires the cinematic Super, but only when the Super meter at
  the bottom of the screen is completely full.
- **No combo inputs.** There are no quarter-circles or motion inputs to learn. Land
  normal attacks, then use a Power special or a Super for big damage. The pause menu
  lists every move for the fighter you picked.

## Can I use a controller?

Yes. Gamepad 1 plays Player 1 and gamepad 2 plays Player 2. Movement is always the
D-pad or left stick; the buttons are `X`/`Y` punches, `A`/`B` kicks, `LB` Power, `RT`
Super and `RB` sidestep. Every key and gamepad button can be changed in
**Options → Controls**.

## Can two players share one keyboard?

Yes, in **Versus**. Player 1 uses `WASD` + the letter keys above. Player 2 uses the
arrow keys with numpad `4`/`5` (punches), `1`/`2` (kicks), `7`/`8` (Power/Super) and
`6` (sidestep). On keyboards without a numpad, Player 2 can use `[` `]` (punches),
`;` `'` (kicks), `\` (Power), `=` (Super) and `/` (sidestep). You can also use two
gamepads. If you own only one gamepad and want it for Player 2, turn on **Swap Pads**
in **Options**.

## How do I change the difficulty?

Open **Options → CPU Difficulty** and choose **Easy**, **Normal** or **Hard**. It
defaults to **Easy** for Vs CPU, Quick Match and Story. **Arcade** starts on Easy and
ramps up to Hard over the ladder, ending with the boss on Hard. (You can also remap
controls from **Options → Controls**.)

## How do I change the display or go fullscreen?

**Options → Display** has three choices: **Windowed** (with several preset sizes),
**Borderless Fullscreen**, and **Exclusive Fullscreen**. **Resolution** caps the 3D
resolution (720p to Native) and **Graphics** sets the overall quality. Changes save
automatically.

## Where are my settings and replays saved?

Everything lives in Godot's per-game user data folder, under the project name
**AI Showdown**:

- **Windows:** `%APPDATA%\Godot\app_userdata\AI Showdown\`
- **macOS:** `~/Library/Application Support/Godot/app_userdata/AI Showdown/`
- **Linux:** `~/.local/share/godot/app_userdata/AI Showdown/`

Your options are in `settings.cfg` there. Replays are kept in the `replays/`
subfolder (`.rpl` files). The game keeps the 30 most recent replays plus any you mark
**Keep** on the **Replays** screen.

## Is this a real game about real people?

It's a **parody**. AI Showdown is not affiliated with or endorsed by any real person
or company; the satire targets public personas and ideas only. All fighters are
caricatures with made-up names, and non-playable characters are generic made-up people.

## Credits

AI Showdown is based on [3D Fighter](https://github.com/clintcan/3d-fighter) by Clint
Christopher Canada (MIT / CC BY 4.0). The **Credits** screen in the main menu lists
the title, the 3D Fighter credit, the parody disclaimer and the third-party assets
read from [assets/CREDITS.md](../assets/CREDITS.md).

- Code: [MIT License](../LICENSE)
- Original assets: [CC BY 4.0](../LICENSE-ASSETS.md)
- Third-party assets: keep their own licenses ([assets/CREDITS.md](../assets/CREDITS.md))

Made with [Godot Engine](https://godotengine.org).
