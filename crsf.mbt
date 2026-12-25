///|
/// CRSF broadcast address (`0x00`), accepted on decode per the TBS frame rules.
pub let crsf_address_broadcast : Int32 = 0x00

///|
/// Standard CRSF flight-controller destination/sync address.
/// This is the default address used by all encoders.
pub let crsf_address_fc : Int32 = 0xC8

///|
/// Standard CRSF RC handset address.
pub let crsf_address_handset : Int32 = 0xEA

///|
/// Standard CRSF transmitter module address.
pub let crsf_address_tx : Int32 = 0xEE

///|
/// Standard CRSF receiver address.
pub let crsf_address_rx : Int32 = 0xEC

///|
/// CRSF frame type: Link Statistics (`0x14`, 10-byte payload).
pub let crsf_frametype_link_stats : Int32 = 0x14

///|
/// CRSF frame type: RC Channels Packed (`0x16`, 22-byte payload).
pub let crsf_frametype_rc_channels : Int32 = 0x16

///|
/// Base (minimum) payload length in bytes for `0x16` RC Channels Packed.
/// Longer payloads are accepted on decode: newer CRSF revisions may append
/// fields after the known ones, and those extension bytes are CRC-checked but
/// otherwise ignored.
pub let crsf_rc_channels_payload_len : Int32 = 22

///|
/// Base (minimum) payload length in bytes for `0x14` Link Statistics.
/// Longer payloads are accepted on decode (see `crsf_rc_channels_payload_len`).
pub let crsf_link_stats_payload_len : Int32 = 10

///|
/// Minimum valid CRSF `len` field (`type` + `crc8`).
pub let crsf_min_len : Int32 = 2

///|
/// Maximum valid CRSF `len` field (64-byte max total frame minus sync & len).
pub let crsf_max_len : Int32 = 62

///|
/// Return `true` if `addr` is a CRSF sync/address byte supported by this
/// library: broadcast `0x00`, FC `0xC8`, handset `0xEA`, TX `0xEE`, RX `0xEC`.
/// Shared by the single-frame decoder and the streaming parser.
pub fn is_valid_crsf_address(addr : Int32) -> Bool {
  addr == crsf_address_broadcast ||
  addr == crsf_address_fc ||
  addr == crsf_address_handset ||
  addr == crsf_address_tx ||
  addr == crsf_address_rx
}

///|
/// Compute CRC8 DVB-S2 (polynomial `0xD5`, init `0x00`, no reflection,
/// no final XOR) over `data[start..end]`.
///
/// Returns `-1` (outside the valid `0..255` result range) when the range is
/// invalid: `start < 0`, `start > end`, or `end > data.length()`. Callers must
/// check for `-1` before converting the result to a `Byte`. An empty range
/// (`start == end`) is valid and yields `0`.
pub fn crc8_dvb_s2(
  data : Bytes,
  start~ : Int32 = 0,
  end~ : Int32 = data.length(),
) -> Int32 {
  if start < 0 || start > end || end > data.length() {
    return -1
  }
  let mut crc = 0
  for i = start; i < end; i = i + 1 {
    crc = crc ^ data[i].to_int()
    for _j = 0; _j < 8; _j = _j + 1 {
      if (crc & 0x80) != 0 {
        crc = ((crc << 1) ^ 0xD5) & 0xFF
      } else {
        crc = (crc << 1) & 0xFF
      }
    }
  }
  crc
}

///|
fn byte_to_i8(b : Int32) -> Int32 {
  let v = b & 0xFF
  if v >= 128 {
    v - 256
  } else {
    v
  }
}

///|
fn validate_u8(field : String, value : Int32) -> Result[Byte, DecodeError] {
  if value < 0 || value > 255 {
    Err(InvalidValue(field~, value~))
  } else {
    Ok(value.to_byte())
  }
}

///|
fn validate_i8(field : String, value : Int32) -> Result[Byte, DecodeError] {
  if value < -128 || value > 127 {
    Err(InvalidValue(field~, value~))
  } else {
    Ok((value & 0xFF).to_byte())
  }
}

///|
fn crsf_valid_addresses_bytes() -> Bytes {
  Bytes::from_array([
    crsf_address_broadcast.to_byte(),
    crsf_address_fc.to_byte(),
    crsf_address_handset.to_byte(),
    crsf_address_rx.to_byte(),
    crsf_address_tx.to_byte(),
  ])
}

