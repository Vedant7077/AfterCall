import unittest, asyncio
from unittest.mock import patch
from datetime import datetime, timezone
from starlette.requests import Request
import main


class Api(unittest.TestCase):
    def send(self, data, kind="audio/mpeg"):
        async def receive():
            return {"type": "http.request", "body": data}

        req = Request(
            {"type": "http", "headers": [(b"content-type", kind.encode())]}, receive
        )
        return asyncio.run(main.notes(req, datetime.now(timezone.utc)))

    def test_validation(self):
        for data, kind, status in [
            (b"bad", "audio/mpeg", 400),
            (b"ID3", "text/plain", 415),
            (b"ID3" + bytes(main.LIMIT), "audio/mpeg", 413),
        ]:
            with self.assertRaises(main.HTTPException) as exc:
                self.send(data, kind)
            self.assertEqual(exc.exception.status_code, status)

    def test_mock(self):
        with (
            patch.dict(main.os.environ, GEMINI_API_KEY="test"),
            patch("urllib.request.urlopen") as api,
        ):
            note = dict(
                summary="Rescheduled",
                transcript="Friday",
                items=[
                    dict(
                        task="Send link",
                        owner="Waiting on",
                        due="Friday",
                        evidence="Friday",
                    )
                ],
            )
            api.return_value.__enter__.return_value.read.return_value = main.json.dumps(
                {
                    "candidates": [
                        {"content": {"parts": [{"text": main.json.dumps(note)}]}}
                    ]
                }
            )
            note["items"][0]["owner"] = "Review"
            self.assertEqual(
                self.send(b"ID3mock").model_dump(exclude_defaults=True), note
            )

    def test_missing_key(self):
        with (
            patch.dict(main.os.environ, clear=True),
            self.assertRaises(main.HTTPException) as exc,
        ):
            self.send(b"ID3mock")
        self.assertEqual(exc.exception.status_code, 503)


class Security(unittest.TestCase):
    def test_missing_secret(self):
        with (
            patch.dict(main.os.environ, VERCEL="1", clear=True),
            self.assertRaises(main.HTTPException) as e,
        ):
            main.authorize(None)
        self.assertEqual(e.exception.status_code, 503)

    def test_access(self):
        digest = main.hashlib.sha256(b"allowed").hexdigest()
        with patch.dict(main.os.environ, AFTERCALL_TOKEN_SHA256=digest):
            for token in [b"", b"Bearer invalid", b"Bearer allowed"]:
                req = Request({"type": "http", "headers": [(b"authorization", token)]})
                if token == b"Bearer allowed":
                    main.authorize(req)
                else:
                    with self.assertRaises(main.HTTPException) as e:
                        main.authorize(req)
                    self.assertEqual(e.exception.status_code, 401)


class Deadlines(unittest.TestCase):
    def test_clock(self):
        for phrase, expected in [
            ("Monday at 4 PM", "T16:00"),
            ("Tuesday shaam 4 baje", "T16:00"),
            ("12:15 AM", "T00:15"),
            ("Tuesday 4 baje", ""),
        ]:
            task = main.Item(
                task="Send quote",
                owner="Review",
                due="2026-12-21",
                evidence=phrase,
                uncertain_time="16:00",
            )
            notes = main.normalize(main.Notes(summary="", transcript="", items=[task]))
            self.assertEqual(notes.items[0].due, "2026-12-21" + expected)
