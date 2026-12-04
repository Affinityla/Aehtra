#!/usr/bin/env python3
"""Servizio enigmi di AFFINITY sul pod (2/12/2026).

Gli enigmi del gioco non sono più un pezzo del ciclo di Aethra (aehtra_avvio.py):
girano qui, in un processo a parte, con cartella, registro e stato propri.
Usano lo stesso modello di Aethra (server sulla porta 8000), ma dalla strada
/enigmi/completions: il server li riconosce e fa sempre passare prima la chat.

Cosa fa, finché il pod è acceso:
  - all'avvio aspetta che il server sia pronto, poi crea un lotto, classifica
    i vecchi enigmi senza categoria e rivede quelli rimandati dall'admin;
  - ogni 10 minuti: revisioni e «Crea enigmi ora» chiesto dal pannello admin;
  - ogni ENIGMI_ORE ore (predefinito 1): un lotto nuovo (la pausa decisa
    dall'admin viene rispettata dentro crea_enigmi);
  - ogni 10 minuti anche i casi del Detective (2/12/2026): un giallo per giro,
    al massimo CASI_AL_GIORNO al giorno,
    più la riscrittura di quelli segnalati.
Se il server è fermo (riaddestramento, riavvio), salta il giro e riprova dopo.

Cartella: $AEHTRA_DIR/enigmi  →  stato.json (letto da /enigmi/stato del server)
Registro: $AEHTRA_DIR/enigmi/enigmi.log (lo scrive avvio.sh)
Per tornare a com'era prima: ENIGMI_SEPARATI=0 nelle variabili del pod.
"""
import hashlib
import tempfile
from pathlib import Path
import json
import os
import re
import time
import traceback

import aehtra_avvio as A

CARTELLA = A.BASE + "/enigmi"
STATO = CARTELLA + "/stato.json"
PAUSA_CICLO = 600  # 10 minuti, come prima

os.makedirs(CARTELLA, exist_ok=True)


def log(*a):
    print(time.strftime("%H:%M:%S"), "[enigmi]", *a, flush=True)


# Le funzioni degli enigmi in aehtra_avvio.py scrivono con A.log: le facciamo
# finire nel registro degli enigmi, con la loro etichetta.
A.log = log


def leggi_stato():
    try:
        with open(STATO) as f:
            return json.load(f)
    except Exception:
        return {"creati_totale": 0, "rivisti_totale": 0, "giri": 0}


def scrivi_stato(**cambi):
    s = leggi_stato()
    s.update(cambi)
    s["aggiornato"] = time.strftime("%Y-%m-%d %H:%M:%S")
    try:
        tmp = STATO + ".tmp"
        with open(tmp, "w") as f:
            json.dump(s, f, ensure_ascii=False, indent=1)
        os.replace(tmp, STATO)
    except Exception as e:
        log("Stato non scritto:", e)
    return s


def server_pronto():
    try:
        return bool(A.http("GET", f"http://127.0.0.1:{A.PORTA}/salute", attesa=5).get("pronto"))
    except Exception:
        return False


def scegli_strada():
    """La strada separata esiste solo dal server del 2/12/2026: se il server
    acceso è quello vecchio, si usa la strada di sempre (funziona uguale, solo
    senza precedenza alla chat)."""
    try:
        s = A.http("GET", f"http://127.0.0.1:{A.PORTA}/salute", attesa=5)
        nuova = "strade" in s
    except Exception:
        nuova = False
    A.STRADA_ENIGMI = "/enigmi/completions" if nuova else "/v1/chat/completions"
    return A.STRADA_ENIGMI


def passo(nome, funzione, *args, **kw):
    try:
        return funzione(*args, **kw)
    except Exception as e:
        log(f"«{nome}» non riuscito:", e)
        scrivi_stato(ultimo_errore={"quando": time.strftime("%Y-%m-%d %H:%M:%S"), "passo": nome, "errore": str(e)[:300]})
        return None


def aggiungi(campo, n):
    if isinstance(n, int) and n > 0:
        scrivi_stato(**{campo: leggi_stato().get(campo, 0) + n})


def crea_lotto(id_modello, richiesta=None):
    n = passo("Creazione enigmi", A.crea_enigmi, id_modello, richiesta)
    aggiungi("creati_totale", n)
    scrivi_stato(ultimo_lotto={"quando": time.strftime("%Y-%m-%d %H:%M:%S"), "creati": n or 0,
                               "su_richiesta": bool(richiesta)}, pausa=passo("Lettura pausa", A.enigmi_in_pausa))
    return n


