# claude-pushups

Claude Code does your job. You do push ups. That's the deal.

It counts the tokens it just burned doing your work, converts them into reps you
owe, and puts the number in your status line where you can't ignore it. Then it
insults you until you do them.

```
[Opus 5] 📁 my-project | 🌿 main
████░░░░░░ 42% | $1.23 | ⏱ 1m 50s | 💪 12 ᕦ(ò_óˇ)ᕤ 47 owed — no half reps
```

Nothing is blocked. Nothing is gated. Your prompts always go through. It just
watches, adds up, and thinks less of you.

> The tier names and the abuse are rude on purpose. It's gym banter pointed at
> whoever installed it, which is you. It all lives in one text file, so if your
> boss walks past your screen a lot, see [Making it say something else](#making-it-say-something-else).

## Get it

You need `bash`, `jq` and `awk`. Mac and Linux just work. Windows works under Git
Bash or WSL, badly under nothing.

```bash
git clone https://github.com/Deorbiting/claude-pushups.git
cd claude-pushups
./install.sh
```

Restart Claude Code. Hooks only get read at startup, so until you do, nothing
happens and you owe nothing. Enjoy it while it lasts.

Already got a status line you like? It's kept. Yours runs first, the reps get
stapled onto the end of it. Nobody's config gets trampled. `./uninstall.sh` puts
everything back and pretends this never happened.

## How you get billed

| | |
|---|---|
| Output tokens | `tokens ÷ tokens-per-rep`, every turn |
| Subagents | `+5` each, the second one finishes |
| Cap per turn | one monster turn can't ruin your evening |
| Cap per day | neither can a monster day |

**Why tokens and not a stopwatch.** The first version used wall clock and it was
a scam. It billed you while you were reading a permission prompt. It billed you
while a tool sat waiting. It billed you while you went to make a coffee. You paid
push ups for work that never happened. Output tokens only move when Claude
actually produces something, so now you only pay for real work.

**Why not all the tokens.** Input and cache tokens would be a stitch-up.
`cache_read` runs 20k to 500k a turn and climbs the longer you talk, so your debt
would balloon during a long conversation whether anything got done or not. Output
tokens are the honest number.

**The divisors aren't vibes.** They're calibrated against ~600 real turns: median
turn 2.8k output tokens, p90 25k, worst one seen 163k. At `claude cuck` a normal
turn costs about 1 rep, a chunky one about 12, and a monster hits the cap.

Fair warning: they're calibrated against *one guy's* usage on Opus at high
effort. If you're on Haiku doing tiny turns you'll get off lighter than you
deserve. Edit `PU_TOKS` in `lib.sh` and stop complaining.

## Pick your poison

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

Every tier gets its own flavour of contempt. `fat fuck` gets jokes about the
chair and the fridge. `claude cuck` gets reminded it watched a language model do
its job. `gym rat` gets looksmaxxing. `roid monkey` gets asked what the gear was
for. There's no polite tier to hide in, so pick an honest one.

Hit the per-turn cap three turns running and it tells you to move up. Do that.

## Paying up

```bash
pu              # what you owe, what you've done, how bad it is
pu done         # cleared 47. sure you did.
pu 20           # paid 20. 27 still owed.
pu skip         # write it off. logged as a skip, because that's what it was.
pu tier roid    # change your mind
```

Inside Claude Code, stick a `!` on the front: `! pu done`. That runs it straight
away instead of burning a turn asking Claude to delete a number for you, which
would itself cost you push ups. Think about it.

Your debt survives turns, sessions, restarts and shame. Only `pu` clears it. It
lives in an append-only ledger at `~/.claude/pushups/ledger`:

```
+12	0	earn	2026-07-30
-12	0	done	2026-07-30
```

Append-only so two Claude Code sessions finishing at the same moment can't eat
each other's tally. Side effect: you keep the full history of every rep you
earned, did, and weaselled out of. `pu skip` is logged as a skip and always will
be. No, you can't edit it. Well, you can. We'll know.

## Making it say something else

The abuse is data, not code. It's all in `talk.txt`, one line each:

```
tier|kind|text                       # tier "*" hits every tier
roid|jab-mid|your delts are lying
fat|tally-low|{n} reps. that is one advert break, fatty.
```

- `jab-low` / `jab-mid` / `jab-high` / `jab-max` go in the status bar, at debt ≤20, ≤50, ≤100 and 100+. **Keep them under 28 characters** or the whole status line wraps and looks stupid.
- `tally-zero` / `tally-low` / `tally-mid` / `tally-high` are the turn-end notification, at 0, ≤10, ≤30 and 30+ reps. `{n}` becomes the number.

Write your own lines in freely. Drop a `talk.txt` into `~/.claude/pushups/` and it
overrides the shipped one completely, and `git pull` will never touch it. That's
also how you make this safe for work: keep your polite version there, leave the
rude one in the repo doing nothing.

`bash test.sh` checks every tier and bracket still resolves and that you haven't
written a jab too long for the status bar, so you can't quietly break it.

## Windows and other excuses

| | |
|---|---|
| macOS | everything, notifications via `osascript` |
| Linux | everything, notifications via `notify-send` if you have it |
| Windows, Git Bash or WSL | status line and `pu` work, no desktop notification |
| Windows, no bash at all | no |

The notification is a nice-to-have. The status line is the real nag and it works
everywhere.

## Tests

```bash
bash test.sh
```

34 asserts, no framework, no fixtures, nothing to install. It points `PU_HOME` at
a temp dir so it can't touch your real ledger. It has caught more bugs than it
has any right to.

## What it deliberately doesn't do

- **Check that you actually did them.** Honour system. It's between you and the floor.
- **Streaks and leaderboards.** The ledger has the history. Build it yourself, gym rat.
- **Block your prompts.** An early version gated your next message until you paid up. Turns out friction that stops your actual work is a great way to get a joke app uninstalled by lunchtime.

## Licence

MIT. Do what you like with it.
