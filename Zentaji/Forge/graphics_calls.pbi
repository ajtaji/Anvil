XIncludeFile "Zentaji/Forge/graphics_abi.pbi"

#ZF_DRAW_TARGET=32
#ZF_LD32U=$5C

Global zfDrawCallSite.i

Procedure.i ZfDrawingName(start.i,bytes.i)
 If ZfNameIs(start,bytes,"plot")<>0 : ProcedureReturn #ZFG_PLOT : EndIf
 If ZfNameIs(start,bytes,"line")<>0 : ProcedureReturn #ZFG_LINE : EndIf
 If ZfNameIs(start,bytes,"circle")<>0 : ProcedureReturn #ZFG_CIRCLE : EndIf
 If ZfNameIs(start,bytes,"fill")<>0 : ProcedureReturn #ZFG_FILL : EndIf
 If ZfNameIs(start,bytes,"color")<>0 : ProcedureReturn #ZFG_COLOR : EndIf
 If ZfNameIs(start,bytes,"sprite")<>0 : ProcedureReturn #ZFG_SPRITE : EndIf
 If ZfNameIs(start,bytes,"canvasclear")<>0 : ProcedureReturn #ZFG_CLEAR : EndIf
 If ZfNameIs(start,bytes,"present")<>0 : ProcedureReturn #ZFG_PRESENT : EndIf
 ProcedureReturn 0
EndProcedure

Procedure.i ZfDrawAtLine()
 Protected start.i=zfPos,n.i=ZfName(),drawing.i
 If n<>0 And ZfTake(40)<>0 : drawing=ZfDrawingName(start,n) : EndIf
 zfPos=start
 ProcedureReturn drawing
EndProcedure

Procedure.i ZfDrawArity(drawing.i)
 Select drawing
  Case #ZFG_PLOT : ProcedureReturn 2
  Case #ZFG_CIRCLE,#ZFG_COLOR : ProcedureReturn 3
  Case #ZFG_LINE,#ZFG_FILL : ProcedureReturn 4
  Case #ZFG_SPRITE : ProcedureReturn 5
 EndSelect
 ProcedureReturn 0
EndProcedure

Procedure.i ZfEmitDraw(drawing.i,arguments.i)
 Protected i.i,success.i
 If arguments<>ZfDrawArity(drawing) : ProcedureReturn ZfFail("wrong argument count for drawing statement") : EndIf
 If ZfLineDone()=0 : ProcedureReturn ZfFail("expected end of drawing statement") : EndIf
 For i=0 To arguments-1
  If ZfAlu(#ZF_ADD,2+i,#ZF_TEMP_FIRST+i,0)=0 : ProcedureReturn 0 : EndIf
 Next
 If ZfEmit(#ZF_LI|(1<<8)|(drawing<<32))=0 : ProcedureReturn 0 : EndIf
 If ZfAlu(#ZF_ADD,#ZF_LINK_SAVE,254,0)=0 : ProcedureReturn 0 : EndIf
 zfDrawCallSite=ZfEmitPending(#ZF_CALL|(254<<8),zfDrawCallSite)
 If zfDrawCallSite=0 : ProcedureReturn 0 : EndIf
 If ZfAlu(#ZF_ADD,254,#ZF_LINK_SAVE,0)=0 : ProcedureReturn 0 : EndIf
 success=zfUsed
 If ZfEmit(#ZF_BEQ|(1<<8))=0 : ProcedureReturn 0 : EndIf
 If ZfEmitReturn(1)=0 : ProcedureReturn 0 : EndIf
 ZfPatchBranch(success,zfUsed)
 ProcedureReturn 1
EndProcedure

Procedure.i ZfBindProgramSlot(slot.i,reg.i,missing.i)
 If ZfEmit(#ZF_LI|(1<<8)|(#ZFG_SEAM<<32))=0 : ProcedureReturn 0 : EndIf
 If ZfEmit(#ZF_LI|(2<<8)|(slot<<32))=0 : ProcedureReturn 0 : EndIf
 If ZfEmit(#ZF_CALLR|(131<<8)|(254<<16))=0 : ProcedureReturn 0 : EndIf
 missing=ZfEmitPending(#ZF_BEQ|(1<<8),missing)
 If missing=0 Or ZfAlu(#ZF_ADD,reg,1,0)=0 : ProcedureReturn 0 : EndIf
 ProcedureReturn missing
EndProcedure

; The program keeps its canvas and file callbacks in r128 and r130.
; Only the wrapper owns r129 (caller link) and r131 (seam resolver).
Procedure.i ZfAppendProgramEntry(main.i,canvas.i,files.i)
 Protected missing.i,done.i
 If ZfRegisterFrame(128,131,0)=0 : ProcedureReturn 0 : EndIf
 If ZfAlu(#ZF_ADD,129,254,0)=0 : ProcedureReturn 0 : EndIf
 missing=ZfEmitPending(#ZF_BEQ|(1<<8),0)
 If missing=0 : ProcedureReturn 0 : EndIf
 If ZfEmit(#ZF_LD64|(2<<8)|(1<<16))=0 : ProcedureReturn 0 : EndIf
 If ZfEmit(#ZF_LIQ|(3<<8))=0 : ProcedureReturn 0 : EndIf
 If ZfEmit(#ZFG_SERVICE_HEADER)=0 : ProcedureReturn 0 : EndIf
 missing=ZfEmitPending(#ZF_BNE|(2<<8)|(3<<16),missing)
 If missing=0 : ProcedureReturn 0 : EndIf
 If ZfEmit(#ZF_LD32U|(2<<8)|(1<<16)|(12<<40))=0 : ProcedureReturn 0 : EndIf
 missing=ZfEmitPending(#ZF_BLTUI|(2<<8)|(#ZFG_SERVICE_MIN_SLOTS<<16),missing)
 If missing=0 : ProcedureReturn 0 : EndIf
 If ZfEmit(#ZF_LD64|(12<<8)|(1<<16)|(#ZFG_SEAM_GET_OFFSET<<40))=0 : ProcedureReturn 0 : EndIf
 missing=ZfEmitPending(#ZF_BEQ|(12<<8),missing)
 If missing=0 : ProcedureReturn 0 : EndIf
 If ZfAlu(#ZF_ADD,131,12,0)=0 : ProcedureReturn 0 : EndIf
 If canvas<>0
  missing=ZfBindProgramSlot(#ZFG_SEAM_SLOT,128,missing)
  If missing=0 : ProcedureReturn 0 : EndIf
 EndIf
 If files<>0
  missing=ZfBindProgramSlot(#ZFF_SLOT,130,missing)
  If missing=0 : ProcedureReturn 0 : EndIf
 EndIf
 If ZfEmit(#ZF_CALL|(254<<8)|(((main-zfUsed)/8)<<32))=0 : ProcedureReturn 0 : EndIf
 done=zfUsed
 If ZfEmit(#ZF_JMP)=0 : ProcedureReturn 0 : EndIf
 ZfPatchChain(missing,zfUsed)
 If ZfEmit(#ZF_LI|(1<<8)|((#ZFG_UNAVAILABLE&$FFFFFFFF)<<32))=0 : ProcedureReturn 0 : EndIf
 ZfPatchBranch(done,zfUsed)
 If ZfAlu(#ZF_ADD,254,129,0)=0 : ProcedureReturn 0 : EndIf
 If ZfRegisterFrame(128,131,1)=0 : ProcedureReturn 0 : EndIf
 ProcedureReturn ZfEmit(#ZF_JR|(254<<8))
EndProcedure
