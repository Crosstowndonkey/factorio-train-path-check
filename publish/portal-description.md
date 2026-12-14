> **Early release: not fully tested yet.** It passes automated tests on Factorio 2.0 and 2.1, but my own checks in the game are not finished. Updates will follow quickly as I complete QA and testing. Please report anything that looks wrong on the [Donkeywork Games Discord](https://discord.gg/AabyFdsP5p).

A train says **No path**. Is the stop missing, is the track disconnected, or can the train see connected rails but find no usable route? Train Path Check takes a snapshot of one train and its current destination.

## How to use it

1. Open **Settings → Controls** and bind **Check train path**. It starts unbound.
2. Find the train, for example through its alert. Hover over a locomotive or wagon on your force.
3. Press your key. The panel gives the result, a red, yellow or green light and, where the check supports it, what to do next. Use **Show break** or **Show destination** if offered, and the round arrow to check again after making changes.

## What the result means

| Result | What to check |
| --- | --- |
| Missing stop | Check the exact name on this surface and force, including any icons. |
| Full or disabled | Check train limits, reservations and circuit conditions. The train's reported state and the current counts can differ. |
| Unattached | The available matching stops have no attached rail. Check their placement. |
| Disconnected | The train's entire rail component was searched. No available attached target was connected. |
| Connected but no route | The engine found no usable route. The cause is unknown. Inspect approach direction and signals. |
| Check found a route | The engine found a route during the check even though the train reported a failure. Check again after dispatch updates. |
| Inconclusive | The panel gives the reason, such as a search limit or a destination on another surface. |

A train with a path, waiting at a station or signal, braking for a signal, in manual mode or without a schedule gets a status message. The check leaves schedules, reservations and rails alone.

## Markers and settings

With a unique destination, a **blue ring** shows the stop or temporary rail for a proven disconnect, rejected route, full or disabled stop or unattached stop. For a disconnect the **orange ring** shows the nearest open rail end on the train's network, measured in a straight line to the destination. It might be a siding. Only the open end is proven. A closed loop may have no open end.

**Show break** requests remote view at that end, and **Show destination** at the blue ring. Changing surfaces clears the snapshot. Rings last up to 20 seconds at normal speed. Turn off **Show temporary train path markers** in per-player mod settings to use text alone.

## Compatibility

Headless tests covered Factorio **2.0.76** and **2.1.25**, each with Base alone, Elevated Rails and Space Age of the matching version. Install the release for your series.

On **2.1.25**, tests included Space Exploration **0.7.64** and a set with se-space-trains **1.1.5** and LogisticTrainNetwork **3.5.3**. Earlier client checks covered a trip from Nauvis to Nauvis Orbit. The checker can inspect a local route to an elevator stop. It cannot route through an elevator or between surfaces.

The panel, rings and map buttons were checked in a 2.1.25 client. Live multiplayer, a graphical 2.0 run, SE descent in a client and saving during a transfer remain unverified.

## FAQ

**Why no ring?** Duplicate names can leave several possible destinations. Missing stops, inconclusive checks and normal statuses also get no rings. Check again if the snapshot expired.

**Will it find the bad signal?** No. It checks a route on demand. It does not analyse traffic, diagnose deadlocks or pinpoint a signal.

**How big a network can it check?** The limits are 16 matching local stops, 512 rails and 1,000 pathfinder steps. A complete physical search can still prove disconnection if the pathfinder runs out of steps. Otherwise a limit can leave the answer inconclusive. Rapid requests share a short cooldown.

Questions, bug reports or ideas: come and chat on the [Donkeywork Games Discord](https://discord.gg/AabyFdsP5p) (#mod-bugs for bugs).

[Source and issues on GitHub](https://github.com/Crosstowndonkey/factorio-train-path-check)
