# Fully immersive VR for the Blue Rhino PDT trainer: feasibility, architecture and equipment

Status: planning draft, 22 Nov 2026. Prices are approximate (late 2026, UK) and need checking against current quotes before any budget is set.

## 0. What this builds on

What is in this folder:

- **`pdt_trainer/`**: a Godot 4 desktop prototype. It has a 3D procedure simulator (palpate, mark, local anaesthetic and incision, ETT withdrawal under video laryngoscopy, needle, wire, Blue Rhino dilatation, tube, confirmation, sign out), Learn mode (29 steps), Sequence practice and 10 emergency drills.
- **`scripts/sim_model.gd`**: a rules engine that doesn't depend on rendering (`extends RefCounted`). It traces the needle through rings and hazards, aspirates, evaluates the dilator (posterior and anterior wall, stoma Fr) and tracks the wire and tube paths. It is the most valuable asset for a VR build, because VR can call it unchanged.
- **`data/*.json`**: all clinical content and geometry, editable without code. Clinical review is still **not complete** (`CLINICAL_REVIEW_SHEET.md`).
- **`assets/trachea.obj`**: larynx, carina and bronchi from the physical **3D-print trainer** (about 107k faces), in millimetres.
- **Reference photos**: larynx and trachea, neck anatomy, Blue Rhino dilator, COETT, laryngoscopy and trach tube.
- The previous AR idea is only recorded as "AR overlay for the physical trainer" under *Not yet built* in the README. There are no AR design notes in the folder, so the AR comparisons below are from first principles.

## 1. Executive summary

| Question | Answer |
|---|---|
| Is true VR technically viable? | **Yes for procedural, spatial and decision training. No, not yet, for psychomotor "feel"** (puncture give, loss of resistance, dilator force) without extra hardware. |
| Biggest bottleneck | **Haptics and tracking precision.** The sim scores interspaces at ±1.3 mm and midline at 3 mm. Consumer hand tracking is roughly 5 to 15 mm accurate and has no force. Controllers are about 1 to 2 mm accurate but have the wrong grip and no resistance. |
| Recommended path | **A standalone Quest 3 VR port of the existing Godot project (Phase 1).** It reuses `sim_model.gd` and the JSON as they are. Then **a registered mixed-reality hybrid with the 3D-print trainer as a passive haptic proxy (Phase 2)**, which merges the VR and AR tracks. Use a force-feedback needle device (Phase 3) only if validation shows the feel of the puncture matters. |
| Engine | **Stay in Godot 4** (built-in OpenXR, Quest export from macOS). Move to Unity only if Phase 3 needs vendor haptics or FEM SDKs that you don't want to wrap in C++. |
| VR vs AR | VR wins on scenario control: the whole ICU bay, the team, the monitor, bleeding and desaturation, and repeatable hazards. AR or MR on the physical model wins on touch and true hand-to-tissue registration. **They converge in a passthrough-MR build on the same headset.** |

## 2. Feasibility assessment

### 2.1 Anatomical fidelity

| Element | Current prototype | VR requirement | Feasibility |
|---|---|---|---|
| Trachea, larynx, bronchi | Print-model mesh plus procedural rings from `sim.json` | Same. Rings must stay data-driven so that what you see matches the scoring. | Ready |
| Neck surface | Sculpted displacement (`_neck_disp`) | Needs to look better at 30 to 50 cm stereo viewing distance. Skin pores and hair don't matter, but the shape, shading and how the landmarks look under the skin do. | Medium: sculpt or retopologise one neck in Blender, bake normal maps |
| Deep structures (thyroid isthmus, anterior jugular vein, innominate artery) | Parametric boxes in `sim.json` | Visible meshes for cutaway and ultrasound teaching, and collision volumes for the needle trace | Medium: segment from an open-licence CT with 3D Slicer or TotalSegmentator, then simplify |
| Variant patients (obese, thyroid, vein, artery) | Parked in `patients_later` | Blend shapes on one base neck, driven by `Da` and the hazard positions | Medium |
| Bronchoscope and VL views | SubViewports with `scope_mask.gdshader` and the mucosa texture | Become a **virtual monitor in the room**, as in real life | Ready (cost: see 3.4) |

