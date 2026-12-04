# Balance

## How CPU-vs-CPU Balance Is Measured

The balance simulator in `tools/balance_sim.gd` runs deterministic CPU-vs-CPU matches for every fighter pairing, both ways round, so the P1/P2 side doesn't bias the result. It prints a win-rate matrix, per-fighter stats, and moves that are very unsafe on block.

**Run it via `godot-q`:**

```bash
godot-q --headless --path . -s res://tools/balance_sim.gd -- [matches] [difficulty] [id] [stage]
```

| Arg | Default | Description |
|---|---|---|
| `matches` | `6` | per ordered pairing (mirrors get the same count) |
| `difficulty` | `2` | `0` easy, `1` normal, `2` hard |
| `id` | (none) | only pairings that include this fighter; `"all"` for every one |
| `stage` | `ring` | a stage scene name, e.g. `dojo` for wall splats |

The output is a JSON file at `user://balance_results.json` containing stats, matrix, match count, and difficulty. The CPU personalities shape the results, so treat the output as a guide to outliers, not absolute truth.

## Target Bands

- **Non-boss fighters**: overall win rate **45–55%**
- **AGI boss** (algorithm): **~60–68%**
- **No non-boss matchup** should be worse than **20/80** (i.e. the stronger fighter should not exceed 80% win rate against the weaker)

## Noise Notes

- With **16 matches per matrix cell**, the win-rate confidence interval is roughly **+/- 12%**.
- Increase `matches` for smoother results; the default is 6 per pairing (both sides), which gives wider swings.

## Balance History

| Commit | Changes |
|---|---|
| `[C37] Balance pass: Sundar zoning nerf, Xi CPU reflects shots` | - Sundar Ki Blast recovery 27 → 31 (fewer free shots from range)<br>- Sundar Algorithm Update (teleport) recovery 22 → 28 (easier to punish when read)<br>- CPU: Xi's Censorship reflect stance now waits for a straight shot and reflects it 60% of the time instead of only blocking<br>- Sundar: 61% → 52% overall win rate<br>- Xi: 40% → 49% overall win rate |
| `[C41] Balance pass: Ram rush recovery, tesla CPU guards a little more` | - Ram Funding Round Rush (236P) recovery 22 → 21 (main CPU way in; every blocked rush gave the opponent a free punish)<br>- Tesla gets her own CPU personality: same as her Aggressive style, block -0.1 → -0.05 (was eating ~75% of Dario's Constitutional Shield supers)<br>- Ram: 44% → 51% overall win rate<br>- Tesla: 46% → 52% overall win rate<br>- Donald: 45% → 43% overall win rate |

**Noise baseline**: 16 matches per cell ≈ ±12% swing. See the simulator args above to adjust.