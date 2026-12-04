// Command stoolctl is a small command line client for the Stool realm.
//
// It shells out to gnokey for queries and transactions, so it handles no keys
// itself and needs no RPC client: everything it prints comes from vm/qeval
// against the node you point it at.
//
//	stoolctl board   -remote <rpc>
//	stoolctl table   -remote <rpc> -id 1
//	stoolctl receipt -remote <rpc> -id 1
//	stoolctl escrow  -remote <rpc> -id 1 -round 2
//	stoolctl open    -remote <rpc> -key alice -name BackRoom -seats 4 -deposit 2000000 -window 5
//	stoolctl book    -remote <rpc> -key bob   -id 1
//	stoolctl checkin -remote <rpc> -key bob   -id 1
//	stoolctl close   -remote <rpc> -key bob   -id 1 -round 2
//
// The read commands only need gnokey on PATH (or -gnokey). The write commands
// sign with the named gnokey key; book reads the table deposit from chain
// state and sends it, so the caller passes no amount.
package main

import (
	"flag"
	"fmt"
	"os"
	"os/exec"
	"regexp"
	"strconv"
	"strings"
)

const realmPath = "gno.land/r/stool"

func main() {
	// Accept "stoolctl <flags> <command>" and "stoolctl <command> <flags>".
	os.Args = append(os.Args[:1], moveCommandFirst(os.Args[1:])...)
	if len(os.Args) < 2 {
		usage()
		os.Exit(2)
	}
	cmd, args := os.Args[1], os.Args[2:]
	var err error
	switch cmd {
	case "board":
		err = readRendered(args, "")
	case "table":
		err = readRendered(args, "t/")
	case "receipt":
		err = readRendered(args, "b/")
	case "escrow":
		err = escrow(args)
	case "open":
		err = open(args)
	case "book":
		err = book(args)
	case "checkin":
		err = checkin(args)
	case "close":
		err = closeRound(args)
	case "help", "-h", "--help":
		usage()
	default:
		fmt.Fprintf(os.Stderr, "unknown command %q\n\n", cmd)
		usage()
		os.Exit(2)
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, "error:", err)
		os.Exit(1)
	}
}

var commands = map[string]bool{
	"board": true, "table": true, "receipt": true, "escrow": true,
	"open": true, "book": true, "checkin": true, "close": true,
	"help": true, "-h": true, "--help": true,
}

// moveCommandFirst puts the subcommand ahead of any leading flags.
func moveCommandFirst(args []string) []string {
	for i, a := range args {
		if commands[a] {
			out := []string{a}
			out = append(out, args[:i]...)
			out = append(out, args[i+1:]...)
			return out
		}
	}
	return args
}

func usage() {
	fmt.Println(`stoolctl - command line client for the Stool realm

Reads (no key, just gnokey):
  board    -remote <rpc>
  table    -remote <rpc> -id <table>
  receipt  -remote <rpc> -id <booking>
  escrow   -remote <rpc> -id <table> -round <round>

Writes (sign with a gnokey key):
  open     -remote <rpc> -key <key> -name <name> -seats <n> -deposit <ugnot> -window <blocks>
  book     -remote <rpc> -key <key> -id <table>
  checkin  -remote <rpc> -key <key> -id <booking>
  close    -remote <rpc> -key <key> -id <table> -round <round>

Flags: -chainid (default dev), -gnokey (default gnokey), -realm (default gno.land/r/stool).`)
}

// ---------------------------------------------------------------------------
// reads

type readFlags struct {
	remote string
	id     int
	realm  string
	gnokey string
}

func newReadFlags(name string) (*flag.FlagSet, *readFlags) {
	r := &readFlags{}
	fs := flag.NewFlagSet(name, flag.ExitOnError)
	fs.StringVar(&r.remote, "remote", "http://127.0.0.1:26657", "node RPC")
	fs.IntVar(&r.id, "id", 0, "table or booking id")
	fs.StringVar(&r.realm, "realm", realmPath, "realm path")
	fs.StringVar(&r.gnokey, "gnokey", "gnokey", "gnokey binary")
	return fs, r
}

func readRendered(args []string, prefix string) error {
	fs, r := newReadFlags("read")
	fs.Parse(args)
	expr := "Render(" + quote(prefix) + ")"
	if prefix != "" {
		expr = "Render(" + quote(prefix+strconv.Itoa(r.id)) + ")"
	}
	v, err := eval(r.gnokey, r.remote, r.realm, expr)
	if err != nil {
		return err
	}
	out := unescapeBody(v)
	fmt.Print(out)
	if !strings.HasSuffix(out, "\n") {
		fmt.Println()
	}
	return nil
}

