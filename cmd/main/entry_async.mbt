///|
async fn main {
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
      let loaded : Result[(String, Bytes), String] = match (file, use_stdin) {
        (Some(path), _) =>
          if binary {
            let data : Result[Bytes, String] = Ok(@fs.read_binary(path)) catch {
              err => Err("failed to read binary file '\{path}': \{err}")
            }
            match data {
              Ok(b) => Ok(("file:\{path} (bin)", b))
              Err(msg) => Err(msg)
            }
          } else {
            let text : Result[String, String] = Ok(@fs.read_text(path)) catch {
              err => Err("failed to read hex file '\{path}': \{err}")
            }
            match text {
              Ok(t) =>
                match parse_hex_text(t) {
                  Ok(b) => Ok(("file:\{path} (hex)", b))
                  Err(msg) => Err("in '\{path}': \{msg}")
                }
              Err(msg) => Err(msg)
            }
          }
        (None, true) =>
          if binary {
            let data : Result[Bytes, String] = Ok(@stdio.stdin.read_all()) catch {
              _ => Err("failed to read binary stdin")
            }
            match data {
              Ok(b) => Ok(("stdin (bin)", b))
              Err(msg) => Err(msg)
            }
          } else {
            let text : Result[String, String] = Ok(@stdio.stdin.text.read_all()) catch {
              _ => Err("failed to read hex stdin")
            }
            match text {
              Ok(t) =>
                match parse_hex_text(t) {
                  Ok(b) => Ok(("stdin (hex)", b))
                  Err(msg) => Err("in stdin: \{msg}")
                }
              Err(msg) => Err(msg)
            }
          }
        (None, false) =>
          match parse_hex_text(hex_tokens.join(" ")) {
            Ok(b) => Ok(("inline hex", b))
            Err(msg) => Err(msg)
          }
      }
      match loaded {
        Ok((label, bytes)) => {
          let res = run_replay_bytes(
            proto, label, bytes, chunk_size, deadband, do_finish, summary_only,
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
