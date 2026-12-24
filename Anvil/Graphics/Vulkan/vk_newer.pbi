; What core Vulkan 1.1, 1.2 and 1.3 add, for a backend that says GENERAL_GRAPHICS:
; the questions with chains of structures, calls that take their arguments in one
; structure, update templates, private data and the like. Most of them end in the
; call of Vulkan 1.0 that does the same.
; SPDX-License-Identifier: MIT

Procedure.i avkCount(*at)
  ProcedureReturn PeekL(*at) & $FFFFFFFF
EndProcedure
Procedure avkZero(*at, bytes.i)
  Define k.i
  While k + 4 <= bytes : PokeL(*at + k, 0) : k = k + 4 : Wend
EndProcedure
; ----------------------------------------------------------------------
;  FEATURES AND PROPERTIES
; ----------------------------------------------------------------------
; Kept once, in the structures that have all of a version. The small structures of
; the extensions they came from are runs of the same words.
Global avkF11.VkPhysicalDeviceVulkan11Features, avkF12.VkPhysicalDeviceVulkan12Features, avkF13.VkPhysicalDeviceVulkan13Features
Global avkP11.VkPhysicalDeviceVulkan11Properties, avkP12.VkPhysicalDeviceVulkan12Properties, avkP13.VkPhysicalDeviceVulkan13Properties
Global avkNewerReady.i
Procedure avkSayInto(*at, *text, room.i)
  Define k.i
  While k < room - 1 And PeekA(*text + k) : PokeA(*at + k, PeekA(*text + k)) : k = k + 1 : Wend
  While k < room : PokeA(*at + k, 0) : k = k + 1 : Wend
EndProcedure
Procedure avkNewerFill()
  If avkNewerReady : ProcedureReturn : EndIf
  avkNewerReady = 1
  avkF11\multiview = 1 : avkF11\shaderDrawParameters = 1
  avkF12\samplerMirrorClampToEdge = 1 : avkF12\drawIndirectCount = 1 : avkF12\imagelessFramebuffer = 1 : avkF12\uniformBufferStandardLayout = 1
  avkF12\shaderSubgroupExtendedTypes = 1 : avkF12\separateDepthStencilLayouts = 1 : avkF12\hostQueryReset = 1 : avkF12\timelineSemaphore = 1
  avkF12\subgroupBroadcastDynamicId = 1 : avkF12\bufferDeviceAddress = 1 : avkF12\vulkanMemoryModel = 1 : avkF12\vulkanMemoryModelDeviceScope = 1 : avkF12\scalarBlockLayout = 1
  avkF13\robustImageAccess = 1 : avkF13\inlineUniformBlock = 1 : avkF13\pipelineCreationCacheControl = 1 : avkF13\privateData = 1
  avkF13\shaderDemoteToHelperInvocation = 1 : avkF13\shaderTerminateInvocation = 1 : avkF13\subgroupSizeControl = 1 : avkF13\computeFullSubgroups = 1
  avkF13\synchronization2 = 1 : avkF13\shaderZeroInitializeWorkgroupMemory = 1 : avkF13\dynamicRendering = 1 : avkF13\shaderIntegerDotProduct = 1 : avkF13\maintenance4 = 1

  avkSayInto(@avkP11\deviceUUID[0], "Anvil V3D 4.2", 16) : avkSayInto(@avkP11\driverUUID[0], "Anvil Vulkan", 16)
  avkP11\subgroupSize = 16 : avkP11\subgroupSupportedStages = #VK_SHADER_STAGE_COMPUTE_BIT : avkP11\subgroupSupportedOperations = #VK_SUBGROUP_FEATURE_BASIC_BIT
  avkP11\pointClippingBehavior = #VK_POINT_CLIPPING_BEHAVIOR_ALL_CLIP_PLANES : avkP11\maxMultiviewViewCount = 16 : avkP11\maxMultiviewInstanceIndex = $7FFFFFF
  avkP11\maxPerSetDescriptors = 1024 : avkP11\maxMemoryAllocationSize = $40000000
  ; There is no number for this driver, and no conformance test has been passed.
  avkSayInto(@avkP12\driverName[0], "Anvil", 256) : avkSayInto(@avkP12\driverInfo[0], avkBackendName(), 256)
  avkP12\denormBehaviorIndependence = #VK_SHADER_FLOAT_CONTROLS_INDEPENDENCE_NONE : avkP12\roundingModeIndependence = #VK_SHADER_FLOAT_CONTROLS_INDEPENDENCE_NONE
  avkP12\maxPerStageDescriptorUpdateAfterBindSamplers = #ANVIL_VK_STAGE_DESCRIPTORS : avkP12\maxPerStageDescriptorUpdateAfterBindUniformBuffers = #ANVIL_VK_STAGE_DESCRIPTORS
  avkP12\maxPerStageDescriptorUpdateAfterBindStorageBuffers = #ANVIL_VK_STAGE_DESCRIPTORS : avkP12\maxPerStageDescriptorUpdateAfterBindSampledImages = #ANVIL_VK_STAGE_DESCRIPTORS
  avkP12\maxPerStageDescriptorUpdateAfterBindStorageImages = #ANVIL_VK_STAGE_DESCRIPTORS : avkP12\maxPerStageDescriptorUpdateAfterBindInputAttachments = 8 : avkP12\maxPerStageUpdateAfterBindResources = 256
  avkP12\maxDescriptorSetUpdateAfterBindSamplers = #ANVIL_VK_SET_DESCRIPTORS : avkP12\maxDescriptorSetUpdateAfterBindUniformBuffers = #ANVIL_VK_SET_DESCRIPTORS
  avkP12\maxDescriptorSetUpdateAfterBindUniformBuffersDynamic = #ANVIL_VK_MAX_DYNAMIC / 2 : avkP12\maxDescriptorSetUpdateAfterBindStorageBuffers = #ANVIL_VK_SET_DESCRIPTORS
  avkP12\maxDescriptorSetUpdateAfterBindStorageBuffersDynamic = #ANVIL_VK_MAX_DYNAMIC / 2 : avkP12\maxDescriptorSetUpdateAfterBindSampledImages = #ANVIL_VK_SET_DESCRIPTORS
  avkP12\maxDescriptorSetUpdateAfterBindStorageImages = #ANVIL_VK_SET_DESCRIPTORS : avkP12\maxDescriptorSetUpdateAfterBindInputAttachments = 8 : avkP12\maxUpdateAfterBindDescriptorsInAllPools = #ANVIL_VK_MAX_DESCRIPTORS
  avkP12\supportedDepthResolveModes = #VK_RESOLVE_MODE_SAMPLE_ZERO_BIT : avkP12\supportedStencilResolveModes = #VK_RESOLVE_MODE_SAMPLE_ZERO_BIT
  avkP12\maxTimelineSemaphoreValueDifference = $7FFFFFFFFFFFFFFF : avkP12\framebufferIntegerColorSampleCounts = 5

  avkP13\minSubgroupSize = 16 : avkP13\maxSubgroupSize = 16 : avkP13\maxComputeWorkgroupSubgroups = 16 : avkP13\requiredSubgroupSizeStages = #VK_SHADER_STAGE_COMPUTE_BIT
  avkP13\maxInlineUniformBlockSize = #ANVIL_VK_INLINE_BYTES : avkP13\maxPerStageDescriptorInlineUniformBlocks = 4 : avkP13\maxPerStageDescriptorUpdateAfterBindInlineUniformBlocks = 4
  avkP13\maxDescriptorSetInlineUniformBlocks = 4 : avkP13\maxDescriptorSetUpdateAfterBindInlineUniformBlocks = 4 : avkP13\maxInlineUniformTotalSize = 4 * #ANVIL_VK_INLINE_BYTES
  avkP13\storageTexelBufferOffsetAlignmentBytes = #ANVIL_VK_TEXEL_BUFFER_ALIGNMENT : avkP13\uniformTexelBufferOffsetAlignmentBytes = #ANVIL_VK_TEXEL_BUFFER_ALIGNMENT : avkP13\maxBufferSize = $40000000
EndProcedure

