; Written by tools/build_vulkan_extensions.py from the Vulkan registry: the extensions that Vulkan 1.1 to 1.3
; took over and this driver has, for programs that ask for them by name, and their functions, which are the
; core ones with three letters more. The registry is MIT licensed (licenses/Khronos-Vulkan-Registry-MIT.txt).
; SPDX-License-Identifier: MIT
CompilerIf #ANVIL_VK_GENERAL = 1
#ANVIL_VK_DEVICE_EXTENSIONS = 58                 ; the first ones; those of an instance follow
#ANVIL_VK_EXTENSIONS = 63
DataSection
avkExtensionVersions:
  Data.a 1,1,1,1,1,1,3,1,1,4,1,1,1,1,1,1,2,1,1,1,2,1,1,2,1,1,3,14,1,1,1,1,4,1,1,1,1,1,1,1,2,1,1,3,1,2,1,1,1,3,1,1,2,1,1,1,2,1,1,1,1,1,2
EndDataSection
Procedure.i avkExtensionName(k.i)
  Select k
    Case 0 : ProcedureReturn "VK_KHR_16bit_storage"
    Case 1 : ProcedureReturn "VK_KHR_8bit_storage"
    Case 2 : ProcedureReturn "VK_KHR_bind_memory2"
    Case 3 : ProcedureReturn "VK_KHR_buffer_device_address"
    Case 4 : ProcedureReturn "VK_KHR_copy_commands2"
    Case 5 : ProcedureReturn "VK_KHR_create_renderpass2"
    Case 6 : ProcedureReturn "VK_KHR_dedicated_allocation"
    Case 7 : ProcedureReturn "VK_KHR_depth_stencil_resolve"
    Case 8 : ProcedureReturn "VK_KHR_descriptor_update_template"
    Case 9 : ProcedureReturn "VK_KHR_device_group"
    Case 10 : ProcedureReturn "VK_KHR_draw_indirect_count"
    Case 11 : ProcedureReturn "VK_KHR_driver_properties"
    Case 12 : ProcedureReturn "VK_KHR_dynamic_rendering"
    Case 13 : ProcedureReturn "VK_KHR_external_fence"
    Case 14 : ProcedureReturn "VK_KHR_external_memory"
    Case 15 : ProcedureReturn "VK_KHR_external_semaphore"
    Case 16 : ProcedureReturn "VK_KHR_format_feature_flags2"
    Case 17 : ProcedureReturn "VK_KHR_get_memory_requirements2"
    Case 18 : ProcedureReturn "VK_KHR_image_format_list"
    Case 19 : ProcedureReturn "VK_KHR_imageless_framebuffer"
    Case 20 : ProcedureReturn "VK_KHR_maintenance1"
    Case 21 : ProcedureReturn "VK_KHR_maintenance2"
    Case 22 : ProcedureReturn "VK_KHR_maintenance3"
    Case 23 : ProcedureReturn "VK_KHR_maintenance4"
    Case 24 : ProcedureReturn "VK_KHR_multiview"
    Case 25 : ProcedureReturn "VK_KHR_relaxed_block_layout"
    Case 26 : ProcedureReturn "VK_KHR_sampler_mirror_clamp_to_edge"
    Case 27 : ProcedureReturn "VK_KHR_sampler_ycbcr_conversion"
    Case 28 : ProcedureReturn "VK_KHR_separate_depth_stencil_layouts"
    Case 29 : ProcedureReturn "VK_KHR_shader_atomic_int64"
    Case 30 : ProcedureReturn "VK_KHR_shader_draw_parameters"
    Case 31 : ProcedureReturn "VK_KHR_shader_float16_int8"
    Case 32 : ProcedureReturn "VK_KHR_shader_float_controls"
    Case 33 : ProcedureReturn "VK_KHR_shader_integer_dot_product"
    Case 34 : ProcedureReturn "VK_KHR_shader_non_semantic_info"
    Case 35 : ProcedureReturn "VK_KHR_shader_subgroup_extended_types"
    Case 36 : ProcedureReturn "VK_KHR_shader_terminate_invocation"
    Case 37 : ProcedureReturn "VK_KHR_spirv_1_4"
    Case 38 : ProcedureReturn "VK_KHR_storage_buffer_storage_class"
    Case 39 : ProcedureReturn "VK_KHR_synchronization2"
    Case 40 : ProcedureReturn "VK_KHR_timeline_semaphore"
    Case 41 : ProcedureReturn "VK_KHR_uniform_buffer_standard_layout"
    Case 42 : ProcedureReturn "VK_KHR_variable_pointers"
    Case 43 : ProcedureReturn "VK_KHR_vulkan_memory_model"
    Case 44 : ProcedureReturn "VK_KHR_zero_initialize_workgroup_memory"
    Case 45 : ProcedureReturn "VK_EXT_descriptor_indexing"
    Case 46 : ProcedureReturn "VK_EXT_host_query_reset"
    Case 47 : ProcedureReturn "VK_EXT_image_robustness"
    Case 48 : ProcedureReturn "VK_EXT_inline_uniform_block"
    Case 49 : ProcedureReturn "VK_EXT_pipeline_creation_cache_control"
    Case 50 : ProcedureReturn "VK_EXT_pipeline_creation_feedback"
    Case 51 : ProcedureReturn "VK_EXT_private_data"
    Case 52 : ProcedureReturn "VK_EXT_sampler_filter_minmax"
    Case 53 : ProcedureReturn "VK_EXT_scalar_block_layout"
    Case 54 : ProcedureReturn "VK_EXT_separate_stencil_usage"
    Case 55 : ProcedureReturn "VK_EXT_shader_demote_to_helper_invocation"
    Case 56 : ProcedureReturn "VK_EXT_subgroup_size_control"
    Case 57 : ProcedureReturn "VK_EXT_tooling_info"
    Case 58 : ProcedureReturn "VK_KHR_device_group_creation"
    Case 59 : ProcedureReturn "VK_KHR_external_fence_capabilities"
    Case 60 : ProcedureReturn "VK_KHR_external_memory_capabilities"
    Case 61 : ProcedureReturn "VK_KHR_external_semaphore_capabilities"
    Case 62 : ProcedureReturn "VK_KHR_get_physical_device_properties2"
  EndSelect
  ProcedureReturn 0