Stereo depth helps here more than in any other part of the procedure. Judging needle angle (0 to 30° caudad) and lowering the dilator handle (55 to 65°) is much easier in stereo than on a 2D screen, which is the main educational argument for VR.

### 2.2 Haptic feedback limits

The procedure uses touch at four points:

1. **Palpation** of the thyroid notch, cricoid and rings, plus a pulsation check. VR has no way to give this. Hand-tracking poses can trigger a "palpate here" result and controller vibration can stand in for a pulse, but the learner doesn't learn to *find* the cricoid. **A passive physical neck (the 3D print with a skin layer) solves this completely.**
2. **Needle puncture**: resistance builds, then there's a "pop" of loss of resistance into the lumen, and the posterior wall feels firm. Controller vibration can mark the pop as a cue, not a feel. Only a grounded force-feedback device reproduces it. Desktop devices (3D Systems Touch class) peak at about 3 to 8 N, which is roughly enough for needle forces.
3. **Guidewire**: free passage vs resistance, where forcing is rated bad. This is low force and can be represented reasonably with vibration plus refusing to advance ("stalls").
4. **Dilatation and tube insertion**: tens of newtons, rotational alignment and a curved path. **No affordable desktop haptic device delivers this.** The realistic options are a physical proxy (a real Blue Rhino in a silicone trachea, as in the 3D-print trainer) or visual and audio force cues.

**Conclusion:** pure VR teaches *where*, *which angle*, *what order* and *what to do when it goes wrong*. It does not teach *how it feels*. Say this plainly in the learning objectives so nobody claims psychomotor skill transfer that hasn't been tested.

### 2.3 Hand tracking vs controllers vs tracked tools

| Input | Precision | Realism | Problems for PDT | Use for |
|---|---|---|---|---|
| Hand tracking (Quest 3, Vision Pro, Galaxy XR) | Roughly 5 to 15 mm, jittery, loses tracking when the hands overlap or are near the face | Natural | Fails when holding thin tools (needle, wire), and the hands overlap during wire and dilator handling. No haptics. Too coarse for ±1.3 mm interspace scoring. | Palpation gestures, UI, team-communication gestures, Learn mode |
| Standard controllers | About 1 to 2 mm, stable | Poor grip: a pistol grip is not a syringe grip | Wrong motor pattern | MVP needle, wire and dilator handling, with **snap and constraint aids** |
| Tracked stylus (Logitech MX Ink for Quest, about £120) | Sub-centimetre and good for line work, with a pressure tip | Pen grip, close to how a syringe is held | Only one hand, and the tip has to be calibrated as the needle tip | **The best low-cost needle and syringe proxy** |
| 3D-printed tool shells on controllers or trackers | Same as the base device | Right shape and weight distribution | Calibration, and the weight unbalances the controller | Dilator and tube handles |
| Grounded haptic stylus (Phase 3) | Under 0.1 mm | Real resistance | Small workspace (about 16 × 12 × 7 cm), tethered, has to be co-registered with the headset | Needle puncture only |

**Precision mismatch, which is critical.** `sim.json` scores ring interspaces 5 mm apart with a ±1.3 mm tolerance. In VR, raw hand or controller noise would decide the score, not the learner's skill. Options:

- Hold the needle tip fixed once it touches skin. After that, only angle and depth are controlled, with low-pass filtering. This copies what the desktop sim already does with W, S, A, D, Q and E.
- Show tracking confidence and widen tolerances when confidence is low. Never mark a safety-critical error as caused by the learner if it came from tracking noise.
- In Phase 2, resting the hand on the physical neck stabilises the tool, which fixes most of the problem.

### 2.4 Visual realism

