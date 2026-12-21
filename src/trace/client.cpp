// The Tracy client for the Godot host library (build.zig, -Dtracy=true).
// platform.hpp comes first so Tracy uses its allocator (see there).
#include "platform.hpp"
#include "tracy/TracyClient.cpp"
