; Render the view's current draw list through the active Neon Vulkan backend.
Procedure.i NeonVkKeyboardDraw(n.i,priorScale.i)
  Define i.i,kind.i,colour.i,scale.i,x.i,y.i,w.i,h.i,textWidth.i,lineHeight.i,rc.i
  NeonFontSetup(#NEON_FONT_MONO, priorScale, 0)
  For i = 0 To n - 1
    kind = TouchKeyboardDrawKind(i)
    colour = TouchKeyboardDrawFg(i)
    x = TouchKeyboardDrawX(i) : y = TouchKeyboardDrawY(i)
    w = TouchKeyboardDrawW(i) : h = TouchKeyboardDrawH(i)
    If kind = #TKB_DRAW_RECT
      rc = Neon_Box(x, y, w, h, Neon_RGBA((colour >> 16) & $FF, (colour >> 8) & $FF, colour & $FF, 255))
    ElseIf kind = #TKB_DRAW_TEXT
      scale = TouchKeyboardDrawScale(i)
       If scale < 1 Or scale > #TKB_SCALE_MAX : rc = #NEON_VK_CHROME_ERR_ARGS : Break : EndIf
      NeonFontSetup(#NEON_FONT_MONO, scale, 0)
      textWidth = Neon_TextWidth(#NEON_FONT_MONO, TouchKeyboardDrawText(i))
      lineHeight = Neon_LineHeight(#NEON_FONT_MONO)
      If textWidth < 0 Or lineHeight < 1 : rc = #NEON_VK_CHROME_ERR_ARGS : Break : EndIf
      rc = Neon_Text(#NEON_FONT_MONO, x + (w - textWidth) / 2, y + (h - lineHeight) / 2, TouchKeyboardDrawText(i), Neon_RGBA((colour >> 16) & $FF, (colour >> 8) & $FF, colour & $FF, 255))
    EndIf
    If rc <> #NEON_VK_CHROME_OK : Break : EndIf
  Next
  NeonFontSetup(#NEON_FONT_MONO, priorScale, 0)
  ProcedureReturn rc
EndProcedure
