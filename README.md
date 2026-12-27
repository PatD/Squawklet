# Squawklet

<p align="center"><img src="docs/hero.svg" alt="A green radar showing three planes overhead, with the flight and route of one of them" width="900"></p>

**See what's flying over you.** A small plane sits in your Mac's menu bar showing the airline overhead. Click it for the flight, route, aircraft, altitude and where to look, on an animated radar.

It also tells you when you can see the **International Space Station** or China's **Tiangong**, turns red if a plane nearby declares an **emergency**, and keeps a **logbook** of everything that flies over.

## On the radar

- **Zoom** out to 50 miles by scrolling, pinching or the magnifier buttons, to see what's coming your way.
- **Turn it** to match the view from your window: drag around the radar, or set it in Settings.
- **Airports and airstrips** nearby, small ones included. Tap one for its name.
- **Map lines** (off until you turn them on) show roads, runways and town names faintly under the planes.
- Helicopters, military planes, jumbos and gliders each have their own **shape**.
- **Pop it out** into its own window for a second screen or full screen. Arrow keys step through the planes, and ⌃⌥S, or keys you choose in Settings, opens the window from anywhere.
- Green, amber, blue or white **colors**, and an optional **ping** when a plane arrives.
- **Screaming Firehawks mode**, in Settings, swaps the whole look for a tilted radar on dark red glass, where each plane stands at its height above the ground. The plane in the menu bar becomes a fire hawk.
- On December 24, watch for a certain sleigh.

Click empty sky, the ✕ or Escape to let a plane go.

Click a plane for whether it's climbing, how old and how big it is, and how often you've seen it. **Today** shows the day's count, the highest, the farthest traveled and the busiest hour.

Free, with no account to make. Works on macOS 14 (Sonoma) or later.

## Two looks

Squawklet starts out as a green radar. Turn on **Screaming Firehawks mode** in Settings for the other look, and turn it off to go back.

<table>
<tr><th>Default</th><th>Screaming Firehawks mode</th></tr>
<tr valign="top">
<td><img src="docs/look-default.png" width="340" alt="The default look: a plane in the menu bar, and a green radar seen from above, with the chosen flight's details below it"></td>
<td><img src="docs/look-firehawks.png" width="340" alt="Screaming Firehawks mode: a fire hawk in the menu bar, and a tilted red radar with each plane standing at its height, with the chosen flight's details in a blue frame below it"></td>
</tr>
</table>

Both pictures show made-up planes.

## Install

1. **[Download Squawklet.zip](../../releases/latest/download/Squawklet.zip)**.
2. Open your **Downloads** folder. If you see the zip file, double-click it.
3. Drag **Squawklet** into your **Applications** folder.
4. Double-click **Squawklet**. Your Mac will say it can't check the app. Click **Done** (not Move to Trash).
5. Open the Apple menu → **System Settings** → **Privacy & Security**. Scroll down and click **Open Anyway**, then confirm.
6. Click the small plane at the top of your screen and choose **Use My Location**, or pick your spot on a map.

Steps 4 and 5 happen only the first time. They appear because this free app isn't registered with Apple, which costs a yearly fee.

Because Apple hasn't checked it, only download Squawklet from this page. If you use the command line, `gh attestation verify Squawklet.zip --repo PatD/Squawklet` proves a download was built here from this code, and each release lists a SHA-256 checksum. The app doesn't check for updates by itself. When you choose **Check for Updates…**, it asks GitHub for the latest release, and GitHub sees your IP address, as any website does.

**To remove it:** in Settings, choose **Clear Location and Data…**, then Quit from the app's options menu and drag Squawklet from Applications to the Trash. If you've already deleted it, its leftovers are the `Squawklet` folder in your home folder (the logbook), and in the `Library` folder `Application Support/Squawklet`, `Preferences/io.github.squawklet.plist`, and anything named `io.github.squawklet` in `Caches` and `HTTPStorages`.

## Good to know

- **Where are Pause, Settings and About?** Right-click or Control-click the plane in the menu bar, or use the options button at the bottom of its panel. **Pause** stops checking for planes for an hour or until you resume, and dims the icon.
- **Why is a plane missing?** Positions come from volunteers' radio receivers. In remote areas, low planes may not be heard. Some planes don't broadcast at all.
- **Why is there no route?** Private and military flights usually don't publish one.
- **Nothing in the menu bar?** A crowded menu bar can hide icons, especially next to a camera notch. Quit an app you don't need up there.

## Accessibility

