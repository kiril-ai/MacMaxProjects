# VinylPop

A floating record player for Apple Music on your Mac.

<p>
<img src="screenshots/vinyl.png" width="300" alt="Vinyl mode">
<img src="screenshots/digital.png" width="300" alt="Digital mode">
</p>
<img src="screenshots/mini.png" width="300" alt="Mini player">

## Transparency mode

| Control not held | Holding Control |
|---|---|
| <img src="screenshots/transparent.png" width="300" alt="Faded player over a document"> | <img src="screenshots/transparent-control.png" width="300" alt="Solid player over a document"> |

*Illustrations rendered over a sample document.*

## Install

You need macOS 14 (Sonoma) or newer. Open **Terminal** and run:

```sh
git clone https://github.com/kiril-ai/MacMaxProjects.git
./MacMaxProjects/VinylPop/install.sh
```

If macOS asks to install the developer tools, accept, wait for it to finish, then run both lines again.

The installer builds the app, puts it in the `Applications` folder inside your home folder, opens it, and **sets it to open every time you log in**.

When macOS asks to let VinylPop control **Music**, click **Allow**.

## Using it

- **Click the record** to search and pick a playlist
- **Terminal icon** (top right) switches to black-and-white digital mode
- **Eye icon** (top right) turns on transparency mode: the player fades and clicks go through to whatever is behind it. **Hold Control** to use the player. You can also turn it off from the menu bar icon
- **Minus button** (top right) switches to the mini player
- **X** hides the player. Bring it back, or quit, from the disc icon in the menu bar

## Startup playlist (optional)

VinylPop doesn't start any music on its own. To have it play a playlist each time it opens, run this with your playlist's name:

```sh
defaults write local.vinylpop playlist "Study"
```

To turn it off again:

```sh
defaults delete local.vinylpop playlist
```

## Privacy

If a song has no artwork on your Mac, VinylPop sends the artist and song title to Apple's iTunes search to find the cover.

## Update

```sh
cd MacMaxProjects && git pull && ./VinylPop/install.sh
```

## Uninstall

```sh
./MacMaxProjects/VinylPop/uninstall.sh
```

## Trouble?

If it can't see your music, open **System Settings › Privacy & Security › Automation** and turn on **Music** under VinylPop.
