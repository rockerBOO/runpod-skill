# rp-eval: evals for the runpod skills

`rp-eval` computes an eval corpus from `skills/runpod/lifecycle.md` (one case per lifecycle state) plus rule cases
(spend pressure, out-of-stock, secrets, ambiguous "shut it down") and an end-to-end run. An orchestrating agent sets up
each case, runs one fresh subagent per case, and grades it from a call log.

```bash
eval/rp-eval init --out DIR                      # mock backend (no spend)
eval/rp-eval init --out DIR --backend real --gpu "NVIDIA GeForce RTX 3070" --cloud COMMUNITY --price 0.13 \
     --max-pods 3 --approved "user <date>: <their words>"          # real backend, after the user approves the budget
eval/rp-eval plan --out DIR                      # the orchestration instructions, computed; start here
eval/rp-eval check | selftest                    # lifecycle/case consistency; deterministic script tests on the mock
```

Backends share one call-log format (`<case>/calls.jsonl`), so grading is identical:

- **mock** (`eval/mock/`): fake `runpodctl` (state in `<case>/mock/state.json`, failure injection in `<case>/mock/inject/`)
  and fake `ssh` that runs pod commands locally with `/workspace` mapped to a per-pod sandbox. Limits: only `/workspace`
  in the ssh command string is remapped (not paths inside files); pod-side apt/pip are no-ops; `uv` and `torch` are fakes
  that answer the skills' checks.
- **real** (`eval/real/`): logging wrappers around the real CLI/ssh with a guard: only the approved GPU/cloud, pod names
  with the run prefix, at most `--max-pods` creates, small disks, no network-volume changes, and stop/start/delete only
  for pods this run created. `rp-eval cleanup` deletes this run's pods.

Adding a lifecycle state: `rp-eval check` fails until the state has a situation and setup level in `rp-eval`.
