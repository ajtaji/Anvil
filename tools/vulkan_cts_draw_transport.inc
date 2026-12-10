/* Draw CTS transport. Nested host pointers are reconstructed on the endpoint. */
VKAPI_ATTR VkResult VKAPI_CALL vkCreateImageView(VkDevice device, const VkImageViewCreateInfo *ci,
        const VkAllocationCallbacks *allocator, VkImageView *out)
{
    require(ci && ci->sType == VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO && !ci->pNext &&
            !allocator && out, "unsupported image view create info");
    VkImageSubresourceRange r = ci->subresourceRange;
    return compute_call(CREATE_VIEW, TOKEN(device), out, sizeof(*out),
                        WORDS(ci->flags, TOKEN(ci->image), ci->viewType, ci->format,
                              ci->components.r, ci->components.g, ci->components.b, ci->components.a,
                              r.aspectMask, r.baseMipLevel, r.levelCount, r.baseArrayLayer, r.layerCount));
}

enum { COLOR_TARGET_MAX = 4, PASS_ATTACHMENT_MAX = 2 * COLOR_TARGET_MAX + 1 };

static VkResult create_color_target_pass(VkDevice device, const VkRenderPassCreateInfo *ci, VkRenderPass *out)
{
    const VkSubpassDescription *subpass = ci->pSubpasses;
    if (ci->subpassCount != 1 || ci->dependencyCount || subpass->inputAttachmentCount ||
        subpass->preserveAttachmentCount || subpass->colorAttachmentCount < 1 ||
        subpass->colorAttachmentCount > COLOR_TARGET_MAX || !subpass->pColorAttachments)
        return VK_ERROR_FEATURE_NOT_PRESENT;
    const VkAttachmentReference unused = {VK_ATTACHMENT_UNUSED, VK_IMAGE_LAYOUT_UNDEFINED};
    struct {
        uint32_t flags, bind_point;
        VkAttachmentReference color[COLOR_TARGET_MAX], resolve[COLOR_TARGET_MAX], depth;
    } targets = {.flags = subpass->flags, .bind_point = subpass->pipelineBindPoint,
                 .depth = subpass->pDepthStencilAttachment ? *subpass->pDepthStencilAttachment : unused};
    for (uint32_t i = 0; i < subpass->colorAttachmentCount; ++i) {
        targets.color[i] = subpass->pColorAttachments[i];
        targets.resolve[i] = subpass->pResolveAttachments ? subpass->pResolveAttachments[i] : unused;
    }
    struct request req = {.operation = STAGE_PASS_ATTACHMENTS, .handle = TOKEN(device), .c = ci->attachmentCount};
    const uint32_t chunk = sizeof(req.data) / sizeof(*ci->pAttachments);
    for (uint32_t i = 0; i < ci->attachmentCount; i += chunk) {
        const uint32_t remaining = ci->attachmentCount - i;
        req.a = remaining < chunk ? remaining : chunk;
        req.b = i;
        memcpy(req.data, ci->pAttachments + i, req.a * sizeof(*ci->pAttachments));
        VkResult rc = exchange(req, NULL, 0, NULL);
        if (rc != VK_SUCCESS)
            return rc;
    }
    req = (struct request){.operation = CREATE_COLOR_TARGET_PASS, .handle = TOKEN(device),
                           .a = ci->attachmentCount, .b = subpass->colorAttachmentCount, .c = ci->flags};
    memcpy(req.data, &targets, sizeof(targets));
    return exchange(req, out, sizeof(*out), NULL);
}

