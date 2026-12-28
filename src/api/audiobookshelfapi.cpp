// Copyright 2026 Markov Dmitry Mikhailovich

#include "about.h"
#include "audiobookshelfapi.h"

#include <utility>

#include <memory>

#include <QtMath>

#include <QDateTime>
#include <QDesktopServices>
#include <QCryptographicHash>
#include <QClipboard>
#include <QFile>
#include <QGuiApplication>
#include <QHostInfo>
#include <QJsonObject>
#include <QNetworkDiskCache>
#include <QRandomGenerator>
#include <QStandardPaths>
#include <QSslError>
#include <QTimer>
#include <QUrl>
#include <QUrlQuery>
#include <QUuid>
#include <QVariantList>
#include <QVariantMap>

#include "jsoncache.h"
#include "mediacache.h"
#include "credentialstore.h"
#include "settings.h"
#include "sslfingerprint.h"

static QStringList extractEbookInos(const QJsonObject &media) {
    QStringList ebookInos;
    QJsonArray ebookFilesArr = media.value(
        QStringLiteral("ebookFiles")).toArray();
    if (ebookFilesArr.isEmpty()) {
        QJsonObject ebookFileObj = media.value(
            QStringLiteral("ebookFile")).toObject();
        if (!ebookFileObj.isEmpty()) {
            QString ino = ebookFileObj.value(
                QStringLiteral("ino")).toString();
            if (!ino.isEmpty())
                ebookInos.append(ino);
        }
    } else {
        for (const QJsonValue &v : ebookFilesArr) {
            ebookInos.append(v.toObject().value(
                QStringLiteral("ino")).toString());
        }
    }
    return ebookInos;
}

AudiobookshelfApi::AudiobookshelfApi(Settings *settings, QObject *parent)
    : QObject(parent)
    , m_settings(settings)
    , m_nam(new QNetworkAccessManager(this))
    , m_cache(new JsonCache(this))
    , m_mediaCache(new MediaCache(this))
    , m_syncTimer(new QTimer(this))
    , m_offlineTimer(new QTimer(this))
    , m_cleanupTimer(new QTimer(this))
    , m_credentialStore(new CredentialStore(this)) {
    auto *diskCache = new QNetworkDiskCache(this);
    diskCache->setCacheDirectory(
        QStandardPaths::writableLocation(
            QStandardPaths::CacheLocation) + QStringLiteral("/http"));
    m_nam->setCache(diskCache);
    m_nam->setTransferTimeout(30000);
    m_serverUrl = m_settings->serverUrl();
    m_webPath = m_settings->webPath();
    restoreUserProgressCache();
    restorePendingProgressCache();
    m_syncTimer->setInterval(m_settings->syncInterval() * 1000);
    m_offlineTimer->setInterval(10000);
    connect(m_offlineTimer, &QTimer::timeout,
        this, &AudiobookshelfApi::pingServer);
    m_cleanupTimer->setInterval(60 * 60 * 1000);
    connect(m_cleanupTimer, &QTimer::timeout,
        this, &AudiobookshelfApi::runCacheMaintenance);
    m_cleanupTimer->start();
    QTimer::singleShot(0, this,
        &AudiobookshelfApi::runCacheMaintenance);
    connect(m_syncTimer, &QTimer::timeout,
        this, &AudiobookshelfApi::fetchLibraries);
    connect(m_syncTimer, &QTimer::timeout, this, [this]() {
        if (!m_currentLibraryId.isEmpty()) {
            fetchLibraryItems(m_currentLibraryId);
            fetchPlaylists();
            fetchCollections(m_currentLibraryId);
            fetchAuthors(m_currentLibraryId);
        }
    });
    connect(m_syncTimer, &QTimer::timeout,
        this, &AudiobookshelfApi::refreshUserProgress);

    connect(m_settings, &Settings::syncIntervalChanged, this, [this]() {
        m_syncTimer->setInterval(m_settings->syncInterval() * 1000);
    });
    connect(m_settings, &Settings::autoCleanupModeChanged, this,
        &AudiobookshelfApi::runCacheMaintenance);
    connect(m_settings, &Settings::autoCleanupUnusedPeriodChanged, this,
        &AudiobookshelfApi::runCacheMaintenance);

    m_mediaCache->setNetworkAccessManager(m_nam);
    m_mediaCache->setSettings(m_settings);
    m_mediaCache->addTrustedHost(QUrl(m_serverUrl).host());

    connect(m_mediaCache, &MediaCache::trackCached, this,
        [this](const QString &itemId, int trackIndex) {
            emit mediaCacheTrackCached(itemId, trackIndex);
            auto it = m_pendingEbookOpen.find(itemId);
            if (it != m_pendingEbookOpen.end()
                && it.value() == trackIndex) {
                int fileIndex = it.value();
                m_pendingEbookOpen.erase(it);
                QString localPath =
                    m_mediaCache->localUrl(itemId, fileIndex);
                emit ebookReaderReady(
                    itemId, QUrl(localPath).toLocalFile());
            }
        });
    connect(m_mediaCache, &MediaCache::itemCached, this,
        [this](const QString &itemId) {
            emit mediaCacheItemCached(itemId);
            emit offlineAvailableChanged();
        });
    connect(m_mediaCache, &MediaCache::itemCacheProgress, this,
        [this](const QString &itemId, double progress) {
            emit mediaCacheItemProgress(itemId, progress);
        });
    connect(m_mediaCache, &MediaCache::totalSizeChanged, this,
        [this]() {
            emit mediaCacheSizeChanged();
        });
    connect(m_mediaCache, &MediaCache::cacheCleared, this,
        [this]() {
            emit mediaCacheCleared();
            emit offlineAvailableChanged();
        });
    connect(m_mediaCache, &MediaCache::downloadError, this,
        [this](const QString &itemId,
               int trackIndex,
               const QString &error) {
            emit mediaCacheDownloadError(
                itemId, trackIndex, error);
            if (m_pendingEbookOpen.remove(itemId) > 0)
                emit ebookReaderError(itemId, error);
        });
    connect(m_mediaCache, &MediaCache::downloadQueueProgressChanged, this,
        [this]() {
            emit downloadQueueProgressChanged();
        });
    connect(m_mediaCache, &MediaCache::downloadSpeedChanged, this,
        [this]() {
            emit downloadSpeedChanged();
        });
    connect(m_mediaCache, &MediaCache::coverCached, this,
        [this](const QString &itemId) {
            emit mediaCacheCoverCached(itemId);
        });

    connect(this, &AudiobookshelfApi::tokenRefreshed, this, [this]() {
        m_retryingAuth = false;
        const QList<AuthRetryContext> pending = m_pendingAuthRetries;
        m_pendingAuthRetries.clear();
        for (const AuthRetryContext &pr : pending)
            makeGetRequest(pr.path, pr.onSuccess, pr.onError,
                           3, false);
    });

    if (m_mediaCache->downloadQueueActive())
        emit downloadQueueProgressChanged();
}

bool AudiobookshelfApi::isLoggedIn() const {
    return !m_token.isEmpty();
}

void AudiobookshelfApi::setServerUrl(const QString &url) {
    QString clean = url;
    while (clean.endsWith(QLatin1Char('/')))
        clean.chop(1);
    if (m_serverUrl != clean) {
        m_serverUrl = clean;
        emit serverUrlChanged();
    }
    m_mediaCache->setServerUrl(m_serverUrl);
    m_mediaCache->addTrustedHost(QUrl(m_serverUrl).host());
    m_mediaCache->resumePendingDownloads();
}

QNetworkRequest AudiobookshelfApi::makeRequest(
    const QString &path) const {
    QUrl url(m_serverUrl + path);
    QNetworkRequest req(url);
    req.setHeader(QNetworkRequest::ContentTypeHeader,
                  QStringLiteral("application/json"));
    req.setRawHeader("User-Agent",
                     ("Kabs/" + aboutVersion()).toUtf8());
    if (!m_token.isEmpty())
        req.setRawHeader("Authorization",
                         ("Bearer " + m_token).toUtf8());
    return req;
}

static bool isRetryableError(QNetworkReply::NetworkError err) {
    switch (err) {
    case QNetworkReply::ConnectionRefusedError:
    case QNetworkReply::HostNotFoundError:
    case QNetworkReply::TimeoutError:
    case QNetworkReply::OperationCanceledError:
    case QNetworkReply::SslHandshakeFailedError:
    case QNetworkReply::TemporaryNetworkFailureError:
    case QNetworkReply::UnknownNetworkError:
        return true;
    default:
        return false;
    }
}

static bool isServerUnavailable(QNetworkReply::NetworkError err,
                                int httpStatus) {
    return isRetryableError(err)
        || (httpStatus >= 500 && httpStatus < 600)
        || err == QNetworkReply::UnknownServerError;
}

static QString serverErrorMessage(QNetworkReply *reply,
                                  const QByteArray &body) {
    QString msg = reply->errorString();
    if (!body.isEmpty()) {
        QJsonDocument doc = QJsonDocument::fromJson(body);
        if (doc.isObject()) {
            const QJsonObject obj = doc.object();
            QString e = obj.value(
                QStringLiteral("error")).toString();
            if (e.isEmpty())
                e = obj.value(
                    QStringLiteral("message")).toString();
            if (!e.isEmpty())
                msg = e;
        } else if (!body.trimmed().isEmpty()) {
            msg = QString::fromUtf8(body.left(200).trimmed());
        }
    }
    return msg;
}

void AudiobookshelfApi::makeGetRequest(
    const QString &path,
    std::function<void(const QJsonDocument &)> onSuccess,
    std::function<void(const QString &)> onError,
    int retriesLeft,
    bool allowAuthRetry,
    int timeoutMs) {
    QNetworkRequest request = makeRequest(path);
    if (timeoutMs > 0)
        request.setTransferTimeout(timeoutMs);
    QNetworkReply *reply = m_nam->get(request);
    connectSslErrorHandling(reply, QString(), -1, nullptr);

    auto ctx = std::make_shared<QString>(path);
    auto succ = std::make_shared<std::function<void(const QJsonDocument &)>>(
        std::move(onSuccess));
    auto err = std::make_shared<std::function<void(const QString &)>>(
        std::move(onError));
    auto retries = std::make_shared<int>(retriesLeft);

    connect(reply, &QNetworkReply::finished, this,
        [this, reply, ctx, succ, err, retries, allowAuthRetry,
         timeoutMs]() {
        reply->deleteLater();
        int httpStatus = reply->attribute(
            QNetworkRequest::HttpStatusCodeAttribute).toInt();
        QByteArray body = reply->readAll();

        // 401 — refresh the access token once and retry every
        // request that failed while the refresh was in flight.
        if (httpStatus == 401 && allowAuthRetry
            && !m_refreshToken.isEmpty()) {
            m_pendingAuthRetries.append({
                *ctx, *succ, *err, false
            });
            if (!m_retryingAuth) {
                m_retryingAuth = true;
                refreshToken();
            }
            return;
        }

        if (reply->error() != QNetworkReply::NoError) {
            QString msg = serverErrorMessage(reply, body);

            if (httpStatus > 0)
                msg = QStringLiteral("[HTTP %1] %2")
                    .arg(httpStatus).arg(msg);

            // Retry on network errors
            if (*retries > 0 && isRetryableError(
                    reply->error())) {
                int delay = 1000 * (1 << (3 - *retries));
                (*retries)--;
                QTimer::singleShot(
                    std::chrono::milliseconds(delay),
                    [this, ctx, succ, err, retries,
                     allowAuthRetry, timeoutMs]() {
                        makeGetRequest(*ctx, *succ, *err, *retries,
                                       allowAuthRetry, timeoutMs);
                    });
                return;
            }

            m_lastErrorWasNetwork =
                isServerUnavailable(reply->error(), httpStatus);
            if (m_lastErrorWasNetwork)
                maybeEnterOfflineAfterNetworkError(true);
            if (*err) (*err)(msg);
            else emit requestError(msg);
            return;
        }

        QJsonDocument doc = QJsonDocument::fromJson(body);
        m_consecutiveNetworkErrors = 0;
        if (*succ) (*succ)(doc);
    });
}

