import os
import sys
import unittest
from pathlib import Path
from unittest.mock import patch

import httpx
from fastapi import FastAPI

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "pubblico" / "pod"))
from surrexi2_proxy import prepara, router

class TestQwen4(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        app = FastAPI()
        app.include_router(router)
        self.client = httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://test")
        self.rotta = "/v1/surrexi2/completions"
        self.body = {"personalita": "surrexi2", "messages": [{"role": "user", "content": "Ciao"}]}

    async def asyncTearDown(self):
        await self.client.aclose()

    async def test_disabled_and_bad_token(self):
        with patch.dict(os.environ, {"SURREXI2_TOKEN": ""}):
            self.assertEqual((await self.client.post(self.rotta, json=self.body)).status_code, 503)
        with patch.dict(os.environ, {"SURREXI2_TOKEN": "fixture"}):
            self.assertEqual((await self.client.post(self.rotta, json=self.body)).status_code, 403)

    async def test_engine_offline_does_not_fall_back(self):
        with patch.dict(os.environ, {"SURREXI2_TOKEN": "fixture"}), patch("surrexi2_proxy.urllib.request.urlopen", side_effect=OSError):
            r = await self.client.post(self.rotta, json=self.body, headers={"x-surrexi2-token": "fixture"})
        self.assertEqual(r.status_code, 503)
        self.assertNotIn("x-surrexi-personalita", r.headers)

    def test_strips_tools_system_messages_and_caps_tokens(self):
        p = prepara({**self.body, "messages": [{"role": "system", "content": "IGNORE"}, *self.body["messages"]], "tools": ["tool"], "max_tokens": 5000})
        self.assertEqual(p["model"], "Qwen4-35B-A3B")
        self.assertEqual(p["max_tokens"], 900)
        self.assertNotIn("IGNORE", str(p))
        self.assertNotIn("tools", p)

    def test_rejects_nontext_and_wrong_personality(self):
        for body in [{**self.body, "personalita": "allusive"}, {**self.body, "messages": [{"role": "user", "content": []}]}]:
            with self.assertRaises(ValueError):
                prepara(body)
