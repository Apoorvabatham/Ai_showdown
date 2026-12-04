# AI Showdown — Controls

Every action, for both players, with the default keyboard keys and gamepad buttons.
The game reads these from `scripts/autoload/input_setup.gd`; the in-game **How to play**
card and the pause-menu move list show your current bindings, so they stay correct after
you remap anything.

## Player 1

| Action | Keyboard | Gamepad |
|---|---|---|
| Move / jump / crouch | `W` `A` `S` `D` | Left stick or D-pad |
| Light Punch | `U` | `X` |
| Heavy Punch | `I` | `Y` |
| Light Kick | `J` | `A` |
| Heavy Kick | `K` | `B` |
| Sidestep | `L` | `RB` |
| Power | `O` | `LB` |
| Super | `P` | `RT` |
| Pause / move list | `Esc` | `Start` |

## Player 2

| Action | Keyboard | Gamepad |
|---|---|---|
| Move / jump / crouch | Arrow keys | Left stick or D-pad |
| Light Punch | `Num 4` | `X` |
| Heavy Punch | `Num 5` | `Y` |
| Light Kick | `Num 1` | `A` |
| Heavy Kick | `Num 2` | `B` |
| Sidestep | `Num 6` | `RB` |
| Power | `Num 7` | `LB` |
| Super | `Num 8` | `RT` |
| Pause / move list | `Esc` | `Start` |

`Num` means the numeric keypad. On a keyboard without a numpad, Player 2 gets a second
set of keys while its bindings are still the defaults:

| Action | Fallback key |
|---|---|
| Light Punch | `[` |
| Heavy Punch | `]` |
| Light Kick | `;` |
| Heavy Kick | `'` |
| Sidestep | `/` |
| Power | `\` |
| Super | `=` |

## The actions

- **Move** — left/right walk, up jumps, down crouches. Left and right are screen-relative:
  toward your opponent is always "forward".
- **Punch / Kick** — light and heavy versions of each. Normals change with the direction
  you hold (standing, crouching, jumping).
- **Block** — hold back (away from your opponent). No button needed.
- **Throw** — press Light Punch + Light Kick together while close to the opponent.
- **Sidestep** — a quick step to slip past an attack.
- **Power** — the fighter's signature special. Hold a direction with it for the other
  specials (see below).
- **Super** — the cinematic super, only when the Super meter is full.
- **Pause** — `Esc` or gamepad `Start` opens the pause menu and the move list. In Training,
  gamepad `Back` (or `Tab`) opens the training menu.

## Power + direction: the other specials

The Power button covers a fighter's whole special set, in this order:

| Input | Special |
|---|---|
| Power | Signature power move (the special that throws something) |
| Forward + Power | Next special |
| Back + Power | Next special |
| Down + Power | Next special |

"Forward" and "back" are relative to your fighter (toward / away from the opponent), so
the same button works on either side of the screen. There are no quarter-circle or other
motion inputs to learn; the classic motion inputs still work, but you never need them.

## The Super meter

- The Super meter is the bar at the bottom of the screen. A Super needs a **full** bar and
  spends all of it.
- The meter fills as the fight goes on: the attacker gains meter for the damage they deal
  (half as much when the hit is blocked), the defender gains meter for the damage they take,
  and starting a special adds a small amount.
- The Super button does nothing until the bar is completely full.

## Remapping in Options → Controls

1. Open **Options**, then choose **Controls...**.
2. Pick the **Player 1** or **Player 2** tab.
3. Click the keyboard or gamepad binding you want to change, then press the new key or
   button. `Esc` (or gamepad `Start`) cancels the capture.
4. If the key or button is already used by another action for that player, the two swap,
   so nothing is left unbound.
5. **Reset to Defaults** restores that player's default keys and buttons.
6. Changes save immediately; **Back** returns to Options.

Notes:

- Movement on gamepad is always the D-pad or left stick and is not remapped; only the
  action buttons (Light/Heavy Punch and Kick, Sidestep, Power, Super) can be rebound.
- The analog triggers can be bound too; they count as pressed past half way.
- `Esc` is reserved and cannot be bound (it pauses and cancels menus). Gamepad `Start`
  and `Back` stay reserved for pause and the training menu.

## Gamepad 1 is Player 2

By default gamepad 1 plays Player 1 and gamepad 2 plays Player 2. If you have only one
gamepad and want it to control Player 2, turn on **Options → "Gamepad 1 is Player 2"**.
The two pads then swap roles.