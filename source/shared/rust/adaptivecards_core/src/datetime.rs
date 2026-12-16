// Copyright (c) Microsoft Corporation. All rights reserved.
// Licensed under the MIT License.

//! Port of the ObjectModel `DateTimePreparser` (`source/shared/cpp/ObjectModel/DateTimePreparser.cpp`).
//!
//! The C++ parser turns `{{DATE(...)}}` / `{{TIME(...)}}` into tokens using `mktime`,
//! `strftime("%z")` and `localtime_r`. Here those conversions come from a [`LocalZone`] supplied
//! by the caller, so the same host calls give byte-identical tokens.

use crate::civil;

/// `struct tm` fields: `year` counts from 1900 and `month` is 0-11.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct WallTime {
    pub year: i32,
    pub month: i32,
    pub day: i32,
    pub hour: i32,
    pub minute: i32,
    pub second: i32,
    pub is_dst: i32,
}

/// Local time zone conversions supplied by the host.
pub trait LocalZone {
    /// `mktime` on `wall` (passed with `is_dst == 0`). Returns the time value and the UTC offset,
    /// in seconds, of the normalised fields as `strftime("%z")` prints it; `None` on failure.
    fn make_time(&self, wall: &WallTime) -> Option<(i64, i64)>;

    /// `localtime_r`; `None` when the conversion fails.
    fn local_time(&self, time: i64) -> Option<WallTime>;
}

