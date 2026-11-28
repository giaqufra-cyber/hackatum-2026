# Request flows

[Backend guide](README.md) · [HTTP API](http-api.md) · [Data model](data-model.md)

## Adopt a tree, then leave a message

```mermaid
sequenceDiagram
    actor Sender as Sender
    participant API as Flask API
    participant DB as SQLite
    actor Recipient as Fellow adopter

    Sender->>API: POST /trees/{treeId}/adopt
    API->>DB: Set adoption and notify existing adopters
    API-->>Sender: 201 with updated user and tree
    Sender->>API: POST /trees/{treeId}/messages
    API->>DB: Verify both adoptions and save message and notification
    API-->>Sender: 201 with message
    Recipient->>API: GET /trees/{treeId}/messages
    API-->>Recipient: Sent and received messages at this tree
    Recipient->>API: POST /messages/{messageId}/read
    API->>DB: Delete message and its linked notification
    API-->>Recipient: 204
```

A user can adopt one tree at a time. Repeating an existing adoption returns `200` without sending another notification. When the user adopts a tree for the first time or rejoins after unadopting, notifications are created for the other current adopters.

A message and its recipient notification are saved in the same transaction. The message list is scoped to sender and recipient. Both must be adopters when the message is sent. Existing messages are listed by participant even if that person subsequently unadopts the tree. The notification endpoints are designed for polling, and marking a notification read changes its badge state without consuming the message.

## Give words, time, or a thing

| Flow | What persists | Who can see it |
| --- | --- | --- |
| **Words** | A gift and one read receipt per reader. An unpinned note stays stored after being opened. | The list hides unpinned text. Opening it reveals the text and removes the note from that reader’s tree list. Pinned notes stay visible. |
| **Time** | A gift with a care action or report. Care records a photo flag. | The gift is included in the tree’s gift list with its note. |
| **Thing** | A gift and, once taken, a single claim with a code and expiry. | The gift note is visible to its author and claimant. The serialized claim normally exposes its code only to the claimant. |

Private messages and words gifts are separate features. Reading a private message removes it for both people. Opening a words gift records a receipt for the reader.

```mermaid
stateDiagram-v2
    state "Thing gift hangs on the tree" as Available
    state "Claim created with a 30-minute code" as Claimed
    state "Code redeemed" as Redeemed
    state "Code expired" as Expired

    [*] --> Available: Create gift
    Available --> Claimed: Claim gift
    Claimed --> Redeemed: Valid code at the matching shop
    Claimed --> Expired: Code validity ends
```

After one claim, the gift cannot be claimed again, even if the code expires. Claiming normally starts a seven-day cooldown for the caller across all trees. The demo reset adjusts the caller’s claim timestamps for cooldown purposes, leaving expiry and redemption state as they are. Redeeming a code is a separate request with its own outcome status. The shop and payment experience is simulated in this prototype.

## Browse the map and render a tree

```mermaid
flowchart LR
    Map["Visible map area"] -->|"GET /trees with a bounding box"| DB["Tree summaries"]
    DB --> Detail["Open a tree profile"]
    Detail -->|"GET /trees/{id}"| Facts["Tree details and crown profile"]
    Detail -->|"GET /weather"| Weather["Munich weather"]
    Facts --> Scene["Request a GLB scene"]
    Weather -->|"Optional weather and time parameters"| Scene
    Scene -->|"GET /trees/{id}/model"| Render["Procedural tree and scene overlays"]
    Render --> Model["GLB with mode, season, and ETag"]
```

A radius query uses an indexed bounding box to find candidates and then filters by Haversine distance in Python. The model route generates the GLB using persisted tree attributes and the request’s rendering parameters. The client can pass the weather result, an explicit season or festival, and counts or items for the envelopes and hanging gifts. This lets the same geometry API produce plain trees and decorated scenes without fetching live weather during the model request.

If the caller omits `mode`, the renderer uses Munich’s current meteorological season, with transitions on March 1, June 1, September 1, and December 1. GLB exports are available through the CLI and the browser admin can also download linked model files.

## Chat and memory

The app sends chat history with each request. Flask accepts chat only for the caller’s adopted tree and builds a persona from tree attributes, optional weather and name, and the caller’s relevant memory for that tree. It sends that context to Anthropic and returns the reply without storing a full server-side chat transcript.

On a non-refusal response, a background task sends a short conversation window to Anthropic for classification. It may store a brief summary and mood, replacing the user’s previous memory. The response to the chat can complete before this work. The memory endpoint includes the user’s identity and restricts access to the tree’s adopters and admins. It returns the last 14 days, while the chat persona may use a memory up to 30 days old. See the [data model](data-model.md#deletion-and-retention) for pruning behavior.