void AudiobookshelfApi::handleReply(
    QNetworkReply *reply,
    std::function<void(const QJsonDocument &)> onSuccess,
    std::function<void(const QString &)> onError) {
    connectSslErrorHandling(reply, QString(), -1, nullptr);

    connect(reply, &QNetworkReply::finished, this,
            [this, reply, onSuccess, onError]() {
        reply->deleteLater();
        int httpStatus = reply->attribute(
            QNetworkRequest::HttpStatusCodeAttribute).toInt();

        if (reply->error() != QNetworkReply::NoError) {
            QByteArray body = reply->readAll();
            QString requestedUrl = reply->url().toString();
            QString msg = serverErrorMessage(reply, body);

            if (httpStatus > 0)
                msg = QStringLiteral(
                    "[HTTP %1] %2\n\nURL: %3")
                    .arg(httpStatus)
                    .arg(msg)
                    .arg(requestedUrl);
            m_lastErrorWasNetwork =
                isServerUnavailable(reply->error(), httpStatus);
            if (m_lastErrorWasNetwork)
                maybeEnterOfflineAfterNetworkError(false);
            if (onError)
                onError(msg);
            else
                emit requestError(msg);
            return;
        }
        QByteArray data = reply->readAll();
        QJsonDocument doc = QJsonDocument::fromJson(data);
        m_consecutiveNetworkErrors = 0;
        if (onSuccess)
            onSuccess(doc);
    });
}

QString AudiobookshelfApi::cacheKey(const QString &path) const {
    QString key = m_serverUrl;
    // Isolate cached account data when more than one profile is saved.
    if (m_settings->accounts().size() > 1 && !m_username.isEmpty())
        key += QLatin1Char('|') + m_username;
    key += path;
    int idx = key.indexOf(QLatin1Char('?'));
    if (idx >= 0)
        key = key.left(idx);
    return key;
}

void AudiobookshelfApi::connectSslErrorHandling(
    QNetworkReply *reply,
    const QString &itemId, int trackIndex,
    std::function<void()> onTrusted) {
    connect(reply, &QNetworkReply::sslErrors, this,
        [this, reply, itemId, trackIndex, onTrusted](
            const QList<QSslError> &errors) {
        QString hostname = reply->url().host();

        // Check session trust or pinned cert
        bool canAutoTrust = false;
        for (const auto &e : errors) {
            QString fp = certFingerprint(e);
            if (m_sessionTrustedHosts.contains(hostname)
                || m_settings->isSslPinned(hostname, fp)) {
                canAutoTrust = true;
                break;
            }
        }

        if (canAutoTrust) {
            reply->ignoreSslErrors();
            if (onTrusted) onTrusted();
            return;
        }

        // For MediaCache background downloads — fail silently
        if (!itemId.isEmpty()) {
            emit mediaCacheDownloadError(itemId, trackIndex,
                QStringLiteral("SSL error: untrusted certificate"));
            reply->abort();
            reply->deleteLater();
            return;
        }

        // For UI requests — ask user
        QString errorMsg;
        for (const auto &e : errors)
            errorMsg += e.errorString() + QStringLiteral("\n");

        int decisionId = m_nextDecisionId++;
        m_pendingSslDecisions[decisionId] = {
            reply, hostname, errors,
            [this, reply, onTrusted]() {
                Q_UNUSED(reply)
                if (onTrusted) onTrusted();
            }
        };
        emit sslErrorRequested(decisionId, hostname,
            errorMsg.trimmed());
    });
}

void AudiobookshelfApi::resolveSslDecision(
    int decisionId, int decision) {
    auto it = m_pendingSslDecisions.find(decisionId);
    if (it == m_pendingSslDecisions.end())
        return;

    SslPendingDecision pd = it.value();
    m_pendingSslDecisions.erase(it);

    if (decision == 0) {
        // Reject — abort the request
        pd.reply->abort();
        pd.reply->deleteLater();
        return;
    }

    // Trust this session
    m_sessionTrustedHosts.insert(pd.hostname);
    m_mediaCache->addTrustedHost(pd.hostname);

    if (decision == 2) {
        // Trust always — pin certificate
        for (const auto &e : pd.errors) {
            m_settings->pinSslFingerprint(pd.hostname, certFingerprint(e));
        }
    }

    pd.reply->ignoreSslErrors();

    // If the reply already finished with error, replay
    if (pd.reply->isFinished()
        && pd.reply->error() != QNetworkReply::NoError) {
        pd.reply->deleteLater();
        if (pd.retry) pd.retry();
    }
}

void AudiobookshelfApi::setCurrentLibraryId(
    const QString &id) {
    if (m_currentLibraryId != id) {
        m_currentLibraryId = id;
        emit currentLibraryIdChanged();
    }
}

void AudiobookshelfApi::startAutoSync() {
    if (!m_syncTimer->isActive())
        m_syncTimer->start();
}

void AudiobookshelfApi::stopAutoSync() {
    m_syncTimer->stop();
}

QVariantList AudiobookshelfApi::jsonArrayToVariantList(
    const QJsonArray &arr) const {
    QVariantList out;
    for (const QJsonValue &v : arr)
        out.append(v.toObject().toVariantMap());
    return out;
}

void AudiobookshelfApi::setUserProgress(
    const QJsonArray &arr) {
    m_userProgress.clear();
    for (const QJsonValue &v : arr) {
        QJsonObject obj = v.toObject();
        bool hasCurrentPage = obj.contains(
            QStringLiteral("currentPage"))
            && !obj.value(QStringLiteral("currentPage")).isNull();
        if (!hasCurrentPage) {
            if (obj.contains(
                    QStringLiteral("ebookProgress"))) {
                double ep = obj.value(
                    QStringLiteral("ebookProgress")).toDouble();
                if (ep > 0) {
                    int page = 0;
                    QString loc = obj.value(
                        QStringLiteral("ebookLocation")).toString();
                    if (!loc.isEmpty())
                        page = loc.toInt();
                    if (page <= 0)
                        page = qMax(1, qRound(ep * 100));
                    obj[QStringLiteral("currentPage")] = page;
                    obj[QStringLiteral("totalPages")] = 100;
                }
            } else if (obj.contains(
                           QStringLiteral("progress"))) {
                double pct = obj.value(
                    QStringLiteral("progress")).toDouble();
                if (pct > 0) {
                    int page = qMax(1, qRound(pct * 100));
                    obj[QStringLiteral("currentPage")] = page;
                    obj[QStringLiteral("totalPages")] = 100;
                }
            }
        }
        m_userProgress.append(obj.toVariantMap());
    }
    emit userProgressData(m_userProgress);
}

void AudiobookshelfApi::applyUserData(
    const QJsonObject &user) {
    QJsonObject permissions =
        user[QStringLiteral("permissions")].toObject();
    bool canDownload = true;
    if (permissions.contains(QStringLiteral("download")))
        canDownload = permissions.value(
            QStringLiteral("download")).toBool();
    else if (permissions.contains(
                 QStringLiteral("canDownload")))
        canDownload = permissions.value(
            QStringLiteral("canDownload")).toBool();
    if (m_canDownload != canDownload) {
        m_canDownload = canDownload;
        emit canDownloadChanged();
    }
}

void AudiobookshelfApi::restoreUserProgressCache() {
    QJsonDocument doc = m_cache->load(
        cacheKey(QStringLiteral("/api/me")));
    if (doc.isNull())
        return;
    setUserProgress(doc.object()[
        QStringLiteral("mediaProgress")].toArray());
}

void AudiobookshelfApi::saveUserProgressCache() {
    QJsonObject obj;
    obj[QStringLiteral("mediaProgress")] =
        QJsonArray::fromVariantList(m_userProgress);
    m_cache->save(cacheKey(QStringLiteral("/api/me")),
                  QJsonDocument(obj));
}

void AudiobookshelfApi::restorePendingProgressCache() {
    QJsonDocument doc = m_cache->load(
        cacheKey(QStringLiteral("/api/me/pending")));
    if (doc.isNull())
        return;
    const QJsonArray arr = doc.array();
    for (const QJsonValue &v : arr) {
        QVariantMap progress = v.toObject().toVariantMap();
        QString id = progress.value(
            QStringLiteral("libraryItemId")).toString();
        if (!id.isEmpty())
            m_pendingProgress.insert(id, progress);
    }
}

void AudiobookshelfApi::savePendingProgressCache() {
    QJsonArray arr;
    for (auto it = m_pendingProgress.begin();
         it != m_pendingProgress.end(); ++it) {
        arr.append(QJsonObject::fromVariantMap(it.value()));
    }
    m_cache->save(cacheKey(QStringLiteral("/api/me/pending")),
                  QJsonDocument(arr));
}

void AudiobookshelfApi::applyLocalProgress(
    const QVariantMap &progress) {
    QString id = progress.value(
        QStringLiteral("libraryItemId")).toString();
    if (id.isEmpty())
        return;

    bool found = false;
    for (int i = 0; i < m_userProgress.size(); ++i) {
        QVariantMap existing = m_userProgress[i].toMap();
        if (existing.value(
                QStringLiteral("libraryItemId")).toString() == id) {
            for (auto it = progress.begin();
                 it != progress.end(); ++it) {
                existing[it.key()] = it.value();
            }
            m_userProgress[i] = existing;
            found = true;
            break;
        }
    }
    if (!found)
        m_userProgress.append(progress);
    emit userProgressData(m_userProgress);
    saveUserProgressCache();
}

void AudiobookshelfApi::sendProgressUpdate(
    const QVariantMap &progress) {
    QString id = progress.value(
        QStringLiteral("libraryItemId")).toString();
    if (id.isEmpty() || m_serverUrl.isEmpty())
        return;

    QJsonObject body = QJsonObject::fromVariantMap(progress);
    body.remove(QStringLiteral("currentPage"));
    body.remove(QStringLiteral("totalPages"));
    body.remove(QStringLiteral("lastUpdate"));

    QString path = QStringLiteral(
        "/api/me/progress/%1").arg(id);
    QByteArray requestBody =
        QJsonDocument(body).toJson(QJsonDocument::Compact);
    QNetworkRequest req = makeRequest(path);
    req.setHeader(QNetworkRequest::ContentLengthHeader,
                  requestBody.size());
    req.setRawHeader("Content-Type",
                     "application/json; charset=utf-8");
    QNetworkReply *reply = m_nam->sendCustomRequest(
        req, "PATCH", requestBody);

    const qint64 localUpdate = progress.value(
        QStringLiteral("lastUpdate")).toLongLong();

    handleReply(reply,
        [this, id, localUpdate, progress](
            const QJsonDocument &json) {
        QVariantMap updated = progress;

        if (json.isObject()) {
            QJsonObject obj = json.object();
            QJsonObject serverProgress;
            if (obj.contains(
                    QStringLiteral("userMediaProgress")))
                serverProgress = obj.value(
                    QStringLiteral("userMediaProgress")).toObject();
            else
                serverProgress = obj;
            for (auto it = serverProgress.begin();
                 it != serverProgress.end(); ++it) {
                updated[it.key()] = it.value().toVariant();
            }
        }
        updated[QStringLiteral("lastUpdate")] = localUpdate;

        auto it = m_pendingProgress.find(id);
        if (it != m_pendingProgress.end()
            && it.value().value(
                   QStringLiteral("lastUpdate")).toLongLong()
                   == localUpdate) {
            m_pendingProgress.erase(it);
            savePendingProgressCache();
        }

        // Only apply this snapshot if it is not older than what is
        // currently shown: a newer local update or a fresher server
        // fetch may have arrived while the request was in flight.
        qint64 currentUpdate = 0;
        for (const QVariant &v : m_userProgress) {
            QVariantMap cur = v.toMap();
            if (cur.value(
                    QStringLiteral("libraryItemId")).toString() == id) {
                currentUpdate = cur.value(
                    QStringLiteral("lastUpdate")).toLongLong();
                break;
            }
        }
        if (localUpdate >= currentUpdate)
            applyLocalProgress(updated);
    },
        [](const QString &) {});
}

