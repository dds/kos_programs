# Rendezvous and docking

This is a staged flight test. Source fixtures pass; the replacement planner,
finite braking burn, attitude control and docking-part APIs still need native
validation. Start with a preview and a quicksave. The current two oppositely
orbiting surveyors are **not** the test pair; leave them mapping.

## Minmus surface to orbit docking test

The intercept requires both vessels to orbit the same body. To meet a vessel
around another body, fly a transfer and capture there first. Automatic
cross-body routing and post-docking mission selection are still open.

1. Fit each craft with an awake kOS core, power, reaction wheels, communications
   and one compatible, unobstructed port tagged `docking_port`. Use axial ports
   for this test. Leave room for both hulls and arrays. The code checks the
   ports and approach geometry but cannot predict collisions between parts.
2. Launch **Espoir-Minmus-Target** from Kerbin with `minmus_rdv_target`.
   Leave it at DONE in its 35 km polar orbit. An existing uniquely named target
   can also work if its plane crosses the landing latitude and its Minmus
   periapsis is at least 17.5 km. Keep the target passive.
3. Land **Espoir-Minmus-Chaser** with `minmus_lander` or use an equipped
   Espoir already on Minmus. The active restartable stage must lift the
   chaser on Minmus and cover ascent, intercept, braking and 100 m/s reserve.
   Bring balanced RCS translation in both directions on all three axes and
   propellant. Verify the jet directions in the editor. Use wheels for attitude.
4. Quicksave. At a settled DONE, SURFACE_REVIEW or SCIENCE_OPS prompt, open
   the port, activate the engine at zero throttle and leave RCS and Abort off.
   Use 1x with a link, no node and no interrupted burn. **This command replaces
   the previous mission and overrides. It has no automatic return leg.**

   ```kerboscript
   RUNPATH("0:/cmd/minmusrdv.ks").
   ```

   For another target pass its vessel name as the second argument. Check the
   printed name. Run `REBOOT.` when ready. PRELAUNCH arms after 30 seconds.
   Use Space to accept the prompts or H to hold. The planner ranks plane
   crossings using the actual launch site, a 600 s ascent estimate and a
   90° target lead. Keep the chaser active. Watch the KAC reminder at T−30 s
   and return to 1x. The countdown owns liftoff. The chaser parks at 15 km,
   then RDV and MATCH fly automatically. Allow archive access for the solver.
5. At DONE confirm matched flight within 150 m and below 0.2 m/s relative
   speed. **Quicksave again.** The craft can drift. Stay at 1x with both cores
   running, RCS off, both ports ready and a link to load the commands.
   Switch to the target and run

   ```kerboscript
   RUNPATH("0:/cmd/dock.ks","receive","Espoir-Minmus-Chaser").
   ```

   It holds the initial line to the chaser for up to 15 minutes. Switch back
   to the chaser, let the target settle and inspect the geometry with

   ```kerboscript
   RUNPATH("0:/cmd/dock.ks","check","Espoir-Minmus-Target").
   ```

   Start only with a clear path, port separation 40–240 m, relative speed
   at most 0.2 m/s, receiver pointing within 10° and turning at most 0.2°/s.
   **This next command flies to contact.**

   ```kerboscript
   RUNPATH("0:/cmd/dock.ks","approach","Espoir-Minmus-Target").
   ```

   Watch the approach on the chaser. It uses RCS to center on the target
   axis, limits commanded closing speed to 0.5 m/s and slows to 0.04 m/s
   near contact. Abort stops commanding translation. Momentum remains, so
   monitor drift and take over if necessary. No automatic retry or retreat.
   Confirm the joined vessel in KSP. Magnetic attachment alone does not
   count. A logged `result=docked` requires both ports to report docked states
   and reciprocal partners. A vessel merge can interrupt the scripts.

