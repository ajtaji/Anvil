# Pi 4 Vulkan 1.0 query baseline on build 552

Physical capture 118 ran the pinned 190-case query subset with Vulkan CTS
1.0.2.6. Of 190 cases, 139 passed and 51 failed. The failures were
[50 format-property cases](failed-format-cases.txt) and the device-properties
case, which recorded [52 failed limit checks](failed-device-limits.txt).
The previous run of this subset had the same totals. The
[complete CTS log](results.qpa.gz) is retained.

Against the pinned Vulkan-Headers v1.4.350 registry, the dispatch inventory
classified 136 of 137 core entry points as declared callable and classified
vkQueueBindSparse as deterministic unsupported. The dispatch gate passed
295 model and lookup checks. The static AArch64 declaration inventory passed
37 checks and classified 155 of 281 named ABI rows as existing, 124 as
missing and two as unrepresentable. The declaration and query inventories
cover distinct parts of the Vulkan 1.0 qualification.
