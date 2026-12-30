-- SPDX-License-Identifier: MIT
import DmaIsolation

/-!
# An example of each order, with nothing strange

For each order that the model describes, a driver sets the queue up, fills its four places with the order and three `CMD_SYNC`s, turns
it on, sees that it is on, says that there are two orders, and reads that the SMMU is past both. Each example shows that nothing in the trace is `Strange`, and what the
SMMU then shows that it forgot. `CMD_TLBI_EL2_ALL` writes nothing and forgets nothing here.
-/

namespace DmaIsolationAudit

-- The examples unfold every register by one list of names, which each proof needs only part of.
set_option linter.unusedSimpArgs false

open DmaIsolation DmaIsolation.Arm.SmmuV3

/-- An SMMU that the examples use. -/
def chip : Chip := { reach := 48, ats := false, streamBits := 16, orderBits := 8, preset := false }

/-- Where the queue of orders is. -/
def queue : Nat := 0x10000

/-- The words that the driver stores: the order, then a `CMD_SYNC` in each other place, so that nothing in the queue is strange. -/
def words (order : List Nat) : List Nat := order ++ [0x46, 0, 0, 0, 0x46, 0, 0, 0, 0x46, 0, 0, 0]

/-- Word `j` of order `k`. -/
def given (order : List Nat) (k j : Nat) : Nat := (words order).getD (4 * k + j) 0

