"""Runs the built disk in VICE a frame at a time, gives it input and keeps
its pictures.

VICE's binary monitor stops the machine at key_frame, once in every frame:
there the keys, the mouse's button and its movement are written over what
the kernel has just read, and the picture is taken. So no frame is missed,
however long one takes here. (Two runs of a clip may differ by some frames:
when the desktop is up is seen by the clock.)

VICE gets a copy of the disk; the one in build is not written to.
"""
import os
import re
import shutil
import socket
import struct
import subprocess
import tempfile
import time
from contextlib import contextmanager
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
BUILD = ROOT / 'build'

# The monitor's commands, and its answer when the machine stops.
MEMORY_GET, MEMORY_SET, CHECKPOINT_SET = 0x01, 0x02, 0x12
DISPLAY_GET, PALETTE_GET, RESUME = 0x84, 0x91, 0xAA
STOPPED = 0x62
RAM, IO = 1, 3                  # its banks

SCREEN = 0xC000                 # 40 by 25; the codes are ASCII, + 128 reversed
SPRITES = 0xD000
SPRITE_X0, SPRITE_Y0 = 24, 50   # the screen's top left for sprites

# Keys by their numbers in the matrix, row * 8 + column.
KEYS = dict(RETURN=1, DOWN=7, W=9, A=10, S=13, SHIFT=15, D=18, SPACE=60)

CUT_HEAD, CUT_TAIL = 30, 10     # the frames of a cut that stay
MARGIN = 24                     # taken round the screen; crop() trims it


class ClipError(Exception):
    pass


def vice_program(name):
    home = os.environ.get('VICE_HOME')
    for folder in ([home] if home else []) + [r'C:\GTK3VICE-3.8-win64\bin']:
        path = Path(folder) / (name + '.exe')
        if path.exists():
            return str(path)
    path = shutil.which(name)
    if not path:
        raise ClipError(f'{name} not found: set VICE_HOME to the folder it is in')
    return path


