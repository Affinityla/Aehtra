#!/usr/bin/env python3
"""Riaddestramento di Aethra (LoRA a 4 bit sopra Qwen3.5-9B).

Due usi:
- ciclo automatico del pod (aehtra_avvio.py): impara gli esempi nuovi di
  FB/esempi_da_imparare.jsonl ripassando una parte di quelli già imparati;
- lotto grande (variabile DATI=file.jsonl): impara quel file per EPOCHE giri.

Corretto il 1/12/2026: con Qwen3.5 «tok» è un processore multimodale e
chiamarlo con il testo come primo argomento lo trattava da immagine
(«Incorrect image source»): il riaddestramento non era mai riuscito. Ora si
usa il suo tokenizer. I moduli LoRA sono solo quelli del modello di lingua
(niente parte visiva), con i nomi che anche vLLM sa caricare.
"""
import json, math, os, random, subprocess, sys, time
import os
# 1/12/2026: niente kernel scaricati dall'hub (chiedono un triton più nuovo di quello di torch);
# vale anche per i processi figli (addestramento, valutazione, server).
os.environ.setdefault("USE_HUB_KERNELS", "0")
os.environ.setdefault("DISABLE_KERNEL_MAPPING", "1")

try:
    import torch
    import bitsandbytes  # noqa: F401
    from peft import LoraConfig, PeftModel, get_peft_model, prepare_model_for_kbit_training
except ImportError:
    subprocess.check_call([sys.executable, "-m", "pip", "install", "-q", "peft", "transformers", "accelerate", "bitsandbytes"])
    import torch
    from peft import LoraConfig, PeftModel, get_peft_model, prepare_model_for_kbit_training

try:
    from transformers import AutoModelForMultimodalLM as _ClasseModello, AutoProcessor as _ClasseProcessore, BitsAndBytesConfig
except ImportError:
    from transformers import AutoModelForCausalLM as _ClasseModello, AutoTokenizer as _ClasseProcessore, BitsAndBytesConfig

MODELLO = os.environ["MODELLO"]
if not os.path.isdir(MODELLO):
    MODELLO = os.environ.get("MODELLO_HF", "Qwen/Qwen3.5-9B")
ADATTATORE = os.environ["ADATTATORE"]
FB = os.environ.get("FB", "")
DATI = os.environ.get("DATI", "")
EPOCHE = int(os.environ.get("EPOCHE", "1"))
PROVA = int(os.environ.get("PROVA", "0"))  # se >0: solo quel numero di passi, senza salvare
ACCUMULO = int(os.environ.get("ACCUMULO", "4"))
LR = float(os.environ.get("LR", "1e-4"))
# 8192 dal 2/12/2026: i gialli lunghi del Detective (domanda + risposta) arrivano a 6 mila token;
# con 1024 si perdeva tutta la domanda e metà della storia.
MAX_TOKEN = int(os.environ.get("MAX_TOKEN", "8192"))
PASSI_PER_ESEMPIO = 2
random.seed(int(os.environ.get("SEME", "7")))


def leggi(p):
    return [json.loads(r) for r in open(p) if r.strip()] if p and os.path.exists(p) else []


if DATI:
    base_dati = leggi(DATI)
    dati = []
    for _ in range(EPOCHE):
        giro = list(base_dati)
        random.shuffle(giro)
        dati += giro
    print(f"Esempi: {len(base_dati)} per {EPOCHE} giri", flush=True)
else:
    nuovi = leggi(FB + "/esempi_da_imparare.jsonl")
    vecchi = leggi(FB + "/esempi_imparati.jsonl")
    dati = nuovi * PASSI_PER_ESEMPIO + random.sample(vecchi, min(len(vecchi), len(nuovi)))
    random.shuffle(dati)
    print(f"Esempi: {len(nuovi)} nuovi, {min(len(vecchi), len(nuovi))} di ripasso", flush=True)
if PROVA:
    dati = dati[:PROVA]

proc = _ClasseProcessore.from_pretrained(MODELLO)
tok = getattr(proc, "tokenizer", proc)  # il tokenizer vero, non il processore di immagini
bnb = BitsAndBytesConfig(load_in_4bit=True, bnb_4bit_quant_type="nf4", bnb_4bit_compute_dtype=torch.bfloat16,
                         bnb_4bit_use_double_quant=True)
