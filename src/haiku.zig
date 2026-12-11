const std = @import("std");
const build_options = @import("build_options");
const c = @import("c");
const wio = @import("wio.zig");
const internal = @import("wio.internal.zig");
const log = std.log.scoped(.wio);

const BWindow = opaque {};
const BBitmap = opaque {};
const BJoystick = opaque {};
const BSoundPlayer = opaque {};
extern fn wioInit() void;
extern fn wioMessageBox(u8, [*:0]const u8, [*:0]const u8) void;
extern fn wioOpenUri([*:0]const u8) void;
extern fn wioGetModifiers() u32;
extern fn wioCreateWindow(*Window, [*:0]const u8, i16, i16, u16, u16) *BWindow;
extern fn wioDestroyWindow(*BWindow) void;
extern fn wioEnableRelativeMouse(*BWindow) void;
extern fn wioDisableRelativeMouse(*BWindow) void;
extern fn wioSetTitle(*BWindow, [*:0]const u8) void;
extern fn wioSetMode(*BWindow, u8) void;
extern fn wioSetPosition(*BWindow, f32, f32) void;
extern fn wioSetSize(*BWindow, f32, f32) void;
extern fn wioSetCursor(u8) void;
extern fn wioSetClipboardText([*]const u8, usize) void;
extern fn wioGetClipboardText(*usize) ?[*]const u8;
extern fn wioCreateFramebuffer(u16, u16) Framebuffer;
extern fn wioFramebufferDestroy(*BBitmap) void;
extern fn wioPresentFramebuffer(*BWindow, *BBitmap) void;
extern fn wioJoystickIteratorInit(*i32) *BJoystick;
extern fn wioJoystickIteratorDeinit(*BJoystick) void;
extern fn wioJoystickIteratorNext(*BJoystick, i32, [*]u8) void;
extern fn wioJoystickOpen([*]const u8, *i32, *i32, *i32) ?*BJoystick;
extern fn wioJoystickClose(*BJoystick) void;
extern fn wioJoystickPoll(*BJoystick, [*]u16, [*]wio.Hat, *u32) bool;
extern fn wioAudioOutputOpen(u32, u8, *const anyopaque) ?*BSoundPlayer;
extern fn wioAudioOutputClose(*BSoundPlayer) void;

export var wio_scale: f32 = undefined;

threadlocal var gl_state: struct {
    context: c.OSMesaContext = null,
    size: wio.Size = undefined,
    framebuffer: Framebuffer = undefined,
} = .{};

pub fn init() !void {
    wioInit();

    if (build_options.joystick) {
        if (internal.joystickConnectedFn) |callback| {
            var iter = wio.JoystickDeviceIterator.init();
            defer iter.deinit();
            while (iter.next()) |device| callback(internal.joystick_connected_fn_data, device);
        }
    }

    if (build_options.audio) {
        if (internal.audioDefaultOutputFn) |callback| {
            callback(internal.audio_default_output_fn_data, .{ .backend = .{} });
        }
    }
}

pub fn deinit() void {}

pub fn run(func: fn () anyerror!bool) !void {
    while (try func()) {
        update();
    }
}

var drops: std.ArrayList(struct { callback: wio.Callback(wio.DropData), data: wio.DropData }) = .empty;
var drops_mutex: std.Io.Mutex = .init;

pub fn update() void {
    if (build_options.drop) {
        drops_mutex.lockUncancelable(internal.io);
        defer drops_mutex.unlock(internal.io);
        while (drops.pop()) |drop| {
            drops_mutex.unlock(internal.io);
            defer drops_mutex.lockUncancelable(internal.io);
            drop.callback.call(drop.data);
            switch (drop.data) {
                inline else => |data| internal.allocator.free(data),
            }
        }
    }
}

var wait_event: std.Io.Event = .unset;

pub fn wait(options: wio.WaitOptions) void {
    wait_event.reset();
    if (options.timeout_ns) |timeout_ns| {
        wait_event.waitTimeout(internal.io, .{ .duration = .{ .clock = std.Io.Clock.awake, .raw = .{ .nanoseconds = timeout_ns } } }) catch {};
    } else {
        wait_event.waitUncancelable(internal.io);
    }
}