- **What matters:** anatomy legible at arm's length, convincing depth cues (shadows and contact shadows of the needle on skin), a wet-mucosa bronchoscope view (already built), blood on the skin and in the scope view, ETT cuff transparency, and readable monitors.
- **What doesn't matter much:** photoreal faces or a fully rendered ICU. A cluttered but low-detail bay is fine.
- **Standalone limits:** there is no real subsurface scattering on Quest, so fake it with wrap lighting and a red-tinted rim in `anatomy.gdshader`. Translucent layers (the cutaway skin) cost overdraw.
- **Tissue deformation:** skin tenting under the needle, the stoma stretching under the dilator, tracheal wall indentation. Fake it on standalone with vertex-shader displacement driven by tool depth from `sim_model`. Use position-based dynamics or FEM (SOFA framework) only on PC VR in Phase 3.

### 2.5 Practical viability

| Factor | Assessment |
|---|---|
| Cost per training station | About £300 to £500 (Quest 3 or 3S) vs £10k+ for a high-fidelity part-task trainer. Very favourable. |
| Setup in a hospital | Standalone, wireless, about 2 × 2 m standing space. Fits a seminar room. |
| Unsupervised practice | Possible for Learn, Sequence and drills. The procedural sim should be faculty-debriefed at first. |
| Team realism | PDT needs two operators. VR can network the bronchoscopist and proceduralist (Phase 2+) or script the airway operator. **This is a real advantage over a single-user desktop sim.** |
| Content reuse | High. The JSON-driven steps, drills and scoring carry over unchanged. |

## 3. Workflow and software architecture

### 3.1 Recommended layering

```
┌──────────────────────────────────────────────────────────────────┐
│ XR presentation (Godot OpenXR)                                    │
│  XROrigin3D · head + 2 hands/controllers · passthrough (Phase 2)  │
│  World-space UI panels · virtual monitors (scope, VL, vitals)     │
├──────────────────────────────────────────────────────────────────┤
│ Interaction layer (NEW)                                           │
│  Grab/attach · tool state machines · constraint solver            │
│  (needle pivot at skin, wire through sheath, dilator on wire)     │
│  Input abstraction: hand | controller | stylus | haptic device    │
├──────────────────────────────────────────────────────────────────┤
│ Procedure orchestration (adapted from sim_screen.gd)              │
│  Step machine 1–10 · prompts · error log · debrief                │
├──────────────────────────────────────────────────────────────────┤
│ Simulation core (REUSE: sim_model.gd)                             │
│  trace() · aspirate() · dilator_eval() · wire_through() · trach   │
│  + physiology/vitals engine (from emergency_screen + monitor.gd)  │
├──────────────────────────────────────────────────────────────────┤
│ Content (REUSE: data/steps.json, sim.json, emergencies.json)      │
├──────────────────────────────────────────────────────────────────┤
│ Telemetry: xAPI/CSV event log, pseudonymised (NEW)                │
└──────────────────────────────────────────────────────────────────┘
       ↑ optional 1 kHz haptics thread (Phase 3, GDExtension C++)
```

Main refactoring job: `sim_screen.gd` (1,303 lines) and `view3d.gd` (1,460 lines) currently mix procedure logic, mouse and keyboard input, and rendering. Split them into **step orchestration** (kept), **tool controllers** (new, XR-specific) and **scene building** (the procedural neck, rings, glottis, dilator and tube geometry are kept). After that, the desktop and VR builds share everything below the interaction layer, so one clinical sign-off covers both.

### 3.2 Coordinate frame

The sim works in millimetres in a neck-local frame: v is the distance below the cricoid's lower border, u is depth, x is lateral. OpenXR works in metres in a stage frame. Keep a single `NeckAnchor` node with scale 0.001 and the patient's pose. Convert tool tips into neck-local millimetres before calling `sim_model`. In Phase 2, this anchor is what gets registered to the physical trainer.

### 3.3 Interaction mechanics, step by step

