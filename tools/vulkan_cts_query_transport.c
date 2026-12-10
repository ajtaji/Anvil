/* Linux LP64 host transport for single-threaded Vulkan CTS physical-device
 * queries and resource tests. All supported Vulkan calls execute in vulkanCtsQueries.pi4.
 * Compile as libvulkan.so.1, using -fPIC -shared -Wl,-Bsymbolic. */
#define _POSIX_C_SOURCE 200809L
#include <vulkan/vulkan_core.h>
#include <arpa/inet.h>
#include <errno.h>
#include <poll.h>
#include <stdint.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

enum operation {
    INSTANCE_EXT = 1, INSTANCE_LAYERS, CREATE_INSTANCE, DESTROY_INSTANCE,
    PHYSICAL_DEVICES, DEVICE_EXT, DEVICE_LAYERS, QUEUE_FAMILIES,
    FEATURES, PROPERTIES, MEMORY, FORMAT, CREATE_DEVICE, DESTROY_DEVICE, GET_QUEUE,
    ALLOCATE_MEMORY, FREE_MEMORY, CREATE_SAMPLER, DESTROY_SAMPLER,
    CREATE_BUFFER, DESTROY_BUFFER, BUFFER_REQUIREMENTS, BIND_BUFFER,
    MAP_MEMORY, UNMAP_MEMORY, READ_MAPPING, WRITE_MAPPING, FLUSH_RANGES, INVALIDATE_RANGES,
    SHADER_WORDS, CREATE_SHADER, DESTROY_SHADER, CREATE_SET_LAYOUT, DESTROY_SET_LAYOUT,
    CREATE_PIPE_LAYOUT, DESTROY_PIPE_LAYOUT, CREATE_COMPUTE_PIPE, DESTROY_PIPE,
    CREATE_DESC_POOL, DESTROY_DESC_POOL, ALLOC_SET, FREE_SET, WRITE_SET,
    CREATE_CMD_POOL, DESTROY_CMD_POOL, ALLOC_CMD, FREE_CMD, BEGIN_CMD, END_CMD,
    BIND_PIPE, BIND_SET, DISPATCH_INDIRECT, BUFFER_BARRIER,
    CREATE_FENCE, DESTROY_FENCE, QUEUE_SUBMIT, WAIT_FENCE, DISPATCH_DIRECT,
    IMAGE_FORMAT, CREATE_IMAGE, DESTROY_IMAGE, IMAGE_REQUIREMENTS, BIND_IMAGE,
    MIXED_BARRIERS, COPY_TO_IMAGE, COPY_FROM_IMAGE, BLIT_IMAGE, RESET_FENCES, IMAGE_PROGRESS,
    WRITE_MAPPING_MASKED, CREATE_VIEW, DESTROY_VIEW, CREATE_PASS, DESTROY_PASS,
    CREATE_FRAMEBUFFER, DESTROY_FRAMEBUFFER, CLEAR_COLOR_IMAGE, BEGIN_PASS, END_PASS,
    CLEAR_ATTACHMENTS, BIND_VERTEX_BUFFERS, BIND_INDEX_BUFFER, DRAW_INDIRECT, DRAW_INDEXED_INDIRECT,
    FRAME_COMPLETIONS, CLEAR_ATTACHMENT_RECTS, FILL_BUFFER, UPDATE_BUFFER, BUFFER_WRITE_PROGRESS, COPY_BUFFER,
    CREATE_BUFFER_VIEW, DESTROY_BUFFER_VIEW, RESET_DESC_POOL, COPY_SET, DRAW, DRAW_INDEXED, CREATE_GRAPHICS_PIPE,
    CREATE_CACHE, DESTROY_CACHE, GET_CACHE_DATA, MERGE_CACHES, COPY_IMAGE, IMAGE_SUBRESOURCE_LAYOUT, CLEAR_DEPTH_IMAGE, SET_LINE_WIDTH, SET_VIEWPORT, SET_SCISSOR, SET_BLEND_CONSTANTS, SET_DEPTH_BIAS,
    SET_DEPTH_BOUNDS, SET_STENCIL_COMPARE_MASK, SET_STENCIL_WRITE_MASK, SET_STENCIL_REFERENCE,
    GET_FENCE_STATUS, QUEUE_WAIT_IDLE, DEVICE_WAIT_IDLE, CREATE_EVENT, DESTROY_EVENT, GET_EVENT_STATUS, SET_EVENT, RESET_EVENT,
    CMD_SET_EVENT, CMD_RESET_EVENT, CMD_WAIT_EVENTS, QUEUE_COMMAND_BATCH, RESET_COMMAND_BUFFER, RESET_COMMAND_POOL, CREATE_SEMAPHORE, DESTROY_SEMAPHORE, QUEUE_SUBMIT_INFOS, EXECUTE_SECONDARIES,
    CREATE_QUERY_POOL, DESTROY_QUERY_POOL, RESET_QUERIES, WRITE_TIMESTAMP, GET_QUERY_RESULTS, COPY_QUERY_RESULTS, BEGIN_QUERY, END_QUERY, MEMORY_COMMITMENT, RESOLVE_COLOR_IMAGE,
    NEXT_SUBPASS, CREATE_SUBPASSES, STAGE_PASS_ATTACHMENTS, CREATE_COLOR_TARGET_PASS, BEGIN_COLOR_TARGET_PASS, PUSH_CONSTANTS
};

