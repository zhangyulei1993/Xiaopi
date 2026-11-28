package httpapi

import (
	"regexp"
	"strings"
)

var nonCommunitySuffix = regexp.MustCompile(`(?:公交站|公交车站|地铁站|地铁口|停车场|售楼部|售楼处|营销中心|商铺|便利店|超市|餐厅|酒店|银行|营业厅|门诊部|[东南西北]门|出入口|入口|出口)[\]】)）\s]*$`)

func isCommunitySearchResult(title, category string) bool {
	title = strings.TrimSpace(title)
	if title == "" || isBuildingPointName(title) || nonCommunitySuffix.MatchString(title) {
		return false
	}
	for _, excluded := range []string{"公交", "地铁", "餐饮", "购物", "酒店", "银行", "医疗", "停车场"} {
		if strings.Contains(category, excluded) {
			return false
		}
	}
	return true
}
