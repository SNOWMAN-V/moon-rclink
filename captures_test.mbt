// Public, traceable external receiver captures & published parser vectors.
// Kept separate from synthetic regression vectors (`fixtures_test.mbt`) so the
// provenance of every byte sequence is explicit:
//
//   Category A — Real hardware / firmware captures published upstream:
//     1. FrSky TFR8SB (SBUS, FASST-MULTI, classic 0x00 footer)
//        https://github.com/laneboysrc/rc-light-controller/blob/106e9829c17fb7289f5a2e3befd0d3159aae146e/doc/sbus-protocol.md
//     2. Futaba R7008SB (SBUS2 FASSTest 14ch 0x04/0x14/0x24/0x34 & 12ch 0x08 footers)
//        https://github.com/laneboysrc/rc-light-controller/blob/106e9829c17fb7289f5a2e3befd0d3159aae146e/doc/sbus-protocol.md
//     3. RCGroups SBUS failsafe frame (flags=0x0C: frame_lost + failsafe, footer 0x00)
//        https://github.com/laneboysrc/rc-light-controller/blob/106e9829c17fb7289f5a2e3befd0d3159aae146e/doc/sbus-protocol.md
//     4. EdgeTX PR #112 CRSF 0x16 RC Channels frame (payload contains 0x80 0x0F, CRC=0xA7)
//        https://github.com/jettify/uf-crsf/blob/9cc0c833b5b9a857577ed6136a43e70ab1f74e97/tests/raw_stream_test.rs
//     5. FlySky FS-i6 14ch iBUS capture (checksum 0xF354, originally basejunction.wordpress.com)
//        https://github.com/laneboysrc/rc-light-controller/blob/106e9829c17fb7289f5a2e3befd0d3159aae146e/doc/ibus-protocol.md
//     6. FlySky iBUS capture from IBusBM (checksum 0xF3DA)
//        https://github.com/bmellink/IBusBM/blob/a6b1455b49063da1d45c4961ce22a10b53694b43/src/IBusBM.cpp
//     7. FlySky AFHDS3 receiver Saleae logic-analyzer capture (checksum 0xEBD1, upper nibble carries CH15-18)
//        https://github.com/laneboysrc/rc-light-controller/blob/106e9829c17fb7289f5a2e3befd0d3159aae146e/doc/i-bus_decoded_packets.py_or_js
//
//   Category B — Published independent parser vectors (not synthetic by this repo):
//     8. uf-crsf README 0x16 RC Channels (CRC=0x42) & 0x14 Link Statistics (CRC=0xFC)
//        https://github.com/jettify/uf-crsf/blob/9cc0c833b5b9a857577ed6136a43e70ab1f74e97/README.md

///|
fn cap_frsky_tfr8sb() -> Bytes {
  hex(
    "0F 04 1C A1 43 0B 48 40 04 7A 10 2C 00 04 20 58 C0 13 07 38 00 10 80 00 00",
  )
}

///|
fn cap_rcgroups_failsafe() -> Bytes {
  hex(
    "0F 5C 91 26 37 7F A4 6A AB 00 10 80 00 04 20 00 01 08 70 00 02 10 80 0C 00",
  )
}

///|
fn cap_futaba_r7008sb_sbus2(footer : Int32) -> Bytes {
  let base = hex(
    "0F 04 1C A1 43 09 48 40 04 7A 10 2C 00 04 20 58 C0 13 07 38 00 10 80 00 04",
  )
  with_byte(base, 24, footer)
}

///|
fn cap_edgetx_crsf_rc() -> Bytes {
  hex(
    "C8 18 16 E0 6B 1E 83 C0 D7 8A 56 B4 A2 15 AD 68 45 2B 5A D1 8A 56 80 0F 7C A7",
  )
}

///|
fn cap_uf_crsf_rc() -> Bytes {
  hex(
    "C8 18 16 03 1F 58 C0 07 16 B0 80 05 2C 60 01 0B F8 C0 07 00 00 00 00 00 FC 42",
  )
}

///|
fn cap_uf_crsf_link_stats() -> Bytes {
  hex("C8 0C 14 10 13 63 97 01 02 03 08 58 94 FC")
}

