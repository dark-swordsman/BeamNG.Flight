"""The microphone (#155): 16-bit mono sound in 20 ms blocks, and mu-law, the codec voice goes out in.

BeamNG.Earth's Python has no sound module (standard library only, docs/feature-specs/companion.md), and the game's UI
can't open a microphone (docs/quirks/game-ui.md), so the companion opens it through the system's own sound library
with ctypes:
- Linux: PulseAudio's simple API (libpulse-simple.so.0), which PipeWire also provides: on nearly every desktop.
- Windows: the waveIn API of winmm.dll, part of Windows. LATER: written from Microsoft's documentation but not yet
  run on Windows (both test machines run Linux, 2026-12-15): check it on the first Windows test.
Each opens the default input; picking another is LATER (a second user who needs it).

Mic(rate) opens it, read() returns the next block (blocking until it's there), close() lets it go. Opening fails with
MicError and a reason the game can show.

mu-law (ITU-T G.711): each 16-bit sample in one byte, finer steps for quiet sounds; 8 kHz mono is 8 KB/s, a phone's
quality, which the radio's band (300-2700 Hz) doesn't exceed. Decoded in the UI (radio/voice.js).
"""

import ctypes
import ctypes.util
import sys

BLOCK_S = 0.02   # one voice frame's sound


class MicError(Exception):
    pass


# ---- mu-law (G.711) ------------------------------------------------------------------------------------

_BIAS, _CLIP = 0x84, 32635


def _ulaw(sample):
    sign = 0x80 if sample < 0 else 0
    s = min(-sample if sign else sample, _CLIP) + _BIAS
    exp = min(7, max(0, (s >> 7).bit_length() - 1))
    return ~(sign | (exp << 4) | ((s >> (exp + 3)) & 0x0F)) & 0xFF


# indexed by the sample as an unsigned 16-bit number (memoryview "H")
_ENCODE = bytes(_ulaw(u - 65536 if u >= 32768 else u) for u in range(65536))


def ulaw_encode(pcm):
    """16-bit native-endian mono samples (bytes) -> mu-law bytes, one a sample."""
    return bytes(_ENCODE[u] for u in memoryview(pcm).cast("H"))


def ulaw_decode_sample(b):
    """One mu-law byte -> its 16-bit sample (tests and dev tools; the UI has its own)."""
    b = ~b & 0xFF
    s = (((b & 0x0F) << 3) + _BIAS) << ((b >> 4) & 7)
    return _BIAS - s if b & 0x80 else s - _BIAS


# ---- Linux: PulseAudio's simple API --------------------------------------------------------------------

class _PaSampleSpec(ctypes.Structure):
    _fields_ = [("format", ctypes.c_int), ("rate", ctypes.c_uint32), ("channels", ctypes.c_uint8)]


class _PaBufferAttr(ctypes.Structure):
    _fields_ = [(n, ctypes.c_uint32) for n in ("maxlength", "tlength", "prebuf", "minreq", "fragsize")]


_PA_STREAM_RECORD = 2
_PA_SAMPLE_S16NE = 3 if sys.byteorder == "little" else 4   # PA_SAMPLE_S16LE / S16BE
_PA_DEFAULT = 0xFFFFFFFF                                   # (uint32_t) -1: the server's choice


class _PulseMic:
    def __init__(self, rate):
        name = ctypes.util.find_library("pulse-simple") or "libpulse-simple.so.0"
        try:
            self.lib = lib = ctypes.CDLL(name)
        except OSError as e:
            raise MicError(f"no PulseAudio / PipeWire sound library ({e})")
        lib.pa_simple_new.restype = ctypes.c_void_p
        lib.pa_simple_new.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_int, ctypes.c_char_p,
                                      ctypes.c_char_p, ctypes.POINTER(_PaSampleSpec), ctypes.c_void_p,
                                      ctypes.POINTER(_PaBufferAttr), ctypes.POINTER(ctypes.c_int)]
        lib.pa_simple_read.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_size_t, ctypes.POINTER(ctypes.c_int)]
        lib.pa_simple_get_latency.restype = ctypes.c_uint64
        lib.pa_simple_get_latency.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_int)]
        lib.pa_simple_free.argtypes = [ctypes.c_void_p]
        self.block = int(rate * BLOCK_S) * 2
        spec = _PaSampleSpec(_PA_SAMPLE_S16NE, rate, 1)
        # fragsize one block: the server hands sound over every 20 ms rather than in its default (larger) pieces
        attr = _PaBufferAttr(_PA_DEFAULT, _PA_DEFAULT, _PA_DEFAULT, _PA_DEFAULT, self.block)
        err = ctypes.c_int(0)
        self.pa = lib.pa_simple_new(None, b"BeamNG.Flight", _PA_STREAM_RECORD, None, b"Push to talk",
                                    ctypes.byref(spec), None, ctypes.byref(attr), ctypes.byref(err))
        if not self.pa:
            raise MicError(f"can't open the microphone (PulseAudio error {err.value}: {self._strerror(err.value)})")
        self.buf = ctypes.create_string_buffer(self.block)

    def _strerror(self, code):
        try:
            pulse = ctypes.CDLL(ctypes.util.find_library("pulse") or "libpulse.so.0")
            pulse.pa_strerror.restype = ctypes.c_char_p
            return (pulse.pa_strerror(code) or b"?").decode(errors="replace")
        except OSError:
            return "?"

    def read(self):
        err = ctypes.c_int(0)
        if self.lib.pa_simple_read(self.pa, self.buf, self.block, ctypes.byref(err)) < 0:
            raise MicError(f"microphone read failed (PulseAudio error {err.value}: {self._strerror(err.value)})")
        return self.buf.raw

    def latency_s(self):
        """How long sound waits in the sound server before read() gets it (the delay measurement)."""
        err = ctypes.c_int(0)
        return self.lib.pa_simple_get_latency(self.pa, ctypes.byref(err)) / 1e6

    def close(self):
        if self.pa:
            self.lib.pa_simple_free(self.pa)
            self.pa = None


