# moon-rclink

A **100% pure MoonBit**, **zero-dependency** RC receiver serial link protocol codec and streaming resynchronization parser for **Futaba SBUS**, **TBS CRSF**, and **FlySky iBUS**.

Designed for drones, FPV controllers, robotics firmware, ground-station telemetry tools, and hardware-in-the-loop simulators running on MoonBit (`wasm`, `wasm-gc`, `js`, or `native`).

> **Scope note:** This library decodes and encodes raw serial protocol bytes and parses byte streams. Serial port configuration, electrical signal inversion (e.g. inverted UART for SBUS), link-silence/timeout tracking, RTL/failsafe policy, and actuator control are outside its scope. All verification to date uses synthetic software vectors and one public iBUS sample — no real-receiver capture, electrical UART test, or flight test has been performed.

## Highlights

- **Unified data model**: Decode SBUS, CRSF, and iBUS frames into a single `RcFrame` struct with optional `LinkStats`, `ch17`/`ch18`, `frame_lost`, and `failsafe` flags.
- **Modeled-field roundtrip & strict validation**: Validates frame length, header, footer, value ranges, and CRC/checksum, returning structured `DecodeError` diagnostics.
- **Real CRC & checksum implementations**:
  - CRSF **CRC8 DVB-S2** (polynomial `0xD5`, verified against ASCII `"123456789" -> 0xBC`; returns `-1` for invalid slice ranges instead of trapping)
  - FlySky iBUS **16-bit complement checksum** (`0xFFFF - sum(bytes[0..30])`; returns `-1` for invalid slice ranges)
- **Channel normalization & conditioning**: Map raw values to `[-1.0, 1.0]` and `[1000, 2000] us` with `Double`-safe clamping (no `Int32` overflow on extreme inputs) and smooth symmetric deadband.
- **Resynchronizing streaming parser (`feed` + `finish`)**:
  - Arbitrary chunk sizes (including 1 byte at a time) recover valid frames across noise, false sync bytes, concatenated frames, and split packets.
  - CRC-valid CRSF frames of unsupported types are skipped whole without searching their payload for phantom inner frames.
  - `StreamParser::finish()` explicitly flushes incomplete candidates at EOF or caller-decided timeout; `feed()` (including empty chunks) never finalizes implicitly.
- **Zero external dependencies**: Uses only MoonBit core library.

## 生态查重与差异说明 (Ecosystem Differentiation)

