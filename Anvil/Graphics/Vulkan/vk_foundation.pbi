; ======================================================================
;  Native Vulkan object/lifecycle foundation for Anvil
; ======================================================================
; SPDX-License-Identifier: MIT
;
; This is the executable ownership and command-buffer state engine beneath
; Anvil's public vk* entry points (vk_api.pbi). It owns handles, parents,
; generations and command-buffer states, and it contains no V3D register,
; packet, address or display assumption of any kind.
;
; THE BACKEND IS A SEAM AND IT IS STATIC. Exactly one backend file must be
; included by the program:
;
;   Anvil/Graphics/Vulkan/vk_backend_none.pbi       no device is enumerated
;   Anvil/Graphics/Vulkan/vk_backend_test.pbi       state only, owns no GPU
;   Anvil/Graphics/Vulkan/vk_backend_software.pbi   a small subset on the CPU
;   RaspberryPi4/Lib/Vulkan/vk_v3d_backend.pi4      the Pi 4's V3D 4.2
;   Zentaji/Lib/Vulkan/vk_zentaji_backend.pbi       Zentaji's graphics unit
;
; There are two ways of drawing and a program contains one of them
; (#ANVIL_VK_GENERAL, vk_sizes.pbi): the general one, which the Pi 4 uses, and
; the older one in the vk_older_*.pbi files, for all other backends.
;
; The seam is Declared here and defined there, so a build that forgets a
; backend fails to link rather than quietly enumerating nothing. Including
; two backends declares the same procedures twice and fails as well: there
; is no run-time registration to get wrong.
;
; Semantics come from the Vulkan specification, read at
; https://docs.vulkan.org/spec/latest/chapters/fundamentals.html (object
; model, valid usage, return codes) and .../cmdbuffers.html (the command
; buffer lifecycle). Nothing is copied from any implementation.

XIncludeFile "Anvil/Graphics/Vulkan/vk_core_1_0.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/vk_core_1_3.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/vk_sizes.pbi"

; ----------------------------------------------------------------------
;  Anvil result codes.
;
;  Core Vulkan leaves most invalid usage UNDEFINED and gives a command no
;  result code for it. Anvil will not have undefined behaviour, so every
;  such case returns one of these instead. They are far outside VkResult's
;  core-1.0 range (-12 .. 5), so no caller can confuse one with a Vulkan
;  code and none of them can ever be mistaken for success.
; ----------------------------------------------------------------------
#ANVIL_VK_OK = 0
#ANVIL_VK_ERR_ARGS = -20001
#ANVIL_VK_ERR_HANDLE = -20002
#ANVIL_VK_ERR_OWNER = -20003
#ANVIL_VK_ERR_STATE = -20004
#ANVIL_VK_ERR_UNSUPPORTED = -20005

; Backend capability bits, reported by avkBackendCaps().
#ANVIL_VK_CAP_DEVICE = $0001        ; a physical device may be enumerated
#ANVIL_VK_CAP_CLEAR_COLOR = $0002   ; vkCmdClearColorImage can be executed
#ANVIL_VK_CAP_GPU = $0004           ; that execution is real GPU work

; avkBackendSubmitClear() answers.
#ANVIL_VK_JOB_DONE = 0
#ANVIL_VK_JOB_PENDING = 1
; A distinct, explicit backend guarantee: no work was launched and no
; completion is outstanding. A negative legacy result alone is uncertain.
#ANVIL_VK_JOB_REFUSED = -2
; Backends with a running monotonic clock can honor nanosecond wait deadlines.
Global avkBackendTimedWaits.i
Global avkBackendRefusalCode.i

CompilerIf #ANVIL_VK_GENERAL = 0
  Procedure.i avkBackendRefuseBeforeLaunch(code.i)
    If code >= 0 : code = #VK_ERROR_INITIALIZATION_FAILED : EndIf
    avkBackendRefusalCode = code
    ProcedureReturn #ANVIL_VK_JOB_REFUSED
  EndProcedure
CompilerEndIf

#ANVIL_VK_TYPE_INSTANCE = 1
#ANVIL_VK_TYPE_PHYSICAL_DEVICE = 2
#ANVIL_VK_TYPE_DEVICE = 3
#ANVIL_VK_TYPE_QUEUE = 4
#ANVIL_VK_TYPE_COMMAND_POOL = 5
#ANVIL_VK_TYPE_COMMAND_BUFFER = 6
#ANVIL_VK_TYPE_DEVICE_MEMORY = 7
#ANVIL_VK_TYPE_IMAGE = 8
#ANVIL_VK_TYPE_FENCE = 9
#ANVIL_VK_TYPE_BUFFER = 10
#ANVIL_VK_TYPE_BUFFER_VIEW = 27
#ANVIL_VK_TYPE_UPDATE_TEMPLATE = 29
#ANVIL_VK_TYPE_PRIVATE_SLOT = 30
#ANVIL_VK_INLINE_BYTES = 4096             ; of one inline uniform block
#ANVIL_VK_TYPE_QUERY_POOL = 28
#ANVIL_VK_TYPE_SHADER_MODULE = 11
#ANVIL_VK_TYPE_PIPELINE_LAYOUT = 12
#ANVIL_VK_TYPE_RENDER_PASS = 13
#ANVIL_VK_TYPE_IMAGE_VIEW = 14
#ANVIL_VK_TYPE_FRAMEBUFFER = 15
#ANVIL_VK_TYPE_PIPELINE = 16
#ANVIL_VK_TYPE_DESCRIPTOR_SET_LAYOUT = 17
#ANVIL_VK_TYPE_DESCRIPTOR_POOL = 18
#ANVIL_VK_TYPE_DESCRIPTOR_SET = 19
#ANVIL_VK_TYPE_SAMPLER = 20
#ANVIL_VK_TYPE_EVENT = 21
#ANVIL_VK_TYPE_PIPELINE_CACHE = 22

#ANVIL_VK_CB_INITIAL = 0
#ANVIL_VK_CB_RECORDING = 1
#ANVIL_VK_CB_EXECUTABLE = 2
#ANVIL_VK_CB_PENDING = 3
#ANVIL_VK_CB_INVALID = 4

CompilerIf #ANVIL_VK_GENERAL = 1
  #ANVIL_VK_MAX_INSTANCES = 40
CompilerElse
  #ANVIL_VK_MAX_INSTANCES = 4
CompilerEndIf
#ANVIL_VK_MAX_PHYSICAL_DEVICES = #ANVIL_VK_MAX_INSTANCES
#ANVIL_VK_MAX_DEVICES = #ANVIL_VK_MAX_INSTANCES
#ANVIL_VK_MAX_QUEUES = #ANVIL_VK_MAX_INSTANCES
; Memory and samplers are counted for each device and kept in one table for all: it
; has room for so many devices that each use as many as a device may.
#ANVIL_VK_FULL_DEVICES = 4
#ANVIL_VK_MAX_COMMAND_HANDLES = $FFFF
#ANVIL_VK_MAX_MIP_LEVELS = 13
#ANVIL_VK_MAX_BOUND_SETS = 4

; Object-table room for sixteen separately owned sprite images and one
; replacement generation. This only raises handle ceilings. The backend
; heap window still must fit actual image and staging allocation sizes.
#ANVIL_VK_SPRITE_RESOURCE_CAPACITY = 16
#ANVIL_VK_SPRITE_RESOURCE_SLOTS = #ANVIL_VK_SPRITE_RESOURCE_CAPACITY + 1
#ANVIL_VK_SPRITE_STAGING_SLOTS = 1

; HOW MANY VERTEX INPUT BINDINGS one pipeline may describe, and therefore
; how many vertex buffers one draw may read. It lives here rather than in
; vk_pipeline.pbi because the command layer sizes its per-binding bind
; state by it and must not include the pipeline layer to learn it.
;
; Vulkan vertex-buffer binding numbers are independent of shader locations.
#ANVIL_VK_VERTEX_BINDING_SLOTS = 16
; Compact draw records carry only the bindings used by the shader.
#ANVIL_VK_MAX_BINDINGS = 4

; THE DESCRIPTOR FAMILY: table sizes, not promises. They live here for the
; same reason #ANVIL_VK_MAX_BINDINGS does: the command layer holds the bound
; set and the draw record carries what it resolved to, and neither may
; include the descriptor layer to learn the shape.
#ANVIL_VK_MAX_DESCRIPTOR_SETS = #ANVIL_VK_GENERAL_SETS + #ANVIL_VK_SPRITE_RESOURCE_SLOTS
; Offscreen targets need their own color attachment as well as the sampled
; sprite image already counted above. These are object-table rows, not a
; promise of heap capacity. All allocations still pay their actual bytes.
#ANVIL_VK_RENDER_TARGET_SLOTS = 16
#ANVIL_VK_DESCRIPTOR_TYPES = 12           ; the eleven of Vulkan 1.0, and inline uniform blocks
#ANVIL_VK_INLINE_TYPE = 11
#ANVIL_VK_DEVICE_SAMPLER_LIMIT = 4000
#ANVIL_VK_MAX_SAMPLERS = #ANVIL_VK_FULL_DEVICES * #ANVIL_VK_DEVICE_SAMPLER_LIMIT

; The block a uniform-buffer descriptor supplies: one four-component
; colour, the same sixteen bytes the push-constant path carries, so the
; two are interchangeable at the fragment output and the picture is the
; only thing that tells them apart.
#ANVIL_VK_UNIFORM_BYTES = 16
#ANVIL_VK_FRAGMENT_UBO_BYTES = 64

; The alignment vkUpdateDescriptorSets requires of a uniform buffer's
; offset. It is reported as minUniformBufferOffsetAlignment and it is
; sixteen here because that is the size of the block and the natural
; alignment of a four-component binary32 vector.
#ANVIL_VK_UNIFORM_ALIGN = 16

; The one queue family this slice exposes. It is always transfer-capable.
; vkGetPhysicalDeviceQueueFamilyProperties adds VK_QUEUE_GRAPHICS_BIT
; only when the linked backend owns #ANVIL_VK_CAP_DRAW. Compute remains
; absent until a backend can actually execute dispatches.
#ANVIL_VK_QUEUE_FAMILY = 0

#ANVIL_VK_TOKEN_MAGIC = $564B000000000000
#ANVIL_VK_TOKEN_MAGIC_MASK = $FFFF000000000000
#ANVIL_VK_TOKEN_TYPE_MASK = $0000FF0000000000
#ANVIL_VK_TOKEN_GEN_MASK = $00000000FFFF0000
#ANVIL_VK_TOKEN_SLOT_MASK = $000000000000FFFF

; The capability bit a backend sets when it can execute a graphics
; pipeline: a vertex fetch, a rasterised primitive and a fragment shader.
; It is separate from CLEAR_COLOR because a backend that clears is not
; thereby a backend that draws, and the first one written could do one
; and not the other for a whole evening.
#ANVIL_VK_CAP_DRAW = $0008
; The backend can execute the one blend equation this bounded Vulkan slice
; accepts: straight source-over on colour and alpha. It is separate from DRAW
; so format-property reporting never promises blending for a backend that only
; knows how to replace a colour attachment.
#ANVIL_VK_CAP_BLEND_SRC_OVER = $0010
; The backend accepts one closed array of draws as one submission transaction.
; A backend without this bit still consumes the original single-draw record;
; portable submission refuses a list longer than one before claiming a fence,
; semaphore, lifetime counter or backend job.
#ANVIL_VK_CAP_DRAW_LIST = $0020

; The backend can execute coherent buffer copy, fill and update commands.
; This is independent of graphics and tiled-image transfer support.
#ANVIL_VK_CAP_BUFFER_TRANSFER = $0040

; The backend can execute DMA-like image transfers into linear memory and
; image-to-buffer readback. Tiled-image uploads and copies use a separate
; backend path and do not depend on this capability.
#ANVIL_VK_CAP_LINEAR_TRANSFER = $0080

; An in-render-pass colour rectangle clear can execute in recorded order.
; This is independent of whole-image clear and ordinary pipeline draws.
#ANVIL_VK_CAP_CLEAR_ATTACHMENT_RECT = $0100
; The backend can copy whole 4x4 tiles between optimal images without TFU.
; Whole-image TFU copies remain independent of this guarded-DMA capability.
#ANVIL_VK_CAP_TILED_RECT_COPY = $0200
#ANVIL_VK_TILED_RECT_MAX_UTILES = 256
; Guarded linear-row DMA scatter into complete optimal-image utiles.
#ANVIL_VK_CAP_LINEAR_TO_TILED_RECT_COPY = $0400
; A buffer's exact pitched byte view may scatter into optimal-image utiles.
; Distinct from an image-to-image linear source contract.
#ANVIL_VK_CAP_BUFFER_TO_TILED_RECT_COPY = $0800
; A buffer may scatter short final UIF rows/columns only at image edges.
; Complete-tile backends do not acquire this shape implicitly.
#ANVIL_VK_CAP_BUFFER_TO_TILED_TAIL_COPY = $1000
; One buffer-sourced rectangle may write within a single 4x4 optimal utile.
; This does not expand the aligned full-tile or image-edge tail contracts.
#ANVIL_VK_CAP_BUFFER_TO_TILED_MICRO_COPY = $2000

