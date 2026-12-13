import { ImageResponse } from "next/og";

// Next reads `size` and `contentType` to wire the route as a static asset
// served at /apple-icon.png. iOS Add-to-Home-Screen needs PNG specifically —
// SVG apple-touch-icons get ignored on most iOS Safari builds, which is why
// the home-screen tile was rendering the "S" letter fallback. PNG via
// ImageResponse keeps us source-of-truth-on-vector while emitting a real
// raster file iOS will actually use.
export const size = { width: 180, height: 180 };
export const contentType = "image/png";

export default function AppleIcon() {
  return new ImageResponse(
    (
      <div
        style={{
          width: "100%",
          height: "100%",
          backgroundColor: "#0a0a0b",
          display: "flex",
          alignItems: "center",
          justifyContent: "center",
        }}
      >
        {/* 140-of-180 leaves a ~22px ring of breathing room — plenty of
            safe-zone clearance once iOS rounds the tile to its squircle. */}
        <svg
          width="140"
          height="140"
          viewBox="0 0 1024 1024"
          fill="none"
          xmlns="http://www.w3.org/2000/svg"
        >
          <path
            d="M282.353 331.294H741.648A90.353 90.353 0 0 1 832.001 421.647H304.941A22.588 22.588 0 0 0 304.941 466.824H741.648A90.353 90.353 0 0 1 832.001 557.176V602.353A90.353 90.353 0 0 1 741.648 692.706H282.353A90.353 90.353 0 0 1 192 602.353H719.059A22.588 22.588 0 0 0 719.059 557.176H282.353A90.353 90.353 0 0 1 192 466.824V421.647A90.353 90.353 0 0 1 282.353 331.294Z"
            fill="white"
          />
        </svg>
      </div>
    ),
    size,
  );
}
