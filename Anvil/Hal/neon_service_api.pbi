; SPDX-License-Identifier: MIT
; Pure payload/monitor contract. No device, driver or renderer implementation.
; Candidate query uses console slot38 at service ABI1.8; old tables refuse.
; This header does not imply that a resident provider has been installed.
#NEON_SERVICE_SLOT = 38
#NEON_SERVICE_ABI_MAJOR = 1
#NEON_SERVICE_ABI_MINOR = 8
#NEON_SERVICE_MAGIC = $315350414E4F454E
#NEON_SERVICE_MAJOR = 1
#NEON_SERVICE_MINOR = 0
#NEON_SERVICE_VULKAN = 1
#NEON_SERVICE_FONT_REFS = 2
#NEON_SERVICE_SPRITES = 4
#NEON_SERVICE_FONT_BYTES = 8
#NEON_SERVICE_PARTICLES = 16
#NEON_SERVICE_MAPPING = 32
#NEON_SERVICE_MAPPING_MINOR = 4
#NEON_SERVICE_FONT_SPACING = 64
#NEON_SERVICE_FONT_SPACING_MINOR = 5
#NEON_SERVICE_FONT_SNAP = 128
#NEON_SERVICE_FONT_SNAP_MINOR = 6
#NEON_SERVICE_FONT_CONTROLS=256
#NEON_SERVICE_FONT_CONTROLS_MINOR=7
#NEON_SERVICE_FONT_DERIVE=512
#NEON_SERVICE_FONT_DERIVE_MINOR=8
#NEON_SERVICE_FONT_DERIVE_CREATE=37
Structure NeonServiceFontDeriveRequest Align #PB_Structure_AlignC
  font.i : role.i : pixels.i
EndStructure
#NEON_SERVICE_FONT_CONTROLS_SET=36
Structure NeonServiceFontControlsRequest Align #PB_Structure_AlignC
  font.i : mode.i
EndStructure
#NEON_SERVICE_FONT_SNAP_SET = 35
Structure NeonServiceFontSnapRequest Align #PB_Structure_AlignC
  font.i : enabled.i
EndStructure
#NEON_SERVICE_FONT_ADVANCE = 34
Structure NeonServiceFontAdvanceRequest Align #PB_Structure_AlignC
  font.i : advanceQ16.i
EndStructure
#NEON_SERVICE_MAX_STATIC_LINE_VERTICES = 262144
#NEON_SERVICE_PARTICLE_MINOR = 3
#NEON_SERVICE_MAX_PARTICLES = 10000
#NEON_SERVICE_PARTICLE_RECORD_BYTES = 32
#NEON_SERVICE_FONT_BYTES_MINOR = 2
#NEON_SERVICE_MAX_FONT_ASSETS = 4
#NEON_SERVICE_MAX_FONT_BYTES = 1048576
; Additive protocol feature. Basic vector/font clients still accept minor0.
#NEON_SERVICE_SPRITE_MINOR = 1
#NEON_SERVICE_MAX_SPRITES = 16
#NEON_SERVICE_MAX_SPRITE_DIM = 2048
#NEON_SERVICE_MAX_SPRITE_BYTES = 16777216
#NEON_SERVICE_MAX_SPRITE_BATCH = 128
#NEON_SERVICE_ERR_ARGS = -21500
#NEON_SERVICE_ERR_ABI = -21501
#NEON_SERVICE_ERR_UNBOUND = -21502
#NEON_SERVICE_ERR_STATE = -21503
#NEON_SERVICE_ERR_PROVIDER = -21504
#NEON_SERVICE_ERR_BUSY = -21505
#NEON_SERVICE_ERR_STALE = -21506
#NEON_SERVICE_ERR_CAPACITY = -21507
#NEON_SERVICE_ERR_FORMAT = -21508
#NEON_SERVICE_ERR_FILL = -21509         ; the frame fills more than #NEON_SERVICE_FILL_SCREENS times the screen: abort it. Programs at level 0 only
#NEON_SERVICE_FILL_SCREENS = 64
#NEON_SERVICE_QUERY = 0
#NEON_SERVICE_OPEN = 1
#NEON_SERVICE_CLOSE = 2
#NEON_SERVICE_BEGIN = 3
#NEON_SERVICE_END = 4
#NEON_SERVICE_ABORT = 5
#NEON_SERVICE_BOX = 6
#NEON_SERVICE_TEXT = 7
#NEON_SERVICE_WIDTH = 8
#NEON_SERVICE_HEIGHT = 9
#NEON_SERVICE_POLYGON = 10
#NEON_SERVICE_PREPARE = 11
#NEON_SERVICE_FONT_REGISTER = 12
#NEON_SERVICE_ERROR = 13
#NEON_SERVICE_SPRITE_LIMITS = 14
#NEON_SERVICE_SPRITE_UPLOAD = 15
#NEON_SERVICE_SPRITE_CLEAR = 16
#NEON_SERVICE_SPRITE_DRAW = 17
#NEON_SERVICE_CAMERA = 18
#NEON_SERVICE_SPRITE_BATCH_BEGIN = 19
#NEON_SERVICE_SPRITE_BATCH_ADD = 20
#NEON_SERVICE_SPRITE_BATCH_END = 21
#NEON_SERVICE_FONT_LOAD = 22
#NEON_SERVICE_FONT_UNLOAD = 23
#NEON_SERVICE_PARTICLE_LIMITS = 24
#NEON_SERVICE_PARTICLE_PREPARE = 25
#NEON_SERVICE_PARTICLE_DRAW = 26

