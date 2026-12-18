# Bolt Buddies (working title)

Co-op physics vehicle builder for 2–4 players. A one-month jam prototype in **Godot 4.4+ (GDScript)**.
Your Godot .NET build opens this project fine; GDScript works in both builds.

## Status

**Week 1: networked foundation (done)**
- Host/join over the network by IP address (ENet, port 7777, up to 4 players)
- Third-person player characters, synced between players, with name tags and per-player colours
- A shared network clock

**Week 2a: drivable vehicle (done)**
- A physics vehicle (`VehicleBody3D`). The host simulates it, and the other players see it smoothly, slightly in the past.
- A driver seat: press **E** near the front of the bed. The driver's WASD input is sent to the host.
- Ride along on the bed, jump around while it moves, and jump off with its momentum.
- **R** flips the vehicle back onto its wheels.
- A practice jump ramp in the yard.
- Physics interpolation is on, so movement looks smooth on high-refresh monitors.
- Vehicles push players out of the way, and launch them on hard hits.

**Week 2b: co-op building (done)**
- Four part bins next to the vehicle: **Block**, **Wheel**, **Ramp** and **Booster**. Press **E** at a bin to carry a part.
- Aim at the vehicle and a ghost preview sits flat against the surface you aim at, lined up in 1 m steps with the
  part it sits on: green fits, red doesn't. **Left-click** places the part and **Q** rotates it.
- **Right-click** takes a part back off the vehicle, or puts away the part you're holding.
- Parts must touch the bed or another part, and must not overlap one. The driver's spot and the dashboard stay free.
- Wheels add grip and drive, and steer when they're on the front half. Boosters fire while the driver holds **Shift**.
- You can build while the vehicle is moving.
- Hard crashes knock off the parts on the side that hit, and they fly off as debris. (Since week 3: chunks, see below.)

**Week 2c: bean body and ragdoll (done)**
- Players are goofy beans with googly eyes, arms and legs, all animated in code: walking, flailing in the air,
  holding the wheel, carrying parts overhead, and squashing on landing.
- When a player gets launched, the bean goes limp and flops about (a visual ragdoll). It gets back up after landing.
  Each screen simulates its own ragdoll, so it adds no network traffic.
- Over-the-shoulder camera, so your own bean doesn't hide where you're aiming parts.

**Smooth blocks and chipping (done)**
- Blocks have rounded outside edges, and touching blocks blend into one smooth surface: the vehicle draws all its
  blocks as a single mesh, rounded only where nothing is next to them.
- Blocks are made of 8 chunks (0.5 m) and ramps of 6. Crashes knock off the chunks nearest the hit, more for harder
  hits, leaving dents and holes. A part with less than 3 chunks (ramps: 2) left falls off whole.
- Wheels and boosters have 4 hit points instead. They look darker and more crooked as they take hits, and fall off
  when they run out.
- Repair a damaged part by taking it off (right-click) and placing it again: placed parts are always whole.
- Chipped parts weigh less. Debris is only for show: each machine throws its own.

**Lighting and juice (done)**
- Lighting: ACES tonemapping, ambient occlusion (soft contact shadows), glow, light fog, a nicer sky, softer
  shadows and 4x MSAA anti-aliasing. All set on the WorldEnvironment and Sun in main.tscn, and under Rendering in the
  project settings. These are Forward+ features; turn SSAO or MSAA down there if a PC struggles.
- Effects (scripts/effects.gd), only for show and made by each machine itself:
  - sparks where the vehicle hits something, and a dust puff on hard landings;
  - puffs where chunks break off;
  - dust from wheels rolling on the ground at speed;
  - a glowing fire-and-smoke trail from boosters;
  - a splash when the vehicle falls into the canyon, and confetti when an area is cleared.
- Camera: shakes on crashes (hard if you're on the vehicle, less if you're nearby) and when you get launched, and
  widens its view at speed.

**Cargo (done)**
- Loot (gold bars $10, crates $25, big gems $50) is real physics, simulated by the host and streamed to everyone
  like the vehicle. Walk up and press **E** to lift it over your head. **E** again puts it down in front of you,
  **left-click** throws it. Getting launched makes you drop it.
