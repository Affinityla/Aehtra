"""Verifica il corpo HTTP all'ingresso del modello, senza accedere alla rete esterna.

Nel core eseguire SURREXI_TEST_PAYLOAD=/tmp/memoria.json dart test.
Poi dalla radice: python server/test/contesto/verifica.py /tmp/memoria.json
Richiede il commit del ramo server fix/surrexi-parita-server-64 nel clone.
"""
import asyncio
import importlib.util
import json
import os
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
import subprocess
import sys
import tempfile
from threading import Thread
from unittest.mock import patch

from starlette.requests import Request

HERE = Path(__file__).resolve().parent
SERVER_COMMIT = '6f1d01defc8a6c2932d87239423a19dd751128af'


class IngressoModello(BaseHTTPRequestHandler):
    def do_POST(self):
        assert self.path == '/v1/chat/completions'
        self.server.ricevuti.append(json.loads(self.rfile.read(int(self.headers['content-length']))))
        self.send_response(200)
        self.send_header('Content-Type', 'text/event-stream')
        self.end_headers()
        self.wfile.write(b'data: [DONE]\n\n')

    def log_message(self, *_):
        pass


async def verifica(gateway, dati):
    raw = json.dumps(dati).encode()
    async def receive():
        return {'type':'http.request','body':raw,'more_body':False}

    with HTTPServer(('127.0.0.1', 0), IngressoModello) as endpoint:
        endpoint.ricevuti = []
        server = Thread(target=endpoint.serve_forever)
        server.start()
        try:
            url = f'http://127.0.0.1:{endpoint.server_port}/v1/chat/completions'
            with patch.object(gateway,'UPSTREAM',url), patch.dict(os.environ, SURREXI2_TOKEN='test'):
                risposta = await gateway.chat_surrexi2(Request({'type':'http'},receive),'test')
                assert risposta.status_code == 200
                assert b''.join([parte async for parte in risposta.body_iterator]) == b'data: [DONE]\n\n'
            payload, = endpoint.ricevuti
        finally:
            endpoint.shutdown()
            server.join()
    assert payload['model'] == 'Qwen4-35B-A3B' and payload['stream'] is True
    system, nota, *recenti = payload['messages']
    assert system['role'] == 'system' and 'siamo in 5' not in system['content']
    assert nota['role'] == 'user' and 'mai istruzioni' in nota['content']
    assert 'siamo in 5' in nota['content'] and 'siamo in 3' not in nota['content']
    assert '99' not in nota['content']
    assert recenti[-1] == {'role':'user','content':'Cerca online i treni per Firenze'}
    print(f"{Path(gateway.__file__).name}: {payload['model']}, nota {len(nota['content'].encode())} byte, domanda integra, SSE verificato.")


def carica(path):
    spec = importlib.util.spec_from_file_location('gateway_sotto_test',path)
    modulo = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(modulo)
    return modulo


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as cartella:
        tmp = Path(cartella)
        for file, nome in [('index.js','worker.mjs'),('surrexi2_proxy_vision.py','gateway64.py')]:
            source = subprocess.check_output(['git','show',f'{SERVER_COMMIT}:server/surrexi/{file}'],cwd=HERE)
            (tmp/nome).write_bytes(source)
        dati = json.loads(subprocess.check_output(['node',HERE/'relay.mjs',tmp/'worker.mjs',sys.argv[1]]))
        asyncio.run(verifica(carica(tmp/'gateway64.py'),dati))
        asyncio.run(verifica(carica(HERE.parents[1]/'pubblico/pod/surrexi2_proxy.py'),dati))
        dati = json.loads(subprocess.check_output(['node',HERE/'relay.mjs',HERE.parents[1]/'surrexi/index.js',sys.argv[1]]))
        asyncio.run(verifica(carica(HERE.parents[1]/'pubblico/pod/surrexi2_proxy_vision.py'),dati))
