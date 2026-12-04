---
id: capture-setup
title: Turn on capture
section: Capture
module: capture
order: 1
routes: [capture/setup, capture/sms-scan]
needs: [module:capture]
keywords: [capture, sms, notification, bank message, automatic, alerts, health]
related: [capture-review, capture-custom-sources]
---
## What it is
Capture reads payment alerts from the banks and apps you choose and turns them into entries for you to review.

## What you need first
- Capture turned on in [Features](orbit:settings/features).

## Steps
1. Turn on Capture in More → Settings → Features. Open More → Capture → Capture setup.
2. Turn on Automatic capture.
3. Tap Allow next to Notification access and allow Orbit in Android settings.
4. Under Sources, tick the banks and apps you use.
5. If you like, turn on Read bank SMS and allow SMS when Android asks.

## Questions
**What does Orbit keep?** Orbit keeps text from the sources you tick. Captured text stays on your phone.

**Why can an item be saved automatically?** You can trust an individual rule in Capture setup. Review the limit and confirmation before turning it on.

**When are messages read?** When Orbit is open, including messages that arrive while it is open.

**Why are some messages missing?** Android hides some messages, such as one-time codes, from other apps. Health lists them as Hidden by Android.
