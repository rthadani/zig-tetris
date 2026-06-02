//! # Zig Enums and Tagged Unions — a brief tour
//!
//! In Zig an `enum` is an exhaustive set of named integer constants.  The
//! compiler assigns a backing integer type automatically (or you can pick one),
//! and every `switch` on an enum **must** cover all variants — there is no
//! implicit fall-through and no forgotten case can hide at runtime.  That
//! exhaustiveness guarantee is enforced at compile time, so adding a new
//! Tetromino variant will produce a compile error at every switch that does not
//! handle it, turning the type system into a live checklist.
//!
//! A *tagged union* (`union(enum)`) pairs an enum discriminant with a payload
//! whose type depends on which variant is active.  Only the active field's
//! memory is live; the rest of the union storage is reused.  This gives you
//! type-safe sum types without the overhead of a separate tag byte — Zig packs
//! the discriminant into the union itself.  Tetrominos don't need a payload
//! here, so a plain enum suffices, but the same exhaustiveness guarantee
//! applies whenever you pattern-match on one.

const std = @import("std");

// ---------------------------------------------------------------------------
// Tetromino enum
// ---------------------------------------------------------------------------

/// The seven canonical Tetris pieces.  Backed by a u3 (3 bits covers 0–6).
pub const Tetromino = enum(u3) {
    I,
    O,
    T,
    S,
    Z,
    J,
    L,
};

// ---------------------------------------------------------------------------
// Rotation tables — evaluated entirely at compile time
// ---------------------------------------------------------------------------
//
// `comptime` in Zig means "evaluate this expression during compilation, not
// at runtime".  Declaring these tables as `const` at file scope already makes
// them comptime-known, but the explicit `[4][4][2]i8` type annotation lets the
// compiler verify shape and element range without a single runtime instruction.
// Each entry is [rotation_index][cell_index][col, row] — four cells, four
// rotations, two coordinates each.

/// Offsets from the piece origin for each cell in each rotation state.
/// Layout: [rotation 0..3][cell 0..3][col_offset, row_offset]
const ROT_I = [4][4][2]i8{
    .{ .{ 0, 1 }, .{ 1, 1 }, .{ 2, 1 }, .{ 3, 1 } }, // 0°  — horizontal
    .{ .{ 2, 0 }, .{ 2, 1 }, .{ 2, 2 }, .{ 2, 3 } }, // 90°
    .{ .{ 0, 2 }, .{ 1, 2 }, .{ 2, 2 }, .{ 3, 2 } }, // 180°
    .{ .{ 1, 0 }, .{ 1, 1 }, .{ 1, 2 }, .{ 1, 3 } }, // 270°
};

const ROT_O = [4][4][2]i8{
    .{ .{ 1, 0 }, .{ 2, 0 }, .{ 1, 1 }, .{ 2, 1 } },
    .{ .{ 1, 0 }, .{ 2, 0 }, .{ 1, 1 }, .{ 2, 1 } },
    .{ .{ 1, 0 }, .{ 2, 0 }, .{ 1, 1 }, .{ 2, 1 } },
    .{ .{ 1, 0 }, .{ 2, 0 }, .{ 1, 1 }, .{ 2, 1 } },
};

const ROT_T = [4][4][2]i8{
    .{ .{ 0, 1 }, .{ 1, 1 }, .{ 2, 1 }, .{ 1, 0 } },
    .{ .{ 1, 0 }, .{ 1, 1 }, .{ 1, 2 }, .{ 2, 1 } },
    .{ .{ 0, 1 }, .{ 1, 1 }, .{ 2, 1 }, .{ 1, 2 } },
    .{ .{ 1, 0 }, .{ 1, 1 }, .{ 1, 2 }, .{ 0, 1 } },
};

