import QtQuick
import QtMultimedia

Item {
    id: root

    property alias source: player.source
    property alias playing: player.playing
    property alias position: player.position
    property alias duration: player.duration
    property alias seekable: player.seekable

    property string currentTitle: ""
    property string currentTrackName: ""
    property string currentAuthor: ""
    property string currentArtUrl: ""
    property string currentBookId: ""
    property int currentTrackIndex: 0
    property double bookDuration: 0
    property double bookPosition: 0
    property var trackDurations: []
    property var trackTitles: []

    property double playbackRate: 1.0
    property real volumeLevel: 1.0
    property var chapterStarts: []
    property var queueBooks: []
    property int queueIndex: 0
    property string _queuePendingBookId: ""
    property double _queuePendingStartAt: 0
    property int _sleepChapterIndex: -2
    property bool _sleepChapterHandled: false

    property bool sleepTimerEnabled: AppSettings.sleepTimerEnabled
    property int sleepTimerMinutes: AppSettings.sleepTimerMinutes
    property bool sleepTimerTrackActivity: AppSettings.sleepTimerTrackActivity
    property double sleepTimerRemaining: 0
    property bool _pausedByIdle: false

    property double _pendingSwitchPos: -1
    property int _pendingSwitchTrack: -1
    property bool _pendingSwitchResume: false
    property int _pendingSwitchAttempts: 0
    property double _seekAfterLoadMs: -1
    property bool _seekAfterLoadResume: false
    property int _seekAfterLoadAttempts: 0
    property string _restorePendingBookId: ""
    property bool _restoreAttempted: false
    property bool _restoringLastBook: false

    Component.onCompleted: {
        IdleDetector.trackActivity = sleepTimerTrackActivity
        _applyVolume()
    }


    function _updateIdleDetector() {
        if (player.playing && sleepTimerEnabled && sleepTimerMinutes > 0) {
            IdleDetector.setTimeout(sleepTimerMinutes * 60 * 1000)
        } else {
            IdleDetector.clearTimeout()
        }
    }

    function getIdleMs() {
        var ms = IdleDetector.systemIdleTimeMs
        return ms >= 0 ? ms : 0
    }

    function resetActivityTimer() {
        _pausedByIdle = false
        pauseStopTimer.stop()
        if (IdleDetector.trackActivity)
            IdleDetector.resetIdleTimer()
    }

    function play() {
        if (currentBookId && !Api.hasActiveSession())
            Api.startSession(currentBookId)
        resetActivityTimer()
        saveLastBook()
        player.play()
    }
    function pause() {
        _updateBookPosition()
        syncProgress()
        Api.syncSession(bookPosition / 1000, bookDuration / 1000)
        player.pause()
        saveLastBook()
    }
    function stopPlayback() {
        if (currentBookId && bookDuration > 0) {
            Api.updateProgress(currentBookId, bookPosition / 1000, bookDuration / 1000, -1)
            Api.syncSession(bookPosition / 1000, bookDuration / 1000)
        }
        Api.closeSession()
        _cancelPendingSwitch()
        AppSettings.clearLastBookSession()
        _restorePendingBookId = ""
        _restoringLastBook = false
        player.stop()
        player.source = ""
        currentBookId = ""
        currentTitle = ""
        currentTrackName = ""
        currentAuthor = ""
        currentArtUrl = ""
        currentTrackIndex = 0
        bookDuration = 0
        bookPosition = 0
        trackDurations = []
        trackTitles = []
        chapterStarts = []
        queueBooks = []
        queueIndex = 0
        _queuePendingBookId = ""
        _queuePendingStartAt = 0
        _sleepChapterIndex = -2
        _sleepChapterHandled = false
        if (Qt.platform.os !== "android") {
            Mpris.setPlaybackStatus("Stopped")
            Mpris.setTitle("")
            Mpris.setAlbum("")
            Mpris.setArtist("")
            Mpris.setDuration(0)
            Mpris.setPosition(0)
            Mpris.setCanGoNext(false)
            Mpris.setCanGoPrevious(false)
            Tray.setNowPlaying("", "", false)
        }
    }
    function seek(pos) {
        resetActivityTimer()
        _sleepChapterIndex = -2
        _sleepChapterHandled = false
        player.position = pos
        bookPosition = _clampBookPosition(_trackStartMs() + pos)
        if (Qt.platform.os !== "android")
            Mpris.setPosition(bookPosition)
        saveLastBook()
    }

    // Milliseconds at the start of the current audio track.
    function _trackStartMs() {
        var cum = 0
        for (var i = 0; i < currentTrackIndex && i < trackDurations.length; ++i)
            cum += (trackDurations[i] || 0)
        return cum
    }

    function _clampBookPosition(pos) {
        if (bookDuration > 0)
            pos = Math.min(bookDuration, pos)
        return Math.max(0, pos)
    }

    // Recompute the whole-book position (milliseconds) from the current
    // track's position plus the durations of all earlier tracks. Called on
    // seeks, pause, track changes, and while playback updates position.
    function _updateBookPosition() {
        if (!currentBookId)
            return
        bookPosition = _clampBookPosition(_trackStartMs() + (player.position || 0))
    }

    // ── Last loaded book session ─────────────────────────────────
    // Save enough state to show the book in the player - paused at the
    // same place - after the app starts again. Cleared when playback stops
    // or the user logs out.
    function saveLastBook() {
        if (!currentBookId) {
            AppSettings.clearLastBookSession()
            return
        }
        if (player.playing && _seekAfterLoadMs < 0 && _pendingSwitchPos < 0
                && !_restoringLastBook)
            _updateBookPosition()
        var data = {
            serverUrl: Api.serverUrl || "",
            username: Api.username || "",
            bookId: currentBookId,
            title: currentTitle,
            author: currentAuthor,
            trackIndex: currentTrackIndex,
            bookPosition: bookPosition,
            bookDuration: bookDuration,
            trackDurations: trackDurations,
            trackTitles: trackTitles,
            chapterStarts: chapterStarts
        }
        AppSettings.saveLastBookSession(JSON.stringify(data))
    }

    // Apply the media source for a restored book and seek to its saved
    // position without starting playback.
    function _applyRestoredSource(source) {
        if (!source || !currentBookId)
            return
        _restorePendingBookId = ""
        var offset = _clampBookPosition(bookPosition - _trackStartMs())
        if (currentTrackIndex < trackDurations.length
                && trackDurations[currentTrackIndex] > 0) {
            var trackDur = trackDurations[currentTrackIndex]
            offset = Math.min(offset, trackDur)
        }
        _restoringLastBook = true
        player.source = source
        _seekAfterLoadMs = offset
        _seekAfterLoadResume = false
        _seekAfterLoadAttempts = 0
        seekAfterLoadTimer.start()
        updateMprisMetadata()
    }

    // Refresh metadata from the server item while restoring a session.
    function _restoreItemInfo(item) {
        if (!item)
            return
        var media = item.media || {}
        var metadata = media.metadata || {}
        if (metadata.title)
            currentTitle = metadata.title
        if (metadata.authorName)
            currentAuthor = metadata.authorName
        var tracks = media.audioFiles || []
        if (tracks.length > 0) {
            var durs = []
            var names = []
            for (var i = 0; i < tracks.length; ++i) {
                var t = tracks[i] || {}
                var tm = t.metadata || {}
                durs.push((t.duration || 0) * 1000)
                names.push(tm.filename || ("Track " + (i + 1)))
            }
            var idx = Math.max(0, Math.min(currentTrackIndex, durs.length - 1))
            setBookInfo(currentTitle, idx, durs, names)
        }
        var chapters = media.chapters || []
        if (chapters.length > 0) {
            var starts = []
            for (var c = 0; c < chapters.length; ++c) {
                if (typeof chapters[c].start === "number")
                    starts.push(chapters[c].start)
            }
            if (starts.length > 0)
                setChapters(starts)
        }
        if (Qt.platform.os !== "android") {
            Mpris.setTitle(currentTitle)
            Mpris.setAlbum(currentTitle)
            Mpris.setArtist(currentAuthor)
            Mpris.setArtUrl(currentArtUrl)
            Mpris.setDuration(bookDuration)
        }
    }

    // Called after startup sign-in. Loads the saved book in the player,
    // paused at the latest server position when online, otherwise at its
    // locally saved position, without starting playback.
    function restoreLastBook() {
        if (_restoreAttempted || currentBookId !== ""
                || (!Api.loggedIn && !Api.offlineMode))
            return
        _restoreAttempted = true
        var raw = AppSettings.lastBookSession()
        if (!raw)
            return
        var s = null
        try { s = JSON.parse(raw) } catch (e) { s = null }
        if (!s || !s.bookId) {
            AppSettings.clearLastBookSession()
            return
        }
        // Do not restore a book from a different account.
        if ((s.serverUrl && Api.serverUrl && s.serverUrl !== Api.serverUrl)
                || (s.username && Api.username
                    && s.username !== Api.username)) {
            AppSettings.clearLastBookSession()
            return
        }
        _cancelPendingSwitch()
        currentBookId = String(s.bookId)
        currentTitle = s.title || ""
        currentAuthor = s.author || ""
        currentArtUrl = Api.coverUrl(currentBookId)
        var idx = Math.max(0, s.trackIndex || 0)
        var durs = s.trackDurations || []
        var titles = s.trackTitles || []
        var targetPos = s.bookPosition || 0
        // Prefer the server's progress so the position follows other
        // devices. Offline mode keeps using the locally saved position.
        if (Api.loggedIn && !Api.offlineMode) {
            var progressList = Api.userProgress()
            for (var p = 0; p < progressList.length; ++p) {
                var entry = progressList[p]
                if (entry && entry.libraryItemId === currentBookId
                        && typeof entry.currentTime === "number"
                        && isFinite(entry.currentTime)) {
                    targetPos = entry.currentTime * 1000
                    break
                }
            }
        }
        // The server position can be on a different track than the last
        // local session.
        if (durs.length > 0) {
            var startTrack = 0
            var cum = 0
            for (var t = 0; t < durs.length; ++t) {
                var td = durs[t] || 0
                if (targetPos < cum + td || t === durs.length - 1) {
                    startTrack = t
                    break
                }
                cum += td
            }
            idx = startTrack
        } else if (idx >= durs.length) {
            idx = 0
        }
        setBookInfo(currentTitle, idx, durs, titles)
        chapterStarts = s.chapterStarts || []
        bookPosition = _clampBookPosition(targetPos)
        currentTrackName = (idx < titles.length && titles[idx])
            ? titles[idx] : ("Track " + (idx + 1))
        _sleepChapterIndex = -2
        _sleepChapterHandled = false
        _restorePendingBookId = currentBookId

        // Use the cached item right away when present, then fetch fresh
        // item data to get track URLs and update metadata.
        Api.emitCachedItem(currentBookId)
        if (_restorePendingBookId !== "") {
            var src = Api.playbackUrl(currentBookId, currentTrackIndex)
            if (src !== "")
                _applyRestoredSource(src)
        }
        Api.fetchItem(currentBookId)
    }

    // ── Playback speed ──────────────────────────────────────────
    // Speed is kept in the 0.5x..3x range. The current book's speed is
    // saved through AppSettings.bookSpeed()/setBookSpeed() so each book
    // remembers its own speed, and MPRIS is told so desktop controls match.
    function setPlaybackRate(rate) {
        rate = Math.max(0.5, Math.min(3.0, rate))
        playbackRate = rate
        player.playbackRate = rate
        if (currentBookId !== "")
            AppSettings.setBookSpeed(currentBookId, rate)
        if (Qt.platform.os !== "android")
            Mpris.syncRate(rate)
    }

    // Load the saved speed for a newly started book (1.0x when unknown).
    function applyBookSpeed(bookId) {
        if (!bookId) {
            setPlaybackRate(1.0)
            return
        }
        setPlaybackRate(AppSettings.bookSpeed(bookId))
    }

    // Advance to the next preset speed; returns the new value.
    function cyclePlaybackRate() {
        var rates = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0]
        var idx = 0
        for (var i = 0; i < rates.length; ++i) {
            if (Math.abs(rates[i] - playbackRate) < 0.02) {
                idx = (i + 1) % rates.length
                break
            }
        }
        var next = rates[idx]
        setPlaybackRate(next)
        return next
    }

    // Chapter start times in book seconds, sorted. Used only by the
    // "End of chapter" sleep timer; resets the boundary guard so the new
    // book or track can pause at its own next chapter.
    function setChapters(starts) {
        chapterStarts = starts || []
        _sleepChapterIndex = -2
        _sleepChapterHandled = false
    }

    // Rewind-on-resume: callers pass the saved book position and get the
    // position to actually start at, never below zero.
    function resumeStartSeconds(savedSeconds) {
        return Math.max(0, savedSeconds - AppSettings.resumeRewindSeconds)
    }

    // Keyboard/tray helper: toggle only when a book is loaded.
    function togglePlayPause() {
        if (currentBookId === "")
            return
        if (player.playing)
            pause()
        else
            play()
    }

    // Keyboard seek helper. deltaSeconds is negative to go back; the
    // target is clamped to the current book's duration.
    function seekBySeconds(deltaSeconds) {
        if (currentBookId === "")
            return
        var target = bookPosition + deltaSeconds * 1000
        target = Math.max(0, Math.min(bookDuration > 0 ? bookDuration : target, target))
        seekBookPosition(target)
    }

    // ── Volume boost ────────────────────────────────────────────
    // Qt audio output volume is normally 0..1. A boost adds up to 100%
    // gain on top of the base volume and clamps the result at 2.0.
    // Qt may cap values above 1.0 depending on the audio backend.
    function _applyVolume() {
        var boost = 1.0 + AppSettings.volumeBoostPercent / 100.0
        audioOut.volume = Math.max(0, Math.min(2.0, volumeLevel * boost))
    }

    // ── Playlist queue across books ─────────────────────────────
    // Queue entries are { bookId, title, author, startAt? } maps built by
    // ListsPage from playlist items. playBookQueue() stops the current
    // stream, saves its progress, stores the queue, and starts the chosen
    // entry. _finishQueueBook() advances through tracks, then to the next
    // queued book, and clears the queue after the last one.
    function playBookQueue(books, startIndex) {
        if (!books || books.length === 0)
            return
        if (currentBookId && bookDuration > 0) {
            Api.updateProgress(currentBookId, bookPosition / 1000, bookDuration / 1000, -1)
            Api.syncSession(bookPosition / 1000, bookDuration / 1000)
        }
        Api.closeSession()
        _cancelPendingSwitch()
        player.stop()
        queueBooks = books
        queueIndex = Math.max(0, Math.min(books.length - 1, startIndex || 0))
        _startQueueBook(queueIndex)
    }

    // Start one queue entry: set metadata, restore its saved speed, point
    // the media player at track 0, optionally seek to its startAt, and ask
    // the API for the item's track list. The itemFetched signal fills in
    // track durations/titles so track switching works across queue books.
    function _startQueueBook(index) {
        if (!queueBooks || index < 0 || index >= queueBooks.length)
            return
        queueIndex = index
        var qb = queueBooks[index]
        var bookId = qb.bookId || qb.libraryItemId || ""
        if (!bookId)
            return
        _cancelPendingSwitch()
        currentBookId = bookId
        currentAuthor = qb.author || ""
        currentTitle = qb.title || ""
        currentArtUrl = Api.coverUrl(bookId)
        currentTrackName = ""
        currentTrackIndex = 0
        trackDurations = []
        trackTitles = []
        chapterStarts = []
        bookDuration = 0
        bookPosition = 0
        _sleepChapterIndex = -2
        _sleepChapterHandled = false
        _queuePendingBookId = bookId
        _queuePendingStartAt = qb.startAt || 0
        setBookInfo(currentTitle, 0, [], [])
        if (_queuePendingStartAt > 0)
            bookPosition = _queuePendingStartAt * 1000
        applyBookSpeed(bookId)
        player.source = Api.playbackUrl(bookId, 0)
        if (_queuePendingStartAt > 0) {
            _seekAfterLoadMs = _queuePendingStartAt * 1000
            _seekAfterLoadResume = true
            _seekAfterLoadAttempts = 0
            seekAfterLoadTimer.start()
        }
        play()
        Api.fetchItem(bookId)
    }

    // Called when a queued book reaches its last track: mark it finished,
    // move to the next track/book if present, otherwise stop and notify.
    function _finishQueueBook() {
        if (currentBookId && bookDuration > 0) {
            Api.updateProgress(currentBookId, bookDuration / 1000, bookDuration / 1000, 1)
            Api.syncSession(bookPosition / 1000, bookDuration / 1000)
        }
        Api.closeSession()
        if (currentTrackIndex + 1 < trackDurations.length) {
            _switchTrack(currentTrackIndex + 1, true)
            return
        }
        if (queueIndex + 1 < queueBooks.length) {
            _startQueueBook(queueIndex + 1)
            return
        }
        Tray.notify("Playlist finished", currentTitle || "Playback finished.")
        queueBooks = []
        queueIndex = 0
        _queuePendingBookId = ""
        AppSettings.clearLastBookSession()
        _restorePendingBookId = ""
        _restoringLastBook = false
        player.stop()
        player.source = ""
        currentBookId = ""
        currentTitle = ""
        currentTrackName = ""
        currentAuthor = ""
        currentArtUrl = ""
        bookDuration = 0
        bookPosition = 0
        trackDurations = []
        trackTitles = []
        if (Qt.platform.os !== "android") {
            Mpris.setPlaybackStatus("Stopped")
            Mpris.setTitle("")
            Mpris.setAlbum("")
            Mpris.setArtist("")
            Mpris.setDuration(0)
            Mpris.setPosition(0)
            Tray.setNowPlaying("", "", false)
        }
    }

    function syncProgress() {
        if (currentBookId && bookDuration > 0)
            Api.updateProgress(currentBookId, bookPosition / 1000, bookDuration / 1000, -1)
    }

    function switchToLocalIfAvailable() {
        if (!currentBookId) return
        if (_pendingSwitchPos >= 0) return
        var src = String(player.source)
        if (src.indexOf("file:") === 0) return
        var local = Api.localTrackUrl(currentBookId, currentTrackIndex)
        if (!local) return
        _pendingSwitchPos = player.position
        _pendingSwitchTrack = currentTrackIndex
        _pendingSwitchResume = player.playing
        _pendingSwitchAttempts = 0
        player.source = local
        if (_pendingSwitchResume) player.play()
        localSwitchTimer.start()
    }

    function _cancelPendingSwitch() {
        _pendingSwitchPos = -1
        _pendingSwitchTrack = -1
        _pendingSwitchResume = false
        _pendingSwitchAttempts = 0
        localSwitchTimer.stop()
    }

    function setBookInfo(title, trackIndex, durations, titles) {
        _cancelPendingSwitch()
        currentTitle = title
        currentTrackIndex = trackIndex
        trackDurations = durations
        trackTitles = titles || []
        var total = 0
        for (var i = 0; i < durations.length; ++i)
            total += durations[i]
        bookDuration = total

        if (currentBookId && durations.length > 0
                && AppSettings.autoCacheAudioEnabled()
                && Api.itemCacheProgress(currentBookId) < 1.0)
            Api.cacheItem(currentBookId, durations.length)

        if (Qt.platform.os !== "android") {
            Mpris.setTitle(title)
            Mpris.setAlbum(title)
            Mpris.setArtist(root.currentAuthor)
            Mpris.setArtUrl(root.currentArtUrl)
            Mpris.setDuration(total)
            root._updateMprisFlags()
            Tray.setNowPlaying(title, root.currentAuthor, player.playing)
            Tray.setPlaybackProgress(root.bookDuration > 0 ? 100 * root.bookPosition / root.bookDuration : -1)
        }
        if (currentBookId !== "")
            applyBookSpeed(currentBookId)
    }

    function _updateMprisFlags() {
        if (Qt.platform.os === "android")
            return
        Mpris.setCanGoNext(currentTrackIndex + 1 < trackDurations.length)
        Mpris.setCanGoPrevious(currentBookId !== "" && trackDurations.length > 0)
        Mpris.setCanSeek(player.seekable)
        Mpris.setCanPause(player.playbackState === MediaPlayer.PlayingState)
        Mpris.setCanPlay(player.playbackState !== MediaPlayer.PlayingState)
    }

    function _switchTrack(index, resume) {
        if (!currentBookId || index < 0 || index >= trackDurations.length)
            return
        _cancelPendingSwitch()
        _sleepChapterIndex = -2
        _sleepChapterHandled = false
        currentTrackIndex = index
        currentTrackName = (trackTitles.length > index && trackTitles[index])
            ? trackTitles[index] : ("Track " + (index + 1))
        var cum = 0
        for (var i = 0; i < index; ++i)
            cum += (trackDurations[i] || 0)
        bookPosition = cum
        player.source = Api.playbackUrl(currentBookId, index)
        if (resume) {
            play()
        } else {
            resetActivityTimer()
            syncProgress()
            updateMprisMetadata()
            saveLastBook()
        }
    }

    function nextTrack() {
        resetActivityTimer()
        if (!currentBookId)
            return
        if (currentTrackIndex + 1 < trackDurations.length) {
            _switchTrack(currentTrackIndex + 1, player.playing)
        } else if (queueBooks.length > 0 && queueIndex + 1 < queueBooks.length) {
            if (bookDuration > 0) {
                Api.updateProgress(currentBookId, bookPosition / 1000, bookDuration / 1000, -1)
                Api.syncSession(bookPosition / 1000, bookDuration / 1000)
            }
            Api.closeSession()
            _startQueueBook(queueIndex + 1)
        }
    }

    function previousTrack() {
        resetActivityTimer()
        if (!currentBookId)
            return
        if (player.position > 3000) {
            seek(0)
        } else if (currentTrackIndex > 0) {
            _switchTrack(currentTrackIndex - 1, player.playing)
        } else if (queueBooks.length > 0 && queueIndex > 0) {
            _startQueueBook(queueIndex - 1)
        } else {
            seek(0)
        }
    }

    function seekBookPosition(pos) {
        if (!currentBookId || trackDurations.length === 0)
            return
        resetActivityTimer()
        _sleepChapterIndex = -2
        _sleepChapterHandled = false
        pos = Math.max(0, Math.min(bookDuration, pos))
        var cum = 0
        for (var i = 0; i < trackDurations.length; ++i) {
            var td = trackDurations[i] || 0
            if (pos < cum + td || i === trackDurations.length - 1) {
                var off = Math.max(0, Math.min(td > 0 ? td : 0, pos - cum))
                bookPosition = cum + off
                if (i === currentTrackIndex) {
                    seek(off)
                } else {
                    _cancelPendingSwitch()
                    currentTrackIndex = i
                    currentTrackName = (trackTitles.length > i && trackTitles[i])
                        ? trackTitles[i] : ("Track " + (i + 1))
                    var resume = player.playing
                    player.source = Api.playbackUrl(currentBookId, i)
                    _seekAfterLoadMs = off
                    _seekAfterLoadResume = resume
                    _seekAfterLoadAttempts = 0
                    resetActivityTimer()
                    if (resume)
                        player.play()
                    updateMprisMetadata()
                    saveLastBook()
                }
                return
            }
            cum += td
        }
    }

    function updateMprisMetadata() {
        var status = "Stopped"
        if (player.playbackState === MediaPlayer.PlayingState)
            status = "Playing"
        else if (root.currentBookId !== "")
            status = "Paused"
        if (Qt.platform.os !== "android") {
            Mpris.setPlaybackStatus(status)
            Mpris.setPosition(bookPosition)
            root._updateMprisFlags()
            Tray.setNowPlaying(root.currentTitle, root.currentAuthor, player.playing)
            Tray.setPlaybackProgress(root.bookDuration > 0
                ? 100 * root.bookPosition / root.bookDuration : -1)
        }
    }

    MediaPlayer {
        id: player
        audioOutput: AudioOutput {
            id: audioOut
            volume: 1.0
            onVolumeChanged: {
                if (Qt.platform.os !== "android")
                    Mpris.syncVolume(audioOut.volume)
            }
        }

        onPlayingChanged: {
            root.updateMprisMetadata()
            root._updateIdleDetector()
            if (!player.playing && root._pausedByIdle) {
                pauseStopTimer.restart()
            }
        }
        onPlaybackStateChanged: {
            root.updateMprisMetadata()
        }
        onPositionChanged: {
            if (root._pendingSwitchPos >= 0 || root._seekAfterLoadMs >= 0)
                return
            root._updateBookPosition()
        }
        onMediaStatusChanged: {
            if (mediaStatus === MediaPlayer.EndOfMedia) {
                if (root.queueBooks.length > 0) {
                    root._finishQueueBook()
                } else {
                    if (root.currentBookId && root.bookDuration > 0) {
                        Api.updateProgress(root.currentBookId, root.bookDuration / 1000, root.bookDuration / 1000, 1)
                        Api.syncSession(root.bookPosition / 1000, root.bookDuration / 1000)
                    }
                    Api.closeSession()
                }
            }
        }
    }

    Timer {
        interval: 1000
        repeat: true
        running: player.playing && root.bookDuration > 0
        onTriggered: {
            if (root._pendingSwitchPos >= 0) return
            if (root._seekAfterLoadMs >= 0) return
            root._updateBookPosition()
            root.updateMprisMetadata()
            if (root.sleepTimerEnabled && root.sleepTimerMinutes > 0)
                root.sleepTimerRemaining = Math.max(0, root.sleepTimerMinutes * 60 * 1000 - root.getIdleMs())
            else
                root.sleepTimerRemaining = 0
            root._checkChapterSleep()
        }
    }

    // Sleep at end of chapter: runs once per second while playing. It finds
    // the current chapter from chapterStarts[]. When playback reaches the
    // next chapter start (or the end of the book), pause once and reset the
    // guard only after the chapter index changes or playback is seeked.
    function _checkChapterSleep() {
        if (!player.playing || !AppSettings.sleepAtChapterEnd
                || !root.sleepTimerEnabled || root.chapterStarts.length === 0)
            return
        var sec = root.bookPosition / 1000
        var idx = -1
        for (var i = 0; i < root.chapterStarts.length; ++i) {
            if (sec >= root.chapterStarts[i])
                idx = i
        }
        if (idx !== root._sleepChapterIndex) {
            root._sleepChapterIndex = idx
            root._sleepChapterHandled = false
        }
        if (root._sleepChapterHandled)
            return
        var endSec = (idx + 1 < root.chapterStarts.length)
            ? root.chapterStarts[idx + 1]
            : (root.bookDuration > 0 ? root.bookDuration / 1000 : -1)
        if (endSec > 0 && sec >= endSec - 0.25) {
            root._sleepChapterHandled = true
            root.pause()
            Tray.notify("Sleep timer", "Paused at end of chapter.")
        }
    }

    Timer {
        id: sessionSyncTimer
        interval: Math.max(5000, AppSettings.progressInterval * 1000)
        repeat: true
        running: player.playing && root.currentBookId !== ""
        onTriggered: {
            if (root.currentBookId && root.bookDuration > 0)
                Api.syncSession(root.bookPosition / 1000, root.bookDuration / 1000)
        }
    }

    Timer {
        interval: 5000
        repeat: true
        running: player.playing && root.currentBookId !== ""
        onTriggered: root.saveLastBook()
    }

    Connections {
        target: AppSettings
        function onProgressIntervalChanged() {
            sessionSyncTimer.interval = Math.max(5000, AppSettings.progressInterval * 1000)
        }
        function onSleepTimerTrackActivityChanged() {
            root.sleepTimerTrackActivity = AppSettings.sleepTimerTrackActivity
            IdleDetector.trackActivity = root.sleepTimerTrackActivity
            root._updateIdleDetector()
        }
        function onSleepTimerEnabledChanged() {
            root._updateIdleDetector()
        }
        function onSleepTimerMinutesChanged() {
            root._updateIdleDetector()
        }
        function onVolumeBoostChanged() {
            root._applyVolume()
        }
    }

    Timer {
        id: seekAfterLoadTimer
        interval: 100
        repeat: true
        running: root._seekAfterLoadMs >= 0
        onTriggered: {
            if (root._seekAfterLoadMs < 0) {
                stop()
                return
            }
            if (player.mediaStatus !== MediaPlayer.LoadedMedia && player.mediaStatus !== MediaPlayer.BufferedMedia) {
                if (++root._seekAfterLoadAttempts > 150) {
                    root._seekAfterLoadMs = -1
                    root._seekAfterLoadResume = false
                }
                return
            }
            var target = root._seekAfterLoadMs
            var resume = root._seekAfterLoadResume
            var restoring = root._restoringLastBook
            root._seekAfterLoadMs = -1
            root._seekAfterLoadResume = false
            root._restoringLastBook = false
            player.position = target
            root.bookPosition = root._clampBookPosition(root._trackStartMs() + target)
            if (resume) {
                player.play()
                if (!restoring)
                    root.syncProgress()
            } else {
                player.pause()
                if (!restoring)
                    root.syncProgress()
            }
            root.updateMprisMetadata()
            if (restoring)
                root.saveLastBook()
        }
    }

    Timer {
        id: pauseStopTimer
        interval: 60000
        repeat: false
        running: false
        onTriggered: {
            root.stopPlayback()
        }
    }

    Timer {
        id: localSwitchTimer
        interval: 100
        repeat: true
        running: false
        onTriggered: {
            if (root._pendingSwitchPos < 0) {
                stop()
                return
            }
            if (root._pendingSwitchTrack !== root.currentTrackIndex) {
                root._cancelPendingSwitch()
                return
            }
            if (player.position >= root._pendingSwitchPos - 500) {
                stop()
                root._pendingSwitchPos = -1
                root._pendingSwitchTrack = -1
                root._pendingSwitchResume = false
                root._pendingSwitchAttempts = 0
                return
            }
            if (++root._pendingSwitchAttempts > 100) {
                root._cancelPendingSwitch()
                return
            }
            if (!player.seekable) return
            root.seek(root._pendingSwitchPos)
        }
    }

    Connections {
        target: Api
        function onMediaCacheTrackCached(itemId, trackIndex) {
            if (root.currentBookId === itemId && trackIndex === root.currentTrackIndex)
                root.switchToLocalIfAvailable()
        }
        function onItemFetched(item) {
            if (item && root._restorePendingBookId !== ""
                    && item.id === root._restorePendingBookId) {
                root._restoreItemInfo(item)
                var restoreSrc = Api.playbackUrl(root.currentBookId,
                    root.currentTrackIndex)
                if (restoreSrc !== "")
                    root._applyRestoredSource(restoreSrc)
            }
            if (!item || root._queuePendingBookId === "" || item.id !== root._queuePendingBookId)
                return
            var bookId = root._queuePendingBookId
            root._queuePendingBookId = ""
            var media = item.media || {}
            var metadata = media.metadata || {}
            var tracks = media.audioFiles || []
            var durs = []
            var names = []
            for (var i = 0; i < tracks.length; ++i) {
                var t = tracks[i]
                var tm = t.metadata || {}
                durs.push((t.duration || 0) * 1000)
                names.push(tm.filename || ("Track " + (i + 1)))
            }
            if (durs.length > 0 && root.currentBookId === bookId) {
                root.currentTitle = metadata.title || root.currentTitle
                if (metadata.authorName)
                    root.currentAuthor = metadata.authorName
                root.setBookInfo(root.currentTitle, 0, durs, names)
                if (Qt.platform.os !== "android") {
                    Mpris.setArtist(root.currentAuthor)
                    Mpris.setCanGoNext(durs.length > 1 || root.queueIndex + 1 < root.queueBooks.length)
                    Mpris.setCanGoPrevious(true)
                }
                root.saveLastBook()
            }
        }
    }

    Connections {
        target: Qt.platform.os === "android" ? null : Mpris
        function onPlayRequested() { root.resetActivityTimer(); player.play() }
        function onPauseRequested() { root.resetActivityTimer(); player.pause() }
        function onPlayPauseRequested() { root.resetActivityTimer(); player.playing ? player.pause() : player.play() }
        function onStopRequested() { root.resetActivityTimer(); root.stopPlayback() }
        function onNextRequested() { root.nextTrack() }
        function onPreviousRequested() { root.previousTrack() }
        function onSeekRequested(offsetUs) {
            root.seekBookPosition(root.bookPosition + offsetUs / 1000)
        }
        function onSetPositionRequested(positionUs) {
            root.seekBookPosition(positionUs / 1000)
        }
        function onVolumeRequested(volume) {
            root.volumeLevel = Math.max(0, Math.min(1, volume))
            root._applyVolume()
        }
        function onRateRequested(rate) {
            root.setPlaybackRate(rate)
        }
    }

    Connections {
        target: Qt.platform.os === "android" ? null : Tray
        function onPlayPauseRequested() {
            root.resetActivityTimer()
            player.playing ? player.pause() : player.play()
        }
        function onNextRequested() { root.nextTrack() }
        function onPreviousRequested() { root.previousTrack() }
    }

    Connections {
        target: IdleDetector
        function onTimeoutReached() {
            root._pausedByIdle = true
            root.pause()
            Tray.notify("Sleep timer", "Playback paused.")
        }
        function onResumingFromIdle() {
            root.resetActivityTimer()
        }
    }
}
