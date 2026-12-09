/* The Pi currently emits a version-one cache header. Carry the bytes returned
 * by the API so the CTS can check and re-import the device's actual data. */
VKAPI_ATTR VkResult VKAPI_CALL vkCreatePipelineCache(VkDevice device, const VkPipelineCacheCreateInfo *info,
        const VkAllocationCallbacks *allocator, VkPipelineCache *out)
{
    struct request req = {.operation = CREATE_CACHE, .handle = TOKEN(device)};
    if (!out)
        return VK_ERROR_INITIALIZATION_FAILED;
    *out = VK_NULL_HANDLE;
    if (allocator || !info || info->sType != VK_STRUCTURE_TYPE_PIPELINE_CACHE_CREATE_INFO || info->pNext ||
        info->initialDataSize > sizeof(req.data) || (info->initialDataSize && !info->pInitialData))
        return VK_ERROR_FEATURE_NOT_PRESENT;
    req.a = info->flags;
    req.b = (uint32_t)info->initialDataSize;
    if (req.b)
        memcpy(req.data, info->pInitialData, req.b);
    return exchange(req, out, sizeof(*out), NULL);
}

VKAPI_ATTR void VKAPI_CALL vkDestroyPipelineCache(VkDevice device, VkPipelineCache cache,
        const VkAllocationCallbacks *allocator)
{
    require(!allocator, "custom cache allocator unsupported");
    require(compute_call(DESTROY_CACHE, TOKEN(device), NULL, 0, WORDS(TOKEN(cache))) == VK_SUCCESS,
            "cache destruction failed");
}

VKAPI_ATTR VkResult VKAPI_CALL vkGetPipelineCacheData(VkDevice device, VkPipelineCache cache,
        size_t *size, void *data)
{
    struct request req = {.operation = GET_CACHE_DATA, .handle = TOKEN(device), .b = data != NULL};
    uint8_t reply[sizeof(((struct reply *)0)->data)];
    if (!size)
        return VK_ERROR_INITIALIZATION_FAILED;
    if (data)
        req.a = *size < sizeof(reply) - sizeof(*size) ? (uint32_t)*size : sizeof(reply) - sizeof(*size);
    memcpy(req.data, &cache, sizeof(cache));
    VkResult result = exchange(req, reply, sizeof(*size) + req.a, NULL);
    if (result == VK_SUCCESS || result == VK_INCOMPLETE) {
        memcpy(size, reply, sizeof(*size));
        if (data) {
            require(*size <= req.a, "invalid cache data size");
            memcpy(data, reply + sizeof(*size), *size);
        }
    }
    return result;
}

VKAPI_ATTR VkResult VKAPI_CALL vkMergePipelineCaches(VkDevice device, VkPipelineCache dst,
        uint32_t count, const VkPipelineCache *sources)
{
    struct request req = {.operation = MERGE_CACHES, .handle = TOKEN(device), .a = count};
    if (!count || !sources || count > (sizeof(req.data) - sizeof(dst)) / sizeof(*sources))
        return VK_ERROR_FEATURE_NOT_PRESENT;
    memcpy(req.data, &dst, sizeof(dst));
    memcpy(req.data + sizeof(dst), sources, count * sizeof(*sources));
    return exchange(req, NULL, 0, NULL);
}
