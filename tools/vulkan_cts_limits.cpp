// Host-side analysis of a physical Pi 4 readback using Vulkan CTS 1.0.2.6.
// Include the upstream translation unit to use its private validateFeatureLimits.
#include "vktApiFeatureInfo.cpp"
#include <fstream>
#include <iostream>

int main(int argc, char** argv)
{
    if (argc != 3) {
        std::cerr << "usage: anvil-cts-limits board-report.bin analysis.qpa\n";
        return 2;
    }

    deUint32 header[8], footer;
    vk::VkPhysicalDeviceProperties properties;
    vk::VkPhysicalDeviceFeatures features;
    vk::VkQueueFamilyProperties queue;
    std::ifstream report(argv[1], std::ios::binary);
    if (!report.read(reinterpret_cast<char*>(header), sizeof(header)) ||
        header[0] != 0x56444331 || header[1] != 0 ||
        header[2] != sizeof(properties) || header[3] != sizeof(features) ||
        header[4] != sizeof(queue) || header[5] != 1 || header[6] != 1 ||
        header[7] != 0 ||
        !report.read(reinterpret_cast<char*>(&properties), sizeof(properties)) ||
        !report.read(reinterpret_cast<char*>(&features), sizeof(features)) ||
        !report.read(reinterpret_cast<char*>(&queue), sizeof(queue)) ||
        !report.read(reinterpret_cast<char*>(&footer), sizeof(footer)) ||
        footer != 0x43454e44 || report.peek() != std::ifstream::traits_type::eof()) {
        std::cerr << "Incomplete or incompatible device readback\n";
        return 2;
    }

    tcu::TestLog log(argv[2]);
    log.startCase("Anvil.Pi4.PhysicalReadback.Limits", QP_TEST_CASE_TYPE_SELF_VALIDATE);
    const bool limitsOk = vkt::api::validateFeatureLimits(&properties, &features, log);
    log.endCase(limitsOk ? QP_TEST_RESULT_PASS : QP_TEST_RESULT_FAIL,
                limitsOk ? "Limits passed" : "Limits below requirements");
    const vk::VkQueueFlags required = vk::VK_QUEUE_GRAPHICS_BIT | vk::VK_QUEUE_COMPUTE_BIT;
    const bool hasQueue = queue.queueCount && (queue.queueFlags & required) == required;
    std::cout << "queue flags " << queue.queueFlags << ", count " << queue.queueCount
              << ", CTS universal queue " << (hasQueue ? "available" : "missing")
              << ", robustBufferAccess " << features.robustBufferAccess
              << ", feature limits " << (limitsOk ? "pass" : "fail") << "\n";
    return limitsOk && hasQueue && features.robustBufferAccess ? 0 : 1;
}
