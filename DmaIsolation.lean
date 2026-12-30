-- SPDX-License-Identifier: MIT
import DmaIsolation.Bus.Spec
import DmaIsolation.Arm.SmmuV3.Spec
import DmaIsolation.Arm.SmmuV3.Theorems

/-!
# DmaIsolation

What limits the memory that a device reaches by DMA, described from the hardware's standards. `DmaIsolation.Bus` is shared: the
words for a trace of what a driver did, and the one general answer to "what can a device touch?". Each hardware has a folder of its
own: today `DmaIsolation.Arm.SmmuV3`, the Arm SMMU of version 3. `docs/SOURCES.md` gives the section of the standard for every fact.
-/
