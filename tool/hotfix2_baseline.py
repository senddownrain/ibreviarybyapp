from pathlib import Path
import subprocess
out=Path('tool/before')
out.mkdir(exist_ok=True)
for path in ['content_store.dart','release_v1/object_cache.dart','release_v1/release_v1_updater.dart']:
    code=subprocess.check_output(['git','show','d33b50c4fa764a6f6d38a1890bde3b33e0dbbb61:lib/content/'+path]).decode()
    for item in ['content_store.dart','release_v1/object_cache.dart']:
        code=code.replace('package:mybrev_flutter/content/'+item,Path(item).name)
    (out/Path(path).name).write_text(code, encoding='utf8')
source=Path('test/support/release_v1_builder.dart').read_text(encoding='utf8')
(out/'builder.dart').write_text('\n'.join(line for line in source.splitlines() if 'flutter_test/' not in line and 'expect(kReleaseV1PathPattern' not in line), encoding='utf8')