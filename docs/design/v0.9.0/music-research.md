# v0.9.0 music research audit

Read-only snapshot on November 29, 2026. The assessment counters below describe individual persisted executions. They are neither a production-wide HTTP baseline nor counts of distinct resources. `made` counts all providers called by an execution. Search errors are retained separately from successful evidence.

| Case | Retained measurement |
| --- | --- |
| Pigs (293248) | Five consecutive executions from 22:35:26 to 22:36:03 UTC each made one call and received HTTP 503 at `/ws/2/recording`. The last exhausted retries. No complete edition was retained in those assessments. |
| Iron Man (293207) | Earlier failures included release search or browse at `/ws/2/release` and a direct release lookup. The latest sampled execution retained two editions and recorded three publication calls, two reuses, 2,017 ms of spacing wait, and two HTTP 503 responses counted by its publication phase. |
| Paula Deen (293224) | Earlier executions recorded recording-search HTTP 503s. The latest sampled execution retained seven complete editions. Its original-publication phase recorded eight calls, two reuses, and 7,140 ms of spacing wait. |
| Success (293232) | The latest assessment retained six editions and reused four discovery responses with no outbound requests recorded in its diagnostics. An earlier assessment recorded a direct release lookup HTTP 503. |
| Tithe (293231) | The latest sampled assessment retained three editions. The original-publication phase recorded three calls and six reuses. |

The request cache contained 236 entries, 184 unexpired. The queue retained 2,011 finished canonical-catalog jobs and no failed executions. Application-level failures and retries can occur within finished Solid Queue executions. During the Pigs window the worker journal showed job activity but contained no 503 lines. The production footprint lacks per-request headers, bodies, and a complete timestamped cross-worker request series. The cause of an individual 503 cannot be assigned to source-IP throttling or provider capacity from those records. Both can produce the same status under [MusicBrainz's published policy](https://musicbrainz.org/doc/MusicBrainz_API/Rate_Limiting).

## Reproduction and measurements

The Pigs regression replays the observed failure at the recording search, an active provider cooldown, and an empty release result. The old path made five attempts against recording search in production. The disposable replay now makes one recording search, makes no HTTP call during the modeled cooldown, then attempts one release search. An empty result after a provider failure leaves the investigation incomplete. The repeatable regression is in `spec/services/canonical_catalog/import_spec.rb`.

The retained-tracklist replay uses the existing Blur source fixture and one failed recording search. The recorded 503 does not prevent retention of track 12. This path needs zero edition lookups or alternate recording searches. This is a controlled replay and supplies no production latency estimate. Run it with `bundle exec rspec spec/services/recording_resolution/production_discovery_spec.rb`. The provider cache suite exercises the same advisory-lock and pacing paths on which this change relies.

MusicBrainz still uses its shared 1.1-second reservation and existing bounded request budget, explicit Retry-After handling and shared cooldown. Each job now moves past an unavailable recording-search endpoint and remembers that decision if the next research phase must wait. A later explicit investigation may try recording search again. Complete source editions retained within the existing one-day freshness window can seed discovery for ordinary titles as well as special captions. Original-publication evidence is still checked under the existing admission rules.

The request event records a normalized endpoint, search/browse/lookup, outcome, phase, start time, duration and parsed Retry-After. It omits query text, resource identifiers, headers other than the parsed retry time, and response bodies. Existing assessment diagnostics retain calls, cache reuse, spacing wait and errors by phase. This makes cross-worker rate and endpoint error measurements possible after activation. The fixtures establish request counts, not a live time-to-proposal baseline.
