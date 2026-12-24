# moon-rclink

A **100% pure MoonBit**, **zero-dependency** RC receiver serial link protocol codec and streaming resynchronization parser for **Futaba SBUS**, **TBS CRSF**, and **FlySky iBUS**.

Designed for drones, FPV controllers, robotics firmware, ground-station telemetry tools, and hardware-in-the-loop simulators running on MoonBit (`wasm`, `wasm-gc`, `js`, or `native`).

## Highlights

- **Unified data model**: Decode SBUS, CRSF, and iBUS frames into a single `RcFrame` struct with optional `LinkStats`, `ch17`/`ch18`, `frame_lost`, and `failsafe` flags.
- **Lossless roundtrip codecs**: Strict frame-length, header, footer, value-range, and checksum/CRC validation with structured `DecodeError` diagnostics.
- **Real CRC & checksum implementations**:
  - CRSF **CRC8 DVB-S2** (polynomial `0xD5`, verified against standard check vector `"123456789" -> 0xBC`)
  - FlySky iBUS **16-bit complement checksum** (`0xFFFF - sum(bytes[0..30])`)
- **Channel normalization & conditioning**: Map raw values to `[-1.0, 1.0]` and `[1000, 2000] us` with clamping and smooth symmetric deadband (no step discontinuity at the deadband edge).
- **Resynchronizing streaming parser**: Feed arbitrary chunk sizes (including 1 byte at a time) and automatically recover valid frames across leading noise, false sync bytes, concatenated frames, corrupted frames, and split packets, while tracking `StreamStats`.
- **Zero external dependencies**: Uses only MoonBit core library.

## 生态查重与差异说明 (Ecosystem Differentiation)

在无人机与机器人协议栈中，`moon-rclink` 专注补齐 **遥控接收机串行链路层（RC Receiver Serial Link）** 的空白，与现有相关项目处于不同协议层、互不重叠：

| 项目 | 所属协议层 | 典型载体与帧格式 | 主要用途 | 与 `moon-rclink` 的关系 |
| --- | --- | --- | --- | --- |
| `moon-dbc` | 车载/工业总线应用层 | CAN 总线 DBC 信号定义 | 解析汽车/底盘 CAN 报文与物理量缩放 | 不涉及串口遥控接收机帧打包、11-bit 通道流或接收机 failsafe 标志 |
| `mavlink` | 飞控—地面站遥测/指令层 | MAVLink v1/v2 可变长遥测帧（心跳、航点、参数等） | 飞控与 GCS / 伴飞计算机双向通信 | 位于飞控上游；飞控与遥控接收机之间的低延迟 SBUS/CRSF/iBUS 原始链路不在其范围 |
| `ros2-mbt` | 机载计算中间件/DDS 层 | ROS 2 Topic / Message / DDS 序列化 | 高层感知、规划与节点通信 | 面向计算平台节点间通信，不负责微秒级/字节级 RC 接收机串口解码与重同步 |
| **`moon-rclink`** | **RC 接收机物理/链路层** | **Futaba SBUS (25B)、TBS CRSF (`0x16`/`0x14`)、FlySky iBUS (32B)** | **接收机 → 飞控/机器人底层通道输入、CRC 校验、链路统计与噪声流重同步** | **填补 MoonBit 生态在遥控接收机串行协议层的空白，可作为 `mavlink` / `ros2-mbt` 的上游输入源** |

## Supported Protocols & Frame Formats

### 1. Futaba SBUS (`25 bytes`, fixed)

| Offset | Size | Field | Description |
| --- | --- | --- | --- |
| `0` | 1 B | Header | `0x0F` |
| `1..22` | 22 B | Channels | `16 × 11-bit` little-endian bit-packed (`0..2047`, standard active `172..1811`) |
| `23` | 1 B | Flags | bit0 `ch17`, bit1 `ch18`, bit2 `frame_lost`, bit3 `failsafe` |
| `24` | 1 B | Footer | `0x00` |

### 2. TBS CRSF (`[addr][len][type][payload][crc8]`)

