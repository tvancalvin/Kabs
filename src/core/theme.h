#pragma once

#include <QColor>
#include <QObject>

class Settings;

class Theme : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool dark READ dark NOTIFY changed)
    Q_PROPERTY(QColor bg READ bg NOTIFY changed)
    Q_PROPERTY(QColor surface READ surface NOTIFY changed)
    Q_PROPERTY(QColor surfaceAlt READ surfaceAlt NOTIFY changed)
    Q_PROPERTY(QColor buttonBg READ buttonBg NOTIFY changed)
    Q_PROPERTY(QColor hover READ hover NOTIFY changed)
    Q_PROPERTY(QColor border READ border NOTIFY changed)
    Q_PROPERTY(QColor borderStrong READ borderStrong NOTIFY changed)
    Q_PROPERTY(QColor text READ text NOTIFY changed)
    Q_PROPERTY(QColor textDim READ textDim NOTIFY changed)
    Q_PROPERTY(QColor textMuted READ textMuted NOTIFY changed)
    Q_PROPERTY(QColor textFaint READ textFaint NOTIFY changed)
    Q_PROPERTY(QColor iconDim READ iconDim NOTIFY changed)
    Q_PROPERTY(QColor iconFaint READ iconFaint NOTIFY changed)
    Q_PROPERTY(QColor coverBg READ coverBg NOTIFY changed)
    Q_PROPERTY(QColor track READ track NOTIFY changed)
    Q_PROPERTY(QColor accent READ accent NOTIFY changed)
    Q_PROPERTY(QColor accentHover READ accentHover NOTIFY changed)
    Q_PROPERTY(QColor accentText READ accentText NOTIFY changed)
    Q_PROPERTY(QColor accentSoft READ accentSoft NOTIFY changed)
    Q_PROPERTY(QColor warning READ warning NOTIFY changed)
    Q_PROPERTY(QColor danger READ danger NOTIFY changed)
    Q_PROPERTY(QColor playerBar READ playerBar NOTIFY changed)
    Q_PROPERTY(QColor overlayTrack READ overlayTrack NOTIFY changed)

 public:
    explicit Theme(Settings *settings, QObject *parent = nullptr);

    bool dark() const;
    QColor bg() const;
    QColor surface() const;
    QColor surfaceAlt() const;
    QColor buttonBg() const;
    QColor hover() const;
    QColor border() const;
    QColor borderStrong() const;
    QColor text() const;
    QColor textDim() const;
    QColor textMuted() const;
    QColor textFaint() const;
    QColor iconDim() const;
    QColor iconFaint() const;
    QColor coverBg() const;
    QColor track() const;
    QColor accent() const;
    QColor accentHover() const;
    QColor accentText() const;
    QColor accentSoft() const;
    QColor warning() const;
    QColor danger() const;
    QColor playerBar() const;
    QColor overlayTrack() const;

 signals:
    void changed();

 private:
    QColor pick(const char *darkColor, const char *lightColor) const;
    void applyPalette();

    Settings *m_settings;
};
