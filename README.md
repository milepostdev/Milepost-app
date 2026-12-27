# Milepost: highway, milepost and next cross street for iPhone and CarPlay

Shows the highway, milepost, next cross street, posted speed limit and your speed. Also shows coordinates and the nearest address. Covers all of Colorado: every state, US and interstate highway loads at once, and local roads load by area.

- `ios/` iPhone app. Its Live Activity shows on the CarPlay Dashboard (iOS 26 or later on the phone).
- `web/` the same display as a web page, for the phone screen only. No CarPlay.
- `web/data/` the road data. Both versions use it.
- `tools/` downloads the public data (Actions, Download road data, saved to the raw-data branch), builds `web/data/` with `build_state.py`, and tests it.

## Web version (free)
1. Put this folder in a public GitHub repository with `main` as the branch.
2. In the repository, open Settings, Pages, and set Source to GitHub Actions.
3. Open Actions, Web version, Run workflow. The page address appears when it finishes.
4. Open that address in Safari, and allow location when it asks.

## iPhone and CarPlay version ($99 a year to Apple)
No Mac needed. GitHub's Macs do the build.
1. Join the Apple Developer Program at developer.apple.com.
2. Register two bundle IDs: one of your own, such as `com.yourname.milepost`, and the same with `.widget` on the end.
3. In App Store Connect, create an app with the first ID. Then under Users and Access, Integrations, create an API key with the Admin role and download it.
4. In the GitHub repository, open Settings, Secrets and variables, Actions. Add variables `BUNDLE_ID`, `TEAM_ID`, `ASC_KEY_ID` and `ASC_ISSUER_ID`. Add a secret `ASC_KEY` holding the full text of the key file.
5. Open Actions, iPhone app, Run workflow. When it finishes, add yourself as an internal tester in TestFlight and install the app from there.

TestFlight builds expire after 90 days. Run the workflow again to renew.

## Using it
Open the app and tap Start drive before you pull out. Apple ends a Live Activity after eight hours; opening the app after seven restarts it.

## Known limits
- The iPhone app builds and passes its test on a simulated iPhone (12/26/2026). It has not run on a real phone or in a car yet.
- Speed limits exist for state and US highways only. The state data has none for county roads.
- Highways also show the routes that share them and the street name in town, worked out from state and Census names.
- Mileposts are the state's reference points. A green sign can sit a little off.
- Addresses: the web version looks them up once per stop through OpenStreetMap (numbers can be estimates), or ArcGIS with your own key. OpenStreetMap allows this only for an app with very few users, so use a key for a bigger group. The iPhone app uses Apple. Confirm before relying on one.
- Address keys are typed in on the phone and stay on it. Never put one in this repository.
- Wrong or missing local limit? Add it to `tools/limit_fixes.json` with the two end points. Those win over the map data.
- Guardrails: state highways only, from the Colorado Department of Transportation inventory surveyed in 2017 ([source](https://www.arcgis.com/home/item.html?id=6290b575c83349c6b63a403d00c9ec89), CC BY-SA 4.0). Type names are read from the state's codes. Beside a guardrail or just past it, anyone can mark it not there or add a missing one, up to 10 changes a day per phone. On state highways a change reaches everyone once a second phone agrees. On every other road one phone is enough. (Side roads were added on the website after the iPhone version was paused.) The shared list is a free Firebase Realtime Database: put its address in `web/shared.json` and the rules from `tools/database.rules.json` in its Rules tab. It holds the guardrail, its mileposts and a random code per phone, no names. The two-phone, location and daily limits are kept by the app, not the database, so this suits a small group that trusts each other. Until the address is set, changes stay on each phone.
- Data: Colorado Department of Transportation open data, with county road names checked against the US Census, retrieved 12/26/2026. Speed limits on county roads and city streets come from © [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors (Open Database License) and most streets have none listed. When stopped on one of those, the sign shows the nearest listed limit with that road's name under it. Limits may lag behind posted signs. Go by the sign.

## Disclaimer
Not an official source. Milepost is a personal project and is not affiliated with or endorsed by any government agency. Mileposts, road names, speed limits, guardrails, addresses and GPS positions can be wrong, late or missing. Posted signs and road conditions always come first. Confirm your location yourself before relying on it, especially in an emergency. Do not handle your phone while driving. Provided as is, with no warranty. Use at your own risk.

## iPhone version: paused 12/27/2026
The website is the version in use. The iPhone and CarPlay code in `ios/` matched the website and passed its build on this date (commit b43a12a). Nothing in it runs or costs anything while paused. To pick it back up, bring over changes made to `web/engine.js` and `web/index.html` since that commit, then check the two against each other with the scripts in `tools/`.