void AudiobookshelfApi::flushPendingProgress() {
    if (m_pendingProgress.isEmpty())
        return;

    QList<QVariantMap> toSend;
    for (auto it = m_pendingProgress.begin();
         it != m_pendingProgress.end();) {
        const QVariantMap local = it.value();
        const qint64 localUpdate = local.value(
            QStringLiteral("lastUpdate")).toLongLong();

        QVariantMap server;
        for (const QVariant &v : m_userProgress) {
            QVariantMap candidate = v.toMap();
            if (candidate.value(
                    QStringLiteral("libraryItemId")).toString()
                == it.key()) {
                server = candidate;
                break;
            }
        }
        const qint64 serverUpdate = server.value(
            QStringLiteral("lastUpdate")).toLongLong();

        // Drop local updates that are not newer than the server.
        if (!server.isEmpty() && serverUpdate >= localUpdate) {
            it = m_pendingProgress.erase(it);
            continue;
        }
        toSend.append(local);
        ++it;
    }

    savePendingProgressCache();
    for (const QVariantMap &progress : toSend)
        sendProgressUpdate(progress);
}

void AudiobookshelfApi::failPendingAuthRetries(
    const QString &message) {
    m_retryingAuth = false;
    const QList<AuthRetryContext> pending = m_pendingAuthRetries;
    m_pendingAuthRetries.clear();
    for (const AuthRetryContext &pr : pending) {
        if (pr.onError)
            pr.onError(message);
        else
            emit requestError(message);
    }
}

bool AudiobookshelfApi::emitCached(const QString &path,
    std::function<void(const QJsonDocument &)> onCached) {
    QJsonDocument doc = m_cache->load(cacheKey(path));
    if (doc.isNull())
        return false;
    onCached(doc);
    return true;
}

void AudiobookshelfApi::emitLibraries(const QJsonDocument &doc) {
    QJsonArray arr = doc.object()[
        QStringLiteral("libraries")].toArray();
    emit librariesFetched(jsonArrayToVariantList(arr));
}

void AudiobookshelfApi::emitLibraryItems(const QJsonDocument &doc) {
    QJsonArray arr = doc.object()[
        QStringLiteral("results")].toArray();
    m_currentLibraryItems = jsonArrayToVariantList(arr);
    emit libraryItemsFetched(m_currentLibraryItems);
}

void AudiobookshelfApi::emitPlaylists(const QJsonDocument &doc) {
    QJsonArray arr = doc.object().value(
        QStringLiteral("playlists")).toArray();
    emit playlistsFetched(jsonArrayToVariantList(arr));
}

void AudiobookshelfApi::emitCollections(const QJsonDocument &doc) {
    QJsonObject obj = doc.object();
    QJsonArray arr = obj.value(
        QStringLiteral("results")).toArray();
    if (arr.isEmpty())
        arr = obj.value(
            QStringLiteral("collections")).toArray();
    emit collectionsFetched(jsonArrayToVariantList(arr));
}

void AudiobookshelfApi::emitAuthors(const QJsonDocument &doc) {
    QJsonArray arr = doc.object().value(
        QStringLiteral("authors")).toArray();
    emit authorsFetched(jsonArrayToVariantList(arr));
}

void AudiobookshelfApi::emitItem(
    const QString &itemId, const QJsonDocument &doc) {
    QJsonObject root = doc.object();
    QJsonObject media = root.value(
        QStringLiteral("media")).toObject();
    QJsonArray audioFiles = media.value(
        QStringLiteral("audioFiles")).toArray();
    QStringList audioInos;
    for (const QJsonValue &v : audioFiles) {
        audioInos.append(v.toObject().value(
            QStringLiteral("ino")).toString());
    }
    if (!audioInos.isEmpty())
        m_trackInos[itemId] = audioInos;

    QStringList ebookInos = extractEbookInos(media);
    if (!ebookInos.isEmpty())
        m_ebookInos[itemId] = ebookInos;

    emit itemFetched(root.toVariantMap());
}

bool AudiobookshelfApi::emitCachedLibraries() {
    return emitCached(QStringLiteral("/api/libraries"),
        [this](const QJsonDocument &doc) { emitLibraries(doc); });
}

bool AudiobookshelfApi::emitCachedLibraryItems(
    const QString &libraryId) {
    return emitCached(
        QStringLiteral("/api/libraries/%1/items").arg(libraryId),
        [this](const QJsonDocument &doc) { emitLibraryItems(doc); });
}

bool AudiobookshelfApi::emitCachedPlaylists() {
    return emitCached(QStringLiteral("/api/playlists"),
        [this](const QJsonDocument &doc) { emitPlaylists(doc); });
}

bool AudiobookshelfApi::emitCachedCollections(
    const QString &libraryId) {
    return emitCached(
        QStringLiteral("/api/libraries/%1/collections").arg(libraryId),
        [this](const QJsonDocument &doc) { emitCollections(doc); });
}

bool AudiobookshelfApi::emitCachedItem(const QString &itemId) {
    return emitCached(QStringLiteral("/api/items/%1").arg(itemId),
        [this, itemId](const QJsonDocument &doc) {
            emitItem(itemId, doc);
        });
}

void AudiobookshelfApi::login(
    const QString &serverUrl,
    const QString &username,
    const QString &password) {
    setServerUrl(serverUrl);

    QUrl url(m_serverUrl + QStringLiteral("/login"));
    QNetworkRequest req(url);
    req.setHeader(QNetworkRequest::ContentTypeHeader,
                  QStringLiteral("application/json"));
    req.setRawHeader("Accept", "application/json");
    req.setRawHeader("x-return-tokens", "true");
    req.setAttribute(
        QNetworkRequest::RedirectPolicyAttribute,
        QNetworkRequest::NoLessSafeRedirectPolicy);

    QJsonObject body;
    body[QStringLiteral("username")] = username;
    body[QStringLiteral("password")] = password;

    QNetworkReply *reply = m_nam->post(
        req, QJsonDocument(body).toJson(
            QJsonDocument::Compact));

    handleReply(reply,
        [this, username](const QJsonDocument &doc) {
            QJsonObject obj = doc.object();
            QJsonObject user = obj[
                QStringLiteral("user")].toObject();
            m_token = user[
                QStringLiteral("accessToken")].toString();
            if (m_token.isEmpty())
                m_token = user[
                    QStringLiteral("token")].toString();
            m_refreshToken = user[
                QStringLiteral("refreshToken")].toString();
            m_username = user[
                QStringLiteral("username")].toString();
            if (m_username.isEmpty())
                m_username = username;
            applyUserData(user);
            setUserProgress(user[
                QStringLiteral("mediaProgress")].toArray());
            saveUserProgressCache();
            emit loggedInChanged();
            emit loginSuccess(m_token);
            m_mediaCache->setServerUrl(m_serverUrl);
            m_mediaCache->setToken(m_token);
            m_mediaCache->resumePendingDownloads();
        },
        [this](const QString &msg) {
            emit loginError(msg);
        });
}

void AudiobookshelfApi::pingServer() {
    QUrl url(m_serverUrl + QStringLiteral("/ping"));
    QNetworkRequest req(url);
    req.setAttribute(
        QNetworkRequest::RedirectPolicyAttribute,
        QNetworkRequest::NoLessSafeRedirectPolicy);

    QNetworkReply *reply = m_nam->get(req);
    handleReply(reply,
        [this](const QJsonDocument &doc) {
            QJsonObject obj = doc.object();
            if (obj.value(QStringLiteral("success")).toBool()) {
                if (m_offlineMode) {
                    exitOfflineMode();
                    authorize();
                }
                emit pingSuccess();
            } else {
                emit pingError(QStringLiteral(
                    "Ping returned unsuccessful"));
            }
        },
        [this](const QString &msg) {
            emit pingError(msg);
        });
}

void AudiobookshelfApi::fetchServerStatus(
    const QString &serverUrl) {
    setServerUrl(serverUrl);

    QUrl url(m_serverUrl + QStringLiteral("/status"));
    QNetworkRequest req(url);
    req.setRawHeader("Accept", "application/json");

    QNetworkReply *reply = m_nam->get(req);
    handleReply(reply,
        [this](const QJsonDocument &doc) {
            QJsonObject obj = doc.object();
            if (!obj.contains(
                    QStringLiteral("isInit"))
                || !obj.contains(
                    QStringLiteral("language"))) {
                emit serverStatusError(QStringLiteral(
                    "This does not seem to be an "
                    "Audiobookshelf server"));
                return;
            }
            QJsonObject statusData;
            statusData[
                QStringLiteral("isInit")] = obj.value(
                    QStringLiteral("isInit"));
            statusData[
                QStringLiteral("language")] = obj.value(
                    QStringLiteral("language"));
            statusData[
                QStringLiteral("serverVersion")]
                = obj.value(
                    QStringLiteral("serverVersion"));
            statusData[
                QStringLiteral("authMethods")]
                = obj.value(
                    QStringLiteral("authMethods"));

            emit serverStatusFetched(
                statusData.toVariantMap());
        },
        [this](const QString &msg) {
            emit serverStatusError(msg);
        });
}

void AudiobookshelfApi::refreshToken() {
    if (m_refreshToken.isEmpty() || m_serverUrl.isEmpty()) {
        m_token.clear();
        emit loggedInChanged();
        QString msg = QStringLiteral(
            "No refresh token available");
        failPendingAuthRetries(msg);
        emit authorizeError(msg);
        return;
    }

    QUrl url(m_serverUrl + QStringLiteral("/auth/refresh"));
    QNetworkRequest req(url);
    req.setHeader(QNetworkRequest::ContentTypeHeader,
                  QStringLiteral("application/json"));
    req.setRawHeader("x-refresh-token",
                     m_refreshToken.toUtf8());

    QNetworkReply *reply = m_nam->post(
        req, QByteArray("{}"));
    handleReply(reply,
        [this](const QJsonDocument &doc) {
            QJsonObject obj = doc.object();
            QJsonObject user = obj[
                QStringLiteral("user")].toObject();
            m_token = user[
                QStringLiteral("accessToken")].toString();
            m_refreshToken = user[
                QStringLiteral("refreshToken")].toString();
            if (!m_token.isEmpty()) {
                m_credentialStore->save(
                    m_serverUrl, m_username,
                    m_token, m_refreshToken);
                emit loggedInChanged();
                emit tokenRefreshed();
                m_mediaCache->setServerUrl(m_serverUrl);
                m_mediaCache->setToken(m_token);
                m_mediaCache->resumePendingDownloads();
            } else {
                failPendingAuthRetries(QStringLiteral(
                    "Token refresh returned no access token"));
                emit authorizeError(QStringLiteral(
                    "Token refresh returned no access token"));
            }
        },
        [this](const QString &msg) {
            if (m_lastErrorWasNetwork) {
                failPendingAuthRetries(msg);
                emit authorizeError(msg);
                return;
            }
            m_token.clear();
            m_refreshToken.clear();
            emit loggedInChanged();
            if (m_offlineMode)
                exitOfflineMode();
            failPendingAuthRetries(msg);
            emit authorizeError(msg);
        });
}

void AudiobookshelfApi::authorize() {
    authorizeInternal(3, 0);
}

void AudiobookshelfApi::authorizeStartup() {
    authorizeInternal(0, 15000);
}

void AudiobookshelfApi::authorizeInternal(
    int retriesLeft, int timeoutMs) {
    makeGetRequest(QStringLiteral("/api/me"),
        [this](const QJsonDocument &doc) {
            QJsonObject obj = doc.object();
            m_username = obj[QStringLiteral("username")]
                .toString();
            applyUserData(obj);
            setUserProgress(obj[
                QStringLiteral("mediaProgress")].toArray());
            saveUserProgressCache();
            flushPendingProgress();
            emit loggedInChanged();
            emit authorizeSuccess();
        },
        [this](const QString &msg) {
            if (m_lastErrorWasNetwork) {
                emit authorizeError(msg);
                return;
            }
            m_token.clear();
            emit loggedInChanged();
            if (m_offlineMode)
                exitOfflineMode();
            emit authorizeError(msg);
        },
        retriesLeft, true, timeoutMs);
}

void AudiobookshelfApi::persistCredentials() {
    m_credentialStore->save(
        m_serverUrl, m_username, m_token, m_refreshToken);
    if (!m_serverUrl.isEmpty())
        m_settings->setServerUrl(m_serverUrl);
    if (!m_username.isEmpty())
        m_settings->setUsername(m_username);
    m_settings->addAccount(m_serverUrl, m_username);
}

