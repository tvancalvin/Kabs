#include "theme.h"

#include "settings.h"

#include <QGuiApplication>
#include <QPalette>
#include <QStyleHints>

Theme::Theme(Settings *settings, QObject *parent)
    : QObject(parent)
    , m_settings(settings) {
    connect(m_settings, &Settings::appThemeChanged, this, [this]() {
        applyPalette();
        emit changed();
    });
    connect(m_settings, &Settings::accentIndexChanged, this, [this]() {
        applyPalette();
        emit changed();
    });
    applyPalette();
}

bool Theme::dark() const {
    return m_settings->appTheme() == 0;
}

QColor Theme::pick(const char *darkColor, const char *lightColor) const {
    return QColor(dark() ? QLatin1String(darkColor)
                         : QLatin1String(lightColor));
}

QColor Theme::bg() const { return pick("#0b0e13", "#f4f6f9"); }
QColor Theme::surface() const { return pick("#131a24", "#ffffff"); }
QColor Theme::surfaceAlt() const { return pick("#121821", "#eef1f5"); }
QColor Theme::buttonBg() const { return pick("#1a2431", "#e7ecf2"); }
QColor Theme::hover() const { return pick("#1d2836", "#dde4ec"); }
QColor Theme::border() const { return pick("#1f2b3a", "#d9dfe8"); }
QColor Theme::borderStrong() const { return pick("#2c3e54", "#b9c3d0"); }
QColor Theme::text() const { return pick("#f2f5f8", "#151a21"); }
QColor Theme::textDim() const { return pick("#c7d2de", "#475362"); }
QColor Theme::textMuted() const { return pick("#93a1b1", "#5b6878"); }
QColor Theme::textFaint() const { return pick("#6f7f92", "#7a8796"); }
QColor Theme::iconDim() const { return pick("#8a97a8", "#5f6b7a"); }
QColor Theme::iconFaint() const { return pick("#5f6f82", "#8b97a5"); }
QColor Theme::coverBg() const { return pick("#1b2430", "#e3e8ef"); }
QColor Theme::track() const { return pick("#2a3545", "#ccd5e0"); }
namespace {
struct AccentDef {
    const char *dark;
    const char *darkHover;
    const char *darkText;
    const char *darkSoft;
    const char *light;
    const char *lightHover;
    const char *lightText;
    const char *lightSoft;
};
// One row per accent choice (same order as Settings::accentIndex):
// dark surface, dark hover, dark text, dark soft; then light values.
// Pink (index 6) was added after the original six choices.
const AccentDef kAccents[] = {
    {"#1db954", "#25d366", "#04140a", "#163324",
     "#14953f", "#0f8a39", "#ffffff", "#d8f3e2"},
    {"#3b82f6", "#60a5fa", "#ffffff", "#132a4a",
     "#2563eb", "#1d4ed8", "#ffffff", "#dbeafe"},
    {"#a855f7", "#c084fc", "#ffffff", "#2a1a40",
     "#7c3aed", "#6d28d9", "#ffffff", "#ede9fe"},
    {"#f97316", "#fb923c", "#1a0d02", "#3a2210",
     "#ea580c", "#c2410c", "#ffffff", "#ffedd5"},
    {"#ef4444", "#f87171", "#ffffff", "#3a1515",
     "#dc2626", "#b91c1c", "#ffffff", "#fee2e2"},
    {"#14b8a6", "#2dd4bf", "#04201d", "#0f2e2a",
     "#0d9488", "#0f766e", "#ffffff", "#ccfbf1"},
    {"#ec4899", "#f472b6", "#ffffff", "#3b182b",
     "#db2777", "#be185d", "#ffffff", "#fce7f3"},
};
int accentIndex(const Settings *settings) {
    const int i = settings ? settings->accentIndex() : 0;
    return qBound(0, i, 6);
}
}  // namespace

QColor Theme::accent() const {
    const AccentDef &a = kAccents[accentIndex(m_settings)];
    return pick(a.dark, a.light);
}
QColor Theme::accentHover() const {
    const AccentDef &a = kAccents[accentIndex(m_settings)];
    return pick(a.darkHover, a.lightHover);
}
QColor Theme::accentText() const {
    const AccentDef &a = kAccents[accentIndex(m_settings)];
    return pick(a.darkText, a.lightText);
}
QColor Theme::accentSoft() const {
    const AccentDef &a = kAccents[accentIndex(m_settings)];
    return pick(a.darkSoft, a.lightSoft);
}
QColor Theme::warning() const { return pick("#f5a524", "#9a6300"); }
QColor Theme::danger() const { return pick("#ff6b6b", "#c62828"); }
QColor Theme::playerBar() const { return pick("#10161e", "#ffffff"); }
QColor Theme::overlayTrack() const { return pick("#33ffffff", "#29000000"); }

void Theme::applyPalette() {
    const bool isDark = dark();
    if (auto *app = qobject_cast<QGuiApplication *>(QCoreApplication::instance()))
        app->styleHints()->setColorScheme(
            isDark ? Qt::ColorScheme::Dark : Qt::ColorScheme::Light);

    QPalette pal;
    pal.setColor(QPalette::Window, bg());
    pal.setColor(QPalette::WindowText, text());
    pal.setColor(QPalette::Base, surface());
    pal.setColor(QPalette::AlternateBase, surfaceAlt());
    pal.setColor(QPalette::Text, text());
    pal.setColor(QPalette::Button, buttonBg());
    pal.setColor(QPalette::ButtonText, text());
    pal.setColor(QPalette::BrightText, isDark ? QColor("#ffffff")
                                              : QColor("#000000"));
    pal.setColor(QPalette::Highlight, accent());
    pal.setColor(QPalette::HighlightedText, accentText());
    pal.setColor(QPalette::ToolTipBase, buttonBg());
    pal.setColor(QPalette::ToolTipText, text());
    pal.setColor(QPalette::PlaceholderText, iconDim());
    pal.setColor(QPalette::Disabled, QPalette::Text, iconDim());
    pal.setColor(QPalette::Disabled, QPalette::ButtonText, iconDim());
    pal.setColor(QPalette::Disabled, QPalette::WindowText, iconDim());
    QGuiApplication::setPalette(pal);
}
