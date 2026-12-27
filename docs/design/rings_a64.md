# Rings on the 64-bit Arm boards

Status: **stage one is written for the Raspberry Pi 4 and ran on it on 2026-12-27**, as a monitor in
memory: the levels, `coretest run` and `service`, the gallery at sixty frames with the console beside
it, files over Wi-Fi, and the cores' way home and back. Not seen yet: an interrupt taken at EL2 and
its BRK (`el3test`), a program's fault report, a cold start of an installed image.
Stages two to five are a plan. Nothing here protects the monitor from a program yet; the first
stage that does is stage two.

The Raspberry Pi 4 is the approved exception to the rule that Anvil's monitor stays at EL3
([`ARCHITECTURE.md`](../ARCHITECTURE.md), "Architecture and privileged execution contract"): the board is
still entered at EL3 through Anvil's own stub, and EL3 holds Anvil's code and nobody else's.

## 1. The picture

| Level | Who | What it may do |
|---|---|---|
| EL3 | `RaspberryPi4/Lib/el3_rest.pi4`, some 60 instructions and a vector table | Bring a core down to EL2, take cores 1 to 3 back into the firmware's waiting loop, read the registers only EL3 can, hand a fault of its own down |
| EL2 | Anvil: the monitor, its drivers, the console's core, the drawing core, the calculation workers, **and every program built without `EnableUnprivilegedMode`** | Everything |
| EL1 | Nobody | - |
| EL0 | Programs built with `EnableUnprivilegedMode` (from stage two on) | Their own memory, the shared pages they are given, and `svc` |

### Why the kernel is at EL2 and not at EL1

The first sketch had the monitor at EL1. The code rules that out:

1. **Every program that uses `.f` executes `msr cptr_el2` in its first instructions.** The compiler's
   start-up writes it (`EmitCore_A64.pbi`, "open the EL2 floating-point gate"). At EL1 that
   instruction is undefined, so an old program entered at EL1 stops before its first line. The
   gallery is one. Trapping and skipping the instruction would be a workaround inside the kernel for
   as long as there are old programs.
2. **What programs carry with them knows EL2 and EL3 and nothing else.** `mmu.pi4`, `exceptions.pbi`
   and `interrupts.pi4` ask `CurrentEL` and choose between two sets of registers. At EL1 they
   would take the EL2 set and trap.
3. **The same files' EL2 halves already exist** and the ones for the MMU ran on this board before
   the EL3 stub. An EL1 half would be new everywhere.
4. EL2 can be the kernel of an EL0 program directly. With `HCR_EL2.TGE` set, every exception from EL0
   that would go to EL1 goes to EL2, `svc` included. There is no stop at EL1 on the way.

What EL2 costs against EL1: the Cortex-A72 and A53 have no `HCR_EL2.E2H`, so EL2 has one table
register (`TTBR0_EL2`), not two, and an EL0 program does not share the kernel's tables. That turns
out to be what is wanted; see the next section.

### Whose tables, on which core

* **The kernel's**: `TTBR0_EL2`, the identity map there is today, on every core. EL0 never
  walks it. There is no kernel half to hide and nothing to switch when a program is entered.
* **The program's**: a stage-2 table, `VTTBR_EL2`, with `HCR_EL2.TGE`, `DC` and `VM` set. The EL0
  program's stage 1 is then off, its memory is Normal write-back by `DC`, and the stage-2 entries
  say what it reaches and how: read, write, execute. What is not in the table does not exist
  for it. Each table has its own VMID, so entering another program flushes nothing.
* Addresses stay **the same number on both sides**. One program runs at a time, its container says
  where it lies, and a pointer it passes can be used by the kernel as it stands once it has been
  checked. Giving programs addresses of their own would make every service translate; it buys
  nothing while there is one program.

An alternative with stage-1 tables at EL1 and a stub there that forwards with `hvc` stays open if
the A72 does something unexpected with `TGE` and `DC` together. It costs a second exception a call.

### What a program sees

| Region | Right |
|---|---|
| Its image, `load` to `load + imglen` (the compiler puts `DataSection` tables and text literals here) | read, execute |
| Its variables, `bssbase` to `bssbase + bsslen` | read, write |
| Its stack: 1 MiB below the stack top the container names | read, write |
| The heap window, when the program asks for one (`#MEMORY_HEAP_HANDED = 1`) | read, write |
| The service page: a table in the shape of today's, and one `svc` stub a slot | read, execute |
| The answer page: texts the kernel hands back | read |
| The drawing ring, writing end (stage four) | read, write |
| Everything else: devices, the monitor, the frame buffers, the page that outlives a restart | not there |