- **VoiceOver** reads each plane, airport and space station on the radar, and can choose one.
- **Text size** in Settings goes up to twice the usual size.
- **Increase Contrast**, **Reduce Motion** and **Reduce Transparency** in System Settings are followed.
- The radar's shortcut can be changed. While VoiceOver is on, a shortcut with ⌃⌥ is turned off, because VoiceOver uses those keys.

## Where the data comes from

- **Live positions:** [adsb.fi](https://adsb.fi), with [adsb.lol](https://adsb.lol) (ODbL) as a backup. Both rely on volunteers' receivers, so low planes can be missed in remote areas. adsb.fi's data is for personal, non-commercial use.
- **Routes, airlines and airports:** [Virtual Radar Server standing data](https://github.com/vradarserver/standing-data) (CC0), included in the app. Flight numbers get reused, so a route is only shown when it fits where the plane is and which way it's heading.
- **A receiver at home (optional):** in Settings, enter the address of anything that serves `aircraft.json`, such as readsb, tar1090, ultrafeeder or PiAware.
- **Airports on the radar:** [OurAirports](https://ourairports.com) (public domain), included in the app.
- **Map lines (optional):** © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright), from the Overpass service, fetched about once a month.
- **Aircraft details:** year built comes with the live data; seats and sizes are typical published figures for common types, included in the app.
- **Typeface in Screaming Firehawks mode:** [Saira](https://github.com/Omnibus-Type/Saira), under the [SIL Open Font License](Resources/Fonts/OFL.txt), included in the app.
- **Space station orbits:** [CelesTrak](https://celestrak.org), fetched twice a day and saved, so predictions keep working offline for several days.

## Sky logbook

Every plane that comes within your overhead distance, and every space station pass, gets one line in a CSV file (by default `Squawklet/sky-logbook.csv` in your home folder; change it in Settings). It opens in Numbers or Excel. Lines are added when a plane has been gone for five minutes, so while a file is open elsewhere you may need to reopen it to see new ones. It never contains your location, but it does record when each plane passed, how far away and which way. **Someone could use a few lines of it to work out where you live, so don't post it publicly.**

## Emergencies and space stations

A plane within 50 miles broadcasting a distress code (7700, 7600, 7500) turns the menu bar item red. Stray codes do happen, so treat it as a flag, not news. Space stations show on the radar and in the panel, never in the menu bar, which is for planes.

## When services are down

- If adsb.fi stops answering, the app asks adsb.lol, waiting longer between attempts while both fail.
- With no internet at all, the menu bar plane is struck through and the panel says why, with a **Try Now** button. It also retries by itself when the network returns or the Mac wakes.
- A home receiver keeps working without the internet, and routes and airline names ship inside the app.

## Privacy

There's no account, no analytics and no ads.

**What goes out.** To find planes, Squawklet regularly sends an approximate position, the middle of an area about 7 miles across, to adsb.fi, or to adsb.lol when adsb.fi doesn't answer. If you turn on map lines, OpenStreetMap's Overpass service gets the same approximate position. Choosing your spot on a map uses Apple Maps, so Apple sees the area you look at. Space station data comes from CelesTrak, which isn't sent any position. Like any website, each of these sees your IP address, and we don't control how long they keep it.

**What stays on your Mac.** Your location, settings and saved map are kept in your `Library` folder, and the logbook wherever you choose, until you delete them. **Clear Location and Data…** in Settings does that.

**Precise location.** Squawklet normally remembers your location to within about 250 feet. If you turn on **Precise location** in Settings, it asks your Mac for its best position and keeps that exactly, on your Mac only. What the services get is the same approximate position either way. Turning it off rounds the saved position again, and choosing a spot on a map turns it off.

**When your Mac moves.** Squawklet looks up where you are once, when you ask. If you turn on **Update when my Mac moves**, it looks again each time it opens or your Mac wakes, and the services can see the rough areas you visit. If you turn off its permission in System Settings, it stops and asks what to do.

**What you share.** *Copy radar picture* draws the sky from the middle of that same approximate area, without the map, so it doesn't show where you live. A screenshot of the app does show your real surroundings, and so does the logbook, so take care where you post them.

## For developers

To build from source, run `./scripts/build-app.sh` with Apple's command line tools, or double-click **Install Squawklet.command** (a downloaded copy needs the same **Open Anyway** step). Pushing a tag such as `v1.0.0` makes GitHub publish the download linked above.

```
swift test                                   # tests for the core (needs Xcode, or Linux)
./scripts/build-app.sh                       # builds dist/Squawklet.app
dist/Squawklet.app/Contents/MacOS/Squawklet --demo            # made-up planes
dist/Squawklet.app/Contents/MacOS/Squawklet --snapshot out    # draws the views to PNG files
scripts/build_data.py <standing-data checkout> Resources/Data   # refreshes routes
```
