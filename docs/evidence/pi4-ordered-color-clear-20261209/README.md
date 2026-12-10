# Pi 4 ordered transfer color clear and render pass

The Pi 4 executes transfer color clears and a render pass in command
buffer order. Admission validates the render pass before the first
operation can write. Backend completion and the queue cursor preserve
the ordering through the transfer-to-attachment and attachment-to-transfer
dependencies.

The physical pixel probe covered a render pass with attachment LOAD after
a red transfer clear, a cyan transfer clear after a draw that wrote
D16 depth, and a draw refused during validation. It checked all 256
color pixels in each case. The two valid submissions also checked all
256 D16 cells. The refused submission left the blue sentinel intact,
left its fence unsignalled, and allowed a separate readback to complete.

The stock CTS 1.1.3.0 inverted-depth tests passed at widths 0.3 and 1.0
on the physical Pi 4, with four bin and four render completions across
the two cases. The stock equal-endpoint case selects a shader that
supplies clip-space Z and still returns `VK_ERROR_FEATURE_NOT_PRESENT`
before the color clear. The saved QPA includes all three results.

The signed monitor booted as build 544. The boot-card readback and the
running image both matched SHA-256 `cd87af79ab25ec31729d83437836bf93c299ef621ecd31a275ff0ee057edac27`.
Its live map reserves the firmware device tree at `2EFF1000..2EFFFFFF`
and gives `00900000` as the RAM staging base.
