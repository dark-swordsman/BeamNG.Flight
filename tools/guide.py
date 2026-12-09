#!/usr/bin/env python3
"""Build the in-game copy of the player guide: docs/guide/*.md -> ui/modules/apps/BeamNGFlight/mfd/guide.js, which
the MFD's HELP page shows (mfd/help.vue). docs/guide/ stays the one source (it's what GitHub shows); the generated
file is committed, so the UI needs no build step, and tools/release.sh refuses to release when it's out of date.

  python3 tools/guide.py           write guide.js
  python3 tools/guide.py --check   exit 1 if guide.js doesn't match docs/guide/ (release.sh runs this)

Why static: the release zip leaves out .md files, the game ships no Markdown parser, and the game won't open the guide
on GitHub (openWebBrowser only opens BeamNG's own sites, docs/QUIRKS.md; #75).

Only the Markdown the guide uses is understood: headings (#, ##, ###), paragraphs, bullet and numbered lists (nested
by indent), tables, **bold**, *italic*, `code`, [links](...) and <a id="..."></a> anchors. Anything else (code
blocks, quotes, images, other HTML) stops the build with the file and line, so nothing silently goes missing. Links
between chapters must point at a chapter and heading that exist.

A link to a plane mod's forum page (https://www.beamng.com/resources/<resource>/) whose resource a plane profile
names (lua/ge/extensions/beamngFlight/planes/<model>.lua, mod = { id, resource }) becomes an in-game link to that
mod's page in the game's mod repository (help.vue -> core.lua showMod; #89). On GitHub it stays the forum link.
"""
import html
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "docs", "guide")
OUT = os.path.join(ROOT, "ui", "modules", "apps", "BeamNGFlight", "mfd", "guide.js")
PLANES = os.path.join(ROOT, "lua", "ge", "extensions", "beamngFlight", "planes")
FORUM = re.compile(r"https://www\.beamng\.com/resources/(?:[\w-]+\.)?(\d+)/?")


def plane_mods():
    """{forum resource: repository mod id} from the plane profiles' mod = { id = '...', resource = N } lines."""
    out = {}
    for name in sorted(os.listdir(PLANES)):
        if name.endswith(".lua"):
            with open(os.path.join(PLANES, name), encoding="utf-8") as f:
                m = re.search(r"\bmod = \{ id = '([0-9A-Z]+)', resource = (\d+)", f.read())
            if m:
                out[m[2]] = m[1]
    return out


MODS = plane_mods()


class GuideError(Exception):
    pass


def slug(text):
    """GitHub's heading anchor: lower case, punctuation dropped, spaces to dashes."""
    text = re.sub(r"<[^>]+>", "", text).lower()
    return re.sub(r"[^\w\- ]", "", text).replace(" ", "-")


def plain(md):
    """A heading's text without its Markdown marks (for anchors and the menu)."""
    md = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", md)
    return re.sub(r"[`*]", "", md)


INLINE = re.compile(
    r"`(?P<code>[^`]+)`"
    r"|\[(?P<text>[^\]]+)\]\((?P<url>[^)\s]+)\)"
    r"|\*\*(?P<bold>.+?)\*\*"
    r"|\*(?P<em>[^*\s][^*]*)\*"
    r'|<a id="(?P<anchor>[\w-]+)"></a>'
)
# the plane table's marks: emoji may have no glyph in the game's browser, these do
MARKS = {"✅": '<b class="yes">✓</b>', "❌": '<b class="no">✗</b>'}


class Chapter:
    def __init__(self, cid, path):
        self.id, self.path = cid, path
        self.title, self.sections, self.anchors, self.links = None, [], set(), []
        self.where = ""

    def fail(self, msg):
        raise GuideError(f"{self.where}: {msg}")

    def anchor_id(self, name):
        return f"g-{self.id}-{name}"

    def inline(self, md):
        out, at = [], 0
        for m in INLINE.finditer(md):
            out.append(self.text(md[at:m.start()]))
            at = m.end()
            if m["code"] is not None:
                out.append("<code>" + html.escape(m["code"]) + "</code>")
            elif m["bold"] is not None:
                out.append("<b>" + self.inline(m["bold"]) + "</b>")
            elif m["em"] is not None:
                out.append("<i>" + self.inline(m["em"]) + "</i>")
            elif m["anchor"] is not None:
                self.anchors.add(m["anchor"])
                out.append(f'<span id="{self.anchor_id(m["anchor"])}"></span>')
            else:
                out.append(self.link(m["text"], m["url"]))
        out.append(self.text(md[at:]))
        return "".join(out)

    def text(self, s):
        if re.search(r"<[a-zA-Z/]", s):
            self.fail(f"raw HTML or a bare <...> (put it in `backticks`): {s.strip()!r}")
        if "`" in s or "![" in s:
            self.fail(f"unsupported Markdown: {s.strip()!r}")
        s = html.escape(s, quote=False)
        for k, v in MARKS.items():
            s = s.replace(k, v)
        return s

    def link(self, text, url):
        label = self.inline(text)
        m = FORUM.fullmatch(url)
        if m and m[1] in MODS:
            # a plane mod's forum page: in the game, its page in the game's own mod repository
            return (f'<a class="mod" data-mod="{MODS[m[1]]}" title="open its page in the game\'s mod repository">'
                    f'{label}</a>')
        if re.match(r"https?://", url):
            # the game can't open it: show where it goes on hover, and mark it as outside the guide
            return f'<a class="ext" title="{html.escape(url)}">{label}</a>'
        m = re.fullmatch(r"(?:([\w-]+)\.md)?(?:#([\w-]+))?", url)
        if not m or not (m[1] or m[2]):
            self.fail(f"link target not understood: {url}")
        target = (m[1] or self.id, m[2])
        self.links.append((target, self.where))
        go = target[0] + ("#" + target[1] if target[1] else "")
        return f'<a class="go" data-go="{go}">{label}</a>'


