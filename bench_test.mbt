// Reproducible micro-benchmarks for moon-rclink codecs, streaming resync, and
// channel normalization. Run with:
//   moon bench --release --target native
//   moon bench --release --target wasm

///|
fn repeat_bytes(frame : Bytes, times : Int32) -> Bytes {
  let out : Array[Byte] = []
  for _t = 0; _t < times; _t = _t + 1 {
    for i = 0; i < frame.length(); i = i + 1 {
      out.push(frame[i])
    }
  }
  Bytes::from_array(out)
}

///|
test "bench sbus decode (25B)" (b : @bench.T) {
  let frame = cap_frsky_tfr8sb()
  b.bench(fn() { b.keep(@moon_rclink.decode_sbus(frame)) })
}

///|
test "bench sbus encode (25B)" (b : @bench.T) {
  let frame = @moon_rclink.decode_sbus(cap_frsky_tfr8sb()).unwrap()
  b.bench(fn() { b.keep(@moon_rclink.encode_sbus(frame)) })
}

///|
test "bench crsf 0x16 decode (26B)" (b : @bench.T) {
  let frame = cap_edgetx_crsf_rc()
  b.bench(fn() { b.keep(@moon_rclink.decode_crsf(frame)) })
}

///|
test "bench crsf 0x14 link_stats decode (14B)" (b : @bench.T) {
  let frame = cap_uf_crsf_link_stats()
  b.bench(fn() { b.keep(@moon_rclink.decode_crsf_link_stats(frame)) })
}

///|
test "bench crsf 0x16 encode (26B)" (b : @bench.T) {
  let frame = @moon_rclink.decode_crsf(cap_edgetx_crsf_rc()).unwrap()
  b.bench(fn() { b.keep(@moon_rclink.encode_crsf_strict(frame)) })
}

///|
test "bench ibus decode (32B)" (b : @bench.T) {
  let frame = cap_flysky_fsi6_ibus()
  b.bench(fn() { b.keep(@moon_rclink.decode_ibus(frame)) })
}

///|
test "bench ibus encode (32B)" (b : @bench.T) {
  let frame = @moon_rclink.decode_ibus(cap_flysky_fsi6_ibus()).unwrap()
  b.bench(fn() { b.keep(@moon_rclink.encode_ibus(frame)) })
}

///|
test "bench stream sbus 100 frames (2500B)" (b : @bench.T) {
  let wire = repeat_bytes(cap_frsky_tfr8sb(), 100)
  b.bench(fn() {
    let p = @moon_rclink.new_stream_parser(@moon_rclink.Sbus)
    b.keep(p.feed(wire))
  })
}

///|
test "bench stream crsf mixed 100 frames (2000B)" (b : @bench.T) {
  let pair = cat([cap_edgetx_crsf_rc(), cap_uf_crsf_link_stats()])
  let wire = repeat_bytes(pair, 50)
  b.bench(fn() {
    let p = @moon_rclink.new_stream_parser(@moon_rclink.Crsf)
    b.keep(p.feed(wire))
  })
}

///|
test "bench stream ibus 100 frames (3200B)" (b : @bench.T) {
  let wire = repeat_bytes(cap_flysky_fsi6_ibus(), 100)
  b.bench(fn() {
    let p = @moon_rclink.new_stream_parser(@moon_rclink.Ibus)
    b.keep(p.feed(wire))
  })
}

///|
test "bench normalize 16ch with deadband" (b : @bench.T) {
  let frame = @moon_rclink.decode_crsf(cap_edgetx_crsf_rc()).unwrap()
  b.bench(fn() { b.keep(@moon_rclink.normalize_channels(frame, deadband=0.05)) })
}