截至 2026-12-25，在 [mooncakes.io 模块元数据](https://mooncakes.io/api/v0/modules)（当次返回 4,776 个模块名，其中 4,618 条未标记撤回）和 GitHub 公开 MoonBit 项目中，未发现另一款同定位的接收机串行协议库（GitHub 搜索 `iBUS` 时出现的 `f4ah6o/dsh.mbt`、`Kai-GG/luna-native` 语境均为桌面输入法）。检索受索引更新时间、语言分类、关键词及公开范围限制；本项目目前已在 GitHub 公开，尚未发布至 mooncakes.io 注册表。

`moon-rclink` 直接处理 SBUS、CRSF、iBUS 原始字节，恢复通道、状态和链路统计。MAVLink 同样能表示遥控通道，但其输入是已封装的 MAVLink 消息；应用可以将本库的输出用于后续消息封装或发布。

| 相关项目 | 可复核的区别 |
| --- | --- |
| [SongYZZZ/moon-dbc](https://github.com/SongYZZZ/moon-dbc) | 使用 DBC 定义解析 CAN / CAN FD 信号。 |
| [lycvvt/mavlink](https://github.com/lycvvt/mavlink) | 支持流解析和遥控通道消息，参见 [MAVLink RC_CHANNELS](https://mavlink.io/en/messages/common.html#RC_CHANNELS)。输入封装与接收机原始帧不同。 |
| [OJII3/ros2-mbt](https://github.com/OJII3/ros2-mbt) | 为 ROS 2 节点提供 DDS/RTPS 互操作，可由应用发布接收机数据。 |
| **`moon-rclink`** | **RC 接收机串行链路层**：解析 SBUS (25B)、CRSF (`0x16`/`0x14`)、iBUS (32B) 原始字节流、CRC/校验和校验与重同步。 |

## Supported Protocols & Frame Formats

### 1. Futaba SBUS (`25 bytes`, fixed)

| Offset | Size | Field | Description |
| --- | --- | --- | --- |
| `0` | 1 B | Header | `0x0F` |
| `1..22` | 22 B | Channels | `16 × 11-bit` little-endian bit-packed (`0..2047`, standard active `172..1811`) |
| `23` | 1 B | Flags | bit0 `ch17`, bit1 `ch18`, bit2 `frame_lost`, bit3 `failsafe` (upper 4 bits are not modeled) |
| `24` | 1 B | Footer | `0x00` |

> **Known limitation:** Classic SBUS carries **no checksum**, so stream resynchronization is best-effort only. For example, an extra `0x0F` placed directly before an all-zero classic SBUS frame produces two valid header/footer alignments; the parser accepts the first (`CH1 = 15`). `has_alert()` only reflects `frame_lost || failsafe` flags in received frames and does not detect link silence — applications must track the timestamp of the last valid channel frame independently.

### 2. TBS CRSF (`[addr][len][type][payload][crc8]`)

- Accepted sync/address bytes (shared by single-frame and streaming decoders): broadcast `0x00`, FC `0xC8` (default on encode), handset `0xEA`, TX `0xEE`, RX `0xEC`.
- `len = type (1) + payload (N) + crc8 (1)`, valid range `2..62` (total frame length `4..64`).
- `crc8`: **CRC8 DVB-S2** (poly `0xD5`, init `0x00`, non-reflected, no final XOR) over `[type, payload...]` (including any extension bytes).
- Implemented frame types:
  - **`0x16` RC Channels Packed** (base payload `22 B`, `len >= 24`, total `26..64 B`): `16 × 11-bit` little-endian packed channels (`0..2047`). Longer payloads are accepted after full-payload CRC verification; extra extension bytes are ignored.
  - **`0x14` Link Statistics** (base payload `10 B`, `len >= 12`, total `14..64 B`): uplink/downlink RSSI, link quality, signed `int8` SNR, active antenna, RF mode, and TX power enum index (`0..8` mapped by `tx_power_mw()` to `0, 10, 25, 100, 500, 1000, 2000, 250, 50 mW`). Longer payloads are accepted after full-payload CRC verification.
  - **Unknown frame types**: rejected with `UnsupportedFrameType` on single-frame decode; in `StreamParser`, a complete packet with a valid outer CRC is skipped whole (`discarded_bytes += frame_len`, no CRC/framing error) so its payload cannot emit phantom frames.
  - **Damaged or truncated outer frames**: the parser only trusts a CRSF packet boundary once its full length has arrived and its outer CRC passes. If an outer packet is truncated (flushed via `finish()`) or its CRC fails, the parser resyncs byte-by-byte rather than skipping the declared length (which could swallow subsequent real frames). As a documented trade-off, an inner valid frame embedded inside a corrupted/truncated outer payload may still be recovered — e.g. for vector `U` (30 B), complete `U` yields `0` frames / `30` discarded, truncated `U[0..29]` + `finish()` yields `1` frame / `3` discarded, and bad-CRC `U` (last byte `0x99 -> 0x00`) yields `1` frame with `crc_errors = 1`.
  - **Structured range & address errors**: invalid `len` reports `InvalidLengthRange(min=2, max=62, actual=...)` (`invalid length: expected 2..62, got ...`), and unsupported sync bytes report `InvalidHeaderSet(expected=[0x00 0xC8 0xEA 0xEC 0xEE], actual=...)`. Fixed-length SBUS/iBUS decoders continue to use `InvalidHeader` and `InvalidLength`.

### 3. FlySky iBUS (`32 bytes`, fixed)

| Offset | Size | Field | Description |
| --- | --- | --- | --- |
| `0..1` | 2 B | Header | `0x20 0x40` (frame length `32`, command `channel data`) |
| `2..29` | 28 B | Channels | `14 × 16-bit` unsigned little-endian (`0..65535`, standard `1000..2000 us`) |
| `30..31` | 2 B | Checksum | 16-bit little-endian complement: `(0xFFFF - sum(bytes[0..30])) & 0xFFFF` |

### Roundtrip, Conflicting Fields & Scaling Notes

- **`RcFrame` roundtrips modeled fields only:** `RcFrame` does not store the CRSF destination/sync address, CRSF extension tail bytes, or the upper 4 reserved bits of the SBUS flags byte. Calling `encode(frame)` on a decoded CRSF frame uses the default address `0xC8`; pass `encode_crsf(frame, addr=...)` to choose an address, or retain the original raw bytes if you need byte-exact replay.
- **Protocol vs `RcFrame` encodable fields & strict encoding:**

| Protocol | `channels` | `link_stats` | `ch17`/`ch18`/`frame_lost`/`failsafe` | `encode` (compat) | `encode_strict` |
| --- | --- | --- | --- | --- | --- |
| SBUS | 16 × 11-bit | not supported | encoded (low 4 bits) | ignores `link_stats` | rejects `link_stats = Some(_)` |
| CRSF | 16 × 11-bit (`0x16`) | `LinkStats` (`0x14`) | not supported | if `link_stats` is `Some(_)` and `channels` is empty, encodes `0x14`; otherwise encodes `0x16` and ignores `link_stats`/flags | rejects flags, both set, or neither set |
| iBUS | 14 × 16-bit | not supported | not supported | ignores `link_stats`/flags | rejects `link_stats = Some(_)` or any flag set |

- **Range calibration vs TBS physical conversion:** `channel_to_us` maps the active calibrated range (`172..1811` for SBUS/CRSF, `1000..2000` for iBUS) linearly onto `[1000, 2000] us` with clamping and optional deadband. It is **not** the TBS physical formula `(ticks - 992) * 5 / 8 + 1500` (where `192/992/1792` map to `1000/1500/2000 us`).

## Project Structure

```text
moon-rclink/
├── moon.mod              # Module manifest (zero external dependencies)
├── moon.pkg              # Root package configuration
├── types.mbt             # Protocol, LinkStats, RcFrame, DecodeError, StreamStats
├── normalize.mbt         # [-1.0, 1.0] & [1000, 2000] us mapping, clamp, deadband
├── sbus.mbt              # SBUS codec & shared 16×11-bit LE bit packer/unpacker
├── crsf.mbt              # CRC8 DVB-S2 & CRSF 0x16 / 0x14 frame codec
├── ibus.mbt              # FlySky iBUS 32-byte codec & complement checksum
├── stream.mbt            # Resynchronizing streaming parser (feed + finish)
├── moon_rclink.mbt       # Top-level public API facade
├── pkg.generated.mbti    # Generated public interface summary
├── sbus_test.mbt         # SBUS, normalization & deadband tests
├── crsf_test.mbt         # CRSF, CRC8 & LinkStats tests
├── ibus_test.mbt         # iBUS, checksum & facade tests
├── stream_test.mbt       # Noise/concat/split/reset streaming tests
├── fixtures_test.mbt     # Static review vectors (B/R/S/I/X/Y/T/U/L) & regression matrix
├── docs/reviews/         # Protocol cross-check notes
└── cmd/main/
    ├── moon.pkg
    ├── pkg.generated.mbti
    └── main.mbt          # 4-scenario runnable CLI demo
```

## Quick Start

Tested with `moon 0.1.20261207` / `moonc v1.0.0-rc2` on Windows across `wasm`, `wasm-gc`, `js`, and `native`.

```bash
# Format, refresh interface file, and run strict static check
moon fmt --check
moon info
moon check --deny-warn

# Run all 73 unit & regression tests across all four targets
moon test --target wasm
moon test --target wasm-gc
moon test --target js
moon test --target native

# Run the 4-scenario CLI demo
moon run cmd/main
```

## Runnable Library Example

Create a sub-package under the module (for example `cmd/example/`):

`moon.pkg`:

```moonbit
import {
  "snowman-v/moon-rclink" @rclink,
}

pkgtype(kind: "executable")
```

`main.mbt`:

```moonbit
///|
fn main {
  // Static CRSF 0x14 Link Statistics frame (vector S, 14 bytes).
  let s_part1 : Bytes = Bytes::from_array([
    (0xC8).to_byte(),
    (0x0C).to_byte(),
    (0x14).to_byte(),
    (0x44).to_byte(),
  ])
  let s_part2 : Bytes = Bytes::from_array([
    (0x48).to_byte(),
    (0x63).to_byte(),
    (0x80).to_byte(),
    (0x01).to_byte(),
    (0x02).to_byte(),
    (0x07).to_byte(),
    (0x4A).to_byte(),
    (0x2B).to_byte(),
    (0x7F).to_byte(),
    (0x22).to_byte(),
  ])

  let parser = @rclink.new_stream_parser(@rclink.Crsf)
  let first = parser.feed(s_part1)
  println("chunk1 frames: \{first.length()}, pending: \{parser.pending_bytes()}")

  let second = parser.feed(s_part2)
  println("chunk2 frames: \{second.length()}, pending: \{parser.pending_bytes()}")

  // For CRSF 0x14 Link Statistics frames, `channels` is empty: match
  // `link_stats` first before reading `channels`.
  for frame in second {
    match frame.link_stats {
      Some(stats) =>
        println(
          "link stats: UL SNR=\{stats.uplink_snr} dB, TX=\{stats.tx_power_mw()} mW, UL RSSI=\{stats.uplink_rssi1_dbm()}/\{stats.uplink_rssi2_dbm()} dBm",
        )
      None => println("channels: \{frame.channel_count()}")
    }
  }

  // Call `finish()` only at EOF or link timeout (never after every serial read).
  let tail = parser.finish()
  println("finish frames: \{tail.length()}")
}
```

Expected output:

```text
chunk1 frames: 0, pending: 4
chunk2 frames: 1, pending: 0
link stats: UL SNR=-128 dB, TX=250 mW, UL RSSI=-68/-72 dBm
finish frames: 0
```

## CLI Demo Output

Running `moon run cmd/main` executes 4 scenarios end-to-end:

```text
moon-rclink v0.1.0 - Pure MoonBit RC Link Protocol Codec & Stream Parser

=== Scenario 1: SBUS Codec & Failsafe Alert ===
  Encoded normal frame (25 bytes): [0x0F 0xE0 0x03 0x1F 0x2B 0x26 0x0E 0x40 ...]
  Decoded: ch1=992 ch3=172 ch4=1811 ch8=0 ch9=2047
  Flags: ch17=true, ch18=false, frame_lost=false, failsafe=false, alert=false, lossless=true
  [ALERT] SBUS receiver flags set: frame_lost=true, failsafe=true (library only reports flags; timeout/RTL policy belongs to the app)

=== Scenario 2: CRSF Channels / LinkStats & CRC8 Tamper Detection ===
  CRSF 0x16 RC frame (26 bytes): [0xC8 0x18 0x16 0xE0 0x83 0x25 0x2B 0x26 ...]
  Decoded 0x16: count=16, ch1=992, ch2=1200, ch5=2047, ch6=0
  CRSF 0x14 LinkStats frame (14 bytes): [0xC8 0x0C 0x14 0x44 0x48 0x64 0x08 0x00 ...]
  Decoded 0x14: UL RSSI=-68/-72 dBm, LQ=100%, SNR=8 dB, TX=100 mW, DL SNR=-3 dB
  Tampered 0x16 rejected -> invalid checksum: expected 0x2E, got 0x49

=== Scenario 3: iBUS Codec, Normalization, Deadband & Clamp ===
  iBUS frame (32 bytes, checksum=0xF411): [0x20 0x40 0xE4 0x05 0xE2 0x04 0xB6 0x03 ...]
  Deadband = 0.050 (clamped to [-1.0, 1.0] & [1000, 2000] us):
    CH1 Roll(jitter): raw=1508 -> norm=0.016, with_db=0.000, us=1500
    CH2 Pitch: raw=1250 -> norm=-0.500, with_db=-0.474, us=1263
    CH3 Throttle(low): raw=950 -> norm=-1.000, with_db=-1.000, us=1000
    CH4 Yaw(high): raw=2100 -> norm=1.000, with_db=1.000, us=2000

=== Scenario 4: Streaming Resync (Noise + Concat + Bad Frame + Split) ===
  Feed chunk1 (90 bytes): recovered 2 frame(s), pending=11 bytes
  Feed chunk2 (14 bytes): recovered 1 frame(s), pending=0 bytes
  Recovered CH1 values: [300, 1200, 1750] (expected [300, 1200, 1750])
  StreamStats: valid=3, crc_errors=0, framing_errors=4, discarded=29, total=104
```

## Protocol & Fixture Sources

No third-party source code is vendored in this repository. Protocol rules and regression vectors are checked against the following public references:

- **TBS CRSF specification**: [tbs-fpv/tbs-crsf-spec](https://github.com/tbs-fpv/tbs-crsf-spec/blob/main/crsf.md) (`0x14` Link Statistics, `0x16` RC Channels Packed, broadcast `0x00`, extension bytes)
- **Futaba SBUS framing**: [bolderflight/sbus](https://github.com/bolderflight/sbus) (25-byte classic frame, header `0x0F`, footer `0x00`, flags low 4 bits)
- **CRC-8/DVB-S2 parameters**: [CRC RevEng catalogue](https://reveng.sourceforge.io/crc-catalogue/all.htm#crc.cat.crc-8-dvb-s2) (poly `0xD5`, check value `"123456789" -> 0xBC`)
- **FlySky iBUS sample (vector `I`)**: [bmellink/IBusBM](https://github.com/bmellink/IBusBM/blob/master/src/IBusBM.cpp) (checksum `0xF3DA`, wire `DA F3`)
- **Regression vectors (`B`, `R`, `S`, `X`, `Y`, `T`, `U`, `L`)**: synthetic software vectors documented in [docs/reviews/2026-12-25-protocol-review.md](docs/reviews/2026-12-25-protocol-review.md); not vendor-certified captures.

## License

MIT License. See [LICENSE](LICENSE).
