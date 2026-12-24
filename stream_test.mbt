///|
fn join_bytes(parts : Array[Bytes]) -> Bytes {
  let out : Array[Byte] = []
  for part in parts {
    for i = 0; i < part.length(); i = i + 1 {
      out.push(part[i])
    }
  }
  Bytes::from_array(out)
}

///|
fn sub_bytes(data : Bytes, start : Int32, end : Int32) -> Bytes {
  let out : Array[Byte] = []
  for i = start; i < end; i = i + 1 {
    out.push(data[i])
  }
  Bytes::from_array(out)
}

///|
fn xor_byte(data : Bytes, idx : Int32, mask : Int32) -> Bytes {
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
fn make_ch16(first : Int32) -> Array[Int32] {
  [
    first, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992,
    992,
  ]
}

///|
fn make_ch14(first : Int32) -> Array[Int32] {
  [
    first, 1500, 1500, 1500, 1500, 1500, 1500, 1500, 1500, 1500, 1500, 1500, 1500,
    1500,
  ]
}

///|
fn feed_in_chunks(
  parser : @moon_rclink.StreamParser,
  data : Bytes,
  chunk_size : Int32,
) -> Array[@moon_rclink.RcFrame] {
  let out : Array[@moon_rclink.RcFrame] = []
  let mut pos = 0
  while pos < data.length() {
    let end = if pos + chunk_size < data.length() {
      pos + chunk_size
    } else {
      data.length()
    }
    let frames = parser.feed(sub_bytes(data, pos, end))
    for f in frames {
      out.push(f)
    }
    pos = end
  }
  out
}

///|
test "stream sbus skips leading noise and false sync byte" {
  let f1 = match @moon_rclink.encode_sbus_channels(make_ch16(444)) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  let noise = Bytes::from_array([
    (0xAA).to_byte(),
    (0x0F).to_byte(),
    (0x11).to_byte(),
    (0x22).to_byte(),
  ])
  let parser = @moon_rclink.new_stream_parser(@moon_rclink.Sbus)
  let frames = parser.feed(join_bytes([noise, f1]))
  assert_eq(frames.length(), 1)
  assert_eq(frames[0].channels[0], 444)
  assert_eq(parser.pending_bytes(), 0)
  let st = parser.stats()
  assert_eq(st.valid_frames, 1)
  assert_eq(st.framing_errors, 1)
  assert_eq(st.discarded_bytes, 4)
  assert_eq(st.total_bytes, 29)
}

///|
test "stream sbus extracts back-to-back concatenated frames" {
  let f1 = match @moon_rclink.encode_sbus_channels(make_ch16(100)) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  let f2 = match @moon_rclink.encode_sbus_channels(make_ch16(1024)) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  let f3 = match @moon_rclink.encode_sbus_channels(make_ch16(2047)) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  let parser = @moon_rclink.new_stream_parser(@moon_rclink.Sbus)
  let frames = parser.feed(join_bytes([f1, f2, f3]))
  assert_eq(frames.length(), 3)
  assert_eq(frames[0].channels[0], 100)
  assert_eq(frames[1].channels[0], 1024)
  assert_eq(frames[2].channels[0], 2047)
  assert_eq(parser.stats().valid_frames, 3)
  assert_eq(parser.stats().discarded_bytes, 0)
}

///|
test "stream sbus byte-by-byte fragmented feed recovers all frames" {
  let f1 = match @moon_rclink.encode_sbus_channels(make_ch16(172)) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  let f2 = match @moon_rclink.encode_sbus_channels(make_ch16(1811)) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  let wire = join_bytes([
    Bytes::from_array([(0xDE).to_byte(), (0xAD).to_byte()]),
    f1,
    f2,
  ])
  let parser = @moon_rclink.new_stream_parser(@moon_rclink.Sbus)
  let frames = feed_in_chunks(parser, wire, 1)
  assert_eq(frames.length(), 2)
  assert_eq(frames[0].channels[0], 172)
  assert_eq(frames[1].channels[0], 1811)
  assert_eq(parser.pending_bytes(), 0)
}

///|
test "stream sbus drops corrupted footer frame and recovers next frame" {
  let f_bad = match @moon_rclink.encode_sbus_channels(make_ch16(500)) {
    Ok(b) => xor_byte(b, 24, 0xFF)
    Err(_) => {
      assert_true(false)
      return
    }
  }
  let f_good = match @moon_rclink.encode_sbus_channels(make_ch16(1500)) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  let parser = @moon_rclink.new_stream_parser(@moon_rclink.Sbus)
  let frames = parser.feed(join_bytes([f_bad, f_good]))
  assert_eq(frames.length(), 1)
  assert_eq(frames[0].channels[0], 1500)
  assert_eq(parser.stats().valid_frames, 1)
  assert_true(parser.stats().framing_errors >= 1)
}

///|
test "stream crsf decodes mixed 0x16 and 0x14 concatenated frames" {
  let rc = match @moon_rclink.encode_crsf_channels(make_ch16(888)) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  let stats : @moon_rclink.LinkStats = {
    uplink_rssi_ant1: 71,
    uplink_rssi_ant2: 73,
    uplink_link_quality: 100,
    uplink_snr: 7,
    active_antenna: 0,
    rf_mode: 2,
    uplink_tx_power: 3,
    downlink_rssi: 68,
    downlink_link_quality: 99,
    downlink_snr: -2,
  }
  let ls = match @moon_rclink.encode_crsf_link_stats(stats) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  let noise = Bytes::from_array([
    (0x01).to_byte(),
    (0xC8).to_byte(),
    (0xFF).to_byte(),
  ])
  let parser = @moon_rclink.new_stream_parser(@moon_rclink.Crsf)
  let frames = parser.feed(join_bytes([noise, rc, ls]))
  assert_eq(frames.length(), 2)
  assert_eq(frames[0].channels[0], 888)
  assert_eq(frames[1].link_stats, Some(stats))
  assert_eq(parser.stats().valid_frames, 2)
  assert_eq(parser.stats().framing_errors, 1)
}

///|
test "stream crsf rejects bad crc and resyncs to following valid frame" {
  let bad_rc = match @moon_rclink.encode_crsf_channels(make_ch16(333)) {
    Ok(b) => xor_byte(b, 8, 0x04)
    Err(_) => {
      assert_true(false)
      return
    }
  }
  let good_rc = match @moon_rclink.encode_crsf_channels(make_ch16(1777)) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  let parser = @moon_rclink.new_stream_parser(@moon_rclink.Crsf)
  let frames = parser.feed(join_bytes([bad_rc, good_rc]))
  assert_eq(frames.length(), 1)
  assert_eq(frames[0].channels[0], 1777)
  assert_eq(parser.stats().valid_frames, 1)
  assert_eq(parser.stats().crc_errors, 1)
}

///|
test "stream crsf handles split 3-byte chunks and invalid length false sync" {
  let rc1 = match @moon_rclink.encode_crsf_channels(make_ch16(200)) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  let rc2 = match @moon_rclink.encode_crsf_channels(make_ch16(1900)) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  let fake = Bytes::from_array([(0xC8).to_byte(), (0x01).to_byte()])
  let wire = join_bytes([fake, rc1, rc2])
  let parser = @moon_rclink.new_stream_parser(@moon_rclink.Crsf)
  let frames = feed_in_chunks(parser, wire, 3)
  assert_eq(frames.length(), 2)
  assert_eq(frames[0].channels[0], 200)
  assert_eq(frames[1].channels[0], 1900)
  assert_eq(parser.pending_bytes(), 0)
  assert_eq(parser.stats().framing_errors, 1)
}

///|
test "stream ibus handles noise, false 0x20 header, and bad checksum" {
  let good1 = match @moon_rclink.encode_ibus_channels(make_ch14(1100)) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  let bad = match @moon_rclink.encode_ibus_channels(make_ch14(1400)) {
    Ok(b) => xor_byte(b, 5, 0x08)
    Err(_) => {
      assert_true(false)
      return
    }
  }
  let good2 = match @moon_rclink.encode_ibus_channels(make_ch14(1950)) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  let noise = Bytes::from_array([
    (0x99).to_byte(),
    (0x20).to_byte(),
    (0x20).to_byte(),
  ])
  let parser = @moon_rclink.new_stream_parser(@moon_rclink.Ibus)
  let frames = parser.feed(join_bytes([noise, good1, bad, good2]))
  assert_eq(frames.length(), 2)
  assert_eq(frames[0].channels[0], 1100)
  assert_eq(frames[1].channels[0], 1950)
  assert_eq(parser.stats().valid_frames, 2)
  assert_eq(parser.stats().crc_errors, 1)
}

///|
test "stream ibus splits cleanly right between 0x20 and 0x40 header bytes" {
  let f = match @moon_rclink.encode_ibus_channels(make_ch14(1650)) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  let parser = @moon_rclink.new_stream_parser(@moon_rclink.Ibus)
  let out1 = parser.feed(sub_bytes(f, 0, 1))
  assert_eq(out1.length(), 0)
  assert_eq(parser.pending_bytes(), 1)
  let out2 = parser.feed(sub_bytes(f, 1, 32))
  assert_eq(out2.length(), 1)
  assert_eq(out2[0].channels[0], 1650)
  assert_eq(parser.pending_bytes(), 0)
}

///|
test "stream ibus byte-by-byte feed matches single-shot feed" {
  let f1 = match @moon_rclink.encode_ibus_channels(make_ch14(1000)) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  let f2 = match @moon_rclink.encode_ibus_channels(make_ch14(2000)) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  let wire = join_bytes([f1, f2])
  let p_once = @moon_rclink.new_stream_parser(@moon_rclink.Ibus)
  let p_byte = @moon_rclink.new_stream_parser(@moon_rclink.Ibus)
  assert_eq(p_once.feed(wire), feed_in_chunks(p_byte, wire, 1))
}

///|
test "stream parser tracks pending bytes and resets cleanly" {
  let f = match @moon_rclink.encode_sbus_channels(make_ch16(992)) {
    Ok(b) => b
    Err(_) => {
      assert_true(false)
      return
    }
  }
  let parser = @moon_rclink.new_stream_parser(@moon_rclink.Sbus)
  assert_eq(parser.feed(sub_bytes(f, 0, 10)).length(), 0)
  assert_eq(parser.pending_bytes(), 10)
  parser.reset()
  assert_eq(parser.pending_bytes(), 0)
  assert_eq(parser.stats(), @moon_rclink.StreamStats::zero())
  let after = parser.feed(f)
  assert_eq(after.length(), 1)
  assert_eq(parser.stats().valid_frames, 1)
  assert_eq(parser.stats().total_bytes, 25)
}

///|
test "stream parser handles empty chunks without altering state" {
  let parser = @moon_rclink.new_stream_parser(@moon_rclink.Crsf)
  assert_eq(parser.feed(b"").length(), 0)
  assert_eq(parser.pending_bytes(), 0)
  assert_eq(parser.stats(), @moon_rclink.StreamStats::zero())
}
