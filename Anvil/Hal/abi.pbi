; ======================================================================
;  abi.pbi - THE PAYLOAD SERVICE ABI. The service table Anvil hands a payload.
;
;  ELD/Phase A - Anvil payload ABI - implementation brief.md is the
;  specification this file is built against, as amended on 2026-09-04
;  (ELD/Ruling 2026-09-04 - Hardy does not hook to the engine port.md). Read the brief before changing anything here; the constants
;  below are a CONTRACT and not an implementation detail.
;
; ----------------------------------------------------------------------
;  THE PROBLEM THIS SOLVES, IN ONE PARAGRAPH
; ----------------------------------------------------------------------
;  PmfEnter() used to call RunAt(entry) and pass NOTHING. A payload
;  entered that way can compute and can scribble on memory, and that is
;  all - right for a diagnostic blob, useless for an application. Anvil
;  already owns a console, a filesystem, a radio, an IP stack, TLS, USB,
;  GPIO and I2C, all proven on silicon. The payload needs to reach them
;  WITHOUT LEARNING THE NAME OF A SINGLE CHIP. Shared source compiles for
;  each CPU; compatible machine code can run on another admitted board of
;  that same architecture.
;
;  The answer is one pointer, handed over in the CPU backend's entry argument, behind a
;  versioned header, whose slots are procedure addresses into Anvil.
;
; ----------------------------------------------------------------------
;  THIS FILE NAMES NO CHIP AND TOUCHES NO REGISTER
; ----------------------------------------------------------------------
;  Every slot is either core Anvil or a call into the Hw* seam that
;  Anvil/Hal/hal.pbi defines and the board supplies. That is the same
;  discipline every command family in Anvil/Core/ already follows, and it
;  is why this file lives beside hal.pi4 rather than under a board.
;
;  WHERE A GROUP IS GATED BY CompilerIf, IT IS GATED ON THE BOARD'S OWN
;  #CAP_ DECLARATION and never on a board name. There is no "which board
;  is this" question anywhere in this file. A board that declares 0 for a
;  group simply does not get those procedures compiled, and its slots keep
;  pointing at SvcUnimplemented - which answers #SVC_ENOSYS, the honest
;  code for "this Anvil does not implement that slot".
;
;  THE DIFFERENCE BETWEEN #SVC_ENOSYS AND #SVC_ENOCAP IS LOAD-BEARING and
;  the two are not interchangeable:
;
;    #SVC_ENOSYS  this Anvil has no code for that slot at all. A newer
;                 payload asking an older monitor for a service that had
;                 not been invented gets this, and so does a payload on a
;                 board whose group was compiled out.
;    #SVC_ENOCAP  the code is here and the BOARD does not offer the
;                 hardware. The slot ran, asked RequireCap's question, and
;                 the answer was no.
;
;  A payload can act on the difference: the first means "upgrade the
;  monitor", the second means "this board cannot do it and never will".
;
; ----------------------------------------------------------------------
;  WHAT A PAYLOAD MAY ASSUME AT ITS FIRST INSTRUCTION - THE ENTRY CONTRACT
; ----------------------------------------------------------------------
;  Everything in this list is guaranteed. NOTHING ELSE IS. An Anvil worker
;  must not change any of it without raising #SVC_ABI_MAJOR.
;
;    argument  the address of this service table for a payload that declared
;              #PMF_FLAG_WANTS_SERVICES, otherwise zero. The CPU backend
;              maps this value to its own entry register/calling convention.
;    stack     the architecture's validated stack contract, including its
;              alignment, initial extent and startup switch convention.
;    context   the monitor's required privileged context. AArch64 requires
;              EL3; a Zentaji backend requires supervisor mode, not ARM EL3.
;              A future lower-privilege payload gate is a separate ABI design,
;              not permission to downshift the current monitor or payload.
;    MMU and   whatever state the selected backend reports. SvcMmuState()
;    caches    answers; payload code must ask rather than assume.
;    IRQs      masked as required by the CPU's entry/return boundary, with
;              the monitor's fault handling installed. Register names and
;              recovery mechanisms belong to the architecture backend.
;    image     placed at load, digest-verified there and BSS zeroed by the
;              shared container engine before entry.
;    cores     only the owning core executes the entry. Other cores remain
;              under the board's owner until admitted by a parallel service.
;    deadman   armed if the operator armed it. The payload must call SvcPet()
;              in its own loop; the monitor does not pet it on its behalf.
;
;  CALLING CONVENTION for every slot: the convention of the admitted payload's
;  CPU backend. Function pointers are executable only on that architecture;
;  the service vocabulary does not make machine code portable across ISAs.
;  The existing AArch64 register, stack and interrupt contract is preserved
;  in docs/ABI_AARCH64.md. This refactor changes no slot, layout or signature
;  Zentaji native integer calls are documented in docs/ABI_ZENTAJI.md.
;
;  GETTING OUT, three ways, all explicit:
;    SvcReturn()  back to the prompt. Does not return. REQUIRES
;                 #PMF_FLAG_RETURNS; without it the call is a no-op that
;                 returns #SVC_EFLAG, so a mis-built payload finds out at
;                 the call rather than by vanishing.
;    SvcReboot()  reset the board. Does not return.
;    a hang       the deadman fires, boot.fails is already on the medium,
;                 three failures and the prompt comes back naming the
;                 guard. THIS IS THE PATH THAT MAKES A BRICKED TRUCK
;                 IMPOSSIBLE AND IT MUST NOT BE WEAKENED.
;
; ----------------------------------------------------------------------
;  THE RE-ENTRANCY CONSTRAINT, and it is the thing most likely to sink a
;  payload written against this ABI by somebody who has not read it.
; ----------------------------------------------------------------------
;  CORRECTED 2026-09-15. THIS USED TO SAY THE CONSTRAINT WAS A COMPILER
;  FACT. It no longer is, on this backend, and the three consequences
;  below are unchanged - so the REASON had to be rewritten before someone
;  read the old reason, checked it, found it false, and concluded the
;  rules it justified were false too.
;
;  What it said: "EVERY PROCEDURE PARAMETER IN THIS LANGUAGE IS A STATIC
;  GLOBAL (IRCore_A64.pbi:2315-2349). Locals are static .bss slots. NO
;  PROCEDURE IN THIS LANGUAGE IS RE-ENTRANT, and that is not a Pi 4 fact -
;  it is a compiler fact."
;
;  That was true when it was written and it is not true now. On the 64-bit
;  Arm backend a procedure's parameters AND its locals live in that
;  invocation's own frame, addressed from x29 - RaspberryPi4/A64FramePlan.pbi
;  plans one slot per automatic symbol and carries an IsParameter flag for
;  each, and IRCore_A64.pbi refuses any lowering that is not a negative
;  displacement from the frame base. SP is per-core. So the same generated
;  procedure CAN be entered again while it is running, and CAN run on four
;  cores at once, which is exactly what ABI 1.3's parallel group offers a
;  payload for its own code.
;
;  THE REAL REASON IS ANVIL'S OWN STATE, AND IT DID NOT CHANGE. This
;  monitor's drivers and services keep their state in Globals with one
;  writer and no lock: the console's cursor, the network's buffers, the
;  filesystem's handles, gSvcDetail, gSvcClip. Those are shared no matter
;  how a procedure's parameters are passed. So every rule below stands,
;  for a reason that is about THIS PROGRAM rather than about the language
;  it is written in.
;
;  (The older reason still holds on the 8-bit backends, which is why
;  RaspberryPi4/Lib/sched.pi4 is cooperative rather than pre-emptive.)
;
;  Three consequences, all of them constraints on this ABI:
;
;    * THE ABI IS CALL-AND-RETURN ONLY. ANVIL NEVER CALLS BACK INTO THE
;      PAYLOAD. No callbacks, no handlers, no "register a function and I
;      will call it". Where a future service seems to want one it wants a
;      QUEUE instead - which is exactly why SvcTouchPoll and SvcVehPoll
;      are polls and not callbacks.
;    * A SLOT MUST NOT BE CALLED FROM AN INTERRUPT HANDLER. The handler
;      would re-enter Anvil's own code on top of a call the main line is
;      already inside, and Anvil's globals have one writer.
;      Interrupts are masked at entry and the payload has no reason to
;      unmask them.
;    * A SLOT IS CORE 0 ONLY, AT EVERY VERSION OF THIS ABI. A payload may
;      use the other three cores for PURE COMPUTATION - and from 1.3 it
;      may run its OWN generated procedures there, not only naked
;      assembly - but no slot may be called from any core but the one
;      that was entered. The thing that changed at 1.3 is what the
;      payload may put on a secondary, never who may call into Anvil.
;    * THE MONITOR ITSELF MAY BE AT WORK ON ANOTHER CORE MEANWHILE, where a
;      board keeps its console alive beside a program (the Raspberry Pi 4,
;      RaspberryPi4/Board/console_core.pi4). Then the network, the clock, the
;      settings and the random numbers belong to that core, and the slots that
;      reach them hand the request over and wait for its answer (SvcAway
;      below). A payload calls them exactly as before, from the core it was
;      entered on.
;
;  The witness for this constraint is a FAILING-BY-DESIGN payload, kept so
;  that nobody later concludes the constraint was theoretical. It lives in
;  the Hardy repo under device/, with the negative controls.
;
; ----------------------------------------------------------------------
;  THE VERSIONING RULE - THE WHOLE CONTRACT
; ----------------------------------------------------------------------
;    * A SLOT'S MEANING IS FIXED FOR THE LIFE OF #SVC_ABI_MAJOR. Slots are
;      never reordered and never removed.
;    * NEW SERVICES ARE APPENDED INSIDE THEIR GROUP'S RESERVED BLOCK and
;      #SVC_ABI_MINOR rises. An old payload reads entry_count, sees fewer
;      slots than the newest Anvil has, and works - it simply does not
;      know about the new ones.
;    * #SVC_ABI_MAJOR RISES ONLY WHEN AN EXISTING SLOT CHANGES MEANING,
;      and that should approximately never happen.
;    * GROUPS HAVE RESERVED ROOM precisely so that appending a service
;      never pushes another group's slots along. A GROUP THAT FILLS ITS
;      BLOCK GETS A NEW BLOCK AT THE END, NOT A RENUMBERING.
; ======================================================================

; ----------------------------------------------------------------------
;  THE HEADER'S FOUR WORDS AND THE TABLE'S SHAPE
;
;    +0   u32  magic        'ANVS'
;    +4   u32  abi_major
;    +8   u32  abi_minor
;    +12  u32  entry_count
;    +16  ptr  slot 0
;    +24  ptr  slot 1
;         ...  entry_count pointers, 8 bytes each
;
;  Total at 1.0: 16 + 184*8 = 1488 bytes.
; ----------------------------------------------------------------------
XIncludeFile "Anvil/Hal/neon_service_api.pbi"
XIncludeFile "Anvil/Hal/graphics_service.pbi"
XIncludeFile "Anvil/Hal/input_service.pbi"
XIncludeFile "Anvil/Hal/text_service.pbi"
XIncludeFile "Anvil/Hal/random_service.pbi"

#SVC_MAGIC       = $53564E41   ; 'ANVS' little-endian: bytes 41 4E 56 53
; #SVC_ABI_MAJOR / #SVC_ABI_MINOR live in Anvil/Hal/abi_version.pbi, included
; ahead of this file, so a probe with no service table reads the same number.
; #SVC_SLOT_COUNT (184 at 1.0) lives in abi_version.pi4 with the version.
#SVC_HDR_WORDS   = 2           ; header words, in 64-bit units (16 bytes)

; ----------------------------------------------------------------------
;  THE VERSION GATE - WHAT THE PAYLOAD CHECKS ON ENTRY, AND WHY IT IS
;  TWO DIFFERENT REFUSALS RATHER THAN ONE.
;
;  Ruling, 2026-09-04: the table carries major.minor, the payload records
;  what it was built against, and ON ENTRY it compares and refuses in a
;  full sentence with the code when this table is OLDER than it needs.
;  The code is #SVC_EABI.
;
;  MINOR OLDER, SAME MAJOR - "this Anvil is 1.0 and I need 1.4".
;  A minor bump only ever APPENDS slots inside a group's reserved block,
;  so every slot this older table DOES have still means what the payload
;  was told it means. The payload may therefore call slots, and it
;  refuses the way a payload should refuse: it draws the sentence itself,
;  through the console group, naming both versions. It does not proceed,
;  because the services it was written against are genuinely not there.
;
;  MAJOR DIFFERENT - "this Anvil is 1.x and I was built for 2.x".
;  THE PAYLOAD MUST NOT CALL A SINGLE SLOT, and this is the part that is
;  easy to get wrong. A major bump is defined as an existing slot
;  CHANGING MEANING, so a payload built for major 2 holds major 2's slot
;  numbers; calling slot 30 on a major 1 table reaches whatever major 1
;  put at 30, with the arguments major 2 specified. That is not a refusal,
;  it is a wrong call that returns - the worst failure this table can
;  have, and the one nothing downstream would catch.
;
;  SO THE ONLY THING GUARANTEED ACROSS A MAJOR IS THESE SIXTEEN HEADER
;  BYTES. Magic at +0, major at +4, minor at +8, entry_count at +12,
;  forever, in every major there will ever be. A payload that finds a
;  major it does not know reads those four words, writes its verdict
;  where the operator can read it, and returns without touching the
;  table - which on this monitor means Anvil's own "returned, x0 = N"
;  line and the payload's result block, printed by `md`. Anvil owns the
;  console again the moment the payload returns, and that is the right
;  place for a sentence the payload cannot safely draw.
;
;  A NEWER TABLE IS NOT AN ERROR. Same major, minor equal or higher: the
;  payload proceeds. It simply does not know about the slots that were
;  appended after it was built, which is the whole point of appending.
; ----------------------------------------------------------------------

; ----------------------------------------------------------------------
;  THE ERROR CONVENTION - full sentences, with the code, rendered by the
;  PAYLOAD.
;
;  House rule, 2026-09-03: every error a shipped program, library or tool
;  prints is a complete sentence that keeps the numeric code, says what it
;  means, and names the first thing to check
;  (Memories/errors-are-full-sentences-with-the-code.md).
;
;  BUT ANVIL MUST NOT PRINT HERE, and this is the one place the ABI
;  diverges from the monitor's own habits. RequireCap() prints with
;  UartWriteStr because the monitor owns the console. THE PAYLOAD OWNS THE
;  CONSOLE. If Anvil printed, the sentence would land on a framebuffer the
;  payload is half way through composing, or on a UART nobody is watching
;  in a truck.
;
;  So the seam is: ANVIL OWNS THE WORDING, THE PAYLOAD OWNS THE PIXELS.
;  SvcErrText(code) hands back the whole sentence; SvcErrDetail() hands
;  back a lowercase fragment naming what actually happened on THIS board;
;  the payload composes
;
;      <what it was doing> failed at <code> (<name>): <SvcErrText>.
;      <SvcErrDetail>. Check <first thing>, <second thing>.
;
;  which is the house shape exactly, with Anvil supplying the middle -
;  because only the payload knows the driver was trying to certify a log.
;
; ----------------------------------------------------------------------
;  THE NUMBERS: -100..-199, AND WHY THEY MOVED THERE. DECIDED 2026-09-04.
; ----------------------------------------------------------------------
;  The brief originally put these at -1..-9 and resolved the overlap with
;  #HW_I2C_NACK = -2 and its siblings BY DISCIPLINE: "a slot returns
;  either #SVC_* or its group's #HW_*, never both". It offered a worker
;  the option of moving to -100..-199 instead, before anything was
;  written. THAT OPTION IS TAKEN, and this is why.
;
;  THE DISCIPLINE COULD NOT ACTUALLY BE KEPT. The I2C, GPIO and USB groups
;  in this table are STRAIGHT RE-EXPORTS of HwI2c*, HwGpio* and HwUsb* -
;  so slot 116 returns #HW_I2C_* on a board that has the bus, AND MUST
;  RETURN #SVC_ENOCAP ON A BOARD THAT DOES NOT. One register, both
;  vocabularies, unavoidably. At -2 those are the same number, and a
;  payload on a board with no I2C at all would render "no device answered
;  at that address" - a sentence that sends the operator to check wiring
;  that is not there.
;
;  That is the exact defect shape this tree has already paid for twice:
;  the RP2350's IC_RAW_INTR_STAT read, which could not tell "no device"
;  from "not connected" and said the confident thing, and #HW_I2C_TIMEOUT's
;  old "(bus wedged)", which named a cause the code could not know and was
;  wrong every time on a bare Pi 4 (forum 584).
;
;  THE RULE THAT KEEPS IT TRUE, and tools/a64/a64_abi_check.py asserts it
;  by parsing both files:
;
;      NO #HW_* ERROR CODE ANYWHERE IN hal.pi4 MAY EVER BE MORE NEGATIVE
;      THAN -99, AND NO #SVC_* CODE LESS NEGATIVE THAN -100.
;
;  The day somebody adds #HW_SPI_BUSOFF = -101 the gate goes red, instead
;  of the sentence going quietly wrong.
;
;  THE ONE EXEMPTION, AND IT IS BY NAME. A few #HW_* constants are not
;  error codes: they are impossible VALUES, put far outside the
;  measurable range precisely so that no real reading can be confused
;  with them. #HW_TEMP_NONE is -273151 millidegrees - below absolute
;  zero - and it is what the part answers when it will not say how warm
;  it is. The floor is a rule about error vocabularies and does not
;  reach those, so the gate carries them in HW_VALUE_SENTINELS, listed
;  one by one. What it does NOT exempt them from is the RANGE: a
;  sentinel sitting in -199..-100 would mean two things exactly the way
;  an error code would, so that test binds every #HW_* constant without
;  exception. Adding a sentinel means naming it in the gate, which is
;  the deliberate act a pattern match would have hidden.
; ----------------------------------------------------------------------
#SVC_OK        =    0
XIncludeFile "Anvil/Hal/service_errors.pbi"
#HW_ERR_FLOOR  =  -99    ; no #HW_* ERROR code may be below this; the
                         ; named value sentinels above are exempt from
                         ; the floor and not from the range

; ----------------------------------------------------------------------
;  RUNTIME CAPABILITY IDS, AND THIS IS THE PART THAT IS EASY TO GET WRONG.
;
;  #CAP_GPIO and its siblings are COMPILE-TIME CONSTANTS IN THE BOARD'S
;  OWN board.pi4. The payload is a separately compiled image and CANNOT
;  SEE THEM. So the ABI defines its own stable enumeration here, and
;  SvcCapGet maps it onto whatever the board declared.
;
;  THESE NUMBERS ARE PART OF THE ABI and are as frozen as the slot
;  indices. SvcCapGet of an id this Anvil does not know returns 0, NOT an
;  error - "this board does not offer it" is the honest answer for a
;  capability that had not been invented when this Anvil was built, and it
;  is what lets a newer payload run on an older monitor.
;
;  THE IDS THEMSELVES MOVED TO Anvil/Hal/seams.pbi ON 2026-09-10 and
;  their values did not change. They were declared here because this
;  table was their only consumer. A driver module gives them two more:
;  the seam registry, which a board composition includes near the top -
;  long before this table exists - so that a driver can ask whether a
;  module has replaced it; and the MODULE, which is separately compiled
;  and must not include this file at all. `seams.pbi` is the published
;  contract a module is built against, and it carries the ids, the
;  function-index vocabulary per seam, and the two slot numbers below.
;
;  Include it before this file. It is constants only and defines nothing
;  else, so including it costs nothing where the table is absent - the
;  same property abi_version.pbi was split out for.
; ----------------------------------------------------------------------
;   see Anvil/Hal/seams.pbi for #SVCCAP_STORAGE .. #SVCCAP_THERMAL
;   and for #SVCCAP_MAX

