# Monitors 592 and 593 on the Raspberry Pi 4

Physical Raspberry Pi 4 with the DSI panel, booting from a USB stick, December 24, 2026.

| | 592 | 593 |
| --- | --- | --- |
| stamp | 20261224 195500 | 20261224 200951 |
| size | 6,800,928 bytes | 6,844,064 bytes |
| SHA-256 | `cc4c7984cf01c0f8ffcde695e6adfe6eb52e61c77678fdabb487afe056c92a21` | `bc6db427a544575b0b95fdcf4a25c11e8e9ba4cd2ba45414ac237f26f09add41` |
| checked at | the staged image, the file read back from the boot stick | the same |

Both are signed. The boot stick keeps the monitor before the running one as its one backup.

## What a restart takes, from the monitor's first moment

| | 591 | 592 | 593 |
| --- | --- | --- | --- |
| the panel is lit | 2.6 s | 0.75 s | 0.75 s |
| the anvil and the boot log are on it | 3.8 s | 1.0 s | 1.0 s |
| PCI Express is up | | 12.0 s | 1.6 s |
| settings read, saved font loaded | 17.3 s | 15.3 s | 4.6 s |
| the prompt, with Wi-Fi joined | 23 to 25 s | 23.0 s | 12.4 s |

The Pi's own firmware needs about seven seconds from the restart to the monitor. In that time only the green LED can
show anything.

- 592 switches the caches on in its first moments instead of behind the panel's first surface.
- 592 also blinks the green LED while the boot moves on, and records every step of more than a quarter second.
  That record named the cause of the long wait: 10.8 seconds in "PCI Express: probe".
- 593 asks the bridge's reset register first. It stands at 3, the bridge and its device held in reset, and the
  status register inside a block that is held in reset answers only after those 10.8 seconds.

`boot-593-cold.txt` is what `screen timing` said on 593 after the restart.
