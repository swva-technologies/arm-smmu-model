-- SPDX-License-Identifier: MIT
import DmaIsolation.Bus.Spec

/-!
# What an SMMU of version 3 follows, and where it lets devices go

An SMMU stands between devices and the main memory. A device names an address, the SMMU looks up where that leads, and the device
gets there or nowhere. So this file says two things at once: which memory the SMMU reads for itself, and which memory every device
behind it reaches. It follows Arm's standard, IHI 0070 H.a (dated 6 March 2026), and the Arm Architecture Reference Manual,
DDI 0487 N.a, for the descriptors of stage 2. `docs/SOURCES.md` gives the section for every fact used here.

**A walk.** Each device has a number, its stream. The SMMU finds the entry of the stream in a table, from there the first table of
addresses, and through at most two more tables a page of 4 KiB, or a block of 2 MiB or 1 GiB (5.2; DDI 0487 D8.3.1). An entry or a
descriptor that says that it is not valid ends the walk, and the device gets nothing. A walk is a chain of steps
(`Step`), and every place on the way may be kept.

**It keeps what it read.** An SMMU may keep any entry and any descriptor for as long as it likes, and may read the words of one entry at
different times (3.21.3). It keeps entries by stream, and descriptors by the name of the addresses, the VMID (3.17). Only an order to
forget, and its sign that it is carried out, ends that (3.21.1, 3.21.3, 4.7.3): forgetting the entries of some streams (`CMD_CFGI_STE`,
`CMD_CFGI_STE_RANGE`, `CMD_CFGI_ALL`), forgetting all addresses (`CMD_TLBI_NSNH_ALL`), those of one name (`CMD_TLBI_S12_VMALL`), or those
of one name through one address (`CMD_TLBI_S2_IPA`), each confirmed by a `CMD_SYNC` after it. So a step may use every value that a word had
since it was last forgotten in its role, in any mix (`HeldEntry`, `HeldDescriptor`), and a place that the SMMU came to stays until
an order that covers it is confirmed (`Hardware.At`).

**An order to forget addresses counts only after the entries.** An entry that the SMMU still keeps can bring back addresses that were just
forgotten. So such an order counts only if every order of its batch to forget entries comes before it, with a `CMD_SYNC` between them
(`Counts`).

**Off is not over.** An SMMU that says that it is off takes in no request more. But one that it took in before may still be on its way to
memory, or in the middle of a walk: turning it off does not wait for them (6.3.9.6). Only a confirmed order to forget ends that, and the
SMMU carries those out also while it translates nothing (6.3.9.6, 4.7.3). So its word that it is off gives no memory back.

**Which SMMU this is.** One that is handed over shut: it translates nothing, its register for that case refuses every device, it sends no
messages for interrupts, and nothing that it took in before is still on its way. Its tables and queues have no fixed place (`Chip.preset`).
The caller sees to that (A3 in `docs/ASSUMPTIONS.md`).

**Some registers may be written only at some times** (6.3.9). Those that say where the tables and the queue of orders are, and how the SMMU
reaches them, may be written only while what they are for is off, and was seen to be off; the register for what becomes of a request
while nothing is translated only through its own handshake (6.3.15.1); and the one for interrupts only with nothing in it. A write at any
other time is `Strange`, for good.

**What is not described here is `Strange`, or leads anywhere.** That is stage 1, a table of streams in two levels, other sizes of a page,
addresses of more than 48 bits, the queues for events and page requests, messages for interrupts, and every order but those above.
-/

namespace DmaIsolation.Arm.SmmuV3

/-! ## Registers, by their offset (6.2, 6.3) -/

