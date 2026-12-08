# zquickjs

[quickjs-ng](https://github.com/quickjs-ng/quickjs) packaged for Zig 0.17.

## Building

| Command | Description |
| --- | --- |
| `zig build` | Build the static library |
| `zig build exe` | Build `qjs` and `qjsc` into `zig-out/bin` |
| `zig build run -- script.js` | Run a script with `qjs` |
| `zig build test` | Run all tests |

## Options

| Option | Description |
| --- | --- |
| `-Doptimize=debug\|safe\|fast\|small` | Optimization mode |
| `-Dstdlib=false` | Leave quickjs-libc out of the library |

## Using it in your project

Add the dependency:

```sh
zig fetch --save=zquickjs git+<repository-url>
```

Import the module in your `build.zig`:

```zig
const zquickjs = b.dependency("zquickjs", .{
    .target = target,
    .optimize = optimize,
});
exe.root_module.addImport("quickjs", zquickjs.module("quickjs"));
```

Call the C API from Zig:

```zig
const c = @import("quickjs");

pub fn main() !void {
    const rt = c.JS_NewRuntime() orelse return error.OutOfMemory;
    defer c.JS_FreeRuntime(rt);
    const ctx = c.JS_NewContext(rt) orelse return error.OutOfMemory;
    defer c.JS_FreeContext(ctx);

    const code = "1 + 2";
    const value = c.JS_Eval(ctx, code, code.len, "<main>", c.JS_EVAL_TYPE_GLOBAL);
    defer c.JS_FreeValue(ctx, value);
}
```

To link C code against the library instead, use
`zquickjs.artifact("quickjs")`.

## License

The build scripts and tests in this repository are released under the
MIT License. See [LICENSE](LICENSE).

[quickjs-ng](https://github.com/quickjs-ng/quickjs) is MIT licensed,
copyright Fabrice Bellard, Charlie Gordon, Ben Noordhuis,
Saúl Ibarra Corretgé and the quickjs-ng authors. See its
[LICENSE](https://github.com/quickjs-ng/quickjs/blob/master/LICENSE).
