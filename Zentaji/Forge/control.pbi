; Running only at loop safepoints, this leaf uses the current program's
; keyboard scope. Mode 2 is the monitor's held-chord check. Modes 0 and
; 1 return the movable routine's exclusive bounds for saved PMFs.
ProcedureNaked.i ZfLoopTemplate(mode.i)
 ASM
  BEQI r1,0,zf_loop_address
  BEQI r1,1,zf_loop_address_end
  JMP zf_loop_keyboard
zf_loop_address:
  LIQ r1,zf_loop_poll_start
  JR r254
zf_loop_address_end:
  LIQ r1,zf_loop_poll_end
  JR r254
zf_loop_poll_start:
  LI r1,0
zf_loop_keyboard:
  ADD r5,r1,r0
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
  BNEI r5,0,zf_loop_keep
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
  LI r1,1
  JR r254
zf_loop_keep:
  LI r1,0
  JR r254
zf_loop_poll_end:
  JR r254
 EndASM
EndProcedure

#ZF_BLOCK_MAX=16
#ZF_BLOCK_IF=1
#ZF_BLOCK_WHILE=2
#ZF_BLOCK_REPEAT=3
#ZF_LOOP_COUNTER=80
#ZF_LOOP_INTERVAL=64

Structure ZfBlock
 kind.i
 start.i
 pending.i
 leaves.i
 continues.i
EndStructure

Global Dim zfBlocks.ZfBlock[#ZF_BLOCK_MAX-1]
Global zfBlockDepth.i,zfLoopCallSite.i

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
 If ZfExpression(1)=0 : ProcedureReturn 0 : EndIf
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
 ProcedureReturn ZfEmit(#ZF_JR|(254<<8))
EndProcedure

Procedure.i ZfCloseLoop(kind.i,untilCondition.i)
 Protected *block.ZfBlock
 If zfBlockDepth=0 : ProcedureReturn ZfFail("loop terminator has no open loop") : EndIf
 *block=@zfBlocks[zfBlockDepth-1]
 If *block\kind<>kind : ProcedureReturn ZfFail("loop terminator does not match the open block") : EndIf
 ZfPatchChain(*block\continues,zfUsed)
 If untilCondition<>0
  If ZfExpression(1)=0 : ProcedureReturn 0 : EndIf
  *block\pending=zfUsed
  If ZfEmit(#ZF_BNE|(1<<8))=0 : ProcedureReturn 0 : EndIf
 ElseIf ZfLineDone()=0
  ProcedureReturn ZfFail("expected end of loop terminator line")
 EndIf
 If ZfBackedge(#ZF_LOOP_COUNTER+zfBlockDepth-1,*block\start)=0 : ProcedureReturn 0 : EndIf
 If *block\pending>=0 : ZfPatchBranch(*block\pending,zfUsed) : EndIf
 ZfPatchChain(*block\leaves,zfUsed)
 zfBlockDepth=zfBlockDepth-1
 ProcedureReturn 1
EndProcedure

Procedure.i ZfLoopJump(continueLoop.i)
 Protected i.i,*block.ZfBlock
 For i=zfBlockDepth-1 To 0 Step -1
  *block=@zfBlocks[i]
  If *block\kind<>#ZF_BLOCK_IF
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

Procedure.i ZfControlStatement()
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
 If ZfKeyword("forever")<>0 : ProcedureReturn ZfCloseLoop(#ZF_BLOCK_REPEAT,0) : EndIf
 If ZfKeyword("break")<>0 : ProcedureReturn ZfLoopJump(0) : EndIf
 If ZfKeyword("continue")<>0 : ProcedureReturn ZfLoopJump(1) : EndIf
 ProcedureReturn ZfAssignment(0)
EndProcedure

; A monitor service can clobber all ABI scratch registers. Preserve
; program locals, both return links and all loop counters. The stack
; stays 16-byte aligned. Expressions have retired before the safepoint.
Procedure.i ZfAppendResidentPoll(service.i)
 Protected offset.i=zfUsed
 If ZfAlu(#ZF_ADD,13,254,0)=0 : ProcedureReturn 0 : EndIf
 If ZfEmit(#ZF_STM|(13<<8)|(255<<16)|(48<<24)|(2<<32))=0 : ProcedureReturn 0 : EndIf
 If ZfEmit(#ZF_STM|(#ZF_LOOP_COUNTER<<8)|(255<<16)|((#ZF_LOOP_COUNTER+#ZF_BLOCK_MAX-1)<<24)|(2<<32))=0 : ProcedureReturn 0 : EndIf
 If ZfEmit(#ZF_LIQ|(1<<8))=0 Or ZfEmit(service)=0 : ProcedureReturn 0 : EndIf
 If ZfEmit(#ZF_CALLR|(1<<8)|(254<<16))=0 : ProcedureReturn 0 : EndIf
 If ZfEmit(#ZF_LDM|(#ZF_LOOP_COUNTER<<8)|(255<<16)|((#ZF_LOOP_COUNTER+#ZF_BLOCK_MAX-1)<<24)|(1<<32))=0 : ProcedureReturn 0 : EndIf
 If ZfEmit(#ZF_LDM|(13<<8)|(255<<16)|(48<<24)|(1<<32))=0 : ProcedureReturn 0 : EndIf
 If ZfAlu(#ZF_ADD,254,13,0)=0 Or ZfEmit(#ZF_JR|(254<<8))=0 : ProcedureReturn 0 : EndIf
 ZfPatchChain(zfLoopCallSite,offset)
 ProcedureReturn 1
EndProcedure
