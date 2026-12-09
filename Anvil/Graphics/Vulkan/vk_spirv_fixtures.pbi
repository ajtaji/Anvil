; ======================================================================
;  Hand-assembled SPIR-V modules
; ======================================================================
; SPDX-License-Identifier: MIT
;
; The seven shader modules the board diagnostics feed Anvil's SPIR-V front
; end, written out word by word so a reader can check them against the
; specification without a tool.
;
; THEY LIVE HERE RATHER THAN IN A DIAGNOSTIC because the desk gate walks
; the SAME modules and compares them, byte for byte, against modules
; a Python assembler builds independently. If they lived in a diagnostic,
; the board would be the first place anybody discovered that one of these
; words was wrong.
;
;   VsA  position-only vertex        VsB  position and colour vertex
;   FsA  push-constant fragment      FsB  interpolated fragment
;   FsC  uniform-buffer fragment
;   VsD  position and vec2 UV vertex FsD  combined-sampler fragment
;
; PROVENANCE. The binary layout, the opcode numbers and the enumerants
; are the Khronos SPIR-V specification's own (registry.khronos.org/SPIR-V,
; section 2.3 for the physical layout and 3.x for the enumerants),
; transcribed the way a header's values are. Nothing is copied from any
; SPIR-V tool, from SPIRV-Tools, from glslang or from any driver.

; The five modules, and the cursor the assembler below appends through.
; One kilobyte each is far more than any of them needs, and the front end
; refuses a module longer than eight.
Global Dim vtpVsA.l[256]
Global Dim vtpFsA.l[256]
Global Dim vtpVsB.l[256]
Global Dim vtpVsBScaled.l[512]
Global Dim vtpFsB.l[256]
Global Dim vtpFsC.l[256]
Global Dim vtpVsD.l[256]
Global Dim vtpFsD.l[256]
Global vtpBuf.i = 0
Global vtpN.i = 0

; ======================================================================
;  THE SPIR-V ASSEMBLER
; ======================================================================
;  Section 2.3 of the specification: a module is a five-word header -
;  magic, version, generator, id bound, schema - and then a stream of
;  instructions, each of which begins with a word whose low half is the
;  opcode and whose high half is the instruction's length in words.
;
;  The numbers below are the specification's own, transcribed the way a
;  header's values are. Nothing is copied from any tool.
; ======================================================================
; The two float constants every one of these modules carries.
#VTP_SPV_F_ZERO = $00000000
#VTP_SPV_F_ONE = $3F800000

#VTP_SPV_MAGIC = $07230203
#VTP_SPV_VERSION = $00010000

#VTP_OpCapability = 17
#VTP_OpMemoryModel = 14
#VTP_OpEntryPoint = 15
#VTP_OpExecutionMode = 16
#VTP_OpTypeVoid = 19
#VTP_OpTypeBool = 20
#VTP_OpTypeInt = 21
#VTP_OpTypeFloat = 22
#VTP_OpTypeVector = 23
#VTP_OpTypeImage = 25
#VTP_OpTypeSampledImage = 27
#VTP_OpTypeStruct = 30
#VTP_OpTypePointer = 32
#VTP_OpTypeFunction = 33
#VTP_OpConstant = 43
#VTP_OpConstantComposite = 44
#VTP_OpFunction = 54
#VTP_OpFunctionEnd = 56
#VTP_OpVariable = 59
#VTP_OpLoad = 61
#VTP_OpStore = 62
#VTP_OpAccessChain = 65
#VTP_OpDecorate = 71
#VTP_OpMemberDecorate = 72
#VTP_OpCompositeConstruct = 80
#VTP_OpCompositeExtract = 81
#VTP_OpFAdd = 129
#VTP_OpFMul = 133
#VTP_OpImageSampleImplicitLod = 87
#VTP_OpSelect = 169
#VTP_OpIEqual = 170
#VTP_OpINotEqual = 171
#VTP_OpFOrdGreaterThan = 186
#VTP_OpSelectionMerge = 247
#VTP_OpLabel = 248
#VTP_OpBranch = 249
#VTP_OpBranchConditional = 250
#VTP_OpReturn = 253

#VTP_CapShader = 1
#VTP_AddrLogical = 0
#VTP_MemGLSL450 = 1
#VTP_EmVertex = 0
#VTP_EmFragment = 4
#VTP_ModeOriginUpperLeft = 7
#VTP_ScUniform = 2
#VTP_ScUniformConstant = 0
#VTP_ScInput = 1
#VTP_ScOutput = 3
#VTP_ScPushConstant = 9
#VTP_DecBlock = 2
#VTP_DecBuiltIn = 11
#VTP_DecLocation = 30
#VTP_DecBinding = 33
#VTP_DecDescriptorSet = 34
#VTP_DecOffset = 35
#VTP_BuiltInPosition = 0

; "main", NUL terminated and padded to two whole words.
#VTP_NAME0 = $6E69616D                 ; 'm','a','i','n'
#VTP_NAME1 = $00000000

Procedure vtpW(v.i)
  PokeL(vtpBuf + (vtpN * 4), v)
  vtpN = vtpN + 1
EndProcedure

; The texture fixtures are kept beside the opcode declarations. These two
; builders are defined below them, before the shared assembler helpers' bodies.
Declare vtpIns(op.i, n.i)
Declare vtpHeader(bound.i)

