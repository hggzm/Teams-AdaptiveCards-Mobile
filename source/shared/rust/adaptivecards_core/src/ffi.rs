// Copyright (c) Microsoft Corporation. All rights reserved.
// Licensed under the MIT License.

//! C ABI over [`crate::datetime`]. Header: `include/adaptivecards_core.h` (cbindgen).
//!
//! Strings are byte buffers (`pointer`, `length`), not NUL-terminated and not required to be
//! UTF-8. Results are owned by the crate until passed to `ac_core_datetime_free`.

use core::ffi::c_void;

use crate::datetime::{self, LocalZone, Preparsed, WallTime};

/// Version of this ABI; bumped on any incompatible change.
pub const AC_CORE_ABI_VERSION: u32 = 1;

/// Success.
pub const AC_CORE_OK: i32 = 0;
/// A required pointer was null or a callback was missing.
pub const AC_CORE_INVALID_ARGUMENT: i32 = 1;
/// A zone callback reported failure.
pub const AC_CORE_ZONE_ERROR: i32 = 2;
/// Token index out of range.
pub const AC_CORE_OUT_OF_RANGE: i32 = 3;

/// `struct tm` fields: `year` counts from 1900, `month` is 0-11.
#[repr(C)]
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct AcCoreWallTime {
    pub year: i32,
    pub month: i32,
    pub day: i32,
    pub hour: i32,
    pub minute: i32,
    pub second: i32,
    pub is_dst: i32,
}

/// `mktime` on `wall`: writes the time value and the `strftime("%z")` offset of the normalised
/// fields in seconds east of UTC. Returns 0 on success.
pub type AcCoreMakeTimeFn = Option<
    unsafe extern "C" fn(
        context: *mut c_void,
        wall: *const AcCoreWallTime,
        out_time: *mut i64,
        out_utc_offset_seconds: *mut i64,
    ) -> i32,
>;

/// `localtime_r` on `time`. Returns 0 on success.
pub type AcCoreLocalTimeFn = Option<
    unsafe extern "C" fn(context: *mut c_void, time: i64, out_wall: *mut AcCoreWallTime) -> i32,
>;

/// The host's local time zone. The crate never reads a clock or time zone itself.
#[repr(C)]
pub struct AcCoreZone {
    pub context: *mut c_void,
    pub make_time: AcCoreMakeTimeFn,
    pub local_time: AcCoreLocalTimeFn,
}

/// One token. `text` points into the result and lives until `ac_core_datetime_free`.
#[repr(C)]
pub struct AcCoreDateTimeToken {
    pub text: *const u8,
    pub text_len: usize,
    /// `DateTimePreparsedTokenFormat` value.
    pub format: u32,
    /// Local date of a date token; zero for text tokens.
    pub date: AcCoreWallTime,
}

/// Opaque token list returned by `ac_core_datetime_preparse`.
pub struct AcCoreDateTimeResult(Preparsed);

impl From<WallTime> for AcCoreWallTime {
    fn from(w: WallTime) -> Self {
        Self {
            year: w.year,
            month: w.month,
            day: w.day,
            hour: w.hour,
            minute: w.minute,
            second: w.second,
            is_dst: w.is_dst,
        }
    }
}

impl From<AcCoreWallTime> for WallTime {
    fn from(w: AcCoreWallTime) -> Self {
        Self {
            year: w.year,
            month: w.month,
            day: w.day,
            hour: w.hour,
            minute: w.minute,
            second: w.second,
            is_dst: w.is_dst,
        }
    }
}

type MakeTime = unsafe extern "C" fn(*mut c_void, *const AcCoreWallTime, *mut i64, *mut i64) -> i32;
type LocalTime = unsafe extern "C" fn(*mut c_void, i64, *mut AcCoreWallTime) -> i32;

struct HostZone {
    context: *mut c_void,
    make_time: MakeTime,
    local_time: LocalTime,
}

impl LocalZone for HostZone {
    fn make_time(&self, wall: &WallTime) -> Option<(i64, i64)> {
        let wall = AcCoreWallTime::from(*wall);
        let (mut time, mut offset) = (0_i64, 0_i64);
        // SAFETY: the host promised valid callbacks; all pointers refer to live locals.
        let status = unsafe { (self.make_time)(self.context, &wall, &mut time, &mut offset) };
        (status == 0).then_some((time, offset))
    }

    fn local_time(&self, time: i64) -> Option<WallTime> {
        let mut wall = AcCoreWallTime::default();
        // SAFETY: as above.
        let status = unsafe { (self.local_time)(self.context, time, &mut wall) };
        (status == 0).then_some(wall.into())
    }
}

/// # Safety
/// `data` must be valid for `len` bytes, or may be null when `len` is 0.
unsafe fn bytes<'a>(data: *const u8, len: usize) -> Option<&'a [u8]> {
    if len == 0 {
        Some(&[])
    } else if data.is_null() {
        None
    } else {
        // SAFETY: guaranteed by the caller.
        Some(unsafe { core::slice::from_raw_parts(data, len) })
    }
}

#[no_mangle]
pub extern "C" fn ac_core_abi_version() -> u32 {
    AC_CORE_ABI_VERSION
}

