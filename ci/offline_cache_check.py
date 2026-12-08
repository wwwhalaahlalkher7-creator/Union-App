#!/usr/bin/env python3
"""Static guard for the offline-first architecture."""
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
api = (ROOT / 'apps/student/lib/core/network/api_client.dart').read_text(encoding='utf-8')
app = (ROOT / 'apps/student/lib/app/app.dart').read_text(encoding='utf-8')
cache = (ROOT / 'apps/student/lib/core/network/offline_cache.dart').read_text(encoding='utf-8')

checks = {
    'persistent offline cache': 'OfflineCache.instance.write' in api and 'OfflineCache.instance.read' in api,
    'offline state': 'OfflineState.instance.markOffline' in api and 'OfflineState.instance.markOnline' in api,
    'offline banner': 'OfflineBanner' in app,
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
