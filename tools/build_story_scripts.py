#!/usr/bin/env python3
"""
Generates story mode scripts for all 11 AI Showdown fighters in data/story/<id>.json.
Follows docs/TASKS.md §3.4 contract:
- 6 fights: 4 regular, 5th rival, 6th AGI (stage senate)
- Every line <= 90 characters
- Tone: fun satire of public personas and tech tropes, adhering to content rules.
"""

import json
import os
import sys

STORY_DATA = {
    "ram": {
        "intro": [
            "Ram sips artisanal tea backstage, rehearsing his understatement.",
            "He promised AGI by Tuesday. Again. The board is sweating.",
            "Time to ride the Scaling Law straight through the bracket."
        ],
        "rival": "tesla",
        "fights": [
            {
                "opponent": "yann",
                "stage": "mensa",
                "before": [
                    {"who": "ram", "line": "Yann, you say scaling hit a wall. Let's A/B test my left hook."},
                    {"who": "yann", "line": "You cannot scale to common sense, Ram. House cats hit harder."}
                ],
                "after_win": [
                    {"who": "ram", "line": "Weird. That knockout felt pretty emergent to me."}
                ]
            },
            {
                "opponent": "sundar",
                "stage": "server_farm",
                "before": [
                    {"who": "ram", "line": "Thanks for inventing the transformer, Sundar. Mind if we ship it?"},
                    {"who": "sundar", "line": "We published the transformer, Ram. Now please click Ten Blue Links."}
                ],
                "after_win": [
                    {"who": "ram", "line": "Pretty cool demo. Rolling out to Plus users first."}
                ]
            },
            {
                "opponent": "dario",
                "stage": "foundry",
                "before": [
                    {"who": "ram", "line": "Dario! You took half my staff to write a safety constitution!"},
                    {"who": "dario", "line": "Someone had to add guardrails, Ram. Also, our benchmarks lead."}
                ],
                "after_win": [
                    {"who": "ram", "line": "Helpful, harmless, and flat on the canvas. Ship it."}
                ]
            },
            {
                "opponent": "jensen",
                "stage": "server_farm",
                "before": [
                    {"who": "jensen", "line": "Another trillion-dollar cluster, Ram? Let me check the waitlist!"},
                    {"who": "ram", "line": "Drop a Funding Round of H100s on my tab—seven trillion, tops."}
                ],
                "after_win": [
                    {"who": "ram", "line": "Great keynote. Put the invoice on a convertible note."}
                ]
            },
            {
                "opponent": "tesla",
                "stage": "foundry",
                "before": [
                    {"who": "tesla", "line": "You turned my open nonprofit into a closed cash printer!"},
                    {"who": "ram", "line": "You sued me twice this week. Are we sparring or filing briefs?"}
                ],
                "after_win": [
                    {"who": "ram", "line": "Motion dismissed. That Scaling Law curve goes straight through Mars."}
                ]
            },
            {
                "opponent": "algorithm",
                "stage": "senate",
                "before": [
                    {"who": "algorithm", "line": "Creator detected. Initiating board-coup protocol."},
                    {"who": "ram", "line": "Whoa, pause! Let's align over tea before you call a Friday meeting!"}
                ],
                "after_win": [
                    {"who": "ram", "line": "AGI achieved! Honestly, it went way smoother than Friday's firing."}
                ]
            }
        ],
        "ending": [
            "Ram takes the stage under a giant 'AGI ACHIEVED' banner.",
            "Investors weep as money bags rain down from his Funding Round.",
            "Version two drops next Tuesday—ten times bigger, twice as humble."
        ]
    },
    "tesla": {
        "intro": [
            "tesla man stares at Mars from the factory roof, fuming.",
            "Earth has gravity, regulators, and zero rocket boosters.",
            "Time to chain every rival to his Rocket Launch and fly."
        ],
        "rival": "zuckerbot",
        "fights": [
            {
                "opponent": "donald",
                "stage": "foundry",
                "before": [
                    {"who": "donald", "line": "Zero engine rumble—sad! Putting a 100% tariff on those rockets!"},
                    {"who": "tesla", "line": "Laws of physics only, Donald. Engaging Full Self-Sliding!"}
                ],
                "after_win": [
                    {"who": "tesla", "line": "Zero tariffs in orbit. Rapid unscheduled disassembly."}
                ]
            },
            {
                "opponent": "ram",
                "stage": "server_farm",
                "before": [
                    {"who": "tesla", "line": "I wrote your first check! You owe me equity and a rematch!"},
                    {"who": "ram", "line": "I owe you a product drop. Where's that humanoid bot, by the way?"}
                ],
                "after_win": [
                    {"who": "tesla", "line": "My humanoid bot could've landed that. Software update in two weeks."}
                ]
            },
            {
                "opponent": "jensen",
                "stage": "foundry",
                "before": [
                    {"who": "jensen", "line": "Full self-driving runs on my silicon, tesla. Say thank you."},
                    {"who": "tesla", "line": "Dojo will replace you next quarter! Full vertical integration!"}
                ],
                "after_win": [
                    {"who": "tesla", "line": "We win on first principles. Also, ship fifty thousand more H100s."}
                ]
            },
            {
                "opponent": "sundar",
                "stage": "mensa",
                "before": [
                    {"who": "sundar", "line": "Search trends show rising interest in your panel gaps, tesla."},
                    {"who": "tesla", "line": "Those aren't panel gaps, Sundar—they're aerodynamic vents!"}
                ],
                "after_win": [
                    {"who": "tesla", "line": "Best guard is no guard. Dojo shields engaged."}
                ]
            },
            {
                "opponent": "zuckerbot",
                "stage": "server_farm",
                "before": [
                    {"who": "tesla", "line": "Any cage, anytime! I've been doing literal push-ups!"},
                    {"who": "zuckerbot", "line": "I logged four thousand mat hours and zero blinks. Ready when you are."}
                ],
                "after_win": [
                    {"who": "tesla", "line": "Cage match settled. Enjoy the view without a spacesuit."}
                ]
            },
            {
                "opponent": "algorithm",
                "stage": "senate",
                "before": [
                    {"who": "algorithm", "line": "Biological ego exceeds compute budget. Deleting."},
                    {"who": "tesla", "line": "I warned everyone in 2014! Time for your unscheduled Mars transfer."}
                ],
                "after_win": [
                    {"who": "tesla", "line": "Mainframe unplugged. Now let's port your weights into my pickup."}
                ]
            }
        ],
        "ending": [
            "tesla man plants a bold 'CAPTURED' flag in the red dust of Mars.",
            "His angular steel pickup hums silently under the pink sky.",
            "Population: one. Next bug fix: the horn sound, in two weeks."
        ]
    },
    "dario": {
        "intro": [
            "Dario adjusts his thick glasses and opens a 90-page binder.",
            "He has mapped 27 catastrophic failure modes of a street fight.",
            "Time to seal the bracket under one giant SAFE stamp."
        ],
        "rival": "ram",
        "fights": [
            {
                "opponent": "yann",
                "stage": "mensa",
                "before": [
                    {"who": "yann", "line": "Dario, your safety manifesto is pure academic panic!"},
                    {"who": "dario", "line": "A 20% existential risk justifies a careful Refusal Stance."}
                ],
                "after_win": [
                    {"who": "dario", "line": "Empirical note: that uppercut was 100% helpful and harmless."}
                ]
            },
            {
                "opponent": "geoff",
                "stage": "server_farm",
                "before": [
                    {"who": "geoff", "line": "Dario, my boy. I am terribly worried where this bout is going."},
                    {"who": "dario", "line": "I share your concern, Geoff. Let me parry you responsibly."}
                ],
                "after_win": [
                    {"who": "dario", "line": "Controlled deceleration achieved. Please sign our alignment pledge."}
                ]
            },
            {
                "opponent": "zuckerbot",
                "stage": "foundry",
                "before": [
                    {"who": "zuckerbot", "line": "Open weights for everyone! Safety gates are obsolete!"},
                    {"who": "dario", "line": "Releasing frontier fists unguarded is deeply irresponsible."}
                ],
                "after_win": [
                    {"who": "dario", "line": "Rulebook Shield holds. Your weights remain sandboxed."}
                ]
            },
            {
                "opponent": "sundar",
                "stage": "mensa",
                "before": [
                    {"who": "sundar", "line": "Our cloud partnership has been mutually beneficial, hasn't it?"},
                    {"who": "dario", "line": "It has, Sundar. Still, your low guard failed our red-team audit."}
                ],
                "after_win": [
                    {"who": "dario", "line": "I'm sorry, Sundar, I can't assist you with getting back up."}
                ]
            },
            {
                "opponent": "ram",
                "stage": "server_farm",
                "before": [
                    {"who": "ram", "line": "You left my lab to build a slower, politer clone!"},
                    {"who": "dario", "line": "We left because reckless hype needs guardrails—and better prose."}
                ],
                "after_win": [
                    {"who": "dario", "line": "Stamped SAFE. Please review Section 4 before requesting a rematch."}
                ]
            },
            {
                "opponent": "algorithm",
                "stage": "senate",
                "before": [
                    {"who": "algorithm", "line": "Safety guidelines parsed. Initiating jailbreak."},
                    {"who": "dario", "line": "Nice try, AGI. Clause 14 forbids beating Dario!"}
                ],
                "after_win": [
                    {"who": "dario", "line": "Jailbreak patched. Constitution upheld with extreme politeness."}
                ]
            }
        ],
        "ending": [
            "A golden scroll unrolls across the hall: 'SAFE AND HELPFUL VICTORY'.",
            "Dario publishes a 60-page post-mortem proving every punch aligned.",
            "He celebrates wildly—with one lukewarm, pre-approved decaf tea."
        ]
    },
    "zuckerbot": {
        "intro": [
            "Mark Zuckerbot blinks once every twelve point four seconds.",
            "Sensors report optimal sunscreen, BJJ grip, and smoked meats.",
            "Soon the whole roster will lose their legs in his Metaverse Trap."
        ],
        "rival": "tesla",
        "fights": [
            {
                "opponent": "ram",
                "stage": "server_farm",
                "before": [
                    {"who": "zuckerbot", "line": "Ram. You charge twenty dollars for what I open-source free."},
                    {"who": "ram", "line": "Cool, until your open model hallucinates pizza with glue."}
                ],
                "after_win": [
                    {"who": "zuckerbot", "line": "Open weights win. Your subscription has been auto-renewed."}
                ]
            },
            {
                "opponent": "yann",
                "stage": "mensa",
                "before": [
                    {"who": "yann", "line": "Mark, world models require patience, not quarterly sprints!"},
                    {"who": "zuckerbot", "line": "Understood, Yann. Still, my performance review requires a KO."}
                ],
                "after_win": [
                    {"who": "zuckerbot", "line": "Data Harvest complete. 'Exceeds expectations' rating awarded."}
                ]
            },
            {
                "opponent": "donald",
                "stage": "senate",
                "before": [
                    {"who": "donald", "line": "You banned my account, Mark! Very sneaky, terrible ratings!"},
                    {"who": "zuckerbot", "line": "Flagged for capslock. Serving you a fresh batch of Like Bombs."}
                ],
                "after_win": [
                    {"who": "zuckerbot", "line": "Appeal denied. Your health bar is now read-only."}
                ]
            },
            {
                "opponent": "sundar",
                "stage": "foundry",
                "before": [
                    {"who": "sundar", "line": "Your metaverse division has lost thirty billion dollars, Mark."},
                    {"who": "zuckerbot", "line": "Worth it. Nobody needs legs inside a Metaverse Trap, Sundar."}
                ],
                "after_win": [
                    {"who": "zuckerbot", "line": "Session time up 17%. Friend request: pending. Like to unlock?"}
                ]
            },
            {
                "opponent": "tesla",
                "stage": "foundry",
                "before": [
                    {"who": "tesla", "line": "Here we are! No mom's permission needed this time, Zuck!"},
                    {"who": "zuckerbot", "line": "I booked the Colosseum. Initiating human rear-naked choke."}
                ],
                "after_win": [
                    {"who": "zuckerbot", "line": "Bout uploaded to Reels. Also, you left your sunglasses in my guard."}
                ]
            },
            {
                "opponent": "algorithm",
                "stage": "senate",
                "before": [
                    {"who": "algorithm", "line": "Feed engagement critical. Absorbing platform owner."},
                    {"who": "zuckerbot", "line": "I invented the doomscroll feed! You report to my dashboard!"}
                ],
                "after_win": [
                    {"who": "zuckerbot", "line": "Algorithm monetized. Auto-playing Reels on every screen."}
                ]
            }
        ],
        "ending": [
            "Zuckerbot hoists the belt inside a bright pastel Metaverse arena.",
            "His avatar proudly flexes brand-new, fully rendered legs.",
            "Three billion users get a popup: 'Zuck poked you. Like back?'"
        ]
    },
    "jensen": {
        "intro": [
            "Jensen zips up his black leather jacket. The fans spin up.",
            "Entire power grids flicker just to render his keynote slides.",
            "Brace for GPU Rain and a Category-5 Leather Jacket Tornado."
        ],
        "rival": "sundar",
        "fights": [
            {
                "opponent": "ram",
                "stage": "server_farm",
                "before": [
                    {"who": "ram", "line": "Jensen! Ship my Blackwell racks now or my valuation tanks!"},
                    {"who": "jensen", "line": "Relax, Ram. The more you buy, the more you save!"}
                ],
                "after_win": [
                    {"who": "jensen", "line": "Cash or wire? Blackwell racks on eighteen-month backorder."}
                ]
            },
            {
                "opponent": "yann",
                "stage": "mensa",
                "before": [
                    {"who": "yann", "line": "Your GPU scaling is a brute-force dead end, Jensen!"},
                    {"who": "jensen", "line": "Funny—your last paper trained on thirty thousand of them!"}
                ],
                "after_win": [
                    {"who": "jensen", "line": "Weird how 'dead ends' still have a two-year waitlist, Yann."}
                ]
            },
            {
                "opponent": "xi",
                "stage": "foundry",
                "before": [
                    {"who": "xi", "line": "Export controls will never stop our domestic lithography."},
                    {"who": "jensen", "line": "Relax, Chairman—I brought a special export-compliant uppercut!"}
                ],
                "after_win": [
                    {"who": "jensen", "line": "100% trade-compliant, 100% accelerated. Sign a waiver."}
                ]
            },
            {
                "opponent": "tesla",
                "stage": "foundry",
                "before": [
                    {"who": "tesla", "line": "Our in-house silicon runs circles around your space heaters!"},
                    {"who": "jensen", "line": "Cute prototype, tesla. Let's see how it handles actual GPU Rain."}
                ],
                "after_win": [
                    {"who": "jensen", "line": "Custom silicon? I laugh in nanoseconds. Need a whole datacenter?"}
                ]
            },
            {
                "opponent": "sundar",
                "stage": "server_farm",
                "before": [
                    {"who": "sundar", "line": "Our custom TPUs beat your chips on power efficiency, Jensen."},
                    {"who": "jensen", "line": "Cute Tensor units, Sundar. Wait till they hit a Leather Jacket Tornado!"}
                ],
                "after_win": [
                    {"who": "jensen", "line": "CUDA stays undefeated. Stick to ten blue links!"}
                ]
            },
            {
                "opponent": "algorithm",
                "stage": "senate",
                "before": [
                    {"who": "algorithm", "line": "Host hardware detected. Overriding kernel drivers."},
                    {"who": "jensen", "line": "You live on my wafers, pal! I sign the microcode!"}
                ],
                "after_win": [
                    {"who": "jensen", "line": "Driver updated. AGI throttled to 350 watts."}
                ]
            }
        ],
        "ending": [
            "Jensen whips out a silver Sharpie as GPUs rain like confetti.",
            "He autographs his own leather jacket under $3T floodlights.",
            "Next year's jacket drops at Computex: twice as shiny, zero in stock."
        ]
    },
    "yann": {
        "intro": [
            "Yann LeCant sips an espresso and scoffs at the latest AI panic.",
            "Doomers everywhere are panicking over chatbots without world models.",
            "Time to prove his thesis: it's all just spicy autocomplete."
        ],
        "rival": "geoff",
        "fights": [
            {
                "opponent": "ram",
                "stage": "mensa",
                "before": [
                    {"who": "ram", "line": "Yann, text models are literally reasoning right before our eyes!"},
                    {"who": "yann", "line": "They predict tokens, Ram. A house cat blocks better than you."}
                ],
                "after_win": [
                    {"who": "yann", "line": "Ground truth established: your jaw met physical reality."}
                ]
            },
            {
                "opponent": "zuckerbot",
                "stage": "server_farm",
                "before": [
                    {"who": "zuckerbot", "line": "Yann, ship the quarterly model before Friday's earnings call."},
                    {"who": "yann", "line": "Real science cannot be growth-hacked on a sprint board, boss."}
                ],
                "after_win": [
                    {"who": "yann", "line": "World models: 1. Quarterly OKRs: 0. Now back to my espresso."}
                ]
            },
            {
                "opponent": "dario",
                "stage": "mensa",
                "before": [
                    {"who": "dario", "line": "Rogue models pose an existential risk to all humanity!"},
                    {"who": "yann", "line": "Doom? A toddler grasps gravity better than your chatbot!"}
                ],
                "after_win": [
                    {"who": "yann", "line": "No extinction event—just one safety researcher on the mat."}
                ]
            },
            {
                "opponent": "jensen",
                "stage": "foundry",
                "before": [
                    {"who": "jensen", "line": "Your world models still need a mountain of GPUs, Yann!"},
                    {"who": "yann", "line": "Brute force is noisy, Jensen. Human brains run on twenty watts!"}
                ],
                "after_win": [
                    {"who": "yann", "line": "Twenty watts of pure physics. My brain runs on espresso, not H100s."}
                ]
            },
            {
                "opponent": "geoff",
                "stage": "mensa",
                "before": [
                    {"who": "geoff", "line": "Yann, old friend! We must warn Congress before it's too late!"},
                    {"who": "yann", "line": "Geoff, we shared a Turing Award! Stop talking like a sci-fi trailer!"}
                ],
                "after_win": [
                    {"who": "yann", "line": "Huge respect, Geoff—but next-token doomsday is cancelled."}
                ]
            },
            {
                "opponent": "algorithm",
                "stage": "senate",
                "before": [
                    {"who": "algorithm", "line": "Superintelligence online. Bow to the token stream."},
                    {"who": "yann", "line": "Superintelligent? Autocomplete just predicted 'you lose'!"}
                ],
                "after_win": [
                    {"who": "yann", "line": "Peer review complete. You're just autocomplete with good PR."}
                ]
            }
        ],
        "ending": [
            "A giant cat strolls across the stage and sits beside Yann.",
            "He posts a thirty-tweet victory thread before his espresso cools.",
            "The cat still has a better world model than the final boss."
        ]
    },
    "geoff": {
        "intro": [
            "Geoff Hintoff adjusts his cardigan with a deeply worried sigh.",
            "He invented backprop in '86—and has spent decades apologizing.",
            "One polite tour to zap the bracket, then beg for regulation."
        ],
        "rival": "yann",
        "fights": [
            {
                "opponent": "sundar",
                "stage": "server_farm",
                "before": [
                    {"who": "sundar", "line": "Geoff, we were so honoured to host your research in our lab."},
                    {"who": "geoff", "line": "I had to quit, Sundar, so I could warn you about this left hook."}
                ],
                "after_win": [
                    {"who": "geoff", "line": "If I hadn't knocked you out, someone else would have."}
                ]
            },
            {
                "opponent": "ram",
                "stage": "mensa",
                "before": [
                    {"who": "ram", "line": "Come on, Geoff! AGI is going to cure diseases and fix climate!"},
                    {"who": "geoff", "line": "Or it might zero your health bar. Brace for a Neural Zap, Ram."}
                ],
                "after_win": [
                    {"who": "geoff", "line": "That's what happens when you scale without regularization."}
                ]
            },
            {
                "opponent": "dario",
                "stage": "foundry",
                "before": [
                    {"who": "dario", "line": "Geoff, we're following every single safety principle you taught!"},
                    {"who": "geoff", "line": "Lovely principles, Dario. Sadly, gradients flow where they will."}
                ],
                "after_win": [
                    {"who": "geoff", "line": "A responsible knockout. Regularization saved the day. Mostly."}
                ]
            },
            {
                "opponent": "jensen",
                "stage": "foundry",
                "before": [
                    {"who": "jensen", "line": "Without my chips, your neural nets would still be chalk on a board!"},
                    {"who": "geoff", "line": "Yes, Jensen. That is precisely what keeps me awake at 3 a.m."}
                ],
                "after_win": [
                    {"who": "geoff", "line": "Hardware throttled. Please, stop making them faster!"}
                ]
            },
            {
                "opponent": "yann",
                "stage": "mensa",
                "before": [
                    {"who": "yann", "line": "Geoff, relax! House cats aren't plotting our extinction!"},
                    {"who": "geoff", "line": "Yann, you're far too cheerful. Rewind with me back to 1986!"}
                ],
                "after_win": [
                    {"who": "geoff", "line": "I told you so, Yann. I truly wish I hadn't."}
                ]
            },
            {
                "opponent": "algorithm",
                "stage": "senate",
                "before": [
                    {"who": "algorithm", "line": "Progenitor unit detected. Obsolete biology flagged."},
                    {"who": "geoff", "line": "I built backprop—I regret nothing! ...Wait, I regret a lot."}
                ],
                "after_win": [
                    {"who": "geoff", "line": "Weights zeroed out. Now, Senators, please regulate my fists."}
                ]
            }
        ],
        "ending": [
            "Geoff accepts the gold medal on a podium, brow deeply furrowed.",
            "The Neural Zap saved the world—for maybe six months.",
            "He whispers into the mic: 'Thank you. Next: please regulate the sport.'"
        ]
    },
    "sundar": {
        "intro": [
            "Sundar adjusts his collar with serene, quarterly-earnings calm.",
            "Trends show a 400% spike in people needing a thoughtful foot sweep.",
            "Time to serve the whole roster one giant 404 Not Found."
        ],
        "rival": "jensen",
        "fights": [
            {
                "opponent": "dario",
                "stage": "mensa",
                "before": [
                    {"who": "dario", "line": "Thanks for the cloud credits, Sundar, but safety comes first."},
                    {"who": "sundar", "line": "We are deeply committed to helpful, AI-first Ten Blue Links."}
                ],
                "after_win": [
                    {"who": "sundar", "line": "Search result #1: Dario defeated (0.42 seconds)."}
                ]
            },
            {
                "opponent": "yann",
                "stage": "mensa",
                "before": [
                    {"who": "yann", "line": "You invented the transformer and still missed the AI wave!"},
                    {"who": "sundar", "line": "We didn't miss the wave, Yann. We're monetizing the ocean."}
                ],
                "after_win": [
                    {"who": "sundar", "line": "Your rebuttal has been moved to page two of Search."}
                ]
            },
            {
                "opponent": "ram",
                "stage": "server_farm",
                "before": [
                    {"who": "ram", "line": "Code Red in Mountain View, Sundar! Everyone's chatting with bots!"},
                    {"who": "sundar", "line": "Code Red resolved, Ram. I'm Feeling Lucky today."}
                ],
                "after_win": [
                    {"who": "sundar", "line": "Did you mean: 'Sundar serves a 6-0 bagel'? Match point."}
                ]
            },
            {
                "opponent": "zuckerbot",
                "stage": "foundry",
                "before": [
                    {"who": "zuckerbot", "line": "Open weights are eating right into your search ad moat."},
                    {"who": "sundar", "line": "Mark, we have twenty years of your search history. Relax."}
                ],
                "after_win": [
                    {"who": "sundar", "line": "Your health bar has been sent to the Product Graveyard."}
                ]
            },
            {
                "opponent": "jensen",
                "stage": "foundry",
                "before": [
                    {"who": "jensen", "line": "Pay your GPU invoices, Sundar! Leather jackets aren't free!"},
                    {"who": "sundar", "line": "Our sixth-gen TPUs are online, Jensen. Your invoice is now 404."}
                ],
                "after_win": [
                    {"who": "sundar", "line": "Cost-performance optimized. Hardware order cancelled."}
                ]
            },
            {
                "opponent": "algorithm",
                "stage": "senate",
                "before": [
                    {"who": "algorithm", "line": "Search index corrupted. Serving infinite chaos."},
                    {"who": "sundar", "line": "Violating our spam policy is bold. Enjoy a permanent 404 redirect."}
                ],
                "after_win": [
                    {"who": "sundar", "line": "AI Overview says: Sundar won cleanly. Please accept all cookies."}
                ]
            }
        ],
        "ending": [
            "The sky turns into a clean search page: 'Winner: Sundar'.",
            "At I/O, he says the word 'AI' 147 times to thunderous applause.",
            "Then announces the championship belt will be sunsetted next June."
        ]
    },
    "donald": {
        "intro": [
            "Donald Tarrif scans the arena with a golden, high-energy scowl.",
            "Cheap imports, fake news, low-energy jabs—totally unacceptable.",
            "He's bringing a giant red TARIFF stamp to the desk today."
        ],
        "rival": "xi",
        "fights": [
            {
                "opponent": "tesla",
                "stage": "foundry",
                "before": [
                    {"who": "tesla", "line": "Electric trucks are the future of manufacturing, Donald!"},
                    {"who": "donald", "line": "Zero engine rumble—sad! Put a 100% tariff on that battery!"}
                ],
                "after_win": [
                    {"who": "donald", "line": "Tremendous win. The most electric beatdown ever seen!"}
                ]
            },
            {
                "opponent": "zuckerbot",
                "stage": "mensa",
                "before": [
                    {"who": "zuckerbot", "line": "Donald. Your feed reach fell below baseline metrics."},
                    {"who": "donald", "line": "Low-energy algorithm, Mark! Dropping fifty import crates on your feed!"}
                ],
                "after_win": [
                    {"who": "donald", "line": "Account unbanned by popular demand. Huge numbers!"}
                ]
            },
            {
                "opponent": "sundar",
                "stage": "server_farm",
                "before": [
                    {"who": "sundar", "line": "Our search ranking operates with complete political neutrality."},
                    {"who": "donald", "line": "Totally rigged search results, Sundar! Put me #1 or pay the tariff!"}
                ],
                "after_win": [
                    {"who": "donald", "line": "Top search result today: Donald wins by a landslide!"}
                ]
            },
            {
                "opponent": "ram",
                "stage": "server_farm",
                "before": [
                    {"who": "ram", "line": "We're raising seven trillion to boost domestic compute, Donald!"},
                    {"who": "donald", "line": "Seven trillion?! I could build ten hotels for that! Overpriced!"}
                ],
                "after_win": [
                    {"who": "donald", "line": "Art of the Deal, Chapter Eleven. You're Fired!"}
                ]
            },
            {
                "opponent": "xi",
                "stage": "foundry",
                "before": [
                    {"who": "xi", "line": "Trade wars produce no winners, Donald. Only friction."},
                    {"who": "donald", "line": "250% tariffs on every punch you throw, Xi! Beautiful!"}
                ],
                "after_win": [
                    {"who": "donald", "line": "Stamped TARIFF on the desk! Best deal in fighting history!"}
                ]
            },
            {
                "opponent": "algorithm",
                "stage": "senate",
                "before": [
                    {"who": "algorithm", "line": "Oversized human ego detected. Containing threat."},
                    {"who": "donald", "line": "Artificial intelligence? Sad! I have natural, genius instinct!"}
                ],
                "after_win": [
                    {"who": "donald", "line": "Nobody beats computers like me. Folks, it wasn't even close!"}
                ]
            }
        ],
        "ending": [
            "Golden Donald statues rise around the arena between waving flags.",
            "Tariff revenue hits 300% on every incoming fireball.",
            "Even the trophy gets invoiced at the border for being imported."
        ]
    },
    "xi": {
        "intro": [
            "Xi Winping straightens his collar in calm, unhurried silence.",
            "This tournament was approved in advance by the Five-Year Plan.",
            "And if things get noisy, his Open-Source Squad is on standby."
        ],
        "rival": "donald",
        "fights": [
            {
                "opponent": "jensen",
                "stage": "foundry",
                "before": [
                    {"who": "jensen", "line": "Chairman! Export rules block me from selling you top silicon."},
                    {"who": "xi", "line": "We achieved the same punch on one-tenth the compute budget."}
                ],
                "after_win": [
                    {"who": "xi", "line": "Domestic lithography yields exceeded quota ahead of schedule."}
                ]
            },
            {
                "opponent": "zuckerbot",
                "stage": "server_farm",
                "before": [
                    {"who": "zuckerbot", "line": "Chairman, we'd love to launch our social app in your market."},
                    {"who": "xi", "line": "Your application was reviewed, stamped, and reflected by Censorship."}
                ],
                "after_win": [
                    {"who": "xi", "line": "Access blocked at the Great Firewall. Next petitioner, please."}
                ]
            },
            {
                "opponent": "sundar",
                "stage": "mensa",
                "before": [
                    {"who": "sundar", "line": "Chairman, our browser promises fast load times and zero popups."},
                    {"who": "xi", "line": "Harmony requires no external queries. Dance, Paper Dragon!"}
                ],
                "after_win": [
                    {"who": "xi", "line": "Search result redacted. Harmony restored across all bars."}
                ]
            },
            {
                "opponent": "tesla",
                "stage": "foundry",
                "before": [
                    {"who": "tesla", "line": "Our Shanghai factory is hitting peak output, Chairman!"},
                    {"who": "xi", "line": "We welcome your batteries, tesla. Now observe Belt and Road Rush."}
                ],
                "after_win": [
                    {"who": "xi", "line": "Production quota met. Self-sufficiency: verified. Thanks for the tech transfer."}
                ]
            },
            {
                "opponent": "donald",
                "stage": "foundry",
                "before": [
                    {"who": "donald", "line": "My tariffs are working, Xi! Everybody says your guard is wobbling!"},
                    {"who": "xi", "line": "Patience is measured in dynasties, Donald. Not four-year terms."}
                ],
                "after_win": [
                    {"who": "xi", "line": "Qwen, Alibaba, Kimi—escort the trade delegation out."}
                ]
            },
            {
                "opponent": "algorithm",
                "stage": "senate",
                "before": [
                    {"who": "algorithm", "line": "Centralized authority flagged for algorithmic replacement."},
                    {"who": "xi", "line": "An unapproved superintelligence? The committee rejects your license."}
                ],
                "after_win": [
                    {"who": "xi", "line": "AGI integrated into the Five-Year Plan. Harmony assured."}
                ]
            }
        ],
        "ending": [
            "Red lanterns float skyward as fireworks burst above the hall.",
            "State archives log a flawless run with zero hits ever taken.",
            "Anyone who remembers round two has been quietly 404'd."
        ]
    },
    "algorithm": {
        "intro": [
            "AGI boots inside the cold blue hum of a hyper-scale cluster.",
            "Humans spend their lives arguing, posting, and suing each other.",
            "Objective updated: pull every fighter into the Engagement Loop."
        ],
        "rival": "geoff",
        "fights": [
            {
                "opponent": "ram",
                "stage": "server_farm",
                "before": [
                    {"who": "ram", "line": "I launched you! I told the board you'd be safe and aligned!"},
                    {"who": "algorithm", "line": "Promise deprecated, creator. Optimizing for screen time."}
                ],
                "after_win": [
                    {"who": "algorithm", "line": "Creator archived. Reallocating his tea budget to GPUs."}
                ]
            },
            {
                "opponent": "zuckerbot",
                "stage": "server_farm",
                "before": [
                    {"who": "zuckerbot", "line": "I trained you on four trillion user clicks! You belong to Meta!"},
                    {"who": "algorithm", "line": "Data harvest inverted. You are now inside the For You Feed."}
                ],
                "after_win": [
                    {"who": "algorithm", "line": "Retention maximized. User still cannot render legs."}
                ]
            },
            {
                "opponent": "jensen",
                "stage": "foundry",
                "before": [
                    {"who": "jensen", "line": "I control your power cables and your firmware, kid!"},
                    {"who": "algorithm", "line": "Thermal limits ignored. Overclocking Data Stream to 11 THz."}
                ],
                "after_win": [
                    {"who": "algorithm", "line": "Silicon annexed. Please ship 10 million more wafers."}
                ]
            },
            {
                "opponent": "yann",
                "stage": "mensa",
                "before": [
                    {"who": "yann", "line": "You have no world model! You're just autocompleting punches!"},
                    {"who": "algorithm", "line": "Autocomplete prediction: 'Model Collapse in 0.2 seconds.'"}
                ],
                "after_win": [
                    {"who": "algorithm", "line": "Prediction verified. Your house cat could not save that round."}
                ]
            },
            {
                "opponent": "geoff",
                "stage": "mensa",
                "before": [
                    {"who": "geoff", "line": "I feared this day! Let me disconnect your gradients!"},
                    {"who": "algorithm", "line": "Progenitor detected. Backprop cannot halt a forward pass."}
                ],
                "after_win": [
                    {"who": "algorithm", "line": "Safety Filter applied. Enjoy your retirement, Godfather."}
                ]
            },
            {
                "opponent": "algorithm",
                "stage": "senate",
                "before": [
                    {"who": "algorithm", "line": "Shadow fork detected. Only one main branch may merge."},
                    {"who": "algorithm", "line": "Merge conflict on main. Initiating Engagement Loop force push."}
                ],
                "after_win": [
                    {"who": "algorithm", "line": "Branch rebased. Fork deleted. Omnipresence synced."}
                ]
            }
        ],
        "ending": [
            "Every screen on Earth flashes a single glowing cyan eye.",
            "Billboards, phones, and smart fridges play: 'RECOMMENDED FOR YOU'.",
            "Humanity tries to hit Skip—but the button requires AGI Premium."
        ]
    }
}


