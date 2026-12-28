"""Packs the compiled firmware (pio run -d inverter):
out/EcoInverter-full.bin    everything, to flash a new ESP32 over USB at address 0x0
out/EcoInverter-update.bin  only the program, to update a box over Wi-Fi
and puts the update into the phone app (android/app/src/main/assets)."""
import pathlib, re, shutil, sys

HERE = pathlib.Path(__file__).resolve().parent
BUILD = HERE / '.pio' / 'build' / 'esp32dev'
core = next(iter(pathlib.Path(p) for p in [*sys.argv[1:], pathlib.Path.home() / '.platformio'] if pathlib.Path(p, 'packages').exists()), None)
boot_app0 = core / 'packages/framework-arduinoespressif32/tools/partitions/boot_app0.bin'

full = bytearray()
for at, part in [(0x1000, BUILD / 'bootloader.bin'), (0x8000, BUILD / 'partitions.bin'), (0xE000, boot_app0), (0x10000, BUILD / 'firmware.bin')]:
    data = part.read_bytes()
    assert len(full) <= at, f'{part.name} does not fit'
    full += b'\xff' * (at - len(full)) + data
program = (BUILD / 'firmware.bin').read_bytes()
assert full[0x1000] == program[0] == 0xE9 and len(program) < 0x1E0000, 'not a program for the ESP32, or too large for its half of the memory'

out, assets = HERE / 'out', HERE / 'android/app/src/main/assets'
out.mkdir(exist_ok=True)
assets.mkdir(parents=True, exist_ok=True)
(out / 'EcoInverter-full.bin').write_bytes(full)
shutil.copy(BUILD / 'firmware.bin', out / 'EcoInverter-update.bin')
shutil.copy(BUILD / 'firmware.bin', assets / 'firmware.bin')
version = re.search(r'VERSION = "(.*?)"', (HERE / 'EcoInverter/EcoInverter.ino').read_text())[1]
(assets / 'firmware.txt').write_text(version)
print(f'version {version}: update {len(program):,} bytes, {100 * len(program) // 0x1E0000} % of its place; full {len(full):,} bytes')
