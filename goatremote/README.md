# CouchRemote

Personal macOS app: A2540 Siri Remote + the remote's own mic + on-device speech, so a Mac can act as a TV.

Not GoatRemote. Not for sale. See `PLAN.md`.

## Run

```bash
cd CouchRemote
./build_app.sh
open CouchRemote.app
```

Menu bar item is **TV**. Pairing steps are in that menu.

Pair the A2540: hold **TV/Home + Volume Up for 5 seconds**, then Connect in System Settings → Bluetooth. Turn the Apple TV off first or it will steal the remote.

Hold the **right-side Siri button** and speak into the remote.

Log: `/tmp/couchremote.log`
