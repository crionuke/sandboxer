#!/usr/bin/env python3
import contextlib
import importlib.util
import io
import json
import os
import pathlib
import sys
import tempfile
import unittest
import urllib.error
from typing import Any
from unittest import mock

SPEC = importlib.util.spec_from_file_location("notify", pathlib.Path(__file__).parents[1] / "kits/common/rootfs/etc/claude-code/.claude/skills/notify-admin/scripts/notify.py")
assert SPEC and SPEC.loader
notify = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(notify)

TEXT = "Сборка зелёная."
KEY = "123456:test-token"
WHERE = "-1001"
URL = "https://example.com/a.jpg"
HOST = "box1"
TAG = f"[{HOST}]"
TAGGED = f"{TAG} {TEXT}"


def hosted(name: str = HOST) -> Any:
    return mock.patch.object(notify.socket, "gethostname", return_value=name)


def image(name: str = "shot.png", size: int = 12) -> str:
    path = pathlib.Path(tempfile.mkdtemp()) / name
    path.write_bytes(b"x" * size)
    return str(path)


def reply(*ids: int) -> dict[str, Any]:
    result: Any = [{"message_id": one} for one in ids] if len(ids) > 1 else {"message_id": ids[0]}
    return {"ok": True, "result": result}


class Response:
    def __init__(self, payload: dict[str, Any]) -> None:
        self.payload = payload

    def read(self) -> bytes:
        return json.dumps(self.payload).encode()

    def __enter__(self) -> "Response":
        return self

    def __exit__(self, *_: Any) -> None:
        pass


def http_error(code: int, payload: dict[str, Any] | None = None, headers: dict[str, str] | None = None) -> Any:
    detail = payload or {"ok": False, "error_code": code, "description": f"Bad Request: error {code}"}
    body = io.BytesIO(json.dumps(detail).encode())
    return urllib.error.HTTPError("https://api.telegram.org/", code, "error", headers or {}, body)


class SlowResponse(Response):
    def read(self) -> bytes:
        raise TimeoutError("timed out")


class Stdin:
    def __init__(self, text: str = "", tty: bool = False) -> None:
        self.text, self.tty = text, tty

    def isatty(self) -> bool:
        return self.tty

    def read(self) -> str:
        return self.text


def failing(function: Any, *arguments: Any, **keywords: Any) -> str:
    """Run a call expected to exit and answer what it printed to stderr."""
    stderr = io.StringIO()
    with contextlib.redirect_stderr(stderr), unittest.TestCase().assertRaises(SystemExit):
        function(*arguments, **keywords)
    return stderr.getvalue().strip()


def parts(body: bytes, kind: str) -> dict[str, bytes]:
    """Answer the multipart body as a mapping of form-data name to raw part bytes, headers included."""
    boundary = kind.split("boundary=")[1].encode()
    found: dict[str, bytes] = {}
    for chunk in body.split(b"--" + boundary):
        marker = b'name="'
        if marker not in chunk:
            continue
        name = chunk.split(marker, 1)[1].split(b'"', 1)[0].decode()
        found[name] = chunk
    return found


def value_of(part: bytes) -> str:
    return part.split(b"\r\n\r\n", 1)[1].rsplit(b"\r\n", 1)[0].decode()


class ReadTextTest(unittest.TestCase):
    def test_argument(self) -> None:
        self.assertEqual(notify.read_text(TEXT, None, [], Stdin(tty=True)), TEXT)

    def test_file(self) -> None:
        path = pathlib.Path(tempfile.mkdtemp()) / "text.md"
        path.write_text(f"{TEXT}\n", encoding="utf-8")
        self.assertEqual(notify.read_text(None, str(path), [], Stdin(tty=True)), TEXT)

    def test_stdin(self) -> None:
        self.assertEqual(notify.read_text(None, None, [], Stdin(f"{TEXT}\n")), TEXT)

    def test_argument_and_file_conflict(self) -> None:
        self.assertIn("both as argument and as --file", failing(notify.read_text, TEXT, "x.md", [], Stdin()))

    def test_no_source(self) -> None:
        self.assertIn("no text", failing(notify.read_text, None, None, [], Stdin(tty=True)))

    def test_empty(self) -> None:
        self.assertIn("empty text", failing(notify.read_text, "  \n", None, [], Stdin(tty=True)))

    def test_images_make_text_optional(self) -> None:
        self.assertEqual(notify.read_text(None, None, [URL], Stdin(tty=True)), "")
        self.assertEqual(notify.read_text("  ", None, [URL], Stdin(tty=True)), "")

    def test_missing_file(self) -> None:
        self.assertIn("no such file", failing(notify.read_text, None, "/nowhere/text.md", [], Stdin(tty=True)))

    def test_unreadable_file_names_the_reason(self) -> None:
        folder = tempfile.mkdtemp()
        message = failing(notify.read_text, None, folder, [], Stdin(tty=True))
        self.assertIn(f"cannot read {folder}: Is a directory", message)

    def test_non_utf8_file(self) -> None:
        path = pathlib.Path(tempfile.mkdtemp()) / "text.md"
        path.write_bytes(b"ok \xff\xfe")
        message = failing(notify.read_text, None, str(path), [], Stdin(tty=True))
        self.assertEqual(message, f"notify-admin: {path} is not UTF-8 text: invalid byte at offset 3")


