#include "backend.h"

#include <QColor>
#include <QTextBlock>
#include <QTextCursor>
#include <QTextDocument>

namespace {
// Keep exact Org spelling alongside the editable text rather than converting
// the entire document through HTML when one word changes.
enum Property { Prefix = QTextFormat::UserProperty, Literal, CheckCase, Marks, Marker, Destination, Original, Spelling, LinkId };

QTextCharFormat style(const QString &marks, const QString &marker, int depth) {
    QTextCharFormat format;
    format.setProperty(Marks, marks);
    format.setProperty(Marker, marker);
    if (depth) {
        format.setFontPointSize(depth == 1 ? 20 : 16);
        format.setFontWeight(QFont::DemiBold);
    }
    if (marks.contains('*')) format.setFontWeight(QFont::Bold);
    if (marks.contains('/')) format.setFontItalic(true);
    if (marks.contains('+')) format.setFontStrikeOut(true);
    if (marker == "=" || marker == "~") format.setFontFamilies({"IBM Plex Mono"});
    return format;
}

QTextCharFormat linkStyle(const QString &url, const QColor &accent, int depth, int serial) {
    auto format = style({}, "link", depth);
    format.setProperty(LinkId, serial);
    format.setProperty(Destination, url);
    format.setForeground(accent);
    format.setFontUnderline(true);
    return format;
}

int sharedDepth(const QString &open, const QString &next) {
    int common = 0;
    while (common < open.size() && common < next.size() && open[common] == next[common])
        ++common;
    return common;
}

// Keep the common outer delimiters open across adjacent Qt fragments.
void transition(QString &result, QString &open, const QString &next) {
    const int common = sharedDepth(open, next);
    for (int i = open.size(); i > common; --i) result += open[i - 1];
    result += next.mid(common);
    open = next;
}

QString spelling(const QTextFragment &fragment) {
    const auto format = fragment.charFormat();
    const auto text = fragment.text();
    if (format.hasProperty(Original) && format.stringProperty(Original) == text)
        return format.stringProperty(Spelling);
    const auto marker = format.stringProperty(Marker);
    if (marker == "link") {
        if (format.hasProperty(Spelling) && !format.stringProperty(Spelling).startsWith("[["))
            return text;
        return "[[" + format.stringProperty(Destination) + "][" + text + "]]";
    }
    return marker + text + marker;
}

int checkIndex(const QTextBlockFormat &format) {
    return format.stringProperty(Prefix).indexOf('[') + 1;
}
}

QString Backend::orgText(QQuickTextDocument *document) const {
    QString result;
    for (auto block = document->textDocument()->begin(); block.isValid(); block = block.next()) {
        if (block.blockNumber()) result += '\n';
        result += block.blockFormat().stringProperty(Prefix);
        QString open;
        for (auto it = block.begin(); !it.atEnd(); ++it) {
            transition(result, open, it.fragment().charFormat().stringProperty(Marks));
            result += spelling(it.fragment());
        }
        transition(result, open, {});
    }
    return result;
}

bool Backend::project(QQuickTextDocument *document, const QVariantList &blocks,
                      const QString &source, const QColor &accent) {
    auto *doc = document->textDocument();
    doc->setUndoRedoEnabled(false);
    doc->clear();
    QTextCursor cursor(doc);
    cursor.beginEditBlock();
    for (int i = 0; i < blocks.size(); ++i) {
        const auto block = blocks[i].toMap();
        const int depth = block.value("depth").toInt();
        QTextBlockFormat paragraph;
        paragraph.setProperty(Prefix, block.value("prefix").toString());
        if (block.value("kind") == "check" && paragraph.stringProperty(Prefix).contains("[x]"))
            paragraph.setProperty(CheckCase, true);
        paragraph.setProperty(Literal, block.value("literal").toBool());
        paragraph.setHeadingLevel(depth);
        if (depth) paragraph.setTopMargin(10);
        if (i) cursor.insertBlock(paragraph, QTextCharFormat());
        else cursor.setBlockFormat(paragraph);
        auto runs = block.value("runs").toList();
        if (runs.isEmpty()) runs.append(QVariantMap{{"text", block.value("text")}});
        for (const auto &item : runs) {
            const auto run = item.toMap();
            const QString raw = run.value("spelling").toString();
            const QString text = run.value("text").toString();
            const auto kind = run.value("kind").toString();
            const auto marker = kind == "code" ? raw.left(1) : QString();
            auto format = style(run.value("marks").toString(), marker, depth);
            if (paragraph.boolProperty(Literal)) format.setFontFamilies({"IBM Plex Mono"});
            if (kind == "link" || kind == "wiki") {
                const auto destination = run.value("destination", run.value("url")).toString();
                format = linkStyle(destination, accent, depth, ++m_linkSerial);
                format.setProperty(Original, text);
                format.setProperty(Spelling, raw);
            }
            cursor.insertText(text, format);
        }
    }
    cursor.endEditBlock();
    doc->setUndoRedoEnabled(true);
    if (orgText(document) == source) return true;
    m_error = tr("Open this document in Source to preserve its exact text.");
    emit changed();
    return false;
}