void AudiobookshelfApi::restoreCredentials() {
    if (!m_restoringCredentials) {
        m_restoringCredentials = true;
        emit restoringCredentialsChanged();
    }

    auto finishRestore = [this]() {
        if (!m_restoringCredentials)
            return;
        m_restoringCredentials = false;
        emit restoringCredentialsChanged();
    };

    // Do not keep the login form busy forever if the system
    // keychain is locked or unresponsive.
    QTimer::singleShot(5000, this, finishRestore);

    auto conn = std::make_shared<QMetaObject::Connection>();
    *conn = connect(m_credentialStore,
        &CredentialStore::credentialsLoaded, this,
        [this, conn, finishRestore](const Credentials &c) {
            disconnect(*conn);
            if (!c.valid) {
                finishRestore();
                return;
            }
            setServerUrl(c.serverUrl);
            m_username = c.username;
            m_token = c.token;
            m_refreshToken = c.refreshToken;
            if (!c.serverUrl.isEmpty()
                && m_settings->serverUrl() != c.serverUrl) {
                m_settings->setServerUrl(c.serverUrl);
            }
            if (!c.username.isEmpty()
                && m_settings->username() != c.username) {
                m_settings->setUsername(c.username);
            }
            if (!c.serverUrl.isEmpty() && !c.username.isEmpty())
                m_settings->addAccount(c.serverUrl, c.username);
            emit loggedInChanged();
            emit credentialsRestored();
            finishRestore();
            m_mediaCache->setToken(m_token);
            m_mediaCache->resumePendingDownloads();
        });
    m_credentialStore->load();
}

void AudiobookshelfApi::clearPersistedCredentials() {
    m_credentialStore->removeProfile(m_serverUrl, m_username);
    m_settings->removeAccount(m_serverUrl, m_username);
}

void AudiobookshelfApi::switchAccount(const QString &serverUrl,
                                      const QString &username) {
    if (serverUrl == m_serverUrl && username == m_username
        && !m_token.isEmpty())
        return;

    flushPendingProgress();
    closeSession();
    stopAutoSync();
    if (m_offlineMode)
        exitOfflineMode();

    if (!m_token.isEmpty()) {
        m_token.clear();
        m_refreshToken.clear();
        m_username.clear();
        m_sessionId.clear();
        m_userProgress.clear();
        m_currentLibraryItems.clear();
        m_currentLibraryId.clear();
        m_trackInos.clear();
        m_ebookInos.clear();
        m_pendingEbookOpen.clear();
        m_pendingAuthRetries.clear();
        m_retryingAuth = false;
        m_mediaCache->setToken(QString());
        emit loggedInChanged();
    }

    auto conn = std::make_shared<QMetaObject::Connection>();
    *conn = connect(m_credentialStore,
        &CredentialStore::credentialsLoaded, this,
        [this, conn, serverUrl, username](const Credentials &c) {
            disconnect(*conn);
            if (!c.valid) {
                emit authorizeError(
                    tr("No saved sign-in for %1 on %2.")
                        .arg(username, serverUrl));
                return;
            }
            setServerUrl(c.serverUrl.isEmpty()
                ? serverUrl : c.serverUrl);
            m_username = c.username.isEmpty()
                ? username : c.username;
            m_token = c.token;
            m_refreshToken = c.refreshToken;
            m_settings->setServerUrl(m_serverUrl);
            m_settings->setUsername(m_username);
            m_mediaCache->setServerUrl(m_serverUrl);
            m_mediaCache->setToken(m_token);
            emit loggedInChanged();
            emit credentialsRestored();
        });
    m_credentialStore->loadProfile(serverUrl, username);
}

void AudiobookshelfApi::prepareAccountSwitch() {
    flushPendingProgress();
    closeSession();
    stopAutoSync();
    if (m_offlineMode)
        exitOfflineMode();

    m_token.clear();
    m_refreshToken.clear();
    m_username.clear();
    m_sessionId.clear();
    m_userProgress.clear();
    m_currentLibraryItems.clear();
    m_currentLibraryId.clear();
    m_trackInos.clear();
    m_ebookInos.clear();
    m_pendingEbookOpen.clear();
    m_pendingAuthRetries.clear();
    m_retryingAuth = false;
    m_mediaCache->setToken(QString());
    emit loggedInChanged();
}

bool AudiobookshelfApi::offlineAvailable() const {
    return hasCachedItems();
}

bool AudiobookshelfApi::hasCachedItems() const {
    return !m_mediaCache->cachedItems().isEmpty();
}

void AudiobookshelfApi::enterOfflineMode() {
    if (m_offlineMode)
        return;
    m_offlineMode = true;
    stopAutoSync();
    emit offlineModeChanged();
    m_offlineTimer->start();
}

void AudiobookshelfApi::exitOfflineMode() {
    if (!m_offlineMode)
        return;
    m_offlineMode = false;
    m_offlineTimer->stop();
    m_consecutiveNetworkErrors = 0;
    emit offlineModeChanged();
}

void AudiobookshelfApi::maybeEnterOfflineAfterNetworkError(
    bool confirmed) {
    if (m_offlineMode || !isLoggedIn() || !offlineAvailable())
        return;
    if (confirmed) {
        m_consecutiveNetworkErrors = 0;
        enterOfflineMode();
        return;
    }
    if (++m_consecutiveNetworkErrors
        >= kOfflineNetworkErrorThreshold) {
        m_consecutiveNetworkErrors = 0;
        enterOfflineMode();
    }
}

void AudiobookshelfApi::completeOidcLogin(
    const QString &accessToken,
    const QString &refreshToken) {
    if (accessToken.isEmpty()) {
        emit loginError(QStringLiteral(
            "OIDC login failed: empty access token"));
        return;
    }
    m_token = accessToken;
    if (!refreshToken.isEmpty())
        m_refreshToken = refreshToken;
    m_username.clear();
    emit loggedInChanged();
    m_mediaCache->setServerUrl(m_serverUrl);
    m_mediaCache->setToken(m_token);
    m_mediaCache->resumePendingDownloads();

    makeGetRequest(QStringLiteral("/api/me"),
        [this](const QJsonDocument &doc) {
            QJsonObject obj = doc.object();
            m_username = obj[QStringLiteral("username")]
                .toString();
            applyUserData(obj);
            setUserProgress(obj[
                QStringLiteral("mediaProgress")].toArray());
            emit loggedInChanged();
            emit loginSuccess(m_token);
        },
        [this](const QString &) {
            emit loginSuccess(m_token);
        });
}

static QString base64UrlEncode(const QByteArray &data) {
    return QString::fromLatin1(data.toBase64(
        QByteArray::Base64UrlEncoding
        | QByteArray::OmitTrailingEquals));
}

void AudiobookshelfApi::startOidcLogin() {
    if (m_serverUrl.isEmpty()) {
        emit oidcLoginFailed(QStringLiteral(
            "OIDC login failed: server URL is not set"));
        return;
    }

    QByteArray verifierBytes(32, Qt::Uninitialized);
    for (int i = 0; i < verifierBytes.size(); ++i)
        verifierBytes[i] = static_cast<char>(
            QRandomGenerator::system()->bounded(256));
    m_oidcVerifier = base64UrlEncode(verifierBytes);
    m_oidcChallenge = base64UrlEncode(QCryptographicHash::hash(
        m_oidcVerifier.toUtf8(), QCryptographicHash::Sha256));
    m_oidcState = QUuid::createUuid().toString(
        QUuid::WithoutBraces);

    QUrl url(m_serverUrl + m_webPath
             + QStringLiteral("/auth/openid"));
    QUrlQuery q;
    q.addQueryItem(QStringLiteral("client_id"),
                   QStringLiteral("Audiobookshelf-App"));
    q.addQueryItem(QStringLiteral("response_type"),
                   QStringLiteral("code"));
    q.addQueryItem(QStringLiteral("redirect_uri"),
                   QStringLiteral("kabs://oauth"));
    q.addQueryItem(QStringLiteral("state"), m_oidcState);
    q.addQueryItem(QStringLiteral("code_challenge"),
                   m_oidcChallenge);
    q.addQueryItem(QStringLiteral("code_challenge_method"),
                   QStringLiteral("S256"));
    url.setQuery(q);

    const QUrl requestUrl(url);
    QNetworkRequest req(requestUrl);
    req.setRawHeader("User-Agent",
                     ("Kabs/" + aboutVersion()).toUtf8());
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute,
                     QNetworkRequest::ManualRedirectPolicy);
    QNetworkReply *reply = m_nam->get(req);
    connectSslErrorHandling(reply, QString(), -1, nullptr);
    connect(reply, &QNetworkReply::finished, this,
        [this, reply, requestUrl]() {
        reply->deleteLater();
        int status = reply->attribute(
            QNetworkRequest::HttpStatusCodeAttribute).toInt();
        if (status >= 300 && status < 400) {
            QUrl location = reply->header(
                QNetworkRequest::LocationHeader).toUrl();
            if (location.isRelative())
                location = requestUrl.resolved(location);
            if (location.isEmpty()) {
                resetOidcState();
                emit oidcLoginFailed(QStringLiteral(
                    "OIDC login failed: server returned "
                    "an empty redirect"));
                return;
            }
            m_oidcLoginActive = true;
            m_oidcAuthUrl = location.toString();
            emit oidcLoginStateChanged();
            QDesktopServices::openUrl(location);
            return;
        }
        QString msg = reply->errorString();
        if (reply->error() == QNetworkReply::NoError)
            msg = QStringLiteral("Unexpected server response "
                                 "(HTTP %1)").arg(status);
        resetOidcState();
        emit oidcLoginFailed(msg);
    });
}

void AudiobookshelfApi::cancelOidcLogin() {
    if (m_oidcState.isEmpty() && !m_oidcLoginActive)
        return;
    resetOidcState();
    emit oidcLoginStateChanged();
}

void AudiobookshelfApi::resetOidcState() {
    m_oidcLoginActive = false;
    m_oidcAuthUrl.clear();
    m_oidcState.clear();
    m_oidcVerifier.clear();
    m_oidcChallenge.clear();
}

void AudiobookshelfApi::handleOidcCallbackUrl(
    const QString &urlStr) {
    if (!m_oidcLoginActive)
        return;
    QUrl url(urlStr);
    QUrlQuery q(url.query());
    const QString state = q.queryItemValue(
        QStringLiteral("state"));
    const QString code = q.queryItemValue(
        QStringLiteral("code"));
    if (state != m_oidcState) {
        resetOidcState();
        emit oidcLoginFailed(QStringLiteral(
            "OIDC login failed: state mismatch"));
        return;
    }
    if (code.isEmpty()) {
        resetOidcState();
        emit oidcLoginFailed(QStringLiteral(
            "OIDC login failed: callback missing code"));
        return;
    }

    QUrl cb(m_serverUrl + m_webPath
            + QStringLiteral("/auth/openid/callback"));
    QUrlQuery cq;
    cq.addQueryItem(QStringLiteral("code"), code);
    cq.addQueryItem(QStringLiteral("state"), state);
    if (!m_oidcVerifier.isEmpty())
        cq.addQueryItem(QStringLiteral("code_verifier"),
                        m_oidcVerifier);
    cb.setQuery(cq);
    QNetworkRequest req(cb);
    req.setRawHeader("User-Agent",
                     ("Kabs/" + aboutVersion()).toUtf8());
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute,
                     QNetworkRequest::ManualRedirectPolicy);
    QNetworkReply *reply = m_nam->get(req);
    connectSslErrorHandling(reply, QString(), -1, nullptr);
    connect(reply, &QNetworkReply::finished, this,
        [this, reply]() {
        reply->deleteLater();
        QByteArray body = reply->readAll();
        int status = reply->attribute(
            QNetworkRequest::HttpStatusCodeAttribute).toInt();
        if (reply->error() != QNetworkReply::NoError) {
            QString msg = serverErrorMessage(reply, body);
            resetOidcState();
            emit oidcLoginFailed(msg);
            return;
        }
        QJsonDocument doc = QJsonDocument::fromJson(body);
        if (!doc.isObject()) {
            QString detail;
            if (status >= 300 && status < 400) {
                const QUrl redirect = reply->attribute(
                    QNetworkRequest::RedirectionTargetAttribute)
                                          .toUrl();
                detail = redirect.isValid()
                    ? redirect.toString()
                    : QStringLiteral("(no location)");
            } else {
                detail = QString::fromUtf8(
                    body.trimmed().left(120));
            }
            resetOidcState();
            emit oidcLoginFailed(QStringLiteral(
                "OIDC login failed: unexpected response "
                "(HTTP %1): %2").arg(status).arg(detail));
            return;
        }
        QJsonObject user = doc.object().value(
            QStringLiteral("user")).toObject();
        QString token = user.value(
            QStringLiteral("token")).toString();
        if (token.isEmpty())
            token = doc.object().value(
                QStringLiteral("token")).toString();
        if (token.isEmpty()) {
            resetOidcState();
            emit oidcLoginFailed(QStringLiteral(
                "OIDC login failed: callback returned "
                "no token"));
            return;
        }
        const QString refresh = user.value(
            QStringLiteral("refreshToken")).toString();
        resetOidcState();
        emit oidcLoginStateChanged();
        completeOidcLogin(token, refresh);
    });
}

