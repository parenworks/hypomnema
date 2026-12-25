#include "backend.h"

#include <QColor>
#include <QRegularExpression>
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
        format.setProperty(QTextFormat::FontSizeAdjustment, depth == 1 ? 2 : 1);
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

int indentation(const QString &text) {
    int i = 0;
    while (i < text.size() && (text[i] == ' ' || text[i] == '\t')) ++i;
    return i;
}

void taskPrefix(QTextBlockFormat &paragraph, const QString &prefix) {
    paragraph.setProperty(Prefix, prefix);
    paragraph.setLeftMargin(qMin(indentation(prefix), 12) * 10);
}

// A user can type a new literal region after the most recent Lisp preview.
// Inspect the live boundaries only when a line looks like a list item.
bool insideLiteral(const QTextBlock &block) {
    static const QRegularExpression begin("^#\\+begin_([a-z0-9_-]+)", QRegularExpression::CaseInsensitiveOption);
    QString end;
    for (auto b = block.document()->begin(); b != block; b = b.next()) {
        const auto line = b.text().trimmed();
        if (!end.isEmpty()) {
            if (line.compare(end, Qt::CaseInsensitive) == 0) end.clear();
        } else if (const auto m = begin.match(line); m.hasMatch()) {
            end = "#+end_" + m.captured(1);
        }
    }
    return !end.isEmpty();
}

// Qt cursor positions and QString indices both count UTF-16 units. Collect
// spans only on a mode switch, not on each keystroke.
struct Span { int rich, source, visibleLength, sourceLength; };

QString serialize(QTextDocument *document, QList<Span> *spans = nullptr) {
    QString result;
    for (auto block = document->begin(); block.isValid(); block = block.next()) {
        if (block.blockNumber()) result += '\n';
        result += block.blockFormat().stringProperty(Prefix);
        if (spans && block.begin().atEnd())
            spans->append({block.position(), int(result.size()), 0, 0});
        QString open;
        for (auto it = block.begin(); !it.atEnd(); ++it) {
            const auto fragment = it.fragment();
            const auto format = fragment.charFormat();
            transition(result, open, format.stringProperty(Marks));
            const auto raw = spelling(fragment);
            if (spans) {
                int first = 0, last = raw.size();
                if (format.stringProperty(Marker) == "link" && raw.startsWith("[[")) {
                    const int label = raw.indexOf("][");
                    first = label < 0 ? 2 : label + 2;
                    last -= 2;
                } else if (raw.size() == fragment.length() + 2) {
                    ++first;
                    --last;
                }
                spans->append({fragment.position(), int(result.size()) + first, fragment.length(), last - first});
            }
            result += raw;
        }
        transition(result, open, {});
    }
    return result;
}
}

QString Backend::orgText(QQuickTextDocument *document) const {
    return serialize(document->textDocument());
}

QVariantList Backend::mapSelection(QQuickTextDocument *rich, int start, int end, bool toSource) const {
    QList<Span> spans;
    serialize(rich->textDocument(), &spans);
    auto map = [&](int position, bool trailing) {
        int previous = 0;
        for (const auto &span : std::as_const(spans)) {
            const int from = toSource ? span.rich : span.source;
            const int to = toSource ? span.source : span.rich;
            const int length = toSource ? span.visibleLength : span.sourceLength;
            const int target = toSource ? span.sourceLength : span.visibleLength;
            if (position < from) return to;
            if (position < from + length) {
                // A title substituted for an unlabelled ID has no character map.
                if (length != target) return trailing ? to + target : to;
                return to + position - from;
            }
            previous = to + target;
            if (position == from + length && (trailing || !length)) return previous;
        }
        return previous;
    };
    return {map(start, false), map(end, end != start)};
}

QVariantList Backend::paragraphRange(QQuickTextDocument *document, int position) const {
    const auto block = document->textDocument()->findBlock(position);
    if (!block.isValid()) return {0, 0};
    return {block.position(), block.position() + block.length() - 1};
}

void Backend::setSpacing(QQuickTextDocument *document, int percent) {
    auto *doc = document->textDocument();
    if (doc->begin().blockFormat().lineHeight() == percent) return;
    // Initial layout should not be the first command in a new undo history.
    const bool fresh = !doc->isUndoAvailable() && !doc->isRedoAvailable();
    if (fresh) doc->setUndoRedoEnabled(false);
    QTextCursor cursor(doc);
    cursor.select(QTextCursor::Document);
    QTextBlockFormat spacing;
    spacing.setLineHeight(percent, QTextBlockFormat::ProportionalHeight);
    cursor.mergeBlockFormat(spacing);
    if (fresh) doc->setUndoRedoEnabled(true);
}

int Backend::headingLevel(QQuickTextDocument *document, int position) const {
    if (!document || !document->textDocument()) return -1;
    const auto block = document->textDocument()->findBlock(position);
    const auto format = block.blockFormat();
    if (!block.isValid() || format.boolProperty(Literal) || checkIndex(format)) return -1;
    return format.headingLevel();
}

