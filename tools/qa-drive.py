#!/usr/bin/env python3
"""Drive one app with real mouse and keyboard input on a private headless mutter.

  qa.py run NAME APP        serve NAME in the foreground (run it as a background task); APP is quill, cellmere or lectern
  qa.py NAME shot [FILE]    screenshot to FILE (default .build/qa/NAME/shot.png), prints the path
  qa.py NAME click X Y [right|middle] [count]
  qa.py NAME move X Y
  qa.py NAME drag X1 Y1 X2 Y2
  qa.py NAME scroll X Y STEPS [ctrl]     positive STEPS scrolls down
  qa.py NAME type "text"                 "\n" is Return, "\t" is Tab
  qa.py NAME key ctrl+shift+s [Escape ...]
  qa.py NAME log            the app's stderr
  qa.py NAME status         is the app still running
  qa.py NAME stop
"""
import json, os, socket, struct, subprocess, sys, time, zlib

# The workspace holding oculus-craft and the apps; builds are staged under <workspace>/.build/qa/stage.
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
QA = ROOT + "/.build/qa"
# A private bus with no service activation: nothing of the desktop's gets started on it.
BUS_CONF = """<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-BUS Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig><type>session</type><listen>unix:tmpdir=/tmp</listen>
<policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>
"""


def bus_conf():
    os.makedirs(QA, exist_ok=True)
    path = QA + "/session.conf"
    with open(path, "w") as f:
        f.write(BUS_CONF)
    return path

NAMED = {"return": 0xff0d, "enter": 0xff0d, "tab": 0xff09, "escape": 0xff1b, "esc": 0xff1b, "backspace": 0xff08,
         "delete": 0xffff, "home": 0xff50, "end": 0xff57, "left": 0xff51, "up": 0xff52, "right": 0xff53,
         "down": 0xff54, "pageup": 0xff55, "pagedown": 0xff56, "menu": 0xff67, "space": 0x20,
         "ctrl": 0xffe3, "control": 0xffe3, "shift": 0xffe1, "alt": 0xffe9, "super": 0xffeb}
NAMED.update({"f%d" % n: 0xffbd + n for n in range(1, 13)})


def png(path, width, height, rgb, stride):
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data))
    raw = b"".join(b"\0" + rgb[y * stride:y * stride + width * 3] for y in range(height))
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(raw, 4)) + chunk(b"IEND", b""))


def keysym(ch):
    if ch == "\n":
        return 0xff0d
    if ch == "\t":
        return 0xff09
    o = ord(ch)
    return o if o < 0x100 else 0x01000000 | o


def app_env(app, home):
    stage = "%s/stage/%s/usr/local" % (QA, app)
    if not os.path.isdir(stage):
        stage = "%s/stage/%s/usr" % (QA, app)
    os.makedirs(home + "/.config/gtk-4.0", exist_ok=True)
    with open(home + "/.config/gtk-4.0/settings.ini", "w") as f:
        f.write("[Settings]\ngtk-theme-name=io.elementary.stylesheet.mint\ngtk-icon-theme-name=elementary\n"
                "gtk-application-prefer-dark-theme=1\n")
    env = dict(os.environ)
    env.update({
        "HOME": home, "XDG_CONFIG_HOME": home + "/.config", "XDG_DATA_HOME": home + "/.local/share",
        "XDG_CACHE_HOME": home + "/.cache", "XDG_DATA_DIRS": stage + "/share:/usr/share",
        "GSETTINGS_SCHEMA_DIR": stage + "/share/glib-2.0/schemas", "GSETTINGS_BACKEND": "keyfile",
        "LD_LIBRARY_PATH": "%s/lib:%s/lib64:%s/.build/mythes-lib" % (stage, stage, ROOT),
        "GDK_BACKEND": "wayland", "GSK_RENDERER": "vulkan", "GDK_DEBUG": "no-portals",
        "GTK_A11Y": "none", "NO_AT_BRIDGE": "1",
    })
    return env, "%s/bin/com.oculusdesktop.%s" % (stage, app)


