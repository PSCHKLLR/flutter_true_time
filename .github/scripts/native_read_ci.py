"""Issue #10 evidence collection; virtual debug execution and host AOT are separate."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import plistlib
import subprocess
import time


ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'build/native-read-ci'
BEFORE = '305b2043ac94eae487733805a770147fc9660068'
MODES = ('baseline', 'snapshot', 'read', 'now')


def run(command, *, cwd=ROOT, timeout=600, log=None):
    print('Running: ' + ' '.join(command), flush=True)
    if log:
        # Keep partial output even when a tool hangs or the deadline expires.
        with log.open('w', encoding='utf-8') as stream:
            try:
                result = subprocess.run(command, cwd=cwd, text=True, stdout=stream,
                                        stderr=subprocess.STDOUT, timeout=timeout)
            except subprocess.TimeoutExpired:
                stream.flush()
                print(log.read_text(encoding='utf-8', errors='replace')[-20000:], flush=True)
                raise
        output = log.read_text(encoding='utf-8', errors='replace')
    else:
        result = subprocess.run(command, cwd=cwd, text=True, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, timeout=timeout)
        output = result.stdout
    if result.returncode:
        print(output, flush=True)
        result.check_returncode()
    return output


def write(name, value):
    (OUT / name).write_text(json.dumps(value, indent=2) + '\n', encoding='utf-8')


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def validate(report, foreground):
    results = report['results']
    if [entry['mode'] for entry in results] != list(MODES):
        raise ValueError('Missing or reordered fixture modes')
    for entry in results:
        if (entry['foreground'] != foreground or entry['measuredCalls'] != 250000
                or entry['clockDomain'] == 'portable.stopwatch.v1'
                or entry['minimumUs'] < 0 or len(entry['batchMeansUs']) != 25):
            raise ValueError('Invalid benchmark configuration or native fallback')


def metadata(kind):
    OUT.mkdir(parents=True, exist_ok=True)
    value = {
        'schema': 1, 'kind': kind,
        'runtimeRevision': run(['git', 'rev-parse', 'HEAD']).strip(),
        'runner': platform.platform(), 'architecture': platform.machine(),
        'workflowRun': os.environ.get('GITHUB_RUN_ID'),
        'fixtureSha256': digest(ROOT / 'example/lib/src/native_read_fixture.dart'),
        'flutter': json.loads(run(['flutter', '--version', '--machine'])),
        'physicalDeviceTesting': 'skipped by owner: no devices available',
        'limitations': 'Hosted/virtual environments; uncontrolled contention and power state. '
                       'No physical-mobile latency, battery, thermal or leak claim.',
    }
    write('manifest.json', value)
    return value


def host():
    value = metadata('host AOT adapter-only before/after comparison')
    source = ROOT / 'lib/src/clock_native.dart'
    original = source.read_bytes()
    value['beforeClockAdapterRevision'] = BEFORE
    value['comparison'] = 'Only clock_native.dart is replaced; engine and fixtures stay identical.'
    value['hashes'] = {}
    try:
        for stage in ('before', 'after'):
            if stage == 'before':
                # Git's text stdout is canonicalized to LF for the build.
                source.write_text(run(['git', 'show', f'{BEFORE}:lib/src/clock_native.dart']),
                                  encoding='utf-8', newline='\n')
            else:
                source.write_bytes(original)
            binary = OUT / f'{stage}-reads'
            snapshot = OUT / f'{stage}-gc.aot'
            run(['dart', 'compile', 'exe', 'tool/benchmark_native_reads.dart', '-o', str(binary)])
            run(['dart', 'compile', 'aot-snapshot', 'tool/benchmark_native_gc.dart', '-o', str(snapshot)])
            value['hashes'][stage] = {'clockSource': digest(source),
                                      'latencyBinary': digest(binary), 'gcSnapshot': digest(snapshot)}
            for foreground in (False, True):
                for repetition in range(1, 4):
                    prefix = f'{stage}-{str(foreground).lower()}-{repetition}'
                    report = json.loads(run([str(binary),
                        f'--revision={value["runtimeRevision"]}+{stage}-clock-adapter',
                        f'--foreground={str(foreground).lower()}']))
                    validate(report, foreground)
                    write(f'{prefix}-latency.json', report)
                    for mode in MODES:
                        log = OUT / f'{prefix}-{mode}-gc.log'
                        run(['dartaotruntime', '--verbose-gc', str(snapshot), mode,
                             str(foreground).lower()], log=log)
                        summary = json.loads(run(['dart', 'tool/summarize_native_gc.dart', str(log)]))
                        write(f'{prefix}-{mode}-gc.json', summary)
    finally:
        source.write_bytes(original)
        write('manifest.json', value)
    print('Collected 12 host latency reports and 48 separate marked GC traces.', flush=True)


def virtual(device, kind):
    value = metadata(kind)
    value['buildMode'] = 'debug'
    value['deviceLabel'] = kind
    # Device UUIDs are runner-local; retain the public device inventory instead.
    (OUT / 'devices.json').write_text(run(['flutter', 'devices', '--machine']), encoding='utf-8')
    if kind == 'ios-simulator':
        (OUT / 'xcode.txt').write_text(run(['xcodebuild', '-version']), encoding='utf-8')
        (OUT / 'simulators.json').write_text(run(['xcrun', 'simctl', 'list', '-j']), encoding='utf-8')
    else:
        (OUT / 'android.txt').write_text(run(['adb', '-s', device, 'shell', 'getprop']), encoding='utf-8')
    for foreground in (False, True):
        defines = [
             '--dart-define=BENCHMARK_VIRTUAL_TARGET=true',
             f'--dart-define=BENCHMARK_DEVICE={kind}',
             f'--dart-define=BENCHMARK_REVISION={value["runtimeRevision"]}',
             f'--dart-define=BENCHMARK_FOREGROUND={str(foreground).lower()}',
        ]
        if kind == 'ios-simulator':
            # Launch the standalone app without the integration runner's VM
            # handshake. Simulator debug timing remains explicitly unqualified.
            run(['flutter', 'build', 'ios', '--simulator', '--debug',
                 '--target=lib/native_read_benchmark.dart', *defines],
                cwd=ROOT / 'example', timeout=900,
                log=OUT / f'{str(foreground).lower()}-build.log')
            app = ROOT / 'example/build/ios/iphonesimulator/Runner.app'
            with (app / 'Info.plist').open('rb') as stream:
                info = plistlib.load(stream)
            bundle = info['CFBundleIdentifier']
            value.setdefault('appExecutableSha256', {})[str(foreground).lower()] = digest(
                app / info['CFBundleExecutable'])
            run(['xcrun', 'simctl', 'install', device, str(app)])
            container = Path(run(['xcrun', 'simctl', 'get_app_container',
                                  device, bundle, 'data']).strip())
            response = container / 'tmp/native_read_ci.json'
        for repetition in range(1, 4):
            prefix = f'{str(foreground).lower()}-{repetition}'
            if kind != 'ios-simulator':
                response = ROOT / 'example/build/integration_response_data.json'
            if response.exists():
                response.unlink()
            if kind == 'ios-simulator':
                run(['xcrun', 'simctl', 'launch', device, bundle],
                    log=OUT / f'{prefix}-launch.log')
                try:
                    deadline = time.monotonic() + 180
                    while not response.exists():
                        if time.monotonic() >= deadline:
                            # Retain crash/process diagnostics when no report arrives.
                            run(['xcrun', 'simctl', 'spawn', device, 'log', 'show',
                                 '--last', '4m', '--style', 'compact',
                                 '--predicate', 'process == "Runner"'],
                                log=OUT / f'{prefix}-device.log')
                            raise TimeoutError('Standalone simulator app produced no report')
                        time.sleep(1)
                    report = json.loads(response.read_text(encoding='utf-8'))
                finally:
                    run(['xcrun', 'simctl', 'terminate', device, bundle])
            else:
                run(['flutter', 'drive', '--debug', '-d', device,
                     '--driver=integration_test/support/benchmark_driver.dart',
                     '--target=integration_test/read_benchmark_test.dart', *defines],
                    cwd=ROOT / 'example', timeout=900, log=OUT / f'{prefix}-drive.log')
                report = json.loads(response.read_text(encoding='utf-8'))
            validate(report, foreground)
            if (report['buildMode'] != 'debug' or report['virtualTarget'] is not True
                    or report['revision'] != value['runtimeRevision']):
                raise ValueError('Virtual execution must be labeled debug')
            write(f'{prefix}-virtual.json', report)
    value['allocationMeasurement'] = 'Not collected on virtual debug targets; separate host AOT GC traces.'
    write('manifest.json', value)
    print('Collected six fresh virtual executions; debug results only.', flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('lane', choices=['host', 'virtual'])
    parser.add_argument('--device')
    parser.add_argument('--kind', choices=['android-emulator', 'ios-simulator'])
    args = parser.parse_args()
    if args.lane == 'host':
        host()
    elif args.device and args.kind:
        virtual(args.device, args.kind)
    else:
        parser.error('Virtual lane requires --device and --kind')


if __name__ == '__main__':
    main()
