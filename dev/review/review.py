#!/usr/bin/env python3
"""Guided review (development only, #175): plays a script of changes in the running program, for a person to judge.

  python3 dev/review/review.py                      the tours in dev/review/tours/, with their steps
  python3 dev/review/review.py NAME [--from N]      play tours/NAME.json (or a path to a tour)
  python3 dev/review/review.py NAME --auto          no waiting, no answers: checks that every step and value can be shown

For each change it brings the page to the right state by itself (a pointer shows what it clicks), puts a ring round what
changed, and a card says what it was before, what it is now and what to look at. A step with several values has a button
for each. The card's buttons: LOOKS GOOD, CHANGE IT (with a note), SKIP, BACK, AGAIN, STOP. In between, the page is the
reviewer's to click around in. Answers go to feedback.local/review-NAME.md in the main checkout as they're given.

This file and card.js know nothing about the project. A tour is data (the format: README.md here); targets/*.py say how
to reach a page. If this program stops, the page drops the card and any made-up state within PAGE_GIVES_UP_S.
"""
import datetime
import json
import os
import re
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from page import Failed  # noqa: E402

TOURS = os.path.join(HERE, 'tours')
PAUSE_S = 0.4             # after each click, so it can be followed
ASK_S = 10                # one wait for an answer (shorter than any target's own limit)
PAGE_GIVES_UP_S = 45
CARD_KEYS = ('title', 'ref', 'before', 'now', 'look', 'at', 'fake')
WORDS = {'good': 'looks good', 'change': '**CHANGE**', 'skip': 'skipped'}


class Player:
    """Runs a tour's actions on a target and shows the card."""

    def __init__(self, target):
        self.t = target
        self.vars = {}
        self.forced = set()

    # ---- the actions a tour can use: ["name", arguments...] ----
    def do_click(self, sel, text=None, nth=0):
        self.t.click(sel, text, nth)
        time.sleep(PAUSE_S)

    def do_fill(self, sel, value):
        self.t.fill(sel, str(value))

    def do_wheel(self, sel, notches):
        self.t.wheel(sel, notches)

    def do_see(self, sel, text=None, wait=5):
        self.t.see(sel, text, wait)

    def do_gone(self, sel, text=None, wait=5):
        self.t.gone(sel, text, wait)

    def do_js(self, code):
        self.t.js(code)

    def do_call(self, code):
        self.t.call(code)

    def do_keep(self, name, code):
        self.vars[name] = self.t.call(code)

    def do_force(self, event, patch):
        self._patch(event, patch)
        self.forced.add(event)

    def do_unforce(self):
        for event in list(self.forced):
            self._patch(event, None)
        self.forced.clear()

    def do_if(self, sel, actions):
        if self.t.js('return find(%s, null).length > 0' % json.dumps(sel)):
            self.run(actions)

    def do_first(self, name, values, actions):
        why = None
        for v in values:
            self.vars[name] = v
            try:
                return self.run(actions)
            except Failed as e:
                why = e
        raise Failed('none of %d worked; the last: %s' % (len(values), why))

    def _patch(self, event, patch):
        self.t.js('window.__review.patch(%s, %s)' % (json.dumps(event), json.dumps(patch)))
        if event in self.t.RESEND:
            self.t.call(self.t.RESEND[event])

    def run(self, actions):
        for a in actions:
            fn = getattr(self, 'do_' + a[0], None)
            if not fn:
                raise Failed('no action "%s"' % a[0])
            # (nested actions are filled in when they run, with the values of that moment)
            nested = {'if': 1, 'first': 2}.get(a[0])
            fn(*[x if i == nested else self.fill_in(x) for i, x in enumerate(a[1:])])

    def fill_in(self, x):
        """$name (or $name.key) alone is that value itself; ${name} inside a text is its literal in the program's code"""
        if isinstance(x, list):
            return [self.fill_in(y) for y in x]
        if isinstance(x, dict):
            return {k: self.fill_in(v) for k, v in x.items()}
        if not isinstance(x, str):
            return x
        whole = re.fullmatch(r'\$([\w.]+)', x)
        if whole:
            return self.var(whole.group(1))
        return re.sub(r'\$\{([\w.]+)\}', lambda m: self.t.literal(self.var(m.group(1))), x)

    def var(self, path):
        name, *keys = path.split('.')
        if name not in self.vars:
            raise Failed('no value "%s"' % name)
        v = self.vars[name]
        for k in keys:
            v = v.get(k) if isinstance(v, dict) else None
        return v

    # ---- the card ----
    def begin(self):
        with open(os.path.join(HERE, 'card.js')) as f:
            self.t.js('const CONFIG = %s\n%s' % (json.dumps(dict(self.t.CARD, giveUpS=PAGE_GIVES_UP_S)), f.read()))

    def end(self):
        self.t.js('if (window.__review) window.__review.end()')

    def card(self, **step):
        # (the page reloaded, e.g. files edited: the card went with it)
        if not self.t.js('return !!window.__review'):
            self.begin()
        self.t.js('window.__review.show(%s)' % json.dumps(step))

    def answer(self):
        """the button pressed; AGAIN when the page reloaded meanwhile"""
        while True:
            r = self.t.js('const R = window.__review; if (!R) return { action: "again", note: "" }; R.beat(); '
                          'return await until(() => R.take(), %d)' % ASK_S)
            if r:
                return r

    # ---- one step, with one of its values ----
    def show(self, step, value, card, ask):
        """returns (the answer, why it couldn't be shown or None); puts everything back"""
        self.vars, error = dict((step.get('values') or [{}])[value]), None
        self.card(busy=True, **card)
        try:
            try:
                self.run(step.get('do', []))
                if step.get('at'):
                    self.t.see(step['at'])
            except Failed as e:
                error = str(e)
            self.card(error=error, **card)
            return ask(), error
        finally:
            for actions in ([['unforce']], step.get('undo', [])):
                try:
                    self.run(actions)
                except Failed as e:
                    print('   putting back: %s' % e)


