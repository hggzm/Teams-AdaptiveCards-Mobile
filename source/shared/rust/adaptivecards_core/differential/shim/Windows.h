// Copyright (c) Microsoft Corporation. All rights reserved.
// Licensed under the MIT License.
// Only what DateAndTimeUnitTest.cpp uses: the standard-time bias of the TZ in effect.
#pragma once

#include <time.h>

struct TIME_ZONE_INFORMATION
{
    long Bias;
};

inline unsigned long GetTimeZoneInformation(TIME_ZONE_INFORMATION* info)
{
    tzset();
    info->Bias = timezone / 60;
    return 0;
}