; ----------------------------------------------------------------------
;  The TEXTURE-COORDINATE vertex shader:
;      layout(location = 0) in vec2 inPosition;
;      layout(location = 1) in vec2 inUv;
;      layout(location = 0) out vec2 vUv;
; ----------------------------------------------------------------------
Procedure.i vtpBuildVsD()
  vtpBuf = @vtpVsD[0]
  vtpHeader(28)
  vtpIns(#VTP_OpCapability, 1) : vtpW(#VTP_CapShader)
  vtpIns(#VTP_OpMemoryModel, 2) : vtpW(#VTP_AddrLogical) : vtpW(#VTP_MemGLSL450)
  vtpIns(#VTP_OpEntryPoint, 8) : vtpW(#VTP_EmVertex) : vtpW(19) : vtpW(#VTP_NAME0) : vtpW(#VTP_NAME1) : vtpW(15) : vtpW(16) : vtpW(17) : vtpW(18)
  vtpIns(#VTP_OpMemberDecorate, 4) : vtpW(9) : vtpW(0) : vtpW(#VTP_DecBuiltIn) : vtpW(#VTP_BuiltInPosition)
  vtpIns(#VTP_OpDecorate, 2) : vtpW(9) : vtpW(#VTP_DecBlock)
  vtpIns(#VTP_OpDecorate, 3) : vtpW(15) : vtpW(#VTP_DecLocation) : vtpW(0)
  vtpIns(#VTP_OpDecorate, 3) : vtpW(16) : vtpW(#VTP_DecLocation) : vtpW(1)
  vtpIns(#VTP_OpDecorate, 3) : vtpW(17) : vtpW(#VTP_DecLocation) : vtpW(0)
  vtpIns(#VTP_OpTypeVoid, 1) : vtpW(1)
  vtpIns(#VTP_OpTypeFunction, 2) : vtpW(2) : vtpW(1)
  vtpIns(#VTP_OpTypeFloat, 2) : vtpW(3) : vtpW(32)
  vtpIns(#VTP_OpTypeVector, 3) : vtpW(4) : vtpW(3) : vtpW(2)
  vtpIns(#VTP_OpTypeVector, 3) : vtpW(5) : vtpW(3) : vtpW(4)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(6) : vtpW(#VTP_ScInput) : vtpW(4)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(7) : vtpW(#VTP_ScInput) : vtpW(4)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(8) : vtpW(#VTP_ScOutput) : vtpW(4)
  vtpIns(#VTP_OpTypeStruct, 2) : vtpW(9) : vtpW(5)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(10) : vtpW(#VTP_ScOutput) : vtpW(9)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(27) : vtpW(#VTP_ScOutput) : vtpW(5)
  vtpIns(#VTP_OpTypeInt, 3) : vtpW(11) : vtpW(32) : vtpW(1)
  vtpIns(#VTP_OpConstant, 3) : vtpW(11) : vtpW(12) : vtpW(0)
  vtpIns(#VTP_OpConstant, 3) : vtpW(3) : vtpW(13) : vtpW(#VTP_SPV_F_ZERO)
  vtpIns(#VTP_OpConstant, 3) : vtpW(3) : vtpW(14) : vtpW(#VTP_SPV_F_ONE)
  vtpIns(#VTP_OpVariable, 3) : vtpW(6) : vtpW(15) : vtpW(#VTP_ScInput)
  vtpIns(#VTP_OpVariable, 3) : vtpW(7) : vtpW(16) : vtpW(#VTP_ScInput)
  vtpIns(#VTP_OpVariable, 3) : vtpW(8) : vtpW(17) : vtpW(#VTP_ScOutput)
  vtpIns(#VTP_OpVariable, 3) : vtpW(10) : vtpW(18) : vtpW(#VTP_ScOutput)
  vtpIns(#VTP_OpFunction, 4) : vtpW(1) : vtpW(19) : vtpW(0) : vtpW(2)
  vtpIns(#VTP_OpLabel, 1) : vtpW(20)
  vtpIns(#VTP_OpLoad, 3) : vtpW(4) : vtpW(21) : vtpW(15)
  vtpIns(#VTP_OpCompositeExtract, 4) : vtpW(3) : vtpW(22) : vtpW(21) : vtpW(0)
  vtpIns(#VTP_OpCompositeExtract, 4) : vtpW(3) : vtpW(23) : vtpW(21) : vtpW(1)
  vtpIns(#VTP_OpCompositeConstruct, 6) : vtpW(5) : vtpW(24) : vtpW(22) : vtpW(23) : vtpW(13) : vtpW(14)
  vtpIns(#VTP_OpAccessChain, 4) : vtpW(27) : vtpW(25) : vtpW(18) : vtpW(12)
  vtpIns(#VTP_OpStore, 2) : vtpW(25) : vtpW(24)
  vtpIns(#VTP_OpLoad, 3) : vtpW(4) : vtpW(26) : vtpW(16)
  vtpIns(#VTP_OpStore, 2) : vtpW(17) : vtpW(26)
  vtpIns(#VTP_OpReturn, 0)
  vtpIns(#VTP_OpFunctionEnd, 0)
  ProcedureReturn vtpN * 4
EndProcedure

; ----------------------------------------------------------------------
;  The COMBINED-SAMPLER fragment shader:
;      layout(set = 0, binding = 0) uniform sampler2D tex;
;      layout(location = 0) in vec2 vUv;
;      layout(location = 0) out vec4 outColour;
;      void main() { outColour = texture(tex, vUv); }
; ----------------------------------------------------------------------
Procedure.i vtpBuildFsD()
  vtpBuf = @vtpFsD[0]
  vtpHeader(19)
  vtpIns(#VTP_OpCapability, 1) : vtpW(#VTP_CapShader)
  vtpIns(#VTP_OpMemoryModel, 2) : vtpW(#VTP_AddrLogical) : vtpW(#VTP_MemGLSL450)
  vtpIns(#VTP_OpEntryPoint, 6) : vtpW(#VTP_EmFragment) : vtpW(14) : vtpW(#VTP_NAME0) : vtpW(#VTP_NAME1) : vtpW(12) : vtpW(13)
  vtpIns(#VTP_OpExecutionMode, 2) : vtpW(14) : vtpW(#VTP_ModeOriginUpperLeft)
  vtpIns(#VTP_OpDecorate, 3) : vtpW(11) : vtpW(#VTP_DecDescriptorSet) : vtpW(0)
  vtpIns(#VTP_OpDecorate, 3) : vtpW(11) : vtpW(#VTP_DecBinding) : vtpW(0)
  vtpIns(#VTP_OpDecorate, 3) : vtpW(12) : vtpW(#VTP_DecLocation) : vtpW(0)
  vtpIns(#VTP_OpDecorate, 3) : vtpW(13) : vtpW(#VTP_DecLocation) : vtpW(0)
  vtpIns(#VTP_OpTypeVoid, 1) : vtpW(1)
  vtpIns(#VTP_OpTypeFunction, 2) : vtpW(2) : vtpW(1)
  vtpIns(#VTP_OpTypeFloat, 2) : vtpW(3) : vtpW(32)
  vtpIns(#VTP_OpTypeVector, 3) : vtpW(4) : vtpW(3) : vtpW(2)
  vtpIns(#VTP_OpTypeVector, 3) : vtpW(5) : vtpW(3) : vtpW(4)
  vtpIns(#VTP_OpTypeImage, 8) : vtpW(6) : vtpW(3) : vtpW(1) : vtpW(0) : vtpW(0) : vtpW(0) : vtpW(1) : vtpW(0)
  vtpIns(#VTP_OpTypeSampledImage, 2) : vtpW(7) : vtpW(6)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(8) : vtpW(#VTP_ScUniformConstant) : vtpW(7)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(9) : vtpW(#VTP_ScInput) : vtpW(4)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(10) : vtpW(#VTP_ScOutput) : vtpW(5)
  vtpIns(#VTP_OpVariable, 3) : vtpW(8) : vtpW(11) : vtpW(#VTP_ScUniformConstant)
  vtpIns(#VTP_OpVariable, 3) : vtpW(9) : vtpW(12) : vtpW(#VTP_ScInput)
  vtpIns(#VTP_OpVariable, 3) : vtpW(10) : vtpW(13) : vtpW(#VTP_ScOutput)
  vtpIns(#VTP_OpFunction, 4) : vtpW(1) : vtpW(14) : vtpW(0) : vtpW(2)
  vtpIns(#VTP_OpLabel, 1) : vtpW(15)
  vtpIns(#VTP_OpLoad, 3) : vtpW(7) : vtpW(16) : vtpW(11)
  vtpIns(#VTP_OpLoad, 3) : vtpW(4) : vtpW(17) : vtpW(12)
  vtpIns(#VTP_OpImageSampleImplicitLod, 4) : vtpW(5) : vtpW(18) : vtpW(16) : vtpW(17)
  vtpIns(#VTP_OpStore, 2) : vtpW(13) : vtpW(18)
  vtpIns(#VTP_OpReturn, 0)
  vtpIns(#VTP_OpFunctionEnd, 0)
  ProcedureReturn vtpN * 4
EndProcedure

; One instruction header: `n` is the number of operand words after it.
Procedure vtpIns(op.i, n.i)
  vtpW(((n + 1) << 16) | op)
EndProcedure

Procedure vtpHeader(bound.i)
  vtpN = 0
  vtpW(#VTP_SPV_MAGIC)
  vtpW(#VTP_SPV_VERSION)
  vtpW(0)
  vtpW(bound)
  vtpW(0)
EndProcedure

; ----------------------------------------------------------------------
;  The POSITION-ONLY vertex shader:
;      layout(location = 0) in vec2 inPosition;
;      void main() { gl_Position = vec4(inPosition.x, inPosition.y,
;                                       0.0, 1.0); }
; ----------------------------------------------------------------------
Procedure.i vtpBuildVsA()
  vtpBuf = @vtpVsA[0]
  vtpHeader(23)
  vtpIns(#VTP_OpCapability, 1) : vtpW(#VTP_CapShader)
  vtpIns(#VTP_OpMemoryModel, 2) : vtpW(#VTP_AddrLogical) : vtpW(#VTP_MemGLSL450)
  vtpIns(#VTP_OpEntryPoint, 6) : vtpW(#VTP_EmVertex) : vtpW(16) : vtpW(#VTP_NAME0) : vtpW(#VTP_NAME1) : vtpW(13) : vtpW(14)
  vtpIns(#VTP_OpMemberDecorate, 4) : vtpW(8) : vtpW(0) : vtpW(#VTP_DecBuiltIn) : vtpW(#VTP_BuiltInPosition)
  vtpIns(#VTP_OpDecorate, 2) : vtpW(8) : vtpW(#VTP_DecBlock)
  vtpIns(#VTP_OpDecorate, 3) : vtpW(13) : vtpW(#VTP_DecLocation) : vtpW(0)
  vtpIns(#VTP_OpTypeVoid, 1) : vtpW(1)
  vtpIns(#VTP_OpTypeFunction, 2) : vtpW(2) : vtpW(1)
  vtpIns(#VTP_OpTypeFloat, 2) : vtpW(3) : vtpW(32)
  vtpIns(#VTP_OpTypeVector, 3) : vtpW(4) : vtpW(3) : vtpW(2)
  vtpIns(#VTP_OpTypeVector, 3) : vtpW(5) : vtpW(3) : vtpW(4)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(6) : vtpW(#VTP_ScInput) : vtpW(4)
  vtpIns(#VTP_OpTypeStruct, 2) : vtpW(8) : vtpW(5)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(9) : vtpW(#VTP_ScOutput) : vtpW(8)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(7) : vtpW(#VTP_ScOutput) : vtpW(5)
  vtpIns(#VTP_OpTypeInt, 3) : vtpW(10) : vtpW(32) : vtpW(1)
  vtpIns(#VTP_OpConstant, 3) : vtpW(10) : vtpW(11) : vtpW(0)
  vtpIns(#VTP_OpConstant, 3) : vtpW(3) : vtpW(12) : vtpW(#VTP_SPV_F_ZERO)
  vtpIns(#VTP_OpConstant, 3) : vtpW(3) : vtpW(15) : vtpW(#VTP_SPV_F_ONE)
  vtpIns(#VTP_OpVariable, 3) : vtpW(6) : vtpW(13) : vtpW(#VTP_ScInput)
  vtpIns(#VTP_OpVariable, 3) : vtpW(9) : vtpW(14) : vtpW(#VTP_ScOutput)
  vtpIns(#VTP_OpFunction, 4) : vtpW(1) : vtpW(16) : vtpW(0) : vtpW(2)
  vtpIns(#VTP_OpLabel, 1) : vtpW(17)
  vtpIns(#VTP_OpLoad, 3) : vtpW(4) : vtpW(18) : vtpW(13)
  vtpIns(#VTP_OpCompositeExtract, 4) : vtpW(3) : vtpW(19) : vtpW(18) : vtpW(0)
  vtpIns(#VTP_OpCompositeExtract, 4) : vtpW(3) : vtpW(20) : vtpW(18) : vtpW(1)
  vtpIns(#VTP_OpCompositeConstruct, 6) : vtpW(5) : vtpW(21) : vtpW(19) : vtpW(20) : vtpW(12) : vtpW(15)
  vtpIns(#VTP_OpAccessChain, 4) : vtpW(7) : vtpW(22) : vtpW(14) : vtpW(11)
  vtpIns(#VTP_OpStore, 2) : vtpW(22) : vtpW(21)
  vtpIns(#VTP_OpReturn, 0)
  vtpIns(#VTP_OpFunctionEnd, 0)
  ProcedureReturn vtpN * 4
EndProcedure

; ----------------------------------------------------------------------
;  The PUSH-CONSTANT fragment shader:
;      layout(push_constant) uniform P { vec4 colour; } pc;
;      layout(location = 0) out vec4 outColour;
;      void main() { outColour = pc.colour; }
; ----------------------------------------------------------------------
Procedure.i vtpBuildFsA()
  vtpBuf = @vtpFsA[0]
  vtpHeader(17)
  vtpIns(#VTP_OpCapability, 1) : vtpW(#VTP_CapShader)
  vtpIns(#VTP_OpMemoryModel, 2) : vtpW(#VTP_AddrLogical) : vtpW(#VTP_MemGLSL450)
  vtpIns(#VTP_OpEntryPoint, 5) : vtpW(#VTP_EmFragment) : vtpW(13) : vtpW(#VTP_NAME0) : vtpW(#VTP_NAME1) : vtpW(9)
  vtpIns(#VTP_OpExecutionMode, 2) : vtpW(13) : vtpW(#VTP_ModeOriginUpperLeft)
  vtpIns(#VTP_OpDecorate, 2) : vtpW(5) : vtpW(#VTP_DecBlock)
  vtpIns(#VTP_OpMemberDecorate, 4) : vtpW(5) : vtpW(0) : vtpW(#VTP_DecOffset) : vtpW(0)
  vtpIns(#VTP_OpDecorate, 3) : vtpW(9) : vtpW(#VTP_DecLocation) : vtpW(0)
  vtpIns(#VTP_OpTypeVoid, 1) : vtpW(1)
  vtpIns(#VTP_OpTypeFunction, 2) : vtpW(2) : vtpW(1)
  vtpIns(#VTP_OpTypeFloat, 2) : vtpW(3) : vtpW(32)
  vtpIns(#VTP_OpTypeVector, 3) : vtpW(4) : vtpW(3) : vtpW(4)
  vtpIns(#VTP_OpTypeStruct, 2) : vtpW(5) : vtpW(4)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(6) : vtpW(#VTP_ScPushConstant) : vtpW(5)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(7) : vtpW(#VTP_ScOutput) : vtpW(4)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(12) : vtpW(#VTP_ScPushConstant) : vtpW(4)
  vtpIns(#VTP_OpTypeInt, 3) : vtpW(10) : vtpW(32) : vtpW(1)
  vtpIns(#VTP_OpConstant, 3) : vtpW(10) : vtpW(11) : vtpW(0)
  vtpIns(#VTP_OpVariable, 3) : vtpW(6) : vtpW(8) : vtpW(#VTP_ScPushConstant)
  vtpIns(#VTP_OpVariable, 3) : vtpW(7) : vtpW(9) : vtpW(#VTP_ScOutput)
  vtpIns(#VTP_OpFunction, 4) : vtpW(1) : vtpW(13) : vtpW(0) : vtpW(2)
  vtpIns(#VTP_OpLabel, 1) : vtpW(14)
  vtpIns(#VTP_OpAccessChain, 4) : vtpW(12) : vtpW(15) : vtpW(8) : vtpW(11)
  vtpIns(#VTP_OpLoad, 3) : vtpW(4) : vtpW(16) : vtpW(15)
  vtpIns(#VTP_OpStore, 2) : vtpW(9) : vtpW(16)
  vtpIns(#VTP_OpReturn, 0)
  vtpIns(#VTP_OpFunctionEnd, 0)
  ProcedureReturn vtpN * 4
EndProcedure

; ----------------------------------------------------------------------
;  The PASS-THROUGH vertex shader:
;      layout(location = 0) in vec2 inPosition;
;      layout(location = 1) in vec4 inColour;
;      layout(location = 0) out vec4 vColour;
;      void main() { gl_Position = vec4(inPosition.x, inPosition.y,
;                                       0.0, 1.0);
;                    vColour = inColour; }
; ----------------------------------------------------------------------
Procedure.i vtpBuildVsB()
  vtpBuf = @vtpVsB[0]
  vtpHeader(27)
  vtpIns(#VTP_OpCapability, 1) : vtpW(#VTP_CapShader)
  vtpIns(#VTP_OpMemoryModel, 2) : vtpW(#VTP_AddrLogical) : vtpW(#VTP_MemGLSL450)
  vtpIns(#VTP_OpEntryPoint, 8) : vtpW(#VTP_EmVertex) : vtpW(19) : vtpW(#VTP_NAME0) : vtpW(#VTP_NAME1) : vtpW(15) : vtpW(16) : vtpW(17) : vtpW(18)
  vtpIns(#VTP_OpMemberDecorate, 4) : vtpW(9) : vtpW(0) : vtpW(#VTP_DecBuiltIn) : vtpW(#VTP_BuiltInPosition)
  vtpIns(#VTP_OpDecorate, 2) : vtpW(9) : vtpW(#VTP_DecBlock)
  vtpIns(#VTP_OpDecorate, 3) : vtpW(15) : vtpW(#VTP_DecLocation) : vtpW(0)
  vtpIns(#VTP_OpDecorate, 3) : vtpW(16) : vtpW(#VTP_DecLocation) : vtpW(1)
  vtpIns(#VTP_OpDecorate, 3) : vtpW(17) : vtpW(#VTP_DecLocation) : vtpW(0)
  vtpIns(#VTP_OpTypeVoid, 1) : vtpW(1)
  vtpIns(#VTP_OpTypeFunction, 2) : vtpW(2) : vtpW(1)
  vtpIns(#VTP_OpTypeFloat, 2) : vtpW(3) : vtpW(32)
  vtpIns(#VTP_OpTypeVector, 3) : vtpW(4) : vtpW(3) : vtpW(2)
  vtpIns(#VTP_OpTypeVector, 3) : vtpW(5) : vtpW(3) : vtpW(4)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(6) : vtpW(#VTP_ScInput) : vtpW(4)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(7) : vtpW(#VTP_ScInput) : vtpW(5)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(8) : vtpW(#VTP_ScOutput) : vtpW(5)
  vtpIns(#VTP_OpTypeStruct, 2) : vtpW(9) : vtpW(5)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(10) : vtpW(#VTP_ScOutput) : vtpW(9)
  vtpIns(#VTP_OpTypeInt, 3) : vtpW(11) : vtpW(32) : vtpW(1)
  vtpIns(#VTP_OpConstant, 3) : vtpW(11) : vtpW(12) : vtpW(0)
  vtpIns(#VTP_OpConstant, 3) : vtpW(3) : vtpW(13) : vtpW(#VTP_SPV_F_ZERO)
  vtpIns(#VTP_OpConstant, 3) : vtpW(3) : vtpW(14) : vtpW(#VTP_SPV_F_ONE)
  vtpIns(#VTP_OpVariable, 3) : vtpW(6) : vtpW(15) : vtpW(#VTP_ScInput)
  vtpIns(#VTP_OpVariable, 3) : vtpW(7) : vtpW(16) : vtpW(#VTP_ScInput)
  vtpIns(#VTP_OpVariable, 3) : vtpW(8) : vtpW(17) : vtpW(#VTP_ScOutput)
  vtpIns(#VTP_OpVariable, 3) : vtpW(10) : vtpW(18) : vtpW(#VTP_ScOutput)
  vtpIns(#VTP_OpFunction, 4) : vtpW(1) : vtpW(19) : vtpW(0) : vtpW(2)
  vtpIns(#VTP_OpLabel, 1) : vtpW(20)
  vtpIns(#VTP_OpLoad, 3) : vtpW(4) : vtpW(21) : vtpW(15)
  vtpIns(#VTP_OpCompositeExtract, 4) : vtpW(3) : vtpW(22) : vtpW(21) : vtpW(0)
  vtpIns(#VTP_OpCompositeExtract, 4) : vtpW(3) : vtpW(23) : vtpW(21) : vtpW(1)
  vtpIns(#VTP_OpCompositeConstruct, 6) : vtpW(5) : vtpW(24) : vtpW(22) : vtpW(23) : vtpW(13) : vtpW(14)
  vtpIns(#VTP_OpAccessChain, 4) : vtpW(8) : vtpW(25) : vtpW(18) : vtpW(12)
  vtpIns(#VTP_OpStore, 2) : vtpW(25) : vtpW(24)
  vtpIns(#VTP_OpLoad, 3) : vtpW(5) : vtpW(26) : vtpW(16)
  vtpIns(#VTP_OpStore, 2) : vtpW(17) : vtpW(26)
  vtpIns(#VTP_OpReturn, 0)
  vtpIns(#VTP_OpFunctionEnd, 0)
  ProcedureReturn vtpN * 4
EndProcedure

; Per-vertex three-component XY rows and perspective multiply for the pyramid.
Procedure.i vtpEmitVsBScaled(scalarTranslation.i)
  Define xInputType.i = 4, xScale.i = 29, xShear.i = 30
  If scalarTranslation
    xInputType = 3 : xScale = 39 : xShear = 13
  EndIf
  vtpBuf = @vtpVsBScaled[0]
  Define bound.i = 55, entryWords.i = 10, translationFactor.i = 34, finalX.i = 46
CompilerIf Defined(VIP_VERTEX_INDEX, #PB_Constant)
  bound = 61 : entryWords = 11 : translationFactor = 14 : finalX = 60
CompilerEndIf
  vtpHeader(bound)
  vtpIns(#VTP_OpCapability, 1) : vtpW(#VTP_CapShader)
  vtpIns(#VTP_OpMemoryModel, 2) : vtpW(#VTP_AddrLogical) : vtpW(#VTP_MemGLSL450)
  vtpIns(#VTP_OpEntryPoint, entryWords) : vtpW(#VTP_EmVertex) : vtpW(19) : vtpW(#VTP_NAME0) : vtpW(#VTP_NAME1) : vtpW(15) : vtpW(16) : vtpW(17) : vtpW(18) : vtpW(27) : vtpW(33)
CompilerIf Defined(VIP_VERTEX_INDEX, #PB_Constant)
  vtpW(56)
  vtpIns(#VTP_OpDecorate, 3) : vtpW(56) : vtpW(#VTP_DecBuiltIn) : vtpW(#SpvBuiltInVertexIndex)
CompilerEndIf
  vtpIns(#VTP_OpMemberDecorate, 4) : vtpW(9) : vtpW(0) : vtpW(#VTP_DecBuiltIn) : vtpW(#VTP_BuiltInPosition)
  vtpIns(#VTP_OpDecorate, 2) : vtpW(9) : vtpW(#VTP_DecBlock)
  vtpIns(#VTP_OpDecorate, 3) : vtpW(15) : vtpW(#VTP_DecLocation) : vtpW(0)
  vtpIns(#VTP_OpDecorate, 3) : vtpW(16) : vtpW(#VTP_DecLocation) : vtpW(1)
  vtpIns(#VTP_OpDecorate, 3) : vtpW(17) : vtpW(#VTP_DecLocation) : vtpW(0)
  vtpIns(#VTP_OpDecorate, 3) : vtpW(27) : vtpW(#VTP_DecLocation) : vtpW(2)
  vtpIns(#VTP_OpDecorate, 3) : vtpW(33) : vtpW(#VTP_DecLocation) : vtpW(3)
  vtpIns(#VTP_OpTypeVoid, 1) : vtpW(1)
  vtpIns(#VTP_OpTypeFunction, 2) : vtpW(2) : vtpW(1)
  vtpIns(#VTP_OpTypeFloat, 2) : vtpW(3) : vtpW(32)
  vtpIns(#VTP_OpTypeVector, 3) : vtpW(4) : vtpW(3) : vtpW(3)
  vtpIns(#VTP_OpTypeVector, 3) : vtpW(5) : vtpW(3) : vtpW(4)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(6) : vtpW(#VTP_ScInput) : vtpW(5)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(7) : vtpW(#VTP_ScInput) : vtpW(5)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(54) : vtpW(#VTP_ScInput) : vtpW(xInputType)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(53) : vtpW(#VTP_ScInput) : vtpW(4)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(8) : vtpW(#VTP_ScOutput) : vtpW(5)
  vtpIns(#VTP_OpTypeStruct, 2) : vtpW(9) : vtpW(5)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(10) : vtpW(#VTP_ScOutput) : vtpW(9)
  vtpIns(#VTP_OpTypeInt, 3) : vtpW(11) : vtpW(32) : vtpW(1)
CompilerIf Defined(VIP_VERTEX_INDEX, #PB_Constant)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(55) : vtpW(#VTP_ScInput) : vtpW(11)
  vtpIns(#VTP_OpVariable, 3) : vtpW(55) : vtpW(56) : vtpW(#VTP_ScInput)
CompilerEndIf
  vtpIns(#VTP_OpConstant, 3) : vtpW(11) : vtpW(12) : vtpW(0)
  vtpIns(#VTP_OpConstant, 3) : vtpW(3) : vtpW(13) : vtpW(#VTP_SPV_F_ZERO)
  vtpIns(#VTP_OpConstant, 3) : vtpW(3) : vtpW(14) : vtpW(#VTP_SPV_F_ONE)
  vtpIns(#VTP_OpVariable, 3) : vtpW(6) : vtpW(15) : vtpW(#VTP_ScInput)
  vtpIns(#VTP_OpVariable, 3) : vtpW(7) : vtpW(16) : vtpW(#VTP_ScInput)
  vtpIns(#VTP_OpVariable, 3) : vtpW(8) : vtpW(17) : vtpW(#VTP_ScOutput)
  vtpIns(#VTP_OpVariable, 3) : vtpW(10) : vtpW(18) : vtpW(#VTP_ScOutput)
  vtpIns(#VTP_OpVariable, 3) : vtpW(54) : vtpW(27) : vtpW(#VTP_ScInput)
  vtpIns(#VTP_OpVariable, 3) : vtpW(53) : vtpW(33) : vtpW(#VTP_ScInput)
  vtpIns(#VTP_OpFunction, 4) : vtpW(1) : vtpW(19) : vtpW(0) : vtpW(2)
  vtpIns(#VTP_OpLabel, 1) : vtpW(20)
  vtpIns(#VTP_OpLoad, 3) : vtpW(5) : vtpW(21) : vtpW(15)
  vtpIns(#VTP_OpCompositeExtract, 4) : vtpW(3) : vtpW(22) : vtpW(21) : vtpW(0)
  vtpIns(#VTP_OpCompositeExtract, 4) : vtpW(3) : vtpW(23) : vtpW(21) : vtpW(1)
  vtpIns(#VTP_OpCompositeExtract, 4) : vtpW(3) : vtpW(34) : vtpW(21) : vtpW(2)
  vtpIns(#VTP_OpCompositeExtract, 4) : vtpW(3) : vtpW(35) : vtpW(21) : vtpW(3)
  If scalarTranslation
    vtpIns(#VTP_OpLoad, 3) : vtpW(3) : vtpW(36) : vtpW(27)
  Else
    vtpIns(#VTP_OpLoad, 3) : vtpW(4) : vtpW(28) : vtpW(27)
    vtpIns(#VTP_OpCompositeExtract, 4) : vtpW(3) : vtpW(29) : vtpW(28) : vtpW(0)
    vtpIns(#VTP_OpCompositeExtract, 4) : vtpW(3) : vtpW(30) : vtpW(28) : vtpW(1)
    vtpIns(#VTP_OpCompositeExtract, 4) : vtpW(3) : vtpW(36) : vtpW(28) : vtpW(2)
  EndIf
  vtpIns(#VTP_OpLoad, 3) : vtpW(4) : vtpW(37) : vtpW(33)
  vtpIns(#VTP_OpCompositeExtract, 4) : vtpW(3) : vtpW(38) : vtpW(37) : vtpW(0)
  vtpIns(#VTP_OpCompositeExtract, 4) : vtpW(3) : vtpW(39) : vtpW(37) : vtpW(1)
  vtpIns(#VTP_OpCompositeExtract, 4) : vtpW(3) : vtpW(40) : vtpW(37) : vtpW(2)
  vtpIns(#VTP_OpFMul, 4) : vtpW(3) : vtpW(41) : vtpW(22) : vtpW(xScale)
  vtpIns(#VTP_OpFMul, 4) : vtpW(3) : vtpW(42) : vtpW(23) : vtpW(xShear)
  vtpIns(#VTP_OpFMul, 4) : vtpW(3) : vtpW(43) : vtpW(translationFactor) : vtpW(36)
  vtpIns(#VTP_OpFAdd, 4) : vtpW(3) : vtpW(44) : vtpW(41) : vtpW(42)
  vtpIns(#VTP_OpFAdd, 4) : vtpW(3) : vtpW(45) : vtpW(44) : vtpW(43)
  vtpIns(#VTP_OpFMul, 4) : vtpW(3) : vtpW(46) : vtpW(45) : vtpW(35)
  vtpIns(#VTP_OpFMul, 4) : vtpW(3) : vtpW(47) : vtpW(22) : vtpW(38)
  vtpIns(#VTP_OpFMul, 4) : vtpW(3) : vtpW(48) : vtpW(23) : vtpW(39)
  vtpIns(#VTP_OpFMul, 4) : vtpW(3) : vtpW(49) : vtpW(translationFactor) : vtpW(40)
  vtpIns(#VTP_OpFAdd, 4) : vtpW(3) : vtpW(50) : vtpW(47) : vtpW(48)
  vtpIns(#VTP_OpFAdd, 4) : vtpW(3) : vtpW(51) : vtpW(50) : vtpW(49)
  vtpIns(#VTP_OpFMul, 4) : vtpW(3) : vtpW(52) : vtpW(51) : vtpW(35)
CompilerIf Defined(VIP_VERTEX_INDEX, #PB_Constant)
  ; Move X by the error between the fetched system value and the expected index in position.z.
  vtpIns(#VTP_OpLoad, 3) : vtpW(11) : vtpW(57) : vtpW(56)
  vtpIns(#SpvOpConvertSToF, 3) : vtpW(3) : vtpW(58) : vtpW(57)
  vtpIns(#SpvOpFSub, 4) : vtpW(3) : vtpW(59) : vtpW(58) : vtpW(34)
  vtpIns(#VTP_OpFAdd, 4) : vtpW(3) : vtpW(60) : vtpW(46) : vtpW(59)
CompilerEndIf
  vtpIns(#VTP_OpCompositeConstruct, 6) : vtpW(5) : vtpW(24) : vtpW(finalX) : vtpW(52) : vtpW(13) : vtpW(14)
  vtpIns(#VTP_OpAccessChain, 4) : vtpW(8) : vtpW(25) : vtpW(18) : vtpW(12)
  vtpIns(#VTP_OpStore, 2) : vtpW(25) : vtpW(24)
  vtpIns(#VTP_OpLoad, 3) : vtpW(5) : vtpW(26) : vtpW(16)
  vtpIns(#VTP_OpStore, 2) : vtpW(17) : vtpW(26)
  vtpIns(#VTP_OpReturn, 0)
  vtpIns(#VTP_OpFunctionEnd, 0)
  ProcedureReturn vtpN * 4
EndProcedure

Procedure.i vtpBuildVsBScaled()
  ProcedureReturn vtpEmitVsBScaled(0)
EndProcedure

; ----------------------------------------------------------------------
;  The INTERPOLATED fragment shader:
;      layout(location = 0) in vec4 vColour;
;      layout(location = 0) out vec4 outColour;
;      void main() { outColour = vColour; }
; ----------------------------------------------------------------------
Procedure vtpFsBTypedHeader(bound.i, integerSignedness.i, fragCoord.i)
  vtpBuf = @vtpFsB[0]
  vtpHeader(bound)
  vtpIns(#VTP_OpCapability, 1) : vtpW(#VTP_CapShader)
  vtpIns(#VTP_OpMemoryModel, 2) : vtpW(#VTP_AddrLogical) : vtpW(#VTP_MemGLSL450)
  vtpIns(#VTP_OpEntryPoint, 6 + fragCoord) : vtpW(#VTP_EmFragment) : vtpW(9) : vtpW(#VTP_NAME0) : vtpW(#VTP_NAME1) : vtpW(7) : vtpW(8)
  If fragCoord : vtpW(20) : EndIf
  vtpIns(#VTP_OpExecutionMode, 2) : vtpW(9) : vtpW(#VTP_ModeOriginUpperLeft)
  vtpIns(#VTP_OpDecorate, 3) : vtpW(7) : vtpW(#VTP_DecLocation) : vtpW(0)
  vtpIns(#VTP_OpDecorate, 3) : vtpW(8) : vtpW(#VTP_DecLocation) : vtpW(0)
  If fragCoord : vtpIns(#VTP_OpDecorate, 3) : vtpW(20) : vtpW(#VTP_DecBuiltIn) : vtpW(#SpvBuiltInFragCoord) : EndIf
  vtpIns(#VTP_OpTypeVoid, 1) : vtpW(1)
  vtpIns(#VTP_OpTypeFunction, 2) : vtpW(2) : vtpW(1)
  vtpIns(#VTP_OpTypeFloat, 2) : vtpW(3) : vtpW(32)
  vtpIns(#VTP_OpTypeVector, 3) : vtpW(4) : vtpW(3) : vtpW(4)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(5) : vtpW(#VTP_ScInput) : vtpW(4)
  If integerSignedness >= 0
    vtpIns(#VTP_OpTypeInt, 3) : vtpW(12) : vtpW(32) : vtpW(integerSignedness)
    vtpIns(#VTP_OpTypePointer, 3) : vtpW(6) : vtpW(#VTP_ScOutput) : vtpW(12)
  Else
    vtpIns(#VTP_OpTypePointer, 3) : vtpW(6) : vtpW(#VTP_ScOutput) : vtpW(4)
  EndIf
  vtpIns(#VTP_OpVariable, 3) : vtpW(5) : vtpW(7) : vtpW(#VTP_ScInput)
  vtpIns(#VTP_OpVariable, 3) : vtpW(6) : vtpW(8) : vtpW(#VTP_ScOutput)
  If fragCoord : vtpIns(#VTP_OpVariable, 3) : vtpW(5) : vtpW(20) : vtpW(#VTP_ScInput) : EndIf
EndProcedure

Procedure vtpFsBHeader(bound.i)
  vtpFsBTypedHeader(bound,-1,0)
EndProcedure

Procedure.i vtpBuildFragCoordFs()
  ; The interpolated red component selects signed or unsigned conversion.
  ; Read X through the same component-pointer form used by buffer-view CTS.
  vtpFsBTypedHeader(30, 0, 1)
  vtpIns(#VTP_OpTypeBool,1) : vtpW(13)
  vtpIns(#VTP_OpTypePointer,3) : vtpW(14) : vtpW(#VTP_ScInput) : vtpW(3)
  vtpIns(#VTP_OpConstant,3) : vtpW(12) : vtpW(15) : vtpW(0)
  vtpIns(#VTP_OpConstant,3) : vtpW(3) : vtpW(16) : vtpW(0)
  vtpIns(#VTP_OpConstant,3) : vtpW(3) : vtpW(17) : vtpW($43000000)
  vtpIns(#VTP_OpFunction,4) : vtpW(1) : vtpW(9) : vtpW(0) : vtpW(2)
  vtpIns(#VTP_OpLabel,1) : vtpW(10)
  vtpIns(#VTP_OpLoad,3) : vtpW(4) : vtpW(11) : vtpW(7)
  vtpIns(#VTP_OpCompositeExtract,4) : vtpW(3) : vtpW(18) : vtpW(11) : vtpW(0)
  vtpIns(#VTP_OpFOrdGreaterThan,4) : vtpW(13) : vtpW(19) : vtpW(18) : vtpW(16)
  vtpIns(#SpvOpAccessChain,4) : vtpW(14) : vtpW(21) : vtpW(20) : vtpW(15)
  vtpIns(#VTP_OpLoad,3) : vtpW(3) : vtpW(22) : vtpW(21)
  vtpIns(#SpvOpFSub,4) : vtpW(3) : vtpW(23) : vtpW(22) : vtpW(17)
  vtpIns(#SpvOpConvertFToS,3) : vtpW(12) : vtpW(24) : vtpW(23)
  vtpIns(#SpvOpConvertFToU,3) : vtpW(12) : vtpW(25) : vtpW(22)
  vtpIns(#VTP_OpSelect,5) : vtpW(12) : vtpW(26) : vtpW(19) : vtpW(24) : vtpW(25)
  vtpIns(#VTP_OpStore,2) : vtpW(8) : vtpW(26)
  vtpIns(#VTP_OpReturn,0) : vtpIns(#VTP_OpFunctionEnd,0)
  ProcedureReturn vtpN*4
EndProcedure

Procedure.i vtpBuildIntegerTargetFsValues(signedness.i,firstValue.i,secondValue.i)
  vtpFsBTypedHeader(21,signedness,0)
  vtpIns(#VTP_OpTypeBool,1) : vtpW(13)
  vtpIns(#VTP_OpConstant,3) : vtpW(3) : vtpW(14) : vtpW(0)
  vtpIns(#VTP_OpConstant,3) : vtpW(12) : vtpW(15) : vtpW(firstValue)
  vtpIns(#VTP_OpConstant,3) : vtpW(12) : vtpW(16) : vtpW(secondValue)
  vtpIns(#VTP_OpFunction,4) : vtpW(1) : vtpW(9) : vtpW(0) : vtpW(2)
  vtpIns(#VTP_OpLabel,1) : vtpW(10)
  vtpIns(#VTP_OpLoad,3) : vtpW(4) : vtpW(11) : vtpW(7)
  vtpIns(#VTP_OpCompositeExtract,4) : vtpW(3) : vtpW(17) : vtpW(11) : vtpW(0)
  vtpIns(#VTP_OpFOrdGreaterThan,4) : vtpW(13) : vtpW(18) : vtpW(17) : vtpW(14)
  vtpIns(#VTP_OpSelect,5) : vtpW(12) : vtpW(19) : vtpW(18) : vtpW(15) : vtpW(16)
  vtpIns(#VTP_OpStore,2) : vtpW(8) : vtpW(19)
  vtpIns(#VTP_OpReturn,0) : vtpIns(#VTP_OpFunctionEnd,0)
  ProcedureReturn vtpN*4
EndProcedure

Procedure.i vtpBuildIntegerTargetFs(signedness.i)
  ProcedureReturn vtpBuildIntegerTargetFsValues(signedness,$FEDCBA98,$1234ABCD)
EndProcedure

Procedure.i vtpEmitFsB(integerCompare.i)
  If integerCompare : vtpFsBHeader(35) : Else : vtpFsBHeader(12) : EndIf
  If integerCompare
    vtpIns(#VTP_OpTypeInt,3) : vtpW(12) : vtpW(32) : vtpW(1)
    vtpIns(#VTP_OpTypeInt,3) : vtpW(13) : vtpW(32) : vtpW(0)
    vtpIns(#VTP_OpTypeBool,1) : vtpW(14)
    vtpIns(#VTP_OpTypeVector,3) : vtpW(15) : vtpW(12) : vtpW(2)
    vtpIns(#VTP_OpTypeVector,3) : vtpW(16) : vtpW(13) : vtpW(2)
    vtpIns(#VTP_OpTypeVector,3) : vtpW(17) : vtpW(14) : vtpW(2)
    vtpIns(#VTP_OpTypeVector,3) : vtpW(18) : vtpW(14) : vtpW(4)
    vtpIns(#VTP_OpConstant,3) : vtpW(12) : vtpW(19) : vtpW($80000000)
    vtpIns(#VTP_OpConstant,3) : vtpW(13) : vtpW(20) : vtpW($80000000)
    vtpIns(#VTP_OpConstant,3) : vtpW(13) : vtpW(21) : vtpW($80000001)
    vtpIns(#VTP_OpConstantComposite,4) : vtpW(15) : vtpW(22) : vtpW(19) : vtpW(19)
    vtpIns(#VTP_OpConstantComposite,4) : vtpW(16) : vtpW(23) : vtpW(20) : vtpW(21)
    vtpIns(#VTP_OpConstant,3) : vtpW(3) : vtpW(24) : vtpW(0)
    vtpIns(#VTP_OpConstant,3) : vtpW(3) : vtpW(25) : vtpW($3F800000)
    vtpIns(#VTP_OpConstantComposite,6) : vtpW(4) : vtpW(26) : vtpW(25) : vtpW(24) : vtpW(25) : vtpW(24)
  EndIf
  vtpIns(#VTP_OpFunction, 4) : vtpW(1) : vtpW(9) : vtpW(0) : vtpW(2)
  vtpIns(#VTP_OpLabel, 1) : vtpW(10)
  vtpIns(#VTP_OpLoad, 3) : vtpW(4) : vtpW(11) : vtpW(7)
  If integerCompare
    vtpIns(#VTP_OpIEqual,4) : vtpW(17) : vtpW(27) : vtpW(22) : vtpW(23)
    vtpIns(#VTP_OpINotEqual,4) : vtpW(17) : vtpW(28) : vtpW(22) : vtpW(23)
    vtpIns(#VTP_OpCompositeExtract,4) : vtpW(14) : vtpW(29) : vtpW(27) : vtpW(0)
    vtpIns(#VTP_OpCompositeExtract,4) : vtpW(14) : vtpW(30) : vtpW(27) : vtpW(1)
    vtpIns(#VTP_OpCompositeExtract,4) : vtpW(14) : vtpW(31) : vtpW(28) : vtpW(0)
    vtpIns(#VTP_OpCompositeExtract,4) : vtpW(14) : vtpW(32) : vtpW(28) : vtpW(1)
    vtpIns(#VTP_OpCompositeConstruct,6) : vtpW(18) : vtpW(33) : vtpW(29) : vtpW(30) : vtpW(31) : vtpW(32)
    vtpIns(#VTP_OpSelect,5) : vtpW(4) : vtpW(34) : vtpW(33) : vtpW(11) : vtpW(26)
    vtpIns(#VTP_OpStore,2) : vtpW(8) : vtpW(34)
  Else
    vtpIns(#VTP_OpStore, 2) : vtpW(8) : vtpW(11)
  EndIf
  vtpIns(#VTP_OpReturn, 0)
  vtpIns(#VTP_OpFunctionEnd, 0)
  ProcedureReturn vtpN * 4
EndProcedure

; The false arm is stored first in the instruction stream. The incoming red
; channel chooses the edge: copy the varying if positive, otherwise write blue.
Procedure.i vtpBuildConditionalFs()
  vtpFsBHeader(23)
  vtpIns(#VTP_OpTypeBool,1) : vtpW(12)
  vtpIns(#VTP_OpConstant,3) : vtpW(3) : vtpW(13) : vtpW(0)
  vtpIns(#VTP_OpConstant,3) : vtpW(3) : vtpW(14) : vtpW(#VTP_SPV_F_ONE)
  vtpIns(#VTP_OpConstantComposite,6) : vtpW(4) : vtpW(15) : vtpW(13) : vtpW(13) : vtpW(14) : vtpW(14)
  vtpIns(#VTP_OpFunction,4) : vtpW(1) : vtpW(9) : vtpW(0) : vtpW(2)
  vtpIns(#VTP_OpLabel,1) : vtpW(10)
  vtpIns(#VTP_OpLoad,3) : vtpW(4) : vtpW(11) : vtpW(7)
  vtpIns(#VTP_OpCompositeExtract,4) : vtpW(3) : vtpW(16) : vtpW(11) : vtpW(0)
  vtpIns(#VTP_OpFOrdGreaterThan,4) : vtpW(12) : vtpW(17) : vtpW(16) : vtpW(13)
  vtpIns(#VTP_OpSelectionMerge,2) : vtpW(22) : vtpW(0)
  vtpIns(#VTP_OpBranchConditional,5) : vtpW(17) : vtpW(18) : vtpW(19) : vtpW(2) : vtpW(1)
  vtpIns(#VTP_OpLabel,1) : vtpW(19)
  vtpIns(#VTP_OpStore,2) : vtpW(8) : vtpW(15)
  vtpIns(#VTP_OpBranch,1) : vtpW(22)
  vtpIns(#VTP_OpLabel,1) : vtpW(18)
  vtpIns(#VTP_OpLoad,3) : vtpW(4) : vtpW(20) : vtpW(7)
  vtpIns(#VTP_OpStore,2) : vtpW(8) : vtpW(20)
  vtpIns(#VTP_OpBranch,1) : vtpW(22)
  vtpIns(#VTP_OpLabel,1) : vtpW(22)
  vtpIns(#VTP_OpReturn,0)
  vtpIns(#VTP_OpFunctionEnd,0)
  ProcedureReturn vtpN*4
EndProcedure

Procedure.i vtpBuildFsB()
  ProcedureReturn vtpEmitFsB(0)
EndProcedure

; ----------------------------------------------------------------------
;  The UNIFORM-BUFFER fragment shader:
;      layout(set = 0, binding = 0) uniform U { vec4 colour; } ubo;
;      layout(location = 0) out vec4 outColour;
;      void main() { outColour = ubo.colour; }
;
;  Word for word the push-constant shader above with three differences,
;  and they are the whole of what a descriptor is in SPIR-V: the storage
;  class is Uniform rather than PushConstant, and the variable carries
;  DescriptorSet and Binding. The Block decoration on the structure and
;  the Offset on its member are unchanged, because a push-constant block
;  and a uniform block are the same kind of structure - which is exactly
;  why the two can be compared against each other on the bench.
; ----------------------------------------------------------------------
Procedure.i vtpBuildFsC()
  vtpBuf = @vtpFsC[0]
  vtpHeader(17)
  vtpIns(#VTP_OpCapability, 1) : vtpW(#VTP_CapShader)
  vtpIns(#VTP_OpMemoryModel, 2) : vtpW(#VTP_AddrLogical) : vtpW(#VTP_MemGLSL450)
  vtpIns(#VTP_OpEntryPoint, 5) : vtpW(#VTP_EmFragment) : vtpW(13) : vtpW(#VTP_NAME0) : vtpW(#VTP_NAME1) : vtpW(9)
  vtpIns(#VTP_OpExecutionMode, 2) : vtpW(13) : vtpW(#VTP_ModeOriginUpperLeft)
  vtpIns(#VTP_OpDecorate, 2) : vtpW(5) : vtpW(#VTP_DecBlock)
  vtpIns(#VTP_OpMemberDecorate, 4) : vtpW(5) : vtpW(0) : vtpW(#VTP_DecOffset) : vtpW(0)
  vtpIns(#VTP_OpDecorate, 3) : vtpW(8) : vtpW(#VTP_DecDescriptorSet) : vtpW(0)
  vtpIns(#VTP_OpDecorate, 3) : vtpW(8) : vtpW(#VTP_DecBinding) : vtpW(0)
  vtpIns(#VTP_OpDecorate, 3) : vtpW(9) : vtpW(#VTP_DecLocation) : vtpW(0)
  vtpIns(#VTP_OpTypeVoid, 1) : vtpW(1)
  vtpIns(#VTP_OpTypeFunction, 2) : vtpW(2) : vtpW(1)
  vtpIns(#VTP_OpTypeFloat, 2) : vtpW(3) : vtpW(32)
  vtpIns(#VTP_OpTypeVector, 3) : vtpW(4) : vtpW(3) : vtpW(4)
  vtpIns(#VTP_OpTypeStruct, 2) : vtpW(5) : vtpW(4)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(6) : vtpW(#VTP_ScUniform) : vtpW(5)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(7) : vtpW(#VTP_ScOutput) : vtpW(4)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(12) : vtpW(#VTP_ScUniform) : vtpW(4)
  vtpIns(#VTP_OpTypeInt, 3) : vtpW(10) : vtpW(32) : vtpW(1)
  vtpIns(#VTP_OpConstant, 3) : vtpW(10) : vtpW(11) : vtpW(0)
  vtpIns(#VTP_OpVariable, 3) : vtpW(6) : vtpW(8) : vtpW(#VTP_ScUniform)
  vtpIns(#VTP_OpVariable, 3) : vtpW(7) : vtpW(9) : vtpW(#VTP_ScOutput)
  vtpIns(#VTP_OpFunction, 4) : vtpW(1) : vtpW(13) : vtpW(0) : vtpW(2)
  vtpIns(#VTP_OpLabel, 1) : vtpW(14)
  vtpIns(#VTP_OpAccessChain, 4) : vtpW(12) : vtpW(15) : vtpW(8) : vtpW(11)
  vtpIns(#VTP_OpLoad, 3) : vtpW(4) : vtpW(16) : vtpW(15)
  vtpIns(#VTP_OpStore, 2) : vtpW(9) : vtpW(16)
  vtpIns(#VTP_OpReturn, 0)
  vtpIns(#VTP_OpFunctionEnd, 0)
  ProcedureReturn vtpN * 4
EndProcedure
