# Provenance inventory

Status: **desk review, 2026-09-10, updated the same day by the confirmation
below.** This document records engineering evidence: where each fact in this
tree came from and how a reader checks it. It is not a legal determination, it
does not relicense anything, and it removes no attribution and no citation.

**The 2026-09-10 confirmation applies to the driver tree reviewed on that
date.** The Pi 3 and Pi 4 firmware stubs added later are explicitly identified
as licensed adaptations of Raspberry Pi's armstub8 source; their BSD-3-Clause
notices and license text are retained. The inventory uses
`licensed-adaptation` for those two files and `consulted` for independent
implementations based on reading. See [The 2026-09-10 confirmation, and what
it means](#the-2026-09-10-confirmation-and-what-it-means).

Companion records:

- `docs/PUBLICATION_REVIEW.md` â€” the publication boundary and what is still owed.
- `docs/THIRD_PARTY_NOTICES.md` â€” the references consulted, acknowledged.
- `PROVENANCE.json` â€” the same inventory in machine-readable form, under
  `third_party`.
- `tools/provenance_inventory_check.py` â€” the gate that keeps the two agreeing.

## Source inventory coverage, 26 October 2026

The citation checker now includes every compiler source form covered by the
architecture review: `.pbi`, `.pi4`, `.pi3`, `.unoq`, `.rockpi4c`, and `.pb`,
plus assembly and intrinsic descriptions. Pi 3 and Rock Pi programs must not
escape publication review because of their filename extension. The focused
`tools/provenance_source_scope_selftest.py` plants unlisted citations in all
eight forms, checks correctly inventoried references and a stale Pi 3 row,
and verifies that missing Git inventories refuse without enumerating files.

Tracked and untracked file lists both require Git. An inventory failure stops
the review; the checker no longer substitutes a recursive filesystem listing.
This strengthens coverage without changing citation patterns, classifications,
acknowledgments or licensed-adaptation requirements. The expanded review still
refuses outstanding inventory omissions; it does not grant publication clearance.

The boot composition's BearSSL multihash mention is recorded as `reference-only`:
it is a name in the include rationale, with the crypto implementations inventoried
separately. Its original citation, acknowledgment and retained license are unchanged.

## What was inventoried, and how

### EL3 additions (2026-09-11)

`RaspberryPi4/Lib/interrupts.pi4` is independently implemented against the
GICv2 register contract. Arm IHI 0048B supplies the register roles, interrupt
ID rules, group semantics and acknowledge/end-of-interrupt requirements.
[Arm DDI 0471B, section 3.6.1](https://documentation-service.arm.com/static/5e8f15e27100066a414f7424)
supplies the GIC-400 CPU-interface identification fields. The pinned
[Raspberry Pi firmware stub](https://github.com/raspberrypi/tools/blob/439b6198a9b340de5998dd14a26a0d9d38a6bcac/armstubs/armstub8.S)
supplies the inherited secure-view controller values used for compatibility.
These entries are `hardware-facts`; no third-party driver body was imported.

`Anvil/Kernel/exceptions.pbi` records AArch64 architectural facts under
`vendor-spec`: exception-vector layout, exception-level register banks and
exception return state. These premises were inherited from the project's
existing exception, stub and multicore implementation and checked against its
instruction model; the new implementation session did not directly consult
an Arm manual. A subsequent architectural review directly checked Arm
102412_0103_02, Cortex-A72 TRM 100095_0003_06 and DDI0595 ID092421; the exact
official URLs, pages and verified properties are recorded in
[the EL3 startup review](EL3_STARTUP_REVIEW.md). This is post-implementation
verification, not imported handler code or silicon proof. Its primary-only
frame ownership, callback policy and
bounded failure reporting are Anvil implementation choices, not an imported
exception-handler implementation.

The counts below remain the explicitly dated historical snapshot, not a
claim that the new files existed in that inventory.

Every Git-tracked `.pi4`, `.pbi`, `.unoq`, `.asm` and `.def` file in this
repository: **218 source files, 207,715 lines** at local `main` `baddc30`.
Other lanes commit to this tree continuously â€” that count rose by five while
this document was being written â€” so treat every figure here as a snapshot and
`tools/provenance_inventory_check.py` as the authority. It recomputes all of
them and fails if a new file has brought in a citation nobody listed. Each file
was scanned for
citations of a third-party project, an upstream filename, a revision, a
specification or a copyright notice, using the citation patterns recorded in
`PROVENANCE.json` under `third_party.sources.*.citation_pattern`. Every match
was then read in context and classified by hand. The scan is repeated on every
run of the check script, so a citation added later cannot go unlisted.

**In the 2026-09-10 snapshot, 143 of 218 files carried at least one citation
and 75 carried none.** The 311 resulting file/source pairs were classified as:

| Class | Pairs | What it means |
| --- | ---: | --- |
| `hardware-facts` | 199 | Register offsets, bit positions, magic values, timings, required orderings â€” read from a datasheet, a manual, a device tree, or a vendor header that is a table of definitions. Facts about a chip, not expression. |
| `protocol-facts` | 39 | Wire formats and constants from a published specification (RFC, IEEE 802.11/802.3, USB-IF HID/HUT, FIPS, SP 800). |
| `interface-facts` | 18 | Command names, argument grammar and documented defaults modelled on U-Boot's console so an operator's transcript transfers. The implementations are original. |
| `consulted` | 41 | Hardware or protocol behaviour learned by reading a third-party implementation, then implemented independently. The citation records where the fact can be checked; no code was taken. |
| `reference-only` | 14 | Cited as corroboration or as a candidate basis; no material taken. |

Those 41 were 40 `derived` and 1 `verbatim` before the 2026-09-10 confirmation.
The counts are otherwise unchanged, because reclassifying is not rewriting: the
same files cite the same sources at the same lines.

The remaining 75 files, and every procedure in the 143 that carries no citation,
are **original**. `--list-original` prints them.

### The line this inventory draws

A register offset is a fact about silicon. Anyone who reads the same document
writes the same number, and `#GENET_SYS_PORT_CTRL = $0004` is the only correct
answer. Those citations exist so a reader can check the number, not because
anything was taken.

A *sequence* is a fact about silicon too, and a more expensive one to establish.
"Set RBUF flush bit 1, wait 10 us, clear it, wait 10 us, write zero, wait 10 us,
then UMAC_CMD = 0, then SW_RESET | LCL_LOOP_EN for 2 us" is what this part needs
in order to come up, asymmetries and all â€” and for a block whose vendor document
does not describe it, a working driver is where that behaviour is written down.
Reading one to learn what the hardware requires is what the `consulted` class
records, and it is why the citation is kept: it is the only way a later reader
can check that the sequence is right.

The sections below say, per file, what was read and how much of the behaviour
came from reading it rather than from a datasheet. That gradient is worth
keeping â€” it tells the next person which facts are corroborated twice and which
rest on a single source â€” even though it no longer feeds a licensing decision.

## The project's intended license â€” recorded, not inferred

**MIT, `Copyright (c) 2026 PureMetal Labs`.** It is stated in four places that
agree: the root `LICENSE`, `README.md` under "License", `docs/LICENSING.md`
("Unless a file or subtree carries a different noticeâ€¦"), and the development
record, where MIT was selected for original Anvil source.
There is no ambiguity to resolve on that point.

## Consulted references and licensed adaptations, file by file

Line numbers are from the current working tree at local `main` `9e0e55e` and
will drift; the procedure names will not.

> **A note on the vocabulary in some file headers, before anything below is
> misread.** Several of these files say "transcribed", "ported from", "copied"
> or "THE PRIMARY SOURCE". That is bring-up vocabulary: it is how someone
> describes working with a reference open beside them, and it was written to
> stop a later reader from "tidying away" a sequence the hardware actually
> needs. The 2026-09-10 confirmation applies to the then-reviewed driver
> tree; the two armstub files are later licensed adaptations with notices
> retained. The headers are left
> exactly as their authors wrote them â€” rewording a source comment is not this
> lane's to do â€” and they are quoted below because they are the record of which
> reference answered which question.

### `RaspberryPi4/Lib/genet.pi4` â€” U-Boot, read for GENET bring-up â€” **primary reference**

The file names U-Boot v2025.01 `drivers/net/bcmgenet.c` as **"THE PRIMARY
SOURCE"** and cites it as `[U:line]` throughout. It is the most heavily consulted
reference in the tree, and the file's own comments are the record of it.

| Anvil procedure | Upstream | What was read there |
| --- | --- | --- |
| `GenetInterfaceSet` | `bcmgenet_interface_set`, `[U:605-620]` | The one branch this board can take. |
| `GenetUmacReset` | `[U:199-234]` | The whole reset order, including the RBUF flush's three writes and three delays and the `SW_RESET \| LCL_LOOP_EN` loopback step, which the header explains must not be "tidied away". |
| `GenetWriteHwAddr` | `bcmgenet_gmac_write_hwaddr`, `[U:236]` | The register pair and byte order. |
| `GenetDisableDma` / `GenetEnableDma` | `[U:252-260]`, `[U:262-269]` | Both, and the file says of the enable path: *"NOTE THE ASYMMETRY, IT IS IN THE DRIVER AND IT IS COPIED."* |
| `GenetRxRingInit` / `GenetRxDescsInit` / `GenetTxRingInit` | `[U:397-439]` | Ring setup; the driver's own comment about `RDMA_PROD_INDEX` is quoted. `GenetRxRingInit`'s header says *"THE ONE THING IN HERE THAT IS NOT A TRANSCRIPTIONâ€¦"*. |
| `GenetSend` | `bcmgenet_gmac_eth_send`, `[U:271-314]` | The descriptor write order, the `len_stat` composition, the producer-index arming. One deliberate departure: a real deadline replaces U-Boot's bare `tries = 100`. |
| `GenetRecv` | `[U:340-370]` | Consumer-index walk, cache invalidation points. |
| `GenetAdjustLink` | `[U:461-468]` | The `ID_MODE_DIS` choice, which the file records as following U-Boot where Linux differs. |

Everything in the `#GENET_*` constant block is `hardware-facts`, each line
citing `[U:n]` and `[L:n]` â€” two independent readings of the same register map.
Linux `bcmgenet.h`, `bcmmii.c` and `brcmphy.h` are cited as a second witness and
for the half-duplex refusal that is deliberately **not** enabled.

### `RaspberryPi4/Lib/mmu.pi4` â€” U-Boot, read for cache maintenance â€” **narrow**

`MmuFlushDCacheAll()` (â‰ˆ:2195) and `MmuInvalidateDCacheAll()` (â‰ˆ:1833) carry a
header that begins **"PORTED FROM U-Boot's `__asm_flush_dcache_all` /
`__asm_dcache_all` / `__asm_dcache_level` (`arch/arm/cpu/armv8/cache.S`)"**.
That file's header is GPL-2.0+, Copyright 2013 David Feng, and describes its own
Arm sample-code basis.

Two things narrow it and one widens it:

- The set/way walk is the canonical ARMv8 algorithm and the operand layout for
  `DC CISW` is in the Arm ARM. Much of what is "ported" is the architecture.
- It is two procedures, not a file. Everything else in `mmu.pi4` â€” the TCR
  fields, MAIR encoding, descriptor layout, SCTLR bits â€” is `hardware-facts`
  from `armv8_mmu.h`, `arm_system.h` and the Linux `sysreg.h` encodings.
- Widening it: the file also adopts `cache_v8.c`'s **ordering** rule
  (`dcache_disable` clears `C|M` before flushing) and says so. That ordering
  is a requirement learned from a working implementation rather than read off
  a manual page, which is exactly why the citation is kept beside it.

**Inventory-accuracy note:** the header still says
`cache.S` "is NOT in this tree, so the algorithm below is the canonical one".
`cache.S` was fetched on 2026-08-29 and is now a reference file. The comment is
stale. It is left exactly as it stands â€” correcting a source header is not this
lane's to do â€” and is recorded here so the next reader is not misled.

### `RaspberryPi4/Lib/v3d.pi4` â€” Mesa and Linux, read for V3D â€” **the deepest reading in the tree**

The file states plainly that the BCM2711 manual contains exactly one fact about
V3D and that **"everything below is transcribed from four sources"**. Those four
split cleanly by license:

- **Mesa 24.3.4 (MIT)** â€” the control-list packet layouts (`v3d_packet.xml`),
  the QPU field/opcode tables, the TFU and tiling descriptions, and the
  register-write order of `v3dx_simulator.c`'s job submission. Packet bit
  layouts are hardware description; the job-submission *order* and the
  render-list construction in `V3dRclBuild`, `V3dRenderBegin`,
  `V3dClStoreTileBufferGeneral`, `V3dShaderRecordBegin`, `V3dAttrRecord`,
  `V3dClMulticoreSupertileCfg` and `V3dCsdBegin` were written to the order Mesa
  shows the hardware requires. **Acknowledged in `docs/THIRD_PARTY_NOTICES.md`;
  nothing owed.**
- **Linux v6.12 (GPL-2.0+)** â€” `v3d_regs.h` is a table of definitions and is
  `hardware-facts`. Two things are not: `V3dInvalidateCaches()` is described as
  **"transcribed from `v3d_gem.c:20-35` and `:225-240`"**, and the power/reset/
  ASB-bridge sequence follows `drivers/pmdomain/bcm/bcm2835-power.c`
  (`:100-227`, cited per constant and per step). Both files are GPL-2.0+.
- **`bcm2711.dtsi`** â€” block bases. `hardware-facts`.
- **py-videocore6** â€” an independent witness that the block bases are what a
  working userspace driver maps. No expression taken. Recorded anyway, because
  that project is **GPL-2.0-or-later** and a reader must not mistake the
  citation for a permissive one.

`Anvil/Graphics/V3D42/qpu_encode.pbi` (QPU field packing, opcode tables, the hazard
list) and `RaspberryPi4/Lib/neon.pi4` (tiling/format material) rest on the same
Mesa reading. For a block with one line of vendor documentation, that backend
is the specification, and these two files are where that shows most.

The QPU encoder moved to the shared GPU-ISA module on26October2026 with its
implementation and references unchanged. The historical board include path
remains a compatibility wrapper; it contains no encoder implementation. The
classification rows move with the code, while historical export hashes stay
unchanged.

### `Anvil/Net/cyw43.pbi`, `cyw43_rx_glom.pbi` â€” Linux brcmfmac, read for SDIO and BCDC â€” **acknowledged in the files**

Both carry the ISC copyright line in their own headers and point at
`licenses/Broadcom-brcmfmac-ISC.txt`. `cyw43_rx_glom.pbi` says "Adapted from
Linux brcmfmac `sdio.c`/`bcmsdh.c` receive-glom semantics" in its second line.
Those acknowledgments stay as their authors wrote them, and
`licenses/Broadcom-brcmfmac-ISC.txt` stays beside them.

`RaspberryPi4/Lib/sdio.pi4` is the awkward neighbour: its CYW43-facing half
cites the same ISC files, but its host-controller half cites
`rpi-6.12.y_bcm2835-mmc.c`, `sdhci.h` and the Linux MMC core â€” **GPL-2.0**, not
ISC. The register maps are facts; the host-controller initialization order was
learned from that driver. Classified `consulted` against both sources so the
distinction between the two halves is not lost.

### `RaspberryPi4/Lib/display.pi4` and `mailbox.pi4` â€” U-Boot, read for the firmware mailbox â€” **moderate**

`DisplayInit()` builds the same combined firmware message U-Boot's
`struct msg_setup` builds, with the same nine tags in the same order
(`v2025.01_msg.c:36-45`, `:166-189`), plus a tenth Anvil adds. The tag numbers
are interface facts from `mbox.h`; *which* tags to send in *what* order in *one*
message is U-Boot's arrangement, and the file says it is reproduced deliberately.

`mailbox.pi4` is more explicit. Its header records that the kernel and U-Boot
differ on the tag "value length" word, that Anvil's list path **follows U-Boot**,
and the reason: *"reproducing it byte for byte removes one variable from the
next thing that goes wrong."* Two conventions exist, the firmware accepts both,
and the file records which one it matches and why â€” that is the fact worth
keeping, and the citation is how the next reader checks it.

### `RaspberryPi4/Lib/tftp.pi4` â€” U-Boot, read for TFTP behaviour â€” **moderate**

The protocol is RFC 1350 and most of the file is `protocol-facts`. But the
retransmission design, the server-TID adoption, the timeout handler's re-send of
the last ACK and the option handling are each cited to
`v2025.01_net_tftp.c` by line (`:264-278`, `:341-362`, `:597-616`, `:702-712`),
and the header says of one of them "This is U-Boot's design, deliberately".

### `RaspberryPi4/Lib/xhci.pi4` and `pcie.pi4` â€” U-Boot, read for controller and window bring-up â€” **moderate**

`xhci.pi4` names U-Boot's `xhci.h` as **"THE SPECIFICATION for this file"** â€”
and for a controller with no public datasheet, a vendor-neutral register header
genuinely is the specification, so the constant block is `hardware-facts`. The
init path is not: `xh_MemInit`, `XhciMaxPacket`, `xh_Control`, `xh_Bulk` and
`XhciBulkReady` cite `xhci-mem.c`, `xhci-ring.c` and `xhci.c` routines by name.

`pcie.pi4` programs the outbound and inbound windows the way
`v2025.01_pcie_brcmstb.c` shows this wrapper requires, and cites that file's
`brcm_pcie_config_address` behaviour.

**The tree's one quotation was here, and it is gone.** `pcie.pi4:224-232` used to
reproduce five lines of `bcm2711.dtsi:577-583` â€” the DMA erratum comment and the
`dma-ranges` property â€” introduced with *"comment included verbatim because it is
the citation"*. On 2026-09-10 that passage was **restated in the file's own
words**: the wrapper cannot reach past the first 3 GiB, and the node's inbound
translation is declared over PCI memory space as bus `$0000_0000` to CPU
`$0000_0000` with a length of `$C000_0000`. The device-tree file and lines stay
as a pointer to where the fact can be checked. Nothing in this tree is a
quotation now, and the pair is classified `consulted` like every other.

### `RaspberryPi4/Board/hw_boot.pi4` â€” U-Boot, read for the EL2 to EL1 step â€” **moderate**

`HwBootToEl1()`'s EL2â†’EL1 register block (CNTHCTL_EL2, CNTVOFF_EL2, VPIDR_EL2,
VMPIDR_EL2, CPTR_EL2, HSTR_EL2, HCR_EL2, then SPSR/ELR and `eret`) is the shape
of U-Boot's `armv8_switch_to_el1`, and the file names
`v2025.01_transition.S` as "the two-step shape to transcribe". The arm64 `Image`
header layout comes from `v2025.01_image.c` and is `hardware-facts`.

### `RaspberryPi4/Board/armstub8.asm` â€” Raspberry Pi tools â€” **notice retained in the file**

A declared translation and modification of `armstubs/armstub8.S` at commit
`439b6198â€¦`, with the **complete** three-clause notice retained in full at the
top of the file and `setup_gic` marked "transcribed from `armstub8.S:214-235`".
That header is left exactly as it stands, and
`licenses/RaspberryPi-armstub8-BSD-3-Clause.txt` carries the same text beside
it. Nothing in the source header was touched by this lane, and nothing in it is
removed by the 2026-09-10 confirmation: an acknowledgment costs nothing to keep
and is how a reader finds what was read.

### `RaspberryPi4/Lib/touch_goodix.pi4`, `dsi_panel_v2.pi4`, `dsi_panel_v2_dcs.pi4`, `Tests/Fixtures/dsi_panel_v1.pi4` â€” Linux panel and touch drivers â€” **light**

Panel initialization sequences and touch-controller register maps taken from
`rpi-6.12.y` `goodix.c` (GPL-2.0-**only**), `panel-waveshare-dsi-v2.c` and
`panel-raspberrypi-touchscreen.c`. A DCS command sequence for a specific panel
is close to pure hardware fact â€” the panel accepts one sequence and no other â€”
but the kernel driver is where it is written down, so that is where it was
read. Classified `consulted`, with the citations kept: a panel that will not
come up is debugged by comparing the sequence against the place it came from.

### `RaspberryPi4/Lib/entropy.pi4` â€” Linux, read for the RNG enable order â€” **light**

The RNG200 register map is corroborated **three ways** â€” Raspberry Pi's kernel
fork, mainline Linux, and U-Boot â€” and the file shows they agree character for
character on every offset and mask. That is the textbook argument that these are
facts. The one behaviour that is not corroborated by a datasheet is the
enable/warm-up ordering, which was learned from `iproc-rng200.c`. Listed as
`consulted` and cited so that a later reader can check the warm-up against the
same file.

### `RaspberryPi4/Lib/hid.pi4` â€” U-Boot, read for one USB quirk â€” **light**

Almost all of this file is USB-IF HID 1.11 and HUT 1.21 (`vendor-spec`). One
behaviour is cited: `HidAttach`'s retry count and the one-millisecond wait
follow U-Boot's `usb_setup_descriptor()`, which is the fix for a real hardware
quirk described in that function's own comment. A timing workaround for a
misbehaving device is close to fact; it is listed because the file says where it
came from.

### BearSSL family â€” **acknowledged in the files**

`aes.pi4`, `bignum.pi4`, `drbg.pi4`, `ec256.pi4`, `ecdsa.pi4`, `gcm.pi4`,
`hkdf.pi4`, `hmac.pi4`, `rsa.pi4`, `t0vm.pi4`, `x25519.pi4`, `x509.pi4`,
`x509_blob.pi4`, `Anvil/Core/sha256.pbi` and the BearSSL-sourced vectors in
`Anvil/Core/cryptotest_vectors.pbi`.

Every one of these opens with *"Translated from BearSSL (c) 20xx Thomas Pornin â€”
MIT licence. The notice ships as `licenses/BearSSL-LICENSE.txt` (release
condition)."* Those headers stand as their authors wrote them; rewording a
source comment is not this lane's to do, and the acknowledgment and the retained
text both stay. BearSSL is where these algorithms' constant-time strategies and
state layouts are written down plainly, and it is cited for that.
`x509_blob.pi4` is generated material and says "DO NOT EDIT BY HAND"; the same
acknowledgment covers it.

### Generated and vocabulary material

- `RaspberryPi4/Monitor/anvil_fonts.pi4` â€” 4-bit coverage tables baked from
  three DejaVu faces. **Generated from the font files themselves, so this one is
  not a consulted reference in the ordinary sense**: the tables are font
  material, they are not relicensed under the project's MIT terms, and
  `licenses/DejaVu-Fonts-LICENSE.txt` ships with them.
- `Anvil/Graphics/Vulkan/vk_core_1_0.pbi` â€” names, values, relationships and
  ordering from the Khronos Vulkan Registry at `v1.4.350` â€” the interface, which
  is what makes a binding a binding. Offered as Apache-2.0 OR MIT; the MIT text
  is retained as the acknowledgment. The XML is not vendored.
- `Firmware/CYW43455/*.bin`, `*.clm_blob` â€” Cypress binaries, digests matched to
  pinned upstream, `binary-redist-Cypress` terms retained. Not relicensed, and
  the grant is limited to use with Cypress parts.

### Cited but with nothing taken

`RaspberryPi4/Lib/pbkdf2.pi4` cites `hostap_sha1-pbkdf2.c` only as the on-disk
statement of IEEE 802.11 Annex H.4's 4096 iterations and 32-byte output.
`Anvil/Core/memcmd.pbi` and friends are covered under `interface-facts` below.
`tools/a64/a64_interp.py` reads LLVM's AArch64 `.td` tables as encoding facts.
The OpenBSD GENET sources were read as a second description of the same MAC and
**nothing was taken from them**. They were recorded as a candidate replacement
basis while a replacement was thought to be owed; after the 2026-09-10
confirmation no replacement is owed, and they stay in the record as what they
always were â€” another reading of the same hardware.

### `interface-facts` â€” the U-Boot-shaped console

`Anvil/Core/memcmd.pbi` (67 citations), `help.pbi`, `flow_cmd.pbi`,
`settings_cmd.pbi`, `hash_cmd.pbi`, `fs_cmd.pbi`, `boot_cmd.pbi`, `net_cmd.pbi`,
`state.pbi`, `xfer.pbi`, `parse.pbi`, `settings.pbi`, `auto.pbi`,
`bootfile_cmd.pbi`, `rxbreak.pbi`, `pmfboot.pbi`, and the command tables in
`RaspberryPi4/Board/board.pi4` and `screen_cmd.pi4`.

These implement U-Boot's *command vocabulary* â€” `md`, `mw`, `cp`, `cmp`,
`crc32`, `base`, `sleep`, `echo`, `version`, `sha256sum` â€” with its argument
grammar, its width suffixes and its documented defaults, so that a line copied
out of a U-Boot session runs here. The stated purpose is operator compatibility,
the citations are to behaviour (`cmd_mem.c:143` for a default size, `:512-520`
for the report form), and the code is original: it is written in a different
language against a different console, and it diverges loudly where Anvil's
behaviour is better, announcing base-address addition that U-Boot performs
silently.

Command names, argument syntax and documented default values are the functional
interface of a program. The class is kept separate from `original` so that the
compatibility is disclosed rather than discovered: an operator should know the
vocabulary was matched on purpose, and a reader should know no U-Boot code came
with it.

## Per-source record

Every row is a reference that was read. None of them contributed code, so the
"owed" column is the same everywhere: cite it, and keep the citation.

| Source | Revision | Upstream license | Acknowledged as consulted | Retained text | What Anvil owes |
| --- | --- | --- | --- | --- | --- |
| Das U-Boot | `6d41f0a3â€¦` (v2025.01) | GPL-2.0-or-later | yes | none needed | the citations, kept |
| Linux kernel + rpi-6.12.y | `adc21867â€¦` (v6.12) | GPL-2.0-only / -or-later per file | yes | none needed | the citations, kept |
| BCM2711 device tree | rpi-6.12.y | GPL-2.0 | yes | none needed | the citations, kept |
| Mesa | `769e5146â€¦` (24.3.4) | MIT | yes | `licenses/Mesa-MIT.txt` | the citations, kept |
| BearSSL | per-file acknowledgments | MIT | yes | `licenses/BearSSL-LICENSE.txt` | the citations, kept |
| Neon Arcade Display Engine | named in every file | MIT | yes | `licenses/Neon-Arcade-MIT.txt` | the notice, kept with the files |
| Raspberry Pi armstub8 | `439b6198â€¦` | BSD-3-Clause | yes | `licenses/RaspberryPi-armstub8-BSD-3-Clause.txt` | the citations, kept |
| Broadcom brcmfmac | `adc21867â€¦` | ISC | yes | `licenses/Broadcom-brcmfmac-ISC.txt` | the citations, kept |
| Khronos Vulkan Registry | `8864cdc8â€¦` (v1.4.350) | Apache-2.0 OR MIT | yes | `licenses/Khronos-Vulkan-Registry-MIT.txt` | the citations, kept |
| DejaVu Fonts | `9b5d1b2fâ€¦` | DejaVu / Bitstream Vera | generated tables, not consulted behaviour | `licenses/DejaVu-Fonts-LICENSE.txt` | the font terms, which are not replaced by the project's MIT terms |
| Cypress CYW43455 firmware | `c91cd280â€¦` | binary-redist-Cypress | **not a reference: redistributed binaries** | `licenses/Cypress-CYW43455-EULA.txt` | its own terms; the grant is limited to use with Cypress parts |
| hostap | not pinned | BSD-3-Clause | yes (facts only) | none needed | the citations, kept |
| LLVM AArch64 tables | `llvmorg-19.1.0` | Apache-2.0 WITH LLVM-exception | yes (facts only) | none needed | the citations, kept |
| py-videocore6 | not pinned | GPL-2.0-or-later | yes (corroboration only) | none needed | the citations, kept; recorded so the copyleft upstream is not mistaken for a permissive one |
| OpenBSD GENET | `d728e260â€¦` | BSD-2-Clause (MAC) / **BSD-4-Clause (PHY)** | yes; nothing taken | none needed | the citations, kept; the four-clause PHY files stay flagged so nobody treats the set as one licence |
| IETF RFCs | per document | specification | yes | none needed | the citations, kept |
| WHATWG HTML | section 9.2, consulted 2026-10-29 | specification facts | yes | no copied implementation | section and public URL retained |
| Vendor and standards documents | per document | specification | yes | none needed | the citations, kept |

These figures are a historical snapshot. The current table also records the
two Raspberry Pi stub adaptations as `licensed-adaptation`; those files retain
their BSD-3-Clause notices and are covered by
`licenses/RaspberryPi-armstub8-BSD-3-Clause.txt`. Other retained texts
acknowledge consulted references. Cypress firmware binaries are separately
redistributed under their own agreement.

## The 2026-09-10 confirmation, and what it means

**It was confirmed on 2026-09-10 that the then-reviewed driver tree used no
third-party implementation code; references were read for hardware behavior.**

The Pi 3 and Pi 4 armstub adaptations were added later. They are explicitly
classified `licensed-adaptation`, retain the full BSD-3-Clause notice in each
source file and are acknowledged below. That exception does not alter the
historical driver review.

That is a statement of fact about how this tree was written, and it replaces the
per-driver retain-versus-rewrite decision this document used to carry. What
follows from it:

- **There is no licence election to make.** Not for U-Boot, not for the Linux
  kernel, not per driver, not at all. There is nothing to retain and nothing to
  replace, so the table of what each answer would cost is gone rather than
  answered.
- **There is no corresponding-source obligation** and no GPL text is owed by
  this repository. No such text was ever added here, which was the right call
  for a different reason than the one recorded at the time.
- **The then-reviewed pairs contain no unlicensed derivation.** The two later
  armstub adaptations are separately classified and retain their BSD notice;
  the gate refuses `derived` and `verbatim` classifications for other pairs.
- **Every citation is retained.** They are the provenance of the *facts* â€” a
  register offset, a reset order, a warm-up delay, an erratum â€” and they are how
  a reader who doubts one goes and checks it. Removing them would make this tree
  less verifiable, not cleaner, and no attribution was removed by this lane.
- **The one quotation is gone.** `pcie.pi4`'s device-tree fragment is restated in
  the file's own words with the citation kept as a pointer. Nothing in the tree
  is a quotation now.
- **Nothing here is a legal determination.** It is a dated statement of how the
  work was done, recorded so that the next reader does not re-derive a question
  that has been answered.

### What did not change

Existing public history. The public repository is at `3b2e5a9`, and the
confirmation says nothing about what is already published; that remains its own
question, and nothing in this lane touched history.

Publication also did not change. `PROVENANCE.json` keeps
`publication_review.status` at `held`, and `--for-publication` still refuses,
because publishing this repository is a separate, explicit instruction that has
not been given. What remains before a push is review hygiene, listed in
`docs/PUBLICATION_REVIEW.md`: bench addresses in two files, and a working tree
that another lane is mid-commit in.

## The gate, and the six things that make it bite

`tools/provenance_inventory_check.py` passes on the current tree: **665 checks**,
220 tracked source files scanned, 143 cited, 77 with no citation at all. (That is
two files more than when this pass began; other lanes commit continuously, which
is the reason the script recomputes rather than trusting a number written here.)

A gate that has never been seen to fail is not evidence of anything, so every
refusal was provoked on the real file with a byte-for-byte copy taken first, and
each one bit. Two of them enforce the 2026-09-10 confirmation and are new:

| Provoked fault | Refusal |
| --- | --- |
| **A pair recorded as `derived`** | `RaspberryPi4/Lib/genet.pi4: classified 'derived' against 'uboot-v2025.01'. a copied or derived block is not permitted in this tree; restate it or remove it. It was confirmed on 2026-09-10 that no third-party code was used; the references were read for how the hardware behaves, so the only class this tree carries against an implementation is 'consulted'.` |
| **A pair recorded as `verbatim`** | the same refusal, against `RaspberryPi4/Lib/pcie.pi4` / `linux-dt-bcm2711` |
| **A consulted pair whose file cites nothing of its source** | `classified consulted against 'bearssl' and cites nothing of it. A consulted pair must cite the source the fact came from.` |
| A retained acknowledgment text named but not on disk | `source 'bearssl' names retained text 'licenses/NOPE.txt', which is not on disk` |
| An inventory entry dropped while the citation remains in the code | `cites 'uboot-v2025.01' and the inventory does not list it` |
| An acknowledgment pointing at a heading that does not exist | `source 'uboot-v2025.01' points at acknowledgment section 'docs/THIRD_PARTY_NOTICES.md#no-such-heading', and docs/THIRD_PARTY_NOTICES.md has no such heading` |
| The table and `PROVENANCE.json` disagreeing about a classification | `PROVENANCE.json says 'consulted', the inventory table says 'original'` |

Each mutated file was restored from its copy and verified byte-identical by
SHA-256 before the next one was provoked, and the gate was run clean afterwards.

**What it cannot do, and this is the important sentence in this document.** It
finds unlisted **citations** and it enforces what the inventory **records**. It
cannot look at a procedure and tell you how it was written. The refusal on
`derived` and `verbatim` makes the ruling structural â€” nothing in this tree can
be recorded as copied again without the gate stopping it â€” but a person reading
the code is still the only thing that can check the code. The inventory rests on
the tree's habit of citing its sources, which, on the evidence of 143 files that
do it by file and line, is a good habit here. It is not a guarantee.

## Public closure hygiene â€” what was checked now

These are checks that do not require publishing anything, and passing them does
not authorize a push.

| Check | Result |
| --- | --- |
| Secrets in the tracked set (private keys, PEM, passwords, passphrases, PSKs, API keys, tokens) | **Clean.** No match across the tracked set. `.gitignore` excludes `*.pem`, `*.key`, `.env`, `wifi_credentials.*`, `BRCMNV.TXT`, `SETTINGS.TXT`. |
| Machine-specific and personal paths in tracked files | **Clean.** The only absolute-home-directory-shaped string anywhere in the tracked set is the detection pattern inside `tools/verify_export.py` itself, which is supposed to be there. |
| Include closure of the public tree | **Complete.** `verify_export.py --working-tree` re-run on 2026-09-10 after this pass: 352 candidate files; `RaspberryPi4/Board/board.pi4` 157, `ArduinoQ/Board/board.unoq` 58, `pi4FpGate.pi4` 4, `pi4FpState.pi4` 3. No include escapes the repository. (At `baddc30` earlier the same day it was 345/147/48/4/3; the module lane has been committing.) |
| Retained acknowledgment texts present | **Yes**, all seven under `licenses/`, including `licenses/Mesa-MIT.txt` and `licenses/RaspberryPi-armstub8-BSD-3-Clause.txt`, which were added during this pass. |
| Publication gate refuses while held | **Yes.** `verify_export.py --for-publication` fails first on the recorded reason: *publication review is not cleared: Publishing this repository is a separate, explicit instruction that has not been given.* It also reports the module lane's uncommitted work, which is that lane's to land. |
| Private network detail | **Two items to look at, neither a secret.** Test fixtures and a host-side check carry specific bench addresses (`192.168.1.15`, `192.168.1.16` in `RaspberryPi4/Tests/tcp_multiif_emitted_gate.pi4` and `tools/payload_lifecycle_check.py`). They are RFC 1918 private-range addresses and leak nothing routable, but they are a real subnet rather than documentation values. Separately, `192.168.137.0/24` appears throughout the networking sources; that one is *deliberate and correct* â€” it is Windows Internet Connection Sharing's fixed subnet and the code has to know it. |
| Diagnostics in the public selection | **Answered, 2026-09-10.** The project rule is that diagnostics are in-house and are not packaged in a release; this repository tracks 34 `RaspberryPi4/Tests/` gates and declares two `RaspberryPi4/Examples/Diagnostics/` programs as public entry points. A release ZIP and a source repository are different artifacts, and `docs/PROVENANCE.md` now says so in one sentence under "Redistribution boundary" instead of leaving it implicit. |

### One relocation caught in flight

While this pass was running, the driver-module lane moved the AVS temperature
register half of `RaspberryPi4/Lib/thermal.pi4` into a separately compiled
module at `RaspberryPi4/Modules/thermal_avs.pi4`. The check script noticed
immediately: `thermal.pi4` had rows for `linux-dt-bcm2711` and `linux-v6.12` and
no longer cited either.

**Nothing was lost.** `thermal.pi4`'s own note says the facts "moved, whole and
with their citations", and the destination file does carry them. The two rows
were removed from the table because they no longer describe that file, and the
move is recorded in `PROVENANCE.json` under `third_party.relocations` with the
classifications they had. The destination is not tracked yet, so it cannot be
classified here; the check script reports it as a note and will refuse the
moment it is committed unlisted. `RaspberryPi4/Board/hw_mod.pi4` and
`RaspberryPi4/Tests/module_pipeline_emitted_gate.pi4`, from the same lane, are
in the same state: `hw_mod.pi4` carries the device-tree address translation in
its device table and the gate restates the conversion so it can check its
direction.

**The removal and the split have to land in ONE commit.** This check reads the
WORKING tree, so a committed `thermal.pi4` that still cites the documents with
the rows already deleted is just as red as the reverse - which is exactly how
the rows came to be restored once already. Classify the three destinations in
that same commit, here and in `PROVENANCE.json`.

This is what the gate is for. A file-level inventory written once is stale the
week after; one that is recomputed on every run survives other people working.

### One inventory-hygiene finding

Forty-two upstream filenames cited in source comments do not resolve in the
development reference tree those citations mostly point at. They are not
missing â€” they are in an older reference location, which the citations naming
them do say. But the two have diverged, and the citations that matter most for
this review are among the split: the GENET
primary source `v2025.01_bcmgenet.c`, the mailbox headers `v2025.01_mbox.h` and
`v2025.01_msg.c`, the brcmfmac SDIO sources, and `v2025.01_pcie_brcmstb.c`.

Consolidating them is cheap and would make this inventory re-checkable from one
place. It is recorded, not done: both trees are outside this repository and
neither is this lane's to reorganize.

### The CYW43455 move, and the ROCK Pi 4C gap (2026-09-22)

The CYW43455 driver became a shared library under rule 30: `RaspberryPi4/Lib/cyw43.pi4`
is gone and `RaspberryPi4/Lib/cyw43_rx_glom.pi4` is now a two-line compatibility
include for `Anvil/Net/cyw43_rx_glom.pbi`. This table still named the old paths
after the code moved; both are now `Anvil/Net/cyw43.pbi` and
`Anvil/Net/cyw43_rx_glom.pbi`, matching `PROVENANCE.json`'s `third_party.relocations`
entry for the move. No citation was added, removed or restated.

Separately, and pre-existing rather than caused by that move: ten `RockPi4C/Lib/*.pbi`
files cited `linux-v6.12` and/or `uboot-v2025.01` (mainline Linux's and U-Boot's RK3399
drivers) with no inventory row at all â€” the ROCK Pi 4C board's provenance had never
been classified in this document. Those ten rows are now added.

Three of those ten (`dma_pl330.pbi`, `gpu_probe.pbi`, `hdmi.pbi`) were also flagged
against `linux-dt-bcm2711` â€” the **Raspberry Pi 4's** Broadcom device tree. Reading
them shows none cites anything Broadcom: each names an RK3399 (Rockchip) `.dtsi`
file (`rk3399.dtsi`, `rk3399-base.dtsi`). The flag is a false positive from
`linux-dt-bcm2711`'s own citation pattern, whose generic `*.dtsi` alternative
matches any device-tree filename regardless of vendor, not just BCM2711's. Tightening
that pattern is not done here: it is shared by every `linux-dt-bcm2711` row in this
table, and two existing legitimate ones (`RaspberryPi3/Board/usb_diagnostic.pbi`'s
`bcm283x-rpi-smsc9514.dtsi`-style citations) plus at least one that looks like the
same mistake already committed (`ArduinoQ/Board/hwtimer_q.unoq` cites `agatti.dtsi`,
which is not a Broadcom file either) depend on that same looseness or share the same
bug. Filing a `linux-dt-bcm2711` row for the three ROCK Pi 4C files to quiet the
checker would be recording a false citation, so it is reported here instead: the
pattern needs a real fix (scoped to Broadcom/Raspberry Pi filenames) that also
re-examines `hwtimer_q.unoq`, in its own change.

### Forum 967 â€” the device-tree pattern fix, and the older-import backlog (2026-09-22)

This is that "own change." `linux-dt-bcm2711`'s citation pattern carried a
generic `[A-Za-z0-9_.-]*\.dtsi\b` alternative that matched any vendor's
device-tree filename, not only Broadcom's. It is now three explicit
Broadcom/Raspberry Pi alternatives (`bcm2711*.dtsi`, `bcm283x*.dtsi`,
`bcm270x.dtsi`, `bcm271x*.dtsi`, `bcm2837*.dtsi`, plus the existing
`bcm2711-rpi-4-b.dts` and `vc4-kms-dsi-*.dts` literals and the bare `device
tree` phrase) instead of the wildcard. `tools/provenance_inventory_check.py`
now also runs a standing self-test on every check: `rk3399.dtsi`,
`rk3399-base.dtsi`, `agatti.dtsi` and `sm6115*.dtsi` must NOT count as a
`linux-dt-bcm2711` citation, and `bcm2711.dtsi`, `bcm2711-rpi-4-b.dts`,
`bcm283x-rpi-smsc9514.dtsi` and `bcm2837.dtsi` still must.

A device-tree citation is now attributed by the vendor file it actually
names. Two upstreams were added to record that attribution properly, both
real mainline `torvalds/linux` files read for hardware facts, neither with
any material copied:

- **`linux-dt-rk3399`** â€” Rockchip's `arch/arm64/boot/dts/rockchip/rk3399.dtsi`
  and `rk3399-base.dtsi`. This is what `RockPi4C/Lib/dma_pl330.pbi`,
  `gpu_probe.pbi` and `hdmi.pbi` actually cite; their `linux-dt-bcm2711` false
  positive is gone now that the pattern no longer matches Rockchip filenames,
  and all three carry a proper `linux-dt-rk3399` row instead (alongside their
  existing `linux-v6.12`/`uboot-v2025.01` rows, unchanged).
- **`linux-dt-qcm2290`** â€” Qualcomm's `arch/arm64/boot/dts/qcom/agatti.dtsi`
  (the QCM2290 SoC's device tree, formerly named `qcm2290.dtsi`, included by
  `qrb2210-rb1.dts`) and `sm6115*.dtsi`. `ArduinoQ/Board/hwtimer_q.unoq`'s
  `linux-dt-bcm2711` row was wrong the same way â€” it cites `agatti.dtsi`, not
  a Broadcom file â€” and now carries `linux-dt-qcm2290` instead. Five more
  ArduinoQ files already citing `agatti.dtsi`/`sm6115.dtsi`
  (`hw_addr_q.unoq`, `hw_gpio_q.unoq`, `anvilqgpuprobe.unoq`, `geni_i2c.unoq`,
  `tlmm.unoq`) also cite the QCM2290 device tree by name, over and above the
  generic `device tree` phrase that still legitimately keeps their existing
  `linux-dt-bcm2711` row alive (`ArduinoQ/Lib/tlmm.unoq` itself explains why:
  `qrb2210-rb1.dts` includes `agatti.dtsi`, which is how the file identifies
  the chip). Adding `linux-dt-qcm2290` as a real source made those five
  citations checkable, so they are classified here too â€” not because forum
  967 named them, but because leaving a source in `PROVENANCE.json` that a
  tracked file demonstrably cites, unclassified, is exactly the drift this
  checker exists to catch.

Separately, the 69 failures left after the CYW43455/ROCK Pi 4C pass were
worked through file by file â€” the older unclassified citations from the
original import (cryptography, USB, DNS, framebuffer/mailbox/SD-host facts,
Vulkan/V3D, and more):

- **Ten files had become compatibility includes** for a shared library under
  rule 30 (every library exists once) without their provenance rows moving
  with them: `RaspberryPi4/Lib/{aes,hmacsha1,keywrap,pbkdf2,sha1}.pi4` now
  include `Anvil/Crypto/{aes,hmacsha1,keywrap,pbkdf2,sha1}.pbi`; `dns.pi4`
  includes `Anvil/Network/dns_codec.pbi`; `fat.pi4` includes
  `Anvil/Storage/fat32.pbi` (and `exfat.pbi`/`filesystem.pbi`); `wpa2sup.pi4`
  includes `Anvil/Net/wpa2sup.pbi`; and `core_worker.pi4` now includes
  `RaspberryPi4/Lib/core_worker_impl.pi4`, which carries the `rpi-armstub8`
  citation directly. Each row moved to its new path in `PROVENANCE.json`
  under `third_party.relocations`, with the classification unchanged â€” no
  citation was added, removed or restated by the move itself.
- **`vulkanTriangleProof.pi4` was split**, one-to-many, into
  `vulkanTriangleProofBody.pbi` (the diagnostic and its acceptance oracle)
  and a second proof, `vulkanTripleResourceProof.pi4`, that shares them. Both
  carry the `khronos-vulkan` row the original file carried; the original is
  now a thin driver with no citation of its own.
- **`Anvil/Storage/filesystem.pbi`** separately picked up its own new
  `uboot-v2025.01` citation (U-Boot's `usb 0:N` MBR slot numbering) â€” not
  part of the `fat.pi4` move, classified on its own.
- **`RaspberryPi4/Lib/usbmsc.pi4`** no longer cites U-Boot but now cites
  Linux's USB mass-storage reset/retry behaviour (`usb_stor_reset_common`,
  the CSW retry), so the stale `uboot-v2025.01` row was removed and a
  `consulted`/`linux-v6.12` row added.
- **Two stale rows were removed outright**: `Anvil/Core/parse.pbi` no longer
  cites an RFC (its U-Boot console-grammar citation is untouched), and
  `RaspberryPi3/Lib/lan9514_transport.pbi` no longer cites `linux-v6.12` at
  all (the fact lives in `RaspberryPi3/Lib/lan9514_protocol.pbi`, classified
  below as part of this same pass).
- **Everything else was a plain missing row** â€” a real citation the original
  import never classified: `Anvil/Bus/usb_core.pbi` (xHCI, `vendor-spec`),
  `Anvil/Core/readback.pbi` (RFC 4648 base64 and U-Boot's console shape),
  `Anvil/Graphics/Vulkan/vk_ir.pbi` and `vk_v3d_texture.pi4` (Khronos SPIR-V
  and Mesa), `vk_v3d_shader.pi4`'s additional `py-videocore6` reference
  (alongside its existing Mesa row), `RaspberryPi3/Lib/{framebuffer,
  lan9514_protocol,mailbox,sdhost,update_watchdog,usb_protocol}.pbi`,
  `RaspberryPi4/Board/{hw_mem,hw_usb}.pi4`, `RaspberryPi4/Lib/{core_accept,
  hdmi_ddc,mailbox}.pi4`, and `RaspberryPi4/Tests/cyw43_rx_readiness_emitted_gate.pi4`.

`python tools/provenance_inventory_check.py` now passes: all 69 failures left
after the CYW43455/ROCK Pi 4C pass are resolved, and the five further
ArduinoQ files the new `linux-dt-qcm2290` source made checkable are
classified as well.

## Proven versus reasoned

**Proven** â€” by reading the current source, the pinned upstream headers on disk,
and by running the checks:

- Every classification above is anchored to a citation the file itself carries,
  quoted or cited by line.
- The license of every upstream named here was read from the file header or the
  repository's own retained notice, not recalled: U-Boot `bcmgenet.c` SPDX
  `GPL-2.0+`; Linux `bcm2711.dtsi` SPDX `GPL-2.0`; `goodix.c` SPDX
  `GPL-2.0-only`; `vc4_hvs.c` SPDX `GPL-2.0-only`; Mesa `v3d_tiling.c` MIT;
  OpenBSD `bcmgenet.c` BSD-2-Clause; OpenBSD `brgphy.c` **BSD-4-Clause with the
  advertising condition**; py-videocore6 GPL-2.0-or-later; hostap BSD.
- The counts at `baddc30`: 218 source files, 207,715 lines, 143 cited, 311
  file/source pairs, 41 of them consulted across 38 files. The check script
  recomputes these; the tree moved three times during this pass.
- The hygiene results in the table above, each from a command that was run.
- The check script's five refusals, each provoked and each observed to fire.
- That the tree now contains no quotation: `pcie.pi4`'s five-line device-tree
  fragment was restated in the file's own words on 2026-09-10 and re-read after
  the edit. It was the only pair ever classified `verbatim`.

**Stated as fact on 2026-09-10, and applied here as such:**

- It was confirmed on 2026-09-10 that no third-party code was used; the
  references were read for how the hardware behaves. Every `consulted`
  classification in this document rests on that statement, not on an inference
  drawn from a file comment.

**Reasoned** â€” judgement, stated so it can be overruled:

- Which citations are `hardware-facts`, which are `protocol-facts` and which are
  `consulted`. The line between reading a number off a datasheet and learning a
  behaviour from a driver is an engineering reading.
- The `interface-facts` class for the U-Boot-shaped command set.
- The depth labels (primary reference / moderate / light) on individual files.
  They say how much of a file's behaviour came from reading rather than from a
  document; they are useful to the next person debugging it and nothing more.

**Not established, and must not be read as established:**

- This is not legal advice and no lawyer has looked at it.
- It does not prove the classifications are complete for code that carries no
  comment. The check script finds *unlisted citations*; it cannot look at a
  procedure and tell you how it was written.
- Passing `verify_export.py` proves packaging, privacy and include closure. It
  has never proved anything about provenance and still does not.
- Nothing here authorizes a push. Publication is a separate, explicit
  instruction.

## Complete file inventory

One row per file/source pair, 535 rows, generated from `PROVENANCE.json`
`third_party.classified_files` and checked against the sources by
`tools/provenance_inventory_check.py`. The 75 files that carry no citation at
all are `original` and are not listed; `--list-original` enumerates them.

| File | Class | Upstream source | License | Obligation |
| --- | --- | --- | --- | --- |
| `Anvil/Core/input_hid_keys.pbi` | protocol-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `Anvil/Applications/Forum/http_head.pbi` | protocol-facts | ietf-rfc | RFC publication | cite the document; no copied implementation |
| `Anvil/Network/web_url.pbi` | protocol-facts | ietf-rfc | RFC 3986 sections 3.1–3.5; RFC 9110 sections 4.2 and 7.1 | cite the document; no copied implementation |
| `Anvil/Core/argfmt.pbi` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `Anvil/Core/auto.pbi` | interface-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `Anvil/Core/boot_cmd.pbi` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `Anvil/Core/boot_cmd.pbi` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `Anvil/Core/boot_cmd.pbi` | interface-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `Anvil/Core/bootfile_cmd.pbi` | interface-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `Anvil/Core/crc.pbi` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `Anvil/Core/crypto_cmd.pbi` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `Anvil/Core/crypto_cmd.pbi` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `Anvil/Core/cryptotest_vectors.pbi` | consulted | bearssl | MIT | cite the source; no notice obligation; `licenses/BearSSL-LICENSE.txt` retained as an acknowledgment |
| `Anvil/Core/cryptotest_vectors.pbi` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `Anvil/Core/cryptotest_vectors.pbi` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `Anvil/Core/dhcpd.pbi` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `Anvil/Core/flow_cmd.pbi` | interface-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `Anvil/Core/flow_cmd.pbi` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `Anvil/Core/fs_cmd.pbi` | interface-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `Anvil/Core/hash_cmd.pbi` | interface-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `Anvil/Core/help.pbi` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `Anvil/Core/help.pbi` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `Anvil/Core/help.pbi` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Board/boot_timing.pi4` | hardware-facts | vendor-spec | vendor document | cite the document; no notice obligation |
| `RaspberryPi4/Board/screen_cmd.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document (HVS behaviour read); no notice obligation |
| `RaspberryPi4/Lib/Vulkan/vk_v3d_backend.pi4` | consulted | mesa-24.3.4 | MIT | reference read for V3D behaviour; cite; no code taken |
| `RaspberryPi4/Lib/Vulkan/vk_v3d_backend.pi4` | consulted | khronos-vulkan | Apache-2.0 OR MIT (registry) | specification read for semantics; cite; no code taken |
| `RaspberryPi4/Lib/Vulkan/vk_v3d_format.pi4` | consulted | mesa-24.3.4 | MIT | reference read for the image layouts and the texture records; cite; no code taken |
| `RaspberryPi4/Lib/Vulkan/vk_v3d_graphics.pi4` | consulted | mesa-24.3.4 | MIT | reference read for V3D 4.2 state, control lists and tile loads and stores; cite; no code taken |
| `RaspberryPi4/Lib/Vulkan/vk_v3d_compute.pi4` | consulted | mesa-24.3.4 | MIT | reference read for the compute unit's registers; cite; no code taken |
| `Anvil/Graphics/Vulkan/Shader/vsc_v3d42.pbi` | consulted | mesa-24.3.4 | MIT | reference read for the V3D 4.2 instruction encoding and rules; cite; no code taken |
| `Anvil/Graphics/Vulkan/Shader/vsc_stages.pbi` | consulted | mesa-24.3.4 | MIT | reference read for what the shader stages find in registers and memory; cite; no code taken |
| `Anvil/Graphics/Vulkan/Shader/vsc_schedule.pbi` | consulted | mesa-24.3.4 | MIT | reference read for latencies and pairing rules; cite; no code taken |
| `Anvil/Graphics/Vulkan/Shader/vsc_image.pbi` | consulted | mesa-24.3.4 | MIT | reference read for the texture unit's parameters; cite; no code taken |
| `Anvil/Graphics/Vulkan/vk_core_1_3.pbi` | consulted | khronos-vulkan | Apache-2.0 OR MIT (registry) | vocabulary generated from the registry |
| `Anvil/Graphics/Vulkan/vk_extensions.pbi` | consulted | khronos-vulkan | Apache-2.0 OR MIT (registry) | names of extensions and functions generated from the registry |
| `RaspberryPi4/Examples/Diagnostics/vulkanRemote.pi4` | consulted | khronos-vulkan | Apache-2.0 OR MIT (registry) | carries out calls whose layouts come from the registry |
| `Anvil/Graphics/Vulkan/vk_spirv.pbi` | consulted | khronos-vulkan | Apache-2.0 OR MIT (registry) | SPIR-V specification and the Vulkan environment appendix read for the binary layout, the opcode numbers and the enumerants; cite; no code taken |
| `Anvil/Graphics/Vulkan/vk_older_spirv.pbi` | consulted | khronos-vulkan | Apache-2.0 OR MIT (registry) | the walker of the older way of drawing, moved out of `vk_spirv.pbi`; same reading, no code taken |
| `Anvil/Graphics/Vulkan/vk_spirv_fixtures.pbi` | consulted | khronos-vulkan | Apache-2.0 OR MIT (registry) | SPIR-V specification read for the module layout the hand-assembled fixtures follow; cite; no code taken |
| `Anvil/Graphics/Vulkan/vk_descriptor.pbi` | consulted | khronos-vulkan | Apache-2.0 OR MIT (registry) | specification and registry read for the descriptor set layout, pool, allocation and update rules and for the structure members, their order and their widths; cite; no code taken |
| `Anvil/Graphics/Vulkan/vk_interp_expect.pbi` | consulted | khronos-vulkan | Apache-2.0 OR MIT (registry) | specification read for the single-sample fragment sample position and for VK_FORMAT_B8G8R8A8_UNORM's byte order; cite; no code taken |
| `RaspberryPi4/Examples/Diagnostics/vulkanVaryingProof.pi4` | consulted | khronos-vulkan | Apache-2.0 OR MIT (registry) | specification read for the SPIR-V and Vulkan semantics the diagnostic exercises; cite; no code taken |
| `RaspberryPi4/Examples/Diagnostics/pi4CoreWitness.pi4` | hardware-facts | vendor-spec | vendor document | cite the document; no notice obligation |
| `RaspberryPi4/Board/hw_mod.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Board/hw_mod.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Board/hw_mod.pi4` | hardware-facts | vendor-spec | vendor document | cite the document; no notice obligation |
| `RaspberryPi4/Modules/thermal_avs.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Modules/thermal_avs.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Tests/module_pipeline_emitted_gate.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `Anvil/Core/help.pbi` | interface-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `Anvil/Core/memcmd.pbi` | interface-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `Anvil/Core/memcmd.pbi` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `Anvil/Core/net_cmd.pbi` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `RaspberryPi4/Tests/net_xfer_pump_ownership_emitted_gate.pi4` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `Anvil/Core/net_cmd.pbi` | interface-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `Anvil/Core/netcfg.pbi` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `Anvil/Core/netconsole.pbi` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `Anvil/Core/netif.pbi` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `Anvil/Core/netll.pbi` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `Anvil/Core/parse.pbi` | interface-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `Anvil/Core/pmfboot.pbi` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `Anvil/Core/pmfboot.pbi` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `Anvil/Core/pmfboot.pbi` | interface-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `Anvil/Core/rxbreak.pbi` | interface-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `Anvil/Core/settings.pbi` | hardware-facts | broadcom-brcmfmac | ISC | cite the document; no notice obligation |
| `Anvil/Core/settings.pbi` | interface-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `Anvil/Core/settings_cmd.pbi` | interface-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `Anvil/Core/sha256.pbi` | consulted | bearssl | MIT | cite the source; no notice obligation; `licenses/BearSSL-LICENSE.txt` retained as an acknowledgment |
| `Anvil/Core/sha256.pbi` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `Anvil/Core/sha256.pbi` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `Anvil/Core/sntp_codec.pbi` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `Anvil/Core/state.pbi` | interface-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `Anvil/Core/crc_constants.pbi` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `Anvil/Core/usb_cmd.pbi` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `Anvil/Core/wallclock.pbi` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `Anvil/Core/xfer.pbi` | interface-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `Anvil/Graphics/Vulkan/vk_core_1_0.pbi` | consulted | khronos-vulkan | MIT (of Apache-2.0 OR MIT) | cite the source; no notice obligation; `licenses/Khronos-Vulkan-Registry-MIT.txt` retained as an acknowledgment |
| `Anvil/Hal/abi.pbi` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `Anvil/Hal/hal.pbi` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `Anvil/Hal/hal.pbi` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `Anvil/Hal/hal.pbi` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `Anvil/Hal/hal.pbi` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `Anvil/Hal/hal.pbi` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `ArduinoQ/Board/board.unoq` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `ArduinoQ/Board/board.unoq` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `ArduinoQ/Board/board.unoq` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `ArduinoQ/Board/hw_addr_q.unoq` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `ArduinoQ/Board/hw_addr_q.unoq` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `ArduinoQ/Board/hw_file_q.unoq` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `ArduinoQ/Board/hw_gpio_q.unoq` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `ArduinoQ/Board/hw_gpio_q.unoq` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `ArduinoQ/Board/hw_i2c_q.unoq` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `ArduinoQ/Board/hw_i2c_q.unoq` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `ArduinoQ/Board/hw_id_q.unoq` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `ArduinoQ/Board/hwtimer_q.unoq` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `ArduinoQ/Board/memmap_q.unoq` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `ArduinoQ/Board/qcon_q.unoq` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `ArduinoQ/Board/qcon_q.unoq` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `ArduinoQ/Board/qefi_q.unoq` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `ArduinoQ/Board/qefi_q.unoq` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `ArduinoQ/Board/qstubs_q.unoq` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `ArduinoQ/Board/qstubs_q.unoq` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `ArduinoQ/Board/qstubs_q.unoq` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `ArduinoQ/Intrinsics/qcm2290_hardware.def` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `ArduinoQ/Lib/geni_i2c.unoq` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `ArduinoQ/Lib/geni_i2c.unoq` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `ArduinoQ/Lib/tlmm.unoq` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `ArduinoQ/Lib/tlmm.unoq` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi3/Board/armstub8.asm` | licensed-adaptation | rpi-armstub8 | BSD-3-Clause | retain full notice, license text and acknowledgment |
| `RaspberryPi4/Board/armstub8.asm` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Board/armstub8.asm` | licensed-adaptation | rpi-armstub8 | BSD-3-Clause | retain full notice, license text and acknowledgment |
| `RaspberryPi4/Board/board.pi4` | reference-only | bearssl | MIT | name-only multihash reference in include rationale; crypto implementations are inventoried separately; existing acknowledgment and license retained |
| `RaspberryPi4/Board/board.pi4` | hardware-facts | broadcom-brcmfmac | ISC | cite the document; no notice obligation |
| `RaspberryPi4/Board/board.pi4` | reference-only | cypress-fw | binary-redist-Cypress | cite the document; no notice obligation |
| `RaspberryPi4/Board/board.pi4` | reference-only | dejavu-fonts | DejaVu/Bitstream Vera | cite the document; no notice obligation |
| `RaspberryPi4/Board/board.pi4` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `RaspberryPi4/Board/board.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Board/board.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Board/board.pi4` | hardware-facts | rpi-armstub8 | BSD-3-Clause | cite the document; no notice obligation |
| `RaspberryPi4/Board/board.pi4` | interface-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Board/board.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Board/boot.pi4` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `RaspberryPi4/Board/boot.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Board/cache.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Board/cursor_input.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Board/display.pi4` | reference-only | dejavu-fonts | DejaVu/Bitstream Vera | cite the document; no notice obligation |
| `RaspberryPi4/Board/display.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Board/display_globals.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Board/dsi_cmd.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Board/dsi_cmd.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Board/eth.pi4` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `RaspberryPi4/Board/eth_globals.pi4` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `RaspberryPi4/Board/eth_globals.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Board/hw_addr.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Board/hw_board.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Board/hw_boot.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Board/hw_boot.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Board/hw_boot.pi4` | hardware-facts | rpi-armstub8 | BSD-3-Clause | cite the document; no notice obligation |
| `RaspberryPi4/Board/hw_boot.pi4` | consulted | uboot-v2025.01 | GPL-2.0-or-later | cite the source; no notice obligation |
| `RaspberryPi4/Board/hw_boot.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Board/hw_con.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `Anvil/Storage/hwfile.pbi` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Board/hw_gpio.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Board/hw_gpio.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Board/hw_i2c.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Board/hw_link.pi4` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `RaspberryPi4/Board/hw_link.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Board/hw_touch.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Board/hw_touch.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Board/hw_usb.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi3/Lib/interrupt_timer.pbi` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi3/Lib/usb_host_core.pbi` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | register semantics consulted; no implementation copied |
| `RaspberryPi3/Board/usb_diagnostic.pbi` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | BCM2837 DMA bus-range facts only; no implementation copied |
| `RaspberryPi3/Board/usb_diagnostic.pbi` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | pinned BCM2837 device-tree DMA mapping facts only; no implementation copied |
| `RaspberryPi3/Lib/usb_host_init.pbi` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | register/PHY/FIFO/reset facts consulted; no implementation copied |
| `RaspberryPi3/Lib/usb_native.pbi` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | device mapping and firmware power-domain facts; no implementation copied |
| `RaspberryPi3/Lib/usb_control.pbi` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | DWC2 PID/state and bounded control-transfer facts consulted; no implementation copied |
| `RaspberryPi3/Lib/usb_control.pbi` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | USB control-stage behavior consulted; no implementation copied |
| `RaspberryPi3/Lib/usb_enumeration.pbi` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | Pi 3 topology, identities, descriptor/status and hub sequencing facts consulted; no implementation copied |
| `RaspberryPi3/Lib/usb_enumeration.pbi` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | pinned Raspberry Pi USB topology facts consulted; no implementation copied |
| `RaspberryPi3/Lib/usb_enumeration.pbi` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | power-good, address-settle and reset timing facts consulted; no implementation copied |
| `RaspberryPi3/Lib/lan9514_runtime.pbi` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | SMSC9514 reset/configuration, link latch and bulk framing facts consulted; no implementation copied |
| `RaspberryPi3/Lib/lan9514_runtime.pbi` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | generic MII autonegotiation and link-status facts consulted; no implementation copied |
| `Anvil/Kernel/Scheduler/timer_el3.pbi` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `Anvil/Kernel/Scheduler/timer_el3.pbi` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Tests/usb_takeover_compile.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Board/memmap.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Board/memmap.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Board/memmap.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Board/memmap.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Board/power.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Board/screen_cmd.pi4` | interface-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Board/screen_geom.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Board/screen_geom.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Board/screen_source.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Board/storage.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Board/storage.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Board/touch_cmd.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Board/touch_cmd.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Board/touch_cmd.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Board/v3d_console.pi4` | reference-only | dejavu-fonts | DejaVu/Bitstream Vera | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4FpGate.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4FpState.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4FpState.pi4` | hardware-facts | llvm-19.1.0 | Apache-2.0 WITH LLVM-exception | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4FpState.pi4` | hardware-facts | rpi-armstub8 | BSD-3-Clause | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4FpState.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4FpState.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `Anvil/Crypto/aes.pbi` | consulted | bearssl | MIT | cite the source; no notice obligation; `licenses/BearSSL-LICENSE.txt` retained as an acknowledgment |
| `Anvil/Crypto/aes.pbi` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `Anvil/Crypto/aes.pbi` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `Anvil/Crypto/bignum.pbi` | consulted | bearssl | MIT | cite the source; no notice obligation; `licenses/BearSSL-LICENSE.txt` retained as an acknowledgment |
| `RaspberryPi4/Lib/core_worker_impl.pi4` | hardware-facts | rpi-armstub8 | BSD-3-Clause | cite the document; no notice obligation |
| `Anvil/Net/cyw43.pbi` | consulted | broadcom-brcmfmac | ISC | cite the source; no notice obligation; `licenses/Broadcom-brcmfmac-ISC.txt` retained as an acknowledgment |
| `Anvil/Net/cyw43.pbi` | reference-only | cypress-fw | binary-redist-Cypress | cite the document; no notice obligation |
| `Anvil/Net/cyw43.pbi` | reference-only | hostap | BSD-3-Clause | cite the document; no notice obligation |
| `Anvil/Net/cyw43.pbi` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `Anvil/Net/cyw43.pbi` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `Anvil/Net/cyw43.pbi` | hardware-facts | rpi-armstub8 | BSD-3-Clause | cite the document; no notice obligation |
| `Anvil/Net/cyw43.pbi` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `Anvil/Net/cyw43_rx_glom.pbi` | consulted | broadcom-brcmfmac | ISC | cite the source; no notice obligation; `licenses/Broadcom-brcmfmac-ISC.txt` retained as an acknowledgment |
| `Anvil/Net/cyw43_rx_glom.pbi` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `Anvil/Network/dhcp.pbi` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `RaspberryPi4/Lib/display.pi4` | reference-only | dejavu-fonts | DejaVu/Bitstream Vera | cite the document; no notice obligation |
| `RaspberryPi4/Lib/display.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Lib/display.pi4` | consulted | uboot-v2025.01 | GPL-2.0-or-later | cite the source; no notice obligation |
| `RaspberryPi4/Lib/dma.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Lib/dma.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Lib/dma.pi4` | hardware-facts | rpi-armstub8 | BSD-3-Clause | cite the document; no notice obligation |
| `RaspberryPi4/Lib/dma.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Lib/dma.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `Anvil/Network/dns_codec.pbi` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `RaspberryPi4/Lib/drbg.pi4` | consulted | bearssl | MIT | cite the source; no notice obligation; `licenses/BearSSL-LICENSE.txt` retained as an acknowledgment |
| `RaspberryPi4/Lib/drbg.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Lib/drbg.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Lib/dsi_host.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Lib/dsi_host.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Lib/dsi_host.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Lib/dsi_panel_v2.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Lib/dsi_panel_v2.pi4` | consulted | linux-v6.12 | GPL-2.0 (per file) | cite the source; no notice obligation |
| `RaspberryPi4/Lib/dsi_panel_v2.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Lib/dsi_panel_v2_dcs.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Lib/dsi_panel_v2_dcs.pi4` | consulted | linux-v6.12 | GPL-2.0 (per file) | cite the source; no notice obligation |
| `Anvil/Crypto/ec256.pbi` | consulted | bearssl | MIT | cite the source; no notice obligation; `licenses/BearSSL-LICENSE.txt` retained as an acknowledgment |
| `Anvil/Crypto/ecdsa.pbi` | consulted | bearssl | MIT | cite the source; no notice obligation; `licenses/BearSSL-LICENSE.txt` retained as an acknowledgment |
| `Anvil/Crypto/ecdsa.pbi` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `RaspberryPi4/Lib/emmc.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Lib/emmc.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Lib/entropy.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Lib/entropy.pi4` | consulted | linux-v6.12 | GPL-2.0 (per file) | cite the source; no notice obligation |
| `RaspberryPi4/Lib/entropy.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Lib/entropy.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `Anvil/Storage/fat32.pbi` | hardware-facts | broadcom-brcmfmac | ISC | cite the document; no notice obligation |
| `Anvil/Storage/fat32.pbi` | reference-only | cypress-fw | binary-redist-Cypress | cite the document; no notice obligation |
| `Anvil/Storage/fat32.pbi` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `Anvil/Storage/fat32.pbi` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `Anvil/Crypto/gcm.pbi` | consulted | bearssl | MIT | cite the source; no notice obligation; `licenses/BearSSL-LICENSE.txt` retained as an acknowledgment |
| `RaspberryPi4/Lib/genet.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Lib/genet.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Lib/genet.pi4` | consulted | uboot-v2025.01 | GPL-2.0-or-later | cite the source; no notice obligation |
| `RaspberryPi4/Lib/genet.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Lib/gpio.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Lib/gpio.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Lib/hid.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Lib/hid.pi4` | consulted | uboot-v2025.01 | GPL-2.0-or-later | cite the source; no notice obligation |
| `RaspberryPi4/Lib/hid.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `Anvil/Crypto/hkdf.pbi` | consulted | bearssl | MIT | cite the source; no notice obligation; `licenses/BearSSL-LICENSE.txt` retained as an acknowledgment |
| `Anvil/Crypto/hkdf.pbi` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `Anvil/Crypto/hmac.pbi` | consulted | bearssl | MIT | cite the source; no notice obligation; `licenses/BearSSL-LICENSE.txt` retained as an acknowledgment |
| `Anvil/Crypto/hmac.pbi` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `Anvil/Crypto/hmacsha1.pbi` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `Anvil/Crypto/hmacsha1.pbi` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Lib/http.pi4` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `RaspberryPi4/Lib/hvs.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Lib/hvs.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Lib/i2c.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Lib/i2c.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Lib/i2c.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `Anvil/Crypto/keywrap.pbi` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `Anvil/Crypto/keywrap.pbi` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `Anvil/Network/link.pbi` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `RaspberryPi4/Lib/mailbox.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Lib/mailbox.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Lib/mailbox.pi4` | hardware-facts | rpi-armstub8 | BSD-3-Clause | cite the document; no notice obligation |
| `RaspberryPi4/Lib/mailbox.pi4` | consulted | uboot-v2025.01 | GPL-2.0-or-later | cite the source; no notice obligation |
| `RaspberryPi4/Lib/mmu.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `Anvil/Kernel/exceptions.pbi` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Lib/interrupts.pi4` | hardware-facts | rpi-armstub8 | BSD-3-Clause | cite the document; no notice obligation |
| `RaspberryPi4/Lib/interrupts.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Lib/mmu.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Lib/mmu.pi4` | hardware-facts | llvm-19.1.0 | Apache-2.0 WITH LLVM-exception | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/NotBuilding/pi4Atomics.pi4` | hardware-facts | llvm-19.1.0 | Apache-2.0 WITH LLVM-exception | cite the document; no notice obligation |
| `RaspberryPi4/Lib/mmu.pi4` | hardware-facts | rpi-armstub8 | BSD-3-Clause | cite the document; no notice obligation |
| `RaspberryPi4/Lib/mmu.pi4` | consulted | uboot-v2025.01 | GPL-2.0-or-later | cite the source; no notice obligation |
| `RaspberryPi4/Lib/mmu.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Lib/mmu_secondary.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Lib/neon.pi4` | consulted | mesa-24.3.4 | MIT | cite the source; no notice obligation; `licenses/Mesa-MIT.txt` retained as an acknowledgment |
| `Anvil/Network/net.pbi` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `Anvil/Network/net.pbi` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `Anvil/Network/net.pbi` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `Anvil/Network/net.pbi` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `Anvil/Crypto/pbkdf2.pbi` | reference-only | hostap | BSD-3-Clause | cite the document; no notice obligation |
| `Anvil/Crypto/pbkdf2.pbi` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `Anvil/Crypto/pbkdf2.pbi` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Lib/pcie.pi4` | consulted | linux-dt-bcm2711 | GPL-2.0 | cite the source; no notice obligation |
| `RaspberryPi4/Lib/pcie.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Lib/pcie.pi4` | consulted | uboot-v2025.01 | GPL-2.0-or-later | cite the source; no notice obligation |
| `RaspberryPi4/Lib/pcie.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Lib/pwm.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Lib/pwm.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Lib/pwm.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `Anvil/Crypto/rsa.pbi` | consulted | bearssl | MIT | cite the source; no notice obligation; `licenses/BearSSL-LICENSE.txt` retained as an acknowledgment |
| `Anvil/Crypto/rsa.pbi` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `RaspberryPi4/Lib/safety.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Lib/safety.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Lib/safety.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Lib/sdio.pi4` | consulted | broadcom-brcmfmac | ISC | cite the source; no notice obligation; `licenses/Broadcom-brcmfmac-ISC.txt` retained as an acknowledgment |
| `RaspberryPi4/Lib/sdio.pi4` | reference-only | cypress-fw | binary-redist-Cypress | cite the document; no notice obligation |
| `RaspberryPi4/Lib/sdio.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Lib/sdio.pi4` | consulted | linux-v6.12 | GPL-2.0 (per file) | cite the source; no notice obligation |
| `RaspberryPi4/Lib/sdio.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Lib/sdio.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `Anvil/Crypto/sha1.pbi` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `Anvil/Crypto/sha1.pbi` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `Anvil/Crypto/t0vm.pbi` | consulted | bearssl | MIT | cite the source; no notice obligation; `licenses/BearSSL-LICENSE.txt` retained as an acknowledgment |
| `Anvil/Network/tcp.pbi` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `RaspberryPi4/Lib/tftp.pi4` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `RaspberryPi4/Lib/tftp.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Lib/tftp.pi4` | consulted | uboot-v2025.01 | GPL-2.0-or-later | cite the source; no notice obligation |
| `RaspberryPi4/Lib/timer.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Lib/timer.pi4` | hardware-facts | rpi-armstub8 | BSD-3-Clause | cite the document; no notice obligation |
| `RaspberryPi4/Lib/timer.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Lib/timer.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Lib/touch_goodix.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Lib/touch_goodix.pi4` | consulted | linux-v6.12 | GPL-2.0 (per file) | cite the source; no notice obligation |
| `RaspberryPi4/Lib/touch_goodix.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Lib/uart.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Lib/uart.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Lib/uart.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Lib/uart.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Lib/usbmsc.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Lib/v3d.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Lib/v3d.pi4` | consulted | linux-v6.12 | GPL-2.0 (per file) | cite the source; no notice obligation |
| `RaspberryPi4/Lib/v3d.pi4` | consulted | mesa-24.3.4 | MIT | cite the source; no notice obligation; `licenses/Mesa-MIT.txt` retained as an acknowledgment |
| `RaspberryPi4/Lib/v3d.pi4` | reference-only | py-videocore6 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Lib/v3d.pi4` | hardware-facts | rpi-armstub8 | BSD-3-Clause | cite the document; no notice obligation |
| `RaspberryPi4/Lib/v3d.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `ArduinoQ/Examples/Diagnostics/NotBuilding/anvilqconprobe.unoq` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `ArduinoQ/Examples/Diagnostics/NotBuilding/anvilqcoreproof.unoq` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `ArduinoQ/Examples/Diagnostics/NotBuilding/anvilqefiprobe.unoq` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `ArduinoQ/Examples/Diagnostics/NotBuilding/anvilqsliprxprobe.unoq` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `ArduinoQ/Examples/Diagnostics/anvilqprobe.unoq` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/NotBuilding/pi4GicTimer.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/NotBuilding/pi4NeonLiar.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4DisplayProbe.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4DmaProbe.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4Dwc2Device.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4Dwc2Probe.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4Entropy.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4FbAsk.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4FbSettle.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4GenetProbe.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4HidOneShot.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4HidTiming.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4Install.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4MmuCycleDF.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4MmuState.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4NeonSurface.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4PcieProbe.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4PcieState.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4SdioProbe.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4SlowSpin.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4TftpProbe.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4Vl805Bar.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4WifiJoin.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4WifiScan.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Lib/v3d.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `Anvil/Graphics/V3D42/qpu_encode.pbi` | consulted | mesa-24.3.4 | MIT | cite the source; no notice obligation; `licenses/Mesa-MIT.txt` retained as an acknowledgment |
| `ArduinoQ/Examples/Diagnostics/NotBuilding/anvilqgpuprobe.unoq` | consulted | mesa-24.3.4 | MIT | cite the source; no notice obligation; `licenses/Mesa-MIT.txt` retained as an acknowledgment |
| `RaspberryPi4/Examples/Diagnostics/pi4NeonBox.pi4` | consulted | mesa-24.3.4 | MIT | cite the source; no notice obligation; `licenses/Mesa-MIT.txt` retained as an acknowledgment |
| `RaspberryPi4/Examples/Diagnostics/pi4NeonChrome.pi4` | consulted | mesa-24.3.4 | MIT | cite the source; no notice obligation; `licenses/Mesa-MIT.txt` retained as an acknowledgment |
| `RaspberryPi4/Examples/Diagnostics/pi4NeonGate.pi4` | consulted | mesa-24.3.4 | MIT | cite the source; no notice obligation; `licenses/Mesa-MIT.txt` retained as an acknowledgment |
| `RaspberryPi4/Examples/Diagnostics/pi4V3dAtlas.pi4` | consulted | mesa-24.3.4 | MIT | cite the source; no notice obligation; `licenses/Mesa-MIT.txt` retained as an acknowledgment |
| `RaspberryPi4/Examples/Diagnostics/pi4V3dClear.pi4` | consulted | mesa-24.3.4 | MIT | cite the source; no notice obligation; `licenses/Mesa-MIT.txt` retained as an acknowledgment |
| `RaspberryPi4/Examples/Diagnostics/pi4V3dCsd.pi4` | consulted | mesa-24.3.4 | MIT | cite the source; no notice obligation; `licenses/Mesa-MIT.txt` retained as an acknowledgment |
| `RaspberryPi4/Examples/Diagnostics/pi4V3dFbClear.pi4` | consulted | mesa-24.3.4 | MIT | cite the source; no notice obligation; `licenses/Mesa-MIT.txt` retained as an acknowledgment |
| `RaspberryPi4/Examples/Diagnostics/pi4V3dQpuAsm.pi4` | consulted | mesa-24.3.4 | MIT | cite the source; no notice obligation; `licenses/Mesa-MIT.txt` retained as an acknowledgment |
| `RaspberryPi4/Examples/Diagnostics/pi4V3dTex.pi4` | consulted | mesa-24.3.4 | MIT | cite the source; no notice obligation; `licenses/Mesa-MIT.txt` retained as an acknowledgment |
| `RaspberryPi4/Examples/Diagnostics/pi4V3dTfu.pi4` | consulted | mesa-24.3.4 | MIT | cite the source; no notice obligation; `licenses/Mesa-MIT.txt` retained as an acknowledgment |
| `RaspberryPi4/Examples/Diagnostics/pi4V3dTri.pi4` | consulted | mesa-24.3.4 | MIT | cite the source; no notice obligation; `licenses/Mesa-MIT.txt` retained as an acknowledgment |
| `Anvil/Graphics/V3D42/qpu_encode.pbi` | reference-only | py-videocore6 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4V3dCsd.pi4` | reference-only | py-videocore6 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4V3dQpuAsm.pi4` | reference-only | py-videocore6 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4V3dTri.pi4` | reference-only | py-videocore6 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Lib/wifi.pi4` | hardware-facts | broadcom-brcmfmac | ISC | cite the document; no notice obligation |
| `RaspberryPi4/Lib/wifi.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `Anvil/Net/wpa2sup.pbi` | hardware-facts | broadcom-brcmfmac | ISC | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4WifiJoin.pi4` | hardware-facts | broadcom-brcmfmac | ISC | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4WifiKey.pi4` | hardware-facts | broadcom-brcmfmac | ISC | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4WifiScan.pi4` | hardware-facts | broadcom-brcmfmac | ISC | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4WifiUp.pi4` | hardware-facts | broadcom-brcmfmac | ISC | cite the document; no notice obligation |
| `Anvil/Net/wpa2sup.pbi` | reference-only | cypress-fw | binary-redist-Cypress | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4WifiKey.pi4` | reference-only | cypress-fw | binary-redist-Cypress | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4WifiScan.pi4` | reference-only | cypress-fw | binary-redist-Cypress | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4WifiUp.pi4` | reference-only | cypress-fw | binary-redist-Cypress | cite the document; no notice obligation |
| `Anvil/Net/wpa2sup.pbi` | reference-only | hostap | BSD-3-Clause | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4WifiJoin.pi4` | reference-only | hostap | BSD-3-Clause | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4WifiKey.pi4` | reference-only | hostap | BSD-3-Clause | cite the document; no notice obligation |
| `Anvil/Net/wpa2sup.pbi` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `Anvil/Net/wpa2sup.pbi` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `Anvil/Net/wpa2sup.pbi` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `Anvil/Crypto/cmac.pbi` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `Anvil/Crypto/cmac.pbi` | protocol-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `Anvil/Crypto/kdf80211.pbi` | protocol-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `Anvil/Crypto/sae.pbi` | protocol-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `Anvil/Net/wifi_sae.pbi` | protocol-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `Anvil/Crypto/x25519.pbi` | consulted | bearssl | MIT | cite the source; no notice obligation; `licenses/BearSSL-LICENSE.txt` retained as an acknowledgment |
| `Anvil/Crypto/x25519.pbi` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `Anvil/Crypto/x509.pbi` | consulted | bearssl | MIT | cite the source; no notice obligation; `licenses/BearSSL-LICENSE.txt` retained as an acknowledgment |
| `Anvil/Crypto/x509_blob.pbi` | consulted | bearssl | MIT | cite the source; no notice obligation; `licenses/BearSSL-LICENSE.txt` retained as an acknowledgment |
| `tools/fixtures/t0vm/pemdec_blob.pi4` | consulted | bearssl | MIT | cite the source; no notice obligation; `licenses/BearSSL-LICENSE.txt` retained as an acknowledgment |
| `RaspberryPi4/Lib/xhci.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Lib/xhci.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Lib/xhci.pi4` | hardware-facts | rpi-armstub8 | BSD-3-Clause | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/NotBuilding/pi4GicProbe.pi4` | hardware-facts | rpi-armstub8 | BSD-3-Clause | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/NotBuilding/pi4GicTimer.pi4` | hardware-facts | rpi-armstub8 | BSD-3-Clause | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/NotBuilding/pi4NeonLiar.pi4` | hardware-facts | rpi-armstub8 | BSD-3-Clause | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/NotBuilding/pi4SmpWake.pi4` | hardware-facts | rpi-armstub8 | BSD-3-Clause | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4MmuState.pi4` | hardware-facts | rpi-armstub8 | BSD-3-Clause | cite the document; no notice obligation |
| `RaspberryPi4/Lib/xhci.pi4` | consulted | uboot-v2025.01 | GPL-2.0-or-later | cite the source; no notice obligation |
| `RaspberryPi4/Lib/xhci.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Monitor/anvil_fonts.pi4` | licensed-font-asset | dejavu-fonts | DejaVu/Bitstream Vera | generated font data; retain copyright and permission notice in `licenses/DejaVu-Fonts-LICENSE.txt`; exact data/declarations checked |
| `RaspberryPi4/Tests/Fixtures/dsi_panel_v1.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `ArduinoQ/Examples/Diagnostics/NotBuilding/anvilqefiprobe.unoq` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `ArduinoQ/Examples/Diagnostics/NotBuilding/anvilqgpuprobe.unoq` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `ArduinoQ/Examples/Diagnostics/NotBuilding/anvilqnetproof.unoq` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/NotBuilding/pi4GicProbe.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/NotBuilding/pi4GicTimer.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/NotBuilding/pi4HciProbe.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/NotBuilding/pi4HdmiAudioProbe.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4BootContainerSelfTest.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4DisplayProbe.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4DmaProbe.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4Dwc2Probe.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4FanSelfTest.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4SdioProbe.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Tests/Fixtures/dsi_panel_v1.pi4` | consulted | linux-v6.12 | GPL-2.0 (per file) | cite the source; no notice obligation |
| `RaspberryPi4/Tests/Fixtures/dsi_panel_v1.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Tests/dhcp_emitted_gate.pi4` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `RaspberryPi4/Tests/i2c_abort_resume_probe.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Tests/i2c_abort_resume_probe.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Tests/i2c_boot_trace_emitted_gate.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Tests/i2c_mcu_read_timeline_probe.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Tests/i2c_mcu_write_timeline_probe.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Tests/i2c_touch_recovery_probe.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Tests/pbkdf2_step_emitted_gate.pi4` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `ArduinoQ/Examples/Diagnostics/NotBuilding/anvilqefiprobe.unoq` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4AesSelfTest.pi4` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4TftpProbe.pi4` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4WifiJoin.pi4` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4WifiKey.pi4` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `RaspberryPi4/Tests/touch_goodix_compile.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `ArduinoQ/Examples/Diagnostics/NotBuilding/anvilqconprobe.unoq` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `ArduinoQ/Examples/Diagnostics/NotBuilding/anvilqcoreproof.unoq` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `ArduinoQ/Examples/Diagnostics/NotBuilding/anvilqgpuprobe.unoq` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `ArduinoQ/Examples/Diagnostics/anvilqprobe.unoq` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/NotBuilding/pi4Atomics.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/NotBuilding/pi4GicTimer.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/NotBuilding/pi4HciProbe.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/NotBuilding/pi4HdmiAudioProbe.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/NotBuilding/pi4HdmiAudioTone.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/NotBuilding/pi4TouchProbe.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4DisplayProbe.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4DmaProbe.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4Dwc2Device.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4Dwc2Probe.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4Entropy.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4FbAsk.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4HidOneShot.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4HidTiming.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4NeonChrome.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4SdioProbe.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4TftpProbe.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4V3dClear.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4V3dCsd.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4V3dIdent.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4WifiJoin.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Tests/touch_goodix_compile.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `ArduinoQ/Examples/Diagnostics/NotBuilding/anvilqdrbg.unoq` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `ArduinoQ/Examples/Diagnostics/NotBuilding/anvilqnetproof.unoq` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `ArduinoQ/Examples/Diagnostics/anvilqprobe.unoq` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/NotBuilding/pi4Atomics.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/NotBuilding/pi4GicProbe.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/NotBuilding/pi4NeonLiar.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/NotBuilding/pi4TouchProbe.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4AesSelfTest.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4DmaGate.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4DmaProbe.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4Dwc2Probe.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4Entropy.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4HidBudget.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4HidKeys.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4HidOneShot.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4HidSelfTest.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4HidTiming.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4HubWatch.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4Install.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4MmuState.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4OrderCost.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4PcieProbe.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4PcieState.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4UsbConfig.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4UsbDisk.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4UsbEnum.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4V3dTfu.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4Vl805Bar.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4WifiJoin.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4WifiKey.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4WifiUp.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4XhciHw.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/pi4XhciSelfTest.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RockPi4C/Lib/cdn_dp.pbi` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RockPi4C/Lib/cru.pbi` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RockPi4C/Lib/cru.pbi` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RockPi4C/Lib/dma_pl330.pbi` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RockPi4C/Lib/gpu_probe.pbi` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RockPi4C/Lib/hdmi.pbi` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RockPi4C/Lib/hdmi.pbi` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RockPi4C/Lib/pmic.pbi` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RockPi4C/Lib/sdmmc.pbi` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RockPi4C/Lib/sdmmc.pbi` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RockPi4C/Lib/security.pbi` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RockPi4C/Lib/vop.pbi` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RockPi4C/Lib/vop.pbi` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RockPi4C/Lib/watchdog.pbi` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RockPi4C/Lib/watchdog.pbi` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Examples/Diagnostics/vulkanTriangleProofBody.pbi` | consulted | khronos-vulkan | Apache-2.0 OR MIT (registry) | specification read for the SPIR-V and Vulkan semantics the diagnostic exercises; cite; no code taken |
| `RaspberryPi4/Examples/Diagnostics/vulkanTripleResourceProof.pi4` | consulted | khronos-vulkan | Apache-2.0 OR MIT (registry) | specification read for the SPIR-V and Vulkan semantics the diagnostic exercises; cite; no code taken |
| `RockPi4C/Lib/dma_pl330.pbi` | hardware-facts | linux-dt-rk3399 | GPL-2.0-or-later OR MIT | cite the document; no notice obligation |
| `RockPi4C/Lib/gpu_probe.pbi` | hardware-facts | linux-dt-rk3399 | GPL-2.0-or-later OR MIT | cite the document; no notice obligation |
| `RockPi4C/Lib/hdmi.pbi` | hardware-facts | linux-dt-rk3399 | GPL-2.0-or-later OR MIT | cite the document; no notice obligation |
| `ArduinoQ/Board/hwtimer_q.unoq` | hardware-facts | linux-dt-qcm2290 | GPL-2.0-only OR BSD-2-Clause | cite the document; no notice obligation |
| `ArduinoQ/Board/hw_addr_q.unoq` | hardware-facts | linux-dt-qcm2290 | GPL-2.0-only OR BSD-2-Clause | cite the document; no notice obligation |
| `ArduinoQ/Board/hw_gpio_q.unoq` | hardware-facts | linux-dt-qcm2290 | GPL-2.0-only OR BSD-2-Clause | cite the document; no notice obligation |
| `ArduinoQ/Examples/Diagnostics/NotBuilding/anvilqgpuprobe.unoq` | hardware-facts | linux-dt-qcm2290 | GPL-2.0-only OR BSD-2-Clause | cite the document; no notice obligation |
| `ArduinoQ/Lib/geni_i2c.unoq` | hardware-facts | linux-dt-qcm2290 | GPL-2.0-only OR BSD-2-Clause | cite the document; no notice obligation |
| `ArduinoQ/Lib/tlmm.unoq` | hardware-facts | linux-dt-qcm2290 | GPL-2.0-only OR BSD-2-Clause | cite the document; no notice obligation |
| `Anvil/Bus/usb_core.pbi` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `Anvil/Core/readback.pbi` | protocol-facts | ietf-rfc | IETF specification | cite the document; no notice obligation |
| `Anvil/Core/readback.pbi` | interface-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `Anvil/Graphics/Vulkan/vk_ir.pbi` | consulted | khronos-vulkan | Apache-2.0 OR MIT (registry) | specification and registry read for SPIR-V physical layout, opcode values and enumerants; cite; no code taken |
| `Anvil/Storage/filesystem.pbi` | interface-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi3/Lib/framebuffer.pbi` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi3/Lib/lan9514_protocol.pbi` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi3/Lib/lan9514_protocol.pbi` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi3/Lib/mailbox.pbi` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi3/Lib/mailbox.pbi` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi3/Lib/sdhost.pbi` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi3/Lib/update_watchdog.pbi` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi3/Lib/usb_protocol.pbi` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Board/hw_mem.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Board/hw_mem.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Board/hw_usb.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Board/hw_usb.pi4` | hardware-facts | uboot-v2025.01 | GPL-2.0-or-later | cite the document; no notice obligation |
| `RaspberryPi4/Lib/core_accept.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Lib/hdmi_ddc.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | cite the document; no notice obligation |
| `RaspberryPi4/Lib/hdmi_ddc.pi4` | hardware-facts | linux-v6.12 | GPL-2.0 (per file) | cite the document; no notice obligation |
| `RaspberryPi4/Lib/mailbox.pi4` | hardware-facts | vendor-spec | vendor/standards document | cite the document; no notice obligation |
| `RaspberryPi4/Lib/usbmsc.pi4` | consulted | linux-v6.12 | GPL-2.0 (per file) | Linux's usb-storage reset/retry behaviour (usb_stor_reset_common, CSW retry) read and implemented independently; cite; no code taken |
| `RaspberryPi4/Tests/cyw43_rx_readiness_emitted_gate.pi4` | hardware-facts | broadcom-brcmfmac | ISC | cite the document; no notice obligation |

| `Anvil/Graphics/Vulkan/vk_surface.pbi` | consulted | khronos-vulkan | MIT (of Apache-2.0 OR MIT) | specification read for the five surface commands, revision, C structure member order and widths, two-call enumeration and owner rules; original implementation; registry acknowledgment and MIT text retained |


## Controlled mixed-font collision fixture, 27 October 2026

The independent rectangle/triangle test face uses A/B glyph IDs 36/37 to collide
with the existing embedded DejaVu face. DejaVu was read to select these IDs;
no outline, metrics, font tables or implementation were copied into this test
face. Its synthetic outlines and tables are generated independently. This new
consulted reference does not change any existing classification, project license,
font license, retained notice or publication-review status.

| Source file | Class | Reference | Reference license | Obligation |
| --- | --- | --- | --- | --- |
| `RaspberryPi4/Tests/Vulkan/neon_retained_probe_font.pbi` | reference-only | dejavu-fonts | DejaVu/Bitstream Vera | comparison of colliding glyph IDs only; independently constructed test face |


## Pinned registry retrieval, 27 October 2026

The upstream revision now records the commit resolved from the existing annotated
tag object. The release, byte-exact registry checksum, MIT election, notices,
license text and all existing runtime-source classifications are unchanged.

`tools/fetch_vulkan_registry.py` retrieves and verifies the external input using
upstream identity/location facts; it takes no implementation material and does
not vendor the XML. Python helpers are outside this inventory checker's tracked
runtime-source extension set, so no runtime-source classification was added.


## Unicode 17 uppercase character properties

The new text-uppercase helper uses normative character property values from
UnicodeData and unconditional SpecialCasing mappings, not Unicode implementation
code. Conversion, bounded preflight and lookup loops are independently written.
The generated constant table is Unicode data and retains its Unicode-3.0 notice
and license; it is not relabeled MIT. These consulted factual references are
recorded alongside the registry/specification facts above. No existing source
classification, class definition, licensed-code exception, refusal policy or
historical clearance changes. Locale tailoring and normalization are not claimed.

| Anvil file | Classification | Source | License | Evidence / obligation |
| --- | --- | --- | --- | --- |
| `Anvil/Graphics/neon_unicode_upper_data.pbi` | consulted | unicode-17.0.0 | Unicode-3.0 (character data) | Normative uppercase property constants emitted from pinned UnicodeData/SpecialCasing; the data is redistributed with Unicode-3.0 notice, not relicensed as MIT; no implementation code copied; retain `licenses/Unicode-Data-V3.txt` and the Unicode notice |
| `Anvil/Graphics/neon_text_upper.pbi` | consulted | unicode-17.0.0 | Unicode-3.0 (character data) | Default uppercase mapping behavior read from Unicode17 data documentation; original bounded two-pass conversion and lookup; normative constants owned by the separate licensed data header; retain `licenses/Unicode-Data-V3.txt` and the Unicode notice |
| `Anvil/Graphics/Tests/neon_text_upper_app.pbi` | consulted | unicode-17.0.0 | Unicode-3.0 (character data) | Normative mapping facts used for test expectations; all changed mappings and selected unchanged/invalid inputs; independently constructed fixture, not imported implementation code; retain `licenses/Unicode-Data-V3.txt` and the Unicode notice |

## Graphics citation and font asset correction, 28 October 2026

The following rows record citations already present in the sources. Pi 3
bring-up cites device-tree address/domain facts and Linux power-provider
behavior; its VC4 clear path cites packet layout and submission ordering.
The probe models those stated hardware responses. Pi 4 diagnostics cite
packet field widths and compute register/lane meanings. The registry generator
reads the pinned Khronos vocabulary; its existing notices remain in place.

The boot TrueType bytes and generated coverage tables are font assets, not
merely consulted references. Their data bytes, declarations and retained
license are checked against the reviewed identities in PROVENANCE.json.
LF and CRLF license text are treated identically so Git checkout settings
do not change the verdict. Only the two named DejaVu data files may use this class; executable code,
unclosed sections, changed data, changed declarations and missing or altered
license text refuse. The synthetic collision-test face merely compares glyph
IDs with DejaVu and is reference-only. No runtime source or asset bytes changed.
These inventory repairs do not grant publication clearance or waive other gaps.

| File | Class | Source | License | Obligation / evidence |
| --- | --- | --- | --- | --- |
| `RaspberryPi3/Lib/v3d.pi3` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | retain inline citation and existing source acknowledgment; no new implementation import |
| `RaspberryPi3/Lib/v3d.pi3` | consulted | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | retain inline citation and existing source acknowledgment; no new implementation import |
| `RaspberryPi3/Lib/vc4_render.pi3` | consulted | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | retain inline citation and existing source acknowledgment; no new implementation import |
| `RaspberryPi3/Tests/v3d_probe_gate.pi3` | hardware-facts | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | retain inline citation and existing source acknowledgment; no new implementation import |
| `RaspberryPi4/Examples/Diagnostics/pi4V3dInstancedPackets.pi4` | hardware-facts | mesa-24.3.4 | MIT | retain inline citation and existing source acknowledgment; no new implementation import |
| `RaspberryPi4/Examples/Diagnostics/vulkanNeonParticleCsdTwoGroupProof.pi4` | hardware-facts | mesa-24.3.4 | MIT | retain inline citation and existing source acknowledgment; no new implementation import |
| `tools/vulkan_registry_generator.pb` | consulted | khronos-vulkan | Apache-2.0 OR MIT; MIT elected | retain inline citation and existing source acknowledgment; no new implementation import |
| `RaspberryPi4/Monitor/anvil_boot_ttf.pi4` | licensed-font-asset | dejavu-fonts | DejaVu Fonts License (Bitstream Vera and Arev notices) | retain font copyright and permission notice; exact identity checked |

## Later board and protocol citations, 28 October 2026

These entries reconcile existing inline citations with the inventory. The
reviewed relationship and supporting source lines are retained in the board
provenance evidence. Generic device-tree, SD-host, Goodix and xHCI mentions
are reference-only where they name a component or comparison without citing
an implementation. Protocol and hardware fields are distinguished from
consulted behavior. No source citation, runtime code or firmware data changed.

Source IDs remain the existing citation-checker families, not a claim that
every file consulted the version in that family's historical snapshot. In
particular the RGA sources explicitly name Linux v6.1 and the 2017 alpha
patch; RP1 device-tree references are not BCM2711 register descriptions.
The exact inline references and the evidence notes control that distinction.
This inventory is not proof of independent authorship or publication clearance.
The Pi 5 adapted boot stub remains pending its source and notice review.

| File | Class | Source | License | Evidence / scope |
| --- | --- | --- | --- | --- |
| `Anvil/Core/dns_policy.pbi` | protocol-facts | ietf-rfc | IETF specification | independent resolver policy; RFC 7766 section 5 permits TCP as the first transport |
| `Anvil/Core/payload_net.pbi` | protocol-facts | ietf-rfc | IETF Trust legal provisions; protocol specifications | RFC 9293 close timing, RFC 1035 name limit and RFC 4343 case rules; retain existing citations/notices |
| `Anvil/Core/tls_client.pbi` | protocol-facts | ietf-rfc | IETF Trust legal provisions; protocol specifications | RFC 8446 maximum record size; retain existing citations/notices |
| `Anvil/Core/tls_roots.pbi` | protocol-facts | ietf-rfc | IETF Trust legal provisions; protocol specifications | RFC 4648 Base64 wire encoding; retain existing citations/notices |
| `Anvil/Net/a2dp.pbi` | protocol-facts | ietf-rfc | IETF Trust legal provisions; protocol specifications | RFC 3550 RTP header and timestamp fields; retain existing citations/notices |
| `Anvil/Core/tls_roots.pbi` | consulted | bearssl | MIT | Trust-anchor interface shape: subject DN and public key, compared with br_x509_trust_anchor; retain existing citations/notices |
| `Anvil/Core/tls_roots.pbi` | reference-only | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | Generic comparison to systems carrying a PEM root bundle; no kernel implementation reference; retain existing citations/notices |
| `Anvil/Graphics/Engine/GlUIChrome.pbi` | reference-only | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | The engine's own comments name Linux as a desktop system it is built and hosted on; no kernel source is cited or was read for this file |
| `Anvil/Graphics/Engine/GlUIFlutterPro.pbi` | reference-only | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | The engine's own comments name Linux as a desktop system it is hosted on; no kernel source is cited or was read for this file |
| `Anvil/Crypto/sha512.pbi` | protocol-facts | vendor-spec | vendor documentation; register and protocol facts are not copyrightable expression | FIPS 180-4 SHA-384/512 algorithm, constants and known-answer vectors; retain existing citations/notices |
| `Anvil/Net/hci.pbi` | reference-only | cypress-fw | binary-redist-Cypress | External firmware asset license/path reference; HCI source does not embed that firmware; retain existing citations/notices |
| `Anvil/Net/hci.pbi` | consulted | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | Pinned HCI transport, baud-change, pairing and controller command behavior; retain existing citations/notices |
| `Anvil/Net/l2cap.pbi` | consulted | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | Configuration response peer channel identifier behavior; retain existing citations/notices |
| `Anvil/Storage/nvme.pbi` | hardware-facts | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | nvme.h controller, queue and command definitions; retain existing citations/notices |
| `RaspberryPi3/Board/board.pi3` | reference-only | vendor-spec | vendor documentation; register and protocol facts are not copyrightable expression | SD host name in composition comments; no specific standards document cited; retain existing citations/notices |
| `RaspberryPi3/Board/hw_mod.pi3` | reference-only | vendor-spec | vendor documentation; register and protocol facts are not copyrightable expression | SD host name in module capability discussion; no specific standards document cited; retain existing citations/notices |
| `RaspberryPi3/Board/hwtimer.pi3` | reference-only | vendor-spec | vendor documentation; register and protocol facts are not copyrightable expression | SD host name in timing-seam rationale; no specific standards document cited; retain existing citations/notices |
| `RaspberryPi3/Board/storage.pi3` | reference-only | vendor-spec | vendor documentation; register and protocol facts are not copyrightable expression | SD host name in an initialization error; no specific standards document cited; retain existing citations/notices |
| `RaspberryPi3/Board/hw_addr.pi3` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | bcm2837.dtsi peripheral aperture and address boundaries; retain existing citations/notices |
| `RaspberryPi3/Board/hw_id.pi3` | reference-only | linux-dt-bcm2711 | GPL-2.0 | Generic firmware device-tree mention in identity output; retain existing citations/notices |
| `RaspberryPi3/Board/hw_id.pi3` | hardware-facts | vendor-spec | vendor documentation; register and protocol facts are not copyrightable expression | ARMv8.0-A architecture identity stated in board output; retain existing citations/notices |
| `RaspberryPi3/Board/memmap.pi3` | reference-only | linux-dt-bcm2711 | GPL-2.0 | Firmware device-tree handoff and reserved live range; no named upstream DTS excerpt; retain existing citations/notices |
| `RaspberryPi3/Board/pi3stubs.pi3` | reference-only | linux-dt-bcm2711 | GPL-2.0 | Firmware device-tree handoff and reserved live range; no named upstream DTS excerpt; retain existing citations/notices |
| `RaspberryPi3/Lib/mmu.pi3` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | bcm2837.dtsi physical peripheral boundaries; retain existing citations/notices |
| `RaspberryPi3/Lib/mmu.pi3` | hardware-facts | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | Pinned Linux device-tree register ranges cited with line numbers; retain existing citations/notices |
| `RaspberryPi3/Lib/mmu.pi3` | hardware-facts | vendor-spec | vendor documentation; register and protocol facts are not copyrightable expression | ARMv8 memory type and SCTLR cache/MMU semantics; retain existing citations/notices |
| `RaspberryPi3/Lib/sdio.pi3` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | bcm283x-rpi-wifi-bt.dtsi GPIO and pull configuration; retain existing citations/notices |
| `RaspberryPi3/Lib/sdio.pi3` | consulted | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | SDHCI register model, reset, retries, CIS parsing and bounded transfer behavior; retain existing citations/notices |
| `RaspberryPi3/Lib/wifi_bringup.pi3` | consulted | broadcom-brcmfmac | ISC | Firmware versus platform MAC-address selection behavior; retain existing citations/notices |
| `RaspberryPi3/Lib/wifi_bringup.pi3` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | Host compatible/reg and firmware MAC-address properties; retain existing citations/notices |
| `RaspberryPi3/Lib/wifi_bringup.pi3` | consulted | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | Host matching and selected CYW43 bring-up ordering; retain existing citations/notices |
| `RaspberryPi3/Lib/wifi_profile.pi3` | hardware-facts | broadcom-brcmfmac | ISC | Chip/revision bit masks and firmware basename table; retain existing citations/notices |
| `RaspberryPi3/Lib/wifi_profile.pi3` | reference-only | cypress-fw | binary-redist-Cypress | 43455 firmware basename only; no firmware data embedded; retain existing citations/notices |
| `RaspberryPi3/Lib/wifi_profile.pi3` | hardware-facts | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | Pinned sdio.c radio revision masks; retain existing citations/notices |
| `RaspberryPi3/Lib/wifi_rng.pi3` | consulted | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | RNG register map, warm-up and bounded first-enable/read behavior; retain existing citations/notices |
| `RaspberryPi3/Tests/cyw43_cm3_socram_gate.pi3` | hardware-facts | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | Expected CM3/D11 reset and memory-bank hardware sequence; retain existing citations/notices |
| `RaspberryPi3/Tests/wifi_bringup_gate.pi3` | hardware-facts | broadcom-brcmfmac | ISC | Expected firmware-address and NVRAM precedence behavior; test fixture uses production helpers; retain existing citations/notices |
| `RaspberryPi3/Tests/wifi_bringup_gate.pi3` | hardware-facts | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | Expected mac-address versus local-mac-address precedence; retain existing citations/notices |
| `RaspberryPi3/Tests/wifi_profile_gate.pi3` | hardware-facts | broadcom-brcmfmac | ISC | Expected 43430 radio revision masks; retain existing citations/notices |
| `RaspberryPi4/Board/hw_addr.pi4` | reference-only | linux-dt-bcm2711 | GPL-2.0 | Diagnostic says Pi 5 device-tree map is not read yet; retain existing citations/notices |
| `RaspberryPi4/Board/hw_led.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | Pinned bcm2711-rpi-4-b.dts GPIO42 ACT LED and polarity; retain existing citations/notices |
| `RaspberryPi4/Board/hw_led.pi4` | hardware-facts | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | Pinned bcm2711-rpi-4-b.dts GPIO42 ACT LED and polarity; retain existing citations/notices |
| `RaspberryPi4/Board/hw_pwm_rp1.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | Fan connector PWM polarity and 41566 ns period; retain existing citations/notices |
| `RaspberryPi4/Board/hw_spi.pi4` | interface-facts | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | Linux spi0 naming mapped to header pin/chip-select conventions; retain existing citations/notices |
| `RaspberryPi4/Examples/Diagnostics/pi5PcieDmaProof.pi4` | reference-only | vendor-spec | vendor documentation; register and protocol facts are not copyrightable expression | xHCI module/API name in a diagnostic composition; implementation referenced through the library; retain existing citations/notices |
| `RaspberryPi4/Examples/Diagnostics/pi5UsbSelfTest.pi4` | reference-only | vendor-spec | vendor documentation; register and protocol facts are not copyrightable expression | xHCI module/API name in a diagnostic composition; implementation referenced through the library; retain existing citations/notices |
| `RaspberryPi4/Lib/bt_uart.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | UART0 CTS/RTS pins, pulls, shutdown GPIO and supported speed; retain existing citations/notices |
| `RaspberryPi4/Lib/bt_uart.pi4` | consulted | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | Pinned UART bring-up and HCI controller power/baud lifecycle; retain existing citations/notices |
| `RaspberryPi4/Lib/dsi_dw.pi4` | consulted | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | Pinned DSI register/PHY configuration, mode timings and bounded status polling; retain existing citations/notices |
| `RaspberryPi4/Lib/dsi_panel_rpi7.pi4` | consulted | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | Panel power/backlight and TC358762 bridge register sequence; retain existing citations/notices |
| `RaspberryPi4/Lib/dsi_panel_rpi7.pi4` | reference-only | vendor-spec | vendor documentation; register and protocol facts are not copyrightable expression | Goodix panel named only to distinguish a different driver; retain existing citations/notices |
| `Anvil/Crypto/ecp.pbi` | reference-only | bearssl | MIT | Comparison with existing i15 core explains why this separate wider implementation exists; retain existing citations/notices |
| `RaspberryPi4/Lib/gem.pi4` | consulted | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | PHY ID, auxiliary-control and skew-register behavior from cited PHY sources; retain existing citations/notices |
| `RaspberryPi4/Lib/gem.pi4` | protocol-facts | vendor-spec | vendor documentation; register and protocol facts are not copyrightable expression | IEEE 802.3 MDIO timing and latched link-status rules; retain existing citations/notices |
| `RaspberryPi4/Lib/gio.pi4` | hardware-facts | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | Pinned BRCMSTB GPIO register map and bank fields; retain existing citations/notices |
| `RaspberryPi4/Lib/gpio_rp1.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | RP1 device-tree GPIO addresses and pin facts; legacy classifier source ID; retain existing citations/notices |
| `RaspberryPi4/Lib/gpio_rp1.pi4` | consulted | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | RP1 pinctrl function-selection, field reset and refusal behavior; retain existing citations/notices |
| `RaspberryPi4/Lib/i2c_dw.pi4` | consulted | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | DesignWare register/FIFO model, timing fields and combined transfer behavior; retain existing citations/notices |
| `RaspberryPi4/Lib/i2c_dw.pi4` | reference-only | vendor-spec | vendor documentation; register and protocol facts are not copyrightable expression | Goodix named as a combined-transfer consumer; no separate datasheet excerpt; retain existing citations/notices |
| `RaspberryPi4/Lib/led_act.pi4` | hardware-facts | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | Pinned BCM2712 LED GPIO assignment and active-low polarity; retain existing citations/notices |
| `RaspberryPi4/Lib/rp1_pwm.pi4` | hardware-facts | linux-dt-bcm2711 | GPL-2.0 | RP1 device-tree connector polarity, tach offset and clock configuration; legacy classifier source ID; retain existing citations/notices |
| `RaspberryPi4/Lib/rp1_pwm.pi4` | consulted | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | Pinned clock/PWM register facts and PWM fan duty/polarity behavior; retain existing citations/notices |
| `RaspberryPi4/Lib/rtc_fw.pi4` | hardware-facts | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | RTC mailbox tag numbers and two-word request/response layout; retain existing citations/notices |
| `RaspberryPi4/Lib/safety.pi4` | hardware-facts | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | BCM2712 power/reset register aperture corroborated by pinned bcm2835-pm.c; retain existing citations/notices |
| `RaspberryPi4/Lib/spi_dw.pi4` | consulted | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | DW SSI register fields, FIFO-depth detection and chip-select/divisor behavior; retain existing citations/notices |
| `Anvil/Crypto/tls13_hs.pbi` | reference-only | bearssl | MIT | Explicit absence of BearSSL TLS 1.3 used to explain independent prior-family implementation; retain existing citations/notices |
| `Anvil/Crypto/tls13_hs.pbi` | protocol-facts | ietf-rfc | IETF Trust legal provisions; protocol specifications | RFC 8446 protocol, RFC 8448 known-answer trace and RFC 9001 sections 4/6/8 QUIC handshake interface; retain existing citations/notices |
| `Anvil/Crypto/tls13_record.pbi` | reference-only | bearssl | MIT | Explicit absence of BearSSL TLS 1.3 used to explain independent prior-family implementation; retain existing citations/notices |
| `Anvil/Crypto/tls13_record.pbi` | protocol-facts | ietf-rfc | IETF Trust legal provisions; protocol specifications | RFC 8446 protocol and RFC 8448 known-answer trace; retain existing citations/notices |
| `RaspberryPi4/Lib/usbserial.pi4` | reference-only | vendor-spec | vendor documentation; register and protocol facts are not copyrightable expression | xHCI public transport names; per-device protocol implementation is separate; retain existing citations/notices |
| `RaspberryPi4/Lib/wifi.pi4` | consulted | hostap | BSD-3-Clause | hostap 2.10 retransmit timing and authenticator behavior; retain existing citations/notices |
| `RaspberryPi5/Board/board.pi4` | reference-only | linux-dt-bcm2711 | GPL-2.0 | Generic device-tree address diagnostic text; retain existing citations/notices |
| `RockPi4C/Lib/rga_text.pbi` | consulted | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | RGA command/page-table layout and crop constraints from named Linux sources; retain existing citations/notices |
| `RockPi4C/Tests/mali_fragment_clear_payload.rockpi4c` | consulted | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | Panfrost reset, power, address-space and completion ordering in the cited source; retain existing citations/notices |
| `RockPi4C/Tests/mali_fragment_clear_payload.rockpi4c` | hardware-facts | mesa-24.3.4 | MIT | Midgard v5 job/descriptor field layout; legacy Mesa source ID, exact reference is inline; retain existing citations/notices |
| `RockPi4C/Tests/mali_fragment_pitched_tile_payload.rockpi4c` | consulted | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | Panfrost reset, power, address-space and completion ordering in the cited source; retain existing citations/notices |
| `RockPi4C/Tests/mali_fragment_pitched_tile_payload.rockpi4c` | hardware-facts | mesa-24.3.4 | MIT | Midgard v5 job/descriptor field layout; legacy Mesa source ID, exact reference is inline; retain existing citations/notices |
| `RockPi4C/Tests/mali_rga_scanout_payload.rockpi4c` | consulted | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | Panfrost reset, power, address-space and completion ordering in the cited source; retain existing citations/notices |
| `RockPi4C/Tests/mali_rga_scanout_payload.rockpi4c` | hardware-facts | mesa-24.3.4 | MIT | Midgard v5 job/descriptor field layout; legacy Mesa source ID, exact reference is inline; retain existing citations/notices |
| `RockPi4C/Tests/mali_rga_visible_payload.rockpi4c` | consulted | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | Panfrost reset, power, address-space and completion ordering in the cited source; retain existing citations/notices |
| `RockPi4C/Tests/mali_rga_visible_payload.rockpi4c` | hardware-facts | mesa-24.3.4 | MIT | Midgard v5 job/descriptor field layout; legacy Mesa source ID, exact reference is inline; retain existing citations/notices |
| `RockPi4C/Tests/mali_write_value_payload.rockpi4c` | consulted | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | Panfrost reset, power, address-space and completion ordering in the cited source; retain existing citations/notices |
| `RockPi4C/Tests/mali_write_value_payload.rockpi4c` | hardware-facts | mesa-24.3.4 | MIT | Midgard v5 job/descriptor field layout; legacy Mesa source ID, exact reference is inline; retain existing citations/notices |
| `RockPi4C/Tests/rga_alpha_probe_payload.rockpi4c` | consulted | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | RGA command/page-table sequence and pixel/channel fields; inline reference names v6.1 and 2017 alpha-field patch; retain existing citations/notices |
| `RockPi4C/Tests/rga_private_10x16_copy_payload.rockpi4c` | consulted | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | RGA command/page-table sequence and pixel/channel fields; inline reference names v6.1; retain existing citations/notices |
| `RockPi4C/Tests/rga_private_16_copy_payload.rockpi4c` | consulted | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | RGA command/page-table sequence and pixel/channel fields; inline reference names v6.1; retain existing citations/notices |
| `RockPi4C/Tests/rga_private_copy_payload.rockpi4c` | consulted | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | RGA command/page-table sequence and pixel/channel fields; inline reference names v6.1; retain existing citations/notices |
| `RockPi4C/Tests/rga_strided_cell_payload.rockpi4c` | consulted | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | RGA command/page-table sequence and pixel/channel fields; inline reference names v6.1; retain existing citations/notices |
| `RockPi4C/Tests/rga_readonly_payload.rockpi4c` | hardware-facts | linux-dt-rk3399 | GPL-2.0-or-later OR MIT | rk3399.dtsi RGA address/domain facts; retain existing citations/notices |
| `RockPi4C/Tests/rga_readonly_payload.rockpi4c` | hardware-facts | linux-v6.12 | GPL-2.0-only or GPL-2.0-or-later, per file | Read-only reachability prerequisites from clock, power-domain and register definitions; retain existing citations/notices |


### Pi 5 boot-stub source and notice review

The previously pending stub declares two implementation sources: the adapted
Raspberry Pi armstub and the pinned BCM2712 Trusted Firmware-A setup. Both
are now explicitly licensed-adaptation. The inherited full notice and the
TF-A source copyright notices/terms are retained. This extends the existing
boot-stub policy to the exact Pi 5 file and its two named sources; it does not
permit arbitrary implementation imports. Required copyrights and full license
hashes are enforced for every permitted boot-stub adaptation. The existing
Pi 3/Pi 4 pairs still pass under that stronger check. Instruction/directive
text is unchanged; no new board execution or boot claim follows.

| File | Class | Source | License | Evidence / scope |
| --- | --- | --- | --- | --- |
| `RaspberryPi5/Board/armstub8-2712.asm` | reference-only | linux-dt-bcm2711 | GPL-2.0 | generic firmware device-tree handoff mention |
| `RaspberryPi5/Board/armstub8-2712.asm` | hardware-facts | vendor-spec | vendor/standards document | ARMv8.2 register semantics |
| `RaspberryPi5/Board/armstub8-2712.asm` | licensed-adaptation | rpi-armstub8 | BSD-3-Clause | inherited adapted startup; full source copyright, conditions and disclaimer retained |
| `RaspberryPi5/Board/armstub8-2712.asm` | licensed-adaptation | rpi-tfa-bcm2712 | BSD-3-Clause | pinned platform/A76 setup and erratum sequence; required notices and full terms retained |

| `RaspberryPi4/Lib/safety.pi4` | hardware-facts | rpi-tfa-bcm2712 | BSD-3-Clause | BCM2712 reset register base and watchdog write ordering, corroborated by rpi_hw.h and rpi5_pm.c; no new source import |


| `Anvil/Crypto/drbg.pbi` | consulted | bearssl | MIT | Shared algorithm extracted unchanged; original citations retained in RaspberryPi4/Lib/drbg.pi4 |
| `Anvil/Crypto/drbg.pbi` | hardware-facts | vendor-spec | vendor/standards document | Retained seed-strength and security-standard facts; no notice obligation |

| `Anvil/Crypto/drbg_entropy.pbi` | hardware-facts | vendor-spec | vendor/standards document | Retained SP 800-90A automatic seeding contract; original citations remain in RaspberryPi4/Lib/drbg.pi4 |

| `Anvil/Network/web_response.pbi` | protocol-facts | ietf-rfc | RFC 9112 sections 4–8; RFC 9110 sections 5, 6, 8 | cite the document; no copied implementation |
| `Anvil/Network/web_request.pbi` | protocol-facts | ietf-rfc | RFC 9110 sections 7–9; RFC 9112 sections 3, 6, 7 | cite the document; no copied implementation |
| `Anvil/Network/web_redirect.pbi` | protocol-facts | ietf-rfc | RFC 3986 section 5; RFC 9110 sections 9.2 and 15.4 | cite the document; no copied implementation |
| `Anvil/Network/web_inflate.pbi` | protocol-facts | ietf-rfc | RFC 1951 sections 3.1 and 3.2 | cite the document; no copied implementation |
| `Anvil/Network/web_content.pbi` | protocol-facts | ietf-rfc | RFC 1950, RFC 1951, RFC 1952 | cite the document; no copied implementation |

| `Anvil/Network/websocket_frame.pbi` | protocol-facts | ietf-rfc | RFC 6455 sections 4–8 | cite the document; no copied implementation |
| `Anvil/Network/web_event_stream.pbi` | protocol-facts | whatwg-html | HTML Standard 9.2, server-sent events | independently implemented from the wire contract; no copied implementation |
| `Anvil/Network/websocket_handshake.pbi` | protocol-facts | ietf-rfc | RFC 6455 sections 4–8 | cite the document; no copied implementation |
| `Anvil/Network/websocket_client.pbi` | protocol-facts | ietf-rfc | RFC 6455 sections 4–8 | cite the document; no copied implementation |

| `Anvil/Network/web_credentials.pbi` | protocol-facts | ietf-rfc | RFC 7617 section 2, RFC 6750 section 2.1 | independently implemented wire values; no copied code |
| `Anvil/Network/web_form.pbi` | protocol-facts | whatwg-url | WHATWG URL section 5.2 | independently implemented field serialization; no copied code |

| `Anvil/Network/web_cookie_date.pbi` | protocol-facts | ietf-rfc | RFC 6265 section 5.1.1 | independent cookie-date parser and Gregorian conversion |
| `Anvil/Network/web_cookies.pbi` | protocol-facts | ietf-rfc | RFC 6265 sections 5.1-5.4; draft-ietf-httpbis-rfc6265bis-22 (work in progress) | independently implemented storage and selected scope/prefix/SameSite rules; no copied code |

| `Anvil/Crypto/bignum_job.pbi` | consulted | bearssl | existing shared arithmetic | resumable scheduling around the existing verified arithmetic; original license retained |

| `Anvil/Crypto/ecdsa_job.pbi` | consulted | bearssl | existing shared arithmetic | resumable scheduling around the existing verified arithmetic; original license retained |

| `Anvil/Crypto/ecp_job.pbi` | reference-only | bearssl | existing shared arithmetic | resumable scheduling around the existing verified arithmetic; original license retained |

| `Anvil/Crypto/rsa_job.pbi` | consulted | bearssl | MIT | original notice retained in licenses/BearSSL-LICENSE.txt |
| `Anvil/Crypto/x25519_job.pbi` | consulted | bearssl | MIT | original notice retained in licenses/BearSSL-LICENSE.txt |
| `Anvil/Crypto/x25519_job.pbi` | protocol-facts | ietf-rfc | IETF specification | RFC 7748 scalar clamping |

| `Anvil/Network/ipv6_address.pbi` | protocol-facts | ietf-rfc | IETF specification | RFC 4291 address notation; RFC 5952 hexadecimal formatting |
| `Anvil/Network/ipv6_packet.pbi` | protocol-facts | ietf-rfc | IETF specification | RFC 8200 packet/extension layout; RFC 5095 unknown routing semantics |

| `Anvil/Network/internet_checksum.pbi` | protocol-facts | ietf-rfc | IETF specification | RFC 1071 sum/fold; extracted unchanged from the existing IPv4 implementation |

| `Anvil/Network/ipv6_neighbor.pbi` | protocol-facts | ietf-rfc | IETF specification | RFC 4861 neighbor discovery validity and wire messages; RFC 6980 fragment refusal |

| `Anvil/Network/ipv6_reachability.pbi` | protocol-facts | ietf-rfc | IETF specification | RFC 4861 sections 7.2 and 7.3; independently implemented reachability state and timers |

| `Anvil/Crypto/gcm_job.pbi` | consulted | bearssl | MIT | Bounded orchestration of existing AES/GHASH primitives; existing BearSSL acknowledgment retained |
| `Anvil/Crypto/gcm_job.pbi` | protocol-facts | vendor-spec | NIST specification | SP 800-38D sections 7.1 and 7.2, bounded 96-bit-IV encryption and authenticated decryption before plaintext release; no specification prose copied |

| `Anvil/Network/ipv6_endpoint.pbi` | protocol-facts | ietf-rfc | IETF specification | RFC 4862 section 5.4 DAD, RFC 4861 section 7.2.4 neighbor replies, RFC 4443 section 4.2 echo; independently implemented endpoint |

| `Anvil/Network/ipv6_mld.pbi` | protocol-facts | ietf-rfc | IETF specification | RFC 9777 sections 5 and 8, RFC 2710 section 3, RFC 3590 section 4; independently implemented MLD wire codec. |

| `Anvil/Network/ipv6_mld_policy.pbi` | protocol-facts | ietf-rfc | IETF specification | RFC 9777 sections 8.2.1 and 9.12; independently implemented interface compatibility and querier timing policy. |

| `Anvil/Network/ipv6_mld_group.pbi` | protocol-facts | ietf-rfc | IETF specification | RFC 9777 sections 6.1-6.3 and 8.2, RFC 2710 section 4; independently implemented any-source membership scheduler. |

| `Anvil/Net/cyw43_multicast.pbi` | interface-facts | broadcom-brcmfmac | ISC | firmware iovar shapes only; independently implemented |
| `Anvil/Net/cyw43_multicast.pbi` | interface-facts | linux-v6.12 | GPL-2.0 (per file) | firmware iovar shapes only; independently implemented |

| `Anvil/Network/ipv6_host.pbi` | protocol-facts | ietf-rfc | IETF specification | independent lifecycle composition; cite specifications |
| `Anvil/Core/ipv6_service.pbi` | protocol-facts | ietf-rfc | IETF specification | modified EUI-64 address facts; independent implementation |

| `Anvil/Network/ipv6_slaac.pbi` | protocol-facts | ietf-rfc | IETF specification | independent SLAAC lifetime policy; cite RFC 4861/4862 |

| `Anvil/Network/ipv6_rdnss.pbi` | protocol-facts | ietf-rfc | IETF specification | independent RDNSS option decoder; RFC 8106 sections 5.1 and 5.3.1 |
| `Anvil/Network/ipv6_rdnss_list.pbi` | protocol-facts | ietf-rfc | IETF specification | independent scoped RDNSS lifetime repository; RFC 8106 sections 5.1 and 6 |
| `Anvil/Network/ipv6_router.pbi` | protocol-facts | ietf-rfc | IETF specification | independent RA copy-out codec; cite RFC 4861 |

| `Anvil/Network/ipv6_default_routers.pbi` | protocol-facts | ietf-rfc | IETF specification | independent default-router policy; cite RFC 4861/4191 |

| `Anvil/Network/ipv6_prefix_list.pbi` | protocol-facts | ietf-rfc | IETF specification | independent on-link prefix list; cite RFC 4861 |

| `Anvil/Network/ipv6_address_owner.pbi` | protocol-facts | ietf-rfc | IETF specification | SLAAC lifetime and DAD owner; cite RFC 4862 |

| `Anvil/Network/ipv6_neighbor_owner.pbi` | protocol-facts | ietf-rfc | IETF specification | neighbor resolution and queued NUD owner; cite RFC 4861 |

| `Anvil/Network/ipv6_tcp.pbi` | protocol-facts | ietf-rfc | IETF specification | TCP IPv6 wire boundary; RFC 8200 and RFC 9293 |

| `Anvil/Network/ipv6_source.pbi` | protocol-facts | ietf-rfc | IETF specification | source comparison for assigned public addresses; RFC 6724 |
| `docs/evidence/anvil-ipv6-20261030/client452/client-regression639/proof.pi4` | protocol-facts | ietf-rfc | IETF specification | Generated HTTP/IPv6 protocol test source |
| `docs/evidence/anvil-ipv6-20261030/client452/url634/proof.pi4` | protocol-facts | ietf-rfc | IETF specification | Generated HTTP/IPv6 protocol test source |
| `docs/evidence/anvil-ipv6-20261030/dns653/proof.pi4` | protocol-facts | ietf-rfc | IETF specification | Generated DNS codec/cache qualification source |
| `docs/evidence/anvil-ipv6-20261030/resolver453/cache665/proof.pi4` | protocol-facts | ietf-rfc | IETF specification | Generated typed DNS owner/cache qualification source |
| `docs/evidence/anvil-ipv6-20261030/resolver453/pending669/proof.pi4` | protocol-facts | ietf-rfc | IETF specification | Generated typed DNS owner/cache qualification source |
| `docs/evidence/anvil-ipv6-20261030/web455/webreg686/proof.pi4` | protocol-facts | ietf-rfc | IETF specification | Generated HTTP lifecycle regression source |
| `docs/evidence/anvil-ipv6-20261030/tls458/pool737/proof.pi4` | protocol-facts | ietf-rfc | IETF specification | Shared TLS/HTTP physical lifecycle proof |
| `docs/evidence/anvil-ipv6-20261030/tls458/tlsdial742/proof.pi4` | protocol-facts | ietf-rfc | IETF specification | Shared TLS/HTTP physical lifecycle proof |
| `docs/evidence/anvil-ipv6-20261030/tls458/web738/proof.pi4` | protocol-facts | ietf-rfc | IETF specification | Shared TLS/HTTP physical lifecycle proof |

| `Anvil/Network/h2_frame.pbi` | protocol-facts | ietf-rfc | IETF specification | RFC 9113 sections 3.4, 4 and 6; independently implemented incremental frame header decoder, bounded writer and connection preface. |
| `Anvil/Network/quic_wire.pbi` | protocol-facts | ietf-rfc | IETF specification | RFC 9000 sections 16/17 and RFC 9001 section 5.4.2; independently written integers, untrusted packet boundaries, packet-number reconstruction and outgoing long headers. No implementation copied. |
| `Anvil/Network/quic_crypto.pbi` | protocol-facts | ietf-rfc | IETF specification | RFC 9001 sections 5.1-5.4 and 5.8; independently written Initial/traffic key derivation, AES-128-GCM packet protection, header masks, authenticated reserved-bit handling and Retry integrity, composed from existing shared crypto. No implementation copied. |
| `Anvil/Network/quic_parameters.pbi` | protocol-facts | ietf-rfc | IETF specification | RFC 9000 sections 4.6, 7.3, 7.4 and 18.2; independently written bounded transport-parameter parsing, role/value validation and connection-ID binding. No implementation copied. |

| `Anvil/Network/hpack_tables.pbi` | protocol-facts | ietf-rfc | IETF specification | RFC 7541 Appendices A/B static fields and Huffman codes, independently arranged into lookup tables; no implementation copied. |
| `Anvil/Network/hpack_decode.pbi` | protocol-facts | ietf-rfc | IETF specification | RFC 7541 sections 4-6; original bounded decoder, dynamic-table handling, integers, strings and padding validation. |

| `Anvil/Network/h2_client.pbi` | protocol-facts | ietf-rfc | IETF specification | RFC 9113 sections 3-8; original asynchronous GET connection engine, stream state, receive credit and response validation. |

| `Anvil/Network/h2_request.pbi` | protocol-facts | ietf-rfc | IETF specification | RFC 9113 sections 8.2/8.3 and RFC 7541 sections 5/6; original conversion of finalized WebRequest headers into bounded never-indexed HPACK fields. |

| `Anvil/Network/ipv6_udp.pbi` | protocol-facts | ietf-rfc | IETF specification | RFC 768 and RFC 8200 section 8.1; independently written UDP IPv6 framing using shared packet/checksum code. No implementation copied. |

| `Anvil/Network/quic_crypto_stream.pbi` | protocol-facts | ietf-rfc | IETF specification | RFC 9000 sections 7.5/19.6 and RFC 9001 section 4.1.3; independently written CRYPTO frame reader and bounded per-level receive reassembly. No implementation copied. |
| `Anvil/Network/quic_tls_receive.pbi` | protocol-facts | ietf-rfc | IETF specification | RFC 9001 section 4.1.3; independent receive-level handoff to existing TLS, exact accepted-byte consumption and terminal stream refusal. No implementation copied. |
| `Anvil/Network/quic_tls_send.pbi` | protocol-facts | ietf-rfc | IETF specification | RFC 9001 section 4.1.3; independent TLS output admission and retained CRYPTO handoff. No implementation copied. |
| `Anvil/Network/quic_application_frames.pbi` | protocol-facts | ietf-rfc | IETF specification | RFC 9000 sections 12.4 and 19; independent 1-RTT frame syntax and integer/length validation. No implementation copied. |
| `Anvil/Network/quic_handshake_frames.pbi` | protocol-facts | ietf-rfc | IETF specification | RFC 9000 sections 12.4/12.5 and 19.1/19.2/19.3/19.6/19.19; independent Initial/Handshake frame decoder and ACK range validation. No implementation copied. |
| `Anvil/Network/quic_application_state.pbi` | protocol-facts | ietf-rfc | IETF specification | RFC 9000 sections 12.3/13.1/13.2.5/18.2; application PN reservation, receipt tracking and ACK-delay scaling. No implementation copied. |
| `Anvil/Network/quic_packet_ack.pbi` | protocol-facts | ietf-rfc | IETF specification | RFC 9000 sections 13.1/13.2/19.3; shared receipt ranges, duplicate tracking and encoded application ACK delay. No implementation copied. |
| `Anvil/Network/quic_handshake_packet.pbi` | protocol-facts | ietf-rfc | IETF specification | RFC 9000 sections 12.3/13.1; independent authenticated-plaintext packet processing, duplicate discard and final receipt commit. No implementation copied. |
| `Anvil/Network/quic_handshake_receive.pbi` | protocol-facts | ietf-rfc | IETF specification | RFC 9001 section 5.5 and RFC 9000 sections 12.3/13.1; independent protected-packet admission and authenticated processing integration. No implementation copied. |
| `Anvil/Network/quic_handshake_sent.pbi` | protocol-facts | ietf-rfc | IETF specification | RFC 9000 sections 12.3/13.1/19.3 and RFC 9002 sections 4.1/6.4; independent sent-packet history and bounded ACK validation/application. No implementation copied. |
| `Anvil/Network/quic_crypto_send.pbi` | protocol-facts | ietf-rfc | IETF specification | RFC 9000 sections 13.3/19.6 and RFC 9001 section 4.1.3; independent outgoing CRYPTO retention and frame writer. No implementation copied. |

| `Anvil/Network/quic_peer_ids.pbi` | protocol-facts | ietf-rfc | IETF specification | RFC9000 sections5.1/19.15; independent peer CID ownership, duplicates, retirement floor and ACK-based record reclamation. No implementation copied. |

| `Anvil/Graphics/Vulkan/vk_older_pipeline.pbi` | consulted | khronos-vulkan | MIT (of Apache-2.0 OR MIT) | Normative framebuffer RGB/alpha factor semantics; independently written exact-equation validation, no implementation code copied. |
| `Anvil/Graphics/Vulkan/vk_backend_software.pbi` | consulted | khronos-vulkan | MIT (of Apache-2.0 OR MIT) | Normative framebuffer RGB/alpha blend equations; independently written bounded integer arithmetic and single-round UNORM8 output, no implementation code copied. |
