// Copyright (c) Microsoft Corporation. All rights reserved.
// Licensed under the MIT License.
// Reads hex-encoded inputs (one per line) and prints what DateTimePreparser makes of each, so the
// C++ and Rust builds of the ObjectModel can be diffed byte for byte.
#include "pch.h"
#include "DateTimePreparser.h"

#include <cstdio>
#include <iostream>

using namespace AdaptiveCards;

namespace
{
    std::string FromHex(const std::string& hex)
    {
        std::string bytes;
        for (size_t i = 0; i + 1 < hex.size(); i += 2)
        {
            bytes.push_back(static_cast<char>(std::stoi(hex.substr(i, 2), nullptr, 16)));
        }
        return bytes;
    }

    std::string ToHex(const std::string& bytes)
    {
        static const char* digits = "0123456789abcdef";
        std::string hex;
        for (const unsigned char byte : bytes)
        {
            hex.push_back(digits[byte >> 4]);
            hex.push_back(digits[byte & 0xf]);
        }
        return hex;
    }
}

int main()
{
    std::string line;
    while (std::getline(std::cin, line))
    {
        const std::string input = FromHex(line);
        std::string out;
        try
        {
            const DateTimePreparser parser(input);
            out += parser.HasDateTokens() ? "D" : "-";
            for (const auto& token : parser.GetTextTokens())
            {
                out += " " + std::to_string(static_cast<int>(token->GetFormat())) + ":" + ToHex(token->GetText()) + ":" +
                       std::to_string(token->GetYear()) + "/" + std::to_string(token->GetMonth()) + "/" +
                       std::to_string(token->GetDay());
            }
        }
        catch (const std::exception& error)
        {
            out += std::string("EXC ") + error.what();
        }

        unsigned int a = 7, b = 7, c = 7;
        const bool time = DateTimePreparser::TryParseSimpleTime(input, a, b);
        out += " | T" + std::to_string(time) + "," + std::to_string(a) + "," + std::to_string(b);
        a = b = c = 7;
        const bool date = DateTimePreparser::TryParseSimpleDate(input, a, b, c);
        out += " D" + std::to_string(date) + "," + std::to_string(a) + "," + std::to_string(b) + "," + std::to_string(c);
        std::puts(out.c_str());
    }
    return 0;
}
