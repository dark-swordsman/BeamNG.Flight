#!/usr/bin/env python3
"""Build the speech engine's pronunciation table (#95): lua/ge/extensions/beamngFlight/data/pronounce.lua
(gitignored; tools/release.sh builds it for each release, after the airport data, whose names it reads).

    python3 tools/build_speech.py

Words: tools/speech_words.txt (the ATIS vocabulary) and every word of the names of airports that have a weather
frequency (data/airports.tsv, tools/build_airports.py). For each word, native espeak-ng (the system's libespeak-ng,
through ctypes; only on the machine that builds a release, never shipped) speaks it inside a carrier sentence, "say
WORD again", with the ATIS voice (dev/voice/atis1, 150 words a minute): its phonemes, with their stress marks, and
how long each lasts there (in the middle of a phrase, not at its end). The game joins words and adds the phrase-level
timing itself (speechtext.lua); this also measures the two numbers it needs from espeak:
- finalStretch: how much longer the end of a word is at the end of a phrase ("say WORD." against "say WORD again"),
  from its last vowel on, the median over the vocabulary;
- commaPause: the pause a comma makes, in samples.
espeak-ng is GPL-3; what it writes here is its output (pronunciations), judged fine to ship (dark, 2026-12-09, #95).

Format: a Lua file returning { version, fs, rate, finalStretch, commaPause, words = { [word] = "ph dur ph dur ..." } },
phonemes in espeak's names (stress marks ' and , in front), durations in samples at fs.
"""
import ctypes
import os
import re
import shutil
import statistics
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
WORDS = os.path.join(HERE, "speech_words.txt")
AIRPORTS = os.path.join(REPO, "lua", "ge", "extensions", "beamngFlight", "data", "airports.tsv")
OUT = os.path.join(REPO, "lua", "ge", "extensions", "beamngFlight", "data", "pronounce.lua")
VOICE = os.path.join(REPO, "dev", "voice", "atis1")
RATE = 150            # words a minute (docs/feature-specs/atis.md)
FORMAT_VERSION = 1
WX_KINDS = {"ATIS", "D-ATIS", "ATIS DEP", "AWOS", "AWOS-3", "ASOS", "WX ASOS"}   # (as radio.lua's KINDS)
CONSONANTS = {"p", "b", "t", "d", "k", "g", "f", "v", "T", "D", "s", "z", "S", "Z", "h", "m", "n", "N", "l", "r",
              "w", "j", "tS", "dZ", "t#", "?", "r-", "l/", "n-", "m-", "x", "C"}


def words_of(text):
    """The words of a text as the game splits them (speechtext.lua): lower case, letters and apostrophes; hyphens,
    digits and everything else split."""
    return re.findall(r"[a-z']+", text.lower().replace("’", "'"))


def vocabulary():
    out = []
    for line in open(WORDS, encoding="utf-8"):
        line = line.split("#", 1)[0].strip()
        if line:
            out += words_of(line)
    return out


def airport_words():
    if not os.path.exists(AIRPORTS):
        sys.exit(f"{os.path.relpath(AIRPORTS, REPO)} missing: run tools/build_airports.py first")
    names, wx, cur = {}, set(), None
    for line in open(AIRPORTS, encoding="utf-8"):
        t = line.rstrip("\n").split("\t")
        if t[0] == "A" and len(t) > 3:
            cur = t[1]
            names[cur] = t[3]
        elif t[0] == "F" and cur and any(x in WX_KINDS for x in t[1:]):
            wx.add(cur)
    out = []
    for a in wx:
        out += words_of(names.get(a, ""))
    return out, len(wx)


class Event(ctypes.Structure):   # espeak_EVENT (speak_lib.h, 1.52)
    class Id(ctypes.Union):
        _fields_ = [("number", ctypes.c_int), ("name", ctypes.c_char_p), ("string", ctypes.c_char * 8)]
    _fields_ = [("type", ctypes.c_int), ("unique_identifier", ctypes.c_uint), ("text_position", ctypes.c_int),
                ("length", ctypes.c_int), ("audio_position", ctypes.c_int), ("sample", ctypes.c_int),
                ("user_data", ctypes.c_void_p), ("id", Id)]


EV_END, EV_WORD, EV_PHONEME = 0, 1, 7   # (0 = list terminated)
CALLBACK = ctypes.CFUNCTYPE(ctypes.c_int, ctypes.POINTER(ctypes.c_short), ctypes.c_int, ctypes.POINTER(Event))


