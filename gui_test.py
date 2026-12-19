import sys, os
from PySide6 import QtWidgets, QtCore

def main():
    app = QtWidgets.QApplication(sys.argv)
    w = QtWidgets.QMainWindow()
    w.setWindowTitle("Atomic Chat - Qt smoke test")
    central = QtWidgets.QWidget(); w.setCentralWidget(central)
    lay = QtWidgets.QVBoxLayout(central)
    lay.addWidget(QtWidgets.QLabel("PySide6 " + QtCore.__version__))
    btn = QtWidgets.QPushButton("Press me"); lay.addWidget(btn)
    def on_click():
        QtWidgets.QMessageBox.information(w, "Qt", "Window works. Python: " + sys.version.split()[0])
    btn.clicked.connect(on_click)
    w.resize(420, 160)
    img = w.grab().toImage()
    out = os.path.join(os.environ.get("WS", "."), "qt_smoke.png")
    img.save(out)
    print("saved:", out, img.width(), "x ", img.height())

if __name__ == "__main__":
    main()
