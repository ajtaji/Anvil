;  A FINGER, GOING THE OTHER WAY - ScrTouchX / ScrTouchY
; ======================================================================
;  ScrMapX/ScrMapY above take a pixel the console drew and say where on
;  the panel it lands. THESE TWO ARE THAT MAP RUN BACKWARDS, from a
;  contact the touch controller reported to the console pixel the finger
;  is sitting on - and they are here, in this file, for exactly the
;  reason the forward map is: there is ONE display layer and it owns the
;  rotation and the scale. A touch path with a rotation of its own would
;  be a second opinion about which way up the panel is, and the two
;  would disagree the first time somebody typed `screen rotate`.
;
;  They are functions of their arguments, like everything else here, so
;  the gate executes them at every rotation and every corner.
;
;  ---- THE THREE STEPS, AND WHY EACH ONE EXISTS ------------------------
;
;  1. THE CONTROLLER'S AXES TO THE PANEL'S. A touch controller is a
;     separate part glued to the back of the glass and it is not obliged
;     to count the same way the panel scans. The device tree says so
;     panel by panel: the Waveshare v2 overlay gives
;     touchscreen-inverted-x to the 9.0 inch b, touchscreen-inverted-y to
;     the 10.1 inch b, and swapped-x-y plus inverted-y to the 12.3 inch -
;     and gives the 10.1 inch a, the panel on this bench, NOTHING, which
;     is the statement that its axes already agree. So the default here
;     is ALIGNED and the correction is a stored per-panel fact, the same
;     shape the overlay uses.
;
;     IT IS DONE FIRST, AND AGAINST THE CONTROLLER'S OWN RANGES. Swap
;     then invert; inverting before the swap inverts against the wrong
;     axis length, which is invisible on a square panel and half a
;     screen out on this one.
;
;  2. THE PANEL TO THE CONSOLE. The inverse of ScrMapX/ScrMapY, with one
;     case that is NOT the inverse of anything in this file:
;
;       0    identity
;       90   the console was turned clockwise onto the panel, so a
;            finger goes back anticlockwise
;       270  and the other way
;       180  THE MAP ABOVE IS THE IDENTITY AND THIS ONE IS NOT.
;            At 180 the console draws straight into the scanned buffer
;            and the SCALER's two mirror bits turn the picture over
;            during scan-out (screen_source.pi4 sets them). The glass
;            therefore shows pixel (x, y) at the far corner from where
;            it is stored - so a finger on that pixel reports the far
;            corner's coordinates and both axes have to be turned back
;            here. Nothing in the forward map records that, because the
;            forward map never has to: the mirror happens after it. This
;            is the one place the two directions are not mirror images
;            of each other, and it is the case that would be got wrong.
;
;  3. THE SCALE, WHICH IS THE SAME STEP AS 2 AND NOT A FOURTH ONE. The
;     controller's grid and the console's are two different sizes -
;     always, because the controller reports in its own configured
;     resolution, and again whenever the display layer gives the console
;     a surface that is not the panel's pixel count. So the arithmetic
;     is done as "this far along that axis, out of that many", against
;     the LOGICAL surface the caller passes in, and a change of scale in
;     the display layer needs no change here at all.
;
;  ---- WHAT AN UNANSWERABLE MAP RETURNS -------------------------------
;  -1, from both. A controller that would not say what its resolution is
;  answers 0 to Gt9XMax() rather than a plausible number, and scaling by
;  zero is not a coordinate - it is a divide the caller must not make.
;  A refusal the caller has to notice beats a 0 that looks like the top
;  left corner of the screen.
; ======================================================================

; The axis correction, as one small code so it stores and prints as a
; single number. Bit for bit the three properties the device tree names.
#SCR_TOUCH_SWAP    = 1        ; touchscreen-swapped-x-y
#SCR_TOUCH_INVX    = 2        ; touchscreen-inverted-x
#SCR_TOUCH_INVY    = 4        ; touchscreen-inverted-y
#SCR_TOUCH_ALIGNED = 0        ; what the 10.1 inch a overlay says

; What a stored correction reads as when SETTINGS.TXT has no
; `touch.axes` in it, or has one that is not a number. Negative so it
; can never collide with a code, and handled exactly like any other
; value that is not one of the eight - a store holding garbage and a
; store holding nothing want the same answer.
#SCR_TOUCH_UNSET = -1

Procedure.i ScrTouchFlipOk(f.i)
  If f >= 0 And f <= 7
    ProcedureReturn 1
  EndIf
  ProcedureReturn 0
EndProcedure

; ScrTouchFlipPick - the correction that will be used, given whatever
; the settings store had in it. Same rule as ScrRotPick: a value that is
; not one of the legal ones falls back to the default and stays visible
; as wrong in `touch`, rather than stopping anything.
Procedure.i ScrTouchFlipPick(stored.i)
  If ScrTouchFlipOk(stored) = 0
    ProcedureReturn #SCR_TOUCH_ALIGNED
  EndIf
  ProcedureReturn stored
EndProcedure