; Additive virtual canvas, clipping and mapped vector/text operations.
#NEON_SERVICE_CANVAS = 27
#NEON_SERVICE_SCISSOR_SET = 28
#NEON_SERVICE_SCISSOR_CLEAR = 29
#NEON_SERVICE_BOX_MAPPED = 30
#NEON_SERVICE_POLYGON_MAPPED = 31
#NEON_SERVICE_TEXT_MAPPED = 32
#NEON_SERVICE_STATIC_LINES = 33
Structure NeonServiceCanvasRequest Align #PB_Structure_AlignC
  width.i : height.i
EndStructure
Structure NeonServiceScissorRequest Align #PB_Structure_AlignC
  x.f : y.f : w.f : h.f
EndStructure
Structure NeonServiceMappedBoxRequest Align #PB_Structure_AlignC
  x.f : y.f : w.f : h.f
  r.f : g.f : b.f : a.f
  scaled.i : ignoreCamera.i
EndStructure
Structure NeonServiceMappedPolygonRequest Align #PB_Structure_AlignC
  x.f : y.f : rx.f : ry.f
  sides.i
  r.f : g.f : b.f : a.f
  solid.i : scaled.i : ignoreCamera.i
EndStructure
Structure NeonServiceMappedTextRequest Align #PB_Structure_AlignC
  font.i
  x.f : y.f
  text.i
  r.f : g.f : b.f : a.f
  scaled.i : ignoreCamera.i
EndStructure
; XY float32 pairs are borrowed for this immediate draw only. No mesh owner.
Structure NeonServiceStaticLinesRequest Align #PB_Structure_AlignC
  data.i : sourceBytes.i : vertexCount.i
  r.f : g.f : b.f : a.f
  limitVertices.i
EndStructure

Structure NeonServiceParticleLimits Align #PB_Structure_AlignC
  maxCount.i : recordBytes.i : coordinateFractionBits.i
EndStructure
Structure NeonServiceParticlePrepareRequest Align #PB_Structure_AlignC
  data.i : sourceBytes.i : count.i
EndStructure

; Source bytes are borrowed during Load only; Core copies into an empty slot.
Structure NeonServiceFontLoadRequest Align #PB_Structure_AlignC
  data.i : bytes.i : role.i : pixels.i
EndStructure
Structure NeonServiceFontUnloadRequest Align #PB_Structure_AlignC
  font.i
EndStructure

Structure NeonServiceSurface Align #PB_Structure_AlignC
  bytes.i
  logicalW.i
  logicalH.i
  flags.i
  maxFonts.i
EndStructure

