; SPDX-License-Identifier: MIT
; Where the corners of a turned, scaled sprite go. Included by neon_vk_chrome.pbi, and by
; RaspberryPi4/Tests/Vulkan/neon_vk_port_geometry_gate.pi4 with stand-ins around it.

Procedure nvcSpriteCornerQ8(centerXQ8.i, centerYQ8.i, localXQ8.i, localYQ8.i, cosQ16.i, sinQ16.i, *xQ8, *yQ8)
  PokeI(*xQ8, centerXQ8 + (localXQ8 * cosQ16 - localYQ8 * sinQ16) / 65536)
  PokeI(*yQ8, centerYQ8 + (localXQ8 * sinQ16 + localYQ8 * cosQ16) / 65536)
EndProcedure

; `x,y` and `drawW,drawH` are Neon's pre-camera top-left and scaled size.
; Camera coordinates are in the same logical canvas. A positive Q16 radian
; angle rotates clockwise on the screen, as in DrawGLSprite. `zoomQ16=65536`
; is 1.0. This records vertices only; V3D samples/blends the image.
Procedure.i nvcSpriteTransformRegion(x.i, y.i, sourceX.i, sourceY.i, sourceW.i, sourceH.i, drawW.i, drawH.i, colour.i, angleQ16.i, cameraX.i, cameraY.i, zoomQ16.i, ignoreCamera.i, atlasX.i, atlasY.i, spriteW.i, spriteH.i, textureW.i, textureH.i, setHandle.i, dryRun.i)
  Define xQ8.i, yQ8.i, wQ8.i, hQ8.i, centerXQ8.i, centerYQ8.i
  Define halfWQ8.i, halfHQ8.i, cosQ16.i, sinQ16.i, first.i
  Define tlX.i, tlY.i, trX.i, trY.i, blX.i, blY.i, brX.i, brY.i
  Define u0.i, u1.i, v0.i, v1.i
  If nvcInFrame = 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  If sourceX < 0 Or sourceY < 0 Or sourceW < 1 Or sourceH < 1 Or drawW < 1 Or drawH < 1
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  If sourceX >= spriteW Or sourceY >= spriteH Or sourceW > spriteW - sourceX Or sourceH > spriteH - sourceY
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  If textureW < 1 Or textureH < 1 Or setHandle = 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  ; These input limits precede every fixed-point product and turn reduction.
  ; They keep all Q8 and Q16 intermediates in signed 64-bit range.
  If x < -16384 Or x > 16384 Or y < -16384 Or y > 16384
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  If drawW > 4096 Or drawH > 4096 Or angleQ16 < -#NVC_SPRITE_MAX_ANGLE_Q16 Or angleQ16 > #NVC_SPRITE_MAX_ANGLE_Q16
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  If nvcLogicalW < 1 Or nvcLogicalH < 1 Or nvcLogicalW > 8192 Or nvcLogicalH > 8192 Or nvcPhysicalW < 1 Or nvcPhysicalH < 1 Or nvcPhysicalW > 8192 Or nvcPhysicalH > 8192
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  If ignoreCamera = 0
    If cameraX < -16384 Or cameraX > 16384 Or cameraY < -16384 Or cameraY > 16384 Or zoomQ16 < 1 Or zoomQ16 > 1048576
      ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
    EndIf
  EndIf
  If nvcGridBatchActive <> 0 Or nvcBoxBatchActive <> 0 Or nvcDrawCount >= nvcMaxQuads Or nvcVertices + 6 > nvcMaxVertexQuads * 6
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY)
  EndIf
  xQ8 = x * 256 : yQ8 = y * 256
  wQ8 = drawW * 256 : hQ8 = drawH * 256
  If ignoreCamera = 0
    centerXQ8 = nvcLogicalW * 128 : centerYQ8 = nvcLogicalH * 128
    xQ8 = centerXQ8 + ((xQ8 - cameraX * 256 - centerXQ8) * zoomQ16) / 65536
    yQ8 = centerYQ8 + ((yQ8 - cameraY * 256 - centerYQ8) * zoomQ16) / 65536
    wQ8 = (wQ8 * zoomQ16) / 65536 : hQ8 = (hQ8 * zoomQ16) / 65536
  EndIf
  If wQ8 < 1 Or hQ8 < 1 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS) : EndIf
  halfWQ8 = wQ8 / 2 : halfHQ8 = hQ8 / 2
  centerXQ8 = xQ8 + halfWQ8 : centerYQ8 = yQ8 + halfHQ8
  nvcSpriteTrigQ16(angleQ16, @cosQ16, @sinQ16)
  nvcSpriteCornerQ8(centerXQ8, centerYQ8, -halfWQ8, -halfHQ8, cosQ16, sinQ16, @tlX, @tlY)
  nvcSpriteCornerQ8(centerXQ8, centerYQ8, halfWQ8, -halfHQ8, cosQ16, sinQ16, @trX, @trY)
  nvcSpriteCornerQ8(centerXQ8, centerYQ8, -halfWQ8, halfHQ8, cosQ16, sinQ16, @blX, @blY)
  nvcSpriteCornerQ8(centerXQ8, centerYQ8, halfWQ8, halfHQ8, cosQ16, sinQ16, @brX, @brY)
  If tlX < -#NVC_SPRITE_Q8_LIMIT Or tlX > #NVC_SPRITE_Q8_LIMIT Or tlY < -#NVC_SPRITE_Q8_LIMIT Or tlY > #NVC_SPRITE_Q8_LIMIT Or trX < -#NVC_SPRITE_Q8_LIMIT Or trX > #NVC_SPRITE_Q8_LIMIT Or trY < -#NVC_SPRITE_Q8_LIMIT Or trY > #NVC_SPRITE_Q8_LIMIT
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  If blX < -#NVC_SPRITE_Q8_LIMIT Or blX > #NVC_SPRITE_Q8_LIMIT Or blY < -#NVC_SPRITE_Q8_LIMIT Or blY > #NVC_SPRITE_Q8_LIMIT Or brX < -#NVC_SPRITE_Q8_LIMIT Or brX > #NVC_SPRITE_Q8_LIMIT Or brY < -#NVC_SPRITE_Q8_LIMIT Or brY > #NVC_SPRITE_Q8_LIMIT
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  If nvcBudgetCan(1, 1, 6) = 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY) : EndIf
  If dryRun <> 0 : ProcedureReturn #NEON_VK_CHROME_OK : EndIf
  u0 = GraphicsF32RatioBits(atlasX + sourceX, textureW) : u1 = GraphicsF32RatioBits(atlasX + sourceX + sourceW, textureW)
  v0 = GraphicsF32RatioBits(atlasY + sourceY, textureH) : v1 = GraphicsF32RatioBits(atlasY + sourceY + sourceH, textureH)
  If nvcBudgetCan(1, 1, 6) = 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY) : EndIf
  nvcBudgetVertices(1, 6)
  first = nvcVertices
  nvcSpriteVertexQ8(first + 0, tlX, tlY, u0, v0)
  nvcSpriteVertexQ8(first + 1, blX, blY, u0, v1)
  nvcSpriteVertexQ8(first + 2, brX, brY, u1, v1)
  nvcSpriteVertexQ8(first + 3, tlX, tlY, u0, v0)
  nvcSpriteVertexQ8(first + 4, brX, brY, u1, v1)
  nvcSpriteVertexQ8(first + 5, trX, trY, u1, v0)
  nvcVertices = nvcVertices + 6
  ProcedureReturn nvcDrawSet(first, 6, colour, setHandle)
EndProcedure
