BEGIN READ ONLY;
SET LOCAL statement_timeout='10s';
WITH anchors AS (
 SELECT p.id, g.id AS group_id FROM scrobbles p
 JOIN resolution_surfaces s ON s.lastfm_account_id=p.lastfm_account_id
 AND (s.artist,s.album,s.track) IS NOT DISTINCT FROM (p.payload->>'artist_name',p.payload->>'album_name',p.payload->>'track_name')
 JOIN resolution_groups g ON g.surface_id=s.id
 WHERE p.id IN (293248,293207,293224,293232,293231)
)
SELECT anchors.id, a.created_at, a.evidence->'reason_details'->'provider_temporarily_unavailable'->>'endpoint',
 a.evidence->'reason_details'->'provider_temporarily_unavailable'->>'http_status',
 a.evidence->'reason_details'->'provider_temporarily_unavailable'->>'retry_exhausted',
 jsonb_array_length(coalesce(a.evidence->'construction_editions','[]'::jsonb))
FROM anchors CROSS JOIN LATERAL (SELECT * FROM resolution_assessments WHERE group_id=anchors.group_id ORDER BY id DESC LIMIT 10) a ORDER BY anchors.id,a.created_at;
SELECT state, count(*), sum(request_count), sum(attempts) FROM catalog_imports WHERE kind='recording_investigation' GROUP BY state ORDER BY state;
ROLLBACK;
