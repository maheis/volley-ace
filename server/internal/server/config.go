package server

import (
	"crypto/rand"
	"crypto/subtle"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"os"
	"path/filepath"
	"strconv"
	"strings"

	"golang.org/x/crypto/argon2"
)

const (
	defaultListenAddress = "127.0.0.1:8443"
	minimumPINLength     = 8
	argonMemoryKiB       = 19456
	argonIterations      = 2
	argonParallelism     = 1
	argonSaltLength      = 16
	argonKeyLength       = 32
)

type Config struct {
	ListenAddress string `json:"listen_address"`
	ServerPIN     string `json:"server_pin"`
	DataDirectory string `json:"data_directory,omitempty"`
}

func LoadConfig(path string) (Config, error) {
	fileInfo, err := os.Lstat(path)
	if err != nil {
		return Config{}, fmt.Errorf("stat config: %w", err)
	}
	if !fileInfo.Mode().IsRegular() {
		return Config{}, errors.New("config must be a regular file, not a symlink or special file")
	}
	if err := os.Chmod(path, 0o600); err != nil {
		return Config{}, fmt.Errorf("secure config permissions: %w", err)
	}

	file, err := os.Open(path)
	if err != nil {
		return Config{}, fmt.Errorf("open config: %w", err)
	}
	defer file.Close()

	decoder := json.NewDecoder(file)
	decoder.DisallowUnknownFields()
	var config Config
	if err := decoder.Decode(&config); err != nil {
		return Config{}, fmt.Errorf("decode config: %w", err)
	}
	if err := decoder.Decode(&struct{}{}); !errors.Is(err, io.EOF) {
		return Config{}, errors.New("config must contain exactly one JSON object")
	}

	if config.ListenAddress == "" {
		config.ListenAddress = defaultListenAddress
	}
	if config.DataDirectory == "" {
		config.DataDirectory = "/var/lib/volleyace-server"
	}
	if !filepath.IsAbs(config.DataDirectory) {
		return Config{}, errors.New("data_directory must be an absolute path")
	}
	if err := validateListenAddress(config.ListenAddress); err != nil {
		return Config{}, err
	}
	if config.ServerPIN == "" {
		return Config{}, errors.New("server_pin must be set in the config")
	}

	if isArgon2idHash(config.ServerPIN) {
		if _, err := parseArgon2idHash(config.ServerPIN); err != nil {
			return Config{}, fmt.Errorf("invalid server_pin hash: %w", err)
		}
		return config, nil
	}
	if strings.HasPrefix(config.ServerPIN, "$argon2id$") {
		return Config{}, errors.New("server_pin looks like an Argon2id hash but is malformed")
	}
	if err := validatePIN(config.ServerPIN); err != nil {
		return Config{}, err
	}

	hashedPIN, err := hashPIN(config.ServerPIN)
	if err != nil {
		return Config{}, fmt.Errorf("hash server_pin: %w", err)
	}
	config.ServerPIN = hashedPIN
	if err := writeConfigAtomically(path, config); err != nil {
		return Config{}, fmt.Errorf("replace plaintext server_pin with hash: %w", err)
	}
	return config, nil
}

func validateListenAddress(address string) error {
	host, port, err := net.SplitHostPort(address)
	if err != nil {
		return fmt.Errorf("invalid listen_address: %w", err)
	}
	ip := net.ParseIP(host)
	if ip == nil || !ip.IsLoopback() {
		return errors.New("listen_address must use a loopback IP; expose HTTPS only through the reverse proxy")
	}
	portNumber, err := strconv.Atoi(port)
	if err != nil || portNumber < 1 || portNumber > 65535 {
		return errors.New("listen_address must use a valid TCP port")
	}
	return nil
}

func validatePIN(pin string) error {
	if len(pin) < minimumPINLength {
		return fmt.Errorf("server_pin must contain at least %d characters", minimumPINLength)
	}
	var hasUpper, hasLower, hasDigit bool
	for _, character := range pin {
		switch {
		case character >= 'A' && character <= 'Z':
			hasUpper = true
		case character >= 'a' && character <= 'z':
			hasLower = true
		case character >= '0' && character <= '9':
			hasDigit = true
		}
	}
	if !hasUpper || !hasLower || !hasDigit {
		return errors.New("server_pin must contain uppercase, lowercase and numeric characters")
	}
	return nil
}