pub fn cancelWait() void {
    wait_event.set(internal.io);
}

pub fn messageBox(style: wio.MessageBoxStyle, title: []const u8, message: []const u8) void {
    const title_z = internal.allocator.dupeSentinel(u8, title, 0) catch return;
    defer internal.allocator.free(title_z);
    const message_z = internal.allocator.dupeSentinel(u8, message, 0) catch return;
    defer internal.allocator.free(message_z);
    wioMessageBox(@backingInt(style), title_z, message_z);
}

pub fn openUri(uri: []const u8) void {
    const uri_z = internal.allocator.dupeSentinel(u8, uri, 0) catch return;
    defer internal.allocator.free(uri_z);
    wioOpenUri(uri_z);
}

pub const Window = struct {
    event_fn_data: ?*anyopaque,
    window: *BWindow,
    buttons: std.StaticBitSet(5) = .empty,
    text: bool = false,
    draw_available_ns: u32 = 0,
    draw_available_thread: std.Thread = undefined,
    cursor: wio.Cursor = .default,
    drop: if (build_options.drop) struct {
        callback: ?wio.Callback(wio.DropData),
    } else struct {},
    opengl: if (build_options.opengl) struct {
        size: wio.Size = .{ .width = 0, .height = 0 },
    } else struct {} = .{},

    pub fn create(options: wio.CreateWindowOptions) !*Window {
        const self = try internal.allocator.create(Window);
        errdefer internal.allocator.destroy(self);
        self.* = .{
            .event_fn_data = options.event_fn_data,
            .window = undefined,
            .drop = if (build_options.drop) .{ .callback = options.drop_callback } else .{},
        };

        const position: wio.Position = options.position orelse .{ .x = 50, .y = 50 };
        const size = if (options.scale) |base| options.size.multiply(wio_scale / base) else options.size;

        internal.sendEvent(self.event_fn_data, .visible);
        internal.sendEvent(self.event_fn_data, .{ .scale = wio_scale });
        if (options.mode == .normal) {
            internal.sendEvent(self.event_fn_data, .{ .mode = .normal });
            internal.sendEvent(self.event_fn_data, .{ .position = position });
            internal.sendEvent(self.event_fn_data, .{ .size_logical = size });
            internal.sendEvent(self.event_fn_data, .{ .size_physical = size });
        }
        internal.sendEvent(self.event_fn_data, .draw);

        const title = try internal.allocator.dupeSentinel(u8, options.title, 0);
        defer internal.allocator.free(title);
        self.window = wioCreateWindow(self, title, position.x, position.y, size.width, size.height);

        if (options.mode != .normal) self.setMode(options.mode);

        if (build_options.opengl) {
            if (options.gl_options) |_| {
                self.opengl = .{
                    .size = size,
                };
            }
        }

        return self;
    }

    pub fn destroy(self: *Window) void {
        self.disableDrawAvailableEvents();
        wioDestroyWindow(self.window);
        internal.allocator.destroy(self);
    }

    pub fn enableTextInput(self: *Window, _: wio.TextInputOptions) void {
        self.text = true;
    }

    pub fn disableTextInput(self: *Window) void {
        self.text = false;
    }

    pub fn enableRelativeMouse(self: *Window, _: wio.RelativeMouseOptions) void {
        wioEnableRelativeMouse(self.window);
    }

    pub fn disableRelativeMouse(self: *Window) void {
        wioDisableRelativeMouse(self.window);
    }

    pub fn enableDrawAvailableEvents(self: *Window) void {
        if (self.draw_available_ns == 0) {
            log.warn("enableDrawAvailableEvents unimplemented for haiku, falling back to 60 Hz", .{});
            self.draw_available_ns = std.time.ns_per_s / 60;
            self.draw_available_thread = std.Thread.spawn(.{}, drawAvailableThread, .{self}) catch {
                self.draw_available_ns = 0;
                return;
            };
        }
    }

    pub fn disableDrawAvailableEvents(self: *Window) void {
        if (self.draw_available_ns != 0) {
            self.draw_available_ns = 0;
            self.draw_available_thread.join();
        }
    }

    pub fn setTitle(self: *Window, title: []const u8) void {
        const title_z = internal.allocator.dupeSentinel(u8, title, 0) catch return;
        defer internal.allocator.free(title_z);
        wioSetTitle(self.window, title_z);
    }

    pub fn setMode(self: *Window, mode: wio.WindowMode) void {
        wioSetMode(self.window, @backingInt(mode));
    }

    pub fn setPosition(self: *Window, position: wio.Position) void {
        wioSetPosition(self.window, @floatFromInt(position.x), @floatFromInt(position.y));
    }

    pub fn setSize(self: *Window, size: wio.Size) void {
        wioSetSize(self.window, @floatFromInt(size.width), @floatFromInt(size.height));
    }

    pub fn setParent(_: *Window, _: usize) void {}

    pub fn setCursor(self: *Window, shape: wio.Cursor) void {
        self.cursor = shape;
        wioSetCursor(@backingInt(shape));
    }

    pub fn minimize(self: *Window) void {
        _ = self;
    }

    pub fn requestAttention(_: *Window) void {}

    pub fn setClipboardText(_: *Window, text: []const u8) void {
        wioSetClipboardText(text.ptr, text.len);
    }

    pub fn getClipboardText(_: *Window, callback: wio.Callback([]const u8)) void {
        var len: usize = undefined;
        if (wioGetClipboardText(&len)) |ptr| {
            callback.function(callback.data, ptr[0..len]);
        }
    }

    pub fn createFramebuffer(_: *Window, size: wio.Size) !Framebuffer {
        return wioCreateFramebuffer(size.width, size.height);
    }

    pub fn presentFramebuffer(self: *Window, framebuffer: *Framebuffer, options: wio.PresentFramebufferOptions) void {
        _ = options;
        wioPresentFramebuffer(self.window, framebuffer.bitmap);
    }

    pub fn glCreateContext(_: *Window, options: wio.GlCreateContextOptions) !GlContext {
        return .{
            .context = c.OSMesaCreateContextAttribs(
                &[_]c_int{
                    c.OSMESA_FORMAT,                c.OSMESA_BGRA,
                    c.OSMESA_DEPTH_BITS,            options.options.depth_bits,
                    c.OSMESA_STENCIL_BITS,          options.options.stencil_bits,
                    c.OSMESA_PROFILE,               if (options.options.profile == .core) c.OSMESA_CORE_PROFILE else c.OSMESA_COMPAT_PROFILE,
                    c.OSMESA_CONTEXT_MAJOR_VERSION, options.options.major_version,
                    c.OSMESA_CONTEXT_MINOR_VERSION, options.options.minor_version,
                    0,
                },
                if (options.share) |share| share.backend.context else null,
            ) orelse return error.UnsupportedContextOptions,
        };
    }

    pub fn glMakeContextCurrent(self: *Window, context: GlContext) void {
        if (context.context == gl_state.context) return;
        glReleaseCurrentContext();
        const size = self.opengl.size;
        const framebuffer = wioCreateFramebuffer(size.width, size.height);
        gl_state = .{
            .context = context.context,
            .size = size,
            .framebuffer = framebuffer,
        };
        _ = c.OSMesaMakeCurrent(context.context, framebuffer.bits, c.GL_UNSIGNED_BYTE, size.width, size.height);
        c.OSMesaPixelStore(c.OSMESA_ROW_LENGTH, @intCast(framebuffer.bytes_per_row / @sizeOf(u32)));
        c.OSMesaPixelStore(c.OSMESA_Y_UP, 0);
    }

    pub fn glSwapBuffers(self: *Window) void {
        if (std.meta.eql(gl_state.size, self.opengl.size)) {
            c.glFinish();
            self.presentFramebuffer(&gl_state.framebuffer);
        } else {
            glReleaseCurrentContext();
            self.glMakeContextCurrent(.{ .context = gl_state.context });
            internal.sendEvent(self.event_fn_data, .draw);
        }
    }

    pub fn glSwapInterval(self: *Window, interval: i32) void {
        _ = self;
        _ = interval;
    }
};

