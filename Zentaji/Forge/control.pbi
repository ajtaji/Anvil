; Runtime for saved PMFs. Modes 0 and 1 return its copy boundaries,
; mode 2 checks only the native Ctrl+C chord, mode 3 returns the Delay
; entry, and mode 4 sleeps once for the requested number of ticks.
ProcedureNaked.i ZfRuntimeTemplate(mode.i,ticks.q)
 ASM
  BEQI r1,0,zf_loop_address
  BEQI r1,1,zf_loop_address_end
  BEQI r1,3,zf_delay_address
  BEQI r1,4,zf_delay_slice
  LI r5,3
  JMP zf_loop_keyboard
zf_loop_address:
  LIQ r1,zf_loop_poll_start
  JR r254
zf_loop_address_end:
  LIQ r1,zf_loop_poll_end
  JR r254
zf_delay_address:
  LIQ r1,zf_delay_start
  JR r254
zf_delay_slice:
  LI r5,2
  ADD r9,r2,r0
  JMP zf_delay_timer
zf_loop_poll_start:
  LI r5,0
  JMP zf_loop_keyboard
zf_delay_start:
  BEQI r1,0,zf_delay_done
  LI r2,86400000
  BLTU r2,r1,zf_delay_failed
  LIQ r2,$FFFF000000050000
  LD64 r3,[r2+$48]
  LI r2,1000000000
  BLTU r2,r3,zf_delay_failed
  BLTUI r3,1000,zf_delay_failed
  LI r2,500
  DIVU r8,r3,r2
  LI r2,1000
  MUL r6,r1,r3
  ADDI r6,r6,999
  DIVU r6,r6,r2
  MFCR r2,TIME
  ADD r7,r2,r6
  BLTU r7,r2,zf_delay_failed
  LI r5,1
zf_loop_keyboard:
  LIQ r2,$FFFF0000000A0000
  LD64 r3,[r2]
  ANDI r3,r3,$FFFF
  BNEI r3,11,zf_loop_check_uart
  LD64 r3,[r2+$50]
  ANDI r3,r3,$40
  BEQI r3,0,zf_loop_check_uart
  LD64 r3,[r2+$68]
  LIQ r4,$0000001100000000
  AND r3,r3,r4
  BNEI r3,0,zf_loop_stop
zf_loop_check_uart:
  BEQI r5,3,zf_loop_keep
  LIQ r2,$FFFF000000100000
  LD64 r3,[r2]
  ANDI r3,r3,$FFFF
  BNEI r3,17,zf_loop_keep
  LD64 r3,[r2+8]
  ANDI r3,r3,$20
  BNEI r3,0,zf_loop_keep
  LD64 r3,[r2+$50]
  BEQI r3,0,zf_loop_keep
  LD64 r3,[r2+$48]
  BNEI r3,3,zf_loop_keep
zf_loop_stop:
  BEQI r5,1,zf_delay_cancelled
  LI r1,1
  JR r254
zf_loop_keep:
  BEQI r5,1,zf_delay_next
  LI r1,0
  JR r254
zf_delay_cancelled:
  LI r1,-1
  JR r254
zf_delay_next:
  MFCR r2,TIME
  BGEU r2,r7,zf_delay_done
  SUB r9,r7,r2
  BGEU r8,r9,zf_delay_timer
  ADD r9,r8,r0
zf_delay_timer:
  BEQI r9,0,zf_delay_done
  LI r1,1
  MTCR.CLEAR r13,r1,STATUS
  ANDI r1,r13,$1E
  BNEI r1,0,zf_delay_restore_failure
  LIQ r10,$FFFF00000004F000
  LD64 r1,[r10+$28]
  BNEI r1,0,zf_delay_restore_failure
  LD64 r1,[r10+$08]
  ANDI r1,r1,2
  BEQI r1,0,zf_delay_restore_failure
  LIQ r2,$FFFF000000040120
  LD64 r3,[r2]
  ANDI r3,r3,$FFFF
  BEQI r3,0,zf_delay_restore_failure
  BGTUI r3,15,zf_delay_restore_failure
  LD64 r1,[r10+$10]
  BGEU r1,r3,zf_delay_restore_failure
  LIQ r10,$FFFF00000005F000
  LD64 r1,[r10+$08]
  LD64 r2,[r10+$10]
  OR r1,r1,r2
  LD64 r2,[r10+$18]
  OR r1,r1,r2
  BNEI r1,0,zf_delay_restore_failure
  LD64 r11,[r10]
  MFCR r2,TIME
  ADD r12,r2,r9
  BLTU r12,r2,zf_delay_restore_failure
  ST64 r12,[r10]
  LI r1,3
  ST64 r1,[r10+$10]
  WFI
  ST64 r0,[r10+$10]
  LI r1,1
  ST64 r1,[r10+$18]
  ST64 r11,[r10]
  MTCR r0,r13,STATUS
  BEQI r5,1,zf_loop_keyboard
