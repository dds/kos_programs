# Flight software worklist

Reviewed 2027-01-02. Keep open work and the latest comparison flight here.
The [previous flight log](docs/TASKS_ARCHIVE_2026-12-20.md) preserves the
original investigations, completed changes and superseded plans. Use the
[README](README.md) for current commands.

## Next flight opportunities

- [ ] **Kerbin launch circularization** — Test uncrewed with a linked boot.
  Verify `kosCircularization=True`, fairing clearance, one visible prograde
  node at Ap, the T−60 ignition alarm when there is time, and no MechJeb
  restart on staging. Check actual Pe/Ap and zero throttle before XING.
  Compare 85 km Espoir and 105 km 4A1 flights. On a separate test, reboot
  during coast and verify PARK reuses the unflown node.

- [ ] **Minmus hop approach** — 4A1 Lander 3.2 boots 025 and 030 accepted
  predicted misses of 712 and 732 m on downhill hops. Boot 031 went
  straight to approach 898 m short and spent 117 s and 71.5 m/s there,
  touching down 2.4 m from the waypoint. On the next comparable leg,
  verify `impactTolerance=100`, cutoff reason, `bestDist`, `lastDist`,
  post-brake distance and total fuel through touchdown. Check whether
  the apex limit binds first. For a safe closing handoff inside 750 m
  look for `hop closing within stopping limits` (boot 021 baseline).

- [ ] **4A1 northern Tundra** — 3.11 completed the contract and returned
  to 109 × 111 km. Boot 016 rejected grade 0.213 and accepted a 7.09 km
  predicted miss by moving the burn one second earlier. The old code
  separated at 100.45 km, with entry at 2,218.7 m/s surface-relative.
  On the next uncrewed flight, verify the 53/50.5 km release decision,
  sideways clearance, heating and chute deployment. Compare touchdown
  with the forecast.

- [ ] **4A1 Mun Lander 3.7** — Boot 012 used 64 trials on three quarter-orbit
  turns. The best impact led the site by 6,657 m with 8 m cross-track error.
  The shorter same-pass retry reached powered validation on simulated terrain.
  Check for `leadSec=333.6` after `leadSec=600.5` on the 12 km orbit, then
  verify the live powered forecast and preburn revalidation.

- [ ] **4A1 Minmus Lander 3.9** — First 15.151 km hop landed 4 m from
  Lewell's Pit with 1,736.5 m/s remaining. Boots 031 and 033 repeated that
  site and skipped ignition. Boot 034 stopped at the former 24 km limit.
  Test Mauney's Defeat (34.136 km) from HOP_REVIEW. Compare steering bias,
  predicted burn, Trajectories cutoff and touchdown against the simulated
  flat route. Verify the original return plan after the next touchdown.

- [ ] **Early Mun capture** — 4A1-Mun-Lander2.2 boot 011 lost alignment
  twice. Thrust resumed at 61.9° and the independent impulse limit stopped
  the 171.79 m/s burn with 33.20 m/s residual. The achieved 16.58 × 935.09 km
  orbit was bound. Boot 012 scheduled a separate 2.18 m/s SHAPE correction.
  Test immediate pause and strict 5° reacquisition on the next uncrewed flight.
