/* Single-threaded compute command transport. Operands are values or Vulkan
 * tokens; all host pointers are followed here and reconstructed on the Pi. */
#define TOKEN(v) ((uintptr_t)(v))
#define WORDS(...) (const uint64_t[]){__VA_ARGS__}, sizeof((const uint64_t[]){__VA_ARGS__})

static VkResult compute_call(enum operation op, uintptr_t parent, void *out, size_t out_bytes,
                             const uint64_t *values, size_t bytes)
{
    struct request req = {.operation = op, .handle = parent, .a = bytes / 8};
    require(bytes <= sizeof(req.data), "compute operand list too large");
    switch (op) {
    case CREATE_SHADER: ++shaders; break;
    case CREATE_COMPUTE_PIPE: ++pipelines; break;
    case DISPATCH_INDIRECT: ++indirect_commands; break;
    case QUEUE_SUBMIT: ++submits; break;
    case WAIT_FENCE: ++fence_waits; break;
    default: break;
    }
    memcpy(req.data, values, bytes);
    return exchange(req, out, out_bytes, NULL);
}

VKAPI_ATTR VkResult VKAPI_CALL vkCreateShaderModule(VkDevice device, const VkShaderModuleCreateInfo *info,
        const VkAllocationCallbacks *allocator, VkShaderModule *out)
{
    require(info && info->sType == VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO && !info->pNext &&
            !allocator && out && info->pCode && info->codeSize && info->codeSize % 4 == 0 &&
            info->codeSize <= 8192, "unsupported shader module");
    struct request req = {.operation = SHADER_WORDS, .handle = TOKEN(device), .c = info->codeSize};
    for (size_t pos = 0; pos < info->codeSize; pos += req.b) {
        req.a = pos;
        req.b = info->codeSize - pos;
        if (req.b > sizeof(req.data))
            req.b = sizeof(req.data);
        memcpy(req.data, (const uint8_t *)info->pCode + pos, req.b);
        require(exchange(req, NULL, 0, NULL) == VK_SUCCESS, "shader upload failed");
    }
    return compute_call(CREATE_SHADER, TOKEN(device), out, 8, WORDS(info->flags, info->codeSize));
}

VKAPI_ATTR VkResult VKAPI_CALL vkCreateDescriptorSetLayout(VkDevice device, const VkDescriptorSetLayoutCreateInfo *info,
        const VkAllocationCallbacks *allocator, VkDescriptorSetLayout *out)
{
    require(info && info->sType == VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO && !info->pNext &&
            !allocator && out && (!info->bindingCount || info->pBindings), "unsupported descriptor set layout");
    uint64_t operands[28] = { info->flags, info->bindingCount };
    require(info->bindingCount <= (28 - 2) / 5, "descriptor layout exceeds wire capacity");
    for (uint32_t i = 0; i < info->bindingCount; ++i) {
        const VkDescriptorSetLayoutBinding *b = &info->pBindings[i];
        uint64_t *fields = operands + 2 + i * 5;
        fields[0] = b->binding;
        fields[1] = b->descriptorType;
        fields[2] = b->descriptorCount;
        fields[3] = b->stageFlags;
        if ((b->descriptorType == VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER ||
             b->descriptorType == VK_DESCRIPTOR_TYPE_SAMPLER) && b->pImmutableSamplers) {
            require(b->descriptorCount == 1, "immutable sampler array exceeds wire capacity");
            fields[4] = TOKEN(b->pImmutableSamplers[0]);
        }
    }
    if (info->bindingCount == 1 && (!operands[6] || operands[3] == VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER)) {
        /* The installed endpoint accepts this original single-binding frame. */
        operands[1] = info->flags;
        return compute_call(CREATE_SET_LAYOUT, TOKEN(device), out, 8, operands + 1,
                            (operands[6] ? 6 : 5) * sizeof(*operands));
    }
    return compute_call(CREATE_SET_LAYOUT, TOKEN(device), out, 8, operands,
                        (2 + info->bindingCount * 5) * sizeof(*operands));
}

VKAPI_ATTR VkResult VKAPI_CALL vkCreatePipelineLayout(VkDevice device, const VkPipelineLayoutCreateInfo *info,
        const VkAllocationCallbacks *allocator, VkPipelineLayout *out)
{
    require(info && info->sType == VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO && !info->pNext &&
            !allocator && out && info->setLayoutCount <= 4 && (!info->setLayoutCount || info->pSetLayouts) &&
            info->pushConstantRangeCount <= 1 && (!info->pushConstantRangeCount || info->pPushConstantRanges),
            "unsupported pipeline layout");
    if (info->setLayoutCount > 1) {
        uint64_t words[10] = {info->flags, info->setLayoutCount};
        for (uint32_t i = 0; i < info->setLayoutCount; ++i)
            words[2 + i] = TOKEN(info->pSetLayouts[i]);
        if (info->pushConstantRangeCount) {
            const VkPushConstantRange *range = info->pPushConstantRanges;
            words[6] = 1;
            words[7] = range->stageFlags;
            words[8] = range->offset;
            words[9] = range->size;
        }
        return compute_call(CREATE_PIPE_LAYOUT, TOKEN(device), out, sizeof(*out), words, sizeof(words));
    }
    if (info->pushConstantRangeCount) {
        const VkPushConstantRange *range = info->pPushConstantRanges;
        return compute_call(CREATE_PIPE_LAYOUT, TOKEN(device), out, sizeof(*out),
            WORDS(info->flags, info->setLayoutCount ? TOKEN(info->pSetLayouts[0]) : 0,
                  range->stageFlags, range->offset, range->size));
    }
    if (!info->setLayoutCount)
        return compute_call(CREATE_PIPE_LAYOUT, TOKEN(device), out, 8, WORDS(info->flags));
    return compute_call(CREATE_PIPE_LAYOUT, TOKEN(device), out, 8, WORDS(info->flags, TOKEN(info->pSetLayouts[0])));
}

