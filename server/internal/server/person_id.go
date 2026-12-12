package server

import "errors"

func formatPersonID(number uint64) (string, error) {
	if number == 0 {
		return "", errors.New("person ID must be positive")
	}
	var buffer [14]byte
	position := len(buffer)
	for number > 0 {
		number--
		position--
		buffer[position] = byte('A' + number%26)
		number /= 26
	}
	return string(buffer[position:]), nil
}
