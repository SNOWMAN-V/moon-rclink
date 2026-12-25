///|
enum CliCommand {
  Demo
  Help
  Decode(
    proto~ : @lib.Protocol?,
    deadband~ : Double,
    hex_tokens~ : Array[String],
  )
  Replay(
    proto~ : @lib.Protocol,
    file~ : String?,
    use_stdin~ : Bool,
    binary~ : Bool,
    chunk_size~ : Int32,
    deadband~ : Double,
    do_finish~ : Bool,
    summary_only~ : Bool,
    hex_tokens~ : Array[String],
  )
}

///|
struct CliOutcome {
  exit_code : Int32
  output : String
}

///|
fn cli_usage() -> String {
  let lines : Array[String] = [
    "moon-rclink v\{@lib.version()} — RC Receiver Protocol Diagnostics CLI (SBUS / CRSF / iBUS)",
    "",
    "Usage:",
    "  moon run cmd/main                             Run the 4-scenario built-in demo",
    "  moon run cmd/main -- demo                     Run the 4-scenario built-in demo",
    "  moon run cmd/main -- decode [OPTIONS] <HEX>   Decode a single hex frame with diagnostics",
    "  moon run cmd/main -- replay [OPTIONS] [HEX]   Replay a serial hex/binary stream with StreamParser",
    "  moon run cmd/main -- help                     Show this help message",
    "",
    "decode options:",
    "  --proto sbus|crsf|ibus|auto   Protocol to decode as (default: auto)",
    "  --deadband <0.0..0.99>        Symmetric deadband for normalized output (default: 0.0)",
    "",
    "replay options:",
    "  --proto sbus|crsf|ibus        Protocol of the serial stream (required)",
    "  --file <path>                 Read hex log (with # comments) or raw binary (--bin) [default wasm target]",
    "  --stdin                       Read hex or raw binary (--bin) from standard input [default wasm target]",
    "  --bin                         Treat --file / --stdin input as raw binary bytes instead of hex text",
    "  --chunk <N>                   Feed N bytes per StreamParser::feed() call (default: all at once)",
    "  --deadband <0.0..0.99>        Symmetric deadband for channel display (default: 0.0)",
    "  --no-finish                   Skip StreamParser::finish() at EOF (keep trailing pending bytes)",
    "  --summary-only                Print aggregate StreamStats & link summary without per-frame lines",
    "",
    "Examples:",
    "  moon run cmd/main -- decode --proto crsf \"C8 18 16 E0 6B 1E 83 C0 D7 8A 56 B4 A2 15 AD 68 45 2B 5A D1 8A 56 80 0F 7C A7\"",
    "  moon run cmd/main -- decode \"20 40 DB 05 DC 05 54 05 DC 05 E8 03 D0 07 D2 05 E8 03 DC 05 DC 05 DC 05 DC 05 DC 05 DC 05 DA F3\"",
    "  moon run cmd/main -- replay --proto crsf --chunk 7 --file samples/crsf_edgetx_mixed.hex",
    "  moon run cmd/main -- replay --proto sbus --file samples/sbus_frsky_tfr8sb.hex",
    "  moon run cmd/main -- replay --proto ibus --file samples/ibus_flysky_capture.hex",
  ]
  lines.join("\n")
}

///|
fn parse_protocol_name(raw : String) -> Result[@lib.Protocol?, String] {
  let s = raw.to_lower()
  if s == "sbus" {
    Ok(Some(@lib.Sbus))
  } else if s == "crsf" {
    Ok(Some(@lib.Crsf))
  } else if s == "ibus" {
    Ok(Some(@lib.Ibus))
  } else if s == "auto" {
    Ok(None)
  } else {
    Err("unknown protocol '\{raw}' (expected sbus, crsf, ibus, or auto)")
  }
}

