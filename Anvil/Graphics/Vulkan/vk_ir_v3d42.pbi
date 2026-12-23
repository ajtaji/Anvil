; ======================================================================
;  Verified typed IR -> V3D 4.2 straight-line lowering (isolated tranche)
; ======================================================================
; SPDX-License-Identifier: MIT
;
; This module consumes an already populated AvkIrModule, verifies it,
; validates an explicit target
; layout, emits into private scratch space, and publishes code and uniforms
; only after every check and encoder step succeeds. Nothing is inferred from
; SPIR-V result-id numbers. See IR_V3D42_CONTRACT.md.

XIncludeFile "vk_ir.pbi"
XIncludeFile "Anvil/Graphics/V3D42/qpu_encode.pbi"

#ANVIL_IR_V3D42_OK              = 0
#ANVIL_IR_V3D42_ERR_ARGS        = -23401
#ANVIL_IR_V3D42_ERR_IR          = -23402
#ANVIL_IR_V3D42_ERR_UNSUPPORTED = -23403
#ANVIL_IR_V3D42_ERR_LAYOUT      = -23404
#ANVIL_IR_V3D42_ERR_RANGE       = -23405
#ANVIL_IR_V3D42_ERR_ENCODE      = -23406

#ANVIL_IR_V3D42_UBO_LOADS = 4
#ANVIL_IR_V3D42_UBO_BYTES = 64

#ANVIL_IR_V3D42_ROLE_VERTEX   = 1 ; generic single-segment VPM producer
#ANVIL_IR_V3D42_ROLE_FRAGMENT = 2 ; varying/TMU input, one RGBA TLB output

#ANVIL_IR_V3D42_MAX_IO       = 4
#ANVIL_IR_V3D42_MAX_SLOT     = 15
#ANVIL_IR_V3D42_MAX_REG      = 63
#ANVIL_IR_V3D42_CODE_BYTES   = 2048
#ANVIL_IR_V3D42_UNIFORM_WORDS = 64
; Position expression size is independent of live register pressure. The
; emitter still checks register lifetimes and bounded code storage separately.
#ANVIL_IR_V3D42_MAX_POSITION_ARITHMETIC = 16
#ANVIL_IR_V3D42_TMU_VEC4     = $FFFFFF7C

Structure AvkIrV3d42Io Align #PB_Structure_AlignC
  variableId.i
  member.i                 ; -1 for the variable pointee, else struct member
  firstSlot.i              ; explicit VPM/varying slot, never an SPIR-V id
  components.i
EndStructure

Structure AvkIrV3d42Target Align #PB_Structure_AlignC
  role.i
  codeBase.i
  codeCapacity.i
  uniformBase.i
  uniformCapacity.i        ; bytes
  inputCount.i
  inputs.i                 ; AvkIrV3d42Io array
  outputCount.i
  outputs.i                ; AvkIrV3d42Io array
  pushWordCount.i
  push0.i
  push1.i
  push2.i
  push3.i
  uniformBlockAddress.i    ; V3D bus address, zero when unused
  textureStateAddress.i    ; V3D bus address, zero when unused
  samplerStateAddress.i    ; V3D bus address, zero when unused
  tlbConfig.i              ; exact TLBU configuration word
  redFirst.i               ; a bit per output: write its color red first instead of blue first
  rawTargets.i             ; a bit per output: its target holds 32-bit floats, written as they are
  outputTargets.i          ; a bit per output: it has a color target. Zero stands for output 0 alone
  perspective.i            ; W varies over a primitive: smooth inputs are multiplied by it
  sampleLimit.i            ; the bits of gl_SampleMask that count: 1, or 15 at four samples
  mapDepth.i               ; the program maps the rasterizer's depth itself and writes it: three
                           ; words, scale, offset and slope bias, stand in front of its uniforms
EndStructure

Structure AvkIrV3d42Result Align #PB_Structure_AlignC
  codeBytes.i
  uniformWords.i
  pushFirstWord.i
  pushRWord.i
  pushGWord.i
  pushBWord.i
  pushAWord.i
  uniformAddressWord.i
  uniformConfigWord.i
  uniformLoadCount.i
  uniformLoadWord.i[#ANVIL_IR_V3D42_UBO_LOADS]
  uniformLoadOffset.i[#ANVIL_IR_V3D42_UBO_LOADS]
  textureStateWord.i
  samplerStateWord.i
  tlbConfigWord.i
  registerCount.i          ; RF high-water mark, including fixed TMU registers
  readsCentreW.i
  writesSampleMask.i
EndStructure

; Canonical vertex semantics, independent of SPIR-V declaration, Store and
; result-id order.  Location records are published at their semantic Location
; index, so the pair emitter never rediscovers ordering from source records.
Structure AvkIrV3d42VertexVarying Align #PB_Structure_AlignC
  location.i
  outputVariableId.i
  outputMember.i
  sourceVariableId.i
  sourceMember.i
  sourceLoadId.i
  components.i
EndStructure

Structure AvkIrV3d42VertexPlan Align #PB_Structure_AlignC
  positionOutputVariableId.i
  positionOutputMember.i
  positionInputVariableId.i
  positionInputMember.i
  positionLoadId.i
  positionScaleVariableId.i
  positionScaleLoadId.i
  positionScaled.i
  positionGeneral.i
  positionWholeVec4.i
  positionDepthOne.i
  positionXValueId.i
  positionYValueId.i
  varyingCount.i
  varyingComponents.i
  varyings.AvkIrV3d42VertexVarying[#ANVIL_IR_V3D42_MAX_IO]
  readsVertexId.i
EndStructure

Structure AvkIrV3d42VertexPairTarget Align #PB_Structure_AlignC
  coordinateCodeBase.i
  coordinateCodeCapacity.i
  vertexCodeBase.i
  vertexCodeCapacity.i
  coordinateUniformBase.i
  coordinateUniformCapacity.i
  vertexUniformBase.i
  vertexUniformCapacity.i
  viewportWidth.i
  viewportHeight.i
  viewportDepthTransform.i
  dropVaryings.i           ; a bit per Location the fragment stage does not read
  inputCount.i
  inputs.i
EndStructure

Structure AvkIrV3d42VertexPairResult Align #PB_Structure_AlignC
  coordinateCodeBytes.i
  vertexCodeBytes.i
  coordinateUniformWords.i
  vertexUniformWords.i
  inputSlots.i
  varyingComponents.i
  halfWidthEighths.i
  halfHeightEighths.i
EndStructure

; Lowering already owns the module-level instruction, uniform and SSA scratch
; arrays below, so it is deliberately serialized.  Keep the not-yet-published
; result in the same scratch domain.  The current A64 gate observed that fields
; written through a helper into a procedure-local structure were not retained
; at publication; the compiler cause and other targets remain unproven.  The
; caller still observes an all-or-nothing result because this record is copied
; only after every semantic and destination validation has succeeded.
Global avk42PendingResult.AvkIrV3d42Result
Global avk42VertexPlanPending.AvkIrV3d42VertexPlan
Global avk42VertexPairPending.AvkIrV3d42VertexPairResult
Global Dim avk42VertexCsScratch.i[#ANVIL_IR_V3D42_CODE_BYTES / 8]
Global Dim avk42VertexVsScratch.i[#ANVIL_IR_V3D42_CODE_BYTES / 8]
Global Dim avk42VertexCsUniform.l[#ANVIL_IR_V3D42_UNIFORM_WORDS]
Global Dim avk42VertexVsUniform.l[#ANVIL_IR_V3D42_UNIFORM_WORDS]
Global Dim avk42VertexGraphUsed.i[193]
Global Dim avk42VertexGraphReg.i[193]
Global Dim avk42VertexGraphUses.i[193]

Global avk42Error.i = 0
Global avk42SourceId.i = 0
Global avk42SourceOpcode.i = 0
Global avk42Stage.i = 0
Global Dim avk42CodeScratch.i[#ANVIL_IR_V3D42_CODE_BYTES / 8]
Global Dim avk42UniformScratch.l[#ANVIL_IR_V3D42_UNIFORM_WORDS]
Global Dim avk42Reg.i[772]       ; (id 0..192) x four lanes
Global Dim avk42Count.i[193]
Global Dim avk42InputUsed.i[#ANVIL_IR_V3D42_MAX_IO]
Global Dim avk42InputValueId.i[#ANVIL_IR_V3D42_MAX_IO]
Global Dim avk42Live.a[193]
Global avk42NextReg.i = 0
Global avk42Reuse.i = 0
Global avk42FixedRegs.i = 0
Global Dim avk42Occupied.a[64]
Global Dim avk42Needed.a[193]
Global avk42UniformCount.i = 0
Global avk42StoreNode.i = -1
Global avk42StoreVariable.i = 0
Global avk42StoreMember.i = -1
Global avk42HasSample.i = 0
; Keep live fragment payloads above the fixed TMU registers rf0..13.
#AVK42_FRAG_Z = 14
#AVK42_FRAG_RECIP_W = 15
#AVK42_FRAG_W = 16
#AVK42_MAP_DX = 17         ; the slopes of a depth the program maps itself
#AVK42_MAP_DY = 18

#AVK42_INTERP_LINEAR = 0    ; in screen space, or W is the same everywhere
#AVK42_INTERP_SMOOTH = 1    ; perspective
#AVK42_INTERP_FLAT   = 2    ; the first vertex's value
; A depth from the QPU, one per pixel. Mesa v3d_compiler.h: TLB_TYPE_DEPTH,
; TLB_V42_DEPTH_TYPE_PER_PIXEL and TLB_SAMPLE_MODE_PER_PIXEL.
#AVK42_TLB_DEPTH = $FFFFFF8C
; The rasterizer's own depth, passed on: TLB_V42_DEPTH_TYPE_INVARIANT.
#AVK42_TLB_DEPTH_PASS = $FFFFFF84
Global avk42DirectValue.i = 0
Global avk42DirectKind.i = 0

#ANVIL_IR_V3D42_DIRECT_NONE    = 0
#ANVIL_IR_V3D42_DIRECT_VARYING = 1
#ANVIL_IR_V3D42_DIRECT_PUSH    = 2
#ANVIL_IR_V3D42_DIRECT_CONST   = 3

Procedure.i AnvilVkIrV3d42Error() : ProcedureReturn avk42Error : EndProcedure
Procedure.i AnvilVkIrV3d42SourceId() : ProcedureReturn avk42SourceId : EndProcedure
Procedure.i AnvilVkIrV3d42SourceOpcode() : ProcedureReturn avk42SourceOpcode : EndProcedure
Procedure.i AnvilVkIrV3d42Stage() : ProcedureReturn avk42Stage : EndProcedure

Procedure.i avk42Fail(code.i, id.i, opcode.i, stage.i)
  avk42Error = code : avk42SourceId = id : avk42SourceOpcode = opcode : avk42Stage = stage
  ProcedureReturn code
EndProcedure

Procedure avk42ClearResult(*r.AvkIrV3d42Result)
  If *r = 0 : ProcedureReturn 0 : EndIf
  *r\registerCount = 0 : *r\readsCentreW = 0 : *r\writesSampleMask = 0
  *r\codeBytes = 0 : *r\uniformWords = 0 : *r\pushFirstWord = -1
  *r\pushRWord = -1 : *r\pushGWord = -1 : *r\pushBWord = -1 : *r\pushAWord = -1
  *r\uniformAddressWord = -1 : *r\uniformConfigWord = -1 : *r\uniformLoadCount=0
  *r\textureStateWord = -1 : *r\samplerStateWord = -1 : *r\tlbConfigWord = -1
EndProcedure

Procedure.i avk42IoAt(base.i, index.i)
  ProcedureReturn base + (index * SizeOf(AvkIrV3d42Io))
EndProcedure

Procedure.i avk42Components(*m.AvkIrModule, typeId.i)
  Protected *t.AvkIrType = avkIrFindType(*m, typeId)
  If *t = 0 : ProcedureReturn 0 : EndIf
  If *t\kind = #ANVIL_IR_TYPE_FLOAT : ProcedureReturn 1 : EndIf
  If *t\kind = #ANVIL_IR_TYPE_INT And *t\width = 32 : ProcedureReturn 1 : EndIf
  If *t\kind = #ANVIL_IR_TYPE_VECTOR : ProcedureReturn *t\componentCount : EndIf
  ProcedureReturn 0
EndProcedure

Procedure.i avk42Decoration(*m.AvkIrModule, id.i, member.i, kind.i)
  Protected i.i
  Protected *d.AvkIrDecoration
  i = 0
  While i < *m\decorationCount
    *d = avkIrDecorationAt(*m, i)
    If *d\sourceId = id And *d\member = member And *d\kind = kind
      ProcedureReturn *d\value
    EndIf
    i = i + 1
  Wend
  ProcedureReturn -1
EndProcedure

Procedure.i avk42PointerSelection(*m.AvkIrModule, pointerId.i, *varOut, *memberOut)
  Protected *v.AvkIrVariable = avkIrFindVariable(*m, pointerId)
  Protected *n.AvkIrNode
  Protected *c.AvkIrConstant
  If *v <> 0
    PokeI(*varOut, *v\sourceId) : PokeI(*memberOut, -1)
    ProcedureReturn *v\pointerType
  EndIf
  *n = avkIrFindNode(*m, pointerId)
  If *n = 0 : ProcedureReturn 0 : EndIf
  If *n\kind <> #ANVIL_IR_OP_ACCESS_CHAIN : ProcedureReturn 0 : EndIf
  *v = avkIrFindVariable(*m, *n\operand0)
  *c = avkIrFindConstant(*m, *n\operand1)
  If *v = 0 Or *c = 0 : ProcedureReturn 0 : EndIf
  PokeI(*varOut, *v\sourceId) : PokeI(*memberOut, *c\word0)
  ProcedureReturn *n\resultType
EndProcedure

Procedure.i avk42SelectionComponents(*m.AvkIrModule, variableId.i, member.i)
  Protected *v.AvkIrVariable = avkIrFindVariable(*m, variableId)
  Protected *p.AvkIrType
  Protected *s.AvkIrType
  Protected typeId.i
  If *v = 0 : ProcedureReturn 0 : EndIf
  *p = avkIrFindType(*m, *v\pointerType)
  If *p = 0 : ProcedureReturn 0 : EndIf
  If *p\kind <> #ANVIL_IR_TYPE_POINTER : ProcedureReturn 0 : EndIf
  typeId = *p\pointeeType
  If member >= 0
    *s = avkIrFindType(*m, typeId)
    If *s = 0 : ProcedureReturn 0 : EndIf
    If *s\kind <> #ANVIL_IR_TYPE_STRUCT Or member >= *s\memberCount : ProcedureReturn 0 : EndIf
    typeId = avkIrMemberType(*s, member)
  EndIf
  ProcedureReturn avk42Components(*m, typeId)
EndProcedure

Procedure.i avk42FindIo(base.i, count.i, variableId.i, member.i)
  Protected i.i
  Protected *io.AvkIrV3d42Io
  i = 0
  While i < count
    *io = avk42IoAt(base, i)
    If *io\variableId = variableId And *io\member = member : ProcedureReturn *io : EndIf
    i = i + 1
  Wend
  ProcedureReturn 0
EndProcedure

Procedure.i avk42ValidateIoStage(*m.AvkIrModule, base.i, count.i, storage.i, isOutput.i, stage.i)
  Protected i.i
  Protected j.i
  Protected comps.i
  Protected *io.AvkIrV3d42Io
  Protected *other.AvkIrV3d42Io
  Protected *v.AvkIrVariable
  If count < 0 Or count > #ANVIL_IR_V3D42_MAX_IO : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, 0, 0, stage) : EndIf
  If count > 0 And (base = 0 Or (base & 7) <> 0) : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, 0, 0, stage) : EndIf
  i = 0
  While i < count
    *io = avk42IoAt(base, i)
    *v = avkIrFindVariable(*m, *io\variableId)
    If *v = 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, *io\variableId, #ANVIL_IR_SPV_VARIABLE, stage) : EndIf
    If *v\storageClass <> storage : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, *io\variableId, *v\sourceOpcode, stage) : EndIf
    comps = avk42SelectionComponents(*m, *io\variableId, *io\member)
    If comps < 1 Or comps <> *io\components : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, *io\variableId, *v\sourceOpcode, stage) : EndIf
    If *io\firstSlot < 0 Or (*io\firstSlot + comps - 1) > #ANVIL_IR_V3D42_MAX_SLOT : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_RANGE, *io\variableId, *v\sourceOpcode, stage) : EndIf
    j = 0
    While j < i
      *other = avk42IoAt(base, j)
      If *other\variableId = *io\variableId : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, *io\variableId, *v\sourceOpcode, stage) : EndIf
      If *io\firstSlot < (*other\firstSlot + *other\components) And *other\firstSlot < (*io\firstSlot + *io\components)
        ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, *io\variableId, *v\sourceOpcode, stage)
      EndIf
      j = j + 1
    Wend
    i = i + 1
  Wend
  ProcedureReturn 0
EndProcedure

; Preserve the original fragment-lowerer contract and stage-2 provenance.
Procedure.i avk42ValidateIo(*m.AvkIrModule, base.i, count.i, storage.i, isOutput.i)
  ProcedureReturn avk42ValidateIoStage(*m, base, count, storage, isOutput, 2)
EndProcedure

Procedure.i avk42RangeEnd(base.i, bytes.i)
  If base <= 0 Or bytes <= 0 Or base > ($7FFFFFFFFFFFFFFF - bytes) : ProcedureReturn 0 : EndIf
  ProcedureReturn base + bytes
EndProcedure

Procedure.i avk42RangesOverlap(a.i, an.i, b.i, bn.i)
  Protected ae.i = avk42RangeEnd(a, an)
  Protected be.i = avk42RangeEnd(b, bn)
  If ae = 0 Or be = 0 : ProcedureReturn -1 : EndIf
  If a < be And b < ae : ProcedureReturn 1 : EndIf
  ProcedureReturn 0
EndProcedure

Procedure.i avk42ValidateResourceUse(*m.AvkIrModule, *t.AvkIrV3d42Target, *r.AvkIrV3d42Result)
  Protected usesPush.i = Bool(*r\pushFirstWord >= 0)
  Protected usesUniform.i = Bool(*r\uniformAddressWord >= 0)
  Protected usesTexture.i = Bool(*r\textureStateWord >= 0)
  ; These are independent. Arithmetic may combine one push load with one UBO
  ; load or one sample, and each stream occurrence has its own returned word
  ; metadata. Unsupported multiplicity is refused from live SSA before emit.
  If usesPush = 0
    If *t\pushWordCount <> 0 Or *t\push0 <> 0 Or *t\push1 <> 0 Or *t\push2 <> 0 Or *t\push3 <> 0
      ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, *m\entryFunctionId, *m\entryFunctionOpcode, 6)
    EndIf
  EndIf
  If usesUniform = 0 And *t\uniformBlockAddress <> 0
    ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, *m\entryFunctionId, *m\entryFunctionOpcode, 6)
  EndIf
  If usesTexture = 0 And (*t\textureStateAddress <> 0 Or *t\samplerStateAddress <> 0)
    ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, *m\entryFunctionId, *m\entryFunctionOpcode, 6)
  EndIf
  If *t\role = #ANVIL_IR_V3D42_ROLE_VERTEX And *t\tlbConfig <> 0
    ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, *m\entryFunctionId, *m\entryFunctionOpcode, 6)
  EndIf
  ProcedureReturn 0
EndProcedure

Procedure.i avk42AppendUniform(value.i)
  If avk42UniformCount >= #ANVIL_IR_V3D42_UNIFORM_WORDS : ProcedureReturn -1 : EndIf
  avk42UniformScratch[avk42UniformCount] = value & $FFFFFFFF
  avk42UniformCount = avk42UniformCount + 1
  ProcedureReturn avk42UniformCount - 1
EndProcedure

Procedure.i avk42Alloc(comps.i, id.i, opcode.i)
  Protected first.i=avk42NextReg,k.i,free.i
  If comps<1 Or comps>4 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_RANGE,id,opcode,4) : EndIf
  If avk42Reuse<>0
    first=avk42FixedRegs
    While first+comps-1<=#ANVIL_IR_V3D42_MAX_REG
      free=1
      For k=0 To comps-1
        If avk42Occupied[first+k]<>0 : free=0 : EndIf
      Next
      If free<>0 : Break : EndIf
      first=first+1
    Wend
  EndIf
  If first+comps-1>#ANVIL_IR_V3D42_MAX_REG
    ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_RANGE,id,opcode,4)
  EndIf
  If avk42Reuse<>0
    For k=0 To comps-1 : avk42Occupied[first+k]=1 : Next
  EndIf
  If first+comps>avk42NextReg : avk42NextReg=first+comps : EndIf
  ProcedureReturn first
