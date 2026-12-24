//! Compile CPU tests together, keeping the viewer's font atlas and input
//! interfaces out of the command-line simulator.
test {
    _ = @import("main.zig");
    _ = @import("tests/view_test.zig");
    _ = @import("integration/input_diff_test.zig");
    _ = @import("integration/ui_diff_test.zig");
    _ = @import("integration/ui_fit_test.zig");
    _ = @import("integration/paritydiff/test.zig");
    _ = @import("game/advisers/speech.zig");
    _ = @import("game/advisers/conversations.zig");
    _ = @import("game/openings/showcase_animals.zig");
}
