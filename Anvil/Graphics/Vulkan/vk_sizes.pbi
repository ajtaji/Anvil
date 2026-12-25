; How many of everything the driver keeps, in one place. These are the sizes of
; tables, not promises: past them a call answers VK_ERROR_OUT_OF_HOST_MEMORY or
; VK_ERROR_TOO_MANY_OBJECTS.
; SPDX-License-Identifier: MIT
;
; The driver has two ways to draw. The general one takes everything Vulkan 1.3 has
; (vk_graphics.pbi, vk_image_general.pbi, vk_newer.pbi). The older one, in the files
; vk_older_*.pbi, knows the kinds of draws and images it was built for. A program
; has one of them: #ANVIL_VK_GENERAL is 1 or 0 for the whole of it, so images,
; render passes and pipelines are all of one kind, and the other way is not
; compiled at all. A program may say which it wants before it includes the Vulkan
; library; the backend has to be of the same kind.
CompilerIf Not Defined(ANVIL_VK_GENERAL, #PB_Constant)
  CompilerIf Defined(PMF_CHIP, #PB_Constant)          ; not every target has a number
    CompilerIf #PMF_CHIP = 2711
      #ANVIL_VK_GENERAL = 1
    CompilerElse
      #ANVIL_VK_GENERAL = 0
    CompilerEndIf
  CompilerElse
    #ANVIL_VK_GENERAL = 0
  CompilerEndIf
CompilerEndIf

; Recorded operations of all command buffers together. The first ones have the
; large records some kinds of them need, and those up to #ANVIL_VK_RECORD_OPS the
; middle ones (avkOpClass).
#ANVIL_VK_HEAVY_OPS = 512
; The library computes in floating point. A fractional number in its sources has
; to be one, whatever the program that includes it says.
EnableFloatingPoint
CompilerIf #ANVIL_VK_GENERAL = 1
  #ANVIL_VK_MAX_SEMAPHORE_OPS = 64          ; waits and signals of one submission, and
  #ANVIL_VK_MAX_TIMELINE_POINTS = 64        ; as many again of timeline semaphores, each way
  #ANVIL_VK_RECORD_OPS = 4096
  #ANVIL_VK_MAX_OPS = 16384
  #ANVIL_VK_MAX_DRAW_STATES = 10240         ; different states of recorded draws
  #ANVIL_VK_MAX_COMMAND_POOLS = 16384
  #ANVIL_VK_MAX_COMMAND_BUFFERS = 128       ; recordings; handles are cheaper
  #ANVIL_VK_MAX_EVENTS = 16384
  #ANVIL_VK_EVENTS_PER_OP = 128             ; a wait for more, or writes to more, take several operations
  #ANVIL_VK_MAX_FENCES = 1024
  #ANVIL_VK_MAX_QUERY_POOLS = 8192
  #ANVIL_VK_MAX_PIPELINE_CACHES = 256
  #ANVIL_VK_MAX_SHADER_MODULES = 16384
  #ANVIL_VK_MAX_LAYOUTS = 16384             ; 16384 of a kind is what the Khronos tests make at the same time
  #ANVIL_VK_MAX_PIPELINES = 16384           ; compute pipelines
  #ANVIL_VK_GRAPHICS_PIPELINES = 16448      ; the driver's own 48 among them
  #ANVIL_VK_PASS_SLOTS = 16384
  #ANVIL_VK_FRAME_SLOTS = 16384
  #ANVIL_VK_GENERAL_IMAGES = 2048
  #ANVIL_VK_GENERAL_IMAGE_VIEWS = 16384
  #ANVIL_VK_MAX_BUFFERS = 16384
  #ANVIL_VK_MAX_BUFFER_VIEWS = 16384
  #ANVIL_VK_DRIVER_MEMORY_SLOTS = 42000     ; every pipeline's code, the driver's own shaders, query pools and tile memory
  #ANVIL_VK_HOST_BYTES = 8388608
  #ANVIL_VK_MAX_SET_LAYOUTS = 16384
  #ANVIL_VK_MAX_SCHEMAS = 512               ; set layouts with different contents
  #ANVIL_VK_MAX_SET_BINDINGS = 512          ; bindings of one set layout, whatever their numbers
  #ANVIL_VK_SCHEMA_BINDINGS = 8192          ; of all schemas together
  #ANVIL_VK_MAX_SCHEMA_SAMPLERS = 512       ; immutable samplers of one of them
  #ANVIL_VK_SCHEMA_SAMPLERS = 4096
  #ANVIL_VK_MAX_DESCRIPTOR_POOLS = 16384
  #ANVIL_VK_GENERAL_SETS = 16384
  #ANVIL_VK_MAX_DESCRIPTORS = 32768         ; of all sets together
CompilerElse
  #ANVIL_VK_MAX_SEMAPHORE_OPS = 16
  #ANVIL_VK_MAX_TIMELINE_POINTS = 16
  #ANVIL_VK_RECORD_OPS = #ANVIL_VK_HEAVY_OPS
  #ANVIL_VK_MAX_OPS = #ANVIL_VK_HEAVY_OPS
  #ANVIL_VK_MAX_DRAW_STATES = 512
  #ANVIL_VK_MAX_COMMAND_POOLS = 16
  #ANVIL_VK_MAX_COMMAND_BUFFERS = 32
  #ANVIL_VK_MAX_EVENTS = 16
  #ANVIL_VK_EVENTS_PER_OP = 16
  #ANVIL_VK_MAX_FENCES = 8
  #ANVIL_VK_MAX_QUERY_POOLS = 32
  #ANVIL_VK_MAX_PIPELINE_CACHES = 8
  #ANVIL_VK_MAX_SHADER_MODULES = 64
  #ANVIL_VK_MAX_LAYOUTS = 32
  #ANVIL_VK_MAX_PIPELINES = 5               ; Chrome keeps three ordinary pipelines and lazily adds indexed outline and fill
  #ANVIL_VK_GRAPHICS_PIPELINES = 256
  #ANVIL_VK_PASS_SLOTS = 128
  #ANVIL_VK_FRAME_SLOTS = 128
  #ANVIL_VK_GENERAL_IMAGES = 192
  #ANVIL_VK_GENERAL_IMAGE_VIEWS = 192
  #ANVIL_VK_MAX_BUFFERS = 8
  #ANVIL_VK_MAX_BUFFER_VIEWS = 32
  #ANVIL_VK_DRIVER_MEMORY_SLOTS = 640
  #ANVIL_VK_HOST_BYTES = 2097152
  #ANVIL_VK_MAX_SET_LAYOUTS = 32
  #ANVIL_VK_MAX_SCHEMAS = 64
  #ANVIL_VK_MAX_SET_BINDINGS = 32
  #ANVIL_VK_SCHEMA_BINDINGS = 2048
  #ANVIL_VK_MAX_SCHEMA_SAMPLERS = 16
  #ANVIL_VK_SCHEMA_SAMPLERS = 1024
  #ANVIL_VK_MAX_DESCRIPTOR_POOLS = 16
  #ANVIL_VK_GENERAL_SETS = 64
  #ANVIL_VK_MAX_DESCRIPTORS = 1024
CompilerEndIf
