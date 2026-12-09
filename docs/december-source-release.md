# WR6500 EU1.0 R89 — December developer source release

This release packages the public R89 code and documentation for the Cudy OpenWrt 21.02 / Linux 4.19.294 SDK. It includes the earlier NAND identification, Ethernet and Wi-Fi prototype sources, board notes, and build-host compatibility patches.

## December additions

- [Wi-Fi recovery service](../files/runtime/wr6500-wifiheal.sh) and [init script](../files/runtime/wr6500-wifiheal.init). The board-specific service monitors association and transmit counters and can restart the vendor authentication daemon or recover the transmit queue. During testing on one unit, 5 GHz on channel 36 at 20 MHz worked with the local service. The public version reads SSIDs from the unit's own hostapd configuration and leaves its regulatory domain as configured. It has been syntax checked; the edited version has not been retested on hardware.
- [WAN DHCP hook](../files/runtime/wr6500-dhcpc.sh). The hook updates the WAN lease without flushing the interface's addresses and routes on every renewal. The separate board-specific WAN-role helper is only available as a binary in the retained kit and is not included.

The runtime scripts are references for the tested vendor stack. The Wi-Fi service requires the matching vendor utilities, authentication daemon, radio module and existing local configuration. The recovery path depends on the exact-build transmit fix documented in [Wi-Fi bring-up](wifi-bringup.md). The release does not install or enable these scripts automatically.

## Build and verification references

Use the [Cudy GPL archive](https://drive.google.com/file/d/1HSkfoc-IUqcReapLygwi5dQpm-vvw1mW/view) as the vendor baseline. The [RAM boot notes](repeat-ram-boot.md) describe the public bench verification path, and the [Wi-Fi notes](wifi-bringup.md#build-outline) describe building the out-of-tree prototypes. The [host patches](../patches/host/) cover automake, libtool, yacc and OpenSSL 3 compatibility.

The release is a source archive. It contains no flashable image, proprietary binary, per-unit configuration, NAND dump or NAND-write procedure. A fresh end-to-end firmware rebuild has not been verified from this snapshot. The [OpenWrt forum update](https://forum.openwrt.org/t/cudy-wr6500-v1-0-r89-bcm6766-openwrt-porting-help/255609/8) records the hardware findings.