/-- `SMMU_IDR0`, what the SMMU can do: bit 0 is stage 2, bits 2 and 3 are the kinds of tables, bit 4 says that it snoops the caches,
bit 10 that devices may ask for translations themselves (ATS), bits 21 and 22 are the order of bytes, and bits 24 and 25 what happens
to a request that fails. -/
def abilities : Nat := 0x00
/-- `SMMU_IDR1`, sizes: bits 0 to 5 are how many bits a stream has, bits 21 to 25 the largest queue of orders, and bits 29 and 30 say
that tables or queues have a fixed place. -/
def sizes : Nat := 0x04
/-- `SMMU_IDR5`, addresses: bits 0 to 2 are how many bits they have, and bit 4 says that there are pages of 4 KiB. -/
def addresses : Nat := 0x14
/-- `SMMU_CR0`, what runs: bit 0 is the translation, bit 1 page requests, bit 2 events, bit 3 orders. Bit 4 has the SMMU check requests
that a device says it has translated already. Without it they pass unseen. -/
def control : Nat := 0x20
/-- `SMMU_CR0ACK`, the same, as far as it has taken effect. -/
def controlDone : Nat := 0x24
/-- `SMMU_CR1`, how the SMMU reads its tables and queues: with the caches, or without. -/
def attributes : Nat := 0x28
/-- `SMMU_CR2`: bit 2 has it ignore what processors say about their own tables. -/
def options : Nat := 0x2c
/-- `SMMU_GBPA`, what becomes of a request while nothing is translated: bit 20 refuses it, and bit 31 says that a change has not taken
effect. -/
def bypass : Nat := 0x44
/-- `SMMU_IRQ_CTRL`, which interrupts there are. The SMMU can send them as writes to memory. -/
def interrupts : Nat := 0x50
/-- `SMMU_IRQ_CTRLACK`, the same, as far as it has taken effect. -/
def interruptsDone : Nat := 0x54
/-- `SMMU_STRTAB_BASE`, where the table of streams is, low half. -/
def streamsLow : Nat := 0x80
/-- Its high half. -/
def streamsHigh : Nat := 0x84
/-- `SMMU_STRTAB_BASE_CFG`: bits 0 to 5 are how many bits of a stream the table is for, bits 6 to 10 where a table in two levels is
split, and bits 16 and 17 its kind. -/
def streamsSize : Nat := 0x88
/-- `SMMU_CMDQ_BASE`, where the queue of orders is, low half. Bits 0 to 4 are its size, as a power of two. -/
def ordersLow : Nat := 0x90
/-- Its high half. -/
def ordersHigh : Nat := 0x94
/-- `SMMU_CMDQ_PROD`, how far the driver has written orders. The bit above the places turns over with each round. -/
def ordersEnd : Nat := 0x98
/-- `SMMU_CMDQ_CONS`, how far the SMMU has carried them out, in the same way. Bits 24 to 30 say what is wrong if it stopped at one. -/
def ordersDone : Nat := 0x9c

/-- What is known of an SMMU, from its registers of identity. -/
structure Chip where
  /-- How many bits of an address it can use (`SMMU_IDR5.OAS`). -/
  reach : Nat
  /-- Whether its devices may ask for translations, and then come with addresses that they say are translated (`SMMU_IDR0.ATS`). -/
  ats : Bool
  /-- How many bits of a stream it takes in (`SMMU_IDR1.SIDSIZE`). -/
  streamBits : Nat
  /-- The largest queue of orders, as a power of two (`SMMU_IDR1.CMDQS`). -/
  orderBits : Nat
  /-- Whether its tables or its queues have a place fixed by the maker (`SMMU_IDR1.TABLES_PRESET`, `QUEUES_PRESET`). -/
  preset : Bool
  deriving DecidableEq

/-- The registers whose part in this is known. -/
def Known (r : Nat) : Prop :=
  r ∈ [control, attributes, options, bypass, interrupts, streamsLow, streamsHigh, streamsSize, ordersLow, ordersHigh, ordersEnd,
    ordersDone]

/-- What a register may hold. The SMMU is handed over shut. -/
abbrev Register (t : Trace) := t.Register (fun _ => false) (· == control)

/-- The last change of what runs has taken effect: the SMMU said so (6.3.9, 6.3.10). -/
def Settled : Trace → Prop
  | [] => True
  | .write r _ :: t => r ≠ control ∧ Settled t
  | .read r v :: t => Settled t ∨ r = controlDone ∧ Register t control (bits v 0 5)
  | _ :: t => Settled t

/-- What runs was changed again before the last change had taken effect. Then any of the values can be the one that counts in the end,
whatever the SMMU said in between (6.3.9). -/
def Hasty : Trace → Prop
  | [] => False
  | .write r _ :: t => r = control ∧ ¬ Settled t ∨ Hasty t
  | _ :: t => Hasty t

/-! ## Orders -/

/-- The four words of order `k` in the queue at this address may be these. -/
def Order (t : Trace) (base k : Nat) (w : Nat → Nat) : Prop := ∀ j, j < 4 → t.Word (base + 16 * k + 4 * j) (w j)

