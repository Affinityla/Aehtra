// Server di Aethra: vedi wrangler.jsonc.
// I file in pubblico/ (gli script del pod) li serve Cloudflare prima di arrivare qui.
import { WorkerEntrypoint } from "cloudflare:workers";

// Chiamate a RunPod (1/12/2026): la chiave RUNPOD_API_KEY sta SOLO qui. Il Worker del gioco
// non la conosce: quando deve accendere, spegnere o elencare i pod chiama questo punto
// d'ingresso tramite il suo service binding. Un punto d'ingresso con nome non è raggiungibile
// da Internet, solo da altri Worker dello stesso account che lo collegano.
export class RunPod extends WorkerEntrypoint {
  async richiesta(url, opz = {}) {
    const chiave = String(this.env.RUNPOD_API_KEY || "");
    if (!chiave) return { status: 500, tipo: "application/json", corpo: JSON.stringify({ title: "Chiave RunPod mancante nel server di Aethra" }) };
    const u = new URL(String(url));
    if (u.protocol !== "https:" || u.hostname !== "api.runpod.io") {
      return { status: 400, tipo: "application/json", corpo: JSON.stringify({ title: "Solo api.runpod.io" }) };
    }
    if (u.searchParams.has("api_key")) u.searchParams.set("api_key", chiave);
    const h = new Headers();
    for (const [k, v] of Object.entries(opz.headers || {})) if (k.toLowerCase() !== "authorization") h.set(k, String(v));
    h.set("authorization", "Bearer " + chiave);
    try {
      const r = await fetch(u.toString(), {
        method: opz.method || "GET", headers: h, body: opz.body == null ? undefined : String(opz.body),
        signal: AbortSignal.timeout(20000),
      });
      return { status: r.status, tipo: r.headers.get("content-type") || "application/json", corpo: await r.text() };
    } catch (e) {
      return { status: 502, tipo: "application/json", corpo: JSON.stringify({ title: "RunPod non raggiungibile", detail: String((e && e.message) || e) }) };
    }
  }
}

export default {
  async fetch(req, env) {
    const u = new URL(req.url);
    if (u.pathname === "/" || u.pathname === "") {
      return new Response("Aethra · server", { headers: { "content-type": "text/plain; charset=utf-8" } });
    }
    // Tutto il resto va al Worker del gioco, che oggi custodisce ancora i dati di Aethra.
    // Si passa anche il paese di chi chiama, che il service binding non porta da solo.
    const h = new Headers(req.headers);
    h.set("x-aehtra-via", "aehtra");
    if (req.cf && req.cf.country) h.set("x-aehtra-paese", String(req.cf.country));
    return env.GIOCO.fetch(new Request(req.url, { method: req.method, headers: h, body: req.body, redirect: "manual" }));
  },
};
