; ======================================================================
;  abi_version.pi4 - THE PAYLOAD ABI VERSION AND THE TABLE'S SHAPE, NOTHING ELSE
;
;  Three constants in their own file so that the boot code (pmfboot.pi4),
;  the service table (abi.pi4) and any probe that includes the boot code
;  WITHOUT a service table all read the same number. The boot-container
;  self-test builds a monitor with no service table on purpose; before
;  this file existed it either did not build (the constant lived in
;  abi.pi4) or carried its own copy, which is the number that drifts the
;  day the ABI is bumped. Forum 686, 2026-09-07.
;
;  Include it ahead of abi.pi4 and ahead of pmfboot.pi4. It defines no
;  procedure and no global, so it costs nothing where the table is absent.
; ======================================================================
#SVC_ABI_MAJOR   = 1

; ----------------------------------------------------------------------
;  1.1 - 2026-09-10. THE MODULE HALF OF THE TABLE.
;
;  Core slots 14 and 15 - SvcSeamFill and SvcSeamGet - were filled, and
;  #SVCCAP_PWM (14, reserved) and #SVCCAP_THERMAL (15) were appended to
;  the capability ids in Anvil/Hal/seams.pbi.
;
;  IT IS A MINOR BUMP BECAUSE NOTHING EXISTING CHANGED MEANING. The core
;  group had reserved sixteen slots and used fourteen; the two that were
;  filled were already pointing at SvcUnimplemented, so a payload built
;  at 1.0 finds every slot it knows exactly where it left it, and one
;  built at 1.1 running on a 1.0 monitor gets #SVC_ENOSYS from the two
;  new ones and 0 from the two new capability ids - both honest answers.
;  #SVC_SLOT_COUNT does not move: the slots existed, they were empty.
;
;  A MODULE IS CHECKED THE OTHER WAY ROUND from a payload. A payload
;  refuses ITSELF on entry, because it runs with the machine handed over
;  and nothing is left to refuse it. A module is refused BY THE LOADER,
;  before init, because the code that loads it is still in charge: a
;  different major at all, or a minor HIGHER than this monitor
;  publishes. A lower minor loads - within a major, slots are only ever
;  appended.
; ----------------------------------------------------------------------
; ----------------------------------------------------------------------
;  1.2 - 2026-09-11. THE SCREENSHOT SLOT.
;
;  Console slot 13 - SvcScreenCapture - was filled. It keeps the frame the
;  screen is showing somewhere a repaint cannot reach, which is the only
;  way a payload's last picture can survive its own return: the monitor's
;  first printed line on the way back is painted over the surface the
;  payload left.
;
;  IT IS A MINOR BUMP FOR THE SAME REASON 1.1 WAS. The console group
;  reserved sixteen slots and used thirteen; the one that was filled was
;  already pointing at SvcUnimplemented, so a payload built at 1.0 or 1.1
;  finds every slot it knows exactly where it left it, and one built at
;  1.2 running on an older monitor gets #SVC_ENOSYS from it - the honest
;  answer for "this Anvil cannot keep a picture for you".
;  #SVC_SLOT_COUNT does not move: the slot existed, it was empty.
; ----------------------------------------------------------------------
; ----------------------------------------------------------------------
;  1.3 - 2026-09-15. FOUR CORES, AND THE FIRST GROUP ADDED SINCE 1.0.
;
;  Group 15 - parallel execution - opens at base 184 with eight reserved
;  slots and three used: SvcParallelCores, SvcParallelRun and
;  SvcParallelStatus. A payload hands one entry procedure and N argument
;  blocks; the monitor runs them on cores 0..3, waits inside a bounded
;  deadline, and returns.
;
;  #SVC_SLOT_COUNT MOVES FOR THE FIRST TIME, 184 -> 192, AND THAT IS WHY
;  THIS IS STILL A MINOR BUMP. 1.1 and 1.2 filled slots that already
;  existed, so the count did not move; here the core group was FULL - 16
;  of 16 since 1.1 put SvcSeamFill and SvcSeamGet in its last two - and
;  the versioning rule in abi.pbi says a group that fills its block gets a
;  new block at the end rather than a renumbering. Nothing existing is
;  reordered and no slot changes meaning, so a payload built at 1.0, 1.1
;  or 1.2 finds every slot it knows exactly where it left it.
;
;  THE OTHER DIRECTION IS THE ONE THAT MATTERS HERE. A payload built at
;  1.3 running on a 1.2 monitor reads entry_count, sees 184, and knows the
;  block is absent - which is the same answer SvcParallelCores gives when
;  the block is present and the board has no secondary-core owner. Both
;  are "one core", so a payload has ONE fallback path rather than two, and
;  that path is the single-core code it already had.
;
;  #SVCCAP_PARALLEL = 16 was appended in Anvil/Hal/seams.pbi and
;  #SVCCAP_MAX raised to 16, which is the same append this file's 1.1 note
;  describes for #SVCCAP_THERMAL.
; ----------------------------------------------------------------------
;  1.4 - FILE HANDLES, a new group at base 192. The file group at base 48
;  had two slots left and handles need four, so by the versioning rule the
;  group that cannot hold them gets a new block at the end rather than a
;  renumbering. #SVC_SLOT_COUNT moves 192 -> 200; no existing index moves.
; ----------------------------------------------------------------------
;  1.5 - 2026-10-14. THE NET GROUP, base 72.
;
;  Slots 72..79 (SvcNetUp, SvcNetLink, SvcNetAddr, SvcDnsResolve,
;  SvcTcpOpen, SvcTcpSend, SvcTcpRecv, SvcTcpClose) and two of the three
;  the brief reserved for the IP-layer merge: 85 SvcNetService and 86
;  SvcTcpState. #SVC_EAGAIN (-110) joins the error set, and only these
;  slots answer it. 80..84 (TLS, HTTP) and 87..95 stay SvcUnimplemented.
;
;  THE BRIEF SAID FILLING THESE IS "an abi_minor bump and nothing else",
;  AND IT IS: every one of the ten already existed and pointed at
;  SvcUnimplemented, so a payload built at 1.4 or earlier finds every slot
;  it knows where it left it, and one built at 1.5 on an older monitor gets
;  #SVC_ENOSYS from the net group - the honest "this monitor cannot".
;  #SVC_SLOT_COUNT does not move.
; ----------------------------------------------------------------------
;  1.6 - 2026-10-14. TLS, slots 80..83 and 87.
;
;  SvcTlsOpen(*host, port), SvcTlsSend, SvcTlsRecv, SvcTlsClose and, in
;  the last of the merge's reserved three, SvcTlsState. HTTPS to any server
;  whose chain reaches a root in the store on the stick, every check always
;  on (Anvil/Core/tls_client.pbi, tls_roots.pbi). 84, the HTTP convenience,
;  stays SvcUnimplemented. Every slot already existed, so this is a minor
;  bump; a 1.6 payload on a 1.5 monitor gets #SVC_ENOSYS from them.
; ----------------------------------------------------------------------
;  1.7 - 2026-10-14. A DIRECTORY BY PATH, slots 196 and 197 (file-handle
;  group, base 192, slots 4 and 5).
;
;  SvcDirHOpen(*path) and SvcDirHNext(*name, cap): any folder, with its long
;  UTF-8 names and file-or-folder, as the monitor's ls walks it. The group's
;  old directory slots stay, root only and 8.3. Both slots already existed
;  as SvcUnimplemented, so this is a minor bump; a 1.7 payload on a 1.6
;  monitor gets #SVC_ENOSYS from them.
; ----------------------------------------------------------------------
; 1.8 - console slot38: resident Neon graphics request dispatcher.
; Existing slots/signatures and the200-entry table do not move. A target with
; no registered graphics provider returns ENOSYS; a successful End means the
; display owner completed presentation. Payload return retires that owner.
; 1.9 - console slot39: resident normalized keyboard/pointer input.
; Existing table offsets/signatures and200-entry count remain unchanged.
; A target without a registered provider answers ENOSYS.
; 1.10 - existing crypto slots175/176: bounded random bytes and readiness.
; No table index moves; targets without an entropy provider return ENOCAP.
; 1.11 - reserved net slot88: IPv6 TCP open with automatic source selection.
; Existing handles/send/receive/state/close and the200-entry shape are unchanged.
; 1.12 - reserved net slot89: cooperative AAAA resolution into caller storage.
; 1.13 - reserved net slots90/91: copied TLS ALPN offer and verified selection.
; Existing 200-entry shape and every prior signature remain unchanged.
; 1.14 - reserved net slot92: bounded TLS output draining before graceful close.
; Existing 200-entry shape and every prior signature remain unchanged.
; 1.15 - appended slots200..207: cooperative IPv4/IPv6 datagram sockets.
; Every previous slot and signature is unchanged.
#SVC_ABI_MINOR   = 20
; 1.16 - appended cell-text group208..215, NativeText dispatcher at208.
; Every previous slot/signature remains unchanged; unbound returns ENOSYS.
; 1.17 - 2026-11-26. THE HEAP WINDOW AT ENTRY. x1..x3 were promised zero;
; now x1 = the first byte and x2 = one past the last of a window of normal
; RAM the payload may use as its heap, and x3 = $3150414548464D50 ("PMFHEAP1")
; says so; x3 = 0 (and x1 = x2 = 0) when the monitor hands over none. The
; window is the free piece of the payload window holding the payload's BSS
; (Anvil/Core/memrange.pbi PayloadHeapWindow). x4..x7 are still zero. No
; slot moves; a payload built before ignores x1..x3.
; 1.18 - 2026-12-25. reserved parallel slot 187: SvcCaches(want), the monitor's caches
; while a payload runs. Entry stays as it was, MMU and caches off, until it is called.
; The slot existed as SvcUnimplemented; every other is unchanged.
; 1.19 - 2026-12-26. reserved parallel slot 188: SvcStopAsked(), 1 once somebody at the
; console has asked the running program to end (the command `stop`). The core group, where
; it belongs by its subject, has been full since 1.1; the parallel group has the next free
; slot, beside the caches. The slot existed as SvcUnimplemented; every other is unchanged.
; 1.20 - 2026-12-27. reserved parallel slot 189: SvcPrint(*text), a text onto the monitor's
; console: the serial port, the network console and the screen's own console. A program at exception
; level 0 has no serial port to write to. The slot existed as SvcUnimplemented; every other is unchanged.
#SVC_SLOT_COUNT  = 216         ; Native text group appended at 1.16.
                               ; The boot code sizes its check by it.
