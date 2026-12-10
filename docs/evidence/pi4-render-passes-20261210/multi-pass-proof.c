#include <assert.h>
#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include <vulkan/vulkan_core.h>

static const uint32_t vert[]={
    0x7230203,0x10000,0x0,0x1c,0x0,0x20011,0x1,0x3000e,0x0,0x1,0x9000f,0x0,
    0x13,0x6e69616d,0x0,0xf,0x10,0x11,0x12,0x50048,0x9,0x0,0xb,0x0,
    0x30047,0x9,0x2,0x40047,0xf,0x1e,0x0,0x40047,0x10,0x1e,0x1,0x40047,
    0x11,0x1e,0x0,0x20013,0x1,0x30021,0x2,0x1,0x30016,0x3,0x20,0x40017,
    0x4,0x3,0x2,0x40017,0x5,0x3,0x4,0x40020,0x6,0x1,0x4,0x40020,
    0x7,0x1,0x4,0x40020,0x8,0x3,0x4,0x3001e,0x9,0x5,0x40020,0xa,
    0x3,0x9,0x40020,0x1b,0x3,0x5,0x40015,0xb,0x20,0x1,0x4002b,0xb,
    0xc,0x0,0x4002b,0x3,0xd,0x0,0x4002b,0x3,0xe,0x3f800000,0x4003b,0x6,
    0xf,0x1,0x4003b,0x7,0x10,0x1,0x4003b,0x8,0x11,0x3,0x4003b,0xa,
    0x12,0x3,0x50036,0x1,0x13,0x0,0x2,0x200f8,0x14,0x4003d,0x4,0x15,
    0xf,0x50051,0x3,0x16,0x15,0x0,0x50051,0x3,0x17,0x15,0x1,0x70050,
    0x5,0x18,0x16,0x17,0xd,0xe,0x50041,0x1b,0x19,0x12,0xc,0x3003e,
    0x19,0x18,0x4003d,0x4,0x1a,0x10,0x3003e,0x11,0x1a,0x100fd,0x10038,
};
static const uint32_t frag[]={
    0x7230203,0x10000,0x0,0x13,0x0,0x20011,0x1,0x3000e,0x0,0x1,0x7000f,0x4,
    0xe,0x6e69616d,0x0,0xc,0xd,0x30010,0xe,0x7,0x40047,0xb,0x22,0x0,
    0x40047,0xb,0x21,0x0,0x40047,0xc,0x1e,0x0,0x40047,0xd,0x1e,0x0,
    0x20013,0x1,0x30021,0x2,0x1,0x30016,0x3,0x20,0x40017,0x4,0x3,0x2,
    0x40017,0x5,0x3,0x4,0x90019,0x6,0x3,0x1,0x0,0x0,0x0,0x1,
    0x0,0x3001b,0x7,0x6,0x40020,0x8,0x0,0x7,0x40020,0x9,0x1,0x4,
    0x40020,0xa,0x3,0x5,0x4003b,0x8,0xb,0x0,0x4003b,0x9,0xc,0x1,
    0x4003b,0xa,0xd,0x3,0x50036,0x1,0xe,0x0,0x2,0x200f8,0xf,0x4003d,
    0x7,0x10,0xb,0x4003d,0x4,0x11,0xc,0x50057,0x5,0x12,0x10,0x11,
    0x3003e,0xd,0x12,0x100fd,0x10038,
};
static VkDevice dev;
static VkQueue queue;
static VkCommandBuffer cmd;
static VkFence fence;
static void begin(void) {
    VkCommandBufferBeginInfo bi={.sType=VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO};
    assert(vkBeginCommandBuffer(cmd,&bi)==VK_SUCCESS);
}
static void finish(void) {
    VkSubmitInfo submit={.sType=VK_STRUCTURE_TYPE_SUBMIT_INFO,.commandBufferCount=1,.pCommandBuffers=&cmd};
    VkResult result = vkEndCommandBuffer(cmd);
    if (result != VK_SUCCESS) fprintf(stderr, "end command buffer: %d\n", result);
    assert(result == VK_SUCCESS);
    result = vkQueueSubmit(queue,1,&submit,fence);
    if (result != VK_SUCCESS) fprintf(stderr, "submit command buffer: %d\n", result);
    assert(result == VK_SUCCESS);
    assert(vkWaitForFences(dev,1,&fence,1,UINT64_MAX)==VK_SUCCESS);
    assert(vkResetFences(dev,1,&fence)==VK_SUCCESS);
    assert(vkResetCommandBuffer(cmd,0)==VK_SUCCESS);
}
static VkDeviceMemory allocate(VkDeviceSize size) {
    VkMemoryAllocateInfo ai={.sType=VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,.allocationSize=size};
    VkDeviceMemory m; assert(!vkAllocateMemory(dev,&ai,0,&m)); return m;
}

