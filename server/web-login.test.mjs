import test from "node:test";
import assert from "node:assert/strict";
import { aethraWeb } from "./web-login.mjs";
const host="https://aehtra.giveme1m.it", token="12345678-1234-1234-1234-123456789abc".repeat(2);
const name="__Host-aethra_session";
const req=(path,body,{origin=host,cookie="",other={}}={})=>new Request(host+path,body===undefined?{headers:{cookie}}:{method:"POST",headers:{origin,cookie,"content-type":"application/json",...other},body:JSON.stringify(body)});
const env={GIOCO:{fetch:async()=>{throw Error("unexpected upstream call")}}};
test("La pagina apre l'accesso, non pubblica i token e impedisce gli iframe",async()=>{
 const r=await aethraWeb(req("/login"),{...env,ASSETS:{fetch:async()=>new Response("<title>Aethra</title>")}});
 assert.equal(r.status,200);assert.match(r.headers.get("content-security-policy"),/frame-ancestors 'none'/);
 assert.equal((await aethraWeb(req("/pod/avvio.sh"),env)),null);
 assert.equal((await aethraWeb(req("/aethra-web/chat.shell.txt"),env)).headers.get("location"),host+"/login");
});
test("Origine estranea bloccata prima del backend",async()=>{
 assert.equal((await aethraWeb(req("/web/accedi",{nome:"Account Test",password:"finta123"},{origin:"https://estraneo.example"}),env)).status,403);
});
test("Accesso a un account Aethra esistente, cookie non leggibile da JS",async()=>{
 const r=await aethraWeb(req("/web/accedi",{nome:"Account Test",password:"finta123"}),{GIOCO:{fetch:async q=>{
  assert.equal(new URL(q.url).pathname,"/api/aehtra/account");
  assert.deepEqual(await q.json(),{azione:"accedi",nome:"Account Test",password:"finta123"});
  return Response.json({ok:true,sessione:token,nome:"Demo"});
 }}});
 assert.deepEqual(await r.json(),{ok:true});
 assert.match(r.headers.get("set-cookie"),/Secure; HttpOnly; SameSite=Strict; Max-Age=28800/);
});
test("Errore di upstream o credenziale admin inattesa non crea una sessione",async()=>{
 const r=await aethraWeb(req("/web/accedi",{nome:"Account Test",password:"finta123"}),{GIOCO:{fetch:async()=>Response.json({ok:true,sessione:token,chiaveAdmin:"non deve uscire"})}});
 assert.equal(r.status,503);assert.equal(r.headers.get("set-cookie"),null);
 assert.doesNotMatch(await r.text(),/non deve uscire/);
});
test("Chat richiede accesso, blocca ruoli di sistema e rifiuta input troppo grandi",async()=>{
 const data={messages:[{role:"user",content:"Ciao"}]};
 assert.equal((await aethraWeb(req("/web/chat",data),env)).status,401);
 const opts={cookie:name+"="+token};
 assert.equal((await aethraWeb(req("/web/chat",{messages:[{role:"system",content:"Test"}]},opts),env)).status,400);
 assert.equal((await aethraWeb(req("/web/chat",{messages:[{role:"user",content:"x".repeat(35000)}]},opts),env)).status,400);
});
test("Chat autenticata non inoltra comandi admin né riavvio pod",async()=>{
 const r=await aethraWeb(req("/web/chat",{messages:[{role:"user",content:"Ciao"}]},{
  cookie:name+"="+token,other:{"x-aehtra-admin":"non inoltrare"}}),{GIOCO:{fetch:async q=>{
   assert.equal(q.headers.get("x-aehtra-admin"),null);
   assert.equal(q.headers.get("x-aehtra-sessione"),token);
   assert.equal(q.headers.get("x-aehtra-no-avvio"),"1");assert.equal(q.headers.get("x-aehtra-sessione-richiesta"),"1");
   assert.equal(q.headers.get("x-aehtra-ricerca"),"0");
   return Response.json({choices:[{message:{content:"Eccomi",reasoning_content:"non esporre"}}]});
  }}});
 assert.deepEqual(await r.json(),{risposta:"Eccomi"});
});
test("Logout revoca la sessione prima di cancellare il cookie",async()=>{
 const r=await aethraWeb(req("/web/esci",{},{cookie:name+"="+token}),{GIOCO:{fetch:async q=>{
  assert.equal(new URL(q.url).pathname,"/api/aehtra/account-esci");
  assert.equal((await q.json()).sessione,token);
  return Response.json({ok:true});
 }}});
 assert.match(r.headers.get("set-cookie"),/Max-Age=0/);
});

test("Il browser non può registrare un account tramite questo form",async()=>{
 const r=await aethraWeb(req("/web/accedi",{azione:"registrati",nome:"Account Test",password:"finta123"}),{GIOCO:{fetch:async q=>{assert.equal((await q.json()).azione,"accedi");return new Response("",{status:404})}}});
 assert.equal(r.status,401);assert.equal(r.headers.get("set-cookie"),null);
});