VKAPI_ATTR VkResult VKAPI_CALL vkCreateComputePipelines(VkDevice device, VkPipelineCache cache, uint32_t count,
        const VkComputePipelineCreateInfo *info, const VkAllocationCallbacks *allocator, VkPipeline *out)
{
    require(count == 1 && info && info->sType == VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO &&
            !info->pNext && !allocator && out && info->stage.sType == VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO &&
            !info->stage.pNext && !info->stage.pSpecializationInfo && info->stage.pName &&
            !strcmp(info->stage.pName, "main"), "unsupported compute pipeline create info");
    return compute_call(CREATE_COMPUTE_PIPE, TOKEN(device), out, 8,
                        WORDS(TOKEN(cache), info->flags, info->stage.flags, info->stage.stage,
                              TOKEN(info->stage.module), TOKEN(info->layout), TOKEN(info->basePipelineHandle),
                              (uint32_t)info->basePipelineIndex));
}

VKAPI_ATTR VkResult VKAPI_CALL vkCreateDescriptorPool(VkDevice device, const VkDescriptorPoolCreateInfo *info,
        const VkAllocationCallbacks *allocator, VkDescriptorPool *out)
{
    require(info && info->sType == VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO && !info->pNext &&
            !allocator && out && (!info->poolSizeCount || info->pPoolSizes), "unsupported descriptor pool");
    uint64_t operands[28] = { info->flags, info->maxSets };
    require(info->poolSizeCount <= (28 - 2) / 2, "descriptor pool exceeds wire capacity");
    for (uint32_t i = 0; i < info->poolSizeCount; ++i) {
        operands[2 + i * 2] = info->pPoolSizes[i].type;
        operands[3 + i * 2] = info->pPoolSizes[i].descriptorCount;
    }
    return compute_call(CREATE_DESC_POOL, TOKEN(device), out, 8, operands,
                        (2 + info->poolSizeCount * 2) * sizeof(*operands));
}

VKAPI_ATTR VkResult VKAPI_CALL vkAllocateDescriptorSets(VkDevice device, const VkDescriptorSetAllocateInfo *info,
        VkDescriptorSet *out)
{
    require(info && info->sType == VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO && !info->pNext &&
            out && info->descriptorSetCount == 1 && info->pSetLayouts, "unsupported descriptor set allocation");
    return compute_call(ALLOC_SET, TOKEN(device), out, 8, WORDS(TOKEN(info->descriptorPool), TOKEN(info->pSetLayouts[0])));
}

VKAPI_ATTR VkResult VKAPI_CALL vkFreeDescriptorSets(VkDevice device, VkDescriptorPool pool, uint32_t n,
        const VkDescriptorSet *sets)
{
    require(n == 1 && sets, "unsupported descriptor set free");
    return compute_call(FREE_SET, TOKEN(device), NULL, 0, WORDS(TOKEN(pool), TOKEN(sets[0])));
}

VKAPI_ATTR VkResult VKAPI_CALL vkResetDescriptorPool(VkDevice device, VkDescriptorPool pool, VkDescriptorPoolResetFlags flags)
{
    return compute_call(RESET_DESC_POOL, TOKEN(device), NULL, 0, WORDS(TOKEN(pool), flags));
}

static void write_descriptor(VkDevice device, const VkWriteDescriptorSet *w)
{
    require(w->sType == VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET && !w->pNext &&
            w->descriptorCount == 1, "unsupported descriptor update");
    if (w->descriptorType == VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER) {
        require(w->pImageInfo != NULL, "missing combined image sampler info");
        compute_call(WRITE_SET, TOKEN(device), NULL, 0, WORDS(TOKEN(w->dstSet), w->dstBinding, w->dstArrayElement,
                     w->descriptorType, TOKEN(w->pImageInfo->sampler), TOKEN(w->pImageInfo->imageView), w->pImageInfo->imageLayout));
        return;
    }
    if (w->descriptorType == VK_DESCRIPTOR_TYPE_UNIFORM_TEXEL_BUFFER ||
        w->descriptorType == VK_DESCRIPTOR_TYPE_STORAGE_TEXEL_BUFFER) {
        require(w->pTexelBufferView != NULL, "missing texel buffer view");
        compute_call(WRITE_SET, TOKEN(device), NULL, 0, WORDS(TOKEN(w->dstSet), w->dstBinding, w->dstArrayElement,
                     w->descriptorType, TOKEN(w->pTexelBufferView[0]), 0, 0));
        return;
    }
    require((w->descriptorType == VK_DESCRIPTOR_TYPE_STORAGE_BUFFER || w->descriptorType == VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER) &&
            w->pBufferInfo, "unsupported descriptor type");
    compute_call(WRITE_SET, TOKEN(device), NULL, 0, WORDS(TOKEN(w->dstSet), w->dstBinding, w->dstArrayElement,
                 w->descriptorType, TOKEN(w->pBufferInfo->buffer), w->pBufferInfo->offset, w->pBufferInfo->range));
}

