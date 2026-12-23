; ======================================================================
;  The SPIR-V front end -- parse, validate, refuse by name, and lower
; ======================================================================
; SPDX-License-Identifier: MIT
;
; Target-neutral. Nothing here knows a QPU register, a VPM slot, a
; control-list packet or a display. It reads a SPIR-V module, decides
; whether every word of it is inside the subset this implementation
; actually executes, and when it is, it writes a small PLAN that a
; backend can lower without ever reading the module again.
;
; The plan is deliberately not an IR. An IR is what the fourth item on
; the compatibility path asks for and it is not what exists here: this
; front end walks a module whose shape is declared, and refuses
; everything else out loud. Calling it a compiler would be a claim about
; arbitrary shaders that nothing in this file supports.
;
; THE WALK IS ITERATIVE AND THAT IS A CHOICE, not a limitation. The
; compiler now has automatic per-invocation frames, so a recursive walker
; would work; SPIR-V's physical layout does not need one. A module is a
; flat instruction stream in which every id is defined before it is used,
; so one pass over it and a table indexed by result id carry all the data
; flow an accepted shader has. Recursion becomes worth having when there
; are expression trees to walk, and the day this file gains arithmetic it
; will gain them - the one place the shape was already tempting is
; avkSpvIsFloatish(), which is written flat with a comment saying why.
;
; ======================================================================
;  WHAT IT ACCEPTS
; ======================================================================
;  One module, one entry point, one function, no control flow.
;
;  A VERTEX shader:
;    * inputs at Location 0..n-1, float or floatN, n <= 4
;    * one output that is BuiltIn Position, written with the x and y of
;      one input, z = the constant 0.0 and w = the constant 1.0
;    * zero or more outputs at a Location, each written with a whole
;      input load - a pass-through varying
;
;  A FRAGMENT shader:
;    * zero or more inputs at a Location
;    * at most one Uniform-storage variable whose type is an OpTypeStruct
;      decorated Block, carrying DescriptorSet 0 and a Binding, and whose
;      first member is a four-component float vector - a uniform buffer
;    * one to four outputs at Locations 0 to 3, each written once, of
;      four components or a scalar integer, and gl_SampleMask[0]. The
;      legacy walk takes one, at Location 0, written with one of: a whole input load (the interpolated varying), a
;      load of member 0 of the push-constant block (the uniform colour),
;      a load of member 0 of the uniform block through an OpAccessChain,
;      or a constant composite of four floats
;    * or a body that only returns: it writes no color, and depth and
;      sample counts still work
;
;  A UNIFORM BLOCK BELONGS TO THE FRAGMENT STAGE ONLY, and a block that
;  is declared and never read is refused as well: the emitted vertex and
;  coordinate programs' uniform streams carry the viewport transform and
;  have no room for a descriptor's words, and a binding nothing reads
;  would still have to be created, bound and written at draw time.
;
;  Everything else is refused. The refusal is a whole sentence, it names
;  the opcode, capability, decoration, built-in or storage class that
;  caused it, and it says what to do instead.
;
; ======================================================================
;  PROVENANCE
; ======================================================================
;  The binary layout, the opcode numbers and the operand orders come from
;  the Khronos SPIR-V specification and its registry:
;    https://registry.khronos.org/SPIR-V/            (the specification,
;      section 2.3 for the physical layout and 3.x for the enumerants)
;    https://docs.vulkan.org/spec/latest/appendices/spirvenv.html
;      (the Vulkan environment: which capabilities, execution models,
;      addressing and memory models a Vulkan implementation must accept,
;      and which validation rules apply to a shader module)
;  Both were CONSULTED, in the sense docs/PROVENANCE_INVENTORY.md defines:
;  the numeric values below are the specification's own, transcribed the
;  way a header's values are; no code from any SPIR-V tool, from
;  SPIRV-Tools, from glslang or from any driver was read, translated or
;  copied. The walker, the validation rules, the refusal set and the plan
;  are this tree's own and are documented as such.

XIncludeFile "Anvil/Graphics/Vulkan/vk_foundation.pbi"

; ----------------------------------------------------------------------
;  The physical layout. SPIR-V specification section 2.3.
; ----------------------------------------------------------------------
#ANVIL_SPV_MAGIC = $07230203
; The same magic seen through a byte swap. A module produced on a
; big-endian host is a real thing to be handed and it is worth naming,
; because the alternative diagnosis - "this is not SPIR-V at all" - sends
; a reader looking in completely the wrong place.
#ANVIL_SPV_MAGIC_SWAPPED = $03022307
#ANVIL_SPV_VERSION_MAX = $00010600      ; SPIR-V 1.6
#ANVIL_SPV_HEADER_WORDS = 5

; Bounds. A module larger than this is refused rather than truncated: a
; front end that stops reading half way through a module and reports
; success is the one failure mode that cannot be caught downstream.
#ANVIL_SPV_MAX_ID = 256
#ANVIL_SPV_MAX_WORDS = 2048             ; 8 KiB of module
#ANVIL_SPV_MAX_ATTRS = 4
#ANVIL_SPV_MAX_VARYINGS = 4
#ANVIL_SPV_MAX_MEMBERS = 4
#ANVIL_SPV_MAX_RECORDS = #ANVIL_SPV_MAX_WORDS

; Public, copy-out semantic record categories. The raw accepted module is
; retained separately, so a longer entry-point string or debug instruction
; never narrows the legacy parser's accepted input.
#ANVIL_SPV_REC_ENVIRONMENT = 1
#ANVIL_SPV_REC_ENTRY       = 2
#ANVIL_SPV_REC_TYPE        = 3
#ANVIL_SPV_REC_CONSTANT    = 4
#ANVIL_SPV_REC_VARIABLE    = 5
#ANVIL_SPV_REC_DECORATION  = 6
#ANVIL_SPV_REC_FUNCTION    = 7
#ANVIL_SPV_REC_BLOCK       = 8
#ANVIL_SPV_REC_NODE        = 9
#ANVIL_SPV_REC_END         = 10
#ANVIL_SPV_REC_CONTROL     = 11
#ANVIL_SPV_REC_PHI_EDGE    = 12

; ----------------------------------------------------------------------
;  Opcodes. Only the ones this file names are listed; the rest are
;  refused by number through AnvilVkSpirvLastOpcode().
; ----------------------------------------------------------------------
#SpvOpNop = 0
#SpvOpUndef = 1
#SpvOpSourceContinued = 2
#SpvOpSource = 3
#SpvOpSourceExtension = 4
#SpvOpName = 5
#SpvOpMemberName = 6
#SpvOpString = 7
#SpvOpLine = 8
#SpvOpExtension = 10
#SpvOpExtInstImport = 11
#SpvOpExtInst = 12
#SpvOpMemoryModel = 14
#SpvOpEntryPoint = 15
#SpvOpExecutionMode = 16
#SpvOpCapability = 17
#SpvOpTypeVoid = 19
#SpvOpTypeBool = 20
#SpvOpTypeInt = 21
#SpvOpTypeFloat = 22
#SpvOpTypeVector = 23
#SpvOpTypeMatrix = 24
#SpvOpTypeImage = 25
#SpvOpTypeSampler = 26
#SpvOpTypeSampledImage = 27
#SpvOpTypeArray = 28
#SpvOpTypeRuntimeArray = 29
#SpvOpTypeStruct = 30
#SpvOpTypePointer = 32
#SpvOpTypeFunction = 33
#SpvOpConstantTrue = 41
#SpvOpConstantFalse = 42
#SpvOpConstant = 43
#SpvOpConstantComposite = 44
#SpvOpConstantNull = 46
#SpvOpFunction = 54
#SpvOpFunctionParameter = 55
#SpvOpFunctionEnd = 56
#SpvOpFunctionCall = 57
#SpvOpVariable = 59
#SpvOpLoad = 61
#SpvOpStore = 62
#SpvOpAccessChain = 65
#SpvOpDecorate = 71
#SpvOpMemberDecorate = 72
#SpvOpDecorationGroup = 73
#SpvOpVectorShuffle = 79
#SpvOpCompositeConstruct = 80
#SpvOpCompositeExtract = 81
#SpvOpSampledImage = 86
#SpvOpImageSampleImplicitLod = 87
#SpvOpImageFetch = 95
#SpvOpImage = 100
#SpvOpConvertFToU = 109
#SpvOpConvertFToS = 110
#SpvOpConvertSToF = 111
#SpvOpConvertUToF = 112
#SpvOpFNegate = 127
#SpvOpIAdd = 128
#SpvOpFAdd = 129
#SpvOpISub = 130
#SpvOpFSub = 131
#SpvOpFOrdLessThan = 184
#SpvOpFOrdGreaterThan = 186
#SpvOpSMod = 139
#SpvOpLogicalEqual = 164
#SpvOpLogicalNotEqual = 165
#SpvOpLogicalNot = 168
#SpvOpPhi = 245
#SpvOpLogicalOr = 166
#SpvOpSelect = 169
#SpvOpIMul = 132
#SpvOpFMul = 133
#SpvOpFDiv = 136
#SpvOpVectorTimesScalar = 142
#SpvOpMatrixTimesVector = 145
#SpvOpMatrixTimesMatrix = 146
#SpvOpDot = 148
#SpvOpLoopMerge = 246
#SpvOpAll = 155
#SpvOpIEqual = 170
#SpvOpINotEqual = 171
#SpvOpAtomicIAdd = 234
#SpvOpSelectionMerge = 247
#SpvOpLabel = 248
#SpvOpBranch = 249
#SpvOpBranchConditional = 250
#SpvOpKill = 252
#SpvOpReturn = 253
#SpvOpReturnValue = 254
#SpvOpUnreachable = 255
#SpvOpNoLine = 317

; Execution models (specification 3.3).
#SpvExecutionModelVertex = 0
#SpvExecutionModelTessellationControl = 1
#SpvExecutionModelTessellationEvaluation = 2
#SpvExecutionModelGeometry = 3
#SpvExecutionModelFragment = 4
#SpvExecutionModelGLCompute = 5
#SpvExecutionModelKernel = 6

; Addressing and memory models (3.4, 3.5).
#SpvAddressingModelLogical = 0
#SpvMemoryModelGLSL450 = 1

; Execution modes (3.6).
#SpvExecutionModeOriginUpperLeft = 7
#SpvExecutionModeOriginLowerLeft = 8
#SpvExecutionModeDepthReplacing = 12
#SpvExecutionModeLocalSize = 17

; Storage classes (3.7).
#SpvStorageClassUniformConstant = 0
#SpvStorageClassInput = 1
#SpvStorageClassUniform = 2
#SpvStorageClassOutput = 3
#SpvStorageClassWorkgroup = 4
#SpvStorageClassPrivate = 6
#SpvStorageClassFunction = 7
#SpvStorageClassPushConstant = 9
#SpvStorageClassStorageBuffer = 12

; Decorations (3.20).
#SpvDecorationRelaxedPrecision = 0
#SpvDecorationBlock = 2
#SpvDecorationBufferBlock = 3
#SpvDecorationColMajor = 5
#SpvDecorationArrayStride = 6
#SpvDecorationMatrixStride = 7
#SpvDecorationBuiltIn = 11
#SpvDecorationNoPerspective = 13
#SpvDecorationFlat = 14
#SpvDecorationLocation = 30
#SpvDecorationComponent = 31
#SpvDecorationBinding = 33
#SpvDecorationDescriptorSet = 34
#SpvDecorationOffset = 35
#SpvDecorationCoherent = 23
#SpvDecorationNonWritable = 24
#SpvDecorationNonReadable = 25

; Built-ins (3.21).
#SpvBuiltInPosition = 0
#SpvBuiltInGlobalInvocationId = 28
#SpvBuiltInNumWorkgroups = 24
#SpvBuiltInWorkgroupSize = 25
#SpvBuiltInPointSize = 1
#SpvBuiltInClipDistance = 3
#SpvBuiltInCullDistance = 4
#SpvBuiltInFragCoord = 15
#SpvBuiltInSampleMask = 20
#SpvBuiltInPointCoord = 16
#SpvBuiltInFrontFacing = 17
#SpvBuiltInFragDepth = 22
#SpvBuiltInVertexIndex = 42
#SpvBuiltInInstanceIndex = 43

; Image operands used by the one bounded combined-sampler shape.
#SpvDim2D = 1
#SpvDimBuffer = 5
#SpvImageOperandsBias = 1
#SpvImageFormatUnknown = 0

; Capabilities (3.31).
#SpvCapabilityMatrix = 0
#SpvCapabilitySampledBuffer = 46
#SpvCapabilityShader = 1
#SpvCapabilityGeometry = 2
#SpvCapabilityTessellation = 3
#SpvCapabilityFloat16 = 9
#SpvCapabilityFloat64 = 10
#SpvCapabilityInt64 = 11
#SpvCapabilityInt16 = 22
#SpvCapabilityInt8 = 39

; ----------------------------------------------------------------------
;  The type classes this walker distinguishes.
; ----------------------------------------------------------------------
#ANVIL_SPV_T_NONE = 0
#ANVIL_SPV_T_VOID = 1
#ANVIL_SPV_T_FLOAT = 2
#ANVIL_SPV_T_INT = 3
#ANVIL_SPV_T_VECTOR = 4
#ANVIL_SPV_T_STRUCT = 5
#ANVIL_SPV_T_POINTER = 6
#ANVIL_SPV_T_FUNCTION = 7
#ANVIL_SPV_T_IMAGE = 8
#ANVIL_SPV_T_SAMPLED_IMAGE = 9
#ANVIL_SPV_T_BOOL = 10
#ANVIL_SPV_T_ARRAY = 11

; What an id is.
#ANVIL_SPV_K_NONE = 0
#ANVIL_SPV_K_TYPE = 1
#ANVIL_SPV_K_CONST = 2
#ANVIL_SPV_K_VARIABLE = 3
#ANVIL_SPV_K_VALUE = 4
#ANVIL_SPV_K_FUNCTION = 5
#ANVIL_SPV_K_EXTSET = 6
#ANVIL_SPV_K_LABEL = 7
#ANVIL_SPV_K_ARM_LOCAL = 8

; Where an SSA value came from. This is the whole of the data flow this
; front end models, and it is a provenance tag rather than an expression
; tree because every accepted shader is a permutation of loads.
#ANVIL_SPV_V_NONE = 0
#ANVIL_SPV_V_INPUT = 1        ; a whole load of an Input variable
#ANVIL_SPV_V_PUSH = 2         ; a load of one member of the push block
#ANVIL_SPV_V_CONST = 3        ; a constant, scalar or composite
#ANVIL_SPV_V_COMPOSITE = 4    ; OpCompositeConstruct
#ANVIL_SPV_V_EXTRACT = 5      ; OpCompositeExtract of one component
#ANVIL_SPV_V_CHAIN = 6        ; OpAccessChain into a block variable
#ANVIL_SPV_V_UNIFORM = 7      ; a load of one member of the uniform block
#ANVIL_SPV_V_SAMPLED = 8      ; a load of one combined sampled-image variable
#ANVIL_SPV_V_IMAGE_SAMPLE = 9 ; OpImageSampleImplicitLod(sampled, input vec2)
#ANVIL_SPV_V_FADD = 10
#ANVIL_SPV_V_FMUL = 11
#ANVIL_SPV_V_FSUB = 12
#ANVIL_SPV_V_DOT = 13
#ANVIL_SPV_V_SCALE = 14
#ANVIL_SPV_V_SIN = 15
#ANVIL_SPV_V_DISTANCE = 16
#ANVIL_SPV_V_SMOOTHSTEP = 17
#ANVIL_SPV_V_LOGICAL = 18
#ANVIL_SPV_V_S_TO_F = 19
#ANVIL_SPV_V_FLOAT_TO_INT = 20

; A normalized record is produced by the validating declaration engine, not
; by a downstream re-parser. IDs and literals are kept in their semantic
; order. The nine inline IDs are a convenience projection for the bounded
; instructions represented below; they are not an authoritative copy of an
; OpEntryPoint interface. idCount retains that instruction's total and the
; retained source words remain the exact interface source for the typed-IR
; adapter. Eight inline literals cover every represented type/declaration.
; The original instruction offset/count and every source word remain available.
Structure AvkSpvRecord Align #PB_Structure_AlignC
  streamIndex.i
  wordOffset.i
  sourceOpcode.i
  sourceWordCount.i
  section.i
  sourceId.i
  resultType.i
  idCount.i
  id0.i
  id1.i
  id2.i
  id3.i
  id4.i
  id5.i
  id6.i
  id7.i
  id8.i
  literalCount.i
  literal0.i
  literal1.i
  literal2.i
  literal3.i
  literal4.i
  literal5.i
  literal6.i
  literal7.i
EndStructure

; The colour sources a fragment plan can name.
#ANVIL_SPV_COLOUR_VARYING = 0
#ANVIL_SPV_COLOUR_PUSH = 1
#ANVIL_SPV_COLOUR_CONST = 2
#ANVIL_SPV_COLOUR_UNIFORM = 3
#ANVIL_SPV_COLOUR_SAMPLED = 4

