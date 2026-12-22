# CLAUDE.md

Komptroller is kOS (KerbalScript) mission automation for Kerbal Space Program.
`README.md` is the operator manual — architecture, vehicles, mission profiles,
commands. This file is what you need to *work on the code* without breaking a
mission.

`TASKS.md` tracks current work, queued changes and outstanding flight checks.
Read it when resuming and update it when work is added, completed or blocked;
distinguish source-test results from native mission validation.

2026-11-01 Minmus landing handoff: lander_decoupler was already the role,
but both Espoir Minmus lander profiles blanked its setting. They now use it
with LANDING_RELEASE_AFTER_BRAKE1. Same-stage/same-DECOUPLEDIN/Isp/mixture engine
pairs share one propellant budget and summed thrust; explicit floors and tagged
return boundaries remain authoritative. Post-main-brake release requires
physical cutoff, retained CPU/legs, safe whole-slot audit, flare clearance and
existing fuel reserve. Orbital prediction includes unused-fuel/dry-mass disposal
and the weak-stage flare gate. Predictor midpoint coast evaluation must not
erase an initial powered step at a discontinuous brake/coast boundary: hold
that command for the step, as the live controller does between ticks.
Fixed terrain checks never move a waypoint. Fit/admit the POWERED surface
footprint in both axes; ballistic cross-track alone hid a2.2km powered miss.
Landing success rejects loss of initially present legs/core; keep descent
control active before touchdown. science_surface and solar share the small
power provider (no landed steering dependency). Two-second existing control
rows mirror through KUNIVERSE:DEBUGLOG to local Unity Player.log when
LANDING_DEBUG_TRACE>0, not to the archive during thrust.115 routine files pass;
source/independent flat-terrain integration is not native separation, terrain,
attitude or flare validation. The lost flight has no usable save/final archive
tail; don't assert its precise ignition/crash cause. See TASKS for evidence.

2026-11-01 rendezvous: current Kerbin surveyor experiment cancelled (opposite
orbital directions); leave mapping missions alone. Manual cmd/rendezvous and
cmd/docktest workflow is in docs/RENDEZVOUS.md. RDV now uses bounded Lambert
shortlisting plus native propagation, both departure/matching fuel, numeric
same-epoch parent-relative velocity and measured native node axes. No blind
node deletion/retry after executor failure. MATCH is a150m review stand-off,
not docking: direct pulses have independent live throttle checks and a durable
rendezvous_active interruption flag. Tagged docking_port wins over bow
fallback; ambiguous/wrong tags refuse. Bow bounds never prove collision/contact;
real docking requires reciprocal PARTNER. Zero-throttle hold/align only; no
contact translation or pushing deorbit implemented/armed. Both cores can run
resident scripts within2km, target hold allows background CPU, expiry KAC+clock.
Native compilation, APIs, finite-burn/turn performance and close operations
remain unverified. Source fixtures supplement, never certify, those tests.
All114 routine check files pass; final2.62s with105 verified cached/9 executed
(earlier cold21.31s). New direct check~0.3s; report in
/tmp/kos-rendezvous-general-final-20261101.log. Structural0 errors, existing
missing KSC_DEORBIT binding warning unchanged. No remote maneuver/deployment.

2026-10-30 first native assist preview5016249: original departure1063.91m/s
predicts Duna Pe19,908km, ENTRY goal2–8km. Old reference gate stopped before
search because XING deliberately leaves final entry targeting to BPLANE.
User restarts with conic patch limit5 (read-only settings had3).
Fix: XING/ENTRY safe planetary passage may establish a departure-only LOWER
baseline; future MCC cost is unpriced/nonnegative. It does not validate the
original node's final entry. Same native geometry guards extracted into
assistTrace; no complete-goal COST on a trace or persisted native PATCH.
assistEvaluate still proves every candidate's whole route and terminal entry.
Other reference contexts stay strict. Measured DELTAV is authoritative (the
logged PRN norm differs0.00436m/s). Schema2 compact literals, direct-source,
CAREER():PATCHLIMIT (read-only, not CONFIG:PATCHLIMIT), open-hyperbolic-tail
warning; never changes game prediction settings. All88 routine files pass
262.67s; new regressions0.375/0.718s, structural0 errors/legacy KSC_DEORBIT
warning unchanged. Results:/tmp/kos-assist-entry-prefix-20261030.json and.log.
Manual only; native corrected search remains unverified.
TASKS records diagnostic/boot paths and queued longer-lead MCC preview issue.

2026-10-30 latest fleet policy: all5 remaining Espoir profiles explicitly set
COAST_AUTO_WARP=0; generated Ike settings also carry0 through normal setup and
assist handoff. KAC alarms/clock waits unchanged. Removed dedicated ike_impactor
profile; retain ike_lander as the surface mission with existing landing/science
guards. Shared SCIENCE_IMPACT is retained. Existing fleet/assist/preview/wait
checks pass; all88 routine files pass136.62s,0 structural errors and the
unchanged KSC_DEORBIT warning. Results:/tmp/kos-espoir-fleet-policy-20261030.json
and.log. No bootstrap/runtime code change.
Older six-profile notes below describe the pre-removal fleet.

2026-10-30 manual search request: commit/push assist acquisition as a MANUAL
command for Deck testing; do not integrate new search into flight phases.
cmd/assistsearch.ks uses one existing unflown node, selected profile + runtime
overrides, and archive-only assist_search/assist_search_native/assist_preview.
No new phase/dependency-band roots. Function-only source refresh avoids stale
RUNONCE bodies; profile archive first, cached generated profile fallback.
Node transaction, same-epoch position samples, whole native route/goal,
direct original-node + required capture model (EXACT equivalent, LOWER prefix),
science extra0, reserve>=100/default profile policy; already-achieving capture
priced once.64 node/1536 separation samples,20 game/30 wall sec,50m/s command
radius(kernel20); radius must exceed25m/s gain to improve a capture-only node.
Caller deadline180s before estimated full burn start. Original PRN/UT archived
before probing, each probe restored; active-vessel check BEFORE node access,
late reference callbacks recheck ownership before reading nodes.
Return candidate only; no burn/installation/staging/phase/KAC changes.
Quicksave for native testing: runtime errors cannot guarantee restoration.
Report0:/logs/archive/_diagnostics/assistsearch_<craft>_<UT>.log.
Automatic assist code/defaults stay unchanged; validator extensions opt in to
single terminal and initial outward departure prefix. Source tests include
actual manual command and baseline, all6 Espoir defaults. All88 routine checks
pass136.97s; new cases <=0.564s. Structural0 errors, unchanged KSC_DEORBIT
warning. Results:/tmp/kos-assistsearch-manual-20261030.json and.log.
Native compilation/latency/storage/flight, automatic handoff/phase hooks and
optimized direct comparison remain open. README/TASKS/design note updated.
No bootstrap rebuild, Deck deployment/game controls/save edits.

2026-10-30 follow-up: user requests actual Espoir assist integration. Six launch
profiles insert ASSIST/ASSIST_COAST after XING. No complete safe native route
-> original BPLANE powered fallback. Duna surveyor: Ike flyby -> Duna capture;
Ike profiles: Duna flyby -> direct Ike capture/ops, skipping Duna parking and
IKE_SETUP. Entry profiles adopt only an existing free Ike -> actual Duna entry
chain; only legacy duna_science_impact samples flyby science (at1x).
Shared assist_route is extracted from gravity_assist and supports terminal
ENTRY plus ORBIT, partial route indices and completed outgoing patches.
assist_plan/runtime/coast own automatic flight. assist_flight stores only
bound serializable intent/node fingerprint/status/index/lastPeUt/alarms;
node edits/interrupted burns preserve review, cleaned burns re-prove raw route
without replanning/burning. Fresh preburn gain and whole-SOI-window proof.
Repeated body legs MUST compare distinct lastPeUt: body-only progress double
counts the same outgoing flyby. Completed-current patches also skip old Pe
alarm scheduling. Native route re-proven after correction/every wake/SOI/Pe;
terminal override snapshot preserves original mission id and remaining ops,
then stateSaveReloadState commits terminal phase before consumed state removal
and reboot. A crash after override copy but before checkpoint is idempotent.
ASSIST_COAST excludes optimizer. One anchored midpoint per long body passage;
native Pe/SOI alarms otherwise, KAC-before-solar + no-KAC clock; critical <=60s
uses a plain1x wait (no new per-second alarm/search/log). Cache retains fallback
and terminal providers only while assist branch is ahead, not forever after
fallback. No new cache gate. Fresh mission reset clears assist_flight.
Source fixtures use separate synthetic raw/node chains, not real gravity
propagation. Native acquisition/direct alternative optimization/multi-capture
tours and native compile/storage/flight remain unverified. All86 routine check
files pass262.21s; every new assist case <1s (slowest0.886s),0 structural errors,
unchanged legacy KSC_DEORBIT warning. Results:/tmp/kos-assist-missions-20261030.json
and.log. Source test includes the real optimizer -> owned executor path,
original-goal runtime overrides,8 recovery/control cases, consumed state cleanup,
anchored multi-day/reboot cadence and repeated-body observation regression.
No bootstrap rebuild, deployment, game control or save edits.

2026-10-30 user resumes Duna/Ike: priorities are interplanetary reliability,
efficient phase/band boundaries, and generic assists for later tours. This
supersedes the29Oct pause notes below; the original parked snapshot remains
at /tmp/kos-duna-ike-paused-20261029-1fk3rmgq for historical comparison.
Arrival policies now explicitly distinguish ORBIT/ENTRY/FLYBY, require actual
future planetary Pe/entry events before any next patch, and reserve correction
solver/alignment plus the full centered finite burn before SOI. AVAILABLETHRUST
already includes the limiter. Shared arrivalCorrectionLead places the midpoint
for both node creation and retry timing; slow burns wake earlier, with polling
margin. Long approaches get at most approach+final checkpoints; pending final
waits stay final across reboots. Short moon cadence remains one final retry.
CAPTURE preserves existing/interrupted nodes for explicit recovery, rechecks
context after waits and rejects nonfinite/unaffordable native nodes even with
the optional reserve disabled. It does not auto-resume unflown capture nodes
after a reboot; manual review is deliberate until ownership is persisted.
Espoir opts into disk-only prefetch of two distinct future bands, conditional
providers included. Idle linked safe orbital/outbound coasts only, >1800s to
SOI; landed policy unchanged, falling hops defer. Explicit
MISSION_CACHE_HANDOFF_PHASES lists XING/BPLANE/COAST_1HALF, preserving transfer,
refinement and capture through initial Ike setup/cleanup; generated ops clears
it. No new cache admission gate.
Duna/Ike split: duna_entry, ike_setup, shared duna_ike_config; compatibility
duna_ike_setup root retained. DI_PROFILE_PATH and shared dunaIke* helpers are
GLOBAL across files. No bootstrap rebuild. Shared conic_time removes duplicate
aerobrake/arrival math. Normal transfer/capture bands do not load gravity_assist.
cmd/assistcheck previews bounded native refinement of a COMPLETE ALREADY
PREDICTED ordered flyby/capture route (2..8 legs, repeated bodies allowed).
It does not acquire absent encounters, execute a tour, stage or change state.
Real finite-patch Pe, outgoing hyperbolic flyby, ancestor transit, optional
plane, budget/reserve and node-ownership guards; compares correction+impulsive
capture with existing itinerary (not optimized direct),25m/s minimum net gain,
100m/s default post-capture reserve. Fresh final native validation required.
Synthetic node fixtures test control flow, NOT gravity propagation/flight.
Remaining: acquire opportunities, compare direct/assist alternatives, automatic
encounter handoff, powered science entry, native compile/storage/flight evidence.
Deck read-only diagnostics failed:10.200.26.154 has no route from this host.
No remote code deployment, game control or save edits. All85 routine check
files pass176.58s on final source; every new arrival/assist case <1s.
Audit0 errors; unchanged legacy missing KSC_DEORBIT handler warning.
Ike setup band9306 vs old combined26097 source tokens (NOT compiled bytes).
Validation report:/tmp/kos-interplanetary-final-state-20261030.json and.log.
Historical dated snapshots below retain earlier decisions/results;30Oct
supersedes their arrival pause/readiness notes.

2026-10-29 Espoir fleet profiles added: duna_orbital_surveyor (300km polar),
ike_orbital_surveyor (150km polar), ike_impactor, duna_impactor. Ike missions
capture high at Duna85x2880km then reuse IKE_SETUP with optional
IKE_MISSION_SETTINGS for a generated *_ops id distinct from archive launch
profiles. Identity/payload/complete leg settings serialize across boots;
empty map keeps the existing FalconHeavy flyby->Duna entry. Operations handoff
requires safe idle Duna orbit, no foreign node/next patch/interrupted burn.
SCIENCE_IMPACT is a separate band: native negative-Pe deorbit, fuel/cap/lead
and cutoff checks, resident science with shared public scienceEntryContext /
scienceEntryWait helpers, KAC before solar waits and1x below low-space band.
No second burn for a flown impact course; no destruction/delivery/soft-landing
claim. All83routinechecks pass105.30s. Source fixtures include real recursive
serialization/fresh boots, legacy behavior, unsafe-state refusal, native-node
admission and alarm cleanup. No game changes/deployment/bootstrap rebuild.
Follow-up ike_lander profile adds a one-way soft landing via25km circular
Ike capture with650m/s reserve. Flexible sunlit/DIRECT Kerbin>=15deg selection,
resident light-window wait, shared powered-lead/economy/terrain checks,
5deg normal/15deg emergency slope, no RO9 role tags, proactive disposal or
return leg. SURFACE_SCIENCE is a separate small band using typed science_flight
after settled touchdown and verified cutoff,600s persistent review deadline /
KAC alarm at1x, no landed solar turn. Its provider is retained conditionally in
LANDING for offline touchdown handoff. DONE stops landed for manual review.
No orbital science phase consumes fresh one-shot units first. Data may remain
after the bounded session if the link/power was unavailable; queue submission
still is not receipt. Real-source handoff/retention/radio/surface/Abort/reboot
fixtures pass; all83routinecheckfiles pass114.90s. Native compilation/storage/
flight pending. No game controls/deployment/bootstrap change.
Hardware/native flight and existing Duna arrival/cache/controlled-entry work
remain open; the parked nonpassing arrival patch was NOT merged. Current flight
science deploys every available module, not one unused Goo/Jr per context.
User is selecting physical science devices; scheduling is a separate open task.

2026-10-29 boot018 at4918637 confirms hBias0/free13495, but differentrank1
passseeds274m cross at21/64. Powered-21074,-13229,-18842; stalls48/64.
Bias/scalarreplay insufficient for this trajectory. New orbitalfallback
reuses existing landingDeorbitNodeReady (max7 realpowered forecasts), after
reserving7 inside64. Far inner fits keep8slots(validation+direct7); nearroot
unchanged. Fresh unflown idleorbital/no-node only; same epoch/normal, same
2..120/+-10 bounds, deadlines and everyterrain/light/fuel/cross/abort guard.
Probe removed on success/failure, foreign node untouched. Shared admission
returnsSOLVED/POLICY metadata (keys SOLUTION/POLICY), no persistentpayload.
Optional emitModelDiagnostic defaultsTRUE; planner passesFALSE so only final
full snapshot logged; new direct-fit rows show reservation/lastreason/error.
Synthetic flatballistic/finitepowered curve anchored29529/48370m holdsold48,
passesnew55/64 forbothsigns; models/state/bounds/cleanup reject casespass.
Native actualderivative stillunknown. All82routinecheckfiles pass106.58s.
Compact admission usesINFO reserve (defaultpreburn
SUMMARYunchanged), protectsfullfinalmodel/result/errorfrom7samples.
Duna/Ike stillPAUSED.
Read-only native:/tmp/ksp-deck-20261029T182343Z-fetch-smx0jl1v/logs/
RO9_4854889/boot_018_core.log. MeasuredmodelEX2892.9618/3089.0947,fuel
.171711/.225,drop.42125/0,M1.40845; prior345/290s were assumptions only.
No remote controls/deployment/saveedits; no bootstrapupdate needed.

2026-10-29 latest Mun boot017 at4918463 confirms free13826 vs7038bytes.
Feasibility scoring fix alone insufficient: powered residual-687,-687,-682
as downfield57570->58091 andAIM58257->58773, cross41..42. Horizontal gate
follows target; inherited500m UNDERSHOOT_BIAS +100m lead +15m margin conflict
with mission500m capture tolerance. mun_target_science_return nowexplicitly
sets bias0; no shareddefault/safety/tolerance change. Real live+forecastgate
andpoweredmodel replay of recorded scalarstate with explicitflatdatum and
55/2kN345/290s assumptions captures-730->-235m with0.94s laterH, unchangedV
and>1.5km Vreserve. Not exactnativeTR/terrain/attitude proof. Final model
diagnostic adds hBias/hLead and actualfirst/lastengine fuel,exhaust,thrust,
drop +startmass/count for exacthardware inputsnexttime. Singleengine safe.
Newtests keepgateagreement/Vpriority/tolerance/fuel, scopedprofilechange.
All81routinecheckfiles pass140.10s; native corrected retry pending.
No remote craft/code/savechanges; no bootstraprecompile.
Duna/Ike remainPAUSED. Latestread-onlylogs:/tmp/ksp-deck-20261029T180551Z-
fetch-195uj4kn/logs/RO9_4854889/boot_017_core.log; boot016fetch-w_3at6xp.

2026-10-29 follow-up Mun boot015 at4917363: compact logging retained final
hold/forecast. down44146 aim44648 residual-502 vs500m, cross30, trials63.
Raw merit outsideBand^2+cross^2 favored a point2m outside range over a valid
point with~54m cross (well within500). Shared _targetDeorbitImproves gives
full feasibility priority, then old merit; scalar/coupled/fallback steps use
it. No tolerance/gate changes, fresh powered model mandatory. Source replay
reproduces oldhold and newaccept63/64; native response remains unverified.
User also reports storage8428->8510 cleanup. Optional landing_light_search
split from runtime light validator. LAND_DEORBIT uses mission_type roots:
AUTO_TARGET->light_wait->search; SITE_SCAN_ENABLE or REQUIRE_SITE->picker.
Default flags owned by core mission_type, site scalars by landing_config.
Fixed targets retain full offline powered/admission/staging/radio/cutoff
closure without optional search symbols. REQUIRE_SITE still holds on no
site. Actualbootplanner+cleanup fixtures retain the correct providers.
Native archive sizes before split:wait3633,picker1667; removed5300 plus
search portion, exact newcompiled space/fit pending. No archive-only
planner, no restored mandatoryblackoutgate, no bootstrap change/deployment.
All80routinecheckfiles pass105.15s; native compiled fit/flight retry pending.
Duna/Ike still PAUSED in snapshot below.

2026-10-29 current priority: Mun deorbit + disk logging. User explicitly
PAUSED Duna/Ike. Its unfinished/nonpassing source/test changes are parked
at /tmp/kos-duna-ike-paused-20261029-1fk3rmgq (tracked.patch/files/manifest),
removed from active checkout before Mun edits. Do not resume without request.
RO9_4854889 boot014 at4915549:inc14.94 Pe14/Ap15.1km, correct for site's
-10.59deg latitude. User finalgeometryReason insufficient-braking-lead,
cross0, down51265 aim51903 residual-638 vs500m tolerance. No planechange
needed for this failure. Add near-root scalarpolish (one0.25m/s probe,
~0.1m/s adjustment), preserve full poweredforecast and64trial cap. Source
curved-response regression reaches~42m at64/64; native retry pending.
Disk had8797 free,48rankrows consumedmost, no finalnativeforecastarchived.
mLogDetail is console-only unlessverbose; top3ranks +compactmodel rows +one
fullfinalmodel retained. mLogSummary protectsfinaldecisions. NormalINFO
reserves4096 bytes, importantrows retain unchanged1024hardreserve. Never
silently widen500 tolerance or delete safety/terrain/normal/fuel gates.
All79routinecheckfiles pass105.58s; native compiled storage/flight pending.
No remote craft/code/save actions; no bootstrap replacement needed.

2026-10-29 current RO9 entry emergency: boot026 at4898685 blocked42.617s
before interface,Pe53/Ap94.7. User paused. Emergency console hold provided:
SASOFF LOCKTHROTTLE0 LOCKSTEERING SHIP:SRFRETROGRADE WAITUNTILABORT; Ctrl+C
ends it for new command. cmd/entrynow reloads current AEROBRAKE and existing
craft/profile/overrides at zero throttle/live retrograde, calls main without
reboot. Passive rescue intent bound to mission/launch/body: no burn accepted,
no node removed, no Pe/site/assist/capture burns or entry decoupling. Normal
stow and slow-flight DESCENT handoff remain. Fresh aero startup automatically
arms passive rescue for pending node/interruption <=120s toentry or inside.
Verified outside reentryPeRecover also clears passive flag; don't relax its
outside-only goal acceptance while drag acts. No-link command only holds
retrograde/zero until Abort/touchdown; no claim of full descent then. Source
replay recorded42.617 state/inside/48km drag Pe passes, native pending.
All77routinecheckfiles passed99.81s; final focused direction/warp checks
retain configured PROGRADE on other craft, zero warp/settle before recovery.
No remote craft controls, code deployment or save edits; bootstrap unchanged.
Espoir controlled science entry remains the next queued mission-code task.

2026-10-28 RO9 repair residual hold: boot024 native8.648m/s repair reached
Pe53km but axis-trim0.008181178 exceeded forced0.005 cutoff. boot025 stale
interrupted marker blocks after node deletion. reentry_pe now derives cutoff
from apoapsis dPe/dv (62.5m budget, <=normal0.05 and stricter settings).
Intent-bound tiny-residual reconciliation verifies nativePe/Ap/inc and exact
burn ownership, zero thrust, benign trim/no forcedshutdown before shared
maneuverAcceptHandoff cleanup; common executor protections unchanged.
Explicit cmd/reentryresume accepts the current safe legacyKerbin orbit with
matching/deletednode, <=0.05 residual, Pewithin500m/52..54km, AEROBRAKE only;
no ignition/staging/phasechange. All76routinecheckfiles pass135.25s; focused
repairfile0.80s. Old report retained, reject unrelatednodes,
other aborts, badgoal/physics. User must pull/runcommand thenREBOOT outside
atmosphere; boot/boot.ksm unchanged. Native recovery still pending. Espoir
controlled entry request remains queued: user chose direct controlleddescent.

