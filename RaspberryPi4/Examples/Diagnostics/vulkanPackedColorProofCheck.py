"""Judge the stored bytes of vulkanPackedColorProof.pi4 with the wide proof's checker."""
import vulkanWideColorProofCheck as wide

wide.FORMATS = wide.PACKED_FORMATS

if __name__ == "__main__":
    wide.main("Pi 4 Vulkan packed color formats PASS")
