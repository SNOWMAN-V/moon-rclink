// Static regression vectors from docs/reviews/2026-12-25-protocol-review.md.
// These byte strings are written out by hand (not produced by the encoder under
// test), so they pin the wire format independently of the implementation.

///|
fn hex_nibble(c : Char) -> Int32 {
  let v = c.to_int()
  if v >= '0'.to_int() && v <= '9'.to_int() {
    v - '0'.to_int()
  } else if v >= 'A'.to_int() && v <= 'F'.to_int() {
    v - 'A'.to_int() + 10
  } else if v >= 'a'.to_int() && v <= 'f'.to_int() {
    v - 'a'.to_int() + 10
  } else {
    -1
  }
}

///|
/// Parse a whitespace-separated hex string such as `"C8 18 16"` into `Bytes`.
fn hex(s : String) -> Bytes {
  let out : Array[Byte] = []
  let mut acc = 0
  let mut digits = 0
  for c in s {
    let n = hex_nibble(c)
    if n < 0 {
      continue
    }
    acc = acc * 16 + n
    digits = digits + 1
    if digits == 2 {
      out.push(acc.to_byte())
      acc = 0
      digits = 0
    }
  }
  Bytes::from_array(out)
}

///|
fn cat(parts : Array[Bytes]) -> Bytes {
  let out : Array[Byte] = []
  for p in parts {
    for i = 0; i < p.length(); i = i + 1 {
      out.push(p[i])
    }
  }
  Bytes::from_array(out)
}

///|
fn with_byte(data : Bytes, idx : Int32, value : Int32) -> Bytes {
  let out : Array[Byte] = []
  for i = 0; i < data.length(); i = i + 1 {
    out.push(if i == idx { value.to_byte() } else { data[i] })
  }
  Bytes::from_array(out)
}

///|
fn describe(
  r : Result[@moon_rclink.RcFrame, @moon_rclink.DecodeError],
) -> String {
  match r {
    Ok(f) => "Ok(\{f.protocol.name()} frame)"
    Err(e) => "Err(\{e.format()})"
  }
}

///|
fn vec_b() -> Bytes {
  hex(
    "0F AC 00 DF C4 01 08 80 FF D3 87 BB 7B 40 4E C5 E6 D7 CB C3 46 79 E3 0A 00",
  )
}

///|
fn vec_r() -> Bytes {
  hex(
    "C8 18 16 AC 00 DF C4 01 08 80 FF D3 87 BB 7B 40 4E C5 E6 D7 CB C3 46 79 E3 85",
  )
}

///|
fn vec_s() -> Bytes {
  hex("C8 0C 14 44 48 63 80 01 02 07 4A 2B 7F 22")
}

///|
fn vec_i() -> Bytes {
  hex(
    "20 40 DB 05 DC 05 54 05 DC 05 E8 03 D0 07 D2 05 E8 03 DC 05 DC 05 DC 05 DC 05 DC 05 DC 05 DA F3",
  )
}

///|
fn expected_br_channels() -> Array[Int32] {
  [
    172, 992, 1811, 1024, 0, 2047, 500, 1500, 123, 456, 789, 1011, 1213, 1415, 1617,
    1819,
  ]
}

///|
fn expected_s_stats() -> @moon_rclink.LinkStats {
  {
    uplink_rssi_ant1: 68,
    uplink_rssi_ant2: 72,
    uplink_link_quality: 99,
    uplink_snr: -128,
    active_antenna: 1,
    rf_mode: 2,
    uplink_tx_power: 7,
    downlink_rssi: 74,
    downlink_link_quality: 43,
    downlink_snr: 127,
  }
}

///|
test "fixture B: SBUS static vector decodes and re-encodes byte-exact" {
  let frame = @moon_rclink.decode_sbus(vec_b()).unwrap()
  assert_eq(frame.channels, expected_br_channels())
  assert_false(frame.ch17)
  assert_true(frame.ch18)
  assert_false(frame.frame_lost)
  assert_true(frame.failsafe)
  assert_eq(@moon_rclink.encode_sbus(frame), Ok(vec_b()))
}

///|
test "fixture R: CRSF 0x16 static vector decodes and re-encodes byte-exact" {
  let frame = @moon_rclink.decode_crsf(vec_r()).unwrap()
  assert_eq(frame.channels, expected_br_channels())
  assert_eq(frame.link_stats, None)
  assert_eq(@moon_rclink.encode_crsf(frame), Ok(vec_r()))
}

///|
test "fixture S: CRSF 0x14 static vector decodes all ten fields" {
  let stats = @moon_rclink.decode_crsf_link_stats(vec_s()).unwrap()
  assert_eq(stats, expected_s_stats())
  assert_eq(stats.tx_power_mw(), 250)
  assert_eq(@moon_rclink.encode_crsf_link_stats(stats), Ok(vec_s()))
}

