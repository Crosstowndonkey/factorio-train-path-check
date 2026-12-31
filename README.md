# Train Path Check

A Factorio mod: [download it from the mod portal](https://mods.factorio.com/mod/train-path-check). Questions and bug reports: [Donkeywork Games Discord](https://discord.gg/AabyFdsP5p).

Train Path Check explains why one train has no path, or why it is standing at a signal. For no path it checks for missing, full, disabled or unattached stops, disconnected rails, one-way signals, a stop on the wrong side of the track and a train facing the wrong way. At a signal it finds deadlocks, stopped trains ahead, circuit-held signals, reserved track and other trains in the way.

## How to use it

1. Press the **Check a train** button on the toolbar, then click a locomotive or wagon of yours. Or hover over one and press **Ctrl + Shift + T** (change it in **Settings → Controls**).
2. To find the train first, press **List stuck trains** on the toolbar, or use Factorio's own train alert.
3. The list shows trains with no path, trains out of fuel, and trains that have been at a signal for over a minute, the longest wait first, with the cause. **Check** opens the panel for one, **Show** goes to it.
4. Read the panel at the left of the screen: a red, yellow or green light, what was found and, where the check supports it, what to do next. Drag it by its title bar. The round arrow checks the same train again (at most once a second). Press the cross, **Esc**, or **E** to close it.

Install the release for your Factorio series. Version 1.4.0 is the Factorio 2.0 build (Base 2.0.36 or later) and 1.4.1 is the same code for Factorio 2.1. Space Age is optional. Checking or listing trains leaves them and their schedules unchanged.

**Alerts:** the per-player setting **Alert when a train waits at a signal (minutes)** shows a map alert for trains stuck at signals. It is off (0) by default. Factorio already has its own alerts for no path and out of fuel.

The mod only writes down when a train starts or stops waiting. It counts from when it was added to a save, and the list shows 40 trains at most.

## Temporary markers

For a unique bad destination, look for a blue ring at the stop or rail waypoint. If the tracks are proven disconnected, an orange ring shows the closest open rail end on the train's connected track, measured in a straight line to the destination. This can be a siding. It tells you where track ends, without guessing which piece you intended to build. A closed component may have no open end.

When there is an orange ring, **Show break** requests remote view there and **Show destination** requests it at the blue ring. A blue ring standing alone has just **Show destination**. It works while the markers are active and the player controller allows it. Changing surfaces clears the snapshot. Duplicate names, missing stops and inconclusive checks have no markers. A rejected route has no known cause and only the destination can be marked.

Rings are private and last up to 1,200 ticks (20 seconds at normal speed). Close the panel or check again to remove them. The text remains a snapshot after track changes. Disable **Show temporary train path markers** in per-player mod settings for text alone.

The 1.2.0 panel, the rings and both map buttons were checked in a 2.1.25 client; the 1.3.0 deadlock, stopped-train, circuit, one-way signal and wrong-side results were checked in one too. Multiplayer was checked on 2.1.28 with a server and two players, one joining while the other was using the panel and the list. The toolbar buttons, the list, the alert and clicking a train were checked with a real mouse on 2.1.28. Graphical 2.0 and a client elevator descent still need testing.

## How to read the results

- Named stops are matched by exact name, force, and surface. Another matching stop on the train's surface can supply a route. If a stop matches on another surface and the local search finds no stop or only disconnected available endpoints, the result is inconclusive.
- Availability is based on the engine's current stop filters. A count of reservations is a snapshot. Dispatch, reservations, fuel, and signal passage are still governed by the live train simulation.
- A disconnected result means an exhaustive rail search found no connection to an available, attached destination. A connected-but-rejected result means some track connects, but the pathfinder could not use it in the check. The checker then walks the rails the way a train drives them, obeying one-way signals. If that shows a signal, stop or locomotive facing the wrong way, it says so; otherwise the cause stays unknown.
- At a signal, the checker looks at the blocks the train needs next (through chain signals to the first rail signal), finds the trains standing in them and follows who is waiting for whom. A deadlock means each train in a loop is waiting for the next; one of them may still find another route. A "reserved" result is inferred from an empty block behind a closed signal.
- When no ring is drawn, endpoint coordinates show where to inspect the destination. Use Factorio to inspect individual rails and signals.
- Large searches can return an inconclusive result. The checker considers up to 16 matching local stops, 512 rails when looking for a gap, 8,000 when looking for a signal fault, 10,000 pathfinder steps and a queue of 64 trains. Repeated requests are throttled.
- Concrete temporary and interrupt destinations can be checked. Custom cross-surface routing and unresolved dispatcher destinations are outside the scope of the check.

## Compatibility

In the Factorio 2.1.25 client we checked locomotives and wagons at 100% and 150% UI scale. We also checked a space locomotive before and after an elevator trip from Nauvis to Nauvis Orbit. Both cross-surface destinations gave an inconclusive result.

Headless tests used Factorio 2.0.76 and 2.1.25 with the base game, Elevated Rails and full Space Age. The Space Age tests checked trains on Nauvis, Vulcanus, Fulgora, Gleba, Aquilo and a platform with script-built rails. The tests also exercised Quality and the Recycler prototype. A save made on 2.0 can be upgraded to 2.1. Factorio saves cannot be downgraded from 2.1 to 2.0.

With Space Exploration 0.7.64 and se-space-trains 1.1.5 on Factorio 2.1.25, headless tests checked trains before and during elevator transfers in both directions between Nauvis and Nauvis Orbit. Schedule, active index, fuel and cargo matched runs with Train Path Check disabled. The checker reports remote-only destinations as inconclusive and can diagnose the local track to an elevator stop.

On 2.0.76, Castra 0.5.4 loaded alongside the checker. The installed Space Exploration and LTN versions require 2.1, so the 2.0 elevator tests could not run with those releases. On 2.1.25, tested mod sets included Cybersyn 2.2.2, LogisticTrainNetwork 3.5.3 with and without LtnManager 0.6.0, Krastorio 2 2.1.4, ElectricTrains 1.4.9 with Minimalist Rails 2.0.9, Muluna 2.9.15, Maraxsis 1.42.1, Cerys 4.25.0 and Corrundum 1.0.51.

## Development

Run `tools/run_tests.sh` for 2.1, `FACTORIO_VERSION=2.0 tools/run_tests.sh` for 2.0, or `tools/run_tests.sh both` to test both and verify the save upgrade. Set `KEEP=1` to retain the isolated logs and saves. The `compat` and `elevator` modes also accept `FACTORIO_VERSION`. Run `tools/package.sh` to build and check both release archives. The 2.1 zip goes in `dist/` and the 2.0 zip in `dist/2.0/`. `tools/make_release.py` then makes the two numbered zips for the portal. The mod-compatibility and elevator tests need copies of those mods, which are not included here.

MIT license.
