# AI Showdown — release notes

Player-facing notes for each release. Newest first.

## Unreleased

### New

- **Crowd cheers** at supers and KOs, and gasps when a fighter hits the wall.
- **New victory quotes** for every fighter.
- **Funny one-line descriptions** for every menu mode, shown when you highlight it.

### Improved

- **Jensen's leather jacket prop** is redone: glossier, with a collar, zip and sleeves.
- **Super scenes** have bigger punchline text, and the Yann letter blocks animate.
- **Victory scenes** are polished for Algorithm, Donald, Geoff, Jensen, Ram, Sundar,
  Tesla, Yann and Zuckerbot.
- **Training panels** have a darker backing, so stage signs no longer show through.
- **More loading tips** and more crowd lines for every stage.
- **Plain words** in some fight and training text, instead of fighting-game jargon.

### Fixed

- **Long fighter names fit** on the character select tiles; "Geoff Hintoff" is no
  longer cut off.

## v0.11.0 (unreleased)

### New

- **One-button Power and Super.** Press Power for your fighter's signature special
  (hold a direction with Power for their other specials) and press Super once the
  SUPER meter is full. No motion inputs, no cancels to memorise.
- **How to play card** before your first fight: Power, Super, block and sidestep
  with your own keys or gamepad buttons. Open it again any time from the pause
  menu. It stays out of the way during the attract-mode demo fights.
- **Credits screen** with the full credits roll, including the fighter voices and
  every asset pack used in the game.
- **Easy is the default CPU level**, so a first match is a fair fight instead of a
  wall. The other levels are still there in Options.
- **Zuckerbot's Like Bomb** power move, with its own prop and animation.
- **New super sounds and super props** for the fighters that were missing them,
  plus opening stings.
- **Shoes for every fighter**, and readable tops on the fighters whose outfits
  used to blend into the background.
- **Plain-word fight callouts**: ESCAPED!, INTERRUPT!, TANKED IT! and COMEBACK!
  instead of the old shorthand.
- **Character select and title screen polish**: readable names on every tile,
  portrait colours that match the fights, and a single title row with all eleven
  fighters and no overlaps.

### Improved

- **Stages look far more real**: new lighting, dressing and readable signs in the
  Server Farm, Mensa, the Senate Hearing Room and the GPU Foundry.
- **Super scenes** are framed better, with fewer overlaps, no clipped heads or
  floating labels, and text that fits on screen.
- **Combo trials have been removed.** Training is now a plain practice room with
  an input display, hints and frame data; nothing is locked behind trial
  challenges any more.
- **Training and the move list** use everyday words, and the frame data is marked
  as advanced so new players are not buried in numbers.
- **Loading tips** are written in plain language and teach the one-button controls.
- **Super sounds are all at the same loudness**, so no fighter's finisher blows
  your ears off.
- **Victory scenes** are framed and worded consistently, with no text running off
  the screen.
- **Options** now apply correctly after a restart, and the tests cover it.
- **Story text** has been proofread, and the crowd lines, stage shouts and
  archetype wording are consistent and neutral.

### Fixed

- **Crash when a crowd shout bubble disappeared** during a fight; bubbles are also
  kept on screen now.
- **A Windows-only file-name clash** in the Mensa textures that could stop the
  stage from loading.
- **Yann's animation** now plays the move that actually exists, and every move's
  animation is checked so this cannot slip through again.
- **Super scenes** no longer hit freed labels or collide with the podium, browser
  head, rocket mount or space clouds.
- **Stage select** keeps the Random label inside its card and the layout balanced.
- **The build's Credits screen** lists the assets in exported builds, not just in
  the editor.