2026-10-28 native KSC recovery now verified:RO9_4880796 boot019 solved
440.937m/s under763.4 budget and achievedPe53.234km/inc55.16 inoneburn.
boot022 instead proves assisted aerobraking was disabled: no policy/forecast,
pass4885785..4885950 leavesAp1549.8km/Pe52.8km. Operator currently INSIDE
ATMOSPHERE: no reboot/control takeover. kerbinrecover command had loaded
config0 then serialized it without hydrating craft/profile. New command
replays savedcraft/profile/overrides after defaults, explicitlyenablesassist,
preserves pressure/attitude/largerreserve/tags. Real coast writer +freshboot
regression reproduces oldoffprofile and verifies on/safetysettings survive.
Protected10m/s also lacked an automatic consumer. Newshared reentry_pe owns
nodevalidation/execution for manualreentrype andautomaticapoapsisrepair;
20m/s/nativePe/AP/plane/pureprograde/activefuel+0.5/timing guards preserved,
Pe-sensitivity trim precision (normal0.05 ceiling), physicalcutoff and
liveorbit verified,failednodekept.
With PE_TARGETING, repair drift>250m on outboundboundoutside-atmo orbit;
KACownedwake before solar,three-minutes-beforeAp,clockfallback/revalidation.
Initialoutboundreboot andeverypostpass check it before next-entrycoast/assist;
alarms refresh afterrepair. Can spend reservedfuel, optionalassiststillkeeps10.
Ifactiveempty, auditedcoaststager can exposefundednextengine before repair;
coastPe envelope includes measureddrift ONLY forthatnonthrustinghandoff,
native repair/entry corridor andallhardware guards remain strict. No fuel
reports/passive, finalAp<atmo/inbound/in-atmo donot scheduleapo repair.
Solarcoastnow owns wakealarm,stopsforAbort/bodychange; policylogs explicitoff.
All76routinechecks pass137.46s; repair/recoveryfiles<1s. Extra real-stager
drift cases pass and prove CPU/chute/fueled-stage hazards remain rejected;
actualpoweredplanner still rejects driftedPe untilrepair. Nativeflightpending.
Outsideafteraskip withlink:
cmd/aeroassist1 thenREBOOT; do not rerunkerbinrecover to restartMCCmidpass.
Read-only evidence /tmp/ksp-deck-20261029T020914Z-fetch-{k_gbn4de,qgdo9lfw,
lvetde5h}; no remoteflight/code/savechanges.

2026-10-28 latest KSC recovery cap: actualRO9_4879463 boot0174879483,
140m/s candidate/1442.481kmPe rejected under150cap. Diagnostic has813.434
total,159.507 active(stage2),2863.2215x2863.3144km/55.156deg; independent
ideal53km deorbit441.007. kerbinrecover now selectsMCC_RETURN_DV_CAP=-1
meaning currentwhole-stackfuel minus unchanged50reserve. Ordinary returns
stay150. Sharedreturn_mcc_config owns cap/reserve/apoapsisflag, requiredby
setup/runtime. Profilewriter serializes allthree and optionalenginefloor;
recipe derivesfloor fromCPU/taggedchuteDECOUPLEDIN+1 (usualRO9=1). Existing
executor spendscurrentstage then same-node stage1/return_decoupler handoff,
zero-command/realign/manualwait guards retained. Fresh archive function-only
writer avoids staleRUNONCEPATH atoldheldMCCprompt. Pull thenreruncommand
kerbinrecover apply; autoreboot,no bootstrapcompilation. All75routinechecks
pass107.60s; native newflightpending. Read-onlyevidence /tmp/ksp-deck-
20261029T011555Z-fetch-l6lfy49n,/tmp/ksp-deck-20261029T011636Z-fetch-kzl_qgzk.
No remotecontrols/profile/gamechanges. Do not override physicalfuelguard to
retry the earlier unaffordable935m/s geostationary plane correction.

2026-10-28 current mission design: Espoir (French for hope), different probe
hardware fromRO9, primaryDuna transmitted science/flyby/impact, Ike only if
fuel/trajectoryallow. craft/Espoir +duna_science_impact profile reuse normal
85km launch/interplanetary/BPLANE/coast,5km+/-3km entry. No capture, return,
RO9 stage/tag assumptions, entry staging/chutes/landing burn. New dedicated
SCIENCE_ENTRY band samples/transmits continuously, liveSRFRETROGRADE at1x
through atmosphere; bounded3pass passive recapture, hold if no futureentry.
Typed stock/DMagic experiment discovery bymoduleindex; never reset retained
data or an active animated request. Requests/pending/observedcontext survive
reboot; only actual data marks a contextobserved. kOS nativeTRANSMIT queues
and immediately removes data: no confirmed-delivery/R&Dcredit claim; logs
saydeliveryConfirmedFalse. Link+5%EC threshold is attemptpolicy, not proof
of transmission energy sufficiency. Sampling boundaries configurable;
withoutSCANsat no biome-change triggers. ResidentKAC-before-solar waits with
owned-alarm+health warp,clockfallback,deadline/SOI/Abort cleanup. Existing
Ike only,zero addedmaneuver:>=20kmPe and subsequentDunaPe actually between
thatpatch's start/endETAs; no active detouroptimizer yet. Entry roots cached
disk-only duringXFER_BPLANE/ARRIVE, no mandatory cachegate or boot change.
Follow-up: bootCacheNextBand actually defers sync untilLANDED; these roots
are declared/retained, not yet copiedinflight. Extend/test orbital prefetch
before relying on an offlineEspoir handoff; README/TASKS now state this.
All75 routinecheckfiles pass106.90s, newfocusedcheck~0.43s. Nativecompile,
compiledstoragefit andhardwareflight pending; sourcefixtures are notKSP.
VAB separate request:160m/s onlegstage+654m/s parachutestage, estimated
KerbinTWR<1; recommend grounds. Need measuredTWR, retainedgear and measured
roofgeometry before deliberate poweredroof guidance. Do not recommend the
existing landatksc wrapper: KSC_DEORBIT handler is still absent. No vehicle
control/save/profileactivation/remote mutation performed for these tasks.

2026-10-28 geo refinement failure atUT4868219 is RO9_4704531 boot013:
2863.2x2863.3km/55.156deg ->target0deg. Old pure-normal935m/s seed has
12.36deg plane miss and gross Ap inflation. Coordinate cost minimization
shrinks to603m/s but leaves20.41deg; safely discarded,0burns. Boot012 had
same failure then circularized122.051m/s instead. Corrected full rotation
seed: transverse vt*cos(theta),normal vt*sin(theta),same radial velocity;
project into node prograde/radial, probe both native normal/radial signs,
shared existing apsis/plane cost and strict Pe/bound guards, then normal
native refiner/final-quality/budget/executor. No tolerance/reserve relaxation.
Diagnostics seedModel=velocity-rotation plus seedPrograde/Normal/Radial.
Independent144 eccentric/circular/sign/retrograde impulse cases preserve
apsides/plane; reported pure-normal12.36deg failure reproduced, actual
planner integration and unsafe/invalid/fuel/total-cap rejection checked.
Native corrected seed/finite-burn flight pending. Specific geo flight may
be fuel-limited:935.5m/s before122.05 circularization =>~813.5m/s left,
below~935m/s direct plane burn even before100reserve; do not advise a blind
allowance override. Current total override4135.8 also leaves<935 budget.
Read-only logs /tmp/ksp-deck-20261029T001825Z-fetch-{ajqo1_k5,1bmz9nzf}/logs/.
No remote control/code/save mutation; normal library sync, no bootstrap build.
All74 routine check files pass104.10s. Current seed preserves the existing
apsides; combined plane/apsis fuel optimization is a separate future change.

2026-10-28 new operator request: first provide geo command setphase SHAPE,
kerbin_geostationary_satellite; then extend mun_target_science_return.
Original fixed(-10.590,99.490) landing/powered guidance/terrain/15deg capture
unchanged. Post-surface: westward180deg ascent,11km parking floor headroom,
SHAPE AP1737680 PE1543150 INC180 LAN-1 AOP34.3;100m/.1/.2 precision,
minDv.002/burnTol.001,300perburn/500total/300reserve. Opt-in orbital review
SCIENCE_OPS_HOLD1/RUN_ALL0/AUTO_TRANSMIT0, then operator setphaseRETURN_SETUP
and REBOOT for existing53km assisted Kerbin return; no hops or KSC targeting.
Shared surface setup now reports/writes west270 fallback for retrograde
inclinations; actual airless controller already calculated that heading.
Achievable-inc telemetry/warning now clamps both prograde and retrograde
latitude limits (169.41deg from this site, rather than falsely180deg).
Generated-profile fixture executes actual heading/parking prelude; tests
cover exact shaped orbit, west heading, review preserving science and home
policy across fresh boots. No profile activation/remote craft changes.
Native mission validation pending; bootstrap compilation not needed.
All73 routine check files pass94.20s after the mission/generic-return update.

2026-10-28 satellite reuse SHAPE budget hold: RO9_4704531 boot005 after
switching sun-sync->semisynchronous. Active519m/s isn't the blocker:
native remainingVacDv2185.2 includes all stages. First196.97m/s Ap raise
worked. Plane945.4m/s planned under warp: native eta-9455.7s, charged before
executor missed-window; ledger803.9->1749.3 although no plane burn fired.
Next retry945.4 exceeds total1900 only; burn/reserve flags true. Read-only
evidence /tmp/ksp-deck-20261028T230148Z-fetch-dfed8zys/logs/RO9_4704531/boot_005_core.log.
Fix: settle warp before SHAPE phase/planning/retries and shared plane seed;
common finite>=60s node timing gate before budget/ignition. Existing ledger
is retained; no speculative refunds. cmd/shapebudget.ks,1500 grants1500m/s
further cumulative allowance on matching body/launch (zero baseline for new
ID), preserves per-burn/reserve/targets/phase/ledger, requires idle SHAPE/no
node/Abort clear. Pull+command+REBOOT, not shaperetry (no interrupted burn).
Source replay checks native rejected node before spending, warp release,
override guards and real three-cap admission with total ship fuel. Native
retry pending; no remote flight/code/save changes; no bootstrap compilation.
All73 routine check files pass91.21s. Existing945.4 charged attempt remains
on ledger; the operator-approved additional allowance is explicit recovery.

2026-10-28 solar regression confirmed from RO9_4417586 boot028/029 and
solardiag_RO9_4665056018/4665069698 atUT4665056..4665077. Coarse turn reaches
4.932deg then readout drifts5.252deg; immediately aborts despite90s budget.
Repeated searches lose all measurements/cache, leaving the wrong last axis.
Steering does turn, manager/want match, no suppression/warp/thrust, EC~89%.
Fix: retain5deg acquisition, apply existing10deg hold band during coarse
readout; fine probes keep1deg. Excess readout drift/spin reacquires the same
anchored target within original deadline. No partial cache publication,
precision/rotation/abort/entry limits bypass. Maintenance near-zero flow
requires geometric eclipse before deferring recovery; daylight darkness
can mean pointing away. New diagnostic settlePolicy=acquire-hold-retry,
aim readoutTolerance and readout-reacquire markers. Source recorded-jitter
case completes six axes, holds winner/persists peak, then reuses cache.
Native corrected policy still pending. Downloaded read-only evidence in
/tmp/ksp-deck-20261028T210235Z-fetch-{35wz8ku7,7g8wfzl9,rutjl2rp,bclzkfhk}/logs/.
No remote control/code/save mutations. No bootstrap compilation needed.
All72 routine check files pass99.59s, including native-jitter source replay.

2026-10-28 SHAPE throttle diagnosis: RO9_4218202 boot019 UT4257230..4257296
plane9.742m/s burned66.3s: legacy dv<10 engine10% plus command50% stacked.
Actual configured acceleration~3.2m/s^2, limited maxAcc0.32. Replaced fixed
dV buckets with relative engine limiting only for impulse durations<2s
(BURN_MIN_FULL_THRUST_SECONDS); preserve existing partial/zero limits during
setup. Removed redundant50% command ceiling: main-loop time-to-go taper
and live tick/axis/impulse/stale-command governors already bound output.
Precision, attitude, physical cutoff, staging and reserves unchanged.
Source checks exercise actual helper/publication expression/live governor
in108 latency/acceleration/burn/stale-loop cases plus prior120 delayed tails.
All72 routine check files pass127.65s; test count corrected from324 to108.
Native new-policy flight not yet observed. New setup log includes thrustScale.
Boot019 also confirms floor repair flew55.8777m/s with0.000999 residual,
achieved~10x659.7km, then proceeded to plane/apsis refinement. Original floor
dead end resolved in flight; full requested orbit completion still pending.
Read-only evidence /tmp/ksp-deck-20261028T200230Z-fetch-bueku20u/logs/.

2026-10-28 SHAPE live failure now diagnosed: RO9_4218202 boot018 atUT4218532,
9.52x10.031km/3.029deg parking,10km floor,0 burns by4218577.2. Ascent99% Pe
target and0.3m/s residual can land below SHAPE's floor. Do not lower it.
New _shapeRepairPeriapsis first plans a legal high-Ap boost from current Ap
(~55.8m/s), making that point the new Pe without a separate tiny burn.
An above-floor~0.28m/s Pe repair is the fallback. Both retain headroom/
residual margin and all existing admission/executor gates.
Then normal AP/plane/PE/AoP shaping. No safe repair =>hold. Future shaped
surface setup parks at least floor+1km (11km here); ordinary returns remain
10km. Kerbin satellite profiles now park85km above their80km SHAPE floor.
Source fixture executes actual parking helper and SHAPE node/cost/budget
chain with independent apsis physics; not native optimizer/attitude proof.
Read-only downloaded logs under/tmp/ksp-deck-20261028T185848Z-fetch-*/logs/.
No remote control/save/library changes performed. Native retry pending.
Operator questioned floor necessity; keep proposed-orbit checking for now.
10km is conservative policy, not a physical Minmus boundary, but there is no
independent global terrain-clearance proof replacing it. Selecting the legal
burn fixes the dead end without removing that protection.
All72 routine check files pass95.03s. Expected native retry: current SHAPE
first plans set-pe-for-ap~55.8m/s at current10.031km Ap (new Pe), then normal
plane/apsis/AoP work. Pull/connected REBOOT in SHAPE; no surfaceorbit rerun
from orbit, no original target/tolerance/reserve change or bootstrap rebuild.

2026-10-28 latest scope: operator confirms the improved hop mission completed.
Prepare four satellite profiles and Mun target(-10.590,99.490) return only;
do not select/start a profile or change existing craft/state/overrides. Duna/
Ike transmitted-science flyby with optional return/entry/landing is queued,
not yet a specified craft/flight-ready plan. Snapshot request is local script
only: scripts/ksp_snapshot.py; no further laptop SSH, DNS edits or transfers.
Earlier SSH name-resolution attempts never connected to the Mac and no
search-domain configuration was changed. Operator handles runtime/copy.
Satellite/Mun files and snapshot script committed20399fb. Current in-flight
request: from Delta or any settled Minmus site, select659734/554472m,0deg,
AoP0.4 then review before Kerbin return. New cmd/surfaceorbit.ks selects only;
operator REBOOT starts the normal surface setup/ascent/SHAPE chain. No site
coordinates baked into the command, no flight controls invoked remotely.
SURFACE_RETURN_REVIEW opt-in serializes SCIENCE_OPS_HOLD1/RUN_ALL0, requires
the review phase and retains return_setup through science-band cleanup.
Original polar-hop profile opts in. Preserve300m/s shaping reserve, return
decoupler/chute/53km entry policy and saved hop restoration; no fresh launch
sequence replay. Native new-command flight confirmation pending.
All71 routine check files passed89.49s after this change; no bootstrap
recompilation required. Operator must pull/sync, select surfaceorbit, then
REBOOT when ready. After the orbit review, setphase RETURN_SETUP and REBOOT.
Final post-push review caught shared configLiteral missing Lexicon support;
the new orbit override would otherwise be quoted display text. Added native
LEXICON(...) serialization and a real writer->SET reload regression, including
nested maps/lists/booleans. Do not trust dict-only missionOverrideUpdate stubs
as serialization evidence. Pull the serializer follow-up with72a512b.
Full71-file pass93.10s includes serializer; linked surfaceorbit refreshes
the config function-only source before writing to bypass an old RUNONCEPATH
cache at the current prompt. This avoids needing an initial automatic-route
reboot just to select the new leg. Focused real-writer case covers ordering.

2026-10-28 operational diagnostics: use the stable executable
/home/dds/code/kos_programs/scripts/deck-diagnostics instead of repeated inline
SSH/Python commands. Its exact prefix is approved for status, crash, logs,
fetch and vessel (alias lander). For saved orbit, tags, resources, kOS phase
and overrides use scripts/deck-diagnostics lander --craft Espoir-Minmus-Lander2.
Fixed unprivileged read-only collectors, no arbitrary remote command
or settings/game actions; keep that approval boundary when extending it.
Reports are private /tmp/ksp-deck-<UTC>-<action>-*/ with report.json plus raw
logs. Strict HostKeyAlias=steamdeck in ~/.ssh/known_hosts, key ~/.ssh/id_ed25519,
deck@10.200.26.154. No password/automatic host enrollment. See README.
Latest18:33:16CET crash differs from earlier pure TTM lock hang: previous-boot
kernel explicitly logged amdgpu_vm_validate failed / Not enough memory for
command submission, followed18:35:53 by TTM bulk-move WARNs in Unity graphics.
Full10257-line/1264596-byte journal preserved locally at
/tmp/ksp-deck-kernel-prev-20261028-1835.log. No exact mod/root driver cause
proven; no captured landing script exception. Updated approach native
validation interrupted by this crash, not yet confirmed.

2026-10-28 hop approach: operator confirms hop success but repeated lateral
overshoot. Native RO9_4214328/boot007 Gamma landed4.1m away after145.36s/
78.035m/s APPROACH. BRAKE321m/15.3m/s ->20s refinement ->106m/9m/s at72m
altitude/MAX_TILT12: upright stopping distance already excessive. Shared
lmApproachSpeedLimit reserves servo lag and damps final position pursuit;
close fixed-site economy brakes retain full-vector arrest until gentle
capture is feasible, including below18m/s. Predictor shares the predicate.
No tilt/tolerance/reserve/attitude safeguards relaxed. Archive keeps bounded
2kB approach history after touchdown overwrites live controls. Source point-
mass simulations eliminate overshoot for reported brake state and mirrored
drift/0-3s lag; native next-hop validation pending. No bootstrap recompile.
Operator's574ce79 compiled bootstrap retained; don't repeat obsolete claims
that the successful hop or that compilation is still unconfirmed.

2026-10-28 graphics preference follow-up: preserve shiny/specular appearance
(Magpie/TU/Deferred) and ReStock+. User questions relevance of ocean/atmo
cuts while on Minmus: they are low priority for that scene, not a verified
fix; cached-resource residency unmeasured. Durable inventory in
docs/steamdeck/mod-inventory-20261028.json separates28Oct folders from26Oct
CKAN IDs/AVC versions/size observations; refresh currently SSH refused.
Parallax bundles dominate disk assets (terrain~1981MiB/scatter1190MiB),
Magpie is~0.8MiB/configs. Sizes aren't VRAM. No official low-res Parallax
variant verified in checked releases; custom Unity-bundle overrides need
work. BetterDres8K assets and BoulderCo are optional candidates, but don't
remove planetary terrain or shaders blindly. OPM folder is apparently the
KSPedia map package, not proof of full OPM; registry had only its map ID.
ReStock blacklist audit is a quality-preserving next investigation. No
game/assets/settings changes authorized or applied by this assessment.

2026-10-28 latest Deck freeze investigated after pushing bootstrap2ae0dff:
native kernel first hung-task16:48:16CET/122s =>onset~16:46:14. KSP4434 is
still alive; dxvk-cs4481/UnityGfxDeviceW4490 D/ttm_global_swapout, likely
owner dxvk-submit4479 waits __drm_exec_lock_obj. Same locking signature as
earlier; no captured OOM-kill/GPU reset. Separate17:04eglinfo crash is later.
Raw full kernel and thread JSON /tmp/ksp-deck-crash-kernel-20261028.{log,json},
snapshot /tmp/ksp-deck-crash-20261028.json. No remote actions/settings changed.
Primary KSP resource-pressure report https://github.com/doitsujin/dxvk/issues/5140
is related, not proof of identical lockup. Its defrag-off trial failed; do not
recommend native/OpenGL/WineD3D blindly with Parallax's Proton/DX11 requirement.
Fresh graphics settings/texture audit /tmp/ksp-deck-graphics-audit-20261028.json:
720p/2xAA/quarter textures/density0.15 and previous false/256/SSRfalse patch
persist. Scatterer low-res atmospherefalse/ocean reflections true remain
candidate modest cuts. Larger asset/bundle investigation pending; DDS-only
largest-file list misses Parallax bundles. TASKS.md has evidence/research links.

2026-10-28 bootstrap follow-up: actual boot/boot.ks::_syncLib still used
delete-before-copy and _loadLib just warned, then line194 dereferenced
BOOT_LIB_RAN without checking that boot_lib ran. Source fix preflights size,
retains old bytecode and runs current archive source when linked/full or
missing. Missing library/exports/dependencies cut controls and stop before
registry/preamble/state. bootPruneLandedHopCache is shared by startup and
hopnext, reads durable route state before core initialization and only drops
four replaceable descent files on a linked, idle, settled active route on
the correct airless body. Retry bootstrap copies after making room. Global
registry/cache flags live at the top of boot_lib. This source change DOES
require bootstrap installation: hopnext3, updateboot, reboot. User'sc117959
compiled old bootstrap is preserved in history; don't pretend it incorporates
this fix. Latest Deck crash queued AFTER committing/pushing this repair.
All67 routine check files passed73.04s; native new-bootstrap installation
is still pending. No live processor or game state changed during repair.

2026-10-28 hop follow-up: native saved diskUT4212185 is199849/200000bytes,
state15896B/return_setup absent. This failure is proven storage exhaustion.
Operator authorizes separate science/landing reboots. hop_control now owns
the bounded executor; hop owns route/config/review/limiter restore. HOP_ROUTE
loads helpers/science, HOP loads control, LANDING loads descent. Removed
all-at-once conditional retention for hop routes. BOOT_CACHE_LIBS is a
disk-only next-band closure, kept through cleanup and synced once after the
running band;4KiB reserve, no RUNPATH or mandatory deorbit/cache gate.
bootLibSync preflights size before deleting old bytecode. hopnext's initial
linked/idle/surface recovery prunes only four replaceable descent files,
then loads archive boot_lib; run it BEFORE reboot on the existing full core.
Native Gamma pending2 survived but phase stayedHOP_AUTO_REVIEW: shared
stateSaveReloadState never wrote phase, and prior tests masked it with a
phase-setting stub. Helper now commits phase last; real-helper JSON reboot
test and pending-Gamma upgrade recovery added. No bootstrap module change.
All67 routine check files passed91.79s. Final post-touchdown cache deferral
passed nine affected files, including structural audit300 scripts/0 errors
(unrelated existing ksc_deorbit warning). New native compiled sizes and hop
flight remain unverified. No remote files/flight controls were changed.

2026-10-28 RO9 polar landing/hop recovery: operator did NOT reset any kOS
files. Automatic HOP_ROUTE_SETUP band reboot4209161 -> new flight stamp4209170,
boot001/PRELAUNCH; saved processor lacks launch/route progress. Exact loss
mechanism unproven. state._flush deleted old state before WRITEJSON; now
overwrites without deleting, re-reads/verifies persistence (SaveFile can return
native null), cuts controls/warp and SHUTDOWN on mismatch. Do not reinstate
delete-first state writes. bootEnsureInitialPhase recovers opted-in target-
surface routes to guarded setup/review; generic HOP no longer inserts original
PRELAUNCH. cmd/hopnext.ks selects a one-based site without reboot/ignition;
3 skips Beta for Gamma,0 restores configured return. Lost route rebuild only
at Alpha through setup guards. Profile has30s KAC site menu after600s dwell;
ENTER/timeout next,H hold,R return. Pending index commits at hop start.
Native touchdown was6.5m from Alpha after159s/~95m/s APPROACH; weak stage-based
lateral horizon gave~1deg correction during3s transfer pulse, then low-speed
coast/flare lacked targeting. Controller unchanged in this patch: investigate
shared coast/flare capture before claiming a flight efficiency fix. Evidence
under/tmp/kos-ro9-4208486; see TASKS.md. All67 routine check files passed44.52s,
then final menu refinements passed seven affected files/structural audit.
Native recovery/menu/storage/Gamma hop remain pending. No bootstrap
recompilation required.

