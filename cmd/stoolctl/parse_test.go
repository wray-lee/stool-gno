package main

import (
	"flag"
	"io"
	"os"
	"path/filepath"
	"reflect"
	"slices"
	"strings"
	"testing"
)

func TestTypedInt64(t *testing.T) {
	for _, tc := range []struct {
		in   string
		want int64
		ok   bool
	}{
		{"(2000000 int64)", 2000000, true},
		{" (0 int64) ", 0, true},
		{"(2000000 string)", 0, false},
		{"(7 junk int64)", 0, false},
		{"(9223372036854775808 int64)", 0, false},
		{"garbage", 0, false},
		{"(-1 int64)", -1, true},
	} {
		got, err := typedInt64(tc.in)
		if (err == nil) != tc.ok || (tc.ok && got != tc.want) {
			t.Errorf("typedInt64(%q) = %d, %v", tc.in, got, err)
		}
	}
}

func TestParseFlagsRejectsArguments(t *testing.T) {
	fs := flag.NewFlagSet("test", flag.ContinueOnError)
	fs.SetOutput(io.Discard)
	id := fs.Int("id", 0, "id")
	for _, args := range [][]string{{"-id", "1", "extra"}, {"-id", "bad"}, {"-unknown"}, {"-id"}} {
		if err := parseFlags(fs, args); err == nil {
			t.Errorf("parseFlags(%q) succeeded", args)
		}
	}
	if err := parseFlags(fs, []string{"-id", "2"}); err != nil || *id != 2 {
		t.Fatalf("valid flags: id=%d err=%v", *id, err)
	}
}

func TestIDsMustBePositive(t *testing.T) {
	for _, tc := range []struct {
		name string
		args []string
		call func([]string) error
	}{
		{"table", []string{"-id", "0"}, func(a []string) error { return readRendered(a, "t/") }},
		{"receipt", []string{"-id", "-1"}, func(a []string) error { return readRendered(a, "b/") }},
		{"escrow", []string{"-id", "1", "-round", "0"}, escrow},
		{"receipt-id", []string{"-id", "0"}, receiptID},
		{"book", []string{"-id", "0"}, func(a []string) error { _, err := book(a); return err }},
		{"checkin", []string{"-id", "-1"}, func(a []string) error { _, err := checkin(a); return err }},
		{"close", []string{"-id", "1", "-round", "0"}, func(a []string) error { _, err := closeRound(a); return err }},
		{"open-seats", []string{"-key", "alice", "-name", "x", "-seats", "0", "-window", "1"}, func(a []string) error { _, err := open(a); return err }},
		{"open-window", []string{"-key", "alice", "-name", "x", "-seats", "1", "-window", "0"}, func(a []string) error { _, err := open(a); return err }},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if err := tc.call(tc.args); err == nil {
				t.Fatal("invalid input succeeded")
			}
		})
	}
}

func TestTxCommandGas(t *testing.T) {
	fs, tf := newTxFlags("book")
	if err := fs.Parse([]string{"-key", "alice", "-gas-fee", "2000000ugnot", "-gas-wanted", "400000000"}); err != nil {
		t.Fatal(err)
	}
	cmd, err := txCommand(tf, "Book", "1", "send", "100")
	if err != nil {
		t.Fatal(err)
	}
	joined := strings.Join(cmd, " ")
	for _, want := range []string{"-gas-fee 2000000ugnot", "-gas-wanted 400000000", "-send 100ugnot"} {
		if !strings.Contains(joined, want) {
			t.Errorf("command missing %q: %s", want, joined)
		}
	}
	for _, tc := range []struct {
		fee    string
		wanted int64
	}{{"0ugnot", 1}, {"-1ugnot", 1}, {"1", 1}, {"1other", 1}, {"1ugnot", 0}, {"1ugnot", -1}} {
		tf.gasFee, tf.gasWanted = tc.fee, tc.wanted
		if _, err := txCommand(tf, "Book", "1"); err == nil {
			t.Errorf("accepted gas fee=%q wanted=%d", tc.fee, tc.wanted)
		}
	}
}