; Sprite uploads borrow tightly packed pixel bytes only for the call. A
; successful upload returns a new positive opaque handle; replacement/clear
; invalidates the old handle. Failed replacement retains its previous owner.
Structure NeonServiceSpriteLimits Align #PB_Structure_AlignC
  slots.i : maxDimension.i : maxUploadBytes.i : maxBatch.i
EndStructure
Structure NeonServiceSpriteUploadRequest Align #PB_Structure_AlignC
  slot.i : pixels.i : sourceBytes.i : width.i : height.i : bgra.i
EndStructure
Structure NeonServiceSpriteHandleRequest Align #PB_Structure_AlignC
  handle.i
EndStructure
Structure NeonServiceSpriteDrawRequest Align #PB_Structure_AlignC
  handle.i
  x.f : y.f : angle.f : scale.f
  r.f : g.f : b.f : a.f
  scaled.i
  srcX.f : srcY.f : srcW.f : srcH.f
  ignoreCamera.i
EndStructure
Structure NeonServiceCameraRequest Align #PB_Structure_AlignC
  x.f : y.f : zoom.f : reserved.l
EndStructure
Structure NeonServiceSpriteBatchRequest Align #PB_Structure_AlignC
  x.f : y.f : w.f : h.f : angle.f
  r.f : g.f : b.f : a.f : reserved.l
  ignoreCamera.i
EndStructure

; Query copies exactly this versioned prefix into a caller-owned48-byte record.
; Dispatch signature: .i(op.i,context.i,request.i,bytes.i); QUERY uses context0.
; Record types below define exact request sizes. The function remains valid in the
; current resident monitor. Open returns a positive opaque context or an error.
; Failed End/Abort/Close retains ownership until successful Abort or Close.
; End includes physical presentation; it cannot consume a frame before success.
; Width/height return nonnegative signed Q16 metrics or a negative status;
; every operation has an integer ABI result. Draw coordinates remain float32.
; FontRegister binds an already loaded face; no driver or font bytes are lent.
Structure NeonServiceApi Align #PB_Structure_AlignC
  magic.q
  major.l
  minor.l
  bytes.i
  flags.i
  maxFonts.i
  dispatch.i
EndStructure
Structure NeonServiceColour Align #PB_Structure_AlignC
  r.f : g.f : b.f : a.f
EndStructure
Structure NeonServiceBoxRequest Align #PB_Structure_AlignC
  x.f : y.f : w.f : h.f
  r.f : g.f : b.f : a.f
EndStructure
Structure NeonServiceTextRequest Align #PB_Structure_AlignC
  font.i
  x.f : y.f
  text.i
  r.f : g.f : b.f : a.f
EndStructure
Structure NeonServiceMeasureRequest Align #PB_Structure_AlignC
  font.i : text.i
EndStructure
Structure NeonServicePolygonRequest Align #PB_Structure_AlignC
  x.f : y.f : rx.f : ry.f
  sides.i
  r.f : g.f : b.f : a.f
  solid.i
EndStructure
Structure NeonServiceFontRequest Align #PB_Structure_AlignC
  slot.i : role.i : pixels.i
EndStructure

; Additive offscreen ownership. Tokens are context-checked values, never GPU
; handles or kernel addresses. Binding changes coordinate space while idle;
; ordinary Begin/End then record/complete offscreen frames without display.
#NEON_SERVICE_TARGETS = 1024
#NEON_SERVICE_TARGET_MINOR = 9
; Optional mid-frame binding suspends and later resumes the window frame.
#NEON_SERVICE_TARGET_CONTINUATION = 2048
#NEON_SERVICE_TARGET_CONTINUATION_MINOR = 10
; Preserve a completed offscreen image while recording another section.
#NEON_SERVICE_TARGET_LOAD = 4096
#NEON_SERVICE_TARGET_LOAD_MINOR = 11
#NEON_SERVICE_TARGET_BEGIN_LOAD = 45
#NEON_SERVICE_MAX_TARGETS = 16
#NEON_SERVICE_TARGET_DIMENSION = 2048
#NEON_SERVICE_TARGET_CREATE = 38
#NEON_SERVICE_TARGET_RESIZE = 39
#NEON_SERVICE_TARGET_FREE = 40
#NEON_SERVICE_TARGET_BIND = 41
#NEON_SERVICE_TARGET_UNBIND = 42
#NEON_SERVICE_TARGET_DRAW = 43
#NEON_SERVICE_TARGET_LIMITS = 44
Structure NeonServiceTargetCreateRequest Align #PB_Structure_AlignC
  width.i : height.i : linear.i
