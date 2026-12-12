# Application architecture

[Project wiki](README.md) / Application architecture

## Follow a board update

1. The [Phoenix router](../lib/devloom_web/router.ex) maps `/workspaces/:workspace_id/board` to `BoardLive` inside the authenticated LiveView session.
2. [WorkspaceAuth](../lib/devloom_web/workspace_auth.ex) loads the user's workspace scope, tracks connected members, and rechecks access as the LiveView handles events and messages. A removed member can lose access while the page is open.
3. [BoardLive](../lib/devloom_web/live/board_live.ex) handles the UI event. The [Boards context](../lib/devloom/boards.ex) applies board rules, persists changes through Ecto, and broadcasts a board update on the board's PubSub topic.
4. Other connected board views receive the update and refresh their state. The saved work is available from PostgreSQL when a user returns later.

## Find the code for a feature

| Concern | Starting point |
| --- | --- |
| Accounts, credentials, and sessions | [Accounts](../lib/devloom/accounts.ex) and [web authentication](../lib/devloom_web/user_auth.ex) |
| Workspace membership and invitations | [Workspaces](../lib/devloom/workspaces.ex) |
| Team conversations and private threads | [Chat](../lib/devloom/chat.ex) and [DirectMessages](../lib/devloom/direct_messages.ex) |
| Canvas persistence and browser editing | [Whiteboards](../lib/devloom/whiteboards.ex) and [whiteboard JavaScript](../assets/js/whiteboard.js) |
| Meeting lifecycle and media services | [Meetings](../lib/devloom/meetings.ex) and [LiveKit integration](../lib/devloom/meetings/livekit.ex) |
| Database structure and schema changes | [Ecto migrations](../priv/repo/migrations/) |

## Find the corresponding tests

Use the [context tests](../test/devloom/) for persistence and domain rules, the [LiveView tests](../test/devloom_web/live/) for user interactions and access changes, and the [JavaScript tests](../test/js/) for browser-side whiteboard and transcript logic. See [local development](local-development.md) for the container commands.
