#!/usr/bin/env python3
"""Run production launch-routing logic and SQL against isolated fixtures.

No UIKit or user DB required: compile the shipping swift policy/coordinator with
scene stubs, then execute both SELECTs on a synthetic, in-memory SQLite DB.
"""
import pathlib
import re
import sqlite3
import subprocess
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
IOS = ROOT / 'src/ios'
CV = IOS / 'Views/ContentView'


def read(path):
    return path.read_text(encoding='utf-8')


def test_sql():
    source = read(IOS / 'Agent/Chat/ChatStore+SessionList.swift')
    candidate = source.partition('func latestSessionForLaunch()')[2].split('"""')[1]
    listing = source.partition('private static func sessionListSQL(')[2].split('"""')[1]
    listing = listing.replace(r'\(whereClause)', '').replace(r'\(asstMask)', '3').replace(r'\(userMask)', '1')
    previous = listing.replace('CASE WHEN s.preview_text IS NULL THEN ', '').replace('LIMIT 1) END', 'LIMIT 1)')
    assert candidate and listing != previous
    db = sqlite3.connect(':memory:')
    db.executescript('''
        CREATE TABLE sessions(id TEXT PRIMARY KEY, title TEXT, model_id TEXT,
            created_at REAL, updated_at REAL, category TEXT, source TEXT,
            last_synced_at REAL, remote_origin_device_id TEXT, pinned_at REAL,
            folder_id TEXT, parent_session_id TEXT, parent_tool_use_id TEXT,
            preview_text TEXT, preview_sort_order INTEGER);
        CREATE INDEX idx_sessions_updated_at ON sessions(updated_at DESC);
        CREATE TABLE messages(session_id TEXT, role TEXT, parts_json TEXT, part_flags INTEGER, sort_order INTEGER);
        CREATE INDEX idx_msg_sess_role_sort ON messages(session_id, role, sort_order DESC);
    ''')
    fetch = lambda: db.execute(candidate).fetchone()
    assert fetch() is None
    db.executemany('INSERT INTO sessions(id,updated_at,parent_session_id,preview_text) VALUES(?,?,?,?)', [
        (None, 8000, None, None), ('', 7900, None, None),
        ('child', 7800, 'parent', None), ('child-with-empty-parent', 7700, '', None),
    ])
    assert fetch() is None, 'only malformed or child sessions must not open a chat'
    db.executemany('INSERT INTO sessions(id,updated_at,parent_session_id,preview_text) VALUES(?,?,?,?)', [
        ('parent', 7600, None, 'p'), ('tie', 7600, None, ''), ('legacy', 7500, None, None),
    ])
    db.execute("UPDATE sessions SET pinned_at=9999, folder_id='f' WHERE id='legacy'")
    assert fetch() == ('parent', 7600), 'latest visible, not pin order or helper activity'
    db.execute("DELETE FROM sessions WHERE id='parent'")
    assert fetch() == ('tie', 7600), 'not a persisted/cached stale ID'
    plan = [r[-1] for r in db.execute('EXPLAIN QUERY PLAN ' + candidate)]
    assert any('idx_sessions_updated_at' in line for line in plan) and not any('TEMP B-TREE' in line for line in plan), plan
    db.executemany('INSERT INTO sessions(id,updated_at,preview_text) VALUES(?,?,?)',
                   [(f's{i}', 1000+i, 'stored' if i % 2 else '') for i in range(1600)])
    blob = 'x' * 4096
    db.executemany('INSERT INTO messages VALUES(?,?,?,?,?)', [
        (f's{i}', 'assistant' if n % 2 == 0 else 'user', blob, 1, n)
        for i in range(1600) for n in range(8)
    ])
    db.executemany('INSERT INTO messages VALUES(?,?,?,?,?)', [
        ('legacy', 'assistant', 'text', 1, 1), ('legacy', 'assistant', 'tool', 2, 2),
        ('legacy', 'user', 'question', 1, 3), ('legacy', 'user', 'hidden result', 0, 4),
    ])
    old, new = map(lambda sql: list(db.execute(sql)), (previous, listing))
    assert len(old) == len(new)
    fallback_columns = (6, 7, 12, 13)
    for a, b in zip(old, new):
        if a[17] is None:
            assert a == b  # Legacy extraction + order are unchanged.
        else:
            assert all(x == y for k, (x, y) in enumerate(zip(a, b)) if k not in fallback_columns)
            assert all(b[k] is None for k in fallback_columns)
    legacy, = [r for r in new if r[0] == 'legacy']
    assert tuple(legacy[i] for i in fallback_columns) == ('tool', 'question', 2, 3)
    assert fetch() == next((r[0], r[4]) for r in old if r[0] and r[15] is None)
    db.execute('PRAGMA query_only = ON')  # startup candidate & projection are pure reads

    def steps(sql, interval=100):
        ticks = 0

        def count():
            nonlocal ticks
            ticks += 1
            return 0

        db.set_progress_handler(count, interval)
        for _ in db.execute(sql):
            pass
        db.set_progress_handler(None, 0)
        return ticks * interval

    old_steps, new_steps = map(steps, (previous, listing))
    candidate_steps = steps(candidate, interval=1)
    assert old_steps > new_steps * 2 and candidate_steps < 300, (old_steps, new_steps, candidate_steps)
    print(f'SQL_OK 1600 stored previews + legacy fixtures; VDBE ops: {old_steps} → {new_steps}; candidate {candidate_steps}')


