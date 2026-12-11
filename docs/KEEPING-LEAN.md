# Keeping the agent files lean

How to trim the files agents load (AGENTS.md points here; the budgets are there).

Everything loaded at session start (this file, `CLAUDE.local.md`, the memory index) costs context in every session,
and long reference docs cost a read each time. Budgets: this file ~130 lines, `CLAUDE.local.md` ~80, a `docs/quirks/`
file ~150 (then split it). Trim at the end of a working day (with the end-of-session notes before a chat is cleared)
or when a file is over budget:

- One fact, one place: delete copies across these files, memory and docs; keep the one that loads where it's needed.
- Delete what's done or stale: history is in git, state in issues and `docs/ROADMAP.md`.
- Compress to the key: the rule, when it applies, its why in a clause, the issue that taught it. Cut examples and
  wording that don't change what an agent does; keep the ones that do.
- Move what only one kind of task needs out of the start-up files into that task's doc, leaving a pointer.
- The test: would a fresh agent act the same, without searching, from the trimmed text alone? Dropping a rule or its
  why needs dark's OK.