void Backend::setHeading(QQuickTextDocument *document, int position, int level) {
    if ((!m_editing && !splitEditing()) || busy() || level < 0 || level > 6) return;
    const int current = headingLevel(document, position);
    if (current < 0 || level == current) return;
    QTextCursor cursor(document->textDocument());
    cursor.setPosition(position);
    const auto block = cursor.block();
    auto paragraph = block.blockFormat();
    paragraph.setHeadingLevel(level);
    paragraph.setProperty(Prefix, level ? QString(level, '*') + ' ' : QString());
    paragraph.setTopMargin(level ? 10 : 0);
    cursor.beginEditBlock();
    cursor.setBlockFormat(paragraph);
    cursor.setBlockCharFormat(style({}, {}, level));
    // Only change the visual heading attributes. Link destinations, code
    // spelling and nested emphasis must stay on the original fragments.
    QList<QPair<int, QTextCharFormat>> parts;
    for (auto it = block.begin(); !it.atEnd(); ++it)
        parts.append({it.fragment().length(), it.fragment().charFormat()});
    int offset = block.position();
    for (auto [length, format] : std::as_const(parts)) {
        if (level) format.setProperty(QTextFormat::FontSizeAdjustment, level == 1 ? 2 : 1);
        else format.clearProperty(QTextFormat::FontSizeAdjustment);
        if (!format.stringProperty(Marks).contains('*')) {
            if (level) format.setFontWeight(QFont::DemiBold);
            else format.clearProperty(QTextFormat::FontWeight);
        }
        cursor.setPosition(offset);
        offset += length;
        cursor.setPosition(offset, QTextCursor::KeepAnchor);
        cursor.setCharFormat(format);
    }
    cursor.endEditBlock();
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
        const bool quote = block.value("region") == "quote";
        const bool edge = block.contains("edge");
        QTextBlockFormat paragraph;
        paragraph.setProperty(Prefix, block.value("prefix").toString());
        if (block.value("kind") == "check") {
            const auto prefix = paragraph.stringProperty(Prefix);
            taskPrefix(paragraph, prefix);
            paragraph.setProperty(CheckCase, prefix.contains("[x]"));
        }
        paragraph.setProperty(Literal, block.value("literal").toBool());
        if (quote && !edge) paragraph.setLeftMargin(20);
        if (block.value("region") == "src") paragraph.setBackground(QColor(accent.red(), accent.green(), accent.blue(), 16));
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
            if (quote && !edge) format.setFontItalic(true);
            else if (paragraph.boolProperty(Literal) || block.contains("cells") || block.contains("tableRule"))
                format.setFontFamilies({"IBM Plex Mono"});
            if (edge || block.contains("rule")) {
                format.setForeground(accent);
                format.setProperty(QTextFormat::FontSizeAdjustment, -1);
            }
            if (kind == "link" || kind == "wiki" || kind == "file") {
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
            checks.append(QVariantMap{{"position", b.position()}, {"label", b.text()}, {"indent", format.leftMargin()},
                                      {"done", format.stringProperty(Prefix).at(index) != ' '}});
    }
    return checks;
}

QList<int> Backend::matches(QQuickTextDocument *document, const QString &query, bool matchCase) const {
    QList<int> positions;
    if (query.isEmpty() || query.contains('\n')) return positions;
    const auto text = raw(document);
    const auto sensitivity = matchCase ? Qt::CaseSensitive : Qt::CaseInsensitive;
    qsizetype from = 0;
    while ((from = text.indexOf(query, from, sensitivity)) >= 0) {
        positions.append(from);
        from += query.size();
    }
    return positions;
}

bool Backend::replaceMatches(QQuickTextDocument *document, const QString &query, const QString &replacement,
                             bool matchCase, int position, bool rich) {
    if (!m_editing || busy() || !document || replacement.contains('\n') || replacement.contains('\r') ||
        replacement.contains(QChar::ParagraphSeparator)) return false;
    auto positions = matches(document, query, matchCase);
    if (positions.isEmpty()) return false;
    if (position >= 0) {
        if (!positions.contains(position)) return false;
        positions = {position};
    }
    auto *doc = document->textDocument();
    QList<QTextCharFormat> formats;
    if (rich) {
        // Validate the entire operation before editing. A visible match can
        // cross invisible Org delimiters, including a link destination.
        auto block = doc->begin();
        auto it = block.begin();
        for (const int start : std::as_const(positions)) {
            while (block.isValid() && start >= block.position() + block.length()) {
                block = block.next();
                it = block.begin();
            }
            while (!it.atEnd() && !it.fragment().contains(start)) ++it;
            if (it.atEnd()) return false;
            const auto fragment = it.fragment();
            if (start + query.size() > fragment.position() + fragment.length()) return false;
            auto format = fragment.charFormat();
            if (format.stringProperty(Marker) == "link" &&
                (replacement.contains('[') || replacement.contains(']') ||
                 (replacement.isEmpty() && query.size() == fragment.length()))) return false;
            formats.append(format);
        }
    }
    QTextCursor cursor(doc);
    cursor.beginEditBlock();
    for (int i = positions.size() - 1; i >= 0; --i) {
        cursor.setPosition(positions[i]);
        cursor.setPosition(positions[i] + query.size(), QTextCursor::KeepAnchor);
        if (replacement.isEmpty()) cursor.removeSelectedText();
        else if (rich) cursor.insertText(replacement, formats[i]);
        else cursor.insertText(replacement);
    }
    cursor.endEditBlock();
    return true;
}