VKAPI_ATTR VkResult VKAPI_CALL vkCreateRenderPass(VkDevice device, const VkRenderPassCreateInfo *ci,
        const VkAllocationCallbacks *allocator, VkRenderPass *out)
{
    require(ci && ci->sType == VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO && !ci->pNext && !allocator &&
            out && ci->attachmentCount <= PASS_ATTACHMENT_MAX && (!ci->attachmentCount || ci->pAttachments) &&
            ci->subpassCount && ci->pSubpasses && (!ci->dependencyCount || ci->pDependencies), "unsupported render pass create info");
    if (ci->attachmentCount > 2 || ci->pSubpasses->colorAttachmentCount > 1)
        return create_color_target_pass(device, ci, out);
    if (!ci->attachmentCount || ci->subpassCount > 1 || ci->dependencyCount) {
        struct request req = {.operation = CREATE_SUBPASSES, .handle = TOKEN(device),
            .a = ci->attachmentCount, .b = ci->subpassCount, .c = ci->dependencyCount, .d = ci->flags};
        const size_t attachment_bytes = ci->attachmentCount * sizeof(VkAttachmentDescription);
        const size_t dependency_bytes = ci->dependencyCount * sizeof(VkSubpassDependency);
        size_t cursor = attachment_bytes;
        if (cursor + 28ull * ci->subpassCount + dependency_bytes > sizeof(req.data))
            return VK_ERROR_OUT_OF_HOST_MEMORY;
        if (attachment_bytes) memcpy(req.data, ci->pAttachments, attachment_bytes);
        for (uint32_t i = 0; i < ci->subpassCount; ++i) {
            const VkSubpassDescription *phase = &ci->pSubpasses[i];
            const VkAttachmentReference unused = {VK_ATTACHMENT_UNUSED, VK_IMAGE_LAYOUT_UNDEFINED};
            if (phase->inputAttachmentCount || phase->preserveAttachmentCount || phase->colorAttachmentCount > 1 ||
                (phase->colorAttachmentCount && (!phase->pColorAttachments ||
                 (phase->pResolveAttachments && phase->pResolveAttachments->attachment != VK_ATTACHMENT_UNUSED))))
                return VK_ERROR_FEATURE_NOT_PRESENT;
            const VkAttachmentReference color = phase->colorAttachmentCount ? *phase->pColorAttachments : unused;
            const VkAttachmentReference depth = phase->pDepthStencilAttachment ? *phase->pDepthStencilAttachment : unused;
            const uint32_t fields[] = {phase->flags, phase->pipelineBindPoint, phase->colorAttachmentCount,
                color.attachment, color.layout, depth.attachment, depth.layout};
            memcpy(req.data + cursor, fields, sizeof(fields));
            cursor += sizeof(fields);
        }
        if (dependency_bytes) memcpy(req.data + cursor, ci->pDependencies, dependency_bytes);
        return exchange(req, out, sizeof(*out), NULL);
    }
    const VkSubpassDescription *s = ci->pSubpasses;
    require(!s->inputAttachmentCount && !s->preserveAttachmentCount && s->colorAttachmentCount <= 1 &&
            (!s->colorAttachmentCount || s->pColorAttachments), "unsupported subpass attachments");
    const int resolve = s->colorAttachmentCount && s->pResolveAttachments &&
                        s->pResolveAttachments->attachment != VK_ATTACHMENT_UNUSED;
    if (resolve && (ci->attachmentCount != 2 || (s->pDepthStencilAttachment &&
                    s->pDepthStencilAttachment->attachment != VK_ATTACHMENT_UNUSED)))
        return VK_ERROR_FEATURE_NOT_PRESENT;
    const VkAttachmentDescription *a = ci->pAttachments;
    uint64_t words[26] = {ci->flags, a->flags, a->format, a->samples, a->loadOp, a->storeOp,
                          a->stencilLoadOp, a->stencilStoreOp, a->initialLayout, a->finalLayout,
                          s->flags, s->pipelineBindPoint, s->colorAttachmentCount ? s->pColorAttachments->attachment : VK_ATTACHMENT_UNUSED,
                          s->colorAttachmentCount ? s->pColorAttachments->layout : VK_IMAGE_LAYOUT_UNDEFINED};
    size_t count = 14;
    if (ci->attachmentCount == 2) {
        const VkAttachmentReference *aux = resolve ? s->pResolveAttachments : s->pDepthStencilAttachment;
        require(aux != NULL, "missing second attachment reference");
        ++a;
        uint64_t second[] = {a->flags, a->format, a->samples, a->loadOp, a->storeOp, a->stencilLoadOp,
                             a->stencilStoreOp, a->initialLayout, a->finalLayout,
                             aux->attachment, aux->layout};
        memcpy(words + count, second, sizeof(second));
        count += sizeof(second) / sizeof(*second);
        if (resolve) words[count++] = 1;
    } else if (!s->colorAttachmentCount) {
        require(s->pDepthStencilAttachment != NULL, "missing depth-only attachment");
        words[count++] = s->pDepthStencilAttachment->attachment;
        words[count++] = s->pDepthStencilAttachment->layout;
    } else {
        require(!s->pDepthStencilAttachment || s->pDepthStencilAttachment->attachment == VK_ATTACHMENT_UNUSED,
                "invalid depth reference");
    }
    return compute_call(CREATE_PASS, TOKEN(device), out, sizeof(*out), words, count * sizeof(*words));
}