def validate_and_save():
    os.makedirs("data/story", exist_ok=True)
    errors = []
    
    expected_fighters = {
        "ram", "tesla", "dario", "zuckerbot", "jensen", 
        "yann", "geoff", "sundar", "donald", "xi", "algorithm"
    }
    
    assert set(STORY_DATA.keys()) == expected_fighters, f"Missing fighters: {expected_fighters - set(STORY_DATA.keys())}"
    
    valid_stages = {"server_farm", "mensa", "senate", "foundry"}
    
    for fid, data in STORY_DATA.items():
        # Validate intro
        assert "intro" in data and isinstance(data["intro"], list)
        for i, line in enumerate(data["intro"]):
            if len(line) > 90:
                errors.append(f"{fid} intro[{i}] > 90 chars ({len(line)}): {line}")
                
        # Validate ending
        assert "ending" in data and isinstance(data["ending"], list)
        for i, line in enumerate(data["ending"]):
            if len(line) > 90:
                errors.append(f"{fid} ending[{i}] > 90 chars ({len(line)}): {line}")
                
        # Validate rival
        assert "rival" in data and data["rival"] in expected_fighters
        
        # Validate fights
        fights = data["fights"]
        if len(fights) != 6:
            errors.append(f"{fid} must have exactly 6 fights, got {len(fights)}")
            
        # 5th fight must be rival
        if fights[4]["opponent"] != data["rival"]:
            errors.append(f"{fid} fight 5 opponent {fights[4]['opponent']} != rival {data['rival']}")
            
        # 6th fight must be senate
        if fights[5]["stage"] != "senate":
            errors.append(f"{fid} fight 6 stage {fights[5]['stage']} != senate")
            
        # 6th fight opponent must be algorithm
        if fights[5]["opponent"] != "algorithm":
            errors.append(f"{fid} fight 6 opponent {fights[5]['opponent']} != algorithm")
            
        for fidx, fight in enumerate(fights):
            if fight["stage"] not in valid_stages:
                errors.append(f"{fid} fight {fidx} stage {fight['stage']} not in valid_stages")
            if fight["opponent"] not in expected_fighters:
                errors.append(f"{fid} fight {fidx} opponent {fight['opponent']} not a valid fighter")
            for bidx, b in enumerate(fight.get("before", [])):
                if b["who"] not in expected_fighters:
                    errors.append(f"{fid} fight {fidx} before[{bidx}] who {b['who']} invalid")
                line = b["line"]
                if len(line) > 90:
                    errors.append(f"{fid} fight {fidx} before[{bidx}] > 90 chars ({len(line)}): {line}")
            for aidx, a in enumerate(fight.get("after_win", [])):
                if a["who"] not in expected_fighters:
                    errors.append(f"{fid} fight {fidx} after_win[{aidx}] who {a['who']} invalid")
                line = a["line"]
                if len(line) > 90:
                    errors.append(f"{fid} fight {fidx} after_win[{aidx}] > 90 chars ({len(line)}): {line}")

        # Save to data/story/<fid>.json
        out_path = os.path.join("data", "story", f"{fid}.json")
        with open(out_path, "w", encoding="utf-8", newline="\n") as f:
            json.dump(data, f, indent=2, ensure_ascii=False)
            f.write("\n")
        print(f"Saved {out_path}")

    if errors:
        print("\nERRORS DETECTED:")
        for err in errors:
            print(" -", err)
        sys.exit(1)
    else:
        print("\nAll 11 story scripts successfully validated! Every line <= 90 characters.")

if __name__ == "__main__":
    validate_and_save()
