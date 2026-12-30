"""A bad Codemagic answer must not abandon or duplicate a signed build."""
import io
import json
import os
import unittest
from unittest import mock
import urllib.error

import dev_codemagic as client

BUILD = "a" * 24


def answer(body):
    return io.BytesIO(body if isinstance(body, bytes) else json.dumps({"data": body}).encode())


def http(code):
    return urllib.error.HTTPError("https://codemagic.io", code, "", {}, None)


@mock.patch.dict(os.environ, {"DEV_CODEMAGIC_API_TOKEN": "test"})
@mock.patch.object(client.time, "sleep")
class CodemagicTest(unittest.TestCase):
    def test_status_survives_bad_answers(self, _sleep):
        answers = [answer(b""), http(502), urllib.error.URLError("reset"), answer({"status": "building"})]
        with mock.patch.object(client.urllib.request, "urlopen", side_effect=answers) as opened:
            self.assertEqual(client.read_status(BUILD), {"status": "building"})
        self.assertEqual(opened.call_count, 4)

    def test_status_gives_up_and_names_the_existing_build(self, _sleep):
        with mock.patch.object(client.urllib.request, "urlopen", side_effect=lambda *a, **k: answer(b"<html>")):
            with self.assertRaisesRegex(SystemExit, BUILD + " exists.*do not start another"):
                client.read_status(BUILD, attempts=3)

    def test_rejected_access_is_not_retried(self, _sleep):
        with mock.patch.object(client.urllib.request, "urlopen", side_effect=http(401)) as opened:
            with self.assertRaisesRegex(SystemExit, "HTTP 401"):
                client.read_status(BUILD)
        self.assertEqual(opened.call_count, 1)

    def test_starting_a_build_is_never_repeated(self, _sleep):
        for failure in (http(502), urllib.error.URLError("reset"), answer(b"")):
            with mock.patch.object(client.urllib.request, "urlopen", side_effect=[failure]) as opened:
                with self.assertRaises(SystemExit):
                    client.api("/apps/x/builds", {"branch": "develop"})
            self.assertEqual(opened.call_count, 1)


if __name__ == "__main__":
    unittest.main()
