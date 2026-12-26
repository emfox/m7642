# 443 · v4 主送对象修正

v3 把 Daniel Palmer 放 To，遗漏 arm-soc maintainers；v4 修正：

- To: arm-soc maintainers（Arnd/Krzysztof/Alexandre/Linus）；
- Cc: Drew Fustini、soc@lists.linux.dev、Daniel/Romain、DT maintainers、
  arm64 maintainers、watchdog maintainers、相关 lists；
- 5 个 patch 使用同一组 Cc；
- watchdog patch 若单独发送，应 To Wim Van Sebroeck / Guenter Roeck；
  若留在 v4 thread，watchdog maintainers 在 Cc；
- patch 内容和版本号不变，仅修正 SEND.md 的收件人。
