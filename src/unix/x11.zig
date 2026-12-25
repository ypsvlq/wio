const std = @import("std");
const build_options = @import("build_options");
const h = @import("c");
const wio = @import("../wio.zig");
const internal = @import("../wio.internal.zig");
const unix = @import("../unix.zig");
const DynLib = @import("DynLib.zig");
const log = std.log.scoped(.wio);

var imports: extern struct {
    XOpenDisplay: *const fn ([*c]const u8) callconv(.c) ?*h.Display,
    XCloseDisplay: *const fn (?*h.Display) callconv(.c) c_int,
    XInternAtoms: *const fn (?*h.Display, [*c][*c]u8, c_int, c_int, [*c]h.Atom) callconv(.c) c_int,
    XSetLocaleModifiers: *const fn ([*c]const u8) callconv(.c) [*c]u8,
    XOpenIM: *const fn (?*h.Display, ?*h.struct__XrmHashBucketRec, [*c]u8, [*c]u8) callconv(.c) h.XIM,
    XCloseIM: *const fn (h.XIM) callconv(.c) c_int,
    XGetIMValues: *const fn (h.XIM, ...) callconv(.c) [*c]u8,
    XFree: *const fn (?*anyopaque) callconv(.c) c_int,
    XkbLibraryVersion: *const fn ([*c]c_int, [*c]c_int) callconv(.c) c_int,
    XkbQueryExtension: *const fn (?*h.Display, [*c]c_int, [*c]c_int, [*c]c_int, [*c]c_int, [*c]c_int) callconv(.c) c_int,
    XkbSelectEvents: *const fn (?*h.Display, c_uint, c_uint, c_uint) callconv(.c) c_int,
    XkbGetMap: *const fn (?*h.Display, c_uint, c_uint) callconv(.c) h.XkbDescPtr,
    XkbFreeKeyboard: *const fn (h.XkbDescPtr, c_uint, c_int) callconv(.c) void,
    XkbGetNames: *const fn (?*h.Display, c_uint, h.XkbDescPtr) callconv(.c) c_int,
    XGetDefault: *const fn (?*h.Display, [*c]const u8, [*c]const u8) callconv(.c) [*c]u8,
    XFlush: *const fn (?*h.Display) callconv(.c) c_int,
    XCreateWindow: *const fn (?*h.Display, h.Window, c_int, c_int, c_uint, c_uint, c_uint, c_int, c_uint, [*c]h.Visual, c_ulong, [*c]h.XSetWindowAttributes) callconv(.c) h.Window,
    XDestroyWindow: *const fn (?*h.Display, h.Window) callconv(.c) c_int,
    XMapWindow: *const fn (?*h.Display, h.Window) callconv(.c) c_int,
    XChangeProperty: *const fn (?*h.Display, h.Window, h.Atom, h.Atom, c_int, c_int, [*c]const u8, c_int) callconv(.c) c_int,
    XVaCreateNestedList: *const fn (c_int, ...) callconv(.c) h.XVaNestedList,
    XCreateIC: *const fn (h.XIM, ...) callconv(.c) h.XIC,
    XDestroyIC: *const fn (h.XIC) callconv(.c) void,
    XNextEvent: *const fn (?*h.Display, [*c]h.XEvent) callconv(.c) c_int,
    XPending: *const fn (?*h.Display) callconv(.c) c_int,
    XGetInputFocus: *const fn (?*h.Display, [*c]h.Window, [*c]c_int) callconv(.c) c_int,
    XFilterEvent: *const fn ([*c]h.XEvent, h.Window) callconv(.c) c_int,
    XPeekEvent: *const fn (?*h.Display, [*c]h.XEvent) callconv(.c) c_int,
    XGetWindowProperty: *const fn (?*h.Display, h.Window, h.Atom, c_long, c_long, c_int, h.Atom, [*c]h.Atom, [*c]c_int, [*c]c_ulong, [*c]c_ulong, [*c][*c]u8) callconv(.c) c_int,
    XLookupKeysym: *const fn ([*c]h.XKeyEvent, c_int) callconv(.c) h.KeySym,
    Xutf8LookupString: *const fn (h.XIC, [*c]h.XKeyPressedEvent, [*c]u8, c_int, [*c]h.KeySym, [*c]c_int) callconv(.c) c_int,
    XSendEvent: *const fn (?*h.Display, h.Window, c_int, c_long, [*c]h.XEvent) callconv(.c) c_int,
    XSetICValues: *const fn (h.XIC, ...) callconv(.c) [*c]u8,
    XConfigureWindow: *const fn (?*h.Display, h.Window, c_uint, [*c]h.XWindowChanges) callconv(.c) c_int,
    XReparentWindow: *const fn (?*h.Display, h.Window, h.Window, c_int, c_int) callconv(.c) c_int,
    XcursorLibraryLoadCursor: *const fn (dpy: ?*h.Display, file: [*c]const u8) callconv(.c) h.Cursor,
    XFreeCursor: *const fn (?*h.Display, h.Cursor) callconv(.c) c_int,
    XDefineCursor: *const fn (?*h.Display, h.Window, h.Cursor) callconv(.c) c_int,
    XCreatePixmap: *const fn (?*h.Display, h.Drawable, c_uint, c_uint, c_uint) callconv(.c) h.Pixmap,
    XCreateGC: *const fn (?*h.Display, h.Drawable, c_ulong, [*c]h.XGCValues) callconv(.c) h.GC,
    XFreeGC: *const fn (?*h.Display, h.GC) callconv(.c) c_int,
    XDrawPoint: *const fn (?*h.Display, h.Drawable, h.GC, c_int, c_int) callconv(.c) c_int,
    XCreatePixmapCursor: *const fn (?*h.Display, h.Pixmap, h.Pixmap, [*c]h.XColor, [*c]h.XColor, c_uint, c_uint) callconv(.c) h.Cursor,
    XIconifyWindow: *const fn (?*h.Display, h.Window, c_int) callconv(.c) c_int,
    XGrabPointer: *const fn (?*h.Display, h.Window, c_int, c_uint, c_int, c_int, h.Window, h.Cursor, h.Time) callconv(.c) c_int,
    XUngrabPointer: *const fn (?*h.Display, h.Time) callconv(.c) c_int,
    XWarpPointer: *const fn (?*h.Display, h.Window, h.Window, c_int, c_int, c_uint, c_uint, c_int, c_int) callconv(.c) c_int,
    XSetClassHint: *const fn (?*h.Display, h.Window, [*c]h.XClassHint) callconv(.c) c_int,
    XSetSelectionOwner: *const fn (?*h.Display, h.Atom, h.Window, h.Time) callconv(.c) c_int,
    XConvertSelection: *const fn (?*h.Display, h.Atom, h.Atom, h.Atom, h.Window, h.Time) callconv(.c) c_int,
    XTranslateCoordinates: *const fn (?*h.Display, h.Window, h.Window, c_int, c_int, [*c]c_int, [*c]c_int, [*c]h.Window) callconv(.c) c_int,
    XCheckTypedWindowEvent: *const fn (?*h.Display, h.Window, c_int, [*c]h.XEvent) callconv(.c) c_int,
    XCreateColormap: *const fn (?*h.Display, h.Window, [*c]h.Visual, c_int) callconv(.c) h.Colormap,
    XFreeColormap: *const fn (?*h.Display, h.Colormap) callconv(.c) c_int,
    XCreateImage: *const fn (?*h.Display, [*c]h.Visual, c_uint, c_int, c_int, [*c]u8, c_uint, c_uint, c_int, c_int) callconv(.c) [*c]h.XImage,
    XPutImage: *const fn (?*h.Display, h.Drawable, h.GC, [*c]h.XImage, c_int, c_int, c_int, c_int, c_uint, c_uint) callconv(.c) c_int,
    XRRQueryExtension: *const fn (dpy: ?*h.Display, event_base_return: [*c]c_int, error_base_return: [*c]c_int) callconv(.c) c_int,
    XRRSelectInput: *const fn (dpy: ?*h.Display, window: h.Window, mask: c_int) callconv(.c) void,
    XRRGetScreenResources: *const fn (dpy: ?*h.Display, window: h.Window) callconv(.c) [*c]h.XRRScreenResources,
    XRRFreeScreenResources: *const fn (resources: [*c]h.XRRScreenResources) callconv(.c) void,
    XRRGetCrtcInfo: *const fn (dpy: ?*h.Display, resources: [*c]h.XRRScreenResources, crtc: h.RRCrtc) callconv(.c) [*c]h.XRRCrtcInfo,
    XRRFreeCrtcInfo: *const fn (crtcInfo: [*c]h.XRRCrtcInfo) callconv(.c) void,
    glXQueryExtensionsString: *const fn (dpy: ?*h.Display, screen: c_int) callconv(.c) [*c]const u8,
    glXGetProcAddress: *const fn (procname: [*c]const h.GLubyte) callconv(.c) ?*const fn () callconv(.c) void,
    glXChooseFBConfig: *const fn (dpy: ?*h.Display, screen: c_int, attribList: [*c]const c_int, nitems: [*c]c_int) callconv(.c) [*c]h.GLXFBConfig,
    glXGetVisualFromFBConfig: *const fn (dpy: ?*h.Display, config: h.GLXFBConfig) callconv(.c) [*c]h.XVisualInfo,
    glXCreateNewContext: *const fn (dpy: ?*h.Display, config: h.GLXFBConfig, renderType: c_int, shareList: h.GLXContext, direct: c_int) callconv(.c) h.GLXContext,
    glXDestroyContext: *const fn (dpy: ?*h.Display, ctx: h.GLXContext) callconv(.c) void,
    glXMakeCurrent: *const fn (dpy: ?*h.Display, drawable: h.GLXDrawable, ctx: h.GLXContext) callconv(.c) c_int,
    glXSwapBuffers: *const fn (dpy: ?*h.Display, drawable: h.GLXDrawable) callconv(.c) void,
} = undefined;
const c = if (build_options.system_integration) h else &imports;

