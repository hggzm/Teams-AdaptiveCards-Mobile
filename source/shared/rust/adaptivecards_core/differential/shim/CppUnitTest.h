// Copyright (c) Microsoft Corporation. All rights reserved.
// Licensed under the MIT License.
// Linux stand-in for the Visual Studio CppUnitTest framework, enough to run DateAndTimeUnitTest.cpp.
#pragma once

#include <cstdio>
#include <stdexcept>
#include <string>
#include <utility>
#include <vector>

namespace shim
{
    using TestFn = void (*)();

    inline std::vector<std::pair<const char*, TestFn>>& Registry()
    {
        static std::vector<std::pair<const char*, TestFn>> tests;
        return tests;
    }

    inline int& SkipCount()
    {
        static int skips = 0;
        return skips;
    }

    struct Registrar
    {
        Registrar(const char* name, TestFn fn) { Registry().emplace_back(name, fn); }
    };
}

namespace Microsoft::VisualStudio::CppUnitTestFramework
{
    struct Assert
    {
        template <typename T>
        static void AreEqual(const T& expected, const T& actual, const wchar_t* = nullptr)
        {
            if (!(expected == actual))
            {
                throw std::runtime_error("AreEqual failed");
            }
        }

        static void IsTrue(bool condition, const wchar_t* = nullptr)
        {
            if (!condition)
            {
                throw std::runtime_error("IsTrue failed");
            }
        }

        static void IsFalse(bool condition, const wchar_t* = nullptr) { IsTrue(!condition); }
    };

    struct Logger
    {
        static void WriteMessage(const wchar_t* message)
        {
            if (std::wstring(message).rfind(L"Skipping", 0) == 0)
            {
                ++shim::SkipCount();
            }
        }
    };
}

#define TEST_CLASS(className) class className
#define TEST_METHOD(methodName) \
    struct methodName##Registrar \
    { \
        methodName##Registrar() { static ::shim::Registrar registrar(#methodName, &methodName); } \
    }; \
    static inline methodName##Registrar methodName##Instance{}; \
    static void methodName()
