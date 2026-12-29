// Copyright 2026 Markov Dmitry Mikhailovich

#include "settings.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSettings>
#include <QUrl>
#include <QUuid>

Settings::Settings(QObject *parent)
    : QObject(parent)
    , m_settings(new QSettings(this)) {
    m_settings->beginGroup(QStringLiteral("Account"));
    m_serverUrl = loadValue(QStringLiteral("serverUrl"),
        QStringLiteral("https://demo.audiobookshelf.com")).toString();
    m_username = loadValue(QStringLiteral("username"), QString()).toString();
    m_webPath = loadValue(QStringLiteral("webPath"), QString()).toString();
    m_settings->endGroup();

    m_syncInterval = qMax(10,
        loadValue(QStringLiteral("syncInterval"), 60).toInt());
    m_progressInterval = qMax(5,
        loadValue(QStringLiteral("progressInterval"), 30).toInt());
    m_playerLocked = loadValue(
        QStringLiteral("playerLocked"), false).toBool();
    m_seekBackSeconds = qMax(1,
        loadValue(QStringLiteral("seekBackSeconds"), 10).toInt());
    m_seekForwardSeconds = qMax(1,
        loadValue(QStringLiteral("seekForwardSeconds"), 30).toInt());
    m_sleepTimerEnabled = loadValue(
        QStringLiteral("sleepTimerEnabled"), false).toBool();
    m_sleepTimerMinutes = qMax(1,
        loadValue(QStringLiteral("sleepTimerMinutes"), 30).toInt());
    m_sleepTimerTrackActivity = loadValue(
        QStringLiteral("sleepTimerTrackActivity"), true).toBool();
    m_readerPageTheme = qBound(0,
        loadValue(QStringLiteral("readerPageTheme"), 0).toInt(), 2);
    m_readerRsvpWpm = qBound(80,
        loadValue(QStringLiteral("readerRsvpWpm"), 250).toInt(), 900);
    m_autoCacheMode = qBound(0,
        loadValue(QStringLiteral("autoCacheMode"), AutoCacheAll).toInt(),
        3);
    m_autoCleanupMode = qBound(0,
        loadValue(QStringLiteral("autoCleanupMode"), AutoCleanupOff).toInt(),
        2);
    m_autoCleanupDelaySeconds = qBound(1,
        loadValue(
            QStringLiteral("autoCleanupDelaySeconds"), 10).toInt(),
        3600);
    m_autoCleanupUnusedPeriod = qBound(0,
        loadValue(QStringLiteral("autoCleanupUnusedPeriod"),
                  AutoCleanupWeek).toInt(),
        2);
    m_appTheme = qBound(0,
        loadValue(QStringLiteral("appTheme"), 0).toInt(), 1);
    m_accentIndex = qBound(0,
        loadValue(QStringLiteral("accentIndex"), 0).toInt(), 6);
    m_resumeRewindSeconds = qMax(0,
        loadValue(QStringLiteral("resumeRewindSeconds"), 0).toInt());
    m_volumeBoostPercent = qBound(0,
        loadValue(QStringLiteral("volumeBoostPercent"), 0).toInt(), 100);
    // Migrate the old sleepAtChapterEnd switch to sleepMode.
    const bool hasSleepMode = m_settings->contains(QStringLiteral("sleepMode"));
    const int legacySleepMode = loadValue(
        QStringLiteral("sleepAtChapterEnd"), false).toBool() ? 1 : 0;
    m_sleepMode = qBound(0, hasSleepMode
        ? loadValue(QStringLiteral("sleepMode"), 0).toInt()
        : legacySleepMode, 3);
    m_progressBarMode = qBound(0,
        loadValue(QStringLiteral("progressBarMode"), 0).toInt(), 1);
    m_closeToTray = loadValue(
        QStringLiteral("closeToTray"), false).toBool();

    const QJsonObject speedsObj = QJsonDocument::fromJson(
        loadValue(QStringLiteral("bookSpeeds"),
            QStringLiteral("{}")).toString().toUtf8()).object();
    for (auto it = speedsObj.begin(); it != speedsObj.end(); ++it)
        m_bookSpeeds.insert(it.key(), it.value().toDouble());

    const QJsonObject marksObj = QJsonDocument::fromJson(
        loadValue(QStringLiteral("bookmarks"),
            QStringLiteral("{}")).toString().toUtf8()).object();
    for (auto it = marksObj.begin(); it != marksObj.end(); ++it) {
        const QJsonArray arr = it.value().toArray();
        QVariantList list;
        for (const QJsonValue &v : arr) {
            const QJsonObject o = v.toObject();
            QVariantMap m;
            m[QStringLiteral("id")] = o.value(QStringLiteral("id")).toString();
            m[QStringLiteral("title")] = o.value(QStringLiteral("title")).toString();
            m[QStringLiteral("time")] = o.value(QStringLiteral("time")).toDouble();
            list.append(m);
        }
        m_bookmarks.insert(it.key(), list);
    }
    m_compactMode = loadValue(
        QStringLiteral("compactMode"), false).toBool();

    const QByteArray accountsJson =
        loadValue(QStringLiteral("accounts"), QStringLiteral("[]"))
            .toString().toUtf8();
    const QJsonArray accountsArr =
        QJsonDocument::fromJson(accountsJson).array();
    for (const QJsonValue &v : accountsArr) {
        const QJsonObject o = v.toObject();
        const QString serverUrl = o.value(
            QStringLiteral("serverUrl")).toString();
        const QString username = o.value(
            QStringLiteral("username")).toString();
        if (serverUrl.isEmpty() || username.isEmpty())
            continue;
        QVariantMap entry;
        entry[QStringLiteral("serverUrl")] = serverUrl;
        entry[QStringLiteral("username")] = username;
        entry[QStringLiteral("label")] = username + QStringLiteral(" @ ")
            + QUrl(serverUrl).authority();
        m_accounts.append(entry);
    }

    m_deviceId = m_settings->value(
        QStringLiteral("deviceId")).toString();
    if (m_deviceId.isEmpty()) {
        m_deviceId = QUuid::createUuid().toString(QUuid::WithoutBraces);
        m_settings->setValue(QStringLiteral("deviceId"), m_deviceId);
    }

    loadSslPins();
}