- Accepted bus sync/addresses: `0xC8` (FC, default on encode), `0xEA` (Handset), `0xEE` (TX), `0xEC` (RX).
- `len = type (1) + payload (N) + crc8 (1)`, valid range `2..62`.
- `crc8`: **CRC8 DVB-S2** (poly `0xD5`, init `0x00`, non-reflected) over `[type, payload...]`.
- Implemented frame types:
  - **`0x16` RC Channels Packed** (`len = 24`, total `26 B`): `16 × 11-bit` little-endian packed channels (`0..2047`).
  - **`0x14` Link Statistics** (`len = 12`, total `14 B`): uplink/downlink RSSI, link quality, signed `int8` SNR, active antenna, RF mode, and TX power enum index (with `tx_power_mw()` helper).

### 3. FlySky iBUS (`32 bytes`, fixed)

| Offset | Size | Field | Description |
| --- | --- | --- | --- |
| `0..1` | 2 B | Header | `0x20 0x40` (frame length `32`, command `channel data`) |
| `2..29` | 28 B | Channels | `14 × 16-bit` unsigned little-endian (`0..65535`, standard `1000..2000 us`) |
| `30..31` | 2 B | Checksum | 16-bit little-endian complement: `(0xFFFF - sum(bytes[0..30])) & 0xFFFF` |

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
├── stream.mbt            # Resynchronizing streaming parser state machine
├── moon_rclink.mbt       # Top-level public API facade
├── pkg.generated.mbti    # Generated public interface summary
├── sbus_test.mbt         # SBUS, normalization & deadband tests
├── crsf_test.mbt         # CRSF, CRC8 & LinkStats tests
├── ibus_test.mbt         # iBUS, checksum & facade tests
├── stream_test.mbt       # Noise/concat/split/reset streaming tests
└── cmd/main/
    ├── moon.pkg
    └── main.mbt          # 4-scenario runnable CLI demo
```

## Quick Start

Tested with `moon 0.1.20261207` / `moonc v1.0.0-rc2`.

```bash
# Format, refresh interface file, and run strict static check
moon fmt
moon info
moon check --deny-warn

# Run all unit tests (44 tests)
moon test

# Run the 4-scenario CLI demo
moon run cmd/main
```

## Library Usage Example

```moonbit
// 1) Encode & decode an SBUS frame
let ch : Array[Int32] = [
  992, 992, 172, 1811, 1024, 512, 1536, 0,
  2047, 992, 992, 992, 992, 992, 992, 992,
]
let wire = match @moon_rclink.encode_sbus_channels(ch, ch17=true) {
  Ok(bytes) => bytes
  Err(err) => abort(err.format())
}
let frame = match @moon_rclink.decode(@moon_rclink.Sbus, wire) {
  Ok(f) => f
  Err(err) => abort(err.format())
}

// 2) Normalize channel values with symmetric deadband & clamping
let roll = @moon_rclink.normalize_channel(@moon_rclink.Sbus, frame.channels[0], deadband=0.05)
let us   = @moon_rclink.channel_to_us(@moon_rclink.Sbus, frame.channels[2])

// 3) Stream-parse noisy / fragmented / concatenated bytes
let parser = @moon_rclink.new_stream_parser(@moon_rclink.Crsf)
let frames = parser.feed(incoming_bytes)
let stats  = parser.stats()
```

## CLI Demo Output

Running `moon run cmd/main` executes 4 scenarios end-to-end:

```text
moon-rclink v0.1.0 - Pure MoonBit RC Link Protocol Codec & Stream Parser

=== Scenario 1: SBUS Codec & Failsafe Alert ===
  Encoded normal frame (25 bytes): [0x0F 0xE0 0x03 0x1F 0x2B 0x26 0x0E 0x40 ...]
  Decoded: ch1=992 ch3=172 ch4=1811 ch8=0 ch9=2047
  Flags: ch17=true, ch18=false, frame_lost=false, failsafe=false, alert=false, lossless=true
  [ALERT] SBUS receiver reported frame_lost=true, failsafe=true -> trigger RTL/hold!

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

## License

MIT License. See [LICENSE](LICENSE).
