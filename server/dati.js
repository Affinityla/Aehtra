// Archivio di Aethra (1/12/2026): un Durable Object tutto suo, separato da quello del gioco.
// I dati arrivano dal gioco gruppo per gruppo: la prima volta che serve un gruppo, si copiano
// le sue chiavi (ingresso «Verifica» del gioco) e da lì in poi si leggono e scrivono solo qui.
import { DurableObject } from "cloudflare:workers";
import { COPPIE_CALIBRA, RIPETUTE_CALIBRA } from "./calibra.js";
import { leggiStoricoCosti, riconciliaPod, solaLettura } from "./pod.js";

// Gruppi già spostati e le chiavi che si portano dietro (prefissi dell'archivio del gioco).
export const GRUPPI = {
  base: {
    rotte: ["/api/aehtra/lotto-progresso", "/api/aehtra/lotto-stato", "/api/aehtra/personalita", "/api/aehtra/calibra"],
    prefissi: ["lottoProg", "lottoStato", "personalita", "cc:", "cs:", "cv:"],
  },
  // Pod e costi: per ora solo la copia, per la prova «in ombra» (nessuna rotta ancora spostata)
  pod: {
    rotte: [],
    prefissi: ["storico", "tariffaOraria", "podurl", "podaggiornato", "podCambiatoQuando", "podSistematoQuando:", "ultimoUsoChat", "ultimoAvvioRichiesto", "tokenFcm"],
  },
};
export function gruppoDi(percorso) {
  for (const [nome, g] of Object.entries(GRUPPI)) if (g.rotte.includes(percorso)) return nome;
  return null;
}
const J = (o, st = 200) => Response.json(o, { status: st });

export class Dati extends DurableObject {
  constructor(ctx, env) { super(ctx, env); this.copie = {}; this.memoPod = {}; }

  // Prova «in ombra» (1/12/2026): ricopia dal gioco i dati del pod e calcola costi e stato
  // senza scrivere nulla e senza toccare RunPod, per confrontarli con quelli del gioco.
  async ombraPod() {
    const st = this.ctx.storage;
    await this.assicura("pod", true);
    const letto = await leggiStoricoCosti(st);
    const cx = { st: solaLettura(st), env: this.env, memo: {}, scrivi: false };
    const macchina = await riconciliaPod(cx, true);
    return { costi: letto.costi, ultimeVoci: letto.storico.slice(0, 3), macchina, copia: (await st.get("gruppo:pod")) || null };
  }

  // Copia (una volta sola) le chiavi del gruppo dal gioco. Restituisce lo stato del gruppo.
  async assicura(nome, pulisci = false) {
    const st = this.ctx.storage, k = "gruppo:" + nome;
    const stato = await st.get(k);
    if (stato && stato.attivo && !pulisci) return stato;
    if (!this.copie[nome]) {
      this.copie[nome] = (async () => {
        const g = GRUPPI[nome], conti = {};
        if (pulisci) for (const pref of g.prefissi) { const vecchie = [...(await st.list({ prefix: pref })).keys()]; for (let i = 0; i < vecchie.length; i += 100) await st.delete(vecchie.slice(i, i + 100)); }
        for (const pref of g.prefissi) {
          let dopo = null, n = 0;
          for (let giro = 0; giro < 500; giro++) {
            const r = await this.env.VERIFICA.esporta(pref, dopo);
            const voci = r.voci || [];
            for (let i = 0; i < voci.length; i += 100) await st.put(Object.fromEntries(voci.slice(i, i + 100)));
            n += voci.length;
            if (r.finito || !r.dopo) break;
            dopo = r.dopo;
          }
          conti[pref] = n;
        }
        const s = { attivo: true, quando: new Date().toISOString(), copiate: conti };
        await st.put(k, s);
        return s;
      })().finally(() => { delete this.copie[nome]; });
    }
    return this.copie[nome];
  }

  async statoGruppi() {
    const out = {};
    for (const nome of Object.keys(GRUPPI)) out[nome] = (await this.ctx.storage.get("gruppo:" + nome)) || { attivo: false };
    return out;
  }

