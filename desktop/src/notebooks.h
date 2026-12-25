#pragma once

#include <QProcessEnvironment>
#include <QString>

// A managed book is either the root book or an immediate, keyed child.
// Explicit external databases (including previews) have no shelf root.
struct Notebook {
    QString path, key, root;
    static Notebook initial();
    QString name() const;
    QProcessEnvironment environment() const;
};