///|
test "fixture I: public IBusBM sample decodes with checksum 0xF3DA" {
  let frame = @moon_rclink.decode_ibus(vec_i()).unwrap()
  assert_eq(frame.channels, [
    1499, 1500, 1364, 1500, 1000, 2000, 1490, 1000, 1500, 1500, 1500, 1500, 1500,
    1500,
  ])
  assert_eq(@moon_rclink.calc_ibus_checksum(vec_i(), start=0, end=30), 0xF3DA)
  assert_eq(@moon_rclink.encode_ibus(frame), Ok(vec_i()))
}

///|
test "fixture: CRC8 DVB-S2 check value over R type+payload equals R crc byte" {
  let r = vec_r()
  assert_eq(@moon_rclink.crc8_dvb_s2(r, start=2, end=25), 0x85)
  let s = vec_s()
  assert_eq(@moon_rclink.crc8_dvb_s2(s, start=2, end=13), 0x22)
}

///|
test "fixture: SBUS sync is best-effort because SBUS has no checksum" {
  // An all-zero classic SBUS frame preceded by one extra 0x0F byte. Both
  // alignments satisfy the header/footer rules; the parser takes the first one
  // and decodes CH1 = 15. This test pins the documented limitation.
  let zero_frame = @moon_rclink.encode_sbus_channels(Array::make(16, 0)).unwrap()
  let parser = @moon_rclink.new_stream_parser(@moon_rclink.Sbus)
  let frames = parser.feed(cat([hex("0F"), zero_frame]))
  assert_eq(frames.length(), 1)
  assert_eq(frames[0].channels[0], 15)
  assert_eq(parser.stats().discarded_bytes, 1)
}

///|
fn vec_u() -> Bytes {
  hex(
    "C8 1C 7F C8 18 16 AC 00 DF C4 01 08 80 FF D3 87 BB 7B 40 4E C5 E6 D7 CB C3 46 79 E3 85 99",
  )
}

///|
test "P0-1: CRC-valid unsupported CRSF frame is skipped whole, no phantom frame" {
  let parser = @moon_rclink.new_stream_parser(@moon_rclink.Crsf)
  let out_u = parser.feed(vec_u())
  assert_eq(out_u.length(), 0)
  let st = parser.stats()
  assert_eq(st.discarded_bytes, 30)
  assert_eq(st.framing_errors, 0)
  assert_eq(st.crc_errors, 0)
  assert_eq(parser.pending_bytes(), 0)
  let out_r = parser.feed(vec_r())
  assert_eq(out_r.length(), 1)
  assert_eq(out_r[0].channels, expected_br_channels())
}

///|
test "P0-1: bad CRC still resyncs byte-by-byte and recovers following R" {
  let r = vec_r()
  let bad = with_byte(r, 10, r[10].to_int() ^ 0x01)
  let parser = @moon_rclink.new_stream_parser(@moon_rclink.Crsf)
  let frames = parser.feed(cat([bad, r]))
  assert_eq(frames.length(), 1)
  assert_eq(frames[0].channels, expected_br_channels())
  assert_eq(parser.stats().crc_errors, 1)
  assert_eq(parser.stats().discarded_bytes, 26)
}

///|
fn vec_x() -> Bytes {
  hex(
    "C8 19 16 AC 00 DF C4 01 08 80 FF D3 87 BB 7B 40 4E C5 E6 D7 CB C3 46 79 E3 77 FB",
  )
}

///|
fn vec_y() -> Bytes {
  hex("C8 0D 14 44 48 63 80 01 02 07 4A 2B 7F 88 1D")
}

///|
fn vec_t() -> Bytes {
  hex(
    "C8 17 16 AC 00 DF C4 01 08 80 FF D3 87 BB 7B 40 4E C5 E6 D7 CB C3 46 79 FF",
  )
}

///|
test "P0-3: broadcast address 0x00 is accepted by single-frame and stream" {
  let s_bcast = with_byte(vec_s(), 0, 0x00)
  assert_eq(
    @moon_rclink.decode_crsf_link_stats(s_bcast),
    Ok(expected_s_stats()),
  )
  let parser = @moon_rclink.new_stream_parser(@moon_rclink.Crsf)
  let frames = parser.feed(s_bcast)
  assert_eq(frames.length(), 1)
  assert_eq(frames[0].link_stats, Some(expected_s_stats()))
}

