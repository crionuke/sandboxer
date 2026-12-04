---
name: notify-admin
description: "Sends one notification to the admin's Telegram chat: a text, or images with a caption. Invoked as
  /notify-admin <text> [--image <path|url>]…, /notify-admin --file <path>, or with the text piped in. Use also when the
  user asks to notify or message the admin, «отправь в телеграм», «пришли уведомление», «скинь картинки в телеграм»,
  and when a long task must announce that it is finished."
---

# notify-admin

The script reads the text and sends it. The agent names the source of the text and the images, and relays what the
script printed.

## Credentials

The script reads the bot token from `ADMIN_TG_BOT_TOKEN` and the recipient from `ADMIN_TG_CHAT_ID`. `run.sh`
sets the two variables from the environment of the host. Without them, the script stops before it sends.
`--chat <id|@username>` sets a different recipient for one run.

## Input

The text comes from one source per run:

- a string argument, for a short one-line notification;
- `--file <path>`, for a long or multi-line text or a report file;
- stdin, when the text is already in a pipeline: `cat <file> | python3 … notify.py`.

Text and `--file` together stop the script. With images the text is optional and becomes their caption. Without
images the script needs a text.

Each message starts with the short hostname of the sending machine in brackets, for example `[box1]`.

Options:

- `--image <path|url>`, once per image. The images arrive in the given order.
- `--parse-mode HTML` or `--parse-mode MarkdownV2` applies the markup. Without it the script sends the text as typed.
  With a parse mode, the script does not split the text, because a split can break the markup. Telegram refuses a
  text that is longer than one message.
- `--silent` sends the message without a sound.
- `--dry-run` prints the calls and does not send them. It needs no token. Run it only when the user asks for it.

## Images

Attach an image when it shows the result better than the text. For example:

- a screenshot of a UI, a page or a game after the change;
- a chart, a diagram or a generated picture that the task made.

Rules:

- Use only the files that this session saved: the paths that it gave to the browser MCP or to a tool. Other sessions
  save to the same folders.
- Use an image of the final result.
- Send at most 3 images.
- Do not attach an image to a notification about a failure, a log or a text-only change.
- Do not make a new screenshot only for the notification.
- Do not attach an image that shows a secret.
- Do not attach a full-page screenshot of a long page: Telegram refuses an image with a long side. Use a screenshot of
  the viewport.
- If the script stops because of an image, send the notification again without the images.

## Flow

1. Identify the recipient, the source of the text (section Input) and the images (section Images).
2. Run one of:

   ```
   python3 "${CLAUDE_SKILL_DIR}/scripts/notify.py" "<text>"
   python3 "${CLAUDE_SKILL_DIR}/scripts/notify.py" --file <path> [--parse-mode HTML]
   python3 "${CLAUDE_SKILL_DIR}/scripts/notify.py" "<caption>" --image <path> --image <url>
   ```

   Set the Bash timeout to 600000 ms. One Telegram call can take 5 minutes: 3 attempts and 2 pauses of 60 s each.
   When the script prints `the request can be complete`, Telegram possibly sent the message. Tell the user. Do not
   run the script again.

   The script prints `sent <message_id>` per message to stdout, and one line to stderr: the chat, the message count
   and the image count.
3. Report (section Report).

## Report

The last line of the reply is exactly one of:

- `sent — <n> messages, <m> images`
- `not sent — <reason on one line>`
