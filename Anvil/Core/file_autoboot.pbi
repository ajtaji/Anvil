; File-backed autoboot policy for machines whose ROM reloads the monitor
; and probes guest RAM at startup. BootFileWait owns the countdown, full
; image hash, target validation, interruption and failed-boot limit.
Procedure CmdFileAutoboot()
 Protected savedPos.i=gPos,n.i,i.i,bytes.i,headerBytes.i,entry.i
 SkipSpace() : gWordAt=gPos : SkipWord() : gWordLen=gPos-gWordAt
 If gWordLen=0 Or WordIs("status")<>0 Or WordIs("clear")<>0
  SkipSpace()
  If gLine[gPos]<>0 : PrintN("!! autoboot status and clear take no other arguments.") : ProcedureReturn : EndIf
  gPos=savedPos : CmdBoot() : ProcedureReturn
 EndIf
 If WordIs("file")=0
  ; Zero is the monitor's address-form disarm command. Parse the whole
  ; argument before removing a persistent target.
  gPos=savedPos : entry=ParseHex() : SkipSpace()
  If gParseOk<>0 And entry=0 And gLine[gPos]=0
   PmfClearBootTarget() : ProcedureReturn
  EndIf
  PrintN("Use autoboot file NAME.PMF, autoboot status, autoboot clear, or autoboot 0.") : ProcedureReturn
 EndIf
 n=ParseStoragePath() : SkipSpace()
 If n<=0 Or gLine[gPos]<>0
  PrintN("!! autoboot file expects one storage path. Quote paths that contain spaces.") : ProcedureReturn
 EndIf
 If n>#SET_VAL_MAX
  Print("!! the boot path exceeds the saved settings limit of ") : PrintDec(#SET_VAL_MAX) : PrintN(" bytes.") : ProcedureReturn
 EndIf
 PmfKeepBootName(@gName[0],n)
 If HwStorageUp()=0 : PrintN("!! the boot medium is unavailable.") : ProcedureReturn : EndIf
 If HwFileOpen(@gPmfName[0])=0 : PrintN("!! the boot target could not be opened.") : ProcedureReturn : EndIf
 bytes=HwFileSize() : headerBytes=bytes
 If headerBytes>#PMF_HDR_LEN_V2 : headerBytes=#PMF_HDR_LEN_V2 : EndIf
 If headerBytes<#PMF_HDR_LEN_V1
  HwFileClose() : PrintN("!! the file is too short for a PMF header.") : ProcedureReturn
 EndIf
 For i=0 To #PMF_HDR_LEN_V2-1 : gPmfHdr[i]=0 : Next
 i=HwFileReadAt(0,@gPmfHdr[0],headerBytes) : HwFileClose()
 If i<>headerBytes Or PmfMagicOk(@gPmfHdr[0])=0 : PrintN("!! the boot target has no readable PMF header.") : ProcedureReturn : EndIf
 PmfParseAt(@gPmfHdr[0])
 If PmfCheckHeader(bytes)=0 : ProcedureReturn : EndIf
 If PmfCheckPlacement()=0 : ProcedureReturn : EndIf
 If SettingsLoad()=0 And SettingsLastError()<>#SET_ERR_NO_FILE : SettingsSayWhyNot() : ProcedureReturn : EndIf
 If SettingsSet(PmfKeyFile(),@gPmfName[0])=0 : SettingsSayWhyNot() : ProcedureReturn : EndIf
 ; Commit the selected file and its fresh failure counter in one save.
 If PmfSetFails(0)=0
  SettingsSayWhyNot() : SettingsLoad() : ProcedureReturn
 EndIf
 Print("Autoboot target saved: ") : UartWriteStr(@gPmfName[0]) : PrintNl()
EndProcedure
