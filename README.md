# campwatch

A simple laptop "application" to check Reserve California for campsite availability.

## What it does
- Checks Reserve California for availability at one park, for one start date
- Sends an email when availability appears (one per opening, not one per check)
- Logs every check to `/tmp/campwatch.run.log`
- Runs automatically on macOS using a LaunchAgent (launchd)

## Requirements
- macOS with the Xcode command line tools (`xcode-select --install`), which provide Python 3
- A Gmail account with an [app password](https://myaccount.google.com/apppasswords) (other SMTP providers work too)

No Python packages to install.

## Install
```sh
git clone https://github.com/sammysfo/campwatch.git
cd campwatch
cp campwatch.env.example campwatch.env   # then edit it
./run_campwatch.sh --dry-run             # try it without sending email
./install.sh                             # check every 10 minutes
```

`campwatch.env` holds your password and is gitignored. Changes to it apply on the next check.

`./install.sh 120` checks every 2 minutes instead. If you move the folder, run `install.sh` again.

## Choosing a park
`CW_PLACE_ID` is the number in the park's URL, e.g. 681 in `https://reservecalifornia.com/park/681`.

## Uninstall
```sh
launchctl bootout gui/$UID/com.$USER.campwatch
rm ~/Library/LaunchAgents/com.$USER.campwatch.plist
```

## Tests
```sh
python3 -m unittest
```

## Possible Nearterm TODO
- Support for multiple dates and `PlaceId`'s (watchlist)
- Daily digest emails
- iOS/macOS push notifications