2026-10-27 minmus_polar_hops_return profile: high polar1064182/444576m,
90/298.9/244.9deg -> LAND_PREP9.3x19.3km -> fixed A(-1.080,1.365),
three hops B(-1.190,1.596),C(-1.554,2.780),D(-3.029,2.189),600s resident
KAC science stops at all four -> ascent/SHAPE659734/554472m,0deg,AoP0.4
-> Kerbin53km with assist/10m/s reserve. HOP_ROUTE_SETUP/HOP_AUTO_REVIEW
are opt-in via new hop_route provider/band. Existing manual HOP_REVIEW
stays a prompt; hopReviewPhase selects saved automatic route recovery.
Deadline/experiment attempt are persisted before events; no surface solar
turn or auto-warp. A->B~270m requires50m hop tolerance and20m terrain shifts.
All66 routine check files pass77.71s; new route checks0.58s. Native
compile/storage/short-hop flight validation pending. See TASKS.md.
Native follow-up: LAND_PREP blocked on0.297m/s Pe trim with0.3 minimum;
operator explicitly requests0.1. Shared LAND_PREP_MIN_BURN_DV now0.1,
also pinned in the polar profile; BPLANE minimum and strict orbit tolerance
unchanged. LAND_DEORBIT rerouting until readiness remains intentional.

2026-10-27 RO9-minmus4 missing braking-alignment KAC alarm: landing COAST
only emitted HUD countdowns. Added owned alarm from same ETA,5s polling,
strict1s reuse, cleanup at coast exit/finish/abort; no solar/warp/wait/gate
changes. kacEnsureAlarm has optional reuseTolerance default60 unchanged for
existing callers. Native alarm confirmation pending; do not reboot a live
descent just to install this fix. Details/evidence in TASKS.md.

2026-10-27 latest crash21:25:22..23CET verified GPU allocation failure:
kernel repeats amdgpu_vm_validate failed / Not enough memory for command
submission; gamescope1559 logs DRM flip ENOSPC/fatal flip then SIGABRT,
session restarts and game exits. SSD game filesystem47.3GiB free. No new
Unity dump (morning09:20UTC report is old), Linux OOM-kill or earlier TTM
hung-stack signature in captured interval. Do not conflate immediate cause
with proven mod/leak/driver bug. Raw evidence paths are in TASKS.md.
Installed docs/steamdeck/DeckMemory.cfg on Deck with user authorization at
2026-10-27T20:47:44Z, while KSP was closed, to
~/Kerbal Space Program/GameData/zzz_DeckTweaks/DeckMemory.cfg. MM FINAL
overrides persistent uploadsfalse, temporary budget256MB, Deferred SSRfalse.
Remote readback matches repository SHA256 c5c71cc281dcb50dc6e353f403eeda72949b12f1adbcc379517c8940a78bd291.
Backup snapshots and rollback manifest: ~/ksp-memory-backups/20261027T204744Z.
KSPTL Config.ModuleManagerPostLoad reloads/applies the patched node; Deferred
Settings.LoadSettings reads GameDatabase. Whole-game restart required;
verify effective ModuleManager.ConfigCache and then actual scene memory.
No shadow-manager disable/forced-runtime-shadow change;8k startup log alone
is not final allocation proof.
Post-reboot verification21:14..21:15UTC: fresh ModuleManager.ConfigCache
contains false/256/SSRfalse, startup logs both FINAL patches and KSPTL
ModuleManagerPostLoad; RO9-minmus4 is in FLIGHT. NoIVAplaceholder/MHdisabled
also persist. RAMavailable0.485GiB, zram logical usage5.80GiB, disk swap0,
GTT6.31/8GiB, VRAM0.83/1GiB; memory PSI full avg10 fell15.28% to4.73%.
No current-boot allocation/hung-task/OOM/GPU-reset signatures found.
Settings verified, but capacity still tight and long-run stability/savings
not proven. Snapshots /tmp/ksp-deck-post-settings-{verification,settled}-20261027.json.

2026-10-27 memory suggestions audit: effective MM cache confirms prior
KSPTextureLoader settings reverted (persistent buffertrue, temporary cap
absent/auto, buffer128MB); propose false/256MB in a separate MM override,
not another vendor-file edit. No changes applied. NoIVAplaceholder and MH
disabled persist; stock TEXTURE_QUALITY already2, Parallaxdensity0.15.
ShadowMan source sets8192 first, explicitly before Scatterer; configured
Scatterer2048 may subsequently override. Never infer active8k just from
ShadowMan's startup log. Actual light/shadow texture needs verification.
Deferred SSR enabled/half-resolution: optional modest visual/memory cut,
retain probe-based lighting/reflections. Source/settings evidence paths
are recorded in TASKS.md. Do not recommend lowering textures as if still1.

2026-10-27 second Deck graphics-memory freeze, operator rebooted before
inspection finished. Prior boot32952dec persisted kernel evidence after all:
first hung-task warning8848.456s (20:22:26CET), gamescope-xwm14915 and
dxvk-cs16902 blocked122s in ttm_global_swapout; likely mutex owner
dxvk-submit16900 waits in __drm_exec_lock_obj while evicting/validating GPU
buffers. Same7.2.7 kernel/signature as earlier5039s incident. Full prior
kernel2113lines/205603bytes saved at
/tmp/ksp-deck-previous-kernel-32952dec-20261027.log. No OOM-kill or runtime
GPU-reset evidence there; exact driver defect and any mod/leak unproven.
New bootaa1c9c6e snapshot uptime1862s: RAMavailable121MiB, swap8.40GiB,
zram full, GTT7.28/8GiB, VRAM0.78/1GiB; no inspected KSP/gamescopeD threads,
DXVKordinaryfutex/poll and memory PSIavg10~0.19%. Tight capacity, not proof
of an active new lockup. Structured snapshot at
/tmp/ksp-deck-reboot-followup-20261027.json. Old interrupted SSH job actually
ran early in that same new boot (499s): RAMavailable9.68GiB/swap0 and game
starting. Do not mislabel the later loaded-game reading a fresh idle
baseline, or infer a leak from different loading/scenes. No settings,
game controls, processes, power or kernel configuration were changed.

2026-10-27 lateral braking and Minmus minimum-correction handoff implemented:
lmBrakeLateralThrust is shared by live fixed-site economy-style braking and
landing_prediction; landingDeorbitLeadPolicy passes the actual body-fixed
target. Up to15deg horizontal yaw preserves vertical/total thrust; weaker
stage authority sets correction time, cos15 is reserved in descent planning,
and correction fades by18m/s. No new powered simulation or terrain queries:
flight uses cached TARGET_ELEVATION via ALTITUDEPOSITION. Flexible/blind/
divert/legacy modes and actual-facing/staging/terrain guards remain.
Staged Mun1.2km cross miss ->101m for+4.02m/s impulse; +/-2km ->237/235m
for+9.62/7.77m/s. Single-stage Minmus Flats1.2km ->17m. Independent inertial
RK4 verifies guided predictor within120m. These are simulations, not flight
proof. New12-row/3kB braking history survives late terminal ring rotation;
15s/stage-change memory sampling, same unpowered export gates.
Native Minmus Tundra boot010 onRO9_2815982 skipped0.0715m/s then exhausted
its final checkpoint. Planner now admits a no-burn handoff only on a fresh
safe unburned encounter, valid required plane and capture/reserve fuel;
both phase handlers revalidate, clear retry state, preserve SOI KAC and
advance without prompt/extra wait/burn. BPLANE_MINIMUM_PE_TOL defaults to
normal tolerance; Kolniya/Tundra explicitly1500m with matching7.8..10.8km
capture range. Final SHAPE100m/0.1deg and arrival-plane1deg remain.
All64 routine check files passed92.81s; final cached-elevation change passed
targeted guidance/range/recovery/structural checks. Final optional-plane
policy and both-phase/both-solver minimum handoff checks also pass, along
with midcourse/Pe-recovery/SOI regressions. Native landing and Minmus resume
remain pending. No boot module change required.

2026-10-27 native Mun touchdown on887aa4d: retrieved full adjacent logs and
landingdiag2956003095 to/tmp/kos-mun-landing-2956003 (includes analysis.json).
Hull fix validated4.67m; long-coast lead stable within metres while old radar
size grows1764->3207m. Ignition forecast2956310.2 vs flown2956311.5.
BRAKE ends1265m from refined site (cross1209m, along-424m) at bottom720m,
hs1.5/vs-20. APPROACH then118.86s/~205.176m/s sampled thrust impulse; BRAKE /
alignment~630.472m/s, terminal~53.152m/s. Touchdown guidanceMiss2m vs original
requestedMiss638.8m from deliberate640m terrain shift; remainingDv1102.7.
Do not call the final approach inaccurate or tighten the2km admission to
mask missing lateral control. _landingBrakeSteeringInfo's thrust is purely
velocity-arrest; it reads TR error AFTER choosing steering, for output only.
Both flight and predictor lack target-dependent braking cross-track feedback;
CROSS_PID is constructed but unused in braking. Next fix must share lateral
control with the predictor and preserve all physical/terrain/staging guards.
Detailed diagnostic control ring loses earlier BRAKE/APPROACH samples by
landing; retain representative phase/stage history without powered I/O.
Only logs/notes changed during this inspection; no new flight-control law.

2026-10-27 Mun deorbit follow-up UT2885757..2885817:2km cross cap works
(seed1591m), but powered fitting stops35/64 with normal-10, cross1458m,
downfield54283m/aim68772m, residual-14489m. Diagnostics expose bogus
hull2223..2358m: ALT:RADAR-BOTTOMALTRADAR mixes terrain readings, not vessel
geometry. kOS VesselAlt.GetRadar uses heightFromTerrain or falls back to ASL;
BoundsValue.BottomAltitudeRadar uses BodyTarget/GeoCoordinates terrain.
Forecast now snapshots SHIP:BOUNDS ONCE and uses EXTENTS:MAG plus
(ABSCENTER-SHIP:POSITION):MAG; this encloses physical corners at any attitude.
Pass that same clearance through every ignition probe; keep future terrain /
target clearance and live bottom-radar guidance unchanged. No arbitrary hull
size cap. Log geometric hull, legacy radar difference and origin ASL/radar.
Also added retro-only fallback for a powered solve with acceptable cross-track
and out-of-band along-track residual when coupled/normal-only directions
stall. Reuse existing measured retro probe, keep time/normal fixed, use
bounded/backtracked steps and unchanged global64 cap/reserved validation.
Each changed footprint still needs fresh powered/terrain/light/fuel admission.
All62 routine check files passed in68.82s. Final origin/radar diagnostics,
invalid-bounds and full-forecast radar-invariance changes passed targeted
range checks. Corner/rotation and capped-normal synthetic regressions pass;
no exact flight replay or native success claimed. Rerun saved target
from orbit after update. Prior3-day pass ranking policy is unchanged.
kOS API references: https://github.com/KSP-KOS/KOS/blob/develop/src/kOS/Suffixed/VesselAlt.cs
and https://ksp-kos.github.io/KOS/structures/vessels/bounds.html

2026-10-27 Deck kernel hang (separate from earlier Unity access violation):
Read dmesg via SSH; first warning5039s reports gamescope-xwm1727 blocked122s,
so onset~4917s. gamescope-xwm anddxvk-cs5232 wait atttm_global_swapout mutex;
kernel says likely owned bydxvk-submit5230, which waits at__drm_exec_lock_obj
while TTM evicts graphics buffers. Repeats614s then reports suppressed.
Strong evidence of graphics-memory locking deadlock; exact bug not pinned.
No accompanying OOM-kill/Oops/runtime GPU reset. RAM~157MiB available; zram
full7.2GiB, disk swap2.6GiB; KSP RSS1.94GiB/swap7.65GiB; GTT8.22GiB allocated
against8GiB budget (counts overlap, not additive). SteamOS3.9.5 stable / kernel
7.2.7-valve2, ttm pages_min/limit2097152. Do not call this a proven mod leak,
claim an arbitrary upstream fix applies, or blindly increase TTM/swap limits.
Raw log and summary in/tmp/ksp-deck-dmesg-20261027.txt and
/tmp/ksp-deck-hang-20261027.json. No remote settings/process/power changes.

2026-10-27 operator explicitly requests wider sideways tolerance after the
missed Mun pass. RO9 mun_landing_return now sets the existing configurable
DEORBIT_CROSSTRACK_AUTHORITY_KM to2 (was0.5). Latest best native rejected
candidate was1.563km cross at the10m/s normal cap; it may now proceed to full
powered/terrain/light/fuel validation, not automatically burn. Keep preferred
250m, locked target, TARGET_TOLERANCE1500m, normal10m/s and trial64 unchanged.
This supersedes the earlier500m profile-specific hard-limit instructions;
other profiles keep their limits. No new global policy or bypass is added.

2026-10-27 RO9-mun2 boot027 follow-up: pre-coast lead119365m / footprint
118214m passed; pre-burn footprint stayed118214m / cross220m but ignition
moved2885843.3->2885830.1 and lead rose126363m, residual-8149m. No burn.
This is forecast/gate drift, not TR footprint drift. Existing logs do NOT
prove which terrain/clearance input changed. New lead rows log ignition geo,
ASL/target/local terrain/hull/V gate and node components to distinguish it.
Targeted coasts now wake300s ahead for landingDeorbitNodeReady: same attached
node, fixed UT/normal/radial/target, retro-only bounded powered-residual probes.
At most7 forecasts /3 iterations, <=5m/s per step and10m/s total, original
2..120 retro limits; no global search budget reset. Full fresh admission and
terrain on each candidate, light on final acceptance; physical/throttle/
interrupted-burn/deadline guards; restore original prograde on any failure.
Keep original90s final revalidation as well; no further late refit after its
deadline. Executor refreshes burnDV/duration/start after a successful change.
No tolerance relaxation or cache gate. All62 routine checks passed in68.90s;
final body-change stop guards also passed targeted solver checks. Native
recovery still needs testing.

2026-10-27 explicit operator override: "remove the blackout protection,
it's a risk we have to take." Removed both mandatory whole-descent cache
checks from executeDeorbitNode and the unused landing_handoff library.
Do not restore that admission gate without a further request. Post-burn
LANDING reboot uses normal library sync/cache; missing code during a blackout
can still prevent descent. Keep cached guidance tracks and conditional
LANDING providers, plus all trajectory/radio-site/terrain/fuel/attitude/
staging/cutoff guards. All62 routine check files passed in65.12s; native
descent remains unvalidated. No installed bootstrap update is required.

Native RO9_2518776 boot025 on88feef6 validated the normal-only fallback:
736m cross became0m at18 trials. Five powered forecasts produced an accepted
15.79m/s node in58/64 trials, final cross116m and modeled along-track
residual-1212m within1500m. Kerbin elevation11.55deg; code-cache admission
alone blocked ignition. Operator explicitly accepts that loading risk.
Deorbit planning has native evidence; descent accuracy/fuel use still need
flight validation. Preserve the retained node for normal revalidation.

2026-10-27 RO9-mun2 follow-up on53e23f0: reloaded save reuses boot023 log,
nowUT2871244.7..2871292.6. First pass stops at736m cross/downfield12827m,
retro32.33/normal-5 while total normal cap10 remains. Remaining passes are
worse;64/64 no acceptable seed. This is distinct from preference starvation.
Added measured normal-only fallback when downfield is already in-band and
the coupled response is singular, bounded-out or fails its line search.
Reuse the existing normal probe; keep time/retro fixed, max5m/s per step,
total normal cap/fuel/lead/trial/reserved-forecast guards unchanged, accept
only improved freshly evaluated merit and normal hard admission afterward.
Do not assert TR staleness/noise as the native cause without probe evidence.
New refine-stop rows expose response deltas; success logs identify method.
Synthetic nonlinear/singular/both-sign/range-backtracking/cap/reserve cases
and actual full-search fixture reproduce64-trial abandonment without the
fallback and pass in16/64 with it. Native planning subsequently succeeded
in boot025 as recorded above; landing still needs flight validation.

2026-10-27 RO9-mun2 preference starvation: native RO9_2518776 boot023
endsUT2884581.6 in14.5x15.1km polar Mun orbit. First candidate cross368m
passed the500m hard cap, but pursuit of the250m preference spent64/64 and
left poweredPass=0/geometryReason=not-checked. Do NOT widen either tolerance
or reset/increase the trial cap. _targetDeorbitRefineDone now stops geometric
polishing at hard admission for POWERED_LEAD>0; the outer search shares this
predicate and hands the first admissible/radio-accepted seed to mandatory
powered fitting. Legacy non-powered preference behavior stays unchanged.
New seed/trials-left logs distinguish this handoff; zero forecasts report
powered-validation-budget-exhausted. Regression ablates the stopping policy
to reproduce64/64/no forecasts, then validates the same368m synthetic seed
with actual outer/Newton/powered code in33/64/four forecasts. Not a native
orbit replay. Physical cross/normal/fuel/radio/model gates remain. The later
operator override above removes the separate offline-cache/storage blocker.

2026-10-27 Minmus3 blackout after deorbit: operator reports missing
payload_landing at15km, no radio, no preburn save; declines command/rescue
attempt. Leave that flight alone. Native RO9_2460361 boot026 has13,719bytes
free in LAND_DEORBIT; archive KSM measurement adds59,130bytes for landing /
tracks / return_setup. Whole-set storage does NOT fit the current layout.
A whole-descent cache guard was initially implemented, then removed by the
explicit operator override recorded above. Normal band loading still retains
both dynamic tracks and conditional return_setup; _landingEnsureStateTrack
keeps cached files and only syncs an absent file. Smaller code/storage use
remains desirable, but must not block deorbit on cache readiness.
landing_radio owns shared AUTO/DIRECT/RELAY/OFFLINE policy. AUTO requires
direct Kerbin for Mun/Minmus unless declared in LANDING_RELAY_BODIES; legacy
LANDING_REQUIRE_KERBIN still applies elsewhere. Declared relays supersede
that legacy flag in AUTO; DIRECT always requires Kerbin. Defaults: no relays.
cmd/landlight omitted radio arg inherits; explicit0/1 saves OFFLINE/DIRECT.
After commitment, explicit diversion requireKerbin0 remains valid; do not
abort a falling craft for missing radio. There is no pre-burn cache gate.

2026-10-27 aerobrake fuel follow-up: native RO9_2446359 boot027 first
spent370.31m/s and retained10.03m/s in transfer stage3. Operator separated
it manually; stage2 DID replan/burn619.27m/s, ending52.7km Pe/77.5km Ap.
Operator confirms survival/touchdown. Automatic staging is NOT validated
by that manual event. The old active-stage reserve was wasting disposable
fuel. aerobrakeApFuelPolicy shares the COMPLETE _aeroStagePlan hardware/
successor-fuel audit; only its depletion requirement is optional for fuel
eligibility. A funded successor holds the repair allowance while the active
stage can spend down to zero; both own and stock estimates must be<=1m/s
before automatic separation. Last/unaudited stages still keepMAX(10,config).
Recheck successor identity/funding before committing; the live lock always
keeps the craft-wide reserve, plus its frozen active-stage reserve. No
hardware scan in the powered lock, no in-atmosphere staging or same-pass
rearming. Pre-entry wait now responds to manual staging and replaces KAC
before fresh planning. A pre-entry powered arc also refreshes its alarm:
native stage2 entry moved from predictedUT2841863 to actualUT2842262 after
the finite burn. Source regressions are not native validation of these fixes.

2026-10-27 landing-route comparison: landing_route now owns LAND_PREP_*
defaults and landingPrepTargets (moved from landing_orbit, unchanged goals).
Its small dependency closure excludes maneuver/SHAPE/powered controllers.
cmd/landingroute archives a read-only snapshot; phaseLandPrep logs it before
planning. Reference only: two apsis-transfer orders, ideal Ap deorbit plus
ground-relative surface stop, periods/latitude crossings and a constant-g
initial-acceleration sensitivity allowance. Do not let these estimates
authorize a burn or bypass target longitude/terrain/staging/native footprint
checks. LAND_PREP_RESERVE_DV is a post-preparation floor, not a post-landing
return floor. Preserve that distinction in reporting. Kolniya example:
45.46m/s preparation,226.03 direct vs230.14 prepared ideal total at equator,
crossing60.36->13.96km and period20200->3028s. Operator confirmed the original
Kolniya orbital objective complete; landing/second orbit/return remain open.

2026-10-27 collection audit: fixed cached edits in bplaneClearRetryWait
(consume waiting/alarm), landingAwaitLitGroundTrack (replacement alarm before
solar), and hopWaypoint (replace/append the outer route list). Copy before
editing; nested objects here stay read-only. Shared state semantics remain
unchanged. check_state_collections executes actual stateGet/stateSet with
JSON disk/reboot boundaries, interrupts before later writes can mask a lost
flush, and removes each copy to reproduce the failure. No earlier native
flight incident is attributed to these bugs without its corresponding log.

2026-10-27 Tundra XING boot004: RO9_2815982 at UT2816238.4 resumed a4.437m/s
expired node (ETA-25.2,pending=false,burn_phase empty), not a transfer plan.
PARK advanced at UT2816224.8 in72.7x78km: its90% Pe gate can pass while MJ
is still circularizing. PARK now waits for MJ ASCENT:ENABLED to clear,
then verifies physical cutoff and the orbit again before advancing.
120s timeout/Abort stops controllers and holds; never deletes a node.
Native testing proves this installed Addon(MJAddon) has NO top-level NODE
suffix. DLL strings and newer online documentation did not prove runtime
availability. Use ASCENT:ENABLED, which includes its circularization lifecycle;
the regression fixture deliberately omits NODE. Do not reintroduce it.
Current inflight XING still needs operator deletion of its stale node and
REBOOT. Keep transferDepartureReady's real arrival corridor unchanged;
hasTargetPatch=False means PeKm=-0.001 was a sentinel, not a solved Pe.

2026-10-27 emergency capture: aerobrake_guard shares live frame/attitude
interlocks with optional assist. Capture aligns at zero, tracks live orbital
velocity, keeps fuel/Pe/capture stops, scopes the shared2000IPU/log deferral,
and verifies cutoff before clearing aerobrake_capture_active. No stages fire.
Reboot recovery cuts off and holds once; an outbound hyperbola on the next
explicit reboot can retry before solar coast. Capture's duration bound is
wet mass/flow, not an arbitrary dV cap. Native behavior remains unverified.

