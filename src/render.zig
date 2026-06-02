//! # Terminal Rendering: ANSI Escape Codes and POSIX Raw-Mode I/O
//!
//! ## ANSI / VT100 CSI (Control Sequence Introducer) sequences
//!
//! Every ANSI escape sequence starts with the two-byte prefix ESC '[' — called
//! the Control Sequence Introducer (CSI).  ESC is byte 0x1B (written \x1b in
//! Zig string literals).  The bytes that follow select a specific terminal action:
//!
//!   ESC[2J        erase the entire display (parameter '2'; '0'=cursor→end,
//!                 '1'=start→cursor)
//!   ESC[H         move cursor to row 1, column 1 (omitting parameters defaults
//!                 to 1;1 — the top-left corner)
//!   ESC[{r};{c}H  position cursor at row r, column c (both 1-indexed)
//!
//! Modern terminal emulators (iTerm2, Terminal.app, gnome-terminal, kitty, …)
//! all honour these sequences — no ncurses required.  A handful of write()
//! calls to stdout is enough to drive a complete TUI.
//!
//! ## POSIX raw-mode I/O (tcgetattr / tcsetattr)
//!
//! The kernel's default "cooked" terminal mode accumulates typed characters
//! into a line buffer and only delivers them to the application after Enter is
//! pressed (canonical mode, ICANON).  It also echoes every character back to
//! the screen (ECHO) and generates Unix signals on Ctrl-C/Ctrl-Z (ISIG).  None
//! of those behaviours are useful for a game.
//!
//! The POSIX `termios` API lets us reconfigure the terminal driver at runtime:
//!
//!   1. tcgetattr(fd, &saved)   — snapshot the current settings into a
//!                               `struct termios` for later restoration
//!   2. Clear flags in c_lflag:
//!        ICANON  disable line-buffering; deliver bytes one at a time
//!        ECHO    stop printing typed characters back to the screen
//!        ISIG    suppress Ctrl-C (SIGINT) and Ctrl-Z (SIGTSTP)
//!   3. Set c_cc control bytes:
//!        c_cc[VMIN]  = 1   block read() until at least 1 byte arrives
//!        c_cc[VTIME] = 0   no read timeout (wait indefinitely)
//!   4. tcsetattr(fd, TCSAFLUSH, &raw) — apply, discarding any pending input
//!
//! On exit, call tcsetattr again with the *original* snapshot to restore the
//! shell's line-editing mode.  Always save the snapshot *before* modifying the
//! struct — never reconstruct the original state from the current state, because
//! a crash between calls would leave the terminal in an unknown configuration.

const std = @import("std");
const game = @import("game.zig");

// @cImport / @cInclude invoke Zig's translate-c mechanism to parse C headers
// at compile time and expose their types, constants, and function prototypes as
// Zig identifiers under the `c` namespace.  The project links libc (see
// build.zig), so the runtime symbols are always available on macOS.
const c = @cImport({
    @cInclude("termios.h"); // struct termios, tcgetattr, tcsetattr, ICANON, …
    @cInclude("unistd.h"); // STDIN_FILENO (= 0), STDOUT_FILENO (= 1)
});

// ---------------------------------------------------------------------------
// Raw-mode management
// ---------------------------------------------------------------------------

// Module-level storage for the original terminal state.  One terminal per
// process: global mutable state is appropriate here.  Zig zero-initialises
// all globals, so `original_termios` starts as an all-zero struct — harmless
// if disableRawMode is called before enableRawMode.
var original_termios: c.struct_termios = std.mem.zeroes(c.struct_termios);