EndStructure
Structure NeonServiceTargetResizeRequest Align #PB_Structure_AlignC
  handle.i : width.i : height.i
EndStructure
Structure NeonServiceTargetBindRequest Align #PB_Structure_AlignC
  handle.i : width.i : height.i
EndStructure
Structure NeonServiceTargetLimits Align #PB_Structure_AlignC
  slots.i : maxDimension.i
EndStructure

; Optional full-target CRT composition. Prepare while idle after target End;
; draw during an open window frame. The target's aspect-fit viewport is used.
#NEON_SERVICE_TARGET_RETRO = 8192
#NEON_SERVICE_TARGET_RETRO_MINOR = 12
#NEON_SERVICE_TARGET_RETRO_PREPARE = 46
#NEON_SERVICE_TARGET_RETRO_DRAW = 47
Structure NeonServiceTargetRetroRequest Align #PB_Structure_AlignC
  handle.i : time.f : reserved.l
EndStructure

; Optional caret queries. Text includes its terminal NUL in textBytes (1..4096).
; Caller owns the whole record; result fields change only after success.
; Columns count Unicode scalars. Positions are Q16 source pixels, before mapping.
#NEON_SERVICE_FONT_CARETS = 16384
#NEON_SERVICE_FONT_CARETS_MINOR = 13
#NEON_SERVICE_FONT_CARET_POINT = 48
#NEON_SERVICE_FONT_CARET_HIT = 49
#NEON_SERVICE_FONT_TEXT_X = 50
#NEON_SERVICE_FONT_TEXT_COLUMN = 51
Structure NeonServiceFontCaretRequest Align #PB_Structure_AlignC
  font.i : text.i : textBytes.i : column.i : line.i : xQ16.i
  resultX.i : resultY.i : resultByte.i : resultColumn.i
EndStructure