EndProcedure

; Reclaim only at complete SSA operation boundaries. Constants stay cached;
; future operands and the deferred output keep all their aliased lanes live.
; Unpublished temporary registers become free after their producer completes.
Procedure avk42Reclaim(*m.AvkIrModule,nextNode.i)
  Protected i.i,k.i,id.i,reg.i
  Protected *n.AvkIrNode
  If avk42Reuse=0 : ProcedureReturn : EndIf
  For i=0 To 192 : avk42Needed[i]=0 : Next
  If avk42DirectValue>0 : avk42Needed[avk42DirectValue]=1 : EndIf
  ; Every output is written at the end, wherever its Store stands.
  For i=0 To *m\nodeCount-1
    *n=avkIrNodeAt(*m,i)
    If *n\kind=#ANVIL_IR_OP_STORE And *n\operand1>0 And *n\operand1<=192 : avk42Needed[*n\operand1]=1 : EndIf
  Next
  ; Repeated input loads borrow this cache without another varying FIFO read.
  For i=0 To #ANVIL_IR_V3D42_MAX_IO-1
    id=avk42InputValueId[i]
    If id>0 And id<=192 : avk42Needed[id]=1 : EndIf
  Next
  For i=nextNode To *m\nodeCount-1
    *n=avkIrNodeAt(*m,i)
    If *n\sourceId=0 Or avk42Live[*n\sourceId]<>0
      For k=0 To *n\operandCount-1
        id=avkIrOperand(*n,k)
        If id>0 And id<=192 : avk42Needed[id]=1 : EndIf
      Next
    EndIf
  Next
  For i=0 To #ANVIL_IR_V3D42_MAX_REG
    avk42Occupied[i]=0
    If i<avk42FixedRegs : avk42Occupied[i]=1 : EndIf
  Next
  For id=1 To 192
    If avk42Count[id]>0
      If avk42Needed[id]=0 And avkIrFindConstant(*m,id)=0
        avk42Count[id]=0
      Else
        For k=0 To avk42Count[id]-1
          reg=avk42Reg[id*4+k]
          If reg>=0 And reg<=#ANVIL_IR_V3D42_MAX_REG : avk42Occupied[reg]=1 : EndIf
        Next
      EndIf
    EndIf
  Next
EndProcedure

Procedure avk42SetRegs(id.i, count.i, r0.i, r1.i, r2.i, r3.i)
  avk42Count[id] = count
  avk42Reg[(id * 4)] = r0 : avk42Reg[(id * 4) + 1] = r1
  avk42Reg[(id * 4) + 2] = r2 : avk42Reg[(id * 4) + 3] = r3
EndProcedure

Procedure.i avk42EmitScalarConstant(*m.AvkIrModule, id.i)
  Protected *c.AvkIrConstant = avkIrFindConstant(*m, id)
  Protected *t.AvkIrType
  Protected first.i
  Protected r.i
  If avk42Count[id] > 0 : ProcedureReturn 0 : EndIf
  If *c = 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, id, 0, 5) : EndIf
  *t = avkIrFindType(*m, *c\typeId)
  If *t = 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, id, *c\sourceOpcode, 5) : EndIf
  If *t\kind <> #ANVIL_IR_TYPE_FLOAT And *t\kind <> #ANVIL_IR_TYPE_INT And *t\kind <> #ANVIL_IR_TYPE_BOOL : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, id, *c\sourceOpcode, 5) : EndIf
  first = avk42Alloc(1, id, *c\sourceOpcode) : If first < 0 : ProcedureReturn first : EndIf
  If avk42AppendUniform(*c\word0) < 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_RANGE, id, *c\sourceOpcode, 5) : EndIf
  r = V3dQpuNopSig(#V3DQ_SIG_LDUNIFRF, first, 0) : If r <> 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ENCODE, id, *c\sourceOpcode, 5) : EndIf
  avk42SetRegs(id, 1, first, 0, 0, 0)
  ProcedureReturn 0
EndProcedure

Procedure.i avk42EmitConstant(*m.AvkIrModule, id.i)
  Protected *c.AvkIrConstant = avkIrFindConstant(*m, id)
  Protected *t.AvkIrType
  Protected k.i
  Protected cid.i
  Protected r.i
  If avk42Count[id] > 0 : ProcedureReturn 0 : EndIf
  If *c = 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, id, 0, 5) : EndIf
  *t = avkIrFindType(*m, *c\typeId)
  If *t\kind = #ANVIL_IR_TYPE_FLOAT Or *t\kind = #ANVIL_IR_TYPE_INT Or *t\kind = #ANVIL_IR_TYPE_BOOL : ProcedureReturn avk42EmitScalarConstant(*m, id) : EndIf
  If *t\kind <> #ANVIL_IR_TYPE_VECTOR : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, id, *c\sourceOpcode, 5) : EndIf
  k = 0
  While k < *c\componentCount
    cid = avkIrConstantComponent(*c, k)
    r = avk42EmitScalarConstant(*m, cid) : If r <> 0 : ProcedureReturn r : EndIf
    avk42Reg[(id * 4) + k] = avk42Reg[cid * 4]
    k = k + 1
  Wend
  avk42Count[id] = *c\componentCount
  ProcedureReturn 0
EndProcedure