///|
test "P0-3: extended payloads X/Y decode to the same known fields as R/S" {
  let fx = @moon_rclink.decode_crsf(vec_x()).unwrap()
  let fr = @moon_rclink.decode_crsf(vec_r()).unwrap()
  assert_eq(fx, fr)
  let fy = @moon_rclink.decode_crsf(vec_y()).unwrap()
  let fs = @moon_rclink.decode_crsf(vec_s()).unwrap()
  assert_eq(fy, fs)
  let parser = @moon_rclink.new_stream_parser(@moon_rclink.Crsf)
  let frames = parser.feed(cat([vec_x(), vec_y()]))
  assert_eq(frames.length(), 2)
  assert_eq(parser.stats().discarded_bytes, 0)
}

///|
test "P0-3: CRC covers extension bytes; flipping X[25] is rejected" {
  let x = vec_x()
  let bad = with_byte(x, 25, x[25].to_int() ^ 0x01)
  match @moon_rclink.decode_crsf(bad) {
    Err(@moon_rclink.InvalidChecksum(..)) => ()
    other => fail("expected InvalidChecksum, got \{describe(other)}")
  }
}

///|
test "P0-3: short payload T is rejected even with a valid CRC" {
  match @moon_rclink.decode_crsf(vec_t()) {
    Err(@moon_rclink.InvalidLength(expected=22, actual=21)) => ()
    other => fail("expected InvalidLength(22, 21), got \{describe(other)}")
  }
  let parser = @moon_rclink.new_stream_parser(@moon_rclink.Crsf)
  let frames = parser.feed(cat([vec_t(), vec_r()]))
  assert_eq(frames.length(), 1)
  assert_eq(parser.stats().framing_errors, 1)
  assert_eq(parser.stats().discarded_bytes, 25)
}

///|
test "P0-3: a trailing byte not counted by len is rejected by single-frame decode" {
  match @moon_rclink.decode_crsf(cat([vec_r(), hex("00")])) {
    Err(@moon_rclink.InvalidLength(expected=26, actual=27)) => ()
    other => fail("expected InvalidLength(26, 27), got \{describe(other)}")
  }
}

///|
test "P0-3: runs of 0x00 noise (broadcast sync byte) do not swallow R" {
  let parser = @moon_rclink.new_stream_parser(@moon_rclink.Crsf)
  let zeros = hex("00 00 00 00 00 00")
  let frames = parser.feed(cat([zeros, vec_r(), zeros, vec_r()]))
  assert_eq(frames.length(), 2)
  // Each 0x00 is a sync candidate followed by an invalid len (0x00 or 0xC8
  // decoded as len 200), so it is dropped as one framing error.
  assert_eq(parser.stats().discarded_bytes, 12)
  // Trailing zeros are only held while they could still start a frame.
  let tail = parser.feed(zeros)
  assert_eq(tail.length(), 0)
  assert_true(parser.pending_bytes() <= 1)
}

///|
fn cut(data : Bytes, start : Int32, end : Int32) -> Bytes {
  let out : Array[Byte] = []
  for i = start; i < end; i = i + 1 {
    out.push(data[i])
  }
  Bytes::from_array(out)
}

///|
fn vec_l() -> Bytes {
  hex(
    "C8 3E 16 AC 00 DF C4 01 08 80 FF D3 87 BB 7B 40 4E C5 E6 D7 CB C3 46 79 E3 C8 18 16 AC 00 DF C4 01 08 80 FF D3 87 BB 7B 40 4E C5 E6 D7 CB C3 46 79 E3 85 00 00 00 00 00 00 00 00 00 00 00 00 E1",
  )
}

///|
test "P0-2: finish recovers R hidden behind a false long-len candidate" {
  let parser = @moon_rclink.new_stream_parser(@moon_rclink.Crsf)
  let wire = cat([hex("C8 3E 16"), vec_r()])
  assert_eq(parser.feed(wire).length(), 0)
  assert_eq(parser.pending_bytes(), 29)
  let frames = parser.finish()
  assert_eq(frames.length(), 1)
  assert_eq(frames[0].channels[0], 172)
  let st = parser.stats()
  assert_eq(st.discarded_bytes, 3)
  assert_eq(st.total_bytes, 29)
  assert_eq(st.framing_errors, 1)
  assert_eq(parser.pending_bytes(), 0)
}

///|
test "P0-2: L split 51+13 waits for the outer frame and never surfaces inner R" {
  let l = vec_l()
  assert_eq(l.length(), 64)
  let parser = @moon_rclink.new_stream_parser(@moon_rclink.Crsf)
  assert_eq(parser.feed(cut(l, 0, 51)).length(), 0)
  let second = parser.feed(cut(l, 51, 64))
  assert_eq(second.length(), 1)
  assert_eq(second[0].channels, expected_br_channels())
  assert_eq(parser.stats().discarded_bytes, 0)
  assert_eq(parser.stats().valid_frames, 1)
  assert_eq(parser.pending_bytes(), 0)
  assert_eq(parser.finish().length(), 0)
}

