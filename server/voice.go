// Voice (#155, docs/feature-specs/network.md "Voice"): frames of a player's speech, passed on by frequency.
//
// A voice frame is one binary datagram (not JSON: it comes 50 times a second while someone talks), big-endian:
//
//	byte 0      'V' (a JSON message starts with '{', so the two never mix)
//	byte 1      codec: 1 = mu-law (G.711), 8 kHz mono, one byte a sample
//	bytes 2-3   sequence number of the talker's frames (wraps), so a listener can place a frame after a loss
//	bytes 4-7   the frequency, kHz (the radio's channel number, e.g. 118005)
//	bytes 8-11  the talker's id: 0 from the talker, filled in by the server
//	bytes 12-   the sound (20 ms: 160 bytes for mu-law)
//
// The server reads only the frequency and the talker. It passes a frame to every other player whose radios are
// tuned to that frequency (their latest state's "com"), and nowhere else: a frequency's voice costs only its
// listeners. A frame from someone who isn't a player (no state yet) is dropped.
package main

import (
	"encoding/binary"
	"encoding/json"
	"math"
	"net/netip"
)

const (
	voiceMark   = 'V'
	voiceHeader = 12
	maxCom      = 8 // frequencies kept per player (a plane has two or three COMs)
)

// tunedTo: the kHz of a state's "com" list ([118005, 121500]); nothing when it has none or it isn't a list.
func tunedTo(state json.RawMessage) []uint32 {
	var s struct {
		Com []any `json:"com"`
	}
	if json.Unmarshal(state, &s) != nil {
		return nil
	}
	var out []uint32
	for _, v := range s.Com {
		f, ok := v.(float64)
		if !ok || f <= 0 || f > math.MaxUint32 || len(out) == maxCom {
			continue
		}
		out = append(out, uint32(math.Round(f)))
	}
	return out
}

func (s *Server) onVoice(data []byte, addr netip.AddrPort) {
	p, ok := s.players[addr]
	if !ok || len(data) <= voiceHeader {
		return
	}
	khz := binary.BigEndian.Uint32(data[4:8])
	// (data is the read buffer, reused for the next datagram: the copy sent is our own)
	out := make([]byte, len(data))
	copy(out, data)
	binary.BigEndian.PutUint32(out[8:12], uint32(p.id))
	// LATER: by distance too (dark, 2026-12-15): send only to listeners within radio range of the talker (the nearby
	// filter, Load in network.md), once the server keeps positions; for now each listener's game decides.
	for other, q := range s.players {
		if other == addr {
			continue
		}
		for _, f := range q.com {
			if f == khz {
				s.sendRaw(other, out)
				break
			}
		}
	}
}
