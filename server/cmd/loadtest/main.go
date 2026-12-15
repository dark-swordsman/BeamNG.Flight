// Load test for the Flight server (#158, docs/feature-specs/network.md "Load"): many headless players in one
// process, each speaking the companion's side of protocol 1 (its own UDP socket, so the server sees a separate
// player), to measure the server at 10, 100, 1,000+ players without games.
//
// How it runs, in plain words:
//   - N players join (each sends a whole state every Interval, as the companion does, starts staggered across the
//     interval): position drifting, a COM frequency, push to talk now and then.
//   - After Warmup (everyone joined, buffers settled) the measuring window of Duration starts; states sent in it carry
//     "m": 1. Every player stamps its states with its number, a sequence number and the send time (one process, one
//     clock, so the delay is just receive time minus send time).
//   - At the end it waits Drain for stragglers, then reports: bytes per player and in total each way (UDP payload;
//     add 28 bytes a datagram for IPv4 + UDP headers), delivery delay of relayed states (median, 99th percentile,
//     max) and of the server's "here" answers, loss (each measured state should reach the other N-1), and the
//     server's CPU and memory when it runs on this machine (Linux /proc; -pid, or found by its name).
//
// The extra fields ("lt") ride inside the state, which the server passes on untouched and games ignore.
//
// Build and run (in server/): go build -o build/loadtest ./cmd/loadtest && build/loadtest -players 100
// The server must allow that many: beamng-flight-server -max 2000.
package main

import (
	"encoding/json"
	"flag"
	"fmt"
	"math"
	"math/rand"
	"net"
	"os"
	"path/filepath"
	"runtime"
	"sort"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"syscall"
	"time"
)

type config struct {
	addr     string
	players  int
	interval time.Duration
	warmup   time.Duration
	duration time.Duration
	drain    time.Duration
	pid      int // the server's, for CPU and memory; 0: look for it by name, -1: don't
}

func main() {
	var c config
	flag.StringVar(&c.addr, "server", "127.0.0.1:51940", "Flight server host:port")
	flag.IntVar(&c.players, "players", 10, "headless players")
	flag.DurationVar(&c.interval, "interval", time.Second, "time between a player's states (the companion: 1 s)")
	flag.DurationVar(&c.warmup, "warmup", 3*time.Second, "time to join and settle before measuring")
	flag.DurationVar(&c.duration, "duration", 10*time.Second, "measuring window")
	flag.DurationVar(&c.drain, "drain", 2*time.Second, "wait after the window for late states")
	flag.IntVar(&c.pid, "pid", 0, "server process id for CPU and memory (0: find beamng-flight-server here, -1: skip)")
	flag.Parse()
	r, err := run(c)
	if err != nil {
		fmt.Fprintln(os.Stderr, "loadtest:", err)
		os.Exit(1)
	}
	r.print(os.Stdout)
}

// What one player counts; written by its own goroutines only, read after they stop.
type stats struct {
	sentBytes, recvBytes atomic.Int64
	sentPkts, recvPkts   atomic.Int64
	measuredSent         atomic.Int64 // states with "m" sent
	measuredRecv         atomic.Int64 // others' states with "m" received
	hereCount, refused   atomic.Int64
	lastPlayers          atomic.Int64 // what the server's last "here" said
	lastSend             atomic.Int64 // ns since start of our latest state, for the "here" round trip
	mu                   sync.Mutex
	delays, hereDelays   []time.Duration // measured only
	refusedReason        string
}

type stamp struct {
	P   int   `json:"p"`   // player number
	Seq int   `json:"seq"` // per player
	TS  int64 `json:"ts"`  // send time, ns since start
	M   int   `json:"m,omitempty"`
}

// A state as the game sends it (net.lua), plus the stamp.
type state struct {
	Com []float64 `json:"com"`
	Tx  *float64  `json:"tx,omitempty"`
	Lat float64   `json:"lat"`
	Lon float64   `json:"lon"`
	Alt float64   `json:"alt"`
	Agl float64   `json:"agl"`
	LT  stamp     `json:"lt"`
}

type outMsg struct {
	T     string `json:"t"`
	Proto int    `json:"proto"`
	Name  string `json:"name"`
	S     state  `json:"s"`
}

type inMsg struct {
	T       string `json:"t"`
	Players int64  `json:"players"`
	Reason  string `json:"reason"`
	S       struct {
		LT stamp `json:"lt"`
	} `json:"s"`
}