| Step | VR mechanic | Constraint / assist | Scoring hook (existing) | Feedback |
|---|---|---|---|---|
| 1 Palpate | Index fingertip (hand tracking) or controller tip touches neck colliders for the thyroid notch, cricoid and rings | Dwell of about 0.5 s registers it | Landmark found, pulsation check | Pulse vibration over a vessel; Phase 2 gives real touch |
| 2 Mark | Pick up a skin marker and draw on the neck surface (decal) | Projected onto the skin | `classify(v)`, `midline_rating(x)` | Mark stays visible |
| 2a Ultrasound (optional) | Probe tool; a virtual US screen shows a slice through the hazard volumes | Slice plane follows the probe | Hazard seen before marking | US image on the monitor |
| 3 LA and incision | Syringe injects (trigger or plunger), scalpel draws a line (length and orientation measured) | Blade depth is capped | Order, incision 1.5 to 2 cm, stab or deferred incision | Bleb, small ooze |
| 4 ETT withdrawal | Video laryngoscope view on a monitor. The **other hand** or the **airway partner** pulls the ETT at the mouth; a cuff syringe deflates and reinflates it | Tube moves along a 1-DoF path | Cuff and tip vs cords, skin-mark level | Scope and VL insets, leak on the vitals |
| 5 Needle | Grab the syringe, put the tip on the skin, then **lock the tip and pivot**. Hand orientation sets the cranio-caudal and lateral angle; push and pull set depth; trigger or plunger aspirates | Low-pass filter, pivot lock, depth rate limit | `trace()`, `aspirate()` (bubbles, posterior wall, ETT impalement) | Bubbles in the syringe barrel, needle in the scope view, vibration at wall crossings |
| 6 Wire | Two hands: one holds the sheath, the other feeds the wire (pinch and drag along the wire axis) | Wire is constrained to the sheath axis, then follows the `wire_through()` path | Length 85 to 115 mm, cranial path, forcing | Wire in the scope view, stall vibration |
| 7 Dilate | Grab the Blue Rhino handle. Its curve is constrained to the wire, so the hand controls advance and handle angle (the existing 2-DoF model) | Projected onto the wire path; handle angle is free within -10 to 75° | `dilator_eval()`: stoma Fr, posterior and anterior wall, laryngeal heading | Black mark at the skin, posterior wall tenting in the scope, force cue rising with diameter |
| 8 Tube | Grab the loaded tube and push it perpendicular, then rotate caudad (currently a menu choice; becomes a gesture) | Constrained to the wire and guiding catheter | Tube path points, seated | Flange at the skin |
| 9 Confirm | Move the scope to the new tube, suction catheter, connect the circuit | Snap-to-port | FICM order, capnography on the right circuit | Capnogram appears |
| 10 Sign out | Point at or select items on a world-space checklist; a bedhead sign object | — | Existing sign-out rules | Debrief panel |

Emergency drills (`emergencies.json`) work well in VR as **in-situ events during the procedure**: the monitor alarms during step 7, and the learner must stop, say what they're doing (voice, or a choice panel) and act. The existing node graph drives it unchanged.

### 3.4 Rendering requirements

| Target | Standalone (Quest 3 class) | PC VR |
|---|---|---|
| Frame rate | 72 Hz minimum, 90 Hz preferred; **never drop below** | 90 Hz |
| Renderer | Godot Mobile or Compatibility, Vulkan, foveated rendering on, MSAA 4× | Forward+ |
| Triangle budget (visible) | About 300k to 500k | 2M+ |
| Draw calls | About 100 to 200 | 1,000+ |
| Secondary cameras | Bronchoscope and VL monitors at **256 to 512 px, 30 Hz update** (not `UPDATE_ALWAYS` at full rate as now). Only one updates at full rate when it is in focus. | Full rate |
| Trachea mesh | Decimate the 107k-face print mesh to about 25k for standalone, keep a high-poly normal map | As is |
| Transparency | Limit the cutaway skin to one translucent layer, and offer cutaway as a clipping plane instead | Fine |
| Text | World-space UI at least 24 px tall at 1 m, high contrast | Same |

### 3.5 Multiplayer (Phase 2+)

Two headsets: proceduralist and airway/bronchoscopy operator, with an optional instructor tablet that triggers emergencies and watches a spectator view. Godot's high-level multiplayer (ENet) on a local network is enough. The sim state is small: tool poses at 30 Hz plus discrete events. One headset is authoritative for `sim_model`.

## 4. Equipment and hardware

### 4.1 Development hardware and software