enum { W=16, H=16 };
typedef struct {
    VkImage image;
    VkDeviceMemory memory;
    VkImageView view;
} Target;

static Target make_target(VkFormat format, VkSampleCountFlagBits samples, VkImageTiling tiling, VkImageUsageFlags usage, VkImageAspectFlags aspect, VkDeviceMemory shared)
{
    Target target;
    VkImageCreateInfo ci={.sType=VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO,.imageType=VK_IMAGE_TYPE_2D,.format=format,
        .extent={W,H,1},.mipLevels=1,.arrayLayers=1,.samples=samples,.tiling=tiling,.usage=usage};
    assert(vkCreateImage(dev,&ci,0,&target.image)==VK_SUCCESS);
    VkMemoryRequirements req;
    vkGetImageMemoryRequirements(dev,target.image,&req);
    target.memory=shared ? shared : allocate(req.size);
    assert(vkBindImageMemory(dev,target.image,target.memory,0)==VK_SUCCESS);
    VkImageViewCreateInfo view={.sType=VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO,.image=target.image,
        .viewType=VK_IMAGE_VIEW_TYPE_2D,.format=format,.subresourceRange={aspect,0,1,0,1}};
    assert(vkCreateImageView(dev,&view,0,&target.view)==VK_SUCCESS);
    return target;
}