type result struct {
	cfg                    config
	window                 time.Duration
	sentBytes, recvBytes   int64
	sentPkts, recvPkts     int64
	measuredSent           int64
	measuredRecv           int64
	expected               int64
	delays, hereDelays     []time.Duration
	minPlayers, maxPlayers int64
	refused                int64
	refusedReason          string
	srvCPU                 float64 // percent of one core over the window; <0 unknown
	srvRSS, srvHWM         int64   // kB
	srvNote                string
	ownCPU                 float64 // this process, percent of one core over the window
	perPlayerRecvMin       int64
	perPlayerRecvMax       int64
}

func run(c config) (*result, error) {
	if c.players < 1 || c.interval <= 0 {
		return nil, fmt.Errorf("need -players >= 1 and -interval > 0")
	}
	raddr, err := net.ResolveUDPAddr("udp", c.addr)
	if err != nil {
		return nil, err
	}
	start := time.Now()
	var measuring atomic.Bool
	players := make([]*stats, c.players)
	conns := make([]*net.UDPConn, c.players)
	for i := range conns {
		conn, err := net.DialUDP("udp", nil, raddr)
		if err != nil {
			for _, c := range conns[:i] {
				c.Close()
			}
			return nil, fmt.Errorf("socket %d: %w (raise the open file limit: ulimit -n)", i+1, err)
		}
		conn.SetReadBuffer(4 << 20) // (capped by net.core.rmem_max)
		conns[i] = conn
		players[i] = &stats{}
	}

	stop := make(chan struct{})
	var senders, readers sync.WaitGroup
	for i := range conns {
		readers.Add(1)
		go func(conn *net.UDPConn, st *stats) {
			defer readers.Done()
			read(conn, st, start, &measuring)
		}(conns[i], players[i])
		senders.Add(1)
		go func(i int) {
			defer senders.Done()
			send(i, conns[i], players[i], c, start, &measuring, stop)
		}(i)
	}

	time.Sleep(c.warmup)
	cpu0, cpuErr := serverCPU(c.pid)
	own0 := ownCPU()
	t0 := time.Now()
	var before []int64
	for _, st := range players { // (bytes counted from the window's start only)
		before = append(before, st.sentBytes.Load(), st.recvBytes.Load(), st.sentPkts.Load(), st.recvPkts.Load())
	}
	measuring.Store(true)
	time.Sleep(c.duration)
	measuring.Store(false)
	window := time.Since(t0)
	cpu1, _ := serverCPU(c.pid)
	own1 := ownCPU()
	var after []int64
	for _, st := range players {
		after = append(after, st.sentBytes.Load(), st.recvBytes.Load(), st.sentPkts.Load(), st.recvPkts.Load())
	}
	close(stop)
	senders.Wait()
	time.Sleep(c.drain)
	for _, conn := range conns {
		conn.Write([]byte(`{"t":"bye"}`))
		conn.Close()
	}
	readers.Wait()

	r := &result{cfg: c, window: window, srvCPU: -1, minPlayers: math.MaxInt64,
		perPlayerRecvMin: math.MaxInt64}
	for i, st := range players {
		d := func(k int) int64 { return after[4*i+k] - before[4*i+k] }
		r.sentBytes += d(0)
		r.recvBytes += d(1)
		r.sentPkts += d(2)
		r.recvPkts += d(3)
		r.perPlayerRecvMin = min(r.perPlayerRecvMin, d(1))
		r.perPlayerRecvMax = max(r.perPlayerRecvMax, d(1))
		r.measuredSent += st.measuredSent.Load()
		r.measuredRecv += st.measuredRecv.Load()
		r.delays = append(r.delays, st.delays...)
		r.hereDelays = append(r.hereDelays, st.hereDelays...)
		n := st.lastPlayers.Load()
		r.minPlayers, r.maxPlayers = min(r.minPlayers, n), max(r.maxPlayers, n)
		r.refused += st.refused.Load()
		if st.refusedReason != "" {
			r.refusedReason = st.refusedReason
		}
	}
	r.expected = r.measuredSent * int64(c.players-1)
	r.ownCPU = 100 * (own1 - own0).Seconds() / window.Seconds()
	if cpuErr != nil {
		r.srvNote = cpuErr.Error()
	} else {
		r.srvCPU = 100 * (cpu1.cpu - cpu0.cpu).Seconds() / window.Seconds()
		r.srvRSS, r.srvHWM = cpu1.rss, cpu1.hwm
	}
	return r, nil
}

