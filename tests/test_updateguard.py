#!/usr/bin/env python3
"""Regression tests for Update Guard (app_router HTTP 403 + supercharge guarded_update)."""
import asyncio
import json
import os
import shutil
import sys
import tempfile
import unittest

TMP = tempfile.mkdtemp(prefix="test-updguard-")
os.environ["AI_CONSOLE_STATE"] = os.path.join(TMP, "ai-state")

KIT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(KIT, "umbrel-studio"))

import ai_console  # noqa: E402
import app_router  # noqa: E402
import supercharge  # noqa: E402


class TestUpdateGuard(unittest.TestCase):
    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(TMP, ignore_errors=True)

    def test_router_blocks_direct_apps_update_http(self):
        async def run():
            out_buf = bytearray()

            class FakeWriter:
                def write(self, data):
                    out_buf.extend(data)

                async def drain(self):
                    pass

                def get_extra_info(self, k):
                    return ("127.0.0.1", 12345)

            class FakeReader:
                async def read(self, n=-1):
                    return b""

            head = b"POST /trpc/apps.update HTTP/1.1\r\nHost: harrbor.com\r\nContent-Length: 0\r\n\r\n"
            again = await app_router._one(FakeReader(), FakeWriter(), head, True)
            self.assertFalse(again)
            raw = bytes(out_buf)
            h, _, b = raw.partition(b"\r\n\r\n")
            self.assertIn(b"403 Forbidden", h)
            payload = json.loads(b.decode())
            self.assertIn("update guard", payload["error"]["message"].lower())

        asyncio.run(run())

    def test_supercharge_guarded_update_refuses_when_off(self):
        ai_console.set_pin("84729103", old=None)
        ai_console.turn_off("test")
        res = supercharge.guarded_update({"appId": "immich"})
        self.assertTrue(res["isError"])
        self.assertIn("update guard", res["content"][0]["text"].lower())

        bad = supercharge.guarded_update({"appId": "../bad"})
        self.assertTrue(bad["isError"])


if __name__ == "__main__":
    unittest.main(verbosity=2)
