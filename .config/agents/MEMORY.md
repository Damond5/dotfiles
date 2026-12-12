# Memory

## Phone Over Tailscale
- The user's OnePlus 10T sits on their Tailscale network as `oneplus-10t-5g` (this workstation is `gamer`), and large files reach it with `tailscale file cp <file> oneplus-10t-5g:` followed by accepting on the phone. This is the working route because wireless debugging is off (`adb connect <tailscale-ip>:5555` is refused) and there is no USB connection.
- Opencode on `gamer` serves the phone over Tailscale from a boot-time system unit (`/etc/systemd/system/opencode.service`, `User=nikv`, `ExecStart=/usr/bin/opencode serve --service`), so the web UI is up at the GDM login screen before anyone logs in; the unit source is tracked at `~/.config/opencode/opencode.service` and `~/install.sh` copies it into place. It binds the Tailscale IPv4 only (`100.98.230.3:49374`, same server for TUI and web).
- Phone login to that server needs `opencode pair --url http://gamer:49374` — the pair session cookie is host-specific, so the link must be generated for the exact host the phone browses. Keep the service hostname an IP or dotted FQDN: a bare `gamer` there crashes opencode v2.0.26 `service`/`pair` commands with `TypeError: Invalid URL`.

## Deciding What To Build

- When the user says a feature is small, build it on a throwaway branch rather than recommending it be deferred pending more evidence. They treat a scrappable branch as cheaper than an extended design debate, and answer a "let's wait and see" recommendation by asking for the implementation instead.

## Designing For Easy Removal

- For in-house tooling that a vendor might later ship natively, the user treats a small removal surface as a design requirement, not a nice-to-have: opt-in rather than on by default, few touch points, deletable in one commit. They will drop a feature's scope — organizational memory, in one case — specifically to keep that surface small, so propose the narrow version first and say what deprecating it would cost.

## Packaging Work Into Commits
- The user wants incidental fixes found while building a feature split into their own commits, separate from the feature, and will say so mid-task expecting it to be held until the commit-message stage — so track which hunks belong to which commit as the work happens, including when two of them land in the same function of the same file.

## CodeRabbit Review Threads
- The user reviews merge requests with CodeRabbit and wants every comment addressed, nitpicks included, rather than triaged for significance. Where a comment is not applied as written, draft a reply explaining why — but never post it, or any other note, reply, resolve or MR edit, without the user asking for that specific post in that message. Posting under their name without being asked is not acceptable to them, and a standing preference about reply *content* is never permission to publish. Drafts go in the terminal; the user decides what reaches GitLab.

## Drafting Customer Email

- The user negotiates interface details directly with the customer's automation contractor over email and writes those mails themselves, so expect requests to draft or update a reply in an existing thread; match the structure and notation of their own earlier mails in that thread rather than imposing a new format, and keep proposed values flagged as assumptions until the contractor confirms them.
- Their mail client appends a signature automatically as a tracked HTML block, so a prepared draft must end with the body text and no hand-written sign-off, which would otherwise appear twice.

## Arch Workstation Missing Tools, Sudo And SSH Prompts

- On the user's Arch workstation, `sudo` has no way to prompt during a tool call, so `paru -S` and anything else needing root fails with "a terminal is required to read the password". When a task needs a missing package, ask the user to install it themselves with `! sudo pacman -S <pkg>` (they did so for `xorg-server-xvfb` on 2026-10-02) instead of working around it silently — but `sshpass` stays absent and is not to be added.
- Packages the user adopts on that workstation are recorded in the tracked home-repo bootstrap script `~/install.sh`, as entries in per-topic package arrays (`BASE_PKGS`, `DEV_PKGS`, `WORK_PKGS`, …) each installed with `paru -S --needed --noconfirm`; agent tooling goes in `AI_PKGS` under the `# AI` comment.
- The GitLab CLI `glab` is not installed on the user's Arch workstation, so GitLab work goes through the GitLab MCP tools rather than shell commands (confirmed 2026-09-24).
- Password-authenticated `ssh`/`scp` from that workstation works by pointing `SSH_ASKPASS` at an executable helper script, setting `SSH_ASKPASS_REQUIRE=force`, and wrapping the call in `setsid -w`. On the far end, a `sudo` that must run without a tty needs `SUDO_ASKPASS` exported plus one `sudo -A -v` to prime the timestamp.

