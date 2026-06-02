# zig-tetris

A terminal Tetris implementation written in Zig 0.12+, built as a tour of core Zig language features: enums, tagged unions, comptime evaluation, error unions, and POSIX raw-mode I/O.

The game runs entirely inside a standard terminal emulator using ANSI/VT100 escape sequences — no ncurses, no external C libraries beyond libc.  The 10×20 board is stored as a `std.StaticBitSet`, pieces are rotated through comptime-generated lookup tables, and the terminal is switched into raw mode with `tcsetattr` so key presses arrive byte-by-byte.

## Prerequisites

| Requirement | Version |
|---|---|
| [Zig](https://ziglang.org/download/) | 0.12 or later (tested with 0.15.2) |
| Xcode Command Line Tools | any recent version — provides `libc` and the macOS SDK |

Install Command Line Tools if you do not already have them:

```sh
xcode-select --install
```

On **macOS 26 (Tahoe)** the bundled SDK ships only `arm64e-macos` stubs for
`libSystem`, while Zig's self-hosted linker targets `arm64-macos`.  The
`build.zig` detects this and automatically falls back to
`MacOSX15.4.sdk` (which exports `arm64-macos` stubs).  No manual
environment variables are required as long as both SDKs are installed.

## Build and run

```sh
# Build the release binary
zig build

# Run the game
zig build run

# Run the unit-test suite
zig build test
```

Controls during gameplay:

| Key | Action |
|---|---|
| `A` / `←` | move left |
| `D` / `→` | move right |
| `W` / `↑` | rotate clockwise |
| `S` / `↓` | soft drop |
| `Space` | hard drop |
| `Q` / `Ctrl-C` | quit |

## Tour of the code

### `build.zig`

Demonstrates **Zig's build system as a first-class Zig program**.  `build.zig`
is ordinary Zig code that calls into `std.Build` to describe compilation
artifacts, run steps, and test steps.  Two Zig concepts are on display: first,
`comptime` evaluation is used throughout the standard library itself
(`b.standardTargetOptions`, `b.createModule`), so every call you make in a
build script is verified at compile time.  Second, the file shows how to
**call child processes** (`std.process.Child.run`) from a build script to
discover system paths — here, running `xcrun` to find the macOS SDK and feeding
the result straight into `addLibraryPath`, so the linker can resolve `libSystem`
stubs without any shell-level env-var wrappers.

### `src/main.zig`

The **game loop** and entry point.  Teaches two Zig idioms: **error unions**
(`!void`) and **defer for guaranteed cleanup**.  Every fallible call
(`render.enableRawMode()`, writer operations) uses `try` to propagate errors
up to `main`, and `defer render.disableRawMode()` ensures the terminal is
restored whether the function returns normally or exits early due to an error.
The loop itself shows how to use `std.time.sleep` for coarse tick timing and
how to branch on a **tagged union** (`Input`) with an exhaustive `switch` that
the compiler enforces at compile time.

### `src/game.zig`

The **game logic** layer.  The focus is **enums and comptime data**.  `Tetromino`
is a `u3`-backed enum — the compiler guarantees every `switch` on it is
exhaustive, turning the seven-variant type system into a live checklist.
Rotation tables (`ROT_I`, `ROT_O`, …) are declared as `const [4][4][2]i8` at
file scope, making them comptime-known; the compiler can verify shape and bounds
without emitting a single runtime instruction.  `Board` wraps a
`std.StaticBitSet(200)` — 200 bits packed into four `u64` words — demonstrating
how to choose efficient data representations.

### `src/render.zig`

Covers **ANSI escape sequences and POSIX raw-mode I/O**.  The file explains the
VT100 Control Sequence Introducer (`ESC[`) protocol for cursor movement and
screen erasure, then shows how `tcgetattr`/`tcsetattr` reconfigure the kernel's
terminal driver to deliver bytes one at a time (raw mode) without echoing them
or generating signals.  The **error union** type `!void` appears again in
`enableRawMode`, and the `readKey` function demonstrates a labeled block
(`blk: { … break :blk value }`) — Zig's mechanism for early exit from a block
with a value, analogous to an inline helper return.

### `src/tests.zig`

An extended **unit-test suite** that exercises the public API of `game.zig`.
All seven tetromino rotation tables are verified for every rotation state;
collision detection is tested at all four board edges and against occupied
cells; scoring formulas and level-progression rules are checked for boundary
values.  Tests are written with `std.testing.expectEqual`, which integrates
directly with `zig build test` — no separate test runner is needed, because the
Zig toolchain compiles test functions into a special binary and reports pass /
fail counts automatically.

## Further reading

- [Zig language reference](https://ziglang.org/documentation/master/) — canonical reference for all syntax and semantics
- [Zig standard library docs](https://ziglang.org/documentation/master/std/) — full API for `std.Build`, `std.StaticBitSet`, `std.process`, and more
- [Comptime](https://ziglang.org/documentation/master/#comptime) — in-depth explanation of compile-time evaluation and when to use it
- [Error unions](https://ziglang.org/documentation/master/#Error-Union-Type) — how `!T`, `try`, `catch`, and `defer` work together
