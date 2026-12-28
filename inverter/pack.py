"""Packs the compiled firmware (pio run -d inverter), for the plain ESP32 and for the ESP32-S3 (names with S3):
out/EcoInverter-full.bin    everything, to flash a new board over USB at address 0x0
out/EcoInverter-update.bin  only the program, to update a box over Wi-Fi
and puts both into the phone app (android/app/src/main/assets), which can do either."""
import pathlib, re, sys

HERE = pathlib.Path(__file__).resolve().parent
core = next(iter(pathlib.Path(p) for p in [*sys.argv[1:], pathlib.Path.home() / '.platformio'] if pathlib.Path(p, 'packages').exists()), None)
boot_app0 = core / 'packages/framework-arduinoespressif32/tools/partitions/boot_app0.bin'
out, assets = HERE / 'out', HERE / 'android/app/src/main/assets'
out.mkdir(exist_ok=True)
assets.mkdir(parents=True, exist_ok=True)
version = re.search(r'VERSION = "(.*?)"', (HERE / 'EcoInverter/EcoInverter.ino').read_text())[1]
(assets / 'firmware.txt').write_text(version)

for chip, name, number, boot in [('esp32', 'EcoInverter', 0, 0x1000), ('esp32s3', 'EcoInverter-S3', 9, 0)]:
    build = HERE / '.pio/build' / ('esp32dev' if chip == 'esp32' else chip)
    full = bytearray()
    for at, part in [(boot, build / 'bootloader.bin'), (0x8000, build / 'partitions.bin'), (0xE000, boot_app0), (0x10000, build / 'firmware.bin')]:
        data = part.read_bytes()
        assert len(full) <= at, f'{part.name} does not fit'
        full += b'\xff' * (at - len(full)) + data
    program = (build / 'firmware.bin').read_bytes()
    for image in (full[boot:], program):
        assert image[0] == 0xE9 and image[12] == number, f'not a program for the {chip}'
    assert len(program) < 0x1E0000, 'too large for its half of the memory'
    (out / f'{name}-full.bin').write_bytes(full)
    (out / f'{name}-update.bin').write_bytes(program)
    (assets / f'{chip}-start.bin').write_bytes(full[:0x10000])
    (assets / f'{chip}.bin').write_bytes(program)
    print(f'{chip} {version}: update {len(program):,} bytes, {100 * len(program) // 0x1E0000} % of its place; full {len(full):,} bytes')
