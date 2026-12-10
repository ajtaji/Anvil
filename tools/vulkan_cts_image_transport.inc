/* The signed endpoint reconstructs object create info from scalars. The image
 * copy and blit region structures are pointer-free Vulkan LP64 values. */
VKAPI_ATTR VkResult VKAPI_CALL vkGetPhysicalDeviceImageFormatProperties(VkPhysicalDevice physical,
        VkFormat format, VkImageType type, VkImageTiling tiling, VkImageUsageFlags usage,
        VkImageCreateFlags flags, VkImageFormatProperties *out)
{
    return compute_call(IMAGE_FORMAT, TOKEN(physical), out, sizeof(*out), WORDS(format, type, tiling, usage, flags));
}

VKAPI_ATTR VkResult VKAPI_CALL vkCreateImage(VkDevice device, const VkImageCreateInfo *ci,
        const VkAllocationCallbacks *allocator, VkImage *out)
{
    require(ci && ci->sType == VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO && !ci->pNext && !allocator &&
            out && ci->sharingMode == VK_SHARING_MODE_EXCLUSIVE, "unsupported image create info");
    return compute_call(CREATE_IMAGE, TOKEN(device), out, sizeof(*out), WORDS(ci->flags, ci->imageType,
        ci->format, ci->extent.width, ci->extent.height, ci->extent.depth, ci->mipLevels, ci->arrayLayers,
        ci->samples, ci->tiling, ci->usage, ci->sharingMode, ci->initialLayout));
}

VKAPI_ATTR void VKAPI_CALL vkDestroyImage(VkDevice device, VkImage image, const VkAllocationCallbacks *allocator)
{
    require(!allocator, "unsupported image allocator");
    compute_call(DESTROY_IMAGE, TOKEN(device), NULL, 0, WORDS(TOKEN(image)));
}

VKAPI_ATTR void VKAPI_CALL vkGetImageMemoryRequirements(VkDevice device, VkImage image, VkMemoryRequirements *out)
{
    compute_call(IMAGE_REQUIREMENTS, TOKEN(device), out, sizeof(*out), WORDS(TOKEN(image)));
}

VKAPI_ATTR VkResult VKAPI_CALL vkBindImageMemory(VkDevice device, VkImage image, VkDeviceMemory mem, VkDeviceSize off)
{
    return compute_call(BIND_IMAGE, TOKEN(device), NULL, 0, WORDS(TOKEN(image), TOKEN(mem), off));
}

VKAPI_ATTR VkResult VKAPI_CALL vkResetFences(VkDevice device, uint32_t count, const VkFence *fences)
{
    uint64_t handles[28];
    require(count && count <= 28 && fences, "unsupported fence array");
    for (uint32_t i = 0; i < count; ++i)
        handles[i] = TOKEN(fences[i]);
    return compute_call(RESET_FENCES, TOKEN(device), NULL, 0, handles, count*sizeof(handles[0]));
}

_Static_assert(sizeof(VkImageBlit) == 80 && sizeof(VkBufferImageCopy) == 56, "wire region ABI");

static void transfer_regions(enum operation op, VkCommandBuffer cmd, uintptr_t src, uintptr_t dst,
        uint32_t src_layout, uint32_t dst_layout, uint32_t filter, uint32_t count,
        const void *regions, size_t stride)
{
    struct request req = {.operation = op, .handle = TOKEN(cmd), .a = count, .b = src_layout,
                          .c = dst_layout, .d = filter};
    const size_t per_packet = (sizeof(req.data) - 16) / stride;
    require(count && count <= 64 && regions && per_packet, "unsupported transfer region count");
    memcpy(req.data, &src, 8);
    memcpy(req.data + 8, &dst, 8);
    for (uint32_t first = 0; first < count;) {
        uint32_t n = count - first;
        if (n > per_packet)
            n = (uint32_t)per_packet;
        req.reserved = first;
        memcpy(req.data + 16, (const uint8_t *)regions + first * stride, n * stride);
        require(exchange(req, NULL, 0, NULL) == VK_SUCCESS, "board rejected transfer region packet");
        first += n;
    }
    if (op == COPY_BUFFER) {
        ++buffer_copies;
        buffer_regions += count;
    } else if (op == RESOLVE_COLOR_IMAGE) {
        ++recorded_resolves;
        recorded_resolve_regions += count;
    } else if (op == BLIT_IMAGE) {
        ++recorded_blits;
        recorded_blit_regions += count;
    } else if (op == COPY_TO_IMAGE) {
        ++recorded_uploads;
    } else if (op == COPY_FROM_IMAGE) {
        ++recorded_readbacks;
    }
}

