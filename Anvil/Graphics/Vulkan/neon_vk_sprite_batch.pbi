; SPDX-License-Identifier: MIT
; A group of sprites kept until its end. Included by neon_vk_chrome.pbi and by
; RaspberryPi4/Tests/Vulkan/neon_vk_port_geometry_gate.pi4.

; Begin and Add retain commands only. End appends the entire group after all
; intervening draws, using the clip active at End. IDs refer to live images;
; replacing or clearing one invalidates the group rather than sampling a new
; generation under old geometry. The group may be submitted in later frames
; while its target geometry and image generations remain unchanged.
Procedure.i NeonVkChromeSpriteBatchBegin()
  If nvcReady = 0 Or nvcInFrame = 0 Or nvcRetainedBatchActive <> 0 Or nvcGridBatchActive <> 0 Or nvcBoxBatchActive <> 0 Or nvcPathKind <> #NVC_PATH_NONE
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  nvcRetainedBatchLogicalW = nvcLogicalW : nvcRetainedBatchLogicalH = nvcLogicalH
  nvcRetainedBatchTargetGeneration = nvcTargetGeneration
  nvcRetainedBatchCount = 0 : nvcRetainedBatchActive = 1
  ProcedureReturn #NEON_VK_CHROME_OK
EndProcedure

Procedure.i NeonVkChromeSpriteBatchAdd(id.i, x.i, y.i, sourceX.i, sourceY.i, sourceW.i, sourceH.i, drawW.i, drawH.i, colour.i, angleQ16.i, cameraX.i, cameraY.i, zoomQ16.i, ignoreCamera.i)
  Define setHandle.i, imageW.i, imageH.i, generation.i
  Define *item.NvcRetainedSprite
  If nvcInFrame = 0 Or nvcRetainedBatchActive = 0 Or nvcLogicalW <> nvcRetainedBatchLogicalW Or nvcLogicalH <> nvcRetainedBatchLogicalH Or nvcTargetGeneration <> nvcRetainedBatchTargetGeneration
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  If nvcRetainedBatchCount >= #NVC_RETAINED_BATCH_MAX
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY)
  EndIf
  If id < 1 Or id > #NVC_MULTI_SPRITE_MAX
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  If id = 1
    setHandle = nvcImageSpriteSet : imageW = nvcImageSpriteW : imageH = nvcImageSpriteH
    generation = nvcImageSpriteGeneration
  Else
    setHandle = nvcImageSpriteSets[id] : imageW = nvcImageSpriteWidths[id] : imageH = nvcImageSpriteHeights[id]
    generation = nvcImageSpriteGenerations[id]
  EndIf
  If setHandle = 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  If sourceX < 0 Or sourceY < 0 Or sourceW < 1 Or sourceH < 1 Or drawW < 1 Or drawH < 1
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  If sourceX >= imageW Or sourceY >= imageH Or sourceW > imageW - sourceX Or sourceH > imageH - sourceY
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  *item = @nvcRetainedItems[nvcRetainedBatchCount]
  *item\id = id : *item\generation = generation
  *item\x = x : *item\y = y
  *item\sourceX = sourceX : *item\sourceY = sourceY
  *item\sourceW = sourceW : *item\sourceH = sourceH
  *item\drawW = drawW : *item\drawH = drawH : *item\colour = colour
  *item\angleQ16 = angleQ16 : *item\cameraX = cameraX : *item\cameraY = cameraY
  *item\zoomQ16 = zoomQ16 : *item\ignoreCamera = ignoreCamera
  nvcRetainedBatchCount = nvcRetainedBatchCount + 1
  ProcedureReturn #NEON_VK_CHROME_OK
EndProcedure

Procedure.i NeonVkChromeSpriteBatchEnd()
  Define i.i, id.i, setHandle.i, imageW.i, imageH.i, generation.i, rc.i
  Define *item.NvcRetainedSprite
  If nvcInFrame = 0 Or nvcRetainedBatchActive = 0 Or nvcGridBatchActive <> 0 Or nvcBoxBatchActive <> 0 Or nvcPathKind <> #NVC_PATH_NONE
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  If nvcLogicalW <> nvcRetainedBatchLogicalW Or nvcLogicalH <> nvcRetainedBatchLogicalH Or nvcTargetGeneration <> nvcRetainedBatchTargetGeneration
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  If nvcRetainedBatchCount > nvcMaxQuads - nvcDrawCount Or nvcRetainedBatchCount * 6 > nvcMaxVertexQuads * 6 - nvcVertices
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY)
  EndIf
  If nvcBudgetCan(1, nvcRetainedBatchCount, nvcRetainedBatchCount * 6) = 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY) : EndIf
  If nvcRetainedBatchCount = 0
    nvcRetainedBatchActive = 0
    ProcedureReturn #NEON_VK_CHROME_OK
  EndIf
  ; The first pass is read-only: a bad later item cannot append an earlier one.
  For i = 0 To nvcRetainedBatchCount - 1
    *item = @nvcRetainedItems[i] : id = *item\id
    If id = 1
      setHandle = nvcImageSpriteSet : imageW = nvcImageSpriteW : imageH = nvcImageSpriteH
      generation = nvcImageSpriteGeneration
    Else
      setHandle = nvcImageSpriteSets[id] : imageW = nvcImageSpriteWidths[id] : imageH = nvcImageSpriteHeights[id]
      generation = nvcImageSpriteGenerations[id]
    EndIf
    If setHandle = 0 Or generation <> *item\generation
      ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
    EndIf
    rc = nvcSpriteTransformRegion(*item\x, *item\y, *item\sourceX, *item\sourceY, *item\sourceW, *item\sourceH, *item\drawW, *item\drawH, *item\colour, *item\angleQ16, *item\cameraX, *item\cameraY, *item\zoomQ16, *item\ignoreCamera, 0, 0, imageW, imageH, imageW, imageH, setHandle, 1)
    If rc <> #NEON_VK_CHROME_OK : ProcedureReturn rc : EndIf
  Next
  For i = 0 To nvcRetainedBatchCount - 1
    *item = @nvcRetainedItems[i] : id = *item\id
    If id = 1
      setHandle = nvcImageSpriteSet : imageW = nvcImageSpriteW : imageH = nvcImageSpriteH
    Else
      setHandle = nvcImageSpriteSets[id] : imageW = nvcImageSpriteWidths[id] : imageH = nvcImageSpriteHeights[id]
    EndIf
    rc = nvcSpriteTransformRegion(*item\x, *item\y, *item\sourceX, *item\sourceY, *item\sourceW, *item\sourceH, *item\drawW, *item\drawH, *item\colour, *item\angleQ16, *item\cameraX, *item\cameraY, *item\zoomQ16, *item\ignoreCamera, 0, 0, imageW, imageH, imageW, imageH, setHandle, 0)
    If rc <> #NEON_VK_CHROME_OK : ProcedureReturn rc : EndIf
  Next
  nvcRetainedBatchActive = 0 : nvcRetainedBatchCount = 0
  ProcedureReturn #NEON_VK_CHROME_OK
EndProcedure
