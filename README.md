# Window Raft

<img src="docs/images/logo.png" alt="Window Raft's icon" width="128" align="right">

Watch one window in a small floating picture while you share your screen, without the people watching your share seeing it.

## What it is

Window Raft is a small, free, open-source macOS menu bar app. Pick any window, such as a video call, and Window Raft shows it live in a floating picture in a corner of your screen, on top of everything, on every desktop and over full-screen apps. macOS leaves the floating picture out of what you share (see [Left out of screen sharing](#left-out-of-screen-sharing)), so you can keep an eye on the call while you share something else.

Window Raft was called FloatPiP until version 0.2.0.

## Privacy

- Window Raft sees only the window you pick in macOS's own window picker, and only while it is floating. It needs no Screen Recording permission.
- Nothing is saved: each picture is drawn on screen and discarded.
- While a picture floats, Window Raft follows where the pointer is, to bring up the picture's buttons and its sharing note. It doesn't save or send that.
- No account, no analytics. Window Raft goes online only to check GitHub for a newer version, a minute after it opens and then once a day (turn that off in its menu), and to download an update you choose to install. See [docs/UPDATES.md](docs/UPDATES.md).

## System requirements

macOS 26 or later, on a Mac with Apple silicon.

## Quick start

1. Download `WindowRaft-vX.Y.Z.zip` from the [Releases page](../../releases), open it, and drag Window Raft to your Applications folder. (To build it yourself instead, see [BUILDING.md](BUILDING.md).)
2. Open Window Raft. Because it isn't notarized by Apple yet, macOS may ask you to confirm the first time: choose **Open**, or go to System Settings ▸ Privacy & Security and choose **Open Anyway**.
3. Click Window Raft's icon in the menu bar (a small picture afloat on rippling water, with an oar beside it; there is no Dock icon) and choose **Pick a Window…**.
4. macOS's window picker appears: click the window you want to float, then click **Share Window**. That is macOS's own wording, which Window Raft can't change; a note at the top of the screen says so. Nothing is shared: the window only floats on your screen.

If you can't see the icon, macOS may be hiding it: on a Mac with a camera notch, a full menu bar hides the icons that don't fit. Open Window Raft again from Finder or Spotlight to show its menu under the pointer, or right-click the floating picture for the same menu. To bring the icon back, make room by turning off other icons in System Settings ▸ Menu Bar.

## Options

Click the menu bar icon, or right-click the floating picture:

- **Pick a Window / Switch Window**: opens macOS's window picker. Window Raft floats one window at a time: Switch Window stops the current picture first, then floats the window you choose; the window floating until then isn't offered, and is marked as already floating while the picker is open. Press Escape in the picker to leave nothing floating. A choice of more windows or a whole screen is ignored.
- **Stop Floating**: closes the floating picture; greyed out until you pick a window.
- **Snap to Corners** (on by default): drag the picture to move it. While this is ticked, it settles into the nearest corner of its screen when you drop it, as macOS's own picture in picture does; untick it and the picture stays where you let go, kept wholly on screen. The pin button on the picture switches it too (see [Buttons on the picture](#buttons-on-the-picture)).
- **Size (Height of Screen)**: the picture's height as a share of the screen's height, from 10% to 90% (30% by default). The picture is never under 100 points high, room for its buttons (unless the window is so wide that the picture couldn't fit across the screen at that height).
- **Shape**: Rounded (the default) and Rectangle (sharp corners) show the whole window, never stretched; Circle shows the middle of it.
- **Zoom (Center of Window)**: 100% shows the whole window; 125% to 400% show its center larger, cutting away the edges, such as a call app's buttons. Scroll or pinch on the picture to zoom in 10% steps or smoothly.
- **Hide from Screen Sharing** (on by default): keeps the picture out of screen sharing. A small note on the picture says whether people watching your share can see it; it shows for a few seconds when the picture appears, and whenever the pointer is over it or its button card. It sits at the top of the picture, or at the bottom when the button card is in a top corner.
- **Show Sharing Note on Picture** (on by default): turn the note off if you find it distracting.

With more than one display, the picture is on the display under the pointer. Drag it across and the moment the pointer crosses, the picture moves wholly onto the other display at its size there (Size is a share of each display's height), keeping the pointer on it; until then, any part of it past the edge of its display is hidden. You drop it on the display the pointer is on, clear of its menu bar and Dock.

Window Raft remembers your choices. It stops by itself when the window closes, or when you stop it from macOS's screen-sharing icon in the menu bar.

The picture steps aside while the window it shows is the front window, since that window is already in view: click the window, or switch to its app while it's that app's front window, and the picture hides; bring any other window forward and the picture comes back where it was. A picture that first appears over its window already in front stays until another window has been in front (Window Raft's own menu and window picker don't count). Any other window of its app counts, apart from small ones sitting on the window (up to 100 points each way, such as the badge macOS puts over a shared window's buttons): a pop-up that the app draws as a larger window of its own (some suggestion lists do) brings the picture back while it's open. Window Raft floats single windows, never a whole screen, so this always applies.

## Buttons on the picture

Three round buttons on a small dark card change the picture without opening the menu. From the bottom:

- **Pin**: switches Snap to Corners. It shows a pin while the picture snaps to corners, and a crossed-out pin while it stays where dropped.
- **Minus** and **plus**: make the picture one Size step smaller or larger. The picture moves so the button you clicked stays under the pointer, ready for another click, unless the edge of the screen stops it. With Snap to Corners on, it settles back into its corner once the pointer leaves the picture and its card. A button that can't change the size (at the smallest or largest the picture can be) is dimmed.

The buttons and card are always the same size. The card is in the picture's corner nearest the screen's corner (for a picture in the top right of the screen, its top right). On a large picture it sits inside that corner (along the edge of a circle), the buttons faint, and the card's background shows behind them while the pointer is on the picture. On a picture under 240 points high (two and a half times the card's height), the card slides out beside it on that side and at that end while the pointer is on the picture or on the card's place, and the picture keeps room for it there (a picture too wide to leave that room has the card inside it instead); around a circle it curves to follow it. Dragging the picture across the screen moves the card to the other side, or the other end, once the picture's center is a quarter of the way past the middle, so a quick drag that only just crosses it doesn't flip it; resizing never moves it. With the card in a top corner, the sharing note moves to the bottom of the picture. Each button has a light ring and a dark edge, and the card a dark fill with a light outline, so they show on any picture or background; the button under the pointer darkens. The sharing note shows while the pointer is on the picture or the card.

## How it looks

The picture floats the way macOS and calling apps show floating video, with no border:

- It sits 3% of the screen's height in from the edges, clear of the menu bar and Dock.
- Rounded corners are 12% of the picture's height; a circle's radius is half its side.
- Two soft shadows lift it off the screen: a wide one (blur 10% of the picture's height, at least 4 points; 4% lower; 55% opacity) and a tight one (blur 2%, at least 1.5 points; 1% lower; 35%), with a white hairline 1 pixel wide at 35% opacity around the edge.

## Left out of screen sharing

Window Raft's window is marked as one macOS must not share (`NSWindow.sharingType = .none`). On macOS 26.6.2 this was tested: the marked window was left out of a capture of the whole screen, while a window from the same app that was not marked was captured. See [docs/SHARING-TEST.md](docs/SHARING-TEST.md) for how it was tested, and what wasn't. When you share a single window rather than your whole screen, the floating picture isn't in it anyway.

A video-calling app may draw its own preview of what you share. Check the first time that the people watching don't see the picture.

## Light on the Mac

Window Raft captures the window at the picture's own size, at most 30 frames a second, and only while a picture floats; while the picture steps aside for its window, at one frame a second. It watches the pointer, to bring up the picture's buttons, only while a picture is showing too.

## Protected video

While a picture floats, Window Raft is capturing a window, and macOS treats that like recording the screen. Some streaming services play protected video only when nothing is recording, so a movie or show in Chrome or another browser (Prime Video, for one) may refuse to play, or play with a black picture and sound, while a picture floats. Hiding the picture doesn't help, because its window is still being captured. Other apps that capture the screen cause the same block, such as DisplayLink Manager, which drives DisplayLink displays. To watch:

- Choose **Stop Floating** while you watch, and float the window again afterward.
- Or turn off **Use graphics acceleration when available** in Chrome's settings (chrome://settings/system); some people report that this lets the video play, sometimes at lower quality.
- Or try Safari, which handles protected video differently (not yet checked with Window Raft).

## Contributing

Reports, ideas, and pull requests are welcome: see [CONTRIBUTING.md](CONTRIBUTING.md). Everyone taking part follows the [code of conduct](CODE_OF_CONDUCT.md). Security problems go through [SECURITY.md](SECURITY.md).

## License

Window Raft is free software under the [GNU AGPL v3.0 only](LICENSE), and is also available under a commercial license: see [COMMERCIAL.md](COMMERCIAL.md). Use of the app is covered by the [terms of use](TERMS.md). The name and icon are covered by [TRADEMARKS.md](TRADEMARKS.md). All changes are in [CHANGELOG.md](CHANGELOG.md).
