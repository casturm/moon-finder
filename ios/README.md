# Moon Finder for iPhone

Open [MoonFinder.xcodeproj](MoonFinder.xcodeproj), choose the shared **MoonFinder** scheme, and select an iPhone simulator running iOS 17 or later. The scheme includes the core XCTest bundle and the UI test bundle. The first launch uses the Portland, Oregon sample at 45.514615, −122.641564. **Use my location** requests location permission.

Run from the repository root. Use a new output directory for each recorded run.

```sh
review_tmp="$(mktemp -d /tmp/moon-review.XXXXXX)"
xcodebuild -version
xcrun simctl list devices booted
xcodebuild -project ios/MoonFinder.xcodeproj -scheme MoonFinder \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$review_tmp/build" CODE_SIGNING_ALLOWED=NO build

# Set SIMULATOR_UDID to the booted iPhone simulator's identifier.
xcodebuild -project ios/MoonFinder.xcodeproj -scheme MoonFinder \
  -destination "platform=iOS Simulator,id=$SIMULATOR_UDID" \
  -derivedDataPath "$review_tmp/build" -resultBundlePath "$review_tmp/test.xcresult" \
  CODE_SIGNING_ALLOWED=NO test
```

To run the same core XCTest sources on macOS with Xcode installed, use `sh ios/Tools/test-core.sh "$review_tmp/host"`. For a fixed-time manual launch, install the Debug build and pass the same argument as the UI test.

```sh
xcrun simctl install booted "$review_tmp/build/Build/Products/Debug-iphonesimulator/MoonFinder.app"
xcrun simctl privacy booted reset location com.casturm.moonfinder.moonfinder
xcrun simctl launch booted com.casturm.moonfinder.moonfinder --uitest-fixture
xcrun simctl io booted screenshot "$review_tmp/planner-default.png"
```

Tap **Use my location** and choose **Don't Allow** to exercise denial. Use **Settings → Accessibility → Display & Text Size → Larger Text** for the largest size, then capture `xcrun simctl io booted screenshot "$review_tmp/planner-largest.png"`. For DST checks, set the simulator zone to America/Los_Angeles and launch without the fixture if you want the current instant.

## Planner behavior

- Drag right to advance and left to rewind at **two elapsed minutes per point**. VoiceOver adjustment and the adjacent buttons step by 15 minutes. Date edits, day steps and drags switch to Preview. Playback advances one Gregorian calendar day per second in the device time zone. It pauses on backgrounding and stops at the local 2100 limit. **Now** resumes live time.
- Pan or pinch to explore. Tap a map point, select the crosshair with **Use map center**, or enter signed decimal coordinates. The line follows the selected instant and uses a dashed stroke below the horizon. The map projects polar coordinates onto its visible latitude range. The readout and ephemeris use the exact entered coordinates.
- The Moon disk and calculations run locally. Apple MapKit supplies the map tiles. The optional compass uses Core Location position and true heading while enabled in a foreground portrait session with a GPS observer. Position requests are associated with the explicit GPS selection, so a delayed response cannot replace a map pin.
- The disk uses the bundled NASA albedo, approximate pole orientation and the model's bright-limb rotation. Terrain shadows, earthshine and libration remain deferred. [Astronomy and image attribution](Resources/Credits.txt)

## Candidate parity adapter

The following command compiles the production astronomy source with a test-only CLI. Give it the reviewer's `cases.json` as an argument or on standard input. The adapter uses a JSON array of cases with a string `id`, an ISO 8601 instant with zone, and decimal latitude and longitude. Supported timestamp keys include `utc`, `iso`, `instant` and `date`. Coordinates can be flat or nested under `location`, `observer` or `coordinates`. It emits the requested flat result rows using degrees and the web model’s signed screen rotation.

```sh
swiftc -module-cache-path "$review_tmp/adapter-modules" \
  ios/Core/Astronomy.swift ios/Tools/Parity.swift -o "$review_tmp/moon-parity"
"$review_tmp/moon-parity" "$review_tmp/cases.json" > "$review_tmp/candidate.json"
```

Reference generation, case selection, comparison and acceptance verdicts are part of independent review.
