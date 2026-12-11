#!/usr/bin/env python3
"""Static guard for the offline-first architecture."""
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
api = (ROOT / 'apps/student/lib/core/network/api_client.dart').read_text(encoding='utf-8')
shell = (ROOT / 'apps/student/lib/shared/widgets/trinex_shell.dart').read_text(encoding='utf-8')
indicator = (ROOT / 'apps/student/lib/shared/widgets/offline_banner.dart').read_text(encoding='utf-8')
cache = (ROOT / 'apps/student/lib/core/network/offline_cache.dart').read_text(encoding='utf-8')

checks = {
    'persistent offline cache': 'OfflineCache.instance.write' in api and 'OfflineCache.instance.read' in api,
    'offline state': 'OfflineState.instance.markOffline' in api and 'OfflineState.instance.markOnline' in api,
    'connection indicator is embedded beside the header bell': 'ConnectionStatusIndicator(maxWidth: indicatorMaxWidth)' in shell,
    'connection indicator observes offline state locally': 'OfflineState.instance.isOffline' in indicator,
    'connection indicator keeps a fixed dark palette': '_surface = Color(0xFF202124)' in indicator and '_foreground = Color(0xFFE8EAED)' in indicator and '_online = Color(0xFF8AB4F8)' in indicator and '_offline = Color(0xFFF2B8B5)' in indicator,
    'connection indicator supports manual collapse': 'if (_expanded)' in indicator and '_collapse();' in indicator,
    'cache pruning': '_maxEntries' in cache and '_prune' in cache,
    'eino excluded from cache': "p.contains('/eino/')" in api,
    'auth excluded from cache': "p.contains('/auth/')" in api,
    'per-student cache namespace': "return 'student:$studentNumber|$uri';" in api and "return 'public|$uri';" in api,
    'authenticated cache disabled without a student identity': 'if (studentNumber == null || studentNumber.isEmpty) return null;' in api,
    'public memory cache allowlist': '_publicCacheAllowed(path)' in api and "normalized.startsWith('/api/v1/public/')" in api,
    'network-first public memory fallback': '_readPublicCache(publicCacheKey)' in api and 'forceRefresh: forceRefresh' in api,
    'timeout uses offline fallback': 'on TimeoutException catch' in api and 'markOffline: false' in api,
    'bounded public memory cache': '_maxPublicCacheEntries' in api and 'while (_publicCache.length > _maxPublicCacheEntries)' in api,
    'mutation invalidates public caches': '_invalidatePublicContentCache' in api and 'Future<void> removeWhere(bool Function(String key) predicate)' in cache,
}

failed = [name for name, ok in checks.items() if not ok]
if failed:
    print('OFFLINE CACHE CHECK FAILED')
    print('\n'.join(f'- {name}' for name in failed))
    sys.exit(1)

print('OFFLINE CACHE CHECK PASSED')
for name in checks:
    print(f'PASS {name}')