///|
fn parse_deadband_arg(raw : String) -> Result[Double, String] {
  if raw.length() == 0 {
    return Err("invalid --deadband value '' (expected float in 0.0..0.99)")
  }
  let mut whole = 0.0
  let mut frac = 0.0
  let mut scale = 0.1
  let mut seen_dot = false
  let mut seen_digit = false
  for c in raw {
    if c == '.' {
      if seen_dot {
        return Err(
          "invalid --deadband value '\{raw}' (expected float in 0.0..0.99)",
        )
      }
      seen_dot = true
    } else if c >= '0' && c <= '9' {
      let d = (c.to_int() - '0'.to_int()).to_double()
      seen_digit = true
      if !seen_dot {
        whole = whole * 10.0 + d
      } else {
        frac = frac + d * scale
        scale = scale * 0.1
      }
    } else {
      return Err(
        "invalid --deadband value '\{raw}' (expected float in 0.0..0.99)",
      )
    }
  }
  if !seen_digit {
    return Err(
      "invalid --deadband value '\{raw}' (expected float in 0.0..0.99)",
    )
  }
  let v = whole + frac
  if v < 0.0 || v >= 1.0 {
    Err("--deadband must be in [0.0, 1.0), got \{raw}")
  } else {
    Ok(v)
  }
}

///|
fn parse_positive_int(flag : String, raw : String) -> Result[Int32, String] {
  if raw.length() == 0 {
    return Err("invalid \{flag} value '' (expected positive integer)")
  }
  let mut acc = 0
  for c in raw {
    if c < '0' || c > '9' {
      return Err("invalid \{flag} value '\{raw}' (expected positive integer)")
    }
    let d = c.to_int() - '0'.to_int()
    if acc > (2147483647 - d) / 10 {
      return Err("\{flag} value '\{raw}' overflows Int32")
    }
    acc = acc * 10 + d
  }
  if acc <= 0 {
    Err("\{flag} must be > 0, got \{acc}")
  } else {
    Ok(acc)
  }
}

///|
/// Normalize `@env.args()` across backends:
/// - wasm / native / wasm-gc: `[program, ...user_args]`
/// - js (Node.js): `[node, script.js, ...user_args]`
fn extract_user_args(raw : Array[String]) -> Array[String] {
  let start = if raw.length() >= 2 &&
    (
      raw[1].has_suffix(".js") ||
      raw[1].has_suffix(".mjs") ||
      raw[1].has_suffix(".cjs") ||
      raw[1].has_suffix(".wasm")
    ) {
    2
  } else if raw.length() >= 1 {
    1
  } else {
    0
  }
  let out : Array[String] = []
  for i = start; i < raw.length(); i = i + 1 {
    out.push(raw[i])
  }
  out
}