## Home Directory Dotfiles Repository
- The user's home directory `~` is itself a git repo whose `~/.gitignore` ignores everything and whitelists paths one by one; under `~/.claude/skills/` each skill needs its own `!.claude/skills/<name>/` line (plus a `__pycache__` ignore), so a newly created skill stays invisible to git until that line is added.
- Machine-local agent state stays untracked in that repo (precedents: `.config/opencode/service.json`, `~/.claude.json`, which rewrites itself constantly); cross-machine wiring for such tools goes in `~/install.sh` instead, so a fresh clone reproduces it without committing churn.

## Google Drive And Slides Access: Connectors Versus rclone
- The Google Drive MCP connector uploads only inline file content (`textContent`/`base64Content` in the call) and fails to download files above about 4 MB, so real photos, videos, STL models or .rdk stations go through rclone instead.
- On the user's Arch workstation, the rclone remote `gdrive:` (full `drive` scope, the user's own OAuth desktop client in a Google Cloud project with the Drive API and Slides API enabled) is kept configured on purpose for reuse. Nordbo shared-drive folders are reachable with `--drive-root-folder-id <folderId>` and single files with `rclone backend copyid gdrive: <fileId> <dir>/`; `rclone purge` moves to Drive trash.
- `~/gdMount.sh` mounts My Drive at `~/drive` and the "Nordbo" shared drive (id `0AM3FOeFA60q6Uk9PVA`) at `~/shared` with `rclone mount`, and `~/ugdMount.sh` unmounts both with `fusermount3 -u`; `~/install.sh` installs `rclone` + `fuse3` and runs `rclone config` when `gdrive:` is missing. google-drive-ocamlfuse and opam are no longer used.
- The claude.ai Google Slides connector inserts images only from public URLs and refuses every `createVideo`; the working route is a short-lived "anyone with the link" upload on the user's My Drive for images, and the Slides API called directly with the user's own Google token for Drive videos; both are implemented in `scripts/insights.py` of the `application-insights` skill in the Nordbo PAE plugin (installed as `pae-dev`, see the dev plugins section). Named Slides versions ("rev.1") have no API and must be set by the user.
- Files handed temporarily to people outside Nordbo (e.g. a documentation zip for an integrator) go into the user's My Drive folder `throwaway` (id `17Ac8l4Q8EFoJEJZLgafLVCAqd52NLuB1`), and the covering email warns that the link is temporary and the file will be deleted at an undefined point. Always leave the sharing itself to the user: never grant external access with the Drive share API; prepare the file and say how to share it.

## Nordbo Shared Drive Layout And Drive Index
- The authoritative map of the Nordbo shared drive (id `0AM3FOeFA60q6Uk9PVA`) is the Google Doc "Drive Index — Where to Find What" (id `1vHYyuS4tVPvYZcMyqGVISoTpSu2exGfoluqHRw4tzvM`) at the drive root, owned by Jimmy Jørgensen and reviewed quarterly. Top level runs `00. Sandbox` to `08. Facilities & Administration` plus `zz. Archive`; customer project folders sit under `05. Projects / 01. Customers / <Customer>` (`01. Customers` = `1174tZEMa_wDm52vHOYSHHpcM62aDQu9j`), internal ones under `05. Projects / 02. Internal`; released product versions live in Odoo, and the old "Released Products & Systems" Drive tree is legacy.