/// Switch stdin into raw (non-canonical, no-echo) mode.
///
/// **Zig error unions**: the return type `!void` is shorthand for
/// `anyerror!void`.  `anyerror` is Zig's open error set — it can hold any
/// error value without naming them upfront.  The `!` syntax means "this
/// function either succeeds (returns void) or fails (returns an error)".
/// Callers use `try enableRawMode()` to propagate errors automatically, or
/// `catch` to handle them inline.
///
/// **defer for cleanup**: the canonical pattern is:
///
///   try enableRawMode();
///   defer disableRawMode();   ← runs when the enclosing scope exits,
///                                even if an error is returned later
///
/// This guarantees the terminal is restored regardless of how the function
/// exits — normal return, early return, or panicking error.
pub fn enableRawMode() !void {
    // tcgetattr snapshots the terminal driver's current configuration.
    // We pass a pointer to our global so we can restore it exactly later.
    if (c.tcgetattr(c.STDIN_FILENO, &original_termios) != 0)
        return error.TcgetattrFailed;

    var raw = original_termios; // copy — we modify the copy, not the original

    // Clear three flags that define "cooked" mode.
    // The bitwise-NOT (~) of the OR'd mask produces a word with those bits
    // cleared and all others set; ANDing with c_lflag zeros exactly those bits.
    raw.c_lflag &= ~@as(c.tcflag_t, c.ICANON | c.ECHO | c.ISIG);

    // VMIN=1 / VTIME=0: block read() until exactly one byte arrives, with no
    // timeout.  This is the simplest raw-mode configuration and suits a
    // turn-based game loop where we want to block waiting for the next key.
    raw.c_cc[c.VMIN] = 1;
    raw.c_cc[c.VTIME] = 0;

    // TCSAFLUSH: apply after all pending output has been written, then discard
    // any input bytes that arrived before we switched modes (avoids phantom
    // keypresses at game start).
    if (c.tcsetattr(c.STDIN_FILENO, c.TCSAFLUSH, &raw) != 0)
        return error.TcsetattrFailed;
}

/// Restore the terminal to the state captured by enableRawMode().
///
/// Returns nothing — a best-effort restore on shutdown is preferable to
/// an error that obscures the real failure.  The function is intentionally
/// infallible so callers can use it freely in `defer` chains.
pub fn disableRawMode() void {
    _ = c.tcsetattr(c.STDIN_FILENO, c.TCSAFLUSH, &original_termios);
}

// ---------------------------------------------------------------------------
// Screen helpers
// ---------------------------------------------------------------------------

/// Erase the entire display and home the cursor.
///
/// ESC[2J erases all cells; ESC[H moves the cursor to row 1, column 1.
/// Sending both atomically in a single write prevents a visible flicker
/// between the erase and the redraw.
pub fn clearScreen(writer: anytype) !void {
    try writer.writeAll("\x1b[2J\x1b[H");
}

// ---------------------------------------------------------------------------
// Board rendering
// ---------------------------------------------------------------------------

// Each board cell is rendered as two characters so it appears square in a
// typical monospace font (characters are roughly twice as tall as they are wide).
const CELL_FILLED = "[]";
const CELL_EMPTY = "  ";

/// Draw the 10×20 Tetris board at the cursor's current position.
///
/// The board is framed with `+` corners, `-` top/bottom edges, and `|` side
/// walls.  Each occupied cell (isSet in the StaticBitSet) is drawn as `[]`;
/// empty cells as two spaces.
///
/// Occupancy is read via the StaticBitSet API introduced in game.zig:
///
///   board.cells.isSet(row * BOARD_COLS + col)
///
/// The flat index `row * BOARD_COLS + col` converts 2-D logical coordinates
/// into the 1-D bit position inside the packed bitset.
///
/// Example output (partial):
///   +--------------------+
///   |                    |
///   |        [][]        |
///   +--------------------+
pub fn drawBoard(writer: anytype, board: *const game.Board) !void {
    // Comptime string concatenation: `++` on string literals runs entirely at
    // compile time, producing a single flat []const u8 constant with no runtime
    // allocation.
    const border = "+" ++ "-" ** (game.BOARD_COLS * 2) ++ "+";

    try writer.writeAll(border ++ "\r\n");

    for (0..game.BOARD_ROWS) |row| {
        try writer.writeByte('|');
        for (0..game.BOARD_COLS) |col| {
            // Row-major flat index: same formula used in game.zig's Board methods.
            const bit_idx = row * game.BOARD_COLS + col;
            const occupied = board.cells.isSet(bit_idx);
            try writer.writeAll(if (occupied) CELL_FILLED else CELL_EMPTY);
        }
        try writer.writeAll("|\r\n");
    }

    try writer.writeAll(border ++ "\r\n");
}

