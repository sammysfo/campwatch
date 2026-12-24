# campwatch

A simple Mac app to check Reserve California for campsite availability.

Pick parks and dates in a small window, and get a notification when a site opens up. It checks every
10 minutes from the menu bar, even with the window closed (but not while the Mac is asleep).

## Install
Needs macOS 14 or later and the Xcode command line tools (`xcode-select --install`).
```sh
git clone https://github.com/sammysfo/campwatch.git
cd campwatch
app/build.sh
```
This builds Campwatch and installs it in `/Applications`. Open it from Spotlight, click **+**, and pick
a park. In Settings you can have it open when you log in.

## Email alerts (optional)
In Settings, enter your Gmail address and an [app password](https://myaccount.google.com/apppasswords).
That's a 16-letter code from Google, not your normal password, and it requires 2-Step Verification.
It's stored in your Keychain.

## Tests
```sh
app/build.sh test
```
These include live queries to Reserve California.

## Possible Nearterm TODO
- Daily digest emails
- iOS push notifications
