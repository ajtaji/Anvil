; V3D 4.2 shader records name a fragment program even when both face-enable
; bits are clear. These private SPIR-V 1.0 modules provide the record's unused
; fragment stage for the supported vertex interfaces. They have no resources.
; A fragment shader that only returns runs one of them with color writes off.
DataSection
  avkDiscardFrag0:
    Data.l $07230203,$00010000,$00070000,11,0
    Data.l $00020011,1
    Data.l $0003000E,0,1
    Data.l $0006000F,4,1,$6E69616D,0,2
    Data.l $00030010,1,7
    Data.l $00040047,2,$0000001E,0
    Data.l $00020013,3
    Data.l $00030021,4,3
    Data.l $00030016,5,$00000020
    Data.l $00040017,6,5,4
    Data.l $00040020,7,3,6
    Data.l $0004003B,7,2,3
    Data.l $0004002B,5,8,0
    Data.l $0007002C,6,9,8,8,8,8
    Data.l $00050036,3,1,0,4
    Data.l $000200F8,10
    Data.l $0003003E,2,9
    Data.l $000100FD
    Data.l $00010038
  avkDiscardFrag2:
    Data.l $07230203,$00010000,$00070000,$00000011,0
    Data.l $00020011,1
    Data.l $0003000E,0,1
    Data.l $0007000F,4,1,$6E69616D,0,2,3
    Data.l $00030010,1,7
    Data.l $00040047,2,$0000001E,0
    Data.l $00040047,3,$0000001E,0
    Data.l $00020013,4
    Data.l $00030021,5,4
    Data.l $00030016,6,$00000020
    Data.l $00040017,7,6,4
    Data.l $00040017,8,6,2
    Data.l $00040020,9,3,7
    Data.l $0004003B,9,2,3
    Data.l $00040020,10,1,8
    Data.l $0004003B,10,3,1
    Data.l $0004002B,6,11,0
    Data.l $00050036,4,1,0,5
    Data.l $000200F8,12
    Data.l $0004003D,8,13,3
    Data.l $00050051,6,14,13,0
    Data.l $00050051,6,15,13,1
    Data.l $00070050,7,16,14,15,11,11
    Data.l $0003003E,2,16
    Data.l $000100FD
    Data.l $00010038
  avkDiscardFrag4:
    Data.l $07230203,$00010000,$00070000,12,0
    Data.l $00020011,1
    Data.l $0003000E,0,1
    Data.l $0007000F,4,1,$6E69616D,0,2,3
    Data.l $00030010,1,7
    Data.l $00040047,2,$0000001E,0
    Data.l $00040047,3,$0000001E,0
    Data.l $00020013,4
    Data.l $00030021,5,4
    Data.l $00030016,6,$00000020
    Data.l $00040017,7,6,4
    Data.l $00040020,8,3,7
    Data.l $0004003B,8,2,3
    Data.l $00040020,9,1,7
    Data.l $0004003B,9,3,1
    Data.l $00050036,4,1,0,5
    Data.l $000200F8,10
    Data.l $0004003D,7,11,3
    Data.l $0003003E,2,11
    Data.l $000100FD
    Data.l $00010038
EndDataSection

Global avkV3dDiscardIr.AvkSpirvIrStorage, avkV3dDiscardWidth.i=-1

Procedure.i avkV3dDiscardFragment(pipe.i)
  Define width.i, code.i, bytes.i, rc.i
  If AnvilVkPipelineVaryingCount(pipe)>1 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
  If AnvilVkPipelineVaryingCount(pipe)=1 : width=AnvilVkPipelineVaryingComponents(pipe,0) : EndIf
  If avkV3dDiscardWidth=width : ProcedureReturn #VK_SUCCESS : EndIf
  ; Forge aligns data labels to eight bytes. Pass the exact SPIR-V word counts.
  Select width
    Case 0 : code=?avkDiscardFrag0 : bytes=66*4
    Case 2 : code=?avkDiscardFrag2 : bytes=97*4
    Case 4 : code=?avkDiscardFrag4 : bytes=72*4
    Default : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT
  EndSelect
  avkV3dDiscardWidth=-1
  rc=AnvilVkSpirvWalkIr(code,bytes)
  If rc<>#ANVIL_VK_OK : ProcedureReturn rc : EndIf
  rc=AnvilVkSpirvIrAdapt(@avkV3dDiscardIr)
  If rc<>#ANVIL_IR_OK : ProcedureReturn #VK_ERROR_INITIALIZATION_FAILED : EndIf
  avkV3dDiscardWidth=width
  ProcedureReturn #VK_SUCCESS
EndProcedure
