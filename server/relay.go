// The relay: who is connected, and passing each player's state on to the others (#151,
// docs/feature-specs/network.md).
//
// How it works, in plain words:
//   - A player's companion sends {"t": "state", "proto": 1, "name": ..., "s": {...}} about once a second (whole, not
//     changes: a lost datagram costs nothing). The first one makes it a player, with a number (id) for as long as it
//     stays; every one is answered with {"t": "here", "id", "players", "proto", "version"} so the companion knows
//     the server is there.
//   - Each state goes to every other player as {"t": "state", "id", "name", "s"}; "s" is passed on as it came.
//   - A player not heard from for Drop, or who sends {"t": "bye"}, is gone: everyone gets {"t": "gone", "id"}.
//   - A different protocol version or a full server is answered with {"t": "refused", "reason"}; a datagram that
//     isn't ours is ignored.
//   - Voice (#155): a player talking sends small binary frames (voice.go, the layout there), each for one frequency;
//     the server passes each one only to the players whose state's "com" (the frequencies their radios are tuned to)
//     holds that frequency, with the talker's id filled in. Whether a listener hears it (distance, line of sight) is
//     decided in their game.
//   - No accounts or checks yet (dark, 2026-12-15: features first): names are what players set.
//
// One goroutine owns all of it (Serve), so nothing here is locked.
package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"net"
	"net/netip"
	"os"
	"strings"
	"time"
	"unicode/utf8"
)

const (
	proto       = 1
	defaultPort = 51940
	maxDatagram = 1200 // bytes; a state is ~200 (kept under a typical internet path's MTU)
	nameMax     = 32   // characters
)

// version is the release's, set at build time: go build -ldflags "-X main.version=0.3.0".
var version = "dev"

type player struct {
	id   int
	name string
	seen time.Time
	com  []uint32 // kHz their radios are tuned to (their state's "com"): the voice they are sent
}

// Server is one relay on one UDP socket. Drop and Tick are fields so tests can shorten them.
type Server struct {
	conn    *net.UDPConn
	max     int
	Drop    time.Duration // a player not heard from this long is gone (they send every second)
	Tick    time.Duration // how often to look for players gone quiet; also the longest a read waits
	log     *log.Logger
	players map[netip.AddrPort]*player
	nextID  int
}

func NewServer(conn *net.UDPConn, max int) *Server {
	return &Server{
		conn: conn, max: max, Drop: 10 * time.Second, Tick: time.Second,
		log:     log.New(os.Stdout, "", log.Ltime),
		players: map[netip.AddrPort]*player{}, nextID: 1,
	}
}

// What players send; anything else in a datagram is ignored.
type inMsg struct {
	T     string          `json:"t"`
	Proto json.RawMessage `json:"proto"`
	Name  any             `json:"name"`
	S     json.RawMessage `json:"s"`
}

// What the server sends, in a fixed key order.
type hereMsg struct {
	T       string `json:"t"`
	ID      int    `json:"id"`
	Players int    `json:"players"`
	Proto   int    `json:"proto"`
	Version string `json:"version"`
}
type stateMsg struct {
	T    string          `json:"t"`
	ID   int             `json:"id"`
	Name string          `json:"name"`
	S    json.RawMessage `json:"s"`
}
type goneMsg struct {
	T  string `json:"t"`
	ID int    `json:"id"`
}
type refusedMsg struct {
	T       string `json:"t"`
	Proto   int    `json:"proto"`
	Version string `json:"version"`
	Reason  string `json:"reason"`
}

// Serve reads datagrams until the socket is closed. It is the server's whole life: each pass waits at most Tick.
func (s *Server) Serve() error {
	buf := make([]byte, maxDatagram+1)
	lastSweep := time.Now()
	for {
		s.conn.SetReadDeadline(time.Now().Add(s.Tick))
		n, addr, err := s.conn.ReadFromUDPAddrPort(buf)
		switch {
		case err == nil:
			// (An IPv4 player can arrive IPv4-mapped, ::ffff:a.b.c.d: one form for the map key and the log.)
			addr = netip.AddrPortFrom(addr.Addr().Unmap(), addr.Port())
			if n <= maxDatagram {
				s.onDatagram(buf[:n], addr, time.Now())
			}
		case errors.Is(err, net.ErrClosed):
			return nil
		case errors.Is(err, os.ErrDeadlineExceeded):
		default:
			// (Windows: an ICMP "port unreachable" from a player who left shows up here as a reset.)
			s.log.Printf("W read: %v", err)
			time.Sleep(10 * time.Millisecond) // (a lasting error must not spin)
		}
		if now := time.Now(); now.Sub(lastSweep) >= s.Tick {
			lastSweep = now
			s.sweep(now)
		}
	}
}