# ---- Windows: waveIn (winmm.dll) -----------------------------------------------------------------------

class _WaveFormatEx(ctypes.Structure):
    _fields_ = [("wFormatTag", ctypes.c_uint16), ("nChannels", ctypes.c_uint16),
                ("nSamplesPerSec", ctypes.c_uint32), ("nAvgBytesPerSec", ctypes.c_uint32),
                ("nBlockAlign", ctypes.c_uint16), ("wBitsPerSample", ctypes.c_uint16), ("cbSize", ctypes.c_uint16)]


class _WaveHdr(ctypes.Structure):
    pass


_WaveHdr._fields_ = [("lpData", ctypes.c_void_p), ("dwBufferLength", ctypes.c_uint32),
                     ("dwBytesRecorded", ctypes.c_uint32), ("dwUser", ctypes.c_size_t),
                     ("dwFlags", ctypes.c_uint32), ("dwLoops", ctypes.c_uint32),
                     ("lpNext", ctypes.POINTER(_WaveHdr)), ("reserved", ctypes.c_size_t)]

_WAVE_MAPPER = 0xFFFFFFFF      # the default input
_CALLBACK_EVENT = 0x00050000
_WHDR_DONE = 0x00000001
_WAVE_BUFFERS = 4              # blocks queued with the driver: 80 ms, so a late read loses nothing
_WAIT_MS = 500                 # a block not filled in this long: the device stopped


class _WaveInMic:
    def __init__(self, rate):
        self.winmm = winmm = ctypes.WinDLL("winmm")
        self.k32 = k32 = ctypes.WinDLL("kernel32")
        k32.CreateEventW.restype = ctypes.c_void_p
        k32.WaitForSingleObject.argtypes = [ctypes.c_void_p, ctypes.c_uint32]
        k32.CloseHandle.argtypes = [ctypes.c_void_p]
        winmm.waveInOpen.argtypes = [ctypes.POINTER(ctypes.c_void_p), ctypes.c_uint, ctypes.POINTER(_WaveFormatEx),
                                     ctypes.c_size_t, ctypes.c_size_t, ctypes.c_uint32]
        for f in ("waveInPrepareHeader", "waveInAddBuffer", "waveInUnprepareHeader"):
            getattr(winmm, f).argtypes = [ctypes.c_void_p, ctypes.POINTER(_WaveHdr), ctypes.c_uint]
        for f in ("waveInStart", "waveInReset", "waveInClose"):
            getattr(winmm, f).argtypes = [ctypes.c_void_p]
        self.block = int(rate * BLOCK_S) * 2
        fmt = _WaveFormatEx(1, 1, rate, rate * 2, 2, 16, 0)   # PCM, mono, 16-bit
        self.event = k32.CreateEventW(None, False, False, None)
        self.h = ctypes.c_void_p()
        res = winmm.waveInOpen(ctypes.byref(self.h), _WAVE_MAPPER, ctypes.byref(fmt), self.event, 0, _CALLBACK_EVENT)
        if res != 0:
            k32.CloseHandle(self.event)
            raise MicError(f"can't open the microphone (waveIn error {res})")
        self.bufs = [ctypes.create_string_buffer(self.block) for _ in range(_WAVE_BUFFERS)]
        self.hdrs = [_WaveHdr() for _ in range(_WAVE_BUFFERS)]
        for buf, hdr in zip(self.bufs, self.hdrs):
            hdr.lpData, hdr.dwBufferLength = ctypes.cast(buf, ctypes.c_void_p), self.block
            winmm.waveInPrepareHeader(self.h, ctypes.byref(hdr), ctypes.sizeof(hdr))
            winmm.waveInAddBuffer(self.h, ctypes.byref(hdr), ctypes.sizeof(hdr))
        self.next = 0
        winmm.waveInStart(self.h)

    def read(self):
        hdr = self.hdrs[self.next]
        waited = 0
        while not hdr.dwFlags & _WHDR_DONE:   # (each pass waits up to 20 ms; capped at _WAIT_MS in all)
            if waited >= _WAIT_MS:
                raise MicError("the microphone stopped sending sound")
            self.k32.WaitForSingleObject(self.event, 20)
            waited += 20
        data = ctypes.string_at(self.bufs[self.next], hdr.dwBytesRecorded)
        hdr.dwFlags &= ~_WHDR_DONE
        self.winmm.waveInAddBuffer(self.h, ctypes.byref(hdr), ctypes.sizeof(hdr))
        self.next = (self.next + 1) % _WAVE_BUFFERS
        return data.ljust(self.block, b"\0")

    def latency_s(self):
        return None

    def close(self):
        if not self.h:
            return
        self.winmm.waveInReset(self.h)   # (hands back every queued block, so they can be unprepared)
        for hdr in self.hdrs:
            self.winmm.waveInUnprepareHeader(self.h, ctypes.byref(hdr), ctypes.sizeof(hdr))
        self.winmm.waveInClose(self.h)
        self.k32.CloseHandle(self.event)
        self.h = None


def Mic(rate=8000):
    """The default microphone, open: .read() -> next 20 ms of 16-bit samples, .latency_s(), .close()."""
    if sys.platform == "win32":
        return _WaveInMic(rate)
    if sys.platform.startswith("linux"):
        return _PulseMic(rate)
    raise MicError(f"no microphone support on {sys.platform} yet")
