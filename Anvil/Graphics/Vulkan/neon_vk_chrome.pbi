XIncludeFile "Anvil/Graphics/Vulkan/neon_vk_target_info.pbi"
; neon_vk_chrome.pbi - resident Neon chrome renderer over public Vulkan.
;
; Include after the shared Neon frontend, atlas raster, colour/float helpers,
; vk_api.pbi, vk_spirv_fixtures.pbi and the selected Vulkan implementation.
; This layer owns its Vulkan resources and command buffer,
; but not the caller's device, queue, command pool, render pass or framebuffer.
; Presentation remains a display/WSI decision: End publishes one present
; intent after its one successful frame submission, and the owner consumes it.
;
; NeonFrameBegin/NeonFrameEnd are deliberately never called here.  Create
; installs Neon's renderer-neutral primitive hooks only after every
; persistent resource and the CPU-atlas upload are complete.

#NEON_VK_CHROME_OK             = 0
#NEON_VK_CHROME_ERR_ARGS       = -21201
#NEON_VK_CHROME_ERR_STATE      = -21202
#NEON_VK_CHROME_ERR_CAPACITY   = -21203
#NEON_VK_CHROME_ERR_ATLAS      = -21204
#NEON_VK_CHROME_ERR_VULKAN     = -21205

#NEON_VK_CHROME_VERTEX_BYTES   = 24
#NEON_VK_CHROME_ATLAS_PAD      = 64
#NEON_VK_CHROME_MAX_QUADS      = #ANVIL_VK_MAX_RECORDED_DRAWS
#NEON_VK_CHROME_MAX_VERTICES   = #NEON_VK_CHROME_MAX_QUADS * 6
; Draw records have the shared recording-pool ceiling. Existing callers keep
; the smaller limit they requested. This is the vertex CEILING a caller may ask
; NeonVkChromeCreateWithCapacities for; the vertex buffer is sized from what the
; caller asked, 144 bytes a quad at the current 24-byte stride. The resident
; console asks for its own figure (#AVC_MAX_QUADS in vulkan_console.pi4, 20,992
; quads = 3,022,848 bytes), so raising this ceiling costs the monitor nothing.
; The ceiling includes both native vertex families in the same frame:
; 32 bytes per cached outline point, 24 per textured vertex, and at most
; 16 bytes of slot padding per flat draw. This is an allocation ceiling,
; not a default allocation; explicitly smaller buffers still refuse cleanly.
#NEON_VK_CHROME_MAX_VERTEX_QUADS = ((#NEON_MAX_VERTS * 32 + #NEON_MAX_TVERTS * 24 + #NEON_MAX_DRAWS * 16) + 143) / 144
; A path may use the entire native flat input budget. Emitted GPU storage
; remains independently bounded, including line/outline expansion.
; A program whose paths are shorter may set it before including this file:
; nvcPathX/Y and nvcSavedPathX/Y take 32 bytes per point between them
; (8 MB at 262144 points).
CompilerIf Not Defined(NEON_VK_CHROME_MAX_PATH_POINTS, #PB_Constant)
  #NEON_VK_CHROME_MAX_PATH_POINTS = #NEON_MAX_VERTS
CompilerEndIf
#NEON_VK_CHROME_WAIT_NS        = 2000000000
#NEON_VK_CHROME_F_ONE          = $3F800000
#NVC_SPRITE_Q8_LIMIT           = 1500000
#NVC_SPRITE_TAU_Q16            = 411775
#NVC_SPRITE_PI_Q16             = 205887
#NVC_SPRITE_HALF_PI_Q16        = 102944
#NVC_SPRITE_MAX_ANGLE_Q16      = 6588400 ; sixteen signed turns
#NVC_MULTI_SPRITE_MAX          = 16
#NVC_RETAINED_BATCH_MAX        = 128
#NVC_PARTICLE_MAX              = 10000
#NVC_PARTICLE_PALETTE_W        = 128
#NVC_PARTICLE_PALETTE_H        = 80
#NVC_PARTICLE_PALETTE_BYTES    = #NVC_PARTICLE_PALETTE_W * #NVC_PARTICLE_PALETTE_H * 4
#NVC_PARTICLE_CLIP_CACHE       = 4096
#NVC_SPRITE_SHELF_H            = 256
#NEON_VK_CHROME_TT_ATLAS_W     = 512
; Keep the image and persistent staging buffer within the shared 16 MiB
; Vulkan heap alongside renderer targets, vertices, and backend state. A
; 512x1024 RGBA atlas uses 2 MiB for each of those two allocations.
; Larger targets may fail allocation cleanly if the board heap is insufficient.
#NEON_VK_CHROME_TT_ATLAS_H     = 1024
#NEON_VK_CHROME_TT_CACHE_MAX   = 512
#NVC_TT_INDEX_SIZE             = 1024
#NVC_TT_PARTIAL_MAX_TILES      = 256
#NEON_VK_CHROME_TT_COVERAGE    = 1048576
#NEON_VK_CHROME_TT_RUN_GLYPHS  = 4096

#NVC_PATH_NONE                 = 0
#NVC_PATH_FAN                  = 1
#NVC_PATH_LINES                = 2

; A retained batch keeps draw parameters, not image ownership. An image ID
; must keep the generation captured by Add until each End submission.
Structure NvcRetainedSprite
  id.i
  generation.i
  x.i
  y.i
  sourceX.i
  sourceY.i
  sourceW.i
  sourceH.i
  drawW.i
  drawH.i
  colour.i
  angleQ16.i
  cameraX.i
  cameraY.i
  zoomQ16.i
  ignoreCamera.i
EndStructure

; Colour is packed AARRGGBB. The active chrome scissor clips the batch.
Structure NvcParticle
  x.i
  y.i
  width.i
  height.i
  colour.i
  angleQ16.i
  cameraX.i
  cameraY.i
  zoomQ16.i
  ignoreCamera.i
EndStructure

; Two fixed corner banks keep the currently prepared frame intact while a
; new list is validated. Each record has four transformed Q8 corners.
Structure NvcParticleCorners
  x0.i : y0.i
  x1.i : y1.i
  x2.i : y2.i
  x3.i : y3.i
EndStructure
Global nvcParticleFloatPrepared.i


Global nvcReady.i
Global nvcInFrame.i
Global nvcAsync.i, nvcSubmitNoWait.i, nvcFramePending.i     ; a frame finished later: see NeonVkChromeFinish
Global nvcTTCacheEpoch.i               ; goes up whenever letters may lie elsewhere in the atlas than they did
Global nvcMapped.i
Global nvcTargetGeneration.i
Global nvcNextTargetGeneration.i
Global nvcNextFrameSequence.q
#NVC_MAX_GENERATION          = $7FFFFFFFFFFFFFFF
Global nvcHooksInstalled.i
Global nvcError.i
Global nvcWidth.i
Global nvcHeight.i
Global nvcLogicalW.i
Global nvcLogicalH.i
Global nvcPhysicalW.i
Global nvcPhysicalH.i
Global nvcPitch.i
Global nvcRotation.i
Global nvcMaxQuads.i
Global nvcMaxVertexQuads.i
Global nvcVertices.i
Global nvcExternalVertices.i
Global nvcDrawCount.i
; Logical family units are independent of the shared physical vertex cursor.
; Path points are charged once; repeated outline/fill draws reuse those units.
Global nvcFlatDraws.i, nvcFlatVertices.i, nvcTexDraws.i, nvcTexVertices.i
Global nvcBoxes.i, nvcGlyphs.i, nvcRuns.i, nvcTexGlyphs.i, nvcClipped.i, nvcClipOn.i
Global Dim nvcBitmapPlan.NeonAtlasGlyphUV[4096]
Global Dim nvcBitmapPlanLive.i[4096]
; Set only while a frame command buffer can be discarded without a submit.
Global nvcFrameAbortable.i
; An optional producer owns device-tied resources outside Chrome. Its CSD
; quarantine also covers work which Vulkan device-idle cannot observe.
Global nvcResourceOwners.i
Global nvcExternalProducerAttached.i
Global nvcExternalProducerQuarantined.i
Global nvcRetainedBatchActive.i
Global nvcRetainedBatchCount.i
Global nvcRetainedBatchLogicalW.i
Global nvcRetainedBatchLogicalH.i
Global nvcRetainedBatchTargetGeneration.i
Global Dim nvcRetainedItems.NvcRetainedSprite[#NVC_RETAINED_BATCH_MAX]
Global Dim nvcParticleItems.NvcParticle[#NVC_PARTICLE_MAX]
Global Dim nvcParticleCornersA.NvcParticleCorners[#NVC_PARTICLE_MAX]
Global Dim nvcParticleCornersB.NvcParticleCorners[#NVC_PARTICLE_MAX]
Global nvcParticleCornerBank.i
Global nvcParticleCount.i
Global nvcParticlePrepared.i
Global nvcParticleStageSafe.i
Global nvcParticleUploaded.i
Global nvcParticleTargetGeneration.i
Global nvcParticleLogicalW.i
Global nvcParticleLogicalH.i
Global Dim nvcParticleU.i[#NVC_PARTICLE_PALETTE_W]
Global Dim nvcParticleV.i[#NVC_PARTICLE_PALETTE_H]
Global Dim nvcParticleXKey.i[#NVC_PARTICLE_CLIP_CACHE]
Global Dim nvcParticleXBits.i[#NVC_PARTICLE_CLIP_CACHE]
Global Dim nvcParticleXGen.i[#NVC_PARTICLE_CLIP_CACHE]
Global Dim nvcParticleYKey.i[#NVC_PARTICLE_CLIP_CACHE]
Global Dim nvcParticleYBits.i[#NVC_PARTICLE_CLIP_CACHE]
Global Dim nvcParticleYGen.i[#NVC_PARTICLE_CLIP_CACHE]
Global nvcGridBatchActive.i
Global nvcGridBatchFirst.i
Global nvcGridBatchSlot.i
Global nvcGridBatchGeneration.i
Global nvcBoxBatchActive.i
Global nvcBoxBatchFirst.i
Global nvcBoxBatchCount.i
Global nvcBoxBatchColour.i
Global nvcBoxBatchClipX.i
Global nvcBoxBatchClipY.i
Global nvcBoxBatchClipW.i
Global nvcBoxBatchClipH.i
Global nvcPathKind.i
Global nvcPathCount.i
Global nvcPathError.i
Global Dim nvcPathX.i[#NEON_VK_CHROME_MAX_PATH_POINTS]
Global Dim nvcPathY.i[#NEON_VK_CHROME_MAX_PATH_POINTS]

Global nvcPhysical.i
Global nvcDevice.i
Global nvcQueue.i
Global nvcCommandPool.i
Global nvcRenderPass.i
Global nvcFramebuffer.i
Global nvcCommand.i
 ; Cached state belongs only to this adapter's private command recording.
Global nvcStateScissorValid.i,nvcStateSetValid.i,nvcStateTintValid.i
Global nvcStateScissor.VkRect2D
Global nvcStateSet.i,nvcStateSetLayout.i,nvcStateColour.i,nvcStateTintLayout.i
Global nvcStateFaults.i
; Which frame is being recorded, for those who keep a buffer of their own by frames, and what
; frees it with the rest (neon_vk_shapes.pbi).
Global nvcFrameNumber.i
Procedure nvcNoShapes()
EndProcedure
Global nvcShapesGone.i = @nvcNoShapes
Procedure.i nvcNoShapesToMake()
  ProcedureReturn 0
EndProcedure
Global nvcShapesSwap.i = @nvcNoShapes  ; and what changes their buffer when the frames change places: nvcSetsSwap
Global nvcShapesSecond.i = @nvcNoShapesToMake      ; and gives the second set one, if the first has one
; PASSES BEFORE THE FRAME'S OWN. The recording of a frame may be opened before its pass begins, and small passes
; of its own recorded into it: the glass of neon_vk_glass.pbi blurs so what the frame then draws. All of it is one
; submission, so nothing waits for the graphics unit in between.
Global nvcPrelude.i                    ; the recording is open and none of its passes is; the frame's own comes later
Global nvcLent.i                       ; the geometry of the target is another picture's for a while
Global nvcGlassGone.i = @nvcNoShapes   ; frees what the glass has, with the chrome's own
Global nvcGlassLeft.i = @nvcNoShapes   ; the recording is dropped: the target's geometry goes back
Procedure nvcDrawStateInvalidate()
  nvcStateScissorValid=0 : nvcStateSetValid=0 : nvcStateTintValid=0
EndProcedure
Global nvcFence.i
; TWO FRAMES IN HAND (2026-12-26). What the graphics unit reads of a frame - its command buffer, its vertices, its
; indices and its shapes - is the unit's until the frame is done, and there was one set of it, so the next frame could
; be recorded only then. With NeonVkChromeOverlap(1) there are two. NeonVkChromeBeginOver records a frame into the
; other set while the unit still draws the one before. The two sets trade places in the variables: nvcCommand,
; nvcVertexBuffer and the rest are always the set of the frame in hand, nvcOther... the set of the frame before.
; ONE SUBMISSION AT A TIME STAYS THE RULE: nvcSubmitAndWait refuses while the other set's frame is on the unit, so
; its owner has it finished first (NeonVkChromeFramePoll, NeonVkChromeFinish). All of it is one core's.
Global nvcOverlap.i, nvcOverlapN.i     ; allowed; and frames begun while the one before was being drawn
Global nvcOtherPending.i               ; the other set's frame is on the graphics unit
Global nvcOtherCommand.i, nvcOtherFence.i, nvcOtherVertexBuffer.i, nvcOtherVertexMemory.i
; One suspended window frame; independent render-target scopes do not nest.
; The parent has finished on the GPU but has not been published for display.
Global nvcSuspended.i,nvcContinuationPass.i
Global nvcSuspendedTarget.NeonVkTargetInfo
Global nvcSavedVertices.i
Global nvcSavedExternalVertices.i
Global nvcSavedDrawCount.i
Global nvcSavedFlatDraws.i
Global nvcSavedFlatVertices.i
Global nvcSavedTexDraws.i
Global nvcSavedTexVertices.i
Global nvcSavedBoxes.i
Global nvcSavedGlyphs.i
Global nvcSavedRuns.i
Global nvcSavedTexGlyphs.i
Global nvcSavedClipped.i
Global nvcSavedClipOn.i
Global nvcSavedClipX.i
Global nvcSavedClipY.i
Global nvcSavedClipW.i
Global nvcSavedClipH.i
Global nvcSavedViewportX.i
Global nvcSavedViewportY.i
Global nvcSavedViewportW.i
Global nvcSavedViewportH.i
Global nvcSavedPathKind.i
Global nvcSavedPathCount.i
Global nvcSavedPathError.i
Global nvcSavedAsync.i
Global nvcSavedAtlasRasterCountAtFrame.i
Global nvcSavedAtlasUploadAtFrame.i
Global Dim nvcSavedPathX.i[#NEON_VK_CHROME_MAX_PATH_POINTS]
Global Dim nvcSavedPathY.i[#NEON_VK_CHROME_MAX_PATH_POINTS]


Global nvcVertexBuffer.i
Global nvcVertexMemory.i
Global nvcUniformBuffer.i
Global nvcUniformMemory.i
Global nvcAtlasImage.i
Global nvcAtlasMemory.i
Global nvcAtlasView.i
Global nvcSampler.i
Global nvcLinearSampler.i
Global nvcUploadBuffer.i
Global nvcUploadMemory.i
Global nvcSetLayout.i
Global nvcDescriptorPool.i
Global nvcDescriptorSet.i
Global nvcPipelineLayout.i
Global nvcPipeline.i
Global nvcRetroPipeline.i
Global nvcFanPipeline.i
Global nvcParticleImage.i
Global nvcParticleMemory.i
Global nvcParticleView.i
Global nvcParticleSet.i
Global nvcParticleStage.i
Global nvcParticleStageMemory.i
Global nvcParticleMapped.i

; Slot 1 keeps the original public image state. Slots 2..16 use identical
; independent image, view, descriptor and device-memory ownership.
Global nvcImageSpriteImage.i
Global nvcImageSpriteMemory.i
Global nvcImageSpriteView.i
Global nvcImageSpriteSet.i
Global nvcImageSpriteW.i
Global nvcImageSpriteH.i
Global nvcImageSpriteGeneration.i
Global Dim nvcImageSpriteImages.i[#NVC_MULTI_SPRITE_MAX + 1]
Global Dim nvcImageSpriteMemories.i[#NVC_MULTI_SPRITE_MAX + 1]
Global Dim nvcImageSpriteViews.i[#NVC_MULTI_SPRITE_MAX + 1]
Global Dim nvcImageSpriteSets.i[#NVC_MULTI_SPRITE_MAX + 1]
Global Dim nvcImageSpriteWidths.i[#NVC_MULTI_SPRITE_MAX + 1]
Global Dim nvcImageSpriteHeights.i[#NVC_MULTI_SPRITE_MAX + 1]
Global Dim nvcImageSpriteGenerations.i[#NVC_MULTI_SPRITE_MAX + 1]
Global nvcImageSpritePendingImage.i
Global nvcImageSpritePendingMemory.i
Global nvcImageSpritePendingView.i
Global nvcImageSpritePendingSet.i
Global nvcImageSpritePendingStage.i
Global nvcImageSpritePendingStageMemory.i

Global nvcAtlasW.i
Global nvcAtlasH.i
Global nvcAtlasBaseW.i
Global nvcAtlasBaseH.i
Global nvcAtlasBytes.i
Global nvcAtlasUploadMapped.i
Global nvcAtlasUploadCount.i
Global nvcAtlasPartialUploadCount.i
Global nvcAtlasFullUploadCount.i
Global nvcAtlasLastUploadBytes.i
Global nvcAtlasGeneration.i
Global nvcAtlasFaulted.i
Global nvcAtlasPendingImage.i, nvcAtlasPendingMemory.i, nvcAtlasPendingView.i, nvcAtlasPendingSet.i
; The legacy RGB/RGBA source and sixteen stable-ID RGBA sources share a bounded
; shelf below the TrueType cache and the existing sampled atlas allocation.
Global nvcLogoSource.i
Global nvcLogoW.i
Global nvcLogoH.i
Global nvcLogoChannels.i
Global nvcLogoX.i
Global nvcLogoY.i
Global nvcTTLimitY.i
Global Dim nvcSpriteSource.i[#NVC_MULTI_SPRITE_MAX + 1]
Global Dim nvcSpriteW.i[#NVC_MULTI_SPRITE_MAX + 1]
Global Dim nvcSpriteH.i[#NVC_MULTI_SPRITE_MAX + 1]
Global Dim nvcSpriteX.i[#NVC_MULTI_SPRITE_MAX + 1]
Global Dim nvcSpriteY.i[#NVC_MULTI_SPRITE_MAX + 1]
Global nvcSpriteAtanReady.i
Global Dim nvcSpriteAtanQ16.i[16]
; Preserve the first failing create boundary before rollback can replace the
; Vulkan fault with a secondary cleanup diagnostic.
Global nvcCreateStage.i
Global nvcCreateFaultCode.i
Global nvcCreateFaultText.i
Global nvcAtlasRasterCountAtFrame.i
Global nvcAtlasUploadAtFrame.i
Global nvcTTDirty.i
Global nvcTTForceFull.i
Global nvcTTDirtyRectValid.i
Global nvcTTDirtyLeft.i
Global nvcTTDirtyTop.i
Global nvcTTDirtyRight.i
Global nvcTTDirtyBottom.i
Global nvcTTCacheHits.i
Global nvcTTCacheMisses.i
Global nvcTTNextX.i
Global nvcTTNextY.i
Global nvcTTRowH.i
Global nvcTTCount.i
; A zero slot is empty; a nonzero slot holds cache entry + 1.
Global Dim nvcTTIndex.i[#NVC_TT_INDEX_SIZE]
Global nvcTTFontPixels.i = 16
Global nvcTTLayoutRc.i
Global nvcTTLayoutError.i
Global nvcTTErrorStage.i
Global nvcTTUnitsProbe.i
Global nvcTTCountProbe.i
Global nvcTTLinesProbe.i
Global nvcTTMeasuredProbe.i
Global nvcTTMetricsStateProbe.i
Global nvcSubmitStage.i
Global nvcSubmitRc.i
Global nvcFenceProgressAddress.i
Global Dim nvcTTFontHeight.i[4]
Global Dim nvcTTSlot.i[#NEON_VK_CHROME_TT_CACHE_MAX]
Global Dim nvcTTGen.i[#NEON_VK_CHROME_TT_CACHE_MAX]
Global Dim nvcTTHeight.i[#NEON_VK_CHROME_TT_CACHE_MAX]
Global Dim nvcTTGlyph.i[#NEON_VK_CHROME_TT_CACHE_MAX]
Global Dim nvcTTX.i[#NEON_VK_CHROME_TT_CACHE_MAX]
Global Dim nvcTTY.i[#NEON_VK_CHROME_TT_CACHE_MAX]
Global Dim nvcTTW.i[#NEON_VK_CHROME_TT_CACHE_MAX]
Global Dim nvcTTH.i[#NEON_VK_CHROME_TT_CACHE_MAX]
Global Dim nvcTTBearingX.i[#NEON_VK_CHROME_TT_CACHE_MAX]
Global Dim nvcTTBearingY.i[#NEON_VK_CHROME_TT_CACHE_MAX]
Global Dim nvcTTAdvance.i[#NEON_VK_CHROME_TT_CACHE_MAX]
Global Dim nvcTTCoverage.a[#NEON_VK_CHROME_TT_COVERAGE]
Global nvcGridMetricSlot.i = -1
Global nvcGridMetricGeneration.i = -1
Global nvcGridMetricPixels.i = 0
Global nvcGridMetricW.i = 0
Global nvcGridMetricH.i = 0
Global nvcGridMetricBaseline.i = 0
Global Dim nvcTTDecoded.i[#NEON_VK_CHROME_TT_RUN_GLYPHS]
Global Dim nvcTTLayoutGlyph.i[#NEON_VK_CHROME_TT_RUN_GLYPHS]
Global Dim nvcTTLayoutX.i[#NEON_VK_CHROME_TT_RUN_GLYPHS]
Global Dim nvcTTLayoutY.i[#NEON_VK_CHROME_TT_RUN_GLYPHS]
Global Dim nvcTTLayoutAdvance.i[#NEON_VK_CHROME_TT_RUN_GLYPHS]
Global Dim nvcTTMapX0Q8.i[#NEON_VK_CHROME_TT_RUN_GLYPHS]
Global Dim nvcTTMapY0Q8.i[#NEON_VK_CHROME_TT_RUN_GLYPHS]
Global Dim nvcTTMapX1Q8.i[#NEON_VK_CHROME_TT_RUN_GLYPHS]
Global Dim nvcTTMapY1Q8.i[#NEON_VK_CHROME_TT_RUN_GLYPHS]
Global nvcWhiteU0.i
Global nvcWhiteV0.i
Global nvcWhiteU1.i
Global nvcWhiteV1.i
Global nvcClipX.i
Global nvcClipY.i
Global nvcClipW.i
Global nvcClipH.i
; Optional physical viewport placement. Begin restores the full target.
Global nvcViewportX.i
Global nvcViewportY.i
Global nvcViewportW.i
Global nvcViewportH.i

Global Dim nvcFs.l[1024]
Global Dim nvcLifecycleClear.l[4]

XIncludeFile "Anvil/Graphics/truetype_renderer.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/neon_vk_wsi_bridge.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/neon_vk_display.pbi"

Declare NeonVkChromeDestroy()
Declare.i NeonVkChromeDestroyChecked()
Declare.i NeonVkChromeWsiAttach(device.i, swapchain.i, imageIndex.i)
Declare.i nvcLineStreamCreate()
Declare.i nvcParticlePaletteCreate()
Declare nvcParticlePaletteRelease()
Declare nvcOutlineResetFrame()
Declare nvcOutlineRelease()
Declare nvcOutlineSwap()
Declare.i nvcOutlineSecond()
Declare.i NeonVkChromeRebind(framebuffer.i, logicalW.i, logicalH.i, physicalW.i, physicalH.i, pitch.i, rotation.i)
Declare.i NeonVkChromeBox(x.i, y.i, w.i, h.i, colour.i)
Declare.i NeonVkChromeBoxBatchBegin()
Declare.i NeonVkChromeBoxBatchEnd()
Declare NeonVkChromeScissorSet(x.i, y.i, w.i, h.i)
Declare NeonVkChromeScissorClear()
Declare.i NeonVkChromeText(font.i, x.i, y.i, *s, colour.i)
Declare.i NeonVkChromeTextTex(font.i, x.i, y.i, *s, colour.i)
Declare.i NeonVkChromeMeasureWidth(font.i, *s)
Declare.i NeonVkChromeMeasureLineHeight(font.i)
Declare.i NeonVkChromeFanBegin()
Declare NeonVkChromeFanPoint(x.i, y.i)
Declare.i NeonVkChromeFanEnd(colour.i)
Declare.i NeonVkChromeFanOutline(colour.i)
Declare.i NeonVkChromeLinesBegin()
Declare NeonVkChromeLine(x0.i, y0.i, x1.i, y1.i)
Declare.i NeonVkChromeLinesEnd(colour.i)

Procedure.i nvcFail(code.i)
  nvcError = code
  ProcedureReturn code
EndProcedure

; Capacity checks never mutate a family. Physical storage and total command
; limits remain separate and may be smaller when explicitly configured.
Procedure.i nvcBudgetCan(textured.i, draws.i, vertices.i)
  If draws < 0 Or vertices < 0 : ProcedureReturn 0 : EndIf
  If textured = 0
    If draws > #NEON_MAX_DRAWS - nvcFlatDraws Or vertices > #NEON_MAX_VERTS - nvcFlatVertices : ProcedureReturn 0 : EndIf
  Else
    If draws > #NEON_MAX_TDRAWS - nvcTexDraws Or vertices > #NEON_MAX_TVERTS - nvcTexVertices : ProcedureReturn 0 : EndIf
  EndIf
  ProcedureReturn 1
EndProcedure

Procedure nvcBudgetVertices(textured.i, vertices.i)
  If textured = 0 : nvcFlatVertices = nvcFlatVertices + vertices
  Else : nvcTexVertices = nvcTexVertices + vertices : EndIf
EndProcedure

;
; HOW MUCH A FRAME FILLS. The graphics unit draws a frame to its end, however long that is, and nothing else until then: 850 shapes
; as large as the screen are five seconds. Whoever draws for a program that is not trusted sets a limit, in pixels of one plain
; color, and what is drawn is counted, as far as the clip lets it through and by what a pixel of it costs (1.1 ns for a plain one and
; 5.7 to 6.3 for one of a shape's own program, neon_vk_shapes.pbi). No limit, nothing counted. It is looked at between the draws, by the
; owner of the frame: one that is over is not submitted.
#NVC_FILL_QUAD  = 2                    ; a letter, a box, a picture: a texel a pixel
#NVC_FILL_SHAPE = 6
#NVC_FILL_BLUR  = 16                   ; a pixel of a blur is nine texels
Global nvcFillMost.i, nvcFillUsed.i
Procedure NeonVkChromeFillLimit(pixels.i)
  nvcFillMost = pixels : nvcFillUsed = 0
EndProcedure
Procedure.i NeonVkChromeFillOver()
  ProcedureReturn Bool(nvcFillMost > 0 And nvcFillUsed > nvcFillMost)
EndProcedure
Declare nvcLogicalClip(*rect.VkRect2D)
Procedure nvcFill(x0.i, y0.i, x1.i, y1.i, cost.i)
  Define clip.VkRect2D, r.i, b.i
  nvcLogicalClip(@clip)
  r = clip\offset\x + clip\extent\width : b = clip\offset\y + clip\extent\height
  If x0 < clip\offset\x : x0 = clip\offset\x : EndIf
  If y0 < clip\offset\y : y0 = clip\offset\y : EndIf
  If x1 > r : x1 = r : EndIf
  If y1 > b : y1 = b : EndIf
  If x1 > x0 And y1 > y0 : nvcFillUsed = nvcFillUsed + (x1 - x0) * (y1 - y0) * cost : EndIf
EndProcedure

Procedure nvcBudgetReset()
  nvcFillUsed = 0
  nvcFlatDraws = 0 : nvcFlatVertices = 0 : nvcTexDraws = 0 : nvcTexVertices = 0
  nvcBoxes = 0 : nvcGlyphs = 0 : nvcRuns = 0 : nvcTexGlyphs = 0 : nvcClipped = 0 : nvcClipOn = 0
EndProcedure

; Invert the physical scissor into logical coordinates once. All arithmetic
; here is bounded by the validated target extent, independent of caller x+w.
Procedure nvcLogicalClip(*rect.VkRect2D)
  If nvcRotation = 90
    *rect\offset\x = nvcClipY : *rect\offset\y = nvcLogicalH - nvcClipX - nvcClipW
    *rect\extent\width = nvcClipH : *rect\extent\height = nvcClipW
  ElseIf nvcRotation = 180
    *rect\offset\x = nvcLogicalW - nvcClipX - nvcClipW : *rect\offset\y = nvcLogicalH - nvcClipY - nvcClipH
    *rect\extent\width = nvcClipW : *rect\extent\height = nvcClipH
  ElseIf nvcRotation = 270
    *rect\offset\x = nvcLogicalW - nvcClipY - nvcClipH : *rect\offset\y = nvcClipX
    *rect\extent\width = nvcClipH : *rect\extent\height = nvcClipW
  Else
    *rect\offset\x = nvcClipX : *rect\offset\y = nvcClipY
    *rect\extent\width = nvcClipW : *rect\extent\height = nvcClipH
  EndIf
EndProcedure

Procedure.i nvcLogicalVisible(x.i, y.i, w.i, h.i)
  Define clip.VkRect2D
  If w <= 0 Or h <= 0 : ProcedureReturn 0 : EndIf
  nvcLogicalClip(@clip)
  If clip\extent\width = 0 Or clip\extent\height = 0 : ProcedureReturn 0 : EndIf
  If x >= clip\offset\x + clip\extent\width Or y >= clip\offset\y + clip\extent\height : ProcedureReturn 0 : EndIf
  ; clip offsets are nonnegative, so offset-positiveSize cannot underflow.
  If x <= clip\offset\x - w Or y <= clip\offset\y - h : ProcedureReturn 0 : EndIf
  ProcedureReturn 1
EndProcedure

Procedure.i nvcTextRowVisible(y.i, h.i)
  Define clip.VkRect2D
  If y >= nvcLogicalH Or y <= 0 - h : ProcedureReturn 0 : EndIf
  If nvcClipOn <> 0
    nvcLogicalClip(@clip)
    If clip\extent\height = 0 Or y >= clip\offset\y + clip\extent\height Or y <= clip\offset\y - h : ProcedureReturn 0 : EndIf
  EndIf
  ProcedureReturn 1
EndProcedure

; Native flat bitmap text stores six vertices per vertically merged bit run,
; rather than six per atlas cell. Count the font's authoritative row bits
; without emitting native geometry or changing its counters.
Procedure.i nvcBitmapGlyphCost(ch.i, font.i)
  Define row.i, bits.i, span.i, col.i, inRun.i, rectangles.i
  If ch < neon_ffirst Or ch > neon_flast : ProcedureReturn 0 : EndIf
  While row < neon_fh
    bits = NeonBitmapGlyphRow(ch, row, NeonBitmapFontBold(font))
    span = 1
    While row + span < neon_fh
      If NeonBitmapGlyphRow(ch, row + span, NeonBitmapFontBold(font)) <> bits : Break : EndIf
      span = span + 1
    Wend
    inRun = 0
    For col = 0 To neon_fw - 1
      If (bits & (128 >> col)) <> 0
        If inRun = 0 : rectangles = rectangles + 1 : inRun = 1 : EndIf
      Else : inRun = 0 : EndIf
    Next
    row = row + span
  Wend
  ProcedureReturn rectangles * 6
EndProcedure

Procedure NeonVkChromeStateError(code.i)
  nvcError = code
EndProcedure

Procedure.i NeonVkChromeState(selector.i)
  Select selector
    Case #NEON_STATE_DRAWS : ProcedureReturn nvcFlatDraws
    Case #NEON_STATE_BOXES : ProcedureReturn nvcBoxes
    Case #NEON_STATE_GLYPHS : ProcedureReturn nvcGlyphs
    Case #NEON_STATE_RUNS : ProcedureReturn nvcRuns
    Case #NEON_STATE_VERTS : ProcedureReturn nvcFlatVertices
    Case #NEON_STATE_TEX_DRAWS : ProcedureReturn nvcTexDraws
    Case #NEON_STATE_TEX_GLYPHS : ProcedureReturn nvcTexGlyphs
    Case #NEON_STATE_TEX_VERTS : ProcedureReturn nvcTexVertices
    Case #NEON_STATE_CLIPPED : ProcedureReturn nvcClipped
    Case #NEON_STATE_SCISSOR_ON : ProcedureReturn nvcClipOn
    Case #NEON_STATE_ERROR : ProcedureReturn nvcError
    Case #NEON_STATE_READY : ProcedureReturn nvcReady
  EndSelect
  ProcedureReturn #NEON_ERR_ARGS
EndProcedure

Procedure.i NeonVkChromeError()
  ProcedureReturn nvcError
EndProcedure

Procedure.i NeonVkChromeReady()
  ProcedureReturn nvcReady
EndProcedure

; Snapshot only a quiescent target. Refusal leaves the output untouched.
Procedure.i NeonVkChromeTargetSnapshot(*out.NeonVkTargetInfo,bytes.i)
  Define target.NeonVkTargetInfo,i.i
  If *out <= 0 Or (*out & 7) <> 0 Or bytes < SizeOf(NeonVkTargetInfo) Or *out + SizeOf(NeonVkTargetInfo) <= *out
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  If nvcReady = 0 Or nvcInFrame <> 0 Or nvcFramePending <> 0 Or nvcFrameAbortable <> 0 Or nvdPresentPending() <> 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  target\device = nvcDevice : target\renderPass = nvcRenderPass : target\framebuffer = nvcFramebuffer
  target\logicalW = nvcLogicalW : target\logicalH = nvcLogicalH
  target\physicalW = nvcPhysicalW : target\physicalH = nvcPhysicalH
  target\pitch = nvcPitch : target\rotation = nvcRotation : target\generation = nvcTargetGeneration
  target\wsi = nvdWsiEnabled()
  For i = 0 To SizeOf(NeonVkTargetInfo)-8 Step 8 : PokeI(*out+i,PeekI(@target+i)) : Next
  ProcedureReturn #VK_SUCCESS
EndProcedure

; Outstanding failed resource updates retain their candidate handles.
; Owners must reach checked teardown rather than resume normal updates.
Procedure.i NeonVkChromeUpdatesQuarantined()
  ProcedureReturn Bool(nvcExternalProducerQuarantined<>0 Or nvcAtlasFaulted<>0 Or nvcAtlasPendingImage<>0 Or nvcImageSpritePendingImage<>0)
EndProcedure

Procedure.i NeonVkChromeFrameAbortable()
  ProcedureReturn nvcFrameAbortable
EndProcedure

Procedure.i NeonVkChromeTargetCurrent(framebuffer.i,generation.i)
  ProcedureReturn Bool(nvcReady <> 0 And nvcFramebuffer = framebuffer And nvcTargetGeneration = generation)
EndProcedure

; Allocated remains observable while a renderer is poisoned and needs retirement.
Procedure.i NeonVkChromeImageSpriteAllocatedId(id.i)
  If id < 1 Or id > #NVC_MULTI_SPRITE_MAX : ProcedureReturn 0 : EndIf
  If id = 1 : ProcedureReturn Bool(nvcImageSpriteImage <> 0) : EndIf
  ProcedureReturn Bool(nvcImageSpriteImages[id] <> 0)
EndProcedure

Procedure.i NeonVkChromeExternalProducerAttach()
  If nvcReady = 0 Or nvcInFrame <> 0 Or nvcFramePending <> 0 Or nvcFrameAbortable <> 0 Or nvcExternalProducerAttached <> 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  nvcExternalProducerAttached = 1
  ProcedureReturn #NEON_VK_CHROME_OK
EndProcedure

; The producer calls this before a submit whose completion may be uncertain.
Procedure.i NeonVkChromeExternalProducerQuarantine()
  If nvcReady = 0 Or nvcInFrame <> 0 Or nvcFramePending <> 0 Or nvcFrameAbortable <> 0 Or nvcExternalProducerAttached = 0 Or nvcExternalProducerQuarantined <> 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  nvcExternalProducerQuarantined = 1
  ProcedureReturn #NEON_VK_CHROME_OK
EndProcedure

; Only the producer can establish completed compute and successful cache clean.
Procedure.i NeonVkChromeExternalProducerUnquarantine()
  If nvcReady = 0 Or nvcInFrame <> 0 Or nvcFramePending <> 0 Or nvcFrameAbortable <> 0 Or nvcExternalProducerAttached = 0 Or nvcExternalProducerQuarantined = 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  nvcExternalProducerQuarantined = 0
  ProcedureReturn #NEON_VK_CHROME_OK
EndProcedure

; Call only after the producer has proved idle and released its allocations.
Procedure.i NeonVkChromeExternalProducerDetach()
  Define rc.i
  ; A producer must also retire after a renderer failure. Device idle below,
  ; rather than render readiness, proves that releasing ownership is safe.
  If nvcDevice = 0 Or nvcInFrame <> 0 Or nvcFramePending <> 0 Or nvcFrameAbortable <> 0 Or nvcExternalProducerAttached = 0 Or nvcExternalProducerQuarantined <> 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  rc = vkDeviceWaitIdle(nvcDevice)
  If rc <> #VK_SUCCESS : ProcedureReturn nvcFail(rc) : EndIf
  nvcExternalProducerAttached = 0
  ProcedureReturn #NEON_VK_CHROME_OK
EndProcedure

; Lifetime references do not claim the compute-producer/particle palette.
; Each successful retain needs one release after its resources are retired.
Procedure.i NeonVkChromeResourceRetain()
  If nvcReady=0 Or nvcInFrame<>0 Or nvcFramePending<>0 Or nvcFrameAbortable<>0 Or nvcExternalProducerQuarantined<>0 Or nvdPresentPending()<>0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  If nvcResourceOwners=#NVC_MAX_GENERATION : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY) : EndIf
  nvcResourceOwners=nvcResourceOwners+1
  ProcedureReturn #VK_SUCCESS
EndProcedure
Procedure.i NeonVkChromeResourceRelease()
  Protected rc.i
  If nvcDevice=0 Or nvcResourceOwners<1 Or nvcInFrame<>0 Or nvcFramePending<>0 Or nvcFrameAbortable<>0 Or nvcExternalProducerQuarantined<>0 Or nvdPresentPending()<>0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  rc=vkDeviceWaitIdle(nvcDevice)
  If rc<>0 : ProcedureReturn nvcFail(rc) : EndIf
  nvcResourceOwners=nvcResourceOwners-1
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i NeonVkChromeLogoSource(*rgb, width.i, height.i)
  If nvcReady <> 0 Or nvcInFrame <> 0 : ProcedureReturn #NEON_VK_CHROME_ERR_STATE : EndIf
  If *rgb = 0 And width = 0 And height = 0
    nvcLogoSource = 0 : nvcLogoW = 0 : nvcLogoH = 0 : nvcLogoChannels = 0
    ProcedureReturn #NEON_VK_CHROME_OK
  EndIf
  If *rgb = 0 Or width < 1 Or width > (#NEON_VK_CHROME_TT_ATLAS_W - 32) Or height < 1 Or height > 256
    ProcedureReturn #NEON_VK_CHROME_ERR_ARGS
  EndIf
  nvcLogoSource = *rgb : nvcLogoW = width : nvcLogoH = height : nvcLogoChannels = 3
  ProcedureReturn #NEON_VK_CHROME_OK
EndProcedure

; Register one tightly packed RGBA8 image before Create. The atlas upload
; copies it, but this registration persists across Destroy/Create. Keep the
; source valid for each later Create, replace it, or clear it explicitly.
Procedure.i NeonVkChromeSpriteSource(*rgba, width.i, height.i)
  If nvcReady <> 0 Or nvcInFrame <> 0 : ProcedureReturn #NEON_VK_CHROME_ERR_STATE : EndIf
  If *rgba = 0 And width = 0 And height = 0
    nvcLogoSource = 0 : nvcLogoW = 0 : nvcLogoH = 0 : nvcLogoChannels = 0
    ProcedureReturn #NEON_VK_CHROME_OK
  EndIf
  If *rgba = 0 Or width < 1 Or width > (#NEON_VK_CHROME_TT_ATLAS_W - 32) Or height < 1 Or height > 256
    ProcedureReturn #NEON_VK_CHROME_ERR_ARGS
  EndIf
  nvcLogoSource = *rgba : nvcLogoW = width : nvcLogoH = height : nvcLogoChannels = 4
  ProcedureReturn #NEON_VK_CHROME_OK
EndProcedure

; Stable IDs are 1..16. Source memory must remain valid for
; every later Create until replaced or cleared. Registration may be changed
; only while Chrome is destroyed. The legacy source is independent.
Procedure.i NeonVkChromeSpriteRegister(id.i, *rgba, width.i, height.i)
  If nvcReady <> 0 Or nvcInFrame <> 0 : ProcedureReturn #NEON_VK_CHROME_ERR_STATE : EndIf
  If id < 1 Or id > #NVC_MULTI_SPRITE_MAX : ProcedureReturn #NEON_VK_CHROME_ERR_ARGS : EndIf
  If *rgba = 0 And width = 0 And height = 0
    nvcSpriteSource[id] = 0 : nvcSpriteW[id] = 0 : nvcSpriteH[id] = 0
    nvcSpriteX[id] = 0 : nvcSpriteY[id] = 0
    ProcedureReturn #NEON_VK_CHROME_OK
  EndIf
  If *rgba = 0 Or width < 1 Or width > (#NEON_VK_CHROME_TT_ATLAS_W - 32) Or height < 1 Or height > #NVC_SPRITE_SHELF_H
    ProcedureReturn #NEON_VK_CHROME_ERR_ARGS
  EndIf
  nvcSpriteSource[id] = *rgba : nvcSpriteW[id] = width : nvcSpriteH[id] = height
  ProcedureReturn #NEON_VK_CHROME_OK
EndProcedure

Procedure.i NeonVkChromeTargetRecordingAllowed()
  ProcedureReturn nvdWsiRecordingAllowed(nvcDevice,nvcTargetGeneration)
EndProcedure
Procedure.i NeonVkChromeWsiAttach(device.i, swapchain.i, imageIndex.i)
  If nvcSuspended<>0 : ProcedureReturn #NEON_VK_CHROME_ERR_STATE : EndIf
  If nvcReady = 0 Or nvcInFrame <> 0 Or nvcFramePending <> 0 Or nvcFrameAbortable <> 0 Or nvcExternalProducerQuarantined <> 0 Or nvdPresentPending() <> 0
    ProcedureReturn #NEON_VK_CHROME_ERR_STATE
  EndIf
  ProcedureReturn nvdWsiAttach(device, swapchain, imageIndex, nvcTargetGeneration)
EndProcedure

; Rebind is a failure-atomic target transaction. The caller owns the
; framebuffer extent and attachment lifetime; this adapter records the
; identity and validated logical/physical geometry but does not create or
; resize the framebuffer. The active target remains untouched until every
; check passes.
Procedure.i NeonVkChromeRebind(framebuffer.i, logicalW.i, logicalH.i, physicalW.i, physicalH.i, pitch.i, rotation.i)
  Define expectedW.i
  Define expectedH.i
  Define rc.i
  If nvcReady = 0 Or nvcInFrame <> 0 Or nvcFramePending <> 0 Or nvcFrameAbortable <> 0 Or nvcExternalProducerQuarantined <> 0 Or nvdPresentPending() <> 0 Or nvdWsiEnabled() <> 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  If framebuffer = 0 Or logicalW < 1 Or logicalH < 1 Or physicalW < 1 Or physicalH < 1
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  If physicalW > $1FFFFFFFFFFFFFFF Or pitch < physicalW * 4
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  If rotation <> 0 And rotation <> 90 And rotation <> 180 And rotation <> 270
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  If rotation = 90 Or rotation = 270
    expectedW = logicalH : expectedH = logicalW
  Else
    expectedW = logicalW : expectedH = logicalH
  EndIf
  If physicalW <> expectedW Or physicalH <> expectedH
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  If nvcNextTargetGeneration = #NVC_MAX_GENERATION
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  rc = AnvilVkFramebufferTargetCheck(nvcDevice, nvcRenderPass, framebuffer, physicalW, physicalH, pitch)
  If rc <> #VK_SUCCESS : ProcedureReturn nvcFail(rc) : EndIf
  nvcFramebuffer = framebuffer
  nvcLogicalW = logicalW : nvcLogicalH = logicalH
  nvcPhysicalW = physicalW : nvcPhysicalH = physicalH
  nvcPitch = pitch : nvcRotation = rotation
  nvcWidth = logicalW : nvcHeight = logicalH
  nvcNextTargetGeneration = nvcNextTargetGeneration + 1
  nvcTargetGeneration = nvcNextTargetGeneration
  nvcError = 0
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i NeonVkChromeDrawCount()
  ProcedureReturn nvcDrawCount
EndProcedure

; Occupied 24-byte buffer slots, including compact instance records and padding.
; Native public vertex counts remain in the separate logical family ledgers.
Procedure.i NeonVkChromeVertexCount()
  ProcedureReturn nvcVertices + nvcExternalVertices
EndProcedure

Procedure.i NeonVkChromePresentPending()
  ProcedureReturn nvdPresentPending()
EndProcedure

; Validate before a display transfer; consumption belongs after that transfer
; completes. This query keeps the record and its WSI image owned throughout.
Procedure.i NeonVkChromePresentValidate()
  If nvdPresentPending() = 0 : ProcedureReturn 0 : EndIf
  If nvdPresentMatches(nvcTargetGeneration, nvcFramebuffer) = 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  ProcedureReturn 1
EndProcedure

Procedure.i NeonVkChromePresentConsume()
  If nvdPresentPending() = 0
    ProcedureReturn 0
  EndIf
  If nvdPresentMatches(nvcTargetGeneration, nvcFramebuffer) = 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  If nvdPresentConsume(nvcTargetGeneration, nvcFramebuffer) = 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  ProcedureReturn 1
EndProcedure

Procedure.i nvcHostMemoryType(typeBits.i)
  Define mp.VkPhysicalDeviceMemoryProperties
  Define i.i
  vkGetPhysicalDeviceMemoryProperties(nvcPhysical, @mp)
  i = 0
  While i < mp\memoryTypeCount
    If (typeBits & (1 << i)) <> 0
      If (mp\memoryTypes[i]\propertyFlags & #VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT) <> 0
        If (mp\memoryTypes[i]\propertyFlags & #VK_MEMORY_PROPERTY_HOST_COHERENT_BIT) <> 0
          ProcedureReturn i
        EndIf
      EndIf
    EndIf
    i = i + 1
  Wend
  ProcedureReturn -1
EndProcedure

Procedure.i nvcBufferCreate(bytes.i, usage.i, *outBuffer, *outMemory)
  Define bci.VkBufferCreateInfo
  Define req.VkMemoryRequirements
  Define mai.VkMemoryAllocateInfo
  Define buffer.i
  Define memory.i
  Define mt.i
  Define rc.i

  If bytes <= 0 Or *outBuffer = 0 Or *outMemory = 0
    ProcedureReturn #NEON_VK_CHROME_ERR_ARGS
  EndIf
  bci\sType = #VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO
  bci\size = bytes
  bci\usage = usage
  bci\sharingMode = #VK_SHARING_MODE_EXCLUSIVE
  rc = vkCreateBuffer(nvcDevice, @bci, 0, @buffer)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  vkGetBufferMemoryRequirements(nvcDevice, buffer, @req)
  mt = nvcHostMemoryType(req\memoryTypeBits)
  If mt < 0
    vkDestroyBuffer(nvcDevice, buffer, 0)
    ProcedureReturn #NEON_VK_CHROME_ERR_VULKAN
  EndIf
  mai\sType = #VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO
  mai\allocationSize = req\size
  mai\memoryTypeIndex = mt
  rc = vkAllocateMemory(nvcDevice, @mai, 0, @memory)
  If rc = #VK_SUCCESS
    rc = vkBindBufferMemory(nvcDevice, buffer, memory, 0)
  EndIf
  If rc <> #VK_SUCCESS
    If memory <> 0 : vkFreeMemory(nvcDevice, memory, 0) : EndIf
    vkDestroyBuffer(nvcDevice, buffer, 0)
    ProcedureReturn rc
  EndIf
  PokeI(*outBuffer, buffer)
  PokeI(*outMemory, memory)
  ProcedureReturn #VK_SUCCESS
EndProcedure

; Optional board-owned integer that stays live for the renderer's lifetime.
; It counts completed steps monotonically while a bounded submission is pending.
Procedure NeonVkChromeFenceProgressBind(address.i)
  nvcFenceProgressAddress = address
EndProcedure

; One ordered submission seam serves the one-time atlas upload at Create and
; each completed frame. Therefore frame End still has exactly one submission,
; while resource initialization does not duplicate queue/fence ownership.
Procedure.i nvcSubmitAndWait()
  Define si.VkSubmitInfo
  Define cmdHandle.i
  Define fenceHandle.i
  Define rc.i
  Define abortable.i = nvcFrameAbortable
  If nvcOtherPending <> 0 : ProcedureReturn #NEON_VK_CHROME_ERR_STATE : EndIf      ; the frame before is finished first
  nvcSubmitStage = 2 : nvcSubmitRc = #VK_SUCCESS
  fenceHandle = nvcFence
  rc = vkResetFences(nvcDevice, 1, @fenceHandle)
  cmdHandle = nvcCommand
  si\sType = #VK_STRUCTURE_TYPE_SUBMIT_INFO
  si\commandBufferCount = 1 : si\pCommandBuffers = @cmdHandle
  If rc = #VK_SUCCESS
    nvcSubmitStage = 3
    ; From this point a failed queue call may have submitted GPU work.
    If nvcFrameAbortable <> 0 : nvcFrameAbortable = 0 : EndIf
    rc = vkQueueSubmit(nvcQueue, 1, @si, nvcFence)
    ; A classified admission refusal or public validation error has no
    ; outstanding flight. Preserve Abort only for that proved-safe case.
    If rc < 0 And rc <> #VK_ERROR_DEVICE_LOST And AnvilVkSubmissionOutstanding() = 0
      nvcFrameAbortable = abortable
    EndIf
  EndIf
  If rc = #VK_SUCCESS And nvcSubmitNoWait = 0
    nvcSubmitStage = 4
    rc = avkWaitForFences(nvcDevice, 1, @fenceHandle, 1, #NEON_VK_CHROME_WAIT_NS, nvcFenceProgressAddress)
  EndIf
  nvcSubmitRc = rc
  ProcedureReturn rc
EndProcedure

; The bitmap atlas publishes exact power-of-two normalized texel edges. Recover
; its integer source coordinate before dividing by the widened image extent.
Procedure.i nvcF32Pixel(bits.i, dimension.i)
  Define exponent.i
  Define mantissa.i
  Define dimShift.i
  Define shift.i
  If bits = 0 Or dimension < 1 : ProcedureReturn 0 : EndIf
  While (1 << dimShift) < dimension : dimShift + 1 : Wend
  If (1 << dimShift) <> dimension : ProcedureReturn -1 : EndIf
  exponent = (bits >> 23) & $FF
  mantissa = (bits & $7FFFFF) | $800000
  shift = exponent - 150 + dimShift
  If shift >= 0
    ProcedureReturn mantissa << shift
  EndIf
  ProcedureReturn mantissa >> (0 - shift)
EndProcedure

Procedure.i nvcAtlasMapBitmapUV(*uv.NeonAtlasGlyphUV, bold.i)
  Define x0.i, x1.i, y0.i, y1.i
  If *uv = 0 Or nvcAtlasBaseW < 1 Or nvcAtlasBaseH < 1
    ProcedureReturn 0
  EndIf
  x0 = nvcF32Pixel(*uv\left, nvcAtlasBaseW)
  x1 = nvcF32Pixel(*uv\right, nvcAtlasBaseW)
  y0 = nvcF32Pixel(*uv\top, nvcAtlasBaseH)
  y1 = nvcF32Pixel(*uv\bottom, nvcAtlasBaseH)
  If x0 < 0 Or x1 < x0 Or x1 > nvcAtlasBaseW Or y0 < 0 Or y1 < y0 Or y1 > nvcAtlasBaseH
    ProcedureReturn 0
  EndIf
  If bold <> 0 : x0 = x0 + 16 : x1 = x1 + 16 : EndIf
  *uv\left = GraphicsF32RatioBits(x0, nvcAtlasW)
  *uv\right = GraphicsF32RatioBits(x1, nvcAtlasW)
  *uv\top = GraphicsF32RatioBits(y0, nvcAtlasH)
  *uv\bottom = GraphicsF32RatioBits(y1, nvcAtlasH)
  ProcedureReturn 1
EndProcedure

; One conservative partial shape works with the bounded optimal-image copy
; contract: tile-aligned interior, one region, no more than 256 4x4 tiles.
; The source offset is checked against the public device alignment query.
; Any unsupported shape takes the established full-atlas transfer path.
Procedure.i nvcTTPartialPlan(*copy.VkBufferImageCopy)
  Define props.VkPhysicalDeviceProperties
  Define x0.i, y0.i, x1.i, y1.i, width.i, height.i, align.i, offset.i, caps.i, required.i
  If *copy = 0 Or nvcTTDirtyRectValid = 0 Or nvcTTForceFull <> 0 Or nvcPhysical = 0
    ProcedureReturn 0
  EndIf
  If nvcTTDirtyLeft < 32 Or nvcTTDirtyTop < 0 Or nvcTTDirtyRight > nvcAtlasW Or nvcTTDirtyBottom > nvcAtlasH
    ProcedureReturn 0
  EndIf
  required = #ANVIL_VK_CAP_BUFFER_TRANSFER | #ANVIL_VK_CAP_LINEAR_TRANSFER | #ANVIL_VK_CAP_BUFFER_TO_TILED_RECT_COPY
  caps = avkBackendCaps()
  If (caps & required) <> required : ProcedureReturn 0 : EndIf
  x0 = (nvcTTDirtyLeft / 16) * 16
  y0 = (nvcTTDirtyTop / 4) * 4
  x1 = ((nvcTTDirtyRight + 3) / 4) * 4
  y1 = ((nvcTTDirtyBottom + 3) / 4) * 4
  width = x1 - x0 : height = y1 - y0
  If x0 < 32 Or y0 < 0 Or x1 > nvcAtlasW Or y1 > nvcAtlasH Or width < 4 Or height < 4
    ProcedureReturn 0
  EndIf
  If (width / 4) * (height / 4) > #NVC_TT_PARTIAL_MAX_TILES
    ProcedureReturn 0
  EndIf
  vkGetPhysicalDeviceProperties(nvcPhysical, @props)
  align = props\limits\optimalBufferCopyOffsetAlignment
  If align < 1 Or (align & (align - 1)) <> 0 : ProcedureReturn 0 : EndIf
  offset = #NEON_VK_CHROME_ATLAS_PAD + ((y0 * nvcAtlasW + x0) * 4)
  If (offset % align) <> 0 : ProcedureReturn 0 : EndIf
  *copy\bufferOffset = offset
  *copy\bufferRowLength = nvcAtlasW
  *copy\imageOffset\x = x0 : *copy\imageOffset\y = y0
  *copy\imageExtent\width = width : *copy\imageExtent\height = height
  ProcedureReturn 1
EndProcedure

; Dynamic glyph misses are uploaded only before a frame begins. The mapped
; staging allocation remains the complete atlas; the copy rectangle may be
; smaller. Callers never mutate sampled texels during a render pass.
Procedure.i nvcAtlasUploadImage(targetImage.i, oldLayout.i, allowPartial.i, poisonOnFailure.i)
  Define bi.VkCommandBufferBeginInfo
  Define bar.VkImageMemoryBarrier
  Define copy.VkBufferImageCopy
  Define rc.i, partial.i, sourceStage.i
  If nvcInFrame <> 0 Or nvcFrameAbortable <> 0 Or nvcFramePending <> 0 Or nvcAtlasUploadMapped = 0 Or nvcUploadBuffer = 0 Or nvcAtlasFaulted <> 0
    ProcedureReturn #NEON_VK_CHROME_ERR_STATE
  EndIf
  rc = vkResetCommandBuffer(nvcCommand, 0)
  bi\sType = #VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO
  bi\flags = #VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT
  If rc = #VK_SUCCESS : rc = vkBeginCommandBuffer(nvcCommand, @bi) : EndIf
  bar\sType = #VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER
  bar\srcAccessMask = #VK_ACCESS_SHADER_READ_BIT
  bar\dstAccessMask = #VK_ACCESS_TRANSFER_WRITE_BIT
  bar\oldLayout = oldLayout
  sourceStage = #VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT
  If oldLayout = #VK_IMAGE_LAYOUT_UNDEFINED
    bar\srcAccessMask = 0 : sourceStage = #VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT
  EndIf
  bar\newLayout = #VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL
  bar\srcQueueFamilyIndex = #VK_QUEUE_FAMILY_IGNORED
  bar\dstQueueFamilyIndex = #VK_QUEUE_FAMILY_IGNORED
  bar\image = targetImage
  bar\subresourceRange\aspectMask = #VK_IMAGE_ASPECT_COLOR_BIT
  bar\subresourceRange\levelCount = 1 : bar\subresourceRange\layerCount = 1
  copy\bufferOffset = #NEON_VK_CHROME_ATLAS_PAD
  copy\imageSubresource\aspectMask = #VK_IMAGE_ASPECT_COLOR_BIT
  copy\imageSubresource\layerCount = 1
  copy\imageExtent\width = nvcAtlasW : copy\imageExtent\height = nvcAtlasH : copy\imageExtent\depth = 1
  If allowPartial <> 0 : partial = nvcTTPartialPlan(@copy) : EndIf
  If rc = #VK_SUCCESS
    vkCmdPipelineBarrier(nvcCommand, sourceStage, #VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, 0, 0, 0, 1, @bar)
    vkCmdCopyBufferToImage(nvcCommand, nvcUploadBuffer, targetImage, #VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, @copy)
    bar\srcAccessMask = #VK_ACCESS_TRANSFER_WRITE_BIT
    bar\dstAccessMask = #VK_ACCESS_SHADER_READ_BIT
    bar\oldLayout = #VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL
    bar\newLayout = #VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL
    vkCmdPipelineBarrier(nvcCommand, #VK_PIPELINE_STAGE_TRANSFER_BIT, #VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT, 0, 0, 0, 0, 0, 1, @bar)
    rc = vkEndCommandBuffer(nvcCommand)
  EndIf
  If rc = #VK_SUCCESS : rc = nvcSubmitAndWait() : EndIf
  If rc = #VK_SUCCESS
    nvcAtlasUploadCount + 1
    nvcAtlasLastUploadBytes = copy\imageExtent\width * copy\imageExtent\height * 4
    If partial <> 0
      nvcAtlasPartialUploadCount + 1
    Else
      nvcAtlasFullUploadCount + 1
    EndIf
  ElseIf poisonOnFailure <> 0
    nvcAtlasFaulted = 1
  EndIf
  ProcedureReturn rc
EndProcedure
Procedure.i nvcAtlasUploadWarm(allowPartial.i)
  ProcedureReturn nvcAtlasUploadImage(nvcAtlasImage, #VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL, allowPartial, 1)
EndProcedure
Declare.i nvcAtlasReplaceGeneration()


; Replace bitmap generations only while quiescent. TrueType glyphs retain
; their staging columns, and preparation failure leaves the active GPU
; generation unchanged. Ordinary glyph additions retain partial uploads.
Procedure.i nvcAtlasRefresh()
  Define source.i, width.i, height.i, bytes.i, generation.i
  Define x.i, y.i, target.i, rc.i
  Define white.NeonAtlasGlyphUV
  If nvcInFrame <> 0 Or nvcFrameAbortable <> 0 Or nvcFramePending <> 0 Or nvcAtlasFaulted <> 0 : ProcedureReturn #NEON_VK_CHROME_ERR_STATE : EndIf
  rc = Neon_AtlasRasterEnsure()
  If rc <> #NEON_OK Or Neon_AtlasRasterReady() = 0 : ProcedureReturn #NEON_VK_CHROME_ERR_ATLAS : EndIf
  generation = Neon_AtlasRasterGeneration()
  If generation = nvcAtlasGeneration : ProcedureReturn #NEON_VK_CHROME_OK : EndIf
  If nvcOtherPending <> 0 : ProcedureReturn #NEON_VK_CHROME_ERR_STATE : EndIf      ; the graphics unit reads the atlas
  width = Neon_AtlasRasterWidth() : height = Neon_AtlasRasterHeight()
  bytes = Neon_AtlasRasterBytes() : source = Neon_AtlasRasterBase()
  If source = 0 Or width < 1 Or width > 16 Or height < 1 Or height > nvcAtlasH Or bytes <> width * height * 4
    ProcedureReturn #NEON_VK_CHROME_ERR_ATLAS
  EndIf
  If Neon_AtlasRasterWhiteUV(@white) = 0 : ProcedureReturn #NEON_VK_CHROME_ERR_ATLAS : EndIf
  For y = 0 To nvcAtlasH - 1
    For x = 0 To 127
      target = y * nvcAtlasW * 4 + x
      PokeA(nvcAtlasUploadMapped + #NEON_VK_CHROME_ATLAS_PAD + target, 0)
    Next
  Next
  If nvcBitmapStageCopy(source, width, height) = 0 : ProcedureReturn #NEON_VK_CHROME_ERR_ATLAS : EndIf
  rc = nvcAtlasReplaceGeneration()
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  nvcAtlasBaseW = width : nvcAtlasBaseH = height
  nvcWhiteU0 = GraphicsF32RatioBits(nvcF32Pixel(white\left, width), nvcAtlasW)
  nvcWhiteU1 = GraphicsF32RatioBits(nvcF32Pixel(white\right, width), nvcAtlasW)
  nvcWhiteV0 = GraphicsF32RatioBits(nvcF32Pixel(white\top, height), nvcAtlasH)
  nvcWhiteV1 = GraphicsF32RatioBits(nvcF32Pixel(white\bottom, height), nvcAtlasH)
  nvcAtlasGeneration = generation
  ProcedureReturn #NEON_VK_CHROME_OK
EndProcedure

; The native bold bitmap ORs each row with a one-pixel right shift. Reserve
; columns 16..31 for that mask, keeping glyph cells independent at their edge.
Procedure.i nvcBitmapStageCopy(source.i, width.i, height.i)
  Define uv.NeonAtlasGlyphUV
  Define cellW.i, x.i, y.i, src.i, base.i, ink.i, boldInk.i
  If source = 0 Or width < 1 Or width > 16 Or height < 1 Or nvcAtlasUploadMapped = 0
    ProcedureReturn 0
  EndIf
  If Neon_AtlasRasterGlyphUV(Neon_AtlasRasterFirstGlyph(), @uv) = 0
    ProcedureReturn 0
  EndIf
  cellW = nvcF32Pixel(uv\right, width) - nvcF32Pixel(uv\left, width)
  If cellW < 1 Or cellW > 8 Or (width % cellW) <> 0 : ProcedureReturn 0 : EndIf
  For y = 0 To height - 1
    For x = 0 To width - 1
      src = source + ((y * width + x) * 4)
      base = nvcAtlasUploadMapped + #NEON_VK_CHROME_ATLAS_PAD + ((y * nvcAtlasW + x) * 4)
      ink = PeekL(src) : boldInk = ink
      If boldInk = 0 And (x % cellW) <> 0 : boldInk = PeekL(src - 4) : EndIf
      PokeL(base, ink)
      PokeL(base + (16 * 4), boldInk)
    Next
  Next
  ProcedureReturn 1
EndProcedure

; Fragment shader:
;   sampled atlas * per-draw RGBA push tint + a persistent zero UBO.
; The zero UBO keeps the exact proven sampled/push lowering used by the
; atlas acceptance path while leaving every visible colour draw-owned.
Procedure.i nvcBuildFragmentShader()
  vtpBuf = @nvcFs[0]
  vtpHeader(35)
  vtpIns(#VTP_OpCapability, 1) : vtpW(#VTP_CapShader)
  vtpIns(#VTP_OpMemoryModel, 2) : vtpW(#VTP_AddrLogical) : vtpW(#VTP_MemGLSL450)
  vtpIns(#VTP_OpEntryPoint, 6) : vtpW(#VTP_EmFragment) : vtpW(24) : vtpW(#VTP_NAME0) : vtpW(#VTP_NAME1) : vtpW(12) : vtpW(13)
  vtpIns(#VTP_OpExecutionMode, 2) : vtpW(24) : vtpW(#VTP_ModeOriginUpperLeft)
  vtpIns(#VTP_OpDecorate, 3) : vtpW(11) : vtpW(#VTP_DecDescriptorSet) : vtpW(0)
  vtpIns(#VTP_OpDecorate, 3) : vtpW(11) : vtpW(#VTP_DecBinding) : vtpW(1)
  vtpIns(#VTP_OpDecorate, 3) : vtpW(12) : vtpW(#VTP_DecLocation) : vtpW(0)
  vtpIns(#VTP_OpDecorate, 3) : vtpW(13) : vtpW(#VTP_DecLocation) : vtpW(0)
  vtpIns(#VTP_OpDecorate, 2) : vtpW(14) : vtpW(#VTP_DecBlock)
  vtpIns(#VTP_OpMemberDecorate, 4) : vtpW(14) : vtpW(0) : vtpW(#VTP_DecOffset) : vtpW(0)
  vtpIns(#VTP_OpDecorate, 3) : vtpW(16) : vtpW(#VTP_DecDescriptorSet) : vtpW(0)
  vtpIns(#VTP_OpDecorate, 3) : vtpW(16) : vtpW(#VTP_DecBinding) : vtpW(0)
  vtpIns(#VTP_OpDecorate, 2) : vtpW(20) : vtpW(#VTP_DecBlock)
  vtpIns(#VTP_OpMemberDecorate, 4) : vtpW(20) : vtpW(0) : vtpW(#VTP_DecOffset) : vtpW(0)
  vtpIns(#VTP_OpTypeVoid, 1) : vtpW(1)
  vtpIns(#VTP_OpTypeFunction, 2) : vtpW(2) : vtpW(1)
  vtpIns(#VTP_OpTypeFloat, 2) : vtpW(3) : vtpW(32)
  vtpIns(#VTP_OpTypeVector, 3) : vtpW(4) : vtpW(3) : vtpW(2)
  vtpIns(#VTP_OpTypeVector, 3) : vtpW(5) : vtpW(3) : vtpW(4)
  vtpIns(#VTP_OpTypeImage, 8) : vtpW(6) : vtpW(3) : vtpW(1) : vtpW(0) : vtpW(0) : vtpW(0) : vtpW(1) : vtpW(0)
  vtpIns(#VTP_OpTypeSampledImage, 2) : vtpW(7) : vtpW(6)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(8) : vtpW(#VTP_ScUniformConstant) : vtpW(7)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(9) : vtpW(#VTP_ScInput) : vtpW(4)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(10) : vtpW(#VTP_ScOutput) : vtpW(5)
  vtpIns(#VTP_OpTypeStruct, 2) : vtpW(14) : vtpW(5)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(15) : vtpW(#VTP_ScUniform) : vtpW(14)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(17) : vtpW(#VTP_ScUniform) : vtpW(5)
  vtpIns(#VTP_OpTypeInt, 3) : vtpW(18) : vtpW(32) : vtpW(1)
  vtpIns(#VTP_OpConstant, 3) : vtpW(18) : vtpW(19) : vtpW(0)
  vtpIns(#VTP_OpTypeStruct, 2) : vtpW(20) : vtpW(5)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(21) : vtpW(#VTP_ScPushConstant) : vtpW(20)
  vtpIns(#VTP_OpTypePointer, 3) : vtpW(23) : vtpW(#VTP_ScPushConstant) : vtpW(5)
  vtpIns(#VTP_OpVariable, 3) : vtpW(8) : vtpW(11) : vtpW(#VTP_ScUniformConstant)
  vtpIns(#VTP_OpVariable, 3) : vtpW(9) : vtpW(12) : vtpW(#VTP_ScInput)
  vtpIns(#VTP_OpVariable, 3) : vtpW(10) : vtpW(13) : vtpW(#VTP_ScOutput)
  vtpIns(#VTP_OpVariable, 3) : vtpW(15) : vtpW(16) : vtpW(#VTP_ScUniform)
  vtpIns(#VTP_OpVariable, 3) : vtpW(21) : vtpW(22) : vtpW(#VTP_ScPushConstant)
  vtpIns(#VTP_OpFunction, 4) : vtpW(1) : vtpW(24) : vtpW(0) : vtpW(2)
  vtpIns(#VTP_OpLabel, 1) : vtpW(25)
  vtpIns(#VTP_OpLoad, 3) : vtpW(7) : vtpW(26) : vtpW(11)
  vtpIns(#VTP_OpLoad, 3) : vtpW(4) : vtpW(27) : vtpW(12)
  vtpIns(#VTP_OpImageSampleImplicitLod, 4) : vtpW(5) : vtpW(28) : vtpW(26) : vtpW(27)
  vtpIns(#VTP_OpAccessChain, 4) : vtpW(17) : vtpW(29) : vtpW(16) : vtpW(19)
  vtpIns(#VTP_OpLoad, 3) : vtpW(5) : vtpW(30) : vtpW(29)
  vtpIns(#VTP_OpAccessChain, 4) : vtpW(23) : vtpW(31) : vtpW(22) : vtpW(19)
  vtpIns(#VTP_OpLoad, 3) : vtpW(5) : vtpW(32) : vtpW(31)
  vtpIns(133, 4) : vtpW(5) : vtpW(33) : vtpW(28) : vtpW(32)
  vtpIns(129, 4) : vtpW(5) : vtpW(34) : vtpW(33) : vtpW(30)
  vtpIns(#VTP_OpStore, 2) : vtpW(13) : vtpW(34)
  vtpIns(#VTP_OpReturn, 0)
  vtpIns(#VTP_OpFunctionEnd, 0)
  ProcedureReturn vtpN * 4
EndProcedure

Procedure.i nvcSpriteShelfPlan()
  Define slot.i, itemSource.i, itemW.i, itemH.i, itemChannels.i
  Define shelfX.i, shelfY.i, shelfRowH.i, shelfUsedH.i
  nvcTTLimitY = nvcAtlasH
  nvcLogoX = 0 : nvcLogoY = 0
  shelfX = 32 : shelfY = 0 : shelfRowH = 0 : shelfUsedH = 0
  ; Pack in ID order, leaving one texel between entries and rows. The layout
  ; is fully validated before any Vulkan image or staging allocation.
  For slot = 0 To #NVC_MULTI_SPRITE_MAX
    itemSource = 0 : itemW = 0 : itemH = 0 : itemChannels = 4
    If slot = 0
      itemSource = nvcLogoSource : itemW = nvcLogoW : itemH = nvcLogoH : itemChannels = nvcLogoChannels
    Else
      itemSource = nvcSpriteSource[slot] : itemW = nvcSpriteW[slot] : itemH = nvcSpriteH[slot]
    EndIf
    If itemSource <> 0
      If itemW < 1 Or itemW > nvcAtlasW - 32 Or itemH < 1 Or itemH > #NVC_SPRITE_SHELF_H Or (itemChannels <> 3 And itemChannels <> 4)
        ProcedureReturn #NEON_VK_CHROME_ERR_ARGS
      EndIf
      If shelfX + itemW > nvcAtlasW
        shelfX = 32 : shelfY = shelfY + shelfRowH + 1 : shelfRowH = 0
      EndIf
      If shelfY + itemH > #NVC_SPRITE_SHELF_H : ProcedureReturn #NEON_VK_CHROME_ERR_CAPACITY : EndIf
      If slot = 0
        nvcLogoX = shelfX : nvcLogoY = shelfY
      Else
        nvcSpriteX[slot] = shelfX : nvcSpriteY[slot] = shelfY
      EndIf
      If itemH > shelfRowH : shelfRowH = itemH : EndIf
      If shelfY + shelfRowH > shelfUsedH : shelfUsedH = shelfY + shelfRowH : EndIf
      shelfX = shelfX + itemW + 1
    EndIf
  Next
  If shelfUsedH > 0
    nvcTTLimitY = nvcAtlasH - shelfUsedH - 1
    If nvcTTLimitY < 2 : ProcedureReturn #NEON_VK_CHROME_ERR_CAPACITY : EndIf
    If nvcLogoSource <> 0 : nvcLogoY = nvcLogoY + nvcTTLimitY + 1 : EndIf
    For slot = 1 To #NVC_MULTI_SPRITE_MAX
      If nvcSpriteSource[slot] <> 0 : nvcSpriteY[slot] = nvcSpriteY[slot] + nvcTTLimitY + 1 : EndIf
    Next
  EndIf
  ProcedureReturn #NEON_VK_CHROME_OK
EndProcedure

Procedure.i nvcAtlasCreateAndUpload()
  Define ici.VkImageCreateInfo
  Define imageProps.VkImageFormatProperties
  Define req.VkMemoryRequirements
  Define mai.VkMemoryAllocateInfo
  Define ivci.VkImageViewCreateInfo
  Define sci.VkSamplerCreateInfo
  Define bci.VkBufferCreateInfo
  Define bar.VkImageMemoryBarrier
  Define copy.VkBufferImageCopy
  Define bi.VkCommandBufferBeginInfo
  Define stage.i
  Define stageMem.i
  Define mapped.i
  Define source.i
  Define sourceBytes.i
  Define bytes.i
  Define mt.i
  Define i.i
  Define x.i
  Define y.i
  Define target.i
  Define rc.i
  Define logoX.i
  Define logoR.i
  Define logoG.i
  Define logoB.i
  Define logoA.i
  Define slot.i
  Define itemSource.i
  Define itemW.i
  Define itemH.i
  Define itemChannels.i
  Define itemX.i
  Define itemY.i
  Define white.NeonAtlasGlyphUV

  rc = Neon_AtlasRasterEnsure()
  If rc <> #NEON_OK Or Neon_AtlasRasterReady() = 0
    ProcedureReturn #NEON_VK_CHROME_ERR_ATLAS
  EndIf
  source = Neon_AtlasRasterBase()
  nvcAtlasBaseW = Neon_AtlasRasterWidth()
  nvcAtlasBaseH = Neon_AtlasRasterHeight()
  sourceBytes = Neon_AtlasRasterBytes()
  If source = 0 Or nvcAtlasBaseW < 1 Or nvcAtlasBaseW > 16 Or nvcAtlasBaseH < 1 Or sourceBytes <> nvcAtlasBaseW * nvcAtlasBaseH * 4
    ProcedureReturn #NEON_VK_CHROME_ERR_ATLAS
  EndIf
  nvcAtlasW = #NEON_VK_CHROME_TT_ATLAS_W
  nvcAtlasH = #NEON_VK_CHROME_TT_ATLAS_H
  If nvcAtlasBaseH > nvcAtlasH : ProcedureReturn #NEON_VK_CHROME_ERR_CAPACITY : EndIf
  nvcAtlasBytes = nvcAtlasW * nvcAtlasH * 4
  bytes = nvcAtlasBytes
  If bytes < sourceBytes Or bytes > 8388608
    ProcedureReturn #NEON_VK_CHROME_ERR_CAPACITY
  EndIf
  nvcCreateStage = 410
  rc = vkGetPhysicalDeviceImageFormatProperties(nvcPhysical, #VK_FORMAT_B8G8R8A8_UNORM, #VK_IMAGE_TYPE_2D, #VK_IMAGE_TILING_OPTIMAL, #VK_IMAGE_USAGE_TRANSFER_DST_BIT | #VK_IMAGE_USAGE_SAMPLED_BIT, 0, @imageProps)
  If rc <> #VK_SUCCESS Or imageProps\maxExtent\width < nvcAtlasW Or imageProps\maxExtent\height < nvcAtlasH Or imageProps\maxResourceSize < bytes
    ProcedureReturn #NEON_VK_CHROME_ERR_CAPACITY
  EndIf

  ici\sType = #VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO
  ici\imageType = #VK_IMAGE_TYPE_2D
  ici\format = #VK_FORMAT_B8G8R8A8_UNORM
  ici\extent\width = nvcAtlasW : ici\extent\height = nvcAtlasH : ici\extent\depth = 1
  ici\mipLevels = 1 : ici\arrayLayers = 1 : ici\samples = #VK_SAMPLE_COUNT_1_BIT
  ici\tiling = #VK_IMAGE_TILING_OPTIMAL
  ici\usage = #VK_IMAGE_USAGE_TRANSFER_DST_BIT | #VK_IMAGE_USAGE_SAMPLED_BIT
  ici\sharingMode = #VK_SHARING_MODE_EXCLUSIVE
  ici\initialLayout = #VK_IMAGE_LAYOUT_UNDEFINED
  nvcCreateStage = 411
  rc = vkCreateImage(nvcDevice, @ici, 0, @nvcAtlasImage)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  vkGetImageMemoryRequirements(nvcDevice, nvcAtlasImage, @req)
  mai\sType = #VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO
  mai\allocationSize = req\size
  mai\memoryTypeIndex = 0
  nvcCreateStage = 412
  rc = vkAllocateMemory(nvcDevice, @mai, 0, @nvcAtlasMemory)
  If rc = #VK_SUCCESS
    nvcCreateStage = 413
    rc = vkBindImageMemory(nvcDevice, nvcAtlasImage, nvcAtlasMemory, 0)
  EndIf
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf

  nvcCreateStage = 414
  rc = nvcBufferCreate(#NEON_VK_CHROME_ATLAS_PAD + bytes, #VK_BUFFER_USAGE_TRANSFER_SRC_BIT, @stage, @stageMem)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  nvcUploadBuffer = stage : nvcUploadMemory = stageMem
  nvcCreateStage = 415
  rc = vkMapMemory(nvcDevice, stageMem, 0, #VK_WHOLE_SIZE, 0, @mapped)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  i = 0
  While i < bytes
    PokeA(mapped + #NEON_VK_CHROME_ATLAS_PAD + i, 0)
    i + 1
  Wend
  nvcAtlasUploadMapped = mapped
  If nvcBitmapStageCopy(source, nvcAtlasBaseW, nvcAtlasBaseH) = 0 : ProcedureReturn #NEON_VK_CHROME_ERR_ATLAS : EndIf
  For slot = 0 To #NVC_MULTI_SPRITE_MAX
    itemSource = 0 : itemW = 0 : itemH = 0 : itemChannels = 4 : itemX = 0 : itemY = 0
    If slot = 0
      itemSource = nvcLogoSource : itemW = nvcLogoW : itemH = nvcLogoH
      itemChannels = nvcLogoChannels : itemX = nvcLogoX : itemY = nvcLogoY
    Else
      itemSource = nvcSpriteSource[slot] : itemW = nvcSpriteW[slot] : itemH = nvcSpriteH[slot]
      itemX = nvcSpriteX[slot] : itemY = nvcSpriteY[slot]
    EndIf
    If itemSource <> 0
      For y = 0 To itemH - 1
        For x = 0 To itemW - 1
          i = itemSource + (y * itemW + x) * itemChannels
          logoR = PeekA(i) : logoG = PeekA(i + 1) : logoB = PeekA(i + 2)
          logoA = 255
          If itemChannels = 4 : logoA = PeekA(i + 3) : EndIf
          logoX = nvcAtlasUploadMapped + #NEON_VK_CHROME_ATLAS_PAD + (((itemY + y) * nvcAtlasW + itemX + x) * 4)
          PokeL(logoX, (logoA << 24) | (logoR << 16) | (logoG << 8) | logoB)
        Next
      Next
    EndIf
  Next
  nvcTTNextX = 32 : nvcTTNextY = 1 : nvcTTRowH = 0 : nvcTTCount = 0 : nvcTTDirty = 0
  nvcTTCacheEpoch = nvcTTCacheEpoch + 1
  nvcTTForceFull = 0 : nvcTTDirtyRectValid = 0
  For i = 0 To #NVC_TT_INDEX_SIZE - 1 : nvcTTIndex[i] = 0 : Next
  If Neon_AtlasRasterWhiteUV(@white) = 0 : ProcedureReturn #NEON_VK_CHROME_ERR_ATLAS : EndIf
  nvcWhiteU0 = GraphicsF32RatioBits(nvcF32Pixel(white\left, nvcAtlasBaseW), nvcAtlasW)
  nvcWhiteU1 = GraphicsF32RatioBits(nvcF32Pixel(white\right, nvcAtlasBaseW), nvcAtlasW)
  nvcWhiteV0 = GraphicsF32RatioBits(nvcF32Pixel(white\top, nvcAtlasBaseH), nvcAtlasH)
  nvcWhiteV1 = GraphicsF32RatioBits(nvcF32Pixel(white\bottom, nvcAtlasBaseH), nvcAtlasH)

  ivci\sType = #VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO
  ivci\image = nvcAtlasImage : ivci\viewType = #VK_IMAGE_VIEW_TYPE_2D
  ivci\format = #VK_FORMAT_B8G8R8A8_UNORM
  ivci\subresourceRange\aspectMask = #VK_IMAGE_ASPECT_COLOR_BIT
  ivci\subresourceRange\levelCount = 1 : ivci\subresourceRange\layerCount = 1
  nvcCreateStage = 416
  rc = vkCreateImageView(nvcDevice, @ivci, 0, @nvcAtlasView)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  sci\sType = #VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO
  sci\magFilter = #VK_FILTER_NEAREST : sci\minFilter = #VK_FILTER_NEAREST
  sci\mipmapMode = #VK_SAMPLER_MIPMAP_MODE_NEAREST
  sci\addressModeU = #VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE
  sci\addressModeV = #VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE
  sci\addressModeW = #VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE
  nvcCreateStage = 417
  rc = vkCreateSampler(nvcDevice, @sci, 0, @nvcSampler)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf

  bar\sType = #VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER
  bar\dstAccessMask = #VK_ACCESS_TRANSFER_WRITE_BIT
  bar\oldLayout = #VK_IMAGE_LAYOUT_UNDEFINED
  bar\newLayout = #VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL
  bar\srcQueueFamilyIndex = #VK_QUEUE_FAMILY_IGNORED
  bar\dstQueueFamilyIndex = #VK_QUEUE_FAMILY_IGNORED
  bar\image = nvcAtlasImage
  bar\subresourceRange\aspectMask = #VK_IMAGE_ASPECT_COLOR_BIT
  bar\subresourceRange\levelCount = 1 : bar\subresourceRange\layerCount = 1
  copy\bufferOffset = #NEON_VK_CHROME_ATLAS_PAD
  copy\imageSubresource\aspectMask = #VK_IMAGE_ASPECT_COLOR_BIT
  copy\imageSubresource\layerCount = 1
  copy\imageExtent\width = nvcAtlasW : copy\imageExtent\height = nvcAtlasH : copy\imageExtent\depth = 1
  bi\sType = #VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO
  bi\flags = #VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT
  nvcCreateStage = 418
  rc = vkResetCommandBuffer(nvcCommand, 0)
  If rc = #VK_SUCCESS : rc = vkBeginCommandBuffer(nvcCommand, @bi) : EndIf
  If rc = #VK_SUCCESS
    vkCmdPipelineBarrier(nvcCommand, #VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT, #VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, 0, 0, 0, 1, @bar)
    vkCmdCopyBufferToImage(nvcCommand, stage, nvcAtlasImage, #VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, @copy)
    bar\srcAccessMask = #VK_ACCESS_TRANSFER_WRITE_BIT
    bar\dstAccessMask = #VK_ACCESS_SHADER_READ_BIT
    bar\oldLayout = #VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL
    bar\newLayout = #VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL
    vkCmdPipelineBarrier(nvcCommand, #VK_PIPELINE_STAGE_TRANSFER_BIT, #VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT, 0, 0, 0, 0, 0, 1, @bar)
    rc = vkEndCommandBuffer(nvcCommand)
  EndIf
  If rc = #VK_SUCCESS
    nvcCreateStage = 419
    rc = nvcSubmitAndWait()
  EndIf
  If rc = #VK_SUCCESS
    nvcAtlasUploadCount = 1
    nvcAtlasFullUploadCount = 1 : nvcAtlasPartialUploadCount = 0
    nvcAtlasLastUploadBytes = nvcAtlasBytes
    nvcAtlasGeneration = Neon_AtlasRasterGeneration()
    nvcAtlasFaulted = 0
  EndIf
  ProcedureReturn rc
EndProcedure

Procedure.i nvcCreateDrawPipelineBlend(fsBytes.i, topology.i, *pipeline, blendEnabled.i)
  Define smci.VkShaderModuleCreateInfo
  Define Dim stages.VkPipelineShaderStageCreateInfo[2]
  Define bind.VkVertexInputBindingDescription
  Define Dim attrs.VkVertexInputAttributeDescription[2]
  Define vi.VkPipelineVertexInputStateCreateInfo
  Define ia.VkPipelineInputAssemblyStateCreateInfo
  Define vp.VkViewport
  Define vpstate.VkPipelineViewportStateCreateInfo
  Define rs.VkPipelineRasterizationStateCreateInfo
  Define ms.VkPipelineMultisampleStateCreateInfo
  Define cba.VkPipelineColorBlendAttachmentState
  Define cb.VkPipelineColorBlendStateCreateInfo
  Define dyn.VkPipelineDynamicStateCreateInfo
  ; VkDynamicState is a Vulkan enum (32 bits); native-width .i entries make
  ; the API's 4-byte walk read the high half of VIEWPORT twice.
  Dim dynStates.l[2]
  Define gp.VkGraphicsPipelineCreateInfo
  Define vs.i
  Define fs.i
  Define layoutArray.i
  Define mapped.i
  Define rc.i
  Define vsBytes.i

  vsBytes = vtpBuildVsD()
  smci\sType = #VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO
  smci\pCode = @vtpVsD[0] : smci\codeSize = vsBytes
  rc = vkCreateShaderModule(nvcDevice, @smci, 0, @vs)
  If rc = #VK_SUCCESS
    smci\pCode = @nvcFs[0] : smci\codeSize = fsBytes
    rc = vkCreateShaderModule(nvcDevice, @smci, 0, @fs)
  EndIf
  If rc <> #VK_SUCCESS
    If vs <> 0 : vkDestroyShaderModule(nvcDevice, vs, 0) : EndIf
    If fs <> 0 : vkDestroyShaderModule(nvcDevice, fs, 0) : EndIf
    ProcedureReturn rc
  EndIf

  stages[0]\sType = #VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO : stages[0]\pName = "main"
  stages[0]\stage = #VK_SHADER_STAGE_VERTEX_BIT : stages[0]\module = vs
  stages[1]\sType = #VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO : stages[1]\pName = "main"
  stages[1]\stage = #VK_SHADER_STAGE_FRAGMENT_BIT : stages[1]\module = fs
  bind\binding = 0 : bind\stride = #NEON_VK_CHROME_VERTEX_BYTES : bind\inputRate = #VK_VERTEX_INPUT_RATE_VERTEX
  attrs[0]\location = 0 : attrs[0]\binding = 0 : attrs[0]\format = #VK_FORMAT_R32G32_SFLOAT
  attrs[1]\location = 1 : attrs[1]\binding = 0 : attrs[1]\format = #VK_FORMAT_R32G32_SFLOAT : attrs[1]\offset = 8
  vi\sType = #VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO
  vi\vertexBindingDescriptionCount = 1 : vi\pVertexBindingDescriptions = @bind
  vi\vertexAttributeDescriptionCount = 2 : vi\pVertexAttributeDescriptions = @attrs[0]
  ia\sType = #VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO
  ia\topology = topology
  PokeL(@vp\width, GraphicsF32IntBits(nvcWidth))
  PokeL(@vp\height, GraphicsF32IntBits(nvcHeight))
  PokeL(@vp\maxDepth, #NEON_VK_CHROME_F_ONE)
  vpstate\sType = #VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO
  vpstate\viewportCount = 1 : vpstate\pViewports = @vp
  vpstate\scissorCount = 1 : vpstate\pScissors = 0
  dynStates[0] = #VK_DYNAMIC_STATE_VIEWPORT
  dynStates[1] = #VK_DYNAMIC_STATE_SCISSOR
  dyn\sType = #VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO
  dyn\dynamicStateCount = 2 : dyn\pDynamicStates = @dynStates[0]
  rs\sType = #VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO
  rs\polygonMode = #VK_POLYGON_MODE_FILL : rs\cullMode = #VK_CULL_MODE_NONE
  rs\frontFace = #VK_FRONT_FACE_COUNTER_CLOCKWISE
  PokeL(@rs\lineWidth, #NEON_VK_CHROME_F_ONE)
  ms\sType = #VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO
  ms\rasterizationSamples = #VK_SAMPLE_COUNT_1_BIT
  cba\blendEnable = blendEnabled
  cba\srcColorBlendFactor = #VK_BLEND_FACTOR_SRC_ALPHA
  cba\dstColorBlendFactor = #VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA
  cba\colorBlendOp = #VK_BLEND_OP_ADD
  cba\srcAlphaBlendFactor = #VK_BLEND_FACTOR_ONE
  cba\dstAlphaBlendFactor = #VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA
  cba\alphaBlendOp = #VK_BLEND_OP_ADD
  cba\colorWriteMask = #VK_COLOR_COMPONENT_R_BIT | #VK_COLOR_COMPONENT_G_BIT | #VK_COLOR_COMPONENT_B_BIT | #VK_COLOR_COMPONENT_A_BIT
  cb\sType = #VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO
  cb\attachmentCount = 1 : cb\pAttachments = @cba
  gp\sType = #VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO
  gp\stageCount = 2 : gp\pStages = @stages[0]
  gp\pVertexInputState = @vi : gp\pInputAssemblyState = @ia
  gp\pViewportState = @vpstate : gp\pRasterizationState = @rs
  gp\pMultisampleState = @ms : gp\pColorBlendState = @cb : gp\pDynamicState = @dyn
  gp\layout = nvcPipelineLayout : gp\renderPass = nvcRenderPass : gp\subpass = 0 : gp\basePipelineIndex = -1
  rc = vkCreateGraphicsPipelines(nvcDevice, 0, 1, @gp, 0, *pipeline)
  vkDestroyShaderModule(nvcDevice, vs, 0)
  vkDestroyShaderModule(nvcDevice, fs, 0)
  ProcedureReturn rc
EndProcedure

Procedure.i nvcCreateDrawPipeline(fsBytes.i, topology.i, *pipeline)
  ProcedureReturn nvcCreateDrawPipelineBlend(fsBytes,topology,*pipeline,#VK_TRUE)
EndProcedure

Procedure.i nvcDescriptorsAndPipeline()
  Define Dim bindings.VkDescriptorSetLayoutBinding[2]
  Define dslci.VkDescriptorSetLayoutCreateInfo
  Define Dim sizes.VkDescriptorPoolSize[2]
  Define dpci.VkDescriptorPoolCreateInfo
  Define dsai.VkDescriptorSetAllocateInfo
  Define dbi.VkDescriptorBufferInfo
  Define dii.VkDescriptorImageInfo
  Define Dim writes.VkWriteDescriptorSet[2]
  Define plci.VkPipelineLayoutCreateInfo
  Define pcr.VkPushConstantRange
  Define smci.VkShaderModuleCreateInfo
  Define Dim stages.VkPipelineShaderStageCreateInfo[2]
  Define bind.VkVertexInputBindingDescription
  Define Dim attrs.VkVertexInputAttributeDescription[2]
  Define vi.VkPipelineVertexInputStateCreateInfo
  Define ia.VkPipelineInputAssemblyStateCreateInfo
  Define vp.VkViewport
  Define vpstate.VkPipelineViewportStateCreateInfo
  Define rs.VkPipelineRasterizationStateCreateInfo
  Define ms.VkPipelineMultisampleStateCreateInfo
  Define cba.VkPipelineColorBlendAttachmentState
  Define cb.VkPipelineColorBlendStateCreateInfo
  Define dyn.VkPipelineDynamicStateCreateInfo
  ; VkDynamicState is a Vulkan enum (32 bits); native-width .i entries make
  ; the API's 4-byte walk read the high half of VIEWPORT twice.
  Dim dynStates.l[2]
  Define gp.VkGraphicsPipelineCreateInfo
  Define vs.i
  Define fs.i
  Define layoutArray.i
  Define mapped.i
  Define rc.i
  Define vsBytes.i
  Define fsBytes.i

  rc = nvcBufferCreate(16, #VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT, @nvcUniformBuffer, @nvcUniformMemory)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  rc = vkMapMemory(nvcDevice, nvcUniformMemory, 0, 16, 0, @mapped)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  PokeL(mapped + 0, 0) : PokeL(mapped + 4, 0) : PokeL(mapped + 8, 0) : PokeL(mapped + 12, 0)
  vkUnmapMemory(nvcDevice, nvcUniformMemory)

  bindings[0]\binding = 0 : bindings[0]\descriptorType = #VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER
  bindings[0]\descriptorCount = 1 : bindings[0]\stageFlags = #VK_SHADER_STAGE_FRAGMENT_BIT
  bindings[1]\binding = 1 : bindings[1]\descriptorType = #VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER
  bindings[1]\descriptorCount = 1 : bindings[1]\stageFlags = #VK_SHADER_STAGE_FRAGMENT_BIT
  dslci\sType = #VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO
  dslci\bindingCount = 2 : dslci\pBindings = @bindings[0]
  rc = vkCreateDescriptorSetLayout(nvcDevice, @dslci, 0, @nvcSetLayout)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  ; Atlas, sixteen resident images and one unpublished replacement may
  ; coexist. Individual sets retire after the bounded wait.
  sizes[0]\type = #VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER : sizes[0]\descriptorCount = #NVC_MULTI_SPRITE_MAX + 3
  sizes[1]\type = #VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER : sizes[1]\descriptorCount = #NVC_MULTI_SPRITE_MAX + 3
  dpci\sType = #VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO
  dpci\flags = #VK_DESCRIPTOR_POOL_CREATE_FREE_DESCRIPTOR_SET_BIT
  dpci\maxSets = #NVC_MULTI_SPRITE_MAX + 3 : dpci\poolSizeCount = 2 : dpci\pPoolSizes = @sizes[0]
  rc = vkCreateDescriptorPool(nvcDevice, @dpci, 0, @nvcDescriptorPool)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  layoutArray = nvcSetLayout
  dsai\sType = #VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO
  dsai\descriptorPool = nvcDescriptorPool : dsai\descriptorSetCount = 1 : dsai\pSetLayouts = @layoutArray
  rc = vkAllocateDescriptorSets(nvcDevice, @dsai, @nvcDescriptorSet)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  dbi\buffer = nvcUniformBuffer : dbi\range = 16
  dii\sampler = nvcSampler : dii\imageView = nvcAtlasView : dii\imageLayout = #VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL
  writes[0]\sType = #VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET
  writes[0]\dstSet = nvcDescriptorSet : writes[0]\dstBinding = 0
  writes[0]\descriptorCount = 1 : writes[0]\descriptorType = #VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER
  writes[0]\pBufferInfo = @dbi
  writes[1]\sType = #VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET
  writes[1]\dstSet = nvcDescriptorSet : writes[1]\dstBinding = 1
  writes[1]\descriptorCount = 1 : writes[1]\descriptorType = #VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER
  writes[1]\pImageInfo = @dii
  AnvilVkFaultClear() : vkUpdateDescriptorSets(nvcDevice, 1, @writes[0], 0, 0)
  If AnvilVkFaultCode() <> #ANVIL_VK_OK : ProcedureReturn #NEON_VK_CHROME_ERR_VULKAN : EndIf
  AnvilVkFaultClear() : vkUpdateDescriptorSets(nvcDevice, 1, @writes[1], 0, 0)
  If AnvilVkFaultCode() <> #ANVIL_VK_OK : ProcedureReturn #NEON_VK_CHROME_ERR_VULKAN : EndIf

  pcr\stageFlags = #VK_SHADER_STAGE_FRAGMENT_BIT : pcr\size = 16
  plci\sType = #VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO
  plci\setLayoutCount = 1 : plci\pSetLayouts = @layoutArray
  plci\pushConstantRangeCount = 1 : plci\pPushConstantRanges = @pcr
  rc = vkCreatePipelineLayout(nvcDevice, @plci, 0, @nvcPipelineLayout)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf

  fsBytes = nvcBuildFragmentShader()
  rc = nvcCreateDrawPipeline(fsBytes, #VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST, @nvcPipeline)
  If rc = #VK_SUCCESS And (avkBackendCaps() & #ANVIL_VK_CAP_TRIANGLE_FAN) <> 0
    rc = nvcCreateDrawPipeline(fsBytes, #VK_PRIMITIVE_TOPOLOGY_TRIANGLE_FAN, @nvcFanPipeline)
  EndIf
  ProcedureReturn rc
EndProcedure

Procedure nvcImageSpriteRelease(setHandle.i, view.i, image.i, memory.i)
  Define handle.i
  If nvcDevice = 0
    ProcedureReturn
  EndIf
  If setHandle <> 0 And nvcDescriptorPool <> 0
    handle = setHandle
    vkFreeDescriptorSets(nvcDevice, nvcDescriptorPool, 1, @handle)
  EndIf
  If view <> 0 : vkDestroyImageView(nvcDevice, view, 0) : EndIf
  If image <> 0 : vkDestroyImage(nvcDevice, image, 0) : EndIf
  If memory <> 0 : vkFreeMemory(nvcDevice, memory, 0) : EndIf
EndProcedure

; A necessary byte and table preflight over the caller's actual heap window.
; Individual Vulkan allocations remain authoritative if fragmentation keeps
; two aligned runs from fitting even though their aggregate bytes fit.
Procedure.i nvcImageSpritePreflight(imageBytes.i, stagingBytes.i)
  Define props.VkPhysicalDeviceMemoryProperties
  Define used.i, freeRows.i, i.i, alignment.i
  If imageBytes < 1 Or stagingBytes < 1 Or avkHeapBind() <> #VK_SUCCESS
    ProcedureReturn #NEON_VK_CHROME_ERR_CAPACITY
  EndIf
  vkGetPhysicalDeviceMemoryProperties(nvcPhysical, @props)
  If props\memoryHeapCount < 1 Or props\memoryHeaps[0]\size <> avkHeapBytes
    ProcedureReturn #NEON_VK_CHROME_ERR_CAPACITY
  EndIf
  For i = 1 To #ANVIL_VK_MAX_MEMORY
    If avkMemLive[i] <> 0
      used = used + avkMemSize[i]
    Else
      freeRows = freeRows + 1
    EndIf
  Next
  alignment = avkBackendImageAlignment()
  If freeRows < 2 Or alignment < 1 Or used < 0 Or used > avkHeapBytes
    ProcedureReturn #NEON_VK_CHROME_ERR_CAPACITY
  EndIf
  If imageBytes > avkHeapBytes - used Or stagingBytes > avkHeapBytes - used - imageBytes
    ProcedureReturn #NEON_VK_CHROME_ERR_CAPACITY
  EndIf
  ; Leave one alignment gap for each new allocation. This may refuse a
  ; borderline fit but never approves a request larger than free bytes.
  If avkHeapBytes - used - imageBytes - stagingBytes < alignment * 2
    ProcedureReturn #NEON_VK_CHROME_ERR_CAPACITY
  EndIf
  ProcedureReturn #NEON_VK_CHROME_OK
EndProcedure

; Prepare an unpublished atlas generation. The old image and descriptor stay
; live until the candidate upload and descriptor writes have completed.
Procedure.i nvcAtlasReplaceGeneration()
  Define ici.VkImageCreateInfo, req.VkMemoryRequirements, mai.VkMemoryAllocateInfo
  Define ivci.VkImageViewCreateInfo, dsai.VkDescriptorSetAllocateInfo
  Define dbi.VkDescriptorBufferInfo, dii.VkDescriptorImageInfo, write.VkWriteDescriptorSet
  Define image.i, memory.i, view.i, setHandle.i, layoutHandle.i, rc.i, used.i, freeRows.i, i.i
  Define oldImage.i, oldMemory.i, oldView.i, oldSet.i
  If nvcInFrame <> 0 Or nvcFrameAbortable <> 0 Or nvcFramePending <> 0 Or nvdPresentPending() <> 0 Or nvcAtlasFaulted <> 0
    ProcedureReturn #NEON_VK_CHROME_ERR_STATE
  EndIf
  If avkHeapBind() <> #VK_SUCCESS : ProcedureReturn #NEON_VK_CHROME_ERR_CAPACITY : EndIf
  ici\sType = #VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO
  ici\imageType = #VK_IMAGE_TYPE_2D : ici\format = #VK_FORMAT_B8G8R8A8_UNORM
  ici\extent\width = nvcAtlasW : ici\extent\height = nvcAtlasH : ici\extent\depth = 1
  ici\mipLevels = 1 : ici\arrayLayers = 1 : ici\samples = #VK_SAMPLE_COUNT_1_BIT
  ici\tiling = #VK_IMAGE_TILING_OPTIMAL
  ici\usage = #VK_IMAGE_USAGE_TRANSFER_DST_BIT | #VK_IMAGE_USAGE_SAMPLED_BIT
  ici\sharingMode = #VK_SHARING_MODE_EXCLUSIVE : ici\initialLayout = #VK_IMAGE_LAYOUT_UNDEFINED
  rc = vkCreateImage(nvcDevice, @ici, 0, @image)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  vkGetImageMemoryRequirements(nvcDevice, image, @req)
  For i = 1 To #ANVIL_VK_MAX_MEMORY
    If avkMemLive[i] <> 0 : used = used + avkMemSize[i] : Else : freeRows = freeRows + 1 : EndIf
  Next
  If freeRows < 1 Or used < 0 Or used > avkHeapBytes Or req\size < 1 Or req\size > avkHeapBytes - used
    vkDestroyImage(nvcDevice, image, 0)
    ProcedureReturn #NEON_VK_CHROME_ERR_CAPACITY
  EndIf
  mai\sType = #VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO
  mai\allocationSize = req\size : mai\memoryTypeIndex = 0
  rc = vkAllocateMemory(nvcDevice, @mai, 0, @memory)
  If rc = #VK_SUCCESS : rc = vkBindImageMemory(nvcDevice, image, memory, 0) : EndIf
  If rc = #VK_SUCCESS
    ivci\sType = #VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO
    ivci\image = image : ivci\viewType = #VK_IMAGE_VIEW_TYPE_2D : ivci\format = #VK_FORMAT_B8G8R8A8_UNORM
    ivci\subresourceRange\aspectMask = #VK_IMAGE_ASPECT_COLOR_BIT
    ivci\subresourceRange\levelCount = 1 : ivci\subresourceRange\layerCount = 1
    rc = vkCreateImageView(nvcDevice, @ivci, 0, @view)
  EndIf
  If rc = #VK_SUCCESS
    layoutHandle = nvcSetLayout
    dsai\sType = #VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO
    dsai\descriptorPool = nvcDescriptorPool : dsai\descriptorSetCount = 1 : dsai\pSetLayouts = @layoutHandle
    rc = vkAllocateDescriptorSets(nvcDevice, @dsai, @setHandle)
  EndIf
  If rc = #VK_SUCCESS : rc = nvcAtlasUploadImage(image, #VK_IMAGE_LAYOUT_UNDEFINED, 0, 0) : EndIf
  If rc = #VK_SUCCESS
    dbi\buffer = nvcUniformBuffer : dbi\range = 16
    write\sType = #VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET
    write\dstSet = setHandle : write\dstBinding = 0
    write\descriptorCount = 1 : write\descriptorType = #VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER : write\pBufferInfo = @dbi
    AnvilVkFaultClear() : vkUpdateDescriptorSets(nvcDevice, 1, @write, 0, 0)
    If AnvilVkFaultCode() <> #ANVIL_VK_OK : rc = #NEON_VK_CHROME_ERR_VULKAN : EndIf
  EndIf
  If rc = #VK_SUCCESS
    dii\sampler = nvcSampler : dii\imageView = view : dii\imageLayout = #VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL
    write\dstBinding = 1 : write\descriptorType = #VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER
    write\pBufferInfo = 0 : write\pImageInfo = @dii
    AnvilVkFaultClear() : vkUpdateDescriptorSets(nvcDevice, 1, @write, 0, 0)
    If AnvilVkFaultCode() <> #ANVIL_VK_OK : rc = #NEON_VK_CHROME_ERR_VULKAN : EndIf
  EndIf
  If rc <> #VK_SUCCESS
    If vkDeviceWaitIdle(nvcDevice) <> #VK_SUCCESS
      ; Neither active nor candidate resources may be retired while work
      ; is uncertain. Destroy retries device idle before releasing either.
      nvcAtlasPendingImage = image : nvcAtlasPendingMemory = memory
      nvcAtlasPendingView = view : nvcAtlasPendingSet = setHandle
      nvcAtlasFaulted = 1 : nvcReady = 0
      ProcedureReturn rc
    EndIf
    nvcImageSpriteRelease(setHandle, view, image, memory)
    ProcedureReturn rc
  EndIf
  oldImage = nvcAtlasImage : oldMemory = nvcAtlasMemory
  oldView = nvcAtlasView : oldSet = nvcDescriptorSet
  nvcAtlasImage = image : nvcAtlasMemory = memory : nvcAtlasView = view : nvcDescriptorSet = setHandle
  nvcImageSpriteRelease(oldSet, oldView, oldImage, oldMemory)
  ProcedureReturn #NEON_VK_CHROME_OK
EndProcedure


; The target has no CopyMemory or 64-bit Poke intrinsic. Copy aligned BGRA
; words without channel conversion, or bytes for unaligned source buffers.
Procedure.i nvcCopyBgraStaging(*source, *target, byteCount.i)
  Define offset.i
  If *source = 0 Or *target = 0 Or byteCount < 4 Or byteCount > 2048 * 2048 * 4 Or (byteCount & 3) <> 0
    ProcedureReturn #NEON_VK_CHROME_ERR_ARGS
  EndIf
  If ((*source | *target) & 3) = 0
    While offset < byteCount
      PokeL(*target + offset, PeekL(*source + offset))
      offset = offset + 4
    Wend
  Else
    While offset < byteCount
      PokeA(*target + offset, PeekA(*source + offset))
      offset = offset + 1
    Wend
  EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure

; Replace the one independently owned sprite while no frame or present
; transaction is active. Old handles remain published until image upload,
; view creation and descriptor writes all succeed. Source bytes are copied
; during this call and need not remain live afterwards.
Procedure.i nvcImageSpriteReplace(id.i, *pixels, width.i, height.i, sourceBgra.i)
  Define ici.VkImageCreateInfo
  Define imageProps.VkImageFormatProperties
  Define imageReq.VkMemoryRequirements
  Define bufferReq.VkMemoryRequirements
  Define mai.VkMemoryAllocateInfo
  Define bci.VkBufferCreateInfo
  Define ivci.VkImageViewCreateInfo
  Define dsai.VkDescriptorSetAllocateInfo
  Define dbi.VkDescriptorBufferInfo
  Define dii.VkDescriptorImageInfo
  Define write.VkWriteDescriptorSet
  Define bar.VkImageMemoryBarrier
  Define copy.VkBufferImageCopy
  Define bi.VkCommandBufferBeginInfo
  Define image.i, imageMemory.i, view.i, setHandle.i
  Define stage.i, stageMemory.i, mapped.i, layoutHandle.i
  Define oldImage.i, oldMemory.i, oldView.i, oldSet.i
  Define pixelBytes.i, x.i, y.i, src.i, dst.i, rc.i, generation.i

  If id < 1 Or id > #NVC_MULTI_SPRITE_MAX : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS) : EndIf
  If nvcReady = 0 Or nvcInFrame <> 0 Or nvcFrameAbortable <> 0 Or nvcFramePending <> 0 Or nvdPresentPending() <> 0 Or nvcImageSpritePendingImage <> 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  If width < 1 Or height < 1 Or width > 2048 Or height > 2048 Or sourceBgra < 0 Or sourceBgra > 2 Or (sourceBgra <> 2 And *pixels = 0) Or (sourceBgra = 2 And *pixels <> 0)
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  If id = 1 : generation = nvcImageSpriteGeneration : Else : generation = nvcImageSpriteGenerations[id] : EndIf
  If generation = #NVC_MAX_GENERATION
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  pixelBytes = width * height * 4
  rc = vkGetPhysicalDeviceImageFormatProperties(nvcPhysical, #VK_FORMAT_B8G8R8A8_UNORM, #VK_IMAGE_TYPE_2D, #VK_IMAGE_TILING_OPTIMAL, #VK_IMAGE_USAGE_TRANSFER_DST_BIT | #VK_IMAGE_USAGE_SAMPLED_BIT, 0, @imageProps)
  If rc <> #VK_SUCCESS Or imageProps\maxExtent\width < width Or imageProps\maxExtent\height < height Or imageProps\maxResourceSize < pixelBytes
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY)
  EndIf
  ; The shared command buffer is reusable only after the preceding submit.
  rc = vkDeviceWaitIdle(nvcDevice)
  If rc <> #VK_SUCCESS : ProcedureReturn nvcFail(rc) : EndIf
  ici\sType = #VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO
  ici\imageType = #VK_IMAGE_TYPE_2D : ici\format = #VK_FORMAT_B8G8R8A8_UNORM
  ici\extent\width = width : ici\extent\height = height : ici\extent\depth = 1
  ici\mipLevels = 1 : ici\arrayLayers = 1 : ici\samples = #VK_SAMPLE_COUNT_1_BIT
  ici\tiling = #VK_IMAGE_TILING_OPTIMAL
  ici\usage = #VK_IMAGE_USAGE_TRANSFER_DST_BIT | #VK_IMAGE_USAGE_SAMPLED_BIT
  ici\sharingMode = #VK_SHARING_MODE_EXCLUSIVE
  ici\initialLayout = #VK_IMAGE_LAYOUT_UNDEFINED
  rc = vkCreateImage(nvcDevice, @ici, 0, @image)
  If rc <> #VK_SUCCESS : ProcedureReturn nvcFail(rc) : EndIf
  vkGetImageMemoryRequirements(nvcDevice, image, @imageReq)
  bci\sType = #VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO
  bci\size = #NEON_VK_CHROME_ATLAS_PAD + pixelBytes
  bci\usage = #VK_BUFFER_USAGE_TRANSFER_SRC_BIT
  bci\sharingMode = #VK_SHARING_MODE_EXCLUSIVE
  rc = vkCreateBuffer(nvcDevice, @bci, 0, @stage)
  If rc = #VK_SUCCESS : vkGetBufferMemoryRequirements(nvcDevice, stage, @bufferReq) : EndIf
  If rc = #VK_SUCCESS : rc = nvcImageSpritePreflight(imageReq\size, bufferReq\size) : EndIf
  If rc <> #VK_SUCCESS
    If stage <> 0 : vkDestroyBuffer(nvcDevice, stage, 0) : EndIf
    vkDestroyImage(nvcDevice, image, 0)
    ProcedureReturn nvcFail(rc)
  EndIf
  mai\sType = #VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO
  mai\allocationSize = imageReq\size : mai\memoryTypeIndex = nvcHostMemoryType(imageReq\memoryTypeBits)
  If mai\memoryTypeIndex < 0 : rc = #NEON_VK_CHROME_ERR_VULKAN : Else : rc = vkAllocateMemory(nvcDevice, @mai, 0, @imageMemory) : EndIf
  If rc = #VK_SUCCESS : rc = vkBindImageMemory(nvcDevice, image, imageMemory, 0) : EndIf
  If rc = #VK_SUCCESS
    mai\allocationSize = bufferReq\size : mai\memoryTypeIndex = nvcHostMemoryType(bufferReq\memoryTypeBits)
    If mai\memoryTypeIndex < 0 : rc = #NEON_VK_CHROME_ERR_VULKAN : Else : rc = vkAllocateMemory(nvcDevice, @mai, 0, @stageMemory) : EndIf
  EndIf
  If rc = #VK_SUCCESS : rc = vkBindBufferMemory(nvcDevice, stage, stageMemory, 0) : EndIf
  If rc = #VK_SUCCESS : rc = vkMapMemory(nvcDevice, stageMemory, 0, #VK_WHOLE_SIZE, 0, @mapped) : EndIf
  If rc = #VK_SUCCESS
    If sourceBgra = 2
      ; A blank GPU-owned image needs no caller-sized CPU scratch. Clear the
      ; existing mapped transfer staging, including the odd-texel tail.
      x = 0
      While x + 8 <= pixelBytes
        PokeI(mapped + #NEON_VK_CHROME_ATLAS_PAD + x, 0)
        x = x + 8
      Wend
      While x < pixelBytes
        PokeA(mapped + #NEON_VK_CHROME_ATLAS_PAD + x, 0)
        x = x + 1
      Wend
    ElseIf sourceBgra <> 0
      rc = nvcCopyBgraStaging(*pixels, mapped + #NEON_VK_CHROME_ATLAS_PAD, pixelBytes)
    Else
      For y = 0 To height - 1
        For x = 0 To width - 1
          src = *pixels + (y * width + x) * 4
          dst = mapped + #NEON_VK_CHROME_ATLAS_PAD + (y * width + x) * 4
          PokeL(dst, (PeekA(src + 3) << 24) | (PeekA(src) << 16) | (PeekA(src + 1) << 8) | PeekA(src + 2))
        Next
      Next
    EndIf
  EndIf
  If rc = #VK_SUCCESS
    bar\sType = #VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER
    bar\dstAccessMask = #VK_ACCESS_TRANSFER_WRITE_BIT
    bar\oldLayout = #VK_IMAGE_LAYOUT_UNDEFINED
    bar\newLayout = #VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL
    bar\srcQueueFamilyIndex = #VK_QUEUE_FAMILY_IGNORED
    bar\dstQueueFamilyIndex = #VK_QUEUE_FAMILY_IGNORED
    bar\image = image
    bar\subresourceRange\aspectMask = #VK_IMAGE_ASPECT_COLOR_BIT
    bar\subresourceRange\levelCount = 1 : bar\subresourceRange\layerCount = 1
    copy\bufferOffset = #NEON_VK_CHROME_ATLAS_PAD
    copy\imageSubresource\aspectMask = #VK_IMAGE_ASPECT_COLOR_BIT
    copy\imageSubresource\layerCount = 1
    copy\imageExtent\width = width : copy\imageExtent\height = height : copy\imageExtent\depth = 1
    bi\sType = #VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO
    bi\flags = #VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT
    rc = vkResetCommandBuffer(nvcCommand, 0)
    If rc = #VK_SUCCESS : rc = vkBeginCommandBuffer(nvcCommand, @bi) : EndIf
    If rc = #VK_SUCCESS
      vkCmdPipelineBarrier(nvcCommand, #VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT, #VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, 0, 0, 0, 1, @bar)
      vkCmdCopyBufferToImage(nvcCommand, stage, image, #VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, @copy)
      bar\srcAccessMask = #VK_ACCESS_TRANSFER_WRITE_BIT
      bar\dstAccessMask = #VK_ACCESS_SHADER_READ_BIT
      bar\oldLayout = #VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL
      bar\newLayout = #VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL
      vkCmdPipelineBarrier(nvcCommand, #VK_PIPELINE_STAGE_TRANSFER_BIT, #VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT, 0, 0, 0, 0, 0, 1, @bar)
      rc = vkEndCommandBuffer(nvcCommand)
    EndIf
    If rc = #VK_SUCCESS : rc = nvcSubmitAndWait() : EndIf
  EndIf
  If mapped <> 0 : vkUnmapMemory(nvcDevice, stageMemory) : mapped = 0 : EndIf
  If rc = #VK_SUCCESS
    ivci\sType = #VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO
    ivci\image = image : ivci\viewType = #VK_IMAGE_VIEW_TYPE_2D
    ivci\format = #VK_FORMAT_B8G8R8A8_UNORM
    ivci\subresourceRange\aspectMask = #VK_IMAGE_ASPECT_COLOR_BIT
    ivci\subresourceRange\levelCount = 1 : ivci\subresourceRange\layerCount = 1
    rc = vkCreateImageView(nvcDevice, @ivci, 0, @view)
  EndIf
  If rc = #VK_SUCCESS
    layoutHandle = nvcSetLayout
    dsai\sType = #VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO
    dsai\descriptorPool = nvcDescriptorPool
    dsai\descriptorSetCount = 1 : dsai\pSetLayouts = @layoutHandle
    rc = vkAllocateDescriptorSets(nvcDevice, @dsai, @setHandle)
  EndIf
  If rc = #VK_SUCCESS
    dbi\buffer = nvcUniformBuffer : dbi\range = 16
    write\sType = #VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET
    write\dstSet = setHandle : write\dstBinding = 0
    write\descriptorCount = 1 : write\descriptorType = #VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER
    write\pBufferInfo = @dbi
    AnvilVkFaultClear() : vkUpdateDescriptorSets(nvcDevice, 1, @write, 0, 0)
    If AnvilVkFaultCode() <> #ANVIL_VK_OK : rc = #NEON_VK_CHROME_ERR_VULKAN : EndIf
  EndIf
  If rc = #VK_SUCCESS
    dii\sampler = nvcSampler : dii\imageView = view
    dii\imageLayout = #VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL
    write\dstBinding = 1 : write\descriptorType = #VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER
    write\pBufferInfo = 0 : write\pImageInfo = @dii
    AnvilVkFaultClear() : vkUpdateDescriptorSets(nvcDevice, 1, @write, 0, 0)
    If AnvilVkFaultCode() <> #ANVIL_VK_OK : rc = #NEON_VK_CHROME_ERR_VULKAN : EndIf
  EndIf
  ; The transfer has completed before staging is retired. A failed transfer
  ; must reach idle before candidate handles are released.
  If rc <> #VK_SUCCESS
    If vkDeviceWaitIdle(nvcDevice) <> #VK_SUCCESS
      ; The transfer may still reference staging and image memory. Keep all
      ; candidate handles until a later successful device-idle retirement.
      nvcImageSpritePendingImage = image : nvcImageSpritePendingMemory = imageMemory
      nvcImageSpritePendingView = view : nvcImageSpritePendingSet = setHandle
      nvcImageSpritePendingStage = stage : nvcImageSpritePendingStageMemory = stageMemory
      ProcedureReturn nvcFail(rc)
    EndIf
  EndIf
  If stage <> 0 : vkDestroyBuffer(nvcDevice, stage, 0) : EndIf
  If stageMemory <> 0 : vkFreeMemory(nvcDevice, stageMemory, 0) : EndIf
  If rc <> #VK_SUCCESS
    nvcImageSpriteRelease(setHandle, view, image, imageMemory)
    ProcedureReturn nvcFail(rc)
  EndIf
  If id = 1
    oldImage = nvcImageSpriteImage : oldMemory = nvcImageSpriteMemory
    oldView = nvcImageSpriteView : oldSet = nvcImageSpriteSet
    nvcImageSpriteImage = image : nvcImageSpriteMemory = imageMemory
    nvcImageSpriteView = view : nvcImageSpriteSet = setHandle
    nvcImageSpriteW = width : nvcImageSpriteH = height
    nvcImageSpriteGeneration = generation + 1
  Else
    oldImage = nvcImageSpriteImages[id] : oldMemory = nvcImageSpriteMemories[id]
    oldView = nvcImageSpriteViews[id] : oldSet = nvcImageSpriteSets[id]
    nvcImageSpriteImages[id] = image : nvcImageSpriteMemories[id] = imageMemory
    nvcImageSpriteViews[id] = view : nvcImageSpriteSets[id] = setHandle
    nvcImageSpriteWidths[id] = width : nvcImageSpriteHeights[id] = height
    nvcImageSpriteGenerations[id] = generation + 1
  EndIf
  nvcImageSpriteRelease(oldSet, oldView, oldImage, oldMemory)
  nvcError = 0
  ProcedureReturn #NEON_VK_CHROME_OK
EndProcedure

; Create or replace with deterministic transparent black. The ordinary
; staging/transfer/descriptor transaction retains its failure-atomic rules.
Procedure.i NeonVkChromeImageSpriteBlankId(id.i,width.i,height.i)
  ProcedureReturn nvcImageSpriteReplace(id,0,width,height,2)
EndProcedure

Procedure.i NeonVkChromeImageSpriteReplace(*rgba, width.i, height.i)
  ProcedureReturn nvcImageSpriteReplace(1, *rgba, width, height, 0)
EndProcedure

Procedure.i NeonVkChromeImageSpriteReplaceBGRA(*bgra, width.i, height.i)
  ProcedureReturn nvcImageSpriteReplace(1, *bgra, width, height, 1)
EndProcedure

Procedure.i NeonVkChromeImageSpriteReplaceId(id.i, *rgba, width.i, height.i)
  ProcedureReturn nvcImageSpriteReplace(id, *rgba, width, height, 0)
EndProcedure

Procedure.i NeonVkChromeImageSpriteReplaceBGRAId(id.i, *bgra, width.i, height.i)
  ProcedureReturn nvcImageSpriteReplace(id, *bgra, width, height, 1)
EndProcedure


; Update an already allocated sampled sprite from a completed Vulkan image.
; The source must have the destination's exact extent and TRANSFER_SRC usage;
; Vulkan validates its device, binding, layout, extent and non-aliasing rules.
; Call outside a frame, after consuming any previous presentation intent.
; This performs no host readback, pixel upload, allocation or descriptor rewrite.
; Source ownership and layout remain with the caller. On success the destination
; generation advances, invalidating retained batches that captured its old data.
; Recording refusal preserves pixels/generation. A failed submission poisons
; this renderer because an in-place update cannot preserve its previous pixels;
; DestroyChecked must establish idle before retirement and recreation.
Procedure.i NeonVkChromeImageSpriteCopyId(id.i, sourceImage.i, sourceLayout.i)
  Define image.i, width.i, height.i, generation.i, rc.i, savedNoWait.i
  Define bi.VkCommandBufferBeginInfo, bar.VkImageMemoryBarrier, copy.VkImageCopy
  If id < 1 Or id > #NVC_MULTI_SPRITE_MAX Or sourceImage = 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  If sourceLayout <> #VK_IMAGE_LAYOUT_GENERAL And sourceLayout <> #VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  If nvcReady = 0 Or nvcInFrame <> 0 Or nvcFrameAbortable <> 0 Or nvcFramePending <> 0 Or nvdPresentPending() <> 0 Or nvcImageSpritePendingImage <> 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  If id = 1
    image = nvcImageSpriteImage : width = nvcImageSpriteW : height = nvcImageSpriteH
    generation = nvcImageSpriteGeneration
  Else
    image = nvcImageSpriteImages[id] : width = nvcImageSpriteWidths[id] : height = nvcImageSpriteHeights[id]
    generation = nvcImageSpriteGenerations[id]
  EndIf
  If image = 0 Or generation = #NVC_MAX_GENERATION
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  rc = vkDeviceWaitIdle(nvcDevice)
  If rc <> #VK_SUCCESS : ProcedureReturn nvcFail(rc) : EndIf
  bi\sType = #VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO
  bi\flags = #VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT
  rc = vkResetCommandBuffer(nvcCommand, 0)
  If rc = #VK_SUCCESS : rc = vkBeginCommandBuffer(nvcCommand, @bi) : EndIf
  If rc = #VK_SUCCESS
    bar\sType = #VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER
    bar\srcAccessMask = #VK_ACCESS_MEMORY_WRITE_BIT
    bar\dstAccessMask = #VK_ACCESS_TRANSFER_READ_BIT
    bar\oldLayout = sourceLayout : bar\newLayout = sourceLayout
    bar\srcQueueFamilyIndex = #VK_QUEUE_FAMILY_IGNORED
    bar\dstQueueFamilyIndex = #VK_QUEUE_FAMILY_IGNORED
    bar\image = sourceImage
    bar\subresourceRange\aspectMask = #VK_IMAGE_ASPECT_COLOR_BIT
    bar\subresourceRange\levelCount = 1 : bar\subresourceRange\layerCount = 1
    vkCmdPipelineBarrier(nvcCommand, #VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, #VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, 0, 0, 0, 1, @bar)
    bar\srcAccessMask = #VK_ACCESS_SHADER_READ_BIT
    bar\dstAccessMask = #VK_ACCESS_TRANSFER_WRITE_BIT
    bar\oldLayout = #VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL
    bar\newLayout = #VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL : bar\image = image
    vkCmdPipelineBarrier(nvcCommand, #VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT, #VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, 0, 0, 0, 1, @bar)
    copy\srcSubresource\aspectMask = #VK_IMAGE_ASPECT_COLOR_BIT
    copy\srcSubresource\layerCount = 1
    copy\dstSubresource\aspectMask = #VK_IMAGE_ASPECT_COLOR_BIT
    copy\dstSubresource\layerCount = 1
    copy\extent\width = width : copy\extent\height = height : copy\extent\depth = 1
    vkCmdCopyImage(nvcCommand, sourceImage, sourceLayout, image, #VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, @copy)
    bar\srcAccessMask = #VK_ACCESS_TRANSFER_WRITE_BIT
    bar\dstAccessMask = #VK_ACCESS_SHADER_READ_BIT
    bar\oldLayout = #VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL
    bar\newLayout = #VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL
    vkCmdPipelineBarrier(nvcCommand, #VK_PIPELINE_STAGE_TRANSFER_BIT, #VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT, 0, 0, 0, 0, 0, 1, @bar)
    rc = vkEndCommandBuffer(nvcCommand)
  EndIf
  If rc <> #VK_SUCCESS : ProcedureReturn nvcFail(rc) : EndIf
  ; Resource updates always complete synchronously, even when frame End uses
  ; the renderer's optional asynchronous submission setting.
  savedNoWait = nvcSubmitNoWait : nvcSubmitNoWait = 0
  rc = nvcSubmitAndWait()
  nvcSubmitNoWait = savedNoWait
  If rc <> #VK_SUCCESS
    nvcReady = 0
    ProcedureReturn nvcFail(rc)
  EndIf
  If id = 1
    nvcImageSpriteGeneration = generation + 1
  Else
    nvcImageSpriteGenerations[id] = generation + 1
  EndIf
  ProcedureReturn nvcFail(#VK_SUCCESS)
EndProcedure

; Idle-only descriptor update for one owned image. Nearest remains the
; default for replacement images and the shared text/sprite atlas. Canvas
; presentation explicitly selects linear min/mag filtering. Any successful
; selection advances the image generation so retained batches cannot silently
; change their sampling behavior. One lazy linear sampler is owned until Destroy.
Procedure.i NeonVkChromeImageSpriteLinearId(id.i,enabled.i)
  Define setHandle.i,view.i,generation.i,sampler.i,candidate.i,rc.i,faults.i
  Define ci.VkSamplerCreateInfo,info.VkDescriptorImageInfo,write.VkWriteDescriptorSet
  If id<1 Or id>#NVC_MULTI_SPRITE_MAX Or (enabled<>0 And enabled<>1) : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS) : EndIf
  If nvcReady=0 Or nvcInFrame<>0 Or nvcFrameAbortable<>0 Or nvcFramePending<>0 Or nvdPresentPending()<>0 Or nvcImageSpritePendingImage<>0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  If id=1
    setHandle=nvcImageSpriteSet : view=nvcImageSpriteView : generation=nvcImageSpriteGeneration
  Else
    setHandle=nvcImageSpriteSets[id] : view=nvcImageSpriteViews[id] : generation=nvcImageSpriteGenerations[id]
  EndIf
  If setHandle=0 Or generation=#NVC_MAX_GENERATION : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  rc=vkDeviceWaitIdle(nvcDevice)
  If rc<>0 : ProcedureReturn nvcFail(rc) : EndIf
  sampler=nvcSampler
  If enabled<>0
    sampler=nvcLinearSampler
    If sampler=0
      ci\sType=#VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO
      ci\magFilter=#VK_FILTER_LINEAR : ci\minFilter=#VK_FILTER_LINEAR
      ci\mipmapMode=#VK_SAMPLER_MIPMAP_MODE_NEAREST
      ci\addressModeU=#VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE
      ci\addressModeV=#VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE
      ci\addressModeW=#VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE
      rc=vkCreateSampler(nvcDevice,@ci,0,@candidate)
      If rc<>0 : ProcedureReturn nvcFail(rc) : EndIf
      sampler=candidate
    EndIf
  EndIf
  info\sampler=sampler : info\imageView=view : info\imageLayout=#VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL
  write\sType=#VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET
  write\dstSet=setHandle : write\dstBinding=1 : write\descriptorCount=1
  write\descriptorType=#VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER : write\pImageInfo=@info
  faults=AnvilVkFaultCount() : vkUpdateDescriptorSets(nvcDevice,1,@write,0,0)
  If AnvilVkFaultCount()<>faults
    If candidate<>0 : vkDestroySampler(nvcDevice,candidate,0) : EndIf
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_VULKAN)
  EndIf
  If candidate<>0 : nvcLinearSampler=candidate : EndIf
  If id=1 : nvcImageSpriteGeneration=generation+1 : Else : nvcImageSpriteGenerations[id]=generation+1 : EndIf
  ProcedureReturn nvcFail(0)
EndProcedure

Procedure.i NeonVkChromeImageSpriteCopy(sourceImage.i, sourceLayout.i)
  ProcedureReturn NeonVkChromeImageSpriteCopyId(1, sourceImage, sourceLayout)
EndProcedure

Procedure.i NeonVkChromeImageSpriteGeneration()
  ProcedureReturn nvcImageSpriteGeneration
EndProcedure

Procedure.i NeonVkChromeImageSpriteGenerationId(id.i)
  If id < 1 Or id > #NVC_MULTI_SPRITE_MAX : ProcedureReturn -1 : EndIf
  If id = 1 : ProcedureReturn nvcImageSpriteGeneration : EndIf
  ProcedureReturn nvcImageSpriteGenerations[id]
EndProcedure

Procedure.i nvcImageSpriteClear(id.i)
  Define rc.i, generation.i, setHandle.i
  If id < 1 Or id > #NVC_MULTI_SPRITE_MAX : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS) : EndIf
  If id = 1
    generation = nvcImageSpriteGeneration : setHandle = nvcImageSpriteSet
  Else
    generation = nvcImageSpriteGenerations[id] : setHandle = nvcImageSpriteSets[id]
  EndIf
  If nvcReady = 0 Or nvcInFrame <> 0 Or nvcFrameAbortable <> 0 Or nvcFramePending <> 0 Or nvdPresentPending() <> 0 Or nvcImageSpritePendingImage <> 0 Or generation = #NVC_MAX_GENERATION
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  If setHandle = 0 : ProcedureReturn #NEON_VK_CHROME_OK : EndIf
  rc = vkDeviceWaitIdle(nvcDevice)
  If rc <> #VK_SUCCESS : ProcedureReturn nvcFail(rc) : EndIf
  If id = 1
    nvcImageSpriteRelease(nvcImageSpriteSet, nvcImageSpriteView, nvcImageSpriteImage, nvcImageSpriteMemory)
    nvcImageSpriteSet = 0 : nvcImageSpriteView = 0
    nvcImageSpriteImage = 0 : nvcImageSpriteMemory = 0
    nvcImageSpriteW = 0 : nvcImageSpriteH = 0
    nvcImageSpriteGeneration = generation + 1
  Else
    nvcImageSpriteRelease(nvcImageSpriteSets[id], nvcImageSpriteViews[id], nvcImageSpriteImages[id], nvcImageSpriteMemories[id])
    nvcImageSpriteSets[id] = 0 : nvcImageSpriteViews[id] = 0
    nvcImageSpriteImages[id] = 0 : nvcImageSpriteMemories[id] = 0
    nvcImageSpriteWidths[id] = 0 : nvcImageSpriteHeights[id] = 0
    nvcImageSpriteGenerations[id] = generation + 1
  EndIf
  nvcError = 0
  ProcedureReturn #NEON_VK_CHROME_OK
EndProcedure

Procedure.i NeonVkChromeImageSpriteClear()
  ProcedureReturn nvcImageSpriteClear(1)
EndProcedure

Procedure.i NeonVkChromeImageSpriteClearId(id.i)
  ProcedureReturn nvcImageSpriteClear(id)
EndProcedure

Procedure.i NeonVkChromeCreateWithCapacities(physicalDevice.i, device.i, queue.i, commandPool.i, renderPass.i, framebuffer.i, width.i, height.i, maxDraws.i, maxVertexQuads.i)
  Define cbai.VkCommandBufferAllocateInfo
  Define fci.VkFenceCreateInfo
  Define rc.i
  Define targetPitch.i

  If nvcReady <> 0 Or nvcInFrame <> 0 Or nvcDevice <> 0 Or nvcCommand <> 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  If NeonDrawBackendActive() <> 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  If physicalDevice = 0 Or device = 0 Or queue = 0 Or commandPool = 0 Or renderPass = 0 Or framebuffer = 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  If width < 1 Or height < 1 Or maxDraws < 1 Or maxDraws > #NEON_VK_CHROME_MAX_QUADS
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  If maxVertexQuads < 1 Or maxVertexQuads > #NEON_VK_CHROME_MAX_VERTEX_QUADS
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  If nvcNextTargetGeneration = #NVC_MAX_GENERATION
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  targetPitch = AnvilVkFramebufferTargetPitch(device, renderPass, framebuffer, width, height)
  If targetPitch < 1
    If targetPitch = 0 : targetPitch = #NEON_VK_CHROME_ERR_STATE : EndIf
    ProcedureReturn nvcFail(targetPitch)
  EndIf
  nvcLogicalW = width : nvcLogicalH = height
  nvcPhysicalW = width : nvcPhysicalH = height : nvcPitch = targetPitch : nvcRotation = 0
  nvcWidth = width : nvcHeight = height
  nvcMaxQuads = maxDraws : nvcMaxVertexQuads = maxVertexQuads
  nvcBudgetReset()
  nvcGridBatchActive = 0 : nvcGridBatchFirst = 0 : nvcGridBatchSlot = -1 : nvcGridBatchGeneration = 0
  nvcBoxBatchActive = 0 : nvcBoxBatchCount = 0
  nvcRetainedBatchActive = 0 : nvcRetainedBatchCount = 0
  nvcError = 0
  nvcCreateStage = 0 : nvcCreateFaultCode = 0 : nvcCreateFaultText = 0
  nvcAtlasW = #NEON_VK_CHROME_TT_ATLAS_W : nvcAtlasH = #NEON_VK_CHROME_TT_ATLAS_H
  rc = nvcSpriteShelfPlan()
  If rc <> #NEON_VK_CHROME_OK : ProcedureReturn nvcFail(rc) : EndIf
  ; Only publish the device after the allocation-free shelf preflight passes.
  ; A refused layout may then be corrected and retried without a false live
  ; device state, while the guard above still protects a failed teardown.
  nvcPhysical = physicalDevice : nvcDevice = device : nvcQueue = queue : nvcCommandPool = commandPool
  nvcRenderPass = renderPass : nvcFramebuffer = framebuffer
  nvdPresentClear()

  cbai\sType = #VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO
  cbai\commandPool = commandPool : cbai\level = #VK_COMMAND_BUFFER_LEVEL_PRIMARY : cbai\commandBufferCount = 1
  nvcCreateStage = 1
  rc = vkAllocateCommandBuffers(device, @cbai, @nvcCommand)
  If rc = #VK_SUCCESS
    nvcCreateStage = 2
    fci\sType = #VK_STRUCTURE_TYPE_FENCE_CREATE_INFO
    rc = vkCreateFence(device, @fci, 0, @nvcFence)
  EndIf
  If rc = #VK_SUCCESS
    nvcCreateStage = 3
    rc = nvcBufferCreate(maxVertexQuads * 6 * #NEON_VK_CHROME_VERTEX_BYTES, #VK_BUFFER_USAGE_VERTEX_BUFFER_BIT, @nvcVertexBuffer, @nvcVertexMemory)
  EndIf
  If rc = #VK_SUCCESS
    nvcCreateStage = 4
    rc = nvcAtlasCreateAndUpload()
  EndIf
  If rc = #VK_SUCCESS
    nvcCreateStage = 5
    rc = nvcDescriptorsAndPipeline()
  EndIf
  If rc = #VK_SUCCESS
    nvcCreateStage = 6
    rc = nvcLineStreamCreate()
  EndIf
  If rc <> #VK_SUCCESS
    nvcError = rc
    nvcCreateFaultCode = AnvilVkFaultCode()
    nvcCreateFaultText = AnvilVkFaultText()
    NeonVkChromeDestroy()
    nvcError = rc
    ProcedureReturn rc
  EndIf
  ; The family goes in as parameters, never through a structure: see
  ; NeonDrawBackendInstall and forum 915.
  rc = NeonDrawBackendInstall(@NeonVkChromeBox, @NeonVkChromeText, @NeonVkChromeTextTex, @NeonVkChromeScissorSet, @NeonVkChromeScissorClear, @NeonVkChromeFanBegin, @NeonVkChromeFanPoint, @NeonVkChromeFanEnd, @NeonVkChromeFanOutline, @NeonVkChromeLinesBegin, @NeonVkChromeLine, @NeonVkChromeLinesEnd)
  If rc <> #NEON_OK
    nvcError = #NEON_VK_CHROME_ERR_STATE
    NeonVkChromeDestroy()
    nvcError = #NEON_VK_CHROME_ERR_STATE
    ProcedureReturn #NEON_VK_CHROME_ERR_STATE
  EndIf
  nvcHooksInstalled = 1
  rc = NeonMeasureBackendInstall(@NeonVkChromeMeasureWidth, @NeonVkChromeMeasureLineHeight)
  If rc <> #NEON_OK
    nvcError = #NEON_VK_CHROME_ERR_STATE
    NeonVkChromeDestroy()
    nvcError = #NEON_VK_CHROME_ERR_STATE
    ProcedureReturn #NEON_VK_CHROME_ERR_STATE
  EndIf
  rc = NeonStateBackendInstall(@NeonVkChromeState, @NeonVkChromeStateError)
  If rc <> #NEON_OK
    nvcError = #NEON_VK_CHROME_ERR_STATE
    NeonVkChromeDestroy() : nvcError = #NEON_VK_CHROME_ERR_STATE
    ProcedureReturn #NEON_VK_CHROME_ERR_STATE
  EndIf
  nvcNextTargetGeneration = nvcNextTargetGeneration + 1
  nvcTargetGeneration = nvcNextTargetGeneration
  nvcReady = 1
  ProcedureReturn #VK_SUCCESS
EndProcedure

; Compatibility entry keeps the original one-capacity contract for existing
; demos and the proof fixture. Resident grid mode opts into a larger vertex
; buffer without raising the independent Vulkan draw-record ceiling.
Procedure.i NeonVkChromeCreate(physicalDevice.i, device.i, queue.i, commandPool.i, renderPass.i, framebuffer.i, width.i, height.i, maxQuads.i)
  ProcedureReturn NeonVkChromeCreateWithCapacities(physicalDevice, device, queue, commandPool, renderPass, framebuffer, width, height, maxQuads, maxQuads)
EndProcedure

; The recording of a frame: the checks, the vertex memory, an empty command buffer. No pass yet.
Procedure.i nvcOpen(renderPass.i)
  Define bi.VkCommandBufferBeginInfo
  Define rc.i

  If nvcReady = 0 Or nvcInFrame <> 0 Or nvcFramePending <> 0 Or nvcFrameAbortable <> 0 Or nvcExternalProducerQuarantined <> 0 Or nvcGridBatchActive <> 0 Or nvdPresentPending() <> 0 Or nvcImageSpritePendingImage <> 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  If nvdWsiRecordingAllowed(nvcDevice, nvcTargetGeneration) = 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  If nvcTTDirty <> 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  If nvcSuspended<>0 And nvcFramebuffer=nvcSuspendedTarget\framebuffer And renderPass<>nvcContinuationPass
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  ; The check wants a target that is at rest. While the frame before is drawn it is not, and nothing the check asks
  ; about can have changed since that frame began: what a submission uses is neither destroyed nor bound anew.
  If nvcOtherPending = 0
    rc=AnvilVkFramebufferTargetCheck(nvcDevice,renderPass,nvcFramebuffer,nvcPhysicalW,nvcPhysicalH,nvcPitch)
    If rc<>0 : ProcedureReturn nvcFail(rc) : EndIf
  EndIf
  rc = nvcAtlasRefresh()
  If rc <> #NEON_VK_CHROME_OK : ProcedureReturn nvcFail(rc) : EndIf
  rc = vkMapMemory(nvcDevice, nvcVertexMemory, 0, #VK_WHOLE_SIZE, 0, @nvcMapped)
  If rc <> #VK_SUCCESS : ProcedureReturn nvcFail(rc) : EndIf
  rc = vkResetCommandBuffer(nvcCommand, 0)
  bi\sType = #VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO
  bi\flags = #VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT
  If rc = #VK_SUCCESS : rc = vkBeginCommandBuffer(nvcCommand, @bi) : EndIf
  If rc <> #VK_SUCCESS
    vkUnmapMemory(nvcDevice, nvcVertexMemory) : nvcMapped = 0
    ProcedureReturn nvcFail(rc)
  EndIf
  nvcVertices = 0 : nvcExternalVertices = 0 : nvcDrawCount = 0
  nvcBudgetReset()
  nvcFrameAbortable = 1 : nvcError = 0 : nvcFrameNumber = nvcFrameNumber + 1
  nvcSubmitStage = 0 : nvcSubmitRc = #VK_SUCCESS
  nvcAtlasRasterCountAtFrame = AnvilTrueTypeRasterCount()
  nvcAtlasUploadAtFrame = nvcAtlasUploadCount
  nvcOutlineResetFrame()
  ProcedureReturn #VK_SUCCESS
EndProcedure

; A pass has just begun over the whole of the target: the state every draw of the chrome starts from.
Procedure nvcPassState()
  Define viewport.VkViewport
  Define setHandle.i
  Define bufferHandle.i
  Define offset.q
  nvcDrawStateInvalidate()
  ; VkViewport stores IEEE-754 bit words; keep zero offsets literal without
  ; asking the monitor frontend to enable its optional floating-point syntax.
  PokeL(@viewport\x, 0) : PokeL(@viewport\y, 0)
  PokeL(@viewport\width, GraphicsF32IntBits(nvcPhysicalW))
  PokeL(@viewport\height, GraphicsF32IntBits(nvcPhysicalH))
  PokeL(@viewport\minDepth, 0) : PokeL(@viewport\maxDepth, #NEON_VK_CHROME_F_ONE)
  vkCmdSetViewport(nvcCommand, 0, 1, @viewport)
  nvcViewportX = 0 : nvcViewportY = 0
  nvcViewportW = nvcPhysicalW : nvcViewportH = nvcPhysicalH
  vkCmdBindPipeline(nvcCommand, #VK_PIPELINE_BIND_POINT_GRAPHICS, nvcPipeline)
  bufferHandle = nvcVertexBuffer : offset = 0
  vkCmdBindVertexBuffers(nvcCommand, 0, 1, @bufferHandle, @offset)
  setHandle = nvcDescriptorSet
  vkCmdBindDescriptorSets(nvcCommand, #VK_PIPELINE_BIND_POINT_GRAPHICS, nvcPipelineLayout, 0, 1, @setHandle, 0, 0)
  nvcInFrame = 1
  nvcPathKind = #NVC_PATH_NONE : nvcPathCount = 0 : nvcPathError = 0
  NeonVkChromeScissorClear()
EndProcedure

; The frame's own pass. The recording is opened for it unless passes before it have done that.
Procedure.i nvcBeginPass(*clearValue,renderPass.i)
  Define rpbi.VkRenderPassBeginInfo
  Define Dim clear.l[4]
  Define rc.i
  If nvcPrelude = 0
    rc = nvcOpen(renderPass)
    If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  ElseIf nvcInFrame <> 0 Or nvcLent <> 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  nvcPrelude = 0
  clear[0] = 0 : clear[1] = 0 : clear[2] = 0 : clear[3] = 0
  If *clearValue <> 0
    clear[0] = PeekL(*clearValue + 0) : clear[1] = PeekL(*clearValue + 4)
    clear[2] = PeekL(*clearValue + 8) : clear[3] = PeekL(*clearValue + 12)
  EndIf
  rpbi\sType = #VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO
  rpbi\renderPass = renderPass : rpbi\framebuffer = nvcFramebuffer
  rpbi\renderArea\extent\width = nvcPhysicalW : rpbi\renderArea\extent\height = nvcPhysicalH
  rpbi\clearValueCount = 1 : rpbi\pClearValues = @clear[0]
  vkCmdBeginRenderPass(nvcCommand, @rpbi, #VK_SUBPASS_CONTENTS_INLINE)
  nvcPassState()
  ProcedureReturn #VK_SUCCESS
EndProcedure

; Begin a fresh recording section over completed attachment contents.
; Resuming the saved parent must use Resume so its state is restored too.
Procedure.i NeonVkChromeBeginLoad()
  Protected rc.i
  If nvcReady=0 Or nvcInFrame<>0 Or nvcFrameAbortable<>0 Or nvcFramePending<>0 Or nvdPresentPending()<>0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  If nvcSuspended<>0 And nvcFramebuffer=nvcSuspendedTarget\framebuffer : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  If nvcContinuationPass=0
    rc=AnvilVkRenderPassContinuationCreate(nvcDevice,nvcRenderPass,@nvcContinuationPass)
    If rc<>0 : ProcedureReturn nvcFail(rc) : EndIf
  EndIf
  ProcedureReturn nvcBeginPass(0,nvcContinuationPass)
EndProcedure
Procedure.i NeonVkChromeBegin(*clearValue)
  ProcedureReturn nvcBeginPass(*clearValue,nvcRenderPass)
EndProcedure
; Opens the recording of the next frame for passes before its own; Begin goes on in it. Again: nothing happens.
Procedure.i NeonVkChromeOpen()
  Define rc.i
  If nvcPrelude <> 0 : ProcedureReturn #VK_SUCCESS : EndIf
  rc = nvcOpen(nvcRenderPass)
  If rc = #VK_SUCCESS : nvcPrelude = 1 : EndIf
  ProcedureReturn rc
EndProcedure
Procedure.i NeonVkChromePrelude()
  ProcedureReturn nvcPrelude
EndProcedure

; The other set of what a frame needs (TWO FRAMES IN HAND, above).
Procedure nvcOtherRelease()
  Define cmd.i
  If nvcDevice <> 0
    If nvcOtherVertexBuffer <> 0 : vkDestroyBuffer(nvcDevice, nvcOtherVertexBuffer, 0) : EndIf
    If nvcOtherVertexMemory <> 0 : vkFreeMemory(nvcDevice, nvcOtherVertexMemory, 0) : EndIf
    If nvcOtherFence <> 0 : vkDestroyFence(nvcDevice, nvcOtherFence, 0) : EndIf
    If nvcOtherCommand <> 0 And nvcCommandPool <> 0
      cmd = nvcOtherCommand
      vkFreeCommandBuffers(nvcDevice, nvcCommandPool, 1, @cmd)
    EndIf
  EndIf
  nvcOtherVertexBuffer = 0 : nvcOtherVertexMemory = 0 : nvcOtherFence = 0 : nvcOtherCommand = 0
  nvcOtherPending = 0 : nvcOverlap = 0
EndProcedure
Procedure nvcSetsSwap()
  Swap nvcCommand, nvcOtherCommand
  Swap nvcFence, nvcOtherFence
  Swap nvcVertexBuffer, nvcOtherVertexBuffer
  Swap nvcVertexMemory, nvcOtherVertexMemory
  nvcOutlineSwap()
  nvcShapesSwap()
EndProcedure
; 1 allows a frame to be recorded while the one before it is drawn, 0 ends that. The memory is taken the first time,
; with no frame open, and kept until the chrome goes. Where there is none, frames follow one another as they always have.
Procedure.i NeonVkChromeOverlap(on.i)
  Define cbai.VkCommandBufferAllocateInfo, fci.VkFenceCreateInfo, rc.i
  nvcOverlap = 0
  If on = 0 : ProcedureReturn #VK_SUCCESS : EndIf
  If nvcReady = 0 Or nvcOtherPending <> 0 : ProcedureReturn #NEON_VK_CHROME_ERR_STATE : EndIf
  If nvcOtherCommand = 0
    If nvcInFrame <> 0 Or nvcFramePending <> 0 Or nvcSuspended <> 0 : ProcedureReturn #NEON_VK_CHROME_ERR_STATE : EndIf
    cbai\sType = #VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO
    cbai\commandPool = nvcCommandPool : cbai\level = #VK_COMMAND_BUFFER_LEVEL_PRIMARY : cbai\commandBufferCount = 1
    rc = vkAllocateCommandBuffers(nvcDevice, @cbai, @nvcOtherCommand)
    If rc = #VK_SUCCESS
      fci\sType = #VK_STRUCTURE_TYPE_FENCE_CREATE_INFO
      rc = vkCreateFence(nvcDevice, @fci, 0, @nvcOtherFence)
    EndIf
    If rc = #VK_SUCCESS
      rc = nvcBufferCreate(nvcMaxVertexQuads * 6 * #NEON_VK_CHROME_VERTEX_BYTES, #VK_BUFFER_USAGE_VERTEX_BUFFER_BIT, @nvcOtherVertexBuffer, @nvcOtherVertexMemory)
    EndIf
    If rc <> #VK_SUCCESS
      nvcOtherRelease()
      ProcedureReturn rc
    EndIf
  EndIf
  nvcOverlap = 1
  ProcedureReturn #VK_SUCCESS
EndProcedure
; Can the next frame begin while this one is drawn? Not when letters wait for the atlas, which the unit is reading, and
; not when the recorded draws of both might not fit into the driver's tables.
#NVC_OVERLAP_DRAWS = 4096
Procedure.i NeonVkChromeOverlapReady()
  If nvcOverlap = 0 Or nvcReady = 0 Or nvcFramePending = 0 Or nvcOtherPending <> 0 Or nvcInFrame <> 0 : ProcedureReturn 0 : EndIf
  If nvcSuspended <> 0 Or nvcTTDirty <> 0 Or nvdWsiEnabled() <> 0 Or nvdPresentPending() <> 0 : ProcedureReturn 0 : EndIf
  If Neon_AtlasRasterGeneration() <> nvcAtlasGeneration : ProcedureReturn 0 : EndIf
  If nvcDrawCount > #NVC_OVERLAP_DRAWS Or AnvilVkDrawRoom() < nvcMaxQuads : ProcedureReturn 0 : EndIf
  ProcedureReturn 1
EndProcedure
; NeonVkChromeOpen for a frame that is recorded while the one before it is drawn.
Procedure.i NeonVkChromeOpenOver()
  Define rc.i
  If NeonVkChromeOverlapReady() = 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  nvcSetsSwap()
  nvcFramePending = 0 : nvcOtherPending = 1
  ; What the first set has, the second gets before the frame begins: in the middle of one there is no way back.
  ; When the memory is not there, there is no second frame in hand from now on.
  rc = nvcOutlineSecond()
  If rc = #VK_SUCCESS : rc = nvcShapesSecond() : EndIf
  If rc <> #VK_SUCCESS : nvcOverlap = 0 : Else : rc = nvcOpen(nvcRenderPass) : EndIf
  If rc <> #VK_SUCCESS                   ; nothing was begun: the frame that is drawn is the one in hand again
    nvcSetsSwap()
    nvcFramePending = 1 : nvcOtherPending = 0
    ProcedureReturn rc
  EndIf
  nvcOverlapN = nvcOverlapN + 1 : nvcPrelude = 1
  ProcedureReturn #VK_SUCCESS
EndProcedure
Procedure.i NeonVkChromeBeginOver(*clearValue)
  Define rc.i
  rc = NeonVkChromeOpenOver()
  If rc = #VK_SUCCESS : rc = nvcBeginPass(*clearValue, nvcRenderPass) : EndIf
  ProcedureReturn rc
EndProcedure

; Place the current frame's normalized drawing coordinates in one physical
; rectangle. Call immediately after Begin, before any geometry or batch work.
; The render-pass clear still covers the full attachment, including the bars.
Procedure.i NeonVkChromeViewportSet(x.i, y.i, w.i, h.i)
  Define viewport.VkViewport
  Define faultCount.i
  If nvcReady = 0 Or nvcInFrame = 0 Or nvcFrameAbortable = 0 Or nvcDrawCount <> 0 Or nvcVertices <> 0 Or nvcExternalVertices <> 0 Or nvcGridBatchActive <> 0 Or nvcBoxBatchActive <> 0 Or nvcRetainedBatchActive <> 0 Or nvcPathKind <> #NVC_PATH_NONE
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  If x < 0 Or y < 0 Or w < 1 Or h < 1 Or x > nvcPhysicalW Or y > nvcPhysicalH Or w > nvcPhysicalW - x Or h > nvcPhysicalH - y
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  PokeL(@viewport\x, GraphicsF32IntBits(x)) : PokeL(@viewport\y, GraphicsF32IntBits(y))
  PokeL(@viewport\width, GraphicsF32IntBits(w)) : PokeL(@viewport\height, GraphicsF32IntBits(h))
  PokeL(@viewport\minDepth, 0) : PokeL(@viewport\maxDepth, #NEON_VK_CHROME_F_ONE)
  faultCount = AnvilVkFaultCount()
  vkCmdSetViewport(nvcCommand, 0, 1, @viewport)
  If AnvilVkFaultCount() <> faultCount
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  nvcViewportX = x : nvcViewportY = y
  nvcViewportW = w : nvcViewportH = h
  ProcedureReturn #NEON_VK_CHROME_OK
EndProcedure

 ; Clip-coordinate bits stay identical to GraphicsF32RatioBits. Keep two
; complete dimension banks per axis: offscreen/final-target alternation must
; not rebuild 16,384 divisions every frame. The active bank remains complete
; before publication, including for the read-only line workers warmed below.
#NVC_CLIP_TAB_HALF = 8192
Global Dim nvcClipTabX.l[#NVC_CLIP_TAB_HALF * 4]
Global Dim nvcClipTabY.l[#NVC_CLIP_TAB_HALF * 4]
Global nvcClipTabW.i, nvcClipTabH.i
Global nvcClipTabOtherW.i, nvcClipTabOtherH.i
Global nvcClipTabBaseX.i, nvcClipTabBaseY.i

Procedure.i nvcClipXBits2(x2.i)
  Define k.i, other.i, old.i
  ; A lent geometry has no table of its own: it would push out one of the two that stay.
  If nvcLent <> 0 : ProcedureReturn GraphicsF32RatioBits(x2 - nvcPhysicalW, nvcPhysicalW) : EndIf
  If nvcClipTabW <> nvcPhysicalW
    other = #NVC_CLIP_TAB_HALF * 2 - nvcClipTabBaseX
    If nvcClipTabOtherW <> nvcPhysicalW
      For k = 0 To #NVC_CLIP_TAB_HALF * 2 - 1
        nvcClipTabX[other+k] = GraphicsF32RatioBits(k - #NVC_CLIP_TAB_HALF, nvcPhysicalW)
      Next
    EndIf
    old = nvcClipTabW : nvcClipTabOtherW = old
    nvcClipTabBaseX = other : nvcClipTabW = nvcPhysicalW
  EndIf
  k = x2 - nvcPhysicalW + #NVC_CLIP_TAB_HALF
  If k >= 0 And k < #NVC_CLIP_TAB_HALF * 2
    ProcedureReturn nvcClipTabX[nvcClipTabBaseX+k] & $FFFFFFFF
  EndIf
  ProcedureReturn GraphicsF32RatioBits(x2 - nvcPhysicalW, nvcPhysicalW)
EndProcedure

Procedure.i nvcClipYBits2(y2.i)
  Define k.i, other.i, old.i
  If nvcLent <> 0 : ProcedureReturn GraphicsF32RatioBits(y2 - nvcPhysicalH, nvcPhysicalH) : EndIf
  If nvcClipTabH <> nvcPhysicalH
    other = #NVC_CLIP_TAB_HALF * 2 - nvcClipTabBaseY
    If nvcClipTabOtherH <> nvcPhysicalH
      For k = 0 To #NVC_CLIP_TAB_HALF * 2 - 1
        nvcClipTabY[other+k] = GraphicsF32RatioBits(k - #NVC_CLIP_TAB_HALF, nvcPhysicalH)
      Next
    EndIf
    old = nvcClipTabH : nvcClipTabOtherH = old
    nvcClipTabBaseY = other : nvcClipTabH = nvcPhysicalH
  EndIf
  k = y2 - nvcPhysicalH + #NVC_CLIP_TAB_HALF
  If k >= 0 And k < #NVC_CLIP_TAB_HALF * 2
    ProcedureReturn nvcClipTabY[nvcClipTabBaseY+k] & $FFFFFFFF
  EndIf
  ProcedureReturn GraphicsF32RatioBits(y2 - nvcPhysicalH, nvcPhysicalH)
EndProcedure

Procedure nvcVertex(index.i, x.i, y.i, u.i, v.i)
  Define p.i
  Define tx.i
  Define ty.i
  If nvcRotation = 90
    tx = nvcLogicalH - y : ty = x
  ElseIf nvcRotation = 180
    tx = nvcLogicalW - x : ty = nvcLogicalH - y
  ElseIf nvcRotation = 270
    tx = y : ty = nvcLogicalW - x
  Else
    tx = x : ty = y
  EndIf
  p = nvcMapped + index * #NEON_VK_CHROME_VERTEX_BYTES
  PokeL(p + 0, nvcClipXBits2(tx * 2)) : PokeL(p + 4, nvcClipYBits2(ty * 2))
  PokeL(p + 8, u) : PokeL(p + 12, v)
  PokeL(p + 16, #NEON_VK_CHROME_F_ONE) : PokeL(p + 20, #NEON_VK_CHROME_F_ONE)
EndProcedure

Procedure nvcQuad(first.i, x0.i, y0.i, x1.i, y1.i, u0.i, v0.i, u1.i, v1.i)
  Define p.i, c0.i, c1.i, c2.i, c3.i, uv0.i, uv1.i, uv2.i, uv3.i, one.i
  p = nvcMapped + first * #NEON_VK_CHROME_VERTEX_BYTES
  ; Device memory requires natural alignment for the paired stores. Preserve
  ; the word-store path for a mapped buffer aligned to four but not eight.
  If (p & 7) <> 0
    nvcVertex(first + 0, x0, y0, u0, v0)
    nvcVertex(first + 1, x0, y1, u0, v1)
    nvcVertex(first + 2, x1, y1, u1, v1)
    nvcVertex(first + 3, x0, y0, u0, v0)
    nvcVertex(first + 4, x1, y1, u1, v1)
    nvcVertex(first + 5, x1, y0, u1, v0)
    ProcedureReturn
  EndIf
  ; Only the diagonal corners require transforms. Quarter turns exchange
  ; the axes; UV axes remain in the original logical rectangle throughout.
  nvcVertex(first + 0, x0, y0, u0, v0)
  nvcVertex(first + 2, x1, y1, u1, v1)
  c0 = PeekI(p) : c2 = PeekI(p + 48)
  If nvcRotation = 90 Or nvcRotation = 270
    c1 = (c2 & $FFFFFFFF) | (c0 & $FFFFFFFF00000000)
    c3 = (c0 & $FFFFFFFF) | (c2 & $FFFFFFFF00000000)
  Else
    c1 = (c0 & $FFFFFFFF) | (c2 & $FFFFFFFF00000000)
    c3 = (c2 & $FFFFFFFF) | (c0 & $FFFFFFFF00000000)
  EndIf
  uv0 = PeekI(p + 8) : uv2 = PeekI(p + 56)
  uv1 = (uv0 & $FFFFFFFF) | (uv2 & $FFFFFFFF00000000)
  uv3 = (uv2 & $FFFFFFFF) | (uv0 & $FFFFFFFF00000000)
  one = #NEON_VK_CHROME_F_ONE | (#NEON_VK_CHROME_F_ONE << 32)
  PokeI(p + 24, c1) : PokeI(p + 32, uv1) : PokeI(p + 40, one)
  PokeI(p + 72, c0) : PokeI(p + 80, uv0) : PokeI(p + 88, one)
  PokeI(p + 96, c2) : PokeI(p + 104, uv2) : PokeI(p + 112, one)
  PokeI(p + 120, c3) : PokeI(p + 128, uv3) : PokeI(p + 136, one)
EndProcedure

Global nvcQuadLeft.i, nvcQuadTop.i, nvcQuadRight.i, nvcQuadBottom.i

Procedure nvcIncludeQuadBounds(first.i, groupFirst.i, x0.i, y0.i, x1.i, y1.i)
  If nvcFillMost : nvcFill(x0, y0, x1, y1, #NVC_FILL_QUAD) : EndIf
  ; Record ink geometry while emitting the draw's vertices, including font bearings.
  If first = groupFirst
    nvcQuadLeft = x0 : nvcQuadRight = x1
    nvcQuadTop = y0 : nvcQuadBottom = y1
  Else
    If x0 < nvcQuadLeft : nvcQuadLeft = x0 : EndIf
    If x1 > nvcQuadRight : nvcQuadRight = x1 : EndIf
    If y0 < nvcQuadTop : nvcQuadTop = y0 : EndIf
    If y1 > nvcQuadBottom : nvcQuadBottom = y1 : EndIf
  EndIf
EndProcedure

Procedure nvcBoundedQuad(first.i, groupFirst.i, x0.i, y0.i, x1.i, y1.i, u0.i, v0.i, u1.i, v1.i)
  nvcIncludeQuadBounds(first, groupFirst, x0, y0, x1, y1)
  nvcQuad(first, x0, y0, x1, y1, u0, v0, u1, v1)
EndProcedure

; Neon's DrawGLSprite rotates around the centre after camera translation and
; zoom. Q8 positions retain subpixel corners without changing the monitor's
; floating-point mode; the Vulkan vertex format stays float32.
Procedure nvcSpriteVertexQ8(index.i, xQ8.i, yQ8.i, u.i, v.i)
  Define p.i, txQ8.i, tyQ8.i
  If nvcRotation = 90
    txQ8 = nvcLogicalH * 256 - yQ8 : tyQ8 = xQ8
  ElseIf nvcRotation = 180
    txQ8 = nvcLogicalW * 256 - xQ8 : tyQ8 = nvcLogicalH * 256 - yQ8
  ElseIf nvcRotation = 270
    txQ8 = yQ8 : tyQ8 = nvcLogicalW * 256 - xQ8
  Else
    txQ8 = xQ8 : tyQ8 = yQ8
  EndIf
  p = nvcMapped + index * #NEON_VK_CHROME_VERTEX_BYTES
  PokeL(p + 0, GraphicsF32RatioBits(txQ8 * 2 - nvcPhysicalW * 256, nvcPhysicalW * 256))
  PokeL(p + 4, GraphicsF32RatioBits(tyQ8 * 2 - nvcPhysicalH * 256, nvcPhysicalH * 256))
  PokeL(p + 8, u) : PokeL(p + 12, v)
  PokeL(p + 16, #NEON_VK_CHROME_F_ONE) : PokeL(p + 20, #NEON_VK_CHROME_F_ONE)
EndProcedure

; The six corners of a quad that stands upright - a letter - as nvcSpriteVertexQ8 writes them one by one:
; the same numbers out of the same arithmetic. But a quad has two places across and two down, and each of
; the four is worked out once here, not three times: that was most of what a text cost on the Raspberry
; Pi 4, 1.6 microseconds a letter (2026-12-25).
Procedure nvcGlyphQuadQ8(index.i, x0.i, y0.i, x1.i, y1.i, u0.i, v0.i, u1.i, v1.i)
  Define p.i = nvcMapped + index * #NEON_VK_CHROME_VERTEX_BYTES, wide.i = nvcPhysicalW * 256, high.i = nvcPhysicalH * 256
  Define a0.i, a1.i, b0.i, b1.i, turned.i
  If nvcFillMost : nvcFill(x0 / 256 - 1, y0 / 256 - 1, x1 / 256 + 1, y1 / 256 + 1, #NVC_FILL_QUAD) : EndIf
  ; a: what the place across decides, b: what the place down decides. Turned a quarter, across decides the clip's y.
  Select nvcRotation
    Case 90
      turned = 1
      a0 = GraphicsF32RatioBits(x0 * 2 - high, high) : a1 = GraphicsF32RatioBits(x1 * 2 - high, high)
      b0 = GraphicsF32RatioBits((nvcLogicalH * 256 - y0) * 2 - wide, wide) : b1 = GraphicsF32RatioBits((nvcLogicalH * 256 - y1) * 2 - wide, wide)
    Case 180
      a0 = GraphicsF32RatioBits((nvcLogicalW * 256 - x0) * 2 - wide, wide) : a1 = GraphicsF32RatioBits((nvcLogicalW * 256 - x1) * 2 - wide, wide)
      b0 = GraphicsF32RatioBits((nvcLogicalH * 256 - y0) * 2 - high, high) : b1 = GraphicsF32RatioBits((nvcLogicalH * 256 - y1) * 2 - high, high)
    Case 270
      turned = 1
      a0 = GraphicsF32RatioBits((nvcLogicalW * 256 - x0) * 2 - high, high) : a1 = GraphicsF32RatioBits((nvcLogicalW * 256 - x1) * 2 - high, high)
      b0 = GraphicsF32RatioBits(y0 * 2 - wide, wide) : b1 = GraphicsF32RatioBits(y1 * 2 - wide, wide)
    Default
      a0 = GraphicsF32RatioBits(x0 * 2 - wide, wide) : a1 = GraphicsF32RatioBits(x1 * 2 - wide, wide)
      b0 = GraphicsF32RatioBits(y0 * 2 - high, high) : b1 = GraphicsF32RatioBits(y1 * 2 - high, high)
  EndSelect
  If turned
    PokeL(p, b0) : PokeL(p + 4, a0) : PokeL(p + 24, b1) : PokeL(p + 28, a0) : PokeL(p + 48, b1) : PokeL(p + 52, a1)
    PokeL(p + 72, b0) : PokeL(p + 76, a0) : PokeL(p + 96, b1) : PokeL(p + 100, a1) : PokeL(p + 120, b0) : PokeL(p + 124, a1)
  Else
    PokeL(p, a0) : PokeL(p + 4, b0) : PokeL(p + 24, a0) : PokeL(p + 28, b1) : PokeL(p + 48, a1) : PokeL(p + 52, b1)
    PokeL(p + 72, a0) : PokeL(p + 76, b0) : PokeL(p + 96, a1) : PokeL(p + 100, b1) : PokeL(p + 120, a1) : PokeL(p + 124, b0)
  EndIf
  PokeL(p + 8, u0) : PokeL(p + 12, v0) : PokeL(p + 32, u0) : PokeL(p + 36, v1) : PokeL(p + 56, u1) : PokeL(p + 60, v1)
  PokeL(p + 80, u0) : PokeL(p + 84, v0) : PokeL(p + 104, u1) : PokeL(p + 108, v1) : PokeL(p + 128, u1) : PokeL(p + 132, v0)
  PokeL(p + 16, #NEON_VK_CHROME_F_ONE) : PokeL(p + 20, #NEON_VK_CHROME_F_ONE) : PokeL(p + 40, #NEON_VK_CHROME_F_ONE) : PokeL(p + 44, #NEON_VK_CHROME_F_ONE)
  PokeL(p + 64, #NEON_VK_CHROME_F_ONE) : PokeL(p + 68, #NEON_VK_CHROME_F_ONE) : PokeL(p + 88, #NEON_VK_CHROME_F_ONE) : PokeL(p + 92, #NEON_VK_CHROME_F_ONE)
  PokeL(p + 112, #NEON_VK_CHROME_F_ONE) : PokeL(p + 116, #NEON_VK_CHROME_F_ONE) : PokeL(p + 136, #NEON_VK_CHROME_F_ONE) : PokeL(p + 140, #NEON_VK_CHROME_F_ONE)
EndProcedure

; Sixteen CORDIC steps resolve the radians argument to Q16 sine/cosine.
; Its constants are round(atan(2^-step) * 65536); 39797 is the inverse
; cumulative CORDIC gain in Q16. The range reduction preserves signed turns.
Procedure nvcSpriteTrigQ16(angleQ16.i, *cosQ16, *sinQ16)
  Define z.i, x.i, y.i, nextX.i, nextY.i, i.i, divisor.i, flipCos.i
  If nvcSpriteAtanReady = 0
    nvcSpriteAtanQ16[0] = 51472 : nvcSpriteAtanQ16[1] = 30386
    nvcSpriteAtanQ16[2] = 16055 : nvcSpriteAtanQ16[3] = 8150
    nvcSpriteAtanQ16[4] = 4091 : nvcSpriteAtanQ16[5] = 2047
    nvcSpriteAtanQ16[6] = 1024 : nvcSpriteAtanQ16[7] = 512
    nvcSpriteAtanQ16[8] = 256 : nvcSpriteAtanQ16[9] = 128
    nvcSpriteAtanQ16[10] = 64 : nvcSpriteAtanQ16[11] = 32
    nvcSpriteAtanQ16[12] = 16 : nvcSpriteAtanQ16[13] = 8
    nvcSpriteAtanQ16[14] = 4 : nvcSpriteAtanQ16[15] = 2
    nvcSpriteAtanReady = 1
  EndIf
  z = angleQ16 - (angleQ16 / #NVC_SPRITE_TAU_Q16) * #NVC_SPRITE_TAU_Q16
  If z > #NVC_SPRITE_PI_Q16 : z = z - #NVC_SPRITE_TAU_Q16 : EndIf
  If z < -#NVC_SPRITE_PI_Q16 : z = z + #NVC_SPRITE_TAU_Q16 : EndIf
  If z > #NVC_SPRITE_HALF_PI_Q16
    z = #NVC_SPRITE_PI_Q16 - z : flipCos = 1
  ElseIf z < -#NVC_SPRITE_HALF_PI_Q16
    z = -#NVC_SPRITE_PI_Q16 - z : flipCos = 1
  EndIf
  x = 39797 : y = 0
  For i = 0 To 15
    divisor = 1 << i
    If z >= 0
      nextX = x - y / divisor : nextY = y + x / divisor
      z = z - nvcSpriteAtanQ16[i]
    Else
      nextX = x + y / divisor : nextY = y - x / divisor
      z = z + nvcSpriteAtanQ16[i]
    EndIf
    x = nextX : y = nextY
  Next
  If flipCos <> 0 : x = -x : EndIf
  PokeI(*cosQ16, x) : PokeI(*sinQ16, y)
EndProcedure

; Triangle-list helpers retain the fallback fan lowering and one-pixel line
; quads through the atlas's owned white texel. Capable backends also own a fan pipeline;
; no native Neon/V3D record or CPU framebuffer path is reachable here.
Procedure nvcSolidTriangle(first.i, x0.i, y0.i, x1.i, y1.i, x2.i, y2.i)
  nvcVertex(first + 0, x0, y0, nvcWhiteU0, nvcWhiteV0)
  nvcVertex(first + 1, x1, y1, nvcWhiteU0, nvcWhiteV0)
  nvcVertex(first + 2, x2, y2, nvcWhiteU0, nvcWhiteV0)
EndProcedure

Procedure nvcSolidQuad(x0.i, y0.i, x1.i, y1.i, x2.i, y2.i, x3.i, y3.i)
  nvcSolidTriangle(nvcVertices + 0, x0, y0, x1, y1, x2, y2)
  nvcSolidTriangle(nvcVertices + 3, x0, y0, x2, y2, x3, y3)
EndProcedure

; Half-pixel positions keep a one-pixel triangle strip centred on the
; corresponding V3D line, whose integer coordinates describe its centre.
Procedure nvcLineVertex(index.i, x2.i, y2.i)
  Define p.i
  Define tx2.i
  Define ty2.i
  If nvcRotation = 90
    tx2 = nvcLogicalH * 2 - y2 : ty2 = x2
  ElseIf nvcRotation = 180
    tx2 = nvcLogicalW * 2 - x2 : ty2 = nvcLogicalH * 2 - y2
  ElseIf nvcRotation = 270
    tx2 = y2 : ty2 = nvcLogicalW * 2 - x2
  Else
    tx2 = x2 : ty2 = y2
  EndIf
  p = nvcMapped + index * #NEON_VK_CHROME_VERTEX_BYTES
  PokeL(p + 0, nvcClipXBits2(tx2))
  PokeL(p + 4, nvcClipYBits2(ty2))
  PokeL(p + 8, nvcWhiteU0) : PokeL(p + 12, nvcWhiteV0)
  PokeL(p + 16, #NEON_VK_CHROME_F_ONE) : PokeL(p + 20, #NEON_VK_CHROME_F_ONE)
EndProcedure

; One corner of a line quad, in half-pixels of the logical screen, as the vertex's two clip
; coordinates packed for one 8-byte store: x in the low half, y in the high half - the same bytes
; nvcLineVertex writes with two 4-byte ones. The rotation and both table reads are done here once.
Procedure.i nvcLinePos(x2.i, y2.i)
  Define tx2.i, ty2.i, k.i, xb.i, yb.i
  If nvcRotation = 90
    tx2 = nvcLogicalH * 2 - y2 : ty2 = x2
  ElseIf nvcRotation = 180
    tx2 = nvcLogicalW * 2 - x2 : ty2 = nvcLogicalH * 2 - y2
  ElseIf nvcRotation = 270
    tx2 = y2 : ty2 = nvcLogicalW * 2 - x2
  Else
    tx2 = x2 : ty2 = y2
  EndIf
  k = tx2 - nvcPhysicalW + #NVC_CLIP_TAB_HALF
  If nvcClipTabW = nvcPhysicalW And k >= 0 And k < #NVC_CLIP_TAB_HALF * 2
    xb = nvcClipTabX[nvcClipTabBaseX+k] & $FFFFFFFF
  Else
    xb = nvcClipXBits2(tx2) & $FFFFFFFF
  EndIf
  k = ty2 - nvcPhysicalH + #NVC_CLIP_TAB_HALF
  If nvcClipTabH = nvcPhysicalH And k >= 0 And k < #NVC_CLIP_TAB_HALF * 2
    yb = nvcClipTabY[nvcClipTabBaseY+k] & $FFFFFFFF
  Else
    yb = nvcClipYBits2(ty2) & $FFFFFFFF
  EndIf
  ProcedureReturn xb | (yb << 32)
EndProcedure

; WHICH PIXELS A LINE LIGHTS (2026-10-14). Its width is the pixel itself: a flat line at y covers y .. y + 1
; (half-pixel units 2y .. 2y + 2), a steep one at x covers x .. x + 1, so the named pixel's centre is inside
; the quad, not on its edge. The edges used to run through pixel centres (y - 0.5 .. y + 0.5), and which row
; lit was the rasteriser's top-left tie-break: row y - 1 at rotation 0 and column x - 1 for steep lines at
; 90 - measured on the Pi 4 by TruckGPS's line pixel probe (#TG_GPUPROBE). Now NeonLine(x0, y, x1, y)
; lights row y from x0 to x1 - 1 at every rotation.
; A line quad is two triangles over four distinct corners: c0 c1 c2, then c0 c2 c3. Each corner is
; worked out once (nvcLinePos) and each vertex goes down as three 8-byte stores - position, the white
; texel's u v, and the two constant ones - where it was six 4-byte stores and two divisions or table
; reads per vertex. The bytes are the ones nvcLineVertex writes; it is still the path when the mapped
; vertices are not 8-byte aligned.
Procedure nvcLineQuad(x0.i, y0.i, x1.i, y1.i)
  Define dx.i, dy.i, a.i, b.i, c.i, d.i
  Define c0.i, c1.i, c2.i, c3.i, uv.i, one.i, p.i
  dx = x1 - x0 : If dx < 0 : dx = 0 - dx : EndIf
  dy = y1 - y0 : If dy < 0 : dy = 0 - dy : EndIf
  If dx = 0 And dy = 0
    nvcSolidQuad(x0, y0, x0 + 1, y0, x0 + 1, y0 + 1, x0, y0 + 1)
    ProcedureReturn
  EndIf
  p = nvcMapped + nvcVertices * #NEON_VK_CHROME_VERTEX_BYTES
  If (p & 7) <> 0
    If dx >= dy
      a = y0 * 2 : b = y1 * 2 : c = y1 * 2 + 2 : d = y0 * 2 + 2
      nvcLineVertex(nvcVertices + 0, x0 * 2, a)
      nvcLineVertex(nvcVertices + 1, x1 * 2, b)
      nvcLineVertex(nvcVertices + 2, x1 * 2, c)
      nvcLineVertex(nvcVertices + 3, x0 * 2, a)
      nvcLineVertex(nvcVertices + 4, x1 * 2, c)
      nvcLineVertex(nvcVertices + 5, x0 * 2, d)
    Else
      a = x0 * 2 : b = x1 * 2 : c = x1 * 2 + 2 : d = x0 * 2 + 2
      nvcLineVertex(nvcVertices + 0, a, y0 * 2)
      nvcLineVertex(nvcVertices + 1, b, y1 * 2)
      nvcLineVertex(nvcVertices + 2, c, y1 * 2)
      nvcLineVertex(nvcVertices + 3, a, y0 * 2)
      nvcLineVertex(nvcVertices + 4, c, y1 * 2)
      nvcLineVertex(nvcVertices + 5, d, y0 * 2)
    EndIf
    ProcedureReturn
  EndIf
  If dx >= dy
    c0 = nvcLinePos(x0 * 2, y0 * 2) : c1 = nvcLinePos(x1 * 2, y1 * 2)
    c2 = nvcLinePos(x1 * 2, y1 * 2 + 2) : c3 = nvcLinePos(x0 * 2, y0 * 2 + 2)
  Else
    c0 = nvcLinePos(x0 * 2, y0 * 2) : c1 = nvcLinePos(x1 * 2, y1 * 2)
    c2 = nvcLinePos(x1 * 2 + 2, y1 * 2) : c3 = nvcLinePos(x0 * 2 + 2, y0 * 2)
  EndIf
  uv = (nvcWhiteU0 & $FFFFFFFF) | ((nvcWhiteV0 & $FFFFFFFF) << 32)
  one = #NEON_VK_CHROME_F_ONE | (#NEON_VK_CHROME_F_ONE << 32)
  PokeI(p, c0) : PokeI(p + 8, uv) : PokeI(p + 16, one)
  PokeI(p + 24, c1) : PokeI(p + 32, uv) : PokeI(p + 40, one)
  PokeI(p + 48, c2) : PokeI(p + 56, uv) : PokeI(p + 64, one)
  PokeI(p + 72, c0) : PokeI(p + 80, uv) : PokeI(p + 88, one)
  PokeI(p + 96, c2) : PokeI(p + 104, uv) : PokeI(p + 112, one)
  PokeI(p + 120, c3) : PokeI(p + 128, uv) : PokeI(p + 136, one)
EndProcedure

; ----------------------------------------------------------------------
;  LINES IN BULK, FOR MANY CORES (2026-10-14).
;
;  A caller with thousands of lines (a map: 28,738 on one frame) reserves room
;  for all of them in the vertex buffer, writes the quads itself - on as many
;  cores as it has, because NeonVkChromeLineQuadAt reads the adapter's state
;  and writes nothing but the 144 bytes it is given - and draws them as ONE
;  draw. The bytes are exactly nvcLineQuad's (and, for a line of no length,
;  nvcSolidQuad's): the same corners, the same clip-coordinate table, the same
;  white texel. NeonVkChromeLinesReserve builds the table first, so no worker
;  ever writes it.
;
;    first = NeonVkChromeLinesReserve(quads)     -1: refused (state, capacity)
;    addr  = NeonVkChromeVertexAddress(first)    quad i is at addr + i * 144
;    NeonVkChromeLineQuadAt(addr + i * 144, x0, y0, x1, y1)    any core
;    NeonVkChromeLinesDraw(first, quads, colour)               after all are written
; ----------------------------------------------------------------------
#NVC_QUAD_BYTES = 144                  ; 6 vertices of #NEON_VK_CHROME_VERTEX_BYTES

; nvcLinePos without the table build: for a worker core, which must write nothing shared.
Procedure.i nvcLinePosW(x2.i, y2.i)
  Define tx2.i, ty2.i, k.i, xb.i, yb.i
  If nvcRotation = 90
    tx2 = nvcLogicalH * 2 - y2 : ty2 = x2
  ElseIf nvcRotation = 180
    tx2 = nvcLogicalW * 2 - x2 : ty2 = nvcLogicalH * 2 - y2
  ElseIf nvcRotation = 270
    tx2 = y2 : ty2 = nvcLogicalW * 2 - x2
  Else
    tx2 = x2 : ty2 = y2
  EndIf
  k = tx2 - nvcPhysicalW + #NVC_CLIP_TAB_HALF
  If nvcClipTabW = nvcPhysicalW And k >= 0 And k < #NVC_CLIP_TAB_HALF * 2
    xb = nvcClipTabX[nvcClipTabBaseX+k] & $FFFFFFFF
  Else
    xb = GraphicsF32RatioBits(tx2 - nvcPhysicalW, nvcPhysicalW) & $FFFFFFFF
  EndIf
  k = ty2 - nvcPhysicalH + #NVC_CLIP_TAB_HALF
  If nvcClipTabH = nvcPhysicalH And k >= 0 And k < #NVC_CLIP_TAB_HALF * 2
    yb = nvcClipTabY[nvcClipTabBaseY+k] & $FFFFFFFF
  Else
    yb = GraphicsF32RatioBits(ty2 - nvcPhysicalH, nvcPhysicalH) & $FFFFFFFF
  EndIf
  ProcedureReturn xb | (yb << 32)
EndProcedure

; One line's quad at p (8-byte aligned), as nvcLineQuad writes it. Writes nothing else: any core may call it.
Procedure NeonVkChromeLineQuadAt(p.i, x0.i, y0.i, x1.i, y1.i)
  Define dx.i, dy.i, c0.i, c1.i, c2.i, c3.i, uv.i, one.i
  Define offX.i, offY.i, ka.i, kb.i, kc.i, kd.i, ke.i, kf.i, lim.i
  dx = x1 - x0 : If dx < 0 : dx = 0 - dx : EndIf
  dy = y1 - y0 : If dy < 0 : dy = 0 - dy : EndIf
  ; THE PANEL'S OWN CASE, done in line: rotation 90 with the tables built. A quad's corners have two
  ; distinct values along the line and four across it, so after the turn it is six table reads, not eight,
  ; and no call per corner. The same table entries nvcLinePosW would read: the same bits.
  If nvcRotation = 90 And nvcClipTabW = nvcPhysicalW And nvcClipTabH = nvcPhysicalH And (dx <> 0 Or dy <> 0)
    offX = nvcLogicalH * 2 - nvcPhysicalW + #NVC_CLIP_TAB_HALF      ; X entry of a corner = offX - its y2
    offY = #NVC_CLIP_TAB_HALF - nvcPhysicalH                         ; Y entry of a corner = its x2 + offY
    lim = #NVC_CLIP_TAB_HALF * 2
    If dx >= dy
      ka = offX - (y0 * 2) : kb = offX - (y1 * 2) : kc = offX - (y1 * 2 + 2) : kd = offX - (y0 * 2 + 2)
      ke = x0 * 2 + offY : kf = x1 * 2 + offY
      If ka >= 0 And ka < lim And kb >= 0 And kb < lim And kc >= 0 And kc < lim And kd >= 0 And kd < lim And ke >= 0 And ke < lim And kf >= 0 And kf < lim
        c0 = (nvcClipTabX[nvcClipTabBaseX+ka] & $FFFFFFFF) | ((nvcClipTabY[nvcClipTabBaseY+ke] & $FFFFFFFF) << 32)
        c1 = (nvcClipTabX[nvcClipTabBaseX+kb] & $FFFFFFFF) | ((nvcClipTabY[nvcClipTabBaseY+kf] & $FFFFFFFF) << 32)
        c2 = (nvcClipTabX[nvcClipTabBaseX+kc] & $FFFFFFFF) | ((nvcClipTabY[nvcClipTabBaseY+kf] & $FFFFFFFF) << 32)
        c3 = (nvcClipTabX[nvcClipTabBaseX+kd] & $FFFFFFFF) | ((nvcClipTabY[nvcClipTabBaseY+ke] & $FFFFFFFF) << 32)
        lim = 0
      EndIf
    Else
      ka = offX - y0 * 2 : kb = offX - y1 * 2
      kc = x0 * 2 + offY : kd = x1 * 2 + offY : ke = x1 * 2 + 2 + offY : kf = x0 * 2 + 2 + offY
      If ka >= 0 And ka < lim And kb >= 0 And kb < lim And kc >= 0 And kc < lim And kd >= 0 And kd < lim And ke >= 0 And ke < lim And kf >= 0 And kf < lim
        c0 = (nvcClipTabX[nvcClipTabBaseX+ka] & $FFFFFFFF) | ((nvcClipTabY[nvcClipTabBaseY+kc] & $FFFFFFFF) << 32)
        c1 = (nvcClipTabX[nvcClipTabBaseX+kb] & $FFFFFFFF) | ((nvcClipTabY[nvcClipTabBaseY+kd] & $FFFFFFFF) << 32)
        c2 = (nvcClipTabX[nvcClipTabBaseX+kb] & $FFFFFFFF) | ((nvcClipTabY[nvcClipTabBaseY+ke] & $FFFFFFFF) << 32)
        c3 = (nvcClipTabX[nvcClipTabBaseX+ka] & $FFFFFFFF) | ((nvcClipTabY[nvcClipTabBaseY+kf] & $FFFFFFFF) << 32)
        lim = 0
      EndIf
    EndIf
    If lim = 0
      uv = (nvcWhiteU0 & $FFFFFFFF) | ((nvcWhiteV0 & $FFFFFFFF) << 32)
      one = #NEON_VK_CHROME_F_ONE | (#NEON_VK_CHROME_F_ONE << 32)
      PokeI(p, c0) : PokeI(p + 8, uv) : PokeI(p + 16, one)
      PokeI(p + 24, c1) : PokeI(p + 32, uv) : PokeI(p + 40, one)
      PokeI(p + 48, c2) : PokeI(p + 56, uv) : PokeI(p + 64, one)
      PokeI(p + 72, c0) : PokeI(p + 80, uv) : PokeI(p + 88, one)
      PokeI(p + 96, c2) : PokeI(p + 104, uv) : PokeI(p + 112, one)
      PokeI(p + 120, c3) : PokeI(p + 128, uv) : PokeI(p + 136, one)
      ProcedureReturn
    EndIf
  EndIf
  If dx = 0 And dy = 0
    ; nvcSolidQuad(x0, y0, x0 + 1, y0, x0 + 1, y0 + 1, x0, y0 + 1): triangles c0 c1 c2, c0 c2 c3
    c0 = nvcLinePosW(x0 * 2, y0 * 2) : c1 = nvcLinePosW(x0 * 2 + 2, y0 * 2)
    c2 = nvcLinePosW(x0 * 2 + 2, y0 * 2 + 2) : c3 = nvcLinePosW(x0 * 2, y0 * 2 + 2)
  ElseIf dx >= dy
    c0 = nvcLinePosW(x0 * 2, y0 * 2) : c1 = nvcLinePosW(x1 * 2, y1 * 2)
    c2 = nvcLinePosW(x1 * 2, y1 * 2 + 2) : c3 = nvcLinePosW(x0 * 2, y0 * 2 + 2)
  Else
    c0 = nvcLinePosW(x0 * 2, y0 * 2) : c1 = nvcLinePosW(x1 * 2, y1 * 2)
    c2 = nvcLinePosW(x1 * 2 + 2, y1 * 2) : c3 = nvcLinePosW(x0 * 2 + 2, y0 * 2)
  EndIf
  uv = (nvcWhiteU0 & $FFFFFFFF) | ((nvcWhiteV0 & $FFFFFFFF) << 32)
  one = #NEON_VK_CHROME_F_ONE | (#NEON_VK_CHROME_F_ONE << 32)
  PokeI(p, c0) : PokeI(p + 8, uv) : PokeI(p + 16, one)
  PokeI(p + 24, c1) : PokeI(p + 32, uv) : PokeI(p + 40, one)
  PokeI(p + 48, c2) : PokeI(p + 56, uv) : PokeI(p + 64, one)
  PokeI(p + 72, c0) : PokeI(p + 80, uv) : PokeI(p + 88, one)
  PokeI(p + 96, c2) : PokeI(p + 104, uv) : PokeI(p + 112, one)
  PokeI(p + 120, c3) : PokeI(p + 128, uv) : PokeI(p + 136, one)
EndProcedure

; Room for `quads` line quads; answers the first vertex index, or -1.
Procedure.i NeonVkChromeLinesReserve(quads.i)
  Define first.i
  If nvcInFrame = 0 Or nvcGridBatchActive <> 0 Or nvcBoxBatchActive <> 0 Or nvcPathKind <> #NVC_PATH_NONE
    ProcedureReturn -1
  EndIf
  ; Compare in quad units before multiplying. A large positive count can
  ; otherwise wrap its six-vertex extent into a negative or tiny value.
  If nvcVertices < 0 Or nvcVertices > nvcMaxVertexQuads * 6
    ProcedureReturn -1
  EndIf
  If quads < 1 Or nvcDrawCount >= nvcMaxQuads Or quads > (nvcMaxVertexQuads * 6 - nvcVertices) / 6
    ProcedureReturn -1
  EndIf
  If ((nvcMapped + nvcVertices * #NEON_VK_CHROME_VERTEX_BYTES) & 7) <> 0
    ProcedureReturn -1                              ; the 8-byte stores need an aligned start
  EndIf
  If nvcBudgetCan(0, 1, quads * 6) = 0 : ProcedureReturn -1 : EndIf
  nvcBudgetVertices(0, quads * 6)
  nvcClipXBits2(nvcPhysicalW) : nvcClipYBits2(nvcPhysicalH)      ; the tables, built here and not by a worker
  first = nvcVertices
  nvcVertices = nvcVertices + quads * 6
  ProcedureReturn first
EndProcedure

Procedure.i NeonVkChromeVertexAddress(index.i)
  ProcedureReturn nvcMapped + index * #NEON_VK_CHROME_VERTEX_BYTES
EndProcedure

; Neon colours are logical packed 0xAARRGGBB. The sampled fragment shader
; consumes float RGBA, independent of the attachment's BGRA byte layout.
Procedure nvcTint(colour.i, *push)
  PokeL(*push + 0, GraphicsF32ByteBits((colour >> 16) & $FF))
  PokeL(*push + 4, GraphicsF32ByteBits((colour >> 8) & $FF))
  PokeL(*push + 8, GraphicsF32ByteBits(colour & $FF))
  PokeL(*push + 12, GraphicsF32ByteBits((colour >> 24) & $FF))
EndProcedure

Procedure.i nvcDrawState(colour.i, setHandle.i, layout.i)
  Define sc.VkRect2D
  Define Dim push.l[4]
  Define faults.i
  If nvcBoxBatchActive <> 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  If nvcDrawCount >= nvcMaxQuads Or nvcVertices > nvcMaxVertexQuads * 6
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY)
  EndIf
  ; Keep the default full-target path unchanged. A placed viewport maps the
  ; logical scissor's two endpoints into the same physical rectangle.
  If nvcViewportX = 0 And nvcViewportY = 0 And nvcViewportW = nvcPhysicalW And nvcViewportH = nvcPhysicalH
    sc\offset\x = nvcClipX : sc\offset\y = nvcClipY
    sc\extent\width = nvcClipW : sc\extent\height = nvcClipH
  Else
    sc\offset\x = nvcViewportX + (nvcClipX * nvcViewportW + nvcPhysicalW / 2) / nvcPhysicalW
    sc\offset\y = nvcViewportY + (nvcClipY * nvcViewportH + nvcPhysicalH / 2) / nvcPhysicalH
    sc\extent\width = nvcViewportX + ((nvcClipX + nvcClipW) * nvcViewportW + nvcPhysicalW / 2) / nvcPhysicalW - sc\offset\x
    sc\extent\height = nvcViewportY + ((nvcClipY + nvcClipH) * nvcViewportH + nvcPhysicalH / 2) / nvcPhysicalH - sc\offset\y
  EndIf
  ; Faults and calls outside an active recording must never be hidden by
  ; previously cached success. A zero descriptor argument leaves the binding.
  faults=AnvilVkFaultCount()
  If faults<>nvcStateFaults Or nvcInFrame=0 : nvcDrawStateInvalidate() : EndIf
  If nvcStateScissorValid=0 Or sc\offset\x<>nvcStateScissor\offset\x Or sc\offset\y<>nvcStateScissor\offset\y Or sc\extent\width<>nvcStateScissor\extent\width Or sc\extent\height<>nvcStateScissor\extent\height
    vkCmdSetScissor(nvcCommand, 0, 1, @sc)
    nvcStateScissor\offset\x=sc\offset\x : nvcStateScissor\offset\y=sc\offset\y
    nvcStateScissor\extent\width=sc\extent\width : nvcStateScissor\extent\height=sc\extent\height
    nvcStateScissorValid=1
  EndIf
  If setHandle<>0 And (nvcStateSetValid=0 Or setHandle<>nvcStateSet Or layout<>nvcStateSetLayout)
    vkCmdBindDescriptorSets(nvcCommand, #VK_PIPELINE_BIND_POINT_GRAPHICS, layout, 0, 1, @setHandle, 0, 0)
    nvcStateSet=setHandle : nvcStateSetLayout=layout : nvcStateSetValid=1
  EndIf
  If nvcStateTintValid=0 Or colour<>nvcStateColour Or layout<>nvcStateTintLayout
    nvcTint(colour, @push[0])
    vkCmdPushConstants(nvcCommand, layout, #VK_SHADER_STAGE_FRAGMENT_BIT, 0, 16, @push[0])
    nvcStateColour=colour : nvcStateTintLayout=layout : nvcStateTintValid=1
  EndIf
  nvcStateFaults=AnvilVkFaultCount()
  If faults<>nvcStateFaults : nvcDrawStateInvalidate() : EndIf
  ProcedureReturn #NEON_VK_CHROME_OK
EndProcedure

Procedure.i nvcDrawSetRawWithInstances(first.i, count.i, colour.i, setHandle.i, layout.i, instances.i)
  Define rc.i
  rc = nvcDrawState(colour, setHandle, layout)
  If rc <> 0 : ProcedureReturn rc : EndIf
  vkCmdDraw(nvcCommand, count, instances, first, 0)
  nvcDrawCount = nvcDrawCount + 1
  ProcedureReturn #NEON_VK_CHROME_OK
EndProcedure

Procedure.i nvcDrawSetRaw(first.i, count.i, colour.i, setHandle.i)
  ProcedureReturn nvcDrawSetRawWithInstances(first, count, colour, setHandle, nvcPipelineLayout, 1)
EndProcedure

Procedure.i nvcDrawSet(first.i, count.i, colour.i, setHandle.i)
  Define rc.i
  If nvcBudgetCan(1, 1, 0) = 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY) : EndIf
  rc = nvcDrawSetRaw(first, count, colour, setHandle)
  If rc = 0 : nvcTexDraws = nvcTexDraws + 1 : EndIf
  ProcedureReturn rc
EndProcedure

Procedure.i nvcDraw(first.i, count.i, colour.i)
  Define rc.i
  If nvcBudgetCan(0, 1, 0) = 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY) : EndIf
  rc = nvcDrawSetRaw(first, count, colour, nvcDescriptorSet)
  If rc = 0 : nvcFlatDraws = nvcFlatDraws + 1 : EndIf
  ProcedureReturn rc
EndProcedure

; The Vulkan scissor bounds the native GPU transaction. Restrict one integer
; quad span to its emitted geometry while preserving the caller's clip.
Procedure.i nvcDrawQuads(first.i, count.i, colour.i, setHandle.i, textured.i)
  Define savedX.i, savedY.i, savedW.i, savedH.i, savedOn.i, rc.i
  Define left.i, top.i, right.i, bottom.i, clip.VkRect2D
  savedX = nvcClipX : savedY = nvcClipY : savedW = nvcClipW : savedH = nvcClipH : savedOn = nvcClipOn
  ; Scaled viewports have fractional pixel edges. Keep their original scissor.
  If nvcViewportW = nvcPhysicalW And nvcViewportH = nvcPhysicalH
    nvcLogicalClip(@clip)
    left = clip\offset\x : top = clip\offset\y
    right = left + clip\extent\width : bottom = top + clip\extent\height
    If nvcQuadLeft > left : left = nvcQuadLeft : EndIf
    If nvcQuadTop > top : top = nvcQuadTop : EndIf
    If nvcQuadRight < right : right = nvcQuadRight : EndIf
    If nvcQuadBottom < bottom : bottom = nvcQuadBottom : EndIf
    If right <= left Or bottom <= top
      NeonVkChromeScissorSet(0, 0, 0, 0)
    Else
      NeonVkChromeScissorSet(left, top, right - left, bottom - top)
    EndIf
  EndIf
  If textured <> 0
    rc = nvcDrawSet(first, count, colour, setHandle)
  Else
    rc = nvcDraw(first, count, colour)
  EndIf
  nvcClipX = savedX : nvcClipY = savedY : nvcClipW = savedW : nvcClipH = savedH : nvcClipOn = savedOn
  ProcedureReturn rc
EndProcedure

; FILLED TRIANGLES IN BULK (2026-10-14, for map areas: water, land, parks). A reserved quad is six
; vertices, so it holds two triangles: NeonVkChromeTriAt writes one triangle's three vertices (72 bytes)
; at p, corners in pixels, with the same white texel and clip-coordinate table as the line quads, and
; writes nothing else - any core may call it. Draw the range with NeonVkChromeLinesDraw as usual; an odd
; triangle count fills the last half-quad by writing the last triangle twice.
Procedure NeonVkChromeTriAt(p.i, x0.i, y0.i, x1.i, y1.i, x2.i, y2.i)
  Define uv.i, one.i
  uv = (nvcWhiteU0 & $FFFFFFFF) | ((nvcWhiteV0 & $FFFFFFFF) << 32)
  one = #NEON_VK_CHROME_F_ONE | (#NEON_VK_CHROME_F_ONE << 32)
  PokeI(p, nvcLinePosW(x0 * 2, y0 * 2)) : PokeI(p + 8, uv) : PokeI(p + 16, one)
  PokeI(p + 24, nvcLinePosW(x1 * 2, y1 * 2)) : PokeI(p + 32, uv) : PokeI(p + 40, one)
  PokeI(p + 48, nvcLinePosW(x2 * 2, y2 * 2)) : PokeI(p + 56, uv) : PokeI(p + 64, one)
EndProcedure

; The reserved run of line quads, drawn as one draw in colour.
Procedure.i NeonVkChromeLinesDraw(first.i, quads.i, colour.i)
  If nvcInFrame = 0 Or nvcGridBatchActive <> 0 Or nvcBoxBatchActive <> 0 Or nvcPathKind <> #NVC_PATH_NONE
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  If first < 0 Or quads < 0 Or first > nvcVertices
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  ; A bulk draw may select a subrange, but may not read beyond storage
  ; already reserved in this frame. Subtraction/division cannot wrap.
  If quads > (nvcVertices - first) / 6
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  If quads = 0
    ProcedureReturn #NEON_VK_CHROME_OK
  EndIf
  ProcedureReturn nvcDraw(first, quads * 6, colour)
EndProcedure

; Shared source-rectangle, destination-size and tint path for the legacy slot
; and every stable-ID atlas entry.
Procedure.i nvcSpriteRegion(x.i, y.i, sourceX.i, sourceY.i, sourceW.i, sourceH.i, drawW.i, drawH.i, colour.i, atlasX.i, atlasY.i, spriteW.i, spriteH.i)
  Define first.i
  Define u0.i, v0.i, u1.i, v1.i
  If nvcInFrame = 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  If sourceX < 0 Or sourceY < 0 Or sourceW < 1 Or sourceH < 1 Or drawW < 1 Or drawH < 1
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  If sourceX >= spriteW Or sourceY >= spriteH Or sourceW > spriteW - sourceX Or sourceH > spriteH - sourceY
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  If nvcGridBatchActive <> 0 Or nvcBoxBatchActive <> 0 Or nvcDrawCount >= nvcMaxQuads Or nvcVertices + 6 > nvcMaxVertexQuads * 6
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY)
  EndIf
  u0 = GraphicsF32RatioBits(atlasX + sourceX, nvcAtlasW) : u1 = GraphicsF32RatioBits(atlasX + sourceX + sourceW, nvcAtlasW)
  v0 = GraphicsF32RatioBits(atlasY + sourceY, nvcAtlasH) : v1 = GraphicsF32RatioBits(atlasY + sourceY + sourceH, nvcAtlasH)
  If nvcBudgetCan(1, 1, 6) = 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY) : EndIf
  nvcBudgetVertices(1, 6)
  first = nvcVertices
  nvcBoundedQuad(first, first, x, y, x + drawW, y + drawH, u0, v0, u1, v1)
  nvcVertices = nvcVertices + 6
  ProcedureReturn nvcDrawQuads(first, 6, colour, nvcDescriptorSet, 1)
EndProcedure

Procedure.i NeonVkChromeSprite(x.i, y.i, sourceX.i, sourceY.i, sourceW.i, sourceH.i, drawW.i, drawH.i, colour.i)
  If nvcLogoSource = 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  ProcedureReturn nvcSpriteRegion(x, y, sourceX, sourceY, sourceW, sourceH, drawW, drawH, colour, nvcLogoX, nvcLogoY, nvcLogoW, nvcLogoH)
EndProcedure

Procedure.i NeonVkChromeSpriteDraw(id.i, x.i, y.i, sourceX.i, sourceY.i, sourceW.i, sourceH.i, drawW.i, drawH.i, colour.i)
  If id < 1 Or id > #NVC_MULTI_SPRITE_MAX : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS) : EndIf
  If nvcSpriteSource[id] = 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  ProcedureReturn nvcSpriteRegion(x, y, sourceX, sourceY, sourceW, sourceH, drawW, drawH, colour, nvcSpriteX[id], nvcSpriteY[id], nvcSpriteW[id], nvcSpriteH[id])
EndProcedure

Procedure.i NeonVkChromeImageSpriteDrawId(id.i, x.i, y.i, sourceX.i, sourceY.i, sourceW.i, sourceH.i, drawW.i, drawH.i, colour.i)
  Define first.i, u0.i, u1.i, v0.i, v1.i, setHandle.i, imageW.i, imageH.i
  If id < 1 Or id > #NVC_MULTI_SPRITE_MAX : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS) : EndIf
  If id = 1
    setHandle = nvcImageSpriteSet : imageW = nvcImageSpriteW : imageH = nvcImageSpriteH
  Else
    setHandle = nvcImageSpriteSets[id] : imageW = nvcImageSpriteWidths[id] : imageH = nvcImageSpriteHeights[id]
  EndIf
  If nvcInFrame = 0 Or setHandle = 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  If sourceX < 0 Or sourceY < 0 Or sourceW < 1 Or sourceH < 1 Or drawW < 1 Or drawH < 1
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  If sourceX >= imageW Or sourceY >= imageH Or sourceW > imageW - sourceX Or sourceH > imageH - sourceY
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  If nvcGridBatchActive <> 0 Or nvcBoxBatchActive <> 0 Or nvcDrawCount >= nvcMaxQuads Or nvcVertices + 6 > nvcMaxVertexQuads * 6
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY)
  EndIf
  u0 = GraphicsF32RatioBits(sourceX, imageW) : u1 = GraphicsF32RatioBits(sourceX + sourceW, imageW)
  v0 = GraphicsF32RatioBits(sourceY, imageH) : v1 = GraphicsF32RatioBits(sourceY + sourceH, imageH)
  If nvcBudgetCan(1, 1, 6) = 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY) : EndIf
  nvcBudgetVertices(1, 6)
  first = nvcVertices
  nvcBoundedQuad(first, first, x, y, x + drawW, y + drawH, u0, v0, u1, v1)
  nvcVertices = nvcVertices + 6
  ProcedureReturn nvcDrawQuads(first, 6, colour, setHandle, 1)
EndProcedure

Procedure.i NeonVkChromeImageSpriteDraw(x.i, y.i, sourceX.i, sourceY.i, sourceW.i, sourceH.i, drawW.i, drawH.i, colour.i)
  ProcedureReturn NeonVkChromeImageSpriteDrawId(1, x, y, sourceX, sourceY, sourceW, sourceH, drawW, drawH, colour)
EndProcedure

; A whole picture across a rectangle of the frame with its left and right changed over, its top and bottom, or
; both: a mirror. The ends of the texture are handed to the quad the other way round, and nothing else differs
; from NeonVkChromeImageSpriteDrawId.
Procedure.i NeonVkChromeImageSpriteDrawFlippedId(id.i, x.i, y.i, drawW.i, drawH.i, flipX.i, flipY.i, colour.i)
  Define first.i, u0.i, u1.i, v0.i, v1.i, t.i, setHandle.i, imageW.i, imageH.i
  If id < 1 Or id > #NVC_MULTI_SPRITE_MAX : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS) : EndIf
  If id = 1
    setHandle = nvcImageSpriteSet : imageW = nvcImageSpriteW : imageH = nvcImageSpriteH
  Else
    setHandle = nvcImageSpriteSets[id] : imageW = nvcImageSpriteWidths[id] : imageH = nvcImageSpriteHeights[id]
  EndIf
  If nvcInFrame = 0 Or setHandle = 0 Or imageW < 1 Or imageH < 1
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  If drawW < 1 Or drawH < 1 Or (flipX <> 0 And flipX <> 1) Or (flipY <> 0 And flipY <> 1)
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  If nvcGridBatchActive <> 0 Or nvcBoxBatchActive <> 0 Or nvcDrawCount >= nvcMaxQuads Or nvcVertices + 6 > nvcMaxVertexQuads * 6
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY)
  EndIf
  u0 = GraphicsF32RatioBits(0, imageW) : u1 = GraphicsF32RatioBits(imageW, imageW)
  v0 = GraphicsF32RatioBits(0, imageH) : v1 = GraphicsF32RatioBits(imageH, imageH)
  If flipX : t = u0 : u0 = u1 : u1 = t : EndIf
  If flipY : t = v0 : v0 = v1 : v1 = t : EndIf
  If nvcBudgetCan(1, 1, 6) = 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY) : EndIf
  nvcBudgetVertices(1, 6)
  first = nvcVertices
  nvcBoundedQuad(first, first, x, y, x + drawW, y + drawH, u0, v0, u1, v1)
  nvcVertices = nvcVertices + 6
  ProcedureReturn nvcDrawQuads(first, 6, colour, setHandle, 1)
EndProcedure

XIncludeFile "Anvil/Graphics/Vulkan/neon_vk_sprite_geometry.pbi"

Procedure.i NeonVkChromeSpriteTransform(x.i, y.i, sourceX.i, sourceY.i, sourceW.i, sourceH.i, drawW.i, drawH.i, colour.i, angleQ16.i, cameraX.i, cameraY.i, zoomQ16.i, ignoreCamera.i)
  If nvcLogoSource = 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  ProcedureReturn nvcSpriteTransformRegion(x, y, sourceX, sourceY, sourceW, sourceH, drawW, drawH, colour, angleQ16, cameraX, cameraY, zoomQ16, ignoreCamera, nvcLogoX, nvcLogoY, nvcLogoW, nvcLogoH, nvcAtlasW, nvcAtlasH, nvcDescriptorSet, 0)
EndProcedure

Procedure.i NeonVkChromeSpriteDrawTransform(id.i, x.i, y.i, sourceX.i, sourceY.i, sourceW.i, sourceH.i, drawW.i, drawH.i, colour.i, angleQ16.i, cameraX.i, cameraY.i, zoomQ16.i, ignoreCamera.i)
  If id < 1 Or id > #NVC_MULTI_SPRITE_MAX : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS) : EndIf
  If nvcSpriteSource[id] = 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  ProcedureReturn nvcSpriteTransformRegion(x, y, sourceX, sourceY, sourceW, sourceH, drawW, drawH, colour, angleQ16, cameraX, cameraY, zoomQ16, ignoreCamera, nvcSpriteX[id], nvcSpriteY[id], nvcSpriteW[id], nvcSpriteH[id], nvcAtlasW, nvcAtlasH, nvcDescriptorSet, 0)
EndProcedure

Procedure.i NeonVkChromeImageSpriteDrawTransformId(id.i, x.i, y.i, sourceX.i, sourceY.i, sourceW.i, sourceH.i, drawW.i, drawH.i, colour.i, angleQ16.i, cameraX.i, cameraY.i, zoomQ16.i, ignoreCamera.i)
  Define setHandle.i, imageW.i, imageH.i
  If id < 1 Or id > #NVC_MULTI_SPRITE_MAX : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS) : EndIf
  If id = 1
    setHandle = nvcImageSpriteSet : imageW = nvcImageSpriteW : imageH = nvcImageSpriteH
  Else
    setHandle = nvcImageSpriteSets[id] : imageW = nvcImageSpriteWidths[id] : imageH = nvcImageSpriteHeights[id]
  EndIf
  If setHandle = 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  ProcedureReturn nvcSpriteTransformRegion(x, y, sourceX, sourceY, sourceW, sourceH, drawW, drawH, colour, angleQ16, cameraX, cameraY, zoomQ16, ignoreCamera, 0, 0, imageW, imageH, imageW, imageH, setHandle, 0)
EndProcedure

Procedure.i NeonVkChromeImageSpriteDrawTransform(x.i, y.i, sourceX.i, sourceY.i, sourceW.i, sourceH.i, drawW.i, drawH.i, colour.i, angleQ16.i, cameraX.i, cameraY.i, zoomQ16.i, ignoreCamera.i)
  ProcedureReturn NeonVkChromeImageSpriteDrawTransformId(1, x, y, sourceX, sourceY, sourceW, sourceH, drawW, drawH, colour, angleQ16, cameraX, cameraY, zoomQ16, ignoreCamera)
EndProcedure

XIncludeFile "Anvil/Graphics/Vulkan/neon_vk_sprite_batch.pbi"

; Preserve the original full-size, opaque RGB logo call.
Procedure.i NeonVkChromeLogo(x.i, y.i)
  ProcedureReturn NeonVkChromeSprite(x, y, 0, 0, nvcLogoW, nvcLogoH, nvcLogoW, nvcLogoH, Neon_RGB(255, 255, 255))
EndProcedure

Procedure.i NeonVkChromeBox(x.i, y.i, w.i, h.i, colour.i)
  Define first.i, right.i, bottom.i
  Define clip.VkRect2D
  If nvcInFrame = 0 Or nvcGridBatchActive <> 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  If w <= 0 Or h <= 0 : ProcedureReturn #NEON_VK_CHROME_OK : EndIf
  If Neon_A(colour) = 0 Or nvcLogicalVisible(x, y, w, h) = 0
    nvcClipped = nvcClipped + 1 : ProcedureReturn #NEON_VK_CHROME_OK
  EndIf
  nvcLogicalClip(@clip)
  right = clip\offset\x + clip\extent\width : bottom = clip\offset\y + clip\extent\height
  If x <= 0 Or w <= $7FFFFFFFFFFFFFFF - x
    If x + w < right : right = x + w : EndIf
  EndIf
  If y <= 0 Or h <= $7FFFFFFFFFFFFFFF - y
    If y + h < bottom : bottom = y + h : EndIf
  EndIf
  If x < clip\offset\x : x = clip\offset\x : EndIf
  If y < clip\offset\y : y = clip\offset\y : EndIf
  w = right - x : h = bottom - y
  If nvcBudgetCan(0, 1, 6) = 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY) : EndIf
  ; Reserve one draw for either this box or the complete active box span.
  If nvcDrawCount >= nvcMaxQuads Or nvcVertices + 6 > nvcMaxVertexQuads * 6
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY)
  EndIf
  If nvcBoxBatchActive <> 0
    If nvcBoxBatchCount = 0
      nvcBoxBatchFirst = nvcVertices : nvcBoxBatchColour = colour
      nvcBoxBatchClipX = nvcClipX : nvcBoxBatchClipY = nvcClipY
      nvcBoxBatchClipW = nvcClipW : nvcBoxBatchClipH = nvcClipH
    ElseIf colour <> nvcBoxBatchColour Or nvcClipX <> nvcBoxBatchClipX Or nvcClipY <> nvcBoxBatchClipY Or nvcClipW <> nvcBoxBatchClipW Or nvcClipH <> nvcBoxBatchClipH
      ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
    EndIf
    nvcBudgetVertices(0, 6) : nvcBoxes = nvcBoxes + 1
    nvcBoundedQuad(nvcVertices, nvcBoxBatchFirst, x, y, x + w, y + h, nvcWhiteU0, nvcWhiteV0, nvcWhiteU1, nvcWhiteV1)
    nvcVertices = nvcVertices + 6 : nvcBoxBatchCount = nvcBoxBatchCount + 6
    ProcedureReturn #NEON_VK_CHROME_OK
  EndIf
  nvcBudgetVertices(0, 6) : nvcBoxes = nvcBoxes + 1
  first = nvcVertices
  ; Boxes sample only Neon's dedicated opaque-white atlas texel.
  nvcBoundedQuad(first, first, x, y, x + w, y + h, nvcWhiteU0, nvcWhiteV0, nvcWhiteU1, nvcWhiteV1)
  nvcVertices = nvcVertices + 6
  ProcedureReturn nvcDrawQuads(first, 6, colour, 0, 0)
EndProcedure

; The table stores entry + 1, so zero remains an unambiguous empty marker.
; Identity checks use the full generation; the masked generation below only
; selects a starting bucket and collisions are resolved by bounded probing.
Procedure.i nvcTTCacheBucket(slot.i, generation.i, pixelHeight.i, glyph.i)
  ProcedureReturn (((slot & 1023) * 7) + ((generation & 1023) * 29) + ((pixelHeight & 1023) * 17) + ((glyph & 1023) * 131)) & (#NVC_TT_INDEX_SIZE - 1)
EndProcedure

Procedure.i nvcTTCacheFind(slot.i, generation.i, pixelHeight.i, glyph.i)
  Define bucket.i, probe.i, entry.i
  bucket = nvcTTCacheBucket(slot, generation, pixelHeight, glyph)
  For probe = 0 To #NVC_TT_INDEX_SIZE - 1
    entry = nvcTTIndex[bucket] - 1
    If entry < 0 : ProcedureReturn -1 : EndIf
    If entry >= nvcTTCount : ProcedureReturn -1 : EndIf
    If nvcTTSlot[entry] = slot And nvcTTGen[entry] = generation And nvcTTHeight[entry] = pixelHeight And nvcTTGlyph[entry] = glyph
      ProcedureReturn entry
    EndIf
    bucket = (bucket + 1) & (#NVC_TT_INDEX_SIZE - 1)
  Next
  ProcedureReturn -1
EndProcedure

Procedure.i nvcTTCacheVacant(slot.i, generation.i, pixelHeight.i, glyph.i)
  Define bucket.i, probe.i
  bucket = nvcTTCacheBucket(slot, generation, pixelHeight, glyph)
  For probe = 0 To #NVC_TT_INDEX_SIZE - 1
    If nvcTTIndex[bucket] = 0 : ProcedureReturn bucket : EndIf
    bucket = (bucket + 1) & (#NVC_TT_INDEX_SIZE - 1)
  Next
  ProcedureReturn -1
EndProcedure

Procedure.i nvcTTFixed16Floor(value.i)
  If value >= 0 : ProcedureReturn value >> 16 : EndIf
  ProcedureReturn 0 - (((0 - value) + $FFFF) >> 16)
EndProcedure

Procedure nvcTTDirtyRectMark(x.i, y.i, width.i, height.i)
  If nvcTTDirtyRectValid = 0
    nvcTTDirtyLeft = x : nvcTTDirtyTop = y
    nvcTTDirtyRight = x + width : nvcTTDirtyBottom = y + height
    nvcTTDirtyRectValid = 1
  Else
    If x < nvcTTDirtyLeft : nvcTTDirtyLeft = x : EndIf
    If y < nvcTTDirtyTop : nvcTTDirtyTop = y : EndIf
    If x + width > nvcTTDirtyRight : nvcTTDirtyRight = x + width : EndIf
    If y + height > nvcTTDirtyBottom : nvcTTDirtyBottom = y + height : EndIf
  EndIf
EndProcedure

Procedure nvcTTUploadCommitted()
  nvcTTDirty = 0 : nvcTTForceFull = 0 : nvcTTDirtyRectValid = 0
  nvcTTDirtyLeft = 0 : nvcTTDirtyTop = 0
  nvcTTDirtyRight = 0 : nvcTTDirtyBottom = 0
EndProcedure

Procedure.i nvcTTCacheClear()
  nvcTTCacheEpoch = nvcTTCacheEpoch + 1
  Define x.i, y.i, p.i
  If nvcInFrame <> 0 Or nvcFrameAbortable <> 0 Or nvcFramePending <> 0 Or nvcAtlasUploadMapped = 0 : ProcedureReturn 0 : EndIf
  For y = 0 To nvcTTLimitY - 1
    p = nvcAtlasUploadMapped + #NEON_VK_CHROME_ATLAS_PAD + (y * nvcAtlasW + 32) * 4
    For x = 32 To nvcAtlasW - 1
      PokeL(p, 0) : p + 4
    Next
  Next
  nvcTTCount = 0 : nvcTTNextX = 32 : nvcTTNextY = 1 : nvcTTRowH = 0
  For x = 0 To #NVC_TT_INDEX_SIZE - 1 : nvcTTIndex[x] = 0 : Next
  nvcTTDirty = 1 : nvcTTForceFull = 1 : nvcTTDirtyRectValid = 0
  ProcedureReturn 1
EndProcedure

Procedure.i nvcTTAddGlyph(slot.i, generation.i, pixelHeight.i, glyph.i)
  Define width.i, height.i, stride.i, bearingX.i, bearingY.i, advance.i
  Define paddedW.i, paddedH.i, x.i, y.i, shelfHeight.i, copyRow.i, col.i, entry.i, p.i, bucket.i
  If nvcTTCount >= #NEON_VK_CHROME_TT_CACHE_MAX : ProcedureReturn -1 : EndIf
  bucket = nvcTTCacheVacant(slot, generation, pixelHeight, glyph)
  If bucket < 0 : ProcedureReturn -1 : EndIf
  If glyph=#ANVIL_TTC_CONTROL_GLYPH
    If AnvilTrueTypeUnitsPerEm()<1 : ProcedureReturn -1 : EndIf
    width=AnvilTrueTypeControlWidth(pixelHeight)
    height=AnvilTrueTypeControlHeight(pixelHeight) : stride=width
    bearingX=0 : bearingY=(AnvilTrueTypeAscender()*pixelHeight)/AnvilTrueTypeUnitsPerEm()
    advance=AnvilTrueTypeControlAdvance(pixelHeight)
    If AnvilTrueTypeControlRaster(pixelHeight,@nvcTTCoverage[0],#NEON_VK_CHROME_TT_COVERAGE)=0 : ProcedureReturn -1 : EndIf
  Else
    If AnvilTrueTypeRasterizeGlyph(glyph, pixelHeight, @nvcTTCoverage[0], #NEON_VK_CHROME_TT_COVERAGE, @width, @height, @stride, @bearingX, @bearingY, @advance) = 0
      ProcedureReturn -1
    EndIf
  EndIf
  If width < 0 Or height < 0 Or stride < width Or stride * height > #NEON_VK_CHROME_TT_COVERAGE
    ProcedureReturn -1
  EndIf
  x = nvcTTNextX : y = nvcTTNextY : shelfHeight = nvcTTRowH
  paddedW = width + 2 : paddedH = height + 2
  If paddedW > nvcAtlasW - 32 Or paddedH > nvcTTLimitY - 1 : ProcedureReturn -1 : EndIf
  If x + paddedW > nvcAtlasW
    x = 32 : y = y + shelfHeight : shelfHeight = 0
  EndIf
  If y + paddedH > nvcTTLimitY : ProcedureReturn -1 : EndIf
  If width > 0 And height > 0
    For copyRow = 0 To height - 1
      For col = 0 To width - 1
        p = nvcAtlasUploadMapped + #NEON_VK_CHROME_ATLAS_PAD + (((y + 1 + copyRow) * nvcAtlasW + x + 1 + col) * 4)
        PokeL(p, $00FFFFFF | ((PeekA(@nvcTTCoverage[copyRow * stride + col]) & $FF) << 24))
      Next
    Next
  EndIf
  entry = nvcTTCount
  nvcTTSlot[entry] = slot : nvcTTGen[entry] = generation
  nvcTTHeight[entry] = pixelHeight : nvcTTGlyph[entry] = glyph
  If width > 0 And height > 0
    nvcTTX[entry] = x + 1 : nvcTTY[entry] = y + 1
  Else
    nvcTTX[entry] = 0 : nvcTTY[entry] = 0
  EndIf
  nvcTTW[entry] = width : nvcTTH[entry] = height
  nvcTTBearingX[entry] = bearingX : nvcTTBearingY[entry] = bearingY : nvcTTAdvance[entry] = advance
  nvcTTIndex[bucket] = entry + 1
  nvcTTCount = nvcTTCount + 1
  nvcTTNextX = x + paddedW
  nvcTTNextY = y
  If height + 2 > shelfHeight : shelfHeight = height + 2 : EndIf
  nvcTTRowH = shelfHeight
  nvcTTDirtyRectMark(x, y, paddedW, paddedH)
  nvcTTDirty = 1 : nvcTTCacheMisses + 1
  ProcedureReturn entry
EndProcedure

; Measure the printable console alphabet from the rasterizer's actual bitmap
; bounds before choosing terminal geometry. No cell may rescale a glyph: the
; width covers both advance and overhang when the advance is centered.
Procedure.i NeonVkChromeGridMeasure(pixelHeight.i, widthOut.i, heightOut.i, baselineOut.i)
  Define slot.i, generation.i, units.i, ascent.i, descent.i, gap.i
  Define cp.i, glyph.i, width.i, height.i, stride.i, bearingX.i, bearingY.i, advance.i
  Define needW.i, right.i, maxW.i, above.i, below.i, baseline.i, cellH.i
  If widthOut = 0 Or heightOut = 0 Or baselineOut = 0 Or pixelHeight < 1 Or pixelHeight > 512
    ProcedureReturn 0
  EndIf
  slot = AnvilTrueTypeSlotSelected()
  If slot < 0 Or AnvilTrueTypeSlotParserBound() = 0 : ProcedureReturn 0 : EndIf
  generation = AnvilTrueTypeSlotGeneration(slot)
  If slot = nvcGridMetricSlot And generation = nvcGridMetricGeneration And pixelHeight = nvcGridMetricPixels
    PokeI(widthOut, nvcGridMetricW) : PokeI(heightOut, nvcGridMetricH) : PokeI(baselineOut, nvcGridMetricBaseline)
    ProcedureReturn 1
  EndIf
  units = AnvilTrueTypeUnitsPerEm()
  If units < 1 : ProcedureReturn 0 : EndIf
  ascent = (AnvilTrueTypeAscender() * pixelHeight + units - 1) / units
  descent = (0 - AnvilTrueTypeDescender() * pixelHeight + units - 1) / units
  gap = (AnvilTrueTypeLineGap() * pixelHeight + units - 1) / units
  If ascent < 0 : ascent = 0 : EndIf
  If descent < 0 : descent = 0 : EndIf
  If gap < 0 : gap = 0 : EndIf
  maxW = 1 : above = 0 : below = 0
  For cp = 32 To 126
    glyph = AnvilTrueTypeGlyphForCodepoint(cp)
    If glyph < 0 Or glyph >= AnvilTrueTypeGlyphCount() : ProcedureReturn 0 : EndIf
    If AnvilTrueTypeRasterizeGlyph(glyph, pixelHeight, @nvcTTCoverage[0], #NEON_VK_CHROME_TT_COVERAGE, @width, @height, @stride, @bearingX, @bearingY, @advance) = 0
      ProcedureReturn 0
    EndIf
    needW = advance
    If bearingX < 0 And advance - 2 * bearingX > needW : needW = advance - 2 * bearingX : EndIf
    right = bearingX + width
    If right > advance And 2 * right - advance > needW : needW = 2 * right - advance : EndIf
    If needW > maxW : maxW = needW : EndIf
    If bearingY > above : above = bearingY : EndIf
    If height - bearingY > below : below = height - bearingY : EndIf
  Next
  baseline = ascent
  If above > baseline : baseline = above : EndIf
  baseline = baseline + 1
  If descent > below : below = descent : EndIf
  cellH = baseline + below + gap + 1
  nvcGridMetricSlot = slot : nvcGridMetricGeneration = generation : nvcGridMetricPixels = pixelHeight
  nvcGridMetricW = maxW + 2 : nvcGridMetricH = cellH : nvcGridMetricBaseline = baseline
  PokeI(widthOut, nvcGridMetricW) : PokeI(heightOut, nvcGridMetricH) : PokeI(baselineOut, baseline)
  ProcedureReturn 1
EndProcedure

; Warm complete UTF-8 runs before Begin. The cache key includes slot generation
; and pixel height; a miss is rasterized once and uploaded as one full-atlas
; transaction before any frame can reference the new UVs.
Procedure.i NeonVkChromeWarmTrueTypeTextControls(pixelHeight.i, *s,controlMode.i)
  If controlMode<0 Or controlMode>2 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS) : EndIf
  Define length.i, decoded.i, i.i, slot.i, generation.i, glyph.i, entry.i
  If nvcReady = 0 Or nvcInFrame <> 0 Or nvcFrameAbortable <> 0 Or nvcFramePending <> 0 Or *s = 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  slot = AnvilTrueTypeSlotSelected()
  If slot < 0 Or AnvilTrueTypeSlotParserBound() = 0 Or pixelHeight < 1 Or pixelHeight > 512
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  While length < 4096 And PeekA(*s + length) <> 0 : length + 1 : Wend
  If length >= 4096 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY) : EndIf
  decoded = AnvilTrueTypeDecodeUtf8Controls(*s, length, @nvcTTDecoded[0], #NEON_VK_CHROME_TT_CACHE_MAX * 8,controlMode)
  If decoded < 0 Or decoded > #NEON_VK_CHROME_TT_CACHE_MAX * 8
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ATLAS)
  EndIf
  If length > 0 And decoded = 0 And controlMode<>#ANVIL_TTC_CONTROLS_HIDE : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ATLAS) : EndIf
  generation = AnvilTrueTypeSlotGeneration(slot)
  For i = 0 To decoded - 1
    glyph = nvcTTDecoded[i]
    entry = nvcTTCacheFind(slot, generation, pixelHeight, glyph)
    If entry >= 0
      nvcTTCacheHits + 1
    Else
      entry = nvcTTAddGlyph(slot, generation, pixelHeight, glyph)
      If entry < 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY) : EndIf
    EndIf
  Next
  If nvcTTDirty <> 0
    If nvcAtlasUploadWarm(1) <> #VK_SUCCESS : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_VULKAN) : EndIf
    nvcTTUploadCommitted()
  EndIf
  ProcedureReturn decoded
EndProcedure

; Are all the letters of this text in the atlas already, with nothing waiting to go there? It makes none and uploads
; none, so it may be asked while the graphics unit reads the atlas. The face is the one that is selected.
Procedure.i NeonVkChromeTextIsWarm(pixelHeight.i, *s, controlMode.i)
  Define length.i, decoded.i, i.i, slot.i, generation.i
  If nvcReady = 0 Or nvcInFrame <> 0 Or nvcTTDirty <> 0 Or *s = 0 Or controlMode < 0 Or controlMode > 2 : ProcedureReturn 0 : EndIf
  slot = AnvilTrueTypeSlotSelected()
  If slot < 0 Or AnvilTrueTypeSlotParserBound() = 0 Or pixelHeight < 1 Or pixelHeight > 512 : ProcedureReturn 0 : EndIf
  While length < 4096 And PeekA(*s + length) <> 0 : length + 1 : Wend
  If length < 1 Or length >= 4096 : ProcedureReturn 0 : EndIf
  decoded = AnvilTrueTypeDecodeUtf8Controls(*s, length, @nvcTTDecoded[0], #NEON_VK_CHROME_TT_CACHE_MAX * 8, controlMode)
  If decoded < 1 Or decoded > #NEON_VK_CHROME_TT_CACHE_MAX * 8 : ProcedureReturn 0 : EndIf
  generation = AnvilTrueTypeSlotGeneration(slot)
  For i = 0 To decoded - 1
    If nvcTTCacheFind(slot, generation, pixelHeight, nvcTTDecoded[i]) < 0 : ProcedureReturn 0 : EndIf
  Next
  ProcedureReturn 1
EndProcedure

Procedure.i NeonVkChromeWarmTrueTypeText(pixelHeight.i, *s)
  ProcedureReturn NeonVkChromeWarmTrueTypeTextControls(pixelHeight,*s,0)
EndProcedure

; Admit a deduplicated grid's glyph IDs before a render pass. The owner may
; build this list from the shared console grid, then append cached cells in
; the frame. The single upload here keeps atlas mutations outside the pass.
Procedure.i NeonVkChromeGridWarm(*glyphs, count.i, pixelHeight.i)
  Define i.i
  Define glyph.i
  Define slot.i
  Define generation.i
  Define entry.i
  If nvcReady = 0 Or nvcInFrame <> 0 Or nvcFrameAbortable <> 0 Or nvcFramePending <> 0 Or nvcGridBatchActive <> 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  If count < 0 Or count > #NEON_VK_CHROME_TT_CACHE_MAX Or pixelHeight < 1 Or pixelHeight > 512
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  If count > 0 And *glyphs = 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS) : EndIf
  slot = AnvilTrueTypeSlotSelected()
  If slot < 0 Or AnvilTrueTypeSlotParserBound() = 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  generation = AnvilTrueTypeSlotGeneration(slot)
  For i = 0 To count - 1
    ; Console owners publish packed 32-bit glyph IDs in a `.l` array; `.i`
    ; is 64-bit in this compiler and would step beyond each element.
    glyph = PeekL(*glyphs + (i * 4))
    If glyph < 0 Or glyph >= AnvilTrueTypeGlyphCount()
      ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
    EndIf
    entry = nvcTTCacheFind(slot, generation, pixelHeight, glyph)
    If entry < 0
      entry = nvcTTAddGlyph(slot, generation, pixelHeight, glyph)
      If entry < 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY) : EndIf
    Else
      nvcTTCacheHits + 1
    EndIf
  Next
  If nvcTTDirty <> 0
    If nvcAtlasUploadWarm(1) <> #VK_SUCCESS : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_VULKAN) : EndIf
    nvcTTUploadCommitted()
  EndIf
  ProcedureReturn count
EndProcedure

; Begin a consecutive grid-text batch inside an active frame. A batch records
; no color until flush, so callers can traverse the grid once per ink color
; and keep each color in one contiguous vertex range / Vulkan draw.
Procedure.i NeonVkChromeGridBatchBegin()
  Define slot.i
  If nvcReady = 0 Or nvcInFrame = 0 Or nvcMapped = 0 Or nvcGridBatchActive <> 0 Or nvcBoxBatchActive <> 0 Or nvcTTDirty <> 0 Or nvcPathKind <> #NVC_PATH_NONE
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  slot = AnvilTrueTypeSlotSelected()
  If slot < 0 Or AnvilTrueTypeSlotParserBound() = 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  nvcGridBatchSlot = slot
  nvcGridBatchGeneration = AnvilTrueTypeSlotGeneration(slot)
  nvcGridBatchFirst = nvcVertices
  nvcGridBatchActive = 1
  ProcedureReturn #NEON_VK_CHROME_OK
EndProcedure

; Reserve the complete grid before the first append. `neededQuads` is a
; conservative count (including bounded UI quads); a refusal leaves both the
; vertex cursor and draw cursor unchanged, so callers cannot submit half a grid.
Procedure.i NeonVkChromeGridBatchReserve(neededQuads.i, drawSegments.i)
  If nvcInFrame = 0 Or nvcGridBatchActive = 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  If neededQuads < 0 Or neededQuads > #NEON_VK_CHROME_MAX_VERTEX_QUADS Or drawSegments < 0 Or drawSegments > 2
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  If nvcVertices > (nvcMaxVertexQuads - neededQuads) * 6 Or nvcDrawCount > nvcMaxQuads - drawSegments
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY)
  EndIf
  If nvcBudgetCan(1, drawSegments, neededQuads * 6) = 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY) : EndIf
  ProcedureReturn #NEON_VK_CHROME_OK
EndProcedure

; Append a previously warmed glyph inside its fixed cell. Preserve the full
; atlas rectangle and the font's vertical baseline. Fit wide bitmap bounds
; horizontally without also shrinking their cap height.
; The cache key is checked exactly; a miss during a render pass fails before
; touching the vertex buffer because raster/upload is pre-frame work.
Procedure.i nvcGridGlyphAppend(glyph.i, pixelHeight.i, cellX.i, cellY.i, cellW.i, cellH.i, nativeSize.i)
  Define slot.i
  Define entry.i
  Define units.i
  Define ascent.i
  Define lineHeight.i
  Define baseline.i
  Define glyphLeft.i
  Define glyphTop.i
  Define glyphRight.i
  Define glyphBottom.i
  Define cellRight.i
  Define cellBottom.i
  Define glyphW.i
  Define glyphH.i
  Define u0.i, v0.i, u1.i, v1.i
  If nvcReady = 0 Or nvcInFrame = 0 Or nvcMapped = 0 Or nvcGridBatchActive = 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  If pixelHeight < 1 Or pixelHeight > 512 Or cellW < 1 Or cellH < 1 Or glyph < 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  slot = AnvilTrueTypeSlotSelected()
  If slot <> nvcGridBatchSlot
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  If AnvilTrueTypeSlotParserBound() = 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  If AnvilTrueTypeSlotGeneration(slot) <> nvcGridBatchGeneration
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  entry = nvcTTCacheFind(slot, nvcGridBatchGeneration, pixelHeight, glyph)
  If entry < 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ATLAS) : EndIf
  If nvcTTW[entry] = 0 Or nvcTTH[entry] = 0 : ProcedureReturn #NEON_VK_CHROME_OK : EndIf
  If nvcVertices > (nvcMaxVertexQuads * 6) - 6
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY)
  EndIf
  units = AnvilTrueTypeUnitsPerEm()
  If units < 1 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ATLAS) : EndIf
  ascent = (AnvilTrueTypeAscender() * pixelHeight) / units
  lineHeight = ((AnvilTrueTypeAscender() - AnvilTrueTypeDescender()) * pixelHeight) / units
  If nativeSize <> 0
    If slot <> nvcGridMetricSlot Or nvcGridBatchGeneration <> nvcGridMetricGeneration Or pixelHeight <> nvcGridMetricPixels Or cellW <> nvcGridMetricW Or cellH <> nvcGridMetricH
      ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
    EndIf
    baseline = cellY + nvcGridMetricBaseline
  Else
    baseline = cellY + ((cellH - lineHeight) / 2) + ascent
  EndIf
  glyphLeft = cellX + ((cellW - nvcTTAdvance[entry]) / 2) + nvcTTBearingX[entry]
  glyphTop = baseline - nvcTTBearingY[entry]
  glyphW = nvcTTW[entry] : glyphH = nvcTTH[entry]
  cellRight = cellX + cellW : cellBottom = cellY + cellH
  If nativeSize <> 0
    ; The grid was measured from real raster bounds. A mismatch is an error,
    ; never an invitation to stretch, squeeze or clip a TrueType bitmap.
    If glyphLeft < cellX Or glyphLeft + glyphW > cellRight Or glyphTop < cellY Or glyphTop + glyphH > cellBottom
      ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
    EndIf
  Else
    If glyphW > cellW
      glyphW = cellW : glyphLeft = cellX
    Else
      If glyphLeft < cellX : glyphLeft = cellX : EndIf
      If glyphLeft + glyphW > cellRight : glyphLeft = cellRight - glyphW : EndIf
    EndIf
    If glyphH > cellH : glyphH = cellH : EndIf
    If glyphTop < cellY : glyphTop = cellY : EndIf
    If glyphTop + glyphH > cellBottom : glyphTop = cellBottom - glyphH : EndIf
  EndIf
  glyphRight = glyphLeft + glyphW : glyphBottom = glyphTop + glyphH
  u0 = GraphicsF32RatioBits(nvcTTX[entry], nvcAtlasW)
  v0 = GraphicsF32RatioBits(nvcTTY[entry], nvcAtlasH)
  u1 = GraphicsF32RatioBits(nvcTTX[entry] + nvcTTW[entry], nvcAtlasW)
  v1 = GraphicsF32RatioBits(nvcTTY[entry] + nvcTTH[entry], nvcAtlasH)
  If nvcDrawCount >= nvcMaxQuads Or nvcBudgetCan(1, 1, 6) = 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY) : EndIf
  nvcTexGlyphs = nvcTexGlyphs + 1
  nvcBudgetVertices(1, 6)
  nvcBoundedQuad(nvcVertices, nvcGridBatchFirst, glyphLeft, glyphTop, glyphRight, glyphBottom, u0, v0, u1, v1)
  nvcVertices = nvcVertices + 6
  ProcedureReturn #NEON_VK_CHROME_OK
EndProcedure

Procedure.i NeonVkChromeGridGlyphAppend(glyph.i, pixelHeight.i, cellX.i, cellY.i, cellW.i, cellH.i)
  ProcedureReturn nvcGridGlyphAppend(glyph, pixelHeight, cellX, cellY, cellW, cellH, 0)
EndProcedure

Procedure.i NeonVkChromeGridGlyphAppendNative(glyph.i, pixelHeight.i, cellX.i, cellY.i, cellW.i, cellH.i)
  ProcedureReturn nvcGridGlyphAppend(glyph, pixelHeight, cellX, cellY, cellW, cellH, 1)
EndProcedure

; Append at the font layout engine's actual 16.16 pen position. The atlas
; bitmap and its bearings are used unchanged; there is no fixed-width cell
; and no per-glyph rounding of the advance before the next glyph is placed.
Procedure.i NeonVkChromeGridGlyphAppendPositioned(glyph.i, pixelHeight.i, penXFixed.i, baselineY.i, placementYFixed.i)
  Define slot.i, entry.i, left.i, top.i, u0.i, v0.i, u1.i, v1.i
  If nvcReady = 0 Or nvcInFrame = 0 Or nvcMapped = 0 Or nvcGridBatchActive = 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  If pixelHeight < 1 Or pixelHeight > 512 Or glyph < 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  slot = AnvilTrueTypeSlotSelected()
  If slot <> nvcGridBatchSlot Or AnvilTrueTypeSlotParserBound() = 0 Or AnvilTrueTypeSlotGeneration(slot) <> nvcGridBatchGeneration
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  entry = nvcTTCacheFind(slot, nvcGridBatchGeneration, pixelHeight, glyph)
  If entry < 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ATLAS) : EndIf
  If nvcTTW[entry] = 0 Or nvcTTH[entry] = 0 : ProcedureReturn #NEON_VK_CHROME_OK : EndIf
  If nvcVertices > (nvcMaxVertexQuads * 6) - 6
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY)
  EndIf
  left = nvcTTFixed16Floor(penXFixed) + nvcTTBearingX[entry]
  top = baselineY - nvcTTFixed16Floor(placementYFixed) - nvcTTBearingY[entry]
  u0 = GraphicsF32RatioBits(nvcTTX[entry], nvcAtlasW)
  v0 = GraphicsF32RatioBits(nvcTTY[entry], nvcAtlasH)
  u1 = GraphicsF32RatioBits(nvcTTX[entry] + nvcTTW[entry], nvcAtlasW)
  v1 = GraphicsF32RatioBits(nvcTTY[entry] + nvcTTH[entry], nvcAtlasH)
  If nvcDrawCount >= nvcMaxQuads Or nvcBudgetCan(1, 1, 6) = 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY) : EndIf
  nvcTexGlyphs = nvcTexGlyphs + 1
  nvcBudgetVertices(1, 6)
  nvcBoundedQuad(nvcVertices, nvcGridBatchFirst, left, top, left + nvcTTW[entry], top + nvcTTH[entry], u0, v0, u1, v1)
  nvcVertices = nvcVertices + 6
  ProcedureReturn #NEON_VK_CHROME_OK
EndProcedure

Procedure.i NeonVkChromeGridBaseline()
  ProcedureReturn nvcGridMetricBaseline
EndProcedure

; Flush only the vertices appended since the last flush, then advance the
; segment boundary. Empty style passes consume no Vulkan draw record.
Procedure.i NeonVkChromeGridBatchFlush(colour.i)
  Define count.i
  Define rc.i
  If nvcInFrame = 0 Or nvcGridBatchActive = 0 Or nvcGridBatchFirst > nvcVertices
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  count = nvcVertices - nvcGridBatchFirst
  If count = 0 : ProcedureReturn #NEON_VK_CHROME_OK : EndIf
  If (count % 6) <> 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  rc = nvcDrawQuads(nvcGridBatchFirst, count, colour, nvcDescriptorSet, 1)
  If rc = #NEON_VK_CHROME_OK : nvcGridBatchFirst = nvcVertices : EndIf
  ProcedureReturn rc
EndProcedure

Procedure.i NeonVkChromeGridBatchEnd()
  If nvcInFrame = 0 Or nvcGridBatchActive = 0 Or nvcGridBatchFirst <> nvcVertices
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  nvcGridBatchActive = 0 : nvcGridBatchFirst = nvcVertices
  nvcGridBatchSlot = -1 : nvcGridBatchGeneration = 0
  ProcedureReturn #NEON_VK_CHROME_OK
EndProcedure

Procedure.i NeonVkChromeVertexQuadCapacity()
  ProcedureReturn nvcMaxVertexQuads
EndProcedure

Procedure.i NeonVkChromeTrueTypeSize(pixelHeight.i)
  If pixelHeight < 1 Or pixelHeight > 512
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  nvcTTFontPixels = pixelHeight
  ProcedureReturn #NEON_VK_CHROME_OK
EndProcedure

; Optional per-Neon-face pixel-height override for the regular Neon_Text
; callback. Zero restores a live Neon_LineHeight(font) lookup, which tracks
; face scaling such as the touch keyboard. Direct TrueType callers continue
; to use NeonVkChromeTrueTypeSize/NeonVkChromeTrueTypeText unchanged.
Procedure.i NeonVkChromeFontHeightSet(font.i, pixelHeight.i)
  If font < 0 Or font > 3 Or pixelHeight < 0 Or pixelHeight > 512
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  nvcTTFontHeight[font] = pixelHeight
  ProcedureReturn #NEON_VK_CHROME_OK
EndProcedure

; Activate prepared font CPU state. Glyph/layout cache keys include slot,
; generation and height, so changing the loaded face does not rewrite the
; resident atlas or any already recorded GPU geometry. Warm every face/run
; before Begin; a dirty atlas may never be selected around inside a frame.
; Metrics may also be selected before Chrome creation, as the font port did.
Procedure.i NeonVkChromeFontSelect(slot.i,generation.i,font.i,pixelHeight.i)
  If slot<0 Or slot>=#ANVIL_TTS_MAX_SLOTS Or generation<1 Or font<0 Or font>3 Or pixelHeight<1 Or pixelHeight>512
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  If AnvilTrueTypeSlotBytes(slot)<1 Or AnvilTrueTypeSlotGeneration(slot)<>generation
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  If nvcInFrame<>0 And nvcTTDirty<>0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  If AnvilTrueTypeSlotSelected()<>slot Or AnvilTrueTypeSlotParserBound()=0
    If AnvilTrueTypeSlotSelect(slot)=0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  EndIf
  If AnvilTrueTypeSlotParserBound()=0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  nvcTTFontHeight[font]=pixelHeight
  ProcedureReturn #NEON_VK_CHROME_OK
EndProcedure


; Resolve the same size as NeonVkChromeText. Use Neon's raw bitmap line height
; for the scaled Mono face, so this remains safe when the measurement hook is
; active and cannot recurse through Neon_LineHeight.
Procedure.i nvcTTFontHeightFor(font.i)
  Define pixels.i
  If font < 0 Or font > 3 : ProcedureReturn 0 : EndIf
  If nvcTTFontHeight[font] > 0
    pixels = nvcTTFontHeight[font]
  ElseIf font = #NEON_FONT_MONO
    pixels = NeonBitmapLineHeight(font)
  Else
    pixels = AnvilTrueTypePixelHeight()
    If pixels < 1 : pixels = NeonBitmapLineHeight(font) : EndIf
  EndIf
  If pixels < 1 Or pixels > 512 : ProcedureReturn 0 : EndIf
  ProcedureReturn pixels
EndProcedure

; Owner prewarm callers use this to match per-face drawing exactly without
; confusing the TT pixel raster size with the widget line-box height.
Procedure.i NeonVkChromeFontPixelHeight(font.i)
  ProcedureReturn nvcTTFontHeightFor(font)
EndProcedure

; UTF-8 width with the same pair positioning used by the draw callback. This
; path is intentionally CPU-only: it does not rasterize or touch the atlas.
Procedure.i NeonVkChromeMeasureWidthControls(font.i, *s, advanceQ16.i,controlMode.i)
  If controlMode<0 Or controlMode>2 : ProcedureReturn -1 : EndIf
  Define length.i, pixels.i, count.i, lines.i, measured.i
  If advanceQ16<0 Or advanceQ16>536870912 : ProcedureReturn -1 : EndIf
  If *s = 0 Or AnvilTrueTypeSlotSelected() < 0 Or AnvilTrueTypeSlotParserBound() = 0
    ProcedureReturn -1
  EndIf
  pixels = nvcTTFontHeightFor(font)
  If pixels < 1 Or AnvilTrueTypeMetricsOpenState() = 0 Or AnvilTrueTypeCmapOpenState() = 0
    ProcedureReturn -1
  EndIf
  While length < 4096 And PeekA(*s + length) <> 0 : length + 1 : Wend
  If length >= 4096 : ProcedureReturn -1 : EndIf
  If AnvilTrueTypeLayoutUtf8Controls(*s, length, pixels, 0, pixels + 2, @nvcTTLayoutGlyph[0], @nvcTTLayoutX[0], @nvcTTLayoutY[0], @nvcTTLayoutAdvance[0], #ANVIL_TTL_ALIGN_LEFT, #NEON_VK_CHROME_TT_RUN_GLYPHS, @count, @lines, @measured,advanceQ16,controlMode) = 0
    ProcedureReturn -1
  EndIf
  ProcedureReturn measured
EndProcedure

Procedure.i NeonVkChromeMeasureWidthAdvance(font.i, *s, advanceQ16.i)
  ProcedureReturn NeonVkChromeMeasureWidthControls(font,*s,advanceQ16,0)
EndProcedure

; CPU-only caret layout using the same selected face, size and glyph scratch
; as measurement. Return line count, or-1. No rasterization or texture upload.
Procedure.i NeonVkChromePrepareCarets(font.i,*s,advanceQ16.i,controlMode.i)
  Protected length.i,pixels.i,count.i,lines.i,measured.i
  If *s=0 Or advanceQ16<0 Or advanceQ16>536870912 Or controlMode<0 Or controlMode>2 : ProcedureReturn -1 : EndIf
  If AnvilTrueTypeSlotSelected()<0 Or AnvilTrueTypeSlotParserBound()=0 : ProcedureReturn -1 : EndIf
  pixels=nvcTTFontHeightFor(font)
  If pixels<1 : ProcedureReturn -1 : EndIf
  While length<4096 And PeekA(*s+length)<>0 : length+1 : Wend
  If length>=4096 : ProcedureReturn -1 : EndIf
  If AnvilTrueTypeLayoutCaretUtf8(*s,length,pixels,0,pixels+2,@nvcTTLayoutGlyph[0],@nvcTTLayoutX[0],@nvcTTLayoutY[0],@nvcTTLayoutAdvance[0],#ANVIL_TTL_ALIGN_LEFT,#NEON_VK_CHROME_TT_RUN_GLYPHS,@count,@lines,@measured,advanceQ16,controlMode)=0 : ProcedureReturn -1 : EndIf
  ProcedureReturn lines
EndProcedure

Procedure.i NeonVkChromeMeasureWidthFixed(font.i, *s)
  ProcedureReturn NeonVkChromeMeasureWidthAdvance(font,*s,0)
EndProcedure

Procedure.i NeonVkChromeMeasureWidth(font.i, *s)
  Define measured.i = NeonVkChromeMeasureWidthFixed(font, *s)
  If measured < 0 : ProcedureReturn -1 : EndIf
  If measured = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn (measured + 65535) / 65536
EndProcedure

Procedure.i NeonVkChromeMeasureLineHeight(font.i)
  Define pixels.i
  If AnvilTrueTypeSlotSelected() < 0 Or AnvilTrueTypeSlotParserBound() = 0
    ProcedureReturn -1
  EndIf
  pixels = nvcTTFontHeightFor(font)
  If pixels < 1 Or AnvilTrueTypeMetricsOpenState() = 0 : ProcedureReturn -1 : EndIf
  ProcedureReturn pixels + 2
EndProcedure

Procedure.i NeonVkChromeAtlasUploadCount()
  ProcedureReturn nvcAtlasUploadCount
EndProcedure

; Explicit whole-cache eviction is allowed only between frames. Callers that
; need a different resident set reset once, then prewarm every run needed by
; the upcoming frame before Begin; no queued quad can reference evicted texels.
Procedure.i NeonVkChromeTTCacheReset()
  If nvcReady = 0 Or nvcInFrame <> 0 Or nvcFrameAbortable <> 0 Or nvcFramePending <> 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  If nvcTTCacheClear() = 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  ; The next warm call uploads the reset page and all newly packed glyphs once.
  ProcedureReturn #NEON_VK_CHROME_OK
EndProcedure

Procedure.i NeonVkChromeFrameRasterDelta()
  ProcedureReturn AnvilTrueTypeRasterCount() - nvcAtlasRasterCountAtFrame
EndProcedure

Procedure.i NeonVkChromeFrameUploadDelta()
  ProcedureReturn nvcAtlasUploadCount - nvcAtlasUploadAtFrame
EndProcedure

Procedure.i NeonVkChromeTTCacheHits()
  ProcedureReturn nvcTTCacheHits
EndProcedure

Procedure.i NeonVkChromeTTCacheMisses()
  ProcedureReturn nvcTTCacheMisses
EndProcedure

; ----------------------------------------------------------------------
;  THE LAYOUT OF A SHORT TEXT IS KEPT AND USED AGAIN WHILE THE TEXT IS THE SAME.
;  Shaping a TrueType line is the expensive half of drawing it: the Pi 4 banner
;  spent 4.75 ms of every 4.9 ms frame re-shaping five strings, four of which
;  never change, about four times a second (vkstat, build 255). A layout is a
;  function of the bytes, the face (slot and its generation) and the pixel
;  size, so those - the bytes compared in full, not only hashed - are the key.
;  Only short single-line runs are kept; anything longer is shaped as before.
;
;  ROOM FOR A SCREEN OF TEXTS, FOUND BY THEIR HASH. There were sixteen entries,
;  looked through one after another and given up in turn. That holds a banner. A
;  program's screen has fifty texts and more, so most of them were shaped again in
;  every frame: 20 microseconds a text on the Raspberry Pi 4 (2026-12-25). Now a
;  text has two places it may be in, by the hash of its bytes and its face, and
;  takes the one of them that was not used last.
; ----------------------------------------------------------------------
#NVC_TTLC_ENTRIES = 256                ; a power of two
#NVC_TTLC_BYTES   = 160
#NVC_TTLC_GLYPHS  = 160
Global Dim nvcTTLCBytes.a[#NVC_TTLC_ENTRIES * #NVC_TTLC_BYTES]
Global Dim nvcTTLCKey.i[#NVC_TTLC_ENTRIES * 6]          ; slot, generation, pixels, length, advance, controls (length0=empty)
Global Dim nvcTTLCCount.i[#NVC_TTLC_ENTRIES]
Global Dim nvcTTLCLines.i[#NVC_TTLC_ENTRIES]
Global Dim nvcTTLCMeasured.i[#NVC_TTLC_ENTRIES]
Global Dim nvcTTLCGlyph.i[#NVC_TTLC_ENTRIES * #NVC_TTLC_GLYPHS]
Global Dim nvcTTLCX.i[#NVC_TTLC_ENTRIES * #NVC_TTLC_GLYPHS]
Global Dim nvcTTLCY.i[#NVC_TTLC_ENTRIES * #NVC_TTLC_GLYPHS]
Global Dim nvcTTLCAdvance.i[#NVC_TTLC_ENTRIES * #NVC_TTLC_GLYPHS]
Global nvcTTLCNext.i, nvcTTLCHits.i, nvcTTLCMisses.i

; The entry holding this exact text in this face and size, or -1.
; The first of the two places a text may be kept in; the other is its neighbour (nvcTTLCOther).
Procedure.i nvcTTLCPlace(*s, length.i, slot.i, pixels.i, advanceQ16.i, controlMode.i)
  Define h.i = 1469598103934665603, i.i
  For i = 0 To length - 1 : h = (h + PeekA(*s + i)) * 1099511628211 : Next
  h = (h + slot) * 1099511628211 : h = (h + pixels) * 1099511628211 : h = (h + advanceQ16) * 1099511628211 : h = (h + controlMode) * 1099511628211
  ProcedureReturn (h >> 24) & (#NVC_TTLC_ENTRIES - 1)
EndProcedure
Procedure.i nvcTTLCOther(e.i)
  If e & 1 : ProcedureReturn e - 1 : EndIf
  ProcedureReturn e + 1
EndProcedure
Global Dim nvcTTLCLast.a[#NVC_TTLC_ENTRIES]            ; of a pair of places: this one was used after the other
Global Dim nvcTTLCStamp.i[#NVC_TTLC_ENTRIES], nvcTTLCStamps.i   ; which keeping this is: another text in the place has another number

Procedure.i nvcTTLCFind(*s, length.i, slot.i, generation.i, pixels.i, advanceQ16.i,controlMode.i)
  Define e.i, i.i, same.i, way.i
  If length < 1 Or length > #NVC_TTLC_BYTES : ProcedureReturn -1 : EndIf
  e = nvcTTLCPlace(*s, length, slot, pixels, advanceQ16, controlMode)
  For way = 0 To 1
    If way : e = nvcTTLCOther(e) : EndIf
    If nvcTTLCKey[e * 6 + 3] = length And nvcTTLCKey[e * 6] = slot And nvcTTLCKey[e * 6 + 1] = generation And nvcTTLCKey[e * 6 + 2] = pixels And nvcTTLCKey[e * 6 + 4] = advanceQ16 And nvcTTLCKey[e * 6 + 5] = controlMode
      same = 1
      For i = 0 To length - 1
        If nvcTTLCBytes[e * #NVC_TTLC_BYTES + i] <> PeekA(*s + i)
          same = 0
          Break
        EndIf
      Next
      If same <> 0 : nvcTTLCLast[e] = 1 : nvcTTLCLast[nvcTTLCOther(e)] = 0 : ProcedureReturn e : EndIf
    EndIf
  Next
  ProcedureReturn -1
EndProcedure

; Keeps the layout now in nvcTTLayout* for this text, in the one of its two places that was not used last.
Procedure nvcTTLCStore(*s, length.i, slot.i, generation.i, pixels.i, count.i, lines.i, measured.i, advanceQ16.i,controlMode.i)
  Define e.i, i.i
  If length < 1 Or length > #NVC_TTLC_BYTES Or count < 0 Or count > #NVC_TTLC_GLYPHS
    ProcedureReturn
  EndIf
  e = nvcTTLCPlace(*s, length, slot, pixels, advanceQ16, controlMode)
  If nvcTTLCKey[e * 6 + 3] <> 0 And nvcTTLCLast[e] <> 0 : e = nvcTTLCOther(e) : EndIf      ; the first place is taken and was used last
  nvcTTLCLast[e] = 1 : nvcTTLCLast[nvcTTLCOther(e)] = 0
  For i = 0 To length - 1
    nvcTTLCBytes[e * #NVC_TTLC_BYTES + i] = PeekA(*s + i)
  Next
  For i = 0 To count - 1
    nvcTTLCGlyph[e * #NVC_TTLC_GLYPHS + i] = nvcTTLayoutGlyph[i]
    nvcTTLCX[e * #NVC_TTLC_GLYPHS + i] = nvcTTLayoutX[i]
    nvcTTLCY[e * #NVC_TTLC_GLYPHS + i] = nvcTTLayoutY[i]
    nvcTTLCAdvance[e * #NVC_TTLC_GLYPHS + i] = nvcTTLayoutAdvance[i]
  Next
  nvcTTLCCount[e] = count : nvcTTLCLines[e] = lines : nvcTTLCMeasured[e] = measured
  nvcTTLCStamps = nvcTTLCStamps + 1 : nvcTTLCStamp[e] = nvcTTLCStamps
  nvcTTLCKey[e * 6] = slot : nvcTTLCKey[e * 6 + 1] = generation : nvcTTLCKey[e * 6 + 2] = pixels
  nvcTTLCKey[e * 6 + 3] = length : nvcTTLCKey[e * 6 + 4] = advanceQ16 : nvcTTLCKey[e * 6 + 5] = controlMode
EndProcedure

; Puts a kept layout back into nvcTTLayout*.
Procedure nvcTTLCLoad(e.i)
  Define i.i
  For i = 0 To nvcTTLCCount[e] - 1
    nvcTTLayoutGlyph[i] = nvcTTLCGlyph[e * #NVC_TTLC_GLYPHS + i]
    nvcTTLayoutX[i] = nvcTTLCX[e * #NVC_TTLC_GLYPHS + i]
    nvcTTLayoutY[i] = nvcTTLCY[e * #NVC_TTLC_GLYPHS + i]
    nvcTTLayoutAdvance[i] = nvcTTLCAdvance[e * #NVC_TTLC_GLYPHS + i]
  Next
EndProcedure

; A TEXT'S CORNERS, KEPT (2026-12-25). A user interface draws the same texts in the same places frame after
; frame. Working a text's letters out - where each lies in the atlas, where its four corners come to lie on
; the target - cost 4 microseconds a letter on the Raspberry Pi 4, 2.8 milliseconds of a frame with 700
; letters. The corners a text came to are kept here, 144 bytes a letter, under the layout it was drawn from
; and the place it was drawn at; drawn so again, it is a copy.
; What is kept belongs to one target, one turning of it and one filling of the atlas (nvcTKWorld): when any
; of them is another, everything is dropped. A full store drops everything too.
#NVC_TK_ENTRIES = 1024                 ; a power of two
#NVC_TK_KEYS    = 13
#NVC_TK_POOL    = 2097152              ; bytes: 14,500 letters
#NVC_TK_MOST    = 1048576              ; a text with more than this is not kept
Global Dim nvcTKKey.i[#NVC_TK_ENTRIES * #NVC_TK_KEYS]   ; layout + 1 (0: empty), its number, x, y, flags, space, target, camera, zoom, the picture it is drawn into
Global Dim nvcTKAt.i[#NVC_TK_ENTRIES], Dim nvcTKVisible.i[#NVC_TK_ENTRIES], Dim nvcTKGlyphs.i[#NVC_TK_ENTRIES]
Global Dim nvcTKBox.i[#NVC_TK_ENTRIES * 4]
Global Dim nvcTKPool.a[#NVC_TK_POOL]
Global Dim nvcTKSeen.i[8], Dim nvcTKWant.i[#NVC_TK_KEYS]
Global nvcTKTop.i, nvcTKHits.i, nvcTKMisses.i, nvcTKDrops.i

Procedure nvcTKDrop()
  Define i.i
  For i = 0 To #NVC_TK_ENTRIES - 1 : nvcTKKey[i * #NVC_TK_KEYS] = 0 : Next
  nvcTKTop = 0 : nvcTKDrops = nvcTKDrops + 1
EndProcedure

; What the kept corners depend on besides the text and its place. Changed: nothing kept is true any more.
Procedure nvcTKWorld()
  If nvcTKSeen[0] = nvcTTCacheEpoch + 1 And nvcTKSeen[6] = nvcAtlasW And nvcTKSeen[7] = nvcAtlasH
    ProcedureReturn
  EndIf
  nvcTKSeen[0] = nvcTTCacheEpoch + 1 : nvcTKSeen[6] = nvcAtlasW : nvcTKSeen[7] = nvcAtlasH
  nvcTKDrop()
EndProcedure

Procedure.i nvcTKPlace(laid.i, xQ16.i, yQ16.i)
  Define h.i = 1469598103934665603
  h = (h + laid) * 1099511628211 : h = (h + xQ16) * 1099511628211 : h = (h + yQ16) * 1099511628211
  ProcedureReturn (h >> 24) & (#NVC_TK_ENTRIES - 1)
EndProcedure

; The kept corners of the text of layout laid, drawn at this place this way, or -1. What is asked for stays
; in nvcTKWant for nvcTKStore.
Procedure.i nvcTKFind(laid.i, xQ16.i, yQ16.i, mapped.i, spaceW.i, spaceH.i, targetW.i, targetH.i, cameraXQ16.i, cameraYQ16.i, zoomQ16.i, ignoreCamera.i, snapToPixel.i)
  Define e.i, way.i, i.i, same.i
  nvcTKWorld()
  nvcTKWant[0] = laid + 1 : nvcTKWant[1] = nvcTTLCStamp[laid] : nvcTKWant[2] = xQ16 : nvcTKWant[3] = yQ16
  nvcTKWant[4] = Bool(mapped <> 0) + Bool(ignoreCamera <> 0) * 2 + Bool(snapToPixel <> 0) * 4
  nvcTKWant[5] = spaceW : nvcTKWant[6] = spaceH : nvcTKWant[7] = targetW : nvcTKWant[8] = targetH
  nvcTKWant[9] = cameraXQ16 : nvcTKWant[10] = cameraYQ16 : nvcTKWant[11] = zoomQ16
  ; Which way up the target is and how big, whose clip coordinates the corners are. It is part of what is asked for,
  ; and not a reason to drop everything: a frame with a mirror or with glass goes through several sizes.
  nvcTKWant[12] = nvcRotation / 90 + (nvcLogicalW << 4) + (nvcLogicalH << 32)
  e = nvcTKPlace(laid, xQ16, yQ16)
  For way = 0 To 3
    If nvcTKKey[e * #NVC_TK_KEYS] = 0 : Break : EndIf
    same = 1
    For i = 0 To #NVC_TK_KEYS - 1
      If nvcTKKey[e * #NVC_TK_KEYS + i] <> nvcTKWant[i] : same = 0 : Break : EndIf
    Next
    If same : nvcTKHits = nvcTKHits + 1 : ProcedureReturn e : EndIf
    e = (e + 1) & (#NVC_TK_ENTRIES - 1)
  Next
  nvcTKMisses = nvcTKMisses + 1
  ProcedureReturn -1
EndProcedure

; Keeps what the text asked for last (nvcTKFind) has just come to: visible letters from vertex first on, of
; count letters in all, and the box nvcQuadLeft .. nvcQuadBottom as it stands before the draw.
Procedure nvcTKStore(first.i, visible.i, count.i)
  Define e.i, way.i, i.i, bytes.i = visible * 6 * #NEON_VK_CHROME_VERTEX_BYTES, p.i, q.i
  If nvcTKWant[0] = 0 Or bytes > #NVC_TK_MOST : ProcedureReturn : EndIf
  If nvcTKTop + bytes > #NVC_TK_POOL : nvcTKDrop() : EndIf
  e = nvcTKPlace(nvcTKWant[0] - 1, nvcTKWant[2], nvcTKWant[3])
  For way = 0 To 3
    If nvcTKKey[e * #NVC_TK_KEYS] = 0 : Break : EndIf
    e = (e + 1) & (#NVC_TK_ENTRIES - 1)
  Next
  If nvcTKKey[e * #NVC_TK_KEYS] <> 0 : e = nvcTKPlace(nvcTKWant[0] - 1, nvcTKWant[2], nvcTKWant[3]) : EndIf   ; all four taken: the first goes
  For i = 0 To #NVC_TK_KEYS - 1 : nvcTKKey[e * #NVC_TK_KEYS + i] = nvcTKWant[i] : Next
  nvcTKAt[e] = nvcTKTop : nvcTKVisible[e] = visible : nvcTKGlyphs[e] = count
  nvcTKBox[e * 4] = nvcQuadLeft : nvcTKBox[e * 4 + 1] = nvcQuadTop : nvcTKBox[e * 4 + 2] = nvcQuadRight : nvcTKBox[e * 4 + 3] = nvcQuadBottom
  p = nvcMapped + first * #NEON_VK_CHROME_VERTEX_BYTES : q = @nvcTKPool[nvcTKTop]
  For i = 0 To bytes / 8 - 1 : PokeQ(q + i * 8, PeekQ(p + i * 8)) : Next
  nvcTKTop = nvcTKTop + bytes
  nvcTKWant[0] = 0
EndProcedure

; Draws kept corners as the text itself would have been drawn, with the same refusals.
Procedure.i nvcTKDraw(e.i, colour.i)
  Define visible.i = nvcTKVisible[e], count.i = nvcTKGlyphs[e], first.i, p.i, q.i, i.i, rc.i
  nvcTKWant[0] = 0
  If visible = 0 : nvcGlyphs = nvcGlyphs + count : ProcedureReturn #NEON_VK_CHROME_OK : EndIf
  If nvcDrawCount >= nvcMaxQuads Or nvcVertices + visible * 6 > nvcMaxVertexQuads * 6
    nvcTTErrorStage = 6 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY)
  EndIf
  If nvcBudgetCan(0, 1, visible * 6) = 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY) : EndIf
  nvcGlyphs = nvcGlyphs + count : nvcRuns = nvcRuns + visible
  nvcBudgetVertices(0, visible * 6)
  first = nvcVertices
  p = nvcMapped + first * #NEON_VK_CHROME_VERTEX_BYTES : q = @nvcTKPool[nvcTKAt[e]]
  For i = 0 To visible * 18 - 1 : PokeQ(p + i * 8, PeekQ(q + i * 8)) : Next       ; 144 bytes a letter
  nvcVertices = nvcVertices + visible * 6
  nvcQuadLeft = nvcTKBox[e * 4] : nvcQuadTop = nvcTKBox[e * 4 + 1] : nvcQuadRight = nvcTKBox[e * 4 + 2] : nvcQuadBottom = nvcTKBox[e * 4 + 3]
  rc = nvcDrawQuads(first, visible * 6, colour, 0, 0)
  If rc <> #NEON_VK_CHROME_OK : nvcTTErrorStage = 8 : EndIf
  ProcedureReturn rc
EndProcedure

XIncludeFile "Anvil/Graphics/Vulkan/neon_vk_text_glyphs.pbi"

Procedure.i nvcTTText(x.i, y.i, *s, colour.i)
  ProcedureReturn nvcTTTextMapped(x * 65536, y * 65536, *s, colour, 0, 1, 1, 1, 1, 0, 0, 65536, 1,0,1,0)
EndProcedure

; Mapped bitmap fallback retains source-space advances and raster identity.
; Scratch plans are private; no public quota, geometry or command changes until
; every visible cell, atlas coordinate and complete run capacity is validated.
Procedure.i nvcBitmapTextMapped(font.i, xQ16.i, yQ16.i, *s, colour.i, spaceW.i, spaceH.i, targetW.i, targetH.i, cameraXQ16.i, cameraYQ16.i, zoomQ16.i, ignoreCamera.i)
  Define i.i, ch.i, adv.i, cellH.i, cx.i, cy.i, widthQ16.i, heightQ16.i
  Define leftQ16.i, topQ16.i, x0.i, y0.i, x1.i, y1.i, first.i
  Define glyphCount.i, visibleGlyphs.i, logicalVertices.i, cost.i, stepQ16.i
  Define clip.VkRect2D
  If nvcInFrame = 0 Or nvcGridBatchActive <> 0 Or nvcBoxBatchActive <> 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  If *s = 0 Or Neon_A(colour) = 0 : ProcedureReturn #NEON_VK_CHROME_OK : EndIf
  If Neon_AtlasRasterGeneration() <> nvcAtlasGeneration : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ATLAS) : EndIf
  If font < 0 Or font > 3 Or spaceW < 1 Or spaceH < 1 Or targetW < 1 Or targetH < 1 Or spaceW > 8192 Or spaceH > 8192 Or targetW > 8192 Or targetH > 8192 Or zoomQ16 < 1 Or zoomQ16 > 1048576
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS)
  EndIf
  If xQ16 < -65536000000 Or xQ16 > 65536000000 Or yQ16 < -65536000000 Or yQ16 > 65536000000 Or cameraXQ16 < -65536000000 Or cameraXQ16 > 65536000000 Or cameraYQ16 < -65536000000 Or cameraYQ16 > 65536000000
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY)
  EndIf
  adv = Neon_CharWidth(font) : cellH = Neon_LineHeight(font)
  If adv < 1 Or cellH < 1 Or adv > 8192 Or cellH > 8192 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ATLAS) : EndIf
  stepQ16 = adv * 65536
  widthQ16 = stepQ16 : heightQ16 = cellH * 65536
  If ignoreCamera = 0 : widthQ16 = adv * zoomQ16 : heightQ16 = cellH * zoomQ16 : EndIf
  nvcLogicalClip(@clip)
  ; Bitmap text retains the port's source-pixel snap before camera mapping.
  cx = nvcTTRoundDiv(xQ16, 65536) * 65536 : cy = nvcTTRoundDiv(yQ16, 65536) * 65536
  If ignoreCamera = 0
    cx = spaceW * 32768 + ((cx - cameraXQ16 - spaceW * 32768) * zoomQ16) / 65536
    cy = spaceH * 32768 + ((cy - cameraYQ16 - spaceH * 32768) * zoomQ16) / 65536
    stepQ16 = widthQ16
  EndIf
  y0 = nvcTTRoundDiv(cy * targetH, spaceH * 256)
  y1 = nvcTTRoundDiv((cy + heightQ16) * targetH, spaceH * 256)
  If clip\extent\height = 0 Or y0 >= (clip\offset\y + clip\extent\height) * 256 Or y1 <= clip\offset\y * 256
    nvcClipped = nvcClipped + 1 : ProcedureReturn #NEON_VK_CHROME_OK
  EndIf
  For i = 0 To 4095
    ch = PeekA(*s + i)
    If ch = 0 : Break : EndIf
    nvcBitmapPlanLive[i] = 0
    If ch >= 32 And ch <> 127
      x0 = nvcTTRoundDiv(cx * targetW, spaceW * 256)
      x1 = nvcTTRoundDiv((cx + widthQ16) * targetW, spaceW * 256)
      If x1 > clip\offset\x * 256 And y1 > clip\offset\y * 256 And x0 < (clip\offset\x + clip\extent\width) * 256 And y0 < (clip\offset\y + clip\extent\height) * 256 And clip\extent\width > 0 And clip\extent\height > 0
        visibleGlyphs = visibleGlyphs + 1
        cost = nvcBitmapGlyphCost(ch, font)
        If cost > 0
          If x0 < -#NVC_SPRITE_Q8_LIMIT Or x0 > #NVC_SPRITE_Q8_LIMIT Or y0 < -#NVC_SPRITE_Q8_LIMIT Or y0 > #NVC_SPRITE_Q8_LIMIT Or x1 < -#NVC_SPRITE_Q8_LIMIT Or x1 > #NVC_SPRITE_Q8_LIMIT Or y1 < -#NVC_SPRITE_Q8_LIMIT Or y1 > #NVC_SPRITE_Q8_LIMIT
            ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY)
          EndIf
          If Neon_AtlasRasterGlyphUV(ch, @nvcBitmapPlan[i]) = 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ATLAS) : EndIf
          If nvcAtlasMapBitmapUV(@nvcBitmapPlan[i], NeonBitmapFontBold(font)) = 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ATLAS) : EndIf
          nvcTTMapX0Q8[i] = x0 : nvcTTMapY0Q8[i] = y0
          nvcTTMapX1Q8[i] = x1 : nvcTTMapY1Q8[i] = y1
          nvcBitmapPlanLive[i] = 1 : glyphCount = glyphCount + 1 : logicalVertices = logicalVertices + cost
        EndIf
      EndIf
      cx = cx + stepQ16
    EndIf
  Next
  If glyphCount = 0 : nvcGlyphs = nvcGlyphs + visibleGlyphs : ProcedureReturn #NEON_VK_CHROME_OK : EndIf
  If nvcBudgetCan(0, 1, logicalVertices) = 0 Or nvcDrawCount >= nvcMaxQuads Or glyphCount * 6 > nvcMaxVertexQuads * 6 - nvcVertices
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY)
  EndIf
  nvcGlyphs = nvcGlyphs + visibleGlyphs : nvcRuns = nvcRuns + logicalVertices / 6
  nvcBudgetVertices(0, logicalVertices) : first = nvcVertices
  For i = 0 To 4095
    If PeekA(*s + i) = 0 : Break : EndIf
    If nvcBitmapPlanLive[i] <> 0
      x0 = nvcTTMapX0Q8[i] : y0 = nvcTTMapY0Q8[i] : x1 = nvcTTMapX1Q8[i] : y1 = nvcTTMapY1Q8[i]
      nvcSpriteVertexQ8(nvcVertices, x0, y0, nvcBitmapPlan[i]\left, nvcBitmapPlan[i]\top)
      nvcSpriteVertexQ8(nvcVertices+1, x0, y1, nvcBitmapPlan[i]\left, nvcBitmapPlan[i]\bottom)
      nvcSpriteVertexQ8(nvcVertices+2, x1, y1, nvcBitmapPlan[i]\right, nvcBitmapPlan[i]\bottom)
      nvcSpriteVertexQ8(nvcVertices+3, x0, y0, nvcBitmapPlan[i]\left, nvcBitmapPlan[i]\top)
      nvcSpriteVertexQ8(nvcVertices+4, x1, y1, nvcBitmapPlan[i]\right, nvcBitmapPlan[i]\bottom)
      nvcSpriteVertexQ8(nvcVertices+5, x1, y0, nvcBitmapPlan[i]\right, nvcBitmapPlan[i]\top)
      nvcVertices = nvcVertices + 6
    EndIf
  Next
  ProcedureReturn nvcDraw(first, glyphCount * 6, colour)
EndProcedure

XIncludeFile "Anvil/Graphics/Vulkan/neon_vk_text_mapped.pbi"

Procedure.i NeonVkChromeTrueTypeText(pixelHeight.i, x.i, y.i, *s, colour.i)
  If nvcInFrame = 0 Or nvcGridBatchActive <> 0 Or nvcBoxBatchActive <> 0 Or pixelHeight < 1 Or pixelHeight > 512
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  nvcTTFontPixels = pixelHeight
  ProcedureReturn nvcTTText(x, y, *s, colour)
EndProcedure

; One native-visible bitmap text run becomes one ordered Vulkan draw. Blank
; glyphs advance without geometry; logical cost counts native bit rectangles.
Procedure.i NeonVkChromeText(font.i, x.i, y.i, *s, colour.i)
  Define i.i, ch.i, cx.i, first.i, glyphCount.i, visibleGlyphs.i, adv.i, cellH.i, cost.i, logicalVertices.i
  If nvcInFrame = 0 Or nvcGridBatchActive <> 0 Or nvcBoxBatchActive <> 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  If *s = 0 Or Neon_A(colour) = 0 : ProcedureReturn #NEON_VK_CHROME_OK : EndIf
  If AnvilTrueTypeSlotSelected() < 0 And Neon_AtlasRasterGeneration() <> nvcAtlasGeneration : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ATLAS) : EndIf
  If AnvilTrueTypeSlotSelected() >= 0
    If font < 0 Or font > 3 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS) : EndIf
    nvcTTFontPixels = nvcTTFontHeightFor(font)
    If nvcTTFontPixels < 1 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ATLAS) : EndIf
    ProcedureReturn nvcTTText(x, y, *s, colour)
  EndIf
  adv = Neon_CharWidth(font) : cellH = Neon_LineHeight(font)
  If adv < 1 Or cellH < 1 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ATLAS) : EndIf
  If nvcTextRowVisible(y, cellH) = 0 : nvcClipped = nvcClipped + 1 : ProcedureReturn #NEON_VK_CHROME_OK : EndIf
  ; Plan all native-visible ink and atlas coordinates before any charge/write.
  cx = x : i = 0
  While i < 4096
    ch = PeekA(*s + i)
    If ch = 0 : Break : EndIf
    nvcBitmapPlanLive[i] = 0
    If ch >= 32 And ch <> 127
      If nvcLogicalVisible(cx, y, adv, cellH) <> 0
        visibleGlyphs = visibleGlyphs + 1
        cost = nvcBitmapGlyphCost(ch, font)
        If cost > 0 And Neon_AtlasRasterGlyphUV(ch, @nvcBitmapPlan[i]) <> 0
          If nvcAtlasMapBitmapUV(@nvcBitmapPlan[i], NeonBitmapFontBold(font)) = 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ATLAS) : EndIf
          logicalVertices = logicalVertices + cost : glyphCount = glyphCount + 1 : nvcBitmapPlanLive[i] = 1
        EndIf
      EndIf
      ; Eligible characters advance even when rejected or blank. Stop once
      ; the remaining monotonically advancing run cannot meet the target.
      If cx >= nvcLogicalW : Break : EndIf
      cx = cx + adv
    EndIf
    i = i + 1
  Wend
  If glyphCount = 0 : nvcGlyphs = nvcGlyphs + visibleGlyphs : ProcedureReturn #NEON_VK_CHROME_OK : EndIf
  If nvcBudgetCan(0, 1, logicalVertices) = 0 Or nvcDrawCount >= nvcMaxQuads Or glyphCount * 6 > nvcMaxVertexQuads * 6 - nvcVertices
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY)
  EndIf
  nvcGlyphs = nvcGlyphs + visibleGlyphs : nvcRuns = nvcRuns + logicalVertices / 6
  nvcBudgetVertices(0, logicalVertices)
  first = nvcVertices : cx = x : i = 0
  While i < 4096
    ch = PeekA(*s + i)
    If ch = 0 : Break : EndIf
    If ch >= 32 And ch <> 127
      If nvcBitmapPlanLive[i] <> 0
        nvcBoundedQuad(nvcVertices, first, cx, y, cx + adv, y + cellH, nvcBitmapPlan[i]\left, nvcBitmapPlan[i]\top, nvcBitmapPlan[i]\right, nvcBitmapPlan[i]\bottom)
        nvcVertices = nvcVertices + 6
      EndIf
      If cx >= nvcLogicalW : Break : EndIf
      cx = cx + adv
    EndIf
    i = i + 1
  Wend
  ProcedureReturn nvcDrawQuads(first, glyphCount * 6, colour, 0, 0)
EndProcedure

; Text along a direction: the bitmap font's glyphs laid out on a baseline through (cx, cy), the middle of
; the run, pointing along (cosQ16, sinQ16) - a unit vector in 16.16, screen y downward, so (65536, 0) is the
; upright text NeonVkChromeText draws. Each glyph is the same atlas cell, its four corners turned about the
; run's middle with the rotated sprite's own corner and vertex writers (Q8 positions keep the sub-pixel
; corners). The bitmap font only: with a TrueType face selected this refuses (ERR_STATE) rather than draw
; something else, and the caller can fall back to upright text.
Procedure.i NeonVkChromeTextAngled(font.i, cx.i, cy.i, *s, colour.i, cosQ16.i, sinQ16.i)
  Define uv.NeonAtlasGlyphUV
  Define i.i, ch.i, adv.i, cellH.i, glyphCount.i, advances.i, first.i, count.i, cost.i, logicalVertices.i
  Define cxQ8.i, cyQ8.i, halfWQ8.i, halfHQ8.i, lxQ8.i, advQ8.i
  Define tlX.i, tlY.i, trX.i, trY.i, blX.i, blY.i, brX.i, brY.i
  If nvcInFrame = 0 Or nvcGridBatchActive <> 0 Or nvcBoxBatchActive <> 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  If *s = 0 Or Neon_A(colour) = 0 : ProcedureReturn #NEON_VK_CHROME_OK : EndIf
  If AnvilTrueTypeSlotSelected() >= 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  If Neon_AtlasRasterGeneration() <> nvcAtlasGeneration : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ATLAS) : EndIf
  If cx < -16384 Or cx > 16384 Or cy < -16384 Or cy > 16384 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS) : EndIf
  If cosQ16 < -65536 Or cosQ16 > 65536 Or sinQ16 < -65536 Or sinQ16 > 65536 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ARGS) : EndIf
  adv = Neon_CharWidth(font) : cellH = Neon_LineHeight(font)
  If adv < 1 Or cellH < 1 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ATLAS) : EndIf
  ; Count first, as NeonVkChromeText does: a capacity refusal leaves nothing half written.
  i = 0
  While i < 4096
    ch = PeekA(*s + i)
    If ch = 0 : Break : EndIf
    nvcBitmapPlanLive[i] = 0
    If ch >= 32 And ch <> 127
      advances = advances + 1
      cost = nvcBitmapGlyphCost(ch, font)
      If cost > 0 And Neon_AtlasRasterGlyphUV(ch, @nvcBitmapPlan[i]) <> 0
        If nvcAtlasMapBitmapUV(@nvcBitmapPlan[i], NeonBitmapFontBold(font)) = 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ATLAS) : EndIf
        logicalVertices = logicalVertices + cost : glyphCount = glyphCount + 1 : nvcBitmapPlanLive[i] = 1
      EndIf
    EndIf
    i = i + 1
  Wend
  If glyphCount = 0 : nvcGlyphs = nvcGlyphs + advances : ProcedureReturn #NEON_VK_CHROME_OK : EndIf
  If nvcBudgetCan(0, 1, logicalVertices) = 0 Or nvcDrawCount >= nvcMaxQuads Or nvcVertices + glyphCount * 6 > nvcMaxVertexQuads * 6
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY)
  EndIf
  nvcGlyphs = nvcGlyphs + advances : nvcRuns = nvcRuns + logicalVertices / 6
  nvcBudgetVertices(0, logicalVertices)
  cxQ8 = cx * 256 : cyQ8 = cy * 256
  advQ8 = adv * 256
  halfWQ8 = (advances * advQ8) / 2 : halfHQ8 = (cellH * 256) / 2
  first = nvcVertices : lxQ8 = 0 - halfWQ8 : i = 0
  While i < 4096
    ch = PeekA(*s + i)
    If ch = 0 : Break : EndIf
    If ch >= 32 And ch <> 127
      If nvcBitmapPlanLive[i] <> 0
        uv\left = nvcBitmapPlan[i]\left : uv\top = nvcBitmapPlan[i]\top
        uv\right = nvcBitmapPlan[i]\right : uv\bottom = nvcBitmapPlan[i]\bottom
        nvcSpriteCornerQ8(cxQ8, cyQ8, lxQ8, 0 - halfHQ8, cosQ16, sinQ16, @tlX, @tlY)
        nvcSpriteCornerQ8(cxQ8, cyQ8, lxQ8 + advQ8, 0 - halfHQ8, cosQ16, sinQ16, @trX, @trY)
        nvcSpriteCornerQ8(cxQ8, cyQ8, lxQ8, halfHQ8, cosQ16, sinQ16, @blX, @blY)
        nvcSpriteCornerQ8(cxQ8, cyQ8, lxQ8 + advQ8, halfHQ8, cosQ16, sinQ16, @brX, @brY)
        nvcSpriteVertexQ8(nvcVertices + 0, tlX, tlY, uv\left, uv\top)
        nvcSpriteVertexQ8(nvcVertices + 1, blX, blY, uv\left, uv\bottom)
        nvcSpriteVertexQ8(nvcVertices + 2, brX, brY, uv\right, uv\bottom)
        nvcSpriteVertexQ8(nvcVertices + 3, tlX, tlY, uv\left, uv\top)
        nvcSpriteVertexQ8(nvcVertices + 4, brX, brY, uv\right, uv\bottom)
        nvcSpriteVertexQ8(nvcVertices + 5, trX, trY, uv\right, uv\top)
        nvcVertices = nvcVertices + 6 : count = count + 6
      EndIf
      lxQ8 = lxQ8 + advQ8
    EndIf
    i = i + 1
  Wend
  If count = 0 : ProcedureReturn #NEON_VK_CHROME_OK : EndIf
  ProcedureReturn nvcDraw(first, count, colour)
EndProcedure

; Consecutive boxes with one tint and scissor are one ordered triangle-list
; draw. This is opt-in so ordinary chrome draw counts remain unchanged.
Procedure.i NeonVkChromeBoxBatchBegin()
  If nvcInFrame = 0 Or nvcGridBatchActive <> 0 Or nvcBoxBatchActive <> 0 Or nvcPathKind <> #NVC_PATH_NONE
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  If nvcDrawCount >= nvcMaxQuads : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY) : EndIf
  If nvcBudgetCan(0, 1, 0) = 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY) : EndIf
  nvcBoxBatchActive = 1 : nvcBoxBatchFirst = nvcVertices : nvcBoxBatchCount = 0
  ProcedureReturn #NEON_VK_CHROME_OK
EndProcedure

Procedure.i NeonVkChromeBoxBatchEnd()
  Define count.i, first.i, colour.i
  If nvcInFrame = 0 Or nvcBoxBatchActive = 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  count = nvcBoxBatchCount : first = nvcBoxBatchFirst : colour = nvcBoxBatchColour
  nvcBoxBatchActive = 0 : nvcBoxBatchCount = 0
  If count = 0 : ProcedureReturn #NEON_VK_CHROME_OK : EndIf
  ProcedureReturn nvcDrawQuads(first, count, colour, 0, 0)
EndProcedure

; The public textured-text primitive has native bitmap metrics and rejection
; rules. Preflight the visible run before touching the ordered vertex cursor.
Procedure.i NeonVkChromeTextTex(font.i, x.i, y.i, *s, colour.i)
  Define i.i, ch.i, cx.i, adv.i, cellH.i, glyphCount.i, first.i
  If nvcInFrame = 0 Or nvcGridBatchActive <> 0 Or nvcBoxBatchActive <> 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  If *s = 0 Or Neon_A(colour) = 0 : ProcedureReturn #NEON_VK_CHROME_OK : EndIf
  If Neon_AtlasRasterReady() = 0 Or Neon_AtlasRasterGeneration() <> nvcAtlasGeneration : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ATLAS) : EndIf
  adv = Neon_CharWidth(font) : cellH = Neon_LineHeight(font)
  If adv < 1 Or cellH < 1 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ATLAS) : EndIf
  If nvcTextRowVisible(y, cellH) = 0 : nvcClipped = nvcClipped + 1 : ProcedureReturn #NEON_VK_CHROME_OK : EndIf
  cx = x : i = 0
  While i < 4096
    ch = PeekA(*s + i)
    If ch = 0 : Break : EndIf
    nvcBitmapPlanLive[i] = 0
    If ch >= 32 And ch <> 127
      If nvcLogicalVisible(cx, y, adv, cellH) <> 0 And Neon_AtlasRasterGlyphUV(ch, @nvcBitmapPlan[i]) <> 0
        If nvcAtlasMapBitmapUV(@nvcBitmapPlan[i], 0) = 0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_ATLAS) : EndIf
        glyphCount = glyphCount + 1 : nvcBitmapPlanLive[i] = 1
      EndIf
      If cx >= nvcLogicalW : Break : EndIf
      cx = cx + adv
    EndIf
    i = i + 1
  Wend
  If glyphCount = 0 : ProcedureReturn #NEON_VK_CHROME_OK : EndIf
  If nvcBudgetCan(1, 1, glyphCount * 6) = 0 Or nvcDrawCount >= nvcMaxQuads Or glyphCount * 6 > nvcMaxVertexQuads * 6 - nvcVertices
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_CAPACITY)
  EndIf
  nvcTexGlyphs = nvcTexGlyphs + glyphCount
  nvcBudgetVertices(1, glyphCount * 6)
  first = nvcVertices : cx = x : i = 0
  While i < 4096
    ch = PeekA(*s + i)
    If ch = 0 : Break : EndIf
    If ch >= 32 And ch <> 127
      If nvcBitmapPlanLive[i] <> 0
        nvcBoundedQuad(nvcVertices, first, cx, y, cx + adv, y + cellH, nvcBitmapPlan[i]\left, nvcBitmapPlan[i]\top, nvcBitmapPlan[i]\right, nvcBitmapPlan[i]\bottom)
        nvcVertices = nvcVertices + 6
      EndIf
      If cx >= nvcLogicalW : Break : EndIf
      cx = cx + adv
    EndIf
    i = i + 1
  Wend
  ProcedureReturn nvcDrawQuads(first, glyphCount * 6, colour, nvcDescriptorSet, 1)
EndProcedure

XIncludeFile "Anvil/Graphics/Vulkan/neon_vk_line_stream.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/neon_vk_outline.pbi"

; Fan and line builders retain only bounded logical points. End preflights
; the complete primitive. Fan fills use the advertised fan pipeline, with
; indexed triangle-list fallback; outlines share immutable indexed corners, while line lists
; use exact-corner compact instance records.
; FanOutline deliberately keeps the fan cursor alive so
; the existing outline-then-fill call order reuses the same logical points.
Procedure.i NeonVkChromeFanBegin()
  If nvcInFrame = 0 Or nvcGridBatchActive <> 0 Or nvcBoxBatchActive <> 0 Or nvcPathKind <> #NVC_PATH_NONE
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  nvcPathKind = #NVC_PATH_FAN : nvcPathCount = 0 : nvcPathError = 0
  nvcOutlinePathReset()
  ProcedureReturn #NEON_VK_CHROME_OK
EndProcedure

Procedure NeonVkChromeFanPoint(x.i, y.i)
  If nvcPathKind <> #NVC_PATH_FAN
    nvcPathError = #NEON_VK_CHROME_ERR_STATE
    nvcFail(nvcPathError)
    ProcedureReturn
  EndIf
  If nvcPathCount >= #NEON_VK_CHROME_MAX_PATH_POINTS
    nvcPathError = #NEON_VK_CHROME_ERR_CAPACITY
    nvcFail(nvcPathError)
    ProcedureReturn
  EndIf
  If nvcBudgetCan(0, 0, 1) = 0
    nvcPathError = #NEON_VK_CHROME_ERR_CAPACITY : nvcFail(nvcPathError) : ProcedureReturn
  EndIf
  nvcBudgetVertices(0, 1)
  nvcPathX[nvcPathCount] = x : nvcPathY[nvcPathCount] = y
  nvcPathCount = nvcPathCount + 1
EndProcedure

; What a path fills: a polygon no more than the rectangle around it, a line a pixel for each step.
Procedure nvcFillPath(lines.i)
  Define i.i, x0.i, y0.i, x1.i, y1.i, n.i, d.i
  If nvcFillMost = 0 Or nvcPathCount < 2 : ProcedureReturn : EndIf
  If lines = 0
    x0 = nvcPathX[0] : x1 = x0 : y0 = nvcPathY[0] : y1 = y0
    For i = 1 To nvcPathCount - 1
      If nvcPathX[i] < x0 : x0 = nvcPathX[i] : EndIf
      If nvcPathX[i] > x1 : x1 = nvcPathX[i] : EndIf
      If nvcPathY[i] < y0 : y0 = nvcPathY[i] : EndIf
      If nvcPathY[i] > y1 : y1 = nvcPathY[i] : EndIf
    Next
    nvcFill(x0, y0, x1 + 1, y1 + 1, #NVC_FILL_QUAD)
    ProcedureReturn
  EndIf
  For i = 1 To nvcPathCount - 1 Step lines                      ; 2: pairs of points; 1: from point to point
    n = Abs(nvcPathX[i] - nvcPathX[i - 1]) : d = Abs(nvcPathY[i] - nvcPathY[i - 1])
    If d > n : n = d : EndIf
    If n > nvcLogicalW + nvcLogicalH : n = nvcLogicalW + nvcLogicalH : EndIf
    nvcFillUsed = nvcFillUsed + (n + 1) * #NVC_FILL_QUAD
  Next
EndProcedure

Procedure.i NeonVkChromeFanOutline(colour.i)
  If nvcPathKind <> #NVC_PATH_FAN : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  If nvcPathError <> 0 : ProcedureReturn nvcPathError : EndIf
  If nvcPathCount < 2 : ProcedureReturn #NEON_VK_CHROME_OK : EndIf
  nvcFillPath(1)
  ProcedureReturn nvcOutlineDraw(colour, 0)
EndProcedure

Procedure.i NeonVkChromeFanEnd(colour.i)
  Define first.i
  Define needed.i
  Define i.i
  Define rc.i
  If nvcPathKind <> #NVC_PATH_FAN : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  nvcFillPath(0)
  If nvcPathError <> 0
    rc = nvcPathError
  ElseIf nvcPathCount < 3
    rc = #NEON_VK_CHROME_OK
  ElseIf nvcFanIndexedStart >= 0
    rc = nvcOutlineDraw(colour, 1)
  ElseIf nvcFanPipeline = 0
    rc = nvcFanListDraw(colour)
  Else
    needed = nvcPathCount
    If nvcBudgetCan(0, 1, 0) = 0 Or nvcDrawCount >= nvcMaxQuads Or nvcVertices + needed > nvcMaxVertexQuads * 6
      rc = nvcFail(#NEON_VK_CHROME_ERR_CAPACITY)
    Else
      first = nvcVertices
      For i = 0 To nvcPathCount - 1
        nvcVertex(nvcVertices, nvcPathX[i], nvcPathY[i], nvcWhiteU0, nvcWhiteV0)
        nvcVertices = nvcVertices + 1
      Next
      vkCmdBindPipeline(nvcCommand, #VK_PIPELINE_BIND_POINT_GRAPHICS, nvcFanPipeline)
      rc = nvcDraw(first, needed, colour)
      vkCmdBindPipeline(nvcCommand, #VK_PIPELINE_BIND_POINT_GRAPHICS, nvcPipeline)
    EndIf
  EndIf
  nvcPathKind = #NVC_PATH_NONE : nvcPathCount = 0 : nvcPathError = 0
  ProcedureReturn rc
EndProcedure

Procedure.i NeonVkChromeLinesBegin()
  If nvcInFrame = 0 Or nvcGridBatchActive <> 0 Or nvcBoxBatchActive <> 0 Or nvcPathKind <> #NVC_PATH_NONE
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  nvcPathKind = #NVC_PATH_LINES : nvcPathCount = 0 : nvcPathError = 0
  ProcedureReturn #NEON_VK_CHROME_OK
EndProcedure

Procedure NeonVkChromeLine(x0.i, y0.i, x1.i, y1.i)
  If nvcPathKind <> #NVC_PATH_LINES
    nvcPathError = #NEON_VK_CHROME_ERR_STATE
    nvcFail(nvcPathError)
    ProcedureReturn
  EndIf
  If nvcPathCount + 2 > #NEON_VK_CHROME_MAX_PATH_POINTS
    nvcPathError = #NEON_VK_CHROME_ERR_CAPACITY
    nvcFail(nvcPathError)
    ProcedureReturn
  EndIf
  If nvcBudgetCan(0, 0, 2) = 0
    nvcPathError = #NEON_VK_CHROME_ERR_CAPACITY : nvcFail(nvcPathError) : ProcedureReturn
  EndIf
  nvcBudgetVertices(0, 2)
  nvcPathX[nvcPathCount] = x0 : nvcPathY[nvcPathCount] = y0
  nvcPathX[nvcPathCount + 1] = x1 : nvcPathY[nvcPathCount + 1] = y1
  nvcPathCount = nvcPathCount + 2
EndProcedure

Procedure.i NeonVkChromeLinesEnd(colour.i)
  Define first.i
  Define needed.i
  Define i.i
  Define rc.i, p.i
  If nvcPathKind <> #NVC_PATH_LINES : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  nvcFillPath(2)
  If nvcPathError <> 0
    rc = nvcPathError
  ElseIf nvcPathCount < 2
    rc = #NEON_VK_CHROME_OK
  Else
    ; The cursor is in 24-byte storage slots. A compact record is 32 bytes.
    needed = ((nvcPathCount / 2) * 32 + #NEON_VK_CHROME_VERTEX_BYTES - 1) / #NEON_VK_CHROME_VERTEX_BYTES
    If nvcBudgetCan(0, 1, 0) = 0 Or nvcDrawCount >= nvcMaxQuads Or nvcVertices + needed > nvcMaxVertexQuads * 6
      rc = nvcFail(#NEON_VK_CHROME_ERR_CAPACITY)
    Else
      first = nvcVertices : i = 0 : p = nvcMapped + first * #NEON_VK_CHROME_VERTEX_BYTES
      While i < nvcPathCount
        nvcLineRecordAt(p, nvcPathX[i], nvcPathY[i], nvcPathX[i + 1], nvcPathY[i + 1])
        p = p + 32 : i = i + 2
      Wend
      nvcVertices = nvcVertices + needed
      rc = nvcLineStreamDraw(first, nvcPathCount / 2, colour)
    EndIf
  EndIf
  nvcPathKind = #NVC_PATH_NONE : nvcPathCount = 0 : nvcPathError = 0
  ProcedureReturn rc
EndProcedure

; Vulkan scissors use framebuffer coordinates. Legal negative/out-of-bounds
; rectangles are intersected in signed 64-bit arithmetic, preventing x+w
; overflow; an empty intersection becomes the Vulkan zero-size collapse.
Procedure NeonVkChromeScissorSet(x.i, y.i, w.i, h.i)
  Define x0.q : Define y0.q : Define spanX.q : Define spanY.q
  If nvcBoxBatchActive <> 0
    nvcFail(#NEON_VK_CHROME_ERR_STATE)
    ProcedureReturn
  EndIf
  nvcClipOn = 1
  x0 = x : y0 = y : spanX = w : spanY = h
  If w <= 0 Or h <= 0
    nvcClipX = 0 : nvcClipY = 0 : nvcClipW = 0 : nvcClipH = 0
    ProcedureReturn
  EndIf
  ; Clip negative origins by subtracting from the positive span before doing
  ; any endpoint addition. This stays defined even for hostile INT64 extrema.
  If x0 < 0
    If x0 <= (0 - spanX) : spanX = 0 : Else : spanX = spanX + x0 : EndIf
    x0 = 0
  EndIf
  If y0 < 0
    If y0 <= (0 - spanY) : spanY = 0 : Else : spanY = spanY + y0 : EndIf
    y0 = 0
  EndIf
  If x0 >= nvcWidth Or y0 >= nvcHeight Or spanX <= 0 Or spanY <= 0
    nvcClipX = 0 : nvcClipY = 0 : nvcClipW = 0 : nvcClipH = 0
  Else
    If spanX > (nvcWidth - x0) : spanX = nvcWidth - x0 : EndIf
    If spanY > (nvcHeight - y0) : spanY = nvcHeight - y0 : EndIf
    If nvcRotation = 90
      nvcClipX = nvcLogicalH - (y0 + spanY) : nvcClipY = x0
      nvcClipW = spanY : nvcClipH = spanX
    ElseIf nvcRotation = 180
      nvcClipX = nvcLogicalW - (x0 + spanX) : nvcClipY = nvcLogicalH - (y0 + spanY)
      nvcClipW = spanX : nvcClipH = spanY
    ElseIf nvcRotation = 270
      nvcClipX = y0 : nvcClipY = nvcLogicalW - (x0 + spanX)
      nvcClipW = spanY : nvcClipH = spanX
    Else
      nvcClipX = x0 : nvcClipY = y0 : nvcClipW = spanX : nvcClipH = spanY
    EndIf
  EndIf
EndProcedure

Procedure NeonVkChromeScissorClear()
  If nvcBoxBatchActive <> 0
    nvcFail(#NEON_VK_CHROME_ERR_STATE)
    ProcedureReturn
  EndIf
  nvcClipOn = 0
  nvcClipX = 0 : nvcClipY = 0 : nvcClipW = nvcPhysicalW : nvcClipH = nvcPhysicalH
EndProcedure

Declare.i nvcFramePublish()

Procedure.i nvcEndSection(publish.i)
  Define rc.i
  If nvcReady = 0 Or nvcInFrame = 0 Or nvcLent <> 0 Or nvcRetainedBatchActive <> 0 Or nvcGridBatchActive <> 0 Or nvcBoxBatchActive <> 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  ; CLEAR and LOAD sections both support zero draws. A transparent dummy
  ; draw would consume capacity and is unnecessary for preserving sections.
  vkCmdEndRenderPass(nvcCommand)
  If nvcMapped <> 0
    vkUnmapMemory(nvcDevice, nvcVertexMemory) : nvcMapped = 0
  EndIf
  nvcSubmitStage = 1 : nvcSubmitRc = rc
  If rc = #VK_SUCCESS : rc = vkEndCommandBuffer(nvcCommand) : nvcSubmitRc = rc : EndIf
  If rc = #VK_SUCCESS
    nvcSubmitNoWait = Bool(publish<>0 And nvcAsync<>0)
    rc = nvcSubmitAndWait()
    nvcSubmitNoWait = 0
  EndIf
  nvcInFrame = 0
  If rc <> #VK_SUCCESS : ProcedureReturn nvcFail(rc) : EndIf
  If publish=0 : ProcedureReturn #VK_SUCCESS : EndIf
  If nvcAsync <> 0
    nvcFramePending = 1                            ; NeonVkChromeFinish waits for it and publishes it
    ProcedureReturn #VK_SUCCESS
  EndIf
  ProcedureReturn nvcFramePublish()
EndProcedure

Procedure.i NeonVkChromeEnd()
  ProcedureReturn nvcEndSection(1)
EndProcedure

; Submit the parent section synchronously without a display token. On an
; uncertain failure, recording is quarantined until checked destruction.
Procedure.i NeonVkChromeSuspend()
  Define rc.i,i.i
  If nvcReady=0 Or nvcInFrame=0 Or nvcFrameAbortable=0 Or nvcSuspended<>0 Or nvcFramePending<>0 Or nvdPresentPending()<>0 Or nvcExternalProducerQuarantined<>0 Or nvcRetainedBatchActive<>0 Or nvcGridBatchActive<>0 Or nvcBoxBatchActive<>0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  If nvcContinuationPass=0
    rc=AnvilVkRenderPassContinuationCreate(nvcDevice,nvcRenderPass,@nvcContinuationPass)
    If rc<>0 : ProcedureReturn nvcFail(rc) : EndIf
  EndIf
  If nvdWsiSuspendAllowed(nvcDevice,nvcTargetGeneration)=0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  nvcSuspendedTarget\wsi=nvdWsiEnabled()
  nvcSuspendedTarget\device=nvcDevice : nvcSuspendedTarget\renderPass=nvcRenderPass
  nvcSuspendedTarget\framebuffer=nvcFramebuffer
  nvcSuspendedTarget\logicalW=nvcLogicalW : nvcSuspendedTarget\logicalH=nvcLogicalH
  nvcSuspendedTarget\physicalW=nvcPhysicalW : nvcSuspendedTarget\physicalH=nvcPhysicalH
  nvcSuspendedTarget\pitch=nvcPitch : nvcSuspendedTarget\rotation=nvcRotation
  nvcSavedVertices=nvcVertices
  nvcSavedExternalVertices=nvcExternalVertices
  nvcSavedDrawCount=nvcDrawCount
  nvcSavedFlatDraws=nvcFlatDraws
  nvcSavedFlatVertices=nvcFlatVertices
  nvcSavedTexDraws=nvcTexDraws
  nvcSavedTexVertices=nvcTexVertices
  nvcSavedBoxes=nvcBoxes
  nvcSavedGlyphs=nvcGlyphs
  nvcSavedRuns=nvcRuns
  nvcSavedTexGlyphs=nvcTexGlyphs
  nvcSavedClipped=nvcClipped
  nvcSavedClipOn=nvcClipOn
  nvcSavedClipX=nvcClipX
  nvcSavedClipY=nvcClipY
  nvcSavedClipW=nvcClipW
  nvcSavedClipH=nvcClipH
  nvcSavedViewportX=nvcViewportX
  nvcSavedViewportY=nvcViewportY
  nvcSavedViewportW=nvcViewportW
  nvcSavedViewportH=nvcViewportH
  nvcSavedPathKind=nvcPathKind
  nvcSavedPathCount=nvcPathCount
  nvcSavedPathError=nvcPathError
  nvcSavedAsync=nvcAsync
  nvcSavedAtlasRasterCountAtFrame=nvcAtlasRasterCountAtFrame
  nvcSavedAtlasUploadAtFrame=nvcAtlasUploadAtFrame
  For i=0 To nvcPathCount-1
    nvcSavedPathX[i]=nvcPathX[i] : nvcSavedPathY[i]=nvcPathY[i]
  Next
  rc=nvcEndSection(0)
  If rc<>0
    If nvcFrameAbortable=0 : nvcReady=0 : EndIf
    ProcedureReturn rc
  EndIf
  nvcSuspended=1
  rc=nvdWsiSuspend(nvcDevice,nvcTargetGeneration)
  If rc<>0 : nvcReady=0 : ProcedureReturn nvcFail(rc) : EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure

; Idle scopes retain acquisition but do not record or publish a parent frame.
Procedure.i NeonVkChromeSuspendIdle()
  Protected rc.i
  If nvcSuspended<>0 Or nvcExternalProducerQuarantined<>0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  If nvdWsiSuspendAllowed(nvcDevice,nvcTargetGeneration)=0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  rc=NeonVkChromeTargetSnapshot(@nvcSuspendedTarget,SizeOf(NeonVkTargetInfo))
  If rc<>0 : ProcedureReturn rc : EndIf
  rc=nvdWsiSuspend(nvcDevice,nvcTargetGeneration)
  If rc<>0 : ProcedureReturn nvcFail(rc) : EndIf
  nvcSuspended=2
  ProcedureReturn #VK_SUCCESS
EndProcedure
Procedure.i NeonVkChromeResumeIdle()
  Protected rc.i
  If nvcSuspended<>2 Or nvcDevice<>nvcSuspendedTarget\device Or nvcRenderPass<>nvcSuspendedTarget\renderPass Or nvcFramebuffer<>nvcSuspendedTarget\framebuffer Or nvcLogicalW<>nvcSuspendedTarget\logicalW Or nvcLogicalH<>nvcSuspendedTarget\logicalH Or nvcPhysicalW<>nvcSuspendedTarget\physicalW Or nvcPhysicalH<>nvcSuspendedTarget\physicalH Or nvcPitch<>nvcSuspendedTarget\pitch Or nvcRotation<>nvcSuspendedTarget\rotation
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  If nvcReady=0 Or nvcInFrame<>0 Or nvcFrameAbortable<>0 Or nvcFramePending<>0 Or nvdPresentPending()<>0 Or nvcExternalProducerQuarantined<>0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  rc=nvdWsiResume(nvcDevice,nvcTargetGeneration)
  If rc<>0 : ProcedureReturn nvcFail(rc) : EndIf
  nvcSuspended=0
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i NeonVkChromeSuspended()
  ProcedureReturn nvcSuspended
EndProcedure

; The target owner restores the parent binding first. Child contents, even
; on another same-sized framebuffer, cannot be mistaken for that parent.
Procedure.i NeonVkChromeResume()
  Define rc.i,i.i
  If nvcSuspended<>1 Or nvcDevice<>nvcSuspendedTarget\device Or nvcRenderPass<>nvcSuspendedTarget\renderPass Or nvcFramebuffer<>nvcSuspendedTarget\framebuffer Or nvcLogicalW<>nvcSuspendedTarget\logicalW Or nvcLogicalH<>nvcSuspendedTarget\logicalH Or nvcPhysicalW<>nvcSuspendedTarget\physicalW Or nvcPhysicalH<>nvcSuspendedTarget\physicalH Or nvcPitch<>nvcSuspendedTarget\pitch Or nvcRotation<>nvcSuspendedTarget\rotation
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  If nvcReady=0 Or nvcInFrame<>0 Or nvcFrameAbortable<>0 Or nvcFramePending<>0 Or nvdPresentPending()<>0 : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  rc=nvdWsiResume(nvcDevice,nvcTargetGeneration)
  If rc<>0 : ProcedureReturn nvcFail(rc) : EndIf
  rc=nvcBeginPass(0,nvcContinuationPass)
  If rc<>0 : ProcedureReturn rc : EndIf
  rc=NeonVkChromeViewportSet(nvcSavedViewportX,nvcSavedViewportY,nvcSavedViewportW,nvcSavedViewportH)
  If rc<>0 : nvcReady=0 : ProcedureReturn rc : EndIf
  nvcVertices=nvcSavedVertices
  nvcExternalVertices=nvcSavedExternalVertices
  nvcFillUsed=0                                    ; what the frame had before is submitted and done
  nvcDrawCount=nvcSavedDrawCount
  nvcFlatDraws=nvcSavedFlatDraws
  nvcFlatVertices=nvcSavedFlatVertices
  nvcTexDraws=nvcSavedTexDraws
  nvcTexVertices=nvcSavedTexVertices
  nvcBoxes=nvcSavedBoxes
  nvcGlyphs=nvcSavedGlyphs
  nvcRuns=nvcSavedRuns
  nvcTexGlyphs=nvcSavedTexGlyphs
  nvcClipped=nvcSavedClipped
  nvcClipOn=nvcSavedClipOn
  nvcClipX=nvcSavedClipX
  nvcClipY=nvcSavedClipY
  nvcClipW=nvcSavedClipW
  nvcClipH=nvcSavedClipH
  nvcViewportX=nvcSavedViewportX
  nvcViewportY=nvcSavedViewportY
  nvcViewportW=nvcSavedViewportW
  nvcViewportH=nvcSavedViewportH
  nvcPathKind=nvcSavedPathKind
  nvcPathCount=nvcSavedPathCount
  nvcPathError=nvcSavedPathError
  nvcAsync=nvcSavedAsync
  nvcAtlasRasterCountAtFrame=nvcSavedAtlasRasterCountAtFrame
  nvcAtlasUploadAtFrame=nvcSavedAtlasUploadAtFrame
  For i=0 To nvcPathCount-1
    nvcPathX[i]=nvcSavedPathX[i] : nvcPathY[i]=nvcSavedPathY[i]
  Next
  ; Geometry caches refer to child-owned buffer contents. Rebuild them from
  ; the restored path instead of reusing the child's cached outline ranges.
  nvcOutlineResetFrame()
  nvcParticlePrepared=0 : nvcParticleUploaded=0
  nvcSuspended=0
  ProcedureReturn #VK_SUCCESS
EndProcedure

; Cancel an unpublished suspended parent only after all child work is idle.
Procedure.i NeonVkChromeCancelSuspended()
  Define rc.i
  If nvcSuspended=0 : ProcedureReturn #VK_SUCCESS : EndIf
  If nvcInFrame<>0 Or nvcFrameAbortable<>0 Or nvcFramePending<>0 Or nvdPresentPending()<>0 Or nvcExternalProducerQuarantined<>0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  rc=vkDeviceWaitIdle(nvcDevice)
  If rc<>0 : ProcedureReturn nvcFail(rc) : EndIf
  If nvcSuspendedTarget\wsi<>0
    rc=nvdWsiRollback()
    If rc<>0 : ProcedureReturn nvcFail(rc) : EndIf
    rc=nvdWsiCancelSuspended()
    If rc<>0 : ProcedureReturn nvcFail(rc) : EndIf
  EndIf
  nvcSuspended=0
  ProcedureReturn #VK_SUCCESS
EndProcedure

; A FRAME FINISHED LATER (2026-10-14, for 60 fps). With NeonVkChromeAsync(1), NeonVkChromeEnd submits
; the frame and returns while the GPU draws it; NeonVkChromeFinish waits for it and publishes it as End
; does. Between the two the caller may do anything that does not touch the frame's resources - the
; command buffer and the vertex memory are the GPU's until Finish - and Begin refuses until then.
Procedure.i NeonVkChromeAsync(on.i)
  If nvcFramePending <> 0 Or nvcInFrame <> 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  nvcAsync = 0
  If on <> 0
    nvcAsync = 1
  EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i NeonVkChromeFramePending()
  ProcedureReturn nvcFramePending
EndProcedure

Procedure.i NeonVkChromeOtherPending()
  ProcedureReturn nvcOtherPending
EndProcedure

; The graphics unit has been stopped and the device is lost (AnvilVkDeviceAbandon): no frame is on its way any more, none can
; be recorded, and nobody's claim on the device stands. What is left is to take the renderer down (NeonVkChromeDestroyChecked).
Procedure NeonVkChromeLost()
  If nvcLent <> 0 Or nvcPrelude <> 0 : nvcGlassLeft() : EndIf
  ; What is recorded holds on to the framebuffers and pictures it names.
  If nvcCommand <> 0 : vkResetCommandBuffer(nvcCommand, 0) : EndIf
  If nvcOtherCommand <> 0 : vkResetCommandBuffer(nvcOtherCommand, 0) : EndIf
  nvcReady = 0 : nvcInFrame = 0 : nvcFrameAbortable = 0 : nvcPrelude = 0
  nvcFramePending = 0 : nvcOtherPending = 0
  nvcResourceOwners = 0 : nvcExternalProducerAttached = 0 : nvcExternalProducerQuarantined = 0
EndProcedure

; Waits for the frame End submitted and publishes it. Nothing pending: at once.
Procedure.i NeonVkChromeFinishWithin(timeoutNs.i)
  Define rc.i, fenceHandle.i
  If nvcFramePending = 0
    ProcedureReturn #VK_SUCCESS
  EndIf
  nvcSubmitStage = 4
  fenceHandle = nvcFence
  rc = vkWaitForFences(nvcDevice, 1, @fenceHandle, 1, timeoutNs)
  nvcSubmitRc = rc
  If rc <> #VK_SUCCESS : ProcedureReturn nvcFail(rc) : EndIf
  ; A failed wait does not establish completion. Keep the submitted frame's
  ; resources owned and Begin refused until a later wait actually succeeds.
  nvcFramePending = 0
  ProcedureReturn nvcFramePublish()
EndProcedure

Procedure.i NeonVkChromeFinish()
  ProcedureReturn NeonVkChromeFinishWithin(#NEON_VK_CHROME_WAIT_NS)
EndProcedure

; For the end: waits for the frame before the one that is being recorded, when there is one. It is not published.
Procedure.i NeonVkChromeFinishOther()
  Define rc.i, fenceHandle.i
  If nvcOtherPending = 0 : ProcedureReturn #VK_SUCCESS : EndIf
  fenceHandle = nvcOtherFence
  rc = vkWaitForFences(nvcDevice, 1, @fenceHandle, 1, #NEON_VK_CHROME_WAIT_NS)
  If rc <> #VK_SUCCESS : ProcedureReturn nvcFail(rc) : EndIf
  nvcOtherPending = 0
  ProcedureReturn #VK_SUCCESS
EndProcedure

; One look at the frame the graphics unit has, without waiting: 1 it is done, or there is none; 0 not yet; otherwise
; what went wrong, and the frame stays the unit's. NeonVkChromeFramePublish then does what Finish does behind its wait.
Procedure.i NeonVkChromeFramePoll()
  Define rc.i, fenceHandle.i
  If nvcFramePending = 0 And nvcOtherPending = 0 : ProcedureReturn 1 : EndIf
  fenceHandle = nvcFence
  If nvcOtherPending <> 0 : fenceHandle = nvcOtherFence : EndIf
  rc = vkGetFenceStatus(nvcDevice, fenceHandle)
  If rc = #VK_NOT_READY : ProcedureReturn 0 : EndIf
  If rc <> #VK_SUCCESS
    nvcSubmitStage = 4 : nvcSubmitRc = rc
    nvcFail(rc)
    If rc > 0 : rc = #NEON_VK_CHROME_ERR_VULKAN : EndIf
    ProcedureReturn rc
  EndIf
  If nvcOtherPending <> 0
    nvcOtherPending = 0
    vkResetCommandBuffer(nvcOtherCommand, 0)      ; its draws go back to the driver's tables now, not at its next frame
  EndIf
  nvcFramePending = 0
  ProcedureReturn 1
EndProcedure

Procedure.i nvcFramePublish()
  nvcNextFrameSequence = nvcNextFrameSequence + 1
  If nvdWsiEnabled() <> 0
    If nvdWsiMarkReady() <> #VK_SUCCESS : nvdWsiRollback() : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
    If nvdWsiReserve() <> #VK_SUCCESS : nvdWsiRollback() : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
    If nvdWsiCommit() <> #VK_SUCCESS : nvdWsiRollback() : ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE) : EndIf
  EndIf
  If nvdPresentPublish(nvcTargetGeneration, nvcFramebuffer, nvcNextFrameSequence, nvcLogicalW, nvcLogicalH, nvcPhysicalW, nvcPhysicalH, nvcPitch, nvcRotation) = 0
    If nvdWsiEnabled() <> 0 : nvdWsiRollback() : EndIf
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure
Procedure.i NeonVkChromeFramePublish()
  ProcedureReturn nvcFramePublish()
EndProcedure

; Discard only an unsubmitted frame, including a failed End before QueueSubmit.
; A queue-submit attempt clears nvcFrameAbortable before it can be ambiguous.
Procedure.i NeonVkChromeAbort()
  Define rc.i
  If nvcReady = 0 Or nvcFrameAbortable = 0 Or nvcCommand = 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  rc = vkResetCommandBuffer(nvcCommand, 0)
  If rc <> #VK_SUCCESS : ProcedureReturn nvcFail(rc) : EndIf
  If nvcMapped <> 0
    vkUnmapMemory(nvcDevice, nvcVertexMemory) : nvcMapped = 0
  EndIf
  nvcInFrame = 0 : nvcFrameAbortable = 0 : nvcPrelude = 0
  nvcGlassLeft()
  nvcVertices = 0 : nvcExternalVertices = 0 : nvcDrawCount = 0
  nvcBudgetReset()
  nvcGridBatchActive = 0 : nvcBoxBatchActive = 0
  nvcGridBatchFirst = 0 : nvcBoxBatchFirst = 0 : nvcBoxBatchCount = 0
  nvcRetainedBatchActive = 0 : nvcRetainedBatchCount = 0
  nvcPathKind = #NVC_PATH_NONE : nvcPathCount = 0 : nvcPathError = 0
  nvcOutlineResetFrame()
  nvcSubmitStage = 0 : nvcSubmitRc = #VK_SUCCESS
  nvcError = 0
  ProcedureReturn #VK_SUCCESS
EndProcedure

; Status-bearing teardown for ownership transitions. A refusal retains resource
; handles so the owner can retry; the legacy void entry point remains below.
Procedure.i NeonVkChromeDestroyChecked()
  Define cmd.i, slot.i
  Define idleRc.i, rollbackRc.i
  If nvcExternalProducerAttached <> 0 Or nvcExternalProducerQuarantined <> 0 Or nvcResourceOwners <> 0
    ProcedureReturn nvcFail(#NEON_VK_CHROME_ERR_STATE)
  EndIf
  ; Stop new recording immediately, but retain callbacks, mapped memory and
  ; presentation ownership until both completion and rollback are established.
  nvcReady = 0 : nvcInFrame = 0
  If nvcDevice <> 0
    idleRc = vkDeviceWaitIdle(nvcDevice)
    If idleRc <> #VK_SUCCESS
      ProcedureReturn nvcFail(idleRc)
    EndIf
  EndIf
  rollbackRc = nvdWsiRollback()
  If rollbackRc <> #VK_SUCCESS : ProcedureReturn nvcFail(rollbackRc) : EndIf
  rollbackRc=nvdWsiCancelSuspended()
  If rollbackRc<>#VK_SUCCESS : ProcedureReturn nvcFail(rollbackRc) : EndIf
  nvdPresentClear()
  nvcBoxBatchActive = 0 : nvcBoxBatchCount = 0
  nvcRetainedBatchActive = 0 : nvcRetainedBatchCount = 0
  If nvcHooksInstalled <> 0
    NeonDrawBackendClear()
    nvcHooksInstalled = 0
  EndIf
  If nvcMapped <> 0 And nvcDevice <> 0 And nvcVertexMemory <> 0
    vkUnmapMemory(nvcDevice, nvcVertexMemory)
  EndIf
  nvcMapped = 0 : nvcInFrame = 0 : nvcFrameAbortable = 0 : nvcReady = 0
  nvcPathKind = #NVC_PATH_NONE : nvcPathCount = 0 : nvcPathError = 0
  If nvcDevice <> 0
    nvcImageSpriteRelease(nvcAtlasPendingSet, nvcAtlasPendingView, nvcAtlasPendingImage, nvcAtlasPendingMemory)
    If nvcImageSpritePendingStage <> 0 : vkDestroyBuffer(nvcDevice, nvcImageSpritePendingStage, 0) : EndIf
    If nvcImageSpritePendingStageMemory <> 0 : vkFreeMemory(nvcDevice, nvcImageSpritePendingStageMemory, 0) : EndIf
    nvcImageSpriteRelease(nvcImageSpritePendingSet, nvcImageSpritePendingView, nvcImageSpritePendingImage, nvcImageSpritePendingMemory)
    nvcImageSpriteRelease(nvcImageSpriteSet, nvcImageSpriteView, nvcImageSpriteImage, nvcImageSpriteMemory)
    nvcParticlePaletteRelease()
    For slot = 2 To #NVC_MULTI_SPRITE_MAX
      nvcImageSpriteRelease(nvcImageSpriteSets[slot], nvcImageSpriteViews[slot], nvcImageSpriteImages[slot], nvcImageSpriteMemories[slot])
    Next
    If nvcContinuationPass<>0 : vkDestroyRenderPass(nvcDevice,nvcContinuationPass,0) : EndIf
    nvcContinuationPass=0 : nvcSuspended=0
    nvcOutlineRelease()
    nvcGlassGone()
    nvcShapesGone()
    nvcOtherRelease()
    nvcLineStreamRelease()
    If nvcRetroPipeline <> 0 : vkDestroyPipeline(nvcDevice, nvcRetroPipeline, 0) : EndIf
    If nvcFanPipeline <> 0 : vkDestroyPipeline(nvcDevice, nvcFanPipeline, 0) : EndIf
    If nvcPipeline <> 0 : vkDestroyPipeline(nvcDevice, nvcPipeline, 0) : EndIf
    If nvcPipelineLayout <> 0 : vkDestroyPipelineLayout(nvcDevice, nvcPipelineLayout, 0) : EndIf
    If nvcDescriptorPool <> 0 : vkDestroyDescriptorPool(nvcDevice, nvcDescriptorPool, 0) : EndIf
    If nvcSetLayout <> 0 : vkDestroyDescriptorSetLayout(nvcDevice, nvcSetLayout, 0) : EndIf
    If nvcLinearSampler <> 0 : vkDestroySampler(nvcDevice, nvcLinearSampler, 0) : EndIf
    If nvcSampler <> 0 : vkDestroySampler(nvcDevice, nvcSampler, 0) : EndIf
    If nvcAtlasView <> 0 : vkDestroyImageView(nvcDevice, nvcAtlasView, 0) : EndIf
    If nvcAtlasUploadMapped <> 0 And nvcUploadMemory <> 0
      vkUnmapMemory(nvcDevice, nvcUploadMemory) : nvcAtlasUploadMapped = 0
    EndIf
    If nvcUploadBuffer <> 0 : vkDestroyBuffer(nvcDevice, nvcUploadBuffer, 0) : EndIf
    If nvcUploadMemory <> 0 : vkFreeMemory(nvcDevice, nvcUploadMemory, 0) : EndIf
    If nvcAtlasImage <> 0 : vkDestroyImage(nvcDevice, nvcAtlasImage, 0) : EndIf
    If nvcAtlasMemory <> 0 : vkFreeMemory(nvcDevice, nvcAtlasMemory, 0) : EndIf
    If nvcUniformBuffer <> 0 : vkDestroyBuffer(nvcDevice, nvcUniformBuffer, 0) : EndIf
    If nvcUniformMemory <> 0 : vkFreeMemory(nvcDevice, nvcUniformMemory, 0) : EndIf
    If nvcVertexBuffer <> 0 : vkDestroyBuffer(nvcDevice, nvcVertexBuffer, 0) : EndIf
    If nvcVertexMemory <> 0 : vkFreeMemory(nvcDevice, nvcVertexMemory, 0) : EndIf
    If nvcFence <> 0 : vkDestroyFence(nvcDevice, nvcFence, 0) : EndIf
    If nvcCommand <> 0 And nvcCommandPool <> 0
      cmd = nvcCommand
      vkFreeCommandBuffers(nvcDevice, nvcCommandPool, 1, @cmd)
    EndIf
  EndIf
  nvcCommand = 0 : nvcFence = 0 : nvcPipeline = 0 : nvcRetroPipeline = 0 : nvcFanPipeline = 0 : nvcPipelineLayout = 0
  nvcDescriptorSet = 0 : nvcDescriptorPool = 0 : nvcSetLayout = 0
  nvcImageSpriteSet = 0 : nvcImageSpriteView = 0 : nvcImageSpriteImage = 0 : nvcImageSpriteMemory = 0
  nvcImageSpriteW = 0 : nvcImageSpriteH = 0 : nvcImageSpriteGeneration = 0
  For slot = 2 To #NVC_MULTI_SPRITE_MAX
    nvcImageSpriteSets[slot] = 0 : nvcImageSpriteViews[slot] = 0
    nvcImageSpriteImages[slot] = 0 : nvcImageSpriteMemories[slot] = 0
    nvcImageSpriteWidths[slot] = 0 : nvcImageSpriteHeights[slot] = 0
    nvcImageSpriteGenerations[slot] = 0
  Next
  nvcAtlasPendingImage = 0 : nvcAtlasPendingMemory = 0 : nvcAtlasPendingView = 0 : nvcAtlasPendingSet = 0
  nvcImageSpritePendingImage = 0 : nvcImageSpritePendingMemory = 0 : nvcImageSpritePendingView = 0 : nvcImageSpritePendingSet = 0
  nvcImageSpritePendingStage = 0 : nvcImageSpritePendingStageMemory = 0
  nvcParticleImage = 0 : nvcParticleMemory = 0 : nvcParticleView = 0 : nvcParticleSet = 0
  nvcParticleStage = 0 : nvcParticleStageMemory = 0 : nvcParticleMapped = 0
  nvcParticleCount = 0 : nvcParticlePrepared = 0
  nvcParticleUploaded = 0 : nvcParticleStageSafe = 0
  nvcParticleTargetGeneration = 0 : nvcParticleLogicalW = 0 : nvcParticleLogicalH = 0
  nvcLinearSampler = 0
  nvcSampler = 0 : nvcAtlasView = 0 : nvcAtlasImage = 0 : nvcAtlasMemory = 0
  nvcUploadBuffer = 0 : nvcUploadMemory = 0
  nvcUniformBuffer = 0 : nvcUniformMemory = 0 : nvcVertexBuffer = 0 : nvcVertexMemory = 0
  nvcPhysical = 0 : nvcDevice = 0 : nvcQueue = 0 : nvcCommandPool = 0
  nvcRenderPass = 0 : nvcFramebuffer = 0 : nvcWidth = 0 : nvcHeight = 0
  nvcLogicalW = 0 : nvcLogicalH = 0 : nvcPhysicalW = 0 : nvcPhysicalH = 0 : nvcPitch = 0 : nvcRotation = 0
  nvcViewportX = 0 : nvcViewportY = 0 : nvcViewportW = 0 : nvcViewportH = 0
  nvcMaxQuads = 0 : nvcMaxVertexQuads = 0 : nvcVertices = 0 : nvcExternalVertices = 0 : nvcDrawCount = 0
  nvcBudgetReset()
  nvcGridBatchActive = 0 : nvcGridBatchFirst = 0 : nvcGridBatchSlot = -1 : nvcGridBatchGeneration = 0
  nvcAtlasW = 0 : nvcAtlasH = 0 : nvcAtlasBaseW = 0 : nvcAtlasBaseH = 0 : nvcAtlasBytes = 0
  nvcAtlasUploadMapped = 0 : nvcAtlasUploadCount = 0 : nvcAtlasUploadAtFrame = 0 : nvcAtlasRasterCountAtFrame = 0
  nvcAtlasPartialUploadCount = 0 : nvcAtlasFullUploadCount = 0 : nvcAtlasLastUploadBytes = 0
  nvcAtlasGeneration = 0 : nvcAtlasFaulted = 0
  nvcTTCount = 0 : nvcTTDirty = 0 : nvcTTNextX = 32 : nvcTTNextY = 1 : nvcTTRowH = 0
  nvcTTCacheEpoch = nvcTTCacheEpoch + 1
  nvcTTForceFull = 0 : nvcTTDirtyRectValid = 0
  nvcTTDirtyLeft = 0 : nvcTTDirtyTop = 0 : nvcTTDirtyRight = 0 : nvcTTDirtyBottom = 0
  For slot = 0 To #NVC_TT_INDEX_SIZE - 1 : nvcTTIndex[slot] = 0 : Next
  nvcTTCacheHits = 0 : nvcTTCacheMisses = 0
  nvcTargetGeneration = 0
  nvcExternalProducerAttached = 0 : nvcExternalProducerQuarantined = 0
  nvcResourceOwners = 0
  ; A new renderer must not inherit a submitted-frame marker from this one.
  ; This runs only after successful idle and resource release.
  ; Nor does it inherit NeonVkChromeAsync: its owner may be one that publishes at End.
  nvcFramePending = 0 : nvcSubmitNoWait = 0 : nvcAsync = 0
  nvcOtherPending = 0 : nvcOverlap = 0 : nvcPrelude = 0 : nvcLent = 0
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure NeonVkChromeDestroy()
  NeonVkChromeDestroyChecked()
EndProcedure

; Optional public Neon lifecycle for a caller that already created Chrome
; against its own Vulkan device and target. The native V3D context remains the
; hardware executor underneath the Pi 4 Vulkan backend. The caller consumes
; each present intent and destroys its Vulkan objects after NeonShutdown;
; NeonLifecyclePreparedOwnerPending then names the returned native context.
Procedure.i nvcLifecycleInit()
  If nvcReady = 0 Or nvcInFrame <> 0 Or nvcHooksInstalled = 0 Or NeonDrawBackendActive() = 0 Or NeonVkChromePresentPending() <> 0
    ProcedureReturn #NEON_ERR_BACKEND
  EndIf
  ProcedureReturn #NEON_OK
EndProcedure

Procedure.i nvcLifecycleBegin(colour.i)
  If nvcReady = 0 Or nvcInFrame <> 0 Or NeonVkChromePresentPending() <> 0
    ProcedureReturn #NEON_ERR_BACKEND
  EndIf
  nvcLifecycleClear[0] = GraphicsF32RatioBits(Neon_R(colour), 255)
  nvcLifecycleClear[1] = GraphicsF32RatioBits(Neon_G(colour), 255)
  nvcLifecycleClear[2] = GraphicsF32RatioBits(Neon_B(colour), 255)
  nvcLifecycleClear[3] = GraphicsF32RatioBits(Neon_A(colour), 255)
  If NeonVkChromeBegin(@nvcLifecycleClear[0]) <> #VK_SUCCESS
    ProcedureReturn #NEON_ERR_BACKEND
  EndIf
  ProcedureReturn #NEON_OK
EndProcedure

Procedure.i nvcLifecycleEnd()
  If nvcReady = 0 Or nvcInFrame = 0
    ProcedureReturn #NEON_ERR_BACKEND
  EndIf
  If NeonVkChromeEnd() <> #VK_SUCCESS
    ProcedureReturn #NEON_ERR_BACKEND
  EndIf
  If nvcAsync <> 0                                ; submitted, not yet published: NeonVkChromeFinish does that
    If nvcFramePending <> 1 : ProcedureReturn #NEON_ERR_BACKEND : EndIf
  ElseIf NeonVkChromePresentPending() <> 1
    ProcedureReturn #NEON_ERR_BACKEND
  EndIf
  ProcedureReturn #NEON_OK
EndProcedure

Procedure.i nvcLifecycleShutdown()
  If nvcInFrame <> 0 : ProcedureReturn #NEON_ERR_BACKEND : EndIf
  If nvcExternalProducerAttached <> 0 Or nvcExternalProducerQuarantined <> 0 Or nvcResourceOwners <> 0 : ProcedureReturn #NEON_ERR_BACKEND : EndIf
  If NeonVkChromeDestroyChecked() <> #VK_SUCCESS
    ProcedureReturn #NEON_ERR_BACKEND
  EndIf
  If nvcReady <> 0 Or nvcDevice <> 0 Or nvcCommand <> 0 Or NeonDrawBackendActive() <> 0 Or NeonVkChromePresentPending() <> 0
    ProcedureReturn #NEON_ERR_BACKEND
  EndIf
  ProcedureReturn #NEON_OK
EndProcedure



XIncludeFile "Anvil/Graphics/Vulkan/neon_vk_particles.pbi"
