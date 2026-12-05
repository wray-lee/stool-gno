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
	"bytes"
	"flag"
	"fmt"
	"io"
	"os"
	"os/exec"
	"regexp"
	"strconv"
	"strings"

	stool "stoolctl"
)

var realmPath = stool.RealmPath()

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
	case "receipt-id":
		err = receiptID(args)
	case "live":
		err = live(args)
	case "open":
		_, err = open(args)
	case "book":
		_, err = book(args)
	case "checkin":
		_, err = checkin(args)
	case "close":
		_, err = closeRound(args)
	case "help", "-h", "--help":
		if len(args) != 0 {
			fmt.Fprintf(os.Stderr, "error: unexpected argument %q\n", args[0])
			os.Exit(1)
		}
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
	"open": true, "book": true, "checkin": true, "close": true, "live": true, "receipt-id": true,
	"help": true, "-h": true, "--help": true,
}

// parseFlags rejects positional arguments left after flag parsing.
func parseFlags(fs *flag.FlagSet, args []string) error {
	if err := fs.Parse(args); err != nil {
		return err
	}
	if fs.NArg() != 0 {
		return fmt.Errorf("unexpected argument %q", fs.Arg(0))
	}
	return nil
}

// moveCommandFirst puts the subcommand ahead of any leading flags.
func moveCommandFirst(args []string) []string {
	for i := 0; i < len(args); i++ {
		a := args[i]
		if commands[a] {
			out := []string{a}
			out = append(out, args[:i]...)
			out = append(out, args[i+1:]...)
			return out
		}
		if !strings.HasPrefix(a, "-") {
			break
		}
		if !strings.Contains(a, "=") && a != "-h" && a != "--help" {
			i++ // skip a value flag; boolean help does not consume one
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
  live     -remote <rpc> -id <table> -round <round>    live browser clock

Writes (sign with a gnokey key):
  open     -remote <rpc> -key <key> -name <name> -seats <n> -deposit <ugnot> -window <blocks>
  book     -remote <rpc> -key <key> -id <table> [-round <round>]
  checkin  -remote <rpc> -key <key> -id <booking>
  close    -remote <rpc> -key <key> -id <table> -round <round>

Flags: -chainid (default dev), -gnokey (default gnokey), -gas-fee (default 1000000ugnot),
       -gas-wanted (default 300000000), -password-stdin (deliberate piping only), -realm (default ` + realmPath + `).`)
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
	fs := flag.NewFlagSet(name, flag.ContinueOnError)
	fs.SetOutput(io.Discard)
	fs.StringVar(&r.remote, "remote", "http://127.0.0.1:26657", "node RPC")
	fs.IntVar(&r.id, "id", 0, "table or booking id")
	fs.StringVar(&r.realm, "realm", realmPath, "realm path")
	fs.StringVar(&r.gnokey, "gnokey", "gnokey", "gnokey binary")
	return fs, r
}

func readRendered(args []string, prefix string) error {
	fs, r := newReadFlags("read")
	if err := parseFlags(fs, args); err != nil {
		return err
	}
	if prefix != "" && r.id < 1 {
		return fmt.Errorf("a positive -id is required")
	}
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

func receiptID(args []string) error {
	fs, r := newReadFlags("receipt-id")
	if err := parseFlags(fs, args); err != nil {
		return err
	}
	if r.id < 1 {
		return fmt.Errorf("receipt-id needs a positive -id")
	}
	v, err := eval(r.gnokey, r.remote, r.realm, "BookingRound("+strconv.Itoa(r.id)+")")
	if err != nil {
		return err
	}
	round, err := typedInt64(v)
	if err != nil {
		return err
	}
	fmt.Printf("BOOKING ID:  %d\nROUND:      %d\n", r.id, round)
	return nil
}

func escrow(args []string) error {
	fs, r := newReadFlags("escrow")
	round := fs.Int64("round", 0, "round number")
	if err := parseFlags(fs, args); err != nil {
		return err
	}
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
	amount, err := typedInt64(bal)
	if err != nil {
		return err
	}
	fmt.Printf("balance %s ugnot\n", formatUgnot(amount))
	sub := "round/" + strconv.Itoa(r.id) + "/" + strconv.FormatInt(*round, 10)
	fmt.Printf("derive  chain.DerivePkgSubAddr(%s, %s) is the address above\n", quote(r.realm), quote(sub))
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
	remote        string
	chainid       string
	key           string
	gnokey        string
	realm         string
	gasWanted     int64
	gasFee        string
	passwordStdin bool
}

func newTxFlags(name string) (*flag.FlagSet, *txFlags) {
	t := &txFlags{}
	fs := flag.NewFlagSet(name, flag.ContinueOnError)
	fs.SetOutput(io.Discard)
	fs.StringVar(&t.remote, "remote", "http://127.0.0.1:26657", "node RPC")
	fs.StringVar(&t.chainid, "chainid", "dev", "chain id")
	fs.StringVar(&t.key, "key", "", "gnokey key name to sign with")
	fs.StringVar(&t.gnokey, "gnokey", "gnokey", "gnokey binary")
	fs.Int64Var(&t.gasWanted, "gas-wanted", 300000000, "gas limit")
	fs.StringVar(&t.gasFee, "gas-fee", "1000000ugnot", "gas fee")
	fs.BoolVar(&t.passwordStdin, "password-stdin", false, "read the key password from stdin")
	fs.StringVar(&t.realm, "realm", realmPath, "realm path")
	return fs, t
}

func open(args []string) (txResult, error) {
	fs, t := newTxFlags("open")
	name := fs.String("name", "", "table name")
	seats := fs.Int("seats", 0, "number of seats")
	deposit := fs.Int64("deposit", 0, "deposit per seat, in ugnot")
	window := fs.Int64("window", 0, "round length in blocks")
	if err := parseFlags(fs, args); err != nil {
		return txResult{}, err
	}
	if *name == "" || len(*name) > 64 || *seats < 1 || *seats > 50 || *deposit < 0 || *deposit > 1_000_000_000 || *window < 1 || *window > 1_000_000 {
		return txResult{}, fmt.Errorf("open needs a name (1-64 chars), seats 1-50, deposit 0-1000000000 ugnot and window 1-1000000")
	}
	result, err := tx(t, "OpenTable", *name, strconv.Itoa(*seats), strconv.FormatInt(*deposit, 10), strconv.FormatInt(*window, 10))
	if err == nil && result.id > 0 {
		fmt.Printf("TABLE ID:   %d\n", result.id)
	}
	return result, err
}

func book(args []string) (txResult, error) {
	fs, t := newTxFlags("book")
	id := fs.Int("id", 0, "table id")
	expectedRound := fs.Int64("round", 0, "expected round (default: current next round)")
	if err := parseFlags(fs, args); err != nil {
		return txResult{}, err
	}
	if *id < 1 {
		return txResult{}, fmt.Errorf("book needs a positive -id")
	}
	roundValue, err := eval(t.gnokey, t.remote, t.realm, "CurrentRound(TableWindow("+strconv.Itoa(*id)+"))+1")
	if err != nil {
		return txResult{}, err
	}
	round, err := typedInt64(roundValue)
	if err != nil {
		return txResult{}, fmt.Errorf("invalid round %q: %w", roundValue, err)
	}
	if round < 1 {
		return txResult{}, fmt.Errorf("invalid next round %d", round)
	}
	if *expectedRound > 0 && *expectedRound != round {
		return txResult{}, fmt.Errorf("stale booking round %d: table is now taking bookings for round %d; refresh book -round %d", *expectedRound, round, round)
	}
	v, err := eval(t.gnokey, t.remote, t.realm, "TableDeposit("+strconv.Itoa(*id)+")")
	if err != nil {
		return txResult{}, err
	}
	dep, err := typedInt64(v)
	if err != nil {
		return txResult{}, fmt.Errorf("invalid deposit %q: %w", v, err)
	}
	if dep < 0 || dep > 1_000_000_000 {
		return txResult{}, fmt.Errorf("deposit %d ugnot is outside the allowed range", dep)
	}
	result, err := tx(t, "Book", strconv.Itoa(*id), strconv.FormatInt(round, 10), "send", strconv.FormatInt(dep, 10))
	if err == nil && result.id > 0 {
		fmt.Printf("BOOKING ID:  %d (round %d)\n", result.id, round)
	}
	return result, err
}

func checkin(args []string) (txResult, error) {
	fs, t := newTxFlags("checkin")
	id := fs.Int("id", 0, "booking id")
	if err := parseFlags(fs, args); err != nil {
		return txResult{}, err
	}
	if *id < 1 {
		return txResult{}, fmt.Errorf("checkin needs a positive -id")
	}
	return tx(t, "CheckIn", strconv.Itoa(*id))
}

func closeRound(args []string) (txResult, error) {
	fs, t := newTxFlags("close")
	id := fs.Int("id", 0, "table id")
	round := fs.Int64("round", 0, "round to settle")
	if err := parseFlags(fs, args); err != nil {
		return txResult{}, err
	}
	if *id < 1 || *round < 1 {
		return txResult{}, fmt.Errorf("close needs a positive -id and -round")
	}
	return tx(t, "CloseRound", strconv.Itoa(*id), strconv.FormatInt(*round, 10))
}

// txCommand builds the gnokey argv without touching a key or node.
func txCommand(t *txFlags, fn string, args ...string) ([]string, error) {
	if t.key == "" {
		return nil, fmt.Errorf("%s needs -key", strings.ToLower(fn))
	}
	if t.gasWanted < 1 {
		return nil, fmt.Errorf("-gas-wanted must be positive")
	}
	fee, err := parseCoin(t.gasFee)
	if err != nil || fee <= 0 {
		return nil, fmt.Errorf("-gas-fee must be a positive ugnot amount, e.g. 1000000ugnot")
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
	cmd = append(cmd, "-gas-fee", t.gasFee, "-gas-wanted", strconv.FormatInt(t.gasWanted, 10),
		"-broadcast", "-remote", t.remote, "-chainid", t.chainid)
	if t.passwordStdin {
		cmd = append(cmd, "-insecure-password-stdin")
	}
	cmd = append(cmd, t.key)
	return cmd, nil
}

// txResult carries the committed booking id alongside the transaction result.
type txResult struct {
	id int
}

// tx calls a realm function. A trailing "send", <ugnot> pair attaches coins.
func tx(t *txFlags, fn string, args ...string) (txResult, error) {
	cmd, err := txCommand(t, fn, args...)
	if err != nil {
		return txResult{}, err
	}
	var stdin io.Reader
	if t.passwordStdin {
		stdin = os.Stdin
	}
	out, err := runWithStdin(t.gnokey, stdin, cmd...)
	if err != nil {
		return txResult{}, fmt.Errorf("%w\n%s", err, out)
	}
	var result txResult
	for _, line := range strings.Split(out, "\n") {
		l := strings.TrimSpace(line)
		if strings.HasPrefix(l, "(") && strings.Contains(l, " int)") && (fn == "Book" || fn == "OpenTable") {
			start := strings.Index(l, "(")
			end := strings.Index(l, " int)")
			if start >= 0 && end > start {
				id, parseErr := strconv.Atoi(l[start+1 : end])
				if parseErr == nil {
					result.id = id
				}
			}
		}
		if strings.HasPrefix(l, "OK") || strings.HasPrefix(l, "GAS USED") ||
			strings.HasPrefix(l, "HEIGHT") || strings.HasPrefix(l, "TX HASH") || strings.HasPrefix(l, "(") {
			fmt.Println(l)
		}
	}
	return result, nil
}

func run(bin string, args ...string) (string, error) {
	return runWithStdin(bin, strings.NewReader("\n"), args...)
}

func runWithStdin(bin string, stdin io.Reader, args ...string) (string, error) {
	cmd := exec.Command(bin, args...)
	cmd.Stdin = stdin
	var stdout, stderr bytes.Buffer
	cmd.Stdout = &stdout
	cmd.Stderr = &stderr
	err := cmd.Run()
	out := stdout.String()
	if stderr.Len() > 0 {
		if out != "" {
			out += "\n"
		}
		out += stderr.String()
	}
	if err != nil {
		return string(out), fmt.Errorf("%s %s: %w", bin, strings.Join(args, " "), err)
	}
	return string(out), nil
}

// parseCoin accepts only positive integer ugnot amounts.
func parseCoin(s string) (int64, error) {
	amount, ok := strings.CutSuffix(s, "ugnot")
	if !ok {
		return 0, fmt.Errorf("missing ugnot denom")
	}
	return strconv.ParseInt(amount, 10, 64)
}

// typedInt64 parses gnokey's "(4000000 int64)" strictly: a malformed answer
// must never turn a deposit or a balance into 0.
func typedInt64(s string) (int64, error) {
	s = strings.TrimSpace(s)
	value, ok := strings.CutSuffix(s, " int64)")
	if !ok || !strings.HasPrefix(value, "(") {
		return 0, fmt.Errorf("expected an int64 value")
	}
	return strconv.ParseInt(value[1:], 10, 64)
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
