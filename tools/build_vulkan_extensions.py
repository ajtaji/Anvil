#!/usr/bin/env python3
"""Write Anvil/Graphics/Vulkan/vk_extensions.pbi: the extensions that Vulkan 1.1 to 1.3 took over and the driver has,
with the old names of their functions, from the registry the Vulkan SDK carries.

  python tools/build_vulkan_extensions.py [--registry vk.xml] [--check]
"""
import argparse
import os
from pathlib import Path
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]; OUT = ROOT / 'Anvil/Graphics/Vulkan/vk_extensions.pbi'
# The extension, and the feature it cannot be without, if the driver may lack it.
DEVICE = '''KHR_16bit_storage F11\\storageBuffer16BitAccess; KHR_8bit_storage F12\\storageBuffer8BitAccess; KHR_bind_memory2; KHR_buffer_device_address F12\\bufferDeviceAddress; KHR_copy_commands2; KHR_create_renderpass2;
KHR_dedicated_allocation; KHR_depth_stencil_resolve; KHR_descriptor_update_template; KHR_device_group; KHR_draw_indirect_count F12\\drawIndirectCount; KHR_driver_properties; KHR_dynamic_rendering F13\\dynamicRendering;
KHR_external_fence; KHR_external_memory; KHR_external_semaphore; KHR_format_feature_flags2; KHR_get_memory_requirements2; KHR_image_format_list; KHR_imageless_framebuffer F12\\imagelessFramebuffer; KHR_maintenance1;
KHR_maintenance2; KHR_maintenance3; KHR_maintenance4 F13\\maintenance4; KHR_multiview F11\\multiview; KHR_relaxed_block_layout; KHR_sampler_mirror_clamp_to_edge F12\\samplerMirrorClampToEdge;
KHR_sampler_ycbcr_conversion F11\\samplerYcbcrConversion; KHR_separate_depth_stencil_layouts F12\\separateDepthStencilLayouts; KHR_shader_atomic_int64 F12\\shaderBufferInt64Atomics; KHR_shader_draw_parameters F11\\shaderDrawParameters;
KHR_shader_float16_int8 F12\\shaderFloat16; KHR_shader_float_controls; KHR_shader_integer_dot_product F13\\shaderIntegerDotProduct; KHR_shader_non_semantic_info; KHR_shader_subgroup_extended_types F12\\shaderSubgroupExtendedTypes;
KHR_shader_terminate_invocation F13\\shaderTerminateInvocation; KHR_spirv_1_4; KHR_storage_buffer_storage_class; KHR_synchronization2 F13\\synchronization2; KHR_timeline_semaphore F12\\timelineSemaphore;
KHR_uniform_buffer_standard_layout F12\\uniformBufferStandardLayout; KHR_variable_pointers F11\\variablePointersStorageBuffer; KHR_vulkan_memory_model F12\\vulkanMemoryModel;
KHR_zero_initialize_workgroup_memory F13\\shaderZeroInitializeWorkgroupMemory; EXT_descriptor_indexing F12\\descriptorIndexing; EXT_host_query_reset F12\\hostQueryReset; EXT_image_robustness F13\\robustImageAccess;
EXT_inline_uniform_block F13\\inlineUniformBlock; EXT_pipeline_creation_cache_control F13\\pipelineCreationCacheControl; EXT_pipeline_creation_feedback; EXT_private_data F13\\privateData; EXT_sampler_filter_minmax F12\\samplerFilterMinmax;
EXT_scalar_block_layout F12\\scalarBlockLayout; EXT_separate_stencil_usage; EXT_shader_demote_to_helper_invocation F13\\shaderDemoteToHelperInvocation; EXT_subgroup_size_control F13\\subgroupSizeControl; EXT_tooling_info'''
INSTANCE = 'KHR_device_group_creation; KHR_external_fence_capabilities; KHR_external_memory_capabilities; KHR_external_semaphore_capabilities; KHR_get_physical_device_properties2'


def main():
    ap = argparse.ArgumentParser(description=__doc__); ap.add_argument('--registry', default=str(Path(os.environ.get('VULKAN_SDK', 'C:/VulkanSDK/1.4.328.1')) / 'share/vulkan/registry/vk.xml')); ap.add_argument('--check', action='store_true'); a = ap.parse_args()
    root = ET.parse(a.registry).getroot(); there = {e.get('name'): e for e in root.findall('./extensions/extension')}; alias = {c.get('name'): c.get('alias') for c in root.findall('./commands/command') if c.get('alias')}
    rows = [('VK_' + x.split()[0], x.split()[1] if ' ' in x else '', group) for group, text in enumerate((DEVICE, INSTANCE)) for x in (y.strip() for y in text.replace('\n', ' ').split(';'))]
    device = sum(g == 0 for _, _, g in rows); assert device <= 63, 'one bit each in 64'
    names, conditions, versions, functions = [], [], [], []
    for k, (name, need, group) in enumerate(rows):
        e = there[name]; assert e.get('promotedto', '') in ('VK_VERSION_1_1', 'VK_VERSION_1_2', 'VK_VERSION_1_3'), name; assert e.get('type') == ('instance' if group else 'device'), name
        versions.append(next(int(v.get('value')) for v in e.iter('enum') if (v.get('name') or '').endswith('_SPEC_VERSION')))
        names.append('    Case %d : ProcedureReturn "%s"' % (k, name))
        if need: conditions.append('    Case %d : ProcedureReturn avk%s' % (k, need))
        for c in e.iter('command'):
            n = c.get('name')
            if not alias.get(n): continue                       # a core name that only depends on it
            assert n[:-3] == alias[n], n
            if not any(n == f for f, _ in functions): functions.append((n, k))
    out = ['; Written by tools/build_vulkan_extensions.py from the Vulkan registry: the extensions that Vulkan 1.1 to 1.3',
           '; took over and this driver has, for programs that ask for them by name, and their functions, which are the',
           '; core ones with three letters more. The registry is MIT licensed (licenses/Khronos-Vulkan-Registry-MIT.txt).', '; SPDX-License-Identifier: MIT',
           'CompilerIf #ANVIL_VK_GENERAL = 1', '#ANVIL_VK_DEVICE_EXTENSIONS = %d                 ; the first ones; those of an instance follow' % device, '#ANVIL_VK_EXTENSIONS = %d' % len(rows),
           'DataSection', 'avkExtensionVersions:', '  Data.a ' + ','.join(map(str, versions)), 'EndDataSection', 'Procedure.i avkExtensionName(k.i)', '  Select k'] + names + ['  EndSelect', '  ProcedureReturn 0', 'EndProcedure',
           '; An extension is there with the feature it is about.', 'Procedure.i avkExtensionThere(k.i)', '  avkNewerFill()', '  Select k'] + conditions + ['  EndSelect', '  ProcedureReturn 1', 'EndProcedure',
           '; The extension a function belongs to, by the name it had there; -1 for no such name.', 'Procedure.i avkExtensionOf(*name)'] + ['  If avkApiNameEquals(*name, "%s", 128) : ProcedureReturn %d : EndIf' % f for f in functions] + ['  ProcedureReturn -1', 'EndProcedure', 'CompilerEndIf']
    text = '\n'.join(out) + '\n'
    if a.check: assert OUT.read_text(encoding='utf-8') == text, 'vk_extensions.pbi is not what the registry gives'; print('PASS the extensions are the registry\'s'); return
    OUT.write_text(text, encoding='utf-8', newline='\n'); print('%d device and %d instance extensions, %d functions' % (device, len(rows) - device, len(functions)))


if __name__ == '__main__': main()