///|
fn build_crsf_frame(
  addr : Int32,
  frame_type : Int32,
  payload : Array[Byte],
) -> Result[Bytes, DecodeError] {
  if !is_valid_crsf_address(addr) {
    return Err(InvalidValue(field="addr", value=addr))
  }
  let field_len = payload.length() + 2
  if field_len < crsf_min_len || field_len > crsf_max_len {
    return Err(
      InvalidLengthRange(min=crsf_min_len, max=crsf_max_len, actual=field_len),
    )
  }
  let body : Array[Byte] = []
  body.push(frame_type.to_byte())
  for b in payload {
    body.push(b)
  }
  let crc = crc8_dvb_s2(Bytes::from_array(body))
  let out : Array[Byte] = []
  out.push(addr.to_byte())
  out.push(field_len.to_byte())
  for b in body {
    out.push(b)
  }
  out.push(crc.to_byte())
  Ok(Bytes::from_array(out))
}

///|
/// Encode 16 × 11-bit RC channels into a CRSF `0x16` frame (26 bytes total).
pub fn encode_crsf_channels(
  channels : Array[Int32],
  addr~ : Int32 = crsf_address_fc,
) -> Result[Bytes, DecodeError] {
  let packed = match pack_16ch_11bit(channels) {
    Ok(p) => p
    Err(err) => return Err(err)
  }
  build_crsf_frame(addr, crsf_frametype_rc_channels, packed)
}

///|
/// Encode a `LinkStats` struct into a CRSF `0x14` frame (14 bytes total).
pub fn encode_crsf_link_stats(
  stats : LinkStats,
  addr~ : Int32 = crsf_address_fc,
) -> Result[Bytes, DecodeError] {
  let b0 = match validate_u8("uplink_rssi_ant1", stats.uplink_rssi_ant1) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let b1 = match validate_u8("uplink_rssi_ant2", stats.uplink_rssi_ant2) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let b2 = match validate_u8("uplink_link_quality", stats.uplink_link_quality) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let b3 = match validate_i8("uplink_snr", stats.uplink_snr) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let b4 = match validate_u8("active_antenna", stats.active_antenna) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let b5 = match validate_u8("rf_mode", stats.rf_mode) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let b6 = match validate_u8("uplink_tx_power", stats.uplink_tx_power) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let b7 = match validate_u8("downlink_rssi", stats.downlink_rssi) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let b8 = match
    validate_u8("downlink_link_quality", stats.downlink_link_quality) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let b9 = match validate_i8("downlink_snr", stats.downlink_snr) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let payload : Array[Byte] = [b0, b1, b2, b3, b4, b5, b6, b7, b8, b9]
  build_crsf_frame(addr, crsf_frametype_link_stats, payload)
}

///|
/// Encode a unified `RcFrame` as a CRSF frame:
/// emits `0x14` Link Statistics when `link_stats` is `Some(_)` and `channels`
/// is empty, otherwise emits `0x16` RC Channels Packed.
///
/// NOTE: For backward compatibility and explicit cross-protocol conversion
/// (for example re-encoding a decoded SBUS frame's 16 channels as CRSF `0x16`),
/// this function ignores `frame.protocol`, prefers `channels` when both
/// `channels` and `link_stats` are set, and omits SBUS-only flags. Use
/// `encode_crsf_strict` to enforce `frame.protocol == Crsf` and reject
/// conflicting or unencodable fields.
pub fn encode_crsf(
  frame : RcFrame,
  addr~ : Int32 = crsf_address_fc,
) -> Result[Bytes, DecodeError] {
  match (frame.link_stats, frame.channels.length()) {
    (Some(stats), 0) => encode_crsf_link_stats(stats, addr~)
    _ => encode_crsf_channels(frame.channels, addr~)
  }
}

///|
/// Strictly encode a unified `RcFrame` as a CRSF frame, refusing cross-protocol
/// implicit conversion and refusing to silently drop unencodable or conflicting
/// fields:
/// - Rejects frames whose `frame.protocol != Crsf` (`ProtocolMismatch`).
/// - Rejects SBUS-only flags (`ch17`, `ch18`, `frame_lost`, `failsafe`).
/// - Rejects frames carrying both `channels` and `link_stats`.
/// - Rejects frames carrying neither `channels` nor `link_stats`.
pub fn encode_crsf_strict(
  frame : RcFrame,
  addr~ : Int32 = crsf_address_fc,
) -> Result[Bytes, DecodeError] {
  if frame.protocol != Crsf {
    return Err(ProtocolMismatch(expected=Crsf, actual=frame.protocol))
  }
  if frame.ch17 || frame.ch18 || frame.frame_lost || frame.failsafe {
    return Err(InvalidValue(field="crsf.flags", value=1))
  }
  match (frame.link_stats, frame.channels.length()) {
    (Some(stats), 0) => encode_crsf_link_stats(stats, addr~)
    (Some(_), n) => Err(InvalidValue(field="crsf.conflicting_fields", value=n))
    (None, 0) => Err(InvalidLength(expected=16, actual=0))
    (None, _) => encode_crsf_channels(frame.channels, addr~)
  }
}