bool Backend::editList(QQuickTextDocument *document, int position, const QString &action) {
    if ((!m_editing && !splitEditing()) || busy() || !document) return false;
    QTextCursor cursor(document->textDocument());
    cursor.setPosition(position);
    auto paragraph = cursor.blockFormat();
    if (paragraph.boolProperty(Literal) || paragraph.headingLevel()) return false;
    const bool task = checkIndex(paragraph);
    const auto line = cursor.block().text();
    const auto prefix = task ? paragraph.stringProperty(Prefix) : QString();
    static const QRegularExpression item(
        R"(^([ \t]*)(?:[-+]|([0-9]{1,12})[.)]|(?<=\s)\*)[ \t]+(?:\[([ xX])\](?:[ \t]+|$))?)");
    const auto match = item.match(task ? prefix : line);
    if (!match.hasMatch() || insideLiteral(cursor.block())) return false;
    if (action == "indent" || action == "outdent") {
        const auto spaces = match.captured(1);
        const bool indent = action == "indent";
        if (!indent && spaces.isEmpty()) return true;
        const int remove = indent ? 0 : spaces.startsWith("  ") ? 2 : 1;
        // An asterisk at column zero would turn this item into a heading.
        if (!indent && line.startsWith(spaces + '*') && remove == spaces.size()) return true;
        if (task) {
            taskPrefix(paragraph, indent ? "  " + prefix : prefix.mid(remove));
            cursor.setBlockFormat(paragraph);
        } else {
            cursor.movePosition(QTextCursor::StartOfBlock);
            if (indent) cursor.insertText("  ", style({}, {}, 0));
            else {
                cursor.setPosition(cursor.position() + remove, QTextCursor::KeepAnchor);
                cursor.removeSelectedText();
            }
        }
        return true;
    }
    if (action != "return" || task || cursor.positionInBlock() < match.capturedLength()) return false;
    QString next = match.captured();
    if (line.mid(next.size()).trimmed().isEmpty()) {
        cursor.movePosition(QTextCursor::StartOfBlock);
        cursor.movePosition(QTextCursor::EndOfBlock, QTextCursor::KeepAnchor);
        cursor.removeSelectedText();
        return true;
    }
    if (match.hasCaptured(3)) {
        next[match.capturedStart(3)] = ' ';
        if (next.endsWith(']')) next += ' ';
    }
    if (match.hasCaptured(2)) {
        const auto number = match.captured(2);
        next.replace(match.capturedStart(2), number.size(),
                     QString::number(number.toLongLong() + 1).rightJustified(number.size(), '0'));
    }
    cursor.beginEditBlock();
    cursor.insertBlock(paragraph, QTextCharFormat());
    cursor.insertText(next, style({}, {}, 0));
    cursor.endEditBlock();
    return true;
}

bool Backend::editParagraph(QQuickTextDocument *document, int position, const QString &action) {
    if ((!m_editing && !splitEditing()) || busy() || !document) return false;
    QTextCursor cursor(document->textDocument());
    cursor.setPosition(position);
    auto paragraph = cursor.blockFormat();
    if (paragraph.boolProperty(Literal)) return false;
    const int index = checkIndex(paragraph);
    auto prefix = paragraph.stringProperty(Prefix);
    QTextBlockFormat next;
    next.setLineHeight(paragraph.lineHeight(), paragraph.lineHeightType());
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
        cursor.setBlockFormat(next);
    } else if (action == "toggle") {
        if (paragraph.headingLevel()) return false;
        if (index) {
            const auto done = paragraph.boolProperty(CheckCase) ? 'x' : 'X';
            prefix[index] = prefix[index] == ' ' ? done : ' ';
        }
        else prefix = "- [ ] ";
        taskPrefix(paragraph, prefix);
        cursor.setBlockFormat(paragraph);
    } else if (action != "return" || !cursor.atBlockEnd()) {
        return false;
    } else if (index && cursor.atBlockStart()) {
        cursor.setBlockFormat(next);
    } else {
        if (index) {
            prefix[index] = ' ';
            if (prefix.endsWith(']')) prefix += ' ';
            taskPrefix(next, prefix);
            next.setProperty(CheckCase, paragraph.boolProperty(CheckCase));
        }
        cursor.insertBlock(next, QTextCharFormat());
    }
    return true;
}

void Backend::mark(QQuickTextDocument *document, int start, int end, const QString &marker,
                   const QString &url, const QString &label, const QColor &accent) {
    if ((!m_editing && !splitEditing()) || busy() || !document) return;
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
