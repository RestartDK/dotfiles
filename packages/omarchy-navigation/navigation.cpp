#include <QGenericPlugin>
#include <QGuiApplication>
#include <QInputMethod>
#include <QKeyEvent>

namespace {
int arrowFor(int key) {
    switch (key) {
    case Qt::Key_H: return Qt::Key_Left;
    case Qt::Key_J: return Qt::Key_Down;
    case Qt::Key_K: return Qt::Key_Up;
    case Qt::Key_L: return Qt::Key_Right;
    default: return 0;
    }
}

class Navigation final : public QObject {
    bool eventFilter(QObject *target, QEvent *event) override {
        // Translate once at the window, before Qt Quick forwards to search fields
        // and panel handlers. Ctrl+arrows remain available for reordering.
        const auto type = event->type();
        if ((type != QEvent::KeyPress && type != QEvent::KeyRelease && type != QEvent::ShortcutOverride)
            || !target->isWindowType())
            return false;

        auto *key = static_cast<QKeyEvent *>(event);
        if (key->modifiers() != Qt::ControlModifier)
            return false;
        const int arrow = arrowFor(key->key());
        if (!arrow)
            return false;

        const auto hints = QInputMethod::queryFocusObject(Qt::ImHints, {}).toUInt();
        if (hints & (Qt::ImhHiddenText | Qt::ImhSensitiveData | Qt::ImhMultiLine))
            return false;

        if (type == QEvent::ShortcutOverride) {
            key->accept();
            return true;
        }
        QKeyEvent move(type, arrow, Qt::NoModifier, QString(), key->isAutoRepeat(), key->count());
        move.setTimestamp(key->timestamp());
        QCoreApplication::sendEvent(target, &move);
        return true;
    }
};

class NavigationPlugin final : public QGenericPlugin {
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QGenericPluginFactoryInterface_iid FILE "navigation.json")

    QObject *create(const QString &, const QString &) override {
        // Applications launched by the shell must not load this plugin.
        const auto plugins = qgetenv("QT_QPA_GENERIC_PLUGINS");
        const auto firstComma = plugins.indexOf(',');
        if (firstComma < 0)
            qunsetenv("QT_QPA_GENERIC_PLUGINS");
        else
            qputenv("QT_QPA_GENERIC_PLUGINS", plugins.sliced(firstComma + 1));
        auto *navigation = new Navigation;
        qApp->installEventFilter(navigation);
        return navigation;
    }
};
} // namespace

#include "navigation.moc"
