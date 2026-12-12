//
//  ContentView+SessionRefresh.swift
//  Minis - home screen (session list, navigation, settings entry)
//
//  ContentView, session list refresh: reloading sessions and folders from
//  ChatStore, coalesced and rate-limited, plus the deferred refresh after
//  leaving a chat (kept off the incoming chat's load).
//
//  Map of the ContentView files: ContentView/ContentView.swift.
//

import SwiftUI

private let refreshLogger = AppLogger(category: "SessionRefresh")

extension ContentView {
    /// [T-ios-session-coldload-listsessions-block] Refresh the session list to
    /// pick up any preview change in the session the user just left, but only
    /// AFTER the incoming session's loadSession() has claimed and released the
    /// ChatStore actor for its DB reads. Firing listSessions() synchronously on
    /// navigation raced it onto the (non-preemptible, serialized) actor and hung
    /// the incoming spinner ~1.5s. A 0.6s debounce clears the incoming load
    /// (~50-150ms) with margin and coalesces bursts of session switching into a
    /// single trailing scan.
    func scheduleOutgoingPreviewRefresh() {
        outgoingPreviewRefreshWork?.cancel()
        // [PERF-261030-01] Back on the list with a search showing: skip it. It
        // re-diffs the whole list (50-90 ms with ~2000 rows, see
        // refreshSessionList) right as the pop animation lands, and it brings
        // nothing new: the rows (search results included - they are
        // `sessions` filtered by searchMatchedIds) read the in-memory sessions,
        // which .sessionDidUpdate / .sessionDidCreate / sync / pin / delete /
        // edit already refreshed while the chat was on top (ContentView keeps
        // receiving them under the chat). This refresh is the belt-and-braces
        // one; it runs when the search ends (flushRefreshDeferredForSearch).
        if isSearching {
            outgoingRefreshDeferredForSearch = true
            refreshLogger.info("[SessionRefresh] pop refresh deferred: search showing")
            return
        }
        let work = DispatchWorkItem {
            refreshSessionList()
        }
        outgoingPreviewRefreshWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    /// [T-ios-listsessions-refresh-coalesce] Single serialized entry point for
    /// refreshing `sessions` from the store. If a refresh is already running,
    /// mark one trailing run pending instead of spawning a concurrent Task —
    /// collapsing bursts (navigation + sync + streaming ticks) into at most one
    /// in-flight + one queued run. The ChatStore cache makes a clean run cheap.
    @MainActor
    func refreshSessionList() {
        // The first full scan belongs to the initial sidebar, not to an
        // incidental foreground notification while cold launch is routing or
        // the incoming chat still needs the serialized ChatStore actor.
        guard launchSidebarGate == .open else { return }
        // [T-scroll-sync-defer] Publishing a new `sessions` re-diffs the whole
        // home list (50-90 ms with ~2000 rows) even while a chat sits on top of
        // it; never start one under a fling. Every trigger funnels through here.
        if ChatScrollActivity.isMoving {
            ChatScrollActivity.runWhenStill("home.refreshSessionList") { refreshSessionList() }
            return
        }
        // [FIX-261018-18] Never re-diff the list under a drag and drop: UIKit's
        // reorder timer looks up the dragged row by its original index path and
        // aborts when that cell is gone (see HomeListDragGuard).
        if HomeListDragGuard.isDragInFlight() {
            HomeListDragGuard.runWhenNoDrag("home.refreshSessionList") { refreshSessionList() }
            return
        }
        guard !sessionRefreshInFlight else {
            sessionRefreshPending = true
            return
        }

        // [T-ios-listsessions-perf] Cooldown measured from the END of the last
        // run. A refresh took 4-9 s in the profiled trace, so the 1 s throttle
        // on the notification publisher never actually gated anything: the run
        // outlasted its own throttle window, the pending flag re-queued the
        // moment it finished, and the result was 63 back-to-back rebuilds with
        // a median idle gap of 2.8 s. Deferring to `finishedAt + cooldown`
        // instead puts a real floor under the duty cycle.
        let now = Date()
        switch SessionRefreshScheduler.decide(now: now, lastFinishedAt: lastRefreshFinishedAt) {
        case .runNow:
            break
        case .defer(let delay):
            // Coalesce: one deadline; a trigger arriving while one is pending
            // rides on it rather than pushing it out. The `.task(id:)` on the
            // body fires it.
            guard sessionRefreshCooldownDeadline == nil else { return }
            sessionRefreshCooldownDeadline = Date().addingTimeInterval(delay)
            return
        }

        sessionRefreshInFlight = true
        Task(priority: .utility) { @MainActor in
            let initial = !didInitialLoad
            let start = ProcessInfo.processInfo.systemUptime
            // Hidden child sessions are entered from their parent's helper block.
            let loadedSessions = await ChatStore.shared.listSessions().filter { !$0.isChild }
            let loadedFolders = await ChatStore.shared.listFolders()
            if initial {
                // A user can begin scrolling after we start the first fetch.
                // Stay off the first interaction; apply both lists together.
                while ChatScrollActivity.isMoving && !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: UInt64(ChatScrollActivity.quietInterval * 1_000_000_000))
                }
            }
            if HomeListDragGuard.isDragInFlight() {
                sessionRefreshInFlight = false
                sessionRefreshPending = false
                HomeListDragGuard.runWhenNoDrag("home.refreshSessionList") { refreshSessionList() }
                return
            }
            sessions = loadedSessions
            folders = loadedFolders
            ViewModelCache.noteSessionsLoaded(loadedSessions)
            if initial {
                // For a split launch, reveal the selected row inside its folder
                // before the sidebar's first visible frame, just as before.
                if isWideLayout, let sid = selectedSessionId,
                   let fid = loadedSessions.first(where: { $0.id == sid })?.folderId,
                   collapsedFolderIds.contains(fid) {
                    toggleFolderCollapsed(fid)
                }
                didInitialLoad = true
                let elapsed = (ProcessInfo.processInfo.systemUptime - start) * 1000
                AppLogger(category: "LaunchRoute").info("[LaunchRoute] sidebar ready in \(Int(elapsed))ms")
            }
            sessionRefreshInFlight = false
            lastRefreshFinishedAt = Date()
            if sessionRefreshPending {
                sessionRefreshPending = false
                // Goes back through the scheduler, so a trailing run also
                // waits out the cooldown instead of starting immediately.
                refreshSessionList()
            }
            if initial {
                fetchAlarmsIfNeeded()
                await refreshRemoteDeviceSessions()
            }
        }
    }
}