def load_target(name):
    if not re.fullmatch(r'\w+', name):
        sys.exit('bad target name ' + name)
    try:
        return __import__('targets.' + name, fromlist=['Target']).Target(verbose=False)
    except ModuleNotFoundError as e:
        sys.exit('no target %s (dev/review/targets/): %s' % (name, e))


def load_tour(name):
    path = name if name.endswith('.json') else os.path.join(TOURS, name + '.json')
    try:
        with open(path) as f:
            return json.load(f)
    except (OSError, ValueError) as e:
        sys.exit('tour %s: %s' % (path, e))


def value_names(step):
    return [v.get('name', str(i + 1)) for i, v in enumerate(step.get('values') or [])]


def answers_path(name):
    """feedback.local/ in the main checkout (also from a worktree), or in the working folder outside git"""
    r = subprocess.run(['git', '-C', HERE, 'rev-parse', '--path-format=absolute', '--git-common-dir'],
                       capture_output=True, text=True)
    folder = os.path.join(os.path.dirname(r.stdout.strip()) if r.returncode == 0 else os.getcwd(), 'feedback.local')
    os.makedirs(folder, exist_ok=True)
    return os.path.join(folder, 'review-%s.md' % name)


def key(step):
    return '%s (%s)' % (step['title'], step.get('ref', '-'))


def load_answers(path, steps):
    """the answers so far, from the .json beside the Markdown: a tour can be stopped and taken up again (a step whose
    title or commit changed counts as new)"""
    try:
        with open(path[:-3] + '.json') as f:
            old = json.load(f)
    except (OSError, ValueError):
        return {}
    return {i: old[key(s)] for i, s in enumerate(steps) if key(s) in old}


def save(path, tour, steps, answers):
    with open(path[:-3] + '.json', 'w') as f:
        json.dump({key(steps[i]): a for i, a in answers.items()}, f, indent=1)
    lines = ['# Review: %s (%s)' % (tour['title'], datetime.date.today()), '']
    for i, s in enumerate(steps):
        a = answers.get(i) or {}
        lines.append('%d. %s: %s%s%s' % (i + 1, key(s), WORDS.get(a.get('action'), 'not reviewed'),
                                              '. ' + a['note'] if a.get('note') else '',
                                              ' [could not be shown: %s]' % a['error'] if a.get('error') else ''))
    with open(path, 'w') as f:
        f.write('\n'.join(lines) + '\n')


def play(player, steps, first, answers, on_answer):
    i, value, notes = first, 0, {n: a.get('note') for n, a in answers.items()}
    while i < len(steps):
        s = steps[i]
        card = dict({k: s.get(k) for k in CARD_KEYS}, count='%d of %d' % (i + 1, len(steps)),
                    values=value_names(s) or None, value=value, note=notes.get(i))
        print('%2d %s' % (i + 1, s['title']), flush=True)
        a, error = player.show(s, value, card, player.answer)
        action, notes[i] = a['action'], a.get('note', '')
        if action == 'stop':
            return
        if action == 'value':
            value = a['value']
            continue
        if action == 'again':
            continue
        if action != 'back':
            answers[i] = dict(a, error=error)
            on_answer(answers)
            print('   %s %s' % (action, notes[i]), flush=True)
        i, value = max(0, i - 1) if action == 'back' else i + 1, 0


def check(player, steps, first):
    """every step with every value, no waiting; the number that couldn't be shown"""
    bad = 0
    for i, s in enumerate(steps[first:], first):
        for v, name in enumerate(value_names(s) or [None]):
            card = dict({k: s.get(k) for k in CARD_KEYS}, count='%d of %d' % (i + 1, len(steps)),
                        values=value_names(s) or None, value=v)
            _, error = player.show(s, v, card, lambda: time.sleep(0.5))
            bad += bool(error)
            print('%2d %s%s: %s' % (i + 1, s['title'], ' [%s]' % name if name else '', error or 'ok'), flush=True)
    print('all steps can be shown' if not bad else '%d could not be shown' % bad)
    return bad


def main():
    args = sys.argv[1:]
    auto, first = '--auto' in args, 1
    if '--from' in args:
        at = args.index('--from')
        if not args[at + 1:] or not args[at + 1].isdigit():
            sys.exit(__doc__)
        first = max(1, int(args[at + 1]))
        del args[at:at + 2]
    names = [a for a in args if a != '--auto']
    if len(names) > 1 or any(n.startswith('-') for n in names):
        sys.exit(__doc__)
    if not names:
        for f in sorted(os.listdir(TOURS)):
            tour = load_tour(f[:-5])
            print('%s: %s' % (f[:-5], tour['title']))
            for i, s in enumerate(tour['steps']):
                print('  %2d %s (%s)' % (i + 1, s['title'], s.get('ref', '-')))
        return
    tour = load_tour(names[0])
    steps, bad = tour['steps'], 0
    player = Player(load_target(tour['target']))
    path = None if auto else answers_path(os.path.basename(names[0]).removesuffix('.json'))
    try:
        player.begin()
        try:
            if auto:
                bad = check(player, steps, first - 1)
            else:
                play(player, steps, first - 1, load_answers(path, steps), lambda a: save(path, tour, steps, a))
        finally:
            player.end()
    except (OSError, Failed) as e:
        sys.exit(str(e))
    except KeyboardInterrupt:
        sys.exit('stopped')
    if path and os.path.exists(path):
        print('answers: ' + path)
    sys.exit(1 if bad else 0)


if __name__ == '__main__':
    main()