| Item | Recommendation | Approx. cost | Notes |
|---|---|---|---|
| Engine | **Godot 4.4+** (project is 4.x), built-in OpenXR, **Godot XR Tools**, **Godot OpenXR Vendors** plugin (Meta passthrough, hand tracking, scene anchors) | Free (MIT) | Keeps the whole existing codebase |
| Alternative engine | Unity 6 + XR Interaction Toolkit + Meta XR SDK | Free under the revenue threshold | Move only if vendor SDKs (OpenHaptics, SOFA-Unity, HaptX) are mandatory |
| Not recommended | Unreal Engine 5 | Free / royalty | Best visuals, but heavy for Quest, C++/Blueprint, no reuse of GDScript |
| Primary dev headset | **Meta Quest 3 (512 GB)** | About £470 | Largest install base, good passthrough for Phase 2, hand tracking, MX Ink support |
| Second test headset | Quest 3S (cheapest likely deployment target), or a Pico 4 Ultra / Galaxy XR for OpenXR portability | £290 to £1,800 | Catches vendor lock-in early |
| Dev computer (current Mac) | **Fine for standalone development**: Godot exports Android APKs to Quest over USB/ADB from macOS | — | **Bottleneck: Quest Link / Air Link and SteamVR are Windows-only**, so there's no live tethered PC-VR preview on a Mac. You iterate by deploying to the headset each time (about 30 to 60 s per build). |
| Windows PC (needed for PC VR, Phase 3 haptics, FEM) | RTX 4070 / 5070 or better (12 GB+ VRAM), Ryzen 7 / Core i7, 32 GB RAM, USB-C 3.x, Wi-Fi 6E router for Air Link | £1,400 to £2,000 | Only needed from Phase 3, or earlier if you want tethered debugging |
| Android tooling | Android SDK, OpenJDK 17, Godot Android export templates, Meta Quest Developer Hub (macOS supported) | Free | Developer-mode Meta account needed |
| 3D content | Blender (retopology, sculpt, bake), 3D Slicer + TotalSegmentator (CT to mesh), MeshLab, existing Python tools | Free | Use open-licence CT only, and record the licence as already done for UAAL |
| Profiling | OVR Metrics Tool, RenderDoc, Godot profiler | Free | Watch GPU frame time under 11 ms |
| Version control | Git + Git LFS (the `.obj`, textures, zip) | Free | The folder isn't under version control yet; set this up before refactoring |
| Optional | Logitech MX Ink (stylus as needle), spare Quest controllers for 3D-printed tool shells | About £120 + print costs | Prototype the grip early |

### 4.2 Deployment and end-user hardware

| Tier | Hardware | Pros | Cons | Fit |
|---|---|---|---|---|
| **A. Standalone (recommended)** | Meta Quest 3 (or 3S at about £290) with a wipeable facial interface and an elite or battery strap | Cheap, wireless, no PC, passthrough for MR, easy to fleet-manage with Meta Horizon Managed Solutions or a third-party MDM | Mobile GPU limits realism, Meta account and data policy needs IG review | Phases 1 to 2, teaching departments |
| B. Standalone premium | Apple Vision Pro / Samsung Galaxy XR (Android XR) | Best displays and hand and eye tracking | £1,800 to £3,500. Vision Pro needs a visionOS build and Godot support there is newer and less mature. Weaker controller story. | Demo and research only |
| C. PC VR | Windows PC (RTX 4070+) + Quest 3 via Link, or a dedicated PC headset (e.g. Pimax, Varjo XR-4 for clinical-grade clarity) | Highest fidelity, FEM tissue, 1 kHz haptic devices | Tethered, £2k to £10k+ per station, IT setup | Phase 3 skills lab station |
| D. Desktop (existing) | Any PC or Mac | Zero barrier | No stereo or embodiment | Keep as the fallback and for pre-learning |

**Minimum runtime spec to publish:** Quest 3S or equivalent with OpenXR 1.0, 6DoF controllers, a 2 × 2 m standing area (seated also supported), and sessions of 20 to 30 minutes.

### 4.3 Specialised peripherals (optional and advanced)

