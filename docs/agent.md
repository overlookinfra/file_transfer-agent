# The agent

## Why an external agent

Choria runs a Ruby MCollective agent through a shim that loads the whole
MCollective library for every request, which costs most of a second on a
node before the action runs. An external agent is a plain process that reads
the request from a file and writes the reply to another, and this one loads
only the Ruby standard library, so a request costs a few tens of
milliseconds. A transfer could be thousands of requests, one per chunk, and
that difference is the difference between minutes and hours. The server also
validates every input against the JSON DDL before the process starts, so the
agent needs no MCollective runtime on the node at all.

## Actions

| Action | Purpose | Inputs | Outputs |
|--------|---------|--------|---------|
| `put` | Write one chunk of a file under a temporary name beside its destination, verify and rename on the last | `destination`, `token`, `offset`, `data`, `final`, `sha256`, `mode`, `run_as` | `bytes`, `size`, `sha256` |
| `abort` | Remove the temporary file of an upload that will not finish | `destination`, `token`, `run_as` | `removed` |
| `get` | Read one chunk of a file | `path`, `offset`, `max_bytes`, `run_as` | `data`, `bytes`, `size` |
| `stat` | Describe a path | `path`, `checksum`, `run_as` | `exists`, `type`, `symlink`, `size`, `mode`, `mtime`, `sha256` |
| `list` | List every entry under a directory, each regular file with its digest when asked | `path`, `max_bytes`, `checksum`, `run_as` | `entries` |
| `mkdir` | Create a directory and missing parents | `path`, `mode`, `run_as` | none |

Chunk `data` is base64 encoded in both directions and uncompressed for
simplicity. Compress a file before sending it when its size matters.

`run_as` is optional in every action. It names the user that the action
runs as, in at most 255 characters (see
[Running a request as another user](#running-a-request-as-another-user)).

## The temporary file

A file arrives chunk by chunk under `.file_transfer-<token>` beside its
destination, `token` being 16 lowercase hex characters the caller chooses
for that one file, until its final chunk, which must include `sha256`,
verifies it and renames it into place. A `put` that fails removes the
file, and `abort` removes it when the caller gives up on the node.

## Running a request as another user

For a request with `run_as`, the agent process switches to the user for
good before it touches a path: first to the user's groups, then to the
user's group and user ids, the real, effective, and saved ids alike. The
agent opens the reply file before the switch, since the server created it
for root alone. The server stops the agent process at the action's DDL
timeout, like for any request.

The agent starts no programs, so it has no input for a command that would
run in place of the switch. What `run_as` needs and how it fails is in the
[README](../README.md#running-as-another-user).

## The DDL files

`files/mcollective/agent/file_transfer.json` is the DDL the Choria server
reads. The Ruby DDL next to it is generated from the JSON with

```
choria plugin generate ddl file_transfer.json file_transfer.ddl --convert
```
