///|
/// Stateful streaming byte parser for SBUS, CRSF, and iBUS receiver streams.
/// Handles arbitrary chunk boundaries (split frames), back-to-back concatenated
/// frames, leading/inter-frame noise bytes, false sync bytes, and corrupted
/// frames by resynchronizing byte-by-byte without swallowing subsequent valid
/// frames.
///
/// CRSF packets are only trusted as a unit once their outer CRC matches:
/// CRC-valid packets of unsupported types are skipped whole instead of being
/// searched for nested frames.
pub struct StreamParser {
  protocol : Protocol
  mut buffer : Array[Byte]
  mut valid_frames : Int32
  mut crc_errors : Int32
  mut framing_errors : Int32
  mut discarded_bytes : Int32
  mut total_bytes : Int32
}

///|
/// Create a new `StreamParser` configured for the given `Protocol`.
pub fn StreamParser::new(protocol : Protocol) -> StreamParser {
  {
    protocol,
    buffer: [],
    valid_frames: 0,
    crc_errors: 0,
    framing_errors: 0,
    discarded_bytes: 0,
    total_bytes: 0,
  }
}

///|
/// Return the number of unconsumed bytes currently buffered while waiting for
/// the remainder of a frame.
pub fn StreamParser::pending_bytes(self : StreamParser) -> Int32 {
  self.buffer.length()
}

///|
/// Return a snapshot of cumulative parsing statistics.
pub fn StreamParser::stats(self : StreamParser) -> StreamStats {
  {
    valid_frames: self.valid_frames,
    crc_errors: self.crc_errors,
    framing_errors: self.framing_errors,
    discarded_bytes: self.discarded_bytes,
    total_bytes: self.total_bytes,
  }
}

///|
/// Clear the internal byte buffer and reset all statistics counters to zero.
pub fn StreamParser::reset(self : StreamParser) -> Unit {
  self.buffer = []
  self.valid_frames = 0
  self.crc_errors = 0
  self.framing_errors = 0
  self.discarded_bytes = 0
  self.total_bytes = 0
}

///|
fn extract_bytes(buf : Array[Byte], start : Int32, len : Int32) -> Bytes {
  let out : Array[Byte] = []
  for i = 0; i < len; i = i + 1 {
    out.push(buf[start + i])
  }
  Bytes::from_array(out)
}

///|
fn record_decode_error(self : StreamParser, err : DecodeError) -> Unit {
  match err {
    InvalidChecksum(..) => self.crc_errors = self.crc_errors + 1
    _ => self.framing_errors = self.framing_errors + 1
  }
}

///|
/// Final-mode handling of a sync candidate that cannot be completed.
fn drop_incomplete_candidate(self : StreamParser) -> Unit {
  self.framing_errors = self.framing_errors + 1
  self.discarded_bytes = self.discarded_bytes + 1
}

///|
fn compact_buffer(self : StreamParser, offset : Int32) -> Unit {
  if offset <= 0 {
    return
  }
  let remaining : Array[Byte] = []
  for i = offset; i < self.buffer.length(); i = i + 1 {
    remaining.push(self.buffer[i])
  }
  self.buffer = remaining
}

///|
fn scan_sbus(
  self : StreamParser,
  frames : Array[RcFrame],
  final_ : Bool,
) -> Int32 {
  let mut pos = 0
  let total = self.buffer.length()
  while pos < total {
    if self.buffer[pos].to_int() != sbus_header {
      pos = pos + 1
      self.discarded_bytes = self.discarded_bytes + 1
      continue
    }
    if total - pos < sbus_frame_len {
      if final_ {
        drop_incomplete_candidate(self)
        pos = pos + 1
        continue
      }
      break
    }
    let candidate = extract_bytes(self.buffer, pos, sbus_frame_len)
    match decode_sbus(candidate) {
      Ok(frame) => {
        frames.push(frame)
        self.valid_frames = self.valid_frames + 1
        pos = pos + sbus_frame_len
      }
      Err(err) => {
        record_decode_error(self, err)
        pos = pos + 1
        self.discarded_bytes = self.discarded_bytes + 1
      }
    }
  }
  pos
}

