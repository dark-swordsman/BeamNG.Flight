package main

import (
	"bytes"
	"encoding/binary"
	"encoding/json"
	"testing"
	"time"
)

func voiceFrame(seq uint16, khz uint32, sound []byte) []byte {
	b := make([]byte, voiceHeader, voiceHeader+len(sound))
	b[0], b[1] = voiceMark, 1
	binary.BigEndian.PutUint16(b[2:4], seq)
	binary.BigEndian.PutUint32(b[4:8], khz)
	return append(b, sound...)
}

// recvRaw returns the next datagram as it came, or nil when none comes within wait.
func (c *client) recvRaw(wait time.Duration) []byte {
	c.t.Helper()
	buf := make([]byte, 2048)
	c.conn.SetReadDeadline(time.Now().Add(wait))
	n, err := c.conn.Read(buf)
	if err != nil {
		return nil
	}
	return buf[:n]
}

// drain reads what is waiting (states, here) until nothing comes for a moment.
func (c *client) drain() {
	for c.recvRaw(100*time.Millisecond) != nil {
	}
}

func TestVoiceByFrequency(t *testing.T) {
	_, addr := startServer(t, 8, 10*time.Second) // (these players send one state, then talk)
	talker, tuned, other, both := newClient(t, addr), newClient(t, addr), newClient(t, addr), newClient(t, addr)
	talker.state("T", `{"com":[118005]}`)
	tuned.state("L", `{"com":[118005,121500]}`)
	other.state("O", `{"com":[121500]}`)
	both.state("B", `{"com":[121500,118005.0]}`)
	for _, c := range []*client{talker, tuned, other, both} {
		c.drain()
	}

	sound := bytes.Repeat([]byte{0x7f, 0xff}, 80)
	talker.sendRaw(string(voiceFrame(7, 118005, sound)))
	for _, c := range []*client{tuned, both} {
		got := c.recvRaw(time.Second)
		if got == nil || got[0] != voiceMark || len(got) != voiceHeader+len(sound) {
			t.Fatalf("voice frame: got %q", got)
		}
		if id := binary.BigEndian.Uint32(got[8:12]); id != 1 {
			t.Fatalf("talker id %d, want 1", id)
		}
		if binary.BigEndian.Uint16(got[2:4]) != 7 || binary.BigEndian.Uint32(got[4:8]) != 118005 || !bytes.Equal(got[voiceHeader:], sound) {
			t.Fatalf("frame changed on the way: %v", got)
		}
	}
	if got := other.recvRaw(150 * time.Millisecond); got != nil {
		t.Fatalf("listener on another frequency got %q", got)
	}
	if got := talker.recvRaw(150 * time.Millisecond); got != nil {
		t.Fatalf("talker got their own frame back: %q", got)
	}

	// retuning moves the voice with the state
	other.state("O", `{"com":[118005]}`)
	other.drain()
	tuned.drain()
	both.drain()
	talker.sendRaw(string(voiceFrame(8, 118005, sound)))
	if got := other.recvRaw(time.Second); got == nil || got[0] != voiceMark {
		t.Fatalf("after retuning: got %q", got)
	}
}

func TestVoiceFromStrangerOrShort(t *testing.T) {
	_, addr := startServer(t, 8, 10*time.Second)
	listener, stranger := newClient(t, addr), newClient(t, addr)
	listener.state("L", `{"com":[118005]}`)
	listener.drain()
	stranger.sendRaw(string(voiceFrame(1, 118005, []byte{1, 2, 3})))
	if got := listener.recvRaw(150 * time.Millisecond); got != nil {
		t.Fatalf("a frame from someone with no state was passed on: %q", got)
	}
	stranger.state("S", `{}`)
	stranger.drain()
	listener.drain()
	stranger.sendRaw(string(voiceFrame(1, 118005, nil))) // (header only: no sound)
	if got := listener.recvRaw(150 * time.Millisecond); got != nil {
		t.Fatalf("an empty frame was passed on: %q", got)
	}
}

func TestTunedTo(t *testing.T) {
	for in, want := range map[string][]uint32{
		`{"com":[118005,121500.4]}`:    {118005, 121500},
		`{"com":"118005"}`:             nil,
		`{"com":[null,"x",-1,124000]}`: {124000},
		`{}`:                           nil,
	} {
		got := tunedTo(json.RawMessage(in))
		if len(got) != len(want) {
			t.Fatalf("%s: got %v, want %v", in, got, want)
		}
		for i := range got {
			if got[i] != want[i] {
				t.Fatalf("%s: got %v, want %v", in, got, want)
			}
		}
	}
}