| Category | Examples | Approx. cost | What it adds to PDT | Limits |
|---|---|---|---|---|
| **Passive haptic proxy (highest value)** | Existing **3D-print trachea** inside a silicone neck skin on a shoulder-roll mannequin, **registered** to VR with Quest passthrough and a 3D-printed fiducial jig or controller-touch calibration (touch 3 to 4 known points) | £200 to £1,000 materials | Real palpation, real resistance for the needle, a real dilator and tube where practice consumables are used, hands resting on the neck | Registration drift (aim for under 3 mm), consumables wear out, real sharps under a headset need a sharps protocol. **This is where the AR and VR tracks merge.** |
| Tracked stylus | Logitech MX Ink | About £120 | Pen-like syringe grip, analogue tip pressure as "plunger or contact" | No force feedback |
| Vibrotactile gloves | bHaptics TactGlove | About £300 | Pulse under the fingertips, pop cues | Vibration only, adds hand-tracking occlusion |
| Force-feedback gloves | SenseGlove Nova 2, HaptX G1 | About £5k / £20k+ | Grasp resistance on tools | Neither reproduces needle penetration, which is mostly axial. Poor value here. |
| Grounded haptic stylus (needle) | 3D Systems Touch / Touch X (OpenHaptics), Haply Inverse3, Force Dimension omega / sigma | About £2.5k to £8k (Touch / Inverse3); £20k+ (Force Dimension) | Real loss-of-resistance profile: skin give, a resistance peak at the anterior wall, the pop, a hard stop at the posterior wall, ring vs interspace feel | 1 kHz haptic loop (needs C++ GDExtension or Unity), small workspace, must be co-located with the virtual neck (calibrated mount), forces from the literature need tuning by clinicians |
| Custom needle simulator | Linear actuator or brake on a 1-DoF needle carriage (Arduino or Teensy + load cell), used for the axial direction only | £300 to £1,500 build | Cheapest believable puncture "pop"; angle comes from the tracked mount | A hardware engineering project, and it needs the same calibration |
| Dilator force | Physical Blue Rhino in a silicone trachea (passive), or a motorised brake on a tracked handle | — | Dilator force is tens of newtons, beyond desktop haptics | Passive proxy is the only practical route |
| Voice | Built-in headset mic + on-device speech recognition | — | Closed-loop communication ("stop, call for help"), team brief | Accent and noise robustness |
| Eye tracking | Quest Pro (discontinued), Vision Pro, Galaxy XR, Varjo | — | Research metrics: did they look at the scope before advancing? | Privacy, consent |

## 5. Bottlenecks and risks

| # | Bottleneck | Impact | Mitigation |
|---|---|---|---|
| 1 | **No haptics in pure VR** | Psychomotor skills don't transfer, and there's a risk of wrong force expectations | Scope Phase 1 claims to procedural and decision skills; Phase 2 passive proxy; Phase 3 needle haptics |
| 2 | **Tracking precision below the scoring tolerances** | Unfair scoring, learner frustration | Pivot lock, filtering, tolerance scaled to tracking confidence, physical hand rest |
| 3 | Refactoring the mixed UI and logic scripts | Delays the VR port | Split `sim_screen.gd` and `view3d.gd` first and keep the desktop build working as a regression baseline (the `tools/snapshot*.gd` scripts can become automated checks) |
| 4 | Secondary-camera cost on Quest | Frame drops cause sickness | Lower monitor resolution and refresh rate, update only the focused monitor |
| 5 | Mac-only dev machine | No PC VR, slower iteration | Standalone-first; add a Windows PC at Phase 3 |
| 6 | Two-person procedure | A single-user sim misrepresents teamwork | Scripted airway operator now, networked second user in Phase 2 |
| 7 | Registration drift in MR | Visual and physical mismatch breaks trust | Re-register at every session start, check against a fiducial before each needle step, show the error |
| 8 | Clinical content still unreviewed | Can't use for training | **Finish `CLINICAL_REVIEW_SHEET.md` before any VR learner exposure.** VR adds new items to review (force cues, gesture mappings). |

## 6. Safety considerations specific to medical VR training

