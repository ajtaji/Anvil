; Shared resident service state; include after the Neon font/sprite port types.
Global avsLogicalW.i,avsLogicalH.i
Global avsCopyDmaTicks.i,avsCopyCleanTicks.i,avsCopyPublishTicks.i
Global avsContext.i, avsEpoch.i, avsReady.i, avsFrame.i, avsFontCount.i, avsError.i
Global Dim avsFont.NeonVkPortFontRef[32]
Global Dim avsSprite.NeonVkPortSpriteRef[#NEON_SERVICE_MAX_SPRITES]
Global Dim avsSpriteHandle.i[#NEON_SERVICE_MAX_SPRITES]
Global avsSpriteClock.i,avsBatch.i
Global Dim avsOwnedFont.i[#NEON_SERVICE_MAX_FONT_ASSETS]
Global avsPreviousFont.i=-1,avsPreviousFontGeneration.i
Global avsParticleReady.i,avsParticleCount.i
Global avsParticleCameraX.f,avsParticleCameraY.f,avsParticleCameraZoom.f
Global avsEndFrames.i,avsEndFailed.i,avsEndWorstFrame.i,avsEndWorstRc.i
Global avsPending.i, avsPendingTicks.i, avsLaterFrames.i     ; a frame that is shown later: see avsShowPending
; Set by the board that runs this service on a core of its own (RaspberryPi4/Board/draw_core.pi4), 0 anywhere else.
Global avsOverlap.i                                          ; 1: a frame may be recorded while the one before is drawn
Global avsAsked.i, avsPendingAt.i, avsFenceAt.i, avsWaitTicks.i  ; the pending frame waits for the panel only; when it was handed over, when it was drawn; time spent waiting
Global avsLent.i, avsLentLo.i, avsLentHi.i                   ; 1: what a request may point at has been looked at already, and is this
Global avsGlassTicks.i, avsGlassLast.i, avsGlassAll.i        ; what glass took: of the frame in hand, the last whole one, all of them
Global Dim avsPicture.i[#NEON_SERVICE_MAX_PICTURES], avsPictureClock.i  ; the numbers of the pictures that are kept
Global avsLater.i                                            ; 1: the program has asked for it (#NEON_SERVICE_LATER_SET)
; What the program that has the screen was refused: how many requests, and the first of them - which request,
; on which frame, with what answer. A program that stops for a refusal hands back a number; this says of what.
Global avsRefused.i, avsRefusedOp.i, avsRefusedRc.i, avsRefusedFrame.i
Global Dim avsEndTotal.i[6]
Global Dim avsEndWorst.i[6]