; ----------------------------------------------------------------------
;  Step 1, as four procedures rather than two, because the SWAP moves
;  the ranges as well as the values and a caller that scaled a swapped
;  coordinate by the unswapped range would be out by the aspect ratio -
;  which on this panel is a factor of 1.6 and looks like a badly
;  calibrated screen rather than like a bug.
; ----------------------------------------------------------------------
Procedure.i ScrTouchPanelXMax(flip.i, txMax.i, tyMax.i)
  If (flip & #SCR_TOUCH_SWAP) <> 0
    ProcedureReturn tyMax
  EndIf
  ProcedureReturn txMax
EndProcedure

Procedure.i ScrTouchPanelYMax(flip.i, txMax.i, tyMax.i)
  If (flip & #SCR_TOUCH_SWAP) <> 0
    ProcedureReturn txMax
  EndIf
  ProcedureReturn tyMax
EndProcedure

Procedure.i ScrTouchPanelX(flip.i, tx.i, ty.i, txMax.i, tyMax.i)
  Define v.i
  Define m.i
  If (flip & #SCR_TOUCH_SWAP) <> 0
    v = ty
  Else
    v = tx
  EndIf
  If (flip & #SCR_TOUCH_INVX) <> 0
    m = ScrTouchPanelXMax(flip, txMax, tyMax)
    v = (m - 1) - v
  EndIf
  ProcedureReturn v
EndProcedure

Procedure.i ScrTouchPanelY(flip.i, tx.i, ty.i, txMax.i, tyMax.i)
  Define v.i
  Define m.i
  If (flip & #SCR_TOUCH_SWAP) <> 0
    v = tx
  Else
    v = ty
  EndIf
  If (flip & #SCR_TOUCH_INVY) <> 0
    m = ScrTouchPanelYMax(flip, txMax, tyMax)
    v = (m - 1) - v
  EndIf
  ProcedureReturn v
EndProcedure

; ----------------------------------------------------------------------
;  ScrTouchScale - v out of vMax, expressed out of outMax, clamped.
;
;  THE CLAMP IS NOT DEFENSIVE TIDYING. A controller reports the value
;  its own config block promised and no more, most of the time - but a
;  contact right on the bezel has been seen to read one count past the
;  end on parts of this family, and one count past the end here is a
;  write one pixel outside the surface. Clamping is cheaper than every
;  caller remembering.
; ----------------------------------------------------------------------
Procedure.i ScrTouchScale(v.i, vMax.i, outMax.i)
  Define r.i
  If vMax < 1 Or outMax < 1
    ProcedureReturn -1
  EndIf
  If v < 0
    v = 0
  EndIf
  If v > vMax - 1
    v = vMax - 1
  EndIf
  r = (v * outMax) / vMax
  If r > outMax - 1
    r = outMax - 1
  EndIf
  ProcedureReturn r
EndProcedure

; ----------------------------------------------------------------------
;  ScrTouchX / ScrTouchY - the whole map, in one function of its
;  arguments.
;
;    deg           the rotation the console is at on this panel
;    flip          the stored axis correction, 0..7
;    tx, ty        what the controller reported
;    txMax, tyMax  the controller's own ranges, out of its config block
;    lw, lh        the LOGICAL surface - the console's own width and
;                  height, which already carry whatever scale the
;                  display layer chose
;
;  Returns a pixel inside the logical surface, or -1 if the controller
;  would not say what its ranges are.
; ----------------------------------------------------------------------
Procedure.i ScrTouchX(deg.i, flip.i, tx.i, ty.i, txMax.i, tyMax.i, lw.i, lh.i)
  Define a.i
  Define b.i
  Define aMax.i
  Define bMax.i
  Define v.i

  If txMax < 1 Or tyMax < 1 Or lw < 1 Or lh < 1
    ProcedureReturn -1
  EndIf

  aMax = ScrTouchPanelXMax(flip, txMax, tyMax)
  bMax = ScrTouchPanelYMax(flip, txMax, tyMax)
  a = ScrTouchPanelX(flip, tx, ty, txMax, tyMax)
  b = ScrTouchPanelY(flip, tx, ty, txMax, tyMax)

  If deg = 90
    ; The console was turned clockwise onto the panel, so its x came
    ; from the panel's y.
    ProcedureReturn ScrTouchScale(b, bMax, lw)
  EndIf
  If deg = 270
    v = ScrTouchScale(b, bMax, lw)
    ProcedureReturn (lw - 1) - v
  EndIf
  If deg = 180
    ; THE SCALER'S MIRROR, NOT THE BUFFER'S. See the header.
    v = ScrTouchScale(a, aMax, lw)
    ProcedureReturn (lw - 1) - v
  EndIf
  ProcedureReturn ScrTouchScale(a, aMax, lw)
EndProcedure

Procedure.i ScrTouchY(deg.i, flip.i, tx.i, ty.i, txMax.i, tyMax.i, lw.i, lh.i)
  Define a.i
  Define b.i
  Define aMax.i
  Define bMax.i
  Define v.i

  If txMax < 1 Or tyMax < 1 Or lw < 1 Or lh < 1
    ProcedureReturn -1
  EndIf

  aMax = ScrTouchPanelXMax(flip, txMax, tyMax)
  bMax = ScrTouchPanelYMax(flip, txMax, tyMax)
  a = ScrTouchPanelX(flip, tx, ty, txMax, tyMax)
  b = ScrTouchPanelY(flip, tx, ty, txMax, tyMax)

  If deg = 90
    v = ScrTouchScale(a, aMax, lh)
    ProcedureReturn (lh - 1) - v
  EndIf
  If deg = 270
    ProcedureReturn ScrTouchScale(a, aMax, lh)
  EndIf
  If deg = 180
    v = ScrTouchScale(b, bMax, lh)
    ProcedureReturn (lh - 1) - v
  EndIf
  ProcedureReturn ScrTouchScale(b, bMax, lh)
EndProcedure
