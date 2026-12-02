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
    dall'admin viene rispettata dentro crea_enigmi).
Se il server è fermo (riaddestramento, riavvio), salta il giro e riprova dopo.

Cartella: $AEHTRA_DIR/enigmi  →  stato.json (letto da /enigmi/stato del server)
Registro: $AEHTRA_DIR/enigmi/enigmi.log (lo scrive avvio.sh)
Per tornare a com'era prima: ENIGMI_SEPARATI=0 nelle variabili del pod.
"""
import json
import os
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


def rivedi(id_modello):
    n = passo("Revisioni", A.rivedi_enigmi, id_modello)
    aggiungi("rivisti_totale", n)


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
        rivedi(id_modello)
        richiesta_admin(id_modello)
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
