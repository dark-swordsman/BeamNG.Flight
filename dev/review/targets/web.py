"""Target: any web page in development. The page loads this server's agent for the time of the review:

  <script src="http://127.0.0.1:51921/agent.js"></script>      (development only: it runs whatever JS it's sent)

Start the review, then load (or reload) the page: the script comes from the review itself. Once loaded it stays connected
for later reviews too.

The agent asks for JavaScript to run and sends the results back, so no browser driver is needed. A page whose content
security policy refuses it, or eval, can't be reviewed this way."""
import json
import queue
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from page import Failed, Page

PORT = 51921
WAIT_S = 25      # for an answer, and for the page to come

AGENT = r"""(async () => {
  const at = "http://127.0.0.1:%d"
  for (;;) {
    try {
      const job = await (await fetch(at + "/next")).json()
      if (!job) continue
      let r
      try { const v = await (0, eval)("(async () => {" + job.code + "\n})()"); r = { ok: true, v: v === undefined ? null : v } }
      catch (e) { r = { ok: false, v: String((e && e.message) || e) } }
      await fetch(at + "/reply/" + job.id, { method: "POST", body: JSON.stringify(r) })
    } catch (e) { await new Promise(r => setTimeout(r, 1000)) }   // (no review running)
  }
})()""" % PORT


class Target(Page):
    CARD = {'hub': None, 'events': [], 'keyboard': '() => {}', 'panels': None}
    RESEND = {}

    def __init__(self, verbose=True):
        super().__init__(verbose)
        self.jobs, self.replies, self.n = queue.Queue(), {}, 0
        target = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *_):
                pass

            def answer(self, body, kind='application/json'):
                self.send_response(200)
                self.send_header('Content-Type', kind)
                self.send_header('Access-Control-Allow-Origin', '*')
                self.end_headers()
                self.wfile.write(body.encode())

            def do_GET(self):
                if self.path == '/agent.js':
                    return self.answer(AGENT, 'text/javascript')
                try:
                    job = target.jobs.get(timeout=10)
                except queue.Empty:
                    job = None
                self.answer(json.dumps(job))

            def do_POST(self):
                body = self.rfile.read(int(self.headers.get('Content-Length', 0)))
                waiting = target.replies.get(self.path.rsplit('/', 1)[-1])
                if waiting:
                    waiting.put(json.loads(body))
                self.answer('null')

        server = ThreadingHTTPServer(('127.0.0.1', PORT), Handler)
        server.daemon_threads = True
        threading.Thread(target=server.serve_forever, daemon=True).start()

    def raw_js(self, code):
        self.n += 1
        key, box = str(self.n), queue.Queue()
        self.replies[key] = box
        self.jobs.put({'id': key, 'code': code})
        try:
            r = box.get(timeout=WAIT_S)
        except queue.Empty:
            raise OSError('no answer from the page (is the agent script in it? load or reload it now that the review runs)') from None
        finally:
            del self.replies[key]
        if not r['ok']:
            raise Failed(r['v'])
        return r['v']
