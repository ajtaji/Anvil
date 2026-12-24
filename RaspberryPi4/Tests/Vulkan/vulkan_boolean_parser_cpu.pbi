; SPDX-License-Identifier: MIT
; Retained SPIR-V types, operands and strict refusal boundaries.
#ANVIL_VK_GENERAL = 0            ; the older way of drawing (vk_sizes.pbi)
XIncludeFile "Anvil/Graphics/Vulkan/vk_spirv.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/vk_ir.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/vk_spirv_ir_adapter.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/vk_spirv_fixtures.pbi"
Global Dim bpWords.l[512]
Global bpStore.AvkSpirvIrStorage
Global bpChecks.i,bpFailed.i
Global bpLess.i,bpSelect.i,bpTrue.i,bpBool.i,bpReturn.i
Procedure BPCheck(actual.i,expected.i)
  PokeI($E1C00040+bpChecks*16,actual) : PokeI($E1C00048+bpChecks*16,expected)
  bpChecks=bpChecks+1
  If actual<>expected : bpFailed=bpFailed+1 : EndIf
EndProcedure
Procedure.i BPBuild(lanes.i, integerCompare.i)
  Protected i.i,n.i=lanes,f.i=3,b.i=4,z.i=10,o.i=11,t.i=12,e.i=13,value.i=33
  If n=1 : n=2 : EndIf
  If lanes>1 : f=5 : b=6 : z=14 : o=15 : t=16 : e=17 : value=35 : EndIf
  vtpBuf=@bpWords[0] : vtpHeader(80)
  vtpIns(17,1) : vtpW(1)
  vtpIns(14,2) : vtpW(0) : vtpW(1)
  vtpIns(15,5) : vtpW(4) : vtpW(70) : vtpW($6E69616D) : vtpW(0) : vtpW(9)
  vtpIns(16,2) : vtpW(70) : vtpW(7)
  vtpIns(71,3) : vtpW(9) : vtpW(30) : vtpW(0)
  vtpIns(19,1) : vtpW(1)
  vtpIns(33,2) : vtpW(2) : vtpW(1)
  vtpIns(22,2) : vtpW(3) : vtpW(32)
  bpBool=vtpN : vtpIns(20,1) : vtpW(4)
  vtpIns(23,3) : vtpW(5) : vtpW(3) : vtpW(n)
  vtpIns(23,3) : vtpW(6) : vtpW(4) : vtpW(n)
  vtpIns(23,3) : vtpW(7) : vtpW(3) : vtpW(4)
  vtpIns(32,3) : vtpW(8) : vtpW(3) : vtpW(7)
  vtpIns(59,3) : vtpW(8) : vtpW(9) : vtpW(3)
  vtpIns(43,3) : vtpW(3) : vtpW(10) : vtpW(0)
  vtpIns(43,3) : vtpW(3) : vtpW(11) : vtpW($3F800000)
  bpTrue=vtpN : vtpIns(41,2) : vtpW(4) : vtpW(12)
  vtpIns(42,2) : vtpW(4) : vtpW(13)
  vtpIns(44,2+n) : vtpW(5) : vtpW(14) : For i=1 To n : vtpW(10) : Next
  vtpIns(44,2+n) : vtpW(5) : vtpW(15) : For i=1 To n : vtpW(11) : Next
  vtpIns(44,2+n) : vtpW(6) : vtpW(16) : For i=1 To n : vtpW(12) : Next
  vtpIns(44,2+n) : vtpW(6) : vtpW(17) : For i=1 To n : vtpW(13) : Next
  If integerCompare
    vtpIns(21,3) : vtpW(40) : vtpW(32) : vtpW(1)
    vtpIns(21,3) : vtpW(41) : vtpW(32) : vtpW(0)
    vtpIns(43,3) : vtpW(40) : vtpW(42) : vtpW($80000000)
    vtpIns(43,3) : vtpW(41) : vtpW(43) : vtpW($80000000)
    vtpIns(43,3) : vtpW(41) : vtpW(44) : vtpW($80000001)
    If lanes>1
      vtpIns(23,3) : vtpW(45) : vtpW(40) : vtpW(n)
      vtpIns(23,3) : vtpW(46) : vtpW(41) : vtpW(n)
      vtpIns(44,2+n) : vtpW(45) : vtpW(47) : For i=1 To n : vtpW(42) : Next
      vtpIns(44,2+n) : vtpW(46) : vtpW(48)
      For i=0 To n-1 : vtpW(43+(i & 1)) : Next
    EndIf
  EndIf
  vtpIns(54,4) : vtpW(1) : vtpW(70) : vtpW(0) : vtpW(2)
  vtpIns(248,1) : vtpW(71)
  bpLess=vtpN
  If integerCompare
    Protected leftId.i=42,rightId.i=43
    If lanes>1 : leftId=47 : rightId=48 : EndIf
    vtpIns(170,4) : vtpW(b) : vtpW(30) : vtpW(leftId) : vtpW(rightId)
    vtpIns(171,4) : vtpW(b) : vtpW(31) : vtpW(leftId) : vtpW(rightId)
  Else
    vtpIns(184,4) : vtpW(b) : vtpW(30) : vtpW(z) : vtpW(o)
    vtpIns(186,4) : vtpW(b) : vtpW(31) : vtpW(z) : vtpW(o)
  EndIf
  vtpIns(166,4) : vtpW(b) : vtpW(32) : vtpW(30) : vtpW(31)
  bpSelect=vtpN : vtpIns(169,5) : vtpW(f) : vtpW(33) : vtpW(32) : vtpW(z) : vtpW(o)
  vtpIns(169,5) : vtpW(b) : vtpW(34) : vtpW(32) : vtpW(t) : vtpW(e)
  If lanes>1 : vtpIns(81,4) : vtpW(3) : vtpW(35) : vtpW(33) : vtpW(0) : EndIf
  vtpIns(80,6) : vtpW(7) : vtpW(36) : vtpW(value) : vtpW(value) : vtpW(value) : vtpW(11)
  vtpIns(62,2) : vtpW(9) : vtpW(36)
  bpReturn=vtpN : vtpIns(253,0)
  vtpIns(56,0)
  ProcedureReturn vtpN*4