; One optimal-to-optimal rectangle may copy rows inside a single UIF utile.
; Full aligned utiles and whole-image TFU copies retain their own contracts.
#ANVIL_VK_CAP_TILED_MICRO_COPY = $4000

; A one-utile interior optimal-image readback into pitched buffer rows.
; Aligned and edge-tail readback remain separate from this shape.
#ANVIL_VK_CAP_TILED_MICRO_READBACK = $8000

; One optimal-source UIF utile may write into a linear image rectangle.
; This is independent of optimal-image to buffer readback support.
#ANVIL_VK_CAP_TILED_TO_LINEAR_MICRO_COPY = $10000

; One linear-image rectangle may write within a single optimal UIF utile.
; Full aligned image scatters and buffer-sourced micro uploads remain separate.
#ANVIL_VK_CAP_LINEAR_TO_TILED_MICRO_COPY = $20000

; One buffer-sourced rectangle may span at most two adjacent UIF utile rows
; and columns. Its four intersections are validated before any DMA work.
#ANVIL_VK_CAP_BUFFER_TO_TILED_GRID_COPY = $40000

; A buffer-sourced rectangle may span up to four UIF utile rows and columns.
; The existing two-by-two grid capability remains independently selectable.
#ANVIL_VK_CAP_BUFFER_TO_TILED_GRID_4X4_COPY = $80000

; Distinct optimal-image copies may include short final UIF rows or columns
; only where both source and destination reach their image edge.
#ANVIL_VK_CAP_TILED_EDGE_TAIL_COPY = $100000

; A backend can execute a closed triangle fan without expanding its vertices.
; Other backends keep refusing this topology until they advertise this bit.
#ANVIL_VK_CAP_TRIANGLE_FAN = $200000
; Whole-attachment preservation at render-pass entry, including empty passes.
#ANVIL_VK_CAP_ATTACHMENT_LOAD = $400000
; Rendering into the backend's private optimal image layout. This is separate
; from sampling that layout: a texture-only tiling must not become a target.
#ANVIL_VK_CAP_OPTIMAL_COLOR_ATTACHMENT = $800000
; RGB uses SRC_ALPHA/ONE_MINUS_SRC_ALPHA, alpha uses ONE/ONE_MINUS_SRC_ALPHA.
; Separate from the older SRC_ALPHA-for-alpha subset: the equations differ.
#ANVIL_VK_CAP_BLEND_ALPHA_ONE = $1000000
; Matches binary32 attributes to shader inputs by filling or discarding components.
#ANVIL_VK_CAP_VERTEX_COMPONENT_DEFAULTS = $2000000
#ANVIL_VK_CAP_VERTEX_NORM8 = $4000000
#ANVIL_VK_CAP_COMPUTE = $8000000
#ANVIL_VK_CAP_VERTEX_NORM16 = $10000000
#ANVIL_VK_CAP_VERTEX_FLOAT16 = $20000000
#ANVIL_VK_CAP_SAMPLER_ADDRESS_MODES = $40000000
#ANVIL_VK_CAP_RASTER_SUBPIXEL_4 = 1 << 31
#ANVIL_VK_CAP_IMAGE_BLIT = $100000000
#ANVIL_VK_CAP_BLIT_R32_SFLOAT = $200000000
#ANVIL_VK_CAP_RGBA_COLOR_ATTACHMENT = $400000000
#ANVIL_VK_CAP_VERTEX_PACKED_NORM8 = $800000000
#ANVIL_VK_CAP_R32_INTEGER_TARGET = $1000000000
#ANVIL_VK_CAP_D16_TRANSFER = $2000000000
#ANVIL_VK_CAP_FACE_CULL = $4000000000
#ANVIL_VK_CAP_PRIMITIVE_RESTART = $8000000000
#ANVIL_VK_CAP_LINES = $10000000000
#ANVIL_VK_CAP_RASTERIZER_DISCARD = $20000000000
#ANVIL_VK_CAP_COLOR_WRITE_MASK = $40000000000
#ANVIL_VK_CAP_BLEND_EQUATION = $80000000000
#ANVIL_VK_CAP_DEPTH_BIAS = $100000000000
#ANVIL_VK_CAP_PACKED_DEPTH_ATTACHMENT = $200000000000
#ANVIL_VK_CAP_PACKED_DEPTH_TRANSFER = $400000000000
#ANVIL_VK_CAP_RGBA8_INTEGER_TRANSFER = $800000000000
#ANVIL_VK_CAP_TIMESTAMP = $1000000000000
#ANVIL_VK_CAP_RGBA8_INTEGER_TARGET = $2000000000000
#ANVIL_VK_CAP_OCCLUSION = $4000000000000
#ANVIL_VK_CAP_COLOR_RESOLVE_4X = $8000000000000
#ANVIL_VK_CAP_COLOR_ARRAY = $10000000000000
#ANVIL_VK_CAP_ROBUST_BUFFER_ACCESS = $20000000000000
#ANVIL_VK_CAP_VERTEX_ZERO_STRIDE = $40000000000000
#ANVIL_VK_CAP_VERTEX_INDEPENDENT_OFFSET = $80000000000000
#ANVIL_VK_CAP_INDEX_UINT32_CORE_RANGE = $100000000000000
#ANVIL_VK_CAP_VIEWPORT_OUTSIDE_FRAMEBUFFER = $200000000000000
#ANVIL_VK_CAP_FRACTIONAL_VIEWPORT = $400000000000000
#ANVIL_VK_CAP_VIEWPORT_DEPTH_RANGE = $800000000000000
#ANVIL_VK_CAP_ORDERED_RENDER_TRANSFERS = $1000000000000000
#ANVIL_VK_CAP_COLOR_TARGET_PASS = $2000000000000000
#ANVIL_VK_CAP_DEPTH_ATTACHMENT_4X = $4000000000000000
#ANVIL_VK_CAP_TEXTURE_SUBTEXEL_4 = 1 << 63
; avkBackendCaps() has no free bit left. avkBackendMoreCaps() answers these.
; D32_SFLOAT depth attachments, stored as rows of binary32 in both tilings.
#ANVIL_VK_MORE_D32_ATTACHMENT = 1
; R5G6B5 color targets and textures, rows of 16-bit texels in both tilings.
#ANVIL_VK_MORE_R5G6B5_TARGET = 2
; Optimal images are rows as well, so every copy takes the linear path.
#ANVIL_VK_MORE_RASTER_IMAGES = 4
; The additive, multiply and premultiplied alpha equations, without the rest.
#ANVIL_VK_MORE_NAMED_BLENDS = 8
; Every sampled format is filtered linearly on request.
#ANVIL_VK_MORE_SAMPLED_LINEAR = 16
; Repeat, mirrored repeat and clamp to edge, if U and V have the same one.
#ANVIL_VK_MORE_EQUAL_ADDRESS_MODES = 32
; Fractional viewports lie anywhere from -32768 to 32767. Without this bit
; their centers have the range of the V3D's clipper registers.
#ANVIL_VK_MORE_WIDE_VIEWPORT = 64
#ANVIL_VK_MAX_COLOR_TARGETS = 4
#ANVIL_VK_VIEWPORT_DEPTH_DEFAULT = $3F80000000000000
#ANVIL_VK_VIEWPORT_FRACTION_BITS = 7
#ANVIL_VK_VIEWPORT_UNITS = 1 << #ANVIL_VK_VIEWPORT_FRACTION_BITS
#ANVIL_VK_INDEX_UINT32_CORE_MAX = $00FFFFFF
#ANVIL_VK_VERTEX_MAX_ATTRIBUTE_OFFSET = 2047
#ANVIL_VK_VERTEX_MAX_BINDING_STRIDE = 2048
; Internal image planner option above the 32-bit VkImageUsageFlags range.
#ANVIL_VK_IMAGE_PLAN_4_SAMPLES = $100000000
#ANVIL_VK_IMAGE_PLAN_MIP_CHAIN = $200000000

; Vertex fetch encodings passed to a graphics backend.
#ANVIL_VK_VERTEX_FLOAT32 = 0
#ANVIL_VK_VERTEX_UNORM8 = 1
#ANVIL_VK_VERTEX_SNORM8 = 2
#ANVIL_VK_VERTEX_UNORM16 = 3
#ANVIL_VK_VERTEX_SNORM16 = 4
#ANVIL_VK_VERTEX_FLOAT16 = 5
#ANVIL_VK_VERTEX_BGRA8_UNORM = 6
#ANVIL_VK_VERTEX_UNORM10 = 7      ; three ten-bit fields and one of two bits in a word

; Target-neutral closed-draw blend semantics. A backend maps these values to
; its own packet vocabulary; V3D blend-factor numbers never cross this seam.
#ANVIL_VK_BLEND_DISABLED = 0
#ANVIL_VK_BLEND_SRC_OVER = 1
; Mode1 retains its existing SRC_ALPHA factor for alpha. Mode2 is straight
; source-over with alpha sA+dA*(1-sA); neither mode may substitute for the other.
#ANVIL_VK_BLEND_ALPHA_ONE = 2
#ANVIL_VK_BLEND_EQUATION = 3
; What #ANVIL_VK_MORE_NAMED_BLENDS adds, the same for color and alpha:
; src + dst, src * dst, and src + dst * (1 - src alpha).
#ANVIL_VK_BLEND_ADDITIVE = 4
#ANVIL_VK_BLEND_MULTIPLY = 5
#ANVIL_VK_BLEND_PREMULTIPLIED = 6

Structure AnvilVkBlendEquation Align #PB_Structure_AlignC
  attachment.VkPipelineColorBlendAttachmentState
  constants.l[4]
  usesConstants.i
EndStructure

; ----------------------------------------------------------------------
;  ONE CLOSED DRAW, handed to the backend.
;
;  The portable layer validates everything in this record and the backend
;  executes it or reports a device loss. It is a record and not thirteen
;  arguments because a gate compares its bytes against an expectation
;  built independently, and because the AArch64 calling convention has
;  eight argument registers.
; ----------------------------------------------------------------------
;  ONE VERTEX BUFFER PER BINDING, and that is not a generalisation for
;  its own sake. Position in one buffer and colour in another, at
;  different strides, is what an application that streams one attribute
;  and keeps the other static actually does, and it is the layout a
;  single base address cannot express. The attribute records V3D reads
;  carry an address and a stride EACH, so the hardware never wanted one
;  base; the single `vertexBase` this replaces was the portable layer's
;  limit.
;
;  A COUNT AND A POINTER TO AN ARRAY OF RECORDS, which is the shape every
;  Vulkan create-info already uses for a list. The array is storage the
;  portable layer owns and keeps alive across the submission, exactly as
;  `pushBase` points at a staged copy of the push-constant block rather
;  than at a caller's frame.
Structure AnvilVkBackendBinding Align #PB_Structure_AlignC
  ; The exact byte interval read by one draw is
  ;   [base + firstVertex*stride, base + (firstVertex+vertexCount)*stride).
  ; Keeping the bind base and draw range separate preserves the hardware's
  ; firstVertex semantics while still giving a list backend all information
  ; needed to merge exact cache spans.
  base.i              ; the bound buffer's first byte, plus its bind offset
  stride.i            ; that binding's own stride, in bytes
  availableBytes.i    ; live buffer bytes at base when robust fetch is enabled
EndStructure

; ONE CLOSED SAMPLED IMAGE. The descriptor layer resolves Vulkan handles
; into this target-neutral record at the point a backend is about to consume
; them. No backend is allowed to retain an application handle or infer a
; missing image property from a global table later.
Structure AnvilVkBackendSampledImage Align #PB_Structure_AlignC
  base.i
  bytes.i
  width.i
  height.i
  pitch.i
  format.i
  layout.i
  magFilter.i
  minFilter.i
  tiling.i
  backendLayout.i
  paddedWidth.i
  paddedHeight.i
  ; Older direct backend callers omit sampler addressing and use clamp-to-edge.
  hasAddressModes.a
  addressModeU.a
  addressModeV.a
  addressModeW.a
  borderColor.a
  baseMip.a
  maxMip.a
  minLod.i
  maxLod.i
  lodBias.i
  mipFilter.a
  cacheBase.i
  cacheBytes.i
  texels.i             ; the elements of a uniform texel buffer, zero for an image
  layers.i             ; of an array view, zero like one
  layerStride.i
  depth.i              ; of a 3D image, else zero
  pad.i                ; what the first level's layout adds to its height, in the backend's blocks
  swizzle.i            ; a view's order of components: 0 as stored, else bit 12 and three bits each, red lowest: 0, 1, 2 to 5 for red to alpha
  aniso.a              ; 0, or 1 to 4 for at most 2, 4, 8 or 16 lookups a pixel
  compareOp.a          ; of a comparing sampler, else zero
  unnormalized.a
  cube.a               ; 1 for a cube, 2 for an array of cubes; layers counts faces
  oneRow.a             ; a one-dimensional image
  samples.a
  asStorage.a          ; for loads and stores instead of sampling
EndStructure
; What the backend knows of a format: a block's bytes and size in texels.
Structure AnvilVkFormatInfo Align #PB_Structure_AlignC
  bytes.i : blockW.i : blockH.i : flags.i