VKAPI_ATTR void VKAPI_CALL vkUpdateDescriptorSets(VkDevice device, uint32_t n, const VkWriteDescriptorSet *writes,
        uint32_t copies, const VkCopyDescriptorSet *copy)
{
    require((!n || writes) && (!copies || copy), "missing descriptor updates");
    for (uint32_t i = 0; i < n; ++i)
        write_descriptor(device, &writes[i]);
    for (uint32_t i = 0; i < copies; ++i) {
        const VkCopyDescriptorSet *c = &copy[i];
        require(c->sType == VK_STRUCTURE_TYPE_COPY_DESCRIPTOR_SET && !c->pNext, "unsupported descriptor copy");
        compute_call(COPY_SET, TOKEN(device), NULL, 0, WORDS(TOKEN(c->srcSet), c->srcBinding,
                     c->srcArrayElement, TOKEN(c->dstSet), c->dstBinding, c->dstArrayElement, c->descriptorCount));
    }
}

VKAPI_ATTR VkResult VKAPI_CALL vkCreateCommandPool(VkDevice device, const VkCommandPoolCreateInfo *info,
        const VkAllocationCallbacks *allocator, VkCommandPool *out)
{
    require(info && info->sType == VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO && !info->pNext &&
            !allocator && out, "unsupported command pool");
    return compute_call(CREATE_CMD_POOL, TOKEN(device), out, 8, WORDS(info->flags, info->queueFamilyIndex));
}

/* Native command handles encode the slot in the low 16 bits. Remember the
 * full token so ignored primary inheritance pointers are never followed. */
static VkCommandBuffer secondary_buffers[UINT16_MAX + 1];

VKAPI_ATTR VkResult VKAPI_CALL vkAllocateCommandBuffers(VkDevice device, const VkCommandBufferAllocateInfo *info,
        VkCommandBuffer *out)
{
    require(info && info->sType == VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO && !info->pNext &&
            out && info->commandBufferCount, "unsupported command buffer allocation");
    uint32_t count = info->commandBufferCount;
    uint32_t allocated = 0;
    while (allocated < count) {
        uint32_t chunk = count - allocated;
        const uint32_t capacity = sizeof(((struct reply *)0)->data) / sizeof(*out);
        if (chunk > capacity)
            chunk = capacity;
        VkResult rc = compute_call(ALLOC_CMD, TOKEN(device), out + allocated, chunk * sizeof(*out),
                                   WORDS(TOKEN(info->commandPool), info->level, chunk));
        if (rc != VK_SUCCESS) {
            if (allocated)
                vkFreeCommandBuffers(device, info->commandPool, allocated, out);
            memset(out, 0, (size_t)count * sizeof(*out));
            return rc;
        }
        for (uint32_t i = allocated; i < allocated + chunk; ++i) {
            unsigned slot = TOKEN(out[i]) & UINT16_MAX;
            require(slot > 0, "invalid command buffer slot");
            secondary_buffers[slot] = info->level == VK_COMMAND_BUFFER_LEVEL_SECONDARY ? out[i] : VK_NULL_HANDLE;
        }
        allocated += chunk;
    }
    return VK_SUCCESS;
}

VKAPI_ATTR void VKAPI_CALL vkFreeCommandBuffers(VkDevice device, VkCommandPool pool, uint32_t n,
        const VkCommandBuffer *buffers)
{
    require(n && buffers, "missing command buffers");
    for (uint32_t i = 0; i < n;) {
        uint64_t operands[28] = { TOKEN(pool) };
        uint32_t chunk = n - i < 27 ? n - i : 27;
        for (uint32_t j = 0; j < chunk; ++j)
            operands[1 + j] = TOKEN(buffers[i + j]);
        compute_call(FREE_CMD, TOKEN(device), NULL, 0, operands, (1 + chunk) * sizeof(*operands));
        i += chunk;
    }
}

VKAPI_ATTR VkResult VKAPI_CALL vkBeginCommandBuffer(VkCommandBuffer cmd, const VkCommandBufferBeginInfo *info)
{
    require(info && info->sType == VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO && !info->pNext,
            "unsupported command buffer begin info");
    unsigned slot = TOKEN(cmd) & 0xffffu;
    if (cmd && secondary_buffers[slot] == cmd && info->pInheritanceInfo) {
        const VkCommandBufferInheritanceInfo *inherit = info->pInheritanceInfo;
        require(inherit->sType == VK_STRUCTURE_TYPE_COMMAND_BUFFER_INHERITANCE_INFO && !inherit->pNext,
                "unsupported command buffer inheritance");
        return compute_call(BEGIN_CMD, TOKEN(cmd), NULL, 0, WORDS(info->flags, TOKEN(inherit->renderPass),
                inherit->subpass, TOKEN(inherit->framebuffer), inherit->occlusionQueryEnable,
                inherit->queryFlags, inherit->pipelineStatistics));
    }
    return compute_call(BEGIN_CMD, TOKEN(cmd), NULL, 0, WORDS(info->flags));
}

VKAPI_ATTR VkResult VKAPI_CALL vkCreateQueryPool(VkDevice device, const VkQueryPoolCreateInfo *info,
        const VkAllocationCallbacks *allocator, VkQueryPool *out)
{
    require(info && info->sType == VK_STRUCTURE_TYPE_QUERY_POOL_CREATE_INFO && !info->pNext && !allocator && out,
            "unsupported query pool create info");
    return compute_call(CREATE_QUERY_POOL, TOKEN(device), out, sizeof(*out),
                        WORDS(info->flags, info->queryType, info->queryCount, info->pipelineStatistics));
}

