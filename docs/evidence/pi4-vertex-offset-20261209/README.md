# Pi 4 vertex attribute offsets and binding strides

The physical Pi ran two signed returning payloads under monitor build 529.

- The offset fixture queried 2,047 bytes for the maximum attribute
  offset and 2,048 bytes for the maximum binding stride. Both instances
  fetched packed RGBA8 colors across their stride boundaries. The second
  color ended at the last byte of the buffer. Red, green, background
  pixels, guards and native draw checks passed. A zero-work indirect draw
  with one byte left in its bound input was skipped, leaving one GPU draw.
  [Offset readback](attribute-offset.bin).
- The robust fixture used a binding with one complete instance record.
  Red survived on the first instance and the out-of-range instance read
  zero. Guard and GPU fault counters remained zero.
  [Robust binding readback](robust-binding.bin).

The offset payload was 1,576,120 bytes, SHA-256
6d74c9142e2903636e9302d89f86d2fc5e3321b730b8cac822583ff286af6003.
The robust payload was 1,558,856 bytes, SHA-256
ce2e2581a933aae49d3e1140329e8031799aa32d01e5c533089d91eebc59881c.

The pinned upstream device-properties case reached the physical Pi and
reported both limits at their core minima. The case still reports 56 other
limit failures, down from 58. Signed query PMF SHA-256
c2ea98730b270860b6829d252621612274a5ff8bc71869afc221eeb4c0a6f54a.
[Device-properties QPA](device-properties.qpa.gz).