def richiesta_admin(id_modello):
    try:
        richiesta = A.http("GET", f"{A.SERVER}/api/enigmi-crea-ora?k={A.TOKEN_URL}").get("richiesta")
    except Exception as e:
        log("Crea enigmi ora: richiesta non letta:", e)
        return
    if not richiesta:
        return
    log("Crea enigmi ora (admin):", richiesta)
    n = crea_lotto(id_modello, richiesta)
    try:
        A.http("POST", f"{A.SERVER}/api/enigmi-crea-ora?k={A.TOKEN_URL}", {"fatto": richiesta.get("id"), "creati": n})
    except Exception as e:
        log("Crea enigmi ora: esito non mandato:", e)
    log("Enigmi creati su richiesta dell'admin:", n)


REVISIONI_SECONDI = int(os.environ.get("REVISIONI_SECONDI", "300"))  # 5 minuti di revisioni per giro, poi il resto


def rivedi(id_modello):
    n = passo("Revisioni", A.rivedi_enigmi, id_modello, secondi=REVISIONI_SECONDI)
    aggiungi("rivisti_totale", n)



# ---------------------------------------------------------------- casi del Detective (2/12/2026)
# Gialli preparati qui come gli enigmi: pochi al giorno, controllati e poi approvati dall'admin
# nel pannello del gioco. Prima di caricarli Aethra li rilegge da revisora (controlla_caso) e
# prova a risolverli conoscendo solo i sospettati e gli indizi veri: se qualcosa non torna o
# non trova il colpevole, il caso si butta.
CASI_AL_GIORNO = int(os.environ.get("CASI_AL_GIORNO", "4"))
TEMI_CASI = ["un museo di notte", "un treno per Venezia", "una villa sul lago", "un circo", "una nave da crociera",
             "un castello in montagna", "un teatro dell'opera", "una pasticceria di paese", "un osservatorio astronomico",
             "una scuola di danza", "un rifugio in alta quota", "una fiera di paese", "una biblioteca antica", "un vigneto in Toscana",
             "un hotel al mare", "uno studio di registrazione", "un mercato di Natale", "una gara di cucina"]


def _testo_modello(prompt, massimo=7000, temperatura=0.8):
    r = A.http("POST", f"http://127.0.0.1:{A.PORTA}{A.STRADA_ENIGMI}", {
        "model": A.NOME, "messages": [{"role": "user", "content": prompt + " /no_think"}],
        "temperature": temperatura, "max_tokens": massimo,
    }, attesa=1800)
    t = r["choices"][0]["message"]["content"]
    return re.sub(r"<think>[\s\S]*?(</think>|$)", "", t).strip()


def _json_oggetto(t):
    i, k = t.find("{"), t.rfind("}")
    if i < 0 or k <= i:
        return None
    try:
        v = json.loads(t[i:k + 1])
        return v if isinstance(v, dict) else None
    except json.JSONDecodeError:
        return None


def _nomina(testo, nome):
    n = (nome or "").strip().split(" ")[0].lower()
    return len(n) >= 2 and re.search(r"(?<![a-zà-ÿ])" + re.escape(n) + r"(?![a-zà-ÿ])", (testo or "").lower()) is not None


FORMATO_CASO = ('Rispondi SOLO con JSON {"piano": {"colpevole": "...", "come": "...", "perche": "...", "indizi_veri": ["..."], "piste_false": ["..."]}, '
                '"titolo": "...", "intro": "...", "sospettati": [{"nome": "...", "ruolo": "..."}], '
                '"colpevole": "...", "movente": "...", "moventi_falsi": ["...", "..."], "capitoli": [{"testo": "...", "parola": "...", '
                '"aiuto": "...", "indizi": [{"testo": "...", "vero": true}]}], "finale": "..."}.')