**Learner physical safety**

- **Cybersickness:** no artificial locomotion (the learner stands at a fixed bedside), a stable horizon, no camera motion the learner didn't cause, 72 Hz or more at all times, and a comfort vignette if the patient table is repositioned. Screen with SSQ before and after in pilots. Keep sessions to 20 to 30 minutes.
- **Space and trips:** a guardian boundary, a cleared 2 × 2 m area and a faculty spotter. Seated mode for limited mobility.
- **Photosensitivity:** avoid flashing alarms. Use steady colour plus sound for monitor alarms.
- **Sharps in MR (Phase 2):** use blunted training needles and scalpels. Passthrough is lower resolution than normal vision and depth is imperfect, so real blades should not be used under a headset.
- **Hygiene:** shared headsets in clinical areas need wipeable PU facial interfaces, disposable covers and UV-C cabinets or wipes approved by infection prevention. Don't bring headsets from clinical areas into the sim room without decontamination.

**Educational safety (negative transfer)**

- Wrong haptic or force cues can teach the wrong "feel". Every force cue needs clinician sign-off, and Phase 1 should **cue, not simulate** force.
- Assistive constraints (pivot lock, snap to wire) must not become habits that hide unsafe technique. Fade them out across difficulty levels, and score the raw input as well as the assisted result.
- Keep the existing principles: **no timers or speed points**, and **safety-critical errors reported separately** in the debrief.
- Validation before use in a curriculum: face and content validity (expert panel), construct validity (novices vs experienced operators on the sim's metrics), then transfer. Report against a validity framework (e.g. Messick). The current model is schematic ("typical-adult schematic values, not measurements"), so say that in-app.
- VR is an **adjunct**: it doesn't replace supervised clinical practice or local credentialing.

**Data and governance**

- Performance logs are personal data under UK GDPR when linked to trainees. Pseudonymise, store locally or on a trust-approved server, and get DPIA and IG sign-off before deployment. Check the Meta account and telemetry terms with trust IG, or use managed enterprise accounts.
- A pure training simulator is generally **not a medical device**. That would change if it imported real patient CT to plan a specific patient's procedure. Keep patient data out of scope.
- Keep content licences (CT datasets, UAAL CC BY 4.0) recorded in the README as now.

## 7. Phased roadmap

| Phase | Deliverable | Key work | Rough effort (one developer + clinical input) |
|---|---|---|---|
| 0 | Prep | Git repository, clinical review sign-off, split logic from UI in `sim_screen.gd` / `view3d.gd`, automated snapshot regression | 3 to 5 weeks |
| 1 | **Standalone VR MVP (Quest 3)** | OpenXR rig, world-space Learn and Sequence panels, procedure steps 1 to 10 with controller and MX Ink interactions, virtual scope, VL and vitals monitors, in-procedure emergency drills, debrief, performance pass | 3 to 5 months |
| 1b | Pilot | 10 to 20 novices and 5 experts: usability (SUS), sickness (SSQ), face and content validity | 1 to 2 months |
| 2 | **MR hybrid with the physical trainer** | Passthrough, registration of `NeckAnchor` to the 3D print, real palpation and needle into the silicone, a networked second operator, instructor tablet | 3 to 4 months |
| 3 | Force-feedback needle (only if 1b and 2 show the need) | Windows PC VR station, GDExtension for OpenHaptics or Haply, 1 kHz puncture force model tuned by clinicians, co-located mount | 3 to 6 months + hardware |

**First actionable steps**

1. Put `pdt_trainer/` under Git and complete the clinical review sheet. Both are prerequisites for everything else.
2. Buy one Quest 3, add the Godot OpenXR Vendors plugin, and get the existing 3D scene (`view3d.gd`) rendering in stereo with a static XR origin at the bedside. This tests performance against the budget in 3.4 within days.
3. Prototype **only step 5 (needle)** in VR with the pivot-lock mechanic, once with a controller and once with an MX Ink stylus, and measure how scoring varies from tracking noise against the ±1.3 mm interspace tolerance. That one experiment decides whether the Phase 1 interaction design holds up.
