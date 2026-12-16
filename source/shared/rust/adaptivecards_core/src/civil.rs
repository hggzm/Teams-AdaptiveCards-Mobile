// Copyright (c) Microsoft Corporation. All rights reserved.
// Licensed under the MIT License.

//! Proleptic Gregorian calendar arithmetic (Howard Hinnant's `days_from_civil` algorithms).

use crate::datetime::WallTime;

const SECONDS_PER_DAY: i64 = 86_400;

/// Days since 1970-01-01 for `year`-`month`-`day`, with `month` in 1..=12.
pub(crate) fn days_from_civil(year: i64, month: i64, day: i64) -> i64 {
    let year = if month <= 2 { year - 1 } else { year };
    let era = year.div_euclid(400);
    let year_of_era = year - era * 400;
    let month_from_march = (month + 9) % 12;
    let day_of_year = (153 * month_from_march + 2) / 5 + day - 1;
    let day_of_era = year_of_era * 365 + year_of_era / 4 - year_of_era / 100 + day_of_year;
    era * 146_097 + day_of_era - 719_468
}

/// Inverse of [`days_from_civil`]: `(year, month 1..=12, day 1..=31)`.
pub(crate) fn civil_from_days(days: i64) -> (i64, i64, i64) {
    let days = days + 719_468;
    let era = days.div_euclid(146_097);
    let day_of_era = days - era * 146_097;
    let year_of_era =
        (day_of_era - day_of_era / 1460 + day_of_era / 36_524 - day_of_era / 146_096) / 365;
    let day_of_year = day_of_era - (365 * year_of_era + year_of_era / 4 - year_of_era / 100);
    let month_from_march = (5 * day_of_year + 2) / 153;
    let day = day_of_year - (153 * month_from_march + 2) / 5 + 1;
    let month = if month_from_march < 10 {
        month_from_march + 3
    } else {
        month_from_march - 9
    };
    let year = year_of_era + era * 400;
    (if month <= 2 { year + 1 } else { year }, month, day)
}

/// Seconds since the epoch for `wall` read as UTC, normalising out-of-range fields like `mktime`.
pub(crate) fn wall_to_seconds(wall: &WallTime) -> i64 {
    let month = i64::from(wall.month);
    let year = i64::from(wall.year) + 1900 + month.div_euclid(12);
    let days = days_from_civil(year, month.rem_euclid(12) + 1, 1) + i64::from(wall.day) - 1;
    days * SECONDS_PER_DAY
        + i64::from(wall.hour) * 3600
        + i64::from(wall.minute) * 60
        + i64::from(wall.second)
}

/// Wall-clock fields of `seconds` read as UTC; `None` when the year does not fit `struct tm`.
pub(crate) fn seconds_to_wall(seconds: i64, is_dst: i32) -> Option<WallTime> {
    let days = seconds.div_euclid(SECONDS_PER_DAY);
    let second_of_day = seconds.rem_euclid(SECONDS_PER_DAY);
    let (year, month, day) = civil_from_days(days);
    Some(WallTime {
        year: i32::try_from(year - 1900).ok()?,
        month: i32::try_from(month - 1).ok()?,
        day: i32::try_from(day).ok()?,
        hour: i32::try_from(second_of_day / 3600).ok()?,
        minute: i32::try_from(second_of_day % 3600 / 60).ok()?,
        second: i32::try_from(second_of_day % 60).ok()?,
        is_dst,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn round_trips_across_eras() {
        for days in (-800_000..800_000).step_by(997) {
            let (y, m, d) = civil_from_days(days);
            assert_eq!(days_from_civil(y, m, d), days);
        }
    }

    #[test]
    fn known_dates() {
        assert_eq!(days_from_civil(1970, 1, 1), 0);
        assert_eq!(days_from_civil(2000, 3, 1), 11_017);
        assert_eq!(civil_from_days(-1), (1969, 12, 31));
    }

    #[test]
    fn normalises_like_mktime() {
        let wall = WallTime {
            year: 117,
            month: -1,
            day: 0,
            hour: 24,
            minute: 60,
            second: 60,
            is_dst: 0,
        };
        let normalised = seconds_to_wall(wall_to_seconds(&wall), 0).unwrap();
        assert_eq!(
            (normalised.year, normalised.month, normalised.day),
            (116, 11, 1)
        );
        assert_eq!(
            (normalised.hour, normalised.minute, normalised.second),
            (1, 1, 0)
        );
    }
}
