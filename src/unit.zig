//! Compile CPU tests together, keeping the viewer's font atlas and input
//! interfaces out of the command-line simulator.
test {
    _ = @import("main.zig");
    _ = @import("tests/view_test.zig");
}