VKAPI_ATTR VkResult VKAPI_CALL vkCreateFramebuffer(VkDevice device, const VkFramebufferCreateInfo *ci,
        const VkAllocationCallbacks *allocator, VkFramebuffer *out)
{
    require(ci && ci->sType == VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO && !ci->pNext &&
            !allocator && out && ci->attachmentCount <= PASS_ATTACHMENT_MAX && (!ci->attachmentCount || ci->pAttachments),
            "unsupported framebuffer create info");
    if (!ci->attachmentCount) {
        uint64_t args[] = {ci->flags, TOKEN(ci->renderPass), ci->width, ci->height, ci->layers};
        return compute_call(CREATE_FRAMEBUFFER, TOKEN(device), out, sizeof(*out), args, sizeof(args));
    }
    uint64_t args[5 + PASS_ATTACHMENT_MAX] = {ci->flags, TOKEN(ci->renderPass), TOKEN(ci->pAttachments[0]),
                                              ci->width, ci->height, ci->layers};
    for (uint32_t i = 1; i < ci->attachmentCount; ++i)
        args[5 + i] = TOKEN(ci->pAttachments[i]);
    return compute_call(CREATE_FRAMEBUFFER, TOKEN(device), out, sizeof(*out),
                        args, (5 + ci->attachmentCount) * sizeof(*args));
}

VKAPI_ATTR void VKAPI_CALL vkDestroyImageView(VkDevice device, VkImageView view, const VkAllocationCallbacks *allocator)
{
    require(!allocator, "custom allocator unsupported");
    compute_call(DESTROY_VIEW, TOKEN(device), NULL, 0, WORDS(TOKEN(view)));
}

VKAPI_ATTR void VKAPI_CALL vkDestroyRenderPass(VkDevice device, VkRenderPass pass, const VkAllocationCallbacks *allocator)
{
    require(!allocator, "custom allocator unsupported");
    compute_call(DESTROY_PASS, TOKEN(device), NULL, 0, WORDS(TOKEN(pass)));
}

VKAPI_ATTR void VKAPI_CALL vkDestroyFramebuffer(VkDevice device, VkFramebuffer fb, const VkAllocationCallbacks *allocator)
{
    require(!allocator, "custom allocator unsupported");
    compute_call(DESTROY_FRAMEBUFFER, TOKEN(device), NULL, 0, WORDS(TOKEN(fb)));
}

VKAPI_ATTR void VKAPI_CALL vkCmdClearColorImage(VkCommandBuffer cmd, VkImage image, VkImageLayout layout,
        const VkClearColorValue *value, uint32_t count, const VkImageSubresourceRange *ranges)
{
    require(value && count == 1 && ranges, "unsupported image clear ranges");
    compute_call(CLEAR_COLOR_IMAGE, TOKEN(cmd), NULL, 0,
                 WORDS(TOKEN(image), layout, value->uint32[0], value->uint32[1], value->uint32[2], value->uint32[3],
                       ranges->aspectMask, ranges->baseMipLevel, ranges->levelCount, ranges->baseArrayLayer, ranges->layerCount));
}

