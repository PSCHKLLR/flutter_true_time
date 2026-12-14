"""Select the default registry in a disposable qualification checkout."""

from pathlib import Path
import re

import yaml


def selected_pubspec(data):
    spec = yaml.safe_load(data)
    if not isinstance(spec, dict):
        raise ValueError('Expected a pubspec mapping')
    if 'publish_to' not in spec:
        return data
    # Never reserialize YAML. All bytes outside the guard bind the candidate.
    selected, count = re.subn(rb'^publish_to: none(?:\r?\n|\Z)', b'', data,
                              flags=re.MULTILINE)
    if (count != 1 or spec['publish_to'] != 'none'
            or 'publish_to' in yaml.safe_load(selected)):
        raise ValueError('Expected one canonical publish_to: none or no publish_to')
    return selected


if __name__ == '__main__':
    path = Path('pubspec.yaml')
    original = path.read_bytes()
    candidate = selected_pubspec(original)
    if candidate != original:
        path.write_bytes(candidate)
