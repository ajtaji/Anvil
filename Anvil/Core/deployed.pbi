; SPDX-License-Identifier: MIT
; ======================================================================
;  deployed.pbi - IS THIS BOARD DEPLOYED? The one answer every door asks.
;
;  A deployed board runs its program and lets nobody in: no prompt, no network
;  console, no push, on no wire and over no radio. The setting is `deploy`
;  (Anvil/Core/deploy_cmd.pbi has the command and the rule that reads it); it is
;  looked at ONCE in a start, as soon as the settings have been read or have turned
;  out to be unreadable, before anything of the network is started. From then on the
;  answer does not change until the board starts again.
;
;  THERE IS NO WAY ROUND IT. No packet, no byte on the serial line, no key, no
;  combination of keys and no moment during the start opens a deployed board. The
;  only way back is to change the boot medium in another computer. Do not add an
;  exception here or at a door: whoever finds it owns every board that is out there.
;
;  THE DOORS, each with the first place that consults this. tools/deployed_check.py
;  fails when one of them no longer does, and when a source file that is not listed
;  there starts to listen or to read the serial line.
;
;    THE NETWORK
;    UDP 5555, the console, and with it every command and push: the find broadcast,
;      BUSY, wb, net recv, pr, sr, screenshot      netconsole.pbi: the port is never
;                                                  listened to, so the IP layer drops
;                                                  the datagram unread
;    UDP 67, the DHCP server on a bare cable       dhcpd.pbi, DhcpdStart
;    TCP, any passive open: tcp listen, net recv, http serve
;                                                  tcp.pbi, TcpListen; and a SYN that
;                                                  nobody waits for is not answered
;    INPUT
;    the serial line                               uart.pi4: UartReadReady,
;                                                  UartReadWait and UartRead
;    the break key, from any source                rxbreak.pbi, OutBreakByte
;    the prompt's keyboard, touch and network line command_loop.pbi, AnvilCommandLoop
;    the network line beside a running program     console_core.pi4, monRound
;    START-UP
;    autoboot's record and both waits for a key    board.pi4, Main: not called
;
;  WHAT STAYS, because the program's own network stands on it: ARP, the DHCP client,
;  DNS and the time as a client, IPv6 neighbour discovery, the Wi-Fi link with its keys,
;  and the answer to a ping. None of them takes a command. What the program opens
;  through the service slots, its connections and its datagram sockets, is the
;  program's.
;
;  A program runs at the monitor's own privilege and could write this word. It is the
;  owner's program: deployed keeps people out, it does not hold the program in.
; ======================================================================
Global gDeployed.i                     ; 0 not decided yet, 1 development, 2 deployed

Procedure.i AnvilDeployed()
  ProcedureReturn Bool(gDeployed = 2)
EndProcedure

; Once in a start. A second call changes nothing.
Procedure AnvilDeployedSet(on.i)
  If gDeployed <> 0 : ProcedureReturn : EndIf
  If on <> 0 : gDeployed = 2 : Else : gDeployed = 1 : EndIf
EndProcedure

; The program says that it has come up (service slot 7). A board that counts how often a
; deployed program has ended too soon binds this.
Procedure DeployedNobodyCounts()
EndProcedure
Global *gDeployedWell = @DeployedNobodyCounts
Procedure DeployedWellBind(*fn)
  *gDeployedWell = *fn
EndProcedure
