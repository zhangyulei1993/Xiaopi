export type UploadMediaType = "image" | "video";

const supportedExtensions = {
  image: new Set(["jpg", "jpeg", "png", "webp"]),
  video: new Set(["mp4", "mov", "m4v", "3gp", "3g2"]),
};

export function supportsUploadPath(path: string, type: UploadMediaType): boolean {
  if (!path) return false;
  const filename = path.split(/[?#]/u, 1)[0].split("/").pop() || "";
  const extension = filename.match(/\.([a-z0-9]+)$/i)?.[1]?.toLowerCase();
  // Some devices return a temporary path without a suffix. The API inspects its bytes.
  return extension === undefined || supportedExtensions[type].has(extension);
}

export const uploadVideoFormatHint = "请选择手机相册里的 MP4、MOV 或 3GP 视频。";
export const uploadImageFormatHint = "请选择 JPG、PNG 或 WebP 图片";
