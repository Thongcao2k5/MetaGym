const MAX_TOTAL_BYTES = 16 * 1024 * 1024; // 16 MB hard cap safe for Render Free RAM
const MAX_ITEM_BYTES = 1024 * 1024; // Cache items up to 1 MB
const TTL_MS = 15 * 60 * 1000; // 15 minutes

const entries = new Map();
let totalBytes = 0;

function makeKey(mediaId, isThumb) {
  return `${mediaId}:${isThumb ? 'thumb' : 'full'}`;
}

function removeKey(key) {
  const existing = entries.get(key);
  if (!existing) return;
  entries.delete(key);
  totalBytes = Math.max(0, totalBytes - existing.bytes.length);
}

/**
 * Returns a cached public media entry (`{ bytes, mimeType, etag }`) if present and fresh.
 */
export function getCachedPublicMedia(mediaId, isThumb, nowMs = Date.now()) {
  const key = makeKey(mediaId, isThumb);
  const existing = entries.get(key);
  if (!existing) return null;
  if (nowMs - existing.cachedAtMs > TTL_MS) {
    removeKey(key);
    return null;
  }
  // Refresh LRU order (oldest first, newest last)
  entries.delete(key);
  entries.set(key, existing);
  return {
    bytes: existing.bytes,
    mimeType: existing.mimeType,
    etag: existing.etag,
  };
}

/**
 * Stores a public media payload in the bounded in-memory LRU cache.
 */
export function setCachedPublicMedia(mediaId, isThumb, { bytes, mimeType, etag }, nowMs = Date.now()) {
  if (!Buffer.isBuffer(bytes) || bytes.length === 0 || bytes.length > MAX_ITEM_BYTES) {
    return false;
  }
  const key = makeKey(mediaId, isThumb);
  removeKey(key);
  while (totalBytes + bytes.length > MAX_TOTAL_BYTES && entries.size > 0) {
    const oldestKey = entries.keys().next().value;
    if (oldestKey === undefined) break;
    removeKey(oldestKey);
  }
  if (totalBytes + bytes.length > MAX_TOTAL_BYTES) {
    return false;
  }
  entries.set(key, {
    bytes,
    mimeType: mimeType || 'image/webp',
    etag,
    cachedAtMs: nowMs,
  });
  totalBytes += bytes.length;
  return true;
}

/**
 * Evicts both full and thumbnail cache entries for a deleted or replaced media asset.
 */
export function evictPublicMediaCache(mediaId) {
  if (!mediaId) return;
  removeKey(makeKey(mediaId, false));
  removeKey(makeKey(mediaId, true));
}

export function clearPublicMediaCache() {
  entries.clear();
  totalBytes = 0;
}

export function getPublicMediaCacheStats() {
  return {
    count: entries.size,
    totalBytes,
    maxTotalBytes: MAX_TOTAL_BYTES,
    maxItemBytes: MAX_ITEM_BYTES,
    ttlMs: TTL_MS,
  };
}
