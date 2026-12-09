# Physical Pi 4 build 525

On December 9 the monitor booted build 525 from its boot card. The boot
file readback and executing 7,253,616 bytes both matched SHA-256
`1dd534985f026defd4eee9a14d3a77271ee00b6aea9818c62b73fb7752759828`.
The monitor occupies `00200000..008EAE6F`. Its map still reports the
firmware device tree at `2EFF1000..2EFFFFFF` and staging at `00900000`.

After reboot, capture 69 repeated the signed static and atomic
storage-buffer tests. The attached report records 56 words checked
for static stores and the four expected atomic counter values. The
upstream render-pass endpoint passed all nine draws, with nine fence
waits, nine readbacks and 18 native bin and render completions each.
