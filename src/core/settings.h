// Copyright 2026 Markov Dmitry Mikhailovich

#pragma once

#include <QMap>
#include <QObject>
#include <QString>
#include <QVariantList>

class QSettings;

class Settings : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString serverUrl READ serverUrl
               WRITE setServerUrl NOTIFY serverUrlChanged)
    Q_PROPERTY(QString username READ username
               WRITE setUsername NOTIFY usernameChanged)
    Q_PROPERTY(QString webPath READ webPath)
    Q_PROPERTY(int syncInterval READ syncInterval
               WRITE setSyncInterval NOTIFY syncIntervalChanged)
    Q_PROPERTY(int progressInterval READ progressInterval
               WRITE setProgressInterval NOTIFY progressIntervalChanged)
    Q_PROPERTY(bool playerLocked READ playerLocked
               WRITE setPlayerLocked NOTIFY playerLockedChanged)
    Q_PROPERTY(int seekBackSeconds READ seekBackSeconds
               WRITE setSeekBackSeconds NOTIFY seekBackSecondsChanged)
    Q_PROPERTY(int seekForwardSeconds READ seekForwardSeconds
               WRITE setSeekForwardSeconds NOTIFY seekForwardSecondsChanged)
    Q_PROPERTY(bool sleepTimerEnabled READ sleepTimerEnabled
               WRITE setSleepTimerEnabled NOTIFY sleepTimerEnabledChanged)
    Q_PROPERTY(int sleepTimerMinutes READ sleepTimerMinutes
               WRITE setSleepTimerMinutes NOTIFY sleepTimerMinutesChanged)
    Q_PROPERTY(bool sleepTimerTrackActivity READ sleepTimerTrackActivity
               WRITE setSleepTimerTrackActivity
               NOTIFY sleepTimerTrackActivityChanged)
    Q_PROPERTY(int readerPageTheme READ readerPageTheme
               WRITE setReaderPageTheme NOTIFY readerPageThemeChanged)
    Q_PROPERTY(int readerRsvpWpm READ readerRsvpWpm
               WRITE setReaderRsvpWpm NOTIFY readerRsvpWpmChanged)
    Q_PROPERTY(int autoCacheMode READ autoCacheMode
               WRITE setAutoCacheMode NOTIFY autoCacheModeChanged)
    Q_PROPERTY(int autoCleanupMode READ autoCleanupMode
               WRITE setAutoCleanupMode NOTIFY autoCleanupModeChanged)
    Q_PROPERTY(int autoCleanupDelaySeconds
               READ autoCleanupDelaySeconds
               WRITE setAutoCleanupDelaySeconds
               NOTIFY autoCleanupDelaySecondsChanged)
    Q_PROPERTY(int autoCleanupUnusedPeriod
               READ autoCleanupUnusedPeriod
               WRITE setAutoCleanupUnusedPeriod
               NOTIFY autoCleanupUnusedPeriodChanged)
    Q_PROPERTY(int appTheme READ appTheme
               WRITE setAppTheme NOTIFY appThemeChanged)
    Q_PROPERTY(int accentIndex READ accentIndex
               WRITE setAccentIndex NOTIFY accentIndexChanged)
    Q_PROPERTY(bool compactMode READ compactMode
               WRITE setCompactMode NOTIFY compactModeChanged)
    Q_PROPERTY(QVariantList accounts READ accounts NOTIFY accountsChanged)
    Q_PROPERTY(int resumeRewindSeconds READ resumeRewindSeconds
               WRITE setResumeRewindSeconds NOTIFY resumeRewindChanged)
    Q_PROPERTY(int volumeBoostPercent READ volumeBoostPercent
               WRITE setVolumeBoostPercent NOTIFY volumeBoostChanged)
    // Sleep timer mode: 0 = minutes countdown, 1 = end of chapter,
    // 2 = end of track, 3 = end of book.
    Q_PROPERTY(int sleepMode READ sleepMode
               WRITE setSleepMode NOTIFY sleepModeChanged)
    // Player progress bar: 0 = overall book, 1 = current chapter.
    Q_PROPERTY(int progressBarMode READ progressBarMode
               WRITE setProgressBarMode NOTIFY progressBarModeChanged)
    Q_PROPERTY(bool closeToTray READ closeToTray
               WRITE setCloseToTray NOTIFY closeToTrayChanged)
    Q_PROPERTY(QString deviceId READ deviceId CONSTANT)

 public:
    enum AutoCacheMode {
        AutoCacheOff = 0,
        AutoCacheAll = 1,
        AutoCacheTextOnly = 2,
        AutoCacheAudioOnly = 3
    };
    Q_ENUM(AutoCacheMode)

    enum AutoCleanupMode {
        AutoCleanupOff = 0,
        AutoCleanupAfterFinish = 1,
        AutoCleanupUnused = 2
    };
    Q_ENUM(AutoCleanupMode)

    enum AutoCleanupUnusedPeriod {
        AutoCleanupWeek = 0,
        AutoCleanupMonth = 1,
        AutoCleanupYear = 2
    };
    Q_ENUM(AutoCleanupUnusedPeriod)
    explicit Settings(QObject *parent = nullptr);

    // Account — auto-save
    QString serverUrl() const;
    void setServerUrl(const QString &url);
    QString username() const;
    void setUsername(const QString &username);
    QString webPath() const;

    // General & Player — manual save
    int syncInterval() const;
    void setSyncInterval(int sec);
    int progressInterval() const;
    void setProgressInterval(int sec);
    bool playerLocked() const;
    void setPlayerLocked(bool locked);
    int seekBackSeconds() const;
    void setSeekBackSeconds(int seconds);
    int seekForwardSeconds() const;
    void setSeekForwardSeconds(int seconds);
    bool sleepTimerEnabled() const;
    void setSleepTimerEnabled(bool enabled);
    int sleepTimerMinutes() const;
    void setSleepTimerMinutes(int minutes);
    bool sleepTimerTrackActivity() const;
    void setSleepTimerTrackActivity(bool track);

    // Reader
    int readerPageTheme() const;
    void setReaderPageTheme(int theme);
    int readerRsvpWpm() const;
    void setReaderRsvpWpm(int wpm);

    // Cache
    int autoCacheMode() const;
    void setAutoCacheMode(int mode);
    Q_INVOKABLE bool autoCacheAudioEnabled() const;
    Q_INVOKABLE bool autoCacheEbookEnabled() const;

    int autoCleanupMode() const;
    void setAutoCleanupMode(int mode);
    int autoCleanupDelaySeconds() const;
    void setAutoCleanupDelaySeconds(int seconds);
    int autoCleanupUnusedPeriod() const;
    void setAutoCleanupUnusedPeriod(int period);

    // App theme: 0 = dark, 1 = light (auto-save)
    int appTheme() const;
    void setAppTheme(int theme);

    // Accent color index, auto-saved: 0 green, 1 blue, 2 purple,
    // 3 orange, 4 red, 5 teal, 6 pink. Theme maps it to accent colors.
    int accentIndex() const;
    void setAccentIndex(int index);

    // Compact mode: smaller library cards (auto-save)
    bool compactMode() const;
    void setCompactMode(bool compact);

    // Saved account profiles (server URL + username)
    QVariantList accounts() const;

    int resumeRewindSeconds() const;
    void setResumeRewindSeconds(int seconds);
    int volumeBoostPercent() const;
    void setVolumeBoostPercent(int percent);
    int sleepMode() const;
    void setSleepMode(int mode);
    int progressBarMode() const;
    void setProgressBarMode(int mode);
    bool closeToTray() const;
    void setCloseToTray(bool enabled);

    // Device ID — auto-generated, read-only
    QString deviceId() const;

    // Persist / reset manual-save values
    Q_INVOKABLE int savedSyncInterval() const;
    Q_INVOKABLE void saveSyncInterval();
    Q_INVOKABLE void resetSyncInterval();

    Q_INVOKABLE int savedProgressInterval() const;
    Q_INVOKABLE void saveProgressInterval();
    Q_INVOKABLE void resetProgressInterval();

    Q_INVOKABLE bool savedPlayerLocked() const;
    Q_INVOKABLE void savePlayerLocked();
    Q_INVOKABLE void resetPlayerLocked();

    Q_INVOKABLE bool savedSleepTimerEnabled() const;
    Q_INVOKABLE void saveSleepTimerEnabled();
    Q_INVOKABLE void resetSleepTimerEnabled();

    Q_INVOKABLE int savedSleepTimerMinutes() const;
    Q_INVOKABLE void saveSleepTimerMinutes();
    Q_INVOKABLE void resetSleepTimerMinutes();

    Q_INVOKABLE bool savedSleepTimerTrackActivity() const;
    Q_INVOKABLE void saveSleepTimerTrackActivity();
    Q_INVOKABLE void resetSleepTimerTrackActivity();

    Q_INVOKABLE int savedReaderPageTheme() const;
    Q_INVOKABLE void saveReaderPageTheme();
    Q_INVOKABLE void resetReaderPageTheme();

    Q_INVOKABLE int savedReaderRsvpWpm() const;
    Q_INVOKABLE void saveReaderRsvpWpm();
    Q_INVOKABLE void resetReaderRsvpWpm();

    Q_INVOKABLE int savedAutoCacheMode() const;
    Q_INVOKABLE void saveAutoCacheMode();
    Q_INVOKABLE void resetAutoCacheMode();

    Q_INVOKABLE int savedAutoCleanupMode() const;
    Q_INVOKABLE void saveAutoCleanupMode();
    Q_INVOKABLE void resetAutoCleanupMode();

    Q_INVOKABLE int savedAutoCleanupDelaySeconds() const;
    Q_INVOKABLE void saveAutoCleanupDelaySeconds();
    Q_INVOKABLE void resetAutoCleanupDelaySeconds();

    Q_INVOKABLE int savedAutoCleanupUnusedPeriod() const;
    Q_INVOKABLE void saveAutoCleanupUnusedPeriod();
    Q_INVOKABLE void resetAutoCleanupUnusedPeriod();

    Q_INVOKABLE void addAccount(const QString &serverUrl,
                                const QString &username);
    Q_INVOKABLE void removeAccount(const QString &serverUrl,
                                   const QString &username);

    // Last loaded book session (JSON): restored paused on next start.
    Q_INVOKABLE QString lastBookSession() const;

    // Saved Home page view state (JSON): library tab, section tab, sort,
    // filters, list/grid view, and cover size.
    Q_INVOKABLE QString homeState() const;
    Q_INVOKABLE void saveHomeState(const QString &json);
    Q_INVOKABLE void saveLastBookSession(const QString &json);
    Q_INVOKABLE void clearLastBookSession();

    // Per-book playback speed and bookmarks (stored locally in kabs.conf
    // as JSON under [General] bookSpeeds and bookmarks). Speeds are clamped
    // to 0.5..3.0. Bookmark entries hold { id, title, time } in book seconds.
    Q_INVOKABLE double bookSpeed(const QString &bookId) const;
    Q_INVOKABLE void setBookSpeed(const QString &bookId, double speed);
    Q_INVOKABLE QVariantList bookmarks(const QString &bookId) const;
    Q_INVOKABLE QString addBookmark(const QString &bookId,
                                    double time,
                                    const QString &title);
    Q_INVOKABLE void renameBookmark(const QString &bookId,
                                    const QString &id,
                                    const QString &title);
    Q_INVOKABLE void removeBookmark(const QString &bookId,
                                    const QString &id);

    // SSL pinned certificates
    Q_INVOKABLE void pinSslFingerprint(
        const QString &host, const QString &fingerprint);
    Q_INVOKABLE bool isSslPinned(
        const QString &host, const QString &fingerprint) const;
    Q_INVOKABLE void clearSslPins();

 signals:
    void serverUrlChanged();
    void usernameChanged();
    void syncIntervalChanged();
    void progressIntervalChanged();
    void playerLockedChanged();
    void seekBackSecondsChanged();
    void seekForwardSecondsChanged();
    void sleepTimerEnabledChanged();
    void sleepTimerMinutesChanged();
    void sleepTimerTrackActivityChanged();
    void readerPageThemeChanged();
    void readerRsvpWpmChanged();
    void autoCacheModeChanged();
    void autoCleanupModeChanged();
    void autoCleanupDelaySecondsChanged();
    void autoCleanupUnusedPeriodChanged();
    void appThemeChanged();
    void accentIndexChanged();
    void compactModeChanged();
    void accountsChanged();
    void resumeRewindChanged();
    void volumeBoostChanged();
    void sleepModeChanged();
    void progressBarModeChanged();
    void closeToTrayChanged();
    void bookmarksChanged(const QString &bookId);

 private:
    void saveValue(const QString &key, const QVariant &value);
    QVariant loadValue(const QString &key,
                       const QVariant &defaultValue) const;
    void removeValue(const QString &key);

    template <typename T>
    T storedValue(const QString &key, const T &def) const;
    template <typename T>
    void storeValue(const QString &key, const T &value);
    template <typename T, typename Notify>
    void resetStoredValue(const QString &key, T &member, const T &def,
                          Notify &&notify);

    void loadSslPins();
    void saveSslPins();

    QSettings *m_settings;
    QString m_serverUrl;
    QString m_username;
    QString m_webPath;
    int m_syncInterval = 60;
    int m_progressInterval = 30;
    bool m_playerLocked = false;
    int m_seekBackSeconds = 10;
    int m_seekForwardSeconds = 30;
    bool m_sleepTimerEnabled = false;
    int m_sleepTimerMinutes = 30;
    bool m_sleepTimerTrackActivity = true;
    int m_readerPageTheme = 0;
    int m_readerRsvpWpm = 250;
    int m_autoCacheMode = AutoCacheAll;
    int m_autoCleanupMode = AutoCleanupOff;
    int m_autoCleanupDelaySeconds = 10;
    int m_autoCleanupUnusedPeriod = AutoCleanupWeek;
    int m_appTheme = 0;
    int m_accentIndex = 0;
    bool m_compactMode = false;
    QVariantList m_accounts;
    int m_resumeRewindSeconds = 0;
    int m_volumeBoostPercent = 0;
    int m_sleepMode = 0;
    int m_progressBarMode = 0;
    bool m_closeToTray = false;
    QMap<QString, double> m_bookSpeeds;
    QMap<QString, QVariantList> m_bookmarks;
    QString m_deviceId;
    QMap<QString, QString> m_sslPins;
};
