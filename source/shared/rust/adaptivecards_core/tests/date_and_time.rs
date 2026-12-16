// Copyright (c) Microsoft Corporation. All rights reserved.
// Licensed under the MIT License.

//! Port of `AdaptiveCardsSharedModelUnitTest/DateAndTimeUnitTest.cpp`. The C++ tests run only in
//! the Pacific time zone; here that zone is [`UsPacific`], which follows POSIX `mktime` with
//! `tm_isdst = 0` the way glibc, bionic and Darwin do.

use adaptivecards_core::datetime::{
    preparse, FixedOffsetZone, LocalZone, Preparsed, TokenFormat, WallTime,
};

const STANDARD: i32 = -8 * 3600;
const DAYLIGHT: i32 = -7 * 3600;

struct UsPacific;

fn utc_seconds(year: i32, month: i32, day: i32, hour: i32) -> i64 {
    let wall = WallTime {
        year: year - 1900,
        month: month - 1,
        day,
        hour,
        ..WallTime::default()
    };
    FixedOffsetZone { seconds_east: 0 }
        .make_time(&wall)
        .unwrap()
        .0
}

/// Day of month of the `nth` (1-based, or -1 for last) Sunday.
fn sunday(year: i32, month: i32, nth: i32) -> i32 {
    let weekday = |day| (utc_seconds(year, month, day, 0).div_euclid(86_400) + 4).rem_euclid(7);
    let sundays: Vec<i32> = (1..=31)
        .filter(|&day| {
            let wall = FixedOffsetZone { seconds_east: 0 }
                .local_time(utc_seconds(year, month, day, 0))
                .unwrap();
            wall.month == month - 1 && weekday(day) == 0
        })
        .collect();
    if nth < 0 {
        *sundays.last().unwrap()
    } else {
        sundays[usize::try_from(nth - 1).unwrap()]
    }
}

impl UsPacific {
    fn is_dst(time: i64) -> bool {
        let year = FixedOffsetZone {
            seconds_east: STANDARD,
        }
        .local_time(time)
        .unwrap()
        .year
            + 1900;
        let (start, end) = if year >= 2007 {
            ((3, sunday(year, 3, 2)), (11, sunday(year, 11, 1)))
        } else {
            ((4, sunday(year, 4, 1)), (10, sunday(year, 10, -1)))
        };
        let start = utc_seconds(year, start.0, start.1, 2) - i64::from(STANDARD);
        let end = utc_seconds(year, end.0, end.1, 2) - i64::from(DAYLIGHT);
        (start..end).contains(&time)
    }

    fn offset(time: i64) -> i32 {
        if Self::is_dst(time) {
            DAYLIGHT
        } else {
            STANDARD
        }
    }
}

impl LocalZone for UsPacific {
    fn make_time(&self, wall: &WallTime) -> Option<(i64, i64)> {
        let (time, _) = FixedOffsetZone {
            seconds_east: STANDARD,
        }
        .make_time(wall)?;
        Some((time, i64::from(Self::offset(time))))
    }

    fn local_time(&self, time: i64) -> Option<WallTime> {
        let mut wall = FixedOffsetZone {
            seconds_east: Self::offset(time),
        }
        .local_time(time)?;
        wall.is_dst = i32::from(Self::is_dst(time));
        Some(wall)
    }
}

fn parse(input: &str) -> Preparsed {
    preparse(input.as_bytes(), &UsPacific).unwrap()
}

fn text(parsed: &Preparsed, index: usize) -> &str {
    std::str::from_utf8(&parsed.tokens[index].text).unwrap()
}

/// `(day, month 0-11, year)` as `DateTimePreparsedToken` reports them.
fn date(parsed: &Preparsed, index: usize) -> (i32, i32, i32) {
    let d = parsed.tokens[index].date;
    (d.day, d.month, d.year + 1900)
}

