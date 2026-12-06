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
users/{uid}/children/{childId}/cards/{cardId}: NFC tag id, skillId
skills/{skillId}             // shared, read-only for users, seeded manually
  - category: string         // "independence" | "social" | "vocational"
  - title: string
  - thumbnail: string        // Storage download URL
  - cameraCheck: bool        // true = guided step mode, false = plain video
  - steps: array<map>        // [{ text: string, videoUrl: string }]