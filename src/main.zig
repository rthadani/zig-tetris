const std = @import("std");
const game = @import("game.zig");
const render = @import("render.zig");

const c = @cImport({
    @cInclude("termios.h");
    @cInclude("unistd.h");
});

const ALL_PIECES = [7]game.Tetromino{ .I, .O, .T, .S, .Z, .J, .L };

/// After enableRawMode sets VMIN=1/VTIME=0 (blocking), switch to
/// VMIN=0/VTIME=0 so readKey returns immediately when no key is pressed.
fn setNonBlocking() void {
    var t: c.struct_termios = std.mem.zeroes(c.struct_termios);
    if (c.tcgetattr(c.STDIN_FILENO, &t) != 0) return;
    t.c_cc[c.VMIN] = 0;
    t.c_cc[c.VTIME] = 0;
    _ = c.tcsetattr(c.STDIN_FILENO, c.TCSAFLUSH, &t);
}

fn checkGameOver(board: *const game.Board, piece: game.Piece) bool {
    for (piece.cells()) |cell| {
        if (board.isOccupied(cell[0], cell[1])) return true;
    }
    return false;
}

pub fn main(init: std.process.Init) !void {
    var stdout_buffer: [4096]u8 = undefined;
    var stdout_file_writer: std.Io.File.Writer = .init(.stdout(), init.io, &stdout_buffer);
    const writer = &stdout_file_writer.interface;

    try render.enableRawMode();
    defer render.disableRawMode();
    setNonBlocking();

    const now = std.Io.Clock.now(.real, init.io);
    const seed: u64 = @bitCast(@as(i64, @truncate(now.nanoseconds)));
    var prng = std.Random.DefaultPrng.init(seed);
    var rand = prng.random();

    var board = game.Board{};
    var piece_idx: usize = rand.intRangeAtMost(usize, 0, 7);

    var current_piece = game.spawnPiece(ALL_PIECES[piece_idx % 7]);
    piece_idx += 1;
    var next_kind = ALL_PIECES[piece_idx % 7];
    var score: u32 = 0;
    var level: u32 = 0;
    var total_lines: u32 = 0;

    // Decouple input polling (~30 Hz) from gravity ticks (~500 ms): poll
    // every FRAME_NS, but only soft-drop after GRAVITY_FRAMES frames have
    // accumulated. Otherwise input lags by up to a full gravity tick.
    const FRAME_NS: isize = 33_000_000; // 33 ms ≈ 30 fps
    const GRAVITY_FRAMES: u32 = 15; // 15 × 33 ms ≈ 500 ms
    var gravity_counter: u32 = 0;

    game_loop: while (true) {
        try render.clearScreen(writer);
        try render.drawBoard(writer, &board);
        try render.drawPiece(writer, current_piece);
        try render.drawSidebar(writer, game.spawnPiece(next_kind), score, level, total_lines);
        try writer.flush();

        const input = render.readKey() catch render.Input{ .other = 0 };
        var should_lock = false;

        switch (input) {
            .quit => break :game_loop,
            .left => current_piece = game.moveLeft(&board, current_piece),
            .right => current_piece = game.moveRight(&board, current_piece),
            .up => current_piece = game.rotateCW(&board, current_piece),
            .down => {
                const dropped = game.softDrop(&board, current_piece);
                if (dropped.y == current_piece.y) {
                    should_lock = true;
                } else {
                    current_piece = dropped;
                }
                gravity_counter = 0; // user dropped — restart gravity timer
            },
            .space => {
                current_piece = game.hardDrop(&board, current_piece);
                should_lock = true;
            },
            .other => {},
        }

        gravity_counter += 1;
        if (!should_lock and gravity_counter >= GRAVITY_FRAMES) {
            gravity_counter = 0;
            const dropped = game.softDrop(&board, current_piece);
            if (dropped.y == current_piece.y) {
                should_lock = true;
            } else {
                current_piece = dropped;
            }
        }

        if (should_lock) {
            const lines_cleared = game.clearLines(&board, current_piece);
            score += game.calcScore(lines_cleared, level);
            total_lines += @as(u32, lines_cleared);
            level = game.calcLevel(total_lines);
            current_piece = game.spawnPiece(next_kind);
            piece_idx = rand.intRangeAtMost(usize, 0, 7);
            next_kind = ALL_PIECES[piece_idx % 7];
            gravity_counter = 0;
            if (checkGameOver(&board, current_piece)) break :game_loop;
        }

        // Direct nanosleep — std.Io's sleep with .awake clock silently
        // no-ops on macOS when clock_nanosleep rejects CLOCK_UPTIME_RAW.
        var ts: std.posix.timespec = .{ .sec = 0, .nsec = FRAME_NS };
        _ = std.posix.system.nanosleep(&ts, &ts);
    }

    try render.clearScreen(writer);
    try writer.print("GAME OVER  Score: {d}  Lines: {d}\r\n", .{ score, total_lines });
    try writer.flush();
}

test {
    _ = @import("tests.zig");
}
