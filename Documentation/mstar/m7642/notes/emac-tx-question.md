# macb TX 在 M7642 上不出帧 —— 给同族开发者的提问稿

**收件人**：`Daniel Palmer <daniel@0x0f.com>`（linux-chenxing，在 macb 里做过
MStar/SigmaStar MSC313E、SSD202D）、`Willy Tarreau`（同族 MSC313E 的 TX 锁死调查）
**抄送**：`netdev@vger.kernel.org`（若不希望公开发问，先只发给两位）
**状态**：草稿，2026-12-08。发之前把「待补」两处填掉。

---

## 正文

Subject: macb on MStar M7642 (MT9652): receive works, transmit never reaches the wire

Hello,

I am porting the MStar M7642 (MediaTek MT9652, arm64 TV SoC) EMAC to mainline
`macb`, following the MSC313E/SSD202D work in linux-chenxing. Receive works
completely; transmit does not, and I have run out of documented behaviour to
compare against. Everything below is measured on the board.

**The block.** Register offsets match macb exactly when scaled by two (byte
address = macb offset * 2), and there are two apertures: a 16-bit window
(`xiu16`, low half at `off*2`, high half at `off*2 + 4`) and a 32-bit window
(`xiu32`, single store at `off*2`). `TBQP` is not a ring: at 0x1c the vendor has
`REG_ETH_BUFF`, and the low priority TX descriptor base lives at 0x15e instead.
Transmit is the AT91RM9200 style single-frame path: address into TAR, length into
TCR, no SOF/EOF in the receive descriptors either (`MACB_QUIRK_RX_NO_SOF`).
Bus addresses are physical minus 0x20000000.

**What works**

  - probe, MDIO-less internal PHY, link up at 100 Mbps (this board's port is
    10/100; an LPA captured from the partner is 0xc5e1, i.e. no gigabit bits)
  - receive: frames arrive, descriptors are consumed, `tail` advances, ARP and
    IPv4 frames addressed to us are read correctly out of the buffers
  - transmit *submission*: the frame reaches `ndo_start_xmit`, is copied to a
    buffer whose bus address is `phys - 0x20000000` (verified), the status word is
    cleared, TAR/TCR are written, and TSR then reads **0x30001f90** — which is
    exactly the value captured from the working vendor driver at the same point

**What does not work**

  Nothing appears on the wire. Frames are counted (`tx_packets` grows), TSR says
  the engine accepted them, and no peer ever sees them: the host on the same
  segment never learns our MAC from the ARP request we transmit, and pings to the
  gateway get no answer. Receive keeps working throughout.

**Tried, all with the same outcome**

  - frame padded to 60 bytes (fixed IPv4 never being handed over at all: the 42
    byte ARP request had been dropped by an `len < ETH_ZLEN` check)
  - TAR/TCR, and separately the descriptor path: `{addr, len | WRAP}` plus the
    dedicated triggers at 0x180/0x182 that the vendor's TX_DESC_MODE uses
  - TAR carrying the bus address and, separately, the physical address
  - TAR/TCR written as two 16-bit halves and as one 32-bit store
  - TSR write-one-to-clear (0x3 and 0x200e437), the vendor's NCR sequence
    (0x10, 0x00, 0x1c, 0x00, 0x20, then RE|TE), 0x148 = 0x2800 (the vendor's value
    in its working snapshot), CFG both 0x143 (100 Mbps) and the vendor's 0x843
  - transmit buffer from coherent memory, from ordinary pages, and from the
    receive buffer block that the MAC demonstrably writes
  - PHY: soft reset, advertisement of 10/100 only, autonegotiation restarted and
    its result applied to CFG

**The one thing that does work** is the vendor driver from the MStar 4.9 tree,
which receives and transmits on this exact board. Its transmit is the same
TAR/TCR sequence, so the difference is somewhere I cannot see, and its register
state at transmit time matches ours in the registers I can read.

**Questions**

  1. On MSC313E/SSD202D, does transmit need anything beyond TAR/TCR that the
     AT91 path does not? You mentioned TBNQ/FBNQ at bits 7/8 and bits 9-12 as
     FIFO-in-use indicators — did those ever turn out to gate transmission?
  2. Willy: in your MSC313E investigation you found the chip "would report a Tx
     overrun right after having reported being ready". Did you ever find what puts
     it into that state, or was reverting to a single descriptor the whole fix?
  3. Is the low priority TX descriptor base at 0x15e required to be programmed even
     when transmitting through TAR/TCR? The vendor's TX_QUEUE_4 path never touches
     0x15e/0x166, and neither programming them nor leaving them zero changes
     anything here.
  4. Does this MAC require its transmit buffer inside the vendor's reserved
     `alloRAM` carve-out? Receive works from ordinary memory, so I assumed
     transmit would too.

Any pointer would save me from guessing at undocumented bits. I can provide
register dumps of any moment, and the board is remote-controllable.

Thanks,
<name>

---

## 附：发给 netdev 的补丁邮件要改的地方

`emac-submission-email.md` 里「实测结果」那一段应改成：

```
  - probe, register access, MAC address read back: OK
  - RX: OK -- frames received, descriptors consumed, ARP/IPv4 read correctly
  - TX: does not put a frame on the wire on this board (see the question thread);
        the same register state transmits correctly with the vendor driver
  - 吞吐: 未测
```

在 TX 未解决之前**不要发补丁系列**：一份「RX works, TX doesn't」的驱动不会被接收。
