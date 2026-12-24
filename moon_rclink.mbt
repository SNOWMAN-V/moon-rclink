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
pub fn encode(frame : RcFrame) -> Result[Bytes, DecodeError] {
  match frame.protocol {
    Sbus => encode_sbus(frame)
    Crsf => encode_crsf(frame)
    Ibus => encode_ibus(frame)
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
