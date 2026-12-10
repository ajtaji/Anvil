/* Value-only LP64 wire record, mirrored by CqGraphicsWire in the board endpoint.
 * Each array copied from a Vulkan struct contains only consecutive 32-bit fields.
 * Host pointers and structure padding never travel as Vulkan arguments. */
enum graphics_presence {
    GRAPHICS_VIEWPORT = 1, GRAPHICS_SCISSOR = 2, GRAPHICS_MASK = 4,
    GRAPHICS_DYNAMIC = 8, GRAPHICS_DEPTH = 16, GRAPHICS_TESS = 32
};

enum { GRAPHICS_INLINE_BINDINGS = 4, GRAPHICS_MAX_BINDINGS = 16 };

struct graphics_wire {
    uint64_t cache, layout, render_pass, base_pipeline, modules[2];
    uint32_t flags, subpass, base_index, stage_flags[2], stages[2];
    uint32_t vertex_flags, binding_count, attribute_count;
    VkVertexInputBindingDescription bindings[GRAPHICS_INLINE_BINDINGS];
    VkVertexInputAttributeDescription attributes[4];
    uint32_t assembly[3], raster[11], present, viewport_flags;
    VkViewport viewport;
    VkRect2D scissor;
    uint32_t ms_flags, samples, sample_shading, min_sample_bits, sample_mask[2], alpha_coverage, alpha_one;
    uint32_t blend_flags, logic_enable, logic_op, attachment_count;
    VkPipelineColorBlendAttachmentState attachment;
    float blend_constants[4];
    uint32_t dynamic_flags, dynamic_count, dynamic_states[2], depth[22], tess[2];
    uint32_t extra_dynamic_states[7];
    VkPipelineColorBlendAttachmentState extra_attachments[COLOR_TARGET_MAX - 1];
    VkVertexInputBindingDescription extra_bindings[GRAPHICS_MAX_BINDINGS - GRAPHICS_INLINE_BINDINGS];
};

#define GRAPHICS_SPAN(type, first, last, bytes) \
    _Static_assert(offsetof(type, last) + sizeof(((type *)0)->last) - offsetof(type, first) == (bytes), \
                   "unexpected Vulkan graphics field layout")
GRAPHICS_SPAN(VkPipelineInputAssemblyStateCreateInfo, flags, primitiveRestartEnable, 12);
GRAPHICS_SPAN(VkPipelineRasterizationStateCreateInfo, flags, lineWidth, 44);
GRAPHICS_SPAN(VkPipelineDepthStencilStateCreateInfo, flags, maxDepthBounds, 88);
GRAPHICS_SPAN(VkPipelineTessellationStateCreateInfo, flags, patchControlPoints, 8);
#undef GRAPHICS_SPAN

static VkResult graphics_send(VkDevice device, const struct graphics_wire *w, VkPipeline *out)
{
    /* Keep the original wire length for pipelines with up to two dynamic states. */
    size_t wire_bytes = offsetof(struct graphics_wire, extra_dynamic_states);
    if (w->binding_count > GRAPHICS_INLINE_BINDINGS) {
        wire_bytes = offsetof(struct graphics_wire, extra_bindings) +
                     (w->binding_count - GRAPHICS_INLINE_BINDINGS) * sizeof(w->bindings[0]);
    } else if (w->attachment_count > 1) {
        wire_bytes = offsetof(struct graphics_wire, extra_attachments) +
                     (w->attachment_count - 1) * sizeof(w->attachment);
    } else if (w->dynamic_count > 2) {
        wire_bytes += (w->dynamic_count - 2) * sizeof(uint32_t);
    }
    for (size_t pos = 0; pos < wire_bytes;) {
        struct request req = {.operation = CREATE_GRAPHICS_PIPE, .handle = TOKEN(device),
                              .a = wire_bytes, .b = (uint32_t)pos};
        size_t bytes = wire_bytes - pos;
        if (bytes > sizeof(req.data))
            bytes = sizeof(req.data);
        req.c = (uint32_t)bytes;
        memcpy(req.data, (const uint8_t *)w + pos, bytes);
        pos += bytes;
        int last = pos == wire_bytes;
        VkResult result = exchange(req, last ? out : NULL, last ? sizeof(*out) : 0, NULL);
        if (last) {
            ++graphics_requests;
            if (result == VK_SUCCESS)
                ++graphics_successes;
        }
        if (result != VK_SUCCESS)
            return result;
    }
    return VK_SUCCESS;
}

