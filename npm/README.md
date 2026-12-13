# Unload

**Every gigabyte explained. Nothing deleted without your yes.**

A disk doctor and cleaner for macOS (14+), aimed at developers: caches, build folders,
simulators, leftovers from apps you removed, apps you no longer open.

```
npm install -g unload-mac
unload
```

Nothing is selected for you, and nothing is removed until you review your choice and type `yes`.
Try it safely first with `unload --dry-run`.

`unload doctor` shows your disk health, `unload scan` lists what could go, `unload --help` has the rest.
To remove it: `npm uninstall -g unload-mac`.