QVariantList Backend::draftChecks(QQuickTextDocument *document) const {
    QVariantList checks;
    for (auto b = document->textDocument()->begin(); b.isValid(); b = b.next()) {
        const auto format = b.blockFormat();
        const int index = checkIndex(format);
        if (index)
            checks.append(QVariantMap{{"position", b.position()}, {"label", b.text()},
                                      {"done", format.stringProperty(Prefix).at(index) != ' '}});
    }
    return checks;
}

bool Backend::editParagraph(QQuickTextDocument *document, int position, const QString &action) {
    if (!m_editing || busy() || !document) return false;
    QTextCursor cursor(document->textDocument());
    cursor.setPosition(position);
    auto paragraph = cursor.blockFormat();
    if (paragraph.boolProperty(Literal)) return false;
    const int index = checkIndex(paragraph);
    auto prefix = paragraph.stringProperty(Prefix);
    if (action == "space") {
        // A space after a link or marked word belongs to the paragraph,
        // not the destination or the closing delimiter.
        if (cursor.atBlockStart()) return false;
        const auto left = cursor.charFormat();
        QString marks = left.stringProperty(Marks);
        if (marks.isEmpty() && left.stringProperty(Marker).isEmpty()) return false;
        if (!cursor.atBlockEnd()) {
            auto right = cursor;
            right.movePosition(QTextCursor::NextCharacter);
            if (right.charFormat() == left) return false;
            marks.truncate(sharedDepth(marks, right.charFormat().stringProperty(Marks)));
        } else {
            marks.clear();
        }
        cursor.insertText(" ", style(marks, {}, paragraph.headingLevel()));
    } else if (action == "backspace") {
        if (!index || !cursor.atBlockStart()) return false;
        cursor.setBlockFormat(QTextBlockFormat());
    } else if (action == "toggle") {
        if (paragraph.headingLevel()) return false;
        if (index) {
            const auto done = paragraph.boolProperty(CheckCase) ? 'x' : 'X';
            prefix[index] = prefix[index] == ' ' ? done : ' ';
        }
        else prefix = "- [ ] ";
        paragraph.setProperty(Prefix, prefix);
        cursor.setBlockFormat(paragraph);
    } else if (action != "return" || !cursor.atBlockEnd()) {
        return false;
    } else if (index && cursor.atBlockStart()) {
        cursor.setBlockFormat(QTextBlockFormat());
    } else {
        QTextBlockFormat next;
        if (index) {
            prefix[index] = ' ';
            if (prefix.endsWith(']')) prefix += ' ';
            next.setProperty(Prefix, prefix);
            next.setProperty(CheckCase, paragraph.boolProperty(CheckCase));
        }
        cursor.insertBlock(next, QTextCharFormat());
    }
    return true;
}

void Backend::mark(QQuickTextDocument *document, int start, int end, const QString &marker,
                   const QString &url, const QString &label, const QColor &accent) {
    if (!m_editing || busy() || !document) return;
    QTextCursor cursor(document->textDocument());
    cursor.setPosition(start);
    cursor.setPosition(end, QTextCursor::KeepAnchor);
    if (marker == "link" || marker == "wiki") {
        if (cursor.blockFormat().boolProperty(Literal) || cursor.block() != document->textDocument()->findBlock(start)) return;
        if (marker == "link" ? !webAddress(url) : !url.startsWith("hypo:")) return;
        cursor.insertText(label.isEmpty() ? url : label,
                          linkStyle(url, accent, cursor.blockFormat().headingLevel(), ++m_linkSerial));
        return;
    }
    if (!cursor.hasSelection()) return;
    // Snapshot the affected ranges before changing formats invalidates iterators.
    struct Range { int from, to, depth; QString marks, code; };
    QList<Range> ranges;
    bool remove = true;
    for (auto b = document->textDocument()->findBlock(start); b.isValid() && b.position() < end; b = b.next()) {
        if (b.blockFormat().boolProperty(Literal)) continue;
        for (auto it = b.begin(); !it.atEnd(); ++it) {
            const auto fragment = it.fragment();
            const int first = qMax(start, fragment.position());
            const int last = qMin(end, fragment.position() + fragment.length());
            if (first >= last) continue;
            const auto format = fragment.charFormat();
            const auto code = format.stringProperty(Marker);
            if (code == "link" || (!code.isEmpty() && marker != "=")) continue;
            const auto marks = format.stringProperty(Marks);
            if (marker == "=" ? code.isEmpty() : !marks.contains(marker)) remove = false;
            ranges.append({first, last, b.blockFormat().headingLevel(), marks, code});
        }
    }
    if (ranges.isEmpty()) return;
    // Wrapping "one /two/" in bold must produce "*one /two/*", not
    // partially overlapping spans on either side of the italic fragment.
    QString outer = ranges.first().marks;
    for (const auto &range : std::as_const(ranges))
        outer.truncate(sharedDepth(outer, range.marks));
    cursor.beginEditBlock();
    for (auto range : ranges) {
        if (marker == "=") range.code = remove ? QString() : marker;
        else if (remove) range.marks.remove(marker);
        else range.marks.remove(marker).insert(outer.size(), marker);
        cursor.setPosition(range.from);
        cursor.setPosition(range.to, QTextCursor::KeepAnchor);
        cursor.setCharFormat(style(range.marks, range.code, range.depth));
    }
    cursor.endEditBlock();
}
