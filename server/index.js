// Server di Aethra: vedi wrangler.jsonc.
// I file in pubblico/ (gli script del pod) li serve Cloudflare prima di arrivare qui.
export default {
  async fetch(req, env) {
    const u = new URL(req.url);
    if (u.pathname === "/" || u.pathname === "") {
      return new Response("Aethra · server", { headers: { "content-type": "text/plain; charset=utf-8" } });
    }
    // Tutto il resto va al Worker del gioco, che oggi custodisce ancora i dati di Aethra.
    // Si passa anche l'IP e il paese di chi chiama, che il service binding non porta da solo.
    const h = new Headers(req.headers);
    h.set("x-aehtra-via", "aehtra");
    if (req.cf && req.cf.country) h.set("x-aehtra-paese", String(req.cf.country));
    return env.GIOCO.fetch(new Request(req.url, { method: req.method, headers: h, body: req.body, redirect: "manual" }));
  },
};
