-- SPDX-License-Identifier: MIT
import ArmSmmu.Bus.Spec
import ArmSmmu.Smmu.Spec
import ArmSmmu.Smmu.Theorems

/-!
# ArmSmmu

A model of the Arm SMMU, version 3: the memory that it reads for itself and the memory that every device behind it reaches, over a
trace of what a driver did. `docs/SOURCES.md` gives the section of Arm's standards for every fact.
-/
