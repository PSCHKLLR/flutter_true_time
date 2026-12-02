"""Issue #10 evidence collection; virtual debug execution and host AOT are separate."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import subprocess


ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'build/native-read-ci'
BEFORE = '305b2043ac94eae487733805a770147fc9660068'
MODES = ('baseline', 'snapshot', 'read', 'now')


def run(command, *, cwd=ROOT, timeout=600, log=None):
    result = subprocess.run(command, cwd=cwd, text=True, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, timeout=timeout)
    if log:
        log.write_text(result.stdout, encoding='utf-8')
    if result.returncode:
        print(result.stdout, flush=True)
        result.check_returncode()
    return result.stdout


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
        for repetition in range(1, 4):
            prefix = f'{str(foreground).lower()}-{repetition}'
            response = ROOT / 'example/build/integration_response_data.json'
            if response.exists():
                response.unlink()
            run(['flutter', 'drive', '--debug', '-d', device,
                 '--driver=integration_test/support/benchmark_driver.dart',
                 '--target=integration_test/read_benchmark_test.dart',
                 '--dart-define=BENCHMARK_VIRTUAL_TARGET=true',
                 f'--dart-define=BENCHMARK_DEVICE={kind}',
                 f'--dart-define=BENCHMARK_REVISION={value["runtimeRevision"]}',
                 f'--dart-define=BENCHMARK_FOREGROUND={str(foreground).lower()}'],
                cwd=ROOT / 'example', timeout=900, log=OUT / f'{prefix}-drive.log')
            report = json.loads(response.read_text(encoding='utf-8'))
            validate(report, foreground)
            if report['buildMode'] != 'debug' or report['virtualTarget'] is not True:
                raise ValueError('Virtual execution must be labeled debug')
            write(f'{prefix}-virtual.json', report)
    value['allocationMeasurement'] = 'Not collected on virtual debug targets; separate host AOT GC traces.'
    write('manifest.json', value)
    print('Collected six fresh flutter-drive executions; debug virtual results only.', flush=True)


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
