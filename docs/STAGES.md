# Stage Guide

A player-facing guide to every stage in AI Showdown.

| Stage | Display Name | Blurb | What You See | Sample Crowd Shouts (from `data/stage_life/<stage>.json`) | Home Stage |
|-------|-------------|-------|-------------|----------------------------------------------------------|------------|
| `server_farm` | **Server Farm** | A rooftop data centre where GPUs scream 24/7 and the cooling bill makes grown engineers cry. | Server racks with blinking cooling-unit lights, cable trays, console pods, and a skyline of datacenters. Crowd types: sysadmins, network engineers, DevOps techs, and site reliability engineers. | 1. "Cluster is online!"<br>2. "High traffic incoming!"<br>3. "Nodes deployed!" | Not assigned |
| `mensa` | **Mensa** | Grad students debating AI doom over lukewarm soup. Please don't feed the thesis papers to the AI—it gives them dangerous ideas. | University cafeteria with tiled floor, dining tables, trays, a counter, and sitting students. Crowd types: cooks, cashiers, undergraduates, and graduate students. | 1. "Lunch break is on!"<br>2. "Clear the cafeteria!"<br>3. "Two entering, one gets dessert!" | Not assigned |
| `senate` | **Senate Hearing Room** | Lawmakers earnestly asking if the cloud even works on rainy days. Everyone's under oath, mostly for the C-SPAN footage. | A hearing room with carpet, a committee dais, a brass railing, senators, press, and gallery aides. Crowd types: committee members, press corps, and public citizens. | 1. "Hearing is now in session!"<br>2. "Order in the hearing!"<br>3. "Swear them in!" | Not assigned |
| `foundry` | **GPU Foundry** | Three-nanometre silicon, ultra-clean rivalry, and a billion-dollar laser you really, really shouldn't lean on. | A semiconductor fabrication cleanroom with an EUV scanner, wafer pods, and bunny-suit technicians at work. Crowd types: lead architects, quality inspectors, and cleanroom guards. | 1. "Purge chamber sealed!"<br>2. "EUV laser warming up!"<br>3. "Vibration limits active!" | Not assigned |

---

*Link: [Player FAQ](FAQ.md) • [Stage retheme code](../scripts/stages/stage_retheme.gd) • [Game state data](../scripts/autoload/game_state.gd)*

*Data source: `data/stage_life/<stage>.json` for actors, shouts, and events. Crowd types and shouts are cosmetic only and do not affect the deterministic fight simulation.*
