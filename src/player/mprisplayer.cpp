// Copyright 2026 Markov Dmitry Mikhailovich

#include "mprisplayer.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDebug>

// ─── MprisRoot ───────────────────────────────────────────────────

MprisRoot::MprisRoot(MprisPlayer *parent)
    : QDBusAbstractAdaptor(parent)
    , m_player(parent) {
}

bool MprisRoot::CanQuit() const { return true; }
bool MprisRoot::CanRaise() const { return true; }
bool MprisRoot::HasTrackList() const { return false; }
QString MprisRoot::Identity() const {
    return QStringLiteral("Kabs");
}
QString MprisRoot::DesktopEntry() const {
    return QStringLiteral("kabs");
}
QStringList MprisRoot::SupportedUriSchemes() const { return {}; }
QStringList MprisRoot::SupportedMimeTypes() const { return {}; }

void MprisRoot::Quit() {
    emit m_player->quitRequested();
}

void MprisRoot::Raise() {
    emit m_player->raiseRequested();
}

// ─── MprisPlayerInterface ──────────────────────────────────────────

MprisPlayerInterface::MprisPlayerInterface(MprisPlayer *parent)
    : QDBusAbstractAdaptor(parent)
    , m_p(parent) {
}

QString MprisPlayerInterface::PlaybackStatus() const {
    return m_p->playbackStatus();
}
QVariantMap MprisPlayerInterface::Metadata() const {
    return m_p->metadata();
}
double MprisPlayerInterface::Volume() const { return m_volume; }
qint64 MprisPlayerInterface::Position() const {
    return m_p->positionUs();
}
double MprisPlayerInterface::MinimumRate() const { return 0.5; }
double MprisPlayerInterface::MaximumRate() const { return 3.0; }
double MprisPlayerInterface::Rate() const { return m_rate; }
bool MprisPlayerInterface::CanGoNext() const {
    return m_p->canGoNext();
}
bool MprisPlayerInterface::CanGoPrevious() const {
    return m_p->canGoPrevious();
}
bool MprisPlayerInterface::CanPlay() const { return m_p->canPlay(); }
bool MprisPlayerInterface::CanPause() const {
    return m_p->canPause();
}
bool MprisPlayerInterface::CanSeek() const { return m_p->canSeek(); }
bool MprisPlayerInterface::CanControl() const { return true; }
QString MprisPlayerInterface::LoopStatus() const {
    return m_loopStatus;
}
bool MprisPlayerInterface::Shuffle() const { return m_shuffle; }

void MprisPlayerInterface::setVolume(double vol) {
    vol = qBound(0.0, vol, 1.0);
    if (!qFuzzyCompare(m_volume, vol)) {
        m_volume = vol;
        emit volumeChanged();
        emit m_p->volumeRequested(vol);
    }
}

void MprisPlayerInterface::setRate(double rate) {
    rate = qBound(0.5, rate, 3.0);
    if (!qFuzzyCompare(m_rate, rate)) {
        m_rate = rate;
        emit rateChanged();
        emit m_p->rateRequested(rate);
    }
}

void MprisPlayerInterface::setLoopStatus(const QString &status) {
    if (m_loopStatus != status) {
        m_loopStatus = status;
        emit loopStatusChanged();
    }
}

void MprisPlayerInterface::setShuffle(bool shuffle) {
    if (m_shuffle != shuffle) {
        m_shuffle = shuffle;
        emit shuffleChanged();
    }
}

void MprisPlayerInterface::Next() {
    emit m_p->nextRequested();
}

void MprisPlayerInterface::Previous() {
    emit m_p->previousRequested();
}

void MprisPlayerInterface::Pause() {
    emit m_p->pauseRequested();
}

void MprisPlayerInterface::PlayPause() {
    emit m_p->playPauseRequested();
}

void MprisPlayerInterface::Stop() {
    emit m_p->stopRequested();
}

void MprisPlayerInterface::Play() {
    emit m_p->playRequested();
}

void MprisPlayerInterface::Seek(qint64 Offset) {
    emit m_p->seekRequested(Offset);
}

void MprisPlayerInterface::SetPosition(
    const QDBusObjectPath &TrackId, qint64 Position) {
    Q_UNUSED(TrackId)
    if (Position < 0)
        return;
    m_p->m_positionUs = Position;
    emit m_p->setPositionRequested(Position);
    emit Seeked(Position);
}

// ─── MprisPlayer ──────────────────────────────────────────────────

MprisPlayer::MprisPlayer(QObject *parent)
    : QObject(parent)
    , m_root(new MprisRoot(this))
    , m_playerIface(new MprisPlayerInterface(this)) {
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.registerService(
            QStringLiteral("org.mpris.MediaPlayer2.kabs"))) {
        qWarning() << "Failed to register MPRIS D-Bus service:"
                    << bus.lastError().message();
        return;
    }
    if (!bus.registerObject(
            QStringLiteral("/org/mpris/MediaPlayer2"),
            this, QDBusConnection::ExportAdaptors)) {
        qWarning() << "Failed to register MPRIS D-Bus object:"
                    << bus.lastError().message();
        bus.unregisterService(
            QStringLiteral("org.mpris.MediaPlayer2.kabs"));
    }
}

