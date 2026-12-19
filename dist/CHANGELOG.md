# AI Showdown — release notes

Player-facing notes for each release. Newest first.

## 0.11.1

A polish release: steadier controls, clearer menus and more crowd noise. Fighters and balance are the same as in 0.11.0.

### New

- **More crowd shouts:** Five new lines for the spectators of every stage.
- **Punchier Story dialogue:** The ten flattest lines were rewritten.
- **4K windows:** 3840 x 2160 is now in the window sizes and resolutions.

### Improved

- **Readable text:** Better contrast for the HUD and the menus.
- **Announcer:** Calls no longer talk over each other, and the Time Up and Perfect lines play when they should.

### Fixed

- **Gamepads:** Plugging in or unplugging a pad during a fight or in a menu is handled.
- **Pad navigation:** Confirm and Back work in every menu, including text fields and the online lobby; character select moves across its grid properly.
- **Control remapping:** Key conflicts, Reset and reloading saved controls work.
- **Credits:** The automatic scroll reaches the end.
- **K.O. sparks:** The burst of sparks in the crowd at a K.O. appears again.

## 0.11.0

### New

- **Announcer stingers & HUD flair:** New announcer calls for Round Start, Fight, K.O., Perfect, and Time Up, plus a snappier HUD flash and per-fighter round-end quips (like *"Shipped."* for Ram or *"Indexed."* for Sundar).
- **VS loading screen:** Matches now load behind a proper VS card with fighter portraits, names, a stage thumbnail, and a tip strip.
- **Arcade endings for every fighter:** Clearing Arcade ladder unlocks a 3D ending vignette and a 4-line parody epilogue for all 11 fighters before rolling the credits.
- **More rival banter:** Two rounds of new pre-fight rival intro lines, plus new victory quotes for every fighter.
- **Crowd reactions & mode blurbs:** The crowd cheers at supers and KOs, gasps at wall splats, and every menu mode now shows a funny one-line description when highlighted.
- **One-button Power and Super:** Press Power for your fighter's signature special (hold a direction with Power for their other specials) and press Super once the SUPER meter is full. No motion inputs or cancels to memorise.
- **How to play card:** Shows Power, Super, block, and sidestep with your own keys or gamepad buttons before your first fight and anytime from the pause menu, while staying out of attract-mode demo fights.
- **Credits screen:** Full credits roll with a Made-by section, fighter voices, and every asset pack used, featuring slow auto-scroll with manual override.
- **Easy is the default CPU level:** First matches start as a fair fight instead of a wall (other levels remain in Options).
- **Zuckerbot's Like Bomb:** Signature Power move throwing blue thumbs-up projectiles, with its own prop and animation.
- **New super sounds, props, and outfits:** Missing super sounds and props filled in, opening stings added, shoes for every fighter, and readable tops.
- **Plain-word fight callouts:** `ESCAPED!`, `INTERRUPT!`, `TANKED IT!`, and `COMEBACK!` instead of old shorthand.
- **Random fighter button:** Character select now has a Random tile that picks a fighter for you.
- **Story mode:** A fighter-specific campaign with rival drama, save persistence, and a unique ending for each character.
- **Alt-outfit render option:** Launch with `--alt` to preview every fighter's alternate outfit.

### Improved

- **Modern UI redesign:** Synthwave theme with skewed neon buttons, animated VS screen split, grid backdrops, arcade display font, and glossy HUD bars across all menus.
- **Title key art:** New one-row key art with all 11 fighters, no overlaps, plus updated splash and wallpaper.
- **Stage spectators face the fight:** Crowd NPCs in Server Farm, Mensa, Senate, and Foundry now turn to watch the action.
- **Auto graphics preset on first launch:** Automatically picks Low (software renderers), Medium (integrated/shared-memory GPUs), or High (dedicated GPUs) on first launch and saves it. Medium preset turns off screen-space reflections and trims moon shadows for smoother play.
- **Server Farm performance:** Merged ~800 rack and cable-tray box nodes by material, cutting Server Farm draw calls from 4,635 to 1,041 with the same look.
- **Donald's "Build the Wall":** Now actually looks like a wall.
- **Fighter style & likeness polish:** Wired style clips for Jensen, Zuckerbot, and Xi; redone glossier leather jacket prop for Jensen with collar, zip, and sleeves; and readable fighter names over busy shirt prints on select tiles.
- **Stage, super & victory framing:** Realistic lighting, dressing, and readable signs across Server Farm, Mensa, Senate Hearing Room, and GPU Foundry; cleaner framing for Jacket Tornado, Tariff Stamp, Foundry signs, Mensa crowd, and Dario/Xi victory scenes; bigger super punchline text with animated Yann letter blocks; and punched-up Story dialogue.
- **Training without combo trials:** Combo trials are gone; Training is now a plain practice room with an input display, darker opaque panels over neon signs, hints, and frame data marked as advanced.
- **Plain language & audio polish:** Everyday words in loading tips and move lists, normalised super sound loudness, and Options that persist properly after a restart.
- **Consistent menu Back and focus:** Every screen now has a predictable Back button and proper focus handling, tested across all modes.

### Balance

- **Full roster balance pass:** Geoff, Jensen, and the rest of the roster tuned into a 40–60% win-rate range across matchups.
- **Sundar zoning tuned down:** *Ki Blast* (3-link fan) recovery increased from 27 to 31 frames, and *Algorithm Update* (teleport) recovery increased from 22 to 28 frames, making long-range spam and teleports easier to punish.
- **Xi CPU uses *Censorship*:** CPU-controlled Xi now waits for straight projectiles and reflects them 60% of the time instead of only blocking.

### Fixed

- **Announcer & crowd bubbles:** Fixed announcer audio path typing, kept crowd shout bubbles below the HUD, and fixed a crash when a shout bubble disappeared.
- **Overlapping super headlines:** A new super beat's headline now fades out the previous beat's instead of stacking two giant titles.
- **Character & stage select:** Long names like "Geoff Hintoff" fit cleanly on tiles, portrait colours match fights, the title row fits all 11 fighters without overlap, and Stage Select keeps the Random label inside its card.
- **Super & build fixes:** Fixed Yann's missing move animation, prevented freed-label crashes and prop collisions (podium, browser head, rocket mount, space clouds), resolved a Windows-only Mensa texture filename clash, and ensured exported builds list all assets on the Credits screen.
