# PDT Trainer, version 1.1 (TRACOE experc Set twist, with Blue Rhino as an option)

**Version history:** v1.1 (December 2026) added a mobile layout (chosen automatically, with a switch on the menu), a second patient in the simulator, and two feedback questions comparing mobile with desktop. v1.0 (21 Dec 2026) was the first public release. v0.4 (20 Dec 2026) added a technique choice on the menu (TRACOE experc Set twist is the default; Blue Rhino kept), anonymous feedback with a random code, and a Web export. See `../FEEDBACK_AND_WEB.md` and Part E of `CLINICAL_REVIEW_SHEET.md`. Built and run in Godot 4.7.

A game for computers, tablets and phones, for people who have never performed a percutaneous tracheostomy.
Modes: **Procedure simulator** (spatial: palpate landmarks, mark the site, angle and advance the needle, wire, dilator, tube), **Learn** (32 steps with rationale), **Sequence practice** ("what do you do next?"), **Emergency drills** (9 branching scenarios with a simulated monitor: 4 during insertion, and 5 tracheostomy and laryngectomy emergencies from the FICM/ICS 2020 guidance and the NTSP algorithms).

> Version 1.1. Clinical content reviewed in December 2026 (`CLINICAL_REVIEW_SHEET.md`). For education only: see the Disclaimer below.

## Run it
1. Install Godot 4.3 or later (standard build, no .NET needed) from godotengine.org.
2. Open Godot, choose Import, select `project.godot`, then press F5.
3. If anything fails, copy the red text from the Output panel and send it back.
   This prototype was written without being able to run Godot, so expect a small number of first-run errors.

## Edit content (no coding)
- `data/techniques.json`: techniques on the menu, their step files, TRACOE dilator overrides and simulator wording.
- `data/steps_tracoe_twist.json`: the TRACOE step list (same ids as `steps.json`).
- `data/feedback.json`: the feedback questions and privacy notice.
- `data/steps.json`: Blue Rhino steps, rationale, wrong-answer options, safety flags, source notes.
- `data/sim.json`: ring spacing, tolerances, angle window and the patients in use (`patients`: standard anatomy, and a high-riding innominate artery where the right decision is to abandon). The other variants (thyroid isthmus, vein, obese) are parked in `patients_later` and not shown; move one back into `patients` to re-enable it. With more than one patient the game starts with a patient choice screen.
- `data/emergencies.json`: scenarios as nodes. Vitals: `spo2` (%), `hr`, `sbp`/`dbp` (mmHg), `etco2` in **kPa** (0 = no trace), optional `rr` (breaths/min, default 14), optional `obst` (0 to 1: capnogram shape from normal to an obstructive shark fin; used in the bleeding scenarios when clot narrows the tube). The monitor shows a pleth and a capnogram waveform. A scenario with `sign` (`green` or `red`) and `sign_text` shows the NTSP bedhead sign and is listed under tracheostomy and laryngectomy emergencies; `source` is shown under the intro. Each node has text, vitals and choices; each choice has a quality (`good`, `acceptable`, `poor`, `dangerous`), feedback and a next node. A node with `"end"` finishes the scenario.
- Set `review_status` in both files to a reviewed statement once signed off.

