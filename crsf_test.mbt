///|
fn flip_crsf_byte(data : Bytes, idx : Int32, mask : Int32) -> Bytes {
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
test "crc8 dvb-s2 matches standard test vector 123456789" {
  let vec = b"123456789"
  assert_eq(@moon_rclink.crc8_dvb_s2(vec), 0xBC)
  assert_eq(@moon_rclink.crc8(b""), 0x00)
}

///|
test "crsf 0x16 rc channels roundtrip and exact frame layout" {
  let ch : Array[Int32] = [
    172, 992, 1811, 1024, 0, 2047, 500, 1500, 123, 456, 789, 1011, 1213, 1415, 1617,
    1819,
  ]
  let encoded = match @moon_rclink.encode_crsf_channels(ch) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  assert_eq(encoded.length(), 26)
  assert_eq(encoded[0].to_int(), 0xC8)
  assert_eq(encoded[1].to_int(), 24)
  assert_eq(encoded[2].to_int(), 0x16)
  match @moon_rclink.decode_crsf(encoded) {
    Ok(frame) => {
      assert_eq(frame.protocol, @moon_rclink.Crsf)
      assert_eq(frame.channels, ch)
      assert_eq(frame.link_stats, None)
      assert_eq(@moon_rclink.encode_crsf(frame), Ok(encoded))
    }
    Err(_) => assert_true(false)
  }
}

///|
test "crsf 0x16 11-bit boundary values 0, 1024, 2047" {
  let ch : Array[Int32] = [
    0, 1024, 2047, 2047, 1024, 0, 0, 1024, 2047, 0, 1024, 2047, 1024, 2047, 0, 1024,
  ]
  let encoded = match
    @moon_rclink.encode_crsf_channels(ch, addr=@moon_rclink.crsf_address_rx) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  assert_eq(encoded[0].to_int(), @moon_rclink.crsf_address_rx)
  assert_eq(@moon_rclink.decode_crsf(encoded).map(fn(f) { f.channels }), Ok(ch))
}

///|
test "crsf 0x16 rejects tampered payload bit" {
  let ch : Array[Int32] = [
    992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992,
  ]
  let encoded = match @moon_rclink.encode_crsf_channels(ch) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  let bad = flip_crsf_byte(encoded, 10, 0x01)
  match @moon_rclink.decode_crsf(bad) {
    Err(@moon_rclink.InvalidChecksum(..)) => assert_true(true)
    _ => assert_true(false)
  }
}

///|
test "crsf 0x16 rejects tampered crc byte" {
  let ch : Array[Int32] = [
    992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992,
  ]
  let encoded = match @moon_rclink.encode_crsf_channels(ch) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  let bad = flip_crsf_byte(encoded, 25, 0x80)
  match @moon_rclink.decode_crsf(bad) {
    Err(@moon_rclink.InvalidChecksum(..)) => assert_true(true)
    _ => assert_true(false)
  }
}

///|
test "crsf 0x14 link statistics roundtrip with negative snr" {
  let stats : @moon_rclink.LinkStats = {
    uplink_rssi_ant1: 72,
    uplink_rssi_ant2: 80,
    uplink_link_quality: 98,
    uplink_snr: -12,
    active_antenna: 1,
    rf_mode: 3,
    uplink_tx_power: 4,
    downlink_rssi: 65,
    downlink_link_quality: 100,
    downlink_snr: -128,
  }
  let encoded = match @moon_rclink.encode_crsf_link_stats(stats) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  assert_eq(encoded.length(), 14)
  assert_eq(encoded[1].to_int(), 12)
  assert_eq(encoded[2].to_int(), 0x14)
  match @moon_rclink.decode_crsf(encoded) {
    Ok(frame) => {
      assert_eq(frame.protocol, @moon_rclink.Crsf)
      assert_eq(frame.channels.length(), 0)
      assert_eq(frame.link_stats, Some(stats))
      assert_eq(@moon_rclink.encode_crsf(frame), Ok(encoded))
    }
    Err(_) => assert_true(false)
  }
  assert_eq(@moon_rclink.decode_crsf_link_stats(encoded), Ok(stats))
}

///|
test "crsf link stats helper conversions" {
  let stats : @moon_rclink.LinkStats = {
    uplink_rssi_ant1: 70,
    uplink_rssi_ant2: 75,
    uplink_link_quality: 100,
    uplink_snr: 6,
    active_antenna: 0,
    rf_mode: 2,
    uplink_tx_power: 3,
    downlink_rssi: 64,
    downlink_link_quality: 99,
    downlink_snr: 5,
  }
  assert_eq(stats.uplink_rssi1_dbm(), -70)
  assert_eq(stats.uplink_rssi2_dbm(), -75)
  assert_eq(stats.downlink_rssi_dbm(), -64)
  assert_eq(stats.tx_power_mw(), 100)
}

///|
test "crsf 0x14 rejects tampered crc" {
  let stats : @moon_rclink.LinkStats = {
    uplink_rssi_ant1: 60,
    uplink_rssi_ant2: 61,
    uplink_link_quality: 100,
    uplink_snr: 4,
    active_antenna: 0,
    rf_mode: 1,
    uplink_tx_power: 2,
    downlink_rssi: 62,
    downlink_link_quality: 100,
    downlink_snr: 3,
  }
  let encoded = match @moon_rclink.encode_crsf_link_stats(stats) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  let bad = flip_crsf_byte(encoded, 4, 0x02)
  match @moon_rclink.decode_crsf_link_stats(bad) {
    Err(@moon_rclink.InvalidChecksum(..)) => assert_true(true)
    _ => assert_true(false)
  }
}

///|
test "crsf rejects invalid sync address and truncated frame" {
  let bad_sync = Bytes::from_array([
    (0xAA).to_byte(),
    (0x02).to_byte(),
    (0x16).to_byte(),
    (0x00).to_byte(),
  ])
  match @moon_rclink.decode_crsf(bad_sync) {
    Err(@moon_rclink.InvalidHeaderSet(..)) => assert_true(true)
    _ => assert_true(false)
  }
  let trunc = Bytes::from_array([
    (0xC8).to_byte(),
    (0x18).to_byte(),
    (0x16).to_byte(),
    (0x00).to_byte(),
  ])
  match @moon_rclink.decode_crsf(trunc) {
    Err(@moon_rclink.Truncated(expected=26, actual=4)) => assert_true(true)
    _ => assert_true(false)
  }
}

///|
test "crsf rejects unsupported frame type with valid crc" {
  let body = Bytes::from_array([
    (0x08).to_byte(),
    (0x01).to_byte(),
    (0x02).to_byte(),
  ])
  let crc = @moon_rclink.crc8(body)
  let frame = Bytes::from_array([
    (0xC8).to_byte(),
    (0x04).to_byte(),
    (0x08).to_byte(),
    (0x01).to_byte(),
    (0x02).to_byte(),
    crc.to_byte(),
  ])
  match @moon_rclink.decode_crsf(frame) {
    Err(@moon_rclink.UnsupportedFrameType(frame_type=0x08)) => assert_true(true)
    _ => assert_true(false)
  }
}

///|
test "crsf rejects invalid len field and oversized buffer" {
  let bad_len = Bytes::from_array([
    (0xC8).to_byte(),
    (0x01).to_byte(),
    (0x16).to_byte(),
    (0x00).to_byte(),
  ])
  match @moon_rclink.decode_crsf(bad_len) {
    Err(@moon_rclink.InvalidLengthRange(min=2, max=62, actual=1)) =>
      assert_true(true)
    _ => assert_true(false)
  }
  let stats : @moon_rclink.LinkStats = {
    uplink_rssi_ant1: 50,
    uplink_rssi_ant2: 50,
    uplink_link_quality: 100,
    uplink_snr: 0,
    active_antenna: 0,
    rf_mode: 0,
    uplink_tx_power: 1,
    downlink_rssi: 50,
    downlink_link_quality: 100,
    downlink_snr: 0,
  }
  let encoded = match @moon_rclink.encode_crsf_link_stats(stats) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  let arr : Array[Byte] = []
  for i = 0; i < encoded.length(); i = i + 1 {
    arr.push(encoded[i])
  }
  arr.push((0x00).to_byte())
  match @moon_rclink.decode_crsf(Bytes::from_array(arr)) {
    Err(@moon_rclink.InvalidLength(expected=14, actual=15)) => assert_true(true)
    _ => assert_true(false)
  }
}

///|
test "crsf encode rejects invalid snr and invalid address" {
  let bad_stats : @moon_rclink.LinkStats = {
    uplink_rssi_ant1: 50,
    uplink_rssi_ant2: 50,
    uplink_link_quality: 100,
    uplink_snr: 128,
    active_antenna: 0,
    rf_mode: 0,
    uplink_tx_power: 1,
    downlink_rssi: 50,
    downlink_link_quality: 100,
    downlink_snr: 0,
  }
  match @moon_rclink.encode_crsf_link_stats(bad_stats) {
    Err(@moon_rclink.InvalidValue(field="uplink_snr", value=128)) =>
      assert_true(true)
    _ => assert_true(false)
  }
  let ch : Array[Int32] = [
    992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992,
  ]
  match @moon_rclink.encode_crsf_channels(ch, addr=0x99) {
    Err(@moon_rclink.InvalidValue(field="addr", value=0x99)) =>
      assert_true(true)
    _ => assert_true(false)
  }
}
