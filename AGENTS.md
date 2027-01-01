# SkinSkedule: rules for anyone (or any agent) working here

Shellz's own rules. Newest words of hers win.

- Build only what she asked for. Anything she didn't specify: ask her first, then build.
- Before a build: list her asks, match the plan to them, ask where it differs. Check the finished build against the list before shipping.
- No failed GitHub Actions runs. Compile on the Build check workflow (it never fails the run; read its log) and push a `*u` commit to main only when it says both platforms are OK.
- Never restart or cancel a run that is waiting for a runner. Tell her which run and since when.
- Live data only. The app starts empty: no sample products, no starter categories.
- The iOS status bar stays hidden on every screen.
- iPhone and Mac ship together from one TestFlight run, same version and build.
- Pictures are kept and shown whole. Never crop or trim a picture or an ingredient list.
- No web views. No certificate pinning in test builds.
- Each goal of hers is its own TestFlight build.

## How it is built

- One XcodeGen target (`project.yml`) for iPhone and Mac. Bundle ID `com.lightwave.skinskedule`.
- Data: small JSON files (one per product, category and day) and one file per picture, in the app's iCloud
  folder (`iCloud.com.lightwave.skinskedule`, Documents/SkinSkedule) or on the device when iCloud is off.
  Not CloudKit: TestFlight builds use CloudKit's production side, whose schema can't be set up from CI.
- Barcode lookup: Open Beauty Facts, then the other Open Facts databases. Its licence asks for the credit
  shown on products that use its data and in Settings.
- Updates arrive through TestFlight's own automatic updates on iPhone and Mac.
- TestFlight: `.github/workflows/ios-testflight.yml` is Dev_deploy_setup's template plus AutoKam's Mac steps.
  `*b` in a commit subject on main archives only, `*u` archives and uploads.