func hashPIN(pin string) (string, error) {
	salt := make([]byte, argonSaltLength)
	if _, err := rand.Read(salt); err != nil {
		return "", err
	}
	key := argon2.IDKey([]byte(pin), salt, argonIterations, argonMemoryKiB, argonParallelism, argonKeyLength)
	return fmt.Sprintf("$argon2id$v=19$m=%d,t=%d,p=%d$%s$%s",
		argonMemoryKiB,
		argonIterations,
		argonParallelism,
		base64.RawStdEncoding.EncodeToString(salt),
		base64.RawStdEncoding.EncodeToString(key),
	), nil
}

type argon2idHash struct {
	memory      uint32
	iterations  uint32
	parallelism uint8
	salt        []byte
	key         []byte
}

func isArgon2idHash(value string) bool {
	return strings.HasPrefix(value, "$argon2id$")
}

func parseArgon2idHash(value string) (argon2idHash, error) {
	parts := strings.Split(value, "$")
	if len(parts) != 6 || parts[1] != "argon2id" || parts[2] != "v=19" {
		return argon2idHash{}, errors.New("unsupported PHC format")
	}

	parameters := make(map[string]uint64, 3)
	for _, parameter := range strings.Split(parts[3], ",") {
		key, rawValue, found := strings.Cut(parameter, "=")
		if !found {
			return argon2idHash{}, errors.New("malformed Argon2id parameters")
		}
		parsedValue, err := strconv.ParseUint(rawValue, 10, 32)
		if err != nil {
			return argon2idHash{}, errors.New("malformed Argon2id parameter value")
		}
		parameters[key] = parsedValue
	}
	memory := parameters["m"]
	iterations := parameters["t"]
	parallelism := parameters["p"]
	if memory < 8*1024 || memory > 256*1024 || iterations < 1 || iterations > 10 || parallelism < 1 || parallelism > 8 {
		return argon2idHash{}, errors.New("Argon2id parameters are outside accepted limits")
	}
	salt, err := base64.RawStdEncoding.DecodeString(parts[4])
	if err != nil || len(salt) < 16 || len(salt) > 64 {
		return argon2idHash{}, errors.New("invalid Argon2id salt")
	}
	key, err := base64.RawStdEncoding.DecodeString(parts[5])
	if err != nil || len(key) < 16 || len(key) > 64 {
		return argon2idHash{}, errors.New("invalid Argon2id output")
	}
	return argon2idHash{
		memory:      uint32(memory),
		iterations:  uint32(iterations),
		parallelism: uint8(parallelism),
		salt:        salt,
		key:         key,
	}, nil
}

func verifyPIN(encodedHash, pin string) bool {
	parsed, err := parseArgon2idHash(encodedHash)
	if err != nil {
		return false
	}
	key := argon2.IDKey([]byte(pin), parsed.salt, parsed.iterations, parsed.memory, parsed.parallelism, uint32(len(parsed.key)))
	return subtle.ConstantTimeCompare(key, parsed.key) == 1
}

func writeConfigAtomically(path string, config Config) error {
	directory := filepath.Dir(path)
	file, err := os.CreateTemp(directory, ".server-config-*.tmp")
	if err != nil {
		return err
	}
	temporaryPath := file.Name()
	defer os.Remove(temporaryPath)
	if err := file.Chmod(0o600); err != nil {
		file.Close()
		return err
	}
	encoder := json.NewEncoder(file)
	encoder.SetIndent("", "  ")
	if err := encoder.Encode(config); err != nil {
		file.Close()
		return err
	}
	if err := file.Sync(); err != nil {
		file.Close()
		return err
	}
	if err := file.Close(); err != nil {
		return err
	}
	if err := os.Rename(temporaryPath, path); err != nil {
		return err
	}
	directoryFile, err := os.Open(directory)
	if err != nil {
		return err
	}
	defer directoryFile.Close()
	return directoryFile.Sync()
}