static VkResult send_graphics_pipeline(VkDevice device, VkPipelineCache cache,
        const VkGraphicsPipelineCreateInfo *ci, VkPipeline *out)
{
    const VkPipelineVertexInputStateCreateInfo *vi = ci->pVertexInputState;
    const VkPipelineInputAssemblyStateCreateInfo *ia = ci->pInputAssemblyState;
    const VkPipelineViewportStateCreateInfo *vp = ci->pViewportState;
    const VkPipelineRasterizationStateCreateInfo *rs = ci->pRasterizationState;
    const VkPipelineMultisampleStateCreateInfo *ms = ci->pMultisampleState;
    const VkPipelineColorBlendStateCreateInfo *cb = ci->pColorBlendState;
    const VkPipelineDynamicStateCreateInfo *dyn = ci->pDynamicState;
    struct graphics_wire w = {0};
    int dynamic_viewport = 0, dynamic_scissor = 0;
    if (ci->sType != VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO || ci->pNext || !ci->pStages ||
        !vi || vi->sType != VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO || vi->pNext ||
        !ia || ia->sType != VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO || ia->pNext ||
        !rs || rs->sType != VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO || rs->pNext)
        return VK_ERROR_FEATURE_NOT_PRESENT;
    if (ci->stageCount != 2 && !(rs->rasterizerDiscardEnable && ci->stageCount == 1))
        return VK_ERROR_FEATURE_NOT_PRESENT;
    if (vi->vertexBindingDescriptionCount > GRAPHICS_MAX_BINDINGS || vi->vertexAttributeDescriptionCount > 4 ||
        (vi->vertexBindingDescriptionCount && !vi->pVertexBindingDescriptions) ||
        (vi->vertexAttributeDescriptionCount && !vi->pVertexAttributeDescriptions))
        return VK_ERROR_FEATURE_NOT_PRESENT;

    w.cache = TOKEN(cache);
    w.layout = TOKEN(ci->layout);
    w.render_pass = TOKEN(ci->renderPass);
    w.base_pipeline = TOKEN(ci->basePipelineHandle);
    w.flags = ci->flags;
    w.subpass = ci->subpass;
    w.base_index = (uint32_t)ci->basePipelineIndex;
    for (unsigned i = 0; i < ci->stageCount; ++i) {
        const VkPipelineShaderStageCreateInfo *s = &ci->pStages[i];
        if (s->sType != VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO || s->pNext ||
            s->pSpecializationInfo || !s->pName || strcmp(s->pName, "main"))
            return VK_ERROR_FEATURE_NOT_PRESENT;
        w.stage_flags[i] = s->flags;
        w.stages[i] = s->stage;
        w.modules[i] = TOKEN(s->module);
    }
    w.vertex_flags = vi->flags;
    w.binding_count = vi->vertexBindingDescriptionCount;
    w.attribute_count = vi->vertexAttributeDescriptionCount;
    uint32_t inline_count = w.binding_count;
    if (inline_count > GRAPHICS_INLINE_BINDINGS)
        inline_count = GRAPHICS_INLINE_BINDINGS;
    if (inline_count)
        memcpy(w.bindings, vi->pVertexBindingDescriptions, inline_count * sizeof(w.bindings[0]));
    if (w.binding_count > inline_count)
        memcpy(w.extra_bindings, vi->pVertexBindingDescriptions + inline_count,
               (w.binding_count - inline_count) * sizeof(w.extra_bindings[0]));
    if (w.attribute_count)
        memcpy(w.attributes, vi->pVertexAttributeDescriptions, w.attribute_count * sizeof(w.attributes[0]));
    memcpy(w.assembly, &ia->flags, sizeof(w.assembly));
    memcpy(w.raster, &rs->flags, sizeof(w.raster));
    if (rs->rasterizerDiscardEnable)
        return graphics_send(device, &w, out);
    if (!vp || vp->sType != VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO || vp->pNext ||
        !ms || ms->sType != VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO || ms->pNext ||
        !cb || cb->sType != VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO || cb->pNext ||
        vp->viewportCount != 1 || vp->scissorCount != 1 || cb->attachmentCount > COLOR_TARGET_MAX ||
        (cb->attachmentCount && !cb->pAttachments) || ms->rasterizationSamples > VK_SAMPLE_COUNT_64_BIT)
        return VK_ERROR_FEATURE_NOT_PRESENT;
    if (dyn) {
        if (dyn->sType != VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO || dyn->pNext ||
            dyn->dynamicStateCount > 9 || (dyn->dynamicStateCount && !dyn->pDynamicStates))
            return VK_ERROR_FEATURE_NOT_PRESENT;
        w.present |= GRAPHICS_DYNAMIC;
        w.dynamic_flags = dyn->flags;
        w.dynamic_count = dyn->dynamicStateCount;
        for (uint32_t i = 0; i < w.dynamic_count; ++i) {
            if (i < 2)
                w.dynamic_states[i] = dyn->pDynamicStates[i];
            else
                w.extra_dynamic_states[i - 2] = dyn->pDynamicStates[i];
            dynamic_viewport |= dyn->pDynamicStates[i] == VK_DYNAMIC_STATE_VIEWPORT;
            dynamic_scissor |= dyn->pDynamicStates[i] == VK_DYNAMIC_STATE_SCISSOR;
        }
    }
    w.viewport_flags = vp->flags;
    if (!dynamic_viewport && vp->pViewports) {
        w.present |= GRAPHICS_VIEWPORT;
        w.viewport = vp->pViewports[0];
    }
    if (!dynamic_scissor && vp->pScissors) {
        w.present |= GRAPHICS_SCISSOR;
        w.scissor = vp->pScissors[0];
    }
    w.ms_flags = ms->flags;
    w.samples = ms->rasterizationSamples;
    w.sample_shading = ms->sampleShadingEnable;
    memcpy(&w.min_sample_bits, &ms->minSampleShading, sizeof(w.min_sample_bits));
    w.alpha_coverage = ms->alphaToCoverageEnable;
    w.alpha_one = ms->alphaToOneEnable;
    if (ms->pSampleMask) {
        w.present |= GRAPHICS_MASK;
        memcpy(w.sample_mask, ms->pSampleMask, w.samples > 32 ? 8 : 4);
    }
    w.blend_flags = cb->flags;
    w.logic_enable = cb->logicOpEnable;
    w.logic_op = cb->logicOp;
    w.attachment_count = cb->attachmentCount;
    if (w.attachment_count)
        w.attachment = cb->pAttachments[0];
    if (w.attachment_count > 1)
        memcpy(w.extra_attachments, cb->pAttachments + 1, (w.attachment_count - 1) * sizeof(w.attachment));
    memcpy(w.blend_constants, cb->blendConstants, sizeof(w.blend_constants));
    if (ci->pDepthStencilState) {
        if (ci->pDepthStencilState->sType != VK_STRUCTURE_TYPE_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO ||
            ci->pDepthStencilState->pNext)
            return VK_ERROR_FEATURE_NOT_PRESENT;
        w.present |= GRAPHICS_DEPTH;
        memcpy(w.depth, &ci->pDepthStencilState->flags, sizeof(w.depth));
    }
    if (ci->pTessellationState) {
        if (ci->pTessellationState->sType != VK_STRUCTURE_TYPE_PIPELINE_TESSELLATION_STATE_CREATE_INFO ||
            ci->pTessellationState->pNext)
            return VK_ERROR_FEATURE_NOT_PRESENT;
        w.present |= GRAPHICS_TESS;
        memcpy(w.tess, &ci->pTessellationState->flags, sizeof(w.tess));
    }

    return graphics_send(device, &w, out);
}

VKAPI_ATTR VkResult VKAPI_CALL vkCreateGraphicsPipelines(VkDevice device, VkPipelineCache cache,
        uint32_t count, const VkGraphicsPipelineCreateInfo *infos,
        const VkAllocationCallbacks *allocator, VkPipeline *out)
{
    if (allocator || !infos || !out || !count)
        return VK_ERROR_FEATURE_NOT_PRESENT;
    VkResult first_error = VK_SUCCESS;
    for (uint32_t i = 0; i < count; ++i) {
        out[i] = VK_NULL_HANDLE;
        VkResult result = send_graphics_pipeline(device, cache, &infos[i], &out[i]);
        if (result != VK_SUCCESS && first_error == VK_SUCCESS)
            first_error = result;
    }
    return first_error;
}
