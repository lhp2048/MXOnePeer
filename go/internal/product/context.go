package product

import (
	"context"
	"net/http"
	"time"
)

func contextWith(r *http.Request, limit time.Duration) (context.Context, context.CancelFunc) {
	return context.WithTimeout(r.Context(), limit)
}
