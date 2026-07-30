# claude-pushups

Claude Code works, you do push ups. The number is priced in the output tokens it
just burned, it shows up live in your status line, and it insults you about it.

```
[Opus 5] 📁 my-project | 🌿 main
████░░░░░░ 42% | $1.23 | ⏱ 1m 50s | 💪 12 ᕦ(ò_óˇ)ᕤ 47 owed — no half reps
```

Honour system. Nothing is blocked, nothing is gated, no prompt is ever held
hostage. It just watches, adds up, and judges you.

> Heads up: the tier names and the trash talk are deliberately crude. It is a
> gym-banter joke aimed at whoever installed it. All of it lives in one plain
> text file — see [Trash talk](#trash-talk) to tone it down or replace it.

## Install

Needs `bash`, `jq` and `awk`. macOS and Linux work out of the box; Windows works
under Git Bash or WSL (see [Platforms](#platforms)).

```bash
git clone https://github.com/YOURNAME/claude-pushups.git
cd claude-pushups
./install.sh
```

Then restart Claude Code — hooks are read at startup.

The installer backs up `~/.claude/settings.json`, adds three hooks, and points
`statusLine` at its own wrapper. **If you already have a status line it is
wrapped, not replaced** — yours runs first and the pushup segment is appended to
its last line. `./uninstall.sh` puts it all back.

## How it costs you

| | |
|---|---|
| **Output tokens** | `tokens ÷ tokens-per-rep`, per turn |
| **Subagents** | `+5` each, the moment it finishes |
| **Per-turn cap** | so one monster turn can't own you |
| **Daily cap** | so a long day can't either |

Why output tokens and not wall clock: **the clock bills you while nothing is
happening.** Permission prompts, tool waits, you making a coffee mid-turn — all
of it accrued debt for work that wasn't done. Output tokens only move when Claude
actually produces something.

Why not input or cache tokens: `cache_read` is 20k–500k per turn and climbs with
conversation length, so debt would explode the longer you talk, regardless of
work done.

Divisors are calibrated against ~600 real turns: median turn ≈ 2.8k output
tokens, p90 ≈ 25k, worst seen 163k. At `claude cuck` that's ~1 rep for a typical
turn, ~12 for a heavy one, cap for a monster.

## Tiers

```
        name           tokens/rep   cap/turn   cap/day
  fat   fat fuck            4000         15        30
  cuck  claude cuck         2000         35        75     ← default
  rat   gym rat             1000         60       150
  roid  roid monkey          600         99       250
```

```bash
pu tier rat
```

Each tier has its own register of abuse — `fat` gets chair and fridge jokes,
`claude cuck` gets *you watched a language model do your job*, `gym rat` gets
looksmaxxing, `roid monkey` gets wasted-gear. Hit the per-turn cap three turns
running and it tells you to move up.

## Paying up

```bash
pu              # status: tier, owed, today's total, history
pu done         # cleared 47. sure you did.
pu 20           # paid 20. 27 still owed.
pu skip         # write-off, logged as a skip so the history stays honest
pu tier roid    # switch tier
```

Inside Claude Code, run these with a `!` prefix — `! pu done` — so it executes
directly instead of costing an LLM turn.

Debt persists across turns, sessions and restarts until you clear it. It lives in
an append-only ledger at `~/.claude/pushups/ledger`:

```
+12	0	earn	2026-07-30
-12	0	done	2026-07-30
```

Append-only rather than a counter file, so two Claude Code sessions finishing at
the same moment can't clobber each other's tally. It also means you keep the full
earn/done/skip history for free.

## Trash talk

All of it is data, not code — `talk.txt`, one line each:

```
tier|kind|text                       # tier "*" applies to every tier
roid|jab-mid|your delts are lying
fat|tally-low|{n} reps. that is one advert break, fatty.
```

- `jab-low` / `jab-mid` / `jab-high` / `jab-max` — status bar, at debt ≤20, ≤50, ≤100, 100+. **Keep under 28 characters** or the status line wraps.
- `tally-zero` / `tally-low` / `tally-mid` / `tally-high` — the turn-end notification, at 0, ≤10, ≤30, 30+ reps. `{n}` becomes the rep count.

Drop a `talk.txt` into `~/.claude/pushups/` to override the shipped one entirely —
`git pull` will never touch it. That's also the clean way to make this
work-safe: write your own file with whatever tone you want, and the crude one
stays in the repo unused.

`bash test.sh` enforces that every tier × bracket resolves and that no jab is too
long, so you can't silently break the status line by editing this file.

## Platforms

| | Status |
|---|---|
| macOS | full, notifications via `osascript` |
| Linux | full, notifications via `notify-send` if present |
| Windows (Git Bash / WSL) | status line and `pu` work; no desktop notification |
| Windows (native PowerShell, no bash) | not supported |

The desktop notification is a bonus — the status line is the real channel, and it
works everywhere.

## Tests

```bash
bash test.sh
```

34 asserts, no framework. Hermetic: it points `PU_HOME` at a temp dir, so it never
touches your real ledger or tier.

## Not included

- Any verification that you did them. Honour system, on purpose.
- Streaks and leaderboards. The ledger has the history if you want to build them.
- Any gate on your prompts. An earlier version had one; it turns out friction
  that can block your actual work is a good way to get the whole thing uninstalled.

## Licence

MIT
