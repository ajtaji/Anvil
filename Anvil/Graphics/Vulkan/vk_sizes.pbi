; How many of everything the driver keeps, in one place. These are the sizes of
; tables, not promises: past them a call answers VK_ERROR_OUT_OF_HOST_MEMORY or
; VK_ERROR_TOO_MANY_OBJECTS.
; SPDX-License-Identifier: MIT
;
; The wide tables are for targets whose backend does everything the general way
; (#ANVIL_VK_MORE_GENERAL_GRAPHICS); the narrow ones for the older path, whose
; draws have a large table of their own (vk_draw_limits.pbi). A program may say
; which it wants before it includes the Vulkan library.
CompilerIf Not Defined(ANVIL_VK_WIDE_TABLES, #PB_Constant)
  CompilerIf #PMF_CHIP = 2711
    #ANVIL_VK_WIDE_TABLES = 1
  CompilerElse
    #ANVIL_VK_WIDE_TABLES = 0
  CompilerEndIf
CompilerEndIf

; Recorded operations of all command buffers together. The first ones have the
; large records some kinds of them need, and those up to #ANVIL_VK_RECORD_OPS the
; middle ones (avkOpClass).
#ANVIL_VK_HEAVY_OPS = 512
CompilerIf #ANVIL_VK_WIDE_TABLES = 1
  #ANVIL_VK_RECORD_OPS = 4096
  #ANVIL_VK_MAX_OPS = 16384
  #ANVIL_VK_MAX_DRAW_STATES = 10240         ; different states of recorded draws
  #ANVIL_VK_MAX_COMMAND_POOLS = 128
  #ANVIL_VK_MAX_COMMAND_BUFFERS = 128       ; recordings; handles are cheaper
  #ANVIL_VK_MAX_EVENTS = 128
  #ANVIL_VK_MAX_FENCES = 1024
  #ANVIL_VK_MAX_QUERY_POOLS = 128
  #ANVIL_VK_MAX_PIPELINE_CACHES = 64
  #ANVIL_VK_MAX_SHADER_MODULES = 1024
  #ANVIL_VK_MAX_LAYOUTS = 512
  #ANVIL_VK_MAX_PIPELINES = 512             ; compute pipelines, and the graphics pipelines of the older path
  #ANVIL_VK_GRAPHICS_PIPELINES = 1024       ; the driver's own 48 among them
  #ANVIL_VK_PASS_SLOTS = 512
  #ANVIL_VK_FRAME_SLOTS = 512
  #ANVIL_VK_GENERAL_IMAGES = 2048
  #ANVIL_VK_GENERAL_IMAGE_VIEWS = 4096
  #ANVIL_VK_MAX_BUFFERS = 4096
  #ANVIL_VK_MAX_BUFFER_VIEWS = 1024
  #ANVIL_VK_DRIVER_MEMORY_SLOTS = 2048      ; every pipeline's code, the driver's own shaders, query pools and tile memory
  #ANVIL_VK_HOST_BYTES = 8388608
  #ANVIL_VK_MAX_SET_LAYOUTS = 512
  #ANVIL_VK_MAX_SCHEMAS = 512               ; set layouts with different contents
  #ANVIL_VK_MAX_SET_BINDINGS = 512          ; bindings of one set layout, whatever their numbers
  #ANVIL_VK_SCHEMA_BINDINGS = 8192          ; of all schemas together
  #ANVIL_VK_MAX_SCHEMA_SAMPLERS = 512       ; immutable samplers of one of them
  #ANVIL_VK_SCHEMA_SAMPLERS = 4096
  #ANVIL_VK_MAX_DESCRIPTOR_POOLS = 256
  #ANVIL_VK_GENERAL_SETS = 4096
  #ANVIL_VK_MAX_DESCRIPTORS = 32768         ; of all sets together
CompilerElse
  #ANVIL_VK_RECORD_OPS = #ANVIL_VK_HEAVY_OPS
  #ANVIL_VK_MAX_OPS = #ANVIL_VK_HEAVY_OPS
  #ANVIL_VK_MAX_DRAW_STATES = 512
  #ANVIL_VK_MAX_COMMAND_POOLS = 16
  #ANVIL_VK_MAX_COMMAND_BUFFERS = 32
  #ANVIL_VK_MAX_EVENTS = 16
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
