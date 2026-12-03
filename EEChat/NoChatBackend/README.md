# nochat backend

Cloud Functions, Realtime Database / Firestore / Storage rules, and the Slack
import planner and message runner.

`startSlackImport` plans and writes channels. `executeSlackImport` walks the
unpacked export's daily JSON files and writes messages so previous Slack chats
appear in the channel. Upload the unpacked export (the folder that contains
`users.json` and `channels.json`) to
`orgs/{organizationId}/slack-import/export` first.

Huddles use LiveKit. Bind `NOCHAT_LIVEKIT_URL`, `NOCHAT_LIVEKIT_API_KEY` and
`NOCHAT_LIVEKIT_API_SECRET`. `joinHuddle` mints a token; recording uses LiveKit
egress (`startHuddleRecording` / `stopHuddleRecording`).

## Layout

```
functions/src/connections/   Database handles, credential key names, third-party hosts
functions/src/constants/     Limits, field keys, paths, wire values
functions/src/authz/         Authority resolution, permissions, audit
functions/src/callable/      HTTPS callables (members, orgs, migration)
functions/src/slack/         Export planning, markup, message write, import runner
rules/                       Enforcement boundary
```

Database URLs, Secret Manager key names and Slack / Jira / LiveKit hosts live
only in `functions/src/connections/connections.ts`. Copy `functions/.env.example`
to `.env.local` for emulators. Never commit filled values.

Every number and path the Functions use is declared in `functions/src/constants`
and documented there. The Dart client keeps a matching copy in `nochat_core`.
Changing one without the other is a data-format break, not a compile error.

## Commands

```
cd functions
npm test
npx tsc --noEmit
```

Start the emulators from this folder with `firebase emulators:start` after
`firebase login` and a project is selected.
