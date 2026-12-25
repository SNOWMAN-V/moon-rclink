///|
/// FlySky iBUS fixed frame length in bytes.
pub let ibus_frame_len : Int32 = 32

///|
/// FlySky iBUS first header byte (frame length = `0x20` = 32).
pub let ibus_header_len : Int32 = 0x20

///|
/// FlySky iBUS second header byte (command = channel data).
pub let ibus_header_cmd : Int32 = 0x40

///|
/// Number of 16-bit little-endian channels carried in an iBUS frame.
pub let ibus_channel_count : Int32 = 14

///|
/// Compute the FlySky iBUS 16-bit complement checksum:
/// `0xFFFF - sum(data[start..end])` masked to 16 bits.
///
/// Returns `-1` (outside the valid `0..65535` result range) when the range is
/// invalid: `start < 0`, `start > end`, or `end > data.length()`. An empty
/// range (`start == end`) is valid and yields `0xFFFF`.
pub fn calc_ibus_checksum(
  data : Bytes,
  start~ : Int32 = 0,
  end~ : Int32 = data.length(),
) -> Int32 {
  if start < 0 || start > end || end > data.length() {
    return -1
  }
  let mut sum = 0
  for i = start; i < end; i = i + 1 {
    sum = sum + data[i].to_int()
  }
  (0xFFFF - sum) & 0xFFFF
}

///|
/// Decode a 32-byte FlySky iBUS frame into a unified `RcFrame`.
pub fn decode_ibus(bytes : Bytes) -> Result[RcFrame, DecodeError] {
  let len = bytes.length()
  if len < ibus_frame_len {
    return Err(Truncated(expected=ibus_frame_len, actual=len))
  }
  if len > ibus_frame_len {
    return Err(InvalidLength(expected=ibus_frame_len, actual=len))
  }
  if bytes[0].to_int() != ibus_header_len ||
    bytes[1].to_int() != ibus_header_cmd {
    return Err(
      InvalidHeader(
        expected=Bytes::from_array([
          ibus_header_len.to_byte(),
          ibus_header_cmd.to_byte(),
        ]),
        actual=slice_bytes(bytes, 0, 2),
      ),
    )
  }
  let expected_checksum = calc_ibus_checksum(bytes, start=0, end=30)
  let actual_checksum = bytes[30].to_int() | (bytes[31].to_int() << 8)
  if expected_checksum != actual_checksum {
    return Err(
      InvalidChecksum(expected=expected_checksum, actual=actual_checksum),
    )
  }
  let channels : Array[Int32] = []
  for i = 0; i < ibus_channel_count; i = i + 1 {
    let base = 2 + i * 2
    let value = bytes[base].to_int() | (bytes[base + 1].to_int() << 8)
    channels.push(value)
  }
  Ok(RcFrame::new(Ibus, channels))
}

///|
/// Encode 14 × 16-bit unsigned channel values into a 32-byte FlySky iBUS frame.
pub fn encode_ibus_channels(
  channels : Array[Int32],
) -> Result[Bytes, DecodeError] {
  if channels.length() != ibus_channel_count {
    return Err(
      InvalidLength(expected=ibus_channel_count, actual=channels.length()),
    )
  }
  let out : Array[Byte] = []
  out.push(ibus_header_len.to_byte())
  out.push(ibus_header_cmd.to_byte())
  for i = 0; i < ibus_channel_count; i = i + 1 {
    let ch = channels[i]
    if ch < 0 || ch > 0xFFFF {
      return Err(InvalidValue(field="channel[\{i}]", value=ch))
    }
    out.push((ch & 0xFF).to_byte())
    out.push(((ch >> 8) & 0xFF).to_byte())
  }
  let checksum = calc_ibus_checksum(Bytes::from_array(out), start=0, end=30)
  out.push((checksum & 0xFF).to_byte())
  out.push(((checksum >> 8) & 0xFF).to_byte())
  Ok(Bytes::from_array(out))
}

///|
/// Encode a unified `RcFrame` as a 32-byte FlySky iBUS frame.
pub fn encode_ibus(frame : RcFrame) -> Result[Bytes, DecodeError] {
  encode_ibus_channels(frame.channels)
}
