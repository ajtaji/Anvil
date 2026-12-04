; Shared prompt touch routing and delivery into the Anvil editor queue.
Procedure.i TouchKeyboardCancelReasonFor(tk.i)
  Select tk
    Case #TK_CANCEL_TOUCH
      ProcedureReturn #AIC_TOUCH_LOST
    Case #TK_CANCEL_HIDDEN
      ProcedureReturn #AIC_FOCUS_CHANGE
    Case #TK_CANCEL_GENERATION
      ProcedureReturn #AIC_FOCUS_CHANGE
    Case #TK_CANCEL_OVERFLOW
      ProcedureReturn #AIC_QUEUE_FULL
    Case #TK_CANCEL_CONTACTS
      ProcedureReturn #AIC_CONTACT_LOST
    Case #TK_CANCEL_CLIENT
      ProcedureReturn #AIC_PAYLOAD
    Case #TK_CANCEL_VIEW
      ProcedureReturn #AIC_LAYOUT_CHANGE
  EndSelect
  ProcedureReturn #AIC_CONTACT_LOST
EndProcedure

Procedure TouchKeyboardRouteOnSurface(*rev,surface.i)
  Define st.i
  Define x.i
  Define y.i

  st = PeekL(*rev + #AIT_EV_ST)
  x  = PeekL(*rev + #AIT_EV_X)
  y  = PeekL(*rev + #AIT_EV_Y)

  If st = #AIT_CANCEL
    TouchKeyboardRouteTouch(*rev)
    ProcedureReturn
  EndIf

  If TouchKeyboardViewVisible() = 0
    If st <> #AIT_DOWN
      ProcedureReturn
    EndIf
    If TouchKeyboardButtonHit(x, y) <> 0 Or TouchKeyboardPromptHit(x, y) <> 0
      TouchKeyboardShow(#AIF_COMMAND_LINE, surface)
    EndIf
    ProcedureReturn
  EndIf

  If st = #AIT_DOWN
    If TouchKeyboardHideHit(x, y) <> 0
      TouchKeyboardHide()
      ProcedureReturn
    EndIf
  EndIf

  TouchKeyboardRouteTouch(*rev)
EndProcedure

Procedure TouchKeyboardPublishEvents()
  Define k.i,rc.i
  Dim ev.a[#AIE_EVSZ]
  While TouchKeyboardPop() <> 0
    k = TouchKeyboardEventKind()
    If k = #AIE_CANCEL
      rc = InputEventInit(@ev[0], #AIE_CANCEL, TouchKeyboardEventSource(), TouchKeyboardCancelReasonFor(TouchKeyboardEventCode()), 0)
    Else
      rc = InputEventInit(@ev[0], k, TouchKeyboardEventSource(), TouchKeyboardEventCode(), TouchKeyboardEventModifiers())
    EndIf
    If rc = #AIE_OK
      rc = InputEventsPush(@ev[0])
    EndIf
    If rc <> #AIE_OK
      ; THE QUEUE REFUSED A KEYSTROKE AND SAID SO. On saturation it has
      ; already cancelled everything it owns and bumped the generation;
      ; the keyboard's own contacts, modifiers and repeats have to go the
      ; same way, or a finger would still be holding a key in a world
      ; that has been reset underneath it.
      TouchKeyboardCancelAll(#TK_CANCEL_OVERFLOW)
      Break
    EndIf
  Wend
EndProcedure
