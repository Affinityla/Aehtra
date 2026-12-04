"""Supervisore del disco portabile. Nessuna credenziale del provider viene scritta su /workspace."""
import json
import os
from pathlib import Path
import signal
import subprocess
import time
import urllib.request

ROOT = Path(os.environ.get("SURREXI_VOLUME", "/workspace"))
BIN = os.environ.get("SURREXI_RESTIC", "restic")
BASE = os.environ.get("SURREXI_ARCHIVIO_URL", "https://aehtra.giveme1m.it/archivio-istanze/").rstrip("/") + "/"
TOKEN = os.environ["SURREXI2_TOKEN"]
STATO = ROOT / ".surrexi-volume.json"


def piano(azione, **dati):
    richiesta = urllib.request.Request(BASE + "piano", data=json.dumps(dict(azione=azione, **dati)).encode(),
        headers={"Authorization": "Bearer " + TOKEN, "Content-Type": "application/json"})
    with urllib.request.urlopen(richiesta, timeout=30) as r:
        return json.load(r)


def restic(password, *args):
    env = {**os.environ, "RESTIC_PASSWORD": password, "RESTIC_REST_USERNAME": "surrexi",
           "RESTIC_REST_PASSWORD": TOKEN, "RESTIC_REPOSITORY": "rest:" + BASE + "repo/"}
    return subprocess.check_output([BIN, "--retry-lock", "90s", *args], env=env, cwd=ROOT, text=True)


def salva(p):
    pw = p["password"]
    try:
        restic(pw, "cat", "config")
    except subprocess.CalledProcessError:
        # L'init non può sovrascrivere una configurazione presente nel bucket.
        restic(pw, "init", "--repository-version", "2")
    riassunto = restic(pw, "backup", "--json", "--host", p["id"], "--tag", p["lavoro"]["id"],
                       "--exclude", str(STATO), ".")
    snapshot = next(j["snapshot_id"] for l in riassunto.splitlines()
                    if (j := json.loads(l)).get("message_type") == "summary")
    restic(pw, "check", "--read-data")
    return snapshot


def ripristina(p):
    if p["snapshot"]:
        restic(p["password"], "restore", p["snapshot"], "--target", str(ROOT), "--verify")
    tmp = STATO.with_suffix(".tmp")
    tmp.write_text(json.dumps({"id": p["id"], "snapshot": p["snapshot"]}))
    tmp.replace(STATO)


def ferma(proc):
    if not proc:
        return
    try:
        os.killpg(proc.pid, signal.SIGTERM)
        fine = time.monotonic() + 20
        while time.monotonic() < fine:
            proc.poll()
            os.killpg(proc.pid, 0)
            time.sleep(0.25)
        os.killpg(proc.pid, signal.SIGKILL)
    except ProcessLookupError:
        pass
    proc.wait()


def esegui():
    processo = None
    while True:
        try:
            p = piano("leggi")
            if p["attendi"]:
                time.sleep(15)
                continue
            locale = json.loads(STATO.read_text()) if STATO.exists() else {}
            if locale.get("id") != p["id"] or locale.get("snapshot") != p["snapshot"]:
                ripristina(p)
            if not p["pronto"]:
                piano("ripristinato", snapshot=p["snapshot"])
            if p["fermo"]:
                ferma(processo)
                processo = None
            elif processo is None or processo.poll() is not None:
                processo = subprocess.Popen(["bash", str(Path(__file__).with_name("inferenza.sh"))],
                                            start_new_session=True)
            if p["lavoro"]:
                snapshot = salva(p)
                piano("conferma", job=p["lavoro"]["id"], snapshot=snapshot)
        except Exception as errore:
            print("Archivio in attesa:", type(errore).__name__, flush=True)
            try:
                piano("errore")
            except Exception:
                pass
        time.sleep(15)


if __name__ == "__main__":
    esegui()
