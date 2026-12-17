# AfterCall

**Which deadline still counts?** A caller promises a report by Friday at 11 AM, then moves it to Tuesday at 4 PM. AfterCall keeps both conversations and shows one current deadline with the previous one crossed out. The user can check the quote, play the recording and decide who owns the task.

**Comsync FDE internship · Option 3 — Surprise Us**

I chose Option 3 because the people on the call are already talking to each other. An assistant can help afterwards without interrupting them or asking either person to talk to a bot.

## What happens after a call?

<img src="docs/recording-settings.png" align="right" width="180" alt="AfterCall recording settings with cloud processing on and controls for monitoring and live sync">

AfterCall is for people who agree to work over the phone and then have to remember which promise changed. A freelancer can open a task, see what the client actually said and replay the call before acting.

| Conversation | Active deadline |
| --- | --- |
| “I'll send the Atlas report on Friday at 11 AM.” | Friday, 11 AM |
| “Let's move the Atlas report to Tuesday at 4 PM.” | ~~Friday, 11 AM~~ → Tuesday, 4 PM |

**Before trying it** · Use a compatible Android 10+ phone and a dialer that saves shared MP3s. Set up the [USB backend](#run-locally) or [your own cloud backend](#optional-independent-cloud-setup). Both paths use Gemini. This repository includes no credentials.

<br clear="right">

## How it works

```mermaid
flowchart TD
    A[ODialer saves a shared MP3] --> B[Kotlin checks MediaStore]
    B --> C{Processing mode}
    C -->|USB| D[Local FastAPI server]
    C -->|HTTPS| E[FastAPI on Vercel]
    D --> F[Gemini extracts speech and commitments]
    E --> F
    F --> G[FastAPI validates notes and times]
    G --> H[Android stores notes on the phone]
    H --> I[Flutter matches open tasks and shows changes]
```

The [model prompt and output schema](server/main.py) cover Hindi, English and Hinglish. The [matching code](mobile/lib/commitments.dart) runs on the phone. A single matching open task can receive a new deadline. If more than one task could match, the app avoids silently replacing one. A speaker number is local to a recording, so the user confirms ownership.

[Observed results and failure log](TESTING.md) · [Backend tests](server/test_main.py) · [Task matching checks](mobile/test/check.dart)

## Try the two-call scenario

Use a test contact and a fictional project. Get everyone's permission for recording and cloud processing. Keep personal details out of the demonstration.

1. In ODialer, choose manual recording. In AfterCall, grant audio access, enable monitoring and allow notifications. In Settings, start the 30-minute Live Sync session. Wait a few seconds.
2. Record a short SIM call with a promise to deliver the Atlas report on Friday at 11 AM. End the call and wait for a notification.
3. Record another call with the same contact explicitly moving the Atlas report to Tuesday at 4 PM.
4. Open Follow-ups and check the date change against the transcript. In Transcript, select your speaker label for that recording. Check Mine and Waiting on. If only “4 baje” was spoken, confirm AM or PM.
5. Stop monitoring before private calls. Ending Live Sync alone leaves ordinary monitoring on.

The Android implementation was tested on an OPPO Reno 10 5G running Android 15 with ODialer. Another dialer must expose the same MP3 folder through MediaStore. The application does not record calls itself.

## Run locally

Use Python 3.12, Flutter with Dart 3.8 or later, Android SDK 36, JDK 17 and one USB-debugging device. Put adb and Flutter on PATH. Supply your own Gemini API key in the backend shell. Keep the local API bound to loopback. It has no local authentication.

From the repository root, run the following in one terminal.

```sh
cd server
python3.12 -m venv .venv
. .venv/bin/activate
python -m pip install -r requirements.txt
python -m unittest -v
# Set GEMINI_API_KEY in this shell or store the key in server/.gemini-key.
sh start.sh
```

In a second terminal, run these commands from the repository root.

```sh
adb reverse tcp:8000 tcp:8003
cd mobile
flutter pub get
flutter analyze lib test
dart --enable-asserts test/check.dart
flutter run
```

Keep Cloud processing off for USB mode. If the phone reconnects, repeat the adb reverse command. An internet connection is still needed for Gemini.

## Optional independent cloud setup

Install the debug app first. Sign into the Vercel CLI on your own account. Keep a single-line key in server/.gemini-key. From the repository root run `bash deploy.sh` with the device connected. This helper provisions a personal deployment, checks authentication and pairs the debug install. It assumes the default Vercel project domain. The original deployment used the Vercel API directly. The CLI helper has not been run end to end on a fresh account.

The production runtime uses server/main.py and server/requirements.txt. Configure GEMINI_API_KEY, AFTERCALL_CLOUD=1 and AFTERCALL_TOKEN_SHA256 in production. The local device token is provisioned via ADB and stored outside Android backups. Never distribute that token. A clean install requires pairing again.

Select Settings → Cloud processing. The phone now uses HTTPS without USB forwarding. GET /health checks configuration only. POST /notes accepts an MP3 body with a recorded timestamp and requires the paired bearer token on Vercel. Cloud input is limited to 4 MB, local input to 12 MB. No public demo credentials are included.

## Code guide

| File | What to inspect |
| --- | --- |
| mobile/android/app/src/main/kotlin/in/vedant/aftercall/MainActivity.kt | MediaStore query, background jobs, retry loop, playback, notifications and private app preferences |
| server/main.py | Gemini prompt inside analyze(), response schema, authorization and time normalization |
| mobile/lib/commitments.dart | Speaker mapping, uncertain times and cross-call matching |
| mobile/lib/main.dart | Call history, transcript, task ownership and follow-ups |
| server/test_main.py and mobile/test/check.dart | Offline checks for validation, authorization, time parsing and matching |

The Android worker reads newly indexed MP3s in `Music/Recordings/Call Recordings/`. It skips pending files and saved call IDs. FastAPI sends the audio and timestamp to Gemini 3.1 Flash-Lite. The phone derives the timeline from saved notes. A reschedule replaces an earlier follow-up only when one open item matches the displayed contact and normalized topic. The original call remains visible.

## Next experiment

With one more week, I would add an approval step before a recording leaves the phone. I would test whether people prefer approving each upload or enabling automatic processing for a short session.

## Privacy and limits

Monitoring processes all eligible new recordings, including pending retries. The cloud route sends audio to Vercel and Gemini, while USB mode sends it through the local server to Gemini. Free-tier provider data policies apply. The backend does not intentionally save audio to a database. Android stores notes in app preferences. Clearing notes does not delete ODialer recordings or recall uploads.

Live Sync checks about every five seconds while idle and backs off after failures. Ordinary Android jobs may be delayed. Speaker labels can change between calls. Contact names may collide, differently worded topics may miss a match and AI output needs review. See [Testing and trade-offs](TESTING.md).