class ReadImagesTest(unittest.TestCase):
    def test_url_and_path_pass(self) -> None:
        local = image()
        self.assertEqual(notify.read_images([URL, local]), [URL, local])

    def test_missing_path_fails(self) -> None:
        self.assertIn("no such image: /nowhere/a.png", failing(notify.read_images, ["/nowhere/a.png"]))


class CredentialsTest(unittest.TestCase):
    def setUp(self) -> None:
        os.environ.pop(notify.TOKEN, None)
        os.environ.pop(notify.CHAT, None)

    def test_chat_unset(self) -> None:
        self.assertIn(f"pass --chat or set {notify.CHAT}", failing(notify.chat, None))

    def test_token_unset(self) -> None:
        self.assertIn(f"{notify.TOKEN} is unset", failing(notify.token))

    def test_token_set(self) -> None:
        os.environ[notify.TOKEN] = KEY
        self.addCleanup(os.environ.pop, notify.TOKEN, None)
        self.assertEqual(notify.token(), KEY)

    def test_chat_from_environment(self) -> None:
        os.environ[notify.CHAT] = WHERE
        self.addCleanup(os.environ.pop, notify.CHAT, None)
        self.assertEqual(notify.chat(None), WHERE)

    def test_chat_flag_wins(self) -> None:
        os.environ[notify.CHAT] = WHERE
        self.addCleanup(os.environ.pop, notify.CHAT, None)
        self.assertEqual(notify.chat("@channel"), "@channel")

    def test_chat_missing(self) -> None:
        self.assertIn(f"pass --chat or set {notify.CHAT}", failing(notify.chat, None))


class TagTest(unittest.TestCase):
    def tag(self, name: str, parse_mode: str = "") -> str:
        with hosted(name):
            return notify.tag(parse_mode)

    def test_bare_host(self) -> None:
        self.assertEqual(self.tag(HOST), TAG)

    def test_domain_is_dropped(self) -> None:
        self.assertEqual(self.tag(f"{HOST}.local"), TAG)

    def test_markdown_escapes_the_brackets_and_the_name(self) -> None:
        self.assertEqual(self.tag("box-1", "MarkdownV2"), "\\[box\\-1\\]")

    def test_html_escapes_the_name(self) -> None:
        self.assertEqual(self.tag("a&b", "HTML"), "[a&amp;b]")


class SplitTest(unittest.TestCase):
    def test_short_text_stays_whole(self) -> None:
        self.assertEqual(notify.split(TEXT, notify.TEXT_LIMIT), [TEXT])

    def test_breaks_at_line_boundary(self) -> None:
        text = "\n".join("line" * 30 for _ in range(10))
        chunks = notify.split(text, 200)
        self.assertGreater(len(chunks), 1)
        self.assertTrue(all(len(chunk) <= 200 for chunk in chunks))
        self.assertEqual("\n".join(chunks), text)

    def test_overlong_line_is_cut_hard(self) -> None:
        chunks = notify.split("a" * 25, 10)
        self.assertEqual(chunks, ["a" * 10, "a" * 10, "a" * 5])

    def test_empty(self) -> None:
        self.assertEqual(notify.split("", notify.TEXT_LIMIT), [])

    def test_emoji_count_as_two_utf16_units(self) -> None:
        chunks = notify.split("😀" * 15, 10)
        self.assertEqual(chunks, ["😀" * 5, "😀" * 5, "😀" * 5])


