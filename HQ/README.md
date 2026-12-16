# HQ

One Mac app for your whole life and work. Phase 1 replaces Todoist: tasks, projects and worlds, quick add in plain words, repeat rules, reminders, and a calm Today screen.

Everything is stored on your Mac. There is no HQ account and no HQ server. Jarvis (below) is the only part that goes online, and only when you ask it something.

## Jarvis

Claude, built into the bar on Home. Type a question or a request instead of a task:

- "What's my week like?", "What's due before Friday?", "What did I finish today?"
- "Move everything in Chase to tomorrow", "Push the invoice to Monday at 10am and make it P1"
- **Brief me** (or ⇧⌘B) for a short rundown of the day: events, top tasks, deadlines.

The bar guesses whether you are adding a task or asking (questions, "brief me", "move everything…"); **Tab** or the Add/Ask button switches, and **⌘J** opens it ready to ask. Jarvis reads and changes your tasks, reads your calendar (never changes it), and can't delete anything. After it changes tasks, **Undo changes** puts everything back.

Setup: make an API key in the Anthropic Console (console.anthropic.com → API Keys) and paste it into **Settings → Jarvis**. It is kept in your Mac's Keychain. Questions are billed to that Anthropic account; each one sends the tasks and events Jarvis looks up to Anthropic to answer it.

## What's in phase 1

- **Five worlds**, each with its own colour: Chase, Content & Personal Brand, Client Work, Finance & Life Admin, Life Planning. Each holds projects, and each project holds sections and tasks.
- **Quick add from any app** with **⌥ Space** (you can change it in Settings). Type plain words, for example `invoice brand deal fri 3pm p1 #Chase/Deals @admin every month`. Chips under the box show what HQ understood before you press Return.
- **Today**: today's top 3 (pin them with ☆), overdue tasks with "Reschedule all", today's running list (or grouped by world), and a small stats card.
- **Upcoming**: the next 14 days. Drag a task onto another day to move it.
- **Projects** as a **list** or a **board**, where each section is a column and you drag cards between them.
- **Repeat rules** such as every day, every weekday, every mon, thu, every 2 weeks, every month on the last day, every 2nd monday, every year on 20 dec, and every! 3 days (counted from when you finish).
- **Reminders**: a Mac notification at the time of each timed task, plus a morning summary.
- **Subtasks, comments, labels and priorities** (P1 to P4).
- **Completed** list with Undo.
- **One-time Todoist import**: projects, sub-projects, sections, tasks, subtasks, priorities, dates, repeat rules, labels, comments and the last 12 months of completed tasks. You choose a world for each project. Todoist itself is not changed.

## Words quick add understands

| You type | It means |
| --- | --- |
| `today`, `tmr`, `fri`, `next mon`, `next week`, `this weekend`, `in 3 days` | Date |
| `20 dec`, `dec 20`, `20/12` (day first), `2027-01-05` | Date |
| `3pm`, `3:30pm`, `15:00`, `at 9 am`, `noon` | Time |
| `every day`, `every mon, wed`, `every other week`, `every 15th`, `every last fri`, `daily`, `monthly` | Repeat rule |
| `p1` … `p4` | Priority |
| `#Chase`, `#Chase/Deals`, `#Deals/To pitch` | World, project and section. A new project name under a world is created for you |
| `@admin` | Label |

## Install

1. Open the latest run under **Actions → HQ** and download the **HQ** artifact.
2. Unzip it, open `HQ.dmg`, and drag HQ into Applications.
3. The app is not notarized by Apple, so the first launch is blocked. Open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**.
4. Allow notifications when asked, so reminders work.

Requires macOS 14 or later.

## Moving from Todoist

1. Open **Import from Todoist** (bottom of the sidebar).
2. In Todoist, go to **Settings → Integrations → Developer** and copy your API token. Paste it into HQ. It is stored in your Mac's Keychain.
3. Check which world each project goes to, then click **Import**. Running the import again only adds tasks that are new.

## Your data

- Saved in `~/Library/Application Support/HQ/hq.json`. A dated copy goes into `Backups` once a day, and the last 14 are kept.
- If that file ever can't be read, HQ says so and doesn't save over it.

## Build it yourself

```sh
swift test                 # core tests (also run on Linux)
./scripts/build-app.sh     # creates dist/HQ.app, .zip and .dmg
open dist/HQ.app --args -HQDemo YES   # try it with made-up data; your own data is not touched
```

## How it is put together

- `Sources/HQCore`: plain Foundation, unit tested. It holds the models, the quick add parser, repeat rules, task operations, saving, the Todoist import, and Jarvis's instructions, tools and request loop (`Jarvis.swift`).
- `Sources/HQApp`: the SwiftUI app, including the quick add panel, the global shortcut and notifications.
- `docs/PROMPT.md`: the full plan for every phase.

## Next phases

1. Google Calendar, Gmail, Notion and Obsidian.
2. Finance from bank CSVs.
3. Life Planning (goals and milestones) and the updates digest.
