#pragma once

#include <QSettings>
#include <QVariantMap>

namespace Writing {
inline QVariantMap load(QSettings &prefs) {
    auto number = [&](const QString &name, int minimum, int defaultValue, int maximum) {
        return qBound(minimum, prefs.value("writing/" + name, defaultValue).toInt(), maximum);
    };
    return {{"writingFace", number("writingFace", 0, 0, 3)},
            {"writingSize", number("writingSize", 13, 18, 30)},
            {"writingWidth", number("writingWidth", 480, 830, 1200)},
            {"leading", number("leading", 100, 120, 180)},
            {"startingMode", number("startingMode", 0, 0, 2)},
            {"typewriter", prefs.value("writing/typewriter", false).toBool()},
            {"emphasis", prefs.value("writing/emphasis", false).toBool()}};
}

inline void save(QSettings &prefs, QObject *window, const QVariantMap &initial) {
    // Another window might have changed a setting since this one opened.
    for (auto it = initial.cbegin(); it != initial.cend(); ++it) {
        const auto value = window->property(it.key().toLatin1().constData());
        if (value != it.value()) prefs.setValue("writing/" + it.key(), value);
    }
}
}
