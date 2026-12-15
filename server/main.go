// BeamNG.Flight server: the meeting point of the flight network (#151, docs/feature-specs/network.md).
//
// A small relay anyone can run (beside a BeamNG.Earth or BeamMP server, or alone for friends); the BeamNG.Flight
// project hosts none. Players' companions send it their state over UDP; it passes each one on to every other player
// (relay.go). It keeps nothing but who is connected, and knows nothing of the game: what's in a state is the
// players' business.
//
// Build: go build (one static binary, standard library only). Run: beamng-flight-server [-port 51940] [-max 64]
package main

import (
	"flag"
	"log"
	"net"
	"os"
	"os/signal"
	"strconv"
	"syscall"
)

func main() {
	host := flag.String("host", "0.0.0.0", "address to listen on (default: all)")
	port := flag.Int("port", defaultPort, "UDP port")
	max := flag.Int("max", 64, "most players at once")
	flag.Parse()

	addr, err := net.ResolveUDPAddr("udp", net.JoinHostPort(*host, strconv.Itoa(*port)))
	if err != nil {
		log.Fatalf("E address: %v", err)
	}
	conn, err := net.ListenUDP("udp", addr)
	if err != nil {
		log.Fatalf("E listen: %v", err)
	}
	srv := NewServer(conn, *max)
	srv.log.Printf("I BeamNG.Flight server %s (protocol %d) on UDP %v, up to %d players", version, proto, addr, *max)

	stop := make(chan os.Signal, 1)
	signal.Notify(stop, os.Interrupt, syscall.SIGTERM)
	go func() { <-stop; conn.Close() }()
	srv.Serve()
}
