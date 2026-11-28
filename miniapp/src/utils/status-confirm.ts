// Native WeChat modal button labels are limited to four characters.
const labels: Record<string, string> = {
  available: "确认可租", rented: "确认已租", offline: "确认下架",
};
export const statusConfirmText = (status: string) => labels[status] || "确定";