pub const Framebuffer = extern struct {
    bitmap: *BBitmap,
    bits: [*]u8,
    bytes_per_row: u32,

    pub fn destroy(self: *Framebuffer) void {
        wioFramebufferDestroy(self.bitmap);
    }

    pub fn setPixel(self: *Framebuffer, x: usize, y: usize, rgb: u32) void {
        const index = (y * self.bytes_per_row) + (x * @sizeOf(u32));
        std.mem.writeInt(u32, self.bits[index..][0..4], rgb, .little);
    }
};

pub const GlContext = struct {
    context: c.OSMesaContext,

    pub fn destroy(self: GlContext) void {
        c.OSMesaDestroyContext(self.context);
    }
};

pub fn glGetProcAddress(name: [*:0]const u8) ?*const anyopaque {
    return c.OSMesaGetProcAddress(name);
}

pub fn glReleaseCurrentContext() void {
    if (gl_state.context != null) {
        gl_state.framebuffer.destroy();
        gl_state.context = null;
    }
}

pub const JoystickDeviceIterator = struct {
    handle: *BJoystick,
    count: i32,
    index: i32 = 0,

    pub fn init() JoystickDeviceIterator {
        var count: i32 = undefined;
        const handle = wioJoystickIteratorInit(&count);
        return .{ .handle = handle, .count = count };
    }

    pub fn deinit(self: *JoystickDeviceIterator) void {
        wioJoystickIteratorDeinit(self.handle);
    }

    pub fn next(self: *JoystickDeviceIterator) ?JoystickDevice {
        if (self.index == self.count) return null;
        defer self.index += 1;

        var device = JoystickDevice{ .name = undefined };
        wioJoystickIteratorNext(self.handle, self.index, &device.name);
        return device;
    }
};