///|
test "P0-2: finish on protocol prefixes drops them with exactly one framing error" {
  // (protocol, prefix, expected framing errors). The R prefix contains a 0x00
  // byte, itself a broadcast sync candidate with an invalid len (0xDF), so it
  // legitimately adds a second framing error.
  let cases : Array[(@moon_rclink.Protocol, Bytes, Int32)] = [
    (@moon_rclink.Ibus, hex("20 40"), 1),
    (@moon_rclink.Sbus, hex("0F"), 1),
    (@moon_rclink.Crsf, hex("C8"), 1),
    (@moon_rclink.Crsf, cut(vec_r(), 0, 20), 2),
    (@moon_rclink.Sbus, cut(vec_b(), 0, 24), 1),
    (@moon_rclink.Ibus, cut(vec_i(), 0, 31), 1),
  ]
  for case in cases {
    let (proto, prefix, expected_framing) = case
    let parser = @moon_rclink.new_stream_parser(proto)
    assert_eq(parser.feed(prefix).length(), 0)
    assert_eq(parser.pending_bytes(), prefix.length())
    assert_eq(parser.finish().length(), 0)
    let st = parser.stats()
    assert_eq(st.discarded_bytes, prefix.length())
    assert_eq(st.framing_errors, expected_framing)
    assert_eq(st.total_bytes, prefix.length())
    assert_eq(parser.pending_bytes(), 0)
    // Repeated finish on an empty buffer changes nothing.
    assert_eq(parser.finish().length(), 0)
    assert_eq(parser.stats(), st)
  }
}

///|
test "P0-2: empty feed never triggers finish and reset still clears stats" {
  let parser = @moon_rclink.new_stream_parser(@moon_rclink.Sbus)
  let b = vec_b()
  assert_eq(parser.feed(cut(b, 0, 10)).length(), 0)
  assert_eq(parser.feed(b"").length(), 0)
  assert_eq(parser.pending_bytes(), 10)
  assert_eq(parser.stats().framing_errors, 0)
  assert_eq(parser.feed(cut(b, 10, 25)).length(), 1)
  parser.reset()
  assert_eq(parser.stats(), @moon_rclink.StreamStats::zero())
}

///|
test "P0-4: checksum helpers return -1 for invalid ranges instead of trapping" {
  let one = hex("5A")
  for range in [(-1, 1), (0, 2), (1, 0)] {
    let (s, e) = range
    assert_eq(@moon_rclink.crc8_dvb_s2(one, start=s, end=e), -1)
    assert_eq(@moon_rclink.calc_ibus_checksum(one, start=s, end=e), -1)
  }
  // A legal empty range is not an error.
  assert_eq(@moon_rclink.crc8_dvb_s2(one, start=1, end=1), 0)
  assert_eq(@moon_rclink.calc_ibus_checksum(one, start=1, end=1), 65535)
}

///|
test "P0-4: normalize_range does not overflow on extreme Int32 inputs" {
  let int_min = -2147483648
  let int_max = 2147483647
  assert_eq(@moon_rclink.normalize_range(int_min, 172, 1811), -1.0)
  assert_eq(@moon_rclink.normalize_range(int_max, 172, 1811), 1.0)
  assert_true(
    @moon_rclink.normalize_range(0, int_min, int_max).abs() < 0.000001,
  )
  assert_eq(@moon_rclink.raw_to_us_range(int_min, 172, 1811), 1000)
  assert_eq(@moon_rclink.raw_to_us_range(int_max, 172, 1811), 2000)
  // Calibrated behavior is unchanged.
  assert_eq(@moon_rclink.channel_to_us(@moon_rclink.Sbus, 172), 1000)
  assert_eq(@moon_rclink.channel_to_us(@moon_rclink.Sbus, 1811), 2000)
  assert_eq(@moon_rclink.normalize_range(5, 10, 10), 0.0)
}

