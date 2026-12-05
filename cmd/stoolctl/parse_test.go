package main

import (
	"reflect"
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

func TestMoveCommandFirst(t *testing.T) {
	for _, tc := range []struct{ in, want []string }{
		{[]string{"-key", "close", "-remote=local", "book", "-id", "1"}, []string{"book", "-key", "close", "-remote=local", "-id", "1"}},
		{[]string{"board", "-remote", "table"}, []string{"board", "-remote", "table"}},
		{[]string{"bad", "-key", "book"}, []string{"bad", "-key", "book"}},
	} {
		if got := moveCommandFirst(tc.in); !reflect.DeepEqual(got, tc.want) {
			t.Errorf("%q -> %q, want %q", tc.in, got, tc.want)
		}
	}
}