pub const JoystickDevice = struct {
    name: [32]u8, // B_OS_NAME_LENGTH

    pub fn release(_: JoystickDevice) void {}

    pub fn open(self: JoystickDevice) !Joystick {
        var axis_count: i32 = undefined;
        var hat_count: i32 = undefined;
        var button_count: i32 = undefined;
        const handle = wioJoystickOpen(&self.name, &axis_count, &hat_count, &button_count) orelse return error.Unexpected;
        errdefer wioJoystickClose(handle);
        const axes = try internal.allocator.alloc(u16, @intCast(axis_count));
        errdefer internal.allocator.free(axes);
        const hats = try internal.allocator.alloc(wio.Hat, @intCast(hat_count));
        errdefer internal.allocator.free(hats);
        const buttons = try internal.allocator.alloc(bool, @intCast(button_count));
        errdefer internal.allocator.free(buttons);
        return .{ .handle = handle, .axes = axes, .hats = hats, .buttons = buttons };
    }

    pub fn getId(_: JoystickDevice, _: std.mem.Allocator) ![]u8 {
        return error.Unexpected;
    }

    pub fn getName(self: JoystickDevice, allocator: std.mem.Allocator) ![]u8 {
        return allocator.dupe(u8, std.mem.sliceTo(&self.name, 0));
    }
};