VKAPI_ATTR void VKAPI_CALL vkDestroyQueryPool(VkDevice device, VkQueryPool pool, const VkAllocationCallbacks *allocator)
{
    require(!allocator, "unsupported query pool allocator");
    compute_call(DESTROY_QUERY_POOL, TOKEN(device), NULL, 0, WORDS(TOKEN(pool)));
}

VKAPI_ATTR void VKAPI_CALL vkCmdResetQueryPool(VkCommandBuffer cmd, VkQueryPool pool, uint32_t first, uint32_t count)
{
    compute_call(RESET_QUERIES, TOKEN(cmd), NULL, 0, WORDS(TOKEN(pool), first, count));
}

VKAPI_ATTR void VKAPI_CALL vkCmdBeginQuery(VkCommandBuffer cmd, VkQueryPool pool, uint32_t query, VkQueryControlFlags flags)
{
    compute_call(BEGIN_QUERY, TOKEN(cmd), NULL, 0, WORDS(TOKEN(pool), query, flags));
}

VKAPI_ATTR void VKAPI_CALL vkCmdEndQuery(VkCommandBuffer cmd, VkQueryPool pool, uint32_t query)
{
    compute_call(END_QUERY, TOKEN(cmd), NULL, 0, WORDS(TOKEN(pool), query));
}

VKAPI_ATTR void VKAPI_CALL vkCmdWriteTimestamp(VkCommandBuffer cmd, VkPipelineStageFlagBits stage, VkQueryPool pool, uint32_t query)
{
    compute_call(WRITE_TIMESTAMP, TOKEN(cmd), NULL, 0, WORDS(stage, TOKEN(pool), query));
}

VKAPI_ATTR void VKAPI_CALL vkCmdCopyQueryPoolResults(VkCommandBuffer cmd, VkQueryPool pool, uint32_t first,
        uint32_t count, VkBuffer buffer, VkDeviceSize offset, VkDeviceSize stride, VkQueryResultFlags flags)
{
    compute_call(COPY_QUERY_RESULTS, TOKEN(cmd), NULL, 0, WORDS(TOKEN(pool), first, count, TOKEN(buffer), offset, stride, flags));
}

VKAPI_ATTR VkResult VKAPI_CALL vkGetQueryPoolResults(VkDevice device, VkQueryPool pool, uint32_t first,
        uint32_t count, size_t size, void *data, VkDeviceSize stride, VkQueryResultFlags flags)
{
    const size_t width = flags & VK_QUERY_RESULT_64_BIT ? 8 : 4;
    const size_t row = flags & VK_QUERY_RESULT_WITH_AVAILABILITY_BIT ? 2 * width : width;
    if (!count)
        return compute_call(GET_QUERY_RESULTS, TOKEN(device), NULL, 0, WORDS(TOKEN(pool), first, count, flags));
    require(data && size >= row && (count == 1 || (stride && stride <= (size - row) / (count - 1))),
            "invalid query results destination");
    VkResult result = VK_SUCCESS;
    /* Stage dense rows with availability; preserve caller padding and unavailable values. */
    for (uint32_t pos = 0; pos < count;) {
        uint8_t rows[1024];
        uint32_t chunk = count - pos;
        if (chunk > sizeof(rows) / (2 * width))
            chunk = sizeof(rows) / (2 * width);
        VkResult rc = compute_call(GET_QUERY_RESULTS, TOKEN(device), rows, chunk * 2 * width,
                                   WORDS(TOKEN(pool), first + pos, chunk, flags));
        if (rc != VK_SUCCESS && rc != VK_NOT_READY)
            return rc;
        if (rc == VK_NOT_READY)
            result = rc;
        for (uint32_t i = 0; i < chunk; ++i) {
            const uint8_t *src = rows + i * 2 * width;
            uint8_t *dst = (uint8_t *)data + (pos + i) * stride;
            uint64_t available = 0;
            memcpy(&available, src + width, width);
            if (available || (flags & VK_QUERY_RESULT_PARTIAL_BIT))
                memcpy(dst, src, width);
            if (flags & VK_QUERY_RESULT_WITH_AVAILABILITY_BIT)
                memcpy(dst + width, src + width, width);
        }
        pos += chunk;
    }
    return result;
}

VKAPI_ATTR void VKAPI_CALL vkCmdExecuteCommands(VkCommandBuffer cmd, uint32_t count, const VkCommandBuffer *buffers)
{
    require(count && buffers, "missing secondary command buffers");
    for (uint32_t i = 0; i < count;) {
        uint64_t operands[28];
        uint32_t chunk = count - i < 28 ? count - i : 28;
        for (uint32_t j = 0; j < chunk; ++j)
            operands[j] = TOKEN(buffers[i + j]);
        compute_call(EXECUTE_SECONDARIES, TOKEN(cmd), NULL, 0, operands, chunk * sizeof(*operands));
        i += chunk;
    }
}

VKAPI_ATTR VkResult VKAPI_CALL vkResetCommandBuffer(VkCommandBuffer cmd, VkCommandBufferResetFlags flags)
{
    return compute_call(RESET_COMMAND_BUFFER, TOKEN(cmd), NULL, 0, WORDS(flags));
}

VKAPI_ATTR VkResult VKAPI_CALL vkResetCommandPool(VkDevice device, VkCommandPool pool, VkCommandPoolResetFlags flags)
{
    return compute_call(RESET_COMMAND_POOL, TOKEN(device), NULL, 0, WORDS(TOKEN(pool), flags));
}