var glx: struct {
    swapIntervalEXT: h.PFNGLXSWAPINTERVALEXTPROC = null,
    createContextAttribsARB: h.PFNGLXCREATECONTEXTATTRIBSARBPROC = null,
} = .{};

var atoms: blk: {
    const names = [_][]const u8{
        "WM_PROTOCOLS",
        "WM_DELETE_WINDOW",
        "_NET_WM_NAME",
        "_NET_WM_STATE",
        "_NET_WM_STATE_MAXIMIZED_VERT",
        "_NET_WM_STATE_MAXIMIZED_HORZ",
        "_NET_WM_STATE_FULLSCREEN",
        "_NET_WM_STATE_DEMANDS_ATTENTION",
        "CLIPBOARD",
        "UTF8_STRING",
        "TARGETS",
        "INCR",
        "SELECTION",
    } ++ if (build_options.drop) .{
        "XdndAware",
        "XdndEnter",
        "XdndPosition",
        "XdndStatus",
        "XdndLeave",
        "XdndDrop",
        "XdndFinished",
        "XdndTypeList",
        "XdndSelection",
        "XdndActionCopy",
        "text/uri-list",
        "text/plain;charset=utf-8",
    } else .{};
    const types: [names.len]type = @splat(h.Atom);
    const attrs: [names.len]std.lang.Type.Struct.FieldAttributes = @splat(.{});
    break :blk @Struct(.@"extern", null, &names, &types, &attrs);
} = undefined;

pub var globals: struct {
    libX11: DynLib = undefined,
    libXrandr: DynLib = undefined,
    libXcursor: DynLib = undefined,
    libGL: if (build_options.opengl) DynLib else void = undefined,
    libXext: if (build_options.vulkan) DynLib else void = undefined,
    windows: std.AutoHashMapUnmanaged(h.Window, *Window) = undefined,
    display: *h.Display = undefined,
    im: h.XIM = undefined,
    im_style: h.XIMStyle = 0,
    xkb_event_code: c_int = undefined,
    keycodes: [248]wio.Key = undefined,
    xrr_event_base: c_int = undefined,
    scale: f32 = 1,
    xkb_mods: c_uint = 0,
    clipboard_text: []const u8 = "",
} = .{};

pub fn init() !bool {
    DynLib.load(&imports, &.{
        .{ .handle = &globals.libXrandr, .name = "libXrandr.so.2", .prefix = "XRR" },
        .{ .handle = &globals.libXcursor, .name = "libXcursor.so.1", .prefix = "Xcursor" },
        .{ .handle = &globals.libX11, .name = "libX11.so.6", .prefix = "X" },
    }) catch return false;
    errdefer globals.libX11.close();
    errdefer globals.libXrandr.close();
    errdefer globals.libXcursor.close();

    if (build_options.opengl) {
        DynLib.load(&imports, &.{.{ .handle = &globals.libGL, .name = "libGL.so.1", .prefix = "glX" }}) catch return false;
    }
    errdefer if (build_options.opengl) globals.libGL.close();

    if (build_options.vulkan) {
        // https://gitlab.freedesktop.org/xorg/lib/libxext/-/work_items/3
        globals.libXext = DynLib.open("libXext.so.6") catch return false;
    }
    errdefer if (build_options.vulkan) globals.libXext.close();

    globals.display = c.XOpenDisplay(null) orelse return false;
    errdefer _ = c.XCloseDisplay(globals.display);
    try unix.pollfds.append(internal.allocator, .{ .fd = h.ConnectionNumber(globals.display), .events = std.c.POLL.IN, .revents = undefined });

    var atom_names = comptime blk: {
        const field_names = @typeInfo(@TypeOf(atoms)).@"struct".field_names;
        var atom_names: [field_names.len][*:0]const u8 = undefined;
        for (&atom_names, field_names) |*name, field_name| name.* = field_name;
        break :blk atom_names;
    };
    _ = c.XInternAtoms(globals.display, @ptrCast(&atom_names), atom_names.len, h.False, @ptrCast(&atoms));

    globals.windows = .empty;
    errdefer globals.windows.deinit(internal.allocator);

    _ = std.c.setlocale(.CTYPE, "");
    _ = c.XSetLocaleModifiers("");
    globals.im = c.XOpenIM(globals.display, null, null, null) orelse blk: {
        _ = c.XSetLocaleModifiers("@im=");
        break :blk c.XOpenIM(globals.display, null, null, null) orelse return error.Unexpected;
    };
    errdefer _ = c.XCloseIM(globals.im);

    var im_styles: *h.XIMStyles = undefined;
    if (c.XGetIMValues(globals.im, h.XNQueryInputStyle, &im_styles, @as(usize, 0)) != null) return error.Unexpected;
    defer _ = c.XFree(im_styles);

    const supported_styles = im_styles.supported_styles[0..im_styles.count_styles];
    const preferred_styles = [_]h.XIMStyle{
        h.XIMPreeditCallbacks | h.XIMStatusNothing,
        h.XIMPreeditNothing | h.XIMStatusNothing,
    };
    for (preferred_styles) |style| {
        if (std.mem.findScalar(h.XIMStyle, supported_styles, style) != null) {
            globals.im_style = style;
            break;
        }
    }

    var xkb_major_version: c_int = h.XkbMajorVersion;
    var xkb_minor_version: c_int = h.XkbMinorVersion;
    if (c.XkbLibraryVersion(&xkb_major_version, &xkb_minor_version) == h.False) return internal.logUnexpected("XkbLibraryVersion");
    if (c.XkbQueryExtension(globals.display, null, &globals.xkb_event_code, null, &xkb_major_version, &xkb_minor_version) == h.False) return internal.logUnexpected("XkbQueryExtension");
    _ = c.XkbSelectEvents(globals.display, h.XkbUseCoreKbd, h.XkbStateNotifyMask, h.XkbStateNotifyMask);

    const xkb: *h.XkbDescRec = c.XkbGetMap(globals.display, h.XkbNamesMask, h.XkbUseCoreKbd) orelse return error.Unexpected;
    defer _ = c.XkbFreeKeyboard(xkb, 0, h.True);
    _ = c.XkbGetNames(globals.display, h.XkbKeyNamesMask | h.XkbKeyAliasesMask, xkb);
    const names: *h.XkbNamesRec = xkb.names;

    var aliases: std.AutoHashMapUnmanaged([4]u8, wio.Key) = .empty;
    defer aliases.deinit(internal.allocator);
    for (names.key_aliases[0..names.num_key_aliases]) |alias| {
        if (convertKey(alias.alias)) |button| {
            try aliases.put(internal.allocator, alias.real, button);
        }
    }

    for (&globals.keycodes, names.keys[8..256]) |*keycode, key| {
        keycode.* = convertKey(key.name) orelse aliases.get(key.name) orelse @fromBackingInt(@intCast(0));
    }

    var xrr_error_base: c_int = undefined;
    if (c.XRRQueryExtension(globals.display, &globals.xrr_event_base, &xrr_error_base) == h.False) return internal.logUnexpected("XRRQueryExtension");

    if (c.XGetDefault(globals.display, "Xft", "dpi")) |string| {
        if (std.fmt.parseFloat(f32, std.mem.sliceTo(string, 0))) |dpi| {
            globals.scale = dpi / 96;
        } else |_| {}
    }

    if (build_options.opengl) {
        if (c.glXQueryExtensionsString(globals.display, h.DefaultScreen(globals.display))) |extensions| {
            var iter = std.mem.tokenizeScalar(u8, std.mem.sliceTo(extensions, 0), ' ');
            while (iter.next()) |name| {
                if (std.mem.eql(u8, name, "GLX_ARB_create_context_profile")) {
                    glx.createContextAttribsARB = @ptrCast(c.glXGetProcAddress("glXCreateContextAttribsARB"));
                } else if (std.mem.eql(u8, name, "GLX_EXT_swap_control")) {
                    glx.swapIntervalEXT = @ptrCast(c.glXGetProcAddress("glXSwapIntervalEXT"));
                }
            }
        }
    }

    return true;
}

