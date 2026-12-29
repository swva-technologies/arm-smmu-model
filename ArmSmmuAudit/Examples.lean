-- SPDX-License-Identifier: MIT
import ArmSmmu

/-!
# An example of each order, with nothing strange

For each order that the model describes, a driver sets the queue up, turns it on, sees that it is on, writes the order and a
`CMD_SYNC` after it, and reads that the SMMU is past both. Each example shows that nothing in the trace is `Strange`, and what the
SMMU then shows that it forgot. `CMD_TLBI_EL2_ALL` writes nothing and forgets nothing here.
-/

namespace ArmSmmuAudit

-- The examples unfold every register by one list of names, which each proof needs only part of.
set_option linter.unusedSimpArgs false

open ArmSmmu

/-- An SMMU that the examples use. -/
def chip : Chip := { reach := 48, ats := false, streamBits := 16, preset := false }

/-- Where the queue of orders is. -/
def queue : Nat := 0x10000

/-- The words that the driver stores: the order, then a `CMD_SYNC`. -/
def words (order : List Nat) : List Nat := order ++ [0x46, 0, 0, 0]

/-- Word `j` of order `k`. -/
def given (order : List Nat) (k j : Nat) : Nat := (words order).getD (4 * k + j) 0

/-- The trace up to the order: the queue set up and turned on, and the orders stored. -/
def before (order : List Nat) : Trace :=
  [.store queue (words order) 0, .read controlDone 8, .write control 8, .write ordersDone 0, .write ordersEnd 0, .write ordersHigh 0,
    .write ordersLow (queue + 2)]

/-- The trace once the driver said that there are two orders. -/
def told (order : List Nat) : Trace := .write ordersEnd 2 :: before order

/-- The trace once the SMMU said that it is past both. -/
def confirmed (order : List Nat) : Trace := .read ordersDone 2 :: told order

/-- What a stored word is. -/
theorem wrote_store {a last m : Nat} {ws : List Nat} {r : Trace} (hm : m < ws.length) :
    Trace.Wrote (.store a ws last :: r) (a + 4 * m) (ws.getD m 0) := by
  have h : (a ≤ a + 4 * m ∧ a + 4 * m < a + 4 * ws.length ∧ (a + 4 * m - a) % 4 = 0) := ⟨by omega, by omega, by omega⟩
  simp only [Trace.Wrote, h, and_self, ↓reduceIte]
  have e : (a + 4 * m - a) / 4 = m := by omega
  rw [e, List.getD_eq_getElem?_getD, List.getElem?_eq_getElem hm]
  rfl

/-- Nothing in these traces is strange. -/
theorem plain_trace (order : List Nat) : ¬ Strange chip (confirmed order) := by
  simp [Strange, chip, confirmed, told, before, Register, Trace.Register, Hasty, Settled, Unruly, Wrong, Guarded, bits, bit,
    queue, Nat.testBit, ArmSmmu.control, controlDone, attributes, options, bypass, interrupts, streamsLow, streamsHigh, streamsSize, ordersLow, ordersHigh, ordersEnd, ordersDone]

/-- The SMMU confirms the two orders. -/
theorem confirms (order : List Nat) (h : order.length = 4) : Confirms (.read ordersDone 2) (told order) 2 (given order) := by
  refine ⟨0, 2, rfl, [], before order, queue, rfl, ?_⟩
  refine ⟨fun _ x => (nomatch x), ?idle, by decide, by decide, by decide, rfl, ?queue, ?wrote⟩
  case idle =>
    refine ⟨[.store queue (words order) 0, .read controlDone 8, .write ArmSmmu.control 8], _, .inl rfl, ?_, ?_⟩
    · simp [Register, Trace.Register, ArmSmmu.control, controlDone, attributes, options, bypass, interrupts, streamsLow, streamsHigh, streamsSize, ordersLow, ordersHigh, ordersEnd, ordersDone]
    · intro e he r v hv
      simp only [List.mem_cons, List.not_mem_nil, or_false] at he
      rcases he with rfl | rfl | rfl <;> cases hv <;> decide
  case queue =>
    exact ⟨8, queue + 2, 0, by simp [before, Register, Trace.Register, ArmSmmu.control, controlDone, attributes, options, bypass, interrupts, streamsLow, streamsHigh, streamsSize, ordersLow, ordersHigh, ordersEnd, ordersDone], by decide,
      by simp [before, Register, Trace.Register, ArmSmmu.control, controlDone, attributes, options, bypass, interrupts, streamsLow, streamsHigh, streamsSize, ordersLow, ordersHigh, ordersEnd, ordersDone], by simp [before, Register, Trace.Register, ArmSmmu.control, controlDone, attributes, options, bypass, interrupts, streamsLow, streamsHigh, streamsSize, ordersLow, ordersHigh, ordersEnd, ordersDone], by decide,
      by decide⟩
  case wrote =>
    intro k hk j hj
    have hl : (words order).length = 8 := by simp [words, h]
    have := wrote_store (a := queue) (last := 0) (r := (before order).tail) (ws := words order) (m := 4 * k + j) (by omega)
    have e : queue + 16 * ((0 + k) % 4) + 4 * j = queue + 4 * (4 * k + j) := by omega
    rw [e]
    exact this

