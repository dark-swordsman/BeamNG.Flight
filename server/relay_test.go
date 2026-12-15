// Tests over UDP loopback: a real server on 127.0.0.1, players as plain UDP sockets.
package main

import (
	"encoding/json"
	"io"
	"log"
	"net"
	"strings"
	"testing"
	"time"
)

// startServer: a server with short timings; drop, when given, replaces its 300 ms drop time.
func startServer(t *testing.T, max int, drop ...time.Duration) (*Server, *net.UDPAddr) {
	t.Helper()
	conn, err := net.ListenUDP("udp", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		t.Fatal(err)
	}
	srv := NewServer(conn, max)
	srv.log = log.New(io.Discard, "", 0)
	if testing.Verbose() {
		srv.log = log.New(&testWriter{t}, "", 0)
	}
	srv.Drop, srv.Tick = 300*time.Millisecond, 50*time.Millisecond
	if len(drop) > 0 {
		srv.Drop = drop[0]
	}
	done := make(chan struct{})
	go func() { srv.Serve(); close(done) }()
	t.Cleanup(func() { conn.Close(); <-done })
	return srv, conn.LocalAddr().(*net.UDPAddr)
}

type testWriter struct{ t *testing.T }

func (w *testWriter) Write(b []byte) (int, error) {
	w.t.Log(strings.TrimSpace(string(b)))
	return len(b), nil
}

type client struct {
	t    *testing.T
	conn *net.UDPConn
}

func newClient(t *testing.T, srv *net.UDPAddr) *client {
	t.Helper()
	conn, err := net.DialUDP("udp", nil, srv)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { conn.Close() })
	return &client{t, conn}
}

func (c *client) sendRaw(s string) {
	c.t.Helper()
	if _, err := c.conn.Write([]byte(s)); err != nil {
		c.t.Fatal(err)
	}
}

func (c *client) state(name string, s string) {
	c.t.Helper()
	c.sendRaw(`{"t":"state","proto":1,"name":"` + name + `","s":` + s + `}`)
}

// recv returns the next message, or nil when none comes within wait.
func (c *client) recv(wait time.Duration) map[string]any {
	c.t.Helper()
	buf := make([]byte, 2048)
	c.conn.SetReadDeadline(time.Now().Add(wait))
	n, err := c.conn.Read(buf)
	if err != nil {
		return nil
	}
	var m map[string]any
	if err := json.Unmarshal(buf[:n], &m); err != nil {
		c.t.Fatalf("server sent non-JSON %q: %v", buf[:n], err)
	}
	return m
}

// expect returns the next message, failing unless its type is t.
func (c *client) expect(t string) map[string]any {
	c.t.Helper()
	m := c.recv(time.Second)
	if m == nil || m["t"] != t {
		c.t.Fatalf("want %q, got %v", t, m)
	}
	return m
}

func (c *client) expectNothing() {
	c.t.Helper()
	if m := c.recv(150 * time.Millisecond); m != nil {
		c.t.Fatalf("want nothing, got %v", m)
	}
}

func TestJoinAndRelay(t *testing.T) {
	_, addr := startServer(t, 8)
	a, b := newClient(t, addr), newClient(t, addr)

	a.state("Alpha", `{"com1":118100}`)
	here := a.expect("here")
	if here["id"] != 1.0 || here["players"] != 1.0 || here["proto"] != 1.0 || here["version"] != version {
		t.Fatalf("first here: %v", here)
	}

	b.state("Bravo", `{"com1":121500,"lat":47.5}`)
	if h := b.expect("here"); h["id"] != 2.0 || h["players"] != 2.0 {
		t.Fatalf("second here: %v", h)
	}
	st := a.expect("state")
	s, _ := st["s"].(map[string]any)
	if st["id"] != 2.0 || st["name"] != "Bravo" || s["com1"] != 121500.0 || s["lat"] != 47.5 {
		t.Fatalf("relayed state: %v", st)
	}
	b.expectNothing() // (not sent back to its sender)

	a.state("Alpha", `{"com1":118100}`)
	a.expect("here")
	if st := b.expect("state"); st["id"] != 1.0 || st["name"] != "Alpha" {
		t.Fatalf("relayed state back: %v", st)
	}
}

func TestByeAndDrop(t *testing.T) {
	srv, addr := startServer(t, 8)
	a, b, c := newClient(t, addr), newClient(t, addr), newClient(t, addr)
	a.state("A", `{}`)
	a.expect("here")
	b.state("B", `{}`)
	b.expect("here")
	a.expect("state")
	c.state("C", `{}`)
	c.expect("here")
	a.expect("state")
	b.expect("state")

	b.sendRaw(`{"t":"bye"}`)
	if g := a.expect("gone"); g["id"] != 2.0 {
		t.Fatalf("gone after bye: %v", g)
	}
	c.expect("gone")

	// a keeps talking, c falls silent: only c is dropped, and a hears it.
	deadline := time.Now().Add(srv.Drop * 3)
	for time.Now().Before(deadline) {
		a.state("A", `{}`)
		for m := a.recv(50 * time.Millisecond); m != nil; m = a.recv(50 * time.Millisecond) {
			switch {
			case m["t"] == "here":
			case m["t"] == "gone" && m["id"] == 3.0:
				return
			default:
				t.Fatalf("want here or c gone, got %v", m)
			}
		}
	}
	t.Fatal("silent player was never dropped")
}

func TestRefused(t *testing.T) {
	_, addr := startServer(t, 1)
	a, b := newClient(t, addr), newClient(t, addr)

	a.sendRaw(`{"t":"state","proto":2,"name":"A","s":{}}`)
	if r := a.expect("refused"); !strings.Contains(r["reason"].(string), "protocol 1, you 2") {
		t.Fatalf("protocol refusal: %v", r)
	}
	a.state("A", `{}`)
	a.expect("here")
	b.state("B", `{}`)
	if r := b.expect("refused"); !strings.Contains(r["reason"].(string), "full") {
		t.Fatalf("full refusal: %v", r)
	}
	a.expectNothing() // (a refused player is not relayed)
}

func TestIgnoresWhatIsntOurs(t *testing.T) {
	_, addr := startServer(t, 8)
	a := newClient(t, addr)
	for _, junk := range []string{
		`not json`, `[1,2]`, `{"t":"hello"}`, `{"t":"state","proto":1,"s":[1]}`,
		`{"t":"state","proto":1}`, `{"t":5}`, strings.Repeat("x", maxDatagram+1),
	} {
		a.sendRaw(junk)
		a.expectNothing()
	}
	// Still serving afterwards, and an over-long or missing name is cleaned.
	a.sendRaw(`{"t":"state","proto":1,"name":"  ` + strings.Repeat("é", 40) + `","s":{}}`)
	a.expect("here")
}

func TestCleanName(t *testing.T) {
	for in, want := range map[any]string{
		nil: "player", 5.0: "player", "   ": "player", " Ace ": "Ace",
		strings.Repeat("ab", 20): strings.Repeat("ab", 16),
	} {
		if got := cleanName(in); got != want {
			t.Errorf("cleanName(%q) = %q, want %q", in, got, want)
		}
	}
}