; Role-font caret queries resolve the current selected face and role size,
; exactly as role text drawing. No persistent font reference is allocated.
#NEON_SERVICE_ROLE_CARETS = 32768
#NEON_SERVICE_ROLE_CARETS_MINOR = 14
; A list of curved shapes, drawn in its order: the picture of the engine's Flutter-style kit. A record is
; 32 floats: left, top, width and height of the quad on the canvas; the shape's own coordinates at its left,
; top, right and bottom; the corners' radii (top right, bottom right, top left, bottom left); two colors; four
; numbers of the kind's own; left, top, width and height of a rounded clip; half the shape's width and height,
; the clip's radius (below 0: none) and the kind (Anvil/Graphics/Vulkan/Shaders/neon_shapes.frag names them).
#NEON_SERVICE_SHAPES = 65536
#NEON_SERVICE_SHAPES_MINOR = 15
#NEON_SERVICE_SHAPES_DRAW = 52
; A FRAME THAT IS SHOWN LATER. A program that draws frame after frame asks for this once, outside a frame:
; #NEON_SERVICE_LATER_SET with one word, 1 for on. From then on #NEON_SERVICE_END answers as soon as the
; frame is handed to the graphics chip, and the program builds its next frame while the chip draws this one.
; The frame comes onto the display at the program's next request to this service, whichever it is, except
; the measuring of text (#NEON_SERVICE_WIDTH, #NEON_SERVICE_HEIGHT, the caret requests), which leaves it on
; its way; #NEON_SERVICE_SHOW is a request that does nothing else. If the frame cannot be finished or shown,
; that next request answers with the reason, and End had answered 0.
; A program that asks for this must go on making requests: a frame it ends and then leaves alone is not
; shown until it closes the service or the monitor takes a picture of the display. Without the request,
; End shows the frame before it answers, as it always has.
; WHERE ANVIL DRAWS ON A CORE OF ITS OWN (#NEON_SERVICE_DRAWING_INFO says whether it does), a program that has asked for
; this hands its frames over and goes on. A request of a frame, #NEON_SERVICE_PREPARE and the binding of a target then
; answer 0 before they have been carried out; everything a request points at has been copied by then. What cannot be
; carried out is told by a later request, #NEON_SERVICE_END at the latest two frames on: that request answers with the
; reason and is itself not carried out, and nothing the program asked for in between is. What follows is the same as
; after any refusal: Abort, or Close. #NEON_SERVICE_END waits while two frames it has ended are not on the display yet.
; Without this request every request is carried out before it answers, on whichever core.
#NEON_SERVICE_LATER = 131072
#NEON_SERVICE_LATER_MINOR = 16
#NEON_SERVICE_LATER_SET = 53
#NEON_SERVICE_SHOW = 54
; A TARGET'S PICTURE THE OTHER WAY ROUND: a mirror. The target's whole picture into a rectangle of the frame
; that is being recorded, with its left and right changed over (flipX 1), its top and bottom (flipY 1), or
; both. The rectangle is in that frame's own pixels; over a rectangle as large as the target the picture
; comes out pixel for pixel. Its colors are its own, and where it is not opaque the frame shows through.
#NEON_SERVICE_TARGET_FLIP = 262144
#NEON_SERVICE_TARGET_FLIP_MINOR = 17
#NEON_SERVICE_TARGET_DRAW_FLIPPED = 55
Structure NeonServiceTargetFlipRequest Align #PB_Structure_AlignC
  handle.i
  x.i : y.i : w.i : h.i
  flipX.i : flipY.i
EndStructure
; WHAT DRAWING ON A CORE OF ITS OWN CAME TO (minor 18), since the program opened the service. It may be asked at any
; time, inside a frame too. core is 0 while the program's core draws, and then nothing is counted. outstanding is how
; many ended frames are not on the display yet, most the most there have been; the waits are the program's core's, in
; #NEON_SERVICE_END, and the work is the drawing core's without its waits for the graphics chip and the display.
#NEON_SERVICE_DRAWING = 524288
#NEON_SERVICE_DRAWING_MINOR = 18
#NEON_SERVICE_DRAWING_INFO = 56
Structure NeonServiceDrawingInfo Align #PB_Structure_AlignC
  core.i : frames.i : outstanding.i : most.i
  waitMicros.i : waitMicrosAll.i       ; for the last frame, for all
  workMicros.i : workMicrosAll.i
  stackUsed.i : stackBytes.i           ; the deepest the drawing core's stack has been, and what there is. Looking
                                       ; for it takes a good part of a millisecond: ask now and then, not in every frame
EndStructure
; HOW MUCH LATER THE NEXT FRAME WILL BE SEEN THAN THE ONE BEFORE IT, in microseconds: what a program moves its picture
; on by. It is the time between the last two returns of #NEON_SERVICE_END, and when End waited for the display that is
; whole refreshes of the panel, whatever the program's own clock says of the moment it was let go. 0: not known (another
; core does not draw, the panel's refresh is not known, or there have been no two frames yet), so go by a clock. No record.
#NEON_SERVICE_FRAME_STEP = 57
; GLASS THAT BLURS WHAT IS BEHIND IT (minor 19), before the frame it is seen in:
;   #NEON_SERVICE_GLASS_BEGIN  outside a frame. What is drawn from here on goes into a picture of width by height units
;                              of the canvas, filled with r, g, b, whose texels are `scale` units wide: 1, 2 or 4, and
;                              both sizes are multiples of it. Draw what lies behind the glass, from the picture's corner
;   #NEON_SERVICE_GLASS_END    that is all of it. The next frame has not begun yet
;   #NEON_SERVICE_GLASS_BLUR   the part x, y, w, h of it, blurred, becomes glass number `slot`, 0 to 11. sigma is the
;                              standard deviation of the blur's bell curve in units, `work` how many units a texel of the
;                              blur is wide: 1, 2 or 4, not less than scale, and x, y, w and h are multiples of it. One
;                              picture may give several pieces of glass, and there may be several pictures
;   #NEON_SERVICE_BEGIN        begins the frame that all of this belongs to: the graphics chip does it in one go. So
;                              between the first GLASS_BEGIN and BEGIN only these three, #NEON_SERVICE_ABORT, CLOSE and
;                              the measuring of text are answered. With a target bound it is that target's frame
;   #NEON_SERVICE_GLASS_DRAW   in a frame, or in a later picture: the glass itself, a record of a shape. Its first color
;                              is the tint, whose alpha says how much of it lies over the blur; its radii, its size and
;                              its clip are the shape's; its kind is not looked at. x, y, w and h say where on this canvas
;                              the part lies that was given to GLASS_BLUR
; A glass keeps its blur until it is made anew or the service is closed.
#NEON_SERVICE_GLASS = 1048576
#NEON_SERVICE_GLASS_MINOR = 19
#NEON_SERVICE_MAX_GLASS = 12
#NEON_SERVICE_GLASS_BEGIN = 58
#NEON_SERVICE_GLASS_END = 59
#NEON_SERVICE_GLASS_BLUR = 60
#NEON_SERVICE_GLASS_DRAW = 61
Structure NeonServiceGlassBeginRequest Align #PB_Structure_AlignC
  width.i : height.i : scale.i
  r.f : g.f : b.f : reserved.l
EndStructure
Structure NeonServiceGlassBlurRequest Align #PB_Structure_AlignC
  slot.i : x.i : y.i : w.i : h.i : work.i
  sigma.f : reserved.l
EndStructure
Structure NeonServiceGlassDrawRequest Align #PB_Structure_AlignC
  slot.i
  x.f : y.f : w.f : h.f
  canvasW.f : canvasH.f
  shape.f[32]
EndStructure
; PICTURES THAT ARE KEPT (minor 19), sixteen at a time and up to 1024 a side: handed over once, outside a frame, and drawn
; as often as wanted, in a circle. The answer of #NEON_SERVICE_PICTURE_LOAD is the picture's number, 1 or more. The
; pixels are four bytes each, red, green, blue and alpha, or blue first where bgra is 1; the first row is the top one.
; They are the program's again when the request is answered. A picture is drawn smooth at any size. The record of
; PICTURE_DRAW is a disc's: its first color is what the picture is multiplied by.
#NEON_SERVICE_PICTURES = 2097152
#NEON_SERVICE_MAX_PICTURES = 16
#NEON_SERVICE_MAX_PICTURE_DIM = 1024
#NEON_SERVICE_PICTURE_LOAD = 62
#NEON_SERVICE_PICTURE_FREE = 63
#NEON_SERVICE_PICTURE_DRAW = 64
Structure NeonServicePictureLoadRequest Align #PB_Structure_AlignC
  pixels.i : sourceBytes.i : width.i : height.i : bgra.i
EndStructure
Structure NeonServicePictureDrawRequest Align #PB_Structure_AlignC
  handle.i
  canvasW.f : canvasH.f
  shape.f[32]
EndStructure
; What the glass came to: of the last whole frame of the window, then since the program opened the service. May be asked
; at any time. Panels drawn, pictures of what is behind them, passes of the graphics chip for both, and the microseconds
; the core that draws spent on it, the wait for those passes included.
#NEON_SERVICE_GLASS_INFO = 65
Structure NeonServiceGlassInfo Align #PB_Structure_AlignC
  panels.i : captures.i : passes.i : micros.i
  panelsAll.i : capturesAll.i : passesAll.i : microsAll.i
  pictures.i                           ; pictures kept now
EndStructure
#NEON_SERVICE_SHAPE_BYTES = 128
#NEON_SERVICE_MAX_SHAPES = 4096
Structure NeonServiceShapesRequest Align #PB_Structure_AlignC
  data.i : sourceBytes.i : count.i
  canvasW.f : canvasH.f
EndStructure