///|
fn parse_cli_args(args : Array[String]) -> Result[CliCommand, String] {
  if args.length() == 0 {
    return Ok(Demo)
  }
  let cmd = args[0].to_lower()
  if cmd == "demo" {
    if args.length() > 1 {
      return Err("demo takes no arguments (unexpected '\{args[1]}')")
    }
    return Ok(Demo)
  }
  if cmd == "help" || cmd == "-h" || cmd == "--help" {
    return Ok(Help)
  }
  if cmd == "decode" {
    let mut proto : @lib.Protocol? = None
    let mut deadband = 0.0
    let hex_tokens : Array[String] = []
    let mut i = 1
    while i < args.length() {
      let arg = args[i]
      if arg == "-h" || arg == "--help" {
        return Ok(Help)
      } else if arg == "--proto" || arg == "-p" {
        if i + 1 >= args.length() {
          return Err("missing value after \{arg}")
        }
        proto = match parse_protocol_name(args[i + 1]) {
          Ok(p) => p
          Err(msg) => return Err(msg)
        }
        i = i + 2
      } else if arg == "--deadband" || arg == "-d" {
        if i + 1 >= args.length() {
          return Err("missing value after \{arg}")
        }
        deadband = match parse_deadband_arg(args[i + 1]) {
          Ok(v) => v
          Err(msg) => return Err(msg)
        }
        i = i + 2
      } else if arg.has_prefix("-") {
        return Err("unknown option '\{arg}' for decode")
      } else {
        hex_tokens.push(arg)
        i = i + 1
      }
    }
    if hex_tokens.length() == 0 {
      return Err(
        "decode requires hex bytes (e.g. decode --proto crsf \"C8 18 16 ...\")",
      )
    }
    return Ok(Decode(proto~, deadband~, hex_tokens~))
  }
  if cmd == "replay" {
    let mut proto : @lib.Protocol? = None
    let mut file : String? = None
    let mut use_stdin = false
    let mut binary = false
    let mut chunk_size = 0
    let mut deadband = 0.0
    let mut do_finish = true
    let mut summary_only = false
    let hex_tokens : Array[String] = []
    let mut i = 1
    while i < args.length() {
      let arg = args[i]
      if arg == "-h" || arg == "--help" {
        return Ok(Help)
      } else if arg == "--proto" || arg == "-p" {
        if i + 1 >= args.length() {
          return Err("missing value after \{arg}")
        }
        match parse_protocol_name(args[i + 1]) {
          Ok(Some(p)) => proto = Some(p)
          Ok(None) =>
            return Err(
              "replay requires an explicit protocol: sbus, crsf, or ibus",
            )
          Err(msg) => return Err(msg)
        }
        i = i + 2
      } else if arg == "--file" || arg == "-f" {
        if i + 1 >= args.length() {
          return Err("missing path after \{arg}")
        }
        if file is Some(_) {
          return Err("duplicate --file option (specify only one input file)")
        }
        file = Some(args[i + 1])
        i = i + 2
      } else if arg == "--stdin" {
        use_stdin = true
        i = i + 1
      } else if arg == "--bin" {
        binary = true
        i = i + 1
      } else if arg == "--chunk" {
        if i + 1 >= args.length() {
          return Err("missing integer after --chunk")
        }
        chunk_size = match parse_positive_int("--chunk", args[i + 1]) {
          Ok(n) => n
          Err(msg) => return Err(msg)
        }
        i = i + 2
      } else if arg == "--deadband" || arg == "-d" {
        if i + 1 >= args.length() {
          return Err("missing value after \{arg}")
        }
        deadband = match parse_deadband_arg(args[i + 1]) {
          Ok(v) => v
          Err(msg) => return Err(msg)
        }
        i = i + 2
      } else if arg == "--no-finish" {
        do_finish = false
        i = i + 1
      } else if arg == "--summary-only" {
        summary_only = true
        i = i + 1
      } else if arg.has_prefix("-") {
        return Err("unknown option '\{arg}' for replay")
      } else {
        hex_tokens.push(arg)
        i = i + 1
      }
    }
    let resolved_proto = match proto {
      Some(p) => p
      None => return Err("replay requires --proto sbus|crsf|ibus")
    }
    if file is Some(_) && use_stdin {
      return Err("cannot specify both --file and --stdin")
    }
    if file is Some(_) && hex_tokens.length() > 0 {
      return Err("cannot specify both --file and inline hex bytes")
    }
    if use_stdin && hex_tokens.length() > 0 {
      return Err("cannot specify both --stdin and inline hex bytes")
    }
    if binary && file is None && !use_stdin {
      return Err("--bin requires --file <path> or --stdin")
    }
    if file is None && !use_stdin && hex_tokens.length() == 0 {
      return Err("replay requires --file <path>, --stdin, or inline hex bytes")
    }
    return Ok(
      Replay(
        proto=resolved_proto,
        file~,
        use_stdin~,
        binary~,
        chunk_size~,
        deadband~,
        do_finish~,
        summary_only~,
        hex_tokens~,
      ),
    )
  }
  Err("unknown subcommand '\{args[0]}' (run with 'help' for usage)")
}

///|
fn hex_char_val(c : Char) -> Int32 {
  let code = c.to_int()
  if code >= '0'.to_int() && code <= '9'.to_int() {
    code - '0'.to_int()
  } else if code >= 'A'.to_int() && code <= 'F'.to_int() {
    code - 'A'.to_int() + 10
  } else if code >= 'a'.to_int() && code <= 'f'.to_int() {
    code - 'a'.to_int() + 10
  } else {
    -1
  }
}

///|
fn is_hex_sep(c : Char) -> Bool {
  c == ' ' ||
  c == '\t' ||
  c == '\r' ||
  c == '\n' ||
  c == ',' ||
  c == ';' ||
  c == ':' ||
  c == '[' ||
  c == ']' ||
  c == '_'
}

