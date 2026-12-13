#!/usr/bin/env python3
"""Simulated JK BMS Bluetooth module for testing EcoSafar Drive.

Runs a Bumble GATT server that behaves like a real JK BMS:
  * "new" module (MAC 20:21:11:..): service FFE0 with TWO characteristics
    that share the UUID FFE1 - handle 0x03 write-only and handle 0x05
    read+notify. This is the layout that breaks Bluetooth libraries which
    look characteristics up by UUID only.
  * "old" module (MAC C8:47:8C:..): service FFE0 with FFE2 (write) and a
    single FFE1 (write + notify).

Command 0x97 -> device-info frame. Command 0x96 -> settings frame, then a
live cell-info frame every second (values change so the app has to keep
decoding). Any other register write gets the 20-byte acknowledgement the
real BMS sends. Frames are split into MTU-sized notifications and "AT\\r\\n"
filler is mixed in, like the real module does.

Frame bytes are real captures from syssi/esphome-jk-bms (Apache-2.0), see
jk_frames.json.

  python3 fake_jk.py --transport android-netsim --profile new
  python3 fake_jk.py --selftest            # no radio needed
"""
import argparse
import asyncio
import json
import math
import os
import struct
import sys
import time

from bumble.core import AdvertisingData
from bumble.device import Device, Peer
from bumble.gatt import Characteristic, CharacteristicValue, Service
from bumble.hci import Address

HERE = os.path.dirname(os.path.abspath(__file__))
FRAMES = {k: bytes.fromhex(v) for k, v in json.load(open(os.path.join(HERE, 'jk_frames.json'))).items() if not k.startswith('_')}

def load_register_map():
    """Write registers -> settings-frame fields, read from the app's protocol table
    (lib/bms/jk_protocol.dart), so a write can be stored and read back."""
    import re
    path = os.path.join(HERE, '..', '..', 'lib', 'bms', 'jk_protocol.dart')
    try:
        src = open(path, encoding='utf-8').read()
    except OSError:
        return {}
    num = r'(0x[0-9A-Fa-f]+|\d+)'
    m = {}
    for g in re.finditer(r"JkParam\('(\w+)',\s*'[^']*',\s*'[^']*',\s*" + num + r",\s*" + num + r",\s*" + num
                         + r",\s*" + num + r"(.*?)\),\n", src, re.S):
        key, off, _scale, _r24, r32, rest = g.groups()
        if int(r32, 0):
            m[int(r32, 0)] = ('param', key, int(off, 0), 1 if 'size: 1' in rest else 4)
    for g in re.finditer(r"JkSwitch\('(\w+)',\s*'[^']*',\s*" + num + r",\s*" + num + r",\s*" + num + r",\s*" + num, src):
        key, off, bit, _r24, r32 = g.groups()
        if int(r32, 0):
            m[int(r32, 0)] = ('switch', key, int(off, 0), int(bit, 0))
    return m


REGISTERS = load_register_map()

CMD_HDR = bytes([0xAA, 0x55, 0x90, 0xEB])
RSP_HDR = bytes([0x55, 0xAA, 0xEB, 0x90])


def log(*a):
    print(time.strftime('%H:%M:%S'), '[fake-jk]', *a, flush=True)


def crc_fix(b: bytearray) -> bytearray:
    b[299] = sum(b[:299]) & 0xFF
    return b


def cmd_frame(reg, value=0, length=0):
    f = bytearray(20)
    f[0:4] = CMD_HDR
    f[4] = reg
    f[5] = length
    f[6:10] = struct.pack('<I', value & 0xFFFFFFFF)
    f[19] = sum(f[:19]) & 0xFF
    return bytes(f)


