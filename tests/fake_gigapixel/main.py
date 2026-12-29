"""Stands in for Topaz Gigapixel on a test machine: made with the same toolkit (Qt Quick), with the same names in the
same places. A second start hands its picture to the first one."""
import os
import sys
import tempfile
import uuid

from PySide6.QtCore import QObject, QTimer, Signal, Slot
from PySide6.QtGui import QGuiApplication, QImage
from PySide6.QtNetwork import QLocalServer, QLocalSocket
from PySide6.QtQml import QQmlApplicationEngine

TEMP = tempfile.gettempdir()
INBOX = os.path.join(TEMP, "fake-gigapixel-inbox")


def note(name, text):
    with open(os.path.join(TEMP, name), "a") as f:
        f.write(text + "\n")


class Backend(QObject):
    opened = Signal(str, str)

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
        open(to, "wb").close()

        def done():
            im = QImage(path)
            im.scaled(round(im.width() * by), round(im.height() * by)).save(to, "PNG")
        QTimer.singleShot(2500, done)


def main():
    os.makedirs(INBOX, exist_ok=True)
    if len(sys.argv) > 1:
        part = os.path.join(TEMP, uuid.uuid4().hex)
        with open(part, "w") as f:
            f.write(sys.argv[1])
        os.replace(part, os.path.join(INBOX, os.path.basename(part)))
    app = QGuiApplication(sys.argv)
    there = QLocalSocket()
    there.connectToServer("fake-gigapixel")
    if there.waitForConnected(300):
        return 0
    server = QLocalServer()
    server.listen("fake-gigapixel")
    engine = QQmlApplicationEngine()
    backend = Backend()
    engine.rootContext().setContextProperty("backend", backend)
    engine.load(os.path.join(os.path.dirname(os.path.abspath(__file__)), "window.qml"))
    return app.exec() if engine.rootObjects() else 3


if __name__ == "__main__":
    sys.exit(main())
