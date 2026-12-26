; SPDX-License-Identifier: MIT
; A laid out TrueType text through the camera and the canvas to vertices. Included by
; neon_vk_chrome.pbi and by RaspberryPi4/Tests/Vulkan/neon_vk_scaled_text_gate.pi4.

Procedure.i nvcTTRoundDiv(numerator.i, denominator.i)
  If numerator < 0 : ProcedureReturn -((0 - numerator + denominator / 2) / denominator) : EndIf
  ProcedureReturn (numerator + denominator / 2) / denominator
EndProcedure

Procedure.i nvcTTTextMapped(xQ16.i, yQ16.i, *s, colour.i, mapped.i, spaceW.i, spaceH.i, targetW.i, targetH.i, cameraXQ16.i, cameraYQ16.i, zoomQ16.i, ignoreCamera.i,advanceQ16.i,snapToPixel.i,controlMode.i)
  Define length.i, i.i, slot.i, generation.i, entry.i, rc.i, laid.i = -1, kept.i
  Define count.i, lines.i, measured.i, visible.i, originX.i, baseline.i, anchorX.i, anchorY.i, lineAscent.i, units.i, first.i, uv0.i, uv1.i, vv0.i, vv1.i
  Define leftQ16.i, topQ16.i, rightQ16.i, bottomQ16.i, centerXQ16.i, centerYQ16.i
  If advanceQ16<0 Or advanceQ16>536870912 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS) : EndIf
  If snapToPixel<0 Or snapToPixel>1 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS) : EndIf
  If controlMode<0 Or controlMode>2 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS) : EndIf
  nvcTTErrorStage = 0 : nvcTTUnitsProbe = 0 : nvcTTCountProbe = 0
  nvcTTLinesProbe = 0 : nvcTTMeasuredProbe = 0 : nvcTTMetricsStateProbe = 0
  If nvcGridBatchActive <> 0 Or nvcBoxBatchActive <> 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  If *s = 0 : ProcedureReturn #NEON_VK_CHROME_OK : EndIf
  If nvcTTDirty <> 0 : nvcTTErrorStage = 1 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  slot = AnvilTrueTypeSlotSelected()
  If slot < 0 Or AnvilTrueTypeSlotParserBound() = 0 : nvcTTErrorStage = 2 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  While length < 4096 And PeekA(*s + length) <> 0 : length + 1 : Wend
  If length >= 4096 : nvcTTErrorStage = 3 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY) : EndIf
  ; Match NeonVkChromeMeasureWidth: chrome text stays on one line at the
  ; framebuffer edge and lets the scissor clip its overflow.
  generation = AnvilTrueTypeSlotGeneration(slot)
  entry = nvcTTLCFind(*s, length, slot, generation, nvcTTFontPixels,advanceQ16,controlMode)
  If entry >= 0
    ; Drawn so before: its corners are kept, and nothing of it is worked out again.
    laid = entry
    kept = nvcTKFind(entry, xQ16, yQ16, mapped, spaceW, spaceH, targetW, targetH, cameraXQ16, cameraYQ16, zoomQ16, ignoreCamera, snapToPixel)
    If kept >= 0 : nvcTTLCHits + 1 : nvcTTLayoutRc = 1 : ProcedureReturn nvcTKDraw(kept, colour) : EndIf
    nvcTTLCLoad(entry)
    count = nvcTTLCCount[entry] : lines = nvcTTLCLines[entry] : measured = nvcTTLCMeasured[entry]
    rc = 1 : nvcTTLCHits + 1
  Else
    rc = AnvilTrueTypeLayoutUtf8Controls(*s, length, nvcTTFontPixels, 0, nvcTTFontPixels + 2, @nvcTTLayoutGlyph[0], @nvcTTLayoutX[0], @nvcTTLayoutY[0], @nvcTTLayoutAdvance[0], #ANVIL_TTL_ALIGN_LEFT, #NEON_VK_CHROME_TT_RUN_GLYPHS, @count, @lines, @measured,advanceQ16,controlMode)
    nvcTTLCMisses + 1
    If rc <> 0 And lines = 1 : nvcTTLCStore(*s, length, slot, generation, nvcTTFontPixels, count, lines, measured,advanceQ16,controlMode) : EndIf
  EndIf
  nvcTTLayoutRc = rc
  nvcTTLayoutError = AnvilTrueTypeLayoutError()
  nvcTTCountProbe = count : nvcTTLinesProbe = lines : nvcTTMeasuredProbe = measured
  nvcTTMetricsStateProbe = AnvilTrueTypeMetricsOpenState()
  If rc = 0 Or count < 0 Or count > #NEON_VK_CHROME_TT_RUN_GLYPHS : nvcTTErrorStage = 4 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ATLAS) : EndIf
  generation = AnvilTrueTypeSlotGeneration(slot)
  units = AnvilTrueTypeUnitsPerEm()
  nvcTTUnitsProbe = units
  If units < 1 : nvcTTErrorStage = 7 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ATLAS) : EndIf
  lineAscent = (AnvilTrueTypeAscender() * nvcTTFontPixels) / units
  If mapped <> 0
    If spaceW < 1 Or spaceH < 1 Or targetW < 1 Or targetH < 1 Or spaceW > 8192 Or spaceH > 8192 Or targetW > 8192 Or targetH > 8192 Or zoomQ16 < 1 Or zoomQ16 > 1048576
      nvcTTErrorStage = 9 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
    EndIf
    If xQ16 < -1000000000000 Or xQ16 > 1000000000000 Or yQ16 < -1000000000000 Or yQ16 > 1000000000000 Or cameraXQ16 < -1000000000000 Or cameraXQ16 > 1000000000000 Or cameraYQ16 < -1000000000000 Or cameraYQ16 > 1000000000000
      nvcTTErrorStage = 9 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY)
    EndIf
    centerXQ16 = spaceW * 32768 : centerYQ16 = spaceH * 32768
  Else
    anchorX = xQ16 / 65536 : anchorY = yQ16 / 65536
  EndIf
  For i = 0 To count - 1
    entry = nvcTTCacheFind(slot, generation, nvcTTFontPixels, nvcTTLayoutGlyph[i])
    If entry < 0 : nvcTTErrorStage = 5 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY) : EndIf
    If nvcTTW[entry] > 0 And nvcTTH[entry] > 0
      visible + 1
      If mapped <> 0
        leftQ16 = xQ16 + nvcTTLayoutX[i] + nvcTTBearingX[entry] * 65536
        topQ16 = yQ16 + lineAscent * 65536 - nvcTTLayoutY[i] - nvcTTBearingY[entry] * 65536
        ; Per-reference geometry policy; layout and atlas identity are unchanged.
        ; Apply before camera/target mapping, matching the desktop ordering.
        If snapToPixel<>0
          leftQ16 = nvcTTRoundDiv(leftQ16, 65536) * 65536
          topQ16 = nvcTTRoundDiv(topQ16, 65536) * 65536
        EndIf
        If leftQ16 < -1000000000000 Or leftQ16 > 1000000000000 Or topQ16 < -1000000000000 Or topQ16 > 1000000000000
          nvcTTErrorStage = 9 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY)
        EndIf
        If ignoreCamera = 0
          leftQ16 = centerXQ16 + ((leftQ16 - cameraXQ16 - centerXQ16) * zoomQ16) / 65536
          topQ16 = centerYQ16 + ((topQ16 - cameraYQ16 - centerYQ16) * zoomQ16) / 65536
          rightQ16 = leftQ16 + nvcTTW[entry] * zoomQ16
          bottomQ16 = topQ16 + nvcTTH[entry] * zoomQ16
        Else
          rightQ16 = leftQ16 + nvcTTW[entry] * 65536
          bottomQ16 = topQ16 + nvcTTH[entry] * 65536
        EndIf
        If leftQ16 < -1000000000000 Or leftQ16 > 1000000000000 Or topQ16 < -1000000000000 Or topQ16 > 1000000000000 Or rightQ16 < -1000000000000 Or rightQ16 > 1000000000000 Or bottomQ16 < -1000000000000 Or bottomQ16 > 1000000000000
          nvcTTErrorStage = 9 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY)
        EndIf
        nvcTTMapX0Q8[i] = nvcTTRoundDiv(leftQ16 * targetW, spaceW * 256)
        nvcTTMapY0Q8[i] = nvcTTRoundDiv(topQ16 * targetH, spaceH * 256)
        nvcTTMapX1Q8[i] = nvcTTRoundDiv(rightQ16 * targetW, spaceW * 256)
        nvcTTMapY1Q8[i] = nvcTTRoundDiv(bottomQ16 * targetH, spaceH * 256)
        If nvcTTMapX0Q8[i] < -#NVC_SPRITE_Q8_LIMIT Or nvcTTMapX0Q8[i] > #NVC_SPRITE_Q8_LIMIT Or nvcTTMapY0Q8[i] < -#NVC_SPRITE_Q8_LIMIT Or nvcTTMapY0Q8[i] > #NVC_SPRITE_Q8_LIMIT Or nvcTTMapX1Q8[i] < -#NVC_SPRITE_Q8_LIMIT Or nvcTTMapX1Q8[i] > #NVC_SPRITE_Q8_LIMIT Or nvcTTMapY1Q8[i] < -#NVC_SPRITE_Q8_LIMIT Or nvcTTMapY1Q8[i] > #NVC_SPRITE_Q8_LIMIT
          nvcTTErrorStage = 9 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY)
        EndIf
      EndIf
    EndIf
  Next
  If visible = 0 : nvcGlyphs = nvcGlyphs + count : ProcedureReturn #NEON_VK_CHROME_OK : EndIf
  If nvcDrawCount >= nvcMaxQuads Or nvcVertices + visible * 6 > nvcMaxVertexQuads * 6
    nvcTTErrorStage = 6 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY)
  EndIf
  If nvcBudgetCan(0, 1, visible * 6) = 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY) : EndIf
  nvcGlyphs = nvcGlyphs + count : nvcRuns = nvcRuns + visible
  nvcBudgetVertices(0, visible * 6)
  first = nvcVertices
  For i = 0 To count - 1
    entry = nvcTTCacheFind(slot, generation, nvcTTFontPixels, nvcTTLayoutGlyph[i])
    If nvcTTW[entry] > 0 And nvcTTH[entry] > 0
      uv0 = GraphicsF32RatioBits(nvcTTX[entry], nvcAtlasW)
      uv1 = GraphicsF32RatioBits(nvcTTX[entry] + nvcTTW[entry], nvcAtlasW)
      vv0 = GraphicsF32RatioBits(nvcTTY[entry], nvcAtlasH)
      vv1 = GraphicsF32RatioBits(nvcTTY[entry] + nvcTTH[entry], nvcAtlasH)
      If mapped <> 0
        nvcIncludeQuadBounds(nvcVertices, first, nvcTTMapX0Q8[i], nvcTTMapY0Q8[i], nvcTTMapX1Q8[i], nvcTTMapY1Q8[i])
        nvcGlyphQuadQ8(nvcVertices, nvcTTMapX0Q8[i], nvcTTMapY0Q8[i], nvcTTMapX1Q8[i], nvcTTMapY1Q8[i], uv0, vv0, uv1, vv1)
      Else
        originX = anchorX + nvcTTFixed16Floor(nvcTTLayoutX[i])
        baseline = anchorY + lineAscent - nvcTTFixed16Floor(nvcTTLayoutY[i])
        nvcBoundedQuad(nvcVertices, first, originX + nvcTTBearingX[entry], baseline - nvcTTBearingY[entry], originX + nvcTTBearingX[entry] + nvcTTW[entry], baseline - nvcTTBearingY[entry] + nvcTTH[entry], uv0, vv0, uv1, vv1)
      EndIf
      nvcVertices + 6
    EndIf
  Next
  If visible = 0 : ProcedureReturn #NEON_VK_CHROME_OK : EndIf
  If mapped <> 0
    ; Mapped vertices use Q8. Round the union outward once per text draw.
    nvcQuadLeft = nvcTTFixed16Floor(nvcQuadLeft * 256)
    nvcQuadTop = nvcTTFixed16Floor(nvcQuadTop * 256)
    nvcQuadRight = -nvcTTFixed16Floor(-nvcQuadRight * 256)
    nvcQuadBottom = -nvcTTFixed16Floor(-nvcQuadBottom * 256)
  EndIf
  If laid >= 0 : nvcTKStore(first, visible, count) : EndIf
  rc = nvcDrawQuads(first, visible * 6, colour, 0, 0)
  If rc <> #NEON_VK_CHROME_OK : nvcTTErrorStage = 8 : EndIf
  ProcedureReturn rc
EndProcedure
