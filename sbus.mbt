///|
/// SBUS fixed frame length in bytes.
pub let sbus_frame_len : Int32 = 25

///|
/// SBUS header (start) byte.
pub let sbus_header : Int32 = 0x0F

///|
/// SBUS footer (end) byte.
pub let sbus_footer : Int32 = 0x00

///|
/// Number of 11-bit proportional channels carried in an SBUS frame.
pub let sbus_channel_count : Int32 = 16

///|
/// SBUS flags bitmasks.
let sbus_flag_ch17 : Int32 = 0x01

///|
let sbus_flag_ch18 : Int32 = 0x02

///|
let sbus_flag_frame_lost : Int32 = 0x04

///|
let sbus_flag_failsafe : Int32 = 0x08

///|
fn slice_bytes(data : Bytes, start : Int32, end : Int32) -> Bytes {
  let out : Array[Byte] = []
  for i = start; i < end; i = i + 1 {
    out.push(data[i])
  }
  Bytes::from_array(out)
}

///|
/// Pack 16 × 11-bit unsigned channels (`0..2047`) into 22 bytes using
/// little-endian bit packing (shared by Futaba SBUS and TBS CRSF `0x16`).
fn pack_16ch_11bit(channels : Array[Int32]) -> Result[Array[Byte], DecodeError] {
  if channels.length() != 16 {
    return Err(InvalidLength(expected=16, actual=channels.length()))
  }
  let packed : Array[Byte] = []
  let mut acc = 0
  let mut bits = 0
  for i = 0; i < 16; i = i + 1 {
    let ch = channels[i]
    if ch < 0 || ch > 2047 {
      return Err(InvalidValue(field="channel[\{i}]", value=ch))
    }
    acc = acc | ((ch & 0x7FF) << bits)
    bits = bits + 11
    while bits >= 8 {
      packed.push((acc & 0xFF).to_byte())
      acc = acc >> 8
      bits = bits - 8
    }
  }
  Ok(packed)
}

///|
/// Unpack 22 bytes of little-endian bit-packed data into 16 × 11-bit channels.
fn unpack_16ch_11bit(data : Bytes, offset : Int32) -> Array[Int32] {
  let channels : Array[Int32] = []
  let mut acc = 0
  let mut bits = 0
  for i = 0; i < 22; i = i + 1 {
    acc = acc | (data[offset + i].to_int() << bits)
    bits = bits + 8
    while bits >= 11 && channels.length() < 16 {
      channels.push(acc & 0x7FF)
      acc = acc >> 11
      bits = bits - 11
    }
  }
  channels
}

///|
/// Decode a 25-byte Futaba SBUS frame into a unified `RcFrame`.
pub fn decode_sbus(bytes : Bytes) -> Result[RcFrame, DecodeError] {
  let len = bytes.length()
  if len < sbus_frame_len {
    return Err(Truncated(expected=sbus_frame_len, actual=len))
  }
  if len > sbus_frame_len {
    return Err(InvalidLength(expected=sbus_frame_len, actual=len))
  }
  let header = bytes[0].to_int()
  if header != sbus_header {
    return Err(
      InvalidHeader(
        expected=Bytes::from_array([sbus_header.to_byte()]),
        actual=slice_bytes(bytes, 0, 1),
      ),
    )
  }
  let footer = bytes[24].to_int()
  if footer != sbus_footer {
    return Err(InvalidFooter(expected=sbus_footer, actual=footer))
  }
  let channels = unpack_16ch_11bit(bytes, 1)
  let flags = bytes[23].to_int()
  Ok(
    RcFrame::new(
      Sbus,
      channels,
      ch17=(flags & sbus_flag_ch17) != 0,
      ch18=(flags & sbus_flag_ch18) != 0,
      frame_lost=(flags & sbus_flag_frame_lost) != 0,
      failsafe=(flags & sbus_flag_failsafe) != 0,
    ),
  )
}

///|
/// Encode 16 × 11-bit channels and boolean flags into a 25-byte SBUS frame.
pub fn encode_sbus_channels(
  channels : Array[Int32],
  ch17~ : Bool = false,
  ch18~ : Bool = false,
  frame_lost~ : Bool = false,
  failsafe~ : Bool = false,
) -> Result[Bytes, DecodeError] {
  let packed = match pack_16ch_11bit(channels) {
    Ok(p) => p
    Err(err) => return Err(err)
  }
  let out : Array[Byte] = []
  out.push(sbus_header.to_byte())
  for b in packed {
    out.push(b)
  }
  let mut flags = 0
  if ch17 {
    flags = flags | sbus_flag_ch17
  }
  if ch18 {
    flags = flags | sbus_flag_ch18
  }
  if frame_lost {
    flags = flags | sbus_flag_frame_lost
  }
  if failsafe {
    flags = flags | sbus_flag_failsafe
  }
  out.push(flags.to_byte())
  out.push(sbus_footer.to_byte())
  Ok(Bytes::from_array(out))
}

///|
/// Encode a unified `RcFrame` as a 25-byte Futaba SBUS frame.
pub fn encode_sbus(frame : RcFrame) -> Result[Bytes, DecodeError] {
  encode_sbus_channels(
    frame.channels,
    ch17=frame.ch17,
    ch18=frame.ch18,
    frame_lost=frame.frame_lost,
    failsafe=frame.failsafe,
  )
}