// ─── Private helpers ──────────────────────────────────────────────

void Settings::saveValue(const QString &key, const QVariant &value) {
    m_settings->setValue(key, value);
}

QVariant Settings::loadValue(
    const QString &key, const QVariant &defaultValue) const {
    return m_settings->value(key, defaultValue);
}

void Settings::removeValue(const QString &key) {
    m_settings->remove(key);
}

template <typename T>
T Settings::storedValue(const QString &key, const T &def) const {
    return loadValue(key, def).template value<T>();
}

template <typename T>
void Settings::storeValue(const QString &key, const T &value) {
    saveValue(key, value);
}

template <typename T, typename Notify>
void Settings::resetStoredValue(const QString &key, T &member,
                                const T &def, Notify &&notify) {
    removeValue(key);
    member = def;
    notify();
}

// ─── Account — auto-save ──────────────────────────────────────────

QString Settings::serverUrl() const { return m_serverUrl; }

void Settings::setServerUrl(const QString &url) {
    QString clean = url;
    while (clean.endsWith(QLatin1Char('/')))
        clean.chop(1);
    if (m_serverUrl != clean) {
        m_serverUrl = clean;
        m_settings->beginGroup(QStringLiteral("Account"));
        m_settings->setValue(QStringLiteral("serverUrl"), clean);
        m_settings->endGroup();
        emit serverUrlChanged();
    }
}

QString Settings::username() const { return m_username; }

void Settings::setUsername(const QString &username) {
    if (m_username != username) {
        m_username = username;
        m_settings->beginGroup(QStringLiteral("Account"));
        m_settings->setValue(QStringLiteral("username"), username);
        m_settings->endGroup();
        emit usernameChanged();
    }
}