///|
test "matrix: single-bit mapping across all 176 channel bits and 16 SBUS flag combos" {
  // For k in 0..175, setting only payload bit k must activate only channel
  // k / 11 with value 1 << (k % 11), in both SBUS and CRSF 0x16.
  for k = 0; k < 176; k = k + 1 {
    let byte_idx = k / 8
    let bit_mask = 1 << (k % 8)
    let expected_ch = k / 11
    let expected_val = 1 << (k % 11)

    let sbus_buf : Array[Byte] = Array::make(25, (0x00).to_byte())
    sbus_buf[0] = (0x0F).to_byte()
    sbus_buf[1 + byte_idx] = bit_mask.to_byte()
    let sbus_frame = @moon_rclink.decode_sbus(Bytes::from_array(sbus_buf)).unwrap()
    for ch = 0; ch < 16; ch = ch + 1 {
      let want = if ch == expected_ch { expected_val } else { 0 }
      assert_eq(sbus_frame.channels[ch], want)
    }

    let crsf_buf : Array[Byte] = Array::make(26, (0x00).to_byte())
    crsf_buf[0] = (0xC8).to_byte()
    crsf_buf[1] = (24).to_byte()
    crsf_buf[2] = (0x16).to_byte()
    crsf_buf[3 + byte_idx] = bit_mask.to_byte()
    let crc = @moon_rclink.crc8_dvb_s2(
      Bytes::from_array(crsf_buf),
      start=2,
      end=25,
    )
    crsf_buf[25] = crc.to_byte()
    let crsf_frame = @moon_rclink.decode_crsf(Bytes::from_array(crsf_buf)).unwrap()
    assert_eq(crsf_frame.channels, sbus_frame.channels)
  }

  // Verify all 16 combinations of the lower 4 SBUS flag bits.
  let zero_ch : Array[Int32] = Array::make(16, 0)
  for flags = 0; flags < 16; flags = flags + 1 {
    let ch17 = (flags & 0x01) != 0
    let ch18 = (flags & 0x02) != 0
    let frame_lost = (flags & 0x04) != 0
    let failsafe = (flags & 0x08) != 0
    let wire = @moon_rclink.encode_sbus_channels(
      zero_ch,
      ch17~,
      ch18~,
      frame_lost~,
      failsafe~,
    ).unwrap()
    assert_eq(wire[23].to_int(), flags)
    let decoded = @moon_rclink.decode_sbus(wire).unwrap()
    assert_eq(decoded.ch17, ch17)
    assert_eq(decoded.ch18, ch18)
    assert_eq(decoded.frame_lost, frame_lost)
    assert_eq(decoded.failsafe, failsafe)
    assert_eq(decoded.has_alert(), frame_lost || failsafe)
  }
}

///|
test "matrix: two-chunk splits at every boundary of B, R, S, and I" {
  let cases : Array[(@moon_rclink.Protocol, Bytes)] = [
    (@moon_rclink.Sbus, vec_b()),
    (@moon_rclink.Crsf, vec_r()),
    (@moon_rclink.Crsf, vec_s()),
    (@moon_rclink.Ibus, vec_i()),
  ]
  let mut split_count = 0
  for case in cases {
    let (proto, frame_bytes) = case
    let expected = @moon_rclink.decode(proto, frame_bytes).unwrap()
    for split = 0; split <= frame_bytes.length(); split = split + 1 {
      let parser = @moon_rclink.new_stream_parser(proto)
      let out1 = parser.feed(cut(frame_bytes, 0, split))
      let out2 = parser.feed(cut(frame_bytes, split, frame_bytes.length()))
      let all : Array[@moon_rclink.RcFrame] = []
      for f in out1 {
        all.push(f)
      }
      for f in out2 {
        all.push(f)
      }
      assert_eq(all.length(), 1)
      assert_eq(all[0], expected)
      assert_eq(parser.pending_bytes(), 0)
      assert_eq(parser.stats().discarded_bytes, 0)
      split_count = split_count + 1
    }
  }
  // 26 + 27 + 15 + 33 = 101 split points including empty chunks.
  assert_eq(split_count, 101)
}

///|
test "matrix: single-bit flips across R, S, and I are all rejected" {
  let mut flipped = 0
  // R: type through CRC (indices 2..25 => 24 bytes => 192 bits).
  let r = vec_r()
  for idx = 2; idx < r.length(); idx = idx + 1 {
    for bit = 0; bit < 8; bit = bit + 1 {
      let bad = with_byte(r, idx, r[idx].to_int() ^ (1 << bit))
      assert_true(@moon_rclink.decode_crsf(bad) is Err(_))
      flipped = flipped + 1
    }
  }
  // S: type through CRC (indices 2..13 => 12 bytes => 96 bits).
  let s = vec_s()
  for idx = 2; idx < s.length(); idx = idx + 1 {
    for bit = 0; bit < 8; bit = bit + 1 {
      let bad = with_byte(s, idx, s[idx].to_int() ^ (1 << bit))
      assert_true(@moon_rclink.decode_crsf(bad) is Err(_))
      flipped = flipped + 1
    }
  }
  // I: entire 32-byte frame (indices 0..31 => 32 bytes => 256 bits).
  let ib = vec_i()
  for idx = 0; idx < ib.length(); idx = idx + 1 {
    for bit = 0; bit < 8; bit = bit + 1 {
      let bad = with_byte(ib, idx, ib[idx].to_int() ^ (1 << bit))
      assert_true(@moon_rclink.decode_ibus(bad) is Err(_))
      flipped = flipped + 1
    }
  }
  // 192 + 96 + 256 = 544 single-bit corruptions.
  assert_eq(flipped, 544)
}

