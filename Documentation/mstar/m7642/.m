docs: archive the STA-record report and the vendor module disassembly

refs/vendor-sta-record.md (the 136-byte flat STA record, field by field, with the
mt76 diff and the top-5 suspicions) and refs/vendor-ko.dis (the full
aarch64 disassembly the command inventory was derived from) now live in the repo
instead of only in ~/coding/m7642-build, so the numbers in confirmed-facts.md can
be checked without the build tree.