def serve(name, app):
    """Runs inside dbus-run-session."""
    import gi
    gi.require_version("Gst", "1.0")
    from gi.repository import Gio, GLib, Gst
    base = "%s/%s" % (QA, name)
    home = base + "/home"
    os.makedirs(home + "/.config", exist_ok=True)
    os.makedirs(home + "/Documents", exist_ok=True)
    runtime = subprocess.check_output(["mktemp", "-d"]).decode().strip()
    real_runtime = "/run/user/%d" % os.getuid()
    os.environ.update({"XDG_RUNTIME_DIR": runtime, "PIPEWIRE_RUNTIME_DIR": real_runtime})
    wayland = "qa-" + name
    mutter = subprocess.Popen(["mutter", "--headless", "--wayland", "--no-x11", "--wayland-display=" + wayland,
                               "--virtual-monitor", "1280x800"], stdout=open(base + "/mutter.log", "w"),
                              stderr=subprocess.STDOUT)
    bus = Gio.bus_get_sync(Gio.BusType.SESSION)

    def call(dest, path, iface, method, args=None):
        return bus.call_sync(dest, path, iface, method, args, None, Gio.DBusCallFlags.NONE, 10000, None)

    RD, SC = "org.gnome.Mutter.RemoteDesktop", "org.gnome.Mutter.ScreenCast"
    for _ in range(60):
        try:
            rd = call(RD, "/org/gnome/Mutter/RemoteDesktop", RD, "CreateSession").unpack()[0]
            break
        except GLib.Error:
            time.sleep(0.25)
    sid = call(RD, rd, "org.freedesktop.DBus.Properties", "Get",
               GLib.Variant("(ss)", (RD + ".Session", "SessionId"))).unpack()[0]
    sc = call(SC, "/org/gnome/Mutter/ScreenCast", SC, "CreateSession",
              GLib.Variant("(a{sv})", ({"remote-desktop-session-id": GLib.Variant("s", sid)},))).unpack()[0]
    stream = call(SC, sc, SC + ".Session", "RecordMonitor",
                  GLib.Variant("(sa{sv})", ("Meta-0", {"cursor-mode": GLib.Variant("u", 1)}))).unpack()[0]
    loop = GLib.MainLoop()
    node = {}
    bus.signal_subscribe(None, SC + ".Stream", "PipeWireStreamAdded", stream, None, Gio.DBusSignalFlags.NONE,
                         lambda *a: (node.update(id=a[5].unpack()[0]), loop.quit()))
    call(RD, rd, RD + ".Session", "Start")
    startup = GLib.timeout_add_seconds(10, loop.quit)
    loop.run()
    if "id" in node:
        GLib.source_remove(startup)  # or it would end the serving loop below
    Gst.init(None)
    pipe = Gst.parse_launch("pipewiresrc path=%d always-copy=true ! videoconvert ! video/x-raw,format=RGB ! "
                            "appsink name=sink max-buffers=1 drop=true sync=false" % node["id"])
    sink = pipe.get_by_name("sink")
    pipe.set_state(Gst.State.PLAYING)
    last = {}

    def grab():
        sample = sink.emit("try-pull-sample", 200 * Gst.MSECOND)
        if sample is not None:
            s = sample.get_caps().get_structure(0)
            buf = sample.get_buffer()
            last.update(w=s.get_value("width"), h=s.get_value("height"), data=buf.extract_dup(0, buf.get_size()))

    env, binary = app_env(app, home)
    env["WAYLAND_DISPLAY"] = wayland
    log = open(base + "/app.log", "a")
    subprocess.run(["glib-compile-schemas", env["GSETTINGS_SCHEMA_DIR"]], check=False)
    proc = subprocess.Popen([binary], env=env, stdout=log, stderr=subprocess.STDOUT, cwd=home)

    def session(method, sig, values):
        call(RD, rd, RD + ".Session", method, GLib.Variant(sig, values))

    def pause(t=0.03):
        time.sleep(t)
        grab()

    def move(x, y):
        session("NotifyPointerMotionAbsolute", "(sdd)", (stream, float(x), float(y)))

    def button(b, down):
        session("NotifyPointerButton", "(ib)", (b, down))

    def tap(syms):
        for s in syms:
            session("NotifyKeyboardKeysym", "(ub)", (s, True))
            time.sleep(0.008)
        for s in reversed(syms):
            session("NotifyKeyboardKeysym", "(ub)", (s, False))
            time.sleep(0.008)

    def handle(args):
        cmd = args[0]
        if cmd == "shot":
            time.sleep(0.4)
            for _ in range(3):
                grab()
            if not last:
                return "no frame yet"
            path = args[1] if len(args) > 1 else base + "/shot.png"
            png(path, last["w"], last["h"], last["data"], len(last["data"]) // last["h"])
            return path
        if cmd == "move":
            move(args[1], args[2])
        elif cmd == "click":
            code = {"left": 0x110, "right": 0x111, "middle": 0x112}[args[3] if len(args) > 3 else "left"]
            move(args[1], args[2])
            pause(0.08)
            for _ in range(int(args[4]) if len(args) > 4 else 1):
                button(code, True)
                time.sleep(0.03)
                button(code, False)
                time.sleep(0.03)
        elif cmd == "drag":
            x1, y1, x2, y2 = map(float, args[1:5])
            move(x1, y1)
            pause(0.08)
            button(0x110, True)
            pause(0.08)
            for i in range(1, 11):
                move(x1 + (x2 - x1) * i / 10, y1 + (y2 - y1) * i / 10)
                pause()
            button(0x110, False)
        elif cmd == "scroll":
            move(args[1], args[2])
            pause(0.05)
            ctrl = len(args) > 4
            if ctrl:
                session("NotifyKeyboardKeysym", "(ub)", (0xffe3, True))
            steps = int(args[3])
            for _ in range(abs(steps)):
                session("NotifyPointerAxisDiscrete", "(ui)", (0, 1 if steps > 0 else -1))
                pause()
            if ctrl:
                session("NotifyKeyboardKeysym", "(ub)", (0xffe3, False))
        elif cmd == "type":
            for ch in args[1].replace("\\n", "\n").replace("\\t", "\t"):
                sym = keysym(ch)
                tap([sym])
                grab()
        elif cmd == "key":
            for combo in args[1:]:
                parts = combo.split("+") if combo != "+" else ["+"]
                tap([NAMED[p.lower()] if p.lower() in NAMED else keysym(p) for p in parts])
                pause(0.1)
        elif cmd == "log":
            return open(base + "/app.log").read()[-4000:]
        elif cmd == "status":
            return "running" if proc.poll() is None else "exited with %d" % proc.returncode
        elif cmd == "stop":
            proc.terminate()
            GLib.timeout_add(200, loop.quit)
        else:
            return "unknown command " + cmd
        time.sleep(0.25)
        grab()
        return "ok" if proc.poll() is None else "APP EXITED with %d" % proc.returncode

    path = base + "/sock"
    if os.path.exists(path):
        os.unlink(path)
    server = socket.socket(socket.AF_UNIX)
    server.bind(path)
    server.listen(1)

    def accept(*_):
        conn, _ = server.accept()
        try:
            args = json.loads(conn.makefile().readline())
            conn.sendall(handle(args).encode())
        except Exception as error:  # report, keep serving
            conn.sendall(("error: %s" % error).encode())
        conn.close()
        return True

    GLib.io_add_watch(server.fileno(), GLib.IO_IN, accept)
    GLib.timeout_add(100, lambda: (grab(), True)[1])
    GLib.timeout_add_seconds(3600 * 3, loop.quit)
    loop.run()
    if proc.poll() is None:
        proc.terminate()
    pipe.set_state(Gst.State.NULL)
    mutter.terminate()


def send(name, args):
    s = socket.socket(socket.AF_UNIX)
    s.connect("%s/%s/sock" % (QA, name))
    s.sendall((json.dumps(args) + "\n").encode())
    out = b""
    while True:
        data = s.recv(65536)
        if not data:
            return out.decode()
        out += data


if __name__ == "__main__":
    a = sys.argv[1:]
    if a[0] == "serve":
        serve(a[1], a[2])
    elif a[0] == "run":
        os.makedirs("%s/%s" % (QA, a[1]), exist_ok=True)
        if os.path.exists("%s/%s/sock" % (QA, a[1])):
            os.unlink("%s/%s/sock" % (QA, a[1]))
        os.execvp("dbus-run-session", ["dbus-run-session", "--config-file=" + bus_conf(), "--",
                                       sys.executable, os.path.abspath(__file__), "serve", a[1], a[2]])
    elif a[0] == "start":
        base = "%s/%s" % (QA, a[1])
        os.makedirs(base, exist_ok=True)
        if os.path.exists(base + "/sock"):
            os.unlink(base + "/sock")
        subprocess.Popen(["dbus-run-session", "--config-file=" + bus_conf(), "--", sys.executable, os.path.abspath(__file__), "serve", a[1], a[2]],
                         stdout=open(base + "/server.log", "w"), stderr=subprocess.STDOUT, start_new_session=True)
        for _ in range(80):
            if os.path.exists(base + "/sock"):
                time.sleep(2)
                print("started", a[1])
                break
            time.sleep(0.25)
        else:
            print(open(base + "/server.log").read()[-3000:])
    else:
        print(send(a[0], a[1:]))
