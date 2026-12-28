// Copyright 2026 Markov Dmitry Mikhailovich

#include "systemtray.h"

#include <QAction>
#include <QApplication>
#include <QIcon>
#include <QMenu>
#include <QSystemTrayIcon>
#include <QPainter>
#include <QPixmap>

SystemTray::SystemTray(QObject *parent) : QObject(parent) {
    if (!QSystemTrayIcon::isSystemTrayAvailable())
        qWarning() << "System tray is not available on this desktop";

    m_tray = new QSystemTrayIcon(this);
    QIcon icon = QApplication::windowIcon();
    if (icon.isNull())
        icon = QIcon(QStringLiteral(":/kabs.svg"));
    m_baseIcon = icon;
    m_tray->setIcon(icon);
    m_tray->setToolTip(QStringLiteral("Kabs"));

    m_menu = new QMenu();
    m_playPause = m_menu->addAction(tr("Play"));
    connect(m_playPause, &QAction::triggered,
        this, &SystemTray::playPauseRequested);

    QAction *prev = m_menu->addAction(tr("Previous"));
    connect(prev, &QAction::triggered,
        this, &SystemTray::previousRequested);

    QAction *next = m_menu->addAction(tr("Next"));
    connect(next, &QAction::triggered,
        this, &SystemTray::nextRequested);

    m_menu->addSeparator();

    QAction *show = m_menu->addAction(tr("Show Kabs"));
    connect(show, &QAction::triggered,
        this, &SystemTray::showRequested);

    QAction *quit = m_menu->addAction(tr("Quit Kabs"));
    connect(quit, &QAction::triggered,
        this, &SystemTray::quitRequested);

    m_tray->setContextMenu(m_menu);

    connect(m_tray, &QSystemTrayIcon::activated, this,
        [this](QSystemTrayIcon::ActivationReason reason) {
            if (reason == QSystemTrayIcon::Trigger
                || reason == QSystemTrayIcon::DoubleClick
                || reason == QSystemTrayIcon::MiddleClick)
                emit showRequested();
        });

    m_tray->show();
}

SystemTray::~SystemTray() {
    if (m_tray)
        m_tray->hide();
    delete m_menu;
    m_menu = nullptr;
}

void SystemTray::setNowPlaying(const QString &title,
                               const QString &artist,
                               bool playing) {
    if (m_playing != playing) {
        m_playing = playing;
        if (m_playPause)
            m_playPause->setText(playing ? tr("Pause") : tr("Play"));
    }
    m_title = title;
    m_artist = artist;
    if (title.isEmpty())
        m_progress = -1.0;
    updateTray();
}

void SystemTray::setPlaybackProgress(double percent) {
    m_progress = percent;
    updateTray();
}

// Rebuild the tooltip from the stored title, artist, playing state and
// progress. While audio plays, draw a small green badge on the app icon so
// the tray also shows the "now playing" state visually.
void SystemTray::updateTray() {
    if (!m_tray)
        return;
    QString tip;
    if (m_title.isEmpty()) {
        tip = QStringLiteral("Kabs");
    } else {
        const double p = qBound(0.0, m_progress, 100.0);
        const QString pct = m_progress >= 0.0
            ? QStringLiteral(" (%1%)").arg(qRound(p)) : QString();
        const QString state = m_playing ? QStringLiteral("▶ ") : QString();
        tip = state + m_title;
        if (!m_artist.isEmpty())
            tip += QStringLiteral(" — ") + m_artist;
        tip += pct + QStringLiteral(" — Kabs");
    }
    m_tray->setToolTip(tip);

    // Add a small playing badge to the tray icon while audio plays.
    QIcon icon = m_baseIcon;
    if (m_playing && !m_baseIcon.isNull()) {
        QPixmap pm = m_baseIcon.pixmap(64, 64);
        if (!pm.isNull()) {
            QPainter p(&pm);
            p.setRenderHint(QPainter::Antialiasing);
            p.setBrush(QColor(QStringLiteral("#1db954")));
            p.setPen(Qt::NoPen);
            p.drawEllipse(40, 40, 22, 22);
            p.end();
            icon = QIcon(pm);
        }
    }
    m_tray->setIcon(icon);
}

void SystemTray::notify(const QString &title, const QString &body) {
    if (!m_tray || !QSystemTrayIcon::supportsMessages())
        return;
    m_tray->showMessage(title, body, QSystemTrayIcon::Information, 5000);
}
