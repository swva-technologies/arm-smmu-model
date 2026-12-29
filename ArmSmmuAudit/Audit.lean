-- SPDX-License-Identifier: MIT
import Lean
import ArmSmmu
import ArmSmmuAudit.Examples

/-!
# Audit

Elaborating this file fails unless all of this holds, read from Lean's own environment and never from source text:

* **Axioms.** Every declaration in an `ArmSmmu` module rests on `propext`, `Classical.choice` and `Quot.sound` at most. That rules out
  `sorry`, a stray `axiom` and `native_decide`.
* **Imports.** Everything an `ArmSmmu` module reaches is `Init` or `ArmSmmu`.
* **Coverage.** Every file under `ArmSmmu/` is a module this audit loaded.
-/

namespace ArmSmmuAudit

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
    let mine := name.getRoot == `ArmSmmu
    unless mine || reached.contains name do continue
    for imp in data.imports do
      reached := reached.insert imp.module
    unless [`Init, `ArmSmmu].contains name.getRoot do
      violations := violations.push s!"{name} is reachable from ArmSmmu"
    unless mine do continue
    decls := decls ++ data.constNames
  if decls.isEmpty then
    violations := violations.push "no declaration of ArmSmmu found: the audit read nothing"
  for decl in decls do
    if let some (.axiomInfo _) := env.find? decl then
      violations := violations.push s!"{decl} is an axiom declaration"
  for ax in axiomsReached env decls do
    unless allowedAxioms.contains ax do
      violations := violations.push s!"ArmSmmu rests on {ax}"
  for file in (← System.FilePath.walkDir "ArmSmmu").filter (·.extension == some "lean") do
    unless names.contains (moduleOfPath file) do
      violations := violations.push s!"{file} is not imported from ArmSmmu"
  unless violations.isEmpty do
    throwError m!"ArmSmmu audit failed:\n{"\n".intercalate violations.toList}"
  logInfo m!"ArmSmmu audit: {decls.size} declarations, standard axioms and imports only"

end ArmSmmuAudit