class Vice:
    """The machine: a context, that ends VICE when it is left."""

    def __init__(self, without=()):
        """without: the files to delete from the copy of the disk."""
        disk = BUILD / 'sixtyfour64.d64'
        labels = BUILD / 'system.lbl'
        for path in disk, labels:
            if not path.exists():
                raise ClipError(f'{path} is not there: run build.ps1 first')
        self.labels = {name: int(address, 16) for address, name in
                       re.findall(r'al (\w+) \.(\S+)', labels.read_text())}
        self.frames = []        # (size, pixels), one a frame
        self.recording = False
        self.keys = set()
        self.button = 0
        self.move = (0, 0)
        self.request = 0
        self.stops = 0
        self.process = self.socket = None
        self.folder = tempfile.TemporaryDirectory(
            prefix='sixtyfour-record-', ignore_cleanup_errors=True)
        try:
            self._start(disk, without)
        except BaseException:
            self.close()
            raise

    def _start(self, disk, without):
        copy = Path(self.folder.name) / 'play.d64'
        shutil.copyfile(disk, copy)
        for name in without:    # one that is not there is no error
            subprocess.run([vice_program('c1541'), '-attach', str(copy),
                            '-delete', name], stdout=subprocess.DEVNULL,
                           stderr=subprocess.DEVNULL)
        with socket.socket() as free:
            free.bind(('127.0.0.1', 0))
            port = free.getsockname()[1]
        self.process = subprocess.Popen(
            [vice_program('x64sc'), '-default', '-warp', '-sounddev', 'dummy',
             '-controlport1device', '3', '-binarymonitor',
             '-binarymonitoraddress', f'ip4://127.0.0.1:{port}',
             '-autostart', str(copy)],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        end = time.time() + 20
        while True:
            try:
                self.socket = socket.create_connection(('127.0.0.1', port), 1)
                break
            except OSError:
                if time.time() > end:
                    raise ClipError('VICE does not answer') from None
                time.sleep(0.2)
        self.socket.settimeout(15)
        self.socket.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        self.answers = self.socket.makefile('rb')

        # The desktop is there when its drive's icon is.
        end = time.time() + 60
        while '#8' not in self.text():
            if time.time() > end:
                raise ClipError('the desktop does not come up')
            self.command(RESUME)
            time.sleep(0.5)
        stop = self.labels['key_frame']
        self.command(CHECKPOINT_SET, struct.pack('<HHBBBB', stop, stop, 1, 1, 4, 0))
        self.wait(100)

    def __enter__(self):
        return self

    def __exit__(self, *_):
        self.close()

    def close(self):
        if self.socket:
            self.socket.close()
        if self.process:
            self.process.kill()
            self.process.wait()
        self.folder.cleanup()

    # The monitor

    def _answer(self):
        head = self.answers.read(12)
        if len(head) < 12:
            raise ClipError('VICE has gone')
        size, kind, error, request = struct.unpack('<IBBI', head[2:])
        body = self.answers.read(size)
        if kind == STOPPED:
            self.stops += 1
        return error, request, body

    def command(self, number, body=b''):
        self.request += 1
        self.socket.sendall(struct.pack('<BBIIB', 2, 2, len(body),
                                        self.request, number) + body)
        while True:             # an answer's type may differ from the command
            error, request, answer = self._answer()
            if request == self.request:
                if error:
                    raise ClipError(f'monitor command {number:#x}: error {error:#x}')
                return answer

    def read(self, address, size, bank=RAM):
        return self.command(MEMORY_GET, struct.pack(
            '<BHHBH', 0, address, address + size - 1, 0, bank))[2:]

    def write(self, name, values):
        address = self.labels[name]
        self.command(MEMORY_SET, struct.pack(
            '<BHHBH', 0, address, address + len(values) - 1, 0, RAM) + bytes(values))

    # Frames

    def frame(self):
        """Runs one frame, with the keys, the button and the movement set."""
        self.stops = 0
        self.command(RESUME)
        while not self.stops:
            self._answer()
        matrix = [0] * 8
        for key in self.keys:
            matrix[key >> 3] |= 1 << (key & 7)
        self.write('matrix', matrix)
        self.write('modifiers', [KEYS['SHIFT'] in self.keys])
        self.write('buttons', [self.button])
        self.write('move_x', [step & 255 for step in self.move])  # and move_y
        self.move = (0, 0)
        if self.recording:
            self.frames.append(self.picture())

    def wait(self, frames):
        for _ in range(frames):
            self.frame()

    def picture(self):
        answer = self.command(DISPLAY_GET, b'\1\0')
        size = struct.unpack('<I', answer[:4])[0]
        width, height, x, y, inner_width, inner_height = struct.unpack(
            '<6H', answer[4:16])
        pixels = answer[len(answer) - width * height:]
        image = Image.frombytes('P', (width, height), pixels).crop(
            (x - MARGIN, y - MARGIN, x + inner_width + MARGIN, y + inner_height + MARGIN))
        return image.size, image.tobytes()

    def palette(self):
        answer = self.command(PALETTE_GET, b'\1')
        colors, at = [], 2
        for _ in range(struct.unpack('<H', answer[:2])[0]):
            colors += answer[at + 1:at + 4]
            at += 1 + answer[at]
        return colors

    @contextmanager
    def cut(self):
        """Leaves out what is recorded in it, but for its ends: a load."""
        start = len(self.frames)
        yield
        end = len(self.frames)
        if end - start > CUT_HEAD + CUT_TAIL:
            del self.frames[start + CUT_HEAD:end - CUT_TAIL]

    # What is on the screen

    def rows(self):
        """The 25 rows: each its text, and whether each cell is reversed."""
        codes = self.read(SCREEN, 1000)
        return [(''.join(chr(c & 127) if 32 <= c & 127 < 127 else '.' for c in row),
                 [c > 127 for c in row])
                for row in (codes[at:at + 40] for at in range(0, 1000, 40))]

    def text(self):
        return '\n'.join(text for text, _ in self.rows())

    def wait_for(self, words, frames=1500):
        for _ in range(0, frames, 5):
            self.wait(5)
            if words.upper() in self.text().upper():
                return
        raise ClipError(f'"{words}" does not come up. The screen:\n{self.text()}')

    # Input

    def press(self, *keys, down=3, up=9):
        self.keys = {KEYS[key] for key in keys}
        self.wait(down)
        self.keys = set()
        self.wait(up)

    def pointer(self):
        """Where the pointer is on the screen, in pixels."""
        sprites = self.read(SPRITES, 17, IO)
        return (sprites[0] + (sprites[16] & 1) * 256 - SPRITE_X0,
                sprites[1] - SPRITE_Y0)

    def glide(self, x, y, frames=35):
        """Moves the pointer there, slower at both ends."""
        x0, y0 = self.pointer()
        for n in range(1, frames + 12):         # some more, to arrive
            part = min(n / frames, 1)
            part = part * part * (3 - 2 * part)
            at_x, at_y = self.pointer()
            self.move = tuple(max(-20, min(20, round(step))) for step in
                              (x0 + (x - x0) * part - at_x, y0 + (y - y0) * part - at_y))
            self.frame()

    def click(self, times=1):
        for _ in range(times):
            self.button = 1
            self.wait(4)
            self.button = 0
            self.wait(5)

    # The desktop

    def open_filer(self):
        """Double-clicks the drive's icon and waits for its files."""
        self.glide(292, 20)
        self.wait(4)
        self.click(2)
        with self.cut():
            self.wait_for('APPEARANCE')
        self.wait(40)

    def _steps_to(self, name):
        """How many rows below FILER's selected file this one is, or None
        when one of them is not in sight. The selected row is the one that
        is not as most are."""
        rows = self.rows()[3:17]
        names = [text[3:20].strip() for text, _ in rows]
        on = [sum(cells[3:20]) > 8 for _, cells in rows]
        most = sum(on) > len(on) // 2
        if name not in names or (not most) not in on:
            return None
        return names.index(name) - on.index(not most)

    def start(self, name):
        """Goes to a file in FILER's list and starts it; the wait for it is
        the clip's (cut, wait_for)."""
        self.keys = {KEYS['DOWN']}              # held until it is in sight,
        for _ in range(200):
            if self._steps_to(name) is not None:
                break
            self.wait(2)
        self.keys = set()
        self.wait(25)                           # (repeats still in the queue)
        for _ in range(30):                     # then a row at a time
            steps = self._steps_to(name)
            if steps == 0:
                break
            if steps is not None and steps < 0:
                self.press('SHIFT', 'DOWN')
            else:
                self.press('DOWN')
        else:
            raise ClipError(f'{name} is not reached. The screen:\n{self.text()}')
        self.wait(25)
        self.glide(294, 176, 30)                # out of the way
        self.press('SPACE')
