<!-- SPDX-License-Identifier: MIT -->
# Where each fact of the model comes from

The model follows two of Arm's documents, and every fact in it is listed here with its section:

- **IHI 0070 H.a**, *Arm System Memory Management Unit Architecture Specification, SMMU architecture version 3*, dated
  6 March 2026. A bare number below, such as 6.3.9, is a section of this document.
- **DDI 0487 N.a**, *Arm Architecture Reference Manual for A-profile architecture*, for the stage 2 descriptors the SMMU reads.
  Its sections are written as DDI 0487 D8.3.1 and so on.

Linux's `drivers/iommu/arm/arm-smmu-v3` and QEMU's `hw/arm/smmuv3.c` were read to check how others read the standard. No code is
copied from either.

This table was compared with both documents section by section (seLe4n's plan, row VZ8.1). "Errs to the device" means that the model
lets the device do more than the standard does, which is always the safe side.

## Registers

| Model | What it says | Source |
|-------|--------------|--------|
| `abilities`, `sizes`, `addresses` | `SMMU_IDR0` at 0x00, `SMMU_IDR1` at 0x04, `SMMU_IDR5` at 0x14, and the fields their docstrings name | 6.2, 6.3.1, 6.3.2, 6.3.6 |
| `control`, `controlDone` | `SMMU_CR0` at 0x20 and `SMMU_CR0ACK` at 0x24; bits 0 to 4 are SMMUEN, PRIQEN, EVENTQEN, CMDQEN and ATSCHK | 6.3.9, 6.3.10 |
| `Settled`, `Hasty` | a field of `SMMU_CR0` must not change again until `SMMU_CR0ACK` shows the last change; writing the same value is allowed | 6.3.9 |
| `attributes`, `options` | `SMMU_CR1` at 0x28, `SMMU_CR2` at 0x2c | 6.3.11, 6.3.12 |
| `bypass` | `SMMU_GBPA` at 0x44: ABORT is bit 20, Update bit 31 | 6.3.15 |
| `interrupts`, `interruptsDone` | `SMMU_IRQ_CTRL` at 0x50 and `SMMU_IRQ_CTRLACK` at 0x54 | 6.3.17, 6.3.18 |
| `streamsLow`, `streamsHigh` | `SMMU_STRTAB_BASE` at 0x80: ADDR is bits 6 to 55; bit 62 is RA, the rest RES0. The model reads bits 32 to 55 from the high word and drops the rest, RA included | 6.3.24 |
| `streamsSize` | `SMMU_STRTAB_BASE_CFG` at 0x88: LOG2SIZE bits 0 to 5, SPLIT 6 to 10, FMT 16 and 17 | 6.3.25 |
| `ordersLow`, `ordersHigh` | `SMMU_CMDQ_BASE` at 0x90: LOG2SIZE bits 0 to 4, ADDR bits 5 to 55; bit 62 is RA. The model reads bits 32 to 55 from the high word | 6.3.26 |
| `ordersEnd`, `ordersDone` | `SMMU_CMDQ_PROD` at 0x98 and `SMMU_CMDQ_CONS` at 0x9c: the index, with the wrap bit above it; CONS has ERR in bits 24 to 30 | 6.3.27, 6.3.28, 3.5.1 |
| `Chip.reach`, `ats`, `streamBits`, `orderBits`, `preset` | `SMMU_IDR5.OAS`, `SMMU_IDR0.ATS`, `SMMU_IDR1.SIDSIZE`, `SMMU_IDR1.CMDQS`, `SMMU_IDR1.TABLES_PRESET` and `QUEUES_PRESET` | 6.3.6, 6.3.1, 6.3.2 |

## Settings that are `Strange`

| Model | What it says | Source |
|-------|--------------|--------|
| `Strange` is sticky | once a setting below held at any time, the model describes nothing after it: events, page requests and messages written then, or requests passed unchecked, are bounded by no later order | 6.3.9.3 to 6.3.9.5 |
| `Strange`: `preset` | a table or queue at a place fixed by the maker is not described | 6.3.2, 6.3.24, 6.3.26 |
| `Strange`: `orderBits` below 2 | `CMDQ_BASE.LOG2SIZE` is capped at `SMMU_IDR1.CMDQS`, so on such an SMMU a queue written as four places has fewer | 6.3.2, 6.3.26 |
| `Strange`: an order that is not `Harmless` in any place of a queue that may run | the model does not follow which places lie between CONS and PROD, so every place counts while CMDQEN is on, or its last change has not taken effect. A driver fills all four places with orders that are described before it turns the queue on | 4.1, 6.3.9, 6.3.26 |
| `Strange`: page requests, events, values from bit 5 up, ATS without ATSCHK | the queues for events and page requests write to memory; a request that a device says is translated passes unchecked without ATSCHK | 6.3.9, 3.9 |
| `Strange`: a queue of orders other than four places | only LOG2SIZE 2 is described | 6.3.26 |
| `Hasty` | see `Settled` above | 6.3.9 |
| `Guarded` | `STRTAB_BASE`, `STRTAB_BASE_CFG`, `CR2` and the `TABLE_*` fields of `CR1` may be written only while SMMUEN is 0 in both `CR0` and `CR0ACK`; `CMDQ_BASE` and `CMDQ_CONS` only while CMDQEN is; the `QUEUE_*` fields of `CR1` only while every queue is off. Up to version 3.1 such a write is CONSTRAINED UNPREDICTABLE and may fetch from an UNPREDICTABLE address; from 3.2 it is ignored | 6.3.9, 6.3.11, 6.3.12, 6.3.24, 6.3.25, 6.3.26, 6.3.28 |
| `BypassSettled`, `Wrong` on `bypass` | `SMMU_GBPA` is changed by a write with Update set, then a read that shows Update clear; a write without Update, or while Update is still set, is CONSTRAINED UNPREDICTABLE. Only a write that refuses requests (ABORT) is described | 6.3.15.1 |
| `Wrong` on `ordersEnd` (`Adds`) | software moves PROD only past orders it wrote, at most the size of the queue ahead of CONS; otherwise the SMMU may take places nobody wrote. The model allows a move of one to four places from a place where the SMMU was idle, or any value while the queue is off and settled | 3.21.2, 4.1.2 |
| `Wrong` on `interrupts` | an interrupt that is on is sent as a write to memory, at an address the model does not follow | 6.3.17, 3.18 |
| `Begin.twoLevel` | FMT 1 is a table in two levels; bits 11 to 31 of `STRTAB_BASE_CFG` are RES0 or FMT | 6.3.25 |

## Orders

| Model | What it says | Source |
|-------|--------------|--------|
| `Queue` | the queue is at ADDR, aligned to its size, with 2^LOG2SIZE places of 16 bytes; it counts while CMDQEN is on, and while a change of `CR0` has not taken effect | 6.3.26, 6.3.9, 4.1 |
| `Idle`, `Gave` | the SMMU takes orders from CONS up to PROD, in the order of the places, round the queue; software may write orders only past PROD and must make them visible before it moves PROD. A read of CONS counts by its index alone, as ERR is UNKNOWN while there is no error | 3.5.1, 3.5.2, 4.1.2, 6.3.28 |
| `Confirms` | CONS past an order means the order was consumed; the SMMU stops at the first order with an error and its index stays there, so an index equal to PROD means every order was consumed with no error. Only the index (RD, the low 24 bits in the model) counts: ERR is UNKNOWN while there is no error | 4.1.3, 4.1.4, 7.1, 6.3.28 |
| `Synced` | consumption alone proves nothing; a `CMD_SYNC` is complete when CONS is past it, and then every order before it is complete | 4.1.4, 4.7.3 |
| `decode`: `CMD_CFGI_STE` (0x03) | StreamID in word 1, Leaf in word 2 bit 0; for a linear table both values of Leaf invalidate the STE | 4.3.1 |
| `decode`: `CMD_CFGI_STE_RANGE` (0x04) | StreamID in word 1, Range in word 2 bits 0 to 4: the aligned 2^(Range+1) streams; Range 31 is `CMD_CFGI_ALL` | 4.3.2, 4.3.9 |
| `decode`: `CMD_TLBI_NSNH_ALL` (0x30) | every Non-secure, non-Hyp TLB entry | 4.4.4.1 |
| `decode`: `CMD_TLBI_S12_VMALL` (0x28) | every entry of one VMID (word 1 bits 0 to 15), all stages, the translation settings it keeps included | 4.4.3.2, 3.21.1 |
| `decode`: `CMD_TLBI_S2_IPA` (0x2a) | VMID in word 1; Address[31:12] in word 2 bits 12 to 31 and Address[55:32] in word 3 bits 0 to 23; Leaf (word 2 bit 0) 0 invalidates every level of the walk; TG, TTL, TTL128, NUM and SCALE 0 mean no range and no hint; equal in scope to `TLBI IPAS2E1` | 4.4.3.1, 4.4.1.1 |
| `decode`: `CMD_SYNC` (0x46) | CS in word 0 bits 12 and 13; 0 sends no signal | 4.7.3 |
| `decode` gives `.other` for any reserved bit set | a reserved field that is not zero may make the order malformed, or be ignored: either way nothing is counted | 4.1.5 |
| `Harmless` | invalidations and a `CMD_SYNC` without a signal write no memory; `CMD_TLBI_EL2_ALL` (0x20) is an order to forget too, and raises `CERROR_ILL` unless stage 1 and EL2 are there | 4.3, 4.4.2, 4.4.2.7, 4.7.3, 7.1 |
| `ForgetsEntry` needs the named stream in range | the StreamID the order names, before it is aligned to the range, must be below 2^`SIDSIZE`, or the order may do nothing; `CMD_CFGI_ALL` names none | 4.1.7, 4.3.9 |
| `Leaves` of `.orders` | the queue is read no more once CMDQEN is off and `CR0ACK` shows it | 6.3.9.3 |
| `Clean` | no sentence of the standard says it; it follows from two that do. The SMMU may read any reachable structure at any time and keep it until it is invalidated (3.21.3, 3.21.3.1), and it fills the TLB by walks under the STE it holds (3.3.3). So an entry still held can fill the TLB again with what an order just removed, and the model counts an order to forget addresses only once every order to forget entries in its batch is complete before it. Linux orders its orders the same way | 3.21.3, 3.21.3.1, 3.3.3 |
| Out-of-range VMID or address | such an order may do nothing; but no real entry has such a VMID or address, so forgetting it in the model removes nothing real | 4.1.7, 4.4.3.1, 5.2 (S2VMID) |

## What the SMMU keeps

| Model | What it says | Source |
|-------|--------------|--------|
| `HeldEntry` | the SMMU may read any reachable structure at any time, cache it valid or invalid, read its double words in any order, and keep it until it is invalidated | 3.21.3, 3.21.3.1 |
| `HeldDescriptor`, keyed by name and addresses | TLB and walk-cache entries are tagged with the VMID; the translation settings of an STE (S2TTB, VTCR) may be cached in the TLB by VMID, so `CMD_CFGI_STE` alone does not drop them | 3.17, 3.21.1 |
| `Streams` until `CMD_CFGI_ALL` | STEs fetched from an older table stay until invalidated | 3.21.3 |
| `Leaves` and `Hardware.At` | a place stays until an order that covers it is confirmed; turning SMMUEN off waits for nothing | 6.3.9.6 |
| `paths` begins where `walks` may be | a structure or TLB entry that was invalidated, with the invalidation confirmed, is not used again; a walk under way then has fully completed or is stopped and restarted from the beginning, so old pointers to sub-tables are never followed, and the SMMU aborts a fetch from memory software reused; walks a prefetch began are affected the same way | 3.21.1, 3.21.3, 4.7.3 |
| `paths` counts no read that has no effect | after such an invalidation the SMMU may still make further fetches if, and only if, they have no effect on the SMMU or the rest of the system and are not made to addresses with read side effects; nothing they return is used, so they are not touches | 3.21.1, 3.21.3 |
| Requests on their way | a completed `CMD_SYNC` after an invalidation makes every transaction translated with the invalidated entries visible in its shareability domain, for each kind of invalidation the table there lists, `CMD_TLBI_S2_IPA` among them; no later access uses them | 3.21.1, 4.7.3 |
| `Owner`, `Uses` | the SMMU learns whether an STE is valid from its first word, read whole; it reads an STE's double words in any order, so the rest is used only once that word said valid | 3.21.3.1, 5.2 |
| `Touches` past the reach | address bits above the output size are not stored and may be dropped, so a place that reaches past them may touch anything | 6.3.24 |
| `Done` | a range is done only when every place still reachable is apart from it by name and none reaches past the output size | 6.3.9.6, 4.7.3 |
| The SMMU carries out orders while it is off | invalidations with SMMUEN 0 still clear what is cached | 6.3.9.6 |
| Handed over shut, every cache clean | the state of caches and TLBs at reset is IMPLEMENTATION SPECIFIC; software must invalidate them before it turns translation on | 3.11 |

## Walks

| Model | What it says | Source |
|-------|--------------|--------|
| `Begin.streams` | a linear table at ADDR aligned to 64 × 2^LOG2SIZE by the literal LOG2SIZE; streams up to 2^MIN(LOG2SIZE, SIDSIZE); a stream past that is refused | 6.3.24, 6.3.25, 3.3.1 |
| `Step.entry` | STE n at base + 64 × n; V is bit 0 | 5.2, 5.2.1 |
| `Plain`, word 0 | Config (bits 1 to 3) 0b110: stage 1 bypassed, stage 2 translates; every other field of words 0 and 1 zero | 5.2 |
| `Plain`, words 2 and 3 zero | no ATS (EATS), no hardware use of descriptor bits (S2HWU), no CONT, SHCFG 0 so that the descriptor's shareability counts, no override of memory type, DRE 0 | 5.2, 3.22.1, 13.1 |
| `Plain`, word 4 | S2VMID in bits 0 to 15; with 8-bit VMIDs a value with bits 8 to 15 set makes the STE ILLEGAL, which the model treats as described: errs to the device | 5.2 |
| `Plain`, word 5 | S2T0SZ bits 0 to 5 from 21 to 32 and not more input bits than the SMMU has; S2SL0 (bits 6, 7) 1 for a first table of level 1; S2TG (14, 15) 0 for 4 KiB pages; S2AA64 (19) 1; S2ENDI, S2AFFD, S2PTW, S2HD, S2HA, S2S and S2R 0: no stall, no hardware update of descriptors. S2IR0, S2OR0 and S2SH0 (bits 8 to 13), how walks are cached, and S2PS (16 to 18) are free: they change no address the walk reads (A2), and a smaller S2PS only faults more | 5.2 |
| `Plain`, word 6 bits 0 to 3 | S2NSW, S2NSA, S2SL0[2] and S2DS zero: 48-bit descriptors, start level from S2SL0 alone | 5.2 |
| `rootBase`, `rootCount` | S2TTB in words 6 and 7 (bits 196 to 243; the model takes bits 196 to 239 and needs bits 192 to 197 of word 6 zero), aligned to the size of the first table; 2^(34 − T0SZ) descriptors, concatenated tables included. An SMMU with 52-bit addresses takes bits 4 and 5 of S2TTB as address bits whatever the table's size, so the model asks for a multiple of 64 bytes | 5.2; DDI 0487 D8.2 |
| `span`, `Step.table`, `Step.page` | 4 KiB granule: a level 1 descriptor covers 1 GiB, level 2 2 MiB, level 3 4 KiB; bit 0 valid, bit 1 table (or page at level 3); a level 3 descriptor without bit 1 is invalid | DDI 0487 D8.3.1 |
| `descriptorAddress` | the output address is bits 12 to 47 | DDI 0487 D8.3.1 (Tables D8-51, D8-53) |
| `Tame`, `Odd` | stage 2 descriptor bits 48 to 50 RES0, 51 DBM, 52 Contiguous, 53 RES0 (or XN[0]), 59 to 63 RES0 or for an SMMU: not described. Bit 54 is XN, bits 55 to 58 are ignored or for software: described, they change no address. In a block, bits 12 to n−1 (bit 16 nT included) are RES0, and bit 11 is RES0 or FnXS in every descriptor: not described | DDI 0487 D8.3.1 (Tables D8-51, D8-53) |
| `Step.page` write flag | S2AP[1], bit 7, allows writes; a destructive read is turned into a plain one with DRE 0, so a read-only page stays read-only | DDI 0487 D8.4.2; 3.22.1, 3.22.2 |

## Questions VZ8.1 settled

- **Does `CMD_TLBI_NSNH_ALL` with `CMD_CFGI_ALL` remove what firmware left in EL2 stream worlds?** For the devices that matter, yes.
  A TLB entry inserted for any EL2 stream world never matches a lookup for the NS-EL1 world (3.17), and an STE that translates at
  stage 2 alone has its STRW ignored, so its world is NS-EL1 (5.2). An entry that firmware left under EL2 can therefore serve no
  stream that the kernel configures. Section 3.11 still asks for `CMD_TLBI_EL2_ALL` when all Non-secure TLB information is to go,
  and that order is a stage 1 order: it raises `CERROR_ILL` unless `SMMU_IDR0.S1P` and `SMMU_IDR0.Hyp` are both 1 (4.4.2.7).
  So the kernel issues it only on an SMMU that has both.
- **What bounds a transaction that stalled, or sits in the interconnect?** Nothing stalls: `Plain` keeps S2S and S2R 0. A
  transaction already translated is bounded by the `CMD_SYNC` after the invalidation that removed its translation: once that is
  complete, the transaction is visible in its shareability domain and no access can use the old translation (3.21.1, 4.7.3).
  Turning SMMUEN off bounds nothing (6.3.9.6).
- **Under which shareability does reuse observe a device's last write?** The SMMU combines the incoming shareability with the
  descriptor's and takes the stronger (13.1.4, 13.1.5); Device and Normal Non-cacheable memory are always Outer Shareable (13.1.7);
  with SHCFG 0 the descriptor's SH field decides. A kernel that writes stage 2 descriptors with SH Outer Shareable observes, after
  the `CMD_SYNC`, every write of the device in the Outer Shareable domain.
- **Which section says that off is not over?** 6.3.9.6. odo-drive cited 3.11 and 3.21 for it in one place and 3.11 and 6.3.9.6 in
  another; 3.11 only says that turning SMMUEN on or off invalidates nothing, and 3.21 is the general section on what completes.

## Second reading

The table was read a second time on 29 December 2026, as VZ8.1 asks. **This was an independent Claude reading, not a person's:** a
fresh agent that had not seen the author's reasoning was given IHI 0070 H.a, DDI 0487 N.a, the Lean files and this table, and asked to
check each row against its section and to look for facts of the model that no row lists. Adam, the maintainer, may still read it.

It found, and the model was changed for each:

- The queue's size is capped at `SMMU_IDR1.CMDQS`, which the model did not read (`Chip.orderBits`, `Strange`).
- A write of `SMMU_CMDQ_PROD` that does not add orders in order lets the SMMU take places nobody wrote (`Adds`, `Wrong`).
- With 52-bit addresses, bits 4 and 5 of S2TTB are address bits for a first table of any size (`Plain` asks for a multiple of 64).
- A strange state did not stay strange: what an SMMU did while a queue of events was on, for example, was forgotten once it was off
  (`Strange` now holds of every trace after one where `StrangeNow` held; the rule for undescribed orders moved into it).
- `Queue` held only while CMDQEN was on and settled; it now also holds while a change has not taken effect.
- The StreamID that `CMD_CFGI_STE` names must be in range itself, not only the first stream of its range (`Act.entries`).
- CONS's ERR field is UNKNOWN, so `Confirms` reads only the index; `RA` and RES0 bits of the base registers are dropped; bit 11 of a
  descriptor is not described.
- Rows were missing or cited wrongly: `Owner` and `Uses`, `Touches` past the reach, the `Leaves` of the queue, `CMD_CFGI_ALL` (4.3.9),
  `CERROR_ILL` for `CMD_TLBI_EL2_ALL` (4.4.2), the S2TTB bits and the free fields of word 5. `docs/ASSUMPTIONS.md` now names the cache
  fields of A2 and the features that A3 and A5 assume are off.

Review on pull request 1 then found three more, all fixed there: `Done` counted a place by its name alone even when it reaches past the
output size and may touch anything, the model kept `RA` in the address of the table of streams, and `Idle` read all of CONS where only its index counts.

## Third reading: `paths` (version 0.1.1)

0.1.1 made `paths` begin where `walks` is now, so a place the SMMU forgot yields no more walks. That lets proofs trust the hardware for
more, so on 30 December 2026 it had a reading of its own, again an **independent Claude agent**, not a person, given IHI 0070 H.a,
the Lean files and this table, and asked about the exact conditions: which invalidation covers which cached structure, walks under way
when the `CMD_SYNC` completes, and prefetch (3.17, 3.21.1, 3.21.3, 3.21.3.1, 4.4.3.1, 4.4.3.2, 4.7.3, 16.2).

- Which order forgets which structure: holds. `ForgetsEntry`, `ForgetsTable`, `ForgetsAddresses` and the root's VMID-wide forgetting
  match 16.2's lists, and each errs to the side of the device where they differ.
- Walks under way: holds. A restarted walk starts from what is reachable now, which `walks` still finds; places of a walk that ended stay.
- Prefetch: holds. Prefetch orders are not `Harmless`, so a driver that gives one is strange, and a prefetch walk is affected as any other.
- One condition was not cited: the SMMU may still make reads without effect after the forgetting is confirmed. It is now a row above
  and a sentence of the docstring of `paths`. No definition changed.

## What changed from odo-drive 0.1.21's model

These are the facts where the model it came from said more than the standard. None was used by odo-drive's driver as it then was.

- `Ordered` let the SMMU start from any place of the queue while the orders of a flush sat at places 0 to 3. Started elsewhere, the
  SMMU runs them rotated, and a confirmed flush proves nothing. `Gave` puts order k at place (old + k) mod 4.
- `Idle` took a write to `SMMU_CMDQ_CONS` at any time; it is guarded by CMDQEN (`Guarded`).
- `Plain` ignored bits 0 to 3 of word 6; S2DS among them changes how every descriptor is read.
- The table of streams was taken to hold 2^LOG2SIZE streams; it holds 2^MIN(LOG2SIZE, SIDSIZE), and a reserved bit in
  `STRTAB_BASE_CFG` now leads anywhere even after it is gone, until `CMD_CFGI_ALL`.
- Two settings it did not name: a table or queue fixed by the maker (`Chip.preset`), and the writes of `Wrong`.

These widen what is described, each checked against the standard: descriptors may carry XN and the software bits; pages carry
their write permission; places are kept by VMID, so a page found through one stream serves every stream with that name, as a TLB
does; and orders forget by stream, by name or by address, not only all at once.