QString Settings::webPath() const { return m_webPath; }

// ─── General & Player — manual save ───────────────────────────────

int Settings::syncInterval() const { return m_syncInterval; }

void Settings::setSyncInterval(int sec) {
    sec = qMax(10, sec);
    if (m_syncInterval != sec) {
        m_syncInterval = sec;
        emit syncIntervalChanged();
    }
}

int Settings::progressInterval() const { return m_progressInterval; }

void Settings::setProgressInterval(int sec) {
    sec = qMax(5, sec);
    if (m_progressInterval != sec) {
        m_progressInterval = sec;
        emit progressIntervalChanged();
    }
}

bool Settings::playerLocked() const { return m_playerLocked; }

void Settings::setPlayerLocked(bool locked) {
    if (m_playerLocked != locked) {
        m_playerLocked = locked;
        emit playerLockedChanged();
    }
}

int Settings::seekBackSeconds() const { return m_seekBackSeconds; }

void Settings::setSeekBackSeconds(int seconds) {
    seconds = qMax(1, seconds);
    if (m_seekBackSeconds != seconds) {
        m_seekBackSeconds = seconds;
        saveValue(QStringLiteral("seekBackSeconds"), seconds);
        emit seekBackSecondsChanged();
    }
}

int Settings::seekForwardSeconds() const { return m_seekForwardSeconds; }

void Settings::setSeekForwardSeconds(int seconds) {
    seconds = qMax(1, seconds);
    if (m_seekForwardSeconds != seconds) {
        m_seekForwardSeconds = seconds;
        saveValue(QStringLiteral("seekForwardSeconds"), seconds);
        emit seekForwardSecondsChanged();
    }
}

bool Settings::sleepTimerEnabled() const { return m_sleepTimerEnabled; }

void Settings::setSleepTimerEnabled(bool enabled) {
    if (m_sleepTimerEnabled != enabled) {
        m_sleepTimerEnabled = enabled;
        emit sleepTimerEnabledChanged();
    }
}

int Settings::sleepTimerMinutes() const { return m_sleepTimerMinutes; }

void Settings::setSleepTimerMinutes(int minutes) {
    minutes = qMax(1, minutes);
    if (m_sleepTimerMinutes != minutes) {
        m_sleepTimerMinutes = minutes;
        emit sleepTimerMinutesChanged();
    }
}

bool Settings::sleepTimerTrackActivity() const {
    return m_sleepTimerTrackActivity;
}

void Settings::setSleepTimerTrackActivity(bool track) {
    if (m_sleepTimerTrackActivity != track) {
        m_sleepTimerTrackActivity = track;
        emit sleepTimerTrackActivityChanged();
    }
}

// ─── Reader ───────────────────────────────────────────────────────

int Settings::readerPageTheme() const { return m_readerPageTheme; }

void Settings::setReaderPageTheme(int theme) {
    theme = qBound(0, theme, 2);
    if (m_readerPageTheme != theme) {
        m_readerPageTheme = theme;
        emit readerPageThemeChanged();
    }
}

int Settings::readerRsvpWpm() const { return m_readerRsvpWpm; }

void Settings::setReaderRsvpWpm(int wpm) {
    wpm = qBound(80, wpm, 900);
    if (m_readerRsvpWpm != wpm) {
        m_readerRsvpWpm = wpm;
        emit readerRsvpWpmChanged();
    }
}

// ─── Cache ────────────────────────────────────────────────────────

int Settings::autoCacheMode() const { return m_autoCacheMode; }

void Settings::setAutoCacheMode(int mode) {
    mode = qBound(0, mode, 3);
    if (m_autoCacheMode != mode) {
        m_autoCacheMode = mode;
        emit autoCacheModeChanged();
    }
}

bool Settings::autoCacheAudioEnabled() const {
    return m_autoCacheMode == AutoCacheAll
        || m_autoCacheMode == AutoCacheAudioOnly;
}

