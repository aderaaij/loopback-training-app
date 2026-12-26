# Security

Loopback reads health and training data from Apple Health and sends it to a Loopback
Server that you run. This page says how to report a problem, what the app holds on
your phone, what leaves the phone and where it goes, and where the app's protection
stops. The server has [its own page](https://github.com/aderaaij/loopback-training-server/blob/main/SECURITY.md)
for everything that happens after the data arrives.

## Reporting a vulnerability

Please do not open a public issue for a security problem. Use **Report a
vulnerability** under this repository's
[Security tab](https://github.com/aderaaij/loopback-training-app/security), which
sends a private report to the maintainer.

This is a one-person project with no bounty. Expect an answer within a week, and a fix
or a stated plan after that depending on how serious it is.

A problem in the server, its dashboard or the coach's tools belongs under the
[server's Security tab](https://github.com/aderaaij/loopback-training-server/security).
If you cannot tell which side it is on, report it in either place.

## Supported versions

Only the newest version gets security fixes: the latest one on the
[App Store](https://apps.apple.com/app/loopback-running-coach/id6833410252), and
the newest build of the [TestFlight beta](https://testflight.apple.com/join/fV73tucs).

## What the app holds on your phone

**Your password is not kept.** It is sent to your server once, when you sign in, and
the server answers with a token that belongs to this phone alone. Signing in with the
QR code from the server's dashboard sends no password at all.

**The token is in the iOS Keychain.** It is readable once the phone has been unlocked
after a restart, so that the app can sync in the background. It is not synced through
iCloud Keychain. **Sign Out** asks the server to revoke the token and removes it from
the phone. If the phone is lost, revoke its token in the server's dashboard under
Devices & tokens.

**Some of what the app shows is kept on the phone:** copies of the server's answers
(your plans, the calendar, a session's fuelling) so the app opens without a
connection, and the reasons you gave for missed sessions. These are files in the
app's own storage, protected by the phone's passcode as iOS protects any app's files,
with no extra encryption by the app. The copies of the server's answers are deleted
when you sign out.

**Apple Health stays in charge of your health data.** The app can read only the kinds
of data you allowed in the Health sheet, asks only for the groups you switched on
(Training always; Recovery, Body, Daily activity and Nutrition each a switch), and
asks for no permission to write.

## What leaves the phone

- **To your server.** Everything the app reads from Apple Health for the groups you
  share, which includes the GPS routes of your workouts, and what you enter in the
  app. It goes to the address you signed in to, or to the fallback address if you set
  one, and to no other server. The
  [privacy policy](https://loopback.ardenlab.dev/privacy/) lists it.
- **To Apple, for the map.** A route is drawn on Apple's maps, so the phone fetches
  map tiles for that area from Apple.
- **To your calendar account, if you switch on Show in iOS Calendar.** Session names
  and times are written to a calendar on the phone, and iOS syncs that calendar if
  its account does. No health measurements are in it.

The app has no analytics, no crash reporting and no advertising, and the developer
receives nothing from it.

## Where the protection stops

- **Plain HTTP is allowed.** Many servers live on a home network or a private network
  without a certificate, so the app lets you sign in over `http://`. Over HTTP the
  token and everything the app syncs cross the network unencrypted. Use HTTPS
  whenever the connection leaves a network you trust.
- **No certificate pinning.** Over HTTPS the app trusts whatever certificate iOS
  trusts for that address.
- **The app sends your data wherever it is signed in.** A QR code or a sign-in link
  can name any server. The app shows the account and the address and asks before it
  connects, and a link never replaces a sign-in that already exists. Only connect to
  a server that is yours or that you trust with your health data. The fallback
  address under Settings → Sync is sent the same token and the same data when the
  first address cannot be reached, so enter only a second route to your own server
  there.
- **Whoever runs the server can read everything the app sends.** That is the server's
  design, described on its own security page.
- **An unlocked phone is an open door.** The app has no lock of its own. Anyone who
  can open the phone can open the app.
- **A backup of the phone holds what the app holds.** The files above are part of
  it, and so is the token when the backup is an encrypted one.
- **Debug builds keep a log of the app's requests on the phone.** That is for
  development and applies only to a build you make yourself in the Debug
  configuration. TestFlight and App Store builds do not record one.

## How this was checked

The statements above come from reading the code at build 25. The app has no automated
tests, and nobody outside the project has reviewed the code for security. If you do,
the maintainer would like to hear what you find.
