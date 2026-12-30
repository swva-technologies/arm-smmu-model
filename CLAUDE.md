<!-- SPDX-License-Identifier: MIT -->
# CLAUDE.md: dma-isolation project rules

These rules bind every contributor, human or agent. This file holds durable rules only.

## What this project is

Lean 4 models of the hardware that limits which memory a device reaches by DMA, today the Arm SMMU of version 3: what it reads and
where it lets devices go. It is a description of hardware, used by seLe4n and odo-drive to state what their own code must do. It holds no driver and no code that runs. Lean 4.37.1, version `0.2.1`.

## Rules

- **No `sorry`, `admit`, `axiom` or `native_decide`.** Only `propext`, `Classical.choice` and `Quot.sound`. `DmaIsolationAudit` checks it.
- **One shared part, one folder for each hardware.** `DmaIsolation.Bus` names no maker and imports no hardware's folder; a
  hardware's folder imports only the shared part and itself. A definition moves into the shared part only when two hardware use it.
- **Lean's core only.** No `Std`, no Mathlib, no other package. The audit checks the imports.
- **Every fact cites its source.** A definition that says what the hardware does has a row in `docs/SOURCES.md` with the section of IHI
  0070 or DDI 0487 it comes from. Where the standard leaves something open, take the side of the device: it may touch more.
- **A meaning changes only in a pull request that says so.** Users' proofs rest on this model. If a definition is false or too strong,
  stop and report it to the maintainer; never weaken it quietly. Say in the pull request which facts got stronger and which weaker.
- **What is not described is `Strange` or leads anywhere.** Never describe a setting by guessing.
- **Every order has an example** in `DmaIsolationAudit/Examples.lean` with nothing strange.
- `autoImplicit` is off and every declaration has a docstring. Files begin with an `SPDX-License-Identifier: MIT` line.
- **Every pull request raises the version**: `lakefile.toml`, `README.md`, this file, and a new entry in `docs/changelog/` of at most
  ten lines. A breaking change raises the minor version while the project is 0.x.
- Build with `lake build` before every pull request; it runs the audit and the examples.
- Never put a `claude.ai/code/session_*` link in a commit, pull request or document.
- If you find a possible vulnerability here, or in a user of this model, stop and tell the maintainer. Do not fix it silently.
