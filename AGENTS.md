# Working in this repo

This is one of Brayan Quinonez's personal projects. A macOS Quick Look extension that previews .lrc lyric files with track details. The project's home note lives in his Obsidian vault at `notes/projects/LyricQuickLook.md`. Read it before starting: it holds the current status, where work left off, the roadmap, and the decision log.

## Non-negotiables, read first

- Update the vault project note and write a session log in the vault under `notes/agents/logs/` before you finish, even if the task failed. Failed work gets logged too.
- Your final message must prove it: end with the four handoff answers (what changed, how it was verified, what is uncommitted or unpushed, what is still open) and the exact paths of the vault note you updated and the log file you created. If you cannot name the paths, you did not do it, so go back and do it.
- Never commit or push without Brayan's explicit yes.

## Before you touch anything

- Read this file, the README, and the vault project note, in that order.
- Run `git status` and `git log --oneline -5`. Know the branch, the last commit, and whether the tree is dirty before you edit.
- If the tree is dirty with changes you did not make, leave them alone and say so in your handoff. They are Brayan's work in progress, not leftovers.

## The GitHub rule

- GitHub is the source of truth for this repo's history. Local only work is treated as unfinished work.
- Work in small, verifiable steps. Every finished step should leave the project building.
- Do not commit or push on your own. When a piece of work is done and verified, ask Brayan: show him a short summary of what changed, how you verified it, and the commit message you propose. Commit and push only on his yes.
- If he has not answered by the time the session ends, leave the work uncommitted and say exactly what is pending, file by file, in your handoff. Never silently leave work local, and never commit just because a session is ending.
- Never force push, never rewrite published history, and never commit secrets, credentials, or build artifacts. Check `git status` before every commit so junk stays out.

## Commits

- Write messages that say what changed and why, in plain language. First line short, body when the why is not obvious.
- The message you propose when you ask is the message you use when he says yes. If the work changes after he approved, ask again.
- One logical change per commit. Do not bundle a refactor, a feature, and a fix into one commit.
- If an agent wrote the change, end the message with the co author line for the tool you are running as, the way this repo's history already does.

## Branches and releases

- Small fixes and docs go straight to the default branch. Anything bigger, a feature, a refactor, or work that spans sessions, goes on a branch named for the work, and merges only when it is verified and Brayan has said yes.
- Never work directly on the default branch with half finished changes. If you inherit a dirty default branch, say so before touching it.
- When a version ships, tag it: `v<major>.<minor>.<patch>` matching the version the project itself reports, with a short note on what the release contains. Tags are part of the commit ask, Brayan approves them the same way.

## Keep the docs current

- Update the README in the same commit whenever you change how the project builds, runs, is configured, or is used. A README that describes last month's project is a bug.
- Update the vault project note before you finish: refresh "Where I left off," check off roadmap items you completed, and add a dated progress log entry.
- Log the session in the vault under `notes/agents/logs/` with what changed, what you verified, and what is left open.
- Record real decisions in the project note's decision log, with the date and the reasoning, not just the outcome.

## Verify before you claim

- Build it and run the tests or the app before saying something works. Report what you actually ran and what it showed.
- Verified means: the build passes, the existing tests pass, and the thing you changed was actually exercised, by a test, a run, or a screenshot. Anything less is unverified, say which part is missing.
- If you could not verify, say that instead of softening the claim. "Untested" is useful information, "should work" is not.

## Session end checklist

- Every handoff answers four things: what changed, how it was verified, what is uncommitted or unpushed, and what is still open.
- If the answer to any of the four is "nothing," say that too. Silence reads as unknown, not as fine.

## Brayan's conventions

- Plain English first in explanations and docs, formal terms second.
- No em dashes in anything written for him.
- Leave his folder structures, naming, and existing code style alone. Match the code around your change.
- Minimum code that solves the problem. No speculative features, no unrelated cleanups riding along in a change.