- Loot on the bed or built parts counts as on board (the HUD shows the total). A little "cargo grip" (on top of
  friction, only while the wheels are on the ground) keeps it put through speeding up, braking and turning. Jumps,
  crashes and hard bumps still throw it off: build walls.
- Dropping and throwing are sent relative to the vehicle you ride, so loot lands where you meant even at speed.
- Loot that falls off the map goes back to where it started. The results screen shows the loot you brought home.

**Level flow (done)**
- A level is a route: start line, checkpoint gates, finish pad. The test route has two of them: the canyon jump,
  checkpoint 1, a smaller ditch jump, checkpoint 2, a field of logs (they shake loose cargo), then the finish.
- Cross the start line to start the clock. Drive through a gate and it turns green: falling off from then on puts
  the vehicle (and anyone riding it) back just past that gate, and the clock keeps running. There's no failing.
- Before the first checkpoint, falling or driving back over the start line ends the run, so every try from the
  start gets a fresh clock.
- **T** regroups the crew: the vehicle and everyone not riding it go back to the last checkpoint (loot lying on the
  vehicle comes along). Use it when stuck, or when someone got left behind.
- Drive onto the finish pad with **everyone on board** (riding or driving). The HUD lists anyone still missing.
- The results screen shows your time (and best), the loot brought home per kind and its total, falls and
  checkpoints. The host gets **Drive again**, which puts the vehicle, the crew and all loot back at the start (the
  vehicle keeps its parts). **Tab** shows or hides the results.
- In the air the vehicle levels itself out, so jumps land on the wheels. Boosters stop pushing above 24 m/s. The bare
  vehicle falls just short of the canyon; a Booster on the back (hold **Shift**) gets you over.
- The host decides when a run starts, which checkpoint was reached and when the level is finished. Late joiners get
  the current state, results included.

**Unlocks (done)**
- The loot on board at the finish goes into the crew's **bank** (shown in the HUD and on the results screen).
- New parts start locked in the garage (the second row of bins): **Panel** $30, **Big Wheel** $75, **Turbo Booster**
  $120. A locked bin shows a padlock, a dimmed part and its price. Walk up and press **E** to buy it with the bank.
  Anyone in the crew can buy; there's one shared bank. Block, Wheel, Ramp and Booster are free from the start.
- **Panel:** a thin wooden wall on one side of its cell (Q turns it). Fence in the bed and your loot stays on board
  through jumps and bumps that throw it off an open bed. Tip: put the back row one cell behind the bed (cells z = -3),
  so the corners close up.
- **Big Wheel:** radius 0.7 instead of 0.45, more suspension travel and grip. Four of them make a monster truck that
  rides over the logs.
- **Turbo Booster:** pushes harder than the Booster (9000 N vs 6000 N) and keeps pushing up to 30 m/s instead of 24.
- **Saving:** the host's save is the crew's progress: the bank, unlocked parts, and what's built on the vehicle and
  the trailer (saved a moment after any part goes on or comes off, and built again when you next host). Dents are
  fixed on loading, but parts that broke off stay gone. Hosting loads yours and everyone uses it; joining shows the
  host's, and yours comes back when you leave. It's in `user://progress.json` (on Windows:
  `%APPDATA%\Godot\app_userdata\Bolt Buddies\progress.json`). Delete it, or run with `-- --reset-progress`, to
  start over.
- The host checks every purchase (enough money, not already unlocked) and refuses to place locked parts.

**Spare parts in the field (done)**
- Past each checkpoint there's a **spare-part crate** (brown, with bands) and a **toolbox** (red, with a handle).
- A crate holds a fixed set of parts (its sign lists them). Walk up, pick one with **Q**, take it with **E**, then
  place it like any part. Once it's empty, it's empty. Crates can hold parts you haven't unlocked yet: a lucky find
  you may place anyway (and take off and put back on). The host keeps track of who found what.
- A toolbox fixes every dent and chip on the vehicle, if it's parked close by (about 9 m). It has 1 or 2 uses.
  Parts that broke off completely don't come back: replace them from a crate.
- **Drive again** fills every crate and toolbox up again. Late joiners see what's left.

**Level 1: Meadow Run (done)**
- Levels are separate scenes, loaded at the garage's edge. Pick one at the **mission board** in the garage (or
  start with `-- --host --level meadow`, or `--level test` for the old test route). Joining players load whatever the
  host is playing, late joiners too.
