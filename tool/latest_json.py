#!/usr/bin/env python3
"""Tạo latest.json cho bản phát hành trên GitHub (CI gọi, xem .github/workflows/build.yml).

  python3 tool/latest_json.py <thư mục tệp> <tag> <owner/repo> "<ghi chú>" > latest.json

lib/update.dart đọc tệp này từ https://github.com/<repo>/releases/latest/download/latest.json.
"""
import hashlib, json, os, sys, time

KIND = {'.exe': 'windows', '.apk': 'android'}


def manifest(folder, tag, repo, notes):
    out = {'version': tag.lstrip('v').split('-')[0], 'notes': notes, 'date': time.strftime('%Y-%m-%d'),
           'page': f'https://github.com/{repo}/releases/tag/{tag}'}
    for name in sorted(os.listdir(folder)):
        kind = KIND.get(os.path.splitext(name)[1])
        if not kind: continue
        assert kind not in out, f'hai tệp cho {kind}'
        data = open(os.path.join(folder, name), 'rb').read()
        out[kind] = {'url': f'https://github.com/{repo}/releases/download/{tag}/{name}',
                     'sha256': hashlib.sha256(data).hexdigest(), 'size': len(data)}
    assert 'windows' in out, 'thiếu bộ cài Windows' # APK chỉ có khi đã ký bằng khoá của app Android cũ
    return out


if __name__ == '__main__':
    print(json.dumps(manifest(*sys.argv[1:5]), ensure_ascii=False, indent=2))