pub const Joystick = struct {
    handle: *BJoystick,
    axes: []u16,
    hats: []wio.Hat,
    buttons: []bool,

    pub fn close(self: *Joystick) void {
        internal.allocator.free(self.buttons);
        internal.allocator.free(self.hats);
        internal.allocator.free(self.axes);
        wioJoystickClose(self.handle);
    }

    pub fn poll(self: *Joystick) ?wio.JoystickState {
        var buttons: u32 = undefined;
        if (!wioJoystickPoll(self.handle, self.axes.ptr, self.hats.ptr, &buttons)) return null;
        for (self.hats) |*hat| {
            const value: *u8 = @ptrCast(hat);
            hat.* = switch (value.*) {
                0 => .{},
                1 => .{ .up = true },
                2 => .{ .up = true, .right = true },
                3 => .{ .right = true },
                4 => .{ .right = true, .down = true },
                5 => .{ .down = true },
                6 => .{ .down = true, .left = true },
                7 => .{ .left = true },
                8 => .{ .left = true, .up = true },
                else => .{},
            };
        }
        for (self.buttons, 0..) |*button, i| {
            const mask = @as(u32, 1) << @intCast(i);
            button.* = (buttons & mask != 0);
        }
        return .{ .axes = self.axes, .hats = self.hats, .buttons = self.buttons };
    }
};

pub const AudioDeviceIterator = struct {
    used: bool,

    pub fn init(mode: wio.AudioDeviceType) AudioDeviceIterator {
        return if (mode == .output)
            .{ .used = false }
        else
            .{ .used = true };
    }

    pub fn deinit(_: *AudioDeviceIterator) void {}

    pub fn next(self: *AudioDeviceIterator) ?AudioDevice {
        if (self.used) return null;
        self.used = true;
        return .{};
    }
};

pub const AudioDevice = struct {
    pub fn release(_: AudioDevice) void {}

    pub fn openOutput(_: AudioDevice, callback: wio.Callback([]f32), format: wio.AudioFormat) !*AudioOutput {
        const output = try internal.allocator.create(AudioOutput);
        errdefer internal.allocator.destroy(output);
        output.* = .{
            .handle = undefined,
            .callback = callback,
        };
        output.handle = wioAudioOutputOpen(format.sample_rate, format.channels, output) orelse return error.Unexpected;
        return output;
    }

    pub fn openInput(self: AudioDevice, callback: wio.Callback([]const f32), format: wio.AudioFormat) !AudioInput {
        _ = self;
        _ = callback;
        _ = format;
        return error.Unexpected;
    }

    pub fn getId(self: AudioDevice, allocator: std.mem.Allocator) ![]u8 {
        _ = self;
        _ = allocator;
        return error.Unexpected;
    }

    pub fn getName(_: AudioDevice, allocator: std.mem.Allocator) ![]u8 {
        return allocator.dupe(u8, "BSoundPlayer");
    }
};

pub const AudioOutput = struct {
    handle: *BSoundPlayer,
    callback: wio.Callback([]f32),

    pub fn close(self: *AudioOutput) void {
        wioAudioOutputClose(self.handle);
        internal.allocator.destroy(self);
    }
};

pub const AudioInput = struct {
    pub fn close(self: *AudioInput) void {
        _ = self;
    }
};

export fn wioClose(self: *Window) void {
    internal.sendEvent(self.event_fn_data, .close);
}

export fn wioFocused(self: *Window) void {
    internal.sendEvent(self.event_fn_data, .focused);
    wioSetCursor(@backingInt(self.cursor));
}

export fn wioUnfocused(self: *Window) void {
    internal.sendEvent(self.event_fn_data, .unfocused);
}

export fn wioVisible(self: *Window) void {
    internal.sendEvent(self.event_fn_data, .visible);
}

export fn wioHidden(self: *Window) void {
    internal.sendEvent(self.event_fn_data, .hidden);
}

export fn wioMode(self: *Window, mode: u8) void {
    internal.sendEvent(self.event_fn_data, .{ .mode = @fromBackingInt(@intCast(mode)) });
}

export fn wioPosition(self: *Window, x: i16, y: i16) void {
    internal.sendEvent(self.event_fn_data, .{ .position = .{ .x = x, .y = y } });
}

export fn wioSize(self: *Window, width: u16, height: u16) void {
    const size: wio.Size = .{ .width = width, .height = height };

    internal.sendEvent(self.event_fn_data, .{ .size_logical = size });
    internal.sendEvent(self.event_fn_data, .{ .size_physical = size });
    internal.sendEvent(self.event_fn_data, .draw);

    if (build_options.opengl) {
        self.opengl.size = size;
    }
}

