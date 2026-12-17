// DIAGNOSTIC ONLY (not for upstream). Times DateTimePreparser over the differential corpus.
#include "pch.h"
#include "DateTimePreparser.h"

#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <iostream>
#include <vector>

using namespace AdaptiveCards;

static std::string FromHex(const std::string& hex)
{
    std::string bytes;
    for (size_t i = 0; i + 1 < hex.size(); i += 2)
    {
        bytes.push_back(static_cast<char>(std::stoi(hex.substr(i, 2), nullptr, 16)));
    }
    return bytes;
}

int main(int argc, char** argv)
{
    const int passes = argc > 1 ? std::atoi(argv[1]) : 20;
    std::vector<std::string> inputs;
    std::string line;
    while (std::getline(std::cin, line))
    {
        inputs.push_back(FromHex(line));
    }
    unsigned long long checksum = 0;
    std::vector<double> runs;
    for (int pass = 0; pass < passes + 3; ++pass)
    {
        const auto start = std::chrono::steady_clock::now();
        for (const auto& input : inputs)
        {
            try
            {
                const DateTimePreparser parser(input);
                for (const auto& token : parser.GetTextTokens())
                {
                    checksum = checksum * 31 + token->GetText().size() + static_cast<unsigned>(token->GetFormat()) + token->GetDay();
                }
            }
            catch (const std::exception&)
            {
                checksum += 1;
            }
        }
        const double ns = std::chrono::duration<double, std::nano>(std::chrono::steady_clock::now() - start).count();
        if (pass >= 3)
        {
            runs.push_back(ns / inputs.size());
        }
    }
    std::sort(runs.begin(), runs.end());
    std::printf("inputs=%zu passes=%d median_ns_per_input=%.1f min_ns_per_input=%.1f checksum=%llu\n",
                inputs.size(), passes, runs[runs.size() / 2], runs.front(), checksum);
    return 0;
}
