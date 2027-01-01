#pragma once

// Five low bits of a person ID address a seat. Bit 31 is reserved in
// signed arrival, shelter and casualty masks.
inline constexpr int GARRISON_CAPACITY = 27;
static_assert(GARRISON_CAPACITY <= 31);
