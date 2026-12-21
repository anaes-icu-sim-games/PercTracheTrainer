// PDT Trainer anonymous feedback API for Cloudflare Workers + D1.
// Same record format as server/feedback_api.py, so the game only needs server_url changed.
//
// Settings (Worker > Settings > Variables and Secrets):
//   ALLOWED_ORIGIN  plain text, e.g. https://yourname.github.io   (the site that hosts the game; no path)
//   EXPORT_TOKEN    secret, a long random password for downloading CSVs
// Binding (Worker > Settings > Bindings): D1 database bound as DB
//
// Privacy: this code never reads or stores the client's IP address.

const MAX_BODY = 16 * 1024;
const KINDS = new Set(["pre", "post", "activity"]);
const CODE_RE = /^[A-Z0-9]{4}-[A-Z0-9]{4}$/;
const ID_RE = /^[A-Za-z0-9-]{8,64}$/;
const PER_CODE_LIMIT = 120;          // records per anonymous code per 10 minutes
const WINDOW_MS = 10 * 60 * 1000;

function cors(env) {
  const h = { "Vary": "Origin" };
  if (env.ALLOWED_ORIGIN) {
    h["Access-Control-Allow-Origin"] = env.ALLOWED_ORIGIN;
    h["Access-Control-Allow-Methods"] = "POST, OPTIONS";
    h["Access-Control-Allow-Headers"] = "Content-Type";
    h["Access-Control-Max-Age"] = "86400";
  }
  return h;
}

function json(env, status, obj) {
  return new Response(JSON.stringify(obj), {
    status,
    headers: { "Content-Type": "application/json", "Cache-Control": "no-store", ...cors(env) },
  });
}

function short(v, n) {
  return v === undefined || v === null ? null : String(v).slice(0, n);
}

function validate(rec) {
  if (!rec || typeof rec !== "object" || Array.isArray(rec)) return [null, "body must be a JSON object"];
  if (!KINDS.has(rec.kind)) return [null, "unknown kind"];
  if (typeof rec.session_code !== "string" || !CODE_RE.test(rec.session_code)) return [null, "bad session_code"];
  if (typeof rec.record_id !== "string" || !ID_RE.test(rec.record_id)) return [null, "bad record_id"];
  if (!rec.payload || typeof rec.payload !== "object" || Array.isArray(rec.payload)) return [null, "payload must be an object"];
  return [{
    record_id: rec.record_id,
    kind: rec.kind,
    session_code: rec.session_code,
    game_version: short(rec.game_version, 32),
    platform: short(rec.platform, 32),
    client_time: short(rec.client_time, 32),
    payload: JSON.stringify(rec.payload).slice(0, MAX_BODY),
  }, null];
}

async function submit(request, env) {
  const origin = request.headers.get("Origin");
  if (env.ALLOWED_ORIGIN && origin && origin !== env.ALLOWED_ORIGIN) {
    return json(env, 403, { error: "origin not allowed" });
  }
  const len = parseInt(request.headers.get("Content-Length") || "0", 10);
  if (len > MAX_BODY) return json(env, 413, { error: "body size" });
  const text = await request.text();
  if (!text || text.length > MAX_BODY) return json(env, text ? 413 : 400, { error: "body size" });
  let rec;
  try { rec = JSON.parse(text); } catch { return json(env, 400, { error: "invalid JSON" }); }
  const [clean, err] = validate(rec);
  if (err) return json(env, 400, { error: err });

  const since = new Date(Date.now() - WINDOW_MS).toISOString();
  const recent = await env.DB.prepare(
    "SELECT COUNT(*) AS n FROM records WHERE session_code = ? AND received_at > ?"
  ).bind(clean.session_code, since).first();
  if (recent && recent.n >= PER_CODE_LIMIT) return json(env, 429, { error: "too many submissions, try later" });

  // INSERT OR IGNORE makes the game's retries harmless.
  await env.DB.prepare(
    "INSERT OR IGNORE INTO records (record_id, received_at, kind, session_code, game_version, platform, client_time, payload)" +
    " VALUES (?, ?, ?, ?, ?, ?, ?, ?)"
  ).bind(clean.record_id, new Date().toISOString(), clean.kind, clean.session_code,
         clean.game_version, clean.platform, clean.client_time, clean.payload).run();
  return json(env, 201, { ok: true });
}

function csvCell(v) {
  if (v === null || v === undefined) return "";
  const s = typeof v === "object" ? JSON.stringify(v) : String(v);
  return /[",\n\r]/.test(s) ? '"' + s.replace(/"/g, '""') + '"' : s;
}

async function exportCsv(url, env) {
  const token = url.searchParams.get("token") || "";
  if (!env.EXPORT_TOKEN || token.length < 16 || token !== env.EXPORT_TOKEN) {
    return new Response("Not found", { status: 404 });
  }
  const kind = (url.pathname.match(/\/export\/(pre|post|activity)\.csv$/) || [])[1];
  if (!kind) return new Response("Use /api/export/pre.csv, /api/export/post.csv or /api/export/activity.csv", { status: 404 });
  const { results } = await env.DB.prepare(
    "SELECT record_id, received_at, session_code, game_version, platform, client_time, payload FROM records WHERE kind = ? ORDER BY received_at"
  ).bind(kind).all();
  const rows = [];
  const cols = [];
  for (const r of results) {
    const flat = { record_id: r.record_id, received_at: r.received_at, session_code: r.session_code,
                   game_version: r.game_version, platform: r.platform, client_time: r.client_time };
    const p = JSON.parse(r.payload);
    for (const [k, v] of Object.entries(p)) {
      if (v && typeof v === "object" && !Array.isArray(v)) {
        for (const [k2, v2] of Object.entries(v)) flat[`${k}_${k2}`] = v2;
      } else {
        flat[k] = v;
      }
    }
    for (const k of Object.keys(flat)) if (!cols.includes(k)) cols.push(k);
    rows.push(flat);
  }
  if (cols.length === 0) cols.push("record_id");
  const lines = [cols.join(",")].concat(rows.map(r => cols.map(c => csvCell(r[c])).join(",")));
  return new Response(lines.join("\r\n") + "\r\n", {
    headers: { "Content-Type": "text/csv; charset=utf-8", "Content-Disposition": `attachment; filename="${kind}.csv"`, "Cache-Control": "no-store" },
  });
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const path = url.pathname.replace(/\/+$/, "");
    if (request.method === "OPTIONS") return new Response(null, { status: 204, headers: cors(env) });
    if (request.method === "POST" && path.endsWith("/api/submit")) return submit(request, env);
    if (request.method === "GET" && path.endsWith("/health")) return json(env, 200, { ok: true });
    if (request.method === "GET" && path.includes("/api/export/")) return exportCsv(url, env);
    return json(env, 404, { error: "not found" });
  },
};