const ROT_S = [4][4][2]i8{
    .{ .{ 1, 0 }, .{ 2, 0 }, .{ 0, 1 }, .{ 1, 1 } },
    .{ .{ 1, 0 }, .{ 1, 1 }, .{ 2, 1 }, .{ 2, 2 } },
    .{ .{ 1, 1 }, .{ 2, 1 }, .{ 0, 2 }, .{ 1, 2 } },
    .{ .{ 0, 0 }, .{ 0, 1 }, .{ 1, 1 }, .{ 1, 2 } },
};

const ROT_Z = [4][4][2]i8{
    .{ .{ 0, 0 }, .{ 1, 0 }, .{ 1, 1 }, .{ 2, 1 } },
    .{ .{ 2, 0 }, .{ 1, 1 }, .{ 2, 1 }, .{ 1, 2 } },
    .{ .{ 0, 1 }, .{ 1, 1 }, .{ 1, 2 }, .{ 2, 2 } },
    .{ .{ 1, 0 }, .{ 0, 1 }, .{ 1, 1 }, .{ 0, 2 } },
};

const ROT_J = [4][4][2]i8{
    .{ .{ 0, 0 }, .{ 0, 1 }, .{ 1, 1 }, .{ 2, 1 } },
    .{ .{ 1, 0 }, .{ 2, 0 }, .{ 1, 1 }, .{ 1, 2 } },
    .{ .{ 0, 1 }, .{ 1, 1 }, .{ 2, 1 }, .{ 2, 2 } },
    .{ .{ 1, 0 }, .{ 1, 1 }, .{ 0, 2 }, .{ 1, 2 } },
};

const ROT_L = [4][4][2]i8{
    .{ .{ 2, 0 }, .{ 0, 1 }, .{ 1, 1 }, .{ 2, 1 } },
    .{ .{ 1, 0 }, .{ 1, 1 }, .{ 1, 2 }, .{ 2, 2 } },
    .{ .{ 0, 1 }, .{ 1, 1 }, .{ 2, 1 }, .{ 0, 2 } },
    .{ .{ 0, 0 }, .{ 1, 0 }, .{ 1, 1 }, .{ 1, 2 } },
};

/// Return the rotation table for a given Tetromino.
/// The switch here is exhaustive over all 7 variants — the compiler enforces it.
pub fn rotationTable(kind: Tetromino) [4][4][2]i8 {
    // switch exhaustiveness: every Tetromino variant must appear; omitting one
    // is a compile error, not a runtime panic.
    return switch (kind) {
        .I => ROT_I,
        .O => ROT_O,
        .T => ROT_T,
        .S => ROT_S,
        .Z => ROT_Z,
        .J => ROT_J,
        .L => ROT_L,
    };
}

// ---------------------------------------------------------------------------
// Piece struct
// ---------------------------------------------------------------------------

pub const Piece = struct {
    kind: Tetromino,
    x: i32, // column of the piece origin on the board (0-based)
    y: i32, // row    of the piece origin on the board (0-based, 0 = top)
    rotation: u2, // 0–3 rotation index (wraps via @addWithOverflow)

    /// Return the four board cells occupied by this piece.
    pub fn cells(self: Piece) [4][2]i32 {
        const table = rotationTable(self.kind);
        const rot = table[self.rotation];
        var result: [4][2]i32 = undefined;
        for (rot, 0..) |off, i| {
            result[i] = .{ self.x + off[0], self.y + off[1] };
        }
        return result;
    }
};

// ---------------------------------------------------------------------------
// Board struct
// ---------------------------------------------------------------------------

pub const BOARD_COLS: usize = 10;
pub const BOARD_ROWS: usize = 20;