bool Settings::autoCacheEbookEnabled() const {
    return m_autoCacheMode == AutoCacheAll
        || m_autoCacheMode == AutoCacheTextOnly;
}

int Settings::autoCleanupMode() const { return m_autoCleanupMode; }

void Settings::setAutoCleanupMode(int mode) {
    mode = qBound(0, mode, 2);
    if (m_autoCleanupMode != mode) {
        m_autoCleanupMode = mode;
        emit autoCleanupModeChanged();
    }
}

int Settings::autoCleanupDelaySeconds() const {
    return m_autoCleanupDelaySeconds;
}

void Settings::setAutoCleanupDelaySeconds(int seconds) {
    seconds = qBound(1, seconds, 3600);
    if (m_autoCleanupDelaySeconds != seconds) {
        m_autoCleanupDelaySeconds = seconds;
        emit autoCleanupDelaySecondsChanged();
    }
}

int Settings::autoCleanupUnusedPeriod() const {
    return m_autoCleanupUnusedPeriod;
}

void Settings::setAutoCleanupUnusedPeriod(int period) {
    period = qBound(0, period, 2);
    if (m_autoCleanupUnusedPeriod != period) {
        m_autoCleanupUnusedPeriod = period;
        emit autoCleanupUnusedPeriodChanged();
    }
}

// ─── App theme ────────────────────────────────────────────────────

int Settings::appTheme() const { return m_appTheme; }

void Settings::setAppTheme(int theme) {
    theme = qBound(0, theme, 1);
    if (m_appTheme != theme) {
        m_appTheme = theme;
        saveValue(QStringLiteral("appTheme"), m_appTheme);
        emit appThemeChanged();
    }
}

int Settings::accentIndex() const { return m_accentIndex; }

void Settings::setAccentIndex(int index) {
    index = qBound(0, index, 6);
    if (m_accentIndex != index) {
        m_accentIndex = index;
        saveValue(QStringLiteral("accentIndex"), m_accentIndex);
        emit accentIndexChanged();
    }
}

bool Settings::compactMode() const { return m_compactMode; }

void Settings::setCompactMode(bool compact) {
    if (m_compactMode != compact) {
        m_compactMode = compact;
        saveValue(QStringLiteral("compactMode"), m_compactMode);
        emit compactModeChanged();
    }
}

QVariantList Settings::accounts() const { return m_accounts; }

void Settings::addAccount(const QString &serverUrl,
                          const QString &username) {
    QString url = serverUrl;
    while (url.endsWith(QLatin1Char('/')))
        url.chop(1);
    if (url.isEmpty() || username.isEmpty())
        return;
    for (const QVariant &v : m_accounts) {
        const QVariantMap m = v.toMap();
        if (m.value(QStringLiteral("serverUrl")).toString() == url
            && m.value(QStringLiteral("username")).toString() == username)
            return;
    }
    QVariantMap entry;
    entry[QStringLiteral("serverUrl")] = url;
    entry[QStringLiteral("username")] = username;
    entry[QStringLiteral("label")] = username + QStringLiteral(" @ ")
        + QUrl(url).authority();
    m_accounts.append(entry);
    QJsonArray arr;
    for (const QVariant &v : m_accounts) {
        const QVariantMap m = v.toMap();
        QJsonObject o;
        o[QStringLiteral("serverUrl")] =
            m.value(QStringLiteral("serverUrl")).toString();
        o[QStringLiteral("username")] =
            m.value(QStringLiteral("username")).toString();
        arr.append(o);
    }
    saveValue(QStringLiteral("accounts"),
        QString::fromUtf8(
            QJsonDocument(arr).toJson(QJsonDocument::Compact)));
    emit accountsChanged();
}