EndProcedure
Procedure BPOutputBranch()
  Protected bytes.i=vtpBuildConditionalFs()
  Protected rc.i,at.i,word.i,i.i,mergeWord.i,branchWord.i,storeWord.i
  Protected *n.AvkIrNode
  rc=avkSpvWalk(@vtpFsB[0],bytes,1) : BPCheck(rc,0)
  If rc<>0 : ProcedureReturn : EndIf
  BPCheck(Bool(AnvilVkSpirvRecordWordCount()<>bytes/4),0)
  For i=0 To bytes/4-1
    rc=AnvilVkSpirvRecordWordRead(i,@word)
    If rc<>0 Or word<>(vtpFsB[i] & $FFFFFFFF) : Break : EndIf
  Next
  BPCheck(Bool(i<>bytes/4),0)
  rc=AnvilVkSpirvIrAdapt(@bpStore) : BPCheck(rc,0)
  If rc<>0 : ProcedureReturn : EndIf
  *n=avkIrFindNode(@bpStore\module,22)
  If *n=0 : BPCheck(0,1) : ProcedureReturn : EndIf
  BPCheck(*n\kind,#ANVIL_IR_OP_BRANCH_SELECT) : BPCheck(*n\sourceOpcode,#SpvOpBranchConditional)
  BPCheck(*n\resultType,4) : BPCheck(*n\operand0,17) : BPCheck(*n\operand1,20) : BPCheck(*n\operand2,15)
  at=5
  While at<bytes/4
    word=vtpFsB[at] & $FFFF
    If word=#SpvOpSelectionMerge : mergeWord=at : EndIf
    If word=#SpvOpBranchConditional : branchWord=at : EndIf
    If word=#SpvOpStore : storeWord=at : EndIf
    at=at+((vtpFsB[at] & $FFFFFFFF)>>16)
  Wend
  ; Reverse the condition edges without rearranging the physical block order.
  vtpFsB[branchWord+2]=19 : vtpFsB[branchWord+3]=18
  BPCheck(avkSpvWalk(@vtpFsB[0],bytes,1),0) : BPCheck(AnvilVkSpirvIrAdapt(@bpStore),0)
  *n=avkIrFindNode(@bpStore\module,22)
  If *n=0 : BPCheck(0,1) : ProcedureReturn : EndIf
  BPCheck(*n\operand1,15) : BPCheck(*n\operand2,20)
  vtpFsB[branchWord+1]=11 : BPCheck(avkSpvWalk(@vtpFsB[0],bytes,1),-20005)
  vtpBuildConditionalFs() : vtpFsB[branchWord+3]=18 : BPCheck(avkSpvWalk(@vtpFsB[0],bytes,1),-20005)
  vtpBuildConditionalFs() : vtpFsB[mergeWord+1]=18 : BPCheck(avkSpvWalk(@vtpFsB[0],bytes,1),-20005)
  vtpBuildConditionalFs() : vtpFsB[storeWord+1]=7 : BPCheck(avkSpvWalk(@vtpFsB[0],bytes,1),-20005)
  vtpBuildConditionalFs() : vtpFsB[storeWord+2]=13 : BPCheck(avkSpvWalk(@vtpFsB[0],bytes,1),-20005)
  vtpBuildConditionalFs() : vtpFsB[storeWord+4]=10 : BPCheck(avkSpvWalk(@vtpFsB[0],bytes,1),-20005)
  vtpBuildConditionalFs() : vtpFsB[storeWord-1]=8 : BPCheck(avkSpvWalk(@vtpFsB[0],bytes,1),-20005)
  BPCheck(AnvilVkSpirvRecordsValid(),0)
EndProcedure

Procedure BPInputLocations()
  Protected bytes.i=vtpBuildVsB(),at.i=5,first.i,last.i
  While at<bytes/4
    If (vtpVsB[at] & $FFFF)=#SpvOpDecorate And vtpVsB[at+2]=#SpvDecorationLocation
      If vtpVsB[at+1]=15 : first=at+3 : EndIf
      If vtpVsB[at+1]=16 : last=at+3 : EndIf
    EndIf
    at=at+((vtpVsB[at] & $FFFFFFFF)>>16)
  Wend
  vtpVsB[first]=1 : vtpVsB[last]=0
  BPCheck(avkSpvWalk(@vtpVsB[0],bytes,0),0)
  BPCheck(AnvilVkSpirvPositionAttr(),1)
  BPCheck(avkSpvWalk(@vtpVsB[0],bytes,1),0)
  BPCheck(AnvilVkSpirvIrAdapt(@bpStore),0)
  vtpVsB[first]=0 : BPCheck(avkSpvWalk(@vtpVsB[0],bytes,1),-20001)
  vtpVsB[first]=4 : BPCheck(avkSpvWalk(@vtpVsB[0],bytes,1),-20005)
EndProcedure

Procedure.i Main(services.i)
  Protected i.i,lanes.i,bytes.i,rc.i,saved.i
  Protected *n.AvkIrNode
  Protected *t.AvkIrType
  Protected *c.AvkIrConstant
  For i=0 To 16383 : PokeA($E1C00000+i,0) : Next
  PokeI($E1C00000,$42535031)
  For lanes=1 To 4
    bytes=BPBuild(lanes,0)
    rc=avkSpvWalk(@bpWords[0],bytes,1) : BPCheck(rc,0)
    If rc<>0 : Goto BPDone : EndIf
    rc=AnvilVkSpirvIrAdapt(@bpStore) : BPCheck(rc,0)
    If rc<>0 : Goto BPDone : EndIf
    BPCheck(bpStore\valid,1) : BPCheck(AnvilVkIrVerify(@bpStore\module),0)
    *t=avkIrFindType(@bpStore\module,4) : BPCheck(*t\kind,10)
    *c=avkIrFindConstant(@bpStore\module,12) : BPCheck(*c\word0,1) : BPCheck(*c\wordCount,0)
    *c=avkIrFindConstant(@bpStore\module,13) : BPCheck(*c\word0,0)
    *n=avkIrFindNode(@bpStore\module,30) : BPCheck(*n\kind,16)
    *n=avkIrFindNode(@bpStore\module,31) : BPCheck(*n\kind,17)
    *n=avkIrFindNode(@bpStore\module,32) : BPCheck(*n\kind,18)
    *n=avkIrFindNode(@bpStore\module,33)
    BPCheck(*n\kind,19) : BPCheck(*n\operandCount,3) : BPCheck(*n\operand0,32)
    If lanes=1 : BPCheck(*n\operand1,10) : BPCheck(*n\operand2,11)
    Else : BPCheck(*n\operand1,14) : BPCheck(*n\operand2,15) : EndIf
    ; Failed parsing must not invalidate the copied, self-contained IR.
    bpWords[bpLess+3]=69
    BPCheck(avkSpvWalk(@bpWords[0],bytes,1),-20001)
    BPCheck(AnvilVkSpirvRecordsValid(),0)
    BPCheck(AnvilVkIrVerify(@bpStore\module),0)
    bytes=BPBuild(lanes,0)
    BPCheck(avkSpvWalk(@bpWords[0],bytes,0),-20005)
  Next
  bytes=BPBuild(2,0) : bpWords[bpSelect+3]=12
  BPCheck(avkSpvWalk(@bpWords[0],bytes,1),-20005)
  bpWords[1]=$00010400
  BPCheck(avkSpvWalk(@bpWords[0],bytes,1),0)
  BPCheck(AnvilVkSpirvIrAdapt(@bpStore),0)
  bytes=BPBuild(2,0) : bpWords[bpLess+1]=3
  BPCheck(avkSpvWalk(@bpWords[0],bytes,1),-20005)
  bytes=BPBuild(2,0) : bpWords[bpLess+2]=12
  BPCheck(avkSpvWalk(@bpWords[0],bytes,1),-20001)
  bytes=BPBuild(2,0) : bpWords[bpSelect+5]=12
  BPCheck(avkSpvWalk(@bpWords[0],bytes,1),-20005)
  bytes=BPBuild(2,0) : bpWords[bpLess]=(4<<16)|184
  BPCheck(avkSpvWalk(@bpWords[0],bytes,1),-20001)
  bytes=BPBuild(2,0) : bpWords[bpTrue+1]=3
  BPCheck(avkSpvWalk(@bpWords[0],bytes,1),-20005)
  bytes=BPBuild(2,0) : bpWords[bpBool]=(1<<16)|20
  BPCheck(avkSpvWalk(@bpWords[0],bytes,1),-20001)
  bytes=BPBuild(2,0) : bpWords[bpTrue]=(2<<16)|41
  BPCheck(avkSpvWalk(@bpWords[0],bytes,1),-20001)
  ; A comparison after the terminator is refused before publication.
  bytes=BPBuild(2,0) : vtpN=bpReturn+1
  vtpIns(184,4) : vtpW(4) : vtpW(40) : vtpW(10) : vtpW(11) : vtpIns(56,0)
  BPCheck(avkSpvWalk(@bpWords[0],vtpN*4,1),-20005)
  For lanes=1 To 4
    bytes=BPBuild(lanes,1)
    rc=avkSpvWalk(@bpWords[0],bytes,1) : BPCheck(rc,0)
    If rc<>0 : Goto BPDone : EndIf
    rc=AnvilVkSpirvIrAdapt(@bpStore) : BPCheck(rc,0)
    If rc<>0 : Goto BPDone : EndIf
    *n=avkIrFindNode(@bpStore\module,30) : BPCheck(*n\kind,#ANVIL_IR_OP_IEQUAL)
    *n=avkIrFindNode(@bpStore\module,31) : BPCheck(*n\kind,#ANVIL_IR_OP_INOT_EQUAL)
    BPCheck(AnvilVkIrVerify(@bpStore\module),0)
    *n\operand1=10 : BPCheck(AnvilVkIrVerify(@bpStore\module),#ANVIL_IR_ERR_TYPE)
    bpWords[bpLess+4]=10 : BPCheck(avkSpvWalk(@bpWords[0],bytes,1),-20005)
    bpWords[bpLess+4]=43 : bpWords[bpLess+1]=6
    BPCheck(avkSpvWalk(@bpWords[0],bytes,1),-20005)
    bpWords[bpLess]=(4<<16)|170 : BPCheck(avkSpvWalk(@bpWords[0],bytes,1),-20001)
  Next
  BPOutputBranch()
  BPInputLocations()
  BPDone:
  PokeI($E1C00008,bpChecks) : PokeI($E1C00010,bpFailed)
  ProcedureReturn bpFailed
EndProcedure
