-- youpifi · creator results tracking · data model sketch (PostgreSQL 16)
--
-- Three layers:
--   1. Who and what:   workspaces, campaigns, deal_versions, creators, creator_accounts, posts
--   2. Raw numbers:    metric_snapshots (append-only, one row per fetch, with its source)
--   3. Money and work: payout_periods, period_post_views, earnings, flags
--
-- Money is stored in minor units (cents) with a currency code. Times are timestamptz (UTC).

BEGIN;

-- ─── Enums ──────────────────────────────────────────────────────────────────

CREATE TYPE platform         AS ENUM ('tiktok', 'instagram', 'youtube');
CREATE TYPE campaign_status  AS ENUM ('draft', 'live', 'paused', 'ended');
CREATE TYPE post_status      AS ENUM ('live', 'deleted', 'private', 'views_hidden', 'unavailable');

-- Where a number came from. Order = trust, highest first (see source_rank()).
CREATE TYPE metric_source AS ENUM (
  'creator_oauth',    -- creator connected the account: TikTok Display API, Instagram Login, YouTube Analytics
  'official_public',  -- our own key or account: YouTube Data API, Instagram Business Discovery
  'provider',         -- paid data provider (TikTok, Instagram fallback)
  'ytdlp',            -- open-source cross-check
  'brand_api',        -- the brand pushed numbers through our API
  'upload'            -- CSV uploaded by the brand
);

CREATE TYPE period_status   AS ENUM ('open', 'closing', 'locked', 'paid');
CREATE TYPE earning_status  AS ENUM ('draft', 'needs_review', 'approved', 'paid');
CREATE TYPE flag_kind AS ENUM (
  'post_deleted', 'post_private', 'views_hidden',
  'missing_disclosure',      -- no #ad or required tag in the caption
  'missing_deliverable',     -- a promised post is late
  'outside_window',          -- published before or after the campaign
  'cap_near', 'cap_hit',
  'suspicious_growth',       -- views jumped, likes and comments per view collapsed
  'views_dropped',           -- the platform took views back
  'source_mismatch',         -- provider and cross-check disagree
  'cross_post_candidate',    -- looks like the same video, not merged yet
  'unverified_payout'        -- large payout backed only by provider or upload numbers
);
CREATE TYPE flag_status AS ENUM ('open', 'resolved', 'dismissed');

CREATE FUNCTION source_rank(s metric_source) RETURNS int
LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE s
    WHEN 'creator_oauth'   THEN 1
    WHEN 'official_public' THEN 2
    WHEN 'brand_api'       THEN 3
    WHEN 'provider'        THEN 4
    WHEN 'ytdlp'           THEN 5
    WHEN 'upload'          THEN 6
  END
$$;

-- ─── 1. Who and what ────────────────────────────────────────────────────────

