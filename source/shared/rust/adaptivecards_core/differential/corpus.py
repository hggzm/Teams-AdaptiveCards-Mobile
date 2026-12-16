# Copyright (c) Microsoft Corporation. All rights reserved.
# Licensed under the MIT License.
"""Writes the differential corpus: one hex-encoded input per line, deterministic for a seed."""
import random
import sys

UNIT_TEST_INPUTS = [
    "{{TIME(2017-10-28T02:17:00Z)}}",
    "{{TIME(2017-10-27T18:19:09Z)}}",
    "{{TIME(2017-10-28T04:20:00+02:00)}}",
    "{{TIME(2017-10-28T11:25:00+09:00)}}",
    "{{TIME(2017-10-27T22:27:00-04:00)}}",
    "{{DATE(2017-02-13T20:46:30Z, COMPACT)}}",
    "{{DATE(2017-10-28T04:20:00+02:00, COMPACT)}}",
    "{{DATE(2017-10-28T11:25:00+09:00, COMPACT)}}",
    "{{DATE(2017-10-27T22:27:00-04:00, COMPACT)}}",
    "{{DATE(2017-10-27T22:27:00-04:00,COMPACT)}}",
    "{{DATE(2017-10-27T22:27:00-04:00,  COMPACT)}}",
    "{{TIME(2017-10-27T22:07:00Z, SHORT)}}",
    "{{TIME(2017-10-27T22:27:00-04:00, LONG)}}",
    "Hello {{TIME(2017-10-27T26:27:00Z, LONG)}} World!",
    "{{TIME(2017-10-27T22:7:00-04:00)}}",
    "{{TIME(2017-10-27T2:7:00Q04:00)}}",
    "You have arrived in New York on {{DATE(2017-10-27T22:23:00Z, SHORT)}}",
    "You have arrived in New York on {{DATE(2017-10-27T22:27:00-04:00, SHORT)}} at "
    "{{TIME(2017-10-27T22:27:00-04:00)}}.\r have a good trip",
    "You will arrived in Seattle on {{DATE(2017-10-27T22:23:00Z, SHORT)}}; have a good trip",
    "{a{DATE(2017-02-13T20:46:30Z, SHORT)}}",
    "{{DATE(2017-02-13T20:46:30Z, SHORT)}",
    "{{DATE(2017a02-13T20:46:30Z, SHORT)}}",
    "{{DATE(2017-02-13T20:46:30Z)}}",
    "{{DATE(2017-02-13T20:46:30Z, LONG)}}",
    "{{DATE(2017-02-13T20:46:30Z, SHORT)}}",
    "{{DATE(2017-02-13T20:46:30Z, Long)}}",
    "{{DATE(2017-99-14T06:08:00Z)}}",
    "{{TIME(2017-99-14T06:08:00Z)}}",
    "{{DATE(1992-02-29T18:08:00Z)}}",
    "{{DATE(1992-02-29T07:59:00Z)}}",
    "{{DATE(1994-02-29T06:08:00Z)}}",
]

# UTC instants (y, m, d, h) near DST changes of the zones in run.sh, plus local midnights.
TRANSITIONS = [
    (2017, 3, 12, 10), (2017, 11, 5, 9), (2017, 3, 12, 7), (2017, 11, 5, 6),
    (2017, 3, 26, 1), (2017, 10, 29, 1), (2017, 4, 1, 15), (2017, 9, 30, 15),
    (2017, 4, 1, 14), (2017, 9, 23, 14), (2017, 2, 19, 2), (2017, 10, 15, 3),
    (2017, 7, 1, 6), (2017, 7, 1, 7), (2017, 1, 1, 8), (2024, 3, 10, 10),
    (2024, 11, 3, 9), (1999, 4, 4, 10), (1999, 10, 31, 9), (2038, 1, 19, 3),
    (1970, 1, 1, 0), (1969, 12, 31, 23), (2000, 2, 29, 12), (2100, 2, 28, 23),
]

OFFSETS = ["Z", "+00:00", "-00:00", "+02:00", "-04:00", "+05:30", "+05:45", "+09:00", "+13:45",
           "+14:00", "-12:00", "-03:30", "+24:00", "+24:60", "+25:00", "-99:99", "+00:61"]
STYLES = ["", ", SHORT", ",SHORT", ", LONG", ",LONG", ", COMPACT", ",COMPACT", ",  SHORT",
          ", Long", ", short", ",", ", ", ", MEDIUM", " ,SHORT"]