///|
/// Parse hex text supporting `#` line comments, `0x`/`0X` prefixes,
/// whitespace/comma/bracket separators, and contiguous hex byte runs.
fn parse_hex_text(text : String) -> Result[Bytes, String] {
  let out : Array[Byte] = []
  let chars : Array[Char] = []
  for c in text {
    chars.push(c)
  }
  let n = chars.length()
  let mut i = 0
  let mut line = 1
  let mut has_hi = false
  let mut hi = 0
  while i < n {
    let c = chars[i]
    if c == '#' {
      if has_hi {
        return Err("odd number of hex digits before comment on line \{line}")
      }
      while i < n && chars[i] != '\n' {
        i = i + 1
      }
      continue
    }
    if c == '\n' {
      if has_hi {
        return Err("odd number of hex digits at end of line \{line}")
      }
      line = line + 1
      i = i + 1
      continue
    }
    if is_hex_sep(c) {
      if has_hi {
        return Err("odd number of hex digits before separator on line \{line}")
      }
      i = i + 1
      continue
    }
    if !has_hi &&
      c == '0' &&
      i + 1 < n &&
      (chars[i + 1] == 'x' || chars[i + 1] == 'X') {
      i = i + 2
      continue
    }
    let v = hex_char_val(c)
    if v < 0 {
      return Err("invalid hex character '\{c}' on line \{line}")
    }
    if !has_hi {
      hi = v
      has_hi = true
    } else {
      out.push(((hi << 4) | v).to_byte())
      has_hi = false
    }
    i = i + 1
  }
  if has_hi {
    return Err("odd number of hex digits at end of input (line \{line})")
  }
  Ok(Bytes::from_array(out))
}

///|
fn detect_protocol(bytes : Bytes) -> @lib.Protocol? {
  if bytes.length() == 0 {
    return None
  }
  let b0 = bytes[0].to_int()
  if b0 == @lib.sbus_header {
    return Some(@lib.Sbus)
  }
  if bytes.length() >= 2 &&
    b0 == @lib.ibus_header_len &&
    bytes[1].to_int() == @lib.ibus_header_cmd {
    return Some(@lib.Ibus)
  }
  if @lib.is_valid_crsf_address(b0) {
    return Some(@lib.Crsf)
  }
  None
}

///|
fn pad_ch_index(idx : Int32) -> String {
  if idx < 10 {
    "CH0\{idx}"
  } else {
    "CH\{idx}"
  }
}

///|
fn format_checksum_status(proto : @lib.Protocol, bytes : Bytes) -> String {
  match proto {
    @lib.Sbus => "framing OK (0x0F..0x00; classic SBUS carries no checksum)"
    @lib.Crsf => {
      let crc = bytes[bytes.length() - 1].to_int()
      let ftype = bytes[2].to_int()
      let addr = bytes[0].to_int()
      "CRC8 DVB-S2 OK (\{@lib.hex_byte(crc)}), addr=\{@lib.hex_byte(addr)}, type=\{@lib.hex_byte(ftype)}"
    }
    @lib.Ibus => {
      let csum = bytes[30].to_int() | (bytes[31].to_int() << 8)
      "complement checksum OK (\{@lib.hex_u16(csum)})"
    }
  }
}

///|
fn format_error_hint(proto : @lib.Protocol, err : @lib.DecodeError) -> String? {
  match (proto, err) {
    (@lib.Sbus, @lib.InvalidFooter(actual~, ..)) =>
      if (actual & 0x0F) == 0x04 || actual == 0x08 {
        Some(
          "hint: footer \{@lib.hex_byte(actual)} looks like an SBUS2/FASSTest telemetry slot; classic SBUS expects 0x00",
        )
      } else {
        Some("hint: classic SBUS requires a 25-byte frame ending in 0x00")
      }
    (@lib.Crsf, @lib.InvalidChecksum(..)) =>
      Some(
        "hint: CRSF CRC8 DVB-S2 (poly 0xD5) covers bytes[2 .. len+1] (type + payload)",
      )
    (@lib.Crsf, @lib.UnsupportedFrameType(frame_type~)) =>
      Some(
        "hint: frame CRC is valid, but \{@lib.hex_byte(frame_type)} is outside modeled types (0x16 RC Channels, 0x14 Link Statistics)",
      )
    (@lib.Ibus, @lib.InvalidChecksum(..)) =>
      Some("hint: iBUS checksum is little-endian (0xFFFF - sum(bytes[0..30]))")
    _ => None
  }
}