; Materialized logical values are canonical 0/1. Selection uses integer MOV,
; preserving selected float/int bits (including signed zero and NaN payloads).
; Ordered comparison follows V3D FCMP/PUSHN; greater reverses the inputs.
Procedure.i avk42EmitLogical(*m.AvkIrModule,*n.AvkIrNode)
  Protected lanes.i,first.i,k.i,id.i,rc.i,a.i,b.i,c.i,temp.i,ci.i
  Protected compareOp.i=#V3DQ_A_FCMP,pushFlag.i=#V3DQ_PF_PUSHN,trueCond.i=#V3DQ_COND_IFA
  Protected selectValue.i=Bool(*n\kind=#ANVIL_IR_OP_SELECT Or *n\kind=#ANVIL_IR_OP_BRANCH_SELECT)
  If *n\kind=#ANVIL_IR_OP_SMOD
    lanes=1
  ElseIf selectValue
    lanes=avkIrSelectableLanes(*m,*n\resultType)
  Else
    lanes=avkIrBoolLanes(*m,*n\resultType)
  EndIf
  If lanes<1 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED,*n\sourceId,*n\sourceOpcode,5) : EndIf
  If *n\kind=#ANVIL_IR_OP_IEQUAL Or *n\kind=#ANVIL_IR_OP_INOT_EQUAL Or *n\kind=#ANVIL_IR_OP_LOGICAL_EQUAL
    compareOp=#V3DQ_A_XOR : pushFlag=#V3DQ_PF_PUSHZ
    If *n\kind=#ANVIL_IR_OP_INOT_EQUAL : trueCond=#V3DQ_COND_IFNA : EndIf
  EndIf
  For k=0 To *n\operandCount-1
    id=avkIrOperand(*n,k)
    If avk42Count[id]=0
      rc=avk42EmitConstant(*m,id)
      If rc<>0 : ProcedureReturn rc : EndIf
    EndIf
    If avk42Count[id]<>lanes
      If selectValue=0 Or k<>0 Or avk42Count[id]<>1
        ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED,*n\sourceId,*n\sourceOpcode,5)
      EndIf
    EndIf
  Next
  first=avk42Alloc(lanes,*n\sourceId,*n\sourceOpcode)
  If first<0 : ProcedureReturn first : EndIf
  For k=0 To lanes-1
    ci=k
    If selectValue And avk42Count[*n\operand0]=1 : ci=0 : EndIf
    a=avk42Reg[*n\operand0*4+ci]
    If *n\operandCount>1 : b=avk42Reg[*n\operand1*4+k] : EndIf
    If *n\kind=#ANVIL_IR_OP_SMOD Or *n\kind=#ANVIL_IR_OP_LOGICAL_NOT
      ; For divisor +2 the signed modulo is the low bit, including negative dividends.
      compareOp=#V3DQ_A_AND
      If *n\kind=#ANVIL_IR_OP_LOGICAL_NOT : compareOp=#V3DQ_A_XOR : EndIf
      V3dQpuReset()
      V3dQpuAdd(compareOp,first+k,0,#V3DQ_MUX_A,#V3DQ_MUX_B)
      V3dQpuRaddr(a,0)
      rc=V3dQpuSmallImm(1)
      If rc=0 : rc=V3dQpuEmit() : EndIf
    ElseIf *n\kind=#ANVIL_IR_OP_LOGICAL_NOT_EQUAL
      rc=V3dQpuAdd2(#V3DQ_A_XOR,first+k,0,#V3DQ_MUX_A,#V3DQ_MUX_B,a,b)
    ElseIf *n\kind=#ANVIL_IR_OP_LOGICAL_OR
      rc=V3dQpuAdd2(#V3DQ_A_OR,first+k,0,#V3DQ_MUX_A,#V3DQ_MUX_B,a,b)
    ElseIf selectValue
      c=avk42Reg[*n\operand2*4+k]
      V3dQpuReset()
      V3dQpuAdd(#V3DQ_A_OR,#V3DQ_WADDR_NOP,1,#V3DQ_MUX_A,#V3DQ_MUX_A)
      V3dQpuRaddr(a,0)
      V3dQpuFlags(0,0,#V3DQ_PF_PUSHZ,0,0,0)
      rc=V3dQpuEmit()
      If rc=0 : rc=V3dQpuMov(first+k,0,#V3DQ_MUX_A,c) : EndIf
      If rc=0
        V3dQpuReset()
        V3dQpuMul(#V3DQ_M_MOV,first+k,0,#V3DQ_MUX_A,0)
        V3dQpuRaddr(b,0)
        V3dQpuFlags(0,#V3DQ_COND_IFNA,0,0,0,0)
        rc=V3dQpuEmit()
      EndIf
    ElseIf *n\kind=#ANVIL_IR_OP_FORD_LESS Or *n\kind=#ANVIL_IR_OP_FORD_GREATER Or *n\kind=#ANVIL_IR_OP_IEQUAL Or *n\kind=#ANVIL_IR_OP_INOT_EQUAL Or *n\kind=#ANVIL_IR_OP_LOGICAL_EQUAL
      If *n\kind=#ANVIL_IR_OP_FORD_GREATER : temp=a : a=b : b=temp : EndIf
      V3dQpuReset()
      V3dQpuAdd(compareOp,#V3DQ_WADDR_NOP,1,#V3DQ_MUX_A,#V3DQ_MUX_B)
      V3dQpuRaddr(a,b)
      V3dQpuFlags(0,0,pushFlag,0,0,0)
      rc=V3dQpuEmit()
      If rc=0 : rc=V3dQpuMovImm(first+k,0,0) : EndIf
      If rc=0
        V3dQpuReset()
        V3dQpuMul(#V3DQ_M_MOV,first+k,0,#V3DQ_MUX_B,0)
        rc=V3dQpuSmallImm(1)
        V3dQpuFlags(0,trueCond,0,0,0,0)
        If rc=0 : rc=V3dQpuEmit() : EndIf
      EndIf
    Else
      ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED,*n\sourceId,*n\sourceOpcode,5)
    EndIf
    If rc<>0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ENCODE,*n\sourceId,*n\sourceOpcode,5) : EndIf
  Next
  avk42SetRegs(*n\sourceId,lanes,first,first+1,first+2,first+3)
  ProcedureReturn 0
EndProcedure

Procedure.i avk42EmitLdvpm(slot.i, reg.i)
  ProcedureReturn V3dQpuLdvpm(#V3DQ_A_LDVPMV_IN, reg, #V3DQ_MUX_A, slot)
EndProcedure

Procedure.i avk42EmitStvpm(slot.i, reg.i)
  ProcedureReturn V3dQpuStvpm(#V3DQ_A_STVPMV, #V3DQ_MUX_A, #V3DQ_MUX_B, slot, reg)
EndProcedure

; How the hardware has to interpolate one fragment input.
Procedure.i avk42Interpolation(*m.AvkIrModule, *t.AvkIrV3d42Target, variableId.i)
  If avk42Decoration(*m, variableId, -1, #ANVIL_IR_DEC_FLAT) >= 0 : ProcedureReturn #AVK42_INTERP_FLAT : EndIf
  If *t\perspective = 0 Or avk42Decoration(*m, variableId, -1, #ANVIL_IR_DEC_NO_PERSPECTIVE) >= 0 : ProcedureReturn #AVK42_INTERP_LINEAR : EndIf
  ProcedureReturn #AVK42_INTERP_SMOOTH
EndProcedure

; One interpolated input into fresh registers, for the value of node id.
; LDVARY leaves the slope in the register and the constant part in r5: a
; smooth value is slope * W + r5, a linear one slope + r5, a flat one r5.
Procedure.i avk42FetchInput(comps.i, id.i, opcode.i, mode.i)
  Protected first.i, k.i, rc.i
  first = avk42Alloc(comps, id, opcode) : If first < 0 : ProcedureReturn first : EndIf
  For k = 0 To comps - 1
    rc = V3dQpuNopSig(#V3DQ_SIG_LDVARY, first + k, 0)
    If rc = 0 : rc = V3dQpuNop() : EndIf
    If mode = #AVK42_INTERP_FLAT
      If rc = 0 : rc = V3dQpuAdd2(#V3DQ_A_OR, first + k, 0, #V3DQ_MUX_R5, #V3DQ_MUX_R5, 0, 0) : EndIf
    Else
      If mode = #AVK42_INTERP_SMOOTH And rc = 0
        V3dQpuReset() : V3dQpuMul(#V3DQ_M_FMUL, first + k, 0, #V3DQ_MUX_A, #V3DQ_MUX_B) : V3dQpuRaddr(first + k, #AVK42_FRAG_W) : rc = V3dQpuEmit()
      EndIf
      If rc = 0 : rc = V3dQpuAdd2(#V3DQ_A_FADD, first + k, 0, #V3DQ_MUX_A, #V3DQ_MUX_R5, first + k, 0) : EndIf
    EndIf
    If rc <> 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ENCODE, id, opcode, 5) : EndIf
  Next
  avk42SetRegs(id, comps, first, first + 1, first + 2, first + 3)
  ProcedureReturn 0
EndProcedure

; Fetch every input in front of ioIndex that has not been read yet, each for
; the first live load that names it.
Procedure.i avk42FetchEarlierInputs(*m.AvkIrModule, *t.AvkIrV3d42Target, ioIndex.i)
  Protected k.i, i.i, rc.i, variableId.i, member.i
  Protected *io.AvkIrV3d42Io, *n.AvkIrNode
  For k = 0 To ioIndex - 1
    If avk42InputValueId[k] <> 0 : Continue : EndIf
    *io = avk42IoAt(*t\inputs, k)
    For i = 0 To *m\nodeCount - 1
      *n = avkIrNodeAt(*m, i)
      If *n\kind <> #ANVIL_IR_OP_LOAD Or avk42Live[*n\sourceId] = 0 : Continue : EndIf
      variableId = 0 : member = -1
      If avk42PointerSelection(*m, *n\operand0, @variableId, @member) = 0 Or variableId <> *io\variableId Or member <> *io\member : Continue : EndIf
      rc = avk42FetchInput(*io\components, *n\sourceId, *n\sourceOpcode, avk42Interpolation(*m, *t, variableId)) : If rc <> 0 : ProcedureReturn rc : EndIf
      avk42InputValueId[k] = *n\sourceId
      Break
    Next
    If avk42InputValueId[k] = 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, *io\variableId, #ANVIL_IR_SPV_LOAD, 5) : EndIf
  Next
  ProcedureReturn 0
EndProcedure

Procedure.i avk42EmitLoad(*m.AvkIrModule, *t.AvkIrV3d42Target, *n.AvkIrNode, *r.AvkIrV3d42Result)
  Protected variableId.i
  Protected member.i
  Protected pointerType.i
  Protected comps.i
  Protected first.i
  Protected k.i
  Protected rc.i
  Protected pos.i
  Protected ioIndex.i
  Protected priorId.i
  Protected *v.AvkIrVariable
  Protected *io.AvkIrV3d42Io
  pointerType = avk42PointerSelection(*m, *n\operand0, @variableId, @member)
  If pointerType = 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, *n\sourceId, *n\sourceOpcode, 5) : EndIf
  comps = avk42Components(*m, *n\resultType)
  *v = avkIrFindVariable(*m, variableId)
  If *v\storageClass = #ANVIL_IR_STORAGE_UNIFORM_CONSTANT
    ; The combined image handle is semantic only. ImageSample emits the TMU.
    avk42Count[*n\sourceId] = 0
    ProcedureReturn 0
  EndIf
  If *v\storageClass = #ANVIL_IR_STORAGE_INPUT And avk42Decoration(*m, variableId, -1, #ANVIL_IR_DEC_BUILTIN) = #ANVIL_IR_BUILTIN_FRAG_COORD
    first = avk42Alloc(comps, *n\sourceId, *n\sourceOpcode)
    If first < 0 : ProcedureReturn first : EndIf
    For k = 0 To comps - 1
      pos = k
      If member >= 0 : pos = member : EndIf
      Select pos
        Case 0 : rc = V3dQpuAdd0(#V3DQ_A_FXCD, first + k, 0)
        Case 1 : rc = V3dQpuAdd0(#V3DQ_A_FYCD, first + k, 0)
        Case 2 : rc = V3dQpuAdd2(#V3DQ_A_OR, first + k, 0, #V3DQ_MUX_A, #V3DQ_MUX_A, #AVK42_FRAG_Z, 0)
        Case 3 : rc = V3dQpuAdd2(#V3DQ_A_OR, first + k, 0, #V3DQ_MUX_A, #V3DQ_MUX_A, #AVK42_FRAG_RECIP_W, 0)
        Default : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, variableId, *n\sourceOpcode, 5)
      EndSelect
      If rc <> 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ENCODE, *n\sourceId, *n\sourceOpcode, 5) : EndIf
    Next
    avk42SetRegs(*n\sourceId, comps, first, first + 1, first + 2, first + 3)
    ProcedureReturn 0
  EndIf
  If *v\storageClass = #ANVIL_IR_STORAGE_INPUT
    *io = avk42FindIo(*t\inputs, *t\inputCount, variableId, member)
    If *io = 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, variableId, *n\sourceOpcode, 5) : EndIf
    ioIndex = (*io - *t\inputs) / SizeOf(AvkIrV3d42Io)
    avk42InputUsed[ioIndex] = 1
    priorId = avk42InputValueId[ioIndex]
    If priorId > 0
      ; OpLoad of the same input variable is the same semantic value for this
      ; invocation. Reuse its assigned registers; issuing LDVARY again would
      ; consume the next FIFO positions and silently change the shader.
      avk42SetRegs(*n\sourceId, avk42Count[priorId], avk42Reg[priorId * 4], avk42Reg[(priorId * 4) + 1], avk42Reg[(priorId * 4) + 2], avk42Reg[(priorId * 4) + 3])
      ProcedureReturn 0
    EndIf
    If *t\role = #ANVIL_IR_V3D42_ROLE_FRAGMENT And ioIndex > 0
      ; The hardware hands the inputs over in one order, that of the table. One
      ; the shader reads later but that stands before this one is fetched now.
      rc = avk42FetchEarlierInputs(*m, *t, ioIndex) : If rc <> 0 : ProcedureReturn rc : EndIf
    EndIf
    If *t\role = #ANVIL_IR_V3D42_ROLE_FRAGMENT And avk42DirectKind = #ANVIL_IR_V3D42_DIRECT_VARYING And *n\sourceId = avk42DirectValue And comps = 4 And avk42Interpolation(*m, *t, variableId) = #AVK42_INTERP_LINEAR
      ; Preserve the silicon-proven direct pass-through program byte for byte:
      ; the varying signal writes rf0..rf3 and interpolation correction writes
      ; rf4..rf7. Computed graphs use the generic allocator below.
      k = 0 : rc = 0
      While k < 4 And rc = 0
        rc = V3dQpuNopSig(#V3DQ_SIG_LDVARY, k, 0)
        If rc = 0 : rc = V3dQpuNop() : EndIf
        If rc = 0 : rc = V3dQpuAdd2(#V3DQ_A_FADD, 4 + k, 0, #V3DQ_MUX_A, #V3DQ_MUX_R5, k, 0) : EndIf
        k = k + 1
      Wend
      If rc <> 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ENCODE, *n\sourceId, *n\sourceOpcode, 5) : EndIf
      avk42SetRegs(*n\sourceId, 4, 4, 5, 6, 7)
      avk42InputValueId[ioIndex] = *n\sourceId
      If avk42NextReg < 8 : avk42NextReg = 8 : EndIf
      ProcedureReturn 0
    EndIf
    If *t\role = #ANVIL_IR_V3D42_ROLE_FRAGMENT And avk42HasSample <> 0 And *t\inputCount = 1 And comps = 2 And avk42Interpolation(*m, *t, variableId) = #AVK42_INTERP_LINEAR
      k = 0 : rc = 0
      While k < 2 And rc = 0
        rc = V3dQpuNopSig(#V3DQ_SIG_LDVARY, 10 + k, 0)
        If rc = 0 : rc = V3dQpuNop() : EndIf
        If rc = 0 : rc = V3dQpuAdd2(#V3DQ_A_FADD, 12 + k, 0, #V3DQ_MUX_A, #V3DQ_MUX_R5, 10 + k, 0) : EndIf
        k = k + 1
      Wend
      If rc <> 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ENCODE, *n\sourceId, *n\sourceOpcode, 5) : EndIf
      avk42SetRegs(*n\sourceId, 2, 12, 13, 0, 0)
      avk42InputValueId[ioIndex] = *n\sourceId
      If avk42NextReg < 14 : avk42NextReg = 14 : EndIf
      ProcedureReturn 0
    EndIf
    If *t\role = #ANVIL_IR_V3D42_ROLE_FRAGMENT
      rc = avk42FetchInput(comps, *n\sourceId, *n\sourceOpcode, avk42Interpolation(*m, *t, variableId)) : If rc <> 0 : ProcedureReturn rc : EndIf
      avk42InputValueId[ioIndex] = *n\sourceId
      ProcedureReturn 0
    EndIf
    first = avk42Alloc(comps, *n\sourceId, *n\sourceOpcode) : If first < 0 : ProcedureReturn first : EndIf
    k = 0
    While k < comps
      rc = avk42EmitLdvpm(*io\firstSlot + k, first + k)
      If rc <> 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ENCODE, *n\sourceId, *n\sourceOpcode, 5) : EndIf
      k = k + 1
    Wend
  ElseIf *v\storageClass = #ANVIL_IR_STORAGE_PUSH_CONSTANT
    Define scalarOffset.i = -1
    If comps = 1 : scalarOffset = avkIrBlockScalarOffset(*m,variableId,member) : EndIf
    If scalarOffset < 0 Or scalarOffset > 12
      If member<>0 Or avkIrBlockVec4Offset(*m,variableId,member)<>0
        ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, variableId, *n\sourceOpcode, 5)
      EndIf
    Else
      ; The stream holds the whole block of four words; a scalar takes its own.
      comps = 4
    EndIf
    If *t\pushWordCount <> comps Or comps <> 4 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, variableId, *n\sourceOpcode, 5) : EndIf
    *r\pushFirstWord = avk42UniformCount
    If avk42DirectKind = #ANVIL_IR_V3D42_DIRECT_PUSH And *n\sourceId = avk42DirectValue And scalarOffset < 0
      ; Legacy direct flat output consumes B,G,R,A. Publish every semantic
      ; component's exact word so the draw path never rediscovers this order.
      first = avk42Alloc(comps, *n\sourceId, *n\sourceOpcode) : If first < 0 : ProcedureReturn first : EndIf
      *r\pushBWord = avk42AppendUniform(*t\push2)
      *r\pushGWord = avk42AppendUniform(*t\push1)
      *r\pushRWord = avk42AppendUniform(*t\push0)
      *r\pushAWord = avk42AppendUniform(*t\push3)
      If *r\pushBWord < 0 Or *r\pushGWord < 0 Or *r\pushRWord < 0 Or *r\pushAWord < 0
        ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_RANGE, *n\sourceId, *n\sourceOpcode, 5)
      EndIf
      k = 0 : rc = 0
      While k < 4 And rc = 0
        rc = V3dQpuNopSig(#V3DQ_SIG_LDUNIFRF, first + k, 0)
        k = k + 1
      Wend
      If rc <> 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ENCODE, *n\sourceId, *n\sourceOpcode, 5) : EndIf
      avk42SetRegs(*n\sourceId, 4, first + 2, first + 1, first, first + 3)
      ProcedureReturn 0
    EndIf
    first = avk42Alloc(comps, *n\sourceId, *n\sourceOpcode) : If first < 0 : ProcedureReturn first : EndIf
    k = 0
    While k < comps
      If k = 0 : pos = avk42AppendUniform(*t\push0) : EndIf
      If k = 1 : pos = avk42AppendUniform(*t\push1) : EndIf
      If k = 2 : pos = avk42AppendUniform(*t\push2) : EndIf
      If k = 3 : pos = avk42AppendUniform(*t\push3) : EndIf
      If k = 0 : *r\pushRWord = pos : EndIf
      If k = 1 : *r\pushGWord = pos : EndIf
      If k = 2 : *r\pushBWord = pos : EndIf
      If k = 3 : *r\pushAWord = pos : EndIf
      rc = V3dQpuNopSig(#V3DQ_SIG_LDUNIFRF, first + k, 0)
      If pos < 0 Or rc <> 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ENCODE, *n\sourceId, *n\sourceOpcode, 5) : EndIf
      k = k + 1
    Wend
    If scalarOffset >= 0
      avk42SetRegs(*n\sourceId, 1, first + scalarOffset / 4, -1, -1, -1)
      ProcedureReturn 0
    EndIf
  ElseIf *v\storageClass = #ANVIL_IR_STORAGE_UNIFORM
    Define uboOffset.i=avkIrBlockVec4Offset(*m,variableId,member),uboIndex.i=*r\uniformLoadCount
    If uboOffset<0 Or uboOffset>#ANVIL_IR_V3D42_UBO_BYTES-16 Or uboIndex>=#ANVIL_IR_V3D42_UBO_LOADS
      ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, variableId, *n\sourceOpcode, 5)
    EndIf
    If comps <> 4 Or *t\uniformBlockAddress <= 0 Or *t\uniformBlockAddress > $FFFFFFFF Or (*t\uniformBlockAddress & 3) <> 0
      ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, variableId, *n\sourceOpcode, 5)
    EndIf
    first = 0
    If avk42HasSample <> 0 Or uboIndex>0
      ; Extra UBO loads and sampled results must own separate live registers.
      ; The legacy direct UBO remains at rf0..3.
      first = avk42Alloc(4, *n\sourceId, *n\sourceOpcode)
      If first < 0 : ProcedureReturn first : EndIf
    ElseIf avk42NextReg < 9
      avk42NextReg = 9
    EndIf
    Define addressWord.i=avk42AppendUniform(*t\uniformBlockAddress+uboOffset)
    If addressWord<0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_RANGE,*n\sourceId,*n\sourceOpcode,5) : EndIf
    rc = V3dQpuNopSig(#V3DQ_SIG_LDUNIFRF, 8, 0) : If rc <> 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ENCODE, *n\sourceId, *n\sourceOpcode, 5) : EndIf
    Define configWord.i=avk42AppendUniform(#ANVIL_IR_V3D42_TMU_VEC4)
    If configWord<0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_RANGE,*n\sourceId,*n\sourceOpcode,5) : EndIf
    If uboIndex=0 : *r\uniformAddressWord=addressWord : *r\uniformConfigWord=configWord : EndIf
    *r\uniformLoadWord[uboIndex]=addressWord : *r\uniformLoadOffset[uboIndex]=uboOffset
    *r\uniformLoadCount=uboIndex+1
    V3dQpuReset() : rc = V3dQpuSig(#V3DQ_SIG_THRSW)
    If rc = 0
      V3dQpuAdd(#V3DQ_A_OR, #V3DQ_WADDR_TMUAU, 1, #V3DQ_MUX_A, #V3DQ_MUX_A) : V3dQpuRaddr(8, 0) : rc = V3dQpuEmit()
    EndIf
    If rc = 0 : rc = V3dQpuNop() : EndIf : If rc = 0 : rc = V3dQpuNop() : EndIf
    k = 0
    While k < 4 And rc = 0 : rc = V3dQpuNopSig(#V3DQ_SIG_LDTMU, first + k, 0) : k = k + 1 : Wend
    If rc <> 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ENCODE, *n\sourceId, *n\sourceOpcode, 5) : EndIf
  Else
    ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, variableId, *n\sourceOpcode, 5)
  EndIf
  avk42SetRegs(*n\sourceId, comps, first, first + 1, first + 2, first + 3)
  If *v\storageClass = #ANVIL_IR_STORAGE_INPUT : avk42InputValueId[ioIndex] = *n\sourceId : EndIf
  ProcedureReturn 0
EndProcedure

; Mark only the SSA values that feed the final fragment/vertex store. The
; legacy front end accepted dead declarations and dead loads; walking every
; node would both regress that contract and waste QPU instructions. This is
; dependency selection at the lowering site, not an after-the-fact peephole.
Procedure avk42BuildLive(*m.AvkIrModule, rootId.i)
  Define i.i
  Define k.i
  Define changed.i
  Define id.i
  Define *n.AvkIrNode
  i = 0
  While i < 193 : avk42Live[i] = 0 : i = i + 1 : Wend
  If rootId > 0 And rootId < 193 : avk42Live[rootId] = 1 : EndIf
  ; A fragment shader's every stored value counts, one per output.
  If *m\stage = #ANVIL_IR_STAGE_FRAGMENT
    For i = 0 To *m\nodeCount - 1
      *n = avkIrNodeAt(*m, i)
      If *n\kind = #ANVIL_IR_OP_STORE And *n\operand1 > 0 And *n\operand1 < 193 : avk42Live[*n\operand1] = 1 : EndIf
    Next
  EndIf
  changed = 1
  While changed <> 0
    changed = 0
    i = 0
    While i < *m\nodeCount
      *n = avkIrNodeAt(*m, i)
      If *n\sourceId > 0 And *n\sourceId < 193 And avk42Live[*n\sourceId] <> 0
        k = 0
        While k < *n\operandCount
          id = avkIrOperand(*n, k)
          If id > 0 And id < 193 And avk42Live[id] = 0
            avk42Live[id] = 1
            changed = 1
          EndIf
          k = k + 1
        Wend
      EndIf
      i = i + 1
    Wend
  Wend
EndProcedure

Procedure.i avk42EmitDirectConstant(*m.AvkIrModule, id.i)
  Define *c.AvkIrConstant = avkIrFindConstant(*m, id)
  Define *lane.AvkIrConstant
  Define cid.i
  Define rc.i
  Define k.i
  Define first.i
  Define pos.i
  If *c = 0 Or *c\componentCount <> 4
    ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, id, 0, 5)
  EndIf
  ; Emit B,G,R,A exactly like the previous direct fragment emitter, then map
  ; those physical registers back to the IR's semantic R,G,B,A lanes. Each
  ; lane is emitted independently even when two lanes name the same SPIR-V
  ; constant id: the legacy program consumes four stream words and performs
  ; four LDUNIFRF instructions, and id-based constant deduplication must not
  ; silently shorten that executable ABI.
  first = avk42Alloc(4, id, *c\sourceOpcode)
  If first < 0 : ProcedureReturn first : EndIf
  k = 0
  While k < 4
    If k = 0 : cid = avkIrConstantComponent(*c, 2) : EndIf
    If k = 1 : cid = avkIrConstantComponent(*c, 1) : EndIf
    If k = 2 : cid = avkIrConstantComponent(*c, 0) : EndIf
    If k = 3 : cid = avkIrConstantComponent(*c, 3) : EndIf
    *lane = avkIrFindConstant(*m, cid)
    If *lane = 0 Or *lane\wordCount <> 1
      ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, cid, *c\sourceOpcode, 5)
    EndIf
    pos = avk42AppendUniform(*lane\word0)
    rc = V3dQpuNopSig(#V3DQ_SIG_LDUNIFRF, first + k, 0)
    If pos < 0 Or rc <> 0
      ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ENCODE, cid, *c\sourceOpcode, 5)
    EndIf
    k = k + 1
  Wend
  avk42SetRegs(id, 4, first + 2, first + 1, first, first + 3)
  ProcedureReturn 0
EndProcedure

Procedure.i avk42EmitSample(*m.AvkIrModule, *t.AvkIrV3d42Target, *n.AvkIrNode, *r.AvkIrV3d42Result)
  Protected first.i
  Protected k.i
  Protected rc.i
  Protected coord.i = *n\operand1
  ; A texel buffer is fetched by one integer; an image takes S and T.
  Protected fetch.i = Bool(*n\kind = #ANVIL_IR_OP_IMAGE_FETCH)
  If avk42Count[coord] = 0
    rc = avk42EmitConstant(*m, coord)
    If rc <> 0 : ProcedureReturn rc : EndIf
  EndIf
  Protected bias.i = 0
  If fetch = 0 And *n\operandCount = 3 : bias = *n\operand2 : EndIf
  If bias <> 0 And avk42Count[bias] = 0
    rc = avk42EmitConstant(*m, bias)
    If rc <> 0 : ProcedureReturn rc : EndIf
  EndIf
  If bias <> 0 And avk42Count[bias] <> 1 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, bias, *n\sourceOpcode, 5) : EndIf
  If avk42Count[coord] <> 2 - fetch : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, coord, *n\sourceOpcode, 5) : EndIf
  If *t\textureStateAddress <= 0 Or *t\textureStateAddress > $FFFFFFFF Or (*t\textureStateAddress & 31) <> 0
    ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, *n\sourceId, *n\sourceOpcode, 5)
  EndIf
  If *t\samplerStateAddress <= 0 Or *t\samplerStateAddress > $FFFFFFFF Or (*t\samplerStateAddress & 31) <> 0
    ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, *n\sourceId, *n\sourceOpcode, 5)
  EndIf
  ; TMU configuration belongs to this request, after any coordinate UBO load.
    *r\textureStateWord = avk42AppendUniform(*t\textureStateAddress)
    If *r\textureStateWord < 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_RANGE, 0, #ANVIL_IR_SPV_IMAGE_SAMPLE_IMPLICIT_LOD, 4) : EndIf
    rc = V3dQpuNopSig(#V3DQ_SIG_WRTMUC, 0, 0)
    *r\samplerStateWord = avk42AppendUniform(*t\samplerStateAddress)
    If *r\samplerStateWord < 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_RANGE, 0, #ANVIL_IR_SPV_IMAGE_SAMPLE_IMPLICIT_LOD, 4) : EndIf
    If rc = 0 : rc = V3dQpuNopSig(#V3DQ_SIG_WRTMUC, 0, 0) : EndIf
    If rc <> 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ENCODE, 0, #ANVIL_IR_SPV_IMAGE_SAMPLE_IMPLICIT_LOD, 4) : EndIf
  If fetch
    rc = V3dQpuAdd2(#V3DQ_A_OR, #V3DQ_WADDR_TMUSF, 1, #V3DQ_MUX_A, #V3DQ_MUX_A, avk42Reg[coord * 4], 0)
  Else
    rc = V3dQpuAdd2(#V3DQ_A_OR, #V3DQ_WADDR_TMUT, 1, #V3DQ_MUX_A, #V3DQ_MUX_A, avk42Reg[(coord * 4) + 1], 0)
    ; The unit adds the shader's bias to the sampler's. S starts the lookup.
    If rc = 0 And bias <> 0 : rc = V3dQpuAdd2(#V3DQ_A_OR, #V3DQ_WADDR_TMUB, 1, #V3DQ_MUX_A, #V3DQ_MUX_A, avk42Reg[bias * 4], 0) : EndIf
    If rc = 0 : rc = V3dQpuAdd2(#V3DQ_A_OR, #V3DQ_WADDR_TMUS, 1, #V3DQ_MUX_A, #V3DQ_MUX_A, avk42Reg[coord * 4], 0) : EndIf
  EndIf
  If rc = 0 : rc = V3dQpuNopSig(#V3DQ_SIG_THRSW, 0, 0) : EndIf
  If rc = 0 : rc = V3dQpuNop() : EndIf : If rc = 0 : rc = V3dQpuNop() : EndIf
  first = 0
  If avk42NextReg < 14 : avk42NextReg = 14 : EndIf
  k = 0 : While k < 4 And rc = 0 : rc = V3dQpuNopSig(#V3DQ_SIG_LDTMU, first + k, 0) : k = k + 1 : Wend
  If rc <> 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ENCODE, *n\sourceId, *n\sourceOpcode, 5) : EndIf
  avk42SetRegs(*n\sourceId, 4, first, first + 1, first + 2, first + 3)
  ProcedureReturn 0
EndProcedure

Procedure.i avk42EmitSmoothStep(*m.AvkIrModule,*n.AvkIrNode)
  Protected edge0.i=*n\operand0,edge1.i=*n\operand1,input.i=*n\operand2
  Protected lanes.i=avkIrFloatLanes(*m,*n\resultType)
  Protected first.i,temp.i,constants.i,k.i,rc.i
  If avk42Count[edge0]=0 : rc=avk42EmitConstant(*m,edge0) : If rc<>0 : ProcedureReturn rc : EndIf : EndIf
  If avk42Count[edge1]=0 : rc=avk42EmitConstant(*m,edge1) : If rc<>0 : ProcedureReturn rc : EndIf : EndIf
  If avk42Count[input]=0 : rc=avk42EmitConstant(*m,input) : If rc<>0 : ProcedureReturn rc : EndIf : EndIf
  If lanes<1 Or avk42Count[edge0]<>lanes Or avk42Count[edge1]<>lanes Or avk42Count[input]<>lanes
    ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED,*n\sourceId,12,5)
  EndIf
  first=avk42Alloc(lanes,*n\sourceId,12) : If first<0 : ProcedureReturn first : EndIf
  temp=avk42Alloc(2,*n\sourceId,12) : If temp<0 : ProcedureReturn temp : EndIf
  constants=avk42Alloc(4,*n\sourceId,12) : If constants<0 : ProcedureReturn constants : EndIf
  If avk42AppendUniform(0)<0 Or avk42AppendUniform($3F800000)<0 Or avk42AppendUniform($40000000)<0 Or avk42AppendUniform($40400000)<0
    ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_RANGE,*n\sourceId,12,5)
  EndIf
  For k=0 To 3
    rc=V3dQpuNopSig(#V3DQ_SIG_LDUNIFRF,constants+k,0)
    If rc<>0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ENCODE,*n\sourceId,12,5) : EndIf
  Next
  ; GLSL.std.450 SmoothStep: normalize, clamp, then t*t*(3-2*t).
  ; The specification leaves unordered or equal edges undefined.
  For k=0 To lanes-1
    rc=V3dQpuAdd2(#V3DQ_A_FSUB,first+k,0,#V3DQ_MUX_A,#V3DQ_MUX_B,avk42Reg[input*4+k],avk42Reg[edge0*4+k])
    If rc=0 : rc=V3dQpuAdd2(#V3DQ_A_FSUB,temp,0,#V3DQ_MUX_A,#V3DQ_MUX_B,avk42Reg[edge1*4+k],avk42Reg[edge0*4+k]) : EndIf
    If rc=0 : rc=V3dQpuAdd1(#V3DQ_A_RECIP,temp,0,#V3DQ_MUX_A,temp) : EndIf
    If rc=0 : rc=V3dQpuNop() : EndIf
    If rc=0
      V3dQpuReset() : V3dQpuMul(#V3DQ_M_FMUL,first+k,0,#V3DQ_MUX_A,#V3DQ_MUX_B)
      V3dQpuRaddr(first+k,temp) : rc=V3dQpuEmit()
    EndIf
    If rc=0 : rc=V3dQpuAdd2(#V3DQ_A_FMAX,first+k,0,#V3DQ_MUX_A,#V3DQ_MUX_B,first+k,constants) : EndIf
    If rc=0 : rc=V3dQpuAdd2(#V3DQ_A_FMIN,first+k,0,#V3DQ_MUX_A,#V3DQ_MUX_B,first+k,constants+1) : EndIf
    If rc=0
      V3dQpuReset() : V3dQpuMul(#V3DQ_M_FMUL,temp,0,#V3DQ_MUX_A,#V3DQ_MUX_B)
      V3dQpuRaddr(first+k,first+k) : rc=V3dQpuEmit()
    EndIf
    If rc=0
      V3dQpuReset() : V3dQpuMul(#V3DQ_M_FMUL,temp+1,0,#V3DQ_MUX_A,#V3DQ_MUX_B)
      V3dQpuRaddr(constants+2,first+k) : rc=V3dQpuEmit()
    EndIf
    If rc=0 : rc=V3dQpuAdd2(#V3DQ_A_FSUB,temp+1,0,#V3DQ_MUX_A,#V3DQ_MUX_B,constants+3,temp+1) : EndIf
    If rc=0
      V3dQpuReset() : V3dQpuMul(#V3DQ_M_FMUL,first+k,0,#V3DQ_MUX_A,#V3DQ_MUX_B)
      V3dQpuRaddr(temp,temp+1) : rc=V3dQpuEmit()
    EndIf
    If rc<>0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ENCODE,*n\sourceId,12,5) : EndIf
  Next
  avk42SetRegs(*n\sourceId,lanes,first,first+1,first+2,first+3)
  ProcedureReturn 0
EndProcedure

Procedure.i avk42EmitDistance(*m.AvkIrModule,*n.AvkIrNode)
  Protected left.i=*n\operand0,right.i=*n\operand1
  Protected lanes.i=avkIrFloatLanes(*m,avkIrValueType(*m,left))
  Protected first.i,acc.i,k.i,rc.i
  If avk42Count[left]=0 : rc=avk42EmitConstant(*m,left) : If rc<>0 : ProcedureReturn rc : EndIf : EndIf
  If avk42Count[right]=0 : rc=avk42EmitConstant(*m,right) : If rc<>0 : ProcedureReturn rc : EndIf : EndIf
  If lanes<1 Or avk42Count[left]<>lanes Or avk42Count[right]<>lanes
    ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED,*n\sourceId,12,5)
  EndIf
  first=avk42Alloc(lanes,*n\sourceId,12) : If first<0 : ProcedureReturn first : EndIf
  acc=avk42Alloc(1,*n\sourceId,12) : If acc<0 : ProcedureReturn acc : EndIf
  For k=0 To lanes-1
    rc=V3dQpuAdd2(#V3DQ_A_FSUB,first+k,0,#V3DQ_MUX_A,#V3DQ_MUX_B,avk42Reg[left*4+k],avk42Reg[right*4+k])
    If rc=0
      V3dQpuReset() : V3dQpuMul(#V3DQ_M_FMUL,first+k,0,#V3DQ_MUX_A,#V3DQ_MUX_B)
      V3dQpuRaddr(first+k,first+k) : rc=V3dQpuEmit()
    EndIf
    If rc<>0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ENCODE,*n\sourceId,12,5) : EndIf
  Next
  rc=V3dQpuAdd2(#V3DQ_A_OR,acc,0,#V3DQ_MUX_A,#V3DQ_MUX_A,first,0)
  For k=1 To lanes-1
    If rc=0 : rc=V3dQpuAdd2(#V3DQ_A_FADD,acc,0,#V3DQ_MUX_A,#V3DQ_MUX_B,acc,first+k) : EndIf
  Next
  ; Mesa NIR lowers sqrt(x) to reciprocal(rsqrt(x)), avoiding 0*infinity.
  ; Each SFU producer has a two-cycle dependency latency.
  If rc=0 : rc=V3dQpuAdd1(#V3DQ_A_RSQRT,acc,0,#V3DQ_MUX_A,acc) : EndIf
  If rc=0 : rc=V3dQpuNop() : EndIf
  If rc=0 : rc=V3dQpuAdd1(#V3DQ_A_RECIP,acc,0,#V3DQ_MUX_A,acc) : EndIf
  If rc=0 : rc=V3dQpuNop() : EndIf
  If rc<>0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ENCODE,*n\sourceId,12,5) : EndIf
  avk42SetRegs(*n\sourceId,1,acc,0,0,0)
  ProcedureReturn 0
EndProcedure

Procedure.i avk42EmitFloatToInt(*m.AvkIrModule, *n.AvkIrNode)
  Protected input.i = *n\operand0
  Protected lanes.i = avkIrNumericLanes(*m, *n\resultType, #ANVIL_IR_TYPE_INT)
  Protected operation.i = #V3DQ_A_FTOIZ
  Protected first.i, k.i, rc.i
  If *n\kind = #ANVIL_IR_OP_F_TO_U : operation = #V3DQ_A_FTOUZ : EndIf
  If avk42Count[input] = 0
    rc = avk42EmitConstant(*m, input)
    If rc <> 0 : ProcedureReturn rc : EndIf
  EndIf
  If lanes < 1 Or lanes <> avk42Count[input] : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, input, *n\sourceOpcode, 5) : EndIf
  first = avk42Alloc(lanes, *n\sourceId, *n\sourceOpcode)
  If first < 0 : ProcedureReturn first : EndIf
  For k = 0 To lanes - 1
    rc = V3dQpuAdd1(operation, first + k, 0, #V3DQ_MUX_A, avk42Reg[(input * 4) + k])
    If rc <> 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ENCODE, *n\sourceId, *n\sourceOpcode, 5) : EndIf
  Next
  avk42SetRegs(*n\sourceId, lanes, first, first + 1, first + 2, first + 3)
  ProcedureReturn 0
EndProcedure

Procedure.i avk42EmitSin(*m.AvkIrModule,*n.AvkIrNode)
  Protected input.i=*n\operand0,lanes.i=avkIrFloatLanes(*m,*n\resultType)
  Protected first.i,temp.i,k.i,rc.i
  If avk42Count[input]=0 : rc=avk42EmitConstant(*m,input) : If rc<>0 : ProcedureReturn rc : EndIf : EndIf
  If lanes<1 Or avk42Count[input]<>lanes : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED,*n\sourceId,12,5) : EndIf
  first=avk42Alloc(lanes,*n\sourceId,12) : If first<0 : ProcedureReturn first : EndIf
  temp=avk42Alloc(4,*n\sourceId,12) : If temp<0 : ProcedureReturn temp : EndIf
  ; Mesa nir_to_vir.c ntq_fsincos, Android mirror revision
  ; 224e91e39836d3ca31f80df2e0379e55c70574f8 (MIT; licenses/Mesa-MIT.txt).
  ; Reduce radians to half periods, then restore odd-period
  ; sign. SIN is a stallable SFU instruction, with two-cycle dependency latency.
  If avk42AppendUniform($3EA2F983)<0 Or avk42AppendUniform(31)<0
    ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_RANGE,*n\sourceId,12,5)
  EndIf
  rc=V3dQpuNopSig(#V3DQ_SIG_LDUNIFRF,temp,0)
  If rc=0 : rc=V3dQpuNopSig(#V3DQ_SIG_LDUNIFRF,temp+1,0) : EndIf
  For k=0 To lanes-1
    If rc=0
      V3dQpuReset() : V3dQpuMul(#V3DQ_M_FMUL,first+k,0,#V3DQ_MUX_A,#V3DQ_MUX_B)
      V3dQpuRaddr(avk42Reg[input*4+k],temp) : rc=V3dQpuEmit()
    EndIf
    If rc=0 : rc=V3dQpuAdd1(#V3DQ_A_FROUND,temp+2,0,#V3DQ_MUX_A,first+k) : EndIf
    If rc=0 : rc=V3dQpuAdd2(#V3DQ_A_FSUB,first+k,0,#V3DQ_MUX_A,#V3DQ_MUX_B,first+k,temp+2) : EndIf
    If rc=0 : rc=V3dQpuAdd1(#V3DQ_A_SIN,first+k,0,#V3DQ_MUX_A,first+k) : EndIf
    If rc=0 : rc=V3dQpuAdd1(#V3DQ_A_FTOIN,temp+3,0,#V3DQ_MUX_A,temp+2) : EndIf
    If rc=0 : rc=V3dQpuAdd2(#V3DQ_A_SHL,temp+3,0,#V3DQ_MUX_A,#V3DQ_MUX_B,temp+3,temp+1) : EndIf
    If rc=0 : rc=V3dQpuAdd2(#V3DQ_A_XOR,first+k,0,#V3DQ_MUX_A,#V3DQ_MUX_B,first+k,temp+3) : EndIf
  Next
  If rc<>0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ENCODE,*n\sourceId,12,5) : EndIf
  avk42SetRegs(*n\sourceId,lanes,first,first+1,first+2,first+3)
  ProcedureReturn 0
EndProcedure

Procedure.i avk42EmitDot(*m.AvkIrModule, *n.AvkIrNode)
  Protected leftId.i=*n\operand0,rightId.i=*n\operand1
  Protected lanes.i=avkIrFloatLanes(*m,avkIrValueType(*m,leftId))
  Protected first.i,k.i,rc.i,acc.i,sum.i
  If avk42Count[leftId]=0 : rc=avk42EmitConstant(*m,leftId) : If rc<>0 : ProcedureReturn rc : EndIf : EndIf
  If avk42Count[rightId]=0 : rc=avk42EmitConstant(*m,rightId) : If rc<>0 : ProcedureReturn rc : EndIf : EndIf
  If lanes<2 Or avk42Count[leftId]<>lanes Or avk42Count[rightId]<>lanes
    ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED,*n\sourceId,*n\sourceOpcode,5)
  EndIf
  first=avk42Alloc(lanes,*n\sourceId,*n\sourceOpcode)
  If first<0 : ProcedureReturn first : EndIf
  sum=avk42Alloc(1,*n\sourceId,*n\sourceOpcode)
  If sum<0 : ProcedureReturn sum : EndIf
  For k=0 To lanes-1
    V3dQpuReset() : V3dQpuMul(#V3DQ_M_FMUL,first+k,0,#V3DQ_MUX_A,#V3DQ_MUX_B)
    V3dQpuRaddr(avk42Reg[leftId*4+k],avk42Reg[rightId*4+k]) : rc=V3dQpuEmit()
    If rc<>0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ENCODE,*n\sourceId,*n\sourceOpcode,5) : EndIf
  Next
  acc=first
  For k=1 To lanes-1
    rc=V3dQpuAdd2(#V3DQ_A_FADD,sum,0,#V3DQ_MUX_A,#V3DQ_MUX_B,acc,first+k)
    If rc<>0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ENCODE,*n\sourceId,*n\sourceOpcode,5) : EndIf
    acc=sum
  Next
  avk42SetRegs(*n\sourceId,1,acc,0,0,0)
  ProcedureReturn 0
EndProcedure

Procedure.i avk42EmitArithmetic(*m.AvkIrModule, *n.AvkIrNode)
  Protected lanes.i = avkIrFloatLanes(*m, *n\resultType)
  Protected leftId.i = *n\operand0
  Protected rightId.i = *n\operand1
  Protected first.i
  Protected k.i
  Protected rc.i
  Protected rightLanes.i=lanes
  Protected rightLane.i
  If *n\kind=#ANVIL_IR_OP_VECTOR_SCALE : rightLanes=1 : EndIf
  If lanes < 1 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, *n\sourceId, *n\sourceOpcode, 5) : EndIf
  If avk42Count[leftId] = 0 : rc = avk42EmitConstant(*m, leftId) : If rc <> 0 : ProcedureReturn rc : EndIf : EndIf
  If avk42Count[rightId] = 0 : rc = avk42EmitConstant(*m, rightId) : If rc <> 0 : ProcedureReturn rc : EndIf : EndIf
  If avk42Count[leftId] <> lanes Or avk42Count[rightId] <> rightLanes
    ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, *n\sourceId, *n\sourceOpcode, 5)
  EndIf
  first = avk42Alloc(lanes, *n\sourceId, *n\sourceOpcode)
  If first < 0 : ProcedureReturn first : EndIf
  k = 0 : rc = 0
  While k < lanes And rc = 0
    rightLane=k : If rightLanes=1 : rightLane=0 : EndIf
    If *n\kind = #ANVIL_IR_OP_FADD
      rc = V3dQpuAdd2(#V3DQ_A_FADD, first + k, 0, #V3DQ_MUX_A, #V3DQ_MUX_B, avk42Reg[(leftId * 4) + k], avk42Reg[(rightId * 4) + rightLane])
    ElseIf *n\kind = #ANVIL_IR_OP_FSUB
      rc = V3dQpuAdd2(#V3DQ_A_FSUB, first + k, 0, #V3DQ_MUX_A, #V3DQ_MUX_B, avk42Reg[(leftId * 4) + k], avk42Reg[(rightId * 4) + rightLane])
    ElseIf *n\kind = #ANVIL_IR_OP_FMUL Or *n\kind = #ANVIL_IR_OP_VECTOR_SCALE
      V3dQpuReset()
      V3dQpuMul(#V3DQ_M_FMUL, first + k, 0, #V3DQ_MUX_A, #V3DQ_MUX_B)
      V3dQpuRaddr(avk42Reg[(leftId * 4) + k], avk42Reg[(rightId * 4) + rightLane])
      rc = V3dQpuEmit()
    Else
      ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, *n\sourceId, *n\sourceOpcode, 5)
    EndIf
    k = k + 1
  Wend
  If rc <> 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ENCODE, *n\sourceId, *n\sourceOpcode, 5) : EndIf
  avk42SetRegs(*n\sourceId, lanes, first, first + 1, first + 2, first + 3)
  ProcedureReturn 0
EndProcedure

; Narrow the coverage by gl_SampleMask, write the depth if the program maps it,
; then every color, each into the tile buffer of its Location. All values are in registers before the last
; thread switch, after which none may be written.
Procedure.i avk42EmitFragmentOutputs(*m.AvkIrModule, *t.AvkIrV3d42Target, *r.AvkIrV3d42Result)
  Define i.i, k.i, rc.i, variableId.i, member.i, valueId.i, location.i, written.i, config.i, maskId.i, maskReg.i, coverReg.i, lane.i, wanted.i = *t\outputTargets
  Dim lanes.i[4]
  Define *n.AvkIrNode, *io.AvkIrV3d42Io
  Dim value.i[#ANVIL_VK_MAX_COLOR_TARGETS]
  Dim raw.i[#ANVIL_VK_MAX_COLOR_TARGETS]    ; the output's 32-bit words, or 0 when it is written as binary16
  Dim used.a[64]
  If wanted = 0 : wanted = 1 : EndIf
  For i = 0 To *m\nodeCount - 1
    *n = avkIrNodeAt(*m, i)
    If *n\kind <> #ANVIL_IR_OP_STORE : Continue : EndIf
    variableId = 0 : member = -1
    If avk42PointerSelection(*m, *n\operand0, @variableId, @member) = 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, variableId, *n\sourceOpcode, 5) : EndIf
    valueId = *n\operand1
    If avk42Decoration(*m, variableId, -1, #ANVIL_IR_DEC_BUILTIN) = #ANVIL_IR_BUILTIN_SAMPLE_MASK
      If maskId <> 0 Or avkIrNumericLanes(*m, avkIrValueType(*m, valueId), #ANVIL_IR_TYPE_INT) <> 1 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, variableId, *n\sourceOpcode, 5) : EndIf
      If avk42Count[valueId] = 0 : rc = avk42EmitConstant(*m, valueId) : If rc <> 0 : ProcedureReturn rc : EndIf : EndIf
      maskId = valueId
      Continue
    EndIf
    *io = avk42FindIo(*t\outputs, *t\outputCount, variableId, member)
    If *io = 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, variableId, *n\sourceOpcode, 5) : EndIf
    If avk42Count[valueId] = 0
      If avk42DirectKind = #ANVIL_IR_V3D42_DIRECT_CONST And valueId = avk42DirectValue
        rc = avk42EmitDirectConstant(*m, valueId)
      Else
        rc = avk42EmitConstant(*m, valueId)
      EndIf
      If rc <> 0 : ProcedureReturn rc : EndIf
    EndIf
    location = avk42Decoration(*m, variableId, -1, #ANVIL_IR_DEC_LOCATION)
    If location < 0 Or location >= #ANVIL_VK_MAX_COLOR_TARGETS : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, variableId, *n\sourceOpcode, 5) : EndIf
    raw[location] = avkIrNumericLanes(*m, avkIrValueType(*m, valueId), #ANVIL_IR_TYPE_INT)
    If raw[location] = 0 And (*t\rawTargets & (1 << location)) : raw[location] = avkIrFloatLanes(*m, avkIrValueType(*m, valueId)) : EndIf
    If avk42Count[valueId] <> *io\components Or value[location] <> 0
      ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, valueId, *n\sourceOpcode, 5)
    EndIf
    value[location] = valueId
    For k = 0 To *io\components - 1 : used[avk42Reg[(valueId * 4) + k]] = 1 : Next
    If wanted & (1 << location) : written = written | (1 << location) : EndIf
  Next
  ; A fragment program ends in a tile-buffer write.
  If written = 0 And maskId = 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, *m\entryFunctionId, #ANVIL_IR_SPV_STORE, 5) : EndIf

  If maskId
    *r\writesSampleMask = 1
    maskReg = avk42Alloc(1, maskId, #ANVIL_IR_SPV_STORE) : If maskReg < 0 : ProcedureReturn maskReg : EndIf
    coverReg = avk42Alloc(1, maskId, #ANVIL_IR_SPV_STORE) : If coverReg < 0 : ProcedureReturn coverReg : EndIf
    used[maskReg] = 1 : used[coverReg] = 1
    If avk42AppendUniform(*t\sampleLimit) < 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_RANGE, maskId, #ANVIL_IR_SPV_STORE, 6) : EndIf
    rc = V3dQpuNop()
    If rc = 0 : rc = V3dQpuNopSig(#V3DQ_SIG_LDUNIFRF, maskReg, 0) : EndIf
    If rc = 0 : rc = V3dQpuNop() : EndIf
    If rc = 0 : rc = V3dQpuAdd2(#V3DQ_A_AND, maskReg, 0, #V3DQ_MUX_A, #V3DQ_MUX_B, maskReg, avk42Reg[maskId * 4]) : EndIf
    ; With one sample bit 0 stands for the whole pixel: 0, or every bit.
    If rc = 0 And *t\sampleLimit = 1 : rc = V3dQpuAdd1(#V3DQ_A_NEG, maskReg, 0, #V3DQ_MUX_A, maskReg) : EndIf
    If rc = 0 : rc = V3dQpuAdd0(#V3DQ_A_MSF, coverReg, 0) : EndIf
    If rc = 0 : rc = V3dQpuAdd2(#V3DQ_A_AND, maskReg, 0, #V3DQ_MUX_A, #V3DQ_MUX_B, maskReg, coverReg) : EndIf
    If rc = 0 : rc = V3dQpuAdd1(#V3DQ_A_SETMSF, #V3DQ_WADDR_NOP, 1, #V3DQ_MUX_A, maskReg) : EndIf
    If rc <> 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ENCODE, maskId, #ANVIL_IR_SPV_STORE, 6) : EndIf
  EndIf
  If rc = 0 : rc = V3dQpuLastThrsw() : EndIf
  If *t\mapDepth
    If avk42AppendUniform(#AVK42_TLB_DEPTH) < 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_RANGE, 0, #ANVIL_IR_SPV_STORE, 6) : EndIf
    If rc = 0 : rc = V3dQpuAdd2(#V3DQ_A_OR, #V3DQ_WADDR_TLBU, 1, #V3DQ_MUX_A, #V3DQ_MUX_A, #AVK42_FRAG_Z, 0) : EndIf
  ElseIf maskId
    ; A program that narrows its coverage writes the depth too, or the depth
    ; test would have run without the mask. The value written is ignored.
    If avk42AppendUniform(#AVK42_TLB_DEPTH_PASS) < 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_RANGE, maskId, #ANVIL_IR_SPV_STORE, 6) : EndIf
    If rc = 0 : rc = V3dQpuAdd2(#V3DQ_A_OR, #V3DQ_WADDR_TLBU, 1, #V3DQ_MUX_A, #V3DQ_MUX_A, maskReg, 0) : EndIf
  EndIf
  For location = 0 To #ANVIL_VK_MAX_COLOR_TARGETS - 1
    If (written & (1 << location)) = 0 : Continue : EndIf
    valueId = value[location]
    ; Bits 5..3 of the configuration are seven less the render target. V3D 4.2
    ; has one raw 32-bit write for signed, unsigned and float colors; bits 1..0
    ; are its components less one (Mesa nir_to_vir.c).
    config = *t\tlbConfig
    If raw[location] : config = $FFFFFF3C | (raw[location] - 1) : EndIf
    config = avk42AppendUniform(config - (location << 3))
    If config < 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_RANGE, valueId, #ANVIL_IR_SPV_STORE, 6) : EndIf
    If *r\tlbConfigWord < 0 : *r\tlbConfigWord = config : EndIf
    If raw[location]
      For k = 0 To raw[location] - 1
        lane = #V3DQ_WADDR_TLB : If k = 0 : lane = #V3DQ_WADDR_TLBU : EndIf
        If rc = 0 : rc = V3dQpuAdd2(#V3DQ_A_OR, lane, 1, #V3DQ_MUX_A, #V3DQ_MUX_A, avk42Reg[(valueId * 4) + k], 0) : EndIf
      Next
    Else
      ; Two pairs of binary16: lanes 0 and 1, then lanes 2 and 3 of the target.
      ; A component the output does not have may hold anything: its first one.
      For k = 0 To 3
        lanes[k] = avk42Reg[valueId * 4] : If k < avk42Count[valueId] : lanes[k] = avk42Reg[(valueId * 4) + k] : EndIf
      Next
      Define firstLane.i = lanes[2], thirdLane.i = lanes[0]
      If *t\redFirst & (1 << location) : Swap firstLane, thirdLane : EndIf
      If rc = 0 : rc = V3dQpuVfpack(#V3DQ_WADDR_TLBU, 1, #V3DQ_MUX_A, #V3DQ_MUX_B, firstLane, lanes[1]) : EndIf
      If rc = 0 : rc = V3dQpuVfpack(#V3DQ_WADDR_TLB, 1, #V3DQ_MUX_A, #V3DQ_MUX_B, thirdLane, lanes[3]) : EndIf
    EndIf
  Next
  ; Without a color its words would begin where the stream ends.
  If *r\tlbConfigWord < 0 : *r\tlbConfigWord = avk42UniformCount : EndIf
  If rc = 0 : rc = V3dQpuProgramEndThrsw() : EndIf
  If rc <> 0 Or V3dQpuProgramEnd() <> 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ENCODE, 0, #ANVIL_IR_SPV_STORE, 6) : EndIf
  ProcedureReturn 0
EndProcedure

Procedure.i avk42PrepareAndEmit(*m.AvkIrModule, *t.AvkIrV3d42Target, *r.AvkIrV3d42Result)
  Protected i.i
  Protected k.i
  Protected rc.i
  Protected first.i
  Protected variableId.i
  Protected member.i
  Protected pointerType.i
  Protected valueId.i
  Protected *n.AvkIrNode
  Protected *io.AvkIrV3d42Io
  Define *direct.AvkIrNode
  Define *directVar.AvkIrVariable
  Define *directConst.AvkIrConstant
  Define dynamicVariable.i
  Define dynamicMember.i
  Define pushLoads.i = 0
  Define uniformLoads.i = 0
  Define liveSamples.i = 0
  Define readsDepth.i, keepsW.i
  Define storeCount.i
  avk42NextReg = 0 : avk42UniformCount = 0 : avk42StoreNode = -1 : avk42HasSample = 0
  avk42Reuse=Bool(*t\role=#ANVIL_IR_V3D42_ROLE_FRAGMENT) : avk42FixedRegs=0
  For i=0 To #ANVIL_IR_V3D42_MAX_REG : avk42Occupied[i]=0 : Next
  avk42DirectValue = 0 : avk42DirectKind = #ANVIL_IR_V3D42_DIRECT_NONE
  i = 0 : While i < #ANVIL_IR_V3D42_MAX_IO : avk42InputUsed[i] = 0 : avk42InputValueId[i] = 0 : i = i + 1 : Wend
  i = 0
  While i < 193 : avk42Count[i] = 0 : k = 0 : While k < 4 : avk42Reg[(i * 4) + k] = -1 : k = k + 1 : Wend : i = i + 1 : Wend
  i = 0 : While i < #ANVIL_IR_V3D42_UNIFORM_WORDS : avk42UniformScratch[i] = 0 : i = i + 1 : Wend
  i = 0
  While i < *m\nodeCount
    *n = avkIrNodeAt(*m, i)
    If *n\kind = #ANVIL_IR_OP_STORE
      avk42DirectValue = *n\operand1 : storeCount = storeCount + 1
    EndIf
    i = i + 1
  Wend
  avk42BuildLive(*m, avk42DirectValue)
  i = 0
  While i < *m\nodeCount
    *n = avkIrNodeAt(*m, i)
    If *n\sourceId > 0 And avk42Live[*n\sourceId] <> 0
      If *n\kind = #ANVIL_IR_OP_IMAGE_SAMPLE_IMPLICIT_LOD Or *n\kind = #ANVIL_IR_OP_IMAGE_FETCH : avk42HasSample = 1 : liveSamples = liveSamples + 1 : EndIf
      If *n\kind = #ANVIL_IR_OP_LOAD
        dynamicVariable = 0 : dynamicMember = -1
        If avk42PointerSelection(*m, *n\operand0, @dynamicVariable, @dynamicMember) <> 0
          *directVar = avkIrFindVariable(*m, dynamicVariable)
          If avk42Decoration(*m, dynamicVariable, -1, #ANVIL_IR_DEC_BUILTIN) = #ANVIL_IR_BUILTIN_FRAG_COORD
            If dynamicMember < 0 Or dynamicMember = 2 : readsDepth = 1 : EndIf
            If dynamicMember < 0 Or dynamicMember = 3 : *r\readsCentreW = 1 : EndIf
          ElseIf *directVar <> 0 And *directVar\storageClass = #ANVIL_IR_STORAGE_INPUT And *t\role = #ANVIL_IR_V3D42_ROLE_FRAGMENT
            If avk42Interpolation(*m, *t, dynamicVariable) = #AVK42_INTERP_SMOOTH : keepsW = 1 : EndIf
          EndIf
          If *directVar <> 0 And *directVar\storageClass = #ANVIL_IR_STORAGE_PUSH_CONSTANT : pushLoads = pushLoads + 1 : EndIf
          If *directVar <> 0 And *directVar\storageClass = #ANVIL_IR_STORAGE_UNIFORM : uniformLoads = uniformLoads + 1 : EndIf
        EndIf
      EndIf
    EndIf
    i = i + 1
  Wend
  If pushLoads > 1
    ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, *m\entryFunctionId, #ANVIL_IR_SPV_LOAD, 4)
  EndIf
  If uniformLoads > #ANVIL_IR_V3D42_UBO_LOADS
    ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, *m\entryFunctionId, #ANVIL_IR_SPV_LOAD, 4)
  EndIf
  If liveSamples > 1
    ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, *m\entryFunctionId, #ANVIL_IR_SPV_IMAGE_SAMPLE_IMPLICIT_LOD, 4)
  EndIf
  If *t\mapDepth : readsDepth = 1 : EndIf
  ; TMU resource paths own fixed physical registers. Reserve them before
  ; emitting any live SSA node, regardless of source order, so an earlier
  ; push or constant cannot be allocated into registers a later load writes.
  If liveSamples > 0
    avk42NextReg = 14       ; sample rf0..3 and UV rf12..13
  ElseIf uniformLoads > 0
    avk42NextReg = 9        ; UBO result rf0..3 and address rf8
  EndIf
  If avk42Reuse<>0
    If *t\inputs<>0 And avk42NextReg<8 : avk42NextReg=8 : EndIf
    If readsDepth : avk42NextReg = #AVK42_FRAG_Z + 1 : EndIf
    If *r\readsCentreW : avk42NextReg = #AVK42_FRAG_RECIP_W + 1 : EndIf
    If keepsW : avk42NextReg = #AVK42_FRAG_W + 1 : EndIf
    If *t\mapDepth : avk42NextReg = #AVK42_MAP_DY + 1 : EndIf
    avk42FixedRegs=avk42NextReg
    For i=0 To avk42FixedRegs-1 : avk42Occupied[i]=1 : Next
  EndIf
  rc = V3dQpuProgramBeginSeg(@avk42CodeScratch[0], #ANVIL_IR_V3D42_CODE_BYTES, Bool(*t\role = #ANVIL_IR_V3D42_ROLE_VERTEX))
  If rc <> 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ENCODE, 0, 0, 4) : EndIf
  ; V3D 4.2 supplies Z in rf2 and pixel-centre W in rf0 at fragment entry.
  ; Preserve them before any varying, uniform or TMU result reuses the payload.
  If *t\mapDepth
    ; z * scale + offset + bias * the steeper of the slopes of z is what the
    ; program writes and what FragCoord.z reads.
    If avk42AppendUniform($3F800000) < 0 Or avk42AppendUniform(0) < 0 Or avk42AppendUniform(0) < 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_RANGE, 0, #ANVIL_IR_SPV_LOAD, 4) : EndIf
    rc = V3dQpuAdd1(#V3DQ_A_FDX, #AVK42_MAP_DX, 0, #V3DQ_MUX_A, 2)
    If rc = 0 : rc = V3dQpuAdd1(#V3DQ_A_FDY, #AVK42_MAP_DY, 0, #V3DQ_MUX_A, 2) : EndIf
    If rc = 0 : rc = V3dQpuNopSig(#V3DQ_SIG_LDUNIFRF, #AVK42_FRAG_Z, 0) : EndIf
    If rc = 0
      V3dQpuReset() : V3dQpuAdd(#V3DQ_A_FMAX, #AVK42_MAP_DX, 0, #V3DQ_MUX_A, #V3DQ_MUX_B) : V3dQpuAddPacking(#V3DQ_PACK_NONE, #V3DQ_UNPACK_ABS, #V3DQ_UNPACK_ABS)
      V3dQpuRaddr(#AVK42_MAP_DX, #AVK42_MAP_DY) : rc = V3dQpuEmit()
    EndIf
    If rc = 0 : V3dQpuReset() : V3dQpuMul(#V3DQ_M_FMUL, #AVK42_FRAG_Z, 0, #V3DQ_MUX_A, #V3DQ_MUX_B) : V3dQpuRaddr(2, #AVK42_FRAG_Z) : rc = V3dQpuEmit() : EndIf
    If rc = 0 : rc = V3dQpuNopSig(#V3DQ_SIG_LDUNIFRF, 2, 0) : EndIf
    If rc = 0 : rc = V3dQpuNop() : EndIf
    If rc = 0 : rc = V3dQpuAdd2(#V3DQ_A_FADD, #AVK42_FRAG_Z, 0, #V3DQ_MUX_A, #V3DQ_MUX_B, #AVK42_FRAG_Z, 2) : EndIf
    If rc = 0 : rc = V3dQpuNopSig(#V3DQ_SIG_LDUNIFRF, 2, 0) : EndIf
    If rc = 0 : rc = V3dQpuNop() : EndIf
    If rc = 0 : V3dQpuReset() : V3dQpuMul(#V3DQ_M_FMUL, #AVK42_MAP_DX, 0, #V3DQ_MUX_A, #V3DQ_MUX_B) : V3dQpuRaddr(#AVK42_MAP_DX, 2) : rc = V3dQpuEmit() : EndIf
    If rc = 0 : rc = V3dQpuNop() : EndIf
    If rc = 0 : rc = V3dQpuAdd2(#V3DQ_A_FADD, #AVK42_FRAG_Z, 0, #V3DQ_MUX_A, #V3DQ_MUX_B, #AVK42_FRAG_Z, #AVK42_MAP_DX) : EndIf
  ElseIf readsDepth
    rc = V3dQpuAdd2(#V3DQ_A_OR, #AVK42_FRAG_Z, 0, #V3DQ_MUX_A, #V3DQ_MUX_A, 2, 0)
  EndIf
  If keepsW And rc = 0 : rc = V3dQpuAdd2(#V3DQ_A_OR, #AVK42_FRAG_W, 0, #V3DQ_MUX_A, #V3DQ_MUX_A, 0, 0) : EndIf
  If *r\readsCentreW And rc = 0
    rc = V3dQpuAdd1(#V3DQ_A_RECIP, #AVK42_FRAG_RECIP_W, 0, #V3DQ_MUX_A, 0)
    If rc = 0 : rc = V3dQpuNop() : EndIf
  EndIf
  If rc <> 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ENCODE, 0, #ANVIL_IR_SPV_LOAD, 4) : EndIf
  ; Both uses want W at the pixel's centre, which the shader record asks for.
  If keepsW : *r\readsCentreW = 1 : EndIf
  If *t\role = #ANVIL_IR_V3D42_ROLE_FRAGMENT And avk42DirectValue <> 0 And storeCount = 1
    *direct = avkIrFindNode(*m, avk42DirectValue)
    If *direct <> 0 And *direct\kind = #ANVIL_IR_OP_LOAD
      variableId = 0 : member = -1
      If avk42PointerSelection(*m, *direct\operand0, @variableId, @member) <> 0
        *directVar = avkIrFindVariable(*m, variableId)
        If *directVar <> 0 And *directVar\storageClass = #ANVIL_IR_STORAGE_INPUT And avk42HasSample = 0 And avk42Decoration(*m, variableId, -1, #ANVIL_IR_DEC_LOCATION) >= 0
          avk42DirectKind = #ANVIL_IR_V3D42_DIRECT_VARYING
        ElseIf *directVar <> 0 And *directVar\storageClass = #ANVIL_IR_STORAGE_PUSH_CONSTANT
          avk42DirectKind = #ANVIL_IR_V3D42_DIRECT_PUSH
        EndIf
      EndIf
    Else
      *directConst = avkIrFindConstant(*m, avk42DirectValue)
      If *directConst <> 0 And *directConst\componentCount = 4
        avk42DirectKind = #ANVIL_IR_V3D42_DIRECT_CONST
      EndIf
    EndIf
  EndIf
  i = 0
  While i < *m\nodeCount
    *n = avkIrNodeAt(*m, i)
    If *n\sourceId > 0 And avk42Live[*n\sourceId] = 0
      rc = 0
    ElseIf *n\kind = #ANVIL_IR_OP_LOAD
      rc = avk42EmitLoad(*m, *t, *n, *r)
    ElseIf *n\kind = #ANVIL_IR_OP_ACCESS_CHAIN
      rc = 0
    ElseIf *n\kind = #ANVIL_IR_OP_COMPOSITE_EXTRACT
      valueId = *n\operand0
      If avk42Count[valueId] <= *n\literal0 : rc = avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, *n\sourceId, *n\sourceOpcode, 5) : Else : avk42SetRegs(*n\sourceId, 1, avk42Reg[(valueId * 4) + *n\literal0], 0, 0, 0) : rc = 0 : EndIf
    ElseIf *n\kind = #ANVIL_IR_OP_COMPOSITE_CONSTRUCT
      k = 0 : rc = 0
      While k < *n\operandCount And rc = 0
        valueId = avkIrOperand(*n, k)
        If avk42Count[valueId] = 0 : rc = avk42EmitConstant(*m, valueId) : EndIf
        If rc = 0 And avk42Count[valueId] <> 1 : rc = avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, valueId, *n\sourceOpcode, 5) : EndIf
        If rc = 0 : avk42Reg[(*n\sourceId * 4) + k] = avk42Reg[valueId * 4] : EndIf
        k = k + 1
      Wend
      avk42Count[*n\sourceId] = *n\operandCount
    ElseIf *n\kind = #ANVIL_IR_OP_FADD Or *n\kind = #ANVIL_IR_OP_FMUL Or *n\kind = #ANVIL_IR_OP_FSUB Or *n\kind = #ANVIL_IR_OP_VECTOR_SCALE
      rc = avk42EmitArithmetic(*m, *n)
    ElseIf *n\kind=#ANVIL_IR_OP_FORD_LESS Or *n\kind=#ANVIL_IR_OP_FORD_GREATER Or *n\kind=#ANVIL_IR_OP_IEQUAL Or *n\kind=#ANVIL_IR_OP_INOT_EQUAL Or *n\kind=#ANVIL_IR_OP_SMOD Or *n\kind=#ANVIL_IR_OP_LOGICAL_EQUAL Or *n\kind=#ANVIL_IR_OP_LOGICAL_NOT_EQUAL Or *n\kind=#ANVIL_IR_OP_LOGICAL_NOT Or *n\kind=#ANVIL_IR_OP_LOGICAL_OR Or *n\kind=#ANVIL_IR_OP_SELECT Or *n\kind=#ANVIL_IR_OP_BRANCH_SELECT
      rc=avk42EmitLogical(*m,*n)
    ElseIf *n\kind = #ANVIL_IR_OP_F_TO_S Or *n\kind = #ANVIL_IR_OP_F_TO_U
      rc = avk42EmitFloatToInt(*m, *n)
    ElseIf *n\kind = #ANVIL_IR_OP_SMOOTHSTEP
      rc=avk42EmitSmoothStep(*m,*n)
    ElseIf *n\kind = #ANVIL_IR_OP_DISTANCE
      rc=avk42EmitDistance(*m,*n)
    ElseIf *n\kind = #ANVIL_IR_OP_SIN
      rc=avk42EmitSin(*m,*n)
    ElseIf *n\kind = #ANVIL_IR_OP_DOT
      rc = avk42EmitDot(*m, *n)
    ElseIf *n\kind = #ANVIL_IR_OP_IMAGE
      rc = 0                ; the descriptor itself, no register holds it
    ElseIf *n\kind = #ANVIL_IR_OP_IMAGE_SAMPLE_IMPLICIT_LOD Or *n\kind = #ANVIL_IR_OP_IMAGE_FETCH
      rc = avk42EmitSample(*m, *t, *n, *r)
    ElseIf *n\kind = #ANVIL_IR_OP_STORE
      If avk42StoreNode >= 0 And *t\role = #ANVIL_IR_V3D42_ROLE_VERTEX : rc = avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, *n\operand0, *n\sourceOpcode, 5) : Else : avk42StoreNode = i : rc = 0 : EndIf
    ElseIf *n\kind = #ANVIL_IR_OP_RETURN
      rc = 0
    Else
      rc = avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, *n\sourceId, *n\sourceOpcode, 5)
    EndIf
    If rc <> 0 : ProcedureReturn rc : EndIf
    avk42Reclaim(*m,i+1)
    i = i + 1
  Wend
  i = 0
  While i < *t\inputCount
    If avk42InputUsed[i] = 0
      *io = avk42IoAt(*t\inputs, i)
      ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, *io\variableId, #ANVIL_IR_SPV_LOAD, 5)
    EndIf
    i = i + 1
  Wend
  If avk42StoreNode < 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, 0, #ANVIL_IR_SPV_STORE, 5) : EndIf
  If *t\role = #ANVIL_IR_V3D42_ROLE_FRAGMENT : ProcedureReturn avk42EmitFragmentOutputs(*m, *t, *r) : EndIf
  *n = avkIrNodeAt(*m, avk42StoreNode)
  pointerType = avk42PointerSelection(*m, *n\operand0, @variableId, @member)
  *io = avk42FindIo(*t\outputs, *t\outputCount, variableId, member)
  If pointerType = 0 Or *io = 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, variableId, *n\sourceOpcode, 5) : EndIf
  valueId = *n\operand1
  If avk42Count[valueId] = 0
    If avk42DirectKind = #ANVIL_IR_V3D42_DIRECT_CONST And valueId = avk42DirectValue
      rc = avk42EmitDirectConstant(*m, valueId)
    Else
      rc = avk42EmitConstant(*m, valueId)
    EndIf
    If rc <> 0 : ProcedureReturn rc : EndIf
  EndIf
  If avk42Count[valueId] <> *io\components : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, valueId, *n\sourceOpcode, 5) : EndIf
  k = 0 : rc = 0
  While k < *io\components And rc = 0 : rc = avk42EmitStvpm(*io\firstSlot + k, avk42Reg[(valueId * 4) + k]) : k = k + 1 : Wend
  If rc = 0 : rc = V3dQpuAdd0(#V3DQ_A_VPMWT, #V3DQ_WADDR_NOP, 1) : EndIf
  If rc = 0 : rc = V3dQpuProgramEndThrsw() : EndIf
  If rc <> 0 Or V3dQpuProgramEnd() <> 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ENCODE, variableId, *n\sourceOpcode, 6) : EndIf
  ProcedureReturn 0
EndProcedure

Procedure.i AnvilVkIrV3d42Lower(*m.AvkIrModule, *t.AvkIrV3d42Target, *r.AvkIrV3d42Result)
  Protected rc.i
  Protected codeBytes.i
  Protected uniformBytes.i
  Protected overlap.i
  Protected i.i
  avk42Error = 0 : avk42SourceId = 0 : avk42SourceOpcode = 0 : avk42Stage = 0
  If *r = 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ARGS, 0, 0, 1) : EndIf
  avk42ClearResult(*r)
  avk42ClearResult(@avk42PendingResult)
  If *m = 0 Or *t = 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ARGS, 0, 0, 1) : EndIf
  rc = AnvilVkIrVerify(*m)
  If rc <> 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_IR, AnvilVkIrLastId(), AnvilVkIrLastOpcode(), 1) : EndIf
  If *t\role <> #ANVIL_IR_V3D42_ROLE_VERTEX And *t\role <> #ANVIL_IR_V3D42_ROLE_FRAGMENT : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, 0, 0, 2) : EndIf
  If (*m\stage = #ANVIL_IR_STAGE_VERTEX) <> Bool(*t\role = #ANVIL_IR_V3D42_ROLE_VERTEX) : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, *m\entryFunctionId, *m\entryFunctionOpcode, 2) : EndIf
  If *t\outputCount < Bool(*t\role = #ANVIL_IR_V3D42_ROLE_VERTEX) Or (*t\outputCount > 1 And (*t\role = #ANVIL_IR_V3D42_ROLE_VERTEX Or *t\outputCount > #ANVIL_VK_MAX_COLOR_TARGETS)) : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, *m\entryFunctionId, *m\entryFunctionOpcode, 2) : EndIf
  rc = avk42ValidateIo(*m, *t\inputs, *t\inputCount, #ANVIL_IR_STORAGE_INPUT, 0) : If rc <> 0 : ProcedureReturn rc : EndIf
  rc = avk42ValidateIo(*m, *t\outputs, *t\outputCount, #ANVIL_IR_STORAGE_OUTPUT, 1) : If rc <> 0 : ProcedureReturn rc : EndIf
  ; RelaxedPrecision permits binary32 execution. Keep the verified types,
  ; interpolation and arithmetic at full precision.
  ; Metadata is part of the same transaction as code and uniforms. Keep it in
  ; the lowerer's private module scratch until every semantic, destination-
  ; range and overlap check has passed; a refusal therefore leaves the
  ; caller's cleared result intact.
  rc = avk42PrepareAndEmit(*m, *t, @avk42PendingResult) : If rc <> 0 : ProcedureReturn rc : EndIf
  rc = avk42ValidateResourceUse(*m, *t, @avk42PendingResult) : If rc <> 0 : ProcedureReturn rc : EndIf
  codeBytes = V3dQpuProgramBytes() : uniformBytes = avk42UniformCount * 4
  If *t\codeBase = 0 Or (*t\codeBase & 7) <> 0 Or *t\codeCapacity < codeBytes Or *t\uniformBase = 0 Or (*t\uniformBase & 3) <> 0 Or *t\uniformCapacity < uniformBytes
    ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_RANGE, 0, 0, 7)
  EndIf
  If avk42RangeEnd(*t\codeBase, codeBytes) = 0
    ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_RANGE, 0, 0, 7)
  EndIf
  If uniformBytes > 0 And avk42RangeEnd(*t\uniformBase, uniformBytes) = 0
    ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_RANGE, 0, 0, 7)
  EndIf
  overlap = 0
  If uniformBytes > 0 : overlap = avk42RangesOverlap(*t\codeBase, codeBytes, *t\uniformBase, uniformBytes) : EndIf
  If overlap <> 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_RANGE, 0, 0, 7) : EndIf
  i = 0 : While i < codeBytes : PokeA(*t\codeBase + i, PeekA(@avk42CodeScratch[0] + i)) : i = i + 1 : Wend
  i = 0 : While i < uniformBytes : PokeA(*t\uniformBase + i, PeekA(@avk42UniformScratch[0] + i)) : i = i + 1 : Wend
  avk42PendingResult\registerCount = avk42NextReg
  avk42PendingResult\codeBytes = codeBytes
  avk42PendingResult\uniformWords = avk42UniformCount
  *r\registerCount = avk42PendingResult\registerCount
  *r\readsCentreW = avk42PendingResult\readsCentreW
  *r\writesSampleMask = avk42PendingResult\writesSampleMask
  *r\codeBytes = avk42PendingResult\codeBytes
  *r\uniformWords = avk42PendingResult\uniformWords
  *r\pushFirstWord = avk42PendingResult\pushFirstWord
  *r\pushRWord = avk42PendingResult\pushRWord
  *r\pushGWord = avk42PendingResult\pushGWord
  *r\pushBWord = avk42PendingResult\pushBWord
  *r\pushAWord = avk42PendingResult\pushAWord
  *r\uniformAddressWord = avk42PendingResult\uniformAddressWord
  *r\uniformConfigWord = avk42PendingResult\uniformConfigWord
  *r\uniformLoadCount=avk42PendingResult\uniformLoadCount
  For i=0 To *r\uniformLoadCount-1
    *r\uniformLoadWord[i]=avk42PendingResult\uniformLoadWord[i]
    *r\uniformLoadOffset[i]=avk42PendingResult\uniformLoadOffset[i]
  Next
  *r\textureStateWord = avk42PendingResult\textureStateWord
  *r\samplerStateWord = avk42PendingResult\samplerStateWord
  *r\tlbConfigWord = avk42PendingResult\tlbConfigWord
  ProcedureReturn 0
EndProcedure

; ======================================================================
;  Canonical typed vertex plan and transactional CS/VS pair lowering
; ======================================================================

Procedure avk42ClearVertexPlan(*p.AvkIrV3d42VertexPlan)
  Protected i.i
  If *p = 0 : ProcedureReturn 0 : EndIf
  i = 0 : While i < SizeOf(AvkIrV3d42VertexPlan) : PokeA(*p + i, 0) : i = i + 1 : Wend
  *p\positionOutputMember = -1 : *p\positionInputMember = -1
  i = 0
  While i < #ANVIL_IR_V3D42_MAX_IO
    *p\varyings[i]\location = -1
    *p\varyings[i]\outputMember = -1
    *p\varyings[i]\sourceMember = -1
    i = i + 1
  Wend
EndProcedure

Procedure avk42ClearVertexPairResult(*r.AvkIrV3d42VertexPairResult)
  Protected i.i
  If *r = 0 : ProcedureReturn 0 : EndIf
  i = 0 : While i < SizeOf(AvkIrV3d42VertexPairResult) : PokeA(*r + i, 0) : i = i + 1 : Wend
EndProcedure

Procedure.i avk42VertexSelectionType(*m.AvkIrModule, variableId.i, member.i)
  Protected *v.AvkIrVariable = avkIrFindVariable(*m, variableId)
  Protected *p.AvkIrType
  Protected *s.AvkIrType
  Protected typeId.i
  If *v = 0 : ProcedureReturn 0 : EndIf
  *p = avkIrFindType(*m, *v\pointerType)
  If *p = 0 Or *p\kind <> #ANVIL_IR_TYPE_POINTER : ProcedureReturn 0 : EndIf
  typeId = *p\pointeeType
  If member >= 0
    *s = avkIrFindType(*m, typeId)
    If *s = 0 Or *s\kind <> #ANVIL_IR_TYPE_STRUCT Or member >= *s\memberCount : ProcedureReturn 0 : EndIf
    typeId = avkIrMemberType(*s, member)
  EndIf
  ProcedureReturn typeId
EndProcedure

Procedure.i avk42VertexMemberDecoration(*m.AvkIrModule, variableId.i, member.i, kind.i)
  Protected *v.AvkIrVariable = avkIrFindVariable(*m, variableId)
  Protected *p.AvkIrType
  If *v = 0 Or member < 0 : ProcedureReturn -1 : EndIf
  *p = avkIrFindType(*m, *v\pointerType)
  If *p = 0 Or *p\kind <> #ANVIL_IR_TYPE_POINTER : ProcedureReturn -1 : EndIf
  ProcedureReturn avk42Decoration(*m, *p\pointeeType, member, kind)
EndProcedure

Procedure.i avk42VertexFloatShape(*m.AvkIrModule, typeId.i, lanes.i)
  ProcedureReturn Bool(avkIrFloatLanes(*m, typeId) = lanes)
EndProcedure

Procedure.i avk42VertexPositionMemberValid(*m.AvkIrModule, pointerId.i, variableId.i, member.i)
  Protected *v.AvkIrVariable = avkIrFindVariable(*m, variableId)
  Protected *basePointer.AvkIrType
  Protected *block.AvkIrType
  Protected *chain.AvkIrNode = avkIrFindNode(*m, pointerId)
  Protected *memberPointer.AvkIrType
  Protected memberType.i
  If *v = 0 Or *v\storageClass <> #ANVIL_IR_STORAGE_OUTPUT Or member < 0 Or *chain = 0 Or *chain\kind <> #ANVIL_IR_OP_ACCESS_CHAIN : ProcedureReturn 0 : EndIf
  *basePointer = avkIrFindType(*m, *v\pointerType)
  If *basePointer = 0 Or *basePointer\kind <> #ANVIL_IR_TYPE_POINTER Or *basePointer\storageClass <> #ANVIL_IR_STORAGE_OUTPUT : ProcedureReturn 0 : EndIf
  *block = avkIrFindType(*m, *basePointer\pointeeType)
  If *block = 0 Or *block\kind <> #ANVIL_IR_TYPE_STRUCT Or member >= *block\memberCount : ProcedureReturn 0 : EndIf
  If avk42Decoration(*m, *block\sourceId, -1, #ANVIL_IR_DEC_BLOCK) < 0 : ProcedureReturn 0 : EndIf
  If avk42Decoration(*m, *block\sourceId, member, #ANVIL_IR_DEC_BUILTIN) <> #ANVIL_IR_BUILTIN_POSITION : ProcedureReturn 0 : EndIf
  memberType = avkIrMemberType(*block, member)
  If avk42VertexFloatShape(*m, memberType, 4) = 0 : ProcedureReturn 0 : EndIf
  *memberPointer = avkIrFindType(*m, *chain\resultType)
  If *memberPointer = 0 Or *memberPointer\kind <> #ANVIL_IR_TYPE_POINTER Or *memberPointer\storageClass <> #ANVIL_IR_STORAGE_OUTPUT Or *memberPointer\pointeeType <> memberType : ProcedureReturn 0 : EndIf
  ProcedureReturn 1
EndProcedure

Procedure.i avk42VertexScalarBits(*m.AvkIrModule, id.i, bits.i)
  Protected *c.AvkIrConstant = avkIrFindConstant(*m, id)
  Protected *t.AvkIrType
  If *c = 0 Or *c\wordCount <> 1 Or *c\componentCount <> 0 Or (*c\word0 & $FFFFFFFF) <> (bits & $FFFFFFFF) : ProcedureReturn 0 : EndIf
  *t = avkIrFindType(*m, *c\typeId)
  If *t = 0 Or *t\kind <> #ANVIL_IR_TYPE_FLOAT Or *t\width <> 32 : ProcedureReturn 0 : EndIf
  ProcedureReturn 1
EndProcedure

Procedure.i avk42VertexWholeInputLoad(*m.AvkIrModule, valueId.i, lanes.i, *variableOut)
  Protected *n.AvkIrNode = avkIrFindNode(*m, valueId)
  Protected *v.AvkIrVariable
  If *n = 0 Or *n\kind <> #ANVIL_IR_OP_LOAD Or *n\operandCount <> 1 : ProcedureReturn 0 : EndIf
  *v = avkIrFindVariable(*m, *n\operand0)
  If *v = 0 Or *v\storageClass <> #ANVIL_IR_STORAGE_INPUT : ProcedureReturn 0 : EndIf
  If avk42VertexFloatShape(*m, *n\resultType, lanes) = 0 : ProcedureReturn 0 : EndIf
  If *n\resultType <> avk42VertexSelectionType(*m, *v\sourceId, -1) : ProcedureReturn 0 : EndIf
  If avk42Decoration(*m, *v\sourceId, -1, #ANVIL_IR_DEC_LOCATION) < 0 : ProcedureReturn 0 : EndIf
  If avk42Decoration(*m, *v\sourceId, -1, #ANVIL_IR_DEC_BUILTIN) >= 0 : ProcedureReturn 0 : EndIf
  PokeI(*variableOut, *v\sourceId)
  ProcedureReturn *n\sourceId
EndProcedure

Procedure.i avk42VertexPositionValue(*m.AvkIrModule, valueId.i, outputType.i, *loadOut, *variableOut, *scaleLoadOut, *scaleVariableOut, *depthOne)
  Protected *construct.AvkIrNode = avkIrFindNode(*m, valueId)
  Protected *x.AvkIrNode
  Protected *y.AvkIrNode
  Protected *px.AvkIrNode
  Protected *py.AvkIrNode
  Protected *sx.AvkIrNode
  Protected *sy.AvkIrNode
  Protected loadId.i
  Protected variableId.i
  Protected scaleLoad.i
  Protected scaleVariable.i
  If *construct = 0 Or *construct\kind <> #ANVIL_IR_OP_COMPOSITE_CONSTRUCT Or *construct\operandCount <> 4 Or *construct\resultType <> outputType
    ProcedureReturn 0
  EndIf
  *x = avkIrFindNode(*m, *construct\operand0)
  *y = avkIrFindNode(*m, *construct\operand1)
  PokeI(*depthOne, avk42VertexScalarBits(*m, *construct\operand2, $3F800000))
  If (PeekI(*depthOne)=0 And avk42VertexScalarBits(*m, *construct\operand2, $00000000)=0) Or avk42VertexScalarBits(*m, *construct\operand3, $3F800000)=0
    ProcedureReturn 0
  EndIf
  PokeI(*scaleLoadOut, 0) : PokeI(*scaleVariableOut, 0)
  If *x <> 0 And *y <> 0 And *x\kind = #ANVIL_IR_OP_FMUL And *y\kind = #ANVIL_IR_OP_FMUL
    If *x\operandCount <> 2 Or *y\operandCount <> 2 Or avk42VertexFloatShape(*m, *x\resultType, 1) = 0 Or *y\resultType <> *x\resultType : ProcedureReturn 0 : EndIf
    *px = avkIrFindNode(*m, *x\operand0) : *py = avkIrFindNode(*m, *y\operand0)
    *sx = avkIrFindNode(*m, *x\operand1) : *sy = avkIrFindNode(*m, *y\operand1)
    If *px = 0 Or *py = 0 Or *sx = 0 Or *sy = 0 : ProcedureReturn 0 : EndIf
    If *px\kind <> #ANVIL_IR_OP_COMPOSITE_EXTRACT Or *py\kind <> #ANVIL_IR_OP_COMPOSITE_EXTRACT Or *sx\kind <> #ANVIL_IR_OP_COMPOSITE_EXTRACT Or *sy\kind <> #ANVIL_IR_OP_COMPOSITE_EXTRACT : ProcedureReturn 0 : EndIf
    If *px\operandCount <> 1 Or *py\operandCount <> 1 Or *sx\operandCount <> 1 Or *sy\operandCount <> 1 : ProcedureReturn 0 : EndIf
    If *px\literalCount <> 1 Or *py\literalCount <> 1 Or *sx\literalCount <> 1 Or *sy\literalCount <> 1 : ProcedureReturn 0 : EndIf
    If *px\literal0 <> 0 Or *py\literal0 <> 1 Or *sx\literal0 <> 0 Or *sy\literal0 <> 1 Or *px\operand0 <> *py\operand0 Or *sx\operand0 <> *sy\operand0 : ProcedureReturn 0 : EndIf
    loadId = avk42VertexWholeInputLoad(*m, *px\operand0, 2, @variableId)
    scaleLoad = avk42VertexWholeInputLoad(*m, *sx\operand0, 2, @scaleVariable)
    If loadId = 0 Or scaleLoad = 0 Or variableId = scaleVariable Or *px\resultType <> *x\resultType Or *sx\resultType <> *x\resultType : ProcedureReturn 0 : EndIf
    PokeI(*loadOut, loadId) : PokeI(*variableOut, variableId)
    PokeI(*scaleLoadOut, scaleLoad) : PokeI(*scaleVariableOut, scaleVariable)
    ProcedureReturn 1
  EndIf
  If *x = 0 Or *y = 0 Or *x\kind <> #ANVIL_IR_OP_COMPOSITE_EXTRACT Or *y\kind <> #ANVIL_IR_OP_COMPOSITE_EXTRACT
    ProcedureReturn 0
  EndIf
  If *x\operandCount <> 1 Or *y\operandCount <> 1 Or *x\literalCount <> 1 Or *y\literalCount <> 1 Or *x\literal0 <> 0 Or *y\literal0 <> 1 Or *x\operand0 <> *y\operand0
    ProcedureReturn 0
  EndIf
  If avk42VertexFloatShape(*m, *x\resultType, 1) = 0 Or *y\resultType <> *x\resultType : ProcedureReturn 0 : EndIf
  loadId = avk42VertexWholeInputLoad(*m, *x\operand0, 2, @variableId)
  If loadId = 0 : ProcedureReturn 0 : EndIf
  PokeI(*loadOut, loadId) : PokeI(*variableOut, variableId)
  ProcedureReturn 1
EndProcedure

; A bounded scalar arithmetic graph is the first general vertex transform
; path. All leaves are float32 components of Location inputs, or exact zero
; and one. The verifier has already checked SSA dominance and operand types.
Procedure.i avk42VertexPositionGraph(*m.AvkIrModule, xId.i, yId.i, *variableOut, *readsVertexId)
  Protected sp.i = 0
  Protected id.i
  Protected i.i
  Protected lanes.i
  Protected variableId.i
  Protected firstVariable.i = 0
  Protected arithmeticCount.i = 0
  Protected *n.AvkIrNode
  Protected *load.AvkIrNode
  Dim pending.i[512]
  i = 0 : While i < 193 : avk42VertexGraphUsed[i] = 0 : i = i + 1 : Wend
  pending[sp] = xId : sp = sp + 1
  pending[sp] = yId : sp = sp + 1
  While sp > 0
    sp = sp - 1 : id = pending[sp]
    If id <= 0 Or id >= 193 : ProcedureReturn 0 : EndIf
    If avk42VertexGraphUsed[id] <> 0 : Continue : EndIf
    If avk42VertexScalarBits(*m, id, $00000000) <> 0 Or avk42VertexScalarBits(*m, id, $3F800000) <> 0 : Continue : EndIf
    *n = avkIrFindNode(*m, id)
    If *n = 0 Or avk42VertexFloatShape(*m, *n\resultType, 1) = 0 : ProcedureReturn 0 : EndIf
    If *n\kind = #ANVIL_IR_OP_LOAD
      If avk42VertexWholeInputLoad(*m, id, 1, @variableId) = 0 : ProcedureReturn 0 : EndIf
      If firstVariable = 0 : firstVariable = variableId : EndIf
    ElseIf *n\kind = #ANVIL_IR_OP_COMPOSITE_EXTRACT
      If *n\operandCount <> 1 Or *n\literalCount <> 1 : ProcedureReturn 0 : EndIf
      *load = avkIrFindNode(*m, *n\operand0)
      If *load = 0 : ProcedureReturn 0 : EndIf
      lanes = avkIrFloatLanes(*m, *load\resultType)
      If lanes < 2 Or lanes > 4 Or *n\literal0 < 0 Or *n\literal0 >= lanes : ProcedureReturn 0 : EndIf
      variableId = 0
      If avk42VertexWholeInputLoad(*m, *n\operand0, lanes, @variableId) = 0 : ProcedureReturn 0 : EndIf
      If firstVariable = 0 : firstVariable = variableId : EndIf
      avk42VertexGraphUsed[*load\sourceId] = 1
    ElseIf *n\kind = #ANVIL_IR_OP_S_TO_F
      *load = avkIrFindNode(*m, *n\operand0)
      If *load = 0 Or *load\kind <> #ANVIL_IR_OP_LOAD : ProcedureReturn 0 : EndIf
      If avk42Decoration(*m, *load\operand0, -1, #ANVIL_IR_DEC_BUILTIN) <> #ANVIL_IR_BUILTIN_VERTEX_INDEX : ProcedureReturn 0 : EndIf
      PokeI(*readsVertexId, 1)
      arithmeticCount = arithmeticCount + 1
      If arithmeticCount > #ANVIL_IR_V3D42_MAX_POSITION_ARITHMETIC : ProcedureReturn 0 : EndIf
    ElseIf *n\kind = #ANVIL_IR_OP_FADD Or *n\kind = #ANVIL_IR_OP_FMUL Or *n\kind = #ANVIL_IR_OP_FSUB
      arithmeticCount = arithmeticCount + 1
      If arithmeticCount > #ANVIL_IR_V3D42_MAX_POSITION_ARITHMETIC : ProcedureReturn 0 : EndIf
      If *n\operandCount <> 2 Or sp > 509 : ProcedureReturn 0 : EndIf
      pending[sp] = *n\operand0 : sp = sp + 1
      pending[sp] = *n\operand1 : sp = sp + 1
    Else
      ProcedureReturn 0
    EndIf
    avk42VertexGraphUsed[id] = 1
  Wend
  If firstVariable = 0 Or arithmeticCount = 0 : ProcedureReturn 0 : EndIf
  PokeI(*variableOut, firstVariable)
  ProcedureReturn 1
EndProcedure

Procedure.i avk42BuildVertexPlan(*m.AvkIrModule, *p.AvkIrV3d42VertexPlan, drop.i)
  Protected i.i
  Protected location.i
  Protected builtIn.i
  Protected varLocation.i
  Protected varBuiltIn.i
  Protected memberLocation.i
  Protected memberBuiltIn.i
  Protected variableId.i
  Protected member.i
  Protected outputType.i
  Protected sourceVariable.i
  Protected sourceLoad.i
  Protected scaleLoad.i
  Protected scaleVariable.i
  Protected count.i
  Protected total.i
  Protected *n.AvkIrNode
  Protected *construct.AvkIrNode
  Protected *v.AvkIrVariable
  Protected *packed.AvkIrV3d42VertexVarying
  Protected *vary.AvkIrV3d42VertexVarying
  avk42ClearVertexPlan(*p)
  i = 0
  While i < *m\nodeCount
    *n = avkIrNodeAt(*m, i)
    If *n\kind = #ANVIL_IR_OP_STORE
      variableId = 0 : member = -1
      If avk42PointerSelection(*m, *n\operand0, @variableId, @member) = 0
        ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, *n\operand0, *n\sourceOpcode, 2)
      EndIf
      *v = avkIrFindVariable(*m, variableId)
      If *v = 0 Or *v\storageClass <> #ANVIL_IR_STORAGE_OUTPUT
        ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, variableId, *n\sourceOpcode, 2)
      EndIf
      varLocation = avk42Decoration(*m, variableId, -1, #ANVIL_IR_DEC_LOCATION)
      varBuiltIn = avk42Decoration(*m, variableId, -1, #ANVIL_IR_DEC_BUILTIN)
      memberLocation = avk42VertexMemberDecoration(*m, variableId, member, #ANVIL_IR_DEC_LOCATION)
      memberBuiltIn = avk42VertexMemberDecoration(*m, variableId, member, #ANVIL_IR_DEC_BUILTIN)
      If member >= 0
        If varLocation >= 0 Or varBuiltIn >= 0
          ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, variableId, *n\sourceOpcode, 2)
        EndIf
        location = memberLocation : builtIn = memberBuiltIn
      Else
        If memberLocation >= 0 Or memberBuiltIn >= 0
          ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, variableId, *n\sourceOpcode, 2)
        EndIf
        location = varLocation : builtIn = varBuiltIn
      EndIf
      If (location >= 0 And builtIn >= 0) Or (location < 0 And builtIn < 0)
        ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, variableId, *n\sourceOpcode, 2)
      EndIf
      outputType = avk42VertexSelectionType(*m, variableId, member)
      If builtIn >= 0
        If builtIn <> #ANVIL_IR_BUILTIN_POSITION Or *p\positionOutputVariableId <> 0 Or avk42VertexFloatShape(*m, outputType, 4) = 0
          ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, variableId, *n\sourceOpcode, 2)
        EndIf
        If member >= 0 And avk42VertexPositionMemberValid(*m, *n\operand0, variableId, member) = 0
          ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, variableId, *n\sourceOpcode, 2)
        EndIf
        sourceLoad = 0 : sourceVariable = 0 : scaleLoad = 0 : scaleVariable = 0
        sourceLoad=avk42VertexWholeInputLoad(*m,*n\operand1,4,@sourceVariable)
        If sourceLoad
          *p\positionWholeVec4=1
        ElseIf avk42VertexPositionValue(*m, *n\operand1, outputType, @sourceLoad, @sourceVariable, @scaleLoad, @scaleVariable, @*p\positionDepthOne) = 0
          *construct = avkIrFindNode(*m, *n\operand1)
          If *construct = 0 Or *construct\kind <> #ANVIL_IR_OP_COMPOSITE_CONSTRUCT Or *construct\operandCount <> 4 Or *construct\resultType <> outputType
            ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, *n\operand1, *n\sourceOpcode, 2)
          EndIf
          *p\positionDepthOne=avk42VertexScalarBits(*m,*construct\operand2,$3F800000)
          If (*p\positionDepthOne=0 And avk42VertexScalarBits(*m,*construct\operand2,0)=0) Or avk42VertexScalarBits(*m,*construct\operand3,$3F800000)=0
            ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, *n\operand1, *n\sourceOpcode, 2)
          EndIf
          If avk42VertexPositionGraph(*m, *construct\operand0, *construct\operand1, @sourceVariable, @*p\readsVertexId) = 0
            ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, *n\operand1, *n\sourceOpcode, 2)
          EndIf
          *p\positionGeneral = 1 : *p\positionXValueId = *construct\operand0 : *p\positionYValueId = *construct\operand1
        EndIf
        *p\positionOutputVariableId = variableId : *p\positionOutputMember = member
        *p\positionInputVariableId = sourceVariable : *p\positionInputMember = -1 : *p\positionLoadId = sourceLoad
        *p\positionScaleVariableId = scaleVariable : *p\positionScaleLoadId = scaleLoad
        *p\positionScaled = Bool(scaleVariable <> 0)
      Else
        If member >= 0 Or location < 0 Or location >= #ANVIL_IR_V3D42_MAX_IO
          ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, variableId, *n\sourceOpcode, 2)
        EndIf
        ; An output nobody reads leaves no trace in either program.
        If drop & (1 << location) : i = i + 1 : Continue : EndIf
        *vary = *p + OffsetOf(AvkIrV3d42VertexPlan\varyings) + location * SizeOf(AvkIrV3d42VertexVarying)
        If *vary\components <> 0
          ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, variableId, *n\sourceOpcode, 2)
        EndIf
        *vary\components = avkIrFloatLanes(*m, outputType)
        If *vary\components < 1 Or *vary\components > 4
          ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, variableId, *n\sourceOpcode, 2)
        EndIf
        sourceVariable = 0
        sourceLoad = avk42VertexWholeInputLoad(*m, *n\operand1, *vary\components, @sourceVariable)
        If sourceLoad = 0 Or avk42VertexSelectionType(*m, sourceVariable, -1) <> outputType
          ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, *n\operand1, *n\sourceOpcode, 2)
        EndIf
        *vary\location = location : *vary\outputVariableId = variableId : *vary\outputMember = -1
        *vary\sourceVariableId = sourceVariable : *vary\sourceMember = -1 : *vary\sourceLoadId = sourceLoad
      EndIf
    EndIf
    i = i + 1
  Wend
  If *p\positionOutputVariableId = 0
    ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, *m\entryFunctionId, #ANVIL_IR_SPV_STORE, 2)
  EndIf
  ; Close the gaps. The order stays that of the Locations, in which the
  ; hardware hands the components to the fragment program.
  count = 0 : total = 0 : i = 0
  While i < #ANVIL_IR_V3D42_MAX_IO
    *vary = *p + OffsetOf(AvkIrV3d42VertexPlan\varyings) + i * SizeOf(AvkIrV3d42VertexVarying)
    If *vary\components > 0
      total = total + *vary\components
      If i <> count
        *packed = *p + OffsetOf(AvkIrV3d42VertexPlan\varyings) + count * SizeOf(AvkIrV3d42VertexVarying)
        For member = 0 To SizeOf(AvkIrV3d42VertexVarying) - 8 Step 8
          PokeI(*packed + member, PeekI(*vary + member)) : PokeI(*vary + member, 0)
        Next
      EndIf
      count = count + 1
    EndIf
    i = i + 1
  Wend
  If total > #ANVIL_IR_V3D42_MAX_SLOT + 1 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, *m\entryFunctionId, #ANVIL_IR_SPV_STORE, 2) : EndIf
  *p\varyingCount = count : *p\varyingComponents = total
  ProcedureReturn 0
EndProcedure

; drop: a bit per Location that is left out of the plan.
Procedure.i AnvilVkIrV3d42PlanVertexDropping(*m.AvkIrModule, *p.AvkIrV3d42VertexPlan, drop.i)
  Protected rc.i
  Protected i.i
  avk42Error = 0 : avk42SourceId = 0 : avk42SourceOpcode = 0 : avk42Stage = 0
  If *p = 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ARGS, 0, 0, 1) : EndIf
  ; Planning is transactional too: a rejected module cannot partially replace
  ; a caller-owned canonical plan.
  avk42ClearVertexPlan(@avk42VertexPlanPending)
  If *m = 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ARGS, 0, 0, 1) : EndIf
  rc = AnvilVkIrVerify(*m)
  If rc <> 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_IR, AnvilVkIrLastId(), AnvilVkIrLastOpcode(), 1) : EndIf
  If *m\stage <> #ANVIL_IR_STAGE_VERTEX : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, *m\entryFunctionId, *m\entryFunctionOpcode, 1) : EndIf
  rc = avk42BuildVertexPlan(*m, @avk42VertexPlanPending, drop)
  If rc <> 0 : ProcedureReturn rc : EndIf
  i = 0 : While i < SizeOf(AvkIrV3d42VertexPlan) : PokeA(*p + i, PeekA(@avk42VertexPlanPending + i)) : i = i + 1 : Wend
  ProcedureReturn 0
EndProcedure

Procedure.i AnvilVkIrV3d42PlanVertex(*m.AvkIrModule, *p.AvkIrV3d42VertexPlan)
  ProcedureReturn AnvilVkIrV3d42PlanVertexDropping(*m, *p, 0)
EndProcedure

Procedure.i avk42VertexValidateInputs(*m.AvkIrModule, *p.AvkIrV3d42VertexPlan, *t.AvkIrV3d42VertexPairTarget, *slotsOut)
  Protected i.i
  Protected j.i
  Protected count.i
  Protected location.i
  Protected expectedSlot.i
  Protected comps.i
  Protected *v.AvkIrVariable
  Protected *io.AvkIrV3d42Io
  Protected *found.AvkIrV3d42Io
  Protected *vary.AvkIrV3d42VertexVarying
  If avk42ValidateIoStage(*m, *t\inputs, *t\inputCount, #ANVIL_IR_STORAGE_INPUT, 0, 3) <> 0 : ProcedureReturn avk42Error : EndIf
  count = 0
  i = 0
  While i < *m\variableCount
    *v = avkIrVariableAt(*m, i)
    If *v\storageClass = #ANVIL_IR_STORAGE_INPUT
      location = avk42Decoration(*m, *v\sourceId, -1, #ANVIL_IR_DEC_LOCATION)
      If location >= 0 : If location + 1 > count : count = location + 1 : EndIf : EndIf
    EndIf
    i = i + 1
  Wend
  If count <> *t\inputCount Or count < 1 Or count > #ANVIL_IR_V3D42_MAX_IO
    ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, *m\entryFunctionId, *m\entryFunctionOpcode, 3)
  EndIf
  expectedSlot = 0 : location = 0
  While location < count
    *found = 0 : i = 0
    While i < *t\inputCount
      *io = avk42IoAt(*t\inputs, i)
      If *io\member = -1 And avk42Decoration(*m, *io\variableId, -1, #ANVIL_IR_DEC_LOCATION) = location : *found = *io : EndIf
      i = i + 1
    Wend
    If *found = 0 Or *found\firstSlot <> expectedSlot : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, location, #ANVIL_IR_SPV_VARIABLE, 3) : EndIf
    expectedSlot = expectedSlot + *found\components : location = location + 1
  Wend
  If expectedSlot < 1 Or expectedSlot > #ANVIL_IR_V3D42_MAX_SLOT + 1 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_RANGE, expectedSlot, 0, 3) : EndIf
  *found = avk42FindIo(*t\inputs, *t\inputCount, *p\positionInputVariableId, -1)
  If *found = 0
    ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, *p\positionInputVariableId, #ANVIL_IR_SPV_LOAD, 3)
  EndIf
  If (*p\positionWholeVec4 And *found\components<>4) Or (*p\positionWholeVec4=0 And *p\positionGeneral=0 And *found\components<>2) Or (*found\components<1 Or *found\components>4)
    ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, *p\positionInputVariableId, #ANVIL_IR_SPV_LOAD, 3)
  EndIf
  If *p\positionScaled
    *found = avk42FindIo(*t\inputs, *t\inputCount, *p\positionScaleVariableId, -1)
    If *found = 0 Or *found\components <> 2 Or *p\positionScaleVariableId = *p\positionInputVariableId
      ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, *p\positionScaleVariableId, #ANVIL_IR_SPV_LOAD, 3)
    EndIf
  EndIf
  i = 0
  While i < *p\varyingCount
    *vary = *p + OffsetOf(AvkIrV3d42VertexPlan\varyings) + i * SizeOf(AvkIrV3d42VertexVarying)
    *found = avk42FindIo(*t\inputs, *t\inputCount, *vary\sourceVariableId, -1)
    If *found = 0 Or *found\components <> *vary\components
      ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, *vary\sourceVariableId, #ANVIL_IR_SPV_LOAD, 3)
    EndIf
    i = i + 1
  Wend
  PokeI(*slotsOut, expectedSlot)
  ProcedureReturn 0
EndProcedure

Procedure.i avk42VertexF32FromInt(n.i)
  Protected e.i
  Protected m.i
  If n <= 0 Or n >= 16777216 : ProcedureReturn 0 : EndIf
  e = 0 : m = n
  While m > 1 : m = m >> 1 : e = e + 1 : Wend
  m = (n << (23 - e)) & $7FFFFF
  ProcedureReturn ((e + 127) << 23) | m
EndProcedure

Procedure avk42VertexFillUniform(base.i, words.i, halfW.i, halfH.i)
  Protected i.i = 0
  While i < words - 4 : PokeL(base + (i * 4), i) : i = i + 1 : Wend
  PokeL(base + (i * 4), $00000000) : PokeL(base + ((i + 1) * 4), $3F800000)
  PokeL(base + ((i + 2) * 4), avk42VertexF32FromInt(halfW))
  PokeL(base + ((i + 3) * 4), avk42VertexF32FromInt(halfH))
EndProcedure

Procedure.i avk42VertexFourWay(inputSlots.i, readsVertexId.i, varyingComponents.i)
  ; More than four output components need more index registers too.
  If varyingComponents > 4 : ProcedureReturn 0 : EndIf
  ; A system ID adds a VPM word. Wide input vectors need RF32 and above.
  ProcedureReturn Bool(inputSlots <= 14 And (readsVertexId = 0 Or inputSlots <= 12))
EndProcedure

Procedure.i avk42VertexEmitGraph(*m.AvkIrModule, *t.AvkIrV3d42VertexPairTarget, *p.AvkIrV3d42VertexPlan, b.i, temp.i, kcount.i, inputSlots.i, *xOut, *yOut)
  Protected i.i
  Protected id.i
  Protected left.i
  Protected right.i
  Protected leftId.i
  Protected rightId.i
  Protected destReg.i
  Protected freeCount.i = 0
  Protected rc.i
  Protected *n.AvkIrNode
  Protected *c.AvkIrConstant
  Protected *io.AvkIrV3d42Io
  Protected lastRegister.i = 31
  Dim freeReg.i[64]
  Dim scratch.i[64]
  If avk42VertexFourWay(inputSlots, *p\readsVertexId, *p\varyingComponents) = 0 : lastRegister = 63 : EndIf
  ; The thread count determines the RF limit. Input index registers
  ; above the live output indices become free after the VPM loads. The
  ; registers above the viewport temporaries form a second disjoint pool.
  For i = lastRegister To temp + 2 Step -1
    scratch[i] = 1 : freeReg[freeCount] = i : freeCount = freeCount + 1
  Next
  For i = inputSlots - 1 To 6 + *p\varyingComponents Step -1
    scratch[i] = 1 : freeReg[freeCount] = i : freeCount = freeCount + 1
  Next
  i = 0 : While i < 193 : avk42VertexGraphReg[i] = -1 : i = i + 1 : Wend
  i = 0 : While i < 193 : avk42VertexGraphUses[i] = 0 : i = i + 1 : Wend
  avk42VertexGraphUses[*p\positionXValueId] = avk42VertexGraphUses[*p\positionXValueId] + 1
  avk42VertexGraphUses[*p\positionYValueId] = avk42VertexGraphUses[*p\positionYValueId] + 1
  i = 0
  While i < *m\nodeCount
    *n = avkIrNodeAt(*m, i) : id = *n\sourceId
    If id > 0 And id < 193 And avk42VertexGraphUsed[id] <> 0 And (*n\kind = #ANVIL_IR_OP_FADD Or *n\kind = #ANVIL_IR_OP_FMUL Or *n\kind = #ANVIL_IR_OP_FSUB)
      avk42VertexGraphUses[*n\operand0] = avk42VertexGraphUses[*n\operand0] + 1
      avk42VertexGraphUses[*n\operand1] = avk42VertexGraphUses[*n\operand1] + 1
    EndIf
    i = i + 1
  Wend
  i = 0
  While i < *m\constantCount
    *c = avkIrConstantAt(*m, i)
    If avk42VertexScalarBits(*m, *c\sourceId, $00000000) <> 0 : avk42VertexGraphReg[*c\sourceId] = kcount : EndIf
    If avk42VertexScalarBits(*m, *c\sourceId, $3F800000) <> 0 : avk42VertexGraphReg[*c\sourceId] = kcount + 1 : EndIf
    i = i + 1
  Wend
  i = 0
  While i < *m\nodeCount
    *n = avkIrNodeAt(*m, i) : id = *n\sourceId
    If id > 0 And id < 193 And avk42VertexGraphUsed[id] <> 0
      If *n\kind = #ANVIL_IR_OP_S_TO_F
        ; The VPM system value precedes every application attribute.
        avk42VertexGraphReg[id] = b - 1
      ElseIf *n\kind = #ANVIL_IR_OP_LOAD
        *io = avk42FindIo(*t\inputs, *t\inputCount, *n\operand0, -1)
        If *io = 0 Or *io\components <> avkIrFloatLanes(*m, *n\resultType)
          ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, *n\operand0, *n\sourceOpcode, 4)
        EndIf
        avk42VertexGraphReg[id] = b + *io\firstSlot
      ElseIf *n\kind = #ANVIL_IR_OP_COMPOSITE_EXTRACT
        left = avk42VertexGraphReg[*n\operand0]
        If left < 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, id, *n\sourceOpcode, 4) : EndIf
        avk42VertexGraphReg[id] = left + *n\literal0
      ElseIf *n\kind = #ANVIL_IR_OP_FADD Or *n\kind = #ANVIL_IR_OP_FMUL Or *n\kind = #ANVIL_IR_OP_FSUB
        leftId = *n\operand0 : rightId = *n\operand1
        left = avk42VertexGraphReg[leftId] : right = avk42VertexGraphReg[rightId]
        If left < 0 Or right < 0
          ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_RANGE, id, *n\sourceOpcode, 4)
        EndIf
        If avk42VertexGraphUses[leftId] = 1 And scratch[left] <> 0
          destReg = left
        ElseIf avk42VertexGraphUses[rightId] = 1 And scratch[right] <> 0
          destReg = right
        ElseIf freeCount > 0
          freeCount = freeCount - 1 : destReg = freeReg[freeCount]
        Else
          ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_RANGE, id, *n\sourceOpcode, 4)
        EndIf
        If *n\kind = #ANVIL_IR_OP_FADD
          rc = V3dQpuAdd2(#V3DQ_A_FADD, destReg, 0, #V3DQ_MUX_A, #V3DQ_MUX_B, left, right)
        ElseIf *n\kind = #ANVIL_IR_OP_FSUB
          rc = V3dQpuAdd2(#V3DQ_A_FSUB, destReg, 0, #V3DQ_MUX_A, #V3DQ_MUX_B, left, right)
        Else
          V3dQpuReset() : V3dQpuMul(#V3DQ_M_FMUL, destReg, 0, #V3DQ_MUX_A, #V3DQ_MUX_B) : V3dQpuRaddr(left, right) : rc = V3dQpuEmit()
        EndIf
        If rc <> 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ENCODE, id, *n\sourceOpcode, 4) : EndIf
        ; Keep a dependent read behind the QPU register write latency.
        rc = V3dQpuNop()
        If rc <> 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ENCODE, id, *n\sourceOpcode, 4) : EndIf
        avk42VertexGraphUses[leftId] = avk42VertexGraphUses[leftId] - 1
        If avk42VertexGraphUses[leftId] = 0 And scratch[left] <> 0 And avk42VertexGraphReg[leftId] <> destReg
          freeReg[freeCount] = avk42VertexGraphReg[leftId] : freeCount = freeCount + 1
        EndIf
        avk42VertexGraphUses[rightId] = avk42VertexGraphUses[rightId] - 1
        If avk42VertexGraphUses[rightId] = 0 And scratch[right] <> 0 And avk42VertexGraphReg[rightId] <> destReg
          freeReg[freeCount] = avk42VertexGraphReg[rightId] : freeCount = freeCount + 1
        EndIf
        avk42VertexGraphReg[id] = destReg
      EndIf
    EndIf
    i = i + 1
  Wend
  left = avk42VertexGraphReg[*p\positionXValueId] : right = avk42VertexGraphReg[*p\positionYValueId]
  If left < 0 Or right < 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, *p\positionOutputVariableId, #ANVIL_IR_SPV_STORE, 4) : EndIf
  PokeI(*xOut, left) : PokeI(*yOut, right)
  ProcedureReturn 0
EndProcedure

Procedure.i avk42VertexFmul(dst.i,a.i,b.i)
  V3dQpuReset()
  V3dQpuMul(#V3DQ_M_FMUL,dst,0,#V3DQ_MUX_A,#V3DQ_MUX_B)
  V3dQpuRaddr(a,b)
  ProcedureReturn V3dQpuEmit()
EndProcedure

Procedure.i avk42EmitVertexProgram(*m.AvkIrModule, *p.AvkIrV3d42VertexPlan, *t.AvkIrV3d42VertexPairTarget, inputSlots.i, halfW.i, halfH.i, coordinate.i)
  Protected r.i
  Protected k.i
  Protected c.i
  Protected outSlots.i
  Protected kcount.i
  Protected b.i
  Protected temp.i
  Protected positionX.i
  Protected positionY.i
  Protected positionZ.i,positionW.i,screenZ.i,reciprocalW.i
  Protected slot.i
  Protected code.i
  Protected *pos.AvkIrV3d42Io
  Protected *scale.AvkIrV3d42Io
  Protected *src.AvkIrV3d42Io
  Protected *vary.AvkIrV3d42VertexVarying
  If coordinate <> 0 : outSlots = 6 + *p\varyingComponents : code = @avk42VertexCsScratch[0] : Else : outSlots = 4 + *p\varyingComponents : code = @avk42VertexVsScratch[0] : EndIf
  kcount = outSlots : If inputSlots > kcount : kcount = inputSlots : EndIf
  b = kcount + 4 : temp = b + inputSlots
  *pos = avk42FindIo(*t\inputs, *t\inputCount, *p\positionInputVariableId, -1)
  If *pos = 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, *p\positionInputVariableId, #ANVIL_IR_SPV_LOAD, 3) : EndIf
  positionX = b + *p\readsVertexId + *pos\firstSlot : positionY = positionX + 1
  If *p\positionScaled
    *scale = avk42FindIo(*t\inputs, *t\inputCount, *p\positionScaleVariableId, -1)
    If *scale = 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_LAYOUT, *p\positionScaleVariableId, #ANVIL_IR_SPV_LOAD, 3) : EndIf
  EndIf
  r = V3dQpuProgramBeginSeg(code, #ANVIL_IR_V3D42_CODE_BYTES, 1)
  If r <> 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ENCODE, 0, 0, 4 + Bool(coordinate = 0)) : EndIf
  k = 0
  While k < kcount + 4 And r = 0 : r = V3dQpuNopSig(#V3DQ_SIG_LDUNIFRF, k, 0) : k = k + 1 : Wend
  k = 0
  While k < inputSlots And r = 0 : r = avk42EmitLdvpm(k, b + k) : k = k + 1 : Wend
  If *p\readsVertexId <> 0 And r = 0
    ; The only current consumer of the raw ID is a signed float conversion.
    r = V3dQpuAdd1(#V3DQ_A_ITOF, b, 0, #V3DQ_MUX_A, b)
    If r = 0 : r = V3dQpuNop() : EndIf
    b = b + 1
  EndIf
  If *p\positionGeneral <> 0 And r = 0
    r = avk42VertexEmitGraph(*m, *t, *p, b, temp, kcount, inputSlots, @positionX, @positionY)
    If r <> 0 : ProcedureReturn r : EndIf
    If inputSlots = 14 And *p\readsVertexId = 0 : temp = b + 12 : EndIf
  EndIf
  If *p\positionScaled <> 0 And r = 0
    V3dQpuReset() : V3dQpuMul(#V3DQ_M_FMUL, temp + 2, 0, #V3DQ_MUX_A, #V3DQ_MUX_B) : V3dQpuRaddr(positionX, b + *scale\firstSlot) : r = V3dQpuEmit()
    If r = 0
      V3dQpuReset() : V3dQpuMul(#V3DQ_M_FMUL, temp + 3, 0, #V3DQ_MUX_A, #V3DQ_MUX_B) : V3dQpuRaddr(positionY, b + *scale\firstSlot + 1) : r = V3dQpuEmit()
    EndIf
    If r = 0 : r = V3dQpuNop() : EndIf
    positionX = temp + 2 : positionY = temp + 3
  EndIf
  positionZ=kcount+*p\positionDepthOne : positionW=kcount+1
  screenZ=positionZ : reciprocalW=positionW
  If *p\positionWholeVec4
    ; CS exports homogeneous XYZW for clipping. VS exports z/w and 1/w.
    ; Reuse the zero and one uniform registers after loading the raw inputs.
    temp=kcount+2 : positionZ=positionX+2 : positionW=positionX+3
    screenZ=kcount : reciprocalW=kcount+1
    If r=0 : r=V3dQpuAdd1(#V3DQ_A_RECIP,reciprocalW,0,#V3DQ_MUX_A,positionW) : EndIf
  EndIf
  If r=0 : r=avk42VertexFmul(temp,positionX,kcount+2) : EndIf
  If r=0 : r=avk42VertexFmul(temp+1,positionY,kcount+3) : EndIf
  If *p\positionWholeVec4
    If r=0 : r=avk42VertexFmul(temp,temp,reciprocalW) : EndIf
    If r=0 : r=avk42VertexFmul(temp+1,temp+1,reciprocalW) : EndIf
    If coordinate=0 And r=0 : r=avk42VertexFmul(screenZ,positionZ,reciprocalW) : EndIf
  EndIf
  If r = 0 : r = V3dQpuNop() : EndIf
  If r = 0 : r = V3dQpuAdd1(#V3DQ_A_FTOIN, temp, 0, #V3DQ_MUX_A, temp) : EndIf
  If r = 0 : r = V3dQpuAdd1(#V3DQ_A_FTOIN, temp + 1, 0, #V3DQ_MUX_A, temp + 1) : EndIf
  If coordinate <> 0
    If r = 0 : r = avk42EmitStvpm(0, positionX) : EndIf
    If r = 0 : r = avk42EmitStvpm(1, positionY) : EndIf
    If r = 0 : r = avk42EmitStvpm(2, positionZ) : EndIf
    If r = 0 : r = avk42EmitStvpm(3, positionW) : EndIf
    If r = 0 : r = avk42EmitStvpm(4, temp) : EndIf
    If r = 0 : r = avk42EmitStvpm(5, temp + 1) : EndIf
    slot = 6
  Else
    If r = 0 : r = avk42EmitStvpm(0, temp) : EndIf
    If r = 0 : r = avk42EmitStvpm(1, temp + 1) : EndIf
    If *t\viewportDepthTransform <> 0
      ; XY is already exported, so its two registers can hold depth scale
      ; and offset. The coordinate shader retains homogeneous clip Z and W.
      If r = 0 : r = V3dQpuNopSig(#V3DQ_SIG_LDUNIFRF, kcount + 2, 0) : EndIf
      If r = 0 : r = V3dQpuNopSig(#V3DQ_SIG_LDUNIFRF, kcount + 3, 0) : EndIf
      If r = 0 : r = avk42VertexFmul(kcount + 2, screenZ, kcount + 2) : EndIf
      If r = 0 : r = V3dQpuAdd2(#V3DQ_A_FADD, kcount + 2, 0, #V3DQ_MUX_A, #V3DQ_MUX_B, kcount + 2, kcount + 3) : EndIf
      screenZ = kcount + 2
      If r = 0 : r = V3dQpuNop() : EndIf
    EndIf
    If r = 0 : r = avk42EmitStvpm(2, screenZ) : EndIf
    If r = 0 : r = avk42EmitStvpm(3, reciprocalW) : EndIf
    slot = 4
  EndIf
  k = 0
  While k < *p\varyingCount And r = 0
    *vary = *p + OffsetOf(AvkIrV3d42VertexPlan\varyings) + k * SizeOf(AvkIrV3d42VertexVarying)
    *src = avk42FindIo(*t\inputs, *t\inputCount, *vary\sourceVariableId, -1)
    c = 0
    While c < *vary\components And r = 0
      r = avk42EmitStvpm(slot, b + *src\firstSlot + c) : slot = slot + 1 : c = c + 1
    Wend
    k = k + 1
  Wend
  If r = 0 : r = V3dQpuAdd0(#V3DQ_A_VPMWT, #V3DQ_WADDR_NOP, 1) : EndIf
  If r = 0 : r = V3dQpuProgramEndThrsw() : EndIf
  If r = 0 : r = V3dQpuProgramEnd() : EndIf
  If r <> 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ENCODE, 0, 0, 4 + Bool(coordinate = 0)) : EndIf
  ProcedureReturn 0
EndProcedure

Procedure.i avk42VertexSpanOk(base.i, capacity.i, bytes.i, alignment.i)
  If base = 0 Or (base & (alignment - 1)) <> 0 Or capacity < bytes : ProcedureReturn 0 : EndIf
  ProcedureReturn Bool(avk42RangeEnd(base, bytes) <> 0)
EndProcedure

Procedure.i AnvilVkIrV3d42LowerVertexPair(*m.AvkIrModule, *t.AvkIrV3d42VertexPairTarget, *r.AvkIrV3d42VertexPairResult)
  Protected rc.i
  Protected inputSlots.i
  Protected csK.i
  Protected vsK.i
  Protected halfW.i
  Protected halfH.i
  Protected i.i
  Protected j.i
  Protected *vary.AvkIrV3d42VertexVarying
  Protected *varyInput.AvkIrV3d42Io
  Dim bases.i[4]
  Dim sizes.i[4]
  avk42Error = 0 : avk42SourceId = 0 : avk42SourceOpcode = 0 : avk42Stage = 0
  If *r = 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ARGS, 0, 0, 1) : EndIf
  ; The caller's result is part of the same four-span transaction.  Preserve
  ; it on every refusal and clear only private pending state.
  avk42ClearVertexPairResult(@avk42VertexPairPending)
  If *m = 0 Or *t = 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_ARGS, 0, 0, 1) : EndIf
  rc = AnvilVkIrV3d42PlanVertexDropping(*m, @avk42VertexPlanPending, *t\dropVaryings) : If rc <> 0 : ProcedureReturn rc : EndIf
  rc = avk42VertexValidateInputs(*m, @avk42VertexPlanPending, *t, @inputSlots) : If rc <> 0 : ProcedureReturn rc : EndIf
  inputSlots = inputSlots + avk42VertexPlanPending\readsVertexId
  If avk42VertexPlanPending\positionGeneral <> 0 And avk42VertexFourWay(inputSlots, avk42VertexPlanPending\readsVertexId, avk42VertexPlanPending\varyingComponents)
    ; Coordinate output slots 0..9 remain live as VPM store indices. The
    ; 14-word path reuses index registers 10..13 only after input fetch, and
    ; later overwrites input slots 12..13 for viewport conversion. Refuse a
    ; varying that would still need those input words at the VPM stores.
    If inputSlots = 13 Or inputSlots > 14
      ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, inputSlots, 0, 3)
    EndIf
    If inputSlots = 14
      i = 0
      While i < avk42VertexPlanPending\varyingCount
        *vary = @avk42VertexPlanPending + OffsetOf(AvkIrV3d42VertexPlan\varyings) + i * SizeOf(AvkIrV3d42VertexVarying)
        *varyInput = avk42FindIo(*t\inputs, *t\inputCount, *vary\sourceVariableId, -1)
        If *varyInput = 0 Or (*varyInput\firstSlot + *vary\components) > 12
          ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_UNSUPPORTED, *vary\sourceVariableId, 0, 3)
        EndIf
        i = i + 1
      Wend
    EndIf
  EndIf
  ; Public viewport decoding admits exact whole-pixel extents 1..65535.
  ; Multiplication by 128 is therefore checked by that same bound, cannot
  ; overflow, and remains below 2^23 so the binary32 stream word is exact.
  If *t\viewportWidth <= 0 Or *t\viewportHeight <= 0 Or *t\viewportWidth > 65535 Or *t\viewportHeight > 65535
    ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_RANGE, 0, 0, 3)
  EndIf
  halfW = *t\viewportWidth * 128 : halfH = *t\viewportHeight * 128
  rc = avk42EmitVertexProgram(*m, @avk42VertexPlanPending, *t, inputSlots, halfW, halfH, 1) : If rc <> 0 : ProcedureReturn rc : EndIf
  avk42VertexPairPending\coordinateCodeBytes = V3dQpuProgramBytes()
  csK = 6 + avk42VertexPlanPending\varyingComponents : If inputSlots > csK : csK = inputSlots : EndIf
  avk42VertexPairPending\coordinateUniformWords = csK + 4
  avk42VertexFillUniform(@avk42VertexCsUniform[0], avk42VertexPairPending\coordinateUniformWords, halfW, halfH)
  rc = avk42EmitVertexProgram(*m, @avk42VertexPlanPending, *t, inputSlots, halfW, halfH, 0) : If rc <> 0 : ProcedureReturn rc : EndIf
  avk42VertexPairPending\vertexCodeBytes = V3dQpuProgramBytes()
  vsK = 4 + avk42VertexPlanPending\varyingComponents : If inputSlots > vsK : vsK = inputSlots : EndIf
  avk42VertexPairPending\vertexUniformWords = vsK + 4
  avk42VertexFillUniform(@avk42VertexVsUniform[0], avk42VertexPairPending\vertexUniformWords, halfW, halfH)
  If *t\viewportDepthTransform <> 0
    avk42VertexVsUniform[vsK + 4] = $3F800000
    avk42VertexVsUniform[vsK + 5] = 0
    avk42VertexPairPending\vertexUniformWords = vsK + 6
  EndIf
  avk42VertexPairPending\inputSlots = inputSlots
  avk42VertexPairPending\varyingComponents = avk42VertexPlanPending\varyingComponents
  avk42VertexPairPending\halfWidthEighths = halfW : avk42VertexPairPending\halfHeightEighths = halfH
  bases[0] = *t\coordinateCodeBase : sizes[0] = avk42VertexPairPending\coordinateCodeBytes
  bases[1] = *t\vertexCodeBase : sizes[1] = avk42VertexPairPending\vertexCodeBytes
  bases[2] = *t\coordinateUniformBase : sizes[2] = avk42VertexPairPending\coordinateUniformWords * 4
  bases[3] = *t\vertexUniformBase : sizes[3] = avk42VertexPairPending\vertexUniformWords * 4
  If avk42VertexSpanOk(bases[0], *t\coordinateCodeCapacity, sizes[0], 8) = 0 Or avk42VertexSpanOk(bases[1], *t\vertexCodeCapacity, sizes[1], 8) = 0 Or avk42VertexSpanOk(bases[2], *t\coordinateUniformCapacity, sizes[2], 4) = 0 Or avk42VertexSpanOk(bases[3], *t\vertexUniformCapacity, sizes[3], 4) = 0
    ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_RANGE, 0, 0, 6)
  EndIf
  i = 0
  While i < 4
    j = i + 1
    While j < 4
      If avk42RangesOverlap(bases[i], sizes[i], bases[j], sizes[j]) <> 0 : ProcedureReturn avk42Fail(#ANVIL_IR_V3D42_ERR_RANGE, 0, 0, 6) : EndIf
      j = j + 1
    Wend
    i = i + 1
  Wend
  i = 0 : While i < sizes[0] : PokeA(bases[0] + i, PeekA(@avk42VertexCsScratch[0] + i)) : i = i + 1 : Wend
  i = 0 : While i < sizes[1] : PokeA(bases[1] + i, PeekA(@avk42VertexVsScratch[0] + i)) : i = i + 1 : Wend
  i = 0 : While i < sizes[2] : PokeA(bases[2] + i, PeekA(@avk42VertexCsUniform[0] + i)) : i = i + 1 : Wend
  i = 0 : While i < sizes[3] : PokeA(bases[3] + i, PeekA(@avk42VertexVsUniform[0] + i)) : i = i + 1 : Wend
  i = 0 : While i < SizeOf(AvkIrV3d42VertexPairResult) : PokeA(*r + i, PeekA(@avk42VertexPairPending + i)) : i = i + 1 : Wend
  ProcedureReturn 0
EndProcedure