pub fn deinit() void {
    internal.allocator.free(globals.clipboard_text);
    _ = c.XCloseIM(globals.im);
    _ = c.XCloseDisplay(globals.display);
    if (build_options.vulkan) globals.libXext.close();
    if (build_options.opengl) globals.libGL.close();
    globals.libXcursor.close();
    globals.libXrandr.close();
    globals.libX11.close();
    globals.windows.deinit(internal.allocator);
    globals = .{};
}

pub fn update() void {
    var event: h.XEvent = undefined;
    while (c.XPending(globals.display) > 0) {
        _ = c.XNextEvent(globals.display, &event);
        handle(&event);
    }
}

pub const Window = struct {
    event_fn_data: ?*anyopaque,
    window: h.Window,
    ic: h.XIC,
    xkb_mods: c_uint = 0,
    text: bool = false,
    preedit_string: std.ArrayList(u21) = .empty,
    relative_mouse: bool = false,
    draw_available_ns: u32 = 0,
    draw_available_thread: std.Thread = undefined,
    position: wio.Position,
    size: wio.Size,
    warped: bool = false,
    clipboardTextFn: ?*const fn (?*anyopaque, []const u8) void = null,
    clipboard_text_fn_data: ?*anyopaque = null,
    clipboard_incr: bool = false,
    clipboard_incr_text: std.ArrayList(u8) = .empty,
    drop: if (build_options.drop) struct {
        xdnd_source: h.Window = 0,
        xdnd_req: h.Atom = h.None,
        xdnd_version: c_int = 0,
        xdnd_is_text: bool = false,
        callback: ?wio.Callback(wio.DropData),
    } else struct {},
    opengl: if (build_options.opengl) struct {
        config: h.GLXFBConfig,
        colormap: h.Colormap,
    } else struct {},

    pub fn create(options: wio.CreateWindowOptions) !*Window {
        var attributes: h.XSetWindowAttributes = undefined;
        attributes.event_mask = h.PropertyChangeMask | h.FocusChangeMask | h.ExposureMask | h.StructureNotifyMask | h.KeyPressMask | h.KeyReleaseMask | h.ButtonPressMask | h.ButtonReleaseMask | h.PointerMotionMask | h.LeaveWindowMask;
        attributes.colormap = h.CopyFromParent;

        var depth: c_int = h.CopyFromParent;
        var visual: ?*h.Visual = null;
        var config: h.GLXFBConfig = null;
        if (build_options.opengl) {
            if (options.gl_options) |gl| {
                var count: c_int = undefined;
                const configs = c.glXChooseFBConfig(globals.display, h.DefaultScreen(globals.display), &[_]c_int{
                    h.GLX_DOUBLEBUFFER,   if (gl.doublebuffer) h.True else h.False,
                    h.GLX_RED_SIZE,       gl.red_bits,
                    h.GLX_GREEN_SIZE,     gl.green_bits,
                    h.GLX_BLUE_SIZE,      gl.blue_bits,
                    h.GLX_ALPHA_SIZE,     gl.alpha_bits,
                    h.GLX_DEPTH_SIZE,     gl.depth_bits,
                    h.GLX_STENCIL_SIZE,   gl.stencil_bits,
                    h.GLX_SAMPLE_BUFFERS, if (gl.samples != 0) 1 else 0,
                    h.GLX_SAMPLES,        gl.samples,
                    h.None,
                }, &count) orelse return internal.logUnexpected("glXChooseFBConfig");
                defer _ = c.XFree(@ptrCast(configs));

                config = configs[0];

                const info: *h.XVisualInfo = c.glXGetVisualFromFBConfig(globals.display, config) orelse return internal.logUnexpected("glXGetVisualFromFBConfig");
                defer _ = c.XFree(info);
                visual = info.visual;
                depth = info.depth;

                attributes.colormap = c.XCreateColormap(globals.display, h.DefaultRootWindow(globals.display), visual, h.AllocNone);
                errdefer _ = c.XFreeColormap(globals.display, attributes.colormap);
            }
        }
        errdefer if (build_options.opengl) {
            if (options.gl_options != null) {
                _ = c.XFreeColormap(globals.display, attributes.colormap);
            }
        };

        const position: wio.Position = options.position orelse .{ .x = 0, .y = 0 };
        const size = if (options.scale) |base| options.size.multiply(globals.scale / base) else options.size;
        const window = c.XCreateWindow(
            globals.display,
            if (options.parent != 0) options.parent else h.DefaultRootWindow(globals.display),
            position.x,
            position.y,
            size.width,
            size.height,
            0,
            depth,
            h.InputOutput,
            visual,
            h.CWEventMask | h.CWColormap,
            &attributes,
        );
        errdefer _ = c.XDestroyWindow(globals.display, window);
        _ = c.XMapWindow(globals.display, window);

        const protocols = [_]h.Atom{atoms.WM_DELETE_WINDOW};
        _ = c.XChangeProperty(globals.display, window, atoms.WM_PROTOCOLS, h.XA_ATOM, 32, h.PropModeReplace, @ptrCast(&protocols), protocols.len);

        c.XRRSelectInput(globals.display, window, h.RROutputChangeNotifyMask);

        if (build_options.drop) {
            const xdnd_version: c_long = 5;
            _ = c.XChangeProperty(globals.display, window, atoms.XdndAware, h.XA_ATOM, 32, h.PropModeReplace, @ptrCast(&xdnd_version), 1);
        }

        const self = try internal.allocator.create(Window);
        errdefer internal.allocator.destroy(self);

        const preedit_attributes = c.XVaCreateNestedList(
            0,
            h.XNPreeditStartCallback,
            &h.XIMCallback{ .callback = @ptrCast(&preeditStart) },
            h.XNPreeditDoneCallback,
            &h.XIMCallback{ .client_data = @ptrCast(self), .callback = @ptrCast(&preeditDone) },
            h.XNPreeditDrawCallback,
            &h.XIMCallback{ .client_data = @ptrCast(self), .callback = @ptrCast(&preeditDraw) },
            @as(usize, 0),
        );
        defer _ = c.XFree(preedit_attributes);

        const ic = c.XCreateIC(
            globals.im,
            h.XNInputStyle,
            globals.im_style,
            h.XNClientWindow,
            window,
            h.XNPreeditAttributes,
            preedit_attributes,
            @as(usize, 0),
        ) orelse return internal.logUnexpected("XCreateIC");
        errdefer _ = c.XDestroyIC(ic);

        self.* = .{
            .event_fn_data = options.event_fn_data,
            .window = window,
            .ic = ic,
            .position = position,
            .size = options.size,
            .opengl = if (build_options.opengl) .{ .config = config, .colormap = attributes.colormap } else .{},
            .drop = if (build_options.drop) .{ .callback = options.drop_callback } else .{},
        };

        self.setTitle(options.title);
        self.setMode(options.mode);

        if (options.app_id) |app_id| {
            const id = try internal.allocator.dupeSentinel(u8, app_id, 0);
            defer internal.allocator.free(id);
            var class_hint = h.XClassHint{ .res_name = @constCast(id.ptr), .res_class = @constCast(id.ptr) };
            _ = c.XSetClassHint(globals.display, window, &class_hint);
        }

        internal.sendEvent(self.event_fn_data, .visible);
        internal.sendEvent(self.event_fn_data, .{ .scale = globals.scale });
        internal.sendEvent(self.event_fn_data, .{ .size_logical = size });
        internal.sendEvent(self.event_fn_data, .{ .size_physical = size });
        internal.sendEvent(self.event_fn_data, .draw);

        try globals.windows.put(internal.allocator, window, self);
        return self;
    }

    pub fn destroy(self: *Window) void {
        self.disableDrawAvailableEvents();

        _ = globals.windows.remove(self.window);

        if (build_options.opengl) {
            if (self.opengl.colormap != h.CopyFromParent) _ = c.XFreeColormap(globals.display, self.opengl.colormap);
        }

        _ = c.XDestroyIC(self.ic);
        _ = c.XDestroyWindow(globals.display, self.window);
        _ = c.XFlush(globals.display);

        self.preedit_string.deinit(internal.allocator);
        self.clipboard_incr_text.deinit(internal.allocator);

        internal.allocator.destroy(self);
    }

    pub fn enableTextInput(self: *Window, options: wio.TextInputOptions) void {
        self.text = true;
        if (options.cursor) |cursor| {
            const attributes = c.XVaCreateNestedList(0, h.XNSpotLocation, &h.XPoint{ .x = std.math.cast(c_short, cursor.x) orelse return, .y = std.math.cast(c_short, cursor.y) orelse return }, @as(usize, 0));
            defer _ = c.XFree(attributes);
            _ = c.XSetICValues(self.ic, h.XNPreeditAttributes, attributes, @as(usize, 0));
        }
    }

    pub fn disableTextInput(self: *Window) void {
        self.text = false;
    }

    pub fn enableRelativeMouse(self: *Window, _: wio.RelativeMouseOptions) void {
        self.relative_mouse = true;
        self.warped = false;
        const cursor = self.createBlankCursor();
        defer _ = c.XFreeCursor(globals.display, cursor);
        _ = c.XGrabPointer(globals.display, self.window, h.True, 0, h.GrabModeAsync, h.GrabModeAsync, self.window, cursor, h.CurrentTime);
    }

    pub fn disableRelativeMouse(self: *Window) void {
        self.relative_mouse = false;
        _ = c.XUngrabPointer(globals.display, h.CurrentTime);
    }

    pub fn enableDrawAvailableEvents(self: *Window) void {
        if (self.draw_available_ns == 0) {
            self.updateRefreshRate();
            self.draw_available_thread = std.Thread.spawn(.{}, drawAvailableThread, .{self}) catch {
                self.draw_available_ns = 0;
                return;
            };
        }
    }

    pub fn disableDrawAvailableEvents(self: *Window) void {
        if (self.draw_available_ns > 0) {
            self.draw_available_ns = 0;
            self.draw_available_thread.join();
        }
    }

    pub fn setTitle(self: *Window, title: []const u8) void {
        _ = c.XChangeProperty(globals.display, self.window, atoms._NET_WM_NAME, atoms.UTF8_STRING, 8, h.PropModeReplace, title.ptr, std.math.cast(c_int, title.len) orelse return);
    }

    pub fn setMode(self: *Window, mode: wio.WindowMode) void {
        var event = h.XEvent{
            .xclient = std.mem.zeroInit(h.XClientMessageEvent, .{
                .type = h.ClientMessage,
                .window = self.window,
                .message_type = atoms._NET_WM_STATE,
                .format = 32,
            }),
        };

        event.xclient.data.l = .{ if (mode == .fullscreen) 1 else 0, @bitCast(atoms._NET_WM_STATE_FULLSCREEN), 0, 1, 0 };
        _ = c.XSendEvent(globals.display, h.DefaultRootWindow(globals.display), h.False, h.SubstructureRedirectMask | h.SubstructureNotifyMask, &event);

        event.xclient.data.l = .{ if (mode == .maximized) 1 else 0, @bitCast(atoms._NET_WM_STATE_MAXIMIZED_VERT), @bitCast(atoms._NET_WM_STATE_MAXIMIZED_HORZ), 1, 0 };
        _ = c.XSendEvent(globals.display, h.DefaultRootWindow(globals.display), h.False, h.SubstructureRedirectMask | h.SubstructureNotifyMask, &event);
    }

    pub fn setPosition(self: *Window, position: wio.Position) void {
        var changes: h.XWindowChanges = undefined;
        changes.x = position.x;
        changes.y = position.y;
        _ = c.XConfigureWindow(globals.display, self.window, h.CWX | h.CWY, &changes);
    }

    pub fn setSize(self: *Window, size: wio.Size) void {
        var changes: h.XWindowChanges = undefined;
        changes.width = size.width;
        changes.height = size.height;
        _ = c.XConfigureWindow(globals.display, self.window, h.CWWidth | h.CWHeight, &changes);
    }

    pub fn setParent(self: *Window, parent: usize) void {
        _ = c.XReparentWindow(globals.display, self.window, parent, 0, 0);
    }

    pub fn setCursor(self: *Window, shape: wio.Cursor) void {
        const maybe_name = switch (shape) {
            .default => "default",
            .none => null,
            .context_menu => "context-menu",
            .help => "help",
            .pointer => "pointer",
            .progress => "progress",
            .wait => "wait",
            .cell => "cell",
            .crosshair => "crosshair",
            .text => "text",
            .vertical_text => "vertical-text",
            .alias => "alias",
            .copy => "copy",
            .move => "move",
            .no_drop => "no-drop",
            .not_allowed => "not-allowed",
            .grab => "grab",
            .grabbing => "grabbing",
            .e_resize => "e-resize",
            .n_resize => "n-resize",
            .ne_resize => "ne-resize",
            .nw_resize => "nw-resize",
            .s_resize => "s-resize",
            .se_resize => "se-resize",
            .sw_resize => "sw-resize",
            .w_resize => "w-resize",
            .ew_resize => "ew-resize",
            .ns_resize => "ns-resize",
            .nesw_resize => "nesw-resize",
            .nwse_resize => "nwse-resize",
            .col_resize => "col-resize",
            .row_resize => "row-resize",
            .all_scroll => "all-scroll",
            .zoom_in => "zoom-in",
            .zoom_out => "zoom-out",
        };

        const cursor = if (maybe_name) |name| c.XcursorLibraryLoadCursor(globals.display, name) else self.createBlankCursor();
        defer if (cursor != 0) {
            _ = c.XFreeCursor(globals.display, cursor);
        };

        _ = c.XDefineCursor(globals.display, self.window, cursor);
    }

    pub fn minimize(self: *Window) void {
        _ = c.XIconifyWindow(globals.display, self.window, h.DefaultScreen(globals.display));
    }

    pub fn requestAttention(self: *Window) void {
        var event = h.XEvent{
            .xclient = .{
                .type = h.ClientMessage,
                .serial = undefined,
                .send_event = undefined,
                .display = undefined,
                .window = self.window,
                .message_type = atoms._NET_WM_STATE,
                .format = 32,
                .data = .{
                    .l = .{ 1, @as(c_long, @bitCast(atoms._NET_WM_STATE_DEMANDS_ATTENTION)), 0, 1, 0 },
                },
            },
        };
        _ = c.XSendEvent(globals.display, h.DefaultRootWindow(globals.display), h.False, h.SubstructureRedirectMask | h.SubstructureNotifyMask, &event);
    }

    pub fn setClipboardText(self: *Window, text: []const u8) void {
        internal.allocator.free(globals.clipboard_text);
        globals.clipboard_text = internal.allocator.dupe(u8, text) catch "";
        _ = c.XSetSelectionOwner(globals.display, atoms.CLIPBOARD, self.window, h.CurrentTime);
        _ = c.XSetSelectionOwner(globals.display, h.XA_PRIMARY, self.window, h.CurrentTime);
    }

    pub fn getClipboardText(self: *Window, callback: wio.Callback([]const u8)) void {
        self.clipboardTextFn = callback.function;
        self.clipboard_text_fn_data = callback.data;
        _ = c.XConvertSelection(globals.display, atoms.CLIPBOARD, atoms.UTF8_STRING, atoms.SELECTION, self.window, h.CurrentTime);
        _ = c.XFlush(globals.display);
    }

    pub fn createFramebuffer(self: *Window, size: wio.Size) !Framebuffer {
        const pixels = try internal.allocator.alloc(u32, @as(usize, size.width) * size.height);
        errdefer internal.allocator.free(pixels);

        const image = c.XCreateImage(
            globals.display,
            h.DefaultVisual(globals.display, h.DefaultScreen(globals.display)),
            24,
            h.ZPixmap,
            0,
            @ptrCast(pixels.ptr),
            size.width,
            size.height,
            32,
            0,
        ) orelse return internal.logUnexpected("XCreateImage");

        const gc = c.XCreateGC(globals.display, self.window, 0, null);

        return .{
            .image = image,
            .gc = gc,
            .pixels = pixels,
            .size = size,
        };
    }

    pub fn presentFramebuffer(self: *Window, framebuffer: *Framebuffer, options: wio.PresentFramebufferOptions) void {
        const x, const y, const width, const height = if (options.damage_rect) |rect|
            .{ rect.origin.x, rect.origin.y, rect.size.width, rect.size.height }
        else
            .{ 0, 0, framebuffer.size.width, framebuffer.size.height };

        _ = c.XPutImage(globals.display, self.window, framebuffer.gc, framebuffer.image, x, y, x, y, width, height);
        _ = c.XFlush(globals.display);
    }

    pub fn glCreateContext(self: *Window, options: wio.GlCreateContextOptions) !GlContext {
        return .{
            .context = if (glx.createContextAttribsARB) |createContextAttribsARB|
                createContextAttribsARB(
                    globals.display,
                    self.opengl.config,
                    if (options.share) |share| share.backend.x11.context else null,
                    h.True,
                    &[_]c_int{
                        h.GLX_CONTEXT_MAJOR_VERSION_ARB, options.options.major_version,
                        h.GLX_CONTEXT_MINOR_VERSION_ARB, options.options.minor_version,
                        h.GLX_CONTEXT_FLAGS_ARB,         (if (options.options.forward_compatible) h.GLX_CONTEXT_FORWARD_COMPATIBLE_BIT_ARB else 0) | (if (options.options.debug) h.GLX_CONTEXT_DEBUG_BIT_ARB else 0),
                        h.GLX_CONTEXT_PROFILE_MASK_ARB,  if (options.options.profile == .core) h.GLX_CONTEXT_CORE_PROFILE_BIT_ARB else h.GLX_CONTEXT_COMPATIBILITY_PROFILE_BIT_ARB,
                        h.None,
                    },
                ) orelse return internal.logUnexpected("glXCreateContextAttribsARB")
            else
                c.glXCreateNewContext(
                    globals.display,
                    self.opengl.config,
                    h.GLX_RGBA_TYPE,
                    if (options.share) |share| share.backend.x11.context else null,
                    h.True,
                ) orelse return internal.logUnexpected("glXCreateNewContext"),
        };
    }

    pub fn glMakeContextCurrent(self: *Window, context: GlContext) void {
        _ = c.glXMakeCurrent(globals.display, self.window, context.context);
    }

    pub fn glSwapBuffers(self: *Window) void {
        c.glXSwapBuffers(globals.display, self.window);
    }

    pub fn glSwapInterval(self: *Window, interval: i32) void {
        if (glx.swapIntervalEXT) |swapIntervalEXT| {
            swapIntervalEXT(globals.display, self.window, interval);
        }
    }

    pub fn vkCreateSurface(self: Window, instance: usize, allocation_callbacks: ?*const anyopaque, surface: *u64) i32 {
        const VkXlibSurfaceCreateInfoKHR = extern struct {
            sType: i32 = 1000004000,
            pNext: ?*const anyopaque = null,
            flags: u32 = 0,
            dpy: *h.Display,
            window: h.Window,
        };

        const vkCreateXlibSurfaceKHR: *const fn (usize, *const VkXlibSurfaceCreateInfoKHR, ?*const anyopaque, *u64) callconv(.c) i32 =
            @ptrCast(unix.vkGetInstanceProcAddr(instance, "vkCreateXlibSurfaceKHR"));

        return vkCreateXlibSurfaceKHR(
            instance,
            &.{
                .dpy = globals.display,
                .window = self.window,
            },
            allocation_callbacks,
            surface,
        );
    }

    fn updateRefreshRate(self: *Window) void {
        const rate = self.getRefreshRate() orelse 60;
        self.draw_available_ns = @round(std.time.ns_per_s / rate);
    }

    fn getRefreshRate(self: *Window) ?f32 {
        const resources: *h.XRRScreenResources = c.XRRGetScreenResources(globals.display, self.window) orelse return null;
        defer c.XRRFreeScreenResources(resources);
        var mode_id: ?c_ulong = null;
        var minimum_distance: c_uint = std.math.maxInt(c_uint);
        var i: usize = 0;
        while (i < resources.ncrtc) : (i += 1) {
            const crtc: *h.XRRCrtcInfo = c.XRRGetCrtcInfo(globals.display, resources, resources.crtcs[i]) orelse continue;
            defer c.XRRFreeCrtcInfo(crtc);

            const width = std.math.cast(c_int, crtc.width) orelse continue;
            const height = std.math.cast(c_int, crtc.height) orelse continue;

            const inside_x = (self.position.x >= crtc.x and self.position.x < crtc.x + width);
            const inside_y = (self.position.y >= crtc.y and self.position.y < crtc.y + height);

            if (inside_x and inside_y) {
                mode_id = crtc.mode;
                break;
            } else if (inside_x or inside_y) {
                mode_id = crtc.mode;
                minimum_distance = 0;
            }

            const dx = crtc.x - self.position.x;
            const dy = crtc.y - self.position.y;
            const distance: c_uint = @intCast(dx * dx + dy * dy);
            if (distance < minimum_distance) {
                mode_id = crtc.mode;
                minimum_distance = distance;
            }
        }
        if (mode_id) |id| {
            for (resources.modes[0..std.math.lossyCast(usize, resources.nmode)]) |mode| {
                if (mode.id == id) {
                    return @as(f32, @floatFromInt(mode.dotClock)) / @as(f32, @floatFromInt(mode.hTotal * mode.vTotal));
                }
            }
        }
        return null;
    }

    fn createBlankCursor(self: *Window) h.Cursor {
        const pixmap = c.XCreatePixmap(globals.display, self.window, 1, 1, 1);
        const gc = c.XCreateGC(globals.display, pixmap, 0, null);
        defer _ = c.XFreeGC(globals.display, gc);
        _ = c.XDrawPoint(globals.display, pixmap, gc, 0, 0);
        var color = std.mem.zeroes(h.XColor);
        return c.XCreatePixmapCursor(globals.display, pixmap, pixmap, &color, &color, 0, 0);
    }
};