; ----------------------------------------------------------------------
;  WALK STATE. One module is parsed at a time and the result is copied
;  into the caller's plan slot, so these tables are scratch and nothing
;  outside this file may read them.
; ----------------------------------------------------------------------
Global Dim spvKind.i[#ANVIL_SPV_MAX_ID + 1]
Global Dim spvTypeSigned.i[#ANVIL_SPV_MAX_ID + 1]
Global Dim spvTypeClass.i[#ANVIL_SPV_MAX_ID + 1]
Global Dim spvTypeComp.i[#ANVIL_SPV_MAX_ID + 1]     ; vector component type / pointer pointee
Global Dim spvTypeCount.i[#ANVIL_SPV_MAX_ID + 1]    ; vector length / struct members / float width
Global Dim spvTypeStorage.i[#ANVIL_SPV_MAX_ID + 1]
Global Dim spvValueType.i[#ANVIL_SPV_MAX_ID + 1]
Global Dim spvValueSrc.i[#ANVIL_SPV_MAX_ID + 1]
Global Dim spvValueA.i[#ANVIL_SPV_MAX_ID + 1]
Global Dim spvValueB.i[#ANVIL_SPV_MAX_ID + 1]
Global Dim spvConstWord.i[#ANVIL_SPV_MAX_ID + 1]
Global Dim spvComposite.i[(#ANVIL_SPV_MAX_ID + 1) * 4]
Global Dim spvDecLocation.i[#ANVIL_SPV_MAX_ID + 1]
Global Dim spvDecBuiltIn.i[#ANVIL_SPV_MAX_ID + 1]
Global Dim spvDecBlock.a[#ANVIL_SPV_MAX_ID + 1]
Global Dim spvDecSet.i[#ANVIL_SPV_MAX_ID + 1]
Global Dim spvDecBinding.i[#ANVIL_SPV_MAX_ID + 1]
Global Dim spvMemberBuiltIn.i[(#ANVIL_SPV_MAX_ID + 1) * #ANVIL_SPV_MAX_MEMBERS]
Global Dim spvStructMember.i[(#ANVIL_SPV_MAX_ID + 1) * #ANVIL_SPV_MAX_MEMBERS]

Global spvBound.i = 0
Global spvVersion.i = 0
Global spvGenerator.i = 0
Global spvStage.i = -1
Global spvEntry.i = 0
Global spvInstructions.i = 0
Global spvLastOpcode.i = 0
Global spvPushVar.i = 0
Global spvUniformVar.i = 0      ; the Uniform-storage block variable, or 0
Global spvUniformSet.i = -1
Global spvUniformBinding.i = -1
Global spvMaskVar.i = 0         ; the gl_SampleMask a fragment shader writes
Global spvFragmentEmpty.i = 0   ; a fragment entry point that only returns
Global spvSampleVar.i = 0       ; the UniformConstant combined sampler
Global spvSampleSet.i = -1
Global spvSampleBinding.i = -1
Global spvPosVar.i = 0          ; the Output variable that carries Position
Global spvPosMember.i = -1      ; -1 when Position is the variable itself
Global spvPosValue.i = 0        ; the value stored into it
Global spvOriginUpperLeft.i = 0

; The plan the walk produces, before it is copied into a slot.
Global spvPlanAttrCount.i = 0
Global spvPlanVaryCount.i = 0
Global spvPlanPosAttr.i = -1
Global spvPlanColourSrc.i = -1
Global spvPlanColourIdx.i = -1
Global spvPlanSampleCoord.i = -1
Global Dim spvPlanAttrLoc.i[#ANVIL_SPV_MAX_ATTRS]
Global Dim spvPlanAttrComp.i[#ANVIL_SPV_MAX_ATTRS]
Global Dim spvPlanAttrVar.i[#ANVIL_SPV_MAX_ATTRS]
Global Dim spvPlanVaryLoc.i[#ANVIL_SPV_MAX_VARYINGS]
Global Dim spvPlanVaryComp.i[#ANVIL_SPV_MAX_VARYINGS]
Global Dim spvPlanVarySrc.i[#ANVIL_SPV_MAX_VARYINGS]
Global Dim spvPlanConst.i[4]

; Last successfully accepted module. These arrays are private and are exposed
; only through bounded copy-out readers, so caller code may be freed or
; overwritten immediately after a successful walk.
Global Dim spvRecords.AvkSpvRecord[#ANVIL_SPV_MAX_RECORDS]
Global Dim spvRecordWords.i[#ANVIL_SPV_MAX_WORDS]
Global spvRecordCount.i = 0
Global spvRecordWordCount.i = 0
Global spvRecordsValid.i = 0

Procedure.i AnvilVkSpirvLastOpcode()
  ProcedureReturn spvLastOpcode
EndProcedure

Procedure.i avkSpvRefuse(op.i, text.i)
  spvLastOpcode = op
  ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, text)
EndProcedure

Procedure.i avkSpvMalformed(text.i)
  ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, text)
EndProcedure

Procedure.i avkSpvWord(*words, index.i)
  ProcedureReturn PeekL(*words + (index * 4)) & $FFFFFFFF
EndProcedure

Procedure avkSpvResetTables()
  Define i.i
  Define k.i
  i = 0
  While i <= #ANVIL_SPV_MAX_ID
    spvKind[i] = #ANVIL_SPV_K_NONE
    spvTypeSigned[i] = 0
    spvTypeClass[i] = #ANVIL_SPV_T_NONE
    spvTypeComp[i] = 0
    spvTypeCount[i] = 0
    spvTypeStorage[i] = -1
    spvValueType[i] = 0
    spvValueSrc[i] = #ANVIL_SPV_V_NONE
    spvValueA[i] = 0
    spvValueB[i] = 0
    spvConstWord[i] = 0
    spvDecLocation[i] = -1
    spvDecBuiltIn[i] = -1
    spvDecBlock[i] = 0
    spvDecSet[i] = -1
    spvDecBinding[i] = -1
    k = 0
    While k < 4
      spvComposite[(i * 4) + k] = 0
      k = k + 1
    Wend
    k = 0
    While k < #ANVIL_SPV_MAX_MEMBERS
      spvMemberBuiltIn[(i * #ANVIL_SPV_MAX_MEMBERS) + k] = -1
      spvStructMember[(i * #ANVIL_SPV_MAX_MEMBERS) + k] = 0
      k = k + 1
    Wend
    i = i + 1
  Wend
  spvBound = 0
  spvVersion = 0
  spvGenerator = 0
  spvStage = -1
  spvEntry = 0
  spvInstructions = 0
  spvPushVar = 0
  spvUniformVar = 0
  spvUniformSet = -1
  spvUniformBinding = -1
  spvFragmentEmpty = 0
  spvMaskVar = 0
  spvSampleVar = 0
  spvSampleSet = -1
  spvSampleBinding = -1
  spvPosVar = 0
  spvPosMember = -1
  spvPosValue = 0
  spvOriginUpperLeft = 0
  spvPlanAttrCount = 0
  spvPlanVaryCount = 0
  spvPlanPosAttr = -1
  spvPlanColourSrc = -1
  spvPlanColourIdx = -1
  spvPlanSampleCoord = -1
  k = 0
  While k < #ANVIL_SPV_MAX_ATTRS
    spvPlanAttrLoc[k] = -1
    spvPlanAttrComp[k] = 0
    spvPlanAttrVar[k] = 0
    k = k + 1
  Wend
  k = 0
  While k < #ANVIL_SPV_MAX_VARYINGS
    spvPlanVaryLoc[k] = -1
    spvPlanVaryComp[k] = 0
    spvPlanVarySrc[k] = -1
    k = k + 1
  Wend
  k = 0
  While k < 4
    spvPlanConst[k] = 0
    k = k + 1
  Wend
EndProcedure

; A result id must be inside the module's own bound AND inside this
; front end's tables. The two limits are different questions and both
; are refused separately, because "your module declares more ids than
; Anvil can hold" and "your module used an id it never declared" send a
; reader to different places.
Procedure.i avkSpvIdOk(id.i)
  If id < 1 Or id >= spvBound : ProcedureReturn 0 : EndIf
  If id > #ANVIL_SPV_MAX_ID : ProcedureReturn 0 : EndIf
  ProcedureReturn 1
EndProcedure

; How many components a type has: 1 for a scalar, n for a vector.
Procedure.i avkSpvComponents(typeId.i)
  If avkSpvIdOk(typeId) = 0 : ProcedureReturn 0 : EndIf
  If spvTypeClass[typeId] = #ANVIL_SPV_T_FLOAT : ProcedureReturn 1 : EndIf
  If spvTypeClass[typeId] = #ANVIL_SPV_T_INT : ProcedureReturn 1 : EndIf
  If spvTypeClass[typeId] = #ANVIL_SPV_T_BOOL : ProcedureReturn 1 : EndIf
  If spvTypeClass[typeId] = #ANVIL_SPV_T_VECTOR : ProcedureReturn spvTypeCount[typeId] : EndIf
  ProcedureReturn 0
EndProcedure

Procedure.i avkSpvNumericLanes(typeId.i,scalarClass.i)
  Define t.i
  If avkSpvIdOk(typeId) = 0 : ProcedureReturn 0 : EndIf
  t = typeId
  If spvTypeClass[t] = #ANVIL_SPV_T_VECTOR
    t = spvTypeComp[t]
    If avkSpvIdOk(t) = 0 : ProcedureReturn 0 : EndIf
  EndIf
  If spvTypeClass[t] <> scalarClass : ProcedureReturn 0 : EndIf
  If spvTypeCount[t] <> 32 : ProcedureReturn 0 : EndIf
  ProcedureReturn avkSpvComponents(typeId)
EndProcedure

Procedure.i avkSpvIsFloatish(typeId.i)
  ProcedureReturn Bool(avkSpvNumericLanes(typeId,#ANVIL_SPV_T_FLOAT)>0)
EndProcedure

; ----------------------------------------------------------------------
;  THE REFUSALS THAT HAVE NAMES.
;
;  Every one of these is a real thing a shader author writes and expects
;  to work, so each says what is missing rather than "unsupported". The
;  ones without a sentence of their own fall through to the last case,
;  which names the numeric opcode through AnvilVkSpirvLastOpcode().
; ----------------------------------------------------------------------
Procedure.i avkSpvRefuseOpcode(op.i)
  If op = #SpvOpExtInst
    ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused the opcode OpExtInst (Anvil code -20005, unsupported instruction); no extended instruction set is executed, so GLSL.std.450 calls such as mix, clamp, pow and normalize cannot be lowered. Write the shader without extended instructions, or wait for the arithmetic lowering this slice does not have.")
  EndIf
  If op = #SpvOpTypeMatrix Or op = #SpvOpMatrixTimesVector Or op = #SpvOpMatrixTimesMatrix
    ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused a matrix opcode - OpTypeMatrix, OpMatrixTimesVector or OpMatrixTimesMatrix (Anvil code -20005, unsupported instruction); there is no matrix type and no transform in this slice, so a model-view-projection multiply cannot be lowered. Pass positions already in clip space until a vertex arithmetic lowering exists.")
  EndIf
  If op = #SpvOpTypeSampler Or op = #SpvOpSampledImage
    ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused a separate sampler opcode - OpTypeSampler or OpSampledImage (Anvil code -20005, unsupported instruction); this tranche accepts one combined sampled-image variable and OpImageSampleImplicitLod. Separate image and sampler descriptors need two bindings and are not implemented.")
  EndIf
  If op = #SpvOpFAdd Or op = #SpvOpFSub Or op = #SpvOpFMul Or op = #SpvOpFDiv Or op = #SpvOpFNegate Or op = #SpvOpVectorTimesScalar Or op = #SpvOpDot
    ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused a floating-point arithmetic opcode - OpFAdd, OpFSub, OpFMul, OpFDiv, OpFNegate, OpVectorTimesScalar or OpDot (Anvil code -20005, unsupported instruction); this slice lowers a shader that only moves values, so a shader that computes one cannot be emitted. The QPU arithmetic lowering is the next piece of work and it is not written yet.")
  EndIf
  If op = #SpvOpIAdd Or op = #SpvOpISub Or op = #SpvOpIMul Or op = #SpvOpConvertFToU Or op = #SpvOpConvertFToS Or op = #SpvOpConvertSToF Or op = #SpvOpConvertUToF
    ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused an integer arithmetic or conversion opcode - OpIAdd, OpISub, OpIMul, OpConvertFToU, OpConvertFToS, OpConvertSToF or OpConvertUToF (Anvil code -20005, unsupported instruction); the only integers this slice understands are the literal indices of an access chain and a composite extract.")
  EndIf
  If op = #SpvOpBranch Or op = #SpvOpBranchConditional Or op = #SpvOpSelectionMerge Or op = #SpvOpLoopMerge Or op = #SpvOpKill Or op = #SpvOpUnreachable
    ProcedureReturn avkSpvRefuse(op, "The graphics front end supports OpBranchConditional when both arms store to the same output and use OpBranch to reach a shared return block (Anvil code -20005, unsupported control flow).")
  EndIf
  If op = #SpvOpFunctionCall Or op = #SpvOpFunctionParameter
    ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused OpFunctionCall or OpFunctionParameter (Anvil code -20005, unsupported instruction); an accepted module holds exactly one function, the entry point, and it takes no parameters. Inline every helper before compiling to SPIR-V.")
  EndIf
  If op = #SpvOpVectorShuffle
    ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused the opcode OpVectorShuffle (Anvil code -20005, unsupported instruction); components may be taken apart with OpCompositeExtract and put back together with OpCompositeConstruct, but a shuffle is not lowered. A swizzle in the source language usually becomes one of these two instead.")
  EndIf
  If op = #SpvOpTypeArray Or op = #SpvOpTypeRuntimeArray
    ProcedureReturn avkSpvRefuse(op, "The graphics front end supports fixed float array declarations for vertex output blocks. This array type is unsupported.")
  EndIf
  If op = #SpvOpTypeBool Or op = #SpvOpConstantTrue Or op = #SpvOpConstantFalse
    ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused a boolean opcode - OpTypeBool, OpConstantTrue or OpConstantFalse (Anvil code -20005, unsupported instruction); the legacy plan path has no Boolean representation; use the typed IR path.")
  EndIf
  If op = #SpvOpUndef Or op = #SpvOpConstantNull
    ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused OpUndef or OpConstantNull (Anvil code -20005, unsupported instruction); a value with no defined bits cannot be lowered into a shader whose whole contract is that the bytes it writes are the bytes the caller asked for.")
  EndIf
  If op = #SpvOpExtension
    ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused the opcode OpExtension (Anvil code -20005, unsupported instruction); no SPIR-V extension is implemented, so a module that declares one is asking for behaviour that is not here. Compile the shader against core SPIR-V for Vulkan 1.0.")
  EndIf
  ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused an opcode it does not implement (Anvil code -20005, unsupported instruction); AnvilVkSpirvLastOpcode() returns its numeric value, which the SPIR-V specification's instruction table names. The accepted subset is a pass-through vertex shader and a flat or interpolated fragment shader, and nothing else is lowered.")
EndProcedure

; A uniform texel buffer is an image type of dimension Buffer, bare or
; inside the sampled-image type a GLSL samplerBuffer compiles to.
Procedure.i avkSpvBufferImage(typeId.i)
  If spvTypeClass[typeId] = #ANVIL_SPV_T_SAMPLED_IMAGE : typeId = spvTypeComp[typeId] : EndIf
  ProcedureReturn Bool(spvTypeClass[typeId] = #ANVIL_SPV_T_IMAGE And spvTypeCount[typeId] = #SpvDimBuffer)
EndProcedure

; ----------------------------------------------------------------------
;  THE HEADER.
; ----------------------------------------------------------------------
Procedure.i avkSpvHeader(*words, wordCount.i)
  Define magic.i
  If wordCount < #ANVIL_SPV_HEADER_WORDS
    ProcedureReturn avkSpvMalformed("vkCreateShaderModule was given fewer than the five header words a SPIR-V module begins with (Anvil code -20001, truncated module); VkShaderModuleCreateInfo.codeSize must be at least twenty bytes and a multiple of four.")
  EndIf
  magic = avkSpvWord(*words, 0)
  If magic = #ANVIL_SPV_MAGIC_SWAPPED
    ProcedureReturn avkSpvMalformed("vkCreateShaderModule was given a SPIR-V module whose words are byte swapped (Anvil code -20001, wrong endianness); the magic number read back as $03022307 instead of $07230203. Anvil reads little-endian words only, so byte-swap the module on the host that produced it.")
  EndIf
  If magic <> #ANVIL_SPV_MAGIC
    ProcedureReturn avkSpvMalformed("vkCreateShaderModule was given code whose first word is not the SPIR-V magic number $07230203 (Anvil code -20001, not a SPIR-V module); check that pCode points at the compiled module and not at the GLSL source, an ELF object or a padded header.")
  EndIf
  spvVersion = avkSpvWord(*words, 1)
  If spvVersion > #ANVIL_SPV_VERSION_MAX
    ProcedureReturn avkSpvMalformed("vkCreateShaderModule was given a SPIR-V module newer than version 1.6 (Anvil code -20001, unsupported SPIR-V version); Vulkan 1.0 shaders are SPIR-V 1.0, and this front end reads up to 1.6. Recompile with an older target version.")
  EndIf
  spvGenerator = avkSpvWord(*words, 2)
  spvBound = avkSpvWord(*words, 3)
  If spvBound < 1
    ProcedureReturn avkSpvMalformed("vkCreateShaderModule was given a SPIR-V module whose id bound is zero (Anvil code -20001, malformed header); the fourth header word must be one more than the largest result id the module uses.")
  EndIf
  If spvBound > (#ANVIL_SPV_MAX_ID + 1)
    ProcedureReturn avkSpvMalformed("vkCreateShaderModule was given a SPIR-V module with more result ids than Anvil's front end can hold (Anvil code -20001, module too large); the id bound must be at most 257. This is a limit of the implementation and not of SPIR-V, so a smaller shader is the answer today.")
  EndIf
  If avkSpvWord(*words, 4) <> 0
    ProcedureReturn avkSpvMalformed("vkCreateShaderModule was given a SPIR-V module that declares an instruction schema (Anvil code -20001, unsupported schema); the fifth header word must be zero, which is the only schema the SPIR-V specification defines.")
  EndIf
  ProcedureReturn #ANVIL_VK_OK
EndProcedure

; ----------------------------------------------------------------------
;  ONE INSTRUCTION. Returns #ANVIL_VK_OK, or a refusal code.
;
;  `at` is the word index of the instruction's first word and `count` its
;  word count, both already validated by the caller.
; ----------------------------------------------------------------------
Procedure.i avkSpvBoolLanes(typeId.i)
  Protected lanes.i=1
  If avkSpvIdOk(typeId)=0 : ProcedureReturn 0 : EndIf
  If spvTypeClass[typeId]=#ANVIL_SPV_T_VECTOR
    lanes=spvTypeCount[typeId] : typeId=spvTypeComp[typeId]
    If lanes<2 Or lanes>4 Or avkSpvIdOk(typeId)=0 : ProcedureReturn 0 : EndIf
  EndIf
  If spvKind[typeId]<>#ANVIL_SPV_K_TYPE Or spvTypeClass[typeId]<>#ANVIL_SPV_T_BOOL : ProcedureReturn 0 : EndIf
  ProcedureReturn lanes
EndProcedure

Procedure.i avkSpvLogicalOp(op.i)
  ProcedureReturn Bool(op=#SpvOpSMod Or op=#SpvOpLogicalEqual Or op=#SpvOpLogicalNotEqual Or op=#SpvOpLogicalNot Or op=#SpvOpIEqual Or op=#SpvOpINotEqual Or op=#SpvOpFOrdLessThan Or op=#SpvOpFOrdGreaterThan Or op=#SpvOpLogicalOr Or op=#SpvOpSelect)
EndProcedure

; Validate before retaining: no out-of-instruction reads, no undeclared types,
; and no use of a future value. Boolean storage representation belongs below IR.
Procedure.i avkSpvLogicalDecl(*words,at.i,count.i,op.i)
  Protected id.i,t.i,a.i,b.i,c.i,k.i,arity.i=2,lanes.i,conditionLanes.i,component.i
  If op=#SpvOpTypeBool
    If count<>2 : ProcedureReturn avkSpvMalformed("OpTypeBool requires exactly two words (Anvil code -20001); no width operand is permitted.") : EndIf
    id=avkSpvWord(*words,at+1)
    If avkSpvIdOk(id)=0 : ProcedureReturn avkSpvMalformed("OpTypeBool result id is out of bounds (Anvil code -20001).") : EndIf
    If spvKind[id]<>#ANVIL_SPV_K_NONE : ProcedureReturn avkSpvMalformed("OpTypeBool redefines an id (Anvil code -20001).") : EndIf
    spvKind[id]=#ANVIL_SPV_K_TYPE : spvTypeClass[id]=#ANVIL_SPV_T_BOOL
    ProcedureReturn #ANVIL_VK_OK
  EndIf
  If op=#SpvOpConstantTrue Or op=#SpvOpConstantFalse
    If count<>3 : ProcedureReturn avkSpvMalformed("A Boolean constant requires exactly three words (Anvil code -20001); it has no literal payload.") : EndIf
    t=avkSpvWord(*words,at+1) : id=avkSpvWord(*words,at+2)
    If avkSpvIdOk(t)=0 Or avkSpvIdOk(id)=0 : ProcedureReturn avkSpvMalformed("A Boolean constant names an out-of-bounds id (Anvil code -20001).") : EndIf
    If spvKind[id]<>#ANVIL_SPV_K_NONE : ProcedureReturn avkSpvMalformed("A Boolean constant redefines an id (Anvil code -20001).") : EndIf
    If avkSpvBoolLanes(t)<>1 : ProcedureReturn avkSpvRefuse(op,"A Boolean constant requires a declared scalar Boolean type (Anvil code -20005).") : EndIf
    spvKind[id]=#ANVIL_SPV_K_CONST : spvValueType[id]=t : spvValueSrc[id]=#ANVIL_SPV_V_CONST
    spvConstWord[id]=Bool(op=#SpvOpConstantTrue)
    ProcedureReturn #ANVIL_VK_OK
  EndIf
  If op=#SpvOpLogicalNot : arity=1 : EndIf
  If op=#SpvOpSelect : arity=3 : EndIf
  If count<>3+arity : ProcedureReturn avkSpvMalformed("A logical instruction has the wrong operand count (Anvil code -20001); binary operations take two values and selection takes three.") : EndIf
  t=avkSpvWord(*words,at+1) : id=avkSpvWord(*words,at+2)
  If avkSpvIdOk(t)=0 Or avkSpvIdOk(id)=0 : ProcedureReturn avkSpvMalformed("A logical result or type id is out of bounds (Anvil code -20001).") : EndIf
  If spvKind[t]<>#ANVIL_SPV_K_TYPE Or spvKind[id]<>#ANVIL_SPV_K_NONE : ProcedureReturn avkSpvMalformed("A logical instruction redefines an id or names an undeclared type (Anvil code -20001).") : EndIf
  For k=0 To arity-1
    a=avkSpvWord(*words,at+3+k)
    If avkSpvIdOk(a)=0 : ProcedureReturn avkSpvMalformed("A logical operand id is out of bounds (Anvil code -20001).") : EndIf
    If spvKind[a]<>#ANVIL_SPV_K_CONST And spvKind[a]<>#ANVIL_SPV_K_VALUE
      ProcedureReturn avkSpvMalformed("A logical operand is not a value defined before its use (Anvil code -20001).")
    EndIf
  Next
  a=avkSpvWord(*words,at+3)
  If arity>1 : b=avkSpvWord(*words,at+4) : EndIf
  If op=#SpvOpSelect
    c=avkSpvWord(*words,at+5) : lanes=avkSpvComponents(t)
    conditionLanes=avkSpvBoolLanes(spvValueType[a])
    component=t
    If spvTypeClass[t]=#ANVIL_SPV_T_VECTOR : component=spvTypeComp[t] : EndIf
    If avkSpvIdOk(component)=0 : ProcedureReturn avkSpvRefuseOpcode(op) : EndIf
    If spvTypeClass[component]<>#ANVIL_SPV_T_FLOAT And spvTypeClass[component]<>#ANVIL_SPV_T_INT And spvTypeClass[component]<>#ANVIL_SPV_T_BOOL
      ProcedureReturn avkSpvRefuse(op,"Selection currently represents scalar and vector numeric or Boolean values (Anvil code -20005); pointers and aggregates need additional IR support.")
    EndIf
    If lanes<1 Or lanes>4 Or conditionLanes<1 Or spvValueType[b]<>t Or spvValueType[c]<>t : ProcedureReturn avkSpvRefuseOpcode(op) : EndIf
    If conditionLanes<>lanes
      If conditionLanes<>1 Or spvVersion<$00010400 : ProcedureReturn avkSpvRefuse(op,"Selection condition width does not match its result (Anvil code -20005); scalar selection of a whole vector requires SPIR-V 1.4.") : EndIf
    EndIf
  ElseIf op=#SpvOpIEqual Or op=#SpvOpINotEqual
    lanes=avkSpvBoolLanes(t)
    If lanes=0 Or avkSpvNumericLanes(spvValueType[a],#ANVIL_SPV_T_INT)<>lanes Or avkSpvNumericLanes(spvValueType[b],#ANVIL_SPV_T_INT)<>lanes
      ProcedureReturn avkSpvRefuse(op,"Integer equality requires 32-bit integer operands and a Boolean result with matching component counts (Anvil code -20005).")
    EndIf
  ElseIf op=#SpvOpSMod
    If spvTypeClass[t]<>#ANVIL_SPV_T_INT Or spvTypeSigned[t]<>1 Or spvValueType[a]<>t Or spvValueType[b]<>t Or spvKind[b]<>#ANVIL_SPV_K_CONST Or spvConstWord[b]<>2
      ProcedureReturn avkSpvRefuse(op,"Signed modulo currently supports a scalar int32 dividend and constant divisor two.")
    EndIf
  ElseIf op=#SpvOpLogicalNot
    If avkSpvBoolLanes(t)<1 Or spvValueType[a]<>t : ProcedureReturn avkSpvRefuseOpcode(op) : EndIf
  ElseIf op=#SpvOpLogicalOr Or op=#SpvOpLogicalEqual Or op=#SpvOpLogicalNotEqual
    If avkSpvBoolLanes(t)<1 Or spvValueType[a]<>t Or spvValueType[b]<>t : ProcedureReturn avkSpvRefuse(op,"Logical OR requires matching Boolean operand and result types (Anvil code -20005).") : EndIf
  Else
    lanes=avkSpvBoolLanes(t)
    If lanes<1 Or avkSpvIsFloatish(spvValueType[a])=0 Or spvValueType[a]<>spvValueType[b] Or avkSpvComponents(spvValueType[a])<>lanes
      ProcedureReturn avkSpvRefuse(op,"Ordered comparison requires matching binary32 operands and a Boolean result of the same shape (Anvil code -20005).")
    EndIf
  EndIf
  spvKind[id]=#ANVIL_SPV_K_VALUE : spvValueType[id]=t
  spvValueSrc[id]=#ANVIL_SPV_V_LOGICAL : spvValueA[id]=a : spvValueB[id]=b
  ProcedureReturn #ANVIL_VK_OK
EndProcedure

Procedure.i avkSpvDecl(*words, at.i, count.i, op.i, irMode.i)
  Define id.i
  Define a.i
  Define b.i
  Define k.i
  Define n.i
  Define base.i

  If op=#SpvOpTypeBool Or op=#SpvOpConstantTrue Or op=#SpvOpConstantFalse Or avkSpvLogicalOp(op)
    If irMode=0 : ProcedureReturn avkSpvRefuseOpcode(op) : EndIf
    ProcedureReturn avkSpvLogicalDecl(*words,at,count,op)
  EndIf
  Select op
    ; --- modes, and the debug instructions that carry no meaning here ---
    Case #SpvOpNop
      ProcedureReturn #ANVIL_VK_OK
    Case #SpvOpSource
      ProcedureReturn #ANVIL_VK_OK
    Case #SpvOpSourceContinued
      ProcedureReturn #ANVIL_VK_OK
    Case #SpvOpSourceExtension
      ProcedureReturn #ANVIL_VK_OK
    Case #SpvOpName
      ProcedureReturn #ANVIL_VK_OK
    Case #SpvOpMemberName
      ProcedureReturn #ANVIL_VK_OK
    Case #SpvOpString
      ProcedureReturn #ANVIL_VK_OK
    Case #SpvOpLine
      ProcedureReturn #ANVIL_VK_OK
    Case #SpvOpNoLine
      ProcedureReturn #ANVIL_VK_OK
    Case #SpvOpDecorationGroup
      ProcedureReturn #ANVIL_VK_OK

    Case #SpvOpCapability
      a = avkSpvWord(*words, at + 1)
      If a = #SpvCapabilityShader : ProcedureReturn #ANVIL_VK_OK : EndIf
      If a = #SpvCapabilityMatrix : ProcedureReturn #ANVIL_VK_OK : EndIf
      If a = #SpvCapabilitySampledBuffer And irMode <> 0 : ProcedureReturn #ANVIL_VK_OK : EndIf
      If a = #SpvCapabilityGeometry Or a = #SpvCapabilityTessellation
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused the capability Geometry or Tessellation declared by OpCapability (Anvil code -20005, unsupported capability); the only pipeline stages this implementation runs are vertex and fragment, so a module that declares another stage's capability cannot be executed.")
      EndIf
      If a = #SpvCapabilityFloat64 Or a = #SpvCapabilityInt64 Or a = #SpvCapabilityFloat16 Or a = #SpvCapabilityInt16 Or a = #SpvCapabilityInt8
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused a width capability declared by OpCapability - Float64, Int64, Float16, Int16 or Int8 (Anvil code -20005, unsupported capability); the only scalar widths this slice lowers are 32-bit float and 32-bit integer, because those are the widths the QPU emitter writes.")
      EndIf
      ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused a capability it does not implement, declared by OpCapability (Anvil code -20005, unsupported capability); only Shader and Matrix are accepted. A module must not declare a capability whose instructions this implementation would then have to execute.")

    Case #SpvOpExtInstImport
      id = avkSpvWord(*words, at + 1)
      If avkSpvIdOk(id) = 0
        ProcedureReturn avkSpvMalformed("a SPIR-V OpExtInstImport declared a result id outside the module's own bound (Anvil code -20001, malformed module); every result id must be at least one and less than the bound in the header.")
      EndIf
      spvValueA[id] = 0
      ; Exact terminated GLSL.std.450 spelling, including zero padding.
      If count = 6
        If avkSpvWord(*words,at+2)=$4C534C47 And avkSpvWord(*words,at+3)=$6474732E And avkSpvWord(*words,at+4)=$3035342E And avkSpvWord(*words,at+5)=0
          spvValueA[id] = 450
        EndIf
      EndIf
      spvKind[id] = #ANVIL_SPV_K_EXTSET
      ProcedureReturn #ANVIL_VK_OK

    Case #SpvOpMemoryModel
      If avkSpvWord(*words, at + 1) <> #SpvAddressingModelLogical
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused the addressing model named by OpMemoryModel (Anvil code -20005, unsupported addressing model); Vulkan shaders use Logical addressing, and a physical address space would mean pointers into memory this implementation does not map for a shader.")
      EndIf
      If avkSpvWord(*words, at + 2) <> #SpvMemoryModelGLSL450
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused the memory model named by OpMemoryModel (Anvil code -20005, unsupported memory model); this implementation accepts GLSL450, which is what a Vulkan 1.0 shader declares. The Vulkan memory model needs the availability and visibility operations that are not implemented here.")
      EndIf
      ProcedureReturn #ANVIL_VK_OK

    Case #SpvOpEntryPoint
      If spvEntry <> 0
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused a module with more than one OpEntryPoint (Anvil code -20005, unsupported module shape); one shader module holds one entry point here, so that vkCreateGraphicsPipelines needs no name lookup to know which function to lower.")
      EndIf
      a = avkSpvWord(*words, at + 1)
      If a = #SpvExecutionModelVertex Or a = #SpvExecutionModelFragment
        spvStage = a
      ElseIf a = #SpvExecutionModelGLCompute Or a = #SpvExecutionModelKernel
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused a compute entry point named by OpEntryPoint (Anvil code -20005, unsupported execution model); there is no VkComputePipeline and no compute queue in this implementation, so a GLCompute or Kernel module has nothing to run on.")
      Else
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused the execution model named by OpEntryPoint (Anvil code -20005, unsupported execution model); only Vertex and Fragment are implemented, because those are the two QPU program kinds the V3D shader record carries.")
      EndIf
      spvEntry = avkSpvWord(*words, at + 2)
      ProcedureReturn #ANVIL_VK_OK

    Case #SpvOpExecutionMode
      a = avkSpvWord(*words, at + 2)
      If a = #SpvExecutionModeOriginUpperLeft
        spvOriginUpperLeft = 1
        ProcedureReturn #ANVIL_VK_OK
      EndIf
      If a = #SpvExecutionModeOriginLowerLeft
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused the execution mode OriginLowerLeft (Anvil code -20005, unsupported execution mode); Vulkan fragment shaders declare OriginUpperLeft, and the V3D rasteriser this backend drives has its origin at the top left of the render target.")
      EndIf
      If a = #SpvExecutionModeDepthReplacing
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused the execution mode DepthReplacing (Anvil code -20005, unsupported execution mode); there is no depth buffer in this pipeline, so a shader that writes gl_FragDepth has nothing to write into.")
      EndIf
      If a = #SpvExecutionModeLocalSize
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused the execution mode LocalSize (Anvil code -20005, unsupported execution mode); a local size belongs to a compute shader and this implementation has no compute pipeline.")
      EndIf
      ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused an execution mode it does not implement (Anvil code -20005, unsupported execution mode); the only mode accepted here is OriginUpperLeft on a fragment entry point.")

    ; --- types ---
    Case #SpvOpTypeVoid
      id = avkSpvWord(*words, at + 1)
      If avkSpvIdOk(id) = 0
        ProcedureReturn avkSpvMalformed("a SPIR-V type declaration used a result id outside the module's own bound (Anvil code -20001, malformed module); every result id must be at least one and less than the bound in the header.")
      EndIf
      spvKind[id] = #ANVIL_SPV_K_TYPE
      spvTypeClass[id] = #ANVIL_SPV_T_VOID
      ProcedureReturn #ANVIL_VK_OK

    Case #SpvOpTypeInt
      id = avkSpvWord(*words, at + 1)
      If avkSpvIdOk(id) = 0
        ProcedureReturn avkSpvMalformed("a SPIR-V OpTypeInt used a result id outside the module's own bound (Anvil code -20001, malformed module); every result id must be at least one and less than the bound in the header.")
      EndIf
      If avkSpvWord(*words, at + 2) <> 32
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused an OpTypeInt of a width other than 32 bits (Anvil code -20005, unsupported scalar width); the only integer this slice understands is a 32-bit literal index, and a module that declares another width has declared a capability that was already refused.")
      EndIf
      spvKind[id] = #ANVIL_SPV_K_TYPE
      spvTypeSigned[id] = avkSpvWord(*words, at + 3)
      spvTypeClass[id] = #ANVIL_SPV_T_INT
      spvTypeCount[id] = 32
      ProcedureReturn #ANVIL_VK_OK

    Case #SpvOpTypeFloat
      id = avkSpvWord(*words, at + 1)
      If avkSpvIdOk(id) = 0
        ProcedureReturn avkSpvMalformed("a SPIR-V OpTypeFloat used a result id outside the module's own bound (Anvil code -20001, malformed module); every result id must be at least one and less than the bound in the header.")
      EndIf
      If avkSpvWord(*words, at + 2) <> 32
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused an OpTypeFloat of a width other than 32 bits (Anvil code -20005, unsupported scalar width); every value the QPU emitter moves is a binary32, so a half or a double has no register to live in.")
      EndIf
      spvKind[id] = #ANVIL_SPV_K_TYPE
      spvTypeClass[id] = #ANVIL_SPV_T_FLOAT
      spvTypeCount[id] = 32
      ProcedureReturn #ANVIL_VK_OK

    Case #SpvOpTypeVector
      id = avkSpvWord(*words, at + 1)
      a = avkSpvWord(*words, at + 2)
      n = avkSpvWord(*words, at + 3)
      If avkSpvIdOk(id) = 0 Or avkSpvIdOk(a) = 0
        ProcedureReturn avkSpvMalformed("a SPIR-V OpTypeVector named a result id or a component type outside the module's own bound (Anvil code -20001, malformed module); every id an instruction names must be declared earlier in the module.")
      EndIf
      If n < 2 Or n > 4
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused an OpTypeVector of a length other than two, three or four (Anvil code -20005, unsupported vector length); the vertex fetcher reads at most four components per attribute and the tile buffer takes four, so a longer vector has nowhere to go.")
      EndIf
      spvKind[id] = #ANVIL_SPV_K_TYPE
      spvTypeClass[id] = #ANVIL_SPV_T_VECTOR
      spvTypeComp[id] = a
      spvTypeCount[id] = n
      ProcedureReturn #ANVIL_VK_OK

    Case #SpvOpTypeImage
      id = avkSpvWord(*words, at + 1)
      a = avkSpvWord(*words, at + 2)
      If avkSpvIdOk(id) = 0 Or avkSpvIdOk(a) = 0
        ProcedureReturn avkSpvMalformed("a SPIR-V OpTypeImage named a result id or sampled scalar type outside the module's own bound (Anvil code -20001, malformed module); every id an instruction names must be declared earlier in the module.")
      EndIf
      If count <> 9
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused an OpTypeImage with an access qualifier or a missing image operand (Anvil code -20005, unsupported image type); this sampled 2D image has the core eight operands and no optional Access Qualifier.")
      EndIf
      If avkSpvIsFloatish(a) = 0 Or avkSpvComponents(a) <> 1
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused an OpTypeImage whose sampled type is not a 32-bit float (Anvil code -20005, unsupported sampled type); VK_FORMAT_B8G8R8A8_UNORM is returned to the shader as four normalized binary32 components.")
      EndIf
      k = avkSpvWord(*words, at + 3)
      If (k <> #SpvDim2D And (k <> #SpvDimBuffer Or irMode = 0)) Or avkSpvWord(*words, at + 4) <> 0 Or avkSpvWord(*words, at + 5) <> 0 Or avkSpvWord(*words, at + 6) <> 0
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused an OpTypeImage that is not a non-depth, non-arrayed, non-multisampled two-dimensional image (Anvil code -20005, unsupported image type); this tranche lowers exactly sampler2D over one colour image.")
      EndIf
      If avkSpvWord(*words, at + 7) <> 1 Or avkSpvWord(*words, at + 8) <> #SpvImageFormatUnknown
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused an OpTypeImage not declared for sampling with Unknown image format (Anvil code -20005, unsupported image type); a combined sampled image must carry Sampled=1 and Image Format=Unknown in this Vulkan path.")
      EndIf
      spvKind[id] = #ANVIL_SPV_K_TYPE
      spvTypeClass[id] = #ANVIL_SPV_T_IMAGE
      spvTypeComp[id] = a
      spvTypeCount[id] = k          ; its dimensionality
      ProcedureReturn #ANVIL_VK_OK

    Case #SpvOpTypeSampledImage
      id = avkSpvWord(*words, at + 1)
      a = avkSpvWord(*words, at + 2)
      If count <> 3 Or avkSpvIdOk(id) = 0 Or avkSpvIdOk(a) = 0
        ProcedureReturn avkSpvMalformed("a SPIR-V OpTypeSampledImage has the wrong length or names an id outside the module's own bound (Anvil code -20001, malformed module); it must name one previously declared OpTypeImage.")
      EndIf
      If spvTypeClass[a] <> #ANVIL_SPV_T_IMAGE
        ProcedureReturn avkSpvMalformed("a SPIR-V OpTypeSampledImage names a type that is not OpTypeImage (Anvil code -20001, malformed module); the sampled image type must wrap an image type.")
      EndIf
      spvKind[id] = #ANVIL_SPV_K_TYPE
      spvTypeClass[id] = #ANVIL_SPV_T_SAMPLED_IMAGE
      spvTypeComp[id] = a
      ProcedureReturn #ANVIL_VK_OK

    Case #SpvOpTypeArray
      ; GLSL declares clip and cull distance arrays in the vertex output block
      ; even when the shader writes only Position, and gl_SampleMask is an array
      ; of one integer.
      If count <> 4 : ProcedureReturn avkSpvMalformed("OpTypeArray requires an element type and a length.") : EndIf
      id = avkSpvWord(*words, at + 1)
      a = avkSpvWord(*words, at + 2)
      b = avkSpvWord(*words, at + 3)
      If avkSpvIdOk(id) = 0 Or avkSpvIdOk(a) = 0 Or avkSpvIdOk(b) = 0
        ProcedureReturn avkSpvMalformed("OpTypeArray contains an out-of-bounds id.")
      EndIf
      If spvTypeClass[a] <> #ANVIL_SPV_T_FLOAT And spvTypeClass[a] <> #ANVIL_SPV_T_INT : ProcedureReturn avkSpvRefuseOpcode(op) : EndIf
      If spvKind[b] <> #ANVIL_SPV_K_CONST Or spvTypeClass[spvValueType[b]] <> #ANVIL_SPV_T_INT
        ProcedureReturn avkSpvMalformed("An array length must be an integer constant.")
      EndIf
      If spvConstWord[b] = 0 Or (spvTypeSigned[spvValueType[b]] And (spvConstWord[b] & $80000000))
        ProcedureReturn avkSpvMalformed("An array length must be positive.")
      EndIf
      spvKind[id] = #ANVIL_SPV_K_TYPE
      spvTypeClass[id] = #ANVIL_SPV_T_ARRAY
      spvTypeComp[id] = a
      ProcedureReturn #ANVIL_VK_OK

    Case #SpvOpTypeStruct
      id = avkSpvWord(*words, at + 1)
      If avkSpvIdOk(id) = 0
        ProcedureReturn avkSpvMalformed("a SPIR-V OpTypeStruct used a result id outside the module's own bound (Anvil code -20001, malformed module); every result id must be at least one and less than the bound in the header.")
      EndIf
      n = count - 2
      If n < 1 Or n > #ANVIL_SPV_MAX_MEMBERS
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused an OpTypeStruct with no members or with more than four (Anvil code -20005, unsupported structure); the two structures this slice knows are the gl_PerVertex block and a push-constant block, and neither needs more than four members.")
      EndIf
      spvKind[id] = #ANVIL_SPV_K_TYPE
      spvTypeClass[id] = #ANVIL_SPV_T_STRUCT
      spvTypeCount[id] = n
      k = 0
      While k < n
        spvStructMember[(id * #ANVIL_SPV_MAX_MEMBERS) + k] = avkSpvWord(*words, at + 2 + k)
        k = k + 1
      Wend
      ProcedureReturn #ANVIL_VK_OK

    Case #SpvOpTypePointer
      id = avkSpvWord(*words, at + 1)
      a = avkSpvWord(*words, at + 2)
      b = avkSpvWord(*words, at + 3)
      If avkSpvIdOk(id) = 0 Or avkSpvIdOk(b) = 0
        ProcedureReturn avkSpvMalformed("a SPIR-V OpTypePointer named a result id or a pointee type outside the module's own bound (Anvil code -20001, malformed module); every id an instruction names must be declared earlier in the module.")
      EndIf
      spvKind[id] = #ANVIL_SPV_K_TYPE
      spvTypeClass[id] = #ANVIL_SPV_T_POINTER
      spvTypeStorage[id] = a
      spvTypeComp[id] = b
      ProcedureReturn #ANVIL_VK_OK

    Case #SpvOpTypeFunction
      id = avkSpvWord(*words, at + 1)
      If avkSpvIdOk(id) = 0
        ProcedureReturn avkSpvMalformed("a SPIR-V OpTypeFunction used a result id outside the module's own bound (Anvil code -20001, malformed module); every result id must be at least one and less than the bound in the header.")
      EndIf
      If count <> 3
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused an OpTypeFunction that takes parameters (Anvil code -20005, unsupported function type); the one function an accepted module holds is the entry point, and an entry point takes none.")
      EndIf
      spvKind[id] = #ANVIL_SPV_K_TYPE
      spvTypeClass[id] = #ANVIL_SPV_T_FUNCTION
      spvTypeComp[id] = avkSpvWord(*words, at + 2)
      ProcedureReturn #ANVIL_VK_OK

    ; --- constants ---
    Case #SpvOpConstant
      a = avkSpvWord(*words, at + 1)
      id = avkSpvWord(*words, at + 2)
      If avkSpvIdOk(id) = 0 Or avkSpvIdOk(a) = 0
        ProcedureReturn avkSpvMalformed("a SPIR-V OpConstant named a result id or a result type outside the module's own bound (Anvil code -20001, malformed module); every id an instruction names must be declared earlier in the module.")
      EndIf
      If count <> 4
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused an OpConstant carrying more than one literal word (Anvil code -20005, unsupported constant width); a wider constant belongs to a 64-bit type, and those are refused where they are declared.")
      EndIf
      spvKind[id] = #ANVIL_SPV_K_CONST
      spvValueType[id] = a
      spvValueSrc[id] = #ANVIL_SPV_V_CONST
      spvConstWord[id] = avkSpvWord(*words, at + 3)
      ProcedureReturn #ANVIL_VK_OK

    Case #SpvOpConstantComposite
      a = avkSpvWord(*words, at + 1)
      id = avkSpvWord(*words, at + 2)
      If avkSpvIdOk(id) = 0 Or avkSpvIdOk(a) = 0
        ProcedureReturn avkSpvMalformed("a SPIR-V OpConstantComposite named a result id or a result type outside the module's own bound (Anvil code -20001, malformed module); every id an instruction names must be declared earlier in the module.")
      EndIf
      n = count - 3
      If n < 1 Or n > 4
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused an OpConstantComposite of more than four components (Anvil code -20005, unsupported constant); the widest value this slice carries is a four-component vector.")
      EndIf
      spvKind[id] = #ANVIL_SPV_K_CONST
      spvValueType[id] = a
      spvValueSrc[id] = #ANVIL_SPV_V_CONST
      k = 0
      While k < n
        b = avkSpvWord(*words, at + 3 + k)
        If avkSpvIdOk(b) = 0 Or spvKind[b] <> #ANVIL_SPV_K_CONST
          ProcedureReturn avkSpvMalformed("a SPIR-V OpConstantComposite named a component that is not a constant declared earlier in the module (Anvil code -20001, malformed module); the operands of a constant composite must themselves be constant instructions.")
        EndIf
        spvComposite[(id * 4) + k] = spvConstWord[b]
        k = k + 1
      Wend
      ProcedureReturn #ANVIL_VK_OK

    ; --- decorations ---
    Case #SpvOpDecorate
      id = avkSpvWord(*words, at + 1)
      a = avkSpvWord(*words, at + 2)
      If avkSpvIdOk(id) = 0
        ProcedureReturn avkSpvMalformed("a SPIR-V OpDecorate named a target id outside the module's own bound (Anvil code -20001, malformed module); a decoration must name an id the module declares.")
      EndIf
      If a = #SpvDecorationLocation
        spvDecLocation[id] = avkSpvWord(*words, at + 3)
        ProcedureReturn #ANVIL_VK_OK
      EndIf
      If a = #SpvDecorationBuiltIn
        spvDecBuiltIn[id] = avkSpvWord(*words, at + 3)
        ProcedureReturn #ANVIL_VK_OK
      EndIf
      If a = #SpvDecorationBlock
        spvDecBlock[id] = 1
        ProcedureReturn #ANVIL_VK_OK
      EndIf
      ; Decorations that change nothing this implementation does.
      If a = #SpvDecorationRelaxedPrecision Or a = #SpvDecorationOffset Or a = #SpvDecorationColMajor Or a = #SpvDecorationMatrixStride Or a = #SpvDecorationArrayStride
        ProcedureReturn #ANVIL_VK_OK
      EndIf
      ; DescriptorSet and Binding are READ now: they name which set and
      ; which binding of it a Uniform-storage block is supplied through,
      ; and the pipeline layer checks them against the VkDescriptorSetLayout
      ; the pipeline layout declares. They are recorded on ANY id here and
      ; only a Uniform block variable is allowed to carry them, which is
      ; checked where the variable is validated - a decoration on an
      ; Input or an Output has no meaning and is caught there.
      If a = #SpvDecorationDescriptorSet
        spvDecSet[id] = avkSpvWord(*words, at + 3)
        ProcedureReturn #ANVIL_VK_OK
      EndIf
      If a = #SpvDecorationBinding
        spvDecBinding[id] = avkSpvWord(*words, at + 3)
        ProcedureReturn #ANVIL_VK_OK
      EndIf
      ; How a fragment input is interpolated. On an output it says nothing.
      If (a = #SpvDecorationFlat Or a = #SpvDecorationNoPerspective) And irMode <> 0 : ProcedureReturn #ANVIL_VK_OK : EndIf
      If a = #SpvDecorationFlat Or a = #SpvDecorationNoPerspective
        ProcedureReturn avkSpvRefuse(op, "The legacy SPIR-V walk takes no interpolation decoration (Anvil code -20005, unsupported decoration).")
      EndIf
      If a = #SpvDecorationBufferBlock
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused the decoration BufferBlock (Anvil code -20005, unsupported decoration); there are no storage buffers in this implementation.")
      EndIf
      If a = #SpvDecorationComponent
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused the decoration Component (Anvil code -20005, unsupported decoration); a location is not subdivided here, so two variables cannot share one location.")
      EndIf
      ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused a decoration it does not implement, on OpDecorate (Anvil code -20005, unsupported decoration); the decorations this slice reads are Location, BuiltIn, Block, DescriptorSet and Binding, and it ignores RelaxedPrecision and Offset.")

    Case #SpvOpMemberDecorate
      id = avkSpvWord(*words, at + 1)
      k = avkSpvWord(*words, at + 2)
      a = avkSpvWord(*words, at + 3)
      If avkSpvIdOk(id) = 0
        ProcedureReturn avkSpvMalformed("a SPIR-V OpMemberDecorate named a structure id outside the module's own bound (Anvil code -20001, malformed module); a member decoration must name a structure the module declares.")
      EndIf
      If k < 0 Or k >= #ANVIL_SPV_MAX_MEMBERS
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused an OpMemberDecorate on a member past the fourth (Anvil code -20005, unsupported structure); a structure this slice reads has at most four members.")
      EndIf
      If a = #SpvDecorationBuiltIn
        spvMemberBuiltIn[(id * #ANVIL_SPV_MAX_MEMBERS) + k] = avkSpvWord(*words, at + 4)
        ProcedureReturn #ANVIL_VK_OK
      EndIf
      If a = #SpvDecorationOffset Or a = #SpvDecorationRelaxedPrecision Or a = #SpvDecorationColMajor Or a = #SpvDecorationMatrixStride
        ProcedureReturn #ANVIL_VK_OK
      EndIf
      ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused a member decoration it does not implement, on OpMemberDecorate (Anvil code -20005, unsupported decoration); the member decorations this slice reads are BuiltIn and Offset.")

    ; --- variables ---
    Case #SpvOpVariable
      a = avkSpvWord(*words, at + 1)
      id = avkSpvWord(*words, at + 2)
      b = avkSpvWord(*words, at + 3)
      If avkSpvIdOk(id) = 0 Or avkSpvIdOk(a) = 0
        ProcedureReturn avkSpvMalformed("a SPIR-V OpVariable named a result id or a result type outside the module's own bound (Anvil code -20001, malformed module); every id an instruction names must be declared earlier in the module.")
      EndIf
      If spvTypeClass[a] <> #ANVIL_SPV_T_POINTER
        ProcedureReturn avkSpvMalformed("a SPIR-V OpVariable has a result type that is not a pointer (Anvil code -20001, malformed module); the specification requires the result type of OpVariable to be OpTypePointer.")
      EndIf
      If count > 4
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused an OpVariable with an initialiser (Anvil code -20005, unsupported variable); an accepted shader writes its outputs with OpStore, so a variable that arrives already holding a value has a second way to be set and only one of them would be lowered.")
      EndIf
      If b = #SpvStorageClassFunction Or b = #SpvStorageClassPrivate Or b = #SpvStorageClassWorkgroup
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused an OpVariable in the Function, Private or Workgroup storage class (Anvil code -20005, unsupported storage class); there is no scratch memory for a shader in this slice, so a local variable has nowhere to live. An accepted shader moves values between its inputs and its outputs directly.")
      EndIf
      If b = #SpvStorageClassStorageBuffer
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused an OpVariable in the StorageBuffer storage class (Anvil code -20005, unsupported storage class); a storage buffer is written as well as read and this implementation has no descriptor type, no memory barrier and no coherence rule for one. A uniform buffer, declared Uniform with the Block decoration, is the descriptor path that exists.")
      EndIf
      If b <> #SpvStorageClassInput And b <> #SpvStorageClassOutput And b <> #SpvStorageClassPushConstant And b <> #SpvStorageClassUniform And b <> #SpvStorageClassUniformConstant
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused an OpVariable in a storage class it does not implement (Anvil code -20005, unsupported storage class); the accepted classes are Input, Output, PushConstant, Uniform and the one bounded UniformConstant combined sampler.")
      EndIf
      spvKind[id] = #ANVIL_SPV_K_VARIABLE
      spvValueType[id] = spvTypeComp[a]
      spvTypeStorage[id] = b
      If b = #SpvStorageClassPushConstant
        If spvPushVar <> 0
          ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused a second push-constant variable (Anvil code -20005, unsupported module shape); Vulkan permits one push-constant block per stage, and this slice carries exactly that one.")
        EndIf
        spvPushVar = id
      EndIf
      ; THE DESCRIPTOR DECORATIONS ARE PLACED HERE, where the storage
      ; class is finally known. OpDecorate comes first in a module's
      ; layout, so the decoration itself cannot tell whether it landed on
      ; a uniform block or on an interface variable - and a DescriptorSet
      ; on an Input is what a source language emits when a `uniform` was
      ; meant to be an `in`.
      If b = #SpvStorageClassUniform
        If irMode = 0 And spvSampleVar <> 0
          ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused a fragment module that declares both a uniform buffer and a sampled image (Anvil code -20005, mixed descriptor shape); the current descriptor set layouts carry one resource family, so split this shader until mixed layouts are implemented.")
        EndIf
        If spvUniformVar <> 0
          ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused a second Uniform-storage block variable (Anvil code -20005, unsupported module shape); one uniform buffer reaches one fragment shader here, so a second block would need a second descriptor binding this slice does not lower.")
        EndIf
        If spvDecSet[id] < 0 Or spvDecBinding[id] < 0
          ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused a Uniform-storage variable that does not carry both DescriptorSet and Binding (Anvil code -20005, unsupported uniform block); a descriptor is found by the pair, so a block missing either one names no binding at all.")
        EndIf
        spvUniformVar = id
      ElseIf b = #SpvStorageClassUniformConstant
        If irMode = 0 And spvUniformVar <> 0
          ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused a fragment module that declares both a uniform buffer and a sampled image (Anvil code -20005, mixed descriptor shape); the current descriptor set layouts carry one resource family, so split this shader until mixed layouts are implemented.")
        EndIf
        If spvSampleVar <> 0
          ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused a second UniformConstant sampled-image variable (Anvil code -20005, unsupported module shape); one combined sampler reaches one fragment shader in this tranche.")
        EndIf
        If spvTypeClass[spvValueType[id]] <> #ANVIL_SPV_T_SAMPLED_IMAGE And avkSpvBufferImage(spvValueType[id]) = 0
          ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused a UniformConstant variable that is not a combined OpTypeSampledImage (Anvil code -20005, unsupported descriptor kind); separate images and samplers are not lowered in this tranche.")
        EndIf
        If spvDecSet[id] < 0 Or spvDecBinding[id] < 0
          ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused a combined sampled-image variable that does not carry both DescriptorSet and Binding (Anvil code -20005, unsupported sampled descriptor); a texture descriptor is found by that pair.")
        EndIf
        spvSampleVar = id
      ElseIf spvDecSet[id] >= 0 Or spvDecBinding[id] >= 0
        ProcedureReturn avkSpvRefuse(#SpvOpDecorate, "the SPIR-V front end refused a DescriptorSet or Binding decoration on a variable that is neither a Uniform block nor a UniformConstant combined sampler (Anvil code -20005, misplaced decoration); interface and push-constant variables cannot be descriptor bindings.")
      EndIf
      ProcedureReturn #ANVIL_VK_OK

    ; --- the function body ---
    Case #SpvOpFunction
      id = avkSpvWord(*words, at + 2)
      If id <> spvEntry
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused an OpFunction that is not the entry point (Anvil code -20005, unsupported module shape); an accepted module holds exactly one function. Inline every helper before compiling to SPIR-V.")
      EndIf
      If avkSpvIdOk(id) = 0
        ProcedureReturn avkSpvMalformed("a SPIR-V OpFunction used a result id outside the module's own bound (Anvil code -20001, malformed module); every result id must be at least one and less than the bound in the header.")
      EndIf
      spvKind[id] = #ANVIL_SPV_K_FUNCTION
      ProcedureReturn #ANVIL_VK_OK

    Case #SpvOpLabel
      id = avkSpvWord(*words, at + 1)
      If avkSpvIdOk(id) = 0
        ProcedureReturn avkSpvMalformed("a SPIR-V OpLabel used a result id outside the module's own bound (Anvil code -20001, malformed module); every result id must be at least one and less than the bound in the header.")
      EndIf
      If spvKind[id] = #ANVIL_SPV_K_LABEL
        ProcedureReturn avkSpvMalformed("a SPIR-V module declared the same label id twice (Anvil code -20001, malformed module); every result id is defined exactly once.")
      EndIf
      spvKind[id] = #ANVIL_SPV_K_LABEL
      ProcedureReturn #ANVIL_VK_OK

    Case #SpvOpLoad
      a = avkSpvWord(*words, at + 1)
      id = avkSpvWord(*words, at + 2)
      b = avkSpvWord(*words, at + 3)
      If avkSpvIdOk(id) = 0 Or avkSpvIdOk(b) = 0
        ProcedureReturn avkSpvMalformed("a SPIR-V OpLoad named a result id or a pointer outside the module's own bound (Anvil code -20001, malformed module); every id an instruction names must be declared earlier in the module.")
      EndIf
      spvKind[id] = #ANVIL_SPV_K_VALUE
      spvValueType[id] = a
      If spvKind[b] = #ANVIL_SPV_K_VARIABLE
        If spvTypeStorage[b] = #SpvStorageClassInput
          spvValueSrc[id] = #ANVIL_SPV_V_INPUT
          spvValueA[id] = b
          ProcedureReturn #ANVIL_VK_OK
        EndIf
        If spvTypeStorage[b] = #SpvStorageClassUniformConstant And b = spvSampleVar
          If a <> spvValueType[b]
            ProcedureReturn avkSpvMalformed("a SPIR-V OpLoad of the combined sampled image names a result type different from its variable's pointee type (Anvil code -20001, malformed module); the loaded object must retain the OpTypeSampledImage type.")
          EndIf
          spvValueSrc[id] = #ANVIL_SPV_V_SAMPLED
          spvValueA[id] = b
          ProcedureReturn #ANVIL_VK_OK
        EndIf
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused an OpLoad of a variable that is neither an Input nor the bounded UniformConstant combined sampler (Anvil code -20005, unsupported load); outputs cannot be read back and block members are loaded through an access chain.")
      EndIf
      If spvValueSrc[b] = #ANVIL_SPV_V_CHAIN
        If irMode <> 0 And spvDecBuiltIn[spvValueA[b]] = #SpvBuiltInFragCoord
          spvValueSrc[id] = #ANVIL_SPV_V_INPUT : spvValueA[id] = spvValueA[b]
          ProcedureReturn #ANVIL_VK_OK
        EndIf
        If spvValueA[b] = spvPushVar And spvPushVar <> 0
          spvValueSrc[id] = #ANVIL_SPV_V_PUSH
          spvValueA[id] = spvValueB[b]
          ProcedureReturn #ANVIL_VK_OK
        EndIf
        If spvValueA[b] = spvUniformVar And spvUniformVar <> 0
          spvValueSrc[id] = #ANVIL_SPV_V_UNIFORM
          spvValueA[id] = spvValueB[b]
          ProcedureReturn #ANVIL_VK_OK
        EndIf
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused an OpLoad through an access chain into something other than the push-constant block or the uniform block (Anvil code -20005, unsupported load); those two are the blocks this slice reads a member of through a chain.")
      EndIf
      ProcedureReturn avkSpvMalformed("a SPIR-V OpLoad named a pointer that is neither a variable nor an access chain declared earlier in the module (Anvil code -20001, malformed module); the pointer operand of OpLoad must be a pointer-valued id the module defines.")

    Case #SpvOpAccessChain
      a = avkSpvWord(*words, at + 1)
      id = avkSpvWord(*words, at + 2)
      b = avkSpvWord(*words, at + 3)
      If avkSpvIdOk(id) = 0 Or avkSpvIdOk(b) = 0
        ProcedureReturn avkSpvMalformed("a SPIR-V OpAccessChain named a result id or a base outside the module's own bound (Anvil code -20001, malformed module); every id an instruction names must be declared earlier in the module.")
      EndIf
      If count <> 5
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused an OpAccessChain with anything other than exactly one index (Anvil code -20005, unsupported access chain); the only chains this slice follows select one member of a block, so a nested or an array index has no meaning here.")
      EndIf
      k = avkSpvWord(*words, at + 4)
      If avkSpvIdOk(k) = 0 Or spvKind[k] <> #ANVIL_SPV_K_CONST
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused an OpAccessChain whose index is not a constant (Anvil code -20005, unsupported access chain); a dynamically indexed member would need addressing this slice does not emit.")
      EndIf
      If spvKind[b] <> #ANVIL_SPV_K_VARIABLE
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused an OpAccessChain whose base is not a variable (Anvil code -20005, unsupported access chain); a chain into the result of another chain is not followed.")
      EndIf
      spvKind[id] = #ANVIL_SPV_K_VALUE
      spvValueType[id] = a
      spvValueSrc[id] = #ANVIL_SPV_V_CHAIN
      spvValueA[id] = b
      spvValueB[id] = spvConstWord[k]
      ProcedureReturn #ANVIL_VK_OK

    Case #SpvOpCompositeExtract
      a = avkSpvWord(*words, at + 1)
      id = avkSpvWord(*words, at + 2)
      b = avkSpvWord(*words, at + 3)
      If avkSpvIdOk(id) = 0 Or avkSpvIdOk(b) = 0
        ProcedureReturn avkSpvMalformed("a SPIR-V OpCompositeExtract named a result id or a composite outside the module's own bound (Anvil code -20001, malformed module); every id an instruction names must be declared earlier in the module.")
      EndIf
      If count <> 5
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused an OpCompositeExtract with anything other than exactly one index (Anvil code -20005, unsupported extract); the composites this slice holds are vectors, so one index reaches every component there is.")
      EndIf
      spvKind[id] = #ANVIL_SPV_K_VALUE
      spvValueType[id] = a
      spvValueSrc[id] = #ANVIL_SPV_V_EXTRACT
      spvValueA[id] = b
      spvValueB[id] = avkSpvWord(*words, at + 4)
      ProcedureReturn #ANVIL_VK_OK

    Case #SpvOpCompositeConstruct
      a = avkSpvWord(*words, at + 1)
      id = avkSpvWord(*words, at + 2)
      If avkSpvIdOk(id) = 0 Or avkSpvIdOk(a) = 0
        ProcedureReturn avkSpvMalformed("a SPIR-V OpCompositeConstruct named a result id or a result type outside the module's own bound (Anvil code -20001, malformed module); every id an instruction names must be declared earlier in the module.")
      EndIf
      n = count - 3
      If n < 2 Or n > 4
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused an OpCompositeConstruct of fewer than two or more than four components (Anvil code -20005, unsupported composite); the widest value this slice builds is a four-component vector, and every operand must be one scalar.")
      EndIf
      spvKind[id] = #ANVIL_SPV_K_VALUE
      spvValueType[id] = a
      spvValueSrc[id] = #ANVIL_SPV_V_COMPOSITE
      base = id * 4
      k = 0
      While k < n
        b = avkSpvWord(*words, at + 3 + k)
        If avkSpvIdOk(b) = 0
          ProcedureReturn avkSpvMalformed("a SPIR-V OpCompositeConstruct named a component id outside the module's own bound (Anvil code -20001, malformed module); every id an instruction names must be declared earlier in the module.")
        EndIf
        spvComposite[base + k] = b
        k = k + 1
      Wend
      spvValueB[id] = n
      ProcedureReturn #ANVIL_VK_OK

    Case #SpvOpImage
      ; The image inside a loaded samplerBuffer. It names the same descriptor.
      a = avkSpvWord(*words, at + 1)
      id = avkSpvWord(*words, at + 2)
      b = avkSpvWord(*words, at + 3)
      If irMode = 0 : ProcedureReturn avkSpvRefuseOpcode(op) : EndIf
      If count <> 4 Or avkSpvIdOk(id) = 0 Or avkSpvIdOk(a) = 0 Or avkSpvIdOk(b) = 0
        ProcedureReturn avkSpvMalformed("A SPIR-V OpImage requires a result type, a result and one loaded sampled image inside the module's bound (Anvil code -20001, malformed module).")
      EndIf
      If spvValueSrc[b] <> #ANVIL_SPV_V_SAMPLED Or spvTypeClass[spvValueType[b]] <> #ANVIL_SPV_T_SAMPLED_IMAGE Or spvTypeComp[spvValueType[b]] <> a Or avkSpvBufferImage(a) = 0
        ProcedureReturn avkSpvRefuse(op, "The SPIR-V front end takes OpImage only from a loaded samplerBuffer, with that buffer's own image type (Anvil code -20005, unsupported image value). Images of other dimensions are sampled through their combined sampler.")
      EndIf
      spvKind[id] = #ANVIL_SPV_K_VALUE
      spvValueType[id] = a
      spvValueSrc[id] = #ANVIL_SPV_V_SAMPLED
      spvValueA[id] = spvValueA[b]
      ProcedureReturn #ANVIL_VK_OK

    Case #SpvOpImageFetch
      a = avkSpvWord(*words, at + 1)
      id = avkSpvWord(*words, at + 2)
      b = avkSpvWord(*words, at + 3)
      k = avkSpvWord(*words, at + 4)
      If irMode = 0 : ProcedureReturn avkSpvRefuseOpcode(op) : EndIf
      If count <> 5
        ProcedureReturn avkSpvRefuse(op, "The SPIR-V front end refused OpImageFetch with image operands (Anvil code -20005, unsupported fetch operands). A texel buffer has one level and one sample, so its fetch takes none.")
      EndIf
      If avkSpvIdOk(id) = 0 Or avkSpvIdOk(a) = 0 Or avkSpvIdOk(b) = 0 Or avkSpvIdOk(k) = 0
        ProcedureReturn avkSpvMalformed("A SPIR-V OpImageFetch named an id outside the module's own bound (Anvil code -20001, malformed module).")
      EndIf
      If avkSpvIsFloatish(a) = 0 Or avkSpvComponents(a) <> 4
        ProcedureReturn avkSpvRefuse(op, "The SPIR-V front end refused OpImageFetch whose result is not a four-component binary32 vector (Anvil code -20005, unsupported fetch result).")
      EndIf
      If spvValueSrc[b] <> #ANVIL_SPV_V_SAMPLED Or spvValueA[b] <> spvSampleVar Or spvTypeClass[spvValueType[b]] <> #ANVIL_SPV_T_IMAGE Or avkSpvBufferImage(spvValueType[b]) = 0
        ProcedureReturn avkSpvRefuse(op, "The SPIR-V front end fetches texels only from the declared uniform texel buffer (Anvil code -20005, unsupported fetch source). A fetch from a two-dimensional image is not lowered.")
      EndIf
      If avkSpvNumericLanes(spvValueType[k], #ANVIL_SPV_T_INT) <> 1
        ProcedureReturn avkSpvRefuse(op, "The SPIR-V front end refused a texel buffer index that is not one 32-bit integer (Anvil code -20005, unsupported texel index).")
      EndIf
      spvKind[id] = #ANVIL_SPV_K_VALUE
      spvValueType[id] = a
      spvValueSrc[id] = #ANVIL_SPV_V_IMAGE_SAMPLE
      spvValueA[id] = b
      spvValueB[id] = k
      ProcedureReturn #ANVIL_VK_OK

    Case #SpvOpImageSampleImplicitLod
      a = avkSpvWord(*words, at + 1)
      id = avkSpvWord(*words, at + 2)
      b = avkSpvWord(*words, at + 3)
      k = avkSpvWord(*words, at + 4)
      If count <> 5 And (irMode = 0 Or count <> 7 Or avkSpvWord(*words, at + 5) <> #SpvImageOperandsBias)
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused OpImageSampleImplicitLod with image operands other than Bias (Anvil code -20005, unsupported sampling operands); a shader may add its own level-of-detail bias, and offsets, projection and sparse results are not lowered.")
      EndIf
      If avkSpvIdOk(id) = 0 Or avkSpvIdOk(a) = 0 Or avkSpvIdOk(b) = 0 Or avkSpvIdOk(k) = 0
        ProcedureReturn avkSpvMalformed("a SPIR-V OpImageSampleImplicitLod named an id outside the module's own bound (Anvil code -20001, malformed module); its result type, result, sampled image and coordinate must all be declared ids.")
      EndIf
      If avkSpvIsFloatish(a) = 0 Or avkSpvComponents(a) <> 4
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused OpImageSampleImplicitLod whose result is not a four-component binary32 vector (Anvil code -20005, unsupported sample result); the BGRA8 image produces normalized RGBA.")
      EndIf
      If spvValueSrc[b] <> #ANVIL_SPV_V_SAMPLED Or spvValueA[b] <> spvSampleVar Or spvTypeClass[spvValueType[b]] <> #ANVIL_SPV_T_SAMPLED_IMAGE Or avkSpvBufferImage(spvValueType[b])
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused OpImageSampleImplicitLod whose sampled-image operand is not a load of the declared combined sampler (Anvil code -20005, unsupported sampled value); separate image/sampler composition is not implemented.")
      EndIf
      If count = 7
        n = avkSpvWord(*words, at + 6)
        If avkSpvIdOk(n) = 0 : ProcedureReturn avkSpvMalformed("A SPIR-V OpImageSampleImplicitLod named a Bias outside the module's own bound (Anvil code -20001, malformed module).") : EndIf
        If avkSpvIsFloatish(spvValueType[n]) = 0 Or avkSpvComponents(spvValueType[n]) <> 1
          ProcedureReturn avkSpvRefuse(op, "The SPIR-V front end refused a level-of-detail bias that is not one binary32 value (Anvil code -20005, unsupported bias).")
        EndIf
      EndIf
      If avkSpvIsFloatish(spvValueType[k]) = 0 Or avkSpvComponents(spvValueType[k]) <> 2
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused a sample coordinate that is not binary32 vec2 (Anvil code -20005, unsupported texture coordinate); projected and non-two-dimensional coordinates are not represented.")
      EndIf
      If irMode = 0 And spvValueSrc[k] <> #ANVIL_SPV_V_INPUT
        ProcedureReturn avkSpvRefuse(op, "the legacy SPIR-V plan requires a directly loaded vec2 coordinate (Anvil code -20005); computed coordinates require the retained typed-IR path.")
      EndIf
      spvKind[id] = #ANVIL_SPV_K_VALUE
      spvValueType[id] = a
      spvValueSrc[id] = #ANVIL_SPV_V_IMAGE_SAMPLE
      spvValueA[id] = b
      spvValueB[id] = k
      ProcedureReturn #ANVIL_VK_OK

    Case #SpvOpFAdd
      If irMode = 0 : ProcedureReturn avkSpvRefuseOpcode(op) : EndIf
      a = avkSpvWord(*words, at + 1)
      id = avkSpvWord(*words, at + 2)
      b = avkSpvWord(*words, at + 3)
      k = avkSpvWord(*words, at + 4)
      If count <> 5 Or avkSpvIdOk(id) = 0 Or avkSpvIdOk(a) = 0 Or avkSpvIdOk(b) = 0 Or avkSpvIdOk(k) = 0
        ProcedureReturn avkSpvMalformed("a SPIR-V OpFAdd named an invalid result type, result id or operand id (Anvil code -20001, malformed arithmetic); all five words and every id are required.")
      EndIf
      If spvKind[id] <> #ANVIL_SPV_K_NONE Or (spvKind[b] <> #ANVIL_SPV_K_VALUE And spvKind[b] <> #ANVIL_SPV_K_CONST) Or (spvKind[k] <> #ANVIL_SPV_K_VALUE And spvKind[k] <> #ANVIL_SPV_K_CONST)
        ProcedureReturn avkSpvMalformed("a SPIR-V OpFAdd redefined an id or used an operand not defined earlier in its block (Anvil code -20001, malformed arithmetic); SSA definitions must dominate every use.")
      EndIf
      If avkSpvIsFloatish(a) = 0 Or avkSpvComponents(a) < 1 Or avkSpvComponents(a) > 4 Or spvValueType[b] <> a Or spvValueType[k] <> a
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V IR walk refused OpFAdd whose result and operands are not the same binary32 scalar or vec2, vec3 or vec4 type (Anvil code -20005, unsupported arithmetic type); mixed widths and conversions are not implicit.")
      EndIf
      spvKind[id]=#ANVIL_SPV_K_VALUE
      spvValueType[id]=a
      spvValueSrc[id]=#ANVIL_SPV_V_FADD
      spvValueA[id]=b
      spvValueB[id]=k
      ProcedureReturn #ANVIL_VK_OK

    Case #SpvOpConvertFToS, #SpvOpConvertFToU
      If irMode = 0 Or spvStage <> #SpvExecutionModelFragment : ProcedureReturn avkSpvRefuseOpcode(op) : EndIf
      If count <> 4 : ProcedureReturn avkSpvMalformed("A float-to-integer conversion requires a result type, result ID and one operand.") : EndIf
      a = avkSpvWord(*words, at + 1) : id = avkSpvWord(*words, at + 2) : b = avkSpvWord(*words, at + 3)
      If avkSpvIdOk(a) = 0 Or avkSpvIdOk(id) = 0 Or avkSpvIdOk(b) = 0 : ProcedureReturn avkSpvMalformed("A float-to-integer conversion names an ID outside the module bound.") : EndIf
      If spvKind[id] <> #ANVIL_SPV_K_NONE Or (spvKind[b] <> #ANVIL_SPV_K_VALUE And spvKind[b] <> #ANVIL_SPV_K_CONST)
        ProcedureReturn avkSpvMalformed("A float-to-integer conversion must define a new ID and read a previously defined value.")
      EndIf
      n = avkSpvNumericLanes(a, #ANVIL_SPV_T_INT)
      If n < 1 Or avkSpvNumericLanes(spvValueType[b], #ANVIL_SPV_T_FLOAT) <> n
        ProcedureReturn avkSpvRefuse(op, "A float32-to-integer conversion requires matching scalar or vector dimensions and a 32-bit integer result.")
      EndIf
      k = a
      If n > 1 : k = spvTypeComp[a] : EndIf
      If op = #SpvOpConvertFToU And spvTypeSigned[k] <> 0 : ProcedureReturn avkSpvMalformed("OpConvertFToU requires unsigned result components.") : EndIf
      spvKind[id] = #ANVIL_SPV_K_VALUE : spvValueType[id] = a
      spvValueSrc[id] = #ANVIL_SPV_V_FLOAT_TO_INT : spvValueA[id] = b
      ProcedureReturn #ANVIL_VK_OK

    Case #SpvOpConvertSToF
      If irMode = 0 Or spvStage <> #SpvExecutionModelVertex : ProcedureReturn avkSpvRefuseOpcode(op) : EndIf
      If count <> 4 : ProcedureReturn avkSpvMalformed("OpConvertSToF requires a result type, result ID and one operand (Anvil code -20001, malformed conversion).") : EndIf
      a = avkSpvWord(*words, at + 1) : id = avkSpvWord(*words, at + 2) : b = avkSpvWord(*words, at + 3)
      If avkSpvIdOk(a) = 0 Or avkSpvIdOk(id) = 0 Or avkSpvIdOk(b) = 0 : ProcedureReturn avkSpvMalformed("OpConvertSToF names an ID outside the module bound (Anvil code -20001, malformed conversion).") : EndIf
      If spvKind[id] <> #ANVIL_SPV_K_NONE Or (spvKind[b] <> #ANVIL_SPV_K_VALUE And spvKind[b] <> #ANVIL_SPV_K_CONST)
        ProcedureReturn avkSpvMalformed("OpConvertSToF must define a new ID and read an earlier integer value (Anvil code -20001, malformed conversion).")
      EndIf
      k = spvValueType[b]
      If avkSpvIdOk(k) = 0 : ProcedureReturn avkSpvMalformed("OpConvertSToF has an integer operand whose type ID lies outside the module bound (Anvil code -20001, malformed conversion).") : EndIf
      If spvTypeClass[k] <> #ANVIL_SPV_T_INT Or spvTypeSigned[k] <> 1 Or spvTypeClass[a] <> #ANVIL_SPV_T_FLOAT
        ProcedureReturn avkSpvRefuse(op, "The vertex conversion requires a signed 32-bit scalar and a float32 result (Anvil code -20005, unsupported conversion type).")
      EndIf
      spvKind[id] = #ANVIL_SPV_K_VALUE : spvValueType[id] = a
      spvValueSrc[id] = #ANVIL_SPV_V_S_TO_F : spvValueA[id] = b
      ProcedureReturn #ANVIL_VK_OK

    Case #SpvOpFSub
      If irMode = 0 : ProcedureReturn avkSpvRefuseOpcode(op) : EndIf
      a = avkSpvWord(*words, at + 1)
      id = avkSpvWord(*words, at + 2)
      b = avkSpvWord(*words, at + 3)
      k = avkSpvWord(*words, at + 4)
      If count <> 5 Or avkSpvIdOk(id) = 0 Or avkSpvIdOk(a) = 0 Or avkSpvIdOk(b) = 0 Or avkSpvIdOk(k) = 0
        ProcedureReturn avkSpvMalformed("a SPIR-V OpFSub named an invalid result type, result id or operand id (Anvil code -20001, malformed arithmetic); all five words and every id are required.")
      EndIf
      If spvKind[id] <> #ANVIL_SPV_K_NONE Or (spvKind[b] <> #ANVIL_SPV_K_VALUE And spvKind[b] <> #ANVIL_SPV_K_CONST) Or (spvKind[k] <> #ANVIL_SPV_K_VALUE And spvKind[k] <> #ANVIL_SPV_K_CONST)
        ProcedureReturn avkSpvMalformed("a SPIR-V OpFSub redefined an id or used an operand not defined earlier in its block (Anvil code -20001, malformed arithmetic); SSA definitions must dominate every use.")
      EndIf
      If avkSpvIsFloatish(a) = 0 Or avkSpvComponents(a) < 1 Or avkSpvComponents(a) > 4 Or spvValueType[b] <> a Or spvValueType[k] <> a
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V IR walk refused OpFSub whose result and operands are not the same binary32 scalar or vec2, vec3 or vec4 type (Anvil code -20005, unsupported arithmetic type); mixed widths and conversions are not implicit.")
      EndIf
      spvKind[id]=#ANVIL_SPV_K_VALUE
      spvValueType[id]=a
      spvValueSrc[id]=#ANVIL_SPV_V_FSUB
      spvValueA[id]=b
      spvValueB[id]=k
      ProcedureReturn #ANVIL_VK_OK

    Case #SpvOpExtInst
      If irMode=0 : ProcedureReturn avkSpvRefuseOpcode(op) : EndIf
      If count<6 Or count>8
        ProcedureReturn avkSpvMalformed("a SPIR-V extended call has the wrong word count (Anvil code -20001); check the arity of Sin, Distance or SmoothStep.")
      EndIf
      a=avkSpvWord(*words,at+1) : id=avkSpvWord(*words,at+2)
      k=avkSpvWord(*words,at+3) : b=avkSpvWord(*words,at+5)
      If avkSpvIdOk(a)=0 Or avkSpvIdOk(id)=0 Or avkSpvIdOk(k)=0 Or avkSpvIdOk(b)=0
        ProcedureReturn avkSpvMalformed("a SPIR-V extended call names an invalid id (Anvil code -20001); check the result type, result, import and operand ids against the module bound.")
      EndIf
      If spvKind[k]<>#ANVIL_SPV_K_EXTSET Or spvValueA[k]<>450
        ProcedureReturn avkSpvRefuse(op,"the extended instruction set is unsupported (Anvil code -20005); this path requires the exact GLSL.std.450 import.")
      EndIf
      If spvKind[id]<>#ANVIL_SPV_K_NONE Or (spvKind[b]<>#ANVIL_SPV_K_VALUE And spvKind[b]<>#ANVIL_SPV_K_CONST)
        ProcedureReturn avkSpvMalformed("an extended call redefines an id or reads an undefined value (Anvil code -20001); its operands must be defined before the call.")
      EndIf
      If avkSpvWord(*words,at+4)=13
        If count<>6 : ProcedureReturn avkSpvMalformed("GLSL Sin has invalid arity (Anvil code -20001); supply one argument.") : EndIf
        If avkSpvIsFloatish(a)=0 Or spvValueType[b]<>a
          ProcedureReturn avkSpvRefuse(op,"GLSL Sin has mismatched types (Anvil code -20005); the result and argument must have the same binary32 scalar or vector type.")
        EndIf
        spvValueSrc[id]=#ANVIL_SPV_V_SIN
      ElseIf avkSpvWord(*words,at+4)=49
        If count<>8 : ProcedureReturn avkSpvMalformed("GLSL SmoothStep has invalid arity (Anvil code -20001); supply edge0, edge1 and x.") : EndIf
        If avkSpvIsFloatish(a)=0 Or spvValueType[b]<>a
          ProcedureReturn avkSpvRefuse(op,"GLSL SmoothStep has incompatible types (Anvil code -20005); all three operands and the result must share a binary32 scalar or vector type.")
        EndIf
        For n=6 To 7
          k=avkSpvWord(*words,at+n)
          If avkSpvIdOk(k)=0 : ProcedureReturn avkSpvMalformed("GLSL SmoothStep names an invalid argument (Anvil code -20001); check its id against the module bound.") : EndIf
          If spvKind[k]<>#ANVIL_SPV_K_VALUE And spvKind[k]<>#ANVIL_SPV_K_CONST
            ProcedureReturn avkSpvMalformed("GLSL SmoothStep reads an undefined argument (Anvil code -20001); define it before the call.")
          EndIf
          If spvValueType[k]<>a : ProcedureReturn avkSpvRefuseOpcode(op) : EndIf
        Next
        spvValueSrc[id]=#ANVIL_SPV_V_SMOOTHSTEP
      ElseIf avkSpvWord(*words,at+4)=67
        If count<>7 : ProcedureReturn avkSpvMalformed("GLSL Distance has invalid arity (Anvil code -20001); supply two arguments.") : EndIf
        k=avkSpvWord(*words,at+6)
        If avkSpvIdOk(k)=0 : ProcedureReturn avkSpvMalformed("GLSL Distance names an invalid second argument (Anvil code -20001); check its id against the module bound.") : EndIf
        If spvKind[k]<>#ANVIL_SPV_K_VALUE And spvKind[k]<>#ANVIL_SPV_K_CONST
          ProcedureReturn avkSpvMalformed("GLSL Distance reads an undefined second argument (Anvil code -20001); define it before the call.")
        EndIf
        If avkSpvIsFloatish(spvValueType[b])=0 Or spvValueType[b]<>spvValueType[k] Or avkSpvIsFloatish(a)=0 Or avkSpvComponents(a)<>1
          ProcedureReturn avkSpvRefuse(op,"GLSL Distance has incompatible types (Anvil code -20005); use matching binary32 operands and a scalar component result.")
        EndIf
        If avkSpvComponents(spvValueType[b])=1
          If spvValueType[b]<>a : ProcedureReturn avkSpvRefuseOpcode(op) : EndIf
        Else
          If spvTypeComp[spvValueType[b]]<>a : ProcedureReturn avkSpvRefuseOpcode(op) : EndIf
        EndIf
        spvValueSrc[id]=#ANVIL_SPV_V_DISTANCE : spvValueB[id]=k
      Else
        ProcedureReturn avkSpvRefuse(op,"the GLSL extended opcode is unsupported (Anvil code -20005); this path implements Sin, Distance and SmoothStep.")
      EndIf
      spvKind[id]=#ANVIL_SPV_K_VALUE : spvValueType[id]=a : spvValueA[id]=b
      ProcedureReturn #ANVIL_VK_OK

    Case #SpvOpDot
      If irMode = 0 : ProcedureReturn avkSpvRefuseOpcode(op) : EndIf
      a = avkSpvWord(*words, at + 1)
      id = avkSpvWord(*words, at + 2)
      b = avkSpvWord(*words, at + 3)
      k = avkSpvWord(*words, at + 4)
      If count <> 5 Or avkSpvIdOk(id) = 0 Or avkSpvIdOk(a) = 0 Or avkSpvIdOk(b) = 0 Or avkSpvIdOk(k) = 0
        ProcedureReturn avkSpvMalformed("a SPIR-V OpDot named an invalid result type, result id or operand id (Anvil code -20001, malformed arithmetic); all five words and every id are required.")
      EndIf
      If spvKind[id] <> #ANVIL_SPV_K_NONE Or (spvKind[b] <> #ANVIL_SPV_K_VALUE And spvKind[b] <> #ANVIL_SPV_K_CONST) Or (spvKind[k] <> #ANVIL_SPV_K_VALUE And spvKind[k] <> #ANVIL_SPV_K_CONST)
        ProcedureReturn avkSpvMalformed("a SPIR-V OpDot redefined an id or used an operand not defined earlier in its block (Anvil code -20001, malformed arithmetic); SSA definitions must dominate every use.")
      EndIf
      If avkSpvIsFloatish(a) = 0 Or avkSpvComponents(a) <> 1 Or avkSpvIsFloatish(spvValueType[b]) = 0 Or avkSpvComponents(spvValueType[b]) < 2 Or avkSpvComponents(spvValueType[b]) > 4 Or spvValueType[b] <> spvValueType[k] Or spvTypeComp[spvValueType[b]] <> a
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V IR walk refused OpDot whose operands are not matching binary32 vec2, vec3 or vec4 values with their scalar component result type (Anvil code -20005, unsupported arithmetic type); mixed widths and conversions are not implicit.")
      EndIf
      spvKind[id]=#ANVIL_SPV_K_VALUE
      spvValueType[id]=a
      spvValueSrc[id]=#ANVIL_SPV_V_DOT
      spvValueA[id]=b
      spvValueB[id]=k
      ProcedureReturn #ANVIL_VK_OK

    Case #SpvOpVectorTimesScalar
      If irMode = 0 : ProcedureReturn avkSpvRefuseOpcode(op) : EndIf
      a = avkSpvWord(*words, at + 1)
      id = avkSpvWord(*words, at + 2)
      b = avkSpvWord(*words, at + 3)
      k = avkSpvWord(*words, at + 4)
      If count <> 5 Or avkSpvIdOk(id) = 0 Or avkSpvIdOk(a) = 0 Or avkSpvIdOk(b) = 0 Or avkSpvIdOk(k) = 0
        ProcedureReturn avkSpvMalformed("a SPIR-V OpVectorTimesScalar named an invalid result type, result id or operand id (Anvil code -20001, malformed arithmetic); all five words and every id are required.")
      EndIf
      If spvKind[id] <> #ANVIL_SPV_K_NONE Or (spvKind[b] <> #ANVIL_SPV_K_VALUE And spvKind[b] <> #ANVIL_SPV_K_CONST) Or (spvKind[k] <> #ANVIL_SPV_K_VALUE And spvKind[k] <> #ANVIL_SPV_K_CONST)
        ProcedureReturn avkSpvMalformed("a SPIR-V OpVectorTimesScalar redefined an id or used an operand not defined earlier in its block (Anvil code -20001, malformed arithmetic); SSA definitions must dominate every use.")
      EndIf
      If avkSpvIsFloatish(a) = 0 Or avkSpvComponents(a) < 2 Or avkSpvComponents(a) > 4 Or spvValueType[b] <> a Or spvValueType[k] <> spvTypeComp[a]
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V IR walk refused OpVectorTimesScalar whose vector operand and result are not the same binary32 vec2, vec3 or vec4 type with a matching scalar multiplier (Anvil code -20005, unsupported arithmetic type); mixed widths and conversions are not implicit.")
      EndIf
      spvKind[id]=#ANVIL_SPV_K_VALUE
      spvValueType[id]=a
      spvValueSrc[id]=#ANVIL_SPV_V_SCALE
      spvValueA[id]=b
      spvValueB[id]=k
      ProcedureReturn #ANVIL_VK_OK

    Case #SpvOpFMul
      If irMode = 0 : ProcedureReturn avkSpvRefuseOpcode(op) : EndIf
      a = avkSpvWord(*words, at + 1)
      id = avkSpvWord(*words, at + 2)
      b = avkSpvWord(*words, at + 3)
      k = avkSpvWord(*words, at + 4)
      If count <> 5 Or avkSpvIdOk(id) = 0 Or avkSpvIdOk(a) = 0 Or avkSpvIdOk(b) = 0 Or avkSpvIdOk(k) = 0
        ProcedureReturn avkSpvMalformed("a SPIR-V OpFMul named an invalid result type, result id or operand id (Anvil code -20001, malformed arithmetic); all five words and every id are required.")
      EndIf
      If spvKind[id] <> #ANVIL_SPV_K_NONE Or (spvKind[b] <> #ANVIL_SPV_K_VALUE And spvKind[b] <> #ANVIL_SPV_K_CONST) Or (spvKind[k] <> #ANVIL_SPV_K_VALUE And spvKind[k] <> #ANVIL_SPV_K_CONST)
        ProcedureReturn avkSpvMalformed("a SPIR-V OpFMul redefined an id or used an operand not defined earlier in its block (Anvil code -20001, malformed arithmetic); SSA definitions must dominate every use.")
      EndIf
      If avkSpvIsFloatish(a) = 0 Or avkSpvComponents(a) < 1 Or avkSpvComponents(a) > 4 Or spvValueType[b] <> a Or spvValueType[k] <> a
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V IR walk refused OpFMul whose result and operands are not the same binary32 scalar or vec2, vec3 or vec4 type (Anvil code -20005, unsupported arithmetic type); mixed widths and conversions are not implicit.")
      EndIf
      spvKind[id]=#ANVIL_SPV_K_VALUE
      spvValueType[id]=a
      spvValueSrc[id]=#ANVIL_SPV_V_FMUL
      spvValueA[id]=b
      spvValueB[id]=k
      ProcedureReturn #ANVIL_VK_OK

    Case #SpvOpStore
      a = avkSpvWord(*words, at + 1)
      b = avkSpvWord(*words, at + 2)
      If avkSpvIdOk(a) = 0 Or avkSpvIdOk(b) = 0
        ProcedureReturn avkSpvMalformed("a SPIR-V OpStore named a pointer or an object outside the module's own bound (Anvil code -20001, malformed module); every id an instruction names must be declared earlier in the module.")
      EndIf
      ; A store into a Location-decorated Output is a varying or the
      ; colour; a store through a chain into a Position member, or into a
      ; Position-decorated variable, is the position. The distinction is
      ; made here and the plan is built from it after the walk.
      If spvKind[a] = #ANVIL_SPV_K_VARIABLE
        If spvTypeStorage[a] <> #SpvStorageClassOutput
          ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused an OpStore into a variable that is not an Output (Anvil code -20005, unsupported store); a shader may write its outputs and nothing else, and an Input and the push-constant block are both read only.")
        EndIf
        If spvDecBuiltIn[a] = #SpvBuiltInPosition
          spvPosVar = a
          spvPosMember = -1
          spvPosValue = b
          ProcedureReturn #ANVIL_VK_OK
        EndIf
        If spvDecBuiltIn[a] <> -1
          ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused an OpStore into a built-in output other than Position (Anvil code -20005, unsupported built-in); PointSize, ClipDistance, CullDistance and FragDepth are not implemented, so a shader that writes one is asking for behaviour this pipeline does not have.")
        EndIf
        If spvDecLocation[a] < 0
          ProcedureReturn avkSpvMalformed("a SPIR-V OpStore wrote an Output variable that carries neither a Location nor a BuiltIn decoration (Anvil code -20001, malformed module); a Vulkan shader interface variable must carry one or the other.")
        EndIf
        ; A Location output: remembered in the plan tables below.
        If spvPlanVaryCount >= #ANVIL_SPV_MAX_VARYINGS
          ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused a shader with more than four Location outputs (Anvil code -20005, too many outputs); four varyings is what the emitted V3D shader record and the VPM layout carry in this slice.")
        EndIf
        spvPlanVaryLoc[spvPlanVaryCount] = spvDecLocation[a]
        spvPlanVaryComp[spvPlanVaryCount] = avkSpvComponents(spvValueType[a])
        spvPlanVarySrc[spvPlanVaryCount] = b
        spvPlanVaryCount = spvPlanVaryCount + 1
        ProcedureReturn #ANVIL_VK_OK
      EndIf
      If spvValueSrc[a] = #ANVIL_SPV_V_CHAIN
        n = spvValueA[a]
        If avkSpvIdOk(n) = 0 Or spvTypeStorage[n] <> #SpvStorageClassOutput
          ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused an OpStore through an access chain into something that is not an Output block (Anvil code -20005, unsupported store); the one chained store this slice lowers is the write to gl_Position inside the gl_PerVertex block.")
        EndIf
        k = spvValueB[a]
        If irMode <> 0 And spvStage = #SpvExecutionModelFragment And spvDecBuiltIn[n] = #SpvBuiltInSampleMask
          If k <> 0 Or spvMaskVar <> 0 Or spvTypeClass[spvValueType[n]] <> #ANVIL_SPV_T_ARRAY Or spvTypeClass[spvValueType[b]] <> #ANVIL_SPV_T_INT
            ProcedureReturn avkSpvRefuse(op, "The SPIR-V front end takes one store of an integer into gl_SampleMask[0] (Anvil code -20005, unsupported built-in).")
          EndIf
          spvMaskVar = n
          ProcedureReturn #ANVIL_VK_OK
        EndIf
        a = spvValueType[n]
        If avkSpvIdOk(a) = 0 Or spvTypeClass[a] <> #ANVIL_SPV_T_STRUCT
          ProcedureReturn avkSpvMalformed("a SPIR-V OpStore used an access chain whose base variable is not a structure (Anvil code -20001, malformed module); a member index only has meaning inside an OpTypeStruct.")
        EndIf
        If k < 0 Or k >= #ANVIL_SPV_MAX_MEMBERS
          ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused an OpStore into a block member past the fourth (Anvil code -20005, unsupported structure); a structure this slice reads has at most four members.")
        EndIf
        If spvMemberBuiltIn[(a * #ANVIL_SPV_MAX_MEMBERS) + k] <> #SpvBuiltInPosition
          ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused an OpStore into a gl_PerVertex member other than Position (Anvil code -20005, unsupported built-in); gl_PointSize, gl_ClipDistance and gl_CullDistance have no hardware behind them in this pipeline.")
        EndIf
        spvPosVar = n
        spvPosMember = k
        spvPosValue = b
        ProcedureReturn #ANVIL_VK_OK
      EndIf
      ProcedureReturn avkSpvMalformed("a SPIR-V OpStore named a pointer that is neither a variable nor an access chain declared earlier in the module (Anvil code -20001, malformed module); the pointer operand of OpStore must be a pointer-valued id the module defines.")

    Case #SpvOpReturn
      ProcedureReturn #ANVIL_VK_OK

    Case #SpvOpReturnValue
      ProcedureReturn avkSpvRefuse(op, "the SPIR-V front end refused the opcode OpReturnValue (Anvil code -20005, unsupported instruction); the entry point of a graphics shader returns void, so a value returned from it has no destination.")

    Case #SpvOpFunctionEnd
      ProcedureReturn #ANVIL_VK_OK

    Default
      ProcedureReturn avkSpvRefuseOpcode(op)
  EndSelect
EndProcedure

; ----------------------------------------------------------------------
;  Register an Input variable as an attribute (vertex) or an incoming
;  varying (fragment). The table is kept in Location order and a repeat
;  is a malformed module, not a silent overwrite.
; ----------------------------------------------------------------------
Procedure.i avkSpvAddInput(id.i)
  Define n.i
  Define comps.i
  n = spvDecLocation[id]
  If n < 0 Or n >= #ANVIL_SPV_MAX_ATTRS
    ProcedureReturn avkSpvRefuse(#SpvOpVariable, "the SPIR-V front end supports input locations zero through three (Anvil code -20005, input location outside the attribute table).")
  EndIf
  If spvPlanAttrVar[n]<>0
    ProcedureReturn avkSpvMalformed("Two shader inputs have the same Location (Anvil code -20001, duplicate input location).")
  EndIf
  comps = avkSpvComponents(spvValueType[id])
  If comps < 1 Or comps > 4
    ProcedureReturn avkSpvRefuse(#SpvOpVariable, "the SPIR-V front end refused an interface variable that is neither a 32-bit float nor a vector of two to four of them (Anvil code -20005, unsupported interface type); every attribute and every varying this emitter moves is binary32.")
  EndIf
  If avkSpvIsFloatish(spvValueType[id]) = 0
    ProcedureReturn avkSpvRefuse(#SpvOpVariable, "the SPIR-V front end refused an interface variable whose component type is not a 32-bit float (Anvil code -20005, unsupported interface type); integer and boolean attributes and varyings are not lowered by this slice.")
  EndIf
  spvPlanAttrLoc[n] = spvDecLocation[id]
  spvPlanAttrComp[n] = comps
  spvPlanAttrVar[n] = id
  spvPlanAttrCount = spvPlanAttrCount + 1
  ProcedureReturn #ANVIL_VK_OK
EndProcedure

; The attribute index whose variable this value is a whole load of, or
; -1. Both a direct OpLoad and an OpCompositeExtract of one are followed.
Procedure.i avkSpvAttrOfValue(v.i)
  Define k.i
  Define src.i
  If avkSpvIdOk(v) = 0 : ProcedureReturn -1 : EndIf
  If spvValueSrc[v] <> #ANVIL_SPV_V_INPUT : ProcedureReturn -1 : EndIf
  src = spvValueA[v]
  k = 0
  While k < spvPlanAttrCount
    If spvPlanAttrVar[k] = src : ProcedureReturn k : EndIf
    k = k + 1
  Wend
  ProcedureReturn -1
EndProcedure

; Every Location output of a vertex shader must be a WHOLE load of one
; input. A varying built out of pieces would need the emitter to hold an
; expression, and it does not hold one.
Procedure.i avkSpvCheckVertexVaryings()
  Define k.i
  Define a.i
  k = 0
  While k < spvPlanVaryCount
    a = avkSpvAttrOfValue(spvPlanVarySrc[k])
    If a < 0
      ProcedureReturn avkSpvRefuse(#SpvOpStore, "the SPIR-V front end refused a vertex shader whose Location output is not a whole load of one input (Anvil code -20005, unsupported varying); a varying is passed through here, not computed, so write it as a plain assignment from one attribute.")
    EndIf
    If spvPlanAttrComp[a] <> spvPlanVaryComp[k]
      ProcedureReturn avkSpvMalformed("a SPIR-V vertex module stores a value of one width into an output of another (Anvil code -20001, malformed module); the type of the object stored must match the pointee type of the variable it is stored into.")
    EndIf
    spvPlanVarySrc[k] = a
    k = k + 1
  Wend
  ProcedureReturn #ANVIL_VK_OK
EndProcedure

; ----------------------------------------------------------------------
;  THE VERTEX PLAN.
;
;  Position must be four components built from input components,
;  a zero z and a one w. That is not a shortcut taken to save work: this
;  pipeline has no depth buffer and no perspective divide worth the name,
;  so a shader that asks for another z or another w would be asking for
;  behaviour the render pass does not have, and a front end that accepted
;  it would be promising something the picture would not show.
; ----------------------------------------------------------------------
; The typed vertex backend accepts a bounded binary32 scalar expression
; graph over attribute components and exact zero/one constants. Validate the
; same shape here so public pipeline creation does not promise more than the
; backend can emit.
Procedure.i avkSpvVertexScalarGraph(x.i, y.i)
  Define sp.i = 0
  Define id.i
  Define src.i
  Define attr.i
  Define firstAttr.i = -1
  Define sawArithmetic.i = 0
  Dim pending.i[512]
  Dim seen.i[#ANVIL_SPV_MAX_ID + 1]
  pending[sp] = x : sp = sp + 1
  pending[sp] = y : sp = sp + 1
  While sp > 0
    sp = sp - 1 : id = pending[sp]
    If avkSpvIdOk(id) = 0 : ProcedureReturn -1 : EndIf
    If seen[id] <> 0 : Continue : EndIf
    If spvValueType[id] = 0 Or avkSpvComponents(spvValueType[id]) <> 1 Or avkSpvIsFloatish(spvValueType[id]) = 0
      ProcedureReturn -1
    EndIf
    Select spvValueSrc[id]
      Case #ANVIL_SPV_V_CONST
        If spvConstWord[id] <> 0 And spvConstWord[id] <> $3F800000 : ProcedureReturn -1 : EndIf
      Case #ANVIL_SPV_V_INPUT
        attr = avkSpvAttrOfValue(id)
        If attr < 0 : ProcedureReturn -1 : EndIf
        If spvPlanAttrComp[attr] <> 1 : ProcedureReturn -1 : EndIf
        If firstAttr < 0 : firstAttr = attr : EndIf
      Case #ANVIL_SPV_V_EXTRACT
        src = spvValueA[id] : attr = avkSpvAttrOfValue(src)
        If attr < 0 Or spvPlanAttrComp[attr] < 2 Or spvPlanAttrComp[attr] > 4 Or spvValueB[id] < 0 Or spvValueB[id] >= spvPlanAttrComp[attr]
          ProcedureReturn -1
        EndIf
        If firstAttr < 0 : firstAttr = attr : EndIf
      Case #ANVIL_SPV_V_S_TO_F
        src = spvValueA[id]
        If spvValueSrc[src] <> #ANVIL_SPV_V_INPUT Or spvDecBuiltIn[spvValueA[src]] <> #SpvBuiltInVertexIndex
          ProcedureReturn -1
        EndIf
        sawArithmetic = 1
      Case #ANVIL_SPV_V_FADD
        sawArithmetic = 1
        If sp > 509 : ProcedureReturn -1 : EndIf
        pending[sp] = spvValueA[id] : sp = sp + 1
        pending[sp] = spvValueB[id] : sp = sp + 1
      Case #ANVIL_SPV_V_FSUB
        sawArithmetic = 1
        If sp > 509 : ProcedureReturn -1 : EndIf
        pending[sp] = spvValueA[id] : sp = sp + 1
        pending[sp] = spvValueB[id] : sp = sp + 1
      Case #ANVIL_SPV_V_FMUL
        sawArithmetic = 1
        If sp > 509 : ProcedureReturn -1 : EndIf
        pending[sp] = spvValueA[id] : sp = sp + 1
        pending[sp] = spvValueB[id] : sp = sp + 1
      Default
        ProcedureReturn -1
    EndSelect
    seen[id] = 1
  Wend
  If sawArithmetic = 0 : ProcedureReturn -1 : EndIf
  ProcedureReturn firstAttr
EndProcedure

Procedure.i avkSpvBuildVertexPlan()
  Define v.i
  Define n.i
  Define k.i
  Define c0.i
  Define c1.i
  Define c2.i
  Define c3.i
  Define a0.i
  Define a1.i
  Define a2.i
  Define a3.i

  If spvPosVar = 0
    ProcedureReturn avkSpvMalformed("a SPIR-V vertex module never writes gl_Position (Anvil code -20001, incomplete vertex shader); a vertex shader must store a four-component clip position into the Position built-in, or nothing can be rasterised.")
  EndIf
  v = spvPosValue
  If avkSpvIdOk(v) = 0
    ProcedureReturn avkSpvMalformed("a SPIR-V vertex module stored an undeclared id into gl_Position (Anvil code -20001, malformed module); the object operand of OpStore must be a value the module defines.")
  EndIf
  If spvValueSrc[v] = #ANVIL_SPV_V_INPUT
    ; gl_Position = a whole vec4 input.
    k = avkSpvAttrOfValue(v)
    If k < 0
      ProcedureReturn avkSpvMalformed("a SPIR-V vertex module stored a load of a variable that is not one of its declared Location inputs into gl_Position (Anvil code -20001, malformed module); an interface variable must be listed in the entry point's interface.")
    EndIf
    If spvPlanAttrComp[k] <> 4
      ProcedureReturn avkSpvRefuse(#SpvOpStore, "the SPIR-V front end refused a vertex shader that writes gl_Position from an input of other than four components (Anvil code -20005, unsupported position); either supply a four-component clip position, or build one with OpCompositeConstruct from two components, the constant 0.0 and the constant 1.0.")
    EndIf
    spvPlanPosAttr = k
    ProcedureReturn avkSpvCheckVertexVaryings()
  EndIf
  If spvValueSrc[v] <> #ANVIL_SPV_V_COMPOSITE
    ProcedureReturn avkSpvRefuse(#SpvOpStore, "the SPIR-V front end refused a vertex shader whose gl_Position is neither a whole input load nor an OpCompositeConstruct (Anvil code -20005, unsupported position); this slice moves a position, it does not compute one, so a transformed position cannot be lowered.")
  EndIf
  n = spvValueB[v]
  If n <> 4
    ProcedureReturn avkSpvMalformed("a SPIR-V vertex module built gl_Position from other than four components (Anvil code -20001, malformed module); the Position built-in is a four-component vector.")
  EndIf
  c0 = spvComposite[(v * 4) + 0]
  c1 = spvComposite[(v * 4) + 1]
  c2 = spvComposite[(v * 4) + 2]
  c3 = spvComposite[(v * 4) + 3]
  If avkSpvIdOk(c0) = 0 Or avkSpvIdOk(c1) = 0 Or avkSpvIdOk(c2) = 0 Or avkSpvIdOk(c3) = 0
    ProcedureReturn avkSpvMalformed("a SPIR-V vertex module built gl_Position from an undeclared id (Anvil code -20001, malformed module); every operand of OpCompositeConstruct must be a value the module defines.")
  EndIf
  If spvKind[c2] <> #ANVIL_SPV_K_CONST Or (spvConstWord[c2] <> 0 And spvConstWord[c2] <> $3F800000)
    ProcedureReturn avkSpvRefuse(#SpvOpStore,"A constructed vertex position requires a supported float depth of zero or one.")
  EndIf
  If spvKind[c3] <> #ANVIL_SPV_K_CONST Or spvConstWord[c3] <> $3F800000
    ProcedureReturn avkSpvRefuse(#SpvOpStore, "the SPIR-V front end refused a vertex shader whose gl_Position.w is not the constant 1.0 (Anvil code -20005, unsupported position); this slice emits no perspective divide, so a w other than one would change the picture in a way the emitted shader would not carry out.")
  EndIf
  ; Preserve the existing direct and scaled forms, then admit the bounded
  ; scalar graph handled by the typed vertex backend.
  k = avkSpvVertexScalarGraph(c0, c1)
  If k >= 0
    spvPlanPosAttr = k
    ProcedureReturn avkSpvCheckVertexVaryings()
  EndIf

  ; Retain the older diagnostic for unsupported scaled expressions.
  If spvValueSrc[c0] = #ANVIL_SPV_V_FMUL And spvValueSrc[c1] = #ANVIL_SPV_V_FMUL
    a0 = spvValueA[c0] : a1 = spvValueA[c1]
    a2 = spvValueB[c0] : a3 = spvValueB[c1]
    If spvValueSrc[a0] <> #ANVIL_SPV_V_EXTRACT Or spvValueSrc[a1] <> #ANVIL_SPV_V_EXTRACT Or spvValueSrc[a2] <> #ANVIL_SPV_V_EXTRACT Or spvValueSrc[a3] <> #ANVIL_SPV_V_EXTRACT
      ProcedureReturn avkSpvRefuse(#SpvOpStore, "the SPIR-V front end refused a scaled position whose factors are not direct vertex-input components (Anvil code -20005, unsupported position arithmetic).")
    EndIf
    If spvValueB[a0] <> 0 Or spvValueB[a1] <> 1 Or spvValueB[a2] <> 0 Or spvValueB[a3] <> 1
      ProcedureReturn avkSpvRefuse(#SpvOpStore, "the SPIR-V front end refused a scaled position whose XY input components are swizzled (Anvil code -20005, unsupported position arithmetic).")
    EndIf
    a0 = avkSpvAttrOfValue(spvValueA[a0]) : a1 = avkSpvAttrOfValue(spvValueA[a1])
    a2 = avkSpvAttrOfValue(spvValueA[a2]) : a3 = avkSpvAttrOfValue(spvValueA[a3])
    If a0 < 0 Or a2 < 0 Or a0 <> a1 Or a2 <> a3 Or a0 = a2 Or spvPlanAttrComp[a0] <> 2 Or spvPlanAttrComp[a2] <> 2
      ProcedureReturn avkSpvRefuse(#SpvOpStore, "the SPIR-V front end requires distinct vec2 position and scale inputs for its bounded GPU XY multiply (Anvil code -20005, unsupported position arithmetic).")
    EndIf
    spvPlanPosAttr = a0
    ProcedureReturn avkSpvCheckVertexVaryings()
  EndIf
  If spvValueSrc[c0] <> #ANVIL_SPV_V_EXTRACT Or spvValueSrc[c1] <> #ANVIL_SPV_V_EXTRACT
    ProcedureReturn avkSpvRefuse(#SpvOpStore, "the SPIR-V front end refused a vertex shader whose gl_Position.x or .y is not one component taken out of an input (Anvil code -20005, unsupported position); write gl_Position as vec4(inPosition.x, inPosition.y, 0.0, 1.0) over a two-component clip-space attribute.")
  EndIf
  If spvValueB[c0] <> 0 Or spvValueB[c1] <> 1
    ProcedureReturn avkSpvRefuse(#SpvOpStore, "the SPIR-V front end refused a vertex shader that puts components other than x and y, in that order, into gl_Position.xy (Anvil code -20005, unsupported position); a swizzle is not lowered by this slice.")
  EndIf
  a0 = avkSpvAttrOfValue(spvValueA[c0])
  a1 = avkSpvAttrOfValue(spvValueA[c1])
  If a0 < 0 Or a1 < 0 Or a0 <> a1
    ProcedureReturn avkSpvRefuse(#SpvOpStore, "the SPIR-V front end refused a vertex shader whose gl_Position.x and .y do not come from the same input attribute (Anvil code -20005, unsupported position); one attribute carries the whole clip position in this slice.")
  EndIf
  spvPlanPosAttr = a0
  ProcedureReturn avkSpvCheckVertexVaryings()
EndProcedure

; ----------------------------------------------------------------------
;  THE UNIFORM BLOCK, checked when a fragment shader actually reads one.
;
;  The specification's rules for a Vulkan uniform buffer are that the
;  variable is in the Uniform storage class, its type is a structure
;  decorated Block, and it carries DescriptorSet and Binding. All four
;  are required here and each is refused separately, because "your
;  uniform block is wrong" sends a reader nowhere.
;
;  BufferBlock is the storage-buffer spelling and is refused where the
;  decoration is read, so a module that used the pre-1.3 storage-buffer
;  form never reaches this procedure.
; ----------------------------------------------------------------------
Procedure.i avkSpvCheckUniformBlock(irMode.i)
  Define t.i
  Define m.i
  If spvUniformVar = 0
    ProcedureReturn avkSpvMalformed("a SPIR-V fragment module reads a uniform block it never declared (Anvil code -20001, malformed module); the pointer an OpAccessChain walks must name a variable the module defines.")
  EndIf
  t = spvValueType[spvUniformVar]
  If avkSpvIdOk(t) = 0 Or spvTypeClass[t] <> #ANVIL_SPV_T_STRUCT
    ProcedureReturn avkSpvRefuse(#SpvOpVariable, "the SPIR-V front end refused a Uniform-storage variable whose type is not an OpTypeStruct (Anvil code -20005, unsupported uniform block); a Vulkan uniform buffer is a structure, and a bare vector or scalar in the Uniform class has no offset layout for a descriptor to point at.")
  EndIf
  If spvDecBlock[t] = 0
    ProcedureReturn avkSpvRefuse(#SpvOpVariable, "the SPIR-V front end refused a Uniform-storage structure that is not decorated Block (Anvil code -20005, unsupported uniform block); the Vulkan environment requires the Block decoration on the type of a uniform buffer variable, and without it the module is asking for something this implementation cannot bind.")
  EndIf
  If spvDecSet[spvUniformVar]<0 Or spvDecSet[spvUniformVar]>=#ANVIL_VK_MAX_BOUND_SETS Or (irMode=0 And spvDecSet[spvUniformVar]<>0)
    ProcedureReturn avkSpvRefuse(#SpvOpVariable,"The uniform block's descriptor set is outside the supported range.")
  EndIf
  If spvDecBinding[spvUniformVar] < 0 Or spvDecBinding[spvUniformVar] >= #ANVIL_VK_MAX_SET_BINDINGS
    ProcedureReturn avkSpvRefuse(#SpvOpVariable, "the SPIR-V front end refused a Uniform-storage variable at a Binding this implementation's descriptor set layout cannot hold (Anvil code -20005, unsupported binding number); the bindings of one set are numbered 0 and 1 here.")
  EndIf
  If irMode=0
    m=spvStructMember[t*#ANVIL_SPV_MAX_MEMBERS]
    If avkSpvIdOk(m)=0 Or avkSpvIsFloatish(m)=0 Or avkSpvComponents(m)<>4
      ProcedureReturn avkSpvRefuse(#SpvOpVariable,"The legacy fragment path requires a vec4 uniform at member zero.")
    EndIf
  EndIf
  spvUniformSet = spvDecSet[spvUniformVar]
  spvUniformBinding = spvDecBinding[spvUniformVar]
  ProcedureReturn #ANVIL_VK_OK
EndProcedure

; ----------------------------------------------------------------------
;  THE FRAGMENT PLAN. One output at Location 0, four components.
; ----------------------------------------------------------------------
Procedure.i avkSpvBuildFragmentPlan()
  Define v.i
  Define k.i
  Define src.i

  If spvPosVar <> 0
    ProcedureReturn avkSpvRefuse(#SpvOpStore, "the SPIR-V front end refused a fragment shader that writes a built-in output (Anvil code -20005, unsupported built-in); a fragment shader in this slice writes exactly one Location output and nothing else.")
  EndIf
  If spvPlanVaryCount <> 1
    ProcedureReturn avkSpvRefuse(#SpvOpStore, "the SPIR-V front end refused a fragment shader that does not write exactly one Location output (Anvil code -20005, unsupported fragment interface); there is one render target in this render pass, so a shader must write Location 0 and only Location 0.")
  EndIf
  If spvPlanVaryLoc[0] <> 0
    ProcedureReturn avkSpvRefuse(#SpvOpStore, "the SPIR-V front end refused a fragment shader whose one output is not at Location 0 (Anvil code -20005, unsupported fragment interface); the single colour attachment of this render pass is Location 0.")
  EndIf
  If spvPlanVaryComp[0] <> 4
    ProcedureReturn avkSpvRefuse(#SpvOpStore, "the SPIR-V front end refused a fragment shader whose output is not four components (Anvil code -20005, unsupported fragment interface); the render target is VK_FORMAT_B8G8R8A8_UNORM, so the shader must produce red, green, blue and alpha.")
  EndIf
  v = spvPlanVarySrc[0]
  If avkSpvIdOk(v) = 0
    ProcedureReturn avkSpvMalformed("a SPIR-V fragment module stored an undeclared id into its colour output (Anvil code -20001, malformed module); the object operand of OpStore must be a value the module defines.")
  EndIf
  src = spvValueSrc[v]
  If src = #ANVIL_SPV_V_INPUT
    k = avkSpvAttrOfValue(v)
    If k < 0
      ProcedureReturn avkSpvMalformed("a SPIR-V fragment module wrote its colour from a variable that is not one of its declared Location inputs (Anvil code -20001, malformed module); an interface variable must be listed in the entry point's interface.")
    EndIf
    If spvPlanAttrComp[k] <> 4
      ProcedureReturn avkSpvRefuse(#SpvOpStore, "the SPIR-V front end refused a fragment shader that writes its four-component colour from an input of fewer components (Anvil code -20005, unsupported fragment interface); the interpolated colour varying must itself be four components.")
    EndIf
    spvPlanColourSrc = #ANVIL_SPV_COLOUR_VARYING
    spvPlanColourIdx = k
    ProcedureReturn #ANVIL_VK_OK
  EndIf
  If src = #ANVIL_SPV_V_PUSH
    If spvValueA[v] <> 0
      ProcedureReturn avkSpvRefuse(#SpvOpStore, "the SPIR-V front end refused a fragment shader that reads a push-constant member other than the first (Anvil code -20005, unsupported push constant); the push-constant block this slice supplies is one four-component colour at offset zero.")
    EndIf
    spvPlanColourSrc = #ANVIL_SPV_COLOUR_PUSH
    spvPlanColourIdx = 0
    ProcedureReturn #ANVIL_VK_OK
  EndIf
  If src = #ANVIL_SPV_V_UNIFORM
    If spvValueA[v] <> 0
      ProcedureReturn avkSpvRefuse(#SpvOpStore, "the SPIR-V front end refused a fragment shader that reads a uniform-block member other than the first (Anvil code -20005, unsupported uniform block); the block a descriptor supplies here is one four-component colour at offset zero, and a second member would be read from bytes the descriptor's range does not promise.")
    EndIf
    spvPlanColourSrc = #ANVIL_SPV_COLOUR_UNIFORM
    spvPlanColourIdx = 0
    ProcedureReturn avkSpvCheckUniformBlock(0)
  EndIf
  If src = #ANVIL_SPV_V_CONST
    spvPlanColourSrc = #ANVIL_SPV_COLOUR_CONST
    spvPlanColourIdx = 0
    k = 0
    While k < 4
      spvPlanConst[k] = spvComposite[(v * 4) + k]
      k = k + 1
    Wend
    ProcedureReturn #ANVIL_VK_OK
  EndIf
  If src = #ANVIL_SPV_V_IMAGE_SAMPLE
    k = avkSpvAttrOfValue(spvValueB[v])
    If k < 0 Or spvPlanAttrComp[k] <> 2
      ProcedureReturn avkSpvRefuse(#SpvOpImageSampleImplicitLod, "the SPIR-V front end refused a texture sample whose coordinate is not one declared vec2 fragment input (Anvil code -20005, unsupported texture coordinate); location input and sample operand must name the same whole loaded value.")
    EndIf
    If spvDecSet[spvSampleVar] <> 0
      ProcedureReturn avkSpvRefuse(#SpvOpVariable, "the SPIR-V front end refused a sampled image at a DescriptorSet other than zero (Anvil code -20005, unsupported descriptor set); one set is bound in this tranche and its index is zero.")
    EndIf
    If spvDecBinding[spvSampleVar] < 0 Or spvDecBinding[spvSampleVar] >= #ANVIL_VK_MAX_SET_BINDINGS
      ProcedureReturn avkSpvRefuse(#SpvOpVariable, "the SPIR-V front end refused a sampled image at a Binding this descriptor set cannot hold (Anvil code -20005, unsupported binding number); the binding must fit the bounded set layout.")
    EndIf
    spvPlanColourSrc = #ANVIL_SPV_COLOUR_SAMPLED
    spvPlanColourIdx = k
    spvPlanSampleCoord = k
    spvSampleSet = spvDecSet[spvSampleVar]
    spvSampleBinding = spvDecBinding[spvSampleVar]
    ProcedureReturn #ANVIL_VK_OK
  EndIf
  ProcedureReturn avkSpvRefuse(#SpvOpStore, "the SPIR-V front end refused a fragment shader whose colour is not an interpolated input, a push-constant member, a uniform-block member, a combined-image sample or a constant (Anvil code -20005, unsupported fragment shader); every other computation remains outside this bounded lowering.")
EndProcedure

; ----------------------------------------------------------------------
;  AnvilVkSpirvWalk - the whole module, front to back.
;
;  The caller has already checked that `bytes` is a multiple of four and
;  not zero; everything else about the module is checked here.
; ----------------------------------------------------------------------
Declare.i avkSpvRetain(*words, at.i, count.i, op.i)

; Accept a terminal structured selection when each arm writes the same output.
; A plain shader Input load has no side effects and may execute in both arms.
; Other reads, memory operands, extra stores and escaping values need real CFG
; lowering. Keep every source instruction in the public record and word stream.
Procedure.i avkSpvExact(*code,words.i,at.i,op.i,count.i)
  If at<0 Or at+count>words : ProcedureReturn 0 : EndIf
  ProcedureReturn Bool(avkSpvWord(*code,at)=((count<<16)|op))
EndProcedure

Procedure.i avkSpvKeepControl(*code,at.i,count.i,op.i)
  Protected rc.i=avkSpvRetain(*code,at,count,op)
  If rc=0
    spvRecords[spvRecordCount-1]\section=#ANVIL_SPV_REC_CONTROL
    spvInstructions=spvInstructions+1
  EndIf
  ProcedureReturn rc
EndProcedure

Procedure.i avkSpvPhiEdge(*code,at.i,wc.i,op.i)
  Protected rc.i=avkSpvKeepControl(*code,at,wc,op)
  If rc=0 : spvRecords[spvRecordCount-1]\section=#ANVIL_SPV_REC_PHI_EDGE : EndIf
  ProcedureReturn rc
EndProcedure

; Flatten one pure conditional arm followed by a two-predecessor Boolean phi.
; Input reads and scalar ALU in that arm can execute speculatively on every lane.
Procedure.i avkSpvShortCircuit(*code,words.i,start.i,*header)
  Protected at.i=start+3, merge.i,yes.i,no.i,arm.i,cond.i,op.i,wc.i,rc.i
  Protected body.i,stop.i,id.i,typeId.i,source.i,v0.i,p0.i,v1.i,p1.i,headerValue.i
  If avkSpvExact(*code,words,start,#SpvOpSelectionMerge,3)=0 : ProcedureReturn 0 : EndIf
  If avkSpvExact(*code,words,at,#SpvOpBranchConditional,4)=0 : ProcedureReturn 0 : EndIf
  merge=avkSpvWord(*code,start+1) : cond=avkSpvWord(*code,at+1)
  yes=avkSpvWord(*code,at+2) : no=avkSpvWord(*code,at+3)
  If yes<>merge And no<>merge : ProcedureReturn 0 : EndIf
  arm=yes : If yes=merge : arm=no : EndIf
  If avkSpvIdOk(merge)=0 Or avkSpvIdOk(arm)=0 Or avkSpvIdOk(cond)=0 Or arm=merge : ProcedureReturn avkSpvRefuseOpcode(#SpvOpBranchConditional) : EndIf
  If spvKind[cond]<>#ANVIL_SPV_K_VALUE And spvKind[cond]<>#ANVIL_SPV_K_CONST : ProcedureReturn avkSpvRefuseOpcode(#SpvOpBranchConditional) : EndIf
  If spvKind[arm]<>#ANVIL_SPV_K_NONE Or spvKind[merge]<>#ANVIL_SPV_K_NONE Or avkSpvBoolLanes(spvValueType[cond])<>1 Or avkSpvWord(*code,start+2)<>0 : ProcedureReturn avkSpvRefuseOpcode(#SpvOpBranchConditional) : EndIf
  rc=avkSpvPhiEdge(*code,start,3,#SpvOpSelectionMerge) : If rc<>0 : ProcedureReturn rc : EndIf
  rc=avkSpvPhiEdge(*code,at,4,#SpvOpBranchConditional) : If rc<>0 : ProcedureReturn rc : EndIf
  at=at+4
  If avkSpvExact(*code,words,at,#SpvOpLabel,2)=0 : ProcedureReturn avkSpvRefuseOpcode(#SpvOpLabel) : EndIf
  If avkSpvWord(*code,at+1)<>arm : ProcedureReturn avkSpvRefuseOpcode(#SpvOpLabel) : EndIf
  spvKind[arm]=#ANVIL_SPV_K_LABEL : spvKind[merge]=#ANVIL_SPV_K_LABEL
  rc=avkSpvPhiEdge(*code,at,2,#SpvOpLabel) : If rc<>0 : ProcedureReturn rc : EndIf
  at=at+2 : body=at
  While at<words And avkSpvExact(*code,words,at,#SpvOpBranch,2)=0
    op=avkSpvWord(*code,at) & $FFFF : wc=avkSpvWord(*code,at)>>16
    If wc<4 Or at+wc>words : ProcedureReturn avkSpvRefuseOpcode(op) : EndIf
    id=avkSpvWord(*code,at+2) : source=avkSpvWord(*code,at+3)
    typeId=avkSpvWord(*code,at+1)
    If avkSpvIdOk(id)=0 Or avkSpvIdOk(typeId)=0 Or avkSpvIdOk(source)=0 : ProcedureReturn avkSpvRefuseOpcode(op) : EndIf
    If spvKind[typeId]<>#ANVIL_SPV_K_TYPE : ProcedureReturn avkSpvRefuseOpcode(op) : EndIf
    If spvKind[id]<>#ANVIL_SPV_K_NONE : ProcedureReturn avkSpvRefuseOpcode(op) : EndIf
    Select op
      Case #SpvOpAccessChain
        If wc<>5 Or spvKind[source]<>#ANVIL_SPV_K_VARIABLE Or spvTypeStorage[source]<>#SpvStorageClassInput : ProcedureReturn avkSpvRefuseOpcode(op) : EndIf
      Case #SpvOpLoad
        If wc<>4 : ProcedureReturn avkSpvRefuseOpcode(op) : EndIf
        If spvValueSrc[source]=#ANVIL_SPV_V_CHAIN : source=spvValueA[source] : EndIf
        If spvKind[source]<>#ANVIL_SPV_K_VARIABLE Or spvTypeStorage[source]<>#SpvStorageClassInput : ProcedureReturn avkSpvRefuseOpcode(op) : EndIf
      Case #SpvOpConvertFToS
        If wc<>4 : ProcedureReturn avkSpvRefuseOpcode(op) : EndIf
      Default
        If avkSpvLogicalOp(op)=0 : ProcedureReturn avkSpvRefuseOpcode(op) : EndIf
    EndSelect
    rc=avkSpvDecl(*code,at,wc,op,1) : If rc<>0 : ProcedureReturn rc : EndIf
    rc=avkSpvRetain(*code,at,wc,op) : If rc<>0 : ProcedureReturn rc : EndIf
    at=at+wc : spvInstructions=spvInstructions+1
  Wend
  stop=at
  If avkSpvExact(*code,words,at,#SpvOpBranch,2)=0 : ProcedureReturn avkSpvRefuseOpcode(#SpvOpBranch) : EndIf
  If avkSpvWord(*code,at+1)<>merge : ProcedureReturn avkSpvRefuseOpcode(#SpvOpBranch) : EndIf
  rc=avkSpvPhiEdge(*code,at,2,#SpvOpBranch) : If rc<>0 : ProcedureReturn rc : EndIf
  at=at+2
  If avkSpvExact(*code,words,at,#SpvOpLabel,2)=0 : ProcedureReturn avkSpvRefuseOpcode(#SpvOpLabel) : EndIf
  If avkSpvWord(*code,at+1)<>merge : ProcedureReturn avkSpvRefuseOpcode(#SpvOpLabel) : EndIf
  rc=avkSpvPhiEdge(*code,at,2,#SpvOpLabel) : If rc<>0 : ProcedureReturn rc : EndIf
  at=at+2
  If avkSpvExact(*code,words,at,#SpvOpPhi,7)=0 : ProcedureReturn avkSpvRefuseOpcode(#SpvOpPhi) : EndIf
  typeId=avkSpvWord(*code,at+1) : id=avkSpvWord(*code,at+2)
  v0=avkSpvWord(*code,at+3) : p0=avkSpvWord(*code,at+4)
  v1=avkSpvWord(*code,at+5) : p1=avkSpvWord(*code,at+6)
  If avkSpvIdOk(id)=0 Or avkSpvIdOk(typeId)=0 Or avkSpvIdOk(v0)=0 Or avkSpvIdOk(v1)=0 : ProcedureReturn avkSpvRefuseOpcode(#SpvOpPhi) : EndIf
  If (spvKind[v0]<>#ANVIL_SPV_K_VALUE And spvKind[v0]<>#ANVIL_SPV_K_CONST) Or (spvKind[v1]<>#ANVIL_SPV_K_VALUE And spvKind[v1]<>#ANVIL_SPV_K_CONST) : ProcedureReturn avkSpvRefuseOpcode(#SpvOpPhi) : EndIf
  If spvKind[id]<>#ANVIL_SPV_K_NONE Or avkSpvBoolLanes(typeId)<>1 Or spvValueType[v0]<>typeId Or spvValueType[v1]<>typeId : ProcedureReturn avkSpvRefuseOpcode(#SpvOpPhi) : EndIf
  If p0=PeekI(*header) And p1=arm
    headerValue=v0
  ElseIf p1=PeekI(*header) And p0=arm
    headerValue=v1
  Else
    ProcedureReturn avkSpvRefuseOpcode(#SpvOpPhi)
  EndIf
  While body<stop
    source=avkSpvWord(*code,body+2)
    If source=headerValue : ProcedureReturn avkSpvRefuseOpcode(#SpvOpPhi) : EndIf
    spvKind[source]=#ANVIL_SPV_K_ARM_LOCAL : spvValueType[source]=0 : spvValueSrc[source]=0
    body=body+(avkSpvWord(*code,body)>>16)
  Wend
  spvKind[id]=#ANVIL_SPV_K_VALUE : spvValueType[id]=typeId : spvValueSrc[id]=#ANVIL_SPV_V_LOGICAL
  rc=avkSpvPhiEdge(*code,at,7,#SpvOpPhi) : If rc<>0 : ProcedureReturn rc : EndIf
  PokeI(*header,merge)
  ProcedureReturn at+7
EndProcedure

Procedure.i avkSpvOutputSelection(*code,words.i,start.i)
  Protected at.i=start,merge.i,yes.i,no.i,condition.i,arm.i,label.i,firstLabel.i
  Protected dest.i,value.i,output.i,firstLoad.i,loadId.i,pointer.i,wc.i=4,rc.i
  If avkSpvExact(*code,words,at,#SpvOpSelectionMerge,3)=0 : ProcedureReturn avkSpvRefuseOpcode(#SpvOpSelectionMerge) : EndIf
  merge=avkSpvWord(*code,at+1)
  If avkSpvIdOk(merge)=0 Or avkSpvWord(*code,at+2)>2 : ProcedureReturn avkSpvRefuseOpcode(#SpvOpSelectionMerge) : EndIf
  rc=avkSpvKeepControl(*code,at,3,#SpvOpSelectionMerge) : If rc<>0 : ProcedureReturn rc : EndIf
  at=at+3
  If avkSpvExact(*code,words,at,#SpvOpBranchConditional,wc)=0
    wc=6
    If avkSpvExact(*code,words,at,#SpvOpBranchConditional,wc)=0 : ProcedureReturn avkSpvRefuseOpcode(#SpvOpBranchConditional) : EndIf
  EndIf
  condition=avkSpvWord(*code,at+1) : yes=avkSpvWord(*code,at+2) : no=avkSpvWord(*code,at+3)
  If avkSpvIdOk(condition)=0 Or avkSpvIdOk(yes)=0 Or avkSpvIdOk(no)=0 : ProcedureReturn avkSpvRefuseOpcode(#SpvOpBranchConditional) : EndIf
  If spvKind[condition]<>#ANVIL_SPV_K_CONST And spvKind[condition]<>#ANVIL_SPV_K_VALUE : ProcedureReturn avkSpvRefuseOpcode(#SpvOpBranchConditional) : EndIf
  If avkSpvBoolLanes(spvValueType[condition])<>1 Or yes=no Or yes=merge Or no=merge : ProcedureReturn avkSpvRefuseOpcode(#SpvOpBranchConditional) : EndIf
  rc=avkSpvKeepControl(*code,at,wc,#SpvOpBranchConditional) : If rc<>0 : ProcedureReturn rc : EndIf
  at=at+wc
  For arm=0 To 1
    If avkSpvExact(*code,words,at,#SpvOpLabel,2)=0 : ProcedureReturn avkSpvRefuseOpcode(#SpvOpLabel) : EndIf
    label=avkSpvWord(*code,at+1)
    If label<>yes And label<>no : ProcedureReturn avkSpvRefuseOpcode(#SpvOpLabel) : EndIf
    If label=firstLabel Or spvKind[label]<>#ANVIL_SPV_K_NONE : ProcedureReturn avkSpvRefuseOpcode(#SpvOpLabel) : EndIf
    If arm=0 : firstLabel=label : EndIf
    spvKind[label]=#ANVIL_SPV_K_LABEL
    rc=avkSpvKeepControl(*code,at,2,#SpvOpLabel) : If rc<>0 : ProcedureReturn rc : EndIf
    at=at+2
    If avkSpvExact(*code,words,at,#SpvOpLoad,4)
      loadId=avkSpvWord(*code,at+2) : pointer=avkSpvWord(*code,at+3)
      If avkSpvIdOk(loadId)=0 Or avkSpvIdOk(pointer)=0 : ProcedureReturn avkSpvRefuseOpcode(#SpvOpLoad) : EndIf
      If spvKind[loadId]<>#ANVIL_SPV_K_NONE Or spvKind[pointer]<>#ANVIL_SPV_K_VARIABLE Or spvTypeStorage[pointer]<>#SpvStorageClassInput Or spvValueType[pointer]<>avkSpvWord(*code,at+1) : ProcedureReturn avkSpvRefuseOpcode(#SpvOpLoad) : EndIf
      rc=avkSpvDecl(*code,at,4,#SpvOpLoad,1) : If rc<>0 : ProcedureReturn rc : EndIf
      rc=avkSpvRetain(*code,at,4,#SpvOpLoad) : If rc<>0 : ProcedureReturn rc : EndIf
      If arm=0 : firstLoad=loadId : EndIf
      spvInstructions=spvInstructions+1 : at=at+4
    EndIf
    If avkSpvExact(*code,words,at,#SpvOpStore,3)=0 : ProcedureReturn avkSpvRefuseOpcode(#SpvOpStore) : EndIf
    dest=avkSpvWord(*code,at+1) : value=avkSpvWord(*code,at+2)
    If avkSpvIdOk(dest)=0 Or avkSpvIdOk(value)=0 : ProcedureReturn avkSpvRefuseOpcode(#SpvOpStore) : EndIf
    If spvKind[dest]<>#ANVIL_SPV_K_VARIABLE Or spvTypeStorage[dest]<>#SpvStorageClassOutput Or spvDecLocation[dest]<0 Or spvDecBuiltIn[dest]<>-1 : ProcedureReturn avkSpvRefuseOpcode(#SpvOpStore) : EndIf
    If spvKind[value]<>#ANVIL_SPV_K_VALUE And spvKind[value]<>#ANVIL_SPV_K_CONST : ProcedureReturn avkSpvRefuseOpcode(#SpvOpStore) : EndIf
    If spvValueType[value]<>spvValueType[dest] Or (arm=1 And (dest<>output Or value=firstLoad)) : ProcedureReturn avkSpvRefuseOpcode(#SpvOpStore) : EndIf
    output=dest
    ; Publish the interface once; the adapter supplies its selected value.
    If arm=0
      rc=avkSpvDecl(*code,at,3,#SpvOpStore,1) : If rc<>0 : ProcedureReturn rc : EndIf
      spvPlanVarySrc[spvPlanVaryCount-1]=merge
    EndIf
    rc=avkSpvKeepControl(*code,at,3,#SpvOpStore) : If rc<>0 : ProcedureReturn rc : EndIf
    at=at+3
    If avkSpvExact(*code,words,at,#SpvOpBranch,2)=0 : ProcedureReturn avkSpvRefuseOpcode(#SpvOpBranch) : EndIf
    If avkSpvWord(*code,at+1)<>merge : ProcedureReturn avkSpvRefuseOpcode(#SpvOpBranch) : EndIf
    rc=avkSpvKeepControl(*code,at,2,#SpvOpBranch) : If rc<>0 : ProcedureReturn rc : EndIf
    at=at+2
  Next
  If avkSpvExact(*code,words,at,#SpvOpLabel,2)=0 : ProcedureReturn avkSpvRefuseOpcode(#SpvOpLabel) : EndIf
  If avkSpvWord(*code,at+1)<>merge Or spvKind[merge]<>#ANVIL_SPV_K_NONE : ProcedureReturn avkSpvRefuseOpcode(#SpvOpLabel) : EndIf
  If avkSpvExact(*code,words,at+2,#SpvOpReturn,1)=0 Or avkSpvExact(*code,words,at+3,#SpvOpFunctionEnd,1)=0 : ProcedureReturn avkSpvRefuseOpcode(#SpvOpSelectionMerge) : EndIf
  spvKind[merge]=#ANVIL_SPV_K_LABEL
  rc=avkSpvKeepControl(*code,at,2,#SpvOpLabel) : If rc<>0 : ProcedureReturn rc : EndIf
  ProcedureReturn at+2
EndProcedure

; One to four color outputs, each at its own Location and written once.
Procedure.i avkSpvFragmentOutputsOk()
  Define k.i, seen.i, bit.i
  ; A shader that writes only the sample mask has no color.
  If (spvPlanVaryCount < 1 And spvMaskVar = 0) Or spvPlanVaryCount > #ANVIL_VK_MAX_COLOR_TARGETS : ProcedureReturn 0 : EndIf
  For k = 0 To spvPlanVaryCount - 1
    If spvPlanVaryLoc[k] < 0 Or spvPlanVaryLoc[k] >= #ANVIL_VK_MAX_COLOR_TARGETS : ProcedureReturn 0 : EndIf
    bit = 1 << spvPlanVaryLoc[k]
    If seen & bit : ProcedureReturn 0 : EndIf
    seen = seen | bit
    If spvPlanVaryComp[k] <> 4 And (spvPlanVaryComp[k] <> 1 Or spvTypeClass[spvValueType[spvPlanVarySrc[k]]] <> #ANVIL_SPV_T_INT) : ProcedureReturn 0 : EndIf
  Next
  ProcedureReturn 1
EndProcedure

; No instruction of the retained entry block does anything but return.
Procedure.i avkSpvOnlyReturns()
  Define i.i
  For i = 0 To spvRecordCount - 1
    If spvRecords[i]\section = #ANVIL_SPV_REC_CONTROL : ProcedureReturn 0 : EndIf
    If spvRecords[i]\section = #ANVIL_SPV_REC_NODE And spvRecords[i]\sourceOpcode <> #SpvOpReturn : ProcedureReturn 0 : EndIf
  Next
  ProcedureReturn 1
EndProcedure

Procedure.i avkSpvWalk(*code, bytes.i, irMode.i)
  Define words.i
  Define at.i
  Define first.i
  Define op.i
  Define count.i
  Define rc.i
  Define id.i
  Define seenFunction.i
  Define functionCount.i
  Define blockCount.i, currentLabel.i
  Define returnCount.i
  Define functionEndCount.i
  Define inFunction.i
  Define inBlock.i
  Define blockReturned.i
  Define vertexIndexId.i, fragCoordId.i
  Define functionEnded.i

  spvRecordsValid = 0
  spvRecordCount = 0
  spvRecordWordCount = 0
  avkSpvResetTables()
  spvLastOpcode = 0
  If *code = 0
    ProcedureReturn avkSpvMalformed("vkCreateShaderModule was given a null pCode (Anvil code -20001, invalid argument); VkShaderModuleCreateInfo.pCode must point at the module's first word.")
  EndIf
  If bytes <= 0 Or (bytes % 4) <> 0
    ProcedureReturn avkSpvMalformed("vkCreateShaderModule was given a codeSize that is zero or not a multiple of four (Anvil code -20001, invalid argument); a SPIR-V module is a stream of 32-bit words, so its byte length is always a multiple of four.")
  EndIf
  words = bytes / 4
  If words > #ANVIL_SPV_MAX_WORDS
    ProcedureReturn avkSpvMalformed("vkCreateShaderModule was given a SPIR-V module larger than Anvil's front end accepts (Anvil code -20001, module too large); the limit is 8192 bytes, which is a limit of this implementation and not of SPIR-V.")
  EndIf
  rc = avkSpvHeader(*code, words)
  If rc <> #ANVIL_VK_OK : ProcedureReturn rc : EndIf

  at = 0
  While at < words
    spvRecordWords[at] = avkSpvWord(*code, at)
    at = at + 1
  Wend
  spvRecordWordCount = words

  at = #ANVIL_SPV_HEADER_WORDS
  seenFunction = 0
  functionCount = 0
  blockCount = 0
  returnCount = 0
  functionEndCount = 0
  inFunction = 0
  inBlock = 0
  blockReturned = 0
  functionEnded = 0
  While at < words
    first = avkSpvWord(*code, at)
    op = first & $FFFF
    count = (first >> 16) & $FFFF
    If count = 0
      ProcedureReturn avkSpvMalformed("a SPIR-V instruction declared a word count of zero (Anvil code -20001, malformed module); the high half of an instruction's first word is its length in words and it is never less than one, so the stream cannot be walked past this point.")
    EndIf
    If (at + count) > words
      ProcedureReturn avkSpvMalformed("a SPIR-V instruction declared a word count that runs past the end of the module (Anvil code -20001, truncated module); the last instruction claims more words than codeSize supplies, so either the module was cut short or codeSize is wrong.")
    EndIf
    If irMode <> 0
      If functionEnded <> 0 And op <> #SpvOpNop And op <> #SpvOpLine And op <> #SpvOpNoLine
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V IR walk refused an instruction after the entry function ended (Anvil code -20005, unsupported instruction order); the retained module is one function and cannot append another semantic section.")
      EndIf
      If op = #SpvOpFunction And (inFunction <> 0 Or functionEnded <> 0)
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V IR walk refused a second or nested function (Anvil code -20005, unsupported function order); exactly one entry function is representable.")
      EndIf
      If op = #SpvOpLabel And (inFunction = 0 Or inBlock <> 0)
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V IR walk refused a label outside the entry function or after its sole block began (Anvil code -20005, unsupported block order); exactly one entry block is representable.")
      EndIf
      If (op = #SpvOpLoad Or op = #SpvOpImage Or op = #SpvOpImageFetch Or op = #SpvOpStore Or op = #SpvOpAccessChain Or op = #SpvOpCompositeExtract Or op = #SpvOpCompositeConstruct Or op = #SpvOpImageSampleImplicitLod Or op = #SpvOpFAdd Or op = #SpvOpFSub Or op = #SpvOpFMul Or op = #SpvOpDot Or op = #SpvOpVectorTimesScalar Or op = #SpvOpExtInst Or op = #SpvOpConvertSToF Or op = #SpvOpConvertFToS Or op = #SpvOpConvertFToU Or avkSpvLogicalOp(op) Or op = #SpvOpReturn) And (inBlock = 0 Or blockReturned <> 0)
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V IR walk refused an SSA operation outside the sole entry block or after its terminator (Anvil code -20005, unsupported instruction order); ordered operands must be defined in the block before use and OpReturn must end it.")
      EndIf
      If op = #SpvOpFunctionEnd And (inFunction = 0 Or inBlock = 0 Or blockReturned = 0)
        ProcedureReturn avkSpvRefuse(op, "the SPIR-V IR walk refused OpFunctionEnd before the sole block's OpReturn terminator (Anvil code -20005, unsupported function order); an exactly representable function ends only after its block.")
      EndIf
    EndIf
    If irMode<>0 And op=#SpvOpSelectionMerge
      If inBlock=0 Or blockReturned : ProcedureReturn avkSpvRefuseOpcode(op) : EndIf
      rc=avkSpvShortCircuit(*code,words,at,@currentLabel)
      If rc=0 : rc=avkSpvOutputSelection(*code,words,at) : EndIf
      If rc<0 : ProcedureReturn rc : EndIf
      at=rc
      Continue
    EndIf
    rc = avkSpvDecl(*code, at, count, op, irMode)
    If rc <> #ANVIL_VK_OK : ProcedureReturn rc : EndIf
    rc = avkSpvRetain(*code, at, count, op)
    If rc <> #ANVIL_VK_OK : ProcedureReturn rc : EndIf
    If op = #SpvOpFunction : seenFunction = 1 : functionCount = functionCount + 1 : inFunction = 1 : EndIf
    If op = #SpvOpLabel : blockCount = blockCount + 1 : inBlock = 1 : currentLabel=avkSpvWord(*code,at+1) : EndIf
    If op = #SpvOpReturn : returnCount = returnCount + 1 : blockReturned = 1 : EndIf
    If op = #SpvOpFunctionEnd : functionEndCount = functionEndCount + 1 : inFunction = 0 : inBlock = 0 : functionEnded = 1 : EndIf
    spvInstructions = spvInstructions + 1
    at = at + count
  Wend

  ; A DESCRIPTOR DECORATION BELONGS TO A UNIFORM BLOCK AND NOWHERE ELSE.
  ; OpDecorate comes before OpVariable in a module's layout, so which id
  ; is the uniform block is not known when the decoration is read; the
  ; placement is therefore checked here, once the whole module is in
  ; view. A DescriptorSet on an Input or an Output is a real mistake - it
  ; is what a source language emits when a `uniform` was meant to be an
  ; `in` - and recording it and ignoring it would be the quiet kind of
  ; wrong this front end exists to avoid.
  id = 1
  While id < spvBound
    If spvDecSet[id] >= 0 Or spvDecBinding[id] >= 0
      If (id <> spvUniformVar Or spvUniformVar = 0) And (id <> spvSampleVar Or spvSampleVar = 0)
        ProcedureReturn avkSpvRefuse(#SpvOpDecorate, "the SPIR-V front end refused a DescriptorSet or Binding decoration on something that is neither a Uniform block nor a UniformConstant combined sampler (Anvil code -20005, misplaced decoration); interface variables, push constants and types cannot name descriptor bindings.")
      EndIf
    EndIf
    id = id + 1
  Wend

  If spvEntry = 0
    ProcedureReturn avkSpvMalformed("a SPIR-V module declares no entry point (Anvil code -20001, incomplete module); every shader module Vulkan accepts carries at least one OpEntryPoint, and this implementation requires exactly one.")
  EndIf
  If seenFunction = 0
    ProcedureReturn avkSpvMalformed("a SPIR-V module declares an entry point but holds no function body (Anvil code -20001, incomplete module); the entry point must be defined by an OpFunction in the same module.")
  EndIf

  ; Every Input variable becomes an attribute or an incoming varying, in
  ; Location order, and the locations must then be 0..n-1. A sparse
  ; set is refused rather than packed: packing would silently move an
  ; attribute the caller bound by location.
  id = 1
  While id < spvBound
    If spvKind[id] = #ANVIL_SPV_K_VARIABLE
      If spvTypeStorage[id] = #SpvStorageClassInput
        If irMode <> 0 And spvStage = #SpvExecutionModelVertex And spvDecBuiltIn[id] = #SpvBuiltInVertexIndex
          If vertexIndexId <> 0 Or spvDecLocation[id] >= 0 Or spvTypeClass[spvValueType[id]] <> #ANVIL_SPV_T_INT
            ProcedureReturn avkSpvMalformed("VertexIndex requires one scalar 32-bit integer input without a Location (Anvil code -20001, malformed vertex interface).")
          EndIf
          vertexIndexId = id
        ElseIf irMode <> 0 And spvStage = #SpvExecutionModelFragment And spvDecBuiltIn[id] = #SpvBuiltInFragCoord
          If fragCoordId <> 0 Or spvDecLocation[id] >= 0 Or avkSpvNumericLanes(spvValueType[id], #ANVIL_SPV_T_FLOAT) <> 4
            ProcedureReturn avkSpvMalformed("FragCoord requires one four-component float32 input without a Location.")
          EndIf
          fragCoordId = id
        Else
          If spvDecBuiltIn[id] <> -1
            ProcedureReturn avkSpvRefuse(#SpvOpVariable, "The shader declares a built-in input unavailable to this stage or lowering path (Anvil code -20005, unsupported built-in). The typed vertex path supplies VertexIndex for signed scalar position conversions.")
          EndIf
          If spvDecLocation[id] < 0 : ProcedureReturn avkSpvMalformed("A shader input requires a Location or BuiltIn decoration (Anvil code -20001, malformed shader interface).") : EndIf
          rc = avkSpvAddInput(id)
          If rc <> #ANVIL_VK_OK : ProcedureReturn rc : EndIf
        EndIf
      EndIf
    EndIf
    id = id + 1
  Wend
  ; A fragment shader may leave Locations out; its inputs are taken by name.
  at = 0
  While at < spvPlanAttrCount And (irMode = 0 Or spvStage = #SpvExecutionModelVertex)
    If spvPlanAttrLoc[at] <> at
      ProcedureReturn avkSpvRefuse(#SpvOpVariable, "The current shader input layout requires consecutive locations starting at zero (Anvil code -20005, sparse interface layout).")
    EndIf
    at = at + 1
  Wend

  If spvStage = #SpvExecutionModelVertex
    ; A UNIFORM BLOCK IN A VERTEX SHADER is refused rather than ignored.
    ; The emitted coordinate and vertex programs read their uniform
    ; stream at fixed offsets that the viewport transform owns, so a
    ; descriptor's words have nowhere in it to go; a module that
    ; declared one would have its uniform silently read as zero.
    If spvUniformVar <> 0
      ProcedureReturn avkSpvRefuse(#SpvOpVariable, "the SPIR-V front end refused a Uniform-storage block in a vertex shader (Anvil code -20005, unsupported descriptor stage); the descriptor path in this slice supplies the FRAGMENT colour, and the emitted vertex programs' uniform stream carries the viewport transform and nothing else.")
    EndIf
    If spvSampleVar <> 0
      ProcedureReturn avkSpvRefuse(#SpvOpVariable, "the SPIR-V front end refused a UniformConstant sampled image in a vertex shader (Anvil code -20005, unsupported descriptor stage); this first texture lowering belongs to the fragment stage and has no vertex texture path.")
    EndIf
    If irMode <> 0 And (functionCount <> 1 Or blockCount <> 1 Or returnCount <> 1 Or functionEndCount <> 1)
      ProcedureReturn avkSpvRefuse(#SpvOpFunction, "the SPIR-V IR walk requires exactly one entry function, one block, one OpReturn and one OpFunctionEnd (Anvil code -20005, unsupported control-flow shape); no partial record stream was published.")
    EndIf
    rc = avkSpvBuildVertexPlan()
    If rc = #ANVIL_VK_OK : spvRecordsValid = 1 : EndIf
    ProcedureReturn rc
  EndIf
  If spvOriginUpperLeft = 0
    ProcedureReturn avkSpvMalformed("a SPIR-V fragment module does not declare the execution mode OriginUpperLeft (Anvil code -20001, incomplete fragment shader); the Vulkan environment requires a fragment entry point to declare its origin, and OriginUpperLeft is the only one this implementation renders.")
  EndIf
  If irMode = 0
    rc = avkSpvBuildFragmentPlan()
    If rc <> #ANVIL_VK_OK : ProcedureReturn rc : EndIf
  Else
    ; A body that only returns writes no color. Depth and sample coverage
    ; still count, so it is a complete shader and not a missing one.
    If spvPosVar = 0 And spvPlanVaryCount = 0 And spvUniformVar = 0 And spvPushVar = 0 And spvSampleVar = 0 And avkSpvOnlyReturns()
      If functionCount <> 1 Or blockCount <> 1 Or returnCount <> 1 Or functionEndCount <> 1
        ProcedureReturn avkSpvRefuse(#SpvOpFunction, "The SPIR-V IR walk requires one entry function, one block, one OpReturn and one OpFunctionEnd (Anvil code -20005, unsupported control-flow shape).")
      EndIf
      spvFragmentEmpty = 1 : spvRecordsValid = 1
      ProcedureReturn #ANVIL_VK_OK
    EndIf
    If spvPosVar <> 0 Or avkSpvFragmentOutputsOk() = 0
      ProcedureReturn avkSpvRefuse(#SpvOpStore, "the SPIR-V IR walk requires one to four fragment outputs at Locations 0 to 3, each a vec4 or a scalar integer written once (Anvil code -20005, unsupported fragment interface); gl_SampleMask is the one built-in output it takes.")
    EndIf
    If spvUniformVar <> 0
      rc = avkSpvCheckUniformBlock(1)
      If rc <> #ANVIL_VK_OK : ProcedureReturn rc : EndIf
    EndIf
    If spvSampleVar <> 0
      If spvDecSet[spvSampleVar]<0 Or spvDecSet[spvSampleVar]>=#ANVIL_VK_MAX_BOUND_SETS Or spvDecBinding[spvSampleVar]<0 Or spvDecBinding[spvSampleVar]>=#ANVIL_VK_MAX_SET_BINDINGS
        ProcedureReturn avkSpvRefuse(#SpvOpVariable,"The sampled image's set or binding is outside the supported range.")
      EndIf
      spvSampleSet=spvDecSet[spvSampleVar] : spvSampleBinding=spvDecBinding[spvSampleVar]
    EndIf
  EndIf
  ; A BLOCK DECLARED AND NEVER READ is refused too. The pipeline layer
  ; makes the layout's binding match what the shader asked for, and a
  ; module that declares a binding it does not use would force a
  ; descriptor set to be created, bound and written for nothing.
  at = 0
  If irMode <> 0
    id = 1
    While id < spvBound
      If spvValueSrc[id] = #ANVIL_SPV_V_UNIFORM : at = at | 1 : EndIf
      If spvValueSrc[id] = #ANVIL_SPV_V_IMAGE_SAMPLE : at = at | 2 : EndIf
      id = id + 1
    Wend
  EndIf
  If spvUniformVar <> 0 And ((irMode = 0 And spvPlanColourSrc <> #ANVIL_SPV_COLOUR_UNIFORM) Or (irMode <> 0 And (at & 1) = 0))
    ProcedureReturn avkSpvRefuse(#SpvOpVariable, "the SPIR-V front end refused a fragment shader that declares a Uniform-storage block and never reads it (Anvil code -20005, unused descriptor); a declared binding has to be supplied by a descriptor set at draw time, so one nothing reads is work the caller is made to do for no picture.")
  EndIf
  If irMode <> 0 And (functionCount <> 1 Or blockCount <> 1 Or returnCount <> 1 Or functionEndCount <> 1)
    ProcedureReturn avkSpvRefuse(#SpvOpFunction, "the SPIR-V IR walk requires exactly one entry function, one block, one OpReturn and one OpFunctionEnd (Anvil code -20005, unsupported control-flow shape); no partial record stream was published.")
  EndIf
  If spvSampleVar <> 0 And ((irMode = 0 And spvPlanColourSrc <> #ANVIL_SPV_COLOUR_SAMPLED) Or (irMode <> 0 And (at & 2) = 0))
    ProcedureReturn avkSpvRefuse(#SpvOpVariable, "the SPIR-V front end refused a fragment shader that declares a combined sampled image and never samples it (Anvil code -20005, unused descriptor); a declared binding has to be supplied for every draw, so one nothing reads is work with no picture.")
  EndIf
  spvRecordsValid = 1
  ProcedureReturn #ANVIL_VK_OK
EndProcedure

; ----------------------------------------------------------------------
;  Readers for the plan the last successful walk produced. The pipeline
;  layer copies these into its own slot; nothing else may hold them
;  across another walk.
; ----------------------------------------------------------------------
Procedure.i AnvilVkSpirvStage()
  ProcedureReturn spvStage
EndProcedure

Procedure.i AnvilVkSpirvBound()
  ProcedureReturn spvBound
EndProcedure

Procedure.i AnvilVkSpirvVersion()
  ProcedureReturn spvVersion
EndProcedure

Procedure.i AnvilVkSpirvInstructions()
  ProcedureReturn spvInstructions
EndProcedure

Procedure.i AnvilVkSpirvInputCount()
  ProcedureReturn spvPlanAttrCount
EndProcedure

Procedure.i AnvilVkSpirvInputComponents(k.i)
  If k < 0 Or k >= spvPlanAttrCount : ProcedureReturn 0 : EndIf
  ProcedureReturn spvPlanAttrComp[k]
EndProcedure

Procedure.i AnvilVkSpirvFragmentIsEmpty()
  ProcedureReturn spvFragmentEmpty
EndProcedure

Procedure.i AnvilVkSpirvOutputCount()
  ProcedureReturn spvPlanVaryCount
EndProcedure

Procedure.i AnvilVkSpirvOutputLocation(k.i)
  If k < 0 Or k >= spvPlanVaryCount : ProcedureReturn -1 : EndIf
  ProcedureReturn spvPlanVaryLoc[k]
EndProcedure

Procedure.i AnvilVkSpirvOutputComponents(k.i)
  If k < 0 Or k >= spvPlanVaryCount : ProcedureReturn 0 : EndIf
  ProcedureReturn spvPlanVaryComp[k]
EndProcedure

; For a vertex shader: the attribute index each Location output is a
; pass-through of, or -1 when it is not a pass-through.
Procedure.i AnvilVkSpirvOutputSourceAttr(k.i)
  If spvStage <> #SpvExecutionModelVertex : ProcedureReturn -1 : EndIf
  If k < 0 Or k >= spvPlanVaryCount : ProcedureReturn -1 : EndIf
  ProcedureReturn spvPlanVarySrc[k]
EndProcedure

Procedure.i AnvilVkSpirvPositionAttr()
  ProcedureReturn spvPlanPosAttr
EndProcedure

Procedure.i AnvilVkSpirvColourSource()
  ProcedureReturn spvPlanColourSrc
EndProcedure

Procedure.i AnvilVkSpirvColourIndex()
  ProcedureReturn spvPlanColourIdx
EndProcedure

Procedure.i AnvilVkSpirvColourConstant(k.i)
  If k < 0 Or k > 3 : ProcedureReturn 0 : EndIf
  ProcedureReturn spvPlanConst[k]
EndProcedure

Procedure.i AnvilVkSpirvUsesPushConstants()
  If spvPushVar <> 0 : ProcedureReturn 1 : EndIf
  ProcedureReturn 0
EndProcedure

Procedure.i AnvilVkSpirvUsesUniformBlock()
  If spvUniformVar <> 0 : ProcedureReturn 1 : EndIf
  ProcedureReturn 0
EndProcedure

Procedure.i avkSpvRecordStart(at.i, count.i, op.i, section.i)
  Define *r.AvkSpvRecord
  Define n.i
  Define i.i
  If spvRecordCount >= #ANVIL_SPV_MAX_RECORDS
    ProcedureReturn 0
  EndIf
  *r = @spvRecords[spvRecordCount]
  i = 0
  While i < SizeOf(AvkSpvRecord)
    PokeA(*r + i, 0)
    i = i + 1
  Wend
  *r\streamIndex = spvRecordCount
  *r\wordOffset = at
  *r\sourceOpcode = op
  *r\sourceWordCount = count
  *r\section = section
  spvRecordCount = spvRecordCount + 1
  ProcedureReturn *r
EndProcedure

Procedure.i avkSpvRecordIdSet(*r.AvkSpvRecord, index.i, idWord.i)
  If index = 0
    *r\id0 = idWord
    ProcedureReturn 1
  EndIf
  If index = 1
    *r\id1 = idWord
    ProcedureReturn 1
  EndIf
  If index = 2
    *r\id2 = idWord
    ProcedureReturn 1
  EndIf
  If index = 3
    *r\id3 = idWord
    ProcedureReturn 1
  EndIf
  If index = 4
    *r\id4 = idWord
    ProcedureReturn 1
  EndIf
  If index = 5
    *r\id5 = idWord
    ProcedureReturn 1
  EndIf
  If index = 6
    *r\id6 = idWord
    ProcedureReturn 1
  EndIf
  If index = 7
    *r\id7 = idWord
    ProcedureReturn 1
  EndIf
  If index = 8
    *r\id8 = idWord
    ProcedureReturn 1
  EndIf
  ProcedureReturn 0
EndProcedure

; Project one already-validated instruction into the target-neutral semantic
; stream. Debug/name/Nop records carry their exact offset/opcode/count and any
; semantic id/literals; strings remain byte-exact in spvRecordWords.
Procedure.i avkSpvRetain(*words, at.i, count.i, op.i)
  Define *r.AvkSpvRecord
  Define k.i
  Define n.i
  Define section.i
  section = #ANVIL_SPV_REC_ENVIRONMENT
  If op = #SpvOpEntryPoint : section = #ANVIL_SPV_REC_ENTRY : EndIf
  If op = #SpvOpTypeVoid Or op = #SpvOpTypeInt Or op = #SpvOpTypeFloat Or op = #SpvOpTypeVector Or op = #SpvOpTypeImage Or op = #SpvOpTypeSampledImage Or op = #SpvOpTypeArray Or op = #SpvOpTypeStruct Or op = #SpvOpTypePointer Or op = #SpvOpTypeFunction : section = #ANVIL_SPV_REC_TYPE : EndIf
  If op = #SpvOpConstant Or op = #SpvOpConstantComposite : section = #ANVIL_SPV_REC_CONSTANT : EndIf
  If op=#SpvOpTypeBool : section=#ANVIL_SPV_REC_TYPE : EndIf
  If op=#SpvOpConstantTrue Or op=#SpvOpConstantFalse : section=#ANVIL_SPV_REC_CONSTANT : EndIf
  If op = #SpvOpVariable : section = #ANVIL_SPV_REC_VARIABLE : EndIf
  If op = #SpvOpDecorate Or op = #SpvOpMemberDecorate : section = #ANVIL_SPV_REC_DECORATION : EndIf
  If op = #SpvOpFunction : section = #ANVIL_SPV_REC_FUNCTION : EndIf
  If op = #SpvOpLabel : section = #ANVIL_SPV_REC_BLOCK : EndIf
  If op = #SpvOpLoad Or op = #SpvOpImage Or op = #SpvOpImageFetch Or op = #SpvOpStore Or op = #SpvOpAccessChain Or op = #SpvOpCompositeExtract Or op = #SpvOpCompositeConstruct Or op = #SpvOpImageSampleImplicitLod Or op = #SpvOpFAdd Or op = #SpvOpFSub Or op = #SpvOpFMul Or op = #SpvOpDot Or op = #SpvOpVectorTimesScalar Or op = #SpvOpExtInst Or op = #SpvOpConvertSToF Or op = #SpvOpConvertFToS Or op = #SpvOpConvertFToU Or avkSpvLogicalOp(op) Or op = #SpvOpReturn : section = #ANVIL_SPV_REC_NODE : EndIf
  If op = #SpvOpFunctionEnd : section = #ANVIL_SPV_REC_END : EndIf
  *r = avkSpvRecordStart(at, count, op, section)
  If *r = 0
    ProcedureReturn avkSpvMalformed("the accepted SPIR-V semantic record stream exceeded the module's own bounded word count (Anvil code -20001, internal bounds); no record was truncated or published.")
  EndIf

  If op=#SpvOpTypeBool
    *r\sourceId=avkSpvWord(*words,at+1)
    ProcedureReturn #ANVIL_VK_OK
  EndIf
  If op=#SpvOpConstantTrue Or op=#SpvOpConstantFalse
    *r\resultType=avkSpvWord(*words,at+1) : *r\sourceId=avkSpvWord(*words,at+2)
    ProcedureReturn #ANVIL_VK_OK
  EndIf
  If avkSpvLogicalOp(op)
    *r\resultType=avkSpvWord(*words,at+1) : *r\sourceId=avkSpvWord(*words,at+2)
    *r\idCount=count-3 : *r\id0=avkSpvWord(*words,at+3)
    If count>=5 : *r\id1=avkSpvWord(*words,at+4) : EndIf
    If count=6 : *r\id2=avkSpvWord(*words,at+5) : EndIf
    ProcedureReturn #ANVIL_VK_OK
  EndIf
  Select op
    Case #SpvOpCapability
      *r\literalCount=1:*r\literal0=avkSpvWord(*words,at+1)
    Case #SpvOpExtInstImport
      *r\sourceId=avkSpvWord(*words,at+1)
      *r\literalCount=1:*r\literal0=spvValueA[*r\sourceId]
    Case #SpvOpSource
      If count>1:*r\literalCount=1:*r\literal0=avkSpvWord(*words,at+1):EndIf
      If count>2:*r\literalCount=2:*r\literal1=avkSpvWord(*words,at+2):EndIf
      If count>3:*r\idCount=1:*r\id0=avkSpvWord(*words,at+3):EndIf
    Case #SpvOpName
      If count>1:*r\sourceId=avkSpvWord(*words,at+1):EndIf
    Case #SpvOpMemberName
      If count>1:*r\sourceId=avkSpvWord(*words,at+1):EndIf
      If count>2:*r\literalCount=1:*r\literal0=avkSpvWord(*words,at+2):EndIf
    Case #SpvOpString
      If count>1:*r\sourceId=avkSpvWord(*words,at+1):EndIf
    Case #SpvOpLine
      If count>1:*r\sourceId=avkSpvWord(*words,at+1):EndIf
      If count>2:*r\literalCount=1:*r\literal0=avkSpvWord(*words,at+2):EndIf
      If count>3:*r\literalCount=2:*r\literal1=avkSpvWord(*words,at+3):EndIf
    Case #SpvOpDecorationGroup
      If count>1:*r\sourceId=avkSpvWord(*words,at+1):EndIf
    Case #SpvOpMemoryModel
      *r\literalCount=2:*r\literal0=avkSpvWord(*words,at+1):*r\literal1=avkSpvWord(*words,at+2)
    Case #SpvOpEntryPoint
      *r\sourceId=avkSpvWord(*words,at+2):*r\literalCount=1:*r\literal0=avkSpvWord(*words,at+1)
      ; Literal string starts at word three. Find its terminating zero byte;
      ; the remaining words are ordered interface ids, never string payload.
      k=3
      While k<count
        n=avkSpvWord(*words,at+k)
        If (n & $FF)=0 Or (n & $FF00)=0 Or (n & $FF0000)=0 Or (n & $FF000000)=0
          k=k+1
          Break
        EndIf
        k=k+1
      Wend
      *r\idCount=count-k
      n=0
      While n<*r\idCount
        avkSpvRecordIdSet(*r,n,avkSpvWord(*words,at+k+n))
        n=n+1
      Wend
    Case #SpvOpExecutionMode
      *r\sourceId=avkSpvWord(*words,at+1):*r\literalCount=1:*r\literal0=avkSpvWord(*words,at+2)
    Case #SpvOpTypeVoid
      *r\sourceId=avkSpvWord(*words,at+1)
    Case #SpvOpTypeInt
      *r\sourceId=avkSpvWord(*words,at+1):*r\literalCount=2:*r\literal0=avkSpvWord(*words,at+2):*r\literal1=avkSpvWord(*words,at+3)
    Case #SpvOpTypeFloat
      *r\sourceId=avkSpvWord(*words,at+1):*r\literalCount=1:*r\literal0=avkSpvWord(*words,at+2)
    Case #SpvOpTypeVector
      *r\sourceId=avkSpvWord(*words,at+1):*r\idCount=1:*r\id0=avkSpvWord(*words,at+2):*r\literalCount=1:*r\literal0=avkSpvWord(*words,at+3)
    Case #SpvOpTypeImage
      *r\sourceId=avkSpvWord(*words,at+1):*r\idCount=1:*r\id0=avkSpvWord(*words,at+2):*r\literalCount=6
      *r\literal0=avkSpvWord(*words,at+3):*r\literal1=avkSpvWord(*words,at+4):*r\literal2=avkSpvWord(*words,at+5)
      *r\literal3=avkSpvWord(*words,at+6):*r\literal4=avkSpvWord(*words,at+7):*r\literal5=avkSpvWord(*words,at+8)
    Case #SpvOpTypeSampledImage
      *r\sourceId=avkSpvWord(*words,at+1):*r\idCount=1:*r\id0=avkSpvWord(*words,at+2)
    Case #SpvOpTypeArray
      *r\sourceId=avkSpvWord(*words,at+1) : *r\idCount=2
      *r\id0=avkSpvWord(*words,at+2) : *r\id1=avkSpvWord(*words,at+3)
    Case #SpvOpTypeStruct
      *r\sourceId=avkSpvWord(*words,at+1):*r\idCount=count-2
      k=0:While k<*r\idCount
        If k=0:*r\id0=avkSpvWord(*words,at+2+k):EndIf:If k=1:*r\id1=avkSpvWord(*words,at+2+k):EndIf
        If k=2:*r\id2=avkSpvWord(*words,at+2+k):EndIf:If k=3:*r\id3=avkSpvWord(*words,at+2+k):EndIf:k=k+1
      Wend
    Case #SpvOpTypePointer
      *r\sourceId=avkSpvWord(*words,at+1):*r\idCount=1:*r\id0=avkSpvWord(*words,at+3):*r\literalCount=1:*r\literal0=avkSpvWord(*words,at+2)
    Case #SpvOpTypeFunction
      *r\sourceId=avkSpvWord(*words,at+1):*r\idCount=1:*r\id0=avkSpvWord(*words,at+2)
    Case #SpvOpConstant
      *r\resultType=avkSpvWord(*words,at+1):*r\sourceId=avkSpvWord(*words,at+2):*r\literalCount=1:*r\literal0=avkSpvWord(*words,at+3)
    Case #SpvOpConstantComposite
      *r\resultType=avkSpvWord(*words,at+1):*r\sourceId=avkSpvWord(*words,at+2):*r\idCount=count-3
      k=0:While k<*r\idCount
        If k=0:*r\id0=avkSpvWord(*words,at+3+k):EndIf:If k=1:*r\id1=avkSpvWord(*words,at+3+k):EndIf
        If k=2:*r\id2=avkSpvWord(*words,at+3+k):EndIf:If k=3:*r\id3=avkSpvWord(*words,at+3+k):EndIf:k=k+1
      Wend
    Case #SpvOpDecorate
      *r\sourceId=avkSpvWord(*words,at+1):*r\literalCount=count-2
      *r\literal0=avkSpvWord(*words,at+2):If *r\literalCount>1:*r\literal1=avkSpvWord(*words,at+3):EndIf
    Case #SpvOpMemberDecorate
      *r\sourceId=avkSpvWord(*words,at+1):*r\literalCount=count-2
      *r\literal0=avkSpvWord(*words,at+2):*r\literal1=avkSpvWord(*words,at+3):If *r\literalCount>2:*r\literal2=avkSpvWord(*words,at+4):EndIf
    Case #SpvOpVariable
      *r\resultType=avkSpvWord(*words,at+1):*r\sourceId=avkSpvWord(*words,at+2):*r\literalCount=1:*r\literal0=avkSpvWord(*words,at+3)
    Case #SpvOpFunction
      *r\resultType=avkSpvWord(*words,at+1):*r\sourceId=avkSpvWord(*words,at+2):*r\idCount=1:*r\id0=avkSpvWord(*words,at+4):*r\literalCount=1:*r\literal0=avkSpvWord(*words,at+3)
    Case #SpvOpPhi
      *r\resultType=avkSpvWord(*words,at+1) : *r\sourceId=avkSpvWord(*words,at+2) : *r\idCount=4
      *r\id0=avkSpvWord(*words,at+3) : *r\id1=avkSpvWord(*words,at+4)
      *r\id2=avkSpvWord(*words,at+5) : *r\id3=avkSpvWord(*words,at+6)
    Case #SpvOpBranchConditional
      *r\idCount=3 : *r\id0=avkSpvWord(*words,at+1) : *r\id1=avkSpvWord(*words,at+2) : *r\id2=avkSpvWord(*words,at+3)
      If count=6 : *r\literalCount=2 : *r\literal0=avkSpvWord(*words,at+4) : *r\literal1=avkSpvWord(*words,at+5) : EndIf
    Case #SpvOpSelectionMerge
      *r\idCount=1 : *r\id0=avkSpvWord(*words,at+1) : *r\literalCount=1 : *r\literal0=avkSpvWord(*words,at+2)
    Case #SpvOpBranch
      *r\idCount=1 : *r\id0=avkSpvWord(*words,at+1)
    Case #SpvOpLabel
      *r\sourceId=avkSpvWord(*words,at+1)
    Case #SpvOpLoad, #SpvOpImage, #SpvOpConvertSToF, #SpvOpConvertFToS, #SpvOpConvertFToU
      *r\resultType=avkSpvWord(*words,at+1):*r\sourceId=avkSpvWord(*words,at+2):*r\idCount=1:*r\id0=avkSpvWord(*words,at+3)
    Case #SpvOpStore
      *r\idCount=2:*r\id0=avkSpvWord(*words,at+1):*r\id1=avkSpvWord(*words,at+2)
    Case #SpvOpAccessChain
      *r\resultType=avkSpvWord(*words,at+1):*r\sourceId=avkSpvWord(*words,at+2):*r\idCount=2:*r\id0=avkSpvWord(*words,at+3):*r\id1=avkSpvWord(*words,at+4)
    Case #SpvOpCompositeExtract
      *r\resultType=avkSpvWord(*words,at+1):*r\sourceId=avkSpvWord(*words,at+2):*r\idCount=1:*r\id0=avkSpvWord(*words,at+3):*r\literalCount=1:*r\literal0=avkSpvWord(*words,at+4)
    Case #SpvOpCompositeConstruct
      *r\resultType=avkSpvWord(*words,at+1):*r\sourceId=avkSpvWord(*words,at+2):*r\idCount=count-3
      k=0:While k<*r\idCount
        If k=0:*r\id0=avkSpvWord(*words,at+3+k):EndIf:If k=1:*r\id1=avkSpvWord(*words,at+3+k):EndIf
        If k=2:*r\id2=avkSpvWord(*words,at+3+k):EndIf:If k=3:*r\id3=avkSpvWord(*words,at+3+k):EndIf:k=k+1
      Wend
    Case #SpvOpImageSampleImplicitLod, #SpvOpImageFetch
      *r\resultType=avkSpvWord(*words,at+1):*r\sourceId=avkSpvWord(*words,at+2):*r\idCount=2:*r\id0=avkSpvWord(*words,at+3):*r\id1=avkSpvWord(*words,at+4)
      If count = 7 : *r\idCount=3 : *r\id2=avkSpvWord(*words,at+6) : EndIf     ; the Bias operand
    Case #SpvOpFAdd
      *r\resultType=avkSpvWord(*words,at+1):*r\sourceId=avkSpvWord(*words,at+2):*r\idCount=2:*r\id0=avkSpvWord(*words,at+3):*r\id1=avkSpvWord(*words,at+4)
    Case #SpvOpFSub
      *r\resultType=avkSpvWord(*words,at+1):*r\sourceId=avkSpvWord(*words,at+2):*r\idCount=2:*r\id0=avkSpvWord(*words,at+3):*r\id1=avkSpvWord(*words,at+4)
    Case #SpvOpFMul
      *r\resultType=avkSpvWord(*words,at+1):*r\sourceId=avkSpvWord(*words,at+2):*r\idCount=2:*r\id0=avkSpvWord(*words,at+3):*r\id1=avkSpvWord(*words,at+4)
    Case #SpvOpExtInst
      *r\resultType=avkSpvWord(*words,at+1):*r\sourceId=avkSpvWord(*words,at+2)
      *r\idCount=count-4:*r\id0=avkSpvWord(*words,at+3):*r\id1=avkSpvWord(*words,at+5)
      If count>=7 : *r\id2=avkSpvWord(*words,at+6) : EndIf
      If count=8 : *r\id3=avkSpvWord(*words,at+7) : EndIf
      *r\literalCount=1:*r\literal0=avkSpvWord(*words,at+4)
    Case #SpvOpDot
      *r\resultType=avkSpvWord(*words,at+1):*r\sourceId=avkSpvWord(*words,at+2):*r\idCount=2:*r\id0=avkSpvWord(*words,at+3):*r\id1=avkSpvWord(*words,at+4)
    Case #SpvOpVectorTimesScalar
      *r\resultType=avkSpvWord(*words,at+1):*r\sourceId=avkSpvWord(*words,at+2):*r\idCount=2:*r\id0=avkSpvWord(*words,at+3):*r\id1=avkSpvWord(*words,at+4)
  EndSelect
  ProcedureReturn #ANVIL_VK_OK
EndProcedure

Procedure.i AnvilVkSpirvRecordsValid()
  ProcedureReturn spvRecordsValid
EndProcedure

Procedure.i AnvilVkSpirvRecordCount()
  If spvRecordsValid = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn spvRecordCount
EndProcedure

Procedure.i AnvilVkSpirvRecordWordCount()
  If spvRecordsValid = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn spvRecordWordCount
EndProcedure

Procedure.i AnvilVkSpirvRecordWordRead(index.i, *out)
  If spvRecordsValid = 0 Or *out = 0 Or index < 0 Or index >= spvRecordWordCount
    ProcedureReturn #ANVIL_VK_ERR_ARGS
  EndIf
  PokeI(*out, spvRecordWords[index])
  ProcedureReturn #ANVIL_VK_OK
EndProcedure

Procedure.i AnvilVkSpirvRecordRead(index.i, *out.AvkSpvRecord)
  Define i.i
  Define *source.AvkSpvRecord
  If spvRecordsValid = 0 Or *out = 0 Or index < 0 Or index >= spvRecordCount
    ProcedureReturn #ANVIL_VK_ERR_ARGS
  EndIf
  *source = @spvRecords[index]
  i = 0
  While i < SizeOf(AvkSpvRecord)
    PokeA(*out + i, PeekA(*source + i))
    i = i + 1
  Wend
  ProcedureReturn #ANVIL_VK_OK
EndProcedure

Procedure.i AnvilVkSpirvWalk(*code, bytes.i)
  ProcedureReturn avkSpvWalk(*code, bytes, 0)
EndProcedure

Procedure.i AnvilVkSpirvWalkIr(*code, bytes.i)
  ProcedureReturn avkSpvWalk(*code, bytes, 1)
EndProcedure

Procedure.i AnvilVkSpirvUsesSampledImage()
  If spvSampleVar <> 0 : ProcedureReturn 1 : EndIf
  ProcedureReturn 0
EndProcedure

Procedure.i AnvilVkSpirvSampleSet()
  ProcedureReturn spvSampleSet
EndProcedure

Procedure.i AnvilVkSpirvSampleBinding()
  ProcedureReturn spvSampleBinding
EndProcedure

Procedure.i AnvilVkSpirvSampleCoordInput()
  ProcedureReturn spvPlanSampleCoord
EndProcedure

; The descriptor set and binding the accepted uniform block named, or -1
; when the module reads none. The pipeline layer checks these against
; the VkDescriptorSetLayout its pipeline layout declares, which is the
; one place the module and the layout are both in view.
Procedure.i AnvilVkSpirvUniformSet()
  ProcedureReturn spvUniformSet
EndProcedure

Procedure.i AnvilVkSpirvUniformBinding()
  ProcedureReturn spvUniformBinding
EndProcedure