void Settings::removeAccount(const QString &serverUrl,
                             const QString &username) {
    bool removed = false;
    for (int i = m_accounts.size() - 1; i >= 0; --i) {
        const QVariantMap m = m_accounts.at(i).toMap();
        if (m.value(QStringLiteral("serverUrl")).toString() == serverUrl
            && m.value(QStringLiteral("username")).toString() == username) {
            m_accounts.removeAt(i);
            removed = true;
        }
    }
    if (!removed)
        return;
    QJsonArray arr;
    for (const QVariant &v : m_accounts) {
        const QVariantMap m = v.toMap();
        QJsonObject o;
        o[QStringLiteral("serverUrl")] =
            m.value(QStringLiteral("serverUrl")).toString();
        o[QStringLiteral("username")] =
            m.value(QStringLiteral("username")).toString();
        arr.append(o);
    }
    saveValue(QStringLiteral("accounts"),
        QString::fromUtf8(
            QJsonDocument(arr).toJson(QJsonDocument::Compact)));
    emit accountsChanged();
}

int Settings::resumeRewindSeconds() const { return m_resumeRewindSeconds; }

void Settings::setResumeRewindSeconds(int seconds) {
    if (seconds < 0)
        seconds = 0;
    if (m_resumeRewindSeconds != seconds) {
        m_resumeRewindSeconds = seconds;
        saveValue(QStringLiteral("resumeRewindSeconds"), seconds);
        emit resumeRewindChanged();
    }
}

int Settings::volumeBoostPercent() const { return m_volumeBoostPercent; }

void Settings::setVolumeBoostPercent(int percent) {
    percent = qBound(0, percent, 100);
    if (m_volumeBoostPercent != percent) {
        m_volumeBoostPercent = percent;
        saveValue(QStringLiteral("volumeBoostPercent"), percent);
        emit volumeBoostChanged();
    }
}

int Settings::sleepMode() const { return m_sleepMode; }

void Settings::setSleepMode(int mode) {
    mode = qBound(0, mode, 3);
    if (m_sleepMode != mode) {
        m_sleepMode = mode;
        saveValue(QStringLiteral("sleepMode"), mode);
        emit sleepModeChanged();
    }
}

int Settings::progressBarMode() const { return m_progressBarMode; }

void Settings::setProgressBarMode(int mode) {
    mode = qBound(0, mode, 1);
    if (m_progressBarMode != mode) {
        m_progressBarMode = mode;
        saveValue(QStringLiteral("progressBarMode"), mode);
        emit progressBarModeChanged();
    }
}

QString Settings::lastBookSession() const {
    return loadValue(QStringLiteral("lastBookSession"), QString())
        .toString();
}

void Settings::saveLastBookSession(const QString &json) {
    if (json.isEmpty()) {
        clearLastBookSession();
        return;
    }
    saveValue(QStringLiteral("lastBookSession"), json);
}

void Settings::clearLastBookSession() {
    removeValue(QStringLiteral("lastBookSession"));
}

QString Settings::homeState() const {
    return loadValue(QStringLiteral("homeState"), QString()).toString();
}

void Settings::saveHomeState(const QString &json) {
    if (json.isEmpty())
        removeValue(QStringLiteral("homeState"));
    else
        saveValue(QStringLiteral("homeState"), json);
}

bool Settings::closeToTray() const { return m_closeToTray; }

void Settings::setCloseToTray(bool enabled) {
    if (m_closeToTray != enabled) {
        m_closeToTray = enabled;
        saveValue(QStringLiteral("closeToTray"), enabled);
        emit closeToTrayChanged();
    }
}

double Settings::bookSpeed(const QString &bookId) const {
    return m_bookSpeeds.value(bookId, 1.0);
}

void Settings::setBookSpeed(const QString &bookId, double speed) {
    if (bookId.isEmpty())
        return;
    speed = qBound(0.5, speed, 3.0);
    m_bookSpeeds.insert(bookId, speed);
    QJsonObject obj;
    for (auto it = m_bookSpeeds.begin(); it != m_bookSpeeds.end(); ++it)
        obj.insert(it.key(), it.value());
    saveValue(QStringLiteral("bookSpeeds"),
        QString::fromUtf8(QJsonDocument(obj).toJson(QJsonDocument::Compact)));
}

