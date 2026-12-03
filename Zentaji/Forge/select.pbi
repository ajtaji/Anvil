; The selector shares the control register at this block depth.
; A case's mismatch enters the next test after the prior arm's exit jump.
#ZF_SELECT_FIRST=0
#ZF_SELECT_CASE=1
#ZF_SELECT_DEFAULT=2

Procedure.i ZfSelectAwaitsArm()
 If zfBlockDepth=0 : ProcedureReturn 0 : EndIf
 ProcedureReturn Bool(zfBlocks[zfBlockDepth-1]\kind=#ZF_BLOCK_SELECT And zfBlocks[zfBlockDepth-1]\start=#ZF_SELECT_FIRST)
EndProcedure

Procedure.i ZfOpenSelect()
 If ZfPushBlock(#ZF_BLOCK_SELECT)=0 : ProcedureReturn 0 : EndIf
 zfSelectDepth=zfSelectDepth+1
 ProcedureReturn ZfExpression(#ZF_LOOP_COUNTER+zfBlockDepth-1)
EndProcedure

Procedure.i ZfSelectTests(*block.ZfBlock)
 Protected reg.i=#ZF_LOOP_COUNTER+zfBlockDepth-1,match.i,skip.i,word.q
 Repeat
  If ZfExpression(1,44,0,0,"to")=0 : ProcedureReturn 0 : EndIf
  If ZfKeyword("to")<>0
   skip=zfUsed
   If ZfEmit(#ZF_BLT|(reg<<8)|(1<<16))=0 : ProcedureReturn 0 : EndIf
   If ZfExpression(1,44)=0 : ProcedureReturn 0 : EndIf
   word=#ZF_BGE|(1<<8)|(reg<<16)
  Else
   skip=-1
   word=#ZF_BEQ|(reg<<8)|(1<<16)
  EndIf
  match=ZfEmitPending(word,match)
  If match=0 : ProcedureReturn 0 : EndIf
  If skip>=0 : ZfPatchBranch(skip,zfUsed) : EndIf
  If ZfTake(44)=0 : Break : EndIf
 ForEver
 If ZfLineDone()=0 : ProcedureReturn ZfFail("expected end of Case line") : EndIf
 *block\pending=zfUsed
 If ZfEmit(#ZF_JMP)=0 : ProcedureReturn 0 : EndIf
 ZfPatchChain(match,zfUsed)
 ProcedureReturn 1
EndProcedure

Procedure.i ZfSelectArm(isDefault.i)
 Protected *block.ZfBlock
 If zfBlockDepth=0 : ProcedureReturn ZfFail("Case or Default requires an open Select") : EndIf
 *block=@zfBlocks[zfBlockDepth-1]
 If *block\kind<>#ZF_BLOCK_SELECT : ProcedureReturn ZfFail("close the inner block before a Select clause") : EndIf
 If *block\start=#ZF_SELECT_DEFAULT : ProcedureReturn ZfFail("Case or Default cannot follow Default") : EndIf
 If *block\pending>=0
  *block\leaves=ZfEmitPending(#ZF_JMP,*block\leaves)
  If *block\leaves=0 : ProcedureReturn 0 : EndIf
  ZfPatchBranch(*block\pending,zfUsed)
  *block\pending=-1
 EndIf
 If isDefault<>0
  *block\start=#ZF_SELECT_DEFAULT
  If ZfLineDone()=0 : ProcedureReturn ZfFail("expected end of Default line") : EndIf
  ProcedureReturn 1
 EndIf
 *block\start=#ZF_SELECT_CASE
 ProcedureReturn ZfSelectTests(*block)
EndProcedure

Procedure.i ZfCloseSelect()
 Protected *block.ZfBlock
 If zfBlockDepth=0 : ProcedureReturn ZfFail("EndSelect requires an open Select") : EndIf
 *block=@zfBlocks[zfBlockDepth-1]
 If *block\kind<>#ZF_BLOCK_SELECT : ProcedureReturn ZfFail("EndSelect does not match the open block") : EndIf
 If ZfLineDone()=0 : ProcedureReturn ZfFail("expected end of EndSelect line") : EndIf
 If *block\pending>=0 : ZfPatchBranch(*block\pending,zfUsed) : EndIf
 ZfPatchChain(*block\leaves,zfUsed)
 zfBlockDepth=zfBlockDepth-1 : zfSelectDepth=zfSelectDepth-1
 ProcedureReturn 1
EndProcedure

Procedure.i ZfSelectClause()
 If ZfKeyword("case")<>0 : ProcedureReturn ZfSelectArm(0) : EndIf
 If ZfKeyword("default")<>0 : ProcedureReturn ZfSelectArm(1) : EndIf
 If ZfKeyword("endselect")<>0 : ProcedureReturn ZfCloseSelect() : EndIf
 ProcedureReturn -1
EndProcedure
