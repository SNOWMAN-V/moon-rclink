///|
/// Supported RC receiver serial link protocols.
#derive(Debug, Eq)
pub(all) enum Protocol {
  Sbus
  Crsf
  Ibus
}

///|
/// Return a short display name for the protocol.
pub fn Protocol::name(self : Protocol) -> String {
  match self {
    Sbus => "SBUS"
    Crsf => "CRSF"
    Ibus => "iBUS"
  }
}

///|
/// Telemetry link statistics decoded from a CRSF `0x14` frame.
/// RSSI fields are stored as raw unsigned bytes (`0..255`), matching the wire
/// format (typically interpreted as negated dBm, e.g. `75` means `-75 dBm`).
/// SNR fields are signed integers (`-128..127` dB).
#derive(Debug, Eq)
pub(all) struct LinkStats {
  uplink_rssi_ant1 : Int32
  uplink_rssi_ant2 : Int32
  uplink_link_quality : Int32
  uplink_snr : Int32
  active_antenna : Int32
  rf_mode : Int32
  uplink_tx_power : Int32
  downlink_rssi : Int32
  downlink_link_quality : Int32
  downlink_snr : Int32
}

///|
/// Convert raw uplink RSSI (antenna 1) to negative dBm.
pub fn LinkStats::uplink_rssi1_dbm(self : LinkStats) -> Int32 {
  -self.uplink_rssi_ant1
}

///|
/// Convert raw uplink RSSI (antenna 2) to negative dBm.
pub fn LinkStats::uplink_rssi2_dbm(self : LinkStats) -> Int32 {
  -self.uplink_rssi_ant2
}

///|
/// Convert raw downlink RSSI to negative dBm.
pub fn LinkStats::downlink_rssi_dbm(self : LinkStats) -> Int32 {
  -self.downlink_rssi
}

///|
/// Decode the CRSF `uplink_tx_power` enum index into milliwatts.
/// Returns `0` for index `0` or unrecognized indices.
pub fn LinkStats::tx_power_mw(self : LinkStats) -> Int32 {
  match self.uplink_tx_power {
    0 => 0
    1 => 10
    2 => 25
    3 => 100
    4 => 500
    5 => 1000
    6 => 2000
    7 => 250
    8 => 50
    _ => 0
  }
}

///|
/// Unified RC frame representation shared across SBUS, CRSF, and iBUS.
#derive(Debug, Eq)
pub(all) struct RcFrame {
  protocol : Protocol
  channels : Array[Int32]
  ch17 : Bool
  ch18 : Bool
  frame_lost : Bool
  failsafe : Bool
  link_stats : LinkStats?
}

///|
/// Construct a unified `RcFrame` with optional flags and link statistics.
pub fn RcFrame::new(
  protocol : Protocol,
  channels : Array[Int32],
  ch17~ : Bool = false,
  ch18~ : Bool = false,
  frame_lost~ : Bool = false,
  failsafe~ : Bool = false,
  link_stats~ : LinkStats? = None,
) -> RcFrame {
  { protocol, channels, ch17, ch18, frame_lost, failsafe, link_stats, }
}

///|
/// Return the number of channels carried by this frame.
pub fn RcFrame::channel_count(self : RcFrame) -> Int32 {
  self.channels.length()
}

///|
/// Return `true` if either `failsafe` or `frame_lost` is asserted.
pub fn RcFrame::has_alert(self : RcFrame) -> Bool {
  self.failsafe || self.frame_lost
}

///|
/// Structured error type returned by frame codecs.
#derive(Debug, Eq)
pub(all) enum DecodeError {
  InvalidHeader(expected~ : Bytes, actual~ : Bytes)
  InvalidHeaderSet(expected~ : Bytes, actual~ : Bytes)
  InvalidLength(expected~ : Int32, actual~ : Int32)
  InvalidLengthRange(min~ : Int32, max~ : Int32, actual~ : Int32)
  InvalidChecksum(expected~ : Int32, actual~ : Int32)
  InvalidFooter(expected~ : Int32, actual~ : Int32)
  Truncated(expected~ : Int32, actual~ : Int32)
  UnsupportedFrameType(frame_type~ : Int32)
  ProtocolMismatch(expected~ : Protocol, actual~ : Protocol)
  InvalidValue(field~ : String, value~ : Int32)
}