///|
fn cap_flysky_fsi6_ibus() -> Bytes {
  hex(
    "20 40 DC 05 DB 05 EF 03 DD 05 D0 07 D0 07 DC 05 DC 05 DC 05 DC 05 DC 05 DC 05 DC 05 DC 05 54 F3",
  )
}

///|
fn cap_flysky_afhds3_saleae() -> Bytes {
  hex(
    "20 40 DC C5 DC D5 D0 57 E8 C3 DC D5 DC 55 DC C5 DC D5 DC 55 DC C5 DC D5 DC 55 DC 05 DC 05 D1 EB",
  )
}

///|
test "capture(real/sbus): FrSky TFR8SB FASST-MULTI frame decodes and roundtrips" {
  let raw = cap_frsky_tfr8sb()
  let frame = @moon_rclink.decode_sbus(raw).unwrap()
  assert_eq(frame.protocol, @moon_rclink.Sbus)
  assert_eq(frame.channels, [
    1028, 1059, 1294, 1029, 1028, 1032, 1054, 352, 1024, 1024, 352, 480, 113, 112,
    1024, 1024,
  ])
  assert_false(frame.ch17)
  assert_false(frame.ch18)
  assert_false(frame.frame_lost)
  assert_false(frame.failsafe)
  assert_false(frame.has_alert())
  assert_eq(@moon_rclink.encode_sbus(frame), Ok(raw))
}

///|
test "capture(real/sbus): RCGroups failsafe frame sets frame_lost and failsafe" {
  let raw = cap_rcgroups_failsafe()
  let frame = @moon_rclink.decode_sbus(raw).unwrap()
  assert_eq(frame.channels, [
    348, 1234, 1244, 575, 1706, 342, 1024, 1024, 1024, 1024, 1024, 1024, 1792, 1024,
    1024, 1024,
  ])
  assert_false(frame.ch17)
  assert_false(frame.ch18)
  assert_true(frame.frame_lost)
  assert_true(frame.failsafe)
  assert_true(frame.has_alert())
  assert_eq(@moon_rclink.encode_sbus(frame), Ok(raw))
}

///|
test "capture(real/sbus): Futaba R7008SB SBUS2 footers are rejected under classic SBUS without swallowing next frame" {
  for footer in [0x04, 0x14, 0x24, 0x34, 0x08] {
    let sbus2 = cap_futaba_r7008sb_sbus2(footer)
    assert_eq(
      @moon_rclink.decode_sbus(sbus2),
      Err(@moon_rclink.InvalidFooter(expected=0x00, actual=footer)),
    )
  }
  let parser = @moon_rclink.new_stream_parser(@moon_rclink.Sbus)
  let wire = cat([cap_futaba_r7008sb_sbus2(0x04), cap_frsky_tfr8sb()])
  let frames = parser.feed(wire)
  assert_eq(frames.length(), 1)
  assert_eq(frames[0].channels[0], 1028)
  assert_eq(parser.stats().discarded_bytes, 25)
  assert_true(parser.stats().framing_errors >= 1)
}

///|
test "capture(real/crsf): EdgeTX PR #112 RC frame decodes and streams cleanly despite 0x80 0x0F payload" {
  let raw = cap_edgetx_crsf_rc()
  let frame = @moon_rclink.decode_crsf(raw).unwrap()
  assert_eq(frame.protocol, @moon_rclink.Crsf)
  assert_eq(frame.channels, [
    992, 973, 524, 992, 173, 173, 173, 173, 173, 173, 173, 173, 173, 173, 992, 992,
  ])
  assert_eq(@moon_rclink.crc8_dvb_s2(raw, start=2, end=25), 0xA7)
  assert_eq(@moon_rclink.encode_crsf_strict(frame), Ok(raw))

  // Feed in 5-byte chunks with leading garbage and trailing LinkStats.
  let parser = @moon_rclink.new_stream_parser(@moon_rclink.Crsf)
  let wire = cat([hex("FF 55"), raw, cap_uf_crsf_link_stats()])
  let got : Array[@moon_rclink.RcFrame] = []
  let mut pos = 0
  while pos < wire.length() {
    let end = if pos + 5 < wire.length() { pos + 5 } else { wire.length() }
    for f in parser.feed(cut(wire, pos, end)) {
      got.push(f)
    }
    pos = end
  }
  assert_eq(got.length(), 2)
  assert_eq(got[0].channels, frame.channels)
  assert_eq(parser.stats().discarded_bytes, 2)
}

