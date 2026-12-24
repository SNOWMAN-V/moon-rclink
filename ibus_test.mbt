///|
fn flip_ibus_byte(data : Bytes, idx : Int32, mask : Int32) -> Bytes {
  let out : Array[Byte] = []
  for i = 0; i < data.length(); i = i + 1 {
    if i == idx {
      out.push((data[i].to_int() ^ mask).to_byte())
    } else {
      out.push(data[i])
    }
  }
  Bytes::from_array(out)
}

///|
fn ibus_slice(data : Bytes, start : Int32, end : Int32) -> Bytes {
  let out : Array[Byte] = []
  for i = start; i < end; i = i + 1 {
    out.push(data[i])
  }
  Bytes::from_array(out)
}

///|
test "ibus roundtrip with 14 standard RC channels" {
  let ch : Array[Int32] = [
    1500, 1500, 1000, 2000, 1200, 1800, 1100, 1900, 1300, 1700, 1400, 1600, 1505,
    1495,
  ]
  let encoded = match @moon_rclink.encode_ibus_channels(ch) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  assert_eq(encoded.length(), 32)
  assert_eq(encoded[0].to_int(), 0x20)
  assert_eq(encoded[1].to_int(), 0x40)
  match @moon_rclink.decode_ibus(encoded) {
    Ok(frame) => {
      assert_eq(frame.protocol, @moon_rclink.Ibus)
      assert_eq(frame.channels, ch)
      assert_eq(@moon_rclink.encode_ibus(frame), Ok(encoded))
    }
    Err(_) => assert_true(false)
  }
}

///|
test "ibus supports full 16-bit channel boundary values" {
  let ch : Array[Int32] = [
    0, 65535, 1024, 2047, 32768, 1000, 2000, 0x1234, 0xABCD, 0, 65535, 1500, 255,
    256,
  ]
  let encoded = match @moon_rclink.encode_ibus_channels(ch) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  assert_eq(@moon_rclink.decode_ibus(encoded).map(fn(f) { f.channels }), Ok(ch))
}

///|
test "ibus checksum matches 0xFFFF minus sum of first 30 bytes" {
  let ch : Array[Int32] = [
    1500, 1500, 1500, 1500, 1500, 1500, 1500, 1500, 1500, 1500, 1500, 1500, 1500,
    1500,
  ]
  let encoded = match @moon_rclink.encode_ibus_channels(ch) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  let mut sum = 0
  for i = 0; i < 30; i = i + 1 {
    sum = sum + encoded[i].to_int()
  }
  let expected = (0xFFFF - sum) & 0xFFFF
  let actual = encoded[30].to_int() | (encoded[31].to_int() << 8)
  assert_eq(actual, expected)
  assert_eq(@moon_rclink.ibus_checksum(ibus_slice(encoded, 0, 30)), expected)
}

///|
test "ibus rejects tampered payload and tampered checksum" {
  let ch : Array[Int32] = [
    1500, 1500, 1500, 1500, 1500, 1500, 1500, 1500, 1500, 1500, 1500, 1500, 1500,
    1500,
  ]
  let encoded = match @moon_rclink.encode_ibus_channels(ch) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  let bad_payload = flip_ibus_byte(encoded, 6, 0x01)
  match @moon_rclink.decode_ibus(bad_payload) {
    Err(@moon_rclink.InvalidChecksum(..)) => assert_true(true)
    _ => assert_true(false)
  }
  let bad_csum = flip_ibus_byte(encoded, 31, 0x01)
  match @moon_rclink.decode_ibus(bad_csum) {
    Err(@moon_rclink.InvalidChecksum(..)) => assert_true(true)
    _ => assert_true(false)
  }
}

///|
test "ibus rejects invalid header bytes" {
  let ch : Array[Int32] = [
    1500, 1500, 1500, 1500, 1500, 1500, 1500, 1500, 1500, 1500, 1500, 1500, 1500,
    1500,
  ]
  let encoded = match @moon_rclink.encode_ibus_channels(ch) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  match @moon_rclink.decode_ibus(flip_ibus_byte(encoded, 0, 0x01)) {
    Err(@moon_rclink.InvalidHeader(..)) => assert_true(true)
    _ => assert_true(false)
  }
  match @moon_rclink.decode_ibus(flip_ibus_byte(encoded, 1, 0x01)) {
    Err(@moon_rclink.InvalidHeader(..)) => assert_true(true)
    _ => assert_true(false)
  }
}

