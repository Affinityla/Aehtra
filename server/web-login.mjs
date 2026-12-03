const HOST = "https://aehtra.giveme1m.it";
const COOKIE = "__Host-aethra_session";
const MAX_AGE = 8 * 60 * 60;
const TOKEN = /^(?:[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}){2}$/i;
const CLIENT = "35793393749-gqsv32q9mogrqhm95k3dq4bevmd6tei2.apps.googleusercontent.com";
const secure = {
  "cache-control": "no-store",
  "x-content-type-options": "nosniff",
  "referrer-policy": "no-referrer",
  "x-frame-options": "DENY",
  "cross-origin-opener-policy": "same-origin-allow-popups",
  "content-security-policy": "default-src 'none'; script-src 'self' https://accounts.google.com/gsi/client; style-src 'self' https://accounts.google.com/gsi/style; frame-src https://accounts.google.com/gsi/; connect-src 'self' https://accounts.google.com/gsi/; form-action 'none'; base-uri 'none'; frame-ancestors 'none'; object-src 'none'",
};
const json = (body, status = 200, headers = {}) => Response.json(body, { status, headers: { ...secure, ...headers } });
const err = (msg, status) => json({ errore: msg }, status);
const cookie = (v, age) => COOKIE + "=" + v + "; Path=/; Secure; HttpOnly; SameSite=Strict; Max-Age=" + age;
function session(req) {
  const part = (req.headers.get("cookie") || "").split(/;\s*/).filter(x => x.startsWith(COOKIE + "="));
  const v = part.length === 1 ? part[0].slice(COOKIE.length + 1) : "";
  return TOKEN.test(v) ? v : "";
}
async function body(req, limit) {
  if (!req.headers.get("content-type")?.toLowerCase().startsWith("application/json") || !req.body) throw Error();
  const stream = req.body.getReader(), chunks = [], decoder = new TextDecoder("utf-8", { fatal: true });
  let n = 0;
  try {
    for (;;) {
      const { done, value } = await stream.read();
      if (done) break;
      n += value.length;
      if (n > limit) { await stream.cancel(); throw Error(); }
      chunks.push(decoder.decode(value, { stream: true }));
    }
    return JSON.parse(chunks.join("") + decoder.decode());
  } finally { stream.releaseLock(); }
}
const call = (env, path, data, headers = {}) => env.GIOCO.fetch(new Request(HOST + path, { method: "POST",
  headers: { "content-type": "application/json", "x-aehtra-via": "aehtra", ...headers }, body: JSON.stringify(data) }));
export async function aethraWeb(req, env) {
  const { pathname, origin } = new URL(req.url);
  if (!(pathname === "/login" || pathname === "/aethra-web/chat.shell.txt" || pathname.startsWith("/web/"))) return null;
  if (origin !== HOST) return err("Indirizzo non disponibile.", 404);
  if (pathname === "/aethra-web/chat.shell.txt") return Response.redirect(HOST + "/login", 302);
  if (pathname === "/login") {
    if (req.method !== "GET") return err("Metodo non consentito.", 405);
    const res = await env.ASSETS.fetch(new Request(HOST + "/aethra-web/chat.shell.txt"));
    if (!res.ok) return err("Pagina non disponibile.", 503);
    return new Response(res.body, { headers: { ...secure, "content-type": "text/html; charset=utf-8" } });
  }
  if (pathname === "/web/config" && req.method === "GET") return json({ clientId: env.GOOGLE_WEB_CLIENT_ID_AEHTRA || CLIENT, sessione: !!session(req) });
  if (req.method !== "POST") return err("Metodo non consentito.", 405);
  if (req.headers.get("origin") !== HOST) return err("Origine non consentita.", 403);
  try {
    if (pathname === "/web/accedi") {
      const b = await body(req, 12288).catch(() => null);
      if (!b || typeof b.credential !== "string" || !/^[\w-]+\.[\w-]+\.[\w-]+$/.test(b.credential)) return err("Credenziale Google non valida.", 400);
      const old = session(req);
      if (old) return err("Esci dalla sessione prima di cambiare account.", 409);
      const r = await call(env, "/api/aehtra/account-google-web", { idToken: b.credential });
      const d = await r.json().catch(() => null);
      if (!r.ok || !d?.ok || !TOKEN.test(d.sessione) || d.chiaveAdmin) {
        return err(r.status === 401 ? "Accesso Google non valido." : "Accesso web non disponibile.", r.status === 401 ? 401 : 503);
      }
      return json({ ok: true }, 200, { "set-cookie": cookie(d.sessione, MAX_AGE) });
    }
    const token = session(req);
    if (pathname === "/web/esci") {
      if (token) {
        const r = await call(env, "/api/aehtra/account-esci", { sessione: token });
        if (!r.ok) return err("Non riesco a chiudere la sessione. Riprova.", 503);
      }
      return json({ ok: true }, 200, { "set-cookie": cookie("", 0) });
    }
    if (pathname === "/web/chat") {
      if (!token) return err("Accedi per continuare.", 401);
      const b = await body(req, 34000).catch(() => null);
      const m = b?.messages;
      if (!Array.isArray(m) || !m.length || m.length > 11 || m.length % 2 !== 1 ||
          !m.every((x, i) => x?.role === (i % 2 ? "assistant" : "user") && typeof x.content === "string" && x.content.trim() && x.content.length <= 2500)) return err("Conversazione non valida.", 400);
      const r = await call(env, "/api/aehtra/chat", {
        messages: m.map(({role, content}) => ({role, content})), max_tokens: 448, temperature: 0.3, stream: false
      }, { "x-aehtra-sessione": token, "x-aehtra-no-avvio": "1", "x-aehtra-sessione-richiesta": "1", "x-aehtra-ricerca": "0" });
      const d = await r.json().catch(() => null);
      if (!r.ok) return err(typeof d?.errore === "string" ? d.errore.slice(0, 280) : "Aethra non risponde.", r.status);
      const out = d?.choices?.[0]?.message?.content;
      return typeof out === "string" && out.trim() ? json({ risposta: out.slice(0, 2500) }) : err("Aethra non ha restituito una risposta.", 502);
    }
    return err("Non disponibile.", 404);
  } catch { return err("Servizio non disponibile. Riprova tra poco.", 503); }
}
