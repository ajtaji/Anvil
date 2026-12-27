; SPDX-License-Identifier: MIT
; ======================================================================
;  TWO CORES AT WORK - who owns what of the printing.
;
;  While a program runs on core 0, a monitor may keep its network console alive
;  on a core of its own (RaspberryPi4/Board/console_core.pi4). uart_consoleCore is
;  that core's number then, and 0 otherwise, which is what every other program
;  that includes this file has. Each part below has one owner:
;
;    the serial port, the screen mirror     core 0, the program's
;    the network tap, the message log       the console's core
;    the message bracket's depth            each core its own
;    the core that draws                    prints nothing (uart_drawCore, below)
;
;  So a byte the console's core prints goes to the tap and nowhere else, and it
;  takes none from the port. A byte core 0 prints goes to the port and the mirror
;  as ever, and what of it belongs to the tap or the log crosses over in the ring
;  below: one core writes it, the other reads it, and each index has one writer.
;  The store-release of an index comes behind the entries it stands for, and the
;  load-acquire of it before they are read.
; ======================================================================
#ANVIL_CORES = 4
; This core's number. On the BCM2711 it is MPIDR's lowest byte.
Procedure.i AnvilCore()
  ASM
    mrs x0, mpidr_el1
    movz x9, #255
    and x0, x0, x9
  EndASM
EndProcedure
; A word another core has published, and publishing one. Both keep their address in
; a register: a helper that takes it from a Global is one core's only.
Procedure.i AnvilLoad(address.i)
  ASM
    ldar x0, [x0]
  EndASM
EndProcedure
Procedure AnvilStore(address.i, value.i)
  ASM
    stlr x1, [x0]
  EndASM
EndProcedure
; A word two cores may change: from `was` to `becomes`, and 1 for the one that did it. The
; load-acquire and the store-release are one step, so of two cores that try only one succeeds.
; Both cores need their caches on, over the same tables, as everything here does.
Procedure.i AnvilSwapIf(address.i, was.i, becomes.i)
  ASM
anvil_swapif_again:
    ldaxr x9, [x0]
    cmp x9, x1
    b.ne anvil_swapif_other
    stlxr w10, x2, [x0]
    cbnz x10, anvil_swapif_again
    movz x0, #1
    b anvil_swapif_done
anvil_swapif_other:
    clrex
    movz x0, #0
anvil_swapif_done:
  EndASM
EndProcedure
Procedure AnvilWakeCores()
  ASM
    dsb sy
    sev
  EndASM
EndProcedure

Global uart_consoleCore.i
#UART_CONSOLE_SILENT = 1               ; it took a request and has not answered it
#UART_CONSOLE_FAULT  = 2               ; it has stopped at a processor exception
Global uart_consoleDead.i              ; one of these two: nobody asks it any more
Procedure.i UartOnConsoleCore()
  If uart_consoleCore = 0
    ProcedureReturn 0
  EndIf
  ProcedureReturn Bool(AnvilCore() = uart_consoleCore)
EndProcedure
; Is the tap, and the log with it, another core's than this one's?
Procedure.i UartTapElsewhere()
  If uart_consoleCore = 0
    ProcedureReturn 0
  EndIf
  ProcedureReturn Bool(AnvilCore() <> uart_consoleCore)
EndProcedure

; THE CORE THAT DRAWS for a program (RaspberryPi4/Board/draw_core.pi4) has no way to print: the port and the ring
; below are core 0's, and each has one writer. What it prints all the same goes nowhere and is counted, so that a
; line somebody adds to the driver is missed and not written into the middle of another core's.
Global uart_drawCore.i, uart_drawLost.i
Procedure.i UartOnDrawCore()
  If uart_drawCore = 0
    ProcedureReturn 0
  EndIf
  ProcedureReturn Bool(AnvilCore() = uart_drawCore)
EndProcedure

#UART_CROSS_ENTRIES = 4096
#UART_CROSS_MESSAGE = $100             ; the byte was written inside a message bracket
Global Dim uart_cross.w[#UART_CROSS_ENTRIES]
Global Dim uart_crossAt.i[24]          ; [0] written by core 0, [16] by the console's core: a line each
Global uart_crossLost.i
Procedure UartCrossPut(v.i)
  Define at.i, nxt.i
  at = uart_crossAt[0]
  nxt = at + 1
  If nxt >= #UART_CROSS_ENTRIES
    nxt = 0
  EndIf
  If nxt = AnvilLoad(@uart_crossAt[16])
    uart_crossLost = uart_crossLost + 1
    ProcedureReturn
  EndIf
  uart_cross[at] = v
  AnvilStore(@uart_crossAt[0], nxt)
EndProcedure
; On core 0: how many entries have room. And on the reader: is one waiting?
Procedure.i UartCrossRoom()
  Define n.i
  n = AnvilLoad(@uart_crossAt[16]) - uart_crossAt[0] - 1
  If n < 0 : n = n + #UART_CROSS_ENTRIES : EndIf
  ProcedureReturn n
EndProcedure
Procedure.i UartCrossWaits()
  ProcedureReturn Bool(uart_crossAt[16] <> AnvilLoad(@uart_crossAt[0]))
EndProcedure
; On the reader: the next entry, or -1.
Procedure.i UartCrossGet()
  Define at.i, v.i
  at = uart_crossAt[16]
  If at = AnvilLoad(@uart_crossAt[0])
    ProcedureReturn -1
  EndIf
  v = uart_cross[at] & $FFFF
  at = at + 1
  If at >= #UART_CROSS_ENTRIES
    at = 0
  EndIf
  AnvilStore(@uart_crossAt[16], at)
  ProcedureReturn v
EndProcedure
