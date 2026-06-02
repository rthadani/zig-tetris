const std = @import("std");
const game = @import("game.zig");

fn expectRotation(expected: [4][2]i8, actual: [4][2]i8) !void {
    for (0..4) |i| {
        try std.testing.expectEqual(expected[i][0], actual[i][0]);
        try std.testing.expectEqual(expected[i][1], actual[i][1]);
    }
}

// ---------------------------------------------------------------------------
// Rotation table tests — all 7 tetrominos, all 4 rotation states
// ---------------------------------------------------------------------------

test "I tetromino rotation table" {
    const t = game.rotationTable(.I);
    try expectRotation(.{ .{ 0, 1 }, .{ 1, 1 }, .{ 2, 1 }, .{ 3, 1 } }, t[0]);
    try expectRotation(.{ .{ 2, 0 }, .{ 2, 1 }, .{ 2, 2 }, .{ 2, 3 } }, t[1]);
    try expectRotation(.{ .{ 0, 2 }, .{ 1, 2 }, .{ 2, 2 }, .{ 3, 2 } }, t[2]);
    try expectRotation(.{ .{ 1, 0 }, .{ 1, 1 }, .{ 1, 2 }, .{ 1, 3 } }, t[3]);
}

test "O tetromino rotation table" {
    const t = game.rotationTable(.O);
    const expected = [4][2]i8{ .{ 1, 0 }, .{ 2, 0 }, .{ 1, 1 }, .{ 2, 1 } };
    for (0..4) |r| try expectRotation(expected, t[r]);
}

test "T tetromino rotation table" {
    const t = game.rotationTable(.T);
    try expectRotation(.{ .{ 0, 1 }, .{ 1, 1 }, .{ 2, 1 }, .{ 1, 0 } }, t[0]);
    try expectRotation(.{ .{ 1, 0 }, .{ 1, 1 }, .{ 1, 2 }, .{ 2, 1 } }, t[1]);
    try expectRotation(.{ .{ 0, 1 }, .{ 1, 1 }, .{ 2, 1 }, .{ 1, 2 } }, t[2]);
    try expectRotation(.{ .{ 1, 0 }, .{ 1, 1 }, .{ 1, 2 }, .{ 0, 1 } }, t[3]);
}

test "S tetromino rotation table" {
    const t = game.rotationTable(.S);
    try expectRotation(.{ .{ 1, 0 }, .{ 2, 0 }, .{ 0, 1 }, .{ 1, 1 } }, t[0]);
    try expectRotation(.{ .{ 1, 0 }, .{ 1, 1 }, .{ 2, 1 }, .{ 2, 2 } }, t[1]);
    try expectRotation(.{ .{ 1, 1 }, .{ 2, 1 }, .{ 0, 2 }, .{ 1, 2 } }, t[2]);
    try expectRotation(.{ .{ 0, 0 }, .{ 0, 1 }, .{ 1, 1 }, .{ 1, 2 } }, t[3]);
}

test "Z tetromino rotation table" {
    const t = game.rotationTable(.Z);
    try expectRotation(.{ .{ 0, 0 }, .{ 1, 0 }, .{ 1, 1 }, .{ 2, 1 } }, t[0]);
    try expectRotation(.{ .{ 2, 0 }, .{ 1, 1 }, .{ 2, 1 }, .{ 1, 2 } }, t[1]);
    try expectRotation(.{ .{ 0, 1 }, .{ 1, 1 }, .{ 1, 2 }, .{ 2, 2 } }, t[2]);
    try expectRotation(.{ .{ 1, 0 }, .{ 0, 1 }, .{ 1, 1 }, .{ 0, 2 } }, t[3]);
}

test "J tetromino rotation table" {
    const t = game.rotationTable(.J);
    try expectRotation(.{ .{ 0, 0 }, .{ 0, 1 }, .{ 1, 1 }, .{ 2, 1 } }, t[0]);
    try expectRotation(.{ .{ 1, 0 }, .{ 2, 0 }, .{ 1, 1 }, .{ 1, 2 } }, t[1]);
    try expectRotation(.{ .{ 0, 1 }, .{ 1, 1 }, .{ 2, 1 }, .{ 2, 2 } }, t[2]);
    try expectRotation(.{ .{ 1, 0 }, .{ 1, 1 }, .{ 0, 2 }, .{ 1, 2 } }, t[3]);
}

