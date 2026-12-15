const std = @import("std");
const builtin = @import("builtin");
const build_options = @import("build_options");
const w = @import("win32");
const wio = @import("wio.zig");
const internal = @import("wio.internal.zig");
const log = std.log.scoped(.wio);

const class_name = w.L("wio");

var helper_window: w.HWND = undefined;

var wgl: struct {
    swapIntervalEXT: ?*const fn (i32) callconv(.winapi) w.BOOL = null,
    choosePixelFormatARB: ?*const fn (w.HDC, ?[*]const i32, ?[*]const f32, u32, [*c]i32, *u32) callconv(.winapi) w.BOOL = null,
    createContextAttribsARB: ?*const fn (w.HDC, w.HGLRC, [*]const i32) callconv(.winapi) w.HGLRC = null,
} = .{};

var vulkan: w.HMODULE = undefined;

const JoystickInfo = struct {
    interface: []u16,
    joystick: ?*RawInputJoystick = null,
};
var joysticks: std.AutoHashMapUnmanaged(w.HANDLE, JoystickInfo) = undefined;
var xinput: std.StaticBitSet(4) = .empty;
var helper_input: []u8 = &.{};

var mm_device_enumerator: *w.IMMDeviceEnumerator = undefined;
var mm_notification_client = MMNotificationClient{};

pub fn init() !void {
    const instance = w.GetModuleHandleW(null);

    const class = std.mem.zeroInit(w.WNDCLASSW, .{
        .lpfnWndProc = windowProc,
        .hInstance = instance,
        .lpszClassName = class_name,
    });
    if (w.RegisterClassW(&class) == 0) return logLastError("RegisterClassW");

    helper_window = w.CreateWindowExW(
        0,
        class_name,
        w.L("wio"),
        0,
        w.CW_USEDEFAULT,
        w.CW_USEDEFAULT,
        w.CW_USEDEFAULT,
        w.CW_USEDEFAULT,
        null,
        null,
        instance,
        null,
    ) orelse return logLastError("CreateWindowExW");

    if (build_options.opengl) {
        const dc = w.GetDC(helper_window);
        defer _ = w.ReleaseDC(helper_window, dc);

        var pfd = std.mem.zeroInit(w.PIXELFORMATDESCRIPTOR, .{
            .nSize = @sizeOf(w.PIXELFORMATDESCRIPTOR),
            .nVersion = 1,
            .dwFlags = w.PFD_DRAW_TO_WINDOW | w.PFD_SUPPORT_OPENGL | w.PFD_DOUBLEBUFFER,
            .iPixelType = w.PFD_TYPE_RGBA,
            .cColorBits = 24,
        });
        _ = w.SetPixelFormat(dc, w.ChoosePixelFormat(dc, &pfd), &pfd);

        const temp_rc = w.wglCreateContext(dc);
        defer _ = w.wglDeleteContext(temp_rc);
        _ = w.wglMakeCurrent(dc, temp_rc);

        if (w.wglGetProcAddress("wglGetExtensionsStringARB")) |proc| {
            const getExtensionsStringARB: *const fn (w.HDC) callconv(.winapi) ?[*:0]const u8 = @ptrCast(proc);
            if (getExtensionsStringARB(dc)) |extensions| {
                var iter = std.mem.tokenizeScalar(u8, std.mem.sliceTo(extensions, 0), ' ');
                while (iter.next()) |name| {
                    if (std.mem.eql(u8, name, "WGL_EXT_swap_control")) {
                        wgl.swapIntervalEXT = @ptrCast(w.wglGetProcAddress("wglSwapIntervalEXT"));
                    } else if (std.mem.eql(u8, name, "WGL_ARB_pixel_format")) {
                        wgl.choosePixelFormatARB = @ptrCast(w.wglGetProcAddress("wglChoosePixelFormatARB"));
                    } else if (std.mem.eql(u8, name, "WGL_ARB_create_context_profile")) {
                        wgl.createContextAttribsARB = @ptrCast(w.wglGetProcAddress("wglCreateContextAttribsARB"));
                    }
                }
            }
        }
    }

    if (build_options.vulkan) {
        vulkan = w.LoadLibraryW(w.L("vulkan-1.dll")) orelse return logLastError("LoadLibraryW");
        vkGetInstanceProcAddr = @ptrCast(w.GetProcAddress(vulkan, "vkGetInstanceProcAddr") orelse return logLastError("GetProcAddress"));
    }

    if (build_options.joystick) {
        _ = w.SetWindowLongPtrW(helper_window, w.GWLP_WNDPROC, @bitCast(@intFromPtr(&helperWindowProc)));

        joysticks = .empty;

        var devices = [_]w.RAWINPUTDEVICE{
            .{
                .usUsagePage = w.HID_USAGE_PAGE_GENERIC,
                .usUsage = w.HID_USAGE_GENERIC_JOYSTICK,
                .dwFlags = w.RIDEV_DEVNOTIFY,
                .hwndTarget = helper_window,
            },
            .{
                .usUsagePage = w.HID_USAGE_PAGE_GENERIC,
                .usUsage = w.HID_USAGE_GENERIC_GAMEPAD,
                .dwFlags = w.RIDEV_DEVNOTIFY,
                .hwndTarget = helper_window,
            },
        };
        if (w.RegisterRawInputDevices(&devices, devices.len, @sizeOf(w.RAWINPUTDEVICE)) == w.FALSE) return logLastError("RegisterRawInputDevices");
    }

    if (build_options.drop or build_options.audio) {
        try SUCCEED(w.OleInitialize(null), "OleInitialize");
    }

    if (build_options.audio) {
        try SUCCEED(w.CoCreateInstance(&w.MMDeviceEnumerator, null, w.CLSCTX_ALL, &w.IID_IMMDeviceEnumerator, @ptrCast(&mm_device_enumerator)), "CoCreateInstance");

        var device: *w.IMMDevice = undefined;
        if (internal.audioDefaultOutputFn) |callback| {
            if (mm_device_enumerator.GetDefaultAudioEndpoint(w.EDataFlow_eRender, w.eConsole, @ptrCast(&device)) == w.S_OK) {
                callback(internal.audio_default_output_fn_data, .{ .backend = .{ .device = device } });
            }
        }
        if (internal.audioDefaultInputFn) |callback| {
            if (mm_device_enumerator.GetDefaultAudioEndpoint(w.EDataFlow_eCapture, w.eConsole, @ptrCast(&device)) == w.S_OK) {
                callback(internal.audio_default_input_fn_data, .{ .backend = .{ .device = device } });
            }
        }

        if (internal.audioDefaultOutputFn != null or internal.audioDefaultInputFn != null) {
            try SUCCEED(mm_device_enumerator.RegisterEndpointNotificationCallback(&mm_notification_client.interface), "RegisterEndpointNotificationCallback");
        }
    }
}

pub fn deinit() void {
    if (build_options.audio) {
        _ = mm_device_enumerator.Release();
    }

    if (build_options.joystick) {
        internal.allocator.free(helper_input);

        var iter = joysticks.valueIterator();
        while (iter.next()) |info| internal.allocator.free(info.interface);
        joysticks.deinit(internal.allocator);
    }

    if (build_options.vulkan) {
        _ = w.FreeLibrary(vulkan);
    }

    if (build_options.drop or build_options.audio) {
        w.OleUninitialize();
    }

    _ = w.DestroyWindow(helper_window);

    _ = w.UnregisterClassW(class_name, w.GetModuleHandleW(null));
}

pub fn run(func: fn () anyerror!bool) !void {
    while (try func()) {
        update();
    }
}

pub fn update() void {
    var msg: w.MSG = undefined;

    while (w.PeekMessageW(&msg, null, 0, 0, w.PM_REMOVE) != 0) {
        _ = w.TranslateMessage(&msg);
        _ = w.DispatchMessageW(&msg);
    }

    if (build_options.audio) {
        var maybe_device: ?*w.IMMDevice = undefined;
        if (internal.audioDefaultOutputFn) |callback| {
            mm_notification_client.mutex.lockUncancelable(internal.io);
            maybe_device = mm_notification_client.default_output;
            mm_notification_client.default_output = null;
            mm_notification_client.mutex.unlock(internal.io);
            if (maybe_device) |device| callback(internal.audio_default_output_fn_data, .{ .backend = .{ .device = device } });
        }
        if (internal.audioDefaultInputFn) |callback| {
            mm_notification_client.mutex.lockUncancelable(internal.io);
            maybe_device = mm_notification_client.default_input;
            mm_notification_client.default_input = null;
            mm_notification_client.mutex.unlock(internal.io);
            if (maybe_device) |device| callback(internal.audio_default_input_fn_data, .{ .backend = .{ .device = device } });
        }
    }
}

pub fn wait(options: wio.WaitOptions) void {
    var timeout = if (options.timeout_ns) |timeout_ns|
        @min(timeout_ns / std.time.ns_per_ms, w.INFINITE - 1)
    else
        w.INFINITE;

    internal.wait = true;
    if (timeout == w.INFINITE) {
        while (internal.wait) {
            _ = w.MsgWaitForMultipleObjects(0, null, w.FALSE, timeout, w.QS_ALLINPUT);
            update();
        }
    } else {
        const start = std.Io.Clock.awake.now(internal.io).toMilliseconds();
        var now = start;
        while (internal.wait and now - start < timeout) {
            _ = w.MsgWaitForMultipleObjects(0, null, w.FALSE, timeout, w.QS_ALLINPUT);
            update();
            now = std.Io.Clock.awake.now(internal.io).toMilliseconds();
            timeout -|= std.math.lossyCast(u32, now - start);
        }
    }
}

pub fn cancelWait() void {
    internal.wait = false;
    _ = w.PostMessageW(helper_window, w.WM_NULL, 0, 0);
}

pub fn messageBox(style: wio.MessageBoxStyle, title: []const u8, message: []const u8) void {
    const title_w = std.unicode.utf8ToUtf16LeAllocZ(internal.allocator, title) catch return;
    defer internal.allocator.free(title_w);
    const message_w = std.unicode.utf8ToUtf16LeAllocZ(internal.allocator, message) catch return;
    defer internal.allocator.free(message_w);

    var flags: u32 = w.MB_TASKMODAL | w.MB_TOPMOST;
    flags |= switch (style) {
        .info => w.MB_ICONINFORMATION,
        .warn => w.MB_ICONWARNING,
        .err => w.MB_ICONERROR,
    };
    _ = w.MessageBoxW(null, message_w, title_w, flags);
}

pub fn openUri(uri: []const u8) void {
    const uri_w = std.unicode.utf8ToUtf16LeAllocZ(internal.allocator, uri) catch return;
    defer internal.allocator.free(uri_w);
    _ = w.ShellExecuteW(null, w.L("open"), uri_w, null, null, w.SW_SHOWNORMAL);
}

