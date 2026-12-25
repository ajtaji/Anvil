; ======================================================================
;  Anvil's public Vulkan entry points -- core 1.0, the implemented subset
; ======================================================================
; SPDX-License-Identifier: MIT
;
; These are the callable vk* names with the registry's own parameter
; lists and the registry's own return types. They validate sType, pNext,
; flags, counts, pointers, parents and host-synchronization rules, then
; enter the portable object engine. Nothing below invents a return value
; for a void command, and nothing reports unsupported work as success.
;
; THE SURFACE IS DELIBERATELY SMALL. Every core-1.0 command that is not
; declared in this file simply does not exist yet; a caller linking one
; gets a compile-time refusal naming it, which is the loudest possible
; answer and far better than a stub that returns VK_SUCCESS.
;
; There is no platform loader or layer interface. VK_KHR_surface is the only
; supported instance extension; device extensions remain unavailable.
; Direct calls and the separately included vk_dispatch.pbi expose only
; the implemented subset recorded in the capability table.
;
; The include order is fixed and explicit:
;     XIncludeFile "Anvil/Graphics/Vulkan/vk_api.pbi"
;     XIncludeFile "<exactly one backend>"
; The backend defines the seam this engine calls; see vk_foundation.pbi.

XIncludeFile "Anvil/Graphics/Vulkan/vk_pipeline.pbi"

; VkAllocationCallbacks is not implemented. A caller that passes one is
; refused rather than quietly ignored, because Vulkan's contract is that
; every allocation an implementation makes for that object goes through
; those callbacks, and Anvil's do not.
Procedure.i avkNoAllocator(*pAllocator, site.i)
  If *pAllocator = 0 : ProcedureReturn #VK_SUCCESS : EndIf
  ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "a Vulkan command was given host allocation callbacks (Anvil code -20005, VkAllocationCallbacks not implemented); nothing was created or destroyed. Anvil allocates from fixed internal tables, so it cannot honour pfnAllocation, and pretending to would be worse than refusing. Pass a null pAllocator.")
EndProcedure

Procedure.i avkNoPNext(*pNext)
  ; The general path looks for the structures it knows (avkNext) and passes over the
  ; others, as Vulkan asks. The older one knows none.
  CompilerIf #ANVIL_VK_GENERAL = 1
    ProcedureReturn #VK_SUCCESS
  CompilerEndIf
  If *pNext = 0 : ProcedureReturn #VK_SUCCESS : EndIf
  ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "a Vulkan create-info carried a pNext chain (Anvil code -20005, no pNext extension is implemented); nothing was created. Every structure this implementation accepts must have pNext set to null, because an ignored extension structure is a silently different request.")
EndProcedure

XIncludeFile "Anvil/Graphics/Vulkan/vk_surface.pbi"

Declare.i avkChainSupported(*next, *old)