## 2. The service door

A program calls a service today with `blr` to an address in the table it got in `x0`, arguments in
`x0` to `x7`, the answer in `x0`. **That stays, source for source.** An EL0 program gets a table with
the same header and the same slot numbers, whose entries point at stubs in the service page:

```
svc #slot
ret
```

The kernel's vector for "synchronous, from a lower level" reads the slot out of `ESR_EL2`, saves
what the program must find again (`ELR_EL2`, `SPSR_EL2`, `x30`; its stack pointer is `SP_EL0` and
keeps itself), goes onto the kernel's stack, calls the slot's checking procedure and returns with
`eret`. `x1` to `x18` are cleared on the way back, so no kernel address leaves in one.

### What each group needs at the door

"Range" is: the whole of `[p, p + n)` lies in one region of the program's with the right the
service uses, tested against at most six pairs. A text is measured by the kernel inside that range
with a limit, never by reading on to a zero.

| Slots | Group | At the door |
|---|---|---|
| 0-15 | Core | `SvcBoardName`, `SvcErrText`, `SvcErrDetail` answer with pointers into the monitor: the text is copied to the answer page and its address there is returned. `SvcRequireCap` takes two texts. `SvcSeamFill` and `SvcSeamGet` (a program's procedure called by the monitor, and the reverse) are **refused**. `SvcReboot` stays: a program may end the board, as `reset` may |
| 16-23 | Clock | `SvcUtc` writes a record: range, write |
| 24-39 | Console | Numbers, and `SvcText` / `SvcTextWidth`: a text |
| 40-47 | Touch | `SvcTouchPoll`: a record, write |
| 48-63, 192-199 | Files | A path (text); `SvcFileReadAt` and `SvcFileHReadAt`: range, write; `SvcFileWriteAll` and `SvcFileAppend`: range, read. The drivers copy with the processor or DMA into the program's memory directly, after the check |
| 64-71 | Settings | Texts, and a buffer with its size |
| 72-95, 200-207 | Network | Buffers with their sizes, names. While the console's core owns the network the request already travels as a copy; the check comes before the copy |
| 96-107 | USB | A block buffer of 512 bytes. `SvcUsbWriteBlock` writes the medium past the file system: refused at EL0 |
| 108-143 | GPIO, I2C, SPI, UART | Numbers, and transfer buffers. This is how such a program reaches the header at all |
| 144-167 | Vehicle link, GNSS | Records, write; `SvcGnssErrText`: a text back |
| 168-183 | Crypto, random | Ranges. The graphics, text and input dispatchers sit here too; next section |
| 184 on | Parallel | `SvcParallelRun` takes a procedure of the program: it must run at EL0 on the other cores, under the same stage-2 table. Until stage four it answers `SVC_ENOSYS` at EL0 |

The number of a slot is not enough to know what to check. So the kernel gets **one table, a row a
slot: which arguments are texts, which are ranges, where the length is, which right**. A slot
without a row is refused. That makes a new slot unreachable from EL0 until somebody has said what
its arguments are, and `tools/` gets a check that compares the rows with `abi.pbi`.

**A program can change its memory while the kernel reads it**: another of its cores can, from stage
four on. Whatever is judged is therefore copied first and judged in the copy: lengths, records,
the pointers inside records. Bulk data (pixels, file contents) is not judged, only read or written
inside a range that was checked, so it need not be copied.

### What a call costs

Counted, not measured. Today: one `blr`, one `ret`. Through the door: the stub (2 instructions),
two changes of level, about 45 instructions to save, switch and find the slot, about 12 for each
pointer, about 35 to go back: **some 95 instructions and two level changes more than today**. At
1.5 GHz the instructions are in the order of 0.1 us. What the two level changes cost on this
core is not written down anywhere in this repository and has to be measured first in stage two
(a loop of `SvcAbiMinor`, 100,000 calls). With an allowance of 0.3 us for a whole call:

| Calls a frame | Of 16,650 us |
|---|---|
| 100 | 30 us, 0.2 % |
| 1,000 | 300 us, 1.8 % |
| 5,000 | 1,500 us, 9 % |

The drawing is where the thousands would be, and it can stay off the door. The requests of the
graphics service already go into a ring that core 2 empties (`draw_core.pi4`), and hold
numbers, texts and lists and no pointer into the driver. Today core 0's *monitor* code writes that
ring, inside the service call. For an EL0 program the writing end moves into the program: the ring's
memory and core 0's words are mapped for it, the graphics client writes a request there itself, and
`svc` is left for what has to wait (a request that has an answer, the end of a frame, a full ring)
and for waking the drawing core. The drawing core then may not believe the ring: it copies each
request's head out, checks the size, and checks every pointer in it against the program's
regions (`avsMay` is that check already, with limits core 0 supplies; the limits must then come from
the kernel and not from the ring).

## 3. A program that faults

At EL0 a fault arrives at the kernel's "from a lower level" vectors, on the kernel's own stack, while
no monitor code is in the middle of anything on that core. So the program can be ended there: the
report is printed and written into the stop record as today, with the level it came from, and core 0
goes on **behind the entry in `RunAt`**, exactly as if the program had returned, with a result
that says it did not. `RunAt` already does what has to follow: brings the service cores home, closes
the graphics, input and file owners, restores the console.

What is needed beyond that:

* The drawing core may hold a half-filled frame. `Abort` and `Close` are always carried out; the
  service's reset already covers a program that returned without closing.
* The console's core is asked to end as at any return.
* Cores 1 to 3 inside a part of a calculation: at EL0 they are stopped by an interrupt from core 0
  (an SGI to EL2), not waited for. At EL2, old programs, the five-second bound stays.
* Deployed (`AnvilDeployed()`): the program ends, the board restarts as today. Nothing opens.

A program that loops forever is ended the same way by a timer interrupt, which an EL0 program cannot
mask. That gives `stop` a second, hard form that does not restart the board (stage five).

## 4. Old programs

Every container built until now, and everything built without the word, runs as it does today: at
the monitor's level, with the real table, with every right. The loader has to know which is which
**from the container**, and today it cannot:

* The compiler's PMFBOOT flags are bit 0 (returns), bit 1 (device tree) and bit 2 (services).
  `EnableUnprivilegedMode` sets none (`PmfContainer.pbi`, the flag constants; `A64Assembler.pbi`,
  where `ExportPmfContainer` is called). **The compiler needs one line there: bit 3, "built for
  EL0", when `A64Unprivileged` is set.** Without it stage two has no honest way to choose.
* A raw image given to `run` has no container: old, always.

What will be printed:

```
Starting the program at 00A00000 at exception level 0. It reaches its own memory and
Anvil's services, and nothing else. ...

Starting the payload at 00A00000. Control leaves the monitor now, ...
```

An older Anvil ignores bit 3 and enters such a program at its own level. That works, because the
program calls through the table either way.

## 5. The compiler's half, as found

`EnableUnprivilegedMode` on A64 (2026-12-25), read in the compiler's sources and help:

* **Entry**: by `eret` at the load address with `SPSR.M = 0`, MMU state and mapping the kernel's
  business. The start-up sets its own `SP` from `StackAddress`, clears its own variables, takes
  `x1` / `x2` / `x3` as a heap window when `x3` is `$3150414548464D50`, writes `FPCR` (EL0's own)
  and touches **neither the interrupt masks nor `CPTR_EL2`**.
* **Before entry the kernel must** map image, variables and stack and set `CPACR_EL1.FPEN = 11`
  if the program uses `.f` or `.d`.
* **Layout**: `LoadAddress` and `BssAddress` are multiples of `$1000`; code and variables share no
  page; the image can be read-only and executable.
* **Refused by the compiler**, by instruction word: every system register or operation whose `op1`
  is not 3, `DAIF`, `eret`, `hvc`, `smc`, debug-state instructions, a write of `CNTFRQ_EL0`.
  `.word` is not looked at. **Let through**: the counters and cache maintenance by address, which the
  kernel may open (`CNTKCTL_EL1`, `SCTLR_EL1.UCI`, `UCT`, `DZE`) or let trap.
* **Heap**: `#MEMORY_HEAP_BYTES` in its own variables, or `#MEMORY_HEAP_HANDED = 1`.
* **Services**: "calls its kernel with SVC". No numbers and no register use are defined: that is the
  kernel's, so section 2 defines it. `--entry-returns` and `--wants-services` are not refused with it.
* **Never run**: the compiler's own text says that the drop to EL0, the return by `svc`, the traps and
  a read-only page were compiled and read, not run.

The RP2350 halves of the same days say the same in their own terms: the kernel loads, enters below
its level, opens the floating-point unit, protects by MPU or PMP; `SVC` or `ecall` calls it; no
number is defined.

Missing for Anvil: the container flag above. Wanted, not needed: the size of the stack (the
container has its top only, so the kernel maps a fixed 1 MiB).

## 6. The stages

**Stage one, built: the monitor at EL2 on every core, EL3 reduced to its duties.** Protects nothing.
It gives: exceptions that EL3 no longer has to take, a kernel level that EL0 can call, and one place
that lists what EL3 is for. What can break, and how to see it, is in section 8.

**Stage two: an EL0 program, its table, the door. The first stage that protects.** The stage-2 table
from the container's numbers; entry and exit; the service page; the slots that take no pointer, and
texts; every other slot refused by name; a fault ends the program. Test: a program that prints and
returns; one that reads `$200000`; one that writes to a device; one that writes its own code; one that
passes the monitor's address to a service; one that executes `msr daifset`. Each must end with a
sentence and the prompt. Measure the door.

**Stage three: the pointers.** The table of rows; files, network, settings, buses. Test: a file
program at EL0, `tools/` check of the rows, and a program that passes ranges one byte too long.

**Stage four: the other cores.** The ring's writing end in the program, the drawing core checking what
it takes out, `SvcParallelRun` at EL0 on cores 1 to 3. Test: the gallery at EL0, at sixty frames, next
to the gallery at EL2.

**Stage five: time.** The kernel's timer interrupt during a program: a hard stop, and a deadman that
does not need a restart.

A deployed board could then refuse to start a program that is not built for EL0. That is a decision
for whoever owns the board, not a stage.

## 7. What is not worth doing, or cannot be done

* **Keeping the monitor out of EL3's few instructions.** This chip has no memory that only the secure
  side can write. The EL3 part is a boundary of duties, not of trust.
* **Keeping DMA out.** The graphics chip, the DMA engine, USB and the network controller read and
  write by physical address and pass no table of the processor's. A program never talks to them itself, so what
  protects memory from them is that the drivers check. The V3D has an MMU of its own that the driver sets.
* **Direct device access from EL0**, for tight pin timing. A page of a device can be mapped for one
  program; a page of GPIO is every pin. If somebody needs it, it is a program for EL2.
* **Separate addresses for each program**, while one program runs at a time.
* **PSCI.** Nothing here asks for it. `booti` is refused while cores wait at EL3; see below.
* **EL1.** It stays empty.

### The other boards

| Board | Now | Why |
|---|---|---|
| Raspberry Pi 4 | EL2 from stage one | this document |
| Raspberry Pi 5 | EL3, unchanged | It shares `board.pi4`, and the step is compiled out for its chip. Its other cores are not used, its idle wait has never been qualified, the A76 has registers this step does not set, and no board is at hand to try it. The shared files choose by `CurrentEL`, so both levels work in them |
| Raspberry Pi 3 | EL3, unchanged | Its own board file refuses any other level at entry, on purpose, and its cores wait in its own stub's loop. The A53 has the same EL2: the step carries over, the loop's address and the interrupt path do not |
| ROCK Pi 4C | EL3, unchanged | GICv3: `ICC_SRE_EL3` and `ICC_SRE_EL2` have to be opened on the way down, which nothing here does |
| UNO Q | EL1, where its UEFI firmware enters it, unchanged | EL3 belongs to the board maker's firmware. From EL1 an EL0 program needs stage-1 tables instead of stage-2 ones |
| Zentaji | its own two modes | another architecture |

## 8. Stage one in detail

### Order at the start

1. The boot stub enters core 0 at EL3 and leaves cores 1 to 3 in its loop. **The stub is unchanged.**
2. The compiler's start-up runs at EL3, as before.
3. `Main` moves its stack and calls `MonStepDown` (`RaspberryPi4/Board/step_down.pi4`): it arms the watchdog,
   raises a count in the page that outlives a restart, invalidates the data caches while it can
   still reach the lines of the secure side, leaves a mark in the padding at the end of the
   stub's 512 bytes, and steps down. The count is cleared at the first recorded step of the start.
   After two starts in a row that did not get there, and when the MMU or a cache of EL3 is on, the
   monitor stays at EL3 without its other cores and says why.
4. Vectors, interrupt controller, tables and caches are set up afterwards, once, at EL2.

A monitor that another one starts with `run` is entered at that one's level. If that is EL2 it finds
the mark and uses the EL3 part below it. The firmware loads the stub anew at every start, so a mark
never outlives its monitor, and a foreign stub has none: then the other cores are not used, as before.

### Every EL3-specific access, and what became of it

| Where | Was | Is |
|---|---|---|
| `mmu.pi4` | `SCTLR`, `TTBR0`, `TCR`, `MAIR`, `TLBI ALLE3`, by `CurrentEL` | unchanged; the EL2 half runs |
| `exceptions.pbi` | `VBAR`, `ESR`, `ELR`, `FAR`, `SPSR`, `TPIDR`, `CPTR`, by `CurrentEL` | unchanged; the EL2 half runs |
| `interrupts.pi4` | GIC secure view (`GICD_CTLR = 3`, `GICC_CTLR = $1E7`), group check | unchanged; the non-secure half runs (both 1, no group registers) |
| `mmu_secondary.pi4` | whole join at EL3 | cold checks, `SMPEN` and the L1 invalidate at EL3; step down; `TLBI ALLE2` and the EL2 registers |
| `core_worker_impl.pi4` | primary and worker at EL3; `SCTLR/TTBR0/TCR/MAIR_EL3` as witness | arrival at EL3 required, primary at EL2 required, EL2 registers as witness |
| `core_accept.pi4` | `SCTLR_EL3` off, `TLBI ALLE3`, loop in place; `CPUECTLR_EL1` read directly | `SCTLR_EL2` off, `TLBI ALLE2`, `SMC` home; `CPUECTLR_EL1` read by EL3 for it |
| `console_core.pi4` | `VBAR_EL3` of the service cores | the level's own |
| `timer_el3.pbi` | `CNTPS_*_EL1`, INTID 29, `SCR_EL3 = $5B3` | at EL2 `CNTHP_*_EL2`, INTID 26, `HCR_EL2.IMO`; at EL3 as before |
| `el3_acceptance.pi4` | `VBAR/ESR/ELR/SPSR_EL3`, mode EL3h | the level's own |
| `cooperative_a64.pbi` | EL3 only, `CPTR_EL3` | EL2 as well, `CPTR_EL2` |
| `prompt_idle.pbi`, `vulkan_console.pi4` | `WFE` only at EL3 | at EL2 on this chip; four waits measured at every start |
| `hw_boot.pi4` | refuses at EL3 | refuses while cores wait at EL3 |
| `preempt_a64.pbi` | EL3 only | unchanged; not part of the monitor |
| Counters, `CNTKCTL_EL1`, `DC/IC` by address and by set and way, `CSSELR/CCSIDR/CLIDR_EL1`, `DAIF`, `MPIDR/MIDR_EL1` | - | the same at both levels |

`HCR_EL2 = $80000038`, `CPTR_EL2 = $33FF`, `SCTLR_EL2 = $30C50830`, `CNTHCTL_EL2 = 3`; `HSTR_EL2`,
`VTTBR_EL2`, `CNTVOFF_EL2`, `CNTHP_CTL_EL2`, `CNTKCTL_EL1`, `HACR_EL2`, `ACTLR_EL2`, `AMAIR_EL2` and `MDCR_EL3` zero; `VTCR_EL2 = $80000000`; `MDCR_EL2` the number of event counters; `VPIDR_EL2`, `VMPIDR_EL2` the core's own. `SCR_EL3` goes from the stub's
`$5B3` to `$531`: `SMC` allowed, physical IRQ no longer to EL3.

### The secure side and the caches

EL3 reads and writes memory as Secure, EL2 as Non-secure, and the caches keep the two apart by a tag. The
memory itself does not on this chip. So a line written at EL3 through a cache would be invisible at EL2.
It cannot happen: whatever is in the caches at the start is thrown away at EL3, the step is refused with EL3's MMU or a cache on, EL3 never turns them on afterwards,
and a monitor that starts another one cleans and invalidates everything first.

### What could break

| Sign | Look at |
|---|---|
| Restarts every 15 seconds, then a start that says it stayed at EL3 | the step itself, or what comes before the first recorded step |
| "The interrupt controller was not prepared" | the non-secure GIC view; harmless for a polled monitor |
| A recorded restart in "the last preparations before the prompt" | the counter's event does not wake `WFE` at EL2 |
| `coretest run` fails with `error=-6` | a core did not come down or did not join |
| `coretest run` passes, the next `run` says a core would not go back | the way home by `SMC` |
| Pictures or uploads with stale lines | an access that is Secure on one side: none is known |
