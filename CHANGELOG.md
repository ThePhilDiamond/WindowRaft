# Changelog

All notable changes to Window Raft (called FloatPiP until 0.2.0) are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html) as [RELEASING.md](RELEASING.md) describes. Changes waiting for the next release are in [changes/](changes/README.md).

## [Unreleased]

## [0.7.0] - 2026-12-20

### Added

- The picture hides while the window it shows is the front window, and comes back when another window is in front.

### Changed

- README: a Protected video section on why streaming services may refuse to play while a picture floats, and what to do.
- One window at a time: the menu item to choose another window is now Switch Window, which stops the current picture before floating the next; while the picker is open, the window floating until then isn't offered and is marked as already floating. A choice of more windows or a whole screen is ignored, so Window Raft doesn't need the Screen Recording permission.

## [0.6.3] - 2026-12-18

### Fixed

- Dragging the picture between two displays with different pixel densities (such as a Retina laptop and an external monitor) no longer shows it zoomed into one corner and cut off with square corners. The picture now belongs to the display under the pointer: the moment the pointer crosses, it moves wholly onto the other display at its size there, and until then any part of it past the edge of its display is hidden.

## [0.6.2] - 2026-12-10

### Fixed

- Window Raft no longer uses the processor each time the pointer moves while nothing is floating. It watches the pointer, to bring up the picture's buttons, only while a picture is showing; before, it did from the moment it opened.

## [0.6.1] - 2026-12-10

### Fixed

- The card behind the picture's buttons now has a light outline, so it shows on dark windows and backgrounds. Before, only the buttons' rings showed there.

## [0.6.0] - 2026-11-30

### Added

- Buttons on the picture: a pin that switches Snap to Corners, and minus and plus that make the picture one size smaller or larger while keeping the clicked button under the pointer, so you can keep clicking. They sit on a small card in the picture's corner nearest the screen's corner: inside a large picture (with its background showing while the pointer is on the picture), and sliding out beside a small one; on a circle the card curves with it. The picture is now never under 100 points high.

## [0.5.0] - 2026-11-26

### Changed

- The menu's Stop is now **Stop Floating**, and the Position submenu is now one **Snap to Corners** item: ticked, the picture settles into the nearest corner; unticked, it stays where you drop it.

### Fixed

- Stop Floating is now greyed out until you pick a window, and Checking for Updates… while a check or install runs. Before, both could still be chosen.

## [0.4.1] - 2026-11-23

### Fixed

- The update offer no longer closes when you want to read what's new: it now lists the release's changes itself, with a link to the release page that leaves the offer open. Before, its What's New button closed it, and you had to check for updates again. After you choose Later, the menu's Check for Updates item says an update is available and opens the offer again.

## [0.4.0] - 2026-11-23

### Changed

- Window Raft's icon and menu bar icon now have an oar beside the floating picture, its blade dipping into the ripples, so they show a raft as well as a window.

## [0.3.0] - 2026-11-23

### Added

- If macOS hides Window Raft's menu bar icon, as it does behind the camera notch when the menu bar is full, open Window Raft again from Finder or Spotlight to show its menu under the pointer.

### Changed

- Window Raft no longer opens the window picker when it starts, where the picker covered its menu bar icon. Choose Pick a Window… from its menu instead.

### Fixed

- macOS's screen-sharing indicator no longer stays in the menu bar, naming Window Raft, while nothing is floating. It shows only while you pick a window or one is floating.

## [0.2.0] - 2026-11-23

### Added

- A small note on the floating picture says whether people watching your screen share can see it, and the new Hide from Screen Sharing setting in the menu turns the hiding off and on.
- Stay Where Dropped: the picture can now stay wherever you drag it, instead of snapping to a corner.
- Zoom into the center of the floating window, from 100% (the whole window) to 400%, from the new Zoom menu, or by scrolling or pinching on the picture.
- Show Sharing Note on Picture, in the menu, turns the note about screen sharing off for anyone who finds it distracting; the note now says it can be hidden.
- While macOS's window picker is open, a note at the top of the screen explains that its Share Window button floats the window and shares nothing.
- Window Raft can update itself: it checks GitHub once a day (or when you choose Check for Updates…), and installs a new version only when you choose to and only if its signature checks out. Check for Updates Automatically, in the menu, turns the daily check off.

### Changed

- The Corner menu is now Position (Snap to Corners or Stay Where Dropped); you choose a corner by dragging the picture to it.
- FloatPiP is now called Window Raft. The app, its downloads, and its GitHub page use the new name, and your settings carry over. Delete the old FloatPiP app after you install Window Raft.

### Fixed

- The floating picture can now be dragged right up to the top of the screen, and the Top Left and Top Right corners place it just under the menu bar. Before, it stopped about an eighth of the way down the screen.

## [0.1.0] - 2026-11-22

### Added

- Float one window, picked in macOS's own window picker, in a picture in a corner of the screen, on top of everything, on every desktop and over full-screen apps.
- The picture is left out of screen sharing (tested on macOS 26.6.2).
- Choose its corner, its size (10% to 90% of the screen's height), and its shape (rounded, circle, or rectangle) from the menu bar icon or by right-clicking the picture.
- Drag the picture to move it; it snaps to the nearest corner. FloatPiP remembers your choices.
- The picture floats the way macOS and calling apps show floating video: two soft shadows and a faint hairline, with no border.

[Unreleased]: https://github.com/ThePhilDiamond/WindowRaft/compare/v0.7.0...HEAD
[0.7.0]: https://github.com/ThePhilDiamond/WindowRaft/compare/v0.6.3...v0.7.0
[0.6.3]: https://github.com/ThePhilDiamond/WindowRaft/compare/v0.6.2...v0.6.3
[0.6.2]: https://github.com/ThePhilDiamond/WindowRaft/compare/v0.6.1...v0.6.2
[0.6.1]: https://github.com/ThePhilDiamond/WindowRaft/compare/v0.6.0...v0.6.1
[0.6.0]: https://github.com/ThePhilDiamond/WindowRaft/compare/v0.5.0...v0.6.0
[0.5.0]: https://github.com/ThePhilDiamond/WindowRaft/compare/v0.4.1...v0.5.0
[0.4.1]: https://github.com/ThePhilDiamond/WindowRaft/compare/v0.4.0...v0.4.1
[0.4.0]: https://github.com/ThePhilDiamond/WindowRaft/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/ThePhilDiamond/WindowRaft/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/ThePhilDiamond/WindowRaft/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/ThePhilDiamond/WindowRaft/releases/tag/v0.1.0
