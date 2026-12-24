# A sample of the Khronos Vulkan conformance tests on the Raspberry Pi 4, 2026-12-24

`vulkan-cts-1.4.7.2`, every 331st case of the groups below from its must-pass list, 5,052 in all. The test program ran on
a computer, its Vulkan calls on the board (`tools/khronos`). `results.txt.gz` has a line for each case: name, verdict,
seconds and what it said.

| group | pass | fail | not supported |
| --- | --- | --- | --- |
| api | 182 | 1 | 626 |
| binding_model | 60 | 0 | 394 |
| clipping | 0 | 0 | 1 |
| compute | 2 | 0 | 202 |
| draw | 4 | 0 | 85 |
| dynamic_state | 0 | 0 | 2 |
| glsl | 49 | 0 | 36 |
| image | 45 | 0 | 274 |
| memory | 9 | 0 | 10 |
| memory_model | 6 | 0 | 50 |
| multiview | 1 | 0 | 1 |
| pipeline | 209 | 0 | 1197 |
| query_pool | 1 | 0 | 57 |
| rasterization | 0 | 0 | 45 |
| renderpasses | 51 | 0 | 196 |
| robustness | 6 | 0 | 292 |
| spirv_assembly | 13 | 0 | 200 |
| ssbo | 25 | 0 | 12 |
| subgroups | 1 | 0 | 146 |
| synchronization | 16 | 0 | 180 |
| synchronization2 | 20 | 0 | 227 |
| texture | 15 | 0 | 63 |
| ubo | 21 | 0 | 19 |
| **all** | **736** | **1** | **4315** |

The case that fails, `dEQP-VK.api.object_management.max_concurrent.render_pass`, wants 16,384 render passes at the same
time; the driver has room for 512.

The most frequent reasons for "not supported":

- 183: Format not supported
- 156: VkPhysicalDeviceCooperativeMatrixFeaturesKHR::cooperativeMatrix not supported
- 149: No matching queue found: findQueueFamilyIndexWithCaps(requiredCaps=0x2, excludedCaps=0x1)
- 143: Source format not supported
- 134: Exclusive compute queue not supported.
- 128: VK_EXT_host_image_copy is not supported
- 116: VK_KHR_maintenance5 is not supported
- 98: VK_KHR_external_semaphore_fd is not supported
- 91: VK_KHR_external_semaphore_win32 is not supported
- 81: VK_KHR_push_descriptor is not supported
- 80: VK_EXT_pipeline_protected_access is not supported
- 75: VK_KHR_ray_tracing_pipeline is not supported
- 67: robustBufferAccess2 not supported
- 64: Format not supported for transfer
- 64: VK_KHR_maintenance6 is not supported
- 63: Tessellation shader not supported
- 59: VK_EXT_multi_draw is not supported
- 59: nullDescriptor not supported
- 57: Pipeline statistics queries are not supported
- 56: VK_EXT_border_color_swizzle is not supported