struct request {
    uint32_t magic, sequence, operation, a, b, c, d, reserved;
    uint64_t handle;
    uint8_t data[224];
};

struct reply {
    uint32_t magic, sequence;
    int32_t result;
    uint32_t count;
    uint8_t data[1088];
};

_Static_assert(sizeof(struct request) == 264, "wire request layout");
_Static_assert(sizeof(void *) == 8 && sizeof(VkPhysicalDeviceFeatures) == 220, "LP64 ABI");
static const uint32_t magic = 0x31514356;
static int sock = -1;
static uint32_t sequence, format_queries, allocations, frees, sampler_creates, sampler_destroys;

static uint32_t board_images[6];
static uint32_t frame_start[2], completed_bins, completed_renders;
static int track_frames;
static int has_image_progress, masked_mapping_available;
/* The fixed-size device reply advertises masked writes in its unused count. */
enum { MASKED_MAPPING_TAG = 0x4d415031, MAPPING_MASK_BYTES = 24 };
static uint32_t maps, unmaps, reads, writes, flushes, invalidations;
static uint32_t shaders, pipelines, indirect_commands, submits, fence_waits;
static uint32_t cache_creates, cache_destroys, commitment_queries;
static uint32_t graphics_requests, graphics_successes;
static uint32_t recorded_blits, recorded_blit_regions, recorded_uploads, recorded_readbacks;
static uint32_t recorded_resolves, recorded_resolve_regions;
static uint32_t fills, updates, buffer_copies, buffer_regions, board_writes[6];
static uint32_t buffer_view_creates, buffer_view_destroys;
static uint32_t buffer_creates, buffer_destroys, buffer_requirements, buffer_binds;

__attribute__((destructor)) static void close_transport(void)
{
    if (sock >= 0) {
        close(sock);
        fprintf(stderr, "Anvil live query totals: %u requests, %u format queries\n",
                sequence, format_queries);
        fprintf(stderr, "Anvil allocation calls: %u allocations, %u frees\n", allocations, frees);
        fprintf(stderr, "Anvil sampler calls: %u creates, %u destroys\n", sampler_creates, sampler_destroys);
        if (buffer_view_creates || buffer_view_destroys)
            fprintf(stderr, "Anvil buffer view calls: %u creates, %u destroys\n", buffer_view_creates, buffer_view_destroys);
        fprintf(stderr, "Anvil buffer calls: %u creates, %u destroys, %u requirements, %u binds\n",
                buffer_creates, buffer_destroys, buffer_requirements, buffer_binds);
        fprintf(stderr, "Anvil compute calls: %u shader modules, %u pipelines, %u indirect commands, %u submits, %u fence waits\n",
                shaders, pipelines, indirect_commands, submits, fence_waits);
        if (commitment_queries)
            fprintf(stderr, "Anvil memory commitment calls: %u\n", commitment_queries);
        if (cache_creates || cache_destroys)
            fprintf(stderr, "Anvil pipeline cache calls: %u creates, %u destroys\n", cache_creates, cache_destroys);
        if (graphics_requests)
            fprintf(stderr, "Anvil graphics pipeline creation: %u submitted, %u successful\n",
                    graphics_requests, graphics_successes);
        if (recorded_resolves)
            fprintf(stderr, "Anvil image resolves: %u commands, %u regions\n", recorded_resolves, recorded_resolve_regions);
        if (recorded_blits || recorded_uploads || recorded_readbacks)
            fprintf(stderr, "Anvil image calls: %u uploads, %u blits, %u blit regions, %u readbacks\n",
                    recorded_uploads, recorded_blits, recorded_blit_regions, recorded_readbacks);
        if (fills || updates || buffer_copies)
            fprintf(stderr, "Anvil buffer transfers: %u fills, %u updates, %u copies, %u regions; endpoint %u fills, %u updates, %u update bytes, %u DMA operations, %u copies, %u regions\n",
                    fills, updates, buffer_copies, buffer_regions, board_writes[0], board_writes[1],
                    board_writes[2], board_writes[3], board_writes[4], board_writes[5]);
        if (track_frames)
            fprintf(stderr, "Anvil V3D frame completions: %u bin, %u render\n",
                    completed_bins, completed_renders);
        if (has_image_progress)
            fprintf(stderr, "Anvil board image totals: %u uploads, %u blits, %u regions, %u readbacks, %u submits, %u CSD completions\n",
                    board_images[0], board_images[1], board_images[2], board_images[3],
                    board_images[4], board_images[5]);
        fprintf(stderr, "Anvil mapping calls: %u maps, %u unmaps, %u reads, %u writes, %u flushes, %u invalidations\n",
                maps, unmaps, reads, writes, flushes, invalidations);
    }
}

static void require(int ok, const char *detail)
{
    if (!ok) {
        fprintf(stderr, "Anvil CTS transport: %s\n", detail);
        exit(2);
    }
}

