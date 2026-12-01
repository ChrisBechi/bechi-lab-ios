"""Check packaged icon sizes and native launch resources without image libraries."""
import json
import struct
import xml.etree.ElementTree as ET
from pathlib import Path

root = Path(__file__).resolve().parents[1]

def png(path):
    data = path.read_bytes()
    assert data[:8] == b'\x89PNG\r\n\x1a\n', path
    width, height = struct.unpack('>II', data[16:24])
    return width, height, data[25]

icons = root / 'ios/Runner/Assets.xcassets/AppIcon.appiconset'
entries = json.loads((icons / 'Contents.json').read_text(encoding='utf8'))['images']
for entry in entries:
    expected = round(float(entry['size'].split('x')[0]) * float(entry['scale'][:-1]))
    width, height, color = png(icons / entry['filename'])
    assert (width, height) == (expected, expected), entry
    assert color == 2, 'iOS app icons must be opaque RGB PNGs'
for density, expected in {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192}.items():
    assert png(root / f'android/app/src/main/res/mipmap-{density}/ic_launcher.png')[:2] == (expected, expected)
launch = root / 'ios/Runner/Assets.xcassets/BrandLaunch.imageset'
for entry in json.loads((launch / 'Contents.json').read_text(encoding='utf8'))['images']:
    scale = int(entry['scale'][:-1])
    assert png(launch / entry['filename']) == (230 * scale, 102 * scale, 6)
storyboard = ET.parse(root / 'ios/Runner/Base.lproj/LaunchScreen.storyboard')
assert storyboard.find('.//imageView').attrib['image'] == 'BrandLaunch'
for folder in ['values', 'values-night', 'values-v31', 'values-night-v31']:
    document = ET.parse(root / f'android/app/src/main/res/{folder}/styles.xml')
    theme = document.find("style[@name='LaunchTheme']")
    assert theme is not None
    assert theme.find("item[@name='android:windowBackground']").text == '@drawable/launch_background'
for version in [26, 33]:
    document = ET.parse(root / f'android/app/src/main/res/mipmap-anydpi-v{version}/ic_launcher.xml')
    assert document.getroot().tag == 'adaptive-icon'
    assert (document.find('monochrome') is not None) == (version == 33)
assert png(root / 'assets/brand/app-icon-v1.png')[0] >= 1024
assert png(root / 'assets/brand/loading-logo-v1.png') == (1402, 616, 6)
print(json.dumps({'ios_icon_slots': len(entries), 'android_densities': 5, 'native_launch_scales': 3, 'brand_assets': 'verified'}))