EndProcedure
; An extension is there with the feature it is about.
Procedure.i avkExtensionThere(k.i)
  avkNewerFill()
  Select k
    Case 0 : ProcedureReturn avkF11\storageBuffer16BitAccess
    Case 1 : ProcedureReturn avkF12\storageBuffer8BitAccess
    Case 3 : ProcedureReturn avkF12\bufferDeviceAddress
    Case 10 : ProcedureReturn avkF12\drawIndirectCount
    Case 12 : ProcedureReturn avkF13\dynamicRendering
    Case 19 : ProcedureReturn avkF12\imagelessFramebuffer
    Case 23 : ProcedureReturn avkF13\maintenance4
    Case 24 : ProcedureReturn avkF11\multiview
    Case 26 : ProcedureReturn avkF12\samplerMirrorClampToEdge
    Case 27 : ProcedureReturn avkF11\samplerYcbcrConversion
    Case 28 : ProcedureReturn avkF12\separateDepthStencilLayouts
    Case 29 : ProcedureReturn avkF12\shaderBufferInt64Atomics
    Case 30 : ProcedureReturn avkF11\shaderDrawParameters
    Case 31 : ProcedureReturn avkF12\shaderFloat16
    Case 33 : ProcedureReturn avkF13\shaderIntegerDotProduct
    Case 35 : ProcedureReturn avkF12\shaderSubgroupExtendedTypes
    Case 36 : ProcedureReturn avkF13\shaderTerminateInvocation
    Case 39 : ProcedureReturn avkF13\synchronization2
    Case 40 : ProcedureReturn avkF12\timelineSemaphore
    Case 41 : ProcedureReturn avkF12\uniformBufferStandardLayout
    Case 42 : ProcedureReturn avkF11\variablePointersStorageBuffer
    Case 43 : ProcedureReturn avkF12\vulkanMemoryModel
    Case 44 : ProcedureReturn avkF13\shaderZeroInitializeWorkgroupMemory
    Case 45 : ProcedureReturn avkF12\descriptorIndexing
    Case 46 : ProcedureReturn avkF12\hostQueryReset
    Case 47 : ProcedureReturn avkF13\robustImageAccess
    Case 48 : ProcedureReturn avkF13\inlineUniformBlock
    Case 49 : ProcedureReturn avkF13\pipelineCreationCacheControl
    Case 51 : ProcedureReturn avkF13\privateData
    Case 52 : ProcedureReturn avkF12\samplerFilterMinmax
    Case 53 : ProcedureReturn avkF12\scalarBlockLayout
    Case 55 : ProcedureReturn avkF13\shaderDemoteToHelperInvocation
    Case 56 : ProcedureReturn avkF13\subgroupSizeControl
  EndSelect
  ProcedureReturn 1
