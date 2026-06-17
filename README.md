# history-compression-example

An example of using `dolt rebase` and a full garbage collection to reclaim disk
space in a [Dolt](https://www.dolthub.com) database.

Dolt keeps every version of every row going back to the first commit. A table
that churns hard can build up a large history of genuinely different chunks that
structural sharing and compression can't shrink. When that history grows past
what you want to pay for, you can squash it with `dolt rebase` and then delete
the now-orphaned chunks with `dolt gc --full`.

## Running it

```bash
./dolt-disk-space-demo.sh
```

Requires [`dolt`](https://github.com/dolthub/dolt) on your `PATH`. No network is
needed. Everything happens in a throwaway temp directory, so the script never
touches your real data.

## What it does

1. Creates a database and loads a table.
2. Churns the table over 20 commits, rewriting every row each pass, to build up
   a bloated history.
3. Shows that a normal `dolt gc --full` can't reclaim anything yet, because
   every commit is still reachable.
4. Squashes the history down to a single commit with `dolt rebase`, which
   orphans all the intermediate chunks.
5. Runs `dolt gc --full` to delete the orphaned chunks and reclaim the space.

A typical run goes from a few megabytes down to a couple hundred kilobytes:

```
=== 2. Churn the table over 20 commits ===
History is now 22 commits deep.
On-disk chunk store: 3.1M

=== 5. Reclaim the space with 'dolt gc --full' ===
On-disk chunk store: 156K   <- space reclaimed
```

## A warning

This is destructive. Squashing commits permanently deletes the history those
commits held, and once you `dolt gc --full` the intermediate versions are gone
for good. If you want to keep the full history, `dolt push` to a remote before
you squash and collect locally. The remote keeps every commit; your local clone
stays lean.
