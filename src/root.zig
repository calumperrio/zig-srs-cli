//! By convention, root.zig is the root source file when making a library.
const std = @import("std");

const Date = struct { year: u16, month: u8, day: u8 };

const JsonMeta = struct {
    difficulty: []const u8,
    lastSolved: []const u8,
    recall: []const u8,
};

const Note = struct {
    path: []const u8,
    score: f64,
    difficulty: u8,
    recall: u8,
    last_solved: Date,
};

fn parseDate(s: []const u8) !Date {
    var parts = std.mem.splitSequence(u8, s, "-");
    const y = parts.next() orelse return error.InvalidDateFormat;
    const m = parts.next() orelse return error.InvalidDateFormat;
    const d = parts.next() orelse return error.InvalidDateFormat;
    if (parts.next() != null) return error.InvalidDateFormat;

    const year = try std.fmt.parseInt(u16, y, 10);
    const month = try std.fmt.parseInt(u8, m, 10);
    const day = try std.fmt.parseInt(u8, d, 10);

    if (month < 1 or month > 12) return error.InvalidMonth;
    if (day < 1 or day > 31) return error.InvalidDay;

    return .{ .year = year, .month = month, .day = day };
}

fn isLeapYear(year: u16) bool {
    return (year % 4 == 0 and year % 100 != 0) or (year % 400 == 0);
}

fn dateToDays(date: Date) i64 {
    const year = @as(i64, date.year);
    const month = @as(i64, date.month);
    const day = @as(i64, date.day);

    var days: i64 = 0;

    var y: i64 = 1970;
    while (y < year) : (y += 1) {
        days += if (isLeapYear(@intCast(y))) 366 else 365;
    }

    const month_days = [_]i64{ 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 };
    var m: i64 = 1;
    while (m < month) : (m += 1) {
        days += month_days[@intCast(m - 1)];
        if (m == 2 and isLeapYear(@intCast(year))) days += 1;
    }

    days += day - 1;
    return days;
}

fn getCurrentDateUtc() Date {
    const ts: i64 = @intCast(std.time.timestamp());
    const epoch_day: i64 = @divTrunc(ts, 86400);

    var days = epoch_day;
    var year: u16 = 1970;

    while (true) {
        const year_days: i64 = if (isLeapYear(year)) 366 else 365;
        if (days < year_days) break;
        days -= year_days;
        year += 1;
    }

    const month_days = [_]i64{ 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 };
    var month: u8 = 1;
    var remaining = days;

    while (month <= 12) : (month += 1) {
        var dim = month_days[@intCast(month - 1)];
        if (month == 2 and isLeapYear(year)) dim += 1;
        if (remaining < dim) break;
        remaining -= dim;
    }

    return .{ .year = year, .month = month, .day = @intCast(remaining + 1) };
}

fn daysSince(date: Date) i64 {
    return dateToDays(getCurrentDateUtc()) - dateToDays(date);
}

fn intervalDays(recall_in: i64, difficulty_in: i64) f64 {
    const intervals = [_]f64{ 1, 2, 4, 7, 14, 30 };

    const clamped_i64 = std.math.clamp(recall_in, 0, 5);
    const idx: usize = @intCast(clamped_i64);

    const base = intervals[idx];
    const diff_adj = 1.0 + 0.15 * @as(f64, @floatFromInt(difficulty_in - 3));
    const interval = base / diff_adj;

    return @max(0.5, interval);
}

fn computeScore(difficulty: u8, recall: u8, last_solved: Date) f64 {
    const days = @as(f64, @floatFromInt(daysSince(last_solved)));
    const interval = intervalDays(recall, difficulty);
    return days / interval;
}

fn extractJsonBlock(text: []const u8) ?struct { start: usize, end: usize, json: []const u8 } {
    const start_tag = "```json";
    const fence = "```";

    const start_pos = std.mem.indexOf(u8, text, start_tag) orelse return null;
    const json_start = start_pos + start_tag.len;

    // Skip optional whitespace/newline after ```json
    var i = json_start;
    while (i < text.len and (text[i] == ' ' or text[i] == '\n' or text[i] == '\r' or text[i] == '\t')) : (i += 1) {}

    const end_pos = std.mem.indexOfPos(u8, text, i, fence) orelse return null;
    const json_slice = std.mem.trim(u8, text[i..end_pos], " \n\r\t");

    return .{ .start = start_pos, .end = end_pos + fence.len, .json = json_slice };
}

fn buildUpdatedText(allocator: std.mem.Allocator, original: []const u8, block: anytype, new_json_pretty: []const u8) ![]u8 {
    const prefix = original[0..block.start];
    const suffix = original[block.end..];

    const new_block = try std.fmt.allocPrint(
        allocator,
        "```json\n{s}\n```",
        .{new_json_pretty},
    );

    defer allocator.free(new_block);

    return try std.mem.concat(allocator, u8, &.{ prefix, new_block, suffix });
}

