#!/usr/bin/env python3
"""Send a text notification, optionally with a gallery of images, to the admin's Telegram chat."""

from __future__ import annotations

import argparse
import html
import http.client
import json
import mimetypes
import os
import pathlib
import socket
import sys
import time
import urllib.error
import urllib.request
import uuid
from typing import Any, NamedTuple, NoReturn

API = "https://api.telegram.org/bot{token}/{method}"
TOKEN = "ADMIN_TG_BOT_TOKEN"
CHAT = "ADMIN_TG_CHAT_ID"
TEXT_LIMIT = 4096
CAPTION_LIMIT = 1024
ALBUM_LIMIT = 10
MARKDOWN_SPECIAL = "_*[]()~`>#+-=|{}.!\\"
RETRY_ATTEMPTS = 3
RETRY_BASE_SECONDS = 5
RETRY_WAIT_LIMIT = 60
TIMEOUT = 60
RESULT_UNKNOWN = "the request can be complete, not sent again"
NO_RESPONSE = f"no response within {TIMEOUT}s, {RESULT_UNKNOWN}"


class Target(NamedTuple):
    chat: str
    parse_mode: str
    silent: bool


class Call(NamedTuple):
    method: str
    fields: dict[str, str]
    files: dict[str, pathlib.Path]


def fail(message: str) -> NoReturn:
    print(f"notify-admin: {message}", file=sys.stderr)
    sys.exit(1)


def read_file(path: str) -> str:
    try:
        return pathlib.Path(path).read_text(encoding="utf-8")
    except FileNotFoundError:
        fail(f"no such file: {path}")
    except OSError as error:
        fail(f"cannot read {path}: {error.strerror or error}")
    except UnicodeDecodeError as error:
        fail(f"{path} is not UTF-8 text: invalid byte at offset {error.start}")


def read_text(text: str | None, file: str | None, images: list[str], stdin: Any = sys.stdin) -> str:
    """Answer the text from exactly one source: the argument, --file, or piped stdin; images make it optional."""
    if text is not None and file:
        fail("text given both as argument and as --file")
    if text is not None:
        found = text
    elif file:
        found = read_file(file)
    elif not stdin.isatty():
        found = stdin.read()
    elif images:
        return ""
    else:
        fail("no text: pass it as an argument, --file or stdin")
    if not found.strip() and not images:
        fail("empty text")
    return found.strip()


def is_url(image: str) -> bool:
    return image.startswith(("http://", "https://"))


def read_images(images: list[str]) -> list[str]:
    for image in images:
        if not is_url(image) and not pathlib.Path(image).is_file():
            fail(f"no such image: {image}")
    return images


def token() -> str:
    found = os.environ.get(TOKEN, "")
    if not found:
        fail(f"{TOKEN} is unset")
    return found


def chat(given: str | None) -> str:
    found = given or os.environ.get(CHAT, "")
    if not found:
        fail(f"no chat: pass --chat or set {CHAT}")
    return found


def tag(parse_mode: str) -> str:
    """Answer the sending host in brackets, escaped for the parse mode that will carry it."""
    name = socket.gethostname().split(".")[0]
    marked = f"[{name}]"
    if parse_mode == "MarkdownV2":
        return "".join(f"\\{one}" if one in MARKDOWN_SPECIAL else one for one in marked)
    if parse_mode == "HTML":
        return html.escape(marked)
    return marked


def utf16_units(text: str) -> int:
    """Answer the length as Telegram counts it: in UTF-16 code units."""
    return len(text.encode("utf-16-le")) // 2


def fitting(text: str, limit: int) -> int:
    """Answer how many leading characters of the text fit in the limit of UTF-16 code units."""
    return len(text.encode("utf-16-le")[: 2 * limit].decode("utf-16-le", "ignore"))


def split(text: str, limit: int) -> list[str]:
    """Answer the text as chunks within the limit, broken at line boundaries where a line boundary fits."""
    chunks: list[str] = []
    rest = text
    while (fit := fitting(rest[:limit], limit)) < len(rest):
        cut = rest[:fit].rfind("\n")
        if cut <= 0:
            cut = fit
        head = rest[:cut].strip()
        if head:
            chunks.append(head)
        rest = rest[cut:].lstrip("\n")
    if rest.strip():
        chunks.append(rest.strip())
    return chunks


def common(target: Target) -> dict[str, str]:
    fields = {"chat_id": target.chat}
    if target.silent:
        fields["disable_notification"] = "true"
    return fields


def message_call(text: str, target: Target) -> Call:
    fields = common(target) | {"text": text}
    if target.parse_mode:
        fields["parse_mode"] = target.parse_mode
    return Call("sendMessage", fields, {})


def photo_call(image: str, caption: str, target: Target) -> Call:
    fields = common(target)
    files: dict[str, pathlib.Path] = {}
    if is_url(image):
        fields["photo"] = image
    else:
        files["photo"] = pathlib.Path(image)
    if caption:
        fields["caption"] = caption
        if target.parse_mode:
            fields["parse_mode"] = target.parse_mode
    return Call("sendPhoto", fields, files)


def group_call(images: list[str], caption: str, target: Target) -> Call:
    media: list[dict[str, str]] = []
    files: dict[str, pathlib.Path] = {}
    for image in images:
        item = {"type": "photo", "media": image}
        if not is_url(image):
            name = f"photo{len(files)}"
            files[name] = pathlib.Path(image)
            item["media"] = f"attach://{name}"
        media.append(item)
    if caption:
        media[0]["caption"] = caption
        if target.parse_mode:
            media[0]["parse_mode"] = target.parse_mode
    fields = common(target) | {"media": json.dumps(media, ensure_ascii=False)}
    return Call("sendMediaGroup", fields, files)