///|
/// Parse the type and payload bytes of a CRSF frame whose address, length, and
/// CRC8 DVB-S2 have already been verified. Shared by `decode_crsf` and
/// `StreamParser` so complete packets compute CRC only once.
fn decode_crsf_payload(
  bytes : Bytes,
  field_len : Int32,
) -> Result[RcFrame, DecodeError] {
  let frame_type = bytes[2].to_int()
  let payload_len = field_len - 2
  if frame_type == crsf_frametype_rc_channels {
    if payload_len < crsf_rc_channels_payload_len {
      return Err(
        InvalidLength(expected=crsf_rc_channels_payload_len, actual=payload_len),
      )
    }
    let channels = unpack_16ch_11bit(bytes, 3)
    Ok(RcFrame::new(Crsf, channels))
  } else if frame_type == crsf_frametype_link_stats {
    if payload_len < crsf_link_stats_payload_len {
      return Err(
        InvalidLength(expected=crsf_link_stats_payload_len, actual=payload_len),
      )
    }
    let stats : LinkStats = {
      uplink_rssi_ant1: bytes[3].to_int(),
      uplink_rssi_ant2: bytes[4].to_int(),
      uplink_link_quality: bytes[5].to_int(),
      uplink_snr: byte_to_i8(bytes[6].to_int()),
      active_antenna: bytes[7].to_int(),
      rf_mode: bytes[8].to_int(),
      uplink_tx_power: bytes[9].to_int(),
      downlink_rssi: bytes[10].to_int(),
      downlink_link_quality: bytes[11].to_int(),
      downlink_snr: byte_to_i8(bytes[12].to_int()),
    }
    Ok(RcFrame::new(Crsf, [], link_stats=Some(stats)))
  } else {
    Err(UnsupportedFrameType(frame_type~))
  }
}

///|
/// Decode a single CRSF frame (`0x16` RC Channels Packed or `0x14` Link
/// Statistics) with CRC8 DVB-S2 verification.
///
/// Rules: `2 <= len <= 62` and `bytes.length() == len + 2` exactly. The CRC
/// covers the type byte and the whole declared payload, including any
/// extension bytes. Only after the CRC matches is the payload checked against
/// the base length of a known type; extension bytes are then ignored.
pub fn decode_crsf(bytes : Bytes) -> Result[RcFrame, DecodeError] {
  let total = bytes.length()
  if total < 4 {
    return Err(Truncated(expected=4, actual=total))
  }
  let addr = bytes[0].to_int()
  if !is_valid_crsf_address(addr) {
    return Err(
      InvalidHeaderSet(
        expected=crsf_valid_addresses_bytes(),
        actual=slice_bytes(bytes, 0, 1),
      ),
    )
  }
  let field_len = bytes[1].to_int()
  if field_len < crsf_min_len || field_len > crsf_max_len {
    return Err(
      InvalidLengthRange(min=crsf_min_len, max=crsf_max_len, actual=field_len),
    )
  }
  let expected_total = field_len + 2
  if total < expected_total {
    return Err(Truncated(expected=expected_total, actual=total))
  }
  if total > expected_total {
    return Err(InvalidLength(expected=expected_total, actual=total))
  }
  let expected_crc = crc8_dvb_s2(bytes, start=2, end=expected_total - 1)
  let actual_crc = bytes[expected_total - 1].to_int()
  if expected_crc != actual_crc {
    return Err(InvalidChecksum(expected=expected_crc, actual=actual_crc))
  }
  decode_crsf_payload(bytes, field_len)
}

///|
/// Convenience helper to decode a CRSF `0x14` frame directly into `LinkStats`.
pub fn decode_crsf_link_stats(bytes : Bytes) -> Result[LinkStats, DecodeError] {
  match decode_crsf(bytes) {
    Ok(frame) =>
      match frame.link_stats {
        Some(stats) => Ok(stats)
        None => Err(UnsupportedFrameType(frame_type=crsf_frametype_rc_channels))
      }
    Err(err) => Err(err)
  }
}
