const std = @import("std");
const zig_obsidian_script = @import("zig_obsidian_script");

pub fn main() !void {
    // Prints to stderr, ignoring potential errors.
    try zig_obsidian_script.main();
}
