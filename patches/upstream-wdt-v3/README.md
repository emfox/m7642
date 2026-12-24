# watchdog v3 — prepared, now deferred (not sent)

技术细节（硬件流程、设计原因、已知坑）：[TECH.md](TECH.md)

**2026-12-21 update:** base SoC + board DTS v3 now uses the existing
`mstar,msc313e-wdt` compatible directly, so this binding is no longer a
prerequisite and is not being sent.  The one-line `ARCH_MSTAR` Kconfig
change and the `nowayout` / identity cleanups remain separate watchdog work.

# watchdog v3 — prepared 2026-12-21, not sent

Base: `1e61db4fe7c3` (v7.4-rc7).
Previous thread: <https://lore.kernel.org/all/20261210115236.7-1-emfox@debian.org/>

Difference from v2:

- the driver patch is dropped.  The M7642 watchdog is the same block as
  the MSC313e one and now uses `mstar,msc313e-wdt` as its fallback, so the
  existing driver binds it without a driver change;
- the binding uses `oneOf` (standalone `mstar,msc313e-wdt`, or
  `mstar,m7642-wdt` followed by `mstar,msc313e-wdt`);
- the `ARCH_MSTAR` dependency is not added: that symbol is not in the tree
  yet; `nowayout` and the identity-string cleanup are independent and are
  left for a separate patch.

Check: `make ARCH=arm64 dt_binding_check
DT_SCHEMA_FILES=Documentation/devicetree/bindings/watchdog/mstar,msc313e-wdt.yaml`
passes (yamllint is not installed on this host).

This directory is the prepared v3; it has not been mailed.