def image_calls(images: list[str], caption: str, target: Target) -> list[Call]:
    """Answer one call per album: sendMediaGroup takes 2-10 items, so a lone image goes through sendPhoto."""
    calls: list[Call] = []
    for at in range(0, len(images), ALBUM_LIMIT):
        batch = images[at : at + ALBUM_LIMIT]
        head = caption if at == 0 else ""
        single = len(batch) == 1
        calls.append(photo_call(batch[0], head, target) if single else group_call(batch, head, target))
    return calls


def plan(text: str, images: list[str], target: Target) -> list[Call]:
    """Answer the calls the notification takes; text too long for a caption follows the images as its own message."""
    body = f"{tag(target.parse_mode)} {text}".rstrip()
    chunks = [body] if target.parse_mode else split(body, TEXT_LIMIT)
    messages = [message_call(chunk, target) for chunk in chunks]
    if not images:
        return messages
    caption = body if utf16_units(body) <= CAPTION_LIMIT else ""
    return image_calls(images, caption, target) + ([] if caption else messages)


def encode(fields: dict[str, str], files: dict[str, pathlib.Path]) -> tuple[bytes, str]:
    boundary = uuid.uuid4().hex
    body = bytearray()
    for name, value in fields.items():
        body += f'--{boundary}\r\nContent-Disposition: form-data; name="{name}"\r\n\r\n'.encode()
        body += value.encode() + b"\r\n"
    for name, path in files.items():
        kind = mimetypes.guess_type(path.name)[0] or "application/octet-stream"
        body += (
            f"--{boundary}\r\n"
            f'Content-Disposition: form-data; name="{name}"; filename="{path.name}"\r\n'
            f"Content-Type: {kind}\r\n\r\n"
        ).encode()
        body += path.read_bytes() + b"\r\n"
    body += f"--{boundary}--\r\n".encode()
    return bytes(body), f"multipart/form-data; boundary={boundary}"


def message_of(detail: str) -> str:
    try:
        return str(json.loads(detail)["description"])
    except (json.JSONDecodeError, KeyError, TypeError):
        return detail[:300]


def pause(error: urllib.error.HTTPError, detail: str, attempt: int) -> int:
    after = error.headers.get("Retry-After", "") if error.headers else ""
    if after.isdigit():
        return int(after)
    try:
        return int(json.loads(detail)["parameters"]["retry_after"])
    except (json.JSONDecodeError, KeyError, TypeError, ValueError):
        return RETRY_BASE_SECONDS * 2**attempt


def call(method: str, body: bytes, kind: str, key: str) -> Any:
    url = API.format(token=key, method=method)
    headers = {"Content-Type": kind}
    for attempt in range(RETRY_ATTEMPTS):
        request = urllib.request.Request(url, data=body, headers=headers, method="POST")
        try:
            with urllib.request.urlopen(request, timeout=TIMEOUT) as response:
                return json.load(response)
        except urllib.error.HTTPError as error:
            with error:
                detail = error.read().decode(errors="replace").strip()
                transient = error.code == 429 or 500 <= error.code < 600
                if attempt == RETRY_ATTEMPTS - 1 or not transient:
                    raise RuntimeError(f"{error.code} {message_of(detail)}") from None
                wait = pause(error, detail, attempt)
                if wait > RETRY_WAIT_LIMIT:
                    raise RuntimeError(
                        f"{error.code} {message_of(detail)}, the server asks to wait {wait}s, over {RETRY_WAIT_LIMIT}s"
                    ) from None
        except urllib.error.URLError as error:
            if attempt == RETRY_ATTEMPTS - 1:
                raise RuntimeError(str(error.reason)) from None
            wait = RETRY_BASE_SECONDS * 2**attempt
        except TimeoutError:
            raise RuntimeError(NO_RESPONSE) from None
        except (OSError, http.client.HTTPException, ValueError) as error:
            raise RuntimeError(f"bad response: {error}, {RESULT_UNKNOWN}") from None
        print(f"transient error, retrying in {wait}s", file=sys.stderr)
        time.sleep(wait)
    raise RuntimeError(f"exhausted {RETRY_ATTEMPTS} attempts")


def sent(response: dict[str, Any]) -> list[int]:
    """Answer the ids the call produced, refusing an error the API tucked into a 200."""
    if not response.get("ok"):
        fail(message_of(json.dumps(response)))
    result = response.get("result")
    if isinstance(result, list):
        return [item.get("message_id", 0) for item in result]
    return [(result or {}).get("message_id", 0)]


def described(one: Call) -> dict[str, Any]:
    files = {name: f"{path} ({path.stat().st_size} bytes)" for name, path in one.files.items()}
    return {"method": one.method, "fields": one.fields, "files": files}


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("text", nargs="?")
    parser.add_argument("--file")
    parser.add_argument("--image", action="append", default=[])
    parser.add_argument("--parse-mode", choices=["HTML", "MarkdownV2"])
    parser.add_argument("--chat")
    parser.add_argument("--silent", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    arguments = parser.parse_args()

    images = read_images(arguments.image)
    text = read_text(arguments.text, arguments.file, images)
    target = Target(chat(arguments.chat), arguments.parse_mode or "", arguments.silent)
    calls = plan(text, images, target)

    if arguments.dry_run:
        print(json.dumps([described(one) for one in calls], ensure_ascii=False, indent=2))
        return

    key = token()
    count = 0
    for one in calls:
        body, kind = encode(one.fields, one.files)
        try:
            response = call(one.method, body, kind, key)
        except RuntimeError as error:
            fail(f"{one.method}: {error}")
        for message_id in sent(response):
            print(f"sent {message_id}")
            count += 1
    print(f"chat {target.chat}, messages {count}, images {len(images)}", file=sys.stderr)


if __name__ == "__main__":
    main()
