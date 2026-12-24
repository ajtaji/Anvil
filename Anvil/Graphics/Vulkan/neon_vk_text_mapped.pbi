; SPDX-License-Identifier: MIT
; Text at any place and scale, by the installed TrueType face or the bitmap font. Included by
; neon_vk_chrome.pbi and by RaspberryPi4/Tests/Vulkan/neon_vk_scaled_text_gate.pi4.

; Apply canvas and camera geometry to positioned TrueType or bitmap glyphs.
; The atlas raster size and source-space advances remain unchanged.
Procedure.i NeonVkChromeTextMappedControls(font.i, xQ16.i, yQ16.i, *s, colour.i, spaceW.i, spaceH.i, targetW.i, targetH.i, cameraXQ16.i, cameraYQ16.i, zoomQ16.i, ignoreCamera.i,advanceQ16.i,snapToPixel.i,controlMode.i)
  If controlMode<0 Or controlMode>2 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS) : EndIf
  If snapToPixel<0 Or snapToPixel>1 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS) : EndIf
  If advanceQ16<0 Or advanceQ16>536870912 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS) : EndIf
  If nvcInFrame = 0 Or font < 0 Or font > 3 Or spaceW < 1 Or spaceH < 1 Or targetW < 1 Or targetH < 1 Or zoomQ16 < 1
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  If AnvilTrueTypeSlotSelected() < 0
    If advanceQ16<>0 Or snapToPixel<>1 Or controlMode<>0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
    ProcedureReturn nvcBitmapTextMapped(font, xQ16, yQ16, *s, colour, spaceW, spaceH, targetW, targetH, cameraXQ16, cameraYQ16, zoomQ16, ignoreCamera)
  EndIf
  nvcTTFontPixels = nvcTTFontHeightFor(font)
  If nvcTTFontPixels < 1 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ATLAS) : EndIf
  ProcedureReturn nvcTTTextMapped(xQ16, yQ16, *s, colour, 1, spaceW, spaceH, targetW, targetH, cameraXQ16, cameraYQ16, zoomQ16, ignoreCamera,advanceQ16,snapToPixel,controlMode)
EndProcedure

Procedure.i NeonVkChromeTextMappedSnap(font.i, xQ16.i, yQ16.i, *s, colour.i, spaceW.i, spaceH.i, targetW.i, targetH.i, cameraXQ16.i, cameraYQ16.i, zoomQ16.i, ignoreCamera.i,advanceQ16.i,snapToPixel.i)
  ProcedureReturn NeonVkChromeTextMappedControls(font,xQ16,yQ16,*s,colour,spaceW,spaceH,targetW,targetH,cameraXQ16,cameraYQ16,zoomQ16,ignoreCamera,advanceQ16,snapToPixel,0)
EndProcedure

Procedure.i NeonVkChromeTextMappedAdvance(font.i, xQ16.i, yQ16.i, *s, colour.i, spaceW.i, spaceH.i, targetW.i, targetH.i, cameraXQ16.i, cameraYQ16.i, zoomQ16.i, ignoreCamera.i,advanceQ16.i)
  ProcedureReturn NeonVkChromeTextMappedSnap(font,xQ16,yQ16,*s,colour,spaceW,spaceH,targetW,targetH,cameraXQ16,cameraYQ16,zoomQ16,ignoreCamera,advanceQ16,1)
EndProcedure

Procedure.i NeonVkChromeTextMapped(font.i, xQ16.i, yQ16.i, *s, colour.i, spaceW.i, spaceH.i, targetW.i, targetH.i, cameraXQ16.i, cameraYQ16.i, zoomQ16.i, ignoreCamera.i)
  ProcedureReturn NeonVkChromeTextMappedAdvance(font,xQ16,yQ16,*s,colour,spaceW,spaceH,targetW,targetH,cameraXQ16,cameraYQ16,zoomQ16,ignoreCamera,0)
EndProcedure