fn assert_time(input: &str, expected: &str) {
    let parsed = parse(input);
    assert_eq!(text(&parsed, 0), expected, "{input}");
    assert_eq!(parsed.tokens[0].format, TokenFormat::RegularString);
}

fn assert_date(input: &str, expected: (i32, i32, i32), format: TokenFormat) {
    let parsed = parse(input);
    assert_eq!(text(&parsed, 0), input);
    assert_eq!(date(&parsed, 0), expected, "{input}");
    assert_eq!(parsed.tokens[0].format, format);
    assert!(parsed.has_date_tokens);
}

fn assert_unchanged(input: &str) {
    let parsed = parse(input);
    assert_eq!(parsed.tokens.len(), 1, "{input}");
    assert_eq!(text(&parsed, 0), input);
    assert_eq!(parsed.tokens[0].format, TokenFormat::RegularString);
    assert!(!parsed.has_date_tokens);
}

#[test]
fn transform_to_time() {
    assert_time("{{TIME(2017-10-28T02:17:00Z)}}", "07:17 PM");
    assert_time("{{TIME(2017-10-27T18:19:09Z)}}", "11:19 AM");
    assert_time("{{TIME(2017-10-28T04:20:00+02:00)}}", "07:20 PM");
    assert_time("{{TIME(2017-10-28T11:25:00+09:00)}}", "07:25 PM");
    assert_time("{{TIME(2017-10-27T22:27:00-04:00)}}", "07:27 PM");
}

#[test]
fn transform_to_date() {
    use TokenFormat::DateCompact;
    assert_date(
        "{{DATE(2017-02-13T20:46:30Z, COMPACT)}}",
        (13, 1, 2017),
        DateCompact,
    );
    assert_date(
        "{{DATE(2017-10-28T04:20:00+02:00, COMPACT)}}",
        (27, 9, 2017),
        DateCompact,
    );
    assert_date(
        "{{DATE(2017-10-28T11:25:00+09:00, COMPACT)}}",
        (27, 9, 2017),
        DateCompact,
    );
    assert_date(
        "{{DATE(2017-10-27T22:27:00-04:00, COMPACT)}}",
        (27, 9, 2017),
        DateCompact,
    );
    assert_date(
        "{{DATE(2017-10-27T22:27:00-04:00,COMPACT)}}",
        (27, 9, 2017),
        DateCompact,
    );
}

#[test]
fn date_styles() {
    assert_date(
        "{{DATE(2017-02-13T20:46:30Z)}}",
        (13, 1, 2017),
        TokenFormat::DateCompact,
    );
    assert_date(
        "{{DATE(2017-02-13T20:46:30Z, LONG)}}",
        (13, 1, 2017),
        TokenFormat::DateLong,
    );
    assert_date(
        "{{DATE(2017-02-13T20:46:30Z, SHORT)}}",
        (13, 1, 2017),
        TokenFormat::DateShort,
    );
}

#[test]
fn leap_years() {
    assert_date(
        "{{DATE(1992-02-29T18:08:00Z)}}",
        (29, 1, 1992),
        TokenFormat::DateCompact,
    );
    assert_date(
        "{{DATE(1992-02-29T07:59:00Z)}}",
        (28, 1, 1992),
        TokenFormat::DateCompact,
    );
    assert_unchanged("{{DATE(1994-02-29T06:08:00Z)}}");
}

#[test]
fn rejected_tokens_stay_text() {
    for input in [
        "{{DATE(2017-10-27T22:27:00-04:00,  COMPACT)}}",
        "{{TIME(2017-10-27T22:07:00Z, SHORT)}}",
        "{{TIME(2017-10-27T22:27:00-04:00, LONG)}}",
        "{{TIME(2017-10-27T22:7:00-04:00)}}",
        "{{TIME(2017-10-27T2:7:00Q04:00)}}",
        "{a{DATE(2017-02-13T20:46:30Z, SHORT)}}",
        "{{DATE(2017-02-13T20:46:30Z, SHORT)}",
        "{{DATE(2017a02-13T20:46:30Z, SHORT)}}",
        "{{DATE(2017-02-13T20:46:30Z, Long)}}",
        "{{DATE(2017-99-14T06:08:00Z)}}",
        "{{TIME(2017-99-14T06:08:00Z)}}",
    ] {
        assert_unchanged(input);
    }
}

