// Il dominio precedente serve ancora i client installati e lo stesso archivio.
const origine = 'aehtra.giveme1m.it';
const intestazioni = ['admin', 'sessione', 'utente', 'dispositivo', 'ricerca', 'nome'];

export default {
  async fetch(request, env) {
    const url = new URL(request.url);


    if (url.pathname === '/api/surrexi/chat-qwen4') {
      const errore = (errore,status) => Response.json({errore},{status,headers:{'cache-control':'no-store'}});
      if(request.method!=='POST')return errore('Metodo non consentito.',405);
      const admin=request.headers.get('x-surrexi-admin')||'';
      if(!admin||admin.length>300)return errore('Accedi come amministratore per provare Surrexi 2.0.',403);
      try{
        if(!(await env.VERIFICA.chiave(admin))?.admin)return errore('Surrexi 2.0 è in prova per l’amministratore.',403);
      }catch(e){return errore('Impossibile verificare l’accesso admin a Surrexi 2.0.',503);}
      try{
        const reader=request.body?.getReader();
        const decoder=new TextDecoder();
        let n=0,s='';
        if(!reader)return errore('Manca il messaggio.',400);
        while(true){
          const {done,value}=await reader.read();
          if(done)break;
          n+=value.byteLength;
          if(n>384*1024){await reader.cancel();return errore('Messaggio o foto troppo grande.',413);}
          s+=decoder.decode(value,{stream:true});
        }
        s+=decoder.decode();
        const res=await fetch('https://z6uq79ihzgxmff-8888.proxy.runpod.net/v1/surrexi2/completions',{
          method:'POST',redirect:'manual',body:s,
          headers:{'content-type':'application/json','x-surrexi2-token':env.SURREXI2_TOKEN},
          signal:AbortSignal.timeout(60000),
        });
        if(res.ok&&res.headers.get('x-surrexi-personalita')!=='surrexi2')return errore('Il pod non ha confermato il modello Qwen4.',503);
        if(!res.ok&&(res.status>=500||res.status<400||res.status===403))return errore('Qwen4 non è ancora raggiungibile sul pod.',503);
        const headers=new Headers({'cache-control':'no-store','content-type':res.headers.get('content-type')||'application/json'});
        if(res.ok)headers.set('x-surrexi-personalita','surrexi2');
        return new Response(res.body,{status:res.status,headers});
      }catch(e){return errore('Connessione tra il server e il pod Qwen4 non riuscita.',503);}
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