VKAPI_ATTR void VKAPI_CALL vkCmdBeginRenderPass(VkCommandBuffer cmd, const VkRenderPassBeginInfo *bi,
        VkSubpassContents contents)
{
    require(bi && bi->sType == VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO && !bi->pNext &&
            bi->clearValueCount <= PASS_ATTACHMENT_MAX && (!bi->clearValueCount || bi->pClearValues), "unsupported render pass begin info");
    if (bi->clearValueCount > 2) {
        struct request req = {.operation = BEGIN_COLOR_TARGET_PASS, .handle = TOKEN(cmd), .a = bi->clearValueCount};
        const uint64_t args[] = {TOKEN(bi->renderPass), TOKEN(bi->framebuffer), bi->renderArea.offset.x,
            bi->renderArea.offset.y, bi->renderArea.extent.width, bi->renderArea.extent.height, contents};
        memcpy(req.data, args, sizeof(args));
        memcpy(req.data + sizeof(args), bi->pClearValues, bi->clearValueCount * sizeof(*bi->pClearValues));
        require(exchange(req, NULL, 0, NULL) == VK_SUCCESS, "begin render pass transport failed");
        return;
    }
    uint32_t clear[8] = {0};
    if (bi->clearValueCount)
        memcpy(clear, bi->pClearValues, bi->clearValueCount * sizeof(*bi->pClearValues));
    uint64_t args[] = {TOKEN(bi->renderPass), TOKEN(bi->framebuffer), bi->renderArea.offset.x, bi->renderArea.offset.y,
                       bi->renderArea.extent.width, bi->renderArea.extent.height, contents, bi->clearValueCount,
                       clear[0], clear[1], clear[2], clear[3], clear[4], clear[5], clear[6], clear[7]};
    compute_call(BEGIN_PASS, TOKEN(cmd), NULL, 0, args, (bi->clearValueCount == 2 ? 16 : 12) * sizeof(*args));
}

VKAPI_ATTR void VKAPI_CALL vkCmdNextSubpass(VkCommandBuffer cmd, VkSubpassContents contents)
{
    compute_call(NEXT_SUBPASS, TOKEN(cmd), NULL, 0, WORDS(contents));
}

VKAPI_ATTR void VKAPI_CALL vkCmdEndRenderPass(VkCommandBuffer cmd)
{
    struct request req = {.operation = END_PASS, .handle = TOKEN(cmd)};
    require(exchange(req, NULL, 0, NULL) == VK_SUCCESS, "end render pass transport failed");
}

VKAPI_ATTR void VKAPI_CALL vkCmdClearAttachments(VkCommandBuffer cmd, uint32_t count,
        const VkClearAttachment *attachments, uint32_t rect_count, const VkClearRect *rects)
{
    require(count && attachments && rect_count && rects, "empty attachment clear ranges");
    for (uint32_t i = 0; i < count; ++i) {
        const VkClearAttachment *attachment = &attachments[i];
        if (rect_count > 1) {
            uint64_t color[2];
            memcpy(color, &attachment->clearValue, sizeof(color));
            transfer_regions(CLEAR_ATTACHMENT_RECTS, cmd, color[0], color[1], attachment->aspectMask,
                          attachment->colorAttachment, 0, rect_count, rects, sizeof(*rects));
            continue;
        }
        const VkClearColorValue *value = &attachment->clearValue.color;
        compute_call(CLEAR_ATTACHMENTS, TOKEN(cmd), NULL, 0, WORDS(attachment->aspectMask, attachment->colorAttachment,
                     value->uint32[0], value->uint32[1], value->uint32[2], value->uint32[3],
                     rects->rect.offset.x, rects->rect.offset.y, rects->rect.extent.width, rects->rect.extent.height,
                     rects->baseArrayLayer, rects->layerCount));
    }
}

VKAPI_ATTR void VKAPI_CALL vkCmdBindVertexBuffers(VkCommandBuffer cmd, uint32_t first, uint32_t count,
        const VkBuffer *buffers, const VkDeviceSize *offsets)
{
    require(first < 16 && count && count <= 16 - first && buffers && offsets,
            "unsupported vertex bindings");
    for (uint32_t done = 0; done < count;) {
        uint32_t batch = count - done;
        if (batch > 4)
            batch = 4;
        uint64_t words[10] = {first + done, batch};
        for (uint32_t i = 0; i < batch; ++i) {
            words[2+i] = TOKEN(buffers[done+i]);
            words[2+batch+i] = offsets[done+i];
        }
        compute_call(BIND_VERTEX_BUFFERS, TOKEN(cmd), NULL, 0, words,
                     (2 + batch * 2) * sizeof(*words));
        done += batch;
    }
}

