// Copyright 2026 Markov Dmitry Mikhailovich

#pragma once

#include <QObject>
#include <QString>

struct Credentials {
    QString serverUrl;
    QString username;
    QString token;
    QString refreshToken;
    bool valid = false;
};

// Stores saved account profiles in the system keychain under one JSON value:
// { "active": "<serverUrl>\n<username>", "profiles": { key: {serverUrl,
// username, token, refreshToken} } }. Old single-profile data is converted
// on read. One keychain entry keeps migration simple; profile operations
// merge with the stored map so other accounts stay intact.
class CredentialStore : public QObject {
    Q_OBJECT

 public:
    using QObject::QObject;

    void save(const QString &serverUrl,
              const QString &username,
              const QString &token,
              const QString &refreshToken = QString());
    // Loads the active profile.
    void load();
    // Loads one saved profile.
    void loadProfile(const QString &serverUrl,
                     const QString &username);
    // Removes one profile, leaving the other profiles in place.
    void removeProfile(const QString &serverUrl,
                       const QString &username);
    void clear();

 signals:
    void credentialsLoaded(const Credentials &c);
};
