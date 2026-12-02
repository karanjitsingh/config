---
name: local-subtask
description: "Delegate a task to the local Qwen model (qwen3.8:27b on Ollama) as a tool-using subagent, run through the pi coding agent. Use when the user says 'ask qwen', 'use qwen', 'have the local model do X', 'offload to local', or wants free/private bulk work: summarising or reviewing code, research over files, first drafts, boilerplate, tests."
argument-hint: [task...]
allowed-tools: Bash, Read
---

# Local subtask (Qwen via pi)

`pi` is a coding agent with read/grep/find/ls/bash/edit/write tools. Pointed at the local
Ollama Qwen, it works as a subagent: you give it a task, it explores and answers.
Qwen sees nothing of this conversation, so the prompt must be self-contained.

## Run it

From the project directory:

```bash
pi -p --no-session --provider ollama --model qwen3.8:27b --thinking off \
  --no-extensions --no-skills --no-mcp --no-context-files \
  --tools read,grep,find,ls \
  "<self-contained task>"
```

- Stdout is only the final answer. Quote paths and say what form the answer should take.
- Pass files up front with `@path` args (`pi ... @src/a.py "Review this"`).
- Use `--thinking low` or `medium` for harder reasoning; `off` is fastest.
- First call is slow while the 17 GB model loads (and the gate frees the GPU). Use
  `run_in_background` for anything long.
- Another model: swap `--model` (e.g. the uncensored variant in `~/.pi/agent/models.json`).

## Modes

- **Read-only (default)**: the `--tools read,grep,find,ls` above. For research, review,
  summaries, drafts. Qwen cannot change anything.
- **Write**: replace `--tools ...` with `--tools read,grep,find,ls,edit,write` (add `bash` only
  if it must run commands). Only when the user asked Qwen to make changes. Use a clean git
  state or a worktree, then inspect `git diff` before accepting.

## Rules

- Treat the output as an untrusted draft: verify claims against the code, run tests on anything
  it wrote.
- Tell the user what Qwen did and what you checked.
- Don't delegate security-sensitive judgement or work where an unverified error is costly.
- If Qwen fails or gives junk, do the task yourself rather than retrying repeatedly.

## Troubleshooting

- Connection error: `curl localhost:11434/api/tags` — start Ollama / the gate.
- Unknown model: `pi --list-models qwen`.