- Meadow Run is about 1.4 km of dirt road through rolling hills, trees and flowers: a field of logs, checkpoint 1,
  a hill climb, **The Gap** (a 20 m canyon jump), checkpoint 2, a rock garden, checkpoint 3, a narrow plank bridge
  over a gorge, a 12 m ditch jump, then the finish. 17 pieces of loot, the gems up the slopes off the road.
- The road sits in a shallow valley, so it's easy to stay on, but you can go exploring. The jump ramps are wedges
  that start flush with the road: no lip to crash into at speed.
- Big wheels roll over the rock garden; small ones get stuck now and then (back up, or press **T**). A toolbox
  after each checkpoint fixes what the rocks chip off.

**Level 2: Dusty Canyon (done)**
- About 1.5 km through a desert of terraced sandstone, cacti and boulders: washboard humps, a patch of soft sand,
  checkpoint 1 (with a rock mesa that has the Golden Bean statue on top), a climb onto a plateau, a road along a
  gorge's edge, a jump across a canyon up on the plateau, back down to checkpoint 2, a boulder field, deep sand, a
  plank bridge, checkpoint 3, more washboard, two jumps and the finish. 19 pieces of loot.
- **Soft sand** grabs the wheels: with the engine alone you crawl through at a walking pace. Boost through it.
- **Loot on a mesa**: you can't climb up, so throw the lasso up onto it (aim high: a bit back from the tower works
  best), then pull it down. The statue is heavy: two of you pull, or tie the rope to a winch.
- When the crew finishes a level, the host gets a **Next level** button on the results screen (next to Drive
  again). Everyone moves on together, keeping the vehicle, its parts and the bank.

**The hub: garage and mission board (done)**
- The hub is the crew's **workshop yard**: a fenced junkyard compound that sits inside each level's landscape
  (meadow hills, desert sand). The game starts there, with the mission's road leading out of the gate.
  - **The garage shed** (open at the front and right) shelters the vehicle's build bay, with the part shelves
    along its left wall, a workbench and tool board at the back, and lamps hanging from the roof. Build mode hides
    the roof and walls so they don't get in the camera's way. The part bins are steel crates on pallets, each with
    a coloured band, under a hanging PARTS sign; an extractor fan turns in the wall. On the back wall: a clock showing the real time, a "days without an
    accident: 0" board and a Bolt Cola machine: press **E** at it and a can clunks out and rolls across the
    floor (just for fun: everyone sees it, nothing is kept; now and then it pays out a jackpot). Dust drifts in the
    lamp light.
  - **The driveway** runs from the build bay out of the gate, with "TO THE ROUTE" and an arrow painted on it. The
    yard's floor and the land outside meet without a step.
  - **The gate**: the "BOLT BUDDIES" arch in the front fence. Drive out through it to the start line.
  - **The market** along the right fence: the three shop counters under strings of flags that flutter.
  - The main menu's camera drifts slowly around the yard.
  - **The mission board** stands by the gate. Tyre stacks, barrels, scrap piles, crates, a flag that sways in the
    wind and a practice ramp (wooden planks on steel legs, see HubYard.RAMP_SPOT) fill the corners.
- Walk up to the **mission board** and press **E**.
- The board lists every mission: what it is, whether it's locked, how often you've finished it, your best time and
  your best haul. Anyone can pick one; it loads for everyone, and the vehicle stays in the garage so you can build
  first and then drive out to the start line. Picking the mission you're on resets it.
- Missions unlock in order: finish Meadow Run to open Dusty Canyon. Records are kept on the host's save
  (`progress.json`) and shown to everyone. The test route is always open.
- The results screen has **Back to garage** (host): the vehicle, the crew and the loot go back to the garage,
  with the mission reset and ready for another go.
- The main menu's level list is gone: the board replaces it.

**Shops (done)**
- Three counters stand in the yard's market, across from the shed. Walk up to one and press **E**.
- **Parts**: unlock the parts that cost money (Panel, Big Wheel, Turbo, Winch, Hitch, Corner, Curve, Beam) for the
  whole crew, paid from the crew's bank. The part bins and build mode still sell them too.
- **Gear**: crew upgrades, paid from the crew's bank, for everyone and for good:
  Sneakers (run faster, $120), Spring Boots (jump higher, $150), Power Wrench (fix in half a second, $100),
  Strong Arm (lassos fly further, $140), Long Grabber (22 m reach, quicker grabs, $180).
