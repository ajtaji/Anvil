; SPDX-License-Identifier: MIT
; The Neon Arcade Display Engine's UI for an Anvil program: one line to include.
;
;   EnableExplicit
;   EnableFloatingPoint
;   XIncludeFile "Anvil/Graphics/Engine/anvil_ui.pbi"
;
;   Procedure.i Main(services.i)
;     Protected on.i = 1
;     If NeonApp_Open(services) = #False : ProcedureReturn NeonApp_Error() : EndIf
;     Repeat
;       NeonApp_FrameBegin()
;       NeonF_Switch(1, 40.0, 40.0, @on, "A switch")
;     Until NeonF_Button(40.0, 100.0, 160.0, 44.0, "Close") Or NeonApp_FrameEnd() = #False
;     NeonApp_Close()
;     ProcedureReturn NeonApp_Error()
;   EndProcedure
;
; Build it for the board with --entry-returns --wants-services. It needs an Anvil whose
; graphics service draws shapes (the Raspberry Pi 4 from monitor build 600 on).
XIncludeFile "Anvil/Graphics/Engine/anvil_host.pbi"
XIncludeFile "Anvil/Graphics/Engine/GlUIChrome.pbi"
XIncludeFile "Anvil/Graphics/Engine/GlUIFlutter.pbi"
XIncludeFile "Anvil/Graphics/Engine/anvil_copies.pbi"
XIncludeFile "Anvil/Graphics/Engine/anvil_host_draw.pbi"
