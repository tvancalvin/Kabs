// Copyright 2026 Markov Dmitry Mikhailovich

#pragma once

#include <QIcon>
#include <QObject>
#include <QString>

class QSystemTrayIcon;
class QMenu;
class QAction;

class SystemTray : public QObject {
    Q_OBJECT

 public:
    explicit SystemTray(QObject *parent = nullptr);
    ~SystemTray() override;

    Q_INVOKABLE void setNowPlaying(const QString &title,
                                   const QString &artist,
                                   bool playing);
    // Update the tooltip progress percentage (0..100) without changing
    // the current title; setNowPlaying() resets it when playback stops.
    Q_INVOKABLE void setPlaybackProgress(double percent);
    // Show a desktop notification through the tray icon (download finished,
    // sleep timer paused playback, playlist finished).
    Q_INVOKABLE void notify(const QString &title,
                            const QString &body);

 signals:
    void playPauseRequested();
    void nextRequested();
    void previousRequested();
    void showRequested();
    void quitRequested();

 private:
    QSystemTrayIcon *m_tray = nullptr;
    QMenu *m_menu = nullptr;
    QAction *m_playPause = nullptr;
    bool m_playing = false;
    QString m_title;
    QString m_artist;
    double m_progress = -1.0;
    QIcon m_baseIcon;
    void updateTray();
};
