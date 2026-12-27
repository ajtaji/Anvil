# Rings on the 64-bit Arm boards

Status: **stage one runs on the Raspberry Pi 4** since build 612 (2026-12-27). **Stage two, the first that keeps a
program out of the monitor's memory, is written and compiles; it has not run on a board.** Stages three to five are a plan.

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

**Stage two, built and run on a board: an EL0 program, its table, the door. The first stage that protects.** Section 9.

**Stage three: the rest of the services.** Writing files, the network, the buses, and what of the settings a
program may see. Each needs a rule, not only a range: which files, which pins, which keys.

**Stage four, the drawing core: built, see "The UI kit" in section 9.** Left of it: `SvcParallelRun` at EL0 on cores 1 to 3.

**Stage five: time.** The hard stop came with stage two. Left: a deadman that ends the program and
not the board.

A deployed board can refuse every program that is not built for EL0 (`deploy.level0`, section 9). Whether it does is a decision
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

## 9. Stage two in detail

`RaspberryPi4/Board/level0.pi4` (tables, entry, vectors, report) and `Anvil/Kernel/AArch64/level0_door.pbi` (the rows and
the judging). Where this section and the plan above differ, this is what was built.

### The regime, and the doubt about it

`HCR_EL2 = $88001039`: `TGE`, `DC` and `VM` with stage one's `RW`, `AMO`, `IMO`, `FMO`. Whether `TGE` and `DC` go together was
open. In the architecture's description of a translation at EL0 the first stage is on only with `TGE` and `DC` both 0 and
`SCTLR_EL1.M` 1; the second stage is on with `VM` or `DC` 1; `DC` alone gives the first stage's off state the type
Normal write-back; and the one case that turns the second stage off for EL0 is `E2H` and `TGE` together, which this core does not
have. So nothing in the three depends on another being 0. The other way, tables at EL1 and a stub there that
passes on by `hvc`, needs two exceptions a call and a level that has to be protected as well.

It is not taken on trust: `AT S12E0R` and `AT S12E0W` make the processor walk the program's own tables, under the same
registers, before every entry. The monitor's image, table of services, page tables, stack, record page, every region of its
map, the serial port, the interrupt controller, the watchdog, the PCIe window and the frame buffer must answer with a fault for reading
and for writing, the program's code for writing, and its own pages with their own address. Otherwise the program is not
entered. What `AT` cannot ask is whether code may run somewhere; the test program `g2_data` does.

### What a program has

