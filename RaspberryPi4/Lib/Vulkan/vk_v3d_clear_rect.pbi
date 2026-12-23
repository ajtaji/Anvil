; A rectangle of one attachment cleared between the draws of its pass, as a draw
; of its own: two triangles over the whole target under a clip window of the
; rectangle. The vertex programs are the display library's, which pass the
; corners on. The fragment program writes the depth, or the tile words of one
; color target, whatever its format and samples.
;
; The arena slot of such a draw holds, beside the shader record:
#AVK_V3D_RECT_OFF_UNIF = #AVKQ_DRAW_OFF_UNIF_FS    ; the tile words, then the configuration
#AVK_V3D_RECT_OFF_CORNERS = 384
#AVK_V3D_RECT_OFF_CODE = 512
#AVK_V3D_RECT_CODE_BYTES = 256
#AVK_V3D_RECT_BYTES = 768
#AVK_V3D_RECT_PACKET_BYTES = 128                   ; what avkV3dEmitClearRect adds at most
#AVK_V3D_RECT_F16_WRITE = $FFFFFFFF                ; tile writes of target 0: four binary16,
#AVK_V3D_RECT_RAW_WRITE = $FFFFFF3C                ; one 32-bit word and up,
#AVK_V3D_RECT_DEPTH_WRITE = $FFFFFF8C              ; and the depth

