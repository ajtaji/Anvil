; Resident Forge drawing uses the console's existing GPU transaction.
XIncludeFile "Anvil/Graphics/neon_canvas_viewport.pbi"
#ZFG_WIDTH=320
#ZFG_HEIGHT=180
#ZFG_LIMIT=128
#ZFG_PER_FRAME=8
#ZFG_CIRCLE_SIDES=32
; Reserve a box for the background and up to one quad per outline segment.
#ZFG_VERTEX_QUADS=1+#ZFG_PER_FRAME*#ZFG_CIRCLE_SIDES
#ZFG_BACKGROUND=$FF101820
#ZFG_PLOT=1
#ZFG_LINE=2
#ZFG_CIRCLE=3
#ZFG_FILL=4
#ZFG_COLOR=5

Structure ZentajiForgeShape
 kind.i
 colour.i
 x.i : y.i : a.i : b.i
EndStructure

Global Dim zfgShapes.ZentajiForgeShape[#ZFG_LIMIT]
Global zfgVisible.i,zfgCount.i,zfgDrawn.i,zfgClear.i
Global zfgColour.i=$FFFFFFFF

Procedure.i ZentajiForgeCanvasTop()
 Protected half.i=(znsHeight-#ZNG_CONSOLE_TOP-8)/2
 If zfgVisible<>0 And half>=64 And half>=zngLineHeight
  ProcedureReturn znsHeight-half
 EndIf
 ProcedureReturn znsHeight
EndProcedure

Procedure ZentajiForgeCanvasLayout()
 ConGridResize((znsWidth-16)/4,(ZentajiForgeCanvasTop()-#ZNG_CONSOLE_TOP-8)/zngLineHeight)
 gConPixelWidth=znsWidth-16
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

Procedure.i ZentajiForgeCanvasAdd(kind.i,x.i,y.i,a.i,b.i)
 Protected *shape.ZentajiForgeShape
 If kind=#ZFG_FILL And x=0 And y=0 And a=#ZFG_WIDTH And b=#ZFG_HEIGHT
  ZentajiForgeCanvasClear()
 EndIf
 If zfgCount>=#ZFG_LIMIT : ProcedureReturn 0 : EndIf
 *shape=@zfgShapes[zfgCount]
 *shape\kind=kind : *shape\colour=zfgColour
 *shape\x=x : *shape\y=y : *shape\a=a : *shape\b=b
 zfgCount=zfgCount+1
 ZentajiForgeCanvasShow(1)
 gConDirty=1
 ProcedureReturn 1
EndProcedure

Procedure.i ZentajiForgeCanvasPending()
 If ZentajiForgeCanvasTop()=znsHeight : ProcedureReturn 0 : EndIf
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
 EndSelect
 ProcedureReturn -1
EndProcedure

Procedure.i ZentajiForgeCanvasPaint(full.i)
 Protected top.i=ZentajiForgeCanvasTop(),view.NeonCanvasViewport,stopAt.i
 If top=znsHeight : ProcedureReturn 1 : EndIf
 If full=0 And ZentajiForgeCanvasPending()=0 : ProcedureReturn 1 : EndIf
 If NeonCanvasFit(@view,#ZFG_WIDTH,#ZFG_HEIGHT,znsWidth,znsHeight-top)<>0 : ProcedureReturn 0 : EndIf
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
