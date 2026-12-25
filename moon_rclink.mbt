///|
/// Return the library version string.
pub fn version() -> String {
  "0.1.0"
}

///|
/// Decode a single RC frame according to `protocol`.
pub fn decode(
  protocol : Protocol,
  bytes : Bytes,
) -> Result[RcFrame, DecodeError] {
  match protocol {
    Sbus => decode_sbus(bytes)
    Crsf => decode_crsf(bytes)
    Ibus => decode_ibus(bytes)
  }
}

///|
/// Encode a unified `RcFrame` into wire bytes according to `frame.protocol`.
/// Existing precedence rules are preserved (`encode_crsf` prefers `channels`
/// when both `channels` and `link_stats` are populated). Use `encode_strict`
/// to reject conflicting or unencodable fields.
pub fn encode(frame : RcFrame) -> Result[Bytes, DecodeError] {
  match frame.protocol {
    Sbus => encode_sbus(frame)
    Crsf => encode_crsf(frame)
    Ibus => encode_ibus(frame)
  }
}

///|
/// Strictly encode a unified `RcFrame`, rejecting fields that the target
/// protocol cannot carry (e.g. `link_stats` on SBUS/iBUS, SBUS flags on
/// CRSF/iBUS, or CRSF frames with both or neither of `channels`/`link_stats`).
pub fn encode_strict(frame : RcFrame) -> Result[Bytes, DecodeError] {
  match frame.protocol {
    Sbus =>
      if frame.link_stats is Some(_) {
        Err(InvalidValue(field="sbus.link_stats", value=1))
      } else {
        encode_sbus(frame)
      }
    Crsf => encode_crsf_strict(frame)
    Ibus =>
      if frame.link_stats is Some(_) {
        Err(InvalidValue(field="ibus.link_stats", value=1))
      } else if frame.ch17 || frame.ch18 || frame.frame_lost || frame.failsafe {
        Err(InvalidValue(field="ibus.flags", value=1))
      } else {
        encode_ibus(frame)
      }
  }
}

///|
/// Create a streaming resynchronizing parser for `protocol`.
pub fn new_stream_parser(protocol : Protocol) -> StreamParser {
  StreamParser::new(protocol)
}

///|
/// Compute the CRSF CRC8 DVB-S2 checksum (polynomial `0xD5`) over `data`.
pub fn crc8(data : Bytes) -> Int32 {
  crc8_dvb_s2(data)
}

///|
/// Compute the FlySky iBUS 16-bit complement checksum over `data`.
pub fn ibus_checksum(data : Bytes) -> Int32 {
  calc_ibus_checksum(data)
}
