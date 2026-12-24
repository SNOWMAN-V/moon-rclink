///|
fn approx_eq(a : Double, b : Double, eps : Double) -> Bool {
  (a - b).abs() <= eps
}

///|
fn flip_sbus_byte(data : Bytes, idx : Int32, mask : Int32) -> Bytes {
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
test "sbus roundtrip with mixed channels and all flags" {
  let ch : Array[Int32] = [
    172, 992, 1811, 0, 2047, 1024, 512, 1536, 123, 456, 789, 1234, 1600, 1999, 255,
    1,
  ]
  let encoded = match
    @moon_rclink.encode_sbus_channels(
      ch,
      ch17=true,
      ch18=true,
      frame_lost=true,
      failsafe=true,
    ) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  assert_eq(encoded.length(), 25)
  assert_eq(encoded[0].to_int(), 0x0F)
  assert_eq(encoded[23].to_int(), 0x0F)
  assert_eq(encoded[24].to_int(), 0x00)
  match @moon_rclink.decode_sbus(encoded) {
    Ok(frame) => {
      assert_eq(frame.protocol, @moon_rclink.Sbus)
      assert_eq(frame.channels, ch)
      assert_true(frame.ch17)
      assert_true(frame.ch18)
      assert_true(frame.frame_lost)
      assert_true(frame.failsafe)
      assert_true(frame.has_alert())
      assert_eq(@moon_rclink.encode_sbus(frame), Ok(encoded))
    }
    Err(_) => assert_true(false)
  }
}

///|
test "sbus 11-bit boundary values 0, 1024, 2047" {
  let ch : Array[Int32] = [
    0, 1024, 2047, 0, 2047, 1024, 0, 2047, 1024, 0, 2047, 1024, 0, 2047, 1024, 2047,
  ]
  let encoded = match @moon_rclink.encode_sbus_channels(ch) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  match @moon_rclink.decode_sbus(encoded) {
    Ok(frame) => {
      assert_eq(frame.channels, ch)
      assert_false(frame.has_alert())
    }
    Err(_) => assert_true(false)
  }
}

///|
test "sbus alternating bit patterns preserve every bit" {
  let ch : Array[Int32] = [
    0x555, 0x2AA, 0x555, 0x2AA, 0x7FF, 0x000, 0x400, 0x3FF, 0x001, 0x7FE, 0x155,
    0x6AA, 0x0F0, 0x70F, 0x333, 0x4CC,
  ]
  let encoded = match @moon_rclink.encode_sbus_channels(ch) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  assert_eq(@moon_rclink.decode_sbus(encoded).map(fn(f) { f.channels }), Ok(ch))
}

///|
test "sbus rejects invalid header" {
  let ch : Array[Int32] = [
    992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992,
  ]
  let encoded = match @moon_rclink.encode_sbus_channels(ch) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  let bad = flip_sbus_byte(encoded, 0, 0x01)
  match @moon_rclink.decode_sbus(bad) {
    Err(@moon_rclink.InvalidHeader(..)) => assert_true(true)
    _ => assert_true(false)
  }
}

///|
test "sbus rejects invalid footer" {
  let ch : Array[Int32] = [
    992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992,
  ]
  let encoded = match @moon_rclink.encode_sbus_channels(ch) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  let bad = flip_sbus_byte(encoded, 24, 0x04)
  match @moon_rclink.decode_sbus(bad) {
    Err(@moon_rclink.InvalidFooter(expected=0x00, actual=0x04)) =>
      assert_true(true)
    _ => assert_true(false)
  }
}

///|
test "sbus rejects truncated and oversized frames" {
  let short = Bytes::from_array([(0x0F).to_byte(), (0x00).to_byte()])
  match @moon_rclink.decode_sbus(short) {
    Err(@moon_rclink.Truncated(expected=25, actual=2)) => assert_true(true)
    _ => assert_true(false)
  }
  let long_arr : Array[Byte] = []
  for _i = 0; _i < 26; _i = _i + 1 {
    long_arr.push((0x00).to_byte())
  }
  long_arr[0] = (0x0F).to_byte()
  match @moon_rclink.decode_sbus(Bytes::from_array(long_arr)) {
    Err(@moon_rclink.InvalidLength(expected=25, actual=26)) => assert_true(true)
    _ => assert_true(false)
  }
}

///|
test "sbus encode validates channel count and 11-bit bounds" {
  let short : Array[Int32] = [992, 992]
  match @moon_rclink.encode_sbus_channels(short) {
    Err(@moon_rclink.InvalidLength(expected=16, actual=2)) => assert_true(true)
    _ => assert_true(false)
  }
  let high : Array[Int32] = [
    992, 992, 992, 2048, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992,
  ]
  match @moon_rclink.encode_sbus_channels(high) {
    Err(@moon_rclink.InvalidValue(field="channel[3]", value=2048)) =>
      assert_true(true)
    _ => assert_true(false)
  }
  let low : Array[Int32] = [
    -1, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992,
  ]
  match @moon_rclink.encode_sbus_channels(low) {
    Err(@moon_rclink.InvalidValue(field="channel[0]", value=-1)) =>
      assert_true(true)
    _ => assert_true(false)
  }
}

///|
test "normalize sbus channel and full 11-bit range with clamping" {
  assert_true(
    approx_eq(
      @moon_rclink.normalize_channel(@moon_rclink.Sbus, 172),
      -1.0,
      0.001,
    ),
  )
  assert_true(
    approx_eq(
      @moon_rclink.normalize_channel(@moon_rclink.Sbus, 1811),
      1.0,
      0.001,
    ),
  )
  assert_true(
    approx_eq(@moon_rclink.normalize_channel(@moon_rclink.Sbus, 0), -1.0, 0.001),
  )
  assert_true(
    approx_eq(
      @moon_rclink.normalize_channel(@moon_rclink.Sbus, 2047),
      1.0,
      0.001,
    ),
  )
  assert_true(approx_eq(@moon_rclink.normalize_11bit(0), -1.0, 0.001))
  assert_true(approx_eq(@moon_rclink.normalize_11bit(2047), 1.0, 0.001))
  assert_true(approx_eq(@moon_rclink.normalize_11bit(1024), 0.0, 0.002))
  assert_eq(@moon_rclink.channel_to_us(@moon_rclink.Sbus, 172), 1000)
  assert_eq(@moon_rclink.channel_to_us(@moon_rclink.Sbus, 1811), 2000)
  assert_eq(@moon_rclink.channel_to_us(@moon_rclink.Sbus, 0), 1000)
  assert_eq(@moon_rclink.channel_to_us(@moon_rclink.Sbus, 2047), 2000)
}

///|
test "deadband suppresses jitter and preserves smooth full range" {
  assert_true(approx_eq(@moon_rclink.apply_deadband(0.03, 0.05), 0.0, 0.0001))
  assert_true(approx_eq(@moon_rclink.apply_deadband(-0.05, 0.05), 0.0, 0.0001))
  assert_true(approx_eq(@moon_rclink.apply_deadband(1.0, 0.1), 1.0, 0.0001))
  assert_true(approx_eq(@moon_rclink.apply_deadband(-1.0, 0.1), -1.0, 0.0001))
  assert_true(approx_eq(@moon_rclink.apply_deadband(0.55, 0.1), 0.5, 0.0001))
  assert_true(approx_eq(@moon_rclink.apply_deadband(0.5, 1.0), 0.0, 0.0001))
  assert_true(approx_eq(@moon_rclink.apply_deadband(2.0, 0.0), 1.0, 0.0001))
}

///|
test "sbus frame batch normalization and microsecond conversion" {
  let frame = @moon_rclink.RcFrame::new(@moon_rclink.Sbus, [172, 992, 1811])
  let norms = @moon_rclink.normalize_channels(frame)
  let us = @moon_rclink.channels_to_us(frame)
  assert_eq(norms.length(), 3)
  assert_true(approx_eq(norms[0], -1.0, 0.001))
  assert_true(approx_eq(norms[1], 0.0, 0.002))
  assert_true(approx_eq(norms[2], 1.0, 0.001))
  assert_eq(us, [1000, 1500, 2000])
}