def test_wiring():
    main = read(CV / 'ContentView.swift')
    refresh = read(CV / 'ContentView+SessionRefresh.swift')
    layout = read(CV / 'ContentView+Layout.swift')
    chat = read(IOS / 'Views/Chat/AIChatView/AIChatView.swift')
    assert 'await resolveLaunchSession()' in main and 'ChatStore.shared.listSessions()' not in main
    assert '.task(id: scenePhase == .active)' in main
    assert 'if !hasChat, launchSidebarGate == .waitingForChat' in main
    is_ordered(main, '.onChange(of: shareCoordinator.hasPendingShare)', 'shareCoordinator.setBufferTarget(target)',
               'if launchSidebarGate == .waitingForShare', 'finishLaunchRouting()')
    is_ordered(refresh, 'guard launchSidebarGate == .open', 'guard !sessionRefreshInFlight',
               'await ChatStore.shared.listSessions()', 'await ChatStore.shared.listFolders()',
               'sessions = loadedSessions', 'folders = loadedFolders',
               'ViewModelCache.noteSessionsLoaded(loadedSessions)', 'toggleFolderCollapsed(fid)', 'didInitialLoad = true')
    assert layout.count('onLaunchChatReady: launchChatReadyHandler(for: id)') == 3
    assert 'switch vm.kernelStatus' in chat and 'return !vm.isLoadingSession && (vm.hasCompletedInitialLoad || !vm.messages.isEmpty)' in chat
    is_ordered(chat, '.task(id: launchChatIsReady, priority: .utility)', 'await Task.yield()', 'onLaunchChatReady?()')
    assert 'checkForPendingShare()' in read(IOS / 'MinisApp.swift')
    coord = read(IOS / 'Shared/ShareCoordinator.swift')
    is_ordered(coord[coord.index('func deferLaunchForPendingShare()'):], 'raiseInFlight',
               'SharedContainerStore.loadPendingShare()', 'Self.bufferTTL', 'raisePendingShare()')
    print('WIRING_OK scene activation, no early sidebar scan, chat-ready handoff, atomic grouping, deferred share')


def is_ordered(text, *pieces):
    pos = 0
    for piece in pieces:
        index = text.find(piece, pos)
        assert index >= pos, piece
        pos = index + len(piece)


def test_swift():
    source = read(CV / 'ContentView+Launch.swift').replace('import SwiftUI\n', '')
    harness = read(ROOT / 'scripts/launch-session-tests/LaunchSessionFixture.swift')
    with tempfile.TemporaryDirectory(prefix='launch-route-', dir='/tmp') as tmp:
        tmp = pathlib.Path(tmp)
        swift_path = tmp / 'main.swift'
        product = tmp / 'launch-test'
        swift_path.write_text('import Foundation\n' + source + '\n' + harness, encoding='utf-8')
        subprocess.run(['swiftc', '-swift-version', '5', str(swift_path), '-o', str(product)], cwd=tmp, check=True)
        subprocess.run([str(product)], cwd=tmp, check=True, timeout=30)


if __name__ == '__main__':
    test_sql()
    test_wiring()
    test_swift()
