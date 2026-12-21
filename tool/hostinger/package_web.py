"""Verifica build/web dopo la precompressione e crea, su richiesta, lo ZIP PRD."""
import argparse
import json
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile


REQUIRED = (
    'index.html', '.htaccess', 'version.json', 'manifest.json',
    'flutter_bootstrap.js', 'assets/AssetManifest.bin',
    'push/onesignal/OneSignalSDKWorker.js',
    'main.dart.js', 'main.dart.mjs', 'main.dart.wasm',
    'main.dart.js.br', 'main.dart.mjs.br', 'main.dart.wasm.br',
)


def validate(build, version):
    for name in REQUIRED:
        path = build / name
        if not path.is_file() or not path.stat().st_size:
            raise ValueError(f'File mancante o vuoto: {name}')

    info = json.loads((build / 'version.json').read_text())
    if info.get('version') != version:
        raise ValueError(f'Versione inattesa in version.json, attesa {version}')

    manifest = json.loads((build / 'manifest.json').read_text())
    index = (build / 'index.html').read_text()
    if '<base href="/">' not in index:
        raise ValueError('Base URL diversa dalla root di Hostinger')
    if 'Fit House TEST' in index or any(
        manifest.get(key) != 'Fit House Monza' for key in ('name', 'short_name')
    ):
        raise ValueError('Branding PRD assente')

    for name in ('main.dart.wasm', 'main.dart.js'):
        bundle = (build / name).read_bytes()
        if b'fit-rope-app-1f575' not in bundle or b'fit-rope-staging' in bundle:
            raise ValueError(f'Configurazione Firebase PRD non valida in {name}')
        if b'OneSignal Web' not in bundle:
            raise ValueError(f'OneSignal Web assente in {name}')


def package(build, version, output=None):
    validate(build, version)
    if output is None:
        return

    # La root dello ZIP è la document root. L'unico file nascosto necessario
    # è .htaccess (Flutter crea anche .last_build_id).
    with ZipFile(output, 'w', compression=ZIP_DEFLATED) as archive:
        for path in sorted(build.rglob('*')):
            relative = path.relative_to(build)
            if path.is_symlink():
                raise ValueError(f'Link simbolico nella build: {relative}')
            if relative != Path('.htaccess') and any(
                part.startswith('.') for part in relative.parts
            ):
                continue
            if path.is_file():
                archive.write(path, relative)

    with ZipFile(output) as archive:
        if not set(REQUIRED).issubset(archive.namelist()) or archive.testzip():
            raise ValueError('Archivio incompleto o corrotto')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--version', required=True, help='Versione di pubspec.yaml')
    parser.add_argument('--zip', type=Path, help='Destinazione ZIP (omessa per sola verifica)')
    args = parser.parse_args()
    try:
        package(Path('build/web'), args.version, args.zip)
    except ValueError as error:
        parser.error(str(error))