CREATE TABLE workspaces (                       -- a brand or agency account
  id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  name        text NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE campaigns (
  id             bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  workspace_id   bigint NOT NULL REFERENCES workspaces,
  name           text NOT NULL,
  status         campaign_status NOT NULL DEFAULT 'draft',
  starts_at      timestamptz,
  ends_at        timestamptz,
  timezone       text NOT NULL DEFAULT 'UTC',   -- payout weeks and months are cut in this zone
  join_slug      text UNIQUE,                   -- youpifi.com/j/<slug>: creators add their own posts
  report_token   text UNIQUE,                   -- youpifi.com/r/<token>: read-only report
  created_at     timestamptz NOT NULL DEFAULT now()
);

-- The deal, as written and as parsed. A new version applies from effective_from on;
-- locked periods keep the version they were computed with.
CREATE TABLE deal_versions (
  id              bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  campaign_id     bigint NOT NULL REFERENCES campaigns,
  version         int NOT NULL,
  deal_text       text NOT NULL,                -- "Pay $25 per 1,000 views ... Up to $800 a week."
  rules           jsonb NOT NULL,               -- see README: rate, caps, minimums, platforms, cross_post, disclosure
  effective_from  timestamptz NOT NULL,
  created_by      bigint,
  created_at      timestamptz NOT NULL DEFAULT now(),
  UNIQUE (campaign_id, version)
);

-- A person who gets paid. Global: one creator works with many brands.
CREATE TABLE creators (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  display_name  text NOT NULL,
  country       char(2),
  user_id       bigint,                         -- set once they sign up on get-paid; NULL for creators a brand only tracks
  created_at    timestamptz NOT NULL DEFAULT now()
);

-- A handle on a platform. Can exist before we know the person (brand pasted a link).
CREATE TABLE creator_accounts (
  id                bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  creator_id        bigint REFERENCES creators,
  platform          platform NOT NULL,
  platform_user_id  text,                       -- stable id; handles change
  handle            text NOT NULL,
  account_type      text,                       -- instagram: business | creator | personal (decides Business Discovery)
  created_at        timestamptz NOT NULL DEFAULT now(),
  UNIQUE (platform, platform_user_id)
);
CREATE INDEX ON creator_accounts (platform, lower(handle));

-- OAuth link made by the creator. Tokens live in the secret store, not here.
CREATE TABLE account_connections (
  id                  bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  creator_account_id  bigint NOT NULL REFERENCES creator_accounts,
  via                 text NOT NULL,            -- tiktok_display | instagram_login | youtube_analytics | aggregator:<name>
  scopes              text[] NOT NULL,
  secret_ref          text NOT NULL,            -- pointer into the secret store
  connected_at        timestamptz NOT NULL DEFAULT now(),
  expires_at          timestamptz,
  revoked_at          timestamptz,
  last_error          text
);
CREATE UNIQUE INDEX ON account_connections (creator_account_id, via) WHERE revoked_at IS NULL;

CREATE TABLE campaign_creators (
  id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  campaign_id  bigint NOT NULL REFERENCES campaigns,
  creator_id   bigint NOT NULL REFERENCES creators,
  status       text NOT NULL DEFAULT 'active',  -- invited | active | removed
  joined_at    timestamptz NOT NULL DEFAULT now(),
  UNIQUE (campaign_id, creator_id)
);

-- Promised posts with a due date ("1 of 3 posts live, due Fri").
CREATE TABLE deliverables (
  id                   bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  campaign_creator_id  bigint NOT NULL REFERENCES campaign_creators,
  due_at               timestamptz NOT NULL,
  required_posts       int NOT NULL DEFAULT 1,
  note                 text
);

-- A post on one platform. Global and deduplicated: if two campaigns track the same
-- URL, we fetch it once.
CREATE TABLE posts (
  id                  bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  platform            platform NOT NULL,
  platform_post_id    text NOT NULL,            -- TikTok video id, Instagram shortcode, YouTube video id
  creator_account_id  bigint REFERENCES creator_accounts,
  canonical_url       text NOT NULL,
  published_at        timestamptz,
  caption             text,
  duration_s          numeric(7,2),
  thumbnail_url       text,
  thumb_phash         bigint,                   -- perceptual hash, for cross-post matching
  status              post_status NOT NULL DEFAULT 'live',
  status_changed_at   timestamptz,
  -- scheduler: when to fetch next; set from the post's age (hours when fresh, daily, weekly, stop)
  next_check_at       timestamptz,
  first_seen_at       timestamptz NOT NULL DEFAULT now(),
  UNIQUE (platform, platform_post_id)
);
CREATE INDEX posts_due ON posts (next_check_at) WHERE next_check_at IS NOT NULL;

-- One video posted on several platforms. Scoped to a campaign: the deal decides how it counts.
CREATE TABLE video_groups (
  id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  campaign_id  bigint NOT NULL REFERENCES campaigns,
  creator_id   bigint REFERENCES creators,
  decided_by   text NOT NULL,                   -- auto | creator | brand
  confidence   real,                            -- for auto
  created_at   timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE campaign_posts (
  campaign_id      bigint NOT NULL REFERENCES campaigns,
  post_id          bigint NOT NULL REFERENCES posts,
  video_group_id   bigint REFERENCES video_groups, -- NULL: the post stands alone
  added_by         text NOT NULL,                  -- brand | creator | upload
  added_at         timestamptz NOT NULL DEFAULT now(),
  excluded_reason  text,                           -- NULL: counts
  PRIMARY KEY (campaign_id, post_id)
);
CREATE INDEX ON campaign_posts (video_group_id);
CREATE INDEX ON campaign_posts (post_id);

-- ─── 2. Raw numbers ─────────────────────────────────────────────────────────

-- Each attempt to fetch, successful or not: success rate, cost and blocks per source.
CREATE TABLE fetch_attempts (
  id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  post_id      bigint NOT NULL REFERENCES posts,
  source       metric_source NOT NULL,
  source_name  text,                            -- provider name, API name
  started_at   timestamptz NOT NULL DEFAULT now(),
  duration_ms  int,
  outcome      text NOT NULL,                   -- ok | not_found | private | blocked | rate_limited | error
  http_status  int,
  cost_units   numeric(10,4)                    -- what the provider charged, in its units
);
CREATE INDEX ON fetch_attempts (source, started_at);

-- CSV files from the brand. Each row becomes a snapshot with source = 'upload'.
CREATE TABLE uploads (
  id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  campaign_id  bigint NOT NULL REFERENCES campaigns,
  file_ref     text NOT NULL,
  uploaded_by  bigint,
  row_count    int,
  created_at   timestamptz NOT NULL DEFAULT now()
);

-- The heart of it. Append-only: never UPDATE, never DELETE.
-- Counters are cumulative, as the platform reports them.
CREATE TABLE metric_snapshots (
  id                bigint GENERATED ALWAYS AS IDENTITY,
  post_id           bigint NOT NULL REFERENCES posts,
  captured_at       timestamptz NOT NULL,
  source            metric_source NOT NULL,
  source_name       text,
  views             bigint,                     -- NULL when hidden or unknown, never 0 by guess
  likes             bigint,
  comments          bigint,
  shares            bigint,
  engaged_views     bigint,                     -- YouTube Analytics only
  post_status       post_status NOT NULL DEFAULT 'live',
  fetch_attempt_id  bigint,
  upload_id         bigint,
  raw_ref           text,                       -- full raw response in object storage, for disputes
  PRIMARY KEY (id, captured_at)
) PARTITION BY RANGE (captured_at);

CREATE TABLE metric_snapshots_2026_12 PARTITION OF metric_snapshots
  FOR VALUES FROM ('2026-12-01') TO ('2027-01-01');
CREATE TABLE metric_snapshots_2027_01 PARTITION OF metric_snapshots
  FOR VALUES FROM ('2027-01-01') TO ('2027-02-01');
-- a monthly job creates the next partitions

CREATE INDEX ON metric_snapshots (post_id, source, captured_at DESC);

-- What we show as "now": numbers from the best source seen in the last 36 hours
-- (else the latest of any source); status from the latest snapshot of any source.
CREATE VIEW post_current_metrics AS
SELECT m.post_id, m.captured_at, m.source, m.views, m.likes, m.comments, m.shares,
       st.post_status
FROM (
  SELECT DISTINCT ON (s.post_id)
         s.post_id, s.captured_at, s.source, s.views, s.likes, s.comments, s.shares
  FROM metric_snapshots s
  WHERE s.views IS NOT NULL
  ORDER BY s.post_id,
           (s.captured_at > now() - interval '36 hours') DESC,
           source_rank(s.source),
           s.captured_at DESC
) m
JOIN LATERAL (
  SELECT s.post_status FROM metric_snapshots s
  WHERE s.post_id = m.post_id ORDER BY s.captured_at DESC LIMIT 1
) st ON true;

-- ─── 3. Money and work ──────────────────────────────────────────────────────

CREATE TABLE payout_periods (
  id                bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  campaign_id       bigint NOT NULL REFERENCES campaigns,
  starts_at         timestamptz NOT NULL,
  ends_at           timestamptz NOT NULL,
  deal_version_id   bigint NOT NULL REFERENCES deal_versions,
  status            period_status NOT NULL DEFAULT 'open',
  locked_at         timestamptz,
  UNIQUE (campaign_id, starts_at),
  CHECK (ends_at > starts_at)
);

-- Views a post earned in a period, and the proof: which two numbers, from which source.
-- Both ends always come from the SAME source: mixing sources makes deltas meaningless.
CREATE TABLE period_post_views (
  period_id          bigint NOT NULL REFERENCES payout_periods,
  post_id            bigint NOT NULL REFERENCES posts,
  source             metric_source NOT NULL,
  start_views        bigint NOT NULL,           -- 0 if published inside the period
  end_views          bigint NOT NULL,
  start_method       text NOT NULL,             -- exact | interpolated | published_in_period
  end_method         text NOT NULL,
  delta_views        bigint GENERATED ALWAYS AS (end_views - start_views) STORED,
  counted_views      bigint NOT NULL,           -- after floor at 0, minimums, exclusions
  start_snapshot_id  bigint,
  end_snapshot_id    bigint,
  PRIMARY KEY (period_id, post_id)
);

-- What one creator earned in one period. Rows are frozen once the period is locked;
-- corrections go into the next period as adjustment lines.
CREATE TABLE earnings (
  id                   bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  period_id            bigint NOT NULL REFERENCES payout_periods,
  campaign_creator_id  bigint NOT NULL REFERENCES campaign_creators,
  counted_views        bigint NOT NULL,
  amount_before_cap    bigint NOT NULL,         -- cents
  amount               bigint NOT NULL,         -- cents, after caps
  currency             char(3) NOT NULL DEFAULT 'USD',
  weakest_source       metric_source NOT NULL,  -- least trusted number behind this payout
  status               earning_status NOT NULL DEFAULT 'draft',
  approved_by          bigint,
  approved_at          timestamptz,
  UNIQUE (period_id, campaign_creator_id)
);

-- The "Why $780?" lines. One line per video (group) or adjustment.
CREATE TABLE earning_lines (
  id              bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  earning_id      bigint NOT NULL REFERENCES earnings,
  video_group_id  bigint REFERENCES video_groups,
  post_id         bigint REFERENCES posts,      -- when the post has no group
  kind            text NOT NULL,                -- views | per_video_fee | bonus | cap | adjustment
  views           bigint,
  amount          bigint NOT NULL,              -- cents, negative for caps
  explanation     text NOT NULL,                -- "31,200 views ÷ 1,000 × $25"
  CHECK (video_group_id IS NOT NULL OR post_id IS NOT NULL OR kind IN ('cap', 'adjustment'))
);

-- Everything that lands in "Needs you".
CREATE TABLE flags (
  id                   bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  campaign_id          bigint NOT NULL REFERENCES campaigns,
  campaign_creator_id  bigint REFERENCES campaign_creators,
  post_id              bigint REFERENCES posts,
  kind                 flag_kind NOT NULL,
  details              jsonb NOT NULL DEFAULT '{}',
  status               flag_status NOT NULL DEFAULT 'open',
  blocks_payout        boolean NOT NULL DEFAULT false,
  created_at           timestamptz NOT NULL DEFAULT now(),
  resolved_at          timestamptz,
  resolved_by          bigint
);
CREATE UNIQUE INDEX flags_one_open ON flags (campaign_id, kind, coalesce(post_id, 0), coalesce(campaign_creator_id, 0))
  WHERE status = 'open';

COMMIT;