int main(void)
{
    setvbuf(stdout,NULL,_IONBF,0);
    VkApplicationInfo app={.sType=VK_STRUCTURE_TYPE_APPLICATION_INFO,.pApplicationName="deqp",.pEngineName="deqp",
        .apiVersion=VK_API_VERSION_1_0};
    VkInstanceCreateInfo ic={.sType=VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO,.pApplicationInfo=&app};
    VkInstance inst;
    assert(vkCreateInstance(&ic,0,&inst)==VK_SUCCESS);
    uint32_t physicalCount=1;
    VkPhysicalDevice physical;
    assert(vkEnumeratePhysicalDevices(inst,&physicalCount,&physical)==VK_SUCCESS);
    float priority=1;
    VkDeviceQueueCreateInfo qc={.sType=VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO,.queueCount=1,.pQueuePriorities=&priority};
    VkDeviceCreateInfo dc={.sType=VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO,.queueCreateInfoCount=1,.pQueueCreateInfos=&qc};
    assert(vkCreateDevice(physical,&dc,0,&dev)==VK_SUCCESS);
    vkGetDeviceQueue(dev,0,0,&queue);
    VkCommandPool pool;
    VkCommandPoolCreateInfo pc={.sType=VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO,.flags=VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT};
    assert(vkCreateCommandPool(dev,&pc,0,&pool)==VK_SUCCESS);
    VkCommandBufferAllocateInfo ac={.sType=VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,.commandPool=pool,
        .level=VK_COMMAND_BUFFER_LEVEL_PRIMARY,.commandBufferCount=1};
    assert(vkAllocateCommandBuffers(dev,&ac,&cmd)==VK_SUCCESS);
    VkFenceCreateInfo fc={.sType=VK_STRUCTURE_TYPE_FENCE_CREATE_INFO};
    assert(vkCreateFence(dev,&fc,0,&fence)==VK_SUCCESS);





    const VkImageUsageFlags attachment_usage=VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT|VK_IMAGE_USAGE_TRANSFER_SRC_BIT;
    const VkImageUsageFlags sampled_usage=attachment_usage|VK_IMAGE_USAGE_SAMPLED_BIT;
    Target screen[3];
    screen[0]=make_target(VK_FORMAT_R8G8B8A8_UNORM,VK_SAMPLE_COUNT_1_BIT,VK_IMAGE_TILING_OPTIMAL,
        sampled_usage,VK_IMAGE_ASPECT_COLOR_BIT,VK_NULL_HANDLE);
    screen[1]=make_target(VK_FORMAT_R8G8B8A8_UNORM,VK_SAMPLE_COUNT_1_BIT,VK_IMAGE_TILING_OPTIMAL,
        sampled_usage,VK_IMAGE_ASPECT_COLOR_BIT,VK_NULL_HANDLE);
    screen[2]=make_target(VK_FORMAT_R8G8B8A8_UNORM,VK_SAMPLE_COUNT_1_BIT,VK_IMAGE_TILING_LINEAR,
        attachment_usage,VK_IMAGE_ASPECT_COLOR_BIT,VK_NULL_HANDLE);

    VkAttachmentDescription attachment={.format=VK_FORMAT_R8G8B8A8_UNORM,.samples=VK_SAMPLE_COUNT_1_BIT,
        .loadOp=VK_ATTACHMENT_LOAD_OP_CLEAR,.storeOp=VK_ATTACHMENT_STORE_OP_STORE,
        .stencilLoadOp=VK_ATTACHMENT_LOAD_OP_DONT_CARE,.stencilStoreOp=VK_ATTACHMENT_STORE_OP_DONT_CARE,
        .initialLayout=VK_IMAGE_LAYOUT_UNDEFINED,.finalLayout=VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL};
    const VkAttachmentReference ref={0,VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL};
    const VkSubpassDescription subpass={.pipelineBindPoint=VK_PIPELINE_BIND_POINT_GRAPHICS,.colorAttachmentCount=1,.pColorAttachments=&ref};
    const VkRenderPassCreateInfo pass_info={.sType=VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO,.attachmentCount=1,
        .pAttachments=&attachment,.subpassCount=1,.pSubpasses=&subpass};
    VkRenderPass passes[2];
    assert(vkCreateRenderPass(dev,&pass_info,NULL,&passes[0])==VK_SUCCESS);
    attachment.finalLayout=VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL;
    assert(vkCreateRenderPass(dev,&pass_info,NULL,&passes[1])==VK_SUCCESS);
    VkFramebuffer buffers[3];
    const VkClearValue clears[3]={{.color.float32={1,0,0,1}},{.color.float32={0,1,0,1}},{.color.float32={0,0,1,1}}};
    VkRenderPassBeginInfo render[3];
    for (unsigned i=0; i<3; ++i) {
        const VkFramebufferCreateInfo ci={.sType=VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO,.renderPass=passes[i==2],
            .attachmentCount=1,.pAttachments=&screen[i].view,.width=W,.height=H,.layers=1};
        assert(vkCreateFramebuffer(dev,&ci,NULL,&buffers[i])==VK_SUCCESS);
        render[i]=(VkRenderPassBeginInfo){.sType=VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO,.renderPass=passes[i==2],
            .framebuffer=buffers[i],.renderArea={{0,0},{W,H}},.clearValueCount=1,.pClearValues=&clears[i]};
    }

    const VkDescriptorSetLayoutBinding lb={.binding=0,.descriptorType=VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER,
        .descriptorCount=1,.stageFlags=VK_SHADER_STAGE_FRAGMENT_BIT};
    const VkDescriptorSetLayoutCreateInfo lci={.sType=VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO,
        .bindingCount=1,.pBindings=&lb};
    VkDescriptorSetLayout set_layout;
    assert(vkCreateDescriptorSetLayout(dev,&lci,NULL,&set_layout)==VK_SUCCESS);
    const VkDescriptorPoolSize pool_size={VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER,2};
    const VkDescriptorPoolCreateInfo pi={.sType=VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO,
        .maxSets=2,.poolSizeCount=1,.pPoolSizes=&pool_size};
    VkDescriptorPool desc_pool;
    assert(vkCreateDescriptorPool(dev,&pi,NULL,&desc_pool)==VK_SUCCESS);
    const VkDescriptorSetAllocateInfo dsai={.sType=VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO,
        .descriptorPool=desc_pool,.descriptorSetCount=1,.pSetLayouts=&set_layout};
    VkDescriptorSet sets[2];
    for (unsigned i=0; i<2; ++i) assert(vkAllocateDescriptorSets(dev,&dsai,&sets[i])==VK_SUCCESS);
    const VkSamplerCreateInfo si={.sType=VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO,
        .magFilter=VK_FILTER_NEAREST,.minFilter=VK_FILTER_NEAREST,.mipmapMode=VK_SAMPLER_MIPMAP_MODE_NEAREST,
        .addressModeU=VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE,.addressModeV=VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE,
        .addressModeW=VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE};
    VkSampler sampler;
    assert(vkCreateSampler(dev,&si,NULL,&sampler)==VK_SUCCESS);
    for (unsigned i=0; i<2; ++i) {
        const VkDescriptorImageInfo info={sampler,screen[i].view,VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL};
        const VkWriteDescriptorSet write={.sType=VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET,.dstSet=sets[i],
            .descriptorCount=1,.descriptorType=VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER,.pImageInfo=&info};
        vkUpdateDescriptorSets(dev,1,&write,0,NULL);
    }

    VkPipelineLayout layout;
    const VkPipelineLayoutCreateInfo lc={.sType=VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO,
        .setLayoutCount=1,.pSetLayouts=&set_layout};
    assert(vkCreatePipelineLayout(dev,&lc,NULL,&layout)==VK_SUCCESS);
    VkShaderModule modules[2];
    VkShaderModuleCreateInfo sm={.sType=VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO,.pCode=vert,.codeSize=sizeof(vert)};
    assert(vkCreateShaderModule(dev,&sm,NULL,&modules[0])==VK_SUCCESS);
    sm.pCode=frag; sm.codeSize=sizeof(frag);
    assert(vkCreateShaderModule(dev,&sm,NULL,&modules[1])==VK_SUCCESS);
    const VkPipelineShaderStageCreateInfo stages[2]={
        {.sType=VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO,.stage=VK_SHADER_STAGE_VERTEX_BIT,.module=modules[0],.pName="main"},
        {.sType=VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO,.stage=VK_SHADER_STAGE_FRAGMENT_BIT,.module=modules[1],.pName="main"}};
    const float vertices[3][4]={{-1,-1,0,0},{3,-1,2,0},{-1,3,0,2}};
    const VkBufferCreateInfo vci={.sType=VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO,.size=sizeof(vertices),
        .usage=VK_BUFFER_USAGE_VERTEX_BUFFER_BIT};
    VkBuffer vb;
    assert(vkCreateBuffer(dev,&vci,NULL,&vb)==VK_SUCCESS);
    VkMemoryRequirements vr;
    vkGetBufferMemoryRequirements(dev,vb,&vr);
    VkDeviceMemory vertex_mem=allocate(vr.size);
    assert(vkBindBufferMemory(dev,vb,vertex_mem,0)==VK_SUCCESS);
    void *mapped;
    assert(vkMapMemory(dev,vertex_mem,0,VK_WHOLE_SIZE,0,&mapped)==VK_SUCCESS);
    memcpy(mapped,vertices,sizeof(vertices));
    const VkMappedMemoryRange vmap={.sType=VK_STRUCTURE_TYPE_MAPPED_MEMORY_RANGE,.memory=vertex_mem,.size=VK_WHOLE_SIZE};
    assert(vkFlushMappedMemoryRanges(dev,1,&vmap)==VK_SUCCESS);
    vkUnmapMemory(dev,vertex_mem);
    const VkVertexInputBindingDescription binding={0,16,VK_VERTEX_INPUT_RATE_VERTEX};
    const VkVertexInputAttributeDescription attributes[]={{0,0,VK_FORMAT_R32G32_SFLOAT,0},{1,0,VK_FORMAT_R32G32_SFLOAT,8}};
    const VkPipelineVertexInputStateCreateInfo vi={.sType=VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO,
        .vertexBindingDescriptionCount=1,.pVertexBindingDescriptions=&binding,
        .vertexAttributeDescriptionCount=2,.pVertexAttributeDescriptions=attributes};
    const VkPipelineInputAssemblyStateCreateInfo ia={.sType=VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO,
        .topology=VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST};
    const VkViewport viewport={0,0,W,H,0,1};
    VkRect2D scissor={{0,0},{W,H/2}};
    const VkPipelineViewportStateCreateInfo vp={.sType=VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO,
        .viewportCount=1,.pViewports=&viewport,.scissorCount=1,.pScissors=&scissor};
    const VkPipelineRasterizationStateCreateInfo rs={.sType=VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO,.lineWidth=1};
    const VkPipelineMultisampleStateCreateInfo ms={.sType=VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO,
        .rasterizationSamples=VK_SAMPLE_COUNT_1_BIT};
    const VkPipelineColorBlendAttachmentState blend={.colorWriteMask=15};
    const VkPipelineColorBlendStateCreateInfo cb={.sType=VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO,
        .attachmentCount=1,.pAttachments=&blend};
    VkGraphicsPipelineCreateInfo gp={.sType=VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO,.stageCount=2,.pStages=stages,
        .pVertexInputState=&vi,.pInputAssemblyState=&ia,.pViewportState=&vp,.pRasterizationState=&rs,.pMultisampleState=&ms,
        .pColorBlendState=&cb,.layout=layout,.renderPass=passes[0],.basePipelineIndex=-1};
    VkPipeline pipes[2];
    assert(vkCreateGraphicsPipelines(dev,NULL,1,&gp,NULL,&pipes[0])==VK_SUCCESS);
    scissor.extent.height=H;
    gp.renderPass=passes[1];
    assert(vkCreateGraphicsPipelines(dev,NULL,1,&gp,NULL,&pipes[1])==VK_SUCCESS);

    enum { GUARD_WORDS=16, PIXELS=W*H, SLOT_WORDS=PIXELS+2*GUARD_WORDS, TOTAL=3*SLOT_WORDS*4 };
    const uint32_t sentinel=0x2a59d7ed;
    const VkBufferCreateInfo bci={.sType=VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO,.size=TOTAL,
        .usage=VK_BUFFER_USAGE_TRANSFER_DST_BIT};
    VkBuffer readback;
    assert(vkCreateBuffer(dev,&bci,NULL,&readback)==VK_SUCCESS);
    VkMemoryRequirements rr;
    vkGetBufferMemoryRequirements(dev,readback,&rr);
    VkDeviceMemory read_mem=allocate(rr.size);
    assert(vkBindBufferMemory(dev,readback,read_mem,0)==VK_SUCCESS);
    assert(vkMapMemory(dev,read_mem,0,VK_WHOLE_SIZE,0,&mapped)==VK_SUCCESS);
    uint32_t *words=mapped;
    const VkMappedMemoryRange rmap={.sType=VK_STRUCTURE_TYPE_MAPPED_MEMORY_RANGE,.memory=read_mem,.size=VK_WHOLE_SIZE};
    for (unsigned i=0; i<TOTAL/4; ++i) words[i]=sentinel;
    assert(vkFlushMappedMemoryRanges(dev,1,&rmap)==VK_SUCCESS);

    begin();
    for (unsigned i=0; i<3; ++i) {
        vkCmdBeginRenderPass(cmd,&render[i],VK_SUBPASS_CONTENTS_INLINE);
        if (i) {
            const VkDeviceSize offset=0;
            vkCmdBindPipeline(cmd,VK_PIPELINE_BIND_POINT_GRAPHICS,pipes[i-1]);
            vkCmdBindVertexBuffers(cmd,0,1,&vb,&offset);
            vkCmdBindDescriptorSets(cmd,VK_PIPELINE_BIND_POINT_GRAPHICS,layout,0,1,&sets[i-1],0,NULL);
            vkCmdDraw(cmd,3,1,0,0);
        }
        vkCmdEndRenderPass(cmd);
        if (i<2) {
            const VkImageMemoryBarrier sample={.sType=VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
                .srcAccessMask=VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT,.dstAccessMask=VK_ACCESS_SHADER_READ_BIT,
                .oldLayout=VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,.newLayout=VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
                .srcQueueFamilyIndex=VK_QUEUE_FAMILY_IGNORED,.dstQueueFamilyIndex=VK_QUEUE_FAMILY_IGNORED,
                .image=screen[i].image,.subresourceRange={VK_IMAGE_ASPECT_COLOR_BIT,0,1,0,1}};
            vkCmdPipelineBarrier(cmd,VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT,
                0,0,NULL,0,NULL,1,&sample);
        }
    }
    for (unsigned i=0; i<3; ++i) {
        const VkImageMemoryBarrier read={.sType=VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
            .srcAccessMask=VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT|VK_ACCESS_SHADER_READ_BIT,.dstAccessMask=VK_ACCESS_TRANSFER_READ_BIT,
            .oldLayout=i==2?VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL:VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
            .newLayout=VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
            .srcQueueFamilyIndex=VK_QUEUE_FAMILY_IGNORED,.dstQueueFamilyIndex=VK_QUEUE_FAMILY_IGNORED,
            .image=screen[i].image,.subresourceRange={VK_IMAGE_ASPECT_COLOR_BIT,0,1,0,1}};
        vkCmdPipelineBarrier(cmd,VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT|VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT,
            VK_PIPELINE_STAGE_TRANSFER_BIT,0,0,NULL,0,NULL,1,&read);
        const VkBufferImageCopy copy={.bufferOffset=(i*SLOT_WORDS+GUARD_WORDS)*4,
            .imageSubresource={VK_IMAGE_ASPECT_COLOR_BIT,0,0,1},.imageExtent={W,H,1}};
        vkCmdCopyImageToBuffer(cmd,screen[i].image,VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,readback,1,&copy);
    }
    finish();
    assert(vkInvalidateMappedMemoryRanges(dev,1,&rmap)==VK_SUCCESS);
    for (unsigned i=0; i<3; ++i) {
        for (unsigned off=0; off<SLOT_WORDS; ++off) {
            const unsigned pixel=off-GUARD_WORDS;
            const uint32_t expected=pixel>=PIXELS?sentinel:i==0||pixel/W<H/2?0xff0000ff:0xff00ff00;
            if (words[i*SLOT_WORDS+off]!=expected) {
                fprintf(stderr,"pass %u word %u: got %08x expected %08x\n",
                    i,off,words[i*SLOT_WORDS+off],expected);
                return 1;
            }
        }
        printf("PROOF pass %u matched %u pixels and %u guard words\n",i,PIXELS,2*GUARD_WORDS);
    }
    /* Exercise Anvil's admission check with deliberate stale-object misuse. */
    begin();
    VkRenderPassBeginInfo stale_test_first=render[0];
    stale_test_first.pClearValues=&clears[2];
    vkCmdBeginRenderPass(cmd,&stale_test_first,VK_SUBPASS_CONTENTS_INLINE);
    vkCmdEndRenderPass(cmd);
    vkCmdBeginRenderPass(cmd,&render[2],VK_SUBPASS_CONTENTS_INLINE);
    vkCmdEndRenderPass(cmd);
    assert(vkEndCommandBuffer(cmd)==VK_SUCCESS);
    vkDestroyFramebuffer(dev,buffers[2],NULL);
    buffers[2]=VK_NULL_HANDLE;
    const VkSubmitInfo stale={.sType=VK_STRUCTURE_TYPE_SUBMIT_INFO,.commandBufferCount=1,.pCommandBuffers=&cmd};
    const VkResult rejected=vkQueueSubmit(queue,1,&stale,fence);
    printf("Stale framebuffer in later pass returned %d\n",rejected);
    assert(rejected==-20004);
    assert(vkResetCommandBuffer(cmd,0)==VK_SUCCESS);
    for (unsigned i=0; i<SLOT_WORDS; ++i) words[i]=sentinel;
    assert(vkFlushMappedMemoryRanges(dev,1,&rmap)==VK_SUCCESS);
    begin();
    const VkBufferImageCopy saved={.bufferOffset=GUARD_WORDS*4,
        .imageSubresource={VK_IMAGE_ASPECT_COLOR_BIT,0,0,1},.imageExtent={W,H,1}};
    vkCmdCopyImageToBuffer(cmd,screen[0].image,VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,readback,1,&saved);
    finish();
    assert(vkInvalidateMappedMemoryRanges(dev,1,&rmap)==VK_SUCCESS);
    for (unsigned i=0; i<SLOT_WORDS; ++i)
        assert(words[i]==(i>=GUARD_WORDS && i<GUARD_WORDS+PIXELS?0xff0000ff:sentinel));
    puts("PROOF later stale framebuffer rejected before any earlier clear");

    vkUnmapMemory(dev,read_mem);
    vkDestroyBuffer(dev,readback,NULL);
    vkFreeMemory(dev,read_mem,NULL);
    vkDestroyBuffer(dev,vb,NULL);
    vkFreeMemory(dev,vertex_mem,NULL);
    for (unsigned i=0; i<2; ++i) {
        vkDestroyPipeline(dev,pipes[i],NULL);
        vkDestroyShaderModule(dev,modules[i],NULL);
    }
    vkDestroyPipelineLayout(dev,layout,NULL);
    vkDestroyDescriptorPool(dev,desc_pool,NULL);
    vkDestroyDescriptorSetLayout(dev,set_layout,NULL);
    vkDestroySampler(dev,sampler,NULL);
    for (unsigned i=0; i<3; ++i) {
        if (buffers[i]) vkDestroyFramebuffer(dev,buffers[i],NULL);
        vkDestroyImageView(dev,screen[i].view,NULL);
        vkDestroyImage(dev,screen[i].image,NULL);
        vkFreeMemory(dev,screen[i].memory,NULL);
    }
    vkDestroyRenderPass(dev,passes[0],NULL);
    vkDestroyRenderPass(dev,passes[1],NULL);
    vkDestroyFence(dev,fence,NULL);
    vkDestroyCommandPool(dev,pool,NULL);
    vkDestroyDevice(dev,NULL);
    vkDestroyInstance(inst,NULL);
    return 0;
}
