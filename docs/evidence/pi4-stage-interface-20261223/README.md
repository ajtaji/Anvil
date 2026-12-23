# Vertex to fragment interface on Raspberry Pi 4

Until this change every fragment input was interpolated as if W were the
same over the whole primitive. A shader that supplies its own W, as
anything drawn in perspective does, got wrong values: measured with W
from 1 to 3 across 64 pixels, the middle of a 0 to 255 ramp read 129
where 65 is right. Inputs were also fetched in the order the shader read
them, while the hardware hands them over in the order of their
Locations, so a shader that read its second input first got the two
exchanged.

[vulkanStageInterfaceProof](../../../RaspberryPi4/Examples/Diagnostics/vulkanStageInterfaceProof.pi4)
ran on the physical board from RAM. It compares every pixel with the
interpolation formula of the specification, W running from 1 to 3:

- smooth, NoPerspective and Flat inputs, alone and together. A flat
  input has the value of the first vertex
- outputs of one, two, three and four components, up to sixteen in all
- outputs the fragment shader does not read, and Locations left out
- inputs read in another order than that of their Locations

No pixel was off by more than 0.56 of 255. [Result](physical-stage-interface.txt)

Signed build 586 on the board contains this:
[verification](build-586-verification.txt),
[memory map](build-586-map.txt).

The checker refused deliberately wrong expectations. Integer inputs and
outputs between the stages are not supported yet. The upstream CTS was
not run for this change.
