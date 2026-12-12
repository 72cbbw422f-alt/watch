# WATCHLIST development roadmap

Status: recovered from the user's Watchlist 13/14 handover documents and current decisions.
Active development line: `feature/richer-media-detail` → PR #2 → `main`.
Keep this as the single source of truth for the remaining whole-app review.

## Working rules

- Preserve every existing feature and all user data. Do not remove functionality to simplify a fix.
- Make changes directly on the active development branch and verify every commit.
- Work through related tasks in coherent groups; do not stop for approval after each small change.
- Run the simulator build and relevant tests after changes, then the complete test suite.
- Distinguish source review, automated test results and physical-device verification. Never claim device verification without testing on a device.
- CI must run simulator build and unit tests only. Do not archive, package or upload an IPA until the final approval gate below is satisfied.
- If a decision from the user is genuinely required, record the blocker and continue with all independent work.

## Product decisions to preserve

### Home streaming section — “Senast på streaming”

This is a compact editorial section on the home screen, not a generic catalogue or a Top 10 list.

- Give each supported service its own logo and horizontal row of current movie and series posters.
- A title opens the normal Watchlist detail page.
- The selected region controls availability; Sweden (SE) is the default and the selection persists.
- Fetch and refresh the content automatically, reusing existing TMDB, provider, region and cache logic.
- Do not show old titles as new when a service has no current additions.
- Current preferred homepage services, in this order: Netflix, HBO/Max, Disney+, Discovery+, Prime Video, Showtime, Apple TV+, BritBox.
- Only show a service row when current region data confirms relevant titles. Do not fabricate availability or show unrelated providers.

### Series lifecycle and return watching

Keep the existing library lifecycle and history model. The intended organization is:

- **Tittar på** — series with released episodes still to watch.
- **Kommande** — confirmed future seasons and episodes.
- **Avklarade** — completed series, including those that may return.
- **Arkiverade** — paused or dropped series that can be restored.

Return-watch monitoring should automatically reactivate a completed series when TMDB confirms a new season, including a season that has already started airing. Refresh the episode cache when reactivating. Preserve prior history and use the existing SwiftData/TMDB architecture rather than creating a parallel system.

### Brand identity

- iOS app icon: standalone square symbol, metallic collection folder, three cinematic cards and checklist motif; no wordmark or tagline.
- In-app logo: the separate symbol + WATCHLIST wordmark and tagline.
- Production icon source: `App/Assets.xcassets/AppIcon.appiconset/WatchlistAppIcon.PNG`.
- `scripts/render-app-icon.swift` generates the `AppIcon.png` referenced by the asset catalog. Keep the asset-catalog identity intact.

## Whole-app review checklist

### 1. Stability and foundations
- Review crash risks and asynchronous request ordering.
- Prevent stale requests from overwriting newer results.
- Ensure loading states finish on success, failure and cancellation.
- Handle network failures without freezing the interface.
- Review artwork loading, caching, memory use and repeated network requests.
- Verify navigation between all primary sections and app background/foreground transitions.

### 2. Home screen
- Review every section and its data.
- Verify personal recommendations remain populated when eligible.
- Verify trending, popular and newly released titles.
- Verify “Senast på streaming”, region switching and provider logos.
- Verify pull-to-refresh and protection against overlapping requests.
- Check launch and first-render performance.

### 3. Discover and search
- Verify categories and genre shelves open the correct finished category.
- Test movie and series search, filters and sorting.
- Check poster loading and empty/error states.
- Ensure discovery does not show unrelated content or empty placeholder sections unnecessarily.

### 4. Movie and series detail pages
- Review both movie and television detail flows.
- Verify TMDB metadata, posters, backdrops and season artwork.
- Verify ratings and external rating sources.
- Test status changes (monitoring, watching, watched), favorites and personal ratings.
- Confirm changes save immediately and survive restart.
- Confirm failed saves restore prior values safely.
- Verify custom-list actions from detail pages.

### 5. Calendar
- Verify title taps open the correct detail page in agenda and month views.
- Verify month navigation, dates, movie and series premieres, and digital releases.
- Check Swedish date formatting and week start.
- Test creating, editing and deleting reminders, including persistence after restart.
- Handle moved, removed and invalid premiere dates correctly.

### 6. Notifications
- Verify each setting affects only its corresponding notifications.
- Test movie premieres, new episodes, new seasons and streaming availability in Sweden.
- Test sound settings, disabling/removing scheduled notifications and rebuilding schedules after re-enabling.
- Prevent duplicates and overlapping synchronization.
- Test retries after TMDB failures and cancellation during synchronization.
- Detect permission changes made in iOS Settings.
- Respect the iOS pending-notification limit and recover safely when scheduling fails.

### 7. Library and persistence
- Verify movies and series save correctly.
- Verify status, favorites and personal ratings persist after restart.
- Preserve episode history and custom lists.
- Removing a library title must not accidentally erase watch history.
- Keep the database isolated in Watchlist's private Application Support store.
- Never silently replace user data with a new empty database after a storage error.

### 8. Backup and import/export
- Test complete export and restore.
- Verify history, ratings, lists and reminders are included.
- Repeated imports must not create duplicates or incorrectly overwrite existing records.
- Test malformed and incomplete backup files.
- Test large Seenr imports.
- Verify cancellation/retry behavior does not corrupt data or lose completed checkpoints.