VKAPI_ATTR void VKAPI_CALL vkCmdCopyBufferToImage(VkCommandBuffer cmd, VkBuffer src, VkImage dst,
        VkImageLayout layout, uint32_t count, const VkBufferImageCopy *regions)
{
    transfer_regions(COPY_TO_IMAGE, cmd, TOKEN(src), TOKEN(dst), 0, layout, 0, count, regions, sizeof(*regions));
}

VKAPI_ATTR void VKAPI_CALL vkCmdCopyImageToBuffer(VkCommandBuffer cmd, VkImage src, VkImageLayout layout,
        VkBuffer dst, uint32_t count, const VkBufferImageCopy *regions)
{
    transfer_regions(COPY_FROM_IMAGE, cmd, TOKEN(src), TOKEN(dst), layout, 0, 0, count, regions, sizeof(*regions));
}

_Static_assert(sizeof(VkImageCopy) == 68, "wire image copy region ABI");

VKAPI_ATTR void VKAPI_CALL vkCmdCopyImage(VkCommandBuffer cmd, VkImage src, VkImageLayout src_layout,
        VkImage dst, VkImageLayout dst_layout, uint32_t count, const VkImageCopy *regions)
{
    transfer_regions(COPY_IMAGE, cmd, TOKEN(src), TOKEN(dst), src_layout, dst_layout, 0, count, regions, sizeof(*regions));
}

VKAPI_ATTR void VKAPI_CALL vkGetImageSubresourceLayout(VkDevice device, VkImage image,
        const VkImageSubresource *sub, VkSubresourceLayout *layout)
{
    require(sub && layout, "missing image subresource or layout");
    compute_call(IMAGE_SUBRESOURCE_LAYOUT, TOKEN(device), layout, sizeof(*layout),
                 WORDS(TOKEN(image), sub->aspectMask, sub->mipLevel, sub->arrayLayer));
}

VKAPI_ATTR void VKAPI_CALL vkCmdClearDepthStencilImage(VkCommandBuffer cmd, VkImage image, VkImageLayout layout,
        const VkClearDepthStencilValue *value, uint32_t count, const VkImageSubresourceRange *ranges)
{
    uint64_t clear_bits;
    _Static_assert(sizeof(*value) == sizeof(clear_bits), "wire depth and stencil ABI");
    require(value != NULL, "missing depth clear value");
    memcpy(&clear_bits, value, sizeof(clear_bits));
    transfer_regions(CLEAR_DEPTH_IMAGE, cmd, TOKEN(image), clear_bits, 0, layout, 0, count, ranges, sizeof(*ranges));
}

_Static_assert(sizeof(VkImageResolve) == 68, "wire image resolve region ABI");

VKAPI_ATTR void VKAPI_CALL vkCmdResolveImage(VkCommandBuffer cmd, VkImage src, VkImageLayout src_layout,
        VkImage dst, VkImageLayout dst_layout, uint32_t count, const VkImageResolve *regions)
{
    transfer_regions(RESOLVE_COLOR_IMAGE, cmd, TOKEN(src), TOKEN(dst), src_layout, dst_layout, 0, count, regions, sizeof(*regions));
}

VKAPI_ATTR void VKAPI_CALL vkCmdBlitImage(VkCommandBuffer cmd, VkImage src, VkImageLayout src_layout,
        VkImage dst, VkImageLayout dst_layout, uint32_t count, const VkImageBlit *regions, VkFilter filter)
{
    transfer_regions(BLIT_IMAGE, cmd, TOKEN(src), TOKEN(dst), src_layout, dst_layout, filter, count, regions, sizeof(*regions));
}

_Static_assert(sizeof(VkBufferCopy) == 24, "wire buffer copy region ABI");

VKAPI_ATTR void VKAPI_CALL vkCmdCopyBuffer(VkCommandBuffer cmd, VkBuffer src, VkBuffer dst,
        uint32_t count, const VkBufferCopy *regions)
{
    transfer_regions(COPY_BUFFER, cmd, TOKEN(src), TOKEN(dst), 0, 0, 0, count, regions, sizeof(*regions));
}

#define RESOLVE_IMAGE_FUNCTIONS \
    RESOLVE(vkCreateImage); RESOLVE(vkDestroyImage); RESOLVE(vkGetImageMemoryRequirements); \
    RESOLVE(vkCmdCopyBuffer); RESOLVE(vkBindImageMemory); RESOLVE(vkCmdCopyBufferToImage); RESOLVE(vkCmdCopyImageToBuffer); \
    RESOLVE(vkCmdClearDepthStencilImage); RESOLVE(vkCmdCopyImage); RESOLVE(vkCmdResolveImage); RESOLVE(vkGetImageSubresourceLayout); RESOLVE(vkCmdBlitImage); RESOLVE(vkResetFences);
