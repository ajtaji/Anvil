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

CompilerIf #ANVIL_VK_GENERAL = 0
  ; ----------------------------------------------------------------------
  ;  AnvilVkSpirvWalk - the whole module, front to back.
  ;
  ;  The caller has already checked that `bytes` is a multiple of four and
  ;  not zero; everything else about the module is checked here.
  ; ----------------------------------------------------------------------
  Declare.i avkSpvRetain(*words, at.i, count.i, op.i)
CompilerEndIf

XIncludeFile "Anvil/Graphics/Vulkan/vk_older_spirv.pbi"
