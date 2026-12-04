"""Private text-only Qwen4 route. The existing model never serves this route."""
import hmac
import json
import os
import urllib.error
import urllib.request
from fastapi import APIRouter, Header, Request
from fastapi.responses import JSONResponse, Response, StreamingResponse
from starlette.concurrency import run_in_threadpool

router = APIRouter()
UPSTREAM = "http://127.0.0.1:8086/v1/chat/completions"
MODEL = "Qwen4-35B-A3B"

def errore(status, messaggio):
    return JSONResponse({"errore": messaggio}, status_code=status)

def prepara(data):
    if not isinstance(data, dict) or data.get("personalita") != "surrexi2":
        raise ValueError()
    msgs = data.get("messages")
    if not isinstance(msgs, list) or not 1 <= len(msgs) <= 24:
        raise ValueError()
    puliti = []
    for m in msgs:
        if not isinstance(m, dict) or m.get("role") not in {"user", "assistant", "system"}:
            raise ValueError()
        if not isinstance(m.get("content"), str):
            raise ValueError()
        if m["role"] != "system":
            puliti.append({"role": m["role"], "content": m["content"]})
    if not puliti or puliti[-1]["role"] != "user" or not puliti[-1]["content"].strip():
        raise ValueError()
    if sum(len(m["content"].encode()) for m in puliti) > 9000:
        raise ValueError()
    n = data.get("max_tokens")
    return {
        "model": MODEL, "messages": [
            {"role": "system", "content": "Sei Surrexi 2.0, basata su Qwen4. Rispondi nella lingua dell'utente."}, *puliti
        ], "stream": data.get("stream") is True,
        "max_tokens": min(900, max(1, n)) if type(n) is int else 400,
        "chat_template_kwargs": {"enable_thinking": False},
    }

@router.post("/v1/surrexi2/completions")
async def chat_surrexi2(req: Request, x_surrexi2_token: str = Header(default="")):
    secret = os.environ.get("SURREXI2_TOKEN", "")
    if not secret:
        return errore(503, "Surrexi 2.0 non è attiva.")
    if not hmac.compare_digest(x_surrexi2_token.encode(), secret.encode()):
        return errore(403, "Accesso negato.")
    try:
        raw = bytearray()
        async for part in req.stream():
            raw.extend(part)
            if len(raw) > 16384:
                return errore(413, "Messaggio troppo lungo per Surrexi 2.0.")
        payload = prepara(json.loads(raw))
    except (ValueError, TypeError):
        return errore(400, "Surrexi 2.0 accetta solo testo. Se il messaggio è lungo, apri una nuova chat.")
    request = urllib.request.Request(UPSTREAM, data=json.dumps(payload).encode(),
                                    headers={"Content-Type": "application/json"}, method="POST")
    try:
        upstream = await run_in_threadpool(lambda: urllib.request.urlopen(request, timeout=55))
    except urllib.error.HTTPError as ex:
        ex.close()
        if ex.code == 400 or ex.code == 413:
            return errore(400, "Il testo supera il contesto di prova. Apri una nuova chat.")
        return errore(503, "Qwen4 non è pronto sul pod.")
    except OSError:
        return errore(503, "Qwen4 non è pronto sul pod.")
    headers = {"X-Surrexi-Personalita": "surrexi2", "Cache-Control": "no-store"}
    if payload["stream"] and upstream.headers.get_content_type() == "text/event-stream":
        def pezzi():
            try:
                yield from iter(upstream.readline, b"")
            finally:
                upstream.close()
        return StreamingResponse(pezzi(), media_type="text/event-stream", headers=headers,
                                 background=None)
    try:
        corpo = await run_in_threadpool(upstream.read)
        return Response(corpo, media_type="application/json", headers=headers)
    finally:
        upstream.close()