pub const Framebuffer = struct {
    image: *h.XImage,
    gc: h.GC,
    pixels: []u32,
    size: wio.Size,

    pub fn destroy(self: *Framebuffer) void {
        self.image.data = null;
        _ = c.XFree(self.image);
        _ = c.XFreeGC(globals.display, self.gc);
        internal.allocator.free(self.pixels);
    }

    pub fn setPixel(self: *Framebuffer, x: usize, y: usize, rgb: u32) void {
        std.mem.writeInt(u32, std.mem.asBytes(&self.pixels[y * self.size.width + x]), rgb, .little);
    }
};

pub const GlContext = struct {
    context: h.GLXContext,

    pub fn destroy(self: GlContext) void {
        c.glXDestroyContext(globals.display, self.context);
    }
};

pub fn glGetProcAddress(name: [*:0]const u8) ?*const anyopaque {
    return c.glXGetProcAddress(name);
}

pub fn glReleaseCurrentContext() void {
    _ = c.glXMakeCurrent(globals.display, h.None, null);
}

pub fn getRequiredVulkanInstanceExtensions() []const [*:0]const u8 {
    return &.{ "VK_KHR_surface", "VK_KHR_xlib_surface" };
}

fn preeditStart(_: h.XIC, _: h.XPointer, _: h.XPointer) callconv(.c) c_int {
    return -1; // no size limit
}