func escrow(args []string) error {
	fs, r := newReadFlags("escrow")
	round := fs.Int64("round", 0, "round number")
	fs.Parse(args)
	if r.id <= 0 || *round <= 0 {
		return fmt.Errorf("escrow needs -id and -round")
	}
	at := strconv.Itoa(r.id) + ", " + strconv.FormatInt(*round, 10)
	addr, err := eval(r.gnokey, r.remote, r.realm, "RoundAddress("+at+")")
	if err != nil {
		return err
	}
	bal, err := eval(r.gnokey, r.remote, r.realm, "EscrowBalance("+at+")")
	if err != nil {
		return err
	}
	fmt.Printf("round   %d of table %d\n", *round, r.id)
	fmt.Printf("address %s\n", addr)
	fmt.Printf("balance %s ugnot\n", formatUgnot(uintFromTyped(bal)))
	sub := "round/" + strconv.Itoa(r.id) + "/" + strconv.FormatInt(*round, 10)
	fmt.Printf("derive  chain.DerivePkgSubAddr(%s, %s) is the address above\n", quote(strings.TrimPrefix(r.realm, "gno.land/r/")), quote(sub))
	return nil
}

// eval runs vm/qeval through gnokey and returns the data line.
func eval(gnokey, remote, realm, expr string) (string, error) {
	out, err := run(gnokey, "query", "vm/qeval", "-data", realm+"."+expr, "-remote", remote)
	if err != nil {
		return "", err
	}
	for _, line := range strings.Split(out, "\n") {
		if strings.HasPrefix(line, "data: ") {
			return unquote(strings.TrimSpace(strings.TrimPrefix(line, "data: "))), nil
		}
	}
	return "", fmt.Errorf("no data in gnokey output: %s", strings.TrimSpace(out))
}

// ---------------------------------------------------------------------------
// writes

type txFlags struct {
	remote  string
	chainid string
	key     string
	gnokey  string
	realm   string
}

func newTxFlags(name string) (*flag.FlagSet, *txFlags) {
	t := &txFlags{}
	fs := flag.NewFlagSet(name, flag.ExitOnError)
	fs.StringVar(&t.remote, "remote", "http://127.0.0.1:26657", "node RPC")
	fs.StringVar(&t.chainid, "chainid", "dev", "chain id")
	fs.StringVar(&t.key, "key", "", "gnokey key name to sign with")
	fs.StringVar(&t.gnokey, "gnokey", "gnokey", "gnokey binary")
	fs.StringVar(&t.realm, "realm", realmPath, "realm path")
	return fs, t
}

func open(args []string) error {
	fs, t := newTxFlags("open")
	name := fs.String("name", "", "table name")
	seats := fs.Int("seats", 0, "number of seats")
	deposit := fs.Int64("deposit", 0, "deposit per seat, in ugnot")
	window := fs.Int64("window", 0, "round length in blocks")
	fs.Parse(args)
	return tx(t, "OpenTable", *name, strconv.Itoa(*seats), strconv.FormatInt(*deposit, 10), strconv.FormatInt(*window, 10))
}

func book(args []string) error {
	fs, t := newTxFlags("book")
	id := fs.Int("id", 0, "table id")
	fs.Parse(args)
	v, err := eval(t.gnokey, t.remote, t.realm, "GetTable("+strconv.Itoa(*id)+")")
	if err != nil {
		return err
	}
	dep, err := depositFromTable(v)
	if err != nil {
		return err
	}
	return tx(t, "Book", strconv.Itoa(*id), "send", strconv.FormatInt(dep, 10))
}

func checkin(args []string) error {
	fs, t := newTxFlags("checkin")
	id := fs.Int("id", 0, "booking id")
	fs.Parse(args)
	return tx(t, "CheckIn", strconv.Itoa(*id))
}

func closeRound(args []string) error {
	fs, t := newTxFlags("close")
	id := fs.Int("id", 0, "table id")
	round := fs.Int64("round", 0, "round to settle")
	fs.Parse(args)
	return tx(t, "CloseRound", strconv.Itoa(*id), strconv.FormatInt(*round, 10))
}