test "L tetromino rotation table" {
    const t = game.rotationTable(.L);
    try expectRotation(.{ .{ 2, 0 }, .{ 0, 1 }, .{ 1, 1 }, .{ 2, 1 } }, t[0]);
    try expectRotation(.{ .{ 1, 0 }, .{ 1, 1 }, .{ 1, 2 }, .{ 2, 2 } }, t[1]);
    try expectRotation(.{ .{ 0, 1 }, .{ 1, 1 }, .{ 2, 1 }, .{ 0, 2 } }, t[2]);
    try expectRotation(.{ .{ 0, 0 }, .{ 1, 0 }, .{ 1, 1 }, .{ 1, 2 } }, t[3]);
}

// ---------------------------------------------------------------------------
// Collision detection tests
// ---------------------------------------------------------------------------

test "left wall collision blocks moveLeft" {
    var board = game.Board{};
    // I rot 0 at x=0: cells at cols 0,1,2,3 — moving to x=-1 puts col -1 out of bounds.
    const piece = game.Piece{ .kind = .I, .x = 0, .y = 10, .rotation = 0 };
    const result = game.moveLeft(&board, piece);
    try std.testing.expectEqual(piece.x, result.x);
}

test "right wall collision blocks moveRight" {
    var board = game.Board{};
    // I rot 0 at x=6: cells at cols 6,7,8,9 — moving to x=7 puts col 10 out of bounds.
    const piece = game.Piece{ .kind = .I, .x = 6, .y = 10, .rotation = 0 };
    const result = game.moveRight(&board, piece);
    try std.testing.expectEqual(piece.x, result.x);
}

test "bottom collision blocks softDrop" {
    var board = game.Board{};
    // O rot 0 at y=18: cells at rows 18 and 19 — dropping to y=19 puts row 20 out of bounds.
    const piece = game.Piece{ .kind = .O, .x = 3, .y = 18, .rotation = 0 };
    const result = game.softDrop(&board, piece);
    try std.testing.expectEqual(piece.y, result.y);
}

test "occupied cell blocks softDrop" {
    var board = game.Board{};
    board.setCell(5, 15, true);
    // I rot 2 at x=2, y=12: cells at (2,14),(3,14),(4,14),(5,14) — clear.
    // Dropping to y=13: cells at (2,15),(3,15),(4,15),(5,15) — (5,15) occupied.
    const piece = game.Piece{ .kind = .I, .x = 2, .y = 12, .rotation = 2 };
    const result = game.softDrop(&board, piece);
    try std.testing.expectEqual(piece.y, result.y);
}

test "occupied cell blocks moveRight" {
    var board = game.Board{};
    board.setCell(5, 11, true);
    // I rot 0 at x=0, y=10: cells at (0,11),(1,11),(2,11),(3,11) — moving right to x=1
    // puts (4,11) which is free; but at x=4, moving to x=5 puts (5,11) occupied.
    const piece = game.Piece{ .kind = .I, .x = 4, .y = 10, .rotation = 0 };
    const result = game.moveRight(&board, piece);
    try std.testing.expectEqual(piece.x, result.x);
}

// ---------------------------------------------------------------------------
// Line-clear scoring tests
// ---------------------------------------------------------------------------

test "score for 1 line cleared" {
    try std.testing.expectEqual(@as(u32, 100), game.calcScore(1, 0));
    try std.testing.expectEqual(@as(u32, 200), game.calcScore(1, 1));
}

test "score for 2 lines cleared" {
    try std.testing.expectEqual(@as(u32, 300), game.calcScore(2, 0));
    try std.testing.expectEqual(@as(u32, 600), game.calcScore(2, 1));
}

test "score for 3 lines cleared" {
    try std.testing.expectEqual(@as(u32, 500), game.calcScore(3, 0));
    try std.testing.expectEqual(@as(u32, 1000), game.calcScore(3, 1));
}

test "score for 4 lines cleared" {
    try std.testing.expectEqual(@as(u32, 800), game.calcScore(4, 0));
    try std.testing.expectEqual(@as(u32, 1600), game.calcScore(4, 1));
}

// ---------------------------------------------------------------------------
// Level progression tests
// ---------------------------------------------------------------------------

test "level progression after 10 lines" {
    try std.testing.expectEqual(@as(u32, 0), game.calcLevel(9));
    try std.testing.expectEqual(@as(u32, 1), game.calcLevel(10));
}

test "level progression after 20 lines" {
    try std.testing.expectEqual(@as(u32, 1), game.calcLevel(19));
    try std.testing.expectEqual(@as(u32, 2), game.calcLevel(20));
}

test "level progression after 30 lines" {
    try std.testing.expectEqual(@as(u32, 2), game.calcLevel(29));
    try std.testing.expectEqual(@as(u32, 3), game.calcLevel(30));
}