- [ ] **Minmus return via Mun** — Test the [ESCAPE comparison](README.md#minmus-return-via-the-mun)
  uncrewed. Log direct and assisted costs, predicted and actual Mun Pe,
  each SOI alarm, post-flyby correction cost and Kerbin entry Pe.

- [ ] **4A1 Kerbin checkout** — Fly with one Kerbal. Confirm contract credit
  above 1,500 km, the direct apoapsis burn, predicted KSC miss, Onion separation
  in vacuum, entry speeds at 70 km and actual touchdown coordinates.
  On an uncrewed Tundra return, reboot during a scheduled departure burn wait.
  Check for `scheduled-unflown`, one budget charge and the next orbit check.
  The 3.11 source replay covers the 28.842 and 701.097 m/s maneuvers.
- [ ] **4A qualification** — Run the [moon flight tests](README.md#4a-lander-qualification)
  uncrewed on 4A1. Parking reached 84.894 × 85.106 km at UT 7506531.
  Record stage 3 Torch delta-v, verify tagged stage 2 separation and Pug
  ignition, then fly [moon science and return](README.md#4a1-moon-science-and-return)
  uncrewed. Minmus Lander1 reached DONE with the original test profile.
  Verify `cmd/home.ks` starts science there, then check collection and return.
  On 3.2, confirm `RETURN_SETUP` and `SAMPLE_ENTRY` proceed after transmitting
  the Midlands EVA report and check fresh rack readings reach the capsule.
  Confirm the actual 4A2 Pea layout. Test pod separation, power, heating
  and chute sequencing independently before flying with crew.

- [ ] **Surface review menu** — On an Espoir sample return, try **3** and
  `REBOOT.`, then **2** with a local waypoint. Confirm a fresh science
  timer after the hop and choose **1** to start return setup.

- [x] **4A1-Minmus-Lander2** — The [native Mun trace](README.md#verify-a-mun-flyby-in-the-map)
  at UT 7780589 confirmed a 288.609 km Mun flyby and a 14.868 km Minmus
  Pe at 90.019°. The fixed-UT reference reduced apparent departure motion
  from 576.6 m to 14.4 m. Five temporary nodes, all removed, no burn.
- [x] **Minmus XING comparison** — [Operator route choice](README.md#minmus-departure-menu)
  for 4A1, 4A2 and Espoir polar missions. Saved-orbit replay covers
  approval, edited nodes, reboot, SOI alarms and BPLANE handoff with
  simulated controls and clock.
- [x] **Lander2 XING handoff** — Boots 011 and 012 held after option 2.
  At UT 7782629 the replacement node readback differed by 0.01157 m/s.
  Keep the approved solver's winning node and check its settled vector
  in the same frame. At UT 7782694.3 the retained 863.66 m/s node
  differed by 0.00059 m/s and predicted 97.02 m/s capture. Departure
  and actual SOI transitions still need flight confirmation.
- [ ] **First assisted flight** — Quicksave an uncrewed LKO test, choose
  2, compare the fresh direct estimate with actual departure, corrections
  and capture. Record the two `exitGapDv` measurements, Mun Pe and the
  BPLANE outcome. Check reserve and both SOI alarms in KSP.
- [ ] **Relay coverage** — Confirm `requireKerbin=0` at a far-side Mun or
  Minmus site in AUTO. Check actual signal at the LAND_ASSIST reboot.

- [ ] **Mun capture** — C1.10 boot 008 stopped at escape speed after
  43.13 of 271.08 m/s. Manual capture restored an 11.7 × 1,639.5 km
  orbit. Check the next capture for `bridgeUt`, recovered live residual,
  final Pe/Ap and confirmed cutoff. The recorded spike has fixture coverage.

- [ ] **Mun Arch** — C1.10 boot 024 missed the 5° light floor at 4.86°.
  C1.12 boot 015 needed more turn authority to retime the daylight pass.
  Check the speed-compensated turn and 80 m/s normal limit against live
  terrain, powered capture, arrival reserve and preburn revalidation. The
  synthetic replay reaches powered validation but cannot verify shadows.

- [ ] **Espoir scanner pairs** — C1 reached Mun transfer. Confirm only A
  opens antennas and panels in ANTS. Check B's zero-force release, the
  60 s clearance timer, 100 m and terminal Space shortcuts, and both
  relays' solar aim. Start scanners manually after clearance and verify
  their settings survive low charge, recharge and reboot. Check second
  LAN, carrier link, cached release command and disposal Pe.

- [ ] **Operational parking trim** — C1.3 recovered XING, captured and
  reached LANDING_REVIEW with 2,886.5 m/s. At UT 6537913.7 the 0.887 m/s
  trim had grown to 1.101 m/s before ignition. After the watchdog hold
  and manual retry, SHAPE and LAND_PREP accepted 14.671 × 15.189 km at
  90.33° without another burn. Check the next comparable trim for
  `ignitionDrift`, `planned-parking-trim` and `parkingTrim=True`.
- [ ] **XING** — On a test save verify a pre-ignition Abort preserves the
  node, cancels the burn alarm and leaves the departure unflown.
- [ ] **Espoir science flight checks** — After a linked reboot, verify that
  Moho A1 gives the low-space alarm without spending an experiment and B1/B2
  retain tagged readings in the ScienceBox without transmitting. On Duna
  and Ike, verify that untouched Goo and Science Jr. remain available at
  the ten-minute surface review. Check SCANsat coverage independently.
- [ ] **Moho B1** — Boot 020 exited Moho at UT 8721151.8 with seven
  verified readings. The tagged materials study ran high and a solar
  pressure reading remained on the rack. Confirm the linked reboot collects
  the eighth record, reports `missedLow=1/2` and reaches `SOLAR_RETURN`.
  Compare the live quote with the 877.4 m/s estimate through Kerbin capture.
- [ ] **Moho B2** — Check the live encounter at the flyby review, four
  Kerbin days (86,400 s) before SOI entry. Check the actual alarm against
  the current patch. Earlier estimate was UT 8637371. Compare the unchanged
  trajectory with the best direct return and the Eve preview. Record outgoing
  solar orbit, Pe, total cost through Kerbin capture, science and capsule status.
  Boot 008 restored a flyby at 82.271 km Pe for 11.906 m/s. A saved-orbit
  estimate of 838 m/s for a direct return excludes the 60 m/s reserve and
  still needs confirmation in KSP. After Moho exit decline the direct
  plan and run `RUNPATH("0:/cmd/evecheck.ks").` before authorizing return.
  Save the native patch trace and verify the temporary node is gone.
- [ ] **Espoir-Ike-Surveyor1 and 2** — Surveyor1 flew the 154.95 m/s
  transfer. Boot 029 held at the elliptic Ike encounter. Source tests using
  the UT 9584657 snapshot cover 69.724 km Pe, capture and the polar turn.
  Boot 032 scheduled 113.56 m/s to 70 km. Boot 033 expected 90 km after
  SOI entry. Boot 035 resumed that node. Verify no exit remains and SHAPE
  reaches 70 × 90 km polar under the 450 m/s cap. New plans aim for 90 km Ap.
  Surveyor2 boot 028 captured at Duna with 644.65 m/s into 82.7 × 1,601 km
  and advanced to IKE_SETUP. Boot 035 held with Ike Pe 69.808 km and
  inclination 90.212°. Boot 036 reached Ike after manual phase advance and
  planned 210.88 m/s for 69.8 × 90 km. Both skipped trims pass in replay.
  Verify actual capture, then confirm automatic `below-minimum-safe-handoff`
  and the SOI alarm on the next comparable arrival.
- [ ] **Espoir-Ike-Lander3** — Boot 023 captured at Duna (94.2 × 1,601 km)
  and 027 completed the Ike transfer. Boot 028 held on an elliptic approach
  (24.69 km Pe, 148.59°). Source replay with modeled exit timing passes.
  Verify `STATS bplane temporary-capture` at both checkpoints, Ike capture,
  polar turn and the 700 m/s reserve before landing review.
- [x] **Espoir-Ike-Lander1 descent** — Boots 044–047, flight 9325123.
  Sun 51.84°, Kerbin 29.13°. First ignition 0.6 s after prediction,
  tagged stage 1 → 0 release at 4,992 m, second burn at 2,770 m.
  Braking ended 47 m out. Approach took 12 s and 23.1 m/s. Touchdown
  missed by 9.9 m with zero target shift and 871.4 m/s left. Roof panel
  produced 0.147 EC/s near contact. Charge rose 70.6% → 76.7% over 91 s
  on the surface. Boot 047 set the manual science alarm.
- [ ] **Espoir-Ike-Lander2** — From 25 km polar parking, verify the
  separator tag with `cmd/taglander`, site and cache with `cmd/landsite`.
  Compare predicted and actual second ignition heights. Lander1 fired
  885 m lower than the 3,655 m forecast and paused for alignment for
  3.2 s at 678 m. Check stopping margin before changing guidance.
- [ ] **Ike hop** — Lander1 boot 049 set both Spiders to 70.27% during
  the 15.69 km hop attempt. Liftoff occurred after kOS lost control.
  Test a short flat hop on Lander2 with option 2 and Y after manual
  science. Verify 100% limits, actual thrust and guided liftoff within
  two seconds, then throttle regulation throughout the climb.
  Check the 100 m waypoint tolerance, 100 + 180 m/s
  reserves, fresh charge and visibility checks, cached LAND_ASSIST,
  actual miss, and the next science alarm and menu. Option 1 ends on Ike.
- [ ] **Espoir-Duna-Lander1 and 2** — Replay accepts the skipped 0.2232 m/s
  trim at 74.95 km and 88.68° (boot 023) and 0.0972 m/s at 68.749 km and
  89.457° (boot 030). Verify `below-minimum-safe-handoff`, SOI alarm and
  COAST_2HALF in flight. Compare powered capture against 718 and 894 m/s
  respectively, then verify SHAPE reaches 70 km polar within 0.5°.
- [x] **Espoir-Duna-Surveyor1** captured for 887.1 m/s and finished
  mapping in a 70.1 × 90.1 km polar orbit.
- [ ] **Duna high polar retask** — Verify the raise from apoapsis, Ike
  clearance, LAN turn and final orbit against the contract. Compare actual
  expenditure with the 539 m/s impulsive estimate. Surveyor1 flight 5026703
  scheduled the raise on boot 046 and held on 047–048. Boot 049 replanned
  and vetoed ignition after 0.0059 m/s of live drift with unchanged axes.
  Verify that unflown cancellation restores the 368.07 m/s ledger and
  the replacement burn passes the updated ignition check.
- [ ] **Duna fleet** — Refresh idle probes with a linked reboot. Monitor the
  [first 40 km trial](README.md#espoir-duna-pass-trials) on one surveyor.
  Treat a small or zero fuel saving as a useful measurement. Keep the
  no-drag fuel budget and require separate approval for each pass.
  Preserve the pass report even if the measured loss is too small to
  infer a ballistic coefficient.
  Compare drag, peak pressure, attitude, Ap and actual trim fuel with direct
  capture before choosing a depth for the next probe. Verify a lander's
  stage, chutes and reserve at LANDING_REVIEW and check the terminal log.
  Ike Lander2 took the direct fallback after slot 3 found no candidate
  at UT 9090683. On another flight compare an offered flyby with the
  actual arrival.
  For an Ike flyby followed by a Duna trial, confirm a fresh approval stop
  after Ike exit. Monitor stage and total reserves through capture.
  Review the archived assistmcc diagnostic and confirm that the existing
  plan, maneuver nodes and arrival alarms survive the preview. The departure
  test at UT 5028809 came no closer than 18.85 Ike SOI radii in 62 probes.
  Ike Surveyor1 later reached 1.016 SOI radii on the initial estimate.
  Compare its next guided search with the 11 terminal patches that
  missed the required orbit. Keep the armed 40 km trial separate.
- [ ] **Kerbin point return** — Flight-test KSC_DEORBIT from a low stable
  orbit with Trajectories, chutes and active-stage fuel. Check the stay alarm,
  impact prediction, burn cutoff, reboot recovery and handoff to DESCENT.
  Compare actual splashdown with the last valid prediction.
- [ ] **C1 thermal survival** — Mun C1.11 lost its OKTO to overheating
  after 416 m/s of braking, 43.87 km Pe and release at 57.94 km at
  2,705 m/s. C1.15 landed after 437.9 m/s of braking and release at
  49.48 km, but legs and the Science Jr. exploded before separation.
  Test 53/50.5 km release with the 30° turn on Espoir and uncrewed 4A1.
  Check F3, offsetDeg, core temperature and spent stack clearance.
- [ ] **4A1 capsule targeting** — Flight-test the optional eight-orbit
  departure search, MCC and pre-assist Trajectories check. Compare
  `STATS capsule-target` against actual touchdown and record the braking
  impulse, release speed and water prediction. Flights 7778653 and 7977797
  traveled 779 and 770 km downrange. Prioritize a lower-fuel Mun return
  and a fast release at 53 km for independent calibration.
- [ ] **Espoir C1 capsule targeting** — Capture complete pre-assist, release and
  touchdown records on Mun and Minmus returns. Run `scripts/deck-diagnostics entries`
  and test `cmd/entrycheck.ks` offsets on independent flights. C1.8 splashed
  1,059.1 km from KSC and Minmus C1.4 landed 910.9 km away. Neither recovery
  distance includes a bearing. Compare the new ballistic Pe estimate in
  `STATS return-escape KSC` with touchdown before ranking by predicted
  landing error or preferring open water. Verify any
  optional correction in Kerbin SOI before the assist and protect the Pe
  corridor, fuel reserve and release guards.

## Development priorities

1. **Duna → Ike and Ike → Duna capture.** Flight-test the three-axis
   search on Ike Surveyor1 and the later cruise alarms near 75% and 90%.
   Check the separate SOI alarm. Test a declined offer first, then verify
   ignition checks, ASSIST_COAST and actual capture cost on a qualifying
   flight. Compare the post-drag Ike transfer cost with a vacuum flyby.
2. **Moho → Eve → Kerbin.** The shared finite flyby solver, approval,
   alarms and coast checks have simulation coverage. Check the first
   live evecheck before using `RUNPATH("0:/cmd/evereturn.ks").` on a
   qualifying flight. B2 replay favors direct. A later synthetic trial
   reached 99.97 km Kerbin Pe but needed about 3,131 m/s through capture.
   Record actual Eve clearance and verify the Kerbin handoff.
3. **Ascent and return.** Compare direct departure with parking insertion
   using measured stage thrust, burn timing and fuel. Preserve return and
   entry reserves. Check manual-warp midpoint health during waitForSOI.
4. **Reliability.** Exercise phase persistence under low disk space and
   interrupted writes, profile overrides after reboot and offline band
   transitions. Report unavailable providers before loss of link. Preserve
   the operator's choice to allow deorbit without a complete offline cache.
5. **Orbit targeting.** Check equatorial contract apsidal direction against
   LAN and argument of periapsis near both 0° and 180° inclination. Compare
   Moho prelaunch windows with the actual XING solution and B1 corridor.
6. **Jool and Eve aerobraking.** Reuse Duna's pass measurements, operator
   review and periapsis recovery workflow. Derive separate approach limits
   for each body and vehicle using the live atmosphere and arrival speed.
   Add thermal telemetry, check the planned exit and recovery burn against
   intervening moon encounters, and validate with an uncrewed trial before
   budgeting any drag savings. Keep vacuum flyby approvals independent.

## Flight validation

- [x] MechJeb Ascent Guidance restored. After restart, all 1,249 configured
  tech gates used `start`. Espoir-Minmus-Lander-C1 recorded launch at
  UT 6828161.0. See README Development for the reusable save repair.
- [x] C1.8 had 63,189 bytes free in LAND_DEORBIT. C1.9 had 169,613
  in LANDING_REVIEW and 62,580 in LAND_DEORBIT before the diversion split.
- [ ] Check the next linked fixed-site LAND_DEORBIT for about 69,500
  bytes free and no skipped copies. Verify offline LAND_ASSIST, surface
  PRELAUNCH, LAUNCH, PARK and RETURN_SETUP. Also check a flexible-site
  landing retains `landing_divert` and a Kerbin atmospheric ascent works.
- [x] Mun C1.5 released `lander_decoupler` at UT 6811905.1, resumed on
  stage 1 and touched down 3.9 m from target with 1,563.7 m/s remaining.
- [ ] Verify C1.5 resumes `LAUNCH` from the Mun without binding MechJeb
  `StagingRules`. Check stage 1 stays active through parking and the
  stage 0 return separator stays attached.

- [ ] On the held Mun flight, switch active waypoints and repeat
  `landsite.ks` with a radius from `LAND_DEORBIT`. Check the search center.
  Compare `landlight` status before reboot with the new deorbit coordinates
  and check that the saved radio and return settings survive.

- [ ] Compare second-burn lateral targeting with Mun C1.1 (149.7 m at
  brake completion, 27.8 s and 59.9 m/s in approach, 14.3 m at touchdown).
  Check vertical stopping margin, transfer release, flare and solar roll.
  Repeat on Minmus against Lander7's 267 s approach. Keep fixed waypoints
  locked and restrict diversions to missions that allow them.
- [ ] Verify stable touchdown after warp, science box retention through
  release, no transmission of protected records and explicit rendezvous
  target selection. Check solar cache reuse after four panels become two.
- [x] Verified assisted 49.5 km separation on Mun C1.6 and C1.8 and
  Minmus C1.4. They released at 49.46–49.48 km at 2,534, 2,596 and 2,139 m/s
  respectively and reached the surface.
- [ ] Verify fast 58 km release above 2,700 m/s. C1.5 flew the previous
  passive 45/56 km plan. At UT 6847000.6
  separation was confirmed at 55.90 km and 3,064 m/s. The separator was
  already at 100%. The Science Jr. exploded just before shield collision
  warnings and core loss. Cause unconfirmed. Test the assist before changing
  the separation angle. The C1.5 replay in `check_aerobrake_assist.py`
  estimates 521 m/s applied and 2,622 m/s at 58 km without drag. Check the
  real airspeed and clearance, especially on the slower release branch.
  For assisted high entries check Pe repair, 10 m/s
  reserve and a fresh KAC alarm after each skip out of the atmosphere.
- [ ] Repeat a 15 km polar relaunch with `cmd/orbit.ks` in low mode and
  a second waypoint via `cmd/visit.ks`. Check the 500 m/s SHAPE reserve.
- [ ] Flight-test the uphill hop fix on a fresh Minmus leg. C1.2 settled
  2,213 m short after the old 1.3 km peak for a 2,513 m site. Compare
  `STATS hop setup`, cutoff Ap, ascent clearance, any recovery climb,
  approach impulse and touchdown miss. Repeat with an intermediate ridge
  and a flat hop. C1.7 to Lenbal's Flat (18.224 km) can test the extended
  range gate and nearby terrain search. Check the offset, predicted burn
  time, actual Trajectories cutoff and remaining fuel at touchdown. Test
  the 50 km Minmus limit on clear terrain before using it in hills.
- [ ] Rehearse [rendezvous and docking](docs/RENDEZVOUS.md) in LKO before
  the Minmus surface departure test. Verify tagged ports, closure, abort,
  undocking and retreat with both cores awake.
- [ ] Validate relay spacing, mapping coverage at varied altitude and
  independent KAC alarms when several probes approach together.
- [ ] Compare Deck memory pressure and actual shadow allocation in matched
  scenes after the Parallax upgrade. Keep the existing graphics baseline
  until the measurements identify a worthwhile change.
