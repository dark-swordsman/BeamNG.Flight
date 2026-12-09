#!/usr/bin/env python3
"""Says a line with the game's speech engine, for the spoken status lines of Claude Code sessions in this repo (dev
only, dark 2026-12-09: "use the speech engine for these summaries").

    python3 dev/voice/claude_voice.py "text" out.wav [speed]

The game's pronunciation table knows only the ATIS words and airport names, so every word here gets its phonemes and
timing the same way tools/build_speech.py makes the table (native espeak-ng, atis1 voice, inside "say WORD again"),
kept in ${XDG_CACHE_HOME:-~/.cache}/beamng-flight-voice/words.json. Then the game's front end and synthesizer
(lua/ge/extensions/beamngFlight/speechtext.lua, klatt.lua) say it under luajit (dev/voice/klatt/say.lua). Digits are
read one by one, as ATIS does. speed: 1 = 150 words a minute.

Hooked in by the user's speak script, which runs a project's executable .claude/speak-voice (gitignored) when it has
one: that file calls this.
"""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import wave

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, os.path.join(REPO, "tools"))
import build_speech as bs  # noqa: E402  (the same espeak-ng calls as the table's build)

CACHE = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "beamng-flight-voice")
DIGITS = "zero one two three four five six seven eight nine".split()


def plain(text):
    text = re.sub(r"\d", lambda m: " " + DIGITS[int(m.group())] + " ", text)
    return re.sub(r"[^A-Za-z'’.,;:!? -]", " ", text)


def espeak():
    ver = subprocess.run(["espeak-ng", "--version"], capture_output=True, text=True).stdout
    m = re.search(r"text-to-speech: (\S+).*Data at: (.*)$", ver.strip())
    base = os.path.join(CACHE, "espeak-" + m.group(1))
    voice = os.path.join(base, "espeak-ng-data", "voices", "!v", "atis1")
    if not os.path.isdir(os.path.join(base, "espeak-ng-data")):
        shutil.copytree(m.group(2), os.path.join(base, "espeak-ng-data"))
    shutil.copy(bs.VOICE, voice)
    return bs.Espeak(base)


def main():
    text, out = sys.argv[1], sys.argv[2]
    speed = float(sys.argv[3]) if len(sys.argv) > 3 else 1.0
    text = plain(text)
    os.makedirs(CACHE, exist_ok=True)
    cache_file = os.path.join(CACHE, "words.json")
    try:
        cache = json.load(open(cache_file))
    except (OSError, ValueError):
        cache = {}
    es = None
    for w in set(bs.words_of(text)):
        if w in cache:
            continue
        es = es or espeak()
        ev, total = es.say(f"say {w} again")
        cache[w] = " ".join(f"{p} {d}" for p, d in bs.word_phonemes(ev, total, 5, 5 + len(w)))
    json.dump(cache, open(cache_file, "w"))
    for w, s in cache.items():   # (a word espeak gave no sound for is left out of the line)
        if not s:
            text = re.sub(r"(?i)\b" + re.escape(w) + r"\b", " ", text)
    with tempfile.TemporaryDirectory() as tmp:
        extra = os.path.join(tmp, "extra.lua")
        open(extra, "w").write("return {" + ",".join(f"[{bs.lua_str(w)}]={bs.lua_str(s)}" for w, s in cache.items()
                                                      if w in set(bs.words_of(text)) and s) + "}\n")
        raw = os.path.join(tmp, "out.raw")
        env = dict(os.environ, SAY_EXTRA=extra, SAY_RATE=str(150 * speed))
        subprocess.run(["luajit", os.path.join(HERE, "klatt", "say.lua"), REPO, raw, text], env=env, check=True,
                       stdout=subprocess.DEVNULL)
        data = open(raw, "rb").read()
    with wave.open(out, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(22050); w.writeframes(data)


if __name__ == "__main__":
    main()