///|
/// Format a byte value as a two-digit uppercase hex string (`0xXX`).
pub fn hex_byte(b : Int32) -> String {
  let digits = "0123456789ABCDEF"
  let v = b & 0xFF
  let hi = digits[(v >> 4) & 0x0F].to_int().unsafe_to_char()
  let lo = digits[v & 0x0F].to_int().unsafe_to_char()
  "0x\{hi}\{lo}"
}

///|
/// Format a 16-bit integer as a four-digit uppercase hex string (`0xXXXX`).
pub fn hex_u16(v : Int32) -> String {
  let digits = "0123456789ABCDEF"
  let x = v & 0xFFFF
  let d3 = digits[(x >> 12) & 0x0F].to_int().unsafe_to_char()
  let d2 = digits[(x >> 8) & 0x0F].to_int().unsafe_to_char()
  let d1 = digits[(x >> 4) & 0x0F].to_int().unsafe_to_char()
  let d0 = digits[x & 0x0F].to_int().unsafe_to_char()
  "0x\{d3}\{d2}\{d1}\{d0}"
}

///|
fn format_bytes_hex(bytes : Bytes) -> String {
  let parts : Array[String] = []
  for i = 0; i < bytes.length(); i = i + 1 {
    parts.push(hex_byte(bytes[i].to_int()))
  }
  parts.join(" ")
}

///|
/// Format a `DecodeError` into a human-readable diagnostic message.
pub fn DecodeError::format(self : DecodeError) -> String {
  match self {
    InvalidHeader(expected~, actual~) =>
      "invalid header: expected [\{format_bytes_hex(expected)}], got [\{format_bytes_hex(actual)}]"
    InvalidHeaderSet(expected~, actual~) =>
      "invalid header: expected one of [\{format_bytes_hex(expected)}], got [\{format_bytes_hex(actual)}]"
    InvalidLength(expected~, actual~) =>
      "invalid length: expected \{expected}, got \{actual}"
    InvalidLengthRange(min~, max~, actual~) =>
      "invalid length: expected \{min}..\{max}, got \{actual}"
    InvalidChecksum(expected~, actual~) =>
      if expected <= 0xFF && actual <= 0xFF {
        "invalid checksum: expected \{hex_byte(expected)}, got \{hex_byte(actual)}"
      } else {
        "invalid checksum: expected \{hex_u16(expected)}, got \{hex_u16(actual)}"
      }
    InvalidFooter(expected~, actual~) =>
      "invalid footer: expected \{hex_byte(expected)}, got \{hex_byte(actual)}"
    Truncated(expected~, actual~) =>
      "truncated frame: expected \{expected} bytes, got \{actual}"
    UnsupportedFrameType(frame_type~) =>
      "unsupported CRSF frame type: \{hex_byte(frame_type)}"
    ProtocolMismatch(expected~, actual~) =>
      "protocol mismatch: expected \{expected.name()}, got \{actual.name()}"
    InvalidValue(field~, value~) => "invalid value for \{field}: \{value}"
  }
}

///|
/// Cumulative counters recorded by `StreamParser`.
#derive(Debug, Eq)
pub(all) struct StreamStats {
  valid_frames : Int32
  crc_errors : Int32
  framing_errors : Int32
  discarded_bytes : Int32
  total_bytes : Int32
}

///|
/// Create a zeroed `StreamStats` snapshot.
pub fn StreamStats::zero() -> StreamStats {
  {
    valid_frames: 0,
    crc_errors: 0,
    framing_errors: 0,
    discarded_bytes: 0,
    total_bytes: 0,
  }
}