; Informational board identity. SvcBoardId's answer. A PAYLOAD THAT
; BRANCHES ON IT HAS BROKEN THE WHOLE POINT and the gate looks for exactly
; that; it exists so a diagnostic can print what it is talking to.
#SVC_BOARD_UNKNOWN = 0
#SVC_BOARD_PI4     = 1
#SVC_BOARD_UNOQ    = 2
#SVC_BOARD_PI3     = 3
#SVC_BOARD_PI5     = 4
#SVC_BOARD_ZENTAJI = 5

; ----------------------------------------------------------------------
;  THE SLOT MAP. Fixed group bases with spare room.
;
;  Every unused slot in a reserved block points at SvcUnimplemented, which
;  returns #SVC_ENOSYS. entry_count is 184.
;
;    base  group                 reserved  used at 1.0
;      0   Core and lifecycle        16        14
;     16   Clock                      8         5
;     24   Console                   16        12   (14 at 1.2 - slot 12
;                                                   SvcTextHeight and slot
;                                                   13 SvcScreenCapture)
;     40   Touch                      8         4
;     48   File and storage          16        12
;     64   Settings                   8         4
;     72   Net                       24        15   (at 1.6 - 72..83 and 85..87;
;                                                   84, the HTTP convenience,
;                                                   stays unimplemented)
;     96   USB                       12         6
;    108   GPIO                       8         6
;    116   I2C                       12         8
;    128   SPI                        8         5
;    136   UART                       8         6
;    144   Vehicle link              12        11
;    156   GNSS                      12         7
;    168   Crypto and entropy        16         8
;    184   Parallel execution         8         3   (new at 1.3; 4 at 1.18:
;                                                   slot 187 SvcCaches; 5 at
;                                                   1.19: 188 SvcStopAsked;
;                                                   1.20: 189 SvcPrint)
;    192   (next group starts here)
;
;  THE VEHICLE-LINK GROUP KEPT CAN'S BASE AND CAN'S BLOCK SIZE. The
;  2026-09-04 ruling swaps what the group IS; it does not renumber the
;  table. Base 144, twelve reserved, entry_count still 184 - so GNSS is
;  still at 156 and crypto still at 168. The block is now 11 of 12 used;
;  the twelfth service takes 155 and the THIRTEENTH OPENS A NEW BLOCK AT
;  184. It does not push GNSS along.
; ----------------------------------------------------------------------
#SVC_BASE_CORE    = 0
#SVC_BASE_CLOCK   = 16
#SVC_BASE_CONSOLE = 24
#SVC_BASE_TOUCH   = 40
#SVC_BASE_FILE    = 48
#SVC_BASE_SETTING = 64
#SVC_BASE_NET     = 72
#SVC_BASE_USB     = 96
#SVC_BASE_GPIO    = 108
#SVC_BASE_I2C     = 116
#SVC_BASE_SPI     = 128
#SVC_BASE_UART    = 136
#SVC_BASE_VEH     = 144
#SVC_BASE_GNSS    = 156
#SVC_BASE_CRYPTO  = 168

; NEW AT 1.3, AND THE FIRST GROUP ADDED SINCE THE TABLE WAS DRAWN. The
; core group was the obvious home for "run this on four cores" and it is
; FULL - 16 of 16 since 1.1 filled its last two with the module seam
; pair - so the versioning rule above applies literally: a group that
; fills its block gets a new block at the end. entry_count rises 184 to
; 192 and not one existing index moves.
#SVC_BASE_PAR     = 184

; NEW AT 1.4. Several files open at once - see GROUP 16 below. Eight
; reserved, four used; entry_count rises 192 to 200.
#SVC_BASE_FILEH   = 192
#SVC_BASE_UDP     = 200
#SVC_BASE_TEXT    = 208

