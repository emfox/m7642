# v4 send recipients

To (arm-soc maintainers; they apply DTS):
- Arnd Bergmann <arnd@arndb.de>
- Krzysztof Kozlowski <krzk@kernel.org>
- Alexandre Belloni <alexandre.belloni@bootlin.com>
- Linus Walleij <linusw@kernel.org>

Cc (same list on all 5 patches):
- Drew Fustini <fustini@kernel.org>
- soc@lists.linux.dev
- Daniel Palmer <daniel@thingy.jp>
- Romain Perier <romain.perier@gmail.com>
- Rob Herring <robh@kernel.org>
- Krzysztof Kozlowski <krzk+dt@kernel.org>
- Conor Dooley <conor+dt@kernel.org>
- Catalin Marinas <catalin.marinas@arm.com>
- Will Deacon <will@kernel.org>
- Mark Rutland <mark.rutland@arm.com>
- linux-arm-kernel@lists.infradead.org
- devicetree@vger.kernel.org
- Wim Van Sebroeck <wim@linux-watchdog.org>
- Guenter Roeck <linux@roeck-us.net>
- linux-watchdog@vger.kernel.org

Optional: linux-kernel@vger.kernel.org (v3 had it; not required).

The watchdog patch is a separate driver patch.  If it is sent in the same
v4 thread, the watchdog maintainers are Cc'd; if it is split out, send patch
3 To Wim Van Sebroeck and Guenter Roeck and Cc arm-soc + linux-watchdog.

Send command (do not run until review is final):

```sh
git send-email \
  --to='Arnd Bergmann <arnd@arndb.de>' \
  --to='Krzysztof Kozlowski <krzk@kernel.org>' \
  --to='Alexandre Belloni <alexandre.belloni@bootlin.com>' \
  --to='Linus Walleij <linusw@kernel.org>' \
  --cc='Drew Fustini <fustini@kernel.org>' \
  --cc='soc@lists.linux.dev' \
  --cc='Daniel Palmer <daniel@thingy.jp>' \
  --cc='Romain Perier <romain.perier@gmail.com>' \
  --cc='Rob Herring <robh@kernel.org>' \
  --cc='Krzysztof Kozlowski <krzk+dt@kernel.org>' \
  --cc='Conor Dooley <conor+dt@kernel.org>' \
  --cc='Catalin Marinas <catalin.marinas@arm.com>' \
  --cc='Will Deacon <will@kernel.org>' \
  --cc='Mark Rutland <mark.rutland@arm.com>' \
  --cc='linux-arm-kernel@lists.infradead.org' \
  --cc='devicetree@vger.kernel.org' \
  --cc='Wim Van Sebroeck <wim@linux-watchdog.org>' \
  --cc='Guenter Roeck <linux@roeck-us.net>' \
  --cc='linux-watchdog@vger.kernel.org' \
  v4-0000-cover-letter.patch v4-0001-*.patch v4-0002-*.patch \
  v4-0003-*.patch v4-0004-*.patch v4-0005-*.patch
```

Note: `git send-email` may automatically add the Acked-by addresses for
the first two patches; that is expected.
