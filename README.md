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
- **Pop it out** into its own window for a second screen or full screen. Arrow keys step through the planes, and ⌃⌥S opens the window from anywhere.
- Green, amber, blue or white **colors**, and an optional **ping** when a plane arrives.
- On December 24, watch for a certain sleigh.

Click empty sky, the ✕ or Escape to let a plane go.

Click a plane for whether it's climbing, how old and how big it is, and how often you've seen it. **Today** shows the day's count, the highest, the farthest traveled and the busiest hour.

Free, with no account to make. Works on macOS 14 (Sonoma) or later.

## Install

1. **[Download Squawklet.zip](../../releases/latest/download/Squawklet.zip)**.
2. Open your **Downloads** folder. If you see the zip file, double-click it.
3. Drag **Squawklet** into your **Applications** folder.
4. Double-click **Squawklet**. Your Mac will say it can't check the app. Click **Done** (not Move to Trash).
5. Open the Apple menu → **System Settings** → **Privacy & Security**. Scroll down and click **Open Anyway**, then confirm.
6. Click the small plane at the top of your screen and choose **Use My Location**.

Steps 4 and 5 happen only the first time. They appear because this free app isn't registered with Apple, which costs a yearly fee.

**To remove it:** choose Quit in the app's options menu, then drag Squawklet from Applications to the Trash.

## Good to know

- **Why is a plane missing?** Positions come from volunteers' radio receivers. In remote areas, low planes may not be heard. Some planes don't broadcast at all.
- **Why is there no route?** Private and military flights usually don't publish one.
- **Nothing in the menu bar?** A crowded menu bar can hide icons, especially next to a camera notch. Quit an app you don't need up there.

## Where the data comes from

- **Live positions:** [adsb.fi](https://adsb.fi), with [adsb.lol](https://adsb.lol) (ODbL) as a backup. Both rely on volunteers' receivers, so low planes can be missed in remote areas. adsb.fi's data is for personal, non-commercial use.
- **Routes, airlines and airports:** [Virtual Radar Server standing data](https://github.com/vradarserver/standing-data) (CC0), included in the app. Flight numbers get reused, so a route is only shown when it fits where the plane is and which way it's heading.
- **A receiver at home (optional):** in Settings, enter the address of anything that serves `aircraft.json`, such as readsb, tar1090, ultrafeeder or PiAware.
- **Airports on the radar:** [OurAirports](https://ourairports.com) (public domain), included in the app.
- **Map lines (optional):** © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright), from the Overpass service, fetched about once a month.
- **Aircraft details:** year built comes with the live data; seats and sizes are typical published figures for common types, included in the app.
- **Space station orbits:** [CelesTrak](https://celestrak.org), fetched twice a day and saved, so predictions keep working offline for several days.

## Sky logbook

Every plane that comes within your overhead distance, and every space station pass, gets one line in a CSV file (by default `Squawklet/sky-logbook.csv` in your home folder; change it in Settings). It opens in Numbers or Excel. Lines are added when a plane has been gone for five minutes, so while a file is open elsewhere you may need to reopen it to see new ones. It records how far away and which way each plane was, not your location.

## Emergencies and space stations

A plane within 50 miles broadcasting a distress code (7700, 7600, 7500) turns the menu bar item red. Stray codes do happen, so treat it as a flag, not news. Space stations show on the radar and in the panel, never in the menu bar, which is for planes.

## When services are down

- If adsb.fi stops answering, the app asks adsb.lol, waiting longer between attempts while both fail.
- With no internet at all, the menu bar plane is struck through and the panel says why, with a **Try Now** button. It also retries by itself when the network returns or the Mac wakes.
- A home receiver keeps working without the internet, and routes and airline names ship inside the app.

## Privacy

Your exact location stays on your Mac. The app sends a position rounded to about a mile to the flight data service, and, only if you turn map lines on, to OpenStreetMap's Overpass service. A copied radar picture leaves the map out. There are no analytics.

## For developers

To build from source, run `./scripts/build-app.sh` with Apple's command line tools, or double-click **Install Squawklet.command** (a downloaded copy needs the same **Open Anyway** step). Pushing a tag such as `v1.0.0` makes GitHub publish the download linked above.

```
swift test                                   # tests for the core (needs Xcode, or Linux)
./scripts/build-app.sh                       # builds dist/Squawklet.app
dist/Squawklet.app/Contents/MacOS/Squawklet --demo            # made-up planes
dist/Squawklet.app/Contents/MacOS/Squawklet --snapshot out    # draws the views to PNG files
scripts/build_data.py <standing-data checkout> Resources/Data   # refreshes routes
```
