; A clear color as the tile buffer holds it: in the internal type of the
; target's format, its lanes in the order the shaders of the pass write them.

DataSection
; The binary16 value nearest to the linear light of each sRGB code.
avkSrgbHalves:
  Data.q $137610F90CF90000,$185A1776163714F9,$1ADB1A37199818F9,$1CE41C7F1C1F1B88,$1EAB1E321DBD1D4E,$2063201C1FAE1F2A,$219D214A20FA20AD,$230422A6224A21F2
  Data.q $244D241823C92365,$253224F624BC2484,$262F25ED25AD256F,$274726FF26B82673,$283D281527DD2791,$28E428B9288F2865,$2999296A293D2910,$2A5D2A2A29F929C9
  Data.q $2B2F2AF92AC42A90,$2C082BD72B9E2B66,$2C812C622C442C26,$2D012CE02CC02CA0,$2D892D662D442D22,$2E1A2DF52DD02DAD,$2EB22E8B2E652E3F,$2F532F2A2F012ED9
  Data.q $2FFC2FD12FA72F7C,$30573040302A3014,$30B4309D3085306E,$311630FD30E530CC,$317C31623149312F,$31E731CC31B13197,$3257323A321E3203,$32CB32AD32903273
  Data.q $33433325330632E8,$33C133A133813362,$34223411340133E1,$3465345434433432,$34AB349934883476,$34F434E134CF34BD,$353F352C35193506,$358C357835653552
  Data.q $35DC35C835B435A0,$362F361A360535F1,$3684366F36593644,$36DC36C636B0369A,$37363720370936F2,$3794377C3765374D,$37F337DB37C337AB,$382B381F38123806
  Data.q $385E385138443838,$389238853877386B,$38C738BA38AC389F,$38FE38F038E238D5,$39363928391A390C,$3970396139533944,$39AB399C398D397E,$39E739D839C939BA
  Data.q $3A253A163A0639F7,$3A653A553A453A35,$3AA53A953A853A75,$3AE83AD73AC63AB6,$3B2C3B1A3B093AF9,$3B713B5F3B4E3B3D,$3BB83BA63B943B82,$3C003BEE3BDC3BCA
EndDataSection

Structure AvkV3dTileClear
  low.i
  high.i
EndStructure

; One stored component as binary16.
Procedure.i avkV3dComponentF16(code.i,field.i)
  Select field>>16
    Case #ANVIL_VK_CODE_SRGB : ProcedureReturn PeekU(?avkSrgbHalves+2*code)
    Case #ANVIL_VK_CODE_UNORM : ProcedureReturn GraphicsF32ToF16Bits(GraphicsF32RatioBits(code,(1<<(field & 255))-1))
  EndSelect
  ProcedureReturn code
EndProcedure

; `texel` is the color as an image of `format` stores it, `texelHigh` its bits
; past 64. Format 0 is a BGRA8 word.
Procedure avkV3dTileClear(*out.AvkV3dTileClear,format.i,texel.i,texelHigh.i,redFirst.i)
  Define internal.i=V3dInternalTypeFor(avkV3dTargetFormat(format)),c.i,lane.i,field.i,maximum.i,code.i,value.i
  *out\low=texel : *out\high=texelHigh
  If format=0 And redFirst : *out\low=(texel & $FF00FF00) | ((texel & $FF)<<16) | ((texel>>16) & $FF) : EndIf
  If avkTiledColorTarget(format)=0 : *out\low=*out\low & $FFFFFFFF : *out\high=0 : ProcedureReturn : EndIf
  If internal=#V3D_ITYPE_32F : ProcedureReturn : EndIf
  *out\low=0 : *out\high=0
  For c=0 To 3
    lane=c : If redFirst=0 And c<>1 And c<3 : lane=2-c : EndIf
    field=avkTiledColorField(format,c)
    If field
      maximum=(1<<(field & 255))-1
      code=(texel>>((field>>8) & 255)) & maximum
    EndIf
    If internal=#V3D_ITYPE_8
      value=255*Bool(c=3)
      If field : value=(code*255+maximum/2)/maximum : EndIf
      *out\low=*out\low | (value<<(8*lane))
    Else
      value=$3C00*Bool(c=3)
      If field : value=avkV3dComponentF16(code,field) : EndIf
      *out\low=*out\low | (value<<(16*lane))
    EndIf
  Next
EndProcedure