; The words of a feature or property structure behind its sType and pNext: where they
; are kept, and how many bytes. 0 for a structure of something else.
Procedure.i avkNewerPart(type.i, *bytes)
  Define n.i = 4, at.i
  avkNewerFill()
  Select type
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_1_FEATURES : at = @avkF11\storageBuffer16BitAccess : n = SizeOf(VkPhysicalDeviceVulkan11Features) - 16
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_16BIT_STORAGE_FEATURES : at = @avkF11\storageBuffer16BitAccess : n = 16
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_MULTIVIEW_FEATURES : at = @avkF11\multiview : n = 12
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VARIABLE_POINTERS_FEATURES : at = @avkF11\variablePointersStorageBuffer : n = 8
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROTECTED_MEMORY_FEATURES : at = @avkF11\protectedMemory
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_SAMPLER_YCBCR_CONVERSION_FEATURES : at = @avkF11\samplerYcbcrConversion
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_SHADER_DRAW_PARAMETERS_FEATURES : at = @avkF11\shaderDrawParameters
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_2_FEATURES : at = @avkF12\samplerMirrorClampToEdge : n = SizeOf(VkPhysicalDeviceVulkan12Features) - 16
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_8BIT_STORAGE_FEATURES : at = @avkF12\storageBuffer8BitAccess : n = 12
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_SHADER_ATOMIC_INT64_FEATURES : at = @avkF12\shaderBufferInt64Atomics : n = 8
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_SHADER_FLOAT16_INT8_FEATURES : at = @avkF12\shaderFloat16 : n = 8
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DESCRIPTOR_INDEXING_FEATURES : at = @avkF12\shaderInputAttachmentArrayDynamicIndexing : n = 80
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_SCALAR_BLOCK_LAYOUT_FEATURES : at = @avkF12\scalarBlockLayout
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_IMAGELESS_FRAMEBUFFER_FEATURES : at = @avkF12\imagelessFramebuffer
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_UNIFORM_BUFFER_STANDARD_LAYOUT_FEATURES : at = @avkF12\uniformBufferStandardLayout
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_SHADER_SUBGROUP_EXTENDED_TYPES_FEATURES : at = @avkF12\shaderSubgroupExtendedTypes
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_SEPARATE_DEPTH_STENCIL_LAYOUTS_FEATURES : at = @avkF12\separateDepthStencilLayouts
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_HOST_QUERY_RESET_FEATURES : at = @avkF12\hostQueryReset
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_TIMELINE_SEMAPHORE_FEATURES : at = @avkF12\timelineSemaphore
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_BUFFER_DEVICE_ADDRESS_FEATURES : at = @avkF12\bufferDeviceAddress : n = 12
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_MEMORY_MODEL_FEATURES : at = @avkF12\vulkanMemoryModel : n = 12
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_3_FEATURES : at = @avkF13\robustImageAccess : n = SizeOf(VkPhysicalDeviceVulkan13Features) - 16
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_IMAGE_ROBUSTNESS_FEATURES : at = @avkF13\robustImageAccess
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_INLINE_UNIFORM_BLOCK_FEATURES : at = @avkF13\inlineUniformBlock : n = 8
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PIPELINE_CREATION_CACHE_CONTROL_FEATURES : at = @avkF13\pipelineCreationCacheControl
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PRIVATE_DATA_FEATURES : at = @avkF13\privateData
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_SHADER_DEMOTE_TO_HELPER_INVOCATION_FEATURES : at = @avkF13\shaderDemoteToHelperInvocation
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_SHADER_TERMINATE_INVOCATION_FEATURES : at = @avkF13\shaderTerminateInvocation
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_SUBGROUP_SIZE_CONTROL_FEATURES : at = @avkF13\subgroupSizeControl : n = 8
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_SYNCHRONIZATION_2_FEATURES : at = @avkF13\synchronization2
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_TEXTURE_COMPRESSION_ASTC_HDR_FEATURES : at = @avkF13\textureCompressionASTC_HDR
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_ZERO_INITIALIZE_WORKGROUP_MEMORY_FEATURES : at = @avkF13\shaderZeroInitializeWorkgroupMemory
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DYNAMIC_RENDERING_FEATURES : at = @avkF13\dynamicRendering
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_SHADER_INTEGER_DOT_PRODUCT_FEATURES : at = @avkF13\shaderIntegerDotProduct
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_MAINTENANCE_4_FEATURES : at = @avkF13\maintenance4

    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_1_PROPERTIES : at = @avkP11\deviceUUID[0] : n = SizeOf(VkPhysicalDeviceVulkan11Properties) - 16
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_ID_PROPERTIES : at = @avkP11\deviceUUID[0] : n = 48
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_SUBGROUP_PROPERTIES : at = @avkP11\subgroupSize : n = 16
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_POINT_CLIPPING_PROPERTIES : at = @avkP11\pointClippingBehavior
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_MULTIVIEW_PROPERTIES : at = @avkP11\maxMultiviewViewCount : n = 8
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROTECTED_MEMORY_PROPERTIES : at = @avkP11\protectedNoFault
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_2_PROPERTIES : at = @avkP12\driverID : n = SizeOf(VkPhysicalDeviceVulkan12Properties) - 16
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DRIVER_PROPERTIES : at = @avkP12\driverID : n = 520
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FLOAT_CONTROLS_PROPERTIES : at = @avkP12\denormBehaviorIndependence : n = 68
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DESCRIPTOR_INDEXING_PROPERTIES : at = @avkP12\maxUpdateAfterBindDescriptorsInAllPools : n = 92
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DEPTH_STENCIL_RESOLVE_PROPERTIES : at = @avkP12\supportedDepthResolveModes : n = 16
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_SAMPLER_FILTER_MINMAX_PROPERTIES : at = @avkP12\filterMinmaxSingleComponentFormats : n = 8
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_TIMELINE_SEMAPHORE_PROPERTIES : at = @avkP12\maxTimelineSemaphoreValueDifference : n = 8
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_3_PROPERTIES : at = @avkP13\minSubgroupSize : n = SizeOf(VkPhysicalDeviceVulkan13Properties) - 16
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_SUBGROUP_SIZE_CONTROL_PROPERTIES : at = @avkP13\minSubgroupSize : n = 16
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_INLINE_UNIFORM_BLOCK_PROPERTIES : at = @avkP13\maxInlineUniformBlockSize : n = 20
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_SHADER_INTEGER_DOT_PRODUCT_PROPERTIES : at = @avkP13\integerDotProduct8BitUnsignedAccelerated : n = 120
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_TEXEL_BUFFER_ALIGNMENT_PROPERTIES : at = @avkP13\storageTexelBufferOffsetAlignmentBytes : n = 28
    Case #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_MAINTENANCE_4_PROPERTIES : at = @avkP13\maxBufferSize : n = 8
    Default : n = 0
  EndSelect
  PokeI(*bytes, n)
  ProcedureReturn at
EndProcedure
; Answer every structure of a chain that asks something known.
Procedure avkAnswerChain(*next)
  Define at.i, bytes.i, k.i, two.VkPhysicalDeviceMaintenance3Properties
  While *next
    at = avkNewerPart(avkCount(*next), @bytes)
    If at : For k = 0 To bytes - 4 Step 4 : PokeL(*next + 16 + k, PeekL(at + k)) : Next
    ElseIf avkCount(*next) = #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_MAINTENANCE_3_PROPERTIES
      PokeL(*next + 16, avkP11\maxPerSetDescriptors) : PokeQ(*next + 24, avkP11\maxMemoryAllocationSize)
    EndIf
    *next = PeekI(*next + 8)
  Wend
EndProcedure
; Are all features supported that a device's chain asks for? *old gets the place of a
; VkPhysicalDeviceFeatures in it.
Procedure.i avkChainSupported(*next, *old)
  Define at.i, bytes.i, k.i
  While *next
    If avkCount(*next) = #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2 : PokeI(*old, *next + 16)
    Else
      at = avkNewerPart(avkCount(*next), @bytes)
      If at : For k = 0 To bytes - 4 Step 4 : If PeekL(*next + 16 + k) And PeekL(at + k) = 0 : ProcedureReturn 0 : EndIf : Next : EndIf
    EndIf
    *next = PeekI(*next + 8)
  Wend
  ProcedureReturn 1
EndProcedure

