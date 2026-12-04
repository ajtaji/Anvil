; Shared logical-pixel geometry for the multitouch diagnostic.
#TOUCH_VISUAL_MARK = 84

Procedure.i TouchVisualColour(id.i)
  Select id & 15
    Case 0 : ProcedureReturn $00FFFF
    Case 1 : ProcedureReturn $FF8000
    Case 2 : ProcedureReturn $00FF00
    Case 3 : ProcedureReturn $FF00FF
    Case 4 : ProcedureReturn $0080FF
    Case 5 : ProcedureReturn $00A0A0
    Case 6 : ProcedureReturn $A000FF
    Case 7 : ProcedureReturn $80FF00
    Case 8 : ProcedureReturn $FF0080
    Default : ProcedureReturn $FFFFFF
  EndSelect
EndProcedure

Procedure TouchVisualCross(id.i,x.i,y.i)
  Define c.i,left.i,top.i
  c = TouchVisualColour(id)
  left = x - (#TOUCH_VISUAL_MARK / 2)
  top = y - (#TOUCH_VISUAL_MARK / 2)
  TouchVisualRect(left, top, #TOUCH_VISUAL_MARK, 5, c)
  TouchVisualRect(left, top + #TOUCH_VISUAL_MARK - 5, #TOUCH_VISUAL_MARK, 5, c)
  TouchVisualRect(left, top, 5, #TOUCH_VISUAL_MARK, c)
  TouchVisualRect(left + #TOUCH_VISUAL_MARK - 5, top, 5, #TOUCH_VISUAL_MARK, c)
  TouchVisualRect(x - 18, y - 2, 37, 5, c)
  TouchVisualRect(x - 2, y - 18, 5, 37, c)
EndProcedure

Procedure TouchVisualEndpoint(x.i,y.i)
  TouchVisualRect(x - 16, y - 16, 32, 2, $FFFFFF)
  TouchVisualRect(x - 16, y + 14, 32, 2, $FFFFFF)
  TouchVisualRect(x - 16, y - 16, 2, 32, $FFFFFF)
  TouchVisualRect(x + 14, y - 16, 2, 32, $FFFFFF)
EndProcedure