class PlanTest(unittest.TestCase):
    def setUp(self) -> None:
        patcher = hosted()
        patcher.start()
        self.addCleanup(patcher.stop)

    def plan(self, text: str, images: list[str], parse_mode: str = "", silent: bool = False) -> list[Any]:
        return notify.plan(text, images, notify.Target(WHERE, parse_mode, silent))

    def test_text_only(self) -> None:
        calls = self.plan(TEXT, [])
        self.assertEqual([one.method for one in calls], ["sendMessage"])
        self.assertEqual(calls[0].fields, {"chat_id": WHERE, "text": TAGGED})

    def test_long_text_splits_into_messages(self) -> None:
        calls = self.plan("a" * (notify.TEXT_LIMIT + 10), [])
        self.assertEqual([one.method for one in calls], ["sendMessage", "sendMessage"])

    def test_emoji_text_splits_within_the_utf16_limit(self) -> None:
        calls = self.plan("😀" * notify.TEXT_LIMIT, [])
        self.assertEqual(len(calls), 3)
        self.assertTrue(all(notify.utf16_units(one.fields["text"]) <= notify.TEXT_LIMIT for one in calls))

    def test_emoji_caption_over_the_utf16_limit_goes_as_a_message(self) -> None:
        calls = self.plan("😀" * (notify.CAPTION_LIMIT // 2), [URL, URL])
        self.assertEqual([one.method for one in calls], ["sendMediaGroup", "sendMessage"])

    def test_markup_is_not_split(self) -> None:
        calls = self.plan("a" * notify.TEXT_LIMIT, [], "HTML")
        self.assertEqual([one.method for one in calls], ["sendMessage"])

    def test_markup_that_fits_one_message_follows_the_album(self) -> None:
        calls = self.plan("a" * notify.CAPTION_LIMIT, [URL, URL], "MarkdownV2")
        self.assertEqual([one.method for one in calls], ["sendMediaGroup", "sendMessage"])
        self.assertEqual(calls[1].fields["parse_mode"], "MarkdownV2")

    def test_parse_mode_and_silent(self) -> None:
        fields = self.plan(TEXT, [], "HTML", True)[0].fields
        self.assertEqual(fields["parse_mode"], "HTML")
        self.assertEqual(fields["disable_notification"], "true")

    def test_one_image_goes_through_send_photo(self) -> None:
        calls = self.plan(TEXT, [image()])
        self.assertEqual([one.method for one in calls], ["sendPhoto"])
        self.assertEqual(calls[0].fields["caption"], TAGGED)
        self.assertEqual(list(calls[0].files), ["photo"])

    def test_url_image_stays_a_string(self) -> None:
        call = self.plan(TEXT, [URL])[0]
        self.assertEqual(call.fields["photo"], URL)
        self.assertEqual(call.files, {})

    def test_album_carries_caption_on_the_first_item(self) -> None:
        call = self.plan(TEXT, [image("a.png"), URL, image("c.png")])[0]
        self.assertEqual(call.method, "sendMediaGroup")
        media = json.loads(call.fields["media"])
        self.assertEqual([one["media"] for one in media], ["attach://photo0", URL, "attach://photo1"])
        self.assertEqual(media[0]["caption"], TAGGED)
        self.assertNotIn("caption", media[1])
        self.assertEqual(sorted(call.files), ["photo0", "photo1"])

    def test_album_parse_mode_rides_the_media_item(self) -> None:
        call = self.plan(TEXT, [URL, URL], "MarkdownV2")[0]
        media = json.loads(call.fields["media"])
        self.assertEqual(media[0]["parse_mode"], "MarkdownV2")
        self.assertNotIn("parse_mode", call.fields)

    def test_ten_images_are_one_album(self) -> None:
        self.assertEqual([one.method for one in self.plan(TEXT, [URL] * 10)], ["sendMediaGroup"])

    def test_eleventh_image_goes_alone_through_send_photo(self) -> None:
        calls = self.plan(TEXT, [URL] * 11)
        self.assertEqual([one.method for one in calls], ["sendMediaGroup", "sendPhoto"])
        self.assertEqual(json.loads(calls[0].fields["media"])[0]["caption"], TAGGED)
        self.assertNotIn("caption", calls[1].fields)

    def test_twenty_one_images_batch_by_ten(self) -> None:
        methods = [one.method for one in self.plan(TEXT, [URL] * 21)]
        self.assertEqual(methods, ["sendMediaGroup", "sendMediaGroup", "sendPhoto"])

    def test_long_text_follows_the_album_as_its_own_message(self) -> None:
        text = "a" * (notify.CAPTION_LIMIT + 1)
        calls = self.plan(text, [URL, URL])
        self.assertEqual([one.method for one in calls], ["sendMediaGroup", "sendMessage"])
        self.assertNotIn("caption", json.loads(calls[0].fields["media"])[0])
        self.assertEqual(calls[1].fields["text"], f"{TAG} {text}")

    def test_images_without_text_carry_the_tag_alone(self) -> None:
        calls = self.plan("", [URL, URL])
        self.assertEqual([one.method for one in calls], ["sendMediaGroup"])
        self.assertEqual(json.loads(calls[0].fields["media"])[0]["caption"], TAG)


class EncodeTest(unittest.TestCase):
    def test_fields_and_file_land_in_the_body(self) -> None:
        path = image("shot.png", 7)
        body, kind = notify.encode({"chat_id": WHERE, "caption": TEXT}, {"photo": pathlib.Path(path)})
        found = parts(body, kind)
        self.assertEqual(value_of(found["chat_id"]), WHERE)
        self.assertEqual(value_of(found["caption"]), TEXT)
        self.assertIn(b'filename="shot.png"', found["photo"])
        self.assertIn(b"Content-Type: image/png", found["photo"])
        self.assertIn(b"x" * 7, found["photo"])
        self.assertTrue(body.endswith(b"--\r\n"))

    def test_boundary_is_unique_per_call(self) -> None:
        first = notify.encode({"chat_id": WHERE}, {})[1]
        second = notify.encode({"chat_id": WHERE}, {})[1]
        self.assertNotEqual(first, second)


class CallTest(unittest.TestCase):
    def setUp(self) -> None:
        self.sleeps: list[int] = []
        self.patch(mock.patch.object(notify.time, "sleep", self.sleeps.append))
        self.patch(contextlib.redirect_stderr(io.StringIO()))

    def patch(self, patcher: Any) -> None:
        patcher.__enter__()
        self.addCleanup(patcher.__exit__, None, None, None)

    def call(self, *outcomes: Any) -> tuple[Any, list[Any]]:
        requests: list[Any] = []
        queue = list(outcomes)

        def urlopen(request: Any, timeout: int) -> Any:
            requests.append(request)
            outcome = queue.pop(0)
            if isinstance(outcome, Exception):
                raise outcome
            return outcome if isinstance(outcome, Response) else Response(outcome)

        with mock.patch.object(notify.urllib.request, "urlopen", urlopen):
            result = notify.call("sendMessage", b"body", "multipart/form-data; boundary=b", KEY)
        return result, requests

    def test_success_hides_the_token_in_the_url(self) -> None:
        result, requests = self.call(reply(7))
        self.assertEqual(result, reply(7))
        self.assertEqual(requests[0].full_url, f"https://api.telegram.org/bot{KEY}/sendMessage")
        self.assertEqual(requests[0].data, b"body")

    def test_client_error_fails_at_once_with_the_description(self) -> None:
        with self.assertRaises(RuntimeError) as caught:
            self.call(http_error(400, {"ok": False, "error_code": 400, "description": "chat not found"}))
        self.assertEqual(str(caught.exception), "400 chat not found")
        self.assertEqual(self.sleeps, [])

    def test_rate_limit_honours_retry_after_header(self) -> None:
        result, requests = self.call(http_error(429, headers={"Retry-After": "7"}), reply(7))
        self.assertEqual(result, reply(7))
        self.assertEqual(len(requests), 2)
        self.assertEqual(self.sleeps, [7])

    def test_rate_limit_honours_retry_after_parameter(self) -> None:
        detail = {"ok": False, "error_code": 429, "description": "Too Many Requests", "parameters": {"retry_after": 3}}
        self.call(http_error(429, detail), reply(7))
        self.assertEqual(self.sleeps, [3])

    def test_server_error_exhausts(self) -> None:
        with self.assertRaises(RuntimeError) as caught:
            self.call(*[http_error(502) for _ in range(notify.RETRY_ATTEMPTS)])
        self.assertEqual(str(caught.exception), "502 Bad Request: error 502")
        self.assertEqual(self.sleeps, [5, 10])

    def test_long_retry_after_fails_without_waiting(self) -> None:
        with self.assertRaises(RuntimeError) as caught:
            self.call(http_error(429, headers={"Retry-After": "3600"}))
        self.assertIn(f"the server asks to wait 3600s, over {notify.RETRY_WAIT_LIMIT}s", str(caught.exception))
        self.assertEqual(self.sleeps, [])

    def test_slow_body_fails_without_retry(self) -> None:
        with self.assertRaises(RuntimeError) as caught:
            self.call(SlowResponse({}), reply(7))
        self.assertEqual(str(caught.exception), notify.NO_RESPONSE)
        self.assertEqual(self.sleeps, [])

    def test_a_timeout_before_the_request_is_sent_retries(self) -> None:
        self.call(urllib.error.URLError(TimeoutError("timed out")), reply(7))
        self.assertEqual(self.sleeps, [notify.RETRY_BASE_SECONDS])

    def test_a_body_that_is_not_json_fails_without_retry(self) -> None:
        with self.assertRaises(RuntimeError) as caught:
            self.call(json.JSONDecodeError("Expecting value", "<html>", 0), reply(7))
        self.assertIn("bad response: Expecting value", str(caught.exception))
        self.assertIn(notify.RESULT_UNKNOWN, str(caught.exception))
        self.assertEqual(self.sleeps, [])

    def test_network_error_retries(self) -> None:
        result, _ = self.call(urllib.error.URLError("unreachable"), reply(7))
        self.assertEqual(result, reply(7))
        self.assertEqual(self.sleeps, [5])


class SentTest(unittest.TestCase):
    def test_single_message(self) -> None:
        self.assertEqual(notify.sent(reply(7)), [7])

    def test_album(self) -> None:
        self.assertEqual(notify.sent(reply(7, 8, 9)), [7, 8, 9])

    def test_error_inside_a_200(self) -> None:
        payload = {"ok": False, "description": "have no rights to send a message"}
        self.assertIn("have no rights", failing(notify.sent, payload))


class MainTest(unittest.TestCase):
    def setUp(self) -> None:
        os.environ[notify.CHAT] = WHERE
        self.addCleanup(os.environ.pop, notify.CHAT, None)
        patcher = hosted()
        patcher.start()
        self.addCleanup(patcher.stop)

    def run_main(self, *argv: str) -> tuple[str, str]:
        stdout, stderr = io.StringIO(), io.StringIO()
        with mock.patch.object(sys, "argv", ["notify.py", *argv]), contextlib.redirect_stdout(stdout):
            with contextlib.redirect_stderr(stderr):
                notify.main()
        return stdout.getvalue(), stderr.getvalue()

    def test_dry_run_describes_calls_without_network_or_token(self) -> None:
        os.environ.pop(notify.TOKEN, None)
        path = image("shot.png", 7)
        with mock.patch.object(notify.urllib.request, "urlopen", side_effect=AssertionError("network")):
            stdout, _ = self.run_main(TEXT, "--image", path, "--dry-run")
        described = json.loads(stdout)
        self.assertEqual([one["method"] for one in described], ["sendPhoto"])
        self.assertEqual(described[0]["fields"]["caption"], TAGGED)
        self.assertEqual(described[0]["files"], {"photo": f"{path} (7 bytes)"})

    def test_prints_every_message_id_and_a_summary(self) -> None:
        os.environ[notify.TOKEN] = KEY
        self.addCleanup(os.environ.pop, notify.TOKEN, None)
        with mock.patch.object(notify.urllib.request, "urlopen", return_value=Response(reply(7, 8))):
            stdout, stderr = self.run_main(TEXT, "--image", URL, "--image", URL)
        self.assertEqual(stdout, "sent 7\nsent 8\n")
        self.assertEqual(stderr, f"chat {WHERE}, messages 2, images 2\n")

    def test_failure_keeps_what_already_went_out(self) -> None:
        os.environ[notify.TOKEN] = KEY
        self.addCleanup(os.environ.pop, notify.TOKEN, None)
        outcomes: list[Any] = [Response(reply(7)), http_error(400)]

        def urlopen(request: Any, timeout: int) -> Any:
            outcome = outcomes.pop(0)
            if isinstance(outcome, Exception):
                raise outcome
            return outcome

        stdout = io.StringIO()
        argv = ["notify.py", "a" * (notify.TEXT_LIMIT + 10)]
        with mock.patch.object(notify.urllib.request, "urlopen", urlopen), mock.patch.object(sys, "argv", argv):
            with contextlib.redirect_stdout(stdout):
                self.assertIn("sendMessage: 400", failing(notify.main))
        self.assertEqual(stdout.getvalue(), "sent 7\n")


if __name__ == "__main__":
    unittest.main()