QVariantList Settings::bookmarks(const QString &bookId) const {
    return m_bookmarks.value(bookId);
}

QString Settings::addBookmark(const QString &bookId, double time,
                              const QString &title) {
    if (bookId.isEmpty())
        return QString();
    QVariantList list = m_bookmarks.value(bookId);
    const QString id = QUuid::createUuid().toString(QUuid::WithoutBraces);
    QVariantMap m;
    m[QStringLiteral("id")] = id;
    m[QStringLiteral("time")] = qMax(0.0, time);
    m[QStringLiteral("title")] = title.isEmpty()
        ? QStringLiteral("Bookmark") : title;
    list.append(m);
    m_bookmarks.insert(bookId, list);
    QJsonObject root;
    for (auto it = m_bookmarks.begin(); it != m_bookmarks.end(); ++it) {
        QJsonArray arr;
        for (const QVariant &v : it.value()) {
            const QVariantMap bm = v.toMap();
            QJsonObject o;
            o[QStringLiteral("id")] = bm.value(QStringLiteral("id")).toString();
            o[QStringLiteral("title")] = bm.value(QStringLiteral("title")).toString();
            o[QStringLiteral("time")] = bm.value(QStringLiteral("time")).toDouble();
            arr.append(o);
        }
        root.insert(it.key(), arr);
    }
    saveValue(QStringLiteral("bookmarks"),
        QString::fromUtf8(QJsonDocument(root).toJson(QJsonDocument::Compact)));
    emit bookmarksChanged(bookId);
    return id;
}

void Settings::renameBookmark(const QString &bookId, const QString &id,
                              const QString &title) {
    QVariantList list = m_bookmarks.value(bookId);
    for (int i = 0; i < list.size(); ++i) {
        QVariantMap m = list.at(i).toMap();
        if (m.value(QStringLiteral("id")).toString() == id) {
            m[QStringLiteral("title")] = title;
            list[i] = m;
            m_bookmarks.insert(bookId, list);
            QJsonObject root;
            for (auto it = m_bookmarks.begin(); it != m_bookmarks.end(); ++it) {
                QJsonArray arr;
                for (const QVariant &v : it.value()) {
                    const QVariantMap bm = v.toMap();
                    QJsonObject o;
                    o[QStringLiteral("id")] = bm.value(QStringLiteral("id")).toString();
                    o[QStringLiteral("title")] = bm.value(QStringLiteral("title")).toString();
                    o[QStringLiteral("time")] = bm.value(QStringLiteral("time")).toDouble();
                    arr.append(o);
                }
                root.insert(it.key(), arr);
            }
            saveValue(QStringLiteral("bookmarks"),
                QString::fromUtf8(QJsonDocument(root).toJson(QJsonDocument::Compact)));
            emit bookmarksChanged(bookId);
            return;
        }
    }
}

void Settings::removeBookmark(const QString &bookId, const QString &id) {
    QVariantList list = m_bookmarks.value(bookId);
    for (int i = 0; i < list.size(); ++i) {
        if (list.at(i).toMap().value(QStringLiteral("id")).toString() == id) {
            list.removeAt(i);
            break;
        }
    }
    m_bookmarks.insert(bookId, list);
    QJsonObject root;
    for (auto it = m_bookmarks.begin(); it != m_bookmarks.end(); ++it) {
        QJsonArray arr;
        for (const QVariant &v : it.value()) {
            const QVariantMap bm = v.toMap();
            QJsonObject o;
            o[QStringLiteral("id")] = bm.value(QStringLiteral("id")).toString();
            o[QStringLiteral("title")] = bm.value(QStringLiteral("title")).toString();
            o[QStringLiteral("time")] = bm.value(QStringLiteral("time")).toDouble();
            arr.append(o);
        }
        root.insert(it.key(), arr);
    }
    saveValue(QStringLiteral("bookmarks"),
        QString::fromUtf8(QJsonDocument(root).toJson(QJsonDocument::Compact)));
    emit bookmarksChanged(bookId);
}