; The words a fragment program writes for the color `texel` of an image of `format`.
Procedure.i avkV3dRectColorWords(*words,format.i,texel.i,texelHigh.i,redFirst.i)
  Define tile.AvkV3dTileClear,i.i,code.i,internal.i=V3dInternalTypeFor(avkV3dTargetFormat(format))
  Define unorm8.i=8 | (#ANVIL_VK_CODE_UNORM<<16)
  avkV3dTileClear(@tile,format,texel,texelHigh,redFirst)
  Select internal
    Case #V3D_ITYPE_8
      For i=0 To 1
        code=(tile\low>>(16*i)) & $FFFF
        PokeL(*words+4*i,avkV3dComponentF16(code & 255,unorm8) | (avkV3dComponentF16(code>>8,unorm8)<<16))
      Next
      ProcedureReturn 2
    Case #V3D_ITYPE_8I,#V3D_ITYPE_8UI
      For i=0 To 3
        code=(tile\low>>(8*i)) & 255
        If internal=#V3D_ITYPE_8I And code>127 : code=code-256 : EndIf
        PokeL(*words+4*i,code)
      Next
      ProcedureReturn 4
  EndSelect
  PokeI(*words,tile\low) : PokeI(*words+8,tile\high)
  If internal=#V3D_ITYPE_16F : ProcedureReturn 2 : EndIf
  ProcedureReturn V3dRenderTargetTexelBytes(avkV3dTargetFormat(format))/4
EndProcedure

Procedure.i avkV3dRectCenter(extent.i)
  ProcedureReturn (extent+1)/2
EndProcedure

Procedure.i avkV3dPrepareClearRect(slot.i,*d.AnvilVkBackendDraw,*pass.AnvilVkBackendColorPass)
  Define Dim words.l[4]
  Define depth.i=Bool(*d\kind=#ANVIL_VK_RENDER_OP_CLEAR_DEPTH_RECT),format.i=*d\targetLayout\nativeFormat,redFirst.i=avkRedFirstTarget(format)
  Define count.i=1,config.i=#AVK_V3D_RECT_DEPTH_WRITE,i.i,rc.i,x.i,y.i,at.i,register.i
  Define centerX.i=avkV3dRectCenter(*d\width),centerY.i=avkV3dRectCenter(*d\height)
  If depth
    words[0]=*d\clearRectBgra
  Else
    If *pass : format=*pass\targets[*d\clearRectColorAttachment]\color\nativeFormat : redFirst=avkV3dPassRedFirst(*pass) : EndIf
    count=avkV3dRectColorWords(@words[0],format,*d\clearRectBgra,*d\clearRectHigh,redFirst)
    config=#AVK_V3D_RECT_F16_WRITE
    If V3dInternalTypeFor(avkV3dTargetFormat(format))<>#V3D_ITYPE_8 And V3dInternalTypeFor(avkV3dTargetFormat(format))<>#V3D_ITYPE_16F
      config=#AVK_V3D_RECT_RAW_WRITE | (count-1)
    EndIf
    config=config-(*d\clearRectColorAttachment<<3)
  EndIf
  For i=0 To count-1 : PokeL(slot+#AVK_V3D_RECT_OFF_UNIF+4*i,words[i]) : Next
  PokeL(slot+#AVK_V3D_RECT_OFF_UNIF+4*count,config)

  rc=V3dQpuProgramBeginSeg(slot+#AVK_V3D_RECT_OFF_CODE,#AVK_V3D_RECT_CODE_BYTES,0)
  For i=0 To count-1
    If rc=#V3DQ_OK : rc=V3dQpuNopSig(#V3DQ_SIG_LDUNIFRF,i,0) : EndIf
  Next
  If rc=#V3DQ_OK : rc=V3dQpuLastThrsw() : EndIf
  For i=0 To count-1
    register=#V3DQ_WADDR_TLB : If i=0 : register=#V3DQ_WADDR_TLBU : EndIf
    If rc=#V3DQ_OK : rc=V3dQpuAdd2(#V3DQ_A_OR,register,1,#V3DQ_MUX_A,#V3DQ_MUX_A,i,0) : EndIf
  Next
  If rc=#V3DQ_OK : rc=V3dQpuProgramEndThrsw() : EndIf
  If rc=#V3DQ_OK : rc=V3dQpuProgramEnd() : EndIf
  If rc<>#V3DQ_OK : ProcedureReturn rc : EndIf

  ; Corners (0,0) (0,h) (w,0) and (0,h) (w,h) (w,0): in clip space, then in
  ; 1/256 pixel from the center.
  For i=0 To 5
    x=*d\width*((%110100>>i) & 1)-centerX : y=*d\height*((%011010>>i) & 1)-centerY
    at=slot+#AVK_V3D_RECT_OFF_CORNERS+16*i
    PokeL(at,GraphicsF32RatioBits(x,centerX)) : PokeL(at+4,GraphicsF32RatioBits(y,centerY))
    PokeL(at+8,x*256) : PokeL(at+12,y*256)
  Next

  rc=V3dShaderRecordBegin(slot+#AVKQ_DRAW_OFF_SHREC,4)
  If rc<>#V3D_OK : ProcedureReturn rc : EndIf
  V3dShaderRecordFlags(1,depth,depth,0,1,0)
  V3dShaderRecordVpm(1,0,1,1,1,0,1,1)
  V3dShaderRecordDefaults(neon_DefaultsAddr())
  V3dShaderRecordFragment(slot+#AVK_V3D_RECT_OFF_CODE,slot+#AVK_V3D_RECT_OFF_UNIF,1,0,1)
  V3dShaderRecordVertex(neon_code+#NEON_CODE_SLOT,neon_unifVs,1,1,1)
  V3dShaderRecordCoord(neon_code,neon_unifCs,1,1,1)
  For i=0 To 3 : V3dAttrRecord(i,slot+#AVK_V3D_RECT_OFF_CORNERS+4*i,16,5,1,1) : Next
  V3dAttrRecordType(2,1,#V3D_ATTR_INT,1,0,1,0)
  V3dAttrRecordType(3,1,#V3D_ATTR_INT,1,0,1,0)
  If V3dShaderRecordOk()=0 : ProcedureReturn #V3D_ERR_CL_ARGS : EndIf
  ProcedureReturn #V3D_OK
EndProcedure

; The draw itself with all the state it needs. The caller forgets what it
; knows of the clip window, viewport, configuration, blending and write masks.
Procedure avkV3dEmitClearRect(slot.i,*d.AnvilVkBackendDraw)
  Define centerX.i=avkV3dRectCenter(*d\width),centerY.i=avkV3dRectCenter(*d\height)
  Define config.i=V3dCfgBitsWord(1,1,0,#AVK_V3D_CFG_DEPTH_ALWAYS),mask.i=$FFFF,replace.i=avkV3dStencilOp(#VK_STENCIL_OP_REPLACE)
  V3dClClipWindow(*d\clearRectX,*d\clearRectY,*d\clearRectW,*d\clearRectH)
  V3dClClipperXyScaling(GraphicsF32IntBits(centerX*256),GraphicsF32IntBits(centerY*256))
  V3dClClipperZScaleOffset(#NEON_F_ONE,#NEON_F_ZERO)
  V3dClClipperZMinMax(#NEON_F_MONE,#NEON_F_ONE)
  V3dClViewportOffset(centerX*256,0,centerY*256,0)
  If *d\targetLayout\samples=#VK_SAMPLE_COUNT_4_BIT : config=config | (1<<6) : V3dClSampleState($3F80,$F) : EndIf
  If *d\kind=#ANVIL_VK_RENDER_OP_CLEAR_DEPTH_RECT
    If *d\clearRectAspects & #VK_IMAGE_ASPECT_DEPTH_BIT : config=config | (1<<15) : EndIf
    If *d\clearRectAspects & #VK_IMAGE_ASPECT_STENCIL_BIT
      config=config | (1<<18)
      V3dClStencilCfg((*d\clearRectStencil & 255) | (255<<8) | (#AVK_V3D_CFG_DEPTH_ALWAYS<<16) | (replace<<19) | (replace<<22) | (replace<<25) | (3<<28),255)
    EndIf
  Else
    mask=$FFFF & ~(15<<(4* *d\clearRectColorAttachment))
  EndIf
  V3dClColorWriteMasks(mask)
  V3dClCfgBits(config)
  V3dClBlendEnables(0)
  V3dClGlShaderState(slot+#AVKQ_DRAW_OFF_SHREC,4)
  V3dClVertexArrayPrims(#NEON_PRIM_TRIS,6,0)
EndProcedure