def render(ch, lines):
    """Markdown lines -> HTML, block by block."""
    out = []
    para = []
    stack = []   # open lists: (indent, tag)
    i = 0

    def flush_para():
        if para:
            out.append("<p>" + ch.inline(" ".join(para)) + "</p>")
            para.clear()

    def close_lists(indent=-1):
        while stack and stack[-1][0] > indent:
            out.append(f"</li></{stack.pop()[1]}>")

    while i < len(lines):
        ch.where = f"{os.path.relpath(ch.path, ROOT)}:{i + 1}"
        line = lines[i].rstrip()
        item = re.match(r"( *)([-*]|\d+\.) (.*)", line)
        if not line:
            flush_para()
            close_lists()
        elif line.startswith(("```", ">", "    ")) and not stack:
            ch.fail("code blocks and quotes aren't supported")
        elif m := re.match(r"(#{1,3}) (.*)", line):
            flush_para(); close_lists()
            level, text = len(m[1]), m[2]
            if level == 1:
                if ch.title:
                    ch.fail("a second # title")
                ch.title = plain(text)
            else:
                sid = slug(plain(text))
                ch.anchors.add(sid)
                ch.sections.append({"id": sid, "title": plain(text), "level": level})
                out.append(f'<h{level + 2} id="{ch.anchor_id(sid)}">{ch.inline(text)}</h{level + 2}>')
        elif line.startswith("|"):
            flush_para(); close_lists()
            rows = []
            while i < len(lines) and lines[i].startswith("|"):
                rows.append([c.strip() for c in lines[i].strip().strip("|").split("|")])
                i += 1
            if len(rows) < 2 or not all(re.fullmatch(r":?-+:?", c) for c in rows[1]):
                ch.fail("a table needs a header row and a |---| row")
            t = ["<table><tr>" + "".join(f"<th>{ch.inline(c)}</th>" for c in rows[0]) + "</tr>"]
            for r in rows[2:]:
                t.append("<tr>" + "".join(f"<td>{ch.inline(c)}</td>" for c in r) + "</tr>")
            out.append("".join(t) + "</table>")
            continue
        elif item:
            flush_para()
            indent, tag = len(item[1]), "ol" if item[2][0].isdigit() else "ul"
            if stack and indent < stack[-1][0]:
                close_lists(indent)
            if stack and stack[-1][0] == indent:
                if stack[-1][1] != tag:
                    ch.fail("a list switches between - and 1. at the same indent")
                out.append("</li><li>")
            else:
                out.append(f"<{tag}><li>")
                stack.append((indent, tag))
            # the item's text, with the indented lines that continue it
            text = [item[3]]
            while i + 1 < len(lines) and lines[i + 1].strip() and lines[i + 1].startswith(" ") \
                    and not re.match(r" *([-*]|\d+\.) ", lines[i + 1]):
                i += 1
                text.append(lines[i].strip())
            out.append(ch.inline(" ".join(text)))
        elif stack:
            ch.fail("a line inside a list that isn't indented as part of an item")
        else:
            para.append(line.strip())
        i += 1
    flush_para()
    close_lists()
    if not ch.title:
        raise GuideError(f"{ch.path}: no # title")
    return "".join(out)


def build():
    # the chapters and their order: the guide's own contents list (docs/guide/README.md), which the menu replaces
    with open(os.path.join(SRC, "README.md"), encoding="utf-8") as f:
        order = re.findall(r"^\d+\. \[[^\]]+\]\(([\w-]+)\.md\)", f.read(), re.M)
    if not order:
        raise GuideError("docs/guide/README.md: no numbered list of chapters")
    chapters = []
    for cid in order:
        path = os.path.join(SRC, cid + ".md")
        ch = Chapter(cid, path)
        with open(path, encoding="utf-8") as f:
            ch.html = render(ch, f.read().split("\n"))
        chapters.append(ch)
    by_id = {c.id: c for c in chapters}
    for c in chapters:
        for (cid, anchor), where in c.links:
            if cid not in by_id:
                raise GuideError(f"{where}: link to {cid}.md, which isn't a chapter in docs/guide/README.md")
            if anchor and anchor not in by_id[cid].anchors:
                raise GuideError(f"{where}: link to {cid}.md#{anchor}, which has no such heading or anchor")
    data = [{"id": c.id, "title": c.title, "sections": c.sections, "html": c.html} for c in chapters]
    return ("// GENERATED by tools/guide.py from docs/guide/*.md: don't edit, change the guide and run\n"
            "// `python3 tools/guide.py`. The MFD's HELP page shows it (help.vue).\n"
            "export const GUIDE = " + json.dumps(data, ensure_ascii=False, indent=1) + "\n")


def main():
    try:
        js = build()
    except GuideError as e:
        sys.exit(f"guide: {e}")
    try:
        with open(OUT, encoding="utf-8") as f:
            old = f.read()
    except OSError:
        old = None
    if "--check" in sys.argv[1:]:
        if old != js:
            sys.exit("guide: ui/.../mfd/guide.js is out of date with docs/guide/: run python3 tools/guide.py")
        return
    if old != js:
        with open(OUT, "w", encoding="utf-8") as f:
            f.write(js)
    print(f"guide: {os.path.relpath(OUT, ROOT)}, {len(js) // 1024} KB")


if __name__ == "__main__":
    main()