static void connect_board(void)
{
    struct sockaddr_in peer = {.sin_family = AF_INET, .sin_port = htons(55184)};
    const char *address = getenv("ANVIL_CTS_BOARD");
    require(address && inet_pton(AF_INET, address, &peer.sin_addr) == 1,
            "set ANVIL_CTS_BOARD to the leased Pi 4 IPv4 address");
    sock = socket(AF_INET, SOCK_DGRAM, 0);
    require(sock >= 0 && connect(sock, (struct sockaddr *)&peer, sizeof(peer)) == 0,
            "could not open the Pi 4 query socket");
}

static VkResult exchange(struct request req, void *out, size_t item_size, uint32_t *count)
{
    struct reply reply;
    struct pollfd event;
    if (sock < 0)
        connect_board();
    req.magic = magic;
    req.sequence = ++sequence;
    if (req.operation == FORMAT)
        ++format_queries;
    if (req.operation == ALLOCATE_MEMORY)
        ++allocations;
    if (req.operation == FREE_MEMORY)
        ++frees;
    if (req.operation == CREATE_SAMPLER)
        ++sampler_creates;
    if (req.operation == DESTROY_SAMPLER)
        ++sampler_destroys;
    event = (struct pollfd){.fd = sock, .events = POLLIN};
    /* The first request can precede the operator's signed payload launch.
     * Repeating an acknowledged sequence never repeats the board API call. */
    int attempts = sequence == 1 ? 400 : 20;
    /* Queue submission may perform a large layered transfer before replying.
     * The physical endpoint replays the reply for the same sequence number. */
    if (req.operation == QUEUE_SUBMIT || req.operation == QUEUE_SUBMIT_INFOS)
        attempts = 100;
    for (int i = 0; i < attempts; ++i) {
        ssize_t sent = send(sock, &req, sizeof(req), 0);
        if (sent < 0 && errno != ECONNREFUSED && errno != EINTR)
            require(0, "UDP send failed");
        if (poll(&event, 1, 200) <= 0)
            continue;
        ssize_t bytes = recv(sock, &reply, sizeof(reply), 0);
        if (bytes < 16 || reply.magic != magic || reply.sequence != sequence)
            continue;
        size_t length = out ? item_size : 0;
        if (count) {
            require(reply.count <= 1 && (!out || reply.count <= req.a), "bad enumeration count");
            length *= reply.count;
            *count = reply.count;
        }
        if (req.operation == FEATURES || req.operation == PROPERTIES || req.operation == MEMORY) {
            size_t mask_bytes = (item_size + 7) / 8;
            require(out && item_size + mask_bytes <= sizeof(reply.data) &&
                    (size_t)bytes == 16 + item_size + mask_bytes, "bad property reply");
            for (size_t j = 0; j < item_size; ++j)
                if (!(reply.data[item_size + j / 8] & (1u << (j % 8))))
                    ((uint8_t *)out)[j] = reply.data[j];
            return (VkResult)reply.result;
        }
        require(length <= sizeof(reply.data) && (size_t)bytes == 16 + length, "bad reply length");
        if (req.operation == CREATE_DEVICE && reply.result == VK_SUCCESS)
            masked_mapping_available = reply.count == MASKED_MAPPING_TAG;
        if (reply.result == VK_SUCCESS && req.operation == CREATE_CACHE)
            ++cache_creates;
        if (reply.result == VK_SUCCESS && req.operation == DESTROY_CACHE)
            ++cache_destroys;
        if (length)
            memcpy(out, reply.data, length);
        return (VkResult)reply.result;
    }
    fprintf(stderr, "Anvil CTS transport: timed out at request %u, operation %u\n", sequence, req.operation);
    exit(2);
}

static VkResult enumerate(enum operation op, uintptr_t handle, uint32_t *count,
                          void *out, size_t item_size)
{
    require(count != NULL, "null enumeration count");
    struct request req = {.operation = op, .handle = handle, .a = out ? *count : 0, .b = out != NULL};
    require(req.a <= 1, "enumeration capacity exceeds transport support");
    return exchange(req, out, item_size, count);
}

VKAPI_ATTR VkResult VKAPI_CALL vkEnumerateInstanceExtensionProperties(const char *layer,
        uint32_t *n, VkExtensionProperties *out)
{
    require(!layer, "named layer query unsupported");
    return enumerate(INSTANCE_EXT, 0, n, out, sizeof(*out));
}

VKAPI_ATTR VkResult VKAPI_CALL vkEnumerateInstanceLayerProperties(uint32_t *n, VkLayerProperties *out)
{
    return enumerate(INSTANCE_LAYERS, 0, n, out, sizeof(*out));
}

