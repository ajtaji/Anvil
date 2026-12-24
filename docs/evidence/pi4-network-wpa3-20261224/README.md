# The network of the Raspberry Pi 4 made fast, and WPA3, 2026-12-24

Measured on the board with `RaspberryPi4/Examples/Diagnostics/netSpeed.pi4` and `tools/net_speed.py`: datagrams of 1,248
bytes, 3,000 for each line, the same access point.

| | build 589 | build 590 |
| --- | --- | --- |
| band | 2.4 GHz, 20 MHz | 5 GHz, 80 MHz |
| login | WPA2 | WPA3 (SAE), protected management frames required |
| from the board | 2.15 MB/s | 5 to 12 MB/s, by the air |
| to the board | 5.1 to 5.7 MB/s | 4 to 9.7 MB/s, by the air |
| round trip | 2.8 ms | 1.7 to 1.9 ms |
| a round of the network service | 47 to 103 us | 17 to 19 us |
| rounds for a datagram sent | 8.4 | 0 to 1 |

The board hears the 5 GHz access point at -73 dBm, and the computer at the other end uses the same channel, so a rate is
that of the moment: seven runs in a row are in `speed-after.txt`. Nearly all of them lost nothing.

What was slow, as measured:

- A round of the service sent one datagram of one socket. Now it sends all that wait, for as long as the link takes them.
- 98.5 % of the reads of the radio found nothing (159,288 of 161,695). The radio's interrupt line now says when to read.
  Of 22,720 frames not one came without it; every 10 ms of quiet the radio is asked all the same.
- Every round, and every TCP segment, moved some sixty values of each of sixteen connections to look at two of them.
- Every datagram was copied four or five times, a byte at a time.
- The radio's bus ran at 25 MHz; it runs at 41.7 MHz, High Speed, which the card says it can.
- The board joined 2.4 GHz first, because its 5 GHz access point wants WPA3 and the driver knew only WPA2.

`tests.txt` has the ten proofs that ran on the board, on build 590. Their judges are independent: the SAE of
`tools/gen_sae_vectors.py` reproduces the example of IEEE 802.11-2020 Annex J.10, the access point of
`tools/wpa_exchange_model.py` the values of RFC 4493 and RFC 3394. `speed-before.txt`, `speed-after.txt`,
`build-590-verification.txt` and `build-590-map.txt` are the rest.

A link that was dropped on purpose came back by itself after 9 s, on 5 GHz with WPA3. Not done: hash-to-element for SAE,
which an access point may demand; the comparison of message 3's RSN element with the beacon's; WPA3 on the Pi 3, which
leaves out networks that offer nothing else.

The five older gates of the Wi-Fi driver, which otherwise run on the A64 model, ran on the board a few hours later. As
they were, `cyw43_f2_fifo`, `cyw43_rx_glom` and `cyw43_rx_glom_transport` pass. `cyw43_rx_readiness` (119 checks) and
`wifi_recovery` (124) were brought up to the new driver and pass; the first showed that a frame found while the card's
interrupt was quiet ended the burst after one frame, which is put right in the driver after build 590.
