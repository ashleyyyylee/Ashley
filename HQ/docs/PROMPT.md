# Prompt: Build "HQ", my native Mac life command centre

_Phase 1 is built (see ../README.md). Notes from building it: tasks are stored in a JSON file in Application Support rather than SwiftData, so the core logic can be tested on Linux._

Build me **HQ**, a native macOS app that puts my whole life and work in one place. It is **one single app**: every world and feature lives inside it. It **replaces Todoist** as my task manager and **pulls everything else from the apps I already use**. It opens on a calm **Today** view. I'm a content creator and marketer: I work on Chase (a spin studio), my own personal brand, and client work (UGC ads, Content OS clients).

## Tech
- Swift 6, SwiftUI, macOS 15+, as a Swift package (same setup as my existing Mac cleaner app).
- Storage: SwiftData, all on this Mac. No backend server.
- Secrets (API keys, OAuth tokens) go in the Keychain only.
- Put the logic in a separate `HQCore` module with no SwiftUI, so it can be tested on Linux: the plain-words parser, recurring rules, CSV import, Todoist mapping and finance rules.
- Mac only for now, but keep the models sync-friendly so an iPhone app can be added later through iCloud.

## 1. Worlds
Each world has a colour, an icon, projects, sections and subtasks:
- **Chase**: classes, brand deals, partnerships, studio content
- **Content & Personal Brand**: ideas, scripts, posting
- **Client Work**: UGC ads, Content OS clients, leads, invoices
- **Finance & Life Admin**: bills, subscriptions, appointments, documents
- **Life Planning**: career, goals and milestones (see section 6)

## 2. Tasks (replaces Todoist)
- **Quick add in plain words** from a global hotkey anywhere on the Mac. Example: `invoice Chase brand deal fri 3pm p1 #Chase/Deals @admin every month`. It reads the date, time, repeat rule, priority (p1–p4), world/project and labels, and shows what it understood before saving.
- **Recurring tasks** (every day, weekday, 2nd Monday, every 3 months, and "after completion") and **reminders** as Mac notifications.
- **Rescheduling**: drag to a date; "postpone to tomorrow"; one action to reschedule all overdue tasks; Claude can suggest a new date (see section 8).
- **Views:**
  - **Today**: one running daily list with overdue tasks first, then today's, grouped by world.
  - **Upcoming**: the next 14 days.
  - **Per project**: switch between **list** and **kanban** (columns are the project's sections).
  - **Completed**: a log of finished tasks.
- **One-time Todoist import**: projects, sections, tasks, subtasks, labels, priorities, due dates, recurring rules and comments, through the Todoist API using my token. Show a preview and a summary when it's done (counts, and anything that couldn't be mapped). Once I confirm, Todoist is no longer used.

## 3. Today home screen
This is the default screen. Lots of space, one column, nothing crowded. From top to bottom:
1. The date, plus a 3-line **Claude morning brief**.
2. **Top 3 priorities**, which I pin.
3. **Schedule** from Google Calendar.
4. **Today's tasks**.
5. **Posting today**, from my Notion Content Schedule.
6. **Emails that need action**, from Gmail.
7. **Money alerts**: bills due and overdue invoices.

Hide any section that's empty.

## 4. Integrations (read-only unless stated)
- **Google Calendar** (OAuth): events in Today and Upcoming.
- **Gmail** (OAuth): threads that are starred or carry an "Action" label. **Turn an email into a task** in one click; the task links back to the email.
- **Notion** (integration token): my Content Schedule database. Show posts by date and status, and link a post to a task.
- **Obsidian**: I pick my vault folder. HQ reads and searches the markdown, links notes to projects, and opens a note in Obsidian through `obsidian://`.
- Each integration can be switched on and off in Settings and shows when it last synced. Refresh when the app opens and every 15 minutes.

## 5. Finance
- **Import bank CSVs**: I map the columns once per bank and HQ saves that as a preset. It removes duplicates when statements overlap.
- **Categorising**: my own rules first (e.g. "GRAB" → Transport), then Claude suggests a category for anything unmatched, and I approve the suggestions.
- Each transaction is tagged **business** (by world) or **personal**.
- **Monthly view**: income vs spending, top categories, and the trend over time.
- **Subscriptions**: found automatically from repeating charges, with the yearly cost shown.
- **Bills and invoices**: what's due, and who owes me and how much (sent / overdue / paid), with reminders.

## 6. Life Planning (career, goals and milestones)
- **Goals & milestones**: yearly and quarterly goals per world, each with milestones and a progress bar. Tasks can be linked to a goal.
- **Opportunities pipeline** (inside Life Planning): a kanban board for collabs, brand deals, speaking and job leads. Stages: Lead → Pitched → Negotiating → Won / Lost. Each card has value, contact, next step, due date and linked tasks.

## 7. Updates digest
A daily feed in two parts:
- **My apps**: new calendar invites, newly flagged emails, Notion posts whose status changed, newly overdue tasks, invoices that just went overdue.
- **Marketing world**: RSS and newsletter feeds I add, such as Instagram/Meta creator updates and marketing news.

Claude summarises each part into a short digest with links to the sources.

## 8. Claude built in
For briefs and planning, not a full chat.
- **Morning brief**.
- **Plan my day**: suggests an order and what to reschedule. I approve before anything changes.
- **Weekly review**: done, slipped, goals progress, money summary.
- **Email → tasks**.
- **CSV category suggestions**.
- **Digest summaries**.

How it should work:
- Anthropic API with my key from the Keychain; use the latest Claude models.
- Claude **never changes data without my approval**.
- In Settings, a switch to keep finance data out of anything sent to Claude.

## 9. Design
Sleek and minimal, with a colour per world. It must have **lots of space and never feel cluttered**. Visual reference: Wispr Flow's desktop app (the look only, not its features): a quiet sidebar of icon + label rows, one large rounded panel for the page, soft bordered cards, small uppercase section labels, serif numbers for stats.
- Light and dark mode, SF Pro, generous padding, one main thing per screen.
- World colour appears only as small accents (a dot, tag or sidebar icon), never as a full background.
- Sidebar: Today, Upcoming, Inbox, Completed, Worlds (expandable), Finance, Digest, Settings.
- Keyboard first: ⌘K command palette, plus shortcuts for complete, reschedule and move.

## 10. Build in phases
Each phase is a working app before the next begins:
1. Tasks, worlds, quick add, recurring tasks and reminders, Today/Upcoming/kanban, and the Todoist import.
2. Google Calendar, Gmail, Notion, Obsidian.
3. Finance.
4. Life Planning and the Updates digest.
5. Claude features.

## 11. Checking your work
- Write unit tests in `HQCore`: the parser (dates, times, repeat rules, priorities, projects), recurring rules, CSV import and duplicate removal, and the Todoist mapping.
- These tests run on Linux in Docker with `swift test`.
- SwiftUI only compiles on macOS, so add a GitHub Actions macOS workflow that builds the app and captures screenshots of each main screen.
- At the end of each phase, show me the screenshots.

## Ask me before
- Adding any outside service or dependency beyond the ones above.
- Sending any personal or finance data anywhere except the APIs named here.
- Deleting or overwriting data during the Todoist import.