; ======================================================================
;  THE TABLE ITSELF.
;
;  A Global array of 64-BIT ELEMENTS AND NOT OF BYTES, and that is
;  correctness rather than taste: every store into it is eight bytes wide,
;  and a wide store to an unaligned address on this part is an alignment
;  abort with no console message at all (DumpMem in Anvil/Core/memcmd.pbi
;  gives the reasoning at length; pmfboot.pi4 repeats it). An element
;  array is naturally aligned by declaration; a byte array poked eight at
;  a time is a bug waiting for a link-order change.
;
;  The two header words carry four 32-bit fields, packed exactly as the
;  brief's table lays them out in memory:
;
;      word 0 = magic       | (abi_major   << 32)
;      word 1 = abi_minor   | (entry_count << 32)
;
;  IT IS IN ANVIL'S OWN BSS, and that is load-bearing: HitsMonitor()
;  therefore already protects it from every operator command that takes an
;  address, so `write`, `fill` and `copy` cannot scribble on the table a
;  running payload is calling through.
; ======================================================================
Global Dim gSvcTab.i[#SVC_HDR_WORDS + #SVC_SLOT_COUNT]
Global gSvcBuilt.i             ; 1 once BuildServiceTable has filled it

; The lowercase fragment SvcErrDetail() hands back, set by whichever slot
; last failed with something board-specific to add. 0 when there is
; nothing. VALID ONLY IMMEDIATELY AFTER THE FAILING CALL, and the comment
; on SvcErrDetail says so to the payload as well.
;
; ONE FOR EACH CORE where the monitor is at work on two (#ANVIL_CORES): the
; network's owner fails and explains itself while the payload's core does the
; same, and neither may read the other's sentence. A request that was handed
; over brings the owner's sentence back with its answer.
CompilerIf Defined(ANVIL_CORES, #PB_Constant)
Global Dim gSvcDetails.i[#ANVIL_CORES]
Macro gSvcDetail
gSvcDetails[AnvilCore()]
EndMacro
CompilerElse
Global gSvcDetail.i
CompilerEndIf

; ----------------------------------------------------------------------
;  A SLOT WHOSE OWNER IS ANOTHER CORE.
;
;  Some of the monitor belongs to one core while a program runs on another: its
;  state has one writer, and that is not the program's core. gSvcOwner is not 0
;  then, and a slot that needs such a part asks SvcAway and hands itself over
;  with SvcAsk: the slot's number and its arguments go to the owner, which runs
;  the same procedure and gives back what it answered. On the owner SvcAway is
;  0, so there the procedure goes on and does the work.
;
;  A board with one core at work binds nothing, and this is one compare.
; ----------------------------------------------------------------------
Global gSvcOwner.i
Procedure.i SvcOwnNever()
  ProcedureReturn 1
EndProcedure
Procedure.i SvcAskNobody(slot.i, a.i, b.i, c.i, d.i)
  ProcedureReturn #SVC_ENOSYS
EndProcedure
Procedure.i SvcHomeAlready(*why)
  ProcedureReturn 1
EndProcedure
Global *gSvcOwnHook = @SvcOwnNever               ; is this core the owner?
Global *gSvcAskHook = @SvcAskNobody
Global *gSvcHomeHook = @SvcHomeAlready
Procedure SvcOwnerBind(*own, *ask, *home)
  *gSvcOwnHook = *own
  *gSvcAskHook = *ask
  *gSvcHomeHook = *home
EndProcedure
Procedure.i SvcAway()
  If gSvcOwner = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn Bool(gSvcOwnHook() = 0)
EndProcedure
Procedure.i SvcAsk(slot.i, a.i, b.i, c.i, d.i)
  ProcedureReturn gSvcAskHook(slot, a, b, c, d)
EndProcedure
; For a part that cannot be split between two cores yet: bring what the other core
; owns back to this one, for as long as this program runs. 1 when it is home.
Procedure.i SvcHome(*why)
  If SvcAway() = 0 : ProcedureReturn 1 : EndIf
  ProcedureReturn gSvcHomeHook(*why)
EndProcedure

; 1 when the container being entered declared #PMF_FLAG_RETURNS. Set by
; PmfEnter() in Anvil/Core/pmfboot.pbi immediately before the jump; see
; SvcReturn for why it is a global rather than a direct read of the flags
; word.
Global gSvcMayReturn.i

; The measured cost of the last SvcFrameEnd, in microseconds.
Global gSvcFrameUs.i
Global gSvcFrameT0.i
Global gSvcFrameOpen.i

; The scissor rectangle SvcClip installs. w = 0 means "no clip", which is
; why the initial BSS zero is the right starting state and needs no
; explicit reset.
Global gSvcClipX.i
Global gSvcClipY.i
Global gSvcClipW.i
Global gSvcClipH.i

; ======================================================================
;  SvcUnimplemented() - what every reserved slot points at.
;
;  IT RETURNS A CODE RATHER THAN FAULTING, and that is the whole reason
;  the reserved slots are filled at all instead of left as zeroes. A
;  payload built against a newer ABI that calls slot 41 on this monitor
;  gets #SVC_ENOSYS and can say so; the same payload against a table of
;  null pointers takes a branch to address 0 and the board stops with
;  nothing on the wire. The gate asserts that NO SLOT IS NULL for exactly
;  this reason.
; ======================================================================
Procedure.i SvcUnimplemented()
  gSvcDetail = 0
  ProcedureReturn #SVC_ENOSYS
EndProcedure

; ======================================================================
;  GROUP 0 - CORE AND LIFECYCLE, base 0
; ======================================================================

; Slot 0/1. REDUNDANT WITH THE HEADER ON PURPOSE: a payload that got the
; table pointer wrong reads plausible garbage out of the header and finds
; out here instead, because a call through a wrong pointer faults and a
; read through one does not.
Procedure.i SvcAbiMajor()
  ProcedureReturn #SVC_ABI_MAJOR
EndProcedure

Procedure.i SvcAbiMinor()
  ProcedureReturn #SVC_ABI_MINOR
EndProcedure

; Slot 2. INFORMATIONAL ONLY. A payload that branches on this has re-forked
; the thing the whole capability model prevents; ask SvcCapGet instead.
Procedure.i SvcBoardId()
  ProcedureReturn #SVC_BOARD_ID
EndProcedure

; Slot 3. A printable name, as a POINTER - never Print() it, for the
; reason hal.pi4's footer gives: Print picks its formatter from the
; argument TYPE and an untyped pointer is not a .s, so Print(p) prints the
; ADDRESS in decimal.
Procedure.i SvcBoardName()
  ProcedureReturn HwBoardName()
EndProcedure

; Slot 4. The runtime capability question. 1 or 0 for a #SVCCAP_* id.
;
; AN UNKNOWN ID ANSWERS 0 AND NOT AN ERROR. "This board does not offer it"
; is the honest answer for a capability that had not been invented when
; this Anvil was built, and it is what lets a newer payload run on an
; older monitor without a version check at every call site.
Procedure.i SvcCapGet(cap.i)
  If cap = #SVCCAP_STORAGE  : ProcedureReturn #CAP_STORAGE  : EndIf
  If cap = #SVCCAP_NET      : ProcedureReturn #CAP_NET      : EndIf
  If cap = #SVCCAP_GPIO     : ProcedureReturn #CAP_GPIO     : EndIf
  If cap = #SVCCAP_I2C      : ProcedureReturn #CAP_I2C      : EndIf
  If cap = #SVCCAP_MMC      : ProcedureReturn #CAP_MMC      : EndIf
  If cap = #SVCCAP_USB      : ProcedureReturn #CAP_USB      : EndIf
  If cap = #SVCCAP_BOOT_EL1 : ProcedureReturn #CAP_BOOT_EL1 : EndIf
  If cap = #SVCCAP_TOUCH    : ProcedureReturn #CAP_TOUCH    : EndIf
  If cap = #SVCCAP_GNSS     : ProcedureReturn #CAP_GNSS     : EndIf
  If cap = #SVCCAP_VEHLINK  : ProcedureReturn #CAP_VEHLINK  : EndIf
  If cap = #SVCCAP_SPI      : ProcedureReturn #CAP_SPI      : EndIf
  If cap = #SVCCAP_UART     : ProcedureReturn #CAP_UART     : EndIf
  If cap = #SVCCAP_RTC      : ProcedureReturn #CAP_RTC      : EndIf
  If cap = #SVCCAP_CONSOLE  : ProcedureReturn #CAP_CONSOLE  : EndIf
  ; ------------------------------------------------------------------
  ;  THE IDS A MODULE CAN REACH - NEW AT 1.1, AND ANSWERED DIFFERENTLY.
  ;
  ;  Every id above is a COMPILE-TIME #CAP_* from the board's own
  ;  board.pi4: "this board was built with that code in it". These two
  ;  cannot be, because whether the seam is reachable is decided at RUN
  ;  time by whether a module filled it, and a constant cannot answer a
  ;  question whose answer changes while the board is running.
  ;
  ;  SO THE ANSWER IS CORE-OR-MODULE, from two sources and one answer.
  ;  HwSeamCore() is "the core reaches this with no module at all",
  ;  which is #CAP_*'s meaning narrowed to exactly what it can still
  ;  honestly claim; ModSeamHas() is "something has filled it". Either
  ;  one is a yes, and a caller that needs to know WHICH asks the seam.
  ;
  ;  A NEW ID DOES NOT CHANGE AN OLD ANSWER, which is what makes adding
  ;  them an abi_minor bump rather than a major one: a payload built at
  ;  1.0 never asks these, and one built at 1.1 asking an older monitor
  ;  gets 0 - the honest "this board does not offer it".
  ; ------------------------------------------------------------------
  If cap = #SVCCAP_PWM Or cap = #SVCCAP_THERMAL
    If HwSeamCore(cap) <> 0 Or HwPayloadModuleHas(cap) <> 0
      ProcedureReturn 1
    EndIf
    ProcedureReturn 0
  EndIf
  ; NEW AT 1.3, AND ANSWERED THE OLD WAY. A module cannot fill this one:
  ; running a payload procedure on a secondary core needs the reserved
  ; stacks, the spin-table contract and the resident job owner, all three
  ; of which are in the monitor before any module is loaded. So it is a
  ; compile-time #CAP_* like the first fourteen, not a seam question.
  If cap = #SVCCAP_PARALLEL : ProcedureReturn #CAP_PARALLEL : EndIf
  ProcedureReturn 0
EndProcedure

; Slot 5. THE GATE, and the one place this ABI diverges from RequireCap().
;
; Same semantics - 1 when the capability is present - but it RETURNS THE
; SENTENCE INSTEAD OF PRINTING IT. RequireCap prints with UartWriteStr
; because the monitor owns the console; here the PAYLOAD owns the console,
; and a sentence printed by Anvil would land on a framebuffer the payload
; is mid-way through composing, or on a UART nobody is watching in a
; truck.
;
; So on a refusal this returns 0, sets the detail fragment to the caller's
; own *reason, and the payload renders SvcErrText(#SVC_ENOCAP) plus that
; fragment itself. The wording is RequireCap's wording minus the "type
; info / type help" tail, which means nothing on a touchscreen.
Procedure.i SvcRequireCap(cap.i, *name, *reason)
  If cap <> 0
    gSvcDetail = 0
    ProcedureReturn 1
  EndIf
  gSvcDetail = *reason
  ProcedureReturn 0
EndProcedure

;  ----------------------------------------------------------------
;   THE DOOR. Where a console lives on a core of its own it may want
;   something this core has: a copy of the screen, one step of a file
;   (gsrKnock, Anvil/Hal/graphics_service.pbi). It is served between two
;   calls of the program, never in the middle of one, so this stands first
;   in the slots a program without a screen calls anyway: the deadman, the
;   files, the input. A clock read stays a clock read and is no door.
;  ----------------------------------------------------------------
Procedure SvcDoor(*where)
  If gsrKnock <> 0
    gsrWhere = *where : gsrWhereOp = -1
    gsrDoor()
  EndIf
EndProcedure

; Slot 6. PET THE DEADMAN. The payload's own loop calls this; Anvil never
; pets it on the payload's behalf. See the entry contract above.
Procedure SvcPet()
  SvcDoor("SvcPet")
  HwPet()
EndProcedure

;  ----------------------------------------------------------------
;   THE TWO SETTINGS A PAYLOAD MAY NOT TOUCH, in one place.
;
;   A LITERAL CANNOT BE @'d IN THIS LANGUAGE - it wants a variable, field
;   or array element - so these are procedures returning the literal's
;   address, the same shape SettingsFileName() and PmfKeyFile() use.
;
;   THEY ARE RESTATED HERE RATHER THAN TAKEN FROM pmfboot.pi4, and that
;   is not duplication for its own sake: this file is included BEFORE
;   pmfboot.pi4 (it has to be - PmfEnter calls BuildServiceTable), so
;   PmfKeyFails() does not exist yet at this point in the build. The gate
;   asserts the two spellings match, which is the check that keeps a
;   restatement honest.
;  ----------------------------------------------------------------
Procedure.i SvcKeyFails()
  ProcedureReturn "boot.fails"
EndProcedure

Procedure.i SvcKeyMaxFails()
  ProcedureReturn "boot.maxfails"
EndProcedure

; Is a payload-supplied key one of the two guarded names?
;
; THE GUARD MUST BE EXACTLY AS LAX AS THE STORE IT GUARDS - same fold,
; same answer - AND IT GETS THAT BY ASKING THE STORE, not by holding an
; opinion of its own. SettingsKeySame() is the store's own definition of
; "these two spellings are the same key"; the whole question here is
; whether the write this payload is asking for would land on the setting
; the reboot-loop guard depends on, and only the store can say.
;
; IT USED TO COMPARE BYTE FOR BYTE, and a comment here asserted that the
; settings store was case-sensitive. It is not and never was: names are
; case-insensitive by design and the store folds every one to lower case
; before it is written or looked up (see THE KEY in settings.pbi). So the
; comparison recognised FEWER names than the store treats as one, which
; is the dangerous direction for a guard to be wrong in: `BOOT.FAILS` did
; not match, was accepted, and was then folded onto the very setting the
; guard exists to protect. The hole was one capital letter wide and it
; defeated the reboot-loop stop outright. There is no special case here
; for either name, because a special case would be a third opinion about
; key identity - the fix is that there is now exactly one.
Procedure.i SvcKeyIsGuarded(*key)
  If SettingsKeySame(*key, SvcKeyFails()) <> 0
    ProcedureReturn 1
  EndIf
  If SettingsKeySame(*key, SvcKeyMaxFails()) <> 0
    ProcedureReturn 1
  EndIf
  ; And the setting that closes the board (Anvil/Core/deployed.pbi): nobody closes it by a slip, and a
  ; program does not open it.
  If SettingsKeySame(*key, "deploy") <> 0 Or SettingsKeySame(*key, "deploy.deadman") <> 0
    ProcedureReturn 1
  EndIf
  ; What a program kept to its own memory gets, on a deployed board and of the files.
  If SettingsKeySame(*key, "deploy.level0") <> 0 Or SettingsKeySame(*key, "level0.folder") <> 0
    ProcedureReturn 1
  EndIf
  ProcedureReturn 0
EndProcedure

; THE SETTINGS TABLE AND THE BOOT MEDIUM MAY HAVE TWO OWNERS (SvcAway). Then the
; table's owner writes the entry and the text of the file, and the file itself is
; written here.
#SVC_ASK_FAILS_PUT  = -1               ; not slots: what these two ask the owner for
#SVC_ASK_SETTINGS_TEXT = -2
Global Dim svc_failsText.a[32]
Procedure.i svcFailsPut(n.i)
  If SvcAway() <> 0 : ProcedureReturn SvcAsk(#SVC_ASK_FAILS_PUT, n, 0, 0, 0) : EndIf
  PmfPutDec(n, @svc_failsText[0])
  ProcedureReturn SettingsSet(SvcKeyFails(), @svc_failsText[0])
EndProcedure
Procedure.i svcSettingsWrite()
  If SvcAway() <> 0 : ProcedureReturn SettingsSaveAsked(SvcAsk(#SVC_ASK_SETTINGS_TEXT, 0, 0, 0, 0)) : EndIf
  ProcedureReturn SettingsSave()
EndProcedure

; Slot 7. Clear boot.fails.
;
; THE PAYLOAD CALLS THIS ONCE, WHEN IT REACHES ITS OWN STEADY STATE - NOT
; AT ENTRY. boot.fails is incremented and written to the medium BEFORE the
; boot is attempted, which is the only ordering that catches a payload
; that hangs; clearing it at entry would mean the counter never survives
; anything and the loop guard protects nothing at all.
;
; IT IS THE ONLY SANCTIONED WAY TO CLEAR THE COUNTER. SvcSettingSet
; refuses the key outright - see slot 65.
XIncludeFile "Anvil/Core/deployed.pbi"
Procedure.i SvcBootOk()
  ; A deployed board counts for itself and leaves the settings file alone.
  If AnvilDeployed() <> 0
    gDeployedWell()
    gSvcDetail = 0
    ProcedureReturn #SVC_OK
  EndIf
  If svcFailsPut(0) = 0
    gSvcDetail = "the settings store would not accept the write"
    ProcedureReturn #SVC_EIO
  EndIf
  If svcSettingsWrite() = 0
    gSvcDetail = "the settings store could not be written to the medium"
    ProcedureReturn #SVC_EIO
  EndIf
  gSvcDetail = 0
  ProcedureReturn #SVC_OK
EndProcedure

; ======================================================================
;  GROUP 15 - PARALLEL EXECUTION, base 184. NEW AT ABI 1.3.
; ----------------------------------------------------------------------
;  THE PAYLOAD HANDS OVER ONE PROCEDURE AND N ARGUMENT BLOCKS. Anvil runs
;  that procedure on cores 0, 1, 2 and 3 - the primary takes a block too -
;  waits for all of them inside a bounded deadline, and returns. The
;  partitions are the payload's, and it makes them DISJOINT OUTPUT
;  RANGES, so no result is written by two cores and no result's
;  arithmetic order changes. A kernel that is bit-identical to its scalar
;  reference on one core stays bit-identical on four, by construction
;  rather than by measurement.
;
;  THIS IS THE ONE SLOT MOST LIKELY TO BE READ AS RELAXING THE CORE-0
;  RULE, AND IT DOES NOT. Cores 1..3 run PAYLOAD code. They may not call
;  a service slot, print, touch a device, pet the deadman, unmask
;  interrupts, or reach Anvil's state at all - Anvil's own globals are
;  single-writer and its drivers have one set of them and no lock. What
;  changed at 1.3 is only that the payload's own code may now run there:
;  on this backend a procedure's parameters and locals live in its frame,
;  so four invocations on four stacks do not collide. Anvil's do not
;  follow them across.
;
;  THE ENTRY IS CALLED AS entry(argsBase + i * argsStride) AND NOTHING
;  ELSE IS DEFINED. Its return value is kept and readable; zero means it
;  is content. It must return.
;
;  WHAT A REFUSAL COSTS. A partition that does not answer inside the
;  bound latches the service failed and every later call refuses; there
;  is no warm rejoin for a core in that state, because a core that
;  stopped answering cannot be proven safe to re-use. Recovery is a
;  reset. That is the same rule the resident acceptance owner already
;  follows and it is deliberately strict.
;
;  THE WORKERS DO NOT OUTLIVE THE PAYLOAD THAT STARTED THEM, and a
;  payload author should count on nothing surviving its own return. A
;  worker walks whatever page tables were live when it was started, and
;  a payload that turns its own MMU on builds those tables in its own
;  memory - so Anvil sends every secondary back to the firmware spin
;  state at the payload boundary, holding nothing, and the next
;  payload's first SvcParallelRun starts them again in whatever regime
;  is live then. The visible consequence is the one that matters: a
;  four-core payload no longer costs a restart, and SvcParallelCores()
;  answers the same 4 to the payload after it as to the payload before
;  it.
;
;  THE COROLLARY, AND IT IS NOT AN IMPLEMENTATION DETAIL: the number
;  SvcParallelCores() returns is true when it is asked and is not a
;  constant for the life of a payload. A payload that asks before
;  enabling its own MMU and caches is asking in a context where the
;  service cannot start a core, and gets 1. Ask again once the payload's
;  own regime is up.
; ======================================================================
CompilerIf #CAP_PARALLEL = 1

; Slot 184. HOW MANY PARTITIONS THIS MONITOR WILL RUN AT ONCE.
;
; NEVER AN ERROR, and 1 is a real answer rather than a failure: it means
; "this Anvil will run your work on the core you are already on". A
; monitor older than 1.3 gives the same answer by not having the slot, so
; a payload has ONE fallback path - its existing single-core code - and
; not two.
Procedure.i SvcParallelCores()
  If SvcRequireCap(#CAP_PARALLEL, "parallel", "this monitor cannot run a payload procedure on more than one core") = 0
    ProcedureReturn 1
  EndIf
  ProcedureReturn CoreParallelCores()
EndProcedure

; What the last CoreParallelRun answered, in the table's words. Apart from the
; run, because a board with its console on another core runs the partitions
; without holding the monitor and holds it only for this.
Procedure.i SvcParallelAnswer(r.i)
  If r <> 0
    gSvcDetail = 0
    ProcedureReturn #SVC_OK
  EndIf
  ; One core-level cause, one service code, one sentence. The sentence
  ; keeps the number and names the first thing to look at, and the core it
  ; happened on is in SvcErrDetail rather than lost.
  Select CoreParallelErr()
    Case #CORE_PAR_ERR_ARG
      gSvcDetail = "count must be 1 to 4, entry must be a non-zero word-aligned address, and argsStride must not be negative"
      ProcedureReturn #SVC_EARG
    Case #CORE_PAR_ERR_CONTEXT
      gSvcDetail = "a parallel run may only be started from the core the payload was entered on, at the monitor's own exception level, with interrupts masked"
      ProcedureReturn #SVC_EPERM
    Case #CORE_PAR_ERR_BUSY
      gSvcDetail = "fewer cores are free than partitions were asked for: the monitor's console may live on one while a program runs and the drawing of its frames on another, so ask slot 184 for the number first"
      ProcedureReturn #SVC_EBUSY
    Case #CORE_PAR_ERR_STATE
      gSvcDetail = "a secondary core has an unfinished job outstanding or was permanently parked, and neither is recoverable without a reset"
      ProcedureReturn #SVC_ESTATE
    Case #CORE_PAR_ERR_TIMEOUT
      gSvcDetail = "a secondary core did not finish its partition inside the five-second bound; a payload entry that faults on a secondary parks it silently, because a secondary has no exception vectors of its own"
      ProcedureReturn #SVC_ETIMEOUT
    Case #CORE_PAR_ERR_FPCR
      gSvcDetail = "a secondary core is not rounding the way the primary is, and bit-identical results need every core to share one floating-point control register"
      ProcedureReturn #SVC_EPERM
    Case #CORE_PAR_ERR_GUARD
      gSvcDetail = "a partition ran off the bottom of its secondary stack and overwrote the guard below it, so this job's outputs cannot be trusted"
      ProcedureReturn #SVC_EPERM
    Case #CORE_PAR_ERR_WORKER
      gSvcDetail = "the payload's own partition procedure reported failure; the value it returned is in SvcParallelStatus and no Anvil state is at fault"
      ProcedureReturn #SVC_EIO
  EndSelect
  gSvcDetail = "the parallel run did not complete and gave no reason, which is itself a defect worth reporting"
  ProcedureReturn #SVC_EIO
EndProcedure

; Slot 185. RUN entry ON count CORES AND JOIN.
Procedure.i SvcParallelRun(entry.i, argsBase.i, argsStride.i, count.i)
  Define r.i
  If SvcRequireCap(#CAP_PARALLEL, "parallel", "this monitor cannot run a payload procedure on more than one core") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  r = CoreParallelRun(entry, argsBase, argsStride, count)
  ProcedureReturn SvcParallelAnswer(r)
EndProcedure

; Slot 186. WHAT PARTITION index DID. The entry's own return value on a
; run that completed, and the failing partition's index is what
; SvcErrDetail's sentence is about on one that did not. Valid only
; immediately after the call, like SvcErrDetail.
Procedure.i SvcParallelStatus(index.i)
  If SvcRequireCap(#CAP_PARALLEL, "parallel", "this monitor cannot run a payload procedure on more than one core") = 0
    ProcedureReturn 0
  EndIf
  ProcedureReturn CoreParallelStatus(index)
EndProcedure

CompilerElse

; A board that declares #CAP_PARALLEL = 0 has no secondary-core owner to
; link against, so this is what compiles there. SvcParallelCores still
; answers a NUMBER rather than an error, because "one" is the truth and a
; payload that divides its work by it is correct on this board too.
Procedure.i SvcParallelCores()
  ProcedureReturn 1
EndProcedure

Procedure.i SvcParallelRun(entry.i, argsBase.i, argsStride.i, count.i)
  If SvcRequireCap(#CAP_PARALLEL, "parallel", "this monitor cannot run a payload procedure on more than one core") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn #SVC_ENOSYS
EndProcedure

Procedure.i SvcParallelStatus(index.i)
  ProcedureReturn 0
EndProcedure

CompilerEndIf

; Slot 187. THE CACHES, FOR A PROGRAM THAT LIVES ON THE MONITOR'S SERVICES (ABI 1.18).
; A payload is entered with the MMU and the caches off: the bare world a diagnostic
; expects. A program that builds no tables of its own then runs some thirty times slower
; than the same code at the prompt, and so does every service it calls. want 1 brings the
; monitor's own tables and caches back while the payload runs, 0 turns them off again.
; Whatever the payload leaves, the monitor starts from its own state when it is over.
; A payload with tables of its own must not call this.
;
; #SVC_OK when they are as asked for, also when they were before; #SVC_ENOSYS where the board
; cannot switch them under a payload; #SVC_EIO when it could not. SvcMmuState says what is so.
; The board's switch is bound to a pointer that begins at a procedure of the same shape: Zentaji's
; compiler takes the call's signature from that, and has no Prototype.
Procedure.i SvcCachesNone(want.i)
  ProcedureReturn 0
EndProcedure
Global *gSvcCachesHook = @SvcCachesNone
Procedure SvcCachesBind(*switch)
  *gSvcCachesHook = *switch
EndProcedure
Procedure.i SvcCaches(want.i)
  Define now.i = HwMmuState() & 7
  If want < 0 Or want > 1
    gSvcDetail = "SvcCaches takes 1 for on and 0 for off"
    ProcedureReturn #SVC_EARG
  EndIf
  If (want = 1 And now = 7) Or (want = 0 And (now & 3) = 0)
    gSvcDetail = 0
    ProcedureReturn #SVC_OK
  EndIf
  If *gSvcCachesHook = @SvcCachesNone
    gSvcDetail = "this board does not switch the caches while a payload runs"
    ProcedureReturn #SVC_ENOSYS
  EndIf
  If gSvcCachesHook(want) = 0
    If want = 0
      gSvcDetail = "one of the monitor's other cores would not leave its work, so the caches stay on"
      ProcedureReturn #SVC_EIO
    EndIf
    gSvcDetail = "the monitor could not build its tables, so the caches stay as they were"
    ProcedureReturn #SVC_EIO
  EndIf
  gSvcDetail = 0
  ProcedureReturn #SVC_OK
EndProcedure

; Slot 188. HAS SOMEBODY ASKED THIS PROGRAM TO END (ABI 1.19)? 1 from the moment
; `stop` is typed at the console while the program runs, until the next program is
; entered; 0 otherwise, and always 0 on a board whose console does not run beside a
; program. IT IS A QUESTION AND NOT AN ORDER: nothing happens to a program that does
; not ask. One that does looks once a frame, or once a round of its loop, puts away
; what it has open, and returns from its entry point.
;
; gSvcStopLooks counts the questions, so that `stop` can say whether the program
; that is running has ever looked.
Global gSvcStopAsked.i
Global gSvcStopLooks.i
Procedure.i SvcStopAsked()
  gSvcStopLooks = gSvcStopLooks + 1
  SvcDoor("SvcStopAsked")
  ProcedureReturn gSvcStopAsked
EndProcedure
; A text for whoever sits at the console: 4096 bytes at most, and no line end is added. The one
; place where this table prints, and it prints the program's words, not Anvil's.
Procedure.i SvcPrint(*text)
  Define i.i, c.i
  If *text = 0
    gSvcDetail = "the text pointer was zero"
    ProcedureReturn #SVC_EARG
  EndIf
  SvcDoor("SvcPrint")
  i = 0
  While i < 4096
    c = PeekA(*text + i)
    If c = 0 : Break : EndIf
    UartWrite(c) : i = i + 1
  Wend
  gSvcDetail = 0
  ProcedureReturn #SVC_OK
EndProcedure

; A program is about to be entered: nobody has asked it anything yet, and the board
; may have something of the last one's to forget as well.
Procedure SvcEnterNothing()
EndProcedure
Global *gSvcEnterHook = @SvcEnterNothing
Procedure SvcEnterBind(*fn)
  *gSvcEnterHook = *fn
EndProcedure
Procedure SvcStopForget()
  gSvcStopAsked = 0
  gSvcStopLooks = 0
  gSvcEnterHook()
EndProcedure

; Slot 8. Back to the prompt. DOES NOT RETURN - unless the container did
; not declare #PMF_FLAG_RETURNS, in which case it is a no-op that returns
; #SVC_EFLAG.
;
; THE REFUSAL IS THE POINT. A payload built without the flag was entered
; with BLR anyway (CallAddr uses BLR precisely so a returning payload can
; be reported), so a bare "ret" here would appear to work and then behave
; unpredictably the first time somebody built it for a board where it does
; not. Answering at the call means a mis-built payload finds out with its
; console still up, instead of by vanishing.
Procedure.i SvcReturn()
  ; THE FLAG IS READ OUT OF A GLOBAL AND NOT OUT OF gPmfFlags DIRECTLY,
  ; because this file is included BEFORE Anvil/Core/pmfboot.pbi - it has
  ; to be, since PmfEnter() is the one caller of BuildServiceTable() - so
  ; #PMF_FLAG_RETURNS does not exist yet at this point in the build.
  ; PmfEnter sets gSvcMayReturn from the container's own flags word
  ; immediately before the jump. One assignment, no restated constant, and
  ; no chance of the two spellings of bit 0 drifting apart.
  If gSvcMayReturn = 0
    gSvcDetail = "this payload's container did not set bit 0, the returns-to-monitor flag"
    ProcedureReturn #SVC_EFLAG
  EndIf
  ; A nonlocal service return requires the architecture backend to retain
  ; both a saved monitor context and a trusted recovery landing address.
  ; Current backends do not implement this service. Returning from the
  ; payload's own entry remains the supported path; a service must not
  ; guess a saved stack or link-register layout from another architecture.
  gSvcDetail = "this monitor cannot unwind out of a payload from inside a service call; return from the payload's own entry point instead, which is what the returns-to-monitor flag is for"
  ProcedureReturn #SVC_ENOSYS
EndProcedure

; Slot 9. Reset the board. Does not return.
Procedure.i SvcReboot()
  HwReboot()
  ProcedureReturn #SVC_OK
EndProcedure

; Slot 10. ASK, DO NOT ASSUME.
;
; bit 0 MMU on, bit 1 D-cache on, bit 2 I-cache on. The payload asks
; because Anvil's own state is not fixed: `cache on` and `cache off` are
; operator commands, RunAt hands over with the caches flushed and off
; TODAY, and none of that is contract. A payload that assumed cached DRAM
; and got uncached memory is slow; one that assumed uncached and got
; cached writes a framebuffer nobody sees.
Procedure.i SvcMmuState()
  ProcedureReturn HwMmuState()
EndProcedure

; Slot 11. Monotonic microseconds since Anvil started. NEVER GOES
; BACKWARDS, NEVER JUMPS. Duplicated at slot 16 as SvcTicks because the
; clock group needs it too; both call the same code, so the two cannot
; drift.
Procedure.i SvcUptimeUs()
  ProcedureReturn HwMicros()
EndProcedure

; Slot 12. THE WHOLE SENTENCE for a code, keeping the number - as a
; POINTER. The number stays in the text so that an old thread, an old log
; line and an old screenshot still match.
Procedure.i SvcErrText(code.i)
  If code = #SVC_OK
    ProcedureReturn "the operation completed at code 0 (SVC_OK)"
  EndIf
  If code = #SVC_ENOSYS
    ProcedureReturn "this monitor has no code for that service at all, at code -100 (SVC_ENOSYS): the payload is asking for something newer than the Anvil it is running on"
  EndIf
  If code = #SVC_ENOCAP
    ProcedureReturn "this board does not offer that hardware group at code -101 (SVC_ENOCAP): the service exists in this monitor and the board it is running on cannot reach the hardware"
  EndIf
  If code = #SVC_EARG
    ProcedureReturn "one of the arguments was not usable at code -102 (SVC_EARG)"
  EndIf
  If code = #SVC_EBUSY
    ProcedureReturn "the resource is already in use at code -103 (SVC_EBUSY)"
  EndIf
  If code = #SVC_ETIMEOUT
    ProcedureReturn "the operation did not finish in its time bound at code -104 (SVC_ETIMEOUT)"
  EndIf
  If code = #SVC_EIO
    ProcedureReturn "the hardware answered, and answered badly, at code -105 (SVC_EIO)"
  EndIf
  If code = #SVC_EPERM
    ProcedureReturn "this monitor refused on purpose at code -106 (SVC_EPERM): it is not a fault, and the service that returned it says why"
  EndIf
  If code = #SVC_EFLAG
    ProcedureReturn "the payload's container did not declare the flag this service needs, at code -107 (SVC_EFLAG): rebuild it with that flag set"
  EndIf
  If code = #SVC_ESTATE
    ProcedureReturn "this service was called in the wrong order at code -108 (SVC_ESTATE): something has to be brought up first"
  EndIf
  If code = #SVC_EABI
    ProcedureReturn "this monitor's service table is older than the payload was built against, at code -109 (SVC_EABI): update the monitor, or rebuild the payload against the version this monitor offers - the two numbers are in the payload's own refusal"
  EndIf
  If code = #SVC_EAGAIN
    ProcedureReturn "the operation has been started and has not finished yet, at code -110 (SVC_EAGAIN): it is not a failure - call the network service slot and ask again with the same arguments"
  EndIf
  ProcedureReturn "this monitor has no sentence for that code, which means it did not come from the service table's own error set"
EndProcedure

; Slot 13. A LOWERCASE FRAGMENT naming what actually happened on THIS
; board, valid only immediately after the failing call. 0 when the board
; has nothing to add.
;
; IT IS DELIBERATELY NOT LATCHED. A detail that survived until the next
; failure would be attached to the wrong call exactly when somebody was
; reading it, which is the failure mode HwAddrReason() and
; HwI2cPinFunc() both carry the same warning about.
Procedure.i SvcErrDetail()
  ProcedureReturn gSvcDetail
EndProcedure

; ======================================================================
;  SLOTS 14 AND 15 - THE MODULE HALF OF THE TABLE. NEW AT ABI 1.1.
; ----------------------------------------------------------------------
;  THE TABLE IS ONE THING READ IN TWO DIRECTIONS. A payload READS it: it
;  is handed the pointer and calls slots. A module WRITES it: it is
;  handed the same pointer and publishes the services it implements.
;  Every slot above this point is the reading direction; these two are
;  the writing one, and they are the ONLY two, because everything else a
;  module needs it already has.
;
;  THEY GO IN THE CORE GROUP'S SPARE SLOTS AND CHANGE NOTHING. The group
;  reserved sixteen and used fourteen; filling 14 and 15 appends without
;  moving a single existing index, so entry_count stays 184 and no slot
;  changes meaning. That is the definition of an abi_minor bump, and it
;  is why a module or payload built at 1.0 still runs here unmodified.
;
;  BOTH DELEGATE TO Anvil/Core/mod_registry.pbi AND HOLD NO STATE. The
;  table is an ABI, not a place to keep things; the registry is included
;  near the top of a board composition precisely so that drivers far
;  above this file can ask it the same questions.
; ======================================================================

; Slot 14. A module publishing one function into one seam.
;
; EVERY REFUSAL IS A CONTRACT VIOLATION BY THE MODULE and the registry
; decides which: a fill from outside an init call, a seam the module's
; own header did not declare, a seam another module already owns, a
; function index outside the seam's shape, or a null function. The
; module gets the code back and its init is expected to return it, at
; which point the loader unwinds everything it had already published.
;
; THE MODULE DOES NOT NAME ITSELF. It cannot be trusted to, and it does
; not need to: the loader opened the publish window for exactly one
; init call, so the registry already knows whose call this is.
Procedure.i SvcSeamFill(seam.i, index.i, fn.i)
  gSvcDetail = 0
  ProcedureReturn HwPayloadModuleFill(seam, index, fn)
EndProcedure

; Slot 15. Reading back what fills a seam - a module that needs another
; module's service, or a payload that wants to call a loaded driver
; directly rather than through the group's own slots.
;
; ZERO MEANS NOTHING FILLS IT and the caller must test for it. There is
; no refusal stub here the way an unused table slot points at
; SvcUnimplemented, because a seam's function signatures are not
; uniform - a stub could not return the right kind of nothing for all of
; them - and because a caller that has to test anyway is a caller that
; can fall back to whatever it did before the module existed.
Procedure.i SvcSeamGet(seam.i, index.i)
  gSvcDetail = 0
  ProcedureReturn HwPayloadModuleFn(seam, index)
EndProcedure

; Slot38, appended inside the console group's spare slots at ABI1.8.
; Renderer/driver ownership stays resident. The request contract is pure;
; absent targets expose an unavailable service instead of a dummy device.
Procedure.i SvcNeonGraphics(op.i,context.i,request.i,bytes.i)
  Define rc.i
  If GraphicsServiceAvailable()=0
    gSvcDetail="this Anvil has no resident Neon graphics provider"
    ProcedureReturn #SVC_ENOSYS
  EndIf
  rc=GraphicsServiceCall(op,context,request,bytes)
  If rc<0
    gSvcDetail="the resident Neon graphics provider refused the request; its returned status identifies the failure"
  Else
    gSvcDetail=0
  EndIf
  ProcedureReturn rc
EndProcedure

; Appended text group, slot208. A text grid does not claim pixel CAP_CONSOLE.
Procedure.i SvcNativeText(op.i,context.i,request.i,bytes.i)
 Define rc.i
 If TextServiceAvailable()=0
  gSvcDetail="this Anvil has no registered cell-text provider"
  ProcedureReturn #SVC_ENOSYS
 EndIf
 rc=TextServiceCall(op,context,request,bytes)
 If rc<0
  gSvcDetail="the resident text provider refused the request; the returned status identifies the failure"
 Else
  gSvcDetail=0
 EndIf
 ProcedureReturn rc
EndProcedure

; Slot39. The provider and its lifetime owner remain in the kernel.
Procedure.i SvcNativeInput(op.i,context.i,request.i,bytes.i)
  Define rc.i
  SvcDoor("SvcNativeInput")
  If InputServiceAvailable()=0
    gSvcDetail="this Anvil has no registered native input provider"
    ProcedureReturn #SVC_ENOSYS
  EndIf
  rc=InputServiceCall(op,context,request,bytes)
  If rc<0
    gSvcDetail="the resident input provider refused the request; the returned status identifies the failure"
  Else
    gSvcDetail=0
  EndIf
  ProcedureReturn rc
EndProcedure

; ======================================================================
;  GROUP 1 - CLOCK, base 16
;
;  THERE IS NO SETTER, AND ITS ABSENCE IS A REQUIREMENT RATHER THAN AN
;  OMISSION. 49 CFR 395 Appendix A 4.3.1.5(a) requires an ELD to obtain
;  date and time "automatically without allowing any external input or
;  interference from a motor carrier, driver, or any other person". Anvil
;  sets its own clock from GNSS and the RTC. A PAYLOAD THAT COULD SET THE
;  CLOCK WOULD BE A PAYLOAD THAT COULD BE MADE TO LIE, so the slot does
;  not exist and there is nothing to refuse.
; ======================================================================

; NOBODY HAS TOLD THIS BOARD WHAT TIME IT IS, and on the Pi 4 that is a
; measured fact rather than an omission: THE PART HAS NO RTC. The gate
; re-checks the premise on every run by grepping the four device trees for
; an rtc@ node - five hits, all of them uartclk (Raspberry Pi 4/A wall
; clock and a task list 2026-08-28). #CAP_RTC = 1 on this board would mean
; a DS3231 is wired to I2C, and none is; #CAP_GNSS = 1 would mean a
; receiver is on a UART, and none is. So every cold boot starts
; #HW_CLK_UNSET and the ELD refuses to record until something
; authoritative arrives.
;
; A SEPARATE PROCEDURE, called by both slot 17 and slot 18, so that "what
; time is it" and "how much do you trust it" cannot answer differently.
;
; The composition declares whether a hardware clock provider is present.
; CPU/chip selection and RTC sampling belong to that provider, not this ABI.
Procedure.i SvcClockProv()
  CompilerIf #CAP_RTC = 1
  ProcedureReturn HwClockProvenance()
  CompilerElse
  ProcedureReturn #HW_CLK_UNSET
  CompilerEndIf
EndProcedure

; Slot 16. Monotonic microseconds since Anvil started. Wraps at 2^63 us,
; which is about 292,000 years.
Procedure.i SvcTicks()
  ProcedureReturn HwMicros()
EndProcedure

; Slot 17. Fill a seven-field record - year, month, day, hour, minute,
; second, millisecond - with UTC, as seven 32-bit fields.
;
; IT RETURNS A PROVENANCE CODE AND NOT A SUCCESS FLAG, because "what time
; is it" and "how much do you trust it" are one answer and splitting them
; is how a #HW_CLK_RESTORED floor gets logged as a measurement.
Procedure.i SvcUtc(*out)
  Define i.i
  If SvcAway() <> 0 : ProcedureReturn SvcAsk(17, *out, 0, 0, 0) : EndIf
  If *out = 0
    gSvcDetail = "the record pointer was zero"
    ProcedureReturn #SVC_EARG
  EndIf
  ; THE RECORD IS ALWAYS FILLED, even when there is no time to put in it,
  ; so that a caller reading it back after a failure gets seven zeroes
  ; rather than whatever was in its buffer. Seven 32-bit fields: year,
  ; month, day, hour, minute, second, millisecond.
  i = 0
  While i < 28
    PokeB(*out + i, 0)
    i = i + 1
  Wend
  CompilerIf #CAP_RTC = 1
  ProcedureReturn HwClockUtc(*out)
  CompilerElse
  ProcedureReturn SvcClockProv()
  CompilerEndIf
EndProcedure

; Slot 18. The same code without filling anything.
Procedure.i SvcClockProvenance()
  If SvcAway() <> 0 : ProcedureReturn SvcAsk(18, 0, 0, 0, 0) : EndIf
  ProcedureReturn SvcClockProv()
EndProcedure


; Slot 19. HOW FAR THE CLOCK COULD BE OFF RIGHT NOW, worst case, in
; milliseconds, given the provenance and the elapsed time since the last
; authoritative sync.
;
; THIS IS THE NUMBER THE ELD'S TIMING-COMPLIANCE MALFUNCTION (code T) IS
; COMPUTED FROM, so it must be derived from a written-down oscillator
; bound and never guessed. -1 means "there has never been an
; authoritative sync", which is not a large uncertainty - it is no
; measurement at all, and the caller must not treat it as a number.
Procedure.i SvcClockUncertaintyMs()
  If SvcAway() <> 0 : ProcedureReturn SvcAsk(19, 0, 0, 0, 0) : EndIf
  CompilerIf #CAP_RTC = 1
  ProcedureReturn HwClockUncertaintyMs()
  CompilerElse
  ProcedureReturn -1
  CompilerEndIf
EndProcedure

; Slot 20. Native monotonic microseconds at authoritative sync, or -1.
Procedure.i SvcUtcLastSyncTicks()
  If SvcAway() <> 0 : ProcedureReturn SvcAsk(20, 0, 0, 0, 0) : EndIf
  CompilerIf #CAP_RTC = 1
  ProcedureReturn HwClockLastSyncTicks()
  CompilerElse
  ProcedureReturn -1
  CompilerEndIf
EndProcedure

; ======================================================================
;  GROUP 2 - CONSOLE, base 24
;
;  THE PAYLOAD OWNS THE PIXELS; ANVIL OWNS THE DEVICE. Everything here
;  rides the HwCon* seam the board supplies (on the Pi 4,
;  RaspberryPi4/Board/hw_con.pi4), so this file names no surface format
;  and no font.
;
;  THE CLIPPING IS DONE HERE AND NOT IN THE BACKEND, deliberately.
;  Intersecting two rectangles is arithmetic, not silicon, and doing it in
;  the core means it is the SAME arithmetic on every board and can be
;  proved by tools/a64/a64_abi_check.py with no board at all. The backend
;  still refuses a range it cannot draw - two checks on the one path that
;  would otherwise write outside the surface, which is the class of bug
;  that corrupts something else entirely and is diagnosed hours later.
;
;  Compiled only where the board declares #CAP_CONSOLE. Elsewhere these
;  slots keep pointing at SvcUnimplemented and answer #SVC_ENOSYS.
; ======================================================================
CompilerIf #CAP_CONSOLE = 1

Procedure.i SvcScreenWidth()
  ProcedureReturn HwConWidth()
EndProcedure

Procedure.i SvcScreenHeight()
  ProcedureReturn HwConHeight()
EndProcedure

; INFORMATIONAL. The payload draws the same either way; this is here so
; that a measured frame time can be read against the path that produced
; it rather than against an assumption.
Procedure.i SvcScreenTier()
  ProcedureReturn HwConTier()
EndProcedure

; Claim the surface. #SVC_OK, or #SVC_EIO when the board has no
; framebuffer to give - which is a real state on this part, because the
; mailbox can decline.
;
; IT REFUSES A SECOND BEGIN WITHOUT AN END. #SVC_ESTATE rather than a
; silent re-entry, because the frame cost measured across a nested pair
; would be the inner frame's and would be reported as the outer one's.
Procedure.i SvcFrameBegin()
  SvcDoor("SvcFrameBegin")
  If gSvcFrameOpen <> 0
    gSvcDetail = "a frame is already open; end it before beginning another"
    ProcedureReturn #SVC_ESTATE
  EndIf
  If HwConFrameBegin() = 0
    ; TWO THINGS CAN BE MISSING AND THE SENTENCE NAMES BOTH, because they
    ; send a person to two different places. No surface at all means the
    ; mailbox never gave the monitor a framebuffer; no route to the glass
    ; means there IS a surface and nothing is scanning it, which is the
    ; state that let a payload draw four complete frames and return 0
    ; with a dark panel.
    gSvcDetail = "this board has no framebuffer to draw into, or nothing is scanning the one it has - check `screen` on the monitor for the source and whether the panel is up"
    ProcedureReturn #SVC_EIO
  EndIf
  gSvcFrameOpen = 1
  gSvcFrameT0 = HwMicros()
  ; A NEW FRAME STARTS UNCLIPPED. A scissor left over from the previous
  ; frame is the bug where half the screen stops redrawing and nothing in
  ; the drawing code is wrong.
  gSvcClipW = 0
  gSvcClipH = 0
  gSvcDetail = 0
  ProcedureReturn #SVC_OK
EndProcedure

Procedure.i SvcFrameEnd()
  If gSvcFrameOpen = 0
    gSvcDetail = "no frame was open"
    ProcedureReturn #SVC_ESTATE
  EndIf
  HwConFrameEnd()
  ; MEASURED HERE, ACROSS THE WHOLE FRAME, because that is the number the
  ; ELD's phase-1 proof is stated in and a number measured over part of a
  ; frame looks exactly like one measured over all of it.
  gSvcFrameUs = HwMicros() - gSvcFrameT0
  gSvcFrameOpen = 0
  gSvcDetail = 0
  ProcedureReturn #SVC_OK
EndProcedure

; THE ONE PRIMITIVE THE WHOLE UI IS BUILT FROM. Clipped against the
; scissor here, then handed to the board.
Procedure SvcRect(x.i, y.i, w.i, h.i, argb.i)
  Define x2.i
  Define y2.i
  Define cx2.i
  Define cy2.i
  If w <= 0 Or h <= 0
    ProcedureReturn
  EndIf
  If gSvcClipW > 0 And gSvcClipH > 0
    x2 = x + w
    y2 = y + h
    cx2 = gSvcClipX + gSvcClipW
    cy2 = gSvcClipY + gSvcClipH
    If x < gSvcClipX : x = gSvcClipX : EndIf
    If y < gSvcClipY : y = gSvcClipY : EndIf
    If x2 > cx2 : x2 = cx2 : EndIf
    If y2 > cy2 : y2 = cy2 : EndIf
    w = x2 - x
    h = y2 - y
    If w <= 0 Or h <= 0
      ProcedureReturn
    EndIf
  EndIf
  HwConRect(x, y, w, h, argb)
EndProcedure

; y IS THE BASELINE. px is the height the caller WANTS; this board has one
; size and reports it through SvcTextHeight, so a caller that lays out
; against px rather than against what it got will draw outside its boxes.
; Said in the seam rather than discovered on a screen.
;
; NOT SCISSORED. The rasteriser underneath blends each glyph against a
; background colour without reading the surface, so a partial glyph cannot
; be composited correctly and half-drawing one would look like a font bug.
; A caller that needs clipped text draws the panel, then the text, and
; keeps the run inside the panel - which is what every screen in the ELD
; mockups already does.
Procedure.i SvcText(x.i, y.i, *utf8, argb.i, px.i, bg.i)
  ProcedureReturn HwConText(x, y, *utf8, argb, bg)
EndProcedure

Procedure.i SvcTextWidth(*utf8, px.i)
  ProcedureReturn HwConTextWidth(*utf8)
EndProcedure

; The single height this board draws text at. NOT in the brief's slot
; list and appended inside the console group's reserved block, which is
; what that room is for; abi_minor stays 0 because nothing has shipped.
Procedure.i SvcTextHeight()
  ProcedureReturn HwConTextHeight()
EndProcedure

; w = 0 CLEARS IT. That spelling is deliberate: the cleared state is the
; BSS zero, so a frame that never sets a scissor and a frame that cleared
; one are the same state and there is no third case to get wrong.
Procedure SvcClip(x.i, y.i, w.i, h.i)
  gSvcClipX = x
  gSvcClipY = y
  gSvcClipW = w
  gSvcClipH = h
EndProcedure

; THE DUTY-STATUS GRAPH GRID IS A LINE LIST AND NOTHING ELSE IN THE UI
; NEEDS ONE, which is why this earns a slot rather than being left to the
; payload to build out of rectangles.
;
; HORIZONTAL AND VERTICAL ONLY IN 1.0, and it refuses a diagonal rather
; than approximating one. Every line the grid draws is axis-aligned; a
; Bresenham walk that nothing calls is code that is never exercised and
; is therefore wrong when it finally is. The refusal is silent because
; this slot has no return value in the frozen signature - so the payload
; sees a line that did not appear, which is loud in the only channel a
; drawing primitive has.
Procedure SvcLine(x0.i, y0.i, x1.i, y1.i, argb.i, wpx.i)
  Define t.i
  If wpx <= 0
    wpx = 1
  EndIf
  If y0 = y1
    If x1 < x0
      t = x0 : x0 = x1 : x1 = t
    EndIf
    SvcRect(x0, y0, x1 - x0 + 1, wpx, argb)
    ProcedureReturn
  EndIf
  If x0 = x1
    If y1 < y0
      t = y0 : y0 = y1 : y1 = t
    EndIf
    SvcRect(x0, y0, wpx, y1 - y0 + 1, argb)
    ProcedureReturn
  EndIf
EndProcedure

; Microseconds the last SvcFrameEnd took. THE ELD'S PHASE-1 PROOF IS A
; MEASURED FRAME TIME AND THIS IS WHERE IT COMES FROM.
Procedure.i SvcFrameCostUs()
  ProcedureReturn gSvcFrameUs
EndProcedure

; KEEP THIS FRAME. Slot 13, appended inside the console group's reserved
; block on 2026-09-11, which is what that room is for; #SVC_ABI_MINOR
; rises to 2 because a slot was filled that was #SVC_ENOSYS before, and
; nothing existing changed meaning.
;
; WHY A PAYLOAD WANTS THIS AT ALL, when it could simply not exit. A
; payload that returns to the monitor has its last frame painted over
; before a prompt exists: the monitor prints "the payload returned" and
; that line goes through the console grid onto the same surface. So the
; only moment at which a payload's own picture can be kept is while the
; payload is still running, and this is the call that keeps it. A payload
; that never returns - a monitor twin, a UI that owns the board - has no
; such deadline and calls this whenever it wants the bench to see what it
; drew.
;
; IT COPIES THE PRESENTED FRAME AND NOT THE PAYLOAD'S DRAWING SURFACE,
; and on a board whose console is turned those are different bytes. The
; seam decides; see HwCon* in Anvil/Hal/hal.pbi and the board's own
; capture for the reasoning.
;
; CALL IT AFTER SvcFrameEnd. Nothing here presents, flips or drains: it
; keeps what the screen is showing at this instant, which for a payload
; that has not ended its frame is the frame before this one. That is the
; honest answer to the question asked rather than a silent present.
;
; #SVC_OK, #SVC_EIO when the board has a console group but nothing behind
; it to photograph (no framebuffer, or a surface larger than the area it
; would be kept in), #SVC_ENOSYS on a board with no capture at all.
Procedure.i SvcScreenCapture()
  If HwConCapture() = 0
    gSvcDetail = "there is no presented frame to keep, or it will not fit the board's capture area"
    ProcedureReturn #SVC_EIO
  EndIf
  gSvcDetail = 0
  ProcedureReturn #SVC_OK
EndProcedure

Procedure.i SvcBacklight(pct.i)
  If pct < 0 Or pct > 100
    gSvcDetail = "a backlight level outside 0 to 100"
    ProcedureReturn #SVC_EARG
  EndIf
  If HwConBacklight(pct) < 0
    gSvcDetail = "this board drives no backlight it can set - an HDMI monitor owns its own brightness"
    ProcedureReturn #SVC_ENOSYS
  EndIf
  ProcedureReturn #SVC_OK
EndProcedure

CompilerEndIf

; ======================================================================
;  GROUP 3 - TOUCH, base 40
;
;  A touch surface is not a mouse and the difference is the whole reason
;  this is its own group. THERE IS NO HOVER, THERE IS NO BUTTON, THERE IS
;  NO CURSOR, and there are up to ten simultaneous contacts. A UI written
;  against a mouse and handed touch events has a hover state that never
;  clears and a right-click that never comes.
;
;  THE SEAM IS WRITTEN, AND THESE ANSWER OVER IT - changed 2026-09-08.
;  Until then all four returned #SVC_ENOSYS on the one board that has
;  the hardware, which was the honest reading of "the board has a touch
;  controller and this monitor cannot offer it to you". The Raspberry
;  Pi 4's HwTouch* backend is RaspberryPi4/Board/hw_touch.pi4 over
;  Lib/touch_goodix.pi4, so that sentence is no longer true there.
;
;  A BOARD WITHOUT THE HARDWARE STILL ANSWERS #SVC_ENOCAP, and the pair
;  is still the point: "no touch surface here" sends an operator to
;  check wiring, "this monitor cannot offer you the one it has" sends
;  them to a release note. The seam is documented in Anvil/Hal/hal.pbi;
;  its 32-byte record layout is part of the portable vocabulary and the
;  BOARD fills it with SCREEN pixels, already turned and scaled, so no
;  payload ever learns which way up the panel is bolted.
;
;  THE CompilerIf IS ON THE CAPABILITY AND NOT ON A BOARD NAME. A board
;  that declares #CAP_TOUCH = 0 provides no HwTouch* backend at all -
;  there is nothing to link against - so the ENOSYS arm below is what
;  compiles there. The gate refuses first either way; this is what keeps
;  the file building on both boards.
; ======================================================================
CompilerIf #CAP_TOUCH = 1

Procedure.i SvcTouchPoll(*ev)
  SvcDoor("SvcTouchPoll")
  Define r.i
  If SvcRequireCap(#CAP_TOUCH, "touch", "this board has no touch surface Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  If *ev = 0
    gSvcDetail = "a null pointer where the 32-byte touch event record was meant to go"
    ProcedureReturn #SVC_EARG
  EndIf
  ; THE CONTROLLER IS READ HERE AS WELL AS ON THE PROMPT'S SPIN. A
  ; payload that has taken the machine is not going round the monitor's
  ; line editor, so nothing else would ever poll the part - and a queue
  ; that only fills while somebody is typing is a queue that is always
  ; empty. HwTouchTick rate-limits itself, so a payload draining in a
  ; tight loop still costs one I2C frame every 17 ms.
  If InputServiceClaimed()<>0
    gSvcDetail="native input owns the touch stream; close it before using the raw touch queue"
    ProcedureReturn #SVC_EBUSY
  EndIf
  HwTouchTick()
  r = HwTouchPoll(*ev)
  If r < 0
    gSvcDetail = "the touch controller's event queue could not be read"
    ProcedureReturn #SVC_EIO
  EndIf
  ProcedureReturn r
EndProcedure

Procedure.i SvcTouchQueued()
  If SvcRequireCap(#CAP_TOUCH, "touch", "this board has no touch surface Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  If InputServiceClaimed()<>0
    gSvcDetail="native input owns the touch stream; close it before using the raw touch queue"
    ProcedureReturn #SVC_EBUSY
  EndIf
  HwTouchTick()
  ProcedureReturn HwTouchQueued()
EndProcedure

; A UI CALLS THIS ON EVERY SCREEN CHANGE. A tap that was queued against
; the previous screen and lands on the new one is the bug that makes a
; driver change duty status by accident.
Procedure.i SvcTouchFlush()
  If SvcRequireCap(#CAP_TOUCH, "touch", "this board has no touch surface Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  If InputServiceClaimed()<>0
    gSvcDetail="native input owns the touch stream; close it before using the raw touch queue"
    ProcedureReturn #SVC_EBUSY
  EndIf
  HwTouchFlush()
  ProcedureReturn #SVC_OK
EndProcedure

; HOW MANY CONTACTS THE CONTROLLER SAYS IT IS PROGRAMMED FOR, which is
; not the same as how many the part could do: its config block declares
; the number and a frame claiming more is refused against it.
;
; ZERO BEFORE ANYTHING HAS COME UP is not a third meaning of "no touch".
; #SVC_ENOCAP is how a board says it has none; a 0 here means the
; controller has not been asked yet, which this call then does.
Procedure.i SvcTouchMaxPoints()
  If SvcRequireCap(#CAP_TOUCH, "touch", "this board has no touch surface Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  If HwTouchReady() = 0
    HwTouchUp()
  EndIf
  ProcedureReturn HwTouchMaxPoints()
EndProcedure

CompilerElse

Procedure.i SvcTouchPoll(*ev)
  SvcDoor("SvcTouchPoll")
  If SvcRequireCap(#CAP_TOUCH, "touch", "this board has no touch surface Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn #SVC_ENOSYS
EndProcedure

Procedure.i SvcTouchQueued()
  If SvcRequireCap(#CAP_TOUCH, "touch", "this board has no touch surface Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn #SVC_ENOSYS
EndProcedure

Procedure.i SvcTouchFlush()
  If SvcRequireCap(#CAP_TOUCH, "touch", "this board has no touch surface Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn #SVC_ENOSYS
EndProcedure

Procedure.i SvcTouchMaxPoints()
  If SvcRequireCap(#CAP_TOUCH, "touch", "this board has no touch surface Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn #SVC_ENOSYS
EndProcedure

CompilerEndIf

; ======================================================================
;  GROUP 4 - FILE AND STORAGE, base 48
;
;  A straight re-export of the existing HwFile* seam. NO NEW SEMANTICS,
;  with the single exception of SvcFileAppend - see slot 55.
; ======================================================================
; The handle the one-file engine currently has open for the handle group (base 192), 0 = none.
; Declared here because every slot below that moves the engine clears it.
Global gSvcFhCurrent.i

Procedure.i SvcStorageUp()
  SvcDoor("SvcStorageUp")
  If SvcRequireCap(#CAP_STORAGE, "storage", "this board offers Anvil no medium to read files from") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn HwStorageUp()
EndProcedure

Procedure.i SvcFileOpen(*name)
  SvcDoor("SvcFileOpen")
  If SvcRequireCap(#CAP_STORAGE, "storage", "this board offers Anvil no medium to read files from") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  If *name = 0
    gSvcDetail = "the name pointer was zero"
    ProcedureReturn #SVC_EARG
  EndIf
  gSvcFhCurrent = 0
  ProcedureReturn HwFileOpen(*name)
EndProcedure

Procedure.i SvcFileSize()
  If SvcRequireCap(#CAP_STORAGE, "storage", "this board offers Anvil no medium to read files from") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn HwFileSize()
EndProcedure

Procedure.i SvcFileReadAt(off.i, dst.i, n.i)
  SvcDoor("SvcFileReadAt")
  If SvcRequireCap(#CAP_STORAGE, "storage", "this board offers Anvil no medium to read files from") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  If off < 0 Or n < 0 Or dst = 0
    gSvcDetail = "a negative offset or length, or a zero destination"
    ProcedureReturn #SVC_EARG
  EndIf
  ProcedureReturn HwFileReadAt(off, dst, n)
EndProcedure

Procedure.i SvcFileClose()
  gSvcFhCurrent = 0
  HwFileClose()
  ProcedureReturn #SVC_OK
EndProcedure

Procedure.i SvcFileWritable()
  If SvcRequireCap(#CAP_STORAGE, "storage", "this board offers Anvil no medium to read files from") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn HwFileWritable()
EndProcedure

Procedure.i SvcFileWriteAll(*name, src.i, n.i)
  SvcDoor("SvcFileWriteAll")
  If SvcRequireCap(#CAP_STORAGE, "storage", "this board offers Anvil no medium to read files from") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  If *name = 0 Or src = 0 Or n < 0
    gSvcDetail = "a zero name or source pointer, or a negative length"
    ProcedureReturn #SVC_EARG
  EndIf
  gSvcFhCurrent = 0
  ProcedureReturn HwFileWriteAll(*name, src, n)
EndProcedure

; Slot 55. APPEND, AND IT IS NOT OPTIONAL.
;
; hal.pi4 deliberately offered only whole-file write, because "every
; writer the core has - the settings store - rewrites its file completely,
; and a partial write API would be a capability nothing uses and every
; board has to implement". THAT REASONING WAS CORRECT AND IT IS NOW OUT OF
; DATE: an ELD's log is append-only and grows to megabytes, and rewriting
; it on every duty-status change is O(n-squared) writes on flash and would
; burn the stick out.
;
; THE CONTRACT THAT MAKES IT SAFE: it appends ALL n bytes or NONE, and a
; board that cannot promise that answers #HW_FILE_READONLY from
; HwFileWritable() rather than appending unsafely.
;
; NOT YET IMPLEMENTED ON ANY BOARD. Phase A item 3 (fat.pi4 writes the
; data clusters first and the directory entry's size last, so a power cut
; mid-append leaves a file that is SHORT BUT NOT CORRUPT). Until then this
; answers #SVC_ENOSYS, which is the truth, rather than falling back to a
; read-modify-write that would silently be the O(n-squared) path this slot
; exists to avoid.
Procedure.i SvcFileAppend(*name, src.i, n.i)
  If SvcRequireCap(#CAP_STORAGE, "storage", "this board offers Anvil no medium to read files from") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  If *name = 0 Or src = 0 Or n < 0
    gSvcDetail = "a zero name or source pointer, or a negative length"
    ProcedureReturn #SVC_EARG
  EndIf
  gSvcDetail = "no board in this Anvil implements an all-or-nothing append yet"
  ProcedureReturn #SVC_ENOSYS
EndProcedure

Procedure.i SvcFileLastError()
  ProcedureReturn HwFileLastError()
EndProcedure

; ======================================================================
;  GROUP 16 - FILE HANDLES, base 192. NEW AT 1.4.
;
;  The file group above is one file at a time: SvcFileOpen names it and
;  the next three slots mean "that one". A program that reads a map, an
;  index and a font cannot keep them straight through one name, and
;  closing and reopening by hand is the same bug written three times.
;
;    slot 0  SvcFileHOpen(*name)             -> handle 1..8, or a #SVC_ error
;    slot 1  SvcFileHSize(h)                 -> bytes
;    slot 2  SvcFileHReadAt(h, off, dst, n)  -> bytes read
;    slot 3  SvcFileHClose(h)                -> #SVC_OK
;
;  READ-ONLY. Writing stays with SvcFileWriteAll, which is all-or-nothing
;  and takes a name.
;
;  HOW IT IS BUILT, AND WHAT THAT COSTS. The filesystem underneath still
;  holds ONE open file. A handle is a remembered name and size; a read
;  through a handle that is not the engine's current file closes that
;  file and opens this one first. So the handles are real - eight files,
;  any order - and a read that SWITCHES files pays one directory walk.
;  Runs of reads from the same handle pay nothing. If that walk is ever
;  measured to matter, the cure is an extent kept per handle, behind
;  these same four slots, and no payload changes.
;
;  THE TWO GROUPS SHARE THE ENGINE, SO THEY MUST NOT BE MIXED BLINDLY.
;  SvcFileOpen, SvcFileWriteAll and the directory slots move the engine
;  off whatever handle was current; the handle slots notice (they open
;  again on their next read) but a file opened with SvcFileOpen does NOT
;  survive a handle read. A payload uses one group or the other for
;  reading.
; ======================================================================
#SVC_FILEH_MAX  = 8
#SVC_FILEH_NAME = 256
Global Dim gSvcFhName.a[#SVC_FILEH_MAX * #SVC_FILEH_NAME]
Global Dim gSvcFhUsed.i[#SVC_FILEH_MAX]
Global Dim gSvcFhSize.i[#SVC_FILEH_MAX]

Procedure.i SvcFileHOpen(*name)
  Define h.i, i.i, c.i, size.i
  SvcDoor("SvcFileHOpen")
  If SvcRequireCap(#CAP_STORAGE, "storage", "this board offers Anvil no medium to read files from") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  If *name = 0
    gSvcDetail = "the name pointer was zero"
    ProcedureReturn #SVC_EARG
  EndIf
  h = 0
  For i = #SVC_FILEH_MAX - 1 To 0 Step -1
    If gSvcFhUsed[i] = 0
      h = i + 1
    EndIf
  Next
  If h = 0
    gSvcDetail = "all eight file handles are open; close one first"
    ProcedureReturn #SVC_EBUSY
  EndIf
  i = 0
  c = PeekA(*name)
  While c <> 0 And i < #SVC_FILEH_NAME - 1
    gSvcFhName[(h - 1) * #SVC_FILEH_NAME + i] = c
    i = i + 1
    c = PeekA(*name + i)
  Wend
  If c <> 0
    gSvcDetail = "the file name is longer than 255 bytes"
    ProcedureReturn #SVC_EARG
  EndIf
  gSvcFhName[(h - 1) * #SVC_FILEH_NAME + i] = 0
  HwFileClose()
  gSvcFhCurrent = 0
  If HwFileOpen(@gSvcFhName[(h - 1) * #SVC_FILEH_NAME]) = 0
    gSvcDetail = "the file could not be opened; SvcFileErrText says why"
    ProcedureReturn #SVC_EIO
  EndIf
  size = HwFileSize()
  gSvcFhSize[h - 1] = size
  gSvcFhUsed[h - 1] = 1
  gSvcFhCurrent = h
  ProcedureReturn h
EndProcedure

Procedure.i SvcFileHSize(h.i)
  If h < 1 Or h > #SVC_FILEH_MAX
    gSvcDetail = "not a file handle"
    ProcedureReturn #SVC_EARG
  EndIf
  If gSvcFhUsed[h - 1] = 0
    gSvcDetail = "that file handle is not open"
    ProcedureReturn #SVC_ESTATE
  EndIf
  ProcedureReturn gSvcFhSize[h - 1]
EndProcedure

Procedure.i SvcFileHReadAt(h.i, off.i, dst.i, n.i)
  SvcDoor("SvcFileHReadAt")
  If h < 1 Or h > #SVC_FILEH_MAX Or dst = 0 Or off < 0 Or n < 0
    gSvcDetail = "not a file handle, a zero destination, or a negative offset or count"
    ProcedureReturn #SVC_EARG
  EndIf
  If gSvcFhUsed[h - 1] = 0
    gSvcDetail = "that file handle is not open"
    ProcedureReturn #SVC_ESTATE
  EndIf
  ; The one-file slots and the directory slots clear gSvcFhCurrent when
  ; they move the engine, so a handle read after one of them opens again.
  If gSvcFhCurrent <> h
    HwFileClose()
    gSvcFhCurrent = 0
    If HwFileOpen(@gSvcFhName[(h - 1) * #SVC_FILEH_NAME]) = 0
      gSvcDetail = "the file behind this handle could not be opened again"
      ProcedureReturn #SVC_EIO
    EndIf
    gSvcFhCurrent = h
  EndIf
  ProcedureReturn HwFileReadAt(off, dst, n)
EndProcedure

Procedure.i SvcFileHClose(h.i)
  If h < 1 Or h > #SVC_FILEH_MAX
    gSvcDetail = "not a file handle"
    ProcedureReturn #SVC_EARG
  EndIf
  If gSvcFhUsed[h - 1] = 0
    gSvcDetail = "that file handle is not open"
    ProcedureReturn #SVC_ESTATE
  EndIf
  If gSvcFhCurrent = h
    HwFileClose()
    gSvcFhCurrent = 0
  EndIf
  gSvcFhUsed[h - 1] = 0
  ProcedureReturn #SVC_OK
EndProcedure

; GROUP 16 slots 4 and 5, NEW AT 1.7: A DIRECTORY BY ITS PATH, WITH ITS LONG NAMES.
; The file group's directory slots walk the medium's root in 8.3 names only, so a
; payload could not see what is in 2:/TruckGPS/cache/osm - the folder TruckGPS's
; router reads its speed-limit overlays from, every file of it, as the PC does
; (2026-10-14). The monitor's ls already walks any folder by path; these two are
; that walk, for a payload.
;
;    slot 4  SvcDirHOpen(*path)        -> #SVC_OK, or a #SVC_ error (SvcFileErrText says why)
;    slot 5  SvcDirHNext(*name, cap)   -> 1 a file, 2 a folder, 0 the end, #SVC_EIO the walk broke
;
; The name is the entry's whole name, UTF-8 and NUL-terminated, cut to cap - 1
; bytes. LIKE THE OTHER DIRECTORY SLOTS IT MOVES THE ENGINE: an open handle reads
; again on its next read (gSvcFhCurrent is cleared).
Procedure.i SvcDirHOpen(*path)
  SvcDoor("SvcDirHOpen")
  If SvcRequireCap(#CAP_STORAGE, "storage", "this board offers Anvil no medium to read files from") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  If *path = 0
    gSvcDetail = "the path pointer was zero"
    ProcedureReturn #SVC_EARG
  EndIf
  HwFileClose()
  gSvcFhCurrent = 0
  If HwDirOpen(*path) = 0
    gSvcDetail = "the folder could not be opened; SvcFileErrText says why"
    ProcedureReturn #SVC_EIO
  EndIf
  ProcedureReturn #SVC_OK
EndProcedure

Procedure.i SvcDirHNext(*name, cap.i)
  Define r.i
  SvcDoor("SvcDirHNext")
  If SvcRequireCap(#CAP_STORAGE, "storage", "this board offers Anvil no medium to read files from") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  If *name = 0 Or cap < 2
    gSvcDetail = "a zero name pointer, or room for less than one byte and its end"
    ProcedureReturn #SVC_EARG
  EndIf
  gSvcFhCurrent = 0
  r = HwDirNext()
  If r = 0
    ProcedureReturn 0
  EndIf
  If r < 0
    gSvcDetail = "the folder walk broke; SvcFileErrText says why"
    ProcedureReturn #SVC_EIO
  EndIf
  If HwDirNameUtf8(*name, cap) < 0
    PokeA(*name, 0)
  EndIf
  If HwDirIsDir() <> 0
    ProcedureReturn 2
  EndIf
  ProcedureReturn 1
EndProcedure

; EVERY FILE A PAYLOAD OPENED IS CLOSED WHEN IT IS ENTERED AND AGAIN WHEN IT
; RETURNS - handles and the one-file slot alike. On entry, because a handle
; left by the last payload would be a file this one never opened. On return,
; because the filesystem will not mount another partition while a file is
; open on this one: a payload that came back holding a file on partition 2
; left the monitor unable to list, load from or save to partition 1 until
; something else closed it. Found on the board, build 248.
; A board whose console can use the files beside a program puts away what that has left (gSvcFilesDone).
Procedure SvcFilesNobody()
EndProcedure
Global *gSvcFilesDone = @SvcFilesNobody
Procedure SvcFileHReset()
  Define i.i
  HwFileClose()
  For i = 0 To #SVC_FILEH_MAX - 1
    gSvcFhUsed[i] = 0
  Next
  gSvcFhCurrent = 0
  gSvcFilesDone()                      ; behind them: a handle still up would keep it from another partition
EndProcedure

Procedure.i SvcFileErrText()
  ProcedureReturn HwFileErrorText()
EndProcedure

Procedure.i SvcFileCanList()
  If SvcRequireCap(#CAP_STORAGE, "storage", "this board offers Anvil no medium to read files from") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn HwFileCanList()
EndProcedure

Procedure.i SvcDirOpen()
  SvcDoor("SvcDirOpen")
  If SvcRequireCap(#CAP_STORAGE, "storage", "this board offers Anvil no medium to read files from") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  gSvcFhCurrent = 0
  ProcedureReturn HwDirRewind()
EndProcedure

; Fills eleven raw bytes - eight of base and three of extension,
; space-padded, no dot stored - which is #HW_DIR_NAME_LEN and the shape
; hal.pi4 defines. Returns 1 when a name was written, 0 at the end.
Procedure.i SvcDirNext(*name11)
  SvcDoor("SvcDirNext")
  If SvcRequireCap(#CAP_STORAGE, "storage", "this board offers Anvil no medium to read files from") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  If *name11 = 0
    gSvcDetail = "the name buffer pointer was zero"
    ProcedureReturn #SVC_EARG
  EndIf
  If HwDirNext() = 0
    ProcedureReturn 0
  EndIf
  HwDirName(*name11)
  ProcedureReturn 1
EndProcedure

Procedure.i SvcDirClose()
  ProcedureReturn #SVC_OK
EndProcedure

; ======================================================================
;  GROUP 5 - SETTINGS, base 64
; ======================================================================

; Slot 64. Bytes written into *buf, or negative.
Procedure.i SvcSettingGet(*key, *buf, n.i)
  Define src.i
  Define i.i
  Define c.i
  If SvcAway() <> 0 : ProcedureReturn SvcAsk(64, *key, *buf, n, 0) : EndIf
  If *key = 0 Or *buf = 0 Or n <= 0
    gSvcDetail = "a zero key or buffer pointer, or a length of zero"
    ProcedureReturn #SVC_EARG
  EndIf
  src = SettingsGet(*key)
  If src = 0
    ProcedureReturn 0
  EndIf
  ; COPIED OUT AND NOT HANDED BACK BY POINTER, deliberately. SettingsGet
  ; returns a pointer INTO the store's own table, which a later
  ; SettingsSet moves - so a payload that held it across one write would
  ; be reading whatever landed there afterwards. pmfboot.pi4 copies the
  ; boot file name for exactly this reason and says so.
  i = 0
  While i < (n - 1)
    c = PeekA(src + i)
    If c = 0
      Break
    EndIf
    PokeB(*buf + i, c)
    i = i + 1
  Wend
  PokeB(*buf + i, 0)
  ProcedureReturn i
EndProcedure

; Slot 65. Persist a setting.
;
; IT REFUSES boot.fails AND boot.maxfails, and that refusal is the one
; thing standing between a bad update and a truck that needs a laptop. A
; payload that could clear its own failure counter could defeat the
; reboot-loop guard, and the guard is what turns "the new firmware hangs"
; from a dead board into a prompt that says why. THE PAYLOAD MAY set
; boot.file - that is how firmware update works - and it may clear the
; counter through SvcBootOk() at its own steady state, which is the whole
; point of that being a separate slot.
Procedure.i SvcSettingSet(*key, *val)
  If SvcAway() <> 0 : ProcedureReturn SvcAsk(65, *key, *val, 0, 0) : EndIf
  If *key = 0 Or *val = 0
    gSvcDetail = "a zero key or value pointer"
    ProcedureReturn #SVC_EARG
  EndIf
  If SvcKeyIsGuarded(*key) <> 0
    gSvcDetail = "boot.fails and boot.maxfails are the reboot-loop guard, and a payload that could set them could defeat it; call the boot-ok service at steady state instead. deploy and deploy.deadman are set at the prompt only"
    ProcedureReturn #SVC_EPERM
  EndIf
  If SettingsSet(*key, *val) = 0
    gSvcDetail = "the settings store would not accept the write"
    ProcedureReturn #SVC_EIO
  EndIf
  gSvcDetail = 0
  ProcedureReturn #SVC_OK
EndProcedure

Procedure.i SvcSettingSave()
  If svcSettingsWrite() = 0
    gSvcDetail = "the settings store could not be written to the medium"
    ProcedureReturn #SVC_EIO
  EndIf
  gSvcDetail = 0
  ProcedureReturn #SVC_OK
EndProcedure

Procedure.i SvcSettingDel(*key)
  If SvcAway() <> 0 : ProcedureReturn SvcAsk(67, *key, 0, 0, 0) : EndIf
  If *key = 0
    gSvcDetail = "the key pointer was zero"
    ProcedureReturn #SVC_EARG
  EndIf
  If SvcKeyIsGuarded(*key) <> 0
    gSvcDetail = "boot.fails and boot.maxfails are the reboot-loop guard, and deleting one is the same defeat as setting it. deploy and deploy.deadman are set at the prompt only"
    ProcedureReturn #SVC_EPERM
  EndIf
  If SettingsRemove(*key) = 0
    ; NOT AN ERROR WHEN THE KEY WAS NEVER THERE. Deleting something that
    ; does not exist has already achieved what the caller asked for, and
    ; answering #SVC_EIO would send a payload looking for a medium fault
    ; that is not there - the same distinction #HW_FILE_NOTFOUND exists
    ; to make.
    gSvcDetail = 0
    ProcedureReturn #SVC_OK
  EndIf
  gSvcDetail = 0
  ProcedureReturn #SVC_OK
EndProcedure

; ======================================================================
;  GROUP 6 - NET, base 72. FILLED AT ABI 1.5.
; ----------------------------------------------------------------------
;  THE PREREQUISITE THIS GROUP WAITED FOR HAS LANDED. It stayed empty
;  "until the two IP layers merge into one riding whichever link is up"
;  (ruling 2026-09-02, Anvil todo 119). They have: one IP layer with a row
;  per interface, a route chosen by destination, TCP latched to the
;  interface it connected over, and the radio's lease supplying its own
;  resolver - Anvil/Core/payload_net.pbi's header traces the path a
;  Wi-Fi-only board takes through each of them.
;
;  EVERY SLOT HERE IS NON-BLOCKING, because a payload calls them from a
;  draw loop. Work that takes longer than one call is STARTED by one call
;  and answered by later ones, and the network itself moves only when the
;  payload calls SvcNetService once a frame. The engine, and every rule a
;  payload can observe, is in Anvil/Core/payload_net.pbi; each slot below
;  asks the capability question and calls it.
;
;    72  SvcNetUp()               #SVC_OK a link carries traffic;
;                                 #SVC_EAGAIN one is up and still getting
;                                 an address; #SVC_ESTATE none is up (the
;                                 wired port is stopped while a payload
;                                 runs, so on this board that means the
;                                 radio)
;    73  SvcNetLink()             #HW_LINK_NONE / _WIRED / _WIFI
;    74  SvcNetAddr()             the IPv4 address, or 0
;    75  SvcDnsResolve(*name)     IPv4 (positive), or negative. START AND
;                                 POLL IN ONE SLOT: the first call sends the
;                                 query and answers #SVC_EAGAIN, later
;                                 calls with the same name answer
;                                 #SVC_EAGAIN until the address arrives.
;                                 Another name while one is in flight is
;                                 #SVC_EBUSY. Four answers are remembered
;                                 for five minutes. A dotted quad answers
;                                 at once.
;    76  SvcTcpOpen(ip, port)     a handle 1..4 AT ONCE, or negative; the
;                                 connect proceeds in the background
;    77  SvcTcpSend(h, *b, n)     bytes accepted, 0..n (0 while connecting)
;    78  SvcTcpRecv(h, *b, n)     bytes delivered, 0 = nothing yet
;    79  SvcTcpClose(h)           #SVC_OK; the handle is free at once, the
;                                 orderly close carries on behind it
;    80  SvcTlsOpen(*host, port)  1.6. Fresh positive handle, or negative; the
;                                 name, TCP and the TLS 1.3 handshake run in
;                                 the background. Four connection slots;
;                                 #SVC_EBUSY when full. Refused #SVC_ESTATE
;                                 without a trusted clock or a root store.
;    81  SvcTlsSend(h, *b, n)     plaintext bytes taken, 0..n (0 until open,
;                                 or while the last record is still going)
;    82  SvcTlsRecv(h, *b, n)     plaintext bytes delivered, 0 = nothing yet
;    83  SvcTlsClose(h)           #SVC_OK; close_notify is sent if open
;    84  SvcHttpRequest           SvcUnimplemented - HTTP is the payload's,
;                                 over the TLS slots
;    85  SvcNetService(sliceMs)   NEW. Runs the monitor's own network
;                                 services - the Wi-Fi keepalive and rekey,
;                                 DHCP, NTP, the console, TCP timers - the
;                                 same procedures the prompt runs, then
;                                 drains receive for what is left of
;                                 sliceMs (at most 50). Frames received, or
;                                 #SVC_EARG. CALL IT ONCE A FRAME: nothing
;                                 else services the network while a
;                                 payload runs.
;    86  SvcTcpState(h)           NEW. #SVC_TCP_CONNECTING / _OPEN /
;                                 _PEER_CLOSED, or the negative code the
;                                 connection failed with
;    87  SvcTlsState(h)           1.6. #SVC_TLS_RESOLVING / _CONNECTING /
;                                 _HANDSHAKE / _OPEN / _PEER_CLOSED (1..5),
;                                 or the negative code the connection
;                                 failed with
;
;  WHY 85 AND 86, AND WHY THE DNS POLL IS NOT A THIRD. The brief reserved
;  85..87 "for the one-IP-layer merge"; these two are what the merge turned
;  out to need. A payload that resolves a name asks for the same name
;  again - the name is its own ticket - so polling DNS needs no slot of
;  its own, and 87 stays spare.
;
;  A BAD HANDLE IS REFUSED BY NAME: #SVC_EARG, and SvcErrDetail says
;  whether the number was never a handle (outside 1..4) or is a handle
;  that is not open.
; ======================================================================
#SVC_TCP_CONNECTING  = 1   ; the next hop or the handshake still to answer
#SVC_TCP_OPEN        = 2   ; established; sends are taken
#SVC_TCP_PEER_CLOSED = 3   ; the peer finished sending; its bytes are still
                           ; readable and this end may still send

; BUILT ONLY WHERE THE COMPOSITION INCLUDES THE ENGINE. #CAP_NET is not
; the question: the Pi 3 has an interface and no TCP stack under it. A
; composition that declares #ANVIL_PAYLOAD_NET = 0 compiles none of this,
; and BuildServiceTable leaves 72..95 at SvcUnimplemented there - the
; honest #SVC_ENOSYS, "this monitor has no code for that slot".
; Appended ABI1.15 datagram group. Independent of the TCP/TLS composition.
CompilerIf #CAP_NET = 1
Procedure.i SvcUdpReady()
 gSvcDetail=0
 ProcedureReturn SvcRequireCap(#CAP_NET,"net","this board has no network interface Anvil can reach")
EndProcedure
Procedure.i SvcUdpResult(rc.i)
 If rc<0 : gSvcDetail="UDP operation refused or pending; inspect its result code and socket status" : EndIf
 ProcedureReturn rc
EndProcedure
Procedure.i SvcUdpOpen(family.i,kind.i,port.i)
  If SvcAway() <> 0 : ProcedureReturn SvcAsk(200, family, kind, port, 0) : EndIf
 If SvcUdpReady()=0 : ProcedureReturn #SVC_ENOCAP : EndIf
 ProcedureReturn SvcUdpResult(UdpServiceOpen(family,kind,port))
EndProcedure
Procedure.i SvcUdpSendTo(handle.i,peer.i,data.i,bytes.i)
  If SvcAway() <> 0 : ProcedureReturn SvcAsk(201, handle, peer, data, bytes) : EndIf
 If SvcUdpReady()=0 : ProcedureReturn #SVC_ENOCAP : EndIf
 ProcedureReturn SvcUdpResult(UdpServiceSendTo(handle,peer,data,bytes))
EndProcedure
Procedure.i SvcUdpReceive(handle.i,info.i,data.i,capacity.i)
  If SvcAway() <> 0 : ProcedureReturn SvcAsk(202, handle, info, data, capacity) : EndIf
 If SvcUdpReady()=0 : ProcedureReturn #SVC_ENOCAP : EndIf
 ProcedureReturn SvcUdpResult(UdpServiceReceive(handle,info,data,capacity))
EndProcedure
Procedure.i SvcUdpPeek(handle.i,info.i)
  If SvcAway() <> 0 : ProcedureReturn SvcAsk(203, handle, info, 0, 0) : EndIf
 If SvcUdpReady()=0 : ProcedureReturn #SVC_ENOCAP : EndIf
 ProcedureReturn SvcUdpResult(UdpServicePeek(handle,info))
EndProcedure
Procedure.i SvcUdpStatus(handle.i,status.i)
  If SvcAway() <> 0 : ProcedureReturn SvcAsk(204, handle, status, 0, 0) : EndIf
 If SvcUdpReady()=0 : ProcedureReturn #SVC_ENOCAP : EndIf
 ProcedureReturn SvcUdpResult(UdpServiceStatus(handle,status))
EndProcedure
Procedure.i SvcUdpClose(handle.i)
  If SvcAway() <> 0 : ProcedureReturn SvcAsk(205, handle, 0, 0, 0) : EndIf
 If SvcUdpReady()=0 : ProcedureReturn #SVC_ENOCAP : EndIf
 ProcedureReturn SvcUdpResult(UdpServiceClose(handle))
EndProcedure
Procedure.i SvcUdpService()
 Define before.i
  ; The network's owner is another core and serves it by itself, this program's connections too.
  If SvcAway() <> 0 : gSvcDetail = 0 : ProcedureReturn 0 : EndIf
 If SvcUdpReady()=0 : ProcedureReturn #SVC_ENOCAP : EndIf
 CompilerIf #ANVIL_PAYLOAD_NET = 1
  ProcedureReturn PayNetService(0)
 CompilerElse
  before=LinkRxFrames()
  UartMessageBegin()
  WifiMaintenanceTick()
  NetDhcpTick()
  NtpServiceTick()
  NetConsoleRearm()
  NetConsolePump()
  NetConsoleLlTick()
  UdpServiceAdvance()
  UartMessageEnd()
  ProcedureReturn LinkRxFrames()-before
 CompilerEndIf
EndProcedure
Procedure.i SvcUdpDiscard(handle.i)
  If SvcAway() <> 0 : ProcedureReturn SvcAsk(207, handle, 0, 0, 0) : EndIf
 If SvcUdpReady()=0 : ProcedureReturn #SVC_ENOCAP : EndIf
 ProcedureReturn SvcUdpResult(UdpServiceDiscard(handle))
EndProcedure
CompilerEndIf

CompilerIf #ANVIL_PAYLOAD_NET = 1

Procedure.i SvcNetUp()
  If SvcAway() <> 0 : ProcedureReturn SvcAsk(72, 0, 0, 0, 0) : EndIf
  If SvcRequireCap(#CAP_NET, "net", "this board has no network interface Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn PayNetUp()
EndProcedure

Procedure.i SvcNetLink()
  If SvcAway() <> 0 : ProcedureReturn SvcAsk(73, 0, 0, 0, 0) : EndIf
  If SvcRequireCap(#CAP_NET, "net", "this board has no network interface Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  gSvcDetail = 0
  ProcedureReturn PayNetLink()
EndProcedure

Procedure.i SvcNetAddr()
  If SvcAway() <> 0 : ProcedureReturn SvcAsk(74, 0, 0, 0, 0) : EndIf
  If SvcRequireCap(#CAP_NET, "net", "this board has no network interface Anvil can reach") = 0
    ProcedureReturn 0
  EndIf
  gSvcDetail = 0
  ProcedureReturn PayNetAddr()
EndProcedure

Procedure.i SvcDnsResolve(*name)
  If SvcAway() <> 0 : ProcedureReturn SvcAsk(75, *name, 0, 0, 0) : EndIf
  If SvcRequireCap(#CAP_NET, "net", "this board has no network interface Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn PayNetDnsResolve(*name)
EndProcedure

Procedure.i SvcTcpOpen(ip.i, port.i)
  If SvcAway() <> 0 : ProcedureReturn SvcAsk(76, ip, port, 0, 0) : EndIf
  If SvcRequireCap(#CAP_NET, "net", "this board has no network interface Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn PayNetTcpOpen(ip, port)
EndProcedure

; Slot88, ABI1.11: destination is 16 network-order bytes, copied on open.
; Uses the existing TCP handle state/send/receive/close services.
Procedure.i SvcTcpOpen6(destination.i,port.i)
  If SvcAway() <> 0 : ProcedureReturn SvcAsk(88, destination, port, 0, 0) : EndIf
  If SvcRequireCap(#CAP_NET,"net","this board has no network interface Anvil can reach")=0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn PayNetTcpOpen6(destination,port)
EndProcedure

Procedure.i SvcDnsResolve6(name.i,destination.i)
  If SvcAway() <> 0 : ProcedureReturn SvcAsk(89, name, destination, 0, 0) : EndIf
  If SvcRequireCap(#CAP_NET,"net","this board has no network interface Anvil can reach")=0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn PayNetDnsResolve6(name,destination)
EndProcedure

Procedure.i SvcTcpSend(h.i, *b, n.i)
  If SvcAway() <> 0 : ProcedureReturn SvcAsk(77, h, *b, n, 0) : EndIf
  If SvcRequireCap(#CAP_NET, "net", "this board has no network interface Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn PayNetTcpSend(h, *b, n)
EndProcedure

Procedure.i SvcTcpRecv(h.i, *b, n.i)
  If SvcAway() <> 0 : ProcedureReturn SvcAsk(78, h, *b, n, 0) : EndIf
  If SvcRequireCap(#CAP_NET, "net", "this board has no network interface Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn PayNetTcpRecv(h, *b, n)
EndProcedure

Procedure.i SvcTcpClose(h.i)
  If SvcAway() <> 0 : ProcedureReturn SvcAsk(79, h, 0, 0, 0) : EndIf
  If SvcRequireCap(#CAP_NET, "net", "this board has no network interface Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn PayNetTcpClose(h)
EndProcedure

Procedure.i SvcNetService(sliceMs.i)
  ; The network's owner is another core and serves it by itself, this program's connections too.
  If SvcAway() <> 0 : gSvcDetail = 0 : ProcedureReturn 0 : EndIf
  If SvcRequireCap(#CAP_NET, "net", "this board has no network interface Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn PayNetService(sliceMs)
EndProcedure

Procedure.i SvcTcpState(h.i)
  If SvcAway() <> 0 : ProcedureReturn SvcAsk(86, h, 0, 0, 0) : EndIf
  If SvcRequireCap(#CAP_NET, "net", "this board has no network interface Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn PayNetTcpState(h)
EndProcedure

; ---- TLS, 80..83 and 87 (1.6). Anvil/Core/tls_client.pbi is the engine:
; HTTPS to any server whose chain reaches a root in the store on the stick
; (Anvil/Core/tls_roots.pbi), verified always - chain, signatures, the
; host name, the dates against a trusted clock. Four serialized connection slots.
; Nothing waits: Open answers at once and the name, TCP and the handshake
; advance in SvcNetService and every TLS slot.
Procedure.i SvcTlsOpen(*host, port.i)
  ; TLS works on one core only: its arithmetic runs in slices behind this core's timer, and the root
  ; certificates come from the boot medium, which is this core's. So the network comes home first.
  If SvcHome("a TLS connection") = 0
    gSvcDetail = "the monitor's network is on another core and would not come back for a TLS connection"
    ProcedureReturn #SVC_EBUSY
  EndIf
  If SvcRequireCap(#CAP_NET, "net", "this board has no network interface Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn TlsClientOpen(*host, port)
EndProcedure

Procedure.i SvcTlsSend(h.i, *b, n.i)
  If SvcRequireCap(#CAP_NET, "net", "this board has no network interface Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn TlsClientSend(h, *b, n)
EndProcedure

Procedure.i SvcTlsRecv(h.i, *b, n.i)
  If SvcRequireCap(#CAP_NET, "net", "this board has no network interface Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn TlsClientRecv(h, *b, n)
EndProcedure

Procedure.i SvcTlsClose(h.i)
  If SvcRequireCap(#CAP_NET, "net", "this board has no network interface Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn TlsClientClose(h)
EndProcedure

Procedure.i SvcTlsState(h.i)
  If SvcRequireCap(#CAP_NET, "net", "this board has no network interface Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn TlsClientState(h)
EndProcedure

 ; ABI 1.14, reserved network slot 92. Existing signatures do not change.
Procedure.i SvcTlsDrain(h.i)
  If SvcRequireCap(#CAP_NET, "net", "this board has no network interface Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn TlsClientDrain(h)
EndProcedure

; ABI 1.13, reserved network slots 90/91. No existing slot moves.
Procedure.i SvcTlsOpenAlpn(host.i,port.i,protocols.i,bytes.i)
  Define i.i,terminated.i
  ; TLS works on one core only: its arithmetic runs in slices behind this core's timer, and the root
  ; certificates come from the boot medium, which is this core's. So the network comes home first.
  If SvcHome("a TLS connection") = 0
    gSvcDetail = "the monitor's network is on another core and would not come back for a TLS connection"
    ProcedureReturn #SVC_EBUSY
  EndIf
  If SvcRequireCap(#CAP_NET,"net","this board has no network interface Anvil can reach")=0 : ProcedureReturn #SVC_ENOCAP : EndIf
  If bytes<0 Or bytes>256 : ProcedureReturn #SVC_EARG : EndIf
  If bytes>0
    If protocols=0 Or InPayload(protocols,protocols+bytes-1)=0 : ProcedureReturn #SVC_EARG : EndIf
  EndIf
  terminated=0
  For i=0 To 255
    If host=0 Or InPayload(host+i,host+i)=0 : ProcedureReturn #SVC_EARG : EndIf
    If PeekA(host+i)=0 : terminated=1 : Break : EndIf
  Next
  If terminated=0 : ProcedureReturn #SVC_EARG : EndIf
  ProcedureReturn TlsClientOpenAlpn(host,port,protocols,bytes)
EndProcedure

Procedure.i SvcTlsAlpn(h.i,destination.i,capacity.i)
  If SvcRequireCap(#CAP_NET,"net","this board has no network interface Anvil can reach")=0 : ProcedureReturn #SVC_ENOCAP : EndIf
  If capacity<0 Or capacity>256 : ProcedureReturn #SVC_EARG : EndIf
  If capacity>0
    If destination=0 Or InPayload(destination,destination+capacity-1)=0 : ProcedureReturn #SVC_EARG : EndIf
  EndIf
  ProcedureReturn TlsClientAlpn(h,destination,capacity)
EndProcedure


CompilerEndIf

; ======================================================================
;  GROUP 7 - USB, base 96
;
;  A straight re-export of HwUsb*, speaking the same #HW_USB_* vocabulary.
;  hal.pi4 is the authority for the contract and it is not repeated here;
;  what IS here is the slot numbering, which is frozen.
; ======================================================================
Procedure.i SvcUsbEnumerate()
  If SvcRequireCap(#CAP_USB, "usb", "this board exposes no USB host to Anvil") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  CompilerIf #CAP_USB = 1
  ProcedureReturn HwUsbEnumerate()
  CompilerEndIf
EndProcedure

Procedure.i SvcUsbDevCount()
  If SvcRequireCap(#CAP_USB, "usb", "this board exposes no USB host to Anvil") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  CompilerIf #CAP_USB = 1
  ProcedureReturn HwUsbTree()
  CompilerEndIf
EndProcedure

Procedure.i SvcUsbDevKind(i.i)
  If SvcRequireCap(#CAP_USB, "usb", "this board exposes no USB host to Anvil") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  CompilerIf #CAP_USB = 1
  ProcedureReturn HwUsbDevKind(i)
  CompilerEndIf
EndProcedure

Procedure.i SvcUsbStorageReady()
  If SvcRequireCap(#CAP_USB, "usb", "this board exposes no USB host to Anvil") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  CompilerIf #CAP_USB = 1
  ProcedureReturn HwUsbStorageReady()
  CompilerEndIf
EndProcedure

Procedure.i SvcUsbReadBlock(lba.i, *buf)
  If SvcRequireCap(#CAP_USB, "usb", "this board exposes no USB host to Anvil") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  CompilerIf #CAP_USB = 1
  If *buf = 0 Or lba < 0
    gSvcDetail = "a zero buffer pointer or a negative block address"
    ProcedureReturn #SVC_EARG
  EndIf
  ProcedureReturn HwUsbReadBlock(lba, *buf)
  CompilerEndIf
EndProcedure

; Slot 100. WRITING A BLOCK. Reading one exists and writing one does not;
; 49 CFR 395 Appendix A's roadside transfer to an officer's stick requires
; it. NOT YET IMPLEMENTED: HwUsbWriteBlock does not exist in the HwUsb*
; seam, and adding it is Anvil work outside Phase A item 1. Answering
; #SVC_ENOSYS is the truth; answering #SVC_OK and doing nothing would be
; the failure this whole error convention exists to prevent.
Procedure.i SvcUsbWriteBlock(lba.i, *buf)
  If SvcRequireCap(#CAP_USB, "usb", "this board exposes no USB host to Anvil") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  CompilerIf #CAP_USB = 1
  gSvcDetail = "no board in this Anvil can write a raw block to a mass-storage device yet"
  ProcedureReturn #SVC_ENOSYS
  CompilerEndIf
EndProcedure

; ======================================================================
;  GROUP 8 - GPIO, base 108. A straight re-export of HwGpio*.
; ======================================================================
Procedure.i SvcGpioCount()
  If SvcRequireCap(#CAP_GPIO, "gpio", "this board exposes no general-purpose I/O pins to Anvil") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  CompilerIf #CAP_GPIO = 1
  ProcedureReturn HwGpioCount()
  CompilerEndIf
EndProcedure

Procedure.i SvcGpioModeGet(pin.i)
  If SvcRequireCap(#CAP_GPIO, "gpio", "this board exposes no general-purpose I/O pins to Anvil") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  CompilerIf #CAP_GPIO = 1
  ProcedureReturn HwGpioModeGet(pin)
  CompilerEndIf
EndProcedure

Procedure.i SvcGpioLevelGet(pin.i)
  If SvcRequireCap(#CAP_GPIO, "gpio", "this board exposes no general-purpose I/O pins to Anvil") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  CompilerIf #CAP_GPIO = 1
  ProcedureReturn HwGpioLevelGet(pin)
  CompilerEndIf
EndProcedure

Procedure.i SvcGpioPullGet(pin.i)
  If SvcRequireCap(#CAP_GPIO, "gpio", "this board exposes no general-purpose I/O pins to Anvil") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  CompilerIf #CAP_GPIO = 1
  ProcedureReturn HwGpioPullGet(pin)
  CompilerEndIf
EndProcedure

Procedure.i SvcGpioMode(pin.i, mode.i)
  If SvcRequireCap(#CAP_GPIO, "gpio", "this board exposes no general-purpose I/O pins to Anvil") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  CompilerIf #CAP_GPIO = 1
  ProcedureReturn HwGpioMode(pin, mode)
  CompilerEndIf
EndProcedure

Procedure.i SvcGpioWrite(pin.i, level.i)
  If SvcRequireCap(#CAP_GPIO, "gpio", "this board exposes no general-purpose I/O pins to Anvil") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  CompilerIf #CAP_GPIO = 1
  ProcedureReturn HwGpioWrite(pin, level)
  CompilerEndIf
EndProcedure

; ======================================================================
;  GROUP 9 - I2C, base 116. A straight re-export of HwI2c*.
;
;  THESE SLOTS RETURN #HW_I2C_* CODES, WHICH ARE NEGATIVE, AND #SVC_ENOCAP
;  WHEN THE BOARD HAS NO BUS. That is the collision the -100 range exists
;  to make impossible - see the error-convention block at the top of this
;  file. Do not re-number either set.
; ======================================================================
Procedure.i SvcI2cDefaultBus()
  If SvcRequireCap(#CAP_I2C, "i2c", "this board exposes no I2C bus to Anvil") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  CompilerIf #CAP_I2C = 1
  ProcedureReturn HwI2cDefaultBus()
  CompilerEndIf
EndProcedure

Procedure.i SvcI2cUp(bus.i)
  If SvcRequireCap(#CAP_I2C, "i2c", "this board exposes no I2C bus to Anvil") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  CompilerIf #CAP_I2C = 1
  ProcedureReturn HwI2cUp(bus)
  CompilerEndIf
EndProcedure

Procedure.i SvcI2cProbe(bus.i, addr.i)
  If SvcRequireCap(#CAP_I2C, "i2c", "this board exposes no I2C bus to Anvil") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  CompilerIf #CAP_I2C = 1
  ProcedureReturn HwI2cProbe(bus, addr)
  CompilerEndIf
EndProcedure

Procedure.i SvcI2cRead(bus.i, addr.i, *buf, n.i)
  If SvcRequireCap(#CAP_I2C, "i2c", "this board exposes no I2C bus to Anvil") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  CompilerIf #CAP_I2C = 1
  ProcedureReturn HwI2cRead(bus, addr, *buf, n)
  CompilerEndIf
EndProcedure

Procedure.i SvcI2cWrite(bus.i, addr.i, *buf, n.i)
  If SvcRequireCap(#CAP_I2C, "i2c", "this board exposes no I2C bus to Anvil") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  CompilerIf #CAP_I2C = 1
  ProcedureReturn HwI2cWrite(bus, addr, *buf, n)
  CompilerEndIf
EndProcedure

Procedure.i SvcI2cSetSpeed(bus.i, hz.i)
  If SvcRequireCap(#CAP_I2C, "i2c", "this board exposes no I2C bus to Anvil") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  CompilerIf #CAP_I2C = 1
  ProcedureReturn HwI2cSetSpeed(bus, hz)
  CompilerEndIf
EndProcedure

Procedure.i SvcI2cGetSpeed(bus.i)
  If SvcRequireCap(#CAP_I2C, "i2c", "this board exposes no I2C bus to Anvil") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  CompilerIf #CAP_I2C = 1
  ProcedureReturn HwI2cGetSpeed(bus)
  CompilerEndIf
EndProcedure

Procedure.i SvcI2cPin(bus.i, which.i)
  If SvcRequireCap(#CAP_I2C, "i2c", "this board exposes no I2C bus to Anvil") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  CompilerIf #CAP_I2C = 1
  ProcedureReturn HwI2cPin(bus, which)
  CompilerEndIf
EndProcedure

; ======================================================================
;  GROUP 10 - SPI, base 128
;
;  THE TRANSPORT NOTHING IN THIS TREE HAS. There is no SPI library at all,
;  and the seam stays in Phase A after the 2026-09-04 ruling because LoRa
;  is a module on SPI and LoRa is the vehicle link's second transport.
;  Documented in hal.pbi. A board with #CAP_SPI = 1 (the Pi 5) answers
;  from its HwSpi* backend; every other board compiles the lines it
;  always had - the CompilerIf is on the capability, not on a chip.
; ======================================================================
Procedure.i SvcSpiUp(bus.i, hz.i, mode.i)
  If SvcRequireCap(#CAP_SPI, "spi", "this board exposes no SPI bus to Anvil") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  CompilerIf #CAP_SPI = 1
  ProcedureReturn HwSpiUp(bus, hz, mode)
  CompilerElse
  ProcedureReturn #SVC_ENOSYS
  CompilerEndIf
EndProcedure

Procedure.i SvcSpiSetSpeed(bus.i, hz.i)
  If SvcRequireCap(#CAP_SPI, "spi", "this board exposes no SPI bus to Anvil") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  CompilerIf #CAP_SPI = 1
  ProcedureReturn HwSpiSetSpeed(bus, hz)
  CompilerElse
  ProcedureReturn #SVC_ENOSYS
  CompilerEndIf
EndProcedure

Procedure.i SvcSpiGetSpeed(bus.i)
  If SvcRequireCap(#CAP_SPI, "spi", "this board exposes no SPI bus to Anvil") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  CompilerIf #CAP_SPI = 1
  ProcedureReturn HwSpiGetSpeed(bus)
  CompilerElse
  ProcedureReturn #SVC_ENOSYS
  CompilerEndIf
EndProcedure

; ONE FULL-DUPLEX TRANSFER WITH CS ASSERTED FOR THE WHOLE OF IT, and one
; call, deliberately: a register read that is command-then-data in a
; single CS assertion reads garbage on some parts and works on others if
; the seam drops CS between them.
Procedure.i SvcSpiXfer(bus.i, cs.i, *tx, *rx, n.i)
  If SvcRequireCap(#CAP_SPI, "spi", "this board exposes no SPI bus to Anvil") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  CompilerIf #CAP_SPI = 1
  ProcedureReturn HwSpiXfer(bus, cs, *tx, *rx, n)
  CompilerElse
  ProcedureReturn #SVC_ENOSYS
  CompilerEndIf
EndProcedure

Procedure.i SvcSpiPin(bus.i, which.i)
  If SvcRequireCap(#CAP_SPI, "spi", "this board exposes no SPI bus to Anvil") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  CompilerIf #CAP_SPI = 1
  ProcedureReturn HwSpiPin(bus, which)
  CompilerElse
  ProcedureReturn #SVC_ENOSYS
  CompilerEndIf
EndProcedure

; ======================================================================
;  GROUP 11 - UART, base 136
;
;  THE CONSOLE UART IS ANVIL'S AND IS NOT THIS. This is the other port,
;  for the GNSS receiver. Every read and every write is NON-BLOCKING,
;  always: a blocking read in a cooperative single-stack scheduler is a
;  hang, and the payload's own loop is that scheduler.
; ======================================================================
Procedure.i SvcUartCount()
  If SvcRequireCap(#CAP_UART, "uart", "this board exposes no spare serial port to Anvil") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn #SVC_ENOSYS
EndProcedure

Procedure.i SvcUartOpen(n.i, baud.i)
  If SvcRequireCap(#CAP_UART, "uart", "this board exposes no spare serial port to Anvil") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn #SVC_ENOSYS
EndProcedure

Procedure.i SvcUartRead(n.i, *b, len.i)
  If SvcRequireCap(#CAP_UART, "uart", "this board exposes no spare serial port to Anvil") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn #SVC_ENOSYS
EndProcedure

Procedure.i SvcUartWrite(n.i, *b, len.i)
  If SvcRequireCap(#CAP_UART, "uart", "this board exposes no spare serial port to Anvil") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn #SVC_ENOSYS
EndProcedure

; THE NUMBER THAT PROVES A GNSS RECEIVER IS NOT OVERRUNNING A FIFO RATHER
; THAN ASSUMING IT.
Procedure.i SvcUartRxOverrun(n.i)
  If SvcRequireCap(#CAP_UART, "uart", "this board exposes no spare serial port to Anvil") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn #SVC_ENOSYS
EndProcedure

Procedure.i SvcUartClose(n.i)
  If SvcRequireCap(#CAP_UART, "uart", "this board exposes no spare serial port to Anvil") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn #SVC_ENOSYS
EndProcedure

; ======================================================================
;  GROUP 12 - VEHICLE LINK, base 144
;
;  THE DECISION, 2026-09-04 evening: "hardy itself will not hook to the
;  engine port, there will be a device that hooks to that port which
;  communicates with hardy over wifi or lora". THIS GROUP WAS CAN UNTIL
;  THAT RULING. Hardy has no CAN transceiver, no J1939 stack and no
;  MCP2518FD; what it has is a radio link to a second unit that has all
;  three.
;
;  The seam is NOT a transport. It is the engine-data stream PLUS the
;  health of the path it arrives over, because for compliance those two
;  are inseparable: an odometer reading is only as good as the knowledge
;  of how old it is and which of the two hops was broken when it stopped
;  arriving.
;
;  THE TWO LOSS STATES ARE THE PART THAT IS A REQUIREMENT AND NOT A
;  CONVENIENCE. 49 CFR 395 Appendix A 4.3.1.1 makes more than thirty
;  minutes of lost ECM connectivity, aggregated over twenty-four hours, a
;  malfunction. With one box that was one measurement. With two boxes
;  there are two hops and they fail independently, so:
;
;    #HW_VEH_LOSS_ENGINE  THE UNIT LOST THE ENGINE. The radio is fine and
;                         the unit is telling us its own ECM connection is
;                         down. We know this POSITIVELY, from the unit.
;    #HW_VEH_LOSS_UNIT    HARDY LOST THE UNIT. The radio is down and we
;                         therefore DO NOT KNOW whether the engine is
;                         connected. This is not "engine present" and it
;                         is not "engine absent" - it is no measurement.
;
;  Both count toward 4.3.1.1 and they are recorded SEPARATELY, because
;  they have different causes and different fixes: the first is a
;  diagnostic-connector or J1939 fault in the truck, the second is a
;  radio, power or pairing fault. Collapsing them would produce a log that
;  cannot tell a mechanic which box to look at, and would let a Hardy that
;  has merely lost its radio report confidently about an engine it cannot
;  reach.
;
;  No board declares #CAP_VEHLINK yet, so every slot here answers
;  #SVC_ENOCAP over real code. hw_veh.pi4 is Phase A item 2a.
; ======================================================================
Procedure.i SvcVehUp()
  If SvcRequireCap(#CAP_VEHLINK, "vehicle link", "this board has no link to an engine-port unit that Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn #SVC_ENOSYS
EndProcedure

Procedure.i SvcVehDown()
  If SvcRequireCap(#CAP_VEHLINK, "vehicle link", "this board has no link to an engine-port unit that Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn #SVC_ENOSYS
EndProcedure

Procedure.i SvcVehState()
  If SvcRequireCap(#CAP_VEHLINK, "vehicle link", "this board has no link to an engine-port unit that Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn #HW_VEH_DOWN
EndProcedure

Procedure.i SvcVehTransport()
  If SvcRequireCap(#CAP_VEHLINK, "vehicle link", "this board has no link to an engine-port unit that Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn #HW_VEH_XPORT_NONE
EndProcedure

Procedure.i SvcVehPoll()
  If SvcRequireCap(#CAP_VEHLINK, "vehicle link", "this board has no link to an engine-port unit that Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn #SVC_ENOSYS
EndProcedure

Procedure.i SvcVehData(*rec)
  If SvcRequireCap(#CAP_VEHLINK, "vehicle link", "this board has no link to an engine-port unit that Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn #SVC_ENOSYS
EndProcedure

Procedure.i SvcVehLastHeardMs()
  If SvcRequireCap(#CAP_VEHLINK, "vehicle link", "this board has no link to an engine-port unit that Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn -1
EndProcedure

Procedure.i SvcVehLossState()
  If SvcRequireCap(#CAP_VEHLINK, "vehicle link", "this board has no link to an engine-port unit that Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ; NO LINK MEANS WE LOST THE UNIT, and that is the honest answer rather
  ; than _NONE. A board that cannot reach a unit has not established that
  ; the engine is fine; it has established nothing.
  ProcedureReturn #HW_VEH_LOSS_UNIT
EndProcedure

Procedure.i SvcVehEngineLostMs()
  If SvcRequireCap(#CAP_VEHLINK, "vehicle link", "this board has no link to an engine-port unit that Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ; -2, NOT A DURATION AND NOT -1. We cannot say, because we cannot hear
  ; the unit. A payload that treated this as a number would aggregate a
  ; made-up figure into a malfunction the regulation defines by duration.
  ProcedureReturn -2
EndProcedure

Procedure.i SvcVehDiag(which.i)
  If SvcRequireCap(#CAP_VEHLINK, "vehicle link", "this board has no link to an engine-port unit that Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  ProcedureReturn -1
EndProcedure

; READ AGAINST THE PAIRED IDENTITY IN THE SETTINGS STORE. A Hardy talking
; to the wrong truck's unit is a compliance failure that looks exactly
; like a working system, which is why the identity is a service and not an
; assumption.
Procedure.i SvcVehUnitId()
  If SvcRequireCap(#CAP_VEHLINK, "vehicle link", "this board has no link to an engine-port unit that Anvil can reach") = 0
    ProcedureReturn 0
  EndIf
  ProcedureReturn 0
EndProcedure

; ======================================================================
;  GROUP 13 - GNSS, base 156
;
;  WHERE THE TRUCK IS, AND HOW MUCH TO TRUST IT. The fix record carries
;  the receiver's own horizontal accuracy estimate, which is the field
;  that makes 4.3.1.6(c) CHECKABLE RATHER THAN ASSUMED: a fix whose
;  reported accuracy is worse than half a mile is not a valid measurement
;  for the regulation's purposes and the ELD must treat it as no fix.
;
;  GNSS SPEED IS RECORDED AND NEVER USED FOR THE DRIVING DECISION -
;  4.3.1.2(b) requires speed from the ECM, and GNSS speed at a standstill
;  is noise, which is precisely how phantom driving events are made.
;
;  THE PI 4 AND 5 DECLARE #CAP_GNSS (2026-10-14): Board/hw_gnss.pi4 over
;  Anvil/Services/gnss.pbi - a receiver on USB, framed and decoded the way the
;  GNSS Bridge Pico does it. A board that does not declare it keeps the
;  refusals below, unchanged.
;
;  SvcGnssUp()      opens the receiver (USB). #SVC_OK, or #SVC_EIO with the
;                   reason in SvcErrDetail (the whole sentence).
;  SvcGnssPoll()    reads what has arrived and decodes it; NEVER WAITS. 1 a
;                   new fix landed, 0 not, negative an error. Call it every
;                   pass of the payload's loop.
;  SvcGnssFix(*fix) the 64-byte record, laid out in gnss.pbi; answers the
;                   quality (#HW_GNSS_*). Always fills.
; ======================================================================
; A receiver on USB is this core's; one on the network reads a socket and its own framer
; in one piece, so the network comes home for it (SvcHome). 1 when it may go on.
Procedure.i svcGnssHome()
  Define *v
  If SvcAway() = 0 : ProcedureReturn 1 : EndIf
  *v = SettingsGet("gnss.source")
  If *v = 0 : ProcedureReturn 1 : EndIf
  If (PeekA(*v) | 32) <> 110 : ProcedureReturn 1 : EndIf       ; n, network
  If SvcHome("a satellite receiver on the network") <> 0 : ProcedureReturn 1 : EndIf
  gSvcDetail = "the monitor's network is on another core and would not come back for the receiver"
  ProcedureReturn 0
EndProcedure

Procedure.i SvcGnssUp()
  If SvcRequireCap(#CAP_GNSS, "gnss", "this board has no satellite receiver Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  CompilerIf #CAP_GNSS = 1
  If svcGnssHome() = 0 : ProcedureReturn #SVC_EBUSY : EndIf
  If HwGnssUp() = 0
    gSvcDetail = HwGnssErrText()
    ProcedureReturn #SVC_EIO
  EndIf
  gSvcDetail = 0
  ProcedureReturn #SVC_OK
  CompilerElse
  ProcedureReturn #SVC_ENOSYS
  CompilerEndIf
EndProcedure

Procedure.i SvcGnssPoll()
  If SvcRequireCap(#CAP_GNSS, "gnss", "this board has no satellite receiver Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  CompilerIf #CAP_GNSS = 1
  If svcGnssHome() = 0 : ProcedureReturn #SVC_EBUSY : EndIf
  ProcedureReturn HwGnssPoll()
  CompilerElse
  ProcedureReturn #SVC_ENOSYS
  CompilerEndIf
EndProcedure

Procedure.i SvcGnssFix(*fix)
  If SvcRequireCap(#CAP_GNSS, "gnss", "this board has no satellite receiver Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  CompilerIf #CAP_GNSS = 1
  ProcedureReturn HwGnssFix(*fix)
  CompilerElse
  ProcedureReturn #SVC_ENOSYS
  CompilerEndIf
EndProcedure

Procedure.i SvcGnssAgeMs()
  If SvcRequireCap(#CAP_GNSS, "gnss", "this board has no satellite receiver Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  CompilerIf #CAP_GNSS = 1
  ProcedureReturn HwGnssAgeMs()
  CompilerElse
  ProcedureReturn -1
  CompilerEndIf
EndProcedure

Procedure.i SvcGnssPpsTicks()
  If SvcRequireCap(#CAP_GNSS, "gnss", "this board has no satellite receiver Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  CompilerIf #CAP_GNSS = 1
  ProcedureReturn HwGnssPpsTicks()
  CompilerElse
  ProcedureReturn -1
  CompilerEndIf
EndProcedure

Procedure.i SvcGnssSatsUsed()
  If SvcRequireCap(#CAP_GNSS, "gnss", "this board has no satellite receiver Anvil can reach") = 0
    ProcedureReturn #SVC_ENOCAP
  EndIf
  CompilerIf #CAP_GNSS = 1
  ProcedureReturn HwGnssSatsUsed()
  CompilerElse
  ProcedureReturn 0
  CompilerEndIf
EndProcedure

Procedure.i SvcGnssErrText()
  CompilerIf #CAP_GNSS = 1
  ProcedureReturn HwGnssErrText()
  CompilerElse
  ProcedureReturn "this board has no satellite receiver Anvil can reach, so there is no fix and no age to report"
  CompilerEndIf
EndProcedure

; ======================================================================
;  GROUP 14 - CRYPTO AND ENTROPY, base 168
;
;  SHA-256 IS ANVIL CORE and every board has it - it is what proves a
;  container's image before the machine changes hands. The rest of this
;  group is board-supplied and is compiled only where the board declares
;  it; on a board without it the slots keep pointing at SvcUnimplemented
;  and answer #SVC_ENOSYS.
; ======================================================================
Procedure.i SvcSha256(*in, n.i, *out32)
  If SvcAway() <> 0 : ProcedureReturn SvcAsk(168, *in, n, *out32, 0) : EndIf
  If *in = 0 Or *out32 = 0 Or n < 0
    gSvcDetail = "a zero input or output pointer, or a negative length"
    ProcedureReturn #SVC_EARG
  EndIf
  Sha256Begin()
  Sha256Update(*in, n)
  Sha256End(*out32)
  ProcedureReturn #SVC_OK
EndProcedure

 ; ABI1.10 fills the reserved entropy slots. Providers remain board-owned.
Procedure.i svcRandomFill(dst.i,n.i)
  Define rc.i
  rc=RandomServiceBytes(dst,n)
  If rc<0 : gSvcDetail="random bytes unavailable, invalid request, or entropy provider failure" : EndIf
  ProcedureReturn rc
EndProcedure
; Where the bytes may go is asked on the program's own core, before the request is handed over: the
; owner fills a buffer of the monitor's.
Procedure.i SvcRandom(dst.i,n.i)
  If randomServiceBound<>0
    If dst<=0 Or n<1 Or n>#RANDOM_SERVICE_MAX Or dst>$7FFFFFFFFFFFFFFF-n : ProcedureReturn #SVC_EARG : EndIf
    If InPayload(dst,dst+n-1)=0 : ProcedureReturn #SVC_EARG : EndIf
  EndIf
  If SvcAway() <> 0 : ProcedureReturn SvcAsk(175, dst, n, 0, 0) : EndIf
  ProcedureReturn svcRandomFill(dst,n)
EndProcedure
Procedure.i SvcRandomReady()
  Define rc.i
  If SvcAway() <> 0 : ProcedureReturn SvcAsk(176, 0, 0, 0, 0) : EndIf
  rc=RandomServiceReady()
  If rc<0 : gSvcDetail="no usable resident entropy provider" : EndIf
  ProcedureReturn rc
EndProcedure

; ----------------------------------------------------------------------
;  THE SLOT INSTALLER.
;
;  BuildServiceTable() fills the header and all #SVC_SLOT_COUNT pointers
;  (192 at 1.3, 184 before it). Called by
;  PmfEnter() in Anvil/Core/pmfboot.pbi immediately before the jump, for a
;  container that declared #PMF_FLAG_WANTS_SERVICES, and nowhere else.
;
;  EVERY SLOT IS FILLED, and the empty ones are filled with
;  @SvcUnimplemented rather than left as the BSS zero. A null slot is a
;  branch to address 0 the first time an over-new payload reaches for it,
;  and a board that stops with nothing on the wire is exactly the outcome
;  this whole error convention exists to avoid. tools/a64/a64_abi_check.py
;  asserts that no slot is null and that every reserved slot is
;  @SvcUnimplemented specifically - not merely non-null, because a slot
;  filled with the wrong procedure passes a null check and returns
;  nonsense.
;
;  IT IS IDEMPOTENT. A second container in the same session refills the
;  table rather than accumulating anything.
;
;  THE SPARES ARE FILLED FIRST AND THE REAL SLOTS WRITTEN OVER THEM, in
;  that order, so that adding a service later is one line and cannot
;  leave a hole. The alternative - listing every spare index by hand -
;  is a list that goes stale the first time a group grows.
; ----------------------------------------------------------------------
Procedure BuildServiceTable()
  Define i.i

  gSvcTab[0] = #SVC_MAGIC | (#SVC_ABI_MAJOR << 32)
  gSvcTab[1] = #SVC_ABI_MINOR | (#SVC_SLOT_COUNT << 32)

  i = 0
  While i < #SVC_SLOT_COUNT
    gSvcTab[#SVC_HDR_WORDS + i] = @SvcUnimplemented
    i = i + 1
  Wend

  ; --- core and lifecycle, base 0 ------------------------------------
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CORE +  0] = @SvcAbiMajor
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CORE +  1] = @SvcAbiMinor
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CORE +  2] = @SvcBoardId
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CORE +  3] = @SvcBoardName
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CORE +  4] = @SvcCapGet
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CORE +  5] = @SvcRequireCap
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CORE +  6] = @SvcPet
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CORE +  7] = @SvcBootOk
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CORE +  8] = @SvcReturn
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CORE +  9] = @SvcReboot
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CORE + 10] = @SvcMmuState
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CORE + 11] = @SvcUptimeUs
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CORE + 12] = @SvcErrText
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CORE + 13] = @SvcErrDetail
  ; 14 and 15 are the module half, new at 1.1. #SVC_SEAM_SLOT_FILL and
  ; #SVC_SEAM_SLOT_GET in Anvil/Hal/seams.pbi are the SAME two numbers,
  ; published to module authors who cannot see this file; a module reads
  ; the pointer out of the table at that index and calls it.
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CORE + #SVC_SEAM_SLOT_FILL] = @SvcSeamFill
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CORE + #SVC_SEAM_SLOT_GET]  = @SvcSeamGet

  ; --- clock, base 16 -------------------------------------------------
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CLOCK + 0] = @SvcTicks
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CLOCK + 1] = @SvcUtc
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CLOCK + 2] = @SvcClockProvenance
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CLOCK + 3] = @SvcClockUncertaintyMs
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CLOCK + 4] = @SvcUtcLastSyncTicks

  ; --- console, base 24 -----------------------------------------------
  CompilerIf #CAP_CONSOLE = 1
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CONSOLE +  0] = @SvcScreenWidth
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CONSOLE +  1] = @SvcScreenHeight
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CONSOLE +  2] = @SvcScreenTier
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CONSOLE +  3] = @SvcFrameBegin
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CONSOLE +  4] = @SvcFrameEnd
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CONSOLE +  5] = @SvcRect
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CONSOLE +  6] = @SvcText
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CONSOLE +  7] = @SvcTextWidth
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CONSOLE +  8] = @SvcClip
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CONSOLE +  9] = @SvcLine
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CONSOLE + 10] = @SvcFrameCostUs
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CONSOLE + 11] = @SvcBacklight
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CONSOLE + 12] = @SvcTextHeight
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CONSOLE + 13] = @SvcScreenCapture
  CompilerEndIf
  gSvcTab[#SVC_HDR_WORDS + #NEON_SERVICE_SLOT] = @SvcNeonGraphics
  gSvcTab[#SVC_HDR_WORDS + #NUI_SERVICE_SLOT] = @SvcNativeInput
  gSvcTab[#SVC_HDR_WORDS + #NTX_SERVICE_SLOT] = @SvcNativeText

  ; --- touch, base 40 -------------------------------------------------
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_TOUCH + 0] = @SvcTouchPoll
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_TOUCH + 1] = @SvcTouchQueued
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_TOUCH + 2] = @SvcTouchFlush
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_TOUCH + 3] = @SvcTouchMaxPoints

  ; --- file and storage, base 48 --------------------------------------
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_FILE +  0] = @SvcStorageUp
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_FILE +  1] = @SvcFileOpen
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_FILE +  2] = @SvcFileSize
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_FILE +  3] = @SvcFileReadAt
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_FILE +  4] = @SvcFileClose
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_FILE +  5] = @SvcFileWritable
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_FILE +  6] = @SvcFileWriteAll
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_FILE +  7] = @SvcFileAppend
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_FILE +  8] = @SvcFileLastError
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_FILE +  9] = @SvcFileErrText
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_FILE + 10] = @SvcFileCanList
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_FILE + 11] = @SvcDirOpen
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_FILE + 12] = @SvcDirNext
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_FILE + 13] = @SvcDirClose

  ; --- settings, base 64 ----------------------------------------------
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_SETTING + 0] = @SvcSettingGet
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_SETTING + 1] = @SvcSettingSet
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_SETTING + 2] = @SvcSettingSave
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_SETTING + 3] = @SvcSettingDel

  ; --- net, base 72 (1.5) --------------------------------------------
  ; Filled at 1.5, once the two IP layers had merged - see GROUP 6 above.
  ; 80..83 and 87 are TLS (1.6); 84, the HTTP convenience, stays at
  ; SvcUnimplemented. 85 and 86 are two of the three the brief reserved
  ; for the merge. Only where the composition built the engine.
  CompilerIf #ANVIL_PAYLOAD_NET = 1
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_NET +  0] = @SvcNetUp
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_NET +  1] = @SvcNetLink
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_NET +  2] = @SvcNetAddr
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_NET +  3] = @SvcDnsResolve
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_NET +  4] = @SvcTcpOpen
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_NET +  5] = @SvcTcpSend
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_NET +  6] = @SvcTcpRecv
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_NET +  7] = @SvcTcpClose
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_NET + 13] = @SvcNetService
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_NET + 14] = @SvcTcpState
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_NET +  8] = @SvcTlsOpen
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_NET +  9] = @SvcTlsSend
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_NET + 10] = @SvcTlsRecv
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_NET + 11] = @SvcTlsClose
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_NET + 15] = @SvcTlsState
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_NET + 16] = @SvcTcpOpen6
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_NET + 17] = @SvcDnsResolve6
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_NET + 18] = @SvcTlsOpenAlpn
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_NET + 19] = @SvcTlsAlpn
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_NET + 20] = @SvcTlsDrain
  CompilerEndIf

  CompilerIf #CAP_NET = 1
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_UDP + 0] = @SvcUdpOpen
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_UDP + 1] = @SvcUdpSendTo
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_UDP + 2] = @SvcUdpReceive
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_UDP + 3] = @SvcUdpPeek
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_UDP + 4] = @SvcUdpStatus
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_UDP + 5] = @SvcUdpClose
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_UDP + 6] = @SvcUdpService
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_UDP + 7] = @SvcUdpDiscard
  CompilerEndIf

  ; --- usb, base 96 ---------------------------------------------------
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_USB + 0] = @SvcUsbEnumerate
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_USB + 1] = @SvcUsbDevCount
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_USB + 2] = @SvcUsbDevKind
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_USB + 3] = @SvcUsbStorageReady
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_USB + 4] = @SvcUsbReadBlock
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_USB + 5] = @SvcUsbWriteBlock

  ; --- gpio, base 108 -------------------------------------------------
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_GPIO + 0] = @SvcGpioCount
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_GPIO + 1] = @SvcGpioModeGet
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_GPIO + 2] = @SvcGpioLevelGet
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_GPIO + 3] = @SvcGpioPullGet
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_GPIO + 4] = @SvcGpioMode
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_GPIO + 5] = @SvcGpioWrite

  ; --- i2c, base 116 --------------------------------------------------
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_I2C + 0] = @SvcI2cDefaultBus
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_I2C + 1] = @SvcI2cUp
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_I2C + 2] = @SvcI2cProbe
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_I2C + 3] = @SvcI2cRead
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_I2C + 4] = @SvcI2cWrite
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_I2C + 5] = @SvcI2cSetSpeed
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_I2C + 6] = @SvcI2cGetSpeed
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_I2C + 7] = @SvcI2cPin

  ; --- spi, base 128 --------------------------------------------------
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_SPI + 0] = @SvcSpiUp
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_SPI + 1] = @SvcSpiSetSpeed
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_SPI + 2] = @SvcSpiGetSpeed
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_SPI + 3] = @SvcSpiXfer
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_SPI + 4] = @SvcSpiPin

  ; --- uart, base 136 -------------------------------------------------
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_UART + 0] = @SvcUartCount
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_UART + 1] = @SvcUartOpen
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_UART + 2] = @SvcUartRead
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_UART + 3] = @SvcUartWrite
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_UART + 4] = @SvcUartRxOverrun
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_UART + 5] = @SvcUartClose

  ; --- vehicle link, base 144 -----------------------------------------
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_VEH +  0] = @SvcVehUp
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_VEH +  1] = @SvcVehDown
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_VEH +  2] = @SvcVehState
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_VEH +  3] = @SvcVehTransport
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_VEH +  4] = @SvcVehPoll
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_VEH +  5] = @SvcVehData
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_VEH +  6] = @SvcVehLastHeardMs
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_VEH +  7] = @SvcVehLossState
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_VEH +  8] = @SvcVehEngineLostMs
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_VEH +  9] = @SvcVehDiag
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_VEH + 10] = @SvcVehUnitId

  ; --- gnss, base 156 -------------------------------------------------
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_GNSS + 0] = @SvcGnssUp
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_GNSS + 1] = @SvcGnssPoll
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_GNSS + 2] = @SvcGnssFix
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_GNSS + 3] = @SvcGnssAgeMs
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_GNSS + 4] = @SvcGnssPpsTicks
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_GNSS + 5] = @SvcGnssSatsUsed
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_GNSS + 6] = @SvcGnssErrText

  ; --- crypto and entropy, base 168 -----------------------------------
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CRYPTO + 0] = @SvcSha256
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CRYPTO + 7] = @SvcRandom
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_CRYPTO + 8] = @SvcRandomReady

  ; Group 15, new at 1.3. Both arms of the CompilerIf define all three, so
  ; these lines are not themselves gated: on a board without the
  ; capability they point at the arm that answers one core and
  ; #SVC_ENOCAP, which is a better answer than @SvcUnimplemented's
  ; #SVC_ENOSYS - "this board has one core for you" rather than "this
  ; monitor has never heard of the question".
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_PAR + 0] = @SvcParallelCores
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_PAR + 1] = @SvcParallelRun
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_PAR + 2] = @SvcParallelStatus
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_PAR + 3] = @SvcCaches
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_PAR + 4] = @SvcStopAsked
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_PAR + 5] = @SvcPrint

  ; --- file handles, base 192 (new at 1.4) ----------------------------
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_FILEH + 0] = @SvcFileHOpen
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_FILEH + 1] = @SvcFileHSize
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_FILEH + 2] = @SvcFileHReadAt
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_FILEH + 3] = @SvcFileHClose
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_FILEH + 4] = @SvcDirHOpen
  gSvcTab[#SVC_HDR_WORDS + #SVC_BASE_FILEH + 5] = @SvcDirHNext

  gSvcBuilt = 1
EndProcedure

; ======================================================================
;  SvcTableAddr() - where the table is, BUILT.
;
;  A procedure and not a constant, because the address is a link-time fact
;  the compiler owns and nothing in this tree should be spelling it out.
;
;  IT BUILDS THE TABLE THE FIRST TIME ANYTHING ASKS FOR IT. Until the
;  night of 2026-09-11 the only builder call was the payload boot path,
;  so the table was an array of zeros from power-on until the first
;  `boot`. The driver-module loader hands this address to every module
;  it initialises, at monitor boot and at `mod load`, and both happen
;  before any payload: the first module on real silicon read a zero out
;  of the seam-fill slot and refused itself with -2, while the desk gate,
;  which models the table, had filled its model by hand and never saw it.
;  Whoever holds this address holds a table with every slot filled; that
;  is the contract, and this is the one place it can be kept. The payload
;  boot path still rebuilds it on every entry, which is cheap and
;  idempotent, so the pointers a payload gets are the ones this monitor
;  has at that moment.
;
;  IT SITS BELOW BuildServiceTable BECAUSE IT CALLS IT. A procedure has
;  to be defined before it is called in this language.
; ======================================================================
Procedure.i SvcTableAddr()
  If gSvcBuilt = 0
    BuildServiceTable()
  EndIf
  ProcedureReturn @gSvcTab[0]
EndProcedure

XIncludeFile "Anvil/Hal/payload_service_owner.pbi"