// send: one player's states, every interval from a random start within the first one (as players join at random).
func send(i int, conn *net.UDPConn, st *stats, c config, start time.Time, measuring *atomic.Bool, stop chan struct{}) {
	rng := rand.New(rand.NewSource(int64(i) + 1))
	lat, lon := 47+rng.Float64(), 8+rng.Float64() // (somewhere 1 deg square; the server doesn't care)
	hdg := rng.Float64() * 2 * math.Pi
	com := 118 + float64(rng.Intn(19))
	msg := outMsg{T: "state", Proto: 1, Name: "load" + strconv.Itoa(i+1)}
	select {
	case <-time.After(time.Duration(rng.Int63n(int64(c.interval)))):
	case <-stop:
		return
	}
	tick := time.NewTicker(c.interval)
	defer tick.Stop()
	for seq := 1; ; seq++ {
		// ~120 kt drift, push to talk about one state in ten (as a companion sends one soon after a change)
		lat += 0.0005 * math.Cos(hdg)
		lon += 0.0005 * math.Sin(hdg)
		khz := math.Round(com*1000*1000) / 1000
		msg.S = state{Com: []float64{khz, 121500}, Lat: lat, Lon: lon, Alt: 1500 + 10*rng.Float64(), Agl: 1200}
		if rng.Intn(10) == 0 {
			msg.S.Tx = &khz
		}
		m := measuring.Load()
		msg.S.LT = stamp{P: i + 1, Seq: seq, TS: int64(time.Since(start))}
		if m {
			msg.S.LT.M = 1
		}
		b, _ := json.Marshal(msg)
		st.lastSend.Store(msg.S.LT.TS)
		if _, err := conn.Write(b); err == nil {
			st.sentBytes.Add(int64(len(b)))
			st.sentPkts.Add(1)
			if m {
				st.measuredSent.Add(1)
			}
		}
		select {
		case <-tick.C:
		case <-stop:
			return
		}
	}
}

// read: what comes back to one player, until its socket closes.
func read(conn *net.UDPConn, st *stats, start time.Time, measuring *atomic.Bool) {
	buf := make([]byte, 2048)
	for {
		n, err := conn.Read(buf)
		if err != nil {
			if strings.Contains(err.Error(), "closed") {
				return
			}
			continue // (e.g. ICMP refused before the server is up)
		}
		now := int64(time.Since(start))
		st.recvBytes.Add(int64(n))
		st.recvPkts.Add(1)
		var msg inMsg
		if json.Unmarshal(buf[:n], &msg) != nil {
			continue
		}
		switch msg.T {
		case "state":
			if msg.S.LT.M == 1 {
				st.measuredRecv.Add(1)
				st.mu.Lock()
				st.delays = append(st.delays, time.Duration(now-msg.S.LT.TS))
				st.mu.Unlock()
			}
		case "here":
			st.hereCount.Add(1)
			st.lastPlayers.Store(msg.Players)
			// The answer to our latest state: a round trip. (An answer slower than the interval pairs with the next
			// send and reads short; the relayed states' delay shows that case.)
			if measuring.Load() {
				st.mu.Lock()
				st.hereDelays = append(st.hereDelays, time.Duration(now-st.lastSend.Load()))
				st.mu.Unlock()
			}
		case "refused":
			st.refused.Add(1)
			st.mu.Lock()
			st.refusedReason = msg.Reason
			st.mu.Unlock()
		}
	}
}

type procStats struct {
	cpu      time.Duration // user + system
	rss, hwm int64         // kB: now, peak
}

// serverCPU reads the server's CPU time and memory from /proc (Linux, same machine). pid 0: find it by name.
func serverCPU(pid int) (procStats, error) {
	if pid < 0 {
		return procStats{}, fmt.Errorf("skipped (-pid -1)")
	}
	if pid == 0 {
		matches, _ := filepath.Glob("/proc/[0-9]*/comm")
		for _, m := range matches {
			// (comm is cut to 15 characters: "beamng-flight-s")
			if b, err := os.ReadFile(m); err == nil && strings.HasPrefix("beamng-flight-server", strings.TrimSpace(string(b))) &&
				len(strings.TrimSpace(string(b))) >= 15 {
				pid, _ = strconv.Atoi(filepath.Base(filepath.Dir(m)))
				break
			}
		}
		if pid == 0 {
			return procStats{}, fmt.Errorf("no beamng-flight-server on this machine (run the test on the server's machine, or -pid)")
		}
	}
	stat, err := os.ReadFile(fmt.Sprintf("/proc/%d/stat", pid))
	if err != nil {
		return procStats{}, err
	}
	// Fields after the ")" that ends the name; utime and stime are the 14th and 15th of the whole line.
	f := strings.Fields(string(stat[strings.LastIndexByte(string(stat), ')')+1:]))
	if len(f) < 13 {
		return procStats{}, fmt.Errorf("odd /proc/%d/stat", pid)
	}
	ut, _ := strconv.ParseInt(f[11], 10, 64)
	stt, _ := strconv.ParseInt(f[12], 10, 64)
	const hz = 100 // USER_HZ, 100 on Linux
	ps := procStats{cpu: time.Duration(ut+stt) * time.Second / hz}
	status, _ := os.ReadFile(fmt.Sprintf("/proc/%d/status", pid))
	for _, line := range strings.Split(string(status), "\n") {
		var v int64
		if _, err := fmt.Sscanf(line, "VmRSS: %d kB", &v); err == nil {
			ps.rss = v
		} else if _, err := fmt.Sscanf(line, "VmHWM: %d kB", &v); err == nil {
			ps.hwm = v
		}
	}
	return ps, nil
}

