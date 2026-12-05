/* Linux LP64 host transport for single-threaded Vulkan CTS physical-device
 * queries, memory allocation and sampler tests. All supported Vulkan calls execute in vulkanCtsQueries.pi4.
 * Compile as libvulkan.so.1, using -fPIC -shared -Wl,-Bsymbolic. */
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
    ALLOCATE_MEMORY, FREE_MEMORY, CREATE_SAMPLER, DESTROY_SAMPLER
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

__attribute__((destructor)) static void close_transport(void)
{
    if (sock >= 0) {
        close(sock);
        fprintf(stderr, "Anvil live query totals: %u requests, %u format queries\n",
                sequence, format_queries);
        fprintf(stderr, "Anvil allocation calls: %u allocations, %u frees\n", allocations, frees);
        fprintf(stderr, "Anvil sampler calls: %u creates, %u destroys\n", sampler_creates, sampler_destroys);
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
    return exchange(req, out, sizeof(*out), NULL);
}

VKAPI_ATTR void VKAPI_CALL vkDestroyDevice(VkDevice device, const VkAllocationCallbacks *allocator)
{
    require(!allocator, "custom allocator unsupported");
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

VKAPI_ATTR void VKAPI_CALL vkFreeMemory(VkDevice device, VkDeviceMemory memory, const VkAllocationCallbacks *allocator)
{
    require(!allocator, "custom allocator unsupported");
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
    RESOLVE(vkFreeMemory);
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
    RESOLVE(vkCreateDevice);
    RESOLVE(vkDestroyDevice);
    RESOLVE(vkGetDeviceQueue);
    RESOLVE(vkAllocateMemory);
    RESOLVE(vkFreeMemory);
    RESOLVE(vkCreateSampler);
    RESOLVE(vkDestroySampler);
    RESOLVE(vkGetDeviceProcAddr);
    return NULL;
}
