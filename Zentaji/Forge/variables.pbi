Structure ZfVariable
 start.i
 length.i
EndStructure
Global Dim zfVariables.ZfVariable[#ZF_VARIABLES]
Global zfVariableCount.i

Procedure.i ZfFind(start.i,n.i)
 Protected v.i
 For v=0 To zfVariableCount-1
  If zfVariables[v]\length=n
   If ZfSameName(start,zfVariables[v]\start,n)<>0 : ProcedureReturn v+16 : EndIf
  EndIf
 Next
 ProcedureReturn 0
EndProcedure