EndStructure
#ANVIL_VK_FORMAT_FILTER=1 : #ANVIL_VK_FORMAT_SRGB=2 : #ANVIL_VK_FORMAT_SINT=4 : #ANVIL_VK_FORMAT_UINT=8 : #ANVIL_VK_FORMAT_DEPTH=16 : #ANVIL_VK_FORMAT_TARGET=32 : #ANVIL_VK_FORMAT_RAW=64 ; RAW: a color that takes 32-bit numbers as they are
; An image to be laid out, and what that comes to.
Structure AnvilVkBackendImageShape Align #PB_Structure_AlignC
  format.i : type.i : width.i : height.i : depth.i : layers.i : levels.i : samples.i : linear.i
  bytes.i : stride.i : alignment.i
EndStructure
#ANVIL_VK_MAX_IMAGE_EXTENT = 4096
#ANVIL_VK_MAX_IMAGE_LAYERS = 2048

; Closed resource plan returned by the backend that owns the physical image
; layout. Portable Vulkan code retains the values but never interprets the
; opaque layout tag. A linear image has a real rowPitch; an optimal image has
; rowPitch zero because Vulkan exposes no linear row layout for it.
Structure AnvilVkBackendImagePlan Align #PB_Structure_AlignC
  bytes.i
  alignment.i
  rowPitch.i
  backendLayout.i
  paddedWidth.i
  paddedHeight.i
  offset.i
  ; With IMAGE_PLAN_MIP_CHAIN, level zero supplies the requested count and
  ; the following entries receive the smaller slices. Offset is zero for
  ; an ordinary image and nonzero for a successfully planned mip chain.
  mipLevels.i
  pad.i                ; what the layout adds to the height, in the backend's blocks
EndStructure

; One already-validated whole-image transfer. No Vulkan handles cross the
; backend boundary: the portable layer resolves them again at submission and
; retains both resources until this operation has completed or failed.
Structure AnvilVkBlitImage Align #PB_Structure_AlignC
  base.i
  bytes.i
  width.i
  height.i
  pitch.i
  tiling.i
  format.i
  samples.i
  mip.i
  textureBase.i
  textureWidth.i
  textureHeight.i
  backendLayout.i
  paddedHeight.i
EndStructure

Structure AnvilVkBackendBlit Align #PB_Structure_AlignC
  source.AnvilVkBlitImage
  destination.AnvilVkBlitImage
  region.VkImageBlit
  filter.i
  scratch.i
  scratchBytes.i
  rawCopy.i
EndStructure

#ANVIL_VK_PACKED_UPLOAD = 1
#ANVIL_VK_PACKED_READBACK = 2
#ANVIL_VK_PACKED_IMAGE_COPY = 3
#ANVIL_VK_PACKED_CLEAR = 4

; Pitches are bytes. Buffer texels use the Vulkan aspect-compatible format.
Structure AnvilVkBackendPackedCopy Align #PB_Structure_AlignC
  kind.i
  aspects.i
  width.i
  height.i
  sourceBase.i
  sourcePitch.i
  destinationBase.i
  destinationPitch.i
  depth24.i
  stencil.i
EndStructure

#ANVIL_VK_MIP_UPLOAD = 1
#ANVIL_VK_MIP_READBACK = 2
#ANVIL_VK_MIP_IMAGE_COPY = 3
#ANVIL_VK_MIP_CLEAR = 4

Structure AnvilVkColorCopySurface Align #PB_Structure_AlignC
  base.i
  bytes.i
  pitch.i
  layout.i
  paddedHeight.i
  x.i
  y.i
EndStructure

Structure AnvilVkBackendColorCopy Align #PB_Structure_AlignC
  source.AnvilVkColorCopySurface
  destination.AnvilVkColorCopySurface
  kind.i
  width.i
  height.i
  pattern.l[4]         ; sixteen bytes of repeated clear texels
  blockBytes.i
EndStructure

Structure AnvilVkBackendImageCopy Align #PB_Structure_AlignC
  *colorCopy.AnvilVkBackendColorCopy
  *blit.AnvilVkBackendBlit
  windowBase.i
  windowBytes.i
  sourceBase.i
  sourceBytes.i
  sourcePitch.i
  destinationBase.i
  destinationBytes.i
  width.i
  height.i
  destinationLayout.i
  paddedWidth.i
  paddedHeight.i
  timeoutUs.i
  *packed.AnvilVkBackendPackedCopy
EndStructure

; A complete level-zero optimal-image copy, with both resources resolved to
; mapped addresses before crossing the backend boundary.
Structure AnvilVkBackendTiledImageCopy Align #PB_Structure_AlignC
  windowBase.i
  windowBytes.i
  sourceBase.i
  sourceBytes.i
  destinationBase.i
  destinationBytes.i
  width.i
  height.i
  sourceLayout.i
  destinationLayout.i
  paddedWidth.i
  paddedHeight.i
  timeoutUs.i
EndStructure

; One closed optimal-to-optimal rectangle. Coordinates and dimensions are
; Vulkan texels; only the backend maps them to its tiled byte layout.
Structure AnvilVkBackendTiledRectCopy Align #PB_Structure_AlignC
  windowBase.i
  windowBytes.i
  sourceBase.i
  sourceBytes.i
  destinationBase.i
  destinationBytes.i
  width.i
  height.i
  sourceLayout.i
  destinationLayout.i
  paddedWidth.i
  paddedHeight.i
  sourceX.i
  sourceY.i
  destinationX.i
  destinationY.i
  regionWidth.i
  regionHeight.i
EndStructure

; Closed linear-to-optimal rectangle. Source coordinates use its actual row
; pitch and independently bounded source view. A buffer can expose exactly
; the requested rows while the destination retains its full image dimensions.
Structure AnvilVkBackendLinearTiledRectCopy Align #PB_Structure_AlignC
  windowBase.i
  windowBytes.i
  sourceBase.i
  sourceBytes.i
  sourcePitch.i
  sourceViewWidth.i
  sourceViewHeight.i
  destinationBase.i
  destinationBytes.i
  width.i
  height.i
  destinationLayout.i
  paddedWidth.i
  paddedHeight.i
  sourceX.i
  sourceY.i
  destinationX.i
  destinationY.i
  regionWidth.i
  regionHeight.i
EndStructure

; Level-zero UIF image rectangle to linear BGRA8 memory. The backend owns
; the physical tiled address calculation and the transfer engine.
Structure AnvilVkBackendTiledReadback Align #PB_Structure_AlignC
  windowBase.i
  windowBytes.i
  sourceBase.i
  sourceBytes.i
  destinationBase.i
  destinationBytes.i
  destinationPitch.i
  width.i
  height.i
  sourceLayout.i
  paddedWidth.i
  paddedHeight.i
  sourceX.i
  sourceY.i
  regionWidth.i
  regionHeight.i
EndStructure

; Entries share one ordered render-pass stream. A clear entry ignores all
; application pipeline, blend, scissor, viewport and sample-mask state.
#ANVIL_VK_RENDER_OP_DRAW = 0
#ANVIL_VK_RENDER_OP_CLEAR_RECT = 1
#ANVIL_VK_RENDER_OP_CLEAR_DEPTH_RECT = 2

Procedure.i avkEtc2BlockBytes(format.i)
  Select format
    Case #VK_FORMAT_ETC2_R8G8B8_UNORM_BLOCK To #VK_FORMAT_ETC2_R8G8B8A1_SRGB_BLOCK, #VK_FORMAT_EAC_R11_UNORM_BLOCK, #VK_FORMAT_EAC_R11_SNORM_BLOCK
      ProcedureReturn 8
    Case #VK_FORMAT_ETC2_R8G8B8A8_UNORM_BLOCK, #VK_FORMAT_ETC2_R8G8B8A8_SRGB_BLOCK, #VK_FORMAT_EAC_R11G11_UNORM_BLOCK, #VK_FORMAT_EAC_R11G11_SNORM_BLOCK
      ProcedureReturn 16
  EndSelect
  ProcedureReturn 0
EndProcedure