# Gialli lunghi (2/12/2026, richiesta di Andrei): 5 capitoli da 8-12 frasi, con un piano scritto prima
# della storia, così anche in un racconto lungo indizi e colpevole restano coerenti.
REGOLE_CASO = (
    "Scrivi SOLO in italiano corretto e scorrevole, adatto a tutti (niente violenza esplicita, niente parole inglesi o di altre lingue, niente corsivi o simboli). "
    "Prima fai il piano: chi è il colpevole, come ha fatto, perché, quali indizi lo tradiscono e quali piste false portano verso gli altri. Poi scrivi la storia seguendo il piano. "
    "Dai: un titolo; un'introduzione di due o tre frasi sul mistero; 4 sospettati con nome e cognome italiani diversi e un ruolo breve (la vittima non è tra i sospettati); "
    "il nome e cognome del colpevole (uno dei 4); il movente vero in una frase; 2 moventi falsi ma credibili. "
    "Poi 5 capitoli in ordine. Ogni capitolo è lungo: da 8 a 12 frasi di racconto, con luoghi, orari, brevi dialoghi e dettagli che chi legge può ricordare. "
    "In ogni capitolo UNA parola chiave (un sostantivo comune, diversa negli altri capitoli e che non compare altrove nel capitolo) è sostituita da tre trattini bassi ___ una volta sola; "
    "dai la parola chiave e un aiuto breve su quella parola che non la contiene. "
    "Ogni capitolo ha 2 o 3 indizi: brevi osservazioni del detective, ognuna con \"vero\": true se è un fatto che porta davvero al colpevole, "
    "false se è una pista falsa che fa sospettare un altro. In tutto almeno 5 indizi veri e 4 falsi. "
    "Nessun indizio nomina il colpevole: solo insieme permettono di capire chi è, e una persona attenta deve poterci arrivare. "
    "Le piste false devono essere credibili ma, guardando bene, non reggere. La storia non rivela mai il colpevole: si ferma quando il detective riunisce tutti. "
    "Infine \"finale\": una o due frasi che uniscono gli indizi veri e indicano il colpevole senza nominarlo. ")

# Autocontrollo del caso (2/12/2026): prima della prova «risolvilo da sola», Aethra rilegge il caso da revisora.
REGOLE_CONTROLLO = (
    "Sei la revisora dei gialli del Detective di AFFINITY e controlli un caso prima che arrivi ai giocatori. Regole: "
    "1) gli indizi veri, presi insieme, indicano un solo sospettato, il colpevole; "
    "2) nessun indizio nomina il colpevole; "
    "3) ogni pista falsa fa sospettare qualcun altro e, guardando bene, non porta al colpevole; "
    "4) il movente è coerente con la storia; "
    "5) la storia non rivela il colpevole prima della fine; "
    "6) in ogni capitolo la parola nascosta non compare altrove nel testo. ")


def prompt_controllo(caso):
    return (REGOLE_CONTROLLO + "Caso: " + json.dumps(caso, ensure_ascii=False)
            + '\nRispondi SOLO con JSON {"ok": true, "problemi": []} se il caso va bene, altrimenti {"ok": false, "problemi": ["...", "..."]} con ogni problema spiegato in una frase.')


def controlla_caso(caso):
    j = json.loads(_testo_modello(prompt_controllo(caso), massimo=500, temperatura=0.2))
    if not isinstance(j, dict) or type(j.get("ok")) is not bool or not isinstance(j.get("problemi"), list):
        raise ValueError("esito di coerenza incompleto")
    if not all(isinstance(x, str) and x.strip() for x in j["problemi"]):
        raise ValueError("problemi non leggibili")
    if not j["ok"] and not j["problemi"]:
        raise ValueError("manca il motivo")
    return "; ".join(j["problemi"])[:1200]


