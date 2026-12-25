# Khronos tests on a board without an operating system

The Khronos conformance tests are a large C++ program. It runs on a computer, and its Vulkan calls are made on the board:

    deqp-vk  ->  libvulkan_remote.so  --- datagrams --->  vulkanRemote.pi4  ->  Anvil's Vulkan driver

- `vulkan_remote.cpp` is a Vulkan driver for the test program. `vulkan_remote_gen.py` writes its larger part, which packs
  structures and calls, from the Vulkan registry and the names the driver knows (`vk_dispatch.pbi`).
- `RaspberryPi4/Examples/Diagnostics/vulkanRemote.pi4` runs on the board. It asks `vkGetInstanceProcAddr` for every
  function and calls it as a C program does, with whatever is left in the unused half of a register.
- `run_khronos.py` runs lists of cases, writes down each verdict and goes on after a crash.
- Private data is read ahead: the client asks for an object's next slots in the same message, each with a call of its own on
  the board, and forgets them at any other call. One case of `api.object_management.private_data` makes 470,000 calls.
- Mapped memory has a copy on the computer. What the program changed goes over byte for byte: as stretches, or, where the
  changes have many small gaps, as a whole page with a bit for each byte. What the device may have written comes back after
  a wait. The memory of images in optimal tiling does not: no program can read their texels out of it.
- The server notes what it is at in its report (words 5, 9 and 10), which is still there after the watchdog has started the
  board again. A message it cannot carry out is answered with the reason.
- `vulkan_remote_ctl.py` says hello or goodbye to the board.

When the library ends with "the board is silent", nothing came for 25 seconds. A server at long work of its own says once a
second that it goes on, so it is the network, a call that does not come back, or a board that has started anew.
- `vulkan_remote_here.cpp` does the board's part on the computer with a driver of its own, such as Mesa's lavapipe. What
  passes that way and fails on the board is the board's fault. 1,379 of 5,052 cases taken from everywhere passed so, the
  others are for features that Vulkan 1.3 does not require, and none failed.

Build on Linux, with the Vulkan headers and the registry `vk.xml`:

    python3 vulkan_remote_gen.py vk.xml ../../Anvil/Graphics/Vulkan/vk_dispatch.pbi vulkan_remote_gen.inc
    g++ -O2 -std=c++17 -shared -fPIC -I. vulkan_remote.cpp -o libvulkan_remote.so
    cmake -GNinja -DCMAKE_BUILD_TYPE=Release -DDEQP_TARGET=vulkan_headless ../VK-GL-CTS && ninja deqp-vk

Run:

    python3 run_khronos.py --deqp DIR_OF_deqp-vk --library /path/libvulkan_remote.so --host ADDRESS --out results \
      --all VK-GL-CTS/external/vulkancts/mustpass/main/vk-default --server 'COMMAND THAT STARTS vulkanRemote ON THE BOARD' \
      'dEQP-VK.api.*'

| variable | |
| --- | --- |
| `AVKR_HOST` | the board's address |
| `AVKR_STRICT=1` | every call waits for its answer. Without it, calls that hardly ever fail go with the next one that has an answer, and the program ends with exit code 87 if one fails after all |
| `AVKR_CLEAN=1` | the unused half of a register is zero |
| `AVKR_LOUD=1`, `AVKR_TRACE=1` | what the driver says, every call by name |
| `AVKR_PLAIN=1` | Vulkan 1.3 without extensions, for a driver that has more than the library passes on |
| `AVKR_WINDOW` | datagrams on the way at a time; 6 for a board that keeps 8 |
