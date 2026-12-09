# Creator results tracking: data model

A sketch of how youpifi stores creator posts, their numbers and what each creator earned.
It backs the promises on `track.html` and `creators.html`: daily views from TikTok, Instagram and YouTube,
cross-posts counted once, flags for deleted or unlabelled posts, and the math behind every payout.

- [`schema.sql`](schema.sql): tables, PostgreSQL 16
- [`period_views.sql`](period_views.sql): views a post earned in a payout period

Both files load into a clean PostgreSQL 16 database and were checked on sample data (see “Checked” below).

## Where numbers come from

| Platform | Without the creator | Creator connected the account | Fallback |
|---|---|---|---|
| YouTube Shorts | YouTube Data API (`official_public`) | YouTube Analytics (`creator_oauth`) | — |
| Instagram Reels | Business Discovery (`official_public`) | Instagram Login (`creator_oauth`) | data provider |
| TikTok | data provider (`provider`) | Display API (`creator_oauth`) | yt-dlp cross-check (`ytdlp`) |
| Anything else | CSV (`upload`) | brand API (`brand_api`) | — |

Trust order, used everywhere: `creator_oauth` › `official_public` › `brand_api` › `provider` › `ytdlp` › `upload`
(`source_rank()` in the schema).

## Three layers

```mermaid
erDiagram
  workspaces ||--o{ campaigns : runs
  campaigns ||--o{ deal_versions : "deal, versioned"
  campaigns ||--o{ campaign_creators : includes
  creators ||--o{ campaign_creators : joins
  creators ||--o{ creator_accounts : "handles"
  creator_accounts ||--o{ account_connections : "OAuth"
  creator_accounts ||--o{ posts : publishes
  campaign_creators ||--o{ deliverables : "promised posts"
  campaigns ||--o{ campaign_posts : tracks
  posts ||--o{ campaign_posts : "in"
  video_groups ||--o{ campaign_posts : "cross-post"
  posts ||--o{ fetch_attempts : "tried"
  posts ||--o{ metric_snapshots : "numbers"
  campaigns ||--o{ payout_periods : "weeks or months"
  payout_periods ||--o{ period_post_views : "views per post"
  payout_periods ||--o{ earnings : "per creator"
  earnings ||--o{ earning_lines : "why this amount"
  campaigns ||--o{ flags : "needs you"
```

1. **Who and what.** Campaigns, their deal, creators, their accounts on each platform, posts.
2. **Raw numbers.** `metric_snapshots`: one row per successful fetch, with its source. `fetch_attempts` keeps every try, including blocks and rate limits, so we can measure each source's success rate and cost.
3. **Money and work.** Payout periods, views per post per period, earnings with their lines, and flags.

## Decisions worth knowing

**Snapshots are append-only.** Platforms report cumulative counters. We never overwrite a number: we add a new row. This gives us views for any period, the proof behind each payout and a record for disputes. The full raw response sits in object storage (`raw_ref`).

**A period's views come from one source.** Views in a period = views at the end − views at the start, and both ends must come from the same source. A provider's count and a creator's own analytics can differ by a lot, so mixing them would create or erase views. Among sources that have both ends, the most trusted wins.

**Boundaries.** A snapshot within 30 minutes of the boundary counts as exact. Otherwise we interpolate between the snapshots around it and say so (`interpolated`). A post published inside the period starts at 0. If the post is gone, its last number is carried (`carried`) and a flag decides whether it is paid.

**Negative deltas count as 0.** When a platform takes views back, we do not claw back money that was already paid. The period counts 0 and a `views_dropped` flag goes up.

**Locked periods do not change.** `compute_period_views()` refuses a locked period. A later correction goes into the next period as an `adjustment` line.

**Posts are global.** If two brands track the same URL, we fetch it once. Each campaign decides on its own whether the post counts (`campaign_posts.excluded_reason`) and which cross-post group it belongs to.

**The deal is versioned.** Editing the deal makes a new `deal_versions` row. Each period remembers the version it was paid under.

**Money is in cents** (`bigint`) with a currency code. No floats.

**Unknown is NULL, not 0.** Hidden views (`views_hidden`) or a failed fetch never become a zero that someone gets paid for.

## Deal rules (`deal_versions.rules`)

What Pifi parses from “Pay $25 per 1,000 views on videos about our app. A cross-post counts once. Up to $800 per creator a week. Paid every Monday.”

```json
{
  "platforms": ["tiktok", "instagram", "youtube"],
  "per_1k_views": 2500,
  "min_views_per_post": 0,
  "cap": { "per": "creator_period", "amount": 80000 },
  "cross_post": { "group": true, "views": "sum", "fees_once": true },
  "period": { "every": "week", "starts_on": "monday" },
  "count_views_for_days": 30,
  "disclosure": { "required": ["#ad"] },
  "deleted_posts": "pay_until_deleted"
}
```

## The scheduler

`posts.next_check_at` decides when a post is fetched next:

- first 72 hours: every 2–4 hours (most growth and most cap alerts happen here);
- up to 30 days: once a day;
- after that: once a week;
- `count_views_for_days` plus a few days after the campaign ends: stop.

One more fetch is scheduled right at each period boundary, so most boundaries are `exact`.

## Checked

Loaded into PostgreSQL 16 and run on one payout week (Dec 7–14) with six posts:

| Case | Expected | Result |
|---|---|---|
| TikTok, provider and yt-dlp both have numbers | provider wins, both ends exact | 10,000 → 25,000, counts 15,000 |
| Instagram, published inside the week | starts at 0 | 0 → 8,000 |
| YouTube, sparse snapshots | interpolated both ends | 51,000 → 59,500, counts 8,500 |
| Deleted mid-week | last number carried | 7,125 → 7,500, counts 375 |
| Platform took views back | delta −1,000 counts 0 | 0 |
| Excluded by the brand | not counted | not in the result |

Also checked: a locked period cannot be recomputed; only one open flag of a kind per post; the current status of a deleted post reads `deleted`.

## Not here yet

- Payout runs, invoices and the money movement itself (the existing payouts side).
- Users, roles and who can see what. Note: numbers from a creator's own analytics should be visible only to brands that creator works with.
- Cross-post matching itself (same creator, ±3 days, duration ±1 s, thumbnail hash) — the schema stores the result in `video_groups`.

## Open questions

1. Cross-post views: sum across platforms or the highest one? The sketch defaults to sum, paid once for per-video fees.
2. Deleted posts: pay the views until deletion, or nothing? Per campaign, default “pay until deleted”.
3. YouTube Shorts: pay on public views (counts replays) or engaged views when the creator connected the account?
4. Threshold for `unverified_payout`: from what amount do provider-only numbers need the brand's approval?
