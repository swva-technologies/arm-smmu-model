-- SPDX-License-Identifier: MIT
import DmaIsolation.Arm.SmmuV3.Spec

/-!
# What follows from the model

* A flush forgets everything: entries, the table of streams and all addresses (`Flushes.forgets`), so what the SMMU may take a word for in
  one role it may take it for in any (`HeldEntry.held`, `HeldDescriptor.held`).
* **A confirmed `CMD_TLBI_S2_IPA` of one address leaves no stream reaching through it** (`forgotten_unreached`): once the tables in memory
  say that the address leads nowhere, a device whose entry has that name reaches nothing through it, unless the SMMU is `Lost`.
-/

namespace DmaIsolation.Arm.SmmuV3

variable {chip : Chip} {e : Event} {t : Trace}

/-- Forgetting more is implied by forgetting less. -/
theorem Forgets.mono {what what' : Act → Prop} (h : Forgets e t what) (m : ∀ a, what a → what' a) : Forgets e t what' := by
  obtain ⟨count, w, c, k, hk, hw⟩ := h
  exact ⟨count, w, c, k, hk, m _ hw⟩

/-- What an order does depends on its four words only. -/
theorem decode_congr {w w' : Nat → Nat} (h : ∀ j, j < 4 → w j = w' j) : decode w = decode w' := by
  simp only [decode, h 0 (by decide), h 1 (by decide), h 2 (by decide), h 3 (by decide)]

/-- The first order of a flush forgets all entries. -/
theorem decode_flush_entries : decode (flushOrder 0) = .entries 0 0 (2 ^ 32) := by decide

/-- The third forgets all addresses. -/
theorem decode_flush_addresses : decode (flushOrder 2) = .addressesAll := by decide

/-- The second and the fourth say when everything before is done. -/
theorem decode_flush_sync : decode (flushOrder 1) = .sync ∧ decode (flushOrder 3) = .sync := by decide

/-- A flush confirms its batch. -/
theorem Flushes.confirms (h : Flushes e t) : Confirms e t 4 flushOrder := by
  obtain ⟨new, v, rfl, hv, old, -, g⟩ := h
  exact ⟨old, new, v, rfl, hv, g⟩

/-- **A flush forgets everything.** -/
theorem Flushes.forgets (h : Flushes e t) :
    ForgetsTable e t ∧ (∀ stream, stream < 2 ^ 32 → ForgetsEntry chip e t stream) ∧ ∀ name first size, ForgetsAddresses e t name first size := by
  have c := h.confirms
  have s := decode_flush_sync
  have entries : Counts 4 flushOrder 0 := ⟨by decide, ⟨1, by decide, by decide, s.1⟩, fun x => by rw [decode_flush_entries] at x; exact x.elim⟩
  have addresses : Counts 4 flushOrder 2 := by
    refine ⟨by decide, ⟨3, by decide, by decide, s.2⟩, fun _ i hi x => ?_⟩
    have : i = 0 := by
      match i, hi with
      | 0, _ => rfl
      | 1, _ => rw [s.1] at x; exact x.elim
      | 2, _ => rw [decode_flush_addresses] at x; exact x.elim
      | 3, _ => rw [s.2] at x; exact x.elim
    subst this
    exact ⟨1, by decide, by decide, s.1⟩
  refine ⟨⟨4, _, c, 0, entries, 0, 0, decode_flush_entries⟩, fun stream hs => ⟨4, _, c, 0, entries, ?_⟩,
    fun _ _ _ => ⟨4, _, c, 2, addresses, .inl decode_flush_addresses⟩⟩
  rw [decode_flush_entries]
  exact ⟨0, 0, _, rfl, .inr rfl, Nat.zero_le _, by omega⟩

/-- A flush forgets all addresses. -/
theorem Flushes.forgetsAddresses (h : Flushes e t) (name first size : Nat) : ForgetsAddresses e t name first size :=
  (Flushes.forgets (chip := { reach := 0, ats := false, streamBits := 0, orderBits := 0, preset := false }) h).2.2 name first size