void AudiobookshelfApi::copyToClipboard(
    const QString &text) {
    QGuiApplication::clipboard()->setText(text);
}

void AudiobookshelfApi::logout() {
    closeSession();

    if (!m_refreshToken.isEmpty() && !m_serverUrl.isEmpty()) {
        QUrl url(m_serverUrl + QStringLiteral("/logout"));
        QNetworkRequest req(url);
        req.setHeader(
            QNetworkRequest::ContentTypeHeader,
            QStringLiteral("application/json"));
        req.setRawHeader(
            "x-refresh-token",
            m_refreshToken.toUtf8());
        QNetworkReply *reply = m_nam->post(
            req, QByteArray("{}"));
        connect(reply, &QNetworkReply::finished, reply,
            &QNetworkReply::deleteLater);
    }
    m_token.clear();
    m_refreshToken.clear();
    m_username.clear();
    m_trackInos.clear();
    m_ebookInos.clear();
    m_sessionId.clear();
    m_pendingProgress.clear();
    m_pendingAuthRetries.clear();
    m_retryingAuth = false;
    if (m_canDownload) {
        m_canDownload = false;
        emit canDownloadChanged();
    }
    m_mediaCache->setToken(QString());
    m_mediaCache->clearCache();
    emit loggedInChanged();
    stopAutoSync();
    exitOfflineMode();
    m_cache->clear();
}

void AudiobookshelfApi::refreshUserProgress() {
    if (!isLoggedIn())
        return;

    auto applyProgress = [this](const QJsonDocument &doc) {
        QJsonObject obj = doc.object();
        setUserProgress(obj[
            QStringLiteral("mediaProgress")].toArray());
        saveUserProgressCache();
        flushPendingProgress();
    };

    // /api/me/progress is much lighter than the full /api/me
    // payload (available since server v2.36).
    makeGetRequest(QStringLiteral("/api/me/progress"),
        applyProgress,
        [this, applyProgress](const QString &) {
            makeGetRequest(QStringLiteral("/api/me"),
                applyProgress,
                [](const QString &) {});
        });
}

void AudiobookshelfApi::fetchLibraries() {
    makeGetRequest(QStringLiteral("/api/libraries"),
        [this](const QJsonDocument &doc) {
        m_cache->save(
            cacheKey(QStringLiteral("/api/libraries")),
            doc);
        emitLibraries(doc);
    }, [this](const QString &msg) {
        emit requestError(msg);
    });
}

void AudiobookshelfApi::fetchLibraryItems(
    const QString &libraryId) {
    // The list endpoint always returns minified objects and ignores
    // expanded/include=progress, so do not send misleading params.
    QString path = QStringLiteral(
        "/api/libraries/%1/items").arg(libraryId);
    makeGetRequest(path,
        [this, libraryId](const QJsonDocument &doc) {
        QString cachePath = QStringLiteral(
            "/api/libraries/%1/items").arg(libraryId);
        m_cache->save(cacheKey(cachePath), doc);
        emitLibraryItems(doc);
        ensureCachedCovers();
    }, [this](const QString &msg) {
        emit requestError(msg);
    });
}

void AudiobookshelfApi::fetchItem(
    const QString &itemId) {
    QString path = QStringLiteral(
        "/api/items/%1?expanded=1&include=progress").arg(itemId);
    makeGetRequest(path,
        [this, itemId](const QJsonDocument &doc) {
        QString cachePath = QStringLiteral(
            "/api/items/%1").arg(itemId);
        m_cache->save(cacheKey(cachePath), doc);
        emitItem(itemId, doc);
    }, [this](const QString &msg) {
        emit requestError(msg);
    });
}

void AudiobookshelfApi::fetchPersonalized(
    const QString &libraryId) {
    QString path = QStringLiteral(
        "/api/libraries/%1/personalized?minified=1"
        "&include=rssfeed,numEpisodesIncomplete")
        .arg(libraryId);
    makeGetRequest(path,
        [this](const QJsonDocument &doc) {
        QJsonArray arr = doc.array();
        emit personalizedFetched(
            jsonArrayToVariantList(arr));
    }, [this](const QString &msg) {
        emit requestError(msg);
    });
}

void AudiobookshelfApi::sendJsonRequest(
    const QString &method, const QString &path,
    const QJsonObject &body,
    std::function<void(const QJsonDocument &)> onSuccess,
    std::function<void(const QString &)> onError) {
    QNetworkRequest req = makeRequest(path);
    const QByteArray data = QJsonDocument(body).toJson(
        QJsonDocument::Compact);
    QNetworkReply *reply = nullptr;
    if (method == QStringLiteral("POST")) {
        reply = m_nam->post(req, data);
    } else {
        reply = m_nam->sendCustomRequest(req, method.toUtf8(), data);
    }
    handleReply(reply, std::move(onSuccess), std::move(onError));
}

void AudiobookshelfApi::refetchCollectionsForCurrent() {
    QString libraryId = m_lastCollectionLibraryId;
    if (libraryId.isEmpty())
        libraryId = m_currentLibraryId;
    if (!libraryId.isEmpty())
        fetchCollections(libraryId);
}

void AudiobookshelfApi::fetchAuthor(const QString &authorId) {
    if (authorId.isEmpty()) {
        emit authorFetchError(tr("Missing author id"));
        return;
    }
    const QString path = QStringLiteral("/api/authors/%1")
        .arg(authorId);
    makeGetRequest(path,
        [this](const QJsonDocument &doc) {
            const QVariantMap map = doc.object().toVariantMap();
            if (map.isEmpty()) {
                emit authorFetchError(tr("Author not found"));
                return;
            }
            emit authorFetched(map);
        },
        [this](const QString &msg) {
            emit authorFetchError(msg);
            emit requestError(msg);
        });
}

void AudiobookshelfApi::createCollection(const QString &libraryId,
                                         const QString &name) {
    const QString action = QStringLiteral("createCollection");
    QString lib = libraryId.isEmpty() ? m_currentLibraryId : libraryId;
    if (lib.isEmpty()) {
        const QString msg = tr("Library id is missing");
        emit requestError(msg);
        emit libraryMutationFinished(action, false, msg);
        return;
    }
    m_lastCollectionLibraryId = lib;
    QString seedId;
    if (lib == m_currentLibraryId && !m_currentLibraryItems.isEmpty())
        seedId = m_currentLibraryItems.first().toMap()
            .value(QStringLiteral("id")).toString();
    if (seedId.isEmpty()) {
        const QString msg =
            tr("Open the library before creating a collection");
        emit requestError(msg);
        emit libraryMutationFinished(action, false, msg);
        return;
    }
    QJsonObject body;
    body[QStringLiteral("libraryId")] = lib;
    body[QStringLiteral("name")] = name.trimmed();
    QJsonArray books;
    books.append(seedId);
    body[QStringLiteral("books")] = books;
    sendJsonRequest(QStringLiteral("POST"),
        QStringLiteral("/api/collections"), body,
        [this, action, lib, seedId](const QJsonDocument &doc) {
            const QString id = doc.object()
                .value(QStringLiteral("id")).toString();
            if (id.isEmpty()) {
                const QString msg = tr("Collection was not created");
                emit requestError(msg);
                emit libraryMutationFinished(action, false, msg);
                return;
            }
            // The server requires at least one book to create a
            // collection. Remove the seed book so it starts empty.
            QNetworkReply *reply = m_nam->sendCustomRequest(
                makeRequest(QStringLiteral("/api/collections/%1/book/%2")
                    .arg(id, seedId)),
                QByteArray("DELETE"), QByteArray());
            handleReply(reply,
                [this, action, lib](const QJsonDocument &) {
                    fetchCollections(lib);
                    emit libraryMutationFinished(action, true, QString());
                },
                [this, action, lib](const QString &msg) {
                    fetchCollections(lib);
                    emit requestError(msg);
                    emit libraryMutationFinished(action, false, msg);
                });
        },
        [this, action](const QString &msg) {
            emit requestError(msg);
            emit libraryMutationFinished(action, false, msg);
        });
}

void AudiobookshelfApi::renameCollection(const QString &collectionId,
                                         const QString &name) {
    const QString action = QStringLiteral("renameCollection");
    QJsonObject body;
    body[QStringLiteral("name")] = name.trimmed();
    sendJsonRequest(QStringLiteral("PATCH"),
        QStringLiteral("/api/collections/%1").arg(collectionId), body,
        [this, action](const QJsonDocument &) {
            refetchCollectionsForCurrent();
            emit libraryMutationFinished(action, true, QString());
        },
        [this, action](const QString &msg) {
            emit requestError(msg);
            emit libraryMutationFinished(action, false, msg);
        });
}

void AudiobookshelfApi::deleteCollection(const QString &collectionId) {
    const QString action = QStringLiteral("deleteCollection");
    sendJsonRequest(QStringLiteral("DELETE"),
        QStringLiteral("/api/collections/%1").arg(collectionId),
        QJsonObject(),
        [this, action](const QJsonDocument &) {
            refetchCollectionsForCurrent();
            emit libraryMutationFinished(action, true, QString());
        },
        [this, action](const QString &msg) {
            emit requestError(msg);
            emit libraryMutationFinished(action, false, msg);
        });
}

void AudiobookshelfApi::addToCollection(const QString &collectionId,
                                        const QString &bookId) {
    const QString action = QStringLiteral("addToCollection");
    QJsonObject body;
    body[QStringLiteral("id")] = bookId;
    sendJsonRequest(QStringLiteral("POST"),
        QStringLiteral("/api/collections/%1/book").arg(collectionId), body,
        [this, action](const QJsonDocument &) {
            refetchCollectionsForCurrent();
            emit libraryMutationFinished(action, true, QString());
        },
        [this, action](const QString &msg) {
            emit requestError(msg);
            emit libraryMutationFinished(action, false, msg);
        });
}

void AudiobookshelfApi::removeFromCollection(
    const QString &collectionId, const QString &bookId) {
    const QString action = QStringLiteral("removeFromCollection");
    sendJsonRequest(QStringLiteral("DELETE"),
        QStringLiteral("/api/collections/%1/book/%2")
            .arg(collectionId, bookId),
        QJsonObject(),
        [this, action](const QJsonDocument &) {
            refetchCollectionsForCurrent();
            emit libraryMutationFinished(action, true, QString());
        },
        [this, action](const QString &msg) {
            emit requestError(msg);
            emit libraryMutationFinished(action, false, msg);
        });
}

void AudiobookshelfApi::createPlaylist(const QString &libraryId,
                                       const QString &name) {
    const QString action = QStringLiteral("createPlaylist");
    QJsonObject body;
    body[QStringLiteral("libraryId")] =
        libraryId.isEmpty() ? m_currentLibraryId : libraryId;
    body[QStringLiteral("name")] = name.trimmed();
    sendJsonRequest(QStringLiteral("POST"),
        QStringLiteral("/api/playlists"), body,
        [this, action](const QJsonDocument &) {
            fetchPlaylists();
            emit libraryMutationFinished(action, true, QString());
        },
        [this, action](const QString &msg) {
            emit requestError(msg);
            emit libraryMutationFinished(action, false, msg);
        });
}