2026-10-27 Tundra/survey mission: RO9 minmus_tundra_survey_return requests
397272/9300m,116.6deg,LAN337,AoP270. User clarified3200-6600m are ABOVE
thresholds, not an altitude band. Use >6600m for every site, keep9km floor.
SCIENCE_OPS_RUN_ALL defaults1; this profile0 reserves empty thermometers at
orbital holds. Operator explicitly removed the prelaunch thermometer/storage
gate and its survey_hardware helper; do not reinstate it.
ORBITAL_SURVEY owns a separate band, shares lmGroundGeoAt/coast_wait/solar/
cutoff, never maneuvers. Survey-first retains the broad retrograde plane;
LAND_PREP lowers Ap once. Five coords and landing coords are separate.
1km overhead radius is explicit policy, not a discovered contract radius.
Stock ScienceExperimentModule DEPLOY/HASDATA/RERUNNABLE and retained
ScienceContainerModule COLLECTALL are documented APIs. RESET only after
HASDATA becomes false; a declined duplicate must remain intact, using another
sensor or holding. Observed deployment is NOT a contract completion API.
After five observations advance only to SCIENCE_OPS_LOW/manual tick review.
Copy nested DONE list before mutation/stateSet. KAC before solar on every
resident wait; no-KAC remains a clock wait. Native APIs/flight still unproven.

2026-10-27 generic landing preparation: LAND_PREP -> landing_orbit is a
dedicated band sharing orbit_shape/maneuver/roles/coast_wait. It changes the
special orbit into a low landing parking orbit, independently of target
selection. Default automatic Pe preserves an already-low safe Pe; Ap is10km
higher. Retain the current plane unless LAND_PREP_INC/LAN is explicit; use
real plane intersections through shapeNextBurn, never assume Ap is a node.
Scope planner tolerances/floor/minimum and BURN_STAGE_LIMIT, restore them on
every normal return, and keep the original SHAPE goals/ledger untouched.
land_prep_budget stores context, spent, owned node UT and reserved cost in
one state update. Before mutating a stateGet Lexicon COPY it: stateGet returns
the cached object and stateSet can suppress a flush of that same object.
COPY is shallow; nested edits need separate copies. Owned unflown nodes
resume without double charging; started burns hold until explicit shaperetry
(now SHAPE or LAND_PREP, same body/node/idle guards). The phase never removes
foreign/started nodes. Only its newly rejected unflown node is removed.
Generic completion precedes target-specific deorbit checks. Inflight missions
already in LAND_DEORBIT route through their newly added LAND_PREP when the
flight/body/mission ready marker is missing; committed descent is untouched.
Check the next band's full local closure without loading it here; use the
shared KAC-before-solar clock wait for a missing-link cache handoff. New
phase loading requires a connected boot, no installed bootstrap update.
Minmus3 boot021/022 already in9.3x397.2km/i63.39 got repeating~40.2km site
misses. Generic defaults with9km floor produce9.3x19.3km/i63.4 (~45.5m/s,
period20200->3028s in the ideal fixture). Its deorbit geometry survey now
considers48 passes;4096 geometry/64 native trial caps remain. Source fixtures
do not prove native cache size, plane execution or final targeted touchdown.

2026-10-27 return audit: native RO9_2446359 boot019 UT2783434 entered
AEROBRAKE at Kerbin Pe53.135km/Ap35038.7km. Its generated local profile
saved AP_BURN0 (despite craft default1), descent_decoupler at6km; actual
saved hardware has only return_decoupler stage1 and lander_decoupler stage2,
both attached, and retained descent_chutes/CPU. aeroassist now accepts an
optional final-descent tag, validates attached separator/CPU/chutes and
stopped controls before saving ONLY policy/tag overrides. Does not stage,
ignite, reboot or change altitude/phase. Final separation is still AFTER
AEROBRAKE's captured/slow handoff. Between-pass staging now has its own
`aerobrake_staging` library, outside the powered controller. RO9 approves
only its two named boundaries; other vehicles default to an empty list.
At the next entry-prep wake require bound orbit, off rails, >1km above atmo,
>60s entry lead, corridor/pressure/idle controls, adjacent tagged separator,
retained CPU/chutes, one conventional departing/arriving engine and audited
slot modules. Native Part:STAGE also labels inert tanks/legs, so a part-count
whitelist is wrong. Recognize their known passive modules; only permit
main_fairing deployment on the discarded side, never retained protection.
Require both stock and own-stage mixture dV near the repair allowance,
and next-stage mixture fuel above it. Verified cutoff precedes persisted
one-attempt-per-separator UID and STAGE; recheck context/hardware after state
I/O, verify retained-vessel identities without reading detached part suffixes,
hold on failure and never repeat a recorded event. Refresh KAC before fresh
next-stage planning. No in-atmosphere handoff or same-pass burn rearming.
Serialize tag policy through both generated return legs; native staging and
compiled size remain unvalidated. The legacy emergency capture burn has a
separate alignment/watchdog gap queued in TASKS.md; do not confuse its
unconditional throttle lock with the guarded optional assist.
Native solar panel is supported ModuleDeployableSolarPanel, so unavailable
was not Kopernicus renaming: bootPlannedMissionLibs runs BEFORE the craft
adds solar via LIBS_EXTRA; generated return profile lacks that extra and
old AEROBRAKE closure had no solar. Declare it explicitly in dependencies,
not a bootstrap workaround. Warning now distinguishes missing helper/panels.
After atmospheric exits/capture burns, refresh the owned entry alarm using
aerobrakeApEntryEta and use the same crossing for solar preparation. Initial
and post-correction setup share that helper. Native stage sequence, next-pass
alarm and solar attitude still require flight validation; see TASKS.md.

## The language (kerboscript, `.ks`)

Looks like Python/JS; is neither.

- **Every statement ends with a period.** Forgetting the `.` is the #1 error.
- `SET x TO v.` assign · `LOCAL x IS v.` declare · `PARAMETER p.` args
- `LOCK x TO expr.` binds to a live expression (re-evaluated every tick);
  `UNLOCK x.` releases. `LOCK STEERING` / `LOCK THROTTLE` fly the ship.
- `WHEN cond THEN { ... }` is an async trigger; it runs **once** unless the
  body executes `PRESERVE.` (or returns true).
- `LEXICON()` = dict, `LIST()` = array, `delegate@` = function reference,
  `:CALL()` invokes one.
- **Never write `IF NOT DEFINED name { ... }`.** Native kOS rejects it at
  the opening brace. Use `IF DEFINED name { } ELSE { ... }` for a missing
  variable. Flight-found in boot at BOOT_LIB_RAN, fixed by the operator in
  574ce79 with matching compiled boot. `make check` rejects NOT DEFINED in
  executable source; comments/strings and ordinary boolean NOT are allowed.
- Identifiers AND string comparisons are case-insensitive — never add
  `TOUPPER`/`TOLOWER` just to compare.
- **No escape sequences in strings.** `"\""` is a syntax error (flight-found)
  and there is no way to embed a double quote in a string literal. When
  printed text needs quotes, use single quotes (`PRINT "RUNPATH('0:/cmd/x')."`)
  — or `CHAR(34)` concatenation if it must be exact.
- **Never use bare `r`, `v`, or `q` as variable names** — they shadow the
  `R()`/`V()`/`Q()` rotation/vector/quaternion constructors. Use `rMag`,
  `rVec`, `vel`, `res`, etc. Be equally careful shadowing bound names
  (`up`, `north`, `body`, `target`, `alt`, `eta`).
- `LOCAL FUNCTION` is file-private; `GLOBAL FUNCTION` is exported to the
  whole CPU. Use `@LAZYGLOBAL OFF.` in new libs.
- **Wrap every command's executable body in a `LOCAL FUNCTION` and invoke
  it once at the end of the file.** Keep script `PARAMETER` declarations,
  directives and global defaults at file scope; put bootstrap/loading and
  command logic inside the entry function, with helpers nested as needed.
  Apply this to executable archive helpers such as `lib/burn_check.ks` too.
  `RETURN` is legal only inside a function or trigger, never at file scope;
  an `IF` or loop does not make it legal. Flight-found: `burncheck` failed to
  compile because its archive helper had guarded top-level returns
  (2026-10-16). `make check` now enforces command wrappers and return scope.
- No exceptions; errors crash the program. Guard division, `ARCCOS`/`SQRT`
  domains, and `NORMALIZED` on possibly-zero vectors.
- **Coordinate frames are treacherous.** KSP's frame is left-handed and
  conventions (e.g. `FACING:ROLL` range, orbit-normal direction) are easy to
  get wrong from memory. House pattern: derive signs **empirically at
  runtime** — build both candidates and pick the one matching a measured
  reference (see `_normalMirrorSign` in `lib/orbit_shape.ks`, the rotation
  sense probe in `planPlaneMatch`, `HDG_BANK_SIGN` in `lib/airplane.ks`), or
  use cross-product-free identities and numeric differentiation of
  `POSITIONAT` (see `lib/arrival_bplane.ks`).
- **Separately compiled system locks can collide.** Native2026-11-01 boot
  crashed loading deorbit_burn: both it and thrust_cutoff had
  throttle`0-2090fc22 in their real KSM files, from LOCK THROTTLE TO0 at the
  same line/column/containing scope. Upstream Compiler.ConcatenateNodes hashes
  compile count/source position/scope/tokens, not the source path;
  CompiledObject prefixes @ labels but leaves these named labels unchanged.
  Deorbit's zero locks now use an immutable provider-specific local variable.
  Do not restore a colliding literal, remove a cutoff, or merely shift lines
  as the fix. Source tests cannot establish native compiled-label uniqueness.
- **Never use `VELOCITYAT` to plan a future burn.** Its frame is offset
  by the body's own motion between now and t — flight-proven ~62 m/s at
  the Mun over a 2148s ETA, enough to flip a planned apoapsis burn
  retrograde. Use the numeric `POSITIONAT` derivative (`_velAt` /
  `_velMagAt` in orbit_shape/maneuver). The error hides at periapsis
  (drift ⊥ fast velocity) and bites at slow, far-future burn points.
  Corollary: `nd:ORBIT` (the game's own node propagation) is
  trustworthy — refine against it rather than against predictions.

## Hard constraints

1. **Storage**: OCTO cores have 10,000 bytes; large cores ~100 KB. Source is
   compiled to KSM before upload, so comments/whitespace in `.ks` are free —
   only compiled size matters.
2. **No archive in flight**: outside KSC link range nothing can be fetched
   from `0:/`. Anything a mission may need offline must be loaded at boot;
   operator commands are archive-only and require a link.
3. **Reboots happen** (power, quickload, scene change, band reload). Every
   phase must be resumable from `1:/run/state.json` via `stateGet`/`stateSet`
   — never raw file I/O for mission state.
4. **`boot/boot.ks` is initially installed in the VAB.** Changes to it require
   an installed bootstrap update; syncing `boot_lib` alone cannot change its
   top-level actions. `cmd/updateboot.ks` compiles the archive source in kOS,
   copies to an alternate local boot slot, then selects CORE:BOOTFILENAME.
   It requires a link and zero physical/raw/pilot throttle, preserves the old
   selected file, and leaves reboot timing to the operator. Other code
   (including `boot_lib`) re-syncs at connected boots.
5. **Bands load the libraries of EVERY phase in the band**, not just the
   mission's. Code used by only some missions goes in its own phase/band
   (costs those missions one reboot; costs everyone else nothing) —
   `payload_release`, `duna_entry`/`ike_setup`, and the split landing tracks are
   worked examples.
6. **There is no kOS compiler or KSP flight runner here.** `make check` runs
   structural and source-driven Python fixtures; `make audit` reports band
   complexity and unresolved handlers. These supplement syntax inspection
   and flight testing in the game, not replace them. Be
   conservative in mission-critical paths, log generously (`STATS` lines),
   and prefer self-correcting loops (re-measure → re-plan) over open-loop
   precision.
   Routine individual checks should take less than one second. Optimize the
   fixture harness before reducing frequency; preserve assertions, integration
   steps and tolerances. `make check-times` profiles files and individual calls;
   it defaults to one worker for comparable measurements. Routine `make check`
   uses up to four isolated processes; set CHECK_JOBS=1 for serial comparisons.
   Cache only exact immutable source/code, never live fixture values or mutable
   public parse trees. Keep deterministic output, all failure statuses and
   per-file process isolation. Implicit worker BLAS pools default to one thread;
   explicit developer environment settings remain authoritative.
   Operator-approved verified-result reuse (2026-10-31): routine make check
   can reuse passes whose traced input hashes, missing paths/directories,
   Python code/environment/interpreter and imported module files still match.
   Never reuse failures or uncertain external operations. Label cached files;
   make check-full/check-all/check-times run fresh. This is a test-result cache,
   not permission to memoize live fixture/control values or weaken assertions.
   `make check-all` includes the explicitly requested `make check-slow` pass.
   Run that full pass when changing the direct-ascent predictor or its harness.
   The routine pass retains direct-return context, conic and orchestration checks.

## Architecture in one screen

- **Boot**: `boot/boot.ks` → syncs `boot_lib` + `dependencies` → preamble
  libs → EVA/`CORE:TAG` routing (`roles/`) or vehicle script (`craft/`) →
  selected mission id persisted in state; profile copied to
  `1:/missions/<vehicle>/` and run as planning `SET` overrides → mission
  phase band synced/compiled/run → vehicle defaults/main loaded → profile
  re-run so mission/body overrides win → stale terminal input drained,
  post-boot manual-mode window → resume. Boot replans band libs every time;
  do not persist derived lib lists such as `lib_band_libs`.
- **Phases**: profiles own `SEQUENCE`; `runPhases(map)` dispatches by the
  persisted `phase` key; handlers call `nextPhase(seq)`. Sequences cannot
  repeat a phase name (lookup is by value) — multi-hop routes use the `GOTO`
  continuation phase instead. Shared handler naming convention:
  `PHASE_NAME → phasePhaseName`, bound by `lib/dependencies.ks` after the
  phase's band is loaded.
- **dependencies.ks sections**: `dependencyLibs` (including the `core` preamble),
  `dependencyPhases`, `dependencyBands`, plus the phase-handler binding
  waterfall.
- **Missing handler** in `runPhases` ⇒ band-change request (`reload_*` state
  + reboot), not an error — that's the progressive-loading mechanism.
- **Vehicle contract**: craft scripts `SET` hardware defaults and expose
  `main()`; profiles own phase/library planning and final mission overrides.
  Role scripts may still expose `bootVehicleLibs()` for profile-less support.
  Runtime config overrides live in `1:/run/mission_overrides.ks`, which is
  an ordinary `SET NAME TO value.` script applied after the mission profile.

## Map of the important code

| Area | Files |
|---|---|
| Boot/loading | `boot/boot.ks`, `lib/boot_lib.ks`, `lib/dependencies.ks` |
| Phase machine | `lib/phases.ks`, `lib/resume.ks`, `lib/state.ks`, `lib/logs.ks` |
| Ascent | `lib/launch.ks` (MechJeb), `lib/countdown.ks` |
| New maneuver pipeline | `lib/goto_plan.ks` (routing), `lib/arrival_bplane.ks` (B-plane MCC/refinement), `lib/orbit_shape.ks` (closed-form shaping), `lib/maneuver.ks` (node execution), `lib/maneuver_plan.ks` (single-burn planners — split out so burn-only bands like BPLANE/SHAPE skip the planner weight) |
| Transfer planners | `lib/xfer_plan.ks`, `lib/maneuver_transfer.ks`, `lib/maneuver_intersystem.ks`, `lib/lambert.ks`, `lib/lib_bplane_math.ks` |
| Legacy/rescue maneuver libs | `lib/maneuver_targeting.ks`, `lib/maneuver_orbit.ks`, `lib/maneuver_rendezvous.ks`, `lib/maneuver_mcc.ks` |
| Payloads/landing | `lib/payload_ops.ks`, `lib/payload_release.ks`, `lib/payload_landing.ks`, `lib/landing_main.ks`, `lib/landing_deorbit.ks`, `lib/deorbit_targeting.ks`, `lib/aerobrake.ks`, `lib/descent.ks` |
| Duna/Ike | `lib/duna_entry.ks`, `lib/ike_setup.ks`, shared `lib/duna_ike_config.ks`, `missions/Espoir/` |
| Optional assist previews | `cmd/assistcheck.ks` refines existing chains; `cmd/assistsearch.ks` loads archive-only `assist_search` / `assist_search_native` / `assist_preview` to acquire opportunities around a node |
| Atmosphere craft | `lib/airplane.ks` (assists + `airplaneMain`), `lib/ssto.ks`, `lib/drone.ks`, `lib/rover.ks` |
| Telemetry | `lib/observe.ks` (archive-first), `STATS` lines in every planner |
| Operator | `cmd/` (see README table); `cmd/airtest.ks` is the assist tuning card |
| KSLib vendored | `lib/lib_navigation.ks`, `lib/lib_circle_nav.ks`, `lib/lib_enum.ks` |

## Conventions

- 4-space indent, no tabs. File header: `// ====` block with name, purpose,
  archive path.
- `LOCAL FUNCTION _name` private (underscore), `GLOBAL FUNCTION camelCase`
  public. (Some pre-refactor GLOBALs in `maneuver_targeting.ks` still carry
  underscores — rename when that solver is retired, not before.)
- Logging: `mLog` info, `mLog("STATS ...")` persisted decision metrics,
  `mLogError` + `yieldToPrompt()` for operator-needed halts. Phases log a
  `STATS ... setup` and `... result` pair. Logs are per-boot/per-core
  (`boot_###_<core>.log`). STATS and non-INFO events are saved by default;
  full INFO chatter is opt-in via LOG_INFO_TO_FILE. Respect the local
  LOG_FILE_RESERVE_BYTES budget; keep per-tick diagnostics out of STATS.
- **Config is globals, not a safety wrapper.** Defaults live as `GLOBAL X IS`
  declarations in the file that owns the behavior, craft/profile scripts
  override with `SET X TO value.`, and libraries read `X` directly. Boot may
  run the selected profile once to discover `SEQUENCE` / `LIBS_EXTRA`, then
  runs it again after the selected library band loads so profile values win.
  Do not add
  `CFG:HASKEY`, string-key config helpers, `TOUPPER`/`TOLOWER` comparison
  wrappers, or defensive "optional config" layers. If a config symbol is
  wrong or missing, crashing loudly is better than hiding a latent mission bug
  behind bloated fallback code; git blame and flight logs are the debugger.
  If a config name would collide with a kOS global, add a trailing underscore
  (for example `TARGET_`) to mark it as ours.
- Parts are found by VAB tag (`SHIP:PARTSTAGGED`), never by index.
- Retry pattern for burns: plan → `executeManeuver()` → on failure wait,
  replan, cap attempts at `MAX_RETRIES IS 5`. **XING exception:** once
  `burn_started` is persisted, a failed/reboot-interrupted departure must
  preserve its node and hold (or accept a valid arrival handoff), never
  blindly plan another parking-orbit departure. Stage transitions happen
  inside the same executor call and retain the original node/progress.
  A late zero-thrust sample must re-enter recovery, never bypass staging
  with a no-thrust abort. The bounded automatic stage sequence falls back
  to a live manual-recovery wait. After a terminal hold, only the explicit
  `cmd/resumeburn.ks` request permits XING to continue the retained node now.
  `burn_departure_*` survives burn cleanup and is cleared only after
  `nextPhase` saves the phase beyond XING. On reload, inspect the actual
  encounter first; never interpret a cleaned-up flown departure as unflown.
  Release throttle/steering locks after cutoff before archive log I/O.
  Temporary maneuver thrust limits must snapshot exact per-engine values by
  UID before mutation and restore at idle exit/boot. Keep the hardware restore
  intent outside `burn_*` so resetting an attempt cannot lose it. Never infer
  an interrupted legacy engine's original percentage or reset all engines to
  100% automatically; `cmd/enginelimits` is an explicit operator override.

## Working in this repo

- Mission profiles are KerboScript files in `missions/<vehicle>/`; each is a
  list of `SET NAME TO value.` statements.
- Console instructions must use runnable `cmd/` scripts for library helpers.
  Embed calls such as `missionOverrideClear()` in a script that loads its own
  boot preamble; do not ask the operator to call them at the console after
  another script exits.
- Launch timing: PRELAUNCH chooses/persists `launch_window`; the small
  shared `launch_window` library waits after LAUNCH has loaded. Do not wait
  until the window and then reboot. `LAUNCH_PLANE_LEAD` calibrates ascent
  geometry only; PARK's `planeErr` and planned/actual liftoff UT are the
  calibration evidence. Launch-east-now clears timed-plane intent.
- Boot/storage mental model: state must preserve intent, not bulky derived
  products. Persist `mission_id`, `phase`, runtime progress markers, and
  reload intent. Do not cache computed band libs. If an upgraded vessel is
  wedged by old state, `RUNONCEPATH("0:/cmd/trimstate.ks").` removes the stale
  `lib_band_libs` key without loading the full boot stack. In-flight leg
  setup that defines a whole next mission (e.g. `return_setup`) must create or
  copy a compact local profile at `1:/missions/<vehicle>/<id>.ks` using literal
  `LOG "SET NAME TO ..."` lines for dynamic runpath/flight values — boot
  already RUNPATHs that for the selected `mission_id`. Short-lived overrides go
  in `1:/run/mission_overrides.ks`; the override file is rewritten as a full
  current override set, not accumulated as state.
  Craft/roles/archive profiles must use `bootLibSync`, just like libraries.
  Execute explicit local `.ksm` paths first; accept `.ks` and extensionless
  legacy craft files offline. The old installed bootstrap raw-copied craft
  to `1:/craft/RO9`, while its resolver required an extension, causing the
  reported empty-main offline boot. Updating boot_lib fixes discovery;
  updating the installed boot fixes uniform craft compilation. Normalize
  both `.ksm` and `.ks` cached mission IDs, and invalidate stale `.ksm` when
  regenerating a local source profile. Do not compile mission_overrides.
- Transfer-planning mental model: for
  `XING,BPLANE,COAST_1HALF,REFINE_BPLANE,COAST_2HALF,CAPTURE,SHAPE`,
  `XING` must produce a real target SOI patch, but it should not be treated
  as the owner of exact arrival plane/AoP. `BPLANE` can correct a rough
  hyperbolic encounter using smooth B-plane coordinates; it cannot repair
  a non-encounter. When debugging local Minmus transfers, first check
  `STATS local-transfer ... patch=` and `STATS soi-refine ... finalPatch=`.
  If `patch=False`, element targeting will report `no-patch`/`PeErr=10000km`
  because it has no target-body orbit to measure, not because the requested
  final orbit is impossible. Patch-chain searches are direct-transfer by
  default: a wrong-body intermediate encounter (for example Mun before a
  Minmus target) is rejected unless `ALLOW_GRAVITY_ASSIST=1` is explicitly
  configured for future assist planning.
  Local `XING` scans `TRANSFER_SCAN_LOOKAHEAD_HOURS` from now (default 6h),
  capped by `TRANSFER_SCAN_STEP_MINUTES`, so missed-burn rescue replans do
  not search whole high-orbit periods before trying a correction.
  Local XING refines the selected departure to CAPTURE_PE with a three-axis
  minimum-norm Pe solve, then requires positive Pe within TRANSFER_PE_TOL
  (default 2 km). Broad encounter seeds cannot bypass this final gate, even
  with BPLANE downstream. Saved unburned nodes pass the same check; flown
  departures retain existing recovery/handoff rules. Arrival-plane precision
  remains downstream. TRANSFER_DEFERRED_INC_ERR_TOL (45 deg) only influences
  raw seed scoring; do not confuse that with a validated arrival-plane budget.
  Interplanetary `XING` uses Lambert seeds; validate against KSP patch
  creation, ejection dV, escape Pe, and departure/target body frames before
  trusting any analytic score. If a Lambert burn is already near complete,
  hand it forward instead of replanning against an escape trajectory.