VKAPI_ATTR VkResult VKAPI_CALL vkCreateInstance(const VkInstanceCreateInfo *ci,
        const VkAllocationCallbacks *allocator, VkInstance *out)
{
    require(ci && ci->sType == VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO && !ci->pNext &&
            !ci->flags && !ci->enabledLayerCount && !allocator && out, "unsupported instance create info");
    const VkApplicationInfo *app = ci->pApplicationInfo;
    require(app && app->sType == VK_STRUCTURE_TYPE_APPLICATION_INFO && !app->pNext &&
            app->pApplicationName && !strcmp(app->pApplicationName, "deqp") &&
            app->pEngineName && !strcmp(app->pEngineName, "deqp"), "unsupported application info");
    require(!ci->enabledExtensionCount || (ci->enabledExtensionCount == 1 &&
            !strcmp(ci->ppEnabledExtensionNames[0], "VK_KHR_surface")), "unsupported instance extensions");
    struct request req = {.operation = CREATE_INSTANCE, .a = app->apiVersion,
        .b = ci->enabledExtensionCount, .c = app->applicationVersion, .d = app->engineVersion};
    return exchange(req, out, sizeof(*out), NULL);
}

VKAPI_ATTR void VKAPI_CALL vkDestroyInstance(VkInstance instance, const VkAllocationCallbacks *allocator)
{
    require(!allocator, "custom allocator unsupported");
    exchange((struct request){.operation = DESTROY_INSTANCE, .handle = (uintptr_t)instance}, NULL, 0, NULL);
}

VKAPI_ATTR VkResult VKAPI_CALL vkEnumeratePhysicalDevices(VkInstance instance, uint32_t *n, VkPhysicalDevice *out)
{
    return enumerate(PHYSICAL_DEVICES, (uintptr_t)instance, n, out, sizeof(*out));
}

VKAPI_ATTR VkResult VKAPI_CALL vkEnumerateDeviceExtensionProperties(VkPhysicalDevice physical,
        const char *layer, uint32_t *n, VkExtensionProperties *out)
{
    require(!layer, "named layer query unsupported");
    return enumerate(DEVICE_EXT, (uintptr_t)physical, n, out, sizeof(*out));
}

VKAPI_ATTR VkResult VKAPI_CALL vkEnumerateDeviceLayerProperties(VkPhysicalDevice physical,
        uint32_t *n, VkLayerProperties *out)
{
    return enumerate(DEVICE_LAYERS, (uintptr_t)physical, n, out, sizeof(*out));
}

VKAPI_ATTR void VKAPI_CALL vkGetPhysicalDeviceQueueFamilyProperties(VkPhysicalDevice physical,
        uint32_t *n, VkQueueFamilyProperties *out)
{
    enumerate(QUEUE_FAMILIES, (uintptr_t)physical, n, out, sizeof(*out));
}

#define DEVICE_QUERY(name, op, type) \
    VKAPI_ATTR void VKAPI_CALL name(VkPhysicalDevice physical, type *out) { \
        exchange((struct request){.operation = op, .handle = (uintptr_t)physical}, out, sizeof(*out), NULL); \
    }
DEVICE_QUERY(vkGetPhysicalDeviceFeatures, FEATURES, VkPhysicalDeviceFeatures)
DEVICE_QUERY(vkGetPhysicalDeviceProperties, PROPERTIES, VkPhysicalDeviceProperties)
DEVICE_QUERY(vkGetPhysicalDeviceMemoryProperties, MEMORY, VkPhysicalDeviceMemoryProperties)

VKAPI_ATTR void VKAPI_CALL vkGetPhysicalDeviceFormatProperties(VkPhysicalDevice physical,
        VkFormat format, VkFormatProperties *out)
{
    exchange((struct request){.operation = FORMAT, .handle = (uintptr_t)physical, .a = format},
             out, sizeof(*out), NULL);
}

VKAPI_ATTR VkResult VKAPI_CALL vkCreateDevice(VkPhysicalDevice physical, const VkDeviceCreateInfo *ci,
        const VkAllocationCallbacks *allocator, VkDevice *out)
{
    require(ci && ci->sType == VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO && !ci->pNext && !ci->flags &&
            !ci->enabledLayerCount && !ci->enabledExtensionCount && !allocator && out &&
            ci->queueCreateInfoCount == 1 && ci->pQueueCreateInfos, "unsupported device create info");
    const VkDeviceQueueCreateInfo *q = ci->pQueueCreateInfos;
    require(q->sType == VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO && !q->pNext && !q->flags &&
            q->queueCount == 1 && q->pQueuePriorities, "unsupported queue create info");
    struct request req = {.operation = CREATE_DEVICE, .handle = (uintptr_t)physical,
        .a = q->queueFamilyIndex, .b = ci->pEnabledFeatures != NULL};
    memcpy(&req.c, q->pQueuePriorities, sizeof(float));
    if (ci->pEnabledFeatures)
        memcpy(req.data, ci->pEnabledFeatures, sizeof(*ci->pEnabledFeatures));
    VkResult result = exchange(req, out, sizeof(*out), NULL);
    if (result == VK_SUCCESS && getenv("ANVIL_CTS_FRAME_COMPLETIONS")) {
        struct request counters = {.operation = FRAME_COMPLETIONS, .handle = (uintptr_t)*out};
        require(exchange(counters, frame_start, sizeof(frame_start), NULL) == VK_SUCCESS,
                "initial V3D frame counters missing");
        track_frames = 1;
    }
    return result;
}

