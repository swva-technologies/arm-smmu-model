<!-- SPDX-License-Identifier: MIT -->
# What the model assumes

The model is a description of hardware, so what it says rests on a few things that no proof can give. Each is named here, and none is
a Lean axiom: a theorem that needs one takes it as a hypothesis, or the user of the package states it as a duty of its own.

- **A1. A device follows what the driver wrote.** A device that wrote an address into its own descriptor and then followed it could as
  well have used that address at once, and no driver can prevent that (`DmaIsolation.Bus.Spec`).
- **A2. The SMMU sees what the driver stored.** `Trace.Word` is what the SMMU reads. That holds when the SMMU's reads of its tables and
  queue are coherent with the processor's writes, or when the driver cleans its writes to the point of coherency before it tells the
  SMMU (`SMMU_IDR0.COHACC`, `SMMU_CR1`, 3.5.2, 3.21.3.1), and when it orders its stores before the write of `SMMU_CMDQ_PROD` with a
  barrier. The same holds of the stage 2 walk: the STE's S2IR0, S2OR0 and S2SH0 say how it reads descriptors, and the driver chooses
  them so that it reads what was stored.
- **A3. The SMMU is handed over shut.** It translates nothing, `SMMU_GBPA` refuses every request and is settled, no interrupt is on,
  no table or queue is fixed by its maker, nothing it took in before is still on its way, and its caches hold nothing that a
  later configuration could use. The extended command queues (ECMDQ), HDBSS, HACDBS and the message interrupts of the performance
  monitors are off, and the SMMU keeps STEs nowhere but in memory (no Embedded Implementation, 5.2). Whoever hands it over sees to
  that; the driver checks what it can read.
- **A4. The hardware does what its registers and orders are documented to do,** in IHI 0070 H.a and DDI 0487 N.a, as `docs/SOURCES.md`
  reads them. Errata of a particular part are outside this model.
- **A5. Firmware's own streams are firmware's.** The model describes the Non-secure programming interface only. What runs in the
  Secure world, and the streams it owns, may reach memory by ways this model does not see.
