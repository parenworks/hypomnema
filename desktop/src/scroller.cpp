#include "scroller.h"

#include <QCoreApplication>
#include <QKeyEvent>
#include <QMouseEvent>
#include <QQuickItem>
#include <QQuickWindow>
#include <algorithm>

namespace {

constexpr qreal line = 64;
constexpr int contain = 4; // ListView.Contain

bool is(const QObject *object, const char *type) { return object && object->inherits(type); }

bool within(const QQuickItem *item, const QQuickItem *ancestor) {
    return item && (item == ancestor || ancestor->isAncestorOf(item));
}

struct Range {
    qreal top, bottom;
    explicit Range(const QQuickItem *page)
        : top(page->property("originY").toReal() - page->property("topMargin").toReal()),
          bottom(std::max(top, page->property("originY").toReal() + page->property("contentHeight").toReal()
                                   + page->property("bottomMargin").toReal() - page->height())) {}
};

bool scrolls(const QQuickItem *item) {
    if (!is(item, "QQuickFlickable") || !item->isVisible() || !item->isEnabled()
        || !item->property("interactive").toBool() || item->height() < 1)
        return false;
    const Range range(item);
    return range.bottom - range.top > 1;
}

void largest(QQuickItem *from, QQuickItem *&best) {
    if (!from->isVisible())
        return;
    if (scrolls(from) && (!best || from->width() * from->height() > best->width() * best->height()))
        best = from;
    for (auto *child : from->childItems())
        largest(child, best);
}

QQuickItem *itemAt(QQuickItem *list, int index) {
    QQuickItem *row = nullptr;
    QMetaObject::invokeMethod(list, "itemAtIndex", Q_RETURN_ARG(QQuickItem *, row), Q_ARG(int, index));
    return row;
}

int indexAt(QQuickItem *list, qreal y) {
    int index = -1;
    QMetaObject::invokeMethod(list, "indexAt", Q_RETURN_ARG(int, index), Q_ARG(qreal, list->width() / 3), Q_ARG(qreal, y));
    return index;
}

void reveal(QQuickItem *list, int index) {
    QMetaObject::invokeMethod(list, "positionViewAtIndex", Q_ARG(int, index), Q_ARG(int, contain));
}

// The list whose rows are buttons and hold the focus, and that row's index.
QQuickItem *rowList(QQuickItem *focus, int *index) {
    for (auto *row = focus; row && row->parentItem(); row = row->parentItem()) {
        auto *list = row->parentItem()->parentItem();
        if (is(list, "QQuickListView") && list->property("contentItem").value<QQuickItem *>() == row->parentItem()) {
            *index = is(row, "QQuickAbstractButton") ? indexAt(list, row->y() + row->height() / 2) : -1;
            return *index < 0 ? nullptr : list;
        }
    }
    return nullptr;
}

bool focusRow(QQuickItem *list, int index, int step) {
    const int count = list->property("count").toInt();
    for (; index >= 0 && index < count; index += step) {
        reveal(list, index);
        auto *row = itemAt(list, index);
        if (is(row, "QQuickAbstractButton") && row->isEnabled()) {
            row->forceActiveFocus(Qt::TabFocusReason);
            return true;
        }
    }
    return false;
}

QQuickItem *pageUnder(QQuickItem *item, const QPointF &scene) {
    if (!item->isVisible() || (item->clip() && !item->contains(item->mapFromScene(scene))))
        return nullptr;
    const auto children = item->childItems();
    for (auto it = children.crbegin(); it != children.crend(); ++it)
        if (auto *found = pageUnder(*it, scene))
            return found;
    return scrolls(item) && item->contains(item->mapFromScene(scene)) ? item : nullptr;
}

}

Scroller::Scroller(QObject *parent) : QObject(parent) { QCoreApplication::instance()->installEventFilter(this); }

bool Scroller::eventFilter(QObject *object, QEvent *event) {
    if (event->type() == QEvent::MouseButtonPress) {
        auto *mouse = static_cast<QMouseEvent *>(event);
        if (auto *window = qobject_cast<QQuickWindow *>(object); window && mouse->button() == Qt::LeftButton)
            focusPage(window, mouse->position());
        return false;
    }
    if (event->type() != QEvent::KeyPress)
        return false;
    // Unused keys climb from the focused item to its popup or the window's root.
    auto *scope = qobject_cast<QQuickItem *>(object);
    if (!scope || !scope->window() || (scope != scope->window()->contentItem() && !is(scope, "QQuickPopupItem")))
        return false;
    if (!scroll(scope, scope->window()->activeFocusItem(), *static_cast<QKeyEvent *>(event)))
        return false;
    event->accept();
    return true;
}