///|
test "matrix: CRSF length sweep 0..255 before R bounds buffer and recovers R" {
  let r = vec_r()
  for n = 0; n <= 255; n = n + 1 {
    let parser = @moon_rclink.new_stream_parser(@moon_rclink.Crsf)
    let prefix = Bytes::from_array([
      (0xC8).to_byte(),
      n.to_byte(),
      (0xFF).to_byte(),
    ])
    let f1 = parser.feed(cat([prefix, r]))
    assert_true(parser.pending_bytes() <= 63)
    let f2 = parser.finish()
    let total = f1.length() + f2.length()
    assert_eq(total, 1)
    let recovered = if f1.length() == 1 { f1[0] } else { f2[0] }
    assert_eq(recovered.channels, expected_br_channels())
    assert_eq(parser.pending_bytes(), 0)
  }
}

///|
test "P1-1: damaged or truncated outer CRSF frame U documents resync boundary" {
  let u = vec_u()
  assert_eq(u.length(), 30)

  // Case 1: complete CRC-valid U emits 0 frames and discards all 30 bytes.
  let p_full = @moon_rclink.new_stream_parser(@moon_rclink.Crsf)
  assert_eq(p_full.feed(u).length(), 0)
  assert_eq(p_full.stats().discarded_bytes, 30)
  assert_eq(p_full.stats().crc_errors, 0)
  assert_eq(p_full.stats().framing_errors, 0)

  // Case 2: truncated U (29 bytes) waits on feed(), then finish() resyncs into inner R.
  let p_trunc = @moon_rclink.new_stream_parser(@moon_rclink.Crsf)
  assert_eq(p_trunc.feed(cut(u, 0, 29)).length(), 0)
  let recovered_trunc = p_trunc.finish()
  assert_eq(recovered_trunc.length(), 1)
  assert_eq(recovered_trunc[0].channels, expected_br_channels())
  assert_eq(p_trunc.stats().discarded_bytes, 3)

  // Case 3: bad-CRC U (last byte changed 0x99 -> 0x00) records 1 CRC error and
  // byte-by-byte resync surfaces the valid inner R.
  let u_bad = with_byte(u, 29, 0x00)
  let p_bad = @moon_rclink.new_stream_parser(@moon_rclink.Crsf)
  let recovered_bad = p_bad.feed(u_bad)
  assert_eq(recovered_bad.length(), 1)
  assert_eq(recovered_bad[0].channels, expected_br_channels())
  assert_eq(p_bad.stats().crc_errors, 1)
}

///|
test "P1-2: encode_strict rejects conflicting, empty, and cross-protocol fields" {
  let ch = expected_br_channels()
  let stats = expected_s_stats()

  // Valid pure channels (R) and pure link stats (S) produce exact bytes.
  let pure_rc = @moon_rclink.RcFrame::new(@moon_rclink.Crsf, ch)
  assert_eq(@moon_rclink.encode_strict(pure_rc), Ok(vec_r()))
  let pure_ls = @moon_rclink.RcFrame::new(
    @moon_rclink.Crsf,
    [],
    link_stats=Some(stats),
  )
  assert_eq(@moon_rclink.encode_strict(pure_ls), Ok(vec_s()))

  // Conflicting channels + link_stats + failsafe: legacy encode keeps channels
  // and drops link_stats/flags; strict encoder rejects it.
  let mixed = @moon_rclink.RcFrame::new(
    @moon_rclink.Crsf,
    ch,
    failsafe=true,
    link_stats=Some(stats),
  )
  let legacy_decoded = @moon_rclink.decode_crsf(
    @moon_rclink.encode(mixed).unwrap(),
  ).unwrap()
  assert_eq(legacy_decoded.channels, ch)
  assert_eq(legacy_decoded.link_stats, None)
  assert_false(legacy_decoded.failsafe)
  match @moon_rclink.encode_strict(mixed) {
    Err(@moon_rclink.InvalidValue(field="crsf.flags", value=1)) => ()
    other =>
      fail(
        "expected crsf.flags error, got \{describe(other.map(fn(_) { pure_rc }))}",
      )
  }

  let both = @moon_rclink.RcFrame::new(
    @moon_rclink.Crsf,
    ch,
    link_stats=Some(stats),
  )
  assert_eq(
    @moon_rclink.encode_crsf_strict(both),
    Err(@moon_rclink.InvalidValue(field="crsf.conflicting_fields", value=16)),
  )

  let empty = @moon_rclink.RcFrame::new(@moon_rclink.Crsf, [])
  assert_eq(
    @moon_rclink.encode_crsf_strict(empty),
    Err(@moon_rclink.InvalidLength(expected=16, actual=0)),
  )

  // SBUS carrying link_stats and iBUS carrying flags / link_stats are rejected.
  let sbus_bad = @moon_rclink.RcFrame::new(
    @moon_rclink.Sbus,
    ch,
    link_stats=Some(stats),
  )
  assert_eq(
    @moon_rclink.encode_strict(sbus_bad),
    Err(@moon_rclink.InvalidValue(field="sbus.link_stats", value=1)),
  )
  assert_eq(
    @moon_rclink.encode_strict(@moon_rclink.decode_sbus(vec_b()).unwrap()),
    Ok(vec_b()),
  )

  let ibus_ch = @moon_rclink.decode_ibus(vec_i()).unwrap().channels
  assert_eq(
    @moon_rclink.encode_strict(
      @moon_rclink.RcFrame::new(@moon_rclink.Ibus, ibus_ch),
    ),
    Ok(vec_i()),
  )
  assert_eq(
    @moon_rclink.encode_strict(
      @moon_rclink.RcFrame::new(@moon_rclink.Ibus, ibus_ch, ch17=true),
    ),
    Err(@moon_rclink.InvalidValue(field="ibus.flags", value=1)),
  )
  assert_eq(
    @moon_rclink.encode_strict(
      @moon_rclink.RcFrame::new(
        @moon_rclink.Ibus,
        ibus_ch,
        link_stats=Some(stats),
      ),
    ),
    Err(@moon_rclink.InvalidValue(field="ibus.link_stats", value=1)),
  )
}