EndProcedure
; The extension a function belongs to, by the name it had there; -1 for no such name.
Procedure.i avkExtensionOf(*name)
  If avkApiNameEquals(*name, "vkBindBufferMemory2KHR", 128) : ProcedureReturn 2 : EndIf
  If avkApiNameEquals(*name, "vkBindImageMemory2KHR", 128) : ProcedureReturn 2 : EndIf
  If avkApiNameEquals(*name, "vkGetBufferDeviceAddressKHR", 128) : ProcedureReturn 3 : EndIf
  If avkApiNameEquals(*name, "vkGetBufferOpaqueCaptureAddressKHR", 128) : ProcedureReturn 3 : EndIf
  If avkApiNameEquals(*name, "vkGetDeviceMemoryOpaqueCaptureAddressKHR", 128) : ProcedureReturn 3 : EndIf
  If avkApiNameEquals(*name, "vkCmdCopyBuffer2KHR", 128) : ProcedureReturn 4 : EndIf
  If avkApiNameEquals(*name, "vkCmdCopyImage2KHR", 128) : ProcedureReturn 4 : EndIf
  If avkApiNameEquals(*name, "vkCmdCopyBufferToImage2KHR", 128) : ProcedureReturn 4 : EndIf
  If avkApiNameEquals(*name, "vkCmdCopyImageToBuffer2KHR", 128) : ProcedureReturn 4 : EndIf
  If avkApiNameEquals(*name, "vkCmdBlitImage2KHR", 128) : ProcedureReturn 4 : EndIf
  If avkApiNameEquals(*name, "vkCmdResolveImage2KHR", 128) : ProcedureReturn 4 : EndIf
  If avkApiNameEquals(*name, "vkCreateRenderPass2KHR", 128) : ProcedureReturn 5 : EndIf
  If avkApiNameEquals(*name, "vkCmdBeginRenderPass2KHR", 128) : ProcedureReturn 5 : EndIf
  If avkApiNameEquals(*name, "vkCmdNextSubpass2KHR", 128) : ProcedureReturn 5 : EndIf
  If avkApiNameEquals(*name, "vkCmdEndRenderPass2KHR", 128) : ProcedureReturn 5 : EndIf
  If avkApiNameEquals(*name, "vkCreateDescriptorUpdateTemplateKHR", 128) : ProcedureReturn 8 : EndIf
  If avkApiNameEquals(*name, "vkDestroyDescriptorUpdateTemplateKHR", 128) : ProcedureReturn 8 : EndIf
  If avkApiNameEquals(*name, "vkUpdateDescriptorSetWithTemplateKHR", 128) : ProcedureReturn 8 : EndIf
  If avkApiNameEquals(*name, "vkCmdPushDescriptorSetWithTemplateKHR", 128) : ProcedureReturn 8 : EndIf
  If avkApiNameEquals(*name, "vkGetDeviceGroupPeerMemoryFeaturesKHR", 128) : ProcedureReturn 9 : EndIf
  If avkApiNameEquals(*name, "vkCmdSetDeviceMaskKHR", 128) : ProcedureReturn 9 : EndIf
  If avkApiNameEquals(*name, "vkCmdDispatchBaseKHR", 128) : ProcedureReturn 9 : EndIf
  If avkApiNameEquals(*name, "vkCmdDrawIndirectCountKHR", 128) : ProcedureReturn 10 : EndIf
  If avkApiNameEquals(*name, "vkCmdDrawIndexedIndirectCountKHR", 128) : ProcedureReturn 10 : EndIf
  If avkApiNameEquals(*name, "vkCmdBeginRenderingKHR", 128) : ProcedureReturn 12 : EndIf
  If avkApiNameEquals(*name, "vkCmdEndRenderingKHR", 128) : ProcedureReturn 12 : EndIf
  If avkApiNameEquals(*name, "vkGetImageMemoryRequirements2KHR", 128) : ProcedureReturn 17 : EndIf
  If avkApiNameEquals(*name, "vkGetBufferMemoryRequirements2KHR", 128) : ProcedureReturn 17 : EndIf
  If avkApiNameEquals(*name, "vkGetImageSparseMemoryRequirements2KHR", 128) : ProcedureReturn 17 : EndIf
  If avkApiNameEquals(*name, "vkTrimCommandPoolKHR", 128) : ProcedureReturn 20 : EndIf
  If avkApiNameEquals(*name, "vkGetDescriptorSetLayoutSupportKHR", 128) : ProcedureReturn 22 : EndIf
  If avkApiNameEquals(*name, "vkGetDeviceBufferMemoryRequirementsKHR", 128) : ProcedureReturn 23 : EndIf
  If avkApiNameEquals(*name, "vkGetDeviceImageMemoryRequirementsKHR", 128) : ProcedureReturn 23 : EndIf
  If avkApiNameEquals(*name, "vkGetDeviceImageSparseMemoryRequirementsKHR", 128) : ProcedureReturn 23 : EndIf
  If avkApiNameEquals(*name, "vkCreateSamplerYcbcrConversionKHR", 128) : ProcedureReturn 27 : EndIf
  If avkApiNameEquals(*name, "vkDestroySamplerYcbcrConversionKHR", 128) : ProcedureReturn 27 : EndIf
  If avkApiNameEquals(*name, "vkCmdSetEvent2KHR", 128) : ProcedureReturn 39 : EndIf
  If avkApiNameEquals(*name, "vkCmdResetEvent2KHR", 128) : ProcedureReturn 39 : EndIf
  If avkApiNameEquals(*name, "vkCmdWaitEvents2KHR", 128) : ProcedureReturn 39 : EndIf
  If avkApiNameEquals(*name, "vkCmdPipelineBarrier2KHR", 128) : ProcedureReturn 39 : EndIf
  If avkApiNameEquals(*name, "vkCmdWriteTimestamp2KHR", 128) : ProcedureReturn 39 : EndIf
  If avkApiNameEquals(*name, "vkQueueSubmit2KHR", 128) : ProcedureReturn 39 : EndIf
  If avkApiNameEquals(*name, "vkGetSemaphoreCounterValueKHR", 128) : ProcedureReturn 40 : EndIf
  If avkApiNameEquals(*name, "vkWaitSemaphoresKHR", 128) : ProcedureReturn 40 : EndIf
  If avkApiNameEquals(*name, "vkSignalSemaphoreKHR", 128) : ProcedureReturn 40 : EndIf
  If avkApiNameEquals(*name, "vkResetQueryPoolEXT", 128) : ProcedureReturn 46 : EndIf
  If avkApiNameEquals(*name, "vkCreatePrivateDataSlotEXT", 128) : ProcedureReturn 51 : EndIf
  If avkApiNameEquals(*name, "vkDestroyPrivateDataSlotEXT", 128) : ProcedureReturn 51 : EndIf
  If avkApiNameEquals(*name, "vkSetPrivateDataEXT", 128) : ProcedureReturn 51 : EndIf
  If avkApiNameEquals(*name, "vkGetPrivateDataEXT", 128) : ProcedureReturn 51 : EndIf
  If avkApiNameEquals(*name, "vkGetPhysicalDeviceToolPropertiesEXT", 128) : ProcedureReturn 57 : EndIf
  If avkApiNameEquals(*name, "vkEnumeratePhysicalDeviceGroupsKHR", 128) : ProcedureReturn 58 : EndIf
  If avkApiNameEquals(*name, "vkGetPhysicalDeviceExternalFencePropertiesKHR", 128) : ProcedureReturn 59 : EndIf
  If avkApiNameEquals(*name, "vkGetPhysicalDeviceExternalBufferPropertiesKHR", 128) : ProcedureReturn 60 : EndIf
  If avkApiNameEquals(*name, "vkGetPhysicalDeviceExternalSemaphorePropertiesKHR", 128) : ProcedureReturn 61 : EndIf
  If avkApiNameEquals(*name, "vkGetPhysicalDeviceFeatures2KHR", 128) : ProcedureReturn 62 : EndIf
  If avkApiNameEquals(*name, "vkGetPhysicalDeviceProperties2KHR", 128) : ProcedureReturn 62 : EndIf
  If avkApiNameEquals(*name, "vkGetPhysicalDeviceFormatProperties2KHR", 128) : ProcedureReturn 62 : EndIf
  If avkApiNameEquals(*name, "vkGetPhysicalDeviceImageFormatProperties2KHR", 128) : ProcedureReturn 62 : EndIf
  If avkApiNameEquals(*name, "vkGetPhysicalDeviceQueueFamilyProperties2KHR", 128) : ProcedureReturn 62 : EndIf
  If avkApiNameEquals(*name, "vkGetPhysicalDeviceMemoryProperties2KHR", 128) : ProcedureReturn 62 : EndIf
  If avkApiNameEquals(*name, "vkGetPhysicalDeviceSparseImageFormatProperties2KHR", 128) : ProcedureReturn 62 : EndIf
  ProcedureReturn -1
EndProcedure
CompilerEndIf
