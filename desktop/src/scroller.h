#pragma once

#include <QObject>

class QKeyEvent;
class QQuickItem;
class QQuickWindow;

// Scrolls the page being read with the arrows, Page Up, Page Down, Home, End
// and Space. It sees only the keys that the focused control left unused.
class Scroller : public QObject {
public:
    explicit Scroller(QObject *parent = nullptr);

protected:
    bool eventFilter(QObject *object, QEvent *event) override;

private:
    bool scroll(QQuickItem *scope, QQuickItem *focus, const QKeyEvent &event);
    void focusPage(QQuickWindow *window, const QPointF &point);
};