///|
test "ibus rejects truncated and oversized frames" {
  let short = Bytes::from_array([(0x20).to_byte(), (0x40).to_byte()])
  match @moon_rclink.decode_ibus(short) {
    Err(@moon_rclink.Truncated(expected=32, actual=2)) => assert_true(true)
    _ => assert_true(false)
  }
  let arr : Array[Byte] = []
  for _i = 0; _i < 33; _i = _i + 1 {
    arr.push((0x00).to_byte())
  }
  arr[0] = (0x20).to_byte()
  arr[1] = (0x40).to_byte()
  match @moon_rclink.decode_ibus(Bytes::from_array(arr)) {
    Err(@moon_rclink.InvalidLength(expected=32, actual=33)) => assert_true(true)
    _ => assert_true(false)
  }
}

///|
test "ibus encode validates channel count and u16 bounds" {
  let short : Array[Int32] = [1500, 1500, 1500]
  match @moon_rclink.encode_ibus_channels(short) {
    Err(@moon_rclink.InvalidLength(expected=14, actual=3)) => assert_true(true)
    _ => assert_true(false)
  }
  let too_high : Array[Int32] = [
    1500, 1500, 65536, 1500, 1500, 1500, 1500, 1500, 1500, 1500, 1500, 1500, 1500,
    1500,
  ]
  match @moon_rclink.encode_ibus_channels(too_high) {
    Err(@moon_rclink.InvalidValue(field="channel[2]", value=65536)) =>
      assert_true(true)
    _ => assert_true(false)
  }
  let negative : Array[Int32] = [
    -5, 1500, 1500, 1500, 1500, 1500, 1500, 1500, 1500, 1500, 1500, 1500, 1500, 1500,
  ]
  match @moon_rclink.encode_ibus_channels(negative) {
    Err(@moon_rclink.InvalidValue(field="channel[0]", value=-5)) =>
      assert_true(true)
    _ => assert_true(false)
  }
}

///|
test "ibus normalization clamps out-of-range values and applies deadband" {
  assert_eq(@moon_rclink.channel_to_us(@moon_rclink.Ibus, 900), 1000)
  assert_eq(@moon_rclink.channel_to_us(@moon_rclink.Ibus, 2200), 2000)
  assert_eq(@moon_rclink.channel_to_us(@moon_rclink.Ibus, 1500), 1500)
  assert_eq(
    @moon_rclink.channel_to_us(@moon_rclink.Ibus, 1515, deadband=0.05),
    1500,
  )
  let norm_lo = @moon_rclink.normalize_channel(@moon_rclink.Ibus, 900)
  let norm_hi = @moon_rclink.normalize_channel(@moon_rclink.Ibus, 2200)
  assert_eq(norm_lo, -1.0)
  assert_eq(norm_hi, 1.0)
}

///|
test "top-level facade dispatches encode and decode for all protocols" {
  let sbus_ch : Array[Int32] = [
    992, 992, 172, 1811, 0, 2047, 1024, 992, 992, 992, 992, 992, 992, 992, 992, 992,
  ]
  let ibus_ch : Array[Int32] = [
    1500, 1400, 1300, 1200, 1100, 1000, 2000, 1900, 1800, 1700, 1600, 1500, 1500,
    1500,
  ]
  let f_sbus = @moon_rclink.RcFrame::new(@moon_rclink.Sbus, sbus_ch)
  let f_crsf = @moon_rclink.RcFrame::new(@moon_rclink.Crsf, sbus_ch)
  let f_ibus = @moon_rclink.RcFrame::new(@moon_rclink.Ibus, ibus_ch)

  for f in [f_sbus, f_crsf, f_ibus] {
    let encoded = match @moon_rclink.encode(f) {
      Ok(b) => b
      Err(_) => {
        assert_true(false)
        return
      }
    }
    assert_eq(@moon_rclink.decode(f.protocol, encoded), Ok(f))
  }
}

///|
test "decode error format produces readable diagnostics" {
  let msg = @moon_rclink.InvalidFooter(expected=0x00, actual=0xFF).format()
  assert_true(msg.contains("invalid footer"))
  assert_true(msg.contains("0x00"))
  assert_true(msg.contains("0xFF"))
  assert_eq(@moon_rclink.Protocol::Sbus.name(), "SBUS")
  assert_eq(@moon_rclink.Protocol::Crsf.name(), "CRSF")
  assert_eq(@moon_rclink.Protocol::Ibus.name(), "iBUS")
}
