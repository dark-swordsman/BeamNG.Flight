// The load test against a stand-in relay on UDP loopback (the real server is package main elsewhere and can't be
// imported): every state answered with "here" and passed to the others, as relay.go does.
package main

import (
	"encoding/json"
	"fmt"
	"net"
	"net/netip"
	"testing"
	"time"
)

func fakeRelay(t *testing.T) string {
	t.Helper()
	conn, err := net.ListenUDP("udp", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { conn.Close() })
	go func() {
		ids := map[netip.AddrPort]int{}
		buf := make([]byte, 2048)
		for {
			n, addr, err := conn.ReadFromUDPAddrPort(buf)
			if err != nil {
				return
			}
			var m struct {
				T string          `json:"t"`
				S json.RawMessage `json:"s"`
			}
			if json.Unmarshal(buf[:n], &m) != nil || m.T != "state" {
				continue
			}
			if ids[addr] == 0 {
				ids[addr] = len(ids) + 1
			}
			conn.WriteToUDPAddrPort([]byte(fmt.Sprintf(`{"t":"here","id":%d,"players":%d}`, ids[addr], len(ids))), addr)
			out := []byte(fmt.Sprintf(`{"t":"state","id":%d,"name":"x","s":%s}`, ids[addr], m.S))
			for other := range ids {
				if other != addr {
					conn.WriteToUDPAddrPort(out, other)
				}
			}
		}
	}()
	return conn.LocalAddr().String()
}

func TestRun(t *testing.T) {
	r, err := run(config{addr: fakeRelay(t), players: 5, interval: 50 * time.Millisecond,
		warmup: 200 * time.Millisecond, duration: 500 * time.Millisecond, drain: 100 * time.Millisecond, pid: -1})
	if err != nil {
		t.Fatal(err)
	}
	if r.measuredSent < 5*8 || r.expected != r.measuredSent*4 {
		t.Errorf("sent %d measured states, expected %d deliveries", r.measuredSent, r.expected)
	}
	if r.measuredRecv != r.expected {
		t.Errorf("delivered %d of %d on loopback", r.measuredRecv, r.expected)
	}
	if r.minPlayers != 5 || r.maxPlayers != 5 {
		t.Errorf("server said %d..%d players, want 5", r.minPlayers, r.maxPlayers)
	}
	if len(r.delays) == 0 || len(r.hereDelays) == 0 || r.sentBytes == 0 || r.recvBytes <= r.sentBytes {
		t.Errorf("counts: %d delays, %d here delays, %d B out, %d B in", len(r.delays), len(r.hereDelays),
			r.sentBytes, r.recvBytes)
	}
}