export fn wioChars(self: *Window, chars: [*:0]const u8) void {
    if (self.text) {
        const view = std.unicode.Utf8View.init(std.mem.sliceTo(chars, 0)) catch return;
        var iter = view.iterator();
        while (iter.nextCodepoint()) |char| {
            if (char >= ' ' and char != 0x7F) {
                internal.sendEvent(self.event_fn_data, .{ .char = char });
            }
        }
    }
}

export fn wioKey(self: *Window, key: i32, event: u8) void {
    if (convertKey(key)) |physical| {
        internal.sendEvent(self.event_fn_data, switch (event) {
            0 => .{ .key_press = .{ .physical = physical, .logical = physical } },
            1 => .{ .key_repeat = .{ .physical = physical, .logical = physical } },
            2 => .{ .key_release = .{ .physical = physical, .logical = physical } },
            else => unreachable,
        });
    }
}

export fn wioButtons(self: *Window, buttons: u8) void {
    const changes = self.buttons.xorWith(.{ .mask = @truncate(buttons) });
    var iter = changes.iterator(.{});
    while (iter.next()) |i| {
        if (self.buttons.isSet(i)) {
            internal.sendEvent(self.event_fn_data, .{ .mouse_release = @fromBackingInt(@intCast(i)) });
        } else {
            internal.sendEvent(self.event_fn_data, .{ .mouse_press = @fromBackingInt(@intCast(i)) });
        }
    }
    self.buttons = self.buttons.xorWith(changes);
}

export fn wioMouse(self: *Window, x: i16, y: i16) void {
    internal.sendEvent(self.event_fn_data, .{ .mouse = .{ .x = x, .y = y } });
}

export fn wioMouseRelative(self: *Window, x: i16, y: i16) void {
    internal.sendEvent(self.event_fn_data, .{ .mouse_relative = .{ .x = x, .y = y } });
}

export fn wioScroll(self: *Window, vertical: f32, horizontal: f32) void {
    if (vertical != 0) internal.sendEvent(self.event_fn_data, .{ .scroll_vertical = vertical });
    if (horizontal != 0) internal.sendEvent(self.event_fn_data, .{ .scroll_horizontal = horizontal });
}

fn wioDropPosition(self: *Window, x: i16, y: i16) callconv(.c) void {
    internal.sendEvent(self.event_fn_data, .{ .drop_position = .{ .x = x, .y = y } });
}

fn wioDropEnd(self: *Window) callconv(.c) void {
    internal.sendEvent(self.event_fn_data, .drop_end);
}

fn wioDropFile(self: *Window, ptr: [*:0]const u8) callconv(.c) void {
    if (self.drop.callback) |callback| {
        const file = internal.allocator.dupe(u8, std.mem.sliceTo(ptr, 0)) catch return;
        drops_mutex.lockUncancelable(internal.io);
        defer drops_mutex.unlock(internal.io);
        drops.append(internal.allocator, .{ .callback = callback, .data = .{ .file = file } }) catch {};
    }
}

fn wioDropText(self: *Window, ptr: [*]const u8, len: usize) callconv(.c) void {
    if (self.drop.callback) |callback| {
        const text = internal.allocator.dupe(u8, ptr[0..len]) catch return;
        drops_mutex.lockUncancelable(internal.io);
        defer drops_mutex.unlock(internal.io);
        drops.append(internal.allocator, .{ .callback = callback, .data = .{ .text = text } }) catch {};
    }
}

fn wioAudioOutputWrite(data: *const anyopaque, buffer: [*]f32, size: usize) callconv(.c) void {
    const self: *AudioOutput = @ptrCast(@alignCast(data));
    self.callback.call(buffer[0 .. size / @sizeOf(f32)]);
}

comptime {
    if (build_options.drop) {
        @export(&wioDropPosition, .{ .name = "wioDropPosition" });
        @export(&wioDropEnd, .{ .name = "wioDropEnd" });
        @export(&wioDropText, .{ .name = "wioDropText" });
        @export(&wioDropFile, .{ .name = "wioDropFile" });
    }
    if (build_options.audio) {
        @export(&wioAudioOutputWrite, .{ .name = "wioAudioOutputWrite" });
    }
}