class Pack:
    """Live state of the simulated 24S LiFePO4 pack (32S frame layout)."""

    CELLS = 24

    def __init__(self, profile):
        self.profile = profile
        self.t0 = time.time()
        self.counter = 0
        self.soc = 64.0
        if profile == 'new':
            self.dev_info = bytearray(FRAMES['DEVICE_INFO_JK02_32S_V19'])
            self.settings = bytearray(FRAMES['SETTINGS_JK02_32S_V19'])
            self.base = bytearray(FRAMES['CELL_INFO_JK02_32S_V19'])
            self.o, self.ro, self.ncell = 32, 16, 32
        else:
            self.dev_info = bytearray(FRAMES['DEVICE_INFO_JK02_24S_V10'])
            self.settings = None
            self.base = bytearray(FRAMES['CELL_INFO_JK02_24S_V10'])
            self.o, self.ro, self.ncell = 0, 0, 24
        name = b'EcoSafar-ES01'
        self.dev_info[46:62] = name + bytes(16 - len(name))
        crc_fix(self.dev_info)
        if self.settings is not None:  # the captured settings are for 16 cells: make them a 24S 305 Ah pack
            struct.pack_into('<I', self.settings, 114, self.CELLS)
            struct.pack_into('<I', self.settings, 130, 305000)
            crc_fix(self.settings)

    def cell_frame(self):
        """Builds the next 0x02 frame: 24 cells about 3.30 V, current swinging."""
        f = bytearray(self.base)
        o, ro = self.o, self.ro
        t = time.time() - self.t0
        current = -45.0 - 35.0 * math.sin(t / 6.0)  # A, discharging 10..80 A
        if os.path.exists('/tmp/fake_jk_idle'):  # the test has parked the car
            current = -1.5
        self.soc = max(5.0, self.soc - 0.002)
        cells = []
        for i in range(self.ncell):
            if i < self.CELLS:
                mv = int(3298 + 6 * math.sin(i * 1.7) + current * 0.04)
            else:
                mv = 0
            cells.append(mv)
            struct.pack_into('<H', f, 6 + 2 * i, mv)
        live = [c for c in cells if c]
        struct.pack_into('<I', f, 54 + ro, (1 << self.CELLS) - 1)  # enabled cells
        struct.pack_into('<H', f, 58 + ro, sum(live) // len(live))  # average
        struct.pack_into('<H', f, 60 + ro, max(live) - min(live))  # delta
        f[62 + ro] = cells.index(max(live))
        f[63 + ro] = cells.index(min(live))
        for i in range(self.ncell):  # balance-wire resistance
            struct.pack_into('<H', f, 64 + ro + 2 * i, 70 + (i % 5) if i < self.CELLS else 0)
        volt_mv = sum(live)
        struct.pack_into('<I', f, 118 + o, volt_mv)
        struct.pack_into('<i', f, 126 + o, int(current * 1000))
        struct.pack_into('<h', f, 130 + o, 293)  # T1 29.3 C
        struct.pack_into('<h', f, 132 + o, 301)  # T2 30.1 C
        if o:
            struct.pack_into('<h', f, 112 + o, 341)  # MOSFET 34.1 C
            struct.pack_into('<I', f, 134 + o, 0)  # no alarms
        else:
            struct.pack_into('<h', f, 134, 341)
            struct.pack_into('<H', f, 136, 0)
        f[141 + o] = int(self.soc)
        struct.pack_into('<I', f, 142 + o, int(305000 * self.soc / 100))  # remaining mAh
        struct.pack_into('<I', f, 146 + o, 305000)  # nominal mAh
        struct.pack_into('<I', f, 150 + o, 12)  # cycles
        f[158 + o] = 100  # SOH
        f[166 + o] = 1
        f[167 + o] = 1
        self.counter = (self.counter + 1) & 0xFF
        f[5] = self.counter
        return bytes(crc_fix(f))


class FakeJk:
    def __init__(self, device: Device, profile: str):
        self.device = device
        self.profile = profile
        self.pack = Pack(profile)
        self.connection = None
        self.stream_task = None
        self.writes = 0
        if profile == 'new':
            self.tx = Characteristic(
                'FFE1',
                Characteristic.Properties.WRITE_WITHOUT_RESPONSE | Characteristic.Properties.WRITE,
                Characteristic.WRITEABLE,
                CharacteristicValue(write=self.on_write),
            )
            self.rx = Characteristic(
                'FFE1',
                Characteristic.Properties.READ | Characteristic.Properties.NOTIFY,
                Characteristic.READABLE,
                b'',
            )
            chars = [self.tx, self.rx]
        else:
            ffe2 = Characteristic(
                'FFE2',
                Characteristic.Properties.WRITE_WITHOUT_RESPONSE,
                Characteristic.WRITEABLE,
                CharacteristicValue(write=self.on_write),
            )
            self.rx = self.tx = Characteristic(
                'FFE1',
                Characteristic.Properties.WRITE_WITHOUT_RESPONSE
                | Characteristic.Properties.WRITE
                | Characteristic.Properties.NOTIFY,
                Characteristic.READABLE | Characteristic.WRITEABLE,
                CharacteristicValue(write=self.on_write),
            )
            chars = [ffe2, self.rx]
        device.add_services([Service('FFE0', chars)])
        device.on('connection', self.on_connection)

    def on_connection(self, connection):
        log('connected', connection.peer_address, 'att_mtu', connection.att_mtu)
        self.connection = connection
        connection.on('disconnection', self.on_disconnection)
        connection.on('connection_att_mtu_update', lambda: log('mtu now', connection.att_mtu))

    def on_disconnection(self, reason):
        log('disconnected, reason', reason)
        self.connection = None
        if self.stream_task:
            self.stream_task.cancel()
            self.stream_task = None

    def on_write(self, connection, value):
        value = bytes(value)
        self.writes += 1
        i = value.find(CMD_HDR)
        if i < 0 or len(value) - i < 20:
            log('ignored write', value.hex())
            return
        f = value[i:i + 20]
        if sum(f[:19]) & 0xFF != f[19]:
            log('bad command checksum', f.hex())
            return
        reg = f[4]
        val = struct.unpack_from('<I', f, 6)[0]
        log(f'command reg=0x{reg:02X} len={f[5]} value={val}')
        loop = asyncio.get_event_loop()
        if reg == 0x97:
            loop.create_task(self.send_frame(bytes(self.pack.dev_info), filler=True))
        elif reg == 0x96:
            if self.stream_task is None:
                self.stream_task = loop.create_task(self.stream())
            elif self.pack.settings is not None:
                loop.create_task(self.send_frame(bytes(self.pack.settings)))  # fresh settings after a write
        else:
            self.store_setting(reg, val)
            loop.create_task(self.send_raw(cmd_frame(0xC8, value=1, length=1)))

    def store_setting(self, reg, val):
        st = self.pack.settings
        r = REGISTERS.get(reg)
        if st is None or r is None:
            log(f'write to unknown register 0x{reg:02X} acknowledged')
            return
        kind, key, off, extra = r
        if kind == 'param':
            if extra == 1:
                st[off] = val & 0xFF
            else:
                struct.pack_into('<I', st, off, val & 0xFFFFFFFF)
        elif extra == 0:
            struct.pack_into('<I', st, off, 1 if val else 0)
        else:
            st[off] = (st[off] | extra) if val else (st[off] & ~extra & 0xFF)
        crc_fix(st)
        log(f'setting {key} (register 0x{reg:02X}) stored: {val}')

    async def send_raw(self, data: bytes):
        conn = self.connection
        if conn is None:
            return
        chunk = max(20, conn.att_mtu - 3)
        for k in range(0, len(data), chunk):
            await self.device.notify_subscriber(conn, self.rx, data[k:k + chunk])
            await asyncio.sleep(0.004)

    async def send_frame(self, frame: bytes, filler=False):
        if filler:
            await self.send_raw(b'AT\r\n')
        await self.send_raw(frame)

    async def stream(self):
        try:
            await asyncio.sleep(0.15)
            if self.pack.settings is not None:
                await self.send_frame(bytes(self.pack.settings))
                log('sent settings frame')
            n = 0
            while self.connection is not None:
                await self.send_frame(self.pack.cell_frame(), filler=(n % 7 == 3))
                n += 1
                if n % 10 == 1:
                    log('streaming cell frames:', n)
                await asyncio.sleep(1.0)
        except asyncio.CancelledError:
            pass


def adv_data(name: str) -> bytes:
    return bytes(AdvertisingData([
        (AdvertisingData.FLAGS, bytes([0x06])),
        (AdvertisingData.COMPLETE_LOCAL_NAME, name.encode()),
        (AdvertisingData.INCOMPLETE_LIST_OF_16_BIT_SERVICE_CLASS_UUIDS, bytes.fromhex('e0ff')),
    ]))


async def run_radio(transport: str, profile: str, seconds: float):
    from bumble.transport import open_transport
    name = 'JK-PB2A16S20P' if profile == 'new' else 'JK-B2A24S20P'
    # Fixed static random address, so the app's saved BMS is found again after a restart.
    addr = 'F2:21:11:28:18:DD' if profile == 'new' else 'C8:47:8C:F2:7E:03'
    log('opening transport', transport)
    async with await open_transport(transport) as hci:
        device = Device.with_hci(name, Address(addr), hci.source, hci.sink)
        jk = FakeJk(device, profile)
        await device.power_on()
        log('powered on, advertising address', device.random_address)
        await device.start_advertising(auto_restart=True, advertising_data=adv_data(name))
        log('advertising as', name)
        end = time.time() + seconds
        while time.time() < end:
            await asyncio.sleep(1)
        log('done, writes received:', jk.writes)


async def selftest(profile: str):
    """Connects a Bumble central to the fake BMS over an in-memory link."""
    from bumble.controller import Controller
    from bumble.host import Host
    from bumble.link import LocalLink
    from bumble.transport.common import AsyncPipeSink

    link = LocalLink()
    c1 = Controller('C1', link=link, public_address='20:21:11:28:18:DD')
    c2 = Controller('C2', link=link, public_address='F0:F1:F2:F3:F4:F5')
    periph = Device(address=Address('20:21:11:28:18:DD'), host=Host(c1, AsyncPipeSink(c1)))
    central = Device(address=Address('F0:F1:F2:F3:F4:F5'), host=Host(c2, AsyncPipeSink(c2)))
    jk = FakeJk(periph, profile)
    await periph.power_on()
    await central.power_on()
    got = asyncio.get_running_loop().create_future()
    periph.once('connection', got.set_result)
    await periph.start_advertising(advertising_data=adv_data('JK-TEST'), advertising_interval_min=1.0)
    conn = await asyncio.wait_for(central.connect(periph.random_address), 10)
    await asyncio.wait_for(got, 5)
    peer = Peer(conn)
    await peer.discover_services()
    await peer.discover_characteristics()
    from bumble.core import UUID
    chars = [c for s in peer.services for c in s.characteristics if c.uuid == UUID('FFE1')]
    print('FFE1 characteristics:', [(hex(c.handle), hex(int(c.properties))) for c in chars])
    rx = next(c for c in chars if c.properties & Characteristic.Properties.NOTIFY)
    tx = next((c for c in chars if c is not rx and c.properties & (Characteristic.Properties.WRITE | Characteristic.Properties.WRITE_WITHOUT_RESPONSE)), rx)
    buf = bytearray()
    frames = []

    def on_notify(value):
        nonlocal buf
        value = bytes(value)
        p = value.find(RSP_HDR)
        if p >= 0:
            buf = bytearray(value[p:])
        elif buf:
            buf += value
        if len(buf) >= 300:
            fr = bytes(buf[:300])
            buf = bytearray()
            if sum(fr[:299]) & 0xFF == fr[299]:
                frames.append(fr)

    await peer.subscribe(rx, on_notify)
    await peer.write_value(tx, cmd_frame(0x97), with_response=False)
    await asyncio.sleep(1.0)
    await peer.write_value(tx, cmd_frame(0x96), with_response=False)
    await asyncio.sleep(3.5)
    types = [f[4] for f in frames]
    print('frame types received:', types)
    ok = 3 in types and 2 in types and (profile != 'new' or 1 in types)
    cell = next(f for f in frames if f[4] == 2)
    o = 32 if profile == 'new' else 0
    v = struct.unpack_from('<I', cell, 118 + o)[0] / 1000
    print('pack voltage in frame:', v)
    ok = ok and 70 < v < 85 and tx is not rx if profile == 'new' else ok
    if profile == 'new':  # write a setting, then read the settings frame back
        frames.clear()
        await peer.write_value(tx, cmd_frame(0x0C, value=150000, length=4), with_response=False)
        await asyncio.sleep(0.5)
        await peer.write_value(tx, cmd_frame(0x96), with_response=False)
        await asyncio.sleep(1.5)
        st = [f for f in frames if f[4] == 1]
        got = struct.unpack_from('<I', st[-1], 50)[0] if st else None
        print('max charge current read back:', got)
        if got != 150000:
            print('SELFTEST FAIL (setting not stored)')
            return 1
    await conn.disconnect()
    print('SELFTEST', 'PASS' if ok else 'FAIL')
    return 0 if ok else 1


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--transport', default='android-netsim')
    ap.add_argument('--profile', choices=['new', 'old'], default='new')
    ap.add_argument('--seconds', type=float, default=3600)
    ap.add_argument('--selftest', action='store_true')
    a = ap.parse_args()
    if a.selftest:
        sys.exit(asyncio.run(selftest(a.profile)))
    asyncio.run(run_radio(a.transport, a.profile, a.seconds))


if __name__ == '__main__':
    main()