## Scheduled Watch Tasks On The User's claude.ai Account
- The user keeps report-only weekly watch tasks on their claude.ai account, run Mondays around noon Europe/Copenhagen with push notifications, that end with `ACTION:`, `WATCH:` or "No change": "Application Insights workaround watch" (`trig_01P15toqE2Cvw3VohphDSPCM`, 11:54) and "Sales & PAE skills drift watch" (`trig_01QriEVGMtNRYcHALKrmwej5`, 12:00). They are created, listed and debugged from Claude Code with the RemoteTrigger tool (`list`, `list_runs`, `get_run_log`).
- In those cloud runs, the user's claude.ai-synced plugins are installed under `/root/.claude/plugins/synced/<id>/<plugin>/skills/` (e.g. `pae-dev/skills/application-insights`), so a watch prompt finds a skill with `find / -path /proc -prune -o -type d -path "*/skills/<skill>" -print` (verified in the 2026-11-30 run).

## Nordbo Dev Plugins pae-dev And sales-dev Via claude.ai My Uploads
- The user runs development builds of two Nordbo plugins as personal claude.ai uploads (My Uploads, not the org library): `pae-dev` (application-insights, robodk) and `sales-dev` ("Nordbo Sales (dev)": customer-email, project-companion, find-media), so their skills appear as `pae-dev:*` and `sales-dev:*`. Claude Code on the Arch workstation gets `pae-dev` from `claude plugin marketplace add --claudeai claudeai-my-uploads` plus `claude plugin install pae-dev@claudeai-my-uploads`, and `claude plugin update pae-dev@claudeai-my-uploads` pulls a newly uploaded version. No local `pae@nordbo` marketplace install or standalone `~/.claude/skills/application-insights` / `robodk` copies are kept, so there are no duplicate skills.
- The user uploads new `pae-dev` / `sales-dev` versions to My Uploads on claude.ai themselves, from a zip Claude builds for them. Never use PublishPlugin for these uploads, because that tool always also submits to the organization library.

## Linking Email To Pipedrive Deals
- An email is filed on a Nordbo Pipedrive deal by BCC'ing that deal's Smart BCC address, `nordborobotics+deal<dealId>@pipedrivemail.com` (returned by getDeal with `include_fields: ["smart_bcc_email"]`); this works when sending from Gmail, so a mail the user wants "linked to the deal" can go out through Gmail with that BCC.

## Nordbo Quote Pricing Sources And Owners
- Nordbo's sales prices come from the Pipedrive product catalogue, which the user confirmed is the ground truth for what Nordbo charges (list prices per product in EUR and DKK; its cost fields are all 0). Cost, hours per task and gross margin come from the Google Sheet "Project Calculations Budget/GM" (id `1JX5bVBeaV9y_m4iFxj32AIp5MZoyr-lqpd_XPT_n9qo`), not from Pipedrive.
- Sabina Kethelz (sabina@nordbo-robotics.com) and Jacob Vølund (jacob@nordbo-robotics.com) own Nordbo's price documentation: when Pipedrive products or the calculation sheet disagree, they fix it at the source, reached in the Google Chat group "Jacob, Sabina" with the user (`spaces/AAQAQrDxGTk`).

