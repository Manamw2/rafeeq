# Project: Rafeeq (autism skills app for children), Flutter, Android only
- Arabic only, RTL, hardcoded Arabic strings, no localization system
- State: Riverpod. Navigation: go_router. Folder structure: feature-first (lib/features/<name>/{data,ui,state})
- Backend: Firebase (Auth, Firestore). Reminders: local notifications
- Child-facing UI: calm colors, buttons 56px+, positive-only feedback, no red/error language
- Rules for the AI: do only what I ask in this prompt. Don't edit unrelated files. Check pub.dev for current package versions. Explain what you changed in 3-5 lines.
- Data model: (paste the model below)
## Design reference
rafeeq-ui.html is a visual prototype. Use it only for layout, colors, spacing, icons and Arabic copy.
It is NOT code to port. Build idiomatic Flutter widgets. Where it conflicts with this file, this file wins.


users/{uid}: parent profile and PIN hash
users/{uid}/children/{childId}: name, age, avatar
users/{uid}/children/{childId}/schedule/{itemId}: title, icon, time, days, skillIds
users/{uid}/cards/{tagId}      // document id IS the normalized tagId; shared by all children of the account
  - tagId: string              // uppercase hex, no separators
  - skillId: string            // references skills/{skillId}
  - label: string
skills/{skillId}             // shared, read-only for users, seeded manually
  - category: string         // "independence" | "social" | "vocational"
  - title: string
  - thumbnail: string        // Storage download URL
  - cameraCheck: bool        // true = guided step mode, false = plain video
  - steps: array<map>        // [{ text: string, videoUrl: string }]


## Schedule rules
- days uses DateTime.weekday numbers: 1=Mon ... 7=Sun. An empty days list means "every day".
- time is "HH:mm", 24-hour, device local time.
- "Now" item = the latest item whose time has passed today and is not done. "Next" = the first item after the current time.
- Completions: users/{uid}/children/{childId}/completions/{yyyy-MM-dd_itemId}.
- An item with skills is done when the child finishes its last skill. An item without skills is done when the child taps "خلصت".

## Reminder rules
- Local notifications only (flutter_local_notifications). No server, no FCM.
- Android only. Guard everything with kIsWeb / Platform checks so the Chrome build doesn't crash.
- Notifications are scheduled on the device for the SELECTED child's schedule.
- Use the device's real timezone (flutter_timezone + timezone). Never hardcode a timezone.
- Item with empty days = every day. Otherwise repeat weekly on each selected day (1=Mon ... 7=Sun).
- Gentle wording: title "حان وقت <title>!", body "اضغط للبدء". Default sound, no aggressive vibration.
- Notification ids are deterministic from itemId + weekday, so rescheduling never duplicates.

## Guided step mode rules
- Applies to skills with cameraCheck = true. cameraCheck = false stays plain video.
- Phases per step: watch, do (camera on), check, ok, bad. After the last step: done.
- Camera is front-facing, ON only during the "do" phase, and released in every other phase and on exit.
 Never save, upload or log camera frames. Frames stay in memory only.
- Child-facing wording is positive only: wrong = "لنحاول مرة أخرى" with a hint, no red, no buzzers.
- Retries are unlimited. No attempt counter is shown to the child.
- Checking goes through an abstract StepChecker interface. Step 8 implements ManualStepChecker; Step 9 adds the AI one.
- In child mode, only a PIN-protected caregiver confirmation can mark a step correct in manual mode.
- Guided mode must work in caregiver mode (from the skill detail) and in child mode (from the 6b activity player).

## AI check rules
- Frames are captured only in the "doing" phase after the child taps "أنهيت الخطوة".
- A frame is JPEG, downscaled (longest side ~768px), sent once, never stored. Any temp file is deleted immediately.
- The AI returns JSON only: {correct: bool, confidence: number 0-1, hint: string in Arabic}.
- Low confidence, a timeout, an offline state or a malformed answer all fall back to the manual caregiver panel. Never block the child.
- The prompt is neutral and describes what correct looks like (the step's checkPrompt). It never describes or comments on the child.
- Wrong answers get a gentle Arabic hint. No negative words.
- API key and model id come from .env.

## NFC rules
- Android only, foreground reading only. Guard everything with kIsWeb so the Chrome build doesn't crash.
- A card is identified by its tag UID, normalized to uppercase hex without separators. We never write to cards.
- Card links live in users/{uid}/cards/{tagId}. They belong to the account, NOT to a child.
  A card is linked to one skill; the same skill can have several cards. The document id is the
  normalized tagId, so a card can't be linked twice. Fields: tagId, skillId, label.
- Linking, changing and unlinking cards are caregiver-only. Scanning a card to OPEN a skill also works in
  child mode, with no PIN, and must never let a child leave child mode or reach caregiver screens.
- Child-facing wording is positive only: an unknown card gets a gentle message, never an error.
- A card opens one skill (guided if cameraCheck = true, otherwise plain video). It isn't a schedule item,
  so it never calls markDone.
- If NFC is unsupported or off, offer the manual skill list instead.
- Debug builds only: a "simulate card" control emits a chosen tagId through the same code path as a real read.
  It must not exist in release builds.