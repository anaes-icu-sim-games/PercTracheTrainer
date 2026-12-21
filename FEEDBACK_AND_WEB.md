# PDT Trainer v0.4: Web build and anonymous feedback

Built and tested with **Godot 4.7** (the version your project.godot declares).

## What's in this package

| Folder | What it is |
|---|---|
| `pdt_trainer/` | The Godot project. Open `project.godot` in Godot 4.7. |
| `server/feedback_api.py` | The feedback API. Python 3 standard library only, so it needs no installs or internet. |
| `cloudflare/` | A free online feedback receiver for use with GitHub Pages. See `cloudflare/CLOUDFLARE_SETUP.md`. |
| `pdt_trainer_web_v0.4.zip` (separate download) | A ready-made Web export. Put these files on any web server or GitHub Pages. |

## How feedback works

- **Anonymous code.** On first launch the game makes a random code, such as `M8RP-B8D6`. That code is the only identifier. There is no name, login or email, and neither the game nor the API stores IP addresses.
- **Before you start.** On first launch the learner is asked their experience of PDT, their role (optional, "Prefer not to say" is the default) and their confidence from 1 to 10. They can skip this.
- **Activity log.** Each finished simulator run, sequence practice or emergency drill is logged automatically. The log records the patient or scenario, the counts of good, review and serious events, landmark misses, ultrasound use, skin interspace, entry level, needle angle and attempts, and which steps were wrong.
- **Feedback.** The "Give feedback on the trainer (anonymous)" button on the menu asks for confidence again (1 to 10), six agree or disagree items with a "Not applicable" option, and three optional free-text boxes. Free text is capped at 600 characters.
- **Linking before and after.** The pre, activity and post records share the same code, so you can compare confidence before and after for each learner without knowing who they are.
- **Reloads and shared PCs.** In a browser the code is kept in that browser's storage for the site, so it survives a reload. On a shared PC, "Different person? Start fresh" on the menu makes a new code.
- **Nothing gets lost.** Every record is written to a local file first, then sent to the API. If the API can't be reached, the game retries next time it starts. Duplicate retries are ignored by the API.

### What it can't do (by design)

- **Duplicate submissions.** It can't stop one person submitting feedback twice, or using two devices.
- **Browser data.** If someone clears their browser data, they get a new code, so their before and after records won't link.
- **Free text.** People can still type something identifying despite the notice, so check free text before you share it.
- **Role in a small department.** Role plus experience could narrow down who someone is in a small department. If that worries you, delete the role question from `data/feedback.json`.

## Editing the questions (no coding)

All wording is in `pdt_trainer/data/feedback.json`: the privacy notice, the experience and role options, the confidence wording, the agree or disagree items and the free-text prompts. Keep each `id` the same once you've started collecting, or the exported columns will change.

**These items are my draft, not a validated instrument.** For publication, add a validated scale (for example the System Usability Scale) as a separate form, as discussed earlier.

## Where feedback is sent (works with either hosting choice)

The game sends each record as JSON to `submit_path` (default `/pdt/api/submit`).

- **Game and API on the same site** (the Mac, or one online server running both): leave `server_url` empty. The game sends to the same address it was loaded from.
- **Game on a static host, API elsewhere** (for example GitHub Pages plus a small server): set `server_url` in `data/feedback.json` to the API's address, and start the API with `--cors-origin https://<your-game-site>`.
- **Desktop build with no server:** leave `server_url` empty. Records stay in `feedback_local.jsonl` in the Godot user folder. On a Mac that is ~/Library/Application Support/Godot/app_userdata/PDT Trainer/ (the thank-you screen no longer shows it).

**GitHub Pages only serves files, so it can't receive feedback itself.** Use the Cloudflare Worker in `cloudflare/` (free, EU storage). Then put its address in `feedback_config.json` in the Web build folder: `{"server_url": "https://..."}`. That file is read when the game loads, so no re-export is needed. It overrides `server_url` in `data/feedback.json`.

## Running the API

```bash
python3 server/feedback_api.py serve --db /var/lib/pdt-feedback/feedback.db --port 8081
```

- It listens on `127.0.0.1` only. Put the web server in front of it and forward `/pdt/api/` to it, passing the `X-Real-IP` header so the rate limit applies per device and not to everyone at once.
- **Limits:** 16 KB per record, three record types, a strict code format, and 120 records per device per 10 minutes. The game's queue retries anything over the limit later.
- **Export to spreadsheets:**

```bash
python3 server/feedback_api.py export --db /var/lib/pdt-feedback/feedback.db --out-dir ./export
```

This writes `pre.csv`, `activity.csv` and `post.csv`, one column per question, with the anonymous code in each row so you can join them.

I'll add the nginx config, a systemd service and the security points once you've chosen between the Mac and online hosting.

## Exporting the Web build yourself

1. In Godot 4.7, open Editor > Manage Export Templates and install the templates. They need internet, so do this on another machine if necessary.
2. Open Project > Export. A **Web** preset is already set up: single-threaded, so it needs no special server headers. It also includes `data/*.json`.
3. Choose Export Project and pick a folder. Upload or copy every file in that folder.
4. **Server MIME types:** the server must send `.wasm` files as `application/wasm`. GitHub Pages and current nginx versions already do this.
5. **File sizes:** `index.wasm` is about 40 MB, or about 10 MB compressed. It loads once per device and is cached after that.

## What I tested

- **Desktop playthrough:** I ran the project in Godot 4.7, headless. A scripted playthrough answered the pre questions, completed sequence practice and an emergency drill, and sent feedback. All four record types were written correctly. No script errors.
- **Browser:** I exported the Web build, loaded it in Chrome and clicked through the pre questions. The record reached the API and was stored. On reload, the same code came back and the game went straight to the menu. There were no console errors, and the Quit button is hidden on the web.
- **API:** I tested duplicate suppression, the size limit, rejection of malformed codes, the rate limit and the CSV export.
- **Simulator logging:** I tested the simulator's activity record by jumping straight to the debrief, and it was written correctly.
- **Not tested:** I didn't click through every simulator stage in the browser, and I didn't test on phones or tablets.