///|
test "P1-4: CRSF errors distinguish length range and accepted address set" {
  match @moon_rclink.decode_crsf(hex("C8 01 16 00")) {
    Err(e) => {
      assert_eq(e, @moon_rclink.InvalidLengthRange(min=2, max=62, actual=1))
      assert_eq(e.format(), "invalid length: expected 2..62, got 1")
    }
    other =>
      fail("expected InvalidLengthRange(2, 62, 1), got \{describe(other)}")
  }
  match @moon_rclink.decode_crsf(hex("C8 3F 16 00")) {
    Err(e) => {
      assert_eq(e, @moon_rclink.InvalidLengthRange(min=2, max=62, actual=63))
      assert_eq(e.format(), "invalid length: expected 2..62, got 63")
    }
    other =>
      fail("expected InvalidLengthRange(2, 62, 63), got \{describe(other)}")
  }
  match @moon_rclink.decode_crsf(hex("99 02 16 00")) {
    Err(e) => {
      assert_eq(
        e,
        @moon_rclink.InvalidHeaderSet(
          expected=hex("00 C8 EA EC EE"),
          actual=hex("99"),
        ),
      )
      assert_eq(
        e.format(),
        "invalid header: expected one of [0x00 0xC8 0xEA 0xEC 0xEE], got [0x99]",
      )
    }
    other => fail("expected InvalidHeaderSet, got \{describe(other)}")
  }
}

///|
test "coverage: LinkStats helpers, error formatting, and facade version" {
  assert_eq(@moon_rclink.version(), "0.1.0")
  assert_eq(@moon_rclink.clamp_int(-5, 0, 10), 0)
  assert_eq(@moon_rclink.clamp_int(25, 0, 10), 10)
  assert_eq(@moon_rclink.clamp_int(4, 0, 10), 4)
  assert_eq(@moon_rclink.normalize_range(100, 100, 100), 0.0)
  assert_true((@moon_rclink.apply_deadband(-0.55, 0.1) + 0.5).abs() < 0.0001)

  let expected_mw : Array[Int32] = [0, 10, 25, 100, 500, 1000, 2000, 250, 50, 0]
  for code = 0; code <= 9; code = code + 1 {
    let s : @moon_rclink.LinkStats = {
      ..expected_s_stats(),
      uplink_tx_power: code,
    }
    assert_eq(s.tx_power_mw(), expected_mw[code])
  }
  assert_eq(expected_s_stats().uplink_rssi1_dbm(), -68)
  assert_eq(expected_s_stats().uplink_rssi2_dbm(), -72)
  assert_eq(expected_s_stats().downlink_rssi_dbm(), -74)

  // Format every DecodeError variant including 8-bit and 16-bit checksums.
  assert_eq(
    @moon_rclink.InvalidHeader(expected=hex("0F"), actual=hex("AA")).format(),
    "invalid header: expected [0x0F], got [0xAA]",
  )
  assert_eq(
    @moon_rclink.InvalidLength(expected=25, actual=24).format(),
    "invalid length: expected 25, got 24",
  )
  assert_eq(
    @moon_rclink.InvalidChecksum(expected=0x2E, actual=0x49).format(),
    "invalid checksum: expected 0x2E, got 0x49",
  )
  assert_eq(
    @moon_rclink.InvalidChecksum(expected=0xF3DA, actual=0x0001).format(),
    "invalid checksum: expected 0xF3DA, got 0x0001",
  )
  assert_eq(
    @moon_rclink.InvalidFooter(expected=0x00, actual=0xFF).format(),
    "invalid footer: expected 0x00, got 0xFF",
  )
  assert_eq(
    @moon_rclink.Truncated(expected=25, actual=10).format(),
    "truncated frame: expected 25 bytes, got 10",
  )
  assert_eq(
    @moon_rclink.UnsupportedFrameType(frame_type=0x7F).format(),
    "unsupported CRSF frame type: 0x7F",
  )
  assert_eq(
    @moon_rclink.InvalidValue(field="uplink_snr", value=128).format(),
    "invalid value for uplink_snr: 128",
  )
  assert_eq(@moon_rclink.decode_sbus(vec_b()).unwrap().channel_count(), 16)
}

