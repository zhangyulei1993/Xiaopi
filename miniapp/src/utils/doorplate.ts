type Doorplate = { buildingNo?: string; unitNo?: string; roomNo?: string; doorplateLabel?: string };

/** Keep identifiers such as 302-1号房 intact instead of appending a second 室. */
export function formatDoorplate(item?: Doorplate) {
  if (!item) return "";
  if (item.doorplateLabel?.trim()) return item.doorplateLabel.trim();
  const building = String(item.buildingNo || "").trim();
  const unit = String(item.unitNo || "").trim();
  const room = String(item.roomNo || "").trim();
  return [
    building && (/^\d+$/.test(building) ? `${building}栋` : building),
    unit && (/单元$/.test(unit) ? unit : `${unit}单元`),
    room && (/(?:室|号房|房)$/.test(room) ? room : `${room}室`),
  ].filter(Boolean).join("");
}