### 9. Episode history and progress
- Verify watched-episode marking and event history.
- Test rewatches and annual statistics.
- Verify progress counts, next episode and return-watch reactivation.
- Ensure deleting history does not alter unrelated records.
- Check performance with large histories.

### 10. Custom lists and secondary sections
- Create, edit and delete lists.
- Add and remove titles.
- Verify list membership survives restart.
- Review history, statistics, progress and every setting under More.
- Verify every button and menu destination.

### 11. Design and user experience
- Keep the visual language, dark theme and accent colors consistent.
- Verify tab bar, spacing, sizing, safe areas and content placement.
- Check iPhone and iPad layouts.
- Check keyboard behavior, animations and navigation transitions.
- Prioritize responsive scrolling and immediate button feedback.

### 12. Technical closeout
- Run the existing tests and add regression coverage where needed.
- Build for iOS Simulator and run the complete test suite.
- Resolve relevant warnings, build failures and technical debt.
- Verify CI does not create an IPA before approval.
- Verify version and build-number handling before the eventual release build.

## IPA approval gate

No IPA is to be created or delivered until all nine conditions are met:

1. All existing features have been inventoried and preserved.
2. All critical bugs are fixed.
3. The simulator build succeeds.
4. The full test suite passes.
5. Database, import and export are verified.
6. Notifications and calendar are reviewed.
7. Navigation and detail pages are verified.
8. CI does not create or upload an IPA prematurely.
9. Final version and build-number checks are complete.

The checklist is a manual quality gate, not an automatic assertion that the app has been tested. The final report must state what is complete, what was verified, which bugs were fixed, the actual build/test results, remaining risks and whether the app is genuinely ready for one consolidated IPA.


## Performance investigation — 2026-12-11

- Added lightweight OSLog checkpoints for app initialization, SwiftData container creation, first Home appearance, Home snapshot construction, initial trending load, navigation tab changes, Progress queue construction/remote refresh, Library snapshot construction and Up Next processing.
- Deferred the secondary Home “Up Next” TMDB work by 2.5 seconds. The task is cancellable and still refreshes the same followed-series data; this is intended to let the hero and first interaction settle before the additional network work begins.
- These are source changes and diagnostics only. No simulator build, XCTest run or physical-device performance measurement has yet been confirmed. Do not describe the change as a measured performance improvement until timings are collected on device.
- No IPA has been built or uploaded. The test-IPA workflow remains separate from the final release workflow.
- The active branch is currently one commit behind `main`. The latest `main` change alters the unsigned-IPA workflow and removes the explicit boolean release confirmation present on this branch. Keep the stricter branch release gate; do not merge or replace it without reviewing the release implications.

### Notification capacity follow-up — 2026-12-11

- Automatic notification scheduling now calculates available capacity after counting separately managed/manual reminders already pending in iOS.
- The app retains its preferred ceiling of 60 automatic requests, but reduces that number when manual reminders occupy part of the system's 64-request pending limit. Manual reminders are never included in the automatic replacement/removal set.
- Added regression tests for mixed manual/automatic schedules, a full pending queue and the preferred 60-request ceiling.
- Source and test changes are committed. XCTest and simulator build remain unverified because no workflow run is available for the latest commit.

### Artwork and TMDB request review — 2026-12-11

- Reviewed the shared Nuke pipeline and representative artwork surfaces in Home, Discover, Library, Calendar and Media Detail. The app already routes artwork through `LazyImage` and a single shared pipeline with a 250 MB data-cache limit and bounded decode/processing queues.
- Reviewed `TMDBClient`: requests use `URLSession.shared`, GET semantics, a 20-second timeout and existing server response caching policy. No custom cache policy was added because overriding TMDB/server cache headers without evidence could serve stale metadata.
- The Home screen already staggers secondary catalogue requests and defers Continue Watching. Detail-page requests are independently task-scoped and several loaders already guard against stale/cancelled responses.
- No speculative image-cache or request-concurrency rewrite was made. These paths need device-side Instruments/OSLog measurements before changing cache sizes, queue widths or request behavior.
- Next verification target: collect real device timings for first artwork paint, Home's initial network burst and detail-page navigation, then optimize only the measured bottleneck.

### IPA workflow safety follow-up — 2026-12-12

- Found that `.github/workflows/test-ipa.yml` still had a `push` trigger on the active development branch. That meant an ordinary source commit could automatically build and upload a test IPA, contrary to the current no-IPA-during-development rule.
- Removed the automatic push trigger. Test IPA packaging is now available only through an explicit manual workflow dispatch. The separate simulator build-and-test workflow remains the normal push verification path and does not package an IPA.
- The release IPA workflow remains separately manual and protected by its explicit `confirm_release_gate` input. Preserve that stricter release gate.
- Workflow source has been updated; GitHub Actions execution has not yet been observed, so the change is not described as runtime-verified.

### Test IPA approval guard — 2026-12-12

- Tightened the manual visual-test IPA workflow with a required `confirm_visual_test` boolean input that defaults to `false`. The packaging job runs only when the user explicitly sets it to `true`.
- This is a second safeguard in addition to removing the automatic push trigger. Ordinary commits and an unconfirmed manual dispatch cannot create or upload a test IPA.
- The workflow change is committed; no IPA was requested or built. Runtime execution of the workflow has not been performed.
