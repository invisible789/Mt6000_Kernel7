# Branch 7.4-rc: GL-MT6000 on Linux 7.4-rc7 with current OpenWrt main - experimental

**Release candidate kernel.** Builds on `main` (Linux 7.3.8) stay the ones to run day to day; this branch moves the whole
base forward. Logs go to `ci-logs-dry-7.4-rc` / `ci-logs-build-7.4-rc`, the artifact is
`gl-mt6000-openwrt-linux74rc-bridge-offload`.

**Base (2026-12-17):** OpenWrt main `92233a14503ac4368f3dab1fca11305ea90ec588` (2026-12-17; first 7.4-rc7 build was on
`158e6c0`, 2026-12-13), with:
- `patches/01-openwrt-c3911ed-linux-7.4-rc7.patch`: the HP Z240 `7.4_Rc_Releases` patch, unchanged (Linux 7.3 + 7.4-rc7
  generic support; Julius `kernel-7.3-generic-next` + the 7.4 port). It applies cleanly to `92233a1`.
- `patches/02-mt6000-bridge-offload-mediatek-7.4.patch`: everything else, as one tree diff:
  - OpenWrt PR #24038 (L2 bridge offload, head `5df179eee9f`): its 10 commits picked onto the base; the last one only
    refreshes 6.18 patches and its 3 conflicts were resolved to main.
  - bridge offload on 7.4: `pending-7.4/675-01..12,14,15` and `hack-7.4/651` from the 7.3 port. `675-02` keeps the
    upstream 7.4 bridge conntrack fix (a conntrack template is reset on invalid IP frames); `675-04` follows 7.4's
    `READ_ONCE()` VLAN flag reads.
  - generic MediaTek-side patches the x86 patch leaves out, restored from the 7.3 build: the phylink PCS series `737-01..13`
    (`737-03` and `737-08` ported to 7.4's `phylink_destroy()`), `738-01`, the MxL862xx 802.1Q tagger `760-10..15` and
    `795-08` (tag value 37: 7.4 took 36 for KS8995; `795-09` needs it to compile). Left out on 7.4 as not MT6000:
    RTL8261 `721-01/02` `742` `743`, jffs2 `140/141`, `203-kallsyms_uncompressed`, SPI-NOR `485`, LED netdev `835-*`,
    and `hack-7.4/967-39` (YT922x TX offload; it needs the YT922x DSA series, which 7.4 does not carry). `482` (GD25Q512) sets
    its 4-byte opcodes in 7.4's SPI-NOR fixup table (7.4 moved `fixup_flags` out of `struct flash_info`).
  - main's MediaTek fixes of 2026-12-13 carried to 7.4: `tag_mtk` frees no skb twice after a failed padding (`705`); the
    upstream `mtk_wed` double free fix (`backport-7.4/738-v7.5`) replaces pending `798` and `799-01`, with main's `794`,
    `797-01` and `797-02`. Already in 7.4-rc7: the `mtk_eth_soc` RX DMA address fix, the MT7530 ATC/VTCR read errors, the
    LynxI BPI-R3 SerDes fix.
  - mediatek filogic 7.4: `patches-7.4`, `files-7.4`, `filogic/config-7.4` from the 7.3 port; `210`/`211` (mtk-cci
    devfreq) and `752` (MT7987 2.5G PHY) follow 7.4's `devm_kzalloc_obj()`. `901` (ARM cmdline override) is dropped and
    `hack-7.4/922` adds the generic `bootargs-override` as main did (`ef2bf4fa`). The whole kernel stack applies to
    `v7.4-rc7` with 0 failures.
  - Wi-Fi: what OpenWrt main ships: mt76 pending 2026-12-17 (`8ff5a5a`; mt7915 station removal vs polling, TWT
    stations kept on their entry, first fragment without a station dropped, bad-FCS frames kept out of station state) without our three 7.3-era reverts (main has the
    `txq.uc` wifi-scripts and the mac80211 parts they needed), main's mac80211 and hostapd, plus
    `mac80211/subsys/900` (repeated ADDBA request when the driver reorders, as in builds 2-6).
  - `mac80211/build/240`: backports 7.2 reads `netdev_hw_addr_list.count`, which 7.4 renamed (`778a262a6c69`); it now uses
    the `netdev_hw_addr_list_count()` accessor (defined for older kernels). The full build compiles mac80211 and mt76
    right after the kernel, so a Wi-Fi compile error shows early (`wifi-compile-errors.log`).
  - `filogic/config-7.4`: options new in 7.4 for other SoCs or platforms are switched off (`PINCTRL_MT6735/MT6858/MT6878`,
    `MTK_GPUEB_MBOX`, `MTK_MFG_PM_DOMAIN`, `ARM_RMM_RSI`, `NXP_IMX8QM_ERRATUM_ERR050104`, `NET_VENDOR_NEBULA_MATRIX`).
  - `include/kernel-build.mk` without `FAIL_ON_UNCONFIGURED` (symbols new in 7.4 take their default, listed in
    `new-kernel-symbols.txt`).
- From main for free: procd 2026-12-14 (hotplug takes kernel uevents only: GHSA-mj72-jhc6-x82j, GHSA-prm4-4v9v-r56r),
  apk 3.0.10, libiwinfo and ustream-ssl 2026-12-16, uclient 2026-12-14, dropbear 2026.95 (CVE-2026-146431, root
  `authorized_keys` check, P-521), dnsmasq security patches 016-036, ca-certificates 20261130, f2fs-tools 1.17.0,
  busybox 1.38.0-r7, netifd 2026-12-12, openssl 3.5.10.

The -rc tarball is a git.kernel.org snapshot (GitHub tag archive as fallback); CI computes its sha256 and writes it into
`kernel-7.4` (logged in `sources.txt`). `check.sh` (pre/src/post) checks all of the above.

---

# GL-MT6000: OpenWrt with Linux 7.3 + L2 bridge offload - experimental

GL-MT6000 (mediatek/filogic, MT7986) sysupgrade image on **Linux 7.3.7**, built the same way as the HP Z240 7.3 image
(`invisible789/Z240_Kernel7`): a pinned OpenWrt commit plus vendored patches, 7.3 as the testing kernel
(`CONFIG_TESTING_KERNEL=y`). It carries the same package set and the same L2 bridge offload (OpenWrt PR #24038) as
`invisible789/mt6000-main-bridge-offload-build` (6.18).

**Nothing here is supported by OpenWrt, and the MediaTek part is a self-made port.** OpenWrt and every fork I checked have no
MediaTek support for Linux 7.3 or 7.4, so patches-7.3 for mediatek was derived from patches-6.18 and checked by applying it to the real
7.3.7 source. It has **not been run on hardware**, and the CI result tells you whether it builds, not whether it boots. Keep the
working 6.18 image and a config backup; recovery is the MT6000 U-Boot web UI.

## Source
| Part | Pin |
|---|---|
| OpenWrt | `openwrt/openwrt` main `899e928421cf1f6c729db32fc10816720cc98f16` (2026-11-29), same base as the Z240 7.3 build |
| Kernel | 7.3.7 (`target/linux/generic/kernel-7.3`, added by patch 01, hash verified on download) |
| luci-app-temp-status | `gSpotx2f/luci-app-temp-status` `6d127817d92d758e35617620f9567a1336f5f8a5` |

`patches/` is applied in order by the workflow (`git apply` / `git am --3way` / `git apply`); applying all three to a fresh checkout of
the pin gives the tree that was tested locally.

1. `01-openwrt-899e928-linux-7.3.7.patch` - the Z240 patch: Linux 7.3 support for OpenWrt (from
   `JuliusBairaktaris/openwrt-ppe-nss`, branch `kernel-7.3-generic-next`, moved to 7.3.7; see the Z240 repo for details). It has no
   MediaTek support.
2. `02-bridge-offload-on-z240-base.mbox` - the 10 commits of OpenWrt PR #24038 (firewall4 bridge flowtable, kernel bridge
   offload, `kmod-nft-bridge`), rebased onto 1. They are still **6.18** patches (`pending-6.18`, `hack-6.18`).
3. `03-mediatek-filogic-linux-7.3.patch` - the port:
   - `KERNEL_TESTING_PATCHVER:=7.3` for mediatek; `filogic/config-7.3`; `files-7.3`; `patches-7.3`.
   - the bridge offload patches ported to 7.3 as `generic/pending-7.3/675-*` and `hack-7.3/651-*` (see below).
   - `include/kernel-build.mk`: `FAIL_ON_UNCONFIGURED` is no longer exported for the module build, so a kernel symbol that is new in
     7.3 and not set by OpenWrt's config takes its Kconfig default instead of aborting. The workflow lists those symbols in
     `new-kernel-symbols.txt`.
   - mac80211 backports: `linux/hex.h` for `mac_pton`, and the net namespace argument of `wireless_nlevent_flush()`
     (from `OpenWRT-fanboy/OpenW1700k` `kernel73`).

### What the mediatek 7.3 port changes relative to 6.18
`patches-7.3` is `patches-6.18` minus:
- 12 patches that 7.3.7 already contains (dosilicon spinand, pinctrl `ies_present`, DRM dma-device series, BPI-R4-Pro dts fixes, ...);
- patches that did not apply to 7.3.7 and are not needed for the MT6000: BPI-R4-Pro dts/overlays, DRM/HDMI, MT7981 dtsi completion,
  MT7988 dtsi completion and "enable WED" (`186`, `198`), AS21xx / EN8801SC / AN8855 PHY and DSA drivers, thermal LVTS irq/MT7987,
  panel, touchscreen binding, audio overlay, msdos OF partitions (`920`);
- `001`/`189`, which applied cleanly but duplicated code that 7.3.7 has.

One piece of `186` is kept: patch `841` defines the `cpufreq_calibration` efuse cell that patch `842` references
(otherwise every MT7988 board dtb would fail). The AN8855 / EN8801SC drivers and their config symbols are removed from
`files-7.3` and `config-7.3`.

Bridge offload on 7.3: the PR's patches expect the 6.18 netfilter forward-path API, which changed in 7.3, so they were adapted
(`dev_fwd_path` no longer counts the path entry, `nft_forward_info` has a single `dev`, flow tuple `out` has no `hw_ifidx`, DSA
and bridge VLAN handling changed). Patch `675-13` (`hw_ifidx`) is dropped and `675-15` and `hack-7.3/651` are new. A mistake in
this part would not show up in the build, only in forwarding behaviour; `check.sh` verifies the code shape, not the behaviour.

### Build 2 additions (on top of the first, verified 7.3.7 image)
- **mt76** updated from 2026-10-28 (`0936617`) to 2026-11-27 (`10be182`) of `openwrt/mt76`: 248 commits, 32 in mt7915
  (power-save sync state of mt7986/mt7981, rate updates of a sleeping station, SM power save mode, group-frame PN check,
  MCU retry/reset robustness, locking). Local patches `100`/`101` dropped (upstream in that version); `001` (hex.h) kept.
- MediaTek Ethernet/WED fixes from MediaTek's SDK, as carried by `pesa1234/openwrt` (`next-r4.14.1.rss.mtk`), unchanged file
  names in `patches-7.3`:
  `999-9925` TX DMA fragments < 16 bytes on every netsys version, `999-9921` spurious MDIO timeout,
  `999-9923` memory leak on page pool creation failure, `999-9920` per-MAC SGMII bit in the shared
  `ETHSYS_SYSCFG0` (reconfiguring one SGMII MAC no longer disturbs the other's link), `999-9916` WED busy poll 15 ms -> 1 ms,
  `999-9918` disable the WDMA port during a WED reset. The last two only act during Wi-Fi error recovery (L1 SER).
- Not taken from that tree: RSS/LRO/jumbo/NAPI/RX-buffer/SRAM-descriptor tuning (CPU path only; forwarding is in PPE/WED), the MediaTek SDK mt76/mac80211/hostapd patch sets, `999-9912` and
  `999-9914` (no description/author; 9914 changes the normal WED ring setup), the FDB roaming flowtable patch (`709`, to be
  ported separately) and the "newer" WO firmware (byte-identical to the current one apart from its build timestamp and CRC).

### Build 3 additions (branch `build3`, on top of build 2)
- mac80211 `subsys/515`: accept a repeated ADDBA request when the driver reorders. mt76 sets
  `SUPPORTS_REORDERING_BUFFER`, so mac80211 has no `tid_rx` and declined every repeated request with the same dialog token
  (`__ieee80211_start_rx_ba_session()`); the client then stopped aggregating on that TID. From OddBlueDog/openwrt
  (milkflint-25.12), carried by pesa1234 as `mtk/9999-05`.
- Not taken: pesa's `709` (flowtable teardown on bridge FDB roaming). PR #24038 already checks bridge flows against the FDB in the
  flowtable GC every second (`nf_br_fdb_valid_dst()`: a flow whose MAC moved to another port is torn down), and it deliberately
  keeps a flow whose FDB entry aged out, because offloaded packets do not refresh the FDB. 709 tears down on every FDB delete,
  including that ageing, so it would bounce active offloaded flows back to software every ageing period.

### Build 4 additions (branch `build4`, on top of build 3)
- Linux **7.3.8** (`target/linux/generic/kernel-7.3`). `backport-7.3/791` (tg3 31-bit DMA mask) dropped: it is in 7.3.8.
  All other generic and mediatek 7.3 patches apply unchanged. Julius's branches have moved to 7.4, so 7.3.x bumps are done here.
  The tarball hash `92e118f37ec9971bb20f91144cc5907fac4af7899f60109681ce2462e0e22eec` was taken in CI (run 47736043364) from
  kernel.org's PGP-signed `sha256sums.asc` (signature checked with the kernel.org autosigner key) and is now pinned in patch 03.
  The workflow still resolves a `@KERNEL_HASH_x_y_z@` placeholder the same way for future 7.3.x bumps.
- netifd updated to 2026-11-23 (from OpenWrt main): bridge takeover/restart, port VLAN sync on hotplug del, hotplug member cleanup.
- busybox security backports (from OpenWrt main): udhcpc short-packet crash (CVE-2026-88833), udhcp option 119 decode, nslookup
  overreads, tar symlink/hardlink escape (CVE-2026-108119), tar -v control characters, awk overread.
- The vendored patch 03 is renamed `03-mediatek-filogic-linux-7.3.patch` (it now carries the 7.3.x version too).

### Build 5 additions (branch `build5`, on top of build 4)
- **mt76** to `openwrt/mt76` master 2026-12-06 (`ddead0a`), 46 commits. For mt7915/MT7986: RX frames whose header gap lies past
  the linear data are dropped (was `BUG()` in `__skb_pull()` or a write before `skb->head`), a first fragment without an Ethernet
  header is dropped (was `skb_under_panic()`), out-of-bounds read in `mt7915_mac_add_txs`, NULL check in `mt76_tx`.
  Nobody upstream packages this commit: build 5 ran it with `PKG_MIRROR_HASH:=skip`, the workflow found the tarball identical to
  the git tree of the commit, and its sha256 `aab3c62d21269788605a21b6834996a3616137c907a8e8c8143e5e5db2075246` is now pinned.
  The integrity step stays for a future `skip`.
- **mac80211** `subsys/520`-`525`, from OpenWrt main (Felix Fietkau): decap offload off, and 802.3 / fast-xmit frames dropped,
  while a key is not in hardware (failed key upload: unprotected frames were accepted and forwarded, or sent in plaintext); key
  upload flag cleared on restart; queues woken when the device starts again after a failed reconfig; AP_VLAN tailroom counter.

### Build 6 additions (branch `build6`, on top of build 5)
- **mt76** to `openwrt/mt76` tag `pending-2026-12-08` (`e64dbfa`), the version OpenWrt main ships (a09ffc456d, same
  `PKG_MIRROR_HASH`): 159 commits over `ddead0a`, about 58 of them in mt7915 or the mt76 core. For MT7986:
  - stations in power save: Deauth/Disassoc held until the station wakes; 8 frames in flight for a dozing station instead of
    one per TXQ; TWT stations held at the WA frame limit (WA dropped the excess); TXQ scheduling on the station's own hw
  - RX search: a client moving between AP interfaces of the device (2.4 <-> 5 GHz) no longer has its EAPOL 2/4 matched to the
    old entry (4-way handshake stalled until hostapd removed the old station)
  - RX PN: protected Action frames forwarded by WM no longer dropped as replays; pairwise PN setup under `rx_lock`; group frames
    checked against their own key; BIP decided without reading a possibly freed key
  - VoW/ATF: firmware default DWRR levels (VO/VI had been given lower levels than BE/BK), VoW band of new interfaces sent again,
    settings and airtime weights kept over a full reset
  - resets: WED reset joins a pending MCU reset; state commands wait for their answer; device mutex in the 4-address and airtime
    ops; scan/ROC under the wiphy lock
  - CSA/BCC countdown continued after a template drop; CAC after an in-service state; RX channel from the RX descriptor; survey
    TX time negative step; TX status fields cleared; TWT teardown flow field
- Reverted (`package/kernel/mt76/patches/010`-`012`), as they need OpenWrt main parts this build does not carry:
  `14f7882a` (32 MiB TXQ memory limit left to main's wifi-scripts `txq.uc`; without it mac80211's 4 MiB default would apply),
  `5f64235a` (`NL80211_EXT_FEATURE_CSA_BEACON_UPDATE`), `7c9daa3c` (`ieee80211_rx_status.no_flow_learn`, mt7996 only).
- mt76 package: `CONFIG_MAC80211_DEBUGFS` defined with `PACKAGE_MAC80211_DEBUGFS` (main 789ea1cbe4), per-station debugfs files.

## Kernel modules
Official feeds have no kmods for this kernel; `apk add kmod-...` will not work on the flashed router. Add modules to
`mt6000.diffconfig` and rebuild.

## Run it
Actions -> "Build GL-MT6000 (OpenWrt + Linux 7.3 + L2 bridge offload)" -> Run workflow.

- **dry_run** (default on): sources, the three patches, feeds, `make defconfig`, pre-checks, host tools, download of all sources
  with hash verification, firewall4 and kernel `prepare` (every patch applied), kernel source checks, then a **real compile** (keep-going, so all compile errors are listed in one run) of
  `Image`, all mediatek dtbs and the modules with the Debian aarch64 cross compiler, and a compile of the GL-MT6000 dts. No
  toolchain build, no image.
- **dry_run off**: full build; the kernel is compiled first so a kernel failure shows up early; post-build checks; image uploaded as an
  artifact.
- **openwrt_ref**: change only together with new patches.

Logs of every run are published to the `ci-logs-dry` / `ci-logs-build` branch (including `new-kernel-symbols.txt`,
`kernel-smoke-errors.log` / `kernel-compile-errors.log`, `src-check.log`).

## Files
`mt6000.diffconfig` (device, packages, testing kernel), `check.sh` (pre/src/post checks), `patches/`,
`.github/workflows/build-mt6000-kernel7.yml`.
