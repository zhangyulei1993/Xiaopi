import { sessionAccount } from "./session";

type AvatarCropCacheKey = "xiaopi-avatar-crop-source" | "xiaopi-avatar-crop-result";

export function storeAvatarCropValue(key: AvatarCropCacheKey, account: string, value: unknown) {
  if (account && sessionAccount() === account) uni.setStorageSync(key, { account, value });
}

export function takeAvatarCropValue<T>(key: AvatarCropCacheKey): T | undefined {
  const cached = uni.getStorageSync(key) as { account?: string; value?: T } | undefined;
  uni.removeStorageSync(key);
  const account = sessionAccount();
  return account && cached?.account === account ? cached.value : undefined;
}