/// Same values as the C++ `DateTimePreparsedTokenFormat`.
#[repr(u32)]
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TokenFormat {
    RegularString = 0,
    Time = 1,
    DateCompact = 2,
    DateShort = 3,
    DateLong = 4,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Token {
    pub text: Vec<u8>,
    pub format: TokenFormat,
    /// Local date of a date token; all zero for text tokens.
    pub date: WallTime,
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Preparsed {
    pub tokens: Vec<Token>,
    pub has_date_tokens: bool,
}

/// The host zone failed to convert a time.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ZoneError;

impl Preparsed {
    fn add_text(&mut self, text: &[u8]) {
        if !text.is_empty() {
            self.tokens.push(Token {
                text: text.to_vec(),
                format: TokenFormat::RegularString,
                date: WallTime::default(),
            });
        }
    }

    fn add_date(&mut self, text: &[u8], date: WallTime, format: TokenFormat) {
        self.tokens.push(Token {
            text: text.to_vec(),
            format,
            date,
        });
        self.has_date_tokens = true;
    }
}

/// A zone with a constant offset and no daylight saving time.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct FixedOffsetZone {
    pub seconds_east: i32,
}

impl LocalZone for FixedOffsetZone {
    fn make_time(&self, wall: &WallTime) -> Option<(i64, i64)> {
        let offset = i64::from(self.seconds_east);
        Some((
            civil::wall_to_seconds(wall) - offset,
            percent_z_seconds(offset),
        ))
    }

    fn local_time(&self, time: i64) -> Option<WallTime> {
        civil::seconds_to_wall(time.checked_add(i64::from(self.seconds_east))?, 0)
    }
}

/// The offset as `strftime("%z")` prints it (`+hhmm`, seconds dropped), read back in seconds.
pub fn percent_z_seconds(seconds_east: i64) -> i64 {
    seconds_east / 60 * 60
}

/// Splits `input` into text and date tokens exactly as `DateTimePreparser(input)` does.
pub fn preparse(input: &[u8], zone: &dyn LocalZone) -> Result<Preparsed, ZoneError> {
    let mut out = Preparsed::default();
    if find(input, b"{{").is_none() {
        out.add_text(input);
        return Ok(out);
    }
    let mut text = input;
    while let Some(found) = search(text) {
        out.add_text(&text[..found.start]);
        convert(&mut out, &text[found.start..found.end], &found, zone)?;
        text = &text[found.end..];
    }
    out.add_text(text);
    Ok(out)
}

/// `HH:MM` as `DateTimePreparser::TryParseSimpleTime` accepts it (24:60 included).
pub fn try_parse_simple_time(input: &[u8]) -> Option<(u32, u32)> {
    let mut cursor = Cursor::new(input, 0);
    let hours = cursor.digits(2)?;
    cursor.literal(b":")?;
    let minutes = cursor.digits(2)?;
    cursor.at_end()?;
    is_valid_time(hours, minutes, 0).then_some((hours.unsigned_abs(), minutes.unsigned_abs()))
}

/// `YYYY-MM-DD` as `DateTimePreparser::TryParseSimpleDate` accepts it (month and day 00 included).
pub fn try_parse_simple_date(input: &[u8]) -> Option<(u32, u32, u32)> {
    let mut cursor = Cursor::new(input, 0);
    let year = cursor.digits(4)?;
    cursor.literal(b"-")?;
    let month = cursor.digits(2)?;
    cursor.literal(b"-")?;
    let day = cursor.digits(2)?;
    cursor.at_end()?;
    is_valid_date(year, month, day).then_some((
        year.unsigned_abs(),
        month.unsigned_abs(),
        day.unsigned_abs(),
    ))
}

struct UtcOffset {
    sign: u8,
    hours: i32,
    minutes: i32,
}

struct TokenMatch {
    start: usize,
    end: usize,
    is_date: bool,
    year: i32,
    month: i32,
    day: i32,
    hour: i32,
    minute: i32,
    second: i32,
    offset: Option<UtcOffset>,
    style: Option<u8>,
}

fn convert(
    out: &mut Preparsed,
    whole: &[u8],
    found: &TokenMatch,
    zone: &dyn LocalZone,
) -> Result<(), ZoneError> {
    if !found.is_date && found.style.is_some() {
        out.add_text(whole);
        return Ok(());
    }
    let (offset_hours, offset_minutes) = found
        .offset
        .as_ref()
        .map_or((0, 0), |offset| (offset.hours, offset.minutes));
    let valid = is_valid_date(found.year, found.month, found.day)
        && is_valid_time(found.hour, found.minute, found.second)
        && is_valid_time(offset_hours, offset_minutes, 0);
    if !valid {
        out.add_text(whole);
        return Ok(());
    }

    let mut offset = i64::from(offset_hours) * 3600 + i64::from(offset_minutes) * 60;
    if found.offset.as_ref().is_some_and(|o| o.sign == b'+') {
        offset = -offset;
    }
    let wall = WallTime {
        year: found.year - 1900,
        month: found.month - 1,
        day: found.day,
        hour: found.hour,
        minute: found.minute,
        second: found.second,
        is_dst: 0,
    };
    let (time, local_offset) = zone.make_time(&wall).ok_or(ZoneError)?;
    if time == -1 {
        // The C++ code adds the raw token here and still goes on to convert it.
        out.add_text(whole);
    }
    let utc = time.wrapping_add(offset).wrapping_add(local_offset);
    let Some(mut local) = zone.local_time(utc) else {
        return Ok(());
    };
    // Kept from the C++ code: it undoes the DST hour mktime added, and can leave hour == -1.
    if local.is_dst == 1 {
        local.hour -= 1;
    }
    if found.is_date {
        let format = match found.style {
            Some(b'S') => TokenFormat::DateShort,
            Some(b'L') => TokenFormat::DateLong,
            _ => TokenFormat::DateCompact,
        };
        out.add_date(whole, local, format);
    } else {
        out.add_text(format_time(&local).as_bytes());
    }
    Ok(())
}

/// `std::put_time(tm, "%I:%M %p")` in the classic locale.
fn format_time(time: &WallTime) -> String {
    let mut hour12 = time.hour % 12;
    if hour12 == 0 {
        hour12 = 12;
    }
    let meridiem = if time.hour > 11 { "PM" } else { "AM" };
    format!("{hour12:02}:{:02} {meridiem}", time.minute)
}

fn is_valid_date(year: i32, month: i32, day: i32) -> bool {
    if month > 12 || day > 31 {
        return false;
    }
    match month {
        4 | 6 | 9 | 11 => day <= 30,
        2 if (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 => day <= 29,
        2 => day <= 28,
        _ => true,
    }
}

fn is_valid_time(hours: i32, minutes: i32, seconds: i32) -> bool {
    hours <= 24 && minutes <= 60 && seconds <= 60
}

fn find(haystack: &[u8], needle: &[u8]) -> Option<usize> {
    haystack.windows(needle.len()).position(|w| w == needle)
}

/// Leftmost match of the C++ `std::regex`
/// `\{\{((DATE)|(TIME))\((\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(Z|([+-])(\d{2}):(\d{2}))(, ?SHORT|, ?LONG|, ?COMPACT|)\)\}\}`.
fn search(text: &[u8]) -> Option<TokenMatch> {
    let mut from = 0;
    while let Some(relative) = find(&text[from..], b"{{") {
        let start = from + relative;
        if let Some(found) = match_at(text, start) {
            return Some(found);
        }
        from = start + 1;
    }
    None
}

fn match_at(text: &[u8], start: usize) -> Option<TokenMatch> {
    let mut cursor = Cursor::new(text, start);
    cursor.literal(b"{{")?;
    let is_date = if cursor.literal(b"DATE").is_some() {
        true
    } else {
        cursor.literal(b"TIME")?;
        false
    };
    cursor.literal(b"(")?;
    let year = cursor.digits(4)?;
    cursor.literal(b"-")?;
    let month = cursor.digits(2)?;
    cursor.literal(b"-")?;
    let day = cursor.digits(2)?;
    cursor.literal(b"T")?;
    let hour = cursor.digits(2)?;
    cursor.literal(b":")?;
    let minute = cursor.digits(2)?;
    cursor.literal(b":")?;
    let second = cursor.digits(2)?;
    let offset = if cursor.literal(b"Z").is_some() {
        None
    } else {
        let sign = cursor.one_of(b"+-")?;
        let hours = cursor.digits(2)?;
        cursor.literal(b":")?;
        let minutes = cursor.digits(2)?;
        Some(UtcOffset {
            sign,
            hours,
            minutes,
        })
    };
    let style = cursor.style();
    cursor.literal(b")}}")?;
    Some(TokenMatch {
        start,
        end: cursor.position,
        is_date,
        year,
        month,
        day,
        hour,
        minute,
        second,
        offset,
        style,
    })
}

struct Cursor<'a> {
    text: &'a [u8],
    position: usize,
}

impl<'a> Cursor<'a> {
    fn new(text: &'a [u8], position: usize) -> Self {
        Self { text, position }
    }

    fn literal(&mut self, expected: &[u8]) -> Option<()> {
        let rest = self.text.get(self.position..)?;
        if rest.starts_with(expected) {
            self.position += expected.len();
            Some(())
        } else {
            None
        }
    }

    fn one_of(&mut self, choices: &[u8]) -> Option<u8> {
        let byte = *self.text.get(self.position)?;
        if choices.contains(&byte) {
            self.position += 1;
            Some(byte)
        } else {
            None
        }
    }

    /// Exactly `count` ASCII digits (`\d` in the classic locale).
    fn digits(&mut self, count: usize) -> Option<i32> {
        let end = self.position.checked_add(count)?;
        let run = self.text.get(self.position..end)?;
        if !run.iter().all(u8::is_ascii_digit) {
            return None;
        }
        self.position = end;
        Some(
            run.iter()
                .fold(0, |value, digit| value * 10 + i32::from(digit - b'0')),
        )
    }

    fn at_end(&self) -> Option<()> {
        (self.position == self.text.len()).then_some(())
    }

    /// `(, ?SHORT|, ?LONG|, ?COMPACT|)`: the style letter, or `None` (cursor unchanged).
    fn style(&mut self) -> Option<u8> {
        let saved = self.position;
        if self.literal(b",").is_some() {
            let _ = self.literal(b" ");
            const STYLES: [(&[u8], u8); 3] =
                [(b"SHORT", b'S'), (b"LONG", b'L'), (b"COMPACT", b'C')];
            for (word, letter) in STYLES {
                if self.literal(word).is_some() {
                    return Some(letter);
                }
            }
        }
        self.position = saved;
        None
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const UTC: FixedOffsetZone = FixedOffsetZone { seconds_east: 0 };

    fn texts(input: &str) -> Vec<String> {
        preparse(input.as_bytes(), &UTC)
            .unwrap()
            .tokens
            .into_iter()
            .map(|t| String::from_utf8(t.text).unwrap())
            .collect()
    }

    #[test]
    fn plain_text_is_one_token() {
        assert_eq!(texts("no tokens here"), ["no tokens here"]);
        assert!(texts("").is_empty());
    }

    #[test]
    fn style_needs_closing_parenthesis() {
        assert_eq!(texts("{{DATE(2017-02-13T20:46:30Z, SHORTX)}}").len(), 1);
        assert_eq!(texts("{{DATE(2017-02-13T20:46:30Z,  SHORT)}}").len(), 1);
    }

    #[test]
    fn finds_token_after_failed_start() {
        assert_eq!(
            texts("{{{{TIME(2017-10-28T02:17:00Z)}} end"),
            ["{{", "02:17 AM", " end"]
        );
    }

    #[test]
    fn formats_twelve_hour_clock() {
        let at = |hour| WallTime {
            hour,
            minute: 5,
            ..WallTime::default()
        };
        assert_eq!(format_time(&at(0)), "12:05 AM");
        assert_eq!(format_time(&at(12)), "12:05 PM");
        assert_eq!(format_time(&at(23)), "11:05 PM");
        assert_eq!(format_time(&at(-1)), "-1:05 AM");
    }

    #[test]
    fn simple_parsers_keep_cpp_bounds() {
        assert_eq!(try_parse_simple_time(b"24:60"), Some((24, 60)));
        assert_eq!(try_parse_simple_time(b"25:00"), None);
        assert_eq!(try_parse_simple_time(b"1:00"), None);
        assert_eq!(try_parse_simple_date(b"2017-00-00"), Some((2017, 0, 0)));
        assert_eq!(try_parse_simple_date(b"2019-02-29"), None);
        assert_eq!(try_parse_simple_date(b"2020-02-29"), Some((2020, 2, 29)));
        assert_eq!(try_parse_simple_date(b"2020-02-29\n"), None);
    }

    #[test]
    fn percent_z_drops_seconds() {
        assert_eq!(
            percent_z_seconds(-(7 * 3600 + 52 * 60 + 58)),
            -(7 * 3600 + 52 * 60)
        );
        assert_eq!(percent_z_seconds(19_800), 19_800);
    }
}