///|
fn scan_crsf(
  self : StreamParser,
  frames : Array[RcFrame],
  final_ : Bool,
) -> Int32 {
  let mut pos = 0
  let total = self.buffer.length()
  while pos < total {
    let addr = self.buffer[pos].to_int()
    if !is_valid_crsf_address(addr) {
      pos = pos + 1
      self.discarded_bytes = self.discarded_bytes + 1
      continue
    }
    if total - pos < 2 {
      if final_ {
        drop_incomplete_candidate(self)
        pos = pos + 1
        continue
      }
      break
    }
    let field_len = self.buffer[pos + 1].to_int()
    if field_len < crsf_min_len || field_len > crsf_max_len {
      self.framing_errors = self.framing_errors + 1
      pos = pos + 1
      self.discarded_bytes = self.discarded_bytes + 1
      continue
    }
    let frame_len = field_len + 2
    if total - pos < frame_len {
      if final_ {
        drop_incomplete_candidate(self)
        pos = pos + 1
        continue
      }
      break
    }
    let candidate = extract_bytes(self.buffer, pos, frame_len)
    // Step 1: verify the outer CRC. Until it matches, the frame boundary is
    // NOT trusted, so a mismatch only advances by one byte to resync.
    let expected_crc = crc8_dvb_s2(candidate, start=2, end=frame_len - 1)
    if expected_crc != candidate[frame_len - 1].to_int() {
      self.crc_errors = self.crc_errors + 1
      pos = pos + 1
      self.discarded_bytes = self.discarded_bytes + 1
      continue
    }
    // Step 2: the boundary is now verified by a complete, CRC-correct packet.
    // Parse the payload directly without recomputing CRC, and never search
    // inside its payload again (that could surface phantom frames smuggled
    // inside an unsupported or malformed outer packet).
    match decode_crsf_payload(candidate, field_len) {
      Ok(frame) => {
        frames.push(frame)
        self.valid_frames = self.valid_frames + 1
      }
      Err(UnsupportedFrameType(..)) =>
        // Legitimate CRSF traffic this library does not model: skip silently.
        self.discarded_bytes = self.discarded_bytes + frame_len
      Err(_) => {
        // Known type with a malformed payload (e.g. too short).
        self.framing_errors = self.framing_errors + 1
        self.discarded_bytes = self.discarded_bytes + frame_len
      }
    }
    pos = pos + frame_len
  }
  pos
}

///|
fn scan_ibus(
  self : StreamParser,
  frames : Array[RcFrame],
  final_ : Bool,
) -> Int32 {
  let mut pos = 0
  let total = self.buffer.length()
  while pos < total {
    if self.buffer[pos].to_int() != ibus_header_len {
      pos = pos + 1
      self.discarded_bytes = self.discarded_bytes + 1
      continue
    }
    if total - pos < 2 {
      if final_ {
        drop_incomplete_candidate(self)
        pos = pos + 1
        continue
      }
      break
    }
    if self.buffer[pos + 1].to_int() != ibus_header_cmd {
      pos = pos + 1
      self.discarded_bytes = self.discarded_bytes + 1
      continue
    }
    if total - pos < ibus_frame_len {
      if final_ {
        drop_incomplete_candidate(self)
        pos = pos + 1
        continue
      }
      break
    }
    let candidate = extract_bytes(self.buffer, pos, ibus_frame_len)
    match decode_ibus(candidate) {
      Ok(frame) => {
        frames.push(frame)
        self.valid_frames = self.valid_frames + 1
        pos = pos + ibus_frame_len
      }
      Err(err) => {
        record_decode_error(self, err)
        pos = pos + 1
        self.discarded_bytes = self.discarded_bytes + 1
      }
    }
  }
  pos
}

///|
/// Feed an arbitrary slice of incoming bytes into the parser and return all
/// valid `RcFrame`s extracted from the stream so far.
///
/// A sync candidate whose frame is not yet complete is kept buffered (at most
/// 24 / 63 / 31 bytes for SBUS / CRSF / iBUS). Empty chunks and arbitrary
/// chunk boundaries never force a decision; use `finish` at end of input.
pub fn StreamParser::feed(self : StreamParser, chunk : Bytes) -> Array[RcFrame] {
  for i = 0; i < chunk.length(); i = i + 1 {
    self.buffer.push(chunk[i])
  }
  self.total_bytes = self.total_bytes + chunk.length()
  self.scan(false)
}

///|
/// Flush the parser at end of input (EOF) or after the caller decides the
/// link has timed out, and return every frame that can still be recovered.
///
/// Any buffered sync candidate that can no longer be completed counts one
/// framing error; its first byte is dropped and scanning continues, so a
/// valid frame hidden behind a false long-`len` candidate is still recovered.
/// The buffer is left empty; cumulative statistics are kept (`total_bytes`
/// is not incremented again). Calling `finish` on an empty buffer returns an
/// empty array and changes nothing. `feed` never triggers this implicitly.
pub fn StreamParser::finish(self : StreamParser) -> Array[RcFrame] {
  self.scan(true)
}

///|
fn StreamParser::scan(self : StreamParser, final_ : Bool) -> Array[RcFrame] {
  let frames : Array[RcFrame] = []
  let consumed = match self.protocol {
    Sbus => scan_sbus(self, frames, final_)
    Crsf => scan_crsf(self, frames, final_)
    Ibus => scan_ibus(self, frames, final_)
  }
  compact_buffer(self, consumed)
  frames
}
