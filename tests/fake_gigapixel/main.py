"""Stands in for Topaz Gigapixel on a test machine: made with the same toolkit (Qt Quick), with the same names in the
same places. A second start hands its picture to the first one."""
import ctypes
import os
import sys
import tempfile
import uuid

from PySide6.QtCore import QObject, QTimer, Signal, Slot
from PySide6.QtGui import QGuiApplication, QImage
from PySide6.QtNetwork import QLocalServer, QLocalSocket
from PySide6.QtQml import QQmlApplicationEngine

# The same for everyone: the desktop can have another temporary folder than the test.
TEMP = os.environ.get("PUBLIC") or tempfile.gettempdir()
INBOX = os.path.join(TEMP, "fake-gigapixel-inbox")


def note(name, text):
    with open(os.path.join(TEMP, name), "a") as f:
        f.write(text + "\n")


class Process(ctypes.Structure):
    _fields_ = [("size", ctypes.c_ulong), ("usage", ctypes.c_ulong), ("id", ctypes.c_ulong), ("heap", ctypes.c_size_t),
                ("module", ctypes.c_ulong), ("threads", ctypes.c_ulong), ("parent", ctypes.c_ulong),
                ("priority", ctypes.c_long), ("flags", ctypes.c_ulong), ("name", ctypes.c_wchar * 260)]


def starter():
    """The name of the program that started this one."""
    k = ctypes.windll.kernel32
    k.CreateToolhelp32Snapshot.restype = ctypes.c_void_p
    every = ctypes.c_void_p(k.CreateToolhelp32Snapshot(2, 0))
    one, found = Process(size=ctypes.sizeof(Process)), {}
    ok = k.Process32FirstW(every, ctypes.byref(one))
    while ok:
        found[one.id] = (one.parent, one.name)
        ok = k.Process32NextW(every, ctypes.byref(one))
    k.CloseHandle(every)
    return found.get(found[os.getpid()][0], (0, ""))[1]


class Backend(QObject):
    opened = Signal(str, str)
    cloud = Signal(int)

    def __init__(self):
        super().__init__()
        self.timer = QTimer(self, interval=200, timeout=self.look)
        self.timer.start()

    def look(self):
        for f in os.listdir(INBOX):
            p = os.path.join(INBOX, f)
            with open(p) as h:
                path = h.read()
            os.remove(p)
            self.opened.emit(path, os.path.basename(path))

    @Slot(str, str)
    def note(self, name, text):
        note(name, text)

    @Slot(str, float)
    def render(self, path, by):
        to = os.path.splitext(path)[0] + "-cloud-wonder 4-%gx.png" % by
        self.cloud.emit(1)

        def done():
            self.cloud.emit(-1)
            im = QImage(path)
            im.scaled(round(im.width() * by), round(im.height() * by)).save(to, "PNG")
        QTimer.singleShot(2500, done)


def main():
    # Like Gigapixel 1.5.2: opened by a program it does not know, it is a plug-in of that one.
    by = os.path.splitext(starter())[0]
    plug_in = "" if by.lower() in ("explorer", "powershell", "pwsh", "cmd", "") else by
    os.makedirs(INBOX, exist_ok=True)
    if len(sys.argv) > 1:
        part = os.path.join(TEMP, uuid.uuid4().hex)
        with open(part, "w") as f:
            f.write(sys.argv[1])
        os.replace(part, os.path.join(INBOX, os.path.basename(part)))
    app = QGuiApplication(sys.argv)
    there = QLocalSocket()
    there.connectToServer("fake-gigapixel")
    if not plug_in and there.waitForConnected(300):
        return 0
    server = QLocalServer()
    server.listen("fake-gigapixel")
    engine = QQmlApplicationEngine()
    backend = Backend()
    engine.rootContext().setContextProperty("backend", backend)
    engine.rootContext().setContextProperty("plugIn", plug_in)
    engine.load(os.path.join(os.path.dirname(os.path.abspath(__file__)), "window.qml"))
    return app.exec() if engine.rootObjects() else 3


if __name__ == "__main__":
    sys.exit(main())