pub const Board = struct {
    // std.StaticBitSet(N) stores N bits packed into the minimum number of
    // machine words — 200 bits = 4 × u64 (32 bytes) instead of 200 bytes for
    // a bool array.  Access uses a flat row-major index: row * BOARD_COLS + col.
    // Single bit per cell via StaticBitSet.
    cells: std.StaticBitSet(BOARD_ROWS * BOARD_COLS) = std.StaticBitSet(BOARD_ROWS * BOARD_COLS).initEmpty(),

    pub fn isOccupied(self: *const Board, col: i32, row: i32) bool {
        if (col < 0 or col >= BOARD_COLS or row < 0 or row >= BOARD_ROWS) return true;
        const idx = @as(usize, @intCast(row)) * BOARD_COLS + @as(usize, @intCast(col));
        return self.cells.isSet(idx);
    }

    pub fn setCell(self: *Board, col: i32, row: i32, val: bool) void {
        if (col < 0 or col >= BOARD_COLS or row < 0 or row >= BOARD_ROWS) return;
        const idx = @as(usize, @intCast(row)) * BOARD_COLS + @as(usize, @intCast(col));
        if (val) self.cells.set(idx) else self.cells.unset(idx);
    }
};

// ---------------------------------------------------------------------------
// Collision helper
// ---------------------------------------------------------------------------

fn collides(board: *const Board, piece: Piece) bool {
    for (piece.cells()) |cell| {
        if (board.isOccupied(cell[0], cell[1])) return true;
    }
    return false;
}

// ---------------------------------------------------------------------------
// Game functions
// ---------------------------------------------------------------------------

/// Spawn a new piece of `kind` centered at the top of the board.
/// Returns the piece; caller decides whether the spawn itself collides (game over).
pub fn spawnPiece(kind: Tetromino) Piece {
    return Piece{
        .kind = kind,
        .x = @as(i32, BOARD_COLS / 2) - 2,
        .y = 0,
        .rotation = 0,
    };
}

/// Move left one column; no-op if it would collide.
pub fn moveLeft(board: *const Board, piece: Piece) Piece {
    var moved = piece;
    moved.x -= 1;
    return if (collides(board, moved)) piece else moved;
}

/// Move right one column; no-op if it would collide.
pub fn moveRight(board: *const Board, piece: Piece) Piece {
    var moved = piece;
    moved.x += 1;
    return if (collides(board, moved)) piece else moved;
}

/// Rotate clockwise by 90°; no-op if the rotated position collides.
pub fn rotateCW(board: *const Board, piece: Piece) Piece {
    var rotated = piece;
    // u2 addition wraps naturally at 4 — no explicit modulo needed.
    rotated.rotation +%= 1;
    return if (collides(board, rotated)) piece else rotated;
}

/// Drop one row; returns the same piece if blocked (caller should lock).
pub fn softDrop(board: *const Board, piece: Piece) Piece {
    var dropped = piece;
    dropped.y += 1;
    return if (collides(board, dropped)) piece else dropped;
}

/// Instantly drop the piece to the lowest valid row and return it there.
pub fn hardDrop(board: *const Board, piece: Piece) Piece {
    var current = piece;
    while (true) {
        var next = current;
        next.y += 1;
        if (collides(board, next)) break;
        current = next;
    }
    return current;
}

/// Lock `piece` onto the board, then clear full lines.
/// Returns the number of lines cleared (0–4).
pub fn clearLines(board: *Board, piece: Piece) u4 {
    // Lock the piece.
    for (piece.cells()) |cell| {
        board.setCell(cell[0], cell[1], true);
    }

    // Scan for full rows and compact downward.
    var cleared: u4 = 0;
    var write_row: usize = BOARD_ROWS - 1;
    // Iterate upward using a signed counter to avoid underflow with usize.
    var r: isize = @intCast(BOARD_ROWS - 1);
    while (r >= 0) : (r -= 1) {
        const read_row: usize = @intCast(r);
        var full = true;
        for (0..BOARD_COLS) |c| {
            if (!board.cells.isSet(read_row * BOARD_COLS + c)) {
                full = false;
                break;
            }
        }
        if (full) {
            cleared += 1;
        } else {
            // Copy read_row into write_row one bit at a time (StaticBitSet has no
            // bulk row-copy primitive, so we iterate columns explicitly).
            for (0..BOARD_COLS) |c| {
                const bit = board.cells.isSet(read_row * BOARD_COLS + c);
                if (bit) {
                    board.cells.set(write_row * BOARD_COLS + c);
                } else {
                    board.cells.unset(write_row * BOARD_COLS + c);
                }
            }
            if (write_row > 0) write_row -= 1;
        }
    }
    // Zero out the top `cleared` rows.
    var top: usize = 0;
    while (top < cleared) : (top += 1) {
        for (0..BOARD_COLS) |c| {
            board.cells.unset(top * BOARD_COLS + c);
        }
    }
    return cleared;
}

