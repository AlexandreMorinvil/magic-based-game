# Elemental Combat Game

A 3D elemental combat game made with **Godot 4.5.1** (GDScript, Compatibility renderer, runs on
desktop and in the browser). Players fight by physically manipulating elements: tearing chunks of
earth out of the ground, holding them, moving them and launching them.

The arena is made of matter, not props: the floor, the cliffs, the platform, the columns, everything
solid can be dug into, pulled apart and broken, and every change stays until the arena is reset. Rock
that sticks out of the ground (a column, a boulder, a step) can be cut free whole and lifted, as far as
the earth bender's mastery allows.

Water lies on that terrain and follows it: a pond, a stone cistern above a dry channel, a rock pool.
It flows downhill, makes waves, pours into the holes you dig and out of the walls you break, and its
amount never changes. It can be bent: switch to water (Tab), draw it out of a pond into a ball you
hold in front of you, and throw it. Shake it too fast and it lags behind your control, but what you
hold is never lost.

Rock breaks when it is smashed: a long rock snaps in two, a hard blow shatters a rock into pieces
you can pick up again, a softer one only dents and cracks it, heavy rocks crater the ground, and a
big enough blow snaps a column. Soil, stone, dressed stone and cliff rock each break their own way.

Getting around is fast and chains without pauses: a dash that is also a dodge and carries on into a
sprint, climbing over ledges, a second jump in the air, a glide, and a slam down from the air whose shockwave knocks things away. Bending is done on the move.

- Long-term vision: [`docs/game_design.md`](docs/game_design.md)
- Current milestone brief: [`docs/milestone_1.md`](docs/milestone_1.md)
- How the code is organised and why: [`docs/architecture.md`](docs/architecture.md)

## Status

**Milestone 1 (earth combat prototype), Stage 2 of 3 done, plus the terrain step, big rocks, water, movement and breaking.**

| Stage | Content | State |
| --- | --- | --- |
| 1. Foundation | Project setup, arena, third-person controller, camera, reset key | Done |
| 2. First ability | Magic and ability system, rock extraction and manipulation, training dummy | Done |
| Terrain | The whole arena is matter: real holes, digging down to bedrock, chunks from any surface, collapse, nothing vanishes | Done |
| Big rocks | Cut rock that sticks out of the ground free and lift it whole; charge time, weight limit and energy drain set by mastery | Done |
| Water | Water lying on the terrain (pond, cistern, rock pool) that flows, makes waves and splashes, follows the terrain as it is dug, lets you wade and swim, and never gains or loses a drop | Done |
| Water bending | Switch between earth and water (Tab); draw water out of a pond (or from around you), hold it in a control field (it lags when shaken, and never loses water), take hold of water in the air, throw it | Done (to tune) |
| Movement | Dash and dodge, sprint, ledges, air jump, glide, slam, stamina; bending on the move | Done |
| Breaking | Rocks crack, dent, split and shatter under blows depending on their matter, size, shape and earlier cracks; craters in the ground; columns and outcrops snap; nothing lost; reusable by any magic | Done |
| Dummy bending | The training dummy throws rocks and water at you (small, large or both; a pause-menu setting); water meeting water splashes and merges instead of passing through | Done (to tune) |
| 3. Complete milestone | Earth wall, pillar, HUD and feedback polish, sound hooks, web export | Next |

## Running the game

1. Install **Godot 4.5.1** (the standard build; the .NET build is not needed). No plugins or asset packs are used.
2. In the Project Manager choose **Import**, select this folder's `project.godot`, then **Import & Edit**.
3. Press **F5** (or the ▶ button) to run.
4. **Click inside the game window** to capture the mouse and start playing. **Esc** pauses and frees the mouse.

