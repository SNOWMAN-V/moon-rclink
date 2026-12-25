///|
test "cli hex parser accepts comments, 0x prefixes, commas, and contiguous hex" {
  let text =
    #|# leading comment
    #|0xC8, 0x0C, 0x14 # inline comment
    #|[44 48 63 80] 0102074A2B7F22
  match parse_hex_text(text) {
    Ok(b) => {
      assert_eq(b.length(), 14)
      assert_eq(b[0].to_int(), 0xC8)
      assert_eq(b[13].to_int(), 0x22)
    }
    Err(msg) => fail("unexpected parse_hex_text error: \{msg}")
  }
}

///|
test "cli hex parser rejects odd nibbles and invalid characters" {
  assert_true(parse_hex_text("C8 1") is Err(_))
  assert_true(parse_hex_text("C8 ZZ") is Err(_))
  assert_true(parse_hex_text("C8 1 # comment") is Err(_))
}

///|
test "cli decode auto-detects CRSF, SBUS, and iBUS and reports errors with hints" {
  // Real EdgeTX CRSF 0x16 frame
  let crsf_ok = run_decode(None, 0.0, [
    "C8 18 16 E0 6B 1E 83 C0 D7 8A 56 B4 A2 15 AD 68 45 2B 5A D1 8A 56 80 0F 7C A7",
  ])
  assert_eq(crsf_ok.exit_code, 0)
  assert_true(crsf_ok.output.contains("Protocol: CRSF (auto-detected)"))
  assert_true(crsf_ok.output.contains("CRC8 DVB-S2 OK (0xA7)"))
  assert_true(crsf_ok.output.contains("CH01: raw=992"))

  // Corrupted CRSF CRC returns exit 1 with hint
  let crsf_bad = run_decode(Some(@lib.Crsf), 0.0, [
    "C8 18 16 E0 6B 1E 83 C0 D7 8A 56 B4 A2 15 AD 68 45 2B 5A D1 8A 56 80 0F 7C 00",
  ])
  assert_eq(crsf_bad.exit_code, 1)
  assert_true(
    crsf_bad.output.contains("invalid checksum: expected 0xA7, got 0x00"),
  )
  assert_true(crsf_bad.output.contains("hint:"))

  // SBUS2 footer 0x04 returns exit 1 with SBUS2 hint
  let sbus2_bad = run_decode(Some(@lib.Sbus), 0.0, [
    "0F 04 1C A1 43 09 48 40 04 7A 10 2C 00 04 20 58 C0 13 07 38 00 10 80 00 04",
  ])
  assert_eq(sbus2_bad.exit_code, 1)
  assert_true(sbus2_bad.output.contains("SBUS2"))

  // iBUS auto-detect with deadband
  let ibus_ok = run_decode(None, 0.05, [
    "20 40 DB 05 DC 05 54 05 DC 05 E8 03 D0 07 D2 05 E8 03 DC 05 DC 05 DC 05 DC 05 DC 05 DC 05 DA F3",
  ])
  assert_eq(ibus_ok.exit_code, 0)
  assert_true(ibus_ok.output.contains("Protocol: iBUS (auto-detected)"))
  assert_true(ibus_ok.output.contains("0xF3DA"))
  assert_true(ibus_ok.output.contains("deadband=0.050"))
}

