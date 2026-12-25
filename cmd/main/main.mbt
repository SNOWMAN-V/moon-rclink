///|
fn fmt_fixed3(v : Double) -> String {
  let neg = v < 0.0
  let abs_v = if neg { -v } else { v }
  let scaled = (abs_v * 1000.0 + 0.5).to_int()
  let whole = scaled / 1000
  let frac = scaled % 1000
  let f2 = frac / 100
  let f1 = frac / 10 % 10
  let f0 = frac % 10
  let sign = if neg && scaled != 0 { "-" } else { "" }
  "\{sign}\{whole}.\{f2}\{f1}\{f0}"
}

///|
fn concat_bytes(parts : Array[Bytes]) -> Bytes {
  let out : Array[Byte] = []
  for part in parts {
    for i = 0; i < part.length(); i = i + 1 {
      out.push(part[i])
    }
  }
  Bytes::from_array(out)
}

///|
fn bytes_slice(data : Bytes, start : Int32, end : Int32) -> Bytes {
  let out : Array[Byte] = []
  for i = start; i < end; i = i + 1 {
    out.push(data[i])
  }
  Bytes::from_array(out)
}

///|
fn flip_byte(data : Bytes, idx : Int32, mask : Int32) -> Bytes {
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
fn hex_preview(data : Bytes, limit : Int32) -> String {
  let parts : Array[String] = []
  let n = if data.length() < limit { data.length() } else { limit }
  for i = 0; i < n; i = i + 1 {
    parts.push(@lib.hex_byte(data[i].to_int()))
  }
  if data.length() > limit {
    parts.push("...")
  }
  parts.join(" ")
}

///|
fn demo_sbus_and_failsafe() -> Unit {
  println("=== Scenario 1: SBUS Codec & Failsafe Alert ===")
  let normal_ch : Array[Int32] = [
    992, 992, 172, 1811, 1024, 512, 1536, 0, 2047, 992, 992, 992, 992, 992, 992,
    992,
  ]
  let normal_bytes = match
    @lib.encode_sbus_channels(normal_ch, ch17=true, ch18=false) {
    Ok(b) => b
    Err(e) => {
      println("  Encode error: \{e.format()}")
      return
    }
  }
  println(
    "  Encoded normal frame (\{normal_bytes.length()} bytes): [\{hex_preview(normal_bytes, 8)}]",
  )
  match @lib.decode(@lib.Sbus, normal_bytes) {
    Ok(frame) => {
      let reencoded = @lib.encode(frame)
      let lossless = reencoded == Ok(normal_bytes)
      println(
        "  Decoded: ch1=\{frame.channels[0]} ch3=\{frame.channels[2]} ch4=\{frame.channels[3]} ch8=\{frame.channels[7]} ch9=\{frame.channels[8]}",
      )
      println(
        "  Flags: ch17=\{frame.ch17}, ch18=\{frame.ch18}, frame_lost=\{frame.frame_lost}, failsafe=\{frame.failsafe}, alert=\{frame.has_alert()}, lossless=\{lossless}",
      )
    }
    Err(e) => println("  Decode error: \{e.format()}")
  }

  let fs_bytes = match
    @lib.encode_sbus_channels(normal_ch, frame_lost=true, failsafe=true) {
    Ok(b) => b
    Err(e) => {
      println("  Encode error: \{e.format()}")
      return
    }
  }
  match @lib.decode_sbus(fs_bytes) {
    Ok(frame) =>
      if frame.has_alert() {
        println(
          "  [ALERT] SBUS receiver flags set: frame_lost=\{frame.frame_lost}, failsafe=\{frame.failsafe} (library only reports flags; timeout/RTL policy belongs to the app)",
        )
      }
    Err(e) => println("  Decode error: \{e.format()}")
  }
  println("")
}

///|
fn demo_crsf_and_crc_tamper() -> Unit {
  println(
    "=== Scenario 2: CRSF Channels / LinkStats & CRC8 Tamper Detection ===",
  )
  let ch : Array[Int32] = [
    992, 1200, 172, 1811, 2047, 0, 1024, 992, 992, 992, 992, 992, 992, 992, 992,
    992,
  ]
  let rc_bytes = match @lib.encode_crsf_channels(ch) {
    Ok(b) => b
    Err(e) => {
      println("  Encode error: \{e.format()}")
      return
    }
  }
  println(
    "  CRSF 0x16 RC frame (\{rc_bytes.length()} bytes): [\{hex_preview(rc_bytes, 8)}]",
  )
  match @lib.decode_crsf(rc_bytes) {
    Ok(frame) =>
      println(
        "  Decoded 0x16: count=\{frame.channel_count()}, ch1=\{frame.channels[0]}, ch2=\{frame.channels[1]}, ch5=\{frame.channels[4]}, ch6=\{frame.channels[5]}",
      )
    Err(e) => println("  Decode error: \{e.format()}")
  }

  let stats : @lib.LinkStats = {
    uplink_rssi_ant1: 68,
    uplink_rssi_ant2: 72,
    uplink_link_quality: 100,
    uplink_snr: 8,
    active_antenna: 0,
    rf_mode: 2,
    uplink_tx_power: 3,
    downlink_rssi: 74,
    downlink_link_quality: 99,
    downlink_snr: -3,
  }
  let stats_bytes = match @lib.encode_crsf_link_stats(stats) {
    Ok(b) => b
    Err(e) => {
      println("  Encode error: \{e.format()}")
      return
    }
  }
  println(
    "  CRSF 0x14 LinkStats frame (\{stats_bytes.length()} bytes): [\{hex_preview(stats_bytes, 8)}]",
  )
  match @lib.decode_crsf_link_stats(stats_bytes) {
    Ok(s) =>
      println(
        "  Decoded 0x14: UL RSSI=\{s.uplink_rssi1_dbm()}/\{s.uplink_rssi2_dbm()} dBm, LQ=\{s.uplink_link_quality}%, SNR=\{s.uplink_snr} dB, TX=\{s.tx_power_mw()} mW, DL SNR=\{s.downlink_snr} dB",
      )
    Err(e) => println("  Decode error: \{e.format()}")
  }

  let tampered = flip_byte(rc_bytes, 5, 0x01)
  match @lib.decode_crsf(tampered) {
    Ok(_) => println("  ERROR: tampered frame was unexpectedly accepted!")
    Err(e) => println("  Tampered 0x16 rejected -> \{e.format()}")
  }
  println("")
}

///|
fn demo_ibus_and_normalization() -> Unit {
  println("=== Scenario 3: iBUS Codec, Normalization, Deadband & Clamp ===")
  let ch : Array[Int32] = [
    1508, 1250, 950, 2100, 1000, 2000, 1500, 1500, 1500, 1500, 1500, 1500, 1500,
    1500,
  ]
  let ibus_bytes = match @lib.encode_ibus_channels(ch) {
    Ok(b) => b
    Err(e) => {
      println("  Encode error: \{e.format()}")
      return
    }
  }
  let csum = @lib.ibus_checksum(bytes_slice(ibus_bytes, 0, 30))
  println(
    "  iBUS frame (\{ibus_bytes.length()} bytes, checksum=\{@lib.hex_u16(csum)}): [\{hex_preview(ibus_bytes, 8)}]",
  )
  match @lib.decode_ibus(ibus_bytes) {
    Ok(frame) => {
      let labels = ["Roll(jitter)", "Pitch", "Throttle(low)", "Yaw(high)"]
      let deadband = 0.05
      println(
        "  Deadband = \{fmt_fixed3(deadband)} (clamped to [-1.0, 1.0] & [1000, 2000] us):",
      )
      for i = 0; i < 4; i = i + 1 {
        let raw = frame.channels[i]
        let norm_raw = @lib.normalize_channel(@lib.Ibus, raw)
        let norm_db = @lib.normalize_channel(@lib.Ibus, raw, deadband~)
        let us = @lib.channel_to_us(@lib.Ibus, raw, deadband~)
        println(
          "    CH\{i + 1} \{labels[i]}: raw=\{raw} -> norm=\{fmt_fixed3(norm_raw)}, with_db=\{fmt_fixed3(norm_db)}, us=\{us}",
        )
      }
    }
    Err(e) => println("  Decode error: \{e.format()}")
  }
  println("")
}

///|
fn demo_stream_resync() -> Unit {
  println(
    "=== Scenario 4: Streaming Resync (Noise + Concat + Bad Frame + Split) ===",
  )
  let make_ch = fn(v : Int32) -> Array[Int32] {
    [
      v, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992, 992,
    ]
  }
  let f1 = match @lib.encode_sbus_channels(make_ch(300)) {
    Ok(b) => b
    Err(_) => return
  }
  let f_bad = match @lib.encode_sbus_channels(make_ch(777)) {
    Ok(b) => flip_byte(b, 24, 0xFF)
    Err(_) => return
  }
  let f2 = match @lib.encode_sbus_channels(make_ch(1200)) {
    Ok(b) => b
    Err(_) => return
  }
  let f3 = match @lib.encode_sbus_channels(make_ch(1750)) {
    Ok(b) => b
    Err(_) => return
  }
  let noise = Bytes::from_array([
    (0xAA).to_byte(),
    (0x0F).to_byte(),
    (0x55).to_byte(),
    (0xFF).to_byte(),
  ])
  let wire = concat_bytes([noise, f1, f_bad, f2, f3])
  let chunk1 = bytes_slice(wire, 0, 90)
  let chunk2 = bytes_slice(wire, 90, wire.length())

  let parser = @lib.new_stream_parser(@lib.Sbus)
  let out1 = parser.feed(chunk1)
  println(
    "  Feed chunk1 (\{chunk1.length()} bytes): recovered \{out1.length()} frame(s), pending=\{parser.pending_bytes()} bytes",
  )
  let out2 = parser.feed(chunk2)
  println(
    "  Feed chunk2 (\{chunk2.length()} bytes): recovered \{out2.length()} frame(s), pending=\{parser.pending_bytes()} bytes",
  )

  let all : Array[@lib.RcFrame] = []
  for f in out1 {
    all.push(f)
  }
  for f in out2 {
    all.push(f)
  }
  let ch1_vals : Array[String] = []
  for f in all {
    ch1_vals.push("\{f.channels[0]}")
  }
  let st = parser.stats()
  println(
    "  Recovered CH1 values: [\{ch1_vals.join(", ")}] (expected [300, 1200, 1750])",
  )
  println(
    "  StreamStats: valid=\{st.valid_frames}, crc_errors=\{st.crc_errors}, framing_errors=\{st.framing_errors}, discarded=\{st.discarded_bytes}, total=\{st.total_bytes}",
  )
}

///|
fn run_demo() -> Unit {
  println(
    "moon-rclink v\{@lib.version()} - Pure MoonBit RC Link Protocol Codec & Stream Parser",
  )
  println("")
  demo_sbus_and_failsafe()
  demo_crsf_and_crc_tamper()
  demo_ibus_and_normalization()
  demo_stream_resync()
}