VKAPI_ATTR void VKAPI_CALL vkDestroyDevice(VkDevice device, const VkAllocationCallbacks *allocator)
{
    require(!allocator, "custom allocator unsupported");
    if (track_frames) {
        uint32_t end[2];
        struct request counters = {.operation = FRAME_COMPLETIONS, .handle = (uintptr_t)device};
        require(exchange(counters, end, sizeof(end), NULL) == VK_SUCCESS, "final V3D frame counters missing");
        completed_bins += (end[0] - frame_start[0]) & 255u;
        completed_renders += (end[1] - frame_start[1]) & 255u;
    }
    if (fills || updates || buffer_copies) {
        struct request req = {.operation = BUFFER_WRITE_PROGRESS, .handle = (uintptr_t)device};
        require(exchange(req, board_writes, sizeof(board_writes), NULL) == VK_SUCCESS,
                "missing board buffer write counters");
    }
    if (recorded_blits || recorded_uploads || recorded_readbacks) {
        struct request req = {.operation = IMAGE_PROGRESS, .handle = (uintptr_t)device};
        require(exchange(req, board_images, sizeof(board_images), NULL) == VK_SUCCESS,
                "missing board image counters");
        has_image_progress = 1;
    }
    exchange((struct request){.operation = DESTROY_DEVICE, .handle = (uintptr_t)device}, NULL, 0, NULL);
}

VKAPI_ATTR void VKAPI_CALL vkGetDeviceQueue(VkDevice device, uint32_t family, uint32_t index, VkQueue *out)
{
    exchange((struct request){.operation = GET_QUEUE, .handle = (uintptr_t)device, .a = family, .b = index},
             out, sizeof(*out), NULL);
}

VKAPI_ATTR VkResult VKAPI_CALL vkAllocateMemory(VkDevice device, const VkMemoryAllocateInfo *info,
        const VkAllocationCallbacks *allocator, VkDeviceMemory *out)
{
    require(info && info->sType == VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO && !info->pNext &&
            !allocator && out, "unsupported memory allocation");
    struct request req = {.operation = ALLOCATE_MEMORY, .handle = (uintptr_t)device,
                          .a = info->memoryTypeIndex};
    memcpy(req.data, &info->allocationSize, sizeof(info->allocationSize));
    return exchange(req, out, sizeof(*out), NULL);
}

VKAPI_ATTR void VKAPI_CALL vkGetDeviceMemoryCommitment(VkDevice device, VkDeviceMemory memory, VkDeviceSize *out)
{
    struct request req = {.operation = MEMORY_COMMITMENT, .handle = (uintptr_t)device};
    memcpy(req.data, &memory, sizeof(memory));
    if (exchange(req, out, sizeof(*out), NULL) == VK_SUCCESS)
        ++commitment_queries;
}

/* The CTS runs in another address space. A mapped allocation is mirrored in
 * host memory; last_seen distinguishes host writes from newer board data. */
struct mapping {
    struct mapping *next;
    VkDevice device;
    VkDeviceMemory memory;
    VkDeviceSize offset, size;
    uint8_t *allocation, *data, *last_seen;
};
static struct mapping *active_maps;

static struct mapping *lookup_map(VkDevice device, VkDeviceMemory memory)
{
    for (struct mapping *m = active_maps; m; m = m->next)
        if (m->device == device && m->memory == memory)
            return m;
    return NULL;
}

static void release_map(struct mapping *m)
{
    struct mapping **link = &active_maps;
    while (*link != m)
        link = &(*link)->next;
    *link = m->next;
    free(m->allocation);
    free(m->last_seen);
    free(m);
}

static void copy_mapping(struct mapping *m, size_t start, size_t bytes, int upload)
{
    struct request req = {.operation = upload ? WRITE_MAPPING : READ_MAPPING,
                          .handle = (uintptr_t)m->device};
    memcpy(req.data, &m->memory, 8);
    require(start <= m->size && bytes <= m->size - start, "mapping span outside allocation");
    if (upload && masked_mapping_available)
        req.operation = WRITE_MAPPING_MASKED;
    size_t end = start + bytes;
    while (start < end) {
        size_t amount = end - start;
        if (upload) {
            size_t data_offset = req.operation == WRITE_MAPPING_MASKED ? 16 + MAPPING_MASK_BYTES : 16;
            if (amount > sizeof(req.data) - data_offset)
                amount = sizeof(req.data) - data_offset;
            if (!memcmp(m->data + start, m->last_seen + start, amount)) {
                start += amount;
                continue;
            }
            /* Preserve device writes to neighboring clean bytes. */
            if (req.operation == WRITE_MAPPING_MASKED) {
                uint8_t *mask = req.data + 16;
                memset(mask, 0, MAPPING_MASK_BYTES);
                for (size_t i = 0; i < amount; ++i)
                    if (m->data[start + i] != m->last_seen[start + i])
                        mask[i / 8] |= 1u << (i % 8);
            } else {
                while (m->data[start] == m->last_seen[start]) {
                    ++start;
                    --amount;
                }
                size_t dirty = 1;
                while (dirty < amount && m->data[start + dirty] != m->last_seen[start + dirty])
                    ++dirty;
                amount = dirty;
            }
            memcpy(req.data + data_offset, m->data + start, amount);
            ++writes;
        } else {
            if (amount > sizeof(((struct reply *)0)->data))
                amount = sizeof(((struct reply *)0)->data);
            ++reads;
        }
        uint64_t offset = m->offset + start;
        memcpy(req.data + 8, &offset, 8);
        req.a = (uint32_t)amount;
        require(exchange(req, upload ? NULL : m->data + start, amount, NULL) == VK_SUCCESS,
                "board mapping transfer failed");
        memcpy(m->last_seen + start, m->data + start, amount);
        start += amount;
    }
}

