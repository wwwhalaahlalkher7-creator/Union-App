from pathlib import Path
api = Path('apps/admin/lib/src/api_service.dart').read_text()
page = Path('apps/admin/lib/src/features/academic/academic_page.dart').read_text()
assert 'Duration timeout = _timeout' in api
assert 'timeout: timeout' in api
assert "timeout: const Duration(seconds: 235)" in page
print('PASS: admin Drive sync client allows the bounded Worker retry window')
