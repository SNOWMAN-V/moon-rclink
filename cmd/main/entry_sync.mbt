///|
fn main {
  let args = extract_user_args(@env.args())
  match parse_cli_args(args) {
    Ok(Demo) => run_demo()
    Ok(Help) => println(cli_usage())
    Ok(Decode(proto~, deadband~, hex_tokens~)) => {
      let res = run_decode(proto, deadband, hex_tokens)
      println(res.output)
      if res.exit_code != 0 {
        @env.exit(res.exit_code)
      }
    }
    Ok(
      Replay(
        proto~,
        file~,
        use_stdin~,
        binary~,
        chunk_size~,
        deadband~,
        do_finish~,
        summary_only~,
        hex_tokens~,
      ),
    ) => {
      if file is Some(_) || use_stdin || binary {
        println(
          "[ERROR] --file, --stdin, and --bin require the default wasm target (moon run cmd/main -- ...); pass hex bytes inline on native/js/wasm-gc",
        )
        @env.exit(1)
      }
      match parse_hex_text(hex_tokens.join(" ")) {
        Ok(bytes) => {
          let res = run_replay_bytes(
            proto, "inline hex", bytes, chunk_size, deadband, do_finish, summary_only,
          )
          println(res.output)
          if res.exit_code != 0 {
            @env.exit(res.exit_code)
          }
        }
        Err(msg) => {
          println("[ERROR] \{msg}")
          @env.exit(1)
        }
      }
    }
    Err(msg) => {
      println("[ERROR] \{msg}")
      println("Run `moon run cmd/main -- help` for usage.")
      @env.exit(1)
    }
  }
}
