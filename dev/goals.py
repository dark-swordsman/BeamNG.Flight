#!/usr/bin/env python3
"""Stream goals (development only): the goal list shown on dark's stream, through a splits-timer HTTP API
(GET /goals/help for its contract). Agents keep it current while working: one run per issue or task (the title
names it, the goals are its steps and tests); a new issue or task: title, set, start (AGENTS.md).

Does nothing (exit 0, one line on stderr) while OBS isn't running, so it's always safe to call; --force skips that.
The API's address comes from $STREAM_GOALS_URL or the gitignored dev/goals.url (one line, e.g. http://host:port).

  python3 dev/goals.py show                     the list (> = current, x = done) and the timer
  python3 dev/goals.py title '#46: SPD without the autopilot'   the issue or task, with its name (no project name: it gets cut off)
  python3 dev/goals.py set 'goal one' 'goal two' ...   replace the list (clears the timer)
  python3 dev/goals.py add 'text'               append
  python3 dev/goals.py insert N 'text'          insert at position N (1 = top)
  python3 dev/goals.py edit N 'text'            reword goal N (keeps its split)
  python3 dev/goals.py remove N                 remove goal N
  python3 dev/goals.py split                    complete the current goal (needs the timer running)
  python3 dev/goals.py start | stop | reset | clear
                                                start the timer (from 0:00, at each new issue or task) / stop / clear
                                                the splits (keep the goals) / wipe everything
"""
import json
import os
import subprocess
import time
import sys
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
TIMEOUT_S = 3


def base_url():
    url = os.environ.get('STREAM_GOALS_URL')
    if not url:
        try:
            with open(os.path.join(HERE, 'goals.url')) as f:
                url = f.read().strip()
        except OSError:
            sys.exit('no API address: set $STREAM_GOALS_URL or write it to dev/goals.url')
    return url.rstrip('/')


def call(path, body=None):
    req = urllib.request.Request(base_url() + path, method='POST' if body is not None else 'GET',
                                 data=json.dumps(body).encode() if body is not None else None,
                                 headers={'Content-Type': 'application/json'})
    try:
        with urllib.request.urlopen(req, timeout=TIMEOUT_S) as r:
            return json.loads(r.read())
    except OSError as e:
        sys.exit('goals API unreachable: %s' % e)


def fmt_ms(ms):
    s = int(ms // 1000)
    return '%d:%02d:%02d' % (s // 3600, s // 60 % 60, s % 60)


def show(st):
    print(st.get('title') or '(no title)')
    # (only GET /goals carries the server's `now`; after a change, this machine's clock is close enough)
    start, now = st.get('startedAt'), st.get('endedAt') or st.get('now') or time.time() * 1000
    current = next((g['id'] for g in st['goals'] if g.get('splitAt') is None), None)
    for i, g in enumerate(st['goals'], 1):
        mark = 'x' if g.get('splitAt') else ('>' if g['id'] == current and start else ' ')
        t = '  ' + fmt_ms(g['splitAt'] - start) if g.get('splitAt') and start else ''
        print(' %s %d. %s%s' % (mark, i, g['text'], t))
    print('timer: ' + ('not started' if not start else fmt_ms(now - start) + (' (stopped)' if st.get('endedAt') else '')))


def goal_id(n):
    goals = call('/goals')['goals']
    i = int(n)
    if not 1 <= i <= len(goals):
        sys.exit('no goal %s (there are %d)' % (n, len(goals)))
    return goals[i - 1]['id']


def main():
    a = sys.argv[1:]
    force = '--force' in a
    a = [x for x in a if x != '--force']
    if not a or a[0] in ('-h', '--help'):
        sys.exit(__doc__)
    if not force and subprocess.run(['pgrep', '-x', 'obs'], capture_output=True).returncode != 0:
        print('OBS not running: goals left alone', file=sys.stderr)
        return
    cmd, args = a[0], a[1:]
    if cmd == 'show' and not args:
        st = call('/goals')
    elif cmd == 'title' and len(args) == 1:
        st = call('/goals/title', {'title': args[0]})
    elif cmd == 'set' and args:
        st = call('/goals/set', {'goals': args})
    elif cmd == 'add' and len(args) == 1:
        st = call('/goals/add', {'text': args[0]})
    elif cmd == 'insert' and len(args) == 2:
        st = call('/goals/insert', {'index': int(args[0]) - 1, 'text': args[1]})
    elif cmd == 'edit' and len(args) == 2:
        st = call('/goals/edit', {'id': goal_id(args[0]), 'text': args[1]})
    elif cmd == 'remove' and len(args) == 1:
        st = call('/goals/remove', {'id': goal_id(args[0])})
    elif cmd in ('start', 'split', 'stop', 'reset', 'clear') and not args:
        st = call('/goals/' + cmd, {})
    else:
        sys.exit(__doc__)
    show(st)


if __name__ == '__main__':
    main()