/-- Something held of some part of a trace that ends this one holds of this one, or of a part of the trace before. -/
theorem since_cons {P : Trace → Prop} {e : Event} {t : Trace} :
    (∃ l t', e :: t = l ++ t' ∧ P t') ↔ P (e :: t) ∨ ∃ l t', t = l ++ t' ∧ P t' := by
  constructor
  · rintro ⟨l, t', h, p⟩
    cases l with
    | nil => exact .inl (h ▸ p)
    | cons x l => injection h with _ h; exact .inr ⟨l, t', h, p⟩
  · rintro (p | ⟨l, t', rfl, p⟩)
    · exact ⟨[], _, rfl, p⟩
    · exact ⟨e :: l, t', rfl, p⟩

/-- Something held of some part of the empty trace holds of it. -/
theorem since_nil {P : Trace → Prop} : (∃ l t', ([] : Trace) = l ++ t' ∧ P t') ↔ P [] := by
  constructor
  · rintro ⟨l, t', h, p⟩
    obtain ⟨rfl, rfl⟩ := List.append_eq_nil_iff.mp h.symm
    exact p
  · exact fun p => ⟨[], [], rfl, p⟩

/-- **What is strange stays strange:** once what an SMMU does is not described, it is not described after any later event. -/
theorem Strange.cons {e : Event} {t : Trace} (h : Strange chip t) : Strange chip (e :: t) := by
  rcases h with s | s | s
  · exact .inl (since_cons.mpr (.inr s))
  · refine .inr (.inl ?_)
    cases e with
    | write r v => exact .inr s
    | _ => exact s
  · exact .inr (.inr (.inr s))

/-- A word that the SMMU may take for one of an entry it may take for any. Streams have 32 bits (5.2). -/
theorem HeldEntry.held {stream x v : Nat} (hs : stream < 2 ^ 32) : {t : Trace} → HeldEntry chip t stream x v → Held t x v
  | [], _ => trivial
  | _ :: _, .inl w => .inl w
  | _ :: _, .inr ⟨n, h⟩ => .inr ⟨fun f => n ((Flushes.forgets f).2.1 _ hs), HeldEntry.held hs h⟩

/-- A word that the SMMU may take for one of a descriptor it may take for any. -/
theorem HeldDescriptor.held {name first size x v : Nat} : {t : Trace} → HeldDescriptor t name first size x v → Held t x v
  | [], _ => trivial
  | _ :: _, .inl w => .inl w
  | _ :: _, .inr ⟨n, h⟩ => .inr ⟨fun f => n (f.forgetsAddresses _ _ _), HeldDescriptor.held h⟩

/-- After an order that counts and forgets what the name keeps for the device's address `at_`, a descriptor for that address is read
from memory as it is. -/
theorem HeldDescriptor.now {name at_ first size x v : Nat} (h : Forgets e t (· = .addressAt name at_)) (lo : first ≤ at_)
    (hi : at_ < first + size) (d : HeldDescriptor (e :: t) name first size x v) : Trace.Word (e :: t) x v :=
  d.elim id fun ⟨n, _⟩ => absurd (h.mono fun _ x => .inr (.inr ⟨at_, x, lo, hi⟩)) n

/-- Where the SMMU may be now, its walks may be. -/
theorem at_walks_of : ∀ {t : Trace} {p : (hardware chip).Place}, (hardware chip).At t p → (walks chip).At t p := by
  intro t p h
  induction h with
  | begins b => exact b
  | moves _ m => exact m.elim
  | stays e _ l ih => exact .stays e ih l

/-- **The SMMU may be at a place now** exactly where its walks may be. -/
theorem at_walks {t : Trace} {p : Place} : (hardware chip).At t p ↔ (walks chip).At t p :=
  ⟨at_walks_of, fun h => Hardware.At.begins (h := hardware chip) h⟩

/-- **After a confirmed `CMD_TLBI_S2_IPA` of an address,** a page under that name through the address is one that the tables in memory
lead to now, unless the SMMU is lost. -/
theorem page_forgotten {name at_ : Nat} (h : Forgets e t (· = .addressAt name at_)) (cut : Cut chip (e :: t) name at_) :
    ∀ {u : Trace} {q : (walks chip).Place}, (walks chip).At u q → u = e :: t → ∀ {first base size : Nat} {write : Bool},
      q = .page name first base size write → first ≤ at_ → at_ < first + size → Lost chip (e :: t) := by
  intro u q p
  induction p with
  | begins b =>
    rintro rfl _ _ _ _ rfl _ _
    cases b with
    | strange x => exact .inl fun _ => .strange x
    | twoLevel s b => exact .inl fun _ => .twoLevel s b
  | moves a s _ =>
    rintro rfl _ _ _ _ rfl lo hi
    cases s with
    | odd w v c n => exact .inr ⟨_, at_walks.mpr a, fun _ => .odd w v c n⟩
    | wild i l hh v o => exact .inr ⟨_, at_walks.mpr a, fun _ => .wild i l hh v o⟩
    | page i l _ v _ =>
      exact absurd v (by rw [cut _ _ _ _ _ _ (at_walks.mpr a) i lo hi (l.now h lo hi)]; decide)
  | stays _ _ l _ =>
    rintro hu _ _ _ _ rfl lo hi
    cases hu
    exact (l (show ForgetsAddresses e t name _ _ from h.mono fun _ x => .inr (.inr ⟨at_, x, lo, hi⟩))).elim

/-- **A confirmed `CMD_TLBI_S2_IPA` of one address leaves no stream reaching through it,** once the tables in memory say that the address
leads nowhere: a device whose entry may only have that name reaches nothing through the address, unless the SMMU is lost. -/
theorem forgotten_unreached {name at_ stream to : Nat} (h : Forgets e t (· = .addressAt name at_)) (cut : Cut chip (e :: t) name at_)
    (only : ∀ address n, (hardware chip).At (e :: t) (.entry stream address n) → n = name) (r : Reaches chip (e :: t) stream at_ to) :
    Lost chip (e :: t) := by
  obtain ⟨address, n, first, base, size, write, i, ae, ap, hi, hf, -⟩ := r
  obtain rfl := only _ _ ae
  exact page_forgotten h cut (at_walks.mp ap) rfl rfl (by omega) (by omega)

end DmaIsolation.Arm.SmmuV3