/-- What an order that is described here does (4.3, 4.4, 4.7.3). -/
inductive Act where
  /-- Forget the entries of so many streams from `first` on: `CMD_CFGI_STE`, `CMD_CFGI_STE_RANGE`, and `CMD_CFGI_ALL`, which is the
  latter for all 2³² streams. `stream` is the stream that the order names, which must be one that the SMMU takes in unless the order is
  for all (4.1.7, 4.3.9). -/
  | entries (stream first count : Nat)
  /-- Forget all addresses: `CMD_TLBI_NSNH_ALL`. -/
  | addressesAll
  /-- Forget the addresses kept under this name: `CMD_TLBI_S12_VMALL`. -/
  | addressesOf (name : Nat)
  /-- Forget what was kept under this name for the device's address `at_`, at every level of the walk: `CMD_TLBI_S2_IPA` without a range,
  without a hint of the level, and not only for the last level. -/
  | addressAt (name at_ : Nat)
  /-- Say when everything before is done, without a message: `CMD_SYNC` with no signal. -/
  | sync
  /-- Anything else, which is taken to forget nothing. -/
  | other
  deriving DecidableEq, Repr

/-- The act is one that forgets entries. -/
def Act.Entries : Act → Prop
  | .entries _ _ _ => True
  | _ => False

/-- The act is one that forgets addresses. -/
def Act.Addresses : Act → Prop
  | .addressesAll | .addressesOf _ | .addressAt _ _ => True
  | _ => False

/-- What an order does, from its four words. Every bit that is not named is zero, so a word with a reserved bit set does nothing that
is counted here. -/
def decode (w : Nat → Nat) : Act :=
  if w 0 = 0x03 ∧ w 1 < 2 ^ 32 ∧ w 2 < 2 ∧ w 3 = 0 then .entries (w 1) (w 1) 1
  else if w 0 = 0x04 ∧ w 1 < 2 ^ 32 ∧ w 2 < 32 ∧ w 3 = 0 then .entries (w 1) (w 1 / 2 ^ (w 2 + 1) * 2 ^ (w 2 + 1)) (2 ^ (w 2 + 1))
  else if w 0 = 0x30 ∧ w 1 = 0 ∧ w 2 = 0 ∧ w 3 = 0 then .addressesAll
  else if w 0 = 0x28 ∧ w 1 < 2 ^ 16 ∧ w 2 = 0 ∧ w 3 = 0 then .addressesOf (w 1)
  else if w 0 = 0x2a ∧ w 1 < 2 ^ 16 ∧ w 2 % 2 ^ 12 = 0 ∧ w 2 < 2 ^ 32 ∧ w 3 < 2 ^ 24 then .addressAt (w 1) (w 2 + 2 ^ 32 * w 3)
  else if bits (w 0) 0 8 = 0x46 ∧ bits (w 0) 12 2 = 0 then .sync
  else .other

/-- An order that has the SMMU write nothing: to forget entries (3, 4) or addresses (0x20, 0x28, 0x2a, 0x30), or to say when everything
before it is done (0x46), without a message. An order of these kinds that the SMMU cannot carry out stops the queue, which writes
nothing either (7.1). -/
def Harmless (w : Nat → Nat) : Prop :=
  bits (w 0) 0 8 ∈ [0x03, 0x04, 0x20, 0x28, 0x2a, 0x30] ∨ bits (w 0) 0 8 = 0x46 ∧ bits (w 0) 12 2 = 0

instance (w : Nat → Nat) : Decidable (Harmless w) := inferInstanceAs (Decidable (_ ∨ _))

/-- The orders of a flush, in a queue of four: forget all entries, say when that is done, forget all addresses, and say when that is
done. -/
def flush : List Nat := [4, 0, 31, 0, 0x46, 0, 0, 0, 0x30, 0, 0, 0, 0x46, 0, 0, 0]

/-- Word `j` of order `k` of a flush. -/
def flushOrder (k j : Nat) : Nat := flush.getD (4 * k + j) 0

/-- The queue of orders may run, is at this address, and has four places. It runs while the driver has it on, and also until a change
of what runs has taken effect, since the SMMU uses the old value until then (6.3.9). The address is bits 5 to 55 of the register; the
others are a hint or RES0 (6.3.26). -/
def Queue (t : Trace) (base : Nat) : Prop :=
  ∃ low high, ((∃ v, Register t control v ∧ bit v 3) ∨ ¬ Settled t) ∧ Register t ordersLow low ∧ Register t ordersHigh high ∧
    bits low 0 5 = 2 ∧ base = wide (low / 64 * 64) (high % 2 ^ 24)

/-- The driver only asked something. -/
def Asked : Event → Prop
  | .read _ _ | .load _ _ _ => True
  | _ => False

/-- All orders up to this place were carried out: the driver put the SMMU there itself, or the SMMU said so, and no order was given
since. Only the index of what the SMMU says counts: the field for errors is UNKNOWN while there is none (6.3.28). -/
def Idle (t : Trace) (place : Nat) : Prop :=
  ∃ l t' v, (t = l ++ .write ordersDone place :: t' ∨ t = l ++ .read ordersDone v :: t' ∧ v % 2 ^ 24 = place) ∧ Register t' ordersEnd place ∧
    ∀ e ∈ l, ∀ r v, e = .write r v → r ≠ ordersEnd ∧ r ≠ ordersDone