- Landing mental model: `LAND_DEORBIT` is its own band and only gets the
  deorbit solver; powered descent lives in `landing_main` plus dynamically
  loaded tracks (`landing_coast`, `landing_brake`, `landing_terminal`).
  Keep it that way. The target is the real landing site, while the deorbit
  solver deliberately aims a downfield phantom impact to preserve braking
  authority. `docs/LANDING_TARGETING.md` is the current design note.
  Economy sites use `landing_light` for future surface Sun/Kerbin geometry;
  `solar_axis` is a ship-frame panel axis, never a geographical Sun vector.
  BODY prediction uses a future local orbit about the CURRENT parent center:
  subtract `bdy:BODY:POSITION` from `POSITIONAT(bdy, ut)`, then accumulate
  parent orbits to a common root (`_landingBodyOffsetAt`). Subtracting two
  raw BODY predictions at different hierarchy levels injects parent motion.
  The old light fixture missed this by moving all bodies together; nested
  native-frame fixtures must preserve the Mun's tidal-lock radio invariant.
  Morning/afternoon Sun preferences never override the direct Kerbin gate.
  Preserve unrelated overrides with `missionOverrideUpdate` when changing
  a target/policy. `cmd/landlight` previews/applies only from an unflown moon
  parking orbit; retained deorbit nodes still pass the executor's light gate.
  An automatic light/radio no-site result must remain in a RUNNING solar
  coast, never a KAC alarm plus yield/Godspeed. landing_light_wait owns only
  context-bound wake intent, not a cached site. The optional forecast mode
  in landingLitGroundTrack is bounded512 samples over a long horizon and
  only estimates a retry; rerun the normal local search at wake. The shared
  coast_wait stayInBody mode stops on departure/new node/unsafe orbit;
  normal arrival waits retain their target-entry termination. Install KAC
  before solar, keep no-KAC clock polling/health checks, and preserve the
  original body across solar setup. Manual landlight apply clears wait
  state/alarm, preview never waits. New code needs a connected boot to cache
  landing_light_wait and its manifest; no installed bootstrap change.
  Flight-found follow-up: ABORT is a persistent KSP action group, not a
  reboot-cleared script flag. An active group skipped the selector's UNTIL
  loop before any search STATS, but the caller misreported a light failure.
  LAND_DEORBIT now explicitly pauses at entry when Abort is on; NEVER clear
  it automatically. Instruct the operator to PRINT ABORT., then deliberately
  SET ABORT TO FALSE. and REBOOT. when ready. Selector revision/admission
  reasons distinguish cancellation, safety rejection and an actual no-site
  result; do not weaken guards based on a generic no-target message.
  RO9's fixed-site Mun profile now explicitly enables normal deorbit10m/s,
  preferred cross250m/maximum500m. The old implicit zero cap applied even
  though economy profiles already opted in. Keep its target lock and do not
  enable flexible/economy landing or waive night/radio policy implicitly.
  Deorbit candidate order is angle-first across windows, so early windows
  cannot consume all trials on their alternate angles before later passes.
  Keep the global64 budget; no guarantee all8 windows receive native trials.
  The fixed-site profile also opts into a geometry-only pass survey over one
  surface rotation (TARGET_DEORBIT_PASS_LOOKAHEAD_ROTATIONS=1, default0).
  Keep the closest scanOrbits minima, anchor each pre-pass window to its UT;
  auto-picker pass context bypasses the survey. Eight consecutive polar
  orbits can all miss after the usable burn for a just-overhead site passed.
  Survey max4096 coarse geometry samples plus bounded minimum refinements;
  no trial nodes. Far-range seeds get six bounded improving-only scalar
  retro steps before coupled timing/normal refinement, within the same64
  budget. Long node coasts install KAC before solar and stay resident.
  Targeted new/retained unflown nodes supply fresh admission callback after
  coast; do not remove terrain/fuel/light checks or change the site to fit a
  bad pass. deorbit_burn declares coast_wait for offline solar availability.
  Native UT2477634 retained-node report: target44.593/-24.926, dv38.5,
  ETA40005s, new powered aim82706m versus actual downfield62904m/cross50m,
  captureDownfield-19808m. Operator thinks it predates a code update and
  explicitly requests replanning. Treat that as a legitimate model admission
  rejection, not proof the new forecast is wrong; do not waive the~20km miss.
  cmd/deorbitretry removes ONLY the next unflown node and vessel Deorbit burn
  alarm, preserving target/phase/mission/return/overrides. Requires stable
  moon orbit, no deorbit or interrupted-burn marker, Abort clear, physical/
  raw/pilot controls zero before/after settling warp. No automatic reboot or
  burn; operator runs it then REBOOT. Additional nodes remain for review.
  Retained-node refusal must recommend this command, NOT landlight apply:
  that command intentionally chooses another site. Admission logs now include
  required aim/min/max/residual plus node UT/dV. New source guards/byte-exact
  state-preservation tests do not prove native landing accuracy.
  On exhaustion print STATS deorbit best-rejected with geometry/light
  reasons, window, both burn components and actual downfield/cross/FPA/Pe.
  Powered RO9 fixed-site Mun landing now opts into LANDING_STAGE_BRAKE_CREDIT1
  and LANDING_ECONOMY_BRAKE1 while retaining FLEXIBLE_SITE0 and geographic
  gates. Only flexible sites suppress H/overshoot gates; descending control
  must not implicitly waive a fixed target. landing_stage_brake is a shared pure budget library; neither it nor the
  shared brake math may pull the landing FSM into the orbital band.
  Credit only bounded current-stage impulse: single controllable engine,
  adjacent serial discard, enabled local tank mixture, rocket equation and
  stock dV minimum. Unsupported/empty/unknown/atmospheric cases fall back to
  the whole weaker-stage stop. Keep full gravity,80% net reserve, separate
  reaction/staging pauses, clearance and live attitude/cutoff guards.
  PLAN_ACC remains the weaker stage; logs expose brakeStageDv and flags.
  Native UT2517847-2518232 fixed-site Mun report: dr18966/Hbrake19046,
  hs525.5,Veta22 but Hsupptrue; ignition dr13189/Hgate19171,~6km late.
  Old V-ETA20s arming suppressed a valid independent modeled H deadline.
  lmHorizontalBrakeGateArmed now shared by flight/planner: valid mass/fuel
  powered fixed-site ranges arm independently; legacy/invalid models keep
  old high-altitude guard, flexible economy still suppresses geography.
  V envelope/attitude/terrain/fuel guards unchanged. hModel logs evidence.
  Same flight ended BRAKE at4960m miss/594m control height/hs0.4/vs-19.6;
  APPROACH then slowed10.3->4.3m/s as its3km altitude ramp shrank, while its
  triangle-time descent estimate ignored that cap. Powered fixed-site recovery
  now uses signed accelerate/cruise/brake timing, response-aware stopping
  distance and coupled stopping-height cap; descend only through surplus
  height and compensate tilt. Keep55m/s/30deg/20% reserve/throttle bounds,
  unchanged final slow corridor and target tolerance. Safe terminal BRAKE
  handoff permits residual<=18m/s only after vertical capture, not during
  unsafe flare. Legacy/flexible approaches retain prior policy.
  Flat constant-thrust source replay:148.5s/283.9m/s impulse vs1166.5s/1923.5;
  target/speed tolerance unchanged, signed/cross starts checked. This is NOT
  native terrain/attitude/mass/fuel or precision-landing validation. A5km miss
  from600m with nearly zero lateral speed cannot be recovered on gravity
  alone: fix the main burn timing first, do not waive the requested site.
  Recovery-only math ships inside landing_terminal's dynamic track, not
  landing_math/orbital planning. Only the cheap H-arming predicate is shared.
  ECONOMY_BRAKE's stopping geometry must match its controller regardless of
  STAGE_BRAKE_CREDIT: full vector above APPROACH_HSPEED, original flare below.
  The separate credit flag controls measured fuel only. Both RO8/RO9 economy
  moon profiles now opt into bounded credit; do not enable POWERED_LEAD or
  disable fixed-site geographic gates just because a mission uses this control.
  Automatic solar orientation validates the cached axis against its saved
  measured peak before searching; reserve forced searches for explicit requests.
  Scheduled mission waits must stay in the running coast loop. KAC KillWarp
  alarms do not restart scripts or resume yielded phases. Early unconverged
  optional B-plane trims with a safe future airless encounter hand off to the
  existing COAST_1HALF/REFINE_BPLANE pair, preserving the midpoint and all later
  burn/plane/fuel gates. Do not replace that with a review alarm plus prompt
  exit or an unrelated indefinite solar hold (operator correction,2026-10-20).
  Pre-SOI coast safety is the parent orbit's clearance/direct encounter and
  a finite wake before arrival; do not apply the target review Pe floor to
  that wait. The actual 8.44 km Mun Pe excluded the previous automatic path.
  A parent Pe inside its atmosphere can also be safe until a moon encounter:
  prove encounterETA+SOI_BUFFER_TIME < time to inbound atmospheric crossing
  using the current ellipse and ETA:PERIAPSIS. Never substitute future Pe
  alone for that timed proof. Unknown/current-entry hazards still reject.
  A converged node skipped by the shared minimum must also keep its mission
  retry: early BPLANE hands to midpoint; REFINE waits/replans later. Do not
  turn that skip into finished-outside-required-corridor or waive the plane.
  Later full-solver failures use the same solar/clock wait from coast_wait,
  then one final check at entry-BPLANE_FINAL_REFINE_LEAD (default900s), bounded
  by the shared arrivalCorrectionLead midpoint plus trailing half burn and
  SOI margins. Long planetary approaches may also use one earlier geometry
  checkpoint; consumed final checks stay consumed across reboots. Do not
  repeatedly halve the remaining time: the operator
  reports4-5 wakes on one Mun trip. Persist waiting/completed checkpoint bound
  to mission/launch/phase/target; boot waits BEFORE a full solve, and ETA jitter
  cannot recreate a consumed final check. Explicit replan/flown corrections
  clear it and its alarm. retry-resume logs solvingNow=True; retry-blocked
  logs after=<rejection>. final-refinement-checkpoint-used can legitimately
  follow a second below-execution-minimum result; it alone does not prove
  a skipped wake. Do not add repeated timers or bypass the shared0.3m/s floor.
  Operator correction (2026-10-22): ARRIVAL BLOCKED must print its reason,
  settle warp at1x and yieldToPrompt, preserving the phase. Do not wait in an
  UNTIL ABORT loop or start a tail solar hold; the operator needs Godspeed
  without toggling the persistent Abort action group. Timed ARRIVAL RETRY
  stays live and automatically wakes; only blocked arrival failures yield.
  Mission admission/window failures yield for intervention; previews/explicit review/interrupted
  burns retain their manual policy. Never accept an unconverged required
  plane just to keep the phase machine moving.
  SOI alarms are separate from midpoint/final retry alarms. Create/refresh
  the native encounter alarm in BPLANE, after successful/partial corrections
  and before coast/solar waits; retry cleanup must leave it intact. Check
  actual KAC TIME as well as saved soi_alarm_ut before reusing an ID: the
  old ensureSoiAlarm fast path bypassed generic expiry checks. Arrival waits
  remove SOI alarms after crossing; no-KAC paths still poll the clock/body.
  Shared coast waits must discard inherited warp on entry and settle at1x
  on every exit. Auto-warp needs the wait's own nonempty, future alarm ID;
  an unrelated future alarm cannot protect a missing/expired wake alarm.
  Clean midpoint health alarms even when warp is declined. User-directed
  hop surface review is explicitly manual: settle2s, set brakes, print
  local RUNPATH("1:/run/hop"[,"waypoint"/"return"]) commands, then yield at1x.
  No N/R listener, invented departure alarm or solar pointing. The local
  prompt script reloads cached libraries/settings: kOS forbids calling a
  program's user functions from the terminal. Actions recheck surface/body/
  Abort and applicable fuel/terrain before rebooting;
  hopReturn starts economy Kerbin return through existing safety gates.
  Timed waits, operator review, and short attitude/
  powered-control ticks have different purposes: do not add KAC to every WAIT.
  Both solver modes must share pre-SOI node creation: settle warp, cap the
  configured node epoch at native entry minus SOI_BUFFER_TIME minus1s,
  require BPLANE_EXISTING_NODE_MIN_ETA lead, then recheck lead/solved entry
  before admission. Do not accept the node's current target-body patch as
  a workaround: that silently changes the correction frame and entry epoch.
- Duna/Ike mental model: `duna_ike_setup` is mission glue, not a generic
  transfer dependency. It performs Duna aerocapture setup, writes the next
  Ike/Duna-entry leg as a local mission profile, and clears reload/band cache
  state before rebooting into the next leg.
- **Commit and push when a chunk of work is done, without being asked.** The
  game's archive folder syncs from the pushed repo; unpushed code is
  untestable. Logical, bisectable commits in short-imperative style. Leave
  unrelated untracked files (e.g. `package.json`) alone.
- Missed Minmus capture recovery (2026-10-23): user reports a predicted
  Kerbin52,446,066mAp/9,895,530mPe/i54.821/LAN82.932/AoP21.140,2261m/s in
  stages595/1012/654 while still in Minmus SOI. These are a diagnostic fixture,
  NEVER flight constants. cmd/kerbinrecover probes the native current/future
  Kerbin patch and vessel/stage dV every invocation. Default check is read-only
  with a verified direct archive diagnostic; apply reuses phaseReturnSetup's
  profile writer via explicit MCC entry, not stable-moon ESCAPE. Existing
  callers default to ESCAPE with their original moon/orbit guards. Apply
  revalidates native patch, Abort/node/interruption and physical/raw/pilot
  cutoff before state/profile edits. Entry53km/corridor52-54km, no forced
  equatorial plane, optional KSC20m/s RETURN_TRIM and existing late-separation
  tags; KSC precision remains unproven. Ideal apoapsis estimate~108.06m/s is
  informational, NOT the actual MCC burn/cost. MCC uses existing SOI alarm/
  live solar/clock wait and checks actual body/Abort after wake before planning.
  Recovery alone enables MCC_RETURN_AT_APOAPSIS (other profiles default0),
  persisted by the shared writer: a stable outbound Kerbin ellipse with no
  future SOI wakes300s before native apoapsis via coast_wait, with its own
  KAC alarm before solar and no-KAC clock fallback. Inbound/unbound/near-apo
  attempts do not wait an extra orbit. Reject another SOI, bad ETA or an
  interrupted wait; keep150m/s correction and50m/s reserve. The same reported
  ellipse needs~156m/s if burned immediately at45Mm versus108m/s at apoapsis;
  do not raise the cap to hide poor burn timing. Native execution unproven.
  Never use a Minmus-frame burn to apply a Kerbin-frame estimate, never bake
  pasted elements into recovery, and do not claim native flight validation.
- Career context matters: this is a hard-mode career save. Don't assume
  parts beyond the unlocked tech (Wheesley-era jets as of mid-2026; no
  RAPIERs yet). Keep new systems engine-agnostic via config globals.
