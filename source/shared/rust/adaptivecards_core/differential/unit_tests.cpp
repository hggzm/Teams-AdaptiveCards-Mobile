// Copyright (c) Microsoft Corporation. All rights reserved.
// Licensed under the MIT License.
// Runs the shared-model DateAndTimeUnitTest.cpp on Linux through shim/CppUnitTest.h. run.sh copies
// the test into an empty directory so its "stdafx.h" resolves to shim/stdafx.h.
#include "DateAndTimeUnitTest.cpp"

#include <exception>

int main()
{
    int failed = 0;
    for (const auto& [name, test] : shim::Registry())
    {
        try
        {
            test();
        }
        catch (const std::exception& error)
        {
            ++failed;
            std::printf("FAIL %s: %s\n", name, error.what());
        }
    }
    const auto total = static_cast<int>(shim::Registry().size());
    std::printf("tests=%d failed=%d skipped=%d\n", total, failed, shim::SkipCount());
    return failed == 0 && total > 0 ? 0 : 1;
}