/// Splits `input` into text and date tokens as the C++ `DateTimePreparser(input)` does.
///
/// # Safety
/// `input` must be valid for `input_len` bytes; `zone` must point to a valid zone whose
/// callbacks are safe to call with its `context`; `out_result` must be writable.
#[no_mangle]
pub unsafe extern "C" fn ac_core_datetime_preparse(
    input: *const u8,
    input_len: usize,
    zone: *const AcCoreZone,
    out_result: *mut *mut AcCoreDateTimeResult,
) -> i32 {
    if out_result.is_null() {
        return AC_CORE_INVALID_ARGUMENT;
    }
    // SAFETY: checked non-null above.
    unsafe { *out_result = core::ptr::null_mut() };
    // SAFETY: the caller guarantees `zone` is null or valid.
    let Some(zone) = (unsafe { zone.as_ref() }) else {
        return AC_CORE_INVALID_ARGUMENT;
    };
    let (Some(make_time), Some(local_time)) = (zone.make_time, zone.local_time) else {
        return AC_CORE_INVALID_ARGUMENT;
    };
    // SAFETY: guaranteed by the caller.
    let Some(input) = (unsafe { bytes(input, input_len) }) else {
        return AC_CORE_INVALID_ARGUMENT;
    };
    let host = HostZone {
        context: zone.context,
        make_time,
        local_time,
    };
    match datetime::preparse(input, &host) {
        Ok(parsed) => {
            // SAFETY: checked non-null above.
            unsafe { *out_result = Box::into_raw(Box::new(AcCoreDateTimeResult(parsed))) };
            AC_CORE_OK
        }
        Err(datetime::ZoneError) => AC_CORE_ZONE_ERROR,
    }
}

/// Number of tokens; 0 for a null result.
///
/// # Safety
/// `result` must be null or come from `ac_core_datetime_preparse` and not be freed.
#[no_mangle]
pub unsafe extern "C" fn ac_core_datetime_token_count(
    result: *const AcCoreDateTimeResult,
) -> usize {
    // SAFETY: guaranteed by the caller.
    unsafe { result.as_ref() }.map_or(0, |r| r.0.tokens.len())
}

/// Whether any date token was produced.
///
/// # Safety
/// As for `ac_core_datetime_token_count`.
#[no_mangle]
pub unsafe extern "C" fn ac_core_datetime_has_date_tokens(
    result: *const AcCoreDateTimeResult,
) -> bool {
    // SAFETY: guaranteed by the caller.
    unsafe { result.as_ref() }.is_some_and(|r| r.0.has_date_tokens)
}

/// Copies token `index` into `out_token`.
///
/// # Safety
/// As for `ac_core_datetime_token_count`; `out_token` must be writable.
#[no_mangle]
pub unsafe extern "C" fn ac_core_datetime_token(
    result: *const AcCoreDateTimeResult,
    index: usize,
    out_token: *mut AcCoreDateTimeToken,
) -> i32 {
    // SAFETY: guaranteed by the caller.
    let (Some(result), Some(out_token)) =
        (unsafe { result.as_ref() }, unsafe { out_token.as_mut() })
    else {
        return AC_CORE_INVALID_ARGUMENT;
    };
    let Some(token) = result.0.tokens.get(index) else {
        return AC_CORE_OUT_OF_RANGE;
    };
    *out_token = AcCoreDateTimeToken {
        text: token.text.as_ptr(),
        text_len: token.text.len(),
        format: token.format as u32,
        date: token.date.into(),
    };
    AC_CORE_OK
}

/// Frees a result; null is ignored.
///
/// # Safety
/// `result` must be null or come from `ac_core_datetime_preparse`, freed at most once.
#[no_mangle]
pub unsafe extern "C" fn ac_core_datetime_free(result: *mut AcCoreDateTimeResult) {
    if !result.is_null() {
        // SAFETY: guaranteed by the caller.
        drop(unsafe { Box::from_raw(result) });
    }
}

/// `DateTimePreparser::TryParseSimpleTime`: outputs are written only on success.
///
/// # Safety
/// `input` must be valid for `input_len` bytes; the outputs must be writable.
#[no_mangle]
pub unsafe extern "C" fn ac_core_datetime_try_parse_simple_time(
    input: *const u8,
    input_len: usize,
    out_hours: *mut u32,
    out_minutes: *mut u32,
) -> bool {
    // SAFETY: guaranteed by the caller.
    let parsed = unsafe { bytes(input, input_len) }.and_then(datetime::try_parse_simple_time);
    // SAFETY: guaranteed by the caller.
    match (parsed, unsafe { out_hours.as_mut() }, unsafe {
        out_minutes.as_mut()
    }) {
        (Some((hours, minutes)), Some(out_hours), Some(out_minutes)) => {
            *out_hours = hours;
            *out_minutes = minutes;
            true
        }
        _ => false,
    }
}

/// `DateTimePreparser::TryParseSimpleDate`: outputs are written only on success.
///
/// # Safety
/// As for `ac_core_datetime_try_parse_simple_time`.
#[no_mangle]
pub unsafe extern "C" fn ac_core_datetime_try_parse_simple_date(
    input: *const u8,
    input_len: usize,
    out_year: *mut u32,
    out_month: *mut u32,
    out_day: *mut u32,
) -> bool {
    // SAFETY: guaranteed by the caller.
    let parsed = unsafe { bytes(input, input_len) }.and_then(datetime::try_parse_simple_date);
    // SAFETY: guaranteed by the caller.
    let outs = unsafe { (out_year.as_mut(), out_month.as_mut(), out_day.as_mut()) };
    match (parsed, outs) {
        (Some((year, month, day)), (Some(out_year), Some(out_month), Some(out_day))) => {
            *out_year = year;
            *out_month = month;
            *out_day = day;
            true
        }
        _ => false,
    }
}