Image (read, execute), variables, stack and heap window (read, write), the service page at `$900000000` (read, execute) and the
answer page behind it (read). The stack is 1 MiB unless the container says; the page below it is left out of the heap window. The rest of the last page
of the image and of the variables, the stack and the heap window are cleared before the entry, and all of its memory, the
code with it, when it has ended. A restart in the middle leaves the code; the next start clears it before anything is
entered (64 bytes of the start's record page say where it is).

**Its files are one folder**: the one its container was started from, or the one `level0.folder` names. The path is taken apart at the
door and put together below that folder, without `..`, partitions and links, and the folder is known by its identity. The monitor's
own files (settings, message log, the radio's two) are refused by what was opened, by directory entry and first cluster,
because names can be written in ways no list has: FAT takes a dotless i for an I, and exFAT brings its own table.

**What it was entered at stays.** The compiler writes into the container that a program is built for level 0 and how much stack it has, and
nothing at the console changes that. `run` without an address refuses after such a program instead of entering its image at
level 2, and the image is gone by then.

### The door

152 services have a row: 33 take numbers alone and are called straight from the vectors, 36 are judged, 2 have a fixed
answer, 81 are refused by name. Of the judged, 18 do something narrower than for other programs (`level0_own.pbi`), and three have no answer at
all and give 0, not what a register of the monitor's happened to hold. A slot without a row is refused, and `tools/level0_rows_check.py` fails until it has one.

| At level 0 | Services |
|---|---|
| Within reach | the version and the board, the deadman, `SvcBootOk`, `SvcReboot`, error texts; the clock; the screen by rectangle, text, line and frame; the UI kit's graphics and input; touch; reading files and folders; the header's GPIO pins; SHA-256 and random bytes; `SvcStopAsked`; `SvcPrint` |
| Refused | cell text; writing files; the settings, which hold the networks' keys, and their file; the network and TLS; USB; I2C, SPI, UART; vehicle link, satellite receiver; other cores; module seams |

`SvcPrint` (slot 189, ABI 1.20) is new, because a program at level 0 has no serial port to write to.

Two things were found that a program at EL2 could always do and one at EL0 must not: a rectangle of nearly 2^63 pixels wrapped round in the drawing's
own clipping, so coordinates are held to 16 bits; and a file read can name `SETTINGS.TXT`.

**Its text** comes in whole lines with `program| ` in front, which no line of the monitor's has, so neither a person nor
`tools/board_run.py` takes it for the monitor's. Control codes are dots. It goes to the host that started the program.

**No call is long.** Reads and SHA-256 work in pieces of 64 KiB and look for `stop now` between them. The console's core takes 512 characters
of the program's a round and then looks at what was typed. On a deployed board, where the text goes to the log on the medium, 8 KiB pass at
once and 2 KiB a minute after that. `SvcBootOk` is written once.

**Cost, counted in the built image**: a service of numbers alone passes 103 instructions (2 in the stub, 37 on the way in, 64 on the way out, 50 of those clear
registers) and two changes of level; a judged one some hundreds more, and its texts are copied. The time is for the board: `a_good` prints it for both kinds.

### The UI kit

A program of the kit runs at level 0 as it is (`Anvil/Kernel/AArch64/level0_kit.pbi`; the gallery is `ui_gallery_level0.pi4`, three addresses and
two words in front of the unchanged source). `QUERY` of the graphics and of the input service answers with a stub of the service page
in the place of the monitor's own procedure, and from there each request is one `svc`.

**The ring stays the monitor's.** The plan was to give the program the writing end of the drawing core's ring and to save the `svc`. It was not built, for
three reasons. A frame of the kit has one request a text and one a run of shapes, some hundreds, and an `svc` is about 130 instructions of a frame's
25 million cycles. The bytes have to be judged and copied in any case; from a shared ring the drawing core would do it, whose time is the scarce one. And
every word of such a ring would be hostile while it is read: the counts, the sizes, the request changed between the look and the use. As
it is, the request is judged on the program's own core while the program stands still, and the drawing core never sees memory a program can
change, but for pixels and long lists that are lent while core 0 waits. If a program ever needs thousands of requests a
frame, a list of them in the program's own memory and one `svc` for the list keeps all of that.

| Judged at the door | Judged by the service, for every program |
|---|---|
| the request's number, the record's size, the record read once | that a font, target, picture, glass is one the program has |
| a text: copied, 4095 bytes, its end inside the program | widths, heights, scales, slots, rectangles |
| shapes, lines, pixels: the count, the whole range the program's, the address turned into the one the monitor finds it at | the order of requests |
| a shape's numbers: finite, below 2^30 | floats of all other records: finite, 1,000,000 at most |
| answers: into memory the program may write; no address of the monitor's in one | |

**Three walls behind each other for memory.** The door finds the range in one of the program's regions. Then it asks the processor, page by page,
whether level 2 itself can go there (`at s1e2r`, `at s1e2w`): a page the monitor has no way to would stop the board at the first read, and so
ends the program instead. No access is made to find out, so no fault has to be told apart from the monitor's own. And what is called behind the
door gets that one block and the copy of the record as the only memory the request may name (`SvcJudgedMay`), on core 0 as the drawing core gets
its two limits. There is no switch that says "judged" and lets everything through.

**A frame has a budget.** The chip draws a frame to its end and nothing else until then; 850 shapes as large as the screen are five seconds.
What a program at level 0 draws is counted in pixels, as far as the clip lets them through, a shape's own program (5.7 to 6.3 ns a pixel) six times a plain color
(1.1), a letter or a box twice, a pass of a blur sixteen times. At 64 times the screen in shapes, some 0.4 s, the request
that goes over answers `#NEON_SERVICE_ERR_FILL` (-21509), and so does each one after it, the frame's end too, until the program aborts the frame.
It never reaches the chip. A heavy page of the gallery is below three. Programs at level 2 have no budget.

**A screen that cannot be closed is taken away.** A frame that is given up on after 2 seconds has as long again when the screen is closed. If it is
still not done, or the device is lost, or a change of targets failed half way with the memory full, the monitor closes the chip's way to the memory
and resets it (`AvsSurfaceHalt`), takes everything of the program's down without asking the renderer, and builds its own renderer anew as after every program.
That is for programs at both levels. Before, the board started again. It still does when the drawing core itself does not come home, or
the chip's reset is refused.

**Numbers that are used up.** Each flush of the input takes a number out of 2^31. They begin again when a program gives its input back, and
the handles of pictures and of the screen when it is opened.

**A shape that is next to nothing across** is drawn whole. Cutting one divides by its width in its own coordinates; a scale outside a millionth to a
million, or a number beyond 2^30, is not cut.

**What the program's keyboard cannot take: Ctrl+Alt+Del.** A program that has the screen gets the keys of the board's own keyboard, and could draw a
prompt and read what is typed at it. The keys come to it through the monitor alone, one `svc` a look, and there this one is kept back: it ends
the program, and what is on the screen then is the monitor's. A mark on the screen was the other way. It would be in every picture of every program
and says nothing to somebody who does not know it. A deployed board has no prompt to imitate and does not listen for it.

What no library writes ends the program with a sentence: memory that is not its own, a request there is none of, a record of the
wrong size, a count beyond the service's. Everything else is answered with the service's number.

**Not at level 0**: sprites and their camera, particles, a target drawn as a sprite or through the CRT, fonts from the program's own bytes, the caret's
places. `QUERY` does not offer them, but for the first use of a target. The kit's fonts are the monitor's, made into letters on the drawing core;
the program names a face and a size and never sees a file of them.

One place was found that trusted its caller: a program that ended between the first request for a glass and the frame's `Begin` left a recording
open that closing the screen did not give up with a target bound. `avsClose` does it now.

**What it costs** is printed when the program ends: "Its drawing: N frames in M requests. Judging them took core 0 K microseconds a frame."
It goes where the line about the program's return goes, and `last run` has it afterwards. It is no message, so `messages` does not.

### Ends

A fault, a service given memory that is not the program's, a service number there is none of, `stop now`: the program is ended
behind its entry, as if it had returned, and everything a return does is done. The next line at the prompt says what it was. An empty pointer or a negative length is no end; it answers `SVC_EARG`.
A processor error of a device (SError) while it runs is counted and is not the program's; 16 of them, each within a tenth of
a second of the one before, end it. An FIQ, which this monitor does not use, ends it by its own name.

**An SError from before.** The monitor runs with them masked, so one a driver of its own causes waits unseen, and before 2026-12-27 it struck
at the first instruction of the first level-0 program and was counted there. Now the monitor looks (`ISR_EL1.A`) after every step of the start, every
service of the prompt, every command, every step of `RunAt` on both sides of a program, and every step of a reset of the graphics chip. One that
waits is taken there and counted at that place, with the place of the look before it; `level errors` prints the table.
While the prompt's services poll their drivers SErrors are open on core 0 and are taken where they are made. Commands, the start, the way into a program and
back and the other cores keep them masked, with looks; `memmap.pi4`, THE WINDOW, has the reason for each. The first one found was the stop of
an Ethernet controller nobody had started, at every program's start and end.

A hundred times a second the monitor's timer interrupts level 0, which cannot mask it. `stop now` ends the program there, whatever it does, and
what the console wants of core 0 (a picture, a step of a file) is done there too. Without the console's core there is nobody to say it; the deadman is
the hardware's as ever.

### Where it could look protected and not be

| Claim | Shown by |
|---|---|
| does not read the monitor's memory | `b_read`, and the walk before the entry |
| does not write it | `c_write`, and the walk |
| does not write its own code | `c2_code`, and the walk |
| does not run its data | `g2_data` alone |
| does not reach a device | `d_device`, and the walk |
| has no privileged instruction | `e_privileged`, `e2_mask` |
| cannot have a service do it | `f_pointer`; the rows are checked against the table by the tool, **but whether each row says the right thing about its service was read by a person** |
| does not run the monitor's code | `g_jump` |
| can be stopped | `h_loop` with `stop now`; while it prints without a pause, `p_flood`; inside a long service, `w_long` |
| does not get the monitor's files, by any name | `m_names` |
| does not leave its folder | `n_root` |
| does not read what another program left | `q_heap`, run twice |
| is not entered above its level later | `o_again` with `run`, and with `boot mem` |
| cannot speak as the monitor | `v_forge` |
| cannot have the drawing core read or write what is not its own | `a_outside`, `f_text`, `g_answer`, `h_picture`, `j_input` |
| cannot drive a count or a size out of bounds there | `b_count`, `c_minus`, `d_number`, `e_size`, `l_ids` |
| does not reach the drawing core's ring | `i_ring` |
| cannot name a page the monitor has elsewhere, or not at all | `n_page` |
| cannot hold the graphics chip | `o_fill`; at level 2 `t_long2` and `u_hang2`, each followed by the gallery |
| cannot use up what later programs need | `p_flush` |
| cannot send a corner that is no number | `q_none` |
| cannot keep the board's keyboard | Ctrl+Alt+Del while the gallery runs |
| leaves the graphics whole for the next program | `k_glass`, `m_fuzz`, each followed by the gallery |
| what it could execute | only by the tables and `g2_data`: the processor's walk can be asked about reading and writing, not about that |

**The scope, in plain words.** The container alone chooses its level. The ring protects the board from a program that runs at level 0,
not from a container without the mark, which runs at level 2 and is the board's master. `deploy.level0 on` makes a deployed board refuse
every program without the mark. It is off by default: programs built without the mark would not start.

**A program that feeds its deadman and does nothing else** is ended by `stop now` alone, and so by nobody where no console is beside
it (`console while-running off`, a deployed board). That is meant: the deadman asks whether the program lives, not whether it works.

Not covered: what the processor does ahead of itself and leaves in its caches; the time a service takes; DMA, which obeys
the drivers and no table of the processor's.
