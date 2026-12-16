// Copyright (c) Microsoft Corporation. All rights reserved.
// Licensed under the MIT License.
// Force-included by run.sh. Libraries other than libc++ with bionic or Darwin need the standard
// headers below up front, and none of them defines __unused (ParseUtil.h, HostConfig.cpp use it).
// Defined only after the system headers, where glibc uses __unused as a field name.
#pragma once

#include <algorithm>
#include <cctype>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <ctime>
#include <exception>
#include <fstream>
#include <functional>
#include <iomanip>
#include <iostream>
#include <limits>
#include <locale>
#include <memory>
#include <mutex>
#include <numeric>
#include <optional>
#include <regex>
#include <sstream>
#include <stdexcept>
#include <string>
#include <thread>
#include <unordered_map>
#include <unordered_set>
#include <vector>

#ifndef __unused
#define __unused __attribute__((unused))
#endif