pub const Window = struct {
    event_fn_data: ?*anyopaque,
    window: w.HWND,
    cursor: w.HCURSOR,
    text: bool = false,
    relative_mouse: bool = false,
    draw_available_ns: u32 = 0,
    draw_available_thread: std.Thread = undefined,
    tracking: bool = false,
    rect: w.RECT = .{ .left = 0, .top = 0, .right = 0, .bottom = 0 },
    surrogate: u16 = 0,
    left_shift: bool = false,
    right_shift: bool = false,
    left_control: bool = false,
    right_control: bool = false,
    left_alt: bool = false,
    right_alt: bool = false,
    international2: bool = false,
    international3: bool = false,
    international4: bool = false,
    input: []u8 = &.{},
    last_x: u16 = 0,
    last_y: u16 = 0,
    touch_bitmap: std.StaticBitSet(256) = .empty,
    touch_ids: std.AutoHashMapUnmanaged(u16, u8) = .empty,
    drop: if (build_options.drop) struct {
        target: DropTarget = undefined,
        callback: ?wio.Callback(wio.DropData),
    } else struct {},
    opengl: if (build_options.opengl) struct {
        dc: w.HDC = null,
    } else struct {} = .{},

    pub fn create(options: wio.CreateWindowOptions) !*Window {
        const title = try std.unicode.utf8ToUtf16LeAllocZ(internal.allocator, options.title);
        defer internal.allocator.free(title);
        const style: u32 = w.WS_OVERLAPPEDWINDOW;
        const size = clientToWindow(options.size, style);
        const window = w.CreateWindowExW(
            0,
            class_name,
            title.ptr,
            style,
            if (options.position) |position| position.x else w.CW_USEDEFAULT,
            if (options.position) |position| position.y else w.CW_USEDEFAULT,
            size.width,
            size.height,
            @ptrFromInt(options.parent),
            null,
            w.GetModuleHandleW(null),
            null,
        ) orelse return logLastError("CreateWindowExW");

        const self = try internal.allocator.create(Window);
        errdefer internal.allocator.destroy(self);
        self.* = .{
            .event_fn_data = options.event_fn_data,
            .window = window,
            .cursor = loadCursor(.default),
            .drop = if (build_options.drop) .{ .callback = options.drop_callback } else .{},
        };
        _ = w.SetWindowLongPtrW(window, w.GWLP_USERDATA, @bitCast(@intFromPtr(self)));

        const dpi = if (@backingInt(builtin.target.os.version_range.windows.min) >= @backingInt(std.Target.Os.WindowsVersion.win10_rs1))
            @as(f32, @floatFromInt(w.GetDpiForWindow(window)))
        else
            w.USER_DEFAULT_SCREEN_DPI;
        const scale = dpi / w.USER_DEFAULT_SCREEN_DPI;
        internal.sendEvent(self.event_fn_data, .{ .scale = scale });

        if (options.scale) |base| {
            const scaled = clientToWindow(options.size.multiply(scale / base), style);
            _ = w.SetWindowPos(window, null, 0, 0, scaled.width, scaled.height, w.SWP_NOMOVE | w.SWP_NOZORDER);
        }

        self.setMode(options.mode);

        if (build_options.drop) {
            self.drop.target = .{ .window = self };
            _ = w.RegisterDragDrop(window, &self.drop.target.interface);
        }

        if (build_options.opengl) {
            if (options.gl_options) |gl| {
                self.opengl.dc = w.GetDC(self.window);

                var format: i32 = undefined;
                var pfd: w.PIXELFORMATDESCRIPTOR = undefined;
                var valid_pfd = false;
                if (wgl.choosePixelFormatARB) |choosePixelFormatARB| {
                    var count: u32 = undefined;
                    if (choosePixelFormatARB(self.opengl.dc, &.{
                        0x2011, if (gl.doublebuffer) w.TRUE else w.FALSE,
                        0x2015, gl.red_bits,
                        0x2017, gl.green_bits,
                        0x2019, gl.blue_bits,
                        0x201B, gl.alpha_bits,
                        0x2022, gl.depth_bits,
                        0x2023, gl.stencil_bits,
                        0x2041, if (gl.samples != 0) 1 else 0,
                        0x2042, gl.samples,
                        0,
                    }, null, 1, &format, &count) == w.FALSE) return logLastError("wglChoosePixelFormatARB");
                    if (count == 1) {
                        if (w.DescribePixelFormat(self.opengl.dc, format, @sizeOf(w.PIXELFORMATDESCRIPTOR), &pfd) != 0) {
                            valid_pfd = true;
                        }
                    }
                }
                if (!valid_pfd) {
                    pfd = std.mem.zeroInit(w.PIXELFORMATDESCRIPTOR, .{
                        .nSize = @sizeOf(w.PIXELFORMATDESCRIPTOR),
                        .nVersion = 1,
                        .dwFlags = w.PFD_DRAW_TO_WINDOW | w.PFD_SUPPORT_OPENGL | if (gl.doublebuffer) w.PFD_DOUBLEBUFFER else 0,
                        .iPixelType = w.PFD_TYPE_RGBA,
                        .cColorBits = gl.red_bits + gl.green_bits + gl.blue_bits,
                        .cAlphaBits = gl.alpha_bits,
                        .cDepthBits = gl.depth_bits,
                        .cStencilBits = gl.stencil_bits,
                    });
                    format = w.ChoosePixelFormat(self.opengl.dc, &pfd);
                    if (format == 0) return logLastError("ChoosePixelFormat");
                }
                _ = w.SetPixelFormat(self.opengl.dc, format, &pfd);
            }
        }

        return self;
    }

    pub fn destroy(self: *Window) void {
        self.disableDrawAvailableEvents();
        if (build_options.opengl) {
            _ = w.ReleaseDC(self.window, self.opengl.dc);
        }
        if (build_options.drop) {
            _ = w.RevokeDragDrop(self.window);
        }
        _ = w.DestroyWindow(self.window);
        self.touch_ids.deinit(internal.allocator);
        internal.allocator.free(self.input);
        internal.allocator.destroy(self);
    }

    pub fn enableTextInput(self: *Window, _: wio.TextInputOptions) void {
        self.text = true;
    }

    pub fn disableTextInput(self: *Window) void {
        self.text = false;
    }

    pub fn enableRelativeMouse(self: *Window, _: wio.RelativeMouseOptions) void {
        self.relative_mouse = true;
        enableRawMouse();
        self.clipCursor();

        // trigger WM_SETCURSOR
        var pos: w.POINT = undefined;
        _ = w.GetCursorPos(&pos);
        _ = w.SetCursorPos(pos.x, pos.y);
    }

    pub fn disableRelativeMouse(self: *Window) void {
        self.relative_mouse = false;
        _ = w.ClipCursor(null);

        // trigger WM_SETCURSOR
        var pos: w.POINT = undefined;
        _ = w.GetCursorPos(&pos);
        _ = w.SetCursorPos(pos.x, pos.y);
    }

    pub fn enableDrawAvailableEvents(self: *Window) void {
        if (self.draw_available_ns == 0) {
            self.draw_available_ns = self.getDrawAvailableNs();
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
        const title_w = std.unicode.utf8ToUtf16LeAllocZ(internal.allocator, title) catch return;
        defer internal.allocator.free(title_w);
        _ = w.SetWindowTextW(self.window, title_w);
    }

    pub fn setMode(self: *Window, mode: wio.WindowMode) void {
        switch (mode) {
            .normal, .maximized => {
                if (self.isFullscreen()) {
                    _ = w.SetWindowLongPtrW(self.window, w.GWL_STYLE, w.WS_OVERLAPPEDWINDOW);
                    _ = w.SetWindowPos(
                        self.window,
                        null,
                        self.rect.left,
                        self.rect.top,
                        self.rect.right - self.rect.left,
                        self.rect.bottom - self.rect.top,
                        w.SWP_FRAMECHANGED | w.SWP_NOZORDER,
                    );
                }
            },
            .fullscreen => {
                const monitor = w.MonitorFromWindow(self.window, w.MONITOR_DEFAULTTONEAREST);
                var info: w.MONITORINFO = undefined;
                info.cbSize = @sizeOf(w.MONITORINFO);
                _ = w.GetMonitorInfoW(monitor, &info);
                _ = w.SetWindowLongPtrW(self.window, w.GWL_STYLE, @bitCast(@as(usize, w.WS_POPUP)));
                _ = w.SetWindowPos(
                    self.window,
                    null,
                    info.rcMonitor.left,
                    info.rcMonitor.top,
                    info.rcMonitor.right - info.rcMonitor.left,
                    info.rcMonitor.bottom - info.rcMonitor.top,
                    w.SWP_FRAMECHANGED | w.SWP_NOZORDER,
                );
            },
        }

        switch (mode) {
            .normal, .fullscreen => _ = w.ShowWindow(self.window, w.SW_RESTORE),
            .maximized => _ = w.ShowWindow(self.window, w.SW_MAXIMIZE),
        }
    }

    pub fn setPosition(self: *Window, position: wio.Position) void {
        _ = w.SetWindowPos(self.window, null, position.x, position.y, 0, 0, w.SWP_NOSIZE | w.SWP_NOZORDER);
    }

    pub fn setSize(self: *Window, size: wio.Size) void {
        const style: u32 = @bitCast(@as(i32, @truncate(w.GetWindowLongPtrW(self.window, w.GWL_STYLE))));
        const window_size = clientToWindow(size, style);
        _ = w.SetWindowPos(self.window, null, 0, 0, window_size.width, window_size.height, w.SWP_NOMOVE | w.SWP_NOZORDER);
    }

    pub fn setParent(self: *Window, parent: usize) void {
        _ = w.SetParent(self.window, @ptrFromInt(parent));
    }

    pub fn setCursor(self: *Window, shape: wio.Cursor) void {
        self.cursor = loadCursor(shape);

        // trigger WM_SETCURSOR
        var pos: w.POINT = undefined;
        _ = w.GetCursorPos(&pos);
        _ = w.SetCursorPos(pos.x, pos.y);
    }

    pub fn minimize(self: *Window) void {
        _ = w.ShowWindow(self.window, w.SW_MINIMIZE);
    }

    pub fn requestAttention(self: *Window) void {
        _ = w.FlashWindow(self.window, w.TRUE);
    }

    pub fn setClipboardText(_: *Window, text: []const u8) void {
        if (w.OpenClipboard(null) == 0) return;
        defer _ = w.CloseClipboard();
        const text_w = std.unicode.utf8ToUtf16LeAlloc(internal.allocator, text) catch return;
        defer internal.allocator.free(text_w);
        const mem = w.GlobalAlloc(w.GMEM_MOVEABLE, (text_w.len + 1) * @sizeOf(u16)) orelse return;
        const buf: [*]u16 = @ptrCast(@alignCast(w.GlobalLock(mem) orelse {
            _ = w.GlobalFree(mem);
            return;
        }));
        @memcpy(buf, text_w);
        buf[text_w.len] = 0;
        _ = w.GlobalUnlock(mem);
        if (w.SetClipboardData(w.CF_UNICODETEXT, buf) == null) {
            _ = w.GlobalFree(mem);
        }
    }

    pub fn getClipboardText(_: *Window, callback: wio.Callback([]const u8)) void {
        if (w.OpenClipboard(null) == 0) return;
        defer _ = w.CloseClipboard();
        const mem = w.GetClipboardData(w.CF_UNICODETEXT) orelse return;
        const text_w: [*:0]const u16 = @ptrCast(@alignCast(w.GlobalLock(mem) orelse return));
        defer _ = w.GlobalUnlock(mem);
        const text = std.unicode.utf16LeToUtf8Alloc(internal.allocator, std.mem.sliceTo(text_w, 0)) catch return;
        defer internal.allocator.free(text);
        callback.function(callback.data, text);
    }

    pub fn createFramebuffer(_: *Window, size: wio.Size) !Framebuffer {
        if (size.width == 0 or size.height == 0) return .{ .dc = null, .bitmap = null, .pixels = &.{}, .size = size };

        const dc = w.CreateCompatibleDC(null) orelse return logLastError("CreateCompatibleDC");
        errdefer _ = w.DeleteDC(dc);

        var info = std.mem.zeroes(w.BITMAPINFO);
        info.bmiHeader.biSize = @sizeOf(w.BITMAPINFOHEADER);
        info.bmiHeader.biWidth = size.width;
        info.bmiHeader.biHeight = -@as(i32, size.height);
        info.bmiHeader.biPlanes = 1;
        info.bmiHeader.biBitCount = 32;
        info.bmiHeader.biCompression = w.BI_RGB;

        var bits: ?*anyopaque = null;
        const bitmap = w.CreateDIBSection(dc, &info, w.DIB_RGB_COLORS, &bits, null, 0) orelse return logLastError("CreateDIBSection");
        errdefer _ = w.DeleteObject(bitmap);
        _ = w.SelectObject(dc, bitmap);

        const pixel_count = @as(usize, size.width) * @as(usize, size.height);
        const pixels: [*]u32 = @ptrCast(@alignCast(bits.?));

        return .{
            .dc = dc,
            .bitmap = bitmap,
            .pixels = pixels[0..pixel_count],
            .size = size,
        };
    }

    pub fn presentFramebuffer(self: *Window, framebuffer: *Framebuffer, options: wio.PresentFramebufferOptions) void {
        const x, const y, const width, const height = if (options.damage_rect) |rect|
            .{ rect.origin.x, rect.origin.y, rect.size.width, rect.size.height }
        else
            .{ 0, 0, framebuffer.size.width, framebuffer.size.height };

        const dc = w.GetDC(self.window);
        defer _ = w.ReleaseDC(self.window, dc);
        _ = w.BitBlt(dc, x, y, width, height, framebuffer.dc, x, y, w.SRCCOPY);
    }

    pub fn glCreateContext(self: *Window, options: wio.GlCreateContextOptions) !GlContext {
        return .{
            .rc = if (wgl.createContextAttribsARB) |createContextAttribsARB|
                createContextAttribsARB(
                    self.opengl.dc,
                    if (options.share) |share| share.backend.rc else null,
                    &[_]i32{
                        0x2091, options.options.major_version,
                        0x2092, options.options.minor_version,
                        0x2094, @as(i32, if (options.options.debug) 1 else 0) | @as(i32, if (options.options.forward_compatible) 2 else 0),
                        0x9126, if (options.options.profile == .core) 1 else 2,
                        0,
                    },
                ) orelse return logLastError("wglCreateContextAttribsARB")
            else if (options.share == null)
                w.wglCreateContext(self.opengl.dc) orelse return logLastError("wglCreateContext")
            else
                return error.UnsupportedContextOptions,
        };
    }

    pub fn glMakeContextCurrent(self: *Window, context: GlContext) void {
        _ = w.wglMakeCurrent(self.opengl.dc, context.rc);
    }

    pub fn glSwapBuffers(self: *Window) void {
        _ = w.SwapBuffers(self.opengl.dc);
    }

    pub fn glSwapInterval(_: Window, interval: i32) void {
        if (wgl.swapIntervalEXT) |swapIntervalEXT| {
            _ = swapIntervalEXT(interval);
        }
    }

    pub fn vkCreateSurface(self: Window, instance: usize, allocation_callbacks: ?*const anyopaque, surface: *u64) i32 {
        const VkWin32SurfaceCreateInfoKHR = extern struct {
            sType: i32 = 1000009000,
            pNext: ?*const anyopaque = null,
            flags: u32 = 0,
            hinstance: w.HINSTANCE,
            hwnd: w.HWND,
        };

        const vkCreateWin32SurfaceKHR: *const fn (usize, *const VkWin32SurfaceCreateInfoKHR, ?*const anyopaque, *u64) callconv(.winapi) i32 =
            @ptrCast(vkGetInstanceProcAddr(instance, "vkCreateWin32SurfaceKHR"));

        return vkCreateWin32SurfaceKHR(
            instance,
            &.{
                .hinstance = w.GetModuleHandleW(null),
                .hwnd = self.window,
            },
            allocation_callbacks,
            surface,
        );
    }

    fn getDrawAvailableNs(self: *Window) u32 {
        var hz: u32 = 60;
        var info: w.MONITORINFOEXW = undefined;
        info.monitorInfo.cbSize = @sizeOf(w.MONITORINFOEXW);
        if (w.GetMonitorInfoW(w.MonitorFromWindow(self.window, w.MONITOR_DEFAULTTONEAREST), &info.monitorInfo) != 0) {
            var mode: w.DEVMODEW = undefined;
            mode.dmSize = @sizeOf(w.DEVMODEW);
            if (w.EnumDisplaySettingsW(&info.szDevice, w.ENUM_CURRENT_SETTINGS, &mode) != 0) {
                hz = mode.dmDisplayFrequency;
            }
        }
        return std.time.ns_per_s / hz;
    }

    fn isFullscreen(self: *Window) bool {
        return (w.GetWindowLongPtrW(self.window, w.GWL_STYLE) & w.WS_OVERLAPPEDWINDOW != w.WS_OVERLAPPEDWINDOW);
    }

    fn clipCursor(self: *Window) void {
        var rect: w.RECT = undefined;
        _ = w.GetClientRect(self.window, &rect);
        _ = w.MapWindowPoints(self.window, w.HWND_DESKTOP, @ptrCast(&rect), 2);
        _ = w.ClipCursor(&rect);
    }
};

pub const Framebuffer = struct {
    dc: w.HDC,
    bitmap: w.HBITMAP,
    pixels: []u32,
    size: wio.Size,

    pub fn destroy(self: *Framebuffer) void {
        _ = w.DeleteObject(self.bitmap);
        _ = w.DeleteDC(self.dc);
    }

    pub fn setPixel(self: *Framebuffer, x: usize, y: usize, rgb: u32) void {
        std.mem.writeInt(u32, std.mem.asBytes(&self.pixels[y * self.size.width + x]), rgb, .little);
    }
};

pub const GlContext = struct {
    rc: w.HGLRC,

    pub fn destroy(self: GlContext) void {
        _ = w.wglDeleteContext(self.rc);
    }
};

pub fn glGetProcAddress(name: [*:0]const u8) ?*const anyopaque {
    return w.wglGetProcAddress(name) orelse w.GetProcAddress(w.GetModuleHandleW(w.L("opengl32.dll")), name);
}

pub fn glReleaseCurrentContext() void {
    _ = w.wglMakeCurrent(null, null);
}

pub var vkGetInstanceProcAddr: *const fn (usize, [*:0]const u8) callconv(.winapi) ?*const fn () void = undefined;

pub fn getRequiredVulkanInstanceExtensions() []const [*:0]const u8 {
    return &.{ "VK_KHR_surface", "VK_KHR_win32_surface" };
}

pub const JoystickDeviceIterator = struct {
    joysticks: @TypeOf(joysticks).KeyIterator,
    xinput: @TypeOf(xinput).Iterator(.{}),

    pub fn init() JoystickDeviceIterator {
        return .{ .joysticks = joysticks.keyIterator(), .xinput = xinput.iterator(.{}) };
    }

    pub fn deinit(_: *JoystickDeviceIterator) void {}

    pub fn next(self: *JoystickDeviceIterator) ?JoystickDevice {
        return if (self.joysticks.next()) |key_ptr|
            .{ .rawinput = key_ptr.* }
        else if (self.xinput.next()) |index|
            .{ .xinput = @intCast(index) }
        else
            null;
    }
};

pub const JoystickDevice = union(enum) {
    rawinput: w.HANDLE,
    xinput: u2,

    pub fn release(_: JoystickDevice) void {}

    pub fn open(self: JoystickDevice) !*Joystick {
        const joystick = try internal.allocator.create(Joystick);
        errdefer internal.allocator.destroy(joystick);
        switch (self) {
            .rawinput => |device| {
                const info = joysticks.getPtr(device) orelse return error.Unexpected;
                if (info.joystick) |_| return error.Unexpected;

                var preparsed_size: u32 = undefined;
                if (w.GetRawInputDeviceInfoW(device, w.RIDI_PREPARSEDDATA, null, &preparsed_size) < 0) return error.Unexpected;
                const preparsed = try internal.allocator.alloc(u8, preparsed_size);
                errdefer internal.allocator.free(preparsed);
                if (w.GetRawInputDeviceInfoW(device, w.RIDI_PREPARSEDDATA, preparsed.ptr, &preparsed_size) < 0) return error.Unexpected;

                var caps: w.HIDP_CAPS = undefined;
                if (w.HidP_GetCaps(@bitCast(@intFromPtr(preparsed.ptr)), &caps) != w.HIDP_STATUS_SUCCESS) return error.Unexpected;

                var value_caps_len = caps.NumberInputValueCaps;
                const value_caps = try internal.allocator.alloc(w.HIDP_VALUE_CAPS, value_caps_len);
                errdefer internal.allocator.free(value_caps);
                if (w.HidP_GetValueCaps(w.HidP_Input, value_caps.ptr, &value_caps_len, @bitCast(@intFromPtr(preparsed.ptr))) != w.HIDP_STATUS_SUCCESS) return error.Unexpected;

                var button_caps_len = caps.NumberInputButtonCaps;
                const button_caps = try internal.allocator.alloc(w.HIDP_BUTTON_CAPS, button_caps_len);
                defer internal.allocator.free(button_caps);
                if (w.HidP_GetButtonCaps(w.HidP_Input, button_caps.ptr, &button_caps_len, @bitCast(@intFromPtr(preparsed.ptr))) != w.HIDP_STATUS_SUCCESS) return error.Unexpected;

                const data_len = w.HidP_MaxDataListLength(w.HidP_Input, @bitCast(@intFromPtr(preparsed.ptr)));
                const data = try internal.allocator.alloc(w.HIDP_DATA, data_len);
                errdefer internal.allocator.free(data);

                const indices = try internal.allocator.alloc(RawInputJoystick.DataIndex, data_len);
                errdefer internal.allocator.free(indices);
                @memset(indices, .none);

                var axis_count: u16 = 0;
                var hat_count: u16 = 0;
                for (value_caps, 0..) |cap, cap_index| {
                    const min = if (cap.IsRange == w.TRUE) cap.Anonymous.Range.DataIndexMin else cap.Anonymous.NotRange.DataIndex;
                    const max = (if (cap.IsRange == w.TRUE) cap.Anonymous.Range.DataIndexMax else cap.Anonymous.NotRange.DataIndex) + 1;
                    for (min..max) |i| {
                        const usage = if (cap.IsRange == w.TRUE) cap.Anonymous.Range.UsageMin + i else cap.Anonymous.NotRange.Usage;
                        switch (cap.UsagePage) {
                            w.HID_USAGE_PAGE_GENERIC => {
                                switch (usage) {
                                    w.HID_USAGE_GENERIC_HATSWITCH => {
                                        indices[i] = .{ .hat = hat_count };
                                        hat_count += 1;
                                        continue;
                                    },
                                    w.HID_USAGE_GENERIC_X,
                                    w.HID_USAGE_GENERIC_Y,
                                    w.HID_USAGE_GENERIC_Z,
                                    w.HID_USAGE_GENERIC_RX,
                                    w.HID_USAGE_GENERIC_RY,
                                    w.HID_USAGE_GENERIC_RZ,
                                    w.HID_USAGE_GENERIC_SLIDER,
                                    w.HID_USAGE_GENERIC_DIAL,
                                    w.HID_USAGE_GENERIC_WHEEL,
                                    => {},
                                    else => continue,
                                }
                            },
                            else => continue,
                        }
                        indices[i] = .{
                            .axis = .{
                                .index = axis_count,
                                .caps_index = @intCast(cap_index),
                            },
                        };
                        axis_count += 1;
                    }
                }

                var button_count: u16 = 0;
                for (button_caps) |cap| {
                    const min = if (cap.IsRange == w.TRUE) cap.Anonymous.Range.DataIndexMin else cap.Anonymous.NotRange.DataIndex;
                    const max = (if (cap.IsRange == w.TRUE) cap.Anonymous.Range.DataIndexMax else cap.Anonymous.NotRange.DataIndex) + 1;
                    for (min..max) |i| {
                        indices[i] = .{ .button = button_count };
                        button_count += 1;
                    }
                }

                const axes = try internal.allocator.alloc(u16, axis_count);
                errdefer internal.allocator.free(axes);
                @memset(axes, 0xFFFF / 2);

                const hats = try internal.allocator.alloc(wio.Hat, hat_count);
                errdefer internal.allocator.free(hats);
                @memset(hats, .{});

                const buttons = try internal.allocator.alloc(bool, button_count);
                errdefer internal.allocator.free(buttons);
                @memset(buttons, false);

                joystick.* = .{
                    .rawinput = .{
                        .device = device,
                        .preparsed = preparsed,
                        .value_caps = value_caps,
                        .data = data,
                        .indices = indices,
                        .axes = axes,
                        .hats = hats,
                        .buttons = buttons,
                    },
                };
                info.joystick = &joystick.rawinput;
                return joystick;
            },
            .xinput => |index| {
                joystick.* = .{ .xinput = .{ .index = index } };
                return joystick;
            },
        }
    }

    pub fn getId(self: JoystickDevice, allocator: std.mem.Allocator) ![]u8 {
        switch (self) {
            .rawinput => |device| {
                const info = joysticks.get(device) orelse return error.Unexpected;
                return std.unicode.utf16LeToUtf8Alloc(allocator, info.interface[0 .. info.interface.len - 1]);
            },
            .xinput => return allocator.dupe(u8, "xinput"),
        }
    }

    pub fn getName(self: JoystickDevice, allocator: std.mem.Allocator) ![]u8 {
        switch (self) {
            .rawinput => |device| {
                const info = joysticks.get(device) orelse return error.Unexpected;
                const collection = w.CreateFileW(info.interface.ptr, 0, w.FILE_SHARE_READ | w.FILE_SHARE_WRITE, null, w.OPEN_EXISTING, 0, null) orelse return error.Unexpected;
                defer std.os.windows.CloseHandle(collection);
                var product: [2046]u16 = undefined;
                product[0] = 0;
                if (w.HidD_GetProductString(collection, &product, product.len * @sizeOf(u16)) == w.FALSE) return error.Unexpected;
                return std.unicode.utf16LeToUtf8Alloc(allocator, std.mem.sliceTo(&product, 0));
            },
            .xinput => return allocator.dupe(u8, "Xbox Controller"),
        }
    }
};

pub const Joystick = union(enum) {
    rawinput: RawInputJoystick,
    xinput: XInputJoystick,

    pub fn close(self: *Joystick) void {
        switch (self.*) {
            inline else => |*joystick| joystick.close(),
        }
        internal.allocator.destroy(self);
    }

    pub fn poll(self: *Joystick) ?wio.JoystickState {
        switch (self.*) {
            inline else => |*joystick| return joystick.poll(),
        }
    }
};

const RawInputJoystick = struct {
    device: w.HANDLE,
    preparsed: []u8,
    value_caps: []w.HIDP_VALUE_CAPS,
    data: []w.HIDP_DATA,
    indices: []DataIndex,
    axes: []u16,
    hats: []wio.Hat,
    buttons: []bool,
    disconnected: bool = false,

    const DataIndex = union(enum) {
        none: void,
        axis: struct {
            index: u16,
            caps_index: u16,
        },
        hat: u16,
        button: u16,
    };

    pub fn close(self: *RawInputJoystick) void {
        if (joysticks.getPtr(self.device)) |info| {
            info.joystick = null;
        }
        internal.allocator.free(self.buttons);
        internal.allocator.free(self.hats);
        internal.allocator.free(self.axes);
        internal.allocator.free(self.indices);
        internal.allocator.free(self.data);
        internal.allocator.free(self.value_caps);
        internal.allocator.free(self.preparsed);
    }

    pub fn poll(self: *RawInputJoystick) ?wio.JoystickState {
        return if (!self.disconnected) .{ .axes = self.axes, .hats = self.hats, .buttons = self.buttons } else null;
    }
};

const XInputJoystick = struct {
    index: u2,
    axes: [6]u16 = undefined,
    hats: [1]wio.Hat = undefined,
    buttons: [10]bool = undefined,

    pub fn close(_: *XInputJoystick) void {}

    pub fn poll(self: *XInputJoystick) ?wio.JoystickState {
        var state: w.XINPUT_STATE = undefined;
        if (w.XInputGetState(self.index, &state) != w.ERROR_SUCCESS) return null;

        self.axes[0] = @bitCast(state.Gamepad.sThumbLX +% -0x8000);
        self.axes[1] = @bitCast(-(state.Gamepad.sThumbLY -% 0x7FFF));
        self.axes[2] = @bitCast(state.Gamepad.sThumbRX +% -0x8000);
        self.axes[3] = @bitCast(-(state.Gamepad.sThumbRY -% 0x7FFF));
        self.axes[4] = @as(u16, state.Gamepad.bLeftTrigger) * 0x80 + 0x8000;
        self.axes[5] = @as(u16, state.Gamepad.bRightTrigger) * 0x80 + 0x8000;

        self.hats[0] = .{
            .up = (state.Gamepad.wButtons & w.XINPUT_GAMEPAD_DPAD_UP != 0),
            .right = (state.Gamepad.wButtons & w.XINPUT_GAMEPAD_DPAD_RIGHT != 0),
            .down = (state.Gamepad.wButtons & w.XINPUT_GAMEPAD_DPAD_DOWN != 0),
            .left = (state.Gamepad.wButtons & w.XINPUT_GAMEPAD_DPAD_LEFT != 0),
        };

        const button_masks = [_]u16{
            w.XINPUT_GAMEPAD_A,
            w.XINPUT_GAMEPAD_B,
            w.XINPUT_GAMEPAD_X,
            w.XINPUT_GAMEPAD_Y,
            w.XINPUT_GAMEPAD_LEFT_SHOULDER,
            w.XINPUT_GAMEPAD_RIGHT_SHOULDER,
            w.XINPUT_GAMEPAD_BACK,
            w.XINPUT_GAMEPAD_START,
            w.XINPUT_GAMEPAD_LEFT_THUMB,
            w.XINPUT_GAMEPAD_RIGHT_THUMB,
        };
        for (&self.buttons, button_masks) |*button, mask| {
            button.* = (state.Gamepad.wButtons & mask != 0);
        }

        return .{ .axes = &self.axes, .hats = &self.hats, .buttons = &self.buttons };
    }
};

pub const AudioDeviceIterator = struct {
    devices: ?*w.IMMDeviceCollection = null,
    count: u32 = 0,
    index: u32 = 0,

    pub fn init(mode: wio.AudioDeviceType) AudioDeviceIterator {
        var result = AudioDeviceIterator{};
        if (SUCCEED(mm_device_enumerator.EnumAudioEndpoints(if (mode == .output) w.EDataFlow_eRender else w.EDataFlow_eCapture, w.DEVICE_STATE_ACTIVE, @ptrCast(&result.devices)), "EnumAudioEndpoints")) {
            SUCCEED(result.devices.?.GetCount(&result.count), "IMMDeviceCollection::GetCount") catch {};
        } else |_| {}
        return result;
    }

    pub fn deinit(self: *AudioDeviceIterator) void {
        if (self.devices) |devices| _ = devices.Release();
    }

    pub fn next(self: *AudioDeviceIterator) ?AudioDevice {
        if (self.index == self.count) return null;
        var device: *w.IMMDevice = undefined;
        SUCCEED(self.devices.?.Item(self.index, @ptrCast(&device)), "IMMDeviceCollection::Item") catch return null;
        self.index += 1;
        return .{ .device = device };
    }
};

pub const AudioDevice = struct {
    device: *w.IMMDevice,

    pub fn release(self: AudioDevice) void {
        _ = self.device.Release();
    }

    pub fn openOutput(self: AudioDevice, callback: wio.Callback([]f32), format: wio.AudioFormat) !*AudioOutput {
        return self.openAudioClient(format, &w.IID_IAudioRenderClient, .{ .write = callback }, AudioClient.outputThread);
    }

    pub fn openInput(self: AudioDevice, callback: wio.Callback([]const f32), format: wio.AudioFormat) !*AudioInput {
        return self.openAudioClient(format, &w.IID_IAudioCaptureClient, .{ .read = callback }, AudioClient.inputThread);
    }

    fn openAudioClient(self: AudioDevice, format: wio.AudioFormat, guid: *const w.GUID, callback: AudioClient.Callback, threadFn: fn (*AudioClient) void) !*AudioClient {
        // device change notification does not guarantee it is configured, so make multiple attempts in case of AUDCLNT_E_DEVICE_INVALIDATED
        var attempt: u8 = 1;
        const max_attempts = 2;
        while (true) {
            if (self.openAudioClientInner(format, guid, callback, threadFn)) |client| {
                return client;
            } else |err| {
                if (attempt < max_attempts) {
                    attempt += 1;
                } else {
                    return err;
                }
            }
        }
    }

    fn openAudioClientInner(self: AudioDevice, format: wio.AudioFormat, guid: *const w.GUID, callback: AudioClient.Callback, threadFn: fn (*AudioClient) void) !*AudioClient {
        var client: *w.IAudioClient = undefined;
        try SUCCEED(self.device.Activate(&w.IID_IAudioClient, w.CLSCTX_ALL, null, @ptrCast(&client)), "IMMDevice::Activate");
        errdefer _ = client.Release();

        const block_align = format.channels * @sizeOf(f32);
        const waveformat = w.WAVEFORMATEX{
            .wFormatTag = w.WAVE_FORMAT_IEEE_FLOAT,
            .nChannels = format.channels,
            .nSamplesPerSec = format.sample_rate,
            .nAvgBytesPerSec = format.sample_rate * block_align,
            .nBlockAlign = block_align,
            .wBitsPerSample = @bitSizeOf(f32),
            .cbSize = 0,
        };
        try SUCCEED(client.Initialize(w.AUDCLNT_SHAREMODE_SHARED, w.AUDCLNT_STREAMFLAGS_EVENTCALLBACK | w.AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM | w.AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY, 0, 0, &waveformat, null), "IAudioClient::Initialize");

        const event = w.CreateEventW(null, w.FALSE, w.FALSE, null) orelse return logLastError("CreateEventW");
        errdefer std.os.windows.CloseHandle(event);
        try SUCCEED(client.SetEventHandle(event), "IAudioClient::SetEventHandle");

        var service: *w.IUnknown = undefined;
        try SUCCEED(client.GetService(guid, @ptrCast(&service)), "IAudioClient::GetService");
        errdefer _ = service.Release();

        try SUCCEED(client.Start(), "IAudioClient::Start");

        const result = try internal.allocator.create(AudioClient);
        errdefer internal.allocator.destroy(result);
        result.* = .{
            .thread = undefined,
            .client = client,
            .event = event,
            .channels = format.channels,
            .service = service,
            .callback = callback,
        };
        result.thread = try std.Thread.spawn(.{}, threadFn, .{result});
        return result;
    }

    pub fn getId(self: AudioDevice, allocator: std.mem.Allocator) ![]u8 {
        var id: [*:0]u16 = undefined;
        try SUCCEED(self.device.GetId(@ptrCast(&id)), "IMMDevice::GetID");
        defer w.CoTaskMemFree(id);
        return std.unicode.utf16LeToUtf8Alloc(allocator, std.mem.sliceTo(id, 0));
    }

    pub fn getName(self: AudioDevice, allocator: std.mem.Allocator) ![]u8 {
        var properties: *w.IPropertyStore = undefined;
        try SUCCEED(self.device.OpenPropertyStore(w.STGM_READ, @ptrCast(&properties)), "IMMDevice::OpenPropertyStore");
        defer _ = properties.Release();

        var variant: w.PROPVARIANT = undefined;
        try SUCCEED(properties.GetValue(&w.PKEY_Device_FriendlyName, &variant), "IPropertyStore::GetValue");
        defer _ = w.PropVariantClear(&variant);

        return if (variant.Anonymous.Anonymous.vt == w.VT_LPWSTR)
            std.unicode.utf16LeToUtf8Alloc(allocator, std.mem.sliceTo(variant.Anonymous.Anonymous.Anonymous.pwszVal, 0))
        else
            "";
    }
};

const AudioClient = struct {
    thread: std.Thread,
    client: *w.IAudioClient,
    service: *w.IUnknown,
    callback: Callback,
    event: w.HANDLE,
    channels: u16,
    stop: std.atomic.Value(bool) = .init(false),

    const Callback = union {
        write: wio.Callback([]f32),
        read: wio.Callback([]const f32),
    };

    pub fn close(self: *AudioOutput) void {
        self.stop.store(true, .unordered);
        self.thread.join();

        std.os.windows.CloseHandle(self.event.?);
        _ = self.service.Release();
        _ = self.client.Release();
        internal.allocator.destroy(self);
    }

    fn outputThread(self: *AudioClient) void {
        const render_client: *w.IAudioRenderClient = @ptrCast(self.service);

        var size: u32 = undefined;
        SUCCEED(self.client.GetBufferSize(&size), "IAudioClient::GetBufferSize") catch return;

        while (!self.stop.load(.unordered)) {
            _ = w.WaitForSingleObject(self.event, w.INFINITE);

            var used: u32 = undefined;
            SUCCEED(self.client.GetCurrentPadding(&used), "IAudioClient::GetCurrentPadding") catch break;
            const available = size - used;

            var buffer: [*]f32 = undefined;
            SUCCEED(render_client.GetBuffer(available, @ptrCast(&buffer)), "IAudioRenderClient::GetBuffer") catch break;
            self.callback.write.call(buffer[0 .. available * self.channels]);
            SUCCEED(render_client.ReleaseBuffer(available, 0), "IAudioRenderClient::ReleaseBuffer") catch break;
        }
    }

    fn inputThread(self: *AudioClient) void {
        const capture_client: *w.IAudioCaptureClient = @ptrCast(self.service);

        while (!self.stop.load(.unordered)) {
            _ = w.WaitForSingleObject(self.event, w.INFINITE);

            var count: u32 = undefined;
            SUCCEED(self.client.GetCurrentPadding(&count), "IAudioClient::GetCurrentPadding") catch break;

            var buffer: [*]f32 = undefined;
            var flags: u32 = undefined;
            SUCCEED(capture_client.GetBuffer(@ptrCast(&buffer), &count, &flags, null, null), "IAudioCaptureClient::GetBuffer") catch break;
            self.callback.read.call(buffer[0 .. count * self.channels]);
            SUCCEED(capture_client.ReleaseBuffer(count), "IAudioCaptureClient::ReleaseBuffer") catch break;
        }
    }
};

pub const AudioOutput = AudioClient;
pub const AudioInput = AudioClient;

const MMNotificationClient = struct {
    interface: w.IMMNotificationClient = .{ .lpVtbl = &.{
        .QueryInterface = QueryInterface,
        .AddRef = AddRef,
        .Release = Release,
        .OnDeviceStateChanged = OnDeviceStateChanged,
        .OnDeviceAdded = OnDeviceAdded,
        .OnDeviceRemoved = OnDeviceRemoved,
        .OnDefaultDeviceChanged = OnDefaultDeviceChanged,
        .OnPropertyValueChanged = OnPropertyValueChanged,
    } },
    mutex: std.Io.Mutex = .init,
    default_output: ?*w.IMMDevice = null,
    default_input: ?*w.IMMDevice = null,

    fn QueryInterface(_: *w.IMMNotificationClient, _: [*c]const w.GUID, _: [*c]?*anyopaque) callconv(.winapi) w.HRESULT {
        return w.E_NOINTERFACE;
    }

    fn AddRef(_: *w.IMMNotificationClient) callconv(.winapi) u32 {
        return 1;
    }

    fn Release(_: *w.IMMNotificationClient) callconv(.winapi) u32 {
        return 1;
    }

    fn OnDeviceStateChanged(_: *w.IMMNotificationClient, _: [*c]const u16, _: u32) callconv(.winapi) w.HRESULT {
        return w.S_OK;
    }

    fn OnDeviceAdded(_: *w.IMMNotificationClient, _: [*c]const u16) callconv(.winapi) w.HRESULT {
        return w.S_OK;
    }

    fn OnDeviceRemoved(_: *w.IMMNotificationClient, _: [*c]const u16) callconv(.winapi) w.HRESULT {
        return w.S_OK;
    }

    fn OnDefaultDeviceChanged(_: *w.IMMNotificationClient, flow: i32, role: i32, id: [*c]const u16) callconv(.winapi) w.HRESULT {
        if (role == w.eConsole) {
            const maybe_device = if (flow == w.EDataFlow_eRender and internal.audioDefaultOutputFn != null)
                &mm_notification_client.default_output
            else if (flow == w.EDataFlow_eCapture and internal.audioDefaultInputFn != null)
                &mm_notification_client.default_input
            else
                null;

            if (maybe_device) |device| {
                mm_notification_client.mutex.lockUncancelable(internal.io);
                if (device.*) |old| {
                    _ = old.Release();
                    device.* = null;
                }
                if (id) |_| {
                    SUCCEED(mm_device_enumerator.GetDevice(id, @ptrCast(device)), "IMMDeviceEnumerator::GetDevice") catch {};
                }
                mm_notification_client.mutex.unlock(internal.io);
            }
        }
        return w.S_OK;
    }

    fn OnPropertyValueChanged(_: *w.IMMNotificationClient, _: [*c]const u16, _: w.PROPERTYKEY) callconv(.winapi) w.HRESULT {
        return w.S_OK;
    }
};

fn clientToWindow(size: wio.Size, style: u32) wio.Size {
    var rect = w.RECT{
        .left = 0,
        .top = 0,
        .right = size.width,
        .bottom = size.height,
    };
    _ = w.AdjustWindowRect(&rect, style, w.FALSE);
    return .{ .width = @intCast(rect.right - rect.left), .height = @intCast(rect.bottom - rect.top) };
}

fn loadCursor(shape: wio.Cursor) w.HCURSOR {
    return w.LoadCursorW(null, switch (shape) {
        .default => w.IDC_ARROW,
        .none => return null,
        .help => w.IDC_HELP,
        .pointer => w.IDC_HAND,
        .progress => w.IDC_APPSTARTING,
        .wait => w.IDC_WAIT,
        .cell, .crosshair => w.IDC_CROSS,
        .text, .vertical_text => w.IDC_IBEAM,
        .not_allowed, .no_drop => w.IDC_NO,
        .ns_resize, .n_resize, .s_resize, .row_resize => w.IDC_SIZENS,
        .ew_resize, .e_resize, .w_resize, .col_resize => w.IDC_SIZEWE,
        .nesw_resize, .ne_resize, .sw_resize => w.IDC_SIZENESW,
        .nwse_resize, .nw_resize, .se_resize => w.IDC_SIZENWSE,
        .all_scroll => w.IDC_SIZEALL,
        else => w.IDC_ARROW,
    });
}

var raw_mouse_enabled = false;

fn enableRawMouse() void {
    if (!raw_mouse_enabled) {
        var mouse = w.RAWINPUTDEVICE{
            .usUsagePage = w.HID_USAGE_PAGE_GENERIC,
            .usUsage = w.HID_USAGE_GENERIC_MOUSE,
            .dwFlags = 0,
            .hwndTarget = null,
        };
        if (w.RegisterRawInputDevices(&mouse, 1, @sizeOf(w.RAWINPUTDEVICE)) == w.FALSE) {
            logLastError("RegisterRawInputDevices") catch {};
        } else {
            raw_mouse_enabled = true;
        }
    }
}

fn drawAvailableThread(window: *Window) void {
    while (window.draw_available_ns > 0) {
        _ = w.PostMessageW(window.window, w.WM_PAINT, 0, 0);
        std.Io.sleep(internal.io, .{ .nanoseconds = window.draw_available_ns }, .awake) catch {};
    }
}

const DropTarget = struct {
    interface: w.IDropTarget = .{ .lpVtbl = &vtable },
    window: *Window = undefined,
    has_files: bool = false,
    has_text: bool = false,

    const vtable: w.IDropTarget.Vtbl = .{
        .QueryInterface = queryInterface,
        .AddRef = addRef,
        .Release = release,
        .DragEnter = dragEnter,
        .DragOver = dragOver,
        .DragLeave = dragLeave,
        .Drop = drop,
    };

    fn cast(iface: *w.IDropTarget) *DropTarget {
        return @fieldParentPtr("interface", iface);
    }

    fn queryInterface(iface: *w.IDropTarget, riid: [*c]const w.GUID, obj: [*c]?*anyopaque) callconv(.winapi) w.HRESULT {
        const guid: *const w.GUID = @ptrCast(riid);
        if (std.mem.eql(u8, std.mem.asBytes(guid), std.mem.asBytes(&w.IID_IDropTarget)) or
            std.mem.eql(u8, std.mem.asBytes(guid), std.mem.asBytes(&w.IID_IUnknown)))
        {
            obj.* = iface;
            return w.S_OK;
        }
        obj.* = null;
        return w.E_NOINTERFACE;
    }

    fn addRef(_: *w.IDropTarget) callconv(.winapi) u32 {
        return 1;
    }

    fn release(_: *w.IDropTarget) callconv(.winapi) u32 {
        return 1;
    }

    fn makeFormatEtc(cf: u16) w.FORMATETC {
        return .{
            .cfFormat = cf,
            .ptd = null,
            .dwAspect = w.DVASPECT_CONTENT,
            .lindex = -1,
            .tymed = @intCast(w.TYMED_HGLOBAL),
        };
    }

    fn pushPosition(window: *Window, pt: w.POINTL) void {
        var point = w.POINT{ .x = pt.x, .y = pt.y };
        _ = w.ScreenToClient(window.window, &point);
        const x = std.math.cast(i16, point.x) orelse return;
        const y = std.math.cast(i16, point.y) orelse return;
        internal.sendEvent(window.event_fn_data, .{ .drop_position = .{ .x = x, .y = y } });
    }

    fn dragEnter(iface: *w.IDropTarget, data: [*c]w.IDataObject, _: u32, pt: w.POINTL, effect: [*c]u32) callconv(.winapi) w.HRESULT {
        const dt = cast(iface);
        const data_obj: *w.IDataObject = @ptrCast(data);
        var fmt = makeFormatEtc(w.CF_HDROP);
        dt.has_files = data_obj.QueryGetData(&fmt) == w.S_OK;
        fmt.cfFormat = w.CF_UNICODETEXT;
        dt.has_text = data_obj.QueryGetData(&fmt) == w.S_OK;
        if (dt.has_files or dt.has_text) {
            effect.* = w.DROPEFFECT_COPY;
            pushPosition(dt.window, pt);
        } else {
            effect.* = w.DROPEFFECT_NONE;
        }
        return w.S_OK;
    }

    fn dragOver(iface: *w.IDropTarget, _: u32, pt: w.POINTL, effect: [*c]u32) callconv(.winapi) w.HRESULT {
        const dt = cast(iface);
        if (dt.has_files or dt.has_text) {
            effect.* = w.DROPEFFECT_COPY;
            pushPosition(dt.window, pt);
        } else {
            effect.* = w.DROPEFFECT_NONE;
        }
        return w.S_OK;
    }

    fn dragLeave(_: *w.IDropTarget) callconv(.winapi) w.HRESULT {
        return w.S_OK;
    }

    fn drop(iface: *w.IDropTarget, data: [*c]w.IDataObject, _: u32, pt: w.POINTL, effect: [*c]u32) callconv(.winapi) w.HRESULT {
        const dt = cast(iface);
        const data_obj: *w.IDataObject = @ptrCast(data);
        if (!dt.has_files and !dt.has_text) {
            effect.* = w.DROPEFFECT_NONE;
            return w.S_OK;
        }
        effect.* = w.DROPEFFECT_COPY;
        pushPosition(dt.window, pt);
        if (dt.has_files) extractFiles(dt.window, data_obj);
        if (dt.has_text) extractText(dt.window, data_obj);
        internal.sendEvent(dt.window.event_fn_data, .drop_end);
        return w.S_OK;
    }

    fn extractFiles(window: *Window, data: *w.IDataObject) void {
        if (window.drop.callback) |callback| {
            var fmt = makeFormatEtc(w.CF_HDROP);
            var medium: w.STGMEDIUM = undefined;
            if (data.GetData(&fmt, &medium) != w.S_OK) return;
            defer w.ReleaseStgMedium(&medium);
            const hdrop: w.HDROP = medium.u.hGlobal;
            const count = w.DragQueryFileW(hdrop, 0xFFFFFFFF, null, 0);
            for (0..count) |i| {
                const len = w.DragQueryFileW(hdrop, @intCast(i), null, 0);
                const buf = internal.allocator.alloc(u16, len + 1) catch continue;
                defer internal.allocator.free(buf);
                _ = w.DragQueryFileW(hdrop, @intCast(i), buf.ptr, len + 1);
                const path = std.unicode.utf16LeToUtf8Alloc(internal.allocator, buf[0..len]) catch continue;
                defer internal.allocator.free(path);
                callback.call(.{ .file = path });
            }
        }
    }

    fn extractText(window: *Window, data: *w.IDataObject) void {
        if (window.drop.callback) |callback| {
            var fmt = makeFormatEtc(w.CF_UNICODETEXT);
            var medium: w.STGMEDIUM = undefined;
            if (data.GetData(&fmt, &medium) != w.S_OK) return;
            defer w.ReleaseStgMedium(&medium);
            const ptr: [*:0]u16 = @ptrCast(@alignCast(w.GlobalLock(medium.u.hGlobal) orelse return));
            defer _ = w.GlobalUnlock(medium.u.hGlobal);
            const wstr = std.mem.sliceTo(ptr, 0);
            const text = std.unicode.utf16LeToUtf8Alloc(internal.allocator, wstr) catch return;
            defer internal.allocator.free(text);
            callback.call(.{ .text = text });
        }
    }
};

fn logLastError(name: []const u8) error{Unexpected} {
    log.err("{s} failed, error {}", .{ name, w.GetLastError() });
    return error.Unexpected;
}

fn SUCCEED(hr: w.HRESULT, name: []const u8) !void {
    if (hr < 0) {
        const value: u32 = @bitCast(hr);
        log.err("{s} failed, hr={x:0>8}", .{ name, value });
        return error.Unexpected;
    }
}

fn LOWORD(x: anytype) u16 {
    return @intCast(x & 0xFFFF);
}

fn HIWORD(x: anytype) u16 {
    return @intCast((x >> 16) & 0xFFFF);
}

fn LOSHORT(x: anytype) i16 {
    return @bitCast(LOWORD(x));
}

fn HISHORT(x: anytype) i16 {
    return @bitCast(HIWORD(x));
}

fn helperWindowProc(window: w.HWND, msg: u32, wParam: w.WPARAM, lParam: w.LPARAM) callconv(.winapi) w.LRESULT {
    switch (msg) {
        w.WM_INPUT_DEVICE_CHANGE => {
            const device: w.HANDLE = @ptrFromInt(@as(usize, @bitCast(lParam)));
            switch (wParam) {
                w.GIDC_ARRIVAL => {
                    var interface_size: u32 = undefined;
                    if (w.GetRawInputDeviceInfoW(device, w.RIDI_DEVICENAME, null, &interface_size) < 0) return 0;
                    const interface = internal.allocator.alloc(u16, interface_size) catch return 0;
                    if (w.GetRawInputDeviceInfoW(device, w.RIDI_DEVICENAME, interface.ptr, &interface_size) < 0) {
                        internal.allocator.free(interface);
                        return 0;
                    }

                    if (std.mem.find(u16, interface, w.L("IG_"))) |_| {
                        var iter = xinput.iterator(.{ .kind = .unset });
                        while (iter.next()) |i| {
                            var state: w.XINPUT_STATE = undefined;
                            if (w.XInputGetState(@intCast(i), &state) == w.ERROR_SUCCESS) {
                                xinput.set(i);
                                if (internal.joystickConnectedFn) |callback| callback(internal.joystick_connected_fn_data, .{ .backend = .{ .xinput = @intCast(i) } });
                            }
                        }
                        internal.allocator.free(interface);
                        return 0;
                    }

                    joysticks.put(internal.allocator, device, .{ .interface = interface }) catch {
                        internal.allocator.free(interface);
                        return 0;
                    };

                    if (internal.joystickConnectedFn) |callback| callback(internal.joystick_connected_fn_data, .{ .backend = .{ .rawinput = device } });
                },
                w.GIDC_REMOVAL => {
                    var iter = xinput.iterator(.{});
                    while (iter.next()) |i| {
                        var state: w.XINPUT_STATE = undefined;
                        if (w.XInputGetState(@intCast(i), &state) == w.ERROR_DEVICE_NOT_CONNECTED) {
                            xinput.unset(i);
                        }
                    }

                    if (joysticks.get(device)) |info| {
                        if (info.joystick) |joystick| {
                            joystick.disconnected = true;
                        }
                        internal.allocator.free(info.interface);
                        _ = joysticks.remove(device);
                    }
                },
                else => {},
            }
            return 0;
        },
        w.WM_INPUT => {
            const handle: w.HRAWINPUT = @ptrFromInt(@as(usize, @bitCast(lParam)));
            var size: u32 = undefined;
            if (w.GetRawInputData(handle, w.RID_INPUT, null, &size, @sizeOf(w.RAWINPUTHEADER)) == -1) return 0;
            if (size > helper_input.len) helper_input = internal.allocator.realloc(helper_input, size) catch return 0;
            if (w.GetRawInputData(handle, w.RID_INPUT, helper_input.ptr, &size, @sizeOf(w.RAWINPUTHEADER)) == -1) return 0;
            const raw: *w.RAWINPUT = @ptrCast(@alignCast(helper_input));

            if (joysticks.get(raw.header.hDevice)) |info| {
                const joystick = info.joystick orelse return 0;
                const report = @as([*]u8, &raw.data.hid.bRawData)[0 .. raw.data.hid.dwSizeHid * raw.data.hid.dwCount];
                var data_len: u32 = @intCast(joystick.data.len);
                if (w.HidP_GetData(w.HidP_Input, joystick.data.ptr, &data_len, @bitCast(@intFromPtr(joystick.preparsed.ptr)), report.ptr, @intCast(report.len)) == w.HIDP_STATUS_SUCCESS) {
                    @memset(joystick.buttons, false);
                    for (joystick.data[0..data_len]) |data| {
                        switch (joystick.indices[data.DataIndex]) {
                            .none => {},
                            .axis => |axis| {
                                const caps = &joystick.value_caps[axis.caps_index];
                                if (data.Anonymous.RawValue >= caps.LogicalMin and data.Anonymous.RawValue <= caps.LogicalMax) {
                                    var float: f32 = @floatFromInt(data.Anonymous.RawValue);
                                    float -= @floatFromInt(caps.LogicalMin);
                                    float /= @floatFromInt(caps.LogicalMax - caps.LogicalMin);
                                    float *= 0xFFFF;
                                    joystick.axes[axis.index] = @trunc(float);
                                } else {
                                    // broken report descriptor, probably a u16
                                    joystick.axes[axis.index] = @truncate(data.Anonymous.RawValue);
                                }
                            },
                            .hat => |index| {
                                joystick.hats[index] = switch (data.Anonymous.RawValue) {
                                    0 => .{ .up = true },
                                    1 => .{ .up = true, .right = true },
                                    2 => .{ .right = true },
                                    3 => .{ .right = true, .down = true },
                                    4 => .{ .down = true },
                                    5 => .{ .down = true, .left = true },
                                    6 => .{ .left = true },
                                    7 => .{ .left = true, .up = true },
                                    else => .{},
                                };
                            },
                            .button => |index| joystick.buttons[index] = (data.Anonymous.On == w.TRUE),
                        }
                    }
                }
            }
            return 0;
        },
        else => return w.DefWindowProcW(window, msg, wParam, lParam),
    }
}

fn windowProc(window: w.HWND, msg: u32, wParam: w.WPARAM, lParam: w.LPARAM) callconv(.winapi) w.LRESULT {
    const self = blk: {
        const userdata: usize = @bitCast(w.GetWindowLongPtrW(window, w.GWLP_USERDATA));
        const ptr: ?*Window = @ptrFromInt(userdata);
        break :blk ptr orelse return w.DefWindowProcW(window, msg, wParam, lParam);
    };

    // when both shifts are pressed, only one keyup message is sent
    if (self.left_shift) {
        if (w.GetAsyncKeyState(w.VK_LSHIFT) == 0) {
            self.left_shift = false;
            internal.sendEvent(self.event_fn_data, .{ .key_release = .{ .physical = .left_shift, .logical = .left_shift } });
        }
    }
    if (self.right_shift) {
        if (w.GetAsyncKeyState(w.VK_RSHIFT) == 0) {
            self.right_shift = false;
            internal.sendEvent(self.event_fn_data, .{ .key_release = .{ .physical = .right_shift, .logical = .right_shift } });
        }
    }

    switch (msg) {
        w.WM_SYSCOMMAND => {
            switch (wParam & 0xFFF0) {
                w.SC_KEYMENU => return 0,
                w.SC_SCREENSAVE, w.SC_MONITORPOWER => return if (self.isFullscreen()) 0 else w.DefWindowProcW(window, msg, wParam, lParam),
                else => return w.DefWindowProcW(window, msg, wParam, lParam),
            }
        },
        w.WM_SETCURSOR => {
            if (LOWORD(lParam) == w.HTCLIENT) {
                _ = w.SetCursor(if (self.relative_mouse) null else self.cursor);
                return w.TRUE;
            } else {
                return w.DefWindowProcW(window, msg, wParam, lParam);
            }
        },
        w.WM_CLOSE => {
            internal.sendEvent(self.event_fn_data, .close);
            return 0;
        },
        w.WM_SETFOCUS => {
            internal.sendEvent(self.event_fn_data, .focused);
            if (self.relative_mouse) {
                self.clipCursor();
            }
            return 0;
        },
        w.WM_KILLFOCUS => {
            internal.sendEvent(self.event_fn_data, .unfocused);
            internal.sendEvent(self.event_fn_data, .{ .modifiers = .{} });
            return 0;
        },
        w.WM_PAINT => {
            internal.sendEvent(self.event_fn_data, .draw);
            _ = w.ValidateRgn(window, null);
            return 0;
        },
        w.WM_MOVE => {
            internal.sendEvent(self.event_fn_data, .{ .position = .{ .x = LOSHORT(lParam), .y = HISHORT(lParam) } });
            return 0;
        },
        w.WM_SIZE => {
            const size = wio.Size{ .width = LOWORD(lParam), .height = HIWORD(lParam) };
            if (self.relative_mouse) {
                self.clipCursor();
            }
            switch (wParam) {
                w.SIZE_RESTORED, w.SIZE_MAXIMIZED => {
                    const fullscreen = self.isFullscreen();
                    if (wParam == w.SIZE_RESTORED and !fullscreen) {
                        _ = w.GetWindowRect(window, &self.rect);
                    }
                    internal.sendEvent(self.event_fn_data, .visible);
                    internal.sendEvent(self.event_fn_data, .{ .mode = if (fullscreen) .fullscreen else if (wParam == w.SIZE_MAXIMIZED) .maximized else .normal });
                    internal.sendEvent(self.event_fn_data, .{ .size_logical = size });
                    internal.sendEvent(self.event_fn_data, .{ .size_physical = size });
                    if (self.draw_available_ns == 0) {
                        internal.sendEvent(self.event_fn_data, .draw);
                    }
                },
                w.SIZE_MINIMIZED => internal.sendEvent(self.event_fn_data, .hidden),
                else => {},
            }
            if (self.draw_available_ns != 0) {
                self.draw_available_ns = self.getDrawAvailableNs();
            }
            return 0;
        },
        w.WM_DPICHANGED => {
            const dpi: f32 = @floatFromInt(LOWORD(wParam));
            const scale = dpi / w.USER_DEFAULT_SCREEN_DPI;
            internal.sendEvent(self.event_fn_data, .{ .scale = scale });
            return 0;
        },
        w.WM_CHAR => {
            if (self.text) {
                const char: u16 = @intCast(wParam);
                const codepoint = blk: {
                    if (self.surrogate != 0) {
                        defer self.surrogate = 0;
                        break :blk std.unicode.utf16DecodeSurrogatePair(&.{ self.surrogate, char }) catch return 0;
                    } else if (std.unicode.utf16IsHighSurrogate(char)) {
                        self.surrogate = char;
                        return 0;
                    } else {
                        break :blk char;
                    }
                };
                if (codepoint >= ' ') {
                    internal.sendEvent(self.event_fn_data, .{ .char = codepoint });
                }
            }
            return 0;
        },
        w.WM_KEYDOWN, w.WM_SYSKEYDOWN, w.WM_KEYUP, w.WM_SYSKEYUP => {
            if (wParam == w.VK_PROCESSKEY) {
                return 0;
            }

            if (msg == w.WM_SYSKEYDOWN and wParam == w.VK_F4) {
                internal.sendEvent(self.event_fn_data, .close);
            }

            const flags = HIWORD(lParam);
            const scancode: u9 = @intCast(flags & 0x1FF);

            if (scancode == 0x1D) {
                // discard spurious left control sent before right alt in some layouts
                var next: w.MSG = undefined;
                if (w.PeekMessageW(&next, window, 0, 0, w.PM_NOREMOVE) != 0 and
                    next.time == w.GetMessageTime() and
                    (HIWORD(next.lParam) & (0x1FF | w.KF_UP)) == (0x138 | (flags & w.KF_UP)))
                {
                    return 0;
                }
            }

            if (convertScancode(scancode)) |physical| {
                const keys: wio.Event.Keys = .{
                    .physical = physical,
                    .logical = convertVirtualKey(wParam) orelse physical,
                };
                const modifier = switch (keys.physical) {
                    .left_shift => &self.left_shift,
                    .right_shift => &self.right_shift,
                    .left_control => &self.left_control,
                    .right_control => &self.right_control,
                    .left_alt => &self.left_alt,
                    .right_alt => &self.right_alt,
                    .international2 => &self.international2,
                    .international3 => &self.international3,
                    .international4 => &self.international4,
                    else => null,
                };

                if (flags & w.KF_UP == 0) {
                    var repeat = (flags & w.KF_REPEAT != 0);
                    if (modifier) |ptr| {
                        repeat = ptr.*;
                        ptr.* = true;
                    }
                    internal.sendEvent(self.event_fn_data, if (repeat) .{ .key_repeat = keys } else .{ .key_press = keys });
                } else {
                    if (modifier) |ptr| ptr.* = false;
                    internal.sendEvent(self.event_fn_data, .{ .key_release = keys });
                }

                if (modifier != null) {
                    internal.sendEvent(self.event_fn_data, .{
                        .modifiers = .{
                            .control = (w.GetAsyncKeyState(w.VK_CONTROL) < 0),
                            .shift = (w.GetAsyncKeyState(w.VK_SHIFT) < 0),
                            .alt = (w.GetAsyncKeyState(w.VK_MENU) < 0),
                            .gui = (w.GetAsyncKeyState(w.VK_LWIN) < 0 or w.GetAsyncKeyState(w.VK_RWIN) < 0),
                        },
                    });
                }
            }
            return 0;
        },
        w.WM_LBUTTONDOWN,
        w.WM_LBUTTONUP,
        w.WM_RBUTTONDOWN,
        w.WM_RBUTTONUP,
        w.WM_MBUTTONDOWN,
        w.WM_MBUTTONUP,
        w.WM_XBUTTONDOWN,
        w.WM_XBUTTONUP,
        => {
            const button: wio.MouseButton = switch (msg) {
                w.WM_LBUTTONDOWN, w.WM_LBUTTONUP => .left,
                w.WM_RBUTTONDOWN, w.WM_RBUTTONUP => .right,
                w.WM_MBUTTONDOWN, w.WM_MBUTTONUP => .middle,
                else => if (HIWORD(wParam) == w.XBUTTON1) .back else .forward,
            };

            switch (msg) {
                w.WM_LBUTTONDOWN,
                w.WM_MBUTTONDOWN,
                w.WM_RBUTTONDOWN,
                w.WM_XBUTTONDOWN,
                => internal.sendEvent(self.event_fn_data, .{ .mouse_press = button }),
                else => internal.sendEvent(self.event_fn_data, .{ .mouse_release = button }),
            }

            return if (msg == w.WM_XBUTTONDOWN or msg == w.WM_XBUTTONUP) w.TRUE else 0;
        },
        w.WM_MOUSEMOVE => {
            if (!self.relative_mouse) {
                internal.sendEvent(self.event_fn_data, .{ .mouse = .{ .x = LOSHORT(lParam), .y = HISHORT(lParam) } });
            }

            if (!self.tracking) {
                var track: w.TRACKMOUSEEVENT = .{
                    .cbSize = @sizeOf(w.TRACKMOUSEEVENT),
                    .dwFlags = w.TME_LEAVE,
                    .hwndTrack = window,
                    .dwHoverTime = 0,
                };
                _ = w.TrackMouseEvent(&track);
                self.tracking = true;
            }

            return 0;
        },
        w.WM_INPUT => {
            if (self.relative_mouse) {
                const handle: w.HRAWINPUT = @ptrFromInt(@as(usize, @bitCast(lParam)));
                var size: u32 = undefined;
                if (w.GetRawInputData(handle, w.RID_INPUT, null, &size, @sizeOf(w.RAWINPUTHEADER)) == -1) return 0;
                if (size > self.input.len) self.input = internal.allocator.realloc(self.input, size) catch return 0;
                if (w.GetRawInputData(handle, w.RID_INPUT, self.input.ptr, &size, @sizeOf(w.RAWINPUTHEADER)) == -1) return 0;
                const raw: *w.RAWINPUT = @ptrCast(@alignCast(self.input));

                if (raw.data.mouse.usFlags & w.MOUSE_MOVE_ABSOLUTE != 0) {
                    if (raw.data.mouse.lLastX != 0 or raw.data.mouse.lLastY != 0) { // prevent spurious (0,0)
                        if (raw.data.mouse.Anonymous.Anonymous.usButtonFlags == 0) { // prevent jumping on touch input
                            internal.sendEvent(self.event_fn_data, .{ .mouse_relative = .{ .x = @intCast(raw.data.mouse.lLastX - self.last_x), .y = @intCast(raw.data.mouse.lLastY - self.last_y) } });
                        }
                        self.last_x = @intCast(raw.data.mouse.lLastX);
                        self.last_y = @intCast(raw.data.mouse.lLastY);
                    }
                } else {
                    internal.sendEvent(self.event_fn_data, .{ .mouse_relative = .{ .x = @intCast(raw.data.mouse.lLastX), .y = @intCast(raw.data.mouse.lLastY) } });
                }
            }
            return 0;
        },
        w.WM_MOUSELEAVE => {
            internal.sendEvent(self.event_fn_data, .mouse_leave);
            self.tracking = false;
            return 0;
        },
        w.WM_MOUSEWHEEL, w.WM_MOUSEHWHEEL => {
            const delta: f32 = @floatFromInt(HISHORT(wParam));
            const value = delta / w.WHEEL_DELTA;
            internal.sendEvent(self.event_fn_data, if (msg == w.WM_MOUSEWHEEL) .{ .scroll_vertical = -value } else .{ .scroll_horizontal = value });
            return 0;
        },
        w.WM_POINTERDOWN, w.WM_POINTERUPDATE => {
            const pointer_id = LOWORD(wParam);
            const id = self.touch_ids.get(pointer_id) orelse blk: {
                var iter = self.touch_bitmap.iterator(.{ .kind = .unset });
                const id: u8 = @intCast(iter.next() orelse return 0);
                self.touch_ids.put(internal.allocator, pointer_id, id) catch return 0;
                self.touch_bitmap.set(id);
                break :blk id;
            };
            const flags = HIWORD(wParam);
            if (flags & w.POINTER_FLAG_INCONTACT == 0) return 0;
            var point = w.POINT{ .x = LOSHORT(lParam), .y = HISHORT(lParam) };
            _ = w.ScreenToClient(self.window, &point);
            const x = std.math.cast(i16, point.x) orelse return 0;
            const y = std.math.cast(i16, point.y) orelse return 0;
            internal.sendEvent(self.event_fn_data, .{ .touch = .{ .id = id, .x = x, .y = y } });
            return 0;
        },
        w.WM_POINTERUP, w.WM_POINTERCAPTURECHANGED => {
            const id = self.touch_ids.get(LOWORD(wParam)) orelse return 0;
            internal.sendEvent(self.event_fn_data, .{ .touch_end = .{ .id = id, .ignore = if (msg == w.WM_POINTERUP) false else true } });
            self.touch_bitmap.unset(id);
            return 0;
        },
        else => return w.DefWindowProcW(window, msg, wParam, lParam),
    }
}

fn convertVirtualKey(vk: w.WPARAM) ?wio.Key {
    comptime var table: [w.VK_OEM_8]wio.Key = undefined;
    comptime for (&table, 1..) |*ptr, i| {
        ptr.* = switch (i) {
            w.VK_CANCEL => .pause,
            w.VK_BACK => .backspace,
            w.VK_TAB => .tab,
            w.VK_CLEAR => .kp_5,
            w.VK_RETURN => .enter,
            w.VK_SHIFT => .left_shift,
            w.VK_CONTROL => .left_control,
            w.VK_MENU => .left_alt,
            w.VK_PAUSE => .pause,
            w.VK_CAPITAL => .caps_lock,
            w.VK_ESCAPE => .escape,
            w.VK_SPACE => .space,
            w.VK_PRIOR => .page_up,
            w.VK_NEXT => .page_down,
            w.VK_END => .end,
            w.VK_HOME => .home,
            w.VK_LEFT => .left,
            w.VK_UP => .up,
            w.VK_RIGHT => .right,
            w.VK_DOWN => .down,
            w.VK_SNAPSHOT => .print_screen,
            w.VK_INSERT => .insert,
            w.VK_DELETE => .delete,
            w.VK_0 => .@"0",
            w.VK_1 => .@"1",
            w.VK_2 => .@"2",
            w.VK_3 => .@"3",
            w.VK_4 => .@"4",
            w.VK_5 => .@"5",
            w.VK_6 => .@"6",
            w.VK_7 => .@"7",
            w.VK_8 => .@"8",
            w.VK_9 => .@"9",
            w.VK_A => .a,
            w.VK_B => .b,
            w.VK_C => .c,
            w.VK_D => .d,
            w.VK_E => .e,
            w.VK_F => .f,
            w.VK_G => .g,
            w.VK_H => .h,
            w.VK_I => .i,
            w.VK_J => .j,
            w.VK_K => .k,
            w.VK_L => .l,
            w.VK_M => .m,
            w.VK_N => .n,
            w.VK_O => .o,
            w.VK_P => .p,
            w.VK_Q => .q,
            w.VK_R => .r,
            w.VK_S => .s,
            w.VK_T => .t,
            w.VK_U => .u,
            w.VK_V => .v,
            w.VK_W => .w,
            w.VK_X => .x,
            w.VK_Y => .y,
            w.VK_Z => .z,
            w.VK_LWIN => .left_gui,
            w.VK_APPS => .application,
            w.VK_NUMPAD0 => .kp_0,
            w.VK_NUMPAD1 => .kp_1,
            w.VK_NUMPAD2 => .kp_2,
            w.VK_NUMPAD3 => .kp_3,
            w.VK_NUMPAD4 => .kp_4,
            w.VK_NUMPAD5 => .kp_5,
            w.VK_NUMPAD6 => .kp_6,
            w.VK_NUMPAD7 => .kp_7,
            w.VK_NUMPAD8 => .kp_8,
            w.VK_NUMPAD9 => .kp_9,
            w.VK_MULTIPLY => .kp_star,
            w.VK_ADD => .kp_plus,
            w.VK_SUBTRACT => .kp_minus,
            w.VK_DECIMAL => .kp_dot,
            w.VK_DIVIDE => .kp_slash,
            w.VK_F1 => .f1,
            w.VK_F2 => .f2,
            w.VK_F3 => .f3,
            w.VK_F4 => .f4,
            w.VK_F5 => .f5,
            w.VK_F6 => .f6,
            w.VK_F7 => .f7,
            w.VK_F8 => .f8,
            w.VK_F9 => .f9,
            w.VK_F10 => .f10,
            w.VK_F11 => .f11,
            w.VK_F12 => .f12,
            w.VK_F13 => .f13,
            w.VK_F14 => .f14,
            w.VK_F15 => .f15,
            w.VK_F16 => .f16,
            w.VK_F17 => .f17,
            w.VK_F18 => .f18,
            w.VK_F19 => .f19,
            w.VK_F20 => .f20,
            w.VK_F21 => .f21,
            w.VK_F22 => .f22,
            w.VK_F23 => .f23,
            w.VK_F24 => .f24,
            w.VK_NUMLOCK => .num_lock,
            w.VK_SCROLL => .scroll_lock,
            w.VK_OEM_1 => .semicolon,
            w.VK_OEM_PLUS => .equals,
            w.VK_OEM_COMMA => .comma,
            w.VK_OEM_MINUS => .minus,
            w.VK_OEM_PERIOD => .dot,
            w.VK_OEM_2 => .slash,
            w.VK_OEM_3 => .grave,
            w.VK_OEM_4 => .left_bracket,
            w.VK_OEM_5 => .backslash,
            w.VK_OEM_6 => .right_bracket,
            w.VK_OEM_7 => .apostrophe,
            w.VK_OEM_8 => .grave,
            else => @fromBackingInt(0),
        };
    };
    return if (vk > 0 and vk <= table.len and @backingInt(table[vk - 1]) != 0) table[vk - 1] else null;
}

fn convertScancode(scancode: u9) ?wio.Key {
    comptime var table: [0x15D]wio.Key = undefined;
    comptime for (&table, 1..) |*ptr, i| {
        ptr.* = switch (i) {
            0x1 => .escape,
            0x2 => .@"1",
            0x3 => .@"2",
            0x4 => .@"3",
            0x5 => .@"4",
            0x6 => .@"5",
            0x7 => .@"6",
            0x8 => .@"7",
            0x9 => .@"8",
            0xA => .@"9",
            0xB => .@"0",
            0xC => .minus,
            0xD => .equals,
            0xE => .backspace,
            0xF => .tab,
            0x10 => .q,
            0x11 => .w,
            0x12 => .e,
            0x13 => .r,
            0x14 => .t,
            0x15 => .y,
            0x16 => .u,
            0x17 => .i,
            0x18 => .o,
            0x19 => .p,
            0x1A => .left_bracket,
            0x1B => .right_bracket,
            0x1C => .enter,
            0x1D => .left_control,
            0x1E => .a,
            0x1F => .s,
            0x20 => .d,
            0x21 => .f,
            0x22 => .g,
            0x23 => .h,
            0x24 => .j,
            0x25 => .k,
            0x26 => .l,
            0x27 => .semicolon,
            0x28 => .apostrophe,
            0x29 => .grave,
            0x2A => .left_shift,
            0x2B => .backslash,
            0x2C => .z,
            0x2D => .x,
            0x2E => .c,
            0x2F => .v,
            0x30 => .b,
            0x31 => .n,
            0x32 => .m,
            0x33 => .comma,
            0x34 => .dot,
            0x35 => .slash,
            0x36 => .right_shift,
            0x37 => .kp_star,
            0x38 => .left_alt,
            0x39 => .space,
            0x3A => .caps_lock,
            0x3B => .f1,
            0x3C => .f2,
            0x3D => .f3,
            0x3E => .f4,
            0x3F => .f5,
            0x40 => .f6,
            0x41 => .f7,
            0x42 => .f8,
            0x43 => .f9,
            0x44 => .f10,
            0x45 => .pause,
            0x46 => .scroll_lock,
            0x47 => .kp_7,
            0x48 => .kp_8,
            0x49 => .kp_9,
            0x4A => .kp_minus,
            0x4B => .kp_4,
            0x4C => .kp_5,
            0x4D => .kp_6,
            0x4E => .kp_plus,
            0x4F => .kp_1,
            0x50 => .kp_2,
            0x51 => .kp_3,
            0x52 => .kp_0,
            0x53 => .kp_dot,
            0x54 => .print_screen, // sysrq
            0x56 => .iso_backslash,
            0x57 => .f11,
            0x58 => .f12,
            0x59 => .kp_equals,
            0x5B => .left_gui, // sent by touchpad gestures
            0x64 => .f13,
            0x65 => .f14,
            0x66 => .f15,
            0x67 => .f16,
            0x68 => .f17,
            0x69 => .f18,
            0x6A => .f19,
            0x6B => .f20,
            0x6C => .f21,
            0x6D => .f22,
            0x6E => .f23,
            0x70 => .international2,
            0x71 => .lang2,
            0x72 => .lang1,
            0x73 => .international1,
            0x76 => .f24,
            0x79 => .international4,
            0x7B => .international5,
            0x7D => .international3,
            0x7E => .kp_comma,
            0x11C => .kp_enter,
            0x11D => .right_control,
            0x135 => .kp_slash,
            0x136 => .right_shift, // sent by IME
            0x137 => .print_screen,
            0x138 => .right_alt,
            0x145 => .num_lock,
            0x146 => .pause, // break
            0x147 => .home,
            0x148 => .up,
            0x149 => .page_up,
            0x14B => .left,
            0x14D => .right,
            0x14F => .end,
            0x150 => .down,
            0x151 => .page_down,
            0x152 => .insert,
            0x153 => .delete,
            0x15B => .left_gui,
            0x15C => .right_gui,
            0x15D => .application,
            else => @fromBackingInt(0),
        };
    };
    return if (scancode > 0 and scancode <= table.len and @backingInt(table[scancode - 1]) != 0) table[scancode - 1] else null;
}