/-- The second order says when the first is done. -/
theorem given_sync (order : List Nat) (h : order.length = 4) : decode (given order 1) = .sync := by
  have e : ∀ j, given order 1 j = [0x46, 0, 0, 0].getD j 0 := fun j => by
    unfold given words
    rw [List.getD_eq_getElem?_getD, List.getD_eq_getElem?_getD, List.getElem?_append_right (by omega), h]
    congr 2
    omega
  simp only [decode, e]
  decide

/-- The first order counts, whatever it is. -/
theorem counts (order : List Nat) (h : order.length = 4) : Counts 2 (given order) 0 := by
  refine ⟨by decide, ⟨1, by decide, by decide, given_sync order h⟩, fun x i hi y => ?_⟩
  match i, hi with
  | 0, _ => cases hd : decode (given order 0) <;> rw [hd] at x y <;> first | exact x.elim | exact y.elim
  | 1, _ => rw [given_sync order h] at y; exact y.elim

/-- What the first order does. -/
theorem first_does (order : List Nat) (h : order.length = 4) : decode (given order 0) = decode (fun j => order.getD j 0) := by
  apply decode_congr
  intro j hj
  unfold given words
  rw [List.getD_eq_getElem?_getD, List.getD_eq_getElem?_getD, List.getElem?_append_left (by omega)]
  simp

/-- The SMMU forgets what the first order says. -/
theorem forgets (order : List Nat) (h : order.length = 4) :
    Forgets (.read ordersDone 2) (told order) (· = decode (fun j => order.getD j 0)) :=
  ⟨2, _, confirms order h, 0, counts order h, first_does order h⟩

/-- `CMD_CFGI_STE` of stream 5 forgets its entry. -/
example : ¬ Strange chip (confirmed [0x03, 5, 1, 0]) ∧ Forgets (.read ordersDone 2) (told [0x03, 5, 1, 0]) (· = .entries 5 1) :=
  ⟨plain_trace _, by have := forgets [0x03, 5, 1, 0] rfl; simpa [decode] using this⟩

/-- `CMD_CFGI_STE_RANGE` of the sixteen streams around stream 5 forgets their entries. -/
example : ¬ Strange chip (confirmed [0x04, 5, 3, 0]) ∧ Forgets (.read ordersDone 2) (told [0x04, 5, 3, 0]) (· = .entries 0 16) :=
  ⟨plain_trace _, by have := forgets [0x04, 5, 3, 0] rfl; simpa [decode] using this⟩

/-- `CMD_CFGI_ALL` forgets every entry and the table of streams. -/
example : ¬ Strange chip (confirmed [0x04, 0, 31, 0]) ∧ ForgetsTable (.read ordersDone 2) (told [0x04, 0, 31, 0]) :=
  ⟨plain_trace _, (forgets [0x04, 0, 31, 0] rfl).mono fun a x => ⟨0, by rw [x]; decide⟩⟩

/-- `CMD_TLBI_NSNH_ALL` forgets all addresses. -/
example : ¬ Strange chip (confirmed [0x30, 0, 0, 0]) ∧ Forgets (.read ordersDone 2) (told [0x30, 0, 0, 0]) (· = .addressesAll) :=
  ⟨plain_trace _, by have := forgets [0x30, 0, 0, 0] rfl; simpa [decode] using this⟩

/-- `CMD_TLBI_S12_VMALL` of name 7 forgets its addresses. -/
example : ¬ Strange chip (confirmed [0x28, 7, 0, 0]) ∧ Forgets (.read ordersDone 2) (told [0x28, 7, 0, 0]) (· = .addressesOf 7) :=
  ⟨plain_trace _, by have := forgets [0x28, 7, 0, 0] rfl; simpa [decode] using this⟩

/-- `CMD_TLBI_S2_IPA` of name 7 and the address 1 GiB forgets what the name keeps for it. -/
example : ¬ Strange chip (confirmed [0x2a, 7, 0x40000000, 0]) ∧
    Forgets (.read ordersDone 2) (told [0x2a, 7, 0x40000000, 0]) (· = .addressAt 7 0x40000000) :=
  ⟨plain_trace _, by have := forgets [0x2a, 7, 0x40000000, 0] rfl; simpa [decode] using this⟩

/-- `CMD_TLBI_EL2_ALL` writes nothing, and forgets nothing here. -/
example : ¬ Strange chip (confirmed [0x20, 0, 0, 0]) ∧ Harmless (fun j => [0x20, 0, 0, 0].getD j 0) ∧
    decode (fun j => [0x20, 0, 0, 0].getD j 0) = .other :=
  ⟨plain_trace _, by decide, by decide⟩

end ArmSmmuAudit
