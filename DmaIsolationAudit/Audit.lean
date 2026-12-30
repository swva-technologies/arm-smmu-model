-- SPDX-License-Identifier: MIT
import Lean
import DmaIsolation
import DmaIsolationAudit.Examples

/-!
# Audit

Elaborating this file fails unless all of this holds, read from Lean's own environment and never from source text:

* **Axioms.** Every declaration in a `DmaIsolation` module rests on `propext`, `Classical.choice` and `Quot.sound` at most. That rules out
  `sorry`, a stray `axiom` and `native_decide`.
* **Imports.** Everything a `DmaIsolation` module reaches is `Init` or `DmaIsolation`.
* **Parts.** A module is either shared (`DmaIsolation.Bus`) or of one hardware (`DmaIsolation.<maker>.<hardware>`). A shared module
  imports no hardware's, and a hardware's imports only shared ones and its own.
* **Coverage.** Every file under `DmaIsolation/` is a module this audit loaded.
-/

namespace DmaIsolationAudit

open Lean Elab Command

/-- The axioms a proof may rest on. -/
def allowedAxioms : List Name := [``propext, ``Classical.choice, ``Quot.sound]

/-- The module a source path names, relative to the package's root. -/
def moduleOfPath (path : System.FilePath) : Name :=
  (path.withExtension "").components.foldl (fun n c => .str n c) .anonymous

/-- Every axiom that a declaration in `todo` reaches, and every name that cannot be looked up, which is no allowed axiom either. It
reads the terms themselves. -/
partial def axiomsReached (env : Environment) (todo : Array Name) : Array Name := Id.run do
  let mut todo := todo
  let mut seen : NameHashSet := {}
  let mut axioms : Array Name := #[]
  while !todo.isEmpty do
    let n := todo.back!
    todo := todo.pop
    if seen.contains n then continue
    seen := seen.insert n
    let some info := env.find? n
      | axioms := axioms.push n
        continue
    if info matches .axiomInfo _ then axioms := axioms.push n
    for c in info.getUsedConstantsAsSet do
      unless seen.contains c do todo := todo.push c
  return axioms

/-- The parts of `DmaIsolation` that name no hardware. -/
def sharedParts : List Name := [`Bus]

/-- What part of the package a module is in: `some []` if shared, `some [maker, hardware]` if of one hardware, and `none` if it fits
neither. -/
def partOf (module : Name) : Option (List Name) :=
  match module.components with
  | _ :: first :: rest =>
    if sharedParts.contains first then some []
    else match rest with
      | hardware :: _ :: _ => some [first, hardware]
      | _ => none
  | _ => none

/-- What is wrong with the parts a module of the package imports. -/
def partFaults (module : Name) (imports : Array Name) : Array String := Id.run do
  let mut faults : Array String := #[]
  let some mine := partOf module | return #[s!"{module} is neither shared nor of one hardware"]
  for imported in imports do
    unless imported.getRoot == `DmaIsolation do continue
    match partOf imported with
    | some [] => pure ()
    | some other =>
      if mine.isEmpty then faults := faults.push s!"{module} is shared and imports {imported}, which is of one hardware"
      else if other != mine then faults := faults.push s!"{module} imports {imported}, which is of another hardware"
    | none => faults := faults.push s!"{module} imports {imported}, which is neither shared nor of one hardware"
  return faults

-- The check refuses what it should.
example : partFaults `DmaIsolation.Bus.Spec #[`DmaIsolation.Arm.SmmuV3.Spec] ≠ #[] := by decide
example : partFaults `DmaIsolation.Arm.SmmuV3.Spec #[`DmaIsolation.Riscv.Iommu.Spec] ≠ #[] := by decide
example : partFaults `DmaIsolation.Arm.SmmuV3.Theorems #[`DmaIsolation.Arm.SmmuV3.Spec, `DmaIsolation.Bus.Spec] = #[] := by decide

run_cmd do
  let env ← getEnv
  let names := env.header.moduleNames
  let mut violations : Array String := #[]
  let mut reached : NameSet := {}
  let mut decls : Array Name := #[]
  -- Modules come after everything they import, so walking backwards meets every importer before what it imports.
  for i in (List.range names.size).reverse do
    let name := names[i]!
    let data := env.header.moduleData[i]!
    let mine := name.getRoot == `DmaIsolation
    unless mine || reached.contains name do continue
    for imp in data.imports do
      reached := reached.insert imp.module
    unless [`Init, `DmaIsolation].contains name.getRoot do
      violations := violations.push s!"{name} is reachable from DmaIsolation"
    unless mine do continue
    unless name == `DmaIsolation do
      violations := violations ++ partFaults name (data.imports.map (·.module))
    decls := decls ++ data.constNames
  if decls.isEmpty then
    violations := violations.push "no declaration of DmaIsolation found: the audit read nothing"
  for decl in decls do
    if let some (.axiomInfo _) := env.find? decl then
      violations := violations.push s!"{decl} is an axiom declaration"
  for ax in axiomsReached env decls do
    unless allowedAxioms.contains ax do
      violations := violations.push s!"DmaIsolation rests on {ax}"
  for file in (← System.FilePath.walkDir "DmaIsolation").filter (·.extension == some "lean") do
    unless names.contains (moduleOfPath file) do
      violations := violations.push s!"{file} is not imported from DmaIsolation"
  unless violations.isEmpty do
    throwError m!"DmaIsolation audit failed:\n{"\n".intercalate violations.toList}"
  logInfo m!"DmaIsolation audit: {decls.size} declarations, standard axioms and imports only"

end DmaIsolationAudit