def pulisci_caso(j, tema):
    """Controlli come quelli dell'app: restituisce il caso pronto per il server, o (None, motivo)."""
    if not isinstance(j, dict) or not j:
        return None, "non è un oggetto JSON"
    def s(x):
        return re.sub(r"\s+", " ", re.sub(r"[<>\x00-\x1f]", " ", str(x if x is not None else ""))).strip()

    def limita(testo, massimo):
        # Il Worker applica i limiti in unità UTF-16 prima di salvare il caso.
        return testo.encode("utf-16-le")[:massimo * 2].decode("utf-16-le", errors="ignore").rstrip()

    tutto = json.dumps(j, ensure_ascii=False)
    if A.INADATTE.search(tutto):
        return None, "contenuto inadatto"
    if re.search(r"[Ѐ-ӿ֐-ۿ぀-ヿ㐀-鿿가-힯]", tutto):
        return None, "altre scritture"
    sospettati, visti = [], set()
    for x in j.get("sospettati") or []:
        if isinstance(x, dict) and s(x.get("nome")) and s(x.get("nome")).lower() not in visti:
            visti.add(s(x.get("nome")).lower())
            sospettati.append({"nome": limita(s(x["nome"]), 40), "ruolo": limita(s(x.get("ruolo")), 80)})
    colp = next((x["nome"] for x in sospettati[:5] if x["nome"].casefold() == s(j.get("colpevole")).casefold()), None)
    if len(sospettati) < 3 or not colp:
        return None, "sospettati o colpevole"
    capitoli, parole = [], set()
    for c in j.get("capitoli") or []:
        if not isinstance(c, dict):
            continue
        testo = re.sub(r"_{3,}", "___", s(c.get("testo")))
        parola = s(c.get("parola")).lower()
        aiuto = s(c.get("aiuto"))
        ok = (testo.count("___") == 1 and re.fullmatch(r"[a-zà-ÿ']{2,30}", parola or "-") and parola not in parole
              and A.radice(parola) not in testo.replace("___", "").lower() and aiuto and A.radice(parola) not in aiuto.lower())
        if ok:
            parole.add(parola)
        else:
            if "___" in testo:
                if not re.fullmatch(r"[a-zà-ÿ']{2,30}", parola or "-"):
                    continue
                testo = testo.replace("___", parola)
            parola, aiuto = None, ""
        indizi = []
        for i in c.get("indizi") or []:
            if not isinstance(i, dict) or not s(i.get("testo")):
                continue
            vero = i.get("vero") is True or s(i.get("vero")).lower() == "true"
            if vero and _nomina(i["testo"], colp):
                continue
            indizi.append({"testo": limita(s(i["testo"]), 300), "vero": vero})
        capitoli.append({"testo": limita(testo, 3000), "parola": parola, "aiuto": limita(aiuto, 200), "indizi": indizi[:3]})
    tutti = [i for c in capitoli for i in c["indizi"]]
    if len(capitoli) < 3 or sum(i["vero"] for i in tutti) < 3 or sum(not i["vero"] for i in tutti) < 2:
        return None, "capitoli o indizi"
    finale = s(j.get("finale"))
    if not finale or _nomina(finale, colp):
        finale = "Messi insieme: " + "; ".join(i["testo"].rstrip(".!") for i in tutti if i["vero"]) + "."
    falsi = [s(m) for m in (j.get("moventi_falsi") or j.get("moventiFalsi") or []) if s(m) and s(m) != s(j.get("movente"))]
    return {"titolo": limita(s(j.get("titolo")), 80), "intro": limita(s(j.get("intro")), 800), "tema": tema, "sospettati": sospettati[:5],
            "colpevole": colp, "movente": limita(s(j.get("movente")), 300), "moventiFalsi": [limita(m, 300) for m in falsi[:2]], "capitoli": capitoli[:6],
            "finale": limita(finale, 500)}, None


def prompt_verifica(caso, giro):
    """La storia con le parole nascoste già svelate, i sospettati e SOLO gli indizi veri: niente soluzione."""
    storia = "\n".join(c["testo"].replace("___", c["parola"]) if c.get("parola") else c["testo"] for c in caso["capitoli"])
    veri = [i["testo"] for c in caso["capitoli"] for i in c["indizi"] if i["vero"]]
    nomi = caso["sospettati"]
    ordine = nomi[giro:] + nomi[:giro]
    return ("Sei una detective. " + caso["intro"] + "\nStoria:\n" + storia + "\nSospettati: "
            + "; ".join(f"{x['nome']} ({x['ruolo']})" for x in ordine)
            + "\nIndizi certi:\n" + "\n".join("- " + v for v in veri)
            + '\nChi è il colpevole? Ragiona sugli indizi e rispondi SOLO con JSON {"colpevole": "nome e cognome", "perche": "una frase"}.')


def verifica_caso(caso, giro):
    j = json.loads(_testo_modello(prompt_verifica(caso, giro), massimo=300, temperatura=0.2))
    if not isinstance(j, dict) or not all(isinstance(j.get(k), str) and j[k].strip() for k in ("colpevole", "perche")):
        raise ValueError("esito di risoluzione incompleto")
    if j["colpevole"].strip().casefold() != caso["colpevole"].casefold():
        return ("Gli indizi hanno portato a " + j["colpevole"] + ": " + j["perche"] +
                ". Correggi gli indizi perché identifichino unicamente " + caso["colpevole"])[:1200]
    return ""


def errori_casi(dati):
    er = (dati or {}).get("errori") or []
    if not er:
        return ""
    return ("Errori che hai già fatto nei gialli e che NON devi ripetere:\n"
            + "\n".join(f"- «{x.get('titolo')}», {x.get('dove')}: {x.get('motivo')}" for x in er[-10:]) + "\n")


