BEGIN READ ONLY;
SET LOCAL statement_timeout='10s';
WITH anchors AS (
 SELECT p.id, g.id AS group_id FROM scrobbles p
 JOIN resolution_surfaces s ON s.lastfm_account_id=p.lastfm_account_id
 AND (s.artist,s.album,s.track) IS NOT DISTINCT FROM (p.payload->>'artist_name',p.payload->>'album_name',p.payload->>'track_name')
 JOIN resolution_groups g ON g.surface_id=s.id
 WHERE p.id IN (293248,293207,293224,293232,293231)
)
SELECT anchors.id, count(*) AS failures,
 count(DISTINCT jsonb_build_array(detail->>'endpoint',detail->'parameters')) AS distinct_failed_resources,
 round(extract(epoch FROM max(failures.created_at)-min(failures.created_at))::numeric,3) AS elapsed_seconds
FROM anchors
CROSS JOIN LATERAL (SELECT * FROM resolution_assessments WHERE group_id=anchors.group_id ORDER BY id DESC LIMIT 10) failures
CROSS JOIN LATERAL (SELECT failures.evidence->'reason_details'->'provider_temporarily_unavailable' AS detail) detail
WHERE detail->>'http_status'='503'
GROUP BY anchors.id ORDER BY anchors.id;
ROLLBACK;
