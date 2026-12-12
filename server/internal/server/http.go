package server

import (
	"encoding/json"
	"net"
	"net/http"
	"path/filepath"
	"strconv"
	"strings"
	"time"
)

type statusResponse struct {
	Status  string `json:"status"`
	Version string `json:"version"`
}

func NewHandler(encodedPIN string) http.Handler {
	return newHandler(encodedPIN, nil, nil)
}

func NewHandlerWithSharing(encodedPIN, directory string) (http.Handler, error) {
	store, err := newPublicationStore(directory)
	if err != nil {
		return nil, err
	}
	registry, err := openPersonRegistry(filepath.Join(directory, ".person-registry"))
	if err != nil {
		return nil, err
	}
	return newHandler(encodedPIN, store, registry), nil
}

func newHandler(encodedPIN string, store *publicationStore, registry *personRegistry) http.Handler {
	limiter := newIPLockout()
	mux := http.NewServeMux()
	if store != nil {
		store.register(mux)
	}
	if registry != nil {
		registry.registerRoutes(mux)
	}
	mux.HandleFunc("GET /api/v1/status", func(writer http.ResponseWriter, _ *http.Request) {
		writer.Header().Set("Content-Type", "application/json")
		writer.WriteHeader(http.StatusOK)
		_ = json.NewEncoder(writer).Encode(statusResponse{
			Status:  "ok",
			Version: "0.1.0",
		})
	})
	return authenticate(encodedPIN, limiter, mux)
}

func authenticate(encodedPIN string, limiter *ipLockout, next http.Handler) http.Handler {
	return http.HandlerFunc(func(writer http.ResponseWriter, request *http.Request) {
		clientIP := requestClientIP(request)
		if retryAfter := limiter.retryAfter(clientIP); retryAfter > 0 {
			writer.Header().Set("Retry-After", strconv.Itoa(int(retryAfter.Round(time.Second).Seconds())))
			writeError(writer, http.StatusTooManyRequests, "temporarily blocked")
			return
		}

		const bearerPrefix = "Bearer "
		authorization := request.Header.Get("Authorization")
		if !strings.HasPrefix(authorization, bearerPrefix) {
			retryAfter := limiter.recordFailure(clientIP)
			if retryAfter > 0 {
				writer.Header().Set("Retry-After", strconv.Itoa(int(retryAfter.Round(time.Second).Seconds())))
				writeError(writer, http.StatusTooManyRequests, "temporarily blocked")
				return
			}
			writer.Header().Set("WWW-Authenticate", "Bearer")
			writeError(writer, http.StatusUnauthorized, "invalid or missing bearer token")
			return
		}
		select {
		case limiter.verify <- struct{}{}:
			defer func() { <-limiter.verify }()
		case <-request.Context().Done():
			return
		default:
			writer.Header().Set("Retry-After", "1")
			writeError(writer, http.StatusServiceUnavailable, "authentication capacity reached")
			return
		}
		if !verifyPIN(encodedPIN, strings.TrimPrefix(authorization, bearerPrefix)) {
			retryAfter := limiter.recordFailure(clientIP)
			if retryAfter > 0 {
				writer.Header().Set("Retry-After", strconv.Itoa(int(retryAfter.Round(time.Second).Seconds())))
				writeError(writer, http.StatusTooManyRequests, "temporarily blocked")
				return
			}
			writer.Header().Set("WWW-Authenticate", "Bearer")
			writeError(writer, http.StatusUnauthorized, "invalid or missing bearer token")
			return
		}

		limiter.recordSuccess(clientIP)
		next.ServeHTTP(writer, request)
	})
}

func requestClientIP(request *http.Request) string {
	remoteHost, _, err := net.SplitHostPort(request.RemoteAddr)
	if err != nil {
		remoteHost = request.RemoteAddr
	}
	remoteIP := net.ParseIP(remoteHost)
	if remoteIP == nil {
		return "unknown"
	}
	if remoteIP.IsLoopback() {
		forwardedIP := net.ParseIP(strings.TrimSpace(request.Header.Get("X-Real-IP")))
		if forwardedIP != nil {
			return forwardedIP.String()
		}
	}
	return remoteIP.String()
}

func writeError(writer http.ResponseWriter, status int, message string) {
	writer.Header().Set("Content-Type", "application/json")
	writer.WriteHeader(status)
	_ = json.NewEncoder(writer).Encode(map[string]string{"error": message})
}