void AudiobookshelfApi::renamePlaylist(const QString &playlistId,
                                       const QString &name) {
    const QString action = QStringLiteral("renamePlaylist");
    QJsonObject body;
    body[QStringLiteral("name")] = name.trimmed();
    sendJsonRequest(QStringLiteral("PATCH"),
        QStringLiteral("/api/playlists/%1").arg(playlistId), body,
        [this, action](const QJsonDocument &) {
            fetchPlaylists();
            emit libraryMutationFinished(action, true, QString());
        },
        [this, action](const QString &msg) {
            emit requestError(msg);
            emit libraryMutationFinished(action, false, msg);
        });
}

void AudiobookshelfApi::deletePlaylist(const QString &playlistId) {
    const QString action = QStringLiteral("deletePlaylist");
    sendJsonRequest(QStringLiteral("DELETE"),
        QStringLiteral("/api/playlists/%1").arg(playlistId),
        QJsonObject(),
        [this, action](const QJsonDocument &) {
            fetchPlaylists();
            emit libraryMutationFinished(action, true, QString());
        },
        [this, action](const QString &msg) {
            emit requestError(msg);
            emit libraryMutationFinished(action, false, msg);
        });
}

void AudiobookshelfApi::addToPlaylist(const QString &playlistId,
                                      const QString &bookId) {
    const QString action = QStringLiteral("addToPlaylist");
    QJsonObject body;
    body[QStringLiteral("libraryItemId")] = bookId;
    sendJsonRequest(QStringLiteral("POST"),
        QStringLiteral("/api/playlists/%1/item").arg(playlistId), body,
        [this, action](const QJsonDocument &) {
            fetchPlaylists();
            emit libraryMutationFinished(action, true, QString());
        },
        [this, action](const QString &msg) {
            emit requestError(msg);
            emit libraryMutationFinished(action, false, msg);
        });
}

void AudiobookshelfApi::removeFromPlaylist(const QString &playlistId,
                                           int index) {
    const QString action = QStringLiteral("removeFromPlaylist");
    makeGetRequest(QStringLiteral("/api/playlists/%1").arg(playlistId),
        [this, action, playlistId, index](const QJsonDocument &doc) {
            const QJsonArray items = doc.object()
                .value(QStringLiteral("items")).toArray();
            if (index < 0 || index >= items.size()) {
                const QString msg = tr("Playlist item not found");
                emit requestError(msg);
                emit libraryMutationFinished(action, false, msg);
                return;
            }
            const QJsonObject item = items.at(index).toObject();
            QString itemId = item.value(
                QStringLiteral("libraryItemId")).toString();
            if (itemId.isEmpty())
                itemId = item.value(QStringLiteral("libraryItem"))
                    .toObject().value(QStringLiteral("id")).toString();
            const QString episodeId = item.value(
                QStringLiteral("episodeId")).toString();
            if (itemId.isEmpty()) {
                const QString msg = tr("Playlist item has no book id");
                emit requestError(msg);
                emit libraryMutationFinished(action, false, msg);
                return;
            }
            QString path = QStringLiteral("/api/playlists/%1/item/%2")
                .arg(playlistId, QString::fromLatin1(
                    QUrl::toPercentEncoding(itemId)));
            if (!episodeId.isEmpty())
                path += QLatin1Char('/') + QString::fromLatin1(
                    QUrl::toPercentEncoding(episodeId));
            sendJsonRequest(QStringLiteral("DELETE"), path, QJsonObject(),
                [this, action](const QJsonDocument &) {
                    fetchPlaylists();
                    emit libraryMutationFinished(action, true, QString());
                },
                [this, action](const QString &msg) {
                    emit requestError(msg);
                    emit libraryMutationFinished(action, false, msg);
                });
        },
        [this, action](const QString &msg) {
            emit requestError(msg);
            emit libraryMutationFinished(action, false, msg);
        });
}

void AudiobookshelfApi::movePlaylistItem(const QString &playlistId,
                                         int from, int to) {
    const QString action = QStringLiteral("movePlaylistItem");
    makeGetRequest(QStringLiteral("/api/playlists/%1").arg(playlistId),
        [this, action, playlistId, from, to](const QJsonDocument &doc) {
            const QJsonArray items = doc.object()
                .value(QStringLiteral("items")).toArray();
            if (from < 0 || from >= items.size()
                || to < 0 || to >= items.size() || from == to) {
                emit libraryMutationFinished(action, true, QString());
                return;
            }
            QJsonArray reordered;
            QJsonArray refs;
            for (const QJsonValue &v : items) {
                const QJsonObject item = v.toObject();
                QJsonObject ref;
                ref[QStringLiteral("libraryItemId")] = item.value(
                    QStringLiteral("libraryItemId")).toString();
                const QString episodeId = item.value(
                    QStringLiteral("episodeId")).toString();
                if (!episodeId.isEmpty())
                    ref[QStringLiteral("episodeId")] = episodeId;
                reordered.append(item);
                refs.append(ref);
            }
            // Move item in the object list, then rebuild refs in
            // the same order.
            QJsonArray moved;
            QList<int> order;
            for (int i = 0; i < refs.size(); ++i)
                order.append(i);
            order.move(from, to);
            QJsonArray orderedRefs;
            for (int idx : order) {
                orderedRefs.append(refs.at(idx));
                Q_UNUSED(reordered);
            }
            QJsonObject body;
            body[QStringLiteral("items")] = orderedRefs;
            sendJsonRequest(QStringLiteral("PATCH"),
                QStringLiteral("/api/playlists/%1").arg(playlistId), body,
                [this, action](const QJsonDocument &) {
                    fetchPlaylists();
                    emit libraryMutationFinished(
                        action, true, QString());
                },
                [this, action](const QString &msg) {
                    emit requestError(msg);
                    emit libraryMutationFinished(action, false, msg);
                });
        },
        [this, action](const QString &msg) {
            emit requestError(msg);
            emit libraryMutationFinished(action, false, msg);
        });
}

void AudiobookshelfApi::createPodcast(const QString &libraryId,
                                      const QString &feedUrl,
                                      const QString &title) {
    const QString action = QStringLiteral("createPodcast");
    if (libraryId.isEmpty() || feedUrl.isEmpty()) {
        const QString msg = tr("Podcast library and feed URL are required");
        emit requestError(msg);
        emit libraryMutationFinished(action, false, msg);
        return;
    }
    QJsonObject feedBody;
    feedBody[QStringLiteral("rssFeed")] = feedUrl;
    sendJsonRequest(QStringLiteral("POST"),
        QStringLiteral("/api/podcasts/feed"), feedBody,
        [this, action, libraryId, feedUrl, title](
            const QJsonDocument &feedDoc) {
            const QJsonObject podcast = feedDoc.object()
                .value(QStringLiteral("podcast")).toObject();
            const QJsonObject md = podcast.value(
                QStringLiteral("metadata")).toObject();
            QString podcastTitle = title.trimmed();
            if (podcastTitle.isEmpty())
                podcastTitle = md.value(
                    QStringLiteral("title")).toString();
            if (podcastTitle.isEmpty()) {
                const QString msg =
                    tr("Podcast feed has no title");
                emit requestError(msg);
                emit libraryMutationFinished(action, false, msg);
                return;
            }
            // Get the library folder path for the new podcast item.
            makeGetRequest(
                QStringLiteral("/api/libraries/%1").arg(libraryId),
                [this, action, libraryId, feedUrl, podcastTitle,
                 md](const QJsonDocument &libDoc) {
                    const QJsonArray folders = libDoc.object()
                        .value(QStringLiteral("folders")).toArray();
                    if (folders.isEmpty()) {
                        const QString msg =
                            tr("Podcast library has no folder");
                        emit requestError(msg);
                        emit libraryMutationFinished(action, false, msg);
                        return;
                    }
                    const QJsonObject folder =
                        folders.first().toObject();
                    const QString folderId = folder.value(
                        QStringLiteral("id")).toString();
                    QString folderPath = folder.value(
                        QStringLiteral("fullPath")).toString();
                    if (folderPath.isEmpty())
                        folderPath = folder.value(
                            QStringLiteral("path")).toString();
                    while (folderPath.endsWith(QLatin1Char('/'))
                           && folderPath.size() > 1)
                        folderPath.chop(1);

                    QString safeTitle = podcastTitle;
                    safeTitle.replace(QLatin1Char('/'), QLatin1Char('-'));
                    safeTitle.replace(QLatin1Char('\\'), QLatin1Char('-'));
                    const QString path = folderPath + QLatin1Char('/')
                        + safeTitle;

                    QJsonObject meta;
                    meta[QStringLiteral("title")] = podcastTitle;
                    if (md.contains(QStringLiteral("author")))
                        meta[QStringLiteral("author")] =
                            md.value(QStringLiteral("author"));
                    QString desc = md.value(
                        QStringLiteral("descriptionPlain")).toString();
                    if (desc.isEmpty())
                        desc = md.value(
                            QStringLiteral("description")).toString();
                    if (!desc.isEmpty())
                        meta[QStringLiteral("description")] = desc;
                    const QString releaseDate = md.value(
                        QStringLiteral("pubDate")).toString();
                    if (!releaseDate.isEmpty())
                        meta[QStringLiteral("releaseDate")] = releaseDate;
                    QJsonArray genres;
                    const QJsonValue cats = md.value(
                        QStringLiteral("categories"));
                    if (cats.isArray()) {
                        genres = cats.toArray();
                    } else if (cats.isString()) {
                        const QJsonArray split = QJsonArray::fromStringList(
                            cats.toString().split(
                                QStringLiteral(","),
                                Qt::SkipEmptyParts));
                        for (const QJsonValue &g : split) {
                            QJsonArray nested = QJsonArray::fromStringList(
                                g.toString().split(
                                    QStringLiteral(":"),
                                    Qt::SkipEmptyParts));
                            if (!nested.isEmpty())
                                genres.append(nested.first());
                        }
                    }
                    if (!genres.isEmpty())
                        meta[QStringLiteral("genres")] = genres;
                    meta[QStringLiteral("feedUrl")] = feedUrl;
                    QString imageUrl = md.value(
                        QStringLiteral("imageUrl")).toString();
                    if (imageUrl.isEmpty())
                        imageUrl = md.value(
                            QStringLiteral("image")).toString();
                    if (!imageUrl.isEmpty())
                        meta[QStringLiteral("imageUrl")] = imageUrl;
                    const QString language = md.value(
                        QStringLiteral("language")).toString();
                    if (!language.isEmpty())
                        meta[QStringLiteral("language")] = language;
                    const QJsonValue explicitVal = md.value(
                        QStringLiteral("explicit"));
                    if (explicitVal.isBool())
                        meta[QStringLiteral("explicit")] =
                            explicitVal.toBool();
                    else if (explicitVal.isString())
                        meta[QStringLiteral("explicit")] =
                            explicitVal.toString().compare(
                                QStringLiteral("true"),
                                Qt::CaseInsensitive) == 0;
                    const QString type = md.value(
                        QStringLiteral("type")).toString();
                    if (!type.isEmpty())
                        meta[QStringLiteral("type")] = type;

                    QJsonObject media;
                    media[QStringLiteral("metadata")] = meta;
                    media[QStringLiteral("autoDownloadEpisodes")] = false;

                    QJsonObject body;
                    body[QStringLiteral("libraryId")] = libraryId;
                    body[QStringLiteral("folderId")] = folderId;
                    body[QStringLiteral("path")] = path;
                    body[QStringLiteral("media")] = media;

                    sendJsonRequest(QStringLiteral("POST"),
                        QStringLiteral("/api/podcasts"), body,
                        [this, action, libraryId](
                            const QJsonDocument &createdDoc) {
                            const QString itemId = createdDoc.object()
                                .value(QStringLiteral("id")).toString();
                            emit libraryMutationFinished(
                                action, true, QString());
                            fetchLibraries();
                            if (libraryId == m_currentLibraryId)
                                fetchLibraryItems(libraryId);
                            // Ask the server to add the newest
                            // episodes from the feed.
                            if (!itemId.isEmpty()) {
                                makeGetRequest(
                                    QStringLiteral(
                                        "/api/podcasts/%1/checknew?limit=3")
                                        .arg(itemId),
                                    [this, libraryId](
                                        const QJsonDocument &) {
                                        if (libraryId
                                            == m_currentLibraryId)
                                            fetchLibraryItems(libraryId);
                                    },
                                    [](const QString &) {});
                            }
                        },
                        [this, action](const QString &msg) {
                            emit requestError(msg);
                            emit libraryMutationFinished(
                                action, false, msg);
                        });
                },
                [this, action](const QString &msg) {
                    emit requestError(msg);
                    emit libraryMutationFinished(action, false, msg);
                });
        },
        [this, action](const QString &msg) {
            emit requestError(msg);
            emit libraryMutationFinished(action, false, msg);
        });
}