VKAPI_ATTR VkResult VKAPI_CALL vkMapMemory(VkDevice device, VkDeviceMemory memory, VkDeviceSize offset,
        VkDeviceSize size, VkMemoryMapFlags flags, void **out)
{
    require(out != NULL, "null mapping output");
    *out = NULL;
    struct request req = {.operation = MAP_MEMORY, .handle = (uintptr_t)device, .a = flags};
    memcpy(req.data, &memory, 8);
    memcpy(req.data + 8, &offset, 8);
    memcpy(req.data + 16, &size, 8);
    uint64_t length = 0;
    ++maps;
    VkResult rc = exchange(req, &length, sizeof(length), NULL);
    if (rc != VK_SUCCESS)
        return rc;
    require(!lookup_map(device, memory) && length && length <= SIZE_MAX - 4095, "invalid mapping span");
    struct mapping *m = calloc(1, sizeof(*m));
    size_t padding = offset % 4096;
    if (!m || posix_memalign((void **)&m->allocation, 4096, padding + length) ||
            !(m->last_seen = malloc(length))) {
        if (m)
            free(m->allocation);
        free(m);
        req.operation = UNMAP_MEMORY;
        exchange(req, NULL, 0, NULL);
        return VK_ERROR_OUT_OF_HOST_MEMORY;
    }
    m->data = m->allocation + padding;
    m->device = device;
    m->memory = memory;
    m->offset = offset;
    m->size = length;
    m->next = active_maps;
    active_maps = m;
    copy_mapping(m, 0, length, 0);
    *out = m->data;
    return VK_SUCCESS;
}

VKAPI_ATTR void VKAPI_CALL vkUnmapMemory(VkDevice device, VkDeviceMemory memory)
{
    struct mapping *m = lookup_map(device, memory);
    struct request req = {.operation = UNMAP_MEMORY, .handle = (uintptr_t)device};
    memcpy(req.data, &memory, 8);
    if (m)
        copy_mapping(m, 0, m->size, 1);
    ++unmaps;
    exchange(req, NULL, 0, NULL);
    if (m)
        release_map(m);
}

static VkResult mapped_ranges(enum operation op, VkDevice device, uint32_t count, const VkMappedMemoryRange *ranges)
{
    struct request req = {.operation = op, .handle = (uintptr_t)device, .a = count};
    require(count && count <= sizeof(req.data) / 24 && ranges, "unsupported mapped range count");
    for (uint32_t i = 0; i < count; ++i) {
        const VkMappedMemoryRange *r = &ranges[i];
        require(r->sType == VK_STRUCTURE_TYPE_MAPPED_MEMORY_RANGE && !r->pNext, "unsupported range header");
        memcpy(req.data + 24*i, &r->memory, 8);
        memcpy(req.data + 24*i + 8, &r->offset, 8);
        memcpy(req.data + 24*i + 16, &r->size, 8);
    }
    /* The endpoint's current host-visible memory is coherent. Validate the
     * entire array with the board before accepting or copying any range. */
    if (op == FLUSH_RANGES) ++flushes; else ++invalidations;
    VkResult rc = exchange(req, NULL, 0, NULL);
    if (rc != VK_SUCCESS)
        return rc;
    for (uint32_t i = 0; i < count; ++i) {
        struct mapping *m = lookup_map(device, ranges[i].memory);
        require(m && ranges[i].offset >= m->offset, "missing validated mapping");
        size_t start = ranges[i].offset - m->offset;
        size_t bytes = ranges[i].size == VK_WHOLE_SIZE ? m->size - start : ranges[i].size;
        copy_mapping(m, start, bytes, 1);
        if (op == INVALIDATE_RANGES)
            copy_mapping(m, start, bytes, 0);
    }
    return rc;
}

VKAPI_ATTR VkResult VKAPI_CALL vkFlushMappedMemoryRanges(VkDevice device, uint32_t n, const VkMappedMemoryRange *ranges)
{
    return mapped_ranges(FLUSH_RANGES, device, n, ranges);
}

VKAPI_ATTR VkResult VKAPI_CALL vkInvalidateMappedMemoryRanges(VkDevice device, uint32_t n, const VkMappedMemoryRange *ranges)
{
    return mapped_ranges(INVALIDATE_RANGES, device, n, ranges);
}

