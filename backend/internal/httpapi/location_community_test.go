package httpapi

import (
	"io"
	"net/http"
	"strings"
	"testing"
)

func TestCommunitySearchScopeDoesNotRestrictGeneralSearch(t *testing.T) {
	s := testServer(&fakeStore{})
	s.config.TencentMapKey = "test-key"
	s.config.TestFakeMapEnabled = false
	token, err := s.tokens.issue("operator", roleAdmin)
	if err != nil {
		t.Fatal(err)
	}
	s.httpClient = &http.Client{Transport: roundTripFunc(func(*http.Request) (*http.Response, error) {
		body := `{"status":0,"data":[{"title":"万科魅力之城","location":{"lat":30.4,"lng":114.4}},{"title":"万科魅力之城[公交站]","location":{"lat":30.4,"lng":114.4}}]}`
		return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader(body))}, nil
	})}
	for _, tc := range []struct {
		query string
		count int
	}{{"", 2}, {"&scope=community", 1}} {
		r := performRequest(t, s.Handler(), http.MethodGet, "/api/v1/admin/location/search?keyword=万科"+tc.query, nil, token)
		if r.Code != 200 {
			t.Fatal(r.Body.String())
		}
		if got := len(responseData[[]locationSearchItem](t, r)); got != tc.count {
			t.Fatalf("scope %s: got %d want %d", tc.query, got, tc.count)
		}
	}
}

func TestCommunitySearchRejectsTransitAndSubpoints(t *testing.T) {
	for _, tc := range []struct {
		title, category string
		want            bool
	}{
		{"万科魅力之城", "房产小区:住宅区", true},
		{"高新四路万科魅力之城[公交站]", "", false},
		{"万科魅力之城公交站", "交通设施:公交车站", false},
		{"凤凰花园三期-25栋", "房产小区", false},
		{"凤凰花园三期-南门", "房产小区", false},
		{"万科魅力之城便利店", "购物", false},
		{"佛祖岭社区A区", "", true},
		{"湖北经济学院家属区", "房产小区:住宅区", true},
	} {
		t.Run(tc.title, func(t *testing.T) {
			if got := isCommunitySearchResult(tc.title, tc.category); got != tc.want {
				t.Fatalf("got %v, want %v", got, tc.want)
			}
		})
	}
}
