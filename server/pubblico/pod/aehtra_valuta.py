#!/usr/bin/env python3
"""Prova di Aethra su enigmi mai visti in addestramento (1/12/2026).
Uso: aehtra_valuta.py prova.jsonl esito.json  — chiede al server locale di
indovinare la parola dai 5 indizi e conta le risposte giuste per lingua; in
più salva tre risposte di chat libera in italiano, da rileggere a mano."""
import json, re, sys, unicodedata, urllib.request
import os
# 1/12/2026: niente kernel scaricati dall'hub (chiedono un triton più nuovo di quello di torch);
# vale anche per i processi figli (addestramento, valutazione, server).
os.environ.setdefault("USE_HUB_KERNELS", "0")
os.environ.setdefault("DISABLE_KERNEL_MAPPING", "1")

def norm(s):
    s = unicodedata.normalize("NFD", str(s).lower().replace("ß", "ss"))
    return re.sub(r"[^a-z0-9]+", " ", "".join(c for c in s if unicodedata.category(c) != "Mn")).strip()

def chiedi(msgs, max_tokens=40, temperature=0.0):
    corpo = json.dumps({"messages": msgs, "max_tokens": max_tokens, "temperature": temperature}).encode()
    rq = urllib.request.Request("http://127.0.0.1:8000" + os.environ.get("VALUTA_STRADA", "/v1/chat/completions"), data=corpo, headers={"content-type": "application/json"})
    return json.loads(urllib.request.urlopen(rq, timeout=120).read())["choices"][0]["message"]["content"]

tutte_righe = [json.loads(r) for r in open(sys.argv[1]) if r.strip()]
# 2/12/2026: righe «genera» = Aethra scrive un giallo lungo o un lotto di enigmi, controllati in automatico
gen = [r for r in tutte_righe if r.get("genera")]
tutte_righe = [r for r in tutte_righe if not r.get("genera")] + gen
# 1/12/2026: righe «quotidiano» = esame di uso comune (scrivere, studiare, conti, vita quotidiana),
# controllate con parole che devono / non devono comparire nella risposta
quot = [r for r in tutte_righe if r.get("quotidiano")]
righe = [r for r in tutte_righe if not r.get("quotidiano") and not r.get("genera")]
q_giuste, q_tot, q_sbagli = {}, {}, []
# avanzamento per il pannello admin (progresso.py): «fatte totale»
PROG = __import__("os").environ.get("VALUTA_PROG", "")
_fatte = [0]
def avanza():
    _fatte[0] += 1
    if PROG:
        try: open(PROG, "w").write(f"{_fatte[0]} {len(tutte_righe)}")
        except OSError: pass
if PROG: open(PROG, "w").write(f"0 {len(tutte_righe)}")
for r in quot:
    avanza()
    a = r.get("area", "altro"); q_tot[a] = q_tot.get(a, 0) + 1
    try:
        t = chiedi(r["messages"], 400, 0.0)
    except Exception as e:
        t = "ERRORE " + str(e)[:80]
    tn = norm(t)
    ok = all(any(norm(x) and norm(x) in tn for x in gruppo) for gruppo in r["tutte"]) and not any(norm(x) in tn for x in r.get("nessuna", []))
    if ok: q_giuste[a] = q_giuste.get(a, 0) + 1
    else: q_sbagli.append([a, r["messages"][-1]["content"][:80], t[:160]])
giuste, totale, json_ok, sbagli = {}, {}, 0, []
for r in righe:
    avanza()
    l = r["lingua"]; totale[l] = totale.get(l, 0) + 1
    try:
        t = chiedi(r["messages"])
    except Exception as e:
        t = "ERRORE " + str(e)[:80]
    m = re.search(r'"parola"\s*:\s*"([^"]*)"', t)
    json_ok += bool(m)
    risposta = m.group(1) if m else t
    if norm(risposta) in {norm(f) for f in r["forme"]}:
        giuste[l] = giuste.get(l, 0) + 1
    else:
        sbagli.append([l, r["forme"][0], t[:80]])


def chiedi_lungo(msgs, max_tokens, temperature=0.7):
    corpo = json.dumps({"messages": msgs, "max_tokens": max_tokens, "temperature": temperature}).encode()
    rq = urllib.request.Request("http://127.0.0.1:8000" + os.environ.get("VALUTA_STRADA", "/v1/chat/completions"), data=corpo, headers={"content-type": "application/json"})
    t = json.loads(urllib.request.urlopen(rq, timeout=1800).read())["choices"][0]["message"]["content"]
    return re.sub(r"<think>[\s\S]*?(</think>|$)", "", t).strip()