/-- The trace up to the order: the queue set up, the orders stored, and the queue turned on. -/
def before (order : List Nat) : Trace :=
  [.read controlDone 8, .write control 8, .store queue (words order) 0, .write ordersDone 0, .write ordersEnd 0, .write ordersHigh 0,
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

/-- The first word of an order in the queue, once the driver stored them. -/
theorem queue_orders (order : List Nat) (h : order.length = 4) (t : Trace) {base k : Nat} {w : Nat → Nat} (hk : k < 4)
    (q : base = queue) (o : Order (.store queue (words order) 0 :: t) base k w) : w 0 = (words order).getD (4 * k) 0 := by
  have := o 0 (by decide)
  subst q
  have hl : (words order).length = 16 := by simp [words, h]
  have c : queue ≤ queue + 16 * k + 4 * 0 ∧ queue + 16 * k + 4 * 0 < queue + 4 * (words order).length ∧
      (queue + 16 * k + 4 * 0 - queue) % 4 = 0 := ⟨by omega, by omega, by omega⟩
  simp only [Trace.Word, c, and_self, ↓reduceIte] at this
  have e : (queue + 16 * k + 4 * 0 - queue) / 4 = 4 * k := by omega
  rw [e] at this
  rw [List.getD_eq_getElem?_getD, this]
  rfl

/-- Nothing in these traces is strange, at any time, if the order is one that is described. -/
theorem plain_trace (order : List Nat) (h : order.length = 4) (hh : Harmless (fun j => order.getD j 0)) :
    ¬ Strange chip (confirmed order) := by
  simp only [Strange, confirmed, told, before, since_cons, since_nil, not_or]
  repeat' apply And.intro
  all_goals try simp [StrangeNow, chip, Register, Trace.Register, Hasty, Settled, Wrong, Guarded, bits, bit, Adds,
    queue, Nat.testBit, Arm.SmmuV3.control, controlDone, attributes, options, bypass, interrupts, streamsLow, streamsHigh, streamsSize,
    ordersLow, ordersHigh, ordersEnd, ordersDone, Queue]
  case right.right =>
    simp [Unruly, Wrong, Register, Trace.Register, Settled, Guarded, bits, bit, Adds,
      queue, Nat.testBit, Arm.SmmuV3.control, controlDone, attributes, options, bypass, interrupts, streamsLow, streamsHigh, streamsSize,
      ordersLow, ordersHigh, ordersEnd, ordersDone]
    refine ⟨0, ⟨[.read controlDone 8, .write Arm.SmmuV3.control 8, .store queue (words order) 0], _, 0, .inl rfl, ?_, ?_⟩, by decide, 2,
      by decide, by decide, by decide⟩
    · simp [Register, Trace.Register, ordersEnd]
    · intro e he r v hv
      simp only [List.mem_cons, List.not_mem_nil, or_false] at he
      rcases he with rfl | rfl | rfl <;> cases hv <;> decide
  all_goals
    intro k hk w o
    have e := queue_orders order h _ hk rfl (fun j hj => o j hj)
    have hl : (words order).length = 16 := by simp [words, h]
    unfold Harmless
    rw [e]
    match k, hk with
    | 0, _ => simpa [Harmless, words, List.getD_eq_getElem?_getD, List.getElem?_append_left, h] using (show Harmless _ from hh)
    | 1, _ => simp [words, List.getD_eq_getElem?_getD, List.getElem?_append_right, h, bits]
    | 2, _ => simp [words, List.getD_eq_getElem?_getD, List.getElem?_append_right, h, bits]
    | 3, _ => simp [words, List.getD_eq_getElem?_getD, List.getElem?_append_right, h, bits]

/-- The SMMU confirms the two orders. -/
theorem confirms (order : List Nat) (h : order.length = 4) : Confirms (.read ordersDone 2) (told order) 2 (given order) := by
  refine ⟨0, 2, 2, rfl, by decide, [], before order, queue, rfl, ?_⟩
  refine ⟨fun _ x => (nomatch x), ?idle, by decide, by decide, by decide, rfl, ?queue, ?wrote⟩
  case idle =>
    refine ⟨[.read controlDone 8, .write Arm.SmmuV3.control 8, .store queue (words order) 0], _, 0, .inl rfl, ?_, ?_⟩
    · simp [Register, Trace.Register, Arm.SmmuV3.control, controlDone, attributes, options, bypass, interrupts, streamsLow, streamsHigh, streamsSize,
        ordersLow, ordersHigh, ordersEnd, ordersDone]
    · intro e he r v hv
      simp only [List.mem_cons, List.not_mem_nil, or_false] at he
      rcases he with rfl | rfl | rfl <;> cases hv <;> decide
  case queue =>
    refine ⟨queue + 2, 0, .inl ⟨8, ?_, by decide⟩, ?_, ?_, by decide, by decide⟩ <;>
      simp [before, Register, Trace.Register, Arm.SmmuV3.control, controlDone, attributes, options, bypass, interrupts, streamsLow, streamsHigh, streamsSize,
        ordersLow, ordersHigh, ordersEnd, ordersDone]
  case wrote =>
    intro k hk j hj
    have hl : (words order).length = 16 := by simp [words, h]
    have := wrote_store (a := queue) (last := 0) (r := (before order).drop 3) (ws := words order) (m := 4 * k + j) (by omega)
    have e : queue + 16 * ((0 + k) % 4) + 4 * j = queue + 4 * (4 * k + j) := by omega
    rw [e]
    exact this

/-- The second order says when the first is done. -/
theorem given_sync (order : List Nat) (h : order.length = 4) : decode (given order 1) = .sync := by
  rw [decode_congr (w' := fun j => [0x46, 0, 0, 0].getD j 0) fun j hj => ?_]
  · decide
  · unfold given words
    rw [List.getD_eq_getElem?_getD, List.getD_eq_getElem?_getD, List.getElem?_append_right (by omega), h]
    match j, hj with
    | 0, _ | 1, _ | 2, _ | 3, _ => rfl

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
example : ¬ Strange chip (confirmed [0x03, 5, 1, 0]) ∧ Forgets (.read ordersDone 2) (told [0x03, 5, 1, 0]) (· = .entries 5 5 1) :=
  ⟨plain_trace _ rfl (by decide), by have := forgets [0x03, 5, 1, 0] rfl; simpa [decode] using this⟩

/-- `CMD_CFGI_STE_RANGE` of the sixteen streams around stream 5 forgets their entries. -/
example : ¬ Strange chip (confirmed [0x04, 5, 3, 0]) ∧ Forgets (.read ordersDone 2) (told [0x04, 5, 3, 0]) (· = .entries 5 0 16) :=
  ⟨plain_trace _ rfl (by decide), by have := forgets [0x04, 5, 3, 0] rfl; simpa [decode] using this⟩

/-- `CMD_CFGI_ALL` forgets every entry and the table of streams. -/
example : ¬ Strange chip (confirmed [0x04, 0, 31, 0]) ∧ ForgetsTable (.read ordersDone 2) (told [0x04, 0, 31, 0]) :=
  ⟨plain_trace _ rfl (by decide), (forgets [0x04, 0, 31, 0] rfl).mono fun a x => ⟨0, 0, by rw [x]; decide⟩⟩

/-- `CMD_TLBI_NSNH_ALL` forgets all addresses. -/
example : ¬ Strange chip (confirmed [0x30, 0, 0, 0]) ∧ Forgets (.read ordersDone 2) (told [0x30, 0, 0, 0]) (· = .addressesAll) :=
  ⟨plain_trace _ rfl (by decide), by have := forgets [0x30, 0, 0, 0] rfl; simpa [decode] using this⟩

/-- `CMD_TLBI_S12_VMALL` of name 7 forgets its addresses. -/
example : ¬ Strange chip (confirmed [0x28, 7, 0, 0]) ∧ Forgets (.read ordersDone 2) (told [0x28, 7, 0, 0]) (· = .addressesOf 7) :=
  ⟨plain_trace _ rfl (by decide), by have := forgets [0x28, 7, 0, 0] rfl; simpa [decode] using this⟩

/-- `CMD_TLBI_S2_IPA` of name 7 and the address 1 GiB forgets what the name keeps for it. -/
example : ¬ Strange chip (confirmed [0x2a, 7, 0x40000000, 0]) ∧
    Forgets (.read ordersDone 2) (told [0x2a, 7, 0x40000000, 0]) (· = .addressAt 7 0x40000000) :=
  ⟨plain_trace _ rfl (by decide), by have := forgets [0x2a, 7, 0x40000000, 0] rfl; simpa [decode] using this⟩

/-- `CMD_TLBI_EL2_ALL` writes nothing, and forgets nothing here. -/
example : ¬ Strange chip (confirmed [0x20, 0, 0, 0]) ∧ Harmless (fun j => [0x20, 0, 0, 0].getD j 0) ∧
    decode (fun j => [0x20, 0, 0, 0].getD j 0) = .other :=
  ⟨plain_trace _ rfl (by decide), by decide, by decide⟩

end DmaIsolationAudit