- **Wardrobe**: hats (cap, party hat, propeller beanie, top hat, viking helmet, crown) and body colours (ten
  colours, gold, and a rainbow that cycles), bought with **your own coins**. Point at one to try it on in the
  preview; click to buy it, or to wear one you own. Everyone sees what you wear.
- **Coins**: every player gets 20 coins at each finish, plus 1 for every $10 the crew banked. Coins and your
  wardrobe are yours: saved on your own computer (`wardrobe.json`, next to `progress.json`), and you keep them in
  any game you join. The HUD shows the crew's bank and your coins.

**How levels are made**
- A level has a **Route** (a Path3D: the road's middle line, its height included), a **Terrain** (RouteTerrain)
  that makes hills, the road and canyons around the route when the level loads, and a **Scatter** that plants trees,
  bushes and flowers. All of it comes from the route and a few numbers, so every machine makes the same world and
  nothing is sent over the network.
- Everything on the route is a **RoutePiece**: you give it a distance along the route (and how far to the side)
  instead of a position. Its kind makes it a GAP (canyon + ramp), LOGS, ROCKS, BRIDGE, SAND (soft sand), BUMPS
  (washboard), LEDGE (the ground past one side of the road drops away), MESA (a rock tower), or just a MARKER that
  holds children in place (checkpoint gates, crates, loot, start line, finish). Canyon and ledge pieces dig into the
  terrain.
- Levels 1 and 2 are written by small Python scripts in `tools/` (`python tools/gen_level2.py .` rewrites
  `scenes/level_2.tscn`): the route as straights and turns, then every piece by distance. Change the script and run it
  again, or edit the scene in Godot (but running the script again overwrites those edits).
- A level picks its look: the sky, haze, sunlight and glow (on the level), the ground's colours and terraces (on
  Terrain), and MEADOW or DESERT plants and rocks (on Scatter).
- In the editor: move the route's points, then tick **Rebuild** on Terrain and Scatter. Change a piece's
  **Distance** and it slides along the road.

**First-person view**
- **V** switches between looking over the shoulder and looking through your bean's eyes. It's just for you:
  everyone picks their own, and it stays as you set it until you quit.
- In first person your own body is hidden from your camera (others still see you, turning to face where you look),
  a part you're holding shows in front of you, and a small dot marks the middle of the screen for aiming.
- Getting knocked down pulls the camera out so you see yourself fly, then goes back in once you're up.

**Tools and ropes**
- Everyone carries three hand tools: **1** Rope, **2** Wrench, **3** Grabber (the same key again puts it away). The
  tool shows in your hand, and a line at the bottom of the screen says how to use it. Holding a part or loot? The tool
  waits until your hands are free.
- **Rope:** click something to tie a rope to it (or throw the lasso, below), then walk off holding the other end: you can drag light loot along by hand.
  Click something else to tie your end there. Ropes tie to the vehicle, loot, players and anything solid in the world
  (ground, ramps, crates). **Right-click** a rope to untie it, or let go of the end you hold.
  - A rope is slack up to its length (up to 15 m) and pulls when stretched. Tow loot behind the vehicle, tie a
    teammate to the car and drag them along (a hard yank knocks them over), or anchor the vehicle to the ground.
  - Pull too hard and it snaps: a vehicle tied to the ground holds against the engine, but the booster snaps the rope.
  - A player pulls things about as hard as a strong person: a whole crew on ropes can tug the vehicle.
  - Starting the level over takes every rope away.
- **Wrench:** hold the left button on a dented part to fix it (about a second per part). Slower than a toolbox, but
  it goes everywhere. Parts that broke off still need replacing.
- **Grabber:** click loot up to 14 m away to yank it towards you. Handy for loot that bounced off the vehicle.
- How it works: the host moves the vehicle and loot, so it pulls those; each player pulls their own character
  (scripts/ropes.gd explains it). The host decides which ropes exist and when one snaps.

**Heavy loot, the lasso and the winch**
- Two kinds of loot are too heavy to lift: the **Treasure Chest** ($150, 110 kg) and the **Golden Bean** statue
  ($250, 170 kg). Walking up to one says so. Meadow Run has one of each, a bit off the road (the chest before
  checkpoint 1, the statue before the bridge). The test route has both in the garage, for trying things out.