## 3D view
The simulator opens in 3D by default (toggle **3D view** in the top bar to return to the 2D schematic). It uses the same rules in `scripts/sim_model.gd`, so scoring is unchanged.
- `assets/trachea.obj` is the larynx, carina and bronchi from the 3D-print model, converted by `tools/convert_trachea.py` (welded, simplified, placed so the cricoid's lower border is at v = 0, depth scaled 22/25 to match `sim.json`). Re-run it if the print model changes.
- The straight trachea between them (v = 0 to 96 mm) is generated from `sim.json` in `scripts/view3d.gd`: C-shaped rings at `ring0` / `pitch` / `ring_thick`, membranous posterior wall, `wall`, `lumen_ap` and `post_wall`. Every ring you see is where the scoring puts it. Rings past ring `n_rings` continue at the same pitch for looks only (scoring treats them all as too low).
- The neck is a sculpted surface (`_neck_disp` in `scripts/view3d.gd`): the neck runs up into a U-shaped jawline (`_jaw_outline`, `_neck_mesh`); above it the lower face (chin, lips) and the lower ears are shown and fade out at about earlobe level (`_face_mesh`, `_ear_mesh`); sternocleidomastoids, clavicles, suprasternal notch, supraclavicular fossae, laryngeal prominence, cricothyroid dip, cricoid and hyoid, at the heights in `sim.json`. Landmarks flatten as skin-to-trachea depth (`Da`) increases, so the obese patient is harder to palpate. Clicks land on this surface.
- Bronchoscope view: wet mucosa texture made from real clinical bronchoscopy frames by `tools/make_mucosa_texture.py` (pass it the extracted `coco_ins_clinical` folder), wrapped round the airway, with soft ring ridges, the scope's own light, distal darkening and a wide-angle lens (`shaders/scope_mask.gdshader`).
- Guidewire: when the wire is passed the cannula pivots on the tracheal entry point to 40 deg caudad (`WIRE_TILT` in `scripts/sim_screen.gd`) so the J-wire heads down towards the carina; a cranially angled puncture stays cranial and is scored as before.
- Dilatation: the Blue Rhino is a rigid curved, tapered horn (`dilator` in `sim.json`, rules in `scripts/sim_model.gd`). You control advance (W / S) and handle angle (A / D) and must lower the handle as you advance so the curve follows the trachea. Dilate once. Scored: stoma size against the target for the tube (black mark), over-dilation, posterior wall contact and pressure, running in the anterior wall, heading towards the larynx. The wire is drawn through the dilator.
- Needle: head-to-feet angle and side angle. Side angle moves the tracheal entry off the midline (rated with the midline tolerances), can reach the side wall, or miss the trachea altogether (paratracheal). The ETT is only impaled if the needle actually crosses it.
- Tubes: the ETT is clear PVC with a radio-opaque line, depth marks, bevel, Murphy eye, inflated cuff and pilot line. The tracheostomy tube (`trach_tube` in `sim.json`) is curved through the stoma to lie along the trachea, with cuff, winged flange, 15 mm connector with swivel collar, and pilot balloon.
- ETT repositioning (step 3) is done by the learner through a video laryngoscope view (a procedural vestibule and glottis built in `_build_glottis` / `_build_vestibule`: epiglottis lifted by the blade, aryepiglottic folds, arytenoids, false and true cords, and continuous subglottis and trachea below; the print's larynx is hidden from this camera; the ETT and its clear cuff; no black guide band or depth marks are drawn, as they mark normal placement and the tube is deliberately withdrawn from it), with the bronchoscope inset. W / S or the slider move the tube; the depth at the teeth is shown. Scored: tip above the cords (lost airway), cuff above the cords (more than 2 mm), tip still at or below the skin mark (impalement risk), or correct. Settings `ett_cuff_top_from_tip`, `ett_teeth_cm_start`, `cords_v` in `sim.json`.
- Sequence (the simulator covers the physical steps only; consent, team brief and other preparation are assumed done and are taught in Learn the technique): 1 palpate landmarks (the pulsation finding is shown in the instruction box; no separate step), 2 mark the site (if a patient has a pulsatile vessel over the track an abandon-and-refer option appears), 3 local anaesthetic with adrenaline (the button goes once used) and skin incision (transverse or vertical 1.5 to 2 cm; a stab or deferred incision is prompted again before dilatation), 4 deflate the ETT cuff (colour-coded cuff box, or C), withdraw the ETT under video laryngoscopy (overhead cutaway inset), reinflate the cuff, 5 needle (W / S depth, A / D head-to-feet angle, Q / E side angle; 'Move the insertion site' withdraws the needle and lets you re-mark the skin, which is re-rated), 6 wire (W / S, aim for 10 cm), 7 dilate once to the mark, 8 tube, 9 confirm (FICM order: endoscopic confirmation, suction, then ventilation, with capnography on the new tube's circuit), 10 sign out (position from the carina in the nursing position, change a poor tube now, secure, bedhead sign, plans; no routine chest X-ray).
- Guidewire: W / S or the slider advance the J-wire through the sheath; aim for about 10 cm in the airway (`guidewire` in `sim.json`). Too short (under 7 cm) cannot be accepted; over 13.5 cm is logged as too far. A cranial puncture sends the wire up towards the cords; a very oblique one meets the posterior wall and forcing it is rated bad.
- Tube insertion is a choice of technique (not interactive); the seated tube is drawn with a realistic curved shape (`trach_tube` in `sim.json`).
- Controls: left-click to palpate or mark, right-drag to rotate, wheel to zoom, middle-drag to pan; Front / Side / Oblique / Below buttons.
- With **Show cutaway** on, the skin turns see-through and the trachea is cut in the midline. The bronchoscope inset is rendered from a camera at the ETT tip.
- `tools/check_game.tscn` checks the whole game automatically after a change: `Godot --headless --path . res://tools/check_game.tscn`. It opens every menu button and plays both techniques to the debrief in the desktop and mobile layouts, then prints `CHECK PASSED` or a list of problems.
- `tools/snapshot.gd` renders test images: `Godot --path . --script res://tools/snapshot.gd -- <out_dir> <patient_id>`.

## Disclaimer

**Version 1.1.** It adds a mobile layout and a second patient. Content will be updated as guidance changes and as feedback is received.

**For education only.** This trainer is for education only. It does not replace local policies, protocols, standard operating procedures or manufacturer instructions. You must follow all local guidance.

**Competence and supervision.** You should not undertake any procedure or task that you are not competent to perform, or that you are not appropriately supervised to do.

**Guidance followed.** The content follows UK guidance (FICM/ICS tracheostomy guidance, Difficult Airway Society (DAS) guidance and the National Tracheostomy Safety Project (NTSP, www.tracheostomy.org.uk) emergency algorithms), international guidance (the Danish Society of Intensive Care Medicine 2015 guideline for percutaneous dilatational tracheostomy, referred to as the Danish Guideline) and the manufacturers' instructions for use. Where sources differ, each is shown separately and labelled, and local protocol decides.

**3D trachea model.** The 3D trachea model (STL file) used to build this trainer was created for a physical 3D-printed PDT trainer. Development of the physical trainer is supported by a Difficult Airway Society (DAS) grant.

**Use, licence and acknowledgement.** Created by Matthew Palethorpe. This trainer may be used for education. It must not be used commercially. Any use, adaptation or future work based on it must acknowledge the original author, Matthew Palethorpe. The code and content are licensed under Creative Commons Attribution-NonCommercial 4.0 (CC BY-NC 4.0). The 3D trachea model is all rights reserved and may not be extracted, copied or 3D printed separately.

**No affiliation.** This trainer is not affiliated with or endorsed by any manufacturer. Device names are used only to identify the equipment being taught.

### References

1. Madsen KR, Guldager H, Rewers M, Weber SO, Købke-Jacobsen K, White J; Danish Society of Anesthesiology and Intensive Care; Danish Society of Intensive Care Medicine. Danish Guidelines 2015 for percutaneous dilatational tracheostomy in the intensive care unit. Dan Med J. 2015;62(3):C5042. PMID: 25748872.
2. Faculty of Intensive Care Medicine and Intensive Care Society. Guidance for Tracheostomy Care. August 2020. https://www.ficm.ac.uk/sites/ficm/files/documents/2021-11/2020-08%20Tracheostomy_care_guidance_Final.pdf
3. Ahmad I, El-Boghdadly K, Iliff H, Dua G, Higgs A, Huntington M, Mir F, Nouraei SAR, O'Sullivan EP, Patel A, Rivett K, McNarry AF. Difficult Airway Society 2025 guidelines for management of unanticipated difficult tracheal intubation in adults. Br J Anaesth. 2026;136(1):283-307. doi:10.1016/j.bja.2025.10.006
4. National Tracheostomy Safety Project (NTSP). Emergency tracheostomy and laryngectomy management algorithms and bedhead signs. https://www.tracheostomy.org.uk
5. Atos Medical / TRACOE medical GmbH. TRACOE experc Set twist (REF 520): instructions for use. Atos Medical document 801584, version 1.0; 2021.
6. Atos Medical. How to use the TRACOE experc Dilation Set: step-by-step guide.
7. Cook Medical. Ciaglia Blue Rhino G2 Advanced Percutaneous Tracheostomy Introducer Set: instructions for use.

## Licence

Copyright (c) 2026 Matthew Palethorpe. Code and content: CC BY-NC 4.0 (education and other non-commercial use, with acknowledgement of the original author). 3D trachea model: all rights reserved. Third-party material keeps its own licence. See `LICENSE`.

## Credits
- Mucosa texture derived from the UAAL Dataset (Upper Airway Anatomical Landmark Dataset for Automated Bronchoscopy and Intubation), Hao R, Zhang Y, Tang Z, et al., figshare https://doi.org/10.6084/m9.figshare.26342779 (Version 4, posted 2025-09-30), licensed CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/; licence checked on the figshare page 20 Dec 2026). Paper: Hao R, et al. Sci Data 2025;12:1907, doi:10.1038/s41597-025-06169-0. Changes: frames cropped, flattened, tiled and converted to albedo and normal maps. Source frames from the clinical set: `train2017/n_AI065_0187.PNG` and `val2017/n_AI031_0057.PNG`, cropped, flattened and tiled. Ring and posterior-wall appearance tuned against the view through the glottis in `val2017/n_AI031_0057.PNG`. The clinical set has no trachea labels (cords, glottis, epiglottis and nose only), so no frame is from inside the trachea itself.
- Trachea, larynx and bronchi geometry from the PDT trainer 3D-print model.

## Design choices
- No timer and no speed points; time pressure can encourage unsafe behaviour.
- The simulator log is hidden until the debrief. During the procedure the side panel shows only the instruction, the controls and a status line, which explains anything that stops you moving on.
- Safety-critical errors are reported separately in the debrief.
- Where the IFU and Danish guideline differ (incision length, ring level), the step shows a "Sources differ" note and local protocol decides.

## How the simulator works
2D schematic, not 3D. An anterior neck view for palpation and site marking, and a cutaway side view with a bronchoscope inset. The needle path is traced through the geometry in `scripts/sim_model.gd`: where it crosses the tracheal wall (between rings or through cartilage), whether it hits the ETT, thyroid isthmus, vein, posterior wall or oesophagus. The skin mark and the tracheal entry level differ because the needle is angled, and more so in the obese patient. Untick 'Show cutaway' for a harder test.

## Not yet built
Equipment selection, patient accept/reject cases, links to the physical trainer, AR overlay for the physical trainer.
