# Local development

[Project wiki](README.md) / Local development

## First run

Start Docker Desktop with Linux containers, then open a terminal in the directory containing `compose.yaml`. The default stack runs Phoenix, PostgreSQL, and LiveKit.

```sh
docker compose up --build -d --wait
```

Open [the local application](http://localhost:4000), register an account, and create a workspace. Open its board and add a work item. Refresh the page to confirm the item was saved. To try collaboration with a second account, follow the [workspace guide](workspace-guide.md).

## Everyday commands

| Task | Command |
| --- | --- |
| See service status | `docker compose ps` |
| Read startup errors | `docker compose logs web db` |
| Apply new migrations to a running stack | `docker compose exec web mix ecto.migrate` |
| Restart after a configuration change | `docker compose restart web` |
| Run the project's precommit checks | `docker compose exec web mix precommit` |
| Stop the stack and keep local data | `docker compose down` |

## When the app does not open

Check the [health endpoint](http://localhost:4000/health). HTTP 200 means Phoenix can query PostgreSQL. For HTTP 503, inspect the database service and its logs. If the default port is occupied, set `APP_PORT` in a local `.env` file, run `docker compose up -d --wait`, and open the application and health endpoint on the selected port.

See [optional configuration](../README.md#optional-configuration) for environment settings and [containers and persistence](../README.md#containers-and-persistence) for volumes and cache maintenance.