// ─── Device ID ────────────────────────────────────────────────────

QString Settings::deviceId() const {
    return m_deviceId;
}

// ─── Persist / reset ──────────────────────────────────────────────

int Settings::savedSyncInterval() const {
    return storedValue(QStringLiteral("syncInterval"), 60);
}

void Settings::saveSyncInterval() {
    storeValue(QStringLiteral("syncInterval"), m_syncInterval);
}

void Settings::resetSyncInterval() {
    resetStoredValue(QStringLiteral("syncInterval"), m_syncInterval, 60,
                     [this] { emit syncIntervalChanged(); });
}

int Settings::savedProgressInterval() const {
    return storedValue(QStringLiteral("progressInterval"), 30);
}

void Settings::saveProgressInterval() {
    storeValue(QStringLiteral("progressInterval"), m_progressInterval);
}

void Settings::resetProgressInterval() {
    resetStoredValue(QStringLiteral("progressInterval"),
                     m_progressInterval, 30,
                     [this] { emit progressIntervalChanged(); });
}

bool Settings::savedPlayerLocked() const {
    return storedValue(QStringLiteral("playerLocked"), false);
}

void Settings::savePlayerLocked() {
    storeValue(QStringLiteral("playerLocked"), m_playerLocked);
}

void Settings::resetPlayerLocked() {
    resetStoredValue(QStringLiteral("playerLocked"), m_playerLocked, false,
                     [this] { emit playerLockedChanged(); });
}

bool Settings::savedSleepTimerEnabled() const {
    return storedValue(QStringLiteral("sleepTimerEnabled"), false);
}

void Settings::saveSleepTimerEnabled() {
    storeValue(QStringLiteral("sleepTimerEnabled"), m_sleepTimerEnabled);
}

void Settings::resetSleepTimerEnabled() {
    resetStoredValue(QStringLiteral("sleepTimerEnabled"),
                     m_sleepTimerEnabled, false,
                     [this] { emit sleepTimerEnabledChanged(); });
}

int Settings::savedSleepTimerMinutes() const {
    return storedValue(QStringLiteral("sleepTimerMinutes"), 30);
}

void Settings::saveSleepTimerMinutes() {
    storeValue(QStringLiteral("sleepTimerMinutes"), m_sleepTimerMinutes);
}

void Settings::resetSleepTimerMinutes() {
    resetStoredValue(QStringLiteral("sleepTimerMinutes"),
                     m_sleepTimerMinutes, 30,
                     [this] { emit sleepTimerMinutesChanged(); });
}

bool Settings::savedSleepTimerTrackActivity() const {
    return storedValue(
        QStringLiteral("sleepTimerTrackActivity"), true);
}

void Settings::saveSleepTimerTrackActivity() {
    storeValue(QStringLiteral("sleepTimerTrackActivity"),
               m_sleepTimerTrackActivity);
}

void Settings::resetSleepTimerTrackActivity() {
    resetStoredValue(QStringLiteral("sleepTimerTrackActivity"),
                     m_sleepTimerTrackActivity, true,
                     [this] { emit sleepTimerTrackActivityChanged(); });
}

int Settings::savedReaderPageTheme() const {
    return storedValue(QStringLiteral("readerPageTheme"), 0);
}

void Settings::saveReaderPageTheme() {
    storeValue(QStringLiteral("readerPageTheme"), m_readerPageTheme);
}

void Settings::resetReaderPageTheme() {
    resetStoredValue(QStringLiteral("readerPageTheme"),
                     m_readerPageTheme, 0,
                     [this] { emit readerPageThemeChanged(); });
}

int Settings::savedReaderRsvpWpm() const {
    return storedValue(QStringLiteral("readerRsvpWpm"), 250);
}

void Settings::saveReaderRsvpWpm() {
    storeValue(QStringLiteral("readerRsvpWpm"), m_readerRsvpWpm);
}

