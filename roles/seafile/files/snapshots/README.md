# Seafile conf snapshots

Reference copies of the config files **Seafile writes for itself** inside
`/root/seafile/data/seafile/conf/`. Nothing in the `seafile` role pushes these —
they exist so a box can be rebuilt from scratch without re-doing the setup
wizard by hand.

Take one after a change worth keeping:

```bash
just seafile-snapshot
```

Snapshots land in a timestamped directory here and **are meant to be
committed**. No ignore rule covers this directory.
