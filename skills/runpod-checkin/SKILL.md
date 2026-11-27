---
name: runpod-checkin
description: Use when a Runpod pod is running a paid job and a monitor wakes up, a heartbeat fires, the user asks how a job is going, or a session is about to end; also when starting a background monitor or safety timer for a pod.
---

# Runpod check-ins, timers and monitors

Nothing on Runpod enforces a runtime or budget limit; a job that finishes into an interactive prompt keeps billing silently. Scripts: the runpod skill's `scripts/` directory, i.e. `S=<this skill's base dir>/../runpod/scripts` (`$S/rp-status`, `$S/rp-ssh`, `$S/rp-timer`). State: `${RP_STATE:-$HOME/.runpod/state}`.

## At every check-in

1. `$S/rp-status`. Exit 0 = OK, 1 = warnings (listed with `!!`), 2 = Runpod API unreadable (status unknown: say so, don't assume fine).
2. **Evaluate every active job, not just the one that woke you:** progress, best-so-far result, elapsed cost vs. the approved Max budget/Max runtime (read them from the run log), and whether anything idles at a prompt (idle = billed).
3. Probe real state: `$S/rp-ssh <pod> 'tmux capture-pane -pt <session> | tail -20; tail -n 20 <log>'`. A matched log string doesn't prove success, and a prompt drawn to the terminal never reaches the log; "log not growing" is a signal.
4. Write the check-in (numbers) to the run log, then report numbers to the user, not "healthy".
5. Before ending a session: `rp-status`, and tell the user what still bills.

## Safety timer (immediately after `pod create`)

```bash
$S/rp-timer arm <pod> <max-runtime-secs> [logfile]   # tell the user the printed wall-clock fire time
$S/rp-timer status ; $S/rp-timer cancel <pod>
```
`pod stop` (not delete) when pod uptime reaches the max; retries and logs each attempt. Runs **locally**: the pod-side API key can't stop the pod and `kill 1` inside it doesn't either. A suspend delays it until wake; a power-off loses it.

## Monitors

Start with the Bash tool's `run_in_background` (a plain `&` never wakes the agent, so check-ins silently slip). Example: exits on done, on failure, or after a 45-min heartbeat, and removes its PID file only on done so `rp-status` doesn't warn on success:

**Know what can wake you before you choose the mechanism.** A background process on the agent's own
machine never notifies it; it is a breadcrumb trail that only pays off at the next check-in. If the
harness offers a subagent/child-run tool whose completion wakes the session, use one as the watcher
(a long job is a long tool call in the child). Check the harness's ceiling first: pi-subagents kills a
child at **30 min**, and a killed watcher reports nothing at all. So give the child a self-imposed
stop comfortably inside the ceiling (20 min) and chain another if the job outlives it.

```bash
bash -c 'st=${RP_STATE:-$HOME/.runpod/state}/monitors; mkdir -p "$st"; pidf=$st/<name>.pid; echo $$ > "$pidf"
  while sleep 60; do
    out=$(<S>/rp-ssh <pod> "tail -n 200 <log>" 2>&1) || { echo "ssh failed: $out"; continue; }
    grep -q "<done-pattern>" <<<"$out" && { echo DONE; rm -f "$pidf"; exit 0; }
    grep -qE "Traceback|Error|Killed" <<<"$out" && { echo FAILED; tail -5 <<<"$out"; exit 1; }
    [ $SECONDS -gt 2700 ] && { echo HEARTBEAT; exit 0; }
  done'
```
- Confirm after launch and at every check-in: `kill -0 $(cat <state>/monitors/<name>.pid)`. Relaunch after a heartbeat.
- **PIDs live in files, never in `pgrep -f`/`pkill -f`**: those match the agent's own shell (its command line contains the pod id) and kill it.

## Keeping a multi-stage run moving (the GPU must not wait for the agent)

A pod at $9/hr costs $0.15 for every minute it idles while the agent labels, thinks or waits for a notification. Rules from a run where the user had to ask "are we still on track?" (2026-11-26):

- **One event, one notification.** Do not hide a 30-minute sequence behind one background job that reports at the end: the agent is blind and the user hears nothing. If the harness has an event monitor (Claude Code `Monitor`: each stdout line of a script is a notification), run a watcher that prints one line per stage start/end, per checkpoint, per error, plus a progress/ETA line every few minutes. Otherwise one background wait per stage.
- **Tell the user at each event** in a line or two with numbers (stage, result so far, elapsed cost, next event and when). A stretch of more than about 10 minutes with nothing said is too long.
- **Queue the next stage on the pod, not in the agent.** A tmux queue runs stages back to back. When the next stage depends on a decision, decide from the results already in hand and chain it behind the running stage (`while ! grep -q QUEUE-DONE progress.log; do sleep 3; done; <next>`), rather than waiting for the last result and then starting.
- **Prove the launch before queuing behind it.** Run the first stage until it reaches its first real step, then queue the rest. Five queued jobs that share one config error all fail in a minute, and the pod then idles until the agent looks.
- **Pull results as they are written** (the watcher does it), not at the end: required when the pod has no volume disk, and it lets local evaluation run while the pod trains.
- **Have the pod write a one-line-per-event `progress.log`** (start, end with exit code, last step, last loss, error count). Check-ins read that file, not a scroll of tqdm output.
- **Local network blips are normal** (`no route to host` from `runpodctl`, `rp-up` giving up after 300 s while the image is still pulling). A watcher must retry and report only repeated failures. `rp-api GET /pods/<id>` shows `runtime` and `ssh.direct` when `runpodctl pod get` says "initializing"; `RP_HOST`/`RP_PORT` then connect directly.

## Warnings

| `rp-status` warning | Action |
|---|---|
| no live safety timer | `rp-timer arm` now; tell the user the fire time |
| monitor DEAD while a pod runs | Relaunch (`run_in_background`), or remove its PID file if that run is done |
| log not updated for N min | Stalled, at a prompt, or crashed: inspect the tmux pane |
| cannot SSH | `runpodctl pod get <id> \| jq 'del(.env)'`, `runpodctl pod logs <id>` |
| ERROR state / network volumes listed | Can still bill; report to the user |