///|
fn run_decode(
  proto_opt : @lib.Protocol?,
  deadband : Double,
  hex_tokens : Array[String],
) -> CliOutcome {
  let raw_text = hex_tokens.join(" ")
  let bytes = match parse_hex_text(raw_text) {
    Ok(b) => b
    Err(msg) => return { exit_code: 1, output: "[ERROR] \{msg}", }
  }
  if bytes.length() == 0 {
    return { exit_code: 1, output: "[ERROR] no hex bytes provided", }
  }
  let (proto, auto_note) = match proto_opt {
    Some(p) => (p, "")
    None =>
      match detect_protocol(bytes) {
        Some(p) => (p, " (auto-detected)")
        None =>
          return {
            exit_code: 1,
            output: "[ERROR] could not auto-detect protocol from leading byte \{@lib.hex_byte(bytes[0].to_int())}; pass --proto sbus|crsf|ibus\n  input (\{bytes.length()} bytes): [\{hex_preview(bytes, 12)}]",
          }
      }
  }
  let lines : Array[String] = []
  lines.push(
    "Protocol: \{proto.name()}\{auto_note} | Input: \{bytes.length()} bytes [\{hex_preview(bytes, 10)}]",
  )
  match @lib.decode(proto, bytes) {
    Ok(frame) => {
      lines.push("Status: OK — \{format_checksum_status(proto, bytes)}")
      if proto == @lib.Sbus {
        lines.push(
          "Flags: ch17=\{frame.ch17}, ch18=\{frame.ch18}, frame_lost=\{frame.frame_lost}, failsafe=\{frame.failsafe}, alert=\{frame.has_alert()}",
        )
      }
      match frame.link_stats {
        Some(s) => {
          lines.push("LinkStats (CRSF 0x14):")
          lines.push(
            "  Uplink:   RSSI1=\{s.uplink_rssi1_dbm()} dBm, RSSI2=\{s.uplink_rssi2_dbm()} dBm, LQ=\{s.uplink_link_quality}%, SNR=\{s.uplink_snr} dB, Ant=\{s.active_antenna}, RFMode=\{s.rf_mode}, TX=\{s.tx_power_mw()} mW (code \{s.uplink_tx_power})",
          )
          lines.push(
            "  Downlink: RSSI=\{s.downlink_rssi_dbm()} dBm, LQ=\{s.downlink_link_quality}%, SNR=\{s.downlink_snr} dB",
          )
        }
        None => ()
      }
      if frame.channels.length() > 0 {
        let db_label = if deadband > 0.0 {
          " (deadband=\{fmt_fixed3(deadband)})"
        } else {
          ""
        }
        lines.push(
          "Channels (\{frame.channels.length()})\{db_label} [calibrated 1000..2000 us]:",
        )
        for i = 0; i < frame.channels.length(); i = i + 1 {
          let raw = frame.channels[i]
          let norm = @lib.normalize_channel(proto, raw, deadband~)
          let us = @lib.channel_to_us(proto, raw, deadband~)
          lines.push(
            "  \{pad_ch_index(i + 1)}: raw=\{raw}  norm=\{fmt_fixed3(norm)}  us=\{us}",
          )
        }
      }
      { exit_code: 0, output: lines.join("\n"), }
    }
    Err(err) => {
      lines.push("[ERROR] \{err.format()}")
      match format_error_hint(proto, err) {
        Some(h) => lines.push("  \{h}")
        None => ()
      }
      { exit_code: 1, output: lines.join("\n"), }
    }
  }
}