fn preeditDone(_: h.XIC, window: *Window, _: h.XPointer) callconv(.c) void {
    window.preedit_string.clearRetainingCapacity();
    internal.sendEvent(window.event_fn_data, .preview_reset);
}

fn preeditDraw(_: h.XIC, window: *Window, data: *h.XIMPreeditDrawCallbackStruct) callconv(.c) void {
    const chg_first = std.math.cast(u16, data.chg_first) orelse return;
    const chg_length = std.math.cast(u16, data.chg_length) orelse return;
    const caret = std.math.cast(u16, data.caret) orelse return;

    var cursor: [2]u16 = .{ caret, caret };

    if (@as(?*h.XIMText, data.text)) |text| {
        if (text.encoding_is_wchar == h.False) {
            if (text.string.multi_byte) |string| {
                window.preedit_string.replaceRangeAssumeCapacity(chg_first, chg_length, &.{});
                const view = std.unicode.Utf8View.init(std.mem.sliceTo(string, 0)) catch return;
                var iter = view.iterator();
                var i = chg_first;
                while (iter.nextCodepoint()) |char| : (i += 1) {
                    window.preedit_string.insert(internal.allocator, i, char) catch return;
                }
            }
        }

        if (text.feedback) |feedback| {
            var start: u16 = 0;
            var end: u16 = 0;
            while (start < text.length) : (start += 1) {
                if (feedback[start] & h.XIMReverse != 0) {
                    end = start;
                    while (end < text.length and feedback[end] == feedback[start]) : (end += 1) {}
                    cursor = .{ chg_first + start, chg_first + end };
                    break;
                }
            }
        }
    } else {
        window.preedit_string.replaceRangeAssumeCapacity(chg_first, chg_length, &.{});
    }

    internal.sendEvent(window.event_fn_data, .preview_reset);
    for (window.preedit_string.items) |char| {
        internal.sendEvent(window.event_fn_data, .{ .preview_char = char });
    }
    if (window.preedit_string.items.len > 0) {
        internal.sendEvent(window.event_fn_data, .{ .preview_cursor = cursor });
    }
}

fn drawAvailableThread(window: *Window) void {
    const thread_display = c.XOpenDisplay(null);
    defer _ = c.XCloseDisplay(thread_display);
    while (window.draw_available_ns > 0) {
        var event: h.XEvent = .{
            .xexpose = .{
                .type = h.Expose,
                .window = window.window,
                .x = 0,
                .y = 0,
                .width = 1,
                .height = 1,
                .count = 0,
            },
        };
        _ = c.XSendEvent(thread_display, window.window, h.False, h.NoEventMask, &event);
        _ = c.XFlush(thread_display);
        std.Io.sleep(internal.io, .{ .nanoseconds = window.draw_available_ns }, .awake) catch {};
    }
}

