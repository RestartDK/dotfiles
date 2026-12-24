#include <QGuiApplication>
#include <QKeyEvent>
#include <QWindow>

class Window : public QWindow {
public:
    int presses = 0;
    int releases = 0;
    int key = 0;
    Qt::KeyboardModifiers modifiers;
    QString text;
    bool repeated = false;

    void keyPressEvent(QKeyEvent *event) override {
        ++presses;
        key = event->key();
        modifiers = event->modifiers();
        text = event->text();
        repeated = event->isAutoRepeat();
    }

    void keyReleaseEvent(QKeyEvent *event) override {
        ++releases;
        if (key != event->key() || modifiers != event->modifiers())
            qFatal("Mismatched release for %d", key);
    }
};

int main(int argc, char **argv) {
    QGuiApplication app(argc, argv);
    Window window;
    if (qEnvironmentVariableIsSet("QT_QPA_GENERIC_PLUGINS"))
        qFatal("Child processes would inherit shell navigation");

    auto check = [&](int input, Qt::KeyboardModifiers mods, int expected, Qt::KeyboardModifiers output,
                     const QString &text = {}, bool repeat = false) {
        const int count = window.presses;
        for (auto type : {QEvent::KeyPress, QEvent::KeyRelease}) {
            QKeyEvent event(type, input, mods, text, repeat);
            QCoreApplication::sendEvent(&window, &event);
        }
        if (window.presses != count + 1 || window.releases != count + 1 || window.key != expected
            || window.modifiers != output || window.text != text || window.repeated != repeat)
            qFatal("Unexpected key event for %d with modifiers %x", input, int(mods));
    };

    const auto ctrl = Qt::ControlModifier;
    const auto plain = Qt::NoModifier;
    check(Qt::Key_H, ctrl, Qt::Key_Left, plain);
    check(Qt::Key_J, ctrl, Qt::Key_Down, plain, {}, true);
    check(Qt::Key_K, ctrl, Qt::Key_Up, plain);
    check(Qt::Key_L, ctrl, Qt::Key_Right, plain);
    check(Qt::Key_J, plain, Qt::Key_J, plain, "j");
    check(Qt::Key_K, ctrl | Qt::ShiftModifier, Qt::Key_K, ctrl | Qt::ShiftModifier);
    check(Qt::Key_Down, ctrl, Qt::Key_Down, ctrl);
    check(Qt::Key_Return, plain, Qt::Key_Return, plain);
    check(Qt::Key_Escape, plain, Qt::Key_Escape, plain);
}