VKAPI_ATTR VkResult VKAPI_CALL vkEndCommandBuffer(VkCommandBuffer cmd)
{
    return compute_call(END_CMD, TOKEN(cmd), NULL, 0, WORDS(0));
}

VKAPI_ATTR void VKAPI_CALL vkCmdBindPipeline(VkCommandBuffer cmd, VkPipelineBindPoint point, VkPipeline pipeline)
{
    compute_call(BIND_PIPE, TOKEN(cmd), NULL, 0, WORDS(point, TOKEN(pipeline)));
}

VKAPI_ATTR void VKAPI_CALL vkCmdBindDescriptorSets(VkCommandBuffer cmd, VkPipelineBindPoint point,
        VkPipelineLayout layout, uint32_t first, uint32_t n, const VkDescriptorSet *sets, uint32_t dynamics,
        const uint32_t *offsets)
{
    (void)offsets;
    require(n >= 1 && n <= 4 && sets && dynamics == 0, "unsupported descriptor binding");
    if (n == 1) {
        compute_call(BIND_SET, TOKEN(cmd), NULL, 0, WORDS(point, TOKEN(layout), first, TOKEN(sets[0])));
    } else {
        uint64_t words[8] = {point, TOKEN(layout), first, n};
        for (uint32_t i = 0; i < n; ++i)
            words[4 + i] = TOKEN(sets[i]);
        compute_call(BIND_SET, TOKEN(cmd), NULL, 0, words, (4 + n) * sizeof(words[0]));
    }
}

VKAPI_ATTR void VKAPI_CALL vkCmdDispatch(VkCommandBuffer cmd, uint32_t x, uint32_t y, uint32_t z)
{
    compute_call(DISPATCH_DIRECT, TOKEN(cmd), NULL, 0, WORDS(x, y, z));
}

VKAPI_ATTR void VKAPI_CALL vkCmdDispatchIndirect(VkCommandBuffer cmd, VkBuffer buffer, VkDeviceSize offset)
{
    compute_call(DISPATCH_INDIRECT, TOKEN(cmd), NULL, 0, WORDS(TOKEN(buffer), offset));
}

VKAPI_ATTR void VKAPI_CALL vkCmdPipelineBarrier(VkCommandBuffer cmd, VkPipelineStageFlags src,
        VkPipelineStageFlags dst, VkDependencyFlags flags, uint32_t nmem, const VkMemoryBarrier *mem,
        uint32_t nbuf, const VkBufferMemoryBarrier *b, uint32_t nimg, const VkImageMemoryBarrier *images)
{
    if (nmem || nimg || nbuf != 1) {
        struct request req = {.operation = MIXED_BARRIERS, .handle = TOKEN(cmd),
                              .a = src, .b = dst, .c = flags, .reserved = nimg};
        require(nmem <= 8 && nbuf <= 8 && nimg <= sizeof(req.data) / sizeof(*images) &&
                (!nmem || mem) && (!nbuf || b) && (!nimg || images), "invalid barrier arrays");
        size_t memory_bytes = nmem * sizeof(*mem), buffer_bytes = nbuf * sizeof(*b);
        size_t image_bytes = nimg * sizeof(*images);
        require(memory_bytes + buffer_bytes + image_bytes <= sizeof(req.data), "barrier arrays exceed packet");
        req.d = (nmem << 16) | nbuf;
        for (uint32_t i = 0; i < nmem; ++i)
            require(!mem[i].pNext, "unsupported memory barrier chain");
        for (uint32_t i = 0; i < nbuf; ++i)
            require(!b[i].pNext, "unsupported buffer barrier chain");
        for (uint32_t i = 0; i < nimg; ++i)
            require(!images[i].pNext, "unsupported image barrier chain");
        if (nmem) memcpy(req.data, mem, memory_bytes);
        if (nbuf) memcpy(req.data + memory_bytes, b, buffer_bytes);
        if (nimg) memcpy(req.data + memory_bytes + buffer_bytes, images, image_bytes);
        require(exchange(req, NULL, 0, NULL) == VK_SUCCESS, "barrier array transport failed");
        return;
    }
    require(!nmem && !nimg && nbuf == 1 && b && b->sType == VK_STRUCTURE_TYPE_BUFFER_MEMORY_BARRIER &&
            !b->pNext, "unsupported pipeline barrier");
    compute_call(BUFFER_BARRIER, TOKEN(cmd), NULL, 0, WORDS(src, dst, flags, b->srcAccessMask,
                 b->dstAccessMask, b->srcQueueFamilyIndex, b->dstQueueFamilyIndex, TOKEN(b->buffer),
                 b->offset, b->size));
}

VKAPI_ATTR VkResult VKAPI_CALL vkCreateSemaphore(VkDevice device, const VkSemaphoreCreateInfo *info,
        const VkAllocationCallbacks *allocator, VkSemaphore *out)
{
    require(info && info->sType == VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO && !info->pNext && !allocator && out,
            "unsupported semaphore create info");
    return compute_call(CREATE_SEMAPHORE, TOKEN(device), out, sizeof(*out), WORDS(info->flags));
}

VKAPI_ATTR void VKAPI_CALL vkDestroySemaphore(VkDevice device, VkSemaphore semaphore, const VkAllocationCallbacks *allocator)
{
    require(!allocator, "custom semaphore allocator unsupported");
    compute_call(DESTROY_SEMAPHORE, TOKEN(device), NULL, 0, WORDS(TOKEN(semaphore)));
}

