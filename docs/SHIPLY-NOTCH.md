# Test the island on a Shiply Mac

Use a fresh, unlocked Apple silicon desktop with macOS 14+, Xcode and no
signed-in accounts or shared clipboard. Work in a clean checkout of the test
branch. The developer build can create a local signing identity. Skip installation.
The preview uses an empty media workspace with separate preferences. It bypasses
normal app startup and does not need provider credentials or personal files.

Run from Terminal on the graphical desktop. Stop on any failed check.

```sh
./build.sh --dev &&
./build/IsletbarDeveloper --selftest &&
./build.sh --test-suite=notch &&
./build/IsletbarDeveloper --profile-only &&
./build/IsletbarDeveloper --media-layout
```

The two probes check geometry and media resizing offscreen. The media test
creates temporary synthetic inputs. For visible testing run each command
separately. Each preview closes after 60 seconds and clears its preferences.

```sh
./build/IsletbarDeveloper --preview-media-notch small
./build/IsletbarDeveloper --preview-media-notch large
```

Use 1512 × 982 and 1728 × 1117 logical desktop sizes respectively if available.
Record the actual desktop size. The camera areas are synthetic examples of
180 × 32 and 210 × 38 points. The host keeps the VM's real desktop coordinates.
This tests the island window and media page. It cannot verify hardware occlusion,
system menu spacing around a physical camera, or the full app's hover behavior.

1. Start recording the clean desktop. Capture the closed shape at top center.
2. Click the center of the black strip. Check that the page expands downward
   and stays centered. Switch from video to images and watch the height change.
3. Open the image resize menu. Capture it above the island, choose width,
   and check that its control appears. Leave file inputs empty.
4. Click the same top center to collapse. Reopen, verify the selection remains,
   and collapse again. Check for clipping, jumps or lost clicks. Note whether
   Reduce Motion is on. A timeout alone does not count as a pass.

Save proof for each profile as `proof/<profile>/closed.png`,
`proof/<profile>/menu.png` and `proof/<profile>/flow.mp4` on the test machine.
Use the remote viewer's capture controls if available, or macOS Shift-Command-5
for the top center region and Shift-Command-3 for stills. Convert macOS MOV
recordings with `ffmpeg -i flow.mov -an -pix_fmt yuv420p flow.mp4` if installed.
Review the frames before sharing. Keep captures out of git.

## GitHub-hosted check

The Notch preview workflow runs on a standard arm64 macOS 26 runner when
the preview probes, validator or workflow change in a PR. It skips local
certificate creation with ISLETBAR_ADHOC_DEV=1. It never installs the app.
The synthetic profile sizes use the runner's display, logged with Reduce Motion.

ISLETBAR_PREVIEW_PROOF selects automated mode for the developer preview.
The probe presses the panel button, selects Images using the segmented control,
collapses, reopens and checks the selection, then closes. It samples only its
own panel with ScreenCaptureKit. Frames are centered on gray and played back
over ten seconds. The notch-preview artifact keeps six PNGs and flow.mp4 per
size for seven days. The checks reject blank, unchanged and mis-sized results.
Review the clip for clipping or jumps. Pointer hit testing and the separate
native resize menu still need the interactive check above.
