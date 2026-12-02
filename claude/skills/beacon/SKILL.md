---
name: beacon
description: "Send push notifications to the user's phone, pause and ask human-in-the-loop questions (yes/no, choices, text input), or wire notification alerts into automations via the Beacon server. Activate whenever the user asks to 'notify me', 'let me know when done', 'talk to me directly', 'ping my phone', or when /beacon is invoked."
argument-hint: [notify|ask|choice|status|config] [text...]
allowed-tools: Bash, Read, Write, AskUserQuestion
version: 1.0.0
---

# Beacon: Notifications & Human-in-the-Loop for Claude Code

This skill connects Claude Code to **Beacon**, a self-hosted tailnet notification channel and async human-in-the-loop (HITL) prompt inbox.
Beacon sends Web Push notifications to the user's phone and lets them approve, choose, or type responses directly from the Beacon PWA.

---

## 1. First-Time Setup & Configuration

Before sending alerts or asking questions, verify that Beacon is configured:

1. **Check for configuration**:
   - Inspect `$HOME/.config/beacon/config.json` or check if `$BEACON_URL` is set in the environment.
   - If `config.json` exists, read the server URL:
     ```bash
     python3 -c "import json, os; print(json.load(open(os.path.expanduser('~/.config/beacon/config.json'))).get('url', ''))" 2>/dev/null || true
     ```

2. **If NOT configured (or configured server is unreachable)**:
   - Ask the user for the server address using `AskUserQuestion` (or by asking directly in the prompt):
     > "Where is your Beacon server running? (e.g. `https://<tailscale-machine>:8450` or `http://localhost:8450`)"
   - Once the user provides the URL (e.g. `URL`):
     - Strip any trailing slash.
     - Validate connectivity:
       ```bash
       curl -k -s -o /dev/null -w "%{http_code}" "$URL/health"
       ```
       (Returns `200` if reachable).
     - Save the configuration to `~/.config/beacon/config.json`:
       ```bash
       mkdir -p ~/.config/beacon
       cat <<'EOF' > ~/.config/beacon/config.json
       {
         "url": "$URL",
         "channel": "claude-code"
       }
       EOF
       ```
     - Register the `claude-code` channel:
       ```bash
       curl -k -s -X POST "$URL/api/channels/register" \
         -H "Content-Type: application/json" \
         -d '{"id": "claude-code", "name": "Claude Code", "icon": "bot", "color": "#d9580d"}'
       ```
     - Inform the user:
       > "✓ Beacon configured at `$URL` on channel `claude-code`."

---

## 2. Slash Command Handling (`/beacon`)

When `/beacon` is invoked, inspect `$ARGUMENTS` (or `$1`, `$2`, etc.):

### A. `/beacon notify <message>`
Send a fire-and-forget notification to the user's phone.
```bash
BEACON_URL=$(python3 -c "import json, os; print(json.load(open(os.path.expanduser('~/.config/beacon/config.json')))['url'])")
curl -k -s -X POST "$BEACON_URL/api/notify" \
  -H "Content-Type: application/json" \
  -d '{"channel": "claude-code", "title": "Claude Code", "body": "'"<message>"'", "urgency": "normal"}'
```
Notify the user that the push notification was dispatched.

### B. `/beacon ask "<question>"`
Ask a question and **pause execution** until the user answers on their phone.
Beacon will keep the HTTP connection open (`?wait=true`) until the user responds or the timeout expires (default 300s):

1. **If yes/no question**:
   ```bash
   BEACON_URL=$(python3 -c "import json, os; print(json.load(open(os.path.expanduser('~/.config/beacon/config.json')))['url'])")
   curl -k -s -X POST "$BEACON_URL/api/request?wait=true&timeout=300" \
     -H "Content-Type: application/json" \
     -d '{"channel": "claude-code", "title": "Approval Required", "prompt": "'"<question>"'", "type": "boolean"}'
   ```
2. **If open-ended text question**:
   ```bash
   BEACON_URL=$(python3 -c "import json, os; print(json.load(open(os.path.expanduser('~/.config/beacon/config.json')))['url'])")
   curl -k -s -X POST "$BEACON_URL/api/request?wait=true&timeout=300" \
     -H "Content-Type: application/json" \
     -d '{"channel": "claude-code", "title": "Question from Claude", "prompt": "'"<question>"'", "type": "text"}'
   ```
Parse the JSON response `.response` or `.response_text` and report it back to the conversation.

### C. `/beacon choice "<question>" <option1> <option2> ...`
Present multiple options for the user to tap on their phone:
```bash
BEACON_URL=$(python3 -c "import json, os; print(json.load(open(os.path.expanduser('~/.config/beacon/config.json')))['url'])")
curl -k -s -X POST "$BEACON_URL/api/request?wait=true&timeout=300" \
  -H "Content-Type: application/json" \
  -d '{
    "channel": "claude-code",
    "title": "Decision Needed",
    "prompt": "'"<question>"'",
    "type": "choice",
    "options": ["opt1", "opt2", "opt3"]
  }'
```

### D. `/beacon status`
Check inbox activity and channel statistics:
```bash
BEACON_URL=$(python3 -c "import json, os; print(json.load(open(os.path.expanduser('~/.config/beacon/config.json')))['url'])")
curl -k -s "$BEACON_URL/api/bootstrap"
```
Print the number of pending prompts, unread notifications, and registered channels.

### E. `/beacon config [url]`
If a URL is provided, validate and update `~/.config/beacon/config.json`.
Otherwise, print the current config.

---

## 3. Autonomous Usage (Without Explicit `/beacon`)

When running in non-interactive sessions or long autonomous coding loops:

1. **Long-running Task Completion**:
   - If a background build, long test suite, or complex refactor takes more than ~2 minutes, send a Beacon notification upon completion:
     > `curl -k -s -X POST "$BEACON_URL/api/notify" ...`
2. **Critical Human-in-the-Loop Decisions**:
   - When about to perform a high-impact or destructive action (dropping tables, force-pushing, discarding uncommitted git changes, deleting resources):
     - Do NOT guess.
     - Call `POST /api/request?wait=true` to buzz the user's phone.
     - If the user approves, proceed. If they reject, stop safely.
3. **Ambiguity Resolution**:
   - If multiple architectural options exist and the user may be away from the terminal, send a `choice` prompt.

---

## 4. Conversational Requests & Automations

When the user asks you to:
- **"Let me know when this is done"** / **"notify me when finished"**:
  Run the command/build/task, and immediately on completion send a push alert:
  ```bash
  BEACON_URL=$(python3 -c "import json, os; print(json.load(open(os.path.expanduser('~/.config/beacon/config.json')))['url'])")
  curl -k -s -X POST "$BEACON_URL/api/notify" \
    -H "Content-Type: application/json" \
    -d '{"channel": "claude-code", "title": "Task Finished", "body": "Finished: <task summary>", "urgency": "normal"}'
  ```
- **"Talk to me directly"** / **"Ask me on my phone"**:
  Use `POST /api/request?wait=true&timeout=300` to pause execution and buzz the user's phone directly. Once answered in the PWA, resume with their response.
- **"Wire this into an automation / cron / git hook"**:
  Provide or embed the direct curl call into their script without needing external libraries:
  ```bash
  # Send alert from any bash script or cron:
  curl -d "Deploy succeeded" "https://<beacon-host>:8450/api/notify"

  # Pipe failure logs directly from a CI or build command:
  ./test-suite.sh 2>&1 | curl -X POST "https://<beacon-host>:8450/api/notify?title=Test+Failed&urgency=urgent" --data-binary @-
  ```

