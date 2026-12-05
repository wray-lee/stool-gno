package main

import "testing"

func TestTypedInt64(t *testing.T) {
	for _, tc := range []struct {
		in   string
		want int64
		ok   bool
	}{
		{"(2000000 int64)", 2000000, true},
		{" (0 int64) ", 0, true},
		{"(2000000 string)", 0, false},
		{"garbage", 0, false},
		{"(-1 int64)", -1, true},
	} {
		got, err := typedInt64(tc.in)
		if (err == nil) != tc.ok || (tc.ok && got != tc.want) {
			t.Errorf("typedInt64(%q) = %d, %v", tc.in, got, err)
		}
	}
}