- **Lasso:** with the Rope out (**1**), hold the left button to swing it over your head and let go to throw it. The
  longer you swing, the further it flies (a bar at the bottom of the screen shows how far). It catches the first
  loot, player or vehicle it touches, and you hold the other end. It misses if it hits the ground or anything
  else; then the rope comes back. **Right-click** while swinging: never mind. A quick click still ties the rope to
  what you aim at, right there.
- The rope in your hand pays out as you walk off (up to 15 m), then pulls. **Light loot** you just drag along.
  **Heavy loot** doesn't budge for one player: the rope holds you back. Two or more players pulling ropes on it at
  once drag it, slowly.
- **Winch** ($90, a bin in the garage): a part with a drum of rope. Walk the rope you hold to the vehicle and click
  near the winch to fasten it to the drum. Then stand at the winch: **hold E** to reel in, **hold Q** to let out
  (1.6 m/s, down to 1 m). Someone has to stand there and crank it: the driver can't.
  - Put a Ramp behind the bed (sloping up towards it) and a winch on the bed in line with it, fasten the chest's
    rope to the winch and crank: the chest gets dragged up the ramp onto the bed. Then it's real cargo.
  - The winch rope is a steel cable: it takes twice the pull of a plain rope before it snaps. On a load that's stuck
    (say, caught on the side of the bed) the winch stalls, and pulled harder still its brake slips and lets out a
    little: let out, line the load up with the ramp and try again.
- Loot tied by a rope straight to the vehicle counts as on board while it's towed close behind (within the rope's
  length plus 3 m). So you can also tow a chest to the finish, if the rope survives the jumps.
- The cargo grip lets go of loot a rope is pulling, so a rope can pull it along the bed.

**Tow hitch and trailer**
- A **trailer** waits in the garage (the blue bed with a tongue): a 3 x 3 bed on two wheels, with low side boards
  that keep loot from sliding off when you boost away (big bumps can still bounce it out). Build on it like on the
  vehicle (blocks, panels, wheels, boosters...), and ride on it. Its parking stand folds up while it's towed.
- **Tow Hitch** ($60, garage bin): a part with a ball sticking out of its back. Put it behind the bed (for example
  the middle cell right behind it, where the first Booster usually goes) facing backwards.
- Back the vehicle up until the hitch ball is close to the trailer's coupler (the dark cap at the end of its tongue).
  Stand by the coupler and press **E** to hitch up; **E** there again unhitches. The prompt tells you when the ball is
  close enough.
