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

A message and its recipient notification are saved in the same transaction. Both participants must adopt the tree when the message is sent, and the sender must be within range. A participant who no longer adopts the tree receives an empty message list. A recipient away from the tree sees a locked message with no content. Opening it requires adoption and proximity. Marking its notification read leaves the message intact.

## Nearby notifications

```mermaid
sequenceDiagram
    actor Neighbour
    participant App as Flutter app
    participant API as Flask API
    participant DB as SQLite
    Neighbour->>App: Arrive near adopted tree
    App->>API: POST /notifications/nearby with tree ID and coordinates
    API->>DB: Find unseen personal, community-note and adopter alerts
    API-->>App: Up to 20 alerts
    App-->>Neighbour: Show an in-app banner
    App->>API: POST /notifications/nearby/seen with displayed IDs
    API->>DB: Mark the caller's displayed alerts seen
```

The app checks location while in the foreground. It uses a live, sufficiently accurate GPS fix and polls while within 35 metres of the adopted tree. The API checks the supplied position against that tree. Alerts are confirmed after the banner renders. The personal unread badge counts unopened personal messages independently from alert delivery. The optional debug-only map teleport can be enabled with `--dart-define=SIMULATE_TREE_ALERTS=true`.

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
    Expired --> Available: Next gift request releases unredeemed claim
```

An expired, unredeemed claim is released before most gift requests, allowing the gift to hang again. A redeemed claim remains. Claiming normally starts a seven-day cooldown for the caller across all trees. The demo reset adjusts the caller’s claim timestamps for cooldown purposes, leaving expiry and redemption state as they are. Redeeming a code is a separate request with its own outcome status. The shop and payment experience is simulated in this prototype.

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

The tree also learns short interest profiles per user and tree in the background. With at least two current adopters' profiles and suitable new interests, it may suggest an activity as a tree-authored post. Posts are listed for 21 days, with text locked away from the tree. Reading a post requires the adopter's reported position within range and records a per-user receipt. The normal suggestion interval is ten days. The tree can also suggest writing to a neighbour based on a recent memory. Sending that neighbour a personal message or dismissing the suggestion records a response.
