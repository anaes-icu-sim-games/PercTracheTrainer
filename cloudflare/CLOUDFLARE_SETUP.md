# Collecting feedback with GitHub Pages: Cloudflare Worker + D1 (free)

The game stays on GitHub Pages. A small Cloudflare Worker receives each feedback record and stores it in a D1 database kept in the EU. Everything is done in the Cloudflare website, with no command line. It takes about 20 minutes.

## Why this option

| Option | Free limits | Data location | Pauses? | Fit |
|---|---|---|---|---|
| **Cloudflare Worker + D1** (recommended) | 100,000 writes a day, 5 GB | EU, if you choose it when creating the database | No | Same record format as the Mac API. The game needs only its server address changed. |
| Supabase (free) | 500 MB | London is available | **Yes**, after 7 days with little activity. Each time, you resume it by hand. | Good, but a department tool used in bursts would keep pausing. While it's paused, submissions fail and wait on each device. |
| Google Apps Script + Google Sheet | Generous | Google, mostly US | No | The easiest export, but it needs game changes for Google's cross-site rules, and a trust may not accept Google for this. |
| Form services (Formspree and similar) | About 50 submissions a month | Varies | No | Too low once the activity log is counted. |

## Privacy, in plain terms

- **The Worker code never reads or stores IP addresses.** Each record holds only the random code, the answers and the game version.
- **Cloudflare can see IP addresses while relaying a request.** GitHub Pages can too, when serving the game. Any online host can. Neither keeps them in your data.
- **Turn off Workers Logs** (step 3.6) so request details aren't kept in Cloudflare's log viewer.
- **Name it in your privacy notice:** for your trust's information governance, Cloudflare is the processor, and data is stored in the EU.

## 1. Create the database

1. Sign up at dash.cloudflare.com (the free plan, no card needed).
2. Go to **Storage & databases > D1 SQL database > Create database**. Name it `pdt-feedback`.
3. **Set the data location or jurisdiction to EU.** You can't change it later.
4. Open the database, then its **Console** tab. Paste the contents of `schema.sql` and run it.

## 2. Create the Worker

1. Go to **Workers & Pages > Create > Worker**, start from "Hello World", name it `pdt-feedback`, and deploy.
2. Choose **Edit code**, delete the sample, paste all of `worker.js`, and press **Deploy**.
3. Note the address, which looks like `https://pdt-feedback.<your-subdomain>.workers.dev`.

## 3. Connect and configure the Worker

In the Worker, open **Settings**:

1. **Bindings > Add > D1 database.** Set the variable name to exactly `DB`, and choose `pdt-feedback`.
2. **Variables and Secrets > Add, type Text:** set `ALLOWED_ORIGIN` to your Pages address with no path, for example `https://yourname.github.io`.
3. **Variables and Secrets > Add, type Secret:** set `EXPORT_TOKEN` to a long random password of 20 or more characters. Keep it somewhere safe.
4. Save, then deploy again if prompted.
5. **Check it works:** visit `https://pdt-feedback.<your-subdomain>.workers.dev/health`. It should show `{"ok":true}`.
6. Under **Settings > Observability**, turn **Workers Logs** off.

## 4. Point the game at it (no re-export needed)

The Web build includes `feedback_config.json`. In your GitHub repository, edit that file to read:

```json
{"server_url": "https://pdt-feedback.<your-subdomain>.workers.dev"}
```

Commit it. Within a minute or two, new visitors will send feedback to the Worker.

**Check it works:** open the game, answer the "Before you start" questions, then download the CSV (step 5). Your answers should be in it.

## 5. Download the results

Open these in your browser, replacing `TOKEN` with your `EXPORT_TOKEN`:

- `https://pdt-feedback.<your-subdomain>.workers.dev/api/export/pre.csv?token=TOKEN`
- `https://pdt-feedback.<your-subdomain>.workers.dev/api/export/post.csv?token=TOKEN`
- `https://pdt-feedback.<your-subdomain>.workers.dev/api/export/activity.csv?token=TOKEN`

Each file has one column per question. Join the files on `session_code` to compare before and after.

**Keep these links private:** anyone holding one can download the results. If one leaks, change `EXPORT_TOKEN`.

## Protections built in

- **Origin check:** the Worker accepts submissions only from your Pages site (`ALLOWED_ORIGIN`).
- **Size limit:** 16 KB per record.
- **Strict validation:** only well-formed codes and records are accepted.
- **Duplicates:** the game's retries are ignored rather than stored twice.
- **Rate limit:** 120 records per anonymous code every 10 minutes.
- **Not prevented:** someone deliberately posting fake feedback with made-up codes. The origin check stops casual misuse, but a determined person could get around it. For a teaching evaluation, that's an acceptable risk. Look out for odd bursts in the data.

## What I tested

- **Local Worker:** I ran the Worker locally with Cloudflare's own tool (wrangler, with a local D1). I tested submit, duplicate suppression, the origin check, the validation errors, the CORS preflight and the CSV export, including commas and quotes in free text.
- **Browser:** I loaded the Web build in Chrome from a different site, pointed it at the Worker through `feedback_config.json`, and the "Before you start" answers arrived in the database. The same build also works without the file.
- **Not tested:** the real Cloudflare account and dashboard steps, because I can't sign in for you. If a menu name has changed, look for the nearest match.