class Espeak:
    """libespeak-ng with the ATIS voice: say(text) -> (events [(kind, sample, text_pos, name)], total samples)."""

    def __init__(self, data_dir):
        self.lib = ctypes.CDLL("libespeak-ng.so.1")
        self.events, self.total = [], 0

        def cb(wav, n, ev):
            if wav and n > 0:
                self.total += n
            i = 0
            while ev and ev[i].type != 0 and i < 10000:   # (bounded: a list ends with type 0)
                e = ev[i]
                if e.type == EV_PHONEME:
                    self.events.append(("P", e.sample, e.text_position, e.id.string.decode("ascii", "replace")))
                elif e.type == EV_WORD:
                    self.events.append(("W", e.sample, e.text_position, None))
                i += 1
            return 0
        self._cb = CALLBACK(cb)
        rate = self.lib.espeak_Initialize(2, 0, data_dir.encode(), 1)   # synchronous, phoneme events
        if rate != 22050:
            sys.exit(f"espeak-ng: unexpected sample rate {rate}")
        self.fs = rate
        self.lib.espeak_SetSynthCallback(self._cb)
        if self.lib.espeak_SetVoiceByName(b"en-us+atis1") != 0:
            sys.exit("espeak-ng: no voice en-us+atis1")
        self.lib.espeak_SetParameter(1, RATE, 0)   # espeakRATE

    def say(self, text):
        self.events, self.total = [], 0
        b = text.encode("utf-8")
        self.lib.espeak_Synth(b, len(b) + 1, 0, 1, 0, 1, None, None)   # POS_CHARACTER, espeakCHARS_UTF8
        self.lib.espeak_Synchronize()
        return self.events, self.total


def word_phonemes(events, total, start, end):
    """[(name, duration)] of the phonemes of the words whose text starts within [start, end) (1-based positions)."""
    out, inside = [], False
    for i, (kind, sample, pos, name) in enumerate(events):
        if kind == "W":
            inside = start <= pos < end
            continue
        if not inside or name.startswith("_"):
            continue
        nxt = next((e[1] for e in events[i + 1:] if e[1] > sample or e[0] == "P"), total)
        if name == ";" and out:   # (a short tail of a word-final i: part of that vowel)
            out[-1] = (out[-1][0], out[-1][1] + max(0, nxt - sample))
            continue
        out.append((name, max(0, nxt - sample)))
    return out


def tail_from_last_vowel(phs):
    for i in range(len(phs) - 1, -1, -1):
        if phs[i][0].lstrip("',") not in CONSONANTS:
            return sum(d for _, d in phs[i:])
    return sum(d for _, d in phs)


def main():
    if shutil.which("espeak-ng") is None:
        sys.exit("espeak-ng not installed (needed to build the pronunciation table)")
    ver = subprocess.run(["espeak-ng", "--version"], capture_output=True, text=True).stdout
    m = re.search(r"Data at: (.*)$", ver.strip())
    if not m:
        sys.exit("espeak-ng --version: no data folder in " + ver)
    vocab = vocabulary()
    names, n_airports = airport_words()
    words = sorted(set(vocab) | set(names))
    with tempfile.TemporaryDirectory() as tmp:
        # a private copy of espeak's data with our voice added (espeak-ng finds variants only in its data folder)
        shutil.copytree(m.group(1), os.path.join(tmp, "espeak-ng-data"))
        shutil.copy(VOICE, os.path.join(tmp, "espeak-ng-data", "voices", "!v", "atis1"))
        es = Espeak(tmp)
        table, stretch, used, failed = {}, [], set(), []
        for w in words:
            ev, total = es.say(f"say {w} again")
            phs = word_phonemes(ev, total, 5, 5 + len(w))
            if not phs:
                failed.append(w)
                continue
            table[w] = phs
            used.update(p.lstrip("',") for p, _ in phs)
            if w in vocab and len(stretch) < 400:
                ev2, total2 = es.say(f"say {w}.")
                fin = word_phonemes(ev2, total2, 5, 5 + len(w))
                a, b = tail_from_last_vowel(phs), tail_from_last_vowel(fin)
                if a > 0 and b > 0:
                    stretch.append(b / a)
        # the comma's pause: the pause phonemes between "one" and "two"
        ev, total = es.say("one, two")
        starts = [i for i, e in enumerate(ev) if e[0] == "W"]
        comma = 0
        if len(starts) >= 2:
            seg = ev[starts[0]:starts[1] + 1]
            for i, (kind, sample, pos, name) in enumerate(seg):
                if kind == "P" and name.startswith("_"):
                    nxt = next((e[1] for e in ev[starts[0] + i + 1:] if e[1] > sample), total)
                    comma += nxt - sample
        fs = es.fs
    final_stretch = statistics.median(stretch) if stretch else 1.0
    lines = [f"-- Generated by tools/build_speech.py (#95); gitignored. {len(table)} words: the ATIS vocabulary and the names",
             f"-- of {n_airports} airports with a weather frequency. espeak-ng's pronunciations, atis1 voice, {RATE} words a minute.",
             "return {",
             f"  version = {FORMAT_VERSION}, fs = {fs}, rate = {RATE},",
             f"  finalStretch = {final_stretch:.3f}, commaPause = {comma},",
             "  words = {"]
    for w in sorted(table):
        lines.append("    [%s] = %s," % (lua_str(w), lua_str(" ".join(f"{p} {d}" for p, d in table[w]))))
    lines += ["  },", "}"]
    open(OUT, "w", encoding="utf-8").write("\n".join(lines) + "\n")
    print(f"{len(table)} words -> {os.path.relpath(OUT, REPO)} ({os.path.getsize(OUT) // 1024} KB); "
          f"finalStretch {final_stretch:.3f} over {len(stretch)} words, commaPause {comma} samples "
          f"({comma / fs * 1000:.0f} ms); phonemes used: {' '.join(sorted(used))}")
    if failed:
        print(f"no phonemes for {len(failed)} words: {' '.join(failed[:20])}")


def lua_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


if __name__ == "__main__":
    main()
