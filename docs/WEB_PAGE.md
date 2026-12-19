# AI Showdown — Browser Edition (itch.io Page Copy)

> **Free to play in your browser** — no download, no motion inputs, no Series B required.

Eleven AI-industry caricatures—plus **AGI**, the final boss—step into a 3D fighting ring to settle the future of AI the only sensible way: best-of-three bouts with one-button Power specials and screen-changing Supers.

No quarter-circles to grind and no combos to memorise. Throw search bars, falling GPUs, shipping containers, or thumbs-up bombs with **Power**, then cash in a full meter for a cinematic **Super**—from a rocket launch to Mars to a giant "TARIFF" rubber stamp.

## What's inside

- **11 fighters:** Ram Altman, tesla man, Dario Amoday, Mark Zuckerbot, Jensen Wong, Yann LeCant, Geoff Hintoff, Sundar Pickai, Donald Tarrif, Xi Winping, and AGI.
- **2 stages in the browser build:** **Server Farm** and **Senate Hearing Room**.
- **Modes:** Story, Vs CPU, 1v1 Quick Match (single round), Arcade, Versus (local 2-player on one screen), Training, Demo, and Replays.
- **Easy by default:** CPU difficulty starts on **Easy** (adjustable in **Options**), and a **How to play** card plus pause-menu move list show your current bindings.

---

## Controls

Play with a **keyboard** or **gamepad** (up to two players locally). No motion inputs required.

### Player 1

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
| Pause & move list | `Esc` | `Start` |

### Player 2 (local Versus)

| Action | Keyboard (Numpad) | Keyboard (No-numpad fallback) | Gamepad 2 |
|---|---|---|---|
| Move / jump / crouch | Arrow keys | Arrow keys | Left stick or D-pad |
| Light Punch | `Num 4` | `[` | `X` |
| Heavy Punch | `Num 5` | `]` | `Y` |
| Light Kick | `Num 1` | `;` | `A` |
| Heavy Kick | `Num 2` | `'` | `B` |
| Sidestep | `Num 6` | `/` | `RB` |
| Power | `Num 7` | `\` | `LB` |
| Super | `Num 8` | `=` | `RT` |
| Pause & move list | `Esc` | `Esc` | `Start` |

*The no-numpad fallback keys work automatically while Player 2's keyboard bindings are still set to the defaults.*

### Moves & shortcuts

- **Block:** Hold **Back** (away from your opponent). Stand-block overhead attacks; hold **Down-Back** to block low attacks.
- **Throw:** Press **Light Punch + Light Kick** (`U + J` or `X + A` for Player 1) up close. Press it again as you are grabbed to break free.
- **Power specials:** Press **Power** (`O` / `LB`) for your fighter's signature special, or hold **Forward**, **Back**, or **Down** with **Power** for their other specials. (Classic motion inputs also work, though none are needed.)
- **Super:** Press **Super** (`P` / `RT`) once the **SUPER** meter at the bottom of the screen is completely full.
- **Remapping & single-gamepad Versus:** Every key and gamepad action button can be changed per player in **Options → Controls** (`Esc`, `Start`, `Back`, and gamepad movement stay reserved). If you have one gamepad and want it to control Player 2, turn on **Options → Gamepad 1 is Player 2**.
- **Training mode:** `Tab` / gamepad `Back` opens the Training menu, `Backspace` / `L3` resets positions, `F6` records the dummy, and `F7` plays it back.

---

## What the browser version leaves out

Compared to the desktop build, this browser edition trims content and visuals to fit in a web tab:

- **Two stages only:** Includes **Server Farm** and **Senate Hearing Room**. **Mensa** and **GPU Foundry** are left out of the browser build (Story fights normally set in those two stages move to **Server Farm**).
- **No online play:** The Online menu is switched off; local 2-player **Versus** on one keyboard or two gamepads is included. (There is also no **Quit** button on the main menu.)
- **Low graphics:** Runs on the single-threaded **Compatibility (WebGL 2)** renderer and defaults to **Low** graphics at **720p**, with **no shadows**, no glow, volumetric fog, reflection probes, or ambient particles, **1K** fabric textures instead of 2K detail maps, and **simple stand-in spectators** instead of full NPC character models.
- **Keyboard or gamepad only:** Requires a keyboard or gamepad; touch controls are not supported.

---

## Browser advice

- **Keep the browser window in view:** Browsers pause hidden or minimised tabs.
- **Use a desktop browser with WebGL 2 support:** Mobile and touch-screen play are not supported.
- **Click inside the game canvas** if keyboard keys do not register right away. If you are playing with a gamepad, connect it and press a button so the browser detects it.
- **Pausing in a tab:** Gamepad `Start` and `Esc` both open the pause menu and move list (if you put the browser into fullscreen, `Esc` may exit browser fullscreen first).
- **Tweak settings anytime:** Audio volumes, CPU difficulty, and controls can be changed in **Options**.

---

## Credits

Based on **3D Fighter** by Clint Christopher Canada (MIT / CC BY 4.0). Built with **Godot Engine**.

Code is licensed under the MIT License, original project assets under CC BY 4.0, and third-party assets under CC0 1.0 except *"Aelia Character Preview"* by Abinady10 (CC BY). Full asset credits are listed on the in-game **Credits** screen (and in `assets/CREDITS.md` in the repository).

---

## Parody disclaimer

**Parody. Not affiliated with or endorsed by any real person or company.** The satire targets public personas and ideas only.
