<!-- SPDX-License-Identifier: MIT -->
# dma-isolation

Models, in Lean 4, of the hardware that limits which memory a device reaches by DMA: which memory that hardware reads for itself, and
which memory every device behind it reaches, over a trace of what a driver did. It holds no driver and no code that runs. Version
`0.2.0`, Lean 4.37.1. Today it describes one hardware, the Arm SMMU of version 3.

It is shared by the [seLe4n](https://github.com/swva-technologies/seLe4n) kernel, which controls the hardware itself, and by
[odo-drive](https://github.com/swva-technologies/odo-drive), whose SMMU driver is proved against it. Neither depends on the other:
each pins this package by commit.

## What is in it

| Module | What it holds |
|--------|---------------|
| `DmaIsolation.Bus.Spec` | Shared by every hardware. The words a model is written in: a trace of register writes and reads and of stores and loads, ranges, and `Hardware`, the general description of where a controller can get (`Hardware.At`, `Hardware.Follows`). |
| `DmaIsolation.Arm.SmmuV3.Spec` | The Arm SMMU of version 3: its registers, the orders it carries out and what each lets it forget, the settings whose effect is not described (`Strange`), and its walks (`Begin`, `Step`) through a linear table of streams and stage 2 tables of 4 KiB pages. `hardware chip` is the whole description; `Reaches` and `Writes` say where a device may read and write now. |
| `DmaIsolation.Arm.SmmuV3.Theorems` | What follows: a flush forgets everything, and a confirmed `CMD_TLBI_S2_IPA` of one address leaves no stream reaching through it once the tables say so (`forgotten_unreached`). |
| `DmaIsolationAudit` | An example of every order with nothing strange, and an audit that fails the build if any declaration rests on an axiom beyond `propext`, `Classical.choice` and `Quot.sound`, if anything but Lean's `Init` is imported, or if the shared part imports a hardware's (or one hardware another's). |

Every fact of the model has its section of the hardware's standard in [`docs/SOURCES.md`](docs/SOURCES.md), and what it rests on is in
[`docs/ASSUMPTIONS.md`](docs/ASSUMPTIONS.md). The model errs on the side of the device: what the standard leaves open, the device may do.

## Adding another hardware

The shared part fits any hardware of this kind, because each one works the same way at the level it states: software installs tables
for a device, the hardware walks them from a register, software issues an invalidation, a later order confirms that it is complete,
and after that the hardware reaches nothing through what was invalidated. The RISC-V IOMMU (device directory, `IOTINVAL`,
`IODIR.INVAL_DDT`, completion by `IOFENCE.C`) and Intel VT-d (context entries, context-cache and IOTLB invalidation, completion by an
invalidation wait descriptor) were read for this; neither is modelled yet.

To add one:

1. Make a folder `DmaIsolation/<maker>/<hardware>/` with a `Spec.lean` in the namespace `DmaIsolation.<maker>.<hardware>`, and a
   `Theorems.lean` if anything is proved about it. Import only `DmaIsolation.Bus` and the folder's own files; the audit refuses more.
2. Describe it as a `Hardware`: where its walks begin, how they step, and which confirmed order makes each place leave. Settings the
   standard does not describe, or that the driver may not make, are that hardware's own `Strange`, and lead anywhere.
3. Give every fact a row in `docs/SOURCES.md` with its section, an example of every order in `DmaIsolationAudit/Examples.lean` with
   nothing strange, and import the new files from `DmaIsolation.lean`.
4. Move a definition into `DmaIsolation.Bus` only when two hardware models use it.

## Using it

```toml
[[require]]
name = "DmaIsolation"
git = "https://github.com/swva-technologies/arm-smmu-model"
rev = "<a commit of main>"
```

Then `import DmaIsolation`. The repository is to be renamed `dma-isolation`; GitHub then forwards the old address. The package depends on nothing but Lean's core, so it adds nothing else to a build.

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
