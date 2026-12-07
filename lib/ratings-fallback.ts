import "server-only";

/**
 * OMDb leaves gaps: it rarely carries a Rotten Tomatoes score for a series, and it is slow to pick
 * up the IMDb rating of a new film. These fill them from the sources themselves, so a title shows
 * the two scores a search engine would. Both return null (never throw) and are cached for a day.
 */

const DAY = 60 * 60 * 24;
const UA =
  "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36";

export type RatingKind = "movie" | "series";

interface CinemetaMeta {
  name?: string;
  year?: string;
  releaseInfo?: string;
  imdbRating?: string;
  type?: string;
}

/** Stremio's Cinemeta mirrors IMDb's daily ratings by IMDb id; also gives the name and year. */
export async function cinemetaMeta(
  imdbId: string,
  kind: RatingKind,
): Promise<{ name: string | null; year: number | null; imdbRating: number | null; kind: RatingKind } | null> {
  try {
    const res = await fetch(`https://v3-cinemeta.strem.io/meta/${kind}/${encodeURIComponent(imdbId)}.json`, {
      next: { revalidate: DAY },
    });
    if (!res.ok) return null;
    const meta = ((await res.json()) as { meta?: CinemetaMeta }).meta;
    if (!meta?.name) return null;
    // Cinemeta answers under either kind: trust the type it gives back.
    if (meta.type && meta.type !== kind) return null;
    const rating = Number(meta.imdbRating);
    const year = parseInt(meta.year ?? meta.releaseInfo ?? "", 10);
    return {
      name: meta.name,
      year: Number.isFinite(year) ? year : null,
      imdbRating: Number.isFinite(rating) && rating > 0 ? rating : null,
      kind,
    };
  } catch {
    return null;
  }
}

function normalise(name: string) {
  return name
    .toLowerCase()
    .normalize("NFKD")
    .replace(/[̀-ͯ]/g, "")
    .replace(/&amp;/g, "and")
    .replace(/&/g, "and")
    .replace(/[^a-z0-9]+/g, "");
}

function decode(text: string) {
  return text
    .replace(/&#39;|&#x27;/g, "'")
    .replace(/&quot;/g, '"')
    .replace(/&amp;/g, "&")
    .trim();
}

/**
 * The Tomatometer from Rotten Tomatoes' own search: the result of the right kind whose name
 * matches exactly and whose year is within one of ours. Null when it has no score yet.
 */
export async function rottenTomatoesScore(
  name: string,
  year: number | null,
  kind: RatingKind,
): Promise<number | null> {
  try {
    const url = `https://www.rottentomatoes.com/search?search=${encodeURIComponent(name)}`;
    const res = await fetch(url, { headers: { "User-Agent": UA }, next: { revalidate: DAY } });
    if (!res.ok) return null;
    const page = await res.text();
    const want = kind === "series" ? "tvSeries" : "movie";
    const sections = page.split("<search-page-result").slice(1);
    const section = sections.find((s) => new RegExp(`\\btype="${want}"`).test(s.slice(0, 400)));
    if (!section) return null;
    const target = normalise(name);
    for (const row of section.split("<search-page-media-row").slice(1)) {
      const head = row.slice(0, row.indexOf(">"));
      // Films spell these "release-year", series "releaseyear": read either.
      const read = (key: string) => head.match(new RegExp(`\\b${key}="([^"]*)"`))?.[1] ?? "";
      const attr = (key: string) => read(key) || read(key.replace(/-/g, ""));
      const title = row.match(/data-qa="info-name"[^>]*>\s*([^<]+?)\s*</)?.[1] ?? row.match(/alt="([^"]+)"/)?.[1] ?? "";
      if (normalise(decode(title)) !== target) continue;
      const rowYear = parseInt(attr("release-year") || attr("start-year"), 10);
      if (year && Number.isFinite(rowYear) && Math.abs(rowYear - year) > 1) continue;
      const score = parseInt(attr("tomatometer-score"), 10);
      return Number.isFinite(score) && score >= 0 && score <= 100 ? score : null;
    }
    return null;
  } catch {
    return null;
  }
}
