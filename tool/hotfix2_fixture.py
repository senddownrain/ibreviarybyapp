from pathlib import Path
out=Path('tool/before')
out.mkdir(exist_ok=True)
source=Path('test/support/release_v1_builder.dart').read_text(encoding='utf8')
(out/'builder.dart').write_text('\n'.join(line for line in source.splitlines() if 'flutter_test/' not in line and 'expect(kReleaseV1PathPattern' not in line), encoding='utf8')