  // Le rotte del gruppo «base», come erano nel gioco. auth = { admin, pod, chi }
  async rotta(percorso, metodo, cerca, corpo, auth) {
    const st = this.ctx.storage, q = new URLSearchParams(cerca || "");
    const json = () => { try { return JSON.parse(corpo || "{}"); } catch (e) { return {}; } };

    if (percorso === "/api/aehtra/lotto-progresso") {
      if (metodo === "POST") {
        if (!auth.admin && !auth.pod) return J("no", 403);
        await st.put("lottoProg", { ...json(), quando: new Date().toISOString() });
        return J({ ok: true });
      }
      return J({ progresso: (await st.get("lottoProg")) || null });
    }
    if (percorso === "/api/aehtra/lotto-stato") {
      const righe = (await st.get("lottoStato")) || [];
      if (metodo === "POST") {
        if (!auth.admin && !auth.pod) return J("no", 403);
        const r = String(json().riga || "").slice(0, 400);
        if (/\binizio$/.test(r)) righe.length = 0;
        righe.push(new Date().toISOString().slice(0, 10) + " " + r);
        await st.put("lottoStato", righe.slice(-150));
        return J({ ok: true });
      }
      return J({ righe });
    }
    if (percorso === "/api/aehtra/personalita") {
      const attuale = (await st.get("personalita")) || { carattere: "", voce: "", versioneVoce: 1 };
      if (metodo === "POST") {
        if (!auth.admin) return J("no", 403);
        let j; try { j = JSON.parse(corpo || ""); } catch (e) { return new Response("json", { status: 400 }); }
        const nuova = { ...attuale };
        if (typeof j.carattere === "string") nuova.carattere = j.carattere.trim().slice(0, 1500);
        if (typeof j.voce === "string" && j.voce.trim().slice(0, 600) !== (attuale.voce || "")) {
          nuova.voce = j.voce.trim().slice(0, 600);
          nuova.versioneVoce = (attuale.versioneVoce || 1) + 1;
        }
        nuova.aggiornata = Date.now();
        await st.put("personalita", nuova);
        try { await this.env.VERIFICA.logAzione(auth.chi || "", "personalità di Aethra"); } catch (e) {}
        return J(nuova);
      }
      return J(attuale);
    }
    if (percorso === "/api/aehtra/calibra") {
      if (!auth.admin) return new Response("no", { status: 403 });
      if (metodo === "POST") {
        const j = json(), id = Number(j.id);
        const valido = Number.isInteger(id) && ((id >= 0 && id < COPPIE_CALIBRA.length) || (id >= 1000 && id < 1000 + RIPETUTE_CALIBRA));
        if (!valido) return J({ errore: "id" }, 400);
        if (j.componenti && typeof j.componenti === "object") { await st.put("cc:" + id, { ...j.componenti, quando: Date.now() }); return J({ ok: true }); }
        if (j.salta) { await st.put("cs:" + id, 1); return J({ ok: true }); }
        const voto = Number(j.voto);
        if (!Number.isFinite(voto) || voto < 0 || voto > 100) return J({ errore: "voto" }, 400);
        await st.put("cv:" + id, { voto, quando: Date.now() });
        return J({ ok: true });
      }
      const voti = new Map([...(await st.list({ prefix: "cv:" }))].map(([k, v]) => [+k.slice(3), v]));
      const saltate = new Set([...(await st.list({ prefix: "cs:" })).keys()].map((k) => +k.slice(3)));
      const tutte = [...COPPIE_CALIBRA.map((c, i) => ({ id: i, a: c[0], b: c[1], gioco: c[2] })), ...COPPIE_CALIBRA.slice(0, RIPETUTE_CALIBRA).map((c, i) => ({ id: 1000 + i, a: c[0], b: c[1], gioco: c[2] }))];
      if (q.get("tutti") === "1") {
        const comp = new Map([...(await st.list({ prefix: "cc:" }))].map(([k, v]) => [+k.slice(3), v]));
        return J({ coppie: tutte.map((c) => ({ ...c, voto: voti.has(c.id) ? voti.get(c.id).voto : null, componenti: comp.get(c.id) || null })) });
      }
      const base = tutte.filter((c) => c.id < 1000 && !voti.has(c.id) && !saltate.has(c.id));
      const daFare = base.length ? base : tutte.filter((c) => c.id >= 1000 && !voti.has(c.id) && !saltate.has(c.id));
      return J({ totale: tutte.length, votate: voti.size, saltate: saltate.size, prossime: daFare.slice(0, 20).map(({ gioco, ...c }) => c) });
    }
    return J({ errore: "rotta non trovata" }, 404);
  }
}
