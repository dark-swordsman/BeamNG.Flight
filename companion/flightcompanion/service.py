"""What a service is: one feature of the companion (METARs; later D-ATIS, flight plans, ...).

A service has a name (said in the hello), hears the game's messages (on_message), is told when a game connects
(connected: send it what it should have at once), and does its work in its own thread started with run_guarded. The
guard catches anything the service didn't, logs it, tells the game, and starts the work again after a pause: a broken
service never stops the others or the link. Rules for services: docs/feature-specs/companion.md, "Rules".
"""

import threading
import time
import traceback

from .common import log

RESTART_S = 30   # a service's thread that failed starts again after this


class Service:
    name = "service"

    def __init__(self):
        self.link = None   # the game's link while one is connected (link.Link)

    def connected(self, link):
        """A game said hello: remember its link, send it what it should have at once."""
        self.link = link

    def on_message(self, msg):
        """A message from the game (any type: take yours, ignore the rest)."""

    def send(self, msg):
        link = self.link
        return link.send(msg) if link else False

    def report(self, level, msg):
        """Into the companion's log and the game's (beamng.log)."""
        link = self.link
        if link:
            link.log(level, msg)
        else:
            log(level, msg)

    def run_guarded(self, work):
        """work() in a daemon thread, started again after RESTART_S if it ever raises or returns."""
        def guard():
            while True:   # (each pass waits RESTART_S: a failing service retries slowly, never spins)
                try:
                    work()
                    self.report("E", f"{self.name}: stopped by itself; starting again in {RESTART_S} s")
                except Exception as e:
                    log("E", traceback.format_exc().rstrip())
                    self.report("E", f"{self.name}: failed ({type(e).__name__}: {e}); starting again in {RESTART_S} s")
                time.sleep(RESTART_S)
        threading.Thread(target=guard, name=self.name, daemon=True).start()