void AudiobookshelfApi::fetchPlaylists() {
    makeGetRequest(QStringLiteral("/api/playlists"),
        [this](const QJsonDocument &doc) {
        m_cache->save(
            cacheKey(QStringLiteral("/api/playlists")),
            doc);
        emitPlaylists(doc);
    }, [this](const QString &msg) {
        emit requestError(msg);
    });
}

void AudiobookshelfApi::fetchCollections(
    const QString &libraryId) {
    if (!libraryId.isEmpty())
        m_lastCollectionLibraryId = libraryId;
    // Collections are always returned expanded; the old
    // minified/expanded query params had no effect.
    QString path = QStringLiteral(
        "/api/libraries/%1/collections").arg(libraryId);
    makeGetRequest(path,
        [this, libraryId](const QJsonDocument &doc) {
        QString cachePath = QStringLiteral(
            "/api/libraries/%1/collections")
            .arg(libraryId);
        m_cache->save(cacheKey(cachePath), doc);
        emitCollections(doc);
    }, [this](const QString &msg) {
        emit requestError(msg);
    });
}

void AudiobookshelfApi::fetchAuthors(
    const QString &libraryId) {
    if (libraryId.isEmpty())
        return;
    QString path = QStringLiteral(
        "/api/libraries/%1/authors").arg(libraryId);
    makeGetRequest(path,
        [this, libraryId](const QJsonDocument &doc) {
        QString cachePath = QStringLiteral(
            "/api/libraries/%1/authors")
            .arg(libraryId);
        m_cache->save(cacheKey(cachePath), doc);
        emitAuthors(doc);
    }, [this](const QString &msg) {
        emit requestError(msg);
    });
}

void AudiobookshelfApi::updateProgress(
    const QString &libraryItemId,
    double currentTime,
    double duration,
    double finished,
    int currentPage,
    int totalPages) {

    QVariantMap progress;

    if (currentPage >= 0) {
        double ebookProgress = totalPages > 0
            ? static_cast<double>(currentPage)
                / static_cast<double>(totalPages)
            : 0.0;
        progress[QStringLiteral("progress")] = ebookProgress;
        progress[QStringLiteral("ebookLocation")] =
            QString::number(currentPage);
        progress[QStringLiteral("ebookProgress")] = ebookProgress;
        progress[QStringLiteral("currentPage")] = currentPage;
        progress[QStringLiteral("totalPages")] = totalPages;
        progress[QStringLiteral("isFinished")] =
            finished >= 0 ? finished > 0 : false;
    } else {
        progress[QStringLiteral("duration")] = duration;
        progress[QStringLiteral("currentTime")] = currentTime;
        progress[QStringLiteral("isFinished")] =
            finished >= 0
                ? finished > 0
                : (duration > 0 && currentTime >= duration - 5);
    }
    progress[QStringLiteral("libraryItemId")] = libraryItemId;
    progress[QStringLiteral("lastUpdate")] =
        QDateTime::currentMSecsSinceEpoch();

    m_pendingProgress.insert(libraryItemId, progress);
    savePendingProgressCache();
    applyLocalProgress(progress);

    if (progress.value(QStringLiteral("isFinished")).toBool())
        scheduleFinishCleanup(libraryItemId);

    // Offline changes are queued and flushed after reconnecting.
    if (m_offlineMode)
        return;
    sendProgressUpdate(progress);
}

void AudiobookshelfApi::startSession(
    const QString &libraryItemId) {
    if (!isLoggedIn() || libraryItemId.isEmpty())
        return;
    if (!m_sessionId.isEmpty())
        closeSession();

    QJsonObject deviceInfo;
    deviceInfo[QStringLiteral("deviceId")] = m_settings->deviceId();
    deviceInfo[QStringLiteral("clientName")] =
        QStringLiteral("Kabs");
    deviceInfo[QStringLiteral("manufacturer")] =
        QStringLiteral("Linux");
    deviceInfo[QStringLiteral("model")] =
        QHostInfo::localHostName();
    deviceInfo[QStringLiteral("clientVersion")] =
        aboutVersion();

    QJsonObject body;
    body[QStringLiteral("deviceInfo")] = deviceInfo;
    body[QStringLiteral("mediaPlayer")] =
        QStringLiteral("QtMultimedia");
    body[QStringLiteral("forceDirectPlay")] = true;

    QString path = QStringLiteral(
        "/api/items/%1/play").arg(libraryItemId);
    QNetworkReply *reply = m_nam->post(
        makeRequest(path),
        QJsonDocument(body).toJson(
            QJsonDocument::Compact));

    m_lastSyncTimeMs = QDateTime::currentMSecsSinceEpoch();

    handleReply(reply,
        [this](const QJsonDocument &doc) {
            QJsonObject obj = doc.object();
            QJsonObject session = obj[
                QStringLiteral("playbackSession")].toObject();
            m_sessionId = session[
                QStringLiteral("id")].toString();
            if (m_sessionId.isEmpty())
                m_sessionId = obj[
                    QStringLiteral("id")].toString();
        },
        [this](const QString &) {
            m_sessionId.clear();
        });
}

void AudiobookshelfApi::syncSession(
    double currentTime, double duration) {
    if (m_sessionId.isEmpty()) return;

    qint64 now = QDateTime::currentMSecsSinceEpoch();
    double timeListened =
        (now - m_lastSyncTimeMs) / 1000.0;
    if (timeListened < 0) timeListened = 0;
    m_lastSyncTimeMs = now;

    QJsonObject body;
    body[QStringLiteral("currentTime")] = currentTime;
    body[QStringLiteral("duration")] = duration;
    body[QStringLiteral("timeListened")] = timeListened;

    QString path = QStringLiteral(
        "/api/session/%1/sync").arg(m_sessionId);
    QNetworkReply *reply = m_nam->post(
        makeRequest(path),
        QJsonDocument(body).toJson(
            QJsonDocument::Compact));

    handleReply(reply,
        [](const QJsonDocument &) {},
        [](const QString &) {});
}

void AudiobookshelfApi::closeSession() {
    if (m_sessionId.isEmpty()) return;

    QString path = QStringLiteral(
        "/api/session/%1/close").arg(m_sessionId);
    QNetworkReply *reply = m_nam->post(
        makeRequest(path), QByteArray("{}"));

    QString sid = m_sessionId;
    m_sessionId.clear();

    handleReply(reply,
        [this, sid](const QJsonDocument &) {
            if (m_sessionId == sid)
                m_sessionId.clear();
        },
        [this, sid](const QString &) {
            if (m_sessionId == sid)
                m_sessionId.clear();
        });
}

bool AudiobookshelfApi::hasActiveSession() const {
    return !m_sessionId.isEmpty();
}

QString AudiobookshelfApi::playbackUrl(
    const QString &itemId, int trackIndex) const {
    if (isTrackCached(itemId, trackIndex)) {
        QString local = localTrackUrl(itemId, trackIndex);
        if (!local.isEmpty())
            return local;
    }
    return streamUrl(itemId, trackIndex);
}

QVariantList AudiobookshelfApi::userProgress() const {
    return m_userProgress;
}

QVariantList AudiobookshelfApi::currentLibraryItems() const {
    return m_currentLibraryItems;
}

qint64 AudiobookshelfApi::mediaCacheSize() const {
    return m_mediaCache->totalSize();
}

double AudiobookshelfApi::downloadQueueProgress() const {
    return m_mediaCache->downloadQueueProgress();
}

int AudiobookshelfApi::downloadQueueTotal() const {
    return m_mediaCache->downloadQueueTotal();
}

int AudiobookshelfApi::downloadQueueCompleted() const {
    return m_mediaCache->downloadQueueCompleted();
}

bool AudiobookshelfApi::downloadQueueActive() const {
    return m_mediaCache->downloadQueueActive();
}

double AudiobookshelfApi::downloadSpeed() const {
    return m_mediaCache->downloadSpeed();
}

void AudiobookshelfApi::cacheItem(
    const QString &itemId, int trackCount) {
    m_mediaCache->setServerUrl(m_serverUrl);
    m_mediaCache->setToken(m_token);
    QStringList inos = m_trackInos.value(itemId);
    if (inos.isEmpty())
        inos = m_ebookInos.value(itemId);

    QString itemPath = QStringLiteral(
        "/api/items/%1").arg(itemId);
    bool jsonCached = emitCached(itemPath,
        [](const QJsonDocument &) {});

    if (!inos.isEmpty() && jsonCached) {
        int realCount = qMax(trackCount, inos.size());
        m_mediaCache->cacheItem(
            itemId, realCount, inos);
        return;
    }

    QString path = QStringLiteral(
        "/api/items/%1?expanded=1").arg(itemId);
    makeGetRequest(path,
        [this, itemId, itemPath](
            const QJsonDocument &doc) {
        m_cache->save(cacheKey(itemPath), doc);
        QJsonObject root = doc.object();
        QJsonObject media = root.value(
            QStringLiteral("media")).toObject();
        QJsonArray audioFiles = media.value(
            QStringLiteral("audioFiles")).toArray();
        QStringList audioInos;
        for (const QJsonValue &v : audioFiles) {
            audioInos.append(v.toObject().value(
                QStringLiteral("ino")).toString());
        }
        if (!audioInos.isEmpty())
            m_trackInos[itemId] = audioInos;

        QStringList ebookInos = extractEbookInos(media);
        if (!ebookInos.isEmpty())
            m_ebookInos[itemId] = ebookInos;

        QStringList inos2 = m_trackInos.value(itemId);
        if (inos2.isEmpty())
            inos2 = m_ebookInos.value(itemId);
        m_mediaCache->cacheItem(
            itemId, inos2.size(), inos2);
    }, [this, itemId, trackCount](
        const QString &) {
        QStringList inos = m_trackInos.value(itemId);
        if (inos.isEmpty())
            inos = m_ebookInos.value(itemId);
        m_mediaCache->cacheItem(
            itemId, trackCount, inos);
    });
}

bool AudiobookshelfApi::isTrackCached(
    const QString &itemId, int trackIndex) const {
    return m_mediaCache->isTrackCached(
        itemId, trackIndex);
}

QString AudiobookshelfApi::localTrackUrl(
    const QString &itemId, int trackIndex) const {
    return m_mediaCache->localUrl(itemId, trackIndex);
}

double AudiobookshelfApi::itemCacheProgress(
    const QString &itemId) const {
    return m_mediaCache->itemProgress(itemId);
}

void AudiobookshelfApi::removeCachedItem(
    const QString &itemId) {
    m_mediaCache->removeItem(itemId);
}

void AudiobookshelfApi::touchCachedItem(
    const QString &itemId) {
    m_mediaCache->touchItem(itemId);
}

void AudiobookshelfApi::clearMediaCache() {
    m_mediaCache->clearCache();
}

bool AudiobookshelfApi::isItemFinished(
    const QString &itemId) const {
    for (const QVariant &p : m_userProgress) {
        QVariantMap pm = p.toMap();
        if (pm.value(QStringLiteral("libraryItemId")).toString() == itemId)
            return pm.value(QStringLiteral("isFinished")).toBool();
    }
    return false;
}

void AudiobookshelfApi::scheduleFinishCleanup(
    const QString &itemId) {
    if (m_settings->autoCleanupMode()
        != Settings::AutoCleanupAfterFinish)
        return;
    if (m_pendingFinishCleanup.contains(itemId))
        return;
    if (m_mediaCache->itemProgress(itemId) <= 0.0
        && m_mediaCache->localCoverUrl(itemId).isEmpty())
        return;

    m_pendingFinishCleanup.insert(itemId);
    const int delayMs =
        m_settings->autoCleanupDelaySeconds() * 1000;
    QTimer::singleShot(delayMs, this, [this, itemId]() {
        m_pendingFinishCleanup.remove(itemId);
        if (m_settings->autoCleanupMode()
            != Settings::AutoCleanupAfterFinish)
            return;
        if (m_playerEngine
            && m_playerEngine->property(
                   "currentBookId").toString() == itemId
            && m_playerEngine->property("playing").toBool())
            return;
        if (isItemFinished(itemId))
            m_mediaCache->removeItem(itemId);
    });
}