VKAPI_ATTR VkResult VKAPI_CALL vkCreateFence(VkDevice device, const VkFenceCreateInfo *info,
        const VkAllocationCallbacks *allocator, VkFence *out)
{
    require(info && info->sType == VK_STRUCTURE_TYPE_FENCE_CREATE_INFO && !info->pNext &&
            !allocator && out, "unsupported fence");
    return compute_call(CREATE_FENCE, TOKEN(device), out, 8, WORDS(info->flags));
}

VKAPI_ATTR VkResult VKAPI_CALL vkQueueSubmit(VkQueue queue, uint32_t count, const VkSubmitInfo *info, VkFence fence)
{
    require(!count || info, "missing queue submit info");
    if (count > 32)
        return VK_ERROR_OUT_OF_HOST_MEMORY;
    uint64_t operands[96];
    uint32_t total = 0, command_total = 0, semaphore_total = 0;
    for (uint32_t g = 0; g < count; ++g) {
        const VkSubmitInfo *group = &info[g];
        uint32_t commands = group->commandBufferCount, waits = group->waitSemaphoreCount, signals = group->signalSemaphoreCount;
        require(group->sType == VK_STRUCTURE_TYPE_SUBMIT_INFO && !group->pNext &&
                (!commands || group->pCommandBuffers) && (!waits || (group->pWaitSemaphores && group->pWaitDstStageMask)) &&
                (!signals || group->pSignalSemaphores), "unsupported queue submit info");
        if (commands > 32 - command_total || waits > 16 - semaphore_total || signals > 16 - semaphore_total - waits)
            return VK_ERROR_OUT_OF_HOST_MEMORY;
        command_total += commands;
        semaphore_total += waits + signals;
        if (count > 1)
            operands[total++] = commands | (waits << 8) | (signals << 16);
        for (uint32_t i = 0; i < commands; ++i)
            operands[total++] = TOKEN(group->pCommandBuffers[i]);
        for (uint32_t i = 0; i < waits; ++i)
            operands[total++] = TOKEN(group->pWaitSemaphores[i]);
        for (uint32_t i = 0; i < waits; ++i)
            operands[total++] = group->pWaitDstStageMask[i];
        for (uint32_t i = 0; i < signals; ++i)
            operands[total++] = TOKEN(group->pSignalSemaphores[i]);
    }
    for (struct mapping *m = active_maps; m; m = m->next)
        copy_mapping(m, 0, m->size, 1);
    if (!total)
        return compute_call(QUEUE_SUBMIT, TOKEN(queue), NULL, 0, WORDS(0, TOKEN(fence), count));
    if (count > 1 || command_total > 1 || semaphore_total) {
        struct request req = {.operation = count > 1 ? QUEUE_SUBMIT_INFOS : QUEUE_COMMAND_BATCH, .handle = TOKEN(queue)};
        req.b = count > 1 ? total : command_total;
        req.d = count > 1 ? count : info->waitSemaphoreCount | (info->signalSemaphoreCount << 8);
        memcpy(req.data, &fence, sizeof(fence));
        const uint32_t per_packet = (sizeof(req.data) - sizeof(fence)) / sizeof(uint64_t);
        for (uint32_t offset = 0; offset < total; offset += req.c) {
            req.a = offset;
            req.c = total - offset < per_packet ? total - offset : per_packet;
            memcpy(req.data + sizeof(fence), operands + offset, req.c * sizeof(uint64_t));
            VkResult rc = exchange(req, NULL, 0, NULL);
            if (rc != VK_SUCCESS)
                return rc;
        }
        ++submits;
        return VK_SUCCESS;
    }
    return compute_call(QUEUE_SUBMIT, TOKEN(queue), NULL, 0, WORDS(TOKEN(info->pCommandBuffers[0]), TOKEN(fence)));
}

static VkResult sync_completed_mappings(VkResult rc)
{
    if (rc == VK_SUCCESS)
        for (struct mapping *m = active_maps; m; m = m->next) {
            copy_mapping(m, 0, m->size, 1);
            copy_mapping(m, 0, m->size, 0);
        }
    return rc;
}

VKAPI_ATTR VkResult VKAPI_CALL vkWaitForFences(VkDevice device, uint32_t count, const VkFence *fences,
        VkBool32 all, uint64_t timeout)
{
    uint64_t args[28];
    require(count && count <= 26 && fences, "unsupported fence wait");
    args[0] = TOKEN(fences[0]);
    args[1] = all;
    args[2] = timeout;
    for (uint32_t i = 1; i < count; ++i)
        args[2+i] = TOKEN(fences[i]);
    VkResult rc = compute_call(WAIT_FENCE, TOKEN(device), NULL, 0, args, (count+2)*sizeof(args[0]));
    return sync_completed_mappings(rc);
}

VKAPI_ATTR void VKAPI_CALL vkCmdSetEvent(VkCommandBuffer cmd, VkEvent event, VkPipelineStageFlags stages)
{
    compute_call(CMD_SET_EVENT, TOKEN(cmd), NULL, 0, WORDS(TOKEN(event), stages));
}

VKAPI_ATTR void VKAPI_CALL vkCmdResetEvent(VkCommandBuffer cmd, VkEvent event, VkPipelineStageFlags stages)
{
    compute_call(CMD_RESET_EVENT, TOKEN(cmd), NULL, 0, WORDS(TOKEN(event), stages));
}