#[test]
fn time_with_long_format_in_text() {
    let parsed = parse("Hello {{TIME(2017-10-27T26:27:00Z, LONG)}} World!");
    let texts: Vec<&str> = (0..parsed.tokens.len()).map(|i| text(&parsed, i)).collect();
    assert_eq!(
        texts,
        ["Hello ", "{{TIME(2017-10-27T26:27:00Z, LONG)}}", " World!"]
    );
}

#[test]
fn iso8601_with_text() {
    let parsed = parse("You have arrived in New York on {{DATE(2017-10-27T22:23:00Z, SHORT)}}");
    let last = parsed.tokens.len() - 1;
    assert_eq!(text(&parsed, last), "{{DATE(2017-10-27T22:23:00Z, SHORT)}}");
    assert_eq!(parsed.tokens[last].format, TokenFormat::DateShort);
}

#[test]
fn two_iso8601_with_text() {
    let parsed = parse(
        "You have arrived in New York on {{DATE(2017-10-27T22:27:00-04:00, SHORT)}} at \
         {{TIME(2017-10-27T22:27:00-04:00)}}.\r have a good trip",
    );
    assert_eq!(parsed.tokens.len(), 5);
    assert_eq!(text(&parsed, 0), "You have arrived in New York on ");
    assert_eq!(
        text(&parsed, 1),
        "{{DATE(2017-10-27T22:27:00-04:00, SHORT)}}"
    );
    assert_eq!(date(&parsed, 1), (27, 9, 2017));
    assert_eq!(parsed.tokens[1].format, TokenFormat::DateShort);
    assert_eq!(text(&parsed, 2), " at ");
    assert_eq!(text(&parsed, 3), "07:27 PM");
    assert_eq!(text(&parsed, 4), ".\r have a good trip");
    for index in [0, 2, 3, 4] {
        assert_eq!(parsed.tokens[index].format, TokenFormat::RegularString);
    }
}

#[test]
fn prefix_iso8601_suffix() {
    let parsed = parse(
        "You will arrived in Seattle on {{DATE(2017-10-27T22:23:00Z, SHORT)}}; have a good trip",
    );
    assert_eq!(parsed.tokens.len(), 3);
    assert_eq!(text(&parsed, 0), "You will arrived in Seattle on ");
    assert_eq!(text(&parsed, 1), "{{DATE(2017-10-27T22:23:00Z, SHORT)}}");
    assert_eq!(date(&parsed, 1), (27, 9, 2017));
    assert_eq!(parsed.tokens[1].format, TokenFormat::DateShort);
    assert_eq!(text(&parsed, 2), "; have a good trip");
}

/// Kept bug: during DST a local time of 23:xx comes out as hour -1 of the next day.
#[test]
fn dst_late_evening_quirk_is_preserved() {
    assert_time("{{TIME(2017-07-01T06:30:00Z)}}", "-1:30 AM");
    assert_date(
        "{{DATE(2017-07-01T06:30:00Z)}}",
        (1, 6, 2017),
        TokenFormat::DateCompact,
    );
}

#[test]
fn non_ascii_text_around_tokens() {
    let parsed = parse("caf\u{e9} {{DATE(2017-02-13T20:46:30Z)}} \u{65e5}\u{672c} \u{1f600}");
    assert_eq!(text(&parsed, 0), "caf\u{e9} ");
    assert_eq!(text(&parsed, 2), " \u{65e5}\u{672c} \u{1f600}");
}