/// Draw the active falling piece overlaid on the board using absolute cursor
/// positioning. Called after drawBoard so the four cells appear on top of the
/// already-rendered grid without disturbing locked cells.
///
/// Layout coordinates (1-indexed, matching ANSI ESC[r;cH):
///   row  1            top border  (+----…----+)
///   rows 2..21        board cells (one per board row)
///   col  1            left border '|'
///   cols 2,4,6,…      cells (each 2 chars wide)
pub fn drawPiece(writer: anytype, piece: game.Piece) !void {
    for (piece.cells()) |cell| {
        const col = cell[0];
        const row = cell[1];
        if (col < 0 or col >= @as(i32, game.BOARD_COLS) or
            row < 0 or row >= @as(i32, game.BOARD_ROWS)) continue;
        const term_row: usize = 2 + @as(usize, @intCast(row));
        const term_col: usize = 2 + @as(usize, @intCast(col)) * 2;
        try writer.print("\x1b[{d};{d}H{s}", .{ term_row, term_col, CELL_FILLED });
    }
}

// ---------------------------------------------------------------------------
// Sidebar rendering
// ---------------------------------------------------------------------------

/// Draw the sidebar to the right of the board using absolute cursor positioning.
///
/// ESC[{row};{col}H moves the cursor to 1-indexed (row, col) without erasing
/// any existing content, so the board drawn by drawBoard stays intact while
/// we render the sidebar independently.  The sidebar starts two columns to the
/// right of the board's closing '|' border.
///
/// Sections rendered:
///   - NEXT: 4×4 piece preview derived from the rotation table
///   - SCORE / LEVEL / LINES: right-justified numeric labels
///   - CONTROLS: keybinding reference box
pub fn drawSidebar(
    writer: anytype,
    next: game.Piece,
    score: u32,
    level: u32,
    lines: u32,
) !void {
    // Column index (1-based) where the sidebar starts.
    // Layout: 1 '|' + BOARD_COLS*2 data cols + 1 '|' + 1 gap = BOARD_COLS*2 + 3
    const sc: usize = game.BOARD_COLS * 2 + 4;

    // ── NEXT PIECE preview ──────────────────────────────────────────────────
    // Use rotationTable directly (not Piece.cells) so we get piece-relative
    // offsets in 0–3 range rather than board-absolute coordinates.
    try writer.print("\x1b[1;{d}HNEXT:", .{sc});

    const rot = game.rotationTable(next.kind)[next.rotation];
    for (0..4) |pr| { // preview row
        try writer.print("\x1b[{d};{d}H", .{ 2 + pr, sc });
        for (0..4) |pc| { // preview col
            var hit = false;
            for (rot) |off| {
                // off[0] = col offset, off[1] = row offset (both i8)
                if (off[0] == @as(i8, @intCast(pc)) and
                    off[1] == @as(i8, @intCast(pr)))
                    hit = true;
            }
            try writer.writeAll(if (hit) CELL_FILLED else CELL_EMPTY);
        }
    }

    // ── SCORE / LEVEL / LINES ───────────────────────────────────────────────
    // {d:>6} is Zig's format specifier: decimal, right-aligned in a 6-char field.
    try writer.print("\x1b[7;{d}HSCORE", .{sc});
    try writer.print("\x1b[8;{d}H{d:>6}", .{ sc, score });
    try writer.print("\x1b[10;{d}HLEVEL", .{sc});
    try writer.print("\x1b[11;{d}H{d:>6}", .{ sc, level });
    try writer.print("\x1b[13;{d}HLINES", .{sc});
    try writer.print("\x1b[14;{d}H{d:>6}", .{ sc, lines });

    // ── CONTROLS reference box ───────────────────────────────────────────────
    try writer.print("\x1b[16;{d}H+--------+", .{sc});
    try writer.print("\x1b[17;{d}H|CONTROLS|", .{sc});
    try writer.print("\x1b[18;{d}H+--------+", .{sc});
    try writer.print("\x1b[19;{d}H A/D move", .{sc});
    try writer.print("\x1b[20;{d}H W  rot  ", .{sc});
    try writer.print("\x1b[21;{d}H S  soft ", .{sc});
    try writer.print("\x1b[22;{d}H SPC hard", .{sc});
    try writer.print("\x1b[23;{d}H Q  quit ", .{sc});
}

