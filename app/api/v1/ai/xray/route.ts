import { acquireAiPermit } from "@/lib/ai-chat-request";
import { xray, xrayEnabled, type XRayRequest } from "@/lib/ai-xray";
import { apiData, apiError, NativeApiError } from "@/lib/native-api/http";
import { authenticateNativeRequest } from "@/lib/native-api/tokens";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";

// A small paused frame (about 480x270 JPEG) as base64, plus the cast list.
const MAX_BODY_BYTES = 256 * 1024;
const MAX_IMAGE_CHARS = 200 * 1024;

/**
 * X-Ray for the TV app's pause screen: who of the cast is in this frame, and a
 * line on the moment. One vision request per pause.
 */
export async function POST(request: Request) {
  try {
    const claims = await authenticateNativeRequest(request);
    if (!xrayEnabled) {
      throw new NativeApiError(503, "configuration_error", "X-Ray is not configured.");
    }
    const body = await readBody(request);
    const releasePermit = acquireAiPermit(`xray:${claims.ownerId}`);
    if (!releasePermit) {
      throw new NativeApiError(429, "rate_limited", "Too many X-Ray requests. Try again in a moment.");
    }
    try {
      return apiData(await xray(body));
    } finally {
      releasePermit();
    }
  } catch (error) {
    return apiError(error);
  }
}

async function readBody(request: Request): Promise<XRayRequest> {
  const length = Number(request.headers.get("content-length"));
  if (Number.isFinite(length) && length > MAX_BODY_BYTES) {
    throw new NativeApiError(413, "bad_request", "Request body is too large.");
  }
  const text = await request.text();
  if (text.length > MAX_BODY_BYTES) {
    throw new NativeApiError(413, "bad_request", "Request body is too large.");
  }
  let o: Record<string, unknown>;
  try {
    const parsed: unknown = JSON.parse(text);
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) throw new Error();
    o = parsed as Record<string, unknown>;
  } catch {
    throw new NativeApiError(400, "bad_request", "Invalid JSON request body.");
  }
  const image = o.image;
  if (typeof image !== "string" || !image || image.length > MAX_IMAGE_CHARS || !/^[A-Za-z0-9+/=]+$/.test(image)) {
    throw new NativeApiError(400, "bad_request", "image is invalid.");
  }
  const title = typeof o.title === "string" ? o.title.trim().slice(0, 200) : "";
  if (!title) throw new NativeApiError(400, "bad_request", "title is required.");
  const str = (v: unknown, max: number) =>
    typeof v === "string" && v.trim() ? v.trim().slice(0, max) : null;
  const num = (v: unknown) =>
    typeof v === "number" && Number.isFinite(v) && v >= 0 ? Math.floor(v) : null;
  const cast = (Array.isArray(o.cast) ? o.cast : [])
    .slice(0, 40)
    .map((c) => {
      const r = (c ?? {}) as Record<string, unknown>;
      return { name: str(r.name, 120), character: str(r.character, 160) };
    })
    .filter((c): c is { name: string; character: string | null } => c.name != null);
  return {
    image,
    title,
    year: str(o.year, 8),
    season: num(o.season),
    episode: num(o.episode),
    episodeName: str(o.episodeName, 200),
    positionSec: num(o.positionSec),
    cast,
  };
}
