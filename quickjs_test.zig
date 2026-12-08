const std = @import("std");
const c = @import("quickjs");

const Engine = struct {
    rt: *c.JSRuntime,
    ctx: *c.JSContext,

    fn init() !Engine {
        const rt = c.JS_NewRuntime() orelse return error.OutOfMemory;
        errdefer c.JS_FreeRuntime(rt);
        const ctx = c.JS_NewContext(rt) orelse return error.OutOfMemory;
        return .{ .rt = rt, .ctx = ctx };
    }

    fn deinit(self: Engine) void {
        c.JS_FreeContext(self.ctx);
        c.JS_FreeRuntime(self.rt);
    }

    fn eval(self: Engine, code: [:0]const u8) c.JSValue {
        return c.JS_Eval(self.ctx, code.ptr, code.len, "<test>", c.JS_EVAL_TYPE_GLOBAL);
    }
};

test "evaluate an integer expression" {
    const engine = try Engine.init();
    defer engine.deinit();

    const value = engine.eval("6 * 7");
    defer c.JS_FreeValue(engine.ctx, value);

    var result: i32 = 0;
    try std.testing.expectEqual(0, c.JS_ToInt32(engine.ctx, &result, value));
    try std.testing.expectEqual(42, result);
}

test "evaluate a string expression" {
    const engine = try Engine.init();
    defer engine.deinit();

    const value = engine.eval("['zig', 'js'].join('+')");
    defer c.JS_FreeValue(engine.ctx, value);

    const str = c.JS_ToCString(engine.ctx, value);
    try std.testing.expect(str != null);
    defer c.JS_FreeCString(engine.ctx, str);

    try std.testing.expectEqualStrings("zig+js", std.mem.span(str));
}

test "report a thrown exception" {
    const engine = try Engine.init();
    defer engine.deinit();

    const value = engine.eval("throw new Error('boom')");
    defer c.JS_FreeValue(engine.ctx, value);
    try std.testing.expect(c.JS_HasException(engine.ctx));

    const exception = c.JS_GetException(engine.ctx);
    defer c.JS_FreeValue(engine.ctx, exception);

    const str = c.JS_ToCString(engine.ctx, exception);
    try std.testing.expect(str != null);
    defer c.JS_FreeCString(engine.ctx, str);

    try std.testing.expectEqualStrings("Error: boom", std.mem.span(str));
}
