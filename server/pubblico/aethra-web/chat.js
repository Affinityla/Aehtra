"use strict";
const $ = id => document.getElementById(id);
let history = [], clientId, busy = false;
function stato(text) { $("status").textContent = text; }
function blocca(v) { busy = v; for (const id of ["submit","reset","logout"]) $(id).disabled = v; }
async function post(path, body) {
  const r = await fetch(path, { method:"POST", headers:{"content-type":"application/json"}, body: JSON.stringify(body) });
  const d = await r.json().catch(() => ({}));
  if (!r.ok) throw Error(d.errore || "Connessione non riuscita.");
  return d;
}
function render() {
  const box = $("transcript"); box.replaceChildren();
  for (const m of history) {
    const row = document.createElement("article");
    row.className = m.role;
    const label = document.createElement("strong"), body = document.createElement("p");
    label.textContent = m.role === "user" ? "Tu" : "Aethra";
    body.textContent = m.content;
    row.append(label, body); box.append(row);
  }
  box.scrollTop = box.scrollHeight;
}
function modo(logged) {
  $("login").hidden = logged; $("chat").hidden = !logged;
  if (logged) { $("prompt").focus(); return; }
  if (!window.google?.accounts?.id || !clientId) { stato("Accesso Google non disponibile. Ricarica la pagina."); return; }
  $("google").replaceChildren();
  google.accounts.id.initialize({ client_id: clientId, ux_mode: "popup", callback: async ({credential}) => {
    if (busy) return;
    blocca(true); stato("Accesso in corso…");
    try { await post("/web/accedi", {credential}); stato(""); modo(true); }
    catch (e) { stato(e.message); }
    finally { blocca(false); }
  }});
  google.accounts.id.renderButton($("google"), { theme:"outline", size:"large", text:"continue_with", locale:"it" });
}
$("send").addEventListener("submit", async e => {
  e.preventDefault(); if (busy) return;
  const content = $("prompt").value.trim();
  if (!content) return;
  blocca(true); stato("Aethra sta rispondendo…");
  const user = {role:"user", content};
  try {
    const d = await post("/web/chat", {messages: [...history.slice(-10), user]});
    history.push(user, {role:"assistant", content:d.risposta}); render(); $("prompt").value = ""; stato("");
  } catch (e) { stato(e.message); }
  finally { blocca(false); $("prompt").focus(); }
});
$("reset").addEventListener("click", () => { history = []; render(); stato(""); $("prompt").focus(); });
$("logout").addEventListener("click", async () => {
  if(busy) return; blocca(true);
  try { await post("/web/esci", {}); history=[]; render(); $("prompt").value=""; stato(""); modo(false); }
  catch(e) { stato(e.message); }
  finally { blocca(false); }
});
(async () => {
  try {
    const r = await fetch("/web/config", { cache: "no-store" });
    if(!r.ok) throw Error();
    const d = await r.json(); clientId = d.clientId; modo(d.sessione === true);
  } catch { stato("Accesso web non disponibile. Ricarica la pagina."); }
})();