fn handle(event: *h.XEvent) void {
    if (event.type == globals.xkb_event_code) {
        const xkb_event: *h.XkbEvent = @ptrCast(event);
        switch (xkb_event.any.xkb_type) {
            h.XkbStateNotify => {
                globals.xkb_mods = xkb_event.state.mods;

                var focus: h.Window = undefined;
                var revert_to: c_int = undefined;
                _ = c.XGetInputFocus(globals.display, &focus, &revert_to);
                var message: h.XEvent = .{ .xclient = .{
                    .type = h.ClientMessage,
                    .window = focus,
                    .format = 8,
                } };
                _ = c.XSendEvent(globals.display, focus, h.True, h.NoEventMask, &message);
            },
            else => {},
        }
        return;
    }

    if (event.type == h.SelectionRequest) {
        const requestor = event.xselectionrequest.requestor;
        const target = event.xselectionrequest.target;
        var property = event.xselectionrequest.property;
        if (property == h.None) property = target;

        if (target == atoms.TARGETS) {
            const targets = [_]h.Atom{ atoms.TARGETS, atoms.UTF8_STRING };
            _ = c.XChangeProperty(globals.display, requestor, property, h.XA_ATOM, 32, h.PropModeReplace, @ptrCast(&targets), targets.len);
        } else if (target == atoms.UTF8_STRING) {
            _ = c.XChangeProperty(globals.display, requestor, property, atoms.UTF8_STRING, 8, h.PropModeReplace, globals.clipboard_text.ptr, std.math.lossyCast(c_int, globals.clipboard_text.len));
        } else {
            property = h.None;
        }

        var reply = h.XEvent{
            .xselection = .{
                .type = h.SelectionNotify,
                .requestor = requestor,
                .selection = event.xselectionrequest.selection,
                .target = target,
                .property = property,
                .time = h.CurrentTime,
            },
        };
        _ = c.XSendEvent(globals.display, requestor, h.True, h.NoEventMask, &reply);

        return;
    }

    const window = globals.windows.get(event.xany.window) orelse {
        _ = c.XFilterEvent(event, h.None);
        return;
    };

    if (window.xkb_mods != globals.xkb_mods) {
        internal.sendEvent(window.event_fn_data, .{
            .modifiers = .{
                .control = (globals.xkb_mods & h.ControlMask != 0),
                .shift = (globals.xkb_mods & h.ShiftMask != 0),
                .alt = (globals.xkb_mods & h.Mod1Mask != 0),
                .gui = (globals.xkb_mods & h.Mod4Mask != 0),
            },
        });
        window.xkb_mods = globals.xkb_mods;
    }

    if (window.text and c.XFilterEvent(event, h.None) == h.True) {
        return;
    }

    if (event.type == globals.xrr_event_base + h.RRNotify) {
        if (window.draw_available_ns != 0) {
            window.updateRefreshRate();
        }
    }

    switch (event.type) {
        h.ClientMessage => {
            if (event.xclient.message_type == atoms.WM_PROTOCOLS) {
                if (event.xclient.data.l[0] == atoms.WM_DELETE_WINDOW) {
                    internal.sendEvent(window.event_fn_data, .close);
                }
            } else if (build_options.drop) {
                if (event.xclient.message_type == atoms.XdndEnter) {
                    window.drop.xdnd_source = @intCast(event.xclient.data.l[0]);
                    window.drop.xdnd_version = @intCast(event.xclient.data.l[1] >> 24);
                    const use_list = event.xclient.data.l[1] & 1 != 0;
                    window.drop.xdnd_req = h.None;
                    window.drop.xdnd_is_text = false;
                    if (use_list) {
                        var actual_type: h.Atom = undefined;
                        var actual_format: c_int = undefined;
                        var nitems: c_ulong = undefined;
                        var bytes_after: c_ulong = undefined;
                        var data: [*]u8 = undefined;
                        _ = c.XGetWindowProperty(globals.display, window.drop.xdnd_source, atoms.XdndTypeList, 0, std.math.maxInt(c_long), h.False, h.XA_ATOM, &actual_type, &actual_format, &nitems, &bytes_after, @ptrCast(&data));
                        defer _ = c.XFree(data);
                        for (@as([*]h.Atom, @ptrCast(@alignCast(data)))[0..nitems]) |atom| {
                            if (atom == atoms.@"text/uri-list") {
                                window.drop.xdnd_req = atom;
                                window.drop.xdnd_is_text = false;
                                break;
                            } else if ((atom == atoms.@"text/plain;charset=utf-8" or atom == atoms.UTF8_STRING) and window.drop.xdnd_req == h.None) {
                                window.drop.xdnd_req = atom;
                                window.drop.xdnd_is_text = true;
                            }
                        }
                    } else {
                        for (1..4) |i| {
                            const atom: h.Atom = @bitCast(event.xclient.data.l[i]);
                            if (atom == atoms.@"text/uri-list") {
                                window.drop.xdnd_req = atom;
                                window.drop.xdnd_is_text = false;
                                break;
                            } else if ((atom == atoms.@"text/plain;charset=utf-8" or atom == atoms.UTF8_STRING) and window.drop.xdnd_req == h.None) {
                                window.drop.xdnd_req = atom;
                                window.drop.xdnd_is_text = true;
                            }
                        }
                    }
                } else if (event.xclient.message_type == atoms.XdndPosition) {
                    const root_x: c_int = @intCast(event.xclient.data.l[2] >> 16);
                    const root_y: c_int = @intCast(event.xclient.data.l[2] & 0xffff);
                    var win_x: c_int = undefined;
                    var win_y: c_int = undefined;
                    var child: h.Window = undefined;
                    _ = c.XTranslateCoordinates(globals.display, h.DefaultRootWindow(globals.display), window.window, root_x, root_y, &win_x, &win_y, &child);
                    if (std.math.cast(i16, win_x)) |x| {
                        if (std.math.cast(i16, win_y)) |y| {
                            internal.sendEvent(window.event_fn_data, .{ .drop_position = .{ .x = x, .y = y } });
                        }
                    }

                    var reply = h.XEvent{ .xclient = std.mem.zeroInit(h.XClientMessageEvent, .{
                        .type = h.ClientMessage,
                        .display = globals.display,
                        .window = window.drop.xdnd_source,
                        .message_type = atoms.XdndStatus,
                        .format = 32,
                    }) };
                    reply.xclient.data.l[0] = @bitCast(@as(c_ulong, window.window));
                    reply.xclient.data.l[1] = if (window.drop.xdnd_req != h.None) 1 else 0;
                    reply.xclient.data.l[4] = @bitCast(atoms.XdndActionCopy);
                    _ = c.XSendEvent(globals.display, window.drop.xdnd_source, h.False, h.NoEventMask, &reply);
                    _ = c.XFlush(globals.display);
                } else if (event.xclient.message_type == atoms.XdndLeave) {
                    internal.sendEvent(window.event_fn_data, .drop_end);
                    window.drop.xdnd_source = 0;
                    window.drop.xdnd_req = h.None;
                } else if (event.xclient.message_type == atoms.XdndDrop) {
                    if (window.drop.xdnd_req == h.None) {
                        var reply = h.XEvent{ .xclient = std.mem.zeroInit(h.XClientMessageEvent, .{
                            .type = h.ClientMessage,
                            .display = globals.display,
                            .window = window.drop.xdnd_source,
                            .message_type = atoms.XdndFinished,
                            .format = 32,
                        }) };
                        reply.xclient.data.l[0] = @bitCast(@as(c_ulong, window.window));
                        _ = c.XSendEvent(globals.display, window.drop.xdnd_source, h.False, h.NoEventMask, &reply);
                    } else {
                        const time: h.Time = if (window.drop.xdnd_version >= 1) @intCast(event.xclient.data.l[2]) else h.CurrentTime;
                        _ = c.XConvertSelection(globals.display, atoms.XdndSelection, window.drop.xdnd_req, atoms.SELECTION, window.window, time);
                    }
                }
            }
        },
        h.FocusIn => {
            internal.sendEvent(window.event_fn_data, .focused);
            window.warped = false;
        },
        h.FocusOut => internal.sendEvent(window.event_fn_data, .unfocused),
        h.Expose => {
            if (event.xexpose.count == 0) {
                internal.sendEvent(window.event_fn_data, .draw);
            }
        },
        h.ConfigureNotify => {
            var states: [*]c_long = undefined;
            var actual_type: h.Atom = undefined;
            var actual_format: c_int = undefined;
            var count: c_ulong = undefined;
            var bytes_after: c_ulong = undefined;
            _ = c.XGetWindowProperty(globals.display, window.window, atoms._NET_WM_STATE, 0, std.math.maxInt(c_long), h.False, h.XA_ATOM, &actual_type, &actual_format, &count, &bytes_after, @ptrCast(&states));
            defer _ = c.XFree(states);

            var mode = wio.WindowMode.normal;
            var maximized_vert = false;
            var maximized_horz = false;
            if (actual_type == h.XA_ATOM and actual_format == 32) {
                for (states[0..count]) |state| {
                    if (state == atoms._NET_WM_STATE_MAXIMIZED_VERT) {
                        maximized_vert = true;
                    } else if (state == atoms._NET_WM_STATE_MAXIMIZED_HORZ) {
                        maximized_horz = true;
                    } else if (state == atoms._NET_WM_STATE_FULLSCREEN) {
                        mode = .fullscreen;
                    }
                }
            }
            if (mode == .normal and maximized_horz and maximized_vert) mode = .maximized;
            internal.sendEvent(window.event_fn_data, .{ .mode = mode });

            window.position = .{ .x = std.math.lossyCast(i16, event.xconfigure.x), .y = std.math.lossyCast(i16, event.xconfigure.y) };
            internal.sendEvent(window.event_fn_data, .{ .position = window.position });

            if (window.draw_available_ns != 0) {
                window.updateRefreshRate();
            }

            window.size = wio.Size{ .width = std.math.lossyCast(u16, event.xconfigure.width), .height = std.math.lossyCast(u16, event.xconfigure.height) };
            internal.sendEvent(window.event_fn_data, .{ .size_logical = window.size });
            internal.sendEvent(window.event_fn_data, .{ .size_physical = window.size });
            internal.sendEvent(window.event_fn_data, .draw);
        },
        h.KeyPress => handleKeyPress(window, event, false),
        h.KeyRelease => {
            if (c.XPending(globals.display) > 0) {
                // key repeats are sent as a consecutive release and press
                var next: h.XEvent = undefined;
                _ = c.XPeekEvent(globals.display, &next);
                if (next.type == h.KeyPress and next.xkey.time == event.xkey.time) {
                    _ = c.XNextEvent(globals.display, &next);
                    handleKeyPress(window, &next, true);
                    return;
                }
            }
            const physical = globals.keycodes[event.xkey.keycode - 8];
            if (@backingInt(physical) != 0) {
                const sym = c.XLookupKeysym(&event.xkey, 0);
                internal.sendEvent(window.event_fn_data, .{ .key_release = .{ .physical = physical, .logical = convertSym(sym) orelse physical } });
            }
        },
        h.ButtonPress => {
            const button: wio.MouseButton = switch (event.xbutton.button) {
                1 => .left,
                2 => .middle,
                3 => .right,
                4 => return internal.sendEvent(window.event_fn_data, .{ .scroll_vertical = -1 }),
                5 => return internal.sendEvent(window.event_fn_data, .{ .scroll_vertical = 1 }),
                6 => return internal.sendEvent(window.event_fn_data, .{ .scroll_horizontal = -1 }),
                7 => return internal.sendEvent(window.event_fn_data, .{ .scroll_horizontal = 1 }),
                8 => .back,
                9 => .forward,
                else => return,
            };
            internal.sendEvent(window.event_fn_data, .{ .mouse_press = button });
        },
        h.ButtonRelease => {
            const button: wio.MouseButton = switch (event.xbutton.button) {
                1 => .left,
                2 => .middle,
                3 => .right,
                8 => .back,
                9 => .forward,
                else => return,
            };
            internal.sendEvent(window.event_fn_data, .{ .mouse_release = button });
        },
        h.MotionNotify => {
            if (window.relative_mouse) {
                const dx = event.xmotion.x - (window.size.width / 2);
                const dy = event.xmotion.y - (window.size.height / 2);
                if (dx != 0 or dy != 0) {
                    if (window.warped) {
                        const x = std.math.cast(i16, dx) orelse return;
                        const y = std.math.cast(i16, dy) orelse return;
                        internal.sendEvent(window.event_fn_data, .{ .mouse_relative = .{ .x = x, .y = y } });
                    }
                    _ = c.XWarpPointer(globals.display, h.None, window.window, 0, 0, 0, 0, window.size.width / 2, window.size.height / 2);
                    window.warped = true;
                }
            } else {
                const x = std.math.cast(i16, event.xmotion.x) orelse return;
                const y = std.math.cast(i16, event.xmotion.y) orelse return;
                internal.sendEvent(window.event_fn_data, .{ .mouse = .{ .x = x, .y = y } });
            }
        },
        h.LeaveNotify => {
            internal.sendEvent(window.event_fn_data, .mouse_leave);
        },
        h.SelectionNotify => {
            if (build_options.drop and window.drop.xdnd_req != h.None and event.xselection.property != h.None and event.xselection.selection == atoms.XdndSelection) {
                if (window.drop.callback) |callback| {
                    var actual_type: h.Atom = undefined;
                    var actual_format: c_int = undefined;
                    var nitems: c_ulong = undefined;
                    var bytes_after: c_ulong = undefined;
                    var data: [*]u8 = undefined;
                    _ = c.XGetWindowProperty(globals.display, window.window, atoms.SELECTION, 0, std.math.maxInt(c_long), h.True, h.AnyPropertyType, &actual_type, &actual_format, &nitems, &bytes_after, @ptrCast(&data));
                    defer _ = c.XFree(data);

                    if (actual_format == 8) {
                        if (window.drop.xdnd_is_text) {
                            callback.call(.{ .text = data[0..nitems] });
                        } else {
                            var iter = std.mem.splitAny(u8, data[0..nitems], "\r\n");
                            while (iter.next()) |line| {
                                if (line.len == 0 or line[0] == '#') continue;
                                const prefix = "file://";
                                if (!std.mem.startsWith(u8, line, prefix)) continue;
                                callback.call(.{ .file = std.Uri.percentDecodeInPlace(@constCast(line)) });
                            }
                        }
                    }
                }
                internal.sendEvent(window.event_fn_data, .drop_end);

                var reply = h.XEvent{ .xclient = std.mem.zeroInit(h.XClientMessageEvent, .{
                    .type = h.ClientMessage,
                    .display = globals.display,
                    .window = window.drop.xdnd_source,
                    .message_type = atoms.XdndFinished,
                    .format = 32,
                }) };
                reply.xclient.data.l[0] = @bitCast(@as(c_ulong, window.window));
                reply.xclient.data.l[1] = 1;
                reply.xclient.data.l[2] = @bitCast(atoms.XdndActionCopy);
                _ = c.XSendEvent(globals.display, window.drop.xdnd_source, h.False, h.NoEventMask, &reply);
                _ = c.XFlush(globals.display);

                window.drop.xdnd_source = 0;
                window.drop.xdnd_req = h.None;
            } else if (event.xselection.property != h.None) {
                if (window.clipboardTextFn) |clipboardTextFn| {
                    var actual_type: h.Atom = undefined;
                    var actual_format: c_int = undefined;
                    var nitems: c_ulong = undefined;
                    var bytes_after: c_ulong = undefined;
                    var property: [*]u8 = undefined;
                    _ = c.XGetWindowProperty(globals.display, window.window, atoms.SELECTION, 0, std.math.maxInt(c_long), h.True, h.AnyPropertyType, &actual_type, &actual_format, &nitems, &bytes_after, @ptrCast(&property));
                    defer _ = c.XFree(property);

                    if (actual_type == atoms.INCR) {
                        window.clipboard_incr = true;
                        window.clipboard_incr_text.clearRetainingCapacity();
                    } else {
                        window.clipboard_incr = false;
                        clipboardTextFn(window.clipboard_text_fn_data, property[0..nitems]);
                        window.clipboardTextFn = null;
                    }
                }
            }
        },
        h.PropertyNotify => {
            if (window.clipboard_incr and event.xproperty.atom == atoms.SELECTION and event.xproperty.state == h.PropertyNewValue) {
                if (window.clipboardTextFn) |clipboardTextFn| {
                    var actual_type: h.Atom = undefined;
                    var actual_format: c_int = undefined;
                    var nitems: c_ulong = undefined;
                    var bytes_after: c_ulong = undefined;
                    var property: [*]u8 = undefined;
                    _ = c.XGetWindowProperty(globals.display, window.window, atoms.SELECTION, 0, std.math.maxInt(c_long), h.True, h.AnyPropertyType, &actual_type, &actual_format, &nitems, &bytes_after, @ptrCast(&property));
                    defer _ = c.XFree(property);

                    if (nitems == 0) {
                        clipboardTextFn(window.clipboard_text_fn_data, window.clipboard_incr_text.items);
                        window.clipboardTextFn = null;
                        window.clipboard_incr = false;
                        window.clipboard_incr_text.clearRetainingCapacity();
                    } else {
                        window.clipboard_incr_text.appendSlice(internal.allocator, property[0..nitems]) catch {
                            window.clipboard_incr = false;
                            window.clipboard_incr_text.clearRetainingCapacity();
                        };
                    }
                }
            }
        },
        else => {},
    }
}

