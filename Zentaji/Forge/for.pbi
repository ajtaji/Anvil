; For tests share the signed quad evaluation and loop safepoint used
; by While. Step is emitted both at the test and at the Next increment.
Procedure.i ZfForExit(*block.ZfBlock,left.i,right.i)
 *block\leaves=ZfEmitPending(#ZF_BLT|(left<<8)|(right<<16),*block\leaves)
 ProcedureReturn Bool(*block\leaves<>0)
EndProcedure

Procedure.i ZfOpenFor()
 Protected first.i,n.i,iterator.i,storage.i=-1,counter.i,down.i,body.i,hasStep.i
 Protected limit.i=#ZF_TEMP_FIRST,stepReg.i=#ZF_TEMP_FIRST+1,*block.ZfBlock
 ZfSpace() : first=zfPos : n=ZfName() : iterator=ZfFind(first,n)
 If iterator=0
  storage=ZfFindScalar(first,n)
  If n=0 Or storage<0 : ProcedureReturn ZfFail("For requires a declared integer iterator") : EndIf
  iterator=#ZF_TEMP_FIRST+2
 EndIf
 If ZfTake(61)=0 : ProcedureReturn ZfFail("expected = in For header") : EndIf
 If ZfExpression(iterator,0,0,0,"to")=0 : ProcedureReturn 0 : EndIf
 If storage>=0 And ZfStorageAccess(storage,1,iterator,0)=0 : ProcedureReturn 0 : EndIf
 If ZfKeyword("to")=0 : ProcedureReturn ZfFail("expected To in For header") : EndIf
 If ZfPushBlock(#ZF_BLOCK_FOR)=0 : ProcedureReturn 0 : EndIf
 zfLoopDepth=zfLoopDepth+1
 *block=@zfBlocks[zfBlockDepth-1]
 *block\iterator=iterator : *block\iteratorStorage=storage : *block\stepStart=-1
 counter=#ZF_LOOP_COUNTER+zfBlockDepth-1
 If ZfEmit(#ZF_LI|(counter<<8)|(#ZF_LOOP_INTERVAL<<32))=0 : ProcedureReturn 0 : EndIf
 *block\start=zfUsed
 If ZfExpression(limit,0,0,0,"step")=0 : ProcedureReturn 0 : EndIf
 hasStep=ZfKeyword("step")
 If hasStep<>0
  *block\stepStart=zfPos : *block\stepEnd=zfEnd
  *block\stepLine=zfLine : *block\stepLineStart=zfLineStart
  If ZfExpression(stepReg,0,0,1)=0 : ProcedureReturn 0 : EndIf
 EndIf
 If storage>=0 And ZfStorageAccess(storage,0,iterator,0)=0 : ProcedureReturn 0 : EndIf
 If hasStep=0 : ProcedureReturn ZfForExit(*block,limit,iterator) : EndIf
 down=zfUsed
 If ZfEmit(#ZF_BLT|(stepReg<<8))=0 : ProcedureReturn 0 : EndIf
 If ZfForExit(*block,limit,iterator)=0 : ProcedureReturn 0 : EndIf
 body=zfUsed
 If ZfEmit(#ZF_JMP)=0 : ProcedureReturn 0 : EndIf
 ZfPatchBranch(down,zfUsed)
 If ZfForExit(*block,iterator,limit)=0 : ProcedureReturn 0 : EndIf
 ZfPatchBranch(body,zfUsed)
 ProcedureReturn 1
EndProcedure

Procedure.i ZfForIncrement(*block.ZfBlock)
 Protected i.i=*block\iterator,at.i=zfPos,last.i=zfEnd,line.i=zfLine,lineStart.i=zfLineStart
 If *block\stepStart<0
  If ZfEmit(#ZF_LI|(1<<8)|(1<<32))=0 : ProcedureReturn 0 : EndIf
 Else
  zfPos=*block\stepStart : zfEnd=*block\stepEnd : zfLine=*block\stepLine : zfLineStart=*block\stepLineStart
  If ZfExpression(1)=0 : ProcedureReturn 0 : EndIf
  zfPos=at : zfEnd=last : zfLine=line : zfLineStart=lineStart
 EndIf
 If *block\iteratorStorage<0 : ProcedureReturn ZfAlu(#ZF_ADD,i,i,1) : EndIf
 If ZfStorageAccess(*block\iteratorStorage,0,i,0)=0 Or ZfAlu(#ZF_ADD,i,i,1)=0 : ProcedureReturn 0 : EndIf
 ProcedureReturn ZfStorageAccess(*block\iteratorStorage,1,i,0)
EndProcedure

Procedure.i ZfCloseFor()
 Protected *block.ZfBlock
 If zfBlockDepth=0 : ProcedureReturn ZfFail("Next requires an open For") : EndIf
 *block=@zfBlocks[zfBlockDepth-1]
 If *block\kind<>#ZF_BLOCK_FOR : ProcedureReturn ZfFail("Next does not match the open block") : EndIf
 If ZfLineDone()=0 : ProcedureReturn ZfFail("expected end of Next line") : EndIf
 ZfPatchChain(*block\continues,zfUsed)
 If ZfForIncrement(*block)=0 : ProcedureReturn 0 : EndIf
 If ZfBackedge(#ZF_LOOP_COUNTER+zfBlockDepth-1,*block\start)=0 : ProcedureReturn 0 : EndIf
 ZfPatchChain(*block\leaves,zfUsed)
 zfBlockDepth=zfBlockDepth-1 : zfLoopDepth=zfLoopDepth-1
 ProcedureReturn 1
EndProcedure
