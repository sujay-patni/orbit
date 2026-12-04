---
id: agents-gateway
title: Connect an agent through a gateway
section: Agents
order: 1
module: agents
routes: [agents/gateway, agents/gateway/activity]
keywords: [gateway, Doorbell, connector URL, agent, pairing, approval, biometrics, resume]
related: [agents-usb, features, privacy-lock]
---
## What it is
A gateway lets an approved agent read selected Orbit accounts while you keep the app open and unlocked. You can share selected accounts and ledger-wide categories and tags. Orbit hides notes and descriptions unless you choose to share them.

## Steps
1. Turn on Agents in More → Settings → [Features](orbit:settings/features), then open [Agents](orbit:agents).
2. Choose [Connect through a gateway](orbit:agents/gateway). Enter your gateway’s HTTPS address and tap Connect. If an invite is needed, ask the gateway operator.
3. Copy the Connector URL and paste it into your agent. In Orbit, turn on Accept new connection and compare the code with the one in your browser.
4. Select the accounts and note visibility you want to share. If the codes match, tap Approve and follow the strong biometric prompt.

## Questions
**Why has access paused?** Open and unlock Orbit, then tap Resume. You can revoke a connection and review recent read activity on the Gateway screen.

**Can the agent change an entry over the gateway?** Gateway access is read-only. Separate [USB access](help:agents-usb) can allow changes you authorize.
