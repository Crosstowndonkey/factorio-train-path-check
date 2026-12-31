> **Early release: not fully tested yet.** It passes automated tests on Factorio 2.0 and 2.1, but my own checks in the game are not finished. Updates will follow quickly as I complete QA and testing. Please report anything that looks wrong on the [Donkeywork Games Discord](https://discord.gg/AabyFdsP5p).

A train says **No path**, or has been standing at a signal for too long. Is the stop missing, is a signal facing the wrong way, or are two trains waiting for each other? Train Path Check takes a snapshot of one train and tells you what it can find.

## How to use it

1. Press the **Check a train** button on the toolbar and click a locomotive or wagon. Or hover over one and press **Ctrl + Shift + T**.
2. The panel gives the result, a red, yellow or green light and, where the check supports it, what to do next. Use the **Show** buttons if offered, and the round arrow to check again after making changes.

## Every stuck train in one list

Press **List stuck trains** on the toolbar. It shows trains with no path, trains out of fuel, and trains that have been at a signal for over a minute, with the cause and how long. Check one, or go straight to it.

You can also get an alert when a train has been at a signal for a number of minutes you choose (Settings, Mod settings, Per player; off by default).

## No path

| Result | What to check |
| --- | --- |
| Missing stop | Check the exact name on this surface and force, including any icons. |
| Full or disabled | Check train limits, reservations and circuit conditions. The train's reported state and the current counts can differ. |
| Unattached | The available matching stops have no attached rail. Check their placement. |
| Disconnected | The train's entire rail component was searched. No available attached target was connected. |
| One-way signal | Signals allow only the other direction along the way there. They are marked, and the panel says how many. |
| Stop faces the wrong way | Trains can reach that track, but only heading the other way from the stop. Move it to the other side. |
| Train faces the wrong way | The only way there starts backwards and no locomotive faces that way. |
| Cause unknown | Track connects but the engine found no route, and the three causes above don't explain it. |
| Check found a route | The engine found a route during the check even though the train reported a failure. Check again after dispatch updates. |
| Inconclusive | The panel gives the reason, such as a search limit or a destination on another surface. |

## Waiting or braking at a signal

| Result | What it means |
| --- | --- |
| Deadlock | A loop of trains that are each waiting for the next. This train is one of them. |
| Stuck behind a deadlock | Trains further ahead are deadlocked and this one is queued behind them. |
| Blocked by a stopped train | A train in the way, or ahead in the queue, is in manual mode, has no schedule, has no path or is out of fuel. |
| Held by a circuit | A circuit network is keeping a signal closed. |
| Waiting for another train | It says what that train is doing: moving, waiting at a station and so on. |
| Reserved track | The next stretch is empty but reserved, probably for a train on its way. |

A train with a path, waiting at a station, in manual mode or without a schedule gets a status message. The check leaves schedules, reservations and rails alone.

## Markers and settings

With a unique destination, a **blue ring** shows the stop or temporary rail for a proven disconnect, rejected route, full or disabled stop or unattached stop. For a disconnect the **orange ring** shows the nearest open rail end on the train's network, measured in a straight line to the destination. It might be a siding. Only the open end is proven. A closed loop may have no open end.

**Orange rings** also mark the one-way signals, the signal a circuit holds, or the trains in the way. Rings on a waiting train go away once it moves on.

**Show break**, **Show signal** and **Show train** request remote view there, and **Show destination** at the blue ring. Changing surfaces clears the snapshot. Rings last up to 20 seconds at normal speed. Turn off **Show temporary train path markers** in per-player mod settings to use text alone.

## Compatibility

Headless tests covered Factorio **2.0.76** and **2.1.25**, each with Base alone, Elevated Rails and Space Age of the matching version. Install the release for your series.

On **2.1.25**, tests included Space Exploration **0.7.64** and a set with se-space-trains **1.1.5** and LogisticTrainNetwork **3.5.3**. Earlier client checks covered a trip from Nauvis to Nauvis Orbit. The checker can inspect a local route to an elevator stop. It cannot route through an elevator or between surfaces.

The 1.2.0 panel, rings and map buttons were checked in a 2.1.25 client. In 1.3.0 the deadlock, stopped-train, circuit, one-way signal and wrong-side results were checked there too; the others have only been tested automatically. Live multiplayer, a graphical 2.0 run, SE descent in a client and saving during a transfer remain unverified.

## FAQ

**Why no ring?** Duplicate names can leave several possible destinations. Missing stops, inconclusive checks and normal statuses also get no rings. Check again if the snapshot expired.

**Will it find the bad signal?** A one-way signal that blocks the only way, yes. It does not judge your signal layout: a missing chain signal before a junction is only noticed once a train is actually stuck.

**Does it watch my trains?** No. It looks only when you press the key, and only at the chosen train and what is holding it.

**How big a network can it check?** The limits are 16 matching local stops, 512 rails for the gap search, 8,000 rails for the signal search, 10,000 pathfinder steps and a queue of 64 trains. A complete physical search can still prove disconnection if the pathfinder runs out of steps. Otherwise a limit can leave the answer inconclusive. Rapid requests share a short cooldown.

Questions, bug reports or ideas: come and chat on the [Donkeywork Games Discord](https://discord.gg/AabyFdsP5p) (#mod-bugs for bugs).

[Source and issues on GitHub](https://github.com/Crosstowndonkey/factorio-train-path-check)
