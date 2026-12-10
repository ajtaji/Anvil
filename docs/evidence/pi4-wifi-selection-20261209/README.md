# Raspberry Pi 4 named Wi-Fi selection

Use `wifi scan` to list saved networks in range and `wifi join <name>`
to switch to an exact saved SSID for this connection. Names can contain
spaces. `wifi ip` reports the network and DHCP address after the switch.

On physical build 529, the console rejected an unknown name while
retaining its active association. Two visible saved networks were
selected by name in succession, from 2.4 GHz to 5 GHz and back. The Pi
reported the requested SSID and reached its prompt on each connection.
All five saved entries were still present after the test.

The signed 7,258,144-byte image matched SHA-256
81c94fb893be7dc0a1e9eedf5b9c3ec9b9dde4e68beefe31b5a802444914af9f
on the boot card and in running memory. The map still reports the
firmware tree at 2EFF1000..2EFFFFFF and RAM staging at 00900000.

[Card readback](card-readback.txt), [running hash](running-hash.txt)
and [physical memory map](memory-map.txt).