///|
fn format_frame_line(
  idx : Int32,
  proto : @lib.Protocol,
  frame : @lib.RcFrame,
  deadband : Double,
) -> String {
  match frame.link_stats {
    Some(s) =>
      "  #\{idx} [0x14 LinkStats] UL RSSI=\{s.uplink_rssi1_dbm()}/\{s.uplink_rssi2_dbm()} dBm, LQ=\{s.uplink_link_quality}%, SNR=\{s.uplink_snr} dB, TX=\{s.tx_power_mw()} mW, DL SNR=\{s.downlink_snr} dB"
    None => {
      let preview : Array[String] = []
      let n = if frame.channels.length() < 4 {
        frame.channels.length()
      } else {
        4
      }
      for i = 0; i < n; i = i + 1 {
        let raw = frame.channels[i]
        let us = @lib.channel_to_us(proto, raw, deadband~)
        preview.push("CH\{i + 1}=\{raw}(\{us}us)")
      }
      let extra = if proto == @lib.Sbus && frame.has_alert() {
        " [ALERT: frame_lost=\{frame.frame_lost}, failsafe=\{frame.failsafe}]"
      } else {
        ""
      }
      let kind = if proto == @lib.Crsf { "0x16 RC" } else { proto.name() }
      "  #\{idx} [\{kind} \{frame.channels.length()}ch] \{preview.join(" ")}\{extra}"
    }
  }
}

///|
fn run_replay_bytes(
  proto : @lib.Protocol,
  source_label : String,
  bytes : Bytes,
  chunk_size : Int32,
  deadband : Double,
  do_finish : Bool,
  summary_only : Bool,
) -> CliOutcome {
  let parser = @lib.new_stream_parser(proto)
  let all_frames : Array[@lib.RcFrame] = []
  let effective_chunk = if chunk_size <= 0 || chunk_size > bytes.length() {
    if bytes.length() == 0 {
      1
    } else {
      bytes.length()
    }
  } else {
    chunk_size
  }
  let mut pos = 0
  let mut chunk_count = 0
  while pos < bytes.length() {
    let end = if pos + effective_chunk < bytes.length() {
      pos + effective_chunk
    } else {
      bytes.length()
    }
    let slice = bytes_slice(bytes, pos, end)
    let got = parser.feed(slice)
    for f in got {
      all_frames.push(f)
    }
    pos = end
    chunk_count = chunk_count + 1
  }
  let flushed = if do_finish {
    let tail = parser.finish()
    for f in tail {
      all_frames.push(f)
    }
    tail.length()
  } else {
    0
  }

  let st = parser.stats()
  let mut rc_count = 0
  let mut ls_count = 0
  let mut alert_count = 0
  let mut min_lq = 101
  let mut max_lq = -1
  let lines : Array[String] = []
  let finish_mode = if do_finish { "finish=on" } else { "finish=off" }
  lines.push(
    "Replay: \{proto.name()} | Source: \{source_label} | \{bytes.length()} bytes in \{chunk_count} chunk(s) (chunk=\{effective_chunk}, \{finish_mode})",
  )
  for i = 0; i < all_frames.length(); i = i + 1 {
    let f = all_frames[i]
    if f.has_alert() {
      alert_count = alert_count + 1
    }
    match f.link_stats {
      Some(s) => {
        ls_count = ls_count + 1
        if s.uplink_link_quality < min_lq {
          min_lq = s.uplink_link_quality
        }
        if s.uplink_link_quality > max_lq {
          max_lq = s.uplink_link_quality
        }
      }
      None => rc_count = rc_count + 1
    }
    if !summary_only {
      lines.push(format_frame_line(i + 1, proto, f, deadband))
    }
  }
  lines.push(
    "Summary: valid=\{st.valid_frames} (rc=\{rc_count}, link_stats=\{ls_count}, flushed_on_eof=\{flushed}), alerts=\{alert_count}",
  )
  lines.push(
    "Errors:  crc_errors=\{st.crc_errors}, framing_errors=\{st.framing_errors}, discarded=\{st.discarded_bytes}, pending=\{parser.pending_bytes()}, total=\{st.total_bytes}",
  )
  if ls_count > 0 {
    lines.push("LinkStats LQ range: \{min_lq}%..\{max_lq}%")
  }
  let exit_code = if bytes.length() > 0 && st.valid_frames == 0 { 1 } else { 0 }
  { exit_code, output: lines.join("\n"), }
}