bool Scroller::scroll(QQuickItem *scope, QQuickItem *focus, const QKeyEvent &event) {
    const auto modifiers = event.modifiers() & ~Qt::KeypadModifier;
    const bool back = event.key() == Qt::Key_Space && modifiers == Qt::ShiftModifier;
    if ((modifiers && !back) || is(focus, "QQuickTextEdit"))
        return false;
    const bool arrow = event.key() == Qt::Key_Up || event.key() == Qt::Key_Down;
    const bool paging = event.key() == Qt::Key_PageUp || event.key() == Qt::Key_PageDown;
    if (is(focus, "QQuickTextInput") && !arrow && !paging && !focus->property("text").toString().isEmpty())
        return false;
    if (is(focus, "QQuickComboBox")) {
        auto *popup = focus->property("popup").value<QObject *>();
        if (popup && popup->property("visible").toBool())
            return false;
    }

    int index = -1;
    auto *list = rowList(focus, &index);
    if (list && arrow) {
        const int step = event.key() == Qt::Key_Up ? -1 : 1;
        if (!focusRow(list, index + step, step))
            reveal(list, index);
        return true;
    }

    QQuickItem *page = nullptr;
    for (auto *item = focus; item && within(item, scope) && !page; item = item->parentItem())
        if (scrolls(item))
            page = item;
    if (!page)
        largest(scope, page);
    if (!page)
        return false;

    const Range range(page);
    const qreal now = page->property("contentY").toReal(), screen = std::max(line, page->height() * 0.9);
    qreal to = now;
    switch (event.key()) {
    case Qt::Key_Up: to -= line; break;
    case Qt::Key_Down: to += line; break;
    case Qt::Key_PageUp: to -= screen; break;
    case Qt::Key_PageDown: to += screen; break;
    case Qt::Key_Space: to += back ? -screen : screen; break;
    case Qt::Key_Home: to = range.top; break;
    case Qt::Key_End: to = range.bottom; break;
    default: return false;
    }
    QMetaObject::invokeMethod(page, "cancelFlick");
    const bool view = is(page, "QQuickItemView");
    // Rows not yet built have only an estimated height, so let a list find its ends.
    // The view's own idea of the end leaves out its margin.
    if (view && (event.key() == Qt::Key_Home || event.key() == Qt::Key_End)) {
        const bool home = event.key() == Qt::Key_Home;
        QMetaObject::invokeMethod(page, home ? "positionViewAtBeginning" : "positionViewAtEnd");
        const Range built(page);
        page->setProperty("contentY", home ? built.top : built.bottom);
    } else {
        page->setProperty("contentY", std::clamp(to, range.top, range.bottom));
    }

    // Keep a list's selection on the part now in view.
    if (!arrow && is(page, "QQuickListView") && (page == list || page == focus)) {
        const bool end = event.key() == Qt::Key_End;
        const int last = page->property("count").toInt() - 1;
        const int row = end ? last : std::clamp(indexAt(page, page->property("contentY").toReal() + 2), 0, std::max(0, last));
        if (page->property("keyNavigationEnabled").toBool())
            page->setProperty("currentIndex", row);
        else if (page == list)
            focusRow(page, row, end ? -1 : 1);
    }
    return true;
}

// A click on a page's text focuses that page, so the keys then scroll it. The
// click is still delivered: a button or field under it takes the focus itself.
void Scroller::focusPage(QQuickWindow *window, const QPointF &point) {
    auto *focus = window->activeFocusItem();
    if (is(focus, "QQuickTextEdit"))
        return;
    auto *scope = focus;
    while (scope && !is(scope, "QQuickPopupItem"))
        scope = scope->parentItem();
    if (!scope)
        scope = window->contentItem();
    if (auto *page = pageUnder(scope, point); page && !within(focus, page))
        page->forceActiveFocus(Qt::MouseFocusReason);
}
