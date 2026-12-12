package server

import (
	"math"
	"testing"
)

func TestFormatPersonID(t *testing.T) {
	for _, test := range []struct {
		number uint64
		want   string
	}{
		{1, "A"}, {2, "B"}, {3, "C"}, {26, "Z"},
		{27, "AA"}, {28, "AB"}, {29, "AC"}, {52, "AZ"},
		{53, "BA"}, {702, "ZZ"}, {703, "AAA"},
		{math.MaxUint64, "GKGWBYLWRXTLPO"},
	} {
		got, err := formatPersonID(test.number)
		if err != nil || got != test.want {
			t.Errorf("formatPersonID(%d) = %q, %v; want %q", test.number, got, err, test.want)
		}
	}
	if _, err := formatPersonID(0); err == nil {
		t.Fatal("zero must not have a person ID")
	}
}
