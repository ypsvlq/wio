class Wio {
    constructor(canvases) {
        /** @type {WebAssembly.Memory} */
        this.memory = undefined;

        /** @type {WebAssembly.Module} */
        this.module = undefined;

        /** @type {WebAssembly.Instance} */
        this.instance = undefined;

        /** @type {HTMLCanvasElement[]} */
        this.canvases = canvases;

        this.objects = [,];

        this.draw_available_windows = [];

        this.modifiers = 0;

        this.gamepads = navigator.getGamepads();

        this.buffer = "";
    }

    run(memory, module, instance) {
        this.memory = memory;
        this.module = module;
        this.instance = instance;
        this.instance.exports._start();
        this.loop();

        if (this.instance.exports.wioJoystick !== undefined) {
            addEventListener("gamepadconnected", (event) => {
                this.gamepads = navigator.getGamepads();
                this.instance.exports.wioJoystick(event.gamepad.index);
            });
        }
    }

    loop() {
        for (const id of this.draw_available_windows) {
            this.instance.exports.wioEvent(this.objects[id].data, 5);
        }
        if (this.instance.exports.wioLoop()) {
            requestAnimationFrame(() => this.loop());
        }
    }

    getString(ptr, len) {
        return new TextDecoder().decode(new Uint8Array(this.memory.buffer, ptr, len).slice());
    }

    pushObject(object) {
        const index = this.objects.indexOf(null);
        if (index !== -1) {
            this.objects[index] = object;
            return index;
        } else {
            return this.objects.push(object) - 1;
        }
    }

    updateModifiers(data, event) {
        const modifiers = (event.ctrlKey | event.shiftKey << 1 | event.altKey << 2 | event.metaKey << 3);
        if (modifiers != this.modifiers) {
            this.modifiers = modifiers;
            this.instance.exports.wioEvent(data, 11, this.modifiers);
        }
    }

    imports = {
        write: (ptr, len) => {
            this.buffer += this.getString(ptr, len);
        },

        flush: () => {
            console.log(this.buffer);
            this.buffer = "";
        },

        messageBox: (ptr, len) => {
            alert(this.getString(ptr, len));
        },

        openUri: (ptr, len) => {
            open(this.getString(ptr, len));
        },

        createWindow: (data, drop_callback, drop_callback_data) => {
            const canvas = this.canvases.shift();
            if (canvas === undefined) throw new Error("no canvas available");

            const wioEvent = this.instance.exports.wioEvent;

            const input = document.createElement("input");
            input.tabIndex = -1;
            input.style.display = "none";
            input.style.opacity = "0";
            input.style.position = "absolute";
            input.style.border = "0px";
            input.style.padding = "0px";
            input.addEventListener("input", (event) => {
                switch (event.inputType) {
                    case "insertText":
                    case "insertCompositionText":
                    case "insertFromPaste":
                    case "insertFromPasteAsQuotation":
                    case "insertFromDrop":
                    case "insertTranspose":
                    case "insertReplacementText":
                    case "insertFromYank":
                        if (event.inputType === "insertCompositionText") {
                            wioEvent(data, 13);
                        }
                        for (const char of event.data) {
                            wioEvent(data, (event.isComposing ? 14 : 12), char.codePointAt(0));
                        }
                        if (!event.isComposing) {
                            input.value = "";
                        }
                        break;
                }
            });
            input.addEventListener("keydown", (event) => canvas.dispatchEvent(new KeyboardEvent("keydown", event)));
            input.addEventListener("keyup", (event) => canvas.dispatchEvent(new KeyboardEvent("keyup", event)));
            canvas.parentElement.appendChild(input);

            const window = {
                canvas: canvas,
                input: input,
                data: data,
                text: false,
                relative_mouse: false,
                relative_mouse_unadjusted: false,
                cursor: "default",
            };

            new ResizeObserver(() => {
                if (canvas.style.width === "" || canvas.style.width === "") {
                    const style = getComputedStyle(canvas);
                    canvas.style.width = style.width;
                    canvas.style.height = style.height;
                }
                canvas.width = canvas.scrollWidth * devicePixelRatio;
                canvas.height = canvas.scrollHeight * devicePixelRatio;
                wioEvent(data, 6, (document.fullscreenElement === canvas) ? 2 : 0);
                wioEvent(data, 8, canvas.scrollWidth, canvas.scrollHeight);
                wioEvent(data, 9, canvas.width, canvas.height);
                wioEvent(data, 10, 0, 0, devicePixelRatio)
                wioEvent(data, 5);
            }).observe(canvas);
            canvas.addEventListener("contextmenu", (event) => event.preventDefault());
            canvas.addEventListener("focus", () => {
                wioEvent(data, 1);
                if (window.text) {
                    input.focus();
                }
            });
            canvas.addEventListener("blur", () => {
                if (!window.text) {
                    wioEvent(data, 2);
                }
            });
            canvas.addEventListener("keydown", (event) => {
                event.preventDefault();
                const key = Wio.keys[event.code];
                if (key) wioEvent(data, event.repeat ? 17 : 16, key);
                this.updateModifiers(data, event);
            });
            canvas.addEventListener("keyup", (event) => {
                const key = Wio.keys[event.code];
                if (key) wioEvent(data, 18, key);
                this.updateModifiers(data, event);
            });
            canvas.addEventListener("mousedown", (event) => {
                const button = Wio.buttons[event.button];
                if (button !== undefined) wioEvent(data, 19, button);
                if (window.relative_mouse) canvas.requestPointerLock({ unadjustedMovement: window.relative_mouse_unadjusted });
                this.updateModifiers(data, event);
            });
            canvas.addEventListener("mouseup", (event) => {
                const button = Wio.buttons[event.button];
                if (button !== undefined) wioEvent(data, 20, button);
            });
            canvas.addEventListener("mousemove", (event) => {
                if (!window.relative_mouse) {
                    wioEvent(data, 21, event.offsetX, event.offsetY);
                } else {
                    wioEvent(data, 22, event.movementX, event.movementY);
                }
                this.updateModifiers(data, event);
            });
            canvas.addEventListener("mouseleave", () => wioEvent(data, 23));
            canvas.addEventListener("wheel", (event) => {
                event.preventDefault();
                if (event.deltaY !== 0) wioEvent(data, 24, 0, 0, event.deltaY);
                if (event.deltaX !== 0) wioEvent(data, 25, 0, 0, event.deltaX);
            });
            canvas.addEventListener("dragover", (event) => {
                event.preventDefault();
                wioEvent(data, 32, event.offsetX, event.offsetY)
            });
            canvas.addEventListener("drop", (event) => {
                event.preventDefault();
                if (this.instance.exports.wioDropCallback !== undefined) {
                    const text = event.dataTransfer.getData("text/plain");
                    if (text.length > 0) {
                        const utf8 = new TextEncoder().encode(text);
                        const ptr = this.instance.exports.wioDropResize(utf8.length);
                        if (ptr !== 0) {
                            new Uint8Array(this.memory.buffer, ptr).set(utf8);
                            this.instance.exports.wioDropCallback(drop_callback, drop_callback_data);
                        }
                    }
                }
                wioEvent(data, 33);
            });

            return this.pushObject(window);
        },

        enableTextInput: (id, x, y) => {
            this.objects[id].text = true;
            const rect = this.objects[id].canvas.getBoundingClientRect();
            this.objects[id].input.style.left = `${rect.x + x}px`;
            this.objects[id].input.style.top = `${rect.y + y}px`;
            this.objects[id].input.style.display = "unset";
            if (document.activeElement === this.objects[id].canvas) {
                this.objects[id].input.focus();
            }
        },

        disableTextInput: (id) => {
            this.objects[id].text = false;
            this.objects[id].input.style.display = "none";
            if (document.activeElement === this.objects[id].input) {
                this.objects[id].canvas.focus();
            }
        },

        enableRelativeMouse: (id, unadjusted) => {
            this.objects[id].relative_mouse = true;
            this.objects[id].relative_mouse_unadjusted = unadjusted;
            this.objects[id].canvas.requestPointerLock({ unadjustedMovement: unadjusted });
        },

        disableRelativeMouse: (id) => {
            this.objects[id].relative_mouse = false;
            document.exitPointerLock();
        },

        enableDrawAvailableEvents: (id) => {
            if (this.draw_available_windows.indexOf(id) == -1) {
                this.draw_available_windows.push(id);
            }
        },

        disableDrawAvailableEvents: (id) => {
            const index = this.draw_available_windows.indexOf(id);
            if (index != -1) {
                this.draw_available_windows.splice(index, 1);
            }
        },

        setFullscreen: (id, fullscreen) => {
            if (fullscreen) {
                this.objects[id].canvas.requestFullscreen().catch(() => { });
            } else {
                document.exitFullscreen().catch(() => { });
            }
        },

        setSize: (id, width, height) => {
            this.objects[id].canvas.style.width = `${width}px`;
            this.objects[id].canvas.style.height = `${height}px`;
        },

        setCursor: (id, cursor) => {
            this.objects[id].cursor = {
                0: "default",
                1: "none",
                2: "context-menu",
                3: "help",
                4: "pointer",
                5: "progress",
                6: "wait",
                7: "cell",
                8: "crosshair",
                9: "text",
                10: "vertical-text",
                11: "alias",
                12: "copy",
                13: "move",
                14: "no-drop",
                15: "not-allowed",
                16: "grab",
                17: "grabbing",
                18: "e-resize",
                19: "n-resize",
                20: "ne-resize",
                21: "nw-resize",
                22: "s-resize",
                23: "se-resize",
                24: "sw-resize",
                25: "w-resize",
                26: "ew-resize",
                27: "ns-resize",
                28: "nesw-resize",
                29: "nwse-resize",
                30: "col-resize",
                31: "row-resize",
                32: "all-scroll",
                33: "zoom-in",
                34: "zoom-out",
            }[cursor];

            this.objects[id].canvas.style.cursor = this.objects[id].cursor;
        },

        setClipboardText: (ptr, len) => {
            navigator.clipboard.writeText(this.getString(ptr, len)).catch(() => { })
        },

        getClipboardText: (clipboardTextFn, clipboard_text_fn_data) => {
            navigator.clipboard.readText().then((text) => {
                const utf8 = new TextEncoder().encode(text);
                const ptr = this.instance.exports.wioClipboardResize(utf8.length);
                if (ptr !== 0) {
                    new Uint8Array(this.memory.buffer, ptr).set(utf8);
                    this.instance.exports.wioClipboardText(clipboardTextFn, clipboard_text_fn_data);
                }
            });
        },

        presentFramebuffer: (id, ptr, width, height, dirty_x, dirty_y, dirty_width, dirty_height) => {
            const framebuffer = new Uint8ClampedArray(this.memory.buffer, ptr, width * height * 4);
            const image = new ImageData(framebuffer, width, height);
            this.objects[id].canvas.getContext("2d").putImageData(image, 0, 0, dirty_x, dirty_y, dirty_width, dirty_height);
        },

        getJoystickCount: () => this.gamepads.length,

        getJoystickIdLen: (i) => {
            return (this.gamepads[i] !== null) ? new TextEncoder().encode(this.gamepads[i].id).length : 0;
        },

        getJoystickId: (i, ptr) => {
            new Uint8Array(this.memory.buffer, ptr).set(new TextEncoder().encode(this.gamepads[i].id));
        },

        openJoystick: (i, ptr) => {
            if (this.gamepads[i] === null || !this.gamepads[i].connected) return false;
            const lengths = new Uint32Array(this.memory.buffer, ptr, 2);
            lengths[0] = this.gamepads[i].axes.length;
            lengths[1] = this.gamepads[i].buttons.length;
            return true;
        },

        getJoystickState: (index, axes_ptr, axes_len, buttons_ptr, buttons_len) => {
            if (this.gamepads[index] === null || !this.gamepads[index].connected) return false;
            const axes = new Uint16Array(this.memory.buffer, axes_ptr, axes_len);
            const buttons = new Uint8Array(this.memory.buffer, buttons_ptr, buttons_len);
            for (let i = 0; i < axes_len; i++) {
                axes[i] = (this.gamepads[index].axes[i] + 1) * 32767.5;
            }
            for (let i = 0; i < buttons_len; i++) {
                buttons[i] = this.gamepads[index].buttons[i].pressed;
            }
            return true;
        },

        openAudioOutput: (callback, data, buffer, sample_rate, channels) => {
            const context = new AudioContext({ sampleRate: sample_rate });
            context.audioWorklet.addModule(new URL("WioAudio.js", import.meta.url)).then(() => {
                const node = new AudioWorkletNode(context, "wio", {
                    numberOfInputs: 0,
                    outputChannelCount: [channels],
                });
                node.port.postMessage({
                    memory: this.memory,
                    module: this.module,
                    callback: callback,
                    data: data,
                    buffer: buffer,
                    channels: channels,
                });
                node.connect(context.destination);
                document.addEventListener("click", () => { if (context.state === "suspended") { context.resume(); } }, { once: true });
                return node;
            });
            return this.pushObject(context);
        },

        openAudioInput: (callback, data, buffer, sample_rate, channels) => {
            const context = new AudioContext({ sampleRate: sample_rate });
            navigator.mediaDevices.getUserMedia({ audio: true }).then((stream) => {
                context.audioWorklet.addModule(new URL("WioAudio.js", import.meta.url)).then(() => {
                    const node = new AudioWorkletNode(context, "wio", { numberOfOutputs: 0 });
                    node.port.postMessage({
                        memory: this.memory,
                        module: this.module,
                        callback: callback,
                        data: data,
                        buffer: buffer,
                        channels: channels,
                    });
                    const source = context.createMediaStreamSource(stream);
                    source.connect(node);
                });
            });
            return this.pushObject(context);
        },

        closeAudioContext: (id) => {
            this.objects[id].close();
            this.objects[id] = null;
        },
    };

    static keys = {
        KeyA: 1,
        KeyB: 2,
        KeyC: 3,
        KeyD: 4,
        KeyE: 5,
        KeyF: 6,
        KeyG: 7,
        KeyH: 8,
        KeyI: 9,
        KeyJ: 10,
        KeyK: 11,
        KeyL: 12,
        KeyM: 13,
        KeyN: 14,
        KeyO: 15,
        KeyP: 16,
        KeyQ: 17,
        KeyR: 18,
        KeyS: 19,
        KeyT: 20,
        KeyU: 21,
        KeyV: 22,
        KeyW: 23,
        KeyX: 24,
        KeyY: 25,
        KeyZ: 26,
        Digit1: 27,
        Digit2: 28,
        Digit3: 29,
        Digit4: 30,
        Digit5: 31,
        Digit6: 32,
        Digit7: 33,
        Digit8: 34,
        Digit9: 35,
        Digit0: 36,
        Enter: 37,
        Escape: 38,
        Backspace: 39,
        Tab: 40,
        Space: 41,
        Minus: 42,
        Equal: 43,
        BracketLeft: 44,
        BracketRight: 45,
        Backslash: 46,
        Semicolon: 47,
        Quote: 48,
        Backquote: 49,
        Comma: 50,
        Period: 51,
        Slash: 52,
        CapsLock: 53,
        F1: 54,
        F2: 55,
        F3: 56,
        F4: 57,
        F5: 58,
        F6: 59,
        F7: 60,
        F8: 61,
        F9: 62,
        F10: 63,
        F11: 64,
        F12: 65,
        PrintScreen: 66,
        ScrollLock: 67,
        Pause: 68,
        Insert: 69,
        Home: 70,
        PageUp: 71,
        Delete: 72,
        End: 73,
        PageDown: 74,
        ArrowRight: 75,
        ArrowLeft: 76,
        ArrowDown: 77,
        ArrowUp: 78,
        NumLock: 79,
        NumpadDivide: 80,
        NumpadMultiply: 81,
        NumpadSubtract: 82,
        NumpadAdd: 83,
        NumpadEnter: 84,
        Numpad1: 85,
        Numpad2: 86,
        Numpad3: 87,
        Numpad4: 88,
        Numpad5: 89,
        Numpad6: 90,
        Numpad7: 91,
        Numpad8: 92,
        Numpad9: 93,
        Numpad0: 94,
        NumpadDecimal: 95,
        IntlBackslash: 96,
        ContextMenu: 97,
        NumpadEqual: 98,
        F13: 99,
        F14: 100,
        F15: 101,
        F16: 102,
        F17: 103,
        F18: 104,
        F19: 105,
        F20: 106,
        F21: 107,
        F22: 108,
        F23: 109,
        F24: 110,
        NumpadComma: 111,
        IntlRo: 112,
        KanaMode: 113,
        IntlYen: 114,
        Convert: 115,
        NonConvert: 116,
        Lang1: 117,
        Lang2: 118,
        ControlLeft: 119,
        ShiftLeft: 120,
        AltLeft: 121,
        MetaLeft: 122,
        ControlRight: 123,
        ShiftRight: 124,
        AltRight: 125,
        MetaRight: 126,
    };

    static buttons = {
        0: 0,
        1: 2,
        2: 1,
        3: 3,
        4: 4,
    };
}

export default Wio;
