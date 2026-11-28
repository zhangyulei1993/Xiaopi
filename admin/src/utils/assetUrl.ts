const apiBase = import.meta.env.VITE_API_BASE || 'https://api.xiaopizufang.cn/api'
const apiOrigin = new URL(apiBase, window.location.origin).origin

export const avatarUrl = (value?: string) => value?.startsWith('/') && !value.startsWith('//') ? apiOrigin + value : value
