# Pi 4 core UINT32 index limit

The signed returning fixture ran on the physical Pi 4 under build 531.
Its device reported limit 16,777,215 and fullDrawIndexUint32 was disabled.
The UINT32 strip contained the last legal index, 0x00FFFFFF, a signed base
vertex, and the separate 0xFFFFFFFF primitive restart token. A UINT16
strip served as the control. The rendered red and green pixels, guard
words and both native index packet checks passed. V3D counted one bin and
one render job with zero MMU and bin-memory faults.

The fixture first submitted an index of 0x01000000 while the biased
address still fit the vertex buffer. The queue rejected the raw index
before a hardware job or fence signal. Restoring the valid index let the
same recorded buffer and fence complete.

Payload length 1,569,760 bytes, SHA-256
418be793adf0c52983387bf7269ce9b145eeb2d95bf7157e522fa7b86fd27216.
[Raw report](index-limit.bin).

The pinned upstream device-properties case no longer reports
maxDrawIndexedIndexValue. Its limit diagnostics fell from 56 to 55.
The case remains failing on the remaining properties. The signed
transport payload SHA-256 was
e7c325e91ef44b18782c19196577e94d8e9e0dd354b31cc9ba2c9fef34c595f8.
[Device-properties QPA](device-properties.qpa.gz).