/-! ## Writes that are allowed only at some times -/

/-- A write to this register now is not allowed: what it is for runs, or the last change of what runs has not taken effect, and the old
value counts until it has (6.3.9; for each register its section of 6.3). The table of streams and how it is reached go with the
translation, the queue of orders with the orders, and how tables and queues are read with all of them. -/
def Guarded (t : Trace) (r : Nat) : Prop :=
  r ∈ [streamsLow, streamsHigh, streamsSize, options, attributes, ordersLow, ordersHigh, ordersDone] ∧ ¬ Settled t ∨
    r ∈ [streamsLow, streamsHigh, streamsSize, options, attributes] ∧ (∃ v, Register t control v ∧ bit v 0) ∨
    r ∈ [attributes, ordersLow, ordersHigh, ordersDone] ∧ (∃ v, Register t control v ∧ bit v 3)

/-- The last change of the register for requests while nothing is translated has taken effect: a read showed bit 31 clear (6.3.15.1). -/
def BypassSettled : Trace → Prop
  | [] => True
  | .write r _ :: t => r ≠ bypass ∧ BypassSettled t
  | .read r v :: t => BypassSettled t ∨ r = bypass ∧ bit v 31 = false
  | _ :: t => BypassSettled t

/-- A write of how far the driver has written orders that adds them as the standard asks: the SMMU had carried out all before, and it
adds one to four (3.21.2). While the queue is off, and seen to be off, any value may be written. -/
def Adds (t : Trace) (v : Nat) : Prop :=
  (∀ c, Register t control c → bit c 3 = false) ∧ Settled t ∨ ∃ old k, Idle t old ∧ old < 8 ∧ 0 < k ∧ k ≤ 4 ∧ v = (old + k) % 8

/-- This event, after this trace, is a write whose effect is not described: to a register while it is guarded (6.3.9); to the register for
requests while nothing is translated other than to refuse them, as a change with bit 31 set, after the last change took effect
(6.3.15.1); one that turns on an interrupt (6.3.17); or one of how far orders are written that does not add them in order, after which
the SMMU may carry out orders that nobody wrote (3.21.2). -/
def Wrong (t : Trace) : Event → Prop
  | .write r v => Guarded t r ∨ r = bypass ∧ (bit v 31 = false ∨ bit v 20 = false ∨ ¬ BypassSettled t) ∨ r = interrupts ∧ v ≠ 0 ∨
      r = ordersEnd ∧ ¬ Adds t v
  | _ => False

/-- Some write so far was one whose effect is not described. -/
def Unruly : Trace → Prop
  | [] => False
  | e :: t => Wrong t e ∨ Unruly t

