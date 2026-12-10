# Pi 4 fractional viewport geometry

The physical Pi 4 ran signed static and dynamic indexed fixtures with a
fractional viewport at (-135.375, -135.25) and extent 255.5 by 255.5.
Both tests matched the edge and background pixels, V3D viewport centre
and clipper scale, and the scale values delivered to both shaders.
They reported seven fractional bits and viewport bounds from -8192 to
8191. The hardware draws ran under monitor build 533.

The pinned upstream device-properties case no longer reports viewport
bounds diagnostics. It still reports 52 limit failures, down from 55.

- [Static physical readback](static.bin), 1,565,956 bytes, SHA-256
  b594c4ad2d1bbb5e4b301cf95764832e72042ab365cd73de9fad0013a84eaedc.
- [Dynamic indexed readback](dynamic.bin), 1,571,732 bytes, SHA-256
  c42e38ee0bc0410252d55659de1276707bbad71a3df7281e2585b6354a8ed5fc.
- [Device-properties CTS QPA](device-properties.qpa.gz), signed query
  endpoint SHA-256
  f3d7c3e83ce91e7e2ee7407b4fd5d7793f543341a98c14cc83558e124840b66d.
