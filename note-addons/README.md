# note-addons

The `note` branch of this fork is [Docmost](https://github.com/docmost/docmost)
exactly as upstream ships it, plus this one folder. Nothing outside
`note-addons/` is changed in git. The add-ons are applied when the image is
built, to a temporary copy of the source, so merging a newer Docmost into this
branch has nothing to conflict with.

`main` is left as an untouched mirror of upstream's `main`; GitHub's **Sync
fork** button keeps it current.

## Build

```bash
note-addons/build.sh --name "My notes"
note-addons/ee-slot-e2e/run.sh docmost-local:<version>-note-addons
```

`build.sh` exports the checked-out commit to a temporary folder, applies the
add-ons there and runs `docker build` on it with upstream's own Dockerfile. The
checkout itself is never modified, and only what is committed gets built.

| Option | Effect |
|---|---|
| `--name "My notes"` | Product name shown in the interface. Without it the name stays "Docmost". |
| `--tag repo:tag` | Image tag. Default `docmost-local:<version>-note-addons`. |
| `--with-templates` | Also install the templates API and the daily task pages (below). |
| `--keep` | Keep the prepared source tree and print where it is. |

`BUILD_NETWORK` sets docker build's `--network`. It defaults to `host`, which
also works on a machine where container forwarding is switched off; use
`BUILD_NETWORK=default` for docker's usual build network.

`ee-slot-e2e/run.sh` then starts the image against an empty, throwaway database
with no network at all and checks the add-ons over the real HTTP API. It exits
non-zero when something is off.

Point your compose file at the image, add `pull_policy: never` so Compose does
not look for it on a registry, and recreate the app container. Your data lives
in the Postgres and storage volumes, so changing the app image leaves it
untouched. Just never bring the stack down with `-v`.

## Updating to a newer Docmost

```bash
git fetch upstream --tags      # upstream = https://github.com/docmost/docmost.git
git checkout note
git merge v0.99.0              # the release you want
note-addons/build.sh --name "My notes"
note-addons/ee-slot-e2e/run.sh docmost-local:0.99.0-note-addons
```

The merge brings in upstream's files and leaves `note-addons/` alone. If
upstream has moved a line that an add-on relies on, `build.sh` stops before
`docker build` and prints the line it was looking for, so nothing is built from
a half-applied tree.

A newer Docmost usually brings database migrations. They run when the app
starts and the previous image will not start on a migrated database, so take a
backup before switching the image.

## What gets applied

| Add-on | Applied by | When |
|---|---|---|
| Numbered lists keep counting after an interruption | `apply.sh --list-numbering-only` | always |
| Word export, public-space colours, trash retention | `install-ee-slot.sh` | always |
| Product name | `rebrand.py` | with `--name` |
| Templates API, templates menu, daily task pages | `apply.sh` | with `--with-templates` |

## EE slot add-ons

`install-ee-slot.sh`, which `build.sh` always runs, adds three things without
editing a single upstream file.

A build from Docmost's public source has an empty folder at
`apps/server/src/ee`: it is where the private enterprise submodule goes, and
upstream already loads whatever module it finds there (`app.module.ts` requires
`./ee/ee.module`, `LicenseCheckService` requires `./ee/licence/license.service`,
each inside a `try`). `ee-slot/` in this folder is our own code for that
folder. Because nothing upstream is patched, moving to a new Docmost version
needs no change here.

| What | How |
|---|---|
| Word (DOCX) export | `POST /api/docx-export`, the endpoint the export modal already calls. The conversion is upstream's open ProseMirror-to-DOCX serializer in `@docmost/editor-ext`; the controller does the same access checks as `pages/export`. Images stored in the space are embedded. Images linked from other sites are left out, never fetched. |
| Public-space appearance | The settings screen, the server and the renderer are all AGPL code held back by one feature flag, `public-space:appearance`. The slot reports that flag. Public spaces themselves still need `BETA_PUBLIC_SPACES=true`. |
| Trash retention | `TRASH_RETENTION_DAYS=14` in the app's environment. Upstream's daily cleanup already empties the trash after `workspaces.trash_retention_days` days (30 when unset); the slot writes that column when the app starts. Leave the variable out and the stored value stays. |

The slot's licence service holds no key and checks none. It reports exactly two
feature flags, `export:docx` and `public-space:appearance`, and the tier stays
`free`. Both are features whose interface is AGPL code; nothing in Docmost's
Enterprise-licensed client folder is switched on. That is also why trash
retention is an environment variable rather than a flag: upstream's own setting
for it lives on an enterprise screen, so the slot leaves that screen off and
writes the number itself.

Before copying anything the script checks the upstream lines it depends on and
stops with the missing line if one has moved. It also refuses to write into an
`ee` folder it did not fill, so it cannot overwrite the real enterprise code.

## Templates and daily task pages

Installed with `--with-templates`. Three additions:

1. **A templates API.** Docmost ships the `templates` table, its repository and
   its front-end, but the controller and service that join them live in the
   closed enterprise submodule, so `POST /api/templates` answers `404` on a
   community build. This re-implements that layer from scratch.
2. **Templates you can actually reach**, including a per-space default that
   fills every new page in that space. Two entries in a page's `...` menu, and
   no licence check in front of them.
3. **Daily task pages.** On every working day a page is created in a space of
   your choosing, carrying yesterday's unfinished work forward.

Nothing here is copied from the enterprise edition. The server code was written
against the public API contract in `apps/client/src/ee/template/services`, which
is what the shipped front-end calls; the interface is this repository's own.

## Daily task pages

At the configured time on Monday to Friday, a page titled `YYYY-MM-DD` appears
in the space you nominate:

```markdown
## Task hôm nay
- [ ] whatever yesterday planned for today
- [ ] whatever yesterday left unticked

## Dự kiến hôm sau
- [ ]

## Nội dung chi tiết
1. whatever yesterday planned for today
2. whatever yesterday left unticked
```

The rules:

- **Weekends are skipped.** No page is created on Saturday or Sunday, and the
  Monday page carries forward from Friday rather than from an empty weekend.
- **Unticked items move, ticked ones do not.** An open sub-task under a ticked
  parent still moves, so finishing the headline item does not silently bury
  what is left under it.
- **A task keeps its own words.** An explanation written under a task travels
  with it, separated by a space rather than run together, and a parent task
  never swallows the text of the sub-tasks beneath it.
- **The write-up section lists the same tasks, numbered.** The day's work is
  repeated under the last heading as a numbered list, so each task already has
  a place to be written out underneath it instead of a blank box. They are
  numbers, not tick boxes: the ticking happens once, at the top of the page,
  and a second set of boxes would be a second record of what is done, free to
  disagree with the first. Nothing is read back from that section, so a task
  named there is never carried forward twice. A day that starts with nothing
  on it gets the heading and no list.
- **Yesterday's plan lands first.** What the previous day wrote under
  *Dự kiến hôm sau* goes to the top of today's list, then the leftovers.
- **Duplicates collapse.** An item that is both planned and unfinished appears
  once.
- **Running twice is harmless.** If the page for that date already exists,
  nothing is written.
- **Gaps are tolerated.** After a few days off, the most recent daily page
  within the last five working days is used.

### Running it by hand

The schedule is not the only way in. The configured owner can build a day's
page on demand, which is also how you check the feature after a deploy:

```bash
curl -X POST http://your-docmost/api/daily-task/run \
  -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
  -d '{}'                         # today
  -d '{"date":"2026-11-18"}'      # a specific day
```

It answers `{"created":true,"pageId":"..."}`, or `created:false` with a reason
(`weekend`, `already exists`, `not configured`). Only the user named in
`DAILY_TASK_USER_ID` may call it.

### Configuration

Copy `.env.example` into the `.env` your Docmost stack already uses and fill in
the two UUIDs. Everything else has a default.

| Variable | Default | Meaning |
|---|---|---|
| `DAILY_TASK_ENABLED` | `false` | Must be exactly `true` to run |
| `DAILY_TASK_SPACE_ID` | — | Space the pages are created in |
| `DAILY_TASK_USER_ID` | — | User recorded as the page author |
| `DAILY_TASK_PARENT_PAGE_ID` | — | Optional parent page |
| `DAILY_TASK_TITLE` | `{date}` | Page title, taking the same date placeholders as a template title |
| `DAILY_TASK_CRON` | `0 6 * * 1-5` | When to run |
| `DAILY_TASK_TIMEZONE` | `Asia/Ho_Chi_Minh` | Zone for the schedule and the date in the title |
| `DAILY_TASK_ICON` | — | Emoji for the page |
| `DAILY_TASK_SECTION_TODAY` | `Task hôm nay` | Heading for today's list |
| `DAILY_TASK_SECTION_TOMORROW` | `Dự kiến hôm sau` | Heading for tomorrow's plan |
| `DAILY_TASK_SECTION_DETAIL` | `Nội dung chi tiết` | Heading for the write-up (`DAILY_TASK_SECTION_NOTES` still works) |
| `DAILY_TASK_STANDING_ITEMS` | — | Fixed lines added every day, separated by `\|` |

Renaming a section heading on a running instance means yesterday's page no
longer matches, and that day's carry-over is skipped. Rename during a gap, or
accept losing one day of carry-over. The same goes for `DAILY_TASK_TITLE`:
yesterday's page is found by its title, so changing the pattern hides the
pages already written under the old one.

If the space also has a default template, give the template the **same title**
as `DAILY_TASK_TITLE`. Then a day written by hand and a day written by the cron
are named alike, and either can be carried forward from. When the two disagree,
a line is written to the log on every boot saying so, because the symptom
otherwise is only that some days quietly lose their unfinished work.

## Templates API

Six endpoints, matching what the bundled front-end expects:

| Endpoint | Body | Returns |
|---|---|---|
| `POST /api/templates` | `{ spaceId?, limit?, cursor? }` | paginated list |
| `POST /api/templates/info` | `{ templateId }` | one template with content |
| `POST /api/templates/create` | `{ title, description?, icon?, spaceId?, content? }` | created template |
| `POST /api/templates/update` | `{ templateId, ... }` | updated template |
| `POST /api/templates/delete` | `{ templateId }` | — |
| `POST /api/templates/use` | `{ templateId, spaceId, parentPageId? }` | the new page |
| `POST /api/templates/create-from-page` | `{ pageId, title?, description?, setAsSpaceDefault? }` | created template |
| `POST /api/templates/space-default` | `{ spaceId }` | the space's default template, or `null` |
| `POST /api/templates/set-space-default` | `{ spaceId, templateId }` | the new default; `templateId: null` clears it |

Access rules:

- A template bound to a space follows that space's page permissions: `Read` to
  view or use it, `Edit` to create, change or delete it.
- A template with no space is workspace-wide: any member may view and use it,
  only its creator may change or delete it.
- Choosing a space's default template is a space **setting**, not a page edit:
  it changes what every member of that space gets when they create a page, so
  it needs the right to manage the space.

## Templates in the interface

Open any page's `...` menu:

- **Save as template** copies that page's current content into a reusable
  template in its space. The dialog offers a tick box, *Use it for every new
  page in this space*, which also makes it the space's default.
- **Insert from template** lists the space's templates. Clicking one drops it
  into the page you are on: into an empty page it lands whole, into a page with
  text it lands at the cursor. Each row also has a star, which sets or clears
  the space default, and a bin.

### What "default" does

Once a space has a default template, creating a page there opens it already
filled in, and named. There is no second click and no picker.

The template's own title names the page, and a date placeholder in it becomes
that day's date, so a template called `công việc ngày {dd/mm/yyyy}` makes a page
called `công việc ngày 17/11/2026`. A title you type yourself always wins.

| Placeholder | Becomes |
|---|---|
| `{day}` | `17/11/2026`, written the way `TEMPLATE_TITLE_LOCALE` writes a date |
| `{date}`, `{yyyy-mm-dd}` | `2026-11-17` |
| `{dd/mm/yyyy}` | `17/11/2026` |
| `{dd-mm-yyyy}` | `17-11-2026` |
| `{mm/yyyy}` | `11/2026` |
| `{yyyy}`, `{mm}`, `{dd}` | the one part |
| `{weekday}` | `Thứ Ba` |

Case and spaces inside the braces do not matter. A name that is not on this
list is left exactly as typed, rather than blanked: seeing `{DAYS}` in a page
title tells you at once that nothing was substituted. The zone comes from
`TEMPLATE_TITLE_TIMEZONE`, then `DAILY_TASK_TIMEZONE`, then
`Asia/Ho_Chi_Minh`; the language of `{weekday}` from `TEMPLATE_TITLE_LOCALE`,
default `vi-VN`.

It works by filling in the request that the new-page button already sends,
before the page is written, so Docmost builds the collaborative document from
the template the same way it would from any other content. That matters: a
template applied *after* the page exists would race the editor session that is
already opening, and lose.

Details worth knowing:

- **Only genuinely blank pages are filled.** Anything that arrives carrying its
  own content is left alone: an import, a duplicate, a page made deliberately
  from another template, the daily task pages below.
- **Sub-pages are filled too.** A default is a property of the space, not of
  the top level.
- **A deleted template degrades to blank.** If the default is deleted, or the
  lookup fails for any reason, you get an ordinary empty page and a line in the
  server log. A failed click is never the outcome.
- **No migration.** The chosen template's id is stored in the existing
  `spaces.settings` jsonb column, merged in rather than overwriting, so a later
  Docmost release carries it along untouched.

## Tests

Unit tests sit next to the code they test and run inside a prepared tree, with
the rest of the server's tests:

```bash
note-addons/build.sh --keep --with-templates    # prints the prepared tree
docker build --network=host --target builder -t docmost-builder <prepared tree>
docker run --rm --network=none docmost-builder sh -c \
  'cd /app/apps/server && npx jest src/ee src/integrations/daily-task src/core/template'
```

`src/ee` covers the EE slot add-ons. The other two paths cover the date
arithmetic, the carry-over rules and the decision of which requests get filled
from a template; they exist only in a tree built `--with-templates`.

## A note on the enterprise front-end

Docmost's community edition is AGPL-3.0 and so is this repository. But the
template **user interface** at `apps/client/src/ee/template` carries a separate
Docmost Enterprise License, which states the files "may only be used in
production" by subscribers.

That interface is compiled into the stock Docker image whether or not the API
behind it answers, and it stays switched off: it is gated behind a licence
feature flag that a community build never sets. This repository leaves that
gate shut and ships its own interface instead, under `features/page-template`,
so nothing here depends on the enterprise files.

If you would rather unlock Docmost's own template interface, that is a
one-line change to the entitlement endpoint — and a licence question, not a
technical one. Read the licence before making it.

The daily task pages do not touch that interface at all. They create ordinary
pages through the ordinary page service, so that half of this repository is
unaffected either way.
