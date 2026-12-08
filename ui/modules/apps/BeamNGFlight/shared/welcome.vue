<!-- The Getting Started panel (#84): a welcome in the middle of the screen, as an OS's welcome app. It opens by itself
     at each start (each UI load) until "Don't show this again" is ticked (WELCOME in common.js, kept in settings.json);
     the settings panel's GENERAL tab and HELP's quick reference open it again. It says where the instruments are and
     what to do first, and leads to the settings panel's UI LAYOUTS tab (layouts.vue) to pick the screen layout. The
     first start already made a fresh layout for flying and switched to it (Lua: beamngFlight/layout.lua). -->
<template>
  <div class="bnf-box bnf-window" @wheel.prevent.stop="scrollWheel">
    <div class="head">
      <b>GETTING STARTED</b>
      <span class="bnf-btn" title="close (SETTINGS or HELP open it again)" @click="WELCOME.open = false">✕</span>
    </div>
    <div class="body" data-scroll>
      <p>BeamNG.Flight adds flight instruments to plane mods: the <b>PFD</b> (bottom middle), the <b>autopilot panel</b>
        (left of it) and the <b>MFD</b> (top right). <b>Alt+0</b> hides them all.</p>
      <p>The small plane icon left of the autopilot is BeamNG.Flight's own: its bar minimizes the instruments, moves
        them (<b>EDIT LAYOUT</b>) and opens the <b>SETTINGS</b>.</p>
      <p><b>First flight:</b> spawn a plane on a runway, then on the MFD's SYS page press <b>ZERO RA</b> (once per plane
        model). The MFD's <b>HELP</b> page has the keys and the whole guide.</p>

      <h5>SCREEN LAYOUT</h5>
      <p>On BeamNG.Earth you're on a UI layout made for flying: the instruments and BeamNG.Earth's credits, connection
        and status bar, none of the car apps. To make another one, copy one of yours or switch back:</p>
      <div class="row"><span class="bnf-btn" @click="layouts">CHOOSE A LAYOUT…</span></div>
    </div>
    <div class="foot">
      <label class="tick"><input type="checkbox" :checked="WELCOME.off" @change="setWelcomeOff($event.target.checked)" /> Don't show this again</label>
      <span class="bnf-btn" @click="WELCOME.open = false">CLOSE</span>
    </div>
  </div>
</template>

<script setup>
import { WELCOME, PANEL, setWelcomeOff, scrollWheel } from "./common.js"

function layouts() { WELCOME.open = false; PANEL.tab = "layouts"; PANEL.open = true }
</script>