Procedure.i vkEnumerateInstanceVersion(*pApiVersion)
  PokeL(*pApiVersion, #VK_API_VERSION_1_0) : If #ANVIL_VK_GENERAL = 1 : PokeL(*pApiVersion, #VK_API_VERSION_1_3) : EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure
Procedure vkGetPhysicalDeviceProperties2(physicalDevice.i, *pProperties)
  vkGetPhysicalDeviceProperties(physicalDevice, *pProperties + 16) : avkAnswerChain(PeekI(*pProperties + 8))
EndProcedure
Procedure vkGetPhysicalDeviceFeatures2(physicalDevice.i, *pFeatures)
  vkGetPhysicalDeviceFeatures(physicalDevice, *pFeatures + 16) : avkAnswerChain(PeekI(*pFeatures + 8))
EndProcedure
Procedure vkGetPhysicalDeviceFormatProperties2(physicalDevice.i, format.i, *pFormatProperties)
  format = format & $FFFFFFFF
  Define *more.VkFormatProperties3 = avkNext(*pFormatProperties, #VK_STRUCTURE_TYPE_FORMAT_PROPERTIES_3), *p.VkFormatProperties = *pFormatProperties + 16, info.AnvilVkFormatInfo
  vkGetPhysicalDeviceFormatProperties(physicalDevice, format, *p)
  If *more
    ; The same bits, and those that came later: loads and stores without a format, and comparing.
    *more\linearTilingFeatures = avkU32(@*p\linearTilingFeatures) : *more\optimalTilingFeatures = avkU32(@*p\optimalTilingFeatures) : *more\bufferFeatures = avkU32(@*p\bufferFeatures)
    If avkBackendFormatInfo(format, @info) And (info\flags & #ANVIL_VK_FORMAT_DEPTH) : *more\optimalTilingFeatures = *more\optimalTilingFeatures | #VK_FORMAT_FEATURE_2_SAMPLED_IMAGE_DEPTH_COMPARISON_BIT : EndIf
  EndIf
EndProcedure
Procedure.i vkGetPhysicalDeviceImageFormatProperties2(physicalDevice.i, *pImageFormatInfo.VkPhysicalDeviceImageFormatInfo2, *pImageFormatProperties)
  Define *i.VkPhysicalDeviceImageFormatInfo2 = *pImageFormatInfo, *n, rc.i, usage.i = *i\usage
  *n = avkNext(*i, #VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_EXTERNAL_IMAGE_FORMAT_INFO)
  If *n : If PeekL(*n + 16) : ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED : EndIf : EndIf
  *n = avkNext(*i, #VK_STRUCTURE_TYPE_IMAGE_STENCIL_USAGE_CREATE_INFO) : If *n : usage = usage | PeekL(*n + 16) : EndIf
  rc = vkGetPhysicalDeviceImageFormatProperties(physicalDevice, *i\format, *i\type, *i\tiling, usage, *i\flags, *pImageFormatProperties + 16)
  *n = avkNext(*pImageFormatProperties, #VK_STRUCTURE_TYPE_EXTERNAL_IMAGE_FORMAT_PROPERTIES) : If *n : avkZero(*n + 16, 12) : EndIf
  *n = avkNext(*pImageFormatProperties, #VK_STRUCTURE_TYPE_SAMPLER_YCBCR_CONVERSION_IMAGE_FORMAT_PROPERTIES) : If *n : PokeL(*n + 16, 1) : EndIf
  ProcedureReturn rc
EndProcedure
Procedure vkGetPhysicalDeviceQueueFamilyProperties2(physicalDevice.i, *pQueueFamilyPropertyCount, *pQueueFamilyProperties)
  Define n.i, one.VkQueueFamilyProperties
  If *pQueueFamilyProperties = 0 : PokeL(*pQueueFamilyPropertyCount, 1) : ProcedureReturn : EndIf
  n = avkCount(*pQueueFamilyPropertyCount) : If n < 1 : ProcedureReturn : EndIf
  PokeL(*pQueueFamilyPropertyCount, 1) : vkGetPhysicalDeviceQueueFamilyProperties(physicalDevice, *pQueueFamilyPropertyCount, *pQueueFamilyProperties + 16)
EndProcedure
Procedure vkGetPhysicalDeviceMemoryProperties2(physicalDevice.i, *pMemoryProperties)
  vkGetPhysicalDeviceMemoryProperties(physicalDevice, *pMemoryProperties + 16)
EndProcedure
Procedure vkGetPhysicalDeviceSparseImageFormatProperties2(physicalDevice.i, *pFormatInfo, *pPropertyCount, *pProperties)
  PokeL(*pPropertyCount, 0)
EndProcedure
Procedure vkGetPhysicalDeviceExternalBufferProperties(physicalDevice.i, *pExternalBufferInfo, *pExternalBufferProperties)
  avkZero(*pExternalBufferProperties + 16, 12)
EndProcedure
Procedure vkGetPhysicalDeviceExternalFenceProperties(physicalDevice.i, *pExternalFenceInfo, *pExternalFenceProperties)
  avkZero(*pExternalFenceProperties + 16, 12)
EndProcedure
Procedure vkGetPhysicalDeviceExternalSemaphoreProperties(physicalDevice.i, *pExternalSemaphoreInfo, *pExternalSemaphoreProperties)
  avkZero(*pExternalSemaphoreProperties + 16, 12)
EndProcedure
Procedure.i vkGetPhysicalDeviceToolProperties(physicalDevice.i, *pToolCount, *pToolProperties)
  PokeL(*pToolCount, 0) : ProcedureReturn #VK_SUCCESS
EndProcedure
Procedure.i vkEnumeratePhysicalDeviceGroups(instance.i, *pPhysicalDeviceGroupCount, *pPhysicalDeviceGroupProperties)
  Define *g.VkPhysicalDeviceGroupProperties = *pPhysicalDeviceGroupProperties, one.i = 1, k.i
  If *g = 0 : PokeL(*pPhysicalDeviceGroupCount, 1) : ProcedureReturn #VK_SUCCESS : EndIf
  If avkCount(*pPhysicalDeviceGroupCount) < 1 : ProcedureReturn #VK_INCOMPLETE : EndIf
  PokeL(*pPhysicalDeviceGroupCount, 1) : For k = 0 To 31 : *g\physicalDevices[k] = 0 : Next
  *g\physicalDeviceCount = 1 : *g\subsetAllocation = 0
  ProcedureReturn vkEnumeratePhysicalDevices(instance, @one, @*g\physicalDevices[0])
EndProcedure
Procedure vkGetDeviceGroupPeerMemoryFeatures(device.i, heapIndex.i, localDeviceIndex.i, remoteDeviceIndex.i, *pPeerMemoryFeatures)
  heapIndex = heapIndex & $FFFFFFFF : localDeviceIndex = localDeviceIndex & $FFFFFFFF : remoteDeviceIndex = remoteDeviceIndex & $FFFFFFFF
  PokeL(*pPeerMemoryFeatures, #VK_PEER_MEMORY_FEATURE_COPY_SRC_BIT | #VK_PEER_MEMORY_FEATURE_COPY_DST_BIT | #VK_PEER_MEMORY_FEATURE_GENERIC_SRC_BIT | #VK_PEER_MEMORY_FEATURE_GENERIC_DST_BIT)
EndProcedure
Procedure vkGetDeviceQueue2(device.i, *pQueueInfo.VkDeviceQueueInfo2, *pQueue)
  vkGetDeviceQueue(device, avkU32(@*pQueueInfo\queueFamilyIndex), avkU32(@*pQueueInfo\queueIndex), *pQueue)
EndProcedure
Procedure vkTrimCommandPool(device.i, commandPool.i, flags.i)
  flags = flags & $FFFFFFFF
EndProcedure
Procedure vkCmdSetDeviceMask(commandBuffer.i, deviceMask.i)
  deviceMask = deviceMask & $FFFFFFFF
EndProcedure

; ----------------------------------------------------------------------
;  MEMORY AND BINDING
; ----------------------------------------------------------------------
; Nothing here wants memory of its own.
Procedure avkAnswerMemory(*pMemoryRequirements)
  Define *d = avkNext(*pMemoryRequirements, #VK_STRUCTURE_TYPE_MEMORY_DEDICATED_REQUIREMENTS)
  If *d : PokeL(*d + 16, 0) : PokeL(*d + 20, 0) : EndIf
EndProcedure
Procedure vkGetBufferMemoryRequirements2(device.i, *pInfo, *pMemoryRequirements)
  vkGetBufferMemoryRequirements(device, PeekI(*pInfo + 16), *pMemoryRequirements + 16) : avkAnswerMemory(*pMemoryRequirements)
EndProcedure
Procedure vkGetImageMemoryRequirements2(device.i, *pInfo, *pMemoryRequirements)
  vkGetImageMemoryRequirements(device, PeekI(*pInfo + 16), *pMemoryRequirements + 16) : avkAnswerMemory(*pMemoryRequirements)
EndProcedure
Procedure vkGetImageSparseMemoryRequirements2(device.i, *pInfo, *pSparseMemoryRequirementCount, *pSparseMemoryRequirements)
  PokeL(*pSparseMemoryRequirementCount, 0)
EndProcedure
Procedure vkGetDeviceBufferMemoryRequirements(device.i, *pInfo.VkDeviceBufferMemoryRequirements, *pMemoryRequirements)
  Define b.i
  If vkCreateBuffer(device, *pInfo\pCreateInfo, 0, @b) = #VK_SUCCESS : vkGetBufferMemoryRequirements(device, b, *pMemoryRequirements + 16) : vkDestroyBuffer(device, b, 0) : EndIf
  avkAnswerMemory(*pMemoryRequirements)
EndProcedure
Procedure vkGetDeviceImageMemoryRequirements(device.i, *pInfo.VkDeviceImageMemoryRequirements, *pMemoryRequirements)
  Define i.i
  If vkCreateImage(device, *pInfo\pCreateInfo, 0, @i) = #VK_SUCCESS : vkGetImageMemoryRequirements(device, i, *pMemoryRequirements + 16) : vkDestroyImage(device, i, 0) : EndIf
  avkAnswerMemory(*pMemoryRequirements)
EndProcedure
Procedure vkGetDeviceImageSparseMemoryRequirements(device.i, *pInfo, *pSparseMemoryRequirementCount, *pSparseMemoryRequirements)
  PokeL(*pSparseMemoryRequirementCount, 0)
EndProcedure
Procedure.i vkBindBufferMemory2(device.i, bindInfoCount.i, *pBindInfos)
  bindInfoCount = bindInfoCount & $FFFFFFFF
  Define k.i, rc.i, all.i, *b.VkBindBufferMemoryInfo
  For k = 0 To bindInfoCount - 1
    *b = *pBindInfos + k * SizeOf(VkBindBufferMemoryInfo) : rc = vkBindBufferMemory(device, *b\buffer, *b\memory, *b\memoryOffset) : If rc <> #VK_SUCCESS : all = rc : EndIf
  Next
  ProcedureReturn all
EndProcedure
Procedure.i vkBindImageMemory2(device.i, bindInfoCount.i, *pBindInfos)
  bindInfoCount = bindInfoCount & $FFFFFFFF
  Define k.i, rc.i, all.i, *b.VkBindImageMemoryInfo
  For k = 0 To bindInfoCount - 1
    *b = *pBindInfos + k * SizeOf(VkBindImageMemoryInfo) : rc = vkBindImageMemory(device, *b\image, *b\memory, *b\memoryOffset) : If rc <> #VK_SUCCESS : all = rc : EndIf
  Next
  ProcedureReturn all
EndProcedure
; The chip's own address, which the processor uses as well.
Procedure.q vkGetBufferDeviceAddress(device.i, *pInfo)
  ProcedureReturn AnvilVkBufferAddress(PeekI(*pInfo + 16))
EndProcedure
Procedure.q vkGetBufferOpaqueCaptureAddress(device.i, *pInfo)
  ProcedureReturn 0
EndProcedure
Procedure.q vkGetDeviceMemoryOpaqueCaptureAddress(device.i, *pInfo)
  ProcedureReturn 0
EndProcedure

; ----------------------------------------------------------------------
;  COPIES THAT TAKE ONE STRUCTURE. A region is the old one behind sType and pNext.
; ----------------------------------------------------------------------
Procedure.i avkOldRegions(*from, count.i, stride.i, bytes.i)
  Define block.i = avkHostAlloc(count * bytes + 8), k.i, at.i
  If block = 0 : ProcedureReturn 0 : EndIf
  at = avkHostAddress(block) : For k = 0 To count - 1 : avkCopyRecordedData(at + k * bytes, *from + k * stride + 16, bytes) : Next
  ProcedureReturn block
EndProcedure
Procedure.i avkNoRoom(commandBuffer.i)
  Define c.i = avkCmdSlot(commandBuffer) : If c : avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "No memory for the regions of a copy.") : EndIf
  ProcedureReturn 0
EndProcedure
Procedure vkCmdCopyBuffer2(commandBuffer.i, *pCopyBufferInfo.VkCopyBufferInfo2)
  Define *i.VkCopyBufferInfo2 = *pCopyBufferInfo, n.i = avkU32(@*i\regionCount), b.i = avkOldRegions(*i\pRegions, n, SizeOf(VkBufferCopy2), SizeOf(VkBufferCopy)) : If b = 0 : avkNoRoom(commandBuffer) : ProcedureReturn : EndIf
  vkCmdCopyBuffer(commandBuffer, *i\srcBuffer, *i\dstBuffer, n, avkHostAddress(b)) : avkHostFree(b)
EndProcedure
Procedure vkCmdCopyImage2(commandBuffer.i, *pCopyImageInfo.VkCopyImageInfo2)
  Define *i.VkCopyImageInfo2 = *pCopyImageInfo, n.i = avkU32(@*i\regionCount), b.i = avkOldRegions(*i\pRegions, n, SizeOf(VkImageCopy2), SizeOf(VkImageCopy)) : If b = 0 : avkNoRoom(commandBuffer) : ProcedureReturn : EndIf
  vkCmdCopyImage(commandBuffer, *i\srcImage, *i\srcImageLayout, *i\dstImage, *i\dstImageLayout, n, avkHostAddress(b)) : avkHostFree(b)
EndProcedure
Procedure vkCmdCopyBufferToImage2(commandBuffer.i, *pCopyBufferToImageInfo.VkCopyBufferToImageInfo2)
  Define *i.VkCopyBufferToImageInfo2 = *pCopyBufferToImageInfo, n.i = avkU32(@*i\regionCount), b.i = avkOldRegions(*i\pRegions, n, SizeOf(VkBufferImageCopy2), SizeOf(VkBufferImageCopy)) : If b = 0 : avkNoRoom(commandBuffer) : ProcedureReturn : EndIf
  vkCmdCopyBufferToImage(commandBuffer, *i\srcBuffer, *i\dstImage, *i\dstImageLayout, n, avkHostAddress(b)) : avkHostFree(b)
EndProcedure
Procedure vkCmdCopyImageToBuffer2(commandBuffer.i, *pCopyImageToBufferInfo.VkCopyImageToBufferInfo2)
  Define *i.VkCopyImageToBufferInfo2 = *pCopyImageToBufferInfo, n.i = avkU32(@*i\regionCount), b.i = avkOldRegions(*i\pRegions, n, SizeOf(VkBufferImageCopy2), SizeOf(VkBufferImageCopy)) : If b = 0 : avkNoRoom(commandBuffer) : ProcedureReturn : EndIf
  vkCmdCopyImageToBuffer(commandBuffer, *i\srcImage, *i\srcImageLayout, *i\dstBuffer, n, avkHostAddress(b)) : avkHostFree(b)
EndProcedure
Procedure vkCmdBlitImage2(commandBuffer.i, *pBlitImageInfo.VkBlitImageInfo2)
  Define *i.VkBlitImageInfo2 = *pBlitImageInfo, n.i = avkU32(@*i\regionCount), b.i = avkOldRegions(*i\pRegions, n, SizeOf(VkImageBlit2), SizeOf(VkImageBlit)) : If b = 0 : avkNoRoom(commandBuffer) : ProcedureReturn : EndIf
  vkCmdBlitImage(commandBuffer, *i\srcImage, *i\srcImageLayout, *i\dstImage, *i\dstImageLayout, n, avkHostAddress(b), *i\filter) : avkHostFree(b)
EndProcedure
Procedure vkCmdResolveImage2(commandBuffer.i, *pResolveImageInfo.VkResolveImageInfo2)
  Define *i.VkResolveImageInfo2 = *pResolveImageInfo, n.i = avkU32(@*i\regionCount), b.i = avkOldRegions(*i\pRegions, n, SizeOf(VkImageResolve2), SizeOf(VkImageResolve)) : If b = 0 : avkNoRoom(commandBuffer) : ProcedureReturn : EndIf
  vkCmdResolveImage(commandBuffer, *i\srcImage, *i\srcImageLayout, *i\dstImage, *i\dstImageLayout, n, avkHostAddress(b)) : avkHostFree(b)
EndProcedure

; ----------------------------------------------------------------------
;  DESCRIPTORS
; ----------------------------------------------------------------------
Procedure vkGetDescriptorSetLayoutSupport(device.i, *pCreateInfo.VkDescriptorSetLayoutCreateInfo, *pSupport)
  Define k.i, n.i, *b.VkDescriptorSetLayoutBinding, *v = avkNext(*pSupport, #VK_STRUCTURE_TYPE_DESCRIPTOR_SET_VARIABLE_DESCRIPTOR_COUNT_LAYOUT_SUPPORT)
  For k = 0 To avkU32(@*pCreateInfo\bindingCount) - 1
    *b = *pCreateInfo\pBindings + k * SizeOf(VkDescriptorSetLayoutBinding)
    If avkU32(@*b\descriptorType) = #VK_DESCRIPTOR_TYPE_INLINE_UNIFORM_BLOCK : n = n + 1 : If avkU32(@*b\descriptorCount) > #ANVIL_VK_INLINE_BYTES : n = #ANVIL_VK_MAX_DESCRIPTORS : EndIf : Else : n = n + avkU32(@*b\descriptorCount) : EndIf
  Next
  PokeL(*pSupport + 16, Bool(n <= #ANVIL_VK_MAX_DESCRIPTORS / 4 And avkU32(@*pCreateInfo\bindingCount) <= #ANVIL_VK_MAX_SET_BINDINGS)) : If *v : PokeL(*v + 16, 0) : EndIf
EndProcedure

; An update template: its entries in a host block.
Structure AvkTemplate Align #PB_Structure_AlignC
  generation.i : device.i : block.i : count.i
EndStructure
#ANVIL_VK_MAX_TEMPLATES = 512
Global Dim avkTemplates.AvkTemplate[#ANVIL_VK_MAX_TEMPLATES + 1]
Procedure.i avkTemplateOf(h.i)
  Define s.i = avkTokenShape(h, #ANVIL_VK_TYPE_UPDATE_TEMPLATE, #ANVIL_VK_MAX_TEMPLATES)
  If s : If avkTemplates[s]\device = 0 Or avkTemplates[s]\generation <> avkTokenGen(h) : ProcedureReturn 0 : EndIf : EndIf
  ProcedureReturn s
EndProcedure
Procedure.i vkCreateDescriptorUpdateTemplate(device.i, *pCreateInfo.VkDescriptorUpdateTemplateCreateInfo, *pAllocator, *pDescriptorUpdateTemplate)
  Define d.i = avkDevSlot(device), s.i = 1, n.i = avkU32(@*pCreateInfo\descriptorUpdateEntryCount)
  PokeI(*pDescriptorUpdateTemplate, 0) : If d = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkU32(@*pCreateInfo\templateType) <> #VK_DESCRIPTOR_UPDATE_TEMPLATE_TYPE_DESCRIPTOR_SET Or n < 1 : ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateDescriptorUpdateTemplate makes templates for descriptor sets, with at least one entry.") : EndIf
  While s <= #ANVIL_VK_MAX_TEMPLATES And avkTemplates[s]\device : s = s + 1 : Wend : If s > #ANVIL_VK_MAX_TEMPLATES : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
  avkTemplates[s]\block = avkHostAlloc(n * SizeOf(VkDescriptorUpdateTemplateEntry)) : If avkTemplates[s]\block = 0 : ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY : EndIf
  avkCopyRecordedData(avkHostAddress(avkTemplates[s]\block), *pCreateInfo\pDescriptorUpdateEntries, n * SizeOf(VkDescriptorUpdateTemplateEntry))
  avkTemplates[s]\count = n : avkTemplates[s]\device = d : avkTemplates[s]\generation = avkNextGen(avkTemplates[s]\generation)
  PokeI(*pDescriptorUpdateTemplate, avkToken(#ANVIL_VK_TYPE_UPDATE_TEMPLATE, s, avkTemplates[s]\generation))
  ProcedureReturn #VK_SUCCESS
EndProcedure
Procedure vkDestroyDescriptorUpdateTemplate(device.i, descriptorUpdateTemplate.i, *pAllocator)
  Define s.i = avkTemplateOf(descriptorUpdateTemplate)
  If s : avkHostFree(avkTemplates[s]\block) : avkTemplates[s]\device = 0 : EndIf
EndProcedure
Procedure vkUpdateDescriptorSetWithTemplate(device.i, descriptorSet.i, descriptorUpdateTemplate.i, *pData)
  Define s.i = avkTemplateOf(descriptorUpdateTemplate), k.i, j.i, *e.VkDescriptorUpdateTemplateEntry, w.VkWriteDescriptorSet, inline.VkWriteDescriptorSetInlineUniformBlock, type.i, b.i, at.i, *from
  If s = 0 : avkFault(#ANVIL_VK_ERR_HANDLE, "vkUpdateDescriptorSetWithTemplate was given a template that is not live.") : ProcedureReturn : EndIf
  w\sType = #VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET : w\dstSet = descriptorSet
  For k = 0 To avkTemplates[s]\count - 1
    *e = avkHostAddress(avkTemplates[s]\block) + k * SizeOf(VkDescriptorUpdateTemplateEntry) : type = avkU32(@*e\descriptorType) : *from = *pData + *e\offset
    w\dstBinding = *e\dstBinding : w\dstArrayElement = *e\dstArrayElement : w\descriptorType = type : w\pNext = 0 : w\descriptorCount = 1
    If type = #VK_DESCRIPTOR_TYPE_INLINE_UNIFORM_BLOCK
      inline\sType = #VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET_INLINE_UNIFORM_BLOCK : inline\dataSize = *e\descriptorCount : inline\pData = *from : w\pNext = @inline : w\descriptorCount = *e\descriptorCount
      vkUpdateDescriptorSets(device, 1, @w, 0, 0) : Continue
    EndIf
    For j = 0 To avkU32(@*e\descriptorCount) - 1
      w\pBufferInfo = 0 : w\pImageInfo = 0 : w\pTexelBufferView = 0
      If avkIsBufferDescriptor(type) : w\pBufferInfo = *from : ElseIf avkIsTexelDescriptor(type) : w\pTexelBufferView = *from : Else : w\pImageInfo = *from : EndIf
      b = avkU32(@*e\dstBinding) : at = avkU32(@*e\dstArrayElement) + j : avkDescRunOn(descriptorSet, @b, @at)
      w\dstBinding = b : w\dstArrayElement = at : vkUpdateDescriptorSets(device, 1, @w, 0, 0) : *from = *from + *e\stride
    Next
  Next
EndProcedure

; ----------------------------------------------------------------------
;  WHAT THIS DEVICE DOES NOT CONVERT: images of brightness and color
; ----------------------------------------------------------------------
Procedure.i vkCreateSamplerYcbcrConversion(device.i, *pCreateInfo, *pAllocator, *pYcbcrConversion)
  PokeI(*pYcbcrConversion, 0)
  ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "vkCreateSamplerYcbcrConversion needs the feature samplerYcbcrConversion, which this device does not have.")
EndProcedure
Procedure vkDestroySamplerYcbcrConversion(device.i, ycbcrConversion.i, *pAllocator)
EndProcedure

; ----------------------------------------------------------------------
;  PRIVATE DATA: 64 bits for any object, by its kind and handle.
;
;  A value is found by a hash of slot and object, and a slot's values are
;  chained, so that destroying it costs what it holds. A value whose object is
;  gone stays until its slot goes, until the table is full, or until a handle
;  is about to come round again (avkNextGen): then one walk drops them all.
; ----------------------------------------------------------------------
Structure AvkPrivate Align #PB_Structure_AlignC
  slot.i : object.i : value.q              ; slot 0: free
  kind.i : device.l : hashNext.l           ; hashNext chains the free ones too
  slotNext.i
EndStructure
#ANVIL_VK_PRIVATE_SLOTS = 1024 : #ANVIL_VK_PRIVATE_VALUES = 16384 : #ANVIL_VK_PRIVATE_HEADS = 16384
Global Dim avkPrivateLive.i[#ANVIL_VK_PRIVATE_SLOTS + 1]
Global Dim avkPrivateGen.i[#ANVIL_VK_PRIVATE_SLOTS + 1]
Global Dim avkPrivateFirst.l[#ANVIL_VK_PRIVATE_SLOTS + 1]
Global Dim avkPrivateHead.l[#ANVIL_VK_PRIVATE_HEADS]
Global Dim avkPrivate.AvkPrivate[#ANVIL_VK_PRIVATE_VALUES + 1]
Global avkPrivateHigh.i, avkPrivateFree.i
Procedure.i avkPrivateSlotOf(h.i)
  Define s.i = avkTokenShape(h, #ANVIL_VK_TYPE_PRIVATE_SLOT, #ANVIL_VK_PRIVATE_SLOTS)
  If s = 0 : ProcedureReturn 0 : EndIf
  If avkPrivateLive[s] = 0 Or avkPrivateGen[s] <> avkTokenGen(h) : ProcedureReturn 0 : EndIf
  ProcedureReturn s
EndProcedure
Procedure.i avkPrivateHashOf(slot.i, object.i, kind.i)
  ProcedureReturn (((object * 2654435761) >> 20) ! ((slot * 2246822519) >> 18) ! kind) & (#ANVIL_VK_PRIVATE_HEADS - 1)
EndProcedure
Procedure.i avkPrivateFind(slot.i, object.i, kind.i)
  Define k.i = avkPrivateHead[avkPrivateHashOf(slot, object, kind)]
  While k
    If avkPrivate[k]\object = object And avkPrivate[k]\slot = slot And avkPrivate[k]\kind = kind : Break : EndIf
    k = avkPrivate[k]\hashNext
  Wend
  ProcedureReturn k
EndProcedure
Procedure avkPrivateLink(k.i)
  Define h.i = avkPrivateHashOf(avkPrivate[k]\slot, avkPrivate[k]\object, avkPrivate[k]\kind), s.i = avkTokenSlot(avkPrivate[k]\slot)
  avkPrivate[k]\hashNext = avkPrivateHead[h] : avkPrivateHead[h] = k
  avkPrivate[k]\slotNext = avkPrivateFirst[s] : avkPrivateFirst[s] = k
EndProcedure
; Is the object a value was set for still there? A kind this does not know is.
Procedure.i avkPrivateAlive(kind.i, h.i, d.i)
  Select kind
    Case #VK_OBJECT_TYPE_INSTANCE : ProcedureReturn avkInstSlot(h)
    Case #VK_OBJECT_TYPE_PHYSICAL_DEVICE : ProcedureReturn avkPhysSlot(h)
    Case #VK_OBJECT_TYPE_DEVICE : ProcedureReturn avkDevSlot(h)
    Case #VK_OBJECT_TYPE_QUEUE : ProcedureReturn avkQueueSlot(h)
    Case #VK_OBJECT_TYPE_SEMAPHORE : ProcedureReturn avkSemaphoreSlot(h)
    Case #VK_OBJECT_TYPE_COMMAND_BUFFER : ProcedureReturn avkCmdSlot(h)
    Case #VK_OBJECT_TYPE_FENCE : ProcedureReturn avkFenceSlot(h)
    Case #VK_OBJECT_TYPE_DEVICE_MEMORY : ProcedureReturn avkMemSlot(h)
    Case #VK_OBJECT_TYPE_BUFFER : ProcedureReturn avkBufSlot(h)
    Case #VK_OBJECT_TYPE_IMAGE : ProcedureReturn avkImgSlot(h)
    Case #VK_OBJECT_TYPE_EVENT : ProcedureReturn avkEventSlot(h)
    Case #VK_OBJECT_TYPE_QUERY_POOL : ProcedureReturn avkQuerySlot(h, d)
    Case #VK_OBJECT_TYPE_BUFFER_VIEW : ProcedureReturn avkBufferViewSlot(h)
    Case #VK_OBJECT_TYPE_IMAGE_VIEW : ProcedureReturn avkIvSlot(h)
    Case #VK_OBJECT_TYPE_SHADER_MODULE : ProcedureReturn avkShSlot(h)
    Case #VK_OBJECT_TYPE_PIPELINE_CACHE : ProcedureReturn avkCacheSlot(h)
    Case #VK_OBJECT_TYPE_PIPELINE_LAYOUT : ProcedureReturn avkLaySlot(h)
    Case #VK_OBJECT_TYPE_RENDER_PASS : ProcedureReturn avkPassOf(h)
    Case #VK_OBJECT_TYPE_PIPELINE : ProcedureReturn Bool(avkPipeSlot(h) Or avkGpOf(h))
    Case #VK_OBJECT_TYPE_DESCRIPTOR_SET_LAYOUT : ProcedureReturn avkDslSlot(h)
    Case #VK_OBJECT_TYPE_SAMPLER : ProcedureReturn avkSamplerSlot(h)
    Case #VK_OBJECT_TYPE_DESCRIPTOR_POOL : ProcedureReturn avkDpSlot(h)
    Case #VK_OBJECT_TYPE_DESCRIPTOR_SET : ProcedureReturn avkDsSlot(h)
    Case #VK_OBJECT_TYPE_FRAMEBUFFER : ProcedureReturn avkFrameOf(h)
    Case #VK_OBJECT_TYPE_COMMAND_POOL : ProcedureReturn avkPoolSlot(h)
    Case #VK_OBJECT_TYPE_DESCRIPTOR_UPDATE_TEMPLATE : ProcedureReturn avkTemplateOf(h)
    Case #VK_OBJECT_TYPE_PRIVATE_DATA_SLOT : ProcedureReturn avkPrivateSlotOf(h)
  EndSelect
  ProcedureReturn 1
EndProcedure
; Every value of an object that is gone goes; the chains are made anew.
Procedure avkPrivateSweep()
  Define k.i
  If avkPrivateHigh = 0 : ProcedureReturn : EndIf
  For k = 0 To #ANVIL_VK_PRIVATE_HEADS - 1 : avkPrivateHead[k] = 0 : Next
  For k = 0 To #ANVIL_VK_PRIVATE_SLOTS : avkPrivateFirst[k] = 0 : Next
  avkPrivateFree = 0
  For k = 1 To avkPrivateHigh
    If avkPrivate[k]\slot : If avkPrivateAlive(avkPrivate[k]\kind, avkPrivate[k]\object, avkPrivate[k]\device) = 0 : avkPrivate[k]\slot = 0 : EndIf : EndIf
    If avkPrivate[k]\slot : avkPrivateLink(k) : Else : avkPrivate[k]\hashNext = avkPrivateFree : avkPrivateFree = k : EndIf
  Next
EndProcedure
Procedure.i vkCreatePrivateDataSlot(device.i, *pCreateInfo, *pAllocator, *pPrivateDataSlot)
  Define s.i
  PokeI(*pPrivateDataSlot, 0) : If avkDevSlot(device) = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  s = avkPlace(16, @avkPrivateLive[0], SizeOf(.i), #ANVIL_VK_PRIVATE_SLOTS) : If s > #ANVIL_VK_PRIVATE_SLOTS : ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY : EndIf
  avkPrivateLive[s] = 1 : avkPrivateGen[s] = avkNextGen(avkPrivateGen[s]) : PokeI(*pPrivateDataSlot, avkToken(#ANVIL_VK_TYPE_PRIVATE_SLOT, s, avkPrivateGen[s]))
  ProcedureReturn #VK_SUCCESS
EndProcedure
Procedure vkDestroyPrivateDataSlot(device.i, privateDataSlot.i, *pAllocator)
  Define s.i = avkPrivateSlotOf(privateDataSlot), k.i, n.i, p.i, h.i
  If s = 0 : ProcedureReturn : EndIf
  k = avkPrivateFirst[s] : avkPrivateFirst[s] = 0
  While k
    n = avkPrivate[k]\slotNext
    h = avkPrivateHashOf(avkPrivate[k]\slot, avkPrivate[k]\object, avkPrivate[k]\kind) : p = avkPrivateHead[h]
    If p = k
      avkPrivateHead[h] = avkPrivate[k]\hashNext
    Else
      While avkPrivate[p]\hashNext <> k : p = avkPrivate[p]\hashNext : Wend
      avkPrivate[p]\hashNext = avkPrivate[k]\hashNext
    EndIf
    avkPrivate[k]\slot = 0 : avkPrivate[k]\hashNext = avkPrivateFree : avkPrivateFree = k : k = n
  Wend
  avkPrivateLive[s] = 0
EndProcedure
Procedure.i vkSetPrivateData(device.i, objectType.i, objectHandle.i, privateDataSlot.i, dataValue.q)
  objectType = objectType & $FFFFFFFF
  Define k.i = avkPrivateFind(privateDataSlot, objectHandle, objectType)
  If k = 0
    If avkPrivateSlotOf(privateDataSlot) = 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "vkSetPrivateData was given a slot that is not live.") : EndIf
    If avkPrivateFree = 0 And avkPrivateHigh = #ANVIL_VK_PRIVATE_VALUES : avkPrivateSweep() : EndIf
    If avkPrivateFree
      k = avkPrivateFree : avkPrivateFree = avkPrivate[k]\hashNext
    ElseIf avkPrivateHigh < #ANVIL_VK_PRIVATE_VALUES
      avkPrivateHigh = avkPrivateHigh + 1 : k = avkPrivateHigh
    Else
      ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY
    EndIf
    avkPrivate[k]\slot = privateDataSlot : avkPrivate[k]\object = objectHandle : avkPrivate[k]\kind = objectType : avkPrivate[k]\device = avkDevSlot(device)
    avkPrivateLink(k)
  EndIf
  avkPrivate[k]\value = dataValue
  ProcedureReturn #VK_SUCCESS
EndProcedure
Procedure vkGetPrivateData(device.i, objectType.i, objectHandle.i, privateDataSlot.i, *pData)
  Define k.i = avkPrivateFind(privateDataSlot, objectHandle, objectType & $FFFFFFFF)
  If k : PokeQ(*pData, avkPrivate[k]\value) : Else : PokeQ(*pData, 0) : EndIf
EndProcedure

; ----------------------------------------------------------------------
;  RENDER PASSES AND RENDERING WITHOUT THEM
; ----------------------------------------------------------------------
Procedure.i vkCreateRenderPass2(device.i, *pCreateInfo.VkRenderPassCreateInfo2, *pAllocator, *pRenderPass)
  PokeI(*pRenderPass, 0)
  ProcedureReturn avkGeneralPassCreate2(device, *pCreateInfo, *pRenderPass)
EndProcedure
Procedure vkCmdBeginRenderPass2(commandBuffer.i, *pRenderPassBegin, *pSubpassBeginInfo)
  vkCmdBeginRenderPass(commandBuffer, *pRenderPassBegin, avkCount(*pSubpassBeginInfo + 16))
EndProcedure
Procedure vkCmdNextSubpass2(commandBuffer.i, *pSubpassBeginInfo, *pSubpassEndInfo)
  vkCmdNextSubpass(commandBuffer, avkCount(*pSubpassBeginInfo + 16))
EndProcedure
Procedure vkCmdEndRenderPass2(commandBuffer.i, *pSubpassEndInfo)
  vkCmdEndRenderPass(commandBuffer)
EndProcedure
Procedure vkCmdBeginRendering(commandBuffer.i, *pRenderingInfo.VkRenderingInfo)
  avkGeneralBeginRendering(commandBuffer, *pRenderingInfo)
EndProcedure
Procedure vkCmdEndRendering(commandBuffer.i)
  avkGeneralEnd(commandBuffer)
EndProcedure
Procedure vkGetRenderingAreaGranularity(device.i, *pRenderingAreaInfo, *pGranularity)
  PokeL(*pGranularity, 1) : PokeL(*pGranularity + 4, 1)
EndProcedure

; ----------------------------------------------------------------------
;  DYNAMIC STATE
; ----------------------------------------------------------------------
Procedure vkCmdSetCullMode(commandBuffer.i, cullMode.i)
  cullMode = cullMode & $FFFFFFFF
  avkGeneralFixed(commandBuffer, OffsetOf(AnvilVkFixed\cull), cullMode)
EndProcedure
Procedure vkCmdSetFrontFace(commandBuffer.i, frontFace.i)
  frontFace = frontFace & $FFFFFFFF
  avkGeneralFixed(commandBuffer, OffsetOf(AnvilVkFixed\front), frontFace)
EndProcedure
Procedure vkCmdSetPrimitiveTopology(commandBuffer.i, primitiveTopology.i)
  primitiveTopology = primitiveTopology & $FFFFFFFF
  avkGeneralFixed(commandBuffer, OffsetOf(AnvilVkFixed\topology), primitiveTopology)
EndProcedure
Procedure vkCmdSetViewportWithCount(commandBuffer.i, viewportCount.i, *pViewports)
  viewportCount = viewportCount & $FFFFFFFF
  vkCmdSetViewport(commandBuffer, 0, viewportCount, *pViewports)
EndProcedure
Procedure vkCmdSetScissorWithCount(commandBuffer.i, scissorCount.i, *pScissors)
  scissorCount = scissorCount & $FFFFFFFF
  vkCmdSetScissor(commandBuffer, 0, scissorCount, *pScissors)
EndProcedure
Procedure vkCmdBindVertexBuffers2(commandBuffer.i, firstBinding.i, bindingCount.i, *pBuffers, *pOffsets, *pSizes, *pStrides)
  firstBinding = firstBinding & $FFFFFFFF : bindingCount = bindingCount & $FFFFFFFF
  avkGeneralVertexBuffers2(commandBuffer, firstBinding, bindingCount, *pBuffers, *pOffsets, *pSizes, *pStrides)
EndProcedure
Procedure vkCmdSetDepthTestEnable(commandBuffer.i, depthTestEnable.i)
  depthTestEnable = depthTestEnable & $FFFFFFFF
  avkGeneralFixed(commandBuffer, OffsetOf(AnvilVkFixed\depthTest), depthTestEnable)
EndProcedure
Procedure vkCmdSetDepthWriteEnable(commandBuffer.i, depthWriteEnable.i)
  depthWriteEnable = depthWriteEnable & $FFFFFFFF
  avkGeneralFixed(commandBuffer, OffsetOf(AnvilVkFixed\depthWrite), depthWriteEnable)
EndProcedure
Procedure vkCmdSetDepthCompareOp(commandBuffer.i, depthCompareOp.i)
  depthCompareOp = depthCompareOp & $FFFFFFFF
  avkGeneralFixed(commandBuffer, OffsetOf(AnvilVkFixed\depthCompare), depthCompareOp)
EndProcedure
Procedure vkCmdSetDepthBoundsTestEnable(commandBuffer.i, depthBoundsTestEnable.i)
  depthBoundsTestEnable = depthBoundsTestEnable & $FFFFFFFF
  Define c.i
  If depthBoundsTestEnable : c = avkCmdSlot(commandBuffer) : If c : avkCbFail(c, #VK_ERROR_FEATURE_NOT_PRESENT, "The depth bounds test needs the feature depthBounds, which this device does not have.") : EndIf : EndIf
EndProcedure
Procedure vkCmdSetStencilTestEnable(commandBuffer.i, stencilTestEnable.i)
  stencilTestEnable = stencilTestEnable & $FFFFFFFF
  avkGeneralFixed(commandBuffer, OffsetOf(AnvilVkFixed\stencilTest), stencilTestEnable)
EndProcedure
Procedure vkCmdSetStencilOp(commandBuffer.i, faceMask.i, failOp.i, passOp.i, depthFailOp.i, compareOp.i)
  faceMask = faceMask & $FFFFFFFF : failOp = failOp & $FFFFFFFF : passOp = passOp & $FFFFFFFF : depthFailOp = depthFailOp & $FFFFFFFF : compareOp = compareOp & $FFFFFFFF
  avkGeneralStencilOp(commandBuffer, faceMask, failOp, passOp, depthFailOp, compareOp)
EndProcedure
Procedure vkCmdSetRasterizerDiscardEnable(commandBuffer.i, rasterizerDiscardEnable.i)
  rasterizerDiscardEnable = rasterizerDiscardEnable & $FFFFFFFF
  avkGeneralFixed(commandBuffer, OffsetOf(AnvilVkFixed\discard), rasterizerDiscardEnable)
EndProcedure
Procedure vkCmdSetDepthBiasEnable(commandBuffer.i, depthBiasEnable.i)
  depthBiasEnable = depthBiasEnable & $FFFFFFFF
  avkGeneralFixed(commandBuffer, OffsetOf(AnvilVkFixed\biasOn), depthBiasEnable)
EndProcedure
Procedure vkCmdSetPrimitiveRestartEnable(commandBuffer.i, primitiveRestartEnable.i)
  primitiveRestartEnable = primitiveRestartEnable & $FFFFFFFF
  avkGeneralFixed(commandBuffer, OffsetOf(AnvilVkFixed\restart), primitiveRestartEnable)
EndProcedure

; ----------------------------------------------------------------------
;  DRAWS AND DISPATCHES
; ----------------------------------------------------------------------
Procedure avkCountedDraw(commandBuffer.i, indexed.i, buffer.i, offset.i, counter.i, counterAt.i, most.i, stride.i)
  Define c.i = avkCmdSlot(commandBuffer), before.i
  If c = 0 Or most = 0 : ProcedureReturn : EndIf
  before = avkCbOpTail[c]
  If (counterAt & 3) Or avkTransferBufferResolve(counter, avkPoolDev[avkCmdPool[c]], #VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT, counterAt, 4, 0) = 0 : avkCbFail(c, #ANVIL_VK_ERR_ARGS, "The number of indirect draws has to stand in a bound indirect buffer.") : ProcedureReturn : EndIf
  avkGeneralDraw(commandBuffer, indexed, 0, 0, 0, 0, 0, buffer, offset, most, stride)
  If avkCbOpTail[c] <> before And avkOpKind[avkCbOpTail[c]] = #ANVIL_VK_OP_DRAW : avkDraw[avkCbOpTail[c]]\counter = counter : avkDraw[avkCbOpTail[c]]\counterAt = counterAt : EndIf
EndProcedure
Procedure vkCmdDrawIndirectCount(commandBuffer.i, buffer.i, offset.i, countBuffer.i, countBufferOffset.i, maxDrawCount.i, stride.i)
  maxDrawCount = maxDrawCount & $FFFFFFFF : stride = stride & $FFFFFFFF
  avkCountedDraw(commandBuffer, 0, buffer, offset, countBuffer, countBufferOffset, maxDrawCount & $FFFFFFFF, stride & $FFFFFFFF)
EndProcedure
Procedure vkCmdDrawIndexedIndirectCount(commandBuffer.i, buffer.i, offset.i, countBuffer.i, countBufferOffset.i, maxDrawCount.i, stride.i)
  maxDrawCount = maxDrawCount & $FFFFFFFF : stride = stride & $FFFFFFFF
  avkCountedDraw(commandBuffer, 1, buffer, offset, countBuffer, countBufferOffset, maxDrawCount & $FFFFFFFF, stride & $FFFFFFFF)
EndProcedure
Procedure vkCmdDispatchBase(commandBuffer.i, baseGroupX.i, baseGroupY.i, baseGroupZ.i, groupCountX.i, groupCountY.i, groupCountZ.i)
  baseGroupX = baseGroupX & $FFFFFFFF : baseGroupY = baseGroupY & $FFFFFFFF : baseGroupZ = baseGroupZ & $FFFFFFFF : groupCountX = groupCountX & $FFFFFFFF : groupCountY = groupCountY & $FFFFFFFF : groupCountZ = groupCountZ & $FFFFFFFF
  Define c.i = avkCmdSlot(commandBuffer), before.i
  If c = 0 : ProcedureReturn : EndIf
  before = avkCbOpTail[c] : vkCmdDispatch(commandBuffer, groupCountX, groupCountY, groupCountZ)
  If avkCbOpTail[c] <> before And avkOpKind[avkCbOpTail[c]] = #ANVIL_VK_OP_DISPATCH
    avkDispatch[avkCbOpTail[c]]\base[0] = baseGroupX & $FFFFFFFF : avkDispatch[avkCbOpTail[c]]\base[1] = baseGroupY & $FFFFFFFF : avkDispatch[avkCbOpTail[c]]\base[2] = baseGroupZ & $FFFFFFFF
  EndIf
EndProcedure
Procedure vkResetQueryPool(device.i, queryPool.i, firstQuery.i, queryCount.i)
  firstQuery = firstQuery & $FFFFFFFF : queryCount = queryCount & $FFFFFFFF
  Define s.i = avkQuerySlot(queryPool, avkDevSlot(device)), row.i, k.i
  If avkQueryRange(s, firstQuery, queryCount) = 0 : avkFault(#ANVIL_VK_ERR_ARGS, "vkResetQueryPool was given queries the pool does not have.") : ProcedureReturn : EndIf
  row = avkInternalBase(avkQueryMemory[s]) + 16 * firstQuery : For k = 0 To queryCount - 1 : PokeI(row + k * 16, 0) : PokeI(row + k * 16 + 8, 0) : Next
EndProcedure

; ----------------------------------------------------------------------
;  SYNCHRONIZATION 2. Work here runs in order, one thing after the other, with all
;  caches cleaned in between: any barrier is a full one.
; ----------------------------------------------------------------------
Procedure vkCmdPipelineBarrier2(commandBuffer.i, *pDependencyInfo.VkDependencyInfo)
  avkGeneralBarrier(commandBuffer, 0, 0, 0, 0)
EndProcedure
Procedure vkCmdSetEvent2(commandBuffer.i, event.i, *pDependencyInfo)
  vkCmdSetEvent(commandBuffer, event, #VK_PIPELINE_STAGE_ALL_COMMANDS_BIT)
EndProcedure
Procedure vkCmdResetEvent2(commandBuffer.i, event.i, stageMask.i)
  vkCmdResetEvent(commandBuffer, event, #VK_PIPELINE_STAGE_ALL_COMMANDS_BIT)
EndProcedure
Procedure vkCmdWaitEvents2(commandBuffer.i, eventCount.i, *pEvents, *pDependencyInfos)
  eventCount = eventCount & $FFFFFFFF
  vkCmdWaitEvents(commandBuffer, eventCount, *pEvents, #VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, #VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, 0, 0, 0, 0, 0, 0)
EndProcedure
Procedure vkCmdWriteTimestamp2(commandBuffer.i, stage.i, queryPool.i, query.i)
  query = query & $FFFFFFFF
  vkCmdWriteTimestamp(commandBuffer, #VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT, queryPool, query)
EndProcedure
Procedure.i vkQueueSubmit2(queue.i, submitCount.i, *pSubmits, fence.i)
  submitCount = submitCount & $FFFFFFFF
  Define k.i, j.i, *s.VkSubmitInfo2, *m.VkSemaphoreSubmitInfo, *c.VkCommandBufferSubmitInfo, old.VkSubmitInfo, times.VkTimelineSemaphoreSubmitInfo, w.i, n.i, g.i, block.i, at.i, rc.i
  If submitCount = 0 : ProcedureReturn vkQueueSubmit(queue, 0, 0, fence) : EndIf
  For k = 0 To submitCount - 1
    *s = *pSubmits + k * SizeOf(VkSubmitInfo2) : w = avkU32(@*s\waitSemaphoreInfoCount) : n = avkU32(@*s\commandBufferInfoCount) : g = avkU32(@*s\signalSemaphoreInfoCount)
    block = avkHostAlloc((w + g) * 16 + n * 8 + w * 4 + 16) : If block = 0 : ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY : EndIf
    ; Semaphores, their values, command buffers and stages, one array after the other.
    at = avkHostAddress(block)
    For j = 0 To w - 1 : *m = *s\pWaitSemaphoreInfos + j * SizeOf(VkSemaphoreSubmitInfo) : PokeI(at + j * 8, *m\semaphore) : PokeQ(at + (w + g + j) * 8, *m\value) : PokeL(at + (w + g) * 16 + n * 8 + j * 4, #VK_PIPELINE_STAGE_ALL_COMMANDS_BIT) : Next
    For j = 0 To g - 1 : *m = *s\pSignalSemaphoreInfos + j * SizeOf(VkSemaphoreSubmitInfo) : PokeI(at + (w + j) * 8, *m\semaphore) : PokeQ(at + (w + g + w + j) * 8, *m\value) : Next
    For j = 0 To n - 1 : *c = *s\pCommandBufferInfos + j * SizeOf(VkCommandBufferSubmitInfo) : PokeI(at + (w + g) * 16 + j * 8, *c\commandBuffer) : Next
    times\sType = #VK_STRUCTURE_TYPE_TIMELINE_SEMAPHORE_SUBMIT_INFO : times\waitSemaphoreValueCount = w : times\pWaitSemaphoreValues = at + (w + g) * 8 : times\signalSemaphoreValueCount = g : times\pSignalSemaphoreValues = at + (w + g + w) * 8
    old\sType = #VK_STRUCTURE_TYPE_SUBMIT_INFO : old\pNext = @times : old\waitSemaphoreCount = w : old\pWaitSemaphores = at : old\pWaitDstStageMask = at + (w + g) * 16 + n * 8
    old\commandBufferCount = n : old\pCommandBuffers = at + (w + g) * 16 : old\signalSemaphoreCount = g : old\pSignalSemaphores = at + w * 8
    j = 0 : If k = submitCount - 1 : j = fence : EndIf
    rc = vkQueueSubmit(queue, 1, @old, j) : avkHostFree(block) : If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  Next
  ProcedureReturn #VK_SUCCESS
EndProcedure

; ----------------------------------------------------------------------
;  TIMELINE SEMAPHORES (vk_submit_batch.pbi has their half of a submission)
; ----------------------------------------------------------------------
Procedure.i vkGetSemaphoreCounterValue(device.i, semaphore.i, *pValue)
  Define s.i = avkSemaphoreSlot(semaphore)
  If s = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  avkTimelineGoOn() : PokeQ(*pValue, avkSemValue[s])
  ProcedureReturn #VK_SUCCESS
EndProcedure
Procedure.i vkSignalSemaphore(device.i, *pSignalInfo)
  Define s.i = avkSemaphoreSlot(PeekI(*pSignalInfo + 16))
  If s = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkSemTimeline[s] = 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkSignalSemaphore was given a binary semaphore.") : EndIf
  avkSemValue[s] = PeekQ(*pSignalInfo + 24) : avkTimelineGoOn()
  ProcedureReturn #VK_SUCCESS
EndProcedure
Procedure.i vkWaitSemaphores(device.i, *pWaitInfo.VkSemaphoreWaitInfo, timeout.i)
  Define k.i, n.i = avkU32(@*pWaitInfo\semaphoreCount), done.i, s.i, start.i = avkBackendTicksUs(), us.i = timeout / 1000
  If timeout < 0 : us = $7FFFFFFFFFFFFFF : EndIf
  Repeat
    avkTimelineGoOn() : done = 0
    For k = 0 To n - 1
      s = avkSemaphoreSlot(PeekI(*pWaitInfo\pSemaphores + k * 8)) : If s = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
      If avkTimelineReached(avkSemValue[s], PeekQ(*pWaitInfo\pValues + k * 8)) : done = done + 1 : EndIf
    Next
    If done = n Or (done And (*pWaitInfo\flags & #VK_SEMAPHORE_WAIT_ANY_BIT)) : ProcedureReturn #VK_SUCCESS : EndIf
    If avkBackendTicksUs() - start >= us : ProcedureReturn #VK_TIMEOUT : EndIf
  ForEver
EndProcedure

; ----------------------------------------------------------------------
;  EXTENSIONS OF OLD THAT ARE VULKAN NOW
; ----------------------------------------------------------------------
XIncludeFile "Anvil/Graphics/Vulkan/vk_extensions.pbi"
CompilerIf #ANVIL_VK_GENERAL = 1
; Extensions first to last, and the one of surfaces, the way the enumerating functions answer.
Procedure.i avkListExtensions(first.i, last.i, surface.i, *count, *out)
  Define k.i, n.i, room.i = PeekL(*count) & $FFFFFFFF, name.i, version.i, at.i, i.i
  For k = first To last + 1
    If k > last : name = 0 : If surface : name = avkSurfaceExtensionName() : version = #VK_KHR_SURFACE_SPEC_VERSION : EndIf
    Else : name = 0 : If avkExtensionThere(k) : name = avkExtensionName(k) : version = PeekA(?avkExtensionVersions + k) : EndIf : EndIf
    If name
      If *out And n < room
        at = *out + n * SizeOf(VkExtensionProperties)
        For i = 0 To SizeOf(VkExtensionProperties) - 4 Step 4 : PokeL(at + i, 0) : Next
        i = 0 : While PeekA(name + i) : PokeA(at + i, PeekA(name + i)) : i = i + 1 : Wend
        PokeL(at + OffsetOf(VkExtensionProperties\specVersion), version)
      EndIf
      n = n + 1
    EndIf
  Next
  If *out And n > room : PokeL(*count, room) : ProcedureReturn #VK_INCOMPLETE : EndIf
  PokeL(*count, n) : ProcedureReturn #VK_SUCCESS
EndProcedure
; One bit in *bits for each name of a list that is among extensions first to last; *surface
; counts the one of surfaces. 0 if a name is none of them.
Procedure.i avkWantExtensions(count.i, *names, first.i, last.i, *bits, *surface)
  Define i.i, k.i, name.i, mask.i
  If count And *names = 0 : ProcedureReturn 0 : EndIf
  For i = 0 To count - 1
    name = PeekI(*names + i * 8) : k = first
    While k <= last And avkApiNameEquals(name, avkExtensionName(k), #VK_MAX_EXTENSION_NAME_SIZE) = 0 : k = k + 1 : Wend
    If k <= last
      If avkExtensionThere(k) = 0 : ProcedureReturn 0 : EndIf
      mask = mask | (1 << (k - first))
    ElseIf *surface And avkApiNameEquals(name, avkSurfaceExtensionName(), #VK_MAX_EXTENSION_NAME_SIZE) : PokeI(*surface, 1)
    Else : ProcedureReturn 0 : EndIf
  Next
  PokeI(*bits, mask) : ProcedureReturn 1
EndProcedure
Procedure.i avkListInstanceExtensions(*count, *out) : ProcedureReturn avkListExtensions(#ANVIL_VK_DEVICE_EXTENSIONS, #ANVIL_VK_EXTENSIONS - 1, 1, *count, *out) : EndProcedure
Procedure.i avkListDeviceExtensions(*count, *out) : ProcedureReturn avkListExtensions(0, #ANVIL_VK_DEVICE_EXTENSIONS - 1, 0, *count, *out) : EndProcedure
Procedure.i avkWantInstanceExtensions(count.i, *names, *bits, *surface) : ProcedureReturn avkWantExtensions(count, *names, #ANVIL_VK_DEVICE_EXTENSIONS, #ANVIL_VK_EXTENSIONS - 1, *bits, *surface) : EndProcedure
Procedure.i avkWantDeviceExtensions(count.i, *names, *bits) : ProcedureReturn avkWantExtensions(count, *names, 0, #ANVIL_VK_DEVICE_EXTENSIONS - 1, *bits, 0) : EndProcedure
CompilerEndIf