The pause screen lists the controls and has a mouse sensitivity slider and an invert-Y option (saved
between sessions in `user://settings.cfg`), and sets what the training dummy does (see "The training
dummy fights back" below).

## Controls

Every control except mouse look is an action in **Project Settings → Input Map**, so it can be
remapped there; the in-game controls panel and hints always show the current bindings. Movement keys
use physical key positions, so they stay in the same place on AZERTY and other layouts.

| Action | Default |
| --- | --- |
| Move | W A S D (or arrow keys) |
| **Dash**, which is also a dodge (with no direction held: a step back) | Shift |
| **Sprint** (keep holding after the dash) | Shift (hold) |
| **Climb over a ledge** (sprint or dash into it) | Shift |
| Jump (hold for a higher jump, tap for a hop); **again in the air** | Space |
| **Glide** (hold a jump pressed in the air) | Space (hold) |
| **Slam** down from the air | C |
| Look and aim | Mouse |
| **Switch element** (earth ↔ water; the HUD shows which, and what Tab switches to) | Tab |
| **Pick a technique** of the element in hand (the hotbar under the abilities; water: 1 Ball, 2 Wall, 3 Wave; earth has none yet) | 1 - 9 |
| **Rock: tear a chunk of earth out** of the floor, a wall, a cliff, a column... (click: it comes out at once) | Left mouse |
| **Rock: tear out and throw in one motion** (keep holding on plain earth, let go to throw) | Left mouse (hold) |
| **Rock: size of the chunk** (while aiming at earth) | Mouse wheel |
| **Rock: cut a rock sticking out of the ground free and lift it whole** (hold; a short click tears a chunk out of it instead) | Left mouse (hold) |
| **Rock: raise or lower the cut** (while cutting free) | Mouse wheel |
| **Rock: throw** (click; hold first to charge a faster throw) | Left mouse |
| **Rock: grab a loose rock** (aim at it and click, even mid-air; hold for a heavy one) | Left mouse |
| **Rock: drop it** | Right mouse |
| **Rock: push it away / pull it closer** (while holding it) | Mouse wheel |
| **Rock: turn it** around any axis (hold, then move the mouse; the view stays still) · **roll it** with the wheel · tap to **square it up** | X (hold) |
| **Water: draw water out** of a pond, the cistern, a puddle (aim at it and click; standing in water, it comes from around you) | Left mouse |
| **Water: how much to draw** (while aiming at water) | Mouse wheel |
| **Water: take hold of water in the air** (aim at it and click) | Left mouse |
| **Water: throw** (click; hold first to charge a faster throw) | Left mouse |
| **Water: let go of it** | Right mouse |
| **Water: push it away / pull it closer** (while holding it) | Mouse wheel |
| Reset the arena | R |
| Show or hide the controls panel | H (or F1) |
| Debug info (FPS, speed, draw calls, renderer, physics engine, water) | F3 |
| Test: hit yourself (10 damage, knockback) | K |
| Test: change the mastery level (1 → 2 → 3 → 4 → 1; earth and water share it) | M |
| Pause and free the mouse | Esc |

## What to test

### Movement

The moves chain into each other and each keeps the momentum of the last. The green bar under the
health is **stamina**: it pays for dashes and gliding, and comes back on the ground after a
short pause (it flashes red when a move is refused for lack of it). Running and sprinting are free.
F3 shows the current move, the speed and the stamina.

1. **Run and sprint.** You run by default (6.5 m/s). Tap Shift to dash; keep it held and the dash
   carries straight on into a sprint (11 m/s). Running turns on the spot; a sprint carves its turns and
   keeps its speed through them, and the body banks into them. The 2 m grid on the floor helps judge
   speed.
2. **Dash and dodge.** Shift with a direction held: a burst of nearly 4 m in a fifth of a second, on
   the ground or once per stay in the air (level: gravity waits). With no direction held it is a
   shorter step back, still facing forward. For its first quarter of a second a dash is a **dodge**:
   hits pass through you ("Dodge" pops up). Try it with K (the test hit): dash, then K at once. Five
   dashes empty the stamina bar.
3. **Jumps.** Hold Space for a full jump (~1.5 m) or tap it for a hop; jump **again in the air** (a
   somersault, and it turns your travel where you steer). Jump during a dash for a **long jump** that
   keeps the dash's speed. Jumps still work just after leaving a ledge, and one pressed just before
   landing happens on landing.
4. **Glide.** Hold a jump that you pressed in the air (the second jump, or a third press): the fall
   becomes a slow descent that carries you forward at 9 m/s, for as long as the stamina lasts. Let go
   to drop. Try it from the top of a column or a cliff.
5. **Ledges.** A jump at a ledge too high to jump onto (the 2 m platform) grabs it and pulls you up.
   Sprinting at a ledge up to 1.9 m climbs it without a jump (the steps, the cover walls, the rim of a
   pit you dug), and small ledges (under 0.45 m) are stepped onto without breaking stride. The cliff tops can be stood on and walked along;
   the invisible boundary is a few metres behind their edge.
6. **Slam.** In the air, at least 1.5 m up, press C: a beat hanging, then a dive straight down. The
   landing sends out a shockwave that hurts and knocks back the dummy and throws loose rocks, stronger
   and wider the higher you fell from (jump off a cliff next to the dummy). A dash cuts the short
   recovery.
7. **Chains worth trying.** Dash → jump → jump again → glide. Jump at the platform → over its edge →
   off the far side → glide → slam.
8. **Bending on the move.** Tearing a chunk out and charging a throw no longer slow you; only the
   weight of what you carry does. Keep the click held on plain earth and the chunk is torn out and the
   throw wound up at once: let go to throw it where you aim, without stopping. While sprinting or in a
   dash your body faces where it goes; otherwise, holding a rock, it faces where you aim.
9. **Terrain:** walk up the ramp onto the 2 m platform (north-west); jump up the steps of 0.6, 1.2,
    1.8 and 2.4 m (north-east).
10. **Camera:** orbit with the mouse; back into the cliffs or the platform and the camera pulls in
    instead of going through them. The view widens and the camera drops back a little in a sprint,
    kicks wider for a dash, keeps up with climbs and dives, and dips on a landing.
11. **Damage:** press K to hit yourself (health bar, flash, knockback, camera shake). Ten hits defeat
    you and you respawn after 2 seconds. A long fall is a hard landing (dust, a thud) but costs nothing.

### Rock extraction and manipulation (Stage 2)

1. **Tear a chunk out.** Aim at the floor: an orange square marks the block of earth you will take (red
   with a reason such as "Too close" when you can't), and the hint says how many kilograms it is. Click: the
   block is torn out at once and bursts out of its pit with a dry boom (a blast of dust and chips, a jolt of
   the camera, a thump), then floats to you. On the floor one of its sides faces you; on a wall its sides are
   level. The mouse wheel sets the size before you click: the default is a block of about 50 kg; wheel down
   for a small one of about 10 kg, up for a 150 kg one that costs more energy, follows your aim slowly and
   slows you down. The burst gives every chunk the same energy, so light chunks snap out in a few hundredths
   of a second and heavy ones heave out with more inertia (the biggest takes about 0.14 s, and keeps rising
   a little after it clears the pit). The chunk is the floor itself: its top still carries the painted
   grid.
2. **Move it.** Look around: the rock follows your aim. The mouse wheel pushes it away or pulls it closer.
   **Turn it:** hold X and the mouse turns the rock instead of the view (sideways: around the vertical; up and
   down: tipped towards or away from you) and the wheel rolls it; let go of X to look around again. It stays
   turned the way you left it while you carry it. A quick tap of X squares it up (the nearest quarter turn of
   how it lay in the ground). The same grip turns it as moves it, so a heavy rock turns slowly.
   You can run, sprint, dash, jump, glide and climb while holding it. It is a physical object: it bumps into walls and the dummy
   (swing it into the dummy for a light hit).
3. **Throw it.** Click to throw it where the crosshair points; it flies in an arc and then gravity and
   collisions take over. Hold the button before releasing to charge a faster throw (the rock pulls back and
   trembles). Heavy rocks fly slower but carry more momentum.
4. **Hit the dummy** in the middle of the arena. Damage and knockback depend on mass and speed: a small quick
   rock does ~7 damage and barely moves it; a charged throw pushes it further; a big boulder does ~35 and
   knocks it several metres. Damage numbers pop up and its health bar drops. After being knocked away it
   hops back to its post. At 0 health it collapses and respawns.
5. **Reuse rocks.** Aim at a loose rock (it gets a white outline) and click to grab it again, even one still
   flying. Right-click drops the rock you hold.
6. **Energy** (orange bar under health) pays for tearing rocks out, grabbing them and charged throws; it
   regenerates after a short pause.
7. **Reset** with R: removes the rocks, restores the terrain, and puts you and the dummy back at full health.

### The arena is matter (terrain step)

1. **Real holes.** Look into the hole a chunk left: a square pit with straight walls, the chunk's shape, as
   deep as the chunk was. Walk into it; throw rocks into it. Holes stay until you reset.
2. **Dig.** Stand a step back from a pit and pull again from its bottom (from beside it you see the far half
   of the bottom, past the near wall): it gets deeper. The top 1.4 m is
   brown soil; below it is grey stone, which is heavier (the hint shows more kilograms for the same
   size). At 5.4 m you reach dark bedrock: "Bedrock is too hard to pull".
3. **You get what is there.** The chunk is the matter the gripped region really holds. Pull from the edge
   of a hole, the top of a thin cover wall or the corner of a step and you get less, so a lighter rock.
   Where there is too little, the hint says "Not enough earth here".
4. **Any surface.** Pull chunks out of the platform's side, the steps, the ramp, the cover walls, the
   columns and the cliff faces (the invisible boundary doesn't block the crosshair). They come out towards
   you and keep their material: cut stone, reddish cliff rock.
5. **Collapse.** Take enough out of the base of a column (pull chunks from all around it, near the floor)
   and the part above has nothing holding it up: it breaks off as one rock and topples, and can crush the
   dummy. At almost two tonnes it takes a hold of the button to lift (see "Big rocks" below); at mastery 1
   it is too heavy ("Too heavy to lift"). Cut under a cover wall and it drops the same way.
6. **Nothing vanishes.** Rocks stay where they land. Beyond 20 rocks, the oldest one lying still settles
   back into the ground where it lies (a puff of dust, then a mound you can dig again), so the matter is
   never lost. Only crumbs of less than 15 litres turn to dust.

### Big rocks: cut free and lifted whole

Rock that sticks out of the ground can be taken whole: the columns (~2.1 t), the steps (300 kg to
1.2 t), the cover walls (~470 kg), the platform with its ramp (~24 t), and four natural outcrops: a
half-sunk boulder west of the ring (~490 kg), a big rounded tor north-east (~3 t), a leaning spire
north (~850 kg) and a slab standing on edge south-east (~375 kg). The cliffs and the open floor are
too big to be taken whole.

1. **Aim at one.** Besides the usual square (the chunk a click tears out), a faint outline traces the
   whole rock, and the hint offers "hold Left Mouse to lift it whole (2.1 t)". If it is beyond your
   strength the outline is red and the hint says so ("Too heavy to lift whole (3.0 t, you can lift
   2.5 t)").
2. **Click or hold.** A short click still tears a chunk out of it. Holding the button past a quarter of
   a second starts cutting the whole of it free: its edges light up, a bright line marks the cut (level
   with the ground where it stands), and a glow climbs from the cut to its top as the charge fills (also
   shown on the crosshair). The rock trembles, dust trickles from the cut, the ground rumbles and you move
   slowly. Letting go before the end cancels it, at no cost.
3. **The charge depends on its weight and your strength.** Rock up to 300 kg comes almost at once; a
   column takes about 2 s at mastery 2, the heaviest you can lift about 2.4 s.
4. **Take only the top.** While cutting, the mouse wheel raises (or lowers) the cut a third of a metre per
   notch: only the part above comes free, and the stump stays.
5. **It comes free** with a deep crack and a blast of dust: a real piece of the terrain, weighing what was
   shown, leaving a flat cut (flush with the floor for a column). It heaves up where it stood, then comes
   to you: big rock floats to your left so it doesn't hide the crosshair, and the camera steps back.
6. **Holding heavy rock is an effort.** Above 300 kg (more at higher mastery) it slows you down, energy
   drains while you hold it and doesn't come back, and when the bar is empty it slips from your grip.
   Thrown, it flies slowly but hits very hard.
7. **Loose heavy rock** (a column you dropped, one that toppled) is lifted the same way: hold the button.
8. **Mastery.** Press M to change the earth mastery level (shown under the energy bar):

   | Mastery | Lifts up to | Lifted at once (no charge, no drain) | What it opens up |
   | --- | --- | --- | --- |
   | 1 | 600 kg | 300 kg | the slab, the boulder, cover walls, small steps |
   | 2 (start) | 2.5 t | 300 kg | columns, the spire, every step |
   | 3 | 10 t | 1.2 t | the tor; a column comes in 0.6 s |
   | 4 | 30 t | 3.6 t | the platform; a column comes at once |

9. **You can't cut free what you stand on** ("You're standing on it"): try it on the platform at mastery 4.

### Breaking rocks and denting the ground

How hard a knock is depends on the speeds and the weights; what it does depends on the matter. Of two
things knocking together, the one that gives more takes more of the blow: a clod of soil takes most of
it against stone, the ground takes most of it from a stone thrown at soil.

1. **Smash a rock on a rock.** Tear a chunk out and drop it on the floor, tear out another and throw it
   at the first (aiming at a loose rock throws straight at its middle). A plain throw usually cracks and
   dents them (a small dent and a crunch where they met), sometimes splits one; a charged throw shatters
   both into pieces, with a crack of stone or a burst of crumbling earth. Hit a cracked rock again and it
   breaks sooner: cracks add up.
2. **Long rocks snap.** A long, thin rock struck across its length breaks in two across it far sooner than
   a compact one; struck end-on, it splits along its length. Cut a cover wall free and throw it hard
   (charged) at the platform's side or a cliff: it snaps in two. Into soft soil it only digs in.
3. **The matter matters.** Soil (the brown top layer) breaks easily into a few clods and throws up dust;
   grey stone (dig deeper) is strong and flies into many sharp pieces once it goes; cut stone (the
   platform, steps, walls, columns) splits square; reddish cliff rock is the toughest. Each rock also has
   its own hidden flaws, so the same throw breaks one and not another.
4. **Crush a rock.** Lift a heavy rock (the tor, a column) and drop it, or throw it, on a chunk lying on
   the ground: the chunk is crushed between it and the ground and shatters, and the heavy rock goes on
   through to the ground.
5. **The pieces are rocks.** Grab them, throw them, break them again. They weigh exactly what the rock
   weighed between them, and settle back into the ground like any rock when there are too many. Holding
   a rock that breaks (smash it into something), you keep holding its biggest piece.
6. **Craters.** A heavy rock landing on soil leaves a crater with a low rim of the earth it pushed aside
   (the tor dropped from a height digs one about 30 cm deep; look at it from above). Stone dents far less,
   bedrock not at all. The ground keeps all its matter.
7. **Snap the scenery.** Throw a heavy rock hard into a column, the spire, a step or a cover wall: a big
   enough blow snaps the part above where it struck, which topples away as a rock. Tall, thin things go
   first.

### Water

There are no new controls yet: the water reacts to what earth magic and bodies do to it. Press F3 to
watch it: the total volume of water in the arena (77.22 m³), how many tiles of it are moving, and what
it costs per frame.

1. **The pond**, south-west (from the start, turn left and look behind you): clear at its edges, dark
   in the middle (1.6 m deep), small ripples, the sun glinting, a broken line of foam along the shore.
   Still water costs nothing: F3 says "0 tiles moving".
2. **Throw a rock in.** It splashes (a plume and a ring of spray, a plop or a heavy splash), small
   rings spread from where it went in (water thrown or poured in makes them too), it sends waves out that bounce off the banks, and sinks slowly to the bottom: the water holds it up and
   slows it down. Lying there, it pushes the water aside: the pond rises by what it displaces. About
   8 seconds later the pond is still again.
3. **Wade and swim.** Walk in from the shore: you slow down as the water gets deeper, and you push
   waves in front of you. In the middle you swim with your head out of the water (Space kicks you up,
   enough to climb out onto a low bank). Jump in from the bank for a splash. The camera never goes
   under the surface.
4. **Dig beside the pond.** Tear chunks out of its bank: the water pours into the hole and the pond
   goes down a little. Aim at the pond: the target is its bed, under the water. A chunk pulled out of
   the bed bursts out of the water with a splash, and the water fills the hole it left.
5. **The cistern**, west, beside the column: a stone tank full of water. The lighter, earth-coloured
   block in the middle of its south wall is a plug of soil, and a dry channel runs from it down to the
   pond. Stand in front of it and tear a chunk out of the plug about half-way up: the water pours out
   through the hole (even with the top of the wall still over it), foaming, fills the ditch, floods the
   floor around and runs down the channel into the pond, its ripples and foam drifting along with it.
   Or hold the button on the cistern to cut the
   whole of it free (1.7 t, mastery 2): it takes its water with it, and the water is real water in it.
   Carried calmly it hardly spills; swing it hard or stop it short and a wave slops over the side; tip
   it and it pours out over its low side; turned over, it empties. It stays open: walk into it and
   wade (the water rises round you, and you leave a wake), jump in and splash, drop a stone in and
   watch the level rise and the waves run from wall to wall. Tab to water and you can draw water out
   of it.
6. **The rock pool**, north-east, past the tor: a small, shallow one.
7. **The lake**, north, along the cliffs behind the jump steps, with a round end east of them: about
   550 m³, 4.4 m deep in the middle, its surface 0.7 m below the floor. Wade in off its gentle bank and
   swim once it gets deep (your head stays out). It is where the biggest water bending draws from.
8. **Nothing is lost.** Whatever you do, the total in F3 doesn't change: water that leaves a pond is in
   a hole, the channel or a puddle. R puts every drop back where it was.

### Water bending

Press **Tab** to switch to water (the bar turns blue, the HUD says "Water", and "Tab Earth" shows what
Tab switches back to). F3 shows the water in the air and what it costs. The number keys pick a
technique in the hotbar under the abilities: **1 Ball** and **2 Wall** draw the amount the wheel sets
(0.1 m³ up to what your mastery lets you hold: 20, 45, 80 or 150 m³; 0.5 m³ to start) as one mass of
water, held as a ball or as a wall standing on the ground (picking the other one while holding
reshapes it), and a click throws it; **3 Wave** clicked on a pond (or the lake, a puddle, the water
round you) raises a wave straight out of it, which runs along your aim (water held when you pick Wave,
drawn as a ball, a click sends down as a wave instead). While a wave you raised or sent is driven
(about 2.5 s), it turns towards what you aim at. A running wave is water too: aim at it and draw out
of it. Water another bender holds (the dummy's ball) can be pulled away from them: click on it for a
tug of war. The water hangs between you, nearer whoever is winning; the stronger control (mastery,
how much of your capacity it is, energy) wins, both of you pay energy while it lasts, a hit pushes it
against the one hit, and right mouse lets go (and loses it). Held water being pulled at can't be
thrown: win, or let go.

1. **Draw** (press 1, Ball). Walk to the pond and aim at its surface: a ring shows where the water will
   come from, and the hint how much (the wheel changes it). Click: the water flows up out of the pond
   into a ball growing over the surface, the pond dropping round it, and then rises to you. It takes
   about 1 s for a small throw and up to 3 s for 150 m³ (try it at the lake, at mastery 4: M). Right
   mouse part way lets go of what has come up (the rest stays in the pond); a hit part way ends the
   draw and you hold what has come up.
2. **Hold.** A small ball (under 3 m³) is held along your aim; the wheel pushes it away or pulls it
   closer. Bigger water stands in front of you. Held still, it stays a round, gently wobbling ball.
   Walk, run and turn with it: it follows and keeps together.
3. **Shake it.** Flick the mouse left and right fast, or run and turn with a big ball: the control
   slips and the water lags behind, but none of it is lost. (Holding doesn't drain energy yet, and weak
   control doesn't make it sag yet: that comes with the energy prices.)
4. **Throw.** Click to throw it at the crosshair (hold first for a faster throw). It flies as one
   ball, hits the training dummy (a little damage: water is light), splats on walls and runs down them,
   and goes into the ground or the pond where it lands. Right mouse just lets it fall.
5. **Take hold of water in the air.** Aim at a ball you threw and click to take hold of it again, or
   at loose water (the cistern's pour: cut it free and tip it; water splatted off a wall) to gather it
   into a ball.
6. **Stand in the pond** and aim up, away from the water: you draw it from around you.
7. **Tab back to earth**: held water is let go, and the rock ability is as you left it.

### The training dummy fights back

Press Esc: under the controls, "Training dummy" sets what it does (Stands still, the default; Throws
earth; Throws water; Earth and water) and "Its attacks" how big they are (Small, Large, Small and
large). It bends with the same abilities you do, pressing the same buttons, so everything it throws
is the real thing: it costs it energy, it can be caught out of the air and it lands as matter.

1. **Earth.** It tears a chunk out of the ground in front of it, raises it, aims where you will be
   (it leads a running target, a little off each time) and throws it. Small chunks come every two
   seconds or so; large ones (about 1.7 m) slower, and they hit much harder. Dodge them (the dash),
   or grab one out of the air and throw it back.
2. **Water.** It moves to a post on the pond's shore first ("it moved to the water's edge"),
   then draws water and throws it. Small throws are a 0.35 m³ ball; large ones a big body of water
   (about 5 m³) held up over the pond, or a wave raised straight out of the pond that it steers at
   you. Click on the ball it holds to pull it away from it (a tug of war; M raises your mastery).
   Set it back to "Stands still" (or to "Throws earth") and it goes back to its post in the middle.
3. **Water against water.** Hold a ball of water and let the dummy's throw hit it: they don't pass
   through each other. They splash, harder the faster they meet, and what is left merges; a thrown
   body hitting the ball you hold is taken in by it. Two big bodies held by different benders (press 1,
   Ball, and hold one while the dummy throws large water) push against each other; two waves meeting splash up a crown and become one; water thrown into a wave
   lands in it. Throw a rock through a ball of water: the rock goes through, the water splashes.
4. **A wall of water.** Press 2 (Wall) and draw water from the pond: it becomes a wall
   standing on the ground in front of you. Whatever water the dummy throws at it goes into it, none
   gets through or under it: its small throws (even fast ones, even their spray), its
   large ones (stopped at the wall's face wherever they strike it, they splat there and drain in) and
   its waves (taken in as they run into it). Aim up to lift the wall off the ground (against what
   comes from above): then what runs or flies lower goes under it. Throw a heavy rock hard at it (or
   let the dummy's large rocks hit it): the blow knocks water off its face as a splash of drops and
   small bodies, more for a harder blow; a light rock only splashes it.
   **It is a shield against rocks:** you hold its water still against what goes through it. A 20 m³
   wall stops any chunk thrown at it (a charged one comes through at about half its speed), and the
   rock sinks out of the water to its foot; the dummy's big chunks (500 kg) come through at about half
   speed, and an 80 m³ wall stops them too. Boulders (tonnes) always get through, a little slowed (a
   150 m³ wall takes more than half the speed of a 3 t one). Held at an angle to a throw, it takes the
   speed across its face and leaves the speed along it: the rock is turned aside along the wall and
   drops off its end. A weaker hold (less mastery, more water held, low energy) stops less.
5. **Hit it back.** Its attacks stop when it is knocked off balance (stagger it with a rock or a slam),
   and it starts again once it has stood up.
6. **Reset** with R: the water it drew goes back, and it keeps the attacks you chose. Repeated large
   water attacks slowly drain the pond until then.

## Tuning

Most values are exported, so they can be changed in the Inspector:

- **Rock ability:** open `data/magic/earth/rock_manipulation.tres` for range, the chunk shape (`Block`, the
  default, or `Lump`: the earlier rounded, irregular chunks that leave bowls), the chunk size (default,
  smallest, biggest and the wheel step), the minimum chunk, energy costs (base and per kg), the burst out
  of the ground (`Rising`: its energy, which sets how much slower heavy chunks rise, speed limits, the
  speed kept as it clears the hole, the tilt), `Lifting heavy rock` (the weight each mastery level can
  lift, what is lifted at once, the charge times, how long a hold cuts free instead of tearing a chunk out,
  lifting costs, the energy drain while holding, the heave), hold distance and force (and how it grows for
  big rock), how much heavy rock slows you, throw energy, speeds (and the slowest a heavy rock is hurled)
  and charge. How hard the camera jolts and trembles is in `main.gd` (`_on_world_effect`); the dust and
  chips in `vfx.gd`; the boom and the rumble in `src/audio/sfx.gd`.
- **Finding rock that sticks out:** constants at the top of `src/terrain/voxel_terrain.gd` (`OUTCROP_...`:
  how far it may reach, how sudden a widening marks the ground, the smallest piece worth taking whole).
- **Water:** how it moves is set by the constants at the top of `src/water/water_field.gd`: how fast
  waves die down (`DAMPING`) and the last ripples (`SETTLE_...`), how much the bed holds back fast,
  shallow water (`DRAG`), the fastest it runs, how deep a puddle's edge stays (`PUDDLE_DEPTH`), what
  counts as a ledge the water falls off and how fast it pours over it (`FALL_HEIGHT`, `WEIR`), when a
  tile of it falls asleep and wakes (`SLEEP_...`, `WAKE_HEAD`), when it is simulated at 60 or 30 steps a second
  (`SLOW_RATE`), how hard water landing in it pushes it on the way it was moving (`LANDING_PUSH`),
  and its mass per cubic metre (`DENSITY`). Where the water is and how much: the
  `POND_...`, `CISTERN_...`, `PLUG_WIDTH`, `CHANNEL_...` and `POOL_...` constants in
  `src/arena/arena.gd`. Its look (colours, clarity, ripples, foam, sky reflection, how strong the
  rings are): the uniforms of `assets/shaders/water.gdshader`; how the ripples drift with the
  current (`FLOW_CYCLE`) and how the rings spread (`RING_...`): its constants; which landings make
  rings and how strong (`RING_DEPTH`, `MERGE_...`, `FULL_RING_VOLUME`): `src/water/water_surface.gd`
  (and `liquid_body.gdshader` for water in the air: the smooth surface,
  `water_drops.gdshader` for drops; how smooth and how thick: `SURFACE_...`, `BLEND`, `SMOOTH_SIZE` in
  `liquid_body.gd`). How
  water in the air holds together, breaks up and lands: the constants at the top of
  `src/water/liquid_body.gd` (`COHESION`, `PRESSURE`, `VISCOSITY`, `REST`, `BREAK`, `AIR_FRICTION`,
  `THROW_SPREAD`) and the parcel budget and splash effects in `src/water/liquids.gd`. How the
  water holds up and slows rocks: `WATER_DRAG...` in `src/objects/physical_object.gd`. Wading and
  swimming: the `Water` group of the `Player` node. The splash: `_splash()` in `vfx.gd` and
  `_make_splash()` in `sfx.gd`.
- **Terrain layout and depth:** constants at the top of `src/arena/arena.gd` (grid spacing, floor level, soil
  depth, bedrock height, extent). The shapes of the platform, steps, columns, cliffs and natural outcrops
  (`_add_outcrops()`: where they are, their size, how deep they sit) are built in the same file.
- **Materials:** colours and mass per cubic metre of soil, stone, cut stone, cliff rock and bedrock in
  `src/terrain/terrain_materials.gd`, with how each stands up to blows: `STRENGTHS` (energy per kg to
  break it), `HARDNESS` (which takes more of a knock), `CRUSH` (how easily it dents), `BRITTLENESS`
  (how many pieces), `ROUGHNESS` and `GRAIN` (how its broken faces look).
- **Breaking:** the rules are constants at the top of `src/matter/breakage.gd`: how much more the ground
  gives than a loose rock, how much bigger rocks are weaker, how much sooner long rocks snap, what
  cracks a rock and how much weaker cracks leave it, when a split becomes a shatter and into how many
  pieces, how fast pieces fly apart, how much of a blow crushes a dent or a crater, when the scenery
  snaps, and the time it may spend per frame. The dust and chips: `_break_burst()` and `_dent_burst()`
  in `vfx.gd`; the crack and the crumble: `_make_crack()` and `_make_crumble()` in `sfx.gd`.
- **Element and energy:** `data/magic/earth/earth.tres` lists the earth abilities and
  `data/magic/water/water.tres` the water ones; the `Magic` node in `scenes/characters/player.tscn` has
  the element it starts with, the elements Tab switches between, the energy pool and regeneration, and
  the mastery level.
- **Water bending:** open `data/magic/water/water_bending.tres` (a `WaterBendingDefinition`): `Drawing
  water` (range, how much a click draws and the wheel step, the radius it is taken from, how deep water
  must be to draw from around you, the rise, costs), `Control` (what each mastery level can hold and how
  strong its control is, the grip at full strength and how far it reaches, the lead, the spring, damping
  and shaping, how load, low energy and moving too fast weaken it, the drain per m³), `Holding` and
  `Throwing`. How the field acts on the water: `_apply_forces()` and `CONTROL_MOVE_GAIN` in
  `src/water/liquid_body.gd`, and `src/water/water_control.gd`.
- **Impacts:** damage per momentum, knockback share and minimum impact speed are on `PhysicalObject`
  (`src/objects/physical_object.gd`).
- **Movement:** open `data/movement/player.tres` (a `MovementDefinition`; the values it doesn't list are the
  defaults in `src/characters/movement/movement_definition.gd`). Its groups: `Moves` (which moves the
  character has, and how many jumps in the air), `Ground` (run and sprint speed, acceleration, braking, how
  slowly extra speed bleeds off, how fast a run and a sprint turn), `Air`, `Jump`, `Dash` (speed, length, the
  dodge window, the pause between dashes, the long jump, its cost), `Walls` (run, climb and descent speeds,
  what each drains, the jump off), `Ledges` (step height, reach, how long climbing over takes), `Glide`,
  `Slam` (minimum height, dive speed, recovery, and the shockwave: radius, damage, knockback, what it does
  to rocks, the fall that gives full power) and `Stamina`. The dummy's set is `data/movement/training_dummy.tres`.
  How long holding the click takes to wind up a throw: `quick_throw_hold` in the rock ability. The poses:
  `character_visual.gd`; the dust: `vfx.gd`; the whoosh and booms: `sfx.gd`.
- **Knockback, water, health:** the `Player` node in `scenes/characters/player.tscn` (script `game_character.gd`).
  The dummy's values are in `scenes/characters/training_dummy.tscn`.
- **Camera:** distance, shoulder offset, field of view, smoothing, pitch limits, and how it shows speed (the
  wider view in a sprint and a dash, the step back, the dip on landing): the `CameraRig` node.
- **Spawn points:** move or rotate the `Player` and `TrainingDummy` nodes in `scenes/main.tscn`.
- **The dummy's attacks:** the `TrainingDummyController` node in `scenes/characters/training_dummy.tscn`
  (how often it throws, small and large rock sizes and water volumes, how far it leads you and how much
  it misses, how often a large water attack is a wave, how long it aims and charges). Its rock
  ability is `data/magic/earth/rock_manipulation_dummy.tres` (the same as yours, with bigger chunks).
  How water meeting water splashes: `_meet_big()` and `clash()` in `src/water/liquids.gd`, the sheet
  of spray `_clash()` in `vfx.gd`. How a wall of water stands on the ground and how far you must aim
  up to lift it: `WALL_SINK`, `WALL_LIFT_DEAD_ZONE` in `water_bending_ability.gd`.

## Automated smoke test

`tests/smoke_test.gd` runs the real game with simulated input and checks movement (run and sprint speeds, a
sprint carving a turn, jumps, the dash: its length, cost, the step back, the long jump and the dodge; a second
jump in the air, the glide, the single dash in the air, a hard landing; the slam: too low, the dive, the
shockwave on the dummy and on a rock, stronger from higher; ledges: one that stops a run, climbed at a sprint,
grabbed from a jump, a pit climbed out of; no running up a tall column; stamina spent, shown and
regained), bending on the move (tear and throw in one motion, a chunk torn out in the air, a rock carried at
a sprint), mouse look,
damage, respawn, reset, terrain features, camera collision, the rock ability against the dummy (instant
extraction, the burst out of the hole and how heavier chunks rise more slowly, chunk sizes with the wheel,
pushing and pulling with the wheel, turning a held rock (mouse, wheel roll, tap to square up, heavy rock turning
slower), throw accuracy, knockback versus mass and speed, grabbing, dropping,
energy, object limits, the dummy's respawn) and the terrain itself: a real hole whose volume and mass match the chunk,
digging deeper into stone, bedrock, block-shaped chunks by default and rounded lumps when chosen, pits that keep
the block's square corners, chunks from a column and a cliff face, a column collapsing, a rock settling back into
the ground, and the reset restoring everything. It also checks big rocks: every piece sticking out of the ground
found whole and cut level with the floor (and the floor and cliffs not), a column cut free after a charge that
matches its weight, weighing what was shown and leaving the floor flat, a hold that lets go early changing
nothing, a click still tearing a chunk out, the wheel raising the cut, energy draining while holding until the
rock slips, the camera stepping back, the limits of each mastery level and the test key, lifting a fallen
column by holding, and refusing to cut free what you stand on. And the water: the pond, the cistern
and the pool at their levels and costing nothing at rest, a trench dug from the pond filling while the
pond goes down, the cistern's plug pulled out (a hole under the top of its wall) pouring down the
channel into the pond, a rock splashing in, sinking slowly, taking as much room in the water as it fills
and the pond calming down again, what a disturbed pond and a flood cost, wading and swimming with the
camera kept above the water, a body of water taken out, held, thrown, breaking up, merging and landing back
in a puddle, water meeting water (two thrown bodies, two big held bodies, a body thrown into a held one,
two waves, a body thrown into a wave) splashing and merging instead of passing through, a wall of
giant water standing on the ground and taking in what is thrown or sent at it (none behind it), stopping
a thrown chunk (which sinks to its foot), letting a boulder through slowed and turning a chunk thrown
at 45 degrees aside, lifted by
aiming up and letting a wave run under it, the dummy's
bending (it stays still by default, throws earth and water that reach and hit the player, and goes back
to its post when stopped), a chunk pulled
out of the pond's bed bursting out with a splash, not a drop lost or made at any point, and the reset
putting all the water back. And hollow rocks: solid lumps keeping one collision hull, a bowl and the
cistern colliding as convex parts, the inside corner of an L-shaped rock left open, a stone dropped into the cistern landing on its floor and someone
standing in it. And the water held in the cistern cut free: carried, sloshing and none spilt; tipped,
pouring out as small splashes; emptied upside down; settled back into the ground; asleep when still;
someone wading in it and its level rising; a rock dropped in making waves; water bending drawing from it;
a hard swing slopping some over; the rock broken, its water splashed out, without a drop lost; and the platform cut free with pits dug in it keeping every pit open and the stone
between them solid (239 checks):

```bash
godot --headless --path . --script tests/smoke_test.gd
```

Replace `godot` with the path to your Godot 4.5.1 executable. The exit code is 0 when everything passes.

The whole run takes a few minutes. While working on one thing, run only the tests whose names contain one
of the words you give (the list of tests is at the top of the file); it takes seconds:

```bash
godot --headless --path . --script tests/smoke_test.gd -- --only=dash,wall,slam
```

## Web export

An export preset named **Web** is included (single-threaded build, so no special server headers are needed).

1. In the editor: **Editor → Manage Export Templates → Download and Install** (once).
2. **Project → Export…**, select **Web**, click **Export Project** and save as `build/web/index.html`.
3. Serve the folder over HTTP. Opening `index.html` directly from disk does not work:

   ```bash
   python3 -m http.server 8000 --directory build/web
   ```

4. Open <http://localhost:8000> in Chrome, click the page to capture the mouse, and press F3 to see the frame rate.

The `build/` folder is ignored by git, and its `.gdignore` file stops Godot from importing exported files.

## Project structure

```
project.godot                  Compatibility renderer, Jolt physics, Input Map, layer names
scenes/
  main.tscn                    Main → World (Arena, Characters, Spawned), CameraRig, Effects, TargetMarker, Hud
  characters/player.tscn       Player: body, collision, Visual, PlayerInput, Magic (earth)
  characters/training_dummy.tscn
data/magic/earth/              earth.tres (element), rock_manipulation.tres (ability tuning); earth_dummy.tres
                               and rock_manipulation_dummy.tres (the dummy's, with bigger chunks)
data/movement/                 player.tres, training_dummy.tres (how each character moves)
src/
  core/                        main.gd (pause, mouse capture, keys), world.gd (spawning, limits, settling,
                               reset, effect events), game_actions.gd, physics_layers.gd, hit.gd, surface.gd,
                               ballistics.gd
  arena/arena.gd               Builds the arena: the terrain's layout (floor layers, cliffs, platform, ramp,
                               steps, cover, columns, natural outcrops, the pond, cistern, channel and pool),
                               its water, the invisible boundary, sky, sun and backdrop
  terrain/                     voxel_terrain.gd (chunks, extract, collapse, deposit, outcrops and cutting them
                               free, reset), voxel_grid.gd, surface_nets.gd (meshing), terrain_carve.gd,
                               terrain_piece.gd, terrain_outcrop.gd, terrain_materials.gd
  water/                       water_field.gd (the water lying on the terrain: simulation, ground, bodies in
                               it, taking and adding water), water_surface.gd (draws it), liquid_body.gd
                               and liquids.gd (water in the air: parcels held together like a liquid),
                               water_drops.gd (drops in the air), water_pocket.gd (water held in a rock's
                               hollow) and tank_water.gd (its small height field), shallow_water.gd (the
                               steps it shares with the big-water wave)
  characters/                  game_character.gd (health, hits, knockback, facing), character_intent.gd,
                               intent_button.gd, character_controller.gd, player_input.gd, character_visual.gd,
                               training_dummy_controller.gd (stands still or bends at the player),
                               training_dummy_visual.gd
    movement/                  character_motor.gd (run, sprint, jumps, dash, walls, ledges, glide, slam,
                               stamina), movement_definition.gd (all their values)
  magic/                       magic_system.gd, ability.gd, ability_definition.gd (generic magic contract)
    elemental/                 elemental_magic.gd, element_definition.gd
      earth/                   rock_manipulation_ability.gd, rock_manipulation_definition.gd
  objects/                     physical_object.gd (holdable, throwable, impacts), rock.gd
  matter/                      breakage.gd (what blows do to rocks and the ground; blasts; the queued work),
                               fracture.gd (cutting matter into fragments, denting it), impact.gd (a blow
                               to matter), matter_mechanics.gd (how matter stands up to blows)
  camera/camera_rig.gd         Third-person orbit camera, wall collision, aim ray
  ui/                          hud.gd (bars, abilities, hints, controls, pause screen with the dummy's
                               attacks), crosshair.gd
  visuals/                     vfx.gd, target_marker.gd, health_bar_3d.gd, rock_mesh.gd, game_materials.gd
  audio/sfx.gd                 Placeholder sounds synthesised in code (the boom of a chunk torn out or a rock
                               cut free, the rumble of rock straining against the ground, splashes, the whoosh
                               of a dash, the boom of a slam)
assets/shaders/                terrain, water, water blob, stone, highlight, outcrop glow and outline, and health
                               bar shaders
tests/smoke_test.gd            Automated checks (not included in exports)
docs/                          Design vision, milestone brief, architecture
```

See [`docs/architecture.md`](docs/architecture.md) for how these fit together: game logic is separate from
input and presentation; `MagicSystem` is a generic contract and elemental magic is one kind of it; abilities
are configured by data; and shared `PhysicalObject` / `Hit` / `World` types let everything interact.

## Known limitations

Breaking:

- Characters don't break rocks or dent the ground (fists and swords will, through the same `Impact`),
  and a rock hitting a character doesn't break on it.
- A crater is a round bowl whatever the angle of the blow: a rock skidding along the ground doesn't
  plough a furrow. The cut of a snapped column is level.
- Pieces too small to shape (under about 30 litres from a chunk, more from a big coarse rock) go to
  their neighbours instead of flying off alone, so a shatter makes at most 8 pieces. The rest of the
  fine debris is dust and chips that don't stay.
- A shatter into 8 pieces takes 2 to 3 frames of work in the game window (4 ms per frame at most); the
  pieces come out of the dust that is thrown up at once.
- Breaking a big rock cut free of the ground (on its 1/3 m grid) gives chunky pieces, not small ones.

Water:

- The water is a height field per column of the terrain grid (1/3 m), with one more cell for each
  enclosed space in the column: water can lie in a tunnel under the pond, pour through a hole in a
  wall and run under an overhang, and a flooded tunnel holds it under pressure (water rises up a
  shaft to the level of the pond feeding it). Each enclosed space holds one body of water on its
  floor: no air pocket trapped under water against a ceiling. A flooded tunnel at rest can be about
  a centimetre out of level from end to end, and a character swimming in one floats up to its
  ceiling (there is no diving). Water pouring off a ledge falls as a straight sheet of streaked white
  water from the edge down to the water about a column (1/3 m) away, not in an arc, and a tall fall
  looks like a wall of water; water pouring out of a hole in a wall isn't drawn as falling.
- A hole in a wall lets water through only as fast as its opening allows: the cistern drains about a
  fifth more slowly through the plug's hole than before enclosed spaces were modelled (then the water
  in the wall could stand higher than the hole's roof).
- Cost: still water costs nothing (checking the bodies near it is about 0.05 ms per frame). After a
  rock splashes into the pond, about 0.3 ms per frame (in the game window) for the 8 seconds until it
  is still again. Emptying the cistern is the heaviest case: about 1 to 1.5 ms per frame for the
  first half minute, then a few tenths of a millisecond while the last sheets on the floor drain into
  the channel, which can take a few minutes. Headless runs of the smoke test measure about three times
  more (Windows slows background processes).
- Spilt water stays: on flat ground it spreads into a sheet one to three centimetres deep and stops
  there. Nothing soaks into the soil or dries up yet.
- Every rock is heavier than water, so nothing floats; things only sink more slowly. Rocks and
  characters push the water aside as simple shapes (rocks as the oval that fits their box, characters
  as a cylinder).
- Swimming is basic: no diving, and you swim at the surface wherever the water is deeper than about
  1.35 m.
- Only a hollow carries water: a rock lifted out of the water brings up what its hollow holds (the
  cistern, a bowl), and nothing on its outside. Under an overhang of the rock (a cave in it) a hollow
  holds no water. The water in a rock feels only part of the rock's swings (magic swings rocks far
  harder than hands): a calm carry doesn't spill, a hard one does. Tipped past 60° it lies flat
  instead of moving, and settles from there once turned back up. Sloshing in the cistern costs about
  0.55 to 0.85 ms a frame in the game window until it is still again (7 to 10 s after a hard swing);
  still, nothing but a check (about 0.1 ms).
- There is no refraction: the bottom is seen through the water straight, tinted by its depth.
- The ripples drift with the current, but the water doesn't carry things along yet, and rings only
  bend the light (the real waves come from the water moving).

Movement:

- The body is a placeholder made of capsules, posed by code: the moves read clearly but there is no real
  animation.
- Ledges are the terrain only: loose rocks, however big, can't be climbed onto (jump on them).
- Rock that overhangs by more than about 35 degrees can't be climbed, and a ledge is only climbed over where
  its top is level enough to stand on and has room for the body.
- Round a sharp outside corner the character swings wide for a moment before finding the next face.
- There is no fighting hand to hand or with a weapon yet: the dodge, the slam's shockwave and the free
  keys (see `docs/architecture.md`) are ready for it.
- On the cliff tops the outside of the arena shows for what it is, a backdrop: a plain and distant mesas.

Earth and the rest:

- Placeholder art only (primitive shapes, procedural stone). The only sounds are placeholders generated in
  code: a boom when a chunk is torn out or a rock is cut free, and a rumble while one is being cut free;
  sound hooks for everything else come in Stage 3.
- A rock is cut free with a level cut, where it meets the ground. Rock jutting sideways out of a wall or a
  cliff can't be taken whole yet (it would need a tilted cut); chunks can still be torn out of it.
- Rocks collide as their convex hull (the shape wrapped tight around them), which is right for columns,
  walls, steps and boulders. A hollow rock (the cistern, a bowl, an arch, the platform lifted out with pits
  dug in it) collides as up to 64 convex parts instead, so things fall into its hollows and you can stand
  in them, however big the rock, and the inside corner of an L-shaped rock or a step stays open. Gaps
  narrower than 0.3 m or holding less than 0.05 m³ are still filled in. Past 64 parts (a rock riddled with dozens of holes), the smallest holes are filled.
  Where pits overlap into one odd-shaped hole, its collision may be a little smaller than the hole.
- Aiming at a very big piece for the first time (the platform, at mastery 3 and 4) costs a hitch of a few
  dozen milliseconds while the game works out its shape and draws its outline; cutting it free, another.
- Mastery has no progression yet: it is set on the player's `Magic` node or changed with M.
- The terrain has a resolution of 1/3 m. Its mesh keeps edges and corners sharp, so a pit has the block's square
  shape, but where a pit is turned relative to the terrain grid its inside corners and bottom edges are a little
  uneven (a few centimetres), a small block (under half a metre) still leaves a rougher hole than the block
  itself, and a rock that settles back into the ground becomes a softer mound than the rock was.
- You can't pull from right under your feet. A pit deeper than a jump is climbed out of by sprinting at its
  wall (Shift), as long as it is wide enough to stand in.
- Tearing out a chunk does about 18 ms of work on the frame you click (more in a browser): a small hitch.
  Building the terrain adds about a second to start-up on desktop.
- The web export hasn't been re-tested since the terrain was added. The terrain uses about 70 MB of memory
  (measured on desktop), mostly its grid, the copy kept for the reset, and its collision shapes.
- The invisible boundary stands on top of the cliffs, 3.5 m behind the arena's edge: the cliffs can be dug
  into, climbed and walked on, but not crossed.
- A rock lying on another rock (rather than on the ground) can't settle; past the limit it crumbles instead.
- The distant mesas and the plain outside the cliffs are backdrop, out of reach.
- When the player backs into a wall, the camera moves close and the character can fill much of the screen.
- Your own thrown rock can hurt you if it bounces back after its first third of a second of flight.
- K (hit yourself) is a testing aid; the dummy can now attack (pause menu), so it can go once that has been tried.
- The dummy's attacks are a turret: it stays at its post, doesn't dodge and never fights hand to hand.
  Knocking it off balance during an attack can leave that attack unthrown until the next one.
- The dummy's water post is the first deep enough water found near it (the pond in this arena); with no
  water within 50 m it throws earth only.
