"""Build-time patches for the vendored Xilinx lwIP port (lwip220).

Two things need fixing for this board / this hand-rolled build:

1. XEmacPs_SetMacAddress() lives in the prebuilt BSP archive and reads the MAC
   with 32-bit accesses.  lwIP keeps netif->hwaddr at a 2-byte-aligned offset
   inside struct netif, and an unaligned word load raises a data abort here
   (DFSR = alignment fault).  Hand the driver an aligned copy instead.

2. Diagnostics: report the PHY identity the port actually read, so a PHY that
   is not detected can be told apart from one that is detected but reports no
   link.
"""
import os
import shutil

PORT = (r"C:/AMDDesignTools/2026.1/Vitis/data/embeddedsw/ThirdParty/"
        r"sw_services/lwip220_v1_4/src/lwip-2.2.0/contrib/ports/xilinx/netif")
OUT = (r"C:/Users/Simon/Documents/Zynq/zynq7010_periph_demo/vitis/lwip_app/"
       r"build/patched")

os.makedirs(OUT, exist_ok=True)

MAC_OLD = "(void*)(netif->hwaddr)"
MAC_NEW = "mac_aligned((const unsigned char *)(netif->hwaddr))"

SPEED_OLD = 'xil_printf("link speed for phy address %d: %d\\r\\n", phy_addr, link_speed);'
# NB: this print lives in phy_setup_emacps(), where the vendor code spells the
# variable phy_identify (sic)
SPEED_NEW = ('xil_printf("link speed for phy address %d: %d (identity=0x%04X)\\r\\n", '
             'phy_addr, link_speed, phy_identify);')

for name in ("xemacpsif_hw.c", "xemacpsif.c", "xemacpsif_physpeed.c"):
    src_path = os.path.join(PORT, name)
    src = open(src_path, encoding="utf-8", errors="replace").read()
    new = src
    n_mac = new.count(MAC_OLD)
    new = new.replace(MAC_OLD, MAC_NEW)
    # MDEN must be on before PHY detection, but XEmacPs_CfgInitialize()'s
    # internal reset clears it and Start() (which would set it) only runs
    # afterwards -> every MDIO read returned stale register content.
    mden_anchor = "\tXEmacPs_SetMdioDivisor(xemacpsp, MDC_DIV_224);"
    mden_fix = ("\t/* MDEN must be on before PHY detection */\n"
                "\tXEmacPs_WriteReg(xemacpsp->Config.BaseAddress, XEMACPS_NWCTRL_OFFSET,\n"
                "\t\t\t XEmacPs_ReadReg(xemacpsp->Config.BaseAddress, XEMACPS_NWCTRL_OFFSET) |\n"
                "\t\t\t XEMACPS_NWCTRL_MDEN_MASK);\n"
                + "\tXEmacPs_SetMdioDivisor(xemacpsp, MDC_DIV_32);\n")
    n_mden = new.count(mden_anchor)
    if n_mden:
        new = new.replace(mden_anchor, mden_fix, 1)

    # PHY detection in this port returns 0 when its own identity read fails,
    # and XEmacPs_SetOperatingSpeed(0) trips an Xil_Assert (infinite loop).
    # Clamp to a legal speed so the MAC still comes up for testing.
    spd_old = "\tXEmacPs_SetOperatingSpeed(xemacpsp, link_speed);"
    spd_new = ("\tif ((link_speed != 10) && (link_speed != 100) && (link_speed != 1000)) {\n"
               "\t\txil_printf(\"  [port] PHY detect returned %u, forcing 1000 Mbps\\r\\n\",\n"
               "\t\t\t   (unsigned)link_speed);\n"
               "\t\tlink_speed = 1000;\n"
               "\t}\n"
               + spd_old)
    n_spd = new.count(spd_old)
    if n_spd:
        new = new.replace(spd_old, spd_new, 1)

    n_speed = 0
    if SPEED_OLD in new:
        n_speed = new.count(SPEED_OLD)
        new = new.replace(SPEED_OLD, SPEED_NEW)
    with open(os.path.join(OUT, name), "w", encoding="utf-8", newline="\n") as f:
        f.write(new)
    print("patched %-24s mac=%d speedprint=%d mden=%d spdguard=%d" % (name, n_mac, n_speed, n_mden, n_spd))