VKAPI_ATTR void VKAPI_CALL vkCmdWaitEvents(VkCommandBuffer cmd, uint32_t count, const VkEvent *events,
        VkPipelineStageFlags src, VkPipelineStageFlags dst, uint32_t nm, const VkMemoryBarrier *memory,
        uint32_t nb, const VkBufferMemoryBarrier *buffers, uint32_t ni, const VkImageMemoryBarrier *images)
{
    struct request req = {.operation=CMD_WAIT_EVENTS, .handle=TOKEN(cmd), .a=count, .b=src, .c=dst};
    const size_t event_bytes=count*sizeof(*events), mem_bytes=nm*sizeof(*memory), buf_bytes=nb*sizeof(*buffers);
    require(count && events && event_bytes + mem_bytes + buf_bytes + ni*sizeof(*images) <= sizeof(req.data) &&
            (!nm || memory) && (!nb || buffers) && (!ni || images), "unsupported event wait array");
    for (uint32_t i=0; i<nm; ++i) require(!memory[i].pNext, "event memory barrier chain");
    for (uint32_t i=0; i<nb; ++i) require(!buffers[i].pNext, "event buffer barrier chain");
    for (uint32_t i=0; i<ni; ++i) require(!images[i].pNext, "event image barrier chain");
    req.d=nm | (nb<<8) | (ni<<16);
    memcpy(req.data,events,event_bytes);
    if (nm) memcpy(req.data+event_bytes,memory,mem_bytes);
    if (nb) memcpy(req.data+event_bytes+mem_bytes,buffers,buf_bytes);
    if (ni) memcpy(req.data+event_bytes+mem_bytes+buf_bytes,images,ni*sizeof(*images));
    exchange(req,NULL,0,NULL);
}

VKAPI_ATTR VkResult VKAPI_CALL vkGetFenceStatus(VkDevice device, VkFence fence)
{
    return sync_completed_mappings(compute_call(GET_FENCE_STATUS, TOKEN(device), NULL, 0, WORDS(TOKEN(fence))));
}

VKAPI_ATTR VkResult VKAPI_CALL vkQueueWaitIdle(VkQueue queue)
{
    return sync_completed_mappings(compute_call(QUEUE_WAIT_IDLE, TOKEN(queue), NULL, 0, WORDS(0)));
}

VKAPI_ATTR VkResult VKAPI_CALL vkDeviceWaitIdle(VkDevice device)
{
    return sync_completed_mappings(compute_call(DEVICE_WAIT_IDLE, TOKEN(device), NULL, 0, WORDS(0)));
}

VKAPI_ATTR VkResult VKAPI_CALL vkCreateEvent(VkDevice device, const VkEventCreateInfo *info,
        const VkAllocationCallbacks *allocator, VkEvent *out)
{
    require(info && info->sType == VK_STRUCTURE_TYPE_EVENT_CREATE_INFO && !info->pNext && !allocator && out,
            "unsupported event create info");
    return compute_call(CREATE_EVENT, TOKEN(device), out, sizeof(*out), WORDS(info->flags));
}

VKAPI_ATTR void VKAPI_CALL vkDestroyEvent(VkDevice device, VkEvent event, const VkAllocationCallbacks *allocator)
{
    require(!allocator, "custom event allocator unsupported");
    compute_call(DESTROY_EVENT, TOKEN(device), NULL, 0, WORDS(TOKEN(event)));
}

VKAPI_ATTR VkResult VKAPI_CALL vkGetEventStatus(VkDevice device, VkEvent event)
{
    return compute_call(GET_EVENT_STATUS, TOKEN(device), NULL, 0, WORDS(TOKEN(event)));
}

VKAPI_ATTR VkResult VKAPI_CALL vkSetEvent(VkDevice device, VkEvent event)
{
    for (struct mapping *m = active_maps; m; m = m->next)
        copy_mapping(m, 0, m->size, 1);
    return compute_call(SET_EVENT, TOKEN(device), NULL, 0, WORDS(TOKEN(event)));
}

VKAPI_ATTR VkResult VKAPI_CALL vkResetEvent(VkDevice device, VkEvent event)
{
    return compute_call(RESET_EVENT, TOKEN(device), NULL, 0, WORDS(TOKEN(event)));
}

VKAPI_ATTR void VKAPI_CALL vkDestroyShaderModule(VkDevice device, VkShaderModule object, const VkAllocationCallbacks *allocator)
{
    require(!allocator, "custom allocator unsupported");
    compute_call(DESTROY_SHADER, TOKEN(device), NULL, 0, WORDS(TOKEN(object)));
}

VKAPI_ATTR void VKAPI_CALL vkDestroyDescriptorSetLayout(VkDevice device, VkDescriptorSetLayout object, const VkAllocationCallbacks *allocator)
{
    require(!allocator, "custom allocator unsupported");
    compute_call(DESTROY_SET_LAYOUT, TOKEN(device), NULL, 0, WORDS(TOKEN(object)));
}

VKAPI_ATTR void VKAPI_CALL vkDestroyPipelineLayout(VkDevice device, VkPipelineLayout object, const VkAllocationCallbacks *allocator)
{
    require(!allocator, "custom allocator unsupported");
    compute_call(DESTROY_PIPE_LAYOUT, TOKEN(device), NULL, 0, WORDS(TOKEN(object)));
}

VKAPI_ATTR void VKAPI_CALL vkDestroyPipeline(VkDevice device, VkPipeline object, const VkAllocationCallbacks *allocator)
{
    require(!allocator, "custom allocator unsupported");
    compute_call(DESTROY_PIPE, TOKEN(device), NULL, 0, WORDS(TOKEN(object)));
}