fn handleKeyPress(window: *Window, event: *h.XEvent, repeat: bool) void {
    if (event.xkey.keycode != 0) {
        const physical = globals.keycodes[event.xkey.keycode - 8];
        if (@backingInt(physical) != 0) {
            const sym = c.XLookupKeysym(&event.xkey, 0);
            const keys: wio.Event.Keys = .{ .physical = physical, .logical = convertSym(sym) orelse physical };
            internal.sendEvent(window.event_fn_data, if (repeat) .{ .key_repeat = keys } else .{ .key_press = keys });
        }
    }

    if (window.text) {
        var stack: [4]u8 = undefined;
        const len = c.Xutf8LookupString(window.ic, &event.xkey, &stack, stack.len, null, null);
        var slice: []u8 = undefined;
        if (len > stack.len) {
            slice = internal.allocator.alloc(u8, @intCast(len)) catch return;
            _ = c.Xutf8LookupString(window.ic, &event.xkey, slice.ptr, len, null, null);
        } else {
            slice = stack[0..@intCast(len)];
        }
        defer if (len > stack.len) internal.allocator.free(slice);

        const view = std.unicode.Utf8View.init(slice) catch return;
        var iter = view.iterator();
        while (iter.nextCodepoint()) |codepoint| {
            if (codepoint >= ' ' and codepoint != 0x7F) {
                internal.sendEvent(window.event_fn_data, .{ .char = codepoint });
            }
        }
    }
}