fn findNotes(allocator: std.mem.Allocator, vault_path: []const u8) ![]Note {
    var notes: std.ArrayList(Note) = .{};
    errdefer {
        for (notes.items) |n| allocator.free(n.path);
        notes.deinit(allocator);
    }

    var dir = try std.fs.openDirAbsolute(vault_path, .{ .iterate = true });
    defer dir.close();

    var walker = try dir.walk(allocator);
    defer walker.deinit();

    while (try walker.next()) |entry| {
        if (entry.kind != .file) continue;
        if (!std.mem.endsWith(u8, entry.path, ".md")) continue;

        const content = try dir.readFileAlloc(allocator, entry.path, 10 * 1024 * 1024);
        defer allocator.free(content);

        const block = extractJsonBlock(content) orelse continue;

        // Try to parse the JSON - skip files with invalid metadata
        var parsed = std.json.parseFromSlice(JsonMeta, allocator, block.json, .{}) catch {
            // Skip files that don't have valid metadata JSON
            continue;
        };
        defer parsed.deinit();

        const difficulty = std.fmt.parseInt(u8, parsed.value.difficulty, 10) catch continue;
        const recall = std.fmt.parseInt(u8, parsed.value.recall, 10) catch continue;
        const last_solved = parseDate(parsed.value.lastSolved) catch continue;

        const s = computeScore(difficulty, recall, last_solved);

        const owned_path = try allocator.dupe(u8, entry.path);

        try notes.append(allocator, .{
            .path = owned_path,
            .score = s,
            .difficulty = difficulty,
            .recall = recall,
            .last_solved = last_solved,
        });
    }

    return try notes.toOwnedSlice(allocator);
}

fn noteLessThan(_: void, a: Note, b: Note) bool {
    // Sort descending score
    return a.score > b.score;
}

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    const vault_path = std.posix.getenv("OBSIDIAN_VAULT") orelse {
        std.debug.print("Set OBSIDIAN_VAULT to your vault path\n", .{});
        return;
    };

    const notes = try findNotes(allocator, vault_path);
    defer {
        for (notes) |n| allocator.free(n.path);
        allocator.free(notes);
    }

    std.sort.pdq(Note, notes, {}, noteLessThan);

    const top_n: usize = @min(15, notes.len);
    std.debug.print("\nTop due notes:\n\n", .{});
    var i: usize = 0;
    while (i < top_n) : (i += 1) {
        const n = notes[i];
        std.debug.print(
            "{d:>2}. score={d:.2} recall={d} diff={d} last={d:0>4}-{d:0>2}-{d:0>2}  -> {s}\n",
            .{ i + 1, n.score, n.recall, n.difficulty, n.last_solved.year, n.last_solved.month, n.last_solved.day, n.path },
        );
    }

    // Optional update
    std.debug.print("\nUpdate which number? (enter to skip): ", .{});

    const stdin_file: std.fs.File = .{ .handle = std.posix.STDIN_FILENO };
    var buf: [1024]u8 = undefined;
    var stdin = stdin_file.readerStreaming(&buf);
    const line_opt = try stdin.interface.takeDelimiter('\n');
    if (line_opt == null) return;

    const line = std.mem.trim(u8, line_opt.?, " \r\n\t");
    if (line.len == 0) return;

    const chosen = try std.fmt.parseInt(usize, line, 10);
    if (chosen == 0 or chosen > notes.len) return;

    const selected = notes[chosen - 1];

    std.debug.print("New recall 0-5 (blank = +1): ", .{});
    const line2_opt = try stdin.interface.takeDelimiter('\n');
    if (line2_opt == null) return;

    const line2 = std.mem.trim(u8, line2_opt.?, " \r\n\t");

    var new_recall: u8 = selected.recall;
    if (line2.len == 0) {
        new_recall = @intCast(std.math.clamp(@as(i64, selected.recall) + 1, 0, 5));
    } else {
        new_recall = @intCast(std.math.clamp(try std.fmt.parseInt(i64, line2, 10), 0, 5));
    }

    const today = getCurrentDateUtc();

    // Read original, replace json, write back
    var root = try std.fs.openDirAbsolute(vault_path, .{ .iterate = true });
    defer root.close();

    const original = try root.readFileAlloc(allocator, selected.path, 10 * 1024 * 1024);
    defer allocator.free(original);

    const block = extractJsonBlock(original) orelse return error.JsonBlockNotFound;

    const new_json = try std.fmt.allocPrint(
        allocator,
        "{{\n  \"difficulty\": \"{d}\",\n  \"lastSolved\": \"{d:0>4}-{d:0>2}-{d:0>2}\",\n  \"recall\": \"{d}\"\n}}",
        .{ selected.difficulty, today.year, today.month, today.day, new_recall },
    );
    defer allocator.free(new_json);

    const updated = try buildUpdatedText(allocator, original, block, new_json);
    defer allocator.free(updated);

    try root.writeFile(.{ .sub_path = selected.path, .data = updated });

    std.debug.print("Updated: {s}\n", .{selected.path});
}