func (s *Server) send(addr netip.AddrPort, msg any) {
	b, err := json.Marshal(msg)
	if err != nil {
		s.log.Printf("E encode %T: %v", msg, err)
		return
	}
	s.sendRaw(addr, b)
}

func (s *Server) sendRaw(addr netip.AddrPort, b []byte) {
	if _, err := s.conn.WriteToUDPAddrPort(b, addr); err != nil {
		s.log.Printf("W send to %v failed: %v", addr, err)
	}
}

func (s *Server) gone(addr netip.AddrPort, why string) {
	p, ok := s.players[addr]
	if !ok {
		return
	}
	delete(s.players, addr)
	s.log.Printf("I %s (#%d, %v) left: %s; %d connected", p.name, p.id, addr, why, len(s.players))
	for other := range s.players {
		s.send(other, goneMsg{"gone", p.id})
	}
}

func (s *Server) refuse(addr netip.AddrPort, reason string) {
	s.send(addr, refusedMsg{"refused", proto, version, reason})
}

// cleanName: a string name, at most nameMax characters, trimmed; "player" when there is none.
func cleanName(v any) string {
	name, _ := v.(string)
	if utf8.RuneCountInString(name) > nameMax {
		name = string([]rune(name)[:nameMax])
	}
	if name = strings.TrimSpace(name); name == "" {
		return "player"
	}
	return name
}

func (s *Server) onDatagram(data []byte, addr netip.AddrPort, now time.Time) {
	if len(data) > 0 && data[0] == voiceMark {
		s.onVoice(data, addr)
		return
	}
	var msg inMsg
	if json.Unmarshal(data, &msg) != nil {
		return // (not ours, or not an object)
	}
	switch msg.T {
	case "bye":
		s.gone(addr, "said bye")
		return
	case "state":
	default:
		return
	}
	var pv float64
	if json.Unmarshal(msg.Proto, &pv) != nil || pv != proto {
		theirs := string(msg.Proto)
		if theirs == "" {
			theirs = "none"
		}
		s.refuse(addr, fmt.Sprintf("this server speaks protocol %d, you %s", proto, theirs))
		return
	}
	if len(msg.S) == 0 || msg.S[0] != '{' { // (the decoder has already checked it is valid JSON)
		return
	}
	name := cleanName(msg.Name)
	p, ok := s.players[addr]
	if !ok {
		if len(s.players) >= s.max {
			s.refuse(addr, fmt.Sprintf("server full (%d players)", s.max))
			return
		}
		p = &player{id: s.nextID, name: name}
		s.nextID++
		s.players[addr] = p
		s.log.Printf("I %s (#%d, %v) joined; %d connected", name, p.id, addr, len(s.players))
	} else if p.name != name {
		s.log.Printf("I #%d is now called %s", p.id, name)
		p.name = name
	}
	p.seen = now
	p.com = tunedTo(msg.S)
	s.send(addr, hereMsg{"here", p.id, len(s.players), proto, version})
	out, err := json.Marshal(stateMsg{"state", p.id, name, msg.S})
	if err != nil {
		return
	}
	// PERFORMANCE: one sendto per player per state, N x (N-1) a second: tops out near 350 players at 1 Hz on a
	// desktop (#158, network.md "Load"). When a server needs more: the nearby filter, sendmmsg batches, more senders.
	for other := range s.players {
		if other != addr {
			s.sendRaw(other, out)
		}
	}
}

func (s *Server) sweep(now time.Time) {
	for addr, p := range s.players { // (deleting while ranging over a map is allowed in Go)
		if now.Sub(p.seen) > s.Drop {
			s.gone(addr, fmt.Sprintf("not heard from for %v", s.Drop))
		}
	}
}