VKAPI_ATTR void VKAPI_CALL vkDestroyDescriptorPool(VkDevice device, VkDescriptorPool object, const VkAllocationCallbacks *allocator)
{
    require(!allocator, "custom allocator unsupported");
    compute_call(DESTROY_DESC_POOL, TOKEN(device), NULL, 0, WORDS(TOKEN(object)));
}

VKAPI_ATTR void VKAPI_CALL vkDestroyCommandPool(VkDevice device, VkCommandPool object, const VkAllocationCallbacks *allocator)
{
    require(!allocator, "custom allocator unsupported");
    compute_call(DESTROY_CMD_POOL, TOKEN(device), NULL, 0, WORDS(TOKEN(object)));
}

VKAPI_ATTR void VKAPI_CALL vkDestroyFence(VkDevice device, VkFence object, const VkAllocationCallbacks *allocator)
{
    require(!allocator, "custom allocator unsupported");
    compute_call(DESTROY_FENCE, TOKEN(device), NULL, 0, WORDS(TOKEN(object)));
}

VKAPI_ATTR void VKAPI_CALL vkCmdFillBuffer(VkCommandBuffer cmd, VkBuffer dst, VkDeviceSize offset,
        VkDeviceSize size, uint32_t value)
{
    require(compute_call(FILL_BUFFER, TOKEN(cmd), NULL, 0, WORDS(TOKEN(dst), offset, size, value)) == VK_SUCCESS,
            "board rejected buffer fill");
    ++fills;
}

VKAPI_ATTR void VKAPI_CALL vkCmdUpdateBuffer(VkCommandBuffer cmd, VkBuffer dst, VkDeviceSize offset,
        VkDeviceSize size, const void *data)
{
    require(data && size && size <= 65536 && !(size & 3), "invalid buffer update payload");
    struct request req = {.operation = UPDATE_BUFFER, .handle = TOKEN(cmd), .a = (uint32_t)size};
    const uint64_t header[] = {TOKEN(dst), offset};
    const size_t capacity = sizeof(req.data) - sizeof(header);
    memcpy(req.data, header, sizeof(header));
    for (uint32_t pos = 0; pos < size;) {
        const size_t remaining = size - pos;
        req.b = pos;
        req.c = remaining < capacity ? remaining : capacity;
        memcpy(req.data + sizeof(header), (const uint8_t *)data + pos, req.c);
        require(exchange(req, NULL, 0, NULL) == VK_SUCCESS, "board rejected buffer update chunk");
        pos += req.c;
    }
    ++updates;
}

#define RESOLVE_COMPUTE_FUNCTIONS \
    RESOLVE(vkCreateShaderModule); \
    RESOLVE(vkCreateDescriptorSetLayout); \
    RESOLVE(vkCreatePipelineLayout); \
    RESOLVE(vkCreateComputePipelines); \
    RESOLVE(vkCreateDescriptorPool); \
    RESOLVE(vkAllocateDescriptorSets); \
    RESOLVE(vkFreeDescriptorSets); \
    RESOLVE(vkResetDescriptorPool); \
    RESOLVE(vkUpdateDescriptorSets); \
    RESOLVE(vkCreateCommandPool); \
    RESOLVE(vkAllocateCommandBuffers); \
    RESOLVE(vkFreeCommandBuffers); \
    RESOLVE(vkCreateQueryPool); \
    RESOLVE(vkDestroyQueryPool); \
    RESOLVE(vkCmdResetQueryPool); \
    RESOLVE(vkCmdBeginQuery); \
    RESOLVE(vkCmdEndQuery); \
    RESOLVE(vkCmdWriteTimestamp); \
    RESOLVE(vkCmdCopyQueryPoolResults); \
    RESOLVE(vkGetQueryPoolResults); \
    RESOLVE(vkCmdExecuteCommands); \
    RESOLVE(vkBeginCommandBuffer); \
    RESOLVE(vkEndCommandBuffer); RESOLVE(vkResetCommandBuffer); RESOLVE(vkResetCommandPool); \
    RESOLVE(vkCmdBindPipeline); \
    RESOLVE(vkCmdBindDescriptorSets); \
    RESOLVE(vkCmdDispatch); \
    RESOLVE(vkCmdDispatchIndirect); \
    RESOLVE(vkCmdFillBuffer); RESOLVE(vkCmdUpdateBuffer); \
    RESOLVE(vkCmdPipelineBarrier); \
    RESOLVE(vkCreateFence); \
    RESOLVE(vkQueueSubmit); \
    RESOLVE(vkCmdSetEvent); RESOLVE(vkCmdResetEvent); RESOLVE(vkCmdWaitEvents); \
    RESOLVE(vkCreateSemaphore); RESOLVE(vkDestroySemaphore); RESOLVE(vkGetFenceStatus); RESOLVE(vkQueueWaitIdle); RESOLVE(vkDeviceWaitIdle); \
    RESOLVE(vkCreateEvent); RESOLVE(vkDestroyEvent); RESOLVE(vkGetEventStatus); RESOLVE(vkSetEvent); RESOLVE(vkResetEvent); \
    RESOLVE(vkWaitForFences); \
    RESOLVE(vkDestroyShaderModule); \
    RESOLVE(vkDestroyDescriptorSetLayout); \
    RESOLVE(vkDestroyPipelineLayout); \
    RESOLVE(vkDestroyPipeline); \
    RESOLVE(vkDestroyDescriptorPool); \
    RESOLVE(vkDestroyCommandPool); \
    RESOLVE(vkDestroyFence);
