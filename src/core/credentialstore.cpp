// Copyright 2026 Markov Dmitry Mikhailovich

#include "credentialstore.h"

#include <qt6keychain/keychain.h>

#include <QEventLoop>
#include <QJsonDocument>
#include <QJsonObject>

static const char *SERVICE = "kabs";
static const char *KEY_DATA = "credentials";

static QString profileKey(const QString &serverUrl,
                          const QString &username) {
    return serverUrl + QLatin1Char('\n') + username;
}

static Credentials credentialsFromObject(const QJsonObject &obj) {
    Credentials c;
    c.serverUrl = obj[QStringLiteral("serverUrl")].toString();
    c.username = obj[QStringLiteral("username")].toString();
    c.token = obj[QStringLiteral("token")].toString();
    c.refreshToken = obj[QStringLiteral("refreshToken")].toString();
    c.valid = !c.token.isEmpty() && !c.serverUrl.isEmpty();
    return c;
}

// Returns the store with { "active": key, "profiles": { key: {...} } }.
// Old single-profile data is migrated on read.
static QJsonObject readStore() {
    auto *job = new QKeychain::ReadPasswordJob(
        QString::fromLatin1(SERVICE));
    job->setKey(QString::fromLatin1(KEY_DATA));

    QEventLoop loop;
    QObject::connect(job, &QKeychain::Job::finished,
        &loop, &QEventLoop::quit);
    job->start();
    loop.exec();

    QJsonObject store;
    if (job->error()) {
        if (job->error() != QKeychain::EntryNotFound)
            qWarning("QtKeychain: load failed: %s",
                qPrintable(job->errorString()));
        job->deleteLater();
        return store;
    }

    const QJsonDocument doc = QJsonDocument::fromJson(
        job->textData().toUtf8());
    job->deleteLater();
    if (!doc.isObject()) {
        qWarning("QtKeychain: stored data is not valid JSON");
        return store;
    }

    const QJsonObject obj = doc.object();
    if (obj.contains(QStringLiteral("profiles"))
        && obj[QStringLiteral("profiles")].isObject()) {
        return obj;
    }

    // Old format: one profile at the top level.
    const Credentials c = credentialsFromObject(obj);
    if (!c.serverUrl.isEmpty() && !c.username.isEmpty()) {
        const QString key = profileKey(c.serverUrl, c.username);
        QJsonObject profile;
        profile[QStringLiteral("serverUrl")] = c.serverUrl;
        profile[QStringLiteral("username")] = c.username;
        profile[QStringLiteral("token")] = c.token;
        profile[QStringLiteral("refreshToken")] = c.refreshToken;
        QJsonObject profiles;
        profiles[key] = profile;
        store[QStringLiteral("active")] = key;
        store[QStringLiteral("profiles")] = profiles;
    }
    return store;
}

static void writeStore(const QJsonObject &store) {
    const QByteArray data = QJsonDocument(store).toJson(
        QJsonDocument::Compact);

    auto *job = new QKeychain::WritePasswordJob(
        QString::fromLatin1(SERVICE));
    job->setKey(QString::fromLatin1(KEY_DATA));
    job->setTextData(QString::fromUtf8(data));

    QEventLoop loop;
    QObject::connect(job, &QKeychain::Job::finished,
        &loop, &QEventLoop::quit);
    job->start();
    loop.exec();

    if (job->error() != QKeychain::NoError)
        qWarning("QtKeychain: save failed: %s",
            qPrintable(job->errorString()));
    job->deleteLater();
}

static void deleteStore() {
    auto *job = new QKeychain::DeletePasswordJob(
        QString::fromLatin1(SERVICE));
    job->setKey(QString::fromLatin1(KEY_DATA));

    QEventLoop loop;
    QObject::connect(job, &QKeychain::Job::finished,
        &loop, &QEventLoop::quit);
    job->start();
    loop.exec();

    if (job->error() != QKeychain::NoError
        && job->error() != QKeychain::EntryNotFound)
        qWarning("QtKeychain: clear failed: %s",
            qPrintable(job->errorString()));
    job->deleteLater();
}

void CredentialStore::save(const QString &serverUrl,
                  const QString &username,
                  const QString &token,
                  const QString &refreshToken) {
    QJsonObject store = readStore();
    QJsonObject profiles =
        store[QStringLiteral("profiles")].toObject();
    const QString key = profileKey(serverUrl, username);
    QJsonObject profile;
    profile[QStringLiteral("serverUrl")] = serverUrl;
    profile[QStringLiteral("username")] = username;
    profile[QStringLiteral("token")] = token;
    profile[QStringLiteral("refreshToken")] = refreshToken;
    profiles[key] = profile;
    store[QStringLiteral("profiles")] = profiles;
    store[QStringLiteral("active")] = key;
    writeStore(store);
}

void CredentialStore::load() {
    Credentials c;
    const QJsonObject store = readStore();
    const QJsonObject profiles =
        store[QStringLiteral("profiles")].toObject();
    QString key = store[QStringLiteral("active")].toString();
    if (!profiles.contains(key) && !profiles.isEmpty())
        key = profiles.keys().first();
    if (profiles.contains(key))
        c = credentialsFromObject(
            profiles.value(key).toObject());
    emit credentialsLoaded(c);
}

void CredentialStore::loadProfile(const QString &serverUrl,
                                  const QString &username) {
    Credentials c;
    const QJsonObject store = readStore();
    const QJsonObject profiles =
        store[QStringLiteral("profiles")].toObject();
    const QString key = profileKey(serverUrl, username);
    if (profiles.contains(key)) {
        c = credentialsFromObject(
            profiles.value(key).toObject());
        // Make this the active profile for the next start.
        if (store[QStringLiteral("active")].toString() != key) {
            QJsonObject updated = store;
            updated[QStringLiteral("active")] = key;
            writeStore(updated);
        }
    }
    emit credentialsLoaded(c);
}

void CredentialStore::removeProfile(const QString &serverUrl,
                                    const QString &username) {
    QJsonObject store = readStore();
    QJsonObject profiles =
        store[QStringLiteral("profiles")].toObject();
    const QString key = profileKey(serverUrl, username);
    if (!profiles.contains(key))
        return;
    profiles.remove(key);
    if (profiles.isEmpty()) {
        deleteStore();
        return;
    }
    store[QStringLiteral("profiles")] = profiles;
    if (store[QStringLiteral("active")].toString() == key)
        store[QStringLiteral("active")] = profiles.keys().first();
    writeStore(store);
}

void CredentialStore::clear() {
    deleteStore();
}