base = _ClasseModello.from_pretrained(MODELLO, quantization_config=bnb, torch_dtype=torch.bfloat16, device_map="cuda")
# GC=0 su GPU grandi (80 GB): niente gradient checkpointing, ~30% più veloce, stesso risultato (1/12/2026)
base = prepare_model_for_kbit_training(base, use_gradient_checkpointing=os.environ.get("GC", "1") != "0")

if os.path.exists(ADATTATORE + "/adapter_config.json"):
    model = PeftModel.from_pretrained(base, ADATTATORE, is_trainable=True)
else:
    SUFFISSI = ("q_proj", "k_proj", "v_proj", "o_proj", "gate_proj", "up_proj", "down_proj")
    bersagli = [n for n, m in base.named_modules()
                if n.split(".")[-1] in SUFFISSI and isinstance(m, torch.nn.Linear)
                and not any(x in n.lower() for x in ("visual", "vision", "audio"))]
    print(f"Moduli LoRA: {len(bersagli)} (es. {bersagli[:2]})", flush=True)
    if not bersagli:
        raise SystemExit("Nessun modulo adatto trovato per LoRA.")
    model = get_peft_model(base, LoraConfig(r=16, lora_alpha=32, lora_dropout=0.05, task_type="CAUSAL_LM",
                                            target_modules=bersagli))
model.train()
parametri = [p for p in model.parameters() if p.requires_grad]
opt = torch.optim.AdamW(parametri, lr=LR)
aggiornamenti = max(1, math.ceil(len(dati) / ACCUMULO))
riscaldo = max(1, aggiornamenti // 20)


def lr_al(passo):
    if passo < riscaldo:
        return LR * (passo + 1) / riscaldo
    return LR * 0.5 * (1 + math.cos(math.pi * (passo - riscaldo) / max(1, aggiornamenti - riscaldo)))


def testo_chat(msgs, genera):
    kw = dict(tokenize=False, add_generation_prompt=genera)
    try:
        return tok.apply_chat_template(msgs, enable_thinking=False, **kw)
    except TypeError:
        return tok.apply_chat_template(msgs, **kw)


inizio = time.time()
somma, conta, fatti = 0.0, 0, 0
for i, es in enumerate(dati):
    msgs = [{"role": m["role"], "content": m["content"]} for m in es["messages"]]
    if msgs[-1]["role"] != "assistant":
        continue
    prima = testo_chat(msgs[:-1], True)
    tutto = prima + msgs[-1]["content"] + "<|im_end|>\n"
    ids_p = tok(prima, add_special_tokens=False)["input_ids"]
    ids = tok(tutto, add_special_tokens=False)["input_ids"]
    if len(ids) - len(ids_p) > MAX_TOKEN - 64:  # risposta più lunga del massimo: tagliarla insegnerebbe storie monche
        print(f"esempio {i} saltato: risposta di {len(ids) - len(ids_p)} token", flush=True)
        continue
    if len(ids) > MAX_TOKEN:  # si taglia l'inizio della domanda, mai la risposta
        taglio = len(ids) - MAX_TOKEN
        ids, ids_p = ids[taglio:], ids_p[taglio:]
    etichette = [-100] * len(ids_p) + ids[len(ids_p):]
    x = torch.tensor([ids], device="cuda")
    y = torch.tensor([etichette], device="cuda")
    loss = model(input_ids=x, labels=y).loss
    (loss / ACCUMULO).backward()
    somma += loss.item(); conta += 1
    if (i + 1) % ACCUMULO == 0 or i == len(dati) - 1:
        for g in opt.param_groups:
            g["lr"] = lr_al(fatti)
        torch.nn.utils.clip_grad_norm_(parametri, 1.0)
        opt.step(); opt.zero_grad(); fatti += 1
    if (i + 1) % 50 == 0 or i == len(dati) - 1:
        trascorso = time.time() - inizio
        resta = trascorso / (i + 1) * (len(dati) - i - 1)
        print(f"passo {i + 1}/{len(dati)} perdita {somma / conta:.3f} trascorsi {trascorso / 60:.1f} min, restano {resta / 60:.1f} min", flush=True)
        somma, conta = 0.0, 0
    if not PROVA and (i + 1) % 1000 == 0:
        model.save_pretrained(ADATTATORE + ".parziale")

if PROVA:
    print("Prova riuscita: nessun adattatore salvato.", flush=True)
else:
    os.makedirs(ADATTATORE, exist_ok=True)
    model.save_pretrained(ADATTATORE)
    print("Adattatore salvato in", ADATTATORE, flush=True)
