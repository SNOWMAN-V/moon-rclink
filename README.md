# moon-rclink

[![CI](https://github.com/SNOWMAN-V/moon-rclink/actions/workflows/ci.yml/badge.svg)](https://github.com/SNOWMAN-V/moon-rclink/actions/workflows/ci.yml)
[![mooncakes.io](https://img.shields.io/badge/mooncakes.io-SNOWMAN--V%2Fmoon--rclink-orange.svg)](https://mooncakes.io/docs/SNOWMAN-V/moon-rclink)
![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)
![Zero Third-Party Dependencies](https://img.shields.io/badge/dependencies-0%20third--party-brightgreen.svg)

A **100% pure MoonBit**, **zero external-dependency** RC receiver serial link protocol codec, streaming resynchronization parser, and CLI diagnostics tool for **Futaba SBUS**, **TBS CRSF**, and **FlySky iBUS**.

### When to Use `moon-rclink`

- **Live hex frame debugging**: paste a UART dump from a logic analyzer or flight controller log to decode channels, flags, and CRSF link telemetry, or pinpoint exact header/footer/CRC8/checksum failures with actionable hints.
- **Offline serial log replay**: feed noisy, concatenated, or chunk-fragmented `.hex` / raw binary `.bin` receiver logs through `StreamParser` to inspect recovered frames, failsafe alerts, LQ ranges, and byte-accurate drop/error counters.
- **Cross-target embedding**: import a single zero-dependency MoonBit library targeting `wasm`, `wasm-gc`, `js`, or `native` (hundreds of nanoseconds per frame, strictly bounded tail buffer ≤ 63 B).

## 30-Second Quick Try

Tested with `moon 0.1.20261218` / `moonc v1.0.0-rc3`. Every command below runs directly from the repo root with zero hardware required:

```bash
# 1) Decode a real EdgeTX CRSF 0x16 RC frame (auto-detects protocol, verifies CRC8=0xA7)
moon run cmd/main -- decode "C8 18 16 E0 6B 1E 83 C0 D7 8A 56 B4 A2 15 AD 68 45 2B 5A D1 8A 56 80 0F 7C A7"

# 2) Diagnose a corrupted CRSF CRC (prints expected vs wire CRC + hint, exits with code 1)
moon run cmd/main -- decode --proto crsf "C8 18 16 E0 6B 1E 83 C0 D7 8A 56 B4 A2 15 AD 68 45 2B 5A D1 8A 56 80 0F 7C 00"

# 3) Replay a noisy mixed CRSF serial log in 7-byte UART chunks (real EdgeTX + LinkStats + unknown 0x7F + bad CRC)
moon run cmd/main -- replay --proto crsf --chunk 7 --file samples/crsf_edgetx_mixed.hex

# 4) Replay real FrSky TFR8SB + RCGroups failsafe + SBUS2 footer rejection
moon run cmd/main -- replay --proto sbus --file samples/sbus_frsky_tfr8sb.hex

# 5) Run the built-in 4-scenario showcase demo
moon run cmd/main
```

Expected output for command `#1` (real EdgeTX capture):

```text
Protocol: CRSF (auto-detected) | Input: 26 bytes [0xC8 0x18 0x16 0xE0 0x6B 0x1E 0x83 0xC0 0xD7 0x8A ...]
Status: OK — CRC8 DVB-S2 OK (0xA7), addr=0xC8, type=0x16
Channels (16) [calibrated 1000..2000 us]:
  CH01: raw=992  norm=0.001  us=1500
  CH02: raw=973  norm=-0.023  us=1489
  CH03: raw=524  norm=-0.570  us=1215
  CH04: raw=992  norm=0.001  us=1500
  CH05: raw=173  norm=-0.999  us=1001
  ...
  CH15: raw=992  norm=0.001  us=1500
  CH16: raw=992  norm=0.001  us=1500
```

Expected output for command `#2` (corrupted CRC, exit code `1`):

```text
Protocol: CRSF | Input: 26 bytes [0xC8 0x18 0x16 0xE0 0x6B 0x1E 0x83 0xC0 0xD7 0x8A ...]
[ERROR] invalid checksum: expected 0xA7, got 0x00
  hint: CRSF CRC8 DVB-S2 (poly 0xD5) covers bytes[2 .. len+1] (type + payload)
```

Expected output for command `#3` (7-byte chunked serial log replay):

```text
Replay: CRSF | Source: file:samples/crsf_edgetx_mixed.hex (hex) | 126 bytes in 18 chunk(s) (chunk=7, finish=on)
  #1 [0x16 RC 16ch] CH1=992(1500us) CH2=973(1489us) CH3=524(1215us) CH4=992(1500us)
  #2 [0x14 LinkStats] UL RSSI=-16/-19 dBm, LQ=99%, SNR=-105 dB, TX=100 mW, DL SNR=-108 dB
  #3 [0x16 RC 16ch] CH1=1795(1990us) CH2=771(1365us) CH3=1793(1989us) CH4=771(1365us)
Summary: valid=3 (rc=2, link_stats=1, flushed_on_eof=0), alerts=0
Errors:  crc_errors=1, framing_errors=1, discarded=60, pending=0, total=126
LinkStats LQ range: 99%..99%
```

## Protocol Comparison at a Glance

| Protocol | Wire Size | Channels | Integrity Check | Status / Telemetry | Typical UART | Stream Tail Bound |
| --- | --- | --- | --- | --- | --- | --- |
| **Futaba SBUS** | Fixed `25 B` (`0x0F..0x00`) | `16 × 11-bit` (`0..2047`) | None (best-effort header/footer sync) | `ch17`, `ch18`, `frame_lost`, `failsafe` | 100k `8E2` inverted | `≤ 24 B` |
| **TBS CRSF** | Variable `4..64 B` (`len = 2..62`) | `16 × 11-bit` (`0x16`) + extension bytes | **CRC8 DVB-S2** (poly `0xD5`) | `0x14` Link Statistics (RSSI, LQ, SNR, TX mW) | 420k `8N1` | `≤ 63 B` |
| **FlySky iBUS** | Fixed `32 B` (`0x20 0x40..`) | `14 × 16-bit` LE (`0..65535`) | **16-bit complement** (`0xFFFF - sum`) | Servo / channel words | 115.2k `8N1` | `≤ 31 B` |

> **Scope boundary:** `moon-rclink` handles serial protocol framing, integrity verification, channel conditioning, and stream resynchronization. UART configuration, electrical signal inversion (e.g. inverted SBUS), link-silence/timeout timers, RTL/failsafe policy, and actuator control belong in the host application. Verification uses traceable public receiver captures, published parser vectors, and synthetic regression vectors — no live bench UART/flight testing has been performed by the authors.

## 生态查重与差异说明 (Ecosystem Differentiation)

截至 2026-12-25，在 [mooncakes.io 模块元数据](https://mooncakes.io/api/v0/modules)（两次检索分别返回 4,776 / 4,777 个模块名，其中 4,618 / 4,619 条未标记撤回）和 GitHub 公开 MoonBit 项目中，未发现另一款同定位的接收机串行协议库（GitHub 搜索 `iBUS` 时出现的 `f4ah6o/dsh.mbt`、`Kai-GG/luna-native` 语境均为桌面输入法）。检索受索引更新时间、语言分类、关键词及公开范围限制；本项目已在 GitHub 公开，并已发布至 [mooncakes.io](https://mooncakes.io/docs/SNOWMAN-V/moon-rclink)（`SNOWMAN-V/moon-rclink`）。

`moon-rclink` 直接处理 SBUS、CRSF、iBUS 原始字节，恢复通道、状态和链路统计。MAVLink 同样能表示遥控通道，但其输入是已封装的 MAVLink 消息；应用可以将本库的输出用于后续消息封装或发布。

| 相关项目 | 可复核的区别 |
| --- | --- |
| [SongYZZZ/moon-dbc](https://github.com/SongYZZZ/moon-dbc) | 使用 DBC 定义解析 CAN / CAN FD 信号。 |
| [lycvvt/mavlink](https://github.com/lycvvt/mavlink) | 支持流解析和遥控通道消息，参见 [MAVLink RC_CHANNELS](https://mavlink.io/en/messages/common.html#RC_CHANNELS)。输入封装与接收机原始帧不同。 |
| [OJII3/ros2-mbt](https://github.com/OJII3/ros2-mbt) | 为 ROS 2 节点提供 DDS/RTPS 互操作，可由应用发布接收机数据。 |
| **`moon-rclink`** | **RC 接收机串行链路层**：解析 SBUS (25B)、CRSF (`0x16`/`0x14`)、iBUS (32B) 原始字节流、CRC/校验和校验、流式重同步与离线日志诊断。 |

## Detailed Protocol Rules, Roundtrip & Strict Encoding

### 1. Futaba SBUS (`25 bytes`, fixed)
- Header `0x0F`, 22-byte little-endian bit-packed `16 × 11-bit` channels, flags byte (low 4 bits: `ch17`, `ch18`, `frame_lost`, `failsafe`; upper 4 bits unmodeled), footer `0x00`.
- **Known limitation:** Classic SBUS has **no checksum**, so stream sync is best-effort only (e.g. an extra `0x0F` right before an all-zero classic frame aligns validly and decodes `CH1 = 15`). `has_alert()` only reports `frame_lost || failsafe` flags and does not detect link silence. SBUS2 telemetry slot footers (`0x04`/`0x14`/`0x24`/`0x34`/`0x08`) are rejected cleanly with `InvalidFooter`.

### 2. TBS CRSF (`[addr][len][type][payload][crc8]`)
- Accepted sync/address bytes (shared by single-frame and streaming decoders): broadcast `0x00`, FC `0xC8` (encoder default), handset `0xEA`, RX `0xEC`, TX `0xEE`.
- `len = type (1) + payload (N) + crc8 (1)`, valid range `2..62` (total `4..64 B`). Invalid `len` returns `InvalidLengthRange(min=2, max=62, actual=...)`; invalid sync returns `InvalidHeaderSet(expected=[0x00 0xC8 0xEA 0xEC 0xEE], actual=...)`.
- **CRC8 DVB-S2** (poly `0xD5`, init `0x00`, non-reflected, no final XOR) covers `[type, payload...]` including extension bytes, computed **once** per complete packet in `StreamParser`. `crc8_dvb_s2` returns `-1` on out-of-bounds or reversed slice ranges instead of trapping.
- **`0x16` RC Channels Packed** (base payload `22 B`, `len >= 24`) and **`0x14` Link Statistics** (base payload `10 B`, `len >= 12`): longer payloads are accepted after full-payload CRC check (extension bytes ignored); shorter payloads are rejected.
- **Unknown frame types**: single-frame decode returns `UnsupportedFrameType`; `StreamParser` skips complete, CRC-valid packets whole (`discarded_bytes += frame_len`, 0 CRC/framing errors) so their payload cannot emit phantom frames.
- **Damaged or truncated outer frames**: `StreamParser` only trusts an outer CRSF boundary once the full length has arrived and its CRC passes. If an outer packet is truncated (flushed via `finish()`) or its CRC fails, the parser resyncs byte-by-byte rather than skipping the declared length (which could swallow subsequent real frames). For vector `U` (30 B wrapping channel frame `R`): complete `U` yields `0` frames / `30` discarded; truncated `U[0..29]` + `finish()` yields `1` frame / `3` discarded; bad-CRC `U` (`0x99 -> 0x00`) yields `1` frame with `crc_errors = 1`.

### 3. FlySky iBUS (`32 bytes`, fixed)
- Header `0x20 0x40`, `14 × 16-bit` unsigned little-endian channels, 2-byte little-endian complement checksum `(0xFFFF - sum(bytes[0..30])) & 0xFFFF`. `calc_ibus_checksum` returns `-1` on invalid slice ranges.

### Roundtrip, Cross-Protocol & Strict Encoding Rules

- **`RcFrame` roundtrips modeled fields only:** `RcFrame` does not store the CRSF sync address, CRSF extension tail bytes, or SBUS upper 4 flag bits. Use `encode_crsf(frame, addr=...)` to select an address, or retain raw wire bytes for byte-exact replay.
- **Protocol vs `RcFrame` encodable fields & cross-protocol semantics:**

| Protocol | `channels` | `link_stats` | SBUS flags | `encode` / `encode_*` (compat) | `encode_strict` / `encode_crsf_strict` |
| --- | --- | --- | --- | --- | --- |
| SBUS | `16 × 11-bit` | N/A | low 4 bits | ignores `frame.protocol` & `link_stats` | rejects `link_stats = Some(_)` |
| CRSF | `16 × 11-bit` (`0x16`) | `LinkStats` (`0x14`) | N/A | ignores `frame.protocol` (allows explicit SBUS→CRSF channel conversion); if `link_stats` is `Some(_)` and `channels` empty encodes `0x14`, else `0x16` | rejects `frame.protocol != Crsf` (`ProtocolMismatch`), rejects any flag, rejects both set or neither set |
| iBUS | `14 × 16-bit` | N/A | N/A | ignores `frame.protocol`, `link_stats`, flags | rejects `link_stats = Some(_)` or any flag set |

- **Range calibration vs TBS physical conversion:** `channel_to_us` maps active calibrated ranges (`172..1811` for SBUS/CRSF, `1000..2000` for iBUS) linearly onto `[1000, 2000] us` with `Double`-safe clamping (no `Int32` overflow) and smooth symmetric deadband. It is **not** the TBS physical formula `(ticks - 992) * 5 / 8 + 1500`.

## Independent Verification: Real Captures vs Synthetic Vectors

Tests explicitly separate traceable upstream captures ([captures_test.mbt](captures_test.mbt)) from hand-crafted synthetic regression vectors ([fixtures_test.mbt](fixtures_test.mbt)):

| Category | Protocol | Sample | Verified Source (Pinned Commit) | What It Verifies |
| --- | --- | --- | --- | --- |
| **Real hardware capture** | SBUS | FrSky TFR8SB (FASST-MULTI) | [laneboysrc/rc-light-controller@106e9829](https://github.com/laneboysrc/rc-light-controller/blob/106e9829c17fb7289f5a2e3befd0d3159aae146e/doc/sbus-protocol.md) | 16ch unpack + classic `0x00` footer roundtrip |
| **Real hardware capture** | SBUS | RCGroups failsafe (`0x0C`) | [laneboysrc/rc-light-controller@106e9829](https://github.com/laneboysrc/rc-light-controller/blob/106e9829c17fb7289f5a2e3befd0d3159aae146e/doc/sbus-protocol.md) | `frame_lost=true`, `failsafe=true`, `has_alert()=true` |
| **Real hardware capture** | SBUS2 (neg) | Futaba R7008SB (`0x04..0x34`, `0x08`) | [laneboysrc/rc-light-controller@106e9829](https://github.com/laneboysrc/rc-light-controller/blob/106e9829c17fb7289f5a2e3befd0d3159aae146e/doc/sbus-protocol.md) | Clean `InvalidFooter` rejection without swallowing next frame |
| **Real firmware capture** | CRSF `0x16` | EdgeTX PR #112 (`EDGETX_RC`, `0xA7`) | [jettify/uf-crsf@9cc0c833](https://github.com/jettify/uf-crsf/blob/9cc0c833b5b9a857577ed6136a43e70ab1f74e97/tests/raw_stream_test.rs) | Real EdgeTX stick frame containing `0x80 0x0F` inside payload |
| **Published parser vector** | CRSF `0x16`/`0x14` | `uf-crsf` README (`0x42`, `0xFC`) | [jettify/uf-crsf@9cc0c833](https://github.com/jettify/uf-crsf/blob/9cc0c833b5b9a857577ed6136a43e70ab1f74e97/README.md) | Independent 16ch + negative-SNR LinkStats cross-check |
| **Real hardware capture** | iBUS | FlySky FS-i6 14ch (`0xF354`) | [laneboysrc/rc-light-controller@106e9829](https://github.com/laneboysrc/rc-light-controller/blob/106e9829c17fb7289f5a2e3befd0d3159aae146e/doc/ibus-protocol.md) | Classic 14ch `1000..2000 us` unpack + checksum |
| **Real hardware capture** | iBUS | `IBusBM` sample (`0xF3DA`) | [bmellink/IBusBM@a6b1455b](https://github.com/bmellink/IBusBM/blob/a6b1455b49063da1d45c4961ce22a10b53694b43/src/IBusBM.cpp) | 14ch unpack + complement checksum |
| **Real Saleae capture** | iBUS AFHDS3 | FlySky receiver Saleae export (`0xEBD1`) | [laneboysrc/rc-light-controller@106e9829](https://github.com/laneboysrc/rc-light-controller/blob/106e9829c17fb7289f5a2e3befd0d3159aae146e/doc/i-bus_decoded_packets.py_or_js) | Checksum verification + AFHDS3 upper-nibble CH15–18 note |
| **Synthetic regression** | All 3 | Vectors `B/R/S/X/Y/T/U/L` + matrix | [docs/reviews/2026-12-25-protocol-review.md](docs/reviews/2026-12-25-protocol-review.md) | 176 bit maps, 101 splits, 544 bit flips, 256 CRSF lens, `finish()` |

## Reproducible Release Benchmarks

Run directly with MoonBit's built-in `moon bench` (zero external dependencies, [bench_test.mbt](bench_test.mbt)):

```bash
moon bench --release --target native
moon bench --release --target wasm
```

Measured on Windows (`moon 0.1.20261207` / `moonc v1.0.0-rc2`, `--release`, 10 batches per benchmark):

| Benchmark | Native (`mean ± σ`) | Wasm (`mean ± σ`) | Throughput (Native) |
| --- | ---: | ---: | ---: |
| `sbus decode (25B)` | `195.11 ns ± 5.36 ns` | `175.35 ns ± 7.45 ns` | ~5.1M frames/s (~128 MB/s) |
| `sbus encode (25B)` | `405.33 ns ± 5.01 ns` | `365.81 ns ± 8.28 ns` | ~2.5M frames/s |
| `crsf 0x16 decode (26B)` | `341.00 ns ± 5.40 ns` | `298.94 ns ± 10.39 ns` | ~2.9M frames/s (~76 MB/s) |
| `crsf 0x14 link_stats decode (14B)` | `217.15 ns ± 5.33 ns` | `181.14 ns ± 3.53 ns` | ~4.6M frames/s |
| `crsf 0x16 encode (26B)` | `703.30 ns ± 7.41 ns` | `702.61 ns ± 10.33 ns` | ~1.4M frames/s |
| `ibus decode (32B)` | `198.20 ns ± 5.58 ns` | `180.54 ns ± 3.68 ns` | ~5.0M frames/s (~161 MB/s) |
| `ibus encode (32B)` | `306.73 ns ± 3.95 ns` | `218.07 ns ± 3.37 ns` | ~3.3M frames/s |
| `stream sbus 100 frames (2500B)` | `41.98 µs ± 503 ns` | `44.10 µs ± 449 ns` | ~2.38M frames/s (~59.5 MB/s) |
| `stream crsf mixed 100 frames (2000B)` | `46.14 µs ± 953 ns` | `49.25 µs ± 718 ns` | ~2.17M frames/s (~43.3 MB/s) |
| `stream ibus 100 frames (3200B)` | `41.43 µs ± 1.42 µs` | `49.59 µs ± 1.14 µs` | ~2.41M frames/s (~77.2 MB/s) |
| `normalize 16ch with deadband` | `150.01 ns ± 10.98 ns` | `162.57 ns ± 8.91 ns` | ~6.7M frames/s |

**Memory bound:** Between `feed()` calls, `StreamParser` retains at most `24 B` (SBUS), `63 B` (CRSF), or `31 B` (iBUS) of unconsumed tail bytes regardless of stream length or noise volume.

## CLI Reference

```bash
moon run cmd/main -- help
```

- `moon run cmd/main` / `moon run cmd/main -- demo`: runs the 4-scenario built-in showcase demo.
- `moon run cmd/main -- decode [--proto sbus|crsf|ibus|auto] [--deadband <0.0..0.99>] <HEX...>`: decodes a single frame (accepts spaces, commas, `0x` prefixes, brackets, or contiguous hex) with CRC/checksum verification, channel table, and actionable error hints (exit `1` on error). Works on all 4 targets (`wasm`, `wasm-gc`, `js`, `native`).
- `moon run cmd/main -- replay --proto sbus|crsf|ibus [--file <path> | --stdin] [--bin] [--chunk <N>] [--deadband <0.0..0.99>] [--no-finish] [--summary-only] [HEX...]`: replays a hex log (supports `#` comments) or raw binary capture (`--bin`) through `StreamParser`, reporting recovered frames, alerts, LQ range, and `StreamStats`. `--file`, `--stdin`, and `--bin` use MoonBit core's `async/fs` & `async/stdio` on the default `wasm` target; inline hex replay works on all 4 targets.
- Ready-to-run sample logs live in [samples/](samples/):
  - [samples/crsf_edgetx_mixed.hex](samples/crsf_edgetx_mixed.hex)
  - [samples/sbus_frsky_tfr8sb.hex](samples/sbus_frsky_tfr8sb.hex)
  - [samples/ibus_flysky_capture.hex](samples/ibus_flysky_capture.hex)

Example piping a log via stdin:

```bash
cat samples/ibus_flysky_capture.hex | moon run cmd/main -- replay --proto ibus --stdin --summary-only
```

```text
Replay: iBUS | Source: stdin (hex) | 99 bytes in 1 chunk(s) (chunk=99, finish=on)
Summary: valid=2 (rc=2, link_stats=0, flushed_on_eof=0), alerts=0
Errors:  crc_errors=1, framing_errors=0, discarded=35, pending=0, total=99
```

## Runnable Library Example

Install from [mooncakes.io](https://mooncakes.io/docs/SNOWMAN-V/moon-rclink):

```bash
moon add SNOWMAN-V/moon-rclink
```

Or create a sub-package under the module (for example `cmd/example/`):

`moon.pkg`:

```moonbit
import {
  "SNOWMAN-V/moon-rclink" @rclink,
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

## Development & Verification Commands

```bash
moon fmt --check
moon info
moon check --deny-warn
moon build
moon test --target wasm
moon test --target wasm-gc
moon test --target js
moon test --target native
moon bench --release --target native
moon run cmd/main
```

## Project Structure

```text
moon-rclink/
├── .github/workflows/ci.yml  # Automated fmt, info, check, 4-target test & CLI CI
├── moon.mod                  # Module manifest (zero external dependencies)
├── moon.pkg                  # Root package configuration
├── types.mbt                 # Protocol, LinkStats, RcFrame, DecodeError, StreamStats
├── normalize.mbt             # [-1.0, 1.0] & [1000, 2000] us mapping, clamp, deadband
├── sbus.mbt                  # SBUS codec & shared 16×11-bit LE bit packer/unpacker
├── crsf.mbt                  # CRC8 DVB-S2 & CRSF 0x16 / 0x14 codec (+ strict encoder)
├── ibus.mbt                  # FlySky iBUS 32-byte codec & complement checksum
├── stream.mbt                # Resynchronizing streaming parser (feed + finish)
├── moon_rclink.mbt           # Top-level public API facade (+ encode_strict)
├── pkg.generated.mbti        # Generated public interface summary
├── sbus_test.mbt             # SBUS, normalization & deadband tests
├── crsf_test.mbt             # CRSF, CRC8 & LinkStats tests
├── ibus_test.mbt             # iBUS, checksum & facade tests
├── stream_test.mbt           # Noise/concat/split/reset streaming tests
├── fixtures_test.mbt         # Synthetic review vectors (B/R/S/X/Y/T/U/L) & matrix
├── captures_test.mbt         # Traceable real receiver captures & published vectors
├── bench_test.mbt            # Reproducible @bench.T release benchmarks
├── samples/                  # Ready-to-replay SBUS / CRSF / iBUS hex serial logs
├── docs/reviews/             # Protocol review & acceptance records
└── cmd/main/                 # Diagnostic CLI (demo / decode / replay) + unit tests
```

## Default 4-Scenario Demo Output (`moon run cmd/main`)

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

No third-party source code is vendored in this repository. Protocol specifications and regression vectors are verified against:

- **TBS CRSF specification**: [tbs-fpv/tbs-crsf-spec](https://github.com/tbs-fpv/tbs-crsf-spec/blob/main/crsf.md) (`0x14` Link Statistics, `0x16` RC Channels Packed, broadcast `0x00`, extension bytes)
- **Futaba SBUS framing**: [bolderflight/sbus](https://github.com/bolderflight/sbus) (25-byte classic frame, header `0x0F`, footer `0x00`, flags low 4 bits)
- **CRC-8/DVB-S2 parameters**: [CRC RevEng catalogue](https://reveng.sourceforge.io/crc-catalogue/all.htm#crc.cat.crc-8-dvb-s2) (poly `0xD5`, check value `"123456789" -> 0xBC`)
- **Public receiver captures**: [laneboysrc/rc-light-controller@106e9829](https://github.com/laneboysrc/rc-light-controller/tree/106e9829c17fb7289f5a2e3befd0d3159aae146e/doc) (FrSky TFR8SB, Futaba R7008SB, RCGroups failsafe, FlySky FS-i6, FlySky AFHDS3 Saleae export), [jettify/uf-crsf@9cc0c833](https://github.com/jettify/uf-crsf/tree/9cc0c833b5b9a857577ed6136a43e70ab1f74e97) (EdgeTX PR #112 RC frame & published `0x16`/`0x14` vectors), and [bmellink/IBusBM@a6b1455b](https://github.com/bmellink/IBusBM/blob/a6b1455b49063da1d45c4961ce22a10b53694b43/src/IBusBM.cpp)
- **Synthetic regression vectors (`B`, `R`, `S`, `X`, `Y`, `T`, `U`, `L`)**: documented in [docs/reviews/2026-12-25-protocol-review.md](docs/reviews/2026-12-25-protocol-review.md); not vendor-certified captures.

## License

MIT License. See [LICENSE](LICENSE).
