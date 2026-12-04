; Resident Forge drawing uses the console's existing GPU transaction.
XIncludeFile "Zentaji/Forge/graphics_abi.pbi"
XIncludeFile "Anvil/Graphics/neon_canvas_viewport.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/neon_vk_sprite_port.pbi"
#ZFG_WIDTH=320
#ZFG_HEIGHT=180
#ZFG_LIMIT=128
#ZFG_PER_FRAME=8
#ZFG_CIRCLE_SIDES=32
; Reserve a box for the background and up to one quad per outline segment.
#ZFG_VERTEX_QUADS=1+#ZFG_PER_FRAME*#ZFG_CIRCLE_SIDES
#ZFG_BACKGROUND=$FF101820
#ZFG_SPRITE_SLOTS=4
#ZFG_SPRITE_DIM=128
#ZFG_SPRITE_BYTES=#ZFG_SPRITE_DIM*#ZFG_SPRITE_DIM*4

Structure ZentajiForgeShape
 kind.i
 colour.i
 x.i : y.i : a.i : b.i
 asset.i
EndStructure
Structure ZentajiForgeSprite
 width.i : height.i
 texture.NeonVkPortSpriteRef
EndStructure

Global Dim zfgShapes.ZentajiForgeShape[#ZFG_LIMIT]
Global Dim zfgSprites.ZentajiForgeSprite[#ZFG_SPRITE_SLOTS]
Global Dim zfgPixels.q[#ZFG_SPRITE_SLOTS*#ZFG_SPRITE_BYTES/8]
Global zfgVisible.i,zfgCount.i,zfgDrawn.i,zfgClear.i
Global zfgColour.i=$FFFFFFFF

Procedure.i ZentajiForgeSpritePixels(slot.i)
 ProcedureReturn @zfgPixels[slot*(#ZFG_SPRITE_BYTES/8)]
EndProcedure

Procedure.i ZentajiForgeSpriteReferenced(slot.i)
 Protected i.i
 For i=0 To zfgCount-1
  If zfgShapes[i]\kind=#ZFG_SPRITE And zfgShapes[i]\asset=slot : ProcedureReturn 1 : EndIf
 Next
 ProcedureReturn 0
EndProcedure

Procedure.i ZentajiForgeSpriteUpload(slot.i,*pixels,width.i,height.i)
 Protected id.i=zfgSprites[slot]\texture\id,candidate.i
 If id=0
  For candidate=16 To 1 Step -1
   If NeonVkChromeImageSpriteAllocatedId(candidate)=0 : id=candidate : Break : EndIf
  Next
  If id=0 : ProcedureReturn #NEON_VK_PORT_ERR_SPRITE : EndIf
 EndIf
 ProcedureReturn NeonVkPortSpriteUpload(@zfgSprites[slot]\texture,id,*pixels,width,height,0)
EndProcedure

Procedure.i ZentajiForgeSpritesDetach()
 Protected slot.i
 For slot=0 To #ZFG_SPRITE_SLOTS-1
  If zfgSprites[slot]\texture\id<>0
   If NeonVkPortSpriteClear(@zfgSprites[slot]\texture)<>0 : ProcedureReturn 0 : EndIf
  EndIf
 Next
 ProcedureReturn 1
EndProcedure

Procedure.i ZentajiForgeSpritesRestore()
 Protected slot.i,*sprite.ZentajiForgeSprite
 For slot=0 To #ZFG_SPRITE_SLOTS-1
  *sprite=@zfgSprites[slot]
  If *sprite\width>0
   If ZentajiForgeSpriteUpload(slot,ZentajiForgeSpritePixels(slot),*sprite\width,*sprite\height)<>0 : ProcedureReturn 0 : EndIf
  EndIf
 Next
 ProcedureReturn 1
EndProcedure

Procedure.i ZentajiForgeCanvasTop()
 Protected half.i=(nvcLogicalH-#ZNG_CONSOLE_TOP-8)/2
 If zfgVisible<>0 And half>=64 And half>=zngLineHeight
  ProcedureReturn nvcLogicalH-half
 EndIf
 ProcedureReturn nvcLogicalH
EndProcedure

Procedure ZentajiForgeCanvasLayout()
 zngLineHeight=zngFontLineHeight*zngScale
 gConPixelWidth=(nvcLogicalW-16)/zngScale
 ConGridResize(gConPixelWidth/4,(ZentajiForgeCanvasTop()-#ZNG_CONSOLE_TOP-8)/zngLineHeight)
 zngPresented=0 : zngCursorRow=-1 : ConGridMarkAll()
EndProcedure

Procedure ZentajiForgeCanvasShow(visible.i)
 If zfgVisible=visible : ProcedureReturn : EndIf
 zfgVisible=visible
 ZentajiForgeCanvasLayout()
EndProcedure

Procedure ZentajiForgeCanvasClear()
 zfgCount=0 : zfgDrawn=0 : zfgClear=1
 gConDirty=1
EndProcedure

Procedure.i ZentajiForgeCanvasAdd(kind.i,x.i,y.i,a.i,b.i,asset.i=-1)
 Protected *shape.ZentajiForgeShape
 If kind=#ZFG_FILL And x=0 And y=0 And a=#ZFG_WIDTH And b=#ZFG_HEIGHT
  ZentajiForgeCanvasClear()
 EndIf
 If zfgCount>=#ZFG_LIMIT : ProcedureReturn 0 : EndIf
 *shape=@zfgShapes[zfgCount]
 *shape\kind=kind : *shape\colour=zfgColour
 *shape\x=x : *shape\y=y : *shape\a=a : *shape\b=b
 *shape\asset=asset
 zfgCount=zfgCount+1
 ZentajiForgeCanvasShow(1)
 gConDirty=1
 ProcedureReturn 1
EndProcedure

Procedure.i ZentajiForgeCanvasPlaceSprite(slot.i,x.i,y.i,width.i,height.i)
 Protected *sprite.ZentajiForgeSprite
 If slot<0 Or slot>=#ZFG_SPRITE_SLOTS : ProcedureReturn #ZFG_BAD : EndIf
 If x<0 Or x>=#ZFG_WIDTH Or y<0 Or y>=#ZFG_HEIGHT : ProcedureReturn #ZFG_BAD : EndIf
 *sprite=@zfgSprites[slot]
 If *sprite\width=0 : ProcedureReturn #ZFG_NO_SPRITE : EndIf
 If width=0 And height=0
  width=*sprite\width : height=*sprite\height
 EndIf
 If width<1 Or width>#ZFG_WIDTH Or height<1 Or height>#ZFG_HEIGHT : ProcedureReturn #ZFG_BAD : EndIf
 If ZentajiForgeCanvasAdd(#ZFG_SPRITE,x,y,width,height,slot)=0 : ProcedureReturn #ZFG_FULL : EndIf
 ProcedureReturn 0
EndProcedure

Procedure.i ZentajiForgeCanvasDraw(kind.i,x.i,y.i,a.i,b.i,c.i=0)
 If kind=#ZFG_COLOR
  If x<0 Or x>255 Or y<0 Or y>255 Or a<0 Or a>255 : ProcedureReturn #ZFG_BAD : EndIf
  zfgColour=Neon_RGB(x,y,a)
  ProcedureReturn 0
 EndIf
 If zngUp=0 Or zngFault<>0 : ProcedureReturn #ZFG_UNAVAILABLE : EndIf
 If kind=#ZFG_CLEAR : ZentajiForgeCanvasClear() : ProcedureReturn 0 : EndIf
 If kind=#ZFG_SPRITE : ProcedureReturn ZentajiForgeCanvasPlaceSprite(x-1,y,a,b,c) : EndIf
 If x<0 Or x>=#ZFG_WIDTH Or y<0 Or y>=#ZFG_HEIGHT : ProcedureReturn #ZFG_BAD : EndIf
 Select kind
  Case #ZFG_PLOT
  Case #ZFG_LINE
   If a<0 Or a>=#ZFG_WIDTH Or b<0 Or b>=#ZFG_HEIGHT : ProcedureReturn #ZFG_BAD : EndIf
  Case #ZFG_CIRCLE
   If a<1 Or a>#ZFG_WIDTH : ProcedureReturn #ZFG_BAD : EndIf
  Case #ZFG_FILL
   If a<1 Or a>#ZFG_WIDTH-x Or b<1 Or b>#ZFG_HEIGHT-y : ProcedureReturn #ZFG_BAD : EndIf
  Default : ProcedureReturn #ZFG_BAD
 EndSelect
 If ZentajiForgeCanvasAdd(kind,x,y,a,b)=0 : ProcedureReturn #ZFG_FULL : EndIf
 ProcedureReturn 0
EndProcedure

Procedure.i ZentajiForgeCanvasPending()
 If ZentajiForgeCanvasTop()=nvcLogicalH : ProcedureReturn 0 : EndIf
 ProcedureReturn Bool(zfgClear<>0 Or zfgDrawn<zfgCount)
EndProcedure

Procedure.i zfgBox(x.i,y.i,w.i,h.i,colour.i)
 If w<1 : w=1 : EndIf
 If h<1 : h=1 : EndIf
 ProcedureReturn NeonVkChromeBox(x,y,w,h,colour)
EndProcedure

Procedure.i zfgShapeDraw(*shape.ZentajiForgeShape,*view.NeonCanvasViewport)
 Protected x.i,y.i,dx.i,dy.i,colour.i
 Protected rx.f,ry.f
 Protected *texture.NeonVkPortSpriteRef
 x=*view\x+(*shape\x * *view\width)/#ZFG_WIDTH
 y=*view\y+(*shape\y * *view\height)/#ZFG_HEIGHT
 colour=*shape\colour
 Select *shape\kind
  Case #ZFG_PLOT
   dx=*view\x+((*shape\x+1) * *view\width)/#ZFG_WIDTH
   dy=*view\y+((*shape\y+1) * *view\height)/#ZFG_HEIGHT
   ProcedureReturn zfgBox(x,y,dx-x,dy-y,colour)
  Case #ZFG_FILL
   dx=*view\x+((*shape\x+*shape\a) * *view\width)/#ZFG_WIDTH
   dy=*view\y+((*shape\y+*shape\b) * *view\height)/#ZFG_HEIGHT
   ProcedureReturn zfgBox(x,y,dx-x,dy-y,colour)
  Case #ZFG_LINE
   dx=*view\x+(*shape\a * *view\width)/#ZFG_WIDTH
   dy=*view\y+(*shape\b * *view\height)/#ZFG_HEIGHT
   If x=dx And y=dy : ProcedureReturn zfgBox(x,y,1,1,colour) : EndIf
   If NeonVkChromeLinesBegin()<>0 : ProcedureReturn -1 : EndIf
   NeonVkChromeLine(x,y,dx,dy)
   ProcedureReturn NeonVkChromeLinesEnd(colour)
  Case #ZFG_CIRCLE
   rx=MathFFromInt(*shape\a)*MathFFromInt(*view\width)/320.0
   ry=MathFFromInt(*shape\a)*MathFFromInt(*view\height)/180.0
   ProcedureReturn NeonVkPortPolygon(MathFFromInt(x),MathFFromInt(y),rx,ry,#ZFG_CIRCLE_SIDES,MathFFromInt(Neon_R(colour))/255.0,MathFFromInt(Neon_G(colour))/255.0,MathFFromInt(Neon_B(colour))/255.0,1.0,0,0,1)
  Case #ZFG_SPRITE
   *texture=@zfgSprites[*shape\asset]\texture
   dx=(*view\x+((*shape\x+*shape\a) * *view\width)/#ZFG_WIDTH)-x
   dy=(*view\y+((*shape\y+*shape\b) * *view\height)/#ZFG_HEIGHT)-y
   If dx<1 : dx=1 : EndIf
   If dy<1 : dy=1 : EndIf
   If NeonVkChromeImageSpriteGenerationId(*texture\id)<>*texture\generation : ProcedureReturn -1 : EndIf
   ProcedureReturn NeonVkChromeImageSpriteDrawId(*texture\id,x,y,0,0,*texture\width,*texture\height,dx,dy,$FFFFFFFF)
 EndSelect
 ProcedureReturn -1
EndProcedure

Procedure.i ZentajiForgeCanvasPaint(full.i)
 Protected top.i=ZentajiForgeCanvasTop(),view.NeonCanvasViewport,stopAt.i
 If top=nvcLogicalH : ProcedureReturn 1 : EndIf
 If full=0 And ZentajiForgeCanvasPending()=0 : ProcedureReturn 1 : EndIf
 If NeonCanvasFit(@view,#ZFG_WIDTH,#ZFG_HEIGHT,nvcLogicalW,nvcLogicalH-top)<>0 : ProcedureReturn 0 : EndIf
 view\y=view\y+top
 NeonVkChromeScissorSet(view\x,view\y,view\width,view\height)
 If full<>0 Or zfgClear<>0
  If NeonVkChromeBox(view\x,view\y,view\width,view\height,#ZFG_BACKGROUND)<>0 : ProcedureReturn 0 : EndIf
  zfgDrawn=0 : zfgClear=0
 EndIf
 stopAt=zfgDrawn+#ZFG_PER_FRAME
 If stopAt>zfgCount : stopAt=zfgCount : EndIf
 While zfgDrawn<stopAt
  If zfgShapeDraw(@zfgShapes[zfgDrawn],@view)<>0 : ProcedureReturn 0 : EndIf
  zfgDrawn=zfgDrawn+1
 Wend
 NeonVkChromeScissorClear()
 ProcedureReturn 1
EndProcedure