CompilerIf #ANVIL_VK_GENERAL = 0
  Procedure.i avkColorSrgb(format.i)
    ProcedureReturn Bool(format=#VK_FORMAT_R8G8B8A8_SRGB Or format=#VK_FORMAT_B8G8R8A8_SRGB Or format=#VK_FORMAT_A8B8G8R8_SRGB_PACK32)
  EndProcedure
CompilerEndIf

Declare.i avkBackendMoreCaps()

CompilerIf #ANVIL_VK_GENERAL = 0
  ; A color format with a texel of its own that this backend draws into as
  ; rows. Its transfers, clears and targets go the way of the BGRA8 images.
  Procedure.i avkRasterColor(format.i)
    ProcedureReturn Bool(format=#VK_FORMAT_R5G6B5_UNORM_PACK16 And (avkBackendMoreCaps() & #ANVIL_VK_MORE_R5G6B5_TARGET))
  EndProcedure
CompilerEndIf

; Color formats that keep their native texel in tiled storage, with their
; texel size in bytes. Zero means the format is not stored this way.
Procedure.i avkTiledColorTexelBytes(format.i)
  Select format
    Case #VK_FORMAT_R8_UNORM,#VK_FORMAT_R8_SNORM
      ProcedureReturn 1
    Case #VK_FORMAT_R8G8_UNORM,#VK_FORMAT_R8G8_SNORM,#VK_FORMAT_B4G4R4A4_UNORM_PACK16,#VK_FORMAT_R5G6B5_UNORM_PACK16,#VK_FORMAT_A1R5G5B5_UNORM_PACK16,#VK_FORMAT_R16_SFLOAT
      ProcedureReturn 2
    Case #VK_FORMAT_R8G8B8A8_SRGB,#VK_FORMAT_B8G8R8A8_SRGB,#VK_FORMAT_A8B8G8R8_SRGB_PACK32
      ProcedureReturn 4
    Case #VK_FORMAT_R8G8B8A8_SNORM,#VK_FORMAT_A8B8G8R8_SNORM_PACK32,#VK_FORMAT_A2B10G10R10_UNORM_PACK32,#VK_FORMAT_R16G16_SFLOAT
      ProcedureReturn 4
    Case #VK_FORMAT_R16G16B16A16_SFLOAT,#VK_FORMAT_R32G32_SFLOAT
      ProcedureReturn 8
    Case #VK_FORMAT_R32G32B32A32_SFLOAT
      ProcedureReturn 16
  EndSelect
  ProcedureReturn 0
EndProcedure

CompilerIf #ANVIL_VK_GENERAL = 0
  ; The formats a uniform texel buffer can hold: what the texture unit decodes
  ; as float from plain consecutive texels. Zero means the format is not one.
  Procedure.i avkUniformTexelBytes(format.i)
    Select format
      Case #VK_FORMAT_R8G8B8A8_UNORM,#VK_FORMAT_B8G8R8A8_UNORM,#VK_FORMAT_A8B8G8R8_UNORM_PACK32,#VK_FORMAT_R32_SFLOAT,#VK_FORMAT_B10G11R11_UFLOAT_PACK32
        ProcedureReturn 4
      Case #VK_FORMAT_R8_UNORM,#VK_FORMAT_R8_SNORM,#VK_FORMAT_R8G8_UNORM,#VK_FORMAT_R8G8_SNORM,#VK_FORMAT_R8G8B8A8_SNORM,#VK_FORMAT_A8B8G8R8_SNORM_PACK32,#VK_FORMAT_A2B10G10R10_UNORM_PACK32,#VK_FORMAT_R16_SFLOAT,#VK_FORMAT_R16G16_SFLOAT,#VK_FORMAT_R16G16B16A16_SFLOAT,#VK_FORMAT_R32G32_SFLOAT,#VK_FORMAT_R32G32B32A32_SFLOAT
        ProcedureReturn avkTiledColorTexelBytes(format)
    EndSelect
    ProcedureReturn 0
  EndProcedure
CompilerEndIf

; How a tiled color format stores one logical RGBA component: its width in
; bits, its position in the texel shifted by 8 and its number coding shifted
; by 16. Zero means the format has no such component. Clears and blits
; encode through this one table.
#ANVIL_VK_CODE_UNORM = 1
#ANVIL_VK_CODE_SNORM = 2
#ANVIL_VK_CODE_SRGB = 3
#ANVIL_VK_CODE_SFLOAT = 4

CompilerIf #ANVIL_VK_GENERAL = 0
  Procedure.i avkTiledColorField(format.i,component.i)
    Define code.i=#ANVIL_VK_CODE_UNORM,width.i=8,count.i=4,position.i=-1
    Select format
      Case #VK_FORMAT_R8_UNORM : count=1
      Case #VK_FORMAT_R8G8_UNORM : count=2
      Case #VK_FORMAT_R8_SNORM : count=1 : code=#ANVIL_VK_CODE_SNORM
      Case #VK_FORMAT_R8G8_SNORM : count=2 : code=#ANVIL_VK_CODE_SNORM
      Case #VK_FORMAT_R8G8B8A8_SNORM,#VK_FORMAT_A8B8G8R8_SNORM_PACK32 : code=#ANVIL_VK_CODE_SNORM
      Case #VK_FORMAT_R8G8B8A8_SRGB,#VK_FORMAT_A8B8G8R8_SRGB_PACK32,#VK_FORMAT_B8G8R8A8_SRGB
        ; Alpha is linear in every sRGB format.
        If component<3
          code=#ANVIL_VK_CODE_SRGB
          If format=#VK_FORMAT_B8G8R8A8_SRGB : position=8*(2-component) : EndIf
        EndIf
      Case #VK_FORMAT_B4G4R4A4_UNORM_PACK16
        width=4 : position=4*(component+1) : If component=3 : position=0 : EndIf
      Case #VK_FORMAT_R5G6B5_UNORM_PACK16
        count=3 : width=5 : position=0
        If component=0 : position=11 : ElseIf component=1 : position=5 : width=6 : EndIf
      Case #VK_FORMAT_A1R5G5B5_UNORM_PACK16
        width=5 : position=10-5*component : If component=3 : position=15 : width=1 : EndIf
      Case #VK_FORMAT_A2B10G10R10_UNORM_PACK32
        width=10 : position=10*component : If component=3 : width=2 : EndIf
      Case #VK_FORMAT_R16_SFLOAT : count=1 : width=16 : code=#ANVIL_VK_CODE_SFLOAT
      Case #VK_FORMAT_R16G16_SFLOAT : count=2 : width=16 : code=#ANVIL_VK_CODE_SFLOAT
      Case #VK_FORMAT_R16G16B16A16_SFLOAT : width=16 : code=#ANVIL_VK_CODE_SFLOAT
      Case #VK_FORMAT_R32G32_SFLOAT : count=2 : width=32 : code=#ANVIL_VK_CODE_SFLOAT
      Case #VK_FORMAT_R32G32B32A32_SFLOAT : width=32 : code=#ANVIL_VK_CODE_SFLOAT
      Default : ProcedureReturn 0
    EndSelect
    If component<0 Or component>=count : ProcedureReturn 0 : EndIf
    If position<0 : position=width*component : EndIf
    ProcedureReturn width | (position<<8) | (code<<16)
  EndProcedure
CompilerEndIf

CompilerIf #ANVIL_VK_GENERAL = 0
  Procedure.i avkTiledColorTarget(format.i)
    ProcedureReturn Bool(avkTiledColorTexelBytes(format) And avkRasterColor(format)=0)
  EndProcedure
CompilerEndIf

CompilerIf #ANVIL_VK_GENERAL = 0
  ; A shader's color leaves for the tile buffer blue first, the order of the
  ; display's texels, and the tile store exchanges the two where the image
  ; needs it. The store cannot do that for a format without a blue byte in
  ; the same place, so the shaders of a pass with one of these write red first
  ; into every target of it.
  Procedure.i avkRedFirstTarget(format.i)
    Select format
      Case #VK_FORMAT_R8_UNORM,#VK_FORMAT_R8G8_UNORM,#VK_FORMAT_R5G6B5_UNORM_PACK16,#VK_FORMAT_A2B10G10R10_UNORM_PACK32,#VK_FORMAT_R16_SFLOAT,#VK_FORMAT_R16G16_SFLOAT,#VK_FORMAT_R16G16B16A16_SFLOAT
        ProcedureReturn 1
    EndSelect
    ProcedureReturn 0
  EndProcedure

  ; Colors of 32-bit floats. Shaders write them as they are, red first, and
  ; neither the blender nor a resolving tile store takes them.
  Procedure.i avkFloat32Target(format.i)
    ProcedureReturn Bool(format=#VK_FORMAT_R32_SFLOAT Or format=#VK_FORMAT_R32G32_SFLOAT Or format=#VK_FORMAT_R32G32B32A32_SFLOAT)
  EndProcedure

  ; Vulkan 1.0 requires blits into every one of these but the signed
  ; normalized formats.
  Procedure.i avkTiledBlitDestination(format.i)
    Define field.i=avkTiledColorField(format,0)
    ProcedureReturn Bool(field And (field>>16)<>#ANVIL_VK_CODE_SNORM)
  EndProcedure

  ; The texture unit returns these formats unfiltered.
  Procedure.i avkUnfilteredFormat(format.i)
    Select format
      Case #VK_FORMAT_R32_SFLOAT,#VK_FORMAT_R32G32_SFLOAT,#VK_FORMAT_R32G32B32A32_SFLOAT,#VK_FORMAT_D16_UNORM : ProcedureReturn 1
    EndSelect
    ProcedureReturn 0
  EndProcedure

  ; Zero means the format uses its regular image transfer path.
  Procedure.i avkTiledTransferBytes(format.i)
    If avkRasterColor(format) : ProcedureReturn 0 : EndIf
    ProcedureReturn avkTiledColorTexelBytes(format) | avkEtc2BlockBytes(format)
  EndProcedure

  Procedure.i avkPackedDepthFormat(format.i)
    ProcedureReturn Bool(format=#VK_FORMAT_D24_UNORM_S8_UINT Or format=#VK_FORMAT_X8_D24_UNORM_PACK32)
  EndProcedure
CompilerEndIf

Structure AnvilVkBackendDepthTarget Align #PB_Structure_AlignC
  base.i
  bytes.i
  pitch.i
  load.i
  store.i
  depthOnly.i
  clearBits.l
  format.l
  stencilClear.l
  stencilLoad.l
  stencilStore.l
EndStructure

Structure AnvilVkBackendTargetLayout Align #PB_Structure_AlignC
  paddedHeight.l       ; texels, as returned by the image planner
  memoryFormat.a       ; backend-owned, zero for linear storage
  samples.a            ; zero or one for ordinary single-sample targets
  swapRedBlue.a        ; swap attachment load and store channels
  nativeFormat.a       ; zero for the common RGBA8 tile path, otherwise the VkFormat
  clearHigh.i          ; a clear color's bits past 64, for formats of 128
  *depth.AnvilVkBackendDepthTarget
EndStructure

Structure AnvilVkBackendColorSurface Align #PB_Structure_AlignC
  base.i
  bytes.i
  pitch.i
  paddedHeight.i
  memoryFormat.i
  swapRedBlue.i
  nativeFormat.i
EndStructure

Structure AnvilVkBackendColorTarget Align #PB_Structure_AlignC
  color.AnvilVkBackendColorSurface
  resolve.AnvilVkBackendColorSurface
  clearBgra.i
  clearHigh.i
  load.i
  store.i
EndStructure

Structure AnvilVkBackendColorPass Align #PB_Structure_AlignC
  width.i
  height.i
  samples.i
  count.i
  targets.AnvilVkBackendColorTarget[#ANVIL_VK_MAX_COLOR_TARGETS]
  *depth.AnvilVkBackendDepthTarget
EndStructure

Structure AnvilVkStencilState Align #PB_Structure_AlignC
  enabled.i
  face.VkStencilOpState[2]
EndStructure

Structure AnvilVkBackendDraw Align #PB_Structure_AlignC
  kind.i              ; #ANVIL_VK_RENDER_OP_*
  pipeline.i          ; the backend's own pipeline slot
  targetBase.i        ; the colour attachment's first byte
  targetBytes.i
  width.i
  height.i
  pitch.i
  clearBgra.i         ; used only when loadColor is zero
  loadColor.i         ; exactly 0 (clear) or 1 (preserve); shared by the entire pass
  bindingCount.i      ; how many AnvilVkBackendBinding records follow
  bindings.i          ; the address of the first of them
  vertexCount.i
  firstVertex.i
  ; Zero indexBase is a non-indexed draw. Otherwise it names the first byte
  ; of the bound index-buffer range, indexBytes bounds that range, firstVertex
  ; is firstIndex, and maxVertex is the largest effective vertex after baseVertex
  ; during whole-list preflight. The backend independently checks that value
  ; before using it to bound vertex fetch.
  indexBase.i
  indexBytes.i
  indexType.l
  baseVertex.l
  maxVertex.i
  sampleMask.i        ; bit zero is the one rasterisation sample's coverage
  blendMode.i         ; #ANVIL_VK_BLEND_*, already validated and normalized
  ; One positive whole-pixel viewport captured for this draw, with a
  ; nonnegative origin and bounds inside the live target geometry.
  ; Draw viewports use 1/128 pixel units with FRACTIONAL_VIEWPORT.
  ; Attachment clear rectangles and other backends use whole pixels.
  viewportX.i
  viewportY.i
  viewportW.i
  viewportH.i
  viewportDepth.q     ; binary32 minDepth in the low word, maxDepth in the high word
  ; The exact scissor captured for this draw. Offsets remain signed and
  ; extents remain the registry's uint32 values until the target-owning
  ; backend intersects them with the live framebuffer without overflow.
  scissorX.i
  scissorY.i
  scissorW.i
  scissorH.i
  pushBase.i          ; the push-constant block, or 0
  pushBytes.i
  ; THE UNIFORM BUFFER THE BOUND DESCRIPTOR SET RESOLVED TO, already
  ; validated: live, bound, big enough, and named by a set layout that
  ; matches what the fragment shader asked for. Zero when the pipeline's
  ; colour does not come from a descriptor.
  uniformBase.i
  uniformBytes.i
  ; One sampled image, resolved from the bound descriptor at submit time.
  ; The pointer names staging owned by the portable pipeline layer and remains
  ; valid until the submission completes. Zero when the shader has no texture.
  sampledImage.i
  clearRectX.i
  clearRectY.i
  clearRectW.i
  clearRectH.i
  clearRectBgra.i
  clearRectHigh.i
  instanceCount.i      ; positive for a draw; zero for a clear entry
  firstInstance.i      ; Vulkan's firstInstance, before the instance divisor
  targetLayout.AnvilVkBackendTargetLayout
  cullMode.i
  frontFace.i
  depthCompare.i      ; zero disables testing, otherwise VkCompareOp plus one
  depthWrite.i
  disabledColorComponents.i ; Vulkan RGBA component flags
  *blendEquation.AnvilVkBlendEquation ; owned by the referenced pipeline
  blendConstants01.q
  blendConstants23.q
  depthBiasEnable.i
  depthBiasConstantBits.l
  depthBiasSlopeBits.l
  clearRectAspects.l
  clearRectStencil.l
  clearRectColorAttachment.l
  stencil.AnvilVkStencilState
  occlusionCounter.i   ; GPU address, or zero when sample counting is disabled
EndStructure

; One already-closed ordered draw list. `draws` points to `drawCount`
; contiguous AnvilVkBackendDraw records whose nested pointers all remain live
; until the one outstanding submission completes. A list-capable backend must
; accept or reject the complete list before executing its first element. It
; must merge overlapping/adjacent exact binding intervals across the list and
; only then apply target cache-line rounding; repeatedly cleaning from each
; binding base through its largest vertex is an O(N^2) prefix walk. Likewise,
; pipeline cache work consumes the target's exact live record/template and
; dynamic CS/VS-uniform spans, never an unconditional fixed pipeline prefix.
Structure AnvilVkBackendDrawList Align #PB_Structure_AlignC
  drawCount.i
  draws.i
  validateOnly.i       ; color-array backends can close a layer job without launching it
  *colorPass.AnvilVkBackendColorPass
EndStructure

; One closed, synchronous pipeline-build transaction. Both IR pointers name
; live VkShaderModules only for the duration of avkBackendPipelineBuild; a
; successful backend must retain executable bytes and exact patch metadata,
; never either pointer. The portable layer validates both module slots and IR
; generations immediately before this synchronous call; the backend therefore
; receives no unverifiable lifetime token of its own.
Structure AnvilVkBackendPipelineBuildInfo Align #PB_Structure_AlignC
  pipeline.i
  dynamicViewport.i   ; nonzero when CS/VS viewport uniforms are per draw
  base.i
  bytes.i
  vertexIr.i
  fragmentIr.i
  discardRaster.i
  emptyFragment.i     ; rasterize, but the shader writes no color
EndStructure

; ----------------------------------------------------------------------
;  THE BACKEND SEAM.
; ----------------------------------------------------------------------
Declare.i avkBackendCaps()
Declare.i avkBackendName()
Declare.i avkBackendPrepare()
Declare.i avkBackendHeapBase()
Declare.i avkBackendHeapBytes()
Declare.i avkBackendMemoryTypeCount()
Declare.i avkBackendMemoryTypeFlags(index.i)
Declare.i avkBackendMemoryTypeHeap(index.i)
Declare.i avkBackendHeapCount()
Declare.i avkBackendHeapSizeOf(index.i)
Declare.i avkBackendHeapFlagsOf(index.i)
Declare.i avkBackendImageAlignment()
Declare.i avkBackendImageCopySourceAlignment()
Declare.i avkBackendRowPitchFor(width.i)
Declare.i avkBackendMaxImageDimension2D()
Declare avkBackendRenderAreaGranularity(*out.VkExtent2D)
; Largest dimension this backend can truthfully consume through an actual
; sampled-image instruction. Zero means no sampling path is implemented.
Declare.i avkBackendSampledMaxDimension2D(tiling.i)
Declare.i avkBackendImagePlan(width.i, height.i, format.i, tiling.i, usage.i, *plan.AnvilVkBackendImagePlan)
Declare.i avkBackendSubmitBufferCopy(source.i, destination.i, bytes.i)
Declare.i avkBackendSubmitBufferFill(destination.i, bytes.i, data.i)
Declare.i avkBackendPoll()
Declare.i avkBackendLastNativeError()
Declare.i avkBackendTicksUs()
; A shader stage on its way through the backend's compiler. The answers stay in
; the compiler's memory until the next shader.
#ANVIL_VK_MAX_VERTEX_ATTRIBUTES = 16
#ANVIL_VK_MAX_VERTEX_BINDINGS = 16
#ANVIL_VK_MAX_VARYINGS = 80
#ANVIL_VK_MAX_FRAGMENT_INPUTS = 64
Structure AnvilVkFloats Align #PB_Structure_AlignC
  v.f[6]
EndStructure
Structure AnvilVkStageKey Align #PB_Structure_AlignC
  list.i : count.i                     ; vertex: the numbers the fragment shader reads, in its order
  coordinate.l                         ; vertex: the program for binning
  points.l : samples.l : alphaCover.l
  format.l[4]                          ; fragment: what the attachments are, 0 for none
  blueFirst.l                          ; vertex: attributes with red and blue swapped, a bit a location
  first.l                              ; fragment: the attachment that location 0 stands for; binning: 1 + a location it has to read
  flatDepth.l : alphaOne.l             ; fragment: the first color's alpha becomes one
  clip.l : pad.l                       ; fragment: clip distances to look at
EndStructure
Structure AnvilVkStageInfo Align #PB_Structure_AlignC
  attribute.a[16]                      ; vertex: numbers read at each location
  vary.l[80] : varyCount.l             ; fragment: its inputs in order, place | interpolation << 16
  reads.l                              ; vertex: 1 instance, 2 first instance, 4 vertex number
  inputWords.l : outputWords.l
  writesDepth.l : covers.l : stores.l : single.l : registers.l
  four.l : fill.l                      ; four threads share a processor
  early.l : bySample.l                 ; fragment: the depth and stencil tests come before the shader; it runs for every sample
  blank.i                              ; fragment: its only color is one nobody asked for, and is not to be seen
EndStructure
Structure AnvilVkBackendProgram Align #PB_Structure_AlignC
  stage.i                              ; SPIR-V execution model
  code.i
  codeBytes.i
  entry.i                              ; the entry point's name
  specMap.i                            ; VkSpecializationMapEntry records
  specCount.i
  specData.i
  specBytes.i
  ; answers
  error.i                              ; what was wrong, as a sentence
  program.i
  programBytes.i
  recipe.i                             ; VscUniform records: the words a launch hands over
  recipeWords.i
  resources.i                          ; VscRes records
  resourceCount.i
  invocations.i                        ; of one workgroup
  groupsTogether.i                     ; workgroups the hardware packs together
  slots.i                              ; workgroups whose memory exists at once
  sharedBytes.i                        ; workgroup memory
  threadBytes.i                        ; memory for all threads together
  rawWords.i                           ; the driver's own shaders: words an image store without a format writes
  key.AnvilVkStageKey                  ; vertex and fragment shaders: what the pipeline says about them
  info.AnvilVkStageInfo                ; and what they say about themselves
  four.i                               ; it needs so few registers that four threads share a processor instead of two
EndStructure
Declare.i avkBackendProgramCompile(*job.AnvilVkBackendProgram)
; The 32 bytes the texture unit reads about an image and about a sampler. The first
; answers 0 for a format the unit does not read.
Declare.i avkBackendTextureRecord(at.i,*s.AnvilVkBackendSampledImage)
Declare.i avkBackendFormatInfo(format.i,*info.AnvilVkFormatInfo)
; Offsets, tiling and sizes of every level into the plans at *levels.
Declare.i avkBackendImageLayout(*shape.AnvilVkBackendImageShape,*levels)
Declare avkBackendSamplerRecord(at.i,*s.AnvilVkBackendSampledImage)
; The program was written to this GPU memory.
Declare avkBackendProgramReady(base.i, bytes.i)

; ----------------------------------------------------------------------
;  RENDER PASSES AS JOBS (vk_graphics.pbi)
; ----------------------------------------------------------------------
; What a pipeline fixes unless it says that commands do.
Structure AnvilVkFixed Align #PB_Structure_AlignC
  topology.l : restart.l : discard.l : cull.l : front.l : biasOn.l
  depthTest.l : depthWrite.l : depthCompare.l : stencilTest.l
  ops.l[8]                             ; fail, pass, depth fail, compare; front and back
  stride.l[16]
EndStructure
Structure AnvilVkAttribute Align #PB_Structure_AlignC
  format.l : binding.l : offset.l
EndStructure
; Everything a graphics pipeline fixes, and where its programs are.
Structure AnvilVkGraphics Align #PB_Structure_AlignC
  bias.l[3] : lineWidth.l
  samples.l : sampleMask.l : alphaCover.l : dynamic.l
  flatDepth.l : fill.l                 ; the fragment shader maps the depth into the viewport's range; triangles as 1 lines, 2 points
  depthFormat.l : parts.l              ; what the pass has of it: bit 0 the depth, bit 1 the stencil
  stencil.VkStencilOpState[2]          ; the masks and references; the rest is in fixed
  fixed.AnvilVkFixed
  colors.l : outputs.l : format.l[4]
  blend.VkPipelineColorBlendAttachmentState[4]
  constants.l[4]
  viewport.l[6] : scissor.l[4]
  bySample.l : unused.l                ; the shader has to run for every sample
  blueFirst.l : alphaOne.l : clip.l    ; clip: how many clip distances the vertices have
  attribute.AnvilVkAttribute[16]
  rate.l[16]
  info.AnvilVkStageInfo[3]             ; binning, vertex, fragment
  codeBase.i : codeAt.i[3] : defaultsAt.i
  native.i[8]                          ; the backend's own
EndStructure
Structure AnvilVkBackendSurface Align #PB_Structure_AlignC
  base.i : format.i : layout.i
  pitch.i : height.i : bytes.i         ; bytes a row, 0 for a tiling; rows of texels its memory has
  load.i : store.i                     ; bit 0 the color or depth, bit 1 the stencil; for a resolve what of it
  shared.i                             ; the processor may look at it: linear
  clear.l[4]                           ; a VkClearValue
EndStructure
Structure AnvilVkBackendPass Align #PB_Structure_AlignC
  width.i : height.i : samples.i : colors.i : draws.i : needed.i
  wait.i                               ; work of the driver follows at once: no answer before it is done
  uncounted.i                          ; in a pass with queries: where samples may be counted that nobody asks for
  x.i : y.i : w.i : h.i                ; the render area
  color.AnvilVkBackendSurface[4] : resolve.AnvilVkBackendSurface[4] : depth.AnvilVkBackendSurface : depthResolve.AnvilVkBackendSurface
EndStructure
Structure AnvilVkDrawMemory Align #PB_Structure_AlignC
  uniforms.i[3] : record.i
  made.i                               ; the record is written already and has so many attributes; 0: the backend writes it
  vertexBase.i[16] : vertexBytes.i[16]
EndStructure
Structure AnvilVkBackendVertices Align #PB_Structure_AlignC
  count.i : instances.i : first.i : vertexOffset.i : firstInstance.i
  indexBase.i : indexBytes.i : indexType.i
EndStructure
; A recorded dispatch or draw: the pipeline, sets, dynamic offsets and constants.
Structure AnvilVkRecordedCompute Align #PB_Structure_AlignC
  pipeline.i
  groups.i[3] : base.i[3]
  indirect.i : indirectOffset.i
  sets.i[4]
  dynamic.l[64]
  push.l[32]
EndStructure
Structure AnvilVkDrawState Align #PB_Structure_AlignC
  bind.AnvilVkRecordedCompute
  vertexBuffer.i[16] : vertexOffset.i[16] : vertexSize.i[16]           ; a size of 0: to the end
  indexBuffer.i : indexOffset.i : indexType.i
  viewport.l[6] : scissor.l[4] : constants.l[4]
  bias.l[3] : lineWidth.l
  stencil.l[6]                         ; compare mask, write mask, reference; front and back
  fixed.AnvilVkFixed
EndStructure
Structure AnvilVkGraphicsOp Align #PB_Structure_AlignC
  pass.i : framebuffer.i : clears.i    ; a render pass begins
  x.i : y.i : w.i : h.i
  state.i                              ; a draw
  indexed.i : count.i : instances.i : first.i : vertexOffset.i : firstInstance.i
  buffer.i : offset.i : draws.i : stride.i
  counter.i : counterAt.i              ; a buffer with the number of draws, draws at most
  list.i                               ; the host block with as many draws one after another in the same state, or 0
  value.l[4]                           ; a clear of attachment first; count has the aspects
  own.i                                ; the pass and framebuffer belong to this operation
EndStructure
; Can a vertex attribute have the format? *how takes the backend's word for it.
Declare.i avkBackendVertexFormat(format.i, *how)
Declare avkBackendGraphicsReady(*g.AnvilVkGraphics)
; Round the four words of a clear value to what a color format can hold.
Declare avkBackendClearColor(format.i, *value)
Declare.i avkBackendPassOpen(*pass.AnvilVkBackendPass)
Declare.i avkBackendPassState(*g.AnvilVkGraphics, *state.AnvilVkDrawState, *memory.AnvilVkDrawMemory)
Declare.i avkBackendPassVertices(*g.AnvilVkGraphics, *draw.AnvilVkBackendVertices)
Declare avkBackendPassCounter(address.i)
; ranges are what the processor wrote and the job reads. JOB_DONE, JOB_PENDING or -1.
Declare.i avkBackendPassClose(*ranges, count.i, stores.i)
Declare avkBackendPassDrop()

; One dispatch. The queue owns the memory and every buffer in ranges. A failed
; call can be rolled back only while mayHaveLaunched is zero.
Structure AnvilVkBackendDispatch Align #PB_Structure_AlignC
  codeBase.i
  codeBytes.i
  uniformBase.i
  uniformBytes.i
  memoryBase.i
  memoryBytes.i
  groupsX.i
  groupsY.i
  groupsZ.i
  baseX.i : baseY.i : baseZ.i          ; the number of the first workgroup
  invocations.i
  groupsTogether.i
  slots.i
  ranges.i                             ; pairs of address and length
  rangeCount.i
  timeoutUs.i
  mayHaveLaunched.i
  four.i                               ; four threads a processor
EndStructure
Declare.i avkBackendSubmitDispatch(*job.AnvilVkBackendDispatch)
#ANVIL_VK_MAX_WORKGROUPS = 65535       ; in each direction
#ANVIL_VK_MAX_WORKGROUP_SIZE = 256     ; invocations, and in each direction
#ANVIL_VK_MAX_WORKGROUP_MEMORY = 32768

; One backend-owned GPU lease excludes queue work from a direct producer.
; A negative state is quarantined: only a proven hardware completion may
; release a held lease, and no caller can release a quarantined one.
#ANVIL_VK_GPU_LEASE_QUEUE = 1
#ANVIL_VK_GPU_LEASE_EXTERNAL = 2
Declare.i avkBackendGpuLeaseAcquire(owner.i)
Declare.i avkBackendGpuLeaseRelease(owner.i)
Declare.i avkBackendGpuLeaseQuarantine(owner.i)
Declare.i avkBackendGpuLeaseState()
Declare.i avkBackendGpuLeaseRequired()

Declare avkBackendPipelineRelease(pipe.i)
CompilerIf #ANVIL_VK_GENERAL = 0
  Declare.i avkTargetSupported(base.i,bytes.i,w.i,h.i,pitch.i,format.i,draw.i)
  Declare.i avkBackendImageCopyValidate(*copy.AnvilVkBackendImageCopy)
  Declare.i avkBackendImageCopyBatchReady()
  Declare.i avkBackendSubmitImageCopy(*copy.AnvilVkBackendImageCopy)
  Declare.i avkBackendTiledImageCopyValidate(*copy.AnvilVkBackendTiledImageCopy)
  Declare.i avkBackendSubmitTiledImageCopy(*copy.AnvilVkBackendTiledImageCopy)
  Declare.i avkBackendTiledRectCopyValidate(*copy.AnvilVkBackendTiledRectCopy)
  Declare.i avkBackendSubmitTiledRectCopy(*copy.AnvilVkBackendTiledRectCopy)
  Declare.i avkBackendTiledEdgeTailCopyValidate(*copy.AnvilVkBackendTiledRectCopy)
  Declare.i avkBackendSubmitTiledEdgeTailCopy(*copy.AnvilVkBackendTiledRectCopy)
  Declare.i avkBackendTiledMicroCopyValidate(*copy.AnvilVkBackendTiledRectCopy)
  Declare.i avkBackendSubmitTiledMicroCopy(*copy.AnvilVkBackendTiledRectCopy)
  Declare.i avkBackendLinearTiledRectCopyValidate(*copy.AnvilVkBackendLinearTiledRectCopy)
  Declare.i avkBackendSubmitLinearTiledRectCopy(*copy.AnvilVkBackendLinearTiledRectCopy)
  Declare.i avkBackendLinearTiledMicroCopyValidate(*copy.AnvilVkBackendLinearTiledRectCopy)
  Declare.i avkBackendSubmitLinearTiledMicroCopy(*copy.AnvilVkBackendLinearTiledRectCopy)
  Declare.i avkBackendLinearTiledGridCopyValidate(*copy.AnvilVkBackendLinearTiledRectCopy)
  Declare.i avkBackendSubmitLinearTiledGridCopy(*copy.AnvilVkBackendLinearTiledRectCopy)
  Declare.i avkBackendTiledReadbackValidate(*copy.AnvilVkBackendTiledReadback)
  Declare.i avkBackendSubmitTiledReadback(*copy.AnvilVkBackendTiledReadback)
  Declare.i avkBackendTiledMicroReadbackValidate(*copy.AnvilVkBackendTiledReadback)
  Declare.i avkBackendSubmitTiledMicroReadback(*copy.AnvilVkBackendTiledReadback)
  Declare.i avkBackendSubmitBufferCopyRows(source.i, sourcePitch.i, destination.i, destinationPitch.i, rowBytes.i, rows.i)
  Declare.i avkBackendClearSupported(base.i, bytes.i, w.i, h.i, pitch.i)
  Declare.i avkBackendSubmitClear(base.i, bytes.i, w.i, h.i, pitch.i, bgra.i, loadColor.i)
  Declare.i avkBackendColorPassValidate(*pass.AnvilVkBackendColorPass)
  Declare.i avkBackendSubmitColorPass(*pass.AnvilVkBackendColorPass)
  Declare.i avkBackendSubmitTargetClear(base.i, bytes.i, w.i, h.i, pitch.i, bgra.i, loadColor.i, *target.AnvilVkBackendTargetLayout)
  Declare.i avkBackendPipelineBytes()
  Declare.i avkBackendPipelineBuild(*build.AnvilVkBackendPipelineBuildInfo)
  Declare.i avkBackendDrawSupported(base.i, bytes.i, w.i, h.i, pitch.i)
  Declare.i avkBackendSubmitDraw(*payload)
CompilerEndIf

; EVERY SLOT TABLE IS ONE ELEMENT LONGER THAN ITS MAXIMUM. Slot 0 means
; "no object", so live slots run 1..MAX and a table dimensioned to MAX
; would have its last slot land one element past the end. That is exactly
; what the first version of this file did, on every object type at once,
; and it is invisible until the table is full - the allocator only ever
; reaches the last slot when everything before it is taken.
; Optional read-only extension-child checks. Zero keeps core-only composition.
; A check must not destroy children or re-enter this ownership transition.
Global *avkDeviceChildGuard = 0, *avkInstanceChildGuard = 0

Global Dim avkInstLive.a[#ANVIL_VK_MAX_INSTANCES + 1]
Global Dim avkInstGen.i[#ANVIL_VK_MAX_INSTANCES + 1]
Global Dim avkInstSurfaceEnabled.a[#ANVIL_VK_MAX_INSTANCES + 1]
Global Dim avkInstExtensions.i[#ANVIL_VK_MAX_INSTANCES + 1]     ; one bit each, in the order of vk_extensions.pbi
Global Dim avkPhysLive.a[#ANVIL_VK_MAX_PHYSICAL_DEVICES + 1]
Global Dim avkPhysGen.i[#ANVIL_VK_MAX_PHYSICAL_DEVICES + 1]
Global Dim avkPhysInst.i[#ANVIL_VK_MAX_PHYSICAL_DEVICES + 1]
Global Dim avkDevLive.a[#ANVIL_VK_MAX_DEVICES + 1]
Global Dim avkDevExtensions.i[#ANVIL_VK_MAX_DEVICES + 1]
Global Dim avkDevGen.i[#ANVIL_VK_MAX_DEVICES + 1]
Global Dim avkDevPhys.i[#ANVIL_VK_MAX_DEVICES + 1]
Global Dim avkDevRobustBuffers.a[#ANVIL_VK_MAX_DEVICES + 1]
Global Dim avkDevEtc2.a[#ANVIL_VK_MAX_DEVICES + 1]
Global Dim avkDevSamplerCount.u[#ANVIL_VK_MAX_DEVICES + 1]
Global Dim avkQueueLive.a[#ANVIL_VK_MAX_QUEUES + 1]
Global Dim avkQueueGen.i[#ANVIL_VK_MAX_QUEUES + 1]
Global Dim avkQueueDev.i[#ANVIL_VK_MAX_QUEUES + 1]
Global Dim avkPoolLive.a[#ANVIL_VK_MAX_COMMAND_POOLS + 1]
Global Dim avkPoolGen.i[#ANVIL_VK_MAX_COMMAND_POOLS + 1]
Global Dim avkPoolDev.i[#ANVIL_VK_MAX_COMMAND_POOLS + 1]
Global Dim avkPoolFlags.i[#ANVIL_VK_MAX_COMMAND_POOLS + 1]
Global Dim avkCmdLive.a[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkHandleGen.l[#ANVIL_VK_MAX_COMMAND_HANDLES+1]
CompilerIf #ANVIL_VK_MAX_COMMAND_POOLS > $FFFF Or #ANVIL_VK_MAX_COMMAND_BUFFERS > 255
  CompilerError "a command buffer's pool has to fit sixteen bits, and its recording eight"
CompilerEndIf
Global Dim avkHandlePool.u[#ANVIL_VK_MAX_COMMAND_HANDLES+1]
Global Dim avkHandleLevel.a[#ANVIL_VK_MAX_COMMAND_HANDLES+1]
Global Dim avkHandleRecord.a[#ANVIL_VK_MAX_COMMAND_HANDLES+1]
Global Dim avkHandleNextFree.l[#ANVIL_VK_MAX_COMMAND_HANDLES+1]
Global Dim avkRecordHandle.i[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]
Global avkHandleHigh.i,avkHandleFree.i,avkHandleCount.i
Global Dim avkCmdPool.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCmdLevel.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCmdState.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCmdBeginFlags.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkCmdOps.i[#ANVIL_VK_MAX_COMMAND_BUFFERS + 1]
Global Dim avkEventLive.a[#ANVIL_VK_MAX_EVENTS + 1]
Global Dim avkEventGen.u[#ANVIL_VK_MAX_EVENTS + 1]
Global Dim avkEventDev.a[#ANVIL_VK_MAX_EVENTS + 1]
Global Dim avkEventInFlight.l[#ANVIL_VK_MAX_EVENTS+1]
Global Dim avkEventSet.a[#ANVIL_VK_MAX_EVENTS + 1]
Global Dim avkCacheLive.a[#ANVIL_VK_MAX_PIPELINE_CACHES + 1]
Global Dim avkCacheGen.i[#ANVIL_VK_MAX_PIPELINE_CACHES + 1]
Global Dim avkCacheDev.i[#ANVIL_VK_MAX_PIPELINE_CACHES + 1]
Global Dim avkCacheDevGen.i[#ANVIL_VK_MAX_PIPELINE_CACHES + 1]

; ----------------------------------------------------------------------
;  THE VALIDATION FAULT RECORD.
;
;  Vulkan's void commands - vkCmdPipelineBarrier, vkCmdClearColorImage,
;  vkFreeMemory, vkDestroyImage, vkDestroyFence - have no return value,
;  and the specification's answer to misuse is undefined behaviour. Anvil
;  records a numeric code and a WHOLE SENTENCE here instead, and where the
;  specification allows it (a recording error) the command buffer is moved
;  to the invalid state so vkEndCommandBuffer reports the failure. Nothing
;  in this engine ever proceeds as though a refused call had succeeded.
; ----------------------------------------------------------------------
Global avkFaultCode.i = #ANVIL_VK_OK
Global avkFaultText.i = 0
Global avkFaultCount.i = 0

Procedure.i avkFault(code.i, text.i)
  avkFaultCode = code
  avkFaultText = text
  avkFaultCount = avkFaultCount + 1
  ProcedureReturn code
EndProcedure

Procedure AnvilVkFaultClear()
  avkFaultCode = #ANVIL_VK_OK
  avkFaultText = 0
EndProcedure

Procedure.i AnvilVkFaultCode()
  ProcedureReturn avkFaultCode
EndProcedure

; A whole sentence naming the numeric code, what it means and the first
; thing to check, or 0 if no call has been refused.
Procedure.i AnvilVkFaultText()
  ProcedureReturn avkFaultText
EndProcedure

Procedure.i AnvilVkFaultCount()
  ProcedureReturn avkFaultCount
EndProcedure

CompilerIf #ANVIL_VK_GENERAL = 0
  ; Copy word-aligned Vulkan state made up entirely of 32-bit words.
  Procedure avkCopyStateWords(source.i,destination.i,bytes.i)
    Define offset.i
    For offset=0 To bytes-4 Step 4
      PokeL(destination+offset,PeekL(source+offset))
    Next
  EndProcedure
CompilerEndIf

Procedure.i avkApiNameEquals(*actual, expected.i, maxBytes.i)
  Define n.i
  Define a.i
  Define b.i
  If *actual = 0 Or expected = 0 Or maxBytes < 1 : ProcedureReturn 0 : EndIf
  n = 0
  While n < maxBytes
    a = PeekA(*actual + n)
    b = PeekA(expected + n)
    If a <> b : ProcedureReturn 0 : EndIf
    If a = 0 : ProcedureReturn 1 : EndIf
    n = n + 1
  Wend
  ProcedureReturn 0
EndProcedure

CompilerIf #ANVIL_VK_GENERAL = 1
  Declare avkPrivateSweep()                          ; vk_newer.pbi
CompilerEndIf
Procedure.i avkNextGen(v.i)
  v = (v + 1) & $FFFF
  If v = 0                                           ; the numbers of this place come round again:
    CompilerIf #ANVIL_VK_GENERAL = 1 : avkPrivateSweep() : CompilerEndIf      ; no value may wait for an old one
    v = 1
  EndIf
  ProcedureReturn v
EndProcedure

; A free place in a table of objects, from the one taken last on, so that a full table is walked once and not for
; every object. *used is where place 0 says whether it is taken: a byte, or eight if a place has more; bytes from
; one place to the next. A number above most if every place is taken.
Global Dim avkPlaceLast.i[18]
Procedure.i avkPlace(table.i, *used, bytes.i, most.i)
  Define s.i, n.i, taken.i
  CompilerIf #ANVIL_VK_GENERAL = 1 : s = avkPlaceLast[table] : CompilerEndIf          ; small tables give the lowest one
  While n < most
    s = s + 1 : If s > most : s = 1 : EndIf
    If bytes = 1 : taken = PeekA(*used + s) : Else : taken = PeekI(*used + s * bytes) : EndIf
    If taken = 0 : avkPlaceLast[table] = s : ProcedureReturn s : EndIf
    n = n + 1
  Wend
  ProcedureReturn most + 1
EndProcedure
Procedure.i avkToken(kind.i, slot.i, gen.i)
  ProcedureReturn #ANVIL_VK_TOKEN_MAGIC | ((kind & $FF) << 40) | ((gen & $FFFF) << 16) | (slot & $FFFF)
EndProcedure

Procedure.i avkTokenKind(h.i)
  ProcedureReturn (h >> 40) & $FF
EndProcedure

Procedure.i avkTokenSlot(h.i)
  ProcedureReturn h & $FFFF
EndProcedure

Procedure.i avkTokenGen(h.i)
  ProcedureReturn (h >> 16) & $FFFF
EndProcedure

Procedure.i avkTokenShape(h.i, kind.i, cap.i)
  Define s.i
  If (h & #ANVIL_VK_TOKEN_MAGIC_MASK) <> #ANVIL_VK_TOKEN_MAGIC
    ProcedureReturn 0
  EndIf
  If avkTokenKind(h) <> kind
    ProcedureReturn 0
  EndIf
  s = avkTokenSlot(h)
  If s < 1 Or s > cap
    ProcedureReturn 0
  EndIf
  ProcedureReturn s
EndProcedure

CompilerIf #ANVIL_VK_GENERAL = 0
  ; Read a uint32_t member without the sign of PeekL's signed 32-bit load
  ; leaking into a 64-bit comparison. VK_QUEUE_FAMILY_IGNORED is $FFFFFFFF
  ; and must compare equal to the constant of the same name.
  Procedure.i avkPackedUfloat(format.i)
    ProcedureReturn Bool(format=#VK_FORMAT_E5B9G9R9_UFLOAT_PACK32 Or format=#VK_FORMAT_B10G11R11_UFLOAT_PACK32)
  EndProcedure

  Procedure.i avkRgba8Integer(format.i)
    Select format
      Case #VK_FORMAT_R8G8B8A8_UINT,#VK_FORMAT_R8G8B8A8_SINT,#VK_FORMAT_A8B8G8R8_UINT_PACK32,#VK_FORMAT_A8B8G8R8_SINT_PACK32
        ProcedureReturn 1
    EndSelect
    ProcedureReturn 0
  EndProcedure

  Procedure.i avkR32Integer(format.i)
    ProcedureReturn Bool(format = #VK_FORMAT_R32_UINT Or format = #VK_FORMAT_R32_SINT)
  EndProcedure
CompilerEndIf

CompilerIf #ANVIL_VK_GENERAL = 0
  Procedure.i avkIntegerColorClass(format.i)
    Select format
      Case #VK_FORMAT_R32_SINT,#VK_FORMAT_R8G8B8A8_SINT,#VK_FORMAT_A8B8G8R8_SINT_PACK32
        ProcedureReturn #VK_FORMAT_R32_SINT
      Case #VK_FORMAT_R32_UINT,#VK_FORMAT_R8G8B8A8_UINT,#VK_FORMAT_A8B8G8R8_UINT_PACK32
        ProcedureReturn #VK_FORMAT_R32_UINT
    EndSelect
    ProcedureReturn 0
  EndProcedure
CompilerEndIf

; The structure of a type in the chain behind *s, or 0. Structures nobody here knows
; are passed over, as Vulkan asks.
Procedure.i avkNext(*s, type.i)
  Define *n = PeekI(*s + 8)
  While *n : If (PeekL(*n) & $FFFFFFFF) = type : ProcedureReturn *n : EndIf : *n = PeekI(*n + 8) : Wend
  ProcedureReturn 0
EndProcedure
Procedure.i avkU32(*p)
  ProcedureReturn PeekL(*p) & $FFFFFFFF
EndProcedure

CompilerIf #ANVIL_VK_GENERAL = 0
  ; A binary32 bit pattern as a whole number, or -1 when it is not one.
  ;
  ; VkViewport's four fields are floats and this slice renders at whole
  ; pixel viewports, so a viewport of 799.5 has to be refused rather than
  ; rounded - the emitted coordinate shader would scale by a number the
  ; caller did not ask for and the triangle would land half a pixel out.
  ; Done on the BIT PATTERN for the same reason avkUnorm8FromF32Bits is:
  ; the portable layer must not need a live floating-point unit.
  Procedure.i avkIntFromF32Bits(bits.i)
    Define exp.i
    Define man.i
    Define e.i
    Define shift.i
    bits = bits & $FFFFFFFF
    If bits = 0 : ProcedureReturn 0 : EndIf
    If (bits >> 31) <> 0 : ProcedureReturn -1 : EndIf
    exp = (bits >> 23) & $FF
    man = bits & $7FFFFF
    If exp = 0 : ProcedureReturn -1 : EndIf                 ; subnormal
    If exp = $FF : ProcedureReturn -1 : EndIf               ; infinity or NaN
    e = exp - 127
    If e < 0 : ProcedureReturn -1 : EndIf                   ; below one
    If e > 15 : ProcedureReturn -1 : EndIf                  ; above 65535
    man = $800000 | man
    shift = 23 - e
    If (man & ((1 << shift) - 1)) <> 0 : ProcedureReturn -1 : EndIf
    ProcedureReturn man >> shift
  EndProcedure
CompilerEndIf

Procedure.i avkInstSlot(h.i)
  Define s.i
  s = avkTokenShape(h, #ANVIL_VK_TYPE_INSTANCE, #ANVIL_VK_MAX_INSTANCES)
  If s = 0 Or avkInstLive[s] = 0 Or avkInstGen[s] <> avkTokenGen(h) : ProcedureReturn 0 : EndIf
  ProcedureReturn s
EndProcedure

Procedure.i avkPhysSlot(h.i)
  Define s.i
  s = avkTokenShape(h, #ANVIL_VK_TYPE_PHYSICAL_DEVICE, #ANVIL_VK_MAX_PHYSICAL_DEVICES)
  If s = 0 Or avkPhysLive[s] = 0 Or avkPhysGen[s] <> avkTokenGen(h) : ProcedureReturn 0 : EndIf
  ProcedureReturn s
EndProcedure

Procedure.i avkDevSlot(h.i)
  Define s.i
  s = avkTokenShape(h, #ANVIL_VK_TYPE_DEVICE, #ANVIL_VK_MAX_DEVICES)
  If s = 0 Or avkDevLive[s] = 0 Or avkDevGen[s] <> avkTokenGen(h) : ProcedureReturn 0 : EndIf
  ProcedureReturn s
EndProcedure

Procedure.i avkQueueSlot(h.i)
  Define s.i
  s = avkTokenShape(h, #ANVIL_VK_TYPE_QUEUE, #ANVIL_VK_MAX_QUEUES)
  If s = 0 Or avkQueueLive[s] = 0 Or avkQueueGen[s] <> avkTokenGen(h) : ProcedureReturn 0 : EndIf
  ProcedureReturn s
EndProcedure

Procedure.i avkPoolSlot(h.i)
  Define s.i
  s = avkTokenShape(h, #ANVIL_VK_TYPE_COMMAND_POOL, #ANVIL_VK_MAX_COMMAND_POOLS)
  If s = 0 Or avkPoolLive[s] = 0 Or avkPoolGen[s] <> avkTokenGen(h) : ProcedureReturn 0 : EndIf
  ProcedureReturn s
EndProcedure

Procedure.i avkCommandHandle(h.i)
  Define id.i=avkTokenShape(h,#ANVIL_VK_TYPE_COMMAND_BUFFER,#ANVIL_VK_MAX_COMMAND_HANDLES)
  If id=0 Or avkHandlePool[id]=0 Or avkTokenGen(h)<>avkHandleGen[id] : ProcedureReturn 0 : EndIf
  ProcedureReturn id
EndProcedure

Procedure.i avkCmdSlot(h.i)
  ProcedureReturn avkHandleRecord[avkCommandHandle(h)]
EndProcedure

Procedure.i avkAcquireCommandRecord(id.i)
  Define c.i=avkHandleRecord[id]
  If c : ProcedureReturn c : EndIf
  For c=1 To #ANVIL_VK_MAX_COMMAND_BUFFERS
    If avkCmdLive[c]=0
      avkCmdLive[c]=1 : avkRecordHandle[c]=id : avkHandleRecord[id]=c
      avkCmdPool[c]=avkHandlePool[id] : avkCmdLevel[c]=avkHandleLevel[id]
      avkCmdState[c]=#ANVIL_VK_CB_INITIAL : avkCmdBeginFlags[c]=0 : avkCmdOps[c]=0
      ProcedureReturn c
    EndIf
  Next
  ProcedureReturn 0
EndProcedure

; Call after the recording and its secondary dependencies have been cleared.
Procedure avkReleaseCommandRecord(c.i)
  avkHandleRecord[avkRecordHandle[c]]=0 : avkRecordHandle[c]=0
  avkCmdLive[c]=0 : avkCmdState[c]=#ANVIL_VK_CB_INVALID
EndProcedure

Procedure avkReleaseCommandHandle(id.i)
  avkHandlePool[id]=0 : avkHandleNextFree[id]=avkHandleFree
  avkHandleFree=id : avkHandleCount=avkHandleCount-1
EndProcedure

; ----------------------------------------------------------------------
;  Capability answers.
;
;  AnvilVkBackendAvailable() is the production question and it is answered
;  by the linked backend, not by a flag any caller can set. A build that
;  links vk_backend_none.pbi answers 0 here and refuses instance creation
;  with VK_ERROR_INCOMPATIBLE_DRIVER, exactly as a loader does when no ICD
;  is installed.
; ----------------------------------------------------------------------
Procedure.i AnvilVkBackendAvailable()
  If (avkBackendCaps() & #ANVIL_VK_CAP_DEVICE) <> 0
    ProcedureReturn 1
  EndIf
  ProcedureReturn 0
EndProcedure

; 1 when the linked backend executes clears on a GPU, 0 when it models
; state only. A gate uses this to refuse to call a state-only backend's
; result silicon.
Procedure.i AnvilVkBackendIsGpu()
  If (avkBackendCaps() & #ANVIL_VK_CAP_GPU) <> 0
    ProcedureReturn 1
  EndIf
  ProcedureReturn 0
EndProcedure

CompilerIf #ANVIL_VK_GENERAL = 0
  ; 1 when the linked backend executes a graphics pipeline. A backend that
  ; only clears answers 0 here and vkCreateGraphicsPipelines refuses.
  Procedure.i avkPackedDepthUsage(tiling.i,usage.i)
    Define flags.i=#VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT
    If avkBackendCaps() & #ANVIL_VK_CAP_PACKED_DEPTH_TRANSFER : flags=flags | #VK_IMAGE_USAGE_TRANSFER_SRC_BIT | #VK_IMAGE_USAGE_TRANSFER_DST_BIT : EndIf
    ProcedureReturn Bool(tiling=#VK_IMAGE_TILING_OPTIMAL And usage<>0 And (usage & (~flags))=0)
  EndProcedure
CompilerEndIf

Procedure.i AnvilVkBackendCanDraw()
  If (avkBackendCaps() & #ANVIL_VK_CAP_DRAW) <> 0
    ProcedureReturn 1
  EndIf
  ProcedureReturn 0
EndProcedure

CompilerIf #ANVIL_VK_GENERAL = 0
  ; Blend is useful only together with a graphics draw path. Require DRAW
  ; and at least one exact alpha equation, so a malformed capability word cannot
  ; advertise a format feature no queue can execute.
  Procedure.i AnvilVkBackendCanBlendSourceOver()
    If (avkBackendCaps() & #ANVIL_VK_CAP_DRAW) <> 0 And (avkBackendCaps() & (#ANVIL_VK_CAP_BLEND_SRC_OVER | #ANVIL_VK_CAP_BLEND_ALPHA_ONE)) <> 0
      ProcedureReturn 1
    EndIf
    ProcedureReturn 0
  EndProcedure
CompilerEndIf

Procedure.i AnvilVkBackendName()
  ProcedureReturn avkBackendName()
EndProcedure

Procedure.i AnvilVkInstanceCreate(*out)
  Define s.i
  Define p.i
  If *out = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*out, #VK_NULL_HANDLE)
  If AnvilVkBackendAvailable() = 0 : ProcedureReturn #VK_ERROR_INCOMPATIBLE_DRIVER : EndIf
  s = 1
  While s <= #ANVIL_VK_MAX_INSTANCES And avkInstLive[s] <> 0 : s = s + 1 : Wend
  If s > #ANVIL_VK_MAX_INSTANCES : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
  p = 1
  While p <= #ANVIL_VK_MAX_PHYSICAL_DEVICES And avkPhysLive[p] <> 0 : p = p + 1 : Wend
  If p > #ANVIL_VK_MAX_PHYSICAL_DEVICES : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
  avkInstGen[s] = avkNextGen(avkInstGen[s])
  avkInstLive[s] = 1
  avkInstSurfaceEnabled[s] = 0
  avkPhysGen[p] = avkNextGen(avkPhysGen[p])
  avkPhysLive[p] = 1
  avkPhysInst[p] = s
  PokeI(*out, avkToken(#ANVIL_VK_TYPE_INSTANCE, s, avkInstGen[s]))
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i AnvilVkPhysicalEnumerate(instance.i, *count, *out)
  Define s.i
  Define p.i
  Define cap.i
  s = avkInstSlot(instance)
  If s = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If *count = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  p = 1
  While p <= #ANVIL_VK_MAX_PHYSICAL_DEVICES
    If avkPhysLive[p] <> 0 And avkPhysInst[p] = s : Break : EndIf
    p = p + 1
  Wend
  If *out = 0
    If p <= #ANVIL_VK_MAX_PHYSICAL_DEVICES : PokeL(*count, 1) : Else : PokeL(*count, 0) : EndIf
    ProcedureReturn #VK_SUCCESS
  EndIf
  cap = PeekL(*count)
  If cap < 1
    PokeL(*count, 0)
    ProcedureReturn #VK_INCOMPLETE
  EndIf
  If p > #ANVIL_VK_MAX_PHYSICAL_DEVICES
    PokeL(*count, 0)
    ProcedureReturn #VK_SUCCESS
  EndIf
  PokeI(*out, avkToken(#ANVIL_VK_TYPE_PHYSICAL_DEVICE, p, avkPhysGen[p]))
  PokeL(*count, 1)
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i AnvilVkDeviceCreate(physical.i, *out)
  Define p.i
  Define s.i
  Define q.i
  Define rc.i
  If *out = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*out, 0)
  p = avkPhysSlot(physical)
  If p = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  ; The backend gets its one chance to refuse before any object exists.
  rc = avkBackendPrepare()
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  s = 1
  While s <= #ANVIL_VK_MAX_DEVICES And avkDevLive[s] <> 0 : s = s + 1 : Wend
  q = 1
  While q <= #ANVIL_VK_MAX_QUEUES And avkQueueLive[q] <> 0 : q = q + 1 : Wend
  If s > #ANVIL_VK_MAX_DEVICES Or q > #ANVIL_VK_MAX_QUEUES : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
  avkDevGen[s] = avkNextGen(avkDevGen[s])
  avkDevLive[s] = 1
  avkDevPhys[s] = p
  avkDevRobustBuffers[s] = #VK_FALSE : avkDevEtc2[s] = #VK_FALSE
  avkQueueGen[q] = avkNextGen(avkQueueGen[q])
  avkQueueLive[q] = 1
  avkQueueDev[q] = s
  PokeI(*out, avkToken(#ANVIL_VK_TYPE_DEVICE, s, avkDevGen[s]))
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i AnvilVkDeviceQueue(device.i, *out)
  Define d.i
  Define q.i
  If *out = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*out, 0)
  d = avkDevSlot(device)
  If d = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  q = 1
  While q <= #ANVIL_VK_MAX_QUEUES
    If avkQueueLive[q] <> 0 And avkQueueDev[q] = d
      PokeI(*out, avkToken(#ANVIL_VK_TYPE_QUEUE, q, avkQueueGen[q]))
      ProcedureReturn #VK_SUCCESS
    EndIf
    q = q + 1
  Wend
  ProcedureReturn #VK_ERROR_INITIALIZATION_FAILED
EndProcedure

; Host event state. GPU event commands are withheld until a submission path
; can honor their stage masks and memory dependencies.
Procedure.i avkEventSlot(event.i)
  Define s.i
  s = avkTokenShape(event, #ANVIL_VK_TYPE_EVENT, #ANVIL_VK_MAX_EVENTS)
  If s = 0 Or avkEventLive[s] = 0 Or avkEventGen[s] <> avkTokenGen(event) : ProcedureReturn 0 : EndIf
  ProcedureReturn s
EndProcedure

; A cache has a valid portable header but no compiled pipeline entries. The
; current pipeline compiler runs for each create call, so exporting or merging
; a cache never claims a shader binary that can be reused.
Procedure.i avkCacheSlot(cache.i)
  Define s.i
  Define d.i
  s = avkTokenShape(cache, #ANVIL_VK_TYPE_PIPELINE_CACHE, #ANVIL_VK_MAX_PIPELINE_CACHES)
  If s = 0 Or avkCacheLive[s] = 0 Or avkCacheGen[s] <> avkTokenGen(cache) : ProcedureReturn 0 : EndIf
  d = avkCacheDev[s]
  If d < 1 Or d > #ANVIL_VK_MAX_DEVICES : ProcedureReturn 0 : EndIf
  If avkDevLive[d] = 0 Or avkDevGen[d] <> avkCacheDevGen[s] : ProcedureReturn 0 : EndIf
  ProcedureReturn s
EndProcedure

Procedure.i AnvilVkPipelineCacheCreate(device.i, *out)
  Define d.i
  Define s.i
  If *out = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*out, #VK_NULL_HANDLE)
  d = avkDevSlot(device)
  If d = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  s = 1
  While s <= #ANVIL_VK_MAX_PIPELINE_CACHES And avkCacheLive[s] <> 0 : s = s + 1 : Wend
  If s > #ANVIL_VK_MAX_PIPELINE_CACHES : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
  avkCacheGen[s] = avkNextGen(avkCacheGen[s])
  avkCacheDev[s] = d
  avkCacheDevGen[s] = avkDevGen[d]
  avkCacheLive[s] = 1
  PokeI(*out, avkToken(#ANVIL_VK_TYPE_PIPELINE_CACHE, s, avkCacheGen[s]))
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i AnvilVkPipelineCacheDestroy(device.i, cache.i)
  Define d.i
  Define s.i
  If cache = #VK_NULL_HANDLE : ProcedureReturn #VK_SUCCESS : EndIf
  d = avkDevSlot(device)
  s = avkCacheSlot(cache)
  If d = 0 Or s = 0 Or avkCacheDev[s] <> d : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  avkCacheLive[s] = 0
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i AnvilVkPipelineCacheData(device.i, cache.i, *pDataSize, *pData)
  Define d.i
  Define s.i
  Define cap.i
  Define i.i
  Define header.VkPipelineCacheHeaderVersionOne
  d = avkDevSlot(device)
  s = avkCacheSlot(cache)
  If d = 0 Or s = 0 Or avkCacheDev[s] <> d : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If *pDataSize = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If *pData = 0
    PokeI(*pDataSize, SizeOf(VkPipelineCacheHeaderVersionOne))
    ProcedureReturn #VK_SUCCESS
  EndIf
  cap = PeekI(*pDataSize)
  If cap < 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If cap < SizeOf(VkPipelineCacheHeaderVersionOne)
    PokeI(*pDataSize, 0)
    ProcedureReturn #VK_INCOMPLETE
  EndIf
  i = 0
  While i < SizeOf(VkPipelineCacheHeaderVersionOne)
    PokeA(@header + i, 0)
    i = i + 1
  Wend
  header\headerSize = SizeOf(VkPipelineCacheHeaderVersionOne)
  header\headerVersion = 1
  i = 0
  While i < SizeOf(VkPipelineCacheHeaderVersionOne)
    PokeA(*pData + i, PeekA(@header + i))
    i = i + 1
  Wend
  PokeI(*pDataSize, SizeOf(VkPipelineCacheHeaderVersionOne))
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i AnvilVkPipelineCacheMerge(device.i, dst.i, count.i, *sources)
  Define d.i
  Define s.i
  Define i.i
  Define source.i
  d = avkDevSlot(device)
  s = avkCacheSlot(dst)
  If d = 0 Or s = 0 Or avkCacheDev[s] <> d : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If count < 1 Or *sources = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  i = 0
  While i < count
    source = avkCacheSlot(PeekI(*sources + (i * SizeOf(.i))))
    If source = 0 Or avkCacheDev[source] <> d Or source = s : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
    i = i + 1
  Wend
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i AnvilVkEventCreate(device.i, *out)
  Define d.i
  Define s.i
  If *out = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*out, #VK_NULL_HANDLE)
  d = avkDevSlot(device)
  If d = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If (avkBackendCaps() & #ANVIL_VK_CAP_DRAW) = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateEvent needs a graphics-capable queue family (Anvil code -20005, transfer-only backend); no event was created.")
  EndIf
  s = avkPlace(17, @avkEventLive[0], 1, #ANVIL_VK_MAX_EVENTS)
  If s > #ANVIL_VK_MAX_EVENTS : ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY : EndIf
  avkEventGen[s] = avkNextGen(avkEventGen[s])
  avkEventDev[s] = d
  avkEventSet[s] = 0
  avkEventLive[s] = 1
  PokeI(*out, avkToken(#ANVIL_VK_TYPE_EVENT, s, avkEventGen[s]))
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i AnvilVkEventDestroy(device.i, event.i)
  Define d.i
  Define s.i
  If event = #VK_NULL_HANDLE : ProcedureReturn #VK_SUCCESS : EndIf
  d = avkDevSlot(device)
  s = avkEventSlot(event)
  If d = 0 Or s = 0 Or avkEventDev[s] <> d : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkEventInFlight[s] : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
  avkEventLive[s] = 0
  avkEventSet[s] = 0
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i AnvilVkEventState(device.i, event.i, action.i)
  Define d.i
  Define s.i
  d = avkDevSlot(device)
  s = avkEventSlot(event)
  If d = 0 Or s = 0 Or avkEventDev[s] <> d
    ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "a host event command was given a stale, foreign or wrong-device VkEvent (Anvil code -20002, invalid handle); event state was not changed.")
  EndIf
  If action = 1 : avkEventSet[s] = 1 : ProcedureReturn #VK_SUCCESS : EndIf
  If action = 2 : avkEventSet[s] = 0 : ProcedureReturn #VK_SUCCESS : EndIf
  If avkEventSet[s] <> 0 : ProcedureReturn #VK_EVENT_SET : EndIf
  ProcedureReturn #VK_EVENT_RESET
EndProcedure

Procedure.i AnvilVkCommandPoolCreate(device.i, flags.i, *out)
  Define d.i
  Define p.i
  If *out = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*out, 0)
  d = avkDevSlot(device)
  If d = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If (flags & (~(#VK_COMMAND_POOL_CREATE_TRANSIENT_BIT | #VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT))) <> 0
    ProcedureReturn #ANVIL_VK_ERR_ARGS
  EndIf
  p = avkPlace(8, @avkPoolLive[0], 1, #ANVIL_VK_MAX_COMMAND_POOLS)
  If p > #ANVIL_VK_MAX_COMMAND_POOLS : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
  avkPoolGen[p] = avkNextGen(avkPoolGen[p])
  avkPoolLive[p] = 1
  avkPoolDev[p] = d
  avkPoolFlags[p] = flags
  PokeI(*out, avkToken(#ANVIL_VK_TYPE_COMMAND_POOL, p, avkPoolGen[p]))
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i AnvilVkCommandBufferAllocate(device.i, pool.i, level.i, *out)
  Define d.i
  Define p.i
  Define c.i
  If *out = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*out, 0)
  d = avkDevSlot(device)
  p = avkPoolSlot(pool)
  If d = 0 Or p = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkPoolDev[p] <> d : ProcedureReturn #ANVIL_VK_ERR_OWNER : EndIf
  If level <> #VK_COMMAND_BUFFER_LEVEL_PRIMARY And level <> #VK_COMMAND_BUFFER_LEVEL_SECONDARY
    ProcedureReturn #ANVIL_VK_ERR_ARGS
  EndIf
  If avkHandleFree
    c=avkHandleFree : avkHandleFree=avkHandleNextFree[c]
  Else
    If avkHandleHigh=#ANVIL_VK_MAX_COMMAND_HANDLES : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
    avkHandleHigh=avkHandleHigh+1 : c=avkHandleHigh
  EndIf
  avkHandleGen[c]=avkNextGen(avkHandleGen[c])
  avkHandlePool[c]=p : avkHandleLevel[c]=level : avkHandleCount=avkHandleCount+1
  PokeI(*out,avkToken(#ANVIL_VK_TYPE_COMMAND_BUFFER,c,avkHandleGen[c]))
  ProcedureReturn #VK_SUCCESS
EndProcedure

; A recorded primary keeps a link to every secondary whose commands it contains.
Global Dim avkSecondaryLink.a[(#ANVIL_VK_MAX_COMMAND_BUFFERS+1)*(#ANVIL_VK_MAX_COMMAND_BUFFERS+1)]
Global Dim avkSecondaryParents.i[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]
Global Dim avkSecondaryChildren.i[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]

Procedure.i avkSecondaryIndex(parent.i,child.i)
  ProcedureReturn parent*(#ANVIL_VK_MAX_COMMAND_BUFFERS+1)+child
EndProcedure

Global Dim avkQueuedCommandRefs.i[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]

Procedure.i avkEffectiveCommandState(c.i)
  Define parent.i
  If avkQueuedCommandRefs[c] : ProcedureReturn #ANVIL_VK_CB_PENDING : EndIf
  If avkSecondaryParents[c] And avkCmdState[c]=#ANVIL_VK_CB_EXECUTABLE
    For parent=1 To #ANVIL_VK_MAX_COMMAND_BUFFERS
      If avkSecondaryLink[avkSecondaryIndex(parent,c)] And (avkCmdState[parent]=#ANVIL_VK_CB_PENDING Or avkQueuedCommandRefs[parent])
        ProcedureReturn #ANVIL_VK_CB_PENDING
      EndIf
    Next
  EndIf
  ProcedureReturn avkCmdState[c]
EndProcedure

Procedure avkSecondaryUnlink(parent.i,child.i)
  avkSecondaryLink[avkSecondaryIndex(parent,child)]=0
  avkSecondaryChildren[parent]=avkSecondaryChildren[parent]-1
  avkSecondaryParents[child]=avkSecondaryParents[child]-1
EndProcedure

Procedure avkSecondaryInvalidateParents(child.i)
  Define parent.i
  If avkSecondaryParents[child]=0 : ProcedureReturn : EndIf
  For parent=1 To #ANVIL_VK_MAX_COMMAND_BUFFERS
    If avkSecondaryLink[avkSecondaryIndex(parent,child)]
      avkCmdState[parent]=#ANVIL_VK_CB_INVALID
      avkSecondaryUnlink(parent,child)
    EndIf
  Next
EndProcedure

Procedure avkSecondaryClearLinks(c.i)
  Define child.i
  avkSecondaryInvalidateParents(c)
  If avkSecondaryChildren[c]=0 : ProcedureReturn : EndIf
  For child=1 To #ANVIL_VK_MAX_COMMAND_BUFFERS
    If avkSecondaryLink[avkSecondaryIndex(c,child)] : avkSecondaryUnlink(c,child) : EndIf
  Next
EndProcedure

Procedure avkSecondaryFinish(c.i)
  Define child.i
  If avkSecondaryChildren[c]=0 : ProcedureReturn : EndIf
  For child=1 To #ANVIL_VK_MAX_COMMAND_BUFFERS
    If avkSecondaryLink[avkSecondaryIndex(c,child)] And (avkCmdBeginFlags[child] & #VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT)
      avkCmdState[child]=#ANVIL_VK_CB_INVALID
      avkSecondaryInvalidateParents(child)
    EndIf
  Next
EndProcedure

Procedure.i avkSecondaryChildrenReusable(c.i)
  Define child.i
  If avkSecondaryChildren[c]
    For child=1 To #ANVIL_VK_MAX_COMMAND_BUFFERS
      If avkSecondaryLink[avkSecondaryIndex(c,child)] And ((avkCmdBeginFlags[child] & #VK_COMMAND_BUFFER_USAGE_SIMULTANEOUS_USE_BIT)=0 Or (avkCmdBeginFlags[child] & #VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT))
        ProcedureReturn 0
      EndIf
    Next
  EndIf
  ProcedureReturn 1
EndProcedure

Procedure.i AnvilVkCommandBufferState(commandBuffer.i)
  Define id.i=avkCommandHandle(commandBuffer)
  If id=0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  Define c.i=avkHandleRecord[id]
  If c=0 : ProcedureReturn #ANVIL_VK_CB_INITIAL : EndIf
  ProcedureReturn avkEffectiveCommandState(c)
EndProcedure