fn drawAvailableThread(window: *Window) void {
    while (window.draw_available_ns > 0) {
        internal.sendEvent(window.event_fn_data, .draw);
        std.Io.sleep(internal.io, .{ .nanoseconds = window.draw_available_ns }, .awake) catch {};
    }
}

fn convertKey(key: i32) ?wio.Key {
    comptime var table: [0x7F]wio.Key = undefined;
    comptime for (&table, 1..) |*ptr, i| {
        ptr.* = switch (i) {
            0x1 => .escape,
            0x2 => .f1,
            0x3 => .f2,
            0x4 => .f3,
            0x5 => .f4,
            0x6 => .f5,
            0x7 => .f6,
            0x8 => .f7,
            0x9 => .f8,
            0xA => .f9,
            0xB => .f10,
            0xC => .f11,
            0xD => .f12,
            0xE => .print_screen,
            0xF => .scroll_lock,
            0x10 => .pause,
            0x11 => .grave,
            0x12 => .@"1",
            0x13 => .@"2",
            0x14 => .@"3",
            0x15 => .@"4",
            0x16 => .@"5",
            0x17 => .@"6",
            0x18 => .@"7",
            0x19 => .@"8",
            0x1A => .@"9",
            0x1B => .@"0",
            0x1C => .minus,
            0x1D => .equals,
            0x1E => .backspace,
            0x1F => .insert,
            0x20 => .home,
            0x21 => .page_up,
            0x22 => .num_lock,
            0x23 => .kp_slash,
            0x24 => .kp_star,
            0x25 => .kp_minus,
            0x26 => .tab,
            0x27 => .q,
            0x28 => .w,
            0x29 => .e,
            0x2A => .r,
            0x2B => .t,
            0x2C => .y,
            0x2D => .u,
            0x2E => .i,
            0x2F => .o,
            0x30 => .p,
            0x31 => .left_bracket,
            0x32 => .right_bracket,
            0x33 => .backslash,
            0x34 => .delete,
            0x35 => .end,
            0x36 => .page_down,
            0x37 => .kp_7,
            0x38 => .kp_8,
            0x39 => .kp_9,
            0x3A => .kp_plus,
            0x3B => .caps_lock,
            0x3C => .a,
            0x3D => .s,
            0x3E => .d,
            0x3F => .f,
            0x40 => .g,
            0x41 => .h,
            0x42 => .j,
            0x43 => .k,
            0x44 => .l,
            0x45 => .semicolon,
            0x46 => .apostrophe,
            0x47 => .enter,
            0x48 => .kp_4,
            0x49 => .kp_5,
            0x4A => .kp_6,
            0x4B => .left_shift,
            0x4C => .z,
            0x4D => .x,
            0x4E => .c,
            0x4F => .v,
            0x50 => .b,
            0x51 => .n,
            0x52 => .m,
            0x53 => .comma,
            0x54 => .dot,
            0x55 => .slash,
            0x56 => .right_shift,
            0x57 => .up,
            0x58 => .kp_1,
            0x59 => .kp_2,
            0x5A => .kp_3,
            0x5B => .kp_enter,
            0x5C => .left_control,
            0x5D => .left_alt,
            0x5E => .space,
            0x5F => .right_alt,
            0x60 => .right_control,
            0x61 => .left,
            0x62 => .down,
            0x63 => .right,
            0x64 => .kp_0,
            0x65 => .kp_dot,
            0x66 => .left_gui,
            0x67 => .right_gui,
            0x68 => .application,
            0x69 => .iso_backslash,
            0x6A => .kp_equals,
            0x7E => .print_screen, // sysrq
            0x7F => .pause, // break
            else => @fromBackingInt(0),
        };
    };
    return if (key > 0 and key <= table.len and @backingInt(table[@intCast(key - 1)]) != 0) table[@intCast(key - 1)] else null;
}