NOISE = ["", "a", " ", "{", "}", "{{", "}}", "(", ")", "\u00e9", "\u65e5\u672c", "\U0001f600",
         "\r\n", "\t", "\\", "DATE", "{{DATE(", ")}}"]


def token(rng, kind, y, mo, d, h, mi, s, offset, style):
    return f"{{{{{kind}({y:04d}-{mo:02d}-{d:02d}T{h:02d}:{mi:02d}:{s:02d}{offset}{style})}}}}"


def random_token(rng):
    kind = rng.choice(["DATE", "TIME", "DATE", "TIME", "DATA", "date"])
    y = rng.choice([0, 1, 1900, 1969, 1970, 1992, 1994, 1999, 2000, 2016, 2017, 2024, 2037, 2038,
                    2100, 2400, 9999, rng.randint(1000, 2200)])
    mo = rng.choice([0, 1, 2, 3, 4, 6, 9, 10, 11, 12, 13, 99, rng.randint(1, 12)])
    d = rng.choice([0, 1, 28, 29, 30, 31, 32, 99, rng.randint(1, 31)])
    h = rng.choice([0, 1, 2, 3, 12, 23, 24, 25, rng.randint(0, 23)])
    mi = rng.choice([0, 30, 59, 60, 61, rng.randint(0, 59)])
    s = rng.choice([0, 59, 60, 61, rng.randint(0, 59)])
    return token(rng, kind, y, mo, d, h, mi, s, rng.choice(OFFSETS), rng.choice(STYLES))


def mutate(rng, text):
    chars = list(text)
    for _ in range(rng.randint(1, 3)):
        op = rng.randint(0, 2)
        at = rng.randrange(len(chars) + 1)
        if op == 0 and chars and at < len(chars):
            del chars[at]
        elif op == 1:
            chars.insert(at, rng.choice("{}()-:TZ+, 0123456789aDATEIM"))
        elif chars and at < len(chars):
            chars[at] = rng.choice("{}()-:TZ+, 0123456789")
    return "".join(chars)


def transition_tokens():
    for (y, mo, d, h) in TRANSITIONS:
        for delta_minutes in range(-180, 181, 15):
            total = h * 60 + delta_minutes
            day_shift, minute_of_day = divmod(total, 24 * 60)
            hh, mm = divmod(minute_of_day, 60)
            dd = d + day_shift
            if not 1 <= dd <= 28 + 3 * (mo != 2):
                continue
            for kind in ("DATE", "TIME"):
                for offset in ("Z", "+05:30", "-04:00"):
                    yield token(None, kind, y, mo, dd, hh, mm, 0, offset, "")
                    yield token(None, kind, y, mo, dd, hh, mm, 59, offset, "")


def simple_inputs(rng):
    for value in ["00:00", "23:59", "24:00", "24:60", "25:00", "12:61", "1:00", "12:5", "12:30\n",
                  " 12:30", "12-30", "\u0661\u0662:\u0663\u0660", "2017-02-29", "2016-02-29",
                  "2000-02-29", "1900-02-29", "2017-00-00", "2017-13-01", "2017-04-31", "2017-1-01",
                  "17-01-01", "2017-01-01T", "9999-12-31", "0000-01-01", ""]:
        yield value
    for _ in range(400):
        yield f"{rng.randint(0, 30):02d}:{rng.randint(0, 70):02d}"
        yield f"{rng.randint(0, 9999):04d}-{rng.randint(0, 14):02d}-{rng.randint(0, 33):02d}"


def corpus(seed, count):
    rng = random.Random(seed)
    items = [s.encode() for s in UNIT_TEST_INPUTS]
    items += [t.encode() for t in transition_tokens()]
    items += [s.encode() for s in simple_inputs(rng)]
    for _ in range(count):
        parts = []
        for _ in range(rng.randint(1, 4)):
            parts.append(rng.choice(NOISE))
            piece = random_token(rng)
            parts.append(mutate(rng, piece) if rng.random() < 0.3 else piece)
        parts.append(rng.choice(NOISE))
        data = "".join(parts).encode()
        if rng.random() < 0.05:
            data = b"\xff\xfe" + data + b"\x80"
        items.append(data)
    return items


if __name__ == "__main__":
    seed = int(sys.argv[1]) if len(sys.argv) > 1 else 20261215
    count = int(sys.argv[2]) if len(sys.argv) > 2 else 20000
    for item in corpus(seed, count):
        print(item.hex())