func TestTxCommandPasswordStdin(t *testing.T) {
	for _, passwordStdin := range []bool{false, true} {
		fs, tf := newTxFlags("book")
		if err := fs.Parse([]string{"-key", "alice"}); err != nil {
			t.Fatal(err)
		}
		tf.passwordStdin = passwordStdin
		cmd, err := txCommand(tf, "Book", "1")
		if err != nil {
			t.Fatal(err)
		}
		if got := slices.Contains(cmd, "-insecure-password-stdin"); got != passwordStdin {
			t.Fatalf("password-stdin=%v: insecure flag present=%v: %v", passwordStdin, got, cmd)
		}
		if cmd[len(cmd)-1] != "alice" {
			t.Fatalf("key is not the final argument: %v", cmd)
		}
	}
}

func TestBookRejectsStaleRound(t *testing.T) {
	bin := filepath.Join(t.TempDir(), "gnokey")
	script := "#!/bin/sh\ncase \"$*\" in\n  *vm/qeval*CurrentRound*) echo 'data: (43 int64)' ;;\n  *) echo 'data: (2000000 int64)' ;;\nesac\n"
	if err := os.WriteFile(bin, []byte(script), 0700); err != nil {
		t.Fatal(err)
	}
	_, err := book([]string{"-gnokey", bin, "-key", "bob", "-id", "1", "-round", "42"})
	if err == nil || !strings.Contains(err.Error(), "stale booking round 42") {
		t.Fatalf("stale round error = %v", err)
	}
}

func TestTxDefaultUsesSecureTerminalAndForwardsStderr(t *testing.T) {
	bin := filepath.Join(t.TempDir(), "gnokey")
	script := "#!/bin/sh\ncase \" $* \" in *' -insecure-password-stdin '*) exit 9 ;; esac\necho 'prompt: Enter password.' >&2\necho 'OK!'\n"
	if err := os.WriteFile(bin, []byte(script), 0700); err != nil {
		t.Fatal(err)
	}
	out, err := runWithStdin(bin, nil, "maketx", "call")
	if err != nil || !strings.Contains(out, "prompt: Enter password.") || !strings.Contains(out, "OK!") {
		t.Fatalf("stderr was not forwarded: out=%q err=%v", out, err)
	}
}

func TestMoveCommandFirst(t *testing.T) {
	for _, tc := range []struct{ in, want []string }{
		{[]string{"-key", "close", "-remote=local", "book", "-id", "1"}, []string{"book", "-key", "close", "-remote=local", "-id", "1"}},
		{[]string{"board", "-remote", "table"}, []string{"board", "-remote", "table"}},
		{[]string{"bad", "-key", "book"}, []string{"bad", "-key", "book"}},
		{[]string{"-h", "board"}, []string{"-h", "board"}},
	} {
		if got := moveCommandFirst(tc.in); !reflect.DeepEqual(got, tc.want) {
			t.Errorf("%q -> %q, want %q", tc.in, got, tc.want)
		}
	}
}

func TestWriteStdoutIncludesIDs(t *testing.T) {
	bin := filepath.Join(t.TempDir(), "gnokey")
	script := "#!/bin/sh\ncase \"$*\" in\n  *vm/qeval*CurrentRound*) echo 'data: (42 int64)' ;;\n  *vm/qeval*TableDeposit*) echo 'data: (2000000 int64)' ;;\n  *OpenTable*) echo '(7 int)'; echo 'OK!' ;;\n  *Book*) echo '(9 int)'; echo 'OK!' ;;\n  *) echo 'OK!' ;;\nesac\n"
	if err := os.WriteFile(bin, []byte(script), 0700); err != nil {
		t.Fatal(err)
	}
	capture := func(fn func() error) string {
		t.Helper()
		old := os.Stdout
		r, w, err := os.Pipe()
		if err != nil {
			t.Fatal(err)
		}
		os.Stdout = w
		err = fn()
		w.Close()
		os.Stdout = old
		out, _ := io.ReadAll(r)
		r.Close()
		if err != nil {
			t.Fatal(err)
		}
		return string(out)
	}
	out := capture(func() error {
		_, err := open([]string{"-gnokey", bin, "-key", "alice", "-name", "x", "-seats", "2", "-deposit", "1", "-window", "1"})
		return err
	})
	if !strings.Contains(out, "(7 int)") || !strings.Contains(out, "TABLE ID:   7") {
		t.Fatalf("missing explicit table id: %s", out)
	}
	out = capture(func() error {
		_, err := book([]string{"-gnokey", bin, "-key", "bob", "-id", "1", "-round", "42"})
		return err
	})
	if !strings.Contains(out, "(9 int)") || !strings.Contains(out, "BOOKING ID:  9") {
		t.Fatalf("missing explicit booking id: %s", out)
	}
}
