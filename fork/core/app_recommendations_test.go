package core

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"strconv"
	"testing"
)

func TestNativeRecommendationsMoreEmptyBatchExhaustsGracefully(t *testing.T) {
	const cellID = "6952850996422770718"
	card := map[string]any{"group_id_type": 9, "video_data": []any{map[string]any{"series_id": "1", "title": "旧剧 1"}}}
	transport := sourceFixtureTransport(func(request *http.Request) (*http.Response, error) {
		query := request.URL.Query()
		offset, _ := strconv.Atoi(query.Get("offset"))
		body, _ := json.Marshal(map[string]any{
			"code": 0,
			"data": map[string]any{
				"has_more":    true,
				"next_offset": offset + 6,
				"session_id":  fmt.Sprintf("s-%d", offset),
				"cell_view":   map[string]any{"cell_data": []any{card}},
			},
		})
		return sourceFixtureResponse(request, http.StatusOK, string(body)), nil
	})
	engine := sourceFixtureEngine(t, transport)
	key := nativeRecommendationKey("find_drama")
	previous := make([]nativeDrama, 540)
	for i := range previous {
		previous[i] = nativeDrama{ID: fmt.Sprintf("hongguo:%d", i+1), Title: fmt.Sprintf("旧剧 %d", i+1)}
	}
	engine.catalogs[key] = previous
	engine.recommendations = map[string]nativeRecommendationState{
		"find_drama": {
			Query:   hongguoRecommendationQuery{Genre: "find_drama", Offset: 6, SessionID: "s0", CellID: cellID, ShowType: "506", Seen: []string{"hongguo:1"}},
			Page:    1,
			HasMore: true,
		},
	}

	got, err := engine.nativeRecommendations(context.Background(), nativeInput{Category: "find_drama", Command: "more"})
	if err != nil {
		t.Fatalf("expected no error on exhausted more, got %v", err)
	}
	if got.HasMore || len(got.Items) != 540 {
		t.Fatalf("unexpected result: hasMore=%v len=%d", got.HasMore, len(got.Items))
	}
	state := engine.recommendations["find_drama"]
	if state.HasMore || state.Query.Offset <= 18 || state.Query.SessionID == "s0" {
		t.Fatalf("state was not advanced and marked exhausted: %+v", state)
	}
}