// ownCPU: this process's CPU time, to tell when the load generator itself is the limit.
func ownCPU() time.Duration {
	var ru syscall.Rusage
	syscall.Getrusage(syscall.RUSAGE_SELF, &ru)
	return time.Duration(ru.Utime.Nano() + ru.Stime.Nano())
}

func pct(d []time.Duration, p float64) time.Duration {
	if len(d) == 0 {
		return 0
	}
	return d[min(len(d)-1, int(p*float64(len(d))))]
}

func rate(bytes int64, d time.Duration) string {
	v := float64(bytes) / d.Seconds()
	switch {
	case v >= 1e6:
		return fmt.Sprintf("%.1f MB/s", v/1e6)
	case v >= 1e3:
		return fmt.Sprintf("%.1f kB/s", v/1e3)
	}
	return fmt.Sprintf("%.0f B/s", v)
}

func (r *result) print(w *os.File) {
	n := int64(r.cfg.players)
	sec := r.window.Seconds()
	fmt.Fprintf(w, "Flight server load test: %d players at %s against %s, measured %.1f s\n",
		n, r.cfg.interval, r.cfg.addr, sec)
	if r.refused > 0 {
		fmt.Fprintf(w, "  REFUSED %d times: %s\n", r.refused, r.refusedReason)
	}
	fmt.Fprintf(w, "  server says %d..%d players connected\n", r.minPlayers, r.maxPlayers)
	avg := func(b int64) int64 {
		if r.sentPkts == 0 {
			return 0
		}
		return b / r.sentPkts
	}
	fmt.Fprintf(w, "  to server:   %s total, %s per player (%d datagrams/s, %d B each)\n",
		rate(r.sentBytes, r.window), rate(r.sentBytes/n, r.window), int64(float64(r.sentPkts)/sec), avg(r.sentBytes))
	fmt.Fprintf(w, "  from server: %s total, %s per player (%s..%s), %d datagrams/s\n",
		rate(r.recvBytes, r.window), rate(r.recvBytes/n, r.window), rate(r.perPlayerRecvMin, r.window),
		rate(r.perPlayerRecvMax, r.window), int64(float64(r.recvPkts)/sec))
	loss := 0.0
	if r.expected > 0 {
		loss = 100 * (1 - float64(r.measuredRecv)/float64(r.expected))
	}
	sort.Slice(r.delays, func(i, j int) bool { return r.delays[i] < r.delays[j] })
	sort.Slice(r.hereDelays, func(i, j int) bool { return r.hereDelays[i] < r.hereDelays[j] })
	fmt.Fprintf(w, "  relayed states: %d of %d delivered, loss %.2f%%; delay median %v, p99 %v, max %v\n",
		r.measuredRecv, r.expected, loss, pct(r.delays, 0.5).Round(time.Microsecond),
		pct(r.delays, 0.99).Round(time.Microsecond), pct(r.delays, 1).Round(time.Microsecond))
	fmt.Fprintf(w, "  here round trip: median %v, p99 %v\n", pct(r.hereDelays, 0.5).Round(time.Microsecond),
		pct(r.hereDelays, 0.99).Round(time.Microsecond))
	if r.srvCPU >= 0 {
		fmt.Fprintf(w, "  server: CPU %.0f%% of a core, memory %d kB (peak %d kB)\n", r.srvCPU, r.srvRSS, r.srvHWM)
	} else {
		fmt.Fprintf(w, "  server CPU and memory: %s\n", r.srvNote)
	}
	fmt.Fprintf(w, "  this load test: CPU %.0f%% of a core (near %d00%%: it is the limit, not the server)\n",
		r.ownCPU, runtimeCPUs())
}

func runtimeCPUs() int { return runtime.NumCPU() }