; ----------------------------------------------------------------------
;  INSTANCE, PHYSICAL DEVICE, DEVICE, QUEUE
; ----------------------------------------------------------------------
; No layers are implemented. Instance extension enumeration uses the Vulkan
; two-call/count-capacity contract. A named layer cannot supply extensions.
Procedure.i vkEnumerateInstanceLayerProperties(*pPropertyCount, *pProperties)
  If *pPropertyCount = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkEnumerateInstanceLayerProperties needs pPropertyCount (Anvil code -20001, null output count); pass a writable count pointer.")
  EndIf
  PokeL(*pPropertyCount, 0)
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i vkEnumerateInstanceExtensionProperties(*pLayerName, *pPropertyCount, *pProperties)
  If *pPropertyCount = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkEnumerateInstanceExtensionProperties needs pPropertyCount (Anvil code -20001, null output count); pass a writable count pointer.")
  EndIf
  If *pLayerName <> 0
    ProcedureReturn avkFault(#VK_ERROR_LAYER_NOT_PRESENT, "vkEnumerateInstanceExtensionProperties was given a layer name (VkResult -6, VK_ERROR_LAYER_NOT_PRESENT); Anvil has no layers. Pass a null pLayerName to enumerate implementation extensions.")
  EndIf
  CompilerIf #ANVIL_VK_GENERAL = 1
    ProcedureReturn avkListInstanceExtensions(*pPropertyCount, *pProperties)
  CompilerElse
    ProcedureReturn avkSurfaceEnumerateExtensions(*pPropertyCount, *pProperties)
  CompilerEndIf
EndProcedure

Procedure.i vkCreateInstance(*pCreateInfo.VkInstanceCreateInfo, *pAllocator, *pInstance)
  Define rc.i, enabled.i, name.i
  If *pCreateInfo = 0 Or *pInstance = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  rc = avkNoAllocator(*pAllocator, 1)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  If *pCreateInfo\sType <> #VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateInstance was given a VkInstanceCreateInfo whose sType is not VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO (Anvil code -20001, wrong sType); set sType before filling the rest of the structure.")
  EndIf
  rc = avkNoPNext(*pCreateInfo\pNext)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  If *pCreateInfo\flags <> 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If *pCreateInfo\enabledLayerCount <> 0
    ProcedureReturn avkFault(#VK_ERROR_LAYER_NOT_PRESENT, "vkCreateInstance was asked to enable an instance layer (VkResult -6, VK_ERROR_LAYER_NOT_PRESENT); no instance was created. Anvil has no layer interface, so vkEnumerateInstanceLayerProperties would report none.")
  EndIf
  enabled = 0
  ; A name may be in the list more than once.
  CompilerIf #ANVIL_VK_GENERAL = 1
    Define wanted.i
    If avkWantInstanceExtensions(*pCreateInfo\enabledExtensionCount & $FFFFFFFF, *pCreateInfo\ppEnabledExtensionNames, @wanted, @enabled) = 0
      ProcedureReturn avkFault(#VK_ERROR_EXTENSION_NOT_PRESENT, "vkCreateInstance was given an extension name that vkEnumerateInstanceExtensionProperties does not list; no instance was created.")
    EndIf
  CompilerElse
  While enabled < (*pCreateInfo\enabledExtensionCount & $FFFFFFFF)
    If *pCreateInfo\ppEnabledExtensionNames = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    name = PeekI(*pCreateInfo\ppEnabledExtensionNames + enabled * 8)
    If avkApiNameEquals(name, avkSurfaceExtensionName(), #VK_MAX_EXTENSION_NAME_SIZE) = 0
      ProcedureReturn avkFault(#VK_ERROR_EXTENSION_NOT_PRESENT, "vkCreateInstance was given an unsupported extension name; only VK_KHR_surface is available.")
    EndIf
    enabled = enabled + 1
  Wend
  CompilerEndIf
  rc = AnvilVkInstanceCreate(*pInstance)
  If rc = #VK_SUCCESS : avkInstSurfaceEnabled[avkInstSlot(PeekI(*pInstance))] = Bool(enabled > 0) : EndIf
  CompilerIf #ANVIL_VK_GENERAL = 1
    If rc = #VK_SUCCESS : avkInstExtensions[avkInstSlot(PeekI(*pInstance))] = wanted : EndIf
  CompilerEndIf
  ProcedureReturn rc
EndProcedure

Procedure vkDestroyInstance(instance.i, *pAllocator)
  If avkNoAllocator(*pAllocator, 2) <> #VK_SUCCESS
    ProcedureReturn
  EndIf
  If instance = #VK_NULL_HANDLE
    ProcedureReturn
  EndIf
  ; The status-bearing owner records the original refusal; do not turn a
  ; child-ownership refusal into a misleading stale-handle diagnostic.
  AnvilVkInstanceDestroy(instance)
EndProcedure

Procedure.i vkEnumeratePhysicalDevices(instance.i, *pPhysicalDeviceCount, *pPhysicalDevices)
  ProcedureReturn AnvilVkPhysicalEnumerate(instance, *pPhysicalDeviceCount, *pPhysicalDevices)
EndProcedure

Procedure.i vkEnumerateDeviceExtensionProperties(physicalDevice.i, *pLayerName, *pPropertyCount, *pProperties)
  If *pPropertyCount = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkEnumerateDeviceExtensionProperties needs pPropertyCount (Anvil code -20001, null output count); pass a writable count pointer.")
  EndIf
  If avkPhysSlot(physicalDevice) = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "vkEnumerateDeviceExtensionProperties was given a VkPhysicalDevice handle that is not live (Anvil code -20002, stale or foreign handle); the count and properties were left untouched.")
  EndIf
  If *pLayerName <> 0
    ProcedureReturn avkFault(#VK_ERROR_LAYER_NOT_PRESENT, "vkEnumerateDeviceExtensionProperties was given a layer name (VkResult -6, VK_ERROR_LAYER_NOT_PRESENT); Anvil has no layers. Pass a null pLayerName to enumerate implementation extensions.")
  EndIf
  CompilerIf #ANVIL_VK_GENERAL = 1
    ProcedureReturn avkListDeviceExtensions(*pPropertyCount, *pProperties)
  CompilerEndIf
  PokeL(*pPropertyCount, 0)
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i vkEnumerateDeviceLayerProperties(physicalDevice.i, *pPropertyCount, *pProperties)
  If *pPropertyCount = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkEnumerateDeviceLayerProperties needs pPropertyCount (Anvil code -20001, null output count); pass a writable count pointer.")
  EndIf
  If avkPhysSlot(physicalDevice) = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "vkEnumerateDeviceLayerProperties was given a VkPhysicalDevice handle that is not live (Anvil code -20002, stale or foreign handle); the count and properties were left untouched.")
  EndIf
  PokeL(*pPropertyCount, 0)
  ProcedureReturn #VK_SUCCESS
EndProcedure

; Sparse residency is not advertised by vkGetPhysicalDeviceFeatures and no
; sparse image creation flags are accepted. The Vulkan query therefore has
; zero matching format-property records for every valid parameter set.
Procedure vkGetPhysicalDeviceSparseImageFormatProperties(physicalDevice.i, format.i, type.i, samples.i, usage.i, tiling.i, *pPropertyCount, *pProperties)
  format = format & $FFFFFFFF : type = type & $FFFFFFFF : samples = samples & $FFFFFFFF : usage = usage & $FFFFFFFF : tiling = tiling & $FFFFFFFF
  If *pPropertyCount = 0
    avkFault(#ANVIL_VK_ERR_ARGS, "vkGetPhysicalDeviceSparseImageFormatProperties needs pPropertyCount (Anvil code -20001, null output count); pass a writable count pointer.")
    ProcedureReturn
  EndIf
  If avkPhysSlot(physicalDevice) = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkGetPhysicalDeviceSparseImageFormatProperties was given a VkPhysicalDevice handle that is not live (Anvil code -20002, stale or foreign handle); the count and properties were left untouched.")
    ProcedureReturn
  EndIf
  PokeL(*pPropertyCount, 0)
EndProcedure

Procedure vkGetPhysicalDeviceMemoryProperties(physicalDevice.i, *pMemoryProperties.VkPhysicalDeviceMemoryProperties)
  Define i.i
  Define n.i
  Define h.i
  If *pMemoryProperties = 0
    ProcedureReturn
  EndIf
  If avkPhysSlot(physicalDevice) = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkGetPhysicalDeviceMemoryProperties was given a VkPhysicalDevice handle that is not live (Anvil code -20002, stale or foreign handle); the structure was left untouched, so do not read it.")
    ProcedureReturn
  EndIf
  n = avkBackendMemoryTypeCount()
  If n > #VK_MAX_MEMORY_TYPES : n = #VK_MAX_MEMORY_TYPES : EndIf
  *pMemoryProperties\memoryTypeCount = n
  i = 0
  While i < n
    *pMemoryProperties\memoryTypes[i]\propertyFlags = avkBackendMemoryTypeFlags(i)
    *pMemoryProperties\memoryTypes[i]\heapIndex = avkBackendMemoryTypeHeap(i)
    i = i + 1
  Wend
  h = avkBackendHeapCount()
  If h > #VK_MAX_MEMORY_HEAPS : h = #VK_MAX_MEMORY_HEAPS : EndIf
  *pMemoryProperties\memoryHeapCount = h
  i = 0
  While i < h
    *pMemoryProperties\memoryHeaps[i]\size = avkBackendHeapSizeOf(i)
    *pMemoryProperties\memoryHeaps[i]\flags = avkBackendHeapFlagsOf(i)
    i = i + 1
  Wend
EndProcedure

CompilerIf #ANVIL_VK_GENERAL = 0
  ; Report only format behavior the implementation owns. Linear BGRA8 becomes a
  ; colour attachment only when the backend owns drawing. Optimal BGRA8 is a
  ; sampled image only when the backend owns both its layout plan and transfer.
  Procedure avkTrackedFormatProperties(physicalDevice.i, format.i, *pFormatProperties.VkFormatProperties)
    If *pFormatProperties = 0
      ProcedureReturn
    EndIf
    If avkPhysSlot(physicalDevice) = 0
      avkFault(#ANVIL_VK_ERR_HANDLE, "vkGetPhysicalDeviceFormatProperties was given a VkPhysicalDevice handle that is not live (Anvil code -20002, stale or foreign handle); the structure was left untouched, so do not read it.")
      ProcedureReturn
    EndIf
    *pFormatProperties\linearTilingFeatures = 0
    *pFormatProperties\optimalTilingFeatures = 0
    *pFormatProperties\bufferFeatures = 0
    If avkFormatComponents(format) > 0 And AnvilVkBackendCanDraw() <> 0
      *pFormatProperties\bufferFeatures = #VK_FORMAT_FEATURE_VERTEX_BUFFER_BIT
    EndIf
    If avkUniformTexelBytes(format) And avkNativeTiledSamplingAvailable() And AnvilVkBackendCanDraw() <> 0
      *pFormatProperties\bufferFeatures = *pFormatProperties\bufferFeatures | #VK_FORMAT_FEATURE_UNIFORM_TEXEL_BUFFER_BIT
    EndIf
    If avkTiledTransferBytes(format)
      If avkNativeTiledSamplingAvailable()
        *pFormatProperties\optimalTilingFeatures=avkImageBlitFeatures(format) | #VK_FORMAT_FEATURE_SAMPLED_IMAGE_BIT | #VK_FORMAT_FEATURE_TRANSFER_SRC_BIT | #VK_FORMAT_FEATURE_TRANSFER_DST_BIT
        If avkColorAttachmentFormat(format) And AnvilVkBackendCanDraw()
          *pFormatProperties\optimalTilingFeatures=*pFormatProperties\optimalTilingFeatures | #VK_FORMAT_FEATURE_COLOR_ATTACHMENT_BIT
          If AnvilVkBackendCanBlendSourceOver() And avkFloat32Target(format)=0
            *pFormatProperties\optimalTilingFeatures=*pFormatProperties\optimalTilingFeatures | #VK_FORMAT_FEATURE_COLOR_ATTACHMENT_BLEND_BIT
          EndIf
        EndIf
      EndIf
      ProcedureReturn
    EndIf
    If avkPackedUfloat(format)
      Define packedBlitFeatures.i=avkImageBlitFeatures(format)
      If packedBlitFeatures
        *pFormatProperties\optimalTilingFeatures=packedBlitFeatures | #VK_FORMAT_FEATURE_SAMPLED_IMAGE_BIT | #VK_FORMAT_FEATURE_TRANSFER_SRC_BIT | #VK_FORMAT_FEATURE_TRANSFER_DST_BIT
      EndIf
      ProcedureReturn
    EndIf
    If avkRgba8Integer(format) And avkImageFormatAvailable(format)
      *pFormatProperties\linearTilingFeatures=#VK_FORMAT_FEATURE_TRANSFER_SRC_BIT | #VK_FORMAT_FEATURE_TRANSFER_DST_BIT
      *pFormatProperties\optimalTilingFeatures=*pFormatProperties\linearTilingFeatures
      If avkColorAttachmentFormat(format) And AnvilVkBackendCanDraw()
        *pFormatProperties\linearTilingFeatures=*pFormatProperties\linearTilingFeatures | #VK_FORMAT_FEATURE_COLOR_ATTACHMENT_BIT
        If avkBackendCaps() & #ANVIL_VK_CAP_OPTIMAL_COLOR_ATTACHMENT
          *pFormatProperties\optimalTilingFeatures=*pFormatProperties\optimalTilingFeatures | #VK_FORMAT_FEATURE_COLOR_ATTACHMENT_BIT
        EndIf
      EndIf
      ProcedureReturn
    EndIf
    If avkPackedDepthFormat(format) And avkImageFormatAvailable(format)
      *pFormatProperties\optimalTilingFeatures=#VK_FORMAT_FEATURE_DEPTH_STENCIL_ATTACHMENT_BIT | avkImageBlitFeatures(format)
      If avkBackendCaps() & #ANVIL_VK_CAP_PACKED_DEPTH_TRANSFER
        *pFormatProperties\optimalTilingFeatures=*pFormatProperties\optimalTilingFeatures | #VK_FORMAT_FEATURE_TRANSFER_SRC_BIT | #VK_FORMAT_FEATURE_TRANSFER_DST_BIT
      EndIf
      ProcedureReturn
    EndIf
    If format=#VK_FORMAT_D32_SFLOAT And avkImageFormatAvailable(format)
      *pFormatProperties\linearTilingFeatures=#VK_FORMAT_FEATURE_TRANSFER_SRC_BIT | #VK_FORMAT_FEATURE_TRANSFER_DST_BIT | avkImageBlitFeatures(format)
      If avkD32Attachment()
        *pFormatProperties\linearTilingFeatures=*pFormatProperties\linearTilingFeatures | #VK_FORMAT_FEATURE_DEPTH_STENCIL_ATTACHMENT_BIT
      EndIf
      *pFormatProperties\optimalTilingFeatures=*pFormatProperties\linearTilingFeatures
      If avkD32Attachment()=0 And avkBackendSampledMaxDimension2D(#VK_IMAGE_TILING_OPTIMAL)>0
        *pFormatProperties\optimalTilingFeatures=*pFormatProperties\optimalTilingFeatures | #VK_FORMAT_FEATURE_SAMPLED_IMAGE_BIT
      EndIf
      ProcedureReturn
    EndIf
    If format = #VK_FORMAT_D16_UNORM And avkImageFormatAvailable(format)
      *pFormatProperties\linearTilingFeatures = #VK_FORMAT_FEATURE_TRANSFER_SRC_BIT | #VK_FORMAT_FEATURE_TRANSFER_DST_BIT | #VK_FORMAT_FEATURE_DEPTH_STENCIL_ATTACHMENT_BIT | avkImageBlitFeatures(format)
      *pFormatProperties\optimalTilingFeatures = *pFormatProperties\linearTilingFeatures
      If avkD16Sampled(format,#VK_IMAGE_TILING_OPTIMAL)
        *pFormatProperties\optimalTilingFeatures = *pFormatProperties\optimalTilingFeatures | #VK_FORMAT_FEATURE_SAMPLED_IMAGE_BIT
      EndIf
      ProcedureReturn
    EndIf
    If avkRasterColor(format)
      *pFormatProperties\linearTilingFeatures = #VK_FORMAT_FEATURE_TRANSFER_SRC_BIT | #VK_FORMAT_FEATURE_TRANSFER_DST_BIT
      *pFormatProperties\optimalTilingFeatures = *pFormatProperties\linearTilingFeatures
    EndIf
    If avkImageFormatAvailable(format)
      Define sampledFeatures.i = #VK_FORMAT_FEATURE_SAMPLED_IMAGE_BIT
      If avkBackendMoreCaps() & #ANVIL_VK_MORE_SAMPLED_LINEAR : sampledFeatures = sampledFeatures | #VK_FORMAT_FEATURE_SAMPLED_IMAGE_FILTER_LINEAR_BIT : EndIf
      If avkR32Integer(format) = 0 And avkBackendSampledMaxDimension2D(#VK_IMAGE_TILING_LINEAR) > 0
        *pFormatProperties\linearTilingFeatures = *pFormatProperties\linearTilingFeatures | sampledFeatures
      EndIf
      If avkR32Integer(format) = 0 And avkBackendSampledMaxDimension2D(#VK_IMAGE_TILING_OPTIMAL) > 0
        *pFormatProperties\optimalTilingFeatures = *pFormatProperties\optimalTilingFeatures | sampledFeatures
      EndIf
      If avkColorAttachmentFormat(format) And AnvilVkBackendCanDraw() <> 0
        *pFormatProperties\linearTilingFeatures = *pFormatProperties\linearTilingFeatures | #VK_FORMAT_FEATURE_COLOR_ATTACHMENT_BIT
        If (avkBackendCaps() & #ANVIL_VK_CAP_OPTIMAL_COLOR_ATTACHMENT) <> 0
          *pFormatProperties\optimalTilingFeatures = *pFormatProperties\optimalTilingFeatures | #VK_FORMAT_FEATURE_COLOR_ATTACHMENT_BIT
          If avkR32Integer(format) = 0 And avkFloat32Target(format) = 0 And AnvilVkBackendCanBlendSourceOver() <> 0
            *pFormatProperties\optimalTilingFeatures = *pFormatProperties\optimalTilingFeatures | #VK_FORMAT_FEATURE_COLOR_ATTACHMENT_BLEND_BIT
          EndIf
        EndIf
      EndIf
      If avkR32Integer(format) = 0 And avkFloat32Target(format) = 0 And avkColorAttachmentFormat(format) And AnvilVkBackendCanBlendSourceOver() <> 0
        *pFormatProperties\linearTilingFeatures = *pFormatProperties\linearTilingFeatures | #VK_FORMAT_FEATURE_COLOR_ATTACHMENT_BLEND_BIT
      EndIf
      Define blitFeatures.i=avkImageBlitFeatures(format)
      *pFormatProperties\linearTilingFeatures=*pFormatProperties\linearTilingFeatures | blitFeatures
      *pFormatProperties\optimalTilingFeatures=*pFormatProperties\optimalTilingFeatures | blitFeatures
    EndIf
  EndProcedure
CompilerEndIf

Procedure vkGetPhysicalDeviceFormatProperties(physicalDevice.i, format.i, *pFormatProperties.VkFormatProperties)
  format = format & $FFFFFFFF
  CompilerIf #ANVIL_VK_GENERAL = 1
    Define more.i, how.i
    If *pFormatProperties = 0 : ProcedureReturn : EndIf
    If avkPhysSlot(physicalDevice) = 0
      avkFault(#ANVIL_VK_ERR_HANDLE, "vkGetPhysicalDeviceFormatProperties was given a VkPhysicalDevice handle that is not live (Anvil code -20002, stale or foreign handle); the structure was left untouched.")
      ProcedureReturn
    EndIf
    more = avkGeneralFeatures(format)
    *pFormatProperties\optimalTilingFeatures = more : *pFormatProperties\linearTilingFeatures = 0 : *pFormatProperties\bufferFeatures = 0
    ; What an image of plain rows can do (avkGeneralImageLimits): be copied and drawn into.
    If more & (#VK_FORMAT_FEATURE_COLOR_ATTACHMENT_BIT | #VK_FORMAT_FEATURE_STORAGE_IMAGE_BIT)
      *pFormatProperties\linearTilingFeatures = more & (#VK_FORMAT_FEATURE_TRANSFER_SRC_BIT | #VK_FORMAT_FEATURE_TRANSFER_DST_BIT | #VK_FORMAT_FEATURE_COLOR_ATTACHMENT_BIT | #VK_FORMAT_FEATURE_COLOR_ATTACHMENT_BLEND_BIT)
    EndIf
    If avkBackendVertexFormat(format, @how) : *pFormatProperties\bufferFeatures = #VK_FORMAT_FEATURE_VERTEX_BUFFER_BIT : EndIf
    ; Texel buffers are read and written like images, except for depth and blocks.
    If more And avkTexelViewBytes(format)
      *pFormatProperties\bufferFeatures = *pFormatProperties\bufferFeatures | #VK_FORMAT_FEATURE_UNIFORM_TEXEL_BUFFER_BIT
      If more & #VK_FORMAT_FEATURE_STORAGE_IMAGE_BIT : *pFormatProperties\bufferFeatures = *pFormatProperties\bufferFeatures | #VK_FORMAT_FEATURE_STORAGE_TEXEL_BUFFER_BIT : EndIf
      If more & #VK_FORMAT_FEATURE_STORAGE_IMAGE_ATOMIC_BIT : *pFormatProperties\bufferFeatures = *pFormatProperties\bufferFeatures | #VK_FORMAT_FEATURE_STORAGE_TEXEL_BUFFER_ATOMIC_BIT : EndIf
    EndIf
  CompilerElse
    avkTrackedFormatProperties(physicalDevice, format, *pFormatProperties)
  CompilerEndIf
EndProcedure

; Exact core-1.0 query for the bounded VkImageCreateInfo family this
; implementation can create. Every maximum comes from the same backend geometry/row-pitch
; owners used by creation and submission; unsupported combinations return the
; registry's VK_ERROR_FORMAT_NOT_SUPPORTED and publish no invented capability.
Procedure.i vkGetPhysicalDeviceImageFormatProperties(physicalDevice.i, format.i, imageType.i, tiling.i, usage.i, flags.i, *pImageFormatProperties.VkImageFormatProperties)
  format = format & $FFFFFFFF : imageType = imageType & $FFFFFFFF : tiling = tiling & $FFFFFFFF : usage = usage & $FFFFFFFF : flags = flags & $FFFFFFFF
  If *pImageFormatProperties = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If avkPhysSlot(physicalDevice) = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "vkGetPhysicalDeviceImageFormatProperties was given a VkPhysicalDevice handle that is not live (Anvil code -20002, stale or foreign handle); the properties structure was left untouched, so do not read it.")
  EndIf

  *pImageFormatProperties\maxExtent\width = 0
  *pImageFormatProperties\maxExtent\height = 0
  *pImageFormatProperties\maxExtent\depth = 0
  *pImageFormatProperties\maxMipLevels = 0
  *pImageFormatProperties\maxArrayLayers = 0
  *pImageFormatProperties\sampleCounts = 0
  *pImageFormatProperties\maxResourceSize = 0

  CompilerIf #ANVIL_VK_GENERAL = 1
    If avkGeneralImageLimits(format, imageType, tiling, usage, flags, *pImageFormatProperties) : ProcedureReturn #VK_SUCCESS : EndIf
    ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED
  CompilerElse
    Define rc.i, limit.i, bytes.i, height.i, plan.AnvilVkBackendImagePlan
    rc = AnvilVkImageFormatSupport(format, imageType, tiling, usage, flags)
    If rc <> #VK_SUCCESS : ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED : EndIf
    limit = avkImageExtentLimit(tiling,usage)
    height = limit
    If imageType = #VK_IMAGE_TYPE_1D : height = 1 : EndIf
    If avkBackendImagePlan(limit, height, avkImageStorageFormat(format), avkImagePlanTiling(imageType,tiling), usage & (~#VK_IMAGE_USAGE_TRANSIENT_ATTACHMENT_BIT), @plan) <> #VK_SUCCESS
      ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED
    EndIf
    bytes = plan\bytes
    If limit < 1 Or bytes < 1 : ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED : EndIf
    *pImageFormatProperties\maxExtent\width = limit
    *pImageFormatProperties\maxExtent\height = height
    *pImageFormatProperties\maxExtent\depth = 1
    *pImageFormatProperties\maxMipLevels = 1
    If avkMipImageUsage(imageType,tiling,usage)
      Define mipCount.i=avkMipLevelCount(limit,height)
      Define Dim slices.AnvilVkBackendImagePlan[#ANVIL_VK_MAX_MIP_LEVELS]
      slices[0]\mipLevels=mipCount : slices[0]\offset=0
      If mipCount>1 And avkBackendImagePlan(limit,height,avkImageStorageFormat(format),tiling,usage | #ANVIL_VK_IMAGE_PLAN_MIP_CHAIN,@slices[0])=#VK_SUCCESS And slices[0]\offset>0
        bytes=slices[0]\offset+slices[0]\bytes
        If bytes>avkBackendHeapBytes() : bytes=avkBackendHeapBytes() : EndIf
        *pImageFormatProperties\maxMipLevels=mipCount
      EndIf
    EndIf
    *pImageFormatProperties\maxArrayLayers = avkImageLayerLimit(format,usage)
    *pImageFormatProperties\sampleCounts = #VK_SAMPLE_COUNT_1_BIT
    If imageType = #VK_IMAGE_TYPE_2D
      *pImageFormatProperties\sampleCounts = avkImageSampleCounts(format, tiling, usage)
    EndIf
    If *pImageFormatProperties\sampleCounts & #VK_SAMPLE_COUNT_4_BIT
      If avkBackendImagePlan(limit,limit,avkImageStorageFormat(format),tiling,(usage & (~#VK_IMAGE_USAGE_TRANSIENT_ATTACHMENT_BIT)) | #ANVIL_VK_IMAGE_PLAN_4_SAMPLES,@plan)<>#VK_SUCCESS : ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED : EndIf
      bytes=plan\bytes
    EndIf
    If *pImageFormatProperties\maxArrayLayers>1 And avkBackendHeapBytes()>bytes
      Define layerStride.i=((bytes+plan\alignment-1)/plan\alignment)*plan\alignment
      bytes=bytes+(*pImageFormatProperties\maxArrayLayers-1)*layerStride
      If bytes>avkBackendHeapBytes() : bytes=avkBackendHeapBytes() : EndIf
    EndIf
    *pImageFormatProperties\maxResourceSize = bytes
    ProcedureReturn #VK_SUCCESS
  CompilerEndIf
EndProcedure

; One queue family. Transfer is implemented by every live backend.
; Graphics is advertised only when this particular backend can execute
; the draw record; compute remains absent because dispatch does not yet
; exist. Keeping this derived from the backend capability means a
; transfer-only target is not handed a queue it cannot use for drawing.
Procedure vkGetPhysicalDeviceQueueFamilyProperties(physicalDevice.i, *pQueueFamilyPropertyCount, *pQueueFamilyProperties.VkQueueFamilyProperties)
  If *pQueueFamilyPropertyCount = 0
    ProcedureReturn
  EndIf
  If avkPhysSlot(physicalDevice) = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkGetPhysicalDeviceQueueFamilyProperties was given a VkPhysicalDevice handle that is not live (Anvil code -20002, stale or foreign handle); nothing was written, so do not read the count.")
    ProcedureReturn
  EndIf
  If *pQueueFamilyProperties = 0
    PokeL(*pQueueFamilyPropertyCount, 1)
    ProcedureReturn
  EndIf
  If PeekL(*pQueueFamilyPropertyCount) < 1
    PokeL(*pQueueFamilyPropertyCount, 0)
    ProcedureReturn
  EndIf
  *pQueueFamilyProperties\queueFlags = #VK_QUEUE_TRANSFER_BIT
  If (avkBackendCaps() & #ANVIL_VK_CAP_DRAW) <> 0
    *pQueueFamilyProperties\queueFlags = *pQueueFamilyProperties\queueFlags | #VK_QUEUE_GRAPHICS_BIT
  EndIf
  If (avkBackendCaps() & #ANVIL_VK_CAP_COMPUTE) <> 0
    *pQueueFamilyProperties\queueFlags = *pQueueFamilyProperties\queueFlags | #VK_QUEUE_COMPUTE_BIT
  EndIf
  *pQueueFamilyProperties\queueCount = 1
  *pQueueFamilyProperties\timestampValidBits = 0
  If avkBackendCaps() & #ANVIL_VK_CAP_TIMESTAMP : *pQueueFamilyProperties\timestampValidBits = 48 : EndIf
  *pQueueFamilyProperties\minImageTransferGranularity\width = 1
  *pQueueFamilyProperties\minImageTransferGranularity\height = 1
  *pQueueFamilyProperties\minImageTransferGranularity\depth = 1
  PokeL(*pQueueFamilyPropertyCount, 1)
EndProcedure

Procedure vkGetPhysicalDeviceFeatures(physicalDevice.i, *pFeatures.VkPhysicalDeviceFeatures)
  Define i.i
  If *pFeatures = 0
    ProcedureReturn
  EndIf
  If avkPhysSlot(physicalDevice) = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkGetPhysicalDeviceFeatures was given a VkPhysicalDevice handle that is not live (Anvil code -20002, stale or foreign handle); the structure was left untouched, so do not read it.")
    ProcedureReturn
  EndIf
  i = 0
  While i < SizeOf(VkPhysicalDeviceFeatures)
    PokeL(*pFeatures + i, #VK_FALSE)
    i = i + SizeOf(.l)
  Wend
  If avkBackendCaps() & #ANVIL_VK_CAP_ROBUST_BUFFER_ACCESS
    *pFeatures\robustBufferAccess = #VK_TRUE
  EndIf
  CompilerIf #ANVIL_VK_GENERAL = 1
    *pFeatures\textureCompressionETC2=#VK_TRUE
  CompilerElse
    If avkNativeTiledSamplingAvailable() : *pFeatures\textureCompressionETC2=#VK_TRUE : EndIf
  CompilerEndIf
  For i = 0 To SizeOf(VkPhysicalDeviceFeatures) - 4 Step 4 : If avkGeneralFeature(i) : PokeL(*pFeatures + i, #VK_TRUE) : EndIf : Next
EndProcedure

Procedure.i avkFeaturesSupported(*pFeatures.VkPhysicalDeviceFeatures)
  Define i.i
  If *pFeatures = 0 : ProcedureReturn 1 : EndIf
  i = 0
  While i < SizeOf(VkPhysicalDeviceFeatures)
    If PeekL(*pFeatures + i) <> #VK_FALSE
      Select i
        Case OffsetOf(VkPhysicalDeviceFeatures\robustBufferAccess)
          If (avkBackendCaps() & #ANVIL_VK_CAP_ROBUST_BUFFER_ACCESS)=0 : ProcedureReturn 0 : EndIf
        Case OffsetOf(VkPhysicalDeviceFeatures\textureCompressionETC2)
          CompilerIf #ANVIL_VK_GENERAL = 0
            If avkNativeTiledSamplingAvailable()=0 : ProcedureReturn 0 : EndIf
          CompilerEndIf
        Default
          If avkGeneralFeature(i) = 0 : ProcedureReturn 0 : EndIf
      EndSelect
    EndIf
    i = i + SizeOf(.l)
  Wend
  ProcedureReturn 1
EndProcedure

Procedure.i vkCreateDevice(physicalDevice.i, *pCreateInfo.VkDeviceCreateInfo, *pAllocator, *pDevice)
  Define rc.i
  Define *qi.VkDeviceQueueCreateInfo
  Define *features.VkPhysicalDeviceFeatures
  If *pCreateInfo = 0 Or *pDevice = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  rc = avkNoAllocator(*pAllocator, 3)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  If *pCreateInfo\sType <> #VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateDevice was given a VkDeviceCreateInfo whose sType is not VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO (Anvil code -20001, wrong sType); set sType before filling the rest of the structure.")
  EndIf
  rc = avkNoPNext(*pCreateInfo\pNext)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  If *pCreateInfo\flags <> 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  CompilerIf #ANVIL_VK_GENERAL = 1
    Define wanted.i
    If avkWantDeviceExtensions(*pCreateInfo\enabledExtensionCount & $FFFFFFFF, *pCreateInfo\ppEnabledExtensionNames, @wanted) = 0
      ProcedureReturn avkFault(#VK_ERROR_EXTENSION_NOT_PRESENT, "vkCreateDevice was given an extension name that vkEnumerateDeviceExtensionProperties does not list; no device was created.")
    EndIf
  CompilerElse
  If *pCreateInfo\enabledExtensionCount <> 0
    ProcedureReturn avkFault(#VK_ERROR_EXTENSION_NOT_PRESENT, "vkCreateDevice was asked to enable a device extension (VkResult -7, VK_ERROR_EXTENSION_NOT_PRESENT); no device was created. Anvil implements no device extensions, so VK_KHR_swapchain in particular is not available.")
  EndIf
  CompilerEndIf
  *features = *pCreateInfo\pEnabledFeatures
  CompilerIf #ANVIL_VK_GENERAL = 1
    Define chained.i
    If avkChainSupported(*pCreateInfo\pNext, @chained) = 0 : ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "vkCreateDevice was asked in its pNext chain for a feature this device does not have; no device was created.") : EndIf
    If chained : *features = chained : EndIf
  CompilerEndIf
  If avkFeaturesSupported(*features) = 0
    ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "vkCreateDevice was asked to enable a VkPhysicalDeviceFeatures bit this device reports false (VkResult -8, VK_ERROR_FEATURE_NOT_PRESENT); no device was created. Query vkGetPhysicalDeviceFeatures and leave every unsupported member false.")
  EndIf
  If *pCreateInfo\queueCreateInfoCount <> 1 Or *pCreateInfo\pQueueCreateInfos = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateDevice was asked for a number of queue families this device does not have (Anvil code -20001, invalid queue request); there is exactly one queue family, so queueCreateInfoCount must be one.")
  EndIf
  *qi = *pCreateInfo\pQueueCreateInfos
  If *qi\sType <> #VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateDevice was given a VkDeviceQueueCreateInfo whose sType is wrong (Anvil code -20001, wrong sType); it must be VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO.")
  EndIf
  rc = avkNoPNext(*qi\pNext)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  If *qi\flags <> 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If *qi\queueFamilyIndex <> #ANVIL_VK_QUEUE_FAMILY Or *qi\queueCount <> 1
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateDevice was asked for a queue family or queue count this device does not have (Anvil code -20001, invalid queue request); family 0 exposes exactly one queue, as vkGetPhysicalDeviceQueueFamilyProperties reports.")
  EndIf
  If *qi\pQueuePriorities = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  rc = AnvilVkDeviceCreate(physicalDevice, *pDevice)
  CompilerIf #ANVIL_VK_GENERAL = 1
    If rc = #VK_SUCCESS : avkDevExtensions[avkDevSlot(PeekI(*pDevice))] = wanted : EndIf
  CompilerEndIf
  If rc = #VK_SUCCESS And *features
    Define deviceSlot.i=avkDevSlot(PeekI(*pDevice))
    avkDevRobustBuffers[deviceSlot]=Bool(*features\robustBufferAccess<>#VK_FALSE)
    avkDevEtc2[deviceSlot]=Bool(*features\textureCompressionETC2<>#VK_FALSE)
  EndIf
  ProcedureReturn rc
EndProcedure

Procedure vkDestroyDevice(device.i, *pAllocator)
  If avkNoAllocator(*pAllocator, 4) <> #VK_SUCCESS
    ProcedureReturn
  EndIf
  If device = #VK_NULL_HANDLE
    ProcedureReturn
  EndIf
  AnvilVkDeviceDestroy(device)
EndProcedure

Procedure vkGetDeviceQueue(device.i, queueFamilyIndex.i, queueIndex.i, *pQueue)
  queueFamilyIndex = queueFamilyIndex & $FFFFFFFF : queueIndex = queueIndex & $FFFFFFFF
  If *pQueue = 0
    ProcedureReturn
  EndIf
  PokeI(*pQueue, #VK_NULL_HANDLE)
  If queueFamilyIndex <> #ANVIL_VK_QUEUE_FAMILY Or queueIndex <> 0
    avkFault(#ANVIL_VK_ERR_ARGS, "vkGetDeviceQueue was asked for a queue this device does not have (Anvil code -20001, no such queue); family 0 index 0 is the only queue, and the handle was left null rather than filled with something that does not exist.")
    ProcedureReturn
  EndIf
  If AnvilVkDeviceQueue(device, *pQueue) <> #VK_SUCCESS
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkGetDeviceQueue was given a VkDevice handle that is not live (Anvil code -20002, stale or foreign handle); the handle was left null.")
  EndIf
EndProcedure

Procedure.i vkDeviceWaitIdle(device.i)
  ProcedureReturn AnvilVkDeviceWaitIdle(device)
EndProcedure

; This bounded implementation owns one queue per device. Once the queue's
; generation and parent have been checked, device-idle is queue-idle.
; ANVIL_VK_DETERMINISTIC_UNSUPPORTED
Procedure.i vkQueueBindSparse(queue.i, bindInfoCount.i, *pBindInfo.VkBindSparseInfo, fence.i)
  bindInfoCount = bindInfoCount & $FFFFFFFF
  If avkQueueSlot(queue)=0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE,"vkQueueBindSparse requires a live device queue.")
  EndIf
  ; The reported queue families have no SPARSE_BINDING bit. Even a zero-bind
  ; call requires that capability. Leave queue and synchronization state intact.
  ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT,"The queue family does not support sparse memory binding.")
EndProcedure

Procedure.i vkQueueWaitIdle(queue.i)
  Define q.i
  Define d.i
  q = avkQueueSlot(queue)
  If q = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "vkQueueWaitIdle was given a VkQueue handle that is not live (Anvil code -20002, stale or foreign handle); no wait was performed.")
  EndIf
  d = avkQueueDev[q]
  If d < 1 Or d > #ANVIL_VK_MAX_DEVICES Or avkDevLive[d] = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "vkQueueWaitIdle found no live parent device for the queue (Anvil code -20002, stale owner); no wait was performed.")
  EndIf
  ProcedureReturn AnvilVkDeviceWaitIdle(avkToken(#ANVIL_VK_TYPE_DEVICE, d, avkDevGen[d]))
EndProcedure

; ----------------------------------------------------------------------
;  DEVICE MEMORY
; ----------------------------------------------------------------------
Procedure.i vkAllocateMemory(device.i, *pAllocateInfo.VkMemoryAllocateInfo, *pAllocator, *pMemory)
  Define rc.i
  If *pAllocateInfo = 0 Or *pMemory = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  rc = avkNoAllocator(*pAllocator, 5)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  If *pAllocateInfo\sType <> #VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkAllocateMemory was given a VkMemoryAllocateInfo whose sType is not VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO (Anvil code -20001, wrong sType); set sType before filling the rest of the structure.")
  EndIf
  rc = avkNoPNext(*pAllocateInfo\pNext)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  ProcedureReturn AnvilVkMemoryAllocate(device, *pAllocateInfo\allocationSize, *pAllocateInfo\memoryTypeIndex, *pMemory)
EndProcedure

Procedure vkFreeMemory(device.i, memory.i, *pAllocator)
  If avkNoAllocator(*pAllocator, 6) <> #VK_SUCCESS
    ProcedureReturn
  EndIf
  AnvilVkMemoryFree(device, memory)
EndProcedure

Procedure vkGetDeviceMemoryCommitment(device.i,memory.i,*pCommittedMemoryInBytes)
  Define d.i=avkDevSlot(device), m.i=avkMemSlot(memory)
  If *pCommittedMemoryInBytes=0 Or d=0 Or m=0 Or avkMemDev[m]<>d
    avkFault(#ANVIL_VK_ERR_ARGS,"Memory commitment requires a live allocation owned by this device and an output pointer.") : ProcedureReturn
  EndIf
  If (avkBackendMemoryTypeFlags(avkMemType[m]) & #VK_MEMORY_PROPERTY_LAZILY_ALLOCATED_BIT)=0
    avkFault(#ANVIL_VK_ERR_ARGS,"Memory commitment requires a lazily allocated memory type.") : ProcedureReturn
  EndIf
  If avkMemOffset[m]<0 : PokeI(*pCommittedMemoryInBytes,0) : Else : PokeI(*pCommittedMemoryInBytes,avkMemSize[m]) : EndIf
EndProcedure

Procedure.i vkMapMemory(device.i, memory.i, offset.i, size.i, flags.i, *ppData)
  flags = flags & $FFFFFFFF
  ProcedureReturn AnvilVkMemoryMap(device, memory, offset, size, flags, *ppData)
EndProcedure

Procedure vkUnmapMemory(device.i, memory.i)
  AnvilVkMemoryUnmap(device, memory)
EndProcedure

; The mapped types currently offered by the production backend are host
; coherent. Submission/completion own cache maintenance, so these commands
; validate their complete input array and need no additional cache operation.
Procedure.i avkCoherentMappedRanges(device.i, memoryRangeCount.i, *pMemoryRanges.VkMappedMemoryRange)
  Define d.i
  Define s.i
  Define i.i
  Define mapStart.i
  Define mapEnd.i
  Define *range.VkMappedMemoryRange
  d = avkDevSlot(device)
  If d = 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "a mapped-memory range command was given a stale or foreign VkDevice handle (Anvil code -20002); no ranges were processed.") : EndIf
  If memoryRangeCount < 1 Or *pMemoryRanges = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "a mapped-memory range command needs at least one VkMappedMemoryRange and a non-null array (Anvil code -20001); no ranges were processed.")
  EndIf
  i = 0
  While i < memoryRangeCount
    *range = *pMemoryRanges + i * SizeOf(VkMappedMemoryRange)
    If *range\sType <> #VK_STRUCTURE_TYPE_MAPPED_MEMORY_RANGE Or (*range\pNext <> 0 And #ANVIL_VK_GENERAL = 0)
      ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "a mapped-memory range has a wrong sType or non-null pNext (Anvil code -20001); use VK_STRUCTURE_TYPE_MAPPED_MEMORY_RANGE and a null pNext.")
    EndIf
    s = avkMemSlot(*range\memory)
    If s = 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "a mapped-memory range names memory that is not live (Anvil code -20002); no ranges were processed.") : EndIf
    If avkMemDev[s] <> d : ProcedureReturn avkFault(#ANVIL_VK_ERR_OWNER, "a mapped-memory range names memory owned by another device (Anvil code -20003); no ranges were processed.") : EndIf
    If avkMemMapped[s] = 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "a mapped-memory range names memory with no active host mapping (Anvil code -20004); map it first.") : EndIf
    If (avkBackendMemoryTypeFlags(avkMemType[s]) & #VK_MEMORY_PROPERTY_HOST_COHERENT_BIT) = 0
      ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "a mapped-memory range uses a non-coherent memory type (Anvil code -20005); cache operations for that type are not implemented.")
    EndIf
    mapStart = avkMemMapOffset[s]
    mapEnd = mapStart + avkMemMapSize[s]
    If *range\offset < mapStart Or *range\offset >= mapEnd
      ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "a mapped-memory range begins outside the current mapping (Anvil code -20001); choose an offset inside the mapped allocation span.")
    EndIf
    If *range\size <> #VK_WHOLE_SIZE
      If *range\size <= 0 Or *range\size > mapEnd - *range\offset
        ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "a mapped-memory range has zero size or extends beyond the current mapping (Anvil code -20001); use a positive size inside the mapped span or VK_WHOLE_SIZE.")
      EndIf
    EndIf
    i = i + 1
  Wend
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i vkFlushMappedMemoryRanges(device.i, memoryRangeCount.i, *pMemoryRanges.VkMappedMemoryRange)
  memoryRangeCount = memoryRangeCount & $FFFFFFFF
  ProcedureReturn avkCoherentMappedRanges(device, memoryRangeCount, *pMemoryRanges)
EndProcedure

Procedure.i vkInvalidateMappedMemoryRanges(device.i, memoryRangeCount.i, *pMemoryRanges.VkMappedMemoryRange)
  memoryRangeCount = memoryRangeCount & $FFFFFFFF
  ProcedureReturn avkCoherentMappedRanges(device, memoryRangeCount, *pMemoryRanges)
EndProcedure

; ----------------------------------------------------------------------
;  IMAGES
; ----------------------------------------------------------------------
Procedure.i vkCreateImage(device.i, *pCreateInfo.VkImageCreateInfo, *pAllocator, *pImage)
  Define rc.i
  If *pCreateInfo = 0 Or *pImage = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  rc = avkNoAllocator(*pAllocator, 7)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  If *pCreateInfo\sType <> #VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateImage was given a VkImageCreateInfo whose sType is not VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO (Anvil code -20001, wrong sType); set sType before filling the rest of the structure.")
  EndIf
  rc = avkNoPNext(*pCreateInfo\pNext)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  CompilerIf #ANVIL_VK_GENERAL = 1
    PokeI(*pImage, #VK_NULL_HANDLE) : rc = avkDevSlot(device) : If rc = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
    If *pCreateInfo\initialLayout <> #VK_IMAGE_LAYOUT_UNDEFINED And *pCreateInfo\initialLayout <> #VK_IMAGE_LAYOUT_PREINITIALIZED : ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "An image begins undefined or preinitialized.") : EndIf
    ProcedureReturn avkGeneralImageCreate(rc, *pCreateInfo, *pImage)
  CompilerElse
    If *pCreateInfo\flags <> 0
      ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateImage was given VkImageCreateFlags (Anvil code -20005, unsupported image creation flags); sparse binding, aliasing, cube-compatible and mutable-format images are all unimplemented, so flags must be zero.")
    EndIf
    If *pCreateInfo\imageType <> #VK_IMAGE_TYPE_1D And *pCreateInfo\imageType <> #VK_IMAGE_TYPE_2D
      ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "Unsupported image dimensionality.")
    EndIf
    If *pCreateInfo\extent\depth <> 1 Or (*pCreateInfo\imageType = #VK_IMAGE_TYPE_1D And *pCreateInfo\extent\height <> 1)
      ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "Unused image extent dimensions must equal one.")
    EndIf
    If *pCreateInfo\sharingMode <> #VK_SHARING_MODE_EXCLUSIVE
      ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateImage was asked for VK_SHARING_MODE_CONCURRENT (Anvil code -20005, unsupported sharing mode); this device has one queue family, so an image can only ever be exclusive to it.")
    EndIf
    ProcedureReturn avkCreateImageSamples(device, *pCreateInfo\extent\width, *pCreateInfo\extent\height, *pCreateInfo\format, *pCreateInfo\tiling, *pCreateInfo\usage, *pCreateInfo\initialLayout, *pImage, *pCreateInfo\samples,*pCreateInfo\arrayLayers,*pCreateInfo\imageType,avkU32(@*pCreateInfo\mipLevels))
  CompilerEndIf
EndProcedure

Procedure vkGetImageMemoryRequirements(device.i, image.i, *pMemoryRequirements.VkMemoryRequirements)
  If *pMemoryRequirements = 0
    ProcedureReturn
  EndIf
  If avkDevSlot(device) = 0 Or avkImgSlot(image) = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkGetImageMemoryRequirements was given a device or image handle that is not live (Anvil code -20002, stale or foreign handle); the requirements structure was left untouched, so do not allocate from it.")
    ProcedureReturn
  EndIf
  *pMemoryRequirements\size = AnvilVkImageSize(image)
  *pMemoryRequirements\alignment = AnvilVkImageAlignment(image)
  *pMemoryRequirements\memoryTypeBits = avkResourceMemoryTypeBits(avkImgUsage[avkImgSlot(image)])
EndProcedure

; vkCreateImage refuses sparse creation flags, so every live image has zero
; sparse residency requirements. Preserve caller storage beyond the count.
Procedure vkGetImageSparseMemoryRequirements(device.i, image.i, *pSparseMemoryRequirementCount, *pSparseMemoryRequirements)
  Define d.i
  Define s.i
  If *pSparseMemoryRequirementCount = 0
    avkFault(#ANVIL_VK_ERR_ARGS, "vkGetImageSparseMemoryRequirements needs pSparseMemoryRequirementCount (Anvil code -20001, null output count); pass a writable count pointer.")
    ProcedureReturn
  EndIf
  d = avkDevSlot(device) : s = avkImgSlot(image)
  If d = 0 Or s = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkGetImageSparseMemoryRequirements was given a device or image handle that is not live (Anvil code -20002, stale or foreign handle); the count and requirements were left untouched.")
    ProcedureReturn
  EndIf
  If avkImgDev[s] <> d
    avkFault(#ANVIL_VK_ERR_OWNER, "vkGetImageSparseMemoryRequirements was given a device that does not own the image (Anvil code -20003, wrong parent); the count and requirements were left untouched.")
    ProcedureReturn
  EndIf
  PokeL(*pSparseMemoryRequirementCount, 0)
EndProcedure

Procedure vkGetImageSubresourceLayout(device.i, image.i, *pSubresource.VkImageSubresource, *pLayout.VkSubresourceLayout)
  Define d.i
  Define s.i
  If *pSubresource = 0 Or *pLayout = 0
    avkFault(#ANVIL_VK_ERR_ARGS, "vkGetImageSubresourceLayout needs both pSubresource and pLayout (Anvil code -20001, null pointer); the layout was not written.")
    ProcedureReturn
  EndIf
  d = avkDevSlot(device)
  s = avkImgSlot(image)
  If d = 0 Or s = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkGetImageSubresourceLayout was given a device or image handle that is not live (Anvil code -20002, stale or foreign handle); the layout was left untouched.")
    ProcedureReturn
  EndIf
  If avkImgDev[s] <> d
    avkFault(#ANVIL_VK_ERR_OWNER, "vkGetImageSubresourceLayout was given a device that does not own the image (Anvil code -20003, wrong parent); the layout was left untouched.")
    ProcedureReturn
  EndIf
  If avkImgTiling[s] <> #VK_IMAGE_TILING_LINEAR Or *pSubresource\aspectMask <> avkImageAspect(avkImgFormat[s]) Or *pSubresource\mipLevel <> 0 Or (*pSubresource\arrayLayer & $FFFFFFFF) >= avkImgLayers[s]
    avkFault(#ANVIL_VK_ERR_ARGS, "vkGetImageSubresourceLayout requires the format's aspect, mip zero and an existing layer of a linear image (Anvil code -20001, invalid subresource); the layout was left untouched.")
    ProcedureReturn
  EndIf
  *pLayout\offset = *pSubresource\arrayLayer * avkImgLayerStride[s]
  *pLayout\size = avkImgLayerBytes[s]
  *pLayout\rowPitch = avkImgPitch[s]
  ; These pitches are undefined for a non-array, non-3D image.
  *pLayout\arrayPitch = 0
  If avkImgLayers[s]>1 : *pLayout\arrayPitch=avkImgLayerStride[s] : EndIf
  *pLayout\depthPitch = 0
EndProcedure

Procedure.i vkBindImageMemory(device.i, image.i, memory.i, memoryOffset.i)
  ProcedureReturn AnvilVkImageBindMemory(device, image, memory, memoryOffset)
EndProcedure

Procedure vkDestroyImage(device.i, image.i, *pAllocator)
  If avkNoAllocator(*pAllocator, 8) <> #VK_SUCCESS
    ProcedureReturn
  EndIf
  AnvilVkImageDestroy(device, image)
EndProcedure

; ----------------------------------------------------------------------
;  COMMAND POOLS AND COMMAND BUFFERS
; ----------------------------------------------------------------------
Procedure.i vkCreateCommandPool(device.i, *pCreateInfo.VkCommandPoolCreateInfo, *pAllocator, *pCommandPool)
  Define rc.i
  If *pCreateInfo = 0 Or *pCommandPool = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  rc = avkNoAllocator(*pAllocator, 9)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  If *pCreateInfo\sType <> #VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateCommandPool was given a VkCommandPoolCreateInfo whose sType is wrong (Anvil code -20001, wrong sType); it must be VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO.")
  EndIf
  rc = avkNoPNext(*pCreateInfo\pNext)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  If *pCreateInfo\queueFamilyIndex <> #ANVIL_VK_QUEUE_FAMILY
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateCommandPool named a queue family this device does not have (Anvil code -20001, no such queue family); family 0 is the only one.")
  EndIf
  ProcedureReturn AnvilVkCommandPoolCreate(device, *pCreateInfo\flags, *pCommandPool)
EndProcedure

Procedure vkDestroyCommandPool(device.i, commandPool.i, *pAllocator)
  If avkNoAllocator(*pAllocator, 10) <> #VK_SUCCESS
    ProcedureReturn
  EndIf
  If commandPool = #VK_NULL_HANDLE
    ProcedureReturn
  EndIf
  AnvilVkCommandPoolDestroy(device, commandPool)
EndProcedure

Procedure.i vkResetCommandPool(device.i, commandPool.i, flags.i)
  flags = flags & $FFFFFFFF
  ProcedureReturn AnvilVkCommandPoolReset(device, commandPool, flags)
EndProcedure

Procedure.i vkAllocateCommandBuffers(device.i, *pAllocateInfo.VkCommandBufferAllocateInfo, *pCommandBuffers)
  Define rc.i
  Define count.i
  Define i.i
  Define j.i
  Define handle.i
  If *pAllocateInfo = 0 Or *pCommandBuffers = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If *pAllocateInfo\sType <> #VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkAllocateCommandBuffers was given a VkCommandBufferAllocateInfo whose sType is wrong (Anvil code -20001, wrong sType); it must be VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO.")
  EndIf
  rc = avkNoPNext(*pAllocateInfo\pNext)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  count = *pAllocateInfo\commandBufferCount
  If count < 1
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkAllocateCommandBuffers requires a positive commandBufferCount (Anvil code -20001, empty allocation); request at least one command buffer.")
  EndIf
  i = 0
  While i < count
    PokeI(*pCommandBuffers + (i * SizeOf(.i)), #VK_NULL_HANDLE)
    i = i + 1
  Wend
  If count > #ANVIL_VK_MAX_COMMAND_HANDLES-avkHandleCount
    ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY
  EndIf
  i = 0
  While i < count
    rc = AnvilVkCommandBufferAllocate(device, *pAllocateInfo\commandPool, *pAllocateInfo\level, *pCommandBuffers + (i * SizeOf(.i)))
    If rc <> #VK_SUCCESS
      j = 0
      While j < i
        handle = PeekI(*pCommandBuffers + (j * SizeOf(.i)))
        AnvilVkCommandBufferFree(device, *pAllocateInfo\commandPool, handle)
        PokeI(*pCommandBuffers + (j * SizeOf(.i)), #VK_NULL_HANDLE)
        j = j + 1
      Wend
      If rc = #VK_ERROR_TOO_MANY_OBJECTS
        ProcedureReturn avkFault(#VK_ERROR_OUT_OF_HOST_MEMORY, "vkAllocateCommandBuffers exhausted the fixed command-buffer table (VkResult -1, VK_ERROR_OUT_OF_HOST_MEMORY); every partial allocation was freed and every output is null.")
      EndIf
      ProcedureReturn rc
    EndIf
    i = i + 1
  Wend
  ProcedureReturn #VK_SUCCESS
EndProcedure

Global Dim avkCommandFreeSeen.i[#ANVIL_VK_MAX_COMMAND_HANDLES+1]
Global avkCommandFreeEpoch.i

Procedure vkFreeCommandBuffers(device.i, commandPool.i, commandBufferCount.i, *pCommandBuffers)
  commandBufferCount = commandBufferCount & $FFFFFFFF
  Define rc.i
  Define d.i
  Define p.i
  Define c.i
  Define i.i
  Define id.i
  Define handle.i
  If *pCommandBuffers = 0 Or commandBufferCount < 1
    avkFault(#ANVIL_VK_ERR_ARGS, "vkFreeCommandBuffers requires a positive count and an array of handles (Anvil code -20001, invalid array); nothing was freed.")
    ProcedureReturn
  EndIf
  d = avkDevSlot(device)
  p = avkPoolSlot(commandPool)
  If d = 0 Or p = 0 Or avkPoolDev[p] <> d
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkFreeCommandBuffers was given a stale or foreign device or pool (Anvil code -20002, invalid owner); nothing was freed.")
    ProcedureReturn
  EndIf
  avkCommandFreeEpoch=avkCommandFreeEpoch+1
  i = 0
  While i < commandBufferCount
    handle = PeekI(*pCommandBuffers + (i * SizeOf(.i)))
    If handle <> #VK_NULL_HANDLE
      id=avkCommandHandle(handle)
      c=avkHandleRecord[id]
      If id=0 Or avkHandlePool[id]<>p
        avkFault(#ANVIL_VK_ERR_HANDLE, "vkFreeCommandBuffers found a stale or foreign buffer in its array (Anvil code -20002, invalid handle); nothing was freed.")
        ProcedureReturn
      EndIf
      If avkEffectiveCommandState(c) = #ANVIL_VK_CB_PENDING
        avkFault(#ANVIL_VK_ERR_STATE, "vkFreeCommandBuffers found a pending buffer in its array (Anvil code -20004, pending command buffer); nothing was freed.")
        ProcedureReturn
      EndIf
      If avkCommandFreeSeen[id]=avkCommandFreeEpoch
        avkFault(#ANVIL_VK_ERR_ARGS, "vkFreeCommandBuffers received a duplicate command buffer.")
        ProcedureReturn
      EndIf
      avkCommandFreeSeen[id]=avkCommandFreeEpoch
    EndIf
    i = i + 1
  Wend
  i = 0
  While i < commandBufferCount
    handle = PeekI(*pCommandBuffers + (i * SizeOf(.i)))
    If handle <> #VK_NULL_HANDLE
      rc = AnvilVkCommandBufferFree(device, commandPool, handle)
      If rc <> #VK_SUCCESS
        avkFault(rc, "vkFreeCommandBuffers could not release a preflighted buffer (Anvil code in the fault record); inspect the pool's recorded resources.")
        ProcedureReturn
      EndIf
    EndIf
    i = i + 1
  Wend
EndProcedure

Procedure.i vkBeginCommandBuffer(commandBuffer.i, *pBeginInfo.VkCommandBufferBeginInfo)
  Define rc.i
  If *pBeginInfo = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If *pBeginInfo\sType <> #VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkBeginCommandBuffer was given a VkCommandBufferBeginInfo whose sType is wrong (Anvil code -20001, wrong sType); it must be VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO.")
  EndIf
  rc = avkNoPNext(*pBeginInfo\pNext)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  Define id.i=avkCommandHandle(commandBuffer),c.i,*inherit.VkCommandBufferInheritanceInfo
  If id=0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkHandleLevel[id]=#VK_COMMAND_BUFFER_LEVEL_SECONDARY
    *inherit=*pBeginInfo\pInheritanceInfo
    If *inherit=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    If *inherit\sType<>#VK_STRUCTURE_TYPE_COMMAND_BUFFER_INHERITANCE_INFO : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    If (*inherit\pNext And #ANVIL_VK_GENERAL = 0) Or (*inherit\occlusionQueryEnable And #ANVIL_VK_GENERAL = 0) Or *inherit\pipelineStatistics : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
    If *pBeginInfo\flags & #VK_COMMAND_BUFFER_USAGE_RENDER_PASS_CONTINUE_BIT
      CompilerIf #ANVIL_VK_GENERAL = 1
        ; Without a render pass it goes on inside vkCmdBeginRendering.
        If *inherit\renderPass
          c = avkPassOf(*inherit\renderPass) : If c = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
          If avkU32(@*inherit\subpass) >= avkPasses[c]\subs : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
        EndIf
        rc = AnvilVkCommandBufferBegin(commandBuffer, *pBeginInfo\flags) : If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
        c = avkHandleRecord[id] : avkCbRpActive[c] = 1 : avkCbRpHandle[c] = *inherit\renderPass : avkCbSubNow[c] = avkU32(@*inherit\subpass)
      CompilerElse
        Define rp.i=avkRpSlot(*inherit\renderPass),fb.i=avkFbSlot(*inherit\framebuffer),d.i=avkPoolDev[avkHandlePool[id]]
        If rp=0 Or avkRpDev[rp]<>d Or (*inherit\subpass & $FFFFFFFF)>=avkRpSignature[rp]\subpassCount : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
        If *inherit\framebuffer And (fb=0 Or avkFbDev[fb]<>d Or avkRenderPassSignatureEqual(@avkFbSignature[fb],@avkRpSignature[rp])=0)
          ProcedureReturn #ANVIL_VK_ERR_ARGS
        EndIf
        rc=AnvilVkCommandBufferBegin(commandBuffer,*pBeginInfo\flags)
        If rc<>#VK_SUCCESS : ProcedureReturn rc : EndIf
        c=avkHandleRecord[id]
        avkCbSubpass[c]=*inherit\subpass & $FFFFFFFF
        avkCbRpActive[c]=1 : avkCbRpHandle[c]=*inherit\renderPass
        avkCbFb[c]=fb : avkCbFbHandle[c]=*inherit\framebuffer
      CompilerEndIf
      ProcedureReturn #VK_SUCCESS
    EndIf
  EndIf
  ProcedureReturn AnvilVkCommandBufferBegin(commandBuffer, *pBeginInfo\flags)
EndProcedure

Procedure vkCmdExecuteCommands(commandBuffer.i,commandBufferCount.i,*pCommandBuffers)
  commandBufferCount = commandBufferCount & $FFFFFFFF
  avkExecuteSecondaries(commandBuffer,commandBufferCount & $FFFFFFFF,*pCommandBuffers)
EndProcedure

Procedure.i vkEndCommandBuffer(commandBuffer.i)
  ProcedureReturn AnvilVkCommandBufferEnd(commandBuffer)
EndProcedure

Procedure.i vkResetCommandBuffer(commandBuffer.i, flags.i)
  flags = flags & $FFFFFFFF
  ProcedureReturn AnvilVkCommandBufferReset(commandBuffer, flags)
EndProcedure

; ----------------------------------------------------------------------
;  RECORDED COMMANDS
;
;  This is the exact Vulkan 1.0 registry signature. The AArch64 ABI puts
;  the first eight arguments in x0..x7 and the final two in the caller's
;  stack argument area. The compiler has owned that split since
;  a9f412a6; keeping the former argument-record surrogate here would now
;  make this API needlessly source-incompatible with Vulkan.
; ----------------------------------------------------------------------
Procedure vkCmdPipelineBarrier(commandBuffer.i, srcStageMask.i, dstStageMask.i, dependencyFlags.i, memoryBarrierCount.i, *pMemoryBarriers, bufferMemoryBarrierCount.i, *pBufferMemoryBarriers, imageMemoryBarrierCount.i, *pImageMemoryBarriers.VkImageMemoryBarrier)
  srcStageMask = srcStageMask & $FFFFFFFF : dstStageMask = dstStageMask & $FFFFFFFF : dependencyFlags = dependencyFlags & $FFFFFFFF : memoryBarrierCount = memoryBarrierCount & $FFFFFFFF : bufferMemoryBarrierCount = bufferMemoryBarrierCount & $FFFFFFFF : imageMemoryBarrierCount = imageMemoryBarrierCount & $FFFFFFFF
  Define c.i
  Define i.i
  Define j.i
  Define d.i
  Define o.i
  Define actualBytes.i
  Define *memory.VkMemoryBarrier
  Define *bufferBarrier.VkBufferMemoryBarrier
  Define *bar.VkImageMemoryBarrier
  Define *other.VkImageMemoryBarrier
  srcStageMask = srcStageMask & $FFFFFFFF
  dstStageMask = dstStageMask & $FFFFFFFF
  dependencyFlags = dependencyFlags & $FFFFFFFF
  memoryBarrierCount = memoryBarrierCount & $FFFFFFFF
  bufferMemoryBarrierCount = bufferMemoryBarrierCount & $FFFFFFFF
  imageMemoryBarrierCount = imageMemoryBarrierCount & $FFFFFFFF
  CompilerIf #ANVIL_VK_GENERAL = 1
    avkGeneralBarrier(commandBuffer, bufferMemoryBarrierCount, *pBufferMemoryBarriers, imageMemoryBarrierCount, *pImageMemoryBarriers)
  CompilerElse
    c = avkCmdSlot(commandBuffer)
    If c = 0
      avkFault(#ANVIL_VK_ERR_HANDLE, "vkCmdPipelineBarrier was given a VkCommandBuffer handle that is not live (Anvil code -20002, stale or foreign handle); nothing was recorded.")
      ProcedureReturn
    EndIf
    If (dependencyFlags & (~#VK_DEPENDENCY_BY_REGION_BIT)) <> 0
      avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdPipelineBarrier was given a dependency flag that core Vulkan 1.0 does not define (Anvil code -20001, invalid argument); the only bit is VK_DEPENDENCY_BY_REGION_BIT.")
      ProcedureReturn
    EndIf
    If avkCmdState[c] <> #ANVIL_VK_CB_RECORDING
      avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdPipelineBarrier requires a recording command buffer (Anvil code -20004, wrong recording state); call vkBeginCommandBuffer first.")
      ProcedureReturn
    EndIf
    If avkStagesKnown(srcStageMask) = 0 Or avkStagesKnown(dstStageMask) = 0
      avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdPipelineBarrier was given a stage mask this implementation does not track (Anvil code -20005, unsupported stage); both stage masks must name supported, nonzero stages.")
      ProcedureReturn
    EndIf
    If ((srcStageMask | dstStageMask) & #VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT) And (avkBackendCaps() & #ANVIL_VK_CAP_COMPUTE) = 0
      avkCbFail(c, #VK_ERROR_FEATURE_NOT_PRESENT, "This queue cannot execute a compute stage.")
      ProcedureReturn
    EndIf
    If memoryBarrierCount > 8 Or bufferMemoryBarrierCount > 8
      avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdPipelineBarrier accepts up to eight global and eight buffer barriers per call (Anvil code -20005, bounded barrier arrays); split a larger dependency across calls.")
      ProcedureReturn
    EndIf
    If imageMemoryBarrierCount > #ANVIL_VK_MAX_CB_REFS Or (imageMemoryBarrierCount > 0 And *pImageMemoryBarriers = 0)
      avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdPipelineBarrier requires a non-null image barrier array within the image reference capacity (Anvil code -20005, bounded image barrier array); split larger arrays across calls.")
      ProcedureReturn
    EndIf
    If memoryBarrierCount > 0 Or bufferMemoryBarrierCount > 0
      If avkCbRpActive[c] <> 0
        avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "Global and buffer barriers inside a render pass require a supported subpass dependency.")
        ProcedureReturn
      EndIf
      If (memoryBarrierCount > 0 And *pMemoryBarriers = 0) Or (bufferMemoryBarrierCount > 0 And *pBufferMemoryBarriers = 0)
        avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdPipelineBarrier was given a null global or buffer barrier array with a nonzero count (Anvil code -20001, invalid argument); Pass a real array for every nonzero barrier count.")
        ProcedureReturn
      EndIf
    EndIf
    d = avkPoolDev[avkCmdPool[c]]
    i = 0
    While i < memoryBarrierCount
      *memory = *pMemoryBarriers + i * SizeOf(VkMemoryBarrier)
      If *memory\sType <> #VK_STRUCTURE_TYPE_MEMORY_BARRIER
        avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdPipelineBarrier has a VkMemoryBarrier with the wrong sType (Anvil code -20001, invalid argument).")
        ProcedureReturn
      EndIf
      If *memory\pNext <> 0 Or avkStageAccessKnown(srcStageMask,*memory\srcAccessMask)=0 Or avkStageAccessKnown(dstStageMask,*memory\dstAccessMask)=0
        avkCbFail(c,#ANVIL_VK_ERR_UNSUPPORTED,"A memory dependency names an access outside its pipeline stages.")
        ProcedureReturn
      EndIf
      i = i + 1
    Wend
    i = 0
    While i < bufferMemoryBarrierCount
      *bufferBarrier = *pBufferMemoryBarriers + i * SizeOf(VkBufferMemoryBarrier)
      If *bufferBarrier\sType <> #VK_STRUCTURE_TYPE_BUFFER_MEMORY_BARRIER
        avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdPipelineBarrier has a VkBufferMemoryBarrier with the wrong sType (Anvil code -20001, invalid argument).")
        ProcedureReturn
      EndIf
      If *bufferBarrier\pNext <> 0 Or avkStageAccessKnown(srcStageMask,*bufferBarrier\srcAccessMask)=0 Or avkStageAccessKnown(dstStageMask,*bufferBarrier\dstAccessMask)=0
        avkCbFail(c,#ANVIL_VK_ERR_UNSUPPORTED,"A memory dependency names an access outside its pipeline stages.")
        ProcedureReturn
      EndIf
      If Not (((*bufferBarrier\srcQueueFamilyIndex & $FFFFFFFF) = #VK_QUEUE_FAMILY_IGNORED And (*bufferBarrier\dstQueueFamilyIndex & $FFFFFFFF) = #VK_QUEUE_FAMILY_IGNORED) Or (*bufferBarrier\srcQueueFamilyIndex = #ANVIL_VK_QUEUE_FAMILY And *bufferBarrier\dstQueueFamilyIndex = #ANVIL_VK_QUEUE_FAMILY))
        avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdPipelineBarrier cannot transfer buffer ownership between queue families on this one-family device (Anvil code -20005, unsupported ownership transfer).")
        ProcedureReturn
      EndIf
      If avkBufferBarrierResolve(*bufferBarrier\buffer, d, *bufferBarrier\offset, *bufferBarrier\size, @actualBytes) = 0
        avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdPipelineBarrier needs a live, bound same-device buffer and an in-range nonempty span (Anvil code -20004, invalid buffer barrier range).")
        ProcedureReturn
      EndIf
      i = i + 1
    Wend
    i = 0
    While i < imageMemoryBarrierCount
      *bar = *pImageMemoryBarriers + i * SizeOf(VkImageMemoryBarrier)
      If *bar\sType <> #VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER
        avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdPipelineBarrier was given a VkImageMemoryBarrier whose sType is wrong (Anvil code -20001, wrong sType); every entry must be VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER.")
        ProcedureReturn
      EndIf
      If *bar\pNext <> 0
        avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdPipelineBarrier was given an image memory barrier with a pNext chain (Anvil code -20005, no pNext extension is implemented); nothing was recorded, because an ignored extension structure is a silently different dependency.")
        ProcedureReturn
      EndIf
      j = 0
      While j < i
        *other = *pImageMemoryBarriers + j * SizeOf(VkImageMemoryBarrier)
        If *other\image = *bar\image
          avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdPipelineBarrier has two barriers for the same image in one call (Anvil code -20005, overlapping barriers); use separate calls for successive layout transitions.")
          ProcedureReturn
        EndIf
        j = j + 1
      Wend
      i = i + 1
    Wend
    ; The ordered coherent transfer stream executes operations in this same
    ; sequence, so these transfer-scoped dependencies need no backend cache
    ; operation. Keep each entry in the stream for capacity and lifetime checks.
    i = 0
    While i < memoryBarrierCount
      o = avkOpAppend(c, #ANVIL_VK_OP_MEMORY_BARRIER)
      If o = 0
        avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "the command pool cannot retain every global memory barrier (VkResult -1, VK_ERROR_OUT_OF_HOST_MEMORY).")
        ProcedureReturn
      EndIf
      i = i + 1
    Wend
    i = 0
    While i < bufferMemoryBarrierCount
      *bufferBarrier = *pBufferMemoryBarriers + i * SizeOf(VkBufferMemoryBarrier)
      o = avkOpAppend(c, #ANVIL_VK_OP_BUFFER_BARRIER)
      If o = 0
        avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "the command pool cannot retain every buffer memory barrier (VkResult -1, VK_ERROR_OUT_OF_HOST_MEMORY).")
        ProcedureReturn
      EndIf
      avkBufferBarrierResolve(*bufferBarrier\buffer, d, *bufferBarrier\offset, *bufferBarrier\size, @actualBytes)
      avkOpBuffer[o] = *bufferBarrier\buffer
      avkOpBufferOffset[o] = *bufferBarrier\offset
      avkOpSourceBytes[o] = actualBytes
      i = i + 1
    Wend
    i = 0
    While i < imageMemoryBarrierCount
      *bar = *pImageMemoryBarriers + i * SizeOf(VkImageMemoryBarrier)
      AnvilVkCmdImageBarrier(commandBuffer, srcStageMask, dstStageMask, *bar)
      If avkCmdState[c] <> #ANVIL_VK_CB_RECORDING
        ProcedureReturn
      EndIf
      i = i + 1
    Wend
  CompilerEndIf
EndProcedure

; Report the limits this bounded device can actually execute. In particular,
; unsupported dimensions and stages stay zero rather than inheriting Vulkan's
; required conformance minima. A caller must inspect these before using the
; device; this query does not claim full core-1.0 conformance.
Procedure vkGetPhysicalDeviceProperties(physicalDevice.i, *pProperties.VkPhysicalDeviceProperties)
  Define i.i
  Define *name
  Define *destination
  Define *ranges
  Define dimension.i
  If *pProperties = 0
    ProcedureReturn
  EndIf
  If avkPhysSlot(physicalDevice) = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkGetPhysicalDeviceProperties was given a VkPhysicalDevice handle that is not live (Anvil code -20002, stale or foreign handle); the properties structure was left untouched, so do not read it.")
    ProcedureReturn
  EndIf
  i = 0
  While i < SizeOf(VkPhysicalDeviceProperties)
    PokeA(*pProperties + i, 0)
    i = i + 1
  Wend
  *pProperties\apiVersion = #VK_API_VERSION_1_0 + #ANVIL_VK_GENERAL * (#VK_API_VERSION_1_3 - #VK_API_VERSION_1_0)
  *pProperties\driverVersion = 1
  *pProperties\deviceType = #VK_PHYSICAL_DEVICE_TYPE_OTHER
  If AnvilVkBackendIsGpu() <> 0
    *pProperties\deviceType = #VK_PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU
  EndIf
  *name = avkBackendName()
  *destination = *pProperties + OffsetOf(VkPhysicalDeviceProperties\deviceName)
  i = 0
  While i < #VK_MAX_PHYSICAL_DEVICE_NAME_SIZE - 1 And PeekA(*name + i) <> 0
    PokeA(*destination + i, PeekA(*name + i))
    i = i + 1
  Wend
  dimension = avkBackendMaxImageDimension2D()
  CompilerIf #ANVIL_VK_GENERAL = 1
    *pProperties\limits\maxImageDimension1D = #ANVIL_VK_MAX_IMAGE_EXTENT : *pProperties\limits\maxImageDimension2D = #ANVIL_VK_MAX_IMAGE_EXTENT
    *pProperties\limits\maxImageDimension3D = #ANVIL_VK_MAX_IMAGE_EXTENT : *pProperties\limits\maxImageDimensionCube = #ANVIL_VK_MAX_IMAGE_EXTENT
    *pProperties\limits\maxImageArrayLayers = #ANVIL_VK_MAX_IMAGE_LAYERS
  CompilerElse
    If AnvilVkImageFormatSupport(#VK_FORMAT_R8G8B8A8_UNORM,#VK_IMAGE_TYPE_1D,#VK_IMAGE_TILING_LINEAR,#VK_IMAGE_USAGE_TRANSFER_DST_BIT,0) = #VK_SUCCESS
      *pProperties\limits\maxImageDimension1D = dimension
    EndIf
    *pProperties\limits\maxImageDimension2D = dimension
    *pProperties\limits\maxImageArrayLayers = avkImageLayerLimit(#VK_FORMAT_R8G8B8A8_UNORM,#VK_IMAGE_USAGE_TRANSFER_DST_BIT)
  CompilerEndIf
  *pProperties\limits\maxTexelBufferElements = #ANVIL_VK_MAX_TEXEL_BUFFER_ELEMENTS
  *pProperties\limits\minTexelBufferOffsetAlignment = #ANVIL_VK_TEXEL_BUFFER_ALIGNMENT
  *pProperties\limits\maxUniformBufferRange = #ANVIL_VK_UNIFORM_BYTES
  If (avkBackendCaps() & #ANVIL_VK_CAP_IMAGE_BLIT)<>0 : *pProperties\limits\maxUniformBufferRange=#ANVIL_VK_FRAGMENT_UBO_BYTES : EndIf
  *pProperties\limits\maxStorageBufferRange = #ANVIL_VK_STORAGE_MAX_RANGE
  *pProperties\limits\maxPushConstantsSize = #ANVIL_VK_PUSH_WORDS * 4
  *pProperties\limits\maxMemoryAllocationCount = #ANVIL_VK_DEVICE_MEMORY_LIMIT
  If avkBackendCaps() & #ANVIL_VK_CAP_TIMESTAMP
    *pProperties\limits\timestampComputeAndGraphics = #VK_TRUE
    PokeL(@*pProperties\limits\timestampPeriod,$447A0000) ; 1000 ns per timer tick
  EndIf
  If (avkBackendCaps() & #ANVIL_VK_CAP_DRAW) <> 0 : *pProperties\limits\maxDrawIndirectCount = 1 : EndIf
  If avkBackendCaps() & #ANVIL_VK_CAP_INDEX_UINT32_CORE_RANGE
    *pProperties\limits\maxDrawIndexedIndexValue = #ANVIL_VK_INDEX_UINT32_CORE_MAX
  EndIf
  *pProperties\limits\maxSamplerAllocationCount = #ANVIL_VK_DEVICE_SAMPLER_LIMIT
  *pProperties\limits\bufferImageGranularity = avkBackendImageAlignment()
  *pProperties\limits\maxBoundDescriptorSets = #ANVIL_VK_MAX_BOUND_SETS
  *pProperties\limits\maxPerStageDescriptorSamplers = 1
  *pProperties\limits\maxPerStageDescriptorUniformBuffers = 1
  *pProperties\limits\maxPerStageDescriptorStorageBuffers = #ANVIL_VK_MAX_SET_BINDINGS
  *pProperties\limits\maxPerStageDescriptorSampledImages = 1
  *pProperties\limits\maxPerStageResources = #ANVIL_VK_MAX_SET_BINDINGS
  *pProperties\limits\maxDescriptorSetSamplers = 1
  *pProperties\limits\maxDescriptorSetUniformBuffers = 1
  *pProperties\limits\maxDescriptorSetStorageBuffers = #ANVIL_VK_MAX_SET_BINDINGS
  *pProperties\limits\maxDescriptorSetSampledImages = 1
  *pProperties\limits\maxDescriptorSetUniformBuffersDynamic = 1
  *pProperties\limits\maxDescriptorSetStorageBuffersDynamic = #ANVIL_VK_MAX_DYNAMIC
  *pProperties\limits\maxVertexInputAttributes = #ANVIL_SPV_MAX_ATTRS
  *pProperties\limits\maxVertexInputBindings = #ANVIL_VK_VERTEX_BINDING_SLOTS
  If avkBackendCaps() & #ANVIL_VK_CAP_VERTEX_INDEPENDENT_OFFSET
    *pProperties\limits\maxVertexInputAttributeOffset = #ANVIL_VK_VERTEX_MAX_ATTRIBUTE_OFFSET
    *pProperties\limits\maxVertexInputBindingStride = #ANVIL_VK_VERTEX_MAX_BINDING_STRIDE
  EndIf
  Define colorTargets.i = 1
  If avkBackendCaps() & #ANVIL_VK_CAP_COLOR_TARGET_PASS : colorTargets = #ANVIL_VK_MAX_COLOR_TARGETS : EndIf
  *pProperties\limits\maxFragmentOutputAttachments = colorTargets
  If (avkBackendCaps() & #ANVIL_VK_CAP_COMPUTE) <> 0
    For i = 0 To 2
      *pProperties\limits\maxComputeWorkGroupCount[i] = #ANVIL_VK_MAX_WORKGROUPS
      *pProperties\limits\maxComputeWorkGroupSize[i] = #ANVIL_VK_MAX_WORKGROUP_SIZE
    Next
    *pProperties\limits\maxComputeWorkGroupInvocations = #ANVIL_VK_MAX_WORKGROUP_SIZE
    *pProperties\limits\maxComputeSharedMemorySize = #ANVIL_VK_MAX_WORKGROUP_MEMORY
  EndIf
  ; A program may compute what a filter has to give from these numbers, so they are what the chip does and no less: V3D
  ; takes positions in 1/256 of a pixel, and filters in 256 steps between two texels and between two levels.
  Define precision.i = 4
  CompilerIf #ANVIL_VK_GENERAL = 1 : precision = 8 : CompilerEndIf
  If avkBackendCaps() & #ANVIL_VK_CAP_RASTER_SUBPIXEL_4
    *pProperties\limits\subPixelPrecisionBits = precision
  EndIf
  If (avkBackendCaps() & #ANVIL_VK_CAP_TEXTURE_SUBTEXEL_4) <> 0
    *pProperties\limits\subTexelPrecisionBits = precision
  EndIf
  Define mipmaps.i = 1
  CompilerIf #ANVIL_VK_GENERAL = 0
    mipmaps = avkNativeSamplerLod()
  CompilerEndIf
  If mipmaps
    *pProperties\limits\mipmapPrecisionBits = precision
    PokeL(@*pProperties\limits\maxSamplerLodBias, $41600000)     ; 14.0, two below the sampler field's own end
  EndIf
  *pProperties\limits\maxViewports = 1
  Define viewportDimension.i = dimension
  Define largeViewportCaps.i = #ANVIL_VK_CAP_FRACTIONAL_VIEWPORT | #ANVIL_VK_CAP_VIEWPORT_OUTSIDE_FRAMEBUFFER
  If viewportDimension < 4096 And (avkBackendCaps() & largeViewportCaps) = largeViewportCaps
    viewportDimension = 4096
  EndIf
  *pProperties\limits\maxViewportDimensions[0] = viewportDimension
  *pProperties\limits\maxViewportDimensions[1] = viewportDimension
  If avkBackendCaps() & #ANVIL_VK_CAP_FRACTIONAL_VIEWPORT
    *pProperties\limits\viewportSubPixelBits = #ANVIL_VK_VIEWPORT_FRACTION_BITS
    PokeL(@*pProperties\limits\viewportBoundsRange[0], $C6000000) ; -8192
    PokeL(@*pProperties\limits\viewportBoundsRange[1], $45FFF800) ; +8191
    If avkBackendMoreCaps() & #ANVIL_VK_MORE_WIDE_VIEWPORT
      PokeL(@*pProperties\limits\viewportBoundsRange[0], $C7000000) ; -32768
      PokeL(@*pProperties\limits\viewportBoundsRange[1], $46FFFE00) ; +32767
    EndIf
  EndIf
  *pProperties\limits\maxFramebufferWidth = dimension
  *pProperties\limits\maxFramebufferHeight = dimension
  CompilerIf #ANVIL_VK_GENERAL = 0
    *pProperties\limits\maxFramebufferLayers = avkImageLayerLimit(#VK_FORMAT_R8G8B8A8_UNORM,#VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT)
  CompilerEndIf
  *pProperties\limits\framebufferColorSampleCounts = #VK_SAMPLE_COUNT_1_BIT
  If avkBackendCaps() & #ANVIL_VK_CAP_COLOR_RESOLVE_4X : *pProperties\limits\framebufferColorSampleCounts = #VK_SAMPLE_COUNT_1_BIT | #VK_SAMPLE_COUNT_4_BIT : EndIf
  Define depthSamples.i = #VK_SAMPLE_COUNT_1_BIT
  If avkBackendCaps() & #ANVIL_VK_CAP_DEPTH_ATTACHMENT_4X
    depthSamples = depthSamples | #VK_SAMPLE_COUNT_4_BIT
  EndIf
  CompilerIf #ANVIL_VK_GENERAL = 1
    *pProperties\limits\framebufferDepthSampleCounts = depthSamples : *pProperties\limits\framebufferStencilSampleCounts = depthSamples
  CompilerElse
    If avkImageFormatAvailable(#VK_FORMAT_D16_UNORM) Or avkImageFormatAvailable(#VK_FORMAT_X8_D24_UNORM_PACK32) Or avkD32Attachment()
      *pProperties\limits\framebufferDepthSampleCounts = depthSamples
    EndIf
    If avkImageFormatAvailable(#VK_FORMAT_D24_UNORM_S8_UINT)
      *pProperties\limits\framebufferDepthSampleCounts = depthSamples
      *pProperties\limits\framebufferStencilSampleCounts = depthSamples
    EndIf
  CompilerEndIf
  If AnvilVkBackendCanDraw()
    *pProperties\limits\framebufferNoAttachmentsSampleCounts = #VK_SAMPLE_COUNT_1_BIT
    If avkBackendCaps() & #ANVIL_VK_CAP_COLOR_RESOLVE_4X
      *pProperties\limits\framebufferNoAttachmentsSampleCounts = #VK_SAMPLE_COUNT_1_BIT | #VK_SAMPLE_COUNT_4_BIT
    EndIf
  EndIf
  ; All supported rasterization sample counts fit in one VkSampleMask word.
  *pProperties\limits\maxSampleMaskWords = 1
  *pProperties\limits\discreteQueuePriorities = 1
  *pProperties\limits\maxColorAttachments = colorTargets
  *pProperties\limits\sampledImageColorSampleCounts = #VK_SAMPLE_COUNT_1_BIT
  *pProperties\limits\minMemoryMapAlignment = 1
  If avkBackendHeapBase() <> 0 And avkBackendHeapBase() % 64 = 0 And avkBackendImageAlignment() % 64 = 0
    *pProperties\limits\minMemoryMapAlignment = 64
  EndIf
  *pProperties\limits\minUniformBufferOffsetAlignment = #ANVIL_VK_UNIFORM_ALIGN
  *pProperties\limits\minStorageBufferOffsetAlignment = #ANVIL_VK_STORAGE_ALIGN
  *pProperties\limits\optimalBufferCopyOffsetAlignment = avkBackendImageCopySourceAlignment()
  *pProperties\limits\nonCoherentAtomSize = 1
  *ranges = *pProperties + OffsetOf(VkPhysicalDeviceProperties\limits) + OffsetOf(VkPhysicalDeviceLimits\lineWidthRange)
  PokeL(*ranges, $3F800000)
  PokeL(*ranges + 4, $3F800000)
  CompilerIf #ANVIL_VK_GENERAL = 1
    avkGeneralLimits(@*pProperties\limits)
  CompilerEndIf
EndProcedure

Procedure vkCmdClearDepthStencilImage(commandBuffer.i, image.i, imageLayout.i, *value.VkClearDepthStencilValue, count.i, *ranges.VkImageSubresourceRange)
  imageLayout = imageLayout & $FFFFFFFF : count = count & $FFFFFFFF
  Define c.i = avkCmdSlot(commandBuffer)
  CompilerIf #ANVIL_VK_GENERAL = 1
    If c : avkGeneralClear(c, image, *value, count, *ranges) : EndIf
  CompilerElse
    AnvilVkCmdClearDepthStencilImage(commandBuffer,image,imageLayout,*value,count,*ranges)
  CompilerEndIf
EndProcedure

Procedure vkCmdClearColorImage(commandBuffer.i, image.i, imageLayout.i, *pColor, rangeCount.i, *pRanges.VkImageSubresourceRange)
  imageLayout = imageLayout & $FFFFFFFF : rangeCount = rangeCount & $FFFFFFFF
  Define c.i = avkCmdSlot(commandBuffer)
  CompilerIf #ANVIL_VK_GENERAL = 1
    If c : avkGeneralClear(c, image, *pColor, rangeCount, *pRanges) : EndIf
  CompilerElse
    avkRecordColorClearRanges(commandBuffer, image, imageLayout, *pColor, rangeCount, *pRanges)
  CompilerEndIf
EndProcedure

CompilerIf #ANVIL_VK_GENERAL = 0
  ; Exact core Vulkan 1.0 signature. Linear BGRA8 accepts a bounded region
  ; array; the full optimal-image TFU transaction still accepts one region.
  Procedure avkRecordLayerBufferTransfer(cmd.i,image.i,layout.i,buffer.i,count.i,*regions.VkBufferImageCopy,upload.i)
    Protected s.i=avkImgSlot(image),c.i=avkCmdSlot(cmd),i.i,j.i,k.i,total.i
    Protected *r.VkBufferImageCopy, rowLength.i,imageHeight.i,stride.i
    Protected Dim slices.VkBufferImageCopy[#ANVIL_VK_HEAVY_OPS]
    If count<1 Or count>#ANVIL_VK_HEAVY_OPS Or *regions=0 Or c=0 Or s=0
      If c : avkCbFail(c,#ANVIL_VK_ERR_ARGS,"Invalid buffer/image transfer arguments.") : Else : avkFault(#ANVIL_VK_ERR_HANDLE,"Invalid transfer command buffer.") : EndIf
      ProcedureReturn
    EndIf
    For i=0 To count-1
      *r=*regions+i*SizeOf(VkBufferImageCopy)
      If *r\imageSubresource\layerCount<1 Or (*r\imageSubresource\baseArrayLayer & $FFFFFFFF)>=avkImgLayers[s] Or *r\imageSubresource\layerCount>avkImgLayers[s]-*r\imageSubresource\baseArrayLayer
        avkCbFail(c,#ANVIL_VK_ERR_ARGS,"The buffer transfer layer range exceeds the image.") : ProcedureReturn
      EndIf
      If *r\imageSubresource\layerCount>#ANVIL_VK_HEAVY_OPS-total : avkCbFail(c,#VK_ERROR_OUT_OF_HOST_MEMORY,"The layer transfer exceeds the command storage.") : ProcedureReturn : EndIf
      rowLength=*r\bufferRowLength : If rowLength=0 : rowLength=*r\imageExtent\width : EndIf
      imageHeight=*r\bufferImageHeight : If imageHeight=0 : imageHeight=*r\imageExtent\height : EndIf
      If rowLength<*r\imageExtent\width Or imageHeight<*r\imageExtent\height Or rowLength<1 Or imageHeight<1
        avkCbFail(c,#ANVIL_VK_ERR_ARGS,"The buffer slice pitch does not cover its image extent.") : ProcedureReturn
      EndIf
      If rowLength>$7FFFFFFF/imageHeight/avkImageTexelBytes(avkImgFormat[s])
        avkCbFail(c,#ANVIL_VK_ERR_ARGS,"The buffer slice pitch exceeds the transfer address space.") : ProcedureReturn
      EndIf
      stride=rowLength*imageHeight*avkImageTexelBytes(avkImgFormat[s])
      For j=0 To *r\imageSubresource\layerCount-1
        For k=0 To SizeOf(VkBufferImageCopy)-4 Step 4 : PokeL(@slices[total]+k,PeekL(*r+k)) : Next
        slices[total]\bufferOffset=*r\bufferOffset+j*stride
        slices[total]\imageSubresource\baseArrayLayer=*r\imageSubresource\baseArrayLayer+j : slices[total]\imageSubresource\layerCount=1
        slices[total]\bufferImageHeight=0
        total=total+1
      Next
    Next
    If avkImageStorageTiling(s)=#VK_IMAGE_TILING_LINEAR
      If upload : AnvilVkCmdCopyBufferToImage(cmd,buffer,image,layout,total,@slices[0]) : Else : AnvilVkCmdCopyImageToBuffer(cmd,image,layout,buffer,total,@slices[0]) : EndIf
    Else
      For i=0 To total-1
        If upload : AnvilVkCmdCopyBufferToImage(cmd,buffer,image,layout,1,@slices[i]) : Else : AnvilVkCmdCopyImageToBuffer(cmd,image,layout,buffer,1,@slices[i]) : EndIf
      Next
    EndIf
  EndProcedure

  Procedure.i avkSingleSampleColorWord(img.i)
    If img=0 Or avkImgSamples[img]<>#VK_SAMPLE_COUNT_1_BIT : ProcedureReturn 0 : EndIf
    Define format.i=avkImgFormat[img]
    ProcedureReturn Bool(avkImageAspect(format)=#VK_IMAGE_ASPECT_COLOR_BIT And avkImageTexelBytes(format)=4)
  EndProcedure

  Procedure.i avkUseOptimalBufferRegions(img.i,regionCount.i,*first.VkBufferImageCopy,upload.i)
    If avkSingleSampleColorWord(img)=0 Or avkNativeTiledSamplingAvailable()=0 : ProcedureReturn 0 : EndIf
    If avkImageStorageTiling(img)<>#VK_IMAGE_TILING_OPTIMAL : ProcedureReturn 0 : EndIf

    ; A whole level with a compatible buffer uses the existing TFU or DMA
    ; path. Other public Vulkan regions use the per-subresource recorder.
    If regionCount>1 Or avkImgLevels[img]>1 Or avkImgLayers[img]>1 : ProcedureReturn 1 : EndIf
    If *first\imageOffset\x Or *first\imageOffset\y Or *first\imageExtent\width<>avkImgW[img] Or *first\imageExtent\height<>avkImgH[img]
      ProcedureReturn 1
    EndIf
    If upload
      Define alignment.i=avkImageCopyAlignment(img)
      If alignment<1 : ProcedureReturn 1 : EndIf
      ProcedureReturn Bool(*first\bufferOffset % alignment)
    EndIf
    ProcedureReturn Bool((avkBackendCaps() & #ANVIL_VK_CAP_LINEAR_TRANSFER)=0 Or avkU32(@*first\bufferRowLength)>8191)
  EndProcedure
CompilerEndIf

Procedure vkCmdCopyBufferToImage(commandBuffer.i, srcBuffer.i, dstImage.i, dstImageLayout.i, regionCount.i, *pRegions.VkBufferImageCopy)
  dstImageLayout = dstImageLayout & $FFFFFFFF : regionCount = regionCount & $FFFFFFFF
  Define c.i
  c = avkCmdSlot(commandBuffer)
  If c = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkCmdCopyBufferToImage was given a VkCommandBuffer handle that is not live (Anvil code -20002, stale or foreign handle); nothing was recorded.")
    ProcedureReturn
  EndIf
  CompilerIf #ANVIL_VK_GENERAL = 1
    avkGeneralBufferCopy(c, srcBuffer, dstImage, dstImageLayout, regionCount, *pRegions, 1)
  CompilerElse
    If regionCount < 1 Or regionCount > #ANVIL_VK_MAX_OPS Or *pRegions = 0
      avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyBufferToImage requires a bounded non-null region array (Anvil code -20001); no partial array was copied.")
      ProcedureReturn
    EndIf
    Define imageSlot.i=avkImgSlot(dstImage)
    If avkCmdState[c]=#ANVIL_VK_CB_RECORDING And avkCbRpActive[c]=0 And avkUseOptimalBufferRegions(imageSlot,regionCount,*pRegions,1)
      avkRecordMipTransfer(c,#ANVIL_VK_MIP_UPLOAD,0,0,dstImage,dstImageLayout,srcBuffer,regionCount,*pRegions)
      ProcedureReturn
    EndIf
    ; The tiled transfer recorder owns texel and block layer strides.
    If avkImgLayers[imageSlot]>1 And avkTiledTransferBytes(avkImgFormat[imageSlot])=0
      avkRecordLayerBufferTransfer(commandBuffer,dstImage,dstImageLayout,srcBuffer,regionCount,*pRegions,1) : ProcedureReturn
    EndIf
    AnvilVkCmdCopyBufferToImage(commandBuffer, srcBuffer, dstImage, dstImageLayout, regionCount, *pRegions)
  CompilerEndIf
EndProcedure

; ----------------------------------------------------------------------
;  BINARY SEMAPHORES, FENCES AND SUBMISSION
; ----------------------------------------------------------------------
Procedure.i vkCreateSemaphore(device.i, *pCreateInfo.VkSemaphoreCreateInfo, *pAllocator, *pSemaphore)
  Define rc.i
  If *pCreateInfo = 0 Or *pSemaphore = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*pSemaphore, #VK_NULL_HANDLE)
  rc = avkNoAllocator(*pAllocator, 11)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  If *pCreateInfo\sType <> #VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateSemaphore was given a VkSemaphoreCreateInfo whose sType is wrong (Anvil code -20001, wrong sType); it must be VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO.")
  EndIf
  rc = avkNoPNext(*pCreateInfo\pNext)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  rc = avkSemaphoreCreate(device, *pCreateInfo\flags & $FFFFFFFF, *pSemaphore)
  If rc = #VK_SUCCESS
    Define s.i = avkSemaphoreSlot(PeekI(*pSemaphore)), *kind.VkSemaphoreTypeCreateInfo = avkNext(*pCreateInfo, #VK_STRUCTURE_TYPE_SEMAPHORE_TYPE_CREATE_INFO)
    avkSemTimeline[s] = 0 : avkSemValue[s] = 0
    If *kind And #ANVIL_VK_GENERAL = 1 : avkSemTimeline[s] = Bool(*kind\semaphoreType = #VK_SEMAPHORE_TYPE_TIMELINE) : avkSemValue[s] = *kind\initialValue : EndIf
  EndIf
  ProcedureReturn rc
EndProcedure

Procedure vkDestroySemaphore(device.i, semaphore.i, *pAllocator)
  Define rc.i
  If avkNoAllocator(*pAllocator, 12) <> #VK_SUCCESS
    ProcedureReturn
  EndIf
  rc = avkSemaphoreDestroy(device, semaphore)
  If rc <> #VK_SUCCESS And rc <> #ANVIL_VK_ERR_STATE
    avkFault(rc, "vkDestroySemaphore was given a stale semaphore or a VkDevice that does not own it; nothing was destroyed. Check the parent device and for a double destroy.")
  EndIf
EndProcedure

Procedure.i vkCreateQueryPool(device.i,*pCreateInfo.VkQueryPoolCreateInfo,*pAllocator,*pQueryPool)
  Define d.i=avkDevSlot(device), s.i, mem.i, base.i, i.i, count.i, rc.i
  If *pQueryPool=0 Or *pCreateInfo=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If d=0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  rc=avkNoAllocator(*pAllocator,13) : If rc<>#VK_SUCCESS : ProcedureReturn rc : EndIf
  rc=avkNoPNext(*pCreateInfo\pNext) : If rc<>#VK_SUCCESS : ProcedureReturn rc : EndIf
  count=*pCreateInfo\queryCount & $FFFFFFFF
  If *pCreateInfo\sType<>#VK_STRUCTURE_TYPE_QUERY_POOL_CREATE_INFO Or *pCreateInfo\flags Or count=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  Define allocation.i=count*16, caps.i=avkBackendCaps()
  Select *pCreateInfo\queryType
    Case #VK_QUERY_TYPE_TIMESTAMP
      If (caps & #ANVIL_VK_CAP_TIMESTAMP)=0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
    Case #VK_QUERY_TYPE_OCCLUSION
      If (caps & #ANVIL_VK_CAP_OCCLUSION)=0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
      allocation=allocation+1023+((count+15)/16)*1024
    Default
      ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT
  EndSelect
  s=avkPlace(11,@avkQueryOwner[0],SizeOf(.i),#ANVIL_VK_MAX_QUERY_POOLS)
  If s>#ANVIL_VK_MAX_QUERY_POOLS : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
  rc=avkHeapBind() : If rc<>#VK_SUCCESS : ProcedureReturn rc : EndIf
  mem=avkInternalAlloc(allocation)
  If mem=0 : ProcedureReturn #VK_ERROR_OUT_OF_DEVICE_MEMORY : EndIf
  base=avkInternalBase(mem)
  avkQueryType[s]=*pCreateInfo\queryType
  If avkQueryType[s]=#VK_QUERY_TYPE_OCCLUSION : avkQueryCounters[s]=(base+count*16+1023) & (~1023) : EndIf
  For i=0 To count-1 : PokeI(base+i*16,0) : PokeI(base+i*16+8,0) : Next
  avkQueryMemory[s]=mem : avkQueryOwner[s]=d : avkQueryCount[s]=count
  avkQueryGeneration[s]=avkNextGen(avkQueryGeneration[s])
  PokeI(*pQueryPool,avkToken(#ANVIL_VK_TYPE_QUERY_POOL,s,avkQueryGeneration[s]))
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure vkDestroyQueryPool(device.i,queryPool.i,*pAllocator)
  Define s.i=avkQuerySlot(queryPool,avkDevSlot(device))
  If queryPool=0 : ProcedureReturn : EndIf
  If avkNoAllocator(*pAllocator,13)<>#VK_SUCCESS : ProcedureReturn : EndIf
  If s=0 Or avkQueryPending[s]
    avkFault(#ANVIL_VK_ERR_STATE,"Cannot destroy an invalid or pending query pool.") : ProcedureReturn
  EndIf
  avkInternalFree(avkQueryMemory[s]) : avkQueryMemory[s]=0 : avkQueryOwner[s]=0 : avkQueryCount[s]=0
  avkQueryCounters[s]=0 : avkQueryType[s]=0
EndProcedure

Procedure vkCmdResetQueryPool(commandBuffer.i,queryPool.i,firstQuery.i,queryCount.i)
  firstQuery = firstQuery & $FFFFFFFF : queryCount = queryCount & $FFFFFFFF
  avkRecordQuery(commandBuffer,#ANVIL_VK_OP_RESET_QUERIES,queryPool,firstQuery,queryCount,0,0,0,0)
EndProcedure

Procedure vkCmdBeginQuery(commandBuffer.i,queryPool.i,query.i,flags.i)
  query = query & $FFFFFFFF : flags = flags & $FFFFFFFF
  avkRecordQuery(commandBuffer,#ANVIL_VK_OP_BEGIN_QUERY,queryPool,query,1,0,0,0,flags)
EndProcedure

Procedure vkCmdEndQuery(commandBuffer.i,queryPool.i,query.i)
  query = query & $FFFFFFFF
  avkRecordQuery(commandBuffer,#ANVIL_VK_OP_END_QUERY,queryPool,query,1,0,0,0,0)
EndProcedure

Procedure vkCmdWriteTimestamp(commandBuffer.i,pipelineStage.i,queryPool.i,query.i)
  pipelineStage = pipelineStage & $FFFFFFFF : query = query & $FFFFFFFF
  Define c.i=avkCmdSlot(commandBuffer)
  Define supported.i=#VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT | #VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT | #VK_PIPELINE_STAGE_HOST_BIT | #VK_PIPELINE_STAGE_TRANSFER_BIT | #VK_PIPELINE_STAGE_ALL_COMMANDS_BIT | #VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT
  supported=supported | #VK_PIPELINE_STAGE_ALL_GRAPHICS_BIT | #VK_PIPELINE_STAGE_DRAW_INDIRECT_BIT | #VK_PIPELINE_STAGE_VERTEX_INPUT_BIT | #VK_PIPELINE_STAGE_VERTEX_SHADER_BIT | #VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT | #VK_PIPELINE_STAGE_EARLY_FRAGMENT_TESTS_BIT | #VK_PIPELINE_STAGE_LATE_FRAGMENT_TESTS_BIT | #VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT
  If pipelineStage=0 Or (pipelineStage & (pipelineStage-1)) Or (pipelineStage & (~supported))
    If c : avkCbFail(c,#ANVIL_VK_ERR_ARGS,"Timestamp needs one supported queue pipeline stage.") : EndIf
    ProcedureReturn
  EndIf
  avkRecordQuery(commandBuffer,#ANVIL_VK_OP_TIMESTAMP,queryPool,query,1,0,0,0,0)
EndProcedure

Procedure vkCmdCopyQueryPoolResults(commandBuffer.i,queryPool.i,firstQuery.i,queryCount.i,dstBuffer.i,dstOffset.i,stride.i,flags.i)
  firstQuery = firstQuery & $FFFFFFFF : queryCount = queryCount & $FFFFFFFF : flags = flags & $FFFFFFFF
  avkRecordQuery(commandBuffer,#ANVIL_VK_OP_COPY_QUERIES,queryPool,firstQuery,queryCount,dstBuffer,dstOffset,stride,flags)
EndProcedure

Procedure.i vkGetQueryPoolResults(device.i,queryPool.i,firstQuery.i,queryCount.i,dataSize.i,*pData,stride.i,flags.i)
  firstQuery = firstQuery & $FFFFFFFF : queryCount = queryCount & $FFFFFFFF : flags = flags & $FFFFFFFF
  Define s.i=avkQuerySlot(queryPool,avkDevSlot(device)), width.i=avkQueryWidth(flags)
  Define span.i=avkQuerySpan(s,queryCount,stride,flags), row.i, dst.i=*pData, i.i, available.i, result.i=#VK_SUCCESS
  If queryCount=0 And avkQueryRange(s,firstQuery,0) : ProcedureReturn #VK_SUCCESS : EndIf
  If avkQueryRange(s,firstQuery,queryCount)=0 Or span=0 Or dataSize<span Or *pData=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If avkFlightPoll()<0 : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf
  row=avkInternalBase(avkQueryMemory[s])+16*firstQuery
  For i=0 To queryCount-1
    available=PeekI(row+8)
    While available=0 And (flags & #VK_QUERY_RESULT_WAIT_BIT)
      If avkFlightPoll()<0 : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf
      available=PeekI(row+8)
    Wend
    If available Or (flags & #VK_QUERY_RESULT_PARTIAL_BIT)
      If width=8 : PokeI(dst,PeekI(row)) : Else : PokeL(dst,PeekL(row)) : EndIf
    Else
      result=#VK_NOT_READY
    EndIf
    If flags & #VK_QUERY_RESULT_WITH_AVAILABILITY_BIT
      If width=8 : PokeI(dst+width,available) : Else : PokeL(dst+width,available) : EndIf
    EndIf
    row=row+16 : dst=dst+stride
  Next
  ProcedureReturn result
EndProcedure

Procedure.i vkCreateEvent(device.i, *pCreateInfo.VkEventCreateInfo, *pAllocator, *pEvent)
  Define rc.i
  If *pCreateInfo = 0 Or *pEvent = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  rc = avkNoAllocator(*pAllocator, 13)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  If *pCreateInfo\sType <> #VK_STRUCTURE_TYPE_EVENT_CREATE_INFO
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateEvent needs VK_STRUCTURE_TYPE_EVENT_CREATE_INFO (Anvil code -20001, wrong sType); no event was created.")
  EndIf
  rc = avkNoPNext(*pCreateInfo\pNext)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  ; Vulkan 1.3 has a promise that the host leaves an event alone. This device needs none.
  If *pCreateInfo\flags <> 0 And (#ANVIL_VK_GENERAL = 0 Or *pCreateInfo\flags <> #VK_EVENT_CREATE_DEVICE_ONLY_BIT)
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateEvent was given event flags (Anvil code -20005, unsupported flags); pass zero for a host-visible event.")
  EndIf
  ProcedureReturn AnvilVkEventCreate(device, *pEvent)
EndProcedure

; Exact core-1.0 signature. The command stream retains each validated region
; and submits all buffer copies in recording order.
Procedure vkCmdCopyBuffer(commandBuffer.i, srcBuffer.i, dstBuffer.i, regionCount.i, *pRegions.VkBufferCopy)
  regionCount = regionCount & $FFFFFFFF
  Define c.i
  c = avkCmdSlot(commandBuffer)
  If c = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkCmdCopyBuffer was given a stale VkCommandBuffer (Anvil code -20002, invalid handle); nothing was recorded.")
    ProcedureReturn
  EndIf
  If regionCount < 1 Or *pRegions = 0
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyBuffer requires a positive regionCount and a VkBufferCopy array (Anvil code -20001, invalid region array); no copy was recorded.")
    ProcedureReturn
  EndIf
  AnvilVkCmdCopyBuffer(commandBuffer, srcBuffer, dstBuffer, regionCount, *pRegions)
EndProcedure

; Exact core-1.0 signature; data is one uint32 repeated over a four-byte
; aligned transfer-destination range, with VK_WHOLE_SIZE rounding down.
Procedure vkCmdFillBuffer(commandBuffer.i, dstBuffer.i, dstOffset.i, size.i, data.i)
  data = data & $FFFFFFFF
  Define c.i
  c = avkCmdSlot(commandBuffer)
  If c = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkCmdFillBuffer was given a stale VkCommandBuffer (Anvil code -20002, invalid handle); nothing was recorded.")
    ProcedureReturn
  EndIf
  AnvilVkCmdFillBuffer(commandBuffer, dstBuffer, dstOffset, size, data)
EndProcedure

; Exact core-1.0 signature; the private command slot captures pData now,
; so the application may change or release its source after this call.
Procedure vkCmdUpdateBuffer(commandBuffer.i, dstBuffer.i, dstOffset.i, dataSize.i, *pData)
  Define c.i
  c = avkCmdSlot(commandBuffer)
  If c = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkCmdUpdateBuffer was given a stale VkCommandBuffer (Anvil code -20002, invalid handle); nothing was recorded.")
    ProcedureReturn
  EndIf
  AnvilVkCmdUpdateBuffer(commandBuffer, dstBuffer, dstOffset, dataSize, *pData)
EndProcedure

Procedure vkDestroyEvent(device.i, event.i, *pAllocator)
  Define rc.i
  If avkNoAllocator(*pAllocator, 14) <> #VK_SUCCESS
    ProcedureReturn
  EndIf
  rc = AnvilVkEventDestroy(device, event)
  If rc <> #VK_SUCCESS
    avkFault(rc,"vkDestroyEvent requires a live event on this device with no pending commands.")
  EndIf
EndProcedure

Procedure.i vkGetEventStatus(device.i, event.i)
  If device And avkBatchLostDevice[avkDevSlot(device)]=device : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf
  If avkFlightPoll()<0 : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf
  ProcedureReturn AnvilVkEventState(device, event, 0)
EndProcedure

Procedure.i vkSetEvent(device.i, event.i)
  Define rc.i=AnvilVkEventState(device,event,1)
  If rc=#VK_SUCCESS And avkFlightWaitingForEvents
    If avkFlightPoll()<0 : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf
  EndIf
  ProcedureReturn rc
EndProcedure

Procedure.i vkResetEvent(device.i, event.i)
  ProcedureReturn AnvilVkEventState(device, event, 2)
EndProcedure

; An event's place in the table of an operation, which takes it in when it is new. -1 when the table is full.
Procedure.i avkEventPlace(op.i,handle.i)
  Define i.i
  For i=0 To avkOpEventCount[op]-1
    If avkOpEvent[op*#ANVIL_VK_EVENTS_PER_OP+i]=handle : ProcedureReturn i : EndIf
  Next
  If i=#ANVIL_VK_EVENTS_PER_OP : ProcedureReturn -1 : EndIf
  avkOpEvent[op*#ANVIL_VK_EVENTS_PER_OP+i]=handle : avkOpEventCount[op]=i+1
  ProcedureReturn i
EndProcedure
Procedure.i avkEventOp(c.i,kind.i,stageMask.i)
  Define op.i=avkOpAppend(c,kind)
  If op=0 : avkCbFail(c,#VK_ERROR_OUT_OF_HOST_MEMORY,"The command pool has no room for one more event operation.") : ProcedureReturn 0 : EndIf
  avkOpEventCount[op]=0 : avkOpEventWrites[op]=0 : avkOpEventStage[op]=stageMask
  ProcedureReturn op
EndProcedure
Procedure.i avkRecordEvent(commandBuffer.i,kind.i,stageMask.i,count.i,*events)
  Define c.i=avkCmdSlot(commandBuffer),i.i,slot.i,op.i,place.i,handle.i
  If c=0 : avkFault(#ANVIL_VK_ERR_HANDLE,"An event command requires a live command buffer.") : ProcedureReturn 0 : EndIf
  If avkCmdState[c]<>#ANVIL_VK_CB_RECORDING : avkCbFail(c,#ANVIL_VK_ERR_STATE,"Event commands require a recording command buffer.") : ProcedureReturn 0 : EndIf
  If avkCbRpActive[c] : avkCbFail(c,#ANVIL_VK_ERR_UNSUPPORTED,"Waiting or changing an event within a render pass is unavailable.") : ProcedureReturn 0 : EndIf
  If avkStagesKnown(stageMask)=0 Or (kind<>#ANVIL_VK_OP_EVENT_WAIT And (stageMask & #VK_PIPELINE_STAGE_HOST_BIT))
    avkCbFail(c,#ANVIL_VK_ERR_ARGS,"Invalid pipeline stages for the event command.") : ProcedureReturn 0
  EndIf
  If count<1 Or *events=0 : avkCbFail(c,#ANVIL_VK_ERR_ARGS,"An event command requires at least one event.") : ProcedureReturn 0 : EndIf
  For i=0 To count-1
    slot=avkEventSlot(PeekI(*events+i*8))
    If slot=0 Or avkEventDev[slot]<>avkPoolDev[avkCmdPool[c]] : avkCbFail(c,#ANVIL_VK_ERR_HANDLE,"Invalid event or event owner.") : ProcedureReturn 0 : EndIf
  Next
  If kind=#ANVIL_VK_OP_EVENT_WAIT
    ; Waits one after another come to the same as one for all of them.
    For i=0 To count-1
      handle=PeekI(*events+i*8) : place=-1 : If op : place=avkEventPlace(op,handle) : EndIf
      If place<0
        op=avkEventOp(c,kind,stageMask) : If op=0 : ProcedureReturn 0 : EndIf
        avkEventPlace(op,handle)
      EndIf
    Next
    ProcedureReturn 1
  EndIf
  op=avkCbOpTail[c] : handle=PeekI(*events) : place=-1
  If op
    If (avkOpKind[op]=#ANVIL_VK_OP_EVENT_SET Or avkOpKind[op]=#ANVIL_VK_OP_EVENT_RESET) And avkOpEventStage[op]=stageMask And avkOpEventWrites[op]<#ANVIL_VK_EVENT_WRITES_PER_OP : place=avkEventPlace(op,handle) : EndIf
  EndIf
  If place<0
    op=avkEventOp(c,kind,stageMask) : If op=0 : ProcedureReturn 0 : EndIf
    place=avkEventPlace(op,handle)
  EndIf
  avkOpEventAction[op*#ANVIL_VK_EVENT_WRITES_PER_OP+avkOpEventWrites[op]]=place | (Bool(kind=#ANVIL_VK_OP_EVENT_SET)<<7)
  avkOpEventWrites[op]=avkOpEventWrites[op]+1
  ProcedureReturn 1
EndProcedure

Procedure vkCmdSetEvent(commandBuffer.i,event.i,stageMask.i)
  stageMask = stageMask & $FFFFFFFF
  avkRecordEvent(commandBuffer,#ANVIL_VK_OP_EVENT_SET,stageMask & $FFFFFFFF,1,@event)
EndProcedure

Procedure vkCmdResetEvent(commandBuffer.i,event.i,stageMask.i)
  stageMask = stageMask & $FFFFFFFF
  avkRecordEvent(commandBuffer,#ANVIL_VK_OP_EVENT_RESET,stageMask & $FFFFFFFF,1,@event)
EndProcedure

Procedure vkCmdWaitEvents(commandBuffer.i,eventCount.i,*pEvents,srcStageMask.i,dstStageMask.i,memoryBarrierCount.i,*pMemoryBarriers,bufferMemoryBarrierCount.i,*pBufferMemoryBarriers,imageMemoryBarrierCount.i,*pImageMemoryBarriers.VkImageMemoryBarrier)
  eventCount = eventCount & $FFFFFFFF : srcStageMask = srcStageMask & $FFFFFFFF : dstStageMask = dstStageMask & $FFFFFFFF : memoryBarrierCount = memoryBarrierCount & $FFFFFFFF : bufferMemoryBarrierCount = bufferMemoryBarrierCount & $FFFFFFFF : imageMemoryBarrierCount = imageMemoryBarrierCount & $FFFFFFFF
  Define c.i = avkCmdSlot(commandBuffer)
  CompilerIf #ANVIL_VK_GENERAL = 1
    ; Inside a pass only events of earlier commands are waited for, and those are set.
    If c : If avkCbRpActive[c] : avkGeneralBarrier(commandBuffer,0,0,0,0) : ProcedureReturn : EndIf : EndIf
  CompilerEndIf
  If avkRecordEvent(commandBuffer,#ANVIL_VK_OP_EVENT_WAIT,srcStageMask & $FFFFFFFF,eventCount & $FFFFFFFF,*pEvents)
    vkCmdPipelineBarrier(commandBuffer,srcStageMask,dstStageMask,0,memoryBarrierCount,*pMemoryBarriers,bufferMemoryBarrierCount,*pBufferMemoryBarriers,imageMemoryBarrierCount,*pImageMemoryBarriers)
  EndIf
EndProcedure

Procedure.i vkCreateFence(device.i, *pCreateInfo.VkFenceCreateInfo, *pAllocator, *pFence)
  Define rc.i
  If *pCreateInfo = 0 Or *pFence = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  rc = avkNoAllocator(*pAllocator, 11)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  If *pCreateInfo\sType <> #VK_STRUCTURE_TYPE_FENCE_CREATE_INFO
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateFence was given a VkFenceCreateInfo whose sType is wrong (Anvil code -20001, wrong sType); it must be VK_STRUCTURE_TYPE_FENCE_CREATE_INFO.")
  EndIf
  rc = avkNoPNext(*pCreateInfo\pNext)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  ProcedureReturn AnvilVkFenceCreate(device, *pCreateInfo\flags, *pFence)
EndProcedure

Procedure vkDestroyFence(device.i, fence.i, *pAllocator)
  If avkNoAllocator(*pAllocator, 12) <> #VK_SUCCESS
    ProcedureReturn
  EndIf
  AnvilVkFenceDestroy(device, fence)
EndProcedure

Procedure.i vkResetFences(device.i, fenceCount.i, *pFences)
  fenceCount = fenceCount & $FFFFFFFF
  ProcedureReturn AnvilVkFencesReset(device, fenceCount, *pFences)
EndProcedure

Procedure.i vkGetFenceStatus(device.i, fence.i)
  If device And avkBatchLostDevice[avkDevSlot(device)]=device : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf
  Define pollResult.i
  ; Give the device a chance to report completion first: a caller that
  ; only ever polls must still be able to see a finished submission.
  pollResult = avkFlightPoll()
  If pollResult < 0 : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf
  ProcedureReturn AnvilVkFenceStatus(device, fence)
EndProcedure

Procedure.i vkWaitForFences(device.i, fenceCount.i, *pFences, waitAll.i, timeout.i)
  fenceCount = fenceCount & $FFFFFFFF : waitAll = waitAll & $FFFFFFFF
  ProcedureReturn AnvilVkWaitForFences(device, fenceCount, *pFences, waitAll, timeout)
EndProcedure

Procedure.i avkSubmitGroups(queue.i, submitCount.i, *pSubmits.VkSubmitInfo, fence.i)
  Define q.i=avkQueueSlot(queue),d.i,group.i,i.i,stage.i,allowedStages.i
  Define commands.i,waits.i,signals.i,commandCount.i,opCount.i
  Define *info.VkSubmitInfo, times.AnvilVkTimelinePoints, *values.VkTimelineSemaphoreSubmitInfo, s.i
  Define Dim buffers.i[#ANVIL_VK_MAX_COMMAND_BUFFERS]
  Define Dim ops.AnvilVkSemaphoreOp[#ANVIL_VK_MAX_SEMAPHORE_OPS]
  Define Dim boundaries.AnvilVkSemaphoreBoundary[#ANVIL_VK_MAX_SEMAPHORE_OPS]
  If q=0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  d=avkQueueDev[q]
  If d<1 Or d>#ANVIL_VK_MAX_DEVICES Or avkDevLive[d]=0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  submitCount=submitCount & $FFFFFFFF
  If submitCount And *pSubmits=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  allowedStages = #VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT | #VK_PIPELINE_STAGE_TRANSFER_BIT | #VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT | #VK_PIPELINE_STAGE_ALL_COMMANDS_BIT
  If AnvilVkBackendCanDraw() <> 0
    allowedStages = allowedStages | #VK_PIPELINE_STAGE_VERTEX_INPUT_BIT | #VK_PIPELINE_STAGE_VERTEX_SHADER_BIT | #VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT | #VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT
  EndIf
  If (avkBackendCaps() & #ANVIL_VK_CAP_COMPUTE) <> 0
    allowedStages = allowedStages | #VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT | #VK_PIPELINE_STAGE_DRAW_INDIRECT_BIT
  EndIf
  For group=0 To submitCount-1
    *info=*pSubmits+group*SizeOf(VkSubmitInfo) : *values=avkNext(*info,#VK_STRUCTURE_TYPE_TIMELINE_SEMAPHORE_SUBMIT_INFO)
    If *info\sType<>#VK_STRUCTURE_TYPE_SUBMIT_INFO : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    commands=*info\commandBufferCount & $FFFFFFFF
    waits=*info\waitSemaphoreCount & $FFFFFFFF : signals=*info\signalSemaphoreCount & $FFFFFFFF
    If commands>#ANVIL_VK_MAX_COMMAND_BUFFERS-commandCount Or waits+signals>#ANVIL_VK_MAX_SEMAPHORE_OPS-opCount
      ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY
    EndIf
    If (commands And *info\pCommandBuffers=0) Or (waits And (*info\pWaitSemaphores=0 Or *info\pWaitDstStageMask=0)) Or (signals And *info\pSignalSemaphores=0)
      ProcedureReturn #ANVIL_VK_ERR_ARGS
    EndIf
    For i=0 To waits-1
      stage=PeekL(*info\pWaitDstStageMask+i*4) & $FFFFFFFF
      If stage=0 Or (stage & (~allowedStages)) : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
      s=avkSemaphoreSlot(PeekI(*info\pWaitSemaphores+i*8))
      If s And avkSemTimeline[s]
        If *values=0 Or times\waits=#ANVIL_VK_MAX_TIMELINE_POINTS : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
        times\semaphore[times\waits]=PeekI(*info\pWaitSemaphores+i*8) : times\value[times\waits]=PeekQ(*values\pWaitSemaphoreValues+i*8) : times\waits=times\waits+1 : Continue
      EndIf
      ops[opCount]\semaphore=PeekI(*info\pWaitSemaphores+i*8) : ops[opCount]\operation=#ANVIL_VK_SEM_OP_WAIT
      boundaries[opCount]\command=commandCount : boundaries[opCount]\batchEnd=commandCount+commands
      opCount=opCount+1
    Next
    For i=0 To commands-1
      buffers[commandCount]=PeekI(*info\pCommandBuffers+i*8)
      If buffers[commandCount]=0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
      commandCount=commandCount+1
    Next
    For i=0 To signals-1
      s=avkSemaphoreSlot(PeekI(*info\pSignalSemaphores+i*8))
      If s And avkSemTimeline[s]
        If *values=0 Or times\signals=#ANVIL_VK_MAX_TIMELINE_POINTS : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
        times\semaphore[#ANVIL_VK_MAX_TIMELINE_POINTS+times\signals]=PeekI(*info\pSignalSemaphores+i*8) : times\value[#ANVIL_VK_MAX_TIMELINE_POINTS+times\signals]=PeekQ(*values\pSignalSemaphoreValues+i*8) : times\signals=times\signals+1 : Continue
      EndIf
      ops[opCount]\semaphore=PeekI(*info\pSignalSemaphores+i*8) : ops[opCount]\operation=#ANVIL_VK_SEM_OP_SIGNAL
      boundaries[opCount]\command=commandCount : boundaries[opCount]\batchEnd=commandCount
      opCount=opCount+1
    Next
  Next
  ProcedureReturn avkSubmitTimed(queue,commandCount,@buffers[0],fence,opCount,@ops[0],@boundaries[0],submitCount,@times)
EndProcedure
; With timeline semaphores every group is a submission of its own.
Procedure.i vkQueueSubmit(queue.i, submitCount.i, *pSubmits.VkSubmitInfo, fence.i)
  submitCount = submitCount & $FFFFFFFF
  Define group.i, timed.i, last.i, rc.i
  CompilerIf #ANVIL_VK_GENERAL = 1
    If submitCount > 1 And *pSubmits
      ; Groups go one by one if numbers belong to them or their semaphores are too many for one submission.
      Define ops.i, *one.VkSubmitInfo
      For group = 0 To submitCount - 1
        *one = *pSubmits + group * SizeOf(VkSubmitInfo) : ops = ops + avkU32(@*one\waitSemaphoreCount) + avkU32(@*one\signalSemaphoreCount)
        timed = timed | Bool(avkNext(*one, #VK_STRUCTURE_TYPE_TIMELINE_SEMAPHORE_SUBMIT_INFO))
      Next
      If ops > #ANVIL_VK_MAX_SEMAPHORE_OPS : timed = 1 : EndIf
    EndIf
  CompilerEndIf
  If timed = 0 : ProcedureReturn avkSubmitGroups(queue, submitCount, *pSubmits, fence) : EndIf
  For group = 0 To submitCount - 1
    If group = submitCount - 1 : last = fence : EndIf
    rc = avkSubmitGroups(queue, 1, *pSubmits + group * SizeOf(VkSubmitInfo), last) : If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  Next
  ProcedureReturn #VK_SUCCESS
EndProcedure

; ----------------------------------------------------------------------
;  BUFFERS
; ----------------------------------------------------------------------
Procedure.i vkCreateBuffer(device.i, *pCreateInfo.VkBufferCreateInfo, *pAllocator, *pBuffer)
  Define rc.i
  If *pCreateInfo = 0 Or *pBuffer = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  rc = avkNoAllocator(*pAllocator, 0)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  If *pCreateInfo\sType <> #VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateBuffer was given a VkBufferCreateInfo whose sType is wrong (Anvil code -20001, wrong sType); it must be VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO.")
  EndIf
  If avkNoPNext(*pCreateInfo\pNext) <> #VK_SUCCESS
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateBuffer was given a VkBufferCreateInfo with a pNext chain (Anvil code -20005, no pNext extension is implemented); no buffer was created.")
  EndIf
  If (*pCreateInfo\flags & $FFFFFFFF) <> 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateBuffer was given creation flags (Anvil code -20005, unsupported flags); the sparse binding and residency flags are the only ones core 1.0 defines here and none of them is implemented.")
  EndIf
  ProcedureReturn AnvilVkBufferCreate(device, *pCreateInfo\size, *pCreateInfo\usage & $FFFFFFFF, *pCreateInfo\sharingMode & $FFFFFFFF, *pBuffer)
EndProcedure

Procedure vkDestroyBuffer(device.i, buffer.i, *pAllocator)
  If avkNoAllocator(*pAllocator, 0) <> #VK_SUCCESS
    ProcedureReturn
  EndIf
  AnvilVkBufferDestroy(device, buffer)
EndProcedure

Procedure.i vkCreateBufferView(device.i, *ci.VkBufferViewCreateInfo, *pAllocator, *out)
  Define d.i, b.i, s.i, bytes.i, available.i, texelBytes.i
  If *out = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*out, #VK_NULL_HANDLE)
  If *ci = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If *ci\sType <> #VK_STRUCTURE_TYPE_BUFFER_VIEW_CREATE_INFO : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If avkNoAllocator(*pAllocator, 0) <> #VK_SUCCESS Or avkNoPNext(*ci\pNext) <> #VK_SUCCESS Or *ci\flags <> 0
    ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED
  EndIf
  d = avkDevSlot(device)
  b = avkBufSlot(*ci\buffer)
  If d = 0 Or b = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkBufDev[b] <> d : ProcedureReturn #ANVIL_VK_ERR_OWNER : EndIf
  If avkBufBound[b] = 0 : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
  If (avkBufUsage[b] & (#VK_BUFFER_USAGE_UNIFORM_TEXEL_BUFFER_BIT | #VK_BUFFER_USAGE_STORAGE_TEXEL_BUFFER_BIT)) = 0
    ProcedureReturn #ANVIL_VK_ERR_ARGS
  EndIf
  CompilerIf #ANVIL_VK_GENERAL = 1
    texelBytes = avkTexelViewBytes(avkU32(@*ci\format)) : If texelBytes = 0 : ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED : EndIf
  CompilerElse
  Select *ci\format
    Case #VK_FORMAT_R8_UNORM : texelBytes = 1
    Case #VK_FORMAT_R8G8_UNORM : texelBytes = 2
    Case #VK_FORMAT_R8G8B8A8_UNORM, #VK_FORMAT_A8B8G8R8_UNORM_PACK32, #VK_FORMAT_R32_SFLOAT, #VK_FORMAT_R32_SINT, #VK_FORMAT_R32_UINT : texelBytes = 4
    Case #VK_FORMAT_B8G8R8A8_UNORM
      If avkBufUsage[b] & #VK_BUFFER_USAGE_STORAGE_TEXEL_BUFFER_BIT : ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED : EndIf
      texelBytes = 4
    Default
      texelBytes = avkUniformTexelBytes(*ci\format)
      If texelBytes = 0 Or avkNativeTiledSamplingAvailable() = 0 Or (avkBufUsage[b] & #VK_BUFFER_USAGE_STORAGE_TEXEL_BUFFER_BIT) : ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED : EndIf
  EndSelect
  CompilerEndIf
  If *ci\offset < 0 Or *ci\offset >= avkBufSize[b] Or *ci\offset % #ANVIL_VK_TEXEL_BUFFER_ALIGNMENT <> 0
    ProcedureReturn #ANVIL_VK_ERR_ARGS
  EndIf
  available = avkBufSize[b] - *ci\offset
  bytes = *ci\range
  If bytes = #VK_WHOLE_SIZE
    bytes = available - (available % texelBytes)
  ElseIf bytes <= 0 Or bytes > available Or bytes % texelBytes <> 0
    ProcedureReturn #ANVIL_VK_ERR_ARGS
  EndIf
  If bytes / texelBytes > #ANVIL_VK_MAX_TEXEL_BUFFER_ELEMENTS : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  s = avkPlace(7, @avkBufferViews[0]\device, SizeOf(AnvilVkBufferView), #ANVIL_VK_MAX_BUFFER_VIEWS)
    If s <= #ANVIL_VK_MAX_BUFFER_VIEWS
      avkBufferViews[s]\generation = avkNextGen(avkBufferViews[s]\generation)
      avkBufferViews[s]\device = device
      avkBufferViews[s]\buffer = *ci\buffer
      avkBufferViews[s]\format = *ci\format
      avkBufferViews[s]\offset = *ci\offset
      avkBufferViews[s]\bytes = bytes
      PokeI(*out, avkToken(#ANVIL_VK_TYPE_BUFFER_VIEW, s, avkBufferViews[s]\generation))
      ProcedureReturn #VK_SUCCESS
    EndIf
  ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS
EndProcedure

Procedure vkDestroyBufferView(device.i, view.i, *pAllocator)
  Define s.i
  If view = #VK_NULL_HANDLE Or avkNoAllocator(*pAllocator, 0) <> #VK_SUCCESS : ProcedureReturn : EndIf
  s = avkBufferViewSlot(view)
  If s = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkDestroyBufferView requires a live buffer view.")
    ProcedureReturn
  EndIf
  If avkBufferViews[s]\device <> device
    avkFault(#ANVIL_VK_ERR_OWNER, "vkDestroyBufferView requires the device that created the view.")
    ProcedureReturn
  EndIf
  avkBufferViews[s]\device = 0
EndProcedure

Procedure vkGetBufferMemoryRequirements(device.i, buffer.i, *pMemoryRequirements.VkMemoryRequirements)
  If *pMemoryRequirements = 0
    ProcedureReturn
  EndIf
  *pMemoryRequirements\size = avkBufferMemoryBytes(avkBufSlot(buffer))
  *pMemoryRequirements\alignment = AnvilVkBufferAlignment(buffer)
  *pMemoryRequirements\memoryTypeBits = avkResourceMemoryTypeBits(0)
EndProcedure

Procedure.i vkBindBufferMemory(device.i, buffer.i, memory.i, memoryOffset.i)
  ProcedureReturn AnvilVkBufferBindMemory(device, buffer, memory, memoryOffset)
EndProcedure

; ----------------------------------------------------------------------
;  SHADER MODULES
; ----------------------------------------------------------------------
Procedure.i vkCreateShaderModule(device.i, *pCreateInfo.VkShaderModuleCreateInfo, *pAllocator, *pShaderModule)
  Define rc.i
  If *pCreateInfo = 0 Or *pShaderModule = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  rc = avkNoAllocator(*pAllocator, 0)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  If *pCreateInfo\sType <> #VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateShaderModule was given a VkShaderModuleCreateInfo whose sType is wrong (Anvil code -20001, wrong sType); it must be VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO.")
  EndIf
  If avkNoPNext(*pCreateInfo\pNext) <> #VK_SUCCESS
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateShaderModule was given a VkShaderModuleCreateInfo with a pNext chain (Anvil code -20005, no pNext extension is implemented); no shader module was created.")
  EndIf
  If (*pCreateInfo\flags & $FFFFFFFF) <> 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateShaderModule was given creation flags (Anvil code -20005, unsupported flags); VkShaderModuleCreateFlags is reserved in core 1.0 and must be zero.")
  EndIf
  ProcedureReturn AnvilVkShaderModuleCreate(device, *pCreateInfo\pCode, *pCreateInfo\codeSize, *pShaderModule)
EndProcedure

Procedure vkDestroyShaderModule(device.i, shaderModule.i, *pAllocator)
  If avkNoAllocator(*pAllocator, 0) <> #VK_SUCCESS
    ProcedureReturn
  EndIf
  AnvilVkShaderModuleDestroy(device, shaderModule)
EndProcedure

; ----------------------------------------------------------------------
;  DESCRIPTOR SET LAYOUTS, POOLS AND SETS
; ----------------------------------------------------------------------
Procedure.i vkCreateDescriptorSetLayout(device.i, *pCreateInfo.VkDescriptorSetLayoutCreateInfo, *pAllocator, *pSetLayout)
  Define rc.i
  If *pSetLayout = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*pSetLayout, #VK_NULL_HANDLE)
  If *pCreateInfo = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  rc = avkNoAllocator(*pAllocator, 0)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  ProcedureReturn AnvilVkDescriptorSetLayoutCreate(device, *pCreateInfo, *pSetLayout)
EndProcedure

Procedure vkDestroyDescriptorSetLayout(device.i, descriptorSetLayout.i, *pAllocator)
  If avkNoAllocator(*pAllocator, 0) <> #VK_SUCCESS
    ProcedureReturn
  EndIf
  AnvilVkDescriptorSetLayoutDestroy(device, descriptorSetLayout)
EndProcedure

Procedure.i vkCreateDescriptorPool(device.i, *pCreateInfo.VkDescriptorPoolCreateInfo, *pAllocator, *pDescriptorPool)
  Define rc.i
  If *pDescriptorPool = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*pDescriptorPool, #VK_NULL_HANDLE)
  If *pCreateInfo = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  rc = avkNoAllocator(*pAllocator, 0)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  ProcedureReturn AnvilVkDescriptorPoolCreate(device, *pCreateInfo, *pDescriptorPool)
EndProcedure

Procedure vkDestroyDescriptorPool(device.i, descriptorPool.i, *pAllocator)
  If avkNoAllocator(*pAllocator, 0) <> #VK_SUCCESS
    ProcedureReturn
  EndIf
  AnvilVkDescriptorPoolDestroy(device, descriptorPool)
EndProcedure

Procedure.i vkCreateSampler(device.i, *pCreateInfo.VkSamplerCreateInfo, *pAllocator, *pSampler)
  Define rc.i
  If *pSampler = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*pSampler, #VK_NULL_HANDLE)
  If *pCreateInfo = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  rc = avkNoAllocator(*pAllocator, 0)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  ProcedureReturn AnvilVkSamplerCreate(device, *pCreateInfo, *pSampler)
EndProcedure

Procedure vkDestroySampler(device.i, sampler.i, *pAllocator)
  If avkNoAllocator(*pAllocator, 0) <> #VK_SUCCESS
    ProcedureReturn
  EndIf
  AnvilVkSamplerDestroy(device, sampler)
EndProcedure

Procedure.i vkResetDescriptorPool(device.i, descriptorPool.i, flags.i)
  flags = flags & $FFFFFFFF
  If flags <> 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkResetDescriptorPool was given flags (Anvil code -20001, invalid argument); VkDescriptorPoolResetFlags is reserved and must be zero.")
  EndIf
  ProcedureReturn AnvilVkDescriptorPoolReset(device, descriptorPool)
EndProcedure

Procedure.i vkAllocateDescriptorSets(device.i, *pAllocateInfo.VkDescriptorSetAllocateInfo, *pDescriptorSets)
  If *pAllocateInfo = 0 Or *pDescriptorSets = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  ProcedureReturn AnvilVkDescriptorSetsAllocate(device, *pAllocateInfo, *pDescriptorSets)
EndProcedure

Procedure.i vkFreeDescriptorSets(device.i, descriptorPool.i, descriptorSetCount.i, *pDescriptorSets)
  descriptorSetCount = descriptorSetCount & $FFFFFFFF
  ProcedureReturn AnvilVkDescriptorSetsFree(device, descriptorPool, descriptorSetCount, *pDescriptorSets)
EndProcedure

Procedure vkUpdateDescriptorSets(device.i, descriptorWriteCount.i, *pDescriptorWrites.VkWriteDescriptorSet, descriptorCopyCount.i, *pDescriptorCopies)
  descriptorWriteCount = descriptorWriteCount & $FFFFFFFF : descriptorCopyCount = descriptorCopyCount & $FFFFFFFF
  AnvilVkDescriptorSetsUpdate(device, descriptorWriteCount, *pDescriptorWrites, descriptorCopyCount, *pDescriptorCopies)
EndProcedure

Procedure vkCmdBindDescriptorSets(commandBuffer.i, pipelineBindPoint.i, layout.i, firstSet.i, descriptorSetCount.i, *pDescriptorSets, dynamicOffsetCount.i, *pDynamicOffsets)
  pipelineBindPoint = pipelineBindPoint & $FFFFFFFF : firstSet = firstSet & $FFFFFFFF : descriptorSetCount = descriptorSetCount & $FFFFFFFF : dynamicOffsetCount = dynamicOffsetCount & $FFFFFFFF
  If *pDescriptorSets = 0
    avkFault(#ANVIL_VK_ERR_ARGS, "vkCmdBindDescriptorSets was given a null pDescriptorSets (Anvil code -20001, invalid argument); nothing was recorded.")
    ProcedureReturn
  EndIf
  avkCmdBindSets(commandBuffer, pipelineBindPoint, layout, firstSet & $FFFFFFFF, descriptorSetCount & $FFFFFFFF, *pDescriptorSets, dynamicOffsetCount & $FFFFFFFF, *pDynamicOffsets)
EndProcedure

; ----------------------------------------------------------------------
;  PIPELINE LAYOUT, RENDER PASS, IMAGE VIEW, FRAMEBUFFER
; ----------------------------------------------------------------------
Procedure.i vkCreatePipelineLayout(device.i, *pCreateInfo.VkPipelineLayoutCreateInfo, *pAllocator, *pPipelineLayout)
  Define rc.i
  If *pPipelineLayout = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*pPipelineLayout, #VK_NULL_HANDLE)
  If *pCreateInfo = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  rc = avkNoAllocator(*pAllocator, 0)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  If *pCreateInfo\sType <> #VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreatePipelineLayout was given a VkPipelineLayoutCreateInfo whose sType is wrong (Anvil code -20001, wrong sType); it must be VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO.")
  EndIf
  If avkNoPNext(*pCreateInfo\pNext) <> #VK_SUCCESS
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreatePipelineLayout was given a VkPipelineLayoutCreateInfo with a pNext chain (Anvil code -20005, no pNext extension is implemented); no layout was created.")
  EndIf
  If (*pCreateInfo\flags & $FFFFFFFF) <> 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreatePipelineLayout was given nonzero creation flags (Anvil code -20005, unsupported flags); no pipeline layout was created.")
  EndIf
  ProcedureReturn AnvilVkPipelineLayoutCreate(device, *pCreateInfo\setLayoutCount & $FFFFFFFF, *pCreateInfo\pSetLayouts, *pCreateInfo\pushConstantRangeCount & $FFFFFFFF, *pCreateInfo\pPushConstantRanges, *pPipelineLayout)
EndProcedure

Procedure vkDestroyPipelineLayout(device.i, pipelineLayout.i, *pAllocator)
  If avkNoAllocator(*pAllocator, 0) <> #VK_SUCCESS
    ProcedureReturn
  EndIf
  AnvilVkPipelineLayoutDestroy(device, pipelineLayout)
EndProcedure

CompilerIf #ANVIL_VK_GENERAL = 0
  Procedure.i avkSubpassReferenceMatch(*a.VkAttachmentReference,*b.VkAttachmentReference)
    If *a
      If avkU32(*a)=$FFFFFFFF : *a=0 : EndIf
    EndIf
    If *b
      If avkU32(*b)=$FFFFFFFF : *b=0 : EndIf
    EndIf
    If *a=0 Or *b=0 : ProcedureReturn Bool(*a=*b) : EndIf
    ProcedureReturn Bool(*a\attachment=*b\attachment And *a\layout=*b\layout)
  EndProcedure

  Procedure.i avkSubpassTargetsMatch(*first.VkSubpassDescription,*sub.VkSubpassDescription)
    If *sub\pipelineBindPoint<>#VK_PIPELINE_BIND_POINT_GRAPHICS Or *sub\flags<>*first\flags : ProcedureReturn 0 : EndIf
    If *sub\inputAttachmentCount Or *sub\preserveAttachmentCount Or *sub\colorAttachmentCount<>*first\colorAttachmentCount : ProcedureReturn 0 : EndIf
    If *sub\colorAttachmentCount
      If *sub\colorAttachmentCount<>1 Or avkSubpassReferenceMatch(*first\pColorAttachments,*sub\pColorAttachments)=0 : ProcedureReturn 0 : EndIf
      If avkSubpassReferenceMatch(*sub\pResolveAttachments,0)=0 : ProcedureReturn 0 : EndIf
    EndIf
    ProcedureReturn avkSubpassReferenceMatch(*first\pDepthStencilAttachment,*sub\pDepthStencilAttachment)
  EndProcedure

  Procedure.i avkTileDependencyScope(stages.i,access.i)
    Define tileStages.i=#VK_PIPELINE_STAGE_EARLY_FRAGMENT_TESTS_BIT | #VK_PIPELINE_STAGE_LATE_FRAGMENT_TESTS_BIT | #VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT
    If stages=0 Or (stages & (~tileStages)) : ProcedureReturn 0 : EndIf
    ProcedureReturn avkStageAccessKnown(stages,access)
  EndProcedure
CompilerEndIf

Procedure.i vkCreateRenderPass(device.i, *pCreateInfo.VkRenderPassCreateInfo, *pAllocator, *pRenderPass)
  Define rc.i
  If *pCreateInfo = 0 Or *pRenderPass = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  rc = avkNoAllocator(*pAllocator, 0)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  If *pCreateInfo\sType <> #VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateRenderPass was given a VkRenderPassCreateInfo whose sType is wrong (Anvil code -20001, wrong sType); it must be VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO.")
  EndIf
  If avkNoPNext(*pCreateInfo\pNext) <> #VK_SUCCESS
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateRenderPass was given a VkRenderPassCreateInfo with a pNext chain (Anvil code -20005, no pNext extension is implemented); no render pass was created.")
  EndIf
  CompilerIf #ANVIL_VK_GENERAL = 1
    ProcedureReturn avkGeneralPassCreate(device, *pCreateInfo, *pRenderPass)
  CompilerElse
    PokeI(*pRenderPass,0)
    Define count.i=avkU32(@*pCreateInfo\subpassCount),deps.i=avkU32(@*pCreateInfo\dependencyCount)
    Define *first.VkSubpassDescription=*pCreateInfo\pSubpasses,*sub.VkSubpassDescription,*dep.VkSubpassDependency
    Define i.i,rp.i,source.i,destination.i
    If count=0 Or *first=0 Or (deps And *pCreateInfo\pDependencies=0) : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    If *pCreateInfo\flags : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
    If deps>#ANVIL_VK_MAX_SUBPASS_DEPENDENCIES : ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY : EndIf
    ; The Pi 4 can keep these attachments in one tile job throughout the pass.
    If count>1 And *first\colorAttachmentCount
      If avkSubpassReferenceMatch(*first\pResolveAttachments,0)=0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
    EndIf
    For i=1 To count-1
      *sub=*first+i*SizeOf(VkSubpassDescription)
      If avkSubpassTargetsMatch(*first,*sub)=0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
    Next
    For i=0 To deps-1
      *dep=*pCreateInfo\pDependencies+i*SizeOf(VkSubpassDependency)
      source=avkU32(@*dep\srcSubpass) : destination=avkU32(@*dep\dstSubpass)
      If source>=count Or destination>=count Or source>=destination : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
      If *dep\dependencyFlags<>#VK_DEPENDENCY_BY_REGION_BIT : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
      If avkTileDependencyScope(*dep\srcStageMask,*dep\srcAccessMask)=0 Or avkTileDependencyScope(*dep\dstStageMask,*dep\dstAccessMask)=0
        ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT
      EndIf
    Next
    If *pCreateInfo\attachmentCount=0
      rc=avkAttachmentlessRenderPassCreate(device,*first,*pRenderPass)
    ElseIf avkU32(@*first\colorAttachmentCount)>1
      rc=avkRenderPassCreateColorTargets(device,avkU32(@*pCreateInfo\attachmentCount),*pCreateInfo\pAttachments,*first,*pRenderPass)
    ElseIf *pCreateInfo\attachmentCount=1 And *first\colorAttachmentCount=0
      rc=avkDepthOnlyRenderPassCreate(device,*pCreateInfo\pAttachments,*first,*pRenderPass)
    Else
      rc=avkRenderPassCreateAttachments(device,avkU32(@*pCreateInfo\attachmentCount),*pCreateInfo\pAttachments,*first,*pRenderPass)
    EndIf
    If rc=#VK_SUCCESS
      rp=avkRpSlot(PeekI(*pRenderPass))
      avkRpSignature[rp]\subpassCount=count : avkRpSignature[rp]\dependencyCount=deps
      avkCopyRecordedData(@avkRpSignature[rp]\dependencies[0],*pCreateInfo\pDependencies,deps*SizeOf(VkSubpassDependency))
    EndIf
    ProcedureReturn rc
  CompilerEndIf
EndProcedure

Procedure vkDestroyRenderPass(device.i, renderPass.i, *pAllocator)
  CompilerIf #ANVIL_VK_GENERAL = 1
    avkGeneralPassDestroy(device, renderPass)
  CompilerElse
    If avkNoAllocator(*pAllocator, 0) <> #VK_SUCCESS
      ProcedureReturn
    EndIf
    AnvilVkRenderPassDestroy(device, renderPass)
  CompilerEndIf
EndProcedure

Procedure vkCmdResolveImage(commandBuffer.i,srcImage.i,srcImageLayout.i,dstImage.i,dstImageLayout.i,regionCount.i,*pRegions.VkImageResolve)
  srcImageLayout = srcImageLayout & $FFFFFFFF : dstImageLayout = dstImageLayout & $FFFFFFFF : regionCount = regionCount & $FFFFFFFF
  CompilerIf #ANVIL_VK_GENERAL = 1
    Define c.i = avkRecording(commandBuffer, 0)
    If c : avkGeneralBlit(c, srcImage, dstImage, regionCount, *pRegions, 0, 1) : EndIf
  CompilerElse
    avkRecordColorTransfer(commandBuffer,srcImage,srcImageLayout,dstImage,dstImageLayout,regionCount,*pRegions,1)
  CompilerEndIf
EndProcedure

Procedure vkCmdBlitImage(commandBuffer.i,srcImage.i,srcImageLayout.i,dstImage.i,dstImageLayout.i,regionCount.i,*pRegions.VkImageBlit,filter.i)
  srcImageLayout = srcImageLayout & $FFFFFFFF : dstImageLayout = dstImageLayout & $FFFFFFFF : regionCount = regionCount & $FFFFFFFF : filter = filter & $FFFFFFFF
  CompilerIf #ANVIL_VK_GENERAL = 1
    Define c.i = avkRecording(commandBuffer, 0)
    If c : avkGeneralBlit(c, srcImage, dstImage, regionCount, *pRegions, filter, 0) : EndIf
  CompilerElse
    AnvilVkCmdBlitImage(commandBuffer,srcImage,srcImageLayout,dstImage,dstImageLayout,regionCount,*pRegions,filter)
  CompilerEndIf
EndProcedure

CompilerIf #ANVIL_VK_GENERAL = 0
  Procedure.i avkUseOptimalImageRegions(src.i,dst.i,regionCount.i,*first.VkImageCopy)
    If avkSingleSampleColorWord(src)=0 Or avkSingleSampleColorWord(dst)=0 Or avkNativeTiledSamplingAvailable()=0 : ProcedureReturn 0 : EndIf
    If avkImgType[src]<>#VK_IMAGE_TYPE_2D Or avkImgType[dst]<>#VK_IMAGE_TYPE_2D : ProcedureReturn 0 : EndIf
    Define srcOptimal.i=Bool(avkImageStorageTiling(src)=#VK_IMAGE_TILING_OPTIMAL)
    Define dstOptimal.i=Bool(avkImageStorageTiling(dst)=#VK_IMAGE_TILING_OPTIMAL)
    If (srcOptimal | dstOptimal)=0 : ProcedureReturn 0 : EndIf

    ; The whole-image hardware paths require a single compatible surface pair.
    If regionCount>1 Or src=dst Or avkImgLevels[src]>1 Or avkImgLevels[dst]>1 Or avkImgLayers[src]>1 Or avkImgLayers[dst]>1 : ProcedureReturn 1 : EndIf
    If avkImgFormat[src]<>avkImgFormat[dst] Or avkImgW[src]<>avkImgW[dst] Or avkImgH[src]<>avkImgH[dst] : ProcedureReturn 1 : EndIf
    If *first\srcOffset\x Or *first\srcOffset\y Or *first\dstOffset\x Or *first\dstOffset\y Or *first\extent\width<>avkImgW[src] Or *first\extent\height<>avkImgH[src] : ProcedureReturn 1 : EndIf
    ProcedureReturn Bool(srcOptimal<>dstOptimal And (avkBackendCaps() & #ANVIL_VK_CAP_LINEAR_TRANSFER)=0)
  EndProcedure
CompilerEndIf

Procedure vkCmdCopyImage(commandBuffer.i, srcImage.i, srcImageLayout.i, dstImage.i, dstImageLayout.i, regionCount.i, *pRegions.VkImageCopy)
  srcImageLayout = srcImageLayout & $FFFFFFFF : dstImageLayout = dstImageLayout & $FFFFFFFF : regionCount = regionCount & $FFFFFFFF
  Define c.i
  c = avkCmdSlot(commandBuffer)
  If c = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkCmdCopyImage was given a stale command buffer (Anvil code -20002); nothing was recorded.")
    ProcedureReturn
  EndIf
  CompilerIf #ANVIL_VK_GENERAL = 1
    avkGeneralImageCopy(c, srcImage, srcImageLayout, dstImage, dstImageLayout, regionCount, *pRegions)
  CompilerElse
    If regionCount < 1 Or regionCount > #ANVIL_VK_MAX_OPS Or *pRegions = 0
      avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyImage requires a bounded non-null region array (Anvil code -20001); no partial array was copied.")
      ProcedureReturn
    EndIf
    If avkCmdState[c]=#ANVIL_VK_CB_RECORDING And avkCbRpActive[c]=0 And avkUseOptimalImageRegions(avkImgSlot(srcImage),avkImgSlot(dstImage),regionCount,*pRegions)
      avkRecordMipTransfer(c,#ANVIL_VK_MIP_IMAGE_COPY,srcImage,srcImageLayout,dstImage,dstImageLayout,0,regionCount,*pRegions)
      ProcedureReturn
    EndIf
    AnvilVkCmdCopyImage(commandBuffer, srcImage, srcImageLayout, dstImage, dstImageLayout, regionCount, *pRegions)
  CompilerEndIf
EndProcedure

Procedure vkCmdCopyImageToBuffer(commandBuffer.i, srcImage.i, srcImageLayout.i, dstBuffer.i, regionCount.i, *pRegions.VkBufferImageCopy)
  srcImageLayout = srcImageLayout & $FFFFFFFF : regionCount = regionCount & $FFFFFFFF
  Define c.i
  c = avkCmdSlot(commandBuffer)
  If c = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkCmdCopyImageToBuffer was given a stale command buffer (Anvil code -20002); nothing was recorded.")
    ProcedureReturn
  EndIf
  CompilerIf #ANVIL_VK_GENERAL = 1
    avkGeneralBufferCopy(c, dstBuffer, srcImage, srcImageLayout, regionCount, *pRegions, 0)
  CompilerElse
    If regionCount < 1 Or regionCount > #ANVIL_VK_MAX_OPS Or *pRegions = 0
      avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyImageToBuffer requires a bounded non-null region array (Anvil code -20001); no partial array was copied.")
      ProcedureReturn
    EndIf
    Define imageSlot.i=avkImgSlot(srcImage)
    If avkCmdState[c]=#ANVIL_VK_CB_RECORDING And avkCbRpActive[c]=0 And avkUseOptimalBufferRegions(imageSlot,regionCount,*pRegions,0)
      avkRecordMipTransfer(c,#ANVIL_VK_MIP_READBACK,srcImage,srcImageLayout,0,0,dstBuffer,regionCount,*pRegions)
      ProcedureReturn
    EndIf
    ; The tiled transfer recorder owns texel and block layer strides.
    If avkImgLayers[imageSlot]>1 And avkTiledTransferBytes(avkImgFormat[imageSlot])=0
      avkRecordLayerBufferTransfer(commandBuffer,srcImage,srcImageLayout,dstBuffer,regionCount,*pRegions,0) : ProcedureReturn
    EndIf
    AnvilVkCmdCopyImageToBuffer(commandBuffer, srcImage, srcImageLayout, dstBuffer, regionCount, *pRegions)
  CompilerEndIf
EndProcedure

; The portable recorder folds an early whole clear into the load operation or
; appends an ordered rectangle clear when the backend advertises that path.
Procedure vkCmdClearAttachments(commandBuffer.i, attachmentCount.i, *pAttachments.VkClearAttachment, rectCount.i, *pRects.VkClearRect)
  attachmentCount = attachmentCount & $FFFFFFFF : rectCount = rectCount & $FFFFFFFF
  Define c.i, a.i, i.i
  c = avkCmdSlot(commandBuffer)
  If c = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkCmdClearAttachments was given a stale VkCommandBuffer (Anvil code -20002, invalid handle); nothing was recorded.")
    ProcedureReturn
  EndIf
  If attachmentCount < 1 Or attachmentCount > $FFFFFFFF Or *pAttachments = 0 Or rectCount < 1 Or rectCount > $FFFFFFFF Or *pRects = 0
    avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdClearAttachments requires nonempty attachment and rectangle arrays.")
    ProcedureReturn
  EndIf
  CompilerIf #ANVIL_VK_GENERAL = 1
    avkGeneralClearAttachments(commandBuffer, attachmentCount, *pAttachments, rectCount, *pRects)
  CompilerElse
    For a=0 To attachmentCount-1
      For i=0 To rectCount-1
        AnvilVkCmdClearAttachments(commandBuffer, *pAttachments + a*SizeOf(VkClearAttachment), *pRects + i*SizeOf(VkClearRect))
        If avkCmdState[c] <> #ANVIL_VK_CB_RECORDING : ProcedureReturn : EndIf
      Next
    Next
  CompilerEndIf
EndProcedure

; The granularity is a performance hint for the render-pass configuration.
; The accepted configuration is one 32-bpp colour target without MSAA.
Procedure vkGetRenderAreaGranularity(device.i, renderPass.i, *pGranularity.VkExtent2D)
  Define d.i
  Define rp.i
  If *pGranularity = 0
    avkFault(#ANVIL_VK_ERR_ARGS, "vkGetRenderAreaGranularity needs a writable VkExtent2D output (Anvil code -20001, null pGranularity).")
    ProcedureReturn
  EndIf
  CompilerIf #ANVIL_VK_GENERAL = 1
    If avkPassOf(renderPass) : avkBackendRenderAreaGranularity(*pGranularity) : EndIf
  CompilerElse
    d = avkDevSlot(device)
    rp = avkRpSlot(renderPass)
    If d = 0 Or rp = 0
      avkFault(#ANVIL_VK_ERR_HANDLE, "vkGetRenderAreaGranularity was given a stale device or render pass (Anvil code -20002); the output was left untouched.")
      ProcedureReturn
    EndIf
    If avkRpDev[rp] <> d
      avkFault(#ANVIL_VK_ERR_OWNER, "vkGetRenderAreaGranularity was given a render pass from another VkDevice (Anvil code -20003); the output was left untouched.")
      ProcedureReturn
    EndIf
    avkBackendRenderAreaGranularity(*pGranularity)
  CompilerEndIf
EndProcedure

Procedure.i vkCreateImageView(device.i, *pCreateInfo.VkImageViewCreateInfo, *pAllocator, *pView)
  Define rc.i
  If *pCreateInfo = 0 Or *pView = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  rc = avkNoAllocator(*pAllocator, 0)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  If *pCreateInfo\sType <> #VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateImageView was given a VkImageViewCreateInfo whose sType is wrong (Anvil code -20001, wrong sType); it must be VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO.")
  EndIf
  If avkNoPNext(*pCreateInfo\pNext) <> #VK_SUCCESS
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateImageView was given a VkImageViewCreateInfo with a pNext chain (Anvil code -20005, no pNext extension is implemented); no view was created.")
  EndIf
  Define swizzle.i = avkViewSwizzle(@*pCreateInfo\components)
  If swizzle < 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "An image view was given a component mapping outside VkComponentSwizzle.") : EndIf
  If swizzle And #ANVIL_VK_GENERAL = 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED,"Image views currently require an identity component mapping.") : EndIf
  Define aspects.i=*pCreateInfo\subresourceRange\aspectMask & $FFFFFFFF
  If aspects=0 Or (aspects & (~avkImageAspect(*pCreateInfo\format)))
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateImageView was given a subresource aspect inconsistent with the view format (Anvil code -20001).")
  EndIf
  Define layer.i=*pCreateInfo\subresourceRange\baseArrayLayer & $FFFFFFFF
  Define layers.i=*pCreateInfo\subresourceRange\layerCount & $FFFFFFFF
  Define img.i=avkImgSlot(*pCreateInfo\image), baseMip.i=avkU32(@*pCreateInfo\subresourceRange\baseMipLevel)
  Define levels.i=avkU32(@*pCreateInfo\subresourceRange\levelCount)
  If layers=#VK_REMAINING_ARRAY_LAYERS : layers=avkImgLayers[img]-layer : If avkImgType[img]=#VK_IMAGE_TYPE_3D And *pCreateInfo\viewType<>#VK_IMAGE_VIEW_TYPE_3D : layers=avkMipDimension(avkImgD[img],baseMip)-layer : EndIf : EndIf
  If levels=#VK_REMAINING_MIP_LEVELS : levels=avkImgLevels[img]-baseMip : EndIf
  rc = avkCreateLayerView(device,*pCreateInfo\image,*pCreateInfo\viewType & $FFFFFFFF,*pCreateInfo\format & $FFFFFFFF,*pView,layer,layers,baseMip,levels)
  If rc = #VK_SUCCESS : avkIvSwizzle[avkIvSlot(PeekI(*pView))] = swizzle : avkIvAspect[avkIvSlot(PeekI(*pView))] = aspects : EndIf
  ProcedureReturn rc
EndProcedure

Procedure vkDestroyImageView(device.i, imageView.i, *pAllocator)
  If avkNoAllocator(*pAllocator, 0) <> #VK_SUCCESS
    ProcedureReturn
  EndIf
  AnvilVkImageViewDestroy(device, imageView)
EndProcedure

Procedure.i vkCreateFramebuffer(device.i, *pCreateInfo.VkFramebufferCreateInfo, *pAllocator, *pFramebuffer)
  Define rc.i
  If *pCreateInfo = 0 Or *pFramebuffer = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  rc = avkNoAllocator(*pAllocator, 0)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  If *pCreateInfo\sType <> #VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateFramebuffer was given a VkFramebufferCreateInfo whose sType is wrong (Anvil code -20001, wrong sType); it must be VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO.")
  EndIf
  If avkNoPNext(*pCreateInfo\pNext) <> #VK_SUCCESS
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateFramebuffer was given a VkFramebufferCreateInfo with a pNext chain (Anvil code -20005, no pNext extension is implemented); no framebuffer was created.")
  EndIf
  CompilerIf #ANVIL_VK_GENERAL = 1
    ProcedureReturn avkGeneralFrameCreate(device, *pCreateInfo, *pFramebuffer)
  CompilerElse
    Define rp.i=avkRpSlot(*pCreateInfo\renderPass), count.i=avkU32(@*pCreateInfo\attachmentCount), color.i, depth.i, resolve.i
    If rp=0 Or (count And *pCreateInfo\pAttachments=0) : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    If avkRpSignature[rp]\colorTargetCount>1
      ProcedureReturn avkFramebufferCreateColorViews(device,*pCreateInfo\renderPass,count,*pCreateInfo\pAttachments,*pCreateInfo\width & $FFFFFFFF,*pCreateInfo\height & $FFFFFFFF,*pCreateInfo\layers & $FFFFFFFF,*pFramebuffer)
    EndIf
    If avkRpColors[rp]\targets[0]\attachment<0
      If count<>Bool(avkRpSignature[rp]\depthFormat) : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
      If count : depth=PeekI(*pCreateInfo\pAttachments) : EndIf
      ProcedureReturn avkPrivateColorFramebufferCreate(device,*pCreateInfo\renderPass,depth,*pCreateInfo\width & $FFFFFFFF,*pCreateInfo\height & $FFFFFFFF,*pCreateInfo\layers & $FFFFFFFF,*pFramebuffer)
    EndIf
    If count<>1+Bool(avkRpSignature[rp]\depthFormat<>0)+Bool(avkRpColors[rp]\targets[0]\resolveAttachment>=0) : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    color=PeekI(*pCreateInfo\pAttachments+avkRpColors[rp]\targets[0]\attachment*SizeOf(.i))
    If avkRpSignature[rp]\depthFormat : depth=PeekI(*pCreateInfo\pAttachments+avkRpDepthIndex[rp]*SizeOf(.i)) : EndIf
    If avkRpColors[rp]\targets[0]\resolveAttachment>=0 : resolve=PeekI(*pCreateInfo\pAttachments+avkRpColors[rp]\targets[0]\resolveAttachment*SizeOf(.i)) : EndIf
    ProcedureReturn avkFramebufferCreateViews(device,*pCreateInfo\renderPass,color,depth,resolve,*pCreateInfo\width & $FFFFFFFF,*pCreateInfo\height & $FFFFFFFF,*pCreateInfo\layers & $FFFFFFFF,*pFramebuffer)
  CompilerEndIf
EndProcedure

Procedure vkDestroyFramebuffer(device.i, framebuffer.i, *pAllocator)
  CompilerIf #ANVIL_VK_GENERAL = 1
    avkGeneralFrameDestroy(device, framebuffer)
  CompilerElse
    If avkNoAllocator(*pAllocator, 0) <> #VK_SUCCESS
      ProcedureReturn
    EndIf
    AnvilVkFramebufferDestroy(device, framebuffer)
  CompilerEndIf
EndProcedure

; ----------------------------------------------------------------------
;  THE GRAPHICS PIPELINE
;
;  Every element is attempted independently. A failed element remains null;
;  successful handles remain caller-owned even when another element fails.
; ----------------------------------------------------------------------
Procedure.i vkCreatePipelineCache(device.i, *pCreateInfo.VkPipelineCacheCreateInfo, *pAllocator, *pPipelineCache)
  Define rc.i
  If *pCreateInfo = 0 Or *pPipelineCache = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*pPipelineCache, #VK_NULL_HANDLE)
  rc = avkNoAllocator(*pAllocator, 0)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  If *pCreateInfo\sType <> #VK_STRUCTURE_TYPE_PIPELINE_CACHE_CREATE_INFO
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreatePipelineCache requires VK_STRUCTURE_TYPE_PIPELINE_CACHE_CREATE_INFO (Anvil code -20001, wrong sType); no cache was created.")
  EndIf
  rc = avkNoPNext(*pCreateInfo\pNext)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  If *pCreateInfo\flags <> 0 And (#ANVIL_VK_GENERAL = 0 Or *pCreateInfo\flags <> #VK_PIPELINE_CACHE_CREATE_EXTERNALLY_SYNCHRONIZED_BIT) : ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED : EndIf
  If *pCreateInfo\initialDataSize < 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If *pCreateInfo\initialDataSize > 0 And *pCreateInfo\pInitialData = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  ; Imported data is a hint. This implementation starts with an empty cache.
  ProcedureReturn AnvilVkPipelineCacheCreate(device, *pPipelineCache)
EndProcedure

Procedure vkDestroyPipelineCache(device.i, pipelineCache.i, *pAllocator)
  Define rc.i
  If avkNoAllocator(*pAllocator, 0) <> #VK_SUCCESS
    ProcedureReturn
  EndIf
  rc = AnvilVkPipelineCacheDestroy(device, pipelineCache)
  If rc <> #VK_SUCCESS
    avkFault(rc, "vkDestroyPipelineCache was given a stale or wrong-device cache (Anvil code -20002, invalid handle); nothing was destroyed.")
  EndIf
EndProcedure

Procedure.i vkGetPipelineCacheData(device.i, pipelineCache.i, *pDataSize, *pData)
  ProcedureReturn AnvilVkPipelineCacheData(device, pipelineCache, *pDataSize, *pData)
EndProcedure

Procedure.i vkMergePipelineCaches(device.i, dstCache.i, srcCacheCount.i, *pSrcCaches)
  srcCacheCount = srcCacheCount & $FFFFFFFF
  ProcedureReturn AnvilVkPipelineCacheMerge(device, dstCache, srcCacheCount, *pSrcCaches)
EndProcedure

; What a pipeline's flags ask for before it is made: 0 to go on, else the answer.
; There is no cache to find one in, so every pipeline has to be compiled.
Procedure.i avkPipelineAsked(*ci)
  CompilerIf #ANVIL_VK_GENERAL = 0
    ProcedureReturn 0
  CompilerEndIf
  avkPipeFromDevice = Bool(avkU32(*ci + 16) & #VK_PIPELINE_CREATE_VIEW_INDEX_FROM_DEVICE_INDEX_BIT)
  If avkU32(*ci + 16) & #VK_PIPELINE_CREATE_FAIL_ON_PIPELINE_COMPILE_REQUIRED_BIT : ProcedureReturn #VK_PIPELINE_COMPILE_REQUIRED : EndIf
  ProcedureReturn 0
EndProcedure
; Afterwards: how long it took since start. Comes back with whether to stop here.
Procedure.i avkPipelineMade(*ci, start.i, rc.i)
  Define *told.VkPipelineCreationFeedbackCreateInfo, *each.VkPipelineCreationFeedback, k.i
  avkPipeFromDevice = 0
  CompilerIf #ANVIL_VK_GENERAL = 0
    ProcedureReturn 0
  CompilerEndIf
  *told = avkNext(*ci, #VK_STRUCTURE_TYPE_PIPELINE_CREATION_FEEDBACK_CREATE_INFO)
  If *told
    *each = *told\pPipelineCreationFeedback : *each\flags = 0 : *each\duration = 0
    If rc = #VK_SUCCESS : *each\flags = #VK_PIPELINE_CREATION_FEEDBACK_VALID_BIT : *each\duration = (avkBackendTicksUs() - start) * 1000 + 1 : EndIf
    For k = 0 To avkU32(@*told\pipelineStageCreationFeedbackCount) - 1 : *each = *told\pPipelineStageCreationFeedbacks + k * SizeOf(VkPipelineCreationFeedback) : *each\flags = 0 : *each\duration = 0 : Next
  EndIf
  ProcedureReturn Bool(rc <> #VK_SUCCESS And (avkU32(*ci + 16) & #VK_PIPELINE_CREATE_EARLY_RETURN_ON_FAILURE_BIT))
EndProcedure

Procedure.i vkCreateGraphicsPipelines(device.i, pipelineCache.i, createInfoCount.i, *pCreateInfos.VkGraphicsPipelineCreateInfo, *pAllocator, *pPipelines)
  createInfoCount = createInfoCount & $FFFFFFFF
  Define rc.i
  Define firstError.i
  Define i.i
  Define createInfoBase.i
  If *pCreateInfos = 0 Or *pPipelines = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  rc = avkNoAllocator(*pAllocator, 0)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  If pipelineCache <> #VK_NULL_HANDLE
    i = avkCacheSlot(pipelineCache)
    If i = 0 Or avkCacheDev[i] <> avkDevSlot(device)
      ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "vkCreateGraphicsPipelines was given a stale or wrong-device VkPipelineCache (Anvil code -20002, invalid handle); no pipeline was created.")
    EndIf
  EndIf
  If createInfoCount < 1
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateGraphicsPipelines needs a positive createInfoCount (Anvil code -20001, empty pipeline array); supply at least one VkGraphicsPipelineCreateInfo.")
  EndIf
  i = 0
  While i < createInfoCount
    PokeI(*pPipelines + (i * SizeOf(.i)), #VK_NULL_HANDLE)
    i = i + 1
  Wend
  firstError = #VK_SUCCESS
  createInfoBase = *pCreateInfos
  i = 0
  While i < createInfoCount
    Define start.i = avkBackendTicksUs()
    rc = avkPipelineAsked(createInfoBase + i * SizeOf(VkGraphicsPipelineCreateInfo))
    If rc = 0
      CompilerIf #ANVIL_VK_GENERAL = 1
        rc = avkGeneralPipelineCreate(device, createInfoBase + (i * SizeOf(VkGraphicsPipelineCreateInfo)), *pPipelines + (i * SizeOf(.i)))
      CompilerElse
        rc = AnvilVkGraphicsPipelineCreate(device, createInfoBase + (i * SizeOf(VkGraphicsPipelineCreateInfo)), *pPipelines + (i * SizeOf(.i)))
      CompilerEndIf
    EndIf
    If rc <> #VK_SUCCESS And firstError = #VK_SUCCESS : firstError = rc : EndIf
    If avkPipelineMade(createInfoBase + i * SizeOf(VkGraphicsPipelineCreateInfo), start, rc) : Break : EndIf
    i = i + 1
  Wend
  ProcedureReturn firstError
EndProcedure

Procedure.i vkCreateComputePipelines(device.i, pipelineCache.i, createInfoCount.i, *pCreateInfos.VkComputePipelineCreateInfo, *pAllocator, *pPipelines)
  createInfoCount = createInfoCount & $FFFFFFFF
  Define i.i, rc.i, firstError.i, slot.i
  If *pPipelines = 0 Or createInfoCount < 1 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  For i = 0 To createInfoCount - 1
    PokeI(*pPipelines + i * SizeOf(.i), #VK_NULL_HANDLE)
  Next
  If (avkBackendCaps() & #ANVIL_VK_CAP_COMPUTE) = 0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
  If *pCreateInfos = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  rc = avkNoAllocator(*pAllocator, 0)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  If pipelineCache <> #VK_NULL_HANDLE
    slot = avkCacheSlot(pipelineCache)
    If slot = 0 Or avkCacheDev[slot] <> avkDevSlot(device) : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  EndIf
  For i = 0 To createInfoCount - 1
    Define start.i = avkBackendTicksUs()
    rc = avkPipelineAsked(*pCreateInfos + i * SizeOf(VkComputePipelineCreateInfo))
    If rc = 0 : rc = AnvilVkComputePipelineCreate(device, *pCreateInfos + i * SizeOf(VkComputePipelineCreateInfo), *pPipelines + i * SizeOf(.i)) : EndIf
    If rc <> #VK_SUCCESS And firstError = #VK_SUCCESS : firstError = rc : EndIf
    If avkPipelineMade(*pCreateInfos + i * SizeOf(VkComputePipelineCreateInfo), start, rc) : Break : EndIf
  Next
  ProcedureReturn firstError
EndProcedure

Procedure vkDestroyPipeline(device.i, pipeline.i, *pAllocator)
  If avkNoAllocator(*pAllocator, 0) <> #VK_SUCCESS
    ProcedureReturn
  EndIf
  If avkGpOf(pipeline) : avkGeneralPipelineDestroy(device, pipeline) : ProcedureReturn : EndIf
  AnvilVkPipelineDestroy(device, pipeline)
EndProcedure

; ----------------------------------------------------------------------
;  THE RENDER PASS COMMANDS. All void, exactly as the registry declares.
; ----------------------------------------------------------------------
Procedure vkCmdBeginRenderPass(commandBuffer.i, *pRenderPassBegin.VkRenderPassBeginInfo, contents.i)
  contents = contents & $FFFFFFFF
  If *pRenderPassBegin = 0
    avkFault(#ANVIL_VK_ERR_ARGS, "vkCmdBeginRenderPass was given a null VkRenderPassBeginInfo (Anvil code -20001, invalid argument); nothing was recorded.")
    ProcedureReturn
  EndIf
  If *pRenderPassBegin\sType <> #VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO
    avkFault(#ANVIL_VK_ERR_ARGS, "vkCmdBeginRenderPass was given a VkRenderPassBeginInfo whose sType is wrong (Anvil code -20001, wrong sType); it must be VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO.")
    ProcedureReturn
  EndIf
  If avkNoPNext(*pRenderPassBegin\pNext) <> #VK_SUCCESS
    avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCmdBeginRenderPass was given a VkRenderPassBeginInfo with a pNext chain (Anvil code -20005, no pNext extension is implemented); nothing was recorded.")
    ProcedureReturn
  EndIf
  Define c.i=avkCmdSlot(commandBuffer)
  If c=0 : ProcedureReturn : EndIf
  If contents<>#VK_SUBPASS_CONTENTS_INLINE And contents<>#VK_SUBPASS_CONTENTS_SECONDARY_COMMAND_BUFFERS
    avkCbFail(c,#ANVIL_VK_ERR_ARGS,"Unknown subpass contents.")
    ProcedureReturn
  EndIf
  CompilerIf #ANVIL_VK_GENERAL = 1
    avkGeneralBegin(commandBuffer, *pRenderPassBegin)
    avkCbSecondaryContents[c] = Bool(contents = #VK_SUBPASS_CONTENTS_SECONDARY_COMMAND_BUFFERS)
  CompilerElse
    AnvilVkCmdBeginRenderPass(commandBuffer, *pRenderPassBegin\renderPass, *pRenderPassBegin\framebuffer, @*pRenderPassBegin\renderArea, *pRenderPassBegin\clearValueCount & $FFFFFFFF, *pRenderPassBegin\pClearValues)
    If avkCmdState[c]=#ANVIL_VK_CB_RECORDING : avkCbSecondaryContents[c]=Bool(contents=#VK_SUBPASS_CONTENTS_SECONDARY_COMMAND_BUFFERS) : EndIf
  CompilerEndIf
EndProcedure

Procedure vkCmdBindPipeline(commandBuffer.i, pipelineBindPoint.i, pipeline.i)
  pipelineBindPoint = pipelineBindPoint & $FFFFFFFF
  If pipelineBindPoint = #VK_PIPELINE_BIND_POINT_COMPUTE And (avkBackendCaps() & #ANVIL_VK_CAP_COMPUTE) <> 0
    AnvilVkCmdBindComputePipeline(commandBuffer, pipeline)
    ProcedureReturn
  EndIf
  CompilerIf #ANVIL_VK_GENERAL = 1
    Define c.i = avkRecording(commandBuffer, -1)
    If c : avkGeneralBind(c, pipeline) : EndIf
  CompilerElse
    AnvilVkCmdBindPipeline(commandBuffer, pipelineBindPoint, pipeline)
  CompilerEndIf
EndProcedure

Procedure vkCmdDispatch(commandBuffer.i, groupCountX.i, groupCountY.i, groupCountZ.i)
  groupCountX = groupCountX & $FFFFFFFF : groupCountY = groupCountY & $FFFFFFFF : groupCountZ = groupCountZ & $FFFFFFFF
  If avkCmdSlot(commandBuffer) = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkCmdDispatch requires a live command buffer.")
    ProcedureReturn
  EndIf
  If (avkBackendCaps() & #ANVIL_VK_CAP_COMPUTE) = 0
    avkCbFail(avkCmdSlot(commandBuffer), #VK_ERROR_FEATURE_NOT_PRESENT, "The queue does not support compute dispatch.")
    ProcedureReturn
  EndIf
  avkRecordDispatch(commandBuffer, groupCountX & $FFFFFFFF, groupCountY & $FFFFFFFF, groupCountZ & $FFFFFFFF, 0, 0)
EndProcedure

Procedure vkCmdDispatchIndirect(commandBuffer.i, buffer.i, offset.i)
  Define c.i = avkCmdSlot(commandBuffer)
  If c = 0
    avkFault(#ANVIL_VK_ERR_HANDLE,"vkCmdDispatchIndirect requires a live command buffer.")
    ProcedureReturn
  EndIf
  If buffer = #VK_NULL_HANDLE
    avkCbFail(c,#ANVIL_VK_ERR_HANDLE,"vkCmdDispatchIndirect requires a live argument buffer.")
    ProcedureReturn
  EndIf
  If (avkBackendCaps() & #ANVIL_VK_CAP_COMPUTE) = 0
    avkCbFail(c,#VK_ERROR_FEATURE_NOT_PRESENT,"The queue does not support indirect compute dispatch.")
    ProcedureReturn
  EndIf
  avkRecordDispatch(commandBuffer, 0, 0, 0, buffer, offset)
EndProcedure

#AVK_DEPTH_BIAS_COMMAND_LINKED = 1
; The three functions of core Vulkan that take floats by value. A C program
; passes them in other registers than Forge does, so a backend has an entry point
; of its own for each, which vk_dispatch.pbi hands out. Both come to the same
; procedures here, with the bits of the numbers.
Global avkNativeDepthBiasAddress.i
Global avkNativeDepthBoundsAddress.i
Global avkNativeLineWidthAddress.i

Procedure avkRecordDepthBiasBits(commandBuffer.i,constantBits.i,clampBits.i,slopeBits.i)
CompilerIf #ANVIL_VK_GENERAL = 1
  Define Dim bias.l[3]
  bias[0]=constantBits : bias[1]=clampBits : bias[2]=slopeBits
  avkGeneralSet(commandBuffer, OffsetOf(AnvilVkDrawState\bias), @bias[0], 3)
CompilerElse
  Define c.i=avkCmdSlot(commandBuffer)
  If c=0 : avkFault(#ANVIL_VK_ERR_HANDLE,"vkCmdSetDepthBias requires a live command buffer.") : ProcedureReturn : EndIf
  If avkCmdState[c]<>#ANVIL_VK_CB_RECORDING : avkCbFail(c,#ANVIL_VK_ERR_STATE,"Depth bias requires a recording command buffer.") : ProcedureReturn : EndIf
  If clampBits & $7FFFFFFF : avkCbFail(c,#VK_ERROR_FEATURE_NOT_PRESENT,"The device does not support a nonzero depth bias clamp.") : ProcedureReturn : EndIf
  avkCbBiasConstant[c]=constantBits : avkCbBiasSlope[c]=slopeBits : avkCbBiasSet[c]=1
CompilerEndIf
EndProcedure

Procedure vkCmdSetDepthBias(commandBuffer.i,depthBiasConstantFactor.f,depthBiasClamp.f,depthBiasSlopeFactor.f)
  avkRecordDepthBiasBits(commandBuffer,PeekL(@depthBiasConstantFactor),PeekL(@depthBiasClamp),PeekL(@depthBiasSlopeFactor))
EndProcedure

Procedure avkRecordDepthBoundsBits(commandBuffer.i,minimum.i,maximum.i)
  Define c.i=avkCmdSlot(commandBuffer), low.i=minimum & $FFFFFFFF, high.i=maximum & $FFFFFFFF
  If c=0 : avkFault(#ANVIL_VK_ERR_HANDLE,"vkCmdSetDepthBounds requires a live command buffer.") : ProcedureReturn : EndIf
  If avkCmdState[c]<>#ANVIL_VK_CB_RECORDING : avkCbFail(c,#ANVIL_VK_ERR_STATE,"Depth bounds require a recording command buffer.") : ProcedureReturn : EndIf
  If low=$80000000 : low=0 : EndIf
  If high=$80000000 : high=0 : EndIf
  If low>high Or high>$3F800000 : avkCbFail(c,#ANVIL_VK_ERR_ARGS,"Depth bounds must be ordered values between zero and one.") : ProcedureReturn : EndIf
  avkCbDepthBoundsMin[c]=minimum : avkCbDepthBoundsMax[c]=maximum
EndProcedure

Procedure vkCmdSetDepthBounds(commandBuffer.i,minDepthBounds.f,maxDepthBounds.f)
  avkRecordDepthBoundsBits(commandBuffer,PeekL(@minDepthBounds),PeekL(@maxDepthBounds))
EndProcedure

Procedure avkRecordStencilValue(commandBuffer.i,faceMask.i,state.i,value.i)
  CompilerIf #ANVIL_VK_GENERAL = 1
    avkGeneralStencil(commandBuffer, faceMask, state - #VK_DYNAMIC_STATE_STENCIL_COMPARE_MASK, value)
  CompilerElse
    Define c.i=avkCmdSlot(commandBuffer),face.i
    If c=0 : avkFault(#ANVIL_VK_ERR_HANDLE,"Dynamic stencil requires a live command buffer.") : ProcedureReturn : EndIf
    If avkCmdState[c]<>#ANVIL_VK_CB_RECORDING : avkCbFail(c,#ANVIL_VK_ERR_STATE,"Dynamic stencil requires a recording command buffer.") : ProcedureReturn : EndIf
    If (faceMask & $FFFFFFFF)>#VK_STENCIL_FACE_FRONT_AND_BACK : avkCbFail(c,#ANVIL_VK_ERR_ARGS,"Unknown stencil face mask.") : ProcedureReturn : EndIf
    For face=0 To 1
      If faceMask & (1<<face)
        Select state
          Case #VK_DYNAMIC_STATE_STENCIL_COMPARE_MASK : avkCbStencil[c]\compareMask[face]=value
          Case #VK_DYNAMIC_STATE_STENCIL_WRITE_MASK : avkCbStencil[c]\writeMask[face]=value
          Case #VK_DYNAMIC_STATE_STENCIL_REFERENCE : avkCbStencil[c]\reference[face]=value
        EndSelect
        avkCbStencil[c]\defined[face]=avkCbStencil[c]\defined[face] | (1<<state)
      EndIf
    Next
  CompilerEndIf
EndProcedure

Procedure vkCmdSetStencilCompareMask(commandBuffer.i,faceMask.i,compareMask.i)
  faceMask = faceMask & $FFFFFFFF : compareMask = compareMask & $FFFFFFFF
  avkRecordStencilValue(commandBuffer,faceMask,#VK_DYNAMIC_STATE_STENCIL_COMPARE_MASK,compareMask)
EndProcedure

Procedure vkCmdSetStencilWriteMask(commandBuffer.i,faceMask.i,writeMask.i)
  faceMask = faceMask & $FFFFFFFF : writeMask = writeMask & $FFFFFFFF
  avkRecordStencilValue(commandBuffer,faceMask,#VK_DYNAMIC_STATE_STENCIL_WRITE_MASK,writeMask)
EndProcedure

Procedure vkCmdSetStencilReference(commandBuffer.i,faceMask.i,reference.i)
  faceMask = faceMask & $FFFFFFFF : reference = reference & $FFFFFFFF
  avkRecordStencilValue(commandBuffer,faceMask,#VK_DYNAMIC_STATE_STENCIL_REFERENCE,reference)
EndProcedure

Procedure vkCmdSetBlendConstants(commandBuffer.i,*blendConstants)
  CompilerIf #ANVIL_VK_GENERAL = 1
    avkGeneralSet(commandBuffer, OffsetOf(AnvilVkDrawState\constants), *blendConstants, 4)
  CompilerElse
    Define c.i=avkCmdSlot(commandBuffer)
    If c=0 : avkFault(#ANVIL_VK_ERR_HANDLE,"vkCmdSetBlendConstants requires a live command buffer.") : ProcedureReturn : EndIf
    If avkCmdState[c]<>#ANVIL_VK_CB_RECORDING : avkCbFail(c,#ANVIL_VK_ERR_STATE,"Blend constants require a recording command buffer.") : ProcedureReturn : EndIf
    If *blendConstants=0 : avkCbFail(c,#ANVIL_VK_ERR_ARGS,"Blend constants require four floats.") : ProcedureReturn : EndIf
    avkCbBlendConstants01[c]=PeekQ(*blendConstants)
    avkCbBlendConstants23[c]=PeekQ(*blendConstants+8)
    avkCbBlendSet[c]=1
  CompilerEndIf
EndProcedure

Procedure avkRecordLineWidthBits(commandBuffer.i, bits.i)
  CompilerIf #ANVIL_VK_GENERAL = 1
    Define width.l = bits
    avkGeneralSet(commandBuffer, OffsetOf(AnvilVkDrawState\lineWidth), @width, 1)
  CompilerElse
    Define c.i=avkCmdSlot(commandBuffer)
    If c=0 : avkFault(#ANVIL_VK_ERR_HANDLE,"vkCmdSetLineWidth requires a live command buffer.") : ProcedureReturn : EndIf
    If avkCmdState[c]<>#ANVIL_VK_CB_RECORDING : avkCbFail(c,#ANVIL_VK_ERR_STATE,"vkCmdSetLineWidth requires a recording command buffer.") : ProcedureReturn : EndIf
    ; The physical device exposes wideLines=VK_FALSE. Every valid call sets 1.0.
    avkCbLineWidthSet[c]=1
  CompilerEndIf
EndProcedure
Procedure vkCmdSetLineWidth(commandBuffer.i, lineWidth.f)
  avkRecordLineWidthBits(commandBuffer, PeekL(@lineWidth))
EndProcedure

Procedure vkCmdSetViewport(commandBuffer.i, firstViewport.i, viewportCount.i, *pViewports.VkViewport)
  firstViewport = firstViewport & $FFFFFFFF : viewportCount = viewportCount & $FFFFFFFF
  CompilerIf #ANVIL_VK_GENERAL = 1
    If firstViewport = 0 And viewportCount > 0 : avkGeneralSet(commandBuffer, OffsetOf(AnvilVkDrawState\viewport), *pViewports, 6) : EndIf
  CompilerElse
    AnvilVkCmdSetViewport(commandBuffer, firstViewport, viewportCount, *pViewports)
  CompilerEndIf
EndProcedure

Procedure vkCmdSetScissor(commandBuffer.i, firstScissor.i, scissorCount.i, *pScissors.VkRect2D)
  firstScissor = firstScissor & $FFFFFFFF : scissorCount = scissorCount & $FFFFFFFF
  CompilerIf #ANVIL_VK_GENERAL = 1
    If firstScissor = 0 And scissorCount > 0 : avkGeneralSet(commandBuffer, OffsetOf(AnvilVkDrawState\scissor), *pScissors, 4) : EndIf
  CompilerElse
    AnvilVkCmdSetScissor(commandBuffer, firstScissor, scissorCount, *pScissors)
  CompilerEndIf
EndProcedure

; The registry's own signature: a first binding, a count, and two arrays.
; It binds them one at a time through the recording procedure, so one
; call binding two buffers and two calls binding one each leave the
; command buffer in exactly the same state - which is what an application
; that binds its static colour buffer once and restreams position every
; frame depends on.
Procedure vkCmdBindVertexBuffers(commandBuffer.i, firstBinding.i, bindingCount.i, *pBuffers, *pOffsets)
  firstBinding = firstBinding & $FFFFFFFF : bindingCount = bindingCount & $FFFFFFFF
  Define k.i
  If *pBuffers = 0 Or *pOffsets = 0
    avkFault(#ANVIL_VK_ERR_ARGS, "vkCmdBindVertexBuffers was given a null pBuffers or pOffsets (Anvil code -20001, invalid argument); nothing was recorded.")
    ProcedureReturn
  EndIf
  CompilerIf #ANVIL_VK_GENERAL = 1
    avkGeneralVertexBuffers(commandBuffer, firstBinding, bindingCount, *pBuffers, *pOffsets)
  CompilerElse
    If bindingCount < 1 Or firstBinding < 0 Or firstBinding >= #ANVIL_VK_VERTEX_BINDING_SLOTS Or bindingCount > #ANVIL_VK_VERTEX_BINDING_SLOTS-firstBinding
      avkFault(#ANVIL_VK_ERR_UNSUPPORTED,"The vertex binding range exceeds the device limit.")
      ProcedureReturn
    EndIf
    ; VkDeviceSize is uint64_t and the native integer is 64 bits on this
    ; part, so one PeekI reads a whole offset.
    k = 0
    While k < bindingCount
      AnvilVkCmdBindVertexBuffer(commandBuffer, firstBinding + k, PeekI(*pBuffers + (k * 8)), PeekI(*pOffsets + (k * 8)))
      k = k + 1
    Wend
  CompilerEndIf
EndProcedure

Procedure vkCmdBindIndexBuffer(commandBuffer.i, buffer.i, offset.i, indexType.i)
  indexType = indexType & $FFFFFFFF
  CompilerIf #ANVIL_VK_GENERAL = 1
    avkGeneralIndexBuffer(commandBuffer, buffer, offset, indexType)
  CompilerElse
    AnvilVkCmdBindIndexBuffer(commandBuffer, buffer, offset, indexType)
  CompilerEndIf
EndProcedure

Procedure vkCmdPushConstants(commandBuffer.i, layout.i, stageFlags.i, offset.i, size.i, *pValues)
  stageFlags = stageFlags & $FFFFFFFF : offset = offset & $FFFFFFFF : size = size & $FFFFFFFF
  AnvilVkCmdPushConstants(commandBuffer, layout, stageFlags, offset, size, *pValues)
EndProcedure

Procedure vkCmdDraw(commandBuffer.i, vertexCount.i, instanceCount.i, firstVertex.i, firstInstance.i)
  vertexCount = vertexCount & $FFFFFFFF : instanceCount = instanceCount & $FFFFFFFF : firstVertex = firstVertex & $FFFFFFFF : firstInstance = firstInstance & $FFFFFFFF
  CompilerIf #ANVIL_VK_GENERAL = 1
    avkGeneralDraw(commandBuffer, 0, vertexCount & $FFFFFFFF, instanceCount & $FFFFFFFF, firstVertex & $FFFFFFFF, 0, firstInstance & $FFFFFFFF, 0, 0, 1, 0)
  CompilerElse
    AnvilVkCmdDraw(commandBuffer, vertexCount, instanceCount, firstVertex, firstInstance)
  CompilerEndIf
EndProcedure

Procedure vkCmdDrawIndexed(commandBuffer.i, indexCount.i, instanceCount.i, firstIndex.i, vertexOffset.l, firstInstance.i)
  indexCount = indexCount & $FFFFFFFF : instanceCount = instanceCount & $FFFFFFFF : firstIndex = firstIndex & $FFFFFFFF : firstInstance = firstInstance & $FFFFFFFF
  CompilerIf #ANVIL_VK_GENERAL = 1
    avkGeneralDraw(commandBuffer, 1, indexCount & $FFFFFFFF, instanceCount & $FFFFFFFF, firstIndex & $FFFFFFFF, vertexOffset, firstInstance & $FFFFFFFF, 0, 0, 1, 0)
  CompilerElse
    AnvilVkCmdDrawIndexed(commandBuffer, indexCount, instanceCount, firstIndex, vertexOffset, firstInstance)
  CompilerEndIf
EndProcedure

Procedure vkCmdDrawIndirect(commandBuffer.i, buffer.i, offset.q, drawCount.l, stride.l)
  CompilerIf #ANVIL_VK_GENERAL = 1
    avkGeneralDraw(commandBuffer, 0, 0, 0, 0, 0, 0, buffer, offset, drawCount & $FFFFFFFF, stride & $FFFFFFFF)
  CompilerElse
    avkRecordIndirectDraw(commandBuffer,buffer,offset,drawCount,0)
  CompilerEndIf
EndProcedure

Procedure vkCmdDrawIndexedIndirect(commandBuffer.i, buffer.i, offset.q, drawCount.l, stride.l)
  CompilerIf #ANVIL_VK_GENERAL = 1
    avkGeneralDraw(commandBuffer, 1, 0, 0, 0, 0, 0, buffer, offset, drawCount & $FFFFFFFF, stride & $FFFFFFFF)
  CompilerElse
    avkRecordIndirectDraw(commandBuffer,buffer,offset,drawCount,1)
  CompilerEndIf
EndProcedure

Procedure vkCmdNextSubpass(commandBuffer.i, contents.i)
  contents = contents & $FFFFFFFF
  CompilerIf #ANVIL_VK_GENERAL = 1
    avkGeneralNext(commandBuffer, contents)
  CompilerElse
    Define c.i=avkCmdSlot(commandBuffer),rp.i
    If c=0 : avkFault(#ANVIL_VK_ERR_HANDLE,"vkCmdNextSubpass requires a live command buffer.") : ProcedureReturn : EndIf
    If avkCmdState[c]<>#ANVIL_VK_CB_RECORDING Or avkCmdLevel[c]<>#VK_COMMAND_BUFFER_LEVEL_PRIMARY Or avkCbRpActive[c]=0
      avkCbFail(c,#ANVIL_VK_ERR_STATE,"Only a recording primary inside a render pass can advance the subpass.") : ProcedureReturn
    EndIf
    rp=avkRpSlot(avkCbRpHandle[c])
    If rp=0 Or avkCbSubpass[c]+1>=avkRpSignature[rp]\subpassCount
      avkCbFail(c,#ANVIL_VK_ERR_STATE,"No following subpass exists in this render pass.") : ProcedureReturn
    EndIf
    If contents<>#VK_SUBPASS_CONTENTS_INLINE And contents<>#VK_SUBPASS_CONTENTS_SECONDARY_COMMAND_BUFFERS
      avkCbFail(c,#ANVIL_VK_ERR_ARGS,"Unknown subpass contents.") : ProcedureReturn
    EndIf
    If avkCbQueryInPass[c]
      avkCbFail(c,#ANVIL_VK_ERR_STATE,"An in-subpass occlusion query must end before advancing.") : ProcedureReturn
    EndIf
    ; Compatible targets stay in tile memory. The existing stream preserves primitive order.
    avkCbSubpass[c]=avkCbSubpass[c]+1
    avkCbSecondaryContents[c]=Bool(contents=#VK_SUBPASS_CONTENTS_SECONDARY_COMMAND_BUFFERS)
  CompilerEndIf
EndProcedure

Procedure vkCmdEndRenderPass(commandBuffer.i)
  CompilerIf #ANVIL_VK_GENERAL = 1
    avkGeneralEnd(commandBuffer)
  CompilerElse
    AnvilVkCmdEndRenderPass(commandBuffer)
  CompilerEndIf
EndProcedure

XIncludeFile "Anvil/Graphics/Vulkan/vk_newer.pbi"