// tx calls a realm function. A trailing "send", <ugnot> pair attaches coins.
func tx(t *txFlags, fn string, args ...string) error {
	if t.key == "" {
		return fmt.Errorf("%s needs -key", strings.ToLower(fn))
	}
	send := ""
	if n := len(args); n >= 2 && args[n-2] == "send" {
		send = args[n-1]
		args = args[:n-2]
	}
	cmd := []string{"maketx", "call", "-pkgpath", t.realm, "-func", fn}
	for _, a := range args {
		cmd = append(cmd, "-args", a)
	}
	if send != "" && send != "0" {
		cmd = append(cmd, "-send", send+"ugnot")
	}
	cmd = append(cmd, "-gas-fee", "2000000ugnot", "-gas-wanted", "30000000",
		"-broadcast", "-remote", t.remote, "-chainid", t.chainid, "-insecure-password-stdin", t.key)
	out, err := run(t.gnokey, cmd...)
	if err != nil {
		return fmt.Errorf("%w\n%s", err, out)
	}
	for _, line := range strings.Split(out, "\n") {
		l := strings.TrimSpace(line)
		if strings.HasPrefix(l, "OK") || strings.HasPrefix(l, "GAS USED") ||
			strings.HasPrefix(l, "HEIGHT") || strings.HasPrefix(l, "TX HASH") {
			fmt.Println(l)
		}
	}
	return nil
}

var reInt64 = regexp.MustCompile(`\(([0-9]+) int64\)`)

// depositFromTable pulls the ugnot deposit from the struct gnokey prints for
// GetTable. The deposit is the only int64 field, so its typed value is
// unambiguous.
func depositFromTable(v string) (int64, error) {
	m := reInt64.FindStringSubmatch(v)
	if m == nil {
		return 0, fmt.Errorf("cannot find the deposit in %q", v)
	}
	return strconv.ParseInt(m[1], 10, 64)
}

func run(bin string, args ...string) (string, error) {
	cmd := exec.Command(bin, args...)
	cmd.Stdin = strings.NewReader("\n") // empty passphrase for -insecure-password-stdin
	out, err := cmd.CombinedOutput()
	if err != nil {
		return string(out), fmt.Errorf("%s %s: %w", bin, strings.Join(args, " "), err)
	}
	return string(out), nil
}

// uintFromTyped reads the number out of gnokey's "(4000000 int64)".
func uintFromTyped(s string) int64 {
	s = strings.TrimSpace(strings.TrimPrefix(strings.TrimSuffix(s, ")"), "("))
	if i := strings.IndexByte(s, ' '); i > 0 {
		s = s[:i]
	}
	n, _ := strconv.ParseInt(s, 10, 64)
	return n
}

// formatUgnot prints a raw ugnot amount with thousands separators.
func formatUgnot(n int64) string {
	s := strconv.FormatInt(n, 10)
	neg := strings.HasPrefix(s, "-")
	if neg {
		s = s[1:]
	}
	var out []byte
	for i, c := range []byte(s) {
		if i > 0 && (len(s)-i)%3 == 0 {
			out = append(out, ',')
		}
		out = append(out, c)
	}
	if neg {
		return "-" + string(out)
	}
	return string(out)
}

// gnot prints micro-denominated ugnot as GNOT with 6 decimals trimmed.
func gnot(ugnot int64) string {
	if ugnot == 0 {
		return "0 GNOT"
	}
	whole, frac := ugnot/1000000, ugnot%1000000
	if frac == 0 {
		return strconv.FormatInt(whole, 10) + " GNOT"
	}
	f := strconv.FormatInt(frac+1000000, 10)[1:]
	f = strings.TrimRight(f, "0")
	return strconv.FormatInt(whole, 10) + "." + f + " GNOT"
}

// unescapeBody turns the escaped string gnokey prints for a Render value back
// into real newlines. eval strips the ("..." string) wrapper, so what is left
// is the body with Go escapes still in it.
func unescapeBody(s string) string {
	r := strings.NewReplacer(
		`\n`, "\n",
		`\t`, "\t",
		`\"`, `"`,
		`\\`, `\`,
	)
	return r.Replace(s)
}

func quote(s string) string {
	return strconv.Quote(s)
}

var (
	reString  = regexp.MustCompile(`^\("((?:[^"\\]|\\.)*)" string\)$`)
	reAddress = regexp.MustCompile(`^\("(g1[a-z0-9]+)" \.uverse\.address\)$`)
)

// unquote strips gnokey's typed-value wrapper: ("text" string) -> text.
func unquote(s string) string {
	s = strings.TrimSpace(s)
	if m := reAddress.FindStringSubmatch(s); m != nil {
		return m[1]
	}
	if m := reString.FindStringSubmatch(s); m != nil {
		return m[1]
	}
	return s
}
