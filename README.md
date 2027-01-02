# Komptroller

Open-source Kerbal mission governance for career mode: purposeful planes,
useful rovers, efficient rockets, tidy relays, and shiny things with jobs. Do
you like swarms of stuff? Built for fans of functional government, low part
counts, wheels, reusable infrastructure, a pristine homeworld, and the *ahem*
best technology available to a small green civilization with a fully
open-source hive mind updated for the second quarter of the 21st century.

Technically, Komptroller is KerbalScript (kOS) mission automation for Kerbal
Space Program: autonomous, reboot-safe flight computers for rockets,
airplanes, spaceplanes, hover drones, rovers, and EVA kerbals, driven by
executable mission config profiles with progressive code loading to fit tiny
in-game processors.

- **Operating a flight?** Start at [Quick start](#quick-start) and
  [Operations](#operations).
- **Building a mission?** See [Mission profiles](#mission-profiles) and the
  vehicle sections.
- **Writing code?** See [Architecture](#architecture),
  [Extending](#extending-the-system), and `CLAUDE.md` for conventions.
- **Following current work?** See [TASKS.md](TASKS.md) for active changes,
  queued improvements and outstanding flight validation.

## Quick start

1. In the VAB/SPH, set the kOS processor's boot file to `boot/boot.ks`.
2. Name the vessel either `VEHICLE-TARGET-PAYLOADS...` (legacy hints, e.g.
   `FR3-MUN-SCANSAT-01`) or a friendly name whose first word is the vehicle
   id (`FR3 Mun Mapper 1`).
3. Launch to the pad/runway. Boot opens the console just before the startup
   chime, syncs code from the archive, shows the mission profile picker (when
   profiles exist under `missions/<vehicle>/`), and runs the vehicle script.
4. Press any key after boot starts, during the manual-mode window, for
   **manual mode**; otherwise the mission auto-resumes from saved state.

## Operations

### Breaking into a running mission

Action group **0** toggles power on the kOS processor and its terminal.
Pressing `0` a few times power-cycles the CPU, forcing a reboot — then the
manual-mode window gives you a console. On multi-CPU ships the
dormant **zombie** core can reboot every other CPU remotely
(`RUNPATH("0:/cmd/zombie.ks").` from its terminal while linked).

### Operator commands

Run from a manual-mode terminal while linked. Commands are archive tools:
use `0:/cmd/...`; boot does not install phase commands onto the local volume.

| Command | What it does |
|---|---|
| `RUNPATH("0:/cmd/goto.ks", "Minmus").` | Route to any body/vessel (see [goto](#universal-routing-goto)) |
| `RUNPATH("0:/cmd/restartflightplan.ks").` | Rewind the phase machine for the next sortie/leg |
| `RUNPATH("0:/cmd/returntokerbin.ks").` | Full automated moon→Kerbin return (escape/MCC/aerobrake/descent) |
| `RUNPATH("0:/cmd/returnshallow.ks").` | 53 km moon→Kerbin return; keep engine/tank through aerobraking, then separate for parachute descent |
| `RUNPATH("0:/cmd/returncheck.ks").` | Plan a 53 km Mun/Minmus→Kerbin departure for review, with KSC targeting off; prints cost, remaining fuel and predicted Pe without burning or changing phase |
| `RUNPATH("0:/cmd/entrycheck.ks").` | Read-only Kerbin capsule preview. Supply measured along-track and rightward offsets in km to estimate touchdown, KSC miss and nearby ocean options |
| `RUNPATH("0:/cmd/aeroassist.ks",1).` | Enable fuel-assisted aerobraking at the next boot; `0` disables (RO9 defaults enabled) |
| `RUNPATH("0:/cmd/entrynow.ks").` | Resume blocked AEROBRAKE immediately in passive surface-retrograde mode, then normal DESCENT; retains interrupted burn/node, no reboot or powered corrections |
| `RUNPATH("0:/cmd/reentryresume.ks").` | Verify an already-achieved Kerbin Pe repair after a tiny-residual abort; accepts only a stopped safe orbit and matching/deleted node, then operator reboots |
| `RUNPATH("0:/cmd/reentrype.ks",53000).` | Restore Kerbin entry Pe at the upcoming apoapsis from an outbound orbit outside atmosphere; validates the native node, executes, preserves the mission |
| `RUNPATH("0:/cmd/directreturn.ks").` | From a landed Mun/Minmus craft, model a single-stage direct ascent to Kerbin Pe 53 km with a 20 m/s reserve; preview only, no launch or mission change |
| `RUNPATH("0:/cmd/returnrescue.ks").` | Repair an in-flight Kerbin return and resume at MCC |
| `RUNPATH("0:/cmd/returnmcc.ks","keep",0).` | Release the reserve at a held return MCC while keeping the entry corridor and burn cap. Reboot to plan. Vacuum braking keeps its protected reserve |
| `RUNPATH("0:/cmd/returnmcc.ks",52000,0).` | Retarget a held Kerbin-return MCC to52km and explicitly release its50m/s reserve; reboot to plan within live fuel. Keeps the mission, staging and entry policy |
| `RUNPATH("0:/cmd/kerbinrecover.ks").` | Inspect the live current/predicted Kerbin orbit and stage fuel; archive a report without changing the mission. Pass `"apply"` to configure shallow recovery with optional KSC targeting and reboot into MCC |
| `RUNPATH("0:/cmd/resumeburn.ks").` | After inspection, continue an interrupted XING burn now using its retained node |
| `RUNPATH("0:/cmd/ikeparking.ks").` | Update an unflown Espoir Ike mission's old 2,880 km Duna capture at the stopped CAPTURE prompt. Keep the node. Use a link, idle controls and 1× with over 600 s to the node. Verify the new 1,600 km Ap and no Ike encounter, then `REBOOT.` with the link. |
| `RUNPATH("0:/cmd/ikeparking.ks","fly").` | **Authorizes timed capture** on the same old node. Requires over 60 s to the node through validation. At 1× it retargets, aligns and executes through CAPTURE. Wait for success before rebooting into IKE_SETUP. |
| `RUNPATH("0:/cmd/shaperetry.ks").` | Clear an interrupted SHAPE attempt in stable orbit, retaining mission/targets/budget; then reboot to replan from the achieved orbit. Preserves unrelated nodes |
| `RUNPATH("0:/cmd/shapebudget.ks",1500).` | Allow1500 m/s further SHAPE corrections; preserves recorded spending, per-burn cap and fuel reserve. Reboot to replan |
| `RUNPATH("0:/cmd/enginelimits.ks").` | Inspect every remaining engine's thrust limit; pass `100` to explicitly reset positive limits while idle. Preserves zero-limit engines |
| `RUNPATH("0:/cmd/arrival.ks", "review").` | Inspect a retained partial arrival; actions `accept` / `replan`, optional capture Ap in km |
| `RUNPATH("0:/cmd/arrival.ks", "budget", 100).` | Allow up to 100 m/s of further arrival corrections; preserves capture/return reserves and does not burn |
| `RUNPATH("0:/cmd/arrival.ks", "plan").` | Preview an arrival correction and hold for review; does not burn or advance the mission |
| `RUNPATH("0:/cmd/arrival.ks", "status").` | Show actual arrival Pe, capture fuel estimate, correction spending and interrupted-burn reason without flying |
| `RUNPATH("0:/cmd/assistsearch.ks").` | Manually search for a missing assist encounter around the existing node using the selected Espoir profile; restores the node and archives the candidate/diagnostics, never burns |
| `RUNPATH("0:/cmd/earlycapture.ks").` | **Executes** temporary capture for conflicting arrivals. Stop the wait at 1× with the original unflown CAPTURE node, link and Abort clear. Mun 4A1 return needs 140–1,200 s to Pe and 10–20 km Pe. Minmus contract return needs 140–450 s and 13–20 km Pe. Check actual Pe/Ap and wait for `CAPTURE SAFE` before switching. Reboot later for SHAPE. |
| `RUNPATH("0:/cmd/munassist.ks").` | [Compare a Mun flyby to direct Minmus transfer](#mun-flyby-preview) manually. Eligible polar flights show the [XING menu](#minmus-departure-menu) automatically |
| `RUNPATH("0:/cmd/evecheck.ks").` | Compare direct and Eve-assisted Kerbin returns after Moho exit at an unapproved SOLAR_RETURN hold. Uses temporary nodes only |
| `RUNPATH("0:/cmd/evereturn.ks").` | Request a fresh Eve return at the same hold. Press **E** to approve a qualifying route and science rack release, then `REBOOT.` to schedule it |
| `RUNPATH("0:/cmd/bplanecheck.ks").` | Read-only archived arrival snapshot: native patch elements/state vectors, B-plane consistency and last executor report; run at1x with idle controls |
| `RUNPATH("0:/cmd/flybyscience.ks",1).` | Enable optional science on configured flybys at the next reboot; `0` disables it. Adds no maneuver allowance |
| `RUNPATH("0:/cmd/airtest.ks").` | Airplane assist shakeout card (see [Aircraft](#aircraft)) |
| `RUNPATH("0:/cmd/setphase.ks", "PHASE").` | Force a phase, keep the mission |
| `RUNPATH("0:/cmd/hoproute.ks", LIST(LIST(lat1,lng1),LIST(lat2,lng2)),700).` | Save local airless rocket hops while landed; replace coordinates, review, then reboot. Stops after every landing and prints commands to continue or return. Last argument reserves return dV |
| `RUNPATH("0:/cmd/hop.ks").` | Suborbital rocket hop to the selected same-body waypoint. First hop saves a route; reboot to launch. At an existing hop review, validates and launches the next selected waypoint through the shared review action |
| `RUNPATH("0:/cmd/hop.ks",lat,lng).` | Set the next hop by latitude and longitude in degrees, including at an existing hop review. Check the coordinates, then `REBOOT.` to fly. |
| `RUNPATH("0:/cmd/hop.ks",1000).` | Search up to 1,000 m around the selected waypoint for a flatter site. Review the result and reboot to launch |
| `RUNPATH("0:/cmd/hopnext.ks",3).` | Select site 3 of a saved hop route without igniting; reboot when ready. Omit the number for a site menu; 0 selects the configured return |
| `RUNPATH("0:/cmd/minmusrecover.ks").` | Select RO8 landing recovery; use argument `"waypoint"` for a visually chosen selected site without SCANsat coverage; then reboot |
| `RUNPATH("0:/cmd/resetmission.ks").` | Clear the profile; next boot shows the picker |
| `RUNPATH("0:/cmd/dump.ks").` | Print persistent state |
| `RUNONCEPATH("0:/cmd/trimstate.ks").` | Remove bulky stale state keys after a tight-storage boot |
| `RUNPATH("0:/cmd/convertstatejson.ks").` | Convert legacy SimpleJSON state to native kOS JSON |
| `RUNPATH("0:/cmd/logs.ks").` | Archive the current boot's flight log to KSC |
| `RUNPATH("0:/cmd/burnreport.ks").` | Print the latest maneuver cutoff and subsequent accepted mission handoff, retained across reboots |
| `RUNPATH("0:/cmd/escaperecover.ks").` | Reconcile a stopped ESCAPE with a small residual and a verified safe parent-body orbit; checkpoint COAST, then reboot. Never re-burns the old departure |
| `RUNPATH("0:/cmd/burnclear.ks").` | Explicitly dismiss a stopped manual review burn's residual-only tail up to0.25m/s after deleting its node; safe enabled airless review orbit required. Keeps phase, reports and budget |
| `RUNPATH("0:/cmd/burncheck.ks").` | Read-only ignition check: engine availability, autopilot suppression, CPU roles/IPU, and timed throttle-governor probes against the retained node; never fires engines |
| `RUNPATH("0:/cmd/deorbitcheck.ks").` | Read-only deorbit snapshot: keep the suspect node attached and run in manual mode with an archive link; saves and verifies the report under `0:/logs/archive/_diagnostics/` |
| `RUNPATH("0:/cmd/deorbitcompare.ks").` | Compare the attached airless deorbit with upcoming passes for the locked site. Run at a stopped `LAND_DEORBIT` prompt, linked at 1×, at least 600 seconds before the node. |
| `RUNPATH("0:/cmd/deorbitretry.ks").` | Discard an unflown deorbit and reboot to replan for the same target. KSC returns require the single unchanged saved node or no node. Committed burns and unsafe orbits block retry. |
| `RUNPATH("0:/cmd/landingreserve.ks",700).` | Set this Minmus return lander's first approach reserve to 700 m/s for one landing. Use 900 to restore the two-site default. |
| `RUNPATH("0:/cmd/landingcheck.ks").` | Print and archive landing hardware, current-stage dV, next-stage acceleration and the last brake decision; requires an archive link |
| `RUNPATH("0:/cmd/divertcheck.ks").` | Archive nearby raw terrain heights/slopes, correction-time estimates, policy/hardware and a copy of the flight log; no flight control; sample limit/spacing optional |
| `RUNPATH("0:/cmd/landfallback.ks").` | Permit a checked local fallback during a committed airless LAND_ASSIST/LAND descent; requires zero throttle, then reboot; preserves the return mission and phase |
| `RUNPATH("0:/cmd/landingstages.ks", 2).` | Save a verified per-flight landing stage floor: stage 2 and above may be used; stage 1 is reserved for ascent/return; requires automation stopped and zero throttle |
| `RUNPATH("0:/cmd/landingdisposal.ks").` | Save an optional transfer-stage handoff at 80 m/s horizontal speed with a 700 m/s lander reserve; preserves node, phase and other overrides; pass `0` to restore fuel-first staging |
| `RUNPATH("0:/cmd/transferretry.ks").` | Clear a no-thrust XING attempt after deleting its node; then reboot to replan from low Kerbin orbit |
| `RUNPATH("0:/cmd/scan.ks", "status").` | SCANsat/science: `start` / `status` / `transmit` |
| `RUNPATH("0:/cmd/scanorbit.ks").` | Preview economical scan-track changes using the live SCANsat map; `"plan"` retains the best useful node for manual execution |
| `RUNPATH("0:/cmd/rendezvous.ks","preview","Target").` | Preview a same-body intercept budgeting arrival braking; `plan` retains a node, `match` stops nearby. See [rendezvous testing](docs/RENDEZVOUS.md). |
| `RUNPATH("0:/cmd/docktest.ks","check","Target").` | Diagnose labeled docking-port or fallback bow geometry; `hold`/`align` rehearse attitude at zero throttle, with no contact burn |
| `RUNPATH("0:/cmd/minmusrdv.ks").` | Replace a landed Espoir mission with a timed ascent to meet `Espoir-Minmus-Target`. Reboot when ready to launch. |
| `RUNPATH("0:/cmd/dock.ks","check","Target").` | [Tagged-port docking](docs/RENDEZVOUS.md#minmus-surface-to-orbit-docking-test) after MATCH. Run `receive` on the target first. Only `approach` commands RCS translation. |
| `RUNPATH("0:/cmd/scanraise.ks",130).` | Explicitly plan one mapper apoapsis raise to130km, retaining Pe and plane; inspect then execute with exnode. Uses mission fuel limits; coverage improvement is experimental |
| `RUNPATH("0:/cmd/setlanding.ks", "assist").` | Landing overrides from archive: `deorbit` / `assist` |
| `RUNPATH("0:/cmd/landlight.ks").` | Preview a lit ground-track site from Mun/Minmus parking orbit; `"status"` checks the saved target with live positions; `"apply", "AFTERNOON", 1` selects afternoon while preserving the return mission; final argument `0` waives direct Kerbin view |
| `RUNPATH("0:/cmd/landlight.ks","policy","ANY",1).` | Allow a dark landing at the existing fixed site while retaining direct Kerbin visibility. Saves only policy overrides; preserves target/node/phase. Run idle in unflown LAND_DEORBIT, then reboot |
| `RUNPATH("0:/cmd/landlight.ks","policy","SUNLIT",1,4).` | Keep daylight and direct Kerbin view with a 4° minimum for this flight. Use from idle, unflown LAND_DEORBIT, then reboot |
| `RUNPATH("0:/cmd/setorbit.ks", ...).` | Set orbit targets for the next phases |
| `RUNPATH("0:/cmd/orbit.ks","low").` | Select a 15 km polar orbit and stop for observation. Reboot after confirmation |
| `RUNPATH("0:/cmd/orbit.ks",LEXICON("after","scan")).` | Select 70 × 90 km polar mapping with the probe intact. Reboot after confirmation |
| `RUNPATH("0:/cmd/visit.ks").` | Visit the selected same-body waypoint via 15 km polar parking. Reboot after confirmation |
| `RUNPATH("0:/cmd/geodistance.ks", lat1, lng1, lat2, lng2).` | Surface distance between two lat/lng points on the current body |
| `RUNPATH("0:/cmd/landatksc.ks").` | Select an offshore KSC return mission. Reboot after confirmation |
| `RUNPATH("0:/cmd/zombie.ks").` | Power-cycle every *other* CPU on the vessel |
| `RUNPATH("0:/cmd/updateboot.ks").` | Compile/install the current bootstrap while linked and thrust/throttle are zero; select it for the next reboot |

Emergency landing rescue is archive-only: run `0:/cmd/landassist.ks`,
`0:/cmd/landmin.ks`, or `0:/cmd/landingrescue.ks` while linked.

Commands require archive access. If you need one, get a link and run the
archive copy directly.

**Kerbin point return.** At an idle, linked Kerbin prompt with Pe above
71 km, no node and no unfinished burn, use `cmd/landatksc.ks` for the offshore
preset or `cmd/landat.ks` for the active waypoint. This **replaces the current
mission**. Check the printed target before `REBOOT.` Profiles containing
`KSC_DEORBIT` select this handler automatically after their orbital stay.

The planner checks Trajectories, latitude reach, terrain, stock chutes and
active-stage fuel before burning. The point-return defaults are 30 km entry
Pe, 15 km impact tolerance (configurable from 100 m to 15 km), a 150 m/s
burn cap and 1 m/s in reserve for a chute-led descent. It cannot stage for
extra fuel. The descent handler stays loaded through cutoff. A predicted
impact is approximate, especially after separation and chute deployment.
There is no automatic post-burn retargeting. The older `kscsplash.ks`
uses the separate vacuum solver. See the [flight checks](TASKS.md) for
pending in-game validation.

If a linked reboot says `RETURN_SETUP library unavailable`, the loaded-file
check previously used `DEFINED` on a function name and could reject a provider
that had loaded. It now tests the provider's explicit scalar readiness marker.
Sync and reboot with a link to update both `dependencies` and `return_setup`;
no installed bootstrap replacement is needed. If the active return phase still
holds, retain the boot log—the warning is not evidence of harmless future-band
loading, and a genuinely missing provider remains a hold.

### 4A lander qualification

Name the vessel `4A1-Minmus-Lander1` for the single-seat Onion or
`4A2-Minmus-Lander1` for the two-seat Pea. Use the normal boot on one
retained processor. The 4A1 VAB build uses the 400 KB AR202 on the pod
and leaves the pod's own boot disabled. Check the control point faces
up the rocket, especially on an empty test flight.

Choose one test per launch. The profile sets the destination even when
the vessel name says Minmus. These profiles leave auto-warp and science
transmission off.

| Profile | Flight | Check at the stop |
| --- | --- | --- |
| `kerbin_checkout` (4A1) | One Kerbal, 105 × 1,550 km, then KSC return | Keep the craft active at the altitude alarm. Check the contract and the KSC forecast. |
| `kerbin_tundra_north` (4A1) | 105 km parking, northern Tundra, 110 km return orbit and KSC | Verify contract credit and active-stage fuel at `SCIENCE_OPS`. |
| `kerbin_checkout` (4A2) | Direct ascent to 85 km equatorial LKO | Check staging, attitude, charging, radio link and remaining Torch fuel after circularization. |
| `minmus_orbit` | Plane-timed launch, transfer and polar capture at 12 km for 4A1 or 15 km for 4A2 | Check capture, SHAPE and remaining delta-v. Ends in orbit. |
| `minmus_lander` | Same orbit, then `LANDING_REVIEW` | Select a waypoint, run `RUNPATH("0:/cmd/landsite.ks").` and `REBOOT.` to plan descent. |

For the **4A1 checkout**, board the Kerbal named by the contract, if any.
Keep the AR202, ablator and stage 0 parachute on the Onion, with the Science Jr.
below its stage 1 separator. A ScienceBox is optional for this ride.
Use Trajectories 2.2+ and aim for 650 m/s or more on the active stage after
parking. Raising apoapsis costs about 509 m/s. The planner reserves 80 m/s
for the direct return, including a 20 m/s margin. `ALTITUDE_CHECK` sets a
KAC alarm and verifies the same Kerbal aboard at or above 1,500 km. Keep
the craft active at the alarm. If you miss it, reboot in that phase to
observe the next pass.

`KSC_DEORBIT` targets entry directly from the 105 × 1,550 km ellipse.
It ranks up to 64 apoapsis opportunities using Kerbin’s rotation, then
refines the retrograde and normal components with Trajectories. A typical
burn costs 33 m/s. It requires a predicted impact within 15 km of the KSC
pad and a periapsis between 37 and 43 km. If no pass qualifies, the craft
stays in orbit. Warp is manual and the wait may span several Kerbin days.

The preparation alarm sounds five minutes before the 70 km crossing.
Keep the craft active at 1× while it stows hardware and points retrograde.
Both 4A1 Kerbin checkout and northern Tundra use the lunar return separation
rule. On descent through 53 km ASL, airspeed above 2,700 m/s calls for
immediate release. At or below that speed, release waits until 50.5 km.
The controller aims 30° sideways for clearance, then turns shield-first
and arms the chute after verified separation. Both Kerbin returns coast
unpowered after deorbit.

Expect about 2.83 km/s orbital and 2.64 km/s surface-relative at entry.
Compare `STATS checkout entry`, `STATS checkout separated` and touchdown
coordinates with the forecast.
Trajectories models the attached stack, so separation and chute drag can
shift the landing outside the predicted area.

For **4A1 northern Tundra**, use the same Onion hardware and Trajectories
2.2+. Fly empty with a separate command module if the contract requires
an uncrewed vessel. The profile also supports one Kerbal and checks the
same crew on return. The entire vehicle visits the orbit and comes home.
Use the Espoir profile if a relay must remain on station.

Launch directly into 63.4° at 105 km. Allow about 2,300 m/s after parking,
including roughly 985 m/s to reach 3,902,334 m Ap and 1,824,334 m Pe at
AoP 270°. The period is 5h 59m 09s. At the `SCIENCE_OPS` hold check the
contract and aim for at least 1,150 m/s on the active stage. Automatic
staging stops at stage 3. If necessary, verify the next engine and stage
manually while safely in orbit. To leave Tundra, run

```kos
RUNPATH("0:/cmd/setphase.ks", "DEPARTURE_SHAPE").
REBOOT.
```

The return lowers Pe at Ap and then circularizes at 110 km, keeping the
inclination. This costs about 980 m/s. The planner reserves another
120 m/s for KSC targeting and margin. It searches up to 64 orbits for a
pass with a Trajectories prediction within 15 km of KSC and Pe of 37–43 km.
If the predicted impact slope is too steep, the planner also checks burn
times 1, 2 and 4 seconds earlier and later on that pass. The target, slope
limit and trial budget stay fixed. If no pass qualifies, the craft holds in
orbit and reports the closest rejection. With no pending node or burn,
use `REBOOT.` at 1× to retry in `KSC_DEORBIT`. Capsule separation and parachute
descent can shift the actual landing.

If the 4A1 checkout or Tundra flight stops during a scheduled
`DEPARTURE_SHAPE` coast, keep the original node and run `REBOOT.` at 1×
with at least 60 seconds to ignition. Look for
`STATS departure_shape resume status=scheduled-unflown`. The phase checks
the flight, maneuver, predicted orbit and remaining fuel again before
ignition. It counts the existing reservation once. A started burn still
uses the interrupted-burn checks. If held, inspect
`RUNPATH("0:/cmd/burnreport.ks").` before changing the node.

For a 4A1 that already reached `DONE` on Minmus, see [return from the surface](#4a1-moon-science-and-return).

For the landing mission, tag the separator between the lander and
transfer tanks `lander_decoupler` and keep crossfeed off. The approach
forecast reserves 900 m/s on the retained vehicle.

| Vehicle | Transfer Torches | Tagged separation and landing engines | Protected stages |
| --- | --- | --- | --- |
| 4A1 Onion | 3 | 2 with the Pug | 1 for pod separation and 0 for the chute |
| 4A2 Pea (planned) | 2 | 1 with the Twitches | 0 |

Preflight checks the separator against the selected profile and verifies
that a throttleable engine in that stage stays with the lander.

On the 4A2 qualification profile, the computer stops for manual science. Collect the
results into the retained pod and verify its contents. A scientist
can reset the Science Jr. and Goo on EVA. Reboard everyone, select the
next waypoint and run `RUNPATH("0:/cmd/hop.ks").` then `REBOOT.`.
The departure check compares the number aboard with the launch count.
It cannot check identities. See [hops](#programmed-surface-hops) for
subsequent legs and their separate fuel checks.

The 4A2 tests end in orbit or on the surface. Kerbin return and capsule
separation on the 4A2 are manual. Test independent separation and chute deployment
uncrewed before relying on them for recovery. The current 4A1 retains one
of its four solar panels on the Onion after separation.

### 4A1 Moon science and return

Select `minmus_lander` or `mun_lander_return` on the ScienceBox-equipped 4A1.
For a Minmus checkout already landed at `DONE`, run
`RUNPATH("0:/cmd/home.ks").` on the AR202 at 1× with a link, no node,
Abort clear and throttle zero. After the collection message, `REBOOT.`
to start step 2. The computer waits for your return selection.

The SPH build
has the box above the Onion. The older VAB build lacks it. Keep the AR202,
box and stage 0 chute on the pod, the Science Jr. below its built-in
stage 1 separator, and the Pug and tagged `lander_decoupler` at stage 2.
Do not add a second `return_decoupler`.

1. Fly via 105 km Kerbin orbit to a 12 km polar orbit at the selected moon.
   The capture and shaping periapsis floor is 10 km. At
   `LANDING_REVIEW`, select a waypoint, run `RUNPATH("0:/cmd/landsite.ks").`
   and `REBOOT.` to plan a daylight landing.
   For rough terrain use `RUNPATH("0:/cmd/landsite.ks",500).` instead
   to search within 500 m of the waypoint. The 4A1 Mun profile aims to
   finish lateral refinement within 10 m at 0.35 m/s or less and touch
   down at 1 m/s. Refinement still times out after 30 seconds. Check
   the vehicle's lean and leg contact before time warp or EVA.
2. Allow ten minutes for surface science. The flight computer collects
   and verifies the ScienceBox records with transmission disabled.
   A scientist can reset the experiments on EVA. Reboard before departure.
3. At surface review choose **2** for a short hop to the active waypoint,
   **1** to return, or **3** for the prompt. Each hop protects 700 m/s on Minmus or 1,100 m/s on the Mun
   for return and starts a new science session on landing.
4. Return via 15 km Minmus orbit or 10 km Mun orbit. The profile prefers KSC, targets 46 km
   Kerbin Pe and uses the Pug for optional entry braking. The Onion releases
   its lower stack at 53 km if airspeed exceeds 2,700 m/s there, otherwise
   at 50.5 km. Test separation, heating and parachutes uncrewed first.
   At entry a new crew report can stay in the Onion. The computer tries
   Collect All once for new instrument readings before braking and checks
   the ScienceBox again. You can transmit EVA reports or move boxed
   science between stops. The 4A1 checks the current transfer only.
   An empty box or a missing earlier report won't block the return.
   The box must remain attached and any new readings on the disposable
   rack must transfer successfully before separation.

**4A1 return targeting is experimental.** Both moon lander profiles set
`CAPSULE_KSC_DV` to 20 m/s. Set it to zero before surface return setup
to keep the original single-orbit departure search and Pe-only corrections.
Already generated return profiles without this setting keep their previous behavior.

- `ESCAPE` compares the direct departure with up to eight later orbits
  when at least 150 seconds remain. Extra departure cost is limited to
  20 m/s. Below 825 m/s of estimated braking it allows at most 2 m/s
  extra and requires a large improvement across a wider range of estimates.
- `MCC` first acquires the 45.5–46.5 km corridor, then can spend up to
  20 m/s on a single site correction. It checks the measured Pe again.
- `SAMPLE_ENTRY` can wake about 20 minutes before atmospheric entry for
  one more correction of up to 8 m/s. Trajectories must agree that the
  change helps and confirm it again at ignition. The usual five-minute
  wake, braking, separation and parachute sequence still apply.

These are separate limits. Each optional trim must leave 825 m/s for
braking plus the configured assist reserve. The forecast uses measured
4A1 travel from the unpowered 70 km crossing through release and touchdown.
For distant misses, three open-water samples can break a near tie. The
samples can miss islands. Check `STATS capsule-target` for the nominal,
short and long KSC distances and compare against
[recovered flight logs](#measuring-a-c1-return-to-ksc-or-open-water).

### Programmed surface hops

`cmd/hoproute` saves 1–16 explicit latitude/longitude pairs on the current
body. Run it while landed, idle and linked. Reboot to launch. `cmd/hop` is
the one-site form. These rocket hops are separate from FDR1's RCS drone missions.

Both commands inherit the mission's site tolerance (100 m for 4A1 and
Espoir Ike landers) and fuel reserve unless you specify them. A new one-site
request inside that radius leaves the route unchanged. An already armed hop
inside the radius skips ignition.
Once airborne, the launch burn aims for a Trajectories impact within **100 m**
or the tighter site tolerance, including on older routes saved with 750 m.
This is a ballistic prediction. Braking changes the touchdown point. Check
`impactTolerance` in the setup log and the cutoff reason, `bestDist` and
`lastDist` afterward. Fuel, altitude, burn time and worsening predictions
can still stop the burn earlier.

For a steep waypoint, run `RUNPATH("0:/cmd/hop.ks",1000).` while landed
at 1× with a link. Choose a positive radius up to 2,000 m. The search
checks the pin first, then picks the flattest in-range sample on the
nearest ring that meets the mission slope limit. It prints the selected
coordinates, offset, slope and hop distance. Even at an existing hop
review this form waits for `REBOOT.` to fly. A failed search leaves the
route unchanged. Keep the waypoint selected until the command finishes.

Manual Minmus hops allow up to **50 km** per leg. The default pair of
6.5 km and 90 s, including on saved manual routes, selects adaptive limits.
Through 24 km those limits stay unchanged. Longer legs allow up to 20 km
above launch and 125 s of burn, with a lower cutoff based on the fitted
peak. Saved 5 km ceilings retain the 19 km range limit.

Above 24 km on Minmus, the planner models the powered climb and coast
with varying gravity and surface rotation. It checks the curved path for
terrain, tries steeper pitches for obstructions and holds if it cannot
fit a clear arc. Compare `biasDeg`, `modelBurn` and `modelDv` in the
setup log with the actual cutoff. These are preflight estimates.
The extended range has been tested on synthetic terrain only.
If a hop is refused, `reason=range` shows distance and limit in metres.
`vessel-fuel` and `stage-fuel` show available/required vacuum delta-v in
m/s. The vessel budget includes the return reserve. A mission with a
minimum active-stage ascent budget also protects it on that stage.

For an orbital landing followed by short suborbital hops, select the first
navigation waypoint in `LANDING_REVIEW`, run `RUNPATH("0:/cmd/landsite.ks").`
and `REBOOT.`. After touchdown and surface science, select the next waypoint.
Use **2** in the [surface review menu](#surface-review-menu) to repeat
science after each hop. For manual hop review, choose **3** if the menu
is open, then run `RUNPATH("0:/cmd/hop.ks").` and `REBOOT.`. No
coordinates need typing. The default reserve is 700 m/s. Espoir Ike uses
100 m/s and resumes the science menu after a one-site hop. On other manual
routes the original mission's sequence is saved. After each hop, select
another waypoint and use the locally printed
`RUNPATH("1:/run/hop","waypoint").`; it validates the leg and reboots to fly
without an additional manual reboot. With a link, `cmd/hop.ks` with no
arguments also invokes that same action during an existing hop review.
If navigation still points to your touchdown site, deactivate it and
activate navigation on the new pin. Alternatively, at `HOP_REVIEW` use
`RUNPATH("0:/cmd/hop.ks",lat,lng).` with the new coordinates in degrees.
This retains the active route's limits and original return plan. Check
the printed coordinates and use `REBOOT.` only after the hop is saved.
These hops use ballistic launch and landing, without a parking-orbit leg.

Before a hop or airless relaunch, kOS checks for idle controls and resets
active, throttleable single-mode engines to 100% thrust limit. The reset
leaves inactive engines alone. Hops use full throttle to lift off on
moderate-thrust landers, limiting initial TWR to 4 or the configured hop
TWR, whichever is higher. Once airborne, throttle follows the planned
vertical TWR. Engine limits stay at 100% for landing.

If still grounded after two seconds or tilted 12° from upright on the
ground, guidance cuts power and holds. **Keep the processor running.**
To intervene, use Abort and verify zero throttle and thrust before touching
the limiters or powering off. Check the craft before rebooting to retry.

Waypoint altitude is ignored. Before ignition, HOP reads terrain at the
destination and along the route. If the ground rises above liftoff, it
estimates a steeper launch using the vertical TWR and pitch ramp. The
configured maximum apoapsis remains a hard limit **above liftoff**. An
infeasible climb, insufficient thrust or inadequate fuel holds the launch.
Check `STATS hop setup` for the terrain, pitch and altitude limits. Terrain
samples can miss narrow ridges and the estimated arc depends on steering
response. Stay with the craft at 1×.

On a rising hop, landing guidance checks local clearance, terrain ahead,
predicted peak and horizontal braking room before coasting past a higher
destination's altitude gate. A slow, short arrival below the destination
can attempt one time-limited climb while arresting drift. The climb stops
at the fuel reserve and is disabled during final settling.

Every touchdown settles for two seconds with brakes set and throttle off,
then returns to the Godspeed prompt and prints these commands:

- `RUNPATH("1:/run/hop").` — next route site; after the last site, resume the original return/DONE.
- `RUNPATH("1:/run/hop","waypoint").` — replace the next hop with the currently selected navigation waypoint.
- `RUNPATH("1:/run/hop","return").` — end hops and begin the return. Espoir keeps its dedicated capsule route or uses 58 km assisted entry for a whole stack. Other economy returns use 52 km.

The small script is saved locally before yielding, so these commands need no
archive or radio link. They reload the cached libraries and mission settings,
then recheck surface contact, Abort and applicable terrain/fuel limits before
rebooting into the selected action. The selected mission/profile and unrelated
return settings are retained. A reboot during a flown hop resumes landing rather
than repeating liftoff. Launch/landing/review libraries stay cached together
for route reboots; later return bands may still need their normal link/cache.

Use the printed script commands: kOS disallows calling a program's user
functions directly from the terminal. See the
[kOS interpreter limitation](https://ksp-kos.github.io/KOS/language/user_functions.html#functions-and-the-terminal-interpreter).

Command-started hop review yields at 1× with no automatic departure timer or solar
pointing. Scheduled orbital waits instead set an
owned KAC alarm before solar setup and stay running until their wake time.
KAC stops warp; the running script resumes the mission. Without a usable
owned alarm, these waits poll the clock at 1×. Abort and trajectory/body
changes interrupt the wait; alarm cleanup preserves independent SOI alarms.

The default return allowance is700m/s, configurable in the command; it is not
a solved return trajectory. Each leg also needs an independent landing
allowance and a conservative launch/braking estimate, both on the currently
permitted engine stage as well as in total vessel dV. The executor never
stages into the return engine, clears Abort or ignites after a failed
alignment. It lifts vertically before pitching toward the site. Rebooting
in flight hands control to landing guidance without repeating the launch
burn. Keep reserved-tank crossfeed disabled.
The route is local and experimental; it does not guarantee contract precision,
resource/biome science completion, or an optimized multi-biome tour.

### Launch windows and staging

Ordinary launches and surface returns ignore vessels selected in map view.
For a Minmus intercept, use `RUNPATH("0:/cmd/minmusrdv.ks", "Exact vessel name").`
from the landed Espoir review prompt. Named chaser profiles use their assigned
target. For a rescue or an unnamed rendezvous, select the vessel in map view
and press **R** when PRELAUNCH displays its name. Space arms the launch only.
Another key, a changed target, Abort or 30 seconds without approval holds
the mission. Select the intended vessel and reboot to try again.

Minmus profiles use `LAUNCH_PLANE_MODE = "BODY_ORBIT"`. PRELAUNCH offers
**SPACE: wait for the target plane**, **N: launch east now**, or **H: hold**;
the default after 30 seconds is to wait. Launching east uses the minimum
direct-ascent inclination at the launch latitude, leaving encounter
corrections to the transfer planner. A negative timed-launch inclination
selects the southbound crossing, not a retrograde orbit.

PRELAUNCH saves the window and immediately loads the LAUNCH band. LAUNCH
waits against the absolute liftoff time after setup, with a KAC alarm when
available. Missed plane windows are recalculated; missed rendezvous or
interplanetary windows return to PRELAUNCH for a fresh plan. It never
silently launches late. Both atmospheric and airless ascents use this gate.
While waiting, there are no countdown updates more than an hour before
liftoff. During the final hour, console notices appear at most once every
15 game minutes; the HUD countdown runs only during the last 10 seconds.
The KAC alarm stops warp 30 seconds before liftoff when available.

`LAUNCH_PLANE_LEAD` is a vehicle/profile calibration in seconds before the
geometric plane crossing. Its default `-1` inherits
`PRELAUNCH_PLANE_LEAD`, whose default is now **0**, replacing the old
145-second allowance. Explicit `LAUNCH_PLANE_LEAD = 0` is supported.
Keep reboot/loading delay out of this calibration. Compare `STATS launch
liftoff` with `STATS launch-plane result`; `planeErr` is the actual angle
between the parking and target planes, including both inclination and LAN.
The new default still needs flight calibration for each ascent profile.

Tag the stock procedural fairing base **`main_fairing`** and include `FAIR`
in the mission sequence. Deployment waits for `FAIRING_ALT` (default 72 km)
or a stable orbit above the atmosphere. Untagged fairings are skipped.

Espoir waits for **74 km** on ascent and two seconds of zero dynamic
pressure, idle throttle and thrust at or below 1 N on the same stage.
Continuous burns delay release. A stable orbit above the atmosphere
also permits the coast check. A positive `FAIRING_COAST_ALT` enables
this policy and sets the minimum ascent altitude, with a floor of
2 km above the atmosphere. Other craft default to altitude-only release.

Espoir's `ANTS` phase waits for **76 km** or a stable orbit. With a
tagged fairing it then waits five seconds in vacuum before opening
the panels and antennas. If release is unconfirmed, the hardware stays
folded and ascent continues to `PARK`. Inspect the fairing and power
before continuing. Keep the fairing out of staging and action groups.

Maneuver burns use the active stage's remaining fuel before advancing to
the next engine. Separation and engine ignition may occupy separate stage
slots; the same maneuver node and remaining dV are retained throughout.
`BURN_STAGE_TIMEOUT` (10 s), `BURN_STAGE_SETTLE` (0.5 s), and
`BURN_STAGE_MAX_EVENTS` (4) bound automatic staging. An engine whose staging
slot has fired but remains inactive gets an explicit activation attempt.
If automatic recovery stalls, **BURN WAIT** keeps the executor running with
zero throttle for `BURN_STAGE_MANUAL_WAIT` (120 s). Manual staging/engine
activation during this wait is detected automatically; after realignment,
the same burn continues. ABORT stops this recovery wait.
`BURN_STAGE_LIMIT` (0)
is the lowest stage number allowed for the next engine; raise it in the
mission profile to reserve lower-numbered stages. Arrange the staging stack
so advancing to that engine only triggers intended separation/ignition events.
An unrelated flamed-out engine does not force staging while usable engines
are still active.

Use kOS part name tags to declare reusable hardware roles:

| Tag on the actual decoupler | Role |
|---|---|
| `return_decoupler` | Separates the ascent/return craft from landing tanks, engine and legs. Landing reserves this boundary and the return engines. |
| `lander_decoupler` | Releases the complete lander from its transfer section or surveyor/carrier. Identifies the release hardware; finding it does not fire it. |

One part per tag. A unique valid `return_decoupler` is enough to reserve the
return stage: a3/2/1 stack derives floor2 from the tagged stage1 separator.
No numeric configuration command is needed for correctly tagged hardware.
Names can be changed with `LANDING_RETURN_DECOUPLER_TAG` and
`LANDING_RELEASE_DECOUPLER_TAG`; blank/`none` disables that role lookup.
The resolver checks actual separator modules, staging order, lander/return
engines and retention of the controlling CPU. Duplicates and invalid roles
hold deorbit while still in orbit. A committed descent retains active-engine
guidance, blocks further staging and uses a conservative brake budget when
roles are invalid. Tags never fire separators or ignite engines by themselves.
A combined surveyor/lander still needs its release timing and separate CPU/
mission handoff configured; these tags do not install a dual-vessel mission.

After syncing this code at a connected boot, landing entry points read the
tags from the vessel, including after a reboot. `STATS landing roles` shows
`valid`, `floor`, `returnStage` and `releaseStage`; the example should report
`valid=True floor=2 returnStage=1 releaseStage=2`. No derived stage numbers
are persisted. `cmd/landingcheck` includes the current role reason/floor.
Untagged craft retain their existing manual/default policy. The numerical
fallback remains `RUNPATH("0:/cmd/landingstages.ks", 2).` at a throttle-off
manual point before deorbit, followed by reboot; it changes only that flight's
landing stage limit. A manual floor can tighten a tagged boundary, not weaken it.

Use the actual craft's staging numbers and engine roles. A manual floor1
reserves **all** stage0 engines; do not use it if those engines must finish the
landing. Identical-Isp/mixture engines in the same staging and propellant group
are modeled with summed thrust and shared fuel counted once. Independent or
mixed future engine groups remain unsupported; `STATS landing-stack` explains
why an orbital plan was rejected. Return-stage engines below the landing floor
remain excluded from descent, while their wet mass is retained.

Espoir's Mun return and both Minmus lander profiles use `lander_decoupler` and enable
`LANDING_RELEASE_AFTER_BRAKE=1`: brake with the transfer engine, then cut thrust
and attempt the tagged handoff once horizontal speed reaches `APPROACH_HSPEED`.
The separator and retained landing engines must share the next staging slot.
The audit requires a unique separator, retained CPU/legs, compatible engines,
no unexpected stage-slot modules, enough flare height and the existing fuel
reserve. Actual thrust must reach zero before separation. Failed live checks
retain descent guidance; they do not force a separator or stop a falling craft.
The orbital forecast drops the same unused fuel/dry mass and reserves the
weaker landing engines' flare height. Other profiles retain their existing
policy unless explicitly enabled. Old saved numeric floors remain in force;
review hardware before changing one with `cmd/landingstages`.

The deorbit forecast and live release audit recognize Rocket Sound
Enhancement collision audio (`ShipEffectsCollisions`), `RSE_Engines` on
the incoming landing engines and `RSE_Coupler` on the designated separator
or a verified spent plate. An unknown module still blocks the handoff.
After a release audit failure in parking orbit, keep the unflown node and
reboot with a link to revalidate after correcting the cause.

On a fixed site with a tagged two-stage stack, the planner estimates drift
between separation and the flare. The transfer engine can turn horizontal
braking by up to 15° to leave velocity aimed toward the site. After release
the lander aligns before reaching the higher of the vertical safety gate
and `TERMINAL_ALT` (1,000 m). During the second burn the lander keeps
correcting along-track and sideways error using the thrust left after
vertical braking. The low-speed correction is capped at 10° from upright
and tapers toward zero speed as vertical arrest approaches. Close-range
momentum arrest takes priority. The actual attitude guard still controls
thrust. Check `range` and `geometricCross` in the landing-lateral rows.
Yaw measures the horizontal command relative to horizontal retrograde.
A large yaw during the flare can accompany a small tilt from upright.

The powered planner and `cmd/deorbitcompare` scan the coast in time order.
An intervening ridge can trigger braking well before the flats come into
view. They refine the first sampled ignition crossing to within 0.05 s.
The scan takes steps of 10 s high above terrain, 2 s lower down and 0.5 s
near the vertical stopping limit. Compare `ignitionUT`, `vNow` and
`terrainM` in `STATS deorbit powered-summary` with `landing-brake begin`.

With terrain validation enabled, the orbital forecast samples ground under
the modeled descent from first ignition through approach entry. Each sample
must clear the full hull by `TERRAIN_MIN_CLEARANCE` (100 m). This check
cannot exclude obstacles between samples or predict steering errors.
The detailed powered-lead log reports `pathSamples`, `minClearM` and
`secondIgnitionM`. Compare the summary's `captureDistM` with the actual
`brake-complete` target distance. Both describe approach entry, before
final descent. A linked reboot in LAND_DEORBIT rechecks an unflown node
against the updated forecast.

Fixed landing waypoints remain fixed through setup and final terrain checks.
An unsafe fixed site is rejected while still in orbit; a committed descent
keeps useful guidance. Flexible economy-site searches retain terrain selection.
Powered deorbit admission checks both predicted along-track and sideways miss,
with tolerance no larger than the approach radius (750m by default), and fits
normal corrections within the configured cap. The Espoir Minmus landers
allow up to 110 m/s normal. For distant passes the planner can combine the
plane turn and deorbit roughly a quarter orbit before the pass. It ranks
sunlit passes first under the active radio policy. The measured trajectory still
has to pass the full light, radio, terrain and powered approach checks.

Before the first descent, tag the transfer-to-lander separator
`lander_decoupler`. Check `STATS landing roles` for `reason=tagged` and the
expected `releaseStage`. A value of -1 means no release part was found.
An attached transfer stage with a missing tag blocks the search.

For a missing tag in flight, stop at the `LANDING_REVIEW` or `LAND_DEORBIT`
prompt in stable parking orbit, at 1x with Abort off and throttle zero.
Run `RUNPATH("0:/cmd/taglander.ks").` to label a single untagged, live
separator in the next stage after the landing hardware audit passes.
This command preserves the node and waypoint. It never stages.
If the next node is a confirmed unflown deorbit trial you want to discard,
run `RUNPATH("0:/cmd/deorbitretry.ks").` before `REBOOT.` to replan.
`RUNPATH("0:/cmd/deorbitcheck.ks").` reports the stack and next slot
at a stopped prompt with an archive link.

The planner reserves 700 m/s at approach entry for `minmus_lander` and
900 m/s for `minmus_contract_lander_return`. An explicit surface relaunch
via `cmd/visit` uses the excursion reserve of 300 or 500 m/s respectively.
These estimates exclude propellant left on discarded hardware. Actual
touchdown accuracy and subsequent mission fuel still depend on flight.

For a single landing followed by a Kerbin return, a lighter Minmus return
lander can use `RUNPATH("0:/cmd/landingreserve.ks",700).` at the stopped
`LAND_DEORBIT` prompt after site selection. Use 1× with Abort clear,
throttle off and no node or pending burn. The command updates only this
flight's approach reserve. Use `REBOOT.` to replan and execute if the
checks pass. At `SURFACE_REVIEW`, press **1** to proceed to
`SURFACE_RETURN_SETUP`. The second-site option keeps its own fuel checks.

Keep crossfeed from reserved return tanks disabled: this policy controls
staging, not fuel flow, and cannot prove descent fuel is sufficient. Surface
ascent uses its own staging and can use leftover lander fuel before shedding
the lander. No bootstrap update is required. Hardware tags follow kOS's
[Part name-tag and staging interfaces](https://ksp-kos.github.io/KOS/structures/vessels/part.html).

Vacuum landing also uses the active transfer stage's fuel before staging.
For legacy fuel-first missions without a tagged handoff, put transfer-stage
separation and lander ignition in the same or consecutive slots, with only
intended events between them. Keep the controlling kOS core on the lander.
The controller advances only to the next inactive, throttleable engine,
continues guidance between staging events, and remeasures thrust/mass after
ignition. `LANDING_STAGE_LIMIT` (0) reserves lower-numbered slots;
`LANDING_STAGE_MAX_EVENTS` (4) and `LANDING_STAGE_SETTLE` (0.25 s) bound the
automatic sequence. A usable engine prevents staging even if another engine
has flamed out. Exhausting the final engine does not stage payloads or chutes.

`RUNPATH("0:/cmd/landingcheck.ks").` reports the next engine slot and estimated
post-separation surface TWR, engine limits/Isp, current-stage and total vacuum
dV, and the saved last brake decision. It also saves every output row to
`0:/logs/archive/_diagnostics/landingcheck_<vessel>_<UT>.log` and verifies the
completion record. Copy that file for review; an archive link is required.
There is no boot-sweep dependency or boot-module update.
During descent, `LANDING_DEBUG_TRACE=1` also mirrors the existing two-second
control samples into Unity's local debug log, including stage, throttle,
physical thrust, attitude and both engine accelerations. On Linux this is
`~/.config/unity3d/Squad/Kerbal Space Program/Player.log`. These rows can survive
loss of the probe or radio link; no synchronous archive transfer is added to
braking. Archive diagnostics retain their quiet-coast/post-cutoff export rules.
Set the flag to0 to disable the local mirror. Native logging latency still
needs observation.

Braking accounts for the weaker of current and
next-stage acceleration, combined horizontal/vertical motion, terrain
clearance, and a three-second reaction allowance. It can therefore start
earlier than a vertical-only suicide-burn estimate. The spent stage is
discarded ballistically; this is not a separate disposal-targeting program.
Without a release policy, a fueled transfer stage stays attached; the controller does not
burn fuel merely to empty it. RO8/RO9 Minmus economy profiles instead enable
`LANDING_STAGE_DISCARD_HSPEED=80`: after initial braking on the transfer engine,
attempt separation while horizontal speed is between 30 and 80 m/s. This
requires an adjacent serial separation/ignition slot, retention of the active
CPU and lander engines, adequate weaker-stage stopping clearance, and enough
lander dV for braking plus `LANDING_STAGE_DISCARD_RESERVE_DV` (700 m/s). The
reserve is an allowance, not a complete surface-return budget.

The handoff also requires a bound descending trajectory, no remaining nodes,
no atmosphere, and predicted passage below measured terrain at periapsis.
Guidance holds all throttle commands at zero across a physics step and
verifies physical cutoff before staging. Failed checks keep existing
propulsion; a cutoff/staging timeout cancels the elective handoff. Existing
ignition recovery, stage limits and live alignment guards remain active.
ABORT cancels elective staging and sends landing guidance through its existing
verified throttle cleanup.
This predicts debris contact, not component destruction or safe debris
clearance. Mun profiles retain fuel-first staging pending a measured budget.
For an in-flight mission, `RUNPATH("0:/cmd/landingdisposal.ks").` saves only
these two overrides. It preserves the target, return sequence, phase and
retained node. Passing `0` disables elective disposal.

RO9's fixed-site `mun_landing_return` and `minmus_landing_return` enable
`LANDING_POWERED_LEAD=1`, retaining their locked contract coordinates. Change
those coordinates for a new contract before launch. The planner samples the
native post-deorbit conic, finds ignition using both live H/V gate policies,
and simulates the descending braking/flare controller with evolving mass,
local engine propellant, dry-stage separation, vacuum Isp and body rotation.
It aims the ballistic footprint beyond the site by the difference between
ballistic travel and predicted powered travel. Unsupported/fuel-exhausted or
nonconvergent precision models hold in orbit; they do not authorize a burn.
New, retained and pre-burn nodes share the admission checks.

Powered refinement takes one accepted geometric step before re-running the
full braking forecast. Polishing a frozen lead wastes trials when each node
change also moves the required powered lead. Successive checked residuals
may supply a bounded secant proposal; noisy/reversed slopes or a proposal
that cannot improve the geometry fall back to the measured model goal.
Each changed node still needs fresh powered validation, with one trial
reserved for it. The 64-trial cap, landing tolerance and admission limits
remain unchanged. Near an already-aligned powered root, one small retrograde
probe and one native trial replace unnecessary timing/normal probes, still
reserving the fresh powered forecast. This also avoids a secant extrapolation
when the actual residual is already close to tolerance. The requested target
and tolerance stay unchanged. `STATS deorbit powered-step` records the proposal mode,
goal and slope; its goal is not an accepted landing forecast.

For powered landings, the preferred ballistic cross-track goal (typically
250m) does not consume the trials needed for finite-burn validation. A seed
inside the unchanged hard cross-track limit (typically 500m), downfield, fuel
and normal-burn limits proceeds directly to powered fitting. Inner geometric
polishing follows the same rule. Radio checks still precede that handoff;
fresh powered forecasts and final terrain checks still authorize the burn.
`STATS deorbit seed` reports the hard and preferred cross-track values and remaining trials.
If a quarter-orbit turn falls short of the 10 km starting band, the planner
tries a steeper 50° arc on the same pass while trials remain. It recalculates
the sideways burn for that shorter arc. Both attempts share the 64 trials.

Powered descent planning starts with a ballistic impact 10–40 km beyond
the site on Minmus or 10–25 km on the Mun. The initial aim stays at 15 km.
Other bodies and legacy ballistic missions keep the 10–20 km starting band.
Uneven terrain can make the predicted impact jump across that entire band.
On fixed-site missions, a longer overshoot that meets the preferred
cross-track goal can still seed a braking estimate after timing refinement
on the same approaching pass. Look for `widePreview=True` in
`STATS deorbit seed`. The planner uses the remaining arc to the pass to
recalculate the sideways impulse within its existing cap.
The preview cannot authorize a burn. The full powered model must validate
the resulting maneuver, including the approach distance and fuel reserve.
If the 64 trials run out before any model check, the hold reports
`powered-validation-budget-exhausted`.

If a coupled retrograde/normal step stalls while downfield is already inside
its allowed band, the solver can reuse its measured normal response for a
normal-only correction. It keeps burn time and retrograde dV fixed, bounds
each normal step to 5 m/s within the existing total cap, and backtracks through
the same full/half/quarter fractions. Every probe consumes the original trial
budget; the powered-validation reserve still applies. Invalid/flat/nonfinite
responses cannot produce a correction, and no hard landing limit changes.
Accepted steps record `method=normal-only`; failed responses include the
measured downfield/cross deltas in `STATS deorbit refine-stop`. This improves
recovery from a bad local Newton response; it does not prove why a particular
native TR response changed or guarantee convergence for an unreachable site.

The live H gate uses a cheaper 32-bin mass-aware range quadrature from a
per-stage hardware snapshot. The full forward simulation stays in orbital
planning; it is not run in a throttle lock or powered guidance tick. Both
read the same stage fuel/thrust data, while flight and forward prediction use
one shared descent/thrust law. Vertical safety reserves, terrain clearance,
actual-facing checks and throttle cutoff remain unchanged. Economy profiles
retain their flexible-site policy rather than becoming pinpoint missions.

A reported fixed-site Mun run exposed a separate ignition delay: at18.97km
downrange the modeled H gate was already due, but its old V-ETA arming guard
kept it suppressed until13.19km. Validated powered fixed-site ranges now arm
independently of V-ETA through a predicate shared with orbital prediction.
Legacy/unknown models retain the high-altitude suppression; flexible economy
sites still use their vertical stopping gate. `hModel` and `hSupp` show which
policy is active. The vertical envelope and alignment requirements are unchanged.

Powered fixed-site braking also steers sideways toward the actual landing
site, rather than leaving all cross-track correction to APPROACH. Flight and
the forward predictor share geometric lateral guidance: the horizontal thrust
direction can turn at most15deg while preserving vertical thrust and total
command magnitude. The descent schedule reserves the corresponding loss of
horizontal arrest; lateral steering fades before the terminal handoff.
Flexible economy sites, blind landing, terrain-search recovery and legacy
braking retain their existing policy. `lateral`, `latYaw` and `latMiss` show
the live command. Staged3D simulations reduce a1.2km cross-track miss to101m
for about4m/s additional braking impulse; this awaits native flight validation.

Powered fixed-site APPROACH also uses a response-aware horizontal stopping
limit and coupled stopping-height reserve instead of the old3km altitude ramp.
It estimates acceleration/cruise/braking time from signed closing velocity,
cross velocity and the speed actually commanded, then descends only through
height above that reserve. Tilt compensation preserves vertical thrust while
translating. Safe terminal handoff can retain lateral motion up to18m/s once
vertical capture is secure, rather than first nulling it below1m/s. Legacy
and flexible approaches and the slow final settling corridor retain their
existing limits. `tLat`/`stopH` expose recovery time and reserved height.
In a flat, constant-thrust replay of the reported5km/594m recovery, target/speed
capture improves from1167s/1924m/s integrated thrust to149s/284m/s. This is
not native flight proof, a fuel budget, or a guarantee of pinpoint landing.

The reviewed `landingdiag_RO9_2157921508_boot_014_core` run ended main braking
4051m from the guidance site, spent320s /519.5m/s thrust-integrated impulse in
APPROACH and another48.7m/s in final hover, and logged touchdown2791m from the
requested site. Its20.6km H gate matches the older nominal timing; the prior
timing fix reduces this snapshot to18.4km, and fuel accounting reduces it to
17.5km, versus roughly17.1km flown. A replay assuming345s transfer /290s lander
Isp predicts16.7km /155s versus154s flown. These are partial model checks,
not proof of native pinpoint accuracy or whole-flight fuel savings.

`STATS deorbit powered-lead` records capture location error, height/velocity,
time, impulse, mass and iteration count. Landing archives now include engine
thrust, exhaust velocity, local fuel mass and jettison mass, so later replays
need not assume Isp. The forecast stops at braking/flare capture, uses ideal
attitude and target-height terrain, and does not certify powered-path terrain
clearance or touchdown. Existing native terrain and live safety checks remain.
No installed bootstrap update is needed; use a connected boot to cache the
new shared libraries before flight.

Powered refinement uses the existing 64-trial budget, reserves a trial to
validate each changed node, and stops when accepted or unable to improve.
It no longer stops after three model passes without checking the final
adjustment. `STATS deorbit powered-fit` reports actual downfield distance,
the fresh lead aim, residual, cross-track and trial count. A hold includes
`stop=trial-budget` or `stop=no-improving-step` and the remaining error.

If ballistic refinement stalls, the orbital planner can measure how changing
retrograde delta-v affects the predicted position after braking. Once the
lead is in range, a fixed-site mission with normal corrections enabled can
use the remaining forecasts to measure and correct sideways error. This
keeps the waypoint and burn time fixed. Only a temporary planning node can
change its normal component. Each axis allows steps up to 5 m/s and a total
change up to 10 m/s within the mission and fuel limits. Both axes share
seven fresh forecasts within the same 64-trial cap. Each candidate still
needs to pass geometry, powered distance, terrain, fuel, light and timing
checks. `STATS deorbit lateral-fit` logs the signed error and remaining
forecasts. `STATS deorbit direct-fit` reports the outcome and last error.

Refinement prefers a candidate that meets all acceptance limits over one
that fails a limit, before comparing their optimization scores. This avoids
rejecting a valid range correction merely because its small lateral error
increases. The 500 m powered tolerance, cross-track, terrain, fuel and normal
limits remain unchanged; every changed node still needs a fresh powered
forecast. A stalled near-root fit records `STATS deorbit local-fit` with its
rejection reason and scores.

The targeted Mun science-return profile explicitly sets
`LANDING_BRAKE_UNDERSHOOT_BIAS=0`. Its 500 m corridor conflicts with the
legacy preference to stop 500 m short plus the separate ignition lead.
With horizontal ignition, changing the deorbit node can then move ignition
while leaving nearly the same short capture. The mission retains the
100 m ignition lead and all vertical, terrain, alignment and staging guards.
Other profiles keep their existing bias. Final forecast diagnostics record
`hBiasM`, `hLeadM`, initial mass and the first/last engine thrust, exhaust
velocity, local fuel and jettison mass for later replay.

LAND_DEORBIT loads automatic ground-track search/wait code only when
`LANDING_AUTO_TARGET` is enabled, and the optional SCANsat site picker only
when `LANDING_SITE_SCAN_ENABLE` or `LANDING_REQUIRE_SITE` is enabled. Fixed
sites retain the runtime Sun/radio checks, powered forecast, staging and burn
admission code onboard. A connected reboot lets normal cleanup release the
unused libraries; no installed bootstrap update is needed. Exact compiled
space savings require a game boot. This adds no radio/cache admission gate.

For an already-deorbited craft that may land off-target, interrupt automation,
cut throttle fully, then run `RUNPATH("0:/cmd/landfallback.ks").` and reboot
while linked. This permits the existing checked local-site diversion and
preserves the mission/return sequence, phase and other overrides. It does
not select a site, waive terrain/light/radio checks or start a burn. An old
fixed-site deorbit cannot be repaired retroactively by changing the planner.
No installed bootstrap update is needed for this change.

RO8/RO9 Mun/Minmus economy profiles allow `LANDING_FLEXIBLE_SITE=1`.
During coast/braking, economy guidance samples a provisional stopping footprint
at most once every two seconds. These approximate forecasts cache terrain/light
only: they never change the target or trigger ignition. At horizontal capture,
the controller repeats actual reachability, clearance, fine terrain and light
checks before accepting cached coordinates, or searches near the stopping point.
A remote site outside the `LANDING_APPROACH_MAX_TIME` correction estimate
(120 seconds) is rejected.
The search checks one candidate per guidance tick at the final 20 m terrain
scale while guidance continues. Normal searches retain the 5° slope
limit, sunlight policy and optional Kerbin requirement. Precision profiles
keep their original target and survey policy. The time setting estimates
correction feasibility; it does not guarantee touchdown timing or fuel.

Economy airless descent aims for an unpowered coast, a coupled braking arc,
and a gentle touchdown at a checked reachable footprint. Brief unpowered
intervals close to the flare gate keep braking attitude instead of cycling
through COAST and BRAKE_ALIGN; the ignition envelope and live alignment
guard still decide when thrust is allowed. Larger surplus height still
returns to COAST.

After velocity capture, a flexible economy landing can make one normal-policy
check of its nearby stopping footprint before committing to a large approach
correction. This runs at zero thrust/commands, while falling; it does not
start another grid search or request a hover. A passing point goes straight
to vertical descent. Failure keeps the accepted site and its normal recovery
path. `LANDING_ECONOMY_TERMINAL_RETARGET=0` opts out of this final retarget;
precision profiles retain their coordinates. The check retains reachability,
100 m clearance, 20 m terrain samples, the normal slope limit, and the existing
Sun/radio policy. It cannot invoke the emergency slope allowance.

Once over a checked site with captured horizontal speed, airless economy
vertical descent can fall faster above the gentle touchdown segment. The
speed comes from a conservative inversion of the existing coupled stopping
envelope, preserving the 80% net-thrust budget, full gravity, reaction time,
burn margin and clearance. Actual vertical thrust projection and the weaker
planned stage bound the calculation. Low-authority craft keep their existing
schedule; the faster profile requires twice the net acceleration demanded by
the gentle final ramp. Atmosphere, precision, unchecked/distant targets and
final lateral settling keep their existing profiles. Coast terrain forecasts
remain provisional; the deorbit solver still does not optimize a complete
staged finite-burn landing. These changes have source-driven/model checks,
not a flight-proven single-burn or globally minimum-dV solution.

By operator request, economy profiles set `LANDING_DIVERT_EMERGENCY_SLOPE=15`.
Only after the normal search fails may an emergency search accept terrain up
to 15°. Its accepted-site log records `emergency=true` and `slopeLimit=15`.
The default allowance is 0 (disabled). `LANDING_DIVERT_SEARCH_RADIUS` (1000 m),
`LANDING_DIVERT_SEARCH_STEP` (100 m maximum), and `LANDING_DIVERT_SEARCH_TIME` (15 s per
pass) bound the search. The actual radius also fits the upright controller's
120-second range; spacing tightens with the radius to a 20 m minimum.
On Minmus this resolves small flat patches instead of spending most
samples on unreachable outer points. Each pass logs its best measured slope.
In economy mode an active or exhausted search cannot itself start braking or
keep a captured craft burning above the stopping envelope. Search continues
while falling; ignition still uses the existing terrain/velocity/staging gate.
After horizontal capture, a pending economy diversion can use current hull
clearance and the highest measured local terrain when the old target is beyond
the low-speed coast corridor and at least 1 km away. Nearby targets, moving
craft and enabled coast corrections retain the original height guard.
When powered arrest is physically needed and no site has passed, low-speed
search requests up to `LANDING_DIVERT_SEARCH_DESCENT` (5 m/s). If both permitted
searches fail after reachability rejections, a material reduction in horizontal
speed or shift of the stopping point permits one fresh normal/emergency cycle.
This revisits nearby sites that were rejected while braking but are reachable
after velocity capture. It keeps the same slope, light, clearance and correction
time gates, and still evaluates at most one candidate per tick. If that retry
also fails, or the stopping conditions have not changed, it retains powered
arrest and signals manual intervention;
it does not certify a rejected site or return to the prompt in free fall.
Failure logs include rejection totals by reachability, terrain, clearance and
light, plus the last candidate's distance and correction-time estimate.
`grade=-1` with `reason=reachability` means that candidate's terrain was not
sampled. BRAKE `d=` is surface distance to the saved target, excluding altitude.

Landing guidance now records diagnostics automatically, including its actual
terrain samples (raw north/south/east/west elevations at 20 m), rejection
reasons, search passes, limits and flight state. It captures the controller's
current/commanded speeds, distance and throttle every two seconds, including
approach/hover holds. There is no extra scan and no
separate diagnostic command or reboot to collect them. With an archive link,
it appends checkpoints to
`0:/logs/archive/_diagnostics/landingdiag_*.log` during zero-thrust coast with
at least 60 seconds until both braking gates, at most every 15 seconds.
During burns and terminal descent it buffers up to 64 rows / 16,000 characters,
reserving half for terrain/events so a long hold cannot erase that evidence;
the report counts any older rows dropped. A separate12-row/3,000-character
braking history samples lateral steering every15s and on stage changes, so
late terminal samples cannot erase it. This buffer adds no powered archive
I/O. It also exports after landing or
normal abort cleanup, verifies that final checkpoint, and copies a `.boot.log`
sidecar. Transfer the report and sidecar when available. Without a safe coast
window or a link, it keeps buffering during descent; it never holds altitude
to write a report. Rows still unexported at phase exit or reboot are lost.
Installing the updated landing
libraries uses the usual connected boot; no replacement `boot/boot.ks` is needed.
Schema 2 also records unrounded speed commands, state age, pending/exhausted
search flags, local clearance versus target/control heights, actual thrust,
mass, gravity, facing-up fraction, and raw/pilot throttle at that cadence.
Schema 3 adds the initial mass, available/stage dV and velocity/thrust snapshot,
plus a bounded numerical ledger for each of the nine guidance states. Time,
powered time, estimated scalar thrust impulse (`integral(thrust/mass dt)`),
powered slow descent above 50 m, entry counts and the largest sample gap survive
rotation of detailed rows. Unpowered stage separation does not count as fuel
impulse. Summary rows are cumulative at each safe checkpoint; the sample gap
exposes integration uncertainty. Native remaining dV and mass are recorded
again at each checkpoint. The `.log.boot.log` file is the companion boot log,
copied at final verification; it shares the report's filename/timestamp by design.
These distinguish an intentional search hold, a target-elevation hold, and
failure to follow a descent command; HUD rounding alone cannot do that.

For an additional repeatable terrain snapshot, use `RUNPATH("0:/cmd/divertcheck.ks").` with
an archive link from a saved test state or with flight control maintained
separately. This command does not hover, land, stage or change the mission.
It probes the center first, then up to 80 surrounding points at 50 m spacing.
Optional arguments set sample count (1–81) and spacing (20–100 m). Sampling
checks a six-game-second deadline between points; loading and archive export
take additional time. It restores its temporary instruction budget and writes
the report directly under `0:/logs/archive/_diagnostics/divertcheck_*.log`, with
a `.boot.log` sidecar copied from the current flight log. The report includes
raw four-neighbor elevations, production/independent grades, slope degrees,
clearance and correction-time estimates. Transfer both files for analysis;
no boot sweep or boot-module update is required.
After deorbit, diversions default to `LANDING_DIVERT_REQUIRE_KERBIN=0`: a lost
Kerbin view does not abort an otherwise acceptable autonomous landing. The
orbital site search retains its configured requirement (15 degrees in the economy profiles).
Sunlight and terrain checks remain active. To require radio view for diversions,
set `LANDING_DIVERT_REQUIRE_KERBIN=1`; its configurable
`LANDING_DIVERT_KERBIN_TOLERANCE` subtracts 7 degrees from the planned requirement,
with a lower bound of -2 degrees. Neither setting guarantees a live link.

Targeted deorbit coasts now wake five minutes before the burn for a fresh
powered forecast. If only the braking lead changed, a bounded local pass can
adjust the same node's retrograde component while keeping its time, normal,
radial component and landing target fixed. It measures the powered residual
response rather than treating the ballistic footprint as the landing point.
At most seven forecasts are allowed, with 5 m/s steps, a 10 m/s total change
limit and the original 2–120 m/s retrograde range. Each candidate must still
meet the original geometry, fuel and terrain limits; radio is rechecked before
acceptance. A failed pass restores the original node. The original final
check 90 seconds before the burn remains; another forecast change cancels
ignition. KAC is installed before the solar coast, and the wait stays resident.

Powered forecasts measure hull clearance from a single snapshot of the
vessel's physical bounding box, using its half-diagonal plus its centre's
offset from the centre of mass. This encloses every corner for any attitude.
They do not infer vessel size by subtracting radar altitudes: `ALT:RADAR` can
fall back to sea-level altitude, while `BOTTOMALTRADAR` samples terrain under
the bounding box. Their difference falsely reported a 2.2–2.4 km RO9 hull.
Future terrain and target-elevation clearance checks remain in place. Live
landing guidance still uses its original bottom-radar guard.

If a coupled solve stalls at a timing/normal bound but cross-track is already
acceptable, a powered mission can try a measured retrograde-only step. It
keeps time/normal fixed, backtracks within the existing retrograde limits,
retains the hard cross-track cap and reserves a fresh powered-model check.
The shared 64-trial limit and all final admission checks remain unchanged.

The `STATS deorbit powered-lead` row includes ignition latitude/longitude,
ASL, target elevation, local terrain, geometric hull clearance and the vertical
gate. `hullMode=geometric-radius`, `legacyRadarHull`, `originAsl` and
`originRadar` distinguish the corrected measurement from the old terrain
contamination. These diagnostics remain in the normal archived flight log.
If revalidation fails while still in orbit, use
`RUNPATH("0:/cmd/deorbitretry.ks").` then `REBOOT.` to replan the saved target.

Before deorbit, the shared policy in [landing_radio.ks](lib/landing_radio.ks)
uses `LANDING_RADIO_MODE="AUTO"`. Mun and Minmus are declared in
`LANDING_RELAY_BODIES`. Site selection and preburn checks allow far-side
landings on both moons, including profiles with `LANDING_REQUIRE_KERBIN=1`.
A connected reboot picks up the policy. The planner assumes relay coverage
and does not predict live CommNet availability. Removing a moon from the
relay list restores its direct-view fallback. Explicit per-flight `DIRECT`,
`RELAY` and `OFFLINE` overrides take precedence. Sunlight and terrain
checks still apply.
`cmd/landlight` inherits this policy when its final argument is omitted;
an explicit 1 selects DIRECT and 0 selects OFFLINE for that flight.

At the operator's explicit request, deorbit no longer requires the complete
future landing code to be cached before burning. The normal post-burn band
reboot loads landing libraries through the usual sync/cache path. A lost
link with missing libraries can prevent descent from running; this risk is
accepted rather than blocked by a storage check. Existing guidance tracks
remain cached for later state changes and offline reboots. Site radio policy
and the trajectory, terrain, fuel, staging and throttle safeguards still apply.
No installed bootstrap update is required; pull and reboot while linked.

Native Minmus3 boot026 showed that the full planner and descent code cannot
fit together on its current core. Reducing storage use remains a resilience
improvement, not a prerequisite for deorbit authorization.

APPROACH admission uses hull radar clearance, so a distant mountain's elevation
cannot start terminal guidance kilometres above the local ground. Economy
reboots skip blocking grids around the saved target; precision surveys finish
before powered guidance. Landing temporarily raises IPU to
at least `LANDING_MIN_IPU` (2000, capped at 2000 for the automatic raise), then
restores the previous value on cleanup or the next boot.

The economy profiles enable `LANDING_ECONOMY_BRAKE=1`. Geographic target range
alone cannot start braking: coast continues until the combined horizontal/
vertical stopping envelope requires it. The main horizontal arrest uses the
full available thrust vector while targeting a continuing descent, reserving
enough height for the final vertical flare on the weaker planned stage.
It tapers near velocity capture and keeps the existing reaction, clearance,
staging and physical-cutoff checks. The conservative 80% acceleration budget
remains in the ignition and flare envelopes; it does not cap the economy
main-burn throttle. The RO9 fixed-site Mun profile now enables the same
descending controller while keeping its geographic stopping gates and target
lock; only flexible-site missions suppress the geographic gate.
The RO8/RO9 Mun and Minmus economy profiles and RO9 fixed-site Mun profile
also enable `LANDING_STAGE_BRAKE_CREDIT=1`. On a supported single-engine
serial transfer stage, the ignition calculation credits that stage's remaining
impulse, capped by its own enabled propellant mixture and current-stage dV.
The weaker lander still covers every residual velocity component, with the
80% acceleration reserve, full gravity, clearance and separate reaction and
staging pauses. Unknown fuel, unsupported stacks and atmosphere retain the
whole-stop-on-the-weaker-stage calculation without transfer credit. Full-vector
mode still uses that weaker engine's vector limit. Other profiles default off
for transfer credit. The vector calculation follows `LANDING_ECONOMY_BRAKE`
independently of that credit flag; disabling credit cannot restore the older
triangle calculation while the main burn uses full vector authority.
Above `APPROACH_HSPEED`, the stopping budget uses the engine's vector
thrust limit before applying the existing 80% net-acceleration reserve.
Subtracting gravity directly from horizontal braking had inflated the
reported stopping distance to74 km. The supplied510m/s, -30.8m/s,
223.9m/s-transfer-credit case instead has a calculated gate of about41 km;
this is a stopping bound, not a promised ignition distance or altitude.
At lower horizontal speeds the vertical controller and stopping gate retain
the original flare calculation. In the later RO9 economy report, `stageCredit=0 vectorGate=false`
identified a missed profile setting. The rounded513.2/-18.2m/s,
39.78/2.45m/s2 snapshot reproduces a9.45km vertical gate with the older math;
the matching vector bound is4.50km at that same state even with zero credit.
Those heights use target elevation, not local radar. The gate grows as fall
speed increases, so this is not a prediction of the eventual ignition height.
`STATS landing setup` prints `vectorGate=true`, effective flags and `brakeStageDv`; COAST
shows `vGate`, `height` and `stageDv`, and the saved brake decision includes
the credit. A connected reboot loads the new powered-landing library; no
installed bootstrap update is needed.
Braking waits for the actual facing direction to be within 15 degrees of
the commanded thrust vector and at or above the horizon. The same throttle
guard runs throughout braking and after staging; an urgent stopping gate
does not bypass it. `STATS landing-brake alignment hold/ready` records
alignment changes, and the saved brake decision includes commanded throttle.
During landing COAST, guidance sets a vessel-specific
`Landing braking alignment` KAC alarm (`Landing braking burn` without a
target). When `vLimited=true`, the vertical forecast has reached its lookahead
limit (normally 120 seconds). Only a nearer horizontal deadline can start
the warning then. The vertical estimate assumes full gravity and can change
slowly over uneven terrain. The HUD says `pending` when this estimate leads
or the time left is shorter than the six-second message. KAC gives one
early warning per continuous coast and can advance it as estimates change.
Alignment starts at the usual 20-second lead. Once tracking, guidance waits
for the estimate to exceed 25 seconds before deferring back to coast.
Coast exit, landing and abort clean up the alarm. Stay with the craft at 1×.
Live guidance controls ignition even without KAC.
Descending braking aims at least `LANDING_BRAKE_MIN_PITCH` (1 degree by
default, bounded to 0-2) above the horizon at unchanged thrust magnitude.
An exactly horizontal aim could otherwise let a 0.3-degree tracking error
repeatedly trip the actual engine-below-horizon cutoff. That cutoff remains.
BRAKE now reports `cut=` (`none`, `below-horizon`, `alignment`, `stage-settle`,
`separating`, `no-thrust`, or `zero-command`) and actual facing `up=` beside
throttle, so a zero command can be distinguished from a staging pause.
On2026-10-21, the operator reported the first successful automated **RO9 Mun
economy landing and return to a landing on Kerbin**. The craft retained
497m/s in the lander stage plus654m/s in the return stage on the Mun, then
430m/s before the final circularization trim. This is a working round-trip
baseline; the run included debugging/reboots and a linked return-setup
recovery. Fixed-site accuracy, stage-aware ascent efficiency and an unattended
repeat remain to be established.

These are source-driven model improvements, not a flight-proven optimum.
An RO9 Mun economy retry landed successfully after the alignment and terrain
recovery fixes (operator report, 2026-10-17). Landing fuel cost and the
ascent/return outcome remain unconfirmed. Its flight log records a 12.6 m
guidance miss, a normal-tier site and 830.5 m/s remaining. Broader craft/terrain
coverage is still needed.

If the recovery wait expires or attitude recovery fails after ignition, XING preserves the
unfinished node and holds for the operator, unless the actual trajectory
already supports arrival handoff. It also preserves an interrupted burn
across reboot. It does **not** discard a partial departure and automatically
plan another parking-orbit transfer. **TRANSFER HOLD** has returned to the
terminal, so manual staging alone cannot restart it. After inspecting the
remaining node and trajectory, `RUNPATH("0:/cmd/resumeburn.ks").` explicitly
continues that node **now**, bypassing its already-passed ignition time. It
checks the saved node time and body (when recorded), realigns, and burns the
live residual. This requires the updated maneuver library to be loaded;
ordinary mission resume/reboot still keeps the hold, and the command does
not clear ABORT. A long interruption can make the original trajectory
inaccurate, so this command is an operator decision, not an automatic retry.

An active Abort action group during the burn wait stops the countdown and
retains the node. The checkpoint log shows when the executor detected Abort.
Neither the log nor the saved action group identifies who activated it.
Check `RUNPATH("0:/cmd/burnreport.ks").` and the actual trajectory before
clearing Abort with `SET ABORT TO FALSE.` A resumed burn keeps its earlier
flight history even if this ignition never starts.

If ignition never produced thrust and the node has been deleted, use
`RUNPATH("0:/cmd/transferretry.ks").` then `REBOOT.` to clear the saved
departure-attempt markers and plan a new window. This explicit reset requires
XING, no node, throttle off, ABORT cleared, and a bound Kerbin orbit with Pe
above the atmosphere, Ap at most 500 km, and no SOI transition. Use it only
for a known unflown attempt; these orbit checks cannot prove no fuel was
burned. It preserves the mission, overrides and latest cutoff report. It
does not fix engine activation/fuel problems responsible for `BURN WAIT`.

Long, low-thrust burns can leave transverse node error because a maneuver
node models an instantaneous impulse. The live throttle guard tapers the
remaining component along the craft's thrust direction near cutoff, and
latches off if the powered residual rebounds from its best value. A stopped
burn with residual error is checked against the actual arrival trajectory;
it is not declared precise just because the engines stopped. Controls are
unlocked after cutoff, including failed burns. This is cutoff protection,
not a finite-duration transfer optimizer.

Near escape speed the live node can briefly report a much larger residual.
For an incoming retrograde CAPTURE at periapsis with a bound predicted
orbit, the executor can use measured engine impulse through one such jump.
It holds the ignition direction within 0.01 of eccentricity 1, for at most
one second or 5 m/s of extra impulse, whichever comes first. It checks
alignment and compares impulse with gravity-corrected velocity. An
unresolved jump stops thrust. The final node tolerance stays unchanged.
Check `bridgeUt` in the burn cutoff log. A value of -1 means the executor
used the usual control path throughout.

CAPTURE and SHAPE can automatically reconcile a small harmless residual
without weakening the executor's cutoff tolerance. Recovery requires a
normal trim/axis/reversal stop, a residual normally limited to both 0.25 m/s
and 1% of the planned burn, the matching mission/body/phase and owned (or deleted) old
node, idle controls and a fresh verified physical cutoff. The achieved
orbit must be bound, above the phase's Pe floor and wholly inside its SOI;
capture Pe corridor and remaining-fuel reserves still apply. Watchdogs,
rebound, forced shutdown, wrong nodes, unsafe orbits and larger/invalid
residuals continue to hold. `ORBIT_RESIDUAL_RECOVERY_DV=0` disables this
phase-level recovery. Its default ceiling is 0.25 m/s.

SHAPE alone can exceed the 1% limit after a thrust-axis trim **if all
requested orbit elements already pass**. The recorded cutoff must match the
configured trim tolerance (at most 0.05 m/s). The residual may exceed that
tolerance by at most 0.001 m/s or half the tolerance, whichever is smaller.
It must stay within 5% of the burn and the configured recovery ceiling.
All other checks still apply, including on reboot.

Operational SHAPE profiles with an explicit burn tolerance can also stop
an apsis trim of 1 m/s or less at its original impulse if the node grew
during the wait. Look for `ignitionDrift` and `planned-parking-trim`.
The two impulse estimates must agree within 0.02 m/s and the remaining
node must match the pre-ignition increase within 0.02 m/s. Both the
increase and the final residual must fit within 25% of the plan and the
0.25 m/s recovery ceiling. SHAPE only reconciles this stop after verifying
all requested elements, the fuel reserve, engine limit restoration and
physical cutoff. An actual impulse watchdog trip still requires review.

The raw `last_burn_report` keeps the original residual failure.
`last_burn_handoff` separately records acceptance of the achieved orbit.
A compact recovery intent saved before cleanup lets CAPTURE resume after a
reboot without repeating insertion; each new burn invalidates that intent.
SHAPE remeasures and plans its next burn from the actual orbit, and still
must meet every configured final orbit tolerance before it can advance.
This recovery provider is excluded from ordinary departure, BPLANE and
atmospheric-entry bands. Pull while linked and reboot to recover an existing
eligible CAPTURE/SHAPE hold; retain the old node for ownership validation.

ESCAPE has a separate achieved-trajectory handoff when its sequence continues
through COAST to SHAPE or MCC. A normal stopped residual may be at most 1 m/s
and 1% of the planned burn. SHAPE routes require a bound actual parent orbit
above the terrain/atmosphere floor and inside its SOI. A generated Kerbin
return with an explicit MCC corridor can also recover a shallow atmospheric
pass above the corridor. The forecast must leave over 600 seconds to Pe
after SOI entry, with at least twice the estimated apoapsis trim available
after the MCC reserve and cap. COAST owns the SOI alarm. MCC plans a node
only after Kerbin SOI entry and verifies the flown Pe against the original
limits before advancing. The original node prediction
cannot prove the escape; [kOS raw orbit patches](https://ksp-kos.github.io/KOS/structures/orbits/orbit.html#orbit-hasnextpatch)
describe the trajectory without planned maneuver changes. Cutoff faults, foreign nodes, missing correction phases
and unsafe trajectories hold without planning another departure. A receipt
binds cleanup to the mission, launch and original burn across reboots.
`ESCAPE_RESIDUAL_RECOVERY_DV=0` disables this handoff; the ceiling remains1m/s.
CAPTURE/SHAPE's separate0.25m/s limits and executor tolerances are unchanged.

For an existing stopped ESCAPE, use `RUNPATH("0:/cmd/escaperecover.ks").`
with a link, then reboot after it confirms acceptance. The command refreshes
function-only source, validates the flown parent-body orbit, retains the strict
cutoff report and checkpoints COAST without burning. An unrelated node is
preserved. If older code created an unwanted unflown escape retry, inspect and
remove that retry explicitly before running recovery; do not execute it as the
original residual. Ordinary SHAPE/MCC then plans from the actual orbit.

On airless surface returns the direct circularization wait can aim for
solar power when more than three minutes remain. The search stops by T−75 s
and steering returns to the burn direction at the T−60 s alarm. Long ESCAPE
waits also use solar aiming and restore burn alignment at T−180 s.

After a power interruption **before ESCAPE ignition**, reboot with the
original node intact. Plans saved by this version can resume automatically
with at least 15 seconds to scheduled ignition. The saved mission, launch,
node time and components, available thrust, idle controls, fuel and live
parent-body periapsis must all check out. An old or edited node stays
held for review. A started burn follows the separate recovery checks above.
`exnode.ks` executes a node only and does not advance the return sequence.

A reboot while waiting for an unflown capture reuses the single saved node
after checking its mission/body/launch/phase, epoch and dV signature. It must
still be a retrograde periapsis capture with at least60s lead, predict the
configured safe bound orbit (Ap within the larger of1% or1km, plane within0.1deg),
and retain the fuel reserve. The checks run again after budget/log I/O;
replaced, edited, expired, foreign or already-started attempts stay held.
Watch for `STATS capture resume status=scheduled-unflown`; the existing
executor preserves the scheduled ignition time and normal KAC/attitude/cutoff
guards. This is separate from continuing an interrupted burn immediately.
On older code, `RUNPATH("0:/cmd/exnode.ks").` can execute an inspected unflown
node. Only after successful capture into a bound orbit, use
`RUNPATH("0:/cmd/setphase.ks","SHAPE").` then `REBOOT.` for a mission whose
next phase is SHAPE. `resumeburn.ks` remains scoped to interrupted XING.

The Espoir Minmus lander profiles aim for 15 km Pe and 90° inclination
with solver tolerances of 2 km and 0.5°. If the calculated correction is
at or below 0.3 m/s, they may continue without burning when the actual
encounter has 13–20 km Pe, 88–92° inclination and enough fuel for capture
plus reserve. SHAPE still targets polar orbit within 0.5° after capture.
The wider 5 km no-burn tolerance cannot waive either capture limit.
A capture rejection logs the
actual Pe and both configured bounds. For an existing17.4km Pe hold with no
node or started burn, pull while linked and `REBOOT.` in CAPTURE to replan
from the current trajectory with the updated profile.

Both maneuver burn modes also integrate actual thrust divided by mass,
independently of the node residual. The delivered-dV cap is the requested
burn plus the larger of 1% or 0.05 m/s; it survives staging within the burn.
The live throttle lock latches off if that cap is reached, ABORT is pressed,
or a positive throttle command goes more than one second without a main-loop
update. After commanding zero, the executor checks actual thrust and attempts
engine shutdown if thrust persists for 0.25 seconds. A forced shutdown is a
failed burn, not a successful completion; inspect the engine before resuming.
These guards require kOS and KSP to keep executing and can stop a long finite
burn early. They have numerical coverage, but still need flight validation.

End-of-burn cutoff is shared through `lib/thrust_cutoff.ks`: maneuver,
compact deorbit, ascent, rendezvous, landing, hop, disposal and atmospheric
correction burns clear cooked, raw and pilot throttle, verify actual thrust,
and check again after releasing control. Persistent thrust triggers a bounded
engine-shutdown attempt; a forced shutdown or failed stop holds the mission.
`cmd/burnreport.ks` prints the latest shared cutoff record. Burn owners must
stop issuing positive commands before calling the checker.

Vacuum APPROACH and TARGET_REFINE are limited to `TERMINAL_ALT` (1000 m by
default). A completed early brake above that corridor returns to coast when
the stopping envelope allows it. A passed target cannot masquerade as a
horizontal stopping point ahead of the craft; urgent vertical/terrain braking
remains active. These guards do not implement a fuel-optimal landing footprint
or an approach fuel budget. See the [flight validation plan](docs/FLIGHT_SEQUENCE_VALIDATION.md)
for the airless sequence and atmospheric follow-up.

The executor temporarily raises `CONFIG:IPU` to `BURN_MIN_IPU` (2000 by
default, capped at kOS's maximum) before installing the live governor, so
its high-priority calculations leave time for the main loop. It restores
the previous setting after cutoff or at the next boot after interruption.
The one-second stale-command cutoff remains active.

Maneuver engine limiting uses measured available acceleration and
`BURN_MIN_FULL_THRUST_SECONDS` (2 seconds by default). It scales existing
engine limits only when the full-throttle impulse would be shorter than that;
longer burns use available power. Remaining-dV/control-latency tapering still
reduces throttle near cutoff. There is no separate half-throttle ceiling
below 10 m/s. `STATS burn setup` records `thrustScale` and the resulting
`maxAcc`; the duration floor describes the full-power impulse, not the final
elapsed time including precision tapering or alignment pauses.

Before reducing limits, the executor saves each engine's original percentage
by part UID. Completion, failed alignment and missed windows restore those
exact values; an interrupted setup restores them at the next idle boot.
The restoration intent survives clearing a burn attempt. Disabled engines
stay disabled, and engines attached later keep their own settings.
Older interrupted burns have no saved originals. With the probe core awake,
engines stopped, raw/pilot throttle zero, Abort clear and warp at1x, an explicit
`RUNPATH("0:/cmd/enginelimits.ks",100).` resets every remaining positive limit,
including future stages. Use the status-only form first if some engines have
intentional partial limits. This does not activate engines, stage or burn;
it requests one stock dV recalculation. An unavailable stock fuel estimate
still holds SHAPE admission: wake the core and check the live staging readout
before retrying; the fuel reserve is retained.

After the next maneuver, run `RUNPATH("0:/cmd/burnreport.ks").` to see planned
and measured thrust dV, the independent cap, residual, cutoff reason, and
whether thrust stopped. This compact record survives phase reboots even if
the log fills; the next maneuver replaces it. It cannot reconstruct an older
burn flown before this update. `RUNPATH("0:/cmd/logs.ks").` archives the current
boot's log when connected to KSC.
If the executor misses its strict residual tolerance but the calling phase
independently accepts the live trajectory, `STATS burn handoff` records that
later decision and the cleared pending/started flags. The original cutoff
report is preserved; `burnreport` displays both. Accepted transfer handoffs
also persist `STATS transfer handoff decision=continue` as a decision summary.
This explains progression without changing burn tolerances or arrival checks.
For a direct airless moon encounter with negative Pe, XING can record
`decision=correction-required` and `pause=stage-review`. It retains the
trajectory and cutoff report, removes only its owned residual, and saves
BPLANE as the next phase. **BPLANE has not run yet.** Leave the stage
attached or manually stage with throttle off, then run `REBOOT.` immediately
to plan the correction. Never repeat XING or warp to the encounter on this
trajectory. The SOI alarm and a review deadline 30 minutes before it are
requested before the pause. BPLANE clears the review alarm when resumed.
All corridor, timing, correction and fuel checks still apply.
The route requires a complete stopped burn or a verified small residual
tail (at most0.3m/s and1% of the planned burn), a real future encounter and
immediate BPLANE continuation. Hard cutoff faults, larger unfinished burns,
late/missing encounters and foreign nodes continue to hold in XING.

`TRANSFER_IMPACT_TARGET=1` optionally prefers an impact at departure;
the default is0. It is restricted to direct local airless transfers with
BPLANE next. `TRANSFER_IMPACT_AIM_PE=-5000` requests a shallow impact,
using the existing2km departure tolerance; `TRANSFER_IMPACT_REFINE_DV_CAP=5`
bounds polishing from each selected departure seed. A safe positive arrival
is still accepted as fallback. `CAPTURE_PE` is unchanged and BPLANE must
remove the impact before safe arrival. `TRANSFER_IMPACT_MIN_LEAD=1800`
reserves the correction/review window; it cannot be below600s. This is a
bounded departure preference, not a full optimization of combined departure
and correction cost. The Espoir Mun contract/survey return profile enables
it; other profiles retain their existing departure aims.

The report also prints the saved attempt status and **current** engine
activation, flameout, thrust limiter and staging information. `BURN WAIT`
means the executor is waiting for usable thrust; the previous cutoff report
alone may describe an earlier maneuver. The throttle watchdog refreshes its
timestamp before publishing positive throttle, preventing an intentional
zero-throttle setup or staging wait from being mistaken for a stale command.

After reloading a save following departure, XING checks the actual encounter
before considering the retained node. A departure marker survives burn
cleanup until the next phase is saved, preventing a second departure plan
in that save window. A valid encounter can proceed to arrival correction;
otherwise the mission holds. Older saves can only use the markers they
already contain.

For a Minmus mission whose sequence includes **BPLANE**, if the departure is
already flown but XING holds, inspect the actual orbit and remaining fuel.
To keep the mission and request an arrival correction instead of replaying
the departure, use `RUNPATH("0:/cmd/setphase.ks", "BPLANE").` then `REBOOT.`
from the manual terminal while linked. BPLANE can attempt to reacquire a
near miss within its correction budget; a Minmus encounter/landing is not
guaranteed. Do not use `resumeburn.ks` to replay an overshot departure.

### Multi-leg flights

Airline-style missions (land, swap passengers, fly on) and drone sorties end
each leg normally, then `RUNPATH("0:/cmd/restartflightplan.ks").` archives the
leg's log, rewinds `phase` to the start of the sequence, stamps a fresh
`launch_time`, and reboots. Mission config is untouched.

## Architecture

### Launch and return storage

Atmospheric LAUNCH uses MechJeb for the climb. On airless bodies the
loader selects `ascent` for the climb. Both paths share `launch_circ`
for kOS circularization and `launch_core` for staging, abort, thrust
cutoff and parking. Direct surface returns keep
the launch confirmation and skip the plane and transfer planner. Rendezvous
and configured plane launches retain their window checks. Reboot with
an archive link once to refresh the split libraries before going offline.

For airless missions that stop for a site choice, LAND_PREP preloads
LANDING_REVIEW. The parked review keeps the deorbit planner ready. Choosing
a site with `cmd/landsite.ks` requests the full descent and handoff cache
while linked. Reboot with a link so LAND_DEORBIT can finish any deferred
copies. An existing node, low orbit, loss of link or insufficient disk space
can defer caching. The normal deorbit and offline landing checks still apply.

Fixed-site landers skip the local diversion search library. Flexible-site
missions cache it for offline descent. If you explicitly enable a local
diversion with `cmd/landfallback.ks`, the command checks that the library
is on board before changing the policy. Terrain checks, lighting, radio,
braking and diagnostics remain available for fixed sites.

For Espoir Mun returns, check `free=` at LAND_DEORBIT. Below 60,000 free
bytes the computer warns and continues. To check a complete, freshly
compiled library set, run
`python3 -B scripts/check_deorbit_storage.py --compiled-dir /path/to/lib`.
The report separates code used now from files held for offline handoff.
The estimate uses C1.5's original library footprint and assumes unchanged
space for logs, mission data and other files. The in-flight reading includes
those files and is the best measurement of actual space left.

### Boot chain

`boot/boot.ks` (initially installed in the VAB) syncs only
`lib/boot_lib.ks` + `lib/dependencies.ks`, then delegates: preamble/core
libs load, EVA kerbals are auto-detected (root part `kerbalEVA`), `CORE:TAG`
routes tagged CPUs to `roles/`, untagged CPUs load `craft/<vehicle>.ks`.
The selected mission id is persisted in state. The profile itself is copied
to `1:/missions/<vehicle>/` and run on every boot; profiles are executable
config scripts made of `SET NAME TO value.` lines. Runtime config overrides
live in `1:/run/mission_overrides.ks` as the same kind of `SET` lines;
that file is overwritten by the command/phase that owns the current override
set, never synthesized from state.
Boot plans the library band from the selected mission/phase every boot,
compiles it to KSM (comments cost nothing), prunes stale files, runs the
vehicle defaults, then re-runs the mission profile so mission/body overrides
win before resume. The planned library list is deliberately not cached in
state; if storage runs out mid-boot, the next connected boot can recover the
selected mission from `mission_id` or the cached profile copy.

Craft, role and archive mission scripts use the same compile/copy installer as
libraries. Local execution selects an explicit `.ksm` filename first, then
`.ks`, then a legacy extensionless file. This fixes deployed probes whose
old bootstrap copied `craft/RO9` without an extension while offline discovery
looked only for `.ks` or `.ksm`. Cached compiled profiles retain their exact
mission ID. Profiles generated during flight remain source; rewriting one
invalidates any older bytecode with the same name. Missing craft/profile code
holds the mission instead of continuing with empty defaults.

`ProgramBuilder.ReplaceLabels: Cannot add label throttle... label already
exists` is a kOS bytecode-linking failure. On2026-11-01 the archived compiled
`thrust_cutoff` and `deorbit_burn` libraries both contained
``throttle`0-2090fc22``, from identical zero-throttle locks at matching source
positions. The deorbit executor now uses its own immutable zero variable for
those locks, preserving cutoff behavior while changing the generated identity.
Pull the corrected source and reboot with an archive link to replace the
cached library; no installed bootstrap replacement or mission reset is needed.
The large program dump kOS writes on this error can stall the game.

Existing probes need the revised **installed bootstrap** to compile craft code
on connected boots. While linked, with thrust and both throttle controls zero,
run `RUNPATH("0:/cmd/updateboot.ks").` and reboot when ready. The command compiles
the current archive source in kOS, copies it to an alternate local boot file,
then selects that file using `CORE:BOOTFILENAME`. It preserves the previously
selected boot file and does not change the mission or phase. The following
connected boot installs the craft and selected archive profile as `.ksm` files
for later offline boots. The updated `boot_lib` also recognizes legacy bare
craft files with an older bootstrap, but that bootstrap still needs updating
to use the uniform installer.

### Phase machine and sequences

Mission profiles own `SEQUENCE` — the ordered phase names. Craft scripts map
phase names to handlers and call `runPhases(phaseMap)`; each handler calls
`nextPhase(seq)` when done. The current phase persists to state, so any
reboot resumes exactly where it left off. Shared phases follow the naming
convention `PHASE_NAME -> phasePhaseName`; explicit bindings map the current
phase string to the matching handler after the phase's band is loaded.

### Progressive loading (bands)

Storage is the scarce resource (OCTO = 10 KB, big cores ≈ 100 KB), so code
loads in **bands**: groups of phases whose libraries load together. When the
sequence reaches a phase outside the loaded band, the machine saves
`reload_*` state and asks for a reboot; the next boot loads only the new
band. **A band loads the libraries of every phase in it**, regardless of the
mission — so per-mission code (e.g. ScanSat disposal) lives in its own
phase/band rather than inside a shared band.

### dependencies.ks

`lib/dependencies.ks` is the boot dependency source of truth:

```
dependencyLibs()["core"]         roots loaded always
dependencyLibs()                 library dependency edges
dependencyPhases()               libraries a phase needs
dependencyBands()                phases that load together
```

### State, logs, telemetry

- **State**: native kOS JSON at `1:/run/state.json` via
  `stateGet`/`stateSet` — never raw file I/O for mission state. Survives
  reboots, quickloads, power loss. Legacy SimpleJSON state can be converted
  once with `RUNPATH("0:/cmd/convertstatejson.ks").`.
- **Flight log**: `mLog`/`mLogWarn`/`mLogError` persist decision summaries;
  `mLogSummary` gives final decisions the same reserved space as warnings,
  errors and phase transitions. `mLogDetail` keeps routine search detail on
  the console. `LOG_INFO_TO_FILE = 1` opts into recording detail too.
  Deorbit stores only the top three ranked passes, compact powered-fit rows
  and one full final powered forecast; the remaining ranking/probe/candidate
  rows remain visible on the console.
  Each boot writes a numbered per-core log under `1:/run/logs/<flight>/`;
  archive copies land in `0:/logs/archive/<flight>/` after persisted lines
  when linked and at phase transitions. Routine telemetry stops at
  `LOG_INFO_RESERVE_BYTES` (4,096 bytes), leaving room for final decisions
  and errors. All writes still preserve the unchanged hard
  `LOG_FILE_RESERVE_BYTES` reserve (1,024 bytes) for mission state. Console
  warnings distinguish routine suppression from exhaustion of that reserve. Logs cannot
  reconstruct console-only diagnostics from older flights.
- **Observation telemetry** (`lib/observe.ks`): periodic one-line samples
  streamed straight to `0:/logs/obs/` when linked (offline lines buffer
  locally and flush on reconnect). `cmd/airtest.ks` drops the interval to 1 s
  for PID tuning.

### Storage model

`0:/` is the archive (unlimited, KSC link required); `1:/` is the local
volume. Source compiles to KSM before upload, so comment liberally in `.ks`
files. Once out of link range nothing new can be fetched; everything a
mission might need must be loaded while connected. On storage-constrained
cores, keep per-mission behavior in its own phase/band, avoid persistent
derived state, and use `RUNONCEPATH("0:/cmd/trimstate.ks").` to clear the old
`lib_band_libs` key if an upgraded vessel is stuck on a full local volume.

## Vehicles

| Craft | Type | Notes |
|---|---|---|
| `FR2` | Multi-payload launcher | Legacy name-driven flights + profiles |
| `FR3` | Multi-payload launcher | Banded loading, profile-first, rover/mapper missions |
| `Falcon` | Crew/science launcher | Banded profile flights for crew, tourists, and science returns |
| `FalconHeavy` | Heavy Falcon variant | Falcon plumbing for heavier moon/interplanetary payloads |
| `Espoir` | Local and interplanetary science probe | New hardware; surveyed landings and orbital mapping at Kerbin, Minmus, Duna and Ike |
| `FJ1A` | Juno trainer jet | `airplaneMain()` configuration |
| `FJ4B` | Supersonic jet | AG7 AP / AG8 navigation; manual takeoff and landing |
| `FBIJ` | Business jet | GAP airline missions, multi-leg, touch-and-go aware |
| `FSP1` | Seaplane | SPLASHDOWN/SURFACE_OPS water phases |
| `FSS1` | SSTO spaceplane | Template for the Whiplash/RAPIER era |
| `FDR1` | Hover drone | Kerbin (lift engines) and Mun/Minmus (RCS) |
| `ROVER` | Surface rover | Waypoint driving + science |
| `X_SHOT` | Sounding rocket | SHRIMP thermometer/barometer drops |

### Rockets (FR2 / FR3 / Falcon / FalconHeavy)

Modern profile sequence: `PRELAUNCH, LAUNCH, FAIR, ANTS, PARK, XING, BPLANE,
COAST_1HALF, REFINE_BPLANE, COAST_2HALF, CAPTURE, SHAPE, <payload phases>,
DONE`. Older profiles may still use `MCC` or a single `COAST`. Payload tokens
(`RELAY`, `SCANSAT`, `SCISAT`, `PROBE`, `CRASHPROBE`, `LANDER`,
`ASSISTLANDER`, `ROVER`, `ASSISTROVER`) come from the profile or the legacy
ship name and append their phases automatically.

On new standard Kerbin launches, including 4A1 and Espoir, look for
`STATS launch kosCircularization=True`. MechJeb flies the climb with
circularization disabled. PARK takes control in vacuum after FAIR and
ANTS, checks for zero thrust and plans a prograde maneuver at apoapsis.
The node is visible in the map. kOS aims along the burn vector, starts
about half a burn duration early, and uses live velocity and periapsis
to finish the burn. Ascent staging still respects `LAUNCH_STAGE_LIMIT`.
For waits over a minute it requests a KAC alarm 60 seconds before
ignition. Keep the ship active and the script running through insertion.
Without maneuver-node access in career mode, kOS flies the burn directly.

PARK checks the predicted orbit again before ignition. A reboot can reuse
a matching unflown node. A changed, missing or interrupted plan holds for
review. Check periapsis immediately if PARK stops on a suborbital path.
After verifying cutoff and orbit, kOS removes its own completed node.
Look for `STATS ascent circularize result` and
`STATS launch parking-handoff status=complete`.

To select MechJeb circularization, set `SET LAUNCH_KOS_CIRC TO 0.` in the
mission profile before liftoff. The launch stores its choice across reboots.
Earlier launches, suborbital flights, recovery profiles and parking targets
below 78 km or at/below a deployment altitude retain their previous behavior.
For MechJeb insertion, PARK allows 120 seconds for the controller to finish
after reaching the parking corridor, then stops it and holds on timeout.

If an older launch reaches XING with an expired small circularization node,
the departure corridor check rejects it. Inspect and delete that stale node
in the map, then `REBOOT.` to let XING create the actual transfer. Keep the
departure Pe corridor intact; a missing encounter is not a solved bad Pe.
If a saved, never-ignited XING node has drifted outside that corridor, XING
can adjust its vector at the original epoch before execution. The saved
departure must match, controls must be idle and sufficient time must remain
for alignment and ignition. The adjustment is limited to 1 m/s and 20 game
seconds. Local moon transfers require the correct first encounter and must
pass the original Pe corridor again.

For `moho_flyby`, a reboot can also recover a missing Moho encounter on
an unflown Kerbin escape. Leave the saved node in place at 1×. XING checks
the parent transit and tries up to 24 small changes across three axes. It
rechecks the best direct positive Moho pass before resuming the burn wait.
Look for `STATS transfer flyby-recheck` and `STATS transfer resume-polish`.
A failed search restores the original node. If the probe is still in low
Kerbin orbit and the departure never fired, delete the stale departure,
run `RUNPATH("0:/cmd/transferretry.ks").` and then `REBOOT.` for a new plan.
Flown or interrupted departures keep their separate recovery path.
The installed addon exposes `ASCENT:ENABLED`; the handoff uses that signal
and does not require the newer top-level `NODE` interface.

FR3 adds targeted rover landings (Trajectories deorbit + named/selected
waypoints, optional SCANsat site scan), Mun mapper impact-disposal flows, and
the emergency `mun_rover_emergency_surface` profile. FalconHeavy carries the
new Duna set: polar SCANsat, direct Duna lander, Duna/Ike SCISat lander, and
paired high Molniya-style Duna relays.

### Aircraft

All planes are thin configurations over `airplaneMain()` (`lib/airplane.ks`):
PREFLIGHT (checklist + trim/reverser reset) → FLIGHT → POSTFLIGHT, with
touch-and-go awareness via `MIN_FLIGHT_TIME`/`FINAL_LANDING_SPEED`.

FJ4B uses [craft/FJ4B.ks](craft/FJ4B.ks); name the aircraft `FJ4B` or, for
automatic science collection, `FJ4B-KERBIN-SCIENCE-01`. Its existing cruise
settings remain5,000m/300m/s, with450m/s as the configured top-speed reference.
Bind flaps toAG1 and leaveAG7/AG8 free of part actions. After manual takeoff,
AG7 toggles the autopilot; selecting a Waypoint Manager destination and toggling
AG8 engages navigation. Controllers start disengaged. Landing, engine modes,
airbrakes and rollout remain manual; automatic thrust reverse is disabled.
The new setup uses the shared PID gains, which still need FJ4B flight tuning.
Profile-less boots start in PREFLIGHT and preserve a saved airborne phase on
reboot. Legacy POST_FLIGHT checkpoints remain supported by the shared framework.

Assists use the `PLANE_*` settings in `lib/airplane.ks`: **AG7** toggles the autopilot (wing
leveler + altitude hold + heading hold), **AG8** flies to the Waypoint
Manager selection. Heading hold turns by **banking** (`PLANE_HDG_BANK_SIGN` is the
per-airframe escape hatch); altitude hold flies vertical speed; control
authority gain-schedules with dynamic pressure. Thrust reversers engage
automatically at touchdown when **brakes are held** (a touch-and-go never
brakes) and stow on bounce, brake release, or full stop.

Shakeout: from manual mode, airborne, run `RUNPATH("0:/cmd/airtest.ks").` —
scripted step inputs for each assist with metrics logged; it detects and
flips a wrong `PLANE_HDG_BANK_SIGN` automatically.

Approach data (runway position/headings/glideslope) lives in
`PLANE_APPROACHES` (KSC, Island Airfield) plus optional hand-maintained
entries in `0:/data/approaches.json`.

### SSTO spaceplane (FSS1)

`lib/ssto.ks` bridges the air and orbital worlds:
`PREFLIGHT, AIRCLIMB, ROCKETCLIMB, <any orbital work>, SSTO_DEORBIT,
REENTRY, APPROACH, DONE`. AIRCLIMB holds the airbreathing sweet spot until
thrust decay; ROCKETCLIMB toggles `SSTO_MODE_AG` (bind engine-mode/rocket
ignition there in the editor), flies a pitch program, and circularizes —
after that the spaceplane is a normal orbital vessel (goto works). Return is
a ground-track-lead deorbit, an AoA reentry hold, then glideslope+localizer
to a known runway with decision-height callouts. Engine-agnostic by config:
a Whiplash+rocket build just lowers `SSTO_SWITCH_SPEED`.

### Hover drone (FDR1)

`lib/drone.ks` — guidance ported from the ozin370 quadcopter. Two styles via
`DRONE_STYLE`: **TILT** (throttleable lift engines + reaction wheels, Kerbin)
and **RCS** (level-attitude translation for Mun/Minmus kerbal transport —
no tilting). Modes: **AG7** hover, **AG8** fly to the selected waypoint,
**AG9** land (radar-scheduled flare).
Terrain-lookahead altitude floor, low-fuel/EC autoland, sorties chained with
`restartflightplan`. Sequence: `ARM, FLY, DONE`.

## Mission profiles

Executable config files under `missions/<vehicle>/`, selected from the pad
picker or forced via `stateSet("mission_id", "<id>").` + reboot. The profile
owns the phase order; the craft script owns the hardware. Values are direct
global assignments read by the libraries.

```ks
SET MISSION_ID TO "mun_sat_delivery_3".
SET MISSION_NAME TO "Mun Satellite Delivery Contract 3".
SET TARGET_ TO "MUN".
SET PAYLOADS TO LIST("SCISAT").
SET SEQUENCE TO LIST("LAUNCH", "FAIR", "ANTS", "PARK", "XING", "BPLANE", "COAST_1HALF", "REFINE_BPLANE", "COAST_2HALF", "CAPTURE", "SHAPE", "RELAY_OPS", "DONE").
SET CAPTURE_PE TO 95789.
SET CAPTURE_INC TO 138.9.
SET CAPTURE_LAN TO 51.5.
SET SHAPE_AP TO 903586.
SET SHAPE_PE TO 95789.
SET SHAPE_INC TO 138.9.
SET SHAPE_LAN TO 51.5.
SET SHAPE_AOP TO 269.
```

Boot derives the libraries to load from `SEQUENCE`. `LIBS = ...` replaces the
computed list (escape hatch); `LIBS_EXTRA = ...` appends. While prelaunch,
boot clears any saved profile so a pad reboot re-opens the picker; after
launch, reboots keep mission and phase.

### Espoir fleet profiles

Select each profile independently for a new Espoir-family probe. Adding these
files does not select a mission or launch a craft. Delta-v figures below are
build allowances **remaining after85km Kerbin parking**, including the payload;
the actual departure window, thrust and hardware still determine affordability.
For a [two-launch LKO rendezvous rehearsal](docs/RENDEZVOUS.md#two-launch-espoir-rehearsal-in-low-kerbin-orbit),
launch the target first and wait for its parking confirmation.

| Profile ID | Objective | Transfer / operations allowance |
|---|---|---|
| `duna_orbital_surveyor` | Powered capture,70×90km polar Duna mapping orbit |1500 /1000m/s |
| `ike_orbital_surveyor` | High Duna capture, Ike transfer,70×90km polar mapping orbit |1500 /800m/s |
| `duna_lander` |70km polar Duna parking, surveyed site selection, chute-assisted powered landing |1500 /1300m/s |
| `ike_lander` | High Duna capture,25km polar Ike parking, surveyed landing and surface science |1500 /1300m/s |
| `kerbin_orbital_surveyor` |100×130km polar Kerbin mapping, complete probe retained | Local orbit |
| `kerbin_rdv_target` | Name the craft `Espoir-Kerbin-Target`. Park at 130 km equatorial and stay passive | Local orbit |
| `kerbin_rdv_chaser` | Launch `Espoir-Kerbin-Chaser` to 100 km, automatically intercept the named target and match within 150 m | 500 m/s planning cap, 100 m/s reserve |
| `minmus_rdv_target` | Launch `Espoir-Minmus-Target` from Kerbin into a 35 km polar Minmus orbit and remain passive | Minmus transfer and capture |
| `minmus_rdv_chaser` | Select via `cmd/minmusrdv` on Minmus. Launch to 15 km, intercept and match, then await docking commands | 300 m/s intercept planning cap, 100 m/s reserve |
| `kerbin_mapping_retask` |160×230km polar biome mapping after a completed orbital contract; scanner and relay retained | Already in Kerbin orbit |
| `kerbin_lander` |100km polar parking, operator-selected Kerbin landing, parachutes with optional engine assistance | Local orbit |
| `minmus_orbital_surveyor` |1041045m Ap /465764m Pe,21.6deg inc,255.5deg LAN,157.3deg AoP; review before command-selected polar mapping | Minmus transfer and local operations |
| `minmus_lander` |15km polar parking, selected-site landing, repeat orbital excursions by command | Minmus transfer and local operations |
| `mun_contract_survey_return` |1737680m Ap /1543150m Pe,180deg/AoP34.3deg contract orbit; review,70×90km polar mapping, Kerbin return | Mun transfer and local operations,400m/s return floor |
| `eeloo_flyby` |25km science flyby; optional25km Pe /5000km Ap polar capture, then review | Window-dependent; live capture budget |
| `moho_flyby` | 25 km unpowered science pass, optional sample return | Window-dependent departure, up to 250 m/s of corrections with 150 m/s held in reserve |
| `moho_orbital_surveyor` | Powered70×90km polar Moho mapping orbit | Budget departure and capture for the actual window |
| `moho_lander` |25km polar Moho parking, later site selection and powered surface science | Capture must retain1200m/s for descent |
| `mun_relay_tripack` | Three passive relays in a1000km equatorial Mun ring | Carrier deployment about158m/s plus trim/reserve |
| `minmus_relay_tripack` | Three passive relays in a500km equatorial Minmus ring | Carrier deployment about38m/s plus trim/reserve |

All surveyors retain the CPU, propulsion and scanners as one spacecraft. No
`scansat_decoupler` is required, and none automatically deorbits after mapping.
Switch on the desired scanners in the KSP part menus once deployed. Flight
scripts leave them as you set them, including on reboot and at low charge.
Espoir surveyors still aim for sunlight periodically and warn at 30% battery.
The warning resets at 60%. Check the power balance before leaving the probe.
From an idle kOS prompt, `RUNPATH("0:/cmd/scan.ks").` reports coverage and
`RUNPATH("0:/cmd/scan.ks","start").` requests a one-time start of all available
scanners on the vessel.
The baseline altitudes are editable to suit the installed SCANsat instruments.
The configured types are low-resolution terrain, resource and biome mapping;
fitting the necessary sensors remains a hardware choice. These are independent
surveyors, not relay satellites. Interplanetary probes each need a Kerbin-range direct link.
All Espoir profiles disable automatic coast warp with `COAST_AUTO_WARP=0`,
including their generated Ike operations legs. KAC alarms and clock-based
resumption remain active; the operator controls time warp.

The Eeloo profile aims for a polar encounter before arrival. In `CAPTURE` it
plans the native25km Pe /5000km Ap ellipse and burns only when the actual
node leaves150m/s. If that unflown capture is unaffordable, it removes its own
node and continues into `FLYBY`. This opt-in fallback requires a safe upcoming
airless pass, idle controls, no interrupted/foreign maneuver, and `FLYBY`
immediately after `CAPTURE`; invalid telemetry and execution failures still
hold. The surveyor and lander profiles keep mandatory capture. There is no automatic SHAPE
circularization, landing or Kerbin return on this mission.

Select `moho_flyby` on a new Espoir pad boot. The probe parks at 85 km
above Kerbin and targets a 25 km Moho pass on the natural arrival plane.
When the circular phase estimate would delay launch, this profile enables
`PRELAUNCH_FLYBY_WINDOW` and loads Lambert for PRELAUNCH. From near the
equator it samples the same flight times as XING using predicted planetary
positions at departure and arrival. An estimated eastbound departure at
or below the circular Hohmann cost opens an immediate launch opportunity.
Look for `STATS prelaunch flyby` with `open=True`. Otherwise the standard
window prompt remains available. KAC transfer alarms are independent.
This check estimates departure cost only. The actual orbit, fuel and
encounter still need verification after ascent. Capture missions retain
their original timing policy.

For a stopped Moho departure with `residual-outside-tolerance`, leave
the tail alone and run `REBOOT.` at 1× while still escaping Kerbin.
The profile enables `TRANSFER_FLYBY_ACQUIRE`. With a matching cutoff,
a residual at most 0.3 m/s and 1% of the burn, and a predicted approach
within 1.05 Moho SOI radii, XING can transfer control to BPLANE for
recovery. Look for `decision=acquire-required`. The planner waits for
solar orbit and tries to restore the encounter and target 25 km in one
correction. Failure to validate the correction holds the mission.
Never repeat a flown departure with `transferretry`.

If BPLANE holds in solar orbit with `pe-recovery-not-converged-within-budget`,
check the planned dV against the cap before changing the budget. The solver
can also run out of iterations. For a flyby without a required plane it
steers both components of the miss and checks the predicted Pe after each
step. Look for `STATS bplane flyby-step`. With no manual node or interrupted
burn, use `REBOOT.` with a link to load updated guidance and retry automatically.
This can execute the correction. The Moho profile requires 23–27 km at
correction admission and schedules a later refinement after departure.

The flyby skips capture entirely. Use a Kerbin-range antenna and stay with the
active probe at 1× through the close pass. The science alarm is scheduled
30 seconds before [Moho's 80 km low-space boundary](https://ksp-planet-data.netlify.app/).
**Probe A flies with manual science.** Use the part menus to run and transmit
each experiment. Save at least one Goo can and the Science Jr. for low space.
The probe keeps the alarm and holds in `SCIENCE_OPS` ten minutes after Pe.
An untagged probe never needs a science command to fly the pass.

#### Moho sample return on Espoir Probe B

Keep the same `moho_flyby` profile. A connected boot before the flyby
refreshes the profile and libraries. Keep an active burn running to completion.

- Tag the Science Jr and one Goo can `flyby_low`. Leave the other Goo can,
  thermometer and barometer untagged. Keep the Experiment Storage Unit,
  shield with ablator, probe core and chute on the capsule.
- Tag the separator below the return engines `science_decoupler` and the one
  between the propulsion section and capsule `return_decoupler`. Keep fuel
  isolated. A unique science separator, a retained ScienceBox and at least
  one `flyby_low` part enable automatic sampling without transmission. Let
  the computer run those experiments so it can verify their low-space
  readings before releasing the rack. Missing or ambiguous hardware leaves
  experiments manual. Both separators and verified storage are required for
  recovery.
- Leave the science rack attached during `COAST_1HALF`. For an in-flight
  upgrade, pull the archive and reboot with a link during this coast.
  Keep the normal midpoint alarm. With `FLYBY_RETURN_SEARCH` enabled,
  `REFINE_BPLANE` checks hardware and the incoming orbit. A safe direct
  encounter can wait under solar hold for a second KAC alarm, **Flyby
  return**, 86,400 seconds (four Kerbin days) before SOI entry. An impact
  trajectory goes straight to ordinary periapsis recovery.
- At that alarm stay on the probe at 1×. Leave the temporary node alone.
  The planner compares eight flyby directions at 25 km. It requires a
  projected saving of at least 50 m/s including the correction and powered
  Kerbin capture. The current stage pays for steering. Only the retained
  engines and fuel count toward the trip home, including a 60 m/s reserve.
  The lowest-cost route can take longer. Look for `STATS flyby-return
  selected` and its estimated Kerbin arrival `homeUt`. The normal B-plane
  checks and burn executor still apply. Eve estimates are advisory only.
  Each direction gets up to 25 seconds of extra search time for Eve, even
  when the direct estimate fails. The comparison reserves the final minute
  for direct targeting. A candidate needs a speed mismatch of at most 1 m/s
  and enough room for the turn above Eve's atmosphere plus 10 km.
  An inconclusive comparison falls back to normal altitude refinement.
- After a stopped return-targeting trim, look for
  `decision=flyby-trim-in-corridor`. The computer can retire a verified
  residual of at most 0.011 m/s and 1% of the burn when the actual flyby
  meets the requested corridor. It checks the encounter again before coast.
- If the search is interrupted, inspect the retained node. To discard
  **all** existing nodes and replan from the live orbit in `REFINE_BPLANE`,
  use `RUNPATH("0:/cmd/arrival.ks","replan").` This can execute a burn.
- Stay active at 1× through sampling. Look for `STATS sample collection`.
  After Moho SOI exit, a sample carrier checks the ScienceBox and makes
  one collection attempt for any readings still on the rack. If it stops
  in `FLYBY` after exit, leave the rack attached and reboot at 1× with a
  link, idle controls and no node. A missed low-space experiment produces
  a `missedLow` warning when this flight has a recorded Moho pass and
  observations. Pending experiments, loose readings or missing protected
  records still block release. Review the box before approving a return.
- `SOLAR_RETURN` searches the outgoing orbit for a
  direct transfer to Kerbin. The cost includes powered capture and 60 m/s
  for corrections and entry. No affordable verified encounter means a hold
  with the science stage still attached.
- To check Eve on the actual outgoing orbit, decline approval and run
  `RUNPATH("0:/cmd/evecheck.ks").` at the stopped prompt. Keep the probe
  active, linked and idle at 1× with no node. Allow up to five minutes.
  For an affordable match the command tries up to 37 temporary departures
  and checks for Sun → Eve → Sun → Kerbin with a 95–105 km Kerbin Pe.
  Inspect `native`, `affordable` and the capture margin in
  `0:/logs/archive/_diagnostics/evecheck_*.log`. A missing patch or failed
  search is inconclusive. The command never approves a route, separates
  hardware or burns. Reboot to resume normal direct planning.
- To request an Eve return, run `RUNPATH("0:/cmd/evereturn.ks").` under
  the same conditions. It repeats the search. The predicted flyby must
  clear Eve's atmosphere by at least 10 km. The departure and capture
  must leave the 60 m/s reserve and save at least 25 m/s when the direct
  estimate is available. If direct is unpriced, savings are unknown.
  These are estimates, and the search can miss a cheaper route.
- Press **E** within 120 seconds to approve that itinerary and science rack
  release. Run `REBOOT.` to schedule it. Any other key or timeout holds.
  The flight checks the approved node against KSP before separation,
  after separation and at ignition. It sets SOI alarms for Eve entry and
  exit, checks the actual outgoing Kerbin encounter and capture budget,
  then resumes BPLANE. A lost encounter or unsafe flyby holds for review.
  Never repeat the departure after a burn attempt.
- For a direct return, press **R** within 120 seconds to authorize
  both releases. Any other key or timeout holds. Reboot
  to search again after declining. The approved departure survives a
  reboot. The KAC wake is 20 minutes before departure. Auto-warp stays off.
- At wake the probe rechecks stored records and the native trajectory,
  drops the science rack with the transfer engine, activates the return
  engines and verifies the return from the measured post-separation orbit.
  The rack stays on a solar trajectory. There is no targeted Moho disposal burn.
- B-plane corrections target 100 km above Kerbin. After capture into a
  9,500 km apoapsis orbit, the probe lowers Pe to 52 km, releases propulsion
  and the radios about five minutes before entry, and flies shield-first
  through atmospheric passes with parachute descent. Both controllers load
  before radio separation. Recover the landed capsule in KSP for science.

On Eeloo, `FLYBY_SCIENCE=1` samples supported instruments automatically in
high and low space, using 60 km as the boundary. A wake alarm precedes
the boundary. Solar searches stop for the close pass and sampling runs
twice a second at 1×.
KAC periapsis/review alarms accompany a resident clock loop, which also works
without KAC. The periapsis epoch survives reboot, including a capture that
finishes just after Pe. After ten minutes past Pe, `SCIENCE_OPS` holds for
review of the flown orbit and data. Power below30% or loss of link retains
data; a queued transmission is not a delivery receipt. One-use instruments
can be consumed in high space unless reserved with `FLYBY_SCIENCE_LOW_TAG`.

For Eeloo, the earlier3928m/s LKO build and the operator's3410m/s estimate
leave518m/s before additional corrections. The
[community delta-v map](https://forum.kerbalspaceprogram.com/topic/87463-173-community-delta-v-map-27/)
gives about3460m/s from LKO to low Eeloo orbit before unfavorable plane costs
(950+1140+1370). An independent coplanar, mean-distance vis-viva estimate is
about2093m/s departure plus1153m/s for the high ellipse; low circular capture
would be1369m/s. Thus this build is plausible at a favorable window, not a
guaranteed capture. Eccentricity, inclination and the actual native encounter
can exhaust that margin. Increasing Ap saves about216m/s in that example,
not thousands; the arrival hyperbolic speed still has to be removed.

Deck configuration checked31Oct2026: DTS-J1=2G/0.055t, HG-20=20M;
the active save has rangeModifier=DSNModifier=1. With level3 DSN250G,
one DTS-J1 reaches22.36Gm. Equal dishes combine with the default0.75 exponent,
so the theoretical53.09–127.15Gm Eeloo distance bounds need11–104 DTS-J1s
just to reach the edge of the link (104 weigh5.72t). Stronger antennas are
the practical choice; two50G dishes reach about145Gm, or one100G dish158Gm.
These are calculated limits, not guarantees against occultation or proof of
useful signal at the edge. Moho is within one DTS-J1's nominal range.
Eeloo solar flux is only about1.4–4.2% of Kerbin's inverse-square flux;
allow for the actual probe load and science transmission when sizing power.

The Moho surveyor stays intact. Switch on its scanners manually.
The lander waits in `LANDING_REVIEW` for a surveyed waypoint or `landsite`
coordinates, then uses the existing airless powered descent and ten-minute
surface-science timer. It retains the5deg normal /15deg emergency slope,
sunlight, direct-Kerbin and staging safeguards without assuming RO9 tags.
Its1200m/s capture reserve is a descent allowance, not a promised return or
a substitute for the actual lander thrust/fuel checks.

The Espoir Mun profile `mun_contract_survey_return` captures with15km Pe
and the contract's high Ap, then reaches Ap1737680m/Pe1543150m at180deg
inclination and34.3deg AoP, with a 1 km apsis tolerance. LAN is unconstrained.
A linked reboot refreshes this profile during an existing SHAPE phase while
preserving the mission, return tail and recorded expenditure. Cancel an
obsolete scheduled trim with `shaperetry.ks,"unflown"` before rebooting;
an interrupted burn retains its normal review/retry requirement.
Confirm the contract at SCIENCE_OPS before selecting the polar survey:

```ks
RUNPATH("0:/cmd/orbit.ks",LEXICON("after","scan")).
REBOOT.
```

This replaces the contract goals with70×90km/90deg polar goals,
changes plane while the orbit is still high, then lowers the apsides.
The complete probe stays together; its contract-era SHAPE expenditure,
per-burn/cumulative caps and400m/s return reserve survive the command.
Switch on the scanners manually. When the on-station monitor reports
95% coverage for the scan types it has detected collecting new coverage,
the mission continues to RETURN_SETUP. That is not a guarantee that every
configured scan type is installed or complete. Review the SCANsat map;
if sensors are missing, maps were already complete, or you want an early
return, stop the loop and use:

```ks
RUNPATH("0:/cmd/setphase.ks","RETURN_SETUP").
REBOOT.
```

Return favors KSC and targets a 58 km Kerbin periapsis with excess-fuel
aerobrake assistance and 10 m/s retained for periapsis repair. Fit parachutes to the retained return
core. No automatic warp or RO9-specific stage separation is enabled.
Capture retains1200m/s for later operations; live planners still enforce
actual fuel/engine and return affordability. Neither reserve guarantees
completion for a particular spacecraft. Scanner altitude can be overridden
in the orbit command to match the installed instruments. The contract
review also permits an explicit early return instead of surveying.

The Kerbin mapper's measured Biome/VisualLoRes coverage rose from38.4% at
UT5270725.8 to87.6% at5376664.1 after the100×130km experiment. Survey profiles
now use modest ellipses to change period/ground-track spacing:100×130km for
Kerbin and70×90km for Duna/Ike/Moho. Command-selected `after="scan"` excursions
use70×90km for airless moons after contract review. The low pass and polar
plane remain; capture and assist goals agree with the final ellipse. Explicit
`ap`/`pe` options override these defaults. The installed MODIS sensor's20–250km
range contains these mapping altitudes. Other payloads should use their own
operating ranges. This is an empirical scheduling choice, not a forecast that
every body will achieve the same gain. Existing on-station craft are not given
an automatic burn by a reboot; use the explicit drift commands below.

To move an idle Espoir surveyor from Duna mapping to the high polar contract,
run these commands at 1× with a link, zero throttle and no maneuver pending.

```ks
RUNPATH("0:/cmd/setphase.ks","SHAPE","duna_high_polar").
REBOOT.
```

The target is 3,861,395 × 13,037,417 m (Pe × Ap), inclination 90°,
LAN 178.8° and argument of periapsis 123.1°. The probe stays intact and
finishes at `DONE`. The route holds if a maneuver predicts an encounter
with Ike. It retains the 150 m/s reserve and leaves automatic warp off.

If you switch away during the wait, leave the single scheduled node untouched.
With the probe active at 1×, throttle zero and Abort clear, run `REBOOT.`
with at least 60 seconds left **before ignition**. Look for
`STATS shape resume status=scheduled-unflown`. SHAPE rechecks the flight,
node, budget and projected orbit before ignition and charges the burn only
once. Older saves without a recorded vector can resume only the prograde
raise that turns the old apoapsis into the new periapsis.

If the window is too close or has passed and the matching burn never
started, run `RUNPATH("0:/cmd/shaperetry.ks","unflown").` at the stopped
prompt. Run `REBOOT.` to replan only after it confirms cancellation.
Cancellation releases the reservation for a verified, never-started retask
with a recorded vector. Earlier charges and older plans without a recorded
vector stay in the SHAPE budget.

After a completed Kerbin orbital contract, an idle probe with working scanners
can switch to the orbital-only polar mapping retask:

```ks
RUNPATH("0:/cmd/setphase.ks","SHAPE","kerbin_mapping_retask").
REBOOT.
```

This targets 160 × 230 km at 90°, clears the old AoP goal and retains the
complete relay/scanner craft. Enable biome scanning manually.
The profile keeps the northern
Molniya shaping caps1500m/s per burn/2500m/s cumulative and100m/s fuel reserve;
the existing spent ledger remains. The nominal Molniya conversion costs about
1340m/s impulsively; actual native plans and fuel gates determine feasibility.
It does not launch, release payloads or automatically deorbit. Use it with no
unfinished maneuver; later scanorbit previews can use the live coverage map.
If earlier contract burns/reservations exhaust its cumulative allowance,
`cmd/shapebudget.ks` grants explicitly requested further shaping dV without
erasing expenditure or changing the per-burn limit and physical fuel reserve.

To fill remaining map gaps from an existing near-polar survey orbit, stop
automation at the prompt, keep a link and quicksave, then run:

```ks
RUNPATH("0:/cmd/scanorbit.ks").
```

The command compares six orbits after a common preparation window anchored
to an ascending crossing. Repeated previews before that crossing use the
same future sample times. It compares staying put, raising Ap or lowering Pe
at four sizes (roughly1.25%,2.5%,5%,10% of mean altitude), moving
to exactly90deg, and mirroring inclination across90deg with the same LAN
(85deg becomes95deg). It also tries small inclination changes of+/-0.5deg
and+/-1deg from the current plane, retaining LAN and the altitude limits.
The default search has at most14 distinct candidates; duplicate planes are
removed. A mirror changes track direction but reaches the same
maximum latitude; exactly polar is the candidate that can reach missing
polar caps. Period changes often fill repeated-track gaps at much lower
cost. The helper selects the largest estimated gain per m/s, requiring
improvement over staying put, and may recommend no maneuver.

It samples384 ground-track positions in two interleaved grids against live
[`COMPLETEDSCANS`](https://github.com/KSP-KOS/Kos-Scansat#api) data,
counts each1deg cell once per grid and weights by surface area. Canonical
cell-centre map queries are shared across candidates. Both192-point grids
must improve over staying put by at least10% (or0.1 weighted cell when
the baseline is near zero); the recreated winning node is scored again.
One favorable sample set cannot select a burn. Diagnostics include both
grid scores, step size, intended/actual inclination and period change for
each candidate. Unaffordable plane-change lower bounds skip the native solver
and are recorded in the comparison; every actual node is still validated.
This is a sparse coverage proxy, **not** a scanner-swath simulation or a
guarantee of faster full coverage. The default scan type is the most complete
partially mapped type; verify that the probe carries its sensor. Check its
usable altitude range in SCANsat: the command limits altitude changes to
within10% of the current apsides but cannot discover sensor-specific
field of view or altitude performance through the addon. You can specify
the scan type and restrict candidates, for example:

```ks
RUNPATH("0:/cmd/scanorbit.ks","preview","mirror","BIOME",100,300).
```

For an almost exactly90deg Kerbin surveyor, test just the four small tilts:

```ks
RUNPATH("0:/cmd/scanorbit.ks","preview","tilt","BIOME",50,100).
```

At100km Kerbin altitude, a0.5deg tilt costs about20m/s and1deg about39m/s.
These are candidate costs, not a recommendation to burn without a measured
gain. The same paired10% gain gate, fuel allowance and final native plane/map
checks apply; a preview can still recommend no change. Use `plan` with the
same remaining arguments only after reviewing the comparison.

Arguments are action(`preview`/`plan`), mode(`auto`/`drift`/`tilt`/`polar`/`mirror`),
scan type, dV cap(default50m/s), and retained reserve(default100m/s).
Use a scan-type name reported by your addon. Existing mission per-burn,
cumulative and fuel-reserve limits still apply; the active stage must cover
the maneuver. Near-polar inclinations75–105deg, eccentricity<0.1, safe Pe,
no future SOI patch, no node/pending burn, idle throttle and clear Abort at1x
are required. Start from a stopped SCANSAT_OPS, SCIENCE_OPS or DONE prompt.
No changes are made to the mission's goals, phase, scanners or staging.

To select and fly the recommended change:

```ks
RUNPATH("0:/cmd/scanorbit.ks","plan").
// Inspect the retained node, then:
RUNPATH("0:/cmd/exnode.ks").
// After a successful burn:
REBOOT.
```

`plan` repeats the live comparison and reserves the chosen dV in the shared
SHAPE allowance before leaving its node. A later cancellation retains that
conservative reservation, as with scheduled SHAPE burns. `preview` removes
its temporary nodes and spends no allowance. Search scoring stops on Abort,
context changes or deadlines(45game/60wall seconds, checked between native
planner calls); node ownership is checked before cleanup. Preview removal
waits one physics update before checking for another node. Failure reports
distinguish game/wall deadlines and include live context flags. Quicksave because
a native runtime error can leave a preview node. Each run writes a compact
`scanorbit_<craft>_<UT>.log` directly to `0:/logs/archive/_diagnostics/` for
comparing predicted gain with actual subsequent scans. Flight/coverage
validation of this new helper is pending; Python checks are not a KSP run.

For an explicit period-change experiment when the limited comparison finds
no useful change, `scanraise` plans one prograde burn at periapsis. For the
Kerbin MODIS mapper at roughly99x101km, raising Ap to130km costs about23m/s
and changes pass spacing relative to the old orbit by about1deg per orbit:

```ks
RUNPATH("0:/cmd/scanraise.ks",130).
// Inspect the node and its predicted orbit, then:
RUNPATH("0:/cmd/exnode.ks").
// After a successful burn, resume the saved SCANSAT_OPS phase:
REBOOT.
```

This is an operator-requested orbit experiment; it does not certify a10%
coverage gain or change the automatic comparison's acceptance rules. The
explicit target can exceed that comparison's conservative10% altitude range.
The actual node must retain current Pe within500m, inc/LAN within0.1deg,
near-polar bound orbit/eccentricity<0.1, the mission's safe Pe floor, a180s
lead and every active-stage, per-burn, cumulative and reserve limit. Its dV
is reserved even if later cancelled. No phase/goals/scanners/staging change
and no burn begins here; exnode uses the existing burn/KAC machinery.
Arguments are target Ap in km and optional dV cap(default50m/s). Check the
installed scanner's altitude and daylight limits. The inspected Deck MODIS
has ideal70km/max250km, requires daylight and already has full configured
swath at100km. A new period can shift tracks; it does not widen that swath.
`scanraise_<craft>_<UT>.log` is written directly to the diagnostic archive.

The Minmus surveyor stops in `SCIENCE_OPS` after achieving the requested
contract orbit. Confirm the objective before changing it. Use the following
command to move to a 70 × 90 km polar orbit, then enable the scanners manually.

```ks
RUNPATH("0:/cmd/orbit.ks",LEXICON("after","scan")).
REBOOT.
```

Excursion rejection names the actual blocker and records a compact
`STATS excursion blocked` row. Deleting a visible maneuver node does not
clear the executor's saved `burn_pending`/`burn_started` markers. Inspect
`RUNPATH("0:/cmd/burnreport.ks").` first. After a manually completed burn at
an idle review prompt, if its only failure is a stopped residual tail of
at most0.25m/s, delete that tail node and explicitly acknowledge the achieved
orbit with `RUNPATH("0:/cmd/burnclear.ks").`, then repeat the orbit command.
This requires the same mission/body/launch/phase, a bound airless orbit with
Pe at least10km, Abort clear, zero thrust and throttle, and no remaining node.
It preserves the strict cutoff report, current phase, fuel ledgers, departure
history and engine-restoration intent. Marker removal is one state write;
ordinary excursion commands and automatic residual recovery remain strict.

#### Espoir C Mun sample return

Select `mun_lander_return` in the Espoir boot menu. Stage 1 must separate
the transfer section at `lander_decoupler` and light the landing engines.
Keep the legs and propulsion on that stage through Mun ascent and the
Kerbin midcourse correction. Tag the stage 0 separator **below the heat
shield** `return_decoupler`.
Keep the kOS core, one ScienceBox, a shield with ablator, power, attitude
control and a stock parachute on the capsule side. Put the reaction wheel
above the shield so it stays with the capsule after separation.

The probe flies to 85 km LKO and a 15 km polar Mun orbit. At
`LANDING_REVIEW`, select a sunlit, Kerbin-visible waypoint and run

```ks
RUNPATH("0:/cmd/landsite.ks").
REBOOT.
```

The Mun C planner ranks eight passes over up to two Mun rotations. A
closer ground track on the second rotation can save a large sideways burn,
so the selected pass can be several days away. For a wide miss the planner
tries turning a quarter orbit ahead. It adjusts retrograde speed as it
changes the sideways burn to keep the planned speed after the turn. The
Mun C profile allows up to 80 m/s normal correction. The Trajectories
cross-track limit remains 2 km. Every candidate must still pass the
powered forecast, terrain, lighting and fuel checks.

Espoir Mun return landers require the Sun at least 3° above the horizon
throughout the sampled landing window. At low angles, check local ridge
shadows. If an older flight has a saved Sun override, set it to 3° at a
stopped LAND_DEORBIT with no node using
`RUNPATH("0:/cmd/landlight.ks","policy","SUNLIT",-1,-1,3).` then `REBOOT.`
This preserves the existing radio policy.

The planner requires 1,250 m/s at predicted approach entry. The Mun C
profile advances horizontal braking by 350 m and allows up to 350 m more
for drift after transfer separation. The planner and flight computer use
the same settings and still require a forecast within 750 m of the site.
After touchdown
the probe sets a ten-minute KAC review timer, runs the experiments locally
and verifies one stored record per distinct title. Duplicate readings can
remain on the disposable hardware. After the science dwell, the flight computer
reboots into the [surface review menu](#surface-review-menu). Check the
data and fuel, then press **1** to authorize return setup.

On this profile `RUNPATH("0:/cmd/home.ks").` also selects the shielded
return. Follow the reboot prompt. Relaunch requires
1,100 m/s in the active stage and verified capsule hardware and science.
At both return setup checks, additional readings already in the retained
ScienceBox join the manifest automatically once every earlier record is
verified. A new title still on an experiment must be collected first.
If held, check the reported reason and reboot at 1× with idle controls.
The return uses a 10 km parking orbit. Escape and MCC aim for a **46 km**
Kerbin Pe with a 45.5–46.5 km corridor. Escape favors a periapsis near KSC.
Auto-warp is off.

Shielded Mun and Minmus returns use the same assisted braking policy.
`SAMPLE_ENTRY` wakes five minutes before atmospheric entry to verify the
ScienceBox and plan an optional retrograde burn. It protects 10 m/s of
reserve and the periapsis corridor. At **53 km ASL** on descent, airspeed
above **2,700 m/s** calls for immediate release. Otherwise the stack
separates at **50.5 km ASL**. Mun C1.15 lost legs before its 49.48 km
release. Thermal survival and debris clearance still need flight testing.

After cutoff, the vehicle aims 30° sideways from surface retrograde in
the final eleven seconds (at most 3.5 km) before the expected release. It
accepts partial turns within 5° of the intended arc and 33° of retrograde.
The steering target returns to retrograde immediately after firing.
Checks include the original separator, descent, idle thrust, retained
samples, shield, chute and dynamic pressure. Watch the `ENTRY` lines in
KSP.log for the gate and `STATS sample-entry released` for `offsetDeg`.
Check the separator and shield immediately if separation is unconfirmed.

A reboot after confirmed separation continues passive entry. Generated
returns keep their saved Pe. Older adaptive 49.5 km plans use the new
heights on the next linked boot. Fixed 58 km,
passive Mun (45/56 km), vacuum (0) and powered skip (42 km) plans keep
their release rules.

#### Delaying a C1 entry

If two Kerbin entries overlap, quicksave and stop the waiting program on
the craft to delay. From a linked, idle `SAMPLE_ENTRY` prompt at 1× with
KAC available, no node and at least 30 minutes to Pe, run
`RUNPATH("0:/cmd/parkentry.ks").` This **executes** a radial-out burn for
100 km Pe. It requires the attached stage 1 return stack, a bound inbound
45.5–46.5 km Pe and a clear orbit with affordable apoapsis repair.

If the capsule has **already passed Kerbin** and is escaping toward
the Sun on an ellipse with the same Pe, use
`RUNPATH("0:/cmd/parkentry.ks","recapture").` instead. This **executes**
an outbound braking burn with a radial correction to park at 100 km Pe.
It checks the predicted orbit for intervening encounters and requires
at least 100 m/s spare in the active stage. It refuses hyperbolic escapes,
burns above 300 m/s and departures too close to the SOI boundary.

Wait for **PARKED** and verify the new Pe and KAC wake before switching.
Leave the program stopped. At the replacement wake 15 minutes before
apoapsis, switch back on the outbound leg and `REBOOT.` The original
sample return lowers Pe to its entry target and schedules the next pass.
A high Minmus return orbit can take about 18 Kerbin days for the round trip.

If you switch away after `SAMPLE_ENTRY` schedules the apoapsis repair, keep
the node intact. At 1× with idle controls and Abort off, `REBOOT.` several
minutes before the burn. Look for `STATS reentry-pe status=resuming`.
The program checks the saved burn, node and predicted orbit again. It
holds for review if ignition already started, the node changed, or there
are 60 seconds or less to the node.

#### Measuring a C1 return to KSC or open water

Espoir returns from both moons favor a Kerbin periapsis near KSC. The
escape planner uses each candidate’s inclination, periapsis time and
Kerbin’s rotation. The largest possible preference is worth 10 m/s in
the ranking. Check `STATS return-escape KSC` for the estimated ground
position at ballistic periapsis. Drag, braking and chute deployment can
move touchdown hundreds of kilometres away. Both capsule routes protect
the entry corridor and disable late impact corrections.

1. Use a linked boot before `SAMPLE_ENTRY`. Let the normal return run.
   The probe automatically logs where its unpowered path would cross
   Kerbin's atmosphere, the assist result if fired, separation and touchdown.
   The optional `interface` row samples actual flight if the pass loop sees
   the crossing. The `released` row distinguishes release altitude and
   airspeed from the position and velocity after separation is confirmed.
2. After recovery run `scripts/deck-diagnostics entries` on the host. It
   checks the latest 50 archived boot logs and the tail of KSP.log. For
   saved copies use `python3 scripts/entry_footprint.py boot_*.log KSP.log`.
   The report pairs records by return launch time and core ID. A positive
   `alongKm` is forward from the unpowered crossing and a positive `rightKm`
   is right of that course. Kerbin's rotation is already included.
3. Test the measured pair on a **different, comparable flight**. Compare
   origin, entry velocity and course, Pe, mass, expected assist and release
   policy. Use a linked, stopped prompt in Kerbin space at 1× with Abort
   clear and over ten minutes to Pe. Run once without a node, then optionally
   repeat with one proposed correction more than a minute away on the
   inbound patch. Its predicted Pe must stay within 45.5–46.5 km. This
   compares geometry only. Fuel and burn feasibility still need validation.
   With no arguments `entrycheck` prints just the reference. Substitute the
   measured numbers below.

```ks
RUNPATH("0:/cmd/entrycheck.ks", alongKm, rightKm, 100).
```

The last argument is a **trial search radius in km**, initially 100.
The command samples the predicted spot and five rings around it, then
searches out from KSC longitude in 2° steps along the predicted touchdown
latitude. All 121 terrain readings must be deeper than 10 m. Small islands
can fall between samples. An ocean candidate may require an unreachable
change to the flight path. Changing longitude alone leaves the displayed
latitude error. This preview creates no nodes and never steers or burns.
Record independent prediction errors before using them to size the search
radius. Group flights by Pe and release altitude when calibrating. Keep old
release heights separate when comparing flights.

#### Espoir Minmus landers

`minmus_contract_lander_return` retains its legacy id for flights already
underway, but now flies the polar two-site landing/return campaign. It launches
into85km LKO, targets a90deg arrival in B-plane correction and captures toward
15km polar parking. LAN/AoP are unconstrained; the high21.6deg contract belongs
to `minmus_orbital_surveyor`. There is no contract-shaping or science-review
detour. Existing high captures can still use LAND_PREP to change plane while
high before lowering; SHAPE/LAND_PREP remain valid saved phases. Linked reboot
loads the new arrival goal; an old saved burn must be reviewed/cancelled using
its matching recovery command before changing that attempt.
At `LANDING_REVIEW`, select the first surveyed
waypoint and run `RUNPATH("0:/cmd/landsite.ks").` then `REBOOT.`. Coordinates
are deliberately unset until you select them; sunlight, radio, terrain and
native powered-descent checks still apply.

Fit one stock ScienceBox on the same retained section as the kOS core.
On both visits the return profile keeps **all** readings aboard, including
those with partial radio value. After ten minutes of surface science with a
KAC timer, the computer collects the readings and checks that the box holds
every distinct title and the earlier manifest. Missing or unverified storage
holds the phase for review. A linked reboot resumes the original deadline
and retries collection even if the timer has elapsed. Look for
`storeOnly=True` and the capsule storage confirmation before departure.
The separate `minmus_lander` profile still sends useful surface science.
Automatic surface transmission skips the entire instrument if any reading
has zero or invalid radio value.

#### Surface review menu

The Espoir Mun and Minmus sample-return missions reboot into
`SURFACE_REVIEW` after the science dwell and storage checks. The brakes
stay on. There is no timeout or default launch. Press one key at 1×.

1. **Surface return setup** continues to `SURFACE_RETURN_SETUP`. The
   existing hardware, science and fuel checks still apply.
2. **Hop to the selected waypoint** reads the active navigation waypoint
   on this moon. Select it on the map before pressing **2**. Check the
   name, coordinates and distance, then press **Y** to reboot and fly.
   Any other confirmation key cancels. Range, slope, stage and fuel
   checks apply, including the Mun return's 1,100 m/s active-stage floor.
   After a settled hop landing the original mission resumes with a fresh
   science dwell and the same menu.
3. **Exit to the kOS prompt** keeps the review checkpoint. Use `REBOOT.`
   to reopen the menu. The prompt also lists manual commands.

On the **one-way Espoir Ike lander**, option **1** ends the mission on
Ike. Use **2** then **Y** for a selected waypoint, or **3** for manual
science at the prompt. A one-site `RUNPATH("0:/cmd/hop.ks").` followed by
`REBOOT.` also returns to a fresh ten-minute manual science session and
this menu after touchdown. Explicit multi-site routes keep their local
continue and waypoint commands between legs.

For a tipped lander on an airless moon, choose **3** and make a quicksave.
At 1×, leave the legs deployed, use the upright control point, disable SAS,
RCS and other attitude controllers, and set zero throttle. Once stationary,
run `RUNPATH("0:/cmd/rightlander.ks").` with a link. This attempts one
wheel turn up from the ground. Any terminal key releases steering. It
never commands the engine, gear or staging. A stall means the wheel may
lack leverage. Check all feet after steering releases before considering
a hop or launch. The surface review checkpoint is unchanged.

For a stalled single-Pug 4A1, `RUNPATH("0:/cmd/rightpulse.ks").` only
checks readiness. The fixed engine mostly pushes sideways and can drive
the nose into the ground. Quicksave first, check for clear ground ahead,
disable other controllers and keep the pod as the upright control point.
With the same review setup, tilt 55–87° from vertical and the engine already
active at zero throttle, `RUNPATH("0:/cmd/rightpulse.ks","pulse").` tries
one wheel-assisted rock. It preloads the wheel for a second and skips
the pulse if motion begins. It commands at most 30% throttle and 2 m/s²
for up to 0.20 s, cutting early on motion, tilt change or terminal input.
Keep the terminal focused. Check zero throttle and leg contact afterward.
No staging, automatic repeat or mission advance. If the nose stays down,
restore the save. Avoid repeated sideways pushes.

For a Minmus site beyond hop range, choose **3**, select the waypoint,
run `RUNPATH("0:/cmd/visit.ks").` and `REBOOT.`. This orbital excursion
also returns to science and review with the Kerbin return preserved.

Both Espoir Minmus lander profiles rank fixed-site ground-track passes over
up to two body rotations before trying the best eight passes. The planner
allows 64 Trajectories trials and up to 110 m/s normal correction. A 250 m cross-track miss is a
preference, and the existing physical acceptance/terrain/light/radio/fuel
checks still decide admission. A selected waypoint may therefore get a
deorbit several orbits later rather than an expensive sideways correction
on the next pass. A site selected by the automatic light search retains its
own pass time. The subsequent surface hops use their separate suborbital path.

The contract lander ascends into 15 km parking, then aims for a 46 km
Kerbin periapsis. Like the Mun C lander it needs a stage-0
`return_decoupler` below a core, ScienceBox, charged shield and parachute.
Optionally tag that heat shield `lander_heatshield` or use C1.1’s existing
`reentry_heatshield`. Use only one tag on one shield. The shield must
be unique, retain ablator and have the tagged decoupler as a direct child.
Keep the shield and core on the root side of that joint. Attach the entire
discardable propulsion and science section to the decoupler's far side.
The Minmus return protects stage 1 and targets **46 km**. SAMPLE_ENTRY
verifies the stored science and a 45.5–46.5 km periapsis. About five
minutes before atmospheric entry it checks whether the active engine can
lower apoapsis while keeping Pe in the corridor. It stows deployable hardware
before ignition and retains at least 10 m/s of planned reserve. As it nears
the atmosphere the stack turns toward surface retrograde and tapers thrust
to protect Pe. Braking can continue below 70 km while alignment, pressure,
fuel and trajectory allow. Keep this craft active at 1× through entry.

Cutoff depends on descent speed and the angle left to turn. The controller
budgets 3°/s for steering and six seconds for cutoff and handoff, with a
minimum of 500 m above the release point. The burn is optional.
Braking still budgets cutoff for 55 km. At **53 km ASL** on descent the
computer checks airspeed, even if the assist was skipped. Above 2,700 m/s
it releases there. Otherwise it releases at **50.5 km ASL**. The vehicle
aims 30° sideways for clearance and resumes retrograde after separation.
Existing fixed 58 km releases retain their timing. Separation requires
verified throttle cutoff, alignment along the commanded arc, safe pressure,
the original separator and stored science. The capsule coasts through any
skips without engine assistance. Check the `ENTRY` lines in KSP.log for
the cutoff, gate crossing and release. Older hardware missing the required
parts will hold.

Updating the archive leaves a previously generated return intact. For an
older Espoir Minmus contract return like C1 with AEROBRAKE in its sequence,
stop at the prompt in COAST, MCC or AEROBRAKE with a link, no node or
interrupted burn, Abort clear and 1×. Run during the Minmus escape coast
or inbound at Kerbin outside the atmosphere with at least 900 s to Pe.
Use **one** command, then `REBOOT.` after the armed message.

- `RUNPATH("0:/cmd/capsulereturn.ks").` selects direct 46 km entry with braking assistance and the adaptive release policy above.
- `RUNPATH("0:/cmd/capsulereturn.ks","brake").` selects experimental vacuum
  braking. MCC first raises Pe to 100 km. A retrograde burn there targets
  550 km Ap. A second burn at Ap lowers Pe to 46 km, with separation
  before atmospheric entry. The command requires
  850 m/s on the active stage. Each leg validates its own fuel, native node
  and resulting orbit. An interrupted burn requires inspection. Do not
  discard the engines manually. Neither command launches an immediate burn.

Orbit shaping uses the active transfer stage
and normal guarded executor; landing preparation still requires each burn
to fit its current stage. It can hold for deliberate staging if that fuel
is exhausted. Reserves900m/s after capture/shaping/preparation and500m/s
after the visit command's conservative ascent allowance are admission
floors, not a proven whole-campaign budget. They do not guarantee two sites
and a return on any particular hardware. Extra visits and an early return
remain explicit choices. No automatic warp is enabled.

The original Minmus lander stops in `LANDING_REVIEW` for its first site. Use
`landsite` as described below. After each touchdown it sets the brakes,
gives science ten minutes with a KAC review alarm and returns to the prompt.
Both Minmus lander profiles require at least 80% charge to request a surface
transmission. Readings can still be gathered below that threshold. A queued
transmission can continue drawing power, so check the battery before launch.

To return directly from a settled Minmus or Mun landing, let
science finish or interrupt it with Ctrl+C. Check for any active transmission,
recharge, verify the engines and reaction wheels are enabled and run

```ks
RUNPATH("0:/cmd/home.ks").
```

This replaces the current mission with a 15 km eastward parking ascent and
a Kerbin return. PRELAUNCH auto-arms after 30 seconds. Press H to hold or
Space to arm sooner. Whole-stack Espoir returns target 58 km Pe with a
57–59 km correction corridor, retrograde engine assistance and a 10 m/s
reserve for Pe repairs. Espoir favors KSC at escape and allows a small
impact correction if Trajectories predicts a landing within the fuel and
Pe limits. Other generic returns retain the 52 km target with KSC targeting
off. Auto-warp stays off. The stack stays together through entry. Provide
thermal protection and parachutes for recovery. Without them expect a loss.

To lift off and observe Minmus before choosing another site, run this from
the settled `SURFACE_REVIEW` or `DONE` prompt with an archive link.

```ks
RUNPATH("0:/cmd/orbit.ks","low").
```

After **Excursion saved**, run `REBOOT.` when ready for launch. PRELAUNCH
arms automatically after 30 seconds. Press H to hold or Space to arm early.
The probe targets a circular 15 km polar orbit and stops at `SCIENCE_OPS`.

To land again, select a Minmus waypoint at that stop. You can also use
the same command directly from the surface to skip the observation stop.

```ks
RUNPATH("0:/cmd/visit.ks").
REBOOT.
```

Or pass `LEXICON("lat",latitude,"lng",longitude)` using numeric degrees.
`visit` uses 15 km polar parking, targeted deorbit and powered descent,
then another science stop. For a nearby site, the separate suborbital
command is `RUNPATH("0:/cmd/hop.ks").` with a waypoint selected on the
surface. Follow its arming prompt. For a custom orbit and review, supply
altitudes in metres ASL.

```ks
RUNPATH("0:/cmd/orbit.ks",LEXICON("ap",659734,"pe",554472,"inc",0,"aop",0.4)).
REBOOT.
```

Omit `lan`/`aop` to leave those elements unconstrained. With no arguments,
`orbit` selects 70 km polar and stops for review. The `after="scan"` option
selects 70 × 90 km polar and monitors coverage. Enable scanners manually.
These orbital commands require
`MISSION_EXCURSIONS=1` (both Minmus lander profiles), the mission's current airless target,
idle controls, Abort clear, no existing/interrupted burn or node, and a review
or DONE prompt. Surface ascent requires measured active thrust and current-stage
fuel for a conservative ascent estimate plus `EXCURSION_RESERVE_DV`. On Minmus
allow at least 654 m/s for the lander (300 m/s reserve) or 854 m/s for
the return lander (500 m/s reserve) in the current stage. The same reserve
applies to the next approach whether or not you stop for observation.
The return lander protects 900 m/s during initial SHAPE and descent.
After surface relaunch, `EXCURSION_REBASE_SHAPE=1` moves its shared
SHAPE reserve to 500 m/s too. Independent SHAPE limits and spending
history are preserved. Later native planners
still enforce their own fuel, terrain, sunlight and radio checks. The lander
uses the shared AUTO radio policy, requiring15deg Kerbin elevation until
relays are explicitly declared. It retains5deg terrain and15deg emergency
slope limits. Probe-specific decoupler tags are not assumed.

Commands preserve the mission identity, science records, unrelated overrides
and SHAPE spending ledger. They replace only the selected local sequence and
orbit/site goal. A small `EXCURSION_READY` band restores the original mission
epoch after the ascent's own liftoff clock; a reboot cannot reset SHAPE spending
or increment a landing visit twice. Each explicitly selected visit has a fresh
science context/dwell, while rebooting that visit retains its original deadline.
Existing ascent, SHAPE, descent and KAC/solar waits are reused; no extra flight
controller or automatic payload separation is added. Native contract completion,
repeated ascent/descent and mapping performance still require flight testing.

For XING burns more than eight minutes away, the long coast begins with a
solar aim, reusing the measured panel axis before searching. The burn alarm
is installed first. A stopped craft in a verified parking orbit can aim
without the normal launch-age delay. Solar work ends by the existing
three-minute burn-vector realignment checkpoint; power-health maintenance
uses that same deadline. `STATS burn solar` records the aim result. This does
not enable automatic warp. A linked reboot loads solar into the XING band;
no installed bootstrap replacement is needed.

Espoir Ike launch profiles target an 85 km Pe / 1,600 km Ap powered Duna
capture orbit. The solver still aims within 5 km of 85 km. If the trim
is 0.3 m/s or smaller, the unburned approach can proceed at 80–95 km Pe
after encounter and fuel checks. The direct assist route retains its
80–90 km Duna window. The parking Ap is about 134 km inside the nearest edge of Ike's
sphere of influence. A higher capture could lead directly to an unplanned
Ike flyby and ejection. CAPTURE checks for an onward encounter before
waiting and again at ignition. For a previously scheduled 2,880 km Ap node,
`RUNPATH("0:/cmd/ikeparking.ks").` revises only the retrograde component
and saved delta-v. Check the orbit before rebooting to resume the timed burn.
An approved [pass trial](#espoir-duna-pass-trials) can change the exit Ap. `IKE_SETUP` then writes a local
`ike_orbital_surveyor_ops` or `ike_lander_ops` profile and reboots into its own
Ike transfer. Payload identity, polar/capture targets, scan or landing settings,
fuel reserves and coast automation survive fresh boots. The generated ids have
no archive launch counterpart, so reconnecting cannot restart the Duna leg.
`IKE_MISSION_SETTINGS` supplies the optional captured operations settings;
an empty map retains the existing FalconHeavy flyby-to-Duna-entry behavior.

All four interplanetary missions capture at their destination in polar orbits. Ike missions
retain the high equatorial Duna transfer orbit described above before polar
capture at Ike. There is no direct-impact launch profile. The retired
`duna_impactor` and `duna_science_impact` IDs resolve to `duna_lander`, preserving
saved flight identity, science records and assist checkpoints. Both now use
manual experiments unless you explicitly enabled the optional Ike flyby
sampler on that probe.
A connected reboot installs the canonical profile for later offline use.
Generated Ike operations profiles receive the new goals while safely in orbit;
an already committed descent keeps its existing guidance.

An Ike surveyor or lander can approach on an ellipse that crosses back out of Ike's
sphere of influence. This still requires a capture burn. For this approach
`BPLANE` and `REFINE_BPLANE` check periapsis (68–72 km for surveyors,
23–27 km for landers), time before exit, fuel and the cost of reaching polar
orbit after capture. Look for
`STATS bplane temporary-capture`. The midpoint and SOI alarms stay active.
The mapping target stays at 70 × 90 km across the SOI change. If an earlier
version scheduled a 70 km capture, leave the node in place and reboot at
1× with at least a minute to the maneuver. CAPTURE revalidates the saved
burn, then SHAPE handles the remaining altitude and plane changes.
The Ike surveyor allows up to 450 m/s per SHAPE burn, 500 m/s in total
and keeps 100 m/s in reserve. A linked reboot upgrades the old 300 m/s
default on existing surveyors. Explicit overrides still take precedence.
At a stopped `existing-patch-unmeasurable` prompt with no pending maneuver,
use `REBOOT.` to retry the current phase.

The Ike lander checks its 25 km polar orbit in `SHAPE` before `LANDING_REVIEW`.
It allows up to 500 m/s per turn and 550 m/s total while protecting 700 m/s
for descent. A linked reboot adds this step to older onboard profiles.
The Duna lander stops at `LANDING_REVIEW` after shaping its 70 km polar orbit.
The Kerbin lander uses the same review after100km polar parking and shaping.
They aim for solar power once and return to the prompt until you choose a site.
They wait for you to choose coordinates before planning a deorbit.

**On Ike**, tag the transfer separator `lander_decoupler`. For older Espoir
landers, reboot with a link to refresh the generated mission settings.
At the idle review prompt at 1×, with Abort clear and the transfer stage
still attached, run this once if its separator has no tag.

```ks
RUNPATH("0:/cmd/taglander.ks").
```

Check for `Tagged` before proceeding. This audits the entire next stage and
labels the unique compatible separator without firing it. Resolve any
refusal in orbit. Keep the CPU, roof panel, batteries, antennas, landing
engines and legs on the retained side.

After reviewing the survey, select a waypoint on the current body. The
first command locks the exact coordinates and the reboot starts planning
and can execute a validated burn.

```ks
RUNPATH("0:/cmd/landsite.ks").
REBOOT.
```

Or supply numeric latitude and longitude in degrees:

```ks
RUNPATH("0:/cmd/landsite.ks",LEXICON("lat",12.3,"lng",45.6)).
REBOOT.
```

To **replace a saved site**, select the new navigation waypoint and run
`RUNPATH("0:/cmd/landsite.ks").` again. You can also repeat the numeric
form. Both work from idle `LAND_DEORBIT` or `ATMO_DEORBIT` before ignition
when this flight has a confirmed fixed site. Check the printed coordinates
before rebooting. The light, radio and return settings stay in effect.
On Mun or Minmus, `RUNPATH("0:/cmd/landlight.ks","status").` shows the
saved coordinates and radio policy.

The command requires a safe, idle parking orbit with no maneuver node or saved
burn pending. If an unflown deorbit node is still present, review it first.
To discard that node, run `RUNPATH("0:/cmd/deorbitretry.ks").` and select
the replacement site **before** rebooting.

`landsite` preserves the mission, saves a fixed target, and selects atmospheric deorbit
at Duna/Kerbin or the existing airless deorbit at Ike. Duna additionally requires
measured powered-touchdown authority, fuel and attached stock chutes. Kerbin
requires chutes and measured deorbit fuel plus50m/s reserve; strong touchdown
thrust is optional.
The planner still validates reachability, terrain, light and radio before a burn.

For a steep waypoint on **Espoir Mun C1 or Ike**, activate navigation to the
waypoint and run the following from idle `LANDING_REVIEW` or `LAND_DEORBIT`
with no node. Each call searches within 1,000 m of the active waypoint
on the current body, even when a different site was previously saved.

```ks
RUNPATH("0:/cmd/landsite.ks",1000).
```

To search around the saved site in `LAND_DEORBIT`, deactivate waypoint
navigation first. Check the printed search center and coordinates. Changing
the selection during a search leaves the previous target intact.

The radius can be any positive distance up to 2,000 m. The command checks
the center first, then locks the flattest sample on the nearest ring that
meets the normal slope limit (5° on C1). It uses the planner's 20 m terrain
measurements, independent of SCANsat. It works on airless missions with
separate site scanning disabled. After **Landing site saved**, run `REBOOT.`
to plan. A failed search leaves the previous target intact. The radius bounds
the chosen aim point. Actual touchdown accuracy depends on the descent.

The Duna and Ike landers require sunlight and direct Kerbin elevation of
at least 15°. Ike also checks Duna eclipses and occultation of Kerbin.
The roof panel favors high Sun. Ike requires at least 30° elevation
through the sampled ±300 s window and favors passes closer to 90°.
Select a lower latitude if the Sun stays too low. Check actual antenna
range and local ridge shadows separately.

Ike ranks eight passes over two rotations. The planner allows up to
110 m/s of normal correction, prefers 250 m cross-track error and caps it
at 2 km. A powered forecast must still pass the 1,500 m approach tolerance
and leave 700 m/s on the retained stage. Before committing, the probe
checks the local descent files and requires at least `SOLAR_HOLD_EC`
(75% by default) at the final pre-burn check. A failed power check
preserves the node. Recharge and review it before retrying.

For **hops on Ike**, a linked reboot updates the existing operations
profile. The hop budget keeps 100 m/s of contingency fuel plus 180 m/s
for landing, in addition to three times the larger of the estimated
launch costs. Start with a short flat hop. Selection and launch require
75% charge, Sun at least 30° high and direct Kerbin elevation of at least
15°. Guidance checks the departure site now and samples the destination
from now to ten minutes ahead, including Duna shadow and occultation.
The launch check also verifies the local descent files. A hold during
`HOP` keeps the selected site armed. Reboot only when ready to fly it.

The local `kerbin_lander` also requires a sunlit site, but does not apply the
moon-to-Kerbin center/horizon test while already at Kerbin. Actual communication
still depends on ground stations and antennas. It sets `ATMO_DEORBIT_PE=52000`
with1km tolerance instead of inheriting Duna's5km entry depth. The native
Trajectories footprint and unchanged terrain/time/normal/burn limits must pass
before deorbit. If that shallow pass predicts no impact, the planner holds in
orbit; it never invents a landing or silently lowers the entry corridor.

`ENTRY_POWERED_LANDING=1` loads the optional terminal controller.
`ENTRY_LANDING_REQUIRE_POWER=0` makes the Kerbin profile chute-led: inadequate
engine TWR does not block an otherwise validated deorbit, and the runtime
stopping/attitude guards still prevent unsupported thrust commands. The shared
default remains1, so Duna still requires measured powered-touchdown authority
and its300m/s reserve. Engines/chutes/CPU stay attached; no automatic entry
staging is added. Use chutes suitable for the actual craft mass. Survived land
or water touchdown can enter the600s science session. Native Kerbin targeting,
chute performance and engine assistance remain to be flight-tested.

The one-way Ike lander uses the transfer engine for main braking.
The tagged handoff requires confirmed cutoff, a safe stage layout,
ballistic disposal, flare clearance and sufficient lander fuel. Aim for
Ike surface TWR of 2 or more on the landing engines. The 650 m/s capture
reserve alone cannot guarantee a landing. The fixed site keeps its 5°
slope limit. To explicitly search within 500 m, use
`RUNPATH("0:/cmd/landsite.ks",500).` in place of the exact site command.

#### Manual science on Espoir landers

`duna_lander`, `ike_lander` (including its generated operations leg) and
`moho_lander` set `SCIENCE_MANUAL` to 1. Use the KSP part menus to run,
keep or transmit individual experiments. To save a Science Jr. or Goo can
for the surface, leave it untouched through the approach. Avoid
`cmd/science.ks` for selective collection. It runs all available experiments
and can transmit their data. Control SCANsat scanners manually.

After touchdown, `SURFACE_SCIENCE` sets the brakes, releases steering and
gives you ten minutes at 1× with a KAC review alarm when available. The
original deadline survives reboot. A bounce still requires stable contact
before the mission can advance. The session ends at landed review or
`DONE` without launching. You can continue using part menus after it ends.

The automatic experiment and sample storage libraries are omitted from
manual surface operations unless another phase needs them. Mun and Minmus
sample returns keep automatic storage and verification before ascent.
The manual setting cannot bypass that verification. If you leave the dwell
early on a shielded return, surface return setup collects and verifies the
readings before committing to ascent.

On profiles that still transmit automatically from the surface, the sampler
requests at most one transmission per instrument per visit and spaces
requests at least 30 seconds apart. Rebooting preserves those limits.
Check the R&D ledger and retained data if a request fails. A lost link
does not extend the timer.

Source/control-flow checks cover the two-leg settings, fresh boots, legacy
compatibility, deorbit ownership/fuel/cutoff, landing-provider retention and
resident impact/surface science/KAC waits.
Native compilation, storage fit and flight validation remain pending. The
arrival-intent/timing and safe orbital prefetch changes below are source-tested.
No mandatory blackout/cache gate is introduced. No bootstrap rebuild is needed.

### Interplanetary arrival and optional assists

`BPLANE_ARRIVAL_MODE` distinguishes `ORBIT` (default), `ENTRY`, and `FLYBY`.
Espoir's Duna impact profiles explicitly request ENTRY; orbital profiles keep
ORBIT. Atmospheric entry requires an actual future inbound atmospheric crossing
and periapsis on the native patch. A Duna conic truncated by an Ike encounter
cannot stand in for a proven subsequent Duna entry. Optional entry/flyby
corrections do not reserve fuel for an unwanted orbital capture. Existing fuel,
required-plane, parent-clearance, correction-minimum and node-ownership guards
remain active. A tiny correction can hand forward only when the unburned native
trajectory satisfies the configured arrival goal and fuel constraints.

Late correction timing reserves solver/alignment time and an estimated finite
burn interval from measured limited thrust. The engine's AVAILABLETHRUST already
includes its limiter; it is not scaled twice. Long SOI transits can have one
approach checkpoint and one final checkpoint, bound to the saved flight/phase.
Short moon encounters retain one final retry. Reboot and ETA jitter do not reset
consumed checkpoints. KAC alarms precede solar work, and the running clock wait
still resumes when KAC is absent. CAPTURE validates and reuses its own scheduled
unflown node; other existing/interrupted nodes stay held for explicit recovery.

Espoir opts into `MISSION_CACHE_NEXT_BAND=1`. Boot caches the next two distinct
phase bands, including their conditional providers, without executing that code.
This reaches capture even when coast and refinement alternate between bands.
`MISSION_CACHE_HANDOFF_PHASES` retains explicitly listed bands of a profile
rewrite. Espoir's initial Ike missions retain XING, BPLANE and COAST_1HALF
(including capture), then clear that list in local ops. Orbital copying
requires a link, idle controls, no node/interrupted burn and a safe coast
with more than1800s before a predicted SOI change. Falling hops and atmospheric
danger defer it. The existing4KiB reserve still applies; copy failure is not a
new burn-admission gate. Native compiled fit must still be verified. Legacy
missions keep their existing cache policy.

`IKE_SETUP` now loads `ike_setup` plus shared leg configuration; Duna atmospheric
phases load `duna_entry`. They no longer share an executing band or pull in one
another's flight handlers. `duna_ike_setup` remains a compatibility root for
explicit legacy loads. Shared conic timing lives in `conic_time`.

All four Espoir launch profiles run `ASSIST` after XING. This is an optional
branch based on an **already predicted native itinerary**. Without a complete,
safe and affordable chain, the phase skips `ASSIST_COAST` and continues through
the original BPLANE/coast/powered-capture sequence.

Both the Duna lander and surveyor can pass Ike before polar Duna capture.
The Ike lander and surveyor can instead fly past Duna and capture directly
at Ike, bypassing Duna parking and the separate Ike transfer. Normal mapping
or landing operations follow capture. Legacy atmospheric entry routes require
a proven onward entry and permit only a free Ike pass.

Useful corrections execute through the common maneuver executor. An already
valid natural itinerary needs no burn. The flight record binds the route,
terminal settings, owned node and consumed periapses to this mission/launch.
Fresh admission rechecks gain, fuel and the entire pre-SOI burn interval.
Interrupted/edited maneuvers hold for review; a reboot after burn cleanup
revalidates the raw trajectory and does not burn again. `ASSIST_COAST` has its
own band, without the optimizer. It observes ordered SOI/Pe events, schedules
one persistent midpoint check per long body passage, and uses KAC before solar
work with a clock fallback. Critical seconds run at1x without repeated searches.

At terminal entry it writes the alternate continuation as local overrides
before checkpointing CAPTURE or SCIENCE_ENTRY. The original profile identity
survives connected/offline boots; Ike landing/science/reserve settings remain
attached to that branch. Consumed route state is removed after the next phase
is durable. Later route loss, manual controls or inadequate capture time/fuel
hold the committed flight for review. No speculative fallback burn is flown.
Boot retains both fallback and terminal providers while the optional branch
is ahead; this adds no mandatory cache gate. Disable the branch in a profile
by ending it with `SET MISSION_ASSIST_ROUTE TO LIST().`

The standalone `assistcheck` command remains a preview. It supports an ordered
list of flybys, including repeated bodies, and a terminal orbit/entry goal,
with bounded trials and planning time. Normal transfer/capture bands do not
load the optimizer. Example from a
linked manual prompt when KSP already predicts Ike followed by Duna:

```kos
RUNPATH("0:/cmd/assistcheck.ks", LIST(
    LEXICON("BODY","Ike","MIN_PE",25000),
    LEXICON("BODY","Duna","MIN_PE",75000,"AP",2880000)), 650).
```

The last argument retains650m/s after correction plus estimated capture; it
defaults to100m/s. Body names are data, not Duna/Ike branches. Flybys require
safe, real in-patch periapses and outgoing hyperbolic patches. Parent transits
are checked conservatively; incomplete chains, unrequested encounters and
required-plane misses reject. A terminal `MAX_PE` or `INC` can further constrain
the final patch. Search compares correction plus impulsive capture cost with
the unchanged itinerary, honors the correction cap and reserve, revalidates the
final node, and retains only an improvement of at least25m/s. Failed searches
remove only their own probe; existing nodes, mission state and controls stay
untouched. Successful previews leave a node for manual review and do not fly it.

The older `assistcheck` command requires an existing encounter. The manual
`assistsearch` command below can seek a missing encounter around an existing
node. Automatic mission acquisition and comparison with a separately optimized
direct route remain unimplemented. Ordered unpowered flybys followed by one
terminal capture/entry are supported; multi-capture tour planning is not.
Capture-cost estimates exclude landing/return and detailed finite-burn losses.
KSP's patch-lookahead depth limits how many future legs can be proven. Broad
opportunity acquisition and native flight tests remain queued. Native compilation
and compiled storage fit of these new bands also remain unverified.

### Minmus return via the Mun

On a fresh **ESCAPE**, 4A1 `minmus_lander` and Espoir
`minmus_contract_lander_return` compare a direct departure from low Minmus
orbit with unpowered Mun flybys. Both set `RETURN_MUN_ASSIST` to 1 before
surface ascent. Already generated return profiles retain their original
policy. Use an uncrewed flight, quicksave first, keep the conic patch
limit at 5 and stay active at 1× with a link during the comparison.

The search starts with a direct node to the entry corridor. It skips
imminent or previously scheduled departures. It tries at most 96
temporary nodes over a selection of departure revolutions. If it finds
a qualifying assist, **MINMUS RETURN** waits for a fresh key.

1. **Direct** restores the original maneuver and runs the normal checks.
2. **Earliest Mun assist** selects the earliest qualifying departure found.
3. **Closest KSC track** appears when a different assisted departure
   brings the rotating Kerbin periapsis track appreciably closer to KSC.
   Drag, staging and parachute drift can change the landing point.
4. **Hold** leaves no maneuver. Use `REBOOT.` to compare again.

Options 1–3 authorize flight. Without a qualifying assist the normal direct
return proceeds if it still passes validation. An expired departure holds.
A qualifying flyby must clear the Mun by 25 km, predict a 45.5–46.5 km
Kerbin Pe and save at least 25 m/s after a 10 m/s correction allowance.
The allowance is an estimate. Actual corrections can cost more.
The normal MCC fuel reserve remains protected.

Leave ESCAPE running for the departure and three SOI alarms. The executor
checks the selected route again before ignition. After cutoff, a missing
or unsafe Mun flyby holds for review. After Mun exit the mission reboots
into MCC to measure and, if necessary, repair the Kerbin approach.
Use `RUNPATH("0:/cmd/burnreport.ks").` on a burn hold and inspect the
actual path before attempting any recovery.

### Minmus departure menu

A **fresh XING** offers a route choice on the 4A1 and 4A2 `minmus_lander`
and `minmus_orbit` profiles and Espoir `minmus_lander` and
`minmus_contract_lander_return`. Leave the active craft at 1× with a link,
Abort clear and the engines idle. Polar capture targets 12 km on 4A1
and 15 km on 4A2 and Espoir, with no specified LAN or argument of periapsis. Keep the patch
limit at 5 so KSP can show the full Kerbin → Mun → Kerbin → Minmus path.

Wait for **MINMUS DEPARTURE** after the temporary comparison nodes disappear.
There is no automatic selection.

1. **Direct** runs the regular XING planner. Its actual departure time
   and cost can differ from the sampled direct estimate.
2. **Approve and fly via the Mun** repeats the search for the selected dates,
   keeps the exact maneuver that passes the refreshed checks, verifies the
   encounters again and starts the normal solar, alarm and burn sequence. Select this
   experimental route more than ten minutes before departure. Quicksave
   first and use an uncrewed test flight.
3. **Prompt** leaves XING stopped. Run `REBOOT.` to compare again.

Option 2 shows a reason when unavailable. XING traces the lowest estimated
cost match in the survey. It requires a validated 25 km or higher Mun
flyby, a polar Minmus encounter, at least 25 m/s of estimated savings,
and enough current-stage fuel for departure, capture and another 100 m/s.
The mission's landing and return reserve stays protected. The conservative
departure duration must fit within a tenth of a parking orbit. Savings
exclude finite burn losses and later corrections.

Keep XING running through both Mun SOI transitions. At ignition and after
departure it checks Mun clearance and the estimated velocity correction
needed at Mun exit (at most 50 m/s by default). A small delivery error
can lose the Minmus patch. BPLANE uses the actual orbit after Mun exit
to reacquire or refine the encounter within the normal mission limits.
If a completed departure stopped just outside trim tolerance, leave the
residual node alone. While still approaching the Mun from Kerbin, select
the craft at 1x with idle controls and run `REBOOT.` in XING. The same
recovery runs immediately after future burns. It accepts only a verified
stopped trim within both 0.3 m/s and 1% of planned delta-v, checks the
actual flyby and exit correction, and clears only a matching small tail.
Other failures hold for review. XING cannot silently switch to a direct
departure.

An existing direct node or saved burn uses the previous resume path. To
change an **unflown** transfer, stop the program, verify no departure
thrust was applied and delete only that departure node. In low Kerbin
orbit with throttle zero and Abort clear, run

```kos
RUNPATH("0:/cmd/transferretry.ks").
REBOOT.
```

An approved assist resumes against its saved node and mission on reboot.
Inspect any interrupted burn before changing the flight plan. To disable
the menu on future departures set `MUN_ASSIST_REVIEW` to 0.

### Mun flyby preview

Choose a Minmus mission with an XING phase, including 4A1 or Espoir
`minmus_lander`. Press **H** during PRELAUNCH. At the prompt run

```kos
RUNPATH("0:/cmd/munassist.ks","pause").
REBOOT.
```

Launch normally. The one-time pause leaves the saved phase at XING before
it creates a node. At that prompt, stay on the active vessel at 1× with a
link, zero throttle, Abort clear and no pending burn or node. The parking
orbit must have Pe above the atmosphere, Ap at most 150 km, eccentricity
at most 0.02 and inclination at most 10°. Run

```kos
RUNPATH("0:/cmd/munassist.ks").
```

The survey starts its departure grid 20 minutes ahead, covers three Mun
periods and stops after 240 seconds of game time. It compares 48 direct
samples with three outbound arcs per parking revolution, skipping Mun
departures above 1,100 m/s. It uses the actual parking plane and searches
onward flight times for a speed match within 1 m/s and a bend consistent
with Mun Pe of at least 25 km inside its SOI. Both prices include an ideal
circular capture at the profile altitude. A negative `estimatedGainDv` favors direct flight.
The estimates exclude midcourse corrections, polar targeting, finite burns
and the landing and return reserves.

The command writes `0:/logs/archive/_diagnostics/munassist_*.log`. It
creates no maneuver. The Lambert legs aim at body centers. Even `fits=True`
still requires an offset flyby aim and a native patch trace before flight.
After reviewing the report, `REBOOT.` resumes XING and its route menu on eligible flights.
The preview is separate from the existing fixed-node assist search.

#### Verify a Mun flyby in the map

Quicksave and stay at the stopped XING prompt. The one-time pause has
already been used. If the computer restarts, press a key for manual mode
to prevent direct planning. With at least ten minutes to departure and
no node, supply the three UTs from the **same** `fits=True` line, in
departure, Mun, arrival order. For example, 4A1-Minmus-Lander2 reported

```kos
RUNPATH("0:/cmd/munassist.ks","trace",7824652.6,7845165.4,8103811.3).
```

If direct XING armed a burn before you stopped it, deleting the map node
leaves the saved wait in place. For `node=False pending=true started=false`
on this launch's XING attempt, **verify that no departure thrust was applied**,
then run `RUNPATH("0:/cmd/transferretry.ks").` and retry the trace at the
same prompt. **Do not reboot between commands.** For an interrupted burn
or uncertain flight history, inspect `RUNPATH("0:/cmd/burnreport.ks").` first.

Keep the vessel active at 1× with a link. This opt-in test adjusts the
Mun aim point and measures the resulting exit velocity. It first estimates
where the transfer crosses the Mun's sphere of influence on the way in
and out, using one snapshot of the parking orbit and both moons. Compare the
`STATS flybytrace model` estimate with the first actual `step=0` measurement.
The model samples both directions on each axis. It tries shorter steps
(`reduced`) and can keep the best individual axis sample (`singles`) when
the combined correction fails. The trace tries up to 37 temporary nodes
and removes each one it still owns. Each probe uses the latest parking
orbit at the same departure time. If a correction
worsens the predicted exit velocity, the solver tries a shorter step.
If all four lengths fail and budget remains, it measures the response
over a wider interval once to try a different direction.
Once close to Minmus, it scores corrections by Pe and inclination and
repeats the same aim to estimate drift during the measurements.
The trace uses the Mun's predicted direction at the chosen flyby time
to align measurements across physics ticks. Compare `rawShiftM` with
`maxDepartureShiftM` to see how much of the departure position change
remains after accounting for rotation of the coordinate frame.
`backtracks` counts rejected steps. A successful
`result=encounter` requires KSP to show the Mun flyby above 25 km, a return
to Kerbin's sphere of influence and a Minmus encounter within 0.5° of polar.
The trace accepts Pe from 11.5–12 km for 4A1 or 14.5–15 km for the other
profiles and estimates an impulsive capture to the top of that band. Check
`nodeFree=True` and the `muntrace_*.log` archive. If the command stops
with a node, inspect it or reload the quicksave. Never execute a probe node.

The preview checks the requested vector immediately after writing the node.
It then checks that the node is unchanged and limits both the change in
readback and the settled error to twice the write tolerance, capped at
0.02 m/s. Only the actual KSP patches can qualify the flyby. Executable
nodes still require the tighter tolerance after the wait. XING compares
the settled vector with the requested vector in the same frame using the
Mun's direction at the selected flyby time. On approval, look for
`retained=True frameError=...` in the refreshed trace followed by
`STATS mun-xing decision=approved` in the boot log. If held before
approval with no node or pending burn, run `REBOOT.` to retry.

The trace does not arm a burn or set an alarm. It does not validate finite
burn losses, correction authority or landing and return reserves. A normal
`REBOOT.` with no node starts a fresh XING comparison on eligible flights.

### Manual assist opportunity search

Quicksave first. From a linked manual prompt at 1x, with throttle and Abort off,
keep exactly one planned, unflown maneuver more than five minutes ahead, then:

```kos
RUNPATH("0:/cmd/assistsearch.ks").
```

This command uses the selected Espoir profile's `MISSION_ASSIST_ROUTE` and
original capture/entry goal, with local runtime overrides applied. It reads
the current archive profile when available, otherwise the cached local profile
(including generated operations profiles). It neither advances nor resumes the
mission. An empty route or unsafe/unpriceable original plan produces a diagnostic
failure, rather than claiming a benefit.

In XING, a rough, safe encounter may leave final capture or atmospheric Pe
targeting to BPLANE. That reference is labeled `LOWER`, source
`departure-only-pending-capture` or `departure-only-pending-entry`: it prices
only the mandatory departure and gives no credit for unpriced later costs.
Orbital comparisons may target the same planet or its immediate moon; entry
comparisons keep the same entry body. The candidate still needs the complete
native itinerary and capture/entry proof. This conservative reference can
reject a useful assist whose savings depend on those unpriced operations;
a failure does not prove no better route exists. A later, targeted node can
provide a more informative cost comparison.

The search changes only the node's radial/normal/prograde vector, at its
existing time, within 50 m/s by default. It can use closest approach before the
moon patch exists, but a proposed success requires the complete native route,
safe flybys, the terminal goal, fuel reserve and burn timing. Limits are 64
node probes, 1536 separation samples, 20 game seconds and 30 wall seconds.
The 50 m/s radius exceeds the 25 m/s minimum modeled savings; a radius below 25
cannot save 25 m/s on an already-planned capture whose baseline is just that burn.
It also stops 180s before the estimated start of the full modified burn.
The command issues no warp, attitude, throttle, staging, KAC alarm or phase
changes.
The manual command runs its helpers from the archive. Normal flight bands
load them for enabled midpoint previews. No bootstrap rebuild is needed.

Each probe restores the original vector. The candidate stays in the report,
with no execution option. The report is written directly to
`0:/logs/archive/_diagnostics/assistsearch_<craft>_<UT>.log`, including the
original vector before probing, original patches, route/goals, cost baseline,
progress counts, candidate encounters, timings and restoration status.
Schema2 also records `CAREER():PATCHLIMIT` (the career prediction allowance,
not the map's Conic Patch Limit setting). An `open-hyperbolic-tail` warning means a native
escape patch has no outgoing patch exposed; prediction depth is one possible
cause. Check the game's Conic Patch Limit when the full itinerary is invisible.
Copy that file back for review even when the search finds no useful route.
`referencePolicy=bounded-native-drift-v2` prices the node and records its
delta-v from one snapshot. Derived-magnitude drift permits five parts per
million, bounded to 1–10 mm/s; raw vector and epoch ownership remain strict.
Twice that allowance is charged against fuel, claimed savings and optional
science spending through the same comparison at initial and final admission.
A `reference-check` row reports the rejection reason, snapshot/live delta-v,
drift and tolerance; `priceGuardDv` reports the conservative cost margin.
If a native error or takeover prevents restoration, inspect the archived
original vector or reload the quicksave before using the remaining node.

Advanced arguments are `route, fallbackGoal, reserveDv, changeDv,
scienceExtraDv, seekIndex`. An empty route/goal uses the mission policy;
reserve `-1` selects at least 100 m/s and the current assist/capture reserves.
An explicit fallback goal declares a required capture prefix of the original
plan. The cost model includes the original node plus that capture; an already
achieving capture node is charged once. A complete equivalent direct goal is
labeled `EXACT`; a mandatory parent-capture prefix before later moon operations
is `LOWER`, excluding those later nonnegative costs. Neither is an optimized
direct-route comparison or an exact finite-burn prediction.

Science expenditure defaults to zero. A free direct entry usually has no
capture cost to save, so a paid science detour requires an explicit
`scienceExtraDv` allowance. `seekIndex=-1` selects the first missing route leg.
Full design, API and remaining integration work:
[`docs/PLAN_local_assist_search.md`](docs/PLAN_local_assist_search.md).

To collect an automatic preview at the normal interplanetary midpoint, run
this at a stopped prompt before the checkpoint, then reboot:

```kos
RUNPATH("0:/cmd/assistmcc.ks",1).
REBOOT.
```

The four Espoir Duna and Ike launch profiles enable the preview and
operator review. Other profiles can opt into diagnostics. Use `0` to
disable previews. At `REFINE_BPLANE`, the search prices the planned
correction before discarding even a subminimum trim. A pristine encounter
uses a temporary zero-delta-v node. The search restores the original node
or removes its temporary node before making an offer.

If the full vacuum route saves at least 25 m/s after the pricing margin,
meets the mission limits and has a verified report, the probe can stop
for a decision. Check each Pe and the approval deadline. Choose **one**
command at the stopped prompt, then run `REBOOT.`

- `RUNPATH("0:/cmd/assistmcc.ks","approve").` requests a fresh comparison
  and handoff to ASSIST and ASSIST_COAST. It authorizes only the reviewed
  vacuum route. A changed node, lost route or insufficient margin can block it.
- `RUNPATH("0:/cmd/assistmcc.ks","decline").` returns to normal direct
  refinement. Use this if the proposal has expired.
- `RUNPATH("0:/cmd/assistmcc.ks","air").` takes the direct route and stops
  at Duna for a pass review.
- `RUNPATH("0:/cmd/assistmcc.ks","combined").` approves the vacuum Ike
  flyby and requests a new pass review on reaching Duna again. This option
  requires a Duna destination.

No qualifying proposal means the normal correction path continues.
Atmospheric trials still need their own explicit approval.

On long interplanetary legs, the standard midpoint is followed by up to
two more encounter checks, halfway and four-fifths through the remaining
cruise. With a normal midpoint these are near 75% and 90% of the trip.
They reuse the solar coast, vessel-specific KAC alarms and clock fallback.
The SOI alarm stays separate. Corrections still need to meet the burn
floor and budget. Checks within one Kerbin day of the next deadline are
skipped. The dedicated Moho flyby return review keeps its own schedule.

The preview can try either an Ike flyby followed by Duna capture or a
Duna flyby into direct Ike capture, depending on the mission. It measures
how changing the three maneuver components moves the closest approach
and the predicted periapses and inclination. It tries smaller steps when
a correction makes the result worse. A near miss alone cannot authorize
a burn. Compare `initialMissSoi`, `guidedTrials` and `STATS assist-search closest`
with the final route and cost. An approved correction gets another check
of the route, fuel, node and price at ignition.

Each search has a 50 m/s radius, 64 node probes, 1,536 position samples,
20 game seconds and 30 wall seconds. Reports go directly to
`0:/logs/archive/_diagnostics/assistmcc_<craft>_<UT>.log`. The attempt is saved
before probing. The midpoint (`slot=0`) and existing cruise wakes near 75%
and 90% (`slot=1` and `slot=2`) each allow one search. Rebooting does not
retry a completed slot. A missed opportunity can be reconsidered at the
next eligible wake, at least one Kerbin day later. Declining an offer
skips later previews on this leg. An armed Duna atmospheric trial, final
approach retries, missing link or insufficient time skip the search.
No new wake alarms are needed.
Mun and Minmus transfers do not load the Duna arrival planner.

### Espoir Duna arrival menu

On the first fresh Duna `CAPTURE`, a linked, idle probe can search once more
(`slot=3`) even if its last cruise check was recent. Stay on that vessel at 1x.
It needs an inbound periapsis in the capture corridor and over 30 minutes
plus half the estimated capture burn before Pe. It tests a correction about
10 minutes ahead, within the unspent cruise allowance and the 50 m/s limit.
It leaves scheduled captures alone. A previously armed trial goes straight
to the requested review. The search never runs during landing.

If there's a live alternative, press a key in the terminal. **After 30 seconds
the default is powered capture.** Only available choices appear.

| Key | Action |
| --- | --- |
| 1 | Plan ordinary powered Duna capture. Ike missions plan a separate transfer later. |
| 2 | Authorize the verified vacuum route. A Duna probe flies by Ike. An Ike probe flies by Duna and captures directly at Ike. |
| 3 | Pause to review one 40 km Duna pass from a bound orbit. The probe stays stopped pending approval or cancellation. |
| 4 | Authorize the Ike flyby and pause at the subsequent Duna encounter to price a pass again. Only available on Duna missions. |
| 5 | Hold at the prompt. Run `REBOOT.` to review again while the offer is current. |

The assist must pay for itself without drag. For Ike, the direct comparison
excludes the later Ike transfer and capture. No atmospheric pass preserves a
predicted onward Ike encounter. The controller replans from the recovered orbit.
For option 3, follow the approval procedure below within 300 seconds.
For option 4, run the review step first after the Ike encounter.

An interrupted preview or uncertain node restoration stops for inspection.
Check the archived original vector and any remaining node. In
`REFINE_BPLANE`, `RUNPATH("0:/cmd/arrival.ks","replan").` discards the node
and replans. In Duna `CAPTURE`, inspect and clear any temporary node first.
With idle controls and no pending burn, run
`RUNPATH("0:/cmd/assistmcc.ks","decline").` then `REBOOT.` to use the normal
capture checks. This command never deletes a node.

### Espoir Duna pass trials

The four Duna and Ike surveyor and lander profiles default to powered capture.
They compare atmospheric options in BPLANE, at midpoint and at Duna capture,
including ordered flyby SOI changes on an accepted assist. A cruise preview
cannot authorize an atmospheric burn. Already flying probes need a linked
reboot to pick up the new profile and helpers. No boot script rebuild is needed.

Stock [Duna](https://ksp.huijiwiki.com/wiki/Duna) has a 50 km atmosphere.
For scale, pressure falls from 6,755 Pa at datum to 241 Pa at 20 km and
about 92 Pa at 25 km. [Ike](https://ksp.huijiwiki.com/wiki/Ike) is airless.
The preview samples the [live kOS atmosphere](https://ksp-kos.github.io/KOS/structures/celestial_bodies/atmosphere.html)
at 20, 25, 30, 35 and 40 km ASL. For each hypothetical incoming hyperbola
it reports the speed loss to bind, the larger loss to reach the requested Ap,
the Pe repair cost there and the corresponding effective ballistic coefficients
(mass divided by drag area, kg/m²). The estimate integrates density along an
unperturbed conic. It omits rotation, lift, changing attitude, trajectory
feedback and heating. It cannot certify a safe altitude.

The midpoint search can use one probe of its existing budget to compare
Ike → Duna atmospheric geometry when a post-Ike trajectory is measurable.
The opposite direction can also seek Ike after a vacuum Duna flyby.
Any atmospheric pass invalidates downstream vacuum predictions. Ike missions
that brake at Duna use the actual recovered orbit for a fresh Ike transfer.
An accepted direct flight to Ike bypasses Duna capture and the trial.

**One trial on one probe**

1. Start with a surveyor and a backup save. At its linked, stopped cruise
   prompt with no pending maneuver, request a stop before powered capture.

   ```kos
   RUNPATH("0:/cmd/dunapass.ks","arm").
   REBOOT.
   ```

   Stay available at the Duna SOI alarm. Arming leaves CAPTURE waiting
   for an operator and an archive link while the clock keeps running.
   Leave the other probes unarmed.
2. At Duna CAPTURE with at least 600 seconds to periapsis, review a shallow
   40 km trial. Repeating review with a new altitude replaces the quote.

   ```kos
   RUNPATH("0:/cmd/dunapass.ks","review",40).
   ```

   The trial accepts 30–45 km for this first series. Compare direct and
   no-drag costs, estimated speed and pressure, break-even loss and exit Ap.
   The active stage must cover the transfer burn, lowering, recovery and
   estimated final trim with 20 m/s margin. The vessel must also cover
   the profile reserve. For Ike, trim is an equivalent orbit comparison.
   The subsequent transfer is replanned and its cost is separate.
3. Only after reviewing that quote, approve the same altitude within 300
   seconds and reboot promptly. To decline before the first maneuver use
   `RUNPATH("0:/cmd/dunapass.ks","cancel").` and `REBOOT.` instead.

   ```kos
   RUNPATH("0:/cmd/dunapass.ks","approve",40).
   REBOOT.
   ```

   Remain with the vessel. The engine first captures above the atmosphere
   with temporary Ap 600 km for Duna or 4,000 km for Ike. At Ap it lowers
   Pe for one unpowered surface-retrograde pass. It requests retraction of
   deployable antennas and solar panels, then restores them after exit.
   It never stages or deploys chutes during this trial. KAC and solar
   waits cover the coasts. At the first outbound Ap it raises Pe to 70 km
   or 85 km respectively. An interrupted burn requires inspection. If the
   orbit still crosses the atmosphere, **check the next Ap immediately**
   and raise Pe manually if necessary. A hold cannot prevent reentry.
4. Compare `0:/logs/archive/_diagnostics/dunapass_<craft>_<UT>.log`.
   Use `RUNPATH("0:/cmd/dunapass.ks","report").` to export the saved pass
   after a blackout. Check minimum altitude, peak dynamic pressure in Pa,
   peak pointing error, speed loss corrected for sample altitude, exit Ap,
   remaining stage fuel and estimated savings including trim. The effective
   beta is approximate. Compare similar configurations and use small
   altitude changes only after checking the previous result. To estimate
   the next pass, supply the previous report's `effectiveBeta` as an optional
   third argument after the altitude, for example
   `RUNPATH("0:/cmd/dunapass.ks","review",39,500).` if the measured value
   was 500 kg/m². This estimate never adds fuel credit. For the 40 km
   Duna trials starting at 70 km Pe, break-even is near 26 m/s of drag
   loss at Pe, roughly 464 km exit Ap. Keeping a surveyor in orbit and
   preserving the lander's fuel both take priority over further passes.

Duna landers continue through SHAPE to LANDING_REVIEW. Check measured TWR,
active-stage fuel and chutes there. If necessary configure the landing stage
in stable orbit before selecting the surveyed site with `cmd/landsite.ks`.
The eventual descent is a separate targeted maneuver. KSP's game log also
receives `DUNA PASS` samples and `ENTRY` science and terminal guidance
lines in case a vehicle is lost before its onboard log is archived.

### Espoir: surveyed Duna landing and atmospheric science

Select `duna_lander` for the former atmospheric-science probe. It launches to
85km Kerbin parking, transfers to Duna, captures and shapes a70km polar orbit,
then stops for surveyed landing coordinates. Capture and landing cost more fuel
than direct entry; the build allowances above are estimates, not authorization
to burn beyond measured reserves. No craft is launched by adding these profiles.

After explicit site selection, `ATMO_DEORBIT` surveys future ground passes and
solves burn time and normal impulse together using Trajectories' drag-inclusive
impact. It keeps entry Pe near5km ASL, allows at most64 native probes, and
requires a predicted footprint within1.5km, normal impulse within10m/s and total
deorbit impulse within150m/s. Both the target and footprint must pass the normal
5degree slope limit, sunlight and radio window checks. The executor keeps the
existing KAC/solar coast and fresh preburn validation. A failed solve holds in
orbit; `RUNPATH("0:/cmd/deorbitretry.ks"). REBOOT.` clears an unflown node and
retries the saved site. Interrupted burns require inspection instead.

Duna deorbit requires actual active-stage surface TWR of at least1.5, attached
stock parachutes, and deorbit fuel plus300m/s of active-stage terminal reserve.
Future stages do not supply hypothetical credit. The new atmospheric path does
not stage automatically: keep the CPU, power, direct antenna, chutes and landing
engine attached. The terminal controller uses measured thrust/mass and terrain
height to follow a downward stopping curve, aligns before allowing thrust, and
limits lateral correction to20degrees. It gives drag and chutes the high/fast
entry, then arms the terminal engine below10km AGL and300m/s (or below1.5km for
emergency arrest). It does not hover to recover a distant miss. Alignment, Abort,
pilot input, vessel/stage changes, stale updates and contact cut thrust; stopping
uses the shared verified throttle cutoff. Terminal telemetry records height,
stopping height, descent target, lateral speed, aim error, throttle, fuel and
applied impulse for flight tuning. This path has numerical/source fixtures;
actual Trajectories convergence, chute aerodynamics and touchdown still need
native flight tests. It is not a guarantee of a precise or survivable landing.

`SCIENCE_ENTRY` stays active through descent with safe stock-chute requests
and the optional terminal controller. Run any atmospheric experiments manually.
Chutes are requested only while descending inside Duna's atmosphere at 1×
with idle thrust and controls,
using [kOS safe deployment](https://ksp-kos.github.io/KOS/commands/flight/systems.html#chutessafe).
It leaves pressure and full-deployment settings unchanged and does not force
RealChute deployment. `RUNPATH("0:/cmd/entrychutes.ks",0). REBOOT.` disables the
requests; use1 to re-enable. Atmospheric deorbit still requires attached chutes.
An unexpected skip-out retains the existing bounded pass and KAC handling.
Touchdown leads directly to the ten-minute [manual science session](#manual-science-on-espoir-landers).
No ascent or return is scheduled.

Optional Ike flyby science stays off by default. Use
`RUNPATH("0:/cmd/flybyscience.ks",1). REBOOT.` to enable it on one Duna
lander. Use `0` to disable an earlier opt-in. This only samples at Ike
and can consume one-use experiments before Duna. Duna entry and surface
experiments remain manual. Any adopted assist must still deliver the
requested polar parking orbit. The ordinary science-entry phase remains usable
by legacy missions without loading the optional terminal controller.

The optional sampler discovers kOS `ScienceExperimentModule` instruments,
including supported DMagic types, by module index. It deploys in each
configured body/altitude/biome context, waits without blocking guidance for
data, and requests transmission when a home link and at least5% battery are
available. Old data and active animated measurements are preserved; an
unavailable undeployed request retries after10s, an unsuccessful transmission
request after30s. Rerunnable instruments can measure again in a new context;
one-shot instruments can become inoperable after their first transmission.
Sampling boundaries in `SCIENCE_ENTRY_BANDS` are editable for modified
science rules; without SCANsat, altitude/body contexts still work but biome
changes cannot trigger additional runs.

`STATS science-flight observed` records obtained readings;
`transmit-request ... deliveryConfirmed=False` records queue submission.
kOS queues the data and removes the experiment copy before delivery, so
these messages are **not confirmed science credit**. See the
[kOS experiment API](https://ksp-kos.github.io/KOS/structures/vessels/scienceexperiment.html)
and [stock transmission implementation](https://github.com/KSP-KOS/KOS/blob/develop/src/kOS/Suffixed/PartModuleField/StockScienceExperimentFields.cs).
Use the R&D ledger to confirm credited science. These STATS rows use the
normal boot-log archive path. Espoir now enables idle orbital entry-code
prefetch; copy failures remain diagnostic and do not create a mandatory cache
gate. Native compilation, storage fit and offline flight remain unverified;
check the cache diagnostics before relying on an offline reboot.

For the new build, provide a Duna-range communication link, deployable
antennas/solar through the normal launcher tags, enough EC for instrument
and antenna bursts, attitude authority, suitable instruments and the chosen
entry protection. No thermometer or science-container prelaunch check has
been added. Flight-computer configuration is prepared; hardware capability
has not yet been demonstrated.

### B-plane measurement and recovery

Arrival geometry reads the selected encounter patch's own `POSITION` and
`VELOCITY:ORBIT`, with position referred to that body's current center.
These extrapolate that conic at current UT, so a large reported `rKm` before
arrival is expected. They avoid combining vessel/body future-position wrappers
or allowing a pending maneuver to contaminate an unburned-patch measurement.
The patch-local vector behavior is implemented in
[kOS OrbitInfo](https://github.com/KSP-KOS/KOS/blob/develop/src/kOS/Suffixed/OrbitInfo.cs).
Energy, angular momentum and eccentricity must independently agree with
the native elements within0.1%; otherwise measurement fails closed.
`STATS bplane-measure frame=patch-current` reports the three consistency
errors. This check does not widen the requested Pe/plane corridor.

With `BPLANE_REQUIRE_PLANE=0`, an infeasible requested plane is evaluated
against its closest achievable normal. An arrival plane must contain the
incoming asymptote: the Ike carriers' Duna85km solutions had irreducible
inclinations near0.30/0.35deg, so comparing them only to the exact equator
incorrectly failed the0.2deg check despite converged B-vectors. Projection
now applies to small tilts too, and free-LAN requests use the analytically
nearest feasible inclination boundary. Solver scoring, convergence and the
fresh unburned-patch completion check share that goal. Optional completion
requires valid vector evidence when native elements miss the original request.
`STATS bplane plane-policy ... metric=closest-achievable` identifies this
policy. Required-plane missions (`BPLANE_REQUIRE_PLANE=1`), including final
polar Ike capture and Duna landers, still use the original requested elements
and tolerances. Pe, native-event, fuel and burn-minimum guards remain.

At a stopped prompt with idle thrust and warp off, run:

```ks
RUNPATH("0:/cmd/bplanecheck.ks").
```

It writes directly to `0:/logs/archive/_diagnostics/bplanecheck_*.log`,
including native elements/raw vectors, measurement validity, B-vector and
the unchanged last executor report. It does not create, delete or execute
a maneuver, advance the phase, or change attitude/throttle. The snapshot
can run while an interrupted correction is retained or from a coast phase.

An unflown correction's reserved cost is charged once across reboot.
Increasing that node's cost charges the difference; a different node pays
its full cost. A pending reservation write is completed after a power loss.
Only that same unflown reservation receives cumulative-budget credit when
revalidating; per-burn limits and actual fuel reserves remain unchanged.
Older recorded overcharges are not silently refunded.

The executor still reports a failed burn if its residual exceeds its strict
limit. Early `BPLANE` may hand a verified tiny trim tail to the existing timed
midcourse only when the new durable reservation binds mission/launch/body/node,
the trim cutoff and physical stop are verified, residual is at most0.3m/s and
1% of planned delta-v, the actual encounter/parent coast is safe, and fuel
covers capture, reserve and the next correction allowance. That handoff
preserves the failed report and spent ledger; `finalCorridorAccepted=False`
makes clear that refinement and final arrival admission still remain.
Late refinements, legacy/unbound intent and any other fault retain review.
For an already-held legacy correction, explicit
`RUNPATH("0:/cmd/arrival.ks","replan").` discards its residual and replans
from the achieved trajectory while preserving the spent budget.

### RO8 moon landing and return

RO9's moon-return profiles now aim for **52 km Kerbin Pe**. They keep a
separate `RETURN_PE_MIN=52000` lower bound when generating the surface-ascent
and Kerbin-return profiles, so the existing 1 km tolerance permits 52–53 km
MCC/site corrections. The normal 50 m/s MCC reserve and 10 m/s aerobrake repair
reserve remain. Older RO8 profiles retain their 53 km target described below.
An already-generated return keeps its saved settings. For a held Kerbin MCC,
`RUNPATH("0:/cmd/returnmcc.ks",52000,0).` explicitly releases the MCC reserve
and requests 52 km within 250 m; then `REBOOT.` to plan and execute within live
fuel. This keeps the mission, alarms, staging and assistance policy. It
refuses existing/interrupted nodes and does not start a burn itself.

Arrival precision is budgeted separately from reaching the moon. Both RO8
profiles limit corrections of an existing encounter to 10 m/s per burn and
20 m/s total across BPLANE/REFINE_BPLANE, preserving 900 m/s on the Mun mission
or 400 m/s on Minmus according to stock vacuum dV. Optional corrections may
shift SOI entry by at most 600 seconds and raise the estimated periapsis
capture cost by at most 5 m/s. A real patch with an unusable B-plane
measurement holds instead of invoking lost-encounter acquisition. An
unconverged optional correction is never burned as a partial improvement.
During early `BPLANE`, a safe future airless encounter with the normal
`COAST_1HALF → REFINE_BPLANE` sequence hands that retry to midcourse
automatically. The mission stays active, maintains solar attitude, sets its
midpoint alarm and retries when the running coast reaches the wake time.
KAC stops warp; the coast loop performs the continuation. An overdue saved
midpoint retries immediately. The required polar plane and all correction
budgets are still checked by refinement before a burn or capture handoff.

This pre-SOI wait checks the current parent orbit's clearance and the direct
future encounter. The target's review Pe floor does not apply to waiting:
the reported 8.44 km Mun Pe can still be corrected before arrival from a
safe 78.3 km Kerbin orbit. Actual arrival/capture Pe and plane gates remain.
When a correction leaves the hypothetical Kerbin Pe inside its atmosphere,
the wait instead requires a finite elliptical time-to-atmosphere proof: the
moon encounter must precede atmospheric entry by `SOI_BUFFER_TIME` (120 s).
`STATS bplane parent-coast` reports those ETAs and the clearance decision.
Current atmospheric entry, invalid data or an unproven coast still blocks.
Converged corrections at or below the shared 0.3 m/s execution minimum are
removed and deferred through the same live retry path. A small residual
outside the strict plane tolerance therefore stays assigned to midcourse;
skipping a tiny early burn does not approve capture or abandon refinement.
After a failed midpoint refinement, the next full solve is a single final
check, normally **15 minutes before SOI entry** (`BPLANE_FINAL_REFINE_LEAD=900`).
The former policy repeatedly halved the remaining window and produced
shorter, unnecessary retry intervals. The final wake stays outside the
existing SOI/burn safety margin even if a shorter lead is configured.
A named `B-plane retry` alarm and the shared solar/clock loop keep the
mission running. The pending wake and completed checkpoint survive reboot;
small encounter-ETA changes cannot manufacture another final check.
Explicit arrival `replan` or a flown correction clears that checkpoint.
`STATS bplane retry-resume ... solvingNow=True` marks the final solve;
`retry-blocked ... after=...` records why that attempt was rejected.
`final-refinement-checkpoint-used` can follow a below-minimum correction;
it does not mean the scheduled wake was skipped.
Without KAC, the clock loop still wakes; battery/warp health checks remain.
When KAC is available, a separate `<vessel>: SOI: <body>` alarm is created
from the native encounter during BPLANE and before the midpoint/final waits.
Corrections refresh its time from the actual orbit; temporary maneuver
predictions do not retime it. Cleaning a retry alarm leaves the SOI alarm
intact, and the normal arrival wait removes it after SOI entry. Cached
alarms must still be future-dated and match the actual requested time.
`STATS soi-alarm` records the target, absolute UT, ETA and alarm ID.
Both B-plane solver modes also bound the node time to stay before native
SOI entry, retaining the 120-second SOI buffer and at least 30 seconds of
node lead. A late boot must not place a default 300-second-ahead correction
inside the target body's patch. The planner settles warp before choosing
that time, then rechecks lead and predicted entry after solving.
`STATS bplane node-time` and `STATS bplane timing` record these margins;
an exhausted window holds with `insufficient-pre-soi-burn-lead`. A late
window may still be too short to solve, align and execute safely.
If the final attempt still fails, no safe
retry window remains, or a mission correction violates its admission limits,
`ARRIVAL BLOCKED` prints the reason, settles warp to 1x and returns to the
Godspeed prompt for manual control. The saved phase stays unchanged; it
does not fly the rejected node, advance to capture or require an Abort toggle.
Timed `ARRIVAL RETRY` waits continue running and resume automatically at their
scheduled checkpoint; only a blocked arrival yields to the prompt.

RO9's Mun polar science mission has a separate correction allowance: 100 m/s
per early/refinement burn, 150 m/s total, plus a 900 m/s margin after predicted
capture. The reported 10 m/s cap left its required polar plane 70° away.
Its subsequent SHAPE allowance is 60 m/s per burn and 80 m/s total, including
the roughly 44 m/s required to lower the deliberately captured 100 km
apoapsis to the 15 km science orbit. The old 10/20 m/s cleanup allowance
could not perform that requested circularization. The 650 m/s SHAPE reserve
remains a burn-admission floor, not proof of a landing and return budget.
`STATS shape budget` includes per-burn/total caps and separate `burnOk`,
`totalOk`, `reserveOk` decisions. After archive sync, a connected reboot in
SHAPE replans from the retained orbit using this profile; it does not refund
previous shaping expenditure or skip the requested orbit.

When reusing a satellite for another orbital contract, cumulative SHAPE
spending carries across profile switches on the same body/launch. At an idle
SHAPE budget hold with no maneuver node, use
`RUNPATH("0:/cmd/shapebudget.ks",1500).` then `REBOOT.` to grant1500m/s
of further allowance. This changes only the cumulative cap to recorded
spending plus the requested allowance; it preserves the ledger, per-burn
cap, physical fuel reserve, targets and mission. A new body/launch starts
from zero as in normal SHAPE admission. This does not ignite or stage.
SHAPE now settles warp before planning/retries, including shared plane
matching, and checks finite node lead of at least60s before charging a burn.
An expired candidate holds with `budgetCharged=False` rather than consuming
allowance on a node that is already too late to execute.

Plane matching seeds a full velocity rotation, including the retrograde
component needed to preserve orbital speed. On eccentric orbits it also
projects the change onto the radial node axis. Native predicted patches
choose axis signs and retain the existing bound-orbit/periapsis checks
before refinement. `STATS plane-match plan` records
`seedModel=velocity-rotation` and the three seed components. A failed
refinement or an unaffordable correction still holds without burning.

`SHAPE_MIN_BURN_DV` (default **0.4 m/s**) applies to every final SHAPE and
DEPARTURE_SHAPE node: plane, AoP and apsis corrections, including nodes that
shrink during refinement or retry. Sub-minimum trims are removed before
budget admission, alarms or execution. The planner can continue with another
useful correction; if only tiny corrections remain outside the configured
orbit tolerances, it holds at the prompt with those errors rather than
declaring success. `STATS shape decision=skip` records the label, exact dV,
floor and ETA; `STATS shape execution` records admitted burns and live errors.
The `set-pe-for-ap` fallback is used only when the entire allowed Ap corridor
lies below current Pe, never just because a normal AP trim
was below the minimum. If current Pe already lies inside the requested Ap
corridor, the planner can circularize there instead of demanding a tiny Pe
trim before lowering a large Ap. Final orbit checks still use the same corridor.

When both apsides need adjustment and AoP is unconstrained, SHAPE first tests
a combined radial/prograde burn at the next apoapsis. It can avoid a tiny
Ap precursor and an extra revolution when the current apoapsis lies inside
the target ellipse. Both native predicted apsides must meet the existing
altitude tolerance, with the same safe Pe, plane, fuel and budget checks.
The joint burn may cost at most0.05m/s more than the two ideal tangent burns;
otherwise the ordinary separate-burn planner remains in use. An AoP contract
always retains the existing placed-apsis planner.

A barely-outside Ap trim is deferred behind a major Pe raise. An outstanding
AoP correction precedes apsis cleanup when both apsides lie within twice
their configured altitude tolerance, or their combined ideal trim cost is
at most10% of the ideal apsidal rotation cost. This avoids waiting a whole
revolution for a0.06m/s trim before a20m/s rotation just because the altitude
tolerance is strict. Larger orbit resizing still comes first. These estimates
select burn order only; native node validation and the original final
altitude/angular tolerances remain mandatory.
AoP planning uses SHAPE's angular tolerance, including corrections below
the generic planner's two-degree default. Long SHAPE/DEPARTURE_SHAPE waits
load solar support, install the maneuver KAC alarm before aiming, maintain
the solar hold and return to burn alignment180 seconds before ignition.
No KAC or failed solar aim retains the resident clock wait and normal
alignment/cutoff checks.

Operational parking profiles can set `SHAPE_OPERATIONAL_TOLERANCE=1` to use
the same bounded accuracy policy as `LAND_PREP`: translate a20ms full-thrust
impulse allowance, the minimum useful burn and executor residual into target
apsis errors. This is an accuracy policy; the executor can limit thrust more
finely. The extra allowance is capped at10% of the lower requested altitude
and never tightens a wider configured tolerance. Target geometry keeps the
corridor from changing with each major orbit correction. Plane tolerances,
native node validation, fuel/stage limits and hard Pe clearance still apply.
The default is0, so explicit orbital contracts retain their exact configured
tolerances. Both Espoir Minmus landing profiles opt in with a1km baseline;
the separate Minmus orbital-contract surveyor remains strict.

Precision orbit profiles can explicitly lower `SHAPE_MIN_BURN_DV` and set
`SHAPE_BURN_TOLERANCE` to a finer executor residual (minimum 0.001 m/s).
The residual override applies only during each SHAPE/DEPARTURE_SHAPE burn;
the previous executor settings are restored on success or failure. It never
loosens an already stricter cutoff. All throttle, alignment, staging, impulse,
budget and final orbit checks remain active. `SHAPE_MIN_PE` defaults to
10,000 m and is shared by plane and apsis refiners; an explicit airless-body
profile may choose a different safe floor. Atmospheric bodies always retain
at least atmosphere height plus 10 km. A target Pe corridor entirely below
the floor holds before planning, with the conflicting values in the log.

An interrupted SHAPE burn now holds with its node intact, including on reboot.
After inspecting the orbit, run `RUNPATH("0:/cmd/shaperetry.ks").` and then
`REBOOT.` to calculate the remaining corrections. The command requires the
matching interrupted SHAPE/body, stable orbit, Abort clear and zero physical,
raw and pilot throttle; it clears only the attempt and matching next node,
retaining the budget, profile, overrides and last burn report. If an older
version left a different retry node, it preserves that node: inspect it and,
if unwanted, `REMOVE NEXTNODE.` before retrying the command.

To cancel a scheduled SHAPE/LAND_PREP trim that has never ignited, use
`RUNPATH("0:/cmd/shaperetry.ks","unflown").` then `REBOOT.`. This explicit
mode requires a matching mission, launch and body, idle controls and a
safe orbit. If a node remains, the command checks its time, planned
delta-v and any recorded vector before removal. It also works if you
already removed the node. It clears the attempt and its timed Burn
alarm, preserving other alarms, the mission and last burn report.
Only a verified, never-started SHAPE retask with a recorded vector can
release its own budget reservation. Interrupted burns retain the default
retry mode. For the Mun profile's old624m Ap trim, the updated1km tolerance
then lets SHAPE complete without scheduling another correction.

The executor distinguishes its full-vector live cutoff sample from the
residual measured after thrust settles. Only a recorded `live-node-trim`
sample within tolerance allows a bounded final-sample settling margin:
the smaller of half the tolerance and 0.001 m/s. Thus a 0.001 m/s cutoff
allows a final sample up to 0.0015 m/s; it does not raise the throttle cutoff
target. Axis-only trims, invalid evidence and larger residuals remain subject
to the strict check; physical-cutoff and watchdog faults still fail. Cutoff,
sampled residual and acceptance limit are logged to nine decimal places.

The fixed-site RO9 Mun profile also permits up to 10 m/s of normal correction
in its deorbit burn. It prefers cross-track error below 250 m. At the operator's
request its deorbit cross-track limit is now 2 km, allowing the reported
1.563 km miss to proceed to powered validation. Its separate 1,500 m landing
target tolerance is unchanged; admission is not a promise of touchdown accuracy.
Other profiles retain their existing cross-track limits. Its locked
contract coordinates and light policy remain unchanged. The deorbit search
tries one burn angle across the available windows before alternate angles;
all trials still share the 64-evaluation limit. This profile first surveys up
to one Mun rotation for the eight closest unburned ground-track passes, then
tests those passes with Trajectories. Eight consecutive orbits can miss a
fixed site after its usable approach has already passed. The setting is
`TARGET_DEORBIT_PASS_LOOKAHEAD_ROTATIONS=1`; zero retains consecutive windows.
`STATS deorbit fixed-pass` reports each ranked pass UT and unburned miss;
these are seeds, not approved landing predictions. A selected pass may be
many hours away. The executor installs its KAC alarm before solar hold,
remains running through the coast, and rechecks geometry, terrain, fuel and
light before alignment. No installed bootstrap update is needed.
Far-downfield footprints first get a bounded retrograde-only refinement
before the timing/normal solve; `STATS deorbit range-seed` records its progress.
A hold now ends with
`STATS deorbit best-rejected`, showing the closest footprint's geometry
reason, light result, window, retro/normal dV, downfield/cross-track distance,
cross-track limit, impact angle and Pe. A budget stop is not proof that the
target is unreachable. After sync, a connected reboot in LAND_DEORBIT replans.
The full solver now uses a minimum-length Newton step across prograde,
radial and normal axes, with up to 16 iterations. Both line-search/total
caps and the 600-second arrival-shift/5 m/s capture-cost-increase limits
remain. These changes have source/numerical checks; native flight convergence
still needs verification.

These checks apply to retained maneuver nodes on reboot as well as new
plans. Operator previews, explicitly configured candidate review, and
interrupted burns retain the manual review policy. They do not enable
automatic retry or silently waive polar orbit/landing-site requirements.
Manual arrival holds schedule a named `Arrival review: <body>` KAC alarm at the
anchored midcourse checkpoint, or request immediate review if it is overdue.
The log prints its UT, remaining seconds and `automaticResume=False`.
This is an operator-review alarm: it does **not** restart refinement or approve
a rejected correction. If timing or KAC is unavailable, the log says so.
Explicit manual holds return to the prompt; boot does not start its
indefinite fallback solar hold afterward. No installed boot replacement is
needed. `RUNPATH("0:/cmd/arrival.ks", "status").` reports the encounter and
budget; the existing `plan`, `review`, `accept` and `replan` actions remain
explicit operator choices.

SHAPE separately has a 10 m/s per-burn / 20 m/s total cap and a 650 m/s Mun
or 200 m/s Minmus reserve. These are conservative capture/landing fuel
floors, not proof that landing or return is affordable. Budgets reserve the
planned burn cost before ignition and survive reboots; an interrupted burn
does not refund its allowance automatically. Genuine lost-encounter recovery
retains its separate existing cap; it is not treated as an optional trim.

For the reported 899 m/s Mun flight with a retained 150 m/s node, a connected
reboot into updated BPLANE rejects the correction before ignition (or clears
it and advances if the original encounter already meets the corridor).
`STATS bplane baseline`, `budget`, `comparison`, `plan`, and `decision=hold`
records explain the unburned encounter, candidate geometry and acceptance
decision. `python3 -B scripts/check_arrival_budget.py` exercises the budget,
resume, logging and capture-estimate predicates; flight validation is still
required.

A converged correction at or below the shared 0.3 m/s execution floor is removed.
If the unburned encounter is safe, within its permitted Pe/plane corridor and
has capture/reserve fuel, mission execution continues through the normal SOI
coast; a consumed retry checkpoint cannot block this no-burn handoff. The SOI
alarm is retained/refreshed. `BPLANE_MINIMUM_PE_TOL` optionally sets a coarser
Pe corridor for this case. `BPLANE_MINIMUM_ANG_TOL` sets the corresponding
plane tolerance in degrees. Both default to the normal solver tolerances.
On the Espoir Ike surveyor’s transfer from Duna, the solver still aims
within 0.2° of polar. A skipped trim can proceed to capture within the
mapping tolerance of 0.5° and a live Pe of 68–72 km. With a link, reboot
an older surveyor held in `REFINE_BPLANE` to recheck the encounter.
For Espoir polar Duna landers and surveyors, a skipped trim requires a
live Pe of 68–80 km. Landers allow up to 2° of plane error at handoff
and surveyors allow 1°. A lander arriving above 70 km circularizes at its
actual Pe, then SHAPE lowers both apsides and finishes the polar turn.
Surveyors can lower Pe from their 90 km apoapsis. Both keep the 0.5°
final plane tolerance. Atmospheric passes still require explicit approval.
RO9 Kolniya
and Tundra profiles allow1500m and use matching7.8–10.8km capture limits.
Their required1deg arrival-plane limit and final100m/0.1deg SHAPE objective
remain. Unsafe/out-of-corridor encounters still hold for review.

For the fuel-limited RO8 already approaching the Mun, `munrecover` retains
its **polar survey and targeted landing** objectives. With an archive link
and the updated archive synced, run at the craft console:

```kerboscript
RUNPATH("0:/cmd/munrecover.ks").
REBOOT.
```

This replaces old nodes and runtime overrides, clears stale coast timing,
and resumes at BPLANE (CAPTURE if already inside the Mun SOI). It does not
repeat XING or reset the accumulated arrival-correction fuel ledger. Rerun
this command if an earlier recovery version left a Pe-only/equatorial node.

The recovery targets **15 km Pe / 100 km Ap, 90° inclination**, with LAN free
for the planner to choose. `BPLANE_REQUIRE_PLANE=1` forbids Pe-only fallback
or a safe-encounter handoff outside the requested plane. Before ignition,
the actual node patch must satisfy both Pe and inclination tolerances
against the nominal targets, or the targets explicitly accepted below.
Initial corrections are capped at 150 m/s, midpoint corrections at 10 m/s,
and the cumulative allowance is 160 m/s. A plane change can cost more than
the previous 50 m/s Pe-only ceiling; the planner must still leave predicted
capture cost plus 50 m/s, and CAPTURE rechecks its actual node cost. These
are capture margins, **not a guarantee of landing or return fuel**.

With `BPLANE_REVIEW_UNCONVERGED=1`, a partial solution is retained for
operator review when it has a real encounter, Pe at least 10 km, and passes
the correction/capture fuel checks. No burn occurs and no budget is charged
while presenting it. The console logs actual Pe, inclination, latitude reach,
node ETA, and capture estimates for 50, 100 and 500 km apoapsis. A 27 km Pe
and 7.81° error from polar still reaches both survey latitudes; it need not
be discarded just because it missed the nominal 15 km / 90° request.

After syncing the update, reboot the held BPLANE craft while connected to
load it and replan. At the retained-candidate prompt, inspect the map, then:

```kerboscript
RUNPATH("0:/cmd/arrival.ks", "accept", 100).
```

The command loads its own core, saved mission's band libraries, craft script,
and resume support, then reapplies the mission and runtime overrides. It can
run from a fresh console without relying on functions left by boot; this
setup preserves the retained node and review record. After syncing a command
fix, rerun `arrival.ks` directly rather than resetting the mission. Loading
takes time, so acceptance still checks the node's remaining ETA afterward.

This **accepts and resumes execution** with a 100 km capture Ap. Use `50`
for a 50 km Ap, or `500` for a higher, cheaper initial capture; omitting the
number keeps the configured Ap. At a fixed Pe, a lower capture Ap requires
more braking. The command rechecks fuel for the selected Ap before changing
any targets. Capture estimates are impulsive and do not guarantee the
low-thrust burn or landing budget.

Acceptance saves the node's actual Pe and inclination as the capture and
SHAPE targets, plus matching capture Pe limits. They survive reboots without
waiving future correction budgets; the landing coordinates and temperature
survey remain unchanged. Other runtime overrides are retained. Do not rerun
`munrecover` after accepting unless you intend to discard these overrides.
Acceptance requires the exact reviewed node, mission, body and phase; an
expired/changed node cannot inherit approval. Reboots hold a pending review
rather than automatically executing it. **Game time continues during review.**
To discard it and generate a fresh candidate at a future burn time:

```kerboscript
RUNPATH("0:/cmd/arrival.ks", "replan").
```

For `pe-recovery-outside-corridor`, inspect with `arrival.ks` action `status`.
Pe-only corrections now solve toward the middle of the arrival corridor
(500 m planning tolerance for the usual 2 km acceptance tolerance), and use
a smaller executor cutoff for admitted burns. Both solver modes share the
same admission check: a correction of **0.3 m/s or less is discarded**, rather
than scheduled. Saved nodes and execution admission use that same predicate.
The old Pe-only return bypassed this check and could schedule a 0.1 m/s node.

For airless Pe-only arrivals, early `BPLANE` leaves fine targeting to the
following `COAST_1HALF` / `REFINE_BPLANE` pair when the actual unburned encounter
is safe: Pe at least 10 km, within the coarse `BPLANE_EARLY_PE_TOL` (default
10 km) of the requested Pe, enough time before SOI entry, and fuel for capture,
its reserve and a later correction. This avoids steering and burning merely
to perfect an early Minmus Pe. There is no distance-based 0.5 m/s rule.
Set `BPLANE_EARLY_PE_TOL=0` to disable this deferral. Missing/unsafe encounters,
plane requirements, absent refinement phases and insufficient time/fuel keep
the ordinary solve/hold path. Midcourse still uses the original fine corridor;
discarding a tiny node never declares an out-of-corridor arrival successful.

A failed correction holds with its node retained, rather than deleting it
and blindly retrying. Explicit
`arrival.ks` action `replan` can discard an interrupted BPLANE/REFINE_BPLANE
correction and clear its interruption state before planning from the actual
flown orbit, including recovery from older saves whose node was already
deleted. It preserves correction spending and all fuel/capture limits.
This action does not apply to an interrupted XING departure. `status` does
not execute a burn; `replan` resumes automatic planning and execution.

For a real encounter held with `pe-recovery-not-converged-within-budget`,
`status` now prints the effective correction cap as well as the raw encounter
and capture estimate. Economy profiles normally allow only 20 m/s per arrival
correction and 30 m/s cumulatively, independent of fuel remaining onboard.
The Pe-only solver now measures all three node axes, projects trial corrections
inside the total dV limit, restores the best candidate after rejected trials,
and accepts the configured Pe corridor if the tighter internal aim is
unreachable. It does not force an equatorial or polar plane.

To explicitly allow up to **100 m/s of further corrections** and inspect the
result before burning, run with an archive connection after sync:

```kerboscript
RUNPATH("0:/cmd/arrival.ks", "budget", 100).
RUNPATH("0:/cmd/arrival.ks", "plan").
```

`budget` changes only correction allowances in the persisted override file;
the total cap becomes previously spent/reserved dV plus the requested amount.
It preserves the spent ledger, existing mission targets, plane requirements,
and capture/return reserves. For the Mun economy landing mission, correction
plus capture must still leave 1,500 m/s. The argument is an allowance, not an
estimate of the correction's actual cost.

`plan` removes stale pending nodes and previews from the flown trajectory,
without burning or advancing the mission. It refuses an interrupted burn or
ABORT state. A usable candidate is retained for review, including the capture
estimate at the configured apoapsis and fuel remaining after both burns.
Normal budget checks still reject an unaffordable correction/capture. Use
`arrival.ks` action `accept` to execute a reviewed candidate and resume; use
`plan` again if the node expires. A pending review also holds across reboot.
These commands do not diagnose whether an earlier transfer miss was throttle
overrun or finite-burn trajectory error; retain the `STATS burn cutoff` and
`STATS burn result/abort` lines for that distinction.

SHAPE verifies the accepted capture ellipse without requesting circularization;
its cleanup allowance is 10 m/s per burn, 20 m/s total, with a 50 m/s reserve.
SCIENCE_OPS runs the available experiments once, then holds for the contract
survey (`SCIENCE_OPS_HOLD=1`). The hold prints the `setphase` command for the
next phase in the active mission sequence, followed by `REBOOT.`. It does
not advance automatically. It does not fly temperature waypoints or check
contract completion. The saved temperature sites are **66.765° S, 0.528° E**
and **39.831° S, 17.824° E**, both **above 10 km ASL**; the console prints
these at the hold. Complete those readings and review remaining
fuel before advancing to the landing site (44.593° N, 24.926° W):

```kerboscript
RUNPATH("0:/cmd/setphase.ks", "LAND_DEORBIT").
REBOOT.
```

LAND_DEORBIT, LAND_ASSIST and SURFACE_RETURN_SETUP retain the original Mun
mission's site and return settings. A safe bound orbit is accepted on a
capture reboot, but SHAPE still checks inclination before survey/landing.
The optional SOI-entry-time and relative capture-cost limits are disabled
only in this recovery profile; geometry changes can change both, so recovery
checks the requested corridor and absolute capture affordability instead.
`STATS bplane comparison`, `plan`, `capture-budget`, `decision=hold`, and
`STATS capture budget` record the decisions. Offline checks:
`python3 -B scripts/check_mun_recovery.py` and
`python3 -B scripts/check_arrival_review.py`; actual convergence and flight
execution still require flight testing.

RO9's `minmus_polar_hops_return` runs a programmed four-site surface route
between two specified Minmus orbits. Select it from the fresh-mission picker.
All apsides below are metres ASL; angles are degrees.

| Leg | Ap | Pe | Inclination | LAN | Argument of Pe |
| --- | ---: | ---: | ---: | ---: | ---: |
| Initial polar orbit | 1,064,182 | 444,576 | 90 | 298.9 | 244.9 |
| After site D and ascent | 659,734 | 554,472 | 0 | Unspecified | 0.4 |
| Assisted Kerbin entry | — | 53,000 | Unspecified | Unspecified | Unspecified |

After SHAPE completes the polar objective, LAND_PREP lowers the orbit to
9.3 × 19.3 km while retaining the polar plane. Targeted deorbit lands at A;
the new `HOP_ROUTE_SETUP` phase arms B–D and saves the original return plan.
Hops use their own bounded launch burn followed by `LAND_ASSIST`; their
sequence does not include the original PRELAUNCH/LAUNCH/transfer phases.

| Site | Latitude | Longitude | Arrival |
| --- | ---: | ---: | --- |
| A | -1.080 | 1.365 | Initial landing |
| B | -1.190 | 1.596 | Hop 1 |
| C | -1.554 | 2.780 | Hop 2 |
| D | -3.029 | 2.189 | Hop 3 |

At **each of A–D**, `HOP_AUTO_REVIEW` requires settled surface contact,
sets brakes and a KAC alarm, attempts available experiments once, then waits
**600 seconds of game time at 1x** before continuing. The deadline and
experiment-attempt flag survive a reboot; rebooting does not restart the
ten-minute clock. No KAC uses the same resident clock wait. The craft keeps
its surface attitude rather than running an orbital solar rotation.
After the stop, a **30-second site menu** lists coordinates and distances.
Type a site number and ENTER to skip/revisit a site, H to hold at the prompt,
or R to start the configured return. ENTER or timeout keeps the next site
(after D, the configured return). The menu has its own KAC deadline and
cancels if surface/control safety changes.
Experiments already deployed, inoperable or unavailable can be skipped;
this is an experiment attempt, not a guarantee of four new science results.
Data is retained for return, with no automatic reset or transmission.

A–B is only about270 m, so this profile uses50 m hop prediction tolerance,
20 m terrain-refinement radius and100 m site admission. It holds if a
landing misses that site radius. Normal terrain/slope, actual attitude,
permitted landing-stage fuel and700 m/s return-reserve checks remain active.
After D's ten-minute stop, the original surface-ascent/SHAPE leg resumes
automatically. Once the specified high equatorial orbit is reached, it
holds in `SCIENCE_OPS` for contract review before departing. This review
does not deploy/reset/transmit experiments. The printed continuation is
`RUNPATH("0:/cmd/setphase.ks","RETURN_SETUP").` followed by `REBOOT.`.
The return targets Kerbin rather than KSC, enables fuel-assisted aerobraking
and preserves10 m/s for a possible periapsis repair.
Abort interrupts automatic departure; unsafe controls, motion, nodes, body,
terrain or fuel also hold for review. Clear the cause and reboot the saved
phase when ready. Keep the vessel active during its surface stops and hops.

This is an opt-in profile route: existing `cmd/hoproute.ks` routes still
stop at the prompt after each landing. Generic profile controls live in
`hop_route.ks`: `HOP_ROUTE_SITES` includes the initial landing followed by
hop sites, `HOP_SITE_DWELL_SECONDS` sets the stop, `HOP_SITE_RADIUS` sets
surface admission and `HOP_SITE_RUN_SCIENCE` enables experiment attempts.
`HOP_MENU_SECONDS` enables the bounded menu; its default 0 retains automatic
next-site selection without a menu for other profiles.
Hop launch, powered landing and surface science/menu run in separate bands,
with a reboot between them. `hop_control.ks` owns the ballistic burn; the
surface review band loads only the shared route helpers and science.
Boot caches the next band's files without executing them: review prepares
launch/return, launch prepares landing, and landing prepares surface review.
Cache copies leave4 KiB for state growth and logs and retain an existing
file if its replacement cannot fit. Caching is best effort; a missing file
can still require a link on the next boot. Ordinary missions do not load
the timed route.
Future science caching waits until verified touchdown; it does not add
archive work while the hop is falling.
The operator confirms the hop mission completed with improved approaches.
The new post-ascent review/selection command still needs native validation.

For a craft already on the surface, select a specified orbital leg directly:

```kerboscript
RUNPATH("0:/cmd/surfaceorbit.ks",659734,554472,0,0.4).
REBOOT.
```

Arguments are Ap, Pe (metres ASL), inclination, optional argument of periapsis,
and optional LAN (degrees; omitted angular targets use-1). This wrapped
command uses the live Mun/Minmus body and position, not a programmed hop site.
It requires settled touchdown, idle throttle/thrust, valid stage roles, no
node and Abort clear. It finishes any saved hop route, preserves the craft's
return hardware/entry policy and orbital-shaping budgets, and selects
`SURFACE_RETURN_SETUP` without igniting or rebooting. Reboot when ready.
The normal ascent reaches a safe parking orbit; SHAPE then establishes the
requested orbit. An eastward departure from nonzero latitude initially has
some inclination; SHAPE removes it rather than pretending the launch can be
equatorial immediately. A manual `SCIENCE_OPS` review holds the achieved orbit
before `RETURN_SETUP`; it prints the continuation command and preserves data.
Shared maneuver waits retain their KAC alarms and clock fallback. The return
provider stays cached through the orbital review. Other missions retain their
existing sequence unless they opt into `SURFACE_RETURN_REVIEW`.
For a shaped surface return, the generated parking altitude leaves1km
above the configured SHAPE periapsis floor (11km with a10km floor). Ordinary
economy returns without a shaped orbit retain their10km parking target.
If an older ascent already parked slightly below that floor, SHAPE first
tries raising the requested apoapsis from the current, higher apsis; that
burn point becomes the new periapsis. A small standalone periapsis repair
remains available when needed. The repair node itself must clear the
unchanged floor, have room for executor residuals, and pass the ordinary
fuel/minimum-dV/attitude gates. Without that headroom it holds. It never
temporarily waives the floor to raise apoapsis or change the plane.

To skip Beta after completing its temperature scan from Alpha, update the
archive, then run `RUNPATH("0:/cmd/hopnext.ks",3).` and `REBOOT.` when ready.
The command selects Gamma (-1.554,2.780) without igniting or marking it landed.
It uses the saved route, so editing profile coordinates alone does not change
an active route. If the surface checkpoint was lost, this profile can rebuild
it only at its first site, with the normal body, staging, terrain and fuel
checks. A landed route with a missing or stale departure phase recovers to
route setup/review instead of replaying the original departure. A failed
state-file replacement retains the previous file and shuts down with throttle
off. If this processor is already full, run `cmd/hopnext.ks` while linked
and safely landed **before rebooting**: it frees four replaceable descent
controller files before loading the recovery code. Mission state and route
overrides are retained. The startup recovery fix also requires updating the
installed bootstrap. While linked and landed, run these in order after pulling:

```kerboscript
RUNPATH("0:/cmd/hopnext.ks",3).
RUNPATH("0:/cmd/updateboot.ks").
REBOOT.
```

The bootstrap keeps an old library if its replacement cannot fit, uses current
archive code while linked to recover space, and stops explicitly if a required
bootstrap library or its exports are unavailable. It does not reset mission
state or fabricate an empty library registry.

RO9's `minmus_kolniya_flats_return` is a separate mission with these targets
(apsides in metres above Minmus sea level):

| Leg | Ap | Pe | Inclination | LAN | Argument of Pe |
| --- | ---: | ---: | ---: | ---: | ---: |
| First Minmus orbit | 397,272 | 9,300 | 63.4° | 79.2° | 90° |
| After Flats landing and ascent | 659,734 | 554,472 | 0° | Unspecified | 0.4° |
| Kerbin return | — | 52,000 | Unspecified | Unspecified | Unspecified |

Capture aims at 9.3 km Pe and 63.4° inclination. This profile accepts an
arrival within 1 km of that Pe and 1° of that inclination; SHAPE still
requires the final plane within 0.1° and finishes the requested LAN,
apsides and argument. This avoids chasing sub-0.3 m/s arrival corrections
for precision that belongs to SHAPE. The first orbit uses 100 m apsis
tolerances, a 0.002 m/s SHAPE burn minimum and a 0.001 m/s executor
residual: the contract can require a real 0.02 m/s correction at periapsis.
The first orbit uses an explicit 9 km SHAPE safety floor (above this profile's
8.3 km capture minimum), allowing the requested 9.3 km Pe; the high orbit
uses the default 10 km floor and its existing 500 m apsis tolerance. The fine
burn minimum and residual survive the generated surface-ascent profile.
Capture bounds and fuel reserves remain enforced.
SCIENCE_OPS holds for your review; it
does not automatically deorbit. Select a navigation waypoint inside a
Minmus Flats biome, preferably near the equator to reduce ascent plane cost,
then run the commands also printed by the hold:

```kerboscript
RUNPATH("0:/cmd/setphase.ks", "LAND_PREP").
REBOOT.
```

The generic `LAND_PREP` phase first changes the special orbit into a low
landing parking orbit. This profile keeps the 9.3 km periapsis and 63.4°
plane and lowers apoapsis to about 19.3 km; an ideal two-body calculation
requires about 45.5 m/s. That breaks the nearly repeating Kolniya ground
track. The deorbit survey can consider 48 low-orbit passes, while retaining
the 4096 geometry-sample and 64 native-prediction limits. A long selected wait
uses the existing KAC/solar maneuver approach. These are planning bounds,
not a guarantee of reaching every site or meeting the final landing error.

The advance command needs an archive link. Missing waypoint selection holds
in orbit; the profile never substitutes an automatic economy landing site.
SCANsat is optional, while terrain, braking and staging checks stay active.
Surface return first establishes a 10 km orbit, then SHAPE builds the high
equatorial ellipse before automatically starting Kerbin return. At zero
inclination LAN is undefined, so the second orbit requests no LAN.
This new route needs native flight testing and has additional shaping costs
compared with the economy mission. Budget/reserve limits hold if unaffordable.

`SURFACE_RETURN_ORBIT` optionally supplies the generated ascent profile's
`SHAPE_*` targets, tolerances and dV limits. Its `SURFACE_RETURN_SEQUENCE`
must include SHAPE; existing missions default to an empty orbit specification.
The return provider remains cached through prelaunch, ascent and shaping.

### Minmus Tundra, temperature surveys and landing

Select RO9 profile `minmus_tundra_survey_return` for this sequence:

1. Capture and finish Ap **397,272 m**, Pe **9,300 m**, inclination
   **116.6°**, LAN **337°**, argument of Pe **270°**. The existing strict
   orbital tolerances and fuel safeguards apply. The first science hold
   preserves empty thermometers. Verify the orbital contract, then use its
   printed `setphase.ks`, `LAND_PREP` and `REBOOT` commands.
2. `LAND_PREP` lowers Ap to approximately 19.3 km while keeping the 9.3 km
   Pe and retrograde plane. `ORBITAL_SURVEY` predicts overhead passes and
   takes temperature readings near the following sites, in the order its
   pass forecasts allow. Surveys precede landing to avoid another ascent
   into a plane reaching the northern sites.

   | Site | Latitude | Longitude | Minimum altitude ASL |
   | --- | ---: | ---: | ---: |
   | 1 | 52.648° | 2.235° | 6,600 m |
   | 2 | 34.308° | -12.419° | 6,600 m |
   | 3 | 52.176° | 18.898° | 6,600 m |
   | 4 | 35.436° | -18.744° | 6,600 m |
   | 5 | 52.128° | 82.575° | 6,600 m |

   The supplied 3,200–6,600 m values are **minimum thresholds**; flying
   above 6,600 m covers all of them without lowering the safety floor.
3. `SCIENCE_OPS_LOW` holds for you to verify the five contract ticks and
   stored data. A recorded deployment is not proof of contract completion.
   To release the fixed landing, run the printed commands:

   ```kerboscript
   RUNPATH("0:/cmd/setphase.ks", "LAND_DEORBIT").
   REBOOT.
   ```

4. Land at **-29.189°, 17.465°**, retaining terrain/footprint and stage
   checks. The locked site takes precedence over navigation waypoints;
   neither darkness nor lack of direct Kerbin view substitutes a new site.
   Surface return launches eastward into a low orbit near 29.189°
   inclination, then departs for a **52 km Kerbin entry** with the readings.

The prelaunch thermometer/storage check was removed at operator request.
The survey only collects into containers retained with the CPU; it never
dumps or transmits data, and resets a rerunnable thermometer only after its
data has been removed. If storage rejects a reading, it uses another empty
thermometer or holds for review with the reading intact. Selecting
`SCIENCE_OPS_RUN_ALL=0` reserves these sensors at the two review holds;
other profiles keep the existing run-all behavior.

No contract radius was supplied. `ORBITAL_SURVEY_RADIUS=1000` m is an explicit,
configurable overhead proximity criterion, **not an inferred contract
radius**. Forecasts scan at most 48 orbits and refine each remaining site's
closest sampled pass. They preserve the orbit and do not claim an optimal
tour or make plane changes. Missing passes retry in a running KAC/solar
coast; KAC is created before solar aiming, and an unavailable KAC leaves a
live clock wait at 1x. Live position/altitude checks gate every observation.
Copied persistent progress survives reboot. Abort, a new node, a changed
body, unsafe orbit or unavailable measurement holds the phase for review.

This profile and survey controller have source/conic regression checks;
native compilation, storage behavior, waypoint/contract acceptance and the
complete flight still need testing. Update from the archive with a link.

### Preparing a landing orbit

While coasting at zero throttle, compare the current orbit with the same
preparation goals used by `LAND_PREP`:

```kerboscript
RUNPATH("0:/cmd/landingroute.ks").
```

The command prints and verifies a report directly in
`0:/logs/archive/_diagnostics/`. It creates no maneuver or mission override.
LAND_PREP also records the comparison before planning its first correction.
The small shared `landing_route` library owns the preparation defaults and
target calculation, so the report and flight phase use the same goals.

The report compares two ordinary apsis-transfer orders, ideal deorbit and
ground-relative stopping costs, orbit periods and target-latitude crossing
heights. The resolved landing target supplies terrain elevation; without a
resolved target, it reports an equatorial zero-ASL reference. The Kolniya
9.3 × 397.272 km example needs about45.46m/s to reach9.3 × 19.3km. At an
equatorial zero-ASL reference, ideal total costs are about226.03m/s direct
versus230.14m/s including preparation; equatorial crossings fall from60.36km
to13.96km and period changes20200s to3028s.

These are reference costs, not a proved optimum or powered landing forecast.
The optional gravity allowance is a sensitivity calculation using the weaker
measured landing acceleration and constant surface gravity; it is unavailable
when that acceleration cannot exceed gravity. Preparation reserve margin
uses the existing **post-preparation** reserve. The separate after-landing
remainders are total stock vacuum dV references, not stage-qualified landing
fuel or a new return reserve. Plane changes and atmospheric landings are
outside this model; target longitude, terrain clearance and the staged
powered footprint still require the native deorbit checks. Existing
preparation policy, mission/survey sequence, burn budgets and safeguards stay
in charge of execution.

Insert `LAND_PREP` between an orbital objective/review and `LAND_DEORBIT` in
any mission sequence. It uses the shared orbit-shaping planners and maneuver
executor in its own library band. It can run before a landing waypoint is
chosen. Contract `SHAPE_*` goals and their strict tolerances remain available
for the original orbital objective; preparation has its own targets, budget
ledger and tolerances.

Defaults choose periapsis near the body safety floor and apoapsis 10 km
higher. An already-safe low periapsis is preserved. Inclination and LAN are
retained, so an inclined survey orbit keeps its latitude coverage. An
equatorial orbit still reaches mainly equatorial sites; request
`LAND_PREP_INC=90` when broad polar coverage warrants the plane-change cost.
Plane corrections use the actual plane intersections, choosing the slower
one, through the existing calibrated planner. Target-specific descent still
requires the ordinary reachability, terrain, light, powered-lead and fuel
checks in `LAND_DEORBIT`.

| Setting | Default | Purpose |
|---|---:|---|
| `LAND_PREP_AP`, `LAND_PREP_PE` | -1 | Automatic low apsides; nonnegative values request explicit altitudes in metres |
| `LAND_PREP_INC`, `LAND_PREP_LAN` | -1 | Preserve the current plane; set explicitly for different coverage |
| `LAND_PREP_MIN_PE` | 10,000 m | Body-specific safety floor; atmosphere+10 km remains a hard minimum |
| `LAND_PREP_ALT_TOL`, `LAND_PREP_ANG_TOL` | 1,000 m / 0.5° | Baseline altitude / plane tolerance; altitude also uses the bounded operational impulse allowance |
| `LAND_PREP_MIN_BURN_DV` | 0.1 m/s | Smallest preparation correction |
| `LAND_PREP_DV_CAP`, `LAND_PREP_TOTAL_DV_CAP` | 150 / 300 m/s | Per-burn and cumulative preparation allowances |
| `LAND_PREP_RESERVE_DV` | 900 m/s | Minimum vacuum dV retained after preparation burns |

Preparation always uses the operational accuracy policy described under
SHAPE. Its setup diagnostic prints both the configured baseline and resolved
altitude tolerance, current acceleration and minimum burn. A strong engine
can therefore accept a useful parking orbit without requiring sub-minimum
trims. For a15km target, extra altitude tolerance is bounded to1.5km; this
cannot waive the independent10km minimum Pe or the final deorbit checks.

The floor needs to suit the body's terrain. The reserve is a planning
allowance, not proof that landing, ascent and return are affordable.
Preparation reserves current-stage fuel and protects the tagged return stage.
It verifies physical cutoff, remeasures the achieved orbit, and advances only
when the parking goal is met. An unflown owned node survives a reboot without
a second budget charge. Interrupted burns hold; after inspecting the orbit,
`RUNPATH("0:/cmd/shaperetry.ks").` permits replanning while retaining the ledger.

When the next band's libraries are cached, preparation can continue offline.
Otherwise it stays running in the safe orbit, installing a KAC link-check
alarm before solar hold and polling by clock when KAC is unavailable. It
does not end the mission just because the radio link is down. New code needs
a connected boot; the installed bootstrap does not need replacement.
`STATS land-prep setup/budget/execution/result/wait` records decisions through
the normal archive pipeline. Source regressions and independent ground-track
geometry support this implementation; native preparation and touchdown remain
flight checks.

`RO8/mun_landing_return` and `RO8/minmus_landing_return` continue from
`LAND_ASSIST` into `SURFACE_RETURN_SETUP`. Touchdown starts a new local
`PRELAUNCH → LAUNCH → PARK → RETURN_SETUP` leg, using a 10 km polar parking
orbit. PRELAUNCH's usual 30-second auto-arm applies: press **H** there to
hold for surface science before leaving.

The generated Kerbin leg is
`ESCAPE → COAST → MCC → RETURN_TRIM → AEROBRAKE → DESCENT → DONE`.
It targets a **53 km initial periapsis** for the unshielded craft, with a
52–54 km corridor for MCC and optional KSC corrections. `RETURN_PE_TOLERANCE`
opts into this corridor; return setup preserves it across both generated
profiles, together with the chute and decoupler settings. KSC trim has a
20 m/s per-burn cap. The return MCC does not request an equatorial plane change.
The escape planner finishes its fuel-weighted search with bounded native
periapsis refinement. That prevents a cheaper but inaccurate node from
winning the search and then failing the separate 1 km departure gate.
That first refinement keeps improving trials only and limits prograde
changes to 10 m/s total. If it cannot reach the corridor, a bounded fallback
searches burn time, prograde and signed normal thrust together, using native
parent-body patches and the available vessel dV. This handles departure
planes that cannot reach Kerbin entry through prograde adjustment alone.
`STATS return-escape joint` reports trials, Pe error and burn components.
The final entry/fuel checks remain mandatory. Automatic rejection removes
the planner's unflown node and holds ESCAPE. Existing operator nodes are
preserved; explicit return previews retain their inspection policy.
MCC subsequently checks the flown orbit and acquires the entry corridor.

Aerobraking can take multiple passes. Propulsion stays attached through
AEROBRAKE; DESCENT starts only after capture and slowing below 600 m/s.
Drag may naturally lower periapsis during later passes: the corridor limits
planned entry corrections, not atmospheric evolution. KSC recovery is best
effort because intermediate passes change arrival timing; 53 km is an initial
flight-test target, not a guarantee against overheating. These profiles do
not schedule heat-shield jettison.

For a craft already in flight, sync the updated profile and libraries on a
connected reboot before relying on this return sequence. An offline reboot
uses the existing local copies. The generated-profile regression check is
`python3 scripts/check_surface_return.py`; kOS execution and thermal behavior
still require in-game validation.

The additional **RO9 science satellite** profiles are prepared for new craft;
creating these files does not select a mission or launch anything:

| Profile ID | Destination orbit |
|---|---|
| `kerbin_geostationary_satellite` | Kerbin, Ap/Pe2,863,334m, inclination0deg; no longitude slot specified |
| `kerbin_sunsync_satellite` | Kerbin, circular700km, retrograde99deg; inside the requested500-900km/96-102deg window |
| `kerbin_semisynchronous_satellite` | Kerbin, circular1,581,668m,55deg; about2h59m34s, eccentricity near zero |
| `minmus_elliptical_satellite` | Minmus, Ap1,041,045m / Pe465,764m, inclination21.6deg, LAN255.5deg, AoP157.3deg |

They launch into the useful plane, shape the destination orbit, run/transmit
available science, then hold for operator review in `SCIENCE_OPS`. The
three Kerbin missions use no interbody transfer and park at85km, leaving
room above SHAPE's80km atmospheric safety floor. The retrograde profile
targets the supplied orbit window; it does not implement Sun-tracking
station keeping. The medium-orbit altitude assumes stock Kerbin's radius
and gravitational parameter; its accepted apsis errors remain well inside
the requested2h52m23s..3h06m45s period and eccentricity<0.02 windows.
Science hardware, antenna reach and total fuel still depend on the new craft.

`RO9/mun_target_science_return` instead lands at **-10.590,99.490**, collects
surface science, then launches west to complete a retrograde equatorial
Mun orbit: **Ap1,737,680m, Pe1,543,150m, inclination180deg, AoP34.3deg**.
LAN is unconstrained. Ascent first parks at11km, then SHAPE raises the
orbit and finishes its plane/apsidal alignment. At the landing latitude,
westward ascent reaches about169.41deg; the remaining10.59deg correction
is planned in orbit after raising Ap. The shaping allowance is300m/s per
burn/500m/s total with300m/s reserved,100m apsis and0.1/0.2deg plane/AoP
tolerances. These limits do not guarantee fuel sufficiency for a given craft.
After shaping, `SCIENCE_OPS` holds at the prompt without running experiments
or automatically transmitting saved science. Check the contract, then run
`RUNPATH("0:/cmd/setphase.ks","RETURN_SETUP").` and `REBOOT.` to return to
Kerbin with 52 km entry Pe and RO9 aerobrake assistance.
The initial arrival still captures directly into a15km/15deg Mun
orbit, sufficient for the target latitude, without the older polar-survey
detour. It keeps the target fixed, limits local terrain refinement to20m,
and retains slope/attitude/staging/fuel safeguards. This specified site can
be dark or beyond direct Kerbin view: the profile explicitly uses autonomous
landing (`LANDING_RADIO_MODE="OFFLINE"`), not a claim of relay coverage.
There are no hops, additional orbital surveys, or paid KSC-targeting detours.
The profile is prepared only; review the eventual craft's lander/return
staging and fuel before selecting it.

The separate **RO8 economy landing/return** profiles allow flexible landing
sites instead of the polar contracts:

| Profile ID | Name in the mission picker | Post-capture reserve floor |
|---|---|---|
| `mun_economy_return` | RO8 Mun Economy Landing and Return | 1,500 m/s |
| `minmus_economy_return` | RO8 Minmus Economy Landing and Return | 550 m/s |

Select one for a **fresh launch**. They wait for the target moon's orbital
plane at Kerbin launch, accept the natural arrival inclination/direction,
and correct only arrival periapsis. They do **not** force a polar or exactly
equatorial moon orbit. Capture aims directly at a near-circular 15 km orbit;
there is no separate SHAPE circularization/plane-change phase. Removing the
second capture burn reduces operations, not the ideal impulse needed for
the same final orbit. The principal savings come from dropping plane and
fixed-site requirements.

Orbital science runs once, followed by automatic ground-track site selection
and nearby terrain refinement. RO8 and RO9 Mun/Minmus economy profiles require
**Kerbin at least 15 degrees above the geometric horizon**, preferring 30 degrees
or more to leave room for burn/landing dispersions. Any sunlit hour is eligible,
with the **Sun at least 5 degrees up**. Morning's 15-degree Sun remains a soft
preference; a later-day site wins when it has substantially better Kerbin view.
At similar radio margins, the score favors rising light that will improve over
setting light. This is geometric screening, not a guarantee of a live link.
The picker searches four orbits along the existing ground track. If no site
meets both requirements, automatic selection stays in a running solar hold
in the parking orbit. A coarse forecast samples up to two moon orbital
periods (or at least eight vessel orbits/one surface rotation) to estimate
a later opportunity. It sets a named `Landing light retry` KAC alarm before
solar setup, prints the retry ETA/UT, then automatically runs a fresh nearby
site search when due. The forecast never approves a landing site or burn.
If it finds no future window, spaced rechecks continue; the displayed time
is a retry estimate, not a guaranteed landing time. Without KAC, the running
clock loop still resumes. Existing solar, battery and configured auto-warp
checks remain active. Wake intent survives reboot and is invalidated by a
changed mission, body, orbit plane/period or light policy. Successful
`landlight apply` clears it; previews remain immediate and do not start a wait.
Only an uncommitted, bound airless parking orbit can enter this wait;
retained nodes, begun burns and invalid geometry/config still need review.
The light/radio limits remain in force throughout planning.
If LAND_DEORBIT exits before any search, check `PRINT ABORT.` at the prompt.
The Abort action group can remain on across a CPU reboot. Clear it deliberately
with `SET ABORT TO FALSE.` and `REBOOT.` when ready to resume. Abort-on-entry
now prints an explicit pause instead of claiming no light/Kerbin site exists.
`STATS landing-light selector revision=2` identifies the new selector, and
`wait-rejected` records the exact orbit/node/impact gate if a wait is refused.

Each fresh economy plan in a bound parking
orbit refreshes any old locked site from the current ground track before
terrain refinement. The selected pass time travels with the site: the burn
search first tries the approaching half-orbit for that pass. Searching an
earlier pass at the same coordinates can otherwise create a large lateral
miss as Minmus rotates. Retained/interrupted burns keep their resume checks;
`LANDING_AUTO_TARGET=0` preserves an intentionally fixed site. Contract waypoints are ignored
(`LANDING_USE_WAYPOINTS=0`); these profiles do not perform the polar temperature
survey or land at the old contract coordinates. The existing targeted-deorbit
path still needs Trajectories, with SCANsat refinement when available.
The deorbit solver adjusts burn timing and retrograde dV together, then uses
up to 10 m/s normal correction if needed. Economy targets prefer lateral
miss below 250 m and reject above 500 m. Trial-node evaluations stop at 64;
geometry must pass before light/radio checks run. `STATS deorbit step` logs
retained improvements, and `STATS deorbit search` reports the evaluation count.
It also reports windows/candidates tried and whether the trial budget stopped
the search; a hold does not claim that all four orbits were exhausted.
Unflown retained nodes are rechecked against the current limits; rejection
preserves the node. Legacy profiles retain the 10–20 km downfield ballistic
lead; RO9's fixed-site profile derives its lead from the powered-range model.

**Compare other landing opportunities.** Keep the single unflown node
attached in near-circular parking orbit (eccentricity ≤ 0.03). At the
manual prompt, with Abort and throttle off, run
`RUNPATH("0:/cmd/deorbitcompare.ks").` The command requires a locked
powered landing, terrain checks, a stable archive link and Trajectories
2.2+ reporting impact. It leaves the node, KAC alarms, target, mission
and controls alone. Allow several minutes at 1×. Check time remaining
afterward and run `REBOOT.` to resume the existing plan.

The report at `0:/logs/archive/_diagnostics/deorbitcompare_<vessel>_<UT>.log`
labels the existing maneuver `attached`. Only this row uses the live
Trajectories time and native post-burn orbit. The comparison propagates
the unburned orbit independently across the configured search span
(up to 64 orbits). It estimates one turn and deorbit a quarter orbit
before each distinct pass. After checking lighting, radio and maneuver
limits, it forecasts up to three alternatives, selecting by lowest burn
cost, earliest time and highest Kerbin elevation. Other candidates show
`screen-only` or a rejection reason. The comparison cannot certify a
global optimum or authorize any burn.

The numbered list ranks passing forecasts by total Δv through braking.
`handoffMissM` measures the distance from the site at approach entry.
Final approach and touchdown are outside the model. Compare `retainedDv`
separately when a stage will be discarded. The report includes the
ballistic descent angle in degrees, sampled coast and powered clearance
in metres, and the waiting time in 3,600-second hours. From estimated
ballistic arrival, `sunMin`, `directMin` and `aboveFloorMin` sample
sunlight, direct Kerbin visibility and the configured Kerbin margin
every two minutes for up to an hour. Local ridge shadows, antenna
strength and relays can change actual coverage.

For an accepted node that looks wrong, stop automation and keep that node
attached, then run `RUNPATH("0:/cmd/deorbitcheck.ks").` before clearing or
replanning it. The command writes directly to
`0:/logs/archive/_diagnostics/deorbitcheck_<vessel>_<UT>.log` and verifies the
completion record before printing success. It requires an archive link;
losing that link marks the snapshot incomplete and requests a retry. There
is no local fallback or reboot-sweep dependency, so no boot-module update is
needed. Surviving reports from the old `0:/logs/` and `1:/run/` locations are
copied into the same archive directory with a `recovered_` prefix, preserving
originals and existing archive copies. It captures the saved target,
active policy, orbit/state vectors, current/next-stage acceleration, stage dV,
engine Isp/separation slots, node components, repeated Trajectories
samples, native position at impact time and an independent rotation transform.
It leaves the node, mission phase and flight controls alone. Return the log
for inspection; a diagnostic snapshot is not a new landing plan.
The light picker and final unflown-node checks screen a wider region for
flexible economy landings: `LANDING_LIGHT_SITE_RADIUS` defaults to 21 km.
Sunlight and, when required, direct Kerbin view need enough margin across
that radius, including finite-distance parallax, at each sampled arrival
time. Rankings also reserve that margin before comparing preferred light
and radio elevations. Set the radius to `0` to use the point policy.
This is conservative planning around a shifting powered footprint, not an
exact touchdown prediction or a guarantee against terrain shadows/eclipses
throughout the region. Final local terrain and light checks remain active.
Precision targets and interrupted/suborbital recovery retain their original
point policy. A retained unflown node can now hold with `sun-site-margin` or
`kerbin-site-margin`; keep it for inspection or reselect with
`RUNPATH("0:/cmd/landlight.ks", "apply", "SUNLIT", 1).` before replanning.
The pause after `Economy planning region radius=...` is the light/radio
ground-track search: about 512 samples across four orbits by default, with
body predictions, eclipse checks and time-window checks. It logs its start,
progress every 64 samples and completion, including elapsed game seconds,
eligible sites and window-check counts. It temporarily uses the existing
landing CPU budget (capped at 2000 instructions/update), then restores it;
ABORT cancels selection, and the existing boot preamble recovers an interrupted
CPU setting. This needs the updated library, with no boot-module replacement.
`python3 scripts/replay_deorbit.py <snapshot>` independently replays bound,
same-body prograde/retrograde-only nodes from these records. It reports the
rotating target's closest pass, height and speed; it excludes powered flight,
finite burns, staging and terrain clearance along the path. A small geometric
miss is not a powered landing or disposal guarantee.
Surface ascent flies east to a 10 km parking orbit, accepting the minimum
inclination reachable from the actual landing latitude.

For a low-fuel landed save, `cmd/directreturn` previews ascent and escape
together, without a parking-orbit or KSC constraint. It reads current-stage
vacuum dV and enabled engines' limited thrust/Isp, searches headings and
finite-burn pitch profiles, and propagates the resulting coast to the moon's
SOI and a Kerbin periapsis. The default target is 53 km, accepted within 1 km,
with 20 m/s left over. `RUNPATH("0:/cmd/directreturn.ks", "status").` prints
the measured input snapshot without searching. Custom planning arguments are
`"plan", targetPeMeters, reserveDv`. Planning can take several minutes on the
flight CPU.

This is a numerical feasibility preview, not an installed direct-ascent
autopilot. It leaves the saved mission, controls and existing nodes alone;
the normal surface-return sequence still circularizes. Candidates use one
constant-thrust propulsion stage and the stock moons' circular parent orbits.
They are rechecked with finer integration and fresh live geometry, but terrain
mesh, attitude response, engine transitions and native KSP escape patches
remain unvalidated. No candidate found means this bounded search failed,
not that all possible departures are impossible. In particular, the RO9
Mun landing's 830.5 m/s cannot be assumed sufficient simply by removing the
circularization phase. Keep that save landed until a complete route is verified.

For a **targeted landing** whose retained unflown deorbit node fails the current
powered-lead check after a code update, keep the configured site and replan:

```kerboscript
RUNPATH("0:/cmd/deorbitretry.ks").
REBOOT.
```

This command removes only the next unflown node and its vessel's `Deorbit burn`
alarm. It preserves the saved phase, mission/return sequence, target and all
overrides. Other nodes and unrelated alarms remain for review. It requires
stable Mun/Minmus orbit, no recorded deorbit/interrupted ignition, Abort clear
and physical/raw/pilot throttle off, rechecked after warp settles. It neither
ignites nor reboots. The new solver and pre-burn validation retain all powered
lead, terrain, fuel, cross-track and light/radio limits. A node accepted by an
older model is not automatically accepted by the updated one.

`landlight apply` selects a new site; use it only when changing the landing
location is intended, not merely to repair a node for a configured target.
To change only the current flight's policy while keeping a surveyed target,
use the policy action from idle, unflown `LAND_DEORBIT`:

```ks
RUNPATH("0:/cmd/landlight.ks","policy","ANY",1).
REBOOT.
```

This permits darkness but retains direct Kerbin visibility and its configured
elevation margin. Target, node, phase, mission and return/fuel/staging settings
are preserved; later per-flight hops inherit the override. `SUNLIT` restores
the sunlight requirement; omit the last argument to retain the current radio
policy. No search, maneuver or reboot runs inside the policy command. All
light/node checks run again when the mission resumes. Both compiled and source
cached mission profiles use the normal mission resolver.

At a fixed Mun site, waiting changes sunlight but leaves Kerbin at nearly
the same elevation. A `fixed-kerbin-below-margin` hold identifies sites
that cannot meet the current minimum even allowing the 0.5° prediction
cross-check. Use `RUNPATH("0:/cmd/landlight.ks","status").` to compare
the live angle with the saved minimum. Choose another site for more margin.
If you accept the risk of terrain blocking a low radio link, the optional
fourth argument to `policy` sets the direct-view minimum in degrees for
this flight. For example, to require daylight and at least 4° of Kerbin
elevation at the same waypoint, run

```kos
RUNPATH("0:/cmd/landlight.ks","policy","SUNLIT",1,4).
REBOOT.
```

Omitting the angle keeps the current minimum. Use `15` to restore the
Espoir Mun lander profile's original margin. The command accepts positive
angles through 90° only with the direct-view flag set to 1.

For a vessel **already parked at the Mun/Minmus in LAND_DEORBIT**, stop at the
manual prompt before ignition. With an archive link and the updated code synced:

```kos
RUNPATH("0:/cmd/landlight.ks").                         // preview saved policy; preserve old node
RUNPATH("0:/cmd/landlight.ks", "apply", "SUNLIT", 1).  // select site; remove old unflown node
REBOOT.                                              // replan and fly the new deorbit
```

Apply preserves the mission/return sequence and unrelated overrides. It refuses
descent, positive throttle/thrust, and a recorded interrupted deorbit. Do not use
it after any deorbit ignition, including a partial burn on older code without
that marker. Preview/apply each search afresh, so read the selected coordinates
and elevations. Apply does not ignite or reboot. An existing node also passes
the light/radio screen before the executor can stage or ignite; a rejected saved
node is retained for review.

The command's final argument is `LANDING_REQUIRE_KERBIN`: use `0` once relay
coverage is available to waive direct Kerbin visibility. This does not forecast
the relay network. `LANDING_KERBIN_MIN_ELEV` configures the elevation margin.
Light modes are `MORNING`, `SUNLIT` (either rising or setting, above
`LANDING_SUN_MIN_ELEV`), `AFTERNOON`, or `ANY`. `AFTERNOON` requires a falling
Sun at 30–75 degrees elevation, preferring 52.5 degrees (roughly 2:30pm at
the equator on the normalized clock). Its independent settings are
`LANDING_AFTERNOON_MIN_ELEV`, `LANDING_AFTERNOON_MAX_ELEV` and
`LANDING_AFTERNOON_PREFERRED_ELEV`. Latitude/solar declination affect the
clock-to-elevation relationship. To choose an afternoon site for this flight:

```kos
RUNPATH("0:/cmd/landlight.ks", "status").
RUNPATH("0:/cmd/landlight.ks", "preview", "AFTERNOON", 1).
RUNPATH("0:/cmd/landlight.ks", "apply", "AFTERNOON", 1).
REBOOT.
```

The status action does not reselect or fly: it prints the saved policy and
target, Kerbin elevation from independent live body positions, and a T+1800s
forecast. It also works after deorbit, while an archive link is available.
Preview/apply print both live and future Kerbin elevation for the proposed
site. These should agree closely on the stock tidally locked Mun: an obscured
site does not rotate into Kerbin view later that afternoon. Select a different
site that satisfies the Sun and Kerbin constraints together. A disagreement
over 0.5 degrees on the circular, synchronized Mun holds with
`kerbin-frame-mismatch` rather than trusting the forecast.

Other missions default to `ANY` with no
Kerbin-view requirement. The deorbit solver rechecks the actual selected
node's predicted impact time, with samples across a ±300-second touchdown
window (`LANDING_LIGHT_TIME_MARGIN`). Existing terrain/slope/fuel checks remain.

Sun ephemerides are available even in eclipse; no panel search or human Sun
measurement is needed. The screen rejects ancestor-body eclipses, but geometric
elevation does not model ridge shadows, antenna range, the location of ground
stations, or continuous CommNet availability. A direct Kerbin view is the initial
proxy for radio coverage. An incompatible morning/Kerbin geometry can require
waiting for a different solar phase or providing relay coverage.

Panel orientation uses a separate, saved **ship-frame panel axis**. Automatic
coast/reorientation first aims that axis at the current Sun and measures flow.
Reuse normally requires `SOLAR_REUSE_RATIO` (default 90%) of the saved peak.
At 99.5% charge or higher, the default accepts 89% for energy-flow readings.
Custom thresholds still apply. A marginal reading never lowers the saved peak.
After jettison, coast can try the same axis if every remaining panel has a
known share of the previous energy output. It scales the peak by their summed
share and the change in Sun distance, then checks actual flow before reuse.
Missing measurements, unfamiliar panels after a count change or a failed
daylight check trigger discovery. Eclipse and unreadable flow during validation
preserve the previous cache. Explicit forced searches still work.
During airless descent the controller uses the cached axis to roll toward
the Sun while preserving the commanded thrust direction. It rechecks the
panel count and readout type after staging. An invalid cache leaves ordinary
guidance in control and uses the original top-side aim on final descent.
Roll requests stay within 15 degrees of the current roll and stop tracking
the Sun at upright height. There is no search or wait during descent.
Look for `STATS landing-diag solar` in the landing diagnostic at or below
20 m. `generationVerified=True` requires positive measured energy flow.
Sun exposure alone cannot verify generation or net battery charging.

These geometry/cache changes pass source-driven fixtures; in-game validation
of site selection, finite burns and panel telemetry is still required.

RO8 retains the 53 km entry target and 52–54 km correction corridor; RO9 aims
for 52 km with a 52–53 km correction corridor. Both omit optional KSC
targeting burns: recovery can occur anywhere on
Kerbin. The engine/tank remains attached through aerobraking and separates
below 6 km in DESCENT. Use `descent_decoupler` and `descent_chutes` tags.
PRELAUNCH still auto-arms after surface touchdown; press **H** there to hold
for surface science. Existing polar/contract profiles remain available.

Arrival corrections are limited to 20 m/s per burn (10 at midpoint), 30 m/s
total, and must leave capture fuel plus the reserve above. CAPTURE checks the
reserve again. These are planning allowances for descent, ascent and return,
not craft-specific guarantees: a marginal craft may hold before capture.
The profiles use the existing direct-transfer architecture, not gravity
assists or ballistic-capture searches. Profile persistence and waypoint
settings are checked by `python3 -B scripts/check_surface_return.py`; flight
validation is still required.

For an **orbital-science-only Mun return**, select RO8 `mun_orbit_return`.
It targets 15 km low orbit, accepting a **10–20 km arrival periapsis** in the
natural arrival plane, runs experiments,
then holds in SCIENCE_OPS to let you inspect/store data before leaving.
Automatic experiment transmission is disabled. There are no landing or
surface-ascent phases. Its correction/capture checks reserve **400 m/s after
capture** for departure and Kerbin approach work; the planners still check
whether the actual capture is affordable.

To salvage the economy mission currently held at BPLANE for the 1,500 m/s
landing/return reserve, run while connected after archive sync:

```kerboscript
RUNPATH("0:/cmd/setphase.ks", "BPLANE", "mun_orbit_return").
REBOOT.
```

This switches the active profile without relaunching or clearing the spent
arrival-correction budget. BPLANE must still raise a 6.5 km arrival into the
10–20 km capture corridor; no low-periapsis checks are waived. Use this switch
on the Kerbin-side Mun approach, before entering the Mun SOI. After capture,
check that the science data is retained in parts that will return with the
probe (particularly before the engine/tank separates), collect any additional
available readings, and start the return when ready:

```kerboscript
RUNPATH("0:/cmd/setphase.ks", "RETURN_SETUP").
REBOOT.
```

An existing 19.4 km encounter now needs no precision correction. After sync,
`RUNPATH("0:/cmd/arrival.ks", "replan").` loads the updated profile and checks
the flown encounter before planning another burn. CAPTURE circularizes at
the actual periapsis when it exceeds the nominal 15 km target, subject to
the same 400 m/s post-capture reserve. This wider tolerance applies only to
`mun_orbit_return`; the contract and landing profiles retain their limits.

RETURN_SETUP writes the same 53 km shallow-entry Kerbin return used by the
economy profiles, with no optional KSC targeting burns. The orbit-only
profile is covered by `python3 -B scripts/check_surface_return.py`; actual
capture/departure costs and science recovery still need flight validation.

For an **RO8 already in Minmus orbit**, `minmus_landing_recovery` skips SHAPE
and starts a flexible-site landing directly from the current orbit. For the
reported 14.6 x 100 km ellipse, circularization alone would cost about
26 m/s, exceeding the old profile's 10 m/s SHAPE burn cap. That warning is
not a craft-specific prediction that landing is impossible.

With roughly 640 m/s, landing plus return is marginal: an idealized stock
Minmus calculation gives about 210 m/s for descent, 185 m/s for ascent to
10 km and 160 m/s for departure. Powered-descent/ascent losses, actual
departure geometry and corrections consume the remaining allowance. Run
`RUNPATH("0:/cmd/landingcheck.ks").` first; use its **surface** TWR, not the
much larger TWR at 100 km, to assess the engine's landing authority.

After archive sync, while connected and still in Minmus orbit, remove any
leftover maneuver nodes before this switch (LAND_DEORBIT resumes existing
nodes). A SHAPE budget rejection normally already removes its node:

```kerboscript
RUNPATH("0:/cmd/minmusrecover.ks").
REBOOT.
```

The command loads its own libraries, caches the profile and clears old
overrides, preventing previous contract coordinates/sequence from winning
over the new profile. It refuses to switch with a maneuver node present.
The mission selects a nearby ground-track target,
then requires SCANsat to find terrain of at most 5 degrees slope within a
1.5 km north/east search extent before planning deorbit. This is a local
terrain search, not a guarantee of reaching the Flats biome or the globally
cheapest landing. Missing coverage/no suitable site holds in orbit; choose
another ground-track site or obtain coverage before retrying. Trajectories
is still required. LAND_DEORBIT now loads the site scanner and persists its
refined coordinates for LAND_ASSIST across the band reboot.

Without SCANsat coverage, place and **select** a waypoint on a broad flat
area close to the upcoming periapsis ground track, then run:

```kerboscript
RUNPATH("0:/cmd/minmusrecover.ks", "waypoint").
REBOOT.
```

Waypoint mode records the selected Minmus coordinates in the overrides,
disables automatic/map-based site selection, and retains the recovery
sequence, Trajectories approach validation and local terrain refinement.
Changing the selected waypoint later does not redirect the saved target.
The selected site is visually assessed, not certified flat by the command.
Keep it near the ground track to avoid spending fuel on lateral guidance.
The solver chooses a burn before the site; do not wait until periapsis to
start setup. It may need a later pass if the useful burn location has passed.

The deorbit geometry fix removes spherical curvature from cross-track error,
accounts for rotation and uses consistent same-SOI position frames. It tries
several burn locations and revalidates the selected node before execution.
If this mission held on the old calculation, sync and run
`RUNPATH("0:/cmd/setphase.ks", "LAND_DEORBIT").` then `REBOOT.` while connected;
this preserves the saved waypoint overrides. The new `STATS deorbit candidate`,
`solved` and `final` lines capture the geometry if planning still holds.

A direct surface-to-Kerbin ascent is physically possible but is not an
implemented return mode: `ascentAirlessToOrbit` circularizes, RETURN_SETUP
requires ORBITING, and ESCAPE scans a bound parking orbit. Omitting PARK
does not omit circularization. A direct path needs a surface launch window,
departure-direction targeting, finite-burn guidance and a reboot-safe
handoff to the Kerbin approach. For stock Minmus, ideal surface injection
is roughly 333 m/s versus about 346 m/s for ascent to 10 km plus departure;
the circularization speed is not all wasted, because it contributes toward
escape speed. These are optimistic two-body estimates excluding losses,
rotation and geometry. Keep the existing 10 km return for this probe rather
than expecting a large fuel saving from skipping a phase.

On the Mun and Minmus, kOS handles liftoff, staging and parking without
opening MechJeb's ascent interface. After a failed `LAUNCH` boot on the
surface, reboot with an archive link only when ready to lift off. The
saved phase can start the countdown. Atmospheric launches still require
compatible MechJeb and kOS.MechJeb2.Addon versions. If the bridge reports
an unsupported `StagingRules` member, check the installed addon's README
for its required MechJeb build.

Airless ascent circularizes with a direct burn, so its countdown has no
maneuver node. It now creates an owned `Ascent circularize` KAC KillWarp
alarm at T-60, retains the running clock wait without KAC, and settles warp
before ignition. `STATS ascent circularize plan/wait` reports the direct
burn's ignition UT, dV, acceleration and alarm ID. A connected LAUNCH boot
also retains `return_setup` when the sequence needs it after PARK, allowing
the later return-setup reboot to work offline. An incomplete cache reports
the missing library and holds instead of taking an undefined handler.

The ascent pitch program still depends on speed and vertical-speed guards;
it is not yet an optimized plan for changing stage TWR. Live console samples
include acceleration, TWR, stage, mass and remaining vacuum dV. One usable
sample per observed stage is buffered as `STATS ascent stage` and saved after
verified climb cutoff, so ordinary diagnostics add no powered-climb file I/O.

After touchdown, SCIENCE_OPS attempts available experiments without automatic
transmission and **holds on the surface**. Check stored data and fuel; about
400 m/s remaining is a useful return planning allowance, not a guarantee.
Keep the science in parts that survive the eventual engine/tank separation.
When ready to launch:

```kerboscript
RUNPATH("0:/cmd/setphase.ks", "SURFACE_RETURN_SETUP").
REBOOT.
```

This starts the normal launch countdown, eastward ascent to 10 km, and a
53 km Kerbin entry (52–54 km correction corridor). KSC targeting is enabled,
but the optional RETURN_TRIM burn is capped at 5 m/s; MCC and aerobrake
targeting have separate limits. Precise KSC recovery and unshielded thermal
survival are not assured, especially after multiple atmospheric passes.
Use `descent_decoupler` and `descent_chutes` tags. The engine/tank stays
attached through aerobraking and separates below 6 km in DESCENT. Profile
and site-handoff checks run in `scripts/check_surface_return.py`; this
recovery sequence still needs flight validation.

### Minmus science campaign

Suggested order after Minmus unlock:

1. `Falcon/minmus_equatorial_science_return` — easy equatorial capture,
   first Minmus science, then `returntokerbin`.
2. `FR3C/minmus_relay_tripack` — three-relay constellation at 500 km.
3. `FR3C/minmus_scansat_polar` — polar map of altimetry, resources, biomes.
4. `FR3C/minmus_rover` — rover landing after comms and map coverage.
5. `FR3b/minmus_crew_orbit` — crewed orbital science, then `returntokerbin`.
6. `FR3C/minmus_science_orbiter` and `FDR1/minmus_hops` — follow-on science.

## Orbital maneuvering

### Universal routing (goto)

`RUNPATH("0:/cmd/goto.ks", LEX("dest","Mun","pe",30000,"ap",100000,"inc",90,
"lan",78,"aop",270)).` — or just a name string — routes to **any body or
vessel**: parent, child, sibling moon, another planet, or a rendezvous
target. The planner (`lib/goto_plan.ks`) emits one hop's `SEQUENCE` +
config per SOI transition; multi-hop routes end each leg with the `GOTO`
phase, which replans from wherever the ship is and reboots into the next
band. Config-driven missions use the same phases and keys directly.

Orbiting telescope presets:

```ks
RUNPATH("0:/cmd/gotoduna.ks").  // 85 x 250 km Duna orbit
RUNPATH("0:/cmd/gotojool.ks").  // 250 x 15000 km Jool orbit
```

Both are thin wrappers over `cmd/goto.ks`; pass a lexicon to override `pe`,
`ap`, `inc`, `lan`, `aop`, or `reboot`.

### The precision pipeline

- **XING** — departure planning; picks the transfer window (multi-orbit LAN
  scan when `CAPTURE_LAN` is set). Local moon transfers scan the next
  `TRANSFER_SCAN_LOOKAHEAD_HOURS` from the current time, default 6h, so
  a missed-burn rescue can reacquire promptly instead of searching whole
  high-transfer orbits. Before placing a node, XING checks the unpowered
  coast for SOI changes, including moon crossings beyond the visible patches.
  A predicted crossing or exhausted sampling budget limits departure to
  120 seconds before that point. Look for `STATS transfer coast-limit`.
  XING rechecks saved departures and verifies the live encounter at ignition.
  If it holds an unflown stale departure, confirm no thrust was applied,
  delete only that node and `REBOOT.` from the current parking orbit.
  Within the available window, safe direct encounters rank by departure dV.
  The chosen local departure is then refined toward `CAPTURE_PE` using all
  three burn axes, with no forced arrival plane. If the combined correction
  stalls outside tolerance on a new positive-Pe transfer, the planner also
  tries normal and radial corrections separately at the same departure time.
  The solve log identifies the last successful fallback in `recoveryAxis`.
  If the direct encounter is still high by at most one target radius, fresh
  XING planning can shift departure up to 60 seconds either way in 6-second
  steps. It refits prograde speed at each step by up to 2 m/s within the
  remaining vector budget. If the best retimed pass improves Pe but still
  comes in high, up to five more trials adjust normal and prograde together
  to turn the transfer while keeping the predicted departure speed fixed.
  Both searches share a 20-second window and leave at least 120 seconds
  until departure. Look for `STATS departure-pe retime` or
  `STATS departure-pe turn` and the final `transfer departure-check`.
  Saved-node polishing and deliberate impact targeting keep their original
  searches. The final predicted Pe must
  be positive and within `TRANSFER_PE_TOL` (default 2 km) of the request;
  otherwise planning fails without burning. The refinement aims within
  500 m and limits the vector change from the seed to
  `TRANSFER_PE_REFINE_DV_CAP` (default 100 m/s). Saved, unburned XING nodes
  pass the same Pe gate before execution. A cheap grazing encounter is no
  longer enough. If refinement fails, the planner tries the saved coarse
  shortlist (`TRANSFER_PREVIEW_SHORTLIST`, default six), skipping duplicate
  or imminent windows and stopping at the first usable one. Each alternate
  starts from its own original seed; adjustment budgets do not accumulate
  across candidates. `STATS departure-pe solve` reports the stopping reason,
  final Pe and vector adjustment. If all fail, the best failed candidate is
  restored for the rejection report. This is not a minimum-total-mission-dV guarantee.
  Interplanetary transfers use the Lambert planner:
  analytic shortlist, patch refinement, ejection-dV ranking, and escape-path
  safety checks. Local XING leaves precise arrival-plane targeting and
  corrections for execution error to downstream `BPLANE`/`SHAPE` phases.
- **BPLANE** (`lib/arrival_bplane.ks`) — mid-coast B-plane correction: a 2×2
  Newton iteration on (B·T, B·R) steers the arrival hyperbola onto the
  requested plane (`CAPTURE_INC`/`CAPTURE_LAN`) and periapsis (`CAPTURE_PE`).
  Smooth where raw patch elements are discontinuous. If the departure burn
  still leaves the ship inside the departure SOI, BPLANE first coasts out to
  the transfer body's frame before measuring the arrival.
- **COAST_1HALF / REFINE_BPLANE / COAST_2HALF** — long transfers split around
  a timed midpoint. The first coast anchors its midpoint and sets the KAC
  alarm before solar alignment. Solar alignment, maintenance and charging
  checks share that wake deadline. The checkpoint survives reboots and
  arrival review; an overdue checkpoint advances straight to refinement.
  Live encounter timing takes priority over an old departure estimate.
  `REFINE_BPLANE` performs capped small correction burns until the
  arrival corridor is met, and the second coast waits to the SOI buffer.
- **CAPTURE** — tangential burn at Pe (preserves plane, Pe, and apsis line);
  `TARGET_AP` puts the apoapsis where the final orbit wants it.
- **SHAPE** (`lib/orbit_shape.ks`) — closed-form trim to any specified
  `SHAPE_AP/PE/INC/LAN/AOP`: one combined plane burn at the relative node,
  apsidal rotation, apsis burns. No numeric search; re-measures between
  burns so execution errors self-correct.

The older element-targeting pipeline (`MCC`, `CIRC`, `RAISE`, `INCLINE`,
`ELLIPTICAL`) remains for legacy profiles and rescue flows.
`cmd/returntokerbin.ks` runs the full moon-return + aerobrake + descent flow.
Kerbin aerobrake returns use `MCC` to establish the configured reentry Pe
corridor while preserving the arrival plane. A trajectory already inside
that corridor needs no correction. Otherwise MCC corrects after entering
Kerbin's SOI and checks the **flown orbit** before advancing. It allows up to
three corrections, with each burn limited to `MCC_RETURN_DV_CAP` (150 m/s
by default) and the available vacuum dV minus `MCC_RETURN_RESERVE_DV`
(50 m/s). A negative cap explicitly selects the live total-fuel budget
minus that reserve. Failed
planning, insufficient fuel or failed execution holds in MCC; tiny but
necessary corrections are no longer discarded by the optional-MCC cutoff.
`RETURN_TRIM` remains an optional landing-site adjustment, not reentry
acquisition. AEROBRAKE routes a Kerbin periapsis above the atmosphere back
to MCC before coasting or stowing hardware (or holds if no MCC is available).

For an RO6 already orbiting Minmus (or another parachute probe orbiting
Mun/Minmus), use `RUNPATH("0:/cmd/returnshallow.ks").` from the manual
console with an archive link. First tag the decoupler between the retained
probe and engine/tank `descent_decoupler`, and the parachute `descent_chutes`.
The controlling CPU, power and parachute must stay with the probe after
separation. This command loads its own libraries, writes a return profile,
and **automatically reboots into ESCAPE**.

The shallow return targets an initial Kerbin Pe of **53 km**, with corrections
kept inside **52–54 km** and no forced equatorial arrival plane. It attempts
KSC targeting with a **20 m/s pre-entry RETURN_TRIM cap**. The craft holds
retrograde and retains the engine/tank through atmospheric passes. After
AEROBRAKE hands off to DESCENT (apoapsis inside the atmosphere and airspeed
below 600 m/s), it separates the tagged stage below **6 km ASL** and completes
parachute descent. Fairing deployment is disabled for this exposed probe
recipe. Multiple passes can shift the eventual landing site: KSC is best
effort, and the 53 km target does not guarantee thermal survival. Profile
persistence is checked by `python3 scripts/check_surface_return.py`; this
recipe still needs flight validation.

For a missed moon capture with an existing Kerbin exit patch, or a probe
already in Kerbin orbit, run this while linked and automation is stopped:

```kerboscript
RUNPATH("0:/cmd/kerbinrecover.ks").
```

It reads the native patch chain each time: current/predicted Kerbin Pe, Ap,
inclination, LAN, argument of Pe, total vacuum dV and active-stage dV. Its
apoapsis-burn estimate is informational, excludes targeting/losses, and is
unavailable for invalid/unbound ellipses. The verified report is written
directly to `0:/logs/archive/_diagnostics/kerbinrecover_<vessel>_<UT>.log`.
Existing nodes must be inspected first; the probe never deletes them.

`RUNPATH("0:/cmd/kerbinrecover.ks","apply").` reads the live values again,
then uses the shared return-profile writer and reboots into
`MCC → RETURN_TRIM → AEROBRAKE → DESCENT → DONE`. This bypasses a new moon
departure burn. MCC waits for actual Kerbin SOI entry using the existing
SOI-alarm/solar/clock path, then remeasures and plans against the game's
native orbit. On a stable outbound ellipse without another SOI encounter,
this recipe enables `MCC_RETURN_AT_APOAPSIS`: its own KAC/solar/clock wait
wakes 5 minutes before the live apoapsis to plan a cheaper correction.
Inbound, near-apoapsis and unbound approaches use the immediate correction;
the command does not wait another orbit. This recovery recipe selects
`MCC_RETURN_DV_CAP=-1`: the current total vacuum dV minus the unchanged
50 m/s reserve funds the deorbit, including fuel in later engine stages.
The generated profile preserves this policy across reboot. Ordinary moon
returns retain the150m/s cap. Failure to reach the entry corridor holds
rather than flying a rejected node.
The 53 km target retains the 52–54 km corridor and arrival plane. Optional
KSC trim is capped at 20 m/s; this does not guarantee a KSC landing.
The recipe uses the same `descent_chutes` / `descent_decoupler` tags and
6 km separation as `returnshallow`. Apply refuses Abort, pending nodes,
interrupted burns, or nonzero physical/raw/pilot thrust/throttle. Ordinary
moon RETURN_SETUP still requires stable moon orbit and starts at ESCAPE.
Other return profiles leave `MCC_RETURN_AT_APOAPSIS` off by default.

KSC recovery explicitly enables powered aerobraking. It reloads the craft,
selected mission and overrides after loading library defaults, so pressure,
attitude, reserve and approved stage settings survive into the new return
profile. Previously a manual recovery command could serialize the library's
disabled default over RO9's enabled craft policy.

The recovery recipe derives `BURN_STAGE_LIMIT` from the CPU and tagged
`descent_chutes` retention groups. The shared maneuver executor burns the
active stage first, then advances through the configured separation/ignition
slots, including `return_decoupler` on a correctly staged RO9. It keeps the
same maneuver and realigns before resuming thrust. It does not separate a
fueled stage simply because the planned burn is larger than that stage's
dV. The staging timeout/manual-recovery path and entry corridor remain in
force. After pulling this update, rerun
`RUNPATH("0:/cmd/kerbinrecover.ks","apply").` at the held idle prompt to
replace an older150m/s recovery profile; it automatically reboots. No
bootstrap compilation is needed.

To recover an existing shallow return that advanced with a high Kerbin
periapsis, wait for archive sync, then run while connected:

```kerboscript
RUNPATH("0:/cmd/setphase.ks", "MCC").
REBOOT.
```

This preserves the existing 53 km profile, chute tags and late decoupling.
Do not rerun the moon-departure setup from Kerbin orbit. Diagnostics are
persisted as `STATS return-mcc setup`, `plan`, `flown`, `status=verified`
or `status=held`. Offline checks: `python3 -B scripts/check_return_mcc.py`.

After an aerobrake pass, an outbound bound craft outside the atmosphere can
restore its entry Pe with `RUNPATH("0:/cmd/reentrype.ks",53000).` Run it from
manual mode with an archive link and at least 30 seconds before apoapsis.
It changes Pe at that apoapsis, leaving Ap and the current orbital plane
alone. The reported 51.096 km Pe / 211.5 km Ap needs about 1.594 m/s prograde
in a two-body calculation. The command checks the game's actual node for the
52–54 km corridor, 250 m target tolerance, unchanged Ap/inclination, zero
radial/normal dV and adequate fuel. Its 20 m/s correction limit is separate
from the uncapped energy-reduction assist. Existing or interrupted maneuvers
are preserved. After execution it verifies physical cutoff and live Pe,
without reading suffixes on a removed node. Reboot after success to resume
the existing aerobrake mission. This command does not circularize the orbit.

Optional propulsion lowers apoapsis while aiming to preserve the entry
periapsis. **RO9 enables this automatically**; other craft default off.
The operator switch is boolean:

```kerboscript
RUNPATH("0:/cmd/aeroassist.ks",1). // enable; use 0 to disable
```

The command saves an override for the next AEROBRAKE boot and preserves the
phase, maneuver nodes and unrelated overrides. Both generated return profiles
preserve the policy. After archive sync, reboot to load the new controller;
no installed `boot/boot.ks` replacement is needed. A reboot already inside
the atmosphere keeps normal aerobraking and waits until the following pass
to plan assistance.

Older generated profiles may explicitly save `AEROBRAKE_AP_BURN=0`, overriding
the RO9 craft default; the command's saved override enables it deliberately.
For a return stack whose final separator has another tag, an optional second
argument selects it for DESCENT:

```kerboscript
RUNPATH("0:/cmd/aeroassist.ks",1,"return_decoupler").
```

This hardware option requires AEROBRAKE, Abort clear and zero thrust/raw/pilot
throttle. It verifies one attached, stageable separator and that both the CPU
and all `descent_chutes` parts remain aboard. It preserves the configured
separation altitude (6 km in the shallow-return profile). It does not fire
the separator, ignite engines or change phase. Pull updates and use a safe
coast outside the atmosphere for the connected reboot. On RO9's3/2/1 stack,
`return_decoupler` removes the lower lander/transfer stack at final DESCENT;
it does not spend those stages' fuel sequentially during aerobraking. There
is no automatic powered landing unless that is separately configured.

After every atmospheric exit, AEROBRAKE refreshes the vessel's `Atmo entry:
<body>` KAC KillWarp alarm from the new orbit, after any capture burn and
before the next solar coast. It uses the next actual inbound atmosphere
crossing rather than Pe minus a fixed120 seconds. Preparation uses that
same crossing minus `AEROBRAKE_ENTRY_LEAD` (default900 seconds). Startup and
post-correction checks use the same path; same-name alarms are reused or
retimed through the shared helper, while other craft's alarms are preserved.
Without KAC the clock wait still runs. No alarm is invented when there is
no future crossing. `STATS aerobrake entry-alarm` logs entry/preparation UT.

The emergency capture burn after a hyperbolic skip-out first aligns at zero
throttle, then follows live orbital retrograde. It shares the optional
assist's body/stage/node/Abort, attitude and publisher-freshness interlocks.
Its existing capture, fuel and Pe-floor stops remain. Physical cutoff is
verified before restoring CPU/log policy or clearing the recovery marker.
An interrupted capture holds for review; after an explicit reboot, an
outbound hyperbola with an atmospheric Pe can retry before solar coast.

About **180 seconds before the next actual atmospheric interface**, the
controller measures usable fuel, active-engine thrust/Isp and mass. It tries
three ignition times with a variable-mass, finite-thrust vacuum prediction,
then verifies the selected forecast at a finer step. Timing comes from the
conic's atmosphere crossing, rather than an assumed interval before Pe.
The objective is to reduce orbital energy toward an apoapsis just above the
atmosphere (atmosphere height + 1 km). There is **no fixed per-pass or total
dV allowance**: measured current-stage fuel is eligible, subject to the
retained repair reserve. The craft keeps at least **10 m/s** for a later
periapsis-raising burn at apoapsis; a larger configured reserve is honored.
An audited, fueled successor can hold that reserve while the disposable
active stage uses its fuel. Without that proof, the active stage keeps it.
Older generated profiles that saved zero still receive the 10 m/s minimum.
The successor is checked again before committing the burn, and the live
throttle guard always retains the craft-wide reserve.

With `AEROBRAKE_PE_TARGETING` enabled, the same configured Pe (53 km for
shallow Kerbin returns) is maintained between passes. After a skip-out or an
outbound reboot, a drift greater than250m schedules a repair at the next
apoapsis. The running phase sets its KAC wake before solar coast, wakes
three minutes before apoapsis, validates a small pure-prograde node against
the game's predicted Pe/Ap/plane, and spends the protected reserve as needed.
The manual `reentrype` command uses the same repair and validation code.
Cutoff precision follows the orbit's Pe sensitivity, bounded by the existing
burn settings and 0.05m/s. The achieved orbit still has to meet the Pe, Ap
and plane limits. A stopped tiny-residual abort can be accepted automatically
only when its saved repair intent matches that burn and the achieved orbit.

For an older repair that reached the corridor but retained an interrupted
marker (even after its node was deleted), run outside atmosphere:

```kerboscript
RUNPATH("0:/cmd/reentryresume.ks").
REBOOT.
```

If already entering atmosphere and the repair cannot be accepted, use:

```kerboscript
RUNPATH("0:/cmd/entrynow.ks").
```

This immediately holds zero throttle and live surface retrograde, reloads
the existing mission's configuration, and resumes AEROBRAKE without reboot.
It retains the interrupted burn/node and defers Pe/site corrections, optional
powered assistance, capture burns and entry separation. Panels/antennas/bays
still stow; the usual slow-flight DESCENT handoff retains the configured
separation and parachutes. The passive mode survives reboot for this same
mission/launch/body. A successful outside-atmosphere `reentryresume` clears
it along with the verified repair interruption. Without an archive link,
`entrynow` can only hold zero throttle/retrograde until Abort or touchdown;
it cannot fetch missing mission code or provide the full descent sequence.

Fresh AEROBRAKE starts also choose this passive mode automatically if an
interrupted/existing maneuver remains inside atmosphere or within120 seconds
of entry. This prevents a repair hold from ending atmospheric guidance.
Farther out, the existing review hold remains; other burn faults are never
accepted as completed by this mode.

`reentryresume` explicitly accepts the current safe Kerbin entry orbit after checking
AEROBRAKE, a residual no larger than0.05m/s, a benign trim cutoff, idle
thrust/throttle, Pe within500m of53km and inside52–54km. It preserves unrelated
nodes and the historical burn report; other aborts remain blocked. It starts
no burn or staging and does not enable assistance in an old disabled profile.
Use `aeroassist.ks`,1 separately if needed before the outside-atmosphere reboot.

Entry alarms refresh after repair, then the next powered-assist forecast
uses the corrected orbit and remaining fuel. An empty audited stage can
hand off before repair; the strict entry corridor still applies to the
repair node and all powered-entry forecasts. No periapsis chasing is done
while drag is acting inside atmosphere. A final pass whose Ap remains below
the atmosphere continues to descent. If no repair fuel remains, the phase
reports that and continues passive aerobraking; failed or invalid burns
retain their recovery information for review. Larger repairs still use
MCC rather than bypassing the existing20m/s repair limit.

A long burn can start before entry. Its steering projects deceleration along
a direction that preserves Pe, with feedback toward the configured entry Pe.
Feedback leaves errors within 100 m alone, avoiding needless radial steering
near periapsis; the corridor checks still run continuously.
Each subsequent pass recalculates from the actual orbit and remaining fuel.
A manual separation during the pre-entry wait returns to fresh planning
and entry-alarm timing. It does not clear the once-per-pass burn latch.
A powered arc that ends before atmospheric entry also refreshes the alarm:
its new conic can reach the atmosphere minutes after the old prediction.
This powered direction can be noticeably off the navball's retrograde marker
outside the atmosphere; it is recalculated from the current orbit, rather
than pointing at a future retrograde marker. The entry hold uses current
surface retrograde (or configured prograde) through a
[live steering lock](https://ksp-kos.github.io/KOS/commands/flight/cooked.html#the-special-lock-variables-for-cooked-steering).
It does not save a single retrograde snapshot through a changing coast.
An already aligned entry hold stays quiet instead of printing the same
orientation pair every second.

For the economy Kerbin return, the existing 52–54 km entry corridor remains
in force, with a 100 m inner stopping margin. The forecast can select only a
partial burn if preserving that corridor or the entry attitude requires it.
The live controller checks both Pe bounds, energy reduction, pressure,
alignment, fuel, stage/body changes, abort and control freshness. It also
stops at the forecast impulse/duration, or the apoapsis goal. These stopping
limits come from the forecast and live conditions, rather than a preset fuel
allowance. It aligns with zero throttle before ignition and verifies actual
thrust and raw/pilot throttle are zero afterward. The powered controller never
stages or activates engines. An interrupted burn attempt cannot repeat until an atmospheric entry and
exit have both been observed. The temporary 2,000 IPU planning/control budget
is restored afterward or by `bootPreamble` following interruption.

RO9 also approves the `lander_decoupler` and `return_decoupler` boundaries
for **between-pass** engine handoffs. Other vehicles retain active-engine-only
behavior unless their profile supplies `AEROBRAKE_AP_STAGE_TAGS`. At the next
entry preparation wake, off rails and at least 1 km above the atmosphere,
the craft may discard an upper stage only when both its own enabled tank
mixture and KSP's current-stage estimate put it within 1 m/s of empty.
The next engine must have fuel above the retained repair reserve. The separator
must be adjacent in the staging list and retain this CPU and every tagged
`descent_chutes` parachute. The full slot is audited: unknown modules, extra
engines/separators/chutes and retained fairings block automation. Inert RO9
tanks and legs are recognized; its tagged `main_fairing` is allowed only on
the discarded side of the approved separator.

Each handoff verifies physical cutoff before staging, records one attempt
per separator UID, and verifies the old engine departed and the new one
ignited at zero throttle. An interrupted or failed recorded event cannot
repeat automatically; inspect hardware/staging manually if it holds.
`STATS aerobrake-stage check/fuel/result` records the decision, both depletion
estimates, next-stage fuel, discarded fuel and
post-event status. A successful handoff refreshes the entry alarm, then the
normal assist planner forecasts from the new engine, fuel and wet mass.
It does **not** switch engines inside the atmosphere or spend all three stages
in one entry. Final DESCENT separation still follows its separate policy.
These staging checks have source regressions and a saved RO9 hardware audit;
native staging, compiled cache size and atmospheric performance need flight
validation after a connected reboot.

Advanced profile settings are optional; the enable flag is sufficient:

| Setting | Default | Effect |
|---|---:|---|
| `AEROBRAKE_AP_BURN` | 0; RO9 sets 1 | Enable fuel-assisted aerobraking |
| `AEROBRAKE_AP_RESERVE_DV` | 10 m/s | Craft-wide Pe-repair reserve; an audited fueled successor may hold it while a disposable stage empties |
| `AEROBRAKE_AP_PLAN_LEAD` | 180 s | Forecast lead before atmospheric entry |
| `AEROBRAKE_AP_MAX_Q` | 0.1 atm | Dynamic-pressure cutoff (about 10.1 kPa) |
| `AEROBRAKE_AP_MAX_OFF_RETRO` | 10° | Maximum atmospheric departure from surface retrograde |
| `AEROBRAKE_AP_STAGE_TAGS` | Empty; RO9 approves its two named separators | Boundaries eligible for audited between-pass engine handoffs |

Dynamic pressure uses [kOS's atmosphere units](https://ksp-kos.github.io/KOS/structures/vessels/vessel.html#attribute:VESSEL:Q).
The forecast does not model drag, heating or attitude dynamics. Actual drag
can shorten a burn through the live corridor and attitude guards; unused fuel
is reconsidered next pass. This does not establish a globally optimal or
thermally validated entry. `STATS aerobrake-assist policy/plan/forecast/align/result`
records available fuel, calculation time, ignition, predicted Pe/Ap, measured
impulse, final orbit and cutoff reason through the existing boot-log/archive
pipeline. The `align` rows distinguish pointing error from the deliberate
orbital/surface retrograde offsets. `peakFacingErr` in the result records the
largest error seen by the throttle guard; peak retrograde offsets are sampled
once a second in RAM. Only pre-burn and post-cutoff rows are written, with no
archive/state writes during positive commanded thrust. An alignment timeout
cannot enter the powered loop.
Source-driven checks: `python3 -B scripts/check_aerobrake_assist.py` and
`python3 -B scripts/check_aerobrake_staging.py`; `make check` runs the routine
suite. Host-side timings vary with system load and are not a kOS flight
timing guarantee; the flight plan records its own computation time.

Aerobrake solar coasts explicitly establish the solar attitude before
auto-warping. AEROBRAKE declares solar as a phase dependency, so profile-first
boot planning loads/caches it even when the craft's `LIBS_EXTRA` runs later.
The unavailable warning distinguishes `solar-library-not-loaded` from
`no-supported-solar-panels`, with helper/panel flags. A positive panel-flow
reading alone does not prove a solar
steering hold was installed. The coast stops warp, waits for physics to
settle, tries the saved axis first and validates it against its saved peak.
Full rediscovery is used only when needed. Alignment/search and later
maintenance re-aims share the coast's wake deadline, so they yield to entry
preparation. An incomplete attempt preserves the proven cache and does not
enable auto-warp. The log records `STATS aerobrake solar aimed=... flow=...
canWarp=...`; missing solar support, alignment timeout and expired deadlines
are reported explicitly. Eclipse handling and healthy-battery maintenance
deferrals remain active. These paths have source-driven checks, with KSP
attitude and warp-release validation still required.

Solar turns allow up to `SOLAR_AIM_TIMEOUT` (90 seconds, previously 30),
within one `SOLAR_SEARCH_TIMEOUT` budget (300 seconds). An earlier coast wake
deadline still wins. These are maximum waits: each turn finishes as soon as
the axis is within `SOLAR_AIM_TOLERANCE` (5 degrees for search measurements)
or `SOLAR_HOLD_TOLERANCE` (10 degrees for the cached solar attitude), followed
by one continuous quiet second (`SOLAR_SETTLE_SECONDS=1`) with total rotation
at most `SOLAR_SETTLE_RATE_DEG=0.1` degrees/second. A moving craft cannot count
as settled just because it momentarily crosses the correct angle. Every0.1s
sample must stay quiet; a disturbance restarts the one-second window. The
old0.03 radians/second threshold admitted roughly1.72degrees/second of spin.
During this panel/readout window, coarse turns
may remain within the existing 10-degree hold tolerance; crossing back over
5 degrees by a fraction no longer discards the whole search. Fine probes
retain their requested 1-degree precision during readout. Excessive drift
or renewed spin retries the same anchored target within the original turn
and coast deadlines. Logs include both tolerances, angular rate in radians
and degrees/second, stable duration, and `readout-reacquire`.
If warp resumes during a turn, steering requests 1x and restarts the
quiet interval when warp settles. The original deadline still applies.
Solar maintenance checks shadows from the local body, its parents and
moons that cover the Sun. Zero flow in apparent daylight triggers recovery.
If all six axes read zero, a steering hold aims back along the available
cached axis without changing the learned peak. Automatic scans then wait
five minutes while charge is at least `SOLAR_HOLD_EC` (75% by default).
Positive flow clears the delay. A manual search bypasses it.
The wider angular tolerance lets small drift settle sooner without changing
the flow threshold. SOI, scanner and relay coasts explicitly retain the solar
steering lock; `steeringHeld` distinguishes this from an aim-only call that
releases control. The target follows the Sun, with no intentional spin. These
solar tolerances leave maneuver, landing and reentry pointing checks intact.
Solar validates the cached axis first. If discovery is needed, it tries
**5 → 2 → 3 → 4 → 1 → 6** in the first panel's frame. The numbers in the
log still identify the same physical directions. Automatic searches stop
at 90% of a comparable saved peak by default. Without a peak, a new best
direction qualifies if solar flow stays positive and charge rises by more
than 0.01 EC in one second, or holds steady at 99.5% or higher. Side 6 is
the fallback. A forced search measures all six.

The search then fine-tunes the winner. Four nearby tilts measure the
flow gradient in two directions; a cosine estimate proposes a final direction,
which is accepted only if its measured flow improves on the winner. This uses
total panel flow, so multiple panel groups contribute. It is a bounded local
refinement, not a guarantee of the global maximum on a shaded craft.

| Refinement setting | Default | Meaning |
|---|---|---|
| `SOLAR_REFINE_STEP` | 15° | Probe tilt on either side of each tangent axis |
| `SOLAR_REFINE_TOLERANCE` | 1° | Pointing tolerance for fine measurements and final return |
| `SOLAR_REFINE_TIMEOUT` | 45 s | Total optional refinement budget; 0 disables it |
| `SOLAR_REFINE_MIN_GAIN` | 0.002 | Require a measured gain above 0.2% before changing the winner |

Fine turns allow at most 15 seconds each within that shared budget, reserving
time for the final return to the best measured direction. A stalled refinement
retains the coarse result. Once a coarse axis passes the reuse threshold,
it gets fine-tuned only if recovering the saved peak would improve flow by
more than `SOLAR_REFINE_MIN_GAIN` and charge is below `SOLAR_CHARGE_FULL_EC`.
Otherwise the settled aim is kept and any higher measured peak is saved.
With no usable cache, automatic discovery skips the turns if the Sun is
occluded and flow is zero. A forced search still runs.
Fresh discoveries require a settled final return and positive daylight flow
before replacing the cache.

Each turn snapshots a complete target attitude. The live lock follows Sun
motion without using the vessel's changing attitude as its reference.
Solar temporarily uses `SOLAR_MIN_IPU` (2000 by default), restoring the
prior setting after success/failure or at the next boot after interruption.
Boot-log archive copying is deferred during the search, so status messages
do not each recopy the entire log.

Automatic `solardiag_<craft>_<UTms>.log` reports go directly to
`0:/logs/archive/_diagnostics/` after a quiet search. They contain five-second
turn samples, actual and requested attitude vectors, the steering manager's
target/errors, raw control channels, angular velocity, SAS/RCS/suppression,
warp state, CPU budget, charge/flow, accessible panel/wheel field names/types,
and CPU roles. Raw control channels do not measure the steering manager's
actual torque. A separate ledger retains up to 24 settled coarse/fine readings,
including requested and actual Sun axes in craft coordinates, even if the
64-row/24,000-character detail ring fills. Sampling writes no files; dropped
detail-row counts are explicit. Exports require zero actual/raw/pilot thrust
and time before an entry deadline. Offline reports use available local log space and the existing
recursive boot sweep; otherwise details remain buffered until a safe export.
The latest compact summary survives reboot. Run
`RUNPATH("0:/cmd/solarreport.ks").` for that summary and the last verified file
path, then send the report for analysis. No installed `boot.ks` replacement
is needed. `SOLAR_DIAGNOSTICS=0` disables detailed recording. The supplied RO9
flight and its limits are recorded in [the solar review](docs/SOLAR_SEARCH_REVIEW.md).

`solarhold` and `orientForSolar` commands start a continuing hold only after
a successful orientation. A failed scan cannot silently enter an indefinite
hold at its last unsuccessful candidate.
`STATS solar search/aim/cache/sample/refine/hold` rows distinguish the search budget,
each turn's start error, elapsed time, final error and rotation rate, flow
samples, and the start/result of a maintenance re-aim. `alignment-timeout`
means that turn exhausted its allowance; `search-deadline` means the shared
search budget or earlier entry wake time ended. The gaps after the six-axis
search message and before cache validation include actual steering/settling;
they are not fixed 30-second computation delays. Failed attempts preserve
the proven cache and do not authorize auto-warp.

## Multi-CPU ships and roles

Each kOS processor boots the same `boot/boot.ks`; `CORE:TAG` routes tagged
CPUs to `roles/<tag>.ks`, untagged CPUs run the vehicle script. Each CPU has
its own `1:/` volume, so state is naturally isolated.

| CPU | Tag | Script | Role |
|---|---|---|---|
| Primary | *(empty)* | `craft/<vehicle>.ks` | Full mission |
| Lander | `lander_cpu` | `roles/lander_cpu.ks` | Post-separation deploy + science |
| Descent service | `descent_service` | `roles/descent_service.ks` | Passive until descent separation, then retrograde + chutes |
| Zombie | `zombie` | `roles/zombie.ks` | Dormant; remote-reboot backdoor |

EVA kerbals are auto-detected (no tag needed) and run `roles/EVA.ks`, which
branches on the kerbal's trait. Role scripts keep an explicit
`bootVehicleLibs()` hook because some roles do not have mission profiles;
keep them small — they usually live on OCTO-class cores.

## Extending the system

Every `cmd/` script must wrap its executable body in a local entry function
and invoke it once. Keep script parameters, directives and global defaults
at file scope; put bootstrap and command logic inside the function:

```kerboscript
PARAMETER opts IS LEXICON().

LOCAL FUNCTION _commandMain {
    RUNPATH("1:/lib/boot_lib").
    bootPreamble().
    IF ABORT { RETURN. }
    // Command logic goes here.
}

_commandMain().
```

Use the same pattern for executable archive helpers. A file-level `RETURN`
is invalid even inside an `IF` or loop; kOS permits returns from functions
and triggers. `make check` enforces command entrypoints and return scope.
See [CLAUDE.md](CLAUDE.md) for the required coding conventions.

kOS also rejects `IF NOT DEFINED name { ... }`. To handle an absent variable,
use `IF DEFINED name { } ELSE { ... }`. The repository check flags this
parser quirk. Ordinary boolean negation such as `IF NOT ABORT` is valid.
To skip work in a loop, wrap that work in an `IF` block. kOS treats
`CONTINUE.` as a variable lookup and fails when it reaches that branch.

A vehicle script defines two things:

```
SET SOME_DEFAULT TO value.  // craft defaults; mission profiles override them
GLOBAL FUNCTION main { ... } // build seq + phase map, runPhases()
```

Minimal pattern (see `craft/FDR1.ks` for a real one):

```
LOCAL DEFAULT_SEQ IS LIST("XING", "COAST", "CAPTURE", "SHAPE", "DONE").

GLOBAL FUNCTION main {
    LOCAL seq IS DEFAULT_SEQ.
    IF SEQUENCE:LENGTH > 0 {
        SET seq TO phaseList(SEQUENCE).
    }
    SET launchSeq TO seq. SET xferSeq TO seq.
    IF stateGet("phase","") = "" { stateSet("phase", seq[0]). }
    LOCAL phaseMap IS phaseHandlerMap().      // optional local overrides
    phaseMapSet(phaseMap, "MYPHASE", _myPhase@).
    runPhases(phaseMap).
}
```

Aircraft instead call `airplaneMain(name, opts)` and pass checklist /
configure-hook / extra-phase options.

Config code deliberately favors direct globals over defensive lookups. Do not
add `CFG:HASKEY` or string-key config helpers; defaults belong as globals in
the file that owns the behavior, and profiles/craft/commands override those
globals. Boot runs the selected profile again after loading the required
library band, so mission values win over owning-lib defaults. A bad symbol
should fail loud during boot or flight-test, not disappear behind fallback
logic. If a config name would collide with a kOS global, use a trailing
underscore (`TARGET_`).

### Ready-made phases

| Phase(s) | Lib | Purpose |
|---|---|---|
| PRELAUNCH | prelaunch | Flight-plan card + launch-window setup |
| LAUNCH, FAIR, ANTS, PARK | launch | MechJeb ascent → parking orbit |
| XING, ESCAPE | xfer_plan, return_escape | Transfers and moon-return escapes |
| RDV | rdv_plan | Bounded same-body Lambert rendezvous with native validation and arrival-braking allowance |
| MATCH, CREW_XFER | maneuver_rendezvous | Close approach and crew transfer |
| MCC | maneuver_transfer | Legacy element-based mid-course correction |
| BPLANE, REFINE_BPLANE | arrival_bplane | Initial and midpoint B-plane corrections |
| COAST, COAST_1HALF, COAST_2HALF, CAPTURE | capture | SOI/midpoint coast + capture burn |
| FLYBY | flyby | Unpowered encounter coast; optional high/low-space science |
| SHAPE | orbit_shape | Closed-form orbit shaping to SHAPE_* |
| DUNA_AEROCAPTURE, IKE_SETUP, DUNA_ENTRY_SETUP, DUNA_ENTRY_LOWER_PE | duna_ike_setup | Duna/Ike mission glue |
| GOTO | goto_plan | Replan next hop toward `goto_dest` |
| CIRC, RAISE, INCLINE, ELLIPTICAL | maneuver_orbit | Legacy orbit cleanup |
| DROP_FOR_IMPACT_AND_RAISE_PE | payload_release | Payload impact disposal + recovery |
| TARGETED_DEORBIT, RELEASE_PROBE, RELAY_OPS, SCANSAT_OPS | payload_ops (+science) | Payload operations |
| LAND_DEORBIT | landing_deorbit (+deorbit_targeting) | Targeted landing deorbit |
| LAND_ASSIST, LAND | payload_landing, landing_main | Powered descent and assist takeover |
| ROVER | rover | Surface rover ops |
| MOLNIYA_INSERT | molniya | Molniya insertion |
| AEROBRAKE, DESCENT | aerobrake, descent | Kerbin return entry + descent |
| PREFLIGHT, FLIGHT, POSTFLIGHT | airplane | Aircraft lifecycle |
| AIRCLIMB, ROCKETCLIMB, SSTO_DEORBIT, REENTRY, APPROACH | ssto | Spaceplane lifecycle |
| ARM, FLY | drone | Drone sorties |

### Coast automation

Mission profiles can opt into hands-off long coasts:

```ks
SET COAST_AUTO_WARP TO 1.   // Requires a future KAC alarm; otherwise skipped.
```

Coast automation only enters hibernation. It does not wake probe cores; clear
hibernation manually when you want control back. Split coasts run solar/EC
health checks before long warps and can create midpoint KAC alarms for B-plane
refinement.

`idealCoastWarpRate(waitSeconds)` maps wait time to warp indices: 60s to
under 5m uses 2, up to 1h uses 3, under 3 Kerbin days uses 4, under 10 days
uses 5, and longer waits cap at 6.

### Key planner/executor functions

| Function | Lib | What it does |
|---|---|---|
| `executeManeuver()` | maneuver | Fly the next node (alarms, staging, throttle taper) |
| `planTransfer(body, pe, lan, aop)` | maneuver_transfer | Departure window + transfer node |
| `planBplaneCorrection(body, pe, inc, lan)` | arrival_bplane | Converged arrival-corridor node |
| `shapeNextBurn(targets)` / `shapeConverged(targets)` | orbit_shape | Next closed-form shaping burn |
| `gotoBuildPlan(dest)` / `gotoCommitPlan(plan)` | goto_plan | Hop routing |
| `planCapture / planCircularize / planAoPChange / planInclinationChange` | maneuver, inclination | Single-burn planners |
| `lambertSolve(r1, r2, tof, mu, flip)` | lambert | Izzo Lambert solver |
| `landingExecute()` / `targetedDeorbit()` | landing, payload_ops (uses deorbit_targeting) | Powered descent / precision deorbit |
| `droneGoto(geo, agl)` etc. | drone | Drone mode commands |

### Espoir polar SCANsat relay pairs

Each flight places two independent scanner relays around the same body.
The second plane is relative to the measured longitude of the first
relay's ascending node. The radii and plane offsets trade sweep overlap
against the cost of turning the carrier. They do not guarantee continuous
radio coverage.

| Espoir mission | First and second altitudes | Plane offset | Suggested Δv after parking |
|---|---|---|---|
| `minmus_scan_pair` | 76 and 84 km | 90° | 1,550–1,750 m/s |
| `mun_scan_pair` | 76 and 84 km | 45° | 1,850–2,100 m/s |
| `kerbin_scan_pair` | 83 and 87 km | 8° | 550–650 m/s |

Moon estimates start in an 85 km Kerbin orbit aligned for transfer and
assume polar arrival. Kerbin launches directly into polar parking. The
estimates include carrier disposal and a margin over ideal impulsive
burns. Keep enough fuel in the active engine stage for both releases
and disposal. Automatic burn staging is disabled.

1. Use the standard `/boot/boot.ksm` on all three processors. Tag the
   carrier `main_core` and each relay's command part with its processor
   `scansat_core1` or `scansat_core2`. Put each under its matching
   `scansat_decoupler1` or `scansat_decoupler2`. Disable normal staging
   on both separators. Leave independent power, propulsion and a radio
   on the carrier if possible. Folding B's radios for its own release can
   cost the carrier its link.
2. Boot all three with an archive link on the pad. Check both relay
   terminals say they are waiting for independent orbit. Select the
   mission on `main_core`. The launch check inspects both branches.
   At an idle prompt with both attached, `RUNPATH("0:/cmd/scanpair.ks").`
   repeats the inventory without releasing anything.
3. Start with both relays folded and keep them out of deploy-all groups.
   After fairing clearance, ANTS opens both sets of antennas and A's panels.
   B's folded antennas obstruct A on this stack, so check visually that
   they're extended clear of A. B's panels stay folded until B is free.
4. At the first SCAN_PAIR prompt on the carrier, review clearance and run
   `RUNPATH("0:/cmd/scanpair.ks",1).` at 1×. The carrier extends B's
   antennas if needed and checks them before releasing A. Wait for
   `A released` and use `REBOOT.` to shape the second orbit.
5. At the next SCAN_PAIR prompt use `RUNPATH("1:/cmd/scanpair.ksm",2).`
   when cached or `RUNPATH("0:/cmd/scanpair.ks",2).` with a link. This
   retracts B's antennas automatically before detaching B. Each release
   requires the requested antenna position for three seconds and checks
   it again before firing. A timeout holds the carrier for inspection.
   Wait for `B released` and verify B's antennas and panels have opened.
6. Let the carrier drift at least **100 m clear and moving away** before
   `REBOOT.` for disposal. The carrier needs 30 m of space to turn 20°
   off prograde before planning. Its disposal burn aims 20° out of plane
   from retrograde and tries the opposite side if the first path is blocked.
   Target Pe remains −5 km at either moon and 25 km at Kerbin.

The carrier checks predicted separation at the node and live separation
before ignition. It holds inside 100 m or if a nearby vessel is within
30 m of the thrust or exhaust line after allowing for 15 seconds of
relative drift at ignition. If held, check separation and the node before
retrying. After the burn, the carrier compares part IDs on identifiable
loaded relays. This cannot detect a broken hinge on a still-attached part
or verify unloaded relays.

With zero force, keep the carrier active and both vessels loaded at 1×.
Once the separator has fired, gently move the carrier away to at least
15 m, check that distance is increasing and cut thrust. If verification
held, run `RUNPATH("0:/cmd/scanpair.ks","verify").` on the carrier.
This checks the recorded payload and prepares the next leg without firing
a separator. A hold prints `STATS scan-pair hold reason=...`. Reboot
when the carrier confirms the release.
The carrier must verify both payloads before disposal.

Once in an independent orbit, B opens its antennas and panels after
**60 seconds clear at 1×**. It can deploy earlier if no other vessel is
within 100 m for one second, or if you press **Space in the focused
`scansat_core2` terminal** after clearance. Space outside that terminal
can stage the active ship. Early keys are discarded. Every path requires
at least one second with 10 m between centers and 5 m between projected
bounds. Warp, lost clearance or a sampling gap over two seconds resets
the timer. Watch for obstructions along the panel swing.
Once each relay is clear, turn on its scanners manually. The relay warns at
30% charge and keeps aiming for sunlight. It never switches scanners on or
off. Check power and SCANsat status before leaving physics range.

### Espoir Kerbin northern Tundra satellite

Accept **Tundra Orbit Satellite** before launching a new uncrewed Espoir.
Select `kerbin_tundra_north` at boot. The entire probe stays on station.
It launches into an 85 km parking orbit at 63.4° and uses SHAPE to target
3,902,334 m Ap and 1,824,334 m Pe. The resulting period is 5h 59m 09s
with eccentricity 0.30. AoP 270° places apoapsis over the northern
hemisphere. LAN is free.

From a circular parking orbit in the correct plane, the two ideal burns
cost about 721 and 286 m/s. Allow at least 1,200 m/s at parking for the
100 m/s reserve and corrections. Auto-warp is off. Check contract credit
at the SCIENCE_OPS hold.

### Espoir Kerbin Molniya relay pair

Use Espoir profile `kerbin_molniya_pair` for one launch carrying a passive
northern relay; the powered carrier becomes the southern relay. Both target
Ap2999751m/Pe163584m, inclination63.4deg, eccentricity0.65 and period10774s
(2h59m34s). The northern orbit has AoP270deg and southern AoP90deg. These
sit inside the requested e>0.6, inc63..64deg, AoP260..280/80..100deg and
2h41m37s..3h17m32s period bounds. LAN is not prescribed. The final release
and carrier checks use native orbit elements, including period and eccentricity.

Build the northern payload as one independent child branch of a separator
tagged `relay_1`, with normal staging **disabled** and low ejection force.
It needs a probe core, HG-20 or stronger relay, at least200EC, and six fixed
panels facing six directions. Keep the kOS computer and propulsion on the
carrier. The carrier needs its **own** probe core, relay antenna,200EC and
six panels; the departing payload's equipment cannot satisfy its inventory.
Both batteries must be at least80% charged at release. No payload engine
or nested separator is accepted. This is two final satellites, one of
which retains the carrier engine; it is not a two-payload dispenser.

The sequence launches directly toward63.4deg LKO, uses SHAPE to reach the
northern orbit, aligns and releases the payload, then proves actual
separation and its native northern orbit. It raises Pe at high Ap to make
a temporary circular orbit, then lowers Pe on the opposite side to create
the southern dwell. This avoids an expensive direct180deg apsidal impulse.
Every burn still uses the shared SHAPE planner, live maneuver executor,
KAC alarms, solar waits and physical cutoff. Automatic warp is disabled.
The release/retarget phase has its own small band and no maneuver optimizer.

Ideal impulsive estimates are about699m/s from85km LKO to the first orbit,
then809m/s for the two opposite-apsis transfer burns. Budget at least
roughly1.7km/s in the **active carrier stage at LKO**, plus actual execution
margin; the profile retains1000m/s after initial shaping and requires the
current stage to cover the remaining transfer plus150m/s before release.
Orbital auto-staging is disabled. These estimates exclude ascent and are
not a measured guarantee for a particular build. If fuel or hardware
checks fail before release, the first payload stays attached and the phase holds.

The mission keeps one identity, cumulative SHAPE spending and durable
release/leg checkpoints across reboots. A crash between physical separation
and its proof holds for inspection rather than guessing or releasing twice.
Bad separator kicks are recorded as failed native placements. At completion,
review both vessels' map orbits and radio links; two dwell relays alone do
not establish guaranteed continuous coverage of all Kerbin, nor does this
profile optimize geographic LAN or relative mean anomaly.

For independent launches instead, use `kerbin_molniya_north` and
`kerbin_molniya_south`. Each reaches its orbit and stops in SCIENCE_OPS for
operator review without releasing any payload. The one-launch deployment
and finite-burn accuracy still require native flight testing.

### Espoir Mun and Minmus relay tripacks

Each profile launches one carrier with three separate, passive relay payloads.
It captures and shapes an equatorial circular orbit, releases the first relay,
then lowers the carrier into a2:3-period phasing orbit and circularizes again.
Repeating places the relays roughly120degrees apart. The carrier supplies all
four main deployment burns and remains in safe orbit afterward. It is not
counted as one of the three payloads and is not automatically discarded.
These figures are deployment costs AFTER reaching the relay orbit; transfer,
capture, shaping, precision trims and reserve must also fit.

| Profile | Final altitude | Carrier phasing Pe | Ring period | Ideal local continuous latitude band |
|---|---:|---:|---:|---:|
| `mun_relay_tripack` |1000km |431.5km |8h59m |approximately±70degrees |
| `minmus_relay_tripack` |500km |234.7km |17h24m |approximately±78degrees |

The latitude limits assume equally spaced circular relays and a flat horizon.
A5degree elevation margin reduces them to about±60/±67degrees. These starter
rings cover broad far-side regions, not the poles or every possible terrain
and inter-body occultation. Polar coverage can be added later. Period matching
limits drift but does not prove perpetual coverage; inspect the constellation
after a long warp. Deployment does not add either body to
`LANDING_RELAY_BODIES` or waive the shared landing radio policy automatically.

Build each relay as an independent CHILD branch of its own separator:

- Tag the three separators `relay_1`, `relay_2`, `relay_3`; keep the carrier CPU
  and engine on the parent side. Nested/stacked relay branches are rejected.
- Disable staging on these separators in the VAB. Only the tagged release
  event fires them. Use very low ejection force; a tangential kick changes
  the orbital period. Radial mounts around the carrier's forward axis let
  its prograde release attitude put the kick perpendicular to velocity.
- Fit each payload with a probe core, one **HG-20 relay antenna**, at least
  **200EC** battery capacity (at least80% charged), and **six fixed solar
  panels facing the six different directions**. No engine or kOS processor
  is required on the payload. The carrier needs its own power and antenna.
  The six-panel count is checked; the mounting directions still need VAB
  inspection. Nominal eclipses are about29min at the Mun and36min at Minmus.
- Antenna/panel tags are unnecessary: the payload branch is discovered.
  HG-20/HG-5/stock RA relay names are recognized; `RELAY_ANTENNA_PARTS` can
  explicitly list other known relay parts. A DTS-J1 is DIRECT and cannot
  replace the HG-20. Antennas and deployable panels are activated before
  release; HG-20 deployment must expose its native Retract event.

One HG-20 per payload readily spans these local rings and the Kerbin link.
Clients need an external antenna: a Communotron16 or DTS-J1 suffices at these
altitudes; the probe core's tiny internal antenna alone does not. Relays can
be passive, but batteries/solar still need to sustain their own probe cores.

At an idle1x prompt after selecting the mission, run the read-only inventory
check before committing the launch. It also works in parking orbit:

```ks
RUNPATH("0:/cmd/relaycheck.ks").
```

The report is written directly to
`0:/logs/archive/_diagnostics/relaycheck_<craft>_<UT>.log`. Deployment also
checks every remaining payload before releasing any. It refuses foreign or
interrupted maneuvers, validates physical separation and measures each
released vessel's orbit before recording success. Later payload periods
must match the first within2s at the Mun /5s at Minmus; bounded carrier trims
use the existing executor with tighter residuals and automatic staging off.
A bad period or an interruption between separation and its proof holds for
review; it never fires another separator to guess its way forward.

Phasing waits install their own KAC alarm before solar work, remain resident
and resume by the clock even without KAC. Automatic warp stays disabled.
Reboot preserves the return epoch; if it misses an apsis, three extra phasing
orbits retain the intended spacing instead of adding one wrong lap. Existing
nodes are preserved for explicit recovery. Deployment ledgers are bound to
the mission/launch/body/config; old or foreign ledgers require review.
Native release impulses, fine-trim accuracy, hardware field/event availability,
power endurance and long-term spacing still need flight validation.

## Tagged parts (VAB)

| Tag | Purpose |
|---|---|
| `main_fairing` | Fairing jettisoned by FAIR |
| `probe_decoupler`, `probe_chute` | Probe payload release |
| `scansat_decoupler` | Mapper release |
| `landing_assist_decoupler` | Legacy label only; current vacuum landing uses staging order |
| `relay_1`, `relay_2`, ... | Individual relay decouplers |
| `chute_main` | Abort parachute |
| `steering_gear` | Aircraft/drone nosewheel power steering |
| `descent_fairing`, `descent_decoupler`, `descent_chutes` | Kerbin-return descent hardware |

## Mod dependencies

**kOS**, **MechJeb** (ascent), **Trajectories** (impact prediction),
**KerbalEngineer** (burn times), **Kerbal Alarm Clock** (warp-stop alarms),
**SCANsat** (optional mapping), **Waypoint Manager** (target selection for
planes/drones/landings). SimpleJSON is only needed to run the one-time legacy
state converter.

## Development

- To restore MechJeb features on the Deck, quit KSP or return to its main
  menu. From the KSP installation directory, preview the changes with
  `python3 Ships/Script/scripts/unlock_mechjeb.py "saves/<career>/persistent.sfs"`.
  Add `--apply` to back up the original in the career's `Backup` directory
  and replace the save. The script changes only saved MechJeb module
  requirements. It leaves research, funds, plugin history and autopilot
  settings alone. To roll back, quit KSP and copy the printed backup over
  `persistent.sfs`. This also rolls back any play since the backup.
  Use `--future --apply` to also install
  `GameData/MechJebUnlocked/ZZZ-LocalUnlock.cfg` for new builds in **every**
  career. Restart KSP after installing or removing it. If reverting, remove
  the generated folder too if otherwise empty, since its name activates a
  MechJeb patch.
- `python3 -B scripts/ksp_snapshot.py` — create a private full-game `.tar.gz`
  snapshot locally, plus SHA-256 checksum and embedded mod/source manifest.
  Save and quit KSP first. For the Deck installation and separate kOS repo:

  ```bash
  python3 -B "$HOME/code/kos_programs/scripts/ksp_snapshot.py" \
    --game "$HOME/Kerbal Space Program" \
    --archive-root "$HOME/code/kos_programs"
  ```

  Output defaults to `$HOME/ksp-snapshots/ksp-<UTC>.tar.gz`. It preserves the
  full installed game build, GameData (including manually changed mods),
  saves and their onboard kOS state, Ships, settings and optional kOS archive.
  kOS archive symlinks become real files so the copy stands on its own.
  Logs, git metadata, CKAN download caches and regenerable ModuleManager
  caches are omitted. It refuses overwrite, insufficient space, unexpected
  external links, and detected source-file changes; `--allow-running` is an
  explicit non-atomic live-copy option. It saves disk state, not unsaved play.
  Copy the `.tar.gz` and `.sha256` yourself, verify with `shasum -a 256 -c
  <filename>.sha256`, then extract into a fresh directory. Keep the source
  copy as a backup. The captured Windows build still needs your chosen
  Windows runtime on the Mac; Proton/Wine prefixes and Steam credentials
  are not included. Parallax's published Mac setup uses
  [CrossOver](https://github.com/Gameslinx/Parallax-Continued#installation-instructions---mac).
  This script has no SSH, install, launch, settings-change or restore action;
  only small synthetic fixtures were captured while developing it.
- Run `scripts/deck-update` after `git push origin main`. This no-argument
  command fast-forwards the Deck's clean tracked checkout to the exact
  published commit and verifies the KSP archive points there. Local Deck
  changes, divergence or a different upstream stop the update. It leaves
  saves, running cores and onboard caches alone. Use the literal command
  each time so a saved approval can be reused.
- `scripts/deck-diagnostics status` — read-only Steam Deck memory, GPU counters
  and process states. The fixed wrapper also supports `crash --boot previous`
  (or `current`), `logs --craft RO9 --count 12`, and
  `fetch RO9_4214328/boot_011_core.log`. Run
  `scripts/deck-diagnostics lander --craft Espoir-Minmus-Lander2` (alias
  `vessel`) for the newest matching persistent save by exact vessel name.
  It reports saved UT, mission, phase and attached separator tags. The JSON
  includes orbit, parts, resources, selected kOS state and mission overrides.
  This reads a saved snapshot and cannot verify live staging or crossfeed.
  Use these read-only subcommands for follow-up analysis under the same
  approved prefix. Run each directly from the repository root.

  | Command | Local report |
  | --- | --- |
  | `scripts/deck-diagnostics save` | Private copy of the newest career's complete `persistent.sfs` (128 MiB limit). Reuse it locally for science, contracts and fleet comparisons. |
  | `scripts/deck-diagnostics craft` | VAB and SPH design names from that career |
  | `scripts/deck-diagnostics craft --craft Espoir-Duna-Surveyor1` | Matching editor designs by filename without the extension |
  | `scripts/deck-diagnostics flights --craft Espoir-Ike --count 3` | Last 64 KiB of each of three recent boot logs per matching flight. Accepts 1–10 logs per flight and up to 24 flights. |
  | `scripts/deck-diagnostics part restock-engine-torch` | Installed part definition from the ModuleManager cache, including engine curves |

  The full save may contain private mission data. Keep it out of Git.
  Each run saves a new private report
  directory under `/tmp/ksp-deck-*`; stdout prints its path. Crash journals
  keep up to20,000 kernel lines; game logs keep256KiB tails and fetched flight
  logs keep2MiB tails, with truncation marked in `report.json`.
  Approve the exact absolute wrapper prefix once to reuse it for these
  diagnostics. There is no arbitrary-command, sudo, settings, reboot or
  flight-control action. SSH uses the existing key and pinned host identity;
  update `HOST` if the Deck address changes. SSH checks the trusted
  `steamdeck` alias in `~/.ssh/known_hosts`. Enroll host keys separately.
  Reports contain machine/flight logs; inspect them before sharing publicly.
- `make check` — routine repository contracts and source-driven numerical/control
  fixtures (Python 3 + NumPy; does not run kOS or KSP). Individual routine
  check calls target under one second; a file can contain several calls.
  Runs up to four isolated check processes; `make check CHECK_JOBS=1` runs
  serially. Verified passes are reused only while their observed inputs and
  Python/environment context are unchanged; cached files are labelled. Changed,
  uncertain or failed checks execute again. Cache files live in ignored
  `.cache/checks`; no live fixture values or flight state are cached.
  Output stays in file order and every failure is reported.
- `make check-full` — fresh routine and slow checks, ignoring cached passes.
- `make check-slow` — explicitly run the full finite-burn predictor/independent
  Heun comparison, which still exceeds one second after optimization.
- `make check-all` — routine and slow checks together.
- `make check-times` — run all checks serially and list the slowest files and
  individual calls, avoiding contention in the measurements. For machine-readable results:
  `python3 -B scripts/run_checks.py --suite all --jobs 1 --timings --json /tmp/kos-check-times.json`.
  See [check performance](docs/CHECK_PERFORMANCE.md) for measurements and scope.
- `make audit` — phase/dependency coverage and source-token counts by band,
  including warnings for guarded but unavailable handlers.
- [Codebase audit](docs/CODEBASE_AUDIT.md) — findings, repairs, remaining
  functional gaps, and flight validation priorities.
- `make watch-sync` — safe auto-pull loop for live sim iteration (ff-only,
  dirty-tree aware).
- `make release-version TAG=kos-YYYYMMDD-N` — stamp `VERSION` (printed in
  logs as `CODE version=...`), commit, tag, push.
- Code reaches the game only through this repo (the archive folder syncs
  from it), so **commit and push when a change is ready to fly**.
