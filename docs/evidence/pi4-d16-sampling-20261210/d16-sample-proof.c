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

enum { W=71, H=19 };
static uint16_t depth_code(unsigned x,unsigned y) {
    static const uint16_t codes[]={0,0x4040,0x8080,0xc0c0,0xffff};
    return codes[(x+2*y)%5];
}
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


int main(int argc,char **argv)
{
    setvbuf(stdout,NULL,_IONBF,0);
    const int ordered=argc==2 && strcmp(argv[1],"ordered")==0;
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





    VkFormatProperties props;
    vkGetPhysicalDeviceFormatProperties(physical,VK_FORMAT_D16_UNORM,&props);
    printf("D16 linear=%08x optimal=%08x\n",props.linearTilingFeatures,props.optimalTilingFeatures);
    assert((props.optimalTilingFeatures & VK_FORMAT_FEATURE_SAMPLED_IMAGE_BIT)!=0);
    assert((props.linearTilingFeatures & VK_FORMAT_FEATURE_SAMPLED_IMAGE_BIT)==0);
    const VkImageUsageFlags depth_usage=VK_IMAGE_USAGE_SAMPLED_BIT |
        VK_IMAGE_USAGE_TRANSFER_DST_BIT | VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT;
    VkImageFormatProperties ip;
    assert(vkGetPhysicalDeviceImageFormatProperties(physical,VK_FORMAT_D16_UNORM,VK_IMAGE_TYPE_2D,
        VK_IMAGE_TILING_OPTIMAL,depth_usage,0,&ip)==VK_SUCCESS);
    assert(ip.maxExtent.width>=W && ip.maxExtent.height>=H && ip.maxMipLevels==1);
    assert(ip.sampleCounts==VK_SAMPLE_COUNT_1_BIT);
    Target texture=make_target(VK_FORMAT_D16_UNORM,VK_SAMPLE_COUNT_1_BIT,VK_IMAGE_TILING_OPTIMAL,
        depth_usage,VK_IMAGE_ASPECT_DEPTH_BIT,VK_NULL_HANDLE);
    const VkImageSubresourceRange range={VK_IMAGE_ASPECT_DEPTH_BIT,0,1,0,1};
    enum { UPLOAD_BYTES=W*H*2 };
    VkBufferCreateInfo upload_info={.sType=VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO,.size=UPLOAD_BYTES,
        .usage=VK_BUFFER_USAGE_TRANSFER_SRC_BIT};
    VkBuffer upload;
    assert(vkCreateBuffer(dev,&upload_info,NULL,&upload)==VK_SUCCESS);
    VkMemoryRequirements ur;
    vkGetBufferMemoryRequirements(dev,upload,&ur);
    VkDeviceMemory upload_mem=allocate(ur.size);
    assert(vkBindBufferMemory(dev,upload,upload_mem,0)==VK_SUCCESS);
    uint16_t *upload_pixels;
    assert(vkMapMemory(dev,upload_mem,0,UPLOAD_BYTES,0,(void **)&upload_pixels)==VK_SUCCESS);
    for (unsigned y=0; y<H; ++y)
        for (unsigned x=0; x<W; ++x)
            upload_pixels[y*W+x]=depth_code(x,y);
    const VkBufferImageCopy image_copy={
        .imageSubresource={VK_IMAGE_ASPECT_DEPTH_BIT,0,0,1},
        .imageExtent={W,H,1}};
    const VkMappedMemoryRange upload_mapping={
        .sType=VK_STRUCTURE_TYPE_MAPPED_MEMORY_RANGE,.memory=upload_mem,.size=UPLOAD_BYTES};
    assert(vkFlushMappedMemoryRanges(dev,1,&upload_mapping)==VK_SUCCESS);
    vkUnmapMemory(dev,upload_mem);
    const VkSamplerCreateInfo sci={.sType=VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO,
        .magFilter=VK_FILTER_NEAREST,.minFilter=VK_FILTER_NEAREST,.mipmapMode=VK_SAMPLER_MIPMAP_MODE_NEAREST,
        .addressModeU=VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE,.addressModeV=VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE,
        .addressModeW=VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE};
    VkSampler sampler;
    assert(vkCreateSampler(dev,&sci,NULL,&sampler)==VK_SUCCESS);
    const VkImageLayout layouts[]={VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
        VK_IMAGE_LAYOUT_DEPTH_STENCIL_READ_ONLY_OPTIMAL,VK_IMAGE_LAYOUT_GENERAL};
    const VkDescriptorSetLayoutBinding slb={.binding=0,.descriptorType=VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER,
        .descriptorCount=1,.stageFlags=VK_SHADER_STAGE_FRAGMENT_BIT};
    const VkDescriptorSetLayoutCreateInfo slci={.sType=VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO,
        .bindingCount=1,.pBindings=&slb};
    VkDescriptorSetLayout set_layout;
    assert(vkCreateDescriptorSetLayout(dev,&slci,NULL,&set_layout)==VK_SUCCESS);
    const VkDescriptorPoolSize type={VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER,1};
    const VkDescriptorPoolCreateInfo dpci={.sType=VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO,
        .maxSets=1,.poolSizeCount=1,.pPoolSizes=&type};
    VkDescriptorPool pool_desc;
    assert(vkCreateDescriptorPool(dev,&dpci,NULL,&pool_desc)==VK_SUCCESS);
    const VkDescriptorSetAllocateInfo dsai={.sType=VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO,
        .descriptorPool=pool_desc,.descriptorSetCount=1,.pSetLayouts=&set_layout};
    VkDescriptorSet set;
    assert(vkAllocateDescriptorSets(dev,&dsai,&set)==VK_SUCCESS);
    Target color=make_target(VK_FORMAT_R8G8B8A8_UNORM,VK_SAMPLE_COUNT_1_BIT,VK_IMAGE_TILING_LINEAR,
        VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT,VK_IMAGE_ASPECT_COLOR_BIT,VK_NULL_HANDLE);
    const VkAttachmentDescription attachment={.format=VK_FORMAT_R8G8B8A8_UNORM,.samples=VK_SAMPLE_COUNT_1_BIT,
        .loadOp=VK_ATTACHMENT_LOAD_OP_CLEAR,.storeOp=VK_ATTACHMENT_STORE_OP_STORE,
        .stencilLoadOp=VK_ATTACHMENT_LOAD_OP_DONT_CARE,.stencilStoreOp=VK_ATTACHMENT_STORE_OP_DONT_CARE,
        .initialLayout=VK_IMAGE_LAYOUT_UNDEFINED,.finalLayout=VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL};
    const VkAttachmentReference ref={0,VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL};
    const VkSubpassDescription subpass={.pipelineBindPoint=VK_PIPELINE_BIND_POINT_GRAPHICS,.colorAttachmentCount=1,.pColorAttachments=&ref};
    const VkRenderPassCreateInfo rpci={.sType=VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO,
        .attachmentCount=1,.pAttachments=&attachment,.subpassCount=1,.pSubpasses=&subpass};
    VkRenderPass pass;
    assert(vkCreateRenderPass(dev,&rpci,NULL,&pass)==VK_SUCCESS);
    const VkFramebufferCreateInfo fbci={.sType=VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO,.renderPass=pass,
        .attachmentCount=1,.pAttachments=&color.view,.width=W,.height=H,.layers=1};
    VkFramebuffer fb;
    assert(vkCreateFramebuffer(dev,&fbci,NULL,&fb)==VK_SUCCESS);
    VkPipelineLayout layout;
    const VkPipelineLayoutCreateInfo lc={.sType=VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO,
        .setLayoutCount=1,.pSetLayouts=&set_layout};
    assert(vkCreatePipelineLayout(dev,&lc,NULL,&layout)==VK_SUCCESS);
    VkShaderModule modules[2];
    VkShaderModuleCreateInfo sm={.sType=VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO,.pCode=vert,.codeSize=sizeof(vert)};
    assert(vkCreateShaderModule(dev,&sm,NULL,&modules[0])==VK_SUCCESS);
    sm.pCode=frag; sm.codeSize=sizeof(frag);
    assert(vkCreateShaderModule(dev,&sm,NULL,&modules[1])==VK_SUCCESS);
    VkPipelineShaderStageCreateInfo stages[2]={
        {.sType=VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO,.stage=VK_SHADER_STAGE_VERTEX_BIT,.module=modules[0],.pName="main"},
        {.sType=VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO,.stage=VK_SHADER_STAGE_FRAGMENT_BIT,.module=modules[1],.pName="main"}};
    const float positions[3][4]={{-1,-1,0,0},{3,-1,2,0},{-1,3,0,2}};
    VkBuffer vertex;
    VkBufferCreateInfo vci={.sType=VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO,.size=sizeof(positions),.usage=VK_BUFFER_USAGE_VERTEX_BUFFER_BIT};
    assert(vkCreateBuffer(dev,&vci,NULL,&vertex)==VK_SUCCESS);
    VkMemoryRequirements vr;
    vkGetBufferMemoryRequirements(dev,vertex,&vr);
    VkDeviceMemory vertex_memory=allocate(vr.size);
    assert(vkBindBufferMemory(dev,vertex,vertex_memory,0)==VK_SUCCESS);
    void *positions_memory;
    assert(vkMapMemory(dev,vertex_memory,0,sizeof(positions),0,&positions_memory)==VK_SUCCESS);
    memcpy(positions_memory,positions,sizeof(positions));
    vkUnmapMemory(dev,vertex_memory);
    VkVertexInputBindingDescription binding={0,16,VK_VERTEX_INPUT_RATE_VERTEX};
    const VkVertexInputAttributeDescription attributes[]={{0,0,VK_FORMAT_R32G32_SFLOAT,0},{1,0,VK_FORMAT_R32G32_SFLOAT,8}};
    VkPipelineVertexInputStateCreateInfo vi={.sType=VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO,
        .vertexBindingDescriptionCount=1,.pVertexBindingDescriptions=&binding,
        .vertexAttributeDescriptionCount=2,.pVertexAttributeDescriptions=attributes};
    VkPipelineInputAssemblyStateCreateInfo ia={.sType=VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO,
        .topology=VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST};
    VkViewport viewport={0,0,W,H,0,1};
    VkRect2D scissor={{0,0},{W,H}};
    VkPipelineViewportStateCreateInfo vp={.sType=VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO,
        .viewportCount=1,.pViewports=&viewport,.scissorCount=1,.pScissors=&scissor};
    VkPipelineRasterizationStateCreateInfo rs={.sType=VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO,.lineWidth=1};
    VkPipelineMultisampleStateCreateInfo ms={.sType=VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO,
        .rasterizationSamples=VK_SAMPLE_COUNT_1_BIT};

    const VkPipelineColorBlendAttachmentState blend={.colorWriteMask=15};
    const VkPipelineColorBlendStateCreateInfo cb={.sType=VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO,
        .attachmentCount=1,.pAttachments=&blend};
    VkGraphicsPipelineCreateInfo gp={.sType=VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO,.stageCount=2,.pStages=stages,
        .pVertexInputState=&vi,.pInputAssemblyState=&ia,.pViewportState=&vp,.pRasterizationState=&rs,.pMultisampleState=&ms,
        .pColorBlendState=&cb,.layout=layout,.renderPass=pass,.basePipelineIndex=-1};
    VkPipeline pipe;
    VkResult result=vkCreateGraphicsPipelines(dev,NULL,1,&gp,NULL,&pipe);
    if (result!=VK_SUCCESS) fprintf(stderr,"large sampled pipeline creation: %d\n",result);
    assert(result==VK_SUCCESS);
    enum { GUARD=16, PIXELS=W*H, TOTAL=PIXELS*4+2*GUARD };
    const uint32_t sentinel=0x2a59d7ed;
    const VkBufferCreateInfo bci={.sType=VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO,.size=TOTAL,.usage=VK_BUFFER_USAGE_TRANSFER_DST_BIT};
    VkBuffer readback;
    assert(vkCreateBuffer(dev,&bci,NULL,&readback)==VK_SUCCESS);
    VkMemoryRequirements rr;
    vkGetBufferMemoryRequirements(dev,readback,&rr);
    VkDeviceMemory memory=allocate(rr.size);
    assert(vkBindBufferMemory(dev,readback,memory,0)==VK_SUCCESS);
    void *mapped;
    assert(vkMapMemory(dev,memory,0,TOTAL,0,&mapped)==VK_SUCCESS);
    uint32_t *words=mapped;
    const VkMappedMemoryRange mapping={.sType=VK_STRUCTURE_TYPE_MAPPED_MEMORY_RANGE,.memory=memory,.size=TOTAL};
    const VkClearValue clear={.color.float32={0,0,0,1}};
    const VkRenderPassBeginInfo rpbi={.sType=VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO,.renderPass=pass,
        .framebuffer=fb,.renderArea={{0,0},{W,H}},.clearValueCount=1,.pClearValues=&clear};
    VkImageMemoryBarrier texture_layout={.sType=VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
        .dstAccessMask=VK_ACCESS_TRANSFER_WRITE_BIT,.oldLayout=VK_IMAGE_LAYOUT_UNDEFINED,
        .newLayout=VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,.srcQueueFamilyIndex=VK_QUEUE_FAMILY_IGNORED,
        .dstQueueFamilyIndex=VK_QUEUE_FAMILY_IGNORED,.image=texture.image,.subresourceRange=range};
    for (unsigned trial=0; trial<sizeof(layouts)/sizeof(layouts[0]); ++trial) {
        const VkDescriptorImageInfo ii={sampler,texture.view,layouts[trial]};
        const VkWriteDescriptorSet write={.sType=VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET,.dstSet=set,.descriptorCount=1,
            .descriptorType=VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER,.pImageInfo=&ii};
        vkUpdateDescriptorSets(dev,1,&write,0,NULL);
        for (unsigned i=0; i<TOTAL/4; ++i) words[i]=sentinel;
        assert(vkFlushMappedMemoryRanges(dev,1,&mapping)==VK_SUCCESS);
        begin();
        texture_layout.srcAccessMask=trial?VK_ACCESS_SHADER_READ_BIT:0;
        texture_layout.dstAccessMask=VK_ACCESS_TRANSFER_WRITE_BIT;
        texture_layout.oldLayout=trial?layouts[trial-1]:VK_IMAGE_LAYOUT_UNDEFINED;
        texture_layout.newLayout=VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
        vkCmdPipelineBarrier(cmd,trial?VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT:VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,
            VK_PIPELINE_STAGE_TRANSFER_BIT,0,0,NULL,0,NULL,1,&texture_layout);
        if (trial==1) {
            const VkClearDepthStencilValue depth={.depth=0.625f};
            vkCmdClearDepthStencilImage(cmd,texture.image,VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,&depth,1,&range);
        } else {
            vkCmdCopyBufferToImage(cmd,upload,texture.image,VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,1,&image_copy);
        }
        texture_layout.srcAccessMask=VK_ACCESS_TRANSFER_WRITE_BIT;
        texture_layout.dstAccessMask=VK_ACCESS_SHADER_READ_BIT;
        texture_layout.oldLayout=VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
        texture_layout.newLayout=layouts[trial];
        vkCmdPipelineBarrier(cmd,VK_PIPELINE_STAGE_TRANSFER_BIT,VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT,
            0,0,NULL,0,NULL,1,&texture_layout);
        if (!ordered) {
            puts("submitting depth write separately");
            finish();
            begin();
        }
        vkCmdBeginRenderPass(cmd,&rpbi,VK_SUBPASS_CONTENTS_INLINE);
        vkCmdBindPipeline(cmd,VK_PIPELINE_BIND_POINT_GRAPHICS,pipe);
        const VkDeviceSize offset=0;
        vkCmdBindVertexBuffers(cmd,0,1,&vertex,&offset);
        vkCmdBindDescriptorSets(cmd,VK_PIPELINE_BIND_POINT_GRAPHICS,layout,0,1,&set,0,NULL);
        vkCmdDraw(cmd,3,1,0,0);
        vkCmdEndRenderPass(cmd);
        const VkImageMemoryBarrier read={.sType=VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
            .srcAccessMask=VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT,.dstAccessMask=VK_ACCESS_TRANSFER_READ_BIT,
            .oldLayout=VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,.newLayout=VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
            .srcQueueFamilyIndex=VK_QUEUE_FAMILY_IGNORED,.dstQueueFamilyIndex=VK_QUEUE_FAMILY_IGNORED,
            .image=color.image,.subresourceRange={VK_IMAGE_ASPECT_COLOR_BIT,0,1,0,1}};
        vkCmdPipelineBarrier(cmd,VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,VK_PIPELINE_STAGE_TRANSFER_BIT,
            0,0,NULL,0,NULL,1,&read);
        const VkBufferImageCopy copy={.bufferOffset=GUARD,.imageSubresource={VK_IMAGE_ASPECT_COLOR_BIT,0,0,1},
            .imageExtent={W,H,1}};
        vkCmdCopyImageToBuffer(cmd,color.image,VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,readback,1,&copy);
        finish();
        assert(vkInvalidateMappedMemoryRanges(dev,1,&mapping)==VK_SUCCESS);
        for (unsigned i=0; i<TOTAL/4; ++i) {
            if (i<GUARD/4 || i>=GUARD/4+PIXELS) {
                assert(words[i]==sentinel);
                continue;
            }
            const unsigned index=i-GUARD/4;
            const unsigned x=index%W, y=index/W;
            const uint32_t expected=0xff000000|(trial==1?159:depth_code(x,y)>>8);
            if (words[i]!=expected) {
                fprintf(stderr,"layout %d: (%u,%u) got %08x expected %08x\n",
                    layouts[trial],x,y,words[i],expected);
                return 1;
            }
        }
        printf("PROOF layout %d passed %d D16 samples and %d guards\n", layouts[trial], PIXELS, GUARD/2);
    }
    vkDestroySampler(dev,sampler,NULL);
    vkDestroyImageView(dev,texture.view,NULL);

    vkUnmapMemory(dev,memory);
    vkDestroyBuffer(dev,readback,NULL);
    vkFreeMemory(dev,memory,NULL);
    vkDestroyPipeline(dev,pipe,NULL);
    for (unsigned j=0;j<2;++j) {
        vkDestroyShaderModule(dev,modules[j],NULL);
    }
    vkDestroyPipelineLayout(dev,layout,NULL);
    vkDestroyDescriptorPool(dev,pool_desc,NULL);
    vkDestroyDescriptorSetLayout(dev,set_layout,NULL);
    vkDestroyBuffer(dev,upload,NULL);
    vkFreeMemory(dev,upload_mem,NULL);
    vkDestroyImage(dev,texture.image,NULL);
    vkFreeMemory(dev,texture.memory,NULL);
    vkDestroyBuffer(dev,vertex,NULL);
    vkFreeMemory(dev,vertex_memory,NULL);
    vkDestroyFramebuffer(dev,fb,NULL);
    vkDestroyRenderPass(dev,pass,NULL);
    vkDestroyImageView(dev,color.view,NULL);
    vkDestroyImage(dev,color.image,NULL);
    vkFreeMemory(dev,color.memory,NULL);
    vkDestroyFence(dev,fence,NULL);
    vkDestroyCommandPool(dev,pool,NULL);
    vkDestroyDevice(dev,NULL);
    vkDestroyInstance(inst,NULL);
    return 0;
}
