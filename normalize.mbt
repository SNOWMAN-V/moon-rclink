///|
/// Standard SBUS/CRSF active minimum channel value (~1000 us).
pub let sbus_crsf_min : Int32 = 172

///|
/// Standard SBUS/CRSF active maximum channel value (~2000 us).
pub let sbus_crsf_max : Int32 = 1811

///|
/// Full 11-bit raw minimum value.
pub let raw_11bit_min : Int32 = 0

///|
/// Full 11-bit raw maximum value.
pub let raw_11bit_max : Int32 = 2047

///|
/// Standard RC pulse-width minimum in microseconds.
pub let us_min_default : Int32 = 1000

///|
/// Standard RC pulse-width maximum in microseconds.
pub let us_max_default : Int32 = 2000

///|
/// Clamp a floating-point value into `[min_val, max_val]`.
pub fn clamp_float(
  value : Double,
  min_val : Double,
  max_val : Double,
) -> Double {
  if value < min_val {
    min_val
  } else if value > max_val {
    max_val
  } else {
    value
  }
}

///|
/// Clamp an integer value into `[min_val, max_val]`.
pub fn clamp_int(value : Int32, min_val : Int32, max_val : Int32) -> Int32 {
  if value < min_val {
    min_val
  } else if value > max_val {
    max_val
  } else {
    value
  }
}

///|
/// Apply a symmetric deadband around `0.0` for a value normalized in `[-1.0, 1.0]`.
/// Values with `|value| <= deadband` become `0.0`. Values outside the deadband
/// are smoothly rescaled back onto `[-1.0, 1.0]` to avoid a step discontinuity.
pub fn apply_deadband(value : Double, deadband : Double) -> Double {
  let clamped = clamp_float(value, -1.0, 1.0)
  let db = clamp_float(deadband, 0.0, 1.0)
  if db <= 0.0 {
    return clamped
  }
  if db >= 1.0 {
    return 0.0
  }
  let mag = clamped.abs()
  if mag <= db {
    0.0
  } else {
    let scaled = (mag - db) / (1.0 - db)
    if clamped < 0.0 {
      -scaled
    } else {
      scaled
    }
  }
}

///|
/// Map a raw integer channel value from `[raw_min, raw_max]` to `[-1.0, 1.0]`,
/// with clamping and optional symmetric deadband.
pub fn normalize_range(
  raw : Int32,
  raw_min : Int32,
  raw_max : Int32,
  deadband~ : Double = 0.0,
) -> Double {
  if raw_max <= raw_min {
    return 0.0
  }
  // Convert before subtracting: Int32 subtraction can overflow for extreme
  // inputs (e.g. raw = -2147483648 would otherwise wrap to a positive value).
  let span = raw_max.to_double() - raw_min.to_double()
  let ratio = (raw.to_double() - raw_min.to_double()) / span
  let normalized = clamp_float(ratio * 2.0 - 1.0, -1.0, 1.0)
  apply_deadband(normalized, deadband)
}

///|
/// Map a raw integer channel value from `[raw_min, raw_max]` into a pulse width
/// in `[us_min, us_max]`, with clamping and optional symmetric deadband around
/// the center value.
pub fn raw_to_us_range(
  raw : Int32,
  raw_min : Int32,
  raw_max : Int32,
  us_min~ : Int32 = us_min_default,
  us_max~ : Int32 = us_max_default,
  deadband~ : Double = 0.0,
) -> Int32 {
  let norm = normalize_range(raw, raw_min, raw_max, deadband~)
  let lo = us_min.to_double()
  let hi = us_max.to_double()
  let us = lo + (norm + 1.0) * 0.5 * (hi - lo)
  clamp_int((us + 0.5).to_int(), us_min, us_max)
}

///|
/// Normalize a full-scale 11-bit value (`0..2047`) into `[-1.0, 1.0]`.
pub fn normalize_11bit(raw : Int32, deadband~ : Double = 0.0) -> Double {
  normalize_range(raw, raw_11bit_min, raw_11bit_max, deadband~)
}

///|
/// Normalize a channel value to `[-1.0, 1.0]` using the protocol's standard
/// active range (`172..1811` for SBUS/CRSF, `1000..2000` for iBUS).
pub fn normalize_channel(
  protocol : Protocol,
  raw : Int32,
  deadband~ : Double = 0.0,
) -> Double {
  match protocol {
    Sbus | Crsf => normalize_range(raw, sbus_crsf_min, sbus_crsf_max, deadband~)
    Ibus => normalize_range(raw, us_min_default, us_max_default, deadband~)
  }
}

///|
/// Convert a channel value to microseconds in `[1000, 2000]` using the
/// protocol's standard active range.
pub fn channel_to_us(
  protocol : Protocol,
  raw : Int32,
  deadband~ : Double = 0.0,
) -> Int32 {
  match protocol {
    Sbus | Crsf =>
      raw_to_us_range(
        raw,
        sbus_crsf_min,
        sbus_crsf_max,
        us_min=us_min_default,
        us_max=us_max_default,
        deadband~,
      )
    Ibus =>
      raw_to_us_range(
        raw,
        us_min_default,
        us_max_default,
        us_min=us_min_default,
        us_max=us_max_default,
        deadband~,
      )
  }
}

///|
/// Normalize all channels in an `RcFrame` into `[-1.0, 1.0]`.
pub fn normalize_channels(
  frame : RcFrame,
  deadband~ : Double = 0.0,
) -> Array[Double] {
  let out : Array[Double] = []
  for ch in frame.channels {
    out.push(normalize_channel(frame.protocol, ch, deadband~))
  }
  out
}

///|
/// Convert all channels in an `RcFrame` into `[1000, 2000]` microseconds.
pub fn channels_to_us(
  frame : RcFrame,
  deadband~ : Double = 0.0,
) -> Array[Int32] {
  let out : Array[Int32] = []
  for ch in frame.channels {
    out.push(channel_to_us(frame.protocol, ch, deadband~))
  }
  out
}
