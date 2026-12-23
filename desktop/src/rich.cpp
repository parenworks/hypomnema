#include "backend.h"

#include <QColor>
#include <QTextBlock>
#include <QTextCursor>
#include <QTextDocument>

namespace {
// Keep exact Org spelling alongside the editable text rather than converting
// the entire document through HTML when one word changes.
enum Property { Prefix = QTextFormat::UserProperty, Marker, Destination, Original, Spelling };

QTextCharFormat style(const QString &marker, const QString &url, const QColor &accent) {
    QTextCharFormat format;
    format.setProperty(Marker, marker);
    if (marker == "*") format.setFontWeight(QFont::Bold);
    if (marker == "/") format.setFontItalic(true);
    if (marker == "+") format.setFontStrikeOut(true);
    if (marker == "=" || marker == "~") format.setFontFamilies({"IBM Plex Mono"});
    if (marker == "link") {
        format.setProperty(Destination, url);
        format.setForeground(accent);
        format.setFontUnderline(true);
    }
    return format;
}

QString spelling(const QTextFragment &fragment) {
    const auto format = fragment.charFormat();
    const auto text = fragment.text();
    if (format.hasProperty(Original) && format.stringProperty(Original) == text)
        return format.stringProperty(Spelling);
    const auto marker = format.stringProperty(Marker);
    if (marker == "link")
        return "[[" + format.stringProperty(Destination) + "][" + text + "]]";
    return marker + text + marker;
}
}

QString Backend::orgText(QQuickTextDocument *document) const {
    QString result;
    for (auto block = document->textDocument()->begin(); block.isValid(); block = block.next()) {
        if (block.blockNumber()) result += '\n';
        result += block.blockFormat().stringProperty(Prefix);
        for (auto it = block.begin(); !it.atEnd(); ++it)
            result += spelling(it.fragment());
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
        paragraph.setProperty(Prefix, depth ? block.value("prefix").toString() : QString());
        if (depth) paragraph.setTopMargin(10);
        if (i) cursor.insertBlock(paragraph, QTextCharFormat());
        else cursor.setBlockFormat(paragraph);
        if (!depth) cursor.insertText(block.value("prefix").toString(), QTextCharFormat());
        auto runs = block.value("runs").toList();
        if (runs.isEmpty()) runs.append(QVariantMap{{"text", block.value("text")}});
        for (const auto &item : runs) {
            const auto run = item.toMap();
            const QString raw = run.value("spelling").toString();
            const QString text = run.value("text").toString();
            const auto kind = run.value("kind").toString();
            const auto marker = kind == "link" ? QStringLiteral("link") :
                kind.isEmpty() || kind == "plain" ? QString() : raw.left(1);
            auto format = style(marker, run.value("url").toString(), accent);
            if (depth) {
                format.setFontPointSize(depth == 1 ? 20 : 16);
                format.setFontWeight(QFont::DemiBold);
            }
            if (!marker.isEmpty()) {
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

void Backend::mark(QQuickTextDocument *document, int start, int end, const QString &marker,
                   const QString &url, const QString &label, const QColor &accent) {
    if (!m_editing || busy() || !document || (marker == "link" && !webAddress(url))) return;
    QTextCursor cursor(document->textDocument());
    cursor.setPosition(start);
    cursor.setPosition(end, QTextCursor::KeepAnchor);
    if (marker == "link")
        cursor.insertText(label.isEmpty() ? url : label, style(marker, url, accent));
    else if (cursor.hasSelection())
        cursor.setCharFormat(style(cursor.charFormat().stringProperty(Marker) == marker ? "" : marker, {}, accent));
}