VKAPI_ATTR void VKAPI_CALL vkFreeMemory(VkDevice device, VkDeviceMemory memory, const VkAllocationCallbacks *allocator)
{
    require(!allocator, "custom allocator unsupported");
    struct mapping *m = lookup_map(device, memory);
    if (m)
        release_map(m);
    struct request req = {.operation = FREE_MEMORY, .handle = (uintptr_t)device};
    memcpy(req.data, &memory, sizeof(memory));
    exchange(req, NULL, 0, NULL);
}

VKAPI_ATTR VkResult VKAPI_CALL vkCreateSampler(VkDevice device, const VkSamplerCreateInfo *info,
        const VkAllocationCallbacks *allocator, VkSampler *out)
{
    _Static_assert(offsetof(VkSamplerCreateInfo, unnormalizedCoordinates) + sizeof(VkBool32)
                   - offsetof(VkSamplerCreateInfo, flags) == 64, "sampler scalar block");
    require(info && info->sType == VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO && !info->pNext &&
            !allocator && out, "unsupported sampler creation");
    struct request req = {.operation = CREATE_SAMPLER, .handle = (uintptr_t)device};
    memcpy(req.data, (const uint8_t *)info + offsetof(VkSamplerCreateInfo, flags), 64);
    return exchange(req, out, sizeof(*out), NULL);
}

VKAPI_ATTR void VKAPI_CALL vkDestroySampler(VkDevice device, VkSampler sampler, const VkAllocationCallbacks *allocator)
{
    require(!allocator, "custom allocator unsupported");
    struct request req = {.operation = DESTROY_SAMPLER, .handle = (uintptr_t)device};
    memcpy(req.data, &sampler, sizeof(sampler));
    exchange(req, NULL, 0, NULL);
}

VKAPI_ATTR VkResult VKAPI_CALL vkCreateBuffer(VkDevice device, const VkBufferCreateInfo *info,
        const VkAllocationCallbacks *allocator, VkBuffer *out)
{
    require(info && info->sType == VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO && !info->pNext &&
            !allocator && out, "unsupported buffer creation");
    struct request req = {.operation = CREATE_BUFFER, .handle = (uintptr_t)device,
                          .a = info->flags, .b = info->usage, .c = info->sharingMode};
    memcpy(req.data, &info->size, sizeof(info->size));
    /* Queue family indices are ignored for exclusive sharing. */
    if (info->sharingMode == VK_SHARING_MODE_CONCURRENT) {
        req.d = info->queueFamilyIndexCount;
        require(req.d <= (sizeof(req.data) - 8) / 4 && info->pQueueFamilyIndices,
                "unsupported buffer sharing list");
        memcpy(req.data + 8, info->pQueueFamilyIndices, req.d * sizeof(uint32_t));
    }
    ++buffer_creates;
    return exchange(req, out, sizeof(*out), NULL);
}

VKAPI_ATTR void VKAPI_CALL vkDestroyBuffer(VkDevice device, VkBuffer buffer, const VkAllocationCallbacks *allocator)
{
    require(!allocator, "custom allocator unsupported");
    struct request req = {.operation = DESTROY_BUFFER, .handle = (uintptr_t)device};
    memcpy(req.data, &buffer, sizeof(buffer));
    ++buffer_destroys;
    exchange(req, NULL, 0, NULL);
}

VKAPI_ATTR VkResult VKAPI_CALL vkCreateBufferView(VkDevice device, const VkBufferViewCreateInfo *info,
        const VkAllocationCallbacks *allocator, VkBufferView *out)
{
    require(info && info->sType == VK_STRUCTURE_TYPE_BUFFER_VIEW_CREATE_INFO && !info->pNext &&
            !allocator && out, "unsupported buffer view creation");
    struct request req = {.operation = CREATE_BUFFER_VIEW, .handle = (uintptr_t)device,
                          .a = info->flags, .b = info->format};
    memcpy(req.data, &info->buffer, sizeof(info->buffer));
    memcpy(req.data + 8, &info->offset, sizeof(info->offset));
    memcpy(req.data + 16, &info->range, sizeof(info->range));
    VkResult result = exchange(req, out, sizeof(*out), NULL);
    if (result == VK_SUCCESS)
        ++buffer_view_creates;
    return result;
}

VKAPI_ATTR void VKAPI_CALL vkDestroyBufferView(VkDevice device, VkBufferView view, const VkAllocationCallbacks *allocator)
{
    require(!allocator, "custom allocator unsupported");
    struct request req = {.operation = DESTROY_BUFFER_VIEW, .handle = (uintptr_t)device};
    memcpy(req.data, &view, sizeof(view));
    require(exchange(req, NULL, 0, NULL) == VK_SUCCESS, "buffer view destruction failed");
    ++buffer_view_destroys;
}

VKAPI_ATTR void VKAPI_CALL vkGetBufferMemoryRequirements(VkDevice device, VkBuffer buffer,
        VkMemoryRequirements *out)
{
    _Static_assert(sizeof(VkMemoryRequirements) == 24, "LP64 memory requirements");
    require(out != NULL, "missing buffer requirements output");
    struct request req = {.operation = BUFFER_REQUIREMENTS, .handle = (uintptr_t)device};
    memcpy(req.data, &buffer, sizeof(buffer));
    ++buffer_requirements;
    exchange(req, out, sizeof(*out), NULL);
}