///|
test "cli replay extracts mixed frames across chunks and computes summary" {
  let wire_text =
    #|DE AD BE EF
    #|C8 18 16 E0 6B 1E 83 C0 D7 8A 56 B4 A2 15 AD 68 45 2B 5A D1 8A 56 80 0F 7C A7
    #|C8 0C 14 10 13 63 97 01 02 03 08 58 94 FC
    #|C8 1C 7F C8 18 16 AC 00 DF C4 01 08 80 FF D3 87 BB 7B 40 4E C5 E6 D7 CB C3 46 79 E3 85 99
    #|C8 18 16 E0 6B 1E 83 C0 D7 8A 56 B4 A2 15 AD 68 45 2B 5A D1 8A 56 80 0F 7C 00
  let bytes = match parse_hex_text(wire_text) {
    Ok(b) => b
    Err(msg) => fail(msg)
  }
  let res = run_replay_bytes(@lib.Crsf, "test", bytes, 7, 0.0, true, false)
  assert_eq(res.exit_code, 0)
  assert_true(res.output.contains("valid=2 (rc=1, link_stats=1"))
  assert_true(res.output.contains("crc_errors=1"))
  assert_true(res.output.contains("LinkStats LQ range: 99%..99%"))
}

///|
test "cli arg parser validates subcommands and required flags" {
  assert_true(parse_cli_args([]) is Ok(Demo))
  assert_true(parse_cli_args(["demo"]) is Ok(Demo))
  assert_true(parse_cli_args(["help"]) is Ok(Help))
  assert_true(parse_cli_args(["decode"]) is Err(_))
  assert_true(parse_cli_args(["replay"]) is Err(_))
  assert_true(parse_cli_args(["replay", "--proto", "auto", "C8"]) is Err(_))
  assert_true(
    parse_cli_args(["replay", "--proto", "crsf", "--chunk", "0", "C8"])
    is Err(_),
  )
  assert_true(
    parse_cli_args(["replay", "--proto", "crsf", "--file", "a", "--stdin"])
    is Err(_),
  )
  assert_true(parse_cli_args(["unknown"]) is Err(_))
}

///|
test "cli arg extractor normalizes node js argv and native/wasm argv" {
  assert_eq(extract_user_args(["main.wasm", "decode", "C8"]), ["decode", "C8"])
  assert_eq(
    extract_user_args(["node.exe", "/path/to/main.js", "decode", "C8"]),
    ["decode", "C8"],
  )
  assert_eq(extract_user_args(["node.exe", "/path/to/main.js"]), [])
  assert_eq(extract_user_args(["main.exe"]), [])
}

///|
test "cli replay rejects conflicting input sources instead of silently ignoring hex" {
  match
    parse_cli_args([
      "replay", "--proto", "crsf", "--file", "samples/crsf_edgetx_mixed.hex", "C8 18 16",
    ]) {
    Err(msg) =>
      assert_true(msg.contains("cannot specify both --file and inline hex"))
    Ok(_) => fail("expected conflict error for --file + inline hex")
  }
  match parse_cli_args(["replay", "--proto", "sbus", "--stdin", "0F 00"]) {
    Err(msg) =>
      assert_true(msg.contains("cannot specify both --stdin and inline hex"))
    Ok(_) => fail("expected conflict error for --stdin + inline hex")
  }
  match parse_cli_args(["replay", "--proto", "ibus", "--bin", "20 40"]) {
    Err(msg) => assert_true(msg.contains("--bin requires --file"))
    Ok(_) => fail("expected error for --bin with inline hex")
  }
  match
    parse_cli_args([
      "replay", "--proto", "crsf", "--file", "a.hex", "--file", "b.hex",
    ]) {
    Err(msg) => assert_true(msg.contains("duplicate --file"))
    Ok(_) => fail("expected error for duplicate --file")
  }
  match
    parse_cli_args([
      "replay", "--proto", "crsf", "-f", "a.hex", "--file", "b.hex",
    ]) {
    Err(msg) => assert_true(msg.contains("duplicate --file"))
    Ok(_) => fail("expected error for duplicate -f / --file")
  }
  // Valid single-source invocations still succeed.
  assert_true(
    parse_cli_args(["replay", "--proto", "crsf", "--file", "a.hex"]) is Ok(_),
  )
  assert_true(parse_cli_args(["replay", "--proto", "crsf", "--stdin"]) is Ok(_))
  assert_true(
    parse_cli_args(["replay", "--proto", "crsf", "C8 18 16"]) is Ok(_),
  )
}