MprisPlayer::~MprisPlayer() {
    QDBusConnection bus = QDBusConnection::sessionBus();
    bus.unregisterObject(
        QStringLiteral("/org/mpris/MediaPlayer2"));
    bus.unregisterService(
        QStringLiteral("org.mpris.MediaPlayer2.kabs"));
}

void MprisPlayer::setPlaybackStatus(const QString &status) {
    if (m_playbackStatus != status) {
        m_playbackStatus = status;
        emit m_playerIface->playbackStatusChanged();
        emitPropertiesChanged(
            QStringLiteral("PlaybackStatus"), m_playbackStatus);
    }
}

void MprisPlayer::setTitle(const QString &title) {
    m_title = title;
    rebuildMetadata();
}

void MprisPlayer::setArtist(const QString &artist) {
    m_artist = artist;
    rebuildMetadata();
}

void MprisPlayer::setAlbum(const QString &album) {
    m_album = album;
    rebuildMetadata();
}

void MprisPlayer::setArtUrl(const QString &url) {
    m_artUrl = url;
    rebuildMetadata();
}

void MprisPlayer::setPosition(qint64 posMs) {
    m_positionUs = posMs * 1000;
}

void MprisPlayer::setDuration(qint64 durMs) {
    m_durationUs = durMs * 1000;
    rebuildMetadata();
}

void MprisPlayer::setCanPlay(bool v) {
    if (m_canPlay != v) {
        m_canPlay = v;
        emit m_playerIface->canPlayChanged();
        emitPropertiesChanged(QStringLiteral("CanPlay"), m_canPlay);
    }
}

void MprisPlayer::setCanPause(bool v) {
    if (m_canPause != v) {
        m_canPause = v;
        emit m_playerIface->canPauseChanged();
        emitPropertiesChanged(QStringLiteral("CanPause"), m_canPause);
    }
}

void MprisPlayer::setCanSeek(bool v) {
    if (m_canSeek != v) {
        m_canSeek = v;
        emit m_playerIface->canSeekChanged();
        emitPropertiesChanged(QStringLiteral("CanSeek"), m_canSeek);
    }
}

void MprisPlayer::setCanGoNext(bool v) {
    if (m_canGoNext != v) {
        m_canGoNext = v;
        emit m_playerIface->canGoNextChanged();
        emitPropertiesChanged(QStringLiteral("CanGoNext"), m_canGoNext);
    }
}

void MprisPlayer::setCanGoPrevious(bool v) {
    if (m_canGoPrevious != v) {
        m_canGoPrevious = v;
        emit m_playerIface->canGoPreviousChanged();
        emitPropertiesChanged(QStringLiteral("CanGoPrevious"),
            m_canGoPrevious);
    }
}

void MprisPlayer::syncVolume(double v) {
    if (!qFuzzyCompare(m_playerIface->m_volume, v)) {
        m_playerIface->m_volume = v;
        emit m_playerIface->volumeChanged();
        emitPropertiesChanged(QStringLiteral("Volume"), v);
    }
}

void MprisPlayer::syncRate(double v) {
    v = qBound(0.5, v, 3.0);
    if (!qFuzzyCompare(m_playerIface->m_rate, v)) {
        m_playerIface->m_rate = v;
        emit m_playerIface->rateChanged();
        emitPropertiesChanged(QStringLiteral("Rate"), v);
    }
}

void MprisPlayer::emitPropertiesChanged(
    const QString &property, const QVariant &value) {
    QVariantMap properties;
    properties[property] = value;
    QDBusMessage msg = QDBusMessage::createSignal(
        QStringLiteral("/org/mpris/MediaPlayer2"),
        QStringLiteral("org.freedesktop.DBus.Properties"),
        QStringLiteral("PropertiesChanged"));
    msg << QStringLiteral("org.mpris.MediaPlayer2.Player")
        << properties << QStringList();
    QDBusConnection::sessionBus().send(msg);
}

void MprisPlayer::rebuildMetadata() {
    m_trackCounter++;

    QVariantMap meta;
    meta[QStringLiteral("mpris:trackid")] =
        QVariant::fromValue(QDBusObjectPath(
            QStringLiteral("/org/mpris/MediaPlayer2/Track/%1")
                .arg(m_trackCounter)));
    if (m_durationUs > 0)
        meta[QStringLiteral("mpris:length")] =
            QVariant::fromValue(m_durationUs);
    meta[QStringLiteral("xesam:title")] = m_title;
    if (!m_artist.isEmpty())
        meta[QStringLiteral("xesam:artist")] = QStringList{m_artist};
    if (!m_album.isEmpty())
        meta[QStringLiteral("xesam:album")] = m_album;
    if (!m_artUrl.isEmpty())
        meta[QStringLiteral("mpris:artUrl")] = m_artUrl;

    m_metadata = meta;
    emit m_playerIface->metadataChanged();
    emitPropertiesChanged(
        QStringLiteral("Metadata"), m_metadata);
}