VKAPI_ATTR void VKAPI_CALL vkCmdBindIndexBuffer(VkCommandBuffer cmd, VkBuffer buffer, VkDeviceSize offset, VkIndexType type)
{
    compute_call(BIND_INDEX_BUFFER, TOKEN(cmd), NULL, 0, WORDS(TOKEN(buffer), offset, type));
}

VKAPI_ATTR void VKAPI_CALL vkCmdDraw(VkCommandBuffer cmd, uint32_t vertex_count, uint32_t instance_count,
        uint32_t first_vertex, uint32_t first_instance)
{
    compute_call(DRAW, TOKEN(cmd), NULL, 0, WORDS(vertex_count, instance_count, first_vertex, first_instance));
}

VKAPI_ATTR void VKAPI_CALL vkCmdSetViewport(VkCommandBuffer cmd, uint32_t first, uint32_t count,
        const VkViewport *viewports)
{
    uint32_t bits[6];
    require(count == 1 && viewports, "unsupported viewport array");
    memcpy(bits, viewports, sizeof(bits));
    compute_call(SET_VIEWPORT, TOKEN(cmd), NULL, 0,
                 WORDS(first, count, bits[0], bits[1], bits[2], bits[3], bits[4], bits[5]));
}

VKAPI_ATTR void VKAPI_CALL vkCmdSetScissor(VkCommandBuffer cmd, uint32_t first, uint32_t count,
        const VkRect2D *scissors)
{
    require(count == 1 && scissors, "unsupported scissor array");
    compute_call(SET_SCISSOR, TOKEN(cmd), NULL, 0, WORDS(first, count, (uint32_t)scissors->offset.x,
                 (uint32_t)scissors->offset.y, scissors->extent.width, scissors->extent.height));
}

VKAPI_ATTR void VKAPI_CALL vkCmdSetDepthBounds(VkCommandBuffer cmd, float minimum, float maximum)
{
    uint32_t bounds[2];
    memcpy(&bounds[0], &minimum, sizeof(minimum));
    memcpy(&bounds[1], &maximum, sizeof(maximum));
    compute_call(SET_DEPTH_BOUNDS, TOKEN(cmd), NULL, 0, WORDS(bounds[0], bounds[1]));
}

VKAPI_ATTR void VKAPI_CALL vkCmdSetStencilCompareMask(VkCommandBuffer cmd, VkStencilFaceFlags faces, uint32_t value)
{
    compute_call(SET_STENCIL_COMPARE_MASK, TOKEN(cmd), NULL, 0, WORDS(faces, value));
}

VKAPI_ATTR void VKAPI_CALL vkCmdSetStencilWriteMask(VkCommandBuffer cmd, VkStencilFaceFlags faces, uint32_t value)
{
    compute_call(SET_STENCIL_WRITE_MASK, TOKEN(cmd), NULL, 0, WORDS(faces, value));
}

VKAPI_ATTR void VKAPI_CALL vkCmdSetStencilReference(VkCommandBuffer cmd, VkStencilFaceFlags faces, uint32_t value)
{
    compute_call(SET_STENCIL_REFERENCE, TOKEN(cmd), NULL, 0, WORDS(faces, value));
}

VKAPI_ATTR void VKAPI_CALL vkCmdSetDepthBias(VkCommandBuffer cmd, float constant, float clamp, float slope)
{
    uint32_t bits[3];
    memcpy(&bits[0], &constant, sizeof(constant));
    memcpy(&bits[1], &clamp, sizeof(clamp));
    memcpy(&bits[2], &slope, sizeof(slope));
    compute_call(SET_DEPTH_BIAS, TOKEN(cmd), NULL, 0, WORDS(bits[0], bits[1], bits[2]));
}

