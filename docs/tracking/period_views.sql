-- Views a post earned in a payout period. Run after schema.sql.
--
-- Rules:
--   * both ends of the period come from the same source;
--   * among sources that have both ends, the most trusted one wins;
--   * a snapshot within 30 minutes of the boundary counts as exact,
--     otherwise we interpolate between the snapshots around it;
--   * a post published inside the period starts at 0;
--   * a negative delta (platform took views back) counts as 0 and raises a flag elsewhere.

-- Cumulative views of one post, from one source, at moment ts.
CREATE FUNCTION views_at(p_post bigint, p_source metric_source, ts timestamptz,
                         OUT views bigint, OUT method text, OUT snapshot_id bigint)
LANGUAGE plpgsql STABLE AS $$
DECLARE
  pub     timestamptz;
  b_at    timestamptz; b_views bigint; b_id bigint;   -- last snapshot at or before ts
  a_at    timestamptz; a_views bigint;                -- first snapshot after ts
BEGIN
  SELECT published_at INTO pub FROM posts WHERE id = p_post;
  IF pub IS NOT NULL AND pub >= ts THEN
    views := 0; method := 'published_in_period'; RETURN;
  END IF;

  -- nearest snapshot within 30 minutes on either side of ts
  SELECT s.views, s.id INTO views, snapshot_id
  FROM metric_snapshots s
  WHERE s.post_id = p_post AND s.source = p_source AND s.views IS NOT NULL
    AND s.captured_at BETWEEN ts - interval '30 minutes' AND ts + interval '30 minutes'
  ORDER BY abs(extract(epoch FROM s.captured_at - ts)) LIMIT 1;
  IF FOUND THEN
    method := 'exact'; RETURN;
  END IF;

  SELECT s.captured_at, s.views, s.id INTO b_at, b_views, b_id
  FROM metric_snapshots s
  WHERE s.post_id = p_post AND s.source = p_source AND s.views IS NOT NULL AND s.captured_at <= ts
  ORDER BY s.captured_at DESC LIMIT 1;

  SELECT s.captured_at, s.views INTO a_at, a_views
  FROM metric_snapshots s
  WHERE s.post_id = p_post AND s.source = p_source AND s.views IS NOT NULL AND s.captured_at > ts
  ORDER BY s.captured_at ASC LIMIT 1;

  -- no snapshot before ts, but we know when it was published: it had 0 then
  IF b_at IS NULL AND pub IS NOT NULL AND a_at IS NOT NULL THEN
    b_at := pub; b_views := 0;
  END IF;

  IF b_at IS NOT NULL AND a_at IS NOT NULL THEN
    views := b_views + round((a_views - b_views)
             * extract(epoch FROM ts - b_at) / extract(epoch FROM a_at - b_at));
    method := 'interpolated'; snapshot_id := b_id; RETURN;
  END IF;

  IF b_at IS NOT NULL THEN                 -- nothing newer: post gone or fetch late
    views := b_views; method := 'carried'; snapshot_id := b_id; RETURN;
  END IF;
  -- nothing usable: views stays NULL
END $$;

-- Fill period_post_views for every counted post of the period's campaign.
CREATE FUNCTION compute_period_views(p_period bigint) RETURNS int
LANGUAGE plpgsql AS $$
DECLARE n int;
BEGIN
  IF (SELECT status FROM payout_periods WHERE id = p_period) IN ('locked', 'paid') THEN
    RAISE EXCEPTION 'period % is locked', p_period;
  END IF;

  DELETE FROM period_post_views WHERE period_id = p_period;

  INSERT INTO period_post_views (period_id, post_id, source, start_views, end_views,
                                 start_method, end_method, counted_views,
                                 start_snapshot_id, end_snapshot_id)
  SELECT DISTINCT ON (cp.post_id)
         pp.id, cp.post_id, src.s,
         st.views, en.views, st.method, en.method,
         greatest(en.views - st.views, 0),
         st.snapshot_id, en.snapshot_id
  FROM payout_periods pp
  JOIN campaign_posts cp ON cp.campaign_id = pp.campaign_id AND cp.excluded_reason IS NULL
  CROSS JOIN LATERAL (SELECT DISTINCT s.source AS s FROM metric_snapshots s WHERE s.post_id = cp.post_id) src
  CROSS JOIN LATERAL views_at(cp.post_id, src.s, pp.starts_at) st
  CROSS JOIN LATERAL views_at(cp.post_id, src.s, pp.ends_at)   en
  WHERE pp.id = p_period AND st.views IS NOT NULL AND en.views IS NOT NULL
  ORDER BY cp.post_id, source_rank(src.s);

  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END $$;