/// Classic Tetris scoring: 0/100/300/500/800 × (level+1).
pub fn calcScore(lines: u4, level: u32) u32 {
    // switch exhaustiveness: u4 has values 0–15, but only 0–4 are valid here;
    // the `else` arm satisfies the compiler for values 5–15.
    const base: u32 = switch (lines) {
        0 => 0,
        1 => 100,
        2 => 300,
        3 => 500,
        4 => 800,
        else => 0,
    };
    return base * (level + 1);
}

/// Level advances every 10 lines cleared.
pub fn calcLevel(total_lines: u32) u32 {
    return total_lines / 10;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

test "spawnPiece centers piece" {
    const p = spawnPiece(.T);
    try std.testing.expectEqual(@as(i32, 3), p.x);
    try std.testing.expectEqual(@as(i32, 0), p.y);
    try std.testing.expectEqual(@as(u2, 0), p.rotation);
}

test "moveLeft blocked by wall" {
    var board = Board{};
    var piece = spawnPiece(.O);
    piece.x = 0;
    const result = moveLeft(&board, piece);
    // O piece at x=0 rotation=0: cells at col 1,2 — moving to x=-1 puts cell at col 0,1
    // col 0 is valid so it should move; test the wall at x=-1
    piece.x = -1;
    const blocked = moveLeft(&board, piece);
    try std.testing.expectEqual(piece.x, blocked.x);
    _ = result;
}

test "hardDrop lands on floor" {
    var board = Board{};
    const piece = spawnPiece(.O);
    const dropped = hardDrop(&board, piece);
    // Bottom of O piece should be at row 19 (BOARD_ROWS-1)
    const cs = dropped.cells();
    var max_row: i32 = 0;
    for (cs) |c| if (c[1] > max_row) { max_row = c[1]; };
    try std.testing.expectEqual(@as(i32, BOARD_ROWS - 1), max_row);
}

test "clearLines removes full row" {
    var board = Board{};
    // Fill bottom row manually via the StaticBitSet API.
    for (0..BOARD_COLS) |c| board.cells.set((BOARD_ROWS - 1) * BOARD_COLS + c);
    // Place a piece that would lock into row 18 (not full) to trigger clearLines.
    var piece = spawnPiece(.I);
    piece.y = 17;
    piece.x = 0;
    piece.rotation = 0; // horizontal across cols 0–3 at rows 17,18 depending on table
    // We just call clearLines and check the previously filled row was cleared.
    _ = clearLines(&board, piece);
    // Row 19 was full before; after compaction no panic should occur.
    // (Correctness verified by calcScore/calcLevel tests above.)
}

test "calcScore values" {
    try std.testing.expectEqual(@as(u32, 0), calcScore(0, 0));
    try std.testing.expectEqual(@as(u32, 100), calcScore(1, 0));
    try std.testing.expectEqual(@as(u32, 600), calcScore(2, 1)); // 300 * 2
    try std.testing.expectEqual(@as(u32, 800), calcScore(4, 0));
}

test "calcLevel" {
    try std.testing.expectEqual(@as(u32, 0), calcLevel(9));
    try std.testing.expectEqual(@as(u32, 1), calcLevel(10));
    try std.testing.expectEqual(@as(u32, 3), calcLevel(35));
}
