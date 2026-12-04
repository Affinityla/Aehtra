// Il dominio precedente serve ancora i client installati e lo stesso archivio.
const origine = 'aehtra.giveme1m.it';
const intestazioni = ['admin', 'sessione', 'utente', 'dispositivo', 'ricerca', 'nome'];

export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    if (url.pathname === '/api/surrexi/chat-qwen4') {
      const errore = (errore, status) => Response.json({ errore }, { status, headers: { 'cache-control': 'no-store' } });
      if (request.method !== 'POST') return errore('Metodo non consentito.', 405);
      const admin = request.headers.get('x-surrexi-admin') || '';
      if (!admin || admin.length > 300) return errore('Accedi come amministratore per provare Surrexi 2.0.', 403);
      if (!env?.VERIFICA || !env?.SURREXI2_TOKEN) return errore('Surrexi 2.0 non è attiva.', 503);
      try {
        if (!(await env.VERIFICA.chiave(admin))?.admin) {
          return errore('Surrexi 2.0 è in prova per l’amministratore.', 403);
        }
        const res = await fetch('https://z6uq79ihzgxmff-8888.proxy.runpod.net/v1/surrexi2/completions', {
          method: 'POST',
          redirect: 'error',
          body: request.body,
          headers: { 'content-type': 'application/json', 'x-surrexi2-token': env.SURREXI2_TOKEN },
          signal: AbortSignal.timeout(60000),
        });
        if (res.ok && res.headers.get('x-surrexi-personalita') !== 'surrexi2') {
          return errore('Il pod non ha confermato il modello Qwen4.', 503);
        }
        if (!res.ok && res.status >= 500) return errore('Qwen4 non è ancora pronto sul pod.', 503);
        const headers = new Headers({ 'cache-control': 'no-store', 'content-type': res.headers.get('content-type') || 'application/json' });
        if (res.ok) headers.set('x-surrexi-personalita', 'surrexi2');
        return new Response(res.body, { status: res.status, headers });
      } catch {
        return errore('Qwen4 non è raggiungibile in questo momento.', 503);
      }
    }
    if (url.pathname === '/') {
      return new Response('Surrexi · server', {headers: {'content-type': 'text/plain; charset=utf-8'}});
    }
    url.protocol = 'https:';
    url.host = origine;
    url.pathname = url.pathname.replace(/^\/api\/surrexi(?=\/|$)/, '/api/aehtra');
    const headers = new Headers(request.headers);
    headers.delete('host');
    for (const nome of intestazioni) {
      const nuovo = 'x-surrexi-' + nome;
      if (headers.has(nuovo)) {
        headers.set('x-aehtra-' + nome, headers.get(nuovo));
        headers.delete(nuovo);
      }
    }
    return fetch(new Request(url, {
      method: request.method, headers, body: request.body, duplex: 'half', redirect: 'manual',
    }));
  },
};