///|
test "coverage: CRSF LinkStats rejects out-of-range fields and wrong frame type" {
  let base = expected_s_stats()
  let bad_cases : Array[(@moon_rclink.LinkStats, String, Int32)] = [
    ({ ..base, uplink_rssi_ant1: 256, }, "uplink_rssi_ant1", 256),
    ({ ..base, uplink_rssi_ant2: -1, }, "uplink_rssi_ant2", -1),
    ({ ..base, uplink_link_quality: 300, }, "uplink_link_quality", 300),
    ({ ..base, uplink_snr: -129, }, "uplink_snr", -129),
    ({ ..base, active_antenna: 256, }, "active_antenna", 256),
    ({ ..base, rf_mode: -2, }, "rf_mode", -2),
    ({ ..base, uplink_tx_power: 256, }, "uplink_tx_power", 256),
    ({ ..base, downlink_rssi: -1, }, "downlink_rssi", -1),
    ({ ..base, downlink_link_quality: 999, }, "downlink_link_quality", 999),
    ({ ..base, downlink_snr: 128, }, "downlink_snr", 128),
  ]
  for case in bad_cases {
    let (stats, field, value) = case
    assert_eq(
      @moon_rclink.encode_crsf_link_stats(stats),
      Err(@moon_rclink.InvalidValue(field~, value~)),
    )
  }
  assert_eq(
    @moon_rclink.decode_crsf_link_stats(vec_r()),
    Err(@moon_rclink.UnsupportedFrameType(frame_type=0x16)),
  )
  // Valid CRSF 0x14 frame whose declared payload is shorter than 10 bytes.
  let short_ls_body = hex("14 01 02 03")
  let short_ls_crc = @moon_rclink.crc8_dvb_s2(short_ls_body)
  let short_ls = cat([
    hex("C8 05"),
    short_ls_body,
    Bytes::from_array([short_ls_crc.to_byte()]),
  ])
  assert_eq(
    @moon_rclink.decode_crsf(short_ls),
    Err(@moon_rclink.InvalidLength(expected=10, actual=3)),
  )
  // In the stream, a CRC-valid but too-short known frame counts 1 framing error and skips whole.
  let p = @moon_rclink.new_stream_parser(@moon_rclink.Crsf)
  assert_eq(p.feed(short_ls).length(), 0)
  assert_eq(p.stats().framing_errors, 1)
  assert_eq(p.stats().discarded_bytes, short_ls.length())
}

///|
test "P1-4 (next): encode_crsf_strict rejects non-CRSF protocol tags while encode_crsf converts explicitly" {
  let ch = expected_br_channels()
  // Even with zero conflicting flags or link_stats, an SBUS-tagged frame is
  // rejected by encode_crsf_strict with ProtocolMismatch.
  let sbus_clean = @moon_rclink.RcFrame::new(@moon_rclink.Sbus, ch)
  match @moon_rclink.encode_crsf_strict(sbus_clean) {
    Err(e) => {
      assert_eq(
        e,
        @moon_rclink.ProtocolMismatch(
          expected=@moon_rclink.Crsf,
          actual=@moon_rclink.Sbus,
        ),
      )
      assert_eq(e.format(), "protocol mismatch: expected CRSF, got SBUS")
    }
    Ok(_) => fail("expected ProtocolMismatch for SBUS-tagged frame")
  }
  // An iBUS-tagged frame is likewise rejected by encode_crsf_strict.
  let ibus_tagged = @moon_rclink.RcFrame::new(@moon_rclink.Ibus, ch)
  assert_eq(
    @moon_rclink.encode_crsf_strict(ibus_tagged),
    Err(
      @moon_rclink.ProtocolMismatch(
        expected=@moon_rclink.Crsf,
        actual=@moon_rclink.Ibus,
      ),
    ),
  )
  // Legacy encode_crsf remains backward-compatible for explicit cross-protocol
  // channel conversion (SBUS channels -> CRSF 0x16 wire bytes).
  assert_eq(@moon_rclink.encode_crsf(sbus_clean), Ok(vec_r()))
}
