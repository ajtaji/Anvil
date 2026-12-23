; V3D 4.2 shader records name a fragment program even when both face-enable
; bits are clear, and a fragment shader that only returns still needs one that
; writes the tile buffer. This private SPIR-V 1.0 module is both. It reads
; nothing: the pipeline leaves out the vertex outputs, whatever they are.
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
EndDataSection

Global avkV3dDiscardIr.AvkSpirvIrStorage, avkV3dDiscardReady.i=0

Procedure.i avkV3dDiscardFragment()
  Define rc.i
  If avkV3dDiscardReady : ProcedureReturn #VK_SUCCESS : EndIf
  ; Forge aligns data labels to eight bytes. Pass the exact SPIR-V word count.
  rc=AnvilVkSpirvWalkIr(?avkDiscardFrag0,66*4)
  If rc<>#ANVIL_VK_OK : ProcedureReturn rc : EndIf
  rc=AnvilVkSpirvIrAdapt(@avkV3dDiscardIr)
  If rc<>#ANVIL_IR_OK : ProcedureReturn #VK_ERROR_INITIALIZATION_FAILED : EndIf
  avkV3dDiscardReady=1
  ProcedureReturn #VK_SUCCESS
EndProcedure
