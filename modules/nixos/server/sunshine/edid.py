"""Write a 256-byte HDMI 2.1 EDID for the virtual streaming output to stdout."""

import struct
import sys


def checksum(block: bytearray) -> bytearray:
    """Set the last byte so the 128-byte block sums to zero."""
    if len(block) != 128:
        raise ValueError(len(block))
    block[127] = (-sum(block[:127])) & 0xFF
    return block


def dtd(
    pclk_khz: int,
    h_act: int,
    h_blank: int,
    v_act: int,
    v_blank: int,
    h_fp: int,
    h_sync: int,
    v_fp: int,
    v_sync: int,
    h_mm: int = 1210,
    v_mm: int = 680,
    h_pol: int = 1,
    v_pol: int = 1,
) -> bytearray:
    """Encode one 18-byte detailed timing descriptor."""
    b = bytearray(18)
    struct.pack_into("<H", b, 0, pclk_khz // 10)
    b[2] = h_act & 0xFF
    b[3] = h_blank & 0xFF
    b[4] = ((h_act >> 8) & 0xF) << 4 | ((h_blank >> 8) & 0xF)
    b[5] = v_act & 0xFF
    b[6] = v_blank & 0xFF
    b[7] = ((v_act >> 8) & 0xF) << 4 | ((v_blank >> 8) & 0xF)
    b[8] = h_fp & 0xFF
    b[9] = h_sync & 0xFF
    b[10] = ((v_fp & 0xF) << 4) | (v_sync & 0xF)
    b[11] = (
        (((h_fp >> 8) & 0x3) << 6)
        | (((h_sync >> 8) & 0x3) << 4)
        | (((v_fp >> 4) & 0x3) << 2)
        | ((v_sync >> 4) & 0x3)
    )
    b[12] = h_mm & 0xFF
    b[13] = v_mm & 0xFF
    b[14] = (((h_mm >> 8) & 0xF) << 4) | ((v_mm >> 8) & 0xF)
    b[17] = 0x18 | ((v_pol & 1) << 2) | ((h_pol & 1) << 1)
    return b

b0 = bytearray(128)
b0[0:8] = bytes([0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00])
mfg = ((ord("B") - 64) << 10) | ((ord("L") - 64) << 5) | (ord("Z") - 64)
struct.pack_into(">H", b0, 8, mfg)
struct.pack_into("<H", b0, 10, 0x0001)
struct.pack_into("<I", b0, 12, 0)
b0[16] = 1
b0[17] = 2026 - 1990
b0[18] = 1
b0[19] = 3
b0[20] = 0x80
b0[21] = 121
b0[22] = 68
b0[23] = 120
b0[24] = 0x0E

rx, ry = round(0.640 * 1024), round(0.330 * 1024)
gx, gy = round(0.300 * 1024), round(0.600 * 1024)
bx, by = round(0.150 * 1024), round(0.060 * 1024)
wx, wy = round(0.3127 * 1024), round(0.3290 * 1024)
b0[25] = ((rx & 3) << 6) | ((ry & 3) << 4) | ((gx & 3) << 2) | (gy & 3)
b0[26] = ((bx & 3) << 6) | ((by & 3) << 4) | ((wx & 3) << 2) | (wy & 3)
b0[27:35] = bytes([rx >> 2, ry >> 2, gx >> 2, gy >> 2, bx >> 2, by >> 2, wx >> 2, wy >> 2])
b0[35:38] = bytes([0x20, 0x00, 0x00])

std = [
    (1920, 3, 60),
    (1680, 0, 60),
    (1600, 3, 60),
    (1440, 0, 60),
    (1280, 0, 60),
    (1280, 3, 60),
]
for i in range(8):
    if i < len(std):
        w, ar, hz = std[i]
        b0[38 + 2 * i] = (w // 8) - 31
        b0[39 + 2 * i] = (ar << 6) | (hz - 60)
    else:
        b0[38 + 2 * i] = 0x01
        b0[39 + 2 * i] = 0x01

b0[54:72] = dtd(594000, 3840, 560, 2160, 90, 176, 88, 8, 10, h_pol=1, v_pol=1)
b0[72:90] = dtd(241500, 2560, 160, 1440, 41, 48, 32, 3, 5, h_pol=1, v_pol=0)
b0[90:108] = bytes([
    0x00, 0x00, 0x00, 0xFD, 0x00,
    24, 144,
    30, 255,
    120,
    0x00,
    0x0A, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20,
])
b0[108:126] = bytes([0x00, 0x00, 0x00, 0xFC, 0x00]) + b"Blizzard TV\n "
b0[126] = 1
checksum(b0)

b1 = bytearray(128)
b1[0] = 0x02
b1[1] = 0x03

dbc = bytearray()
vics = [97, 118, 95, 63, 16, 4]
dbc.append((2 << 5) | len(vics))
dbc.extend(vics)
audio = [0x09, 0x06, 0x05, 0x0D, 0x06, 0x05]
dbc.append((1 << 5) | len(audio))
dbc.extend(audio)
sadb = [0x0F, 0x00, 0x00]
dbc.append((4 << 5) | len(sadb))
dbc.extend(sadb)
hdmi_vsdb = [0x03, 0x0C, 0x00, 0x10, 0x00, 0x10, 0x3C]
dbc.append((3 << 5) | len(hdmi_vsdb))
dbc.extend(hdmi_vsdb)
hf_vsdb = [0xD8, 0x5D, 0xC4, 0x01, 0x78, 0x80, 0x50]
dbc.append((3 << 5) | len(hf_vsdb))
dbc.extend(hf_vsdb)
vcdb = [0x00, 0xCE]
dbc.append((7 << 5) | len(vcdb))
dbc.extend(vcdb)
col_db = [0x05, 0xC0, 0x00]
dbc.append((7 << 5) | len(col_db))
dbc.extend(col_db)
hdr_db = [0x06, 0x05, 0x01, 0x89, 0x64, 0x10]
dbc.append((7 << 5) | len(hdr_db))
dbc.extend(hdr_db)

dtd_offset = 4 + len(dbc)
b1[2] = dtd_offset
b1[3] = 0xF1
b1[4:dtd_offset] = dbc

pos = dtd_offset
extra_dtds = [
    dtd(497760, 2560, 160, 1440, 85, 48, 32, 3, 5, h_pol=1, v_pol=0),
    dtd(568720, 2560, 80, 1440, 56, 8, 48, 16, 8, h_pol=1, v_pol=0),
    dtd(297000, 1920, 280, 1080, 45, 88, 44, 4, 5, h_pol=1, v_pol=1),
]
for d in extra_dtds:
    if pos + 18 <= 127:
        b1[pos : pos + 18] = d
        pos += 18
checksum(b1)

sys.stdout.buffer.write(b0 + b1)