VKAPI_ATTR VkResult VKAPI_CALL vkBindBufferMemory(VkDevice device, VkBuffer buffer,
        VkDeviceMemory memory, VkDeviceSize offset)
{
    struct request req = {.operation = BIND_BUFFER, .handle = (uintptr_t)device};
    memcpy(req.data, &buffer, sizeof(buffer));
    memcpy(req.data + 8, &memory, sizeof(memory));
    memcpy(req.data + 16, &offset, sizeof(offset));
    ++buffer_binds;
    return exchange(req, NULL, 0, NULL);
}

#include "vulkan_cts_compute_transport.inc"
#include "vulkan_cts_image_transport.inc"
#include "vulkan_cts_draw_transport.inc"
#include "vulkan_cts_graphics_pipeline.inc"
#include "vulkan_cts_pipeline_cache.inc"

/* Only expose functions this transport can marshal. The CTS uses these
 * addresses locally. Device handles and all query results come from Anvil. */
#define RESOLVE(name) if (!strcmp(pName, #name)) return (PFN_vkVoidFunction)name
VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL vkGetDeviceProcAddr(VkDevice device, const char *pName)
{
    if (!device || !pName)
        return NULL;
    RESOLVE(vkDestroyDevice);
    RESOLVE(vkGetDeviceQueue);
    RESOLVE(vkAllocateMemory);
    RESOLVE(vkGetDeviceMemoryCommitment);
    RESOLVE(vkFreeMemory);
    RESOLVE(vkMapMemory);
    RESOLVE(vkUnmapMemory);
    RESOLVE(vkFlushMappedMemoryRanges);
    RESOLVE(vkInvalidateMappedMemoryRanges);
    RESOLVE(vkCreateBuffer);
    RESOLVE(vkDestroyBuffer);
    RESOLVE(vkCreateBufferView);
    RESOLVE(vkDestroyBufferView);
    RESOLVE(vkGetBufferMemoryRequirements);
    RESOLVE(vkBindBufferMemory);
    RESOLVE_COMPUTE_FUNCTIONS
    RESOLVE_IMAGE_FUNCTIONS
    RESOLVE_DRAW_FUNCTIONS
    RESOLVE(vkCreateGraphicsPipelines);
    RESOLVE(vkCreatePipelineCache);
    RESOLVE(vkDestroyPipelineCache);
    RESOLVE(vkGetPipelineCacheData);
    RESOLVE(vkMergePipelineCaches);
    RESOLVE(vkCreateSampler);
    RESOLVE(vkDestroySampler);
    RESOLVE(vkGetDeviceProcAddr);
    return NULL;
}

VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL vkGetInstanceProcAddr(VkInstance instance, const char *pName)
{
    if (!pName)
        return NULL;
    RESOLVE(vkCreateInstance);
    RESOLVE(vkEnumerateInstanceLayerProperties);
    RESOLVE(vkEnumerateInstanceExtensionProperties);
    if (!instance)
        return NULL;
    RESOLVE(vkDestroyInstance);
    RESOLVE(vkEnumeratePhysicalDevices);
    RESOLVE(vkEnumerateDeviceExtensionProperties);
    RESOLVE(vkEnumerateDeviceLayerProperties);
    RESOLVE(vkGetPhysicalDeviceQueueFamilyProperties);
    RESOLVE(vkGetPhysicalDeviceFeatures);
    RESOLVE(vkGetPhysicalDeviceProperties);
    RESOLVE(vkGetPhysicalDeviceMemoryProperties);
    RESOLVE(vkGetPhysicalDeviceFormatProperties);
    RESOLVE(vkGetPhysicalDeviceImageFormatProperties);
    RESOLVE(vkCreateDevice);
    RESOLVE(vkDestroyDevice);
    RESOLVE(vkGetDeviceQueue);
    RESOLVE(vkAllocateMemory);
    RESOLVE(vkGetDeviceMemoryCommitment);
    RESOLVE(vkFreeMemory);
    RESOLVE(vkMapMemory);
    RESOLVE(vkUnmapMemory);
    RESOLVE(vkFlushMappedMemoryRanges);
    RESOLVE(vkInvalidateMappedMemoryRanges);
    RESOLVE(vkCreateBuffer);
    RESOLVE(vkDestroyBuffer);
    RESOLVE(vkCreateBufferView);
    RESOLVE(vkDestroyBufferView);
    RESOLVE(vkGetBufferMemoryRequirements);
    RESOLVE(vkBindBufferMemory);
    RESOLVE_COMPUTE_FUNCTIONS
    RESOLVE_IMAGE_FUNCTIONS
    RESOLVE_DRAW_FUNCTIONS
    RESOLVE(vkCreateGraphicsPipelines);
    RESOLVE(vkCreatePipelineCache);
    RESOLVE(vkDestroyPipelineCache);
    RESOLVE(vkGetPipelineCacheData);
    RESOLVE(vkMergePipelineCaches);
    RESOLVE(vkCreateSampler);
    RESOLVE(vkDestroySampler);
    RESOLVE(vkGetDeviceProcAddr);
    return NULL;
}
