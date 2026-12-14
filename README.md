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
- A jump ramp straight ahead of the vehicle.
- Physics interpolation is on, so movement looks smooth on high-refresh monitors.

## Controls

| Key | Action |
|---|---|
| WASD | Move, or drive when in the driver seat (physical keys, so it works on any keyboard layout) |
| Space | Jump, or handbrake when driving |
| E | Take the driver seat (stand near it) or get out |
| R | Flip the vehicle back onto its wheels |
| Mouse | Look |
| Esc | Free the mouse. Click to capture it again |

## Test multiplayer on one PC

1. Open the project in Godot.
2. Go to **Debug → Customize Run Instances…**, tick **Enable Multiple Instances**, and set the count to **2** (or more).
3. Press **F5**. Two windows open.
4. In one window, click **Host**. In the other, click **Join** (the address is already `127.0.0.1`).

Shortcut: in that same dialog, you can give each instance launch arguments so it hosts or joins straight away:
- Instance 1: `-- --host --name Alice`
- Instance 2: `-- --join 127.0.0.1 --name Bob`

## Play with friends

- **Same network (LAN):** the host finds their local IP (for example `192.168.1.23`, from `ipconfig`) and friends join with it.
- **Over the internet:** the host forwards **UDP port 7777** on their router, and friends join with the host's public IP.
  - The easier way is a virtual LAN tool (Tailscale, ZeroTier and similar), then use the LAN address.
  - Steam lobbies can come later if there's time.
- Windows Firewall will ask the host to allow Godot or the game the first time. Click allow.

## Project layout

```
autoload/network.gd      Host/join, player join/leave events, shared clock (autoload "Network")
scenes/main.tscn         Test world, menu, player spawning
scenes/player.tscn       Player character + MultiplayerSynchronizer
scenes/vehicle.tscn      The vehicle: body, wheels, driver seat
scripts/main.gd          Menu wiring, the host spawns/removes players
scripts/player.gd        Walking, driving, riding, camera, network sync   <- read this one first
scripts/vehicle.gd       Vehicle simulation (host) and snapshot playback (clients)
scripts/menu.gd          Menu UI
shaders/grid_ground.gdshader  Checkerboard ground
```

## How the networking works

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

### Physics layers

| Layer | Name | What's on it |
|---|---|---|
| 1 | world | Ground, props, ramps |
| 2 | players | Player characters (they don't collide with each other) |
| 3 | walkable | Each vehicle's invisible "Walkable" body that players stand on |
| 4 | vehicles | Vehicle physics bodies (they only collide with the world) |

## Next up (week 2b)

- A garage area with loose parts: frame block, wheel, engine, ramp, booster.
- Players carry parts and snap them onto the vehicle's grid. The host checks each placement and adds the part to the
  vehicle, so the whole vehicle stays one physics body.
- Hard hits knock parts off as loose debris.
