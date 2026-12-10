# Pi 4 saved Wi-Fi selection

The signed build 541, boot-medium readback, and live monitor matched
SHA-256 93672ef844f9624bcf6869a7a7a747d900652a674d0ada67d63f4b9088b145ee (7,266,112 bytes).

| Command or event | Observed behavior |
| --- | --- |
| Unknown saved name | Refused the request |
| Saved hotspot outside the scan | Preserved the working association and preference |
| Monitor reset | Rejoined the saved preference |
| `wifi drop` | Recovered the preferred network and advanced the recovery counter |
| Saved profiles | All five entries matched before and after |
| Signed SSID lease diagnostic | Returned x0 = 0 on the Pi |

The Pi saw the alternate 5 GHz access point in its scan. Build 541 and the
build 529 control both failed to establish a usable link there. The saved
hotspot was outside the Pi's scan results.

The signed diagnostic ran the production SSID transition procedure with a
recording DHCP interface. It verified the initial and same-SSID paths
preserved DHCP state, and that both an equal-length SSID change and a shorter
SSID change canceled the old Wi-Fi lease. Its SHA-256 was
e02beff526969d7ceadfc26b895ed76e28067ad563ce98c1b5e9aa227e757c54.
The transcript uses labels in place of the private SSIDs and addresses.