zf_delay_done:
  LI r1,0
  JR r254
zf_delay_restore_failure:
  MTCR r0,r13,STATUS
zf_delay_failed:
  LI r1,-2
  JR r254
zf_loop_poll_end:
  JR r254
 EndASM
EndProcedure

#ZF_BLOCK_IF=1
#ZF_BLOCK_WHILE=2
#ZF_BLOCK_REPEAT=3
#ZF_BLOCK_SELECT=4
#ZF_BLOCK_FOR=5
#ZF_LOOP_INTERVAL=64

Structure ZfBlock
 kind.i
 start.i
 pending.i
 leaves.i
 continues.i
 iterator.i
 iteratorStorage.i
 stepStart.i
 stepEnd.i
 stepLine.i
 stepLineStart.i
EndStructure

Global Dim zfBlocks.ZfBlock[#ZF_BLOCK_MAX]
Global zfBlockDepth.i,zfLoopCallSite.i,zfDelayCallSite.i

Procedure.i ZfPushBlock(kind.i)
 Protected *block.ZfBlock
 If zfBlockDepth>=#ZF_BLOCK_MAX : ProcedureReturn ZfFail("control blocks nest at most 16 levels") : EndIf
 *block=@zfBlocks[zfBlockDepth]
 *block\kind=kind : *block\start=0 : *block\pending=-1
 *block\leaves=0 : *block\continues=0
 zfBlockDepth=zfBlockDepth+1
 ProcedureReturn 1
EndProcedure

Procedure.i ZfEmitBranchTo(word.q,target.i)
 ProcedureReturn ZfEmit(word|(((target-zfUsed)/8)<<32))
EndProcedure

Procedure.i ZfCloseIf()
 Protected *block.ZfBlock
 If zfBlockDepth=0 : ProcedureReturn ZfFail("EndIf requires an open If") : EndIf
 *block=@zfBlocks[zfBlockDepth-1]
 If *block\kind<>#ZF_BLOCK_IF : ProcedureReturn ZfFail("EndIf requires an open If") : EndIf
 If ZfLineDone()=0 : ProcedureReturn ZfFail("expected end of EndIf line") : EndIf
 If *block\pending>=0 : ZfPatchBranch(*block\pending,zfUsed) : EndIf
 ZfPatchChain(*block\leaves,zfUsed)
 zfBlockDepth=zfBlockDepth-1
 ProcedureReturn 1
EndProcedure

Procedure.i ZfFalseBranch(*block.ZfBlock)
 If ZfExpression(1,0,0,0,0,1)=0 : ProcedureReturn 0 : EndIf
 *block\pending=zfUsed
 ProcedureReturn ZfEmit(#ZF_BEQ|(1<<8))
EndProcedure

Procedure.i ZfElseBlock(condition.i)
 Protected *block.ZfBlock
 If zfBlockDepth=0 : ProcedureReturn ZfFail("ElseIf and Else require an open If") : EndIf
 *block=@zfBlocks[zfBlockDepth-1]
 If *block\kind<>#ZF_BLOCK_IF Or *block\pending<0 : ProcedureReturn ZfFail("ElseIf or Else cannot follow Else or close a loop") : EndIf
 *block\leaves=ZfEmitPending(#ZF_JMP,*block\leaves)
 If *block\leaves=0 : ProcedureReturn 0 : EndIf
 ZfPatchBranch(*block\pending,zfUsed)
 *block\pending=-1
 If condition<>0 : ProcedureReturn ZfFalseBranch(*block) : EndIf
 If ZfLineDone()=0 : ProcedureReturn ZfFail("expected end of Else line") : EndIf
 ProcedureReturn 1
EndProcedure

Procedure.i ZfOpenLoop(kind.i)
 Protected *block.ZfBlock,counter.i
 If ZfPushBlock(kind)=0 : ProcedureReturn 0 : EndIf
 zfLoopDepth=zfLoopDepth+1
 counter=#ZF_LOOP_COUNTER+zfBlockDepth-1
 If ZfEmit(#ZF_LI|(counter<<8)|(#ZF_LOOP_INTERVAL<<32))=0 : ProcedureReturn 0 : EndIf
 *block=@zfBlocks[zfBlockDepth-1] : *block\start=zfUsed
 If kind=#ZF_BLOCK_WHILE : ProcedureReturn ZfFalseBranch(*block) : EndIf
 If ZfLineDone()=0 : ProcedureReturn ZfFail("expected end of Repeat line") : EndIf
 ProcedureReturn 1
EndProcedure

Procedure.i ZfBackedge(counter.i,target.i)
 If ZfEmitBranchTo(#ZF_DJNZ|(counter<<8),target)=0 : ProcedureReturn 0 : EndIf
 If ZfEmit(#ZF_LI|(counter<<8)|(#ZF_LOOP_INTERVAL<<32))=0 : ProcedureReturn 0 : EndIf
 If ZfAlu(#ZF_ADD,#ZF_LINK_SAVE,254,0)=0 : ProcedureReturn 0 : EndIf
 zfLoopCallSite=ZfEmitPending(#ZF_CALL|(254<<8),zfLoopCallSite)
 If zfLoopCallSite=0 : ProcedureReturn 0 : EndIf
 If ZfAlu(#ZF_ADD,254,#ZF_LINK_SAVE,0)=0 : ProcedureReturn 0 : EndIf
 If ZfEmitBranchTo(#ZF_BEQ|(1<<8),target)=0 : ProcedureReturn 0 : EndIf
 If ZfEmit(#ZF_LI| (1<<8) | ($FFFFFFFF<<32))=0 : ProcedureReturn 0 : EndIf
 ProcedureReturn ZfEmitReturn(1)
EndProcedure

Procedure.i ZfCloseLoop(kind.i,untilCondition.i)
 Protected *block.ZfBlock
 If zfBlockDepth=0 : ProcedureReturn ZfFail("loop terminator has no open loop") : EndIf
 *block=@zfBlocks[zfBlockDepth-1]
 If *block\kind<>kind : ProcedureReturn ZfFail("loop terminator does not match the open block") : EndIf
 ZfPatchChain(*block\continues,zfUsed)
 If untilCondition<>0
  If ZfExpression(1,0,0,0,0,1)=0 : ProcedureReturn 0 : EndIf
  *block\pending=zfUsed
  If ZfEmit(#ZF_BNE|(1<<8))=0 : ProcedureReturn 0 : EndIf
 ElseIf ZfLineDone()=0
  ProcedureReturn ZfFail("expected end of loop terminator line")
 EndIf
 If ZfBackedge(#ZF_LOOP_COUNTER+zfBlockDepth-1,*block\start)=0 : ProcedureReturn 0 : EndIf
 If *block\pending>=0 : ZfPatchBranch(*block\pending,zfUsed) : EndIf
 ZfPatchChain(*block\leaves,zfUsed)
 zfBlockDepth=zfBlockDepth-1 : zfLoopDepth=zfLoopDepth-1
 ProcedureReturn 1
EndProcedure

Procedure.i ZfLoopJump(continueLoop.i)
 Protected i.i,*block.ZfBlock
 For i=zfBlockDepth-1 To 0 Step -1
  *block=@zfBlocks[i]
  If *block\kind=#ZF_BLOCK_WHILE Or *block\kind=#ZF_BLOCK_REPEAT Or *block\kind=#ZF_BLOCK_FOR
   If ZfLineDone()=0 : ProcedureReturn ZfFail("expected end of Break or Continue line") : EndIf
   If continueLoop<>0
    *block\continues=ZfEmitPending(#ZF_JMP,*block\continues)
    ProcedureReturn Bool(*block\continues<>0)
   EndIf
   *block\leaves=ZfEmitPending(#ZF_JMP,*block\leaves)
   ProcedureReturn Bool(*block\leaves<>0)
  EndIf
 Next
 ProcedureReturn ZfFail("Break and Continue require an open loop")
EndProcedure

Procedure.i ZfDelayStatement()
 Protected success.i
 If ZfTake(40)=0 : ProcedureReturn ZfFail("expected Delay(milliseconds)") : EndIf
 If ZfExpression(1,41)=0 : ProcedureReturn 0 : EndIf
 If ZfTake(41)=0 Or ZfLineDone()=0 : ProcedureReturn ZfFail("expected one Delay argument and end of line") : EndIf
 If ZfAlu(#ZF_ADD,#ZF_LINK_SAVE,254,0)=0 : ProcedureReturn 0 : EndIf
 zfDelayCallSite=ZfEmitPending(#ZF_CALL|(254<<8),zfDelayCallSite)
 If zfDelayCallSite=0 : ProcedureReturn 0 : EndIf
 If ZfAlu(#ZF_ADD,254,#ZF_LINK_SAVE,0)=0 : ProcedureReturn 0 : EndIf
 ; Return the error or cancellation without proceeding to the next statement.
 success=zfUsed
 If ZfEmit(#ZF_BEQ|(1<<8))=0 : ProcedureReturn 0 : EndIf
 If ZfEmitReturn(1)=0 : ProcedureReturn 0 : EndIf
 ZfPatchBranch(success,zfUsed)
 ProcedureReturn 1
EndProcedure

XIncludeFile "Zentaji/Forge/select.pbi"
XIncludeFile "Zentaji/Forge/for.pbi"

Procedure.i ZfControlStatement()
 Protected clause.i
 If ZfKeyword("select")<>0 : ProcedureReturn ZfOpenSelect() : EndIf
 clause=ZfSelectClause()
 If clause>=0 : ProcedureReturn clause : EndIf
 If ZfKeyword("delay")<>0 : ProcedureReturn ZfDelayStatement() : EndIf
 If ZfKeyword("if")<>0
  If ZfPushBlock(#ZF_BLOCK_IF)=0 : ProcedureReturn 0 : EndIf
  ProcedureReturn ZfFalseBranch(@zfBlocks[zfBlockDepth-1])
 EndIf
 If ZfKeyword("elseif")<>0 : ProcedureReturn ZfElseBlock(1) : EndIf
 If ZfKeyword("else")<>0 : ProcedureReturn ZfElseBlock(0) : EndIf
 If ZfKeyword("endif")<>0 : ProcedureReturn ZfCloseIf() : EndIf
 If ZfKeyword("while")<>0 : ProcedureReturn ZfOpenLoop(#ZF_BLOCK_WHILE) : EndIf
 If ZfKeyword("wend")<>0 : ProcedureReturn ZfCloseLoop(#ZF_BLOCK_WHILE,0) : EndIf
 If ZfKeyword("repeat")<>0 : ProcedureReturn ZfOpenLoop(#ZF_BLOCK_REPEAT) : EndIf
 If ZfKeyword("until")<>0 : ProcedureReturn ZfCloseLoop(#ZF_BLOCK_REPEAT,1) : EndIf
 If ZfKeyword("for")<>0 : ProcedureReturn ZfOpenFor() : EndIf
 If ZfKeyword("next")<>0 : ProcedureReturn ZfCloseFor() : EndIf
 If ZfKeyword("forever")<>0 : ProcedureReturn ZfCloseLoop(#ZF_BLOCK_REPEAT,0) : EndIf
 If ZfKeyword("break")<>0 : ProcedureReturn ZfLoopJump(0) : EndIf
 If ZfKeyword("continue")<>0 : ProcedureReturn ZfLoopJump(1) : EndIf
 ProcedureReturn ZfAssignment()
EndProcedure

; A monitor service can clobber all ABI scratch registers. Preserve
; program locals, both return links and all loop counters. The stack
; stays 16-byte aligned. File calls can also have live expression values.
Procedure.i ZfAppendResidentService(service.i,calls.i,serviceRegister.i=0,saveTemps.i=0)
 Protected offset.i=zfUsed,first.i=13,last.i=48
 If saveTemps<>0 : first=12 : last=#ZF_TEMP_FIRST+#ZF_TEMPS-1 : EndIf
 If ZfAlu(#ZF_ADD,13,254,0)=0 : ProcedureReturn 0 : EndIf
 If ZfRegisterFrame(first,last,0)=0 : ProcedureReturn 0 : EndIf
 If ZfRegisterFrame(#ZF_LOOP_COUNTER,#ZF_LOOP_COUNTER+#ZF_BLOCK_MAX-1,0)=0 : ProcedureReturn 0 : EndIf
 If serviceRegister<>0
  If ZfAlu(#ZF_ADD,12,serviceRegister,0)=0 : ProcedureReturn 0 : EndIf
 Else
  If ZfEmit(#ZF_LIQ|(12<<8))=0 : ProcedureReturn 0 : EndIf
  If ZfEmit(service)=0 : ProcedureReturn 0 : EndIf
 EndIf
 If ZfEmit(#ZF_CALLR|(12<<8)|(254<<16))=0 : ProcedureReturn 0 : EndIf
 If ZfRegisterFrame(#ZF_LOOP_COUNTER,#ZF_LOOP_COUNTER+#ZF_BLOCK_MAX-1,1)=0 : ProcedureReturn 0 : EndIf
 If ZfRegisterFrame(first,last,1)=0 : ProcedureReturn 0 : EndIf
 If ZfAlu(#ZF_ADD,254,13,0)=0 Or ZfEmit(#ZF_JR|(254<<8))=0 : ProcedureReturn 0 : EndIf
 ZfPatchChain(calls,offset)
 ProcedureReturn 1
EndProcedure

Procedure.i ZfAppendSavedRuntime(loopCalls.i,delayCalls.i)
 Protected first.i=ZfRuntimeTemplate(0,0),finish.i=ZfRuntimeTemplate(1,0)
 Protected firstDelay.i=ZfRuntimeTemplate(3,0),imageStart.i=zfUsed
 If firstDelay<first Or firstDelay>=finish : ProcedureReturn ZfFail("invalid generated Delay entry") : EndIf
 If ZfCopyRoutine(first,finish,loopCalls)=0 : ProcedureReturn 0 : EndIf
 ZfPatchChain(delayCalls,imageStart+firstDelay-first)
 ProcedureReturn 1
EndProcedure