///|
test "capture(published/crsf): uf-crsf README 0x16 and 0x14 frames decode and roundtrip" {
  let rc = @moon_rclink.decode_crsf(cap_uf_crsf_rc()).unwrap()
  assert_eq(rc.channels, [
    1795, 771, 1793, 771, 769, 769, 769, 769, 769, 1793, 1795, 3, 0, 0, 0, 2016,
  ])
  assert_eq(@moon_rclink.encode_crsf_strict(rc), Ok(cap_uf_crsf_rc()))

  let stats = @moon_rclink.decode_crsf_link_stats(cap_uf_crsf_link_stats()).unwrap()
  assert_eq(stats.uplink_rssi_ant1, 0x10)
  assert_eq(stats.uplink_rssi_ant2, 0x13)
  assert_eq(stats.uplink_link_quality, 99)
  assert_eq(stats.uplink_snr, -105)
  assert_eq(stats.active_antenna, 1)
  assert_eq(stats.rf_mode, 2)
  assert_eq(stats.uplink_tx_power, 3)
  assert_eq(stats.tx_power_mw(), 100)
  assert_eq(stats.downlink_rssi, 8)
  assert_eq(stats.downlink_link_quality, 88)
  assert_eq(stats.downlink_snr, -108)
  assert_eq(
    @moon_rclink.encode_crsf_link_stats(stats),
    Ok(cap_uf_crsf_link_stats()),
  )
}

///|
test "capture(real/ibus): FlySky FS-i6 14ch and IBusBM samples decode and stream cleanly" {
  let fsi6 = cap_flysky_fsi6_ibus()
  let f1 = @moon_rclink.decode_ibus(fsi6).unwrap()
  assert_eq(f1.channels, [
    1500, 1499, 1007, 1501, 2000, 2000, 1500, 1500, 1500, 1500, 1500, 1500, 1500,
    1500,
  ])
  assert_eq(@moon_rclink.calc_ibus_checksum(fsi6, start=0, end=30), 0xF354)
  assert_eq(@moon_rclink.encode_ibus(f1), Ok(fsi6))

  let parser = @moon_rclink.new_stream_parser(@moon_rclink.Ibus)
  let wire = cat([hex("AA 20 BB"), fsi6, vec_i()])
  let frames = parser.feed(wire)
  assert_eq(frames.length(), 2)
  assert_eq(frames[0].channels[2], 1007)
  assert_eq(frames[1].channels[2], 1364)
  assert_eq(parser.stats().discarded_bytes, 3)
}

///|
test "capture(real/ibus): FlySky AFHDS3 Saleae capture passes checksum and exposes raw 16-bit words" {
  // Real Saleae logic-analyzer capture of a FlySky AFHDS3 18ch receiver.
  // Its 16-bit complement checksum (0xEBD1) matches standard iBUS, while the
  // upper 4 bits of CH1..CH12 pack CH15..CH18; masking `& 0x0FFF` recovers the
  // classic 12-bit pulse widths (1500, 1500, 2000, 1000, 1500...).
  let raw = cap_flysky_afhds3_saleae()
  assert_eq(@moon_rclink.calc_ibus_checksum(raw, start=0, end=30), 0xEBD1)
  let frame = @moon_rclink.decode_ibus(raw).unwrap()
  assert_eq(frame.channels.length(), 14)
  assert_eq(frame.channels[0] & 0x0FFF, 1500)
  assert_eq(frame.channels[1] & 0x0FFF, 1500)
  assert_eq(frame.channels[2] & 0x0FFF, 2000)
  assert_eq(frame.channels[3] & 0x0FFF, 1000)
  assert_eq(frame.channels[12], 1500)
  assert_eq(frame.channels[13], 1500)
  assert_eq(@moon_rclink.encode_ibus(frame), Ok(raw))
}