/-- The driver gave `count` orders, `w k` the words of the `k`-th, at the places after `old`, while the SMMU was idle there, and changed
nothing since. The SMMU takes them in the order of the places, from `old` on, round the queue (4.1). -/
def Gave (t : Trace) (old new count : Nat) (w : Nat → Nat → Nat) : Prop :=
  ∃ (l t' : Trace) (base : Nat), t = l ++ .write ordersEnd new :: t' ∧ (∀ x ∈ l, Asked x) ∧ Idle t' old ∧ old < 8 ∧ 0 < count ∧
    count ≤ 4 ∧ new = (old + count) % 8 ∧ Queue t' base ∧
    ∀ k, k < count → ∀ j, j < 4 → t'.Wrote (base + 16 * ((old + k) % 4) + 4 * j) (w k j)

/-- **The SMMU says that it carried out these orders:** its index is past all of them. It stops at the first order with an error and its
index stays there (4.1.3, 4.1.4, 7.1). Only the index counts: the field for errors is UNKNOWN while there is none (6.3.28). -/
def Confirms (e : Event) (t : Trace) (count : Nat) (w : Nat → Nat → Nat) : Prop :=
  ∃ old new v, e = .read ordersDone v ∧ v % 2 ^ 24 = new ∧ Gave t old new count w

/-- A `CMD_SYNC` of the batch comes after order `k`. When the SMMU is past it, order `k` is carried out, and every request that used what
it forgets has reached memory (3.21.1, 3.21.3, 4.7.3). -/
def Synced (count : Nat) (w : Nat → Nat → Nat) (k : Nat) : Prop := ∃ j, k < j ∧ j < count ∧ decode (w j) = .sync

/-- Every order of the batch to forget entries comes before order `k`, with a `CMD_SYNC` between them: no entry that is forgotten can bring
back addresses after order `k`. -/
def Clean (count : Nat) (w : Nat → Nat → Nat) (k : Nat) : Prop :=
  ∀ i, i < count → (decode (w i)).Entries → ∃ j, i < j ∧ j < k ∧ decode (w j) = .sync

/-- Order `k` of the batch counts: a `CMD_SYNC` comes after it, and if it forgets addresses, the entries were forgotten first. -/
def Counts (count : Nat) (w : Nat → Nat → Nat) (k : Nat) : Prop :=
  k < count ∧ Synced count w k ∧ ((decode (w k)).Addresses → Clean count w k)

/-- **The SMMU shows that it forgot:** it confirms a batch in which an order that counts does what `what` says. -/
def Forgets (e : Event) (t : Trace) (what : Act → Prop) : Prop :=
  ∃ count w, Confirms e t count w ∧ ∃ k, Counts count w k ∧ what (decode (w k))

/-- It forgot the entry of this stream. An order that names a stream past those that the SMMU takes in may do nothing (4.1.7). -/
def ForgetsEntry (chip : Chip) (e : Event) (t : Trace) (stream : Nat) : Prop :=
  Forgets e t fun a => ∃ named first count, a = .entries named first count ∧ (named < 2 ^ chip.streamBits ∨ count = 2 ^ 32) ∧
    first ≤ stream ∧ stream < first + count

/-- It forgot the entries of all streams, and so the table that it found them in. -/
def ForgetsTable (e : Event) (t : Trace) : Prop :=
  Forgets e t fun a => ∃ named first, a = .entries named first (2 ^ 32)

/-- It forgot what it kept under this name for the device's addresses from `first` on, `size` of them. With `size` zero, only all of the
name counts: that is what it keeps of the name's first table. -/
def ForgetsAddresses (e : Event) (t : Trace) (name first size : Nat) : Prop :=
  Forgets e t fun a => a = .addressesAll ∨ a = .addressesOf name ∨ ∃ x, a = .addressAt name x ∧ first ≤ x ∧ x < first + size

/-- The driver gave the four orders of a flush, from a place where the SMMU was idle at the start of the queue. -/
def Ordered (t : Trace) (new : Nat) : Prop := ∃ old, old % 4 = 0 ∧ Gave t old new 4 flushOrder

/-- **The SMMU shows that it forgot everything:** it says that it has carried out the orders of a flush. -/
def Flushes (e : Event) (t : Trace) : Prop := ∃ new v, e = .read ordersDone v ∧ v % 2 ^ 24 = new ∧ Ordered t new

/-! ## Words that the SMMU may take -/

/-- **What the SMMU may take a word of the entry of this stream for:** what it holds, or held at any time since the entry was last forgotten. -/
def HeldEntry (chip : Chip) : Trace → (stream address value : Nat) → Prop
  | [], _, _, _ => True
  | e :: t, s, x, v => Trace.Word (e :: t) x v ∨ ¬ ForgetsEntry chip e t s ∧ HeldEntry chip t s x v

/-- **What the SMMU may take a word of a descriptor for,** which is kept under this name for the device's addresses from `first` on,
`size` of them: what it holds, or held at any time since that was last forgotten. -/
def HeldDescriptor : Trace → (name first size address value : Nat) → Prop
  | [], _, _, _, _, _ => True
  | e :: t, n, f, z, x, v => Trace.Word (e :: t) x v ∨ ¬ ForgetsAddresses e t n f z ∧ HeldDescriptor t n f z x v

/-- What the SMMU may take a word for, in any role: what it holds, or held at any time since the last flush. -/
def Held : Trace → (address value : Nat) → Prop
  | [], _, _ => True
  | e :: t, x, v => Trace.Word (e :: t) x v ∨ ¬ Flushes e t ∧ Held t x v

/-- **Where a walk may begin:** the SMMU translates with this table of streams, or did at any time since it last forgot all entries. -/
def Streams : Trace → (low high size : Nat) → Prop
  | [], _, _, _ => False
  | e :: t, low, high, size => (∃ v, Register (e :: t) control v ∧ bit v 0 ∧ Register (e :: t) streamsLow low ∧
      Register (e :: t) streamsHigh high ∧ Register (e :: t) streamsSize size) ∨ ¬ ForgetsTable e t ∧ Streams t low high size

/-! ## Walks -/

/-- Where an SMMU, or a device behind it, can be. -/
inductive Place where
  /-- The SMMU has the queue of orders at this address. -/
  | orders (base : Nat)
  /-- It has the table of streams: where it is, and how many it is for. -/
  | streams (base count : Nat)
  /-- It took the entry of this stream, at this address, for a valid one, with this name for its addresses. -/
  | entry (stream address name : Nat)
  /-- Under this name it has a table of level 1, 2 or 3 at `base`, with so many descriptors. They are for the device's addresses after
  `first`. -/
  | table (name level first base count : Nat)
  /-- **A device whose entry has this name reaches memory.** Its addresses from `first` on lead to those from `base` on, so many bytes.
  `write` says whether it may write there too. -/
  | page (name first base size : Nat) (write : Bool)

/-- How many bytes one descriptor in a table of this level is for: 1 GiB, 2 MiB or 4 KiB. -/
def span (level : Nat) : Nat := 2 ^ (39 - 9 * level)

/-- The entry of a stream is as described here (5.2): only stage 2, no word of the device is taken for a translation (bits 28 and 29 of
word 2), pages of 4 KiB, the first table is one of level 1, for 32 to 43 bits but not more than the SMMU has, the SMMU writes nothing to the
tables, does not stall, and reads descriptors of 48 bits (bits 0 to 3 of word 6). The first table is at a multiple of 64 bytes, as an SMMU
with addresses of 52 bits takes it to be whatever its size (bits 4 and 5 of word 6). Word 4 has the name for the addresses, word 5 the kind of
the tables, and words 6 and 7 where the first one is. -/
def Plain (chip : Chip) (w : Nat → Nat) : Prop :=
  bits (w 0) 1 3 = 6 ∧ w 0 < 16 ∧ (∀ k, k < 16 → k ∈ [1, 2, 3, 8, 9, 10, 11, 12, 13, 14, 15] → w k = 0) ∧ w 4 < 2 ^ 16 ∧
    w 5 / 2 ^ 19 = 1 ∧ bits (w 5) 14 2 = 0 ∧ bits (w 5) 6 2 = 1 ∧
    (21 ≤ bits (w 5) 0 6 ∧ bits (w 5) 0 6 ≤ 32 ∧ 64 ≤ bits (w 5) 0 6 + chip.reach) ∧ w 6 % 64 = 0 ∧ w 7 < 2 ^ 16

/-- How many descriptors the first table of an entry has. -/
def rootCount (w : Nat → Nat) : Nat := 2 ^ (34 - bits (w 5) 0 6)

/-- Where the first table of an entry is: at a multiple of its size. -/
def rootBase (w : Nat → Nat) : Nat := wide (w 6) (w 7) / (8 * rootCount w) * (8 * rootCount w)

/-- The high word of a descriptor has only bits that are described here set (DDI 0487 D8.3.1): those of the address, below bit 16, and
bits 22 to 26, which are bits 54 to 58 of the descriptor: execute-never, and bits that the SMMU ignores or leaves to software. -/
def Tame (high : Nat) : Prop := bits high 16 6 = 0 ∧ high < 2 ^ 27

/-- A valid descriptor of this level with bits that are not described here: in its high word, bit 11 (RES0, or FnXS), or, in a block,
between bit 12 and its address. One with bit 52 set stands for sixteen descriptors that go together. -/
def Odd (level low high : Nat) : Prop :=
  ¬ Tame high ∨ bit low 11 = true ∨ bit low 1 = false ∧ level < 3 ∧ bits low 12 (27 - 9 * level) ≠ 0

/-- The address that a descriptor holds, before it is cut to its size. -/
def descriptorAddress (low high : Nat) : Nat := wide low (high % 2 ^ 16)

/-- What an SMMU does is not described now: its tables have a fixed place, its largest queue of orders has fewer than four places, a part
runs that is not described, the queue has another size, or an order that is not described is in the queue while it may run. -/
def StrangeNow (chip : Chip) (t : Trace) : Prop :=
  chip.preset = true ∨ chip.orderBits < 2 ∨
    (∃ v, Register t control v ∧ v ≠ 0 ∧ (32 ≤ v ∨ bits v 1 2 ≠ 0 ∨ bit v 0 ∧ chip.ats ∧ ¬ bit v 4)) ∨
    (∃ v low, Register t control v ∧ bit v 3 ∧ Register t ordersLow low ∧ bits low 0 5 ≠ 2) ∨
    (∃ base k w, Queue t base ∧ k < 4 ∧ Order t base k w ∧ ¬ Harmless w)

/-- **What an SMMU does is not described,** now or since: once it was so at any time, what it did then, such as writes of events or of
messages, or requests that passed unchecked, is not bounded by any order (6.3.9.3 to 6.3.9.5). Also when what runs was changed in haste,
or a register was written when it must not be. -/
def Strange (chip : Chip) (t : Trace) : Prop :=
  (∃ l t', t = l ++ t' ∧ StrangeNow chip t') ∨ Hasty t ∨ Unruly t

/-- Where the SMMU and its devices may begin, by what it may take registers and words of memory for. -/
inductive Begin (chip : Chip) (t : Trace) : Place → Prop where
  /-- Anywhere, if the settings are not described here. -/
  | strange {p : Place} : Strange chip t → Begin chip t p
  /-- It has the queue of orders. -/
  | orders {base : Nat} : Queue t base → Begin chip t (.orders base)
  /-- It has the table of streams, which begins at a multiple of the size that the register says, and is for as many streams as the SMMU
  takes in, if that is fewer (6.3.24, 6.3.25). The address is bits 6 to 55 of the register; the others are a hint or RES0. -/
  | streams {low high size : Nat} : Streams t low high size →
      Begin chip t (.streams (wide low (high % 2 ^ 24) / (64 * 2 ^ bits size 0 6) * (64 * 2 ^ bits size 0 6))
        (2 ^ min (bits size 0 6) chip.streamBits))
  /-- A table of streams of another kind, or with reserved bits set. -/
  | twoLevel {low high size : Nat} {p : Place} : Streams t low high size → bits size 11 21 ≠ 0 → Begin chip t p

/-- **One step of a walk,** by what the SMMU may take words of memory for now. -/
inductive Step (chip : Chip) (t : Trace) : Place → Place → Prop where
  /-- From the table of streams to every entry that may be valid. A stream that the table is not for is refused. -/
  | entry {base count stream v name : Nat} : stream < count → HeldEntry chip t stream (base + 64 * stream) v → bit v 0 →
      HeldEntry chip t stream (base + 64 * stream + 16) name → Step chip t (.streams base count) (.entry stream (base + 64 * stream) name)
  /-- An entry that is not described here, unless it says that the stream is refused. -/
  | odd {stream address name : Nat} {w : Nat → Nat} {p : Place} : (∀ k, k < 16 → HeldEntry chip t stream (address + 4 * k) (w k)) →
      bit (w 0) 0 → 4 ≤ bits (w 0) 1 3 → ¬ Plain chip w → Step chip t (.entry stream address name) p
  /-- From an entry to its first table. -/
  | root {stream address name : Nat} {w : Nat → Nat} : (∀ k, k < 16 → HeldEntry chip t stream (address + 4 * k) (w k)) → bit (w 0) 0 →
      Plain chip w → w 4 = name → Step chip t (.entry stream address name) (.table name 1 0 (rootBase w) (rootCount w))
  /-- A descriptor with bits that are not described here. -/
  | wild {name level first base count i low high : Nat} {p : Place} : i < count →
      HeldDescriptor t name (first + span level * i) (span level) (base + 8 * i) low →
      HeldDescriptor t name (first + span level * i) (span level) (base + 8 * i + 4) high → bit low 0 → Odd level low high →
      Step chip t (.table name level first base count) p
  /-- From a table to the next one. -/
  | table {name level first base count i low high : Nat} : i < count →
      HeldDescriptor t name (first + span level * i) (span level) (base + 8 * i) low →
      HeldDescriptor t name (first + span level * i) (span level) (base + 8 * i + 4) high → bit low 0 → bit low 1 → level < 3 →
      Step chip t (.table name level first base count) (.table name (level + 1) (first + span level * i) (descriptorAddress low high / 4096 * 4096) 512)
  /-- From a table to memory: a block, or a page if it is the last table. There a descriptor without bit 1 leads nowhere. Bit 7 says
  whether the device may write (DDI 0487 D8.4.2); the SMMU turns a read that would change memory into a plain read (3.22.1, 3.22.2). -/
  | page {name level first base count i low high : Nat} : i < count →
      HeldDescriptor t name (first + span level * i) (span level) (base + 8 * i) low →
      HeldDescriptor t name (first + span level * i) (span level) (base + 8 * i + 4) high → bit low 0 → (bit low 1 ↔ level = 3) →
      Step chip t (.table name level first base count)
        (.page name (first + span level * i) (descriptorAddress low high / span level * span level) (span level) (bit low 7))

/-- What is touched at a place, if its addresses are not too long. What a device reaches it may read, and write if the place says so. -/
def Named : Place → Span
  | .orders base => ⟨base, 64⟩
  | .streams base count => ⟨base, 64 * count⟩
  | .entry _ address _ => ⟨address, 64⟩
  | .table _ _ _ base count => ⟨base, 8 * count⟩
  | .page _ _ base size _ => ⟨base, size⟩

/-- The SMMU shows that it is off: it was told so, and that has taken effect. It reads no order more and takes in no request. What it took
in before goes on. -/
def Off (e : Event) (t : Trace) : Prop := ∃ v, e = .read controlDone v ∧ bits v 0 5 = 0 ∧ Register t control 0 ∧ ∀ c, Register t control c → c = 0

/-- How many of the device's addresses an order to forget must cover to forget a table: none for the first one, which goes only with all
of its name, and all of its own for the others. -/
def tableReach (level count : Nat) : Nat := if level = 1 then 0 else span level * count

/-- How the SMMU walks: it begins at its queue and its table of streams, and goes on step by step, from every place where it may still
be, by the words that it may take now. A place stays until an order that covers it is confirmed. -/
def walks (chip : Chip) : Hardware where
  Place := Place
  Begins := Begin chip
  Moves := Step chip
  Touches _ p s := s = Named p ∨ (Named p).Past chip.reach
  Writes p := match p with
    | .page _ _ _ _ write => write = true
    | _ => False
  -- Word 0 of an entry says whether it is valid.
  Owner _ p s word := match p with
    | .streams base count => word = 0 ∧ ∃ i, i < count ∧ s = ⟨base + 64 * i, 64⟩
    | _ => False
  Done _ _ _ := False
  Leaves e t p := match p with
    | .orders _ => Off e t
    | .streams _ _ => ForgetsTable e t
    | .entry stream _ _ => ForgetsEntry chip e t stream
    | .table name level first _ count => ForgetsAddresses e t name first (tableReach level count)
    | .page name first _ size _ => ForgetsAddresses e t name first size
  Uses _ p s := match p with
    -- It finds out by one word whether an entry is valid, and reads that word whole.
    | .streams _ _ => False
    | .entry _ address _ => s = ⟨address + 4, 60⟩
    | p => s = Named p
  Known := Known

/-- **Where the SMMU and its devices can come to,** without what shows that they are done with a buffer: every place where its walks
may be at this moment, found again at each moment. A place that the SMMU forgot leads nowhere more, though a driver still answers for
what it touched while it was there: the main promise counts every place that the hardware was ever at, and stays there. A step from a
place that the SMMU forgot would use memory that the driver has since written for something else, which the SMMU never reads for it
(3.21.3). A walk under way when the forgetting is confirmed has either ended, and its places stay, or starts again from what is
reachable now (3.21.1, 3.21.3, 4.7.3). The standard still lets the SMMU make reads that have no effect on it or on the rest of the
system, to no address with side effects on a read, and use nothing they return; those are not counted as touched. -/
def paths (chip : Chip) : Hardware :=
  { walks chip with
    Begins := (walks chip).At
    Moves := fun _ _ _ => False }

/-- What an SMMU follows, and its devices. -/
def hardware (chip : Chip) : Hardware :=
  { paths chip with
    -- It carried out orders, every request that used what they forgot has reached memory, and it is nowhere now from where the range
    -- is touched, nor is a device: no place it may still be at lies apart from the range in name only, past the addresses it takes,
    -- from where it may touch anything.
    Done := fun e t s => (∃ count w, Confirms e t count w) ∧
      ∀ p, (paths chip).At (e :: t) p → (Named p).Apart s ∧ ¬ (Named p).Past chip.reach }

/-- **The device with this stream may reach this address of the memory now,** when it asks for the address `from_`. -/
def Reaches (chip : Chip) (t : Trace) (stream from_ to : Nat) : Prop :=
  ∃ address name first base size write i, (hardware chip).At t (.entry stream address name) ∧
    (hardware chip).At t (.page name first base size write) ∧ i < size ∧ from_ = first + i ∧ to = base + i

/-- **The device with this stream may write this address of the memory now,** when it asks for the address `from_`. -/
def Writes (chip : Chip) (t : Trace) (stream from_ to : Nat) : Prop :=
  ∃ address name first base size i, (hardware chip).At t (.entry stream address name) ∧
    (hardware chip).At t (.page name first base size true) ∧ i < size ∧ from_ = first + i ∧ to = base + i

/-- The SMMU may now do what is not described: it may begin anywhere, or it is at a place from which a step leads anywhere. -/
def Lost (chip : Chip) (t : Trace) : Prop :=
  (∀ p, Begin chip t p) ∨ ∃ p, (hardware chip).At t p ∧ ∀ q, Step chip t p q

/-- In memory now, every table that the SMMU may have under this name says that the device's address `at_` leads nowhere. -/
def Cut (chip : Chip) (t : Trace) (name at_ : Nat) : Prop :=
  ∀ level first base count i low, (hardware chip).At t (.table name level first base count) → i < count →
    first + span level * i ≤ at_ → at_ < first + span level * i + span level → t.Word (base + 8 * i) low → bit low 0 = false

end DmaIsolation.Arm.SmmuV3
