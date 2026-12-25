; Cooperative prompt policy. No ISA instructions, privilege-level numbers or
; board identification. The selected hardware backend implements the contract
; in Anvil/Hal/prompt_idle.pbi.
XIncludeFile "Anvil/Hal/prompt_idle.pbi"
XIncludeFile "Anvil/Core/prompt_services.pbi"

; Optional prompt-only wait. Device/payload completion waits keep using the
; ordinary hardware wait; this registration changes only the idle scheduler.
Procedure AnvilPromptIdleWaitDefault()
  HwPromptIdleWait()
EndProcedure
Global *anvil_promptIdleWait=@AnvilPromptIdleWaitDefault
Global anvil_promptIdleWaitActive.i
Procedure.i AnvilPromptIdleWaitBind(provider.i)
  If anvil_promptIdleWaitActive<>0 : ProcedureReturn 0 : EndIf
  *anvil_promptIdleWait=@AnvilPromptIdleWaitDefault
  If provider<>0 : *anvil_promptIdleWait=provider : EndIf
  ProcedureReturn 1
EndProcedure

Global anvil_promptServiceSlot.i = 0
; A board that keeps count of what its background work is at (the Pi 4's
; stoprecord.pi4) is told: (slot + 1) when a round begins, 0 when it is over.
Procedure AnvilPromptGuardDefault(round.i)
EndProcedure
Global *gAnvilPromptGuard=@AnvilPromptGuardDefault
Global anvil_promptWindowStart.q = 0
Global anvil_promptIdleTicks.q = 0
Global anvil_promptCpuPercent.i = -1
Global anvil_promptCpuHundredths.i = -1
Global anvil_promptWindowReady.i = 0

; Main-core utilization only. -1 means no complete one-second window yet.
; Idle is measured only around the backend wait, not service time.
Procedure.i AnvilCpuUsagePercent()
  If anvil_promptWindowReady = 0
    ProcedureReturn -1
  EndIf
  If anvil_promptCpuHundredths < 0 : ProcedureReturn -1 : EndIf
  ProcedureReturn anvil_promptCpuPercent
EndProcedure

; Core 0's busy utilization in hundredths of a percent, sampled over the
; same completed one-second wall-clock window as AnvilCpuUsagePercent().
Procedure.i AnvilCpuUsageHundredths()
  If anvil_promptWindowReady = 0 Or anvil_promptCpuHundredths < 0
    ProcedureReturn -1
  EndIf
  ProcedureReturn anvil_promptCpuHundredths
EndProcedure

Procedure AnvilSchedulerAccount()
  Define now.q
  Define elapsed.q
  Define hz.q
  now = Ticks()
  If anvil_promptWindowReady = 0
    anvil_promptWindowStart = now
    anvil_promptIdleTicks = 0
    anvil_promptWindowReady = 1
    ProcedureReturn
  EndIf
  elapsed = now - anvil_promptWindowStart
  hz = TickHz()
  If hz > 0 And elapsed >= hz
    If anvil_promptIdleTicks > elapsed
      anvil_promptIdleTicks = elapsed
    EndIf
    anvil_promptCpuHundredths = 10000 - ((anvil_promptIdleTicks * 10000) / elapsed)
    If anvil_promptCpuHundredths < 0 : anvil_promptCpuHundredths = 0 : EndIf
    If anvil_promptCpuHundredths > 10000 : anvil_promptCpuHundredths = 10000 : EndIf
    ; Keep the original whole-percent getter semantics for existing callers.
    anvil_promptCpuPercent = 100 - ((anvil_promptIdleTicks * 100) / elapsed)
    If anvil_promptCpuPercent < 0 : anvil_promptCpuPercent = 0 : EndIf
    If anvil_promptCpuPercent > 100 : anvil_promptCpuPercent = 100 : EndIf
    anvil_promptWindowStart = now
    anvil_promptIdleTicks = 0
  EndIf
EndProcedure


Procedure AnvilPromptServiceOne()
  gAnvilPromptGuard(anvil_promptServiceSlot + 1)
  UartMessageBegin()
  If anvil_promptServiceSlot<>1 And AnvilPromptService(#APS_SCREEN_READY)=1
    AnvilPromptService(#APS_SCREEN)
  EndIf
  Select anvil_promptServiceSlot
    Case 0
      AnvilPromptService(#APS_POINTER)
    Case 1
      AnvilPromptService(#APS_SCREEN)
    Case 2
      WifiMaintenanceTick()
      AnvilPromptService(#APS_DHCP)
      CompilerIf #CAP_NET = 1
        AnvilPromptService(#APS_NTP)
      CompilerEndIf
    Case 3
      CompilerIf #CAP_PWM = 1
        If HwPwmKind() <> #HW_PWM_KIND_SOFT
          AnvilPromptService(#APS_FAN)
        EndIf
      CompilerElse
        AnvilPromptService(#APS_FAN)
      CompilerEndIf
      AnvilPromptService(#APS_TEMPERATURE)
      HwPromptBoardService()
    Case 4
      AnvilPromptService(#APS_NET_REARM)
      AnvilPromptPump()
      AnvilPromptService(#APS_NET_LINKLOCAL)
      CompilerIf #CAP_NET = 1
        AnvilPromptService(#APS_HTTP)
      CompilerElse
        AnvilPromptService(#APS_TCP)
      CompilerEndIf
  EndSelect
  UartMessageEnd()
  gAnvilPromptGuard(0)
  anvil_promptServiceSlot = anvil_promptServiceSlot + 1
  If anvil_promptServiceSlot > 4
    anvil_promptServiceSlot = 0
  EndIf
  AnvilSchedulerAccount()
EndProcedure

Procedure AnvilSchedulerIdleIfSafe()
  Define t0.q
  Define dt.q
  AnvilSchedulerAccount()
  If HwPromptIdleReady() = 0
    ProcedureReturn
  EndIf
  If UartReadReady() <> 0 Or InputEventsQueued() <> 0
    ProcedureReturn
  EndIf
  CompilerIf #CAP_PWM = 1
    If HwPwmKind() = #HW_PWM_KIND_SOFT
      ProcedureReturn
    EndIf
  CompilerEndIf
  t0 = Ticks()
  If anvil_promptIdleWaitActive<>0 : ProcedureReturn : EndIf
  anvil_promptIdleWaitActive=1 : anvil_promptIdleWait() : anvil_promptIdleWaitActive=0
  dt = Ticks() - t0
  If dt > 0
    anvil_promptIdleTicks = anvil_promptIdleTicks + dt
  EndIf
  AnvilSchedulerAccount()
EndProcedure
