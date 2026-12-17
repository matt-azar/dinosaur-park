//! The coastal research station. Search each ruin once during a run.
//! Notes also live in the journal, so they last beyond a successful rescue.
const std = @import("std");
const park = @import("park");
const Sim = @import("simulation.zig").Simulation;
const text = @import("survival_notes.zig");
pub const Note = text.Note;
pub const note_count = text.stories.len;

pub fn note(index: u32) Note {
    if (index >= note_count) return .{ .title = "Weathered note", .text = "The writing has faded." };
    return text.stories[index];
}
