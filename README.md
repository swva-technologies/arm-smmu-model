<!-- SPDX-License-Identifier: MIT -->
# arm-smmu-model

A model of the Arm SMMU, version 3, written in Lean 4: which memory the SMMU reads for itself, and which memory every device behind it
reaches, over a trace of what a driver did. It holds no driver and no code that runs. Version `0.1.1`, Lean 4.37.1.

It is shared by the [seLe4n](https://github.com/swva-technologies/seLe4n) kernel, which controls the SMMU itself, and by
[odo-drive](https://github.com/swva-technologies/odo-drive), whose SMMU driver is proved against it. Neither depends on the other:
each pins this package by commit.

## What is in it

| Module | What it holds |
|--------|---------------|
| `ArmSmmu.Bus.Spec` | The words a model is written in: a trace of register writes and reads and of stores and loads, ranges, and `Hardware`, the general description of where a controller can get (`Hardware.At`, `Hardware.Follows`). |
| `ArmSmmu.Smmu.Spec` | The SMMU: its registers, the orders it carries out and what each lets it forget, the settings whose effect is not described (`Strange`), and its walks (`Begin`, `Step`) through a linear table of streams and stage 2 tables of 4 KiB pages. `hardware chip` is the whole description; `Reaches` and `Writes` say where a device may read and write now. |
| `ArmSmmu.Smmu.Theorems` | What follows: a flush forgets everything, and a confirmed `CMD_TLBI_S2_IPA` of one address leaves no stream reaching through it once the tables say so (`forgotten_unreached`). |
| `ArmSmmuAudit` | An example of every order with nothing strange, and an audit that fails the build if any declaration rests on an axiom beyond `propext`, `Classical.choice` and `Quot.sound`, or if anything but Lean's `Init` is imported. |

Every fact of the model has its section of Arm's standard in [`docs/SOURCES.md`](docs/SOURCES.md), and what it rests on is in
[`docs/ASSUMPTIONS.md`](docs/ASSUMPTIONS.md). The model errs on the side of the device: what the standard leaves open, the device may do.

## Using it

```toml
[[require]]
name = "ArmSmmu"
git = "https://github.com/swva-technologies/arm-smmu-model"
rev = "<a commit of main>"
```

Then `import ArmSmmu`. The package depends on nothing but Lean's core, so it adds nothing else to a build.

## Lean versions

The package builds with the toolchain in `lean-toolchain`, today the version seLe4n, odo-drive and Odo use. It uses only Lean's core,
and no `Std`, so it moves to a new Lean with little or no change. A user on another Lean pins the commit whose `lean-toolchain` matches
its own; each version of the package says its toolchain in this file and in `docs/changelog/`. No user waits for another to move: the
package keeps one commit per Lean version that anyone pins, and a user may move on its own time.

## Building

```bash
scripts/setup_lean.sh   # the pinned toolchain, checked by its hash
PATH="$HOME/.elan/bin:$PATH" lake build
```

## License

MIT, see [`LICENSE`](LICENSE).