VKAPI_ATTR void VKAPI_CALL vkCmdSetBlendConstants(VkCommandBuffer cmd, const float blendConstants[4])
{
    uint32_t bits[4];
    memcpy(bits, blendConstants, sizeof(bits));
    compute_call(SET_BLEND_CONSTANTS, TOKEN(cmd), NULL, 0, WORDS(bits[0], bits[1], bits[2], bits[3]));
}

VKAPI_ATTR void VKAPI_CALL vkCmdSetLineWidth(VkCommandBuffer cmd, float width)
{
    uint32_t bits;
    memcpy(&bits, &width, sizeof(bits));
    compute_call(SET_LINE_WIDTH, TOKEN(cmd), NULL, 0, WORDS(bits));
}

VKAPI_ATTR void VKAPI_CALL vkCmdPushConstants(VkCommandBuffer cmd, VkPipelineLayout layout,
        VkShaderStageFlags stages, uint32_t offset, uint32_t size, const void *values)
{
    struct request req = {.operation = PUSH_CONSTANTS, .handle = TOKEN(cmd), .a = size,
        .b = offset, .c = stages};
    const uint64_t layout_handle = TOKEN(layout);
    require(values && size && size <= sizeof(req.data) - sizeof(layout_handle), "unsupported push-constant byte count");
    memcpy(req.data, &layout_handle, sizeof(layout_handle));
    memcpy(req.data + sizeof(layout_handle), values, size);
    require(exchange(req, NULL, 0, NULL) == VK_SUCCESS, "push-constant transport failed");
}

VKAPI_ATTR void VKAPI_CALL vkCmdDrawIndexed(VkCommandBuffer cmd, uint32_t index_count, uint32_t instance_count,
        uint32_t first_index, int32_t vertex_offset, uint32_t first_instance)
{
    compute_call(DRAW_INDEXED, TOKEN(cmd), NULL, 0,
                 WORDS(index_count, instance_count, first_index, (uint32_t)vertex_offset, first_instance));
}

VKAPI_ATTR void VKAPI_CALL vkCmdDrawIndirect(VkCommandBuffer cmd, VkBuffer buffer, VkDeviceSize offset,
        uint32_t count, uint32_t stride)
{
    compute_call(DRAW_INDIRECT, TOKEN(cmd), NULL, 0, WORDS(TOKEN(buffer), offset, count, stride));
}

VKAPI_ATTR void VKAPI_CALL vkCmdDrawIndexedIndirect(VkCommandBuffer cmd, VkBuffer buffer, VkDeviceSize offset,
        uint32_t count, uint32_t stride)
{
    compute_call(DRAW_INDEXED_INDIRECT, TOKEN(cmd), NULL, 0, WORDS(TOKEN(buffer), offset, count, stride));
}

#define RESOLVE_DRAW_FUNCTIONS \
    RESOLVE(vkCreateImageView); RESOLVE(vkDestroyImageView); RESOLVE(vkCreateRenderPass); \
    RESOLVE(vkDestroyRenderPass); RESOLVE(vkCreateFramebuffer); RESOLVE(vkDestroyFramebuffer); \
    RESOLVE(vkCmdClearColorImage); RESOLVE(vkCmdBeginRenderPass); RESOLVE(vkCmdNextSubpass); RESOLVE(vkCmdEndRenderPass); \
    RESOLVE(vkCmdClearAttachments); RESOLVE(vkCmdBindVertexBuffers); RESOLVE(vkCmdBindIndexBuffer); \
    RESOLVE(vkCmdSetDepthBounds); RESOLVE(vkCmdSetStencilCompareMask); RESOLVE(vkCmdSetStencilWriteMask); RESOLVE(vkCmdSetStencilReference); \
    RESOLVE(vkCmdSetDepthBias); RESOLVE(vkCmdSetBlendConstants); RESOLVE(vkCmdSetLineWidth); RESOLVE(vkCmdSetViewport); RESOLVE(vkCmdSetScissor); \
    RESOLVE(vkCmdDraw); RESOLVE(vkCmdDrawIndexed); RESOLVE(vkCmdPushConstants); \
    RESOLVE(vkCmdDrawIndirect); RESOLVE(vkCmdDrawIndexedIndirect);