- A hitched trailer rolls along behind (it jackknifes, flips and bounces, it's a trailer), and:
  - loot on it counts as on board, and so do players riding it;
  - its boosters fire when the driver boosts;
  - it comes along when the vehicle is put back at a checkpoint, regrouped (**T**) or flipped (**R**), with its
    loot, straightened out behind the vehicle.
- An unhitched trailer keeps its brakes on. If it falls off the map it's put back behind the vehicle's checkpoint.
  If the hitch breaks off in a crash (or someone takes it off), the trailer comes loose.
- A toolbox fixes the trailer too, if it's parked close by.

**Seats**
- **Seat** (free, garage bin): build as many as you like, on the vehicle or the trailer. It faces the way you
  place it (**Q** turns it), with the backrest behind.
- Stand next to a free seat and press **E** to sit down; **E** again gets you up (you stand up in front of it, still
  riding). If a seat and the driver seat are both in reach, E takes the closer one.
- Sitting, you go wherever the seat goes: no sliding around, and crashes and rope yanks can't throw you off. Look
  around freely (first person works too) and keep using your tools: lasso loot, tie ropes and grab parts from your
  seat while someone else drives.
- If your seat breaks off in a crash, or someone takes it, you're on your feet again.

**More shapes (build mode)**
- **Slab** (1 x 0.5 x 1) and **Small Block** (0.5 m cube): the block's little siblings. Lined up with the grid they
  melt into the blocks next to them, and they chip the same way.
- **Wedge**: a low ramp, half as tall. **Corner** ($15): where two ramps meet. **Curve** ($25): a quarter round,
  for rounded noses and backs. **Beam** ($20): a 2 m bar, for frames and outriggers that stick out past the bed.
- These are in the build mode bar (top row); the bins in the garage still hold the original parts.

**Garage build mode**
- In the garage, stand near the vehicle (or trailer) with empty hands and press **B**. The camera leaves your bean
  and circles the vehicle, and the mouse cursor shows. Your bean waits where it is.
- Pick a part from the bar at the bottom (or **1**-**9**, **0**). A see-through copy follows the cursor, flat against
  whatever surface it's over: green fits, red doesn't. **Left-click** places it.
- Parts can go anywhere, turned any way: **Q/E** turn, **R/F** tip forward/back, **Z/C** roll, in 90 degree steps
  (hold **Shift**: 15 degrees). **T** straightens it again. **G** changes the snap along the surface (1 m, 0.5 m,
  0.25 m, free).
- **M** mirrors: everything you place or take happens on both sides at once.
- **Right-click** takes a part off; **middle-click** picks up a part's type and turn. **Ctrl+Z** undoes your last
  change.
- **Right-drag** circles round, **middle-drag** or **WASD** slides the view, the **wheel** zooms. **Tab** switches between
  the vehicle and the trailer. **B** or **Esc**: done.
- Locked parts show their price in the bar: click one to unlock it from the bank (like at the bins).
- Everyone can build at the same time. Build mode closes by itself if the vehicle drives off.

## Controls

| Key | Action |
|---|---|
| WASD | Move, or drive when in the driver seat (physical keys, so it works on any keyboard layout) |
| Space | Jump, or handbrake when driving |
| E | At a winch: hold to reel in. Otherwise: take the driver seat or a seat (stand near it) or get up; grab a part from a bin (or buy a locked one); open the mission board or a shop; take a part from a crate or use a toolbox; pick up loot, or put it down in front of you |
| R | Flip the vehicle back onto its wheels |
| T | Regroup: the vehicle and the crew go back to the last checkpoint |
| V | Switch between first person and over-the-shoulder view |
| 1 / 2 / 3 | Take out the Rope, Wrench or Grabber (again: put it away) |
| Tab | Show or hide the results after finishing a level |
| Left mouse | Place the part you're holding, throw the loot you're carrying, or use your tool (Rope: click to tie, hold and let go to throw the lasso) |
| Right mouse | Take a part off the vehicle, put away the part you're holding, or untie a rope |
| Q | Rotate the part you're holding, or pick which part to take from a spare-part crate. At a winch: hold to let out |
| Shift | Fire the boosters (when driving) |
| Mouse | Look |
| B | Garage build mode (near the vehicle in the garage, hands empty); B or Esc again to finish |
| H | Show or hide the controls list on the right of the screen (remembered between games) |
| Esc | Pause menu: settings (mouse, view, sound, window), invite friends, leave. The game keeps running for the others |

## Test multiplayer on one PC

1. Open the project in Godot.
2. Go to **Debug → Customize Run Instances…**, tick **Enable Multiple Instances**, and set the count to **2** (or more).
3. Press **F5**. Two windows open.
4. In one window, click **Host**. In the other, click **Join** (the address is already `127.0.0.1`).

Shortcut: in that same dialog, you can give each instance launch arguments so it hosts or joins straight away:
- Instance 1: `-- --host --name Alice`
- Instance 2: `-- --join 127.0.0.1 --name Bob`

## Play online with Steam

Friends join through a Steam invite. No IP addresses and no port forwarding: the traffic goes through Steam's relay
servers. Steam needs the free **GodotSteam** addon. Without it, the game still works and offers only direct IP.

**One-time setup**

1. In the Godot editor, open the **AssetLib** tab at the top.
2. Search for **GodotSteam** and pick **GodotSteam GDExtension** (the one for Godot 4.4 or newer, *not* the
   "MultiplayerPeer" or "Server" versions).
3. Click **Download**, then **Install**. It goes into `addons/godotsteam`.
4. Restart the editor.
5. Commit the `addons/godotsteam` folder so every copy of the project has it.

**Playing**

1. Steam must be running and signed in on each PC. You need two PCs and two Steam accounts that are friends.
2. Start the game on both PCs. The menu should say "Signed in to Steam as ...".
3. The host picks a level and clicks **Host online (Steam)**. The Steam overlay opens on the "invite friends" list.
   In the game, **F1** opens it again.
4. The friend accepts the invite from the Steam overlay (Shift+Tab) or chat, and lands in the game.

Notes:
- Until Bolt Buddies has its own Steamworks app, it uses Valve's test app **480 ("Spacewar")**. Steam shows you as
  playing Spacewar. Because of that, an invite only works when the friend **already has the game open**. Steam would
  start Spacewar instead of our game. With our own app ID (`APP_ID` in `autoload/steam_link.gd`) invites will also
  start the game.
- The lobby is friends-only and holds 4 players. Only lobby members can connect.
- If someone's game crashes, the others notice after about 12 seconds.
- Testing without Steam: `--link-id 7801 --link-host` and `--link-id 7802 --link-join 7801` run the same Steam code
  path over a local stand-in (see `scripts/net/udp_link.gd`). `--no-steam` turns Steam off.

## Play with friends (direct IP)

- **Finding your address:** the main menu shows this PC's addresses ("This PC: Tailscale 100.x.x.x  LAN 192.168.x.x").
  After you host, a banner shows the best one, and the Esc menu lists them all with **Copy** buttons.
- **Same network (LAN):** friends join with the host's LAN address (for example `192.168.1.23`).
- **Over the internet:** the host forwards **UDP port 7777** on their router, and friends join with the host's public IP.
  - The easier way is a virtual LAN tool (Tailscale, ZeroTier and similar), then use the LAN address.
- Windows Firewall will ask the host to allow Godot or the game the first time. Click allow.

## Project layout

```
autoload/network.gd      Host/join, player join/leave events, shared clock (autoload "Network")
autoload/steam_link.gd   Steam: sign-in, lobbies, invites, sending through Steam (autoload "SteamLink")
scripts/net/link_peer.gd The network peer that carries the game over Steam (or the UDP test link)
scripts/net/udp_link.gd  Local stand-in for Steam, for testing on one PC
autoload/settings.gd     This player's options (mouse, view, sound, window), saved to disk (autoload "Settings")
autoload/sfx.gd          Plays the sound effects (autoload "Sfx")
sounds/                  The sound effects (.wav), made by tools/gen_sounds.py
scripts/pause_menu.gd    The Esc menu: settings, invite friends, leave, quit
scripts/build_mode.gd    Garage build mode: orbit camera, part bar, placing with the mouse
scripts/mission_board.gd The mission board in the garage (the 3D board and its [E] prompt)
scripts/mission_screen.gd The mission list it opens: one card per level, Go / Reset
autoload/progress.gd     The crew's bank, unlocked parts and gear, saved to disk (autoload "Progress")
autoload/wardrobe.gd     Your own coins, hats and colours, saved to disk (autoload "Wardrobe")
scripts/hub_yard.gd      The workshop yard: floor, garage shed, fence, gate, market, junk
scripts/controls_panel.gd The controls list in game (H shows or hides it)
scripts/hub_stand.gd     Base for things in the garage you walk up to and press E at
scripts/cola_machine.gd  The Bolt Cola machine: E drops a (just-for-show) can for everyone
scripts/shop_stand.gd    The shop counters (parts, gear, wardrobe)
scripts/shop_screen.gd   The shop list a counter opens; the wardrobe's try-on preview
scripts/shop_catalog.gd  What the gear shop and the wardrobe sell, and the prices
scenes/main.tscn         Test world, menu, player spawning
scenes/player.tscn       Player character + MultiplayerSynchronizer
scenes/vehicle.tscn      The vehicle: body, wheels, driver seat
scenes/part_bin.tscn     A bin you grab parts from (set its part_type in the Inspector)
scripts/main.gd          Menu wiring, the host spawns/removes players
scripts/player.gd        Walking, driving, riding, camera, network sync   <- read this one first
scripts/vehicle.gd       Vehicle simulation (host), snapshot playback (clients), building and crashes
scripts/parts.gd         The parts catalog: shapes for fitting, chunks, masses and colours, how each part
                         is built, and the rounded block mesh
scripts/part_bin.gd      Part bins (and buying locked parts)
scripts/part_crate.gd    Spare-part crates and toolboxes out on the route
scripts/bean_body.gd     The bean character: shapes, procedural animation, visual ragdoll
scripts/loot.gd          A piece of loot: physics, carrying, network playback
scripts/loot_manager.gd  All loot in a level ("Loot" node): snapshots, what's on board
scripts/effects.gd       Particle effects: sparks, puffs, dust, booster trail, splash, confetti
scripts/level.gd         A level: start line, checkpoints, finish, clock, regroup, results ("everyone on board")
scripts/tools.gd         The hand tools: names, hints, how they look
scripts/ropes.gd         Every rope: tying, pulling, snapping, drawing
scripts/results_screen.gd  The results panel shown at the finish
scenes/test_route.tscn   The test route: two jumps, two checkpoints, logs, finish pad
scenes/level_1.tscn      Level 1: Meadow Run
scripts/route_terrain.gd Terrain built around a level's route: road, hills, mountains, canyons
scripts/route_piece.gd   Things placed by distance along the route: obstacles, gates, crates, loot
scripts/scatter.gd       Trees, bushes and flowers on the terrain
shaders/terrain.gdshader The terrain's look
scripts/menu.gd          Menu UI
shaders/grid_ground.gdshader  Checkerboard ground (the test route, the yard's concrete slabs)
shaders/corrugated.gdshader  Corrugated metal: the shed walls and the yard fence
```

## Sound

Every sound is made from maths by `tools/gen_sounds.py` (needs Python with numpy), so there are no licences to
worry about. They're placeholders with character. To use a better sound, replace its `.wav` in `sounds/` with
the same name, and the game picks it up.

- Sounds play where the game already shows something on every screen (sparks, puffs, confetti), so each machine
  makes its own and they cost no network traffic.
- `Sfx.play("clunk", where)` plays a sound in the world, and `Sfx.play_ui("chime")` plays one that isn't anywhere.
- The engine and booster sounds loop. That's set in each file's Import tab (Loop Mode: Forward).
- Volumes: Esc → Settings. Sounds play on the "SFX" bus; music, later, goes on "Music".
- `--sfx-log` on the command line prints every sound as it plays.

## How the networking works

0. **Two ways to connect, same game.** ENet (direct IP) and Steam both give Godot a `MultiplayerPeer`. Steam's is
   `LinkPeer`: clients send only to the host, and Godot passes messages between clients through the host. Nothing
   else in the game knows which one is in use.
1. **Host authority.** The host (peer id `1`) decides what exists. It spawns a `Player` node for every peer, and the
   `MultiplayerSpawner` copies those nodes to everyone else.
2. **Player ownership.** Each player node is named after its owner's peer id. That owner moves it, and everyone else
   follows the owner's updates smoothly. This is the right trade-off for a co-op game: your own controls never feel laggy.
3. **Vehicles: host simulation, snapshot playback.** The host runs the vehicle's physics and sends a snapshot every
   physics tick. The other players show the vehicle 0.1 s in the past, blending between two real snapshots, so it
   looks smooth even when the network is uneven.
4. **Riding (the important part).** Players stand on an invisible copy of the vehicle's shapes, the "Walkable" body, so
   they never push the car around. While on a vehicle, a player moves in the vehicle's own space: each tick they
   first move exactly as far as the vehicle moved, then walk relative to it. They also send their position relative
   to the vehicle, so riders stay glued to it on every screen.

5. **Building.** Each part has an id and a placement (position and rotation) in the vehicle's own space; it can go
   anywhere, turned any way. A player asks the host to place or take a part, and the host checks it fits (its boxes
   don't overlap other parts, and it touches the bed or a part), then tells everyone. Blocks that sit on the 1 m grid
   melt into one smooth shape; others draw their own. Saved designs store each part as
   [type, x, y, z, rotation quaternion]; old grid saves still load. Each part's collision shapes are
   added to the vehicle body, so the vehicle stays one physics body. Players who join late get the full list. Crash
   debris is only for show: every machine makes its own, so it costs no network traffic.

### Physics layers

| Layer | Name | What's on it |
|---|---|---|
| 1 | world | Ground, props, ramps |
| 2 | players | Player characters (they don't collide with each other) |
| 3 | walkable | Each vehicle's invisible "Walkable" body that players stand on |
| 4 | vehicles | Vehicle physics bodies (they only collide with the world and loot) |
| 5 | loot | Loot (hits the world, vehicles and other loot) |

## Next up

1. Level 3 (a new environment, a few new obstacles).
2. Meadow Run polish.
