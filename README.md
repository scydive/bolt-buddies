# Bolt Buddies (working title)

Co-op physics vehicle builder for 2–4 players. A one-month jam prototype in **Godot 4.4+ (GDScript)**.
Your Godot .NET build opens this project fine; GDScript works in both builds.

## Week 1 status: networked foundation

- Host/join over the network by IP address (ENet, port 7777, up to 4 players)
- Third-person player characters, synced between players, with name tags and per-player colours
- A **moving, turning test platform** you can jump onto and ride. It stands in for the vehicle.
- A shared network clock, so scheduled movement shows up in the same place on every machine

## Controls

| Key | Action |
|---|---|
| WASD | Move (physical keys, so it works on any keyboard layout) |
| Space | Jump |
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
scripts/main.gd          Menu wiring, the host spawns/removes players
scripts/player.gd        Movement, camera, network sync, riding logic   <- read this one first
scripts/moving_platform.gd  Test "vehicle" driving a figure-8
scripts/menu.gd          Menu UI
shaders/grid_ground.gdshader  Checkerboard ground
```

## How the networking works

1. **Host authority.** The host (peer id `1`) decides what exists. It spawns a `Player` node for every peer, and the
   `MultiplayerSpawner` copies those nodes to everyone else.
2. **Player ownership.** Each player node is named after its owner's peer id. That owner moves it, and everyone else
   follows the owner's updates smoothly. This is the right trade-off for a co-op game: your own controls never feel laggy.
3. **Riding (the important part).** When you stand on something in the `rideable` group, your position is sent
   **relative to that object**. Other machines place you relative to their own copy of it. That keeps riders glued to a
   moving vehicle on every screen. The week 2 vehicle only needs to join the `rideable` group to get this.

## Next up (week 2)

- Replace the scripted platform with a real physics vehicle (a `RigidBody3D` or `VehicleBody3D`). The host simulates
  it and sends its position to clients.
- Driver seat: a player sits in it, and their input goes to the host.
- Grid-snapped parts that players can attach together, and parts that break off on hard hits.
