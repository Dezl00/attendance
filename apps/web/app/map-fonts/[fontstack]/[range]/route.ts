import { GLYPHS } from "../../glyphs-data";

// Serves MapLibre glyph PBFs for IBM Plex Sans Arabic (the app font),
// generated with fontnik from the bundled TTFs. Italic has no Plex Arabic
// cut, so it falls back to Regular.
export async function GET(
  _request: Request,
  { params }: { params: Promise<{ fontstack: string; range: string }> },
) {
  const { fontstack, range } = await params;
  const name = decodeURIComponent(fontstack);
  const key = range.replace(/\.pbf$/, "");
  const stack =
    GLYPHS[name] ??
    (name.endsWith(" Italic") ? GLYPHS["IBM Plex Sans Arabic"] : undefined);
  const base64 = stack?.[key];
  if (!base64) {
    return new Response("Not found", { status: 404 });
  }
  return new Response(Buffer.from(base64, "base64"), {
    headers: {
      "Content-Type": "application/x-protobuf",
      "Cache-Control": "public, max-age=31536000, immutable",
    },
  });
}