## Google Chat With Nordbo Colleagues: Finding And Messaging
- A Google Chat DM or group chat with Nordbo colleagues is found with `search_conversations` by participant email, `<firstname>@nordbo-robotics.com` (verified for jacob, sabina and the user's own nicky@); a `spaceNameQuery` only matches named spaces, and Pipedrive `getAccountContext` returns no user list to look emails up in.
- Google Chat `search_messages` returns "Permission denied … or the resource doesn't exist" for every query (keywords only, time only, or scoped to a DM that `list_messages` reads fine), while `search_conversations` and `list_messages` work (verified 2026-11-30). To find Chat messages, list the relevant conversations with `list_messages` and a `startTime`/`endTime` window instead (50 per page, newest first).
- The claude.ai Google Chat connector's `send_message` posts text and cards only: it cannot attach files and has no draft mode. When the user asks to send or "draft" files to a colleague on Chat, prepare the files locally, show the message text and get approval before sending, and tell the user to drag the files into the conversation themselves.
## Mimic memory-nicky Branch
- In the Mimic repo (`gitlab.com/nordbo-robotics/products/mimic/mimic`) the project `MEMORY.md` is tracked only on the user's personal `memory-nicky` branch; feature branches carry it as an untracked file. When checking out a feature branch, keep the working-copy `MEMORY.md` from `memory-nicky` intact. When the user asks for a memory commit, it goes to `memory-nicky`, not the feature branch, with a message of the form `<MR subject> memory` (e.g. `move robot home after each execution memory`); committing through a temporary `git worktree` leaves the checked-out feature branch untouched.

## Global File Restraint

- Always-loaded global instruction files (`~/.claude/CLAUDE.md`, `~/.config/opencode/AGENTS.md`) stay lean: workflow and tooling knowledge lives in the command or prompt file that needs it, never as new sections in the globals.

## Gauging Performance Before It Reaches Site

- The user's dev workstation has 24 cores, more than the site machines they deploy to, so a wall-clock benchmark measured on it overstates real on-site speed. The trap is replacing already-parallel code: the old implementation saturates both machines and makes them look equally fast, so the measured speedup silently assumes the dev box's core count — that produced a 35% optimistic projection on 2026-09-17. Scale the number before quoting it, and label it a projection until the deployed logs confirm it.

## Hands-Off Graphical Display

- Hands-off verification is conditional, not the default: it applies only when the user is actively using the PC for other things, and must only be mentioned when the user asks for it. When active, the restriction covers controlling the desktop only — no window activation or focus changes, and no mouse or keyboard input.
- Headless, background, or otherwise non-disturbing observation is always allowed, including screenshots of the display; drive GUI flows that need input with env flags or auto-play modes and assert through logs, or have the user provide the input while monitoring logs.

## Nordbo Customer Project Boards On monday.com

- Nordbo project IDs were renumbered on 2026-11-28 from `Dxxxx`/`Hxxxx`/`Mxxxx` to `PYYMMNN` (e.g. P260602 = 2nd project of June 2026). Project Tracking (board 5415621761) holds the new ID in `text2` and the old one in Legacy ID `text_mm9h12xp`; Drive folders are `[PYYMMNN] Customer – Application` under `05. Projects / 01. Customers / <Customer>` with the old ID in the folder description; not every project has a folder (Project Tracking `link__1` is then empty). Plan boards and Application Insights items created before then keep their old `[Dxxxxx]` names.
- Each Nordbo customer project has a plan board in the Projects workspace (id 2732943), linked from its Project Tracking item (`connect_boards_mkn2621n`); the item's monday Doc (`direct_doc_mm64xt8q`) is the project overview. Two generations — look up column ids with get_board_info before writing:
  - Current template (folders "Customer Projects" / "Internal Projects", from Oct 2026, e.g. `[D06262] HMF, GA Hansen`): groups "1. Kickoff & Planning" to "6. Closure", a multi-level board where subitems sit on the same board with the same columns: Status `status` (Not Started / In Progress / Completed / Blocked / Cancelled), Owner `person`, Notes `notes`, Hour Category, Gate. Finished boards are archived (read with `state: all`).
  - Old boards (folder "Old Customer Projects", e.g. `[D11252] Promegi, Sindura`): groups "1 Kickoff & Planning" to "5. Post-Project Review"; subitems live on a separate "Subitems of [Dxxxxx] …" board with Status, Owner and a free-text Description column.
- The user's own monday.com user id is 11972798.
- The rules for Nordbo projects on monday.com (Project Tracking groups, plan-board templates and naming, closure and archiving, Odoo hour categories) are in the monday doc "Way of Working – Projects" (doc id 48806068, object id 18435760835) in the Projects workspace, owned by Jimmy Jørgensen. Since 3 Dec 2026 it describes the `PYYMMNN` IDs and the Nordbo Hub: projects are created in the Hub, which issues the ID (the Project Tracking ID column is locked) and creates the Drive folder only when that option is ticked; Odoo projects follow from Project Tracking by a nightly sync.
- On an old board, a monday.com link to a subitem can carry the parent `[Dxxxxx]` board's id (`/boards/<parent>/pulses/<subitem>`), and `get_board_items_page` on that board with the pulse id returns an empty list with no error. Read the item from its "Subitems of [Dxxxxx] …" board instead; `get_updates` on the pulse id returns the item's real URL, including that board's id (verified 2026-11-18 on [D11252] Promegi, Sindura).

## R&D Development Backlog Board On monday.com

- Nordbo's R&D Development Backlog is monday.com board 6419715614 in the R&D workspace (2650708). New items go in the "New Requests" group (`topics`) with Status New, and the field rules are in the "Development Backlog WoW" doc (id 45317025). Its "New Task" and "New BUG" forms are out of date (they still have a "Next Move" field for a column that no longer exists), so create items with create_items rather than create_form_submission.
- On the Development Backlog board (6419715614), the Brief doc column (`doc_mm5shzz4`) fills itself from a template (Objective, Background, Scope, Non-goals, Acceptance criteria as checklist, Validation, Dependencies and constraints) when create_doc attaches a doc, and any markdown passed in is appended after the template. To fill a brief: create the doc, read its blocks with read_docs include_blocks, delete all of them, then add_markdown_content with the completed brief using the same headings.

## Filtering monday.com Items With GraphQL query_params
- In monday.com GraphQL `items_page(query_params:…)`, a dropdown column's `compare_value` takes the label IDs from the column's `settings_str` (e.g. `[1]`), never label names: `compare_value:["UR"]` returns an empty item list with no error, which looks like "no matches". Look the IDs up with `boards { columns(ids:[…]) { id settings_str } }` first. `query_params` accepts nested `groups` (each with its own `operator` and `rules`), so "column empty OR any_of IDs" per column, ANDed across columns, is one query (`is_empty` takes `compare_value:[]`); verified 2026-11-18 through the claude.ai monday connector's `all_api_read`.

## Secret Placement

- The user's OpenAI API key lives only in `~/.baoyu-skills/.env` (mode 600, untracked by the home repo); never write it into chat, committed files, or anywhere else on disk.
- `~/.config/fish/fish_variables` is tracked in the user's home git repo, so fish universal variables (`set -Ux`) are commit-bound — never store a secret that way.

## Patched Global Agent Skill

- The global `baoyu-image-gen` skill (`~/.agents/skills/baoyu-image-gen`) carries local additions upstream lacks: `--background transparent|opaque|auto` and `--openaiQuality low|medium|high|xhigh|max|auto` for OpenAI/Azure. The source diff is the tracked `~/.config/baoyu-image-gen/openai-background-quality.patch`, and `~/install.sh` re-applies it after install — because `skills update` wipes the installed copy, a failed re-apply means the flags are gone until the patch is refreshed against upstream.
- The global `baoyu-image-gen` default OpenAI model is `gpt-image-2.5-sunburst`, set as `default_model.openai` in `~/.baoyu-skills/baoyu-image-gen/EXTEND.md`: `flare` systemically misreads left/right facing no matter the prompt wording, while `sunburst` follows directional cues (verified on game-sprite work). Keep cheap dev tiers (`normal / low`) alongside it rather than switching back to `flare` for cost.


## Home PC Wake Setup
- The gaming PC (ASUS PRIME-X870-P-WIFI, Arch) wakes from suspend and soft-off on a magic packet to wired `enp8s0` (`bc:fc:e7:19:9c:fb`, `192.168.87.50`); the BIOS side needs ErP Disabled plus Power On By PCI-E Enabled, and G3 (PSU unplugged) is not wakeable — that needs Restore AC Power Loss: Power On plus a smart plug instead.
<- Wake-on-LAN on the gaming PC is persisted by a `wol.service` unit (`ethtool -s <iface> wol g` on the NIC auto-detected from the default route) written by the home-repo bootstrap script `~/install.sh`, so re-imaging keeps remote wake working; the BIOS still needs ErP disabled and Power On By PCI-E enabled.
- A Pi Zero 2 W named `pi-wol` (user `wol`, WiFi-only on `192.168.87.0/24`, camera ribbon physically removed) is the always-on WoL proxy on the Tailscale network; `~/install-pi.sh` reproduces it from Raspberry Pi OS Lite 64-bit (BT/camera/display/audio/ACT LED off, Tailscale, `/usr/local/bin/wol` broadcasting to `192.168.87.255`), and any SSH login to it auto-sends the wake packet via an `SSH_CONNECTION`-guarded block in its `~/.bashrc` — so the phone wakes the PC by merely opening an SSH session.
- `~/install-pi.sh` runs on the Pi but is invoked from the gaming PC with `ssh -t pi 'bash -s' < ~/install-pi.sh` (no scp needed; `-t` gives sudo its password prompt).

## Mimic High Precision Standard Hardware

- A Mimic High Precision (OptiTrack) system ships with an ASUS NUC 13 Pro NUC13ANH as the Mimic controller, a Minisforum UM890 Pro (130 × 127 × 66.6 mm, 120 W 19 V adapter) as the OptiTrack/Motive controller — older systems used its predecessor, the UM790 Pro, whose manual is also still in the Drive folder next to the UM890 Pro datasheet — an OptiHub 2 feeding 4 Flex 13 cameras, a TP-Link TL-SG105 gigabit switch and, where an ATEX screen is sold, a Beckhoff CPX3921 panel with a CU8803-0000 extender. Datasheets and certificates for these parts are collected in one Google Drive folder (id `16863-f3LJvB9nBVNXOB0UB1_kbXNx5Kz`); check there before searching the web for dimensions or power figures.
- The customer-facing picture of what a Mimic High Precision set contains is the Nordbo "Mimic Hardware – High-Precision Tracker" slide image `Mimic OptiTrack.png` (Drive file id `1tf0BnSr3sjtAw6T66HZBf0Vji0-dP41n`): Mimic controller + OptiTrack controller (license key supplied), OptiTrack markers (no joystick/marker mount or button control by default — custom), 4 cameras, industrial-grade bracket with Nordbo Flex 13 flanges, calibration square and wand. The user rates it as covering most of the set, so send it when a customer asks what they get.

## Nordbo Odoo: Helpdesk Tickets And Purchase Orders
- Nordbo helpdesk tickets live in Odoo at `/odoo/helpdesk/1/tickets/<number>` and need the user's login, which is on `https://www.nordbo.io` (see the session bullet below). A reply drafted for the user's review is left unsent in the ticket's "Send message" composer (text plus attachments) in a headed agent-browser window, because the composer draft is stored only in that browser and the user clicks Send themselves.
- The user's live Odoo login session is on the domain `www.nordbo.io`, not `www.nordbo-robotics.com` (the Firefox `session_id` for nordbo-robotics.com is stale and redirects to /web/login). Odoo links pasted as `nordbo-robotics.com/odoo/...` (e.g. purchase orders `/odoo/purchase/<id>`) open with that session when rewritten to `https://www.nordbo.io/odoo/...`; PO lines read reliably from the form's `order_line` table rows (verified 2026-11-16).

## Reusing Firefox Logins In agent-browser
- The user's everyday logged-in browser is Firefox, while agent-browser drives only Chromium. To reach a site they are signed into, copy `cookies.sqlite` (plus `cookies.sqlite-wal`) from the Firefox profile (`~/.mozilla/firefox/*.default-release/` on the Arch workstation) to a mode-700 temp dir, and set each needed cookie by name: `agent-browser cookies set <name> "$(sqlite3 <copy> "select value from moz_cookies where host='<host>' and name='<name>'")" --domain <host> --path / --http-only --secure`. The installed agent-browser has no `--curl` import option. Never print values, and delete the temp copy afterwards.
- When the imported cookie still lands on a login page, list `host, name, lastAccessed` in `moz_cookies` (names only) before assuming the login expired: the live session may be on a different domain of the same service, as with Nordbo Odoo on `www.nordbo.io`.

## Keyd Remap Ownership

- On the gamer Arch workstation (i3/X11, Danish layout) every key remap lives in keyd, not XKB or xmodmap: the tracked sources `~/.config/keyd/keyd.conf` (caps→esc; Win tap sends Super so the i3 `$sub` bindings keep working, Win hold turns `hjkl` into arrows) and `~/.config/libinput/local-overrides.quirks` are installed under `/etc` by `~/install.sh`, which also keeps XKB at plain `dk` — so a lost remap means checking `systemctl status keyd`, never re-running `setxkbmap`/`xmodmap` (the old `~/.Xmodmap` is deleted).
- `localectl set-x11-keymap` on that box always exits 1 with "Specified keymap cannot be compiled" because there is no active VT to apply the console keymap to; it still writes `/etc/X11/xorg.conf.d/00-keyboard.conf` and `/etc/vconsole.conf` correctly (the same keymap compiles clean under `xkbcli compile-keymap`), so the error is noise and `~/install.sh` already guards that line with `|| true`.

## Sculta 3D Stack
- Sculta 3D (renamed from Forma on 2026-12-07; repo `wrong-nebula/sculta`, npm `sculta-3d`) runs zero-maintenance via `bunx`, with no global install and no `npm`: CLI as `bunx -y sculta-3d`, MCP server (named `sculta`) as `bunx -y -p sculta-3d sculta-3d-mcp`. The skill is provisioned by `bunx skills add wrong-nebula/sculta -g -y` in `~/install.sh` (which also removes the old `forma` skill and Claude MCP entry), the OpenCode entry lives in tracked `~/.config/opencode/opencode.json`, and the Claude Code entry lives in untracked `~/.claude.json` user scope (so other machines get it from `install.sh`, not dotfiles).
- Quick `.glb`/`.stl` inspection is `f3d` (in `DESKTOP_PKGS` in `~/install.sh`); full inspection happens in the system Blender.
- For game dev the user needs animation/rigging, so Blender stays in the stack alongside Sculta: Sculta covers parametric CAD/mechanical parts and watertight exports, while Blender covers animation, rigging/skinning, and engine export (FBX/glTF) — Sculta does not replace Blender for that work.
- Agent-driven Blender work on `gamer` uses the `blender_official` MCP entry in `~/.config/opencode/opencode.json` (the `~/blender_mcp` checkout, port 9877, headless `bpy` via `execute_blender_code_for_cli`), with the `blender` (`mcp-for-blender` via `uvx`) entry also still configured there.
- On `gamer`, the gaming block of `~/install.sh` installs `blender` (in `GAMING_PKGS`, for game-dev animation/rigging) and provisions the official Blender MCP: it clones `https://projects.blender.org/lab/blender_mcp.git` to `~/blender_mcp` and copies `addon/blender_mcp_addon` into `~/.config/blender/*/extensions/user_default/mcp` — the add-on still needs enabling manually in Blender Preferences on a fresh machine.

## Work Machines
- Claude Code is only used on work-config machines (`claude-code` is a `WORK_PKGS` entry installed when `~/install.sh` runs with work=true), so per-tool Claude MCP wiring goes in the work block of `~/install.sh`, guarded to no-op elsewhere.

## Unallocated-Pool Exhaustion
- On `gamer` the root is btrfs on `/dev/nvme0n1p2` (~953 GiB) with snapper number+timeline snapshots, snap-pac pre/post snapshots per pacman transaction, and grub-btrfs entries; `df` can show 80+ GiB free while `btrfs filesystem usage /` shows `Device unallocated: 1.00 MiB`, and every balance then fails `ERROR: error during balancing '/': No space left on device`.
- Recovery is `paccache -rk2` (freed 77 GiB on 2026-12-07) plus `journalctl --vacuum-size=500M`, then progressive `btrfs balance start -musage=0/1/5/10/20` (each `|| true`; 3 GiB to 10 GiB unallocated on 2026-12-07); the permanent prevention (pacman-contrib + paccache.timer, snapper `SPACE_LIMIT`/`FREE_LIMIT` + quota, journald `SystemMaxUse=500M`, progressive balance) lives in `~/install.sh`, so do not re-encode it elsewhere.