// ---------------------------------------------------------------------------
// Input handling
// ---------------------------------------------------------------------------

/// All inputs the game loop recognises.
///
/// **Zig tagged unions** (`union(enum)`) pair an enum discriminant with a
/// per-variant payload.  Here only `.other` carries data (the raw byte); the
/// rest are zero-size pure tags.  Every `switch (input)` must cover all
/// variants — omitting one is a compile error, giving us a type-level
/// checklist whenever we add a new key.
///
/// The `anyerror` in `readKey`'s return type is Zig's *open* error set: it
/// can hold any error value at runtime without requiring the caller to name
/// every possible I/O failure upfront.  Use it at API boundaries where the
/// exact error set is determined by the concrete `reader` type passed in.
pub const Input = union(enum) {
    up,
    down,
    left,
    right,
    space,
    quit,
    /// A byte the game loop does not handle specially; carries the raw value.
    other: u8,
};

/// Read one keypress from `stdin` and classify it as an `Input` value.
///
/// **Arrow key escape sequences**: terminal emulators encode arrow keys as
/// three-byte sequences — ESC (0x1B), '[', then 'A'/'B'/'C'/'D'.  In raw mode
/// bytes arrive one at a time, so when we see ESC we speculatively read two
/// more bytes.  If they don't form a valid CSI sequence (or the reads fail),
/// we fall back to `.other`.
///
/// **Error unions in practice**: `stdin.read(&buf)` returns `!usize` — either
/// a byte count or an error.  `try` propagates the error to the caller; `catch`
/// handles it inline.  Using `catch break :blk fallback` lets us exit a labeled
/// block with a default value when the inner read fails, without propagating.
pub fn readKey() !Input {
    var buf: [1]u8 = undefined;
    const n = std.posix.read(c.STDIN_FILENO, &buf) catch 0;
    if (n == 0) return .{ .other = 0 };

    return switch (buf[0]) {
        'w', 'W' => .up,
        's', 'S' => .down,
        'a', 'A' => .left,
        'd', 'D' => .right,
        ' ' => .space,
        'q', 'Q', 3 => .quit, // 'q', 'Q', or Ctrl-C (ASCII 3 = ETX)

        // ESC: try to consume the two-byte '[X' suffix for arrow keys.
        '\x1b' => blk: {
            var bracket: [1]u8 = undefined;
            const r1 = std.posix.read(c.STDIN_FILENO, &bracket) catch break :blk Input{ .other = '\x1b' };
            if (r1 == 0 or bracket[0] != '[') break :blk Input{ .other = '\x1b' };

            var action: [1]u8 = undefined;
            const r2 = std.posix.read(c.STDIN_FILENO, &action) catch break :blk Input{ .other = '\x1b' };
            if (r2 == 0) break :blk Input{ .other = '\x1b' };

            // switch exhaustiveness: the `else` arm covers any unrecognised
            // suffix byte so we never silently drop input.
            break :blk switch (action[0]) {
                'A' => Input.up,
                'B' => Input.down,
                'C' => Input.right,
                'D' => Input.left,
                else => Input{ .other = action[0] },
            };
        },

        else => .{ .other = buf[0] },
    };
}