- Flight-test ledger (update as things prove out):
  Latest reviewed targeted Mun archive: landingdiag_RO9_2157921508_boot_014_core
  plus.boot.log. Main brake ended4051m short; APPROACH320s/519.5m/s impulse,
  hover30s/48.7m/s; touchdown requestedMiss2791/guidanceMiss2279/targetShift640m.
  This is physical touchdown, NOT pinpoint success. The20.6km gate matches
  older3s nominal timing; a0a23c8's timing fix gives18.4km at this snapshot,
  fuel-aware gate17.5km vs about17.1km flown. Do not attribute all error to
  mass or apply an unexplained geographic offset. Shared landing_brake_math
  owns the unchanged live/forecast control law. landing_brake_fuel snapshots
  stage-local enabled mixture/stock cap, evolving mass and dry separation;
  landing_prediction integrates it only in orbital planning, not throttle
  locks/live guidance. Stage roles and reserved return fuel remain protected.
  Forecast uses native conic H/V ignition and full controller through capture,
  target-height terrain and ideal attitude; no powered-terrain/touchdown
  guarantee. Independent inertial RK4 agrees within120m in the fixture.
  Assumed345/290s Isp replay gives16.74km/155s vs ~17.05km/154s flown;
  actual engine suffixes missing, so not an exact native reproduction.
  New landing archive engine rows record thrust/exhaust/fuel/dryDrop for that.
  V gravity/reserve/clearance/delay, facing/up, stage and physical cutoff
  remain unchanged. Unsupported precision stacks hold rather than silently
  authorize an old model. RO9 fixed Minmus now opts in with normal10m/s and
  cross500m, retaining its locked coordinates; economy remains flexible.
  Programmed rocket hops use the ORIGINAL mission plus scoped overrides and
  a durable route index, not a replacement profile discarding return intent.
  HOP_REVIEW MUST stop after every landing, including the last; its local
  prompt script explicitly continues, selects a waypoint or returns home.
  User replaced the former N/R listener with Godspeed plus printed commands.
  Never auto-clear
  Abort, repeat an interrupted launch, stage into return, or restore a thrust
  limiter before physical zero. Capture limits by engine UID and persist
  once before liftoff for reboot recovery. Cache both launch/landing/review
  halves only for routes. Default return700m/s is an allowance, not a solved
  return guarantee; stage-only launch/landing budget also has to pass.
  New hops and numerical prediction still require flight tests. Commands
  configure routes without ignition/reboot; prompt actions explicitly reboot
  into the chosen next leg. Cache the return_setup provider for route bands too.
  Return-provider warning follow-up: dispatcher binds only CURRENT phase;
  the earlier idea that this was harmless future-band noise was WRONG.
  Cross-compiled function pointers live as $name*, while DEFINED bareName
  can test an ordinary $name variable and falsely report unavailable after
  a successful load. RETURN_SETUP/SURFACE_RETURN_SETUP now test the scalar
  RETURN_SETUP_LOADED marker assigned at the end of return_setup, not bare
  function names. Missing/stale providers still hold and require a connected
  reboot. No late import/reset of return settings. Fixtures must model the
  scalar/function-pointer distinction rather than assuming DEFINED(name)
  works for any declared function. Audit other cross-library bare DEFINED
  function probes before trusting them. Native reload still needed.
  RO9 minmus_kolniya_flats_return is intentionally not an RO8 clone:
  capture Pe9300/inc63.4, SHAPE Ap397272/Pe9300/inc63.4/LAN79.2/AoP90,
  explicit SCIENCE_OPS hold, then selected Flats waypoint landing. Capture
  leaves LAN unspecified so SHAPE can finish it after the arrival asymptote.
  Confirmed native arrival Pe8.7km/planeErr0.8deg produced a0.1324m/s final
  trim, correctly skipped at shared minimum0.3, then resident checkpoint-used.
  This profile now admits coarse arrival plane1deg (Pe tolerance1000m and
  capture bounds8300-10300m unchanged); mandatory SHAPE still requires0.1deg
  at the requested LAN before science/landing. No global tolerance waiver,
  no tiny burn and no bypass of final precision or reserve budgets. Source
  fixtures reproduce rejection/wake and check the coarse/final gate split;
  native capture/SHAPE still needs flight validation.
  RO9-minmus3 Kolniya native report (2026-10-26): SHAPE schedules a4h-away
  set-pe-for-ap trim displayed0.1m/s, cost0.87. Two proven source gaps:
  fallback ran on any remaining AP error, including a normal AP trim skipped
  below its seed minimum, despite its own comment requiring targetAP<currentPE;
  and the0.4m/s floor covered initial apsis seeds only, not plane/AoP or
  optimizer-shrunk nodes. Fallback now requires actual geometric need.
  _shapeNodeAboveMinimum is shared by seed/final planning and the common
  execution boundary, including retries; log rawdV/floor/ETA/label. Tiny
  plane/AoP trims fall through to other useful corrections. Keep strict
  convergence/tolerances and budget ledgers; if ONLY sub-minimum corrections
  remain, hold SHAPE explicitly, never advance to science/landing or silently
  relax the Kolniya goal. Update planned label after retries. Optimizer cost
  is a weighted objective, not proof the burn is valuable/within tolerance.
  Source regressions cover final shrink, all node types, fallback geometry,
  retry/execution admission and preserved hold. Native flight still unproven.
  Follow-up native report: ApErr=-770m PeErr=+960m planeErr0.012deg
  AoPErr0.045deg did NOT satisfy the contract. Tiny SHAPE burns are necessary
  for this precision mission; do not apply the optional-arrival burn policy
  to contract completion. Kolniya now requires100m apsides, minimumDv0.002,
  SHAPE_BURN_TOLERANCE0.001 (scoped to executor calls; restores previous
  absolute/max residual on success/failure and never loosens stricter values).
  The usual executor absolute0.05 would skip the required~0.0234m/s AP trim.
  Shared SHAPE_MIN_PE defaults10000; this profile explicitly sets9000, ABOVE
  its existing8300 capture minimum, to allow9300 Pe. All plane/apsis safety
  gates use the same floor; atmosphere+10000 clearance cannot be reduced.
  Impossible target Pe corridor below floor holds before planning. Generated
  surface-orbit profile serializes optional MIN_BURN_DV/BURN_TOLERANCE/MIN_PE,
  with its existing500m apsides, same burn precision, and10000 floor for
  the high orbit (100m there would require~0.0018m/s AP trims, below0.002).
  Source/ideal-tangent replay of reported errors reaches100m using~0.0234
  and0.1909m/s; real source governor reaches0.001 residual without overshoot
  in its scalar fixture. Neither establishes native engine/physics precision.
  Native follow-up: governor live-node-trim at rounded0.001 followed by
  sampledResidual rounded0.001 triggered residual-outside-tolerance. Exact
  drift is unknown because both were logged to3places. Final acceptance now
  uses _burnFinalResidualLimit: ONLY finite, nonnegative full-vector
  live-node-trim evidence <=ABS tolerance gets a settling margin of
  MIN(0.001,0.5*tolerance); precision limit0.0015, usual0.05 limit0.051.
  Larger/axis-only/reversal/rebound/invalid evidence is not excused; physical
  cutoff/watchdog faults and strict SHAPE element convergence remain. No
  governor/throttle target changes. Nine-place residual/limit diagnostics;
  classify final residual/rebound BEFORE saving last_burn_report so it
  captures the real fault. Source regression covers live-latch then late
  sample, boundaries and fault preservation; exact native drift still needs
  new telemetry. _shapeInterruptedHold prevents automatic removal/retries
  of a flown interrupted node, at entry and after failure (restore precision
  first). cmd/shaperetry is an explicit stable-orbit SHAPE-only reset: match
  body/attempt/node time, physical/raw/pilot zero, Abort clear, recheck after
  warp settle; clear burn_* only after boot CPU restoration, keep mission,
  budget and last report. Old versions may already have replaced the node:
  mismatch is preserved; operator inspects/removes it then reruns command.
  Surface return writes optional SURFACE_RETURN_ORBIT fields to the NEW local
  profile's SHAPE_* (Ap659734/Pe554472/inc0/noLAN/AoP0.4) and sequences
  PRELAUNCH/LAUNCH/PARK/SHAPE/RETURN_SETUP, then Kerbin Pe52000. Empty orbit
  settings preserve existing missions; nonempty settings without SHAPE hold
  before profile/state changes. Keep return_setup through PRELAUNCH/LAUNCH/
  SHAPE cleanup for sequences containing RETURN_SETUP. Waypoint selection
  is required; do not replace it with an economy site or waive terrain/fuel
  gates. No new bootstrap, native mission flight testing still required.
  Repeated RO9 targeted Mun deorbit held on powered-lead-not-converged at54/64;
  operator supplied aim63610/range20847/ballistic84457m. No final downfield or
  residual was supplied. Definite control bug:3 forecasts each optionally
  refined, but the third changed node was never checked before the loop limit.
  Powered polish now continues under the same64 native trial cap, reserves
  one inner-refiner trial for fresh model validation and stops on no changed
  node. Geometry/model read the same attached probe; all temporary nodes are
  removed. Never accept the last frozen-policy result without recomputing
  its powered lead. Fixed coordinates, normal/fuel/cross/FPA and final terrain,
  light and pre-burn admission stay intact. Added powered-fit residual/reason
  rows and hold stop/pass/geometry summary so another failure is diagnosable.
  Source fixtures reproduce third-step success at53/64, actual inner Newton
  against a footprint-dependent lead originally converged in7 forecasts
  at55/64, and a
  boundary case spends63 on refinement/64 on validation. Missing impacts,
  model errors, drifting goals, no progress and insufficient budget still hold.
  Not a native replay or proof that the reported last node would have passed;
  a new connected boot/retry and logs remain needed.
  New native UT2741348-2741430 report after6635266: geometric seed18/64,
  powered residuals-16380,-10464,-15216,-5253,-3989m at19,34,50,55,61trials.
  The moving lead grew34.7->70.6km; inner Newton wasted multiple accepted
  steps on each frozen goal, leaving no3-probe+validation budget at61/64.
  Powered-only refinement now caps EACH inner call at1 accepted step, then
  forecasts afresh; initial geometric solving keeps its prior step policy.
  _targetPoweredStepAim uses actual fresh capture residual versus downfield
  to propose a secant root only with positive slope0.1-2 and250m changes;
  bound shift to3 current residuals. Noisy/reversed/nonfinite slopes fall
  back to model AIM, and a non-improving secant proposal gets one bounded
  plain-model fallback if budget permits. These are trial goals, NEVER
  acceptance gates. Same64 total counter,1 validation reserve, actual1500m
  lead tolerance, cross/normal/fuel/FPA/terrain/light gates remain. New row
  STATS deorbit powered-step exposes mode/goal/slope. Actual coupled source
  regression improves7forecasts/55trials to3/39. Observed lead-curve plus
  independent nonlinear geometry fixtures hold the old policy at63, pass
  new at35/39; interpolation/extrapolation is TEST ONLY, not a native replay
  or flight constants. Need native replan; do not loosen the goal to fly a
  rejected~4km-short candidate or simply raise the cap.
  2026-10-21: operator reports FIRST SUCCESSFUL AUTOMATED MUN LANDING AND
  RETURN TO KERBIN, with the newest RO9 mun_economy_return craft landed back
  on Kerbin. This closes the previously pending whole-flight outcome for the
  497+654m/s Mun-touchdown /430m/s pre-circularization run below. Treat it as
  an operator-confirmed successful round trip and a working baseline; no final
  diagnostic archive, exact flown code version, final fuel or touchdown speeds
  supplied. The run included operator debugging/reboots and linked recovery
  of RETURN_SETUP, so it does not prove an unattended clean run or every
  subsequent preventative fix. Flexible-site touchdown does not validate
  fixed-coordinate accuracy. Stage-aware ascent efficiency, powered-footprint
  prediction and clean offline/alarm handoffs remain optimization priorities.
  Operator requests about10m/s retained by powered aerobrake assistance for
  a possible later apoapsis Pe raise. AEROBRAKE_AP_RESERVE_DV now defaults10;
  shared aerobrakeApReserveDv applies MAX(10,configured) in both the forecast
  budget and live latched cutoff, and policy/result diagnostics show the
  effective amount. Legacy generated return profiles explicitly serialized0;
  they must not bypass this new allowance. Larger reserves remain intact.
  This reserves fuel only, not an automatic repair burn or a guarantee10m/s
  covers every orbit. No fixed total/per-pass cap, attitude/Pe/pressure/staging
  or cutoff safeguard was removed. Source cases cover both ship/stage limits
  at/below/above reserve, latched cutoff, insufficient-budget no-start,
  legacy0, larger100 and finite-fuel planar burns with the10m/s allowance.
  The newest Mun economy craft subsequently reached a reported10673m Ap /
  8103m Pe with430m/s vacuum dV before a small circularization trim. Relative
  to1151m/s at touchdown the displayed budget fell~721m/s; that is not an
  integrated-thrust measurement. The user observes poor response to the
  lander/return TWR change. _vacuumAscentPitch is still speed-based with VS
  floors; no stage-aware efficiency improvement is claimed. Added console
  acc/TWR/mass/stage/dV samples, buffering one usable observation per stage
  until verified cutoff for STATS logging; don't add disk I/O to powered climb.
  The circularization countdown~1000s had no node (intentional direct burn)
  AND no owned KAC alarm (bug). It now owns a reusableT-60 KillWarp alarm,
  passes only that ID to coastAutoWarp, keeps a1x clock fallback without KAC
  and settles warp before ignition/Abort/early target completion. Existing
  live cutoff, taper, time/dV limits and stage recovery stay intact.
  User then hit undefined phaseReturnSetup in dependencies while booting
  RETURN_SETUP offline; a linked reboot recovered. Source return_setup is
  declared correctly, but LAUNCH cleanup needn't retain its future provider.
  Conditional roots now keep return_setup+aerobrake_config during LAUNCH
  when SEQUENCE contains RETURN_SETUP; both boot planners share that path.
  Ordinary launch missions do not pay for it. Missing return delegates now
  leave the existing explicit missing-handler hold, with link/reboot guidance.
  Do not late-import config-owning libraries after profile application without
  restoring the profile: defaults could reset the53km return corridor.
  Current recovery is operator-confirmed; preventative cache/alarm updates
  still require flight validation. No installed bootstrap update is needed.
  Operator reports the newest RO9 Mun economy craft has landed, retaining
  497m/s in lander2 and654m/s in return1 (1151m/s staged sum). It came short
  of the original Trajectories target; no diagnostic archive, final miss,
  hover duration, stage-role log or code-version line supplied for this run.
  This confirms reported touchdown, not pinpoint accuracy or a native
  validation of every2f87166 change. Prior illustrative10km-parking/53km-entry
  estimate~877m/s leaves~274m/s for losses/corrections before any differences
  in site altitude, geometry or thrust; plausible margin, not a return guarantee.
  Surface-return setup clears the landing override, defaults ASCENT_STAGEDFalse,
  uses the still-active lander engine at liftoff and arms independent exhaustion
  staging. Preserve the497m/s for ascent rather than discarding it prelaunch.
  Ascent and return were pending at this checkpoint; the later successful
  Kerbin touchdown is recorded at the top of this ledger.
  New RO9 Mun economy flight reported premature V ignition: height9422m,
  bottom11058m, ASL13918m, targetElev4497m, hs513.2/vs-18.2,
  active39.78/plan=reserve2.45m/s2 (surface TWR~1.50), stage3,
  Vgate9432m/VnowTrue, Hgate207518m/HnowFalse, vectorGateFalse.
  Operator confirmed brakeStageDv0/stageCredit0. This exposed our previous
  fixed-profile-only opt-in and incorrect coupling of vector geometry to
  fuel credit. Rounded source replay gives oldV9455m vs corrected no-credit
  V4503m, ETA13.4s. This is at the SAME recorded state; falling increases
  the gate, so do not promise ignition at4.5km. H suppression remains correct.
  Downrange17600 transcription conflicts with gate/rangeError89903; don't
  infer an actual landing miss from that number. Source regressions load all
  four economy profiles and cover no-credit/disabled-credit geometry, zero
  alignment throttle, unchanged low-speed flare. Weak2.45m/s2-only full-g,
  3s-delay point mass retains~301m modeled capture clearance from gate+1m;
  separate illustrative200m/s bounded transfer burn preserves flare after
  both3s gaps. Routine44 files pass; slowest individual0.87s. No native
  flight or whole-mission fuel success claimed.
  User prefers explicit part roles over stage-number inference. Optional
  return_decoupler identifies the return/lander boundary; lander_decoupler
  identifies complete-lander release from transfer/carrier. landing_roles
  validates unique stock separator modules, return staging, retained CPU and
  plausible engines; it derives floor=return separator STAGE+1, tightened by
  an existing numeric limit. No tags preserves legacy policy. Tags do NOT
  fire hardware or install a surveyor/lander mission/control handoff.
  Resolver runs before orbital planning/burning and powered-descent setup,
  recomputes from physical tags after reboot, persists no derived numbers.
  Invalid roles refuse unflown deorbit; committed descent keeps active-engine
  guidance with conservative future thrust and blocks additional staging,
  including cached activation. Do not abort a falling craft just for metadata.
  Existing separation, ignition, throttle, staging-settle and fuel guards remain.
  cmd/landingcheck and STATS landing roles report effective floor and reason;
  new manifest/helper needs a connected boot, not an installed-bootstrap update.
  Source tests cover tagged3/2/1, renumbered6/5/4, absent/partial/released/custom
  tags, invalid/duplicate/order/CPU/engine cases, orbital hold and committed
  recovery. Routine275 cases/44 files pass; slowest individual0.93s.
  Native tagged hardware flight still needs validation.
  User later asks whether827m/s on the leg-carrying landing stage suffices
  from15km Mun circular orbit, and considers reducing the return tank to
  lighten descent. Treat827 as a descent-stage reading, not a verified total
  return budget; lander/return TWR and exact revised allocations remain needed.
  Efficient descent can make827 plausible, but near-unity TWR, long hover or
  large translation can consume the margin. Smaller return tank improves
  lander mass/dV/TWR but spends ascent/return margin. Existing ascent can burn
  leftover lander fuel before discarding legs/tanks; do not assume 1165 stays
  unchanged after a tank resize or promise affordability without a full budget.
  New-style RO9 mun_economy_return: operator reports LKO total3270m/s;
  transfer3 has1371 before883.1m/s departure, lander2 has735, return1 has1165.
  Components sum3271 (rounding). Return1 is intended for surface liftoff;
  leftover lander2 fuel can also assist ascent. Crossfeed2->1 is confirmed
  disabled. About488m/s transfer fuel remains after departure, before capture
  and corrections. More promising than the prior896m/s total touchdown,
  but no complete new-flight return budget is yet validated.
  Default landing floor0 would select return1 after lander2 exhaustion.
  cmd/landingstages2 validates actual engine/core/idle conditions and saves
  LANDING_STAGE_LIMIT2 only for this flight, preserving mission/phase/target.
  It does not configure the running game until the operator executes it.
  Do NOT set floor2 for every RO9: older craft use lander1. Crossfeed isolation
  is separate; do not claim staging alone protects propellant. Surface return
  profile creation clears landing overrides; ascent has its own staging and
  ASCENT_STAGED defaultsfalse, allowing leftover lander fuel before separation.
  Bounded transfer credit may ignore an INACTIVE engine below the explicit
  floor: only discarded-stage enabled propellant contributes, retained mass
  still bounds lander acceleration, and active parallel propulsion rejects.
  Optional fueled-stage disposal retains its stricter multi-stage rejection.
  New source tests cover actual3->2 handoff/blocked1, the unreserved risk,
  wet return mass, retained-fuel exclusion and configuration refusals. Routine
  271 cases/43 files pass, slowest individual0.89s. Native three-stage
  descent/ascent remains untested; the floor can leave descent without thrust
  if permitted lander fuel is insufficient, so do not call it a fuel guarantee.
  Operator clarification after the896m/s touchdown: this was intended as a
  TARGETED landing. Better braking/refinement at a local fallback is not a
  completed contract-site mission. Direct-return experimentation is deferred
  to the next craft. Fresh RO9 mun_landing_return explicitly sets flexible0;
  preserve its locked contract coordinates and bounded local terrain search.
  cmd/landfallback is a deliberate recovery concession, never the normal
  targeted-flight procedure; its output now states that the target may be
  replaced. The orbital powered-lead/target accuracy still needs validation.
  After8926227, the operator reports this committed Mun descent did much
  better: a smart braking burn, descent onto the flat side of a crater and
  excellent refinement, with896m/s dV remaining at touchdown (operator report).
  This is positive qualitative native-flight evidence for the revised
  powered-descent/recovery path. No new archive was inspected; target miss,
  hover duration and touchdown speeds are unknown.896m/s is not an approved
  return budget: prior illustrative10km-parking/53km-entry estimate877m/s
  leaves only19m/s before finite-burn/steering losses. Directreturn remains
  preview-only; the automatic surface-return sequence still circularizes.
  The available saves were already post-deorbit, so this report does NOT
  validate the new orbital powered-lead solve. Preserve the working descent
  behavior while measuring landing fuel and ascent/return feasibility.
  Next measured ignition: control6101/bottom7977/ASL10212/targetElev4113m,
  hs516.1/vs-44.9, active44.68/plan2.72, stageDv223.9, Hgate42847/Vgate4775,
  Vfalse/Veta6.6, Htrue. Post-separation BRAKE d39974, hs286.7,
  vs-32.3/-32.1, thr1/cutnone. Height at later row unknown. Craft paused,
  only post-deorbit saves; operator authorized landing off-site for this run.
  This is geographic range mismatch despite working thrust, not proven hover.
  RO9 fixed profile opts LANDING_POWERED_LEAD1: nominal geographic range
  differs from conservative vertical deadline. Sixteen speed intervals model
  full lateral authority with gravity support/centrifugal change, mid-descent
  radius, actual finite serial-stage impulse and both latency gaps. V safety
  unchanged. Orbital12-step native coast forecast derives ballistic minus
  powered travel, charges deorbit fuel first and refits inside64 trials with
  fresh validation after changes. New/retained/pre-burn share policy. Unknown/model
  failure retains orbit. Shared budget/lead only enter deorbit, never FSM tracks.
  Supplied ignition reproduces43km Hgate -> about23km nominal. Actual-controller
  point masses differ <700m in two stated cases (later height assumed5km).
  Independent15km-ap Mun conic asks about37km lead, not old15km. Limited
  approximation, not native accuracy/minimum fuel/full-flight validation.
  cmd/landfallback preserves return mission/phase and enables existing checked
  local fallback after zero-throttle/manual interrupt and connected reboot.
  It waives no site safeguards and cannot guarantee a no-hover search.
  Brake stopRangeError and capture targetDist plus archive recorder measure
  model error. Routine268 checks/42 files pass; slowest individual0.79s.
  Do not promise this already-burned trajectory reaches contract.
  Further ignition reading confirms H-trigger: alt12741/control height8628,
  hs510/vs-30.8,active44.68/plan2.72,stageDv223.9; vGate6286,vEta8.4,
  hGate74180,downrange74695,targetVs-27. D74695-600lead/bias=74095 inside
  Hgate despite Vgatefalse. Later11098radar is a current local reading.
  Replace staged full-control gate's aMax-g triangle bound with the exact
  thrust-vector root, retaining80% net reserve, full surfaceg, margin, clearance
  and both delays. Rounded inputs yield Hgate40.6km/Vgate3.46km/Veta25.7s;
  measured early snapshot coasts. Full net helper is now resident budget code,
  not a dynamically loaded brake-track definition. No-fuel fallback credits
  only the weaker engine's exact vector; legacy mode retains triangle budget.
  Pure vertical/underpowered checks unchanged.200 independent physical norm
  tests and worst-surface-g finite-fuel boundary runs pass; native accuracy,
  minimum-fuel whole landing and return budget remain pending. Operator's goal
  is a late descending main burn and short gentle flare, not geographic hover.
  Routine261 cases/41 files pass; slowest individual0.91s after eliminating
  redundant fixture function-scope keyword dictionaries. Integration steps,
  tolerances and assertions were preserved.
  Next retry prevented immediate phase-entry burn, but operator reports later
  braking/separation still too far from site. Supplied BRAKE d73988/trErr21195,
  x566,aErr0.3,hs418.5,vs-31/-36.4,siteSearchfalse,thr0. No height/gate row.
  This proves neither hover nor premature ignition. Source model at illustrative
  acc44.68,plan2.72,gEff.58,height9000 reproduces target-36.397 and a nearly
  horizontal command:0.3deg error below horizon trips the correct guard.
  Stage settling remains an alternative explanation for the actual zero.
  Add1deg constant-magnitude upward aim margin (config clamped0-2), retain
  actual no-engine-down cutoff. BRAKE cut/up telemetry distinguishes causes.
  Operator is reloading an earlier save; native cause/ignition timing pending.
  After successful fixed-site deorbit, operator reports immediate BRAKE at
  radar14869m/control height9149m, hs504.9/vs-3.8, acc44.68/planAcc2.72;
  shifted target640m. Paused game then crashed; no remaining-fuel/begin row.
  Exact speed/acc/height numbers reproduce Hgate152km/Veta12.7s, allowing H
  ignition within alignment lead. Whole-stop-on-weak-stage assumption ignores
  usable transfer fuel; legacy fixed-site controller also commands vertical0.
  Added opt-in staged envelope plus existing descending full-vector mode for
  this profile, preserving fixed-site geographic gates. Illustrative313m/s
  transfer credit changes Hgate48.3km/Veta38s; actual fuel here is unknown.
  Paired finite-fuel curved models reach horizontal capture with high-hover
  159->0s and impulse594->502m/s; ignition control-height9147->7611m. Neither
  endpoint is a full landing/return or target-accuracy proof. Full-surface-g
  boundary run retains flare margin with two3s unpowered gaps. Native flight
  pending; routine258 cases/41 files pass with all individual calls below1s.
  Do not promise a low-altitude suicide burn on a weak/fuel-poor stack.
  Follow-up fixed-site failure: window2 angle50, retro25.57/normal-10,
  downfield49.22km/cross31.313km versus0.5km cap, FPA4.71, Pe-20.662km.
  This is a large miss at saturated normal authority, not grounds to waive
  cross limits. It does not by itself establish which future pass is viable.
  Added geometry pass ranking and range preconditioning: a just-overhead
  44.593deg polar15km Mun conic fails the prior eight consecutive windows,
  then solves a later pass in22 trials (downfield15.08km/cross3.4m/normal-3.3).
  Coast source fixtures verify KAC-before-solar, continued polling, fresh
  admission and interrupted-wait refusal. Routine252 cases in40 check files
  pass; new pass/coast cases each run below1s. Native KSP flight remains untested.
  Mun fixed-site deorbit held: normalCap0, windows2/8, trials64/64. Operator
  cannot reconstruct scrolled candidates and asks for an end summary. Current
  patch enables bounded normal10 and stricter250/500m cross preference/cap,
  spreads seed angles across passes and retains the nearest rejected actual
  footprint for a final summary. Routine247 source cases include synthetic
  15km polar Mun solutions for both normal signs, the disabled-authority
  rejection, later-window budget regression and actual failure-tail summary
  state. No native flight diagnosis identifies the exact best rejected
  footprint from the supplied hold alone; do not promise this retry succeeds.
  After the solar-wait patch, Minmus 15km circular reboot exited with only
  phase-entry STATS, no light search, and generic no-site/refresh-failed text.
  Operator confirmed PRINT ABORT. returns TRUE. This reproduces the exact
  early exit; no geometry failure was established by that boot. Added phase
  Abort guard, selector revision2, exact rejection reasons, and cancellation
  messages while retaining deliberate Abort control. Routine244 cases pass,
  including an Abort-on-entry phase replay with no search/solar/burn or state
  mutation. Clearing Abort and actual orbital solar hold await flight evidence.
  Minmus operator reports no sunlit+Kerbin-visible site; the rejection is
  correct but _confirmLandingTarget used to yield/Godspeed. Automatic light
  selection now forecasts, persists a retry, enters solar coast with its
  timer already installed, and reselects after wake without exiting.
  Forecast estimates are not a promise of a reachable/safe site. Routine243
  cases across39 scripts cover a native-frame inclined Minmus opposition
  forecast/fresh search, KAC/no-KAC continuation, JSON reboot/overdue/stale
  waits, safety/abort/body-change guards, fallback cadence, battery/health
  warp gating and CPU restoration. Native kOS/KAC/warp flight unverified.
  RO9 mun_landing_return captured successfully, then SHAPE rejected set-ap
  dv43.79, spent3.27, remaining1752.1, reserve650. Its profile requested
  captureAp100km then circular15km but allowed only10m/s per burn/20total.
  Both caps, not the reserve, reject the mandatory~44m/s circularization.
  This profile now allows60per/80total; reserve650, spent ledger, polar/site
  goals and other profiles remain. Shape budget logs expose all caps and
  individual admission results. Routine235 source cases include independent
  vis-viva, the reported admission and three guarded rejections with no charge.
  1708.31m/s after the reported burn is not a certified round-trip budget:
  a stock zero-elevation impulsive estimate is~589 descent+584 ascent to10km
  +313 aligned Kerbin departure=1486m/s, leaving only~222 for losses/margins.
  Actual terrain, staging, fixed-site diversion and return-plane geometry
  are missing. Operator confirms313m/s is transfer-stage fuel: after shaping
  about269m/s remains there and must contribute to descent before separation.
  Mun profile uses default fuel-first staging (discard threshold0); early
  fueled discard is enabled only on Minmus economy profiles. This proves
  source policy, not an actual impact/disposal or complete fuel-use outcome.
  Mun polar profile still flies precision guidance, not flexible economy;
  hovering/target corrections can exceed the~222m/s idealized margin.
  The automatic return still circularizes; directreturn is a
  preview, not an executable replacement. Do not promise the return from a
  total-vacuum-dV sample or treat650m/s as sufficient fuel after touchdown.
  Operator's UT1865900 REFINE log has a measurable native Mun patch with
  entry1866063.7, then existing-patch-unmeasurable. The old300s node lead
  crosses SOI with only163s left; findArrivalPatch walks NEXT patches and
  cannot find Mun when the node already starts there. Shared node creation
  now bounds both full/Pe-only seeds before entry with the existing120s
  buffer plus1s. Reported epoch permits about41.8s lead; post-solve lead and
  retimed entry still must pass, otherwise a manual timing hold. The normal
  final900s checkpoint and all size/plane/fuel/alarm safeguards remain.
  Routine234 source checks across38 scripts pass, including the actual
  patch walker with modeled node frames, both seed paths, warp settlement,
  abort and post-solve expiry. No native KSP propagation/alignment proof.
  Why this phase entered only163s before SOI is not established by the log.
  Operator asks whether retry changes disabled SOI alarms. They remained in
  COAST_2HALF/waitForSOI but were absent during earlier long B-plane waits.
  Current fix schedules the independent native SOI alarm before B-plane and
  midpoint/final coast work, refreshes after actual correction execution,
  and installs it before solar setup in arrival/standalone SOI waits.
  Expired/mis-timed cached IDs are replaced even when saved UT looks valid.
  Routine230 cases cover alarm independence, reboot reuse/cache loss,
  correction retiming, no-KAC polling and cleanup on actual SOI entry.
  Native KAC UI/warp-stop behavior still needs flight confirmation.
  Operator reports overly frequent B-plane retries (4-5 during a Mun trip).
  Reposted log is the older UT1853933 terminal hold and has no new wake rows;
  source confirms the latest scheduler waits half the remaining safe window,
  which yields progressively shorter intervals. Current policy retains the
  normal midpoint then one final check900s before SOI, preserving larger
  required burn/SOI margins. Wait/completed intent survives reboot, with
  stale mission/target/alarm cleanup and no spent-fuel reset. Routine225
  source cases cover bounded final cadence, persisted pre-solver waits,
  overdue/retimed checkpoints, ETA jitter and explicit replan/burn cleanup.
  Flight timing/adequate final correction lead still need operator validation.
  Operator reports the three-axis fix flew a36.3m/s correction successfully:
  UT1853929 residual0.05m/s, parent Kerbin Pe42.6km/Ap11370.8km, then actual
  Mun Pe13.6km/inc90.21deg. A converged0.09506m/s trim was skipped correctly
  but the phase fell into a resident terminal hold at planeErr0.21deg vs0.2.
  Current fix defers a below-minimum converged candidate via the shared
  live retry path in BOTH modes, preserving0.3m/s floor/final0.2deg plane.
  Parent coast safety now proves atmospheric entry timing when its whole
  hypothetical ellipse has a low Pe; the native moon patch truncates it.
  Routine222 source cases cover the first burn + tiny candidate + actual
  midpoint wake, later tiny retries until useful, and18 ellipses checked against
  independent true-anomaly time integration. Arrival/capture still unproven.
  Complete RO9 log at UT1851812 confirms the previous deferred retry did NOT
  activate: native Mun Pe8.44km failed the 10km review floor, despite safe
  Kerbin Pe78.3km and 14220s until encounter. Solver saturated10m/s, reduced
  planeErr88.75->70.01deg, final Pe31.7km, offPlane0, available2019.1m/s.
  Current patch separates pre-SOI wait safety from arrival acceptance,
  uses a three-axis minimum-norm B-plane residual step (prograde was omitted
  from Newton), and allows16 iterations. RO9 mun_landing_return gets100m/s
  per correction/150total with900m/s AFTER capture; plane, time-shift600s,
  capture-cost-increase5m/s and cumulative budget checks remain mandatory.
  Later unconverged full solves stay in timed solar/clock retries; mission
  admission/window failures now print ARRIVAL BLOCKED and yield at1x to the
  Godspeed prompt (operator correction,2026-10-22), retaining the saved phase.
  Operator previews and interrupted burns still require deliberate review.
  Routine219 source checks include actual8.44km eligibility, KAC/no-KAC live
  retries, deadline/abort holds, six admission guards, 50 independent
  least-squares comparisons, synthetic polar convergence/cap rejection, and
  offline craft/profile compile/copy/cold-load/updater cases. No native kOS
  compiler or KSP integration runner; actual flight convergence is unproven.
  Historical6daffcd attempt (superseded by the complete log above):
  The operator tested07ea7db and reports review in7948s, then Godspeed. This
  confirms the manual-review change failed the intended automatic wake flow.
  Early mission BPLANE now explicitly enables deferred retry on an unflown
  unconverged optional full correction. Reject/remove its node, bind pending
  intent to mission/launch/target, then enter the existing COAST_1HALF handler;
  its alarm, live solar/clock wait and REFINE_BPLANE retry stay in the mission.
  Midpoints already past advance immediately. Abort, interrupted/manual nodes,
  unsafe/missing/late encounters and absent coast/refinement pair cannot defer.
  This delays an attempt, never accepts a bad burn or waives the polar goal.
  Preview/review commands and midpoint solves do not enable this early policy.
  Routine207 source checks include rejection-tail -> actual phase -> live wait
  -> midpoint retry, with/without KAC, reboot intent and unchanged rejection
  of a subsequent unconverged required-plane correction. Native convergence,
  actual KAC timing and a successful flight remain unproven.
  RO9 Mun science return flight reports decision=hold reason=
  unconverged-optional-correction followed by solar engagement, no alarm and
  no wake time (2026-10-19). Source confirms hold yields before COAST_1HALF;
  the installed boot then started its indefinite solar command. Midcourse
  had not been scheduled. bootResumeOrManual now marks deliberate yields
  manual using the installed tail guard (no boot.ks replacement). Arrival
  holds use raw encounter timing to anchor a review alarm; this alarm does
  NOT auto-resume or waive required polar plane, budget or interrupted-node
  ownership. Unburned Pe/plane error and exact solver failure remain unknown.
  New small midcourse library shares the unchanged timing policy with capture;
  capture sets the midpoint alarm BEFORE solar and propagates its deadline
  through alignment, health waits and maintenance. Past checkpoints refine now;
  native arrival timing wins over stale XING estimates. Expired KAC alarms
  cannot be reused as a future wake. Routine203 source checks cover review
  alarms, reboot anchoring, overdue handoff, deadline and boot-tail behavior;
  no KSP/KAC integration or successful polar correction proof yet.
  Supplied solardiag_RO9_1644877384.log: anchored-six-axis search completed
  successfully in63.78s, final flow0.3813675, no alignment timeout or dropped
  rows. Winner fixed-5 is craft axis(0,.866,.5), the panel-part -Y axis;
  final error3.63deg, battery39.45->38.25pct. Most time was turning/settling.
  This file establishes that this attempt worked, not a global power maximum.
  New coarse-to-fine source probes +/-15deg in two tangent directions at1deg
  tolerance; a cosine gradient only proposes an independently measured peak.
  Measured gain must exceed.2pct. Optional45s budget, <=15s/turn, reserves the
  normal final-return allowance; abort/eclipsed/unreadable/failed final return
  cannot replace a good cache. Refine a reusable coarse cache only below full
  charge when recovering the reference would beat SOLAR_REFINE_MIN_GAIN.
  Keep solar_axis_tolerance unchanged on simple validation. Invalid
  benchmarks skip the redundant cache trial. SOLAR_REFINE_TIMEOUT0 disables
  refinement. Five finite 3D source replays cover tilted/diagonal mounts;
  separate fixtures cover multiple panels, nonlinear/worse peak, noise,
  partial/stalled refinement, cache upgrade and deadlines. These are models,
  not KSP proof of refinement timing or gains. Recorder schema2 keeps24
  settled comparisons outside the detail ring, including actualSunAxis.
  rawCommand denotes SHIP:CONTROL channels, not measured cooked-steering
  torque; ALLFIELDS contains names/types, not live wheel/panel values.
  Routine197 source checks pass across33 files; this run's slowest individual
  check was0.708s. Refinement still requires a flight report for validation.
  Solar rewrite after repeated fixed-2 ~90deg/90s timeouts (operator report,
  the earlier stalled attempt still has no raw file): cache-first, then one six-axis loop; tracking
  probe/type inference removed. _solarAim snapshots a full target and its
  Sun vector once; its live lock transports that target with Sun motion,
  without SHIP:FACING feedback. Nonidentity-frame and finite 3D-turn fixtures
  execute actual aim/settle/search source; this is not proof of KSP wheel
  dynamics or the precise reported stall cause. SOLAR_MIN_IPU2000 is scoped
  and persisted for bootPreamble recovery. Defer boot-log archive copying
  during search. Angle/rate/readout/flow/cache/eclipse/deadline guards remain.
  Resident solar_diagnostics records 5s samples (64 rows/24k chars), requested
  versus manager/actual attitude, commands, errors, rate, suppression/SAS,
  warp, CPU and power plus panel/wheel fields and CPU roles. Quiet verified
  reports go directly to archive/_diagnostics/solardiag_*.log; offline fallback
  uses the recursively swept local log directory when space permits. No
  file I/O in samples, and no export with thrust, imminent deadline or ABORT.
  A compact last_solar_summary persists; cmd/solarreport prints it and the last
  verified path (possibly earlier than the current buffered attempt). The
  two solar commands no longer enter a blind hold after failed orientation
  or replace the live solar lock with a self-referential current-facing lock.
  Routine192 source checks pass; measured individual checks remain below1s.
  An unflown 0.1 m/s B-plane correction reportedly fell to a 0.0 display
  during the attitude turn/wait. Craft has no RCS; no engine burn had begun.
  Exact residual drift versus rounding/physics noise remains unmeasured.
  Confirmed source defect: Pe-only returned before the normal solver's
  minimum-size gate. Both kernels now return candidates through one common
  admission gate (reject <=0.3 m/s), reused for saved nodes and execution.
  The old <0.2 safe-handoff branch was redundant with that shared floor.
  Do not reintroduce a Pe-only bypass or a distance/0.5 m/s rule. Early
  airless Pe-only BPLANE can leave fine targeting to an immediate coast/refine
  pair: native current encounter >=10km Pe, <=10km target error by default,
  >3*BPLANE_LEAD to SOI, and fuel for capture/reserve/later correction. Bad
  encounters, plane contracts and final refinement retain strict gates.
  These are source-fixture checks, not flight proof. Logs now distinguish
  setup versus ignition residual at four decimals; they do not prove the
  underlying unpowered residual-change cause.
  New RO9 Mun files landingdiag_RO9_1619274662_boot_011_core.log and its
  .boot.log sidecar are one session, not duplicate descents (operator-success
  report). Landed733.4m/s, guidanceMiss11.3m, targetShift57322m. Main burn141.2s
  (stage2->1, weak2kN/2.76m/s2) descended9.4->3.2km, so no demonstrated high
  hover. Five brake/coast/restart cycles; 351m approach at521m took76.1s and
  25.503kg,41.8% of mass consumed after horizontal capture. Initial dV and298
  evicted recorder rows prevent a complete fuel comparison with830.5m/s flight.
  User prioritizes upfront checked footprint, late coupled braking and gentle
  touchdown, minimizing hovering/translation. Economy now retains flare
  attitude during short unpowered gate intervals; high surplus height still
  coasts and all ignition/alignment/cutoff guards stay. One post-capture,
  zero-command/physical-thrust footprint check may bypass a large approach
  only with normal terrain/light/reachability/clearance acceptance; no new
  hover/search on rejection. LANDING_ECONOMY_TERMINAL_RETARGET0 opts out;
  precision unchanged. Fast airless vertical profile inverts a conservative
  bound on the existing coupled envelope, uses actual vertical/weak-stage
  authority and keeps the gentle final ramp. Require twice its nominal max
  deceleration before acceleration of descent; low-authority cases retain
  original schedule (do not claim their original final ramp is validated).
  Conditional terminal model96.3->53.4s,169.1->100.7m/s; five eligible models
  pass0.2s lag. These are not KSP or whole-flight/optimal-staging proof.
  Upfront coast footprints remain provisional; no fully optimized native
  staged powered-descent planner is implemented. Routine186 cases pass.
  Recorder schema3 retains bounded per-FSM-state time/powered/impulse/slow
  descent/entry/max-gap totals across ring eviction; scalar thrust/mass
  integration avoids counting stage mass loss as propellant. Start/checkpoint
  native dV/mass are saved, with no new burn-time archive I/O or hover.
  RO8 Minmus recovery landed successfully (operator report, 2026-10-14),
  305 m from the requested waypoint with ~380 m/s remaining. The operator
  reported prolonged corrections and a wasteful hover; exact state history
  and any terrain-driven target shift were not captured. Surface ascent
  reached orbit but circularization overburned. A 181 m/s preview with Kerbin
  Pe 22,050 km was rejected; the operator retired this probe after transmitting
  science. RO9 Mun economy descent crashed after BRAKING_BURN began only
  seconds before impact (operator report, 2026-10-15); no crash log was available.
  Removing unintended coast-MCC thrust may have exposed older brake-gate and
  steering weaknesses. The subsequent coupled braking/terrain/latency gates,
  next-stage thrust reserve and nonblocking descent staging pass source-driven
  point-mass/hardware fixtures, but remain unverified in KSP. A subsequent
  RO9 Mun transfer also missed its intended arrival: the operator reports
  a 1,780 km Mun Pe, about 3 h to Pe, and 550 + 1,400 m/s remaining in the
  transfer/lander stages. Pe-only recovery failed under economy correction limits;
  a 300 m/s recovery allowance subsequently failed the correction-plus-capture
  budget. The operator subsequently corrected the overburn diagnosis: the
  planned node itself predicted about 2,200 km Mun Pe and went beyond the
  Mun's orbit. Treat this flight as a planning failure, not a confirmed
  executor failure. The economy path targeted zero Pe and accepted any patch
  after an unchecked refinement. Local departure now targets requested Pe
  and rejects outside-corridor nodes; source-driven synthetic fixtures pass,
  and the operator reports a good planned encounter on retry, but ignition
  entered BURN WAIT. This is the no-usable-thrust path; hardware evidence is
  pending. A separate watchdog publication race was fixed by refreshing the
  timestamp before exposing positive throttle; interleaving fixtures pass,
  but successful flight execution remains unverified. After an explicit
  no-thrust retry, planning rejected an 856 m/s node with 1,058 km Mun Pe.
  The solver now tries its stored alternate windows, projects trial vector
  changes inside the existing cap, and logs each solve's stop reason.
  Synthetic alternate-window/budget-edge checks pass; the exact flight
  solver failure is not yet established. Independent thrust/mass impulse and
  stale-command limits, physical cutoff verification/shutdown, and a compact
  persistent burn report now have source-driven fixtures, not flight proof.
  Three-axis Pe recovery, budget-boundary/corridor fixes and explicit
  `arrival` budget/plan-only commands have synthetic response fixtures only.
  RO9 zero-throttle investigation (2026-10-16): the passive
  `descent_service` role held a competing zero throttle lock before separation.
  It now releases its own lock while attached and retains cutoff/steering
  after separation. This is a confirmed source defect, not confirmation that
  this RO9 carries that role. `cmd/burncheck.ks` prints current engines, CPU
  roles, suppression/IPU and read-only timed governor probes. No cutoff is
  bypassed.
  The operator subsequently reported only 'Burn start', with no tick or
  BURN WAIT output after ten minutes. The governor's high-priority callback
  can starve the main loop at kOS's default 150 IPU, before the first command
  is published. The executor now uses at least BURN_MIN_IPU (2000 by default,
  bounded by kOS's maximum), restoring the prior value after control release
  or in bootPreamble after interruption. The operator reports a successful
  burn after transferretry/reboot with this change (2026-10-16), supporting
  the instruction-budget diagnosis. Exact prior IPU/timing and full mission
  completion were not reported. The operator also found burncheck's invalid
  top-level RETURN statements; all cmd bodies and its archive helper now
  use local entry functions, with a repository-wide return-scope check.
  Later in the same flight, the operator reports roughly 10% throttle after
  LAND_DEORBIT, followed by immediate BRAKE and then APPROACH above 14 km.
  At 13 km, approach held about 35% throttle, hs=54.96 and vs=-5.89 m/s;
  about 960 m/s remained after braking. Final outcome and the ignition gate
  telemetry are unknown. The compact executor now shares physical cutoff
  verification, with a longer latency-aware taper. All direct burn families
  use `thrust_cutoff`; raw/pilot commands, post-release thrust and forced
  shutdown are checked, and phase advancement respects a cutoff hold.
  Passed/high-altitude target gates and terminal handoffs have new regression
  cases; physical stopping, terrain and next-stage limits remain active.
  These changes are not yet flight-proven. Further landing-footprint,
  approach-budget and sequence validation work is recorded in
  `docs/FLIGHT_SEQUENCE_VALIDATION.md`.
  On 2026-10-17 the operator suspected the new morning site lacked Kerbin
  visibility and requested an afternoon alternative. Nested body-frame
  regression reproduced a false acceptance: +18.36 deg predicted versus
  -15.92 deg actual in the fixture. Common-root body prediction and an
  independent live-position Mun consistency gate fix that source defect;
  AFTERNOON prefers a falling 52.5 deg Sun. Exact flight coordinates and
  in-game verification remain pending. `cmd/landlight status` provides live
  and predicted site elevations without changing the target/node/phase.
  Later on 2026-10-17, a completed deorbit raised `Must attach node first`
  at the compact executor's steering lock. Cached control values and
  owner-file steering release now prevent callbacks from reading a removed
  node. After reboot, BRAKE reportedly started near 12 km; its initial gate
  telemetry is unavailable. APPROACH then displayed bottom=2504 m,
  d=79622 m, hs=7.2/7.1 and vs=-0.3/-0.3. Terminal admission incorrectly used
  distant target elevation; it now uses hull clearance. Economy profiles
  can divert to a surveyed ballistic site after an excessive miss/correction
  estimate, preserving slope, Sun/Kerbin and return-intent checks. Failure
  holds for manual review. Fine scanning runs before powered guidance; a
  scoped 2000-IPU landing floor restores on cleanup/reboot. Shared geometry
  is in `landing_light_math`; orbital search/node checks stay out of powered
  descent. These changes have source fixtures only. Do not claim the early
  12 km ignition cause is established or tune away the stopping margins;
  `cmd/landingcheck` now retrieves its saved decision after future attempts.
  The next RO9 economy flight aborted descent after rejecting a flat fallback
  site solely for Kerbin view. The operator reported Kerbin=-1.11 degrees,
  explicitly accepted it, and then prioritized autonomous landing without a
  link after deorbit. `LANDING_DIVERT_REQUIRE_KERBIN` now defaults to 0;
  orbital planning keeps its +5-degree requirement. An opt-in strict diversion
  uses a 7-degree allowance bounded at -2 degrees. Do not restore a radio-only
  post-deorbit abort by default. Sunlight, slope and cutoff gates remain active.
  Economy planning now prioritizes radio margin: Kerbin >=15 degrees,
  preferred >=30, Sun >=5 at any sunlit hour; morning 15-degree Sun and rising
  light are soft preferences. Explicit MORNING/AFTERNOON modes remain available.
  Source geometry/ranking fixtures pass; flight verification is pending.
  The operator's ~68% BRAKE observation is consistent with the 0.8*(a-g)
  vector arrest budget plus gravity support, not a full-thrust suicide burn.
  A constant-g TWR=4, hs=400, vs=-60 fixture reproduces 68.34%; it is not a
  measurement of this craft. Braking optimization must change the gate and
  controller together; do not bypass the reserve or force throttle alone.
  After the operator rejected the hover, economy profiles enabled
  `LANDING_ECONOMY_BRAKE=1`: geographic target range cannot trigger the burn,
  but the unchanged combined velocity/terrain gate still can. Main braking
  uses an exact full-thrust vector and a downward flare-entry target, with
  the original 80% envelope retained for ignition and final-flare safety.
  The weaker-stage, latency, residual lateral speed, clearance, taper and
  engine-down protections remain. A paired point-mass fixture reduced high
  hover from 45.4 to 0 s and brake-to-approach impulse from 534.1 to 440.6 m/s;
  these are model values, not flight or whole-mission savings. Staged and
  variable-centrifugal-support fixtures exist in `check_landing_economy.py`.
  A subsequent RO9 suborbital reboot provided an ignition log: hs=522,
  vs=-46.7, hull clearance ~4244 m, acc=46.06, planAcc=2.72, vEta=0;
  BRAKE_ALIGN error=118.5 deg, ignition ~116.7 deg. The next stage delivered
  2.76 m/s2, validating that reserve estimate. The urgent vertical gate
  explicitly bypassed alignment. Never reinstate that exception: a stopping
  deadline does not justify wrong-direction thrust. The brake vector owner
  now zeros throttle beyond 15 deg or with actual facing below the horizon,
  shared by alignment, state entry, live braking and stage changes. The
  duplicated `retroErr` field is removed; hold/ready logs and saved ignition
  throttle expose the guard. `check_landing_alignment.py` covers the reported
  values, actual state entry and finite slew, but is not flight validation.
  This late state also requests targetVs=0 in economy mode: the conservative
  weak-stage stopping envelope is ~16 km at these speeds. Do not promise
  continuous descent or remove the reserve without budgeting useful remaining
  transfer-stage impulse and turning/staging time.
  On the next retry the operator confirmed that turning now precedes thrust
  (flight evidence for the alignment fix only). BRAKING_BURN then ran at
  ~7.3 km radar, hs=355.72, vs=-30.11. Replaying those values with the earlier
  2.72/2.76 m/s2 reserve yields V_GATE=7586/7325 m; economy targetVs is about
  -36/-37 m/s with effective g~1.03. This supports the gate arithmetic, not
  a completed landing or an optimal burn. Subsequent HUD: vs=-16.9/-11.3,
  throttle=1; later radar=1.14 km, hs=35. `check_reported_weak_lander` now
  replays the 7.3 km entry using only constant 2.76 m/s2 thrust/mass, a
  three-second ignition delay and changing centrifugal support; modeled
  terminal capture is ~567 m, with no high hover. Actual reserve/target
  readings at that later position were not supplied; that attempt aborted
  on the subsequent terrain rejection described below.
  The next report reached ~857 m but aborted after a terrain diversion:
  d=29584, hs=23.6->17.55, vs=-21.4->-28.28, remaining dV~1020. The
  candidate grade=.238 (~13.4 deg) failed the normal 5-deg gate; synchronous
  cutoff/grids plus FALSE returned the craft to an unpowered prompt hold.
  Do not reinstate that committed-descent abort for candidate rejection.
  Flexible missions now skip boot grids, validate one local candidate/tick
  after horizontal arrest, and retain powered braking while searching.
  The operator explicitly authorized up to 15 deg ONLY after normal search
  failure; economy profiles set LANDING_DIVERT_EMERGENCY_SLOPE=15, default0.
  Every tier keeps fine slope, clearance, correction-time and light/radio
  checks. Both tiers exhausted => powered arrest/intervention unless materially
  changed braking conditions permit the single fresh search cycle below;
  no accepted unsafe target. End-of-burn physical cutoff and alignment safeguards remain.
  check_landing_divert models the reported low-altitude restart with constant
  2.76 m/s2, 3 s latency and .238 terrain: emergency acceptance at15.2s,
  terminal handoff >140 m; not flight/CPU/fuel/terrain-mesh validation.
  RO9 Minmus later hovered at1475m, zero horizontal/vertical speed, d=7980m,
  remainingDv1329; normal and15-degree emergency search exhausted with last
  reason=reachability/grade=-1 (operator report, no full log). The source
  latched EXHAUSTED forever, even when near candidates tested during braking
  had become reachable. A Minmus/12-degree fixture reproduces that defect at
  12->0m/s. One new normal/emergency cycle now rechecks the updated stopping
  footprint after material speed/center change and earlier reach rejections.
  No gate is relaxed. Counts expose all rejection categories instead of only
  the last outer point. A separate1481m rest/7980m miss flat point mass selects
  a .1-grade local site at15.2s and coasts/brakes into descending vertical
  guidance at288m; not actual terrain, fuel, attitude or flight validation.
  On retry the operator still hovered at1352m: emergency15 search ended with
  232 samples, terrainRejected42/reachRejected190/lightRejected0, lastDist781m,
  transit204.1s. Those totals combine normal/emergency passes and do not prove
  the best emergency slope. A 100m grid can miss small safe patches. Search
  radius/step now fit the upright correction range (minimum20m spacing), and
  each pass logs its best measured slope. Economy pending/exhausted search no
  longer forces early alignment/ignition or holds above the stopping envelope.
  After horizontal capture, a pending economy diversion can replace an old
  datum beyond the low-speed coast corridor (minimum1km) with local hull
  clearance/highest observed search terrain. Nearby sites, moving/upward
  craft, enabled coast corrections, precision and accepted targets retain
  the original guard. This is not a general removal of terrain constraints.
  Provisional terrain/light sampling runs during coast/braking, with fresh
  actual gates before accepting cached sites. It cannot certify a future
  footprint or bypass the weaker-stage envelope. A flat, instantaneous-attitude
  Minmus6km/120m/s/-60m/s fixture has one main braking entry and descending
  terminal handoff at529m, no high hover. Single-burn optimality, finite-stage
  timing and actual steep terrain remain unverified. cmd/divertcheck writes
  raw terrain/correction-time data and a boot-log sidecar directly to archive;
  it samples for up to6 game seconds between points, with loading/export extra,
  and never controls flight. Use a saved test state or separately held craft.
  After 2a27aa2, the operator reported an "ok landing" on the RO9 Mun economy
  retry (2026-10-17). This is flight evidence for successful descent after the
  alignment and terrain-abort repairs. The supplied boot_012_core.log then
  confirmed grade=.076 (~4.35 deg), emergency=False, Sun12.4/Kerbin7 deg,
  targetShift6435 m, guidanceMiss12.6 m, requestedMiss6447.6 m, remainingDv830.5.
  Main braking lasted146.1s; TARGET_REFINE exited after15.8s on its climb
  limiter, APPROACH lasted61.4s, VERTICAL_DESCENT43.4s. The log ends at the
  reboot into RETURN_SETUP; actual surface-return setup/ascent is not logged.
  Landing cost lacks a starting dV sample. A stock-body impulsive estimate
  for the configured 10 km parking/53 km Kerbin Pe route is ~565 ascent
  +313 departure=877 m/s before finite-burn losses, exceeding830.5. This is
  an estimate, not a live return node or a proof of impossibility. The return
  executor checks affordability only once in orbit; a coupled pre-ascent
  budget remains an open planning gap. Do not claim return is affordable.
  A Minmus orbit near20 deg raised an equatorial-target concern, but the
  reported landing-light node lat19.045/lng129.478 identifies the REAL target,
  not the impact. dist/downfield19.23km and cross.04/7.18km alone describe
  the intended phantom overshoot; no plane-change defect is established.
  Logs now label target/impact/hit coordinates. Fresh flexible automatic
  plans in bound orbit refresh cached targets from the current ground track;
  no eligible light/radio site holds instead of reverting to the old lock.
  Precision/manual sites and retained/interrupted nodes remain protected.
  Source-driven20-degree Minmus policy fixtures pass, not flight validation.
  The operator then reported that ground-track refresh did NOT fix the
  slow/wandering deorbit solve or missing north/south correction. Confirmed
  source causes: economy profiles left NORMAL_DV_CAP=0; the solver polished
  a 1-D retrograde root; light checks preceded footprint rejection. The
  replacement measures downrange/cross response jointly, tries timing first
  (+/-120s) then bounded normal, with shared trust scaling and improving-only
  backtracking. Economy permits normal10m/s, prefers cross250m, rejects>500m.
  A global64-trial budget and scoped planning IPU floor bound work; boot
  restores landing_prior_ipu after interruption. Final/retained UNFLOWN bound
  nodes keep geometry/FPA/terrain/light/cutoff checks plus fuel/normal caps.
  Do not add a new planning hold to interrupted/suborbital recovery. Independent
  20-degree Kepler/source fixtures cover both normal signs, timing-only,
  nonlinear backtracking, saturation, singular response, budgets, geometry
  before light and CPU restoration; these are not Trajectories/KSP flight proof.
  The next Minmus attempt held with no accepted footprint; its old message
  claimed four orbits even when the 64-trial budget could stop early. Confirmed
  linkage defect: the light picker returned a future ground-track pass UT,
  but _autoLandingTarget discarded it after logging, and the solver started
  at earlier passes. Minmus rotation can put that site kilometres sideways.
  Fresh auto plans now carry transient pass context through terrain refinement
  and try its approaching half-orbit first, then later windows. Fixed targets
  reset that context; retained/interrupted recovery and all native acceptance,
  normal/fuel, light, terrain and cutoff gates remain. Logs report actual
  windows/candidates/trials and stop reason. An independent20-degree Minmus
  fixture reproduces the old64-trial hold and resolves eight selected unburned
  ground-track sites within16 trials and <1m/s normal. Not yet flight-validated.
  The operator subsequently reported another accepted, visibly off-target
  Minmus node: target18.241,76.9115, optional SCANsat search found no safe
  site, then Executing deorbit burn T+7031s. Paused, still unflown in orbit.
  They request dismantling/rebuilding LAND_DEORBIT and authorize diagnostic
  command metrics. Do not explain this accepted node away as a temporary
  trial, or treat the previous Kepler fixtures as live integration proof.
  cmd/deorbitcheck captures the retained node, native/TR contacts and both
  longitude/quaternion transforms, policy and vectors, in a separate log.
  It has no flight/phase/node mutations. TR source confirms node inclusion
  but asynchronous buffer publication; a fixed0.5s wait is not a freshness
  guarantee. Actual discrepancy evidence is pending; retain all existing
  guards while separating site selection, node planning and final validation.
  The operator could not find the diagnostic after running/rebooting. Its
  first version wrote linked reports outside logs/archive and used a local
  fallback whose collection depended on the installed boot. Schema2 writes ONLY to
  0:/logs/archive/_diagnostics, requires a link and verifies its completion
  row before success. Mid-capture link loss stays incomplete after reconnect.
  Legacy root/local reports are copied there without deleting originals.
  No installed boot-module update is required for this diagnostic routing.
  landingcheck now uses the same archive writer and readback verification;
  both reports include current-stage vacuum dV, active/reserve acceleration
  and engine Isp/separation slots. The shared writer stays archive-only and
  outside flight-band dependencies. Use these reports, not console copying.
  Landing also has a small resident landing_diagnostics recorder: actual
  candidate neighbors/reasons, no second scan; 64-row/16,000-character buffer.
  It appends directly to logs/archive/_diagnostics/landingdiag_* only during
  verified zero-thrust COAST with conservative V_ETA and H_ETA>=60s (15s cadence), or
  after landing/abort cutoff. Final checkpoint is read back and boot log copied.
  No logging-driven hover, burn-time archive access or installed boot update.
  Offline/no safe coast means deferred export; buffered rows are not reboot
  persistent and eviction counts are explicit. The larger operator-only
  diagnostic_log helper remains outside flight dependencies.
  The operator subsequently reports a renewed hover at260m (2026-10-17),
  with no state/commanded-speed log yet. This remains unresolved: do not
  claim the earlier high-coast repairs establish an efficient terminal
  landing. The recorder keeps the real HUD current/commanded speeds,
  distance, throttle and pending-search flag every2s to distinguish a
  deliberate approach/search hold from tracking failure on the next retry.
  Schema2 adds unrounded controller targets plus continuous local/target/
  control/burn heights, search exhaustion, state age, physical thrust/mass,
  facing-up fraction and raw/pilot throttle. A source replay at260m/zero
  velocity reproduces targetVs0/17.79% throttle for exhausted search with
  g.491/acc2.76, versus -5m/s/zero initial throttle for active search. This
  establishes a mechanism, not which branch the live craft occupied.
  The operator then reports the Minmus lander landed and reached return
  planning, but ESCAPE held at dV170.20/available1038, predicted Kerbin
  Pe54717 versus53000. Landing success does not resolve the hover's cause.
  Confirmed planner mismatch: the fuel-weighted score can favor a Pe outside
  the separate1km entry gate. A bounded native-Pe polish now follows that
  search (six iterations, improving-only backtracking, +/-5m/s steps and
  +/-10m/s total prograde change). Already acceptable nodes keep their cost.
  The existing1km/fuel rejection gates and downstream actual-orbit MCC
  corridor remain; no tolerance relaxation or new BPLANE phase. Prescribed
  response/source fixtures pass, native KSP flight evidence still pending.
  Follow-up Minmus failure (25.14deg,9.5x10km,1195.8m/s available): the
  separable timing/thrust seed stopped at Pe1578.6km; its one-axis polish
  made no improvement. Do not relax the1km entry gate. Failed polish now
  invokes a native-patch time/prograde/signed-normal pattern search, with
  a joint time/thrust coarse seed, available-dV bound,256 trial/32 round/
  20 game-second limits and Abort. Planning settles warp first. Independent
  Kepler/SOI fixtures for inclined Minmus with the physical escape seed reach
  the corridor in202-211m/s;
  this is not a native replay or finite-burn proof. Automatic entry/fuel/
  lost-patch/Abort rejection removes only its unflown node before yielding;
  a pre-existing operator node blocks replanning without deletion. Explicit
  previews still retain their inspection node. No installed bootstrap change.
  Optional AEROBRAKE_AP_BURN now enables fuel-driven, finite-burn Ap reduction
  with Pe-preserving steering. Default0; RO9 explicitly enables1 (authorized
  craft difference from RO8). cmd/aeroassist takes ONLY boolean0/1. No fixed
  total/pass dV caps: usable fuel is MIN(ship,stage vacuum dV) minus optional
  reserve(default0). Config survives both generated return profiles. Plan at
  actual conic atmospheric-interface ETA180s, three ignition candidates plus
  finer verification, variable mass, automatic goalAp atmosphere+1km. Forecast
  is VACUUM, not a drag/thermal certificate. Native live upper/lower entry Pe
  corridor+100m margins, energy reduction, pressure<=.1atm, alignment<=5deg,
  atmospheric surface-retrograde limit10deg, fuel/stage/node/abort/freshness
  remain mandatory. Forecast impulse/time limits are computed, not preset dV
  allowances. No staging/activation. Physical cutoff precedes state/log I/O.
  Interrupted attempts retain their pass latch until observed entry AND exit;
  outside-atmosphere alone cannot re-arm a pre-entry burn. Planning/control
  IPU2000 is scoped; bootPreamble restores aerobrake_prior_ipu on interruption.
  Late inside-atmo boots skip assist until next pass. Entry alignment now
  compares the commanded surface-relative direction, fixing its mismatched
  orbital reference without widening the2deg/60s guard. Planar conic/source
  fixtures supplement flight tests; atmosphere/thermal/engine-lag validation
  and actual pass-count savings remain unestablished.
  Routine suite:157 cases pass; each measured<1s. The new long source-owner
  replay is0.75s after a fixture-local three-component vector magnitude
  optimization; steps/tolerances remain unchanged. New checks include869m/s
  uncapped eligibility/execution, useful-energy stopping with3200m/s,
  reserve100m/s, independent conic/time/Pe derivatives, drag/stale control,
  interruption/cutoff latches and profile persistence. Pe feedback uses a100m
  deadband to avoid large radial corrections for tiny near-Pe conic drift.
  Operator reports an apparently fixed off-retrograde powered burn, ending
  with153m/s left, then repeated aligned RETROGRADE entry logs. Native post-burn
  Pe/Ap and cutoff reason are not yet available: do not certify that burn from
  the navball or conic fixtures. Powered guidance intentionally departs from
  retrograde outside atmosphere to preserve Pe (about23deg at the illustrative
  fixture's3-minute point), so the old entry message did not describe the
  subsequent burn. Separate confirmed defect: entry LOCK used a sampled
  steerDir/refVec; moving-velocity source fixture reproduces41.7deg stale
  heading after coast. New _aerobrakeEntryDirection reads live suffixes for
  steering AND alignment after helper return; aligned rechecks are quiet.
  Explicit pre-ignition timeout retains zero thrust. STATS align begin/checked
  shows commanded offsets versus actual pointing error; result reports guard
  peakFacingErr and RAM-sampled peak offsets. No diagnostic I/O during thrust.
  Routine suite now161 cases, including finite-slew0/5deg/s ignition guards
  and moving retro/prograde entry targets. No KSP attitude/engine proof.
  On atmosphere exit the operator reports Pe51096m, Ap211.5km, and a newly
  very inclined orbit (pre/post inclinations and burn-cutoff Pe still absent).
  This is NOT a proven correctly flown assist. Guidance should be in span(r,v);
  investigate actual plane change separately from post-cutoff atmospheric Pe
  loss. User prioritizes raising Pe at the new Ap while still outbound.
  cmd/reentrype(target metres,default53000) reuses planLowerPe's element-based
  apoapsis vis-viva planner (also valid for positive prograde dV), validates
  native corridor/plane/Ap/time/fuel, then uses the existing executor and cutoff.
  No phase/profile mutations or circularization; failed/retained nodes survive.
  Independent Cartesian/inclined-conic fixtures reproduce1.594m/s for the
  reported orbit. This is a command recovery, not flight proof or an automatic
  between-pass Pe restoration. The older automatic trim still plans at now+60.
  Recovery chunk:163 routine cases pass, every measured individual<1s.
  After running recovery the operator reports 'Aerobrake: orienting for solar'
  without an apparent turn. Confirmed source linkage: _aerobrakeSolarWait
  UNLOCKed steering, then trySolarHoldTick(-1) accepted any positive flow as
  a new reference without calling orientForSolar. Source fixture reproduces
  an immediate warp with no orientation attempt. Coast now explicitly aims
  off rails before warp, using cached-first validation, with a wake deadline.
  orientForSolar's optional fourth arg, and solarHoldTick/trySolarHoldTick's
  optional second arg, propagate that deadline. Initial alignment required
  <2deg and angular rate<.03 before flow sampling;
  timeout/partial attempts cannot overwrite proven axis/peak. orient returns
  Boolean success; non-holding callers release steering after a failed aim.
  No new launch/pad search bypass outside the explicitly safe aerobrake coast.
  Existing eclipse/charge/flow maintenance deferrals remain. Those ticks are
  maintenance, never a replacement for explicitly installing a solar hold.
  Initial zero-flow re-aim also waits for actual warp release. STATS exposes
  aimed/flow/canWarp or unavailable/timeout/deadline; no false success message.
  Routine172 cases cover positive-flow initialization, failed/unavailable
  solar, bounded search/re-aim, cache preservation and maintenance deferrals.
  Source evidence only; this does not resolve the reported burn-plane change.
  Solar follow-up (operator timestamps1615136->1615218 before axis2/6,
  then alignment-timeout-or-deadline): reboot briefly appeared to help,
  but this is not evidence for stale code as the cause. Source had 30s per
  turn and repeatedly scanned opposite axes. SOLAR_AIM_TIMEOUT now90s;
  SOLAR_SEARCH_TIMEOUT300s bounds the entire call, capped by an earlier
  caller wake deadline. Same six axes now use perpendicular consecutive
  steps, with the first perpendicular axis closest to the current Sun
  direction. Probe+scan travel falls720-><=465deg before the final best-axis
  return; this is a geometry result, not flight timing proof. Automatic
  recovery stops at a settled candidate meeting the valid saved peak ratio;
  forced scans and invalid benchmarks still require full discovery.
  Per-turn start/result STATS records error/rate/time/label and separates
  alignment-timeout from search-deadline. Hold re-aim start/result and cache
  threshold/axis samples now persist as STATS; the aim waits are instrumented.
  176 routine cases include 40s turn success, stalled turn/deadline exits,
  all-axis preservation in60 rotated/reflected frames, early stopping and
  total-budget/cache preservation. Alignment/readout/cache safeguards stay;
  physical flight performance and repeated re-aim causes remain unproven.
  Operator requested broader solar alignment tolerance: SOLAR_AIM_TOLERANCE
  defaults5deg for measurements; SOLAR_HOLD_TOLERANCE10deg for cached-axis
  reuse, still gated by the valid saved flow benchmark. Rate<.03 and the
  1.5s readout wait remain; pointing/rate now rechecked after that wait too.
  Live steering still follows the Sun. Burn/landing/reentry tolerances are
  unchanged. Routine179 cases include angle boundaries, 8deg cached reuse
  with good flow, poor-flow/forced-search rejection and post-readout drift.
  Timing follow-up: ideal-attitude aero fixtures now normalize the full
  direction directly, reserving trig slew for finite-turn tests. Steps and
  tolerances are unchanged. Host load still moves the full codebase audit
  around1s; don't hide it in the slow pass or claim a hard wall-time bound.
  The supplied deorbitcheck_RO9_1305239.log actually AGREES between TR/native
  impact coordinates within0.2m (quaternion also agrees); this snapshot does
  not show a stale prediction or incorrect longitude transform. An independent
  two-body replay matches node Pe within0.12m and impact within3.1m. Its target
  is17km off the plane NOW but rotates65.8deg into a pass within65m of the
  actual descent path, ~2.93km above target terrain. These model numbers do
  NOT certify powered touchdown, local terrain or staging/disposal. Do not
  force a plane change based on the present-day map target. Reported hardware
  is1.287t/55kN, stage2->engine1, next-stage surfaceTWR5.59 (~2.74m/s2).
  Current-stage dV is still needed to budget strong-stage braking/disposal;
  the controller currently stages only when usable thrust runs out. The
  operator wants separation before touchdown while the discarded stage still
  impacts; that behavior is not implemented or guaranteed by this diagnostic.
  The subsequent landingcheck_RO9_1306245.log measures current stage364.9m/s,
  total1817.1, activeAcc42.74434, reserveAcc2.74024. Torch stage2 drops in1;
  Ant stage1 stays, 2kN/315s Isp. After14.85m/s deorbit, ~350m/s transfer dV
  remains, so ordinary ~134m/s main braking will NOT exhaust it. New optional
  LANDING_STAGE_DISCARD_HSPEED=80 in RO8/RO9 Minmus economy profiles performs
  an elective fueled-stage handoff during braking, only for an adjacent
  serial stack retaining the active CPU and all lander engines, with no
  additional propulsion whose fuel would inflate the lander budget. It
  reserves the existing weaker-stage envelope and braking dV plus700m/s;
  requires a bound descending, node-free, atmosphere-free orbit passing
  below measured periapsis terrain. A shared stage event verifies physical
  zero; the tick-driven pending cutoff blocks all throttle publishers and
  cancels after1s or invalidated clearance/budget. Existing recovery/limits
  and alignment remain. Mun defaults stay fuel-first. cmd/landingdisposal
  saves only these two overrides for the next landing-band boot, no node,
  phase, target or return changes. Contact is predicted, not debris clearance
  or component destruction. No flight validation yet.
  A flat target-elevation replay of the actual node opens the production
  gate54s/7.4km AFTER target pass. A point mass with measured thrust/Isp/mass,
  fuel depletion, instantaneous attitude and3s initial +3s stage delay ends
  main braking at1306m/8.1km aimpoint miss (transfer retained) or733m/9.3km
  (80m/s handoff). Both keep downward speed>20m/s, ~134m/s impulse. These
  are model values, not terminal landing/terrain/debris/CPU proof. The fixed
  ballistic lead still does NOT certify an exact powered target landing.
  To protect landing quality despite this footprint shift, orbital economy
  site search and UNFLOWN native acceptance now reserve a21km geographic
  Sun/radio region (LANDING_LIGHT_SITE_RADIUS, 0 opts out), with parallax
  and the existing time window. This is a planning margin, not a guaranteed
  touchdown region or terrain/eclipse certificate. Rankings also reserve it
  before evaluating preferred Sun/Kerbin elevation. The recorded target's
  Sun15.8/Kerbin29.5 fails the new regional margin on Minmus; replan it.
  Precision sites and interrupted/suborbital recovery keep the original
  point policy; all physical diversion/terrain/cutoff gates remain active.
  Landing previously never read ABORT. The guidance owner now latches its
  existing abort/cleanup path before loading another track; all throttle
  commands and both elective/ordinary staging also honor ABORT. Source
  fixtures cover abort during pending cutoff and missing-track recovery.
  The requested Mun return is direct ascent to Kerbin Pe53km, no KSC/mandatory
  parking orbit. cmd/directreturn is a LANDED, single-stage MODEL PREVIEW ONLY:
  bounded heading/pitch/dV search, RK4 mass/thrust, analytic SOI handoff, actual
  current-stage budget and fine-integration recheck. It never launches or
  changes phases/nodes. No native patch/terrain/attitude/resume controller is
  certified; do not bypass circularization in the existing ascent and call it
  a validated direct return. The synthetic ~977m/s/320s-Isp fixture is not a
  measured RO9 budget or an impossibility proof for its830.5m/s landed save.
  Do not treat this one landing as proof of optimal fuel use or
  broad terrain/craft coverage. BPLANE/SHAPE flew the
  Mun contract end-to-end (2026-06). RO8 `minmus_landing_return` recovered
  a lost encounter after a staged, low-thrust departure via BPLANE and
  reached COAST_1HALF (operator report, 2026-10-12). Midpoint refinement,
  capture/landing/return, and the new cutoff/input safeguards remain
  unverified on that flight. The companion RO8 `mun_landing_return` is
  the planned same-craft follow-up, not the Falcon profiles.
  The suborbital return arc
  (`lib/suborbit.ks` v3: elements-only arc + coast + targeted walk) is
  flight-proven — single-boot KRBCAP1 round-the-world hop, landed exactly
  on its predicted impact. The landatksc/KSC_DEORBIT recipe, native JSON
  state, and the scansat duty cycle flew real missions; the discover+focus
  deorbit scan found a 0.9km pass quickly on a 28-orbit polar hunt. Recent
  Duna/FalconHeavy Lambert, REFINE_BPLANE, Duna/Ike, high Molniya relay, and
  split landing-storage work is current but still needs careful flight
  confirmation. Still **not flight-proven**: goto, the rescue
  PRELAUNCH/MATCH/CREW_XFER chain, the reworked airplane control loops, SSTO
  phases, the drone. The legacy coupled solver (`_targetPatchElementsCoupled`
  and friends) is retired-in-place: the stale `deorbit_targeting ->
  maneuver_targeting` dep is already severed; delete the lib once the
  rendezvous/intersystem flows stop importing it.
- Audit status (2026-10-16): `docs/CODEBASE_AUDIT.md` records boot/config,
  dependency, cleanup, rover, phase-handoff and propulsion repairs. They have
  source fixtures only. `KSC_DEORBIT` lost its atmospheric handler during the
  vacuum solver refactor; historical flight proof does not apply to the
  current recipe. Its missing binding now holds explicitly. Offline
  future-band/landing-track availability and crash-safe state replacement
  remain open. Do not remove the legacy targeting solver: MCC still uses it.
- Useful sandbox: quick brace-balance check over edited `.ks` files (strip
  `//` comments and strings, count `{`/`}`) catches most structural slips.
