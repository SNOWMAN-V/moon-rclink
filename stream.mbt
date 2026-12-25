///|
/// Stateful streaming byte parser for SBUS, CRSF, and iBUS receiver streams.
/// Handles arbitrary chunk boundaries (split frames), back-to-back concatenated
/// frames, leading/inter-frame noise bytes, false sync bytes, and corrupted
/// frames by resynchronizing byte-by-byte without swallowing subsequent valid
/// frames.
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
fn feed_sbus(self : StreamParser, frames : Array[RcFrame]) -> Int32 {
  let mut pos = 0
  let total = self.buffer.length()
  while pos < total {
    if self.buffer[pos].to_int() != sbus_header {
      pos = pos + 1
      self.discarded_bytes = self.discarded_bytes + 1
      continue
    }
    if total - pos < sbus_frame_len {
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
fn feed_crsf(self : StreamParser, frames : Array[RcFrame]) -> Int32 {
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
    // Never search inside its payload again: that could surface phantom frames
    // smuggled inside an unsupported (or malformed) outer packet.
    match decode_crsf(candidate) {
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
fn feed_ibus(self : StreamParser, frames : Array[RcFrame]) -> Int32 {
  let mut pos = 0
  let total = self.buffer.length()
  while pos < total {
    if self.buffer[pos].to_int() != ibus_header_len {
      pos = pos + 1
      self.discarded_bytes = self.discarded_bytes + 1
      continue
    }
    if total - pos < 2 {
      break
    }
    if self.buffer[pos + 1].to_int() != ibus_header_cmd {
      pos = pos + 1
      self.discarded_bytes = self.discarded_bytes + 1
      continue
    }
    if total - pos < ibus_frame_len {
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
pub fn StreamParser::feed(self : StreamParser, chunk : Bytes) -> Array[RcFrame] {
  for i = 0; i < chunk.length(); i = i + 1 {
    self.buffer.push(chunk[i])
  }
  self.total_bytes = self.total_bytes + chunk.length()
  let frames : Array[RcFrame] = []
  let consumed = match self.protocol {
    Sbus => feed_sbus(self, frames)
    Crsf => feed_crsf(self, frames)
    Ibus => feed_ibus(self, frames)
  }
  compact_buffer(self, consumed)
  frames
}
