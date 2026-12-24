; SPIR-V retained semantic records -> passive typed IR.
; Include vk_spirv.pbi, then vk_ir.pbi, then this file.
; SPDX-License-Identifier: MIT

CompilerIf #ANVIL_VK_GENERAL = 0

#ANVIL_SPV_IR_ERR_RECORD = -23301
#ANVIL_SPV_IR_ERR_RANGE  = -23302

Structure AvkSpirvIrStorage Align #PB_Structure_AlignC
  module.AvkIrModule
  types.AvkIrType[#ANVIL_IR_MAX_TYPES + 1]
  constants.AvkIrConstant[#ANVIL_IR_MAX_CONSTANTS + 1]
  variables.AvkIrVariable[#ANVIL_IR_MAX_VARIABLES + 1]
  interfaces.i[#ANVIL_IR_MAX_VARIABLES + 1]
  decorations.AvkIrDecoration[#ANVIL_IR_MAX_DECORATIONS + 1]
  blocks.AvkIrBlock[#ANVIL_IR_MAX_BLOCKS + 1]
  nodes.AvkIrNode[#ANVIL_IR_MAX_NODES + 1]
  valid.i
EndStructure

Global avkSpvIrScratch.AvkSpirvIrStorage
Global avkSpvIrLastCode.i = 0
Global avkSpvIrLastId.i = 0
Global avkSpvIrLastOpcode.i = 0
Global avkSpvIrLastIndex.i = -1

Procedure.i AnvilVkSpirvIrLastCode()
  ProcedureReturn avkSpvIrLastCode
EndProcedure
Procedure.i AnvilVkSpirvIrLastId()
  ProcedureReturn avkSpvIrLastId
EndProcedure
Procedure.i AnvilVkSpirvIrLastOpcode()
  ProcedureReturn avkSpvIrLastOpcode
EndProcedure
Procedure.i AnvilVkSpirvIrLastIndex()
  ProcedureReturn avkSpvIrLastIndex
EndProcedure

Procedure.i avkSpvIrFail(code.i, id.i, opcode.i, index.i)
  avkSpvIrLastCode=code
  avkSpvIrLastId=id
  avkSpvIrLastOpcode=opcode
  avkSpvIrLastIndex=index
  ProcedureReturn code
EndProcedure

Procedure avkSpvIrClear(*s.AvkSpirvIrStorage)
  Protected i.i=0
  While i<SizeOf(AvkSpirvIrStorage):PokeA(*s+i,0):i=i+1:Wend
  *s\module\types=*s+OffsetOf(AvkSpirvIrStorage\types)
  *s\module\constants=*s+OffsetOf(AvkSpirvIrStorage\constants)
  *s\module\variables=*s+OffsetOf(AvkSpirvIrStorage\variables)
  *s\module\interfaces=*s+OffsetOf(AvkSpirvIrStorage\interfaces)
  *s\module\decorations=*s+OffsetOf(AvkSpirvIrStorage\decorations)
  *s\module\blocks=*s+OffsetOf(AvkSpirvIrStorage\blocks)
  *s\module\nodes=*s+OffsetOf(AvkSpirvIrStorage\nodes)
EndProcedure

; Copy the exact EntryPoint interface operands from retained source words.
; AvkSpvRecord's nine inline IDs are deliberately only a convenience
; projection and must never narrow this authoritative list.
Procedure.i avkSpvIrEntryInterface(*r.AvkSpvRecord, *m.AvkIrModule, index.i)
  Protected k.i = 3
  Protected word.i
  Protected count.i
  Protected id.i
  Protected rc.i
  Protected terminated.i = 0
  If *r\sourceOpcode <> #SpvOpEntryPoint Or *r\sourceWordCount < 4
    ProcedureReturn avkSpvIrFail(#ANVIL_SPV_IR_ERR_RECORD, *r\sourceId, *r\sourceOpcode, index)
  EndIf
  rc = AnvilVkSpirvRecordWordRead(*r\wordOffset, @word)
  If rc <> #ANVIL_VK_OK Or (word & $FFFF) <> #SpvOpEntryPoint Or (word >> 16) <> *r\sourceWordCount
    ProcedureReturn avkSpvIrFail(#ANVIL_SPV_IR_ERR_RECORD, *r\sourceId, *r\sourceOpcode, index)
  EndIf
  While k < *r\sourceWordCount
    rc = AnvilVkSpirvRecordWordRead(*r\wordOffset + k, @word)
    If rc <> #ANVIL_VK_OK
      ProcedureReturn avkSpvIrFail(#ANVIL_SPV_IR_ERR_RECORD, *r\sourceId, *r\sourceOpcode, index)
    EndIf
    k = k + 1
    If (word & $FF) = 0 Or (word & $FF00) = 0 Or (word & $FF0000) = 0 Or (word & $FF000000) = 0
      terminated = 1
      Break
    EndIf
  Wend
  If terminated = 0
    ProcedureReturn avkSpvIrFail(#ANVIL_SPV_IR_ERR_RECORD, *r\sourceId, *r\sourceOpcode, index)
  EndIf
  count = *r\sourceWordCount - k
  If count < 0 Or count > #ANVIL_IR_MAX_VARIABLES
    ProcedureReturn avkSpvIrFail(#ANVIL_SPV_IR_ERR_RANGE, *r\sourceId, *r\sourceOpcode, index)
  EndIf
  *m\interfaceCount = count
  count = 0
  While k < *r\sourceWordCount
    rc = AnvilVkSpirvRecordWordRead(*r\wordOffset + k, @id)
    If rc <> #ANVIL_VK_OK
      ProcedureReturn avkSpvIrFail(#ANVIL_SPV_IR_ERR_RECORD, *r\sourceId, *r\sourceOpcode, index)
    EndIf
    PokeI(*m\interfaces + (count * SizeOf(.i)), id)
    count = count + 1
    k = k + 1
  Wend
  ProcedureReturn #ANVIL_IR_OK
EndProcedure

Procedure.i avkSpvIrDecorationKind(spvKind.i)
  If spvKind = #SpvDecorationRelaxedPrecision : ProcedureReturn #ANVIL_IR_DEC_RELAXED_PRECISION : EndIf
  If spvKind = #SpvDecorationBlock : ProcedureReturn #ANVIL_IR_DEC_BLOCK : EndIf
  If spvKind = #SpvDecorationColMajor : ProcedureReturn #ANVIL_IR_DEC_COL_MAJOR : EndIf
  If spvKind = #SpvDecorationArrayStride : ProcedureReturn #ANVIL_IR_DEC_ARRAY_STRIDE : EndIf
  If spvKind = #SpvDecorationMatrixStride : ProcedureReturn #ANVIL_IR_DEC_MATRIX_STRIDE : EndIf
  If spvKind = #SpvDecorationBuiltIn : ProcedureReturn #ANVIL_IR_DEC_BUILTIN : EndIf
  If spvKind = #SpvDecorationLocation : ProcedureReturn #ANVIL_IR_DEC_LOCATION : EndIf
  If spvKind = #SpvDecorationDescriptorSet : ProcedureReturn #ANVIL_IR_DEC_DESCRIPTOR_SET : EndIf
  If spvKind = #SpvDecorationBinding : ProcedureReturn #ANVIL_IR_DEC_BINDING : EndIf
  If spvKind = #SpvDecorationOffset : ProcedureReturn #ANVIL_IR_DEC_OFFSET : EndIf
  If spvKind = #SpvDecorationFlat : ProcedureReturn #ANVIL_IR_DEC_FLAT : EndIf
  If spvKind = #SpvDecorationNoPerspective : ProcedureReturn #ANVIL_IR_DEC_NO_PERSPECTIVE : EndIf
  ProcedureReturn 0
EndProcedure

Procedure.i avkSpvIrNodeKind(op.i)
  If op=#SpvOpSMod : ProcedureReturn #ANVIL_IR_OP_SMOD : EndIf
  If op=#SpvOpLogicalNot : ProcedureReturn #ANVIL_IR_OP_LOGICAL_NOT : EndIf
  If op=#SpvOpLogicalEqual : ProcedureReturn #ANVIL_IR_OP_LOGICAL_EQUAL : EndIf
  If op=#SpvOpLogicalNotEqual : ProcedureReturn #ANVIL_IR_OP_LOGICAL_NOT_EQUAL : EndIf
  If op=#SpvOpIEqual : ProcedureReturn #ANVIL_IR_OP_IEQUAL : EndIf
  If op=#SpvOpINotEqual : ProcedureReturn #ANVIL_IR_OP_INOT_EQUAL : EndIf
  If op=#SpvOpFOrdLessThan : ProcedureReturn #ANVIL_IR_OP_FORD_LESS : EndIf
  If op=#SpvOpFOrdGreaterThan : ProcedureReturn #ANVIL_IR_OP_FORD_GREATER : EndIf
  If op=#SpvOpLogicalOr : ProcedureReturn #ANVIL_IR_OP_LOGICAL_OR : EndIf
  If op=#SpvOpBranchConditional : ProcedureReturn #ANVIL_IR_OP_BRANCH_SELECT : EndIf
  If op=#SpvOpSelect : ProcedureReturn #ANVIL_IR_OP_SELECT : EndIf
  If op = #SpvOpLoad : ProcedureReturn #ANVIL_IR_OP_LOAD : EndIf
  If op = #SpvOpAccessChain : ProcedureReturn #ANVIL_IR_OP_ACCESS_CHAIN : EndIf
  If op = #SpvOpCompositeExtract : ProcedureReturn #ANVIL_IR_OP_COMPOSITE_EXTRACT : EndIf
  If op = #SpvOpCompositeConstruct : ProcedureReturn #ANVIL_IR_OP_COMPOSITE_CONSTRUCT : EndIf
  If op = #SpvOpImage : ProcedureReturn #ANVIL_IR_OP_IMAGE : EndIf
  If op = #SpvOpImageFetch : ProcedureReturn #ANVIL_IR_OP_IMAGE_FETCH : EndIf
  If op = #SpvOpImageSampleImplicitLod : ProcedureReturn #ANVIL_IR_OP_IMAGE_SAMPLE_IMPLICIT_LOD : EndIf
  If op = #SpvOpStore : ProcedureReturn #ANVIL_IR_OP_STORE : EndIf
  If op = #SpvOpReturn : ProcedureReturn #ANVIL_IR_OP_RETURN : EndIf
  If op = #SpvOpConvertFToS : ProcedureReturn #ANVIL_IR_OP_F_TO_S : EndIf
  If op = #SpvOpConvertFToU : ProcedureReturn #ANVIL_IR_OP_F_TO_U : EndIf
  If op = #SpvOpConvertSToF : ProcedureReturn #ANVIL_IR_OP_S_TO_F : EndIf
  If op = #SpvOpFAdd : ProcedureReturn #ANVIL_IR_OP_FADD : EndIf
  If op = #SpvOpFSub : ProcedureReturn #ANVIL_IR_OP_FSUB : EndIf
  If op = #SpvOpVectorTimesScalar : ProcedureReturn #ANVIL_IR_OP_VECTOR_SCALE : EndIf
  If op = #SpvOpExtInst : ProcedureReturn #ANVIL_IR_OP_SIN : EndIf
  If op = #SpvOpDot : ProcedureReturn #ANVIL_IR_OP_DOT : EndIf
  If op = #SpvOpFMul : ProcedureReturn #ANVIL_IR_OP_FMUL : EndIf
  ProcedureReturn 0
EndProcedure

Procedure.i avkSpvIrType(*r.AvkSpvRecord, index.i)
  Protected *m.AvkIrModule=@avkSpvIrScratch\module
  Protected *t.AvkIrType
  Protected n.i=*m\typeCount
  If n >= #ANVIL_IR_MAX_TYPES
    ProcedureReturn avkSpvIrFail(#ANVIL_SPV_IR_ERR_RANGE, *r\sourceId, *r\sourceOpcode, index)
  EndIf
  *t=@avkSpvIrScratch\types[n]
  *t\sourceId=*r\sourceId
  *t\sourceOpcode=*r\sourceOpcode
  If *r\sourceOpcode = #SpvOpTypeBool
    *t\kind = #ANVIL_IR_TYPE_BOOL
  EndIf
  If *r\sourceOpcode = #SpvOpTypeVoid
    *t\kind = #ANVIL_IR_TYPE_VOID
  EndIf
  If *r\sourceOpcode = #SpvOpTypeInt
    *t\kind = #ANVIL_IR_TYPE_INT
    *t\width = *r\literal0
    *t\signedness = *r\literal1
  EndIf
  If *r\sourceOpcode = #SpvOpTypeFloat
    *t\kind = #ANVIL_IR_TYPE_FLOAT
    *t\width = *r\literal0
  EndIf
  If *r\sourceOpcode = #SpvOpTypeVector
    *t\kind = #ANVIL_IR_TYPE_VECTOR
    *t\componentType = *r\id0
    *t\componentCount = *r\literal0
  EndIf
  If *r\sourceOpcode = #SpvOpTypeArray
    *t\kind = #ANVIL_IR_TYPE_ARRAY
    *t\componentType = *r\id0
    *t\arrayLengthId = *r\id1
  EndIf
  If *r\sourceOpcode=#SpvOpTypeStruct
    *t\kind = #ANVIL_IR_TYPE_STRUCT
    *t\memberCount = *r\idCount
    *t\member0 = *r\id0
    *t\member1 = *r\id1
    *t\member2 = *r\id2
    *t\member3 = *r\id3
  EndIf
  If *r\sourceOpcode = #SpvOpTypePointer
    *t\kind = #ANVIL_IR_TYPE_POINTER
    *t\storageClass = *r\literal0
    *t\pointeeType = *r\id0
  EndIf
  If *r\sourceOpcode = #SpvOpTypeFunction
    *t\kind = #ANVIL_IR_TYPE_FUNCTION
    *t\returnType = *r\id0
  EndIf
  If *r\sourceOpcode=#SpvOpTypeImage
    *t\kind = #ANVIL_IR_TYPE_IMAGE
    *t\componentType = *r\id0
    *t\imageDim = *r\literal0
    *t\imageDepth = *r\literal1
    *t\imageArrayed = *r\literal2
    *t\imageMultisampled = *r\literal3
    *t\imageSampled = *r\literal4
    *t\imageFormat = *r\literal5
  EndIf
  If *r\sourceOpcode = #SpvOpTypeSampledImage
    *t\kind = #ANVIL_IR_TYPE_SAMPLED_IMAGE
    *t\componentType = *r\id0
  EndIf
  If *t\kind = 0
    ProcedureReturn avkSpvIrFail(#ANVIL_SPV_IR_ERR_RECORD, *r\sourceId, *r\sourceOpcode, index)
  EndIf
  *m\typeCount=n+1
  ProcedureReturn 0
EndProcedure

Procedure.i avkSpvIrConstant(*r.AvkSpvRecord,index.i)
  Protected *m.AvkIrModule=@avkSpvIrScratch\module
  Protected *c.AvkIrConstant
  Protected n.i=*m\constantCount
  If n >= #ANVIL_IR_MAX_CONSTANTS
    ProcedureReturn avkSpvIrFail(#ANVIL_SPV_IR_ERR_RANGE, *r\sourceId, *r\sourceOpcode, index)
  EndIf
  *c=@avkSpvIrScratch\constants[n]
  *c\sourceId = *r\sourceId
  *c\sourceOpcode = *r\sourceOpcode
  *c\typeId = *r\resultType
  If *r\sourceOpcode=#SpvOpConstantTrue : *c\word0=1 : EndIf
  If *r\sourceOpcode=#SpvOpConstantFalse : *c\word0=0 : EndIf
  If *r\sourceOpcode = #SpvOpConstant
    *c\wordCount = 1
    *c\word0 = *r\literal0
  EndIf
  If *r\sourceOpcode=#SpvOpConstantComposite
    *c\componentCount = *r\idCount
    *c\component0 = *r\id0
    *c\component1 = *r\id1
    *c\component2 = *r\id2
    *c\component3 = *r\id3
  EndIf
  *m\constantCount=n+1
  ProcedureReturn 0
EndProcedure

Procedure.i avkSpvIrVariable(*r.AvkSpvRecord,index.i)
  Protected *m.AvkIrModule=@avkSpvIrScratch\module
  Protected *v.AvkIrVariable
  Protected n.i=*m\variableCount
  If n >= #ANVIL_IR_MAX_VARIABLES
    ProcedureReturn avkSpvIrFail(#ANVIL_SPV_IR_ERR_RANGE, *r\sourceId, *r\sourceOpcode, index)
  EndIf
  *v=@avkSpvIrScratch\variables[n]
  *v\sourceId = *r\sourceId
  *v\sourceOpcode = *r\sourceOpcode
  *v\pointerType = *r\resultType
  *v\storageClass = *r\literal0
  *m\variableCount=n+1
  ProcedureReturn 0
EndProcedure

Procedure.i avkSpvIrDecoration(*r.AvkSpvRecord,index.i)
  Protected *m.AvkIrModule=@avkSpvIrScratch\module
  Protected *d.AvkIrDecoration
  Protected n.i=*m\decorationCount
  Protected kind.i
  Protected value.i
  Protected member.i=-1
  If n >= #ANVIL_IR_MAX_DECORATIONS
    ProcedureReturn avkSpvIrFail(#ANVIL_SPV_IR_ERR_RANGE, *r\sourceId, *r\sourceOpcode, index)
  EndIf
  If *r\sourceOpcode = #SpvOpMemberDecorate
    member = *r\literal0
    kind = avkSpvIrDecorationKind(*r\literal1)
    value = *r\literal2
  Else
    kind = avkSpvIrDecorationKind(*r\literal0)
    value = *r\literal1
  EndIf
  If kind = 0
    ProcedureReturn avkSpvIrFail(#ANVIL_SPV_IR_ERR_RECORD, *r\sourceId, *r\sourceOpcode, index)
  EndIf
  *d=@avkSpvIrScratch\decorations[n]
  *d\sourceId = *r\sourceId
  *d\sourceOpcode = *r\sourceOpcode
  *d\member = member
  *d\kind = kind
  *d\value = value
  *m\decorationCount=n+1
  ProcedureReturn 0
EndProcedure

Procedure.i avkSpvIrNode(*r.AvkSpvRecord,index.i)
  Protected *m.AvkIrModule=@avkSpvIrScratch\module
  Protected *n.AvkIrNode
  Protected at.i=*m\nodeCount
  Protected kind.i=avkSpvIrNodeKind(*r\sourceOpcode)
  If *r\sourceOpcode=#SpvOpExtInst And *r\literal0=49 : kind=#ANVIL_IR_OP_SMOOTHSTEP : EndIf
  If *r\sourceOpcode=#SpvOpExtInst And *r\literal0=67 : kind=#ANVIL_IR_OP_DISTANCE : EndIf
  If at >= #ANVIL_IR_MAX_NODES
    ProcedureReturn avkSpvIrFail(#ANVIL_SPV_IR_ERR_RANGE, *r\sourceId, *r\sourceOpcode, index)
  EndIf
  If kind = 0 Or *m\entryBlockId = 0
    ProcedureReturn avkSpvIrFail(#ANVIL_SPV_IR_ERR_RECORD, *r\sourceId, *r\sourceOpcode, index)
  EndIf
  *n=@avkSpvIrScratch\nodes[at]
  *n\sourceId = *r\sourceId
  *n\sourceOpcode = *r\sourceOpcode
  *n\kind = kind
  *n\resultType = *r\resultType
  *n\blockId = *m\entryBlockId
  *n\operandCount = *r\idCount
  *n\operand0 = *r\id0
  *n\operand1 = *r\id1
  *n\operand2 = *r\id2
  *n\operand3 = *r\id3
  *n\literalCount = *r\literalCount
  *n\literal0 = *r\literal0
  If kind=#ANVIL_IR_OP_SIN
    If *r\idCount<>2 Or *r\literalCount<>1 Or *r\literal0<>13
      ProcedureReturn avkSpvIrFail(#ANVIL_SPV_IR_ERR_RECORD,*r\sourceId,*r\sourceOpcode,index)
    EndIf
    *n\operandCount=1 : *n\operand0=*r\id1 : *n\operand1=0
  EndIf
  If kind=#ANVIL_IR_OP_DISTANCE
    If *r\idCount<>3 Or *r\literalCount<>1 Or *r\literal0<>67
      ProcedureReturn avkSpvIrFail(#ANVIL_SPV_IR_ERR_RECORD,*r\sourceId,*r\sourceOpcode,index)
    EndIf
    *n\operandCount=2 : *n\operand0=*r\id1 : *n\operand1=*r\id2 : *n\operand2=0
  EndIf
  If kind=#ANVIL_IR_OP_SMOOTHSTEP
    If *r\idCount<>4 Or *r\literalCount<>1 Or *r\literal0<>49
      ProcedureReturn avkSpvIrFail(#ANVIL_SPV_IR_ERR_RECORD,*r\sourceId,*r\sourceOpcode,index)
    EndIf
    *n\operandCount=3 : *n\operand0=*r\id1 : *n\operand1=*r\id2 : *n\operand2=*r\id3 : *n\operand3=0
  EndIf
  *m\nodeCount=at+1
  ProcedureReturn 0
EndProcedure

Procedure.i AnvilVkSpirvIrAdapt(*out.AvkSpirvIrStorage)
  Protected r.AvkSpvRecord
  Protected *m.AvkIrModule=@avkSpvIrScratch\module
  Protected *b.AvkIrBlock
  Protected branch.AvkSpvRecord,store.AvkSpvRecord
  Protected merge.i,trueLabel.i,armLabel.i,currentLabel.i
  Protected i.i
  Protected rc.i
  Protected bytes.i
  avkSpvIrLastCode = 0
  avkSpvIrLastId = 0
  avkSpvIrLastOpcode = 0
  avkSpvIrLastIndex = -1
  If *out = 0
    ProcedureReturn avkSpvIrFail(#ANVIL_IR_ERR_ARGS, 0, 0, -1)
  EndIf
  ; A caller can reuse one destination across walks. Invalidate it before
  ; consulting the retained stream; no failed adaptation leaves yesterday's
  ; verified module looking current.
  avkSpvIrClear(*out)
  If AnvilVkSpirvRecordsValid() = 0
    ProcedureReturn avkSpvIrFail(#ANVIL_IR_ERR_ARGS, 0, 0, -1)
  EndIf
  avkSpvIrClear(@avkSpvIrScratch)
  *m\sourceVersion=AnvilVkSpirvVersion()
  *m\idBound=AnvilVkSpirvBound()
  i=0
  While i<AnvilVkSpirvRecordCount()
    rc=AnvilVkSpirvRecordRead(i,@r)
    If rc <> 0
      ProcedureReturn avkSpvIrFail(#ANVIL_SPV_IR_ERR_RECORD, 0, 0, i)
    EndIf
    If r\section=#ANVIL_SPV_REC_ENTRY
      If r\literal0 = #SpvExecutionModelVertex
        *m\stage = #ANVIL_IR_STAGE_VERTEX
      ElseIf r\literal0 = #SpvExecutionModelFragment
        *m\stage = #ANVIL_IR_STAGE_FRAGMENT
      Else
        ProcedureReturn avkSpvIrFail(#ANVIL_SPV_IR_ERR_RECORD, r\sourceId, r\sourceOpcode, i)
      EndIf
      *m\entryFunctionId=r\sourceId
      rc=avkSpvIrEntryInterface(@r,*m,i)
    ElseIf r\section = #ANVIL_SPV_REC_TYPE
      rc = avkSpvIrType(@r, i)
    ElseIf r\section = #ANVIL_SPV_REC_CONSTANT
      rc = avkSpvIrConstant(@r, i)
    ElseIf r\section = #ANVIL_SPV_REC_VARIABLE
      rc = avkSpvIrVariable(@r, i)
    ElseIf r\section = #ANVIL_SPV_REC_DECORATION
      rc = avkSpvIrDecoration(@r, i)
    ElseIf r\section=#ANVIL_SPV_REC_FUNCTION
      If r\literal0 <> 0
        ProcedureReturn avkSpvIrFail(#ANVIL_SPV_IR_ERR_RECORD, r\sourceId, r\sourceOpcode, i)
      EndIf
      *m\entryFunctionId = r\sourceId
      *m\entryFunctionOpcode = r\sourceOpcode
      *m\returnTypeId = r\resultType
      *m\functionTypeId = r\id0
    ElseIf r\section=#ANVIL_SPV_REC_PHI_EDGE
      Select r\sourceOpcode
        Case #SpvOpSelectionMerge
          merge=r\id0
        Case #SpvOpBranchConditional
          branch\sourceOpcode=#SpvOpBranchConditional : branch\idCount=3 : branch\id0=r\id0
          trueLabel=r\id1 : If trueLabel=merge : trueLabel=currentLabel : EndIf
        Case #SpvOpPhi
          branch\sourceId=r\sourceId : branch\resultType=r\resultType
          If r\id1=trueLabel
            branch\id1=r\id0 : branch\id2=r\id2
          Else
            branch\id1=r\id2 : branch\id2=r\id0
          EndIf
          rc=avkSpvIrNode(@branch,i) : currentLabel=merge
      EndSelect
    ElseIf r\section=#ANVIL_SPV_REC_CONTROL
      ; The walk verified both edges, their stores and the terminal join.
      ; Reuse the erased join label's unique ID for the selected SSA value.
      Select r\sourceOpcode
        Case #SpvOpSelectionMerge
          merge=r\id0
        Case #SpvOpBranchConditional
          branch\sourceOpcode=#SpvOpBranchConditional : branch\sourceId=merge
          branch\idCount=3 : branch\id0=r\id0 : trueLabel=r\id1
        Case #SpvOpLabel
          armLabel=r\sourceId
          If armLabel=merge
            branch\resultType=avkIrValueType(*m,branch\id1)
            rc=avkSpvIrNode(@branch,i)
            If rc=0 : rc=avkSpvIrNode(@store,i) : EndIf
          EndIf
        Case #SpvOpStore
          If armLabel=trueLabel : branch\id1=r\id1 : Else : branch\id2=r\id1 : EndIf
          store\sourceOpcode=#SpvOpStore : store\idCount=2 : store\id0=r\id0 : store\id1=merge
      EndSelect
    ElseIf r\section=#ANVIL_SPV_REC_BLOCK
      If *m\blockCount >= #ANVIL_IR_MAX_BLOCKS
        ProcedureReturn avkSpvIrFail(#ANVIL_SPV_IR_ERR_RANGE, r\sourceId, r\sourceOpcode, i)
      EndIf
      *b = @avkSpvIrScratch\blocks[*m\blockCount]
      *b\sourceId = r\sourceId
      *b\sourceOpcode = r\sourceOpcode
      *b\firstNode = *m\nodeCount
      *m\entryBlockId = r\sourceId : currentLabel=r\sourceId
      *m\blockCount = *m\blockCount + 1
    ElseIf r\section = #ANVIL_SPV_REC_NODE
      rc = avkSpvIrNode(@r, i)
    ElseIf r\section=#ANVIL_SPV_REC_END
      If *m\blockCount <> 1
        ProcedureReturn avkSpvIrFail(#ANVIL_SPV_IR_ERR_RECORD, r\sourceId, r\sourceOpcode, i)
      EndIf
      *b = @avkSpvIrScratch\blocks[0]
      *b\nodeCount = *m\nodeCount - *b\firstNode
    ElseIf r\section=#ANVIL_SPV_REC_ENVIRONMENT
      If r\sourceOpcode = #SpvOpExtInstImport
        If r\literalCount<>1 Or r\literal0<>450
          ProcedureReturn avkSpvIrFail(#ANVIL_IR_ERR_UNSUPPORTED, r\sourceId, r\sourceOpcode, i)
        EndIf
      EndIf
    EndIf
    If rc <> 0
      ProcedureReturn rc
    EndIf
    i=i+1
  Wend
  rc=AnvilVkIrVerify(*m)
  If rc <> #ANVIL_IR_OK
    ProcedureReturn avkSpvIrFail(rc, AnvilVkIrLastId(), AnvilVkIrLastOpcode(), AnvilVkIrLastIndex())
  EndIf
  bytes = SizeOf(AvkSpirvIrStorage)
  i = 0
  While i < bytes
    PokeA(*out + i, PeekA(@avkSpvIrScratch + i))
    i = i + 1
  Wend
  *out\module\types = *out+OffsetOf(AvkSpirvIrStorage\types)
  *out\module\constants = *out+OffsetOf(AvkSpirvIrStorage\constants)
  *out\module\variables = *out+OffsetOf(AvkSpirvIrStorage\variables)
  *out\module\interfaces = *out+OffsetOf(AvkSpirvIrStorage\interfaces)
  *out\module\decorations = *out+OffsetOf(AvkSpirvIrStorage\decorations)
  *out\module\blocks = *out+OffsetOf(AvkSpirvIrStorage\blocks)
  *out\module\nodes = *out+OffsetOf(AvkSpirvIrStorage\nodes)
  ; Publish last, after both verification and pointer rebinding. The output
  ; contains no pointer into parser storage, adapter scratch or caller code.
  *out\valid = 1
  ProcedureReturn #ANVIL_IR_OK
EndProcedure

CompilerEndIf
