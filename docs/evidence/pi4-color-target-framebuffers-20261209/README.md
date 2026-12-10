# Pi 4 Vulkan render-pass and framebuffer color targets

The signed [physical object probe](framebuffer-results.txt) created four normalized RGBA8 color attachments and their four resolves using permuted indices and mixed R/B channel orders. It successfully created a framebuffer with all eight views, rejected a wrong sample count and a stale view, and checked that the unsupported recording returned before a GPU job. It also created a two-color single-sample pass and rejected duplicate resolve indices and invalid resolve descriptions.

The stock four-color CTS case passed the previous render-pass creation failure and reached the host transport's [pipeline layout restriction](upstream-results.txt). That case still has no completed result. The [single-color resolve regression](single-target-results.txt) passed all six modes after the framebuffer changes, with ten bin and ten render completions. These tests used returning payloads on monitor build 547.