void AudiobookshelfApi::runCacheMaintenance() {
    if (m_settings->autoCleanupMode()
        != Settings::AutoCleanupUnused)
        return;

    int days = 7;
    switch (m_settings->autoCleanupUnusedPeriod()) {
    case Settings::AutoCleanupMonth:
        days = 30;
        break;
    case Settings::AutoCleanupYear:
        days = 365;
        break;
    default:
        break;
    }

    const qint64 cutoff = QDateTime::currentMSecsSinceEpoch()
        - static_cast<qint64>(days) * 24 * 60 * 60 * 1000;
    const QStringList cached = m_mediaCache->cachedItems();
    for (const QString &itemId : cached) {
        if (m_playerEngine
            && m_playerEngine->property(
                   "currentBookId").toString() == itemId)
            continue;
        if (m_mediaCache->itemLastAccessMs(itemId) < cutoff)
            m_mediaCache->removeItem(itemId);
    }
}

void AudiobookshelfApi::clearFinishedMediaCache() {
    const QStringList cached = m_mediaCache->cachedItems();
    for (const QString &itemId : cached) {
        if (isItemFinished(itemId))
            m_mediaCache->removeItem(itemId);
    }
}

void AudiobookshelfApi::ensureCachedCovers() {
    m_mediaCache->setServerUrl(m_serverUrl);
    m_mediaCache->setToken(m_token);
    const QStringList cached = m_mediaCache->cachedItems();
    for (const QString &itemId : cached)
        m_mediaCache->cacheCover(itemId);
}

void AudiobookshelfApi::setPlayerEngine(QObject *engine) {
    if (m_playerEngine != engine) {
        m_playerEngine = engine;
        emit playerEngineChanged();
    }
}

QObject* AudiobookshelfApi::playerEngine() const {
    return m_playerEngine;
}

static QString addTokenParam(const QString &baseUrl,
                             const QString &token) {
    QUrl url(baseUrl);
    QUrlQuery q(url);
    q.addQueryItem(QStringLiteral("token"), token);
    url.setQuery(q);
    return url.toString();
}

QString AudiobookshelfApi::ebookFileUrl(
    const QString &itemId, int fileIndex) const {
    if (m_serverUrl.isEmpty() || itemId.isEmpty())
        return {};
    QStringList inos = m_ebookInos.value(itemId);
    if (fileIndex < 0 || fileIndex >= inos.size())
        return {};
    return addTokenParam(m_serverUrl + QStringLiteral(
        "/api/items/%1/file/%2").arg(itemId, inos.at(fileIndex)),
        m_token);
}

QString AudiobookshelfApi::coverUrl(
    const QString &itemId) const {
    if (itemId.isEmpty())
        return {};
    QString local = m_mediaCache->localCoverUrl(itemId);
    if (!local.isEmpty())
        return local;
    if (m_serverUrl.isEmpty())
        return {};
    return addTokenParam(m_serverUrl + QStringLiteral(
        "/api/items/%1/cover?width=600").arg(itemId),
        m_token);
}

QString AudiobookshelfApi::authorImageUrl(
    const QString &authorId) const {
    if (m_serverUrl.isEmpty() || authorId.isEmpty())
        return {};
    return addTokenParam(m_serverUrl + QStringLiteral(
        "/api/authors/%1/image?width=400").arg(authorId),
        m_token);
}

QString AudiobookshelfApi::streamUrl(
    const QString &itemId, int trackIndex) const {
    if (m_serverUrl.isEmpty() || itemId.isEmpty())
        return {};
    QStringList inos = m_trackInos.value(itemId);
    if (trackIndex < 0 || trackIndex >= inos.size())
        return {};
    return addTokenParam(m_serverUrl + QStringLiteral(
        "/api/items/%1/file/%2").arg(itemId, inos.at(trackIndex)),
        m_token);
}

void AudiobookshelfApi::prepareEbookReader(
    const QString &itemId, int fileIndex) {
    // 1. Already cached: serve the local file immediately.
    QString localPath = m_mediaCache->localUrl(itemId, fileIndex);
    if (!localPath.isEmpty()) {
        if (m_settings->autoCacheEbookEnabled()) {
            QStringList inos = m_ebookInos.value(itemId);
            if (!inos.isEmpty()
                && m_mediaCache->itemProgress(itemId) < 1.0) {
                m_mediaCache->cacheItem(
                    itemId, inos.size(), inos);
            }
        }
        emit ebookReaderReady(
            itemId, QUrl(localPath).toLocalFile());
        return;
    }

    // 2. Auto-cache enabled: cache the ebook, then open from cache.
    if (m_settings->autoCacheEbookEnabled()) {
        m_pendingEbookOpen[itemId] = fileIndex;
        m_mediaCache->setServerUrl(m_serverUrl);
        m_mediaCache->setToken(m_token);
        QStringList inos = m_ebookInos.value(itemId);
        if (inos.isEmpty()) {
            fetchEbookInos(itemId);
        } else {
            m_mediaCache->cacheItem(
                itemId, inos.size(), inos);
        }
        return;
    }

    // 3. Auto-cache disabled: stream to a temporary file (legacy).
    QString remoteUrl = ebookFileUrl(itemId, fileIndex);
    if (remoteUrl.isEmpty()) {
        emit ebookReaderError(
            itemId,
            QStringLiteral("Cannot prepare ebook reader"));
        return;
    }

    QUrl reqUrl(remoteUrl);
    QNetworkRequest req(reqUrl);
    QNetworkReply *reply = m_nam->get(req);
    reply->setProperty("itemId", itemId);

    connect(reply, &QNetworkReply::finished, this,
        [this, reply]() {
        QString itemId =
            reply->property("itemId").toString();
        reply->deleteLater();

        if (reply->error() != QNetworkReply::NoError) {
            emit ebookReaderError(
                itemId, reply->errorString());
            return;
        }

        QString contentType = reply->header(
            QNetworkRequest::ContentTypeHeader).toString();
        QString ext = QStringLiteral("epub");
        if (contentType.contains("pdf"))
            ext = QStringLiteral("pdf");
        else if (contentType.contains("fictionbook"))
            ext = QStringLiteral("fb2");
        else if (contentType.contains("comicbook"))
            ext = QStringLiteral("cbz");

        QString tmpPath = QStandardPaths::writableLocation(
            QStandardPaths::TempLocation)
            + QStringLiteral("/kabs-%1.%2")
                  .arg(itemId, ext);

        QByteArray data = reply->readAll();
        QFile file(tmpPath);
        if (!file.open(QIODevice::WriteOnly)) {
            emit ebookReaderError(
                itemId,
                QStringLiteral("Cannot write temp file"));
            return;
        }
        file.write(data);
        file.close();

        m_tmpEbookPaths[itemId] = tmpPath;
        emit ebookReaderReady(itemId, tmpPath);
    });
}

void AudiobookshelfApi::fetchEbookInos(const QString &itemId) {
    QString path = QStringLiteral(
        "/api/items/%1?expanded=1").arg(itemId);
    makeGetRequest(path,
        [this, itemId](const QJsonDocument &doc) {
            QJsonObject media = doc.object().value(
                QStringLiteral("media")).toObject();
            QStringList ebookInos = extractEbookInos(media);
            if (ebookInos.isEmpty()) {
                if (m_pendingEbookOpen.remove(itemId) > 0)
                    emit ebookReaderError(
                        itemId, QStringLiteral(
                            "No ebook files found"));
                return;
            }
            m_ebookInos[itemId] = ebookInos;
            if (!m_pendingEbookOpen.contains(itemId))
                return;
            m_mediaCache->cacheItem(
                itemId, ebookInos.size(), ebookInos);
        },
        [this, itemId](const QString &error) {
            if (m_pendingEbookOpen.remove(itemId) > 0)
                emit ebookReaderError(itemId, error);
        });
}

void AudiobookshelfApi::unregisterEbookForReading(
    const QString &itemId) {
    m_pendingEbookOpen.remove(itemId);
    QString tmpPath = m_tmpEbookPaths.take(itemId);
    if (!tmpPath.isEmpty())
        QFile::remove(tmpPath);
}

QString AudiobookshelfApi::fileIno(
    const QString &itemId, int fileIndex) const {
    QStringList inos = m_trackInos.value(itemId);
    if (inos.isEmpty())
        inos = m_ebookInos.value(itemId);
    if (fileIndex < 0 || fileIndex >= inos.size())
        return {};
    return inos.at(fileIndex);
}

void AudiobookshelfApi::exportItemFile(
    const QString &itemId, int fileIndex,
    const QString &destPath) {
    auto fail = [this, itemId, fileIndex,
                 destPath](const QString &error) {
        emit itemFileExported(
            itemId, fileIndex, destPath, false, error);
    };

    if (itemId.isEmpty() || destPath.isEmpty()) {
        fail(QStringLiteral("Invalid export arguments"));
        return;
    }

    // destPath arrives as a file URL from QML (e.g. file:///home/...).
    QString localDest = QUrl(destPath).toLocalFile();
    if (localDest.isEmpty()) {
        fail(QStringLiteral("Invalid destination path"));
        return;
    }

    // If the destination already exists, replace it (the FileDialog
    // confirms overwrites before we get here).
    if (QFile::exists(localDest))
        QFile::remove(localDest);

    // 1. Serve from cache immediately, without network.
    QString localPath = m_mediaCache->localUrl(itemId, fileIndex);
    if (!localPath.isEmpty()) {
        QString src = QUrl(localPath).toLocalFile();
        if (QFile::copy(src, localDest)) {
            emit itemFileExported(
                itemId, fileIndex, destPath, true, QString());
        } else {
            fail(QStringLiteral("Cannot copy cached file"));
        }
        return;
    }

    // 2. Not cached — stream from the server to the destination.
    if (m_serverUrl.isEmpty() || m_token.isEmpty()) {
        fail(QStringLiteral(
            "File is not cached and server is unavailable"));
        return;
    }

    QString ino = fileIno(itemId, fileIndex);
    if (ino.isEmpty()) {
        fail(QStringLiteral("Unknown file"));
        return;
    }

    QString urlStr = m_serverUrl + QStringLiteral(
        "/api/items/%1/file/%2/download")
        .arg(itemId, ino);

    QUrl reqUrl(urlStr);
    QNetworkRequest req(reqUrl);
    req.setRawHeader("User-Agent",
        ("Kabs/" + aboutVersion()).toUtf8());
    req.setRawHeader("Authorization",
        ("Bearer " + m_token).toUtf8());

    QNetworkReply *reply = m_nam->get(req);

    connectSslErrorHandling(reply, QString(), -1, nullptr);

    connect(reply, &QNetworkReply::downloadProgress, this,
        [this, reply, itemId, fileIndex](
            qint64 received, qint64 total) {
            Q_UNUSED(reply)
            emit itemFileExportProgress(
                itemId, fileIndex, received, total);
        });

    auto *file = new QFile(localDest, this);
    if (!file->open(QIODevice::WriteOnly)) {
        fail(QStringLiteral(
            "Cannot open destination file for writing: %1")
            .arg(localDest));
        delete file;
        reply->abort();
        reply->deleteLater();
        return;
    }

    connect(reply, &QNetworkReply::readyRead, this,
        [this, reply, file]() {
            if (file && reply->bytesAvailable() > 0)
                file->write(reply->readAll());
        });

    connect(reply, &QNetworkReply::finished, this,
        [this, reply, file, itemId, fileIndex, destPath]() {
            bool success = reply->error()
                == QNetworkReply::NoError;

            if (!success) {
                file->close();
                file->remove();
                QString err = reply->errorString();
                emit itemFileExported(
                    itemId, fileIndex, destPath, false, err);
            } else {
                file->flush();
                file->close();
                emit itemFileExported(
                    itemId, fileIndex, destPath, true, QString());
            }

            reply->deleteLater();
            file->deleteLater();
        });
}


