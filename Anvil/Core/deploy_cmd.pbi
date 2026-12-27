; SPDX-License-Identifier: MIT
; ======================================================================
;  deploy_cmd.pbi - THE `deploy` COMMAND, and the rule that reads the setting.
; ======================================================================
;    deploy on        says what closes and how to get back, and changes nothing
;    deploy on yes    saves it; it takes effect at the next start
;    deploy off       takes it back, as long as the board has not restarted
;    deploy status    which state the board is in, and what its next start will be
;
;  The setting is `deploy` in SETTINGS.TXT. No line, or `deploy=off`, is a board in
;  development. `deploy=on` is a deployed one, and so is any other value: somebody has
;  tried to close it. It can be set by this command only, so that no slip does it
;  (settings set, setenv, setexpr and the program's service slot refuse the name), and
;  the answer for a start is in deployed.pbi, which has the list of the doors.
;
;  WHEN THE SETTINGS CANNOT BE READ. A deployed board must not open because its medium was
;  pulled, or a file on it was damaged:
;
;    a line `deploy` is in the text, though another line of it is bad    that line counts
;    the text is plain and has no such line       development: a slip in another line
;    there is no file, or an empty one            as at the last start, and development if
;                                                 the board does not know: a new medium
;    the medium does not come up, the file cannot be read, or it holds bytes
;    that no text has                             as at the last start, AND CLOSED if the board
;                                                 does not know
;
;  "At the last start" is a word in memory that a restart keeps and a power cut does not. So a
;  board in development whose medium fails at the very start after a power cut stays closed as well,
;  says so, and tries again by itself. That is the price of the rule, and it is meant.
;
;  A BOARD THAT CANNOT CLOSE EVERY DOOR REFUSES THE COMMAND and names what would stay open
;  (HwDeploySayOpen). It says so by #ANVIL_DEPLOY, 0; and one that can supplies HwDeployKnown,
;  HwDeployRemember, HwDeployMediumOk and HwDeployClose.
;
;  Include after settings_cmd.pbi, parse.pbi and, where #ANVIL_DEPLOY is 1, pmfboot.pbi.
; ======================================================================
XIncludeFile "Anvil/Core/deployed.pbi"

CompilerIf #ANVIL_DEPLOY = 1
Declare.i HwDeployKnown()
Declare HwDeployRemember(state.i)
Declare.i HwDeployMediumOk()
Declare HwDeployClose(*line)

#DEPLOY_UNKNOWN     = 0
#DEPLOY_DEVELOPMENT = 1
#DEPLOY_DEPLOYED    = 2
#DEPLOY_NO_FILE     = 3

Global gDeployUnread.i                 ; closed because nothing could be read, and not because it says so

Procedure.i DeployUnread()
  ProcedureReturn gDeployUnread
EndProcedure

; What a value says.
Procedure.i deploy_Means(*v)
  If *v = 0 : ProcedureReturn #DEPLOY_DEVELOPMENT : EndIf
  If SettingsKeySame(*v, "off") <> 0 : ProcedureReturn #DEPLOY_DEVELOPMENT : EndIf
  ProcedureReturn #DEPLOY_DEPLOYED
EndProcedure

; One line of a text the parser has given up on, [at, last): is it the setting's? 0, or what it says.
; The word with nothing sensible behind it is a line somebody meant, and closes.
Procedure.i deploy_Line(*t, at.i, last.i)
  Define k.i, *name, *off
  *name = SettingsDeployKey() : *off = "off"
  While at < last And (PeekA(*t + at) = 32 Or PeekA(*t + at) = 9) : at = at + 1 : Wend
  While last > at And (PeekA(*t + last - 1) = 32 Or PeekA(*t + last - 1) = 9) : last = last - 1 : Wend
  k = 0
  While PeekA(*name + k) <> 0
    If at + k >= last : ProcedureReturn 0 : EndIf
    If (PeekA(*t + at + k) | 32) <> PeekA(*name + k) : ProcedureReturn 0 : EndIf
    k = k + 1
  Wend
  at = at + k
  If at < last
    k = PeekA(*t + at) | 32
    ; a longer name is another setting
    If (k >= 97 And k <= 122) Or (k >= 48 And k <= 57) Or PeekA(*t + at) = 46 Or PeekA(*t + at) = 45 Or PeekA(*t + at) = 95
      ProcedureReturn 0
    EndIf
  EndIf
  While at < last And (PeekA(*t + at) = 32 Or PeekA(*t + at) = 9) : at = at + 1 : Wend
  If at >= last Or PeekA(*t + at) <> 61 : ProcedureReturn #DEPLOY_DEPLOYED : EndIf
  at = at + 1
  While at < last And (PeekA(*t + at) = 32 Or PeekA(*t + at) = 9) : at = at + 1 : Wend
  If last - at <> 3 : ProcedureReturn #DEPLOY_DEPLOYED : EndIf
  For k = 0 To 2
    If (PeekA(*t + at + k) | 32) <> PeekA(*off + k) : ProcedureReturn #DEPLOY_DEPLOYED : EndIf
  Next
  ProcedureReturn #DEPLOY_DEVELOPMENT
EndProcedure

; The whole of such a text, n bytes.
Procedure.i deploy_Text(*t, n.i)
  Define i.i, at.i, c.i, says.i, odd.i, one.i
  i = 0
  If n >= 3
    If PeekA(*t) = $EF And PeekA(*t + 1) = $BB And PeekA(*t + 2) = $BF : i = 3 : EndIf
  EndIf
  While i < n
    at = i
    While i < n
      c = PeekA(*t + i)
      If c = 10 Or c = 13 : Break : EndIf
      If (c < 32 And c <> 9) Or c > 126 : odd = 1 : EndIf
      i = i + 1
    Wend
    one = deploy_Line(*t, at, i)
    If one = #DEPLOY_DEPLOYED Or says = 0 : says = one : EndIf
    i = i + 1
  Wend
  If says <> 0 : ProcedureReturn says : EndIf
  If odd <> 0 : ProcedureReturn #DEPLOY_UNKNOWN : EndIf
  ProcedureReturn #DEPLOY_DEVELOPMENT
EndProcedure

; What the medium says. `mounted` is whether one came up; SettingsLoad has been called if so.
Procedure.i deploy_Medium(mounted.i)
  If mounted = 0 : ProcedureReturn #DEPLOY_UNKNOWN : EndIf
  If SettingsLoadState() = 1
    If SettingsTextBytes() = 0 : ProcedureReturn #DEPLOY_NO_FILE : EndIf
    ProcedureReturn deploy_Means(SettingsGet(SettingsDeployKey()))
  EndIf
  If SettingsLoadState() = 2 : ProcedureReturn deploy_Text(SettingsTextBuffer(), SettingsTextBytes()) : EndIf
  If SettingsLastError() = #SET_ERR_NO_FILE : ProcedureReturn #DEPLOY_NO_FILE : EndIf
  ProcedureReturn #DEPLOY_UNKNOWN
EndProcedure

; ONCE IN A START, from the board, as soon as the settings have been read or could not be, and before
; the network is started. Nothing else decides it, and nothing decides it again.
Procedure DeployDecide(mounted.i)
  Define says.i, known.i
  known = HwDeployKnown()
  says = deploy_Medium(mounted)
  If says = #DEPLOY_NO_FILE
    says = #DEPLOY_DEVELOPMENT
    If known = #DEPLOY_DEPLOYED : says = #DEPLOY_UNKNOWN : EndIf
  EndIf
  If says = #DEPLOY_UNKNOWN
    If known = #DEPLOY_DEVELOPMENT
      AnvilDeployedSet(0)
      ProcedureReturn
    EndIf
    gDeployUnread = 1
    AnvilDeployedSet(1)
    If known = #DEPLOY_DEPLOYED
      HwDeployClose("the settings cannot be read, and this board was deployed when they last could: it stays closed.")
    Else
      HwDeployClose("the settings cannot be read, so nothing says whether this board is deployed: it stays closed.")
    EndIf
    ProcedureReturn
  EndIf
  HwDeployRemember(says)
  If says = #DEPLOY_DEVELOPMENT
    AnvilDeployedSet(0)
    ProcedureReturn
  EndIf
  AnvilDeployedSet(1)
  HwDeployClose("this board is deployed. It runs its program and takes nothing from outside.")
EndProcedure

; THE DEADMAN THE PROGRAM IS STARTED WITH, in seconds, 0 for none: `deploy.deadman`. Nobody stands beside a
; deployed board, so without a line there is one, the longest the chip has; and a line that says nothing
; it could be (somebody edited the file) counts as no line, not as no deadman.
Procedure.i DeployDeadman()
  Define n.i
  n = SettingsDeadmanOf(SettingsGet(SettingsDeadmanKey()))
  If n < 0 : ProcedureReturn #SET_DEADMAN_MOST : EndIf
  ProcedureReturn n
EndProcedure
Procedure deploy_SayDeadman()
  Define n.i, *v
  n = DeployDeadman() : *v = SettingsGet(SettingsDeadmanKey())
  If *v <> 0
    If SettingsDeadmanOf(*v) < 0
      Print("!! deploy.deadman is '") : UartWriteStr(*v) : PrintN("', which is not 0 and not 5 to 15, and counts as not set.")
    EndIf
  EndIf
  If n = 0
    PrintN("!! deploy.deadman is 0, SO THERE IS NO DEADMAN: a program that hangs stays hung until")
    PrintN("   somebody switches the board off and on.")
    ProcedureReturn
  EndIf
  Print("The program must feed the deadman, service slot 6 (SvcPet), at least every ") : PrintDec(n)
  PrintN(" seconds, or")
  PrintN("the board starts again. The UI kit does it in every frame. deploy.deadman is that number.")
EndProcedure

; WHETHER ITS PROGRAM IS KEPT TO ITS OWN MEMORY. The container alone says at which level a program runs, so a container
; somebody has put on the medium without the mark has the whole board. deploy.level0 on ends that: whatever boot.file
; names is entered at level 0, or not at all. It is off without a line, because most programs, every one of the UI
; kit's among them, need services level 0 does not have, and a board that goes out would not start them.
Procedure deploy_SayLevel0()
  CompilerIf Defined(ANVIL_LEVEL0, #PB_Constant)
  If SettingsLevel0On() <> 0
    PrintN("deploy.level0 is on: the program is entered at exception level 0 whatever its container says. It")
    PrintN("reaches its own memory and the services a level-0 program has, and nothing else.")
    ProcedureReturn
  EndIf
  PrintN("deploy.level0 is not on: a program whose container is not marked for exception level 0 runs with the")
  PrintN("monitor's own rights. setenv deploy.level0 on, then saveenv, holds every program at level 0.")
  CompilerEndIf
EndProcedure

; ----------------------------------------------------------------------
;  THE COMMAND
; ----------------------------------------------------------------------
Procedure.i deploy_ProgramOk()
  Define name.i, i.i, got.i
  name = SettingsGet(PmfKeyFile())
  If name = 0
    PrintN("!! no program is set to start by itself, and a deployed board does nothing else.")
    PrintN("   setenv boot.file APP.PMF names one, and saveenv keeps it. Nothing was changed.")
    ProcedureReturn 0
  EndIf
  For i = 0 To #PMF_HDR_LEN_V2 - 1 : gPmfHdr[i] = 0 : Next
  If HwStorageUp() <> 0
    If HwFileOpen(name) <> 0
      got = HwFileReadAt(0, @gPmfHdr[0], #PMF_HDR_LEN_V1)
      HwFileClose()
    EndIf
  EndIf
  If got = #PMF_HDR_LEN_V1
    If PmfMagicOk(@gPmfHdr[0]) <> 0
      PmfParseAt(@gPmfHdr[0])
      ProcedureReturn 1
    EndIf
  EndIf
  Print("!! ") : UartWriteStr(name) : PrintN(", which boot.file names, is not on the medium or is no")
  PrintN("   program container, so a deployed board would have nothing to run. Nothing was changed.")
  ProcedureReturn 0
EndProcedure

Procedure.i deploy_MayTurnOn()
  If SettingsLoadState() = 2
    PrintN("!! the last load of SETTINGS.TXT stopped at a bad line, and saving now would lose what")
    PrintN("   follows it. Put that right first; settings load says which line it is.")
    ProcedureReturn 0
  EndIf
  If HwFileWritable() = 0
    PrintN("!! this board cannot write to its boot medium now, so it could not be saved. Nothing was")
    PrintN("   changed.")
    ProcedureReturn 0
  EndIf
  If deploy_ProgramOk() = 0 : ProcedureReturn 0 : EndIf
  If HwDeployMediumOk() = 0
    PrintN("   Nothing was changed.")
    ProcedureReturn 0
  EndIf
  ProcedureReturn 1
EndProcedure

Procedure deploy_SayBack()
  PrintN("THE ONLY WAY BACK is the boot medium, in another computer: switch the board off, open")
  PrintN("SETTINGS.TXT there, and change the line deploy=on to deploy=off, or delete it.")
EndProcedure

Procedure deploy_SayWhat()
  PrintN("deploy on closes this board from its next start on. It then starts its program by itself")
  Print("(") : UartWriteStr(SettingsGet(PmfKeyFile()))
  PrintN("), and starts again when that has ended. These stop working, on every wire")
  PrintN("and over the air, before the program, while it runs and after it:")
  PrintN("  the network console: no command, no stop, no reset, and no answer to a search for boards")
  PrintN("  every push: wb, net recv, get and put, and so every update of this monitor")
  PrintN("  every picture of the screen, the HTTP pages, and the address server on a bare cable")
  PrintN("  the serial line: it prints a little and takes nothing, the break key included")
  PrintN("  the prompt on the screen, its keyboard and its touch keys")
  PrintN("The program keeps its own network, its files, its screen, its touch, keyboard and mouse.")
  deploy_SayDeadman()
  deploy_SayLevel0()
  If DeployDeadman() <> 0 And (gPmfFlags & #PMF_FLAG_WANTS_SERVICES) = 0
    PrintN("!! this program does not ask for the monitor's services, so it has no slot 6 to feed the")
    PrintN("   deadman with, and would be restarted again and again. setenv deploy.deadman 0 goes without.")
  EndIf
  deploy_SayBack()
EndProcedure

Procedure deploy_On()
  If deploy_MayTurnOn() = 0 : ProcedureReturn : EndIf
  SkipSpace()
  If gLine[gPos] = 0
    deploy_SayWhat()
    PrintN("Nothing has been changed. To do it, type: deploy on yes")
    ProcedureReturn
  EndIf
  gWordAt = gPos : SkipWord() : gWordLen = gPos - gWordAt
  SkipSpace()
  If WordIs("yes") = 0 Or gLine[gPos] <> 0
    PrintN("? deploy on takes the word yes and nothing else, so nothing was changed.")
    ProcedureReturn
  EndIf
  If SettingsSet(SettingsDeployKey(), "on") = 0
    SettingsSayWhyNot()
    PrintN("   Nothing was changed.")
    ProcedureReturn
  EndIf
  If SettingsSave() = 0
    SettingsSayWhyNot()
    SettingsRemove(SettingsDeployKey())
    PrintN("!! it could not be saved, so this board is not deployed. Look at SETTINGS.TXT with")
    PrintN("   settings load before you restart it.")
    ProcedureReturn
  EndIf
  ; Read back: what the next start reads is what is on the medium.
  If SettingsLoad() = 0 : SettingsSayWhyNot() : EndIf
  If SettingsLastError() <> #SET_ERR_NONE Or deploy_Medium(1) <> #DEPLOY_DEPLOYED
    PrintN("!! it was saved, and does not read back. Do not rely on it: settings load shows the file.")
    ProcedureReturn
  EndIf
  HwDeployRemember(#DEPLOY_DEPLOYED)
  PrintN("Saved, and read back from the medium. THIS BOARD IS DEPLOYED FROM ITS NEXT START ON.")
  PrintN("Until then it is open as before: reset starts it, deploy off takes it back.")
  deploy_SayBack()
EndProcedure

Procedure deploy_Off()
  SkipSpace()
  If gLine[gPos] <> 0
    PrintN("? deploy off takes nothing behind it, so nothing was changed.")
    ProcedureReturn
  EndIf
  If SettingsHas(SettingsDeployKey()) = 0
    PrintN("This board is not set to be deployed, so there was nothing to take back.")
    ProcedureReturn
  EndIf
  SettingsRemove(SettingsDeployKey())
  If SettingsSave() = 0
    SettingsSayWhyNot()
    PrintN("!! it is out of the table in memory and NOT out of the file, so the next start may still")
    PrintN("   be a deployed one. Type settings save when the medium is back.")
    ProcedureReturn
  EndIf
  HwDeployRemember(#DEPLOY_DEVELOPMENT)
  PrintN("Taken back and saved. This board stays in development.")
EndProcedure

Procedure deploy_Status()
  Define v.i
  v = SettingsGet(SettingsDeployKey())
  PrintN("This board is in development: its prompt, its consoles and its pushes are open.")
  If v = 0
    PrintN("  The setting deploy is not there, so its next start is the same.")
  ElseIf deploy_Means(v) = #DEPLOY_DEVELOPMENT
    PrintN("  The setting deploy is off, so its next start is the same.")
  Else
    Print("  The setting deploy is '") : UartWriteStr(v) : PrintN("': FROM ITS NEXT START ON IT IS DEPLOYED.")
    PrintN("  deploy off takes it back until then.")
  EndIf
  deploy_SayDeadman()
  deploy_SayLevel0()
  PrintN("  deploy on says what closes. console while-running is something else: it closes the")
  PrintN("  console of a board in development while a program runs, and every host still hears BUSY.")
EndProcedure
CompilerEndIf

CompilerIf #ANVIL_DEPLOY = 0
Declare HwDeploySayOpen()
Procedure deploy_Refuse()
  PrintN("!! this board cannot be deployed, so nothing was changed. These would stay open:")
  HwDeploySayOpen()
  If SettingsHas(SettingsDeployKey()) <> 0
    PrintN("   The setting deploy is in its settings and does nothing here.")
  EndIf
EndProcedure
CompilerEndIf

Procedure CmdDeploy()
  CompilerIf #ANVIL_DEPLOY = 0
  deploy_Refuse()
  CompilerElse
  SkipSpace()
  gWordAt = gPos : SkipWord() : gWordLen = gPos - gWordAt
  If gWordLen = 0 Or WordIs("status") <> 0
    deploy_Status()
  ElseIf WordIs("on") <> 0
    deploy_On()
  ElseIf WordIs("off") <> 0
    deploy_Off()
  Else
    PrintN("? deploy takes on, off or status, so nothing was changed.")
  EndIf
  CompilerEndIf
EndProcedure