def prova_caso(r):
    """Giallo lungo: formato valido, 5 capitoli con parola nascosta, almeno 700 parole di storia,
    5 indizi veri e 4 falsi, e Aethra deve risolverlo conoscendo solo storia, sospettati e indizi veri."""
    import aehtra_enigmi as E
    caso, motivo = E.pulisci_caso(E._json_oggetto(chiedi_lungo(r["messages"], 7000)), r.get("tema", ""))
    if not caso:
        return False, motivo
    parole = sum(len(c["testo"].split()) for c in caso["capitoli"])
    veri = sum(i["vero"] for c in caso["capitoli"] for i in c["indizi"])
    falsi = sum(not i["vero"] for c in caso["capitoli"] for i in c["indizi"])
    nascoste = sum(1 for c in caso["capitoli"] if c.get("parola"))
    if len(caso["capitoli"]) < 5 or nascoste < 4 or parole < 700 or veri < 5 or falsi < 4:
        return False, f"capitoli {len(caso['capitoli'])}, parole nascoste {nascoste}, parole {parole}, veri {veri}, falsi {falsi}"
    j = E._json_oggetto(chiedi_lungo([{"role": "user", "content": E.prompt_verifica(caso)}], 300, 0.0)) or {}
    if not E._nomina(str(j.get("colpevole", "")), caso["colpevole"]):
        return False, f"irrisolvibile: dagli indizi veri esce «{j.get('colpevole')}», non {caso['colpevole']}"
    return True, f"«{caso['titolo']}», {parole} parole"


ETICHETTE = re.compile(r"^(categoria|definizione|ambito|sinonimi?|spesso compare|pensa a|ha a che fare|è un|è una|si tratta di)\b", re.I)


def prova_enigmi(r):
    """Lotto di enigmi: almeno 2 su 3 validi (5 indizi, non svelano la parola, primo indizio non da etichetta)
    e indovinati dalla stessa Aethra con i soli indizi."""
    import aehtra_avvio as A
    lotto = A.estrai_enigmi(chiedi_lungo(r["messages"], 1400, 0.8))
    validi = [e for e in lotto if isinstance(e, dict) and not A.enigma_ok(e, set()) and not ETICHETTE.search(str(e["indizi"][0]).strip())]
    if len(validi) < 2:
        return False, f"validi {len(validi)} su {len(lotto)}"
    prova = [{"n": i, "indizi": e["indizi"]} for i, e in enumerate(validi)]
    t = chiedi_lungo([{"role": "user", "content": "Sei una giocatrice di un gioco di parole. Per ogni gruppo di 5 indizi indovina la parola italiana "
                       "(un solo sostantivo). Rispondi SOLO con un array JSON di oggetti {\"n\", \"parola\"}.\n" + json.dumps(prova, ensure_ascii=False)}], 400, 0.0)
    trovate = {int(x.get("n", -1)): norm(x.get("parola", "")) for x in A.estrai_enigmi(t) if str(x.get("n", "")).lstrip("-").isdigit()}
    giuste = sum(1 for i, e in enumerate(validi) if trovate.get(i) in {norm(f) for f in [e["parola"], *e.get("forme", [])]})
    return giuste >= 2, f"validi {len(validi)}, indovinati {giuste}"


g_giuste, g_tot, g_dettagli = 0, 0, []
for r in gen:
    avanza()
    g_tot += 1
    try:
        ok, nota = prova_caso(r) if r["genera"] == "caso" else prova_enigmi(r)
    except Exception as e:
        ok, nota = False, "ERRORE " + str(e)[:120]
    g_giuste += ok
    g_dettagli.append([r["genera"], r.get("tema", ""), ok, nota])

chat = {}
for d in ["Ciao, chi sei?", "Dammi un indizio, uno solo, per la parola «faro».", "Qual è la capitale della Francia? Rispondi in una frase."]:
    try:
        chat[d] = chiedi([{"role": "user", "content": d}], 120, 0.3)
    except Exception as e:
        chat[d] = "ERRORE " + str(e)[:80]
esito = {"quotidiano": sum(q_giuste.values()), "quotidiano_su": len(quot), "quotidiano_aree": {a: [q_giuste.get(a, 0), n] for a, n in q_tot.items()}, "quotidiano_sbagli": q_sbagli[:40], "giuste": giuste, "totale": totale, "somma": sum(giuste.values()), "su": len(righe), "json_valido": json_ok, "sbagli": sbagli[:40], "genera": g_giuste, "genera_su": g_tot, "genera_dettagli": g_dettagli, "chat": chat}
json.dump(esito, open(sys.argv[2], "w"), ensure_ascii=False, indent=1)
print(esito["somma"], "su", esito["su"], "| quotidiano", esito["quotidiano"], "su", esito["quotidiano_su"], "| scrittura", g_giuste, "su", g_tot)