void Settings::resetReaderRsvpWpm() {
    resetStoredValue(QStringLiteral("readerRsvpWpm"),
                     m_readerRsvpWpm, 250,
                     [this] { emit readerRsvpWpmChanged(); });
}

int Settings::savedAutoCacheMode() const {
    return storedValue(QStringLiteral("autoCacheMode"), AutoCacheAll);
}

void Settings::saveAutoCacheMode() {
    storeValue(QStringLiteral("autoCacheMode"), m_autoCacheMode);
}

void Settings::resetAutoCacheMode() {
    resetStoredValue(QStringLiteral("autoCacheMode"),
                     m_autoCacheMode, static_cast<int>(AutoCacheAll),
                     [this] { emit autoCacheModeChanged(); });
}

int Settings::savedAutoCleanupMode() const {
    return storedValue(
        QStringLiteral("autoCleanupMode"),
        static_cast<int>(AutoCleanupOff));
}

void Settings::saveAutoCleanupMode() {
    storeValue(QStringLiteral("autoCleanupMode"), m_autoCleanupMode);
}

void Settings::resetAutoCleanupMode() {
    resetStoredValue(QStringLiteral("autoCleanupMode"),
                     m_autoCleanupMode,
                     static_cast<int>(AutoCleanupOff),
                     [this] { emit autoCleanupModeChanged(); });
}

int Settings::savedAutoCleanupDelaySeconds() const {
    return storedValue(
        QStringLiteral("autoCleanupDelaySeconds"), 10);
}

void Settings::saveAutoCleanupDelaySeconds() {
    storeValue(QStringLiteral("autoCleanupDelaySeconds"),
               m_autoCleanupDelaySeconds);
}

void Settings::resetAutoCleanupDelaySeconds() {
    resetStoredValue(QStringLiteral("autoCleanupDelaySeconds"),
                     m_autoCleanupDelaySeconds, 10,
                     [this] { emit autoCleanupDelaySecondsChanged(); });
}

int Settings::savedAutoCleanupUnusedPeriod() const {
    return storedValue(
        QStringLiteral("autoCleanupUnusedPeriod"),
        static_cast<int>(AutoCleanupWeek));
}

void Settings::saveAutoCleanupUnusedPeriod() {
    storeValue(QStringLiteral("autoCleanupUnusedPeriod"),
               m_autoCleanupUnusedPeriod);
}

void Settings::resetAutoCleanupUnusedPeriod() {
    resetStoredValue(QStringLiteral("autoCleanupUnusedPeriod"),
                     m_autoCleanupUnusedPeriod,
                     static_cast<int>(AutoCleanupWeek),
                     [this] { emit autoCleanupUnusedPeriodChanged(); });
}

// ─── SSL pinned certificates ──────────────────────────────────────

void Settings::pinSslFingerprint(
    const QString &host, const QString &fingerprint) {
    m_sslPins[host] = fingerprint;
    saveSslPins();
}

bool Settings::isSslPinned(
    const QString &host, const QString &fingerprint) const {
    auto it = m_sslPins.find(host);
    return it != m_sslPins.end() && it.value() == fingerprint;
}

void Settings::clearSslPins() {
    m_sslPins.clear();
    m_settings->beginGroup(QStringLiteral("SslPins"));
    m_settings->remove(QString());
    m_settings->endGroup();
}

void Settings::loadSslPins() {
    m_settings->beginGroup(QStringLiteral("SslPins"));
    const QStringList keys = m_settings->childKeys();
    for (const QString &host : keys)
        m_sslPins[host] = m_settings->value(host).toString();
    m_settings->endGroup();
}

void Settings::saveSslPins() {
    m_settings->beginGroup(QStringLiteral("SslPins"));
    m_settings->remove(QString());
    for (auto it = m_sslPins.begin(); it != m_sslPins.end(); ++it)
        m_settings->setValue(it.key(), it.value());
    m_settings->endGroup();
}
