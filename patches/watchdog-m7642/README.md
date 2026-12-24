# MStar M7642 watchdog enablement

```text
patches/watchdog-m7642/0001-watchdog-allow-mstage-msc313e.patch
```

The M7642 watchdog block is the existing MStar MSC313e block at
`0x1f006000`; the M7642 DTS already has:

```dts
watchdog: watchdog@1f006000 {
    compatible = "mstar,msc313e-wdt";
    reg = <0x0 0x1f006000 0x0 0x40>;
    clocks = <&xtal>;
};
```

The existing mainline `msc313e_wdt` driver only allowed `ARCH_MSTARV7`; the
M7642 builds with `ARCH_MSTAR`.  This patch adds `ARCH_MSTAR` to the Kconfig
dependency.  No new silver driver or DTS node is needed.

Enable with:

```text
CONFIG_WATCHDOG=y
CONFIG_MSC313E_WATCHDOG=y
```

Verified on the mainline image: `/dev/watchdog` opened, timeout changed to
5 s, three keepalive pings succeeded, then magic close succeeded and the
system did not reset.  Technical details: [TECH.md](TECH.md).