Save both boot logs and `0:/logs/archive/_diagnostics/dock_<craft>_<UT>.log`
from each core. The source tests cover propagation and simulated translation.
The first flight still needs to verify port axes, control authority, drift and
native capture. See [port states](https://ksp-kos.github.io/KOS/structures/vessels/dockingport.html)
and [RCS translation](https://ksp-kos.github.io/KOS/commands/flight/raw.html).

## Attended undocking

Quicksave first. Stop both docking programs and leave the other CPU idle.
Use one core at DONE, SCIENCE_OPS or SCANSAT_OPS in a stable orbit with
the combined ship active, a link, 1×, RCS and Abort off, idle controls,
no maneuver and rotation at or below 0.2°/s.

```ks
RUNPATH("0:/cmd/undock.ks").
```

The preview requires exactly two fully docked, reciprocal ports tagged
`docking_port`. For a custom shared tag use
`RUNPATH("0:/cmd/undock.ks","check",-1,-1,"my_ports").`
Verify the vessel and port IDs, then run the printed release command once.
It checks the pair again after half a second and calls
[kOS UNDOCK](https://ksp-kos.github.io/KOS/structures/vessels/dockingport.html)
once. The ship split can interrupt the script. Verify both vessels and
control drift manually. There is no powered retreat, retry or automatic
mission change.

## Two-launch Espoir rehearsal in low Kerbin orbit

Use two separately launched probes with working reaction wheels, power,
antennas and a kOS core each. Give the chaser a restartable, throttleable
engine with adequate fuel in its active stage. Leave RCS off for this test.
For port alignment, tag one compatible port on each craft `docking_port`.
Without the tags the orientation test uses the bows.

1. Launch **Espoir-Kerbin-Target** with `kerbin_rdv_target`. Use that exact
   unique name. Wait for `DONE` in a roughly circular 130 km equatorial
   orbit. Leave the probe passive with no planned maneuvers. Check charging
   before switching away. Both test profiles skip automatic solar turns at
   completion, including on a subsequent boot.
2. Quicksave and launch **Espoir-Kerbin-Chaser** with `kerbin_rdv_chaser`.
   Use Space to accept the rendezvous window, or let the 30 s timer expire.
   H holds. The chaser measures the named target's orbit and aims for
   100 km so it gains on the target. The initial timing assumes 300 s to
   insertion and 55° target lead over the rotating pad. Near KSC the profile
   permits a due-east launch when both latitude magnitude and target
   inclination are within 0.25°. The intercept still uses the actual planes.
3. Stay on the chaser. **RDV plans and executes automatically after PARK.**
   MATCH brakes and approaches under main engine control. The planner
   allows 500 m/s including predicted matching and a 10 m/s margin.
   MATCH rechecks its own 500 m/s cap. Both protect 100 m/s. Auto-warp
   is off. Watch the alarms and stay at 1× during close approach.
4. Check the final separation and speed. Success means within 150 m at
   less than 0.2 m/s. This is a snapshot and drift continues after the
   prompt. Neither probe keeps station. Only rehearse alignment while
   separated by 50–2,000 m at no more than 0.2 m/s. Both cores must be
   awake, unpacked and connected to the archive to run these commands.

On the target, run

```kerboscript
RUNPATH("0:/cmd/docktest.ks","hold","Espoir-Kerbin-Chaser").
```

Switch back to the chaser and run

```kerboscript
RUNPATH("0:/cmd/docktest.ks","check","Espoir-Kerbin-Target").
RUNPATH("0:/cmd/docktest.ks","align","Espoir-Kerbin-Target").
```

Stop here. These profiles never command contact. For a failed intercept or
match, save the boot logs covering PRELAUNCH, PARK, RDV and MATCH. Check
the retained node and burn report before retrying. The manual steps below
are for separate tests and recovery. Do not repeat an automatic burn.

## Set up the vessels

- Use distinct names, for example `Chaser` and `Target`. Begin in safe orbits
  around the same body, preferably similar altitude and orbital plane **and
  direction**. Inclination alone does not describe the plane: LAN matters too.
- Finish/stop the survey and use its SCIENCE_OPS, SCANSAT_OPS or DONE prompt.
  Keep the chaser active, Abort clear, throttle zero, at1x, with no maneuver or
  interrupted burn. The commands preserve the selected mission and profile.
- Keep the target passive. Its kOS core can remain asleep during the distant
  intercept; both cores must be awake and unpacked for the close rehearsal.
  These commands do not change physics loading distances or core boot files.
  An awake core must also have the intended script running.
- For later capsule docking, tag the intended docking port `docking_port` on
  each vessel, or pass the same alternative tag to `docktest`. Existing part
  tags remain unchanged. With no such tag on a vessel, its control-reference
  forward axis and bounds envelope supply a bow endpoint. Duplicate tags or
  a tag on a non-port fail explicitly. Untagged ports are not guessed.

## Plan, burn, then match velocity

On the chaser, with an archive connection:

```kerboscript
RUNPATH("0:/cmd/rendezvous.ks", "preview", "Target").
```

This searches and records a comparison, then removes its own preview node.
It budgets departure **and** velocity matching, plus10m/s correction margin.
Defaults are500m/s total planned maneuver allowance and100m/s retained fuel;
the selected profile's excursion/RDV/MATCH reserve can only increase that
retained amount. For explicit alternative limits:

```kerboscript
RUNPATH("0:/cmd/rendezvous.ks", "preview", "Target", 800, 150).
```

The search uses bounded, zero-revolution Lambert arcs in three dimensions,
over departures spanning roughly two orbital periods. It tests up to eight
affordable candidates against native maneuver propagation. It aims500m
radially outside the target, not at its centre. Both predicted orbits must
retain10km surface/atmosphere clearance. A limited search can miss a feasible
transfer; failure is not proof of impossibility. The prediction is impulsive,
not a finite-burn collision certificate.

After inspecting the preview report, repeat with `plan`, inspect the node in
the map, and execute through the regular burn executor:

```kerboscript
RUNPATH("0:/cmd/rendezvous.ks", "plan", "Target").
RUNPATH("0:/cmd/exnode.ks").
```

After that burn completes, explicitly run:

```kerboscript
RUNPATH("0:/cmd/rendezvous.ks", "match", "Target").
```

If you already have a nearby, slowly moving target, start with `match` rather
than trying to manufacture another tiny intercept maneuver.

This may schedule a velocity-match burn **before** closest approach, using the
normal executor's KAC/solar/alignment/cutoff checks. It then uses bounded
relative-velocity pulses and resident1x coasts to reach a150m review stand-off
with relative speed below0.2m/s. Main-engine turns take time: no automatic
translation is attempted inside50m, no automatic staging is provided, and
poor alignment, motion of the target, a stage change, stale command, loss of
context, insufficient reserve or exhausted impulse allowance stops the test.
Native engine lag and turn capability remain unproven.

Failed/interrupted maneuver nodes and executor reports are preserved. A
failed non-node approach pulse records `rendezvous_active` and never resumes
on reboot. Only after reviewing it and manually restoring a separated
(>=150m), safe, velocity-matched idle orbit can you acknowledge that flag:

```kerboscript
RUNPATH("0:/cmd/rendezvous.ks", "reset", "Target").
```

This does not clear the normal executor's interrupted burn or delete a node.
Do not use reset to bypass an unfinished braking maneuver.

## Rehearse orientation on both cores

Once the pair is velocity-matched and within2km, activate the target and run:

```kerboscript
RUNPATH("0:/cmd/docktest.ks", "hold", "Chaser").
```

This holds its selected port/bow toward the chaser at zero throttle for at
most10minutes. It stays resident after you switch vessels, with a KAC expiry
alarm and a clock fallback. Both craft must remain at1x. It releases on loss
of the stand-off/motion/context limits. It does not survive a core reboot;
restart it explicitly after reviewing the scene.

Return to the chaser and run:

```kerboscript
RUNPATH("0:/cmd/docktest.ks", "check", "Target").
RUNPATH("0:/cmd/docktest.ks", "align", "Target").
```

`check` only reports. `align` turns at zero throttle and requires1second of
settled alignment, with both angular rates<=0.1deg/s, pointing/opposition
errors<=2deg and relative speed<=0.2m/s. It releases to SAS at the prompt;
target `hold` stays resident until its expiry. RCS is disabled during the
turn and its prior setting restored afterward. Neither command closes the
remaining gap. Sideways endpoint error is reported independently.

With real ports, `docked=True` requires reciprocal native PARTNER links.
For a bow fallback, even a zero bounds gap does **not** establish contact or
force transfer. The rehearsal never commands contact. Use the separate
`dock.ks` procedure above with compatible ports for a physical attempt.

Reports go directly to `0:/logs/archive/_diagnostics/` as
`rendezvous_<craft>_<UT>.log` and `docktest_<craft>_<UT>.log`. Normal maneuver
execution remains in the craft's regular boot log. Capture the preview first,
then the match/attitude reports before trying closer operations.

Endpoint APIs: [kOS docking ports](https://ksp-kos.github.io/KOS/structures/vessels/dockingport.html)
and [bounds](https://ksp-kos.github.io/KOS/structures/vessels/bounds.html).
