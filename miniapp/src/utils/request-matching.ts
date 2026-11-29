import { normalizeCommunityName } from "./community-name";

export interface RequestMatchFilter { location: string; layout: string; budgetMin: number; budgetMax: number }
type MatchProperty = { community?: string; location?: string; areaLabel?: string; layout?: string; wholeLayout?: string; rentType?: string; rentMonthly: number; status: string; isMaterial?: boolean };
export function createRequestMatch(request: { location?: string; layout?: string; budgetMin?: number; budgetMax?: number; requestType?: string }, property?: { community?: string }): RequestMatchFilter {
  return { location: request.requestType === "appointment" && property?.community ? property.community : request.location || "", layout: request.layout || "", budgetMin: Number(request.budgetMin) || 0, budgetMax: Number(request.budgetMax) || 0 };
}
function clean(value: string) { return normalizeCommunityName(value).replace(/居室|居/g, "室"); }
export function matchesRequest(property: MatchProperty, filter: RequestMatchFilter): boolean {
  if (property.isMaterial || property.status !== "available") return false;
  const min = Number(filter.budgetMin), max = Number(filter.budgetMax);
  if (!Number.isFinite(min) || !Number.isFinite(max) || min < 0 || max < 0 || (max > 0 && min > max)) return false;
  if (property.rentMonthly < min || (max > 0 && property.rentMonthly > max)) return false;
  const location = clean(filter.location);
  if (location && ![property.community, property.location, property.areaLabel].some(value => clean(value || "").includes(location))) return false;
  const layout = clean(filter.layout);
  if (!layout || ["不限", "户型不限", "不限户型"].includes(layout)) return true;
  const actual = clean(property.wholeLayout || property.layout || "");
  const rooms = layout.match(/(\d+)室/), halls = layout.match(/(\d+)厅/);
  if (rooms && Number(actual.match(/(\d+)室/)?.[1]) !== Number(rooms[1])) return false;
  if (halls && Number(actual.match(/(\d+)厅/)?.[1]) !== Number(halls[1])) return false;
  for (const kind of ["整租", "合租"]) if (layout.includes(kind) && property.rentType !== kind) return false;
  const remainder = layout.replace(/\d+[室厅]|整租|合租/g, "");
  return !remainder || clean(`${property.layout || ""}${property.wholeLayout || ""}`).includes(remainder);
}
export function requestMatchSummary(filter: RequestMatchFilter): string {
  const min = Number(filter.budgetMin), max = Number(filter.budgetMax);
  const budget = max > 0 ? `${min}–${max}元/月` : min > 0 ? `≥${min}元/月` : "预算不限";
  return [filter.location || "地区不限", filter.layout || "户型不限", budget, "仅可租"].join(" · ");
}