def impronta(caso):
    testo = json.dumps(caso, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
    return hashlib.sha256(testo.encode()).hexdigest()


def salva_bozza(path, bozza):
    path.parent.mkdir(mode=0o700, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as f:
        json.dump(bozza, f)
        f.flush()
        os.fsync(f.fileno())
    os.replace(f.name, path)


def prepara_caso(path, tema, dati, originale=None):
    # Ogni bozza contiene una sola versione. Il conteggio riparte anche dopo un riavvio.
    origine = impronta(originale) if originale else None
    bozza = json.loads(path.read_text()) if path.exists() else None
    if bozza and bozza.get("origine") == origine:
        pass
    elif originale:
        bozza = {"caso": {k: originale[k] for k in ("titolo", "intro", "tema", "sospettati", "colpevole",
                                                      "movente", "moventiFalsi", "capitoli", "finale")},
                 "motivo": "Correggi la segnalazione admin: " + json.dumps(originale.get("segnalati", []))}
    else:
        prompt = ("Scrivi un giallo del Detective ambientato in " + tema + ". " + REGOLE_CASO +
                  errori_casi(dati) + " Evita questi titoli: " + json.dumps(dati.get("titoli", [])[-40:]) + FORMATO_CASO)
        try:
            risposta = json.loads(_testo_modello(prompt))
            if not isinstance(risposta, dict):
                raise ValueError("formato")
        except Exception:
            log("Detective: generazione indisponibile, nessun caso ricevuto.")
            return None
        caso, motivo = pulisci_caso(risposta, tema)
        bozza = {"caso": caso or risposta, "motivo": motivo, "tema": tema,
                 "titolo_fisso": caso["titolo"] if caso else None}
    bozza["origine"] = origine
    salva_bozza(path, bozza)
    revisioni = 0
    while True:
        caso = bozza["caso"]
        if bozza.get("motivo"):
            if revisioni >= 2:
                log("Detective: bozza privata in attesa di revisione.")
                return None
            revisioni += 1
            prompt = ("Revisiona questo stesso caso, mantieni titolo, ambientazione e parti coerenti. "
                      "Problema da correggere: " + bozza["motivo"] + ". Caso: " + json.dumps(caso) +
                      REGOLE_CASO + FORMATO_CASO)
            try:
                nuovo, motivo = pulisci_caso(json.loads(_testo_modello(prompt)), bozza.get("tema") or caso.get("tema") or tema)
            except Exception:
                log("Detective: revisione indisponibile, bozza conservata.")
                return None
            if not nuovo:
                bozza["motivo"] = bozza["motivo"].split("; versione proposta non valida:")[0] + "; versione proposta non valida: " + motivo
                salva_bozza(path, bozza)
                continue
            titolo = bozza.get("titolo_fisso") or (originale or {}).get("titolo")
            if titolo:
                nuovo["titolo"] = titolo
            if nuovo == caso:
                log("Detective: revisione senza modifiche.")
                continue
            caso = nuovo
            bozza = {"caso": caso, "motivo": None, "titolo_fisso": caso["titolo"], "origine": origine}
            salva_bozza(path, bozza)
        prove = []
        log("Detective: 0/3.")
        for giro in range(3):
            for tentativo in range(2):
                try:
                    motivo = controlla_caso(caso)
                    if motivo == "":
                        motivo = verifica_caso(caso, giro)
                    if not isinstance(motivo, str):
                        raise ValueError("esito mancante")
                    break
                except Exception:
                    if tentativo:
                        bozza["errore_tecnico"] = "verificatore indisponibile"
                        salva_bozza(path, bozza)
                        log(f"Detective: {giro}/3, verifica indisponibile.")
                        return None
            if motivo:
                bozza["motivo"] = motivo
                salva_bozza(path, bozza)
                log(f"Detective: {giro}/3, revisione necessaria.")
                break
            prove.append({"giro": giro + 1, "coerente": True, "risposta": caso["colpevole"]})
            log(f"Detective: {giro + 1}/3.")
        else:
            return {**caso, "verifica": {"risposta": caso["colpevole"], "giusta": True,
                                         "giri": len(prove), "prove": prove, "sha256": impronta(caso)}}


def casi_dal_server():
    try:
        return A.http("GET", f"{A.SERVER}/api/casi-da-rivedere?k={A.TOKEN_URL}")
    except Exception:
        log("Casi: stato non letto dal server.")
        return None


def crea_casi():
    """Un caso per giro, entro la quota del giorno."""
    dati = casi_dal_server()
    if dati is None:
        return 0
    if dati.get("pausa"):  # interruttore «Produzione casi» nel pannello admin (separato da quello degli enigmi)
        return 0
    oggi = time.strftime("%Y-%m-%d")
    st = leggi_stato().get("casi_oggi") or {}
    fatti = st.get("n", 0) if st.get("data") == oggi else 0
    if fatti >= CASI_AL_GIORNO:
        return 0
    tema = TEMI_CASI[(int(time.time() // 3600) + fatti) % len(TEMI_CASI)]
    path = Path(CARTELLA, "bozze-detective", "nuovo.json")
    caso = prepara_caso(path, tema, dati)
    if not caso:
        return 0
    try:
        r = A.http("POST", f"{A.SERVER}/api/casi?k={A.TOKEN_URL}", [caso])
    except Exception:
        log("Detective: invio non confermato, bozza conservata.")
        return 0
    if r.get("salvati") == 1 or r.get("giaRicevuti") == 1:
        scrivi_stato(casi_oggi={"data": oggi, "n": fatti + 1})
        path.unlink(missing_ok=True)
    elif r.get("titoliOccupati") == 1:
        bozza = json.loads(path.read_text())
        bozza.update(titolo_fisso=None, motivo="Il titolo è già occupato: cambia solo il titolo di questo caso.")
        salva_bozza(path, bozza)
    aggiungi("casi_totale", r.get("salvati") or 0)
    return r.get("salvati") or 0


def rivedi_casi():
    """I casi segnalati dall'admin: Aethra li riscrive tenendo conto del perché."""
    dati = casi_dal_server()
    n = 0
    for v in (dati or {}).get("casi") or []:
        if not re.fullmatch(r"caso-[0-9]+", str(v.get("id", ""))):
            continue
        path = Path(CARTELLA, "bozze-detective", v["id"] + ".json")
        caso = prepara_caso(path, v.get("tema", ""), dati, originale=v)
        if caso:
            try:
                r = A.http("POST", f"{A.SERVER}/api/casi-rivisto?k={A.TOKEN_URL}", {"id": v["id"], "caso": caso})
            except Exception:
                log("Detective: invio revisione non confermato.")
                continue
            if r.get("ok") is True:
                n += 1
                path.unlink(missing_ok=True)
    return n

def main():
    if not A.TOKEN:
        raise SystemExit("Manca AFFINITY_TOKEN: impostalo nelle variabili del pod.")
    if not A.ENIGMI_SEPARATI:
        log("ENIGMI_SEPARATI=0: gli enigmi li fa ancora aehtra_avvio.py, qui non faccio niente.")
        return
    id_modello = A.NOME
    scrivi_stato(avviato=time.strftime("%Y-%m-%d %H:%M:%S"), pid=os.getpid(), attivo=True)
    log("Servizio enigmi avviato: aspetto che il server sia pronto…")
    while not server_pronto():
        time.sleep(20)
    log("Server pronto, strada usata:", scegli_strada())

    crea_lotto(id_modello)
    passo("Casi del Detective", crea_casi)
    passo("Classificazione", A.classifica_vecchi, id_modello)
    rivedi(id_modello)
    ultimo_lotto = time.time()

    while True:
        time.sleep(PAUSA_CICLO)
        giri = leggi_stato().get("giri", 0) + 1
        if not server_pronto():
            log("Server non pronto (riaddestramento o riavvio): salto questo giro.")
            scrivi_stato(giri=giri, server="fermo")
            continue
        scegli_strada()  # il server può essere stato riavviato con un'altra versione
        scrivi_stato(giri=giri, server="pronto", strada=A.STRADA_ENIGMI)
        # 2/12/2026: prima i casi del Detective, poi le revisioni (con il loro tetto di tempo)
        passo("Revisione casi", rivedi_casi)
        passo("Casi del Detective", crea_casi)
        richiesta_admin(id_modello)
        rivedi(id_modello)
        if time.time() - ultimo_lotto >= A.ENIGMI_OGNI:
            ultimo_lotto = time.time()
            n = crea_lotto(id_modello)
            log("Enigmi creati (ciclo):", n)
            passo("Classificazione", A.classifica_vecchi, id_modello, massimo=36)


if __name__ == "__main__":
    try:
        main()
    except SystemExit:
        raise
    except Exception:
        log("Servizio enigmi fermato da un errore:\n" + traceback.format_exc())
        scrivi_stato(attivo=False)
        raise
