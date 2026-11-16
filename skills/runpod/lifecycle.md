# Pod/job lifecycle: the source of truth

Every Runpod job moves through these states. The workflow in `SKILL.md`, the check-in skill and the scripts' `NEXT:` hints all follow this file. If behaviour changes, change it here first.

- **Decides:** `user` means stop and ask: nothing moves on without the user's explicit answer, written to the run log. `agent` means the agent proceeds; `agent-now` means proceed immediately, before anything else.
- **Hint** is printed by the scripts as `NEXT: ...` (stderr; `RP_HINTS=0` silences it). Placeholders: `{pod}`, `{fire}` (timer fire time), `{dst}` (remote path), `{log}`. Hints never authorize spending or deleting; the "Decides" column does.
- The table is parsed by the scripts: one row per state, no `|` inside cells, state names in backticks.

```
planned ──user──▶ approved ──▶ created ──now──▶ timed ──▶ bootstrapped ──▶ synced ──▶ env-ready ──▶ running
   ▲                 │                                                                              │
   └── create-failed ◀┘   no-ssh ──user──▶ (delete, re-plan)              ┌───────────┬─────────┬────┴──────────┐
                                                                         done   idle-at-prompt  failed     stalled
                                                                           └─────┬─────┘         └──user──┬─┘
                                                                           outputs-pulled ◀───────────────┘
                                                                                  │ user
                                                                         stopped ─┴─ deleted ──▶ clean
```

## States

| State | Detected by | Next | Decides | Hint |
|---|---|---|---|---|
| `planned` | plan (template in SKILL.md) presented, no yes in the run log | approved | user | Wait for the user's explicit yes to this plan; write it to the run log before any create |
| `approved` | user's yes for this exact plan in the run log | created, create-failed | agent | Create the pod as planned (name it), then arm the timer immediately |
| `create-failed` | `pod create` error, e.g. 400 no instances available | created, planned | agent | Retry the same GPU, tier and price pinned to a datacenter from gpu list; anything else goes back to the user as options |
| `created` | pod exists, no live timer in `$RP_STATE/timers` | timed | agent-now | Arm the safety timer now: rp-timer arm {pod} <max-runtime-secs from the plan> |
| `timed` | live timer, `rp-up` not yet run | bootstrapped, no-ssh | agent | Tell the user the timer stops {pod} at {fire}; then rp-up {pod} |
| `no-ssh` | `pod get .ssh` empty after 5 min or ssh fails | planned | user | Record ssh info and pod logs; ask the user whether to delete this pod and re-plan |
| `bootstrapped` | `rp-up` exited 0 | synced | agent | Push code: rp-sync {pod} <dir>; then verify with rp-ssh {pod} ls |
| `synced` | `rp-ssh ls` shows the files at {dst} | env-ready | agent | Verify: rp-ssh {pod} ls {dst}; install Python deps per runpod-python-env |
| `env-ready` | verification line shows image torch with CUDA True | running | agent | Launch in tmux logging to /workspace/<job>.log; start a monitor with run_in_background (runpod-checkin) |
| `running` | job log growing; monitor alive | done, idle-at-prompt, failed, stalled | agent | Check in per runpod-checkin: rp-status, tmux pane, numbers vs budget, all jobs |
| `done` | done pattern in the log; process exited | outputs-pulled | agent | Pull outputs: rp-sync {pod} --pull <remote> <local>; verify the local copy |
| `idle-at-prompt` | prompt in the tmux pane; log not growing | outputs-pulled | agent | Still billing: pull outputs, then ask the user what to answer or whether to stop |
| `failed` | error pattern in the log or pane; process exited | outputs-pulled, running | user | Report the exact error to the user and ask; no method-changing workarounds |
| `stalled` | log not updated for 15 min; process alive | running, failed | user | Inspect the tmux pane and report to the user with numbers; ask before killing anything |
| `outputs-pulled` | local copy or upload verified | stopped, deleted | user | Ask the user: stop (volume kept and billed) or delete (gone); then rp-timer cancel {pod} |
| `stopped` | runtimeStatus stopped or exited; volume still bills | deleted, timed | user | The volume still bills; ask the user before start (re-arm the timer) or delete |
| `deleted` | pod gone from pod list | clean | agent | Run rp-status; tell the user what still bills (network volumes, other pods) |
| `clean` | rp-status: no running pods, no unexpected volumes, OK | none | agent | Report total runtime and cost to the user and write them to the run log |
