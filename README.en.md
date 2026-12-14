# LiteIsland · 轻岛

**Keep today's tasks at the top of your Mac.**

Hover to see all P0 items due today or overdue, or the first two items if none are P0. Press Control + Option + I to capture an idea. Review completed work and choose what to keep in 成果. Click to open the full list, check something off and get back to work. On a display without a notch, a small progress ring takes its place.

[Download preview](https://github.com/zrj544979382-rgb/LiteIsland-mac/releases/tag/v0.6.0) · [Download 60-second demo · MP4 5.5 MB](https://raw.githubusercontent.com/zrj544979382-rgb/LiteIsland-mac/main/media/LiteIsland.mp4) · [中文](README.md)

![Opening LiteIsland and checking off the homepage copy task](media/action.gif)

Hover over a task and drag the six dots next to its priority to reorder tasks within the same level. Today and This Week share the order. Press Esc to cancel.

**v0.6.0 Preview** · Apple Silicon · macOS 26 · MIT · Chinese interface

Download both files from the release and run `shasum -a 256 -c LiteIsland-0.6.0-arm64.dmg.sha256` in the download folder. Open the verified DMG and drag LiteIsland into Applications. The preview is ad hoc signed and not notarized. macOS may block it. Run only one copy at a time. Optional daily update checks open a download link on request.

## LiteIsland in 60 seconds

Click the cover to download the demo. See how to open the panel, finish a task and find it again.

[![LiteIsland in 60 seconds · MP4 · 5.5 MB](media/cover.png)](https://raw.githubusercontent.com/zrj544979382-rgb/LiteIsland-mac/main/media/LiteIsland.mp4)

## What's left today?

Click a title to edit it. Click its priority to cycle between urgent (red), normal (yellow) and later (blue). The progress arc responds to the highest remaining priority. Today includes overdue tasks.

| Today | This week |
| --- | --- |
| ![Today](media/today.png) | ![This week](media/week.png) |

![The last three tasks go from pending to complete](media/finish.gif)

## Capture an idea. Find it again.

Keep notes in tabs and turn a note into a task. Press ⌘F to search titles and descriptions, including completed tasks.

| Quick notes | Search |
| --- | --- |
| ![Notes](media/notes.png) | ![Search results](media/search.png) |

## Review the week or year

The app computes your totals locally. The example shows six new tasks and three completions. Those nine changes are **three completed tasks**. The model's wording can be misleading. Use 核对记录 to check the underlying records.

| Local counts | Request preview |
| --- | --- |
| ![Activity this week](media/stats.png) | ![Preview before sending](media/request.png) |

AI is optional. Choose an OpenAI-compatible HTTPS endpoint or local Ollama. For manual reviews, only after confirmation does LiteIsland send totals and up to 20 recent changes including current titles, dates, priorities, actions and status. Descriptions, notes, clipboard contents and task IDs stay out of this request. Under 设置 → 灵感与成果, enter your own Base URL, model and API key, then select 保存配置. The macOS Keychain stores your key for reuse after relaunch. Select 忘记密钥 to remove it. Three optional features use this same connection independently: tags send up to 3,000 characters of a newly collected idea, greetings send a count and tone, and outcome suggestions send completed titles, counts and numbered positions. These are disabled by default. Remote providers may charge you.

## Use another display

When the panel is collapsed and unpinned, pause at the top center of the other display.

![Illustration of changing displays](media/displays.gif)

## Local data and shortcuts

Tasks, drafts, notes and events are stored locally. Clipboard history and one-way Feishu sync are opt-in. Back up the entire application data folder separately. Database snapshots retain the first snapshot for each of the last seven active dates. Restore into a new folder with the script and verify it before switching.

| Action | Shortcut |
| --- | --- |
| Toggle the panel | Control + Option + Space |
| Search | Command + F |
| Go back or collapse | Esc |

[Detailed guide in Chinese](GUIDE.md) · [Report a problem](https://github.com/zrj544979382-rgb/LiteIsland-mac/issues) · [MIT license](https://github.com/zrj544979382-rgb/LiteIsland-mac/blob/main/LICENSE)

Screens use native views from the public v0.2.0 code with fictional data. The backdrop, glass base, pointer and display layout are composited. Timing is compressed.