fn convertSym(sym: c_ulong) ?wio.Key {
    return switch (sym) {
        h.XK_BackSpace => .backspace,
        h.XK_Tab => .tab,
        h.XK_Return => .enter,
        h.XK_Pause => .pause,
        h.XK_Scroll_Lock => .scroll_lock,
        h.XK_Escape => .escape,
        h.XK_Delete => .delete,
        h.XK_Home => .home,
        h.XK_Left => .left,
        h.XK_Up => .up,
        h.XK_Right => .right,
        h.XK_Down => .down,
        h.XK_Prior => .page_up,
        h.XK_Next => .page_down,
        h.XK_End => .end,
        h.XK_Insert => .insert,
        h.XK_F1 => .f1,
        h.XK_F2 => .f2,
        h.XK_F3 => .f3,
        h.XK_F4 => .f4,
        h.XK_F5 => .f5,
        h.XK_F6 => .f6,
        h.XK_F7 => .f7,
        h.XK_F8 => .f8,
        h.XK_F9 => .f9,
        h.XK_F10 => .f10,
        h.XK_F11 => .f11,
        h.XK_F12 => .f12,
        h.XK_F13 => .f13,
        h.XK_F14 => .f14,
        h.XK_F15 => .f15,
        h.XK_F16 => .f16,
        h.XK_F17 => .f17,
        h.XK_F18 => .f18,
        h.XK_F19 => .f19,
        h.XK_F20 => .f20,
        h.XK_F21 => .f21,
        h.XK_F22 => .f22,
        h.XK_F23 => .f23,
        h.XK_F24 => .f24,
        h.XK_Shift_L => .left_shift,
        h.XK_Shift_R => .right_shift,
        h.XK_Control_L => .left_control,
        h.XK_Control_R => .right_control,
        h.XK_Caps_Lock => .caps_lock,
        h.XK_Alt_L => .left_alt,
        h.XK_Alt_R => .right_alt,
        h.XK_Super_L => .left_gui,
        h.XK_space => .space,
        h.XK_apostrophe => .apostrophe,
        h.XK_comma => .comma,
        h.XK_minus => .minus,
        h.XK_period => .dot,
        h.XK_slash => .slash,
        h.XK_0 => .@"0",
        h.XK_1 => .@"1",
        h.XK_2 => .@"2",
        h.XK_3 => .@"3",
        h.XK_4 => .@"4",
        h.XK_5 => .@"5",
        h.XK_6 => .@"6",
        h.XK_7 => .@"7",
        h.XK_8 => .@"8",
        h.XK_9 => .@"9",
        h.XK_semicolon => .semicolon,
        h.XK_equal => .equals,
        h.XK_bracketleft => .left_bracket,
        h.XK_backslash => .backslash,
        h.XK_bracketright => .right_bracket,
        h.XK_grave => .grave,
        h.XK_a => .a,
        h.XK_b => .b,
        h.XK_c => .c,
        h.XK_d => .d,
        h.XK_e => .e,
        h.XK_f => .f,
        h.XK_g => .g,
        h.XK_h => .h,
        h.XK_i => .i,
        h.XK_j => .j,
        h.XK_k => .k,
        h.XK_l => .l,
        h.XK_m => .m,
        h.XK_n => .n,
        h.XK_o => .o,
        h.XK_p => .p,
        h.XK_q => .q,
        h.XK_r => .r,
        h.XK_s => .s,
        h.XK_t => .t,
        h.XK_u => .u,
        h.XK_v => .v,
        h.XK_w => .w,
        h.XK_x => .x,
        h.XK_y => .y,
        h.XK_z => .z,
        else => null,
    };
}

fn convertKey(name: [4]u8) ?wio.Key {
    const kvs = [_]struct { *const [4]u8, wio.Key }{
        .{ "ESC\x00", .escape },
        .{ "AE01", .@"1" },
        .{ "AE02", .@"2" },
        .{ "AE03", .@"3" },
        .{ "AE04", .@"4" },
        .{ "AE05", .@"5" },
        .{ "AE06", .@"6" },
        .{ "AE07", .@"7" },
        .{ "AE08", .@"8" },
        .{ "AE09", .@"9" },
        .{ "AE10", .@"0" },
        .{ "AE11", .minus },
        .{ "AE12", .equals },
        .{ "BKSP", .backspace },
        .{ "TAB\x00", .tab },
        .{ "AD01", .q },
        .{ "AD02", .w },
        .{ "AD03", .e },
        .{ "AD04", .r },
        .{ "AD05", .t },
        .{ "AD06", .y },
        .{ "AD07", .u },
        .{ "AD08", .i },
        .{ "AD09", .o },
        .{ "AD10", .p },
        .{ "AD11", .left_bracket },
        .{ "AD12", .right_bracket },
        .{ "RTRN", .enter },
        .{ "LCTL", .left_control },
        .{ "AC01", .a },
        .{ "AC02", .s },
        .{ "AC03", .d },
        .{ "AC04", .f },
        .{ "AC05", .g },
        .{ "AC06", .h },
        .{ "AC07", .j },
        .{ "AC08", .k },
        .{ "AC09", .l },
        .{ "AC10", .semicolon },
        .{ "AC11", .apostrophe },
        .{ "TLDE", .grave },
        .{ "LFSH", .left_shift },
        .{ "BKSL", .backslash },
        .{ "AB01", .z },
        .{ "AB02", .x },
        .{ "AB03", .c },
        .{ "AB04", .v },
        .{ "AB05", .b },
        .{ "AB06", .n },
        .{ "AB07", .m },
        .{ "AB08", .comma },
        .{ "AB09", .dot },
        .{ "AB10", .slash },
        .{ "RTSH", .right_shift },
        .{ "KPMU", .kp_star },
        .{ "LALT", .left_alt },
        .{ "SPCE", .space },
        .{ "CAPS", .caps_lock },
        .{ "FK01", .f1 },
        .{ "FK02", .f2 },
        .{ "FK03", .f3 },
        .{ "FK04", .f4 },
        .{ "FK05", .f5 },
        .{ "FK06", .f6 },
        .{ "FK07", .f7 },
        .{ "FK08", .f8 },
        .{ "FK09", .f9 },
        .{ "FK10", .f10 },
        .{ "NMLK", .num_lock },
        .{ "SCLK", .scroll_lock },
        .{ "KP7\x00", .kp_7 },
        .{ "KP8\x00", .kp_8 },
        .{ "KP9\x00", .kp_9 },
        .{ "KPSU", .kp_minus },
        .{ "KP4\x00", .kp_4 },
        .{ "KP5\x00", .kp_5 },
        .{ "KP6\x00", .kp_6 },
        .{ "KPAD", .kp_plus },
        .{ "KP1\x00", .kp_1 },
        .{ "KP2\x00", .kp_2 },
        .{ "KP3\x00", .kp_3 },
        .{ "KP0\x00", .kp_0 },
        .{ "KPDL", .kp_dot },
        .{ "LSGT", .iso_backslash },
        .{ "FK11", .f11 },
        .{ "FK12", .f12 },
        .{ "AB11", .international1 },
        .{ "HENK", .international4 },
        .{ "HKTG", .international2 },
        .{ "MUHE", .international5 },
        .{ "KPEN", .kp_enter },
        .{ "RCTL", .right_control },
        .{ "KPDV", .kp_slash },
        .{ "PRSC", .print_screen },
        .{ "RALT", .right_alt },
        .{ "HOME", .home },
        .{ "UP\x00\x00", .up },
        .{ "PGUP", .page_up },
        .{ "LEFT", .left },
        .{ "RGHT", .right },
        .{ "END\x00", .end },
        .{ "DOWN", .down },
        .{ "PGDN", .page_down },
        .{ "INS\x00", .insert },
        .{ "DELE", .delete },
        .{ "KPEQ", .kp_equals },
        .{ "PAUS", .pause },
        .{ "KPPT", .kp_comma },
        .{ "HNGL", .lang1 },
        .{ "HJCV", .lang2 },
        .{ "AE13", .international3 },
        .{ "LWIN", .left_gui },
        .{ "RWIN", .right_gui },
        .{ "COMP", .application },
    };
    comptime var keys: [kvs.len]u32 = undefined;
    comptime var values: [kvs.len]wio.Key = undefined;
    comptime for (&keys, &values, kvs) |*key, *value, kv| {
        key.* = @bitCast(kv[0].*);
        value.* = kv[1];
    };
    for (keys, values) |key, value| if (key == @as(u32, @bitCast(name))) return value;
    return null;
